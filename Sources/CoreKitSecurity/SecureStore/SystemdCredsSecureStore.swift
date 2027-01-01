//
//  SystemdCredsSecureStore.swift
//  CoreKitSecurity
//

import Foundation

// MARK: - SystemdCredsSecureStore

/// A ``SecureStore`` that seals each secret with `systemd-creds`.
///
/// Sealed blobs live one file per key under `directory`. The file holds
/// ciphertext only: the bytes are sealed before they reach the disk, and a
/// runner that cannot seal makes the store refuse rather than write.
///
/// The type is declared on every platform. Off Linux it reports
/// ``SecureStoreUnavailable/noBackendOnThisPlatform(platform:)`` rather than
/// disappearing, so platform-neutral code keeps compiling.
///
/// CoreKit ships no production runner. Running `systemd-creds` means running
/// a subprocess, which is ShellKit's job, and ShellKit depends on CoreKit —
/// so a deployment injects a runner built where ShellKit is available.
public struct SystemdCredsSecureStore: SecureStore, Sendable {

    private let directory: URL
    private let runner: any SystemdCredsRunner
    private let platformReason: SecureStoreUnavailable?

    /// - Parameters:
    ///   - directory: where sealed blobs are written, one file per key.
    ///   - runner: seals and unseals. Injected, so the logic is testable off
    ///     Linux and so CoreKit needs no subprocess dependency.
    public init(
        directory: URL,
        runner: any SystemdCredsRunner
    ) {
        self.directory = directory
        self.runner = runner
        #if os(Linux)
        platformReason = nil
        #else
        platformReason = .noBackendOnThisPlatform(platform: SecureStorePlatform.name)
        #endif
    }

    /// Builds a store whose runner decides availability, whatever the host.
    ///
    /// The seam tests use: the platform check is skipped, so a double drives
    /// the same code path Linux takes.
    public static func injected(
        directory: URL,
        runner: any SystemdCredsRunner
    ) -> SystemdCredsSecureStore {
        SystemdCredsSecureStore(
            directory: directory,
            runner: runner,
            platformReason: nil
        )
    }

    private init(
        directory: URL,
        runner: any SystemdCredsRunner,
        platformReason: SecureStoreUnavailable?
    ) {
        self.directory = directory
        self.runner = runner
        self.platformReason = platformReason
    }

    public var unavailableReason: SecureStoreUnavailable? {
        get async {
            if let platformReason { return platformReason }
            do {
                _ = try await runner.encrypt(Data("probe".utf8))
                return nil
            } catch {
                return error
            }
        }
    }

    public func read(_ key: SecureStoreKey) async throws(SecureStoreError) -> Data? {
        if let platformReason { throw .unavailable(platformReason) }
        let url = fileURL(for: key)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let sealed: Data
        do {
            sealed = try Data(contentsOf: url)
        } catch {
            throw .readFailed(reason: error.localizedDescription)
        }
        do {
            return try await runner.decrypt(sealed)
        } catch {
            throw .unavailable(error)
        }
    }

    public func write(_ data: Data, for key: SecureStoreKey) async throws(SecureStoreError) {
        if let platformReason { throw .unavailable(platformReason) }
        let sealed: Data
        do {
            sealed = try await runner.encrypt(data)
        } catch {
            throw .unavailable(error)
        }
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try sealed.write(to: fileURL(for: key), options: .atomic)
        } catch {
            throw .writeFailed(reason: error.localizedDescription)
        }
    }

    public func delete(_ key: SecureStoreKey) async throws(SecureStoreError) {
        if let platformReason { throw .unavailable(platformReason) }
        let url = fileURL(for: key)
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        do {
            try FileManager.default.removeItem(at: url)
        } catch {
            throw .deleteFailed(reason: error.localizedDescription)
        }
    }

    /// One file per key, named from the service and account.
    private func fileURL(for key: SecureStoreKey) -> URL {
        directory
            .appending(path: Self.fileName(for: key))
            .appendingPathExtension(Self.blobExtension)
    }

    private static let blobExtension = "cred"

    /// A file name that survives a service or account containing a separator.
    static func fileName(for key: SecureStoreKey) -> String {
        [key.service, key.account]
            .map { $0.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? $0 }
            .joined(separator: "-")
    }
}
