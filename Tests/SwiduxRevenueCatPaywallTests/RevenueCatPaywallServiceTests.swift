//
//  RevenueCatPaywallServiceTests.swift
//  SwiduxRevenueCatPaywallTests
//

import Foundation
import RevenueCat
import Swidux
import SwiduxPaywall
import Synchronization
import Testing

@testable import SwiduxRevenueCatPaywall

private struct TestError: Error {}

@Suite("RevenueCatPaywallService entitlement mapping")
struct RevenueCatPaywallServiceTests {
    private func makeSnapshot(
        entitlements: [String: EntitlementInfo],
        entitlementID: String = "pro",
        permanentLicenseEntitlementID: String? = nil
    ) throws -> EntitlementSnapshot {
        try RevenueCatPaywallService.makeSnapshot(
            from: makeCustomerInfo(entitlements: entitlements),
            entitlementID: entitlementID,
            permanentLicenseEntitlementID: permanentLicenseEntitlementID,
            freshness: .checkRequestDate(nonLive: .cache)
        )
    }

    @Test("Active pro entitlement maps to isPro=true")
    func activeProMapsToIsPro() throws {
        let snapshot = try makeSnapshot(
            entitlements: ["pro": makeEntitlement(id: "pro", isActive: true)]
        )

        #expect(snapshot.isPro)
        #expect(!snapshot.hasPermanentLicense)
    }

    @Test("Inactive pro entitlement maps to isPro=false")
    func inactiveProMapsToFalse() throws {
        let snapshot = try makeSnapshot(
            entitlements: ["pro": makeEntitlement(id: "pro", isActive: false)]
        )

        #expect(!snapshot.isPro)
    }

    @Test("Missing pro entitlement maps to isPro=false")
    func missingProMapsToFalse() throws {
        let snapshot = try makeSnapshot(entitlements: [:])

        #expect(!snapshot.isPro)
        #expect(!snapshot.hasPermanentLicense)
    }

    @Test("Active permanent-license entitlement sets hasPermanentLicense=true")
    func activeLifetimeMapsToPermanentLicense() throws {
        let snapshot = try makeSnapshot(
            entitlements: ["lifetime": makeEntitlement(id: "lifetime", isActive: true)],
            permanentLicenseEntitlementID: "lifetime"
        )

        #expect(!snapshot.isPro)
        #expect(snapshot.hasPermanentLicense)
    }

    @Test("Lifetime entitlement is ignored when no permanent-license ID is configured")
    func lifetimeIgnoredWhenNoIDConfigured() throws {
        let snapshot = try makeSnapshot(
            entitlements: ["lifetime": makeEntitlement(id: "lifetime", isActive: true)]
        )

        #expect(!snapshot.hasPermanentLicense)
    }

    @Test("Both pro and lifetime active sets both flags")
    func bothActiveSetsBothFlags() throws {
        let snapshot = try makeSnapshot(
            entitlements: [
                "pro": makeEntitlement(id: "pro", isActive: true),
                "lifetime": makeEntitlement(id: "lifetime", isActive: true),
            ],
            permanentLicenseEntitlementID: "lifetime"
        )

        #expect(snapshot.isPro)
        #expect(snapshot.hasPermanentLicense)
    }

    @Test("Inactive permanent-license entitlement keeps hasPermanentLicense=false")
    func inactiveLifetimeKeepsFalse() throws {
        let snapshot = try makeSnapshot(
            entitlements: ["lifetime": makeEntitlement(id: "lifetime", isActive: false)],
            permanentLicenseEntitlementID: "lifetime"
        )

        #expect(!snapshot.hasPermanentLicense)
    }
}

@Suite("RevenueCatPaywallService entitlement verification")
struct EntitlementVerificationTests {
    private let forged = makeCustomerInfo(
        entitlements: [
            "pro": makeEntitlement(id: "pro", isActive: true, verification: .failed),
            "lifetime": makeEntitlement(id: "lifetime", isActive: true, verification: .failed),
        ],
        verification: .failed
    )

    @Test(
        "Verified and on-device-verified results grant under .informational",
        arguments: [VerificationResult.verified, .verifiedOnDevice]
    )
    func verifiedResultsGrant(_ verification: VerificationResult) throws {
        let snapshot = try RevenueCatPaywallService.makeSnapshot(
            from: makeCustomerInfo(
                entitlements: ["pro": makeEntitlement(id: "pro", isActive: true, verification: verification)],
                verification: verification
            ),
            entitlementID: "pro",
            permanentLicenseEntitlementID: nil,
            freshness: .checkRequestDate(nonLive: .cache),
            verificationMode: .informational
        )

        #expect(snapshot.isPro)
        #expect(snapshot.source == .live)
    }

