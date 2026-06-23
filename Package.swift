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
            url: "https://github.com/Mx-Iris/STUTiledLayer/releases/download/1.1.0/STUTiledLayer.xcframework.zip",
            checksum: "c56dd7bd5da1c105d329d81da333dcfdf91255356da865c1c8936ea804f0cd4c"
        ),
    ]
)
