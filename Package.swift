// swift-tools-version:5.10
// SPDX-License-Identifier: MIT
import PackageDescription

let package = Package(
    name: "SmartPaste",
    platforms: [
        .macOS(.v14),
    ],
    products: [
        .library(name: "ClipCatCore", targets: ["ClipCatCore"]),
        .executable(name: "SmartPaste", targets: ["ClipCatApp"]),
        .executable(name: "ClipCatTests", targets: ["ClipCatTests"]),
        .executable(name: "ClipCatOCRTool", targets: ["ClipCatOCRTool"]),
        .executable(name: "ClipCatTranslateTool", targets: ["ClipCatTranslateTool"]),
    ],
    targets: [
        .target(
            name: "ClipCatCore",
            path: "Sources/ClipCatCore"
        ),
        .executableTarget(
            name: "ClipCatApp",
            dependencies: ["ClipCatCore"],
            path: "Sources/ClipCatApp"
        ),
        // Helpers launched on demand so heavy frameworks (Vision, ScreenCaptureKit, SwiftUI/Translation)
        // are not loaded into the menu-bar app at idle.
        .executableTarget(
            name: "ClipCatOCRTool",
            path: "Sources/ClipCatOCRTool"
        ),
        .executableTarget(
            name: "ClipCatTranslateTool",
            path: "Sources/ClipCatTranslateTool"
        ),
        // Standalone test runner: works with Command Line Tools only (no XCTest).
        .executableTarget(
            name: "ClipCatTests",
            dependencies: ["ClipCatCore"],
            path: "Tests/ClipCatTests"
        ),
    ]
)
