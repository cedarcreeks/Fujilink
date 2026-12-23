// swift-tools-version: 6.0
// Fujilink, by CedarLabs: copies photos from a Fujifilm X camera to a Mac over the camera's own Wi-Fi.
// It only reads: see Sources/FujilinkKit/Orders.swift for the closed list of what it can say to a camera.
// Builds with the Command Line Tools alone (no Xcode): `bash scripts/verify.sh`, `bash scripts/package.sh`.
import PackageDescription

let package = Package(
    name: "Fujilink",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "FujilinkKit", targets: ["FujilinkKit"]),
        // the window as a view another app can host
        .library(name: "FujilinkUI", targets: ["FujilinkUI"]),
        .executable(name: "Fujilink", targets: ["Fujilink"]),
        // macOS disks ignore case: a binary called "fujilink" would be the app's "Fujilink"
        .executable(name: "fujilink-cli", targets: ["FujilinkCLI"]),
    ],
    targets: [
        .target(name: "FujilinkKit"),
        .target(name: "FujilinkUI", dependencies: ["FujilinkKit"]),
        .executableTarget(name: "Fujilink", dependencies: ["FujilinkKit", "FujilinkUI"]),
        .executableTarget(name: "FujilinkCLI", dependencies: ["FujilinkKit"]),
        .executableTarget(name: "FujilinkChecks", dependencies: ["FujilinkKit", "FujilinkUI"]),
    ],
    swiftLanguageModes: [.v5]
)
