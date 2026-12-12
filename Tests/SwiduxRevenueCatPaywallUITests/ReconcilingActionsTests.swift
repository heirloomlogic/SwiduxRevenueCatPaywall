//
//  ReconcilingActionsTests.swift
//  SwiduxRevenueCatPaywallUITests
//

import Foundation
import SwiduxPaywall
import Testing

@testable import SwiduxRevenueCatPaywallUI

@Suite("RevenueCatPaywallModifier.reconcilingActions")
@MainActor
struct ReconcilingActionsTests {
    private let activeTrial = TrialStatus.active(
        startedAt: Date(timeIntervalSince1970: 1_000),
        expiresAt: Date(timeIntervalSince1970: 10_000)
    )

    @Test("Entitlement arriving after a completed restore dismisses the paywall")
    func entitlementAfterRestoreDismisses() {
        let actions = RevenueCatPaywallModifier.reconcilingActions(
            from: PaywallState(requestedReason: "pro"),
            to: PaywallState(isPro: true, requestedReason: "pro"),
            restoreCompleted: true
        )
        #expect(actions == [.dismiss])
    }

    @Test("Restoring an active trial or upgrading trial to paid pro dismisses the paywall")
    func trialAndPaidUpgradeRestoreDismisses() {
        let trialRestored = RevenueCatPaywallModifier.reconcilingActions(
            from: PaywallState(requestedReason: "pro"),
            to: PaywallState(isPro: true, trial: activeTrial, requestedReason: "pro"),
            restoreCompleted: true
        )
        #expect(trialRestored == [.dismiss])

        let upgradedFromTrialToPaid = RevenueCatPaywallModifier.reconcilingActions(
            from: PaywallState(isPro: true, trial: activeTrial, requestedReason: "pro"),
            to: PaywallState(isPro: true, trial: .none, requestedReason: "pro"),
            restoreCompleted: true
        )
        #expect(upgradedFromTrialToPaid == [.dismiss])
    }

    @Test("A restored permanent license also dismisses, including alongside an existing subscription")
    func restoredPermanentLicenseDismisses() {
        let fromFree = RevenueCatPaywallModifier.reconcilingActions(
            from: PaywallState(requestedReason: "pro"),
            to: PaywallState(hasPermanentLicense: true, requestedReason: "pro"),
            restoreCompleted: true
        )
        let alongsidePro = RevenueCatPaywallModifier.reconcilingActions(
            from: PaywallState(isPro: true, requestedReason: "pro"),
            to: PaywallState(isPro: true, hasPermanentLicense: true, requestedReason: "pro"),
            restoreCompleted: true
        )
        #expect(fromFree == [.dismiss])
        #expect(alongsidePro == [.dismiss])
    }

    @Test("Already-entitled user restoring with no new entitlement stays open")
    func alreadyEntitledNoOpRestoreStaysOpen() {
        let actions = RevenueCatPaywallModifier.reconcilingActions(
            from: PaywallState(isPro: true, requestedReason: "pro"),
            to: PaywallState(isPro: true, requestedReason: "pro"),
            restoreCompleted: true
        )
        #expect(actions.isEmpty)
    }

    @Test("Entitlement arriving without a restore leaves the paywall to RevenueCatUI")
    func entitlementWithoutRestoreIsQuiet() {
        let actions = RevenueCatPaywallModifier.reconcilingActions(
            from: PaywallState(requestedReason: "pro"),
            to: PaywallState(isPro: true, requestedReason: "pro"),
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
            to: PaywallState(requestedReason: "pro", isCustomerCenterPresented: true),
            restoreCompleted: false
        )
        #expect(actions == [.dismissCustomerCenter])
    }

    @Test("A customer-center request while the paywall is up is refused")
    func customerCenterRequestRefused() {
        let actions = RevenueCatPaywallModifier.reconcilingActions(
            from: PaywallState(requestedReason: "pro"),
            to: PaywallState(requestedReason: "pro", isCustomerCenterPresented: true),
            restoreCompleted: false
        )
        #expect(actions == [.dismissCustomerCenter])
    }

