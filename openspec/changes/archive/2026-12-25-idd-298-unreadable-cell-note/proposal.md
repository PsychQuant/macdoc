## Summary

Make the note that `macdoc word form classify --grid` writes for skipped paragraphs without a readable position true also for a table that holds a `w:tc` outside a readable grid, and make each sentence of its requirement literal and tested.

## Motivation

A cell gets the position `tN:?` in two situations: the table's grid cannot be read, or the grid is readable but the `w:tc` is not on it (for example a `w:tc` directly in `w:tbl`, which the schema does not allow). In the second situation the same table also has paragraphs printed with a real position, yet the note said that the table's position could not be read, that all its paragraphs carrying a `w14:paraId` were skipped, and that no id could be given to `apply --table-defaults`. All three statements were false there (#298).

The review of #283 and #284 also left wording in the requirement that is not literally true, and conditions without a scenario or a test.

## Proposed Solution

- The note begins with `note: 第 N 張表格有段落的欄列位置無法判讀`, which holds in both situations.
- When no paragraph of the table is printed at `tN:?`, the note continues with `；其中帶 w14:paraId 的段落都因 paraId 不合格而略過，沒有印在輸出裡`, which speaks only of the paragraphs at `tN:?`. The continuation used when such a paragraph is printed is unchanged.
- MODIFIED requirement "Unreadable tables are reported whatever their paragraph ids": the condition is stated for cells whose position cannot be read; a `w:tc` belongs to its nearest `w:tbl` ancestor; paragraphs in a text box or a block-level `mc:AlternateContent` are said not to be paragraphs of the cell, instead of lying outside it; the THEN about a skipped paragraph is stated for output taken from it, instead of for any occurrence of the same characters.
- New scenarios cover one printed and one skipped paragraph, cells outside a readable grid, wrapped paragraphs, and paragraphs that are not in a cell of the table.
- The proposal of the open change `docx-form-normalization` says which of its sections describe the current state.

## Non-Goals

- Telling the two situations apart in the library's `CellPosition`: that is an API change in ooxml-swift. Until then the note cannot say which of the two applies, and one statement stays imprecise: when a paragraph printed at `tN:?` sits in a `w:tc` outside a readable grid, the note still says that `apply --table-defaults` explains the reason, while `apply` accepts that paragraph as the anchor of the table and processes the cells on the grid.
- Counting the content of `mc:Choice` or `mc:Fallback` as part of the cell. The requirement keeps excluding it; a later change of that behavior changes the requirement as well.

## Impact

- Affected specs: `docx-form-normalization` (modified)
- Affected code:
  - Modified: Sources/MacDocCLI/MacDoc+Word+Form.swift, Tests/MacDocCLITests/WordFormCommandTests.swift, openspec/changes/docx-form-normalization/proposal.md
  - New: (none)
  - Removed: (none)
