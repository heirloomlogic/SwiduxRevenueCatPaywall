//
//  ObserverModeHandlersTests.swift
//  SwiduxRevenueCatPaywallUITests
//

import Foundation
import RevenueCat
import StoreKit
import SwiduxRevenueCatPaywall
import Testing

@testable import SwiduxRevenueCatPaywallUI

@Suite("Observer-mode paywall handlers")
@MainActor
struct ObserverModeHandlersTests {
    @Test("RevenueCat completion mode leaves purchase handling to RevenueCatUI")
    func revenueCatModeUsesSDKHandlers() {
        let handlers = ObserverModePaywallAdapter.handlers(for: .revenueCat, purchaseLogic: nil)

        #expect(handlers.purchase == nil)
        #expect(handlers.restore == nil)
    }

    @Test("Observer mode always supplies both handlers")
    func observerModeAlwaysSuppliesHandlers() {
        let handlers = ObserverModePaywallAdapter.handlers(for: .myApp, purchaseLogic: nil)

        #expect(handlers.purchase != nil)
        #expect(handlers.restore != nil)
    }

    @Test("Missing purchase logic reports a configuration error without trapping")
    func missingPurchaseLogicReturnsError() async {
        let result = await ObserverModePaywallAdapter.purchase(
            product: nil,
            purchaseLogic: nil,
            recordPurchase: { _ in Issue.record("recordPurchase must not run") }
        )

        #expect(!result.userCancelled)
        #expect(result.error is ObserverModePaywallError)
    }

    @Test("A cancelled StoreKit purchase returns cancellation without calling recordPurchase")
    func cancelledPurchaseSkipsRecording() async {
        let result = await ObserverModePaywallAdapter.completePurchase(
            .userCancelled,
            recordPurchase: { _ in Issue.record("recordPurchase must not run for userCancelled") }
        )

        #expect(result.userCancelled)
        #expect(result.error == nil)
    }

    @Test("A pending StoreKit purchase reports pending without calling recordPurchase")
    func pendingPurchaseReportsPendingError() async {
        let result = await ObserverModePaywallAdapter.completePurchase(
            .pending,
            recordPurchase: { _ in Issue.record("recordPurchase must not run for pending") }
        )

        #expect(!result.userCancelled)
        #expect(result.error is ObserverModePaywallError)
    }

    @Test("User-cancellation errors thrown by app purchase logic map to cancellation")
    func thrownCancellationErrorsMapToCancelled() {
        #expect(ObserverModePaywallAdapter.isUserCancellation(CancellationError()))
        #expect(ObserverModePaywallAdapter.isUserCancellation(StoreKitError.userCancelled))
        #expect(ObserverModePaywallAdapter.isUserCancellation(SKError(.paymentCancelled)))
        #expect(!ObserverModePaywallAdapter.isUserCancellation(TestError.expected))
    }

    @Test("Observer-mode restore rejects failed verification and checks active entitlements or subscriptions")
    func restoreSucceededValidatesVerificationAndActiveAccess() throws {
        let now = Date()
        let verifiedPro = CustomerInfo(
            entitlements: EntitlementInfos(
                entitlements: [
                    "pro": EntitlementInfo(
                        identifier: "pro",
                        isActive: true,
                        willRenew: true,
                        periodType: .normal,
                        store: .appStore,
                        productIdentifier: "pro.monthly",
                        isSandbox: true,
                        ownershipType: .purchased,
                        verification: .verified
                    )
                ],
                verification: .verified
            ),
            requestDate: now,
            firstSeen: now,
            originalAppUserId: "user-1"
        )
        #expect(try ObserverModePaywallAdapter.restoreSucceeded(from: verifiedPro))

        let forged = CustomerInfo(
            entitlements: EntitlementInfos(entitlements: [:], verification: .failed),
            expirationDatesByProductId: ["pro.monthly": now.addingTimeInterval(3600)],
            requestDate: now,
            firstSeen: now,
            originalAppUserId: "user-1"
        )
        #expect(throws: RevenueCatPaywallError.verificationFailed) {
            try ObserverModePaywallAdapter.restoreSucceeded(from: forged)
        }

        let consumableOnly = CustomerInfo(
            entitlements: EntitlementInfos(entitlements: [:], verification: .verified),
            allPurchasedProductIds: ["tip.jar"],
            requestDate: now,
            firstSeen: now,
            originalAppUserId: "user-1"
        )
        #expect(try !ObserverModePaywallAdapter.restoreSucceeded(from: consumableOnly))
    }

    @Test("Restore runs app logic before RevenueCat synchronization")
    func restoreRunsInOrder() async {
        let events = EventRecorder()
        let result = await ObserverModePaywallAdapter.restore(
            purchaseLogic: RevenueCatPaywallPurchaseLogic(
                purchase: { _ in .pending },
                restore: { events.append("app-restore") }
            ),
            syncPurchases: {
                events.append("revenuecat-sync")
                return true
            }
        )

        #expect(events.snapshot == ["app-restore", "revenuecat-sync"])
        #expect(result.success)
        #expect(result.error == nil)
    }

    @Test("A restore error prevents RevenueCat synchronization")
    func restoreFailureStopsBeforeSync() async {
        let events = EventRecorder()
        let result = await ObserverModePaywallAdapter.restore(
            purchaseLogic: RevenueCatPaywallPurchaseLogic(
                purchase: { _ in .pending },
                restore: { throw TestError.expected }
            ),
            syncPurchases: {
                events.append("revenuecat-sync")
                return true
            }
        )

        #expect(events.snapshot.isEmpty)
        #expect(!result.success)
        #expect(result.error is TestError)
    }
}

private enum TestError: Error {
    case expected
}

private final class EventRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var events: [String] = []

    func append(_ event: String) {
        lock.withLock { events.append(event) }
    }

    var snapshot: [String] {
        lock.withLock { events }
    }
}
