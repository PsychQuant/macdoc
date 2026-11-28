## 1. Engine

- [x] 1.1 Requirement "Page drawing", right-to-left and tabs: lines are drawn from their visual left edge and tab stops are handed to CoreText shifted to the line fragment. Failing tests first for the Examples "thirty repetitions of a Hebrew phrase" and "tab after a head indent" in packages/md-to-pdf-swift/Tests/PagedLayoutTests/BidiAndTabTests.swift. Verified by those tests passing.
- [x] 1.2 Requirement "Character at a point": the character whose rectangle contains the point is returned in right-to-left lines too. Failing test first for the Example "centers of Hebrew characters". Verified by that test passing.
- [x] 1.3 Requirement "Text snapshot": the layout keeps an immutable copy of its text. Failing test first for the Example "text changed after layout". Verified by that test passing.

## 2. Markdown side

- [x] 2.1 Requirement "Image handling": width left for the line, literal name before percent-decoding, empty destination, file URLs by scheme, raster formats only. Failing tests first for the Examples "wide image inside a list item, a block quote and a table cell", "literal and percent-encoded file names" and "empty destination and file URL without slashes" in packages/md-to-pdf-swift/Tests/MDToPDFTests/MarkdownStylerTests.swift. Verified by those tests passing.
- [x] 2.2 Requirement "Input encoding": tests for the Examples "Latin-1 file" and "file with a byte order mark" in packages/md-to-pdf-swift/Tests/MDToPDFTests/MarkdownPDFConverterTests.swift; the behaviour exists and is now stated. Verified by those tests passing.
- [x] 2.3 Requirement "Source map": the list of characters without a source position names the two breaks and the two image cases; no code change. Verified by the existing source map tests passing.
- [x] 2.4 The bar of a block quote that ends a list item ends at the bottom of its text; the font example compares full paths. Verified by the two styler tests passing.

## 3. Route and measurements

- [x] 3.1 Requirement "Convert route for Markdown to PDF": control characters in warnings are printed escaped. Failing test first for the Example "destination with an escape sequence and a newline" in Tests/MacDocCLITests/MarkdownPDFRouteTests.swift. Verified by that test passing.
- [x] 3.2 Requirement "Timing measurement": the timing test is alone in its suite and asserts only the page count; the Example "ten-page fixture without warnings" has its own test in packages/md-to-pdf-swift/Tests/MDToPDFTests/FixtureChecks.swift, which also holds the screen comparison. Measure again in a release build and record the times, the commit and the command in docs/md-to-pdf-benchmark.md. Verified by the tests passing and by a recorded first conversion below 100 ms.
- [x] 3.3 Tests of the existing binary routes check the size of the output file; the probe test lists only the pairs of the cli-spec Example; README, CONVERSIONS.md, the CLI metadata and the benchmark record state that only raster images are embedded. Verified by the repository tests passing.

## 4. Completion check

- [x] 4.1 Run the package tests and the repository tests in full after the last change. Verified by both exiting 0 and by every Example of the two delta specs appearing in exactly one spec-example marker.
