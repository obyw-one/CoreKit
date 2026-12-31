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
    public var maxTableKeys: Int
    public var maxArrayLength: Int
    public var maxStringLength: Int

    public init(
        maxInputSize: Int = 10 * 1024 * 1024,
        maxDepth: Int = 128,
        maxTableKeys: Int = 10_000,
        maxArrayLength: Int = 100_000,
        maxStringLength: Int = 1024 * 1024
    ) {
        self.maxInputSize = maxInputSize
        self.maxDepth = maxDepth
        self.maxTableKeys = maxTableKeys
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
        try backing.decode(type, from: text, options: decodingOptions, userInfo: userInfo)
    }

    public func encode(_ value: some Encodable) throws -> String {
        try backing.encode(value, options: encodingOptions)
    }
}

// MARK: - Resolution

public extension TOMLCoding where Self == TOMLCoder {

    /// `coder: .standard` at a call site that takes any ``TOMLCoding``.
    static var standard: TOMLCoder { TOMLCoder() }
}
