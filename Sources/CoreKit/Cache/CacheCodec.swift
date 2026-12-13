import Foundation

// MARK: - CacheCodec

/// The cache's ``JSONCoding``: its date, formatting and key-order choices for the `.raw` envelope.
///
/// A cache takes any ``JSONCoding``; this is the implementation it uses unless one is injected or
/// registered under ``registrationName``. It is not a second codec vocabulary: it only answers
/// `encode` and `decode`.
///
/// `.container` deliberately ignores this — its on-disk shape is the
/// historical envelope and changing its byte format would invalidate every
/// existing cache. `.raw` files are the ones with human contracts
/// (`cat`/`jq`/diff), so date representation and formatting are theirs to
/// choose. `.rawString` bypasses JSON entirely.
public struct CacheCodec: JSONCoding, Equatable {
    public enum DateStrategy: Sendable, Equatable {
        /// Foundation default (numeric `timeIntervalSinceReferenceDate`).
        case deferredToDate
        /// ISO-8601 strings — the human-readable/`jq`-friendly form.
        case iso8601
    }

    public var dates: DateStrategy
    public var prettyPrinted: Bool
    public var sortedKeys: Bool

    public init(dates: DateStrategy = .deferredToDate, prettyPrinted: Bool = false, sortedKeys: Bool = false) {
        self.dates = dates
        self.prettyPrinted = prettyPrinted
        self.sortedKeys = sortedKeys
    }

    /// Historical `.raw` behavior — bare coders. The default.
    public static let `default` = CacheCodec()

    /// ISO-8601 dates + pretty-printed + sorted keys — the `cat`/`jq`-able
    /// shape typed file stores want (shikki `.shikki-unit.json` contract).
    public static let humanReadable = CacheCodec(dates: .iso8601, prettyPrinted: true, sortedKeys: true)

    nonisolated public func encode(_ value: some Encodable) throws -> Data {
        try makeEncoder().encode(value)
    }

    nonisolated public func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        try makeDecoder().decode(type, from: data)
    }

    nonisolated private func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        if case .iso8601 = dates { encoder.dateEncodingStrategy = .iso8601 }
        var formatting: JSONEncoder.OutputFormatting = []
        if prettyPrinted { formatting.insert(.prettyPrinted) }
        if sortedKeys { formatting.insert(.sortedKeys) }
        encoder.outputFormatting = formatting
        return encoder
    }

    nonisolated private func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        if case .iso8601 = dates { decoder.dateDecodingStrategy = .iso8601 }
        return decoder
    }
}

// MARK: - Resolution

/// A cache was asked for its codec and none is registered.
public enum CacheCodecError: Error, Equatable, CustomStringConvertible {
    case notRegistered(name: String)

    public var description: String {
        switch self {
        case .notRegistered(let name):
            "No JSONCoding is registered under '\(name)'. Assemble CoreKitJSONCodecAssembly, or register the cache's codec under that name, before using a .raw cache."
        }
    }
}

public extension CacheCodec {

    /// The name the cache's codec is registered under in the DI container, next to the unnamed
    /// fleet codec. ``CoreKitJSONCodecAssembly`` registers ``default`` there.
    static let registrationName = "cache"

    /// The codec registered under ``registrationName``. A missing registration throws
    /// ``CacheCodecError/notRegistered(name:)``; there is no fallback.
    static func resolve(in container: Container = .default) throws -> any JSONCoding {
        do {
            return try container.resolve((any JSONCoding).self, name: registrationName)
        } catch ContainerError.notRegistered {
            throw CacheCodecError.notRegistered(name: registrationName)
        }
    }
}

public extension JSONCoding where Self == CacheCodec {

    /// `codec: .humanReadable` at a call site that takes any ``JSONCoding``.
    static var humanReadable: CacheCodec { CacheCodec.humanReadable }

    /// `codec: .default` at a call site that takes any ``JSONCoding``.
    static var `default`: CacheCodec { CacheCodec.default }
}
