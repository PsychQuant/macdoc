// swift-tools-version: 5.9
//
// docx-workflow-swift v0.1.0 — Layer 3 manifest-driven docx-edit library
// on top of word-builder-swift v1.0.0.
// See openspec/changes/macdoc-docx-workflow-cli/ for the design.

import PackageDescription

let package = Package(
    name: "DocxWorkflowLib",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "DocxWorkflowLib", targets: ["DocxWorkflowLib"]),
        .library(name: "DocxSchema", targets: ["DocxSchema"]),
    ],
    dependencies: [
        // Version range, not `branch:` — the "v1.0.0 policy" this used to cite
        // was itself the defect (macdoc#184): a branch requirement freezes the
        // resolved revision and overrides the graph's version ranges, and
        // copying it here is how the anti-pattern propagated one level up.
        .package(url: "https://github.com/PsychQuant/word-builder-swift.git", from: "1.0.2"),
        // Direct floor for the OOXMLEdit API this library calls (macdoc#251):
        // insertParagraph / insertParagraphBefore gained `inheritAnchorFormat`
        // in 3.20.0. word-builder-swift only requires `from: "3.7.0"`, so
        // relying on it transitively would let a standalone build resolve an
        // ooxml-swift that lacks the parameter.
        .package(url: "https://github.com/PsychQuant/ooxml-swift.git", from: "3.20.0"),
        .package(url: "https://github.com/weichsel/ZIPFoundation.git", from: "0.9.20"),
    ],
    targets: [
        .target(
            name: "DocxWorkflowLib",
            dependencies: [
                .product(name: "WordBuilderSwift", package: "word-builder-swift"),
                .product(name: "OOXMLSwift", package: "ooxml-swift"),
            ]
        ),
        .testTarget(
            name: "DocxWorkflowLibTests",
            dependencies: ["DocxWorkflowLib"]
        ),
        .systemLibrary(name: "CLibXML2"),
        .target(name: "DocxSchema", dependencies: ["CLibXML2", "ZIPFoundation"]),
        .testTarget(name: "DocxSchemaTests", dependencies: ["DocxSchema", "ZIPFoundation"]),
    ]
)
