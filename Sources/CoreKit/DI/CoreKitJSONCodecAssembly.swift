import Foundation

/// Registers the ``JSONCoding`` slots: the fleet codec (unnamed), one named slot per
/// ``JSONCodec/Flavour``, and the cache's codec under ``JSONCodec/cacheSlot``, which is the ``JSONCodec/Flavour/numericDates`` codec.
///
/// The same registrations in `.production` and `.mock`: a codec is pure (no I/O, no clock), so a mock
/// would only be a second configuration for a test to drift from. A test that needs to observe
/// encoding registers its own spy.
///
/// A consumer that resolves a slot without registering the assembly gets
/// ``JSONCodingError/notRegistered(name:)``, a named failure at the composition root.
///
/// ```swift
/// let container = DI.configure(for: .production, assemblies: [
///     CoreKitJSONCodecAssembly(),
/// ])
/// ```
public struct CoreKitJSONCodecAssembly: DIAssembly {

    public init() {}

    public func assemble(container: Container, environment: DIEnvironment) {
        container.register((any JSONCoding).self) { _ in JSONCodec() }
        for flavour in JSONCodec.Flavour.allCases where flavour != .standard {
            container.register((any JSONCoding).self, name: flavour.rawValue) { _ in JSONCodec(flavour: flavour) }
        }
        container.register((any JSONCoding).self, name: JSONCodec.cacheSlot) { _ in JSONCodec(flavour: .numericDates) }
    }
}
