# Anthropic document-skills 對照：macdoc 已有的、可以補的、不適用的

> PsychQuant/macdoc#300 的產物。分析基準是 `anthropics/skills` 的 commit `719bc4d`（2026-12-22）裡
> `skills/docx`、`skills/pptx`、`skills/xlsx`、`skills/pdf` 四個資料夾；upstream 會持續改動，引用的路徑與
> 行為以這個 commit 為準。macdoc 這一側以 main `34c02f1` 的檔案與規格為準。
>
> 方法：只讀原始檔，也沒有複製它的程式碼；只執行過 §9 列出的兩個檢查，沒有執行 upstream 的其他腳本。讀過的是四份 `SKILL.md`、
> `pdf/FORMS.md` 的大綱、各腳本的檔頭說明，以及 `scripts/office/validators/` 各檢查的名稱與錯誤訊息；
> 除了那兩個檢查，沒有逐行讀實作，也沒有讀 `pdf/REFERENCE.md` 與 XSD 本身。沒有核對的地方在文中寫明，並彙整在 §9。
>
> 授權：四個資料夾各附 `LICENSE.txt`，內容是 Apache License 2.0；upstream 的 README 也寫這四個 skill
> 以 Apache 2.0 開放。要引用它的文字或程式時保留授權與出處。macdoc 的實作仍用 Swift，不搬 Python。

**一句話的結論**：值得帶回來的不是它的函式庫用法，而是三類「格式層」的知識：(1) 一個以原檔為基準、
只報新錯誤的結構驗證器；(2) 一份「PowerPoint 或 Word 會拒開或要求修復」的寫法清單；(3) 幾條 macdoc
的 issue 正在處理、而它已經寫成檢查的規則（`xml:space`、`w14:paraId` 的上限、註解的六個相關檔案、
刪除段落標記的語意）。它的驗收方式（LibreOffice 轉 PDF 再看圖）則比 macdoc 現有的做法弱，不採用。

## 1. 總表

| # | 項目 | upstream 的位置 | macdoc 現況 | 判斷 | 去處 |
|---|---|---|---|---|---|
| 1 | OOXML 結構驗證器，可用原檔當基準 | `scripts/office/validate.py`、`validators/`、`schemas/` | Layer 1 關卡檢查封裝與位元組保留，docx 的 XSD 驗證是 `macdoc docx validate`（#354），沒有 id 檢查；pptx 沒有任何驗證 | 可以補 | #278、#290、#327；docx 的 XSD 見 §10 |
| 2 | docx 的專屬檢查（`xml:space`、`paraId` 上限、樣式 id 重複、註解標記、修訂標記） | `validators/docx.py`、`validators/redlining.py` | 各自散在規格與 issue 裡 | 部分已有，四點可以補 | #336 的 C6、#324、#338、#262 |
| 3 | pptx 產生時會讓檔案損毀的寫法 | `pptx/SKILL.md`〈Creating with pptxgenjs — gotchas〉 | macdoc 不用 pptxgenjs；格式層的幾條還沒寫成規格 | 格式層的可以補，函式庫層的不適用 | #291、#290 |
| 4 | 結構化簡報（theme、layout、placeholder、section） | `pptx/SKILL.md`〈Structured decks〉、`scripts/apply_theme.js` | che-pptx-mcp 能讀 theme、master、layout，不能寫 theme | 可以補（設計輸入） | #290、#90 |
| 5 | 編輯既有簡報的封裝登記與清理 | `scripts/add_slide.py`、`clean.py`、`slide_text.py`、`thumbnail.py` | che-pptx-mcp 有複製、刪除、重排投影片與讀文字、備註；沒有算繪 | 要核對兩點 | #278、#90 |
| 6 | docx 的修訂、註解、run 合併 | `docx/SKILL.md`、`scripts/accept_changes.py`、`comment.py`、`merge_runs.py` | che-word-mcp 有修訂與註解工具；run 不合併 | 兩點可以補，run 合併不適用 | #239、#262 |
| 7 | 輸出的驗收方式 | 各 `SKILL.md` 的 Verify／QA 段 | 真實 Word 的算繪探針、PDF 逐像素比對 | 不採用；一個小檢查可以補 | #266 |
| 8 | xlsx 的公式重算與 openpyxl 陷阱 | `xlsx/SKILL.md`、`scripts/recalc.py` | 沒有 Excel 的產品實作（#135、#244 仍是設計） | 設計輸入 | #135、#244 |
| 9 | PDF 表單：可填欄位與不可填欄位兩條路 | `pdf/FORMS.md`、`pdf/scripts/` | `pdf form-fill` 只做疊印，拒絕帶表單欄位的原表 | 可填欄位是缺口 | 見 §10 |

