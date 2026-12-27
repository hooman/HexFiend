// swift-tools-version: 6.2
import PackageDescription

// A library, because the `main` of a fuzzer is in libFuzzer. Scripts/fuzz.sh builds this, links the two and runs them.
// A package of its own, so that nobody else has to build it.
let package = Package(
    name: "Fuzzing",
    platforms: [.macOS(.v26)],
    products: [.library(name: "Fuzz", type: .static, targets: ["Fuzz"])],
    dependencies: [.package(name: "HexFiend", path: "..")],
    targets: [
        .target(
            name: "Fuzz",
            dependencies: [
                .product(name: "HexFiendCore", package: "HexFiend"),
                .product(name: "HexFiendTemplates", package: "HexFiend"),
            ])
    ]
)
