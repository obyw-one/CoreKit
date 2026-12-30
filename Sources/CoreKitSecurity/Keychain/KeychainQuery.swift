//
//  KeychainQuery.swift
//  CoreKitSecurity
//

#if canImport(Security)

import Foundation
import Security

/// Builds the dictionaries ``KeychainManager`` hands to `SecItemAdd`,
/// `SecItemCopyMatching` and `SecItemDelete`.
///
/// Building a query is separate from running one so a test can read what the
/// manager is about to ask for without writing to the machine's real keychain.
struct KeychainQuery: Sendable {

    let service: String
    let accessGroup: String?

    /// The attributes that identify one generic-password item.
    private var identity: [CFString: Any] {
        var query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
        ]
        if let accessGroup {
            query[kSecAttrAccessGroup] = accessGroup
        }
        return query
    }

    /// The item to add, carrying its value and its accessibility class.
    func add(_ data: Data, for account: String, accessibility: KeychainAccessibility) -> CFDictionary {
        var query = identity
        query[kSecAttrAccount] = account
        query[kSecValueData] = data
        query[kSecAttrAccessible] = accessibility.secAttribute
        return query as CFDictionary
    }

    /// The item to look up.
    ///
    /// `kSecAttrAccessible` is deliberately absent: it is a storage attribute,
    /// not part of a generic password's primary key, and matching on it makes
    /// an item saved under any other class read back as missing.
    func lookup(_ account: String) -> CFDictionary {
        var query = identity
        query[kSecAttrAccount] = account
        query[kSecReturnData] = true
        query[kSecMatchLimit] = kSecMatchLimitOne
        return query as CFDictionary
    }

    /// The item to remove.
    func remove(_ account: String) -> CFDictionary {
        var query = identity
        query[kSecAttrAccount] = account
        return query as CFDictionary
    }
}

#endif
