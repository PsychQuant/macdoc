---
name: macdoc
description: |
  macOS 原生文件處理 CLI 工具的使用指南。
  當需要做格式轉換（SRT→HTML、MD→HTML、DOCX→MD）、
  SRT 逐字稿處理，或檢查、修正 .bib 參考文獻檔時使用。改完 .bib 檔之後，用它驗證 APA 7 欄位。
  文字辨識（OCR）已移交 bestOCR（macdoc#145），
  提到 OCR 時請改用 bestocr 相關 skill。
  觸發詞：「macdoc」「轉換格式」「逐字稿轉HTML」「驗證 bib」「檢查參考文獻」「修正 bib」「跟 Zotero 比對」
---

# macdoc — macOS 原生文件處理 CLI

安裝位置：`~/bin/macdoc` — **plugin 自動安裝**（session-start hook 在背景下載 signed release 並驗證 sha256 + Developer ID，剛更新 plugin 的前幾分鐘可能還是舊版，用 `macdoc --version` 確認；arm64。Intel 從原始碼建置）
原始碼：https://github.com/PsychQuant/macdoc

## 子命令總覽

| 子命令 | 用途 | 常用場景 |
|--------|------|---------|
| `convert` | 格式轉換 | SRT→HTML、MD→HTML、DOCX→MD |
| `ocr` | （已移除 #145）| 文字辨識改用 bestocr |
| `config` | 設定管理 | AI CLI 工具、OCR host/model 預設值、文件格式 profile |
| `pdf` | PDF→LaTeX；空白表單疊印與逐像素比對（`pdf form-skeleton`／`form-fill`／`visual-diff`，CLI 0.17.0+） | 學術 PDF 處理（較少用）；在只有 PDF 的空白表單上打字並證明原表沒被動到 |
| `bib` | BibLaTeX→APA；檢查與修正 `.bib`（CLI 0.18.0+） | 參考文獻格式轉換；改完 `.bib` 之後驗證 |
| `docx` | 依 manifest 修改 .docx（`docx apply`／`plan`／`verify`／`diff`）；依 schema 檢查（`docx validate`，需要 1.15.2 之後的 CLI） | 改完 .docx 之後，確認改動的地方符合 WordprocessingML |
| `word` | docx ⇄ `.mdocx.swift` 腳本；表單整理（`word form`，CLI 0.17.0+） | 把文件變成可重播的重建腳本、再放回 docx；填好的官方表單統一字級、置中與方框 |

---

## convert — 格式轉換

```bash
macdoc convert --to <format> [options] <input>
```

### 支援格式

| --to | 說明 | 範例 | Backend |
|------|------|------|---------|
| `html` | 轉 HTML | SRT→逐字稿網頁、MD→講義網頁 | swift-markdown |
| `md` | 轉 Markdown | DOCX→MD | ooxml-swift |
| `docx` | 轉 Word | MD→DOCX | word-builder-swift |
| `pdf` | 轉 PDF — MD 來源 | MD→PDF：GFM 排成 A4 分頁，不需要外部工具；本機點陣圖嵌入，網路圖片不下載、改顯示替代文字（CLI 1.15.0+） | md-to-pdf-swift（內建） |
| `pdf` | 轉 PDF — HTML 來源 | HTML（含 CSS / `@page` / page-break / grid）→ PDF，**完整保留排版** | **playwright Chromium** |
| `json` | 轉 JSON | BIB→JSON：APA 7 書目（只有 `.bib` 來源） | bib-apa-to-json-swift |

**HTML→PDF 路徑前置需求**:

```bash
pip install playwright && playwright install chromium
```

完整 CSS / `@page` rule / `page-break-*` / CSS Grid 都正常保留 — **不要**為了避開「textutil 洗 CSS」而繞道用 `chrome --headless` 或 `wkhtmltopdf`,macdoc 已內建 playwright 路徑（#69 實作）。

### 常用選項

| 選項 | 說明 |
|------|------|
| `--output <path>` | 輸出檔案路徑 |
| `--full` | 輸出完整 HTML 文件（含 `<head>`），不只是 fragment |
| `--css light` | SRT 轉 HTML 時用淺色主題 |
| `--css dark` | SRT 轉 HTML 時用深色主題（SRT／note 不帶 `--css` 時的預設，CLI 0.11.0+；bib 不帶時是 `web`）|
| `--hard-breaks` | 軟換行視為硬換行 |
| `--frontmatter` | 包含 YAML frontmatter |
| `--html-extensions` | MD 中保留 `<u>/<sup>/<sub>/<mark>` |
| `--images-within-folder` | MD 轉 PDF 只嵌入 Markdown 檔所在資料夾（含子資料夾）裡的圖片，其他的改顯示替代文字並警告（需要下一版 CLI） |
| `--image-ppi <n>` | MD 轉 PDF 時，擺放後每英寸像素數超過 n 的圖縮到 n，沒有透明部分的存成 JPEG（需要下一版 CLI；不帶時保留全部像素） |
| `--article` | HTML→MD 只輸出文章正文（沒有選單與頁尾），公式轉成 `$…$`／`$$…$$`；轉不了的公式保留原始內容並列在 stderr，找不到正文時失敗；用單一 `$` 當界線的公式不轉也不列出（需要比 1.15.2 新的 CLI，1.15.2 以前都沒有這個旗標）|
| `--profile inherit\|official` | 轉 DOCX 時套用的文件格式 profile（CLI 0.9.0+；見下方 `config document`）|
| `--document-config <path>` | 改用指定的文件設定檔（CLI 0.9.0+）|

