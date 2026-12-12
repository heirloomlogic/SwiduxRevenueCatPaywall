//
//  RevenueCatPaywallConfigurationTests.swift
//  SwiduxRevenueCatPaywallTests
//

import Foundation
import RevenueCat
import SwiduxPaywall
import Testing

@testable import SwiduxRevenueCatPaywall

@Suite("RevenueCatPaywall.LogLevel mirror")
struct RevenueCatPaywallLogLevelTests {
    @Test(
        "Every mirrored LogLevel case maps to its RevenueCat.LogLevel counterpart",
        arguments: [
            (RevenueCatPaywall.LogLevel.verbose, RevenueCat.LogLevel.verbose),
            (.debug, .debug),
            (.info, .info),
            (.warn, .warn),
            (.error, .error),
        ] as [(RevenueCatPaywall.LogLevel, RevenueCat.LogLevel)]
    )
    func mapsCorrectly(mirror: RevenueCatPaywall.LogLevel, expected: RevenueCat.LogLevel) {
        #expect(mirror.rcValue == expected)
    }
}

@Suite("RevenueCatPaywall.EntitlementVerification mirror")
struct RevenueCatPaywallEntitlementVerificationTests {
    @Test("Every mirrored case maps to its EntitlementVerificationMode counterpart")
    func mapsCorrectly() {
        #expect(RevenueCatPaywall.EntitlementVerification.disabled.rcValue == .disabled)
        #expect(RevenueCatPaywall.EntitlementVerification.informational.rcValue == .informational)
    }
}

@Suite("RevenueCatPaywall.apiKeyProblem")
struct RevenueCatPaywallAPIKeyTests {
    @Test("Public SDK keys pass", arguments: ["appl_AbC123", "goog_AbC123", "test_AbC123"])
    func publicKeysPass(key: String) {
        #expect(RevenueCatPaywall.apiKeyProblem(key) == nil)
    }

    @Test("Empty and whitespace-only keys are flagged", arguments: ["", "   ", "\n\t"])
    func emptyKeysFlagged(key: String) {
        #expect(RevenueCatPaywall.apiKeyProblem(key) == .empty)
    }

    @Test(
        "Secret keys are flagged, even with surrounding whitespace or uppercase",
        arguments: ["sk_AbC123", " sk_AbC123\n", "SK_AbC123"]
    )
    func secretKeysFlagged(key: String) {
        #expect(RevenueCatPaywall.apiKeyProblem(key) == .secret)
    }

    @Test("validatedAPIKey rejects empty and secret keys and trims valid keys")
    func validatedAPIKeyRejectsInvalidAndTrimsValid() {
        var reported: [RevenueCatPaywall.APIKeyProblem] = []
        #expect(RevenueCatPaywall.validatedAPIKey("   ", onProblem: { reported.append($0) }) == nil)
        #expect(
            RevenueCatPaywall.validatedAPIKey("sk_secret", onProblem: { reported.append($0) })
                == nil
        )
        #expect(
            RevenueCatPaywall.validatedAPIKey(" appl_valid\n", onProblem: { reported.append($0) })
                == "appl_valid"
        )
        #expect(reported == [.empty, .secret])
    }

    @Test("entitlementIDProblem flags empty or whitespace-only identifiers")
    func entitlementIDValidation() {
        #expect(
            RevenueCatPaywallService.entitlementIDProblem(
                entitlementID: "pro",
                permanentLicenseEntitlementID: nil
            ) == nil
        )
        #expect(
            RevenueCatPaywallService.entitlementIDProblem(
                entitlementID: "pro",
                permanentLicenseEntitlementID: "lifetime"
            ) == nil
        )
        #expect(
            RevenueCatPaywallService.entitlementIDProblem(
                entitlementID: "",
                permanentLicenseEntitlementID: nil
            ) != nil
        )
        #expect(
            RevenueCatPaywallService.entitlementIDProblem(
                entitlementID: "   ",
                permanentLicenseEntitlementID: nil
            ) != nil
        )
        #expect(
            RevenueCatPaywallService.entitlementIDProblem(
                entitlementID: "pro",
                permanentLicenseEntitlementID: " "
            ) != nil
        )
    }
}

