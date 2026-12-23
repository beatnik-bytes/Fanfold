// swift-tools-version:6.2
import PackageDescription

let strict: [SwiftSetting] = [.treatAllWarnings(as: .error)]

let package = Package(
    name: "Fanfold",
    platforms: [.macOS(.v26)],
    targets: [
        .target(name: "FanfoldKit", swiftSettings: strict),
        .executableTarget(name: "FanfoldApp", dependencies: ["FanfoldKit"], swiftSettings: strict),
        .executableTarget(name: "fanfold-tool", dependencies: ["FanfoldKit"], swiftSettings: strict),
        .testTarget(name: "FanfoldKitTests", dependencies: ["FanfoldKit"], swiftSettings: strict),
        .testTarget(name: "FanfoldAppTests", dependencies: ["FanfoldApp", "FanfoldKit"], swiftSettings: strict),
    ]
)
