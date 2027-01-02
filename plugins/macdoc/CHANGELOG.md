# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

> ⚠ This file was bootstrapped by `changelog-tools:changelog-init` from the
> `plugin.json` description field. Section categorization is best-effort —
> review and refine `Added` / `Changed` / `Fixed` etc. as needed.

## [Unreleased]

### Added

- `macdoc convert --to pdf file.md --image-ppi <n>`（需要下一版 CLI，PsychQuant/macdoc#314）：擺放後每英寸像素數超過 n 的圖縮到 n，沒有透明部分的存成 JPEG。不帶時保留全部像素。
- `macdoc convert --to pdf file.md --images-within-folder`（需要下一版 CLI，PsychQuant/macdoc#317）：只嵌入 Markdown 檔所在資料夾（含子資料夾）裡的圖片，其他的改顯示替代文字並警告。
- `macdoc convert --to md --article file.html`（需要比 1.15.2 新的 CLI，PsychQuant/macdoc#346）：只輸出文章正文，不含網站的選單、側欄與頁尾；MathML 與網頁附的 TeX 寫成 `$…$`／`$$…$$`，上標下標保留。轉不了的公式保留原始內容，並在 stderr 逐一列出第幾個、在哪個標題下與原因；頁面沒有 `article`、`main` 或 `role="main"` 時失敗，不寫檔。不加 `--article` 時輸出不變。
- `macdoc docx validate <in.docx> [--schemas <目錄>] [--original <改動前的 docx>]`（需要 1.15.2 之後的 CLI，PsychQuant/macdoc#354）：依 WordprocessingML 的 schema 檢查元素順序、必要的子元素與屬性、屬性值，回報 part、位置與原因；有問題，或應該檢查的 part 無法檢查時，以非 0 結束。給 `--original` 時只報原檔沒有的問題；比對看元素與問題種類，不看位置。schema 檔（ECMA-376 第 5 版的 Part 4）要自己下載。符合 schema 不代表 Word 一定打得開。
- `macdoc bib to-html`、`to-md`、`to-json` 與 `macdoc convert` 排書目時，書（`BOOK`、`COLLECTION`、`PROCEEDINGS`、`REFERENCE`）會印 `TRANSLATOR` 與 `ORIGDATE`（需要下一版 CLI，PsychQuant/macdoc#394）：書名後印 `(M. Cole, Trans.)`，有版次時寫成 `(M. Cole, Trans.; 2nd ed.)`，多位譯者的相連方式與主編相同；條目最後印 `(Original work published 1936)`；引用寫成 `(Roe, 1936/1952)`。原始年份只在條目有出版年、而且兩個年份不同時才印。章節與期刊文章還不讀這兩個欄位。`to-json` 的欄位沒有增減。

### Changed

- Markdown → PDF 不帶選項時的輸出也有改變（需要下一版 CLI）。1.15.0 到 1.15.2 轉得出來的文件，升級後可能不同：
  - 連結只寫入 `http`、`https`、`mailto` 與沒有 scheme 的目的地。`tel:`、`ftp:`、`file:` 等連結不再可以點，文字保留，並在 stderr 警告（PsychQuant/macdoc#318）。
  - 超過 134,217,728 像素的圖不再解碼，改顯示替代文字並警告（PsychQuant/macdoc#319）。
  - 巢狀超過 256 層的文件以錯誤結束，不寫出 PDF；清單每一層算兩層，所以清單最多 126 層（PsychQuant/macdoc#320）。
  - 圖片照檔案裡的方向標記轉正（PsychQuant/macdoc#313）；引言與清單裡的表格跟著縮排（PsychQuant/macdoc#315）；程式碼裡的中文字用內文字型，粗體、斜體裡的行內程式碼跟著加粗、傾斜（PsychQuant/macdoc#316、PsychQuant/macdoc#322）。這幾項會改變版面，分頁可能不同。
  - 直接寫在目的地裡的點陣圖（`data:image/png;base64,…`，base64 或 percent-encoding）會嵌入，縮放、方向標記、像素上限與 `--image-ppi` 都和圖檔相同，加了 `--images-within-folder` 也照樣嵌入；原本一律改顯示替代文字。解不開或不是點陣圖的資料（例如 SVG）不變：顯示替代文字並警告，警告只印目的地的開頭（PsychQuant/macdoc#369）。
- `swiftify` skill 的 Slot 一節寫明還沒有的兩項行為：值含換行或 tab 時不會被擋下（PsychQuant/macdoc#325），待填空格的底線可能蓋到整段（PsychQuant/macdoc#343）。兩項都要等 ooxml-swift 發布新版本。
- `.bib` 裡有條目讀不出來時，`macdoc bib list`、`to-html`、`to-md`、`to-json`、`diff-zotero` 與 `macdoc convert` 會列出行號並以錯誤結束，不輸出也不寫入；原本會少掉那幾筆或其中的欄位，而且沒有訊息。`validate` 與 `fix` 原本遇到讀不出來的條目就會失敗並指出行號，現在認得的情形更多（PsychQuant/macdoc#381）。
- 算作讀不出來的情形：引號或大括號不成對；值是空的、少了「=」、少了 key 或 key 後面的逗號；key 裡有「=」（例如 `smith=2020`）；沒有大括號的值裡有「%」或「名稱 =」，而看不出是值的一部分、註解還是下一個欄位（例如 `note = 50% off, year = 2020`、`title = a study of x = 5`）；欄位名稱裡有空白或標點（例如用引號包住的標題裡有英吋符號，`title = "A 5" disk"`）；多一個 `}` 而讓後面的欄位落在條目外；沒有關好的 `@string`、`@preamble` 吞掉條目。其中空值、少了「=」、空的 key、有「=」的 key、沒有大括號的這類值與這類欄位名稱，原本仍會讀出那一筆（可能少了欄位），現在整份檔案都不處理，要先改好。條目外的一般文字不受影響，`@` 開頭的也一樣（例如 `@todo check`）。但條目外的文字如果寫得像欄位（例如 `Version = 3`）或像條目（`@` 接名稱再接 `{` 或 `(`，例如 `@todo (check)`、`by me@host {x}`），也算讀不出來，整份檔案不處理；在那一行的行首加上 `%` 就會略過（PsychQuant/macdoc#381）。
- `macdoc pdf visual-diff --preserve` 的區域座標印到小數點後兩位；`pdf form-fill` 無法確認疊印層是否畫到頁外時，訊息會提到 Type3 字型與漸層（需要 1.15.2 之後的 CLI，PsychQuant/macdoc#245）。
- `macdoc word form classify`（需要 1.15.2 之後的 CLI，PsychQuant/macdoc#373、PsychQuant/macdoc#375）：沒有 `w14:paraId` 的段落仍然不列出，stderr 多一行寫出數量，並建議用 Word 另存成新的 .docx 後再執行；說明文字寫明 `table-field` 也包含標籤格。
- `macdoc word form apply` 省略 `--field-size` 時，說明與 stderr 訊息寫明只統計明確指定的字級，繼承自樣式或文件預設的字級不計入（需要 1.15.2 之後的 CLI，PsychQuant/macdoc#374）。
- `swiftify` 與 macdoc skill 寫明 `table-field` 是表格儲存格裡的段落，標籤格與填寫格都是這一類，哪幾段是填寫欄要自己點名（PsychQuant/macdoc#375）。

