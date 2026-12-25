---
name: che-word-mcp
description: Use when working with Microsoft Word (.docx) documents — reading content, creating new documents, modifying text/formatting/structure, working with tables/images/comments/track-changes/SDT/sections/styles/headers/hyperlinks. Swift-native OOXML server, 248 tools, no Word install required.
---

# che-word-mcp

A Swift-native MCP server for Microsoft Word (.docx) document manipulation. **248 tools** (binary 4.10.0 `tools/list`) for reading, writing, and modifying Word documents without requiring Microsoft Word installation. Built on `ooxml-swift` (version per the binary repo's `Package.swift`).

Office.js OOXML Roadmap P0 = **100% complete** ([PsychQuant/che-word-mcp#43](https://github.com/PsychQuant/che-word-mcp/issues/43)). 目前的 binary 版本見 `.claude-plugin/plugin.json` 的 `binary_version`；programmatic Track Changes 自 v3.12.0 起提供。

## Two Modes of Operation

| Mode | Parameter | Use when | Tool count |
|------|-----------|----------|------------|
| **Direct Mode** | `source_path` | Read a .docx on disk without opening a session | 33 tools |
| **File-to-file** | `source_path` (+ `output_path`) | Tools that read the .docx on disk and never take `doc_id` | 3 tools: `classify_form`, `apply_form`, `export_script` |
| **Session Mode** | `doc_id` | Full read/write with open→edit→save lifecycle | 237 tools (all except the 11 that take no `doc_id`) |

38 tools take `source_path`, in three groups (binary 4.10.0):

- **Direct Mode (33)**: `source_path` or `doc_id`; `get_text`, `get_document_text`, `export_markdown` and `get_script_coverage` take only `source_path`. None changes the source document, but `export_markdown` writes the Markdown file and extracts images into a figures directory. `get_text`, `get_document_text`, `get_paragraphs`, `get_document_info`, `search_text`, `search_text_batch`, `estimate_paragraph_for_page`, `find_inline_math_gaps`, `list_images`, `list_styles`, `get_tables`, `get_cell_paragraphs`, `list_comments`, `find_unresolved_comments`, `list_hyperlinks`, `list_bookmarks`, `list_footnotes`, `list_endnotes`, `get_revisions`, `list_content_controls`, `get_content_control`, `list_custom_xml_parts`, `list_numbering_definitions`, `get_style_inheritance_chain`, `get_all_sections`, `get_section_header_map`, `get_document_properties`, `get_section_properties`, `get_word_count_by_section`, `export_markdown`, `export_revision_summary_markdown`, `export_comment_threads_markdown`, `get_script_coverage`.
- **File-to-file (3)**: `classify_form`, `apply_form`, `export_script` take only `source_path` (the last two also write `output_path`). They read the file on disk, so unsaved session edits are not seen: `save_document` first.
- **Session plus a source (2)**: `splice_omath_from_source`, `splice_paragraph_omath_from_source` still need the target's `doc_id`; `source_path` (or `source_doc_id`) only names the document the OMath comes from.

The 11 tools without `doc_id`: `list_open_documents`, `get_text`, `get_document_text`, `export_markdown`, `export_script`, `get_script_coverage`, `compare_documents`, `compare_documents_markdown`, `execute_script`, `classify_form`, `apply_form`.

### Direct Mode (`source_path`)

Pass `source_path` with the .docx path. No `open_document` needed. Best for quick inspection.

```
list_images:  { "source_path": "/path/to/file.docx" }
search_text:  { "source_path": "/path/to/file.docx", "query": "keyword" }
```

### Session Mode (`doc_id`)

Call `open_document` first, then pass `doc_id`. Required for any edit.

```
open_document:    { "path": "/path/to/file.docx", "doc_id": "mydoc" }
insert_paragraph: { "doc_id": "mydoc", "text": "Hello" }
save_document:    { "doc_id": "mydoc", "path": "/path/to/output.docx" }
close_document:   { "doc_id": "mydoc" }
```

## Core Workflows

### Reading Documents

```text
1. open_document(path: "...", doc_id: "...")   (you choose the doc_id)
2. get_paragraphs(doc_id: "...")       → text with formatting + indices
   Plain text only, no session needed: get_document_text(source_path: "...")
3. close_document(doc_id: "...")
```

### Creating Documents

```text
1. create_document(doc_id: "report")
2. insert_paragraph(doc_id, text: "Title", style: "Heading1")
   insert_table(doc_id, rows: 3, cols: 4, data: [...])
   insert_image_from_path(doc_id, path: "/image.png")
3. save_document(doc_id, path: "/out.docx")
```

### Modifying Documents

```text
1. open_document(path: "...", doc_id: "...")
2. update_paragraph(doc_id, index: 0, text: "...")
   format_text(doc_id, paragraph_index: 0, bold: true)
   replace_text(doc_id, find: "...", replace: "...")
3. save_document(doc_id, path: "...")
```

### Track Changes Workflow (v3.12.0+)

Two paths: **accept/reject existing revisions** OR **generate new revisions programmatically**.

```text
# Accept/reject existing revisions
1. open_document(path: "...", doc_id: "...")
2. get_revisions(doc_id)                  → list with revision ids
3. accept_revision(doc_id, revision_id) / reject_revision(...)
   accept_all_revisions(doc_id) / reject_all_revisions(doc_id)

# Generate new revisions (NEW in v3.12.0)
1. enable_track_changes(doc_id, author: "Reviewer A")
2. insert_text_as_revision(doc_id, paragraph_index, position, text)
   delete_text_as_revision(doc_id, paragraph_index, start, end)
   move_text_as_revision(doc_id, from_paragraph_index, from_start, from_end,
                         to_paragraph_index, to_position)
   format_text(doc_id, paragraph_index, bold: true, as_revision: true)
   set_paragraph_format(doc_id, paragraph_index, alignment: "center", as_revision: true)
3. save_document(...)
```

**Author resolution chain**: explicit `author` arg → `revisions.settings.author` (set at `enable_track_changes`) → `"Unknown"`.

**Side-effect contract** (important): `as_revision: true` requires track changes to be enabled. If disabled, the call **throws `track_changes_not_enabled`** instead of silently auto-enabling. Call `enable_track_changes` first.

### Content Controls / SDT (v3.9.0+)

```text
insert_content_control(doc_id, paragraph_index, tag, type: "richText"|"plainText"|"checkBox"|"dropDownList"|"comboBox"|"date"|"picture")
insert_repeating_section(doc_id, tag, ...)
list_content_controls(doc_id)
get_content_control(doc_id, id)
update_content_control_text(doc_id, id, text)
replace_content_control_content(doc_id, id, content_xml)
delete_content_control(doc_id, id)
```

SDT ids are auto-allocated via max+1 pattern (scans body + headers + footers + footnotes + endnotes).

### Exporting

```text
export_text(doc_id, path)              → plain text file
export_markdown(source_path, path)     → Markdown file (reads the file on disk; save_document first)
export_revision_summary_markdown(doc_id) → revision summary
export_comment_threads_markdown(doc_id)  → comment threads
export_all_images(doc_id, output_dir)
```

## Tool Categories (248 total)

### Document Lifecycle

`create_document`, `open_document`, `save_document`, `close_document`, `list_open_documents`, `get_document_info`, `get_document_session_state`, `finalize_document`, `recover_from_autosave`, `revert_to_disk`, `reload_from_disk`, `check_disk_drift`, `checkpoint`

### Document Properties / Theme / Web Settings

`get_document_properties`, `set_document_properties`, `get_theme`, `set_theme`, `update_theme_color`, `update_theme_fonts`, `get_web_settings`, `update_web_settings`, `set_language`

### Content (text + paragraphs)

`get_text`, `get_document_text`, `get_paragraphs`, `get_paragraph_runs`, `get_text_with_formatting`, `insert_paragraph`, `update_paragraph`, `delete_paragraph`, `replace_text`, `replace_text_batch`, `search_text`, `search_text_batch`, `search_text_with_formatting`, `search_by_formatting`, `list_all_formatted_text`

### Formatting

`format_text` (with `as_revision` flag, v3.12.0+), `set_paragraph_format` (with `as_revision` flag), `set_character_spacing`, `set_text_effect`, `set_text_direction`, `set_paragraph_border`, `set_paragraph_shading`

### Styles (v3.10.0+)

`list_styles`, `apply_style`, `create_style`, `update_style`, `delete_style`

### Numbering / Lists (v3.10.0+)

`insert_bullet_list`, `insert_numbered_list`, `set_list_level`, `set_outline_level`

### Sections / Page Setup (v3.10.0+)

`get_section_properties`, `insert_section_break`, `insert_continuous_section_break`, `insert_column_break`, `insert_page_break`, `set_columns`, `set_page_size`, `set_page_margins`, `set_page_orientation`, `set_page_borders`, `set_page_break_before`, `set_keep_lines`, `set_keep_with_next`, `set_widow_orphan`, `set_line_numbers`, `get_word_count_by_section`

### Tables (v3.11.0+)

`insert_table`, `get_tables`, `update_cell`, `get_cell_paragraphs`, `update_cell_paragraph`, `add_row_to_table`, `delete_row_from_table`, `add_column_to_table`, `delete_column_from_table`, `merge_cells`, `set_cell_width`, `set_cell_vertical_alignment`, `set_row_height`, `set_header_row`, `set_table_alignment`, `set_table_style`, `delete_table`

**多段落儲存格（4.2.0+）**：`update_cell` 會把整格 N 段塌成一段；官方表單的 checkbox 欄（`□(1)`／`□(2)`…）改用 `get_cell_paragraphs` 列出 `[k] 文字`，再以 `update_cell_paragraph`（`table_index`／`row`／`col`／`paragraph_index`，皆從 0 起算）只改那一段。同格其他段落、已建模的段落格式與其他列的同字串都不動；座標越界時失敗，文件不變。`replace_text` 是全域取代，定位字串不唯一時不要用它填表。

### Hyperlinks (v3.11.0+)

`insert_hyperlink`, `update_hyperlink`, `delete_hyperlink`, `list_hyperlinks`, `insert_internal_link`, `insert_cross_reference`

### Headers & Footers (v3.11.0+, even/odd + section map)

`add_header`, `update_header`, `get_header`, `delete_header`, `list_headers`, `add_footer`, `update_footer`, `get_footer`, `delete_footer`, `list_footers`, `insert_page_number`

### Comments

`insert_comment`, `update_comment`, `delete_comment`, `list_comments`, `list_comment_threads`, `get_comment_thread`, `reply_to_comment`, `resolve_comment`, `sync_extended_comments`, `add_person`, `update_person`, `delete_person`, `list_people`

### Track Changes / Revisions (v3.12.0 write side)

`enable_track_changes`, `disable_track_changes`, `get_revisions`, `accept_revision`, `reject_revision`, `accept_all_revisions`, `reject_all_revisions`, `insert_text_as_revision`, `delete_text_as_revision`, `move_text_as_revision`, `export_revision_summary_markdown`

### Content Controls / SDT (v3.9.0+)

`insert_content_control`, `list_content_controls`, `get_content_control`, `update_content_control_text`, `replace_content_control_content`, `delete_content_control`, `insert_repeating_section`, `update_repeating_section_item`, `list_repeating_section_items`, `insert_checkbox`, `insert_dropdown`, `insert_text_field`, `list_custom_xml_parts`

### Images

`insert_image`, `insert_image_from_path`, `insert_floating_image`, `update_image`, `delete_image`, `list_images`, `set_image_style`, `export_image`, `export_all_images`, `insert_drop_cap`

### Footnotes / Endnotes / Equations / Captions

`insert_footnote`, `update_footnote`, `delete_footnote`, `get_footnote`, `list_footnotes`, `insert_endnote`, `update_endnote`, `delete_endnote`, `get_endnote`, `list_endnotes`, `insert_equation`, `update_equation`, `delete_equation`, `get_equation`, `list_equations`, `insert_caption`, `update_caption`, `delete_caption`, `get_caption`, `list_captions`

### Bookmarks / Indexes / TOC / Watermarks

`insert_bookmark`, `delete_bookmark`, `list_bookmarks`, `insert_index`, `insert_index_entry`, `insert_toc`, `insert_table_of_figures`, `get_watermark`, `list_watermarks`

Watermark write tools (`insert_watermark`, `insert_image_watermark`, `remove_watermark`) are listed by the server but not implemented: each call returns `isError`. Do not use them to add or remove a watermark (PsychQuant/che-word-mcp#208).

### Fields

`insert_date_field`, `insert_page_field`, `insert_sequence_field`, `insert_calculation_field`, `insert_if_field`, `insert_merge_field`, `update_all_fields`

### Layout / Decoration

`insert_horizontal_line`, `insert_symbol`, `insert_tab_stop`, `clear_tab_stops`

### Document Protection

Not implemented. `protect_document`, `unprotect_document`, `set_document_password`, `remove_document_password` and `restrict_editing_region` are listed by the server, but each call returns `isError` (PsychQuant/che-word-mcp#172). Tell the user protection has to be set in Word.

### Compare / Export

`compare_documents`, `compare_documents_markdown`, `export_text`, `export_markdown`

### Script Pipeline

`export_script`, `get_script_coverage`, `execute_script`

把 docx 變成 `.mdocx.swift` 重建腳本、再放回 docx。三個工具都是 `macdoc` CLI 同一條 transcoder 的薄包裝，兩邊呼叫同一個實作。

| Tool | 參數 | 回傳 |
|------|------|------|
| `export_script` | `source_path`, `output_path`, 選填 `slots: [{name, para_id}]`、`paragraphs_only`（預設 false，4.3.0+） | JSON：`dsl_parts` / `form_gaps_empty` / `slot_count` / `output_path`；`paragraphs_only: true` 時改回 `paragraphs_only` / `byte_equal: false` / `omitted_body_blocks` / `slot_count` / `output_path` |
| `get_script_coverage` | `source_path` | JSON：每個 part 的 `channel`（`dsl`/`raw`）、`bytes`、`dsl_ratio`，加 `aggregate_ratio`；raw part 另帶 `raw_reason`（4.3.0+，原樣透傳，DSL part 不帶） |
| `execute_script` | `script_path`, `output_path`, 選填 `verify_byte_equal_against`、`overwrite` | 成功時 JSON：`written`；**只有**傳了參考檔才有 `verified` / `broken_parts`。驗證失敗**不是**回應，是 tool error |

**CLI 對應**：`export_script` ↔ `macdoc word reverse`，`execute_script` ↔ **`macdoc word render`**。同一個操作在兩個面的名字不同——MCP 這邊的名字是已發布 tool schema 的一部分，CLI 那邊的名字由 `mdocx-grammar` spec 固定。

**`verified` 缺席 ≠ 通過**：沒傳 `verify_byte_equal_against` 時回應**不會有** `verified` 與 `broken_parts` 欄位。只檢查 `broken_parts` 是否為空的 client 會把「沒驗」讀成「驗過且乾淨」——要判斷驗證結果，先確認 `verified` 這個欄位存在。

**驗證失敗是 tool error，不是回應欄位**：`verified: false` 不會出現在成功回應裡。不符時整個 tool call 失敗，錯誤文字列出每一個不符的 part。這是刻意的——舊行為把失敗的 verdict 放進一個**成功**回應，只判斷「呼叫有沒有成功」的 client 會把驗證失敗讀成通過。代價是不符的 part 清單降級成字串而非結構化陣列（追蹤中）。

**失敗不寫出任何東西**：驗證失敗時 `output_path` 保持原狀——原本有檔就原封不動，原本沒檔就不會憑空出現。重建結果先寫到輸出檔同目錄的暫存路徑，驗過才搬進位。

**`overwrite` 預設拒絕**：`output_path` 已存在時，沒帶 `overwrite: true` 就直接失敗並具名該路徑，檔案不動。這是**行為變更**——舊版無條件覆寫。把同一路徑同時當 `output_path` 與 `verify_byte_equal_against`（問「這份腳本能不能逐位元組重建這份文件？」）**必須**帶 `overwrite: true`，因為那必然指向既有檔案。

`written` 只在真的 publish 了才出現；沒 publish 就整個欄位缺席，不會給你一個 `null`。

`slots` 是 strict mode：指定失敗（paraId 不存在、名稱不合法、重複）直接報錯且不寫檔，不會靜默降級。

#### 產物可讀嗎？先看 coverage

腳本有兩條 channel：typed DSL（可讀）與 raw（整個 XML part 逐字塞進一行）。**DSL 升級是 per-part 全有全無**——canonical minimal table 可用 typed `appendTable` 升級；只要 part 內任何一處（含不支援的 rich／foreign-form 表格、或缺 `w14:paraId` 的段落）無法以 typed 形式試重建 byte-equal，整個 part 才會落到 raw。判準細節與各原因的對應策略見 macdoc plugin 的 `swiftify` skill，不在此重複。

實測真實官方表單（`REC-O-01`）：`0.0% DSL (0 / 190479 XML bytes across 16 parts)`，產出 24 行 / 212 KB，其中 document.xml 那行約 118 KB。**可完美重播，但不可讀、不可手改、無法有意義 diff。**這是這一份文件的量測結果，不是「含表格就必然 0% DSL」的通則——`swiftify` skill 有 canonical table 成功升級的對照案例。

所以先跑 `get_script_coverage` 再決定期待值。4.3.0 起每個 raw part 都帶 `raw_reason`，說明它為什麼沒能升級（值原樣透傳，例如 `sibling-part`、`table`、`paragraph-no-paraId`、`byte-mismatch`，**不是封閉列舉**）。`word/document.xml` 的 `raw_reason` 是 `paragraph-no-paraId` 時，可以改走 `export_script` 帶 `paragraphs_only: true`，等同 CLI 的 `macdoc word reverse --paragraphs-only`，兩邊寫出的腳本逐位元組相同。代價要先講清楚：只匯出段落文字與 styleId，**省略表格等非段落內容、不保證 byte-equal**，所以對含省略內容的來源，`execute_script` 的 `verify_byte_equal_against` 會回報不符；來源旁有 oplog sidecar 時 MCP 會直接拒絕（CLI 會改匯出 sidecar）；`export_script` 會覆寫既有的 `output_path`（CLI 預設拒絕）。其他根因沒有這條備援路徑。完整工作流見 macdoc plugin 的 `swiftify` skill。

## Tips

1. **Track Changes is enforced by default.** `create_document` and `open_document` auto-enable track changes via `enforceTrackChangesIfNeeded`. Pass `track_changes: false` to `open_document` if you need to bypass enforcement (e.g., authoring tooling that controls revisions itself).
2. **Always save after modifications.** In-memory until `save_document`.
3. **Use `finalize_document` to save+close in one step** when done.
4. **Use styles for consistency** — `apply_style` over manual formatting.
5. **Check structure first** — `get_document_info` / `get_paragraphs` before editing.
6. **Export for AI processing** — `export_markdown` for easier text analysis.
7. **Direct Mode for quick inspection** — pass `source_path`, skip the open/close lifecycle.
8. **Pass integers, booleans and numbers as JSON types (binary 4.4.0+).** `"row_index": "3"` or `"bold": "true"` is now rejected with `Invalid parameter '<name>'`; before 4.4.0 such values were silently treated as absent and the default was applied. A parameter is validated whenever it is present, even when another argument means it would not be used. Whole-valued decimals (`3.0`) are accepted; `null` still means "not provided". String parameters are not yet checked this way: a wrongly typed or unknown enum value (e.g. `wrap_type: "bogus"`) still falls back to the default (PsychQuant/che-word-mcp#240).
9. **Out-of-range values are rejected instead of crashing the server (binary 4.4.0+).** Font sizes, spacing, margins, image sizes, list levels, table dimensions (≤ 63 columns, `rows × cols` ≤ 65,536) and similar values are checked against Word's limits. Before 4.4.0 an extreme value could terminate the server process and lose every open document's unsaved changes. `insert_floating_image` takes an integer EMU offset in `horizontal_position`／`vertical_position` and an alignment keyword in `horizontal_align`／`vertical_align`.

## Examples

### Contract Redline (Track Changes write side, v3.12.0)

```text
1. open_document(path: "/contracts/draft.docx", doc_id: "draft")
2. enable_track_changes(doc_id, author: "Reviewer A")
3. insert_text_as_revision(doc_id, paragraph_index: 5, position: 32,
                           text: " (subject to escalation)")
4. delete_text_as_revision(doc_id, paragraph_index: 7, start: 23, end: 31)
5. format_text(doc_id, paragraph_index: 9, bold: true, as_revision: true)
6. save_document(doc_id, path: "/contracts/draft-redlined.docx")

→ Word opens the file with proper <w:ins>/<w:del>/<w:rPrChange> markup,
  attributed to "Reviewer A", reviewable in the Review pane.
```

### Multi-author Review

```text
1. enable_track_changes(doc_id, author: "Author A")
2. insert_text_as_revision(...)             # → "Author A"

3. disable_track_changes(doc_id)
4. enable_track_changes(doc_id, author: "Author B")
5. insert_text_as_revision(..., author: "Author C")  # explicit override
6. insert_text_as_revision(...)              # falls back to "Author B"
```

### Fillable Form with Content Controls

```text
1. create_document(doc_id: "form")
2. insert_paragraph(doc_id, text: "Application Form", style: "Heading1")
3. insert_paragraph(doc_id, text: "Name: ")
4. insert_content_control(doc_id, paragraph_index: 1, type: "plainText",
                          tag: "applicant_name", placeholder: "Enter name...")
5. insert_paragraph(doc_id, text: "Date: ")
6. insert_content_control(doc_id, paragraph_index: 2, type: "date",
                          tag: "submission_date")
7. save_document(doc_id, path: "/forms/application.docx")
```

### Extract & Analyze

```text
1. open_document(path: "/document.docx", doc_id: "doc")
2. get_paragraphs(doc_id) + list_comments(doc_id) + get_revisions(doc_id)
3. close_document(doc_id)
4. export_markdown(source_path: "/document.docx", path: "/document.md") → analyze
```
