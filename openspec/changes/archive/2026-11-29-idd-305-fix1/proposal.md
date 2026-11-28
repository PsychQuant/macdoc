## Problem

The first verification of issue #305 failed with six blocking findings. Right-to-left paragraphs were drawn outside the page and lost most of their text in the PDF; text after a tab, and images inside list items, block quotes and table cells, passed the right edge of the content area; and three behaviours of the converter (UTF-8 only with the byte order mark dropped, percent-decoding of image destinations, the current directory as base for images) were stated by no requirement. Fourteen smaller findings concerned tests that asserted less than their Example, a timing measurement that did not always measure a first conversion, and warning lines that printed control characters.

## Root Cause

The engine placed each CoreText line at the first glyph in logical order, which is the right end of a right-to-left line, and let CoreText measure tab stops from the start of the line instead of the left edge of the line fragment. The styler scaled images against the whole content width. The specifications were written from left-to-right, top-level examples only, and left the input rules of the converter to the design text.

## Proposed Solution

- Draw every line from its visual left edge, hand CoreText tab stops shifted to the line fragment, and answer a point with the character whose rectangle contains it.
- Keep an immutable copy of the laid-out text.
- Scale an image to the width left for its line.
- State the input rules as requirements: encoding and byte order mark, destination forms of images, raster formats only, escaped control characters in warnings, the list of characters without a source position.
- Make the timing measurement the only test of its suite and judge the 100 ms target on the first conversion.

## Non-Goals

- Links with schemes other than http and https, a limit on decoded pixels, deeply nested Markdown, CR-only line endings, inline code inside strong text: issues #318 to #322.
- Restricting image paths to the directory of the Markdown file: issue #317.
- The description of the route in the macdoc plugin skill: it ships with a plugin version and is left to its own issue.

## Success Criteria

- Every Example of the two delta specs has a test with its marker, and each test of a blocking finding fails on commit 96d28ff7.
- The package tests and the repository tests pass.
- The benchmark record states the commit it was measured at, with a first conversion below 100 ms.

## Impact

- Affected specs: modified `paged-layout`, modified `md-to-pdf-conversion`.
- Affected code:
  - Modified:
    - packages/md-to-pdf-swift/Sources/PagedLayout/TextKit1PagedLayout.swift
    - packages/md-to-pdf-swift/Sources/MDToPDF/ImageLoader.swift
    - packages/md-to-pdf-swift/Sources/MDToPDF/MarkdownStyler.swift
    - Sources/MacDocCLI/MacDoc+Convert.swift
    - Sources/CLISpec/MacDocCLIMetadata.swift
    - packages/md-to-pdf-swift/Tests/MDToPDFTests/BenchmarkTests.swift
    - packages/md-to-pdf-swift/Tests/MDToPDFTests/MarkdownStylerTests.swift
    - packages/md-to-pdf-swift/Tests/MDToPDFTests/MarkdownPDFConverterTests.swift
    - packages/md-to-pdf-swift/Tests/MDToPDFTests/TestSupport.swift
    - Tests/MacDocCLITests/MarkdownPDFRouteTests.swift
    - Tests/MacDocCLITests/ConvertRouteTests.swift
    - Tests/MacDocCLITests/CLISpecRouteProbeTests.swift
    - cli-spec.yaml
    - CONVERSIONS.md
    - README.md
    - docs/md-to-pdf-benchmark.md
    - scripts/tests/fixtures/gitignore-packages-tracked-files.txt
  - New:
    - packages/md-to-pdf-swift/Tests/PagedLayoutTests/BidiAndTabTests.swift
    - packages/md-to-pdf-swift/Tests/MDToPDFTests/FixtureChecks.swift
  - Removed: (none)
