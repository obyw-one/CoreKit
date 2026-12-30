import Foundation

/// The root a ``VirtualPath`` materialises under: a directory the APPLICATION
/// names, never one this kit knows.
///
/// ``VirtualPath`` is deliberately relative — it carries no base of its own, which
/// left every consumer to invent one. This is the anchor they share, and it stays
/// agnostic: the kit composes and resolves a root, and the application supplies
/// the name and the environment key that may override it.
///
/// Resolves only — it creates nothing, so a caller that needs the directory to
/// exist creates it.
public enum PathAnchor {

    /// An application's hidden home directory name under the user home:
    /// `appName` as a dotfile, e.g. `myapp` -> `.myapp`.
    ///
    /// Composed rather than spelled, so an application's name has one origin.
    public static func homeDirectoryName(appName: String) -> String {
        PathVocabulary.currentComponent + appName
    }

    /// `directoryName` under `home`.
    ///
    /// On iOS `NSHomeDirectory()` is the sandbox container, so the container is
    /// where the root lives there — no platform branch.
    ///
    /// - Parameters:
    ///   - directoryName: the application's own directory name, such as the value
    ///     of ``homeDirectoryName(appName:)``.
    ///   - home: the user home to resolve against. Defaults to the process's.
    public static func appHome(directoryName: String, home: URL? = nil) -> URL {
        let base = home ?? URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
        return base.appending(path: directoryName, directoryHint: .isDirectory)
    }

    /// The application's root, with an environment override the application names.
    ///
    /// The override wins when it is set, with a leading `~` expanded against `home`;
    /// otherwise `directoryName` under `home`. The kit reads whichever key the caller
    /// passes and knows no key of its own.
    ///
    /// - Parameters:
    ///   - directoryName: the application's own directory name.
    ///   - override: the application's environment key that names an explicit root.
    ///   - environment: the environment to read. Defaults to the process's.
    ///   - home: the user home to resolve against. Defaults to the process's.
    public static func appHome(
        directoryName: String,
        override: some EnvironmentKey,
        environment: TypedEnvironment = .current(),
        home: URL? = nil
    ) -> URL {
        let base = home ?? URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
        guard let declared = environment[override] else {
            return base.appending(path: directoryName, directoryHint: .isDirectory)
        }
        return expandingTilde(declared, against: base)
    }

    /// `~` and `~/…` against `base`, as a root override is written in practice.
    ///
    /// A path that does not start with `~` is returned as given, so this never
    /// invents a root the caller did not ask for.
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
