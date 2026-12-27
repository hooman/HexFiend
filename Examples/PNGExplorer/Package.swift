// swift-tools-version: 6.2
import PackageDescription

// A package of its own, so that nobody who depends on Hex Fiend gets the dependencies of an example.
let package = Package(
    name: "PNGExplorer",
    platforms: [.macOS(.v26)],
    dependencies: [
        .package(name: "HexFiend", path: "../.."),
        // Before 1.0, a new minor version may break the source.
        .package(url: "https://github.com/apple/swift-binary-parsing", .upToNextMinor(from: "0.0.4")),
    ],
    targets: [
        .target(
            name: "PNGChunks",
            dependencies: [
                .product(name: "HexFiendCore", package: "HexFiend"),
                .product(name: "BinaryParsing", package: "swift-binary-parsing"),
            ]),
        .testTarget(name: "PNGChunksTests", dependencies: ["PNGChunks"]),
    ]
)

#if os(macOS)
    package.targets.append(
        .executableTarget(
            name: "PNGExplorer",
            dependencies: ["PNGChunks", .product(name: "HexFiend", package: "HexFiend")],
            swiftSettings: [.defaultIsolation(MainActor.self)]))
#endif
