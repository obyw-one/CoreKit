//
//  SecureStoreTests.swift
//  CoreKitSecurityTests
//

import Foundation
import Testing
@testable import CoreKitSecurity

/// The platform-neutral half of CoreKitSecurity.
///
/// This suite carries **no** `#if`. That is the point of spec 5293c07b
/// BR-SS-01: before it, every file in this module was fenced behind
/// `canImport(Security)`, so on Linux the module was empty, a consumer could
/// not name the protocol, and the Linux CI gate passed because there was
/// nothing left to run. If this suite ever stops compiling on Linux, that
/// regression is back.
@Suite("SecureStore")
struct SecureStoreTests {

    private let key = SecureStoreKey(service: "io.example.app", account: "signing-seed")

    // MARK: - The protocol is nameable without a driver

    @Test("A consumer can hold the protocol existentially on any platform")
    func protocolIsNameable() async {
        let store: any SecureStore = MockSecureStore()
        #expect(await store.isAvailable)
    }

    // MARK: - Round trip

    @Test("A secret written under a key reads back byte for byte")
    func roundTrip() async throws {
        let store = MockSecureStore()
        let seed = Data((0..<32).map { UInt8($0) })
        try await store.write(seed, for: key)
        #expect(try await store.read(key) == seed)
    }

    /// `0x80` onwards is not valid UTF-8, so a `String`-only store could not
    /// carry these bytes at all — which is why the client base64s its seed.
    @Test("Bytes are stored as bytes — no text encoding in the way")
    func storesArbitraryBytes() async throws {
        let store = MockSecureStore()
        let raw = Data([0x00, 0x80, 0xFF, 0xFE])
        try await store.write(raw, for: key)
        #expect(try await store.read(key) == raw)
    }

    @Test("Reading a key that was never written returns nil, not an error")
    func readingAbsentKeyIsNil() async throws {
        #expect(try await MockSecureStore().read(key) == nil)
    }

    @Test("Deleting a secret that is not there succeeds")
    func deletingAbsentKeySucceeds() async throws {
        try await MockSecureStore().delete(key)
    }

    @Test("A write replaces the previous secret under the same key")
    func writeReplaces() async throws {
        let store = MockSecureStore()
        try await store.write(Data("first".utf8), for: key)
        try await store.write(Data("second".utf8), for: key)
        #expect(try await store.read(key) == Data("second".utf8))
    }

    // MARK: - Keys are distinct

    @Test("Service, account and access group all take part in identity")
    func keyIdentity() async throws {
        let store = MockSecureStore()
        let a = SecureStoreKey(service: "svc", account: "one")
        let b = SecureStoreKey(service: "svc", account: "two")
        let c = SecureStoreKey(service: "other", account: "one")
        let d = SecureStoreKey(service: "svc", account: "one", accessGroup: "group")
        for (i, k) in [a, b, c, d].enumerated() {
            try await store.write(Data([UInt8(i)]), for: k)
        }
        #expect(try await store.read(a) == Data([0]))
        #expect(try await store.read(b) == Data([1]))
        #expect(try await store.read(c) == Data([2]))
        #expect(try await store.read(d) == Data([3]))
    }

    // MARK: - Unavailability is a value, not silence

    @Test("An unusable store refuses every operation and names the reason")
    func unusableStoreRefuses() async {
        let reason = SecureStoreUnavailable.backendNotReachable(reason: "no session bus")
        let store = MockSecureStore(unavailableReason: reason)

        #expect(await !store.isAvailable)
        await #expect(throws: SecureStoreError.unavailable(reason)) {
            try await store.write(Data("x".utf8), for: key)
        }
        await #expect(throws: SecureStoreError.unavailable(reason)) {
            _ = try await store.read(key)
        }
    }

    @Test("A platform with no driver says so, and says which platform")
    func noBackendNamesThePlatform() async {
        let store = MockSecureStore(unavailableReason: .noBackendOnThisPlatform(platform: "Windows"))
        let reason = await store.unavailableReason
        #expect(reason?.description.contains("Windows") == true)
    }

    // MARK: - Memory-only is opt-in, and recorded (BR-SS-05a)

    /// The store reports itself unavailable, so the choice reaches a log or a
    /// support bundle, **and** it still works, because the caller opted in.
    /// Both halves matter: either one alone is a different behaviour.
    @Test("Memory-only is a record, not a refusal — the caller asked for it")
    func memoryOnlyStillWorks() async throws {
        let store = MockSecureStore(
            unavailableReason: .memoryOnlyByCaller(reason: "CI: no keyring on the agent")
        )
        #expect(await !store.isAvailable)
        try await store.write(Data("token".utf8), for: key)
        #expect(try await store.read(key) == Data("token".utf8))
    }

    @Test("The opt-in carries the caller's reason, so the choice is attributable")
    func memoryOnlyRecordsWhy() async {
        let store = MockSecureStore(
            unavailableReason: .memoryOnlyByCaller(reason: "CI: no keyring on the agent")
        )
        let described = await store.unavailableReason?.description
        #expect(described?.contains("CI: no keyring on the agent") == true)
        #expect(described?.contains("by the caller") == true)
    }

    // MARK: - The mock records what a caller did

    @Test("Operations are recorded in order, including ones that threw")
    func operationsAreRecorded() async {
        let store = MockSecureStore(unavailableReason: .notPermitted(reason: "no entitlement"))
        _ = try? await store.read(key)
        try? await store.delete(key)
        #expect(await store.operations == [.read(key), .delete(key)])
    }
}
