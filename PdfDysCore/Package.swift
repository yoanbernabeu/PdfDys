// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "PdfDysCore",
    platforms: [.macOS(.v14)],
    products: [.library(name: "PdfDysCore", targets: ["PdfDysCore"])],
    targets: [
        .target(name: "PdfDysCore"),
        .testTarget(name: "PdfDysCoreTests", dependencies: ["PdfDysCore"]),
    ]
)
