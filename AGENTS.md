# SwiduxRevenueCatPaywall

Minimal RevenueCat adapter for Swidux 2.0's `PaywallPlugin`.

## Task Index

| Task | Read |
|---|---|
| Wire RevenueCat into a Swidux 2.0 app, add a lifetime license, switch accounts with `ResilientPaywallService.clearCache()`, or preview/test | `Sources/SwiduxRevenueCatPaywall/Documentation.docc/GettingStarted.md` |
| Understand entitlement mapping, `.informational` verification, identity fencing, or iOS/macOS presentation | `Sources/SwiduxRevenueCatPaywall/Documentation.docc/Architecture.md` |
| Configure SDK or check configuration status | `Sources/SwiduxRevenueCatPaywall/RevenueCatPaywallConfiguration.swift` |
| Service implementation (`PaywallService`, `logIn`/`logOut`, identity gate) | `Sources/SwiduxRevenueCatPaywall/RevenueCatPaywallService.swift` |
| SwiftUI paywall & customer-center modifier (`PaywallState` / `PaywallStateObserver`) | `Sources/SwiduxRevenueCatPaywallUI/PaywallViewModifier.swift` |
| Contribute, lint, build docs, or run tests | `CONTRIBUTING.md` |
