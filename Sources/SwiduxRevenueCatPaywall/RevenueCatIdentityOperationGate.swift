//
//  RevenueCatIdentityOperationGate.swift
//  SwiduxRevenueCatPaywall
//

import Foundation
import Synchronization

/// Queues package identity operations and fences entitlement results that overlap them.
///
/// Each login or logout holds its turn through result mapping and error sampling, including SDK
/// suspension points. The generation advances whenever an SDK identity operation begins or cached
/// state is cleared, breaking any fence recorded before it.
@MainActor
final class RevenueCatIdentityOperationGate: Sendable {
    /// The gate every package identity entry point shares, because RevenueCat has one process-wide
    /// identity.
    nonisolated static let shared = RevenueCatIdentityOperationGate()

    private struct GenerationState {
        var generation: UInt64 = 0
        var invalidationHandlers: [UUID: @Sendable () -> Void] = [:]
    }

    private var isHeld = false
    private var nextWaiterID: UInt64 = 0
    private var waiters: [(id: UInt64, continuation: CheckedContinuation<Bool, Never>)] = []
    private var idleWaiters: [(id: UInt64, continuation: CheckedContinuation<Bool, Never>)] = []
    private nonisolated let generationState = Mutex(GenerationState())

    nonisolated init() {}

    /// Acquires exclusive ownership of the gate, returning `false` if the task is cancelled before
    /// acquiring its turn.
    func acquire(advancingGeneration: Bool = true) async -> Bool {
        guard !Task.isCancelled else { return false }
        if isHeld {
            let waiterID = nextID()
            let acquired = await withTaskCancellationHandler {
                await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
                    if Task.isCancelled {
                        continuation.resume(returning: false)
                    } else if !isHeld {
                        isHeld = true
                        continuation.resume(returning: true)
                    } else {
                        waiters.append((id: waiterID, continuation: continuation))
                    }
                }
            } onCancel: {
                Task { @MainActor in
                    self.cancelWaiter(id: waiterID)
                }
            }
            guard acquired else { return false }
            if Task.isCancelled {
                release()
                return false
            }
        } else {
            isHeld = true
        }
        if advancingGeneration {
            advanceGeneration()
        }
        return true
    }

    nonisolated func advanceGeneration() {
        let handlers = generationState.withLock { state in
            state.generation &+= 1
            let handlers = Array(state.invalidationHandlers.values)
            state.invalidationHandlers.removeAll()
            return handlers
        }
        for handler in handlers {
            handler()
        }
    }

    nonisolated func registerFenceInvalidation(
        expectedGeneration: UInt64,
        handler: @escaping @Sendable () -> Void
    ) -> UUID? {
        enum Registration {
            case registered(UUID)
            case alreadyInvalidated
        }

        let result = generationState.withLock { state -> Registration in
            guard state.generation == expectedGeneration else {
                return .alreadyInvalidated
            }
            let id = UUID()
            state.invalidationHandlers[id] = handler
            return .registered(id)
        }
        switch result {
        case .registered(let id):
            return id
        case .alreadyInvalidated:
            handler()
            return nil
        }
    }

    nonisolated func unregisterFenceInvalidation(_ id: UUID?) {
        guard let id else { return }
        generationState.withLock { state in
            _ = state.invalidationHandlers.removeValue(forKey: id)
        }
    }

    func release() {
        if waiters.isEmpty {
            isHeld = false
            let idle = idleWaiters
            idleWaiters.removeAll()
            for waiter in idle { waiter.continuation.resume(returning: true) }
        } else {
            waiters.removeFirst().continuation.resume(returning: true)
        }
    }

    /// Waits until no identity operation is running, then records the generation and app user ID a
    /// result must still match to be delivered. Returns `nil` if the waiting task is cancelled.
    func idleFence(appUserID: @escaping @Sendable () -> String) async -> Fence? {
        while isHeld {
            if Task.isCancelled { return nil }
            let waiterID = nextID()
            let resumed = await withTaskCancellationHandler {
                await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
                    if Task.isCancelled {
                        continuation.resume(returning: false)
                    } else if !isHeld {
                        continuation.resume(returning: true)
                    } else {
                        idleWaiters.append((id: waiterID, continuation: continuation))
                    }
                }
            } onCancel: {
                Task { @MainActor in
                    self.cancelIdleWaiter(id: waiterID)
                }
            }
            if !resumed || Task.isCancelled { return nil }
        }
        guard !Task.isCancelled else { return nil }
        let currentGeneration = generationState.withLock { $0.generation }
        return Fence(gate: self, generation: currentGeneration, appUserID: appUserID)
    }

    private func nextID() -> UInt64 {
        let id = nextWaiterID
        nextWaiterID &+= 1
        return id
    }

    private func cancelWaiter(id: UInt64) {
        guard let index = waiters.firstIndex(where: { $0.id == id }) else { return }
        waiters.remove(at: index).continuation.resume(returning: false)
    }

    private func cancelIdleWaiter(id: UInt64) {
        guard let index = idleWaiters.firstIndex(where: { $0.id == id }) else { return }
        idleWaiters.remove(at: index).continuation.resume(returning: false)
    }

    /// The identity a read, restore, or stream subscription started under.
    struct Fence: Sendable {
        let gate: RevenueCatIdentityOperationGate
        let generation: UInt64
        let identity: String
        let appUserID: @Sendable () -> String

        init(
            gate: RevenueCatIdentityOperationGate,
            generation: UInt64,
            appUserID: @escaping @Sendable () -> String
        ) {
            self.gate = gate
            self.generation = generation
            self.identity = appUserID()
            self.appUserID = appUserID
        }

        /// Whether no package identity operation has begun and the app user ID is unchanged since
        /// the fence was recorded.
        var holds: Bool {
            gate.generationState.withLock { $0.generation == generation } && appUserID() == identity
        }
    }
}
