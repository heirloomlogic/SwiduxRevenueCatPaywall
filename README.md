# SwiduxRevenueCatPaywall

**Minimal RevenueCat adapter for Swidux 3.0's `PaywallPlugin`.** Implements `PaywallService` against `Purchases.shared` (including trial status, billing grace period, and `clearCache()`) and ships SwiftUI `.revenueCatPaywall(...)` modifiers for `RevenueCatUI` paywalls and customer center — without importing `RevenueCat` or `RevenueCatUI` in your app target.

## Products

- `SwiduxRevenueCatPaywall` — `RevenueCatPaywall.configure(...)` (`isConfigured`, `currentIdentity`) and `RevenueCatPaywallService` (`logIn`, `logOut`, `clearCache()`, signed entitlement verification, trial/grace mapping, and identity fencing) across all six Apple platforms.
- `SwiduxRevenueCatPaywallUI` — `View.revenueCatPaywall(store:state:action:)` and `View.revenueCatPaywall(state:onAction:)` for Swidux 3.0's `Store` and `PaywallStateObserver` across `iOS`, `Mac Catalyst`, `macOS`, `visionOS`, and `watchOS`.

For previews and tests, use `SimulatedPaywallService` / `SwiduxDevPaywallUI`, `MockPaywallService`, or `StoreKitPaywallService.mock(...)` directly from [Swidux](https://github.com/HeirloomLogic/Swidux).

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

// 2. Plugin wiring — ResilientPaywallService persists last-known-good entitlements
let revenueCat = RevenueCatPaywallService(entitlementID: "pro")
let paywallService = ResilientPaywallService(
    base: revenueCat,
    store: KeychainKeyValueStore(service: "com.example.myapp")
)
let paywallPlugin = PaywallPlugin<AppState, AppAction>(
    state: \.paywall,
    action: AppAction.paywall,
    extractAction: { if case .paywall(let a) = $0 { return a }; return nil },
    service: paywallService
)
let store = Store(
    initialState: AppState(),
    reducer: { state, action in reducer.reduce(state: &state, action: action, environment: env) },
    plugins: [paywallPlugin]
)

// 3. Root view — pass the Store key path (or `state: store.paywall, onAction:`)
ContentView()
    .task {
        store.send(.paywall(.observeCustomerInfo))
        store.send(.paywall(.refreshCustomerInfo))
    }
    .revenueCatPaywall(
        store: store,
        state: \.paywall,
        action: AppAction.paywall
    )
```

Back `ResilientPaywallService` with `KeychainKeyValueStore` (ensure a valid signing/Keychain entitlement on sandboxed macOS builds). When switching accounts, dispatch `store.send(.paywall(.reset))` before `revenueCat.logIn`/`logOut` and re-observe afterwards. Attach `.revenueCatPaywall(...)` once to one app-wide presentation host.

## Documentation

Full DocC reference at https://heirloomlogic.github.io/SwiduxRevenueCatPaywall/documentation/swiduxrevenuecatpaywall/:

- [Getting Started](https://heirloomlogic.github.io/SwiduxRevenueCatPaywall/documentation/swiduxrevenuecatpaywall/gettingstarted) — Setup, lifetime licenses, account switching with `.paywall(.reset)` / `clearCache()`, and testing with `SimulatedPaywallService`.
- [Architecture](https://heirloomlogic.github.io/SwiduxRevenueCatPaywall/documentation/swiduxrevenuecatpaywall/architecture) — Entitlement mapping (`trial`, `isInBillingGracePeriod`), signature verification, identity fencing, and multiplatform presentation behavior.

## Requirements

- Swift 6.2+ / Xcode 26+
- macOS 15+ / iOS 18+ / tvOS 18+ / watchOS 11+ / visionOS 2+ / Mac Catalyst 18+ (`SwiduxRevenueCatPaywallUI` omits tvOS)
- [Swidux](https://github.com/HeirloomLogic/Swidux) 3.0+ (`Swidux`, `SwiduxPaywall`)
- [RevenueCat](https://github.com/RevenueCat/purchases-ios-spm) 5.109.0+

## License

MIT — see [LICENSE](LICENSE).
