//
//  SecureStoreUnavailable.swift
//  CoreKitSecurity
//

import Foundation

// MARK: - SecureStoreUnavailable

/// Why a ``SecureStore`` cannot hold a secret.
///
/// A store says this instead of going quiet or writing the secret somewhere
/// weaker. Every case carries a reason a human can act on, because the answer
/// usually names something missing from the machine rather than a bug.
public enum SecureStoreUnavailable: Error, Sendable, Equatable {

    /// No driver is built for this platform. The protocol still compiles
    /// here; nothing stores anything.
    case noBackendOnThisPlatform(platform: String)

    /// A driver exists but the system service behind it is not reachable —
    /// no D-Bus session bus, no TPM2, no keyring daemon.
    case backendNotReachable(reason: String)

    /// The backend is reachable but refuses this process — a missing Apple
    /// data-protection entitlement, or an access group the app does not hold.
    case notPermitted(reason: String)

    /// The caller asked for memory-only storage explicitly.
    ///
    /// The only case a caller opts into. Nothing reaches disk and nothing
    /// survives the process. `reason` records why the caller chose it, so the
    /// choice is attributable in a log rather than looking like a defect.
    case memoryOnlyByCaller(reason: String)
}

extension SecureStoreUnavailable: CustomStringConvertible {

    public var description: String {
        switch self {
        case .noBackendOnThisPlatform(let platform):
            "secure store: no backend on \(platform)"
        case .backendNotReachable(let reason):
            "secure store: backend not reachable (\(reason))"
        case .notPermitted(let reason):
            "secure store: not permitted (\(reason))"
        case .memoryOnlyByCaller(let reason):
            "secure store: memory-only, by the caller (\(reason))"
        }
    }
}

extension SecureStoreUnavailable: LocalizedError {
    public var errorDescription: String? { description }
}

// MARK: - SecureStoreError

/// What a ``SecureStore`` operation can fail with.
public enum SecureStoreError: Error, Sendable, Equatable {

    /// The store has no usable backend. Carries the reason so a caller can
    /// tell "nothing is installed" from "you lack permission".
    case unavailable(SecureStoreUnavailable)

    /// The backend rejected a read.
    case readFailed(reason: String)

    /// The backend rejected a write.
    case writeFailed(reason: String)

    /// The backend rejected a delete.
    case deleteFailed(reason: String)
}

extension SecureStoreError: CustomStringConvertible {

    public var description: String {
        switch self {
        case .unavailable(let reason):
            reason.description
        case .readFailed(let reason):
            "secure store: read failed (\(reason))"
        case .writeFailed(let reason):
            "secure store: write failed (\(reason))"
        case .deleteFailed(let reason):
            "secure store: delete failed (\(reason))"
        }
    }
}

extension SecureStoreError: LocalizedError {
    public var errorDescription: String? { description }
}
