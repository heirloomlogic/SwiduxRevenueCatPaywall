# ``SwiduxRevenueCatPaywallUI``

SwiftUI presentation modifier and supporting types for presenting RevenueCatUI's paywall and customer center from Swidux's `PaywallState` or `PaywallStateObserver`.

@Metadata {
    @DisplayName("SwiduxRevenueCatPaywallUI")
}

## Overview

`SwiduxRevenueCatPaywallUI` wraps `RevenueCatUI.PaywallView` and `RevenueCatUI.CustomerCenterView` behind `View.revenueCatPaywall(state:onAction:)`, keeping RevenueCatUI out of your app target.

## Topics

### Presentation Style

- ``RevenueCatPaywallPresentationStyle``

### Paywall Events

- ``RevenueCatPaywallEventHandler``
- ``RevenueCatPaywallEvent``
- ``RevenueCatPaywallFailure``