    @Test(".notRequested is rejected under .informational and accepted under .disabled")
    func notRequestedDependsOnVerificationMode() throws {
        let unverified = makeCustomerInfo(
            entitlements: ["pro": makeEntitlement(id: "pro", isActive: true, verification: .notRequested)],
            verification: .notRequested
        )

        #expect(throws: RevenueCatPaywallError.verificationFailed) {
            try RevenueCatPaywallService.makeSnapshot(
                from: unverified,
                entitlementID: "pro",
                permanentLicenseEntitlementID: nil,
                freshness: .checkRequestDate(nonLive: .cache),
                verificationMode: .informational
            )
        }

        let snapshot = try RevenueCatPaywallService.makeSnapshot(
            from: unverified,
            entitlementID: "pro",
            permanentLicenseEntitlementID: nil,
            freshness: .checkRequestDate(nonLive: .cache),
            verificationMode: .disabled
        )
        #expect(snapshot.isPro)
    }

    @Test("A response that failed verification is rejected, not mapped")
    func failedResponseIsRejected() {
        #expect(throws: RevenueCatPaywallError.verificationFailed) {
            try RevenueCatPaywallService.makeSnapshot(
                from: forged,
                entitlementID: "pro",
                permanentLicenseEntitlementID: "lifetime",
                freshness: .checkRequestDate(nonLive: .cache)
            )
        }
    }

    @Test("A forged permanent-license entitlement fails even when pro and response are verified")
    func forgedPermanentLicenseEntitlementFailsRead() {
        #expect(throws: RevenueCatPaywallError.verificationFailed) {
            try RevenueCatPaywallService.makeSnapshot(
                from: makeCustomerInfo(
                    entitlements: [
                        "pro": makeEntitlement(id: "pro", isActive: true, verification: .verified),
                        "lifetime": makeEntitlement(id: "lifetime", isActive: true, verification: .failed),
                    ],
                    verification: .verified
                ),
                entitlementID: "pro",
                permanentLicenseEntitlementID: "lifetime",
                freshness: .checkRequestDate(nonLive: .cache)
            )
        }
    }

    @Test("A forged read falls back to a cached pro entitlement and leaves the cache untouched")
    func forgedReadFallsBackToCache() async throws {
        let store = InMemoryKeyValueStore()
        let cachedAt = Date().addingTimeInterval(-3600)
        store.setValue(
            CachedEntitlement(isPro: true, hasPermanentLicense: false, cachedAt: cachedAt),
            for: .lastKnownEntitlement
        )
        let resilient = ResilientPaywallService(
            base: ReadOnlyPaywallService(info: forged, permanentLicenseEntitlementID: "lifetime"),
            store: store,
            maxAttempts: 1
        )

        let snapshot = try await resilient.customerInfo()

        #expect(snapshot == EntitlementSnapshot(isPro: true, source: .cache))
        #expect(store.value(.lastKnownEntitlement)?.cachedAt == cachedAt)
    }

    @Test("A forged stream value is dropped and never reaches ResilientPaywallService's cache")
    func forgedStreamValueIsDropped() async {
        let (upstream, continuation) = AsyncStream<CustomerInfo>.makeStream()
        let store = InMemoryKeyValueStore()
        let resilient = ResilientPaywallService(
            base: StreamOnlyPaywallService(
                stream: RevenueCatPaywallService.mapStream(
                    upstream,
                    entitlementID: "pro",
                    permanentLicenseEntitlementID: "lifetime"
                )
            ),
            store: store
        )
        var iterator = resilient.customerInfoStream().makeAsyncIterator()

        continuation.yield(forged)
        continuation.finish()
        let first = await iterator.next()

        #expect(first == nil)
        #expect(store.value(.lastKnownEntitlement) == nil)
    }
}

@Suite("RevenueCatPaywallService response freshness")
struct ResponseFreshnessTests {
    private func makeSnapshot(
        requestedAgo age: TimeInterval,
        freshness: RevenueCatPaywallService.SnapshotFreshness
    ) throws -> EntitlementSnapshot {
        try RevenueCatPaywallService.makeSnapshot(
            from: makeCustomerInfo(
                entitlements: ["pro": makeEntitlement(id: "pro", isActive: true)],
                requestDate: Date().addingTimeInterval(-age)
            ),
            entitlementID: "pro",
            permanentLicenseEntitlementID: nil,
            freshness: freshness
        )
    }

    @Test("A just-fetched response is live")
    func freshResponseIsLive() throws {
        let snapshot = try makeSnapshot(requestedAgo: 0, freshness: .checkRequestDate(nonLive: .cache))

        #expect(snapshot.isPro)
        #expect(snapshot.source == .live)
    }

