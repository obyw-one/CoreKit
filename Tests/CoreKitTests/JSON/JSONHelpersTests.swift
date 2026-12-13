import CoreKit
import CoreKitTestSupport
import Foundation
import Testing

/// obyw-one/CoreKit#21 review: the JSON helpers must surface their errors —
/// the optional getters only ever served a log one-liner.
@Suite("JSON helpers — throwing API, no swallowed errors")
struct JSONHelpersTests {

    init() {
        registerFleetCodecs()
    }

    private struct Sample: Codable, Equatable {
        let id: Int
        let path: String
    }

    @Test("prettyJSON() encodes and the result decodes back to the same value")
    func prettyRoundTrip() throws {
        let value = Sample(id: 7, path: "a/b")
        let json = try value.prettyJSON()
        #expect(json.contains("\n"), "pretty output is multi-line")
        let back = try JSONCodec().decode(Sample.self, from: Data(json.utf8))
        #expect(back == value)
    }

    @Test("compactJSON() keeps slashes unescaped and is single-line")
    func compactKeepsSlashes() throws {
        let json = try Sample(id: 1, path: "a/b").compactJSON()
        #expect(json.contains("a/b"))
        #expect(!json.contains("\\/"))
        #expect(!json.contains("\n"))
    }

    @Test("Data.prettyJSON() throws on bytes that are not JSON — the caller decides, nothing is swallowed")
    func dataPrettyThrowsOnGarbage() {
        #expect(throws: (any Error).self) {
            try Data("not json".utf8).prettyJSON()
        }
    }

    @Test("Data.prettyJSON() pretty-prints valid JSON bytes")
    func dataPrettyPrints() throws {
        let pretty = try Data(#"{"a":1}"#.utf8).prettyJSON()
        #expect(pretty.contains("\"a\" : 1"))
    }

    private struct Stamped: Codable, Equatable {
        let at: Date
    }

    private let stamp = Date(timeIntervalSince1970: 1_700_000_000)

    @Test("prettyJSON() and compactJSON() go through the fleet codec: ISO 8601 dates, sorted keys")
    func extensionsUseTheFleetCodec() throws {
        #expect(try Stamped(at: stamp).compactJSON() == #"{"at":"2023-11-14T22:13:20Z"}"#)
        #expect(try Stamped(at: stamp).prettyJSON().contains("2023-11-14T22:13:20Z"))
    }

    @Test("an injected codec is the one used by prettyJSON()")
    func prettyUsesTheInjectedCodec() throws {
        #expect(try Stamped(at: stamp).prettyJSON(using: JSONCodec(flavour: .canonical)) == #"{"at":"2023-11-14T22:13:20Z"}"#)
    }

    @Test("Dictionary.decode() reads a date field as an ISO 8601 string, through the codec")
    func dictionaryDecodeUsesTheCodec() throws {
        let object: [String: Any] = ["at": "2023-11-14T22:13:20Z"]
        let decoded: Stamped = try object.decode()
        #expect(decoded == Stamped(at: stamp))
    }

    @Test("Dictionary.decode() no longer reads a numeric date: that was the bare decoder's reading")
    func dictionaryDecodeRefusesNumericDates() {
        let object: [String: Any] = ["at": 721_692_800]
        #expect(throws: (any Error).self) {
            let _: Stamped = try object.decode()
        }
    }
}
