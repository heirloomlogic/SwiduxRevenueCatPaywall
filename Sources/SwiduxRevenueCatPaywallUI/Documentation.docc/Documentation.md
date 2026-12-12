# ``SwiduxRevenueCatPaywallUI``

SwiftUI presentation modifiers and supporting types for presenting RevenueCatUI's paywall and customer center from Swidux 3.0's `Store` and `PaywallStateObserver`.

@Metadata {
    @DisplayName("SwiduxRevenueCatPaywallUI")
}

## Overview

`SwiduxRevenueCatPaywallUI` wraps `RevenueCatUI.PaywallView` and `RevenueCatUI.CustomerCenterView` behind `View.revenueCatPaywall(...)`, keeping `RevenueCatUI` out of your app target across `iOS`, `Mac Catalyst`, `macOS`, `visionOS`, and `watchOS`.

## Topics

### Presentation Style

- ``RevenueCatPaywallPresentationStyle``

### Paywall Events

- ``RevenueCatPaywallEventHandler``
- ``RevenueCatPaywallEvent``
- ``RevenueCatPaywallFailure``
