// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "ECAudio29",
    platforms: [.macOS(.v12)],
    products: [
        .executable(name: "ECAudio29", targets: ["ECAudio29"])
    ],
    targets: [
        .executableTarget(
            name: "ECAudio29",
            path: "Sources/ECAudio29",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("WebKit")
            ]
        )
    ]
)