    @Test(
        "A stale cached response takes the caller's non-live label",
        arguments: [EntitlementSnapshot.Source.cache, .cacheSeed]
    )
    func cachedResponseIsNotLive(_ nonLiveSource: EntitlementSnapshot.Source) throws {
        let snapshot = try makeSnapshot(
            requestedAgo: 3600,
            freshness: .checkRequestDate(nonLive: nonLiveSource)
        )

        #expect(snapshot.isPro)
        #expect(snapshot.source == nonLiveSource)
    }

    @Test("Always-live and always-cache freshness policies ignore requestDate")
    func explicitFreshnessPoliciesIgnoreRequestDate() throws {
        let live = try makeSnapshot(requestedAgo: 3600, freshness: .alwaysLive)
        let cached = try makeSnapshot(requestedAgo: 0, freshness: .alwaysCache)

        #expect(live.source == .live)
        #expect(cached.source == .cache)
    }

    @Test("Post-replay stream updates remain .live even under device clock skew")
    func postReplayStreamUpdateStaysLiveUnderClockSkew() async {
        let (upstream, continuation) = AsyncStream<CustomerInfo>.makeStream()
        var iterator = RevenueCatPaywallService.mapStream(
            upstream,
            entitlementID: "pro",
            permanentLicenseEntitlementID: nil
        ).makeAsyncIterator()

        continuation.yield(
            makeCustomerInfo(entitlements: [:], requestDate: Date().addingTimeInterval(-3600))
        )
        #expect(await iterator.next()?.source == .cacheSeed)

        continuation.yield(
            makeCustomerInfo(
                entitlements: ["pro": makeEntitlement(id: "pro", isActive: true)],
                requestDate: Date().addingTimeInterval(-3600)
            )
        )
        let liveUpdate = await iterator.next()
        #expect(liveUpdate?.isPro == true)
        #expect(liveUpdate?.source == .live)

        continuation.finish()
    }
}

@Suite("RevenueCatPaywallService.mapStream", .timeLimit(.minutes(1)))
struct MapStreamTests {
    @Test("Upstream values map through to snapshot stream")
    func upstreamValuesMap() async {
        let (upstream, continuation) = AsyncStream<CustomerInfo>.makeStream()
        var iterator = RevenueCatPaywallService.mapStream(
            upstream,
            entitlementID: "pro",
            permanentLicenseEntitlementID: nil
        ).makeAsyncIterator()

        continuation.yield(
            makeCustomerInfo(entitlements: ["pro": makeEntitlement(id: "pro", isActive: true)])
        )
        #expect(await iterator.next()?.isPro == true)

        continuation.yield(
            makeCustomerInfo(entitlements: ["pro": makeEntitlement(id: "pro", isActive: false)])
        )
        #expect(await iterator.next()?.isPro == false)

        continuation.finish()
        #expect(await iterator.next() == nil)
    }

    @Test("A consumer that falls behind still ends on the newest snapshot")
    func slowConsumerSeesNewest() async {
        let (upstream, continuation) = AsyncStream<CustomerInfo>.makeStream()
        var iterator = RevenueCatPaywallService.mapStream(
            upstream,
            entitlementID: "pro",
            permanentLicenseEntitlementID: nil
        ).makeAsyncIterator()

        continuation.yield(makeCustomerInfo(entitlements: [:]))
        #expect(await iterator.next()?.isPro == false)

        continuation.yield(
            makeCustomerInfo(entitlements: ["pro": makeEntitlement(id: "pro", isActive: false)])
        )
        continuation.yield(
            makeCustomerInfo(entitlements: ["pro": makeEntitlement(id: "pro", isActive: true)])
        )
        continuation.finish()

        var received: [EntitlementSnapshot] = []
        while let snapshot = await iterator.next() {
            received.append(snapshot)
        }
        #expect(received.last?.isPro == true)
    }

    @Test("Cancelling the consumer terminates the upstream iteration")
    func consumerCancellationPropagates() async {
        let (upstream, continuation) = AsyncStream<CustomerInfo>.makeStream()
        let (upstreamEnded, endedContinuation) = AsyncStream<Void>.makeStream()
        continuation.onTermination = { _ in endedContinuation.finish() }

        let mapped = RevenueCatPaywallService.mapStream(
            upstream,
            entitlementID: "pro",
            permanentLicenseEntitlementID: nil
        )
        let (received, receivedContinuation) = AsyncStream<Void>.makeStream()
        let consumer = Task {
            for await _ in mapped { receivedContinuation.yield() }
        }

        continuation.yield(makeCustomerInfo(entitlements: [:]))
        for await _ in received { break }
        consumer.cancel()

        for await _ in upstreamEnded {}
        await consumer.value
    }

