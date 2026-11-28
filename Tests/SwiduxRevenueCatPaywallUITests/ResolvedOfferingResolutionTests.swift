//
//  ResolvedOfferingResolutionTests.swift
//  SwiduxRevenueCatPaywallUITests
//

import Foundation
import RevenueCat
import Testing

@testable import SwiduxRevenueCatPaywallUI

/// Sentinel error the fetch-failure case throws so the test asserts on the fallback, not the type.
private struct SomeTestError: Error {}

private func makeOffering(identifier: String) -> Offering {
    Offering(
        identifier: identifier,
        serverDescription: "test offering",
        availablePackages: [],
        webCheckoutUrl: nil
    )
}

@Suite("ResolvedOfferingPaywallView.resolution")
@MainActor
struct ResolvedOfferingResolutionTests {
    @Test("A fetched offering resolves to .resolved carrying that offering")
    func fetchedOfferingResolves() {
        let offering = makeOffering(identifier: "winback")
        let resolution = ResolvedOfferingPaywallView.resolution(
            from: .success(offering),
            identifier: "winback"
        )

        guard case .resolved(let resolved) = resolution else {
            Issue.record("Expected .resolved, got \(resolution)")
            return
        }
        #expect(resolved.identifier == "winback")
    }

    @Test("A missing offering falls back to the current offering")
    func missingOfferingFallsBack() {
        var assertedIdentifier: String?
        let resolution = ResolvedOfferingPaywallView.resolution(
            from: .success(nil),
            identifier: "missing",
            assertMissing: { assertedIdentifier = $0 }
        )

        guard case .currentOffering = resolution else {
            Issue.record("Expected .currentOffering, got \(resolution)")
            return
        }
        #expect(assertedIdentifier == "missing")
    }

    @Test("A cancelled missing-offering resolution skips assertion side effects")
    func cancelledMissingOfferingSkipsAssertion() async {
        var assertedIdentifier: String?
        let task = Task { @MainActor in
            while !Task.isCancelled { await Task.yield() }
            return ResolvedOfferingPaywallView.resolution(
                from: .success(nil),
                identifier: "superseded",
                assertMissing: { assertedIdentifier = $0 }
            )
        }

        task.cancel()
        let resolution = await task.value

        guard case .currentOffering = resolution else {
            Issue.record("Expected .currentOffering, got \(resolution)")
            return
        }
        #expect(assertedIdentifier == nil)
    }

    @Test("A failed fetch falls back to the current offering")
    func failedFetchFallsBack() {
        let resolution = ResolvedOfferingPaywallView.resolution(
            from: .failure(SomeTestError()),
            identifier: "regional"
        )

        guard case .currentOffering = resolution else {
            Issue.record("Expected .currentOffering, got \(resolution)")
            return
        }
    }

    @Test("restoreReportedActiveEntitlement requires non-empty verified entitlements")
    func restoreReportedActiveEntitlementChecksVerificationAndActive() {
        let now = Date()
        let empty = CustomerInfo(
            entitlements: EntitlementInfos(entitlements: [:], verification: .verified),
            requestDate: now,
            firstSeen: now,
            originalAppUserId: "user"
        )
        let active = CustomerInfo(
            entitlements: EntitlementInfos(
                entitlements: [
                    "pro": EntitlementInfo(
                        identifier: "pro",
                        isActive: true,
                        willRenew: true,
                        periodType: .normal,
                        store: .appStore,
                        productIdentifier: "pro.monthly",
                        isSandbox: true,
                        ownershipType: .purchased,
                        verification: .verified
                    )
                ],
                verification: .verified
            ),
            requestDate: now,
            firstSeen: now,
            originalAppUserId: "user"
        )
        let forged = CustomerInfo(
            entitlements: EntitlementInfos(
                entitlements: [
                    "pro": EntitlementInfo(
                        identifier: "pro",
                        isActive: true,
                        willRenew: true,
                        periodType: .normal,
                        store: .appStore,
                        productIdentifier: "pro.monthly",
                        isSandbox: true,
                        ownershipType: .purchased,
                        verification: .failed
                    )
                ],
                verification: .failed
            ),
            requestDate: now,
            firstSeen: now,
            originalAppUserId: "user"
        )

        #expect(!ResolvedOfferingPaywallView.restoreReportedActiveEntitlement(empty))
        #expect(ResolvedOfferingPaywallView.restoreReportedActiveEntitlement(active))
        #expect(!ResolvedOfferingPaywallView.restoreReportedActiveEntitlement(forged))
    }
}
