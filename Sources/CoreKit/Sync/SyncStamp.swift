import Foundation

/// An element identifier the reconciler can order.
///
/// `Reconciler` requires `Element.ID: Comparable` and `UUID` is not, so a UUID-keyed type cannot be reconciled
/// directly. This wrapper supplies the ordering without asking every caller to change its identifiers.
public struct SyncID: Sendable, Hashable, Comparable, Codable, CustomStringConvertible {
    public let uuid: UUID

    public init(_ uuid: UUID = UUID()) { self.uuid = uuid }

    public var description: String { uuid.uuidString }

    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.uuid.uuidString < rhs.uuid.uuidString }
}

/// When a write happened, who made it, and what it contained — as plain values.
///
/// This is the seam that keeps CoreKit's dependency graph from growing: the order key arrives as a `UInt64`, a
/// `UUID` and a hash, so `Sync/` links neither `ShiClock` nor shi-time-sync, and the CoreKit to shi-time-sync to
/// ShikkiCore cycle cannot form. A caller holding a real hybrid logical clock lowers its timestamp into this
/// type at the boundary; nothing here knows that such a clock exists.
public struct SyncStamp: Sendable, Hashable, Comparable, Codable {
    /// The hybrid logical timestamp, already encoded as the caller's clock encodes it.
    public let timestamp: UInt64
    /// Which writer produced the value.
    public let writer: UUID
    /// A hash of the payload, which is what keeps two writers sharing one identity from colliding silently.
    public let contentHash: UInt64

    public init(timestamp: UInt64, writer: UUID, contentHash: UInt64) {
        self.timestamp = timestamp
        self.writer = writer
        self.contentHash = contentHash
    }

    /// A total order: time, then writer, then content. Every replica sorts the same way, which is what makes a
    /// fold order-independent.
    public static func < (lhs: Self, rhs: Self) -> Bool {
        if lhs.timestamp != rhs.timestamp { return lhs.timestamp < rhs.timestamp }
        if lhs.writer != rhs.writer { return lhs.writer.uuidString < rhs.writer.uuidString }
        return lhs.contentHash < rhs.contentHash
    }

    /// Two stamps from the same writer at the same instant carrying different payloads: the signature of a store
    /// that was cloned, since one writer cannot legitimately write twice at one instant.
    public func isDuplicateWriter(of other: Self) -> Bool {
        timestamp == other.timestamp && writer == other.writer && contentHash != other.contentHash
    }
}

/// What a merge had to decide, reported rather than silently applied.
public enum SyncEvent: Sendable, Equatable {
    /// Two writes to one field were concurrent; the winner is by total order and the loser is kept.
    case mergeConflict(field: String, winner: SyncStamp, loser: SyncStamp)
    /// One writer identity produced two different payloads at one instant: the store was cloned.
    case duplicateWriter(field: String, stamp: SyncStamp, otherHash: UInt64)
}

/// How a type merges with another of its kind.
///
/// `mergeClass` has no default on purpose: a type that declares no class does not compile against this protocol,
/// so a new entity cannot be added to `Sync/` without stating how two replicas of it are joined.
public protocol SyncJoin: Sendable, Equatable {
    static var mergeClass: SyncMergeClass { get }
    /// Joins `other` into `self`. Must be commutative, associative and idempotent.
    mutating func join(_ other: Self, events: inout [SyncEvent])
}

/// The join laws a type claims to obey.
public enum SyncMergeClass: String, Sendable, Equatable, CaseIterable {
    case growOnlySet
    case fieldRegister
    case observedRemoveSet
    case monotonicStatus
}

extension SyncJoin {
    /// A join with the events discarded, for callers that only want the state.
    public func joined(with other: Self) -> Self {
        var copy = self
        var ignored: [SyncEvent] = []
        copy.join(other, events: &ignored)
        return copy
    }
}
