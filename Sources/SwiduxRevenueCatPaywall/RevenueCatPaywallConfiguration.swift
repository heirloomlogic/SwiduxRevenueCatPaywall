//
//  RevenueCatPaywallConfiguration.swift
//  SwiduxRevenueCatPaywall
//

public import Foundation
import OSLog
package import RevenueCat
import Synchronization

/// Namespace for package-level configuration of the RevenueCat-backed paywall.
///
/// Downstream apps call
/// ``configure(apiKey:appUserID:userDefaults:logLevel:entitlementVerification:)`` once at launch in
/// place of `Purchases.configure(withAPIKey:)`, keeping the RevenueCat SDK out of the app target.
/// Switch users through ``RevenueCatPaywallService/logIn(appUserID:)`` and
/// ``RevenueCatPaywallService/logOut()``.
public enum RevenueCatPaywall {
    private static let logger = Logger(
        subsystem: "com.heirloomlogic.SwiduxRevenueCatPaywall",
        category: "configuration"
    )
    private static let configuredVerification = Mutex<EntitlementVerification>(.informational)

    /// Mirrors `RevenueCat.LogLevel` so callers can tune log verbosity without importing RevenueCat.
    public enum LogLevel: Equatable, Hashable, CaseIterable, Sendable {
        /// Emits all SDK diagnostics, including detailed request and cache activity.
        case verbose
        /// Emits debug diagnostics (the SDK default in Debug builds).
        case debug
        /// Emits informational events (the SDK default in Release builds).
        case info
        /// Emits warnings and errors only.
        case warn
        /// Emits errors only.
        case error

        var rcValue: RevenueCat.LogLevel {
            switch self {
            case .verbose: .verbose
            case .debug: .debug
            case .info: .info
            case .warn: .warn
            case .error: .error
            }
        }
    }

    /// Mirrors `RevenueCat.Configuration.EntitlementVerificationMode` so callers can choose
    /// entitlement verification without importing RevenueCat.
    public enum EntitlementVerification: Equatable, Hashable, CaseIterable, Sendable {
        /// No entitlement verification is performed; `.notRequested` responses are accepted.
        case disabled
        /// Entitlement responses are signature-verified (the default). ``RevenueCatPaywallService``
        /// accepts only `.verified` and `.verifiedOnDevice` results and rejects `.failed` and
        /// `.notRequested` responses.
        case informational

        var rcValue: Configuration.EntitlementVerificationMode {
            switch self {
            case .disabled: .disabled
            case .informational: .informational
            }
        }
    }

    /// Whether the underlying RevenueCat SDK has been configured.
    public static var isConfigured: Bool {
        Purchases.isConfigured
    }

    /// The active purchase identity when RevenueCat has been configured, or `nil` otherwise.
    public static var currentIdentity: RevenueCatPaywallIdentity? {
        guard Purchases.isConfigured else { return nil }
        return Purchases.shared.isAnonymous ? .anonymous : .appUserID(Purchases.shared.appUserID)
    }

    /// The verification policy recorded by
    /// ``configure(apiKey:appUserID:userDefaults:logLevel:entitlementVerification:)``.
    package static var entitlementVerification: EntitlementVerification {
        configuredVerification.withLock { $0 }
    }

    package static func isVerificationAccepted(
        _ result: VerificationResult,
        mode: EntitlementVerification = entitlementVerification
    ) -> Bool {
        switch mode {
        case .informational:
            result == .verified || result == .verifiedOnDevice
        case .disabled:
            result != .failed
        }
    }

