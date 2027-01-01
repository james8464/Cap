// swift-tools-version: 5.10
import PackageDescription
import Foundation

let updates = ProcessInfo.processInfo.environment["CAP_UPDATES"] == "1"
let updater: [Target.Dependency] = updates ? [.product(name: "Sparkle", package: "Sparkle")] : []

let package = Package(
    name: "Cap",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "Cap", targets: ["CapApp"])],
    dependencies: updates ? [
        .package(url: "https://github.com/sparkle-project/Sparkle.git", exact: "2.11.2")
    ] : [],
    targets: [
        .target(name: "CapCore"),
        .target(name: "CapHID", linkerSettings: [.linkedFramework("IOKit")]),
        .executableTarget(name: "CapApp", dependencies: ["CapCore", "CapHID"] + updater,
                          swiftSettings: updates ? [.define("CAP_UPDATES")] : [],
                          linkerSettings: updates ? [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])] : []),
        .testTarget(name: "CapCoreTests", dependencies: ["CapCore"]),
        .testTarget(name: "CapAppTests", dependencies: ["CapApp", "CapCore"], resources: [.copy("Fixtures")])
    ]
)
