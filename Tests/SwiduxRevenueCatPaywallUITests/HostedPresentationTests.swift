//
//  HostedPresentationTests.swift
//  SwiduxRevenueCatPaywallUITests
//

import Foundation
import Swidux
import SwiduxPaywall
import SwiduxRevenueCatPaywall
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
        let cleanupDefaults = configureHostedTestPurchases()
        defer { cleanupDefaults() }
        let observer = PaywallState.makeObserver(
            from: PaywallState(requestedReason: "pro", isCustomerCenterPresented: true)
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
import UIKit

@Suite("Hosted iOS presentation", .serialized)
@MainActor
struct HostedIOSPresentationTests {
    @Test("An initial two-flag state presents only the paywall via PaywallStateObserver")
    func initialTwoFlagStateKeepsPaywallExclusive() async throws {
        let cleanupDefaults = configureHostedTestPurchases()
        defer { cleanupDefaults() }
        let observer = PaywallState.makeObserver(
            from: PaywallState(requestedReason: "pro", isCustomerCenterPresented: true)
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
        let cleanupDefaults = configureHostedTestPurchases()
        defer { cleanupDefaults() }
        let observer = PaywallState.makeObserver(from: PaywallState(requestedReason: "pro"))
        let controller = UIHostingController(
            rootView: Color.clear.revenueCatPaywall(
                state: observer,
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

    @Test("Rapid customer-center toggle never deadlocks paywall presentation")
    func rapidCustomerCenterToggleDoesNotDeadlockPaywall() async throws {
        let cleanupDefaults = configureHostedTestPurchases()
        defer { cleanupDefaults() }
        let plugin = PaywallPlugin<HostedToggleState, HostedToggleAction>(
            state: \.paywall,
            action: HostedToggleAction.paywall,
            extractAction: {
                if case .paywall(let action) = $0 { return action }
                return nil
            },
            service: MockPaywallService()
        )
        let store = Store(
            initialState: HostedToggleState(),
            reducer: { _, _ in nil },
            plugins: [plugin]
        )
        defer { store.cancelEffects() }

        let controller = UIHostingController(
            rootView: Color.clear.revenueCatPaywall(
                store: store,
                state: \.paywall,
                action: HostedToggleAction.paywall
            )
        )
        let window = UIWindow(frame: UIScreen.main.bounds)
        window.rootViewController = controller
        window.makeKeyAndVisible()
        defer { window.isHidden = true }

        // Flip customer center true -> false and immediately request the paywall before the
        // customer center sheet may have completed its mount transition.
        store.send(.paywall(.presentCustomerCenter))
        store.send(.paywall(.dismissCustomerCenter))
        store.send(.paywall(.request(reason: "pro")))

        try await waitUntil { controller.presentedViewController != nil }
        #expect(controller.presentedViewController?.modalPresentationStyle == .overFullScreen)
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

@Swidux
private nonisolated struct HostedToggleState: Equatable, Sendable {
    @Slice var paywall: PaywallState = .init()
}

private nonisolated enum HostedToggleAction: Sendable, Equatable {
    case paywall(PaywallAction)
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
    @State private var paywall = PaywallState.makeObserver(from: PaywallState())

    var body: some View {
        SizeClassIdentityProbe(observedToken: observedToken)
            .environment(\.horizontalSizeClass, sizeClass)
            .revenueCatPaywall(state: paywall, presentationStyle: .automatic, onAction: { _ in })
            .onAppear {
                observedToken.toggleSizeClass = {
                    sizeClass = sizeClass == .compact ? .regular : .compact
                    observedToken.sizeClassChanges += 1
                }
            }
    }
}

private struct SizeClassIdentityProbe: View {
    let observedToken: SizeClassStateBox
    @State private var token = UUID()

    var body: some View {
        Color.clear
            .onAppear {
                if observedToken.firstToken == nil {
                    observedToken.firstToken = token
                }
                observedToken.latestToken = token
            }
    }
}
#endif

@MainActor
private func waitUntil(
    timeout: Duration = .seconds(2),
    condition: @escaping @MainActor () -> Bool
) async throws {
    let clock = ContinuousClock()
    let deadline = clock.now.advanced(by: timeout)
    while !condition(), clock.now < deadline {
        try await Task.sleep(for: .milliseconds(20))
    }
    #expect(condition(), "Timed out waiting for hosted presentation")
}

@MainActor
private func configureHostedTestPurchases() -> () -> Void {
    let suiteName = "com.heirloomlogic.SwiduxRevenueCatPaywallUITests.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suiteName)
    RevenueCatPaywall.configure(apiKey: "appl_test_api_key", userDefaults: defaults)
    return {
        defaults?.removePersistentDomain(forName: suiteName)
    }
}
