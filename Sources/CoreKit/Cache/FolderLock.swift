import Foundation

#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

// MARK: - FolderLock

/// An exclusive lock on a folder, shared by every process that opens the same folder: a lock file inside it, held with
/// `flock` for as long as the body runs and released when the descriptor closes, so a process that dies frees it.
struct FolderLock: Sendable {
    /// The lock file's name; a leading dot keeps it out of a folder's listing.
    static let fileName = ".lock"

    let directory: URL

    func withExclusive<Result>(_ body: () throws -> Result) throws -> Result {
        #if canImport(Darwin) || canImport(Glibc)
        let descriptor = open(directory.appending(path: Self.fileName).path, O_CREAT | O_RDWR, S_IRUSR | S_IWUSR)
        guard descriptor >= 0 else {
            throw CacheBackingError.ioFailed(operation: "open lock", entry: Self.fileName, errnoCode: errno)
        }
        defer { close(descriptor) }
        while flock(descriptor, LOCK_EX) != 0 {
            guard errno == EINTR else {
                throw CacheBackingError.ioFailed(operation: "acquire lock", entry: Self.fileName, errnoCode: errno)
            }
        }
        return try body()
        #else
        AppLog.cache.warning("FolderLock: no flock on this platform; the folder is not safe across processes")
        return try body()
        #endif
    }
}
