//
//  KeychainManager.swift
//  CoreKitSecurity
//
//  Extracted from WabiSabi — Created by Jeoffrey Thirot on 17/02/2026.
//

import CoreKit
import Foundation

// MARK: - KeychainManagerProtocol

/// Stores a string secret under a key.
///
/// Superseded by ``SecureStore``, which carries `Data` and reports why a
/// platform has no backend. This protocol stays so existing callers keep
/// compiling; new code takes `any SecureStore`.
///
/// The requirements are `async` so a test double can be an `actor` the compiler
/// checks, instead of an `NSLock` behind `@unchecked Sendable` — a box that only
/// exists because a callback is synchronous (CoreKit#39 review).
public protocol KeychainManagerProtocol: Sendable {
    func save(_ value: String, for key: String) async throws
    func get(_ key: String) async -> String?
    func delete(_ key: String) async throws
}

// MARK: - KeychainManager

/// A ``SecureStore`` addressed by string keys and string values.
///
/// Compiles on every platform: off Apple the underlying store reports that it
/// has no backend, and ``get(_:)`` answers `nil` rather than the module
/// vanishing.
///
/// Every item carries one accessibility class, fixed at construction. The
/// default, ``KeychainAccessibility/whenUnlockedThisDeviceOnly``, suits a
/// credential a person types in. Pass
/// ``KeychainAccessibility/afterFirstUnlock`` for a key something has to use
/// while the device is locked, such as a signing key a background task reaches
/// for.
nonisolated public struct KeychainManager: KeychainManagerProtocol, Sendable {

    private let store: any SecureStore
    private let service: String
    private let accessGroup: String?

    /// The class every item this manager writes is stored under.
    let accessibility: KeychainAccessibility

    /// - Parameters:
    ///   - service: the owning application or subsystem.
    ///   - accessGroup: an Apple keychain access group, when items are shared.
    ///   - accessibility: the class every item written here is stored under.
    public init(
        service: String = AppIdentity.bundleId,
        accessGroup: String? = nil,
        accessibility: KeychainAccessibility = .whenUnlockedThisDeviceOnly
    ) {
        self.init(
            store: AppleSecureStore(accessibility: accessibility),
            service: service,
            accessGroup: accessGroup,
            accessibility: accessibility
        )
    }

    /// - Parameter store: where the bytes go. Injected so a caller on a
    ///   platform Apple's Keychain does not serve can supply its own driver.
    public init(
        store: any SecureStore,
        service: String = AppIdentity.bundleId,
        accessGroup: String? = nil,
        accessibility: KeychainAccessibility = .whenUnlockedThisDeviceOnly
    ) {
        self.store = store
        self.service = service
        self.accessGroup = accessGroup
        self.accessibility = accessibility
    }

    public func save(_ value: String, for key: String) async throws {
        try await store.write(Data(value.utf8), for: storeKey(key))
    }

    public func get(_ key: String) async -> String? {
        guard let data = try? await store.read(storeKey(key)) else { return nil }
        return String(bytes: data, encoding: .utf8)
    }

    public func delete(_ key: String) async throws {
        try await store.delete(storeKey(key))
    }

    private func storeKey(_ key: String) -> SecureStoreKey {
        SecureStoreKey(service: service, account: key, accessGroup: accessGroup)
    }
}
