//
//  IdentityFenceTests.swift
//  SwiduxRevenueCatPaywallTests
//

import Foundation
import RevenueCat
import Swidux
import SwiduxPaywall
import Synchronization
import Testing

@testable import SwiduxRevenueCatPaywall

@Suite("RevenueCatPaywallService identity fence", .timeLimit(.minutes(1)))
@MainActor
struct IdentityFenceTests {
    enum Transition: CaseIterable, CustomTestStringConvertible {
        case logInToB
        case logOutToAnonymous
        case offlineLogOutThatThrows
        case directRevenueCatSwitch

        var testDescription: String {
            switch self {
            case .logInToB: "A-to-B login"
            case .logOutToAnonymous: "logout to anonymous"
            case .offlineLogOutThatThrows: "offline logout that throws after the identity changed"
            case .directRevenueCatSwitch: "identity change made directly through RevenueCat"
            }
        }

        func perform(service: RevenueCatPaywallService, user: AppUserID) async {
            switch self {
            case .logInToB:
                let result = try? await service.logIn(
                    appUserID: "B",
                    currentIdentity: { user.identity },
                    operation: {
                        user.set("B")
                        return freeInfo(for: "B")
                    }
                )
                #expect(result?.identity == .appUserID("B"))
            case .logOutToAnonymous:
                let result = try? await service.logOut(
                    currentIdentity: { user.identity },
                    cachedCustomerInfo: { nil },
                    operation: {
                        user.set(anonymousID)
                        return freeInfo(for: anonymousID)
                    }
                )
                #expect(result?.identity == .anonymous)
            case .offlineLogOutThatThrows:
                do {
                    _ = try await service.logOut(
                        currentIdentity: { user.identity },
                        cachedCustomerInfo: { nil },
                        operation: {
                            user.set(anonymousID)
                            throw NSError(
                                domain: ErrorCode.errorDomain,
                                code: ErrorCode.offlineConnectionError.rawValue
                            )
                        }
                    )
                    Issue.record("Expected the offline logout to throw")
                } catch {
                    #expect(error.identityChanged)
                    #expect(error.identityAfter == .anonymous)
                }
            case .directRevenueCatSwitch:
                user.set("B")
            }
        }
    }

    private let gate = RevenueCatIdentityOperationGate()

    private var service: RevenueCatPaywallService {
        RevenueCatPaywallService(
            entitlementID: "pro",
            permanentLicenseEntitlementID: nil,
            identityGate: gate,
            verificationPolicy: { .informational }
        )
    }

    // MARK: Reads and restores

    @Test("A read with no identity change is delivered")
    func unchangedReadIsDelivered() async throws {
        let snapshot = try await service.fencedSnapshot(appUserID: { "A" }, fetch: { proInfo() })

        #expect(snapshot.isPro)
    }

    @Test(
        "A read or restore that resolves after the identity changed is discarded",
        arguments: Transition.allCases
    )
    func delayedReadIsDiscarded(_ transition: Transition) async {
        let user = AppUserID("A")
        let service = self.service
        let (fetchStarted, started) = AsyncStream<Void>.makeStream()
        let (releaseFetch, release) = AsyncStream<Void>.makeStream()
        let read = Task {
            try await service.fencedSnapshot(
                appUserID: { user.current },
                fetch: {
                    started.yield(())
                    for await _ in releaseFetch { break }
                    return proInfo()
                }
            )
        }
        for await _ in fetchStarted { break }

        await transition.perform(service: service, user: user)
        release.yield(())

        await #expect(throws: RevenueCatPaywallError.identityChanged) { try await read.value }
    }

    @Test("A read that fails after the identity changed throws .identityChanged instead of a stale-account error")
    func delayedReadFailureAfterIdentityChangeThrowsIdentityChanged() async {
        let user = AppUserID("A")
        let service = self.service
        let (fetchStarted, started) = AsyncStream<Void>.makeStream()
        let (releaseFetch, release) = AsyncStream<Void>.makeStream()
        let read = Task {
            try await service.fencedSnapshot(
                appUserID: { user.current },
                fetch: {
                    started.yield(())
                    for await _ in releaseFetch { break }
                    throw NSError(
                        domain: ErrorCode.errorDomain,
                        code: ErrorCode.networkError.rawValue
                    )
                }
            )
        }
        for await _ in fetchStarted { break }

        await Transition.logInToB.perform(service: service, user: user)
        release.yield(())

        await #expect(throws: RevenueCatPaywallError.identityChanged) { try await read.value }
    }

