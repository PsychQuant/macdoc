## Problem

The second verification of issue #305 failed with five blocking findings. Text after a tab was drawn past the right edge of centered and right-aligned lines. In a wrapped paragraph of mixed direction, a line that starts with the other direction was drawn in the wrong order, and the full stop of a Latin line in a Hebrew paragraph landed on the wrong side. On a line of mixed direction, rectangles, points, link annotations and strikethroughs belonged to the wrong characters. A tall image in a table cell was drawn into the bottom margin without a warning.

Fourteen smaller findings came with them. Reproducing the unconfirmed ones showed: a file that is replaced by a named pipe while it is being loaded blocks the conversion; right, center and decimal tab stops of a paragraph act as left tab stops; justified paragraphs are drawn unjustified; indented code that starts with three backticks is off by one source line; and a text block with more space above its text than the page is high keeps everything after it on one page.

A check with generated documents, made while the tall image was being corrected, found two more places where ink leaves the content area: a background color was painted a second time below its line, and the padding and border below the last row of a page could hang into the margin.

## Root Cause

A line had three sets of positions. TextKit laid it out, a CoreText line made from the text of that line alone drew it, and queries mixed the two. A CoreText line made without the rest of its paragraph loses the base direction, the tab origin and the justification. CoreText also painted background colors on its own, upside down in the flipped context.

The height available to an image was the content height, wherever the image was. TextKit shortens the last line fragment of a text block to the space that is left and does not count the padding below it, so the check for overflow saw nothing.

## Proposed Solution

- Make one CoreText typesetter for each paragraph, take every line from it, and answer every query from the same line that is drawn. Link annotations, strikethroughs, underlines of tabs and background colors use its rectangles.
- Recognize a shortened line fragment and count the padding and borders of a cell, so that a row moves to the next page or is reported.
- Scale an image to the room its line has: inside a cell without padding, borders and the margin below the table, and without the part of the text that hangs below the baseline.
- Check, open and read an image through one file descriptor. Resolve the path of a file URL like any other path.
- Give a numbered task item its number and its box.
- Escape line and paragraph separators and direction controls in every message of the route.

## Non-Goals

- Continuing a table row that is taller than a page, except a single cell at the start of the text: TextKit 1 does not do it, and the row is reported instead.
- New timing measurements: the recorded numbers of docs/md-to-pdf-benchmark.md stay until they are measured on an idle machine.
- The description of the route in the macdoc plugin skill: issue #323.

## Success Criteria

- Every Example of the two delta specs has a test with its marker, and each test of a finding fails on commit 2dba6e32.
- A property test with a fixed seed holds for mixed-direction, aligned, justified, tabbed and wrapped paragraphs: every character is found at the center of its rectangle, and all ink stays inside the content area.
- The package tests and the convert route tests pass.

## Impact

- Affected specs: modified `paged-layout`, modified `md-to-pdf-conversion`.
- Affected code:
  - Modified:
    - packages/md-to-pdf-swift/Sources/PagedLayout/TextKit1PagedLayout.swift
    - packages/md-to-pdf-swift/Sources/PagedLayout/PageRenderer.swift
    - packages/md-to-pdf-swift/Sources/PagedLayout/PDFWriter.swift
    - packages/md-to-pdf-swift/Sources/PagedLayout/PageSetup.swift
    - packages/md-to-pdf-swift/Sources/MDToPDF/ImageLoader.swift
    - packages/md-to-pdf-swift/Sources/MDToPDF/MarkdownStyler.swift
    - Sources/MacDocCLI/MacDoc+Convert.swift
    - packages/md-to-pdf-swift/Tests/PagedLayoutTests/PagedLayoutTests.swift
    - packages/md-to-pdf-swift/Tests/PagedLayoutTests/TestSupport.swift
    - packages/md-to-pdf-swift/Tests/MDToPDFTests/MarkdownStylerTests.swift
    - packages/md-to-pdf-swift/Tests/MDToPDFTests/SourceMapTests.swift
    - packages/md-to-pdf-swift/Tests/MDToPDFTests/TestSupport.swift
    - Tests/MacDocCLITests/MarkdownPDFRouteTests.swift
    - CLAUDE.md
    - README.md
    - CONVERSIONS.md
    - docs/md-to-pdf-benchmark.md
  - New:
    - packages/md-to-pdf-swift/Sources/PagedLayout/LaidOutLine.swift
    - packages/md-to-pdf-swift/Sources/PagedLayout/LineBuilder.swift
    - packages/md-to-pdf-swift/Tests/PagedLayoutTests/LineGeometryTests.swift
    - packages/md-to-pdf-swift/Tests/MDToPDFTests/ImagePlacementTests.swift
  - Removed: (none)
