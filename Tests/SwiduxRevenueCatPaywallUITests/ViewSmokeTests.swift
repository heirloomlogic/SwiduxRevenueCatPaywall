//
//  ViewSmokeTests.swift
//  SwiduxRevenueCatPaywallUITests
//

import Swidux
import SwiduxPaywall
import SwiduxRevenueCatPaywall
import SwiftUI
import Testing

@testable import SwiduxRevenueCatPaywallUI

@Suite("View smoke tests", .serialized)
@MainActor
struct ViewSmokeTests {
    @Test("revenueCatPaywall composes with both Store key path and PaywallStateObserver overloads")
    func revenueCatPaywallComposesForBothOverloads() {
        let plugin = PaywallPlugin<SmokeState, SmokeAction>(
            state: \.paywall,
            action: SmokeAction.paywall,
            extractAction: {
                if case .paywall(let action) = $0 { return action }
                return nil
            },
            service: MockPaywallService()
        )
        let store = Store(
            initialState: SmokeState(),
            reducer: { _, _ in nil },
            plugins: [plugin]
        )
        defer { store.cancelEffects() }

        _ = EmptyView().revenueCatPaywall(
            store: store,
            state: \.paywall,
            action: SmokeAction.paywall,
            offeringIdentifier: "winback",
            displayCloseButton: false,
            presentationStyle: .sheet,
            onEvent: { _ in }
        )

        let observer = PaywallState.makeObserver(from: PaywallState())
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

@Swidux
private nonisolated struct SmokeState: Equatable, Sendable {
    @Slice var paywall: PaywallState = .init()
}

private nonisolated enum SmokeAction: Sendable, Equatable {
    case paywall(PaywallAction)
}
