import Foundation

/// A set that only ever grows. The simplest join there is, and the base case the others are checked against.
public struct GrowOnlySet<Element: Hashable & Sendable & Codable>: SyncJoin, Codable {
    public static var mergeClass: SyncMergeClass { .growOnlySet }

    public private(set) var elements: Set<Element>

    public init(_ elements: Set<Element> = []) { self.elements = elements }

    public mutating func insert(_ element: Element) { elements.insert(element) }

    public mutating func join(_ other: Self, events: inout [SyncEvent]) {
        elements.formUnion(other.elements)
    }
}

/// One field's value with the stamp that wrote it and the stamp it was based on.
///
/// `basedOn` is what separates "two people edited different things" from "two people edited the same thing":
/// a write whose `basedOn` is the value already held is a continuation, not a conflict.
public struct FieldValue<Value: Sendable & Equatable & Codable>: Sendable, Equatable, Codable {
    public let value: Value
    public let stamp: SyncStamp
    public let basedOn: SyncStamp?
    /// The highest timestamp this writer had seen from each writer when it wrote.
    ///
    /// `basedOn` alone is one link, and one link cannot order two writes that descend from different ancestors:
    /// each looks unrelated to the other, so a conflict goes unreported. The vector answers it outright — two
    /// writes are concurrent exactly when neither one's writer and timestamp is covered by the other's view.
    public let seen: [UUID: UInt64]

    public init(value: Value, stamp: SyncStamp, basedOn: SyncStamp? = nil, seen: [UUID: UInt64] = [:]) {
        self.value = value
        self.stamp = stamp
        self.basedOn = basedOn
        self.seen = seen
    }

    /// Whether this write had already observed `other`.
    public func observed(_ other: SyncStamp) -> Bool {
        if basedOn == other { return true }
        guard let height = seen[other.writer] else { return false }
        return height >= other.timestamp
    }

    /// Neither side saw the other: a real conflict, whatever their timestamps say.
    public func isConcurrent(with other: Self) -> Bool {
        !observed(other.stamp) && !other.observed(stamp)
    }
}

/// A record of independently merged fields.
///
/// Moved from the fleet's only tested implementation of these semantics (`LWWRegister` in
/// `ShiKit/CRDT/CRDTDocument.swift`), with its rule intact — the later write wins, and an equal timestamp is
/// broken by the writer — and extended to the per-field shape W7 needs. Two changes beyond the move: the
/// tiebreak runs through `SyncStamp`'s total order, so content breaks a tie the writer cannot, and a losing
/// write is KEPT rather than dropped, because a merge that silently discards an edit is indistinguishable from
/// one that never saw it.
public struct FieldRegisterRecord<Value: Sendable & Equatable & Codable>: SyncJoin, Codable {
    public static var mergeClass: SyncMergeClass { .fieldRegister }

    public private(set) var fields: [String: FieldValue<Value>]
    /// Writes that lost a merge, kept so nothing is lost in silence.
    public private(set) var superseded: [String: [FieldValue<Value>]]

    public init(fields: [String: FieldValue<Value>] = [:], superseded: [String: [FieldValue<Value>]] = [:]) {
        self.fields = fields
        self.superseded = superseded
    }

    public func value(_ field: String) -> Value? { fields[field]?.value }

    public mutating func set(_ field: String, to value: Value, stamp: SyncStamp) {
        let previous = fields[field]
        if let previous { superseded[field, default: []].append(previous) }
        var seen = previous?.seen ?? [:]
        if let previous { seen[previous.stamp.writer] = Swift.max(seen[previous.stamp.writer] ?? 0, previous.stamp.timestamp) }
        seen[stamp.writer] = Swift.max(seen[stamp.writer] ?? 0, stamp.timestamp)
        fields[field] = FieldValue(value: value, stamp: stamp, basedOn: previous?.stamp, seen: seen)
    }

