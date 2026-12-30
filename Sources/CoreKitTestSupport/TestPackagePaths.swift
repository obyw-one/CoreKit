import CoreKit
import Foundation

// MARK: - TestPackagePaths

/// The ONE way a test locates the package it belongs to: it walks up to the
/// manifest rather than counting parent components from the source-file
/// literal, a count a moved test file breaks silently.
public enum TestPackagePaths {
    /// The nearest ancestor of `testFile` that carries `Package.swift`.
    public static func packageRoot(fromTestFile testFile: StaticString = #filePath) -> URL {
        packageRoot(fromFilePath: "\(testFile)")
    }

    /// Dynamic-path variant — takes a runtime `String`. Exists so a test can
    /// synthesize a nested fake tree in a temp dir and prove the marker walk
    /// resolves the SAME package root from files at different depths
    /// (spec one-path-resolution-ssot T-01).
    public static func packageRoot(fromFilePath path: String) -> URL {
        var dir = URL(fileURLWithPath: path).deletingLastPathComponent()
        while dir.path != PathVocabulary.wireSeparator {
            if FileManager.default.fileExists(atPath: dir.appending(path: "Package.swift", directoryHint: .notDirectory).path) {
                return dir
            }
            dir = dir.deletingLastPathComponent()
        }
        preconditionFailure("TestPackagePaths.packageRoot: no Package.swift above \(path)")
    }

    /// `<packageRoot>/Sources` for the package that owns `testFile`.
    public static func sourcesRoot(fromTestFile testFile: StaticString = #filePath) -> URL {
        packageRoot(fromTestFile: testFile).appending(path: "Sources", directoryHint: .isDirectory)
    }

    /// `<packageRoot>/Sources/<module>` — the tree a per-module ratchet scans.
    public static func sourcesRoot(ofModule module: String, fromTestFile testFile: StaticString = #filePath) -> URL {
        sourcesRoot(fromTestFile: testFile).appending(path: module, directoryHint: .isDirectory)
    }
}