### Fixed

- macdoc skill 的 `convert` 表把 MD→PDF 寫成「純文字、textutil」，但沒有這條路徑。改寫成內建的 Markdown → PDF（CLI 1.15.0+，PsychQuant/macdoc#305），並補上指令與上面兩個新選項（PsychQuant/macdoc#323）。
- `macdoc word reverse --slot` 拒絕沒有名稱的指定（PsychQuant/macdoc#399）：`--slot =title=0000A001` 原本略過最前面的等號，當成名稱 `title` 接受。現在名稱或段落 ID 是空的都會報錯，仍只以第一個等號分隔。
- `macdoc word reverse --slot` 的內容遺失警告，遇到相容格式（`mc:AlternateContent`）時只計算第一個有內容的選項（PsychQuant/macdoc#325）：原本在 run 裡一律算成 1 個圖或物件，只有文字也算，裡面的 tab 與符號則漏算；包住整個 run 時會把各個選項加起來。`w16se:symEx` 算符號，`w14:contentPart` 算圖或物件。
- 標題裡的英吋符號（`title = {A 5" disk}`）不再讓 `macdoc bib` 的子命令漏讀後面的條目（PsychQuant/macdoc#381）。
- 以下寫法原本會讓條目或欄位無聲消失，或把別的文字當成欄位名稱，現在都讀得到（PsychQuant/macdoc#381）：同一行的第二筆條目，前面有逗號或其他文字也一樣（`},@misc{…}`）；以 `#` 相接的值（`"10~" # jan`），全是文字或數字時接成一段，含縮寫時照原文保留；沒有大括號的值後面有註解，或數字後面漏了欄位之間的逗號；用圓括號的 `@misc(…)`；`{` 寫在下一行；檔案開頭有 BOM。
- `macdoc bib fix --apply` 保留沒有選取的條目、換行與 BOM，逐位元組不變（PsychQuant/macdoc#381）。
- 修正 Markdown 轉 Word 時，外部連結在段落結尾重複出現一次；現在每個連結只寫一次，位置與原文相同（需要 1.15.2 之後的 CLI，PsychQuant/macdoc#347）。
- 修正 Markdown 轉 Word 使用 `--math omath` 時，`<sup>`、`<sub>` 裡的公式照一般大小輸出；現在會變成上標、下標，連結文字裡的公式也一樣（需要 1.15.2 之後的 CLI，PsychQuant/macdoc#350）。
- `macdoc word form classify --grid`（需要 1.15.2 之後的 CLI）：表格裡有段落讀不出欄列位置時，提示只描述那些段落，不再說整張表都無法判讀、段落全部被略過；這些段落的 paraId 都不合格時，提示寫明它們沒有印在輸出裡（PsychQuant/macdoc#298）。
- 書目標題裡的 TeX 引號（需要 1.15.2 之後的 CLI，PsychQuant/macdoc#248）：前面有單獨的 `$`、後面有 `\$` 時，引號會正確轉成 “…”；`$$…$$` 裡的撇號（例如 `$$f''(x)$$`）不再被當成引號；數學裡的 `\text{…}` 含有 `$` 時也能正確配對。單一的 `'` 與 `` ` `` 維持原樣。
- 書目標題轉成句首大寫時，`$…$` 與 `$$…$$` 裡的公式照原樣保留，和公式相連的單一大寫字母（例如 `H$_2$O` 的 `H` 與 `O`）也不再變成小寫（需要 1.15.2 之後的 CLI，PsychQuant/macdoc#362）。
- 修正 Markdown 轉 Word 時，連結文字的粗體、斜體、刪除線與硬換行會消失，自動推得的文件標題也會漏掉連結文字（需要 1.15.2 之後的 CLI，PsychQuant/macdoc#361）。
- 修正 Word 轉 HTML 時，段落裡的連結都被移到段落最後；現在留在原來的位置（需要 1.15.2 之後的 CLI，PsychQuant/macdoc#360）。
- `macdoc ocr` 的移除提示（需要 1.15.2 之後的 CLI）與 macdoc skill 改用實際存在的 `bestocr run <input>`（原本寫的 `bestocr ocr` 不存在），`bestocr recommend` 也補上必填的 `--doc-type`（PsychQuant/macdoc#345）。
- `macdoc docx apply` 的憑證警告句尾固定只有一個句號（需要 1.15.2 之後的 CLI，PsychQuant/macdoc#137）。
- `macdoc bib fix` 重寫一筆條目之後會再讀一次，讀不回相同的內容時（例如引號裡多一個 `}`）不改那一筆，並列為需要手動修改。原本會寫出大括號不成對的條目（PsychQuant/macdoc#381）。
- 一筆條目裡同時有 `title` 與 `Title`，或 `journal` 與 `journaltitle` 這類重寫後會變成同一個欄位的兩個值，而且兩個值不同時，`macdoc bib fix` 不改那一筆，並列為需要手動修改。原本會無聲丟掉其中一個。年份已經包含在完整日期裡時（`year` 與 `date`）照常修正（PsychQuant/macdoc#381）。
- `macdoc bib to-html`、`to-md` 與 `to-json`，需要下一版 CLI（PsychQuant/macdoc#394）：
  - 期刊論文沒有 `PAGES`、有 `EID` 時印出文章編號，例如 `Article e0176218`。兩個都有時只印頁碼。
  - `@software` 在標題後面印出 `VERSION` 與 `TITLEADDON`，例如 `(Version 4.6.2) [Computer software]`。
  - 敘述式引用的兩位作者用 `and` 連接；括號式引用與書目仍用 `&`。
  - 作者寫成 `X and others` 時，引用印 `X et al.`。作者欄在 `and` 前後換行時，不再漏掉後面的作者。
  - 專書章節 `In` 後面的主編照作者的方式相連：兩位用 `&`（`In A. Lee & B. Kim (Eds.)`），三位以上以逗號分隔，最後一位前加 `, &`（`In A. Lee, B. Kim, & C. Park (Eds.)`）。原本都只用逗號。
  - 只有兩個字母的名字縮寫成一個字母：`Bo` 印成 `B.`，原本是 `Bo.`。
  - 沒有作者、只有主編的條目，引用改用主編的姓，例如 `(Lee & Kim, 2018)`，原本是 `(Unknown, 2018)`。
  - `PUBLISHER` 與 `AUTHOR` 相同時不再印出版者。出版者以句點結尾時不再多加一個句點（`Acme & Co.`，原本是 `Acme & Co..`）。
  - 沒有 `DATE` 而 `PUBSTATE = {inpress}` 的條目，書目與引用印 `in press`，`to-json` 的 `year` 也是 `in press`；原本都是 `n.d.`。有 `DATE` 時照舊印日期。
