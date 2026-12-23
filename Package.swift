// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "CodexFocusBar",
    platforms: [.macOS("26.0")],
    targets: [
        .executableTarget(name: "CodexFocus", path: "Sources"),
        .executableTarget(name: "focusbar", path: "Helper")
    ],
    swiftLanguageModes: [.v5]
)
