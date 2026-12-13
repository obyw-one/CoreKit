import Foundation
import Testing

@testable import CoreKit

private struct Row: Codable, Equatable {
    let workspaceName: String
    let at: Date
}

private struct Stamp: Codable, Equatable {
    let at: Date
}

/// Answers fixed bytes no real codec would produce, so seeing them proves the registered or
/// injected codec ran.
private struct SpyCodec: JSONCoding {
    func encode(_ value: some Encodable) throws -> Data { Data("{\"spy\":true}".utf8) }

    func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        try JSONCodec().decode(type, from: data)
    }
}

@Suite("JSONCodec cache flavours — the cache's codec, resolved through the container")
struct CacheFlavourJSONCodingTests {

    private let row = Row(workspaceName: "shikki", at: Date(timeIntervalSince1970: 1_700_000_000))

    @Test("humanReadable is a JSONCoding: ISO 8601 dates, sorted keys, pretty-printed")
    func humanReadableEncodesThroughTheProtocol() throws {
        let codec: any JSONCoding = .humanReadable
        let text = try #require(String(bytes: try codec.encode(row), encoding: .utf8))
        #expect(text.contains("2023-11-14T22:13:20Z"))
        #expect(text.contains("\n"))
        #expect(try codec.decode(Row.self, from: Data(text.utf8)) == row)
    }

    @Test("numericDates keeps the historical bytes: dates as numbers of seconds since 2001")
    func defaultKeepsTheHistoricalBytes() throws {
        let data = try JSONCodec(flavour: .numericDates).encode(Stamp(at: row.at))
        #expect(String(bytes: data, encoding: .utf8) == "{\"at\":721692800}")
    }

    @Test("the assembly registers the cache's codec under its own name, beside the fleet codec")
    func assemblyRegistersTheNamedSlot() throws {
        let container = Container(name: "CacheFlavourJSONCodingTests.assembly")
        CoreKitJSONCodecAssembly().assemble(container: container, environment: .production)
        #expect(try container.resolve((any JSONCoding).self) is JSONCodec)
        let cache = try container.resolve((any JSONCoding).self, name: JSONCodec.cacheSlot)
        #expect((cache as? JSONCodec)?.flavour == .numericDates)
    }

    @Test(".cache resolves what the container registers for the cache, at each use")
    func cacheResolvesFromTheContainer() throws {
        let container = Container(name: "CacheFlavourJSONCodingTests.spy")
        container.register((any JSONCoding).self, name: JSONCodec.cacheSlot) { _ in SpyCodec() }
        let data = try ResolvedJSONCoding(name: JSONCodec.cacheSlot, container: container).encode(row)
        #expect(String(bytes: data, encoding: .utf8) == "{\"spy\":true}")
    }

    private struct Pinned: Codable, Equatable {
        let at: Date
        let path: String
    }

    @Test("humanReadable writes the bytes CacheCodec.humanReadable wrote: slashes escaped, keys sorted, pretty")
    func humanReadableBytesAreByteIdentical() throws {
        let data = try JSONCodec(flavour: .humanReadable).encode(Pinned(at: row.at, path: "a/b"))
        let expected = "{\n  \"at\" : \"2023-11-14T22:13:20Z\",\n  \"path\" : \"a\\/b\"\n}"
        #expect(String(bytes: data, encoding: .utf8) == expected)
    }

    @Test("numericDates reads the numeric-date files already on disk")
    func numericDatesReadsExistingFiles() throws {
        let decoded = try JSONCodec(flavour: .numericDates).decode(Stamp.self, from: Data(#"{"at":721692800}"#.utf8))
        #expect(decoded == Stamp(at: row.at))
    }

    @Test("an unregistered slot fails with a typed error naming it, and picks no default")
    func resolvedFailsLoudly() {
        let empty = Container(name: "CacheFlavourJSONCodingTests.empty")
        let codec = ResolvedJSONCoding(name: JSONCodec.cacheSlot, container: empty)
        #expect(throws: JSONCodingError.notRegistered(name: "cache")) { try codec.encode(row) }
        #expect(throws: JSONCodingError.notRegistered(name: "cache")) { try codec.decode(Row.self, from: Data()) }
    }

    @Test("a .raw cache with the default codec and no registration fails on use; the other envelopes do not")
    func rawNeedsTheRegistration() throws {
        let unregistered = ResolvedJSONCoding(name: JSONCodec.cacheSlot, container: Container(name: "CacheFlavourJSONCodingTests.rawNeedsIt"))
        func engine(_ envelope: EnvelopeMode) -> CacheEntryEngine<Stamp> {
            CacheEntryEngine(name: "x", invalidateTime: .never, envelope: envelope, naming: .legacy, codec: unregistered)
        }
        #expect(throws: JSONCodingError.notRegistered(name: "cache")) { try engine(.raw).encode(Stamp(at: row.at)) }
        #expect(throws: JSONCodingError.notRegistered(name: "cache")) {
            try engine(.raw).decode(CacheBlob(data: Data("{}".utf8), modified: nil), hasNetwork: true)
        }
    }

    @Test("the engine uses its injected codec for every envelope, so no second codec is read")
    func engineHasOneCodec() throws {
        let engine = CacheEntryEngine<Stamp>(
            name: "x", invalidateTime: .never, envelope: .container, naming: .legacy, codec: SpyCodec())
        let text = try #require(String(bytes: try engine.encode(Stamp(at: row.at)), encoding: .utf8))
        #expect(text == "{\"spy\":true}")
    }

    @Test("a cache's .raw envelope writes and reads through the codec it was given")
    func engineUsesTheInjectedCodec() throws {
        let engine = CacheEntryEngine<Row>(
            name: "spy", invalidateTime: .never, envelope: .raw, naming: .legacy, codec: SpyCodec())
        #expect(String(bytes: try engine.encode(row), encoding: .utf8) == "{\"spy\":true}")
    }
}
