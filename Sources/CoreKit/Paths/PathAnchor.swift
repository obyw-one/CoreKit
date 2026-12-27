import Foundation

/// The environment this kit reads when rooting a ``VirtualPath``.
public enum PathAnchorEnv: String, EnvironmentKey {
    case xdgDataHome = "XDG_DATA_HOME"
}

/// Where a ``VirtualPath`` is rooted on a real filesystem.
///
/// ``VirtualPath`` is deliberately relative — it materialises through
/// ``VirtualPath/fileURL(under:)`` and carries no base of its own. That left
/// every consumer to invent one, so each app grew its own answer to "what is
/// the application-support directory". shikki-client's reached for
/// `$XDG_CONFIG_HOME` on macOS, which is not a macOS convention at all.
///
/// This is the one anchor those consumers share. It RESOLVES ONLY: like
/// ``VirtualPath/fileURL(under:)`` it creates nothing, so a caller that needs
/// the directory to exist creates it explicitly, and a caller that only wants
/// to name a path has no side effect.
public enum PathAnchor {

    /// The per-user directory an application keeps its own data in.
    ///
    /// Apple platforms: `Library/Application Support` for the user domain as
    /// `FileManager` reports it, which is the app's container when sandboxed —
    /// that is what makes it right on iOS without a special case.
    ///
    /// Linux: ``xdgDataHome(environment:home:)``. XDG is the correct answer
    /// HERE, inside the kit, as one platform's convention; what is wrong is an
    /// app reaching for XDG on macOS, which this anchor exists to stop.
    public static func applicationSupport(
        environment: TypedEnvironment = .current(),
        home: URL? = nil
    ) throws -> URL {
        #if canImport(Darwin)
        return try FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask,
            appropriateFor: nil, create: false)
        #else
        return xdgDataHome(environment: environment, home: home)
        #endif
    }

    /// The Linux rule, as a pure function so it is testable on every platform
    /// rather than only on the one that runs it.
    ///
    /// `$XDG_DATA_HOME` when it is set to an ABSOLUTE path, else
    /// `~/.local/share`. A relative value is ignored, as the spec requires:
    /// resolving against one would silently write beneath the process's
    /// working directory. An empty value never arrives here — ``TypedEnvironment``
    /// already folds empty into `nil`.
    public static func xdgDataHome(
        environment: TypedEnvironment = .current(),
        home: URL? = nil
    ) -> URL {
        let base = home ?? URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
        guard let declared = environment[PathAnchorEnv.xdgDataHome],
              declared.hasPrefix(PathVocabulary.wireSeparator)
        else {
            return base
                .appending(path: ".local", directoryHint: .isDirectory)
                .appending(path: "share", directoryHint: .isDirectory)
        }
        return URL(fileURLWithPath: declared, isDirectory: true)
    }
}
