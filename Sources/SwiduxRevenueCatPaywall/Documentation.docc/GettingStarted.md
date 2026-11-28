# Getting Started with SwiduxRevenueCatPaywall

Add the package, configure RevenueCat, register the paywall plugin, and present the bundled sheets.

## Overview

This guide walks through the four steps to integrate `SwiduxRevenueCatPaywall` into a Swidux app: add the package, configure RevenueCat, register the plugin, and attach the UI. It is the shortest path from a wired Swidux app to a working paywall. For deeper coverage of any step, follow the linked how-tos.

This package assumes you already use Swidux. If you don't, work through Swidux's own getting-started guide first.

## Add the Package

**Xcode:** File > Add Package Dependencies, paste `https://github.com/HeirloomLogic/SwiduxRevenueCatPaywall`. Add the products you need:

- `SwiduxRevenueCatPaywall` — the `PaywallService` implementation and mock.
- `SwiduxRevenueCatPaywallUI` — adds the composed `revenueCatPaywallAndCustomerCenter` modifier and the `revenueCatPaywall` and `revenueCatCustomerCenter` primitives (depends on RevenueCatUI).

**Package.swift:**

```swift
.package(url: "https://github.com/HeirloomLogic/SwiduxRevenueCatPaywall", from: "1.0.0"),
```

```swift
.product(name: "SwiduxRevenueCatPaywall", package: "SwiduxRevenueCatPaywall"),
.product(name: "SwiduxRevenueCatPaywallUI", package: "SwiduxRevenueCatPaywall"),
```

## Configure the paywall at launch

`RevenueCatPaywallService` calls into `Purchases.shared` under the hood. Configure the paywall before constructing the store:

```swift
// MyApp.swift
import SwiduxRevenueCatPaywall
import SwiftUI

@main
struct MyApp: App {
    @State private var store: AppStore

    init() {
        RevenueCatPaywall.configure(apiKey: "your_revenuecat_api_key")
        _store = State(wrappedValue: AppStore.configured())
    }

    var body: some Scene {
        WindowGroup { ContentView().environment(store) }
    }
}
```

The service itself is safe to construct before configuration. If stored-property initialization creates the store first, configure RevenueCat before dispatching paywall actions. An early read or restore throws ``RevenueCatPaywallError/notConfigured``; an early entitlement stream finishes and can be started again after configuration. Swidux 1.9 and later clears the plugin's observation guard when that stream ends.

Pass `appUserID`, `userDefaults` (for app-group sharing with widgets), `logLevel`, `entitlementVerification` (signed entitlement verification), or `purchasesAreCompletedBy`/`storeKitVersion` (app-completed purchases) if you need them — see ``RevenueCatPaywall/configure(apiKey:appUserID:userDefaults:logLevel:entitlementVerification:purchasesAreCompletedBy:storeKitVersion:)``.

## Register the paywall plugin

Pass `RevenueCatPaywallService` to `PaywallPlugin` in your `Store.configured()` factory:

```swift
import Swidux
import SwiduxPaywall
import SwiduxRevenueCatPaywall

extension Store where State == AppState, Action == AppAction {
    static func configured() -> AppStore {
        let plugins = PluginHost<AppState, AppAction>()

        plugins.register(
            PaywallPlugin<AppState, AppAction>(
                state: \.paywall,
                action: AppAction.paywall,
                extractAction: { if case .paywall(let a) = $0 { return a }; return nil },
                service: ResilientPaywallService(
                    base: RevenueCatPaywallService(entitlementID: "pro"),
                    store: KeychainKeyValueStore(service: "com.example.myapp")
                )
            )
        )

        return Store(
            initialState: AppState(),
            reducer: AppReducer().reduce,
            plugins: plugins
        )
    }
}
```

`ResilientPaywallService` (from SwiduxPaywall) persists the last entitlement snapshot a successful read delivered. Without it, a slow or failing network at cold launch leaves `PaywallState` at its free default and gates paying users out of their features until the first successful read; with it, the last-known-good state holds until live data arrives, and the server stays authoritative — a genuine lapse is honoured on the next successful read. Wrap the RevenueCat service in it for production.

Back the cache with `KeychainKeyValueStore`, as shown, rather than `UserDefaultsKeyValueStore`. The cache vouches for a paid entitlement while RevenueCat is unreachable, and a `UserDefaults` plist is user-editable and restorable from a doctored backup; the Keychain uses OS-protected storage instead of a user-editable plist. Because `ResilientPaywallService`'s cache is not account-scoped, apps that switch purchase accounts via `logIn`/`logOut` must clear it before and after switching — see <doc:HowToImplementService#Account-changes>. On sandboxed macOS builds, ensure a valid Keychain signing/entitlement configuration is present so Keychain writes persist. See Swidux's [Security Posture](https://heirloomlogic.github.io/Swidux/documentation/swidux/securityposture) for what the cache does and does not defend against.

Start the entitlement stream on the root view so the gate reflects RevenueCat's state from launch:

```swift
struct ContentView: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        RootContent()
            .task {
                store.send(.paywall(.observeCustomerInfo))
                store.send(.paywall(.refreshCustomerInfo))
            }
    }
}
```

Gate features by reading `store.paywall.isGateSatisfied`. See <doc:HowToImplementService> for the full plugin lifecycle.

## Attach the UI

Attach the composed `revenueCatPaywallAndCustomerCenter` modifier to a root view, driven by paywall state:

```swift
import SwiduxRevenueCatPaywallUI

struct RootView: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        ContentView()
            .revenueCatPaywallAndCustomerCenter(
                state: store.paywall,
                onAction: { action in store.send(.paywall(action)) }
            )
    }
}
```

Trigger the paywall from a gated feature with `.paywall(.request(reason:))`:

```swift
Button("Export PDF") {
    if store.paywall.isGateSatisfied {
        store.send(.export(.exportPDF))
    } else {
        store.send(.paywall(.request(reason: "export-pdf")))
    }
}
```

See <doc:HowToPresentTheUI> for manual wiring with the primitive modifiers, customer-center triggering, and dismiss semantics.

## Next Steps

- <doc:HowToImplementService> — Detailed walkthrough of the service lifecycle and error handling.
- <doc:HowToAddAPermanentLicense> — Add a lifetime entitlement alongside the subscription.
- <doc:HowToPreviewAndTest> — Drive entitlement state from previews and tests.
- <doc:HowToPresentTheUI> — Wire the bundled view modifiers.
- <doc:PlatformBehavior> — Why iOS and macOS behave differently.
- <doc:EntitlementMapping> — How RevenueCat entitlements map to `EntitlementSnapshot`.
