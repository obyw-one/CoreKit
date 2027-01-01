//
//  SecureStore.swift
//  CoreKitSecurity
//

import Foundation

// MARK: - SecureStoreKey

/// Identifies one secret in a store.
///
/// Every backend this protocol fronts — Apple's Keychain, systemd-creds,
/// Windows Credential Manager — addresses a secret by a service and an
/// account, so the triple travels as one value rather than as three
/// parameters repeated at every call site.
public struct SecureStoreKey: Sendable, Hashable {

    /// The owning application or subsystem. Apple's `kSecAttrService`.
    public let service: String

    /// The item within that service. Apple's `kSecAttrAccount`.
    public let account: String

    /// An Apple keychain access group, when the item is shared between
    /// applications. Ignored by backends that have no equivalent.
    public let accessGroup: String?

    public init(service: String, account: String, accessGroup: String? = nil) {
        self.service = service
        self.account = account
        self.accessGroup = accessGroup
    }
}

// MARK: - SecureStore

/// Stores a secret on this device.
///
/// One protocol, one implementation per platform, resolved through the DI
/// container. It is declared with no platform condition on purpose: a
/// consumer writes `any SecureStore` in code that compiles on macOS, Linux
/// and Windows alike, and learns from ``unavailableReason`` whether a backend
/// is actually there.
///
/// Secrets are `Data`. A caller holding a string encodes it; a caller holding
/// a 32-byte signing key stores the bytes, with no base64 detour.
///
/// The requirements are `async` so a test double can be an `actor` the
/// compiler checks, rather than mutable state behind `@unchecked Sendable`
/// (the CoreKit#39 review). A synchronous implementation still satisfies
/// them, so a driver that calls a blocking system API stays synchronous.
public protocol SecureStore: Sendable {

    /// Why this store cannot hold a secret, or `nil` when it can.
    ///
    /// Checked before use. A store that answers non-`nil` throws
    /// ``SecureStoreError/unavailable(_:)`` from every other member rather
    /// than failing silently or degrading to an insecure fallback.
    var unavailableReason: SecureStoreUnavailable? { get async }

    /// The stored bytes, or `nil` when no secret is stored under `key`.
    func read(_ key: SecureStoreKey) async throws(SecureStoreError) -> Data?

    /// Insert or replace the secret stored under `key`.
    func write(_ data: Data, for key: SecureStoreKey) async throws(SecureStoreError)

    /// Remove the secret stored under `key`. Removing a secret that is not
    /// there succeeds.
    func delete(_ key: SecureStoreKey) async throws(SecureStoreError)
}

// MARK: - Convenience

extension SecureStore {

    /// Whether a secret can be stored here right now.
    public var isAvailable: Bool {
        get async { await unavailableReason == nil }
    }
}
