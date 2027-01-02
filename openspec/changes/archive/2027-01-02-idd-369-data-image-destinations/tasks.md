## 1. Images in a destination

- [x] 1.1 Requirement "Image handling": the data of a destination with the scheme data is percent-decoded, read as base64 when the destination says so, and decoded as the bytes of an image file are. Tests for the Examples "bitmap written into the destination" and "data that is no bitmap" in packages/md-to-pdf-swift/Tests/MDToPDFTests/DataImageTests.swift; the test of the Example "image written into the destination" in MarkdownStylerTests.swift stays as it is.
- [x] 1.2 Requirement "Image handling": the limit of the pixels, the limit of the pixels per inch and the orientation count for such an image, and a destination that is repeated is decoded once. Tests for the Examples "limits and orientation of a bitmap in the destination" and "one destination repeated" in the same file.
- [x] 1.3 Requirement "Image handling": the scope of the source directory does not refuse such an image. Test for the Example "bitmap in the destination with the scope of the source directory" in the same file.

## 2. Route and documents

- [x] 2.1 Requirement "Convert route for Markdown to PDF": the flag images-within-folder leaves such an image embedded. Test for the Example "image written into the Markdown file, with the flag" in Tests/MacDocCLITests/MarkdownPDFRouteTests.swift.
- [x] 2.2 CONVERSIONS.md, README.md and docs/md-to-pdf-benchmark.md say what the code does.

## 3. Completion check

- [x] 3.1 Every Example of the spec appears in exactly one spec-example marker. Verified by counting the markers against the Example headings.
- [ ] 3.2 Run the package tests and the tests of the repository. Nothing of this change was compiled or run when it was archived: it was written on Linux, where the package and the repository do not build. The tests run on macOS in the checks of the pull request, which have to pass before it is merged. Only the parsing of a destination (percent-decoding and base64) was compiled and run, as a copy outside the repository.
