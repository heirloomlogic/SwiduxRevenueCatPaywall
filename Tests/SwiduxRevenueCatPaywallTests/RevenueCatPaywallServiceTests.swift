//
//  RevenueCatPaywallServiceTests.swift
//  SwiduxRevenueCatPaywallTests
//

import Foundation
import RevenueCat
import Swidux
import SwiduxPaywall
import Synchronization
import Testing

@testable import SwiduxRevenueCatPaywall

private struct TestError: Error {}

@Suite("RevenueCatPaywallService entitlement mapping")
struct RevenueCatPaywallServiceTests {
    private func makeSnapshot(
        entitlements: [String: EntitlementInfo],
        entitlementID: String = "pro",
        permanentLicenseEntitlementID: String? = nil,
        requestDate: Date = Date()
    ) throws -> EntitlementSnapshot {
        try RevenueCatPaywallService.makeSnapshot(
            from: makeCustomerInfo(entitlements: entitlements, requestDate: requestDate),
            entitlementID: entitlementID,
            permanentLicenseEntitlementID: permanentLicenseEntitlementID,
            freshness: .checkRequestDate(nonLive: .cache),
            now: requestDate
        )
    }

    @Test("Active pro entitlement maps to isPro=true")
    func activeProMapsToIsPro() throws {
        let snapshot = try makeSnapshot(
            entitlements: ["pro": makeEntitlement(id: "pro", isActive: true)]
        )

        #expect(snapshot.isPro)
        #expect(!snapshot.hasPermanentLicense)
        #expect(!snapshot.isInBillingGracePeriod)
        #expect(snapshot.trial == .none)
        #expect(snapshot.isPaid)
        #expect(snapshot.isGateSatisfied)
    }

    @Test("Inactive pro entitlement maps to isPro=false")
    func inactiveProMapsToFalse() throws {
        let snapshot = try makeSnapshot(
            entitlements: ["pro": makeEntitlement(id: "pro", isActive: false)]
        )

        #expect(!snapshot.isPro)
    }

    @Test("Missing pro entitlement maps to isPro=false")
    func missingProMapsToFalse() throws {
        let snapshot = try makeSnapshot(entitlements: [:])

        #expect(!snapshot.isPro)
        #expect(!snapshot.hasPermanentLicense)
    }

    @Test("Active permanent-license entitlement sets hasPermanentLicense=true")
    func activeLifetimeMapsToPermanentLicense() throws {
        let snapshot = try makeSnapshot(
            entitlements: ["lifetime": makeEntitlement(id: "lifetime", isActive: true)],
            permanentLicenseEntitlementID: "lifetime"
        )

        #expect(!snapshot.isPro)
        #expect(snapshot.hasPermanentLicense)
    }

    @Test("Lifetime entitlement is ignored when no permanent-license ID is configured")
    func lifetimeIgnoredWhenNoIDConfigured() throws {
        let snapshot = try makeSnapshot(
            entitlements: ["lifetime": makeEntitlement(id: "lifetime", isActive: true)]
        )

        #expect(!snapshot.hasPermanentLicense)
    }

    @Test("Both pro and lifetime active sets both flags")
    func bothActiveSetsBothFlags() throws {
        let snapshot = try makeSnapshot(
            entitlements: [
                "pro": makeEntitlement(id: "pro", isActive: true),
                "lifetime": makeEntitlement(id: "lifetime", isActive: true),
            ],
            permanentLicenseEntitlementID: "lifetime"
        )

        #expect(snapshot.isPro)
        #expect(snapshot.hasPermanentLicense)
    }

    @Test("Pro active with lifetime absent sets only isPro when both IDs are configured")
    func proActiveLifetimeAbsentSetsOnlyIsPro() throws {
        let snapshot = try makeSnapshot(
            entitlements: ["pro": makeEntitlement(id: "pro", isActive: true)],
            permanentLicenseEntitlementID: "lifetime"
        )

        #expect(snapshot.isPro)
        #expect(!snapshot.hasPermanentLicense)
    }

    @Test("Inactive permanent-license entitlement keeps hasPermanentLicense=false")
    func inactiveLifetimeKeepsFalse() throws {
        let snapshot = try makeSnapshot(
            entitlements: ["lifetime": makeEntitlement(id: "lifetime", isActive: false)],
            permanentLicenseEntitlementID: "lifetime"
        )

        #expect(!snapshot.hasPermanentLicense)
    }

