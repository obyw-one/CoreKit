//
//  KeychainQueryTests.swift
//  CoreKitSecurityTests
//

#if canImport(Security)

import Foundation
import Security
import Testing
@testable import CoreKitSecurity

/// What ``KeychainManager`` asks the Security framework for, read without
/// writing to the machine's real keychain.
@Suite("KeychainQuery")
struct KeychainQueryTests {

    private func makeSUT(service: String = "test.service", accessGroup: String? = nil) -> KeychainQuery {
        KeychainQuery(service: service, accessGroup: accessGroup)
    }

    private func attribute(_ key: CFString, of query: CFDictionary) -> Any? {
        (query as NSDictionary)[key]
    }

    /// A CFString-valued attribute, read as a `String` so two of them compare.
    private func name(_ key: CFString, of query: CFDictionary) -> String? {
        attribute(key, of: query) as? String
    }

    // MARK: - Accessibility travels on the stored item

    @Test("The stored item carries the manager's accessibility class", arguments: KeychainAccessibility.allCases)
    func addCarriesAccessibility(_ accessibility: KeychainAccessibility) {
        let query = makeSUT().add(Data("v".utf8), for: "account", accessibility: accessibility)
        #expect(name(kSecAttrAccessible, of: query) == accessibility.secAttribute as String)
    }

    @Test("The four classes map to four distinct kSecAttrAccessible values")
    func classesAreDistinct() {
        let values = KeychainAccessibility.allCases.map { $0.secAttribute as String }
        #expect(Set(values).count == KeychainAccessibility.allCases.count)
    }

    // MARK: - Lookup must not filter on accessibility

    /// Regression: `get` used to put `kSecAttrAccessible` in its search query,
    /// which is a storage attribute and not part of a generic password's
    /// primary key. With it present, an item saved under any class other than
    /// the one being queried reads back as missing — so an accessibility
    /// parameter would have been unusable.
    @Test("The lookup query does not filter on kSecAttrAccessible")
    func lookupIgnoresAccessibility() {
        let query = makeSUT().lookup("account")
        #expect(attribute(kSecAttrAccessible, of: query) == nil)
    }

    @Test("The remove query does not filter on kSecAttrAccessible")
    func removeIgnoresAccessibility() {
        let query = makeSUT().remove("account")
        #expect(attribute(kSecAttrAccessible, of: query) == nil)
    }

    // MARK: - Identity

    @Test("Every query is a generic password for the manager's service and the caller's account")
    func identityIsCarried() {
        let sut = makeSUT(service: "io.example.app")
        let queries = [
            sut.add(Data(), for: "token", accessibility: .whenUnlocked),
            sut.lookup("token"),
            sut.remove("token"),
        ]
        for query in queries {
            #expect(name(kSecClass, of: query) == kSecClassGenericPassword as String)
            #expect(attribute(kSecAttrService, of: query) as? String == "io.example.app")
            #expect(attribute(kSecAttrAccount, of: query) as? String == "token")
        }
    }

    @Test("An access group is carried when there is one, and absent when there is not")
    func accessGroupIsOptional() {
        #expect(attribute(kSecAttrAccessGroup, of: makeSUT().lookup("k")) == nil)
        let shared = makeSUT(accessGroup: "ABC.io.example.shared").lookup("k")
        #expect(attribute(kSecAttrAccessGroup, of: shared) as? String == "ABC.io.example.shared")
    }

    @Test("The lookup query asks for the data, one item at most")
    func lookupAsksForData() {
        let query = makeSUT().lookup("k")
        #expect(attribute(kSecReturnData, of: query) as? Bool == true)
        #expect(name(kSecMatchLimit, of: query) == kSecMatchLimitOne as String)
    }

    @Test("The stored item carries the value")
    func addCarriesValue() {
        let query = makeSUT().add(Data("secret".utf8), for: "k", accessibility: .whenUnlocked)
        #expect(attribute(kSecValueData, of: query) as? Data == Data("secret".utf8))
    }

    // MARK: - What each class promises

    @Test("Only the afterFirstUnlock classes are readable while the device is locked")
    func readableWhileLocked() {
        #expect(KeychainAccessibility.afterFirstUnlock.readableWhileLocked)
        #expect(KeychainAccessibility.afterFirstUnlockThisDeviceOnly.readableWhileLocked)
        #expect(!KeychainAccessibility.whenUnlocked.readableWhileLocked)
        #expect(!KeychainAccessibility.whenUnlockedThisDeviceOnly.readableWhileLocked)
    }

    @Test("Only the ThisDeviceOnly classes refuse to migrate to a new device")
    func migratesToANewDevice() {
        #expect(KeychainAccessibility.whenUnlocked.migratesToANewDevice)
        #expect(KeychainAccessibility.afterFirstUnlock.migratesToANewDevice)
        #expect(!KeychainAccessibility.whenUnlockedThisDeviceOnly.migratesToANewDevice)
        #expect(!KeychainAccessibility.afterFirstUnlockThisDeviceOnly.migratesToANewDevice)
    }
}

#endif
