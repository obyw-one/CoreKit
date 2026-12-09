import Foundation

// MARK: - CacheCodec

/// JSON codec configuration for the `.raw` envelope.
///
/// `.container` deliberately ignores this — its on-disk shape is the
/// historical envelope and changing its byte format would invalidate every
/// existing cache. `.raw` files are the ones with human contracts
/// (`cat`/`jq`/diff), so date representation and formatting are theirs to
/// choose. `.rawString` bypasses JSON entirely.
public struct CacheCodec: Sendable, Equatable {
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

    nonisolated func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        if case .iso8601 = dates { encoder.dateEncodingStrategy = .iso8601 }
        var formatting: JSONEncoder.OutputFormatting = []
        if prettyPrinted { formatting.insert(.prettyPrinted) }
        if sortedKeys { formatting.insert(.sortedKeys) }
        encoder.outputFormatting = formatting
        return encoder
    }

    nonisolated func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        if case .iso8601 = dates { decoder.dateDecodingStrategy = .iso8601 }
        return decoder
    }
}