    @Test("Active trial maps to TrialStatus.active with isPaid=false and isGateSatisfied=true")
    func activeTrialMapsToActiveTrialStatus() throws {
        let start = Date(timeIntervalSince1970: 1_000)
        let expires = Date(timeIntervalSince1970: 10_000)
        let snapshot = try makeSnapshot(
            entitlements: [
                "pro": makeEntitlement(
                    id: "pro",
                    isActive: true,
                    periodType: .trial,
                    latestPurchaseDate: start,
                    expirationDate: expires
                )
            ],
            requestDate: start
        )

        #expect(snapshot.isPro)
        #expect(snapshot.trial == .active(startedAt: start, expiresAt: expires))
        #expect(!snapshot.isPaid)
        #expect(snapshot.isGateSatisfied)
    }

    @Test("Active trial falls back to originalPurchaseDate then requestDate and clamps start")
    func activeTrialStartFallbacksAndClamping() throws {
        let requestDate = Date(timeIntervalSince1970: 5_000)
        let expires = Date(timeIntervalSince1970: 10_000)
        let originalDate = Date(timeIntervalSince1970: 2_000)

        let fromOriginal = try makeSnapshot(
            entitlements: [
                "pro": makeEntitlement(
                    id: "pro",
                    isActive: true,
                    periodType: .trial,
                    latestPurchaseDate: nil,
                    originalPurchaseDate: originalDate,
                    expirationDate: expires
                )
            ],
            requestDate: requestDate
        )
        #expect(fromOriginal.trial == .active(startedAt: originalDate, expiresAt: expires))

        let fromRequestDate = try makeSnapshot(
            entitlements: [
                "pro": makeEntitlement(
                    id: "pro",
                    isActive: true,
                    periodType: .trial,
                    latestPurchaseDate: nil,
                    originalPurchaseDate: nil,
                    expirationDate: expires
                )
            ],
            requestDate: requestDate
        )
        #expect(fromRequestDate.trial == .active(startedAt: requestDate, expiresAt: expires))

        let futureStart = Date(timeIntervalSince1970: 20_000)
        let clamped = try makeSnapshot(
            entitlements: [
                "pro": makeEntitlement(
                    id: "pro",
                    isActive: true,
                    periodType: .trial,
                    latestPurchaseDate: futureStart,
                    expirationDate: expires
                )
            ],
            requestDate: requestDate
        )
        #expect(clamped.trial == .active(startedAt: expires, expiresAt: expires))
    }

    @Test("Expired trial maps to TrialStatus.expired and missing expirationDate maps to .none")
    func expiredTrialAndMissingExpiration() throws {
        let ended = Date(timeIntervalSince1970: 9_000)
        let expiredSnapshot = try makeSnapshot(
            entitlements: [
                "pro": makeEntitlement(
                    id: "pro",
                    isActive: false,
                    periodType: .trial,
                    expirationDate: ended
                )
            ],
            requestDate: Date(timeIntervalSince1970: 10_000)
        )
        #expect(!expiredSnapshot.isPro)
        #expect(expiredSnapshot.trial == .expired(endedAt: ended))

        let missingExpiry = try makeSnapshot(
            entitlements: [
                "pro": makeEntitlement(
                    id: "pro",
                    isActive: true,
                    periodType: .trial,
                    expirationDate: nil
                )
            ]
        )
        #expect(missingExpiry.trial == .none)
    }

    @Test("Lifetime unlock and billing grace period suppress trial messaging")
    func lifetimeAndGracePeriodSuppressTrial() throws {
        let now = Date(timeIntervalSince1970: 1_000)
        let expires = Date(timeIntervalSince1970: 10_000)

        let lifetimeSnapshot = try makeSnapshot(
            entitlements: [
                "pro": makeEntitlement(
                    id: "pro",
                    isActive: true,
                    periodType: .trial,
                    latestPurchaseDate: now,
                    expirationDate: expires
                ),
                "lifetime": makeEntitlement(id: "lifetime", isActive: true),
            ],
            permanentLicenseEntitlementID: "lifetime",
            requestDate: now
        )
        #expect(lifetimeSnapshot.hasPermanentLicense)
        #expect(!lifetimeSnapshot.isInBillingGracePeriod)
        #expect(lifetimeSnapshot.trial == .none)

        let graceSnapshot = try makeSnapshot(
            entitlements: [
                "pro": makeEntitlement(
                    id: "pro",
                    isActive: true,
                    periodType: .trial,
                    latestPurchaseDate: now,
                    expirationDate: expires,
                    billingIssueDetectedAt: now
                )
            ],
            requestDate: now
        )
        #expect(graceSnapshot.isPro)
        #expect(graceSnapshot.isInBillingGracePeriod)
        #expect(graceSnapshot.trial == .none)
        #expect(graceSnapshot.isPaid)
        #expect(graceSnapshot.isGateSatisfied)
    }

