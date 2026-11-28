//
//  RevenueCatPaywallEvent.swift
//  SwiduxRevenueCatPaywallUI
//

import Foundation
import RevenueCat

/// A purchase, restore, cancellation, or failure reported by the bundled paywall.
public enum RevenueCatPaywallEvent: Sendable, Equatable, Hashable {
    /// A purchase completed, including StoreKit identifiers when RevenueCat supplied a transaction.
    case purchaseCompleted(RevenueCatPaywallPurchaseResult)
    /// The customer cancelled a purchase.
    case purchaseCancelled
    /// A purchase failed.
    case purchaseFailed(RevenueCatPaywallFailure)
    /// A restore completed. A successful restore can still contain no active subscriptions.
    case restoreCompleted(RevenueCatPaywallRestoreResult)
    /// A restore failed.
    case restoreFailed(RevenueCatPaywallFailure)
}

/// Foundation values reported after a completed paywall purchase.
public struct RevenueCatPaywallPurchaseResult: Sendable, Equatable, Hashable {
    /// StoreKit product identifier, or `nil` when RevenueCat did not supply a transaction (for example web checkout or `.myApp` observer mode).
    public let productIdentifier: String?
    /// StoreKit transaction identifier, or `nil` when RevenueCat did not supply a transaction.
    public let transactionIdentifier: String?
    /// Subscription product identifiers active in RevenueCat's returned customer information.
    public let activeSubscriptionProductIdentifiers: Set<String>
    /// All product identifiers present in RevenueCat's returned customer information.
    public let purchasedProductIdentifiers: Set<String>

    /// Creates a purchase result.
    ///
    /// - Parameters:
    ///   - productIdentifier: StoreKit product identifier, if available.
    ///   - transactionIdentifier: StoreKit transaction identifier, if available.
    ///   - activeSubscriptionProductIdentifiers: Subscription product identifiers active after the purchase.
    ///   - purchasedProductIdentifiers: All product identifiers present in customer information.
    public init(
        productIdentifier: String?,
        transactionIdentifier: String?,
        activeSubscriptionProductIdentifiers: Set<String>,
        purchasedProductIdentifiers: Set<String>
    ) {
        self.productIdentifier = productIdentifier
        self.transactionIdentifier = transactionIdentifier
        self.activeSubscriptionProductIdentifiers = activeSubscriptionProductIdentifiers
        self.purchasedProductIdentifiers = purchasedProductIdentifiers
    }
}

/// Foundation values reported after a completed restore.
public struct RevenueCatPaywallRestoreResult: Sendable, Equatable, Hashable {
    /// Subscription product identifiers active in RevenueCat's returned customer information.
    public let activeSubscriptionProductIdentifiers: Set<String>
    /// All product identifiers present in RevenueCat's returned customer information.
    public let purchasedProductIdentifiers: Set<String>

    /// Creates a restore result.
    ///
    /// - Parameters:
    ///   - activeSubscriptionProductIdentifiers: Subscription product identifiers active after restore.
    ///   - purchasedProductIdentifiers: All product identifiers present in customer information.
    public init(
        activeSubscriptionProductIdentifiers: Set<String>,
        purchasedProductIdentifiers: Set<String>
    ) {
        self.activeSubscriptionProductIdentifiers = activeSubscriptionProductIdentifiers
        self.purchasedProductIdentifiers = purchasedProductIdentifiers
    }
}

/// Stable error fields reported by a failed paywall purchase or restore.
public struct RevenueCatPaywallFailure: Error, LocalizedError, Sendable, Equatable, Hashable {
    /// The error domain.
    public let domain: String
    /// The error code.
    public let code: Int
    /// The localized error description available when the failure occurred. Treat this string as private in logs and analytics because provider errors may include request details such as the app user ID.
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
public typealias RevenueCatPaywallEventHandler = @MainActor @Sendable (RevenueCatPaywallEvent) -> Void

extension RevenueCatPaywallEvent {
    static func purchaseCompleted(
        transaction: StoreTransaction?,
        customerInfo: CustomerInfo
    ) -> Self {
        .purchaseCompleted(
            RevenueCatPaywallPurchaseResult(
                productIdentifier: transaction?.productIdentifier,
                transactionIdentifier: transaction?.transactionIdentifier,
                activeSubscriptionProductIdentifiers: customerInfo.activeSubscriptions,
                purchasedProductIdentifiers: customerInfo.allPurchasedProductIdentifiers
            )
        )
    }

    static func restoreCompleted(customerInfo: CustomerInfo) -> Self {
        .restoreCompleted(
            RevenueCatPaywallRestoreResult(
                activeSubscriptionProductIdentifiers: customerInfo.activeSubscriptions,
                purchasedProductIdentifiers: customerInfo.allPurchasedProductIdentifiers
            )
        )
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
