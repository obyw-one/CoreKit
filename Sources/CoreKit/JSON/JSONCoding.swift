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
    }

    public let flavour: Flavour

    public init(flavour: Flavour = .standard) {
        self.flavour = flavour
    }

    private var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        switch flavour {
        case .standard:
            encoder.outputFormatting = [.sortedKeys]
        case .pretty:
            encoder.outputFormatting = [.sortedKeys, .prettyPrinted, .withoutEscapingSlashes]
        case .canonical:
            encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        case .snakeCase:
            encoder.outputFormatting = [.sortedKeys]
            encoder.keyEncodingStrategy = .convertToSnakeCase
        }
        return encoder
    }

    private var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        // Symmetric with the encoder: whatever `snakeCase` writes, this reads.
        if flavour == .snakeCase { decoder.keyDecodingStrategy = .convertFromSnakeCase }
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

// MARK: - Assembly

/// Registers the ``JSONCoding`` slot with the fleet default, and the cache's slot (``CacheCodec``)
/// under its own name.
///
/// The same codec in `.production` and `.mock`: it is pure (no I/O, no
/// clock), so a mock would only be a second configuration for a test to
/// drift from. A test that needs to observe encoding registers its own spy.
public struct CoreKitJSONCodecAssembly: DIAssembly {

    public init() {}

    public func assemble(container: Container, environment: DIEnvironment) {
        container.register((any JSONCoding).self) { _ in JSONCodec() }
        container.register((any JSONCoding).self, name: CacheCodec.registrationName) { _ in CacheCodec.default }
    }
}
