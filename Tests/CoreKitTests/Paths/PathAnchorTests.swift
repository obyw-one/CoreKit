import Foundation
import Testing
@testable import CoreKit

/// A consumer's own root override key. The kit knows no key of its own, so the
/// test declares one the way an application does — if CoreKit ever grew a key
/// back, this fixture would be redundant and the suite would stop proving it.
private enum FixtureAppEnv: String, EnvironmentKey, CaseIterable {
    case root = "FIXTURE_APP_ROOT"
}

@Suite("PathAnchor — an application's own root for the VirtualPath system")
struct PathAnchorTests {

    /// The application this suite stands in for. Any name but the kit's own.
    private static let appName = "fixtureapp"
    private static let directoryName = PathAnchor.homeDirectoryName(appName: appName)

    /// A home that exists nowhere: the anchor resolves, it never touches disk.
    private var home: URL {
        FileManager.default.temporaryDirectory
            .appending(path: "path-anchor-tester", directoryHint: .isDirectory)
    }

    private var expectedDefault: URL {
        home.appending(path: Self.directoryName, directoryHint: .isDirectory)
    }

    @Test("an app name becomes its hidden home directory name")
    func appNameComposesDirectoryName() {
        #expect(Self.directoryName == PathVocabulary.currentComponent + Self.appName)
    }

    @Test("an unset override resolves to the app's directory under the home")
    func unsetResolvesToAppHome() {
        #expect(
            PathAnchor.appHome(
                directoryName: Self.directoryName, override: FixtureAppEnv.root,
                environment: .empty, home: home
            ).path == expectedDefault.path)
    }

    @Test("with no override key at all, the app's directory under the home")
    func noOverrideKeyResolvesToAppHome() {
        #expect(
            PathAnchor.appHome(directoryName: Self.directoryName, home: home).path
                == expectedDefault.path)
    }

    @Test("an absolute override is honoured")
    func absoluteRootWins() {
        let declared = FileManager.default.temporaryDirectory
            .appending(path: "declared-root", directoryHint: .isDirectory)
        let env = TypedEnvironment([FixtureAppEnv.root.rawValue: declared.path])
        #expect(
            PathAnchor.appHome(
                directoryName: Self.directoryName, override: FixtureAppEnv.root,
                environment: env, home: home
            ).path == declared.path)
    }

    @Test("an EMPTY override is ignored, not resolved against")
    func emptyIsIgnored() {
        let env = TypedEnvironment([FixtureAppEnv.root.rawValue: ""])
        #expect(
            PathAnchor.appHome(
                directoryName: Self.directoryName, override: FixtureAppEnv.root,
                environment: env, home: home
            ).path == expectedDefault.path)
    }

    @Test("a tilde override expands against the home")
    func tildeExpands() {
        let env = TypedEnvironment([FixtureAppEnv.root.rawValue: "~/elsewhere"])
        #expect(
            PathAnchor.appHome(
                directoryName: Self.directoryName, override: FixtureAppEnv.root,
                environment: env, home: home
            ).path == home.appending(path: "elsewhere", directoryHint: .isDirectory).path)
    }

    @Test("a bare tilde override is the home itself")
    func bareTildeIsHome() {
        let env = TypedEnvironment([FixtureAppEnv.root.rawValue: "~"])
        #expect(
            PathAnchor.appHome(
                directoryName: Self.directoryName, override: FixtureAppEnv.root,
                environment: env, home: home
            ).path == home.path)
    }

    @Test("the anchor creates nothing")
    func resolvesWithoutTouchingDisk() {
        let url = PathAnchor.appHome(directoryName: Self.directoryName, home: home)
        #expect(FileManager.default.fileExists(atPath: url.path) == false)
        #expect(FileManager.default.fileExists(atPath: home.path) == false)
    }

    @Test("a VirtualPath materialises under the app root, not beside it")
    func virtualPathMaterialisesUnderTheRoot() {
        let root = PathAnchor.appHome(directoryName: Self.directoryName, home: home)
        #expect(root.lastPathComponent == Self.directoryName)
        #expect(root.deletingLastPathComponent().path == home.path)
    }

    @Test("an environment key the app did not name has no effect on the root")
    func unrelatedKeyIsNotConsulted() {
        let elsewhere = FileManager.default.temporaryDirectory
            .appending(path: "xdg-elsewhere", directoryHint: .isDirectory)
        let env = TypedEnvironment([
            "XDG_DATA_HOME": elsewhere.path, "SHIKKI_ROOT": elsewhere.path,
        ])
        #expect(
            PathAnchor.appHome(
                directoryName: Self.directoryName, override: FixtureAppEnv.root,
                environment: env, home: home
            ).path == expectedDefault.path)
    }
}