- `macdoc pdf form-skeleton`（需要 1.15.2 之後的 CLI，PsychQuant/macdoc#372）：骨架不再只寫 PingFang TC。沒有下載過 PingFang TC 的 Mac 改用 Heiti TC，`pdf form-fill` 不會再因為找不到字型而編譯失敗。
- macdoc skill 的 `convert` 表把 `json` 寫成「SRT→結構化 JSON」，但 JSON 只有 `.bib` 來源。改成 BIB→JSON（PsychQuant/macdoc#323）。
- `macdoc convert --to docx file.md` 的表格不再超出版面（需要 1.15.2 之後的 CLI，PsychQuant/macdoc#402）：原本每欄固定 2400 twips，四欄以上時右邊的欄落在頁面外，在 Word 裡看不到。現在欄寬依內容分配，總寬不超過紙寬減左右邊界：
  - 內容少的表格只有內容那麼寬，不撐滿版面。三欄以下的表格寬度也會跟著內容改變，原本一律是每欄 2400 twips。
  - 放不下時表格與文字區同寬，文字多的欄分得多，短的欄維持一行，每欄至少容得下自己最長的一個字。
  - 各欄最長的字並排也放不下時（例如有一欄是沒有空白的網址或路徑），只有字最長的那幾欄被縮，並平分剩下的寬度；其他欄保留完整的字寬。
  - 用 `--profile official`，或設定檔把 official 設為預設時，依套用之後的紙張與邊界分配，不是轉換器自己的 Letter 版面。
  - 寬度是依字數估計的（全形字算兩個英數字，以 11 pt 的內文為準），沒有用字型實際量。文件設定把字級改大時，儲存格可能比估計的早換行，表格仍然在邊界內。
- Markdown 轉 Word 的表格，儲存格裡的段落不再帶內文的段後間距，每一列下面不再多出約一行空白（需要 1.15.2 之後的 CLI，PsychQuant/macdoc#402）。
- `macdoc convert --to docx file.md` 把 `<br>` 寫成段落內的換行（需要 1.15.2 之後的 CLI，PsychQuant/macdoc#405）：原本 `<br>` 與其他行內 HTML 標籤一樣被去掉，前後的字接在一起，表格儲存格的 `first<br>second` 在 Word 裡是 `firstsecond`；表格儲存格不能含換行，`<br>` 是在儲存格裡換行的唯一寫法。現在 `<br>`、`<br/>`、`<br />`（不分大小寫）在儲存格、內文、標題、清單、引言與連結文字裡都寫成換行，與 Markdown 硬換行相同；`<br>` 後面的原始碼換行不再多出空白或第二個換行。有換行的儲存格，欄寬以最寬的一行計算。只處理這一個元素：其他行內標籤照舊去掉、保留文字，行內程式碼裡的 `<br>` 照舊是文字。由第一個標題推得的文件標題，在標題換行的地方放一個空白。
- `macdoc bib to-html`、`to-md` 與 `to-json`，需要下一版 CLI（PsychQuant/macdoc#404）：沒有作者、以主編開頭的書目，最後一位主編的名字縮寫後面補上句點，例如 `Lee, A., & Kim, B. (Eds.). (2018).`，原本是 `Lee, A., & Kim, B (Eds.). (2018).`。一位主編（`Lee, A. (Ed.).`）與帶 `Jr.` 的名字也一樣；團體主編照舊不加句點（`Acme Board (Ed.).`）。

## [1.15.2] - 2026-12-27

### Fixed

- `macdoc bib fix --apply` 改的是連結指向的檔案，連結本身保留；原本連結會變成一般檔案，真正的 `.bib` 沒有改，卻回報成功。有兩個名字的檔案（硬連結）也一樣（PsychQuant/macdoc#391）。
- 同時對同一個檔案執行幾次 `macdoc bib fix --apply`，不再遺失其中幾次的修正。檔案在執行期間被別的程式改過，或被鎖住超過 10 秒時，不寫入並以錯誤結束（PsychQuant/macdoc#391）。

### Changed

- CLI binary 1.15.1 → 1.15.2（與 plugin 同號）。

## [1.15.1] - 2026-12-27

### Fixed

- session-start hook 改在背景下載 CLI，不再擋住 session 啟動（PsychQuant/macdoc#387）。原本網路慢時，每個新 session 都要等滿 300 秒，而且失敗後從頭再來。現在同一時間只有一個 session 下載，其他的等它做完再檢查；下載中斷時保留已經抓到的部分，下次接續。sha256 與 Developer ID 驗證不變。剛更新 plugin 的 session，前幾分鐘可能還在用舊的 CLI。
- session-start hook 不再把較新的 `~/bin/macdoc` 換回舊版（PsychQuant/macdoc#385）。plugin 更新後，還開著的舊 session 會執行舊版的 hook；現在簽章有效、而且記錄的版本比 plugin 釘選的新時，保留現有的 CLI。1.15.0 以前的 hook 沒有這項保護，那些 session 要重開。要刻意裝回舊版：刪掉 `~/bin/.macdoc.installed_version`，再開新的 session。

### Changed

- CLI binary 1.15.0 → 1.15.1，程式內容不變（與 plugin 同號）。

## [1.15.0] - 2026-12-27

### Added

