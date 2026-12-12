//
//  RevenueCatPaywallModifierTests.swift
//  SwiduxRevenueCatPaywallUITests
//

import Foundation
import SwiduxPaywall
import Testing

@testable import SwiduxRevenueCatPaywallUI

@Suite("RevenueCatPaywallModifier")
@MainActor
struct RevenueCatPaywallModifierTests {
    @Test("paywallBinding reads state.isPresented")
    func paywallBindingReadsState() {
        let presented = RevenueCatPaywallModifier(
            state: PaywallState(requestedReason: "pro"),
            onAction: { _ in }
        )
        let hidden = RevenueCatPaywallModifier(
            state: PaywallState(),
            onAction: { _ in }
        )

        #expect(presented.paywallBinding.wrappedValue)
        #expect(!hidden.paywallBinding.wrappedValue)
    }

    @Test("customerCenterBinding applies the platform presentation policy")
    func customerCenterBindingUsesPlatformPolicy() {
        let bothRequested = RevenueCatPaywallModifier(
            state: PaywallState(requestedReason: "pro", isCustomerCenterPresented: true),
            onAction: { _ in }
        )
        let centerOnly = RevenueCatPaywallModifier(
            state: PaywallState(isCustomerCenterPresented: true),
            onAction: { _ in }
        )

        #if os(iOS)
        #expect(!bothRequested.customerCenterBinding.wrappedValue)
        #else
        #expect(bothRequested.customerCenterBinding.wrappedValue)
        #endif
        #expect(centerOnly.customerCenterBinding.wrappedValue)
    }

    @Test("paywallBinding setter dispatches .dismiss only when set to false")
    func paywallBindingSetterDispatchesOnDismissal() {
        var actions: [PaywallAction] = []
        let modifier = RevenueCatPaywallModifier(
            state: PaywallState(requestedReason: "pro"),
            onAction: { actions.append($0) }
        )

        modifier.paywallBinding.wrappedValue = true
        #expect(actions.isEmpty)

        modifier.paywallBinding.wrappedValue = false
        #expect(actions == [.dismiss])
    }

    @Test("customerCenterBinding setter dispatches .dismissCustomerCenter only when set to false")
    func customerCenterBindingSetterDispatchesOnDismissal() {
        var actions: [PaywallAction] = []
        let modifier = RevenueCatPaywallModifier(
            state: PaywallState(isCustomerCenterPresented: true),
            onAction: { actions.append($0) }
        )

        modifier.customerCenterBinding.wrappedValue = true
        #expect(actions.isEmpty)

        modifier.customerCenterBinding.wrappedValue = false
        #expect(actions == [.dismissCustomerCenter])
    }

    @Test("requestedReason becomes placement unless explicit offeringIdentifier is set or reason is blank")
    func placementIdentifierRules() {
        let fromReason = RevenueCatPaywallModifier(
            state: PaywallState(requestedReason: "export"),
            onAction: { _ in }
        )
        let trimmedReason = RevenueCatPaywallModifier(
            state: PaywallState(requestedReason: "  export \n"),
            onAction: { _ in }
        )
        let overridden = RevenueCatPaywallModifier(
            state: PaywallState(requestedReason: "export"),
            offeringIdentifier: "winback",
            onAction: { _ in }
        )
        let blankReason = RevenueCatPaywallModifier(
            state: PaywallState(requestedReason: "   "),
            onAction: { _ in }
        )

        #expect(fromReason.placementIdentifier == "export")
        #expect(trimmedReason.placementIdentifier == "export")
        #expect(overridden.placementIdentifier == nil)
        #expect(blankReason.placementIdentifier == nil)
    }

    @Test("Automatic presentation uses the platform default and conforms to Hashable")
    func automaticPresentationUsesPlatformDefault() {
        #expect(Set([RevenueCatPaywallPresentationStyle.automatic, .sheet]).count == 2)
        #if os(iOS)
        #expect(
            RevenueCatPaywallPresentationStyle.automatic.resolved(horizontalSizeClass: .compact)
                == .fullScreen
        )
        #expect(
            RevenueCatPaywallPresentationStyle.automatic.resolved(horizontalSizeClass: .regular)
                == .sheet
        )
        #else
        #expect(RevenueCatPaywallPresentationStyle.automatic.resolved() == .sheet)
        #endif
    }
}
