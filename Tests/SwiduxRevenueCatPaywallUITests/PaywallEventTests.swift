//
//  PaywallEventTests.swift
//  SwiduxRevenueCatPaywallUITests
//

import Foundation
import RevenueCat
import Testing

@testable import SwiduxRevenueCatPaywallUI

@Suite("RevenueCatPaywallEvent mapping")
@MainActor
struct PaywallEventTests {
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

    @Test("Restore completion reports active verified entitlements only")
    func restoreCompletionChecksActiveAndVerification() {
        let now = Date()
        let active = CustomerInfo(
            entitlements: EntitlementInfos(
                entitlements: [
                    "pro": EntitlementInfo(
                        identifier: "pro",
                        isActive: true,
                        willRenew: true,
                        periodType: .normal,
                        store: .appStore,
                        productIdentifier: "pro.annual",
                        isSandbox: true,
                        ownershipType: .purchased,
                        verification: .verified
                    )
                ],
                verification: .verified
            ),
            requestDate: now,
            firstSeen: now,
            originalAppUserId: "test-user"
        )
        let forged = CustomerInfo(
            entitlements: EntitlementInfos(
                entitlements: [
                    "pro": EntitlementInfo(
                        identifier: "pro",
                        isActive: true,
                        willRenew: true,
                        periodType: .normal,
                        store: .appStore,
                        productIdentifier: "pro.annual",
                        isSandbox: true,
                        ownershipType: .purchased,
                        verification: .failed
                    )
                ],
                verification: .failed
            ),
            requestDate: now,
            firstSeen: now,
            originalAppUserId: "test-user"
        )
        let empty = CustomerInfo(
            entitlements: EntitlementInfos(entitlements: [:], verification: .verified),
            requestDate: now,
            firstSeen: now,
            originalAppUserId: "test-user"
        )

        #expect(
            RevenueCatPaywallEvent.restoreCompleted(customerInfo: active)
                == .restoreCompleted(hasActiveEntitlements: true)
        )
        #expect(
            RevenueCatPaywallEvent.restoreCompleted(customerInfo: forged)
                == .restoreCompleted(hasActiveEntitlements: false)
        )
        #expect(
            RevenueCatPaywallEvent.restoreCompleted(customerInfo: empty)
                == .restoreCompleted(hasActiveEntitlements: false)
        )
    }

    @Test("Failures keep stable NSError fields, LocalizedError, and Hashable")
    func failureMapsNSErrorFields() {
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

        #expect(RevenueCatPaywallEvent.purchaseFailed(error) == .purchaseFailed(failure))
        #expect(RevenueCatPaywallEvent.restoreFailed(error) == .restoreFailed(failure))
        #expect(failure.localizedDescription == "Payment failed")
        #expect(Set([RevenueCatPaywallEvent.purchaseFailed(error)]).contains(.purchaseFailed(failure)))
    }
}
