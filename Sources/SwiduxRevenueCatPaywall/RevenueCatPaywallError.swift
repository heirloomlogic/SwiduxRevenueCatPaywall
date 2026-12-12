//
//  RevenueCatPaywallError.swift
//  SwiduxRevenueCatPaywall
//

public import Foundation
public import SwiduxPaywall

/// Errors ``RevenueCatPaywallService`` raises itself, as opposed to errors it propagates from the
/// RevenueCat SDK.
public enum RevenueCatPaywallError: Error, Equatable, Hashable, CaseIterable, Sendable {
    /// RevenueCat has not been configured, so the requested operation cannot start.
    case notConfigured
    /// The response or a configured entitlement failed signature verification (or lacked a
    /// signature when verification is enabled), so no snapshot was produced.
    case verificationFailed
    /// The purchase identity changed while a read or restore was in flight, so its result was
    /// discarded instead of being reported for the new identity.
    case identityChanged
}

/// A provider-independent description of the active purchase identity.
public enum RevenueCatPaywallIdentity: Equatable, Hashable, Sendable {
    /// RevenueCat is using a generated anonymous identity.
    case anonymous
    /// RevenueCat is using the application's stable user identifier.
    case appUserID(String)
}

/// The completed state of a login or logout operation.
public struct RevenueCatPaywallIdentityResult: Equatable, Hashable, Sendable {
    /// The identity active after the operation.
    public let identity: RevenueCatPaywallIdentity
    /// The mapped entitlement state returned by the provider. `nil` only when logout is called
    /// while already anonymous and no cached customer info exists.
    public let snapshot: EntitlementSnapshot?
    /// Whether the active identity differs from the identity observed before the operation.
    public let identityChanged: Bool

    /// Creates a completed identity operation result.
    ///
    /// - Parameters:
    ///   - identity: The identity active after the operation.
    ///   - snapshot: The mapped entitlement state returned by the provider, or `nil` when logout
    ///     was a no-op with no cached customer info.
    ///   - identityChanged: Whether the active identity differs from the identity before the
    ///     operation.
    public init(
        identity: RevenueCatPaywallIdentity,
        snapshot: EntitlementSnapshot?,
        identityChanged: Bool
    ) {
        self.identity = identity
        self.snapshot = snapshot
        self.identityChanged = identityChanged
    }
}

/// A package-owned failure from a login or logout operation.
public struct RevenueCatPaywallIdentityError: Error, Equatable, Hashable, Sendable {
    /// The identity operation that failed.
    public enum Operation: Equatable, Hashable, CaseIterable, Sendable {
        /// A sign-in operation targeting an application user identifier.
        case logIn
        /// A sign-out operation returning to an anonymous identity.
        case logOut
    }

    /// A provider-independent reason callers can handle without importing RevenueCat.
    public enum Reason: Equatable, Hashable, CaseIterable, Sendable {
        /// RevenueCat has not been configured yet.
        case notConfigured
        /// The task was cancelled before the identity operation started.
        case cancelled
        /// The supplied application user identifier was rejected as invalid.
        case invalidAppUserID
        /// A network or connectivity error prevented completing the request.
        case networkUnavailable
        /// The returned customer information did not pass entitlement signature verification.
        case verificationFailed
        /// The provider rejected the operation due to SDK or credentials misconfiguration.
        case configuration
        /// Any other error reported by the purchase provider.
        case providerFailure
    }

    /// The operation that failed.
    public let operation: Operation
    /// The mapped failure reason.
    public let reason: Reason
    /// The identity active before the operation, or `nil` when RevenueCat was not configured.
    public let identityBefore: RevenueCatPaywallIdentity?
    /// The identity observed after the failure, or `nil` when RevenueCat was not configured.
    public let identityAfter: RevenueCatPaywallIdentity?
    /// Whether RevenueCat changed identity before reporting the failure.
    public var identityChanged: Bool {
        guard let identityBefore, let identityAfter else { return false }
        return identityBefore != identityAfter
    }

    /// Creates an identity operation error.
    ///
    /// - Parameters:
    ///   - operation: The identity operation that failed.
    ///   - reason: The provider-independent failure reason.
    ///   - identityBefore: The identity active before the operation, or `nil` when unconfigured.
    ///   - identityAfter: The identity observed after the failure, or `nil` when unconfigured.
    public init(
        operation: Operation,
        reason: Reason,
        identityBefore: RevenueCatPaywallIdentity?,
        identityAfter: RevenueCatPaywallIdentity?
    ) {
        self.operation = operation
        self.reason = reason
        self.identityBefore = identityBefore
        self.identityAfter = identityAfter
    }
}

extension RevenueCatPaywallError: LocalizedError {
    /// A recovery message suitable for display or logging.
    public var errorDescription: String? {
        switch self {
        case .notConfigured:
            "Purchases aren't available yet. Please try again."
        case .verificationFailed:
            "Your purchases couldn't be verified. Please try again later."
        case .identityChanged:
            "Your account changed while purchases were loading. Please try again."
        }
    }
}

extension RevenueCatPaywallIdentityError: LocalizedError {
    /// A recovery message suitable for display or logging.
    public var errorDescription: String? {
        switch reason {
        case .notConfigured:
            "Purchases aren't available yet. Please try again."
        case .cancelled:
            "The account operation was cancelled."
        case .invalidAppUserID:
            "The account identifier is invalid."
        case .networkUnavailable:
            "The network became unavailable during the account operation. The active purchase identity may already have changed."
        case .verificationFailed:
            "Purchases couldn't be verified after the account operation. Please try again later."
        case .configuration:
            "The purchase provider isn't configured correctly."
        case .providerFailure:
            "The purchase provider reported an account error. The active purchase identity may already have changed."
        }
    }
}
