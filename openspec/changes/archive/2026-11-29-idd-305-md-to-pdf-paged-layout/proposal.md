## Why

macdoc cannot turn a Markdown file into a PDF without leaving the tool: the only routes to PDF go through an external browser CLI (HTML → PDF) or read handwritten notes. Issue #304 asks for a paged Markdown reader and editor whose screen shows exactly what the PDF contains, and every later step of that work (reading mode #306, .qmd reading #307, side-by-side mode #308, unpaged layout #309, editing #311) needs one shared layout engine first. This change (#305) builds that engine and the route that uses it.

## What Changes

- A new in-repository package, packages/md-to-pdf-swift, with two library modules:
  - `PagedLayout`: a layout engine that takes styled text and a page geometry and answers four things — how many pages, where a character sits (page and rectangle), which character sits at a point of a page, and how to draw one page into a CoreGraphics context. Its first implementation paginates with TextKit 1, one text container per page. The engine knows nothing about Markdown.
  - `MDToPDF`: turns GitHub Flavored Markdown into styled text plus a source map (styled-text range ↔ line and column of the Markdown source), and offers a one-call conversion from a Markdown file to PDF data.
- Text is drawn line by line with CoreText at the positions TextKit computed. Measured on 2026-11-28: the TextKit glyph-drawing call stores 504 CJK ideographs of a 9-page document as Kangxi-radical compatibility characters in the PDF text layer; the CoreText path stores none.
- Two pagination rules: a heading never ends a page without at least the first line of the block that follows it, and a table cell is never split across pages.
- A new convert route: Markdown (extensions md and markdown) to pdf, binary output, no stdout. Conversion options that have no meaning for this route are rejected by name.
- Default page style: A4, 2.54 cm margins, 11 pt body text, PingFang TC for CJK, the system monospaced font for code, no page numbers, headers or footers. No command-line options for page style in this change.
- Raw HTML in the Markdown source is shown literally. Images with a local path are embedded and scaled to fit the content area; images with a network URL are not fetched and their alternative text is shown instead, with one warning line on stderr.
- Links are clickable in the PDF.
- A fixed 10-page GFM benchmark document and a repeatable timing measurement of "Markdown string in memory → PDF data in memory", with the numbers recorded in the repository. The measurement is not a failing test.
- Documentation and generated files follow the new route: the CLI metadata overlay, CONVERSIONS.md, the generated cli-spec.yaml, the convert-entry-point rule, and CLAUDE.md.

## Non-Goals

Listed in design.md (Goals / Non-Goals).

## Capabilities

### New Capabilities

- `paged-layout`: the layout-engine contract — page geometry, pagination, the two pagination rules, character ↔ page-position queries, page drawing, the PDF text layer, and deterministic output.
- `md-to-pdf-conversion`: how each GFM element is laid out, the source map, images, raw HTML, links, warnings, the convert route, and the timing measurement.

### Modified Capabilities

- `e2e-conversion-routes`: binary-output route coverage gains the Markdown → PDF route (the requirement currently names .docx only).

## Impact

- Affected specs: new `paged-layout`, new `md-to-pdf-conversion`, modified `e2e-conversion-routes` (binary-output coverage gains the new route; error-handling coverage stops using Markdown to PDF as its unsupported pair). The `cli-spec` requirements are unchanged; only the generated cli-spec.yaml and the route-probe vocabulary follow the new route.
- Affected code:
  - New:
    - packages/md-to-pdf-swift/Package.swift
    - packages/md-to-pdf-swift/Sources/PagedLayout/PagedLayout.swift
    - packages/md-to-pdf-swift/Sources/PagedLayout/PageSetup.swift
    - packages/md-to-pdf-swift/Sources/PagedLayout/ParagraphDecoration.swift
    - packages/md-to-pdf-swift/Sources/PagedLayout/TextKit1PagedLayout.swift
    - packages/md-to-pdf-swift/Sources/PagedLayout/PageRenderer.swift
    - packages/md-to-pdf-swift/Sources/PagedLayout/PDFWriter.swift
    - packages/md-to-pdf-swift/Sources/MDToPDF/MarkdownStyler.swift
    - packages/md-to-pdf-swift/Sources/MDToPDF/SourceMap.swift
    - packages/md-to-pdf-swift/Sources/MDToPDF/Theme.swift
    - packages/md-to-pdf-swift/Sources/MDToPDF/MarkdownPDFConverter.swift
    - packages/md-to-pdf-swift/Sources/MDToPDF/ConversionWarning.swift
    - packages/md-to-pdf-swift/Sources/MDToPDF/ImageLoader.swift
    - packages/md-to-pdf-swift/Tests/PagedLayoutTests/PagedLayoutTests.swift
    - packages/md-to-pdf-swift/Tests/PagedLayoutTests/PDFWriterTests.swift
    - packages/md-to-pdf-swift/Tests/PagedLayoutTests/ParagraphDecorationTests.swift
    - packages/md-to-pdf-swift/Tests/PagedLayoutTests/TestSupport.swift
    - packages/md-to-pdf-swift/Tests/MDToPDFTests/TestSupport.swift
    - packages/md-to-pdf-swift/Tests/MDToPDFTests/MarkdownStylerTests.swift
    - packages/md-to-pdf-swift/Tests/MDToPDFTests/MarkdownPDFConverterTests.swift
    - packages/md-to-pdf-swift/Tests/MDToPDFTests/SourceMapTests.swift
    - packages/md-to-pdf-swift/Tests/MDToPDFTests/BenchmarkTests.swift
    - packages/md-to-pdf-swift/Tests/MDToPDFTests/Fixtures/ten-pages.md
    - Tests/MacDocCLITests/MarkdownPDFRouteTests.swift
    - docs/md-to-pdf-benchmark.md
  - Modified:
    - Package.swift
    - .gitignore
    - scripts/tests/fixtures/gitignore-packages-tracked-files.txt
    - Sources/MacDocCLI/MacDoc+Convert.swift
    - Sources/CLISpec/MacDocCLIMetadata.swift
    - Tests/MacDocCLITests/CLISpecRouteProbeTests.swift
    - Tests/MacDocCLITests/ConvertRouteTests.swift
    - Tests/MacDocCLITests/ErrorHandlingTests.swift
    - CONVERSIONS.md
    - cli-spec.yaml
    - .claude/rules/cli-design/convert-entry-point.md
    - CLAUDE.md
  - Removed: (none)
