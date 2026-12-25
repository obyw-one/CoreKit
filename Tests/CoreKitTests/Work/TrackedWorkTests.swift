//
//  TrackedWorkTests.swift
//  CoreKitTests
//

import Foundation
import Testing

@testable import CoreKit

// MARK: - Fixtures

private let epoch = Date(timeIntervalSince1970: 1_700_000_000)

private func makeWork(
    id: String = "job-1",
    requirements: Set<WorkRequirement> = [],
    started: Date = epoch,
    deadline: Date? = nil,
    activity: WorkActivity = WorkActivity(),
    endStatus: Int32? = nil
) -> TrackedWork {
    TrackedWork(
        id: id, kind: "build", detail: "a target", owner: WorkOwner(lane: "disk-lane"),
        requirements: requirements, started: started, deadline: deadline, activity: activity,
        endStatus: endStatus)
}

private struct FixedLiveness: WorkLivenessProbe {
    let answer: Bool?
    func isGone(_ work: TrackedWork) -> Bool? { answer }
}

private func makeLedger() -> (FileWorkLedger, URL) {
    let directory = URL(fileURLWithPath: NSTemporaryDirectory())
        .appending(path: "corekit-work-\(UUID().uuidString)")
    return (FileWorkLedger(directory: directory), directory)
}

// MARK: - The vocabulary

@Suite("WorkProgress refuses to divide by a total it does not have")
struct WorkProgressSuite {
    @Test("a fraction needs a positive total")
    func fractionNeedsTotal() {
        #expect(WorkProgress(completed: 3, total: 12).fraction == 0.25)
        #expect(WorkProgress(completed: 3).fraction == nil)
        #expect(WorkProgress(completed: 3, total: 0).fraction == nil)
        #expect(WorkProgress(completed: 3, total: -1).fraction == nil)
    }

    @Test("overshooting the total clamps instead of exceeding one")
    func fractionClamps() {
        #expect(WorkProgress(completed: 20, total: 12).fraction == 1)
    }
}

// MARK: - The observation

@Suite("WorkActivity accumulates what it was told and nothing more")
struct WorkActivitySuite {
    @Test("bytes are counted as UTF-8, per stream")
    func countsBytesPerStream() {
        var activity = WorkActivity()
        activity.observeOutput("héllo", at: epoch)
        activity.observeError("x", at: epoch)
        #expect(activity.outputBytes == 6)
        #expect(activity.errorBytes == 1)
    }

    @Test("an empty chunk is not activity")
    func emptyChunkIsNotActivity() {
        var activity = WorkActivity()
        activity.observeOutput("", at: epoch)
        #expect(activity.lastActivityAt == nil)
        #expect(activity.outputBytes == 0)
    }

    @Test("the tail is bounded and keeps the newest lines")
    func tailIsBounded() {
        var activity = WorkActivity(lineLimit: 3)
        activity.observeOutput("a\nb\nc\nd\ne", at: epoch)
        #expect(activity.lastLines == ["c", "d", "e"])
    }

    @Test("the last recognised reading in a chunk wins")
    func lastReadingWins() {
        var activity = WorkActivity()
        activity.observeOutput("1 done\n2 done\n3 done", at: epoch) { line in
            Int(line.prefix(1)).map { WorkProgress(completed: $0, total: 3) }
        }
        #expect(activity.progress == WorkProgress(completed: 3, total: 3))
    }

    @Test("error output never carries progress")
    func errorCarriesNoProgress() {
        var activity = WorkActivity()
        activity.observeError("9 done", at: epoch)
        #expect(activity.progress == nil)
    }

    @Test("silence is measured from the start until the first byte")
    func silenceFallsBackToStart() {
        let activity = WorkActivity()
        #expect(activity.silence(at: epoch.addingTimeInterval(30), started: epoch) == .seconds(30))
    }

    @Test("silence is measured from the last activity once there is one")
    func silenceUsesLastActivity() {
        var activity = WorkActivity()
        activity.observeOutput("tick", at: epoch.addingTimeInterval(20))
        #expect(activity.silence(at: epoch.addingTimeInterval(30), started: epoch) == .seconds(10))
    }

    @Test("a clock that runs backwards yields no negative silence")
    func silenceNeverNegative() {
        var activity = WorkActivity()
        activity.observeOutput("tick", at: epoch.addingTimeInterval(50))
        #expect(activity.silence(at: epoch.addingTimeInterval(10), started: epoch) == .seconds(0))
    }
}

