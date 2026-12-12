//
//  MainActorConsumerTests.swift
//  SwiduxRevenueCatPaywallMainActorConsumerTests
//

import Swidux
import SwiduxPaywall
import SwiduxRevenueCatPaywall
import SwiduxRevenueCatPaywallUI
import SwiftUI
import Testing

@Swidux
nonisolated struct MainActorAppState: Equatable, Sendable {
    @Slice var paywall: PaywallState = .init()
}

nonisolated enum MainActorAppAction: Sendable, Equatable {
    case paywall(PaywallAction)
}

private final class MainActorClosureBox {
    var actionCount = 0
    var eventCount = 0
}

private struct ConsumerRootView: View {
    let store: Store<MainActorAppState, MainActorAppAction>
    let box = MainActorClosureBox()

    var body: some View {
        VStack {
            Text(store.paywall.isGateSatisfied ? "Pro" : "Free")
        }
        .revenueCatPaywall(
            store: store,
            state: \.paywall,
            action: { action in
                box.actionCount += 1
                return .paywall(action)
            },
            onEvent: { _ in
                box.eventCount += 1
            }
        )
        .revenueCatPaywall(
            state: store.paywall,
            onEvent: { _ in
                box.eventCount += 1
            },
            onAction: { action in
                box.actionCount += 1
                store.send(.paywall(action))
            }
        )
    }
}

@Suite("MainActor default isolation consumer ergonomics")
struct MainActorConsumerTests {
    @Test("All public APIs compile and run under @MainActor default isolation without importing RevenueCat")
    func storePluginAndModifierWorkWithoutSDKImports() {
        #expect(!RevenueCatPaywall.isConfigured)
        #expect(RevenueCatPaywall.currentIdentity == nil)

        let service = RevenueCatPaywallService(entitlementID: "pro", permanentLicenseEntitlementID: "lifetime")
        #expect(service.entitlementID == "pro")
        #expect(service.permanentLicenseEntitlementID == "lifetime")

        let resilient = ResilientPaywallService(
            base: service,
            store: InMemoryKeyValueStore()
        )
        let paywallPlugin = PaywallPlugin<MainActorAppState, MainActorAppAction>(
            state: \.paywall,
            action: MainActorAppAction.paywall,
            extractAction: {
                if case .paywall(let action) = $0 { return action }
                return nil
            },
            service: resilient
        )
        let store = Store(
            initialState: MainActorAppState(),
            reducer: { _, _ in nil },
            plugins: [paywallPlugin]
        )
        defer { store.cancelEffects() }

        store.send(.paywall(.request(reason: "export")))
        #expect(store.paywall.isPresented)
        #expect(store.paywall.requestedReason == "export")

        store.send(.paywall(.reset))
        #expect(!store.paywall.isPresented)
        #expect(store.paywall.requestedReason == nil)

        _ = ConsumerRootView(store: store)
    }
}
