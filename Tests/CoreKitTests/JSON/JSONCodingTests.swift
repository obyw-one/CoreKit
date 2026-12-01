//
//  JSONCodingTests.swift
//  CoreKitTests
//
//  The fleet codec, graduated from shikki-plugin-api. T-JC-01..05 keep the
//  numbering of the suite it came from, so a reader can follow a test across
//  the move.
//

import Foundation
import Testing

@testable import CoreKit

private struct Row: Codable, Equatable {
    let workspaceName: String
    let at: Date
}

/// Answers fixed bytes no real codec would produce, so seeing them proves the
/// injected codec ran and the default did not shadow it.
private struct SpyCodec: JSONCoding {
    func encode(_ value: some Encodable) throws -> Data {
        Data("{\"spy\":true}".utf8)
    }

    func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        try JSONCodec().decode(type, from: data)
    }
}

/// A consumer shaped the way every fleet type takes its codec.
private struct Writer {
    let codec: any JSONCoding
    init(codec: any JSONCoding = JSONCodec.resolved()) { self.codec = codec }
    func write(_ row: Row) throws -> Data { try codec.encode(row) }
}

@Suite("JSONCoding — one codec SSoT in CoreKit, injected not reached for")
struct JSONCodingTests {

    private let date = Date(timeIntervalSince1970: 1_700_000_000)

    @Test("T-JC-01: standard is sortedKeys + ISO 8601, byte-identical to the encoder it replaces")
    func standardMatchesTheLegacyEncoder() throws {
        // The one legitimate raw encoder in this suite: comparing the codec to
        // the hand-built configuration it replaced.
        let legacy = JSONEncoder()
        legacy.outputFormatting = [.sortedKeys]
        legacy.dateEncodingStrategy = .iso8601
        let row = Row(workspaceName: "shikki", at: date)
        #expect(try JSONCodec().encode(row) == legacy.encode(row))
    }

    @Test("T-JC-02: an injected codec is actually used — the default does not shadow it")
    func injectedCodecIsUsed() throws {
        let data = try Writer(codec: SpyCodec()).write(Row(workspaceName: "x", at: date))
        #expect(String(bytes: data, encoding: .utf8) == "{\"spy\":true}")
    }

    @Test("T-JC-03: canonical is compact and does not escape slashes — hashes depend on it")
    func canonicalIsHashSafe() throws {
        let text = try #require(String(bytes: try JSONCodec(flavour: .canonical).encode(["url": "a/b"]), encoding: .utf8))
        #expect(text.contains("a/b"))
        #expect(!text.contains("\n"))
    }

    @Test("T-JC-04: snakeCase round-trips for ordinary camelCase keys")
    func snakeCaseRoundTrips() throws {
        let codec = JSONCodec(flavour: .snakeCase)
        let row = Row(workspaceName: "shikki", at: date)
        let encoded = try codec.encode(row)
        #expect(try #require(String(bytes: encoded, encoding: .utf8)).contains("workspace_name"))
        #expect(try codec.decode(Row.self, from: encoded) == row)
    }

    @Test("T-JC-05: pretty is multi-line and keeps slashes readable — the checked-in-file flavour")
    func prettyDoesNotEscapeSlashes() throws {
        let text = try #require(
            String(bytes: try JSONCodec(flavour: .pretty).encode(["href": "tokens/brands/c-tech"]), encoding: .utf8))
        #expect(text.contains("tokens/brands/c-tech"))
        #expect(text.contains("\n"))
    }

    @Test("every flavour round-trips a dated value")
    func everyFlavourRoundTrips() throws {
        let row = Row(workspaceName: "kintsugi", at: date)
        for flavour in JSONCodec.Flavour.allCases {
            let codec = JSONCodec(flavour: flavour)
            #expect(try codec.decode(Row.self, from: codec.encode(row)) == row, "\(flavour)")
        }
    }
}

@Suite("CoreKitJSONCodecAssembly — the codec comes from the container")
struct CoreKitJSONCodecAssemblyTests {

    @Test("both environments register the one fleet codec")
    func bothEnvironmentsRegisterTheCodec() throws {
        for environment in [DIEnvironment.production, .mock] {
            let container = Container(name: "JSONCodecAssemblyTests.\(environment)")
            CoreKitJSONCodecAssembly().assemble(container: container, environment: environment)
            let codec = try container.resolve((any JSONCoding).self)
            #expect((codec as? JSONCodec)?.flavour == .standard)
        }
    }

    @Test("resolved() answers the fleet default when nothing is registered")
    func resolvedFallsBackToTheDefault() {
        // No assembly in this test: the default argument must still be correct.
        let codec = JSONCodec.resolved()
        #expect(codec is JSONCodec)
    }
}
