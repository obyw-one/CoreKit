import Foundation
import Testing
@testable import CoreKit

@Suite("PathAnchor — one shikki home root for the VirtualPath system")
struct PathAnchorTests {

    /// A home that exists nowhere: the anchor resolves, it never touches disk.
    private var home: URL {
        FileManager.default.temporaryDirectory
            .appending(path: "path-anchor-tester", directoryHint: .isDirectory)
    }

    private var expectedDefault: URL {
        home.appending(path: PathAnchor.shikkiHomeDirName, directoryHint: .isDirectory)
    }

    @Test("an unset SHIKKI_ROOT resolves to .shikki under the home")
    func unsetResolvesToShikkiHome() {
        #expect(PathAnchor.shikkiHome(environment: .empty, home: home).path
                == expectedDefault.path)
    }

    @Test("an absolute SHIKKI_ROOT is honoured")
    func absoluteRootWins() {
        let declared = FileManager.default.temporaryDirectory
            .appending(path: "declared-root", directoryHint: .isDirectory)
        let env = TypedEnvironment([PathAnchorEnv.shikkiRoot.rawValue: declared.path])
        #expect(PathAnchor.shikkiHome(environment: env, home: home).path == declared.path)
    }

    @Test("an EMPTY SHIKKI_ROOT is ignored, not resolved against")
    func emptyIsIgnored() {
        // WHY: an empty variable is SET, so a raw read resolves against "".
        let env = TypedEnvironment([PathAnchorEnv.shikkiRoot.rawValue: ""])
        #expect(PathAnchor.shikkiHome(environment: env, home: home).path
                == expectedDefault.path)
    }

    @Test("a tilde SHIKKI_ROOT expands against the home")
    func tildeExpands() {
        let env = TypedEnvironment([PathAnchorEnv.shikkiRoot.rawValue: "~/elsewhere"])
        #expect(PathAnchor.shikkiHome(environment: env, home: home).path
                == home.appending(path: "elsewhere", directoryHint: .isDirectory).path)
    }

    @Test("a bare tilde SHIKKI_ROOT is the home itself")
    func bareTildeIsHome() {
        let env = TypedEnvironment([PathAnchorEnv.shikkiRoot.rawValue: "~"])
        #expect(PathAnchor.shikkiHome(environment: env, home: home).path == home.path)
    }

    @Test("the anchor creates nothing")
    func resolvesWithoutTouchingDisk() {
        let url = PathAnchor.shikkiHome(environment: .empty, home: home)
        #expect(FileManager.default.fileExists(atPath: url.path) == false)
        #expect(FileManager.default.fileExists(atPath: home.path) == false)
    }

    @Test("a VirtualPath materialises under the shikki root, not beside it")
    func virtualPathMaterialisesUnderTheRoot() {
        let root = PathAnchor.shikkiHome(environment: .empty, home: home)
        #expect(root.lastPathComponent == PathVocabulary.currentComponent + "shikki")
        #expect(root.deletingLastPathComponent().path == home.path)
    }

    @Test("XDG_DATA_HOME has no effect on the root")
    func xdgIsNotConsulted() {
        // WHY: the removed defect answered from XDG on Linux.
        let elsewhere = FileManager.default.temporaryDirectory
            .appending(path: "xdg-elsewhere", directoryHint: .isDirectory)
        let env = TypedEnvironment(["XDG_DATA_HOME": elsewhere.path])
        #expect(PathAnchor.shikkiHome(environment: env, home: home).path
                == expectedDefault.path)
    }
}
