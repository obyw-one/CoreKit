//
//  TOMLCodingError.swift
//  CoreKit
//

import Foundation

// MARK: - TOMLCodingError

/// What a TOML decode or encode refused, in CoreKit's own vocabulary.
///
/// No backing-library error type crosses the facade, so a caller's `catch`
/// survives a change of backing.
///
/// - Note: a key path is rendered dot-separated, with array indices in
///   brackets: `providers[2].request_timeout`.
public enum TOMLCodingError: Error, Equatable, Sendable {

    /// The document is not TOML, at a position the operator can go to.
    case syntax(line: Int, column: Int, message: String)

    /// A value was present but of another type.
    case typeMismatch(keyPath: String, expected: String, found: String)

    /// A required key is absent.
    case keyNotFound(keyPath: String)

    /// A key is present and holds no value of the required type.
    case valueNotFound(keyPath: String, type: String)

    /// A decoding limit the facade enforces was exceeded.
    ///
    /// - Parameters:
    ///   - limit: Which limit was hit.
    ///   - value: The measured value that exceeded it.
    case limitExceeded(limit: TOMLLimit, value: Int)

    /// The document was refused for a reason the backing does not classify further.
    ///
    /// `keyPath` is empty only when the refusal is about the document as a whole. It exists because
    /// every sibling case names the key it is about, and this one did not: a `dataCorrupted` refusal
    /// — what a hand-written `init(from:)` throws for "well-typed and still wrong" — arrived at the
    /// consumer with its `codingPath` already discarded, and no caller could put it back.
    case malformed(keyPath: String, message: String)

    /// A value cannot be written as TOML.
    case notEncodable(keyPath: String, message: String)

    /// A codec was asked for and none is registered under that name.
    /// Mirrors ``JSONCodingError/notRegistered(name:)``.
    case notRegistered(name: String?)
}

// MARK: CustomStringConvertible

extension TOMLCodingError: CustomStringConvertible {

    public var description: String {
        switch self {
        case .syntax(let line, let column, let message):
            "TOML syntax error at \(line):\(column): \(message)"
        case .typeMismatch(let keyPath, let expected, let found):
            "\(keyPath) is \(found) where \(expected) was required"
        case .keyNotFound(let keyPath):
            "\(keyPath) is missing"
        case .valueNotFound(let keyPath, let type):
            "\(keyPath) holds no \(type)"
        case .limitExceeded(let limit, let value):
            "\(limit.description) reached \(value), over the configured limit"
        case .malformed(let keyPath, let message):
            keyPath.isEmpty ? message : "\(keyPath): \(message)"
        case .notEncodable(let keyPath, let message):
            "\(keyPath) cannot be written as TOML: \(message)"
        case .notRegistered(let name):
            "No TOMLCoding is registered\(name.map { " under '\($0)'" } ?? ""). Assemble CoreKitTOMLCodecAssembly, or register the codec, at the composition root."
        }
    }
}