- CLI binary **0.17.0 → 1.15.0**。plugin 與 CLI 從這一版起同號（PsychQuant/macdoc#382）；下面寫「CLI 0.18.0+」的功能都包含在內。
- `macdoc bib validate`、`fix`、`diff-zotero`（CLI 0.18.0+，PsychQuant/macdoc#379）：檢查與修正 `.bib` 檔，取代 `che-biblatex-mcp` 的 server，用同一份函式庫。`validate` 有錯誤時結束碼 1，只有警告時 0；檔案沒有任何條目、或指定的 key 不存在時算失敗。`fix` 預設只顯示，`--apply` 才寫回；引號或大括號不成對而讀不出某一筆時，`validate` 與 `fix` 都失敗並指出行號，不寫入。條目裡有註解、縮寫（`month = jan`）、重複的欄位或以 `#` 相接的值時不改那一筆並說明，因為重寫會遺失（原本的 server 會直接改掉）。查詢、新增、修改、刪除與純文字匯入沒有子命令：直接編輯檔案，再用 `validate` 檢查。
- `macdoc word form apply --table-defaults <paraId>=col:<欄>/row:<列>`（CLI 0.18.0+，PsychQuant/macdoc#250）：以表格裡任一段落點名表格，用格線欄列號點名填寫欄，整格落在範圍內的儲存格一次照 `--field` 處理（字級、靠左、垂直置中、清空段落），和 `--field` 共用字級與衝突檢查；標籤欄與只有一部分在範圍內的儲存格不動，後者列在 stderr；同一張表點名多次取聯集。格線無法判讀、欄列號超出表格、沒有選到任何填寫欄、有內容的填寫格段落沒有 `w14:paraId` 時拒絕；全空且沒有 paraId 的格與沒有段落的格不動並列在 stderr，選取的填寫格全是這種格時拒絕。`--field-size` 現在也可以只搭配 `--table-defaults`。
- `macdoc word form classify --grid`（CLI 0.18.0+，PsychQuant/macdoc#250）：在類型與文字之間多印一欄儲存格的格線位置（`t1:r2c3`，合併儲存格寫範圍，不在儲存格裡印 `-`，格線讀不懂的表格印 `t<n>:?` 並在 stderr 註明）；不加 `--grid` 時輸出不變。
- `macdoc docx apply` 的 `insert_paragraph` 可加 `"inherit_anchor_format": true`（CLI 0.18.0+）：新段落沿用錨點的段落與文字格式，規則與 `word form apply --insert-after` 相同；插在錨點之後時，錨點的分節符移到新段落。沒寫這個欄位時輸出不變。CLI 依賴的 ooxml-swift 下限升到 3.20.0（PsychQuant/macdoc#251）。
- `mdocx-author` skill：從零手寫 `.mdocx.swift`，第一版只教操作行（`// @op`）。內容有段落版面、`setRuns` 混排格式、外部超連結的寫法、id 規則、寫完後的驗證步驟（照 Word 的頭尾空白規則檢查、再 reverse 一次），以及目前的限制（PsychQuant/macdoc#337，決定見 #336）。
- `macdoc word reverse --slot`（CLI 0.18.0+）：slot 的段落含 tab、`w:sym` 符號、換行或圖時，為那個 slot 印一行警告，寫明會消失的內容種類與數量；腳本照常產生。`--paragraphs-only` 用位置指定的 slot（`p1`、`p2`…）與有 oplog sidecar 時也會檢查；`--paragraphs-only` 的腳本本來就只有文字，警告會寫明不改值也會消失（PsychQuant/macdoc#325 的 reverse 部分）。
- `macdoc word form apply --remove-table <paraId>`（CLI 0.18.0+）：刪掉段落所在的整張本文層表格，和 `--remove`、`--truncate-from` 一起判斷；表格裡另一半留下的書籤等範圍標記留在表格原本的位置，巢狀表格、文字方塊裡的表格與段落、帶分節符的表格內段落，以及被其他選項點名的段落會拒絕（PsychQuant/macdoc#250）。

### Changed

- `swiftify` skill 的〈相關〉加上指向 che-word-mcp plugin 的 `track-changes-edit`：要給人審閱的修改用那個 skill，不用 slot（PsychQuant/macdoc#242）。
- `macdoc word reverse --slot`（CLI 0.18.0+）：兩個 slot 指到同一段落時，錯誤訊息寫出兩個 slot 名稱與段落，只帶 `--coverage` 時也會拒絕（PsychQuant/macdoc#331）；slot 的整理提示與警告只在腳本寫出之後印，`reverse` 失敗時不印；同一類超過 5 個 slot 時合併成一行，寫明數量與所有 slot 名稱（PsychQuant/macdoc#332）。
- `macdoc word form` 背後的表單整理函式庫改用 ooxml-swift 3.21.0 的 `DocxForm` product（PsychQuant/macdoc#274，PsychQuant/ooxml-swift#238），行為不變。
- `word reverse --slot` 的整理提示改由 CLI 內的一份對照（`ParagraphKind.applyOption`）產生，輸出不變。swiftify skill 的分流表有測試比對這份對照：每個類別恰好一列、列出同一個選項，沒有整理選項的類別不提任何類別的整理選項。macdoc SKILL.md 以選項為列的說明表仍是手寫（PsychQuant/macdoc#255）。
- `macdoc word form apply`（CLI 0.18.0+）的刪除會守住本文層的結構（PsychQuant/macdoc#250）。原檔本來就是這樣的情況不擋：
  - 刪完後原本被表格以外的區塊隔開的兩張表會緊鄰時拒絕（Word 會把它們併成一張）；以前 `--remove` 刪掉兩張表之間唯一的段落會照樣寫出。
  - 刪到本文沒有內容時拒絕。
  - 本文原本以段落結尾、刪完會以表格或 `w:altChunk` 結尾時，在最後補一個空段落並在 stderr 註明；以前 `--truncate-from` 切在表格後的段落時，輸出以表格結尾。
  - 沒有截斷時，刪完後最後一節沒有內容就拒絕。
  - `word/document.xml` 有多個 `w:body`（不是一般的 Word 文件）時，任何刪除都拒絕；不刪除的操作不受影響。
- macdoc skill 補上 `macdoc pdf form-skeleton`／`form-fill`／`visual-diff` 與 `pdf compare` 頁面幾何的說明（PsychQuant/macdoc#245）。這些命令從 CLI 0.17.0 就有，先前 skill 沒有提到；說明含填寫流程、各選項、五項檢查、會被拒絕的情況（包括寫在節點外的文字與字型缺字），以及填寫時容易漏掉的兩件事：骨架的 `\at` 行要拿掉開頭的 `%` 才會印，值裡的 `~`、`--` 與空白會被 TeX 改寫。

### Fixed

- `macdoc word form classify`／`apply`（CLI 0.18.0+）在資源上設了上限，並把查找改成一次建表（PsychQuant/macdoc#252）：
  - 封裝超過 10,000 個 entry，或 entry 名稱以 `/`、`\`、磁碟機代號（如 `C:`）開頭、任一段是 `..` 時拒絕並點名（名稱逐個 Unicode scalar 判讀，`/` 後面接組合字元也算）；重複的名稱與名稱裡的控制字元還沒處理（PsychQuant/macdoc#266）；`classify` 只解壓 `word/document.xml` 與 `word/numbering.xml`，大小上限只算這兩個 part。
  - XML part 超過 257 層巢狀（XMLParser 能接受的最深層數）或 5,000,000 個 tag 時拒絕，不再可能在 `--remove`／`--truncate-from` 的遞迴裡堆疊溢位。
  - 字元參照不再接受正負號與大寫 `&#X`，也不再解碼 XML 1.0 不允許的字元（例如 `&#x1B;`），照原文保留；解碼改為逐個 Unicode scalar 走訪，`;` 後面接組合字元也照 XML parser 的讀法解碼。
  - paraId 與元素名的查找改為建立 index 時一次建表：`checkConflicts` 與各操作定位 paraId 不再每次走訪整份 part；`--remove`／`--truncate-from` 的配對檢查只走訪相關的標記元素，但每個被刪段落仍各走訪一次，每次編輯後也仍重建整份 index（PsychQuant/macdoc#265）。
