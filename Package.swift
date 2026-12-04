// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "Cap",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "Cap", targets: ["CapApp"])],
    targets: [
        .target(name: "CapCore"),
        .target(name: "CapHID", linkerSettings: [.linkedFramework("IOKit")]),
        .executableTarget(name: "CapApp", dependencies: ["CapCore", "CapHID"]),
        .testTarget(name: "CapCoreTests", dependencies: ["CapCore"]),
        .testTarget(name: "CapAppTests", dependencies: ["CapApp", "CapCore"], resources: [.copy("Fixtures")])
    ]
)
