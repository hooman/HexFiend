// swift-tools-version: 6.2
import PackageDescription

// No dependencies, on purpose: an embedded hex view should not decide anything about its host's dependency graph
// (docs/decisions/0009-no-dependencies.md).

/// Settings every target shares. Warnings are errors only in CI: Xcode silences those of packages, and the two do not mix.
let modernSwift: [SwiftSetting] = [
    // The features that become defaults in the Swift 7 language mode, listed one by one because the contents of the
    // `ApproachableConcurrency` bundle vary between toolchains.
    .enableUpcomingFeature("ExistentialAny"),
    .enableUpcomingFeature("InternalImportsByDefault"),
    .enableUpcomingFeature("MemberImportVisibility"),
    .enableUpcomingFeature("InferIsolatedConformances"),
    .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
    .enableUpcomingFeature("ImmutableWeakCaptures"),
]

// TODO: When we require Swift 6.4, remove the five `unsafe` that it calls unnecessary, around `withUnsafeBytes` and
// `mutableBytes`. Swift 6.3 warns if they are missing, 6.4 if they are there, and the ones inside stay either way.

/// Settings for the engine: nothing is tied to the main actor, and every unsafe construct is marked `unsafe`.
let engine = modernSwift + [.defaultIsolation(nil), .strictMemorySafety()]

/// Settings for user interface code, which lives on the main actor unless it says otherwise.
let interface = modernSwift + [.defaultIsolation(MainActor.self)]

let package = Package(
    name: "HexFiend",
    defaultLocalization: "en",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "HexFiendCore", targets: ["HexFiendCore"]),
        .library(name: "HexFiendTemplates", targets: ["HexFiendTemplates"]),
        // For the app in this repository, which Xcode only lets use products. It may change at any time.
        .library(name: "HexFiendModels", targets: ["HexFiendModels"]),
        .executable(name: "hexf", targets: ["hexf"]),
    ],
    targets: [
        .target(name: "HexFiendDomain", swiftSettings: engine),
        .target(name: "HexFiendCore", dependencies: ["HexFiendDomain"], swiftSettings: engine),
        .target(name: "HexFiendTemplates", dependencies: ["HexFiendCore"], swiftSettings: engine),
        .target(name: "HexFiendModels", dependencies: ["HexFiendCore"], swiftSettings: interface),
        .executableTarget(name: "hexf", dependencies: ["HexFiendCore", "HexFiendTemplates"], swiftSettings: engine),
        .target(
            name: "TestSupport", dependencies: ["HexFiendCore"], path: "Tests/TestSupport", swiftSettings: modernSwift),
        .testTarget(name: "HexFiendDomainTests", dependencies: ["HexFiendDomain"], swiftSettings: modernSwift),
        .testTarget(
            name: "HexFiendCoreTests", dependencies: ["HexFiendCore", "TestSupport"], swiftSettings: modernSwift),
        .testTarget(
            name: "HexFiendTemplatesTests", dependencies: ["HexFiendTemplates", "HexFiendCore", "TestSupport"],
            resources: [.copy("Conformance")],
            swiftSettings: modernSwift),
        .testTarget(
            name: "HexFiendModelsTests", dependencies: ["HexFiendModels", "HexFiendCore", "TestSupport"],
            swiftSettings: interface),
        .testTarget(name: "hexfTests", dependencies: ["hexf"], swiftSettings: modernSwift),
    ]
)

// The view needs AppKit. Everything above also builds and is tested on Linux, which keeps the engine honest about not
// depending on it.
#if os(macOS)
    package.products.append(.library(name: "HexFiend", targets: ["HexFiend"]))
    package.targets += [
        .target(
            name: "HexFiend", dependencies: ["HexFiendCore", "HexFiendDomain"],
            resources: [.process("Localizable.xcstrings")],
            swiftSettings: interface),
        .testTarget(
            name: "HexFiendTests", dependencies: ["HexFiend", "HexFiendCore", "HexFiendDomain", "TestSupport"],
            swiftSettings: interface),
    ]
#endif
