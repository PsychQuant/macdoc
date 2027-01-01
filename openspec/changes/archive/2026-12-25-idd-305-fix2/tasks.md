## 1. Lines

- [x] 1.1 Requirements "Page drawing", "Position of a character" and "Character at a point": every line is taken from one CoreText typesetter for its paragraph, and drawn and queried from that line. Failing tests first for the Examples "tab in an aligned line", "right, center and decimal tab stops", "underline across a tab", "justified paragraph", "second line that starts with Hebrew", "Latin line of a Hebrew paragraph", "sentence with a Hebrew phrase" and "generated paragraphs" in packages/md-to-pdf-swift/Tests/PagedLayoutTests/LineGeometryTests.swift. Verified by those tests passing.
- [x] 1.2 Requirements "PDF link annotations" and "Supported attributes": link annotations, strikethroughs and background colors cover the rectangles of their characters and no others. Failing tests first for the Examples "link that ends inside a right-to-left phrase" and "background of a range". Verified by those tests passing.
- [x] 1.3 Requirement "PDF text layer": a test for the Example "common ideographs in justified text and beside a moved tab". Verified by that test passing.

## 2. Pages

- [x] 2.1 Requirements "Oversized content is reported" and "Table cells are not split": a shortened line fragment and the padding and border below a cell count, and a first line that fits no page ends its page. Failing tests first for the Examples "image that TextKit squeezes into the rest of the page", "row whose padding does not fit" and "first line taller than the page"; a test for the Example "fifteen-line cell after a paragraph", whose behaviour exists and is now stated. Verified by those tests passing in packages/md-to-pdf-swift/Tests/PagedLayoutTests/PagedLayoutTests.swift.
- [x] 2.2 Requirement "Page setup": the lower bound of the content size is stated, with a test for the Example "margins larger than the paper". Verified by that test passing.

## 3. Markdown side

- [x] 3.1 Requirement "Image handling": the height left for a line, file URLs relative to the Markdown file, one file descriptor for check and read. Failing tests first for the Examples "tall image inside a table cell", "tall image with text on its line" and "relative file URLs", and for a file that is swapped with a named pipe; the test of the Example "wide image inside a list item, a block quote and a table cell" finds the pixels of the image and its own right edge. Verified by the tests in packages/md-to-pdf-swift/Tests/MDToPDFTests/ImagePlacementTests.swift passing.
- [x] 3.2 Requirement "Page overflow warning": a test for the Example "tall image after text in one cell". Verified by that test passing.
- [x] 3.3 Requirement "Source map": an indented block whose code starts with a fence. Failing test first for the Example "indented code that starts with a fence" in packages/md-to-pdf-swift/Tests/MDToPDFTests/SourceMapTests.swift. Verified by that test passing.
- [x] 3.4 Requirement "Block layout of GFM elements": the new row of the Example "list markers". Failing assertion first in packages/md-to-pdf-swift/Tests/MDToPDFTests/MarkdownStylerTests.swift. Verified by that test passing.
- [x] 3.5 Requirement "Image handling": the marker of a list item counts as text on the line of an image. Failing test first: the two list rows of the Example "tall image with text on its line" that hold only the image. Verified by that test passing.
- [x] 3.6 Requirement "Block layout of GFM elements": punctuation stays as written. Failing test first for the Example "plain punctuation". Verified by that test passing.
- [x] 3.7 Requirement "Image handling": a data destination is named by its start only. Failing test first for the Example "image written into the destination". Verified by that test passing.

## 4. Route and documents

- [x] 4.1 Requirement "Convert route for Markdown to PDF": the messages of the route hold no separator or direction control. Failing tests first for the Examples "line separators and direction controls" and "control characters in the route's own paths" in Tests/MacDocCLITests/MarkdownPDFRouteTests.swift. Verified by those tests passing.
- [x] 4.2 CLAUDE.md, README.md, CONVERSIONS.md and docs/md-to-pdf-benchmark.md say what the code does; no recorded time is changed. Verified by the route documentation test and the CLI specification tests passing.

## 5. Completion check

- [x] 5.1 Run the package tests in full and the convert route and CLI specification tests of the repository after the last change. Verified by both exiting 0 and by every Example of the two specs appearing in exactly one spec-example marker.
