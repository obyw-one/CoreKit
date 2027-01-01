import Foundation

/// Registers the ``TOMLCoding`` slot: the fleet codec, unnamed.
///
/// The same registration in `.production` and `.mock`: a codec is pure (no I/O, no clock), so a mock
/// would only be a second configuration for a test to drift from. A test that needs to observe
/// encoding registers its own spy.
///
/// A consumer that resolves the slot without registering the assembly gets
/// ``TOMLCodingError/notRegistered(name:)``, a named failure at the composition root.
///
/// There is no flavour here, unlike ``CoreKitJSONCodecAssembly``: TOML has one
/// on-disk shape in this fleet, so a second slot would be a choice nobody makes.
///
/// ```swift
/// let container = DI.configure(for: .production, assemblies: [
///     CoreKitTOMLCodecAssembly(),
/// ])
/// ```
public struct CoreKitTOMLCodecAssembly: DIAssembly {

    public init() {}

    public func assemble(container: Container, environment: DIEnvironment) {
        container.register((any TOMLCoding).self) { _ in TOMLCoder() }
    }
}
