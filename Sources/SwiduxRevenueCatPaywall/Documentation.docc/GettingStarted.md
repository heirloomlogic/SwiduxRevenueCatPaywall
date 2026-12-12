# Getting Started

Integrate RevenueCat with Swidux 3.0's `PaywallPlugin` and present the bundled paywall and customer center.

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

let paywallPlugin = PaywallPlugin<AppState, AppAction>(
    state: \.paywall,
    action: AppAction.paywall,
    extractAction: { if case .paywall(let action) = $0 { return action }; return nil },
    service: paywallService
)

let store = Store(
    initialState: AppState(),
    reducer: { state, action in reducer.reduce(state: &state, action: action, environment: env) },
    plugins: [paywallPlugin]
)
```

Back the persisted cache with `KeychainKeyValueStore` rather than `UserDefaults` so a user-editable plist cannot grant offline access. On sandboxed macOS builds, ensure a valid signing/Keychain entitlement configuration so Keychain writes persist.

## Observe entitlements and attach the UI

On one app-wide root view, start observation and attach `.revenueCatPaywall(...)`. You can pass the `Store` and observer key path directly (or pass `store.paywall` and `onAction:`):

```swift
import Swidux
import SwiduxPaywall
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
                store: store,
                state: \.paywall,
                action: AppAction.paywall
            )
    }
}
```

Gate features with `store.paywall.isGateSatisfied` (or `store.paywall.isPaid` when distinguishing active free trials from paid access), request the paywall with `store.send(.paywall(.request(reason: "export")))`, and open customer management with `store.send(.paywall(.presentCustomerCenter))`. Attach `.revenueCatPaywall` once to a single presentation host rather than every `WindowGroup` window.

## Switching accounts

When an app signs users in or out, dispatch `.paywall(.reset)` (which resets `PaywallState`, cancels active stream observation, and calls `clearCache()` on `ResilientPaywallService` and ``RevenueCatPaywallService``) before and after ``RevenueCatPaywallService/logIn(appUserID:)`` or ``RevenueCatPaywallService/logOut()``, then restart observation:

```swift
@MainActor
func changePurchaseAccount(
    _ operation: () async throws(RevenueCatPaywallIdentityError) -> RevenueCatPaywallIdentityResult
) async {
    store.send(.paywall(.reset))
    let snapshot: EntitlementSnapshot?
    do {
        snapshot = try await operation().snapshot
    } catch where error.identityChanged {
        snapshot = nil
    } catch {
        store.send(.paywall(.observeCustomerInfo))
        return
    }
    _ = paywallService.clearCache()
    store.send(.paywall(.customerInfoUpdated(snapshot ?? EntitlementSnapshot())))
    store.send(.paywall(.observeCustomerInfo))
    store.send(.paywall(.refreshCustomerInfo))
}

await changePurchaseAccount { try await revenueCat.logIn(appUserID: account.id) }
await changePurchaseAccount { try await revenueCat.logOut() }
```

## Previews and testing

Use Swidux's built-in `SimulatedPaywallService` (with `SwiduxDevPaywallUI`), `MockPaywallService`, or `StoreKitPaywallService.mock(...)` for previews and unit tests — no RevenueCat configuration required.

## See Also

- <doc:Architecture>
- ``RevenueCatPaywall``
- ``RevenueCatPaywallService``
