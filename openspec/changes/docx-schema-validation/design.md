## Context

系統的 libxml2（2.9.14 實測）能載入第 5 版 Part 4 的整組 schema，載入約 0.1 秒。用 49 份 Word 存出的公開測試檔試過：42 份沒有任何問題，其餘 7 份報出的都是檔案真的違反 schema（例如表格缺 `w:tblGrid`、`w:zoom` 缺 `w:percent`）。

## Decisions

### 使用者自備 schema，並且只收第 5 版的形式

第 1 版的 schema 會把新版 Word 正常寫出的內容判成錯誤。第 1 版把 DrawingML 拆成很多檔，同一個 namespace 有好幾個檔案；第 5 版每個 namespace 一個檔。載入時遇到重複的 namespace 就拒絕。

標準的 `.xsd` 引用 `xml:space` 卻沒有說定義在哪裡，`wml.xsd` 也連不到圖片與圖表的 schema，所以在暫存目錄寫一份只有 `import` 的 schema 把它們接起來。VML 不接：Word 自己寫的 VML 就不照它的 schema。

### 先處理 markup compatibility，再驗證

依 ECMA-376 Part 3 拿掉 `mc:Ignorable` 的元素與屬性（`mc:ProcessContent` 的保留內容），`mc:AlternateContent` 選第一個 namespace 都認得的 `mc:Choice`，沒有就用 `mc:Fallback`。Word 自己的延伸 namespace（`http://schemas.microsoft.com/office/…`）不論有沒有標 `mc:Ignorable` 都拿掉，因為 Word 認得它們。

### 逐輪取出放錯的元素

libxml2 在同一層遇到第一個放錯的元素之後，就不再檢查後面的兄弟元素。原檔本來就有的一個錯，會遮住它後面所有新增的錯。所以每輪把放錯的元素（以及緊接在後的同名元素）記下來並取出，再驗證一次，直到沒有。放錯的元素（和不准有子元素卻有的）沒有型別可以對照，屬性與內容都檢查不到；它和原檔不同時，這個 part 列為沒有檢查完。輪數上限 200。

取出之後，父元素可能因此缺少必要的子元素。同一個父元素裡有新放錯的元素時不另外報缺少；沒有的話，缺少的那一個是別的改動造成的，照常報出。

### 沒檢查到的 part 不能算通過

佈景主題、自訂 XML 這類 part 本來就不在這組 schema 裡，列出來就好。主文件、Strict 的 WordprocessingML，以及原檔可以檢查而新檔不行的 part 不同：它們沒檢查時，整份檔案不能說符合 schema，命令以非 0 結束。主文件依 `_rels/.rels` 找，沒有寫的話當成 `word/document.xml`。

`mc:Choice` 需要的 namespace 不在 schema 裡時（例如新版 Word 的文字方塊），檢查的是給舊版 Word 的 `mc:Fallback`，輸出會說明是哪些 part。

### 比對用元素與種類，不用位置

改動會讓位置移動。兩份檔案的問題以「不含位置的路徑＋種類（屬性與值的問題再加訊息）」計數，多出來的才是新的。同樣的問題有好幾個時，周圍內容沒變的優先當成舊的。代價：同一次改動修好一處、又在別處造成一模一樣的錯，會當成原有的。