    @Test("Billing grace period evaluates active entitlement, billing issue, and expiration window")
    func billingGracePeriodRules() {
        let now = Date(timeIntervalSince1970: 5_000)
        let activeWithIssue = makeEntitlement(
            id: "pro",
            isActive: true,
            billingIssueDetectedAt: Date(timeIntervalSince1970: 4_000)
        )
        let activeNoIssue = makeEntitlement(id: "pro", isActive: true, billingIssueDetectedAt: nil)
        let inactiveWithIssue = makeEntitlement(
            id: "pro",
            isActive: false,
            billingIssueDetectedAt: Date(timeIntervalSince1970: 4_000)
        )

        #expect(
            RevenueCatPaywallService.resolveBillingGracePeriod(
                pro: activeWithIssue,
                hasPermanentLicense: false,
                gracePeriodExpiresDate: Date(timeIntervalSince1970: 6_000),
                requestDate: now
            )
        )
        #expect(
            !RevenueCatPaywallService.resolveBillingGracePeriod(
                pro: activeWithIssue,
                hasPermanentLicense: false,
                gracePeriodExpiresDate: now,
                requestDate: now
            )
        )
        #expect(
            !RevenueCatPaywallService.resolveBillingGracePeriod(
                pro: activeWithIssue,
                hasPermanentLicense: false,
                gracePeriodExpiresDate: Date(timeIntervalSince1970: 4_500),
                requestDate: now
            )
        )
        #expect(
            RevenueCatPaywallService.resolveBillingGracePeriod(
                pro: activeWithIssue,
                hasPermanentLicense: false,
                gracePeriodExpiresDate: nil,
                requestDate: now
            )
        )
        #expect(
            !RevenueCatPaywallService.resolveBillingGracePeriod(
                pro: activeNoIssue,
                hasPermanentLicense: false,
                gracePeriodExpiresDate: Date(timeIntervalSince1970: 6_000),
                requestDate: now
            )
        )
        #expect(
            !RevenueCatPaywallService.resolveBillingGracePeriod(
                pro: inactiveWithIssue,
                hasPermanentLicense: false,
                gracePeriodExpiresDate: Date(timeIntervalSince1970: 6_000),
                requestDate: now
            )
        )
        #expect(
            !RevenueCatPaywallService.resolveBillingGracePeriod(
                pro: activeWithIssue,
                hasPermanentLicense: true,
                gracePeriodExpiresDate: Date(timeIntervalSince1970: 6_000),
                requestDate: now
            )
        )
    }
}

@Suite("RevenueCatPaywallService entitlement verification")
struct EntitlementVerificationTests {
    private let forged = makeCustomerInfo(
        entitlements: [
            "pro": makeEntitlement(id: "pro", isActive: true, verification: .failed),
            "lifetime": makeEntitlement(id: "lifetime", isActive: true, verification: .failed),
        ],
        verification: .failed
    )

    @Test(
        "Verified and on-device-verified results grant under .informational",
        arguments: [VerificationResult.verified, .verifiedOnDevice]
    )
    func verifiedResultsGrant(_ verification: VerificationResult) throws {
        let snapshot = try RevenueCatPaywallService.makeSnapshot(
            from: makeCustomerInfo(
                entitlements: ["pro": makeEntitlement(id: "pro", isActive: true, verification: verification)],
                verification: verification
            ),
            entitlementID: "pro",
            permanentLicenseEntitlementID: nil,
            freshness: .checkRequestDate(nonLive: .cache),
            verificationMode: .informational
        )

        #expect(snapshot.isPro)
        #expect(snapshot.source == .live)
    }

    @Test(".notRequested is rejected under .informational and accepted under .disabled")
    func notRequestedDependsOnVerificationMode() throws {
        let unverified = makeCustomerInfo(
            entitlements: ["pro": makeEntitlement(id: "pro", isActive: true, verification: .notRequested)],
            verification: .notRequested
        )

        #expect(throws: RevenueCatPaywallError.verificationFailed) {
            try RevenueCatPaywallService.makeSnapshot(
                from: unverified,
                entitlementID: "pro",
                permanentLicenseEntitlementID: nil,
                freshness: .checkRequestDate(nonLive: .cache),
                verificationMode: .informational
            )
        }

