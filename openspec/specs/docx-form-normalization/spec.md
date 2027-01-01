# docx-form-normalization Specification

## Purpose

Form normalization makes a filled Word form uniform after its values are in place: it classifies paragraphs by structural kind and applies string-level edits to the main document part (table field normalization, whole-table field normalization by named grid columns and rows, box glyph font, list-bullet tick, inheriting insert, removal and truncation) without re-serializing any part through the typed model, so raw-channel forms keep every byte outside the edited elements.

## Requirements

### Requirement: Unreadable tables are reported whatever their paragraph ids

A `w:tc` belongs to its nearest `w:tbl` ancestor. The position of a `w:tc` cannot be read when the grid of that table cannot be read, or when the grid can be read but the `w:tc` is not on it, for example a `w:tc` that is a direct child of `w:tbl`. In the second case other cells of the same table keep their positions.

`macdoc word form classify --grid` SHALL write a stderr note naming a table when, and only when, at least one paragraph that carries a `w14:paraId` has as its nearest container a `w:tc` that belongs to that table and whose position cannot be read, whether or not that `w14:paraId` is well-formed. The nearest container SHALL be found by looking through `w:sdt`, `w:sdtContent` and `w:customXml` and no other element. A paragraph whose nearest container is any other element is not a paragraph of the cell and does not cause a note for the table; for example, a paragraph in a table nested in one of the table's cells belongs to a cell of the nested table, and a paragraph directly in a text box (`w:txbxContent`) or in a block-level `mc:AlternateContent` is not counted as a paragraph of the cell around it. The command SHALL record the table before it decides whether to skip a paragraph for a malformed id, because a cell's position does not depend on paragraph ids and the table number is an integer computed from the document structure. Paragraphs without a `w14:paraId` are not classified and do not cause a note about a table; the command counts them in a note of its own, `note: 有 N 個段落缺少 w14:paraId，未列出。` followed by what to do, written after the notes about tables and before the count of malformed ids, and the two counts SHALL NOT share a paragraph. The Examples of this requirement leave that note out: where they say what stderr is, they mean stderr without it. Paragraphs with a malformed `w14:paraId` SHALL still be left off stdout and counted on stderr. Without `--grid` the command SHALL write no unreadable-table note.

The note SHALL begin with `note: 第 N 張表格有段落的欄列位置無法判讀`, where N is the table number. When at least one paragraph of that table is printed on stdout with the position `tN:?`, the note SHALL continue with `，座標印 tN:?；如果是格線讀不出，apply --table-defaults 會說明原因`. Otherwise every paragraph that caused the note was skipped for a malformed id and no stdout line has the position `tN:?`, so the note SHALL instead continue with `；其中帶 w14:paraId 的段落都因 paraId 不合格而略過，沒有印在輸出裡`. That continuation speaks only of the paragraphs whose position cannot be read, because other paragraphs of the same table can be on stdout with a position. The clause about `apply --table-defaults` is conditional because `apply` explains only a grid that cannot be read: when the grid can be read and the `w:tc` is not on it, `apply` can accept the paragraph as the anchor of the table and process the cells on the grid.

#### Scenario: Unreadable table whose only paragraph has a malformed id

- **WHEN** `macdoc word form classify --grid` reads a document whose second table uses a legacy `w:hMerge` and whose only paragraph inside that table is a direct child of one of its cells and carries a `w14:paraId` that is not eight hexadecimal digits
- **THEN** stderr names the second table, says that its paragraphs without a readable position that carry a `w14:paraId` were skipped instead of pointing to `t2:?`, and counts that paragraph as skipped; stdout has no line for that paragraph, and neither stream carries anything taken from its `w14:paraId` or text

##### Example: hMerge table with an escape-sequence paraId

- **GIVEN** a document whose other `w14:paraId` are all well-formed, with one readable table (table 1) and, after it, a table (table 2) whose single cell carries `<w:hMerge w:val="restart"/>` and holds one paragraph with `w14:paraId` set to an ESC character followed by `[31m`, U+009B and U+202E, and the text `偽造` with U+009B and U+202E between its two characters
- **WHEN** `macdoc word form classify --grid` runs on it
- **THEN** the exit code is 0, stdout has the lines of the paragraphs outside table 2 and no other line, stderr is exactly `note: 第 2 張表格有段落的欄列位置無法判讀；其中帶 w14:paraId 的段落都因 paraId 不合格而略過，沒有印在輸出裡` and `note: 略過 1 個 w14:paraId 不是 8 位十六進位的段落`, one per line, and neither stream contains `偽`, `造`, U+001B, U+009B or U+202E

##### Example: paragraph text that looks like a position

