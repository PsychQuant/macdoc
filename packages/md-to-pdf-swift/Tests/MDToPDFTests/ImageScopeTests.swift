import Foundation
import Testing
import MDToPDF

@MainActor
struct ImageScopeTests {
    /// spec-example: md-to-pdf-conversion / images inside and outside the folder
    @Test("with the scope of the source directory, a file outside it is not embedded, however it is named")
    func scope() throws {
        let directory = try TemporaryDirectory()
        func folder(_ name: String) throws {
            try FileManager.default.createDirectory(
                at: directory.url.appendingPathComponent(name), withIntermediateDirectories: true
            )
        }
        for name in ["doc/sub", "out", "doc2"] { try folder(name) }
        for name in ["doc/in.png", "doc/sub/in.png", "out/x.png", "doc2/y.png"] {
            try directory.writePNG(named: name, width: 10, height: 10)
        }
        let document = directory.url.appendingPathComponent("doc")
        try FileManager.default.createSymbolicLink(
            atPath: document.appendingPathComponent("link.png").path, withDestinationPath: "../out/x.png"
        )
        try FileManager.default.createSymbolicLink(
            atPath: document.appendingPathComponent("folder").path, withDestinationPath: "../out"
        )
        // Links to files that do not exist: one outside, one inside, two in a circle.
        for (name, target) in [
            ("dangling.png", "../out/none.png"), ("inner.png", "sub/none.png"), ("a.png", "b.png"), ("b.png", "a.png"),
        ] {
            try FileManager.default.createSymbolicLink(
                atPath: document.appendingPathComponent(name).path, withDestinationPath: target
            )
        }
        let outside = directory.url.appendingPathComponent("out/x.png").path

        var styler = MarkdownStyler()
        styler.imageScope = .sourceDirectory
        for name in ["in.png", "sub/in.png", "sub/../in.png", document.appendingPathComponent("in.png").path] {
            let styled = styler.style("![圖](\(name))\n", baseDirectory: document)
            #expect(styled.text.firstAttachment != nil, "\(name)")
            #expect(styled.warnings.isEmpty, "\(name): \(styled.warnings)")
        }
        // A file inside that does not exist is only missing.
        let missing = styler.style("![圖](none.png)\n", baseDirectory: document)
        #expect(missing.warnings == [
            .imageNotFound(path: document.appendingPathComponent("none.png").standardizedFileURL.path),
        ])

        let inner = styler.style("![圖](inner.png)\n", baseDirectory: document)
        #expect(inner.warnings.count == 1)
        if case .imageNotFound? = inner.warnings.first {} else { Issue.record("\(inner.warnings)") }

        let missingOutside = ["../out/none.png", "dangling.png", "a.png"]
        let refused = ["../out/x.png", outside, "file://\(outside)", "link.png", "folder/x.png", "../doc2/y.png"]
        for name in refused + missingOutside {
            let styled = styler.style("![圖](\(name))\n", baseDirectory: document)
            #expect(styled.text.string == "圖\n", "\(name)")
            #expect(styled.text.firstAttachment == nil, "\(name)")
            #expect(styled.warnings.count == 1, "\(name)")
            guard case .imageOutsideDirectory? = styled.warnings.first else {
                Issue.record("\(name): \(styled.warnings)")
                continue
            }
        }

        // The default scope embeds each of them that exists.
        for name in refused {
            let styled = MarkdownStyler().style("![圖](\(name))\n", baseDirectory: document)
            #expect(styled.text.firstAttachment != nil, "\(name)")
            #expect(styled.warnings.isEmpty, "\(name)")
        }
    }
}
