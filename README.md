# SwiduxRevenueCatPaywall

**Minimal RevenueCat adapter for Swidux 2.0's `PaywallPlugin`.** Implements `PaywallService` against `Purchases.shared` and ships a single state-driven SwiftUI modifier (`revenueCatPaywall`) for `RevenueCatUI` paywalls and customer center — without importing `RevenueCat` or `RevenueCatUI` in your app target.

## Products

- `SwiduxRevenueCatPaywall` — `RevenueCatPaywall.configure(...)` and `RevenueCatPaywallService` (with `logIn`, `logOut`, signed entitlement verification, and identity fencing).
- `SwiduxRevenueCatPaywallUI` — `View.revenueCatPaywall(state:onAction:)` for both `PaywallState` and Swidux 2.0's `@Slice`-generated `PaywallStateObserver`.

For previews and tests, use `SimulatedPaywallService` and `SwiduxDevPaywallUI` directly from [Swidux](https://github.com/HeirloomLogic/Swidux).

## Installation

```swift
.package(url: "https://github.com/HeirloomLogic/SwiduxRevenueCatPaywall", from: "2.0.0"),
```

```swift
.product(name: "SwiduxRevenueCatPaywall", package: "SwiduxRevenueCatPaywall"),
.product(name: "SwiduxRevenueCatPaywallUI", package: "SwiduxRevenueCatPaywall"), // optional
```

## Quickstart

```swift
import Swidux
import SwiduxPaywall
import SwiduxRevenueCatPaywall
import SwiduxRevenueCatPaywallUI

// 1. App launch
RevenueCatPaywall.configure(apiKey: "your_revenuecat_api_key")

// 2. Plugin registration — ResilientPaywallService persists last-known-good entitlements
let revenueCat = RevenueCatPaywallService(entitlementID: "pro")
let paywallService = ResilientPaywallService(
    base: revenueCat,
    store: KeychainKeyValueStore(service: "com.example.myapp")
)
plugins.register(
    PaywallPlugin(
        state: \.paywall,
        action: AppAction.paywall,
        extractAction: { if case .paywall(let a) = $0 { return a }; return nil },
        service: paywallService
    )
)

// 3. Root view — pass `store.paywall` (`PaywallStateObserver`) directly
ContentView()
    .task {
        store.send(.paywall(.observeCustomerInfo))
        store.send(.paywall(.refreshCustomerInfo))
    }
    .revenueCatPaywall(
        state: store.paywall,
        onAction: { store.send(.paywall($0)) }
    )
```

Back `ResilientPaywallService` with `KeychainKeyValueStore` (ensure a valid signing/Keychain entitlement on sandboxed macOS builds). When switching accounts, call `paywallService.clearCache()` before and after `revenueCat.logIn`/`logOut`. Attach `.revenueCatPaywall(...)` once to one app-wide presentation host.

## Documentation

Full DocC reference at https://heirloomlogic.github.io/SwiduxRevenueCatPaywall/documentation/swiduxrevenuecatpaywall/:

- [Getting Started](https://heirloomlogic.github.io/SwiduxRevenueCatPaywall/documentation/swiduxrevenuecatpaywall/gettingstarted) — Setup, lifetime licenses, account switching with `clearCache()`, and testing with `SimulatedPaywallService`.
- [Architecture](https://heirloomlogic.github.io/SwiduxRevenueCatPaywall/documentation/swiduxrevenuecatpaywall/architecture) — Entitlement mapping, signature verification, identity fencing, and iOS/macOS platform behavior.

## Requirements

- Swift 6.2+ / Xcode 26+
- iOS 18+ / macOS 15+
- [Swidux](https://github.com/HeirloomLogic/Swidux) 2.0+ (`SwiduxPaywall`)
- [RevenueCat](https://github.com/RevenueCat/purchases-ios-spm) 5.90.1+

## License

MIT — see [LICENSE](LICENSE).
