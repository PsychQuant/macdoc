## Purpose

Compare two copies of one Word form filled in by different people and list what only one of them has, so that a blank template made from a filled copy keeps nothing of the person who filled it in.

## ADDED Requirements

### Requirement: Cells are compared by grid position

`macdoc word form diff <a.docx> <b.docx>` SHALL number tables by document order, counting nested tables, pair sibling tables in order by their equal cells and layout, and pair cells by their rows and columns on the table's grid. For each pair it SHALL report a different text (list bullets and the state of legacy checkbox and dropdown fields included), a symbol in another font, a run `w:highlight` or `w:shd` that only one copy has, and a different text in a continuation cell of a vertical merge. It SHALL NOT report what both copies have, or text that a tracked change deleted or moved away.

#### Scenario: A box marked by highlighting

- **WHEN** only the first copy has black highlighting on the box in row 2, column 3 of table 1
- **THEN** stdout has one highlight line at `t1:r2c3` with the value in the first copy's column and nothing in the second's

#### Scenario: The same mark on another box

- **WHEN** a cell's text is the same in both copies, and each copy highlights a different one of its two boxes
- **THEN** one highlight line lists both marks

#### Scenario: Hidden text

- **WHEN** only one copy has text in the continuation cell at row 3, column 1
- **THEN** stdout has one hidden-text line at `t1:r3c1`

### Requirement: Tables that do not line up are reported once

When two paired tables differ in rows, columns or merge layout, when either grid cannot be read, or when a table has no counterpart, the command SHALL report that table with one line and SHALL NOT compare its cells.

#### Scenario: Different column counts

- **WHEN** a table has 2 columns in one copy and 5 in the other, with different text in every cell
- **THEN** stdout has exactly one line for that table

### Requirement: Author properties are compared

The command SHALL report a different `dc:creator` or `cp:lastModifiedBy` in `docProps/core.xml`. A missing part or property SHALL count as empty.

#### Scenario: Last editor differs

- **WHEN** the two copies were last saved by different people
- **THEN** stdout has one line with both names

### Requirement: Output is tab-separated and the command is read-only

Each difference SHALL be one stdout line of four tab-separated columns: category, position (`tN`, `tN:rXcY` or `-`), the first copy's value and the second's. Values taken from the files SHALL have control and bidirectional formatting characters replaced by spaces. Identical copies SHALL give no stdout. The exit code SHALL be 0 whether or not there are differences, and non-zero only when a file cannot be read. The command SHALL write no file, and SHALL note on stderr that text outside tables was not compared.

#### Scenario: Differences found

- **WHEN** the copies differ in one cell
- **THEN** stdout has one line, the exit code is 0, and both input files have the same bytes as before