@Suite("RevenueCatPaywall.configure", .serialized)
@MainActor
struct RevenueCatPaywallConfigureTests {
    @Test("Service calls fail safely before configure and recover after configure")
    func configuresOnceAndIgnoresRepeats() async throws {
        let suiteName = "com.heirloomlogic.SwiduxRevenueCatPaywallTests.configure"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        #expect(!RevenueCatPaywall.isConfigured, "Test must run before any other configure call.")
        #expect(RevenueCatPaywall.currentIdentity == nil)
        let service = RevenueCatPaywallService(entitlementID: "pro")

        await #expect(throws: RevenueCatPaywallError.notConfigured) {
            try await service.customerInfo()
        }
        await #expect(throws: RevenueCatPaywallError.notConfigured) {
            try await service.restorePurchases()
        }
        do {
            _ = try await service.logIn(appUserID: "member")
            Issue.record("Expected logIn before configure to throw")
        } catch {
            #expect(error.operation == .logIn)
            #expect(error.reason == .notConfigured)
            #expect(error.identityBefore == nil)
            #expect(error.identityAfter == nil)
            #expect(!error.identityChanged)
        }
        do {
            _ = try await service.logOut()
            Issue.record("Expected logOut before configure to throw")
        } catch {
            #expect(error.operation == .logOut)
            #expect(error.reason == .notConfigured)
            #expect(error.identityBefore == nil)
            #expect(error.identityAfter == nil)
            #expect(!error.identityChanged)
        }
        var earlyIterator = service.customerInfoStream().makeAsyncIterator()
        #expect(await earlyIterator.next() == nil)

        #if !DEBUG
        RevenueCatPaywall.configure(apiKey: "   ", userDefaults: defaults)
        RevenueCatPaywall.configure(apiKey: "sk_secret_key", userDefaults: defaults)
        #expect(!RevenueCatPaywall.isConfigured)
        #expect(RevenueCatPaywall.currentIdentity == nil)
        #endif

        RevenueCatPaywall.configure(
            apiKey: "appl_test_api_key",
            appUserID: "test_user",
            userDefaults: defaults,
            logLevel: .debug,
            entitlementVerification: .informational
        )

        #expect(RevenueCatPaywall.isConfigured)
        #expect(RevenueCatPaywall.currentIdentity == .appUserID("test_user"))
        #expect(Purchases.shared.appUserID == "test_user")
        #expect(Purchases.logLevel == .debug)
        #expect(RevenueCatPaywall.entitlementVerification == .informational)

        let retryResult = await probeFirstResult(of: service.customerInfoStream())
        #expect(
            retryResult != .finished,
            "A stream started after configuration must use RevenueCat's live stream."
        )

        let firstInstance = ObjectIdentifier(Purchases.shared)

        RevenueCatPaywall.configure(
            apiKey: "appl_different_key",
            appUserID: "different_user",
            logLevel: .error,
            entitlementVerification: .disabled
        )

        #expect(ObjectIdentifier(Purchases.shared) == firstInstance)
        #expect(Purchases.shared.appUserID == "test_user")
        #expect(RevenueCatPaywall.currentIdentity == .appUserID("test_user"))
        #expect(Purchases.logLevel == .debug)
        #expect(RevenueCatPaywall.entitlementVerification == .informational)
    }
}

private enum StreamProbeResult: Equatable {
    case yielded
    case finished
    case remainedOpen
}

private func probeFirstResult(
    of stream: AsyncStream<EntitlementSnapshot>
) async -> StreamProbeResult {
    await withTaskGroup(of: StreamProbeResult.self) { group in
        group.addTask {
            var iterator = stream.makeAsyncIterator()
            return await iterator.next() == nil ? .finished : .yielded
        }
        group.addTask {
            try? await Task.sleep(for: .milliseconds(100))
            return .remainedOpen
        }

        let result = await group.next() ?? .finished
        group.cancelAll()
        return result
    }
}

@Suite("RevenueCatPaywallService identity", .serialized)
@MainActor
struct RevenueCatPaywallIdentityTests {
    private let service = RevenueCatPaywallService(
        entitlementID: "pro",
        permanentLicenseEntitlementID: nil,
        identityGate: RevenueCatIdentityOperationGate(),
        verificationPolicy: { .informational }
    )

