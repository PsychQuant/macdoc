## 1. Behavior

- [x] 1.1 Requirement "Unreadable tables are reported whatever their paragraph ids": the note that points to `tN:?` promises an explanation from `apply --table-defaults` only for a grid that cannot be read. Verification: `testClassifyGridPromisesAnExplanationOnlyForAnUnreadableGrid` failed before the change on the old note text; `testClassifyGridMarksATableItCannotRead` also checks that `apply` gives the reason for an unreadable grid.

## 2. Tests for behavior that is kept

- [x] 2.1 Scenario "Paragraph that is not in a cell of the unreadable table" and the Example "paragraph text that looks like a position" hold literally. Verification: `testClassifyGridWritesNoNoteForParagraphsOutsideTheUnreadableTablesCells` compares both streams in full, also for a nested unreadable table and a malformed id, and `testClassifyGridDoesNotTakeParagraphTextForAPosition` passes.
