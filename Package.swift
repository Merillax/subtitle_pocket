// swift-tools-version: 5.9
import PackageDescription
var products: [Product] = [.library(name: "SubtitleCore", targets: ["SubtitleCore"])]
var targets: [Target] = [.target(name: "SubtitleCore"), .testTarget(name: "SubtitleCoreTests", dependencies: ["SubtitleCore"])]
#if os(macOS)
products.append(.executable(name: "SubtitlePocket", targets: ["SubtitlePocket"]))
targets.append(.executableTarget(name: "SubtitlePocket", dependencies: ["SubtitleCore"]))
#endif
let package = Package(name: "SubtitlePocket", platforms: [.macOS(.v14)], products: products, targets: targets)
