//
//  AppleSecureStore.swift
//  CoreKitSecurity
//

import Foundation

#if canImport(Security)
import Security
#endif

/// The ``SecureStore`` backed by Apple's Keychain.
///
/// Declared on every platform on purpose. Off Apple it compiles to a stub
/// that answers ``SecureStoreUnavailable/noBackendOnThisPlatform(platform:)``,
/// so a DI assembly can name this type unconditionally and a consumer learns
/// at runtime that there is no Keychain here — instead of the type vanishing
/// and the build failing somewhere unrelated.
///
/// ```swift
/// // a signing key a background task must reach while the device is locked
/// let store = AppleSecureStore(accessibility: .afterFirstUnlockThisDeviceOnly)
/// ```
public struct AppleSecureStore: SecureStore, Sendable {

    /// The class every item this store writes is stored under.
    let accessibility: KeychainAccessibility

    /// - Parameter accessibility: defaults to the strictest useful class,
    ///   which is what ``KeychainManager`` has always written.
    public init(accessibility: KeychainAccessibility = .whenUnlockedThisDeviceOnly) {
        self.accessibility = accessibility
    }
}

#if canImport(Security)

extension AppleSecureStore {

    /// Whether the data-protection Keychain will accept a write.
    ///
    /// Determined by writing a throwaway item under a random account and
    /// removing it again, because the Security framework reports a missing
    /// `keychain-access-groups` entitlement only when something is actually
    /// stored. A team-signed binary with no `.app` wrapper fails here, and
    /// that is the case worth naming: the Keychain is present, this process
    /// may not use it.
    ///
    /// The probe writes. It is cheap, but it is not free — check it once at
    /// assembly time rather than before every read.
    public var unavailableReason: SecureStoreUnavailable? {
        let probe = SecureStoreKey(service: "corekit.securestore.probe", account: UUID().uuidString)
        let query = Self.query(for: probe)
        let status = SecItemAdd(query.add(Data([0x00]), for: probe.account, accessibility: accessibility), nil)
        switch status {
        case errSecSuccess:
            SecItemDelete(query.remove(probe.account))
            return nil
        case errSecMissingEntitlement:
            return .notPermitted(
                reason: "keychain-access-groups entitlement absent — a team-signed binary needs an .app wrapper to persist"
            )
        default:
            return .backendNotReachable(reason: "SecItemAdd probe returned OSStatus \(status)")
        }
    }

    public func read(_ key: SecureStoreKey) throws(SecureStoreError) -> Data? {
        var item: CFTypeRef?
        let status = SecItemCopyMatching(Self.query(for: key).lookup(key.account), &item)
        switch status {
        case errSecSuccess:
            guard let data = item as? Data else {
                throw SecureStoreError.readFailed(reason: "keychain returned a non-Data value")
            }
            return data
        case errSecItemNotFound:
            return nil
        default:
            throw Self.failure(status, as: .read)
        }
    }

    public func write(_ data: Data, for key: SecureStoreKey) throws(SecureStoreError) {
        let query = Self.query(for: key)
        SecItemDelete(query.remove(key.account))
        let status = SecItemAdd(query.add(data, for: key.account, accessibility: accessibility), nil)
        guard status == errSecSuccess else {
            throw Self.failure(status, as: .write)
        }
    }

    public func delete(_ key: SecureStoreKey) throws(SecureStoreError) {
        let status = SecItemDelete(Self.query(for: key).remove(key.account))
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw Self.failure(status, as: .delete)
        }
    }

    /// The query builder for one key's service and access group.
    static func query(for key: SecureStoreKey) -> KeychainQuery {
        KeychainQuery(service: key.service, accessGroup: key.accessGroup)
    }

    /// Which operation a failure came from.
    enum Operation: Sendable { case read, write, delete }

    /// Turns an `OSStatus` into the error a caller can act on.
    ///
    /// `errSecMissingEntitlement` becomes ``SecureStoreError/unavailable(_:)``
    /// rather than an operation failure, because the store is the thing that
    /// is unusable, not the call. It is deliberately NOT folded into "no item
    /// found": a caller that cannot tell "you have no key" from "you may not
    /// read keys" will happily mint a second identity.
    static func failure(_ status: OSStatus, as operation: Operation) -> SecureStoreError {
        if status == errSecMissingEntitlement {
            return .unavailable(.notPermitted(reason: "keychain-access-groups entitlement absent"))
        }
        if status == errSecInteractionNotAllowed {
            return .unavailable(.backendNotReachable(reason: "keychain locked — item is not accessible in this state"))
        }
        let detail = "OSStatus \(status)"
        switch operation {
        case .read: return .readFailed(reason: detail)
        case .write: return .writeFailed(reason: detail)
        case .delete: return .deleteFailed(reason: detail)
        }
    }
}

#else

extension AppleSecureStore {

    /// There is no Apple Keychain on this platform.
    public var unavailableReason: SecureStoreUnavailable? {
        .noBackendOnThisPlatform(platform: SecureStorePlatform.name)
    }

    public func read(_ key: SecureStoreKey) throws(SecureStoreError) -> Data? {
        throw SecureStoreError.unavailable(.noBackendOnThisPlatform(platform: SecureStorePlatform.name))
    }

    public func write(_ data: Data, for key: SecureStoreKey) throws(SecureStoreError) {
        throw SecureStoreError.unavailable(.noBackendOnThisPlatform(platform: SecureStorePlatform.name))
    }

    public func delete(_ key: SecureStoreKey) throws(SecureStoreError) {
        throw SecureStoreError.unavailable(.noBackendOnThisPlatform(platform: SecureStorePlatform.name))
    }
}

#endif
