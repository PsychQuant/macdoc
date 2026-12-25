## Context

`DocxForm` already reads a table's grid, including merged cells, and extracts single parts from a package. It has no comparison, and `TableGrid` did not list the continuation cells of vertical merges.

## Goals / Non-Goals

**Goals:** list what only one copy has, at a position that `classify --grid` also uses; never report a difference that comes from a guessed pairing.

**Non-Goals:** see the proposal.

## Decisions

### Library compares, command prints

`FormComparison.compare` returns structured differences and knows nothing of the command. Category names, columns and notes live in MacDocCLI, following the rule on format libraries and access surfaces.

### Pairing by table order and grid position, or not at all

Tables pair by document order, nested tables included, as in `classify --grid`. If the row count, the column count or the merge layout differs, or a grid cannot be read, the table is reported once and its cells are not compared. An unreadable grid is reported even when both copies have it, because its cells were not checked.

### What both copies have is the form

A highlight, a shading or hidden text present in both copies is not listed. Highlight and shading are compared as stretches of text, so run splits do not matter. While the cell's text is equal, their position counts too: the same mark on a different box is a difference. Once the text differs, positions have shifted and only value and text are compared.

### A difference is not a failure

The exit code is 0 whether or not differences were found; anything else means a file could not be read. The alternative, 1 for "different" as in `diff`, was rejected because `macdoc` uses non-zero for failure everywhere else.

## Risks / Trade-offs

- [Two copies that share a residue hide it] → stated in the command's help; a third copy helps.
- [Text outside tables is not compared] → a stderr note says so on every run.