        let disabledSnapshot = try RevenueCatPaywallService.makeSnapshot(
            from: unverified,
            entitlementID: "pro",
            permanentLicenseEntitlementID: nil,
            freshness: .checkRequestDate(nonLive: .cache),
            verificationMode: .disabled
        )
        #expect(disabledSnapshot.isPro)
        #expect(disabledSnapshot.source == .live)
    }

    @Test("A response that failed verification is rejected regardless of mode")
    func failedResponseIsRejected() {
        for mode in RevenueCatPaywall.EntitlementVerification.allCases {
            #expect(throws: RevenueCatPaywallError.verificationFailed) {
                try RevenueCatPaywallService.makeSnapshot(
                    from: forged,
                    entitlementID: "pro",
                    permanentLicenseEntitlementID: "lifetime",
                    freshness: .checkRequestDate(nonLive: .cache),
                    verificationMode: mode
                )
            }
        }
    }

    @Test("fencedSnapshot refreshes .notRequested once under .informational and never retries .failed")
    func fencedSnapshotVerificationRetry() async throws {
        let gate = RevenueCatIdentityOperationGate()
        let service = RevenueCatPaywallService(
            entitlementID: "pro",
            permanentLicenseEntitlementID: nil,
            identityGate: gate,
            verificationPolicy: { .informational }
        )

        // 1. Initial .notRequested retries once and succeeds when live fetch is .verified.
        let retryCalls = Mutex(0)
        let upgraded = try await service.fencedSnapshot(
            appUserID: { "A" },
            freshness: .checkRequestDate(nonLive: .cache),
            fetch: {
                makeCustomerInfo(
                    entitlements: ["pro": makeEntitlement(id: "pro", isActive: true, verification: .notRequested)],
                    verification: .notRequested,
                    requestDate: Date().addingTimeInterval(-3600)
                )
            },
            retryUnverifiedFetch: {
                retryCalls.withLock { $0 += 1 }
                return makeCustomerInfo(
                    entitlements: ["pro": makeEntitlement(id: "pro", isActive: true, verification: .verified)],
                    verification: .verified,
                    requestDate: Date().addingTimeInterval(-3600)
                )
            }
        )
        #expect(retryCalls.withLock { $0 } == 1)
        #expect(upgraded.isPro)
        #expect(upgraded.source == .live)

        // 2. Retry remaining .notRequested throws .verificationFailed.
        await #expect(throws: RevenueCatPaywallError.verificationFailed) {
            try await service.fencedSnapshot(
                appUserID: { "A" },
                fetch: {
                    makeCustomerInfo(
                        entitlements: ["pro": makeEntitlement(id: "pro", isActive: true, verification: .notRequested)],
                        verification: .notRequested
                    )
                },
                retryUnverifiedFetch: {
                    makeCustomerInfo(
                        entitlements: ["pro": makeEntitlement(id: "pro", isActive: true, verification: .notRequested)],
                        verification: .notRequested
                    )
                }
            )
        }

        // 3. .failed never triggers a retry.
        let failedRetryCalls = Mutex(0)
        await #expect(throws: RevenueCatPaywallError.verificationFailed) {
            try await service.fencedSnapshot(
                appUserID: { "A" },
                fetch: { forged },
                retryUnverifiedFetch: {
                    failedRetryCalls.withLock { $0 += 1 }
                    return makeCustomerInfo(entitlements: [:], verification: .verified)
                }
            )
        }
        #expect(failedRetryCalls.withLock { $0 } == 0)

        // 4. Identity change during retry throws .identityChanged.
        let user = Mutex("A")
        await #expect(throws: RevenueCatPaywallError.identityChanged) {
            try await service.fencedSnapshot(
                appUserID: { user.withLock { $0 } },
                fetch: {
                    makeCustomerInfo(
                        entitlements: ["pro": makeEntitlement(id: "pro", isActive: true, verification: .notRequested)],
                        verification: .notRequested
                    )
                },
                retryUnverifiedFetch: {
                    user.withLock { $0 = "B" }
                    return makeCustomerInfo(
                        entitlements: ["pro": makeEntitlement(id: "pro", isActive: true, verification: .verified)],
                        verification: .verified
                    )
                }
            )
        }

        // 5. .disabled accepts .notRequested without calling retryUnverifiedFetch.
        let disabledService = RevenueCatPaywallService(
            entitlementID: "pro",
            permanentLicenseEntitlementID: nil,
            identityGate: gate,
            verificationPolicy: { .disabled }
        )
        let disabledRetryCalls = Mutex(0)
        let disabledSnapshot = try await disabledService.fencedSnapshot(
            appUserID: { "A" },
            fetch: {
                makeCustomerInfo(
                    entitlements: ["pro": makeEntitlement(id: "pro", isActive: true, verification: .notRequested)],
                    verification: .notRequested
                )
            },
            retryUnverifiedFetch: {
                disabledRetryCalls.withLock { $0 += 1 }
                return makeCustomerInfo(entitlements: [:], verification: .verified)
            }
        )
        #expect(disabledRetryCalls.withLock { $0 } == 0)
        #expect(disabledSnapshot.isPro)
    }

    @Test("A forged read with nothing cached fails, and nothing is cached")
    func forgedReadWithEmptyCacheFails() async {
        let store = InMemoryKeyValueStore()
        let resilient = ResilientPaywallService(
            base: ReadOnlyPaywallService(info: forged, permanentLicenseEntitlementID: "lifetime"),
            store: store,
            maxAttempts: 1
        )

        await #expect(throws: RevenueCatPaywallError.verificationFailed) {
            try await resilient.customerInfo()
        }
        let cacheProbe = ResilientPaywallService(
            base: FailingPaywallService(),
            store: store,
            maxAttempts: 1
        )
        await #expect(throws: TestError.self) {
            try await cacheProbe.customerInfo()
        }
    }

    @Test("A forged entitlement fails the read even when the response-level result is verified")
    func forgedEntitlementFailsRead() async {
        let resilient = ResilientPaywallService(
            base: ReadOnlyPaywallService(
                info: makeCustomerInfo(
                    entitlements: ["pro": makeEntitlement(id: "pro", isActive: true, verification: .failed)],
                    verification: .verified
                ),
                permanentLicenseEntitlementID: nil
            ),
            store: InMemoryKeyValueStore(),
            maxAttempts: 1
        )

        await #expect(throws: RevenueCatPaywallError.verificationFailed) {
            try await resilient.customerInfo()
        }
    }

    @Test("A forged read falls back to a cached pro entitlement and leaves the cache untouched")
    func forgedReadFallsBackToCache() async throws {
        let store = InMemoryKeyValueStore()
        let clock = Mutex(Date(timeIntervalSince1970: 10_000))
        let now: @Sendable () -> Date = { clock.withLock { $0 } }

        let livePro = makeCustomerInfo(
            entitlements: ["pro": makeEntitlement(id: "pro", isActive: true, verification: .verified)],
            verification: .verified,
            requestDate: Date()
        )
        let seedService = ResilientPaywallService(
            base: ReadOnlyPaywallService(info: livePro, permanentLicenseEntitlementID: nil),
            store: store,
            maxAttempts: 1,
            maxCacheAge: .seconds(3_600),
            now: now
        )
        let seeded = try await seedService.customerInfo()
        #expect(seeded == EntitlementSnapshot(isPro: true, source: .live))

        clock.withLock { $0 = $0.addingTimeInterval(1_800) }
        let resilient = ResilientPaywallService(
            base: ReadOnlyPaywallService(info: forged, permanentLicenseEntitlementID: "lifetime"),
            store: store,
            maxAttempts: 1,
            maxCacheAge: .seconds(3_600),
            now: now
        )
        let snapshot = try await resilient.customerInfo()
        #expect(snapshot == EntitlementSnapshot(isPro: true, source: .cache))

        // Advance past the original 3600s window from t=10_000; if the forged read had renewed the
        // cache at t=11_800, this probe would still return `.cache`.
        clock.withLock { $0 = Date(timeIntervalSince1970: 13_601) }
        let expiryProbe = ResilientPaywallService(
            base: FailingPaywallService(),
            store: store,
            maxAttempts: 1,
            maxCacheAge: .seconds(3_600),
            now: now
        )
        await #expect(throws: TestError.self) {
            try await expiryProbe.customerInfo()
        }
    }

    @Test("A forged stream value is dropped and never reaches ResilientPaywallService's cache")
    func forgedStreamValueIsDropped() async {
        let (upstream, continuation) = AsyncStream<CustomerInfo>.makeStream()
        let store = InMemoryKeyValueStore()
        let resilient = ResilientPaywallService(
            base: StreamOnlyPaywallService(
                stream: RevenueCatPaywallService.mapStream(
                    upstream,
                    entitlementID: "pro",
                    permanentLicenseEntitlementID: "lifetime"
                )
            ),
            store: store
        )
        var iterator = resilient.customerInfoStream().makeAsyncIterator()

        continuation.yield(forged)
        continuation.finish()
        let first = await iterator.next()

        #expect(first == nil, "The forged value must be skipped, not mapped.")
        let cacheProbe = ResilientPaywallService(
            base: FailingPaywallService(),
            store: store,
            maxAttempts: 1
        )
        await #expect(throws: TestError.self) {
            try await cacheProbe.customerInfo()
        }
    }
}

