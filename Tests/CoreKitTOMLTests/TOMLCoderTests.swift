import Foundation
import Testing
@testable import CoreKit

// MARK: - Fixtures

private let fileNameKey = CodingUserInfoKey(rawValue: "corekit.toml.file")!

/// A model that refuses itself, to prove a caller's own error is not wrapped.
private struct RefusingModel: Decodable {
    struct OwnError: Error, Equatable {
        let reason: String
    }

    init(from decoder: any Decoder) throws {
        throw OwnError(reason: "the row refused itself")
    }
}

private struct Row: Decodable, Encodable, Equatable {
    var id: String
    var port: Int
}

private struct Document: Decodable, Encodable, Equatable {
    var rows: [Row]
}

private struct Timeouts: Decodable {
    var seconds: TimeInterval
}

private struct NamingTheFile: Decodable {
    var id: String
    var fileNamedByDecoder: String

    enum CodingKeys: String, CodingKey { case id }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        fileNamedByDecoder = decoder.userInfo[fileNameKey] as? String ?? "unnamed"
    }
}

/// A backing that records what it was handed, to prove the facade chooses it.
private struct SpyBacking: TOMLBacking {
    struct Seen: Sendable, Equatable {
        var decodeOptions: TOMLDecodingOptions?
        var encodeOptions: TOMLEncodingOptions?
        var userInfoKeys: [String] = []
    }

    let seen = LockedState(Seen())

    func decode<T: Decodable>(
        _ type: T.Type,
        from text: String,
        options: TOMLDecodingOptions,
        userInfo: [CodingUserInfoKey: any Sendable]
    ) throws -> T {
        seen.withLock {
            $0.decodeOptions = options
            $0.userInfoKeys = userInfo.keys.map(\.rawValue)
        }
        throw TOMLCodingError.malformed(message: "spy")
    }

    func encode(_ value: some Encodable, options: TOMLEncodingOptions) throws -> String {
        seen.withLock { $0.encodeOptions = options }
        return "spy"
    }
}

// MARK: - TOMLCoderTests

/// The facade: Codable in, Codable out, CoreKit's own errors, one swappable backing.
@Suite("TOMLCoder — the fleet's one TOML facade")
struct TOMLCoderTests {

    private static func makeSUT(
        decoding: TOMLDecodingOptions = .default,
        encoding: TOMLEncodingOptions = .default
    ) -> TOMLCoder {
        TOMLCoder(decoding: decoding, encoding: encoding)
    }

    // MARK: Codable shape

    @Test("a document decodes into a Codable model")
    func decodesCodable() throws {
        let document = try Self.makeSUT().decode(
            Document.self,
            from: """
                [[rows]]
                id = "a"
                port = 5433

                [[rows]]
                id = "b"
                port = 5434
                """)
        #expect(document.rows == [Row(id: "a", port: 5433), Row(id: "b", port: 5434)])
    }

    @Test("a model encodes to TOML text and decodes back unchanged")
    func encodeRoundTrips() throws {
        let sut = Self.makeSUT()
        let original = Document(rows: [Row(id: "a", port: 1), Row(id: "b", port: 2)])
        let text = try sut.encode(original)
        #expect(try sut.decode(Document.self, from: text) == original)
    }

    @Test("an integer decodes as seconds, the spelling an operator hand-writes")
    func integerDecodesAsSeconds() throws {
        let timeouts = try Self.makeSUT().decode(Timeouts.self, from: "seconds = 600\n")
        #expect(timeouts.seconds == 600.0)
    }

    // MARK: userInfo

    @Test("userInfo reaches a model's own init(from:)")
    func userInfoReachesTheModel() throws {
        let named = try Self.makeSUT().decode(
            NamingTheFile.self,
            from: "id = \"a\"\n",
            userInfo: [fileNameKey: "/operator/settings/providers.toml"])
        #expect(named.fileNamedByDecoder == "/operator/settings/providers.toml")
    }

    @Test("decoding without userInfo is the same call with an empty dictionary")
    func userInfoIsOptional() throws {
        let named = try Self.makeSUT().decode(NamingTheFile.self, from: "id = \"a\"\n")
        #expect(named.fileNamedByDecoder == "unnamed")
    }

    // MARK: Typed errors

