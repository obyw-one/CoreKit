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
    var tree: TOMLNode = .table([:])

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
        throw TOMLCodingError.malformed(keyPath: "", message: "spy")
    }

    func encode(_ value: some Encodable, options: TOMLEncodingOptions) throws -> String {
        seen.withLock { $0.encodeOptions = options }
        return "spy"
    }

    /// A backing that enforces NOTHING: the limit tests prove the facade refuses
    /// on its own, so a permissive backing cannot widen a limit.
    func parseTree(_ text: String) throws -> TOMLNode { tree }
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

    // MARK: - Limits (operator ruling: the FACADE enforces all five, per limit)

    /// Builds a coder over a backing that enforces no limit at all, so only the
    /// facade's own walk can refuse the document.
    private static func permissive(
        _ tree: TOMLNode, _ limits: TOMLDecodingLimits
    ) -> TOMLCoder {
        var spy = SpyBacking()
        spy.tree = tree
        return TOMLCoder(backing: spy, decoding: TOMLDecodingOptions(limits: limits))
    }

    private static func refusal(
        _ coder: TOMLCoder, _ text: String = "x = 1"
    ) -> TOMLCodingError? {
        do {
            try coder.enforceLimits(on: text)
            return nil
        } catch let error as TOMLCodingError {
            return error
        } catch {
            return nil
        }
    }

    @Test("the facade refuses an oversized document as .inputSize, naming the measured size")
    func inputSizeIsNamed() throws {
        let sut = Self.permissive(.table([:]), TOMLDecodingLimits(maxInputSize: 4))
        guard case .limitExceeded(let limit, let value)? = Self.refusal(sut, "aaaaaaaa") else {
            Issue.record("no refusal"); return
        }
        #expect(limit == .inputSize)
        #expect(value == 8)
    }

    @Test("the facade refuses nesting deeper than the limit as .depth")
    func depthIsNamed() throws {
        let deep = TOMLNode.table(["a": .table(["b": .table(["c": .scalar])])])
        let sut = Self.permissive(deep, TOMLDecodingLimits(maxDepth: 2))
        guard case .limitExceeded(let limit, _)? = Self.refusal(sut) else {
            Issue.record("no refusal"); return
        }
        #expect(limit == .depth)
    }

    @Test("the facade refuses an over-long array as .arrayLength, naming the count")
    func arrayLengthIsNamed() throws {
        let wide = TOMLNode.table(["rows": .array(Array(repeating: .scalar, count: 5))])
        let sut = Self.permissive(wide, TOMLDecodingLimits(maxArrayLength: 3))
        guard case .limitExceeded(let limit, let value)? = Self.refusal(sut) else {
            Issue.record("no refusal"); return
        }
        #expect(limit == .arrayLength)
        #expect(value == 5)
    }

    @Test("the facade refuses too many tables as .tableCount")
    func tableCountIsNamed() throws {
        let many = TOMLNode.table(["a": .table([:]), "b": .table([:]), "c": .table([:])])
        let sut = Self.permissive(many, TOMLDecodingLimits(maxTableCount: 2))
        guard case .limitExceeded(let limit, _)? = Self.refusal(sut) else {
            Issue.record("no refusal"); return
        }
        #expect(limit == .tableCount)
    }

    @Test("the facade refuses a table with too many keys as .keyCount, naming the count")
    func keyCountIsNamed() throws {
        let rows = Dictionary(uniqueKeysWithValues: (0..<6).map { ("k\($0)", TOMLNode.scalar) })
        let sut = Self.permissive(.table(rows), TOMLDecodingLimits(maxKeyCount: 4))
        guard case .limitExceeded(let limit, let value)? = Self.refusal(sut) else {
            Issue.record("no refusal"); return
        }
        #expect(limit == .keyCount)
        #expect(value == 6)
    }

    @Test("the facade refuses an over-long string as .stringLength")
    func stringLengthIsNamed() throws {
        let long = TOMLNode.table(["s": .string(String(repeating: "x", count: 9))])
        let sut = Self.permissive(long, TOMLDecodingLimits(maxStringLength: 4))
        guard case .limitExceeded(let limit, let value)? = Self.refusal(sut) else {
            Issue.record("no refusal"); return
        }
        #expect(limit == .stringLength)
        #expect(value == 9)
    }

    @Test("a document inside every limit is not refused")
    func withinLimitsPasses() throws {
        let ok = TOMLNode.table(["rows": .array([.scalar, .scalar]), "name": .string("ok")])
        let sut = Self.permissive(ok, TOMLDecodingLimits())
        #expect(Self.refusal(sut) == nil)
    }
}

// MARK: - The key path survives every refusal

/// A document whose value is well-typed but rejected by the type's own `init(from:)`.
///
/// `DecodingError.dataCorruptedError` is how a hand-written initialiser says "this parses, and it is
/// still wrong" — a port out of range, an enum spelling nothing matches. It is the case a validator
/// reaches for most, which is exactly why losing its key path matters.
private struct PortRow: Decodable {
    let port: Int

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let raw = try container.decode(Int.self, forKey: .port)
        guard (1...65535).contains(raw) else {
            throw DecodingError.dataCorruptedError(
                forKey: .port, in: container, debugDescription: "not a port number")
        }
        port = raw
    }

    enum CodingKeys: String, CodingKey { case port }
}

private struct PortDocument: Decodable {
    let connections: PortRow
}

@Suite("TOMLCodingError keeps the key path")
struct TOMLCodingErrorKeyPathTests {

    /// Every refusal names the key it is about, `malformed` included.
    ///
    /// Three of the four `DecodingError` cases carried `codingPath` across the facade and the fourth
    /// dropped it, so a `dataCorrupted` refusal said "not a port number" without saying WHICH key. A
    /// consumer cannot put the path back: it is gone before the error leaves CoreKit.
    @Test("a dataCorrupted refusal names its key path")
    func malformedNamesItsKeyPath() throws {
        let document = """
            [connections]
            port = 70000
            """
        do {
            _ = try TOMLCoder().decode(PortDocument.self, from: document)
            Issue.record("a port of 70000 decoded")
        } catch let error as TOMLCodingError {
            guard case .malformed(let keyPath, let message) = error else {
                Issue.record("expected .malformed, got \(error)")
                return
            }
            #expect(keyPath == "connections.port")
            #expect(message.contains("not a port number"))
            #expect(
                "\(error)".contains("connections.port"),
                "the rendered refusal must name the key too; got: \(error)")
        }
    }

    /// The sibling cases already did this; the test pins them so the asymmetry cannot come back.
    @Test("a typeMismatch refusal names its key path")
    func typeMismatchNamesItsKeyPath() throws {
        let document = """
            [connections]
            port = "not a number"
            """
        do {
            _ = try TOMLCoder().decode(PortDocument.self, from: document)
            Issue.record("a string port decoded")
        } catch let error as TOMLCodingError {
            #expect("\(error)".contains("connections.port"))
        }
    }
}
