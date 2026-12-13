import Foundation

// MARK: - JSONCodingError

/// A codec was asked for and none is registered under that name.
public enum JSONCodingError: Error, Equatable, CustomStringConvertible {
    case notRegistered(name: String?)

    public var description: String {
        switch self {
        case .notRegistered(let name):
            "No JSONCoding is registered\(name.map { " under '\($0)'" } ?? ""). Assemble CoreKitJSONCodecAssembly, or register the codec, at the composition root."
        }
    }
}

// MARK: - ResolvedJSONCoding

/// Why this exists beside the container: a default argument cannot call `Container.resolve`, which
/// throws, and `@Resolve` answers a miss with `fatalError`. This value defers the same `Container.resolve`
/// to first use and turns a miss into a typed error. It resolves nothing itself and registers nothing.
///
/// A ``JSONCoding`` that is the codec the DI container has registered, looked up each time it is
/// used, in the container that was the default when the value was made. It is the default argument of every initialiser that takes a codec: the caller passes
/// nothing unless it overrides, and a missing registration throws ``JSONCodingError/notRegistered(name:)``
/// at the first encode or decode instead of picking a default.
public struct ResolvedJSONCoding: JSONCoding {

    /// The registration name, or `nil` for the unnamed fleet codec.
    public let name: String?
    private let container: Container

    /// - Parameter container: the container to ask; `nil` is the ``Container/default`` of the moment the
    ///   value is made, so a later swap of the default does not change what this value resolves.
    public init(name: String? = nil, container: Container? = nil) {
        self.name = name
        self.container = container ?? .default
    }

    /// The codec registered for a flavour by ``CoreKitJSONCodecAssembly``.
    public init(flavour: JSONCodec.Flavour, container: Container? = nil) {
        self.init(name: flavour == .standard ? nil : flavour.rawValue, container: container)
    }

    public func encode(_ value: some Encodable) throws -> Data {
        try registered().encode(value)
    }

    public func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        try registered().decode(type, from: data)
    }

    private func registered() throws -> any JSONCoding {
        do {
            return try container.resolve((any JSONCoding).self, name: name)
        } catch ContainerError.notRegistered {
            AppLog.app.error("ResolvedJSONCoding: no codec \(name ?? "(unnamed)") in container '\(container.name)' (default is '\(Container.default.name)')")
            throw JSONCodingError.notRegistered(name: name)
        }
    }
}

public extension JSONCoding where Self == ResolvedJSONCoding {

    /// The codec registered for caches, under ``JSONCodec/cacheSlot``.
    static var cache: ResolvedJSONCoding { ResolvedJSONCoding(name: JSONCodec.cacheSlot) }
}
