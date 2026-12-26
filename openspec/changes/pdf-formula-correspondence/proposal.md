## Why

`macdoc pdf compare` checks a transcription's text and page sizes but not its formulas (PsychQuant/macdoc#246). A formula set again in TeX has other fonts, spacing and line breaks, so a pixel difference says nothing about whether it is the right formula. What can be decided mechanically is whether each numbered formula of the original is there and where it is. Whether it says the same thing is for a person to judge, with both images side by side.

## What Changes

- `macdoc pdf compare --formulas` reports, for each equation number, whether it is present in both PDFs and on which page, and writes side-by-side images.
- The report never says that formulas match. A located pair is "待人工確認" and a formula that cannot be located is "無法判定".

## Non-Goals

- Figure regions. PsychQuant/pdf-to-latex-swift#13 covers them with vector crops and the zero-difference check.
- Deciding that two formulas are equal, similarity scores and thresholds.
- Locating formulas without an equation number.

## Capabilities

### New Capabilities

- `pdf-formula-correspondence`: count, number and position checks for the numbered formulas of a transcription

### Modified Capabilities

(none)

## Impact

- Affected specs: `pdf-formula-correspondence` (new)
- Affected code:
  - New: (none in this repo; the check lives in pdf-to-latex-swift next to its page-geometry comparison)
  - Modified: Package.swift, Sources/MacDocCLI/MacDoc+PDF.swift, cli-spec.yaml, plugins/macdoc/skills/macdoc/SKILL.md
  - Removed: (none)
- Dependencies: a pdf-to-latex-swift release that contains the check.
