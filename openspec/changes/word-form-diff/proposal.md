## Why

When an official blank form is not available, a template has to be made by clearing a copy somebody filled in. Clearing the text leaves other traces: a box marked by black highlighting, text in the hidden half of a merged cell, the previous author's name in the document properties. One copy cannot show which of these belong to the form. Two copies filled in by different people can (PsychQuant/macdoc#333).

## What Changes

- New `FormComparison.compare` in ooxml-swift's `DocxForm` product.
- New read-only command `macdoc word form diff <a.docx> <b.docx>`.

## Non-Goals

- Producing or cleaning a template; the command writes no file.
- Paragraphs outside tables, text boxes, images, tracked deletions, and run formatting other than highlight and shading.
- Aligning tables whose rows or columns differ.

## Capabilities

### New Capabilities

- `word-form-diff`: comparing two filled copies of one form

### Modified Capabilities

(none)

## Impact

- Affected specs: `word-form-diff` (new)
- Affected code:
  - New: (none in this repo; the library file is `FormComparison.swift` in ooxml-swift)
  - Modified: Package.swift, Sources/MacDocCLI/MacDoc+Word+Form.swift, Tests/MacDocCLITests/WordFormCommandTests.swift, cli-spec.yaml, plugins/macdoc/skills/swiftify/SKILL.md, plugins/macdoc/skills/macdoc/SKILL.md
  - Removed: (none)
- Dependencies: the command needs an ooxml-swift release that contains `FormComparison`.
