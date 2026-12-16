//
//  LocalFolderCacheBacking.swift
//  CoreKit
//
//  The default backing: one directory of files. Local, offline, and exactly the
//  bytes `CacheRepository` has always written there.
//

import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

// MARK: - LocalFolderCacheBacking

/// Entries as files in one directory.
///
/// The directory is created (with intermediate directories) when the backing
/// is made, as `CacheRepository` always did, and a failure to create it is
/// logged with its cause — the first write then reports the real error. An
/// entry name that would resolve OUTSIDE the directory (a `..` climb, a link
/// that leaves it) is refused (BR-RP-04); every name the fleet really uses is a
/// single file name or a nested path under it, and is unaffected.
///
/// The write is committed per ``FileIOProfile`` — `.atomic` by default, which
/// is exactly the previous behaviour.
public struct LocalFolderCacheBacking: SynchronousCacheBacking {

    public let directory: URL
    public let ioProfile: FileIOProfile
    public let sharing: Sharing

    public var fileIOProfile: FileIOProfile? { ioProfile }

    /// Who else may be using the folder at the same time.
    public enum Sharing: Sendable, Equatable {
        /// This process alone. No lock is taken.
        case process
        /// Several processes. A write and a removal each take one lock on the folder, so a removal can re-check what
        /// it is about to delete and a write never lands between that check and the removal.
        case crossProcess
    }

    public init(directory: URL, ioProfile: FileIOProfile = .atomic, sharing: Sharing = .process) {
        self.directory = directory
        self.ioProfile = ioProfile
        self.sharing = sharing
        // Best-effort mkdir -p. If this fails, a later write surfaces the underlying error.
        if !FileManager.default.fileExists(atPath: directory.path) {
            do {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            } catch {
                AppLog.cache.warning("CacheRepository: could not create directory \(directory.path): \(error)")
            }
        }
    }

    // MARK: - SynchronousCacheBacking

    public func read(_ entry: String) throws -> CacheBlob? {
        let url = try location(of: entry)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let data = try Data(contentsOf: url)
        return CacheBlob(data: data, modified: modificationDate(of: url))
    }

    public func write(_ data: Data, as entry: String) throws {
        let url = try location(of: entry)
        try exclusively {
            switch ioProfile {
            case .plain:
                try data.write(to: url)
            case .atomic:
                try data.write(to: url, options: .atomic)
            case .durable:
                try durableWrite(data, to: url, entry: entry)
            }
        }
    }

    public func remove(_ entry: String) throws -> Bool {
        let url = try location(of: entry)
        return try exclusively {
            guard FileManager.default.fileExists(atPath: url.path) else { return false }
            try FileManager.default.removeItem(at: url)
            return true
        }
    }

    /// Removes the entry only if its modification date, read now under the lock of a ``Sharing/crossProcess`` folder,
    /// is still `judged`. An entry another process re-wrote in the meantime has a new date and stays.
    public func remove(_ entry: String, ifModifiedAt judged: Date?) throws -> Bool {
        let url = try location(of: entry)
        return try exclusively {
            guard FileManager.default.fileExists(atPath: url.path) else { return false }
            if let judged, modificationDate(of: url) != judged { return false }
            try FileManager.default.removeItem(at: url)
            return true
        }
    }

    public func contains(_ entry: String) throws -> Bool {
        FileManager.default.fileExists(atPath: try location(of: entry).path)
    }

