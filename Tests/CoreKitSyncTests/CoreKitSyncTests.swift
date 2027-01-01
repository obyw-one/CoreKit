import CoreKitTestSupport
import Foundation
import Testing
@testable import CoreKit

/// W7 of spec f8a3c2d9: the outbox and the entity types, joined by `Sync/` without linking any clock.
@Suite("CoreKit Sync")
struct CoreKitSyncTests {

    static let deviceA = UUID(uuidString: "AAAAAAAA-0000-0000-0000-000000000001")!
    static let deviceB = UUID(uuidString: "BBBBBBBB-0000-0000-0000-000000000002")!
    static let phone = UUID(uuidString: "CCCCCCCC-0000-0000-0000-000000000003")!
    static let tv = UUID(uuidString: "DDDDDDDD-0000-0000-0000-000000000004")!

    static func stamp(_ time: UInt64, _ writer: UUID, _ hash: UInt64 = 1) -> SyncStamp {
        SyncStamp(timestamp: time, writer: writer, contentHash: hash)
    }

    // MARK: - T-34

    @Test("T-34 the outbox survives a kill: what was enqueued is there on the next run")
    func survivesKill() async throws {
        let store = MemoryOutboxStore()
        let first = IntentOutbox(store: store)
        let entry = try await first.enqueue(Data("intent".utf8))

        let afterRestart = IntentOutbox(store: store)
        let restored = try await afterRestart.restore()
        #expect(restored.count == 1)
        #expect(restored.first?.id == entry.id, "the correlation id is what the home node dedupes on")
        #expect(restored.first?.payload == Data("intent".utf8))
    }

    // MARK: - T-35

    @Test("T-35 a crash between the draining write and the send re-sends the SAME corr_id")
    func crashMidSendKeepsTheID() async throws {
        let store = MemoryOutboxStore()
        let before = IntentOutbox(store: store)
        let entry = try await before.enqueue(Data("pay".utf8))
        let claimed = try await before.claimNext()
        #expect(claimed?.state == .draining, "the state is written before the send, not after")

        // WHY: the process dies here — nothing acknowledged the send.
        let after = IntentOutbox(store: store)
        let restored = try await after.restore()
        #expect(restored.first?.state == .pending, "a lease nobody holds goes back to the queue")
        let again = try await after.claimNext()
        #expect(again?.id == entry.id, "the retry carries the original id, so the home node can refuse it twice")
        #expect(again?.attempts == 2)
    }

    // MARK: - T-36

