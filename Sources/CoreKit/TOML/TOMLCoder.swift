//
//  TOMLCoder.swift
//  CoreKit
//
//  ONE TOML codec for the fleet. A repo that reads TOML takes `TOMLCoding`,
//  never a TOML library — the backing is CoreKit's to choose and to change.
//

import Foundation

// MARK: - TOMLDateStrategy

/// How a date is read and written.
public enum TOMLDateStrategy: Sendable, Equatable, CaseIterable {
    case iso8601
    case secondsSince1970
    case millisecondsSince1970
}

// MARK: - TOMLKeyStrategy

/// How a TOML key maps to a property name.
///
/// - Note: ``useDefaultKeys`` is the fleet default, because the fleet's TOML
///   models already declare snake_case `CodingKeys` explicitly.
public enum TOMLKeyStrategy: Sendable, Equatable, CaseIterable {
    case useDefaultKeys
    case convertSnakeCase
}

// MARK: - TOMLDecodingLimits

/// What a document may not exceed, so a hostile or broken file cannot exhaust memory.
public struct TOMLDecodingLimits: Sendable, Equatable {

    public var maxInputSize: Int
    public var maxDepth: Int
    public var maxKeyCount: Int
    public var maxTableCount: Int
    public var maxArrayLength: Int
    public var maxStringLength: Int

    public init(
        maxInputSize: Int = 10 * 1024 * 1024,
        maxDepth: Int = 128,
        maxKeyCount: Int = 10_000,
        maxTableCount: Int = 10_000,
        maxArrayLength: Int = 100_000,
        maxStringLength: Int = 1024 * 1024
    ) {
        self.maxInputSize = maxInputSize
        self.maxDepth = maxDepth
        self.maxKeyCount = maxKeyCount
        self.maxTableCount = maxTableCount
        self.maxArrayLength = maxArrayLength
        self.maxStringLength = maxStringLength
    }

    /// The fleet default.
    public static let `default` = TOMLDecodingLimits()
}

// MARK: - TOMLDecodingOptions

/// The knobs a decode may turn.
public struct TOMLDecodingOptions: Sendable, Equatable {

    public var dateStrategy: TOMLDateStrategy
    public var keyStrategy: TOMLKeyStrategy
    public var limits: TOMLDecodingLimits

    public init(
        dateStrategy: TOMLDateStrategy = .iso8601,
        keyStrategy: TOMLKeyStrategy = .useDefaultKeys,
        limits: TOMLDecodingLimits = .default
    ) {
        self.dateStrategy = dateStrategy
        self.keyStrategy = keyStrategy
        self.limits = limits
    }

    public static let `default` = TOMLDecodingOptions()
}

// MARK: - TOMLEncodingOptions

/// The knobs an encode may turn.
public struct TOMLEncodingOptions: Sendable, Equatable {

    public var dateStrategy: TOMLDateStrategy
    public var keyStrategy: TOMLKeyStrategy

    public init(dateStrategy: TOMLDateStrategy = .iso8601, keyStrategy: TOMLKeyStrategy = .useDefaultKeys) {
        self.dateStrategy = dateStrategy
        self.keyStrategy = keyStrategy
    }

    public static let `default` = TOMLEncodingOptions()
}

// MARK: - TOMLCoding

/// Encodes and decodes the fleet's TOML with one agreed configuration.
public protocol TOMLCoding: Sendable {

    /// Decodes `type` from TOML text.
    ///
    /// - Parameter userInfo: carried to every nested `init(from:)`.
    /// - Throws: ``TOMLCodingError``, or whatever a type's own `init(from:)` threw.
    func decode<T: Decodable>(
        _ type: T.Type,
        from text: String,
        userInfo: [CodingUserInfoKey: any Sendable]
    ) throws -> T

    /// Encodes `value` as TOML text.
    ///
    /// - Throws: ``TOMLCodingError``.
    func encode(_ value: some Encodable) throws -> String
}

public extension TOMLCoding {

    /// Decodes with no `userInfo`.
    func decode<T: Decodable>(_ type: T.Type, from text: String) throws -> T {
        try decode(type, from: text, userInfo: [:])
    }
}

// MARK: - TOMLCoder

/// The fleet's TOML codec.
///
/// Reached through the DI container, like ``JSONCodec``: register
/// ``CoreKitTOMLCodecAssembly`` at the composition root and take the codec as an
/// injected dependency rather than constructing one at a call site.
///
/// ```swift
/// struct SettingsStore {
///     private let codec: any TOMLCoding
///     init(codec: any TOMLCoding = TOMLCoder.resolved()) { self.codec = codec }
/// }
/// ```
///
/// ``TOMLCoder/resolved()`` is that default argument, exactly as ``JSONCodec/resolved()`` is
/// for JSON. Where a miss must be a FAILURE rather than the fleet default,
/// ``ResolvedTOMLCoding`` defers the lookup and throws ``TOMLCodingError/notRegistered(name:)``.
///
/// - Note: a type's own error travels out unchanged. Only the backing's errors
///   become ``TOMLCodingError``, so a caller whose model throws its own typed
///   error still catches that error and not a wrapper.
public struct TOMLCoder: TOMLCoding {

