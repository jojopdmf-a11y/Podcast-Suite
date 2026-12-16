// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PodLounge",
    platforms: [
        .macOS(.v14),
    ],
    products: [
        .library(name: "PodLoungeCore", targets: ["PodLoungeCore"]),
        .executable(name: "PodLounge", targets: ["PodLounge"]),
    ],
    dependencies: [
        // The package lives in LilLeveler/app. Depending on that folder directly
        // would name it "app", which collides with this package. The symlink
        // gives it its own name.
        .package(path: "../../LilLeveler/LilLevelerKit"),
        .package(path: "../../Podcast Stripper/PodStripperKit"),
        .package(path: "../../FixerMixer/PodProducerKit"),
        .package(path: "../../ThirdParty/rnnoise"),
    ],
    targets: [
        .target(
            name: "PodLoungeCore",
            dependencies: [
                .product(name: "RNNoise", package: "RNNoise"),
            ],
            path: "Sources/PodLoungeCore"
        ),
        .executableTarget(
            name: "PodLounge",
            dependencies: [
                "PodLoungeCore",
                .product(name: "LilLevelerKit", package: "LilLevelerKit"),
                .product(name: "PodStripperKit", package: "PodStripperKit"),
                .product(name: "PodProducerKit", package: "PodProducerKit"),
            ],
            path: "Sources/PodLounge",
            resources: [
                .process("Resources"),
            ]
        ),
        .testTarget(
            name: "PodLoungeTests",
            dependencies: [
                "PodLoungeCore",
                // TheCut's transport types live on the app target. Kits cannot see them.
                "PodLounge",
                .product(name: "LilLevelerKit", package: "LilLevelerKit"),
                .product(name: "PodProducerKit", package: "PodProducerKit"),
                .product(name: "PodStripperKit", package: "PodStripperKit"),
            ],
            path: "Tests/PodLoungeTests"
        ),
    ]
)
