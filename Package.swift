// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Levispr",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "LevisprCore", targets: ["LevisprCore"]),
        .executable(name: "Levispr", targets: ["LevisprApp"])
    ],
    dependencies: [
        .package(url: "https://github.com/groue/GRDB.swift.git", from: "7.0.0")
    ],
    targets: [
        .target(
            name: "LevisprCore",
            dependencies: [
                .product(name: "GRDB", package: "GRDB.swift")
            ],
            path: "Sources/LevisprCore"
        ),
        .executableTarget(
            name: "LevisprApp",
            dependencies: ["LevisprCore"],
            path: "Sources/LevisprApp"
        ),
        .testTarget(
            name: "LevisprCoreTests",
            dependencies: ["LevisprCore"],
            path: "Tests/LevisprCoreTests",
            swiftSettings: [
                .unsafeFlags([
                    "-F", "/Library/Developer/CommandLineTools/Library/Developer/Frameworks"
                ], .when(platforms: [.macOS]))
            ],
            linkerSettings: [
                .unsafeFlags([
                    "-F", "/Library/Developer/CommandLineTools/Library/Developer/Frameworks",
                    "-Xlinker", "-rpath", "-Xlinker", "/Library/Developer/CommandLineTools/Library/Developer/Frameworks",
                    "-Xlinker", "-rpath", "-Xlinker", "/Library/Developer/CommandLineTools/Library/Developer/usr/lib"
                ], .when(platforms: [.macOS]))
            ]
        )
    ]
)