    @Test("An unrelated change while both flags stay set does not re-dispatch")
    func unrelatedChangeDoesNotRedispatch() {
        let actions = RevenueCatPaywallModifier.reconcilingActions(
            from: PaywallState(requestedReason: "pro", isCustomerCenterPresented: true),
            to: PaywallState(requestedReason: "pro", isLoading: true, isCustomerCenterPresented: true),
            restoreCompleted: false
        )
        #expect(actions.isEmpty)
    }
    #else
    @Test("A paywall request does not discard an external subscription-management request")
    func paywallRequestPreservesSubscriptionManagement() {
        let actions = RevenueCatPaywallModifier.reconcilingActions(
            from: PaywallState(isCustomerCenterPresented: true),
            to: PaywallState(requestedReason: "pro", isCustomerCenterPresented: true),
            restoreCompleted: false
        )
        #expect(actions.isEmpty)
    }

    @Test("An external subscription-management request is not refused while the paywall is up")
    func subscriptionManagementRequestIsPreserved() {
        let actions = RevenueCatPaywallModifier.reconcilingActions(
            from: PaywallState(requestedReason: "pro"),
            to: PaywallState(requestedReason: "pro", isCustomerCenterPresented: true),
            restoreCompleted: false
        )
        #expect(actions.isEmpty)
    }
    #endif
}

@Suite("RevenueCatPaywallModifier.closesAfterRestore")
@MainActor
struct ClosesAfterRestoreTests {
    private let activeTrial = TrialStatus.active(
        startedAt: Date(timeIntervalSince1970: 1_000),
        expiresAt: Date(timeIntervalSince1970: 10_000)
    )

    @Test("A restore that leaves an unentitled user entitled closes the presented paywall")
    func entitledRestoreCloses() {
        #expect(
            RevenueCatPaywallModifier.closesAfterRestore(
                PaywallState(isPro: true, requestedReason: "pro")
            )
        )
        #expect(
            RevenueCatPaywallModifier.closesAfterRestore(
                PaywallState(hasPermanentLicense: true, requestedReason: "pro")
            )
        )
        #expect(
            RevenueCatPaywallModifier.closesAfterRestore(
                PaywallState(isPro: true, trial: activeTrial, requestedReason: "pro")
            )
        )
    }

    @Test("A restore that found nothing keeps the paywall up")
    func emptyRestoreStays() {
        #expect(
            !RevenueCatPaywallModifier.closesAfterRestore(
                PaywallState(requestedReason: "pro")
            )
        )
    }

    @Test("Nothing to close when the paywall isn't presented")
    func notPresentedIsQuiet() {
        #expect(!RevenueCatPaywallModifier.closesAfterRestore(PaywallState(isPro: true)))
    }

    @Test("Already-entitled user restoring stays open unless a higher tier or paid upgrade arrived")
    func alreadyEntitledClosesOnlyWhenTierUpgraded() {
        let initialPro = RevenueCatPaywallModifier.EntitlementSnapshotState(
            from: PaywallState(isPro: true, requestedReason: "pro")
        )
        #expect(
            !RevenueCatPaywallModifier.closesAfterRestore(
                PaywallState(isPro: true, requestedReason: "pro"),
                presentedWith: initialPro
            )
        )
        #expect(
            RevenueCatPaywallModifier.closesAfterRestore(
                PaywallState(isPro: true, hasPermanentLicense: true, requestedReason: "pro"),
                presentedWith: initialPro
            )
        )

        let initialTrial = RevenueCatPaywallModifier.EntitlementSnapshotState(
            from: PaywallState(isPro: true, trial: activeTrial, requestedReason: "pro")
        )
        #expect(
            !RevenueCatPaywallModifier.closesAfterRestore(
                PaywallState(isPro: true, trial: activeTrial, requestedReason: "pro"),
                presentedWith: initialTrial
            )
        )
        #expect(
            RevenueCatPaywallModifier.closesAfterRestore(
                PaywallState(isPro: true, trial: .none, requestedReason: "pro"),
                presentedWith: initialTrial
            )
        )
    }
}