    @Test("Login returns the new identity and its mapped entitlement snapshot")
    func loginReturnsSnapshot() async throws {
        var identity = RevenueCatPaywallIdentity.anonymous

        let result = try await service.logIn(
            appUserID: "member",
            currentIdentity: { identity },
            operation: {
                identity = .appUserID("member")
                return makeCustomerInfo(
                    entitlements: ["pro": makeEntitlement(id: "pro", isActive: true)]
                )
            }
        )

        #expect(result.identity == .appUserID("member"))
        #expect(result.identityChanged)
        #expect(result.snapshot == EntitlementSnapshot(isPro: true))
    }

    @Test("Blank appUserID rejects login without advancing generation or calling SDK", arguments: ["", "   \n"])
    func blankAppUserIDRejectedWithoutBreakingFence(blankID: String) async throws {
        let gate = RevenueCatIdentityOperationGate()
        let service = RevenueCatPaywallService(
            entitlementID: "pro",
            permanentLicenseEntitlementID: nil,
            identityGate: gate,
            verificationPolicy: { .informational }
        )
        let fence = try #require(await gate.idleFence(appUserID: { "member" }))
        var operationCalled = false

        do {
            _ = try await service.logIn(
                appUserID: blankID,
                currentIdentity: { .appUserID("member") },
                operation: {
                    operationCalled = true
                    return makeCustomerInfo(entitlements: [:])
                }
            )
            Issue.record("Expected blank appUserID to throw")
        } catch {
            #expect(error.operation == .logIn)
            #expect(error.reason == .invalidAppUserID)
            #expect(error.identityBefore == .appUserID("member"))
            #expect(error.identityAfter == .appUserID("member"))
            #expect(!error.identityChanged)
        }

        #expect(!operationCalled)
        #expect(fence.holds, "Rejected blank login must not invalidate active fences.")
    }

    @Test("Logout returns the anonymous identity and its mapped entitlement snapshot")
    func logoutReturnsSnapshot() async throws {
        var identity = RevenueCatPaywallIdentity.appUserID("member")

        let result = try await service.logOut(
            currentIdentity: { identity },
            cachedCustomerInfo: { nil },
            operation: {
                identity = .anonymous
                return makeCustomerInfo(entitlements: [:])
            }
        )

        #expect(result.identity == .anonymous)
        #expect(result.identityChanged)
        #expect(result.snapshot == EntitlementSnapshot())
    }

    @Test("Already-anonymous logout skips the SDK operation")
    func anonymousLogoutIsNoOp() async throws {
        var operationCalled = false

        let result = try await service.logOut(
            currentIdentity: { .anonymous },
            cachedCustomerInfo: { nil },
            operation: {
                operationCalled = true
                return makeCustomerInfo(entitlements: [:])
            }
        )

        #expect(!operationCalled)
        #expect(result.identity == .anonymous)
        #expect(!result.identityChanged)
        #expect(result.snapshot == nil)
    }

    @Test("A provider error reports an identity transition that happened before failure")
    func providerFailureReportsTransition() async {
        var identity = RevenueCatPaywallIdentity.appUserID("member")

        do {
            _ = try await service.logOut(
                currentIdentity: { identity },
                cachedCustomerInfo: { nil },
                operation: {
                    identity = .anonymous
                    throw NSError(
                        domain: ErrorCode.errorDomain,
                        code: ErrorCode.offlineConnectionError.rawValue
                    )
                }
            )
            Issue.record("Expected logout to throw")
        } catch {
            #expect(error.operation == .logOut)
            #expect(error.reason == .networkUnavailable)
            #expect(error.identityBefore == .appUserID("member"))
            #expect(error.identityAfter == .anonymous)
            #expect(error.identityChanged)
        }
    }

    @Test("A verification failure reports an identity transition that happened before mapping")
    func verificationFailureReportsTransition() async {
        var identity = RevenueCatPaywallIdentity.anonymous

        do {
            _ = try await service.logIn(
                appUserID: "member",
                currentIdentity: { identity },
                operation: {
                    identity = .appUserID("member")
                    return makeCustomerInfo(entitlements: [:], verification: .failed)
                }
            )
            Issue.record("Expected login to throw")
        } catch {
            #expect(error.operation == .logIn)
            #expect(error.reason == .verificationFailed)
            #expect(error.identityBefore == .anonymous)
            #expect(error.identityAfter == .appUserID("member"))
            #expect(error.identityChanged)
        }
    }

