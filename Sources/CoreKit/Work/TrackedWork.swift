//
//  TrackedWork.swift
//  CoreKit
//

import Foundation

// MARK: - Who asked

/// Who asked for work: the lane, session, flow and spec behind it.
public struct WorkOwner: Codable, Sendable, Equatable {
    public var lane: String?
    public var session: String?
    public var flowCorrelation: String?
    public var spec: String?
    public var wave: String?

    public init(
        lane: String? = nil, session: String? = nil, flowCorrelation: String? = nil,
        spec: String? = nil, wave: String? = nil
    ) {
        self.lane = lane
        self.session = session
        self.flowCorrelation = flowCorrelation
        self.spec = spec
        self.wave = wave
    }

    /// The owner of work nobody named.
    public static let unknown = WorkOwner()
}

// MARK: - What it needs to run at all

/// Something the work cannot run without, declared so a scheduler can route
/// it to a node that has it.
///
/// ## Why a string wrapper and not an enum
///
/// A public enum cannot gain a case without breaking every exhaustive switch
/// in every consumer. This vocabulary will grow — the fleet already routes on
/// node role, and the needs a job can declare are open-ended — so it uses the
/// `Notification.Name` shape instead: new requirements are additive, and a
/// consumer that does not recognise one can still carry it, store it and
/// refuse it.
///
/// ## Why this lives in the contract and not in the scheduler
///
/// The declaration travels WITH the work, across a boundary where the
/// scheduler's own types are not available. An iOS node must be able to
/// decode a job, see that it requires something the node does not have, and
/// decline it — without linking the package that knows how to run it.
public struct WorkRequirement: RawRepresentable, Codable, Sendable, Hashable {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }

    /// The work spawns an external program — `git`, a compiler, a plugin
    /// binary. A node with no shell can never run it, so it is never routed
    /// one. This is the requirement that keeps subprocess work off iOS
    /// without an in-process re-implementation that would have no honest
    /// behaviour to offer.
    public static let shell = WorkRequirement(rawValue: "shell")
}

// MARK: - How it ended

/// Why tracked work stopped.
///
/// ## Read this with `endStatus`, never alone
///
/// This type answers WHY work stopped. It does NOT answer what the work is
/// now, and two of its cases invite exactly that misreading: ``cancelled`` and
/// ``failed`` share their spelling with terminal states in the fleet's
/// lifecycle vocabulary. A consumer that maps this type straight onto a state
/// will be right by accident for those two and wrong for the other two.
///
/// The rule a consumer must follow is to map the PAIR:
///
///     (endReason, endStatus) -> lifecycle state
///
/// because neither half determines the answer on its own:
///
/// - ``ended`` means the work ran to its own end, which is a SUCCESS or a
///   FAILURE depending entirely on `endStatus`. The reason alone cannot say.
/// - ``timedOut`` has no counterpart in the lifecycle vocabulary at all. A
///   deadline firing is not expressible as a status code either, which is the
///   case that justifies this type existing.
///
/// Mapping the pair is work for whichever layer owns the lifecycle vocabulary
/// and can see both. This package deliberately cannot: it reports facts, and
/// a kit here does not know the words a downstream product uses for state.
///
/// If a future reviewer judges ``cancelled`` and ``failed`` to be lifecycle in
/// disguise, the fix is to RENAME them — `stoppedByCaller`, `erroredOut` —
/// rather than to delete the type, because ``timedOut`` would have nowhere
/// else to live.
public enum WorkEndReason: String, Codable, Sendable, Equatable {
    /// It ran to its own end; the entry carries its status.
    case ended
    /// The deadline fired and it was stopped.
    case timedOut
    /// The caller was cancelled and it was stopped.
    case cancelled
    /// It failed some other way.
    case failed
}

// MARK: - The record

/// One unit of work the fleet started: what, for whom, since when, until when
/// it may run, what it has reported, and what may be said about it.
///
/// The same record describes a subprocess on a build machine and an `async`
/// task in an iOS app. What differs between them — a pid, a process group, a
/// lock file — is the implementation's business and is not in this type.
public struct TrackedWork: Codable, Sendable, Equatable, Identifiable {
    /// Stable identity, chosen by whoever started the work.
    public let id: String
    /// What the work is, in the caller's vocabulary: a verb, a scope, a job name.
    public let kind: String
    /// A human-readable description of the specific job.
    public let detail: String?
    /// Who asked.
    public let owner: WorkOwner
    /// What it cannot run without.
    public let requirements: Set<WorkRequirement>
    /// When it began.
    public let started: Date
    /// When it must be stopped, when the caller set a bound.
    public let deadline: Date?
    /// What has been seen of it.
    public var activity: WorkActivity
    /// When it ended.
    public var ended: Date?
    /// Its status once it ended; zero means success.
    public var endStatus: Int32?
    /// Why it ended.
    public var endReason: WorkEndReason?

    public init(
        id: String,
        kind: String,
        detail: String? = nil,
        owner: WorkOwner = .unknown,
        requirements: Set<WorkRequirement> = [],
        started: Date,
        deadline: Date? = nil,
        activity: WorkActivity = WorkActivity(),
        ended: Date? = nil,
        endStatus: Int32? = nil,
        endReason: WorkEndReason? = nil
    ) {
        self.id = id
        self.kind = kind
        self.detail = detail
        self.owner = owner
        self.requirements = requirements
        self.started = started
        self.deadline = deadline
        self.activity = activity
        self.ended = ended
        self.endStatus = endStatus
        self.endReason = endReason
    }

    /// True when a node that offers `available` can run this work.
    public func canRun(given available: Set<WorkRequirement>) -> Bool {
        requirements.isSubset(of: available)
    }

    /// True once an ending has been recorded for this work.
    public var hasEnded: Bool { ended != nil }

    /// True when the work ended and said so successfully. Nil while it runs:
    /// an unfinished run is not a failed one.
    public var endedSuccessfully: Bool? {
        guard let endStatus else { return nil }
        return endStatus == 0
    }

    /// Whether the work has been silent longer than the caller tolerates.
    /// A fact about output, not a verdict about the work.
    public func isStalled(at now: Date, policy: StallPolicy?) -> Bool {
        activity.isStalled(at: now, started: started, policy: policy)
    }

    /// True when the deadline has passed. A run with no deadline never has.
    public func isOverdue(at now: Date) -> Bool {
        guard let deadline else { return false }
        return now > deadline
    }
}
