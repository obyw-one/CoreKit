import Foundation
import Testing

@testable import CoreKit

// MARK: - CrossProcessFolderTests

/// A folder shared by several processes: a removal judged on one read must not remove what another process wrote after
/// it, and the lock that makes the check and the removal one step must really exclude a second holder.
@Suite("LocalFolderCacheBacking: a folder shared across processes")
struct CrossProcessFolderTests {

    private static let timeToLive: TimeInterval = 60

    private static func temporaryFolder() -> URL {
        FileManager.default.temporaryDirectory.appending(path: "xproc-\(UUID().uuidString)", directoryHint: .isDirectory)
    }

    private static func backdate(_ url: URL) throws {
        try FileManager.default.setAttributes(
            [.modificationDate: Date(timeIntervalSinceNow: -2 * timeToLive)], ofItemAtPath: url.path)
    }

    @Test("a removal keeps an entry whose modification date is no longer the one that was judged")
    func conditionalRemoval() throws {
        let directory = Self.temporaryFolder()
        defer { try? FileManager.default.removeItem(at: directory) }
        let backing = LocalFolderCacheBacking(directory: directory, sharing: .crossProcess)

        try backing.write(Data("first".utf8), as: "entry")
        let judged = try #require(try backing.read("entry")?.modified)
        try FileManager.default.setAttributes(
            [.modificationDate: judged.addingTimeInterval(5)], ofItemAtPath: directory.appending(path: "entry").path)

        #expect(try backing.remove("entry", ifModifiedAt: judged) == false)
        #expect(try backing.contains("entry"))
        let current = try #require(try backing.read("entry")?.modified)
        #expect(try backing.remove("entry", ifModifiedAt: current))
        #expect(try backing.contains("entry") == false)
    }

    @Test("a removal with no judged date removes, as a plain removal does")
    func unconditionalRemoval() throws {
        let directory = Self.temporaryFolder()
        defer { try? FileManager.default.removeItem(at: directory) }
        let backing = LocalFolderCacheBacking(directory: directory, sharing: .crossProcess)
        try backing.write(Data("x".utf8), as: "entry")
        #expect(try backing.remove("entry", ifModifiedAt: nil))
        #expect(try backing.remove("entry", ifModifiedAt: nil) == false)
    }

    @Test("an expired entry another store re-wrote after it was read stays, and the read returns the fresh value")
    func rewrittenAfterJudging() async throws {
        let directory = Self.temporaryFolder()
        defer { try? FileManager.default.removeItem(at: directory) }
        let folder = LocalFolderCacheBacking(directory: directory, sharing: .crossProcess)
        let writer = AsyncCacheRepository<String>(
            "shared", invalidateTime: .inTime(ttl: Self.timeToLive), envelope: .rawString, naming: .bareId(ext: "txt"),
            backing: folder)
        try await writer.save("id", data: "fresh")
        try Self.backdate(directory.appending(path: "id.txt"))

        let sweeper = AsyncCacheRepository<String>(
            "shared", invalidateTime: .inTime(ttl: Self.timeToLive), envelope: .rawString, naming: .bareId(ext: "txt"),
            backing: RewriteBeforeDelete(inner: folder) { try await writer.save("id", data: "fresh") })

        #expect(try await sweeper.get("id") == "fresh")
        #expect(try await writer.get("id") == "fresh")
    }

    @Test("a backing that ignores the judged date loses the entry in the same interleaving")
    func unconditionalLoses() async throws {
        let directory = Self.temporaryFolder()
        defer { try? FileManager.default.removeItem(at: directory) }
        let folder = LocalFolderCacheBacking(directory: directory, sharing: .crossProcess)
        let writer = AsyncCacheRepository<String>(
            "shared", invalidateTime: .inTime(ttl: Self.timeToLive), envelope: .rawString, naming: .bareId(ext: "txt"),
            backing: folder)
        try await writer.save("id", data: "fresh")
        try Self.backdate(directory.appending(path: "id.txt"))

        let sweeper = AsyncCacheRepository<String>(
            "shared", invalidateTime: .inTime(ttl: Self.timeToLive), envelope: .rawString, naming: .bareId(ext: "txt"),
            backing: RewriteBeforeDelete(inner: folder, ignoringJudgedDate: true) { try await writer.save("id", data: "fresh") })

        await #expect(throws: CacheRepositoryError.self) { try await sweeper.get("id") }
        await #expect(throws: CacheRepositoryError.self) { try await writer.get("id") }
    }

