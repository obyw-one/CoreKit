//
//  PackageManifestRatchetTests.swift
//
//  Spec 4179a346 W1 (T-62-01 locally, T-62-04): the manifest says 6.2, every
//  target opts into approachable concurrency, and NO DEPLOYMENT FLOOR MOVED.
//
//  T-62-04 is the half that is easy to get wrong in the direction nobody
//  notices. A tools-version bump is a COMPILER requirement; a platform floor is
//  an OS reachability decision, and raising one to make a build pass silently
//  drops devices. The manifest's own `tvOS(.v18)` comment is the record of what
//  deciding one costs — BrainyTube could not fix that floor from the app side,
//  because SwiftPM builds a dependency at the DEPENDENCY's floor. So this suite
//  pins the four floors as literals: a diff that moves one has to come here and
//  say so.
//

import CoreKit
import CoreKitTestSupport
import Foundation
import Testing

// MARK: - PackageManifestRatchetTests

@Suite("T-62-04 — the manifest: tools-version 6.2 and approachable concurrency, with every deployment floor unmoved")
struct PackageManifestRatchetTests {

    /// The real `Package.swift` of the package this test file belongs to, found
    /// by the marker walk rather than by counting `#filePath` parents — a moved
    /// test must not break the locator silently (``TestPackagePaths``).
    private static func manifest() throws -> String {
        let url = TestPackagePaths.packageRoot()
            .appending(path: "Package.swift", directoryHint: .notDirectory)
        return try String(contentsOf: url, encoding: .utf8)
    }

    /// Every target declared in the manifest, by name. Read from the manifest
    /// text so a target ADDED without the settings is caught; a hand-written
    /// list here would go stale and stay green.
    private static func declaredTargets(in manifest: String) -> [String] {
        let pattern = #"(?m)^\s*\.(?:target|testTarget)\(\s*$\s*name:\s*"(\w+)""#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        return regex.matches(in: manifest, range: NSRange(manifest.startIndex..., in: manifest)).compactMap {
            Range($0.range(at: 1), in: manifest).map { String(manifest[$0]) }
        }
    }

    // MARK: BR-62-01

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

    // MARK: BR-62-02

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
        #expect(targets.count == 7, "the manifest declares \(targets.count) targets: \(targets)")
        #expect(
            manifest.components(separatedBy: "swiftSettings: approachableConcurrency").count - 1 == targets.count,
            "\(targets.count) targets but a different number of settings attachments: \(targets)")
    }

    // MARK: BR-62-01's second half / T-62-04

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