## 2. 結構驗證器

**upstream 做什麼。** `validate.py <檔案或解開的資料夾> [--original <原檔>] [--auto-repair] [--author 名稱]`
對 docx、pptx 與它們的範本格式做下面幾類檢查，失敗訊息都點名檔案，多數也有行號（XSD 錯誤只有檔名與訊息）。
xlsx 一類只印出「不做 XSD 驗證」就以 0 結束，什麼都沒檢查，所以 #135、#244 沒有現成的驗證可以參考：

- 每個 XML part 格式正確；`mc:Ignorable` 列出的前綴都有宣告。
- 該唯一的 id 沒有重複（註解、書籤、投影片、母片、版面配置等）。圖形實際上不會查到：docx 的 `wp:docPr` id
  不在檢查範圍；投影片上的圖形，它讀的是 `p:sp` 自己的 id 屬性，但 id 寫在 `p:cNvPr`，所以兩個圖形同為 id 5 也會通過（合成檔實跑）。
- `.rels` 指到的檔案都存在；relationship id 不重複，文件裡引用的 `r:id` 都找得到，型別也對。
- `[Content_Types].xml` 的宣告：只查八種根元素的 XML part（`sld`、`sldLayout`、`sldMaster`、`presentation`、`document`、
  `workbook`、`worksheet`、`theme`）與非 XML 檔的副檔名。沒登記的 `comments.xml`、`footnotes.xml` 抓不到。
- 依 ISO/IEC 29500-4:2016 的 transitional schema、ECMA OPC 的 schema 與 Microsoft 的延伸 schema 做 XSD 驗證。
- 給了 `--original` 時，XSD 與投影片的檢查以原檔為基準，原檔本來就有的錯誤不算；封裝層的檢查
  （relationship、content type、圖表）不看基準，原檔帶來的問題照樣報。
- `--auto-repair` 修三件事：超出上限的 `durableId`（檔頭說明也寫了 `paraId`，但程式只檢查、不修）；有頭尾空白卻沒標
  `xml:space="preserve"` 的 `w:t`、`w:delText`、`w:instrText`、`w:delInstrText`；移除 zip 裡的資料夾條目並重寫檔案。

upstream 自己寫明「通過不代表檔案有效」：有些 PowerPoint 會修復的問題它抓不到。

**macdoc 現況。** `docx-mutation-certification` 規格的 Layer 1 關卡（`macdoc docx apply`）檢查：part 的集合
不變、意圖範圍外的 part 逐位元組相同、`DocxReader` 能重新開啟、每個 `.xml`／`.rels` 格式正確、每個 part
都有 content type、每個內部 relationship 的目標都存在。`word render --verify-against` 做 part 層級的逐位元組
比對。這兩者比 upstream 的「以原檔為基準」更嚴，因為沒動的地方必須一模一樣。`docx apply` 沒有的是：XSD 驗證、id 唯一性、
`r:id` 引用的檢查；pptx 這一側完全沒有驗證。

**可以補的。**