    @Test("the folder lock excludes a second holder until the first lets go")
    func lockExcludes() async throws {
        let directory = Self.temporaryFolder()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let held = Gate()

        let first = Task.detached {
            try FolderLock(directory: directory).withExclusive {
                held.open()
                Thread.sleep(forTimeInterval: 0.4)
                return ContinuousClock.now
            }
        }
        held.wait()
        let second = Task.detached {
            try FolderLock(directory: directory).withExclusive { ContinuousClock.now }
        }

        let firstLeft = try await first.value
        let secondEntered = try await second.value
        #expect(secondEntered >= firstLeft, "the second holder got in only after the first was done")
    }

    @Test("the default removal compares the date the backing reports, and keeps an entry that has another")
    func defaultComparesDates() async throws {
        let backing = InMemoryCacheBacking()
        try await backing.put(Data("x".utf8), as: "entry")
        let judged = try #require(try await backing.fetch("entry")?.modified)

        #expect(try await backing.delete("entry", ifModifiedAt: judged.addingTimeInterval(-5)) == false)
        #expect(try await backing.has("entry"))
        #expect(try await backing.delete("entry", ifModifiedAt: judged))
        #expect(try await backing.has("entry") == false)
        #expect(try await backing.delete("entry", ifModifiedAt: judged) == false, "an entry that is gone is not removed twice")
    }

    @Test("a backing that reports no modification date cannot tell versions apart, so it removes")
    func undatedBackingRemoves() async throws {
        let backing = Undated(inner: InMemoryCacheBacking())
        try await backing.put(Data("x".utf8), as: "entry")
        #expect(try await backing.delete("entry", ifModifiedAt: Date(timeIntervalSince1970: 1)))
        #expect(try await backing.has("entry") == false)
    }
}

// MARK: - Test doubles

/// A backing that lets another store re-write the entry between a reader's judgement and its removal.
private struct RewriteBeforeDelete: CacheBacking {
    let inner: any CacheBacking
    var ignoringJudgedDate = false
    let rewrite: @Sendable () async throws -> Void

    func fetch(_ entry: String) async throws -> CacheBlob? { try await inner.fetch(entry) }
    func put(_ data: Data, as entry: String) async throws { try await inner.put(data, as: entry) }
    func has(_ entry: String) async throws -> Bool { try await inner.has(entry) }
    func entries() async throws -> [String] { try await inner.entries() }
    func delete(_ entry: String) async throws -> Bool { try await inner.delete(entry) }

    func delete(_ entry: String, ifModifiedAt judged: Date?) async throws -> Bool {
        try await rewrite()
        return ignoringJudgedDate
            ? try await inner.delete(entry)
            : try await inner.delete(entry, ifModifiedAt: judged)
    }
}

private final class Gate: Sendable {
    private let semaphore = DispatchSemaphore(value: 0)

    func open() { semaphore.signal() }
    func wait() { semaphore.wait() }
}

/// A backing that keeps its entries but never says when they were written.
private struct Undated: CacheBacking {
    let inner: any CacheBacking

    func fetch(_ entry: String) async throws -> CacheBlob? {
        try await inner.fetch(entry).map { CacheBlob(data: $0.data, modified: nil) }
    }
    func put(_ data: Data, as entry: String) async throws { try await inner.put(data, as: entry) }
    func delete(_ entry: String) async throws -> Bool { try await inner.delete(entry) }
    func has(_ entry: String) async throws -> Bool { try await inner.has(entry) }
    func entries() async throws -> [String] { try await inner.entries() }
}