- **GIVEN** a document whose other `w14:paraId` are all well-formed, with one readable table (table 1) and, after it, a table (table 2) whose single cell carries `<w:hMerge w:val="restart"/>` and holds one paragraph with `w14:paraId` `BAD`, then a body paragraph with `w14:paraId` `0000E701` and the text `t2:?`
- **WHEN** `macdoc word form classify --grid` runs on it
- **THEN** the exit code is 0, stdout contains the line made of `0000E701`, `body`, `-` and `t2:?` separated by tabs, and stderr is exactly the two notes of Example "hMerge table with an escape-sequence paraId"

#### Scenario: Unreadable table with a printed paragraph

- **WHEN** `macdoc word form classify --grid` reads a document whose second table uses a legacy `w:hMerge` and whose only paragraph inside that table is a direct child of one of its cells and carries a well-formed `w14:paraId`
- **THEN** stdout lists that paragraph with the position `t2:?`, and stderr names the second table and points to `t2:?` and `apply --table-defaults`

##### Example: hMerge table with a well-formed paraId

- **GIVEN** a document whose other `w14:paraId` are all well-formed, with one readable table (table 1) and, after it, a table (table 2) whose single cell carries `<w:hMerge w:val="restart"/>` and holds one paragraph with `w14:paraId` `0000E101` and the text `舊式合併`
- **WHEN** `macdoc word form classify --grid` runs on it
- **THEN** the exit code is 0, stdout contains the line made of `0000E101`, `table-field`, `t2:?` and `舊式合併` separated by tabs, and stderr contains `note: 第 2 張表格有段落的欄列位置無法判讀，座標印 t2:?；如果是格線讀不出，apply --table-defaults 會說明原因`

#### Scenario: Unreadable table with a printed and a skipped paragraph

- **WHEN** `macdoc word form classify --grid` reads a document whose second table uses a legacy `w:hMerge` and whose only two paragraphs inside that table are direct children of its cells, the first with a well-formed `w14:paraId` and the second with a malformed one
- **THEN** stdout lists the first of the two paragraphs with the position `t2:?` and has no line for the second, and stderr points to `t2:?` and counts the second as skipped

##### Example: hMerge table with one printed and one skipped paragraph

- **GIVEN** a document whose other `w14:paraId` are all well-formed, with one readable table (table 1) and, after it, a table (table 2) whose single cell carries `<w:hMerge w:val="restart"/>` and holds a paragraph with `w14:paraId` `0000E401` and the text `印出`, then a paragraph with `w14:paraId` `BAD` and the text `略過`
- **WHEN** `macdoc word form classify --grid` runs on it
- **THEN** the exit code is 0, the only stdout line from table 2 is made of `0000E401`, `table-field`, `t2:?` and `印出` separated by tabs, and stderr is exactly `note: 第 2 張表格有段落的欄列位置無法判讀，座標印 t2:?；如果是格線讀不出，apply --table-defaults 會說明原因` and `note: 略過 1 個 w14:paraId 不是 8 位十六進位的段落`, one per line

#### Scenario: Cell outside the grid of a readable table

- **WHEN** `macdoc word form classify --grid` reads a document whose second table has a readable grid, a paragraph with a well-formed `w14:paraId` directly in a cell on that grid, and a `w:tc` that belongs to that table, is not on the grid and has as its only paragraph a direct child with a malformed `w14:paraId`; no other `w:tc` of the table is off the grid
- **THEN** stdout lists the first paragraph with its row and column, and stderr names the second table with the continuation that speaks only of the paragraphs whose position cannot be read

##### Example: cell outside the grid of a readable table

- **GIVEN** a document whose other `w14:paraId` are all well-formed, with one readable table (table 1) and, after it, a table (table 2) with one row whose cell holds a paragraph with `w14:paraId` `0000E501` and the text `正常`, and a further `w:tc` holding a paragraph with `w14:paraId` `BAD`, placed as in each row below
- **WHEN** `macdoc word form classify --grid` runs on it
- **THEN** the exit code is 0, and stdout and stderr are as in the row

| Place of the further `w:tc` | stdout line from table 2 | stderr |
| --- | --- | --- |
| directly in `w:tbl`, after the row | `0000E501`, `table-field`, `t2:r1c1`, `正常` | the two notes of Example "hMerge table with an escape-sequence paraId" |
| in `mc:AlternateContent` in the row | the same | the same |
| in a `w:txbxContent` in the cell on the grid | the same | the same |

#### Scenario: Printed paragraph outside the grid of a readable table

