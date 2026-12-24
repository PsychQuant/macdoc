---
name: mdocx-author
description: |
  從零手寫 .mdocx.swift 腳本、用 macdoc word render 或 che-word-mcp 的
  execute_script 產生 .docx。第一版只教操作行（`// @op` 開頭、一行一個 JSON 操作），
  涵蓋段落版面、同一段裡混排粗體斜體與字型、外部超連結，以及寫完之後怎麼驗證。
  既有 .docx 轉腳本、填表與 byte-equal 驗證請用 swiftify。
  觸發詞：「手寫 mdocx」「從零寫 .mdocx.swift」「@op 操作行」「用腳本產生 Word 檔」
---

# mdocx-author：從零手寫 `.mdocx.swift`

## 和 swiftify 的分工

| skill | 管什麼 |
|---|---|
| `swiftify` | 已經有 .docx：docx → 腳本 → docx、具名 slot 填表、byte-equal 驗證 |
| `mdocx-author`（本 skill） | 還沒有 .docx：從零寫腳本，產生新文件 |

## 為什麼是操作行

`mdocx-grammar` 的 typed 寫法（例如 `Run("…", italics: true)`、`Hyperlink(to: .url(…))`、`extension WordStyle`）目前 `macdoc word render` 與 `execute_script` 都不收，會回「only String literals and inline atoms … are accepted」或「construct outside the canonical .mdocx transcoder grammar」（PsychQuant/macdoc#324）。只用操作行寫的腳本兩個入口都能執行，產出的 `word/document.xml` 逐位元組相同（2026-12-06 實測，CLI 0.17.0、che-word-mcp plugin 4.10.0）。

typed 寫法進解析器之後（#324），本 skill 改教 typed 寫法，操作行留給 typed 寫不出的部分。

## 腳本長什麼樣

整份腳本可以只有操作行與一般註解。每一行以 `// @op ` 開頭，後面接一個 JSON 物件，寫在同一行：

```swift
// 手寫示範：只用操作行
// @op {"op_id":"6F1C2A10-0000-4000-8000-000000000001","ts":"2026-12-11T00:00:00Z","op_type":"appendParagraph","source":"swift","paragraph":{"text":"研究報告","paraId":"10000001","alignment":"center","spacingLine":360}}
// @op {"op_id":"6F1C2A10-0000-4000-8000-000000000002","ts":"2026-12-11T00:00:00Z","op_type":"appendParagraph","source":"swift","paragraph":{"text":"","paraId":"10000002","indentLeft":720,"indentHanging":720}}
// @op {"op_id":"6F1C2A10-0000-4000-8000-000000000003","ts":"2026-12-11T00:00:00Z","op_type":"setRuns","source":"swift","target":"w14:paraId=10000002","runs":[{"text":"Smith, J. (2020). Title. ","preserveSpace":true},{"text":"Journal of Tests","italic":true},{"text":", ","preserveSpace":true},{"text":"12","italic":true,"bold":true,"fontAscii":"Times New Roman","fontHAnsi":"Times New Roman","sizeHalfPoints":24}]}
// @op {"op_id":"6F1C2A10-0000-4000-8000-000000000004","ts":"2026-12-11T00:00:00Z","op_type":"appendParagraph","source":"swift","paragraph":{"text":"","paraId":"10000003"}}
// @op {"op_id":"6F1C2A10-0000-4000-8000-000000000005","ts":"2026-12-11T00:00:00Z","op_type":"setParagraphContent","source":"swift","target":"w14:paraId=10000003","items":[{"kind":"run","run":{"text":"詳見 ","preserveSpace":true}},{"kind":"hyperlink","hyperlink":{"targetKind":"external","target":"https://example.com","relationshipId":"rIdLink1","runs":[{"text":"example.com"}]}}]}
// @op {"op_id":"6F1C2A10-0000-4000-8000-000000000006","ts":"2026-12-11T00:00:00Z","op_type":"addRelationship","source":"swift","part":"word/_rels/document.xml.rels","id":"rIdLink1","type":"http://schemas.openxmlformats.org/officeDocument/2006/relationships/hyperlink","target":"https://example.com","targetMode":"External"}
```

