//
//  JSONCoding.swift
//  CoreKit
//
//  ONE JSON codec for the fleet, registered in the DI container and injected
//  at init — never a `JSONEncoder()` built at a call site.
//
//  Graduated from shikki-plugin-api (`ShikkiPluginAPI/DI/Codec/JSONCoding.swift`)
//  the same way `PathSeparator` and `EventBusProviding` did: CoreKit is the one
//  layer every kit can reach, and a rendering or design kit has no reason to
//  depend on the shikki plugin API to encode JSON. Operator, 2026-11-26: "One
//  SSoT, we plan to have DI Container from CoreKit with a Decoder / Encoder
//  injected in Constructor to have one implementation".
//
//  Why a protocol and not a shared `JSONEncoder`: the encoder is a class with
//  mutable configuration, so handing one around invites a caller to mutate
//  shared state. `JSONCoding` hands over the two operations and nothing else.
//
//  This is the one file allowed to construct `JSONEncoder` / `JSONDecoder`.
//  A repo that enables the fleet rule `json_primitive_outside_the_codec`
//  exempts the file that DEFINES its codec by path; consumers of CoreKit
//  have nothing to exempt, because they never construct one.
//

import Foundation

// MARK: - JSONCoding

/// Encodes and decodes the fleet's JSON with one agreed configuration.
public protocol JSONCoding: Sendable {
    func encode(_ value: some Encodable) throws -> Data
    func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T
}

// MARK: - JSONCodec

/// The fleet default: ISO 8601 dates and `sortedKeys`, so output is
/// byte-deterministic and safe to hash, diff and compare across hosts.
public struct JSONCodec: JSONCoding {

    /// How the bytes are shaped. A caller picks a flavour; it never
    /// hand-configures a fifth one at a call site.
    public enum Flavour: String, CaseIterable, Sendable {
        /// ISO 8601 + `sortedKeys`. The default wire form, and the JSONL form.
        case standard
        /// `standard` + `prettyPrinted` + `withoutEscapingSlashes` — for a human
        /// reading a terminal or a checked-in generated file. Never for JSONL:
        /// a pretty encoder puts newlines INSIDE a record.
        case pretty
        /// `standard` + `withoutEscapingSlashes`, deliberately compact.
        /// Content-hash and signature paths MUST use this: a formatting drift
        /// silently invalidates every stored hash.
        case canonical
        /// `standard` + snake_case keys — for a peer that reads snake_case.
        case snakeCase
        /// Foundation's bare coders: dates as numbers of seconds since 2001, compact, keys unsorted.
        /// The historical `.raw` cache bytes, so existing files keep reading. Registered as the cache's
        /// codec under ``JSONCodec/cacheSlot``.
        case numericDates
        /// ISO 8601 dates, `prettyPrinted` and `sortedKeys`, slashes escaped: the `cat`/`jq`-able shape
        /// of a typed file store (the `.shikki-unit.json` contract). Differs from ``pretty`` only by the
        /// escaped slashes, which existing files already carry.
        case humanReadable
        /// ``numericDates`` + `sortedKeys`: the bytes a signature was taken over before
        /// ISO-8601 dates were the fleet default. A signed payload cannot move to
        /// ``canonical`` without invalidating every signature already in circulation, and
        /// ``numericDates`` alone leaves key order to the type's declaration order, which is
        /// not a guarantee a signature may rest on. For verifying what is already signed —
        /// a new signing scheme uses ``canonical``.
        case numericDatesSorted
        /// ``snakeCase`` + `prettyPrinted`: a snake_case file or `--json` output a person
        /// reads, and that a consumer may parse a line at a time. `snakeCase` alone is
        /// compact, so adopting it would change such a contract rather than only its looks.
        case snakeCasePretty
    }

    /// The name the cache's codec is registered under in the DI container.
    public static let cacheSlot = "cache"

    public let flavour: Flavour

    public init(flavour: Flavour = .standard) {
        self.flavour = flavour
    }

    private var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        if flavour != .numericDates, flavour != .numericDatesSorted {
            encoder.dateEncodingStrategy = .iso8601
        }
        switch flavour {
        case .numericDates:
            break
        case .numericDatesSorted:
            encoder.outputFormatting = [.sortedKeys]
        case .humanReadable:
            encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
        case .standard:
            encoder.outputFormatting = [.sortedKeys]
        case .pretty:
            encoder.outputFormatting = [.sortedKeys, .prettyPrinted, .withoutEscapingSlashes]
        case .canonical:
            encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        case .snakeCase:
            encoder.outputFormatting = [.sortedKeys]
            encoder.keyEncodingStrategy = .convertToSnakeCase
        case .snakeCasePretty:
            encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
            encoder.keyEncodingStrategy = .convertToSnakeCase
        }
        return encoder
    }

    private var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        if flavour != .numericDates, flavour != .numericDatesSorted {
            decoder.dateDecodingStrategy = .iso8601
        }
        // Symmetric with the encoder: whatever `snakeCase` writes, this reads.
        if flavour == .snakeCase || flavour == .snakeCasePretty {
            decoder.keyDecodingStrategy = .convertFromSnakeCase
        }
        return decoder
    }

    public func encode(_ value: some Encodable) throws -> Data {
        try encoder.encode(value)
    }

    public func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        try decoder.decode(type, from: data)
    }
}

// MARK: - Resolution

public extension JSONCoding where Self == JSONCodec {

    /// `codec: .humanReadable` at a call site that takes any ``JSONCoding``.
    static var humanReadable: JSONCodec { JSONCodec(flavour: .humanReadable) }

    /// `codec: .numericDates` at a call site that takes any ``JSONCoding``.
    static var numericDates: JSONCodec { JSONCodec(flavour: .numericDates) }

    /// The registered codec, or the fleet default — the default argument of
    /// every initialiser that takes a codec:
    ///
    /// ```swift
    /// init(codec: any JSONCoding = JSONCodec.resolved()) { self.codec = codec }
    /// ```
    ///
    /// `resolveOptional` rather than `resolve`: a default argument cannot
    /// throw, and an unregistered codec is not a defect — unlike the event
    /// bus, there IS a correct answer without registration, and it is this one.
    static func resolved() -> any JSONCoding {
        Container.default.resolveOptional((any JSONCoding).self) ?? JSONCodec()
    }
}
