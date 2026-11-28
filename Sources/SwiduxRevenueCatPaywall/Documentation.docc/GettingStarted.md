# Getting Started

Integrate RevenueCat with Swidux 2.0's `PaywallPlugin` and present the bundled paywall and customer center.

## Add the package

```swift
.package(url: "https://github.com/HeirloomLogic/SwiduxRevenueCatPaywall", from: "2.0.0"),
```

Add `SwiduxRevenueCatPaywall` (and optionally `SwiduxRevenueCatPaywallUI`) to your app target. Your app target does not need to import `RevenueCat` or `RevenueCatUI`.

## Configure at launch and wire the plugin

Configure RevenueCat once at launch, then wrap ``RevenueCatPaywallService`` in `ResilientPaywallService` backed by `KeychainKeyValueStore`:

```swift
import Swidux
import SwiduxPaywall
import SwiduxRevenueCatPaywall

RevenueCatPaywall.configure(apiKey: "your_revenuecat_api_key")

let revenueCat = RevenueCatPaywallService(
    entitlementID: "pro",
    permanentLicenseEntitlementID: "lifetime" // optional; omit if you have no lifetime SKU
)
let paywallService = ResilientPaywallService(
    base: revenueCat,
    store: KeychainKeyValueStore(service: "com.example.myapp")
)

let plugins = PluginHost<AppState, AppAction>()
plugins.register(
    PaywallPlugin<AppState, AppAction>(
        state: \.paywall,
        action: AppAction.paywall,
        extractAction: { if case .paywall(let a) = $0 { return a }; return nil },
        service: paywallService
    )
)
```

Back the cache with `KeychainKeyValueStore` rather than `UserDefaults` so a user-editable plist cannot grant offline access. On sandboxed macOS builds, ensure a valid signing/Keychain entitlement configuration so Keychain writes persist.

## Observe entitlements and attach the UI

On one app-wide root view, start observation and attach `.revenueCatPaywall(state:onAction:)`. With Swidux 2.0's `@Slice var paywall = PaywallState()`, pass `store.paywall` (`PaywallStateObserver`) directly:

```swift
import SwiduxRevenueCatPaywallUI
import SwiftUI

struct RootView: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        ContentView()
            .task {
                store.send(.paywall(.observeCustomerInfo))
                store.send(.paywall(.refreshCustomerInfo))
            }
            .revenueCatPaywall(
                state: store.paywall,
                onAction: { store.send(.paywall($0)) }
            )
    }
}
```

Gate features on `store.paywall.isGateSatisfied`, request the paywall with `store.send(.paywall(.request(reason: "export")))`, and open customer management with `store.send(.paywall(.presentCustomerCenter))`. Attach `.revenueCatPaywall` once to a single presentation host rather than every `WindowGroup` window.

## Switching accounts

When an app signs users in or out, clear `ResilientPaywallService`'s cache with `clearCache()` and update `PaywallState` from the identity result:

```swift
@MainActor
func changePurchaseAccount(
    _ operation: () async throws(RevenueCatPaywallIdentityError) -> RevenueCatPaywallIdentityResult
) async {
    paywallService.clearCache()
    let snapshot: EntitlementSnapshot?
    do {
        snapshot = try await operation().snapshot
    } catch where error.identityChanged {
        snapshot = nil
    } catch {
        return  // Identity did not change.
    }
    store.send(.paywall(.customerInfoUpdated(snapshot ?? EntitlementSnapshot())))
    guard paywallService.clearCache() else { return }
    store.send(.paywall(.refreshCustomerInfo))
}

await changePurchaseAccount { try await revenueCat.logIn(appUserID: account.id) }
await changePurchaseAccount { try await revenueCat.logOut() }
```

## Previews and testing

Use Swidux's built-in `SimulatedPaywallService` (with `SwiduxDevPaywallUI`) or `MockPaywallService` for previews and unit tests — no RevenueCat configuration required.

## See Also

- <doc:Architecture>
- ``RevenueCatPaywall``
- ``RevenueCatPaywallService``
