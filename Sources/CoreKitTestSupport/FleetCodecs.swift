import CoreKit

/// Registers the fleet's JSON codecs in ``Container/default``, as an app does once at launch, so a
/// test that builds a cache or calls `prettyJSON()` resolves the same slots production does.
/// Idempotent: registering again replaces the same values.
public func registerFleetCodecs() {
    CoreKitJSONCodecAssembly().assemble(container: .default, environment: .mock)
}

public extension Container {

    /// A container that already holds the fleet's JSON codecs, for a test that swaps
    /// ``Container/default``: a cache built while the swap is in place still resolves its codec, so
    /// the swap cannot fail a suite running beside it.
    static func withFleetCodecs(name: String) -> Container {
        let container = Container(name: name)
        CoreKitJSONCodecAssembly().assemble(container: container, environment: .mock)
        return container
    }
}

/// `DI.reset()` for a test, without wiping what a suite running beside it already holds.
///
/// `DI.reset()` cleans up the CURRENT default container, which a parallel suite's cache may have
/// captured; this swaps in a private container first, so the cleanup lands on that one, then leaves
/// a fresh default that already holds the fleet codecs.
public func resetDIKeepingFleetCodecs() {
    Container.default = Container(name: "isolated-reset")
    DI.reset()
    registerFleetCodecs()
}
