# 十頁的測試文件

> 這份文件是固定的測試資料，內容不要修改；頁數改變代表排版改變了。

## 第 1 節　版面與紙張

這份文件用來量測 Markdown 轉成 PDF 的速度，內容本身也在說明排版引擎做了哪些事。每一頁的大小是 A4，也就是 210 × 297 mm，四邊各留 72 pt 的邊界，所以實際排文字的區域是 451 × 698 pt。The page size and the margins are fixed for this fixture, so the number of pages only changes when the layout itself changes.

### 1.1 目的

清單的每個項目前面有一個記號，項目的文字換行時會對齊第一行的文字，不會回到記號的下面。巢狀的清單往右縮排一層。有編號的清單從第一個項目寫的數字開始，之後每個項目加一。

1. 讀取 Markdown 檔並解析成語法樹
2. 把語法樹轉成帶樣式的文字，同時記下每個字在原始檔的位置
3. 一頁一頁排版，決定每一頁放哪些字
4. 把每一頁畫進 PDF

### 1.2 做法

圖片只接受本機的檔案，路徑相對於 Markdown 檔所在的資料夾。圖片比內文區域大的時候會等比例縮小，比較小的時候維持原本的大小。網路上的圖片不會下載，改成顯示替代文字，並且在轉換結束時列出警告。更多說明見[專案首頁](https://example.com/macdoc)。

| 元素 | 樣式 | 頁數的影響 |
|:---|:---:|---:|
| 標題 | 較大、較粗 | 跟著下一段 |
| 清單 | 記號加縮排 | 逐行分頁 |
| 表格 | 框線與表頭 | 整列移動 |
| 第 1 節 | 內文 | 1 |

內文預設使用 PingFang TC 11 pt，標題使用同一個家族比較粗的字重，程式碼使用系統的等寬字型。指定的字型沒有安裝時，會改用同樣大小的系統字型，轉換不會因此失敗。

表格的第一列是表頭，底色比較深，字也比較粗。每一欄可以靠左、置中或靠右，由分隔列的冒號決定。一列放不進這一頁剩下的空間時，整列會移到下一頁，不會從中間切開。

### 1.3 補充

程式碼區塊用等寬字型，並且保留原本的換行與每一行開頭的空白。區塊有淺灰色的底色，寬度跟內文一樣。Code blocks are never reflowed: a long line is wrapped at the edge of the block, and the indentation of every line is kept exactly as it was written.

- 第 1 節的第一個重點：先確認這一節要說明的是哪一種元素
- 第二個重點：同一種元素在每一頁的樣子要一樣
  - 巢狀項目：縮排一層
  - 巢狀項目：再舉一個例子
- 第三個重點：放不下的內容移到下一頁，不能消失

## 第 2 節　段落與行距

一個段落排完之後，下一個段落會隔開一小段距離。行與行之間的距離由字型決定，中文字與英文字混排時，同一行的高度取兩者之中比較高的那一個。**粗體**、*斜體*、~~刪除線~~ 與 `inline code` 都只是同一行裡的不同樣式，不會改變段落的結構。

### 2.1 原則

程式碼區塊用等寬字型，並且保留原本的換行與每一行開頭的空白。區塊有淺灰色的底色，寬度跟內文一樣。Code blocks are never reflowed: a long line is wrapped at the edge of the block, and the indentation of every line is kept exactly as it was written.

```swift
let converter = MarkdownPDFConverter()
let output = try converter.convert(input: url)   // 第 2 節的例子
for warning in output.warnings {
    print(warning)
}
try output.data.write(to: destination)
```

### 2.2 例子

分頁由排版引擎決定，Markdown 本身沒有換頁的語法。引擎一頁一頁地排，排到放不下為止，再換下一頁。Every page is laid out in its own container, which is why the position of a character can be answered with a page number and a rectangle on that page.

- [x] 頁數正確
- [x] 文字可以選取
- [ ] 圖片的方向資訊尚未處理

轉換的結果是一個 PDF 檔，文字可以選取與搜尋，連結可以點。The text layer of the PDF holds the same characters as the source: no Markdown syntax, and no substitute characters for the ideographs.

圖片只接受本機的檔案，路徑相對於 Markdown 檔所在的資料夾。圖片比內文區域大的時候會等比例縮小，比較小的時候維持原本的大小。網路上的圖片不會下載，改成顯示替代文字，並且在轉換結束時列出警告。更多說明見[專案首頁](https://example.com/macdoc)。

### 2.3 注意事項

表格的第一列是表頭，底色比較深，字也比較粗。每一欄可以靠左、置中或靠右，由分隔列的冒號決定。一列放不進這一頁剩下的空間時，整列會移到下一頁，不會從中間切開。

1. 讀取 Markdown 檔並解析成語法樹
2. 把語法樹轉成帶樣式的文字，同時記下每個字在原始檔的位置
3. 一頁一頁排版，決定每一頁放哪些字
4. 把每一頁畫進 PDF

## 第 3 節　標題的層級

標題有六個層級，層級越高字越大。標題不會單獨留在一頁的最後一行：如果標題後面的內容放不進這一頁，標題會跟著移到下一頁。A heading that ends a page would leave the reader without the text it introduces, so the engine keeps the heading with the paragraph that follows it.

### 3.1 規則

表格的第一列是表頭，底色比較深，字也比較粗。每一欄可以靠左、置中或靠右，由分隔列的冒號決定。一列放不進這一頁剩下的空間時，整列會移到下一頁，不會從中間切開。

| 元素 | 樣式 | 頁數的影響 |
|:---|:---:|---:|
| 標題 | 較大、較粗 | 跟著下一段 |
| 清單 | 記號加縮排 | 逐行分頁 |
| 表格 | 框線與表頭 | 整列移動 |
| 第 3 節 | 內文 | 3 |

### 3.2 例外

內文預設使用 PingFang TC 11 pt，標題使用同一個家族比較粗的字重，程式碼使用系統的等寬字型。指定的字型沒有安裝時，會改用同樣大小的系統字型，轉換不會因此失敗。

- 第 3 節的第一個重點：先確認這一節要說明的是哪一種元素
- 第二個重點：同一種元素在每一頁的樣子要一樣
  - 巢狀項目：縮排一層
  - 巢狀項目：再舉一個例子
- 第三個重點：放不下的內容移到下一頁，不能消失

這份文件用來量測 Markdown 轉成 PDF 的速度，內容本身也在說明排版引擎做了哪些事。每一頁的大小是 A4，也就是 210 × 297 mm，四邊各留 72 pt 的邊界，所以實際排文字的區域是 451 × 698 pt。The page size and the margins are fixed for this fixture, so the number of pages only changes when the layout itself changes.

分頁由排版引擎決定，Markdown 本身沒有換頁的語法。引擎一頁一頁地排，排到放不下為止，再換下一頁。Every page is laid out in its own container, which is why the position of a character can be answered with a page number and a rectangle on that page.

### 3.3 常見問題

圖片只接受本機的檔案，路徑相對於 Markdown 檔所在的資料夾。圖片比內文區域大的時候會等比例縮小，比較小的時候維持原本的大小。網路上的圖片不會下載，改成顯示替代文字，並且在轉換結束時列出警告。更多說明見[專案首頁](https://example.com/macdoc)。

```swift
let converter = MarkdownPDFConverter()
let output = try converter.convert(input: url)   // 第 3 節的例子
for warning in output.warnings {
    print(warning)
}
try output.data.write(to: destination)
```

## 第 4 節　清單

清單的每個項目前面有一個記號，項目的文字換行時會對齊第一行的文字，不會回到記號的下面。巢狀的清單往右縮排一層。有編號的清單從第一個項目寫的數字開始，之後每個項目加一。

### 4.1 寫法

圖片只接受本機的檔案，路徑相對於 Markdown 檔所在的資料夾。圖片比內文區域大的時候會等比例縮小，比較小的時候維持原本的大小。網路上的圖片不會下載，改成顯示替代文字，並且在轉換結束時列出警告。更多說明見[專案首頁](https://example.com/macdoc)。

- [x] 頁數正確
- [x] 文字可以選取
- [ ] 圖片的方向資訊尚未處理

### 4.2 結果

轉換的結果是一個 PDF 檔，文字可以選取與搜尋，連結可以點。The text layer of the PDF holds the same characters as the source: no Markdown syntax, and no substitute characters for the ideographs.

1. 讀取 Markdown 檔並解析成語法樹
2. 把語法樹轉成帶樣式的文字，同時記下每個字在原始檔的位置
3. 一頁一頁排版，決定每一頁放哪些字
4. 把每一頁畫進 PDF

一個段落排完之後，下一個段落會隔開一小段距離。行與行之間的距離由字型決定，中文字與英文字混排時，同一行的高度取兩者之中比較高的那一個。**粗體**、*斜體*、~~刪除線~~ 與 `inline code` 都只是同一行裡的不同樣式，不會改變段落的結構。

內文預設使用 PingFang TC 11 pt，標題使用同一個家族比較粗的字重，程式碼使用系統的等寬字型。指定的字型沒有安裝時，會改用同樣大小的系統字型，轉換不會因此失敗。

### 4.3 對照

分頁由排版引擎決定，Markdown 本身沒有換頁的語法。引擎一頁一頁地排，排到放不下為止，再換下一頁。Every page is laid out in its own container, which is why the position of a character can be answered with a page number and a rectangle on that page.

| 元素 | 樣式 | 頁數的影響 |
|:---|:---:|---:|
| 標題 | 較大、較粗 | 跟著下一段 |
| 清單 | 記號加縮排 | 逐行分頁 |
| 表格 | 框線與表頭 | 整列移動 |
| 第 4 節 | 內文 | 4 |

## 第 5 節　程式碼

程式碼區塊用等寬字型，並且保留原本的換行與每一行開頭的空白。區塊有淺灰色的底色，寬度跟內文一樣。Code blocks are never reflowed: a long line is wrapped at the edge of the block, and the indentation of every line is kept exactly as it was written.

### 5.1 輸入

分頁由排版引擎決定，Markdown 本身沒有換頁的語法。引擎一頁一頁地排，排到放不下為止，再換下一頁。Every page is laid out in its own container, which is why the position of a character can be answered with a page number and a rectangle on that page.

- 第 5 節的第一個重點：先確認這一節要說明的是哪一種元素
- 第二個重點：同一種元素在每一頁的樣子要一樣
  - 巢狀項目：縮排一層
  - 巢狀項目：再舉一個例子
- 第三個重點：放不下的內容移到下一頁，不能消失

### 5.2 輸出

這份文件用來量測 Markdown 轉成 PDF 的速度，內容本身也在說明排版引擎做了哪些事。每一頁的大小是 A4，也就是 210 × 297 mm，四邊各留 72 pt 的邊界，所以實際排文字的區域是 451 × 698 pt。The page size and the margins are fixed for this fixture, so the number of pages only changes when the layout itself changes.

```swift
let converter = MarkdownPDFConverter()
let output = try converter.convert(input: url)   // 第 5 節的例子
for warning in output.warnings {
    print(warning)
}
try output.data.write(to: destination)
```

標題有六個層級，層級越高字越大。標題不會單獨留在一頁的最後一行：如果標題後面的內容放不進這一頁，標題會跟著移到下一頁。A heading that ends a page would leave the reader without the text it introduces, so the engine keeps the heading with the paragraph that follows it.

轉換的結果是一個 PDF 檔，文字可以選取與搜尋，連結可以點。The text layer of the PDF holds the same characters as the source: no Markdown syntax, and no substitute characters for the ideographs.

### 5.3 小結

內文預設使用 PingFang TC 11 pt，標題使用同一個家族比較粗的字重，程式碼使用系統的等寬字型。指定的字型沒有安裝時，會改用同樣大小的系統字型，轉換不會因此失敗。

- [x] 頁數正確
- [x] 文字可以選取
- [ ] 圖片的方向資訊尚未處理

## 第 6 節　表格

表格的第一列是表頭，底色比較深，字也比較粗。每一欄可以靠左、置中或靠右，由分隔列的冒號決定。一列放不進這一頁剩下的空間時，整列會移到下一頁，不會從中間切開。

### 6.1 結構

內文預設使用 PingFang TC 11 pt，標題使用同一個家族比較粗的字重，程式碼使用系統的等寬字型。指定的字型沒有安裝時，會改用同樣大小的系統字型，轉換不會因此失敗。

1. 讀取 Markdown 檔並解析成語法樹
2. 把語法樹轉成帶樣式的文字，同時記下每個字在原始檔的位置
3. 一頁一頁排版，決定每一頁放哪些字
4. 把每一頁畫進 PDF

### 6.2 對齊

一個段落排完之後，下一個段落會隔開一小段距離。行與行之間的距離由字型決定，中文字與英文字混排時，同一行的高度取兩者之中比較高的那一個。**粗體**、*斜體*、~~刪除線~~ 與 `inline code` 都只是同一行裡的不同樣式，不會改變段落的結構。

| 元素 | 樣式 | 頁數的影響 |
|:---|:---:|---:|
| 標題 | 較大、較粗 | 跟著下一段 |
| 清單 | 記號加縮排 | 逐行分頁 |
| 表格 | 框線與表頭 | 整列移動 |
| 第 6 節 | 內文 | 6 |

清單的每個項目前面有一個記號，項目的文字換行時會對齊第一行的文字，不會回到記號的下面。巢狀的清單往右縮排一層。有編號的清單從第一個項目寫的數字開始，之後每個項目加一。

這份文件用來量測 Markdown 轉成 PDF 的速度，內容本身也在說明排版引擎做了哪些事。每一頁的大小是 A4，也就是 210 × 297 mm，四邊各留 72 pt 的邊界，所以實際排文字的區域是 451 × 698 pt。The page size and the margins are fixed for this fixture, so the number of pages only changes when the layout itself changes.

### 6.3 延伸

轉換的結果是一個 PDF 檔，文字可以選取與搜尋，連結可以點。The text layer of the PDF holds the same characters as the source: no Markdown syntax, and no substitute characters for the ideographs.

- 第 6 節的第一個重點：先確認這一節要說明的是哪一種元素
- 第二個重點：同一種元素在每一頁的樣子要一樣
  - 巢狀項目：縮排一層
  - 巢狀項目：再舉一個例子
- 第三個重點：放不下的內容移到下一頁，不能消失

## 第 7 節　圖片與連結

圖片只接受本機的檔案，路徑相對於 Markdown 檔所在的資料夾。圖片比內文區域大的時候會等比例縮小，比較小的時候維持原本的大小。網路上的圖片不會下載，改成顯示替代文字，並且在轉換結束時列出警告。更多說明見[專案首頁](https://example.com/macdoc)。

### 7.1 本機檔案

轉換的結果是一個 PDF 檔，文字可以選取與搜尋，連結可以點。The text layer of the PDF holds the same characters as the source: no Markdown syntax, and no substitute characters for the ideographs.

```swift
let converter = MarkdownPDFConverter()
let output = try converter.convert(input: url)   // 第 7 節的例子
for warning in output.warnings {
    print(warning)
}
try output.data.write(to: destination)
```

### 7.2 網路資源

標題有六個層級，層級越高字越大。標題不會單獨留在一頁的最後一行：如果標題後面的內容放不進這一頁，標題會跟著移到下一頁。A heading that ends a page would leave the reader without the text it introduces, so the engine keeps the heading with the paragraph that follows it.

- [x] 頁數正確
- [x] 文字可以選取
- [ ] 圖片的方向資訊尚未處理

程式碼區塊用等寬字型，並且保留原本的換行與每一行開頭的空白。區塊有淺灰色的底色，寬度跟內文一樣。Code blocks are never reflowed: a long line is wrapped at the edge of the block, and the indentation of every line is kept exactly as it was written.

一個段落排完之後，下一個段落會隔開一小段距離。行與行之間的距離由字型決定，中文字與英文字混排時，同一行的高度取兩者之中比較高的那一個。**粗體**、*斜體*、~~刪除線~~ 與 `inline code` 都只是同一行裡的不同樣式，不會改變段落的結構。

## 第 8 節　分頁的規則

分頁由排版引擎決定，Markdown 本身沒有換頁的語法。引擎一頁一頁地排，排到放不下為止，再換下一頁。Every page is laid out in its own container, which is why the position of a character can be answered with a page number and a rectangle on that page.

### 8.1 順序

這份文件用來量測 Markdown 轉成 PDF 的速度，內容本身也在說明排版引擎做了哪些事。每一頁的大小是 A4，也就是 210 × 297 mm，四邊各留 72 pt 的邊界，所以實際排文字的區域是 451 × 698 pt。The page size and the margins are fixed for this fixture, so the number of pages only changes when the layout itself changes.

| 元素 | 樣式 | 頁數的影響 |
|:---|:---:|---:|
| 標題 | 較大、較粗 | 跟著下一段 |
| 清單 | 記號加縮排 | 逐行分頁 |
| 表格 | 框線與表頭 | 整列移動 |
| 第 8 節 | 內文 | 8 |

### 8.2 邊界

清單的每個項目前面有一個記號，項目的文字換行時會對齊第一行的文字，不會回到記號的下面。巢狀的清單往右縮排一層。有編號的清單從第一個項目寫的數字開始，之後每個項目加一。

- 第 8 節的第一個重點：先確認這一節要說明的是哪一種元素
- 第二個重點：同一種元素在每一頁的樣子要一樣
  - 巢狀項目：縮排一層
  - 巢狀項目：再舉一個例子
- 第三個重點：放不下的內容移到下一頁，不能消失

表格的第一列是表頭，底色比較深，字也比較粗。每一欄可以靠左、置中或靠右，由分隔列的冒號決定。一列放不進這一頁剩下的空間時，整列會移到下一頁，不會從中間切開。

標題有六個層級，層級越高字越大。標題不會單獨留在一頁的最後一行：如果標題後面的內容放不進這一頁，標題會跟著移到下一頁。A heading that ends a page would leave the reader without the text it introduces, so the engine keeps the heading with the paragraph that follows it.

## 第 9 節　字型

內文預設使用 PingFang TC 11 pt，標題使用同一個家族比較粗的字重，程式碼使用系統的等寬字型。指定的字型沒有安裝時，會改用同樣大小的系統字型，轉換不會因此失敗。

### 9.1 預設值

一個段落排完之後，下一個段落會隔開一小段距離。行與行之間的距離由字型決定，中文字與英文字混排時，同一行的高度取兩者之中比較高的那一個。**粗體**、*斜體*、~~刪除線~~ 與 `inline code` 都只是同一行裡的不同樣式，不會改變段落的結構。

- [x] 頁數正確
- [x] 文字可以選取
- [ ] 圖片的方向資訊尚未處理

### 9.2 替代

程式碼區塊用等寬字型，並且保留原本的換行與每一行開頭的空白。區塊有淺灰色的底色，寬度跟內文一樣。Code blocks are never reflowed: a long line is wrapped at the edge of the block, and the indentation of every line is kept exactly as it was written.

1. 讀取 Markdown 檔並解析成語法樹
2. 把語法樹轉成帶樣式的文字，同時記下每個字在原始檔的位置
3. 一頁一頁排版，決定每一頁放哪些字
4. 把每一頁畫進 PDF

圖片只接受本機的檔案，路徑相對於 Markdown 檔所在的資料夾。圖片比內文區域大的時候會等比例縮小，比較小的時候維持原本的大小。網路上的圖片不會下載，改成顯示替代文字，並且在轉換結束時列出警告。更多說明見[專案首頁](https://example.com/macdoc)。

清單的每個項目前面有一個記號，項目的文字換行時會對齊第一行的文字，不會回到記號的下面。巢狀的清單往右縮排一層。有編號的清單從第一個項目寫的數字開始，之後每個項目加一。

## 第 10 節　輸出與檢查

轉換的結果是一個 PDF 檔，文字可以選取與搜尋，連結可以點。The text layer of the PDF holds the same characters as the source: no Markdown syntax, and no substitute characters for the ideographs.

### 10.1 檢查項目

標題有六個層級，層級越高字越大。標題不會單獨留在一頁的最後一行：如果標題後面的內容放不進這一頁，標題會跟著移到下一頁。A heading that ends a page would leave the reader without the text it introduces, so the engine keeps the heading with the paragraph that follows it.

- 第 10 節的第一個重點：先確認這一節要說明的是哪一種元素
- 第二個重點：同一種元素在每一頁的樣子要一樣
  - 巢狀項目：縮排一層
  - 巢狀項目：再舉一個例子
- 第三個重點：放不下的內容移到下一頁，不能消失

### 10.2 已知限制

表格的第一列是表頭，底色比較深，字也比較粗。每一欄可以靠左、置中或靠右，由分隔列的冒號決定。一列放不進這一頁剩下的空間時，整列會移到下一頁，不會從中間切開。

```swift
let converter = MarkdownPDFConverter()
let output = try converter.convert(input: url)   // 第 10 節的例子
for warning in output.warnings {
    print(warning)
}
try output.data.write(to: destination)
```

分頁由排版引擎決定，Markdown 本身沒有換頁的語法。引擎一頁一頁地排，排到放不下為止，再換下一頁。Every page is laid out in its own container, which is why the position of a character can be answered with a page number and a rectangle on that page.

程式碼區塊用等寬字型，並且保留原本的換行與每一行開頭的空白。區塊有淺灰色的底色，寬度跟內文一樣。Code blocks are never reflowed: a long line is wrapped at the edge of the block, and the indentation of every line is kept exactly as it was written.

---

文件結束。
