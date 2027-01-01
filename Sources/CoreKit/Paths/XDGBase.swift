//
//  XDGBase.swift
//  CoreKit
//
//  The datum a host resolves its root FROM. CoreKit still holds no default
//  root (BR-RP-03): this answers "where does this kind of data live for this
//  user", and the host decides what to put there.
//

import Foundation

// MARK: - XDGBaseDirectory

/// One of the base directories the XDG Base Directory Specification defines.
public enum XDGBaseDirectory: String, Sendable, CaseIterable, Codable {
    /// Durable data the user would miss.
    case data
    /// Configuration the user or the install wrote.
    case config
    /// Reproducible data that may be deleted at any time.
    case cache
    /// State that persists between runs but is not precious: logs, history.
    case state

    /// The environment variable that overrides this directory.
    public var environmentKey: String {
        switch self {
        case .data: "XDG_DATA_HOME"
        case .config: "XDG_CONFIG_HOME"
        case .cache: "XDG_CACHE_HOME"
        case .state: "XDG_STATE_HOME"
        }
    }

    /// The path below the user's home this directory defaults to, as segments.
    public var defaultComponents: [String] {
        switch self {
        case .data: [".local", "share"]
        case .config: [".config"]
        case .cache: [".cache"]
        case .state: [".local", "state"]
        }
    }
}

// MARK: - XDGBase

/// Resolves a base directory from an injected environment.
public enum XDGBase {

    /// The directory `directory` resolves to for this environment and home.
    ///
    /// - Parameters:
    ///   - directory: which base directory to resolve.
    ///   - environment: the environment to read, injected rather than taken
    ///     from the process, so resolution is a pure function and a test needs
    ///     no process-global state.
    ///   - home: the user's home directory.
    /// - Returns: the override when the variable holds an ABSOLUTE path,
    ///   otherwise the specification's default below `home`. A relative or
    ///   empty value is ignored, as the specification requires — a relative
    ///   root is how a location silently becomes "wherever the process was
    ///   launched from".
    public static func resolve(
        _ directory: XDGBaseDirectory,
        environment: [String: String],
        home: URL
    ) -> URL {
        if let raw = environment[directory.environmentKey],
           raw.hasPrefix(PathSeparator.posix.rawValue) {
            return URL(fileURLWithPath: raw, isDirectory: true).standardizedFileURL
        }
        return directory.defaultComponents
            .reduce(home) { $0.appending(path: $1, directoryHint: .isDirectory) }
            .standardizedFileURL
    }
}
