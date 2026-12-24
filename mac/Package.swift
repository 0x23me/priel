// swift-tools-version: 6.0
import PackageDescription

// Priel uses JuistKit; nothing depends on Priel.
//   JuistKit   juistd's socket, its status, the tunnel's counters, the switch, split DNS, subnets left out
//   Priel      the menu bar app
// Sparkle is linked as the prebuilt framework Scripts/sparkle.sh puts into .build/sparkle, not as
// a package, so that the job that signs a release builds none of its code.
let sparkle = Context.packageDirectory + "/.build/sparkle"

let package = Package(
    name: "priel",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Priel", targets: ["Priel"]),
        .library(name: "JuistKit", targets: ["JuistKit"]),
    ],
    targets: [
        .target(name: "JuistKit"),
        .executableTarget(
            name: "Priel",
            dependencies: ["JuistKit"],
            swiftSettings: [.unsafeFlags(["-F", sparkle])],
            linkerSettings: [
                .unsafeFlags(["-F", sparkle, "-framework", "Sparkle", "-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"]),
                .unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", sparkle], .when(configuration: .debug)),
            ]),
        .testTarget(name: "JuistKitTests", dependencies: ["JuistKit"], resources: [.copy("Fixtures")]),
    ],
    swiftLanguageModes: [.v5]
)