// MARK: - The verdict, which is the whole point

@Suite("WorkActivity reports stall facts, never a lifecycle verdict")
struct WorkStallFactsSuite {
    private let activity = WorkActivity()
    private let policy = StallPolicy(silence: .seconds(60))

    @Test("with no policy the question does not arise")
    func noPolicyMeansNotStalled() {
        let now = epoch.addingTimeInterval(10_000)
        #expect(activity.isStalled(at: now, started: epoch, policy: nil) == false)
    }

    @Test("silence past the window is a stall")
    func silencePastWindowIsStalled() {
        #expect(activity.isStalled(at: epoch.addingTimeInterval(61), started: epoch, policy: policy))
    }

    @Test("silence inside the window is not")
    func silenceInsideWindowIsNotStalled() {
        #expect(
            activity.isStalled(at: epoch.addingTimeInterval(59), started: epoch, policy: policy)
                == false)
    }

    @Test("silence exactly at the window has not yet exceeded it")
    func boundaryIsNotYetStalled() {
        #expect(
            activity.isStalled(at: epoch.addingTimeInterval(60), started: epoch, policy: policy)
                == false)
    }

    @Test("fresh output clears a stall")
    func outputClearsAStall() {
        var active = WorkActivity()
        active.observeOutput("still here", at: epoch.addingTimeInterval(100))
        #expect(
            active.isStalled(at: epoch.addingTimeInterval(120), started: epoch, policy: policy)
                == false)
    }
}

// MARK: - The record

@Suite("TrackedWork carries what a scheduler needs")
struct TrackedWorkSuite {
    @Test("work requiring a shell cannot run on a node without one")
    func shellWorkNeedsAShellNode() {
        let work = makeWork(requirements: [.shell])
        #expect(work.canRun(given: []) == false)
        #expect(work.canRun(given: [.shell]))
    }

    @Test("work requiring nothing runs anywhere")
    func unconstrainedWorkRunsAnywhere() {
        #expect(makeWork().canRun(given: []))
    }

    @Test("an unrecognised requirement is carried and still refused")
    func unknownRequirementIsRefusedNotDropped() {
        let exotic = WorkRequirement(rawValue: "gpu")
        let work = makeWork(requirements: [exotic])
        #expect(work.canRun(given: [.shell]) == false)
        #expect(work.requirements.contains(exotic))
    }

    @Test("work with no deadline is never overdue")
    func noDeadlineNeverOverdue() {
        #expect(makeWork().isOverdue(at: epoch.addingTimeInterval(1_000_000)) == false)
    }

    @Test("a deadline that has passed is overdue")
    func pastDeadlineIsOverdue() {
        let work = makeWork(deadline: epoch.addingTimeInterval(10))
        #expect(work.isOverdue(at: epoch.addingTimeInterval(11)))
        #expect(work.isOverdue(at: epoch.addingTimeInterval(9)) == false)
    }

    @Test("an unfinished run is not a failed one")
    func unfinishedIsNotFailed() {
        #expect(makeWork().endedSuccessfully == nil)
        #expect(makeWork().hasEnded == false)
    }

    @Test("a round trip through JSON preserves every field")
    func codableRoundTrip() throws {
        var activity = WorkActivity(lineLimit: 4)
        activity.observeOutput("line\n", at: epoch)
        let work = makeWork(requirements: [.shell], activity: activity)
        let codec = JSONCodec()
        let back = try codec.decode(TrackedWork.self, from: codec.encode(work))
        #expect(back == work)
    }
}

// MARK: - The ledger

