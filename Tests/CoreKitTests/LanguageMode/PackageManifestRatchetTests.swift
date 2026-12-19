import CoreKit
import CoreKitTestSupport
import Foundation
import Testing

// MARK: - PackageManifestRatchetTests

/// Pins the manifest: tools version 6.2, approachable concurrency on every target, and no deployment
/// floor moved. A tools-version bump is a compiler requirement; a platform floor is an OS
/// reachability decision, so a diff that moves one has to change the literals here.
@Suite("The manifest: tools-version 6.2 and approachable concurrency, with every deployment floor unmoved")
struct PackageManifestRatchetTests {

    /// The real `Package.swift` of the package this test file belongs to, found by the marker walk
    /// rather than by counting `#filePath` parents (``TestPackagePaths``).
    private static func manifest() throws -> String {
        let url = TestPackagePaths.packageRoot()
            .appending(path: "Package.swift", directoryHint: .notDirectory)
        return try String(contentsOf: url, encoding: .utf8)
    }

    /// Every target declared in the manifest, by name, read from the manifest text so a target added
    /// without the settings is caught.
    private static func declaredTargets(in manifest: String) -> [String] {
        let pattern = #"(?m)^\s*\.(?:target|testTarget)\(\s*$\s*name:\s*"(\w+)""#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        return regex.matches(in: manifest, range: NSRange(manifest.startIndex..., in: manifest)).compactMap {
            Range($0.range(at: 1), in: manifest).map { String(manifest[$0]) }
        }
    }

    // MARK: Tools version

    @Test("the tools version is 6.2, on the first line where SwiftPM reads it")
    func toolsVersionIs62() throws {
        let first = try Self.manifest().split(separator: "\n", omittingEmptySubsequences: false)[0]
        #expect(
            first.trimmingCharacters(in: .whitespaces) == "// swift-tools-version: 6.2",
            "the first line is \(first) — SwiftPM reads the tools version from this line and nowhere else")
    }

    @Test("Swift 6 language mode is declared rather than inferred from the tools version")
    func languageModeIsDeclared() throws {
        #expect(try Self.manifest().contains(".swiftLanguageMode(.v6)"))
    }

    // MARK: Upcoming features

    @Test("both approachable-concurrency features are enabled")
    func approachableConcurrencyIsOn() throws {
        let manifest = try Self.manifest()
        #expect(manifest.contains(#".enableUpcomingFeature("NonisolatedNonsendingByDefault")"#))
        #expect(manifest.contains(#".enableUpcomingFeature("InferIsolatedConformances")"#))
    }

    @Test("EVERY declared target carries the settings — a new target cannot opt out by omission")
    func everyTargetCarriesTheSettings() throws {
        let manifest = try Self.manifest()
        let targets = Self.declaredTargets(in: manifest)
        // WHY: 8 since W7 added CoreKitSyncTests; the guarantee is the attachment count below, not this number.
        #expect(targets.count == 8, "the manifest declares \(targets.count) targets: \(targets)")
        #expect(
            manifest.components(separatedBy: "swiftSettings: approachableConcurrency").count - 1 == targets.count,
            "\(targets.count) targets but a different number of settings attachments: \(targets)")
    }

    // MARK: Deployment floors

    @Test(
        "no deployment floor moved with the tools version",
        arguments: [".iOS(.v17)", ".macOS(.v14)", ".tvOS(.v18)", ".visionOS(.v1)"])
    func deploymentFloorsAreUnmoved(floor: String) throws {
        #expect(
            try Self.manifest().contains(floor),
            "\(floor) is gone from platforms: a tools version is a COMPILER requirement and must not move an OS floor")
    }

    @Test("exactly four platforms are declared — one added silently changes what a consumer builds against")
    func platformCountIsUnchanged() throws {
        let manifest = try Self.manifest()
        guard let start = manifest.range(of: "platforms: ["), let end = manifest.range(of: "],\n    products:") else {
            Issue.record("the platforms block is not where the manifest says it is")
            return
        }
        let block = manifest[start.upperBound..<end.lowerBound]
        let declared = [".iOS(", ".macOS(", ".tvOS(", ".visionOS(", ".watchOS(", ".driverKit(", ".custom("]
            .filter { block.contains($0) }
        #expect(declared.count == 4, "platforms declared: \(declared)")
    }
}
