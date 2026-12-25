## Context

系統的 libxml2（2.9.14 實測）能載入第 5 版 Part 4 的整組 schema，載入約 0.1 秒。用 49 份 Word 存出的公開測試檔試過：42 份沒有任何問題，其餘 7 份報出的都是檔案真的違反 schema（例如表格缺 `w:tblGrid`、`w:zoom` 缺 `w:percent`）。

## Decisions

### 使用者自備 schema，並且只收第 5 版的形式

第 1 版的 schema 會把新版 Word 正常寫出的內容判成錯誤。第 1 版把 DrawingML 拆成很多檔，同一個 namespace 有好幾個檔案；第 5 版每個 namespace 一個檔。載入時遇到重複的 namespace 就拒絕。

標準的 `.xsd` 引用 `xml:space` 卻沒有說定義在哪裡，`wml.xsd` 也連不到圖片與圖表的 schema，所以在暫存目錄寫一份只有 `import` 的 schema 把它們接起來。VML 不接：Word 自己寫的 VML 就不照它的 schema。

### 先處理 markup compatibility，再驗證

依 ECMA-376 Part 3 拿掉 `mc:Ignorable` 的元素與屬性（`mc:ProcessContent` 的保留內容），`mc:AlternateContent` 選第一個 namespace 都認得的 `mc:Choice`，沒有就用 `mc:Fallback`。Word 自己的延伸 namespace（`http://schemas.microsoft.com/office/…`）不論有沒有標 `mc:Ignorable` 都拿掉，因為 Word 認得它們。

### 逐輪取出放錯的元素

libxml2 在同一層遇到第一個放錯的元素之後，就不再檢查後面的兄弟元素。原檔本來就有的一個錯，會遮住它後面所有新增的錯。所以每輪把放錯的元素（以及緊接在後的同名元素）記下來並取出，再驗證一次，直到沒有。放錯的元素裡面沒有型別可以對照，檢查不到；它的內容和原檔不同時，這個 part 列為沒有檢查完。輪數上限 200。

### 比對用元素與種類，不用位置

改動會讓位置移動。兩份檔案的問題以「不含位置的路徑＋種類（屬性與值的問題再加訊息）」計數，多出來的才是新的。同樣的問題有好幾個時，周圍內容沒變的優先當成舊的。代價：同一次改動修好一處、又在別處造成一模一樣的錯，會當成原有的。
