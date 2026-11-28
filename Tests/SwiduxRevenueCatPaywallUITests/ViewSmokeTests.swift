//
//  ViewSmokeTests.swift
//  SwiduxRevenueCatPaywallUITests
//

import SwiduxPaywall
import SwiduxRevenueCatPaywall
import SwiftUI
import Testing

@testable import SwiduxRevenueCatPaywallUI

@Suite("View smoke tests", .serialized)
@MainActor
struct ViewSmokeTests {
    @Test("revenueCatPaywall(state:onAction:) composes with PaywallState and PaywallStateObserver")
    func revenueCatPaywallComposesForBothStateTypes() {
        let observer = PaywallState.makeObserver(from: PaywallState())
        _ = EmptyView().revenueCatPaywall(state: PaywallState(), onAction: { _ in })
        _ = EmptyView().revenueCatPaywall(
            state: observer,
            offeringIdentifier: "winback",
            displayCloseButton: false,
            presentationStyle: .sheet,
            onEvent: { _ in },
            onAction: { _ in }
        )
    }

    #if os(macOS)
    @Test("Escape dismisses only when the close button is available")
    func escapeRespectsHardPaywall() {
        var dismissals = 0
        ResolvedOfferingPaywallView.handleExitCommand(
            displayCloseButton: true,
            onRequestDismiss: { dismissals += 1 }
        )
        ResolvedOfferingPaywallView.handleExitCommand(
            displayCloseButton: false,
            onRequestDismiss: { dismissals += 1 }
        )

        #expect(dismissals == 1)
    }
    #endif
}
