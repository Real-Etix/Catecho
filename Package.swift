// swift-tools-version: 5.9
import PackageDescription
let package = Package(name: "LittleRadio", platforms: [.macOS(.v14)],
    products: [.executable(name: "LittleRadio", targets: ["LittleRadio"])], targets: [
        .target(name: "CZstd", path: "Vendor/Zstd", sources: ["zstddeclib.c"], publicHeadersPath: "include"),
        .target(name: "ZIPFoundation", path: "Vendor/ZIPFoundation", exclude: ["Sources/CZLib", "UPSTREAM.md", "original-sha256.json"], sources: ["Sources/ZIPFoundation"], resources: [.copy("LICENSE"), .copy("Sources/ZIPFoundation/Resources/PrivacyInfo.xcprivacy")]),
        .executableTarget(name: "LittleRadio", dependencies: ["CZstd", "ZIPFoundation"], path: "Sources")
    ])
