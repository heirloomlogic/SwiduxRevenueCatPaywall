# ``SwiduxRevenueCatPaywall``

Minimal RevenueCat adapter for Swidux 3.0's `PaywallPlugin`.

@Metadata {
    @DisplayName("SwiduxRevenueCatPaywall")
}

## Overview

`SwiduxRevenueCatPaywall` connects RevenueCat's SDK to `SwiduxPaywall.PaywallPlugin` without exposing RevenueCat types to your app target.

- **`SwiduxRevenueCatPaywall`** — ``RevenueCatPaywall`` configuration, ``RevenueCatPaywallService`` (`PaywallService` conformance, `logIn`/`logOut`, `clearCache()`, and identity fencing), and package-owned identity/error types across all six Apple platforms (`macOS`, `iOS`, `tvOS`, `watchOS`, `visionOS`, and `Mac Catalyst`).
- **`SwiduxRevenueCatPaywallUI`** — `View.revenueCatPaywall(...)` modifiers for `Store` key paths and `PaywallStateObserver` slices across `iOS`, `Mac Catalyst`, `macOS`, `visionOS`, and `watchOS`.

## Topics

### Guides

- <doc:GettingStarted>
- <doc:Architecture>

### Configuration and Service

- ``RevenueCatPaywall``
- ``RevenueCatPaywallService``

### Identity and Errors

- ``RevenueCatPaywallError``
- ``RevenueCatPaywallIdentity``
- ``RevenueCatPaywallIdentityResult``
- ``RevenueCatPaywallIdentityError``
