// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "VoiceScopeCore",
    platforms: [.macOS(.v14), .iOS(.v18)],
    products: [.library(name: "VoiceScopeCore", targets: ["VoiceScopeCore"])],
    targets: [
        .target(name: "VoiceScopeCore"),
        .testTarget(name: "VoiceScopeCoreTests", dependencies: ["VoiceScopeCore"])
    ]
)