### 常用工作流

#### HTML（含完整 CSS / 排版）→ PDF

```bash
# HTML（含 @page / page-break / grid / 自訂 fonts）→ PDF，CSS 完整保留
macdoc convert --to pdf styled-quote.html --output quote.pdf
```

前置需求:`pip install playwright && playwright install chromium`。

**不要繞道**用 `chrome --headless` / `wkhtmltopdf` — macdoc 已內建 playwright 路徑（#69 實作）。

#### Markdown → PDF（CLI 1.15.0+）

```bash
# 不帶 --output 時寫到 notes.pdf；版面固定是 A4、預設主題
macdoc convert --to pdf --output notes-print.pdf notes.md
```

不需要外部工具。這條路徑不接受 `--css`、`--full`、`--frontmatter`、`--hard-breaks` 等格式選項，帶了會點名拒絕。沒嵌入的圖片、沒寫入的連結（`http`／`https`／`mailto` 以外的 scheme）與超過一頁的表格列，各在 stderr 印一行警告，轉換仍然成功。以下三項從下一版 CLI 開始（1.15.2 以前沒有這些限制）：連結的 scheme 只准上面三種；巢狀超過 256 層的文件以錯誤結束（清單每一層算兩層）；超過 134,217,728 像素的圖改顯示替代文字並警告。要自己控制 CSS 時，先轉 HTML 再走上面的 HTML → PDF。

#### SRT → 可搜尋的逐字稿 HTML

```bash
# 1. 轉換
macdoc convert --to html --css light --full --output transcript.html input.srt

# 2. 注入搜尋和說話者篩選功能（需要 inject-search.py）
python3 inject-search.py transcript.html --speakers "鄭老師:鄭老師,學生名:學生名"
```

`inject-search.py` 位於每個 handout 目錄下。

#### MD → 講義 HTML

```bash
macdoc convert --to html --full --output lecture.html notes.md
```

產出的是裸 HTML，需要手動替換 `<head>` 加入 CSS 連結和 lecture-header。

#### DOCX → Markdown

```bash
macdoc convert --to md --output output.md input.docx
```

---

## bib — 檢查與修正 .bib（CLI 0.18.0+）

```bash
macdoc bib validate refs.bib [--key <key>]      # 缺少的欄位、作者格式；有錯誤時結束碼 1，只有警告時 0
macdoc bib fix refs.bib [--key <key>]           # 顯示會怎麼改，不寫入
macdoc bib fix refs.bib --key <key> --apply     # 寫回檔案
macdoc bib diff-zotero refs.bib [--database <zotero.sqlite>]   # 與本機 Zotero 比對，只讀取
```

- **新增、修改、刪除、查詢沒有子命令**：`.bib` 是純文字，直接讀寫檔案，改完跑 `validate --key`。
- **把 APA 純文字文獻變成條目**也是自己寫，寫完同樣跑 `validate --key`。
- `fix` 會把作者的名字縮成字首（`Jane Doe` → `Doe, J.`）。要保留全名的檔案，先看過不帶 `--apply` 的結果。
- 條目裡有註解、縮寫（`month = jan`）、重複的欄位或以 `#` 相接的值時，`fix` 不改那一筆並會說明，請手動修改。
- `.bib` 是連結時，`fix --apply` 改的是它指向的檔案（CLI 1.15.2+；更早的版本會把連結換成一般檔案，真正的檔案沒有改）。
- 這些子命令取代 `che-biblatex-mcp`（PsychQuant/macdoc#379）。

---

## word — docx ⇄ `.mdocx.swift` 腳本

兩個子命令構成一個封閉迴路：`reverse` 把 docx 變成重建腳本，`render` 把腳本放回 docx。

```bash
# docx → 腳本
macdoc word reverse form.docx --to-mdocx form.mdocx.swift [--coverage] [--force]

# 腳本 → docx（--verify-against 才會驗證，預設不驗）
macdoc word render form.mdocx.swift --to-docx rebuilt.docx [--verify-against form.docx] [--force]
```

> ⚠️ **以下兩項需要 macdoc CLI 0.7.0 以上**（已發布）。留在 0.6.0 的話：輸出檔已存在時會被無條件覆寫，驗證失敗會在原檔已被破壞之後才回報，且 `--to-docx` 指向既有目錄再加 `--force` 會把整個目錄換成一個檔案。見 PsychQuant/che-word-mcp#180 / #181、PsychQuant/ooxml-swift#109。

**輸出檔已存在時預設拒絕**，要 `--force`。**驗證失敗什麼都不寫出**——輸出路徑保持原狀，也不會印「已寫入」（重建結果先落在同目錄的暫存路徑，驗過才搬進位）。這兩個保證都由 CLI 與 MCP 共用的入口提供，兩面行為一致。