    @Test("Cancelling the consumer before the stream subscribes leaves no subscription open")
    func cancellationBeforeSubscribing() async {
        let gate = RevenueCatIdentityOperationGate()
        _ = await gate.acquire()
        let counter = SubscriptionCounter()
        let (mapped, taskEnded) = makeObservedStream(subscribe: counter.subscribe, identityGate: gate)
        let consumer = Task {
            for await _ in mapped {}
        }

        consumer.cancel()
        await consumer.value
        #expect(counter.opened == 0)

        await gate.release()
        for await _ in taskEnded {}
        #expect(counter.opened == 0)
    }

    private func makeObservedStream(
        subscribe: @escaping @Sendable () -> AsyncStream<CustomerInfo>,
        identityGate: RevenueCatIdentityOperationGate
    ) -> (AsyncStream<EntitlementSnapshot>, AsyncStream<Void>) {
        let signal = ReleaseSignal()
        let mapped = RevenueCatPaywallService.mapStream(
            subscribe: { withExtendedLifetime(signal) { subscribe() } },
            appUserID: { "test-user" },
            cachedCustomerInfo: { nil },
            identityGate: identityGate,
            entitlementID: "pro",
            permanentLicenseEntitlementID: nil
        )
        return (mapped, signal.released)
    }
}

private final class SubscriptionCounter: Sendable {
    private let counts = Mutex((opened: 0, ended: 0))

    var opened: Int { counts.withLock { $0.opened } }
    var ended: Int { counts.withLock { $0.ended } }

    @Sendable func subscribe() -> AsyncStream<CustomerInfo> {
        let (stream, continuation) = AsyncStream<CustomerInfo>.makeStream()
        continuation.onTermination = { _ in self.counts.withLock { $0.ended += 1 } }
        counts.withLock { $0.opened += 1 }
        return stream
    }
}

private final class ReleaseSignal: Sendable {
    let released: AsyncStream<Void>
    private let continuation: AsyncStream<Void>.Continuation

    init() {
        (released, continuation) = AsyncStream<Void>.makeStream()
    }

    deinit {
        continuation.finish()
    }
}

// MARK: - Helpers

func makeCustomerInfo(
    entitlements: [String: EntitlementInfo],
    verification: VerificationResult = .verified,
    requestDate: Date = Date(),
    originalAppUserId: String = "test-user"
) -> CustomerInfo {
    CustomerInfo(
        entitlements: EntitlementInfos(entitlements: entitlements, verification: verification),
        requestDate: requestDate,
        firstSeen: Date(),
        originalAppUserId: originalAppUserId
    )
}

func makeEntitlement(
    id: String,
    isActive: Bool,
    verification: VerificationResult = .verified
) -> EntitlementInfo {
    EntitlementInfo(
        identifier: id,
        isActive: isActive,
        willRenew: false,
        periodType: .normal,
        store: .appStore,
        productIdentifier: "\(id).product",
        isSandbox: true,
        ownershipType: .purchased,
        verification: verification
    )
}

extension RevenueCatPaywallService {
    static func mapStream(
        _ upstream: AsyncStream<CustomerInfo>,
        entitlementID: String,
        permanentLicenseEntitlementID: String?
    ) -> AsyncStream<EntitlementSnapshot> {
        mapStream(
            subscribe: { upstream },
            appUserID: { "test-user" },
            cachedCustomerInfo: { nil },
            identityGate: RevenueCatIdentityOperationGate(),
            entitlementID: entitlementID,
            permanentLicenseEntitlementID: permanentLicenseEntitlementID
        )
    }
}

private struct ReadOnlyPaywallService: PaywallService {
    let info: CustomerInfo
    let permanentLicenseEntitlementID: String?

    func customerInfo() async throws -> EntitlementSnapshot {
        try RevenueCatPaywallService.makeSnapshot(
            from: info,
            entitlementID: "pro",
            permanentLicenseEntitlementID: permanentLicenseEntitlementID,
            freshness: .checkRequestDate(nonLive: .cache)
        )
    }
    func customerInfoStream() -> AsyncStream<EntitlementSnapshot> { AsyncStream { $0.finish() } }
    func restorePurchases() async throws -> EntitlementSnapshot { try await customerInfo() }
}

private struct StreamOnlyPaywallService: PaywallService {
    let stream: AsyncStream<EntitlementSnapshot>

    func customerInfo() async throws -> EntitlementSnapshot { throw TestError() }
    func customerInfoStream() -> AsyncStream<EntitlementSnapshot> { stream }
    func restorePurchases() async throws -> EntitlementSnapshot { throw TestError() }
}