- `macdoc word form apply`（CLI 0.18.0+）的幾個邊界不再靜默略過或留下不完整的標記（PsychQuant/macdoc#253）：
  - `--field` 因同格有巢狀表格、內容控制項或 `w:customXml` 而不清空段落時，stderr 註明是哪一欄、哪一種結構；欄位段落裡內容控制項既有的 `w:sdtPr/w:rPr` 也設成欄位字級。
  - 帶自己清單編號（`w:numId` 為 0 的除外）或段落標記修訂的段落不再被當成空段落刪掉。
  - `--remove` 與 `--truncate-from` 保留另一半不在這次要刪的範圍裡的書籤、註解範圍、移動範圍與權限範圍標記（在儲存格或文字方塊裡、後面已經沒有留下的區塊時，標記移到前面最近一個留下的段落結尾；移過去的標記若在新位置會解析成別的 namespace，帶上原本的 namespace 宣告；標記本身、外層被刪的元素或要移入的段落帶 Markup Compatibility 標記（`mc:Ignorable` 等屬性，或 `mc:AlternateContent` 這類元素，Word 的文字方塊就包在裡面）時改成拒絕，不搬動這些規則）；同一格要刪的幾段合起來判斷，合起來會清空儲存格或讓它以表格結尾時拒絕，並列出造成問題的段落；`--remove` 把截斷點之前的內容全部刪掉時，在修改前就拒絕；會把一個欄位（開頭、分隔、結尾）拆開、或刪掉註解引用而留下它的範圍時改成拒絕（原本會成功寫出斷掉的欄位或沒有錨點的註解）。跨段落的欄位與註解，把相關段落都列入 `--remove` 就能一起刪。

## [1.14.0] - 2026-11-04

### Added

- CLI binary **0.16.0 → 0.17.0**：帶進 `macdoc word form classify|apply` 與 `word reverse --slot` 的整理提示（PsychQuant/macdoc#249）。
- 新命令 `macdoc word form classify|apply`（CLI 0.17.0+）：render 之後整理填好的官方表單（PsychQuant/macdoc#249）。`classify` 列出每個帶 `w14:paraId` 的段落與類型（`list-checkbox` / `checkbox-line` / `table-field` / `body`，依結構判定、不靠字面）；`apply` 提供 `--field`（字級一致、靠左、垂直置中、刪同格空段落）、`--field-size`、`--checkbox-font`（方框同一字型，各自保留原字級；原生核取方塊內容控制項不改）、`--tick-list`、`--insert-after`（沿用錨點格式；錨點帶分節符時分節符移到最後插入的段落）、`--remove`、`--truncate-from`。只以字串修改 `word/document.xml` 裡被點名的元素，其他 part 的內容逐位元組不變（zip 容器重新寫出）；所有 paraId 先驗、互相衝突的點名整次拒絕、任一步失敗都不寫檔，非 `--force` 時輸出路徑在執行期間出現檔案也不覆寫（不支援排他 rename 的磁碟改用存在檢查；指向不存在目標的 symlink 也算已存在），暫存檔寫在輸出目錄旁權限 0700 的暫存資料夾裡，輸出檔沿用輸入檔權限。`--truncate-from` 從某一節的第一段截斷時，保留內容最後的分節設定移到文件末端，不會多出空白頁。`classify` 只列出 8 位十六進位的 paraId，預覽換掉控制字元與雙向文字控制字元。
- `macdoc word reverse --slot`：slot 是 `table-field`、`checkbox-line` 或 `list-checkbox` 時，在 stderr 印一行 note 指出對應的 `word form apply` 選項。
- skill：swiftify 加上第 6 步（表單整理）與類型→選項對照表；macdoc skill 加上 `word form` 命令參考。
- skill：1.14.0 版本紀錄。

## [1.13.0] - 2026-09-28

### Security

- CLI binary **0.15.1 → 0.16.0**（ooxml-swift 3.19.0）：修正讀入 .docx 時的圖片路徑穿越。0.15.1 以前，document 本體圖片關係的 `Target` 若帶足夠的 `../`，會把封裝之外的本機檔案讀進來，`macdoc convert --to marker` 會把它寫成 `images/` 裡的檔案。0.16.0 依 OPC 規則解析 Target，解開符號連結後必須落在封裝內且是一般檔案。以惡意 .docx 實測：0.15.1 的 marker 輸出含封裝外內容，0.16.0 只輸出合法圖片。
  - 同時帶進 ooxml-swift 3.17–3.19 的解壓大小上限、typed 重寫保真度、relationships 與穩健性修正。
- skill：1.13.0 版本紀錄。

## [1.12.0] - 2026-09-28

### Fixed

- CLI binary **0.14.0 → 0.15.1**：`macdoc docx apply` 的 `set_bold` 過去對任何文件都失敗，現在依 manifest 的 `substring` 只把該段文字加粗，必要時切分 run、其他文字與格式不變；找不到時錯誤訊息寫出具體原因，輸出不寫入（PsychQuant/macdoc#232）。比對範圍不能跨越追蹤修訂、超連結、SDT，目前只支援粗體。
  - 同時帶進 ooxml-swift 3.14–3.16 的修正：表格編輯後其他列與格的格式保留、typed 重寫時多項格式不再遺失。
  - 0.15.0 發布後實跑發現切出的片段缺 `xml:space="preserve"`（字會黏在一起），因此跳過 0.15.0，直接指向 0.15.1。
- skill：1.12.0 版本紀錄。

## [1.11.0] - 2026-09-27

### Changed

- CLI binary **0.13.2 → 0.14.0**：`macdoc docx apply` 改為認證式交易（PsychQuant/macdoc#137 第一階段）。先寫候選檔，通過 Layer 1 關卡（part 集合相符、允許範圍外的 part 位元組不變、能重新開啟、XML 格式良好、Content Types 與內部關聯完整）與 `verify` 後才原子改名成輸出；新增 `--certificate <path>` 寫出證書 JSON（`status` 為 `layer1Verified` 或 `rejected`）。
  - **BREAKING**：關卡或 `verify` 失敗時，輸出路徑不再被寫入或更動；候選檔保留為 `<stem>.rejected.<ext>`。
  - `--certificate` 與輸出、輸入等路徑指向同一檔案時拒絕；輸出路徑是目錄或 symlink 時拒絕；覆寫既有輸出時保留權限、ACL、擴充屬性與建立時間。
