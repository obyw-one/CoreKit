// swift-tools-version: 6.2

import PackageDescription

/// Swift 6.2's approachable concurrency, on every target of this package.
///
/// - `NonisolatedNonsendingByDefault` (SE-0461): a plain `nonisolated async` function runs on the
///   caller's actor instead of hopping to the global pool, so work that must leave the caller's
///   actor (network, decoding, file, CPU) is marked `@concurrent`.
/// - `InferIsolatedConformances` (SE-0470): a conformance declared by an isolated type is inferred
///   isolated to that actor, which removes the need for a `nonisolated` witness or an
///   `@unchecked Sendable` escape.
///
/// The Swift 6 language mode is declared even though a 6.x tools version implies it. This does not
/// touch `platforms:`: a tools version is a compiler requirement, the deployment floors are an OS
/// reachability decision.
let approachableConcurrency: [SwiftSetting] = [
    .swiftLanguageMode(.v6),
    .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
    .enableUpcomingFeature("InferIsolatedConformances"),
]

let package = Package(
    name: "CoreKit",
    platforms: [
        .iOS(.v17),
        .macOS(.v14),
        // tvOS was never declared. An undeclared platform builds at SwiftPM's
        // oldest supported version for it, so `AnimatedTabView` — which uses the
        // tvOS-18-only Tab DSL (`Tab`, `TabContent`, `TabContentBuilder`) behind
        // an `@available(iOS 18.0, *)` whose `*` fallback means "any" on tvOS —
        // failed to compile for every tvOS consumer.
        //
        // A consuming app CANNOT fix this: SwiftPM builds a dependency at the
        // dependency's own floor, not the app's. BrainyTube set tvOS 18.0 in
        // both project.yml and Package.swift and still failed, because the floor
        // that matters is this one.
        //
        // Apple TV 4K 3rd gen ships tvOS 26+, so 18.0 costs no reachability.
        .tvOS(.v18),
        // visionOS: what works on iOS works on visionOS. 1.0 is the visionOS release that matches
        // iOS 17, the iOS floor above.
        .visionOS(.v1),
    ],
    products: [
        .library(
            name: "CoreKit",
            targets: ["CoreKit"]
        ),
        // Apple-only UI surface (Coordinator, View+Extensions, AnimatedTabView,
        // NetworkStatus). The `CoreKit` product above is SwiftUI/Combine/Network
        // free so it builds on Linux; apps import `CoreKit` + `CoreKitUI`, the
        // backend imports `CoreKit` only. Every CoreKitUI source is wrapped in
        // `#if canImport(SwiftUI)`, so the module is empty (not half-typed) off Apple.
        .library(
            name: "CoreKitUI",
            targets: ["CoreKitUI"]
        ),
        // Apple-only Keychain + auth-token persistence, absorbed from the
        // standalone SecurityKit. Security.framework does not exist on Linux, so
        // this is its own product: the `CoreKit` product stays Linux-clean and
        // the backend never links it. Every source is wrapped in
        // `#if canImport(Security)`, so the module is empty off Apple.
        .library(
            name: "CoreKitSecurity",
            targets: ["CoreKitSecurity"]
        ),
        // Test-only helpers every consumer's ratchet stands on
        // (BR-CKT-03). Split product so app targets can depend on
        // `CoreKit` without pulling test scaffolding.
        .library(
            name: "CoreKitTestSupport",
            targets: ["CoreKitTestSupport"]
        ),
    ],
    dependencies: [
        // swift-crypto — Apple's cross-platform crypto (re-exports CryptoKit
        // impls on Darwin, pure-Swift on Linux). ONE fleet dep for hashing,
        // per [[spm-primitive-reuse-is-mandatory-not-a-question]]: plugins
        // consume CoreKit.ContentHash, never CryptoKit directly.
        .package(url: "https://github.com/apple/swift-crypto.git", from: "4.5.2"),
        // swift-log — the `SwiftLogLogger` implementation of `LoggingProviding`,
        // on every target (spec c8fa126c BR-L-09).
        .package(url: "https://github.com/apple/swift-log.git", from: "1.5.0"),
        .package(url: "https://github.com/mattt/swift-toml.git", from: "2.3.1"),
    ],
    targets: [
        .target(
            name: "CoreKit",
            dependencies: [
                .product(name: "Crypto", package: "swift-crypto"),
                .product(name: "TOML", package: "swift-toml"),
                // Spec c8fa126c BR-L-02/BR-L-09: UNCONDITIONAL. It was
                // conditioned on non-Apple platforms while `AppLog` was a
                // per-platform typealias; now that `SwiftLogLogger` is a
                // declared implementation of a portable protocol, the
                // dependency has to exist on every target or the capability
                // would be absent on Apple — which is the "import gated away
                // from a caller" this spec is named after. swift-log is pure
                // Swift with no system dependency, and a host that wants one
                // log pipeline across macOS and Linux can now register it on
                // both.
                .product(name: "Logging", package: "swift-log"),
            ],
            swiftSettings: approachableConcurrency
        ),
        .target(
            name: "CoreKitUI",
            dependencies: ["CoreKit"],
            swiftSettings: approachableConcurrency
        ),
        .target(
            name: "CoreKitSecurity",
            dependencies: ["CoreKit"],
            swiftSettings: approachableConcurrency
        ),
        .target(
            name: "CoreKitTestSupport",
            dependencies: ["CoreKit"],
            swiftSettings: approachableConcurrency
        ),
        .testTarget(
            name: "CoreKitTests",
            dependencies: ["CoreKit", "CoreKitTestSupport"],
            // Paths/Fixtures stays excluded: the counted-depth ratchet baseline there is read by path on purpose.
            exclude: ["Paths/Fixtures"],
            // Wire fixtures are declared resources: a moved or renamed file is a build error, and
            // `FixtureFile` reads them through `Bundle.module`, not a path into the checkout.
            resources: [.process("Fixtures")],
            swiftSettings: approachableConcurrency
        ),
        .testTarget(
            name: "CoreKitTOMLTests",
            dependencies: [
                "CoreKit",
                .product(name: "TOML", package: "swift-toml"),
            ],
            swiftSettings: approachableConcurrency
        ),
        .testTarget(
            name: "CoreKitSyncTests",
            dependencies: ["CoreKit", "CoreKitTestSupport"],
            swiftSettings: approachableConcurrency
        ),
        .testTarget(
            name: "CoreKitSecurityTests",
            dependencies: ["CoreKitSecurity", "CoreKit", "CoreKitTestSupport"],
            swiftSettings: approachableConcurrency
        ),
        .testTarget(
            name: "CoreKitUITests",
            dependencies: ["CoreKitUI", "CoreKit"],
            swiftSettings: approachableConcurrency
        ),
    ]
)
