# SwiduxRevenueCatPaywall

Minimal RevenueCat adapter for Swidux 3.0's `PaywallPlugin`.

## Task Index

| Task | Read |
|---|---|
| Wire RevenueCat into a Swidux 3.0 app, add a lifetime license, switch accounts with `.paywall(.reset)` / `clearCache()`, or preview/test | `Sources/SwiduxRevenueCatPaywall/Documentation.docc/GettingStarted.md` |
| Understand entitlement mapping (`trial`, `isInBillingGracePeriod`), `.informational` verification, identity fencing, or multiplatform presentation | `Sources/SwiduxRevenueCatPaywall/Documentation.docc/Architecture.md` |
| Configure SDK or inspect `isConfigured` / `currentIdentity` | `Sources/SwiduxRevenueCatPaywall/RevenueCatPaywallConfiguration.swift` |
| Service implementation (`PaywallService`, `logIn`/`logOut`, `clearCache()`, identity gate) | `Sources/SwiduxRevenueCatPaywall/RevenueCatPaywallService.swift` |
| SwiftUI paywall & customer-center modifier (`Store` key path / `PaywallStateObserver`) | `Sources/SwiduxRevenueCatPaywallUI/PaywallViewModifier.swift` |
| Contribute, lint, build docs, or run tests | `CONTRIBUTING.md` |