    @Test("T-36 an entry whose lease ran out is handed to the next sender")
    func perEntryTimeout() async throws {
        let outbox = IntentOutbox(store: MemoryOutboxStore(), leaseDuration: 30)
        let start = Date()
        let entry = try await outbox.enqueue(Data("p".utf8), now: start)
        _ = try await outbox.claimNext(now: start)
        #expect(try await outbox.claimNext(now: start.addingTimeInterval(5)) == nil,
                "a live lease is not handed out twice")
        let reclaimed = try await outbox.claimNext(now: start.addingTimeInterval(31))
        #expect(reclaimed?.id == entry.id, "once the lease expires the entry is sendable again")
    }

    // MARK: - T-37

    @Test("T-37 completing twice is not an error: a re-drain must be able to say 'already sent'")
    func idempotentRedrain() async throws {
        let outbox = IntentOutbox(store: MemoryOutboxStore())
        let entry = try await outbox.enqueue(Data("p".utf8))
        _ = try await outbox.claimNext()
        try await outbox.complete(entry.id)
        try await outbox.complete(entry.id)
        #expect(await outbox.pending.isEmpty)
        // WHY: one id, bound once — two SyncID() calls mint two UUIDs and could never match.
        let absent = SyncID()
        await #expect(throws: OutboxError.unknownEntry(absent)) { try await outbox.complete(absent) }
    }

    // MARK: - T-38

    @Test("T-38 the queue refuses the 501st entry with queueFull, naming its capacity")
    func queueFullAt500() async throws {
        let outbox = IntentOutbox(store: MemoryOutboxStore(), capacity: IntentOutbox.defaultCapacity)
        for index in 0..<IntentOutbox.defaultCapacity {
            _ = try await outbox.enqueue(Data("\(index)".utf8))
        }
        #expect(await outbox.pending.count == 500)
        await #expect(throws: OutboxError.queueFull(capacity: 500)) {
            try await outbox.enqueue(Data("overflow".utf8))
        }
    }

    // MARK: - T-39

    @Test("T-39 a union-by-id merge is order-independent and idempotent")
    func unionMergeLaws() {
        var left = GrowOnlySet<String>(["a", "b"])
        var right = GrowOnlySet<String>(["b", "c"])
        let leftThenRight = left.joined(with: right)
        let rightThenLeft = right.joined(with: left)
        #expect(leftThenRight == rightThenLeft, "commutative")
        #expect(leftThenRight.joined(with: right) == leftThenRight, "idempotent")

        var events: [SyncEvent] = []
        left.join(right, events: &events)
        right.join(left, events: &events)
        #expect(left == right)
        #expect(left.elements == ["a", "b", "c"])
    }

    // MARK: - T-40 / T-40a

    @Test("T-40 and T-40a Sync/ and Reconcile/ compile anywhere: no SwiftData, no Apple-only framework")
    func sourceRatchet() throws {
        let root = TestPackagePaths.packageRoot()
        // WHY: a precondition TRAPS the process and takes the whole run with it; a test must fail, not abort.
        try #require(FileManager.default.fileExists(atPath: root.appending(path: "Package.swift").path),
                     "the package root must resolve from #filePath")
        let sources = root.appending(path: "Sources").appending(path: "CoreKit")
        let forbidden = ["import SwiftData", "import AppKit", "import UIKit", "import CoreData", "import Combine"]
        var checked = 0
        for area in ["Sync", "Reconcile"] {
            let files = (FileManager.default.enumerator(at: sources.appending(path: area), includingPropertiesForKeys: nil)?
                .compactMap { $0 as? URL } ?? []).filter { $0.pathExtension == "swift" }
            #expect(!files.isEmpty, "\(area) has sources to check")
            for file in files {
                checked += 1
                let text = try String(contentsOf: file, encoding: .utf8)
                for symbol in forbidden {
                    #expect(!text.split(separator: "\n").contains { $0.hasPrefix(symbol) },
                            "\(area)/\(file.lastPathComponent) names \(symbol)")
                }
            }
        }
        #expect(checked >= 5)
    }

    @Test("T-40b Sync/ links no clock: the order key arrives as plain values")
    func noClockDependency() throws {
        let root = TestPackagePaths.packageRoot()
        let sync = root.appending(path: "Sources").appending(path: "CoreKit").appending(path: "Sync")
        let files = (FileManager.default.enumerator(at: sync, includingPropertiesForKeys: nil)?
            .compactMap { $0 as? URL } ?? []).filter { $0.pathExtension == "swift" }
        for file in files {
            let text = try String(contentsOf: file, encoding: .utf8)
            for symbol in ["import ShiClock", "import ShiTimeSync", "import ShikkiCore", "import ShellKit"] {
                #expect(!text.contains(symbol),
                        "\(file.lastPathComponent) links \(symbol): CoreKit's graph must not grow, or the cycle returns")
            }
        }
        let manifest = try String(contentsOf: root.appending(path: "Package.swift"), encoding: .utf8)
        #expect(!manifest.contains("shi-time-sync"), "the manifest must not gain the clock either")
    }

    // MARK: - T-51

    @Test("T-51 four replicas, 200 seeded orders, one state")
    func fourReplicasAnyOrder() {
        var replicas: [FieldRegisterRecord<String>] = []
        let writers = [Self.deviceA, Self.deviceB, Self.phone, Self.tv]
        for (index, writer) in writers.enumerated() {
            var record = FieldRegisterRecord<String>()
            record.set("title", to: "from-\(index)", stamp: Self.stamp(UInt64(100 + index), writer, UInt64(index)))
            record.set("body-\(index)", to: "only-\(index)", stamp: Self.stamp(UInt64(200 + index), writer, UInt64(index)))
            replicas.append(record)
        }

        var generator = SystemRandomNumberGenerator()
        _ = generator
        var reference: FieldRegisterRecord<String>?
        for seed in 0..<200 {
            var order = Array(replicas.indices)
            var state = UInt64(seed &* 2_654_435_761 &+ 1)
            for index in stride(from: order.count - 1, to: 0, by: -1) {
                state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
                order.swapAt(index, Int(state >> 33) % (index + 1))
            }
            var folded = FieldRegisterRecord<String>()
            var events: [SyncEvent] = []
            for index in order { folded.join(replicas[index], events: &events) }
            if let reference {
                #expect(folded.fields == reference.fields, "order \(seed) ended somewhere else")
            } else {
                reference = folded
            }
        }
        #expect(reference?.value("title") == "from-3", "the highest stamp wins, in every order")
        for index in 0..<4 {
            #expect(reference?.value("body-\(index)") == "only-\(index)", "no replica's own field was dropped")
        }
    }

    // MARK: - T-52

    @Test("T-52 nothing is lost: different fields all survive, one field keeps the winner and says so")
    func noEditSilentlyLost() {
        var mine = FieldRegisterRecord<String>()
        mine.set("title", to: "mine", stamp: Self.stamp(10, Self.deviceA, 1))
        var theirs = FieldRegisterRecord<String>()
        theirs.set("body", to: "theirs", stamp: Self.stamp(11, Self.deviceB, 2))

        var events: [SyncEvent] = []
        mine.join(theirs, events: &events)
        #expect(mine.value("title") == "mine")
        #expect(mine.value("body") == "theirs", "edits to different fields all survive")

        var left = FieldRegisterRecord<String>()
        left.set("title", to: "left", stamp: Self.stamp(20, Self.deviceA, 1))
        var right = FieldRegisterRecord<String>()
        right.set("title", to: "right", stamp: Self.stamp(21, Self.deviceB, 2))
        var conflicts: [SyncEvent] = []
        left.join(right, events: &conflicts)
        #expect(left.value("title") == "right", "the later stamp wins")
        #expect(left.superseded["title"]?.contains { $0.value == "left" } == true, "and the loser is KEPT")
        #expect(conflicts.contains { if case .mergeConflict(let field, _, _) = $0 { return field == "title" } else { return false } },
                "a conflict is reported, not applied in silence")
    }

    @Test("T-52a the case basedOn alone cannot see, which is why the vector is there")
    func basedOnAloneIsNotEnough() {
        // WHY: two writers edit from DIFFERENT ancestors, so each one's `basedOn` names a stamp the other never held and a single-link check reports nothing.
        let ancestorOfMine = Self.stamp(1, Self.phone, 9)
        let ancestorOfTheirs = Self.stamp(2, Self.tv, 8)
        let mine = FieldValue(value: "mine", stamp: Self.stamp(30, Self.deviceA, 1), basedOn: ancestorOfMine)
        let theirs = FieldValue(value: "theirs", stamp: Self.stamp(31, Self.deviceB, 2), basedOn: ancestorOfTheirs)
        #expect(mine.basedOn != theirs.stamp && theirs.basedOn != mine.stamp,
                "the one-link check sees nothing to report here")
        #expect(mine.isConcurrent(with: theirs), "the vector reports it: neither writer had observed the other")

        // WHY: the vector must NOT cry conflict when one side genuinely descends from the other.
        let earlier = FieldValue(value: "first", stamp: Self.stamp(40, Self.deviceA, 1))
        let later = FieldValue(
            value: "second", stamp: Self.stamp(41, Self.deviceB, 2),
            basedOn: earlier.stamp, seen: [Self.deviceA: 40])
        #expect(!later.isConcurrent(with: earlier), "a continuation is not a conflict")
    }

    // MARK: - T-53

    @Test("T-53 a concurrent add beats a remove that never saw it")
    func addBeatsConcurrentRemove() {
        var origin = ORSet<String>()
        origin.add("message")

        var remover = origin
        remover.remove("message")

        var adder = origin
        adder.add("message", tag: SyncID())

        var events: [SyncEvent] = []
        var merged = remover
        merged.join(adder, events: &events)
        #expect(merged.elements.contains("message"), "the add the remover never observed survives")

        var other = adder
        other.join(remover, events: &events)
        #expect(other.elements == merged.elements, "and both sides agree, whichever way round")
    }

    // MARK: - T-54

    @Test("T-54 a status never moves back")
    func statusIsMonotonic() {
        var status = MonotonicStatus(3)
        status.advance(to: 5)
        status.advance(to: 1)
        #expect(status.stage == 5, "a stale replica cannot drag the status backwards")
        #expect(status.joined(with: MonotonicStatus(2)).stage == 5)
        #expect(status.joined(with: MonotonicStatus(9)).stage == 9)
    }

    // MARK: - T-55

    @Test("T-55 folding N replicas in any permutation, and re-folding a merged one, gives one state")
    func foldIsAssociativeAndIdempotent() {
        var sets: [ORSet<String>] = []
        for index in 0..<4 {
            var set = ORSet<String>()
            set.add("shared")
            set.add("own-\(index)")
            sets.append(set)
        }
        var forward = ORSet<String>()
        var events: [SyncEvent] = []
        for set in sets { forward.join(set, events: &events) }

        var backward = ORSet<String>()
        for set in sets.reversed() { backward.join(set, events: &events) }
        #expect(forward.elements == backward.elements, "any permutation")

        var refolded = forward
        refolded.join(forward, events: &events)
        #expect(refolded.elements == forward.elements, "re-folding a merged replica changes nothing")
        #expect(forward.elements.count == 5)
    }

    // MARK: - T-56

    @Test("T-56 every entity declares its merge class, and the protocol gives no default")
    func everyEntityDeclaresItsClass() {
        #expect(GrowOnlySet<String>.mergeClass == .growOnlySet)
        #expect(FieldRegisterRecord<String>.mergeClass == .fieldRegister)
        #expect(ORSet<String>.mergeClass == .observedRemoveSet)
        #expect(MonotonicStatus<Int>.mergeClass == .monotonicStatus)
        #expect(Set(SyncMergeClass.allCases).count == 4,
                "a new class means a new entity, and a type that declares none does not compile")
    }

    // MARK: - T-56a

    @Test("T-56a a cloned store: one identity, one instant, two payloads — both kept, one order, and it is reported")
    func duplicateWriterIsDetected() {
        let shared = Self.deviceA
        var left = FieldRegisterRecord<String>()
        left.set("title", to: "left", stamp: Self.stamp(50, shared, 11))
        var right = FieldRegisterRecord<String>()
        right.set("title", to: "right", stamp: Self.stamp(50, shared, 22))

        var events: [SyncEvent] = []
        var leftFirst = left
        leftFirst.join(right, events: &events)
        #expect(events.contains { if case .duplicateWriter = $0 { return true } else { return false } },
                "one writer cannot legitimately write twice at one instant: the store was cloned")

        var rightFirst = right
        var otherEvents: [SyncEvent] = []
        rightFirst.join(left, events: &otherEvents)
        #expect(leftFirst.value("title") == rightFirst.value("title"), "the content hash decides, identically both ways")
        #expect(leftFirst.value("title") == "right", "the higher hash wins the tie")
        #expect(leftFirst.superseded["title"]?.count == 1, "and the other payload is kept, not dropped")
        #expect(rightFirst.superseded["title"]?.count == 1)
    }
}
