// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Verba",
    platforms: [.macOS(.v14)],
    targets: [
        .systemLibrary(name: "CTinyASR"),
        .executableTarget(
            name: "Verba",
            dependencies: ["CTinyASR"],
            linkerSettings: [.unsafeFlags(["-Lvendor/tinyasr/target/release"]), .linkedLibrary("tinyasr")]
        ),
    ],
    swiftLanguageModes: [.v5]
)
