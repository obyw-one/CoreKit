//
//  AppleSecureStoreTests.swift
//  CoreKitSecurityTests
//

import Foundation
import Testing
@testable import CoreKitSecurity

#if canImport(Security)
import Security
#endif

/// The Apple driver's decisions, read without touching the real Keychain.
///
/// Nothing here calls `SecItem*`. The two things worth pinning are pure: the
/// query a key is turned into, and the error an `OSStatus` becomes. Round
/// tripping a real secret would write to the machine's login keychain, which
/// a test must never do (spec 5293c07b BR-SS-10).
@Suite("AppleSecureStore")
struct AppleSecureStoreTests {

    private let key = SecureStoreKey(
        service: "io.example.app",
        account: "signing-seed",
        accessGroup: "ABC.io.example.shared"
    )

    // MARK: - The type exists everywhere

    @Test("The driver is nameable as the protocol on any platform")
    func isASecureStore() {
        let store: any SecureStore = AppleSecureStore()
        #expect(store is AppleSecureStore)
    }

    @Test("The default accessibility is unchanged from KeychainManager's")
    func defaultAccessibility() {
        #expect(AppleSecureStore().accessibility == .whenUnlockedThisDeviceOnly)
    }

    @Test("A caller that needs the key while locked can ask for it")
    func lockedReadableAccessibility() {
        let signing = AppleSecureStore(accessibility: .afterFirstUnlockThisDeviceOnly)
        #expect(signing.accessibility.readableWhileLocked)
        #expect(!signing.accessibility.migratesToANewDevice)
    }

    #if canImport(Security)

    // MARK: - A key becomes a query

    @Test("The key's service and access group reach the query")
    func keyBecomesQuery() {
        let query = AppleSecureStore.query(for: key).lookup(key.account)
        let dict = query as NSDictionary
        #expect(dict[kSecAttrService] as? String == "io.example.app")
        #expect(dict[kSecAttrAccount] as? String == "signing-seed")
        #expect(dict[kSecAttrAccessGroup] as? String == "ABC.io.example.shared")
    }

    @Test("The store's accessibility reaches the written item")
    func accessibilityReachesTheItem() {
        let store = AppleSecureStore(accessibility: .afterFirstUnlock)
        let item = AppleSecureStore.query(for: key)
            .add(Data("v".utf8), for: key.account, accessibility: store.accessibility)
        let stored = (item as NSDictionary)[kSecAttrAccessible] as? String
        #expect(stored == KeychainAccessibility.afterFirstUnlock.secAttribute as String)
    }

    // MARK: - An OSStatus becomes an actionable error

    /// A missing entitlement means the STORE is unusable, not that this one
    /// call failed — so it maps to `.unavailable`, whatever the operation.
    @Test("A missing entitlement is an unavailable store, not an operation failure")
    func missingEntitlementIsUnavailable() {
        for op in [AppleSecureStore.Operation.read, .write, .delete] {
            let error = AppleSecureStore.failure(errSecMissingEntitlement, as: op)
            guard case .unavailable(.notPermitted) = error else {
                Issue.record("\(op) mapped a missing entitlement to \(error)")
                continue
            }
        }
    }

    /// Regression guard on a conflation worth naming: shi-secrets'
    /// `SystemKeychainStore.read` returns `nil` for `errSecMissingEntitlement`,
    /// which tells a caller "you have no key" when the truth is "you may not
    /// read keys". A caller that cannot tell those apart mints a second
    /// identity. This driver keeps them distinct.
    @Test("Refused is not the same answer as absent")
    func refusedIsNotAbsent() {
        let refused = AppleSecureStore.failure(errSecMissingEntitlement, as: .read)
        #expect(refused != .readFailed(reason: "OSStatus \(errSecMissingEntitlement)"))
        if case .unavailable = refused {} else {
            Issue.record("a refusal must not read as an ordinary read failure")
        }
    }

    @Test("A locked keychain is reported as the backend being out of reach")
    func lockedKeychainIsUnavailable() {
        let error = AppleSecureStore.failure(errSecInteractionNotAllowed, as: .read)
        guard case .unavailable(.backendNotReachable) = error else {
            Issue.record("a locked keychain mapped to \(error)")
            return
        }
    }

    @Test("Any other status is reported against the operation that produced it")
    func otherStatusNamesTheOperation() {
        #expect(AppleSecureStore.failure(errSecDecode, as: .read) == .readFailed(reason: "OSStatus \(errSecDecode)"))
        #expect(AppleSecureStore.failure(errSecDecode, as: .write) == .writeFailed(reason: "OSStatus \(errSecDecode)"))
        #expect(AppleSecureStore.failure(errSecDecode, as: .delete) == .deleteFailed(reason: "OSStatus \(errSecDecode)"))
    }

    #else

    // MARK: - Off Apple, the driver refuses by name

    @Test("Off Apple the store names the platform instead of vanishing")
    func stubNamesThePlatform() async {
        let reason = await AppleSecureStore().unavailableReason
        guard case .noBackendOnThisPlatform(let platform) = reason else {
            Issue.record("expected noBackendOnThisPlatform, got \(String(describing: reason))")
            return
        }
        #expect(!platform.isEmpty)
        #expect(platform != "an unrecognised platform")
    }

    @Test("Off Apple every operation throws, and says why")
    func stubThrows() async {
        let store = AppleSecureStore()
        let expected = SecureStoreError.unavailable(
            .noBackendOnThisPlatform(platform: SecureStorePlatform.name)
        )
        await #expect(throws: expected) { _ = try await store.read(key) }
        await #expect(throws: expected) { try await store.write(Data(), for: key) }
        await #expect(throws: expected) { try await store.delete(key) }
    }

    #endif
}
