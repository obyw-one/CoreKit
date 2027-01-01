import Foundation

/// One intent waiting to reach the home node.
public struct OutboxEntry: Sendable, Equatable, Codable, Identifiable {
    /// The correlation id the home node dedupes on. It is created once, here, and never regenerated: a retry
    /// that invents a new one is how an intent gets executed twice.
    public let id: SyncID
    public let payload: Data
    public let createdAt: Date
    public private(set) var state: OutboxState
    public private(set) var attempts: Int
    public private(set) var leasedUntil: Date?

    public init(id: SyncID = SyncID(), payload: Data, createdAt: Date = Date(), state: OutboxState = .pending, attempts: Int = 0, leasedUntil: Date? = nil) {
        self.id = id
        self.payload = payload
        self.createdAt = createdAt
        self.state = state
        self.attempts = attempts
        self.leasedUntil = leasedUntil
    }

    mutating func lease(until deadline: Date) {
        state = .draining
        attempts += 1
        leasedUntil = deadline
    }

    mutating func settle() { state = .sent; leasedUntil = nil }
    mutating func release() { state = .pending; leasedUntil = nil }
}

/// Where an entry is in its life. `draining` is persisted BEFORE the send, which is what makes a crash
/// mid-send recoverable: the entry is found again, with its original id.
public enum OutboxState: String, Sendable, Equatable, Codable {
    case pending
    case draining
    case sent
}

public enum OutboxError: Error, Sendable, Equatable {
    case queueFull(capacity: Int)
    case unknownEntry(SyncID)
}

/// Where the outbox keeps its entries. A protocol, so the measurement of whether CoreKit's own
/// `CacheRepository(.raw, .never)` can sit underneath is a choice at the call site rather than a rewrite.
public protocol OutboxStore: Sendable {
    func load() async throws -> [OutboxEntry]
    func save(_ entries: [OutboxEntry]) async throws
}

/// An in-memory store, for a caller that has no persistence yet and for tests.
public actor MemoryOutboxStore: OutboxStore {
    private var entries: [OutboxEntry]
    public init(_ entries: [OutboxEntry] = []) { self.entries = entries }
    public func load() async throws -> [OutboxEntry] { entries }
    public func save(_ next: [OutboxEntry]) async throws { entries = next }
}

/// The queue of intents a client could not send yet.
///
/// Every state change is written through the store before it is acted on, so the answer to "did this intent
/// go out?" survives a kill. An entry keeps its `corr_id` across every retry: the home node's dedupe is what
/// makes a re-send harmless, and it can only work if the id is stable.
public actor IntentOutbox {
    public static let defaultCapacity = 500

    public let capacity: Int
    public let leaseDuration: TimeInterval
    private let store: any OutboxStore
    private var entries: [OutboxEntry] = []
    private var loaded = false

    public init(store: any OutboxStore = MemoryOutboxStore(), capacity: Int = IntentOutbox.defaultCapacity, leaseDuration: TimeInterval = 30) {
        self.store = store
        self.capacity = capacity
        self.leaseDuration = leaseDuration
    }

    /// Reads what survived the last run. A crash between the `.draining` write and the send leaves an entry
    /// leased; it is returned to `pending` here, with the same id, so the next drain re-sends it.
    @discardableResult
    public func restore(now: Date = Date()) async throws -> [OutboxEntry] {
        entries = try await store.load()
        for index in entries.indices where entries[index].state == .draining {
            entries[index].release()
        }
        loaded = true
        try await store.save(entries)
        return entries
    }

    @discardableResult
    public func enqueue(_ payload: Data, id: SyncID = SyncID(), now: Date = Date()) async throws -> OutboxEntry {
        try await loadIfNeeded()
        guard pending.count < capacity else { throw OutboxError.queueFull(capacity: capacity) }
        let entry = OutboxEntry(id: id, payload: payload, createdAt: now)
        entries.append(entry)
        try await store.save(entries)
        return entry
    }

    /// Hands out the next entry to send, writing `.draining` before returning it.
    public func claimNext(now: Date = Date()) async throws -> OutboxEntry? {
        try await loadIfNeeded()
        expireLeases(now: now)
        guard let index = entries.firstIndex(where: { $0.state == .pending }) else { return nil }
        entries[index].lease(until: now.addingTimeInterval(leaseDuration))
        try await store.save(entries)
        return entries[index]
    }

    /// Marks an entry sent. Marking one twice is not an error: a re-drain that finds the entry already settled
    /// must be able to say so without failing the drain.
    public func complete(_ id: SyncID) async throws {
        try await loadIfNeeded()
        guard let index = entries.firstIndex(where: { $0.id == id }) else { throw OutboxError.unknownEntry(id) }
        guard entries[index].state != .sent else { return }
        entries[index].settle()
        try await store.save(entries)
    }

    public var pending: [OutboxEntry] { entries.filter { $0.state != .sent } }
    public var all: [OutboxEntry] { entries }

    /// An entry whose lease ran out goes back to pending: the sender holding it is gone, and the home node will
    /// refuse the duplicate if it did arrive.
    private func expireLeases(now: Date) {
        for index in entries.indices {
            guard entries[index].state == .draining, let deadline = entries[index].leasedUntil, deadline <= now else { continue }
            entries[index].release()
        }
    }

    private func loadIfNeeded() async throws {
        guard !loaded else { return }
        entries = try await store.load()
        loaded = true
    }
}