@Suite("RevenueCatPaywallService response freshness")
struct ResponseFreshnessTests {
    private func makeSnapshot(
        requestedAgo age: TimeInterval,
        freshness: RevenueCatPaywallService.SnapshotFreshness
    ) throws -> EntitlementSnapshot {
        try RevenueCatPaywallService.makeSnapshot(
            from: makeCustomerInfo(
                entitlements: ["pro": makeEntitlement(id: "pro", isActive: true)],
                requestDate: Date().addingTimeInterval(-age)
            ),
            entitlementID: "pro",
            permanentLicenseEntitlementID: nil,
            freshness: freshness
        )
    }

    @Test("A just-fetched response is live")
    func freshResponseIsLive() throws {
        let snapshot = try makeSnapshot(requestedAgo: 0, freshness: .checkRequestDate(nonLive: .cache))

        #expect(snapshot.isPro)
        #expect(snapshot.source == .live)
    }

    @Test(
        "A cached response keeps its entitlements but takes the caller's non-live label",
        arguments: [EntitlementSnapshot.Source.cache, .cacheSeed]
    )
    func cachedResponseIsNotLive(_ nonLiveSource: EntitlementSnapshot.Source) throws {
        let snapshot = try makeSnapshot(
            requestedAgo: 3600,
            freshness: .checkRequestDate(nonLive: nonLiveSource)
        )

        #expect(snapshot.isPro)
        #expect(snapshot.source == nonLiveSource)
    }

