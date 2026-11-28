//
//  ReconcilingActionsTests.swift
//  SwiduxRevenueCatPaywallUITests
//

import SwiduxPaywall
import Testing

@testable import SwiduxRevenueCatPaywallUI

@Suite("RevenueCatPaywallModifier.reconcilingActions")
@MainActor
struct ReconcilingActionsTests {
    @Test("Entitlement arriving after a completed restore dismisses the paywall")
    func entitlementAfterRestoreDismisses() {
        let actions = RevenueCatPaywallModifier.reconcilingActions(
            from: PaywallState(isPresented: true),
            to: PaywallState(isPro: true, isPresented: true),
            restoreCompleted: true
        )
        #expect(actions == [.dismiss])
    }

    @Test("A restored permanent license also dismisses")
    func restoredPermanentLicenseDismisses() {
        let actions = RevenueCatPaywallModifier.reconcilingActions(
            from: PaywallState(isPresented: true),
            to: PaywallState(hasPermanentLicense: true, isPresented: true),
            restoreCompleted: true
        )
        #expect(actions == [.dismiss])
    }

    @Test("Entitlement arriving without a restore leaves the paywall to RevenueCatUI")
    func entitlementWithoutRestoreIsQuiet() {
        let actions = RevenueCatPaywallModifier.reconcilingActions(
            from: PaywallState(isPresented: true),
            to: PaywallState(isPro: true, isPresented: true),
            restoreCompleted: false
        )
        #expect(actions.isEmpty)
    }

    @Test("Becoming entitled with no paywall up dispatches nothing")
    func entitlementWithoutPaywallIsQuiet() {
        let actions = RevenueCatPaywallModifier.reconcilingActions(
            from: PaywallState(),
            to: PaywallState(isPro: true),
            restoreCompleted: true
        )
        #expect(actions.isEmpty)
    }

    #if os(iOS)
    @Test("A paywall request while the customer center is up dismisses the customer center")
    func paywallRequestYieldsCustomerCenter() {
        let actions = RevenueCatPaywallModifier.reconcilingActions(
            from: PaywallState(isCustomerCenterPresented: true),
            to: PaywallState(isPresented: true, isCustomerCenterPresented: true),
            restoreCompleted: false
        )
        #expect(actions == [.dismissCustomerCenter])
    }

    @Test("A customer-center request while the paywall is up is refused")
    func customerCenterRequestRefused() {
        let actions = RevenueCatPaywallModifier.reconcilingActions(
            from: PaywallState(isPresented: true),
            to: PaywallState(isPresented: true, isCustomerCenterPresented: true),
            restoreCompleted: false
        )
        #expect(actions == [.dismissCustomerCenter])
    }

    @Test("An unrelated change while both flags stay set does not re-dispatch")
    func unrelatedChangeDoesNotRedispatch() {
        let actions = RevenueCatPaywallModifier.reconcilingActions(
            from: PaywallState(isPresented: true, isCustomerCenterPresented: true),
            to: PaywallState(isPresented: true, isLoading: true, isCustomerCenterPresented: true),
            restoreCompleted: false
        )
        #expect(actions.isEmpty)
    }
    #else
    @Test("A paywall request does not discard a macOS subscription-management request")
    func paywallRequestPreservesSubscriptionManagement() {
        let actions = RevenueCatPaywallModifier.reconcilingActions(
            from: PaywallState(isCustomerCenterPresented: true),
            to: PaywallState(isPresented: true, isCustomerCenterPresented: true),
            restoreCompleted: false
        )
        #expect(actions.isEmpty)
    }

    @Test("A macOS subscription-management request is not refused while the paywall is up")
    func subscriptionManagementRequestIsPreserved() {
        let actions = RevenueCatPaywallModifier.reconcilingActions(
            from: PaywallState(isPresented: true),
            to: PaywallState(isPresented: true, isCustomerCenterPresented: true),
            restoreCompleted: false
        )
        #expect(actions.isEmpty)
    }
    #endif
}

@Suite("RevenueCatPaywallModifier.closesAfterRestore")
@MainActor
struct ClosesAfterRestoreTests {
    @Test("A restore that leaves the user entitled closes the presented paywall")
    func entitledRestoreCloses() {
        #expect(RevenueCatPaywallModifier.closesAfterRestore(PaywallState(isPro: true, isPresented: true)))
        #expect(
            RevenueCatPaywallModifier.closesAfterRestore(
                PaywallState(hasPermanentLicense: true, isPresented: true)
            )
        )
    }

    @Test("A restore that found nothing keeps the paywall up")
    func emptyRestoreStays() {
        #expect(!RevenueCatPaywallModifier.closesAfterRestore(PaywallState(isPresented: true)))
    }

    @Test("Nothing to close when the paywall isn't presented")
    func notPresentedIsQuiet() {
        #expect(!RevenueCatPaywallModifier.closesAfterRestore(PaywallState(isPro: true)))
    }

    @Test("An already-entitled user browsing for a permanent license is dismissed only if a new entitlement arrives")
    func alreadyEntitledRestoreRequiresNewEntitlement() {
        let initial = RevenueCatPaywallModifier.EntitlementPair(
            from: PaywallState(isPro: true, isPresented: true)
        )
        #expect(
            !RevenueCatPaywallModifier.closesAfterRestore(
                PaywallState(isPro: true, isPresented: true),
                presentedWith: initial
            )
        )
        #expect(
            RevenueCatPaywallModifier.closesAfterRestore(
                PaywallState(isPro: true, hasPermanentLicense: true, isPresented: true),
                presentedWith: initial
            )
        )
    }
}
