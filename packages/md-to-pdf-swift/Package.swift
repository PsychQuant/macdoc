// swift-tools-version: 5.9
import PackageDescription

// Two modules (#305):
//   PagedLayout — a layout engine. Styled text in; pages, positions and drawing out.
//                 It knows nothing about Markdown and has no package dependency.
//   MDToPDF     — GitHub Flavored Markdown → styled text + source map → PDF.
let package = Package(
    name: "MDToPDF",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "PagedLayout", targets: ["PagedLayout"]),
        .library(name: "MDToPDF", targets: ["MDToPDF"]),
    ],
    dependencies: [
        .package(url: "https://github.com/apple/swift-markdown.git", from: "0.8.0"),
    ],
    targets: [
        .target(name: "PagedLayout"),
        .target(
            name: "MDToPDF",
            dependencies: [
                "PagedLayout",
                .product(name: "Markdown", package: "swift-markdown"),
            ]
        ),
        .testTarget(
            name: "PagedLayoutTests",
            dependencies: ["PagedLayout"]
        ),
        .testTarget(
            name: "MDToPDFTests",
            dependencies: ["MDToPDF", "PagedLayout"],
            resources: [.copy("Fixtures")]
        ),
    ]
)
