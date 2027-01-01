import CoreKit
import Foundation
import Testing

@testable import CoreKitSecurity

@Suite("KeychainManager over SecureStore")
struct KeychainManagerShimTests {

    @Test("The string API reads back what the store holds as bytes")
    func theDeprecatedStringApiStillReadsWhatSecureStoreWrote() async throws {
        let store = MockSecureStore()
        let manager = KeychainManager(store: store, service: "example.test")

        try await manager.save("a-token", for: "accessToken")

        #expect(await manager.get("accessToken") == "a-token")
        let raw = try await store.read(SecureStoreKey(service: "example.test", account: "accessToken"))
        #expect(raw == Data("a-token".utf8))
    }

    @Test("A key the store never held reads as nil")
    func anAbsentKeyReadsAsNil() async {
        let manager = KeychainManager(store: MockSecureStore(), service: "example.test")

        #expect(await manager.get("absent") == nil)
    }

    @Test("Delete removes the value the string API can see")
    func deleteRemovesTheValue() async throws {
        let manager = KeychainManager(store: MockSecureStore(), service: "example.test")
        try await manager.save("a-token", for: "accessToken")

        try await manager.delete("accessToken")

        #expect(await manager.get("accessToken") == nil)
    }

    @Test("Two services do not see each other's keys")
    func servicesAreIsolated() async throws {
        let store = MockSecureStore()
        let first = KeychainManager(store: store, service: "first.test")
        let second = KeychainManager(store: store, service: "second.test")

        try await first.save("first-token", for: "accessToken")

        #expect(await second.get("accessToken") == nil)
        #expect(await first.get("accessToken") == "first-token")
    }
}
