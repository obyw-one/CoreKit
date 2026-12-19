//
//  JSONFlavourGapTests.swift
//  CoreKitTests
//
//  The two flavours a consumer could not reach without keeping a
//  hand-configured encoder of its own.
//

import Foundation
import Testing

@testable import CoreKit

@Suite("JSONCodec.Flavour.numericDatesSorted")
struct NumericDatesSortedTests {

    private struct Signed: Codable, Equatable {
        let zulu: String
        let alpha: String
        let at: Date
    }

    private static let row = Signed(zulu: "z", alpha: "a", at: Date(timeIntervalSince1970: 1_000_000))

    private static func text(_ flavour: JSONCodec.Flavour) throws -> String {
        try #require(String(bytes: try JSONCodec(flavour: flavour).encode(row), encoding: .utf8))
    }

    @Test("keys are sorted, so the same value always signs to the same bytes")
    func sortsKeys() throws {
        let json = try Self.text(.numericDatesSorted)
        let alpha = try #require(json.range(of: "\"alpha\""))
        let zulu = try #require(json.range(of: "\"zulu\""))
        #expect(alpha.lowerBound < zulu.lowerBound)
    }

    /// Foundation writes a `Date` as seconds since its 2001 reference date, so the expected
    /// number is the 1970 interval less 978,307,200.
    @Test("dates stay Foundation's numbers, so a signature taken before ISO-8601 still verifies")
    func keepsNumericDates() throws {
        let json = try Self.text(.numericDatesSorted)
        #expect(json.contains("\"at\":-977307200"))
        #expect(!json.contains("1970-01"))
    }

    /// Not compared against `numericDates` byte for byte: without `sortedKeys` the key order
    /// of a synthesised `CodingKeys` is unspecified, so an equality there would pass or fail
    /// by luck rather than by the property under test.
    @Test("it sorts like canonical but dates like numericDates, the pair no other flavour makes")
    func sortsLikeCanonicalAndDatesLikeNumericDates() throws {
        #expect(try Self.text(.numericDatesSorted) != (try Self.text(.canonical)))
        #expect(try Self.text(.canonical).contains("1970-01-12"))
        #expect(try Self.text(.numericDates).contains("-977307200"))
    }

    /// A named container, never `DI.configure`: that replaces the default one every other
    /// suite resolves from, and these run in parallel.
    @Test("round-trips, and the assembly registers it under its own name")
    func roundTripsAndIsRegistered() throws {
        let codec = JSONCodec(flavour: .numericDatesSorted)
        #expect(try codec.decode(Signed.self, from: codec.encode(Self.row)) == Self.row)
        let container = Container(name: "NumericDatesSortedTests")
        CoreKitJSONCodecAssembly().assemble(container: container, environment: .production)
        let resolved = try container.resolve(
            (any JSONCoding).self, name: JSONCodec.Flavour.numericDatesSorted.rawValue
        )
        #expect(try resolved.encode(Self.row) == codec.encode(Self.row))
    }
}

@Suite("JSONCodec.Flavour.snakeCasePretty")
struct SnakeCasePrettyTests {

    private struct Report: Codable, Equatable {
        let brokerReachable: Bool
        let allRotated: Bool
    }

    private static let row = Report(brokerReachable: true, allRotated: false)

    private static func text(_ flavour: JSONCodec.Flavour) throws -> String {
        try #require(String(bytes: try JSONCodec(flavour: flavour).encode(row), encoding: .utf8))
    }

    @Test("keys are snake_case and each sits on its own line, so a line reader still works")
    func prettySnakeCase() throws {
        let json = try Self.text(.snakeCasePretty)
        #expect(json.contains("\"broker_reachable\""))
        let keys = json.split(separator: "\n").compactMap {
            $0.split(separator: "\"").dropFirst().first.map(String.init)
        }
        #expect(keys == ["all_rotated", "broker_reachable"])
    }

    @Test("it differs from snakeCase only by the line breaks, and round-trips")
    func differsFromSnakeCaseOnlyByLayout() throws {
        let pretty = try Self.text(.snakeCasePretty)
        let compact = try Self.text(.snakeCase)
        #expect(pretty != compact)
        #expect(pretty.filter { !$0.isWhitespace } == compact.filter { !$0.isWhitespace })
        let codec = JSONCodec(flavour: .snakeCasePretty)
        #expect(try codec.decode(Report.self, from: codec.encode(Self.row)) == Self.row)
    }
}