| 選項 | 屬於 | 說明 |
|------|------|------|
| `--coverage` | reverse | 印 per-part 的 DSL/raw 覆蓋率報告 |
| `--slot <name>=<paraId>` | reverse | 指定段落成為腳本的具名參數（strict，不推斷）。文件落在 raw channel 時（含複雜表格的官方表單常見；以 `--coverage` 或腳本裡的 `// @slot-raw` 為準），slot **需要 0.8.0+**：0.7.0 的 render 不報錯，而是輸出沒填值的模板（見 swiftify skill）|
| `--paragraphs-only` | reverse | 退回舊的段落反向（**無** byte-equal 保證）；MCP 對應 `export_script` 的 `paragraphs_only`（che-word-mcp 4.3.0+）|
| `--from-oplog` | reverse | 強制用 oplog sidecar |
| `--verify-against <docx>` | render | 對照參考檔做 byte-equal 驗證；**不給就不驗** |
| `--profile inherit\|official` | render | 驗證與發布前套用文件格式 profile；**不給就不讀設定檔、照腳本重播**（CLI 0.9.0+）|
| `--force` | 兩者 | 先檢查精確目標並取得使用者對該檔案的明確事前同意，才可覆寫；不給就拒絕且不動既有檔案 |

完整的覆寫同意邊界與使用新路徑的工作流見 [`swiftify`](../swiftify/SKILL.md) skill。

### 這條迴路保證什麼、不保證什麼

**保證**：byte-equal 重播。`--verify-against` 通過就代表重建出的每個 XML part 與參考檔逐位元組相同。

**不保證**：產物可讀。腳本有兩條 channel——typed DSL（可讀）與 raw（把整個 XML part 逐字塞進一行 `// @op`）。**DSL 升級是 per-part 全有全無**：canonical minimal table 可用 typed DSL 表示，但仍須整個 part 的其他內容都受支援且試重建 byte-equal 才會升級；不支援的 rich／foreign-form table 可能讓整個 `word/document.xml` 留在 raw。明確選 `--paragraphs-only` 則會省略所有表格。

歷史實測樣本 `REC-O-01` 的結果如下；這是該份文件的量測，不是「含一個表格必為 0%」的規則：

```
--- Aggregate: 0.0% DSL (0 / 190479 XML bytes across 16 parts) ---
```

產出是 24 行 / 212 KB，其中 `word/document.xml` 那一行就佔約 118 KB。**它能完美重播，但不能讀、不能手改、也無法有意義地做版控 diff**（改一個字會讓整條 118 KB 的行重新 escape）。

所以**先跑 `--coverage` 再決定期待值**——不要因為文件看起來簡單就假設會拿到可讀的 Swift。

> 完整工作流（含 slot 填寫與 MCP 對應工具）見 [`swiftify`](../swiftify/SKILL.md) skill；本節只是命令參考。

### word form — 表單整理（CLI 0.17.0+）

render 填好值之後，範本本身的不一致（欄位字級 9／11／12 pt 混用、註解文字樣式、首行縮排、分散對齊、儲存格沒垂直置中、多餘空段落、方框跟 Latin 字同 run 而變小）會原樣留在輸出。`word form` 在 render **之後**整理這些，只改 `word/document.xml` 裡被點名的元素，其他 part 的內容逐位元組不變（zip 容器本身重新寫出）；不經 typed 模型，所以落在 raw channel 的表單也不會被改寫正文（PsychQuant/macdoc#249）。

```bash
# 列出每個帶 w14:paraId 的段落與類型（stdout：paraId<TAB>類型<TAB>前 30 字）
macdoc word form classify filled.docx
# --grid：類型與文字之間多一欄儲存格的格線位置（t1:r2c3，合併儲存格寫範圍），給 --table-defaults 用
macdoc word form classify --grid filled.docx

# 整理（輸出已存在時預設拒絕，要 --force）
macdoc word form apply filled.docx --to-docx final.docx \
  --field <paraId> --field <paraId> [--field-size 12] \
  --table-defaults <paraId>=col:2,4 --table-defaults <paraId>=col:2-4/row:3 \
  --checkbox-font 標楷體 --tick-list <paraId> \
  --insert-after <paraId>=<文字> --remove <paraId> --remove-table <paraId> --truncate-from <paraId>
```

`classify` 只列出 `w14:paraId` 是 8 位十六進位的段落，其他值（損壞或刻意構造的檔案）不印出、只在 stderr 計數；沒有 `w14:paraId` 的段落也不列出，stderr 另有一行寫出數量，並建議用 Word 另存成新的 .docx 後再執行 `classify`（需要 1.15.2 之後的 CLI，PsychQuant/macdoc#373）；前 30 字裡，tab、換行與其他控制字元、行／段分隔符、雙向文字控制字元都換成空白。`word/numbering.xml` 不是合法 XML（以 XML parser 判定）時，只停用 `list-checkbox` 判定，其餘照常列出，stderr 會說明；`word reverse --slot` 遇到同樣情況也會印同一行說明。

類型是封閉列舉，依結構判定（依序取第一個符合的）：`list-checkbox`（段落自己的 `w:numPr` 指到的清單層級文字是方框）、`checkbox-line`（段落文字含 □ ■ ☐ ☑ ☒）、`table-field`（最近的容器是表格儲存格，標籤格與填寫格都是這一類；穿過內容控制項計算，儲存格裡文字方塊內的段落不算）、`body`（其餘）。**提示行不是類型**——「說明：」這類段落結構上和內文一樣，只能用 `--remove` 明確點名。

