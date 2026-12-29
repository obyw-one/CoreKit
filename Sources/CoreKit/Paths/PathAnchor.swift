import Foundation

/// The environment this kit reads when rooting a ``VirtualPath``.
public enum PathAnchorEnv: String, EnvironmentKey {
    case shikkiRoot = "SHIKKI_ROOT"
}

/// The root a ``VirtualPath`` materialises under: the shikki home.
///
/// `$SHIKKI_ROOT` when set, else `.shikki` under the user home. There is no
/// second location to fall back to, on any platform.
///
/// Resolves only — it creates nothing, so a caller that needs the directory
/// to exist creates it.
public enum PathAnchor {

    /// The brand that names the system's root directory.
    public static let brandName = "shikki"

    /// The shikki home's directory name under a user home — the brand as a
    /// hidden name. Composed, so the spelling has one origin.
    public static let shikkiHomeDirName = PathVocabulary.currentComponent + brandName

    /// The shikki home root — the single entry point to the system's trees.
    ///
    /// `$SHIKKI_ROOT` if set, with a leading `~` expanded; otherwise
    /// ``shikkiHomeDirName`` under `home`.
    ///
    /// On iOS `NSHomeDirectory()` is the sandbox container, so the container
    /// is where the shikki root lives there — no platform branch.
    public static func shikkiHome(
        environment: TypedEnvironment = .current(),
        home: URL? = nil
    ) -> URL {
        let base = home ?? URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
        guard let declared = environment[PathAnchorEnv.shikkiRoot] else {
            return base.appending(path: shikkiHomeDirName, directoryHint: .isDirectory)
        }
        return expandingTilde(declared, against: base)
    }

    /// `~` and `~/…` against `base`, as the shikki root override is written in
    /// practice. A path that does not start with `~` is returned as given, so
    /// this never invents a root the caller did not ask for.
    static func expandingTilde(_ declared: String, against base: URL) -> URL {
        let tilde = "~"
        guard declared == tilde || declared.hasPrefix(tilde + PathVocabulary.wireSeparator) else {
            return URL(fileURLWithPath: declared, isDirectory: true)
        }
        let remainder = String(declared.dropFirst(tilde.count))
            .drop(while: { String($0) == PathVocabulary.wireSeparator })
        return remainder.isEmpty
            ? base
            : base.appending(path: String(remainder), directoryHint: .isDirectory)
    }
}