- skill：1.11.0 版本紀錄。

## [1.10.2] - 2026-09-27

### Fixed

- CLI binary **0.13.1 → 0.13.2**：`macdoc docx apply` 不再對真實 Word 文件靜默刪除主題、註腳、尾註、webSettings 等 part，也不再重寫未觸及的 part（PsychQuant/macdoc#231）。過去每次成功套用 step 都會發生，並且回報成功。以真實範本（13 個 part）與已發佈的 0.13.2 binary 實測：`insert_paragraph` 只改 `word/document.xml`，`wrap_link` 另加 `word/_rels/document.xml.rels`。
- skill：1.10.2 版本紀錄。

## [1.10.1] - 2026-09-25

### Changed

- CLI binary **0.13.0 → 0.13.1**（依賴 ooxml-swift 3.13.0，與 che-word-mcp 4.4.0 同一版）：
  - typed 編輯後重新序列化的 `w:pPr` 子元素依 schema（`CT_PPr`）順序寫出（PsychQuant/ooxml-swift#175）。
  - 段落框線 `w:pBdr` 與網底 `w:shd` 在 typed 編輯後不再從整份文件消失；改動框線或網底時，theme 色等 typed 模型表達不了的屬性仍會遺失（PsychQuant/ooxml-swift#176、PsychQuant/ooxml-swift#179）。
  - CLI 與 che-word-mcp 用同一版 ooxml-swift，`word render`／`execute_script` 與兩邊的 paragraphs-only 反向回到由共用程式碼保證一致。

## [1.10.0] - 2026-09-25

### Changed

- CLI binary **0.12.0 → 0.13.0**（依賴 ooxml-swift 3.12.0）：
  - `word reverse --paragraphs-only` 改呼叫 `ReverseExtractor.paragraphsOnly`，與 che-word-mcp 的 `export_script(paragraphs_only:)` 共用同一份實作（PsychQuant/ooxml-swift#172）；兩份真實範本新舊輸出逐位元組相同。略過區塊的 stderr 訊息改由封閉列舉產生；格式錯誤的 `--slot` 在只印 coverage 時也會報錯。
  - typed 編輯不再讓未被編輯的段落遺失未建模的 `w:pPr` 子元素（PsychQuant/ooxml-swift#168）。
  - 讀取 Word 文件時所有 part 一致解碼，非 UTF-8 宣告依宣告轉碼（PsychQuant/ooxml-swift#171）；依 relationship 解析格式 part 與主 part（PsychQuant/ooxml-swift#173）。
- skill：1.10.0 版本紀錄。

## [1.9.0] - 2026-09-24

### Changed

- CLI binary **0.11.0 → 0.12.0**：
  - `convert` 的文字輸出在 stdout 是 pipe 時不再以「The file couldn't be saved」exit 1（PsychQuant/macdoc#223，common-converter-swift 0.5.0）。
  - `pdf ocr` 沒給 `--mode` 時採用 `config ocr set-backend` 明確設定的值（mlx 即 local），都沒設時 local；不合法的 `--mode` 值改為報錯（PsychQuant/pdf-to-latex-swift#11）。`config ocr list` 未設定 backend 時顯示「未設定」。
  - `config ai detect` 只覆寫偵測欄位，不再把 `config ocr` 的 host／model 打回預設值；`config ai` 三個子命令支援 `--config`（#226）。
  - 新增 `pdf migrate-figures`：把 pdf-to-latex 0.4.0 之前轉寫的專案重新裁切成帶頁碼的圖檔名並改寫引用，不呼叫 AI（#222）。
  - 依賴 pdf-to-latex-swift 0.5.0：旋轉 90／270 度的頁面渲染修正（#222）、轉寫時只在本批次內查頁面圖（#221）、貨幣 `$` 跳脫冪等（PsychQuant/pdf-to-latex-swift#4）。
  - 測試基礎設施：`runProcess` 的 pipe FD 繼承（#224）、OCR backend 建構可注入（#225）。
- skill：`config ai detect` 的保留行為與 `--config`、`pdf ocr --mode` 讀取 `set-backend` 的優先序、1.9.0 版本紀錄。

## [1.8.0] - 2026-09-24

### Changed

- CLI binary **0.10.0 → 0.11.0**：
  - `convert --to html` 的 `.srt`／`.note` 不帶 `--css` 時預設 `dark`，不再以 exit 64 失敗（PsychQuant/macdoc#216）。
  - `pdf ocr --mode ollama` 沒給 `--host`／`--model` 時改讀 `config ocr` 的預設值，並修正 model 被寫死成 `glm-ocr` 的既有 bug（#218）。
  - 依 `cli-spec.yaml` 更正文件與規格不一致處（#217）；測試 helper 的 pipe 讀取不再在大量輸出或平行測試下死結（#219）。
  - 依賴 ooxml-swift 3.11.0（格式 profile 依 relationship 解析 part、匯入只收 UTF-8、缺欄位錯誤指名欄位；#212–#214）與 pdf-to-latex-swift 0.4.0（page label 頁碼、偶數頁章節加 `openany`、圖寬改為原書絕對尺寸、裁切檔名帶頁碼、去重不動 verbatim；#207–#211、#215）。`pdf scan`／`pdf render` 會把 page label 寫進 manifest，`pdf normalize` 的摘要涵蓋這些新紀錄。
- skill：`--css` 的預設、`config ocr` 由誰讀取、1.8.0 版本紀錄；swiftify 補上 che-word-mcp 4.3.0 的 `raw_reason` 與 `paragraphs_only`。

## [1.7.0] - 2026-09-24

### Added

- **`macdoc config document gc`**（PsychQuant/macdoc#194）：列出 `profiles/` 裡未被 `officialSnapshot` 引用的舊格式快照。
  預設只預覽，`--force` 才刪除；被引用的快照與其他檔案永遠不碰，設定檔損毀時先失敗。
- **`macdoc pdf normalize` 還原原書頁碼與圖片比例**（PsychQuant/macdoc#9、#10）：依 page marker 插入
  `\setcounter{page}{N}`，依 figure bbox 補上 `width=<w>\textwidth`，並印出摘要；無法處理的頁或圖逐筆列出原因。

### Changed

- CLI binary **0.9.0 → 0.10.0**（ooxml-swift 3.10.0、pdf-to-latex-swift 0.3.0；兩個 config.json 寫入者共用跨程序鎖，PsychQuant/macdoc#204）。

## [1.6.2] - 2026-09-24

### Added

