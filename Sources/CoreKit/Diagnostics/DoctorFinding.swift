import Foundation

// MARK: - DoctorSeverity

/// How serious a finding is.
public enum DoctorSeverity: String, Codable, Sendable, CaseIterable {
    /// Informational: no action required, surfaced for awareness.
    case info
    /// A potential problem that should be investigated.
    case warn
    /// Must be fixed before merge or deploy.
    case crit
}

// MARK: - DoctorFinding

/// One thing a health check found: where it is, what it says and how serious it is.
public struct DoctorFinding: Codable, Sendable, Hashable {
    /// The source file the finding is about, relative to the workspace root, when it is about one.
    public let file: String?
    /// The 1-indexed line inside ``file``, when it is about one.
    public let line: Int?
    /// What was found, in words a person reads.
    public let message: String
    /// How serious it is.
    public let severity: DoctorSeverity

    public init(file: String? = nil, line: Int? = nil, message: String, severity: DoctorSeverity) {
        self.file = file
        self.line = line
        self.message = message
        self.severity = severity
    }
}
