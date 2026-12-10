// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "TransTools",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "TransTools", targets: ["TransTools"]),
        .executable(name: "MacTools", targets: ["MacTools"]),
        .executable(name: "ShopeeHunt", targets: ["ShopeeHunt"])
    ],
    dependencies: [
        .package(url: "https://github.com/microsoft/onnxruntime-swift-package-manager.git", exact: "1.24.2")
    ],
    targets: [
        .target(
            name: "SharedCore",
            dependencies: []
        ),
        .target(
            name: "ShopeeCore",
            dependencies: [],
            path: "Packages/ShopeeCore/Sources/ShopeeCore"
        ),
        .executableTarget(
            name: "TransTools",
            dependencies: [
                "SharedCore",
                "LocalSpeechBackend",
                .product(name: "onnxruntime", package: "onnxruntime-swift-package-manager")
            ]
        ),
        .executableTarget(
            name: "MacTools",
            dependencies: [
                "SharedCore",
                // Object removal (LaMa) runs on ONNX Runtime.
                .product(name: "onnxruntime", package: "onnxruntime-swift-package-manager")
            ]
        ),
        .executableTarget(
            name: "ShopeeHunt",
            dependencies: [
                "SharedCore",
                "ShopeeCore"
            ]
        ),
        .target(
            name: "LocalSpeechBackend",
            dependencies: [
                .product(name: "onnxruntime", package: "onnxruntime-swift-package-manager")
            ],
            swiftSettings: [
                .unsafeFlags(["-Xcc", "-DACCELERATE_NEW_LAPACK=1", "-Xcc", "-DACCELERATE_LAPACK_ILP64=1"], .when(platforms: [.macOS]))
            ]
        ),
        .testTarget(
            name: "LocalTTSTests",
            dependencies: ["TransTools", "LocalSpeechBackend", "SharedCore"],
            path: "Tests/LocalTTSTests",
            exclude: ["vieneu-sdk-golden.json", "personal-voice-fbank.bin", "Fixtures/writing-samples.json"]
        ),
        .testTarget(
            name: "MacToolsTests",
            dependencies: ["MacTools", "SharedCore"],
            path: "Tests/MacToolsTests"
        ),
        .testTarget(
            name: "ShopeeHuntTests",
            dependencies: [
                "ShopeeHunt",
                "SharedCore",
                "ShopeeCore"
            ],
            path: "Tests/ShopeeHuntTests"
        )
    ]
)
