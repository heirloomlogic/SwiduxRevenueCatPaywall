//
//  RevenueCatPaywallEvent.swift
//  SwiduxRevenueCatPaywallUI
//

public import Foundation
import RevenueCat
import SwiduxRevenueCatPaywall

/// A purchase, restore, cancellation, link, or failure reported by the bundled paywall.
public enum RevenueCatPaywallEvent: Sendable, Equatable, Hashable {
    /// A purchase flow started for the specified product identifier.
    case purchaseStarted(productIdentifier: String)
    /// A purchase completed, including StoreKit identifiers when RevenueCat supplied a transaction.
    case purchaseCompleted(productIdentifier: String?, transactionIdentifier: String?)
    /// The customer cancelled a purchase.
    case purchaseCancelled
    /// A purchase failed.
    case purchaseFailed(RevenueCatPaywallFailure)
    /// A restore flow started.
    case restoreStarted
    /// A restore completed. `hasActiveEntitlements` is `true` when at least one active entitlement
    /// passed the configured verification policy.
    case restoreCompleted(hasActiveEntitlements: Bool)
    /// A restore failed.
    case restoreFailed(RevenueCatPaywallFailure)
    /// The customer opened an external web checkout flow from the paywall.
    case webCheckoutOpened
    /// The paywall opened a URL (for example, terms of service or privacy policy).
    case urlOpened(URL)
}

/// Stable error fields reported by a failed paywall purchase or restore.
public struct RevenueCatPaywallFailure: Error, LocalizedError, Sendable, Equatable, Hashable {
    /// The error domain.
    public let domain: String
    /// The error code.
    public let code: Int
    /// The localized error description available when the failure occurred. Treat this string as
    /// private in logs and analytics because provider errors may include request details such as
    /// the app user ID.
    public let message: String

    /// The localized error description matching ``message``.
    public var errorDescription: String? { message }

    /// Creates a failure value.
    ///
    /// - Parameters:
    ///   - domain: The error domain.
    ///   - code: The numeric error code.
    ///   - message: The localized error description.
    public init(domain: String, code: Int, message: String) {
        self.domain = domain
        self.code = code
        self.message = message
    }
}

/// Receives events generated inside the package-owned presentation boundary.
public typealias RevenueCatPaywallEventHandler = @MainActor (RevenueCatPaywallEvent) -> Void

extension RevenueCatPaywallEvent {
    static func purchaseStarted(package: Package) -> Self {
        .purchaseStarted(productIdentifier: package.storeProduct.productIdentifier)
    }

    static func purchaseCompleted(transaction: StoreTransaction?) -> Self {
        .purchaseCompleted(
            productIdentifier: transaction?.productIdentifier,
            transactionIdentifier: transaction?.transactionIdentifier
        )
    }

    static func restoreCompleted(
        customerInfo: CustomerInfo,
        verificationMode: RevenueCatPaywall.EntitlementVerification = RevenueCatPaywall.entitlementVerification
    ) -> Self {
        let hasActive =
            RevenueCatPaywall.isVerificationAccepted(
                customerInfo.entitlements.verification,
                mode: verificationMode
            )
            && customerInfo.entitlements.active.values.contains {
                RevenueCatPaywall.isVerificationAccepted($0.verification, mode: verificationMode)
            }
        return .restoreCompleted(hasActiveEntitlements: hasActive)
    }

    static func purchaseFailed(_ error: NSError) -> Self {
        .purchaseFailed(RevenueCatPaywallFailure(error))
    }

    static func restoreFailed(_ error: NSError) -> Self {
        .restoreFailed(RevenueCatPaywallFailure(error))
    }
}

extension RevenueCatPaywallFailure {
    fileprivate init(_ error: NSError) {
        self.init(domain: error.domain, code: error.code, message: error.localizedDescription)
    }
}