執行：

```bash
macdoc word render report.mdocx.swift --to-docx report.docx
```

MCP 那一面是 `execute_script`（`script_path`、`output_path`）。

## 每一行都要有的欄位

| 欄位 | 規則 |
|---|---|
| `op_type` | 操作名稱，見下方寫法表。**拼錯不會報錯**：不認得的名稱被當成未知操作略過，render 照樣成功（#324 的留言） |
| `op_id` | 必須是 UUID（例如 `6F1C2A10-0000-4000-8000-000000000001`），不是 UUID 會被拒絕。每行一個不同的值；固定寫死，重跑才會一樣 |
| `ts` | ISO-8601 時間，例如 `2026-12-11T00:00:00Z` |
| `source` | 寫 `"swift"` |

## id 規則

- **`paraId`** 是 8 位十六進位（`0`–`9`、`A`–`F`），範圍 `00000001` 到 `7FFFFFFF`，會寫進段落的 `w14:paraId`。同一份文件裡不能重複。**這兩項工具都不檢查**：超出範圍的值照樣寫出；重複時兩段都會寫出，之後的 `target` 只改到第一段。
- 之後要改同一段時，`target` 寫成 `"w14:paraId=<paraId>"`，例如 `"w14:paraId=10000002"`。
- 超連結的 `relationshipId`（例如 `rIdLink1`）由你自己取，同一份文件裡不能重複，並且要和 `addRelationship` 的 `id` 一致。

## 寫法表

### 段落與版面：`appendParagraph`

```json
{"op_type":"appendParagraph", …, "paragraph":{"text":"研究報告","paraId":"10000001","alignment":"center","spacingLine":360}}
```

| `paragraph` 欄位 | 對應 | 說明 |
|---|---|---|
| `text` | 段落文字 | 之後要用 `setRuns`／`setParagraphContent` 填內容時寫 `""`。**開頭或結尾有空白的文字不要寫在這裡**：`paragraph` 沒有 `preserveSpace` 欄位，改寫 `""` 再用 `setRuns` |
| `paraId` | `w14:paraId` | 見 id 規則 |
| `alignment` | `<w:jc w:val>` | `left`、`center`、`right`、`both`（左右對齊） |
| `spacingLine` | `<w:spacing w:line>` | 單位是 1/240 行：240 單行、360 一點五倍、480 雙行 |
| `spacingBefore`、`spacingAfter` | `<w:spacing w:before/after>` | 單位是 1/20 點（twip） |
| `indentLeft`、`indentRight` | `<w:ind w:left/right>` | 單位 twip，720 是 0.5 吋 |
| `indentFirstLine` | `<w:ind w:firstLine>` | 首行縮排 |
| `indentHanging` | `<w:ind w:hanging>` | 懸掛縮排（參考文獻常用：`indentLeft` 與 `indentHanging` 都寫 720） |
| `styleId` | `<w:pStyle>` | 本表的操作不會產生 `styles.xml`，見限制 |

### 同一段裡混排格式：`setRuns`

先用 `appendParagraph` 建一個 `text` 為 `""` 的段落，再用 `setRuns` 把它的內容換成一串 run：

```json
{"op_type":"setRuns", …, "target":"w14:paraId=10000002","runs":[{"text":"Smith, J. (2020). Title. ","preserveSpace":true},{"text":"Journal of Tests","italic":true}]}
```

| run 欄位 | 對應 |
|---|---|
| `text` | `<w:t>` 的文字 |
| `bold`、`italic` | `<w:b/>`、`<w:i/>` |
| `fontAscii`、`fontHAnsi` | `<w:rFonts w:ascii/w:hAnsi>`；中文字型另有 `fontEastAsia` |
| `sizeHalfPoints` | `<w:sz>`，單位半點：24 是 12 pt |
| `preserveSpace` | `xml:space="preserve"`。**文字開頭或結尾有空白的 run 一定要寫 `true`**，否則 Word 會把頭尾空白去掉 |

