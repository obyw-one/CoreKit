//
//  WorkLedger.swift
//  CoreKit
//

import Foundation

// MARK: - Liveness, asked of whoever can answer

/// Whether the worker behind an entry can still run.
///
/// The question is platform-specific — a pid probe for a subprocess, a task
/// registry in-process — so the contract only names it. The answer is
/// optional on purpose: "I could not tell" is a real outcome and must never
/// be flattened into "alive" or "dead".
public protocol WorkLivenessProbe: Sendable {
    /// True when the worker can no longer run, false when it can, nil when
    /// the question could not be answered.
    func isGone(_ work: TrackedWork) -> Bool?
}

/// A probe that never knows, for callers that only read records.
public struct UnknownWorkLiveness: WorkLivenessProbe {
    public init() {}
    public func isGone(_ work: TrackedWork) -> Bool? { nil }
}

// MARK: - Errors

public enum WorkLedgerError: Error, Equatable {
    /// The id is already claimed, by work that is still readable.
    case alreadyHeld(id: String)
    /// The entry asked for is not there.
    case noSuchEntry(id: String)
}

// MARK: - The ledger

/// A record of tracked work that other processes can read while it runs.
///
/// ## Why claiming and recording are the same act
///
/// A pid file that says only "pid 4786 holds this" forces every reader into
/// the same two-step: read the number, then go and find out what it is doing.
/// In this fleet that second step was never taken, which is how a slot held
/// by a dead process read as a running build for nineteen minutes. Making the
/// claim BE the record removes the step: one read answers who holds it, since
/// when, what it last said, and how far it got.
public protocol WorkLedger: Sendable {
    /// Record the work and take its id exclusively.
    /// - Throws: ``WorkLedgerError/alreadyHeld(id:)`` when the id is taken.
    func claim(_ work: TrackedWork) throws
    /// Overwrite an entry the caller already holds, to publish fresh activity.
    func update(_ work: TrackedWork) throws
    /// Mark the entry ended. The record stays readable.
    func release(id: String, endStatus: Int32?, reason: WorkEndReason, ended: Date) throws
    /// Remove an entry's record entirely, freeing its id.
    func discard(id: String) throws
    /// One entry, or nil when there is none.
    func entry(id: String) throws -> TrackedWork?
    /// Every readable entry, oldest first.
    func entries() throws -> [TrackedWork]
    /// The names of entries that exist but cannot be decoded.
    func unreadableEntries() throws -> [String]
}

extension WorkLedger {
    /// Take `work`'s id, reclaiming it first when the current holder is gone.
    ///
    /// A holder that `probe` reports as GONE is reclaimed. A holder it reports
    /// as alive, or cannot judge, is left alone and the claim fails — an
    /// unreadable probe must never be grounds for taking somebody's lock.
    public func claim(_ work: TrackedWork, reclaimingIfGone probe: some WorkLivenessProbe) throws {
        do {
            try claim(work)
        } catch WorkLedgerError.alreadyHeld(let id) {
            guard let holder = try entry(id: id), probe.isGone(holder) == true else { throw
                WorkLedgerError.alreadyHeld(id: id)
            }
            try discard(id: id)
            try claim(work)
        }
    }
}

// MARK: - A ledger of files

/// A ``WorkLedger`` keeping one JSON file per entry in a directory.
///
/// The file is the lock: it is created with `withoutOverwriting`, which fails
/// rather than truncates when the name is taken, and that failure is the
/// contention signal. This works unchanged in an iOS app container, where
/// there is no `flock` worth having and no pid to write down.
public struct FileWorkLedger: WorkLedger {
    private let directory: URL
    private let codec = JSONCodec()
    private static let fileExtension = "json"

    public init(directory: URL) {
        self.directory = directory
    }

    public func claim(_ work: TrackedWork) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        do {
            try codec.encode(work).write(to: file(for: work.id), options: .withoutOverwriting)
        } catch let error as NSError where error.code == NSFileWriteFileExistsError {
            throw WorkLedgerError.alreadyHeld(id: work.id)
        }
    }

    public func update(_ work: TrackedWork) throws {
        guard FileManager.default.fileExists(atPath: file(for: work.id).path) else {
            throw WorkLedgerError.noSuchEntry(id: work.id)
        }
        try codec.encode(work).write(to: file(for: work.id), options: .atomic)
    }

    public func release(id: String, endStatus: Int32?, reason: WorkEndReason, ended: Date) throws {
        guard var work = try entry(id: id) else { throw WorkLedgerError.noSuchEntry(id: id) }
        work.ended = ended
        work.endStatus = endStatus
        work.endReason = reason
        try codec.encode(work).write(to: file(for: id), options: .atomic)
    }

    public func discard(id: String) throws {
        let target = file(for: id)
        guard FileManager.default.fileExists(atPath: target.path) else { return }
        try FileManager.default.removeItem(at: target)
    }

    public func entry(id: String) throws -> TrackedWork? {
        let target = file(for: id)
        guard let data = try? Data(contentsOf: target) else { return nil }
        return try? codec.decode(TrackedWork.self, from: data)
    }

    public func entries() throws -> [TrackedWork] {
        try entryFiles()
            .compactMap { try? codec.decode(TrackedWork.self, from: Data(contentsOf: $0)) }
            .sorted { $0.started < $1.started }
    }

    public func unreadableEntries() throws -> [String] {
        try entryFiles()
            .filter { (try? codec.decode(TrackedWork.self, from: Data(contentsOf: $0))) == nil }
            .map(\.lastPathComponent)
    }

    private func entryFiles() throws -> [URL] {
        guard FileManager.default.fileExists(atPath: directory.path) else { return [] }
        return try FileManager.default
            .contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == Self.fileExtension }
    }

    private func file(for id: String) -> URL {
        directory.appending(path: id).appendingPathExtension(Self.fileExtension)
    }
}
