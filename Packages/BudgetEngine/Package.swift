// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "BudgetEngine",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "BudgetEngine", targets: ["BudgetEngine"])],
    targets: [
        .target(name: "BudgetEngine"),
        .testTarget(name: "BudgetEngineTests", dependencies: ["BudgetEngine"])
    ]
)
