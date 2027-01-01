//
//  CoreKitTOMLCodecAssemblyTests.swift
//  CoreKitTOMLTests
//
//  The TOML codec is reached through the DI container, exactly as the JSON
//  codec is. These tests assert the registration, that both environments
//  register the same pure codec, and that a MISSING registration is a named
//  failure rather than a silent fallback to a second configuration.
//

import Foundation
import Testing

@testable import CoreKit

@Suite("CoreKitTOMLCodecAssembly — the codec comes from the container")
struct CoreKitTOMLCodecAssemblyTests {

    private struct Row: Codable, Equatable {
        let id: String
        let port: Int
    }

    @Test("production registers the fleet codec, and it round-trips")
    func productionRegistersCodec() throws {
        let container = Container(name: "TOMLCodecAssemblyTests.production")
        CoreKitTOMLCodecAssembly().assemble(container: container, environment: .production)

        let codec = try container.resolve((any TOMLCoding).self)
        #expect(codec is TOMLCoder)

        let text = try codec.encode(Row(id: "a", port: 1))
        #expect(try codec.decode(Row.self, from: text) == Row(id: "a", port: 1))
    }

    @Test("mock registers the same codec — a codec is pure, so a second configuration would only drift")
    func mockRegistersTheSameCodec() throws {
        let container = Container(name: "TOMLCodecAssemblyTests.mock")
        CoreKitTOMLCodecAssembly().assemble(container: container, environment: .mock)
        #expect(try container.resolve((any TOMLCoding).self) is TOMLCoder)
    }

    @Test("a missing registration is a named error, not a default codec")
    func missingRegistrationIsNamed() throws {
        let empty = Container(name: "TOMLCodecAssemblyTests.empty")
        let resolved = ResolvedTOMLCoding(container: empty)
        do {
            _ = try resolved.encode(Row(id: "a", port: 1))
            Issue.record("an unregistered codec encoded")
        } catch let error as TOMLCodingError {
            #expect(error == .notRegistered(name: nil))
        }
    }

    @Test("the resolver reads the container at every use, so a later registration is picked up")
    func resolverReadsTheContainerEachTime() throws {
        let container = Container(name: "TOMLCodecAssemblyTests.late")
        let resolved = ResolvedTOMLCoding(container: container)

        #expect(throws: TOMLCodingError.self) {
            _ = try resolved.encode(Row(id: "a", port: 1))
        }

        CoreKitTOMLCodecAssembly().assemble(container: container, environment: .production)
        let text = try resolved.encode(Row(id: "a", port: 1))
        #expect(try resolved.decode(Row.self, from: text) == Row(id: "a", port: 1))
    }

    /// Asserted on the OPTIONS rather than by decoding: a decode that throws proves only
    /// that something threw, and a syntax error would pass a limits test for the wrong reason.
    @Test("the registered codec carries the fleet's default limits, not a laxer set")
    func registeredCodecCarriesFleetLimits() throws {
        let container = Container(name: "TOMLCodecAssemblyTests.limits")
        CoreKitTOMLCodecAssembly().assemble(container: container, environment: .production)

        let codec = try #require(try container.resolve((any TOMLCoding).self) as? TOMLCoder)
        #expect(codec.decodingOptions.limits == TOMLDecodingLimits())
    }
}