    public func names() throws -> [String] {
        guard FileManager.default.fileExists(atPath: directory.path) else { return [] }
        return try FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]
        ).map(\.lastPathComponent)
    }

    private func exclusively<Result>(_ body: () throws -> Result) throws -> Result {
        switch sharing {
        case .process: try body()
        case .crossProcess: try FolderLock(directory: directory).withExclusive(body)
        }
    }

    // MARK: - Location

    /// The file for `entry`, addressed through the path layer: an entry is ONE
    /// ``PathSegment``, so a name that climbs, carries a separator or is not a
    /// legal name cannot be addressed at all — containment is structural, not a
    /// second guard bolted on after the string is built.
    private func location(of entry: String) throws -> URL {
        try Self.url(of: entry, in: directory, asEntry: entry)
    }

    private static func url(of name: String, in directory: URL, asEntry entry: String) throws -> URL {
        do {
            return VirtualPath(try PathSegment(name)).fileURL(under: directory)
        } catch {
            throw map(error, entry: entry)
        }
    }

    /// A traversal or a separator is an attempt to leave the directory; any other
    /// illegal name is simply not addressable.
    private static func map(_ error: VirtualPathError, entry: String) -> CacheBackingError {
        switch error {
        case .traversalSegment, .separatorInSegment:
            .entryEscapesLocation(entry: entry)
        default:
            .invalidEntryName(entry: entry, reason: error.description)
        }
    }

    private func modificationDate(of url: URL) -> Date? {
        do {
            return try FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as? Date
        } catch {
            // Unknown age reads as fresh (see `CacheBlob.modified`); say why.
            AppLog.cache.debug("CacheRepository: could not read the modification date of \(url.lastPathComponent): \(error)")
            return nil
        }
    }

    // MARK: - Durable write

    /// Cross-process durable write: flock + temp-file + sync + rename.
    ///
    /// A sibling lock file (`.<filename>.lock`) is the exclusive-lock target so
    /// the lock stays valid across the rename of the data file; it is released
    /// when the fd closes. Sync is `F_FULLFSYNC` on Darwin, where plain `fsync`
    /// does not reach the media, and `fsync` elsewhere.
    private func durableWrite(_ data: Data, to fileURL: URL, entry: String) throws {
#if canImport(Darwin) || canImport(Glibc)
        let fm = FileManager.default
        let dir = fileURL.deletingLastPathComponent()
        let lockPath = try Self.url(of: ".\(fileURL.lastPathComponent).lock", in: dir, asEntry: entry).path

        let lockFd = open(lockPath, O_CREAT | O_WRONLY, S_IRUSR | S_IWUSR)
        guard lockFd >= 0 else {
            throw CacheBackingError.ioFailed(operation: "open lock file", entry: entry, errnoCode: errno)
        }
        defer { close(lockFd) }   // releases the flock automatically

        // Blocks until no other process holds the lock.
        while flock(lockFd, LOCK_EX) != 0 {
            guard errno == EINTR else {
                throw CacheBackingError.ioFailed(operation: "acquire lock", entry: entry, errnoCode: errno)
            }
        }

        // Write to a per-PID temp file alongside the target.
        let pid = ProcessInfo.processInfo.processIdentifier
        let tempURL = try Self.url(of: ".\(fileURL.lastPathComponent).tmp\(pid)", in: dir, asEntry: entry)
        defer { try? fm.removeItem(at: tempURL) }

        try data.write(to: tempURL)

        // Flush to physical media (power-loss safety).
        let tempFd = open(tempURL.path, O_RDONLY)
        guard tempFd >= 0 else {
            throw CacheBackingError.ioFailed(operation: "reopen temp file", entry: entry, errnoCode: errno)
        }
        defer { close(tempFd) }
#if canImport(Darwin)
        // Not every filesystem supports F_FULLFSYNC; fsync is the best it offers.
        let synced = fcntl(tempFd, F_FULLFSYNC) != -1 || fsync(tempFd) == 0
#else
        let synced = fsync(tempFd) == 0
#endif
        guard synced else {
            throw CacheBackingError.ioFailed(operation: "sync", entry: entry, errnoCode: errno)
        }

        // Atomic rename while holding the lock — POSIX rename(2) replaces the
        // target in one operation.
        guard rename(tempURL.path, fileURL.path) == 0 else {
            throw CacheBackingError.ioFailed(operation: "rename", entry: entry, errnoCode: errno)
        }

        // The rename lives in the directory entry, so sync that too. Best effort:
        // some filesystems refuse fsync on a directory.
        let dirFd = open(dir.path, O_RDONLY)
        if dirFd >= 0 {
            _ = fsync(dirFd)
            close(dirFd)
        }
#else
        // Not built or tested here (Windows, musl): NOT cross-process safe.
        AppLog.cache.warning("Durable write: no flock on this platform — falling back to atomic write")
        try data.write(to: fileURL, options: .atomic)
#endif
    }
}