- **WHEN** `macdoc word form classify --grid` reads a document whose second table has a readable grid and a `w:tc` that is a direct child of the `w:tbl` and holds, as a direct child, a paragraph with a well-formed `w14:paraId`
- **THEN** stdout lists that paragraph with the position `t2:?`, and stderr names the second table, points to `t2:?` and mentions `apply --table-defaults` only for a grid that cannot be read

##### Example: well-formed paraId outside the grid of a readable table

- **GIVEN** a document whose other `w14:paraId` are all well-formed, with one readable table (table 1) and, after it, a table (table 2) with one row whose cell holds a paragraph with `w14:paraId` `0000E501` and the text `正常`, and after the row a `w:tc` directly in `w:tbl` holding a paragraph with `w14:paraId` `0000E502` and the text `游離`
- **WHEN** `macdoc word form classify --grid` runs on it, and then `macdoc word form apply --table-defaults 0000E502=col:1 --field-size 10`
- **THEN** `classify` exits with 0, prints `0000E501` at `t2:r1c1` and `0000E502` at `t2:?`, and its stderr is exactly `note: 第 2 張表格有段落的欄列位置無法判讀，座標印 t2:?；如果是格線讀不出，apply --table-defaults 會說明原因`; `apply` exits with 0 and reports one processed cell

#### Scenario: Wrapped paragraph in a cell of an unreadable table

- **WHEN** `macdoc word form classify --grid` reads a document whose second table uses a legacy `w:hMerge` and whose only paragraph inside that table carries a `w14:paraId` and is a direct child of a `w:sdtContent` or a `w:customXml` that wraps it in a cell of the table, with no other element than `w:sdt` between the wrapper and the cell
- **THEN** stderr names the second table just as it does for a paragraph directly in the cell

##### Example: wrapped paragraph in an hMerge cell

- **GIVEN** a document whose other `w14:paraId` are all well-formed, with one readable table (table 1) and, after it, a table (table 2) whose single cell carries `<w:hMerge w:val="restart"/>` and holds the wrapper and `w14:paraId` of each row below
- **WHEN** `macdoc word form classify --grid` runs on it
- **THEN** the exit code is 0, and the note for table 2 continues as in the row

| Wrapper | `w14:paraId` | Note continues with |
| --- | --- | --- |
| `w:sdt` / `w:sdtContent` | `0000E601` | `，座標印 t2:?；如果是格線讀不出，apply --table-defaults 會說明原因` |
| `w:sdt` / `w:sdtContent` | `BAD` | `；其中帶 w14:paraId 的段落都因 paraId 不合格而略過，沒有印在輸出裡` |
| `w:customXml` | `0000E601` | `，座標印 t2:?；如果是格線讀不出，apply --table-defaults 會說明原因` |
| `w:customXml` | `BAD` | `；其中帶 w14:paraId 的段落都因 paraId 不合格而略過，沒有印在輸出裡` |

#### Scenario: Paragraph that is not in a cell of the unreadable table

- **WHEN** `macdoc word form classify --grid` reads a document whose second table uses a legacy `w:hMerge` and the only paragraph inside it that carries a `w14:paraId` has another nearest container than a `w:tc` of that table
- **THEN** stderr has no note naming the second table, and stdout lists that paragraph if its `w14:paraId` is well-formed; a note naming another table, such as an unreadable table nested in the cell, or a count of skipped paragraphs can still appear

##### Example: paragraphs that are not in a cell of the hMerge table

- **GIVEN** a document whose other `w14:paraId` are all well-formed, with one readable table (table 1) and, after it, a table (table 2) whose single cell carries `<w:hMerge w:val="restart"/>` and holds the paragraph of each row below
- **WHEN** `macdoc word form classify --grid` runs on it
- **THEN** the exit code is 0, stdout has a line made of the fields of the row separated by tabs, or no line for the paragraph where the row says so, and stderr is exactly as in the row

| Place of the paragraph | stdout fields | stderr |
| --- | --- | --- |
| in a text box (`w:txbxContent`) | `0000E301`, `body`, `-`, `方塊` | empty |
| in a text box, with `w14:paraId` `BAD` | no line | `note: 略過 1 個 w14:paraId 不是 8 位十六進位的段落` |
| in a block-level `mc:AlternateContent` | `0000E302`, `body`, `-`, `替代` | empty |
| in a cell of a readable table nested in the cell | `0000E303`, `table-field`, `t3:r1c1`, `巢狀` | empty |
| in a cell, with a `w:hMerge`, of a table nested in the cell | `0000E303`, `table-field`, `t3:?`, `巢狀` | `note: 第 3 張表格有段落的欄列位置無法判讀，座標印 t3:?；如果是格線讀不出，apply --table-defaults 會說明原因` |