    /// Configures the underlying purchase provider.
    ///
    /// Call once at app launch before dispatching paywall work. Main-actor isolated so the
    /// `Purchases.isConfigured` check-then-act is atomic. Repeat calls are ignored with a logged
    /// warning, which is safe for SwiftUI `App` re-instantiation and previews.
    ///
    /// Surrounding whitespace is trimmed from `apiKey`. An empty key or a secret (`sk_`) key trips
    /// an assertion in Debug builds, logs a fault in Release, and leaves RevenueCat unconfigured so
    /// secret credentials are never transmitted.
    ///
    /// - Parameters:
    ///   - apiKey: RevenueCat public SDK key.
    ///   - appUserID: Optional stable identifier for the user. Pass `nil` to let RevenueCat
    ///     generate an anonymous ID. For users who sign in after launch, use
    ///     ``RevenueCatPaywallService/logIn(appUserID:)``.
    ///   - userDefaults: Optional `UserDefaults` for RevenueCat's cache. Pass an app-group
    ///     `UserDefaults` to share state with widgets or extensions.
    ///   - logLevel: SDK log verbosity. Omit for the SDK default. Applied before configuration so
    ///     configuration diagnostics use the requested level.
    ///   - entitlementVerification: Signed entitlement verification mode. Defaults to
    ///     `.informational`. Pass `.disabled` to skip verification.
    @MainActor
    public static func configure(
        apiKey: String,
        appUserID: String? = nil,
        userDefaults: UserDefaults? = nil,
        logLevel: LogLevel? = nil,
        entitlementVerification: EntitlementVerification = .informational
    ) {
        guard !Purchases.isConfigured else {
            logger.warning(
                """
                RevenueCatPaywall.configure(apiKey:) called after Purchases was already \
                configured; the call is ignored. If this was not a SwiftUI re-instantiation, \
                check for conflicting configure calls.
                """
            )
            return
        }

        guard
            let sanitizedKey = validatedAPIKey(
                apiKey,
                onProblem: { problem in
                    logger.fault(
                        "RevenueCatPaywall.configure(apiKey:): \(problem.message, privacy: .public)"
                    )
                    assertionFailure("RevenueCatPaywall.configure(apiKey:): \(problem.message)")
                }
            )
        else {
            return
        }

        if let logLevel {
            Purchases.logLevel = logLevel.rcValue
        }
        configuredVerification.withLock { $0 = entitlementVerification }
        Purchases.configure(
            with: makeConfiguration(
                apiKey: sanitizedKey,
                appUserID: appUserID,
                userDefaults: userDefaults,
                entitlementVerification: entitlementVerification
            )
        )
    }

    // MARK: - Internal

    enum APIKeyProblem: Equatable {
        case empty
        case secret

        var message: String {
            switch self {
            case .empty:
                "The API key is empty. Pass the public SDK key from the RevenueCat dashboard."
            case .secret:
                """
                The API key is a secret (sk_) key, which must never ship in an app binary. \
                Pass the public SDK key from the RevenueCat dashboard and revoke this one.
                """
            }
        }
    }

    static func validatedAPIKey(
        _ apiKey: String,
        onProblem: (APIKeyProblem) -> Void
    ) -> String? {
        let trimmed = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if let problem = apiKeyProblem(trimmed: trimmed) {
            onProblem(problem)
            return nil
        }
        return trimmed
    }

    static func apiKeyProblem(_ apiKey: String) -> APIKeyProblem? {
        apiKeyProblem(trimmed: apiKey.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    private static func apiKeyProblem(trimmed: String) -> APIKeyProblem? {
        if trimmed.isEmpty { return .empty }
        if trimmed.lowercased().hasPrefix("sk_") { return .secret }
        return nil
    }

    static func makeConfiguration(
        apiKey: String,
        appUserID: String?,
        userDefaults: UserDefaults?,
        entitlementVerification: EntitlementVerification
    ) -> Configuration {
        var builder = Configuration.Builder(withAPIKey: apiKey)
            .with(appUserID: appUserID)
            .with(entitlementVerificationMode: entitlementVerification.rcValue)
        if let userDefaults {
            builder = builder.with(userDefaults: userDefaults)
        }
        return builder.build()
    }
}