- **CLI 端到端 slot 測試**（PsychQuant/macdoc#193）：`Tests/MacDocCLITests/WordReverseSlotE2ETests.swift`
  新增 4 個測試，實際跑 `macdoc word render` 二進位（不只檢查生成腳本的參數名稱），改掉 slot 的
  call-site 值後讀回重建的 docx，斷言指定段落文字真的變了、鄰居段落沒被動到。涵蓋三種 slot 形式：
  DSL-spellable 段落、op-level（`// @slot`，格式化多 run 段落）、raw-channel（`// @slot-raw`，整個
  `word/document.xml` 落 raw）；raw-channel 另有一個以 REC-O-01 官方表單為對象、gated on
  `MACDOC_TEMPLATE_DIR`（env 缺席時乾淨 `XCTSkip`）的變體。

### Changed

- **`swiftify` skill 補上 MCP 端 paragraphs-only 的已知落差**（PsychQuant/macdoc#193）：`--paragraphs-only`
  目前是 CLI-only，che-word-mcp 沒有對應的參數或工具、回應也不會具名 `paragraph-no-paraId`；純走 MCP 的
  呼叫端目前只能改走 CLI 完成這條備援路徑。
- **`swiftify` 以 release artifact 重測量測案例**（PsychQuant/macdoc#193）：下載 0.7.0、0.8.0、0.9.0 三個官方 release
  binary，以 sha256 辨識版本（不靠 `--version` 字串），重跑 REC-O-01 的 coverage 與「raw slot 填空白段落」。coverage 三版相同；
  slot 行為三版各異（0.7.0 印「已寫入」但沒填值、0.8.0 填了但 run 沒有 rPr、0.9.0 沿用段落標記字型），整理成表格寫進 skill，
  並附上以 sha256 核對手上版本的方法。
- `binary_version` 不變（0.9.0）——本次未改 CLI 原始碼行為，只加測試與文件。

## [1.6.1] - 2026-09-24

### Changed

- **`swiftify` 寫明空白段落的 slot 格式來源**（PsychQuant/macdoc#199）。段落裡沒有任何 run 時，填入的文字取段落標記的 rPr，
  需要 CLI 0.9.0+ 或 che-word-mcp 4.1.0+；較舊的版本會落到 docDefaults。已用 v0.9.0 release binary 在官方表單上實測。
  `binary_version` 不變（0.9.0）。
- 補上 `15bd4dc` 漏掉的 marketplace.json 版號與本條目：該 commit 只 bump 了 plugin.json。

## [1.6.0] - 2026-09-24

### Changed

- `binary_version` 0.8.0 → **0.9.0**，`binary_sha256` 換成 v0.9.0 的值；shell 1.5.5 → 1.6.0。CLI 0.9.0（Developer ID 簽章、
  Apple 公證，arm64）自 0.8.0 以來的使用者可見變化：
  - **文件格式 profile**（#185）：`macdoc config document show / import-official / set-default`；`convert --to docx` 與
    `word render` 的 `--profile inherit|official` 與 `--document-config`。與 che-word-mcp 4.1.0+ 共用
    `~/.config/macdoc/config.json` 的 `document` 區段。`config ai` / `config ocr` 寫入時不再洗掉這個區段
    （pdf-to-latex-swift 0.1.1）。
  - **預設 `word reverse` 在 stderr 提示 `--paragraphs-only`**：只在 `word/document.xml` 因 `paragraph-no-paraId` 落 raw 時出現（#181）。
  - **raw-channel slot 填入官方表單的空白欄位時，文字沿用段落標記的字型**，不再落到 docDefaults（#199，ooxml-swift 3.9.0）。
  - bib 轉換器的整合測試改用 repo 內的合成 fixture，clean clone 可跑（#186）。
- **skills**：
  - `macdoc` skill 新增 `config document` 一節，並補上 `--profile` 選項。
  - `swiftify` 把 coverage-only、具名根因、stderr 提示依實際出貨版本分層（0.8.0 的 #176/#177、0.9.0 的 #181）；表格與 raw
    的敘述更正為「canonical minimal table 可 typed 升級，不支援的 rich 表格才可能讓整個 part 落 raw」（#181、#200）；
    覆寫一律先取得使用者同意，範例改用新的輸出路徑。
- README 的文件格式 profile 一節由「原始碼建置功能，尚未發布」改為版本下限說明。

## [1.5.5] - 2026-09-23

### Fixed

- **依 #198 的 Codex 跨模型審查修正四處過度概括**（PsychQuant/macdoc#198；上一輪 verify 時 Codex 因額度限制沒跑成，這次補跑）。
  - swiftify 版本列不再泛稱「更舊的 render 不會報錯」：只有 CLI 0.7.0 實測過，更早的 CLI 與 che-word-mcp 4.0.6 以前標明未實測。
  - 「含表格的文件會走 raw-channel slot」改成條件句：文件落在 raw channel 時才需要 0.8.0+，是否落 raw 以 `--coverage`
    或腳本裡的 `// @slot-raw` 為準（swiftify「典型情境」第 0 步與 macdoc skill 的 `--slot` 列）。
  - 警告框寫明實測用的是 0.7.0 與 0.8.0 兩個官方 release binary。
  - 更正 1.5.4 條目對 1.5.3 的描述（1.5.3 也改了版本列，不只第 3 步）。
- `binary_version` 不變（0.8.0）。

## [1.5.4] - 2026-09-23

### Fixed

- **版本下限補進讀者實際會照抄的地方**（PsychQuant/macdoc#198 verify 的 in-scope fix）。1.5.3 更新了版本列與第 3 步的警告框，
  但 issue 自己點名的受影響路徑是 swiftify 的「典型情境：以官方範本定點填寫」——那段 bash 正好就是出事的重現路徑。
  現在它多了第 0 步 `macdoc --version`，第 4 步也註明「已寫入」不代表值有填進去。macdoc skill 的 `--slot` 選項列
  同樣補上 raw-channel slot 需要 0.8.0+。
- **警告框不再把沒實測過的 MCP 行為說成已知**。「兩端的舊版表現不一樣」改寫成明確只講 CLI 0.7.0（兩個 release binary
  實測）；che-word-mcp 4.0.6 以前的 `execute_script` 標明未經驗證。`binary_version` 不變（0.8.0）。

## [1.5.3] - 2026-09-23

### Fixed

- **`swiftify` skill 寫明 raw-channel slot 的版本下限**（PsychQuant/macdoc#198）。先前版本列只寫「CLI 0.7.0+」，
  第 3 步又說 raw-channel slot 可用，讀者會推論 0.7.0 已經支援。實際上 0.7.0 的 ooxml-swift 比 raw slot 那一版還早：
  `reverse --slot` 對這類段落會報錯，但 **render 不會**——它把 `// @slot-raw` 當成註解，印「已寫入」、exit 0，
  輸出沒填值的模板。現在寫明需要 CLI **0.8.0+** 或 che-word-mcp **4.0.6+**，也說清楚舊版 render 的沉默行為和核對方式。
  順手修正同一段「三個行為細節」其實列了四點。`binary_version` 不變（0.8.0）。