    private let backing: any TOMLBacking
    public let decodingOptions: TOMLDecodingOptions
    public let encodingOptions: TOMLEncodingOptions

    public init(
        decoding: TOMLDecodingOptions = .default,
        encoding: TOMLEncodingOptions = .default
    ) {
        self.init(backing: SwiftTOMLBacking(), decoding: decoding, encoding: encoding)
    }

    init(
        backing: any TOMLBacking,
        decoding: TOMLDecodingOptions = .default,
        encoding: TOMLEncodingOptions = .default
    ) {
        self.backing = backing
        decodingOptions = decoding
        encodingOptions = encoding
    }

    public func decode<T: Decodable>(
        _ type: T.Type,
        from text: String,
        userInfo: [CodingUserInfoKey: any Sendable]
    ) throws -> T {
        try enforceLimits(on: text)
        return try backing.decode(type, from: text, options: decodingOptions, userInfo: userInfo)
    }

    /// Measures the document against every ``TOMLLimit`` before the backing sees it.
    ///
    /// The facade owns this so the limits hold whichever backing is installed:
    /// a library that enforces none, or enforces different ones, cannot widen them.
    func enforceLimits(on text: String) throws {
        let limits = decodingOptions.limits
        let size = text.utf8.count
        guard size <= limits.maxInputSize else {
            throw TOMLCodingError.limitExceeded(limit: .inputSize, value: size)
        }
        var tables = 0
        try walk(try backing.parseTree(text), depth: 1, limits: limits, tables: &tables)
    }

    private func walk(
        _ node: TOMLNode, depth: Int, limits: TOMLDecodingLimits, tables: inout Int
    ) throws {
        guard depth <= limits.maxDepth else {
            throw TOMLCodingError.limitExceeded(limit: .depth, value: depth)
        }
        switch node {
        case .table(let rows): try walk(table: rows, depth: depth, limits: limits, tables: &tables)
        case .array(let items): try walk(array: items, depth: depth, limits: limits, tables: &tables)
        case .string(let value): try check(string: value, limits: limits)
        case .scalar: break
        }
    }

    private func walk(
        table rows: [String: TOMLNode], depth: Int, limits: TOMLDecodingLimits, tables: inout Int
    ) throws {
        tables += 1
        guard tables <= limits.maxTableCount else {
            throw TOMLCodingError.limitExceeded(limit: .tableCount, value: tables)
        }
        guard rows.count <= limits.maxKeyCount else {
            throw TOMLCodingError.limitExceeded(limit: .keyCount, value: rows.count)
        }
        for row in rows.values {
            try walk(row, depth: depth + 1, limits: limits, tables: &tables)
        }
    }

    private func walk(
        array items: [TOMLNode], depth: Int, limits: TOMLDecodingLimits, tables: inout Int
    ) throws {
        guard items.count <= limits.maxArrayLength else {
            throw TOMLCodingError.limitExceeded(limit: .arrayLength, value: items.count)
        }
        for item in items {
            try walk(item, depth: depth + 1, limits: limits, tables: &tables)
        }
    }

    private func check(string value: String, limits: TOMLDecodingLimits) throws {
        guard value.count <= limits.maxStringLength else {
            throw TOMLCodingError.limitExceeded(limit: .stringLength, value: value.count)
        }
    }

    public func encode(_ value: some Encodable) throws -> String {
        try backing.encode(value, options: encodingOptions)
    }
}

// MARK: - Resolution

public extension TOMLCoding where Self == TOMLCoder {

    /// `coder: .standard` at a call site that takes any ``TOMLCoding``.
    static var standard: TOMLCoder { TOMLCoder() }

    /// The registered codec, or the fleet default — the default argument of
    /// every initialiser that takes a codec:
    ///
    /// ```swift
    /// init(codec: any TOMLCoding = TOMLCoder.resolved()) { self.codec = codec }
    /// ```
    ///
    /// `resolveOptional` rather than `resolve`: a default argument cannot
    /// throw, and an unregistered codec is not a defect — unlike the event
    /// bus, there IS a correct answer without registration, and it is this one.
    static func resolved() -> any TOMLCoding {
        Container.default.resolveOptional((any TOMLCoding).self) ?? TOMLCoder()
    }
}
