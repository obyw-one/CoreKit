import CoreKit
import Foundation
import Testing

@testable import CoreKitSecurity

@Suite("SystemdCredsSecureStore")
struct SystemdCredsSecureStoreTests {

    @Test("A secret round-trips through the injected runner")
    func roundTripsThroughTheRunner() async throws {
        let store = SystemdCredsSecureStore.injected(directory: Self.scratch(), runner: SealingRunner())
        let key = SecureStoreKey(service: "example.test", account: "signing-seed")
        let secret = Data([0x01, 0x02, 0x03, 0xFF])

        try await store.write(secret, for: key)

        #expect(try await store.read(key) == secret)
    }

    @Test("What reaches the disk is sealed, never the secret itself")
    func theDiskHoldsCiphertextOnly() async throws {
        let directory = Self.scratch()
        let store = SystemdCredsSecureStore.injected(directory: directory, runner: SealingRunner())
        let key = SecureStoreKey(service: "example.test", account: "signing-seed")
        let secret = Data("a-real-secret".utf8)

        try await store.write(secret, for: key)

        let onDisk = try #require(Self.onlyFile(in: directory))
        #expect(onDisk != secret)
    }

    @Test("No TPM refuses the write and leaves nothing on disk")
    func noTpmRefusesAndWritesNothing() async throws {
        let directory = Self.scratch()
        let refusing = UnavailableSystemdCredsRunner(
            reason: .backendNotReachable(reason: "no TPM2 device")
        )
        let store = SystemdCredsSecureStore.injected(directory: directory, runner: refusing)
        let key = SecureStoreKey(service: "example.test", account: "signing-seed")

        await #expect(throws: SecureStoreError.unavailable(.backendNotReachable(reason: "no TPM2 device"))) {
            try await store.write(Data("secret".utf8), for: key)
        }

        #expect(Self.onlyFile(in: directory) == nil)
    }

    @Test("An unusable runner makes the store report the reason")
    func anUnusableRunnerIsReported() async {
        let refusing = UnavailableSystemdCredsRunner(
            reason: .backendNotReachable(reason: "systemd-creds not installed")
        )
        let store = SystemdCredsSecureStore.injected(directory: Self.scratch(), runner: refusing)

        #expect(await store.unavailableReason == .backendNotReachable(reason: "systemd-creds not installed"))
        #expect(await store.isAvailable == false)
    }

    @Test("Reading a key that was never written returns nil, not an error")
    func absentKeyReadsAsNil() async throws {
        let store = SystemdCredsSecureStore.injected(directory: Self.scratch(), runner: SealingRunner())

        #expect(try await store.read(SecureStoreKey(service: "example.test", account: "absent")) == nil)
    }

    @Test("Deleting a secret that is not there succeeds")
    func deletingAnAbsentSecretSucceeds() async throws {
        let store = SystemdCredsSecureStore.injected(directory: Self.scratch(), runner: SealingRunner())

        try await store.delete(SecureStoreKey(service: "example.test", account: "absent"))
    }

    @Test("Service and account both take part in the blob's identity")
    func serviceAndAccountBothIdentify() {
        let first = SecureStoreKey(service: "example.test", account: "one")
        let second = SecureStoreKey(service: "example.test", account: "two")
        let third = SecureStoreKey(service: "other.test", account: "one")

        #expect(SystemdCredsSecureStore.fileName(for: first) != SystemdCredsSecureStore.fileName(for: second))
        #expect(SystemdCredsSecureStore.fileName(for: first) != SystemdCredsSecureStore.fileName(for: third))
    }

    @Test("A separator in the service cannot escape the directory")
    func aSeparatorCannotEscapeTheDirectory() {
        let climb = PathVocabulary.parentComponent + PathVocabulary.wireSeparator
        let name = SystemdCredsSecureStore.fileName(
            for: SecureStoreKey(service: climb + climb + "etc", account: "passwd")
        )

        #expect(!name.contains(PathVocabulary.wireSeparator))
        #expect(!name.contains(PathVocabulary.parentComponent))
    }

    // MARK: - Fixtures

    private static func scratch() -> URL {
        URL(fileURLWithPath: NSTemporaryDirectory())
            .appending(path: "systemd-creds-tests")
            .appending(path: UUID().uuidString)
    }

    private static func onlyFile(in directory: URL) -> Data? {
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: directory.path),
              let first = names.first
        else { return nil }
        return try? Data(contentsOf: directory.appending(path: first))
    }
}

/// Seals by reversing the bytes: enough for the store to prove it never
/// writes what the caller handed it, with no TPM anywhere.
private struct SealingRunner: SystemdCredsRunner, Sendable {

    func encrypt(_ data: Data) async throws(SecureStoreUnavailable) -> Data {
        Data(data.reversed())
    }

    func decrypt(_ blob: Data) async throws(SecureStoreUnavailable) -> Data {
        Data(blob.reversed())
    }
}