    @Test("Always-live operations remain .live even under large device clock skew")
    func alwaysLiveIgnoresClockSkew() throws {
        let snapshot = try makeSnapshot(requestedAgo: 3600, freshness: .alwaysLive)

        #expect(snapshot.isPro)
        #expect(snapshot.source == .live)
    }

    @Test("A cached stream replay does not renew ResilientPaywallService's cache, while post-replay updates do")
    func cachedStreamReplayIsNotCachedButPostReplayUpdatesAre() async throws {
        let (upstream, continuation) = AsyncStream<CustomerInfo>.makeStream()
        let store = InMemoryKeyValueStore()
        let resilient = ResilientPaywallService(
            base: StreamOnlyPaywallService(
                stream: RevenueCatPaywallService.mapStream(
                    upstream,
                    entitlementID: "pro",
                    permanentLicenseEntitlementID: nil
                )
            ),
            store: store
        )
        var iterator = resilient.customerInfoStream().makeAsyncIterator()

        continuation.yield(
            makeCustomerInfo(
                entitlements: ["pro": makeEntitlement(id: "pro", isActive: true)],
                requestDate: Date().addingTimeInterval(-3 * 24 * 3600)
            )
        )
        let replay = await iterator.next()

        #expect(replay?.isPro == true)
        #expect(replay?.source == .cacheSeed)
        let cacheProbe = ResilientPaywallService(
            base: FailingPaywallService(),
            store: store,
            maxAttempts: 1
        )
        await #expect(throws: TestError.self) {
            try await cacheProbe.customerInfo()
        }

        continuation.yield(
            makeCustomerInfo(
                entitlements: ["pro": makeEntitlement(id: "pro", isActive: true)],
                requestDate: Date().addingTimeInterval(-3600)
            )
        )
        let update = await iterator.next()

        #expect(update?.isPro == true)
        #expect(update?.source == .live)
        let cached = try await cacheProbe.customerInfo()
        #expect(cached == EntitlementSnapshot(isPro: true, source: .cache))

        continuation.finish()
    }
}

@Suite("RevenueCatPaywallService.mapStream", .timeLimit(.minutes(1)))
struct MapStreamTests {
    @Test("Upstream values map through to snapshot stream")
    func upstreamValuesMap() async {
        let (upstream, continuation) = AsyncStream<CustomerInfo>.makeStream()
        let mapped = RevenueCatPaywallService.mapStream(
            upstream,
            entitlementID: "pro",
            permanentLicenseEntitlementID: nil
        )

        var iterator = mapped.makeAsyncIterator()

        continuation.yield(makeCustomerInfo(entitlements: ["pro": makeEntitlement(id: "pro", isActive: true)]))
        let first = await iterator.next()
        #expect(first?.isPro == true)

        continuation.yield(makeCustomerInfo(entitlements: ["pro": makeEntitlement(id: "pro", isActive: false)]))
        let second = await iterator.next()
        #expect(second?.isPro == false)

        continuation.finish()
    }