| 選項 | 做什麼 | 什麼情況拒絕 |
|------|--------|-------------|
| `--field <paraId>` | 去掉段落樣式與縮排、靠左、段落標記與每個 run 同一字級、所在儲存格垂直置中、刪同格的空段落（只有空 run 與 `w:proofErr` 才算空；書籤、修訂、欄位、圖等都算內容，段落自己帶清單編號（`w:numId` 為 0 的除外）或段落標記修訂的也算；被其他選項點名的段落不刪；格內有巢狀表格、內容控制項或 `w:customXml` 時不刪，這樣留下空段落時 stderr 會註明是哪一欄、哪一種結構）；欄位段落裡內容控制項既有的 `w:sdtPr/w:rPr` 也設成同一字級。字級與字型插在 `w14:` 等擴充元素之前 | 段落不在儲存格內（文字方塊裡的段落即使方塊在儲存格中也拒絕） |
| `--table-defaults <paraId>=<選取>` | 整張表的填寫欄一次照 `--field` 處理（PsychQuant/macdoc#250）。`<paraId>` 是表格裡任一段落（巢狀表格就指那張巢狀表）；`<選取>` 是 `col:<欄>`、`row:<列>` 或 `col:<欄>/row:<列>`（交集），欄列號從 1 開始，逗號分隔，可寫 `A-B` 或 `A-`（到最後）。欄是**格線欄**（`w:gridBefore`、`w:gridSpan`），不是每列的第幾格，用 `classify --grid` 查看；垂直合併的儲存格涵蓋它延續的每一列，延續格不算一格。整格落在選取範圍內的才是填寫欄，取它有內容的段落（全空時取第一段），和 `--field` 合併、共用字級、一起做衝突檢查；完全在外的標籤欄不動；只有一部分在範圍內的儲存格（例如橫跨全表的標題列）不動，列在 stderr。同一張表點名多次取聯集（例如 `col:2,4` 加 `col:2-4/row:3` 處理跨三欄的地址欄）；stderr 印每個選取處理了幾格 | 段落不在表格裡，或在表格裡的文字方塊裡；格線無法判讀（`w:gridSpan`／`w:gridBefore` 不是合法數字、舊式 `w:hMerge`、無法辨識的 `w:vMerge`、上方沒有對應合併格的延續格）；欄號或列號超出這張表；這個選取沒有任何一格整個落在範圍內；有內容的填寫格段落沒有 `w14:paraId`（全空且沒有 paraId 的格、沒有段落的格不動並列在 stderr，選取的填寫格全是這種格時拒絕）；語法錯誤（用法錯誤，引用寫錯的值）；選到的段落被 `--remove` 點名等，同 `--field` 的衝突 |
| `--field-size <pt>` | 填寫欄字級，0.5 為單位；省略時取指定欄位（含 `--table-defaults` 選到的段落）字級的眾數、同票取大，選定值印在 stderr | 不是 1–1638 之間 0.5 的倍數；省略時指定欄位都沒有明確字級；沒有搭配 `--field` 或 `--table-defaults`（用法錯誤） |
| `--checkbox-font <字型>` | 本文（`word/document.xml`；頁首、頁尾、註腳不處理）只含一個 `w:t` 的 run 裡的方框拆成獨立 run，四種 script 都用該字型，其他格式（含字級，所以各方框仍是原本的大小）保留；另含其他內容、需要拆開卻帶有格式修訂（`w:rPrChange`）、或在原生核取方塊內容控制項（`w14:checkbox`）裡的 run 不動並在 stderr 計數 | 字型名稱空白 |
| `--tick-list <paraId>` | 方框是清單符號時（文字 slot 換不到）：拿掉清單編號，前面加 ■，格式取第一個有文字的 run；清單層級帶來的縮排與符號後的間隔不保留 | 段落沒有自己的 `w:numPr`，或 `w:numId` 是 0 |
| `--insert-after <paraId>=<文字>` | 在錨點後插入一段，沿用錨點的段落格式（去掉清單編號、分節符、段前分頁、修訂標記）與第一個有文字的 run 的格式；同一錨點多次依序接續；錨點自己帶分節符時，分節符移到最後插入的段落，插入的內容留在錨點那一節；文字裡的換行與 tab 照字面寫入 | 文字含 XML 1.0 不允許的字元 |
| `--remove <paraId>` | 刪除段落；段落裡的書籤、註解範圍、移動範圍、權限範圍等標記，另一半不在這次要刪的範圍（所有 `--remove` 段落加上截斷範圍）裡、或沒有另一半的，留在原處（在儲存格或文字方塊裡、後面已經沒有留下的區塊時，移到前面最近一個留下的段落結尾），兩半都要刪的一起刪 | 儲存格（或文字方塊）唯一的段落；刪掉後儲存格會以表格結尾；同一格裡要刪的幾段合起來是全部的段落，或一起刪完會以表格結尾（多段一起判斷，錯誤訊息列出造成問題的段落）；帶分節符的段落；會把一個欄位（`w:fldChar` 的開頭、分隔、結尾）拆開，跨段落的欄位要把開頭、分隔、結尾所在的段落都列入 `--remove` 才能整個刪；含有註解的引用（`w:commentReference`）而註解範圍沒有一起刪；要保留的標記本身、它外層被刪的元素或要移入的段落帶 Markup Compatibility 標記（`mc:Ignorable` 等屬性，或 `mc:AlternateContent` 這類元素，Word 的文字方塊就包在裡面）；違反下方的本文層結構規則。儲存格的段落數穿過內容控制項（`w:sdt`）與 `w:customXml` 計算 |
| `--remove-table <paraId>` | 刪除段落所在的整張表格（同一張表被點名幾次都只刪一次）；表格裡另一半留下的書籤等範圍標記留在表格原本的位置；表格裡有自帶分節符的段落時拒絕，否則不改任何分節設定，表格後面帶分節符的段落照留 | 段落不在表格裡；段落在文字方塊裡（文字方塊外面的表格不算它的表格）；段落最近的表格巢狀在儲存格或文字方塊裡；表格裡有自帶分節符的段落；表格裡的段落被其他選項點名；表格在 `--truncate-from` 會截掉的範圍內；會把欄位拆開、讓註解失去引用，或要保留的標記受 Markup Compatibility 標記影響（同 `--remove`） |
| `--truncate-from <paraId>` | 從本文這一段刪到結尾，被刪範圍裡第一個有效的分節設定（不含修訂歷史裡的舊設定）成為本文最後的分節設定；保留內容的最後一個區塊是自己帶分節符的段落時（從某一節的第一段截斷），改用那個分節設定，不留下空白的最後一節；最後一個區塊是表格、`w:altChunk` 等其他內容時不搬（書籤、註解範圍這類標記不算區塊）；被刪範圍裡的範圍標記，另一半在保留內容裡（或沒有另一半）的移到保留內容的結尾、最後的分節設定之前 | 不是 `w:body` 的直屬段落；是本文第一個元素；之前的內容全部列在 `--remove` 裡；會把一個欄位拆開；會刪掉註解的引用而註解範圍留在保留內容裡；要移到結尾的標記本身或外層被刪的元素帶 Markup Compatibility 標記；違反下方的本文層結構規則（保留內容會以表格結尾時改成補一個空段落） |

