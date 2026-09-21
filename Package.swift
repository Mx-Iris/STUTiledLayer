// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "STUTiledLayer",
    platforms: [
        .iOS(.v13),
        .macCatalyst(.v13),
        .macOS(.v10_15),
    ],
    products: [
        .library(
            name: "STUTiledLayer",
            targets: ["STUTiledLayer"]
        ),
    ],
    targets: [
        .binaryTarget(
            name: "STUTiledLayer",
            url: "https://github.com/Mx-Iris/STUTiledLayer/releases/download/1.1.1/STUTiledLayer.xcframework.zip",
            checksum: "ad21073b27f94c92597037de0da54ef9770318f322a06c32d72e2e47800644ed"
        ),
    ]
)
