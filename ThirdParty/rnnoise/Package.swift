// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "RNNoise",
    products: [
        .library(name: "RNNoise", targets: ["RNNoise"]),
    ],
    targets: [
        .target(
            name: "RNNoise",
            path: "src",
            publicHeadersPath: "include",
            cSettings: [
                .headerSearchPath("include"),
                .define("HAVE_CONFIG_H", to: "1"),
                .define("RNNOISE_BUILD", to: "1"),
            ]
        ),
    ]
)
