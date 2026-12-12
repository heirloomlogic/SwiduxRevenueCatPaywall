//
//  PaywallEventTests.swift
//  SwiduxRevenueCatPaywallUITests
//

import Foundation
import RevenueCat
import SwiduxRevenueCatPaywall
import Testing

@testable import SwiduxRevenueCatPaywallUI

@Suite("RevenueCatPaywallEvent mapping")
@MainActor
struct PaywallEventTests {
    @Test("Purchase started maps the package product identifier")
    func purchaseStartedMapsPackageIdentifier() {
        let product = TestStoreProduct(
            localizedTitle: "Pro Monthly",
            price: 4.99,
            currencyCode: "USD",
            localizedPriceString: "$4.99",
            productIdentifier: "pro.monthly",
            productType: .autoRenewableSubscription,
            localizedDescription: "Monthly subscription",
            locale: Locale(identifier: "en_US")
        ).toStoreProduct()
        let package = Package(
            identifier: "$rc_monthly",
            packageType: .monthly,
            storeProduct: product,
            offeringIdentifier: "default",
            webCheckoutUrl: nil
        )

        #expect(
            RevenueCatPaywallEvent.purchaseStarted(package: package)
                == .purchaseStarted(productIdentifier: "pro.monthly")
        )
    }

    @Test("Purchase completion keeps Foundation transaction identifiers")
    func purchaseCompletionMapsIdentifiers() {
        let transaction = StoreTransaction(
            productIdentifier: "pro.monthly",
            purchaseDate: Date(timeIntervalSince1970: 100),
            transactionIdentifier: "transaction-42"
        )

        #expect(
            RevenueCatPaywallEvent.purchaseCompleted(transaction: transaction)
                == .purchaseCompleted(
                    productIdentifier: "pro.monthly",
                    transactionIdentifier: "transaction-42"
                )
        )
        #expect(
            RevenueCatPaywallEvent.purchaseCompleted(transaction: nil)
                == .purchaseCompleted(productIdentifier: nil, transactionIdentifier: nil)
        )
    }

    @Test("Restore completion respects verification mode and per-entitlement status")
    func restoreCompletionChecksActiveAndVerification() {
        let activeVerified = makeCustomerInfo(
            collectionVerification: .verified,
            entitlements: [("pro", true, .verified)]
        )
        let activeOnDevice = makeCustomerInfo(
            collectionVerification: .verifiedOnDevice,
            entitlements: [("pro", true, .verifiedOnDevice)]
        )
        let activeNotRequested = makeCustomerInfo(
            collectionVerification: .notRequested,
            entitlements: [("pro", true, .notRequested)]
        )
        let perEntitlementFailed = makeCustomerInfo(
            collectionVerification: .verified,
            entitlements: [("pro", true, .failed)]
        )
        let collectionFailed = makeCustomerInfo(
            collectionVerification: .failed,
            entitlements: [("pro", true, .failed)]
        )
        let empty = makeCustomerInfo(collectionVerification: .verified, entitlements: [])

        #expect(
            RevenueCatPaywallEvent.restoreCompleted(
                customerInfo: activeVerified,
                verificationMode: .informational
            ) == .restoreCompleted(hasActiveEntitlements: true)
        )
        #expect(
            RevenueCatPaywallEvent.restoreCompleted(
                customerInfo: activeOnDevice,
                verificationMode: .informational
            ) == .restoreCompleted(hasActiveEntitlements: true)
        )
        #expect(
            RevenueCatPaywallEvent.restoreCompleted(
                customerInfo: activeNotRequested,
                verificationMode: .informational
            ) == .restoreCompleted(hasActiveEntitlements: false)
        )
        #expect(
            RevenueCatPaywallEvent.restoreCompleted(
                customerInfo: activeNotRequested,
                verificationMode: .disabled
            ) == .restoreCompleted(hasActiveEntitlements: true)
        )
        #expect(
            RevenueCatPaywallEvent.restoreCompleted(
                customerInfo: perEntitlementFailed,
                verificationMode: .informational
            ) == .restoreCompleted(hasActiveEntitlements: false)
        )
        #expect(
            RevenueCatPaywallEvent.restoreCompleted(
                customerInfo: perEntitlementFailed,
                verificationMode: .disabled
            ) == .restoreCompleted(hasActiveEntitlements: false)
        )
        #expect(
            RevenueCatPaywallEvent.restoreCompleted(
                customerInfo: collectionFailed,
                verificationMode: .informational
            ) == .restoreCompleted(hasActiveEntitlements: false)
        )
        #expect(
            RevenueCatPaywallEvent.restoreCompleted(
                customerInfo: empty,
                verificationMode: .informational
            ) == .restoreCompleted(hasActiveEntitlements: false)
        )
    }

    @Test("Failures and all lifecycle events support Equatable, LocalizedError, and Hashable")
    func failuresAndLifecycleEventsAreHashable() throws {
        let error = NSError(
            domain: "StoreKitError",
            code: 19,
            userInfo: [NSLocalizedDescriptionKey: "Payment failed"]
        )
        let failure = RevenueCatPaywallFailure(
            domain: "StoreKitError",
            code: 19,
            message: "Payment failed"
        )
        let url = try #require(URL(string: "https://example.com/terms"))
        let events: Set<RevenueCatPaywallEvent> = [
            .purchaseStarted(productIdentifier: "pro.monthly"),
            .purchaseCompleted(productIdentifier: "pro.monthly", transactionIdentifier: "tx-1"),
            .purchaseCancelled,
            .purchaseFailed(error),
            .restoreStarted,
            .restoreCompleted(hasActiveEntitlements: true),
            .restoreFailed(error),
            .webCheckoutOpened,
            .urlOpened(url),
        ]

        #expect(RevenueCatPaywallEvent.purchaseFailed(error) == .purchaseFailed(failure))
        #expect(RevenueCatPaywallEvent.restoreFailed(error) == .restoreFailed(failure))
        #expect(failure.localizedDescription == "Payment failed")
        #expect(events.count == 9)
        #expect(events.contains(.purchaseFailed(failure)))
        #expect(events.contains(.urlOpened(url)))
    }
}

private func makeCustomerInfo(
    collectionVerification: VerificationResult,
    entitlements: [(id: String, isActive: Bool, verification: VerificationResult)]
) -> CustomerInfo {
    let now = Date()
    let mapped = Dictionary(
        uniqueKeysWithValues: entitlements.map { entry in
            (
                entry.id,
                EntitlementInfo(
                    identifier: entry.id,
                    isActive: entry.isActive,
                    willRenew: true,
                    periodType: .normal,
                    store: .appStore,
                    productIdentifier: "\(entry.id).annual",
                    isSandbox: true,
                    ownershipType: .purchased,
                    verification: entry.verification
                )
            )
        }
    )
    return CustomerInfo(
        entitlements: EntitlementInfos(entitlements: mapped, verification: collectionVerification),
        requestDate: now,
        firstSeen: now,
        originalAppUserId: "test-user"
    )
}