@Suite("FileWorkLedger makes the record and the lock one thing")
struct FileWorkLedgerSuite {
    @Test("a claim is exclusive")
    func claimIsExclusive() throws {
        let (ledger, directory) = makeLedger()
        defer { try? FileManager.default.removeItem(at: directory) }
        try ledger.claim(makeWork())
        #expect(throws: WorkLedgerError.alreadyHeld(id: "job-1")) {
            try ledger.claim(makeWork())
        }
    }

    @Test("the holder is readable by anyone, with its activity")
    func holderIsReadable() throws {
        let (ledger, directory) = makeLedger()
        defer { try? FileManager.default.removeItem(at: directory) }
        var activity = WorkActivity()
        activity.observeOutput("Compiling 212/1880", at: epoch) { _ in
            WorkProgress(completed: 212, total: 1880, label: "modules")
        }
        try ledger.claim(makeWork(activity: activity))
        let read = try #require(try ledger.entry(id: "job-1"))
        #expect(read.owner.lane == "disk-lane")
        #expect(read.activity.progress?.completed == 212)
        #expect(read.activity.lastLines == ["Compiling 212/1880"])
    }

    @Test("update refuses an entry nobody claimed")
    func updateRefusesUnclaimed() {
        let (ledger, directory) = makeLedger()
        defer { try? FileManager.default.removeItem(at: directory) }
        #expect(throws: WorkLedgerError.noSuchEntry(id: "job-1")) {
            try ledger.update(makeWork())
        }
    }

    @Test("a released entry stays readable and carries its ending")
    func releasedEntryStaysReadable() throws {
        let (ledger, directory) = makeLedger()
        defer { try? FileManager.default.removeItem(at: directory) }
        try ledger.claim(makeWork())
        try ledger.release(id: "job-1", endStatus: 0, reason: .ended, ended: epoch)
        let read = try #require(try ledger.entry(id: "job-1"))
        #expect(read.endReason == .ended)
        #expect(read.endedSuccessfully == true)
        #expect(read.hasEnded)
    }

    @Test("discard frees the id for the next claimant")
    func discardFreesTheId() throws {
        let (ledger, directory) = makeLedger()
        defer { try? FileManager.default.removeItem(at: directory) }
        try ledger.claim(makeWork())
        try ledger.discard(id: "job-1")
        try ledger.claim(makeWork())
        #expect(try ledger.entries().count == 1)
    }

    @Test("entries come back oldest first")
    func entriesAreOrdered() throws {
        let (ledger, directory) = makeLedger()
        defer { try? FileManager.default.removeItem(at: directory) }
        try ledger.claim(makeWork(id: "second", started: epoch.addingTimeInterval(10)))
        try ledger.claim(makeWork(id: "first", started: epoch))
        #expect(try ledger.entries().map(\.id) == ["first", "second"])
    }

    @Test("an undecodable entry is named, not silently dropped from sight")
    func undecodableEntryIsNamed() throws {
        let (ledger, directory) = makeLedger()
        defer { try? FileManager.default.removeItem(at: directory) }
        try ledger.claim(makeWork())
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data("not json".utf8)
            .write(to: directory.appending(path: "broken").appendingPathExtension("json"))
        #expect(try ledger.entries().count == 1)
        #expect(try ledger.unreadableEntries() == ["broken.json"])
    }
}

@Suite("Reclaiming a lock needs proof the holder is gone")
struct WorkReclaimSuite {
    @Test("a holder known to be gone is reclaimed")
    func goneHolderIsReclaimed() throws {
        let (ledger, directory) = makeLedger()
        defer { try? FileManager.default.removeItem(at: directory) }
        try ledger.claim(makeWork(id: "slot", started: epoch))
        let newcomer = makeWork(id: "slot", started: epoch.addingTimeInterval(99))
        try ledger.claim(newcomer, reclaimingIfGone: FixedLiveness(answer: true))
        #expect(try ledger.entry(id: "slot")?.started == epoch.addingTimeInterval(99))
    }

    @Test("a live holder keeps its lock")
    func liveHolderKeepsLock() throws {
        let (ledger, directory) = makeLedger()
        defer { try? FileManager.default.removeItem(at: directory) }
        try ledger.claim(makeWork(id: "slot", started: epoch))
        #expect(throws: WorkLedgerError.alreadyHeld(id: "slot")) {
            try ledger.claim(
                makeWork(id: "slot"), reclaimingIfGone: FixedLiveness(answer: false))
        }
        #expect(try ledger.entry(id: "slot")?.started == epoch)
    }

    @Test("a holder the probe cannot judge keeps its lock")
    func unreadableProbeDoesNotReclaim() throws {
        let (ledger, directory) = makeLedger()
        defer { try? FileManager.default.removeItem(at: directory) }
        try ledger.claim(makeWork(id: "slot", started: epoch))
        #expect(throws: WorkLedgerError.alreadyHeld(id: "slot")) {
            try ledger.claim(makeWork(id: "slot"), reclaimingIfGone: FixedLiveness(answer: nil))
        }
        #expect(try ledger.entry(id: "slot")?.started == epoch)
    }
}