    @Test("A read that starts during a login waits and reads the new identity")
    func readDuringLoginWaits() async throws {
        let user = AppUserID("A")
        let service = self.service
        let (loginStarted, started) = AsyncStream<Void>.makeStream()
        let (releaseLogin, release) = AsyncStream<Void>.makeStream()
        let (readAttempted, attempted) = AsyncStream<Void>.makeStream()
        let fetchedFor = Mutex<String?>(nil)
        let login = Task {
            try await service.logIn(
                appUserID: "B",
                currentIdentity: { user.identity },
                operation: {
                    started.yield(())
                    for await _ in releaseLogin { break }
                    user.set("B")
                    return freeInfo(for: "B")
                }
            )
        }
        for await _ in loginStarted { break }
        let read = Task {
            attempted.yield(())
            return try await service.fencedSnapshot(
                appUserID: { user.current },
                fetch: {
                    fetchedFor.withLock { $0 = user.current }
                    return user.current == "A" ? proInfo() : freeInfo(for: user.current)
                }
            )
        }
        for await _ in readAttempted { break }
        #expect(fetchedFor.withLock { $0 } == nil, "The read must not start while the login runs.")

        release.yield(())
        _ = try await login.value
        let snapshot = try await read.value

        #expect(fetchedFor.withLock { $0 } == "B")
        #expect(!snapshot.isPro)
    }

    @Test("A cancelled waiting read unblocks immediately before login releases the gate")
    func cancelledWaitingReadUnblocksImmediately() async {
        let user = AppUserID("A")
        let service = self.service
        let (loginStarted, started) = AsyncStream<Void>.makeStream()
        let (releaseLogin, release) = AsyncStream<Void>.makeStream()
        let readEnteredFetch = Mutex(false)

        let login = Task {
            try await service.logIn(
                appUserID: "B",
                currentIdentity: { user.identity },
                operation: {
                    started.yield(())
                    for await _ in releaseLogin { break }
                    return freeInfo(for: "B")
                }
            )
        }
        for await _ in loginStarted { break }

        let read = Task {
            try await service.fencedSnapshot(
                appUserID: { user.current },
                fetch: {
                    readEnteredFetch.withLock { $0 = true }
                    return proInfo()
                }
            )
        }
        await Task.yield()
        read.cancel()

        await #expect(throws: CancellationError.self) { try await read.value }
        #expect(!readEnteredFetch.withLock { $0 })

        release.yield(())
        _ = try? await login.value
    }

    @Test("ResilientPaywallService retries a discarded read onto the new identity and never caches A")
    func resilientRetriesOntoNewIdentity() async throws {
        let user = AppUserID("A")
        let service = self.service
        let store = InMemoryKeyValueStore()
        let (fetchStarted, started) = AsyncStream<Void>.makeStream()
        let (releaseFetch, release) = AsyncStream<Void>.makeStream()
        let calls = Mutex(0)
        let resilient = ResilientPaywallService(
            base: FencedReadService(service: service, user: user) {
                let call = calls.withLock { calls in
                    calls += 1
                    return calls
                }
                guard call == 1 else {
                    return user.current == "A" ? proInfo() : freeInfo(for: user.current)
                }
                started.yield(())
                for await _ in releaseFetch { break }
                return proInfo()
            },
            store: store,
            maxAttempts: 2,
            retryBaseDelay: .zero
        )
        let read = Task { try await resilient.customerInfo() }
        for await _ in fetchStarted { break }

        await Transition.logInToB.perform(service: service, user: user)
        release.yield(())
        let snapshot = try await read.value

        #expect(!snapshot.isPro)
        #expect(calls.withLock { $0 } == 2)
        let cached = try await ResilientPaywallService(
            base: FailingReadService(),
            store: store,
            maxAttempts: 1
        ).customerInfo()
        #expect(cached == EntitlementSnapshot(isPro: false, source: .cache))
    }

