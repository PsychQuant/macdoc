## 1. Behavior

- [x] 1.1 Requirement "Unreadable tables are reported whatever their paragraph ids": both forms of the note written by `macdoc word form classify --grid` hold for a table that also has printed positions. Verification: `testClassifyGridNoteCoversOnlyTheCellsOutsideAReadableGrid` and `testClassifyGridNotesAnUnreadableTableWhoseIdsAreAllSkipped` compare the whole of stdout and stderr, and failed before the change on the old note text.

## 2. Tests for behavior that is kept

- [x] 2.1 Scenarios "Unreadable table with a printed and a skipped paragraph" and "Wrapped paragraph in a cell of an unreadable table": `testClassifyGridPointsToThePrintedPositionWhenAnotherParagraphIsSkipped` and `testClassifyGridNotesAnUnreadableTableThroughWrappers` pass, and `testClassifyGridWritesNoNoteForParagraphsOutsideTheUnreadableTablesCells` carries the marker of the Example of "Paragraph that is not in a cell of the unreadable table". Verification: `swift test --filter WordFormCommandTests`.

## 3. Documentation

- [x] 3.1 The Impact section of the open change `docx-form-normalization` says that it describes the current state while What Changes describes the first proposal. Verification: `spectra validate docx-form-normalization` passes.
