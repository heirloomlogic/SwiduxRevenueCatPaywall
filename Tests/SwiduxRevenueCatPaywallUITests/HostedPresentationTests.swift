//
//  HostedPresentationTests.swift
//  SwiduxRevenueCatPaywallUITests
//

import SwiduxPaywall
import SwiftUI
import Testing

@testable import SwiduxRevenueCatPaywallUI

#if os(macOS)
import AppKit

@Suite("Hosted macOS presentation", .serialized)
@MainActor
struct HostedMacPresentationTests {
    @Test("An initial customer-center request opens through Swidux and clears once")
    func initialCustomerCenterRequestOpensThenClears() async throws {
        let observer = PaywallState.makeObserver(
            from: PaywallState(isPresented: true, isCustomerCenterPresented: true)
        )
        var actions: [PaywallAction] = []
        let rootView = Color.clear
            .frame(width: 320, height: 240)
            .revenueCatPaywall(
                state: observer,
                onAction: { actions.append($0) }
            )
        let controller = NSHostingController(rootView: rootView)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 320, height: 240),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        window.contentViewController = controller
        window.orderFront(nil)
        defer { window.close() }

        try await waitUntil { actions.count == 2 && window.attachedSheet != nil }

        #expect(actions == [.openManageSubscriptions, .dismissCustomerCenter])
        try await Task.sleep(for: .milliseconds(100))
        #expect(actions == [.openManageSubscriptions, .dismissCustomerCenter])
    }
}
#elseif os(iOS)
import SwiduxRevenueCatPaywall
import UIKit

@Suite("Hosted iOS presentation", .serialized)
@MainActor
struct HostedIOSPresentationTests {
    @Test("An initial two-flag state presents only the paywall via PaywallStateObserver")
    func initialTwoFlagStateKeepsPaywallExclusive() async throws {
        RevenueCatPaywall.configure(apiKey: "appl_test_api_key")
        let observer = PaywallState.makeObserver(
            from: PaywallState(isPresented: true, isCustomerCenterPresented: true)
        )
        var actions: [PaywallAction] = []
        let controller = UIHostingController(
            rootView: Color.clear
                .revenueCatPaywall(
                    state: observer,
                    onAction: { actions.append($0) }
                )
        )
        let window = UIWindow(frame: UIScreen.main.bounds)
        window.rootViewController = controller
        window.makeKeyAndVisible()
        defer { window.isHidden = true }

        try await waitUntil {
            controller.presentedViewController != nil && actions == [.dismissCustomerCenter]
        }

        #expect(controller.presentedViewController?.modalPresentationStyle == .overFullScreen)
        #expect(actions == [.dismissCustomerCenter])
        try await Task.sleep(for: .milliseconds(100))
        #expect(actions == [.dismissCustomerCenter])
    }

    @Test("A hard paywall sheet disables interactive dismissal")
    func hardPaywallSheetDisablesInteractiveDismissal() async throws {
        RevenueCatPaywall.configure(apiKey: "appl_test_api_key")
        let controller = UIHostingController(
            rootView: Color.clear.revenueCatPaywall(
                state: PaywallState(isPresented: true),
                displayCloseButton: false,
                presentationStyle: .sheet,
                onAction: { _ in }
            )
        )
        let window = UIWindow(frame: UIScreen.main.bounds)
        window.rootViewController = controller
        window.makeKeyAndVisible()
        defer { window.isHidden = true }

        try await waitUntil { controller.presentedViewController != nil }

        #expect(controller.presentedViewController?.isModalInPresentation == true)
    }

    @Test("Changing horizontalSizeClass under .automatic preserves host content state")
    func sizeClassChangePreservesHostState() async throws {
        let observedToken = SizeClassStateBox()
        let host = SizeClassToggleHost(observedToken: observedToken)
        let controller = UIHostingController(rootView: host)
        let window = UIWindow(frame: UIScreen.main.bounds)
        window.rootViewController = controller
        window.makeKeyAndVisible()
        defer { window.isHidden = true }

        try await waitUntil { observedToken.firstToken != nil }
        let initialToken = try #require(observedToken.firstToken)
        observedToken.toggleSizeClass?()
        try await waitUntil { observedToken.sizeClassChanges == 1 }

        #expect(
            observedToken.latestToken == initialToken,
            "Flipping horizontalSizeClass must not reset host @State."
        )
    }
}

@MainActor
private final class SizeClassStateBox {
    var firstToken: UUID?
    var latestToken: UUID?
    var sizeClassChanges = 0
    var toggleSizeClass: (() -> Void)?
}

private struct SizeClassToggleHost: View {
    let observedToken: SizeClassStateBox
    @State private var sizeClass: UserInterfaceSizeClass = .compact

    var body: some View {
        StateIdentityProbe(observedToken: observedToken)
            .revenueCatPaywall(
                state: PaywallState(),
                presentationStyle: .automatic,
                onAction: { _ in }
            )
            .environment(\.horizontalSizeClass, sizeClass)
            .onAppear {
                observedToken.toggleSizeClass = {
                    sizeClass = (sizeClass == .compact) ? .regular : .compact
                    observedToken.sizeClassChanges += 1
                }
            }
    }
}

private struct StateIdentityProbe: View {
    let observedToken: SizeClassStateBox
    @State private var token = UUID()

    var body: some View {
        Color.clear
            .onAppear {
                if observedToken.firstToken == nil { observedToken.firstToken = token }
                observedToken.latestToken = token
            }
            .onChange(of: token) { _, newValue in
                observedToken.latestToken = newValue
            }
    }
}
#endif

@MainActor
private func waitUntil(
    timeout: Duration = .seconds(5),
    condition: @escaping @MainActor () -> Bool
) async throws {
    let clock = ContinuousClock()
    let deadline = clock.now.advanced(by: timeout)
    while !condition(), clock.now < deadline {
        try await Task.sleep(for: .milliseconds(20))
    }
    #expect(condition(), "Timed out waiting for hosted presentation")
}