1. **被改動的 part 做 XSD 驗證，以原檔為基準只報新錯誤。** 逐位元組保留證明「沒動的地方沒壞」，但說不了
   「改動的地方合法」：raw slot 的替換目前只驗 XML 格式正確（#171），typed 重寫也只靠重新讀取。對 swiftify 的
   pptx 版本（#278）與 md → pptx（#290）尤其需要，因為那兩條路沒有 Word 那一套探針。Swift 這邊可以用系統內建
   libxml2 的 XML Schema 驗證（符合原生優先原則），schema 檔要另外確認來源與授權，不能直接假設
   可以從 upstream 搬。docx 這部分已由 `macdoc docx validate` 補上（#354），schema 檔由使用者自備。
2. **id 唯一性與 `r:id` 引用。** `word form apply --insert-after`、未來的 `--slot-list`（#327）與 pptx 的複製投影片
   都會新增元素，其中有些帶 id 或引用 relationship；這類檢查便宜，適合放進 Layer 1 或 DocxForm 的結果檢查。
3. **「通過不代表有效」要照寫。** macdoc 的證書目前把 Layer 2、Layer 3 記為 `notEvaluated`，做法一致；加了 XSD
   之後也只能主張「符合 schema」，不能主張「Word 打得開」。

## 3. docx 的專屬檢查

| upstream 的檢查 | 內容 | macdoc 的對應 | 建議 |
|---|---|---|---|
| `validate_whitespace_preservation` | `w:t` 有頭尾空白而沒有 `xml:space="preserve"` | DSL 輸出缺這個屬性、字會黏在一起，是 PsychQuant/ooxml-swift#259（#336 的 C6） | DSL 編譯執行的路徑在 PsychQuant/ooxml-swift 的 PR #263 處理（未合併），`word render` 解析腳本的路徑不在內；還原既有檔案的路徑要維持原檔寫法，不能自動補；讀回時照 Word 的規則去掉頭尾空白（#337 的驗證步驟已這樣寫） |
| `validate_id_constraints` | `w14:paraId` 必須小於 `0x80000000`；`durableId` 也有上限 | `ooxml-script-transcode` 規格已要求**自動產生**的 paraId 落在 `0x00000000` 與 `0x80000000` 之間（不含兩端） | **手寫的 paraId 工具不檢查**：`mdocx-author` skill（PR #341）已寫明範圍 `00000001` 到 `7FFFFFFF`；`word render`（0.17.0 實測）把 `FFFFFFFF` 與重複的 paraId 都照樣寫出、以 0 結束，應該拒絕或警告（#324） |
| `validate_style_ids` | 編輯讓 `styles.xml` 的同一個 style id 多定義一次時報錯，理由是 Word 只用最後一個，不會警告；原檔本來就有的重複會放行，沒有給 `--original` 時不檢查 | `defineStyle` 操作以第一個定義為準：同一個 id 再定義一次時不寫出、也不警告（`ooxml-operation-log` 規格如此寫，0.17.0 實測相同） | 手寫腳本把同一個樣式定義成兩種樣子（#324）、來源檔本來就有重複的樣式 id（#338）時會遇到，列入那兩張的測試 |
| `validate_comment_markers` | 只查兩件事：`commentRangeStart` 與 `commentRangeEnd` 成對；文件裡每個標記（含 `commentReference`）的 id 在 `comments.xml` 都有條目。反過來不查 | `word form apply` 刪除時會留下沒有引用的註解條目，或只剩引用（#262） | 這兩種情形它**都會放行**（單獨取出這個函式，以合成檔執行確認），#262 要自己定判準 |
| `validate_deletions`／`validate_insertions` | `w:del` 裡必須用 `w:delText`（與 `w:delInstrText`），`w:ins` 裡不該有不在 `w:del` 內的 `w:delText` | `docx-revision-parsing` 規格管讀取；PR #243 的腳本寫修訂 | 已有（PR #243，2026-12-25 合併）：腳本在刪除的 run 寫 `w:delText`，測試依修訂種類檢查標籤 |
| `RedliningValidator`（`--author`） | 比對原檔與改後的文字，找出沒有包在 `w:ins`／`w:del` 裡的改動；不論作者，`--author` 只標示這是修訂工作，不用來過濾 | PR #243 的腳本在寫出前做 reject-all／accept-all 的比對，範圍內更嚴 | 已有（PR #243，2026-12-25 合併），不必另外補 |