## [1.5.2] - 2026-09-23

### Changed

- `binary_version` 0.7.0 → **0.8.0**，`binary_sha256` 換成 v0.8.0 的值；shell 1.5.1 → 1.5.2。CLI 0.8.0（Developer ID 簽章、
  Apple 公證，arm64）自 0.7.0 以來的使用者可見變化：
  - **Markdown 數學轉成 Word 原生 OMath**（`convert --to docx`，#154）。
  - **確定性的 token 計數路由**（#170）。
  - 偵測不支援的 Notability 容器並明確回報（#148）。
  - 依賴 **ooxml-swift 3.8.0**：讀進來的 `<w:b w:val="0"/>` 等明確關不再被當成開、存檔不再把沒動過的 run 改成粗體（#173）；
    `word reverse --slot` 可以指定多 run 的格式化段落（新文字放進第一個非空白的 carrier run，#131）；匯出腳本正確跳脫 CRLF。
  - `word render --verify-against` 的成功訊息說出比對範圍（#178）；`--coverage` 可單獨執行，降 raw 時說出可行的替代做法（#177、#176）。
  - 第一方依賴全面改用版本範圍，不再有 `branch:` 釘選（#184）。

### Fixed

- SessionStart 首次安裝時不再印出 `.macdoc.installed_version: No such file or directory`。讀 sidecar 那行的
  `2>/dev/null` 寫在 `<` 之後，而 redirection 由左到右生效，所以檔案不存在時的錯誤在被導走之前就印出來了。行為不變。

### 驗證

對**下載回來的 release binary**：發布的 `.sha256` 與下載檔一致、簽章需求（Team `6W377FS7BS`）通過、公證 ticket 的 cdhash
與 binary 相同、`--version` 回報 0.8.0；tag 指向 `0f9547e`。

## [1.5.1] - 2026-09-01

### Fixed

- SessionStart 不再執行常駐 `~/bin/macdoc --version`（PsychQuant/macdoc#161）。它先固定 system PATH，再以 `/usr/bin/codesign` 與 plugin-pinned `binary_sha256` 重驗 exact release bytes，只讀 installer sidecar 判斷版本；簽章／digest 不符、sidecar 缺失或版本不同時改嘗試一次 verified download。下載的 `.sha256` asset 也必須等於 plugin pin。這消除驗簽後從可替換路徑執行的 swap window，也避免 user-writable `~/bin` 劫持 trust-chain 工具；下載失敗仍維持 session fail-soft。

### Tests

- 新增共用驗證 library 與 resident binary 對抗測試：簽章不符的 binary 不得被執行；合法且 digest／sidecar 相符的 binary 只驗簽、不執行、不連網；release-pin、下載 bytes 與 codesign 三個 candidate gate 各有獨立負向測試，並以實際 signed v0.7.0 fixture 驗證正向路徑。

## [1.4.0] - 2026-08-19

### Changed

- **`binary_version` 0.6.0 → 0.7.0**。macdoc CLI v0.7.0 已發布（Developer ID 簽章 + Apple notarized，`spctl` 回 `Notarized Developer ID`），wrapper 會自動換裝。這個 bump 才是使用者真正拿到修正的那一步——**只動 `binary_version` 不會觸發 `plugin update`**，shell 版號不跟著走，修正就停在一個沒人拉取的 release 裡。
- **兩份 skill 的「0.7.0 尚未發布」警語改為已發布**。`skills/macdoc/SKILL.md` 與 `skills/swiftify/SKILL.md` 先前明寫「最新 release 是 0.6.0」，那在 0.7.0 出貨的當下就變成錯的敘述。

### Fixed（由 0.7.0 binary 帶來，非本 shell 的改動）

- **`word render --to-docx <既有目錄> --force` 不再把整個目錄換成一個檔案**（PsychQuant/ooxml-swift#109）。0.6.0 的行為是：拒絕訊息把目錄稱作「檔案」，操作者照著加 `--force`，`replaceItemAt` 對目錄目標會成功，整棵樹被替換成重建出的 docx，然後印「已寫入」、exit 0。實測 0.7.0 release binary：exit 64、訊息明寫「輸出路徑是一個目錄，不是檔案」、目錄與其內容原封不動。
- **輸出檔已存在時預設拒絕覆寫**，要 `--force`；**驗證失敗什麼都不寫出**（PsychQuant/che-word-mcp#180 / #181）。重建結果先落在同目錄暫存路徑，驗過才搬進位。

## [1.3.0] - 2026-08-19

### Added

- **`swiftify` skill**：docx → `.mdocx.swift` 腳本 → docx 的完整工作流。涵蓋 export / coverage 判讀 / slot 填寫 / render / byte-equal 驗證，CLI 與 MCP 兩個入口都列。明寫非目標：**不承諾產出可讀、可手改的 Swift**。
- **macdoc skill 補 `word` 子命令群**：先前「子命令總覽」表格完全沒有 `word` 這一列——`word reverse` 出貨已久卻在 skill 表面隱形。現含 `reverse` / `render` 的選項表與 fidelity 邊界。

### Changed

- **`binary_version` 0.5.0 → 0.6.0**：v0.5.0（2026-07-02）落後 71 個 commits，其中包含新的 `macdoc word render`。不 bump 的話，plugin 使用者下載到的 binary 沒有 skill 文件裡寫的命令。
- **fidelity 邊界改用實測數字陳述**：DSL 升級是 per-part 全有全無；含表格的文件整個 `document.xml` 落 raw channel。實測真實 NTU-REC 表單 **0.0% DSL（0 / 190479 bytes across 16 parts）**，產物是 byte-equal 封存而非可讀腳本。以「規則」而非「例外」的方式寫。

## [1.2.0] - 2026-07-02

### Added

- **CLI binary 自動安裝（PsychQuant/macdoc#114）**：`hooks/session-start.sh` 於 session 啟動比對 `~/bin/macdoc --version` 與 `binary_version`（=0.5.0，首次 CLI release），缺/不符即下載並以強制 sha256 + Developer ID requirement 驗證後安裝（與 MCP wrappers / release gate 同一把尺）。Session fail-soft（任何失敗警告即止、絕不擋 session）、artifact fail-closed（未驗過不裝）。arm64-only（CLI 依賴 MLX）。

## [Unreleased]

## [1.1.0] - (date unknown — please fill in)

### Changed
- macOS 原生文件處理 CLI — 格式轉換、VLM OCR（含 host profile 設定）、SRT 處理
