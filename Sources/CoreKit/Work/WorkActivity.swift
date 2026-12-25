//
//  WorkActivity.swift
//  CoreKit
//

import Foundation

/// What has been seen of running work: how much it has reported, when it last
/// reported, the tail of what it said, and how far it claims to be.
///
/// ## Why a value type
///
/// Following work is accumulation, not identity. An actor would force every
/// reader through a suspension point to ask a question whose answer is three
/// integers and a date, and would make the state untestable without a live
/// worker. A struct can be snapshotted into a ledger entry, sent across an
/// isolation boundary, and asserted on in a test with no clock and no child.
///
/// ## Why "output" and "error" rather than "stdout" and "stderr"
///
/// The same contract serves a subprocess and an in-process task. A subprocess
/// has the two pipes; an `async` task on iOS has neither, and has to report
/// its lines some other way. Naming the streams after a POSIX detail would
/// have made the in-process implementation read as a workaround for a shape
/// that does not apply to it.
public struct WorkActivity: Codable, Sendable, Equatable {
    /// Bytes seen on the work's ordinary output.
    public private(set) var outputBytes: Int64
    /// Bytes seen on the work's error output.
    public private(set) var errorBytes: Int64
    /// When activity was last seen on EITHER stream. Nil until the first byte.
    public private(set) var lastActivityAt: Date?
    /// The tail of what the work said, newest last, bounded by ``lineLimit``.
    public private(set) var lastLines: [String]
    /// How far the work reports being, when a reading was supplied.
    public private(set) var progress: WorkProgress?
    /// How many lines of tail are kept. An entry is read by other processes,
    /// so the tail is bounded rather than complete.
    public let lineLimit: Int

    public init(lineLimit: Int = 20) {
        self.outputBytes = 0
        self.errorBytes = 0
        self.lastActivityAt = nil
        self.lastLines = []
        self.progress = nil
        self.lineLimit = max(0, lineLimit)
    }

    /// Record a chunk of the work's ordinary output.
    ///
    /// `reading` is applied to each complete line; the LAST line that yields a
    /// progress reading wins, so a chunk carrying several updates lands on the
    /// newest rather than the first.
    public mutating func observeOutput(
        _ chunk: String,
        at moment: Date,
        reading: (@Sendable (String) -> WorkProgress?)? = nil
    ) {
        guard !chunk.isEmpty else { return }
        outputBytes &+= Int64(chunk.utf8.count)
        absorb(chunk, at: moment, reading: reading)
    }

    /// Record a chunk of the work's error output. Error output never carries
    /// progress: a caller's reading is for the stream it chose to format.
    public mutating func observeError(_ chunk: String, at moment: Date) {
        guard !chunk.isEmpty else { return }
        errorBytes &+= Int64(chunk.utf8.count)
        absorb(chunk, at: moment, reading: nil)
    }

    /// Record a progress reading the work reported directly, with no line to
    /// parse. The in-process path has this and the subprocess path does not.
    public mutating func observeProgress(_ reading: WorkProgress, at moment: Date) {
        progress = reading
        lastActivityAt = moment
    }

    private mutating func absorb(
        _ chunk: String,
        at moment: Date,
        reading: (@Sendable (String) -> WorkProgress?)?
    ) {
        lastActivityAt = moment
        guard lineLimit > 0 else { return }
        for line in chunk.split(whereSeparator: \.isNewline).map(String.init) {
            if let reading, let found = reading(line) { progress = found }
            lastLines.append(line)
        }
        if lastLines.count > lineLimit {
            lastLines.removeFirst(lastLines.count - lineLimit)
        }
    }

    /// How long the work has been silent, measured from its last activity, or
    /// from `started` when it has reported nothing at all.
    ///
    /// Work that has reported nothing since it began is NOT exempt from the
    /// stall window: a build that hangs before its first line is the case most
    /// worth catching, and measuring from `started` is what catches it.
    public func silence(at now: Date, started: Date) -> Duration {
        .seconds(max(0, now.timeIntervalSince(lastActivityAt ?? started)))
    }

    /// Whether the work has been silent for longer than the caller tolerates.
    ///
    /// This is a FACT about output, and deliberately not a verdict about the
    /// work. Silence is evidence of silence: a linker, a cold compile and a
    /// walk over a 38 GB tree all go quiet while working hard. Whoever owns
    /// the lifecycle vocabulary decides what a stall MEANS; this package only
    /// reports that it happened and for how long.
    ///
    /// Nil `policy` means the caller is not watching for stalls, so the
    /// question does not arise and the answer is false.
    public func isStalled(at now: Date, started: Date, policy: StallPolicy?) -> Bool {
        guard let policy else { return false }
        return silence(at: now, started: started) > policy.silence
    }
}
