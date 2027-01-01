## Problem

The review of the archived change `idd-298-unreadable-cell-note` found statements about the unreadable-table note of `macdoc word form classify --grid` that are still not literally true (#298):

- Scenario "Paragraph that is not in a cell of the unreadable table" promised that stderr has no unreadable-table note and that stdout lists the paragraph. A nested table that is itself unreadable gets a note of its own, and a paragraph with a malformed `w14:paraId` is not listed.
- "no stdout line carries `tN:?`" is false when the text of another paragraph is `tN:?`.
- The note promised that `apply --table-defaults` explains the reason. When the grid can be read and only a `w:tc` is off it, `apply` accepts the paragraph as an anchor, processes the cells on the grid and explains nothing.

## Root Cause

The scenarios described the document only as far as the author had one fixture in mind, and the note uses one sentence for two situations that the library's `CellPosition` does not tell apart.

## Proposed Solution

- The note for a printed position continues with `，座標印 tN:?；如果是格線讀不出，apply --table-defaults 會說明原因`. The condition makes the sentence true in both situations without telling them apart.
- MODIFIED requirement "Unreadable tables are reported whatever their paragraph ids": each scenario says where the paragraph is and what the output says about the second table only; the examples state the whole of stderr.

## Non-Goals

- Telling the two situations apart in `CellPosition`: that is an API change in ooxml-swift.

## Success Criteria

- `swift test --filter WordFormCommandTests` passes, with the whole of stdout and stderr compared for a nested unreadable table, a malformed id in a text box, a paragraph whose text is `t2:?`, and a well-formed id outside the grid of a readable table.

## Impact

- Affected specs: `docx-form-normalization` (modified)
- Affected code:
  - Modified: Sources/MacDocCLI/MacDoc+Word+Form.swift, Tests/MacDocCLITests/WordFormCommandTests.swift
  - New: (none)
  - Removed: (none)
