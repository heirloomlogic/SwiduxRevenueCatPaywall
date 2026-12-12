//
//  RevenueCatPaywallService.swift
//  SwiduxRevenueCatPaywall
//

import Foundation
import OSLog
import RevenueCat
public import SwiduxPaywall
import Synchronization

private let logger = Logger(
    subsystem: "com.heirloomlogic.SwiduxRevenueCatPaywall",
    category: "service"
)

/// `PaywallService` conformer backed by RevenueCat's `Purchases.shared`.
///
/// Maps `CustomerInfo.entitlements` to Swidux's `EntitlementSnapshot` by checking `entitlementID`
/// for `isPro`, the optional `permanentLicenseEntitlementID` for `hasPermanentLicense`,
/// subscription billing grace status for `isInBillingGracePeriod`, and entitlement `periodType`
/// for `trial`. Forwards `Purchases.shared.customerInfoStream` for real-time entitlement updates.
///
/// Under the default `.informational` verification policy, only `.verified` and
/// `.verifiedOnDevice` results are accepted. If a cached read returns `.notRequested` (for example
/// after upgrading from `.disabled` or redeeming a web purchase), ``customerInfo()`` performs one
/// live `.fetchCurrent` refresh before accepting or rejecting the result; `.failed` responses and
/// unverified refreshes throw ``RevenueCatPaywallError/verificationFailed`` on reads/restores and
/// are skipped by the stream. Cached RevenueCat reads older than five minutes retain access but
/// use `.cache` or `.cacheSeed` so they cannot renew `ResilientPaywallService`'s cache age.
///
/// - Important: Call
///   ``RevenueCatPaywall/configure(apiKey:appUserID:userDefaults:logLevel:entitlementVerification:)``
///   before using the service. Construction is safe before configuration, but the service does not
///   configure RevenueCat itself.
public struct RevenueCatPaywallService: PaywallService {
    private static let didLogConfigurationFault = Mutex(false)
    static let liveResponseWindow: TimeInterval = 5 * 60

    enum SnapshotFreshness: Equatable, Sendable {
        case alwaysLive
        case checkRequestDate(nonLive: EntitlementSnapshot.Source)
        case alwaysCache
    }

    /// RevenueCat entitlement identifier that grants pro access (`EntitlementSnapshot.isPro`).
    public let entitlementID: String
    /// Optional secondary entitlement identifier for a lifetime unlock
    /// (`EntitlementSnapshot.hasPermanentLicense`).
    public let permanentLicenseEntitlementID: String?
    let identityGate: RevenueCatIdentityOperationGate
    let verificationPolicy: @Sendable () -> RevenueCatPaywall.EntitlementVerification

    /// Creates a service that maps RevenueCat entitlements to `EntitlementSnapshot`.
    ///
    /// - Parameters:
    ///   - entitlementID: RevenueCat entitlement identifier that grants pro access
    ///     (`EntitlementSnapshot.isPro`).
    ///   - permanentLicenseEntitlementID: Optional secondary identifier for a lifetime entitlement
    ///     (`EntitlementSnapshot.hasPermanentLicense`). Pass `nil` if the app has no lifetime SKU.
    public init(entitlementID: String, permanentLicenseEntitlementID: String? = nil) {
        self.init(
            entitlementID: entitlementID,
            permanentLicenseEntitlementID: permanentLicenseEntitlementID,
            identityGate: .shared,
            verificationPolicy: { RevenueCatPaywall.entitlementVerification }
        )
    }

    init(
        entitlementID: String,
        permanentLicenseEntitlementID: String?,
        identityGate: RevenueCatIdentityOperationGate,
        verificationPolicy: @escaping @Sendable () -> RevenueCatPaywall.EntitlementVerification = {
            .informational
        }
    ) {
        if let problem = Self.entitlementIDProblem(
            entitlementID: entitlementID,
            permanentLicenseEntitlementID: permanentLicenseEntitlementID
        ) {
            logger.fault("RevenueCatPaywallService.init: \(problem, privacy: .public)")
            assertionFailure("RevenueCatPaywallService.init: \(problem)")
        }
        self.entitlementID = entitlementID
        self.permanentLicenseEntitlementID = permanentLicenseEntitlementID
        self.identityGate = identityGate
        self.verificationPolicy = verificationPolicy
    }

