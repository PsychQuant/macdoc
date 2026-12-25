## 1. Images

- [ ] 1.1 Requirement "Image handling": the limit of the number of pixels, and one decoding per file and document. Tests for the Examples "limit of the number of pixels" and "one file referred to three times" in packages/md-to-pdf-swift/Tests/MDToPDFTests/ImageLoadingTests.swift. Verified by those tests passing.
- [ ] 1.2 Requirements "Image handling" and "Supported attributes": orientation. Tests for the Examples "eight orientations" and "turned images" in the same file. Verified by those tests passing.
- [ ] 1.3 Requirement "Image handling": the scope of the source directory. Test for the Example "images inside and outside the folder" in ImageScopeTests.swift. Verified by that test passing.
- [ ] 1.4 Requirement "Image handling": the limit of the pixels per inch. Test for the Example "limit of the pixels per inch" in ImageResolutionTests.swift. Verified by that test passing.

## 2. Text

- [ ] 2.1 Requirements "Block layout of GFM elements" and "Paragraph decoration": tables in block quotes and list items. Tests for the Examples "table in a block quote", "quote that ends with a table", "table in nested containers", "quoted table on several pages" and "wide image in a quoted table" in IndentedTableTests.swift. Verified by those tests passing.
- [ ] 2.2 Requirements "Default page setup and theme" and "Inline styles": fonts of code. Tests for the Examples "ideographs in code" and "strong and slanted code" in CodeFontTests.swift. Verified by those tests passing.
- [ ] 2.3 Requirement "Inline styles": schemes of links. Test for the Example "schemes of links" in MarkdownStylerTests.swift. Verified by that test passing.
- [ ] 2.4 Requirement "Source map": line ends. Test for the Example "three kinds of line end" in SourceMapTests.swift. Verified by that test passing.
- [ ] 2.5 Requirement "Nesting limit". Tests for the Examples "nesting at the limit" and "deep but accepted, and too deep" in MarkdownNestingTests.swift. Verified by those tests passing.

## 3. Route and documents

- [ ] 3.1 Requirements "Convert route for Markdown to PDF" and "Nesting limit": the two options, the two warnings and the error. Tests for the Examples "image outside the folder", "numbers that are no limit", "link to a local file" and "ten thousand nested quotes" in Tests/MacDocCLITests/MarkdownPDFRouteTests.swift. Verified by those tests passing.
- [ ] 3.2 cli-spec.yaml, CONVERSIONS.md, README.md and docs/md-to-pdf-benchmark.md say what the code does. Verified by the CLI specification tests and the route documentation test passing.

## 4. Completion check

- [ ] 4.1 Run the package tests in full and the tests of the repository. Verified by both passing and by every Example of the two specs appearing in exactly one spec-example marker.