**全有全無**：所有 paraId 先對照原檔驗過（恰好一個 `w:p` 帶它）；被 `--remove` 的段落又被其他選項點名、被點名的段落位在要刪的段落裡（例如文字方塊）、或落在 `--truncate-from` 會截掉的範圍內，都整次拒絕。輸出已存在時預設拒絕；不支援排他 rename 的磁碟（exFAT、FAT）改用「存在檢查 + rename」，指向不存在目標的 symlink 也算已存在；暫存檔寫在輸出目錄旁權限 0700 的暫存資料夾裡（程序被強制終止時這個隱藏資料夾會留下，可自行刪除），輸出檔沿用輸入檔的權限；`--force` 遇到 symlink 時取代的是 link 本身，不寫入它指向的檔案。之後依固定順序執行 field（含 `--table-defaults` 選到的段落）→ tick-list → insert → checkbox-font → remove（段落與表格）→ truncate；任何一步失敗（包括前一步讓後一步的條件不再成立）都整次不寫檔，輸出路徑維持原狀。**本文層的結構**（`--remove`、`--remove-table`、`--truncate-from` 合起來判斷，原檔本來就是這樣的不擋，PsychQuant/macdoc#250）：原本被表格以外的區塊隔開的兩張表，刪完後會緊鄰（Word 會把它們併成一張）時拒絕，原本就緊鄰的表格之間可以刪；本文刪到沒有內容時拒絕；本文原本以段落結尾、刪完會以表格（或 `w:altChunk` 等其他區塊）結尾時，在最後、緊接最後的分節設定之前補一個空段落並在 stderr 註明；沒有截斷時，保留的最後一段帶分節符、本文另有最後的分節設定，而那一段之後的區塊都被刪掉時（最後一節會沒有內容）拒絕。`word reverse --slot` 在 full-fidelity 模式下會為 `table-field`、`checkbox-line`、`list-checkbox` 的 slot 各印一行 note，指出對應的選項（CLI 0.18.0 起只在腳本寫出之後印，同一類超過 5 個時合併成一行，PsychQuant/macdoc#332）。讀取上限（兩個命令都適用）：封裝最多 10,000 個 entry、解壓後 512 MB（`classify` 只解壓並計算 `word/document.xml` 與 `word/numbering.xml`）；entry 名稱以 `/`、`\` 或磁碟機代號（英文字母加 `:`）開頭，或任一段是 `..` 時整次拒絕（名稱逐個 Unicode scalar 判讀）；XML part 最多 257 層巢狀、5,000,000 個 tag；字元參照只接受純數字（十進位，或小寫 `x` 後的十六進位）且落在 XML 1.0 允許的字元範圍，其餘照原文保留（PsychQuant/macdoc#252）。MCP 那一面從 che-word-mcp 4.10.0 起有對應的 `classify_form` 與 `apply_form`（PsychQuant/che-word-mcp#300）。已知限制：只認 □ ■ ☐ ☑ ☒ 五個方框字元，符號字型（如 Wingdings）私用區的方框不算；沒有 `w14:paraId` 的段落無法點名；`--table-defaults` 的欄號是格線欄，不規則的表單上不一定等於在 Word 裡數到的欄，先用 `classify --grid` 查看；工具不從內容判斷哪一格是填寫欄（PsychQuant/macdoc#250）；`--remove-table` 只刪本文層的表格，儲存格裡的巢狀表格變得緊鄰不檢查；表格是本文層內容控制項裡唯一的內容時，刪掉後留下空的內容控制項；空段落判定只看段落自己的 `w:numPr`，樣式繼承來的編號看不到（PsychQuant/macdoc#260）；行內的內容控制項也會讓整格不清空段落（PsychQuant/macdoc#261）；整個落在被刪範圍裡的註解連同引用一起刪掉，`word/comments.xml` 裡的條目留著不改。

