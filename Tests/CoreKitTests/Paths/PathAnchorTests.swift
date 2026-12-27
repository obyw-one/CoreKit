import Foundation
import Testing
@testable import CoreKit

@Suite("PathAnchor — one application-support root for the VirtualPath system")
struct PathAnchorTests {

    /// A home that exists nowhere: the anchor resolves, it never touches disk.
    private var home: URL {
        FileManager.default.temporaryDirectory
            .appending(path: "path-anchor-tester", directoryHint: .isDirectory)
    }

    private var expectedFallback: URL {
        home.appending(path: ".local", directoryHint: .isDirectory)
            .appending(path: "share", directoryHint: .isDirectory)
    }

    @Test("an absolute XDG_DATA_HOME is honoured")
    func absoluteXDGWins() {
        let declared = FileManager.default.temporaryDirectory
            .appending(path: "declared-data", directoryHint: .isDirectory)
        let env = TypedEnvironment([PathAnchorEnv.xdgDataHome.rawValue: declared.path])
        #expect(PathAnchor.xdgDataHome(environment: env, home: home).path == declared.path)
    }

    @Test("an unset XDG_DATA_HOME falls back to the home-relative default")
    func unsetFallsBack() {
        let url = PathAnchor.xdgDataHome(environment: .empty, home: home)
        #expect(url.path == expectedFallback.path)
    }

    @Test("an EMPTY XDG_DATA_HOME is ignored, not resolved against")
    func emptyIsIgnored() {
        // WHY: an empty variable is SET, so a raw read resolves against "".
        let env = TypedEnvironment([PathAnchorEnv.xdgDataHome.rawValue: ""])
        #expect(PathAnchor.xdgDataHome(environment: env, home: home).path
                == expectedFallback.path)
    }

    @Test("a RELATIVE XDG_DATA_HOME is ignored, per the spec")
    func relativeIsIgnored() {
        let env = TypedEnvironment([PathAnchorEnv.xdgDataHome.rawValue: "data-here"])
        #expect(PathAnchor.xdgDataHome(environment: env, home: home).path
                == expectedFallback.path)
    }

    @Test("the anchor resolves and creates nothing")
    func resolveOnly() throws {
        let url = try PathAnchor.applicationSupport()
        #expect(!url.path.isEmpty)
        #if canImport(Darwin)
        #expect(url.path.contains("Application Support"))
        #endif
    }

    @Test("an absolute XDG value does not leak into the Apple answer")
    func appleIgnoresXDG() throws {
        let declared = FileManager.default.temporaryDirectory
            .appending(path: "should-be-ignored", directoryHint: .isDirectory)
        let env = TypedEnvironment([PathAnchorEnv.xdgDataHome.rawValue: declared.path])
        let url = try PathAnchor.applicationSupport(environment: env, home: home)
        #if canImport(Darwin)
        #expect(url.path != declared.path,
                "reaching for XDG on macOS is the bug this anchor exists to stop")
        #else
        #expect(url.path == declared.path)
        #endif
    }

    @Test("a VirtualPath materialises under the anchor")
    func composesWithVirtualPath() throws {
        let base = try PathAnchor.applicationSupport()
        let path = VirtualPath("shikki-app", "chat", "threads.sqlite")
        let url = path.fileURL(under: base)
        #expect(url.path.hasPrefix(base.path))
        #expect(url.path.hasSuffix(path.rendered()))
        #expect(!FileManager.default.fileExists(atPath: url.path), "resolve-only")
    }
}
