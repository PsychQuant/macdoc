## Why

Markdown can hold an image in its destination: `data:image/png;base64,…`. A single Markdown file exported from an editor or a note application is written this way. The Markdown → PDF route did not embed such an image; it laid out the alternative text and warned that the image could not be read (#305). The PDF of such a file therefore had no pictures (#369).

## What Changes

- A raster image in a destination with the scheme data is embedded. Its data is percent-decoded, then read as base64 when the destination says so, and the bytes are decoded the way the bytes of an image file are: the same formats, size, orientation and scaling, the limit of `maximumImagePixels` before any pixel is decoded, and the limit of `maximumImagePPI` (`--image-ppi`).
- A destination that a document holds more than once is decoded once.
- Data that cannot be decoded, or that is no raster image (SVG, text), keeps the behaviour of before: the alternative text, and one image-unreadable warning that carries the start of the destination, never the data.
- `imageScope` and `--images-within-folder` limit image files. An image in a destination is embedded with or without them, because no file is read for it.

## Non-Goals

- Base64 that is not the alphabet of RFC 4648 with its padding: the URL-safe alphabet, missing padding, or white space inside the data. Such data is reported as unreadable.
- Vector images in a destination (SVG, PDF): they are not embedded from a file either.
- The help text of `--images-within-folder` and the notes of the route in `Sources/CLISpec/MacDocCLIMetadata.swift`: changing them means generating `cli-spec.yaml` again, which needs a build on macOS.
- The description of the route in the macdoc plugin skill: it does not say that such images are left out, and a change there needs a new version of the plugin.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `md-to-pdf-conversion`: requirement "Image handling" (a new scenario "Raster image written into the destination" with four examples, one more example under "Scope of the source directory", a more exact heading in the example "image written into the destination") and requirement "Convert route for Markdown to PDF" (what the flag images-within-folder limits, what the image-unreadable warning carries, one more example under "Options for images").

## Impact

- Affected specs: modified `md-to-pdf-conversion`.
- Affected code:
  - Modified:
    - packages/md-to-pdf-swift/Sources/MDToPDF/ImageLoader.swift
    - packages/md-to-pdf-swift/Sources/MDToPDF/MarkdownStyler.swift
    - packages/md-to-pdf-swift/Sources/MDToPDF/ConversionWarning.swift
    - packages/md-to-pdf-swift/Sources/MDToPDF/MarkdownPDFConverter.swift
    - packages/md-to-pdf-swift/Tests/MDToPDFTests/ImageLoadingTests.swift
    - packages/md-to-pdf-swift/Tests/MDToPDFTests/TestSupport.swift
    - Tests/MacDocCLITests/MarkdownPDFRouteTests.swift
    - CONVERSIONS.md
    - README.md
    - docs/md-to-pdf-benchmark.md
  - New:
    - packages/md-to-pdf-swift/Tests/MDToPDFTests/DataImageTests.swift
  - Removed: (none)
