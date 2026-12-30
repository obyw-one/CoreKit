//
//  KeychainManager.swift
//  CoreKitSecurity
//
//  Extracted from WabiSabi — Created by Jeoffrey Thirot on 17/02/2026.
//

#if canImport(Security)

import CoreKit
import Foundation
import Security

/// Protocol for keychain access operations.
///
/// The requirements are `async` so a test double can be an `actor` the compiler
/// checks, instead of an `NSLock` behind `@unchecked Sendable` — a box that only
/// exists because a callback is synchronous (CoreKit#39 review). The real
/// ``KeychainManager`` keeps its synchronous Security-framework calls: a
/// synchronous method satisfies an `async` requirement.
public protocol KeychainManagerProtocol: Sendable {
    func save(_ value: String, for key: String) async throws
    func get(_ key: String) async -> String?
    func delete(_ key: String) async throws
}

/// Thin wrapper around the Security framework keychain APIs.
///
/// Every item this manager writes carries one accessibility class, fixed at
/// construction. The default, ``KeychainAccessibility/whenUnlockedThisDeviceOnly``,
/// is the right answer for a credential a person types in. Pass
/// ``KeychainAccessibility/afterFirstUnlock`` for a key something has to use
/// while the device is locked, such as a signing key a background task reaches
/// for.
nonisolated public struct KeychainManager: KeychainManagerProtocol, Sendable {

    /// The class every item this manager writes is stored under.
    let accessibility: KeychainAccessibility
    private let query: KeychainQuery

    public init(
        service: String = AppIdentity.bundleId,
        accessGroup: String? = nil,
        accessibility: KeychainAccessibility = .whenUnlockedThisDeviceOnly
    ) {
        self.accessibility = accessibility
        query = KeychainQuery(service: service, accessGroup: accessGroup)
    }

    public func save(_ value: String, for key: String) throws {
        let item = query.add(Data(value.utf8), for: key, accessibility: accessibility)
        SecItemDelete(query.remove(key))
        guard SecItemAdd(item, nil) == errSecSuccess else {
            throw KeychainError.saveFailed
        }
    }

    public func get(_ key: String) -> String? {
        var result: AnyObject?
        guard SecItemCopyMatching(query.lookup(key), &result) == errSecSuccess,
              let data = result as? Data
        else {
            return nil
        }
        return String(bytes: data, encoding: .utf8)
    }

    public func delete(_ key: String) throws {
        let status = SecItemDelete(query.remove(key))
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw KeychainError.deleteFailed
        }
    }
}

#endif
