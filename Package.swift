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
            url: "https://github.com/Mx-Iris/STUTiledLayer/releases/download/1.0.0/STUTiledLayer.xcframework.zip",
            checksum: "f9c6ac576af1dd321df5f3937bc04f49fc82d13538a9fd304df88d08f9b593db"
        ),
    ]
)