## 4. pptx：會讓檔案損毀或被要求修復的寫法

upstream 的清單大半是 pptxgenjs 的 API 陷阱，macdoc 不用這個函式庫，那些不適用。但其中幾條說的是
**PresentationML 本身的限制**，不論用什麼寫都成立，值得進 #291 的版面陷阱與 #290 的規格（以下是它的說法，
macdoc 這邊都還沒有實測）：

- `<p:presentation>` 的子元素要照 schema 的順序：`sldMasterIdLst`、`notesMasterIdLst`、`handoutMasterIdLst`、`sldIdLst`
  （ISO/IEC 29500-4 的 `CT_Presentation`）。upstream 叫人不要搬動 `sldIdLst` 之後的 `notesMasterIdLst`，說的是 pptxgenjs
  輸出的特例，不是格式的規定；自己寫檔時不要照那個順序。
- 顏色是 6 位十六進位，不帶 `#`；把透明度寫進 8 位色碼會讓檔案損毀。透明度另有屬性。
- 陰影的位移不能是負的。
- 堆疊長條圖與堆疊直條圖的資料標籤位置只能在內側（置中、內側末端、內側底端），放外側末端會讓檔案損毀。
- 用到副座標軸的組合圖，數值軸與類別軸都要各宣告兩個；只寫了軸的 id 而沒有宣告，PowerPoint 會丟掉那張圖。
- 刪掉有動畫的圖形時，同一張投影片的 `<p:timing>` 要一起刪，否則 PowerPoint 會要求修復。
- 寫進 `docProps/app.xml` 與版面配置名稱的文字要做 XML 跳脫（`&` 寫成 `&amp;`）。
- 文字方塊要帶 `txBox="1"`，否則螢幕閱讀器會把它讀成圖形；外觀沒有差別。
- 有頭尾空白的 `<a:t>` 要標 `xml:space="preserve"`。
- 一個清單項目一個 `<a:p>`；項目符號用 `<a:buChar>`、`<a:buAutoNum>`、`<a:buNone>`，不在文字裡打「•」。
  這一點與 #280 第 3 節的經驗一致。

另外兩條與 #280、#291 已記下的事互相印證：範本的佔位數與內容項目數不同時，多出來的整組（圖加文字框）
要刪掉，不能只清文字；以程式改 XML 時，不能用會改寫 namespace 前綴的方式重新序列化（macdoc 的做法是
字串層級的定點修改，本來就避開了）。

## 5. pptx：結構化簡報與編輯既有簡報

**結構化簡報。** upstream 的建議是：先定 theme（兩個字型加十二個主題色），顏色一律用主題色而不是寫死的
RGB，每一種頁框做成一個帶具名 placeholder 的 layout，內容以 placeholder 名稱填入，頁尾與頁碼放在 layout
而不是投影片上，再用 section 分段。它另外用一支後處理腳本把主題色寫進 `ppt/theme/theme1.xml`，因為
pptxgenjs 寫不了。

macdoc 現況：che-pptx-mcp 有 `get_theme`、`get_slide_master`、`get_slide_layouts`，plugin 的 README 寫明
「尚未提供 theme 寫入」；有 `set_placeholder_geometry`。#290 的 Expected 第 4 點「模板驅動：讀模板投影片的
版面與佔位框」是同一個方向。可以帶進 #290 設計的有三點：以 placeholder 名稱而不是座標填內容；頁的角色
對應到 layout 而不是對應到複製來的投影片；section 作為「頁的角色與順序」round-trip 的一部分。

