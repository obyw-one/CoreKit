import CoreKit
import CoreKitTestSupport
import Foundation
import Testing

// MARK: - Paths

/// Builds the suite's fixture URLs by composition.
private enum Paths {

    /// An absolute directory URL made of `components`.
    static func absolute(_ components: String...) -> URL {
        under(URL(fileURLWithPath: PathSeparator.posix.rawValue, isDirectory: true), components)
    }

    /// `components` appended below `base`, each one a directory.
    static func under(_ base: URL, _ components: [String]) -> URL {
        components
            .reduce(base) { $0.appending(path: $1, directoryHint: .isDirectory) }
            .standardizedFileURL
    }
}

// MARK: - XDGBaseTests

@Suite("XDGBase — the base directories, resolved from an injected environment (BR-PV-01/02)")
struct XDGBaseTests {

    /// Composed, never spelled: a literal path in a test is still a hardcoded
    /// path, and this suite is about path construction.
    private static let home = Paths.absolute("home", "tester")

    @Test("an absolute value in the environment wins", arguments: XDGBaseDirectory.allCases)
    func test_environmentValueWins(_ directory: XDGBaseDirectory) {
        let chosen = Paths.absolute("mnt", "elsewhere", directory.rawValue)
        let resolved = XDGBase.resolve(
            directory,
            environment: [directory.environmentKey: chosen.path],
            home: Self.home)
        #expect(resolved == chosen)
    }

    @Test("an absent variable falls back to the specification's default", arguments: [
        (XDGBaseDirectory.data, [".local", "share"]),
        (XDGBaseDirectory.config, [".config"]),
        (XDGBaseDirectory.cache, [".cache"]),
        (XDGBaseDirectory.state, [".local", "state"]),
    ])
    func test_absentVariableFallsBack(_ directory: XDGBaseDirectory, _ expected: [String]) {
        let resolved = XDGBase.resolve(directory, environment: [:], home: Self.home)
        #expect(resolved == Paths.under(Self.home, expected))
    }

    @Test("a RELATIVE value is ignored, as the specification requires")
    func test_relativeValueIsIgnored() {
        let relative = ["relative", "share"].joined(separator: PathSeparator.posix.rawValue)
        let resolved = XDGBase.resolve(
            .data,
            environment: [XDGBaseDirectory.data.environmentKey: relative],
            home: Self.home)
        #expect(resolved == Paths.under(Self.home, [".local", "share"]))
    }

    @Test("an empty value is ignored, which is not the same as absent but resolves the same")
    func test_emptyValueIsIgnored() {
        let resolved = XDGBase.resolve(
            .config,
            environment: [XDGBaseDirectory.config.environmentKey: ""],
            home: Self.home)
        #expect(resolved == Paths.under(Self.home, [".config"]))
    }

    @Test("each directory reads its own variable and no other")
    func test_variablesDoNotCrossTalk() {
        let only = Paths.absolute("only", "data")
        let environment = [XDGBaseDirectory.data.environmentKey: only.path]
        #expect(XDGBase.resolve(.data, environment: environment, home: Self.home) == only)
        for other in XDGBaseDirectory.allCases where other != .data {
            #expect(XDGBase.resolve(other, environment: environment, home: Self.home) != only)
        }
    }
}

// MARK: - TenantLeafTests

@Suite("TenantLeaf — one program's own corner, which cannot reach another's (BR-PV-02)")
struct TenantLeafTests {

    private static let base = Paths.absolute("home", "tester", ".local", "share")

    private static func leaf(_ name: String) throws -> TenantLeaf {
        TenantLeaf(try PathSegment(name))
    }

    @Test("a tenant's root is its leaf below the base")
    func test_rootIsLeafBelowBase() throws {
        let root = TenantRoot(base: Self.base, leaf: try Self.leaf("tenant-a"))
        #expect(root.url == Paths.under(Self.base, ["tenant-a"]))
    }

    @Test("two DIFFERENT leaves never compose into each other's tree")
    func test_distinctLeavesDoNotContainEachOther() throws {
        let first = TenantRoot(base: Self.base, leaf: try Self.leaf("alpha"))
        let second = TenantRoot(base: Self.base, leaf: try Self.leaf("beta"))
        #expect(!PathContainment.isContained(first.url, in: second.url))
        #expect(!PathContainment.isContained(second.url, in: first.url))
    }

    @Test("a leaf whose name PREFIXES another's is still not inside it")
    func test_prefixLeafIsNotContained() throws {
        let short = TenantRoot(base: Self.base, leaf: try Self.leaf("app"))
        let long = TenantRoot(base: Self.base, leaf: try Self.leaf("app-two"))
        #expect(!PathContainment.isContained(long.url, in: short.url))
    }

    @Test("the same leaf twice is the same root")
    func test_sameLeafIsSameRoot() throws {
        let first = TenantRoot(base: Self.base, leaf: try Self.leaf("same"))
        let second = TenantRoot(base: Self.base, leaf: try Self.leaf("same"))
        #expect(first == second)
    }

    @Test("a leaf cannot be a path: a separator is refused at the segment")
    func test_leafCannotBeAPath() {
        let raw = "one" + PathSeparator.posix.rawValue + "two"
        #expect(throws: VirtualPathError.self) {
            _ = try PathSegment(raw)
        }
    }

    @Test("a tenant root builds a PathLayer, which is the only thing it is for")
    func test_rootBuildsALayer() throws {
        let root = TenantRoot(base: Self.base, leaf: try Self.leaf("tenant-a"))
        let layer = try PathLayer(root: root.url)
        #expect(layer.root == Paths.under(Self.base, ["tenant-a"]))
    }
}

// MARK: - PathDatumNeutralityTests

@Suite("The datum names no program (BR-PV-02)")
struct PathDatumNeutralityTests {

    @Test("no source of the datum mentions a specific program")
    func test_datumIsProgramNeutral() throws {
        let pathsDirectory = TestPackagePaths.packageRoot(fromTestFile: #filePath)
            .appending(path: "Sources")
            .appending(path: "CoreKit")
            .appending(path: "Paths")
        let datum = ["XDGBase.swift", "TenantLeaf.swift"]
        for name in datum {
            let url = pathsDirectory.appending(path: name)
            let text = try String(contentsOf: url, encoding: .utf8).lowercased()
            #expect(!text.contains("shikki"), "\(name) names shikki")
            #expect(!text.contains("katagami"), "\(name) names katagami")
        }
    }
}
