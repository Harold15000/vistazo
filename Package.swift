// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "Vistazo",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "Vistazo",
            path: "Sources/Vistazo",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("Carbon"),
                .linkedFramework("ScreenCaptureKit"),
                .linkedFramework("Vision"),
                .linkedFramework("PDFKit"),
            ]
        )
    ]
)
