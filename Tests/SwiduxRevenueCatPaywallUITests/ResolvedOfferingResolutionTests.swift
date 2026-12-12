//
//  ResolvedOfferingResolutionTests.swift
//  SwiduxRevenueCatPaywallUITests
//

import Foundation
import RevenueCat
import SwiduxRevenueCatPaywall
import Testing

@testable import SwiduxRevenueCatPaywallUI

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

    @Test("restoreReportedActiveEntitlement honors verification mode and per-entitlement checks")
    func restoreReportedActiveEntitlementVerification() {
        func info(
            collection: VerificationResult,
            entitlements: [(id: String, active: Bool, verification: VerificationResult)]
        ) -> CustomerInfo {
            let now = Date()
            let mapped = Dictionary(
                uniqueKeysWithValues: entitlements.map { entry in
                    (
                        entry.id,
                        EntitlementInfo(
                            identifier: entry.id,
                            isActive: entry.active,
                            willRenew: true,
                            periodType: .normal,
                            store: .appStore,
                            productIdentifier: "\(entry.id).product",
                            isSandbox: true,
                            ownershipType: .purchased,
                            verification: entry.verification
                        )
                    )
                }
            )
            return CustomerInfo(
                entitlements: EntitlementInfos(entitlements: mapped, verification: collection),
                requestDate: now,
                firstSeen: now,
                originalAppUserId: "test-user"
            )
        }

        #expect(
            ResolvedOfferingPaywallView.restoreReportedActiveEntitlement(
                info(collection: .verified, entitlements: [("pro", true, .verified)]),
                verificationMode: .informational
            )
        )
        #expect(
            ResolvedOfferingPaywallView.restoreReportedActiveEntitlement(
                info(collection: .verifiedOnDevice, entitlements: [("pro", true, .verifiedOnDevice)]),
                verificationMode: .informational
            )
        )
        #expect(
            !ResolvedOfferingPaywallView.restoreReportedActiveEntitlement(
                info(collection: .notRequested, entitlements: [("pro", true, .notRequested)]),
                verificationMode: .informational
            )
        )
        #expect(
            ResolvedOfferingPaywallView.restoreReportedActiveEntitlement(
                info(collection: .notRequested, entitlements: [("pro", true, .notRequested)]),
                verificationMode: .disabled
            )
        )
        #expect(
            !ResolvedOfferingPaywallView.restoreReportedActiveEntitlement(
                info(collection: .verified, entitlements: [("pro", true, .failed)]),
                verificationMode: .informational
            )
        )
        #expect(
            !ResolvedOfferingPaywallView.restoreReportedActiveEntitlement(
                info(collection: .failed, entitlements: [("pro", true, .failed)]),
                verificationMode: .disabled
            )
        )
        #expect(
            !ResolvedOfferingPaywallView.restoreReportedActiveEntitlement(
                info(collection: .verified, entitlements: [("pro", false, .verified)]),
                verificationMode: .informational
            )
        )
    }
}
