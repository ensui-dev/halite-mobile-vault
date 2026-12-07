// swift-tools-version:5.9
// Halite Vault's app logic for iOS, without UI, so `swift test` covers it on a Mac: the setup
// key, the countdown, and (later) the app model over the Rust core. The core comes from
// ../.core (ios/scripts/fetch-core.sh).
import PackageDescription

let package = Package(
    name: "VaultModel",
    platforms: [.iOS("26.0"), .macOS(.v14)],
    products: [.library(name: "VaultModel", targets: ["VaultModel"])],
    dependencies: [.package(path: "../.core/src/apple")],
    targets: [
        .target(name: "VaultModel", dependencies: [
            .product(name: "HaliteCore", package: "apple"),
            .product(name: "HaliteUI", package: "apple"),
        ]),
        .testTarget(name: "VaultModelTests", dependencies: ["VaultModel"]),
    ]
)
