import Foundation
import Testing
import TOML

// MARK: - Fixtures

/// The settings file an error should name, carried on the decoder.
private let fileNameKey = CodingUserInfoKey(rawValue: "corekit.toml.file")!

/// One `[[providers]]` row as the operator writes it.
///
/// - Note: `requestTimeout` is decoded from a TOML integer or float, because
///   both spellings appear in files operators hand-edit.
private struct ProviderRow: Decodable {
    var id: String
    var family: String
    var address: String
    var model: String
    var apiKeyRef: String?
    var requestTimeout: TimeInterval?
    var streamLineByteCap: Int?
    var fileNamedByDecoder: String

    enum CodingKeys: String, CodingKey {
        case id, family, address, model
        case apiKeyRef = "api_key_ref"
        case requestTimeout = "request_timeout"
        case streamLineByteCap = "stream_line_byte_cap"
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        family = try container.decode(String.self, forKey: .family)
        address = try container.decode(String.self, forKey: .address)
        model = try container.decode(String.self, forKey: .model)
        apiKeyRef = try container.decodeIfPresent(String.self, forKey: .apiKeyRef)
        streamLineByteCap = try container.decodeIfPresent(Int.self, forKey: .streamLineByteCap)
        if let seconds = try? container.decodeIfPresent(TimeInterval.self, forKey: .requestTimeout) {
            requestTimeout = seconds
        } else if let whole = try container.decodeIfPresent(Int.self, forKey: .requestTimeout) {
            requestTimeout = TimeInterval(whole)
        } else {
            requestTimeout = nil
        }
        fileNamedByDecoder = decoder.userInfo[fileNameKey] as? String ?? "the provider settings"
    }
}

private struct ProviderDocument: Decodable {
    var providers: [ProviderRow]
}

/// `[connections]`, whose port is a TOML integer or a numeric string.
private struct Connections: Decodable {
    var dbHost: String?
    var dbPort: Int?

    enum CodingKeys: String, CodingKey {
        case dbHost = "db_host"
        case dbPort = "db_port"
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        dbHost = try container.decodeIfPresent(String.self, forKey: .dbHost)
        do {
            dbPort = try container.decodeIfPresent(Int.self, forKey: .dbPort)
        } catch let integerError as DecodingError {
            guard let raw = try? container.decodeIfPresent(String.self, forKey: .dbPort),
                let number = Int(raw.trimmingCharacters(in: .whitespaces))
            else { throw integerError }
            dbPort = number
        }
    }
}

private struct SettingsDocument: Decodable {
    var connections: Connections?
}

private enum Fixture {

    /// Local first, then a cloud entry carrying a key REFERENCE, then a LAN server.
    static let providers = """
        [[providers]]
        id      = "lmstudio-local"
        family  = "openai-chat"
        address = "http://127.0.0.1:1234"
        model   = "devstral-small-2507"

        [[providers]]
        id          = "claude-api"
        family      = "anthropic-messages"
        address     = "https://api.anthropic.com"
        model       = "fixture-anthropic-model"
        api_key_ref = "broker://anthropic/api-key"

        [[providers]]
        id      = "lmstudio-desk"
        family  = "lmstudio-native"
        address = "http://192.168.1.20:1234"
        model   = "qwen3-coder-30b"
        request_timeout = 600
        stream_line_byte_cap = 4096
        """

    static let file = "/operator/settings/providers.toml"
}

// MARK: - TOMLBackingProbeTests

/// Pins the behaviour the TOML facade's backing has to provide before the facade is written.
@Suite("The TOML backing carries every shape and quirk its consumers already depend on")
struct TOMLBackingProbeTests {

    private static func makeSUT(file: String = Fixture.file) -> TOMLDecoder {
        let decoder = TOMLDecoder()
        decoder.userInfo[fileNameKey] = file
        return decoder
    }

    // MARK: Consumer shapes

    @Test("an array-of-tables document decodes to rows IN FILE ORDER")
    func providerRowsKeepFileOrder() throws {
        let document = try Self.makeSUT().decode(ProviderDocument.self, from: Fixture.providers)
        #expect(document.providers.map(\.id) == ["lmstudio-local", "claude-api", "lmstudio-desk"])
    }

