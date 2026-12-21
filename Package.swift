// swift-tools-version: 6.0
import PackageDescription

let package = Package(
  name: "DanishElectricityPrice",
  platforms: [.iOS(.v17), .macOS(.v14)],
  products: [.library(name: "DanishElectricityPrice", targets: ["DanishElectricityPrice"])],
  targets: [
    .target(name: "DanishElectricityPrice", resources: [.copy("Resources/grid-tariffs-snapshot.json")]),
    // Rebuilds the bundled tariff snapshot from a raw DatahubPricelist response.
    .executableTarget(name: "tariff-snapshot", dependencies: ["DanishElectricityPrice"]),
    // The example in README.md, so CI compiles and runs it.
    .executableTarget(name: "full-price-example", dependencies: ["DanishElectricityPrice"]),
    .testTarget(
      name: "DanishElectricityPriceTests", dependencies: ["DanishElectricityPrice"], resources: [.copy("Fixtures")]),
  ]
)