    public mutating func join(_ other: Self, events: inout [SyncEvent]) {
        for (field, incoming) in other.fields {
            guard let held = fields[field] else {
                fields[field] = incoming
                continue
            }
            if held == incoming { continue }

            if incoming.stamp.isDuplicateWriter(of: held.stamp) {
                events.append(.duplicateWriter(field: field, stamp: held.stamp, otherHash: incoming.stamp.contentHash))
            } else if held.isConcurrent(with: incoming) {
                let winner = max(held.stamp, incoming.stamp)
                let loser = min(held.stamp, incoming.stamp)
                events.append(.mergeConflict(field: field, winner: winner, loser: loser))
            }

            let keepIncoming = held.stamp < incoming.stamp
            let winner = keepIncoming ? incoming : held
            let loser = keepIncoming ? held : incoming
            var merged = winner.seen
            for (writer, height) in loser.seen { merged[writer] = Swift.max(merged[writer] ?? 0, height) }
            merged[loser.stamp.writer] = Swift.max(merged[loser.stamp.writer] ?? 0, loser.stamp.timestamp)
            merged[winner.stamp.writer] = Swift.max(merged[winner.stamp.writer] ?? 0, winner.stamp.timestamp)
            fields[field] = FieldValue(value: winner.value, stamp: winner.stamp, basedOn: winner.basedOn, seen: merged)
            superseded[field, default: []].append(loser)
        }
        for (field, losers) in other.superseded {
            var all = superseded[field, default: []] + losers
            var seen: Set<SyncStamp> = []
            all = all.filter { seen.insert($0.stamp).inserted }
            superseded[field] = all.sorted { $0.stamp < $1.stamp }
        }
        for field in superseded.keys {
            superseded[field] = superseded[field]?.filter { $0.stamp != fields[field]?.stamp }
                .sorted { $0.stamp < $1.stamp }
        }
    }
}

/// Observed-Remove Set: each add carries a unique tag, and a remove tombstones only the tags it observed.
///
/// Moved from `ORSetState`, semantics unchanged: a concurrent add therefore survives a remove that never saw it.
public struct ORSet<Element: Hashable & Sendable & Codable>: SyncJoin, Codable {
    public static var mergeClass: SyncMergeClass { .observedRemoveSet }

    public private(set) var tags: [Element: Set<SyncID>]
    public private(set) var tombstones: Set<SyncID>

    public init() {
        tags = [:]
        tombstones = []
    }

    public var elements: Set<Element> { Set(tags.filter { !$0.value.isEmpty }.keys) }

    @discardableResult
    public mutating func add(_ element: Element, tag: SyncID = SyncID()) -> SyncID {
        tags[element, default: []].insert(tag)
        return tag
    }

    /// Tombstones only the tags this replica can see, which is what lets a concurrent add win.
    public mutating func remove(_ element: Element) {
        guard let observed = tags[element] else { return }
        tombstones.formUnion(observed)
        tags[element] = nil
    }

    public mutating func join(_ other: Self, events: inout [SyncEvent]) {
        tombstones.formUnion(other.tombstones)
        for (element, incoming) in other.tags {
            tags[element, default: []].formUnion(incoming)
        }
        for element in tags.keys {
            tags[element]?.subtract(tombstones)
            if tags[element]?.isEmpty == true { tags[element] = nil }
        }
    }
}

/// A status that may only move forward through its declared order.
public struct MonotonicStatus<Stage: Comparable & Sendable & Codable & Hashable>: SyncJoin, Codable {
    public static var mergeClass: SyncMergeClass { .monotonicStatus }

    public private(set) var stage: Stage

    public init(_ stage: Stage) { self.stage = stage }

    /// A lower stage is ignored rather than refused: an old replica reporting a stale stage is not an error, it
    /// is simply behind.
    public mutating func advance(to next: Stage) { stage = Swift.max(stage, next) }

    public mutating func join(_ other: Self, events: inout [SyncEvent]) {
        stage = Swift.max(stage, other.stage)
    }
}
