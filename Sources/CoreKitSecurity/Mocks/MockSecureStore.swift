//
//  MockSecureStore.swift
//  CoreKitSecurity
//

import Foundation

/// An in-memory ``SecureStore`` for tests, and the store a caller opts into
/// when it has decided memory-only is acceptable.
///
/// An `actor`, so the compiler checks its mutable state rather than a lock
/// behind `@unchecked Sendable` (the CoreKit#39 review). It is declared with
/// no platform condition, so a Linux test can inject it.
///
/// ```swift
/// // a test
/// let store = MockSecureStore()
///
/// // a CI job that has decided memory-only is acceptable, and says why
/// let store = MockSecureStore(
///     unavailableReason: .memoryOnlyByCaller(reason: "CI: no keyring on the agent")
/// )
/// ```
///
/// Passing a reason does **not** stop the store working — it records that
/// nothing is being persisted, so the choice shows up in a log instead of
/// looking like a defect. Pass one of the other ``SecureStoreUnavailable``
/// cases to simulate a store that refuses.
public actor MockSecureStore: SecureStore {

    private var items: [SecureStoreKey: Data] = [:]

    /// Why this store reports itself unavailable, if it does.
    public let unavailableReason: SecureStoreUnavailable?

    /// Reads, writes and deletes attempted so far, in order. Lets a test
    /// assert that a caller checked availability before touching the store.
    public private(set) var operations: [Operation] = []

    /// One attempted operation.
    public enum Operation: Sendable, Equatable {
        case read(SecureStoreKey)
        case write(SecureStoreKey)
        case delete(SecureStoreKey)
    }

    /// - Parameters:
    ///   - unavailableReason: `nil` for a store that works. A reason other
    ///     than `.memoryOnlyByCaller` makes every operation throw.
    ///   - seeded: secrets present before the first call.
    public init(
        unavailableReason: SecureStoreUnavailable? = nil,
        seeded: [SecureStoreKey: Data] = [:]
    ) {
        self.unavailableReason = unavailableReason
        items = seeded
    }

    /// Throws when the store was constructed as genuinely unusable.
    /// `.memoryOnlyByCaller` is a record, not a refusal.
    private func refuseIfUnusable() throws(SecureStoreError) {
        guard let unavailableReason else { return }
        if case .memoryOnlyByCaller = unavailableReason { return }
        throw SecureStoreError.unavailable(unavailableReason)
    }

    public func read(_ key: SecureStoreKey) throws(SecureStoreError) -> Data? {
        operations.append(.read(key))
        try refuseIfUnusable()
        return items[key]
    }

    public func write(_ data: Data, for key: SecureStoreKey) throws(SecureStoreError) {
        operations.append(.write(key))
        try refuseIfUnusable()
        items[key] = data
    }

    public func delete(_ key: SecureStoreKey) throws(SecureStoreError) {
        operations.append(.delete(key))
        try refuseIfUnusable()
        items[key] = nil
    }

    /// Forget every secret and every recorded operation.
    public func reset() {
        items = [:]
        operations = []
    }
}