    @Test(
        "Overlapping service calls keep each snapshot and failure with its own identity",
        arguments: [false, true],
        [false, true]
    )
    func overlappingServiceCalls(firstFails: Bool, secondLogsOut: Bool) async throws {
        let gate = RevenueCatIdentityOperationGate()
        let firstService = RevenueCatPaywallService(
            entitlementID: "pro",
            permanentLicenseEntitlementID: nil,
            identityGate: gate
        )
        let secondService = RevenueCatPaywallService(
            entitlementID: "pro",
            permanentLicenseEntitlementID: nil,
            identityGate: gate
        )
        var identity = RevenueCatPaywallIdentity.anonymous
        let (firstStarted, started) = AsyncStream<Void>.makeStream()
        let (releaseFirst, release) = AsyncStream<Void>.makeStream()
        let (secondStarted, secondAttempted) = AsyncStream<Void>.makeStream()
        var secondEntered = false

        let first = Task { @MainActor in
            try await firstService.logIn(
                appUserID: "first",
                currentIdentity: { identity },
                operation: {
                    identity = .appUserID("first")
                    started.yield(())
                    for await _ in releaseFirst { break }
                    if firstFails {
                        throw NSError(
                            domain: ErrorCode.errorDomain,
                            code: ErrorCode.networkError.rawValue
                        )
                    }
                    return makeCustomerInfo(
                        entitlements: ["pro": makeEntitlement(id: "pro", isActive: true)]
                    )
                }
            )
        }
        for await _ in firstStarted { break }

        let second = Task { @MainActor in
            secondAttempted.yield(())
            if secondLogsOut {
                return try await secondService.logOut(
                    currentIdentity: { identity },
                    cachedCustomerInfo: { nil },
                    operation: {
                        secondEntered = true
                        identity = .anonymous
                        return makeCustomerInfo(entitlements: [:])
                    }
                )
            }
            return try await secondService.logIn(
                appUserID: "second",
                currentIdentity: { identity },
                operation: {
                    secondEntered = true
                    identity = .appUserID("second")
                    return makeCustomerInfo(entitlements: [:])
                }
            )
        }
        for await _ in secondStarted { break }
        #expect(!secondEntered)

        release.yield(())
        do {
            let result = try await first.value
            #expect(!firstFails)
            #expect(result.identity == .appUserID("first"))
            #expect(result.identityChanged)
            #expect(result.snapshot?.isPro == true)
        } catch let error as RevenueCatPaywallIdentityError {
            #expect(firstFails)
            #expect(error.identityBefore == .anonymous)
            #expect(error.identityAfter == .appUserID("first"))
            #expect(error.identityChanged)
        }
        let result = try await second.value
        #expect(result.identity == (secondLogsOut ? .anonymous : .appUserID("second")))
        #expect(result.identityChanged)
        #expect(result.snapshot?.isPro == false)
    }