---

## docx validate — 依 schema 檢查（需要 1.15.2 之後的 CLI）

```bash
# 檢查整份
macdoc docx validate out.docx --schemas ~/ecma376/xsd
# 只報改動前的檔案沒有的問題
macdoc docx validate out.docx --original in.docx --schemas ~/ecma376/xsd
```

檢查元素順序、必要的子元素與屬性、屬性值，印出 part、位置與原因（PsychQuant/macdoc#354）。有問題，或應該檢查的 part 無法檢查時，以非 0 結束。

- **要先自備 schema**：macdoc 不附。從 [ECMA-376 頁面](https://ecma-international.org/publications-and-standards/standards/ecma-376/)下載**第 5 版的 Part 4**，解開裡面的 `OfficeOpenXML-XMLSchema-Transitional.zip`；沒給 `--schemas` 時讀 `~/.config/macdoc/schemas/docx`。使用者沒有這些檔時，先請使用者下載，不要略過這一步就說檢查過。
- **通過不代表 Word 打得開**，只能說符合 schema。
- **`--original` 分不出同類的錯**：比對看元素與問題種類，不看位置。原檔的錯修好、別處又出現同類的錯時，會算在「原檔本來就有的問題」裡，結束碼是 0。這個數字不是 0 時，不加 `--original` 再跑一次，就會列出全部的位置。
- 不檢查的內容：Word 自己的延伸元素（`w14` 等）、`mc:Ignorable` 標示的內容、給新版 Word 的 `mc:Choice`（改查 `mc:Fallback`，輸出會說明）、不屬於 WordprocessingML 的 part（佈景主題、自訂 XML）。

---

## pdf — 表單疊印與逐像素比對（CLI 0.17.0+）

在只有 PDF 的空白表單上疊印文字。原表不經過 TeX：打的字編成一張疊印層，1:1 蓋到原表的副本上，再逐像素檢查原表沒被動到。需要 `xelatex`。Word 表單（.docx）不走這條路，用上面的 `word`／`word form`。

```bash
# 1. 從空白表單產生 .tex 疊印骨架（單位 bp、原點在頁面左上；每個印刷標籤一個欄位巨集與一行以 % 開頭、尚未啟用的 \at）
macdoc pdf form-skeleton --pdf blank.pdf --output filled.tex

# 2. 編輯 filled.tex：在 settings 區填欄位巨集（\FieldA、\FieldB…），
#    再把對應的 \at 那一行開頭的 % 拿掉，並把座標移到填寫處

# 3. 編疊印層 → 蓋到原表副本 → 五項逐像素檢查（預設寫出 .tex 同名的 .pdf，精確 A4）
macdoc pdf form-fill filled.tex --diff-dir diff/

# 任意兩份 PDF 第一頁的逐像素比對（有號 RGB 差值，不設門檻）
macdoc pdf visual-diff --original blank.pdf --reproduced filled.pdf --overlay overlay.pdf
```

| 命令與選項 | 作用 |
|---|---|
| `form-skeleton --pdf <表單> [--output <tex>]` | 用 PDFKit 讀印刷標籤，寫出骨架；不給 `--output` 時寫到 stdout，給了而檔案已存在時不覆寫。接近 A4 的表單用 `a4paper`，其他用原表尺寸。同一條基線上沒有空白分隔的標籤，位置只是參考 |
| `form-fill <tex> [--output <pdf>]` | xelatex 編疊印層兩次，再把它蓋到原表副本上（原表內容逐字複製，不重畫）；`--output` 必須是檔案，不能是資料夾、符號連結、原表或 .tex 本身 |
| `form-fill --page a4\|original` | `a4`（預設）把接近 A4 的原表對齊左上、校正成精確 A4，不縮放；被裁掉的邊條上有墨就拒絕。`original` 保留原表尺寸 |
| `form-fill --diff-dir <資料夾>`、`visual-diff --diff-dir <資料夾>` | 寫出 `diff_signed.png`、`diff_abs.png`、`diff.bin`、`report.json` |
| `visual-diff --overlay <pdf>` | 給了才跑五項疊印檢查；疊印層是只含打字內容的 PDF，在 .tex 所在資料夾執行兩次 `xelatex -jobname=overlay filled.tex` 編出（不加 `-jobname` 會寫成 `filled.pdf`，蓋掉成品） |
| `visual-diff --preserve x0,y0,x1,y1` | 必須完全不變的區域（bp，原點左上），可重複；區域超出頁面就算不通過 |
| `--dpi <數值>`、`form-fill --engine <名稱或路徑>` | 驗證用的算繪解析度（預設 144）；TeX 引擎（預設 `xelatex`） |

**五項檢查**全部為 0 才以 0 結束：疊印以外的差異、原表變亮、疊印壓到原表、裁掉的邊條有墨、打的字沒進成品。檢查沒過時成品仍會寫出，供檢視。`visual-diff` 沒給 `--overlay` 也沒給 `--preserve` 時，檢查兩頁尺寸相同而且內容完全相同。

**會被拒絕的情況**：多頁、旋轉、帶註解（連結、表單欄位）的原表；疊印層與成品尺寸不同、繪圖超出頁緣、帶註解；疊印層有寫在節點外的文字（不會印出；多打的 `;` 也算）；疊印層的字型缺字（xelatex 會把那些字略過，要換成有那些字的字型，例如 `\setCJKmainfont`）；路徑含 TeX 會誤讀的字元（`\ { } % # ^`、控制字元）。

**填寫時要注意**：

- 骨架裡每個標籤的 `\at` 行開頭都有 `%`，還沒啟用。只填 settings 區的 `\FieldX`、沒有拿掉那一行開頭的 `%`，什麼都不會印出來，而檢查照樣通過（檢查比對的是疊印層本身）；填完打開成品看一次（PsychQuant/macdoc#245）。
- 值會經過 TeX：`~` 變成空格、`--` 變成 en dash、連續空白併成一個、xeCJK 會去掉中文字之間的空格，都沒有警告。要印出這些字元請用 TeX 的寫法（例如 `\textasciitilde`）或全形字元。
- 多行欄位用 `\atbox{x}{y}{寬}{字級}{文字}`，在寬度內自動換行。
- .tex 視為可信任的輸入：TeX 能讀使用者能讀的任何檔案，只編自己寫的或看過的疊印層。

`macdoc pdf compare --original a.pdf --reproduced b.pdf`（PDF→LaTeX 的比對）另外列出頁面幾何：各頁尺寸、是否為精確 A4、尺寸不同的頁。

---

## ocr —（已移除，改用 bestOCR）

`macdoc ocr` 已於 2026-08-07 移除（macdoc#145）：通用文字辨識的所有權歸
bestOCR（PsychQuant/bestOCR）單點——引擎選擇、版本紀錄、evidence 慣例都在
那邊維護。現在執行 `macdoc ocr` 會印遷移訊息並以 exit 2 結束。

```bash
bestocr run <input>                          # 單檔 OCR
bestocr recommend --doc-type scanned_doc     # 不確定用哪個引擎時（換成你的文件類型）
bestocr consensus <input>                    # 高價值文件的多引擎互核
```

pdf-to-latex 管線內部的頁級 OCR 不受影響（那是管線零件，不是通用辨識入口）。

## config — 設定管理

設定檔存在 `~/.config/macdoc/config.json`。

### config ai — AI CLI 工具設定

```bash
macdoc config ai detect                  # 偵測本機已安裝的 codex/claude/gemini
macdoc config ai list                    # 顯示目前設定
macdoc config ai set transcription codex # 設定 one-shot 轉寫預設後端
macdoc config ai set agent claude        # 設定 agentic 後端
```

`detect` 只覆寫偵測到的三個欄位（`available`／`transcription`／`agent`），不會動 `config ocr` 的設定（CLI 0.12.0+；更早的版本會把 OCR host／model 打回預設值）。三個子命令都支援 `--config <path>` 指向別的設定檔。

### config ocr — OCR host/model 設定（v1.1+）

| 子命令 | 用途 |
|--------|------|
| `list` | 顯示目前 OCR 設定（含 profile 列表） |
| `add-host <name> <addr>` | 新增/更新 host profile |
| `remove-host <name>` | 移除 profile |
| `set-default <name>` | 設定預設 host |
| `set-model <model>` | 設定預設模型（如 glm-ocr） |
| `set-backend <ollama\|mlx>` | 設定預設後端 |

**誰會讀這些設定**：`pdf ocr`，優先序一律是「明確的 flag > `config ocr` > 內建預設」。

- `--mode`（CLI 0.12.0+）：沒給時用 `set-backend` 設定的值（`mlx` 即 `local`），都沒設時用 `local`。只認經由 `set-backend` 設定的值；`list` 在未設定時顯示「未設定」。設定檔讀不到或值無法辨識時退回 `local` 並在 stderr 警告；不合法的 `--mode` 值會報錯。
- `--host`／`--model`（CLI 0.11.0+）：只在 `--mode ollama` 時讀這裡的預設 host 與 model。明確給 `--mode local` 時完全不讀設定檔。

```bash
# 完整範例：設定 kyle 遠端 + local 兩個 profile
ssh -fN -L 11435:localhost:11434 kyle  # 建 tunnel
macdoc config ocr add-host kyle localhost:11435
macdoc config ocr add-host local localhost:11434
macdoc config ocr set-default kyle
macdoc config ocr set-model glm-ocr

# 查看
macdoc config ocr list
# === OCR 設定 ===
# backend: ollama
# model:   glm-ocr
# default host: kyle → localhost:11435
#
# === Host Profiles ===
#   kyle → localhost:11435 ★
#   local → localhost:11434
```

### config document — 文件格式 profile（CLI 0.9.0+）

與 che-word-mcp 4.1.0+ 共用 `~/.config/macdoc/config.json` 的 `document` 區段。

```bash
macdoc config document show                                   # defaultProfile 與已匯入的快照
macdoc config document import-official --template 範本.dotx    # 匯入安全格式快照；不改預設值
macdoc config document set-default official                    # 之後新建的文件預設套用 official
macdoc config document gc                                     # 列出未被引用的舊快照（只預覽，CLI 0.10.0+）
macdoc config document gc --force                             # 實際刪除；被引用的快照永遠不碰
```

| profile | 意思 |
|---------|------|
| `inherit` | 沿用文件自己的格式（新文件只去掉程式產生的預設字型）|
| `official` | 套用匯入的範本快照：styles、section、theme、fonts；**不帶正文、不改原範本** |

**何時會讀設定檔**：新文件（`convert --to docx`）未給 `--profile` 時才退回 `defaultProfile`；
既有文件與腳本重播（`word render`）只有明確給 `--profile` 才套用。省略 `--template` 時讀目前
帳號 Word 的 Normal.dotm。快照缺失或損毀會直接報錯，不會靜默退回 inherit。

每次 `import-official` 都會寫一份新的不可變快照；舊的不再被引用，但會一直留在 `profiles/`。
`gc` 預設只列出這些快照，加 `--force` 才刪除；設定檔損毀、無法判定引用時，會在刪除任何東西之前失敗。

---

## 與其他工具的搭配

| 場景 | 工具組合 |
|------|---------|
| 手寫筆記 → TikZ 圖 | `bestocr run` → 辨識內容 → 寫 TikZ → `xelatex` 編譯 |
| SRT → handout 網頁 | `macdoc convert --to html` → `inject-search.py` |
| PDF 筆記 → PNG | `pdftoppm -png -r 200`（不是 macdoc，是 poppler） |
| 學生作業 .docx → 閱讀 | 用 che-word-mcp 的 `get_document_text`（不需要 macdoc） |

---

## 版本紀錄

- **1.10.0**：`word reverse --paragraphs-only` 改用 ooxml-swift 的共用實作（與 che-word-mcp 一致）；讀寫 Word 文件時保留未建模的段落屬性（`w:kinsoku`、`w:snapToGrid` 等）、非 UTF-8 宣告的 part 正確轉碼、依 relationship 找格式 part（需要 CLI 0.13.0）
- **1.10.1**：typed 編輯後段落框線與網底不再消失、段落屬性依 schema 順序寫出；CLI 與 che-word-mcp 4.4.0 用同一版 ooxml-swift（需要 CLI 0.13.1）
- **1.15.2**：`bib fix --apply` 改的是連結指向的檔案，不再把連結換成一般檔案；同時執行幾次也不會互相蓋掉
- **1.15.1**：CLI 改在背景下載，不再擋住 session 啟動；還開著的舊 session 不會再把較新的 CLI 換回舊版（1.15.0 以前的 session 要重開）
- **1.15.0**：新增 `bib validate|fix|diff-zotero`，檢查與修正 `.bib` 檔，取代 `che-biblatex-mcp`；`word form` 新增 `--table-defaults`、`--remove-table` 與 `classify --grid`；plugin 與 CLI 從這一版起同號（需要 CLI 1.15.0）
- **1.14.0**：新增 `word form classify|apply`，render 之後整理填好的表單（統一填寫欄字級、靠左、垂直置中，方框同一字型，勾選以方框為清單符號的選項，插入、移除段落與截斷）；`word reverse --slot` 為需要整理的 slot 印出對應選項（需要 CLI 0.17.0）
- **1.13.0**：安全修正——讀入 .docx 時的圖片路徑穿越，惡意文件不能再經 marker 轉換寫出本機檔案；同時帶進解壓大小上限與多項 typed 重寫修正（需要 CLI 0.16.0）
- **1.12.0**：`docx apply` 的 `set_bold` 依 `substring` 只加粗該段文字（過去一律失敗）；同時帶進表格格式保留與 typed 重寫的多項修正（需要 CLI 0.15.1）
- **1.11.0**：`docx apply` 改為認證式交易：通過 Layer 1 關卡與 `verify` 才寫出輸出，失敗時輸出路徑不動（**BREAKING**）；新增 `--certificate` 寫出證書 JSON（需要 CLI 0.14.0）
- **1.10.2**：`docx apply` 不再刪除或重寫未觸及的 part（主題、註腳、尾註等），修正會讓真實文件遺失格式的問題（需要 CLI 0.13.2）
- **1.9.0**：`convert` 的輸出接 pipe 時不再 exit 1；`pdf ocr` 沒給 `--mode` 時採用 `config ocr set-backend` 的值；`config ai detect` 不再洗掉 OCR 設定；新增 `pdf migrate-figures`（0.4.0 前的舊專案重新裁切成帶頁碼的圖檔名，不呼叫 AI）；旋轉頁的渲染修正（需要 CLI 0.12.0）
- **1.8.0**：`pdf ocr --mode ollama` 會讀 `config ocr` 的 host／model；SRT／note 轉 HTML 不帶 `--css` 時預設 `dark`；`pdf normalize` 會依 PDF 的 page labels 還原頁碼、為偶數頁起始的章節加 `openany`、圖寬改為原書絕對尺寸（需要 CLI 0.11.0）
- **1.7.0**：新增 `config document gc`（清理未被引用的格式快照）；`pdf normalize` 會還原原書頁碼與圖片比例並印出摘要（需要 CLI 0.10.0）
- **1.6.0**：新增 `config document`（文件格式 profile）與 `convert` / `word render` 的 `--profile`（需要 CLI 0.9.0）
- **1.1.0**：新增 `config ocr` 子命令組,支援具名 host profile(`--host kyle` 等),預設 host/model 可存 config
- **1.0.0**：初版
