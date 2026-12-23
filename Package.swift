// swift-tools-version:6.2
import PackageDescription

let strict: [SwiftSetting] = [.treatAllWarnings(as: .error)]

let package = Package(
    name: "Printshop",
    platforms: [.macOS(.v26)],
    targets: [
        .target(name: "PrintshopKit", swiftSettings: strict),
        .executableTarget(name: "PrintshopApp", dependencies: ["PrintshopKit"], swiftSettings: strict),
        .executableTarget(name: "printshop-tool", dependencies: ["PrintshopKit"], swiftSettings: strict),
        .testTarget(name: "PrintshopKitTests", dependencies: ["PrintshopKit"], swiftSettings: strict),
    ]
)