    @Test("ResilientPaywallService.clearCache() and PaywallPlugin .reset isolate accounts A and B end-to-end")
    func paywallPluginResetAndClearCacheIsolatesAccounts() async throws {
        let user = AppUserID("A")
        let service = self.service
        let store = InMemoryKeyValueStore()
        let (delayedStarted, started) = AsyncStream<Void>.makeStream()
        let (releaseDelayed, release) = AsyncStream<Void>.makeStream()
        let gateNextFetch = Mutex(false)

        let base = FencedReadService(service: service, user: user) {
            if gateNextFetch.withLock({ $0 }) {
                started.yield(())
                for await _ in releaseDelayed { break }
                return proInfo()
            }
            return user.current == "A" ? proInfo() : freeInfo(for: user.current)
        }
        let resilient = ResilientPaywallService(
            base: base,
            store: store,
            maxAttempts: 1,
            retryBaseDelay: .zero
        )
        let cacheProbe = ResilientPaywallService(
            base: FailingReadService(),
            store: store,
            maxAttempts: 1
        )
        let plugin = PaywallPlugin<TestAppState, TestAppAction>(
            state: \.paywall,
            action: TestAppAction.paywall,
            extractAction: {
                if case .paywall(let action) = $0 { return action }
                return nil
            },
            service: resilient
        )
        let appStore = Store(
            initialState: TestAppState(),
            reducer: { _, _ in nil },
            plugins: [plugin]
        )
        defer { appStore.cancelEffects() }

        // User A gains Pro and populates Keychain cache.
        appStore.send(.paywall(.refreshCustomerInfo))
        try await waitUntil { appStore.paywall.isPro && !appStore.paywall.isLoading }
        #expect(try await cacheProbe.customerInfo() == EntitlementSnapshot(isPro: true, source: .cache))

        // Start a delayed User A read before switching accounts.
        gateNextFetch.withLock { $0 = true }
        appStore.send(.paywall(.refreshCustomerInfo))
        for await _ in delayedStarted { break }

        // Sign out / switch to User B via .paywall(.reset) + login.
        gateNextFetch.withLock { $0 = false }
        appStore.send(.paywall(.reset))
        #expect(!appStore.paywall.isPro)
        await #expect(throws: FenceProbeError.self) {
            try await cacheProbe.customerInfo()
        }

        await Transition.logInToB.perform(service: service, user: user)
        release.yield(())

        appStore.send(.paywall(.refreshCustomerInfo))
        try await waitUntil { !appStore.paywall.isLoading }

