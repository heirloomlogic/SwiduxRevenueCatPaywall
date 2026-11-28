# ``SwiduxRevenueCatPaywall``

Minimal RevenueCat adapter for Swidux 2.0's `PaywallPlugin`.

@Metadata {
    @DisplayName("SwiduxRevenueCatPaywall")
}

## Overview

`SwiduxRevenueCatPaywall` connects RevenueCat's SDK to `SwiduxPaywall.PaywallPlugin` without exposing RevenueCat types to your app target.

- **`SwiduxRevenueCatPaywall`** — ``RevenueCatPaywall`` configuration, ``RevenueCatPaywallService`` (`PaywallService` conformance + `logIn`/`logOut`), and package-owned identity/error types.
- **`SwiduxRevenueCatPaywallUI`** — `View.revenueCatPaywall(state:onAction:)` for both `PaywallState` and Swidux 2.0's `PaywallStateObserver`.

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