    /// Switches RevenueCat to an application user and returns that user's mapped entitlements.
    ///
    /// - Parameter appUserID: The stable identifier for the signed-in user.
    /// - Returns: The identity observed after login and the mapped entitlement snapshot.
    /// - Throws: ``RevenueCatPaywallIdentityError``. Inspect `identityChanged` and `identityAfter`
    ///   before keeping or discarding account-scoped state because RevenueCat can change identity
    ///   before a later request fails.
    @MainActor
    public func logIn(
        appUserID: String
    ) async throws(RevenueCatPaywallIdentityError) -> RevenueCatPaywallIdentityResult {
        guard Self.isConfigured else {
            throw RevenueCatPaywallIdentityError(
                operation: .logIn,
                reason: .notConfigured,
                identityBefore: nil,
                identityAfter: nil
            )
        }
        let purchases = Purchases.shared
        return try await logIn(
            appUserID: appUserID,
            currentIdentity: { Self.identity(of: purchases) },
            operation: { try await purchases.logIn(appUserID).customerInfo }
        )
    }

    /// Switches RevenueCat to an anonymous user and returns that user's mapped entitlements.
    ///
    /// When the current identity is already anonymous, this method skips RevenueCat's logout call
    /// and maps cached customer info if present (throwing `.verificationFailed` if the cached
    /// entry fails verification).
    ///
    /// - Returns: The identity observed after logout and the mapped entitlement snapshot.
    /// - Throws: ``RevenueCatPaywallIdentityError``. Inspect `identityChanged` and `identityAfter`
    ///   before keeping or discarding account-scoped state.
    @MainActor
    public func logOut() async throws(RevenueCatPaywallIdentityError)
        -> RevenueCatPaywallIdentityResult
    {
        guard Self.isConfigured else {
            throw RevenueCatPaywallIdentityError(
                operation: .logOut,
                reason: .notConfigured,
                identityBefore: nil,
                identityAfter: nil
            )
        }
        let purchases = Purchases.shared
        return try await logOut(
            currentIdentity: { Self.identity(of: purchases) },
            cachedCustomerInfo: { purchases.cachedCustomerInfo },
            operation: { try await purchases.logOut() }
        )
    }

    /// Fetches the current entitlement snapshot from RevenueCat.
    ///
    /// Waits for any running package login or logout and discards results if the identity changes
    /// before the fetch returns. Under `.informational` verification, if a cached response has
    /// `.notRequested` verification status, performs one live `.fetchCurrent` fetch before
    /// failing verification.
    ///
    /// - Returns: An `EntitlementSnapshot` reflecting the configured entitlement IDs.
    /// - Throws: ``RevenueCatPaywallError/notConfigured``,
    ///   ``RevenueCatPaywallError/identityChanged``, ``RevenueCatPaywallError/verificationFailed``,
    ///   `CancellationError`, or an SDK error.
    public func customerInfo() async throws -> EntitlementSnapshot {
        try Self.requireConfiguration()
        let purchases = Purchases.shared
        return try await fencedSnapshot(
            appUserID: { purchases.appUserID },
            freshness: .checkRequestDate(nonLive: .cache),
            fetch: { try await purchases.customerInfo() },
            retryUnverifiedFetch: { try await purchases.customerInfo(fetchPolicy: .fetchCurrent) }
        )
    }

    /// Returns a long-lived stream of entitlement snapshots derived from
    /// `Purchases.shared.customerInfoStream`.
    ///
    /// Buffers only the newest snapshot, skips responses that fail verification, and resubscribes
    /// across identity changes without forwarding values from the previous identity. Before
    /// configuration, the stream finishes immediately.
    public func customerInfoStream() -> AsyncStream<EntitlementSnapshot> {
        guard Self.isConfigured else {
            return AsyncStream { $0.finish() }
        }
        let purchases = Purchases.shared
        return Self.mapStream(
            subscribe: { purchases.customerInfoStream },
            appUserID: { purchases.appUserID },
            cachedCustomerInfo: { purchases.cachedCustomerInfo },
            identityGate: identityGate,
            entitlementID: entitlementID,
            permanentLicenseEntitlementID: permanentLicenseEntitlementID,
            verificationPolicy: verificationPolicy
        )
    }

