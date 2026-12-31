//
//  TOMLBacking.swift
//  CoreKit
//
//  THE ONLY FILE IN THE FLEET THAT IMPORTS A TOML LIBRARY. Swapping the
//  backing changes this file and CoreKit's Package.swift, nothing else.
//

import Foundation
import TOML

// MARK: - TOMLBacking

/// The two operations a TOML library has to provide for ``TOMLCoder``.
///
/// Internal on purpose: the backing is an implementation detail, so no caller
/// can name it and no backing type reaches a caller.
protocol TOMLBacking: Sendable {

    /// Decodes `type` from TOML text.
    ///
    /// - Parameter userInfo: carried to every nested `init(from:)`, so a row
    ///   that fails deep in a document can still name the file it came from.
    func decode<T: Decodable>(
        _ type: T.Type,
        from text: String,
        options: TOMLDecodingOptions,
        userInfo: [CodingUserInfoKey: any Sendable]
    ) throws -> T

    /// Encodes `value` as TOML text.
    func encode(_ value: some Encodable, options: TOMLEncodingOptions) throws -> String
}

// MARK: - SwiftTOMLBacking

/// ``TOMLBacking`` over swift-toml, chosen because it is the only candidate
/// that compiles for both static-Linux (musl) triples and both encodes and decodes.
struct SwiftTOMLBacking: TOMLBacking {

    func decode<T: Decodable>(
        _ type: T.Type,
        from text: String,
        options: TOMLDecodingOptions,
        userInfo: [CodingUserInfoKey: any Sendable]
    ) throws -> T {
        if text.utf8.count > options.limits.maxInputSize {
            throw TOMLCodingError.limitExceeded(
                message: "the document is \(text.utf8.count) bytes, over the \(options.limits.maxInputSize)-byte limit")
        }
        let decoder = TOMLDecoder()
        decoder.dateDecodingStrategy = options.dateStrategy.backing
        decoder.keyDecodingStrategy = options.keyStrategy.backing
        decoder.limits = options.limits.backing
        decoder.userInfo = userInfo
        do {
            return try decoder.decode(type, from: text)
        } catch let error as TOMLDecodingError {
            throw TOMLCodingError(error)
        } catch let error as DecodingError {
            throw TOMLCodingError(error)
        }
    }

    func encode(_ value: some Encodable, options: TOMLEncodingOptions) throws -> String {
        let encoder = TOMLEncoder()
        encoder.dateEncodingStrategy = options.dateStrategy.backingEncoding
        encoder.keyEncodingStrategy = options.keyStrategy.backingEncoding
        do {
            return try encoder.encodeToString(value)
        } catch let error as TOMLEncodingError {
            throw TOMLCodingError(error)
        } catch let error as EncodingError {
            throw TOMLCodingError(error)
        }
    }
}

// MARK: - Mapping the backing's vocabulary onto CoreKit's

private extension [any CodingKey] {

    /// A dot-separated path, with array indices in brackets.
    var keyPath: String {
        reduce(into: "") { path, key in
            if let index = key.intValue {
                path += "[\(index)]"
            } else {
                path += path.isEmpty ? key.stringValue : ".\(key.stringValue)"
            }
        }
    }
}

extension TOMLCodingError {

    init(_ error: TOMLDecodingError) {
        switch error {
        case .invalidSyntax(let line, let column, let message):
            self = .syntax(line: line, column: column, message: message)
        case .typeMismatch(let expected, let found, let codingPath):
            self = .typeMismatch(keyPath: codingPath.keyPath, expected: expected, found: found)
        case .keyNotFound(let key, _):
            self = .keyNotFound(keyPath: key.stringValue)
        case .valueNotFound(let type, let codingPath):
            self = .valueNotFound(keyPath: codingPath.keyPath, type: type)
        case .dataCorrupted(let message, let codingPath):
            self = .malformed(message: codingPath.isEmpty ? message : "\(codingPath.keyPath): \(message)")
        case .invalidData(let message):
            self = .malformed(message: message)
        }
    }

    init(_ error: DecodingError) {
        switch error {
        case .typeMismatch(let type, let context):
            self = .typeMismatch(keyPath: context.codingPath.keyPath, expected: "\(type)", found: context.debugDescription)
        case .valueNotFound(let type, let context):
            self = .valueNotFound(keyPath: context.codingPath.keyPath, type: "\(type)")
        case .keyNotFound(let key, let context):
            self = .keyNotFound(keyPath: (context.codingPath + [key]).keyPath)
        case .dataCorrupted(let context):
            self = .malformed(message: context.debugDescription)
        @unknown default:
            self = .malformed(message: "\(error)")
        }
    }

    init(_ error: TOMLEncodingError) {
        switch error {
        case .invalidValue(let message, let codingPath):
            self = .notEncodable(keyPath: codingPath.keyPath, message: message)
        case .unsupportedType(let message, let codingPath):
            self = .notEncodable(keyPath: codingPath.keyPath, message: message)
        case .invalidKey(let message):
            self = .notEncodable(keyPath: "", message: message)
        }
    }

    init(_ error: EncodingError) {
        switch error {
        case .invalidValue(_, let context):
            self = .notEncodable(keyPath: context.codingPath.keyPath, message: context.debugDescription)
        @unknown default:
            self = .notEncodable(keyPath: "", message: "\(error)")
        }
    }
}

// MARK: - Mapping CoreKit's options onto the backing's

extension TOMLDateStrategy {

    var backing: TOMLDecoder.DateDecodingStrategy {
        switch self {
        case .iso8601: .iso8601
        case .secondsSince1970: .secondsSince1970
        case .millisecondsSince1970: .millisecondsSince1970
        }
    }

    var backingEncoding: TOMLEncoder.DateEncodingStrategy {
        switch self {
        case .iso8601: .iso8601
        case .secondsSince1970: .secondsSince1970
        case .millisecondsSince1970: .millisecondsSince1970
        }
    }
}

extension TOMLKeyStrategy {

    var backing: TOMLDecoder.KeyDecodingStrategy {
        switch self {
        case .useDefaultKeys: .useDefaultKeys
        case .convertSnakeCase: .convertFromSnakeCase
        }
    }

    var backingEncoding: TOMLEncoder.KeyEncodingStrategy {
        switch self {
        case .useDefaultKeys: .useDefaultKeys
        case .convertSnakeCase: .convertToSnakeCase
        }
    }
}

extension TOMLDecodingLimits {

    var backing: TOMLDecoder.DecodingLimits {
        TOMLDecoder.DecodingLimits(
            maxInputSize: maxInputSize,
            maxDepth: maxDepth,
            maxTableKeys: maxTableKeys,
            maxArrayLength: maxArrayLength,
            maxStringLength: maxStringLength)
    }
}