    @Test("Permanent-license identifier surfaces hasPermanentLicense")
    func permanentLicenseSurfaces() async {
        let (upstream, continuation) = AsyncStream<CustomerInfo>.makeStream()
        let mapped = RevenueCatPaywallService.mapStream(
            upstream,
            entitlementID: "pro",
            permanentLicenseEntitlementID: "lifetime"
        )

        var iterator = mapped.makeAsyncIterator()

        continuation.yield(
            makeCustomerInfo(
                entitlements: [
                    "lifetime": makeEntitlement(id: "lifetime", isActive: true)
                ]
            )
        )
        let snap = await iterator.next()
        #expect(snap?.isPro == false)
        #expect(snap?.hasPermanentLicense == true)

        continuation.finish()
    }

    @Test("Upstream finish terminates the mapped stream")
    func upstreamFinishTerminates() async {
        let (upstream, continuation) = AsyncStream<CustomerInfo>.makeStream()
        let mapped = RevenueCatPaywallService.mapStream(
            upstream,
            entitlementID: "pro",
            permanentLicenseEntitlementID: nil
        )

        var iterator = mapped.makeAsyncIterator()

        continuation.yield(makeCustomerInfo(entitlements: [:]))
        _ = await iterator.next()
        continuation.finish()

        let terminal = await iterator.next()
        #expect(terminal == nil)
    }

    @Test("A consumer that falls behind still ends on the newest snapshot")
    func slowConsumerSeesNewest() async {
        let (upstream, continuation) = AsyncStream<CustomerInfo>.makeStream()
        let mapped = RevenueCatPaywallService.mapStream(
            upstream,
            entitlementID: "pro",
            permanentLicenseEntitlementID: nil
        )

        var iterator = mapped.makeAsyncIterator()

        continuation.yield(makeCustomerInfo(entitlements: [:]))
        let first = await iterator.next()
        #expect(first?.isPro == false)

        continuation.yield(makeCustomerInfo(entitlements: ["pro": makeEntitlement(id: "pro", isActive: false)]))
        continuation.yield(makeCustomerInfo(entitlements: ["pro": makeEntitlement(id: "pro", isActive: true)]))
        continuation.finish()

        var received: [EntitlementSnapshot] = []
        while let snapshot = await iterator.next() {
            received.append(snapshot)
        }
        #expect(received.last?.isPro == true, "The newest snapshot must be delivered.")
    }

    @Test("Cancelling the consumer terminates the upstream iteration")
    func consumerCancellationPropagates() async {
        let (upstream, continuation) = AsyncStream<CustomerInfo>.makeStream()
        let (upstreamEnded, endedContinuation) = AsyncStream<Void>.makeStream()
        continuation.onTermination = { _ in endedContinuation.finish() }

        let mapped = RevenueCatPaywallService.mapStream(
            upstream,
            entitlementID: "pro",
            permanentLicenseEntitlementID: nil
        )
        let (received, receivedContinuation) = AsyncStream<Void>.makeStream()
        let consumer = Task {
            for await _ in mapped { receivedContinuation.yield() }
        }

        continuation.yield(makeCustomerInfo(entitlements: [:]))
        for await _ in received { break }
        consumer.cancel()

        for await _ in upstreamEnded {}
        await consumer.value
    }

    @Test("Cancelling the consumer before the stream subscribes leaves no subscription open")
    func cancellationBeforeSubscribing() async {
        let gate = RevenueCatIdentityOperationGate()
        _ = await gate.acquire()
        let counter = SubscriptionCounter()
        let (mapped, mappingEnded) = mapStream(subscribe: counter.subscribe, identityGate: gate)
        let consumer = Task {
            for await _ in mapped {}
        }

        consumer.cancel()
        await consumer.value
        #expect(counter.opened == 0)

        await gate.release()
        for await _ in mappingEnded {}
        #expect(counter.opened == counter.ended, "Every subscription the task opened must end.")
    }

