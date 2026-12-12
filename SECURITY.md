# Security Policy

## Supported versions

Only the latest tagged release (and `main`) receives security fixes.

## Reporting a vulnerability

Please report vulnerabilities privately via [GitHub's private vulnerability reporting](https://github.com/HeirloomLogic/SwiduxRevenueCatPaywall/security/advisories/new) rather than opening a public issue.

You should receive an acknowledgement within a week. Once a fix is available, the advisory will be published and credited unless you prefer otherwise.

## Scope notes

- The `apiKey` accepted by `RevenueCatPaywall.configure` is RevenueCat's *public* SDK key; it is not a secret. Passing an empty key or a secret (`sk_`) key trips an assertion in Debug, logs a fault in Release, and leaves RevenueCat unconfigured so secret credentials are never transmitted from an app binary.
- Entitlement trust comes from RevenueCat's server. Under the default `.informational` verification policy, `RevenueCatPaywallService` accepts only `.verified` and `.verifiedOnDevice` results: cached reads returning `.notRequested` perform one live `.fetchCurrent` refresh, and `.failed` responses or unverified refreshes are rejected (reads and restores throw `RevenueCatPaywallError.verificationFailed`; streams skip the response). Callers that explicitly choose `.disabled` opt out of `.notRequested` checks while still rejecting `.failed`.
- This package contains no networking of its own; all network traffic is the RevenueCat SDK's. Vulnerabilities in the RevenueCat SDK should be reported to [RevenueCat](https://github.com/RevenueCat/purchases-ios/security).
