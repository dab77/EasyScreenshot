// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "EasyScreenshot",
    defaultLocalization: "en",
    platforms: [.macOS("15.0")],
    targets: [
        .executableTarget(
            name: "EasyScreenshot", path: ".",
            exclude: ["Info.plist", "EasyScreenshot.png"],
            sources: ["Sources"], resources: [.process("Resources")]
        )
    ]
)
