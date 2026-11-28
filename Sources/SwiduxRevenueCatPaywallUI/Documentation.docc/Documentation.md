# ``SwiduxRevenueCatPaywallUI``

SwiftUI view modifiers and supporting types for presenting RevenueCatUI's paywall and customer center with Swidux's `PaywallState`.

@Metadata {
    @DisplayName("SwiduxRevenueCatPaywallUI")
}

## Overview

`SwiduxRevenueCatPaywallUI` wraps `RevenueCatUI.PaywallView` and `RevenueCatUI.CustomerCenterView` behind platform-aware SwiftUI view modifiers. Attach `revenueCatPaywallAndCustomerCenter` to one app-wide presentation host to drive both surfaces from `PaywallState`, or attach the `revenueCatPaywall` and `revenueCatCustomerCenter` primitives separately.

## Topics

### Presentation Styles

- ``RevenueCatPaywallPresentationStyle``

### Observer Mode

- ``RevenueCatPaywallPurchaseLogic``

### Paywall Events

- ``RevenueCatPaywallEventHandler``
- ``RevenueCatPaywallEvent``
- ``RevenueCatPaywallPurchaseResult``
- ``RevenueCatPaywallRestoreResult``
- ``RevenueCatPaywallFailure``
