// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "MacVitals",
    platforms: [.macOS(.v14)],
    targets: [.executableTarget(name: "MacVitals")]
)