    @Test("malformed TOML is a syntax error carrying a position")
    func syntaxErrorCarriesPosition() {
        #expect(throws: TOMLCodingError.self) {
            try Self.makeSUT().decode(Document.self, from: "[[rows]]\nid = \n")
        }
        do {
            _ = try Self.makeSUT().decode(Document.self, from: "[[rows]]\nid = \n")
            Issue.record("a malformed document decoded")
        } catch let error as TOMLCodingError {
            guard case .syntax(let line, _, _) = error else {
                Issue.record("expected a syntax error, got \(error)")
                return
            }
            #expect(line > 0, "a syntax error without a line cannot be acted on")
        } catch {
            Issue.record("expected a TOMLCodingError, got \(error)")
        }
    }

    @Test("a wrong type is a type mismatch naming the key path")
    func typeMismatchNamesTheKeyPath() {
        do {
            _ = try Self.makeSUT().decode(Document.self, from: "[[rows]]\nid = \"a\"\nport = \"not a number\"\n")
            Issue.record("a wrong type decoded")
        } catch let error as TOMLCodingError {
            guard case .typeMismatch(let keyPath, _, _) = error else {
                Issue.record("expected a type mismatch, got \(error)")
                return
            }
            #expect(keyPath.contains("port"), "the key path was '\(keyPath)'")
        } catch {
            Issue.record("expected a TOMLCodingError, got \(error)")
        }
    }

    @Test("a missing key is reported as missing, naming the key")
    func missingKeyNamesTheKey() {
        do {
            _ = try Self.makeSUT().decode(Document.self, from: "[[rows]]\nid = \"a\"\n")
            Issue.record("a document missing a required key decoded")
        } catch let error as TOMLCodingError {
            guard case .keyNotFound(let keyPath) = error else {
                Issue.record("expected a missing key, got \(error)")
                return
            }
            #expect(keyPath.contains("port"))
        } catch {
            Issue.record("expected a TOMLCodingError, got \(error)")
        }
    }

    @Test("a document over the input-size limit is refused as a limit, not as bad syntax")
    func inputSizeLimitIsItsOwnError() {
        let sut = Self.makeSUT(decoding: TOMLDecodingOptions(limits: TOMLDecodingLimits(maxInputSize: 8)))
        do {
            _ = try sut.decode(Document.self, from: "[[rows]]\nid = \"a\"\nport = 1\n")
            Issue.record("an oversized document decoded")
        } catch let error as TOMLCodingError {
            guard case .limitExceeded = error else {
                Issue.record("expected a limit, got \(error)")
                return
            }
        } catch {
            Issue.record("expected a TOMLCodingError, got \(error)")
        }
    }

    // MARK: A caller's own error is not wrapped

    @Test("an error a model throws travels out unchanged")
    func modelErrorIsNotWrapped() {
        do {
            _ = try Self.makeSUT().decode(RefusingModel.self, from: "id = \"a\"\n")
            Issue.record("the refusing model decoded")
        } catch let error as RefusingModel.OwnError {
            #expect(error.reason == "the row refused itself")
        } catch {
            Issue.record("the model's own error became \(error) — a caller's catch would no longer match")
        }
    }

    // MARK: The backing is swappable

    @Test("the facade hands its options and userInfo to the backing it was built with")
    func backingReceivesTheOptions() {
        let spy = SpyBacking()
        let limits = TOMLDecodingLimits(maxDepth: 7)
        let sut = TOMLCoder(backing: spy, decoding: TOMLDecodingOptions(keyStrategy: .convertSnakeCase, limits: limits))
        _ = try? sut.decode(Document.self, from: "x = 1", userInfo: [fileNameKey: "f"])
        #expect(spy.seen.withLock { $0.decodeOptions?.keyStrategy } == .convertSnakeCase)
        #expect(spy.seen.withLock { $0.decodeOptions?.limits.maxDepth } == 7)
        #expect(spy.seen.withLock { $0.userInfoKeys } == [fileNameKey.rawValue])
    }

    @Test("encoding goes through the same backing")
    func backingReceivesTheEncoding() throws {
        let spy = SpyBacking()
        let sut = TOMLCoder(backing: spy, encoding: TOMLEncodingOptions(keyStrategy: .convertSnakeCase))
        #expect(try sut.encode(Row(id: "a", port: 1)) == "spy")
        #expect(spy.seen.withLock { $0.encodeOptions?.keyStrategy } == .convertSnakeCase)
    }

    @Test("TOMLCoding resolves to the standard coder at a call site")
    func resolutionSugar() throws {
        let coder: any TOMLCoding = .standard
        #expect(try coder.decode(Row.self, from: "id = \"a\"\nport = 1\n") == Row(id: "a", port: 1))
    }
}