    private func mapStream(
        subscribe: @escaping @Sendable () -> AsyncStream<CustomerInfo>,
        identityGate: RevenueCatIdentityOperationGate
    ) -> (mapped: AsyncStream<EntitlementSnapshot>, taskEnded: AsyncStream<Void>) {
        let signal = ReleaseSignal()
        let taskEnded = signal.released
        let mapped = RevenueCatPaywallService.mapStream(
            subscribe: { withExtendedLifetime(signal) { subscribe() } },
            appUserID: { "test-user" },
            cachedCustomerInfo: { nil },
            identityGate: identityGate,
            entitlementID: "pro",
            permanentLicenseEntitlementID: nil,
            verificationPolicy: { .informational }
        )
        return (mapped, taskEnded)
    }
}

private final class SubscriptionCounter: Sendable {
    private let counts = Mutex((opened: 0, ended: 0))

    var opened: Int { counts.withLock { $0.opened } }
    var ended: Int { counts.withLock { $0.ended } }

    @Sendable func subscribe() -> AsyncStream<CustomerInfo> {
        let (stream, continuation) = AsyncStream<CustomerInfo>.makeStream()
        continuation.onTermination = { _ in self.counts.withLock { $0.ended += 1 } }
        counts.withLock { $0.opened += 1 }
        return stream
    }
}

private final class ReleaseSignal: Sendable {
    let released: AsyncStream<Void>
    private let continuation: AsyncStream<Void>.Continuation

    init() {
        (released, continuation) = AsyncStream<Void>.makeStream()
    }

    deinit {
        continuation.finish()
    }
}

// MARK: - Helpers

func makeCustomerInfo(
    entitlements: [String: EntitlementInfo],
    verification: VerificationResult = .verified,
    requestDate: Date = Date(),
    originalAppUserId: String = "test-user"
) -> CustomerInfo {
    CustomerInfo(
        entitlements: EntitlementInfos(entitlements: entitlements, verification: verification),
        requestDate: requestDate,
        firstSeen: Date(),
        originalAppUserId: originalAppUserId
    )
}

func makeEntitlement(
    id: String,
    isActive: Bool,
    periodType: PeriodType = .normal,
    latestPurchaseDate: Date? = nil,
    originalPurchaseDate: Date? = nil,
    expirationDate: Date? = nil,
    billingIssueDetectedAt: Date? = nil,
    verification: VerificationResult = .verified
) -> EntitlementInfo {
    EntitlementInfo(
        identifier: id,
        isActive: isActive,
        willRenew: false,
        periodType: periodType,
        latestPurchaseDate: latestPurchaseDate,
        originalPurchaseDate: originalPurchaseDate,
        expirationDate: expirationDate,
        store: .appStore,
        productIdentifier: "\(id).product",
        isSandbox: true,
        billingIssueDetectedAt: billingIssueDetectedAt,
        ownershipType: .purchased,
        verification: verification
    )
}

extension RevenueCatPaywallService {
    static func mapStream(
        _ upstream: AsyncStream<CustomerInfo>,
        entitlementID: String,
        permanentLicenseEntitlementID: String?
    ) -> AsyncStream<EntitlementSnapshot> {
        mapStream(
            subscribe: { upstream },
            appUserID: { "test-user" },
            cachedCustomerInfo: { nil },
            identityGate: RevenueCatIdentityOperationGate(),
            entitlementID: entitlementID,
            permanentLicenseEntitlementID: permanentLicenseEntitlementID,
            verificationPolicy: { .informational }
        )
    }
}

private struct ReadOnlyPaywallService: PaywallService {
    let info: CustomerInfo
    let permanentLicenseEntitlementID: String?

    func customerInfo() async throws -> EntitlementSnapshot {
        try RevenueCatPaywallService.makeSnapshot(
            from: info,
            entitlementID: "pro",
            permanentLicenseEntitlementID: permanentLicenseEntitlementID,
            freshness: .checkRequestDate(nonLive: .cache)
        )
    }
    func customerInfoStream() -> AsyncStream<EntitlementSnapshot> { AsyncStream { $0.finish() } }
    func restorePurchases() async throws -> EntitlementSnapshot { try await customerInfo() }
}

private struct StreamOnlyPaywallService: PaywallService {
    let stream: AsyncStream<EntitlementSnapshot>

    func customerInfo() async throws -> EntitlementSnapshot { throw TestError() }
    func customerInfoStream() -> AsyncStream<EntitlementSnapshot> { stream }
    func restorePurchases() async throws -> EntitlementSnapshot { throw TestError() }
}

private struct FailingPaywallService: PaywallService {
    func customerInfo() async throws -> EntitlementSnapshot { throw TestError() }
    func customerInfoStream() -> AsyncStream<EntitlementSnapshot> { AsyncStream { $0.finish() } }
    func restorePurchases() async throws -> EntitlementSnapshot { throw TestError() }
}
