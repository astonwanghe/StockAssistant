// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "StockAssistant",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "StockAssistantCore", targets: ["StockAssistantCore"]),
        .executable(name: "StockAssistant", targets: ["StockAssistant"]),
        .executable(name: "StockAssistantChecks", targets: ["StockAssistantChecks"])
    ],
    targets: [
        .target(name: "StockAssistantCore"),
        .executableTarget(name: "StockAssistant", dependencies: ["StockAssistantCore"]),
        .executableTarget(name: "StockAssistantChecks", dependencies: ["StockAssistantCore"])
    ]
)