    @Test("a snake_case key maps to its camelCase property, and an absent optional stays nil")
    func snakeCaseKeysMap() throws {
        let document = try Self.makeSUT().decode(ProviderDocument.self, from: Fixture.providers)
        #expect(document.providers[1].apiKeyRef == "broker://anthropic/api-key")
        #expect(document.providers[0].apiKeyRef == nil)
        #expect(document.providers[2].streamLineByteCap == 4096)
    }

    // MARK: The integer-seconds quirk

    @Test("request_timeout written as a TOML INTEGER decodes to seconds")
    func integerSecondsDecode() throws {
        let document = try Self.makeSUT().decode(ProviderDocument.self, from: Fixture.providers)
        #expect(
            document.providers[2].requestTimeout == 600.0,
            "`request_timeout = 600` is an integer; refusing it refuses a value the operator wrote correctly")
    }

    @Test("request_timeout written as a TOML FLOAT decodes to the same seconds")
    func floatSecondsDecode() throws {
        let document = try Self.makeSUT().decode(
            ProviderDocument.self,
            from: """
                [[providers]]
                id = "x"
                family = "openai-chat"
                address = "http://127.0.0.1:1234"
                model = "m"
                request_timeout = 3600.0
                """)
        #expect(document.providers[0].requestTimeout == 3600.0)
    }

    // MARK: userInfo

    @Test("userInfo set on the decoder reaches a row's own init(from:)")
    func userInfoReachesNestedRows() throws {
        let document = try Self.makeSUT().decode(ProviderDocument.self, from: Fixture.providers)
        #expect(
            document.providers.allSatisfy { $0.fileNamedByDecoder == Fixture.file },
            "without it a row that fails deep in a nested decode cannot name the file the operator edits")
    }

    @Test("a decoder with no userInfo falls back rather than failing")
    func userInfoIsOptional() throws {
        let document = try TOMLDecoder().decode(ProviderDocument.self, from: Fixture.providers)
        #expect(document.providers[0].fileNamedByDecoder == "the provider settings")
    }

    // MARK: The port quirk

    @Test("db_port as a TOML integer decodes")
    func portAsInteger() throws {
        let document = try TOMLDecoder().decode(
            SettingsDocument.self,
            from: "[connections]\ndb_host = \"h\"\ndb_port = 5433\n")
        #expect(document.connections?.dbPort == 5433)
    }

    @Test("db_port as a numeric STRING decodes, so a type mismatch has to be a catchable DecodingError")
    func portAsNumericString() throws {
        let document = try TOMLDecoder().decode(
            SettingsDocument.self,
            from: "[connections]\ndb_host = \"h\"\ndb_port = \"5433\"\n")
        #expect(
            document.connections?.dbPort == 5433,
            "the fallback runs only if the integer attempt threw a DecodingError")
    }

    // MARK: Encoding

    @Test("a document encodes to a string and decodes back unchanged")
    func encodeRoundTrips() throws {
        struct OutRow: Encodable {
            var id: String
            var family: String
            var address: String
            var model: String
        }
        struct OutDocument: Encodable {
            var providers: [OutRow]
        }
        let decoded = try Self.makeSUT().decode(ProviderDocument.self, from: Fixture.providers)
        let out = OutDocument(
            providers: decoded.providers.map {
                OutRow(id: $0.id, family: $0.family, address: $0.address, model: $0.model)
            })
        let text = try TOMLEncoder().encodeToString(out)
        let reread = try Self.makeSUT().decode(ProviderDocument.self, from: text)
        #expect(reread.providers.map(\.id) == decoded.providers.map(\.id))
        #expect(reread.providers.map(\.address) == decoded.providers.map(\.address))
    }

    // MARK: The options the facade exposes

    @Test("the backing offers the date, key and limit options the facade has to surface")
    func facadeOptionsExist() {
        let decoder = TOMLDecoder()
        decoder.dateDecodingStrategy = .iso8601
        decoder.keyDecodingStrategy = .useDefaultKeys
        decoder.limits = .default
        let encoder = TOMLEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.keyEncodingStrategy = .useDefaultKeys
        #expect(decoder.limits.maxDepth > 0)
    }

    // MARK: Refusal

    @Test("malformed TOML is refused rather than half-decoded")
    func malformedIsRefused() {
        #expect(throws: (any Error).self) {
            try TOMLDecoder().decode(ProviderDocument.self, from: "[[providers]]\nid = \n")
        }
    }
}
