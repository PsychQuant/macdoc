## Why

The Markdown → PDF route of issue #305 was merged with a list of known limitations, each with an issue of its own: photos that rely on an orientation tag lie on their side (#313), large PNG images make very large PDFs (#314), a table in a block quote is neither indented nor beside the bar of the quote (#315), CJK characters in code come from a private system font (#316), an image can name any file of the machine (#317), a link can carry any scheme (#318), an image of a few kilobytes can state gigabytes of pixels and the same file is decoded once per reference (#319), deeply nested Markdown ends the process with a stack overflow (#320), a source with carriage returns alone gives wrong source positions (#321), and inline code loses the weight and slant of the text around it (#322).

## What Changes

- Images: turned upright as their file states, limited to 134,217,728 pixels, decoded once per document. Two options of the convert route, both off by default: `--images-within-folder` embeds only images in the folder of the Markdown file, and `--image-ppi <n>` scales larger images down and stores opaque ones as JPEG.
- Links: only http, https, mailto and destinations without a scheme are written; any other link keeps its text, with a warning.
- Tables inside block quotes and list items start at the text of that block, with the bars of the quotes beside them.
- Code: CJK characters in the body font of the theme; inline code follows strong and emphasized text.
- Markdown nested deeper than 256 levels fails with an error before it is styled.
- A carriage return alone ends a line of the source map.

## Non-Goals

- Changing the defaults for images: without the two options a document shows the same files, with the same pixels, as before, except for images beyond the pixel limit.
- Destinations without a scheme, such as other.md or #section: they stay links as they are.
- Nested Markdown in the routes to HTML and Word: they use the same parser and were not examined.
- New timing measurements: they need an idle machine.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `md-to-pdf-conversion`: images, links, tables in indented blocks, code fonts, line ends, a nesting limit, two options and two warnings of the route.
- `paged-layout`: the orientation attribute of attachments, and bars beside text tables.

## Impact

- Affected specs: modified `md-to-pdf-conversion`, modified `paged-layout`.
- New dependency of `packages/md-to-pdf-swift`: swift-cmark, from 0.8.0, the parser swift-markdown already brings in.
- Affected code:
  - Modified:
    - packages/md-to-pdf-swift/Package.swift
    - packages/md-to-pdf-swift/Sources/PagedLayout/PagedLayout.swift
    - packages/md-to-pdf-swift/Sources/PagedLayout/PageRenderer.swift
    - packages/md-to-pdf-swift/Sources/PagedLayout/TextKit1PagedLayout.swift
    - packages/md-to-pdf-swift/Sources/MDToPDF/ConversionWarning.swift
    - packages/md-to-pdf-swift/Sources/MDToPDF/ImageLoader.swift
    - packages/md-to-pdf-swift/Sources/MDToPDF/MarkdownPDFConverter.swift
    - packages/md-to-pdf-swift/Sources/MDToPDF/MarkdownStyler.swift
    - packages/md-to-pdf-swift/Sources/MDToPDF/Theme.swift
    - Sources/MacDocCLI/MacDoc+Convert.swift
    - Sources/CLISpec/MacDocCLIMetadata.swift
    - packages/md-to-pdf-swift/Tests/MDToPDFTests/MarkdownStylerTests.swift
    - packages/md-to-pdf-swift/Tests/MDToPDFTests/SourceMapTests.swift
    - Tests/MacDocCLITests/CLISpecContractTests.swift
    - Tests/MacDocCLITests/MarkdownPDFRouteTests.swift
    - cli-spec.yaml
    - CONVERSIONS.md
    - README.md
    - docs/md-to-pdf-benchmark.md
    - .claude/rules/cli-design/convert-entry-point.md
  - New:
    - packages/md-to-pdf-swift/Sources/MDToPDF/MarkdownNesting.swift
    - packages/md-to-pdf-swift/Tests/MDToPDFTests/CodeFontTests.swift
    - packages/md-to-pdf-swift/Tests/MDToPDFTests/ImageLoadingTests.swift
    - packages/md-to-pdf-swift/Tests/MDToPDFTests/ImageResolutionTests.swift
    - packages/md-to-pdf-swift/Tests/MDToPDFTests/ImageScopeTests.swift
    - packages/md-to-pdf-swift/Tests/MDToPDFTests/IndentedTableTests.swift
    - packages/md-to-pdf-swift/Tests/MDToPDFTests/MarkdownNestingTests.swift
  - Removed: (none)
