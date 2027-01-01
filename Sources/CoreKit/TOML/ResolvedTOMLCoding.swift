import Foundation

// MARK: - ResolvedTOMLCoding

/// Why this exists beside the container: a default argument cannot call `Container.resolve`, which
/// throws, and `@Resolve` answers a miss with `fatalError`. This value defers the same `Container.resolve`
/// to first use and turns a miss into a typed error. It resolves nothing itself and registers nothing.
///
/// A ``TOMLCoding`` that is the codec the DI container has registered, looked up each time it is
/// used, in the container that was the default when the value was made. It is the default argument
/// of every initialiser that takes a codec: the caller passes nothing unless it overrides, and a
/// missing registration throws ``TOMLCodingError/notRegistered(name:)`` at the first encode or
/// decode instead of picking a default.
///
/// This mirrors ``ResolvedJSONCoding`` deliberately, including the refusal to fall back: a silent
/// default is how two codecs end up configured differently in one process, which is the failure the
/// registration exists to prevent.
public struct ResolvedTOMLCoding: TOMLCoding {

    /// The registration name, or `nil` for the unnamed fleet codec.
    public let name: String?
    private let container: Container

    /// - Parameter container: the container to ask; `nil` is the ``Container/default`` of the moment
    ///   the value is made, so a later swap of the default does not change what this value resolves.
    public init(name: String? = nil, container: Container? = nil) {
        self.name = name
        self.container = container ?? .default
    }

    public func decode<T: Decodable>(
        _ type: T.Type,
        from text: String,
        userInfo: [CodingUserInfoKey: any Sendable]
    ) throws -> T {
        try registered().decode(type, from: text, userInfo: userInfo)
    }

    public func encode(_ value: some Encodable) throws -> String {
        try registered().encode(value)
    }

    private func registered() throws -> any TOMLCoding {
        do {
            return try container.resolve((any TOMLCoding).self, name: name)
        } catch ContainerError.notRegistered {
            AppLog.app.error(
                "ResolvedTOMLCoding: no codec \(name ?? "(unnamed)") in container '\(container.name)' (default is '\(Container.default.name)')"
            )
            throw TOMLCodingError.notRegistered(name: name)
        }
    }
}

public extension TOMLCoding where Self == ResolvedTOMLCoding {

    /// The codec the container has registered, resolved at first use.
    ///
    /// The default argument of an initialiser that takes a codec:
    ///
    /// ```swift
    /// init(codec: any TOMLCoding = .resolved) { self.codec = codec }
    /// ```
    static var resolved: ResolvedTOMLCoding { ResolvedTOMLCoding() }
}
