//
//  WorkState.swift
//  CoreKit
//

import Foundation

// MARK: - What a watcher is allowed to conclude

/// What may honestly be said about work a watcher did not run itself.
///
/// ## Why `blocked` and `indeterminate` both exist
///
/// A watcher can be wrong in two directions, and the two mistakes cost
/// different things.
///
/// Saying "dead" about work that is merely quiet destroys work that was fine:
/// a linker, a long compile, or a directory walk over a 38 GB tree all go
/// silent while working hard. So silence gets its own answer — ``blocked`` —
/// which means ALIVE AND NOT PROGRESSING, and never "gone".
///
/// Saying "running" about work nobody could measure is the same class of error
/// pointing the other way: it manufactures evidence. A lock held by a worker
/// whose state could not be read is not running work, it is an unanswered
/// question, and ``indeterminate`` is the only honest answer. Defaulting an
/// unreadable probe to `running` is how a dead owner keeps a lock — measured
/// on this fleet on 2026-12-19 and again on 2026-12-24, when zombie CI
/// children held both build slots and blocked every lane for 19 minutes.
public enum WorkState: String, Codable, Sendable, Equatable, CaseIterable {
    /// Alive, and it has reported activity within the stall window.
    case running
    /// Alive, and it has reported nothing for longer than the stall window.
    /// Stalled work is still running work: this is a report, not a verdict.
    case blocked
    /// It ended, and said so successfully.
    case succeeded
    /// It ended badly, or it was stopped.
    case failed
    /// Nobody could measure it. Never read this as any of the other four.
    case indeterminate

    /// True when the work has stopped for good — nothing more will come of it.
    public var isFinished: Bool {
        switch self {
        case .succeeded, .failed: return true
        case .running, .blocked, .indeterminate: return false
        }
    }

    /// True when the worker is known to be alive. Deliberately false for
    /// ``indeterminate``: "not known to be dead" is not "known to be alive",
    /// and a reclaimer that conflates the two reaps live work.
    public var isAlive: Bool {
        switch self {
        case .running, .blocked: return true
        case .succeeded, .failed, .indeterminate: return false
        }
    }
}

// MARK: - How far it got

/// How far a run has got, as the work's own reporting describes it.
///
/// CoreKit cannot know what progress means for arbitrary work — "12 of 400
/// tests", "step 3/9", "Compiling 212/1880" are all somebody's private format
/// — so it never guesses. A caller that can read its own reporting supplies
/// the reading; one that cannot gets nil, which is honest.
public struct WorkProgress: Codable, Sendable, Equatable {
    /// Units finished. Monotonic by convention, never enforced: work that
    /// counts down is the caller's business.
    public let completed: Int
    /// Units expected, when the work says. Work that does not know its own
    /// total is ordinary, not broken.
    public let total: Int?
    /// What the units are, in the caller's words: "tests", "modules", "files".
    public let label: String?

    public init(completed: Int, total: Int? = nil, label: String? = nil) {
        self.completed = completed
        self.total = total
        self.label = label
    }

    /// Completion as a fraction, only when a usable total was reported.
    /// A zero or negative total yields nil rather than a division.
    public var fraction: Double? {
        guard let total, total > 0 else { return nil }
        return min(1, Double(completed) / Double(total))
    }
}

// MARK: - When silence becomes a report

/// The silence a caller tolerates before work is called ``WorkState/blocked``,
/// and what it wants done about it.
///
/// ## Why the window is a parameter and not a constant
///
/// There is no defensible default. The same 180 seconds that is patient for a
/// test suite is trigger-happy for a cold compile, and a window that is right
/// on an idle machine is wrong on one carrying load 69 with 3.9 GB of swap in
/// use — the measured state of this fleet on 2026-12-24, where everything
/// legitimately went quiet for minutes at a time. A caller knows its own
/// workload; this package does not, and a constant baked in here would read
/// like a measurement while being a guess.
///
/// ## Why the default action is `report`
///
/// Silence is evidence of silence and nothing more. Acting on it
/// automatically turns a heuristic into a kill, and this fleet has produced
/// both error directions in a single night: work that WAS progressing looked
/// idle, and two processes that were DEAD looked alive. A library that stops
/// things on a silence heuristic kills the linker; one that reports lets a
/// human be wrong more cheaply.
public struct StallPolicy: Sendable, Equatable {
    /// What a caller wants done once the silence window is exceeded.
    public enum Action: String, Sendable, Equatable, Codable {
        /// Record the stall and let the caller decide. The default, deliberately.
        case report
        /// Stop the work. Only for a caller that can prove silence means stuck.
        case stop
    }

    /// How long the work may report nothing before it is called stalled.
    public let silence: Duration
    /// What to do once it has.
    public let action: Action

    public init(silence: Duration, action: Action = .report) {
        self.silence = silence
        self.action = action
    }
}