### 外部超連結：`setParagraphContent` ＋ `addRelationship`

兩行都要寫：

1. `setParagraphContent` 的 `items` 裡放一個 `"kind":"hyperlink"`，`hyperlink` 自帶 `relationshipId`、`targetKind: "external"`、`target`（網址）與 `runs`（顯示文字）。一般文字用 `"kind":"run"`。
2. 另加一行 `addRelationship`，`part` 是 `word/_rels/document.xml.rels`，`id` 和上面的 `relationshipId` 相同，`type` 是 `http://schemas.openxmlformats.org/officeDocument/2006/relationships/hyperlink`，`targetMode` 是 `External`。

少了 `relationshipId` 會失敗；只給 `relationshipId`、沒有 `addRelationship` 時會照樣寫出檔案，但 relationships 是空的，連結在 Word 裡會壞掉。

## 寫完之後怎麼驗證

1. **照 Word 的規則檢查頭尾空白。** pandoc 與預覽不會去掉 `<w:t>` 的頭尾空白，Word 會（沒有 `xml:space="preserve"` 時），所以看預覽發現不了。用下面的指令列出有問題的 `<w:t>`，有輸出就回去改：`setRuns` 的 run 補 `"preserveSpace":true`；`appendParagraph` 的 `text` 沒有這個欄位（寫了會被忽略），改成 `""` 再用 `setRuns` 填：

   ```bash
   unzip -p report.docx word/document.xml | grep -oE '<w:t>( [^<]*|[^<]* )</w:t>'
   ```

2. **再 reverse 一次，看是否拿回同樣的操作**（#336 的交換條件 2）：

   ```bash
   macdoc word reverse report.docx --to-mdocx back.mdocx.swift
   ```

   比對 `back.mdocx.swift` 裡的 `appendParagraph`／`setRuns` 行和你寫的是否相同，不管 `op_id`、`ts`、欄位順序、`"in":null`，以及 reverse 為其他 part 多出的 `carryPart` 行。2026-12-11 以 ooxml-swift 3.22.0 實測：`setRuns` 與帶版面欄位（`alignment`、`spacing…`、`indent…`）的段落會原樣拿回；沒有版面欄位的段落拿回的是等價的 typed 寫法，例如 `Paragraph(id: "10000002") { "" }`，不是 `appendParagraph` 行，核對 `id` 與文字相同即可；**含超連結的文件不會**，`word/document.xml` 整份落在 raw channel（原因 `hyperlink`），拿回的是一行 `carryPart`，這一步對含超連結的文件不適用。

3. 交出去之前在 Word 裡打開看一次（見限制第 1 點）。

## 限制

1. **沒有 `styles.xml`。** 用本檔寫法表裡的操作產生的 .docx 只有 `[Content_Types].xml`、`_rels/.rels`、`word/_rels/document.xml.rels`、`word/document.xml` 四個 part；在 Word 裡的樣子（預設字型、字級、段落間距）還沒確認過（#336 的 C2）。`styleId` 指到的樣式不存在。另有 `defineStyle` 操作會產生 `styles.xml`，本版還沒教。
2. **失敗訊息裡的 op 編號對不到腳本的行號**（PsychQuant/ooxml-swift#261）。腳本出錯時，用二分法拿掉一半的操作行縮小範圍。
3. **MCP 的錯誤訊息沒有原因**（PsychQuant/che-word-mcp#325）。要看原因就改用 CLI 的 `macdoc word render`。
4. **沒有放圖的操作**，也沒有 typed 的圖片元素（#324 的留言）。
5. **拼錯的名稱不會報錯**：`op_type` 拼錯，整行被略過；`paragraph`、`run` 裡的欄位拼錯（例如把 `italic` 寫成 typed 寫法的 `italics`、把 `sizeHalfPoints` 寫成 `fontSize`），那個欄位被忽略。render 成功不代表每一行都生效，請照上面的步驟驗證。
