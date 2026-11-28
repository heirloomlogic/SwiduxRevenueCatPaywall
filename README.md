# SwiduxRevenueCatPaywall

**RevenueCat adapter for Swidux's `PaywallPlugin`.** Implements `PaywallService` against `Purchases.shared`, ships a controllable mock for previews and tests, and provides drop-in SwiftUI view modifiers that wrap RevenueCatUI's `PaywallView` and `CustomerCenterView` with platform-aware presentation.

## Why this package

- **Drop-in `PaywallService` conformance.** `RevenueCatPaywallService` maps `CustomerInfo` to Swidux's `EntitlementSnapshot` and forwards `customerInfoStream` so the plugin sees real-time entitlement changes.
- **Optional permanent-license entitlement.** A second entitlement ID can be checked alongside the standard pro entitlement and surfaces as `EntitlementSnapshot.hasPermanentLicense`.
- **Preview- and test-friendly mock.** `MockRevenueCatPaywallService` exposes `send(_:)` and `finish()` so tests and previews can drive entitlement transitions over time — unlike `MockPaywallService` from SwiduxPaywall, which finishes its stream immediately.
- **App-owned StoreKit 2 support.** `RevenueCatPaywall.recordPurchase(_:)` reports purchases without a RevenueCat import, and the bundled modifiers accept `RevenueCatPaywallPurchaseLogic` so `.myApp` paywalls receive both required handlers.
- Use `revenueCatPaywallAndCustomerCenter` to attach both presentation surfaces from `PaywallState`, or use the binding-driven `revenueCatPaywall` and `revenueCatCustomerCenter` primitives separately. The package presents a full-screen cover or sheet for the paywall, and an iOS sheet or macOS App Store subscriptions link for customer management.

## Installation

**Xcode.** File > Add Package Dependencies, paste `https://github.com/HeirloomLogic/SwiduxRevenueCatPaywall`. Add the products you need:

- `SwiduxRevenueCatPaywall` — the `PaywallService` implementation and mock.
- `SwiduxRevenueCatPaywallUI` — adds the composed `revenueCatPaywallAndCustomerCenter` modifier and the `revenueCatPaywall` and `revenueCatCustomerCenter` primitives (depends on RevenueCatUI).

**Package.swift.**

```swift
.package(url: "https://github.com/HeirloomLogic/SwiduxRevenueCatPaywall", from: "1.0.0"),
```

```swift
.product(name: "SwiduxRevenueCatPaywall", package: "SwiduxRevenueCatPaywall"),
.product(name: "SwiduxRevenueCatPaywallUI", package: "SwiduxRevenueCatPaywall"), // optional
```

## Quickstart

Configure the paywall at launch, register the paywall plugin with `RevenueCatPaywallService`, and attach the bundled UI:

```swift
import Swidux
import SwiduxPaywall
import SwiduxRevenueCatPaywall
import SwiduxRevenueCatPaywallUI

// 1. App launch
RevenueCatPaywall.configure(apiKey: "your_revenuecat_api_key")

// 2. Plugin registration — ResilientPaywallService persists the last-known-good
//    entitlement, so a flaky network at cold launch never gates a paid user as free.
plugins.register(
    PaywallPlugin(
        state: \.paywall,
        action: AppAction.paywall,
        extractAction: { if case .paywall(let a) = $0 { return a }; return nil },
        service: ResilientPaywallService(
            base: RevenueCatPaywallService(entitlementID: "pro"),
            store: KeychainKeyValueStore(service: "com.example.myapp")
        )
    )
)

// 3. UI
ContentView()
    .task {
        store.send(.paywall(.observeCustomerInfo))
        store.send(.paywall(.refreshCustomerInfo))
    }
    .revenueCatPaywallAndCustomerCenter(
        state: store.paywall,
        onAction: { store.send(.paywall($0)) }
    )
```

Back the persisted entitlement cache with `KeychainKeyValueStore`; a user-editable `UserDefaults` cache can grant access offline. Note that `ResilientPaywallService`'s cache is not account-scoped — if your app switches purchase accounts with `logIn`/`logOut`, clear the cache before and after switching (see [Account changes](https://heirloomlogic.github.io/SwiduxRevenueCatPaywall/documentation/swiduxrevenuecatpaywall/howtoimplementservice#Account-changes)). On sandboxed macOS builds, ensure a valid Keychain entitlement / signing configuration is present so Keychain writes succeed. Attach the modifier once, to one app-wide presentation host. In a multi-window app, choose one scene to own it instead of placing it in content instantiated for every `WindowGroup` window. Gate features by reading `store.paywall.isGateSatisfied`. Trigger the paywall with `store.send(.paywall(.request(reason: "...")))`. Passing custom `fonts:` to the paywall modifiers requires `import RevenueCatUI`; otherwise app targets do not need to import RevenueCat or RevenueCatUI. See the [Getting Started](https://heirloomlogic.github.io/SwiduxRevenueCatPaywall/documentation/swiduxrevenuecatpaywall/gettingstarted) guide for the full walk-through.

## Documentation

Full DocC reference at https://heirloomlogic.github.io/SwiduxRevenueCatPaywall/documentation/swiduxrevenuecatpaywall/. Starting points by intent:

- **I want the shortest path to a working paywall** — [Getting Started](https://heirloomlogic.github.io/SwiduxRevenueCatPaywall/documentation/swiduxrevenuecatpaywall/gettingstarted)
- **I want to wire the service step by step** — [How to Implement the Service](https://heirloomlogic.github.io/SwiduxRevenueCatPaywall/documentation/swiduxrevenuecatpaywall/howtoimplementservice)
- **I sell a lifetime SKU alongside a subscription** — [How to Add a Permanent License](https://heirloomlogic.github.io/SwiduxRevenueCatPaywall/documentation/swiduxrevenuecatpaywall/howtoaddapermanentlicense)
- **I want to preview / test without RevenueCat** — [How to Preview and Test](https://heirloomlogic.github.io/SwiduxRevenueCatPaywall/documentation/swiduxrevenuecatpaywall/howtopreviewandtest)
- **I want to wire the bundled view modifiers** — [How to Present the UI](https://heirloomlogic.github.io/SwiduxRevenueCatPaywall/documentation/swiduxrevenuecatpaywall/howtopresenttheui)
- **I want the API** — [Service Reference](https://heirloomlogic.github.io/SwiduxRevenueCatPaywall/documentation/swiduxrevenuecatpaywall/servicereference), [Mock Service Reference](https://heirloomlogic.github.io/SwiduxRevenueCatPaywall/documentation/swiduxrevenuecatpaywall/mockservicereference), [UI Components Reference](https://heirloomlogic.github.io/SwiduxRevenueCatPaywall/documentation/swiduxrevenuecatpaywall/uicomponentsreference)
- **I want to understand the design choices** — [Platform Behavior](https://heirloomlogic.github.io/SwiduxRevenueCatPaywall/documentation/swiduxrevenuecatpaywall/platformbehavior), [Entitlement Mapping](https://heirloomlogic.github.io/SwiduxRevenueCatPaywall/documentation/swiduxrevenuecatpaywall/entitlementmapping)

## Requirements

- Swift 6.2 / Xcode 26+
- iOS 18 / macOS 15
- [Swidux](https://github.com/HeirloomLogic/Swidux) (`SwiduxPaywall` product)
- [RevenueCat](https://github.com/RevenueCat/purchases-ios-spm) 5.90.1+

## License

MIT — see [LICENSE](LICENSE).