**編輯既有簡報。** `add_slide.py` 的檔頭列出複製一張投影片要登記的五件事：新的 `slideN.xml` 與它的
`.rels`（拿掉備忘稿的引用，避免兩張投影片共用備忘稿）、`[Content_Types].xml`、`presentation.xml.rels` 的
新 `rId`、`<p:sldIdLst>` 的新 id、`docProps/app.xml` 的投影片數。它也寫明複製出來的投影片仍**引用**原本的
圖表與內嵌物件，改其中一張會動到另一張。`clean.py` 在刪除之後清掉沒有被引用的投影片、媒體、`.rels` 與
content type。

macdoc 現況：che-pptx-mcp 有 `duplicate_slide`、`delete_slide`、`reorder_slides`、`get_slide_text`、
`get_slide_notes`、`export_markdown`。**要核對的兩點**（沒有讀 pptx-swift 的實作，所以只能列成問題）：

1. `duplicate_slide` 有沒有做到上面五件登記，尤其是備忘稿與圖表是共用還是複製。
2. `delete_slide` 之後，沒有被引用的 part 與 content type 有沒有清掉。swiftify 的 pptx 版本（#278）若以
   「其餘 part 逐位元組不變」為契約，刪投影片就得明確定義哪些 part 可以消失。

`slide_text.py` 的輸出形式（每張投影片一段，含標題、文字、表格、圖表資料、圖片替代文字與備忘稿）與
#290 的「內容 round-trip 測試」要抽回的東西幾乎相同，可以當那份測試的欄位清單。

## 6. docx：修訂、註解、run 合併

- **刪除段落標記的語意（可以補，#239）。** upstream 寫明：被標記為刪除的段落標記表示「這一段併入下一段」，
  所以整段刪除是「每個 run 包 `w:del`」加上「段落標記也標刪除」；`w:rPr` 裡的 `<w:del/>` 必須排在其他子元素
  之前。它也記錄了兩個接受修訂的工具（pandoc 與 LibreOffice）在這裡的差異：刪掉文字卻留下空段落，自動編號時
  看起來像多了一個空的項目符號。#239 要做的 `--revisions final|original|markup` 正好要處理段落標記的新增與
  刪除，`final` 應該照 Word 的做法把段落併起來，並用這個情況當測試。
- **註解牽涉的檔案不只一個（可以補，#262）。** 新增一則註解要寫 `comments.xml`、`commentsExtended.xml`、
  `commentsIds.xml`、`commentsExtensible.xml`，加上 relationship 與 content type。che-word-mcp 有
  `insert_comment`、`reply_to_comment`、`resolve_comment`、`sync_extended_comments`。#262 討論「刪掉的註解在
  `comments.xml` 留下沒有引用的條目」時，要一起看另外三個檔案裡的對應條目。
- **run 合併（不適用）。** `merge_runs.py` 把格式相同的相鄰 run 併起來，並去掉 rsid 屬性與 `proofErr`，
  好讓字串搜尋找得到跨 run 的文字。這與 macdoc 的底線相反：沒有要改的 run 不能動。macdoc 的做法是在讀取端
  處理跨 run 的文字，寫入端只動被點名的地方。它提到的一個細節倒是通用的：沒有 `xml:space="preserve"` 的
  `w:t` 頭尾空白不會被畫出來，所以「搜尋到的文字」要以 Word 畫出來的為準。
- **建立新文件的陷阱（不適用）。** 那一段是 docx-js 的 API 陷阱：表格要同時設表格欄寬與每格寬度；表格網底要用
  `clear` 而不是 `solid`（否則是黑的）；標題樣式要各自設字型、段前段後與 `keepNext`。`word-builder-swift` 自 1.0.0 起
  只包裝 ooxml-swift 的編輯操作，自己不產生表格、網底與標題樣式，沒有預設值可以核對。

## 7. 驗收方式

upstream 的 docx 與 pptx 都用「LibreOffice 轉 PDF，再轉成圖來看」；它自己也寫明這有限制：LibreOffice 會
替換沒有的字型，替換後字寬不同，預覽上的溢出與實際不一定相同，所以它列了一份「預覽可信」的字型名單。

