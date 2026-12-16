import Foundation
import Testing

@testable import CoreKit

@Suite("DoctorFinding: one finding vocabulary at the lowest layer")
struct DoctorFindingTests {
    @Test("the severities are info, warn and crit, in that order of seriousness")
    func severities() {
        #expect(DoctorSeverity.allCases == [.info, .warn, .crit])
        #expect(DoctorSeverity.allCases.map(\.rawValue) == ["info", "warn", "crit"])
    }

    @Test("a finding round-trips through JSON with the keys it has always had on the wire")
    func wire() throws {
        let finding = DoctorFinding(file: "Sources/A.swift", line: 12, message: "slow", severity: .warn)
        let encoded = try JSONCodec().encode(finding)
        let object = try #require(try JSONCodec().decode(JSONValue.self, from: encoded).objectValue)
        #expect(Set(object.keys) == ["file", "line", "message", "severity"])
        #expect(object["severity"]?.stringValue == "warn")
        #expect(try JSONCodec().decode(DoctorFinding.self, from: encoded) == finding)
    }

    @Test("a finding about no file leaves file and line out")
    func fileless() throws {
        let finding = DoctorFinding(message: "the check failed to run", severity: .crit)
        let object = try #require(try JSONCodec().decode(JSONValue.self, from: JSONCodec().encode(finding)).objectValue)
        #expect(Set(object.keys) == ["message", "severity"])
        #expect(finding.file == nil && finding.line == nil)
    }

    @Test("findings are hashable, so a report can be a set")
    func hashable() {
        let first = DoctorFinding(message: "a", severity: .info)
        #expect(Set([first, first, DoctorFinding(message: "b", severity: .info)]).count == 2)
    }
}