    /// Restores the user's purchases through RevenueCat's user-initiated `restorePurchases()` flow.
    ///
    /// Follows the same identity fencing rules as ``customerInfo()``.
    ///
    /// - Returns: An `EntitlementSnapshot` reflecting any restored entitlements.
    /// - Throws: ``RevenueCatPaywallError/notConfigured``,
    ///   ``RevenueCatPaywallError/identityChanged``, ``RevenueCatPaywallError/verificationFailed``,
    ///   `CancellationError`, or an SDK error.
    public func restorePurchases() async throws -> EntitlementSnapshot {
        try Self.requireConfiguration()
        let purchases = Purchases.shared
        return try await fencedSnapshot(
            appUserID: { purchases.appUserID },
            freshness: .alwaysLive,
            fetch: { try await purchases.restorePurchases() },
            retryUnverifiedFetch: nil
        )
    }

    /// Invalidates in-flight entitlement reads, restores, and stream fences so updates from an
    /// earlier account cannot land after sign-out or account switch.
    ///
    /// - Returns: Always `true`.
    @discardableResult
    public func clearCache() -> Bool {
        identityGate.advanceGeneration()
        return true
    }

    // MARK: - Internal

    @MainActor
    func logIn(
        appUserID: String,
        currentIdentity: () -> RevenueCatPaywallIdentity,
        operation: () async throws -> CustomerInfo
    ) async throws(RevenueCatPaywallIdentityError) -> RevenueCatPaywallIdentityResult {
        guard await identityGate.acquire(advancingGeneration: false) else {
            let current = currentIdentity()
            throw RevenueCatPaywallIdentityError(
                operation: .logIn,
                reason: .cancelled,
                identityBefore: current,
                identityAfter: current
            )
        }
        defer { identityGate.release() }
        let identityBefore = currentIdentity()
        guard !appUserID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw RevenueCatPaywallIdentityError(
                operation: .logIn,
                reason: .invalidAppUserID,
                identityBefore: identityBefore,
                identityAfter: identityBefore
            )
        }
        identityGate.advanceGeneration()
        return try await performIdentityOperation(
            .logIn,
            identityBefore: identityBefore,
            currentIdentity: currentIdentity,
            operation: operation
        )
    }

    @MainActor
    func logOut(
        currentIdentity: () -> RevenueCatPaywallIdentity,
        cachedCustomerInfo: () -> CustomerInfo?,
        operation: () async throws -> CustomerInfo
    ) async throws(RevenueCatPaywallIdentityError) -> RevenueCatPaywallIdentityResult {
        guard await identityGate.acquire(advancingGeneration: false) else {
            let current = currentIdentity()
            throw RevenueCatPaywallIdentityError(
                operation: .logOut,
                reason: .cancelled,
                identityBefore: current,
                identityAfter: current
            )
        }
        defer { identityGate.release() }
        let identityBefore = currentIdentity()
        guard identityBefore != .anonymous else {
            let cachedSnapshot: EntitlementSnapshot?
            if let info = cachedCustomerInfo() {
                do {
                    cachedSnapshot = try snapshot(from: info, freshness: .alwaysCache)
                } catch {
                    throw RevenueCatPaywallIdentityError(
                        operation: .logOut,
                        reason: Self.identityFailureReason(from: error),
                        identityBefore: .anonymous,
                        identityAfter: .anonymous
                    )
                }
            } else {
                cachedSnapshot = nil
            }
            return RevenueCatPaywallIdentityResult(
                identity: .anonymous,
                snapshot: cachedSnapshot,
                identityChanged: false
            )
        }
        identityGate.advanceGeneration()
        return try await performIdentityOperation(
            .logOut,
            identityBefore: identityBefore,
            currentIdentity: currentIdentity,
            operation: operation
        )
    }

    func fencedSnapshot(
        appUserID: @escaping @Sendable () -> String,
        freshness: SnapshotFreshness = .checkRequestDate(nonLive: .cache),
        fetch: @Sendable () async throws -> CustomerInfo,
        retryUnverifiedFetch: (@Sendable () async throws -> CustomerInfo)? = nil
    ) async throws -> EntitlementSnapshot {
        guard let fence = await identityGate.idleFence(appUserID: appUserID) else {
            throw CancellationError()
        }
        try Task.checkCancellation()
        let info: CustomerInfo
        do {
            info = try await fetch()
        } catch {
            guard fence.holds else { throw RevenueCatPaywallError.identityChanged }
            throw error
        }
        guard fence.holds else { throw RevenueCatPaywallError.identityChanged }

        let verificationMode = verificationPolicy()
        if let retryUnverifiedFetch,
            Self.needsVerificationRefresh(
                info: info,
                entitlementID: entitlementID,
                permanentLicenseEntitlementID: permanentLicenseEntitlementID,
                verificationMode: verificationMode
            )
        {
            try Task.checkCancellation()
            let freshInfo: CustomerInfo
            do {
                freshInfo = try await retryUnverifiedFetch()
            } catch {
                guard fence.holds else { throw RevenueCatPaywallError.identityChanged }
                throw error
            }
            guard fence.holds else { throw RevenueCatPaywallError.identityChanged }
            return try Self.makeSnapshot(
                from: freshInfo,
                entitlementID: entitlementID,
                permanentLicenseEntitlementID: permanentLicenseEntitlementID,
                freshness: .alwaysLive,
                verificationMode: verificationMode
            )
        }

        return try Self.makeSnapshot(
            from: info,
            entitlementID: entitlementID,
            permanentLicenseEntitlementID: permanentLicenseEntitlementID,
            freshness: freshness,
            verificationMode: verificationMode
        )
    }

    @MainActor
    private func performIdentityOperation(
        _ operationKind: RevenueCatPaywallIdentityError.Operation,
        identityBefore: RevenueCatPaywallIdentity,
        currentIdentity: () -> RevenueCatPaywallIdentity,
        operation: () async throws -> CustomerInfo
    ) async throws(RevenueCatPaywallIdentityError) -> RevenueCatPaywallIdentityResult {
        do {
            let info = try await operation()
            let identityAfter = currentIdentity()
            let identityChanged = identityBefore != identityAfter
            let freshness: SnapshotFreshness =
                identityChanged ? .alwaysLive : .checkRequestDate(nonLive: .cache)
            let snapshot = try snapshot(from: info, freshness: freshness)
            return RevenueCatPaywallIdentityResult(
                identity: identityAfter,
                snapshot: snapshot,
                identityChanged: identityChanged
            )
        } catch {
            throw RevenueCatPaywallIdentityError(
                operation: operationKind,
                reason: Self.identityFailureReason(from: error),
                identityBefore: identityBefore,
                identityAfter: currentIdentity()
            )
        }
    }

    private static func identity(of purchases: Purchases) -> RevenueCatPaywallIdentity {
        purchases.isAnonymous ? .anonymous : .appUserID(purchases.appUserID)
    }

    static func identityFailureReason(
        from error: any Error
    ) -> RevenueCatPaywallIdentityError.Reason {
        if error is CancellationError { return .cancelled }
        if error as? RevenueCatPaywallError == .verificationFailed {
            return .verificationFailed
        }
        let nsError = error as NSError
        guard nsError.domain == ErrorCode.errorDomain, let code = ErrorCode(rawValue: nsError.code)
        else {
            return .providerFailure
        }
        switch code {
        case .invalidAppUserIdError:
            return .invalidAppUserID
        case .networkError, .offlineConnectionError, .apiEndpointBlockedError:
            return .networkUnavailable
        case .signatureVerificationFailed:
            return .verificationFailed
        case .configurationError, .invalidCredentialsError, .unsupportedError,
            .featureNotAvailableInCustomEntitlementsComputationMode:
            return .configuration
        default:
            return .providerFailure
        }
    }

    static var isConfigured: Bool {
        guard Purchases.isConfigured else {
            logConfigurationFaultOnce()
            return false
        }
        return true
    }

    static func requireConfiguration() throws(RevenueCatPaywallError) {
        guard isConfigured else { throw .notConfigured }
    }

    private static func logConfigurationFaultOnce() {
        let shouldLog = didLogConfigurationFault.withLock { didLog in
            guard !didLog else { return false }
            didLog = true
            return true
        }
        guard shouldLog else { return }
        logger.fault(
            """
            RevenueCatPaywallService was used before RevenueCat was configured. Call \
            RevenueCatPaywall.configure(apiKey:) before retrying.
            """
        )
    }

    static func entitlementIDProblem(
        entitlementID: String,
        permanentLicenseEntitlementID: String?
    ) -> String? {
        if entitlementID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return "entitlementID must not be empty or whitespace-only."
        }
        if let permanentLicenseEntitlementID,
            permanentLicenseEntitlementID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        {
            return "permanentLicenseEntitlementID must be nil or a non-empty identifier."
        }
        return nil
    }

    func snapshot(
        from info: CustomerInfo,
        freshness: SnapshotFreshness
    ) throws(RevenueCatPaywallError) -> EntitlementSnapshot {
        try Self.makeSnapshot(
            from: info,
            entitlementID: entitlementID,
            permanentLicenseEntitlementID: permanentLicenseEntitlementID,
            freshness: freshness,
            verificationMode: verificationPolicy()
        )
    }

    static func mapStream(
        subscribe: @escaping @Sendable () -> AsyncStream<CustomerInfo>,
        appUserID: @escaping @Sendable () -> String,
        cachedCustomerInfo: @escaping @Sendable () -> CustomerInfo?,
        identityGate: RevenueCatIdentityOperationGate,
        entitlementID: String,
        permanentLicenseEntitlementID: String?,
        verificationPolicy: @escaping @Sendable () -> RevenueCatPaywall.EntitlementVerification = {
            RevenueCatPaywall.entitlementVerification
        }
    ) -> AsyncStream<EntitlementSnapshot> {
        AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            let task = Task {
                subscriptions: while !Task.isCancelled {
                    guard let fence = await identityGate.idleFence(appUserID: appUserID) else {
                        break
                    }
                    guard !Task.isCancelled else { break }

                    let upstreamTask = Task {
                        guard !Task.isCancelled, fence.holds else { return }
                        var isFirstValue = true
                        for await info in subscribe() {
                            if Task.isCancelled || !fence.holds { break }
                            let freshness: SnapshotFreshness
                            if isFirstValue {
                                isFirstValue = false
                                freshness = .checkRequestDate(nonLive: .cacheSeed)
                                guard
                                    describesCustomer(
                                        info,
                                        appUserID: fence.identity,
                                        cachedCustomerInfo: cachedCustomerInfo
                                    )
                                else { continue }
                            } else {
                                freshness = .alwaysLive
                            }
                            guard
                                let snapshot = try? makeSnapshot(
                                    from: info,
                                    entitlementID: entitlementID,
                                    permanentLicenseEntitlementID: permanentLicenseEntitlementID,
                                    freshness: freshness,
                                    verificationMode: verificationPolicy()
                                )
                            else { continue }
                            if await !yieldIfFenceHolds(
                                fence: fence,
                                snapshot: snapshot,
                                to: continuation
                            ) {
                                break
                            }
                        }
                    }

                    let registrationID = identityGate.registerFenceInvalidation(
                        expectedGeneration: fence.generation
                    ) {
                        upstreamTask.cancel()
                    }
                    defer { identityGate.unregisterFenceInvalidation(registrationID) }

                    await withTaskCancellationHandler {
                        await upstreamTask.value
                    } onCancel: {
                        upstreamTask.cancel()
                    }

                    if !fence.holds, !Task.isCancelled {
                        continue subscriptions
                    }
                    break
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    @MainActor
    private static func yieldIfFenceHolds(
        fence: RevenueCatIdentityOperationGate.Fence,
        snapshot: EntitlementSnapshot,
        to continuation: AsyncStream<EntitlementSnapshot>.Continuation
    ) -> Bool {
        guard fence.holds else { return false }
        continuation.yield(snapshot)
        return true
    }

    static func describesCustomer(
        _ info: CustomerInfo,
        appUserID: String,
        cachedCustomerInfo: () -> CustomerInfo?
    ) -> Bool {
        info.originalAppUserId == appUserID
            || info.originalAppUserId == cachedCustomerInfo()?.originalAppUserId
    }

    static func needsVerificationRefresh(
        info: CustomerInfo,
        entitlementID: String,
        permanentLicenseEntitlementID: String?,
        verificationMode: RevenueCatPaywall.EntitlementVerification
    ) -> Bool {
        guard verificationMode == .informational else { return false }
        let pro = info.entitlements[entitlementID]
        let permanentLicense = permanentLicenseEntitlementID.flatMap { info.entitlements[$0] }
        let results = [info.entitlements.verification, pro?.verification, permanentLicense?.verification]
            .compactMap { $0 }
        guard !results.contains(.failed) else { return false }
        return results.contains(.notRequested)
    }

    static func makeSnapshot(
        from info: CustomerInfo,
        entitlementID: String,
        permanentLicenseEntitlementID: String?,
        freshness: SnapshotFreshness,
        verificationMode: RevenueCatPaywall.EntitlementVerification = .informational,
        now: Date = Date()
    ) throws(RevenueCatPaywallError) -> EntitlementSnapshot {
        let pro = info.entitlements[entitlementID]
        let permanentLicense = permanentLicenseEntitlementID.flatMap { info.entitlements[$0] }
        guard
            RevenueCatPaywall.isVerificationAccepted(info.entitlements.verification, mode: verificationMode),
            pro.map({ RevenueCatPaywall.isVerificationAccepted($0.verification, mode: verificationMode) }) ?? true,
            permanentLicense.map({
                RevenueCatPaywall.isVerificationAccepted($0.verification, mode: verificationMode)
            }) ?? true
        else {
            logger.fault(
                """
                RevenueCat entitlement signature verification rejected the response under \
                \(String(describing: verificationMode), privacy: .public).
                """
            )
            throw .verificationFailed
        }

        let hasPermanentLicense = permanentLicense?.isActive == true
        let isPro = pro?.isActive == true
        let gracePeriodExpiresDate = pro.flatMap {
            info.subscriptionsByProductIdentifier[$0.productIdentifier]?.gracePeriodExpiresDate
        }
        let isInBillingGracePeriod = resolveBillingGracePeriod(
            pro: pro,
            hasPermanentLicense: hasPermanentLicense,
            gracePeriodExpiresDate: gracePeriodExpiresDate,
            requestDate: info.requestDate
        )
        let trial = resolveTrialStatus(
            pro: pro,
            hasPermanentLicense: hasPermanentLicense,
            isInBillingGracePeriod: isInBillingGracePeriod,
            requestDate: info.requestDate
        )

        let source: EntitlementSnapshot.Source
        switch freshness {
        case .alwaysLive:
            source = .live
        case .alwaysCache:
            source = .cache
        case .checkRequestDate(let nonLive):
            let isFresh = abs(info.requestDate.timeIntervalSince(now)) <= liveResponseWindow
            source = isFresh ? .live : nonLive
        }

        return EntitlementSnapshot(
            isPro: isPro,
            hasPermanentLicense: hasPermanentLicense,
            isInBillingGracePeriod: isInBillingGracePeriod,
            trial: trial,
            source: source
        )
    }

    static func resolveBillingGracePeriod(
        pro: EntitlementInfo?,
        hasPermanentLicense: Bool,
        gracePeriodExpiresDate: Date?,
        requestDate: Date
    ) -> Bool {
        guard !hasPermanentLicense, let pro, pro.isActive, pro.billingIssueDetectedAt != nil else {
            return false
        }
        if let gracePeriodExpiresDate {
            return gracePeriodExpiresDate > requestDate
        }
        return true
    }

    static func resolveTrialStatus(
        pro: EntitlementInfo?,
        hasPermanentLicense: Bool,
        isInBillingGracePeriod: Bool,
        requestDate: Date
    ) -> TrialStatus {
        guard !hasPermanentLicense, !isInBillingGracePeriod, let pro, pro.periodType == .trial else {
            return .none
        }
        guard let expirationDate = pro.expirationDate else {
            return .none
        }
        if pro.isActive {
            let candidateStart = pro.latestPurchaseDate ?? pro.originalPurchaseDate ?? requestDate
            let startedAt = min(candidateStart, expirationDate)
            return .active(startedAt: startedAt, expiresAt: expirationDate)
        }
        return .expired(endedAt: expirationDate)
    }
}
