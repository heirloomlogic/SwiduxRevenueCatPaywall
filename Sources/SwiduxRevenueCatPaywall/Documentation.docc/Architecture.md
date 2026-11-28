# Architecture

Entitlement mapping, signature verification, identity fencing, and platform-specific UI presentation.

## Entitlement mapping and freshness

``RevenueCatPaywallService`` maps `CustomerInfo` into Swidux's `EntitlementSnapshot`:

- `isPro` is `true` when `entitlementID` is active.
- `hasPermanentLicense` is `true` when `permanentLicenseEntitlementID` is configured and active.

`customerInfo()` and the initial replay on `customerInfoStream()` inspect `CustomerInfo.requestDate`. Responses older than five minutes retain their entitlements but are labelled `.cache` (or `.cacheSeed` for stream replay) so they never renew `ResilientPaywallService`'s cache age. Live paths — `restorePurchases()`, identity-changing `logIn`/`logOut`, and post-replay stream emissions — emit `.live` directly so device clock skew cannot drop updates.

## Signature verification

``RevenueCatPaywall/configure(apiKey:appUserID:userDefaults:logLevel:entitlementVerification:)`` defaults to `.informational`. Under `.informational`, ``RevenueCatPaywallService`` accepts only `.verified` and `.verifiedOnDevice` results; `.failed` and `.notRequested` throw ``RevenueCatPaywallError/verificationFailed`` on reads/restores (and ``RevenueCatPaywallIdentityError`` with `.verificationFailed` on identity operations) and are skipped on the stream. Passing `.disabled` opts out of signature checks and accepts `.notRequested`.

## Identity fencing

All calls to ``RevenueCatPaywallService/logIn(appUserID:)`` and ``RevenueCatPaywallService/logOut()`` serialize through a process-wide gate:

- Queued identity operations respect `Task` cancellation and throw ``RevenueCatPaywallIdentityError/Reason/cancelled`` without invoking the SDK.
- Reads and restores wait for any running identity operation, unblock immediately on cancellation, and throw ``RevenueCatPaywallError/identityChanged`` if an identity operation begins or `Purchases.shared.appUserID` changes before they return.
- `customerInfoStream()` drops its RevenueCat subscription whenever the fence breaks, resubscribes once identity work is idle, and ignores initial replays that do not match the current customer's `originalAppUserId` (or its cached alias).

## Platform UI behavior (`SwiduxRevenueCatPaywallUI`)

- **iOS:** `.automatic` presents a full-screen cover at compact horizontal width and a sheet at regular width (latched per presentation so rotation or Split View resizing never resets host view `@State` or morphs an open modal). `CustomerCenterView` presents in a sheet; when both flags are set, the paywall takes precedence and waits for any open customer-center sheet to dismiss first.
- **macOS:** The paywall presents in a 400×600-minimum sheet (with Escape dismissal when `displayCloseButton` is `true`). Customer-center requests dispatch `.openManageSubscriptions` followed by `.dismissCustomerCenter`.
- **Placements & restore dismissal:** When `offeringIdentifier` is omitted, a non-empty `state.requestedReason` is resolved as a RevenueCat placement (falling back to the current offering). Because `RevenueCatUI` does not dismiss after a restore, the modifier dispatches `.dismiss` once a verified restore adds a qualifying entitlement to `PaywallState`.

## See Also

- <doc:GettingStarted>
- ``RevenueCatPaywallService``
- ``RevenueCatPaywallError``
