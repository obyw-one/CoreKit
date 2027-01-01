//
//  SystemdCredsRunner.swift
//  CoreKitSecurity
//

import Foundation

// MARK: - SystemdCredsRunner

/// Seals and unseals bytes with `systemd-creds`.
///
/// The seam exists so the store's logic runs under test on any platform: a
/// test injects a double and never shells out. CoreKit ships no production
/// runner, because executing a subprocess is ShellKit's job and ShellKit
/// depends on CoreKit — see ``SystemdCredsSecureStore`` for what a deployment
/// must inject.
public protocol SystemdCredsRunner: Sendable {

    /// Seals `data` against the host's TPM.
    ///
    /// - Throws: ``SecureStoreUnavailable`` when no TPM or no `systemd-creds`
    ///   is reachable. The store turns that into a refusal rather than
    ///   writing the bytes unsealed.
    func encrypt(_ data: Data) async throws(SecureStoreUnavailable) -> Data

    /// Unseals what ``encrypt(_:)`` produced.
    func decrypt(_ blob: Data) async throws(SecureStoreUnavailable) -> Data
}

// MARK: - UnavailableSystemdCredsRunner

/// A runner that refuses everything with a stated reason.
///
/// The default on a host with no `systemd-creds`, so the store reports the
/// reason instead of appearing to work.
public struct UnavailableSystemdCredsRunner: SystemdCredsRunner, Sendable {

    private let reason: SecureStoreUnavailable

    public init(reason: SecureStoreUnavailable) {
        self.reason = reason
    }

    public func encrypt(_ data: Data) async throws(SecureStoreUnavailable) -> Data {
        throw reason
    }

    public func decrypt(_ blob: Data) async throws(SecureStoreUnavailable) -> Data {
        throw reason
    }
}