macdoc 不採用這條路。#280 第 4 節已經記下 LibreOffice 在中英文之間自動加間距、與 PowerPoint 行寬不同；
docx 這邊的 `docs/render-effect-registry.md` 要求每條主張都經過真實 Word 的算繪探針；PDF 表單則是逐像素比對。
兩邊對「看圖只能輔助、不能當證明」的判斷一致，差別在 macdoc 用真正的應用程式當基準。

一個可以順手補的小檢查：upstream 在驗收前會先刪掉 zip 裡的資料夾條目，理由是「經由雲端共同編輯服務開啟時，
Word 拒絕過帶資料夾條目的檔案」。macdoc 寫出 docx 的幾條路徑（`DocxWriter`、`DocxPackage.rewriteDocument`、
raw channel 的重播）有沒有可能寫出資料夾條目，**沒有核對**；#266 在訂 entry 名稱的規則，可以一起決定
（來源檔本來就有資料夾條目時是否照抄，也要定）。

## 8. xlsx 與 PDF

**xlsx（#135、#244 的設計輸入）。** 三件與 che-excel-mcp 設計直接相關：

- 用函式庫寫進去的公式沒有快取值，重算之前任何讀快取值的工具都讀到空的。upstream 的做法是讓 LibreOffice 在
  **副本**上重算，只把算出來的值寫回原檔，其餘不動；並區分「有錯誤」與「算不出來」（LibreOffice 沒有的函式、
  連到別的活頁簿）。#135 的 `recalculate` 打算用真正的 Excel，可以沿用「在副本上算、只寫回值」與這個區分。
- 讀一份模型要讀兩次（一次公式、一次值）；以「只讀值」的方式開啟後再存檔，會把所有公式換成常數。#244 的
  reverse 要同時保留公式與值時會遇到。
- 存檔會遺失的東西：巨集（要明確保留）、文字方塊與圖形、交叉分析篩選器、儲存格內部分粗體的文字。#244 的
  「XML part 層級逐位元組相同」契約本來就擋得住這些，可以把這份清單當 fixture 的來源。

#135 自己記下的 inline strings 問題不在 upstream 的清單裡。

**PDF 表單（缺口）。** upstream 先判斷 PDF 有沒有可填欄位：有的話直接填欄位值；沒有的話才在頁面上加文字註解，
並在填之前驗證每個欄位框的位置、畫一張驗證圖。macdoc 的 `pdf form-fill` 只有後一條路（做得更嚴：原表逐字
複製、五項逐像素檢查），而且**拒絕帶表單欄位的原表**。所以「原表本身是可填 PDF」目前沒有路可走。PDFKit 能讀寫
表單欄位的值，符合原生優先原則；要不要做、驗證怎麼定（填欄位值之後頁面外觀由閱讀程式產生，逐像素比對的前提
不同），另開了一張 issue 討論（§10）。

## 9. 沒有讀、沒有驗證的部分

- upstream 的腳本只單獨執行過兩個檢查：`validate_comment_markers`（§3）與 `validate_unique_ids`（§2，書籤、`wp:docPr` 與投影片圖形的 id）；「會讓檔案損毀」這類說法是它的主張，macdoc 這邊沒有重現。
- 沒有讀 `pptx-swift` 的實作，`ooxml-swift` 只查了 §3 寫明實測的兩點；凡是寫「要核對」「沒有核對」的地方都是問題，不是結論。
- 沒有讀 XSD 檔與 `pdf/REFERENCE.md`；`pdf/FORMS.md` 只讀了大綱與開頭。
- 「PDFKit 能讀寫表單欄位的值」來自對系統函式庫的一般認識，沒有寫程式試過。libxml2 的 XML Schema 驗證後來用在 `macdoc docx validate`（#354）。

## 10. 後續去處

