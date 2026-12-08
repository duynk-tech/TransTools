// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "ShopeeCore",
    platforms: [.macOS(.v14), .iOS(.v17)],
    products: [
        .library(name: "ShopeeCore", targets: ["ShopeeCore"])
    ],
    targets: [
        .target(
            name: "ShopeeCore",
            dependencies: []
        ),
        .testTarget(
            name: "ShopeeCoreTests",
            dependencies: ["ShopeeCore"]
        )
    ]
)