        #expect(!appStore.paywall.isPro)
        #expect(try await cacheProbe.customerInfo() == EntitlementSnapshot(isPro: false, source: .cache))
    }

    // MARK: Streams

    @Test(
        "A stream value delivered late for A is dropped after the identity changed",
        arguments: Transition.allCases
    )
    func delayedStreamValueIsDropped(_ transition: Transition) async throws {
        let user = AppUserID("A")
        let upstreams = Upstreams()
        var subscriptions = upstreams.subscriptions.makeAsyncIterator()
        var snapshots = mapStream(upstreams: upstreams, user: user).makeAsyncIterator()

        let first = try #require(await subscriptions.next())
        let aInfo = proInfo()
        upstreams.send(aInfo, for: "A", through: first)
        #expect(await snapshots.next()?.isPro == true)

        await transition.perform(service: service, user: user)
        first.continuation.yield(aInfo)

        for await _ in first.ended {}
        let second = try #require(await subscriptions.next())
        upstreams.send(freeInfo(for: user.current), for: user.current, through: second)
        #expect(await snapshots.next()?.isPro == false)
    }

    @Test("Starting login proactively terminates a silent upstream stream before switching accounts")
    func loginProactivelyTerminatesSilentUpstream() async throws {
        let user = AppUserID("A")
        let upstreams = Upstreams()
        var subscriptions = upstreams.subscriptions.makeAsyncIterator()
        var snapshots = mapStream(upstreams: upstreams, user: user).makeAsyncIterator()

        let first = try #require(await subscriptions.next())
        upstreams.send(proInfo(), for: "A", through: first)
        #expect(await snapshots.next()?.isPro == true)

        _ = try await service.logIn(
            appUserID: "B",
            currentIdentity: { user.identity },
            operation: {
                // Completes without touching `first.continuation`, proving `logIn` cancelled
                // the silent upstream proactively via the generation invalidation hook.
                for await _ in first.ended {}
                user.set("B")
                return freeInfo(for: "B")
            }
        )

        let second = try #require(await subscriptions.next())
        upstreams.send(freeInfo(for: "B"), for: "B", through: second)
        let nextSnapshot = await snapshots.next()
        #expect(nextSnapshot?.isPro == false)
    }

    @Test("Clearing cache proactively terminates a silent upstream stream and resubscribes")
    func clearCacheProactivelyTerminatesSilentUpstream() async throws {
        let user = AppUserID("A")
        let upstreams = Upstreams()
        var subscriptions = upstreams.subscriptions.makeAsyncIterator()
        var snapshots = mapStream(upstreams: upstreams, user: user).makeAsyncIterator()

        let first = try #require(await subscriptions.next())
        upstreams.send(proInfo(), for: "A", through: first)
        #expect(await snapshots.next()?.isPro == true)

        #expect(service.clearCache())
        for await _ in first.ended {}

        let second = try #require(await subscriptions.next())
        let replay = await snapshots.next()
        #expect(replay?.isPro == true)
        upstreams.send(freeInfo(for: "A"), for: "A", through: second)
        let updated = await snapshots.next()
        #expect(updated?.isPro == false)
    }

    @Test(
        "A resubscription's replay of A's customer info is dropped after the identity changed",
        arguments: Transition.allCases
    )
    func replayAfterResubscriptionIsDropped(_ transition: Transition) async throws {
        let user = AppUserID("A")
        let upstreams = Upstreams()
        var subscriptions = upstreams.subscriptions.makeAsyncIterator()
        var snapshots = mapStream(upstreams: upstreams, user: user).makeAsyncIterator()

        let first = try #require(await subscriptions.next())
        let aInfo = proInfo()
        upstreams.send(aInfo, for: "A", through: first)
        #expect(await snapshots.next()?.isPro == true)

        await transition.perform(service: service, user: user)
        first.continuation.yield(aInfo)
        for await _ in first.ended {}

        let second = try #require(await subscriptions.next())
        second.continuation.finish()
        #expect(await snapshots.next() == nil, "A's replayed info must not reach the new identity.")
    }

    @Test("A stream started after an offline logout drops the replay of A's customer info")
    func newStreamAfterOfflineLogOutDropsReplay() async throws {
        let user = AppUserID("A")
        let upstreams = Upstreams()
        upstreams.record(proInfo(), for: "A")
        await Transition.offlineLogOutThatThrows.perform(service: service, user: user)

        var subscriptions = upstreams.subscriptions.makeAsyncIterator()
        var snapshots = mapStream(upstreams: upstreams, user: user).makeAsyncIterator()
        let subscription = try #require(await subscriptions.next())
        subscription.continuation.finish()

        #expect(await snapshots.next() == nil, "A's replayed info must not reach the anonymous user.")
    }

    @Test("A replay of the current customer's info is delivered, including under an alias")
    func replayForCurrentCustomerIsDelivered() async throws {
        let user = AppUserID("B")
        let upstreams = Upstreams()
        upstreams.record(proInfo(for: "$RCAnonymousID:original"), for: "B")

        var subscriptions = upstreams.subscriptions.makeAsyncIterator()
        var snapshots = mapStream(upstreams: upstreams, user: user).makeAsyncIterator()
        let subscription = try #require(await subscriptions.next())
        subscription.continuation.finish()

        #expect(await snapshots.next()?.isPro == true)
    }

    @Test("A stream value that arrives during a login is dropped and the stream resumes after it")
    func streamValueDuringLoginIsDropped() async throws {
        let user = AppUserID("A")
        let upstreams = Upstreams()
        var subscriptions = upstreams.subscriptions.makeAsyncIterator()
        var snapshots = mapStream(upstreams: upstreams, user: user).makeAsyncIterator()
        let first = try #require(await subscriptions.next())

        _ = try await service.logIn(
            appUserID: "B",
            currentIdentity: { user.identity },
            operation: {
                upstreams.send(proInfo(), for: "A", through: first)
                for await _ in first.ended {}
                user.set("B")
                return freeInfo(for: "B")
            }
        )

        let second = try #require(await subscriptions.next())
        upstreams.send(freeInfo(for: "B"), for: "B", through: second)
        #expect(await snapshots.next()?.isPro == false)
    }

    @Test("An upstream stream that finishes right as a fence breaks still resubscribes")
    func upstreamFinishDuringFenceBreakResubscribes() async throws {
        let user = AppUserID("A")
        let upstreams = Upstreams()
        var subscriptions = upstreams.subscriptions.makeAsyncIterator()
        var snapshots = mapStream(upstreams: upstreams, user: user).makeAsyncIterator()

        let first = try #require(await subscriptions.next())
        upstreams.send(proInfo(), for: "A", through: first)
        #expect(await snapshots.next()?.isPro == true)

        await Transition.logInToB.perform(service: service, user: user)
        first.continuation.finish()

        let second = try #require(await subscriptions.next())
        upstreams.send(freeInfo(for: "B"), for: "B", through: second)
        #expect(await snapshots.next()?.isPro == false)
    }

    private func mapStream(upstreams: Upstreams, user: AppUserID) -> AsyncStream<EntitlementSnapshot> {
        RevenueCatPaywallService.mapStream(
            subscribe: upstreams.subscribe,
            appUserID: { user.current },
            cachedCustomerInfo: { upstreams.cachedCustomerInfo(for: user.current) },
            identityGate: gate,
            entitlementID: "pro",
            permanentLicenseEntitlementID: nil,
            verificationPolicy: { .informational }
        )
    }
}