標為「可以補」「要核對」或「設計輸入」的每一項，都記到對應的 issue 或另開了 issue。寫進去的是 upstream 的說法與要決定的事，除了第一列已完成、第二列有未合併的 PR（PsychQuant/ooxml-swift 的 #263），
其餘在寫這份紀錄時（2026-12-25）都還沒有實作。

| 動作 | 對象 | 紀錄 |
|---|---|---|
| `mdocx-author` skill 寫明手寫 `paraId` 的範圍 | #337 | 已完成，見 PR #341 |
| DSL 寫出的文字頭尾有空白時帶 `xml:space="preserve"`，並加測試（還原既有檔案的路徑維持原檔寫法） | PsychQuant/ooxml-swift#259（#336 的 C6） | [PsychQuant/ooxml-swift#259 留言](https://github.com/PsychQuant/ooxml-swift/issues/259#issuecomment-8057222416) |
| 註解的四個檔案一起處理；upstream 的註解檢查不涵蓋的兩種情形要自訂判準 | #262 | [#262 留言](https://github.com/PsychQuant/macdoc/issues/262#issuecomment-8057188335) |
| 新增元素後的 id 唯一性與 `r:id` 引用檢查（§2 第 2 點） | #327 | [#327 留言](https://github.com/PsychQuant/macdoc/issues/327#issuecomment-8057207658) |
| 手寫的 paraId 超出範圍或重複時拒絕或警告（§3） | #324 | [#324 留言](https://github.com/PsychQuant/macdoc/issues/324#issuecomment-8057202781) |
| 同一個樣式 id 定義兩次的測試（§3） | #324、#338 | [#324 留言](https://github.com/PsychQuant/macdoc/issues/324#issuecomment-8057202781)、[#338 留言](https://github.com/PsychQuant/macdoc/issues/338#issuecomment-8057213578) |
| 段落標記刪除時把段落併起來，並當成 `--revisions final` 的測試 | #239 | [#239 留言](https://github.com/PsychQuant/macdoc/issues/239#issuecomment-8057182725) |
| §4 的格式層限制寫進版面陷阱與規格 | #291、#290 | [#291 留言](https://github.com/PsychQuant/macdoc/issues/291#issuecomment-8057199109)、[#290 留言](https://github.com/PsychQuant/macdoc/issues/290#issuecomment-8057195910) |
| `duplicate_slide`、`delete_slide` 的封裝登記與清理對照 §5 核對 | #278、#90 | [#278 留言](https://github.com/PsychQuant/macdoc/issues/278#issuecomment-8057193552)、[#90 留言](https://github.com/PsychQuant/macdoc/issues/90#issuecomment-8057219461) |
| 以原檔為基準的 XSD 驗證（pptx） | #278、#290 | [#278 留言](https://github.com/PsychQuant/macdoc/issues/278#issuecomment-8057193552)、[#290 留言](https://github.com/PsychQuant/macdoc/issues/290#issuecomment-8057195910) |
| 以原檔為基準的 XSD 驗證（docx） | 新 issue，之後以 `macdoc docx validate` 補上 | [#354](https://github.com/PsychQuant/macdoc/issues/354) |
| 結構化投影片：以佔位框名稱填入、角色對版面、章節（section）、寫出主題 | #290、#90 | [#290 留言](https://github.com/PsychQuant/macdoc/issues/290#issuecomment-8057195910)、[#90 留言](https://github.com/PsychQuant/macdoc/issues/90#issuecomment-8057219461) |
| zip 資料夾條目的處理 | #266 | [#266 留言](https://github.com/PsychQuant/macdoc/issues/266#issuecomment-8057190690) |
| 重算在副本上做、區分「有錯誤」與「算不出來」；公式與值分開讀 | #135、#244 | [#135 留言](https://github.com/PsychQuant/macdoc/issues/135#issuecomment-8057179228)、[#244 留言](https://github.com/PsychQuant/macdoc/issues/244#issuecomment-8057185788) |
| 可填欄位的 PDF 表單 | 新 issue | [#353](https://github.com/PsychQuant/macdoc/issues/353) |