    @Test(
        "Cancelling a queued login or logout throws .cancelled without invoking the SDK operation",
        arguments: [false, true]
    )
    func cancelledQueuedIdentityOpDoesNotRunSDK(secondIsLogOut: Bool) async {
        let gate = RevenueCatIdentityOperationGate()
        let service = RevenueCatPaywallService(
            entitlementID: "pro",
            permanentLicenseEntitlementID: nil,
            identityGate: gate
        )
        let (firstStarted, started) = AsyncStream<Void>.makeStream()
        let (releaseFirst, release) = AsyncStream<Void>.makeStream()
        var secondRan = false

        let first = Task { @MainActor in
            try await service.logIn(
                appUserID: "A",
                currentIdentity: { .anonymous },
                operation: {
                    started.yield(())
                    for await _ in releaseFirst { break }
                    return makeCustomerInfo(entitlements: [:])
                }
            )
        }
        for await _ in firstStarted { break }

        let second = Task { @MainActor in
            if secondIsLogOut {
                return try await service.logOut(
                    currentIdentity: { .appUserID("A") },
                    cachedCustomerInfo: { nil },
                    operation: {
                        secondRan = true
                        return makeCustomerInfo(entitlements: [:])
                    }
                )
            }
            return try await service.logIn(
                appUserID: "B",
                currentIdentity: { .appUserID("A") },
                operation: {
                    secondRan = true
                    return makeCustomerInfo(entitlements: [:])
                }
            )
        }
        await Task.yield()
        second.cancel()

        do {
            _ = try await second.value
            Issue.record("Expected cancelled identity op to throw")
        } catch let error as RevenueCatPaywallIdentityError {
            #expect(error.operation == (secondIsLogOut ? .logOut : .logIn))
            #expect(error.reason == .cancelled)
            #expect(!error.identityChanged)
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
        #expect(!secondRan)

        release.yield(())
        _ = try? await first.value
    }

    @Test(
        "Anonymous logout maps verified cached customer info as .cache and rejects failed or unverified entries"
    )
    func anonymousLogoutCachedSnapshotVerification() async throws {
        let verified = try await service.logOut(
            currentIdentity: { .anonymous },
            cachedCustomerInfo: {
                makeCustomerInfo(
                    entitlements: ["pro": makeEntitlement(id: "pro", isActive: true, verification: .verified)],
                    verification: .verified
                )
            },
            operation: {
                Issue.record("Already-anonymous logout must not call the SDK")
                return makeCustomerInfo(entitlements: [:])
            }
        )
        #expect(verified.identity == .anonymous)
        #expect(!verified.identityChanged)
        #expect(verified.snapshot == EntitlementSnapshot(isPro: true, source: .cache))

        for rejectedVerification in [VerificationResult.failed, .notRequested] {
            do {
                _ = try await service.logOut(
                    currentIdentity: { .anonymous },
                    cachedCustomerInfo: {
                        makeCustomerInfo(
                            entitlements: [
                                "pro": makeEntitlement(
                                    id: "pro",
                                    isActive: true,
                                    verification: rejectedVerification
                                )
                            ],
                            verification: rejectedVerification
                        )
                    },
                    operation: { makeCustomerInfo(entitlements: [:]) }
                )
                Issue.record("Expected verification failure for \(rejectedVerification)")
            } catch {
                #expect(error.operation == .logOut)
                #expect(error.reason == .verificationFailed)
                #expect(!error.identityChanged)
            }
        }
    }

    @Test("RevenueCat identity error codes map to package reasons")
    func providerErrorsAreMapped() {
        func reason(_ code: ErrorCode) -> RevenueCatPaywallIdentityError.Reason {
            RevenueCatPaywallService.identityFailureReason(
                from: NSError(domain: ErrorCode.errorDomain, code: code.rawValue)
            )
        }

        #expect(reason(.invalidAppUserIdError) == .invalidAppUserID)
        #expect(reason(.networkError) == .networkUnavailable)
        #expect(reason(.offlineConnectionError) == .networkUnavailable)
        #expect(reason(.apiEndpointBlockedError) == .networkUnavailable)
        #expect(reason(.signatureVerificationFailed) == .verificationFailed)
        #expect(reason(.configurationError) == .configuration)
        #expect(reason(.invalidCredentialsError) == .configuration)
        #expect(reason(.unsupportedError) == .configuration)
        #expect(reason(.featureNotAvailableInCustomEntitlementsComputationMode) == .configuration)
        #expect(reason(.unknownError) == .providerFailure)
        #expect(
            RevenueCatPaywallService.identityFailureReason(from: CancellationError()) == .cancelled
        )
        #expect(
            RevenueCatPaywallService.identityFailureReason(
                from: RevenueCatPaywallError.verificationFailed
            ) == .verificationFailed
        )
        #expect(
            RevenueCatPaywallService.identityFailureReason(
                from: NSError(domain: "OtherDomain", code: 1)
            ) == .providerFailure
        )
    }

    @Test("RevenueCatPaywallIdentityResult conforms to Hashable")
    func identityResultIsHashable() {
        let first = RevenueCatPaywallIdentityResult(
            identity: .appUserID("a"),
            snapshot: EntitlementSnapshot(isPro: true),
            identityChanged: true
        )
        let second = RevenueCatPaywallIdentityResult(
            identity: .appUserID("a"),
            snapshot: EntitlementSnapshot(isPro: true),
            identityChanged: true
        )
        #expect(Set([first, second]).count == 1)
    }
}