// MARK: - Helpers

private let anonymousID = "$RCAnonymousID:test"

@Swidux
private nonisolated struct TestAppState: Equatable, Sendable {
    @Slice var paywall: PaywallState = .init()
}

private nonisolated enum TestAppAction: Sendable, Equatable {
    case paywall(PaywallAction)
}

private func proInfo(for customer: String = "A") -> CustomerInfo {
    makeCustomerInfo(
        entitlements: ["pro": makeEntitlement(id: "pro", isActive: true)],
        originalAppUserId: customer
    )
}

private func freeInfo(for customer: String = "test-user") -> CustomerInfo {
    makeCustomerInfo(entitlements: [:], originalAppUserId: customer)
}

final class AppUserID: Sendable {
    private let value: Mutex<String>

    init(_ value: String) {
        self.value = Mutex(value)
    }

    var current: String { value.withLock { $0 } }

    var identity: RevenueCatPaywallIdentity {
        current == anonymousID ? .anonymous : .appUserID(current)
    }

    func set(_ newValue: String) {
        value.withLock { $0 = newValue }
    }
}

private final class Upstreams: Sendable {
    struct Subscription: Sendable {
        let continuation: AsyncStream<CustomerInfo>.Continuation
        let ended: AsyncStream<Void>
    }

    let subscriptions: AsyncStream<Subscription>
    private let publish: AsyncStream<Subscription>.Continuation
    private let lastSent = Mutex<CustomerInfo?>(nil)
    private let cache = Mutex<[String: CustomerInfo]>([:])

    init() {
        (subscriptions, publish) = AsyncStream<Subscription>.makeStream()
    }

    @Sendable func subscribe() -> AsyncStream<CustomerInfo> {
        let (stream, continuation) = AsyncStream<CustomerInfo>.makeStream()
        if let replay = lastSent.withLock({ $0 }) {
            continuation.yield(replay)
        }
        let (ended, endedContinuation) = AsyncStream<Void>.makeStream()
        continuation.onTermination = { _ in endedContinuation.finish() }
        publish.yield(Subscription(continuation: continuation, ended: ended))
        return stream
    }

    func record(_ info: CustomerInfo, for appUserID: String) {
        cache.withLock { $0[appUserID] = info }
        lastSent.withLock { $0 = info }
    }

    func send(_ info: CustomerInfo, for appUserID: String, through subscription: Subscription) {
        record(info, for: appUserID)
        subscription.continuation.yield(info)
    }

    func cachedCustomerInfo(for appUserID: String) -> CustomerInfo? {
        cache.withLock { $0[appUserID] }
    }
}

private struct FenceProbeError: Error {}

private struct FailingReadService: PaywallService {
    func customerInfo() async throws -> EntitlementSnapshot { throw FenceProbeError() }
    func customerInfoStream() -> AsyncStream<EntitlementSnapshot> { AsyncStream { $0.finish() } }
    func restorePurchases() async throws -> EntitlementSnapshot { throw FenceProbeError() }
}

private struct FencedReadService: PaywallService {
    let service: RevenueCatPaywallService
    let user: AppUserID
    let fetch: @Sendable () async throws -> CustomerInfo

    func customerInfo() async throws -> EntitlementSnapshot {
        try await service.fencedSnapshot(appUserID: { user.current }, fetch: fetch)
    }
    func customerInfoStream() -> AsyncStream<EntitlementSnapshot> { AsyncStream { $0.finish() } }
    func restorePurchases() async throws -> EntitlementSnapshot { try await customerInfo() }
    @discardableResult
    func clearCache() -> Bool { service.clearCache() }
}

@MainActor
private func waitUntil(
    timeout: Duration = .seconds(2),
    condition: @escaping @MainActor () -> Bool
) async throws {
    let clock = ContinuousClock()
    let deadline = clock.now.advanced(by: timeout)
    while !condition(), clock.now < deadline {
        try await Task.sleep(for: .milliseconds(20))
    }
    #expect(condition(), "Timed out waiting for expected state")
}
