# macdoc

> 平台聲明
> - Token 計數／離線 GPT-4o 層：macOS 27.0（arm64）、Apple Swift 6.3.3；狀態為 `verified`，compiled executable 已在禁用網路並隔離 HOME／cache 的環境通過 `hello world` exact-byte acceptance；package suite 另以五組官方 Python `tiktoken` vectors 驗證 bundled `o200k_base`。
> - Anthropic token-count transport 層：macOS 27.0（arm64）、Apple Swift 6.3.3；狀態為 `implemented-not-live-verified`，固定 endpoint、錯誤映射與資料遮蔽只以注入 transport 驗證，沒有呼叫 live Anthropic。
> - Windows／Linux token 計數：macdoc CLI 與 `TokenCounter` package；狀態為 `not-supported`，目前 manifests 僅宣告 macOS 14+，不得由離線演算法外推 runtime 支援。
> - `docflow` plugin（`doc-synth` skill）：只有提示詞、沒有 binary，不綁平台；`.docx` 的段落抽取要用 `che-word-mcp`（macOS），`.tex` 輸出的驗證要用 `xelatex`；狀態為 `prompt-only`，沒有自動化測試。
> - `che-latex-mcp` plugin：macOS 的 binary MCP server，wrapper 從 [PsychQuant/che-latex-mcp](https://github.com/PsychQuant/che-latex-mcp) 的 GitHub Release 下載 binary；plugin 於 2026-12 由 psychquant-claude-plugins 移入（#258）；2026-12-25 在 macOS 27（arm64）以空的家目錄執行 wrapper，下載、驗證並啟動 v0.5.0，`tools/list` 回 20 個工具。同一天用獨立的設定資料夾執行 `claude plugin install che-latex-mcp@macdoc`，裝到 0.7.2，再以空的家目錄啟動，結果相同。
> - 證據：`swift test --filter TokenCountCommandTests`、`swift test`（`packages/token-counter-swift`），以及 `Tests/MacDocCLITests/TokenCountCommandTests.swift`。

原生 macOS 文件處理工具集，使用 Swift 開發，專注於**直接、格式感知（format-aware）的文件轉換**、PDF 工作流與文件自動化，並充分利用 Apple 平台原生能力（PDFKit、Vision.framework）。通用 OCR CLI 已移交 [`PsychQuant/bestOCR`](https://github.com/PsychQuant/bestOCR)；macdoc 仍在特定 PDF 管線內使用 Vision OCR 作為流程元件。

## Why macdoc?

macdoc 並不是要取代 [Pandoc](https://pandoc.org/)。兩者解決的問題層級不同，也採取不同的轉換取捨。

Pandoc 的核心架構是 **reader → Pandoc AST → writer**：各種輸入格式先被解析為共同的中介表示，再由 writer 輸出成目標格式。這讓 Pandoc 能以少量 readers / writers 支援廣泛的 M × N 格式轉換。macdoc 則依照本專案的 [conversion rules](CONVERSIONS.md) 優先採用 **direct source → target converter**；例如 Word → HTML 與 Word → Markdown 可以直接理解 OOXML 的來源語意，而不要求所有格式先正規化成同一個通用 AST。

這不是單純的優劣差異，而是不同 trade-off：Pandoc 強在**格式廣度、跨平台與統一轉換生態**；macdoc 則把範圍集中在**格式感知的直接轉換、macOS 原生文件能力、PDF 工作流與 agent/MCP 文件操作**。

| 面向 | macdoc | Pandoc |
|------|--------|--------|
| 主要目標 | Native macOS document-processing stack | Universal document converter |
| 轉換架構 | 優先 direct source → target | reader → Pandoc AST → writer |
| 格式策略 | 選擇性支援需要深入處理的路徑 | 以共享 AST 支援廣泛 M × N 轉換 |
| PDF / OCR | PDFKit、Vision OCR、PDF → LaTeX 重建工作流 | 不是以 OCR / PDF 文件重建為核心定位 |
| 平台整合 | Swift + Apple frameworks | 跨平台 CLI / library |
| Agent 整合 | Word / PDF / PowerPoint MCP、AI pipeline | CLI、library、Lua / JSON filters 生態 |

兩者也可以組合使用，例如：

```text
PDF ──macdoc──> Markdown ──Pandoc──> EPUB / JATS / Typst / ...
```

Pandoc 架構可參考官方的 [Using the pandoc API](https://pandoc.org/using-the-pandoc-api.html)。

## Claude Code Plugin Marketplace

本 repo 同時是 Claude Code plugin marketplace，提供 macdoc 生態系的 6 個 plugins：

| Plugin | 內容 |
|--------|------|
| `che-word-mcp` | Word (.docx) MCP server（OOXML 讀寫，248 工具） |
| `che-pdf-mcp` | PDF MCP server（PDFKit 解析、Vision OCR） |
| `che-pptx-mcp` | PowerPoint (.pptx) MCP server（PresentationML 解析與生成） |
| `docflow` | 文件多版本的語意整合（`doc-synth` skill：.tex / .md / .ipynb / .docx 依段落維度取捨，並記錄每段來源） |
| `che-latex-mcp` | LaTeX 專案 MCP server（編譯、git ref 視覺 diff、版面重疊偵測、字型缺字與半形標點檢查）與 6 個 skills |
| `macdoc` | macdoc CLI 使用指南 skill |

```bash
claude plugin marketplace add PsychQuant/macdoc
claude plugin install che-word-mcp@macdoc   # 或 che-pdf-mcp / che-pptx-mcp / macdoc / docflow / che-latex-mcp
```

`che-word-mcp`、`che-pdf-mcp`、`che-pptx-mcp` 的 wrapper 會自動從各 repo 的 GitHub Releases 下載 universal binary，並在安裝前**強制驗證** sha256 與 Developer ID 簽章鏈（Team `6W377FS7BS`）；驗證不過即拒裝。`che-latex-mcp` 的 wrapper 做同樣的驗證，差別是 binary 裝在 `~/bin`。

> 遷移註記：`che-word-mcp` 與 `macdoc` 兩個 plugins 原先發布於 `psychquant-claude-plugins` marketplace，自 2026-07 起以本 marketplace 為準。
>
> `che-latex-mcp` 於 2026-12 由 `psychquant-claude-plugins` 移入（#258）。已從那邊安裝的人改用這裡的版本：`claude plugin uninstall che-latex-mcp@psychquant-claude-plugins`，再 `claude plugin install che-latex-mcp@macdoc`；已下載到 `~/bin` 的 binary 可以沿用。

## Prerequisites

- **macOS 14+**（Sonoma 或更新）
- **Swift 6.2+**（`swift-tiktoken` 的 package tools requirement）
- **Xcode Command Line Tools**

```bash
xcode-select --install
```

## Build

```bash
git clone https://github.com/PsychQuant/macdoc.git
cd macdoc

# Release build（推薦，效能差 10-50x）
swift build -c release

# Debug build（快速迭代用）
swift build
```

## Install

```bash
# 確保 ~/bin 存在且在 PATH 中
mkdir -p ~/bin

# 複製 binary
cp .build/release/macdoc ~/bin/macdoc

# 驗證
macdoc --version
```

如果 `~/bin` 不在 PATH，在 `~/.zshrc` 加入：

```bash
export PATH="$HOME/bin:$PATH"
```

## Update

```bash
cd /path/to/macdoc
git pull
swift build -c release
cp .build/release/macdoc ~/bin/macdoc
```

## Quick Usage

### 格式轉換（`convert`）

統一入口，textutil-compatible 語法：

```bash
# Word ↔ Markdown
macdoc convert --to md file.docx
macdoc convert --to docx file.md

# Markdown → Word：選擇性將行內 $...$ 與獨立段落 $$...$$ 轉為原生 OMath
macdoc convert --to docx file.md --math omath

# Word ↔ HTML
macdoc convert --to html file.docx
macdoc convert --to docx file.html

# Markdown → PDF（內建分頁排版，A4；不需要外部工具）
macdoc convert --to pdf file.md

# HTML ↔ Markdown
macdoc convert --to md file.html
macdoc convert --to html file.md

# PDF → Markdown / Word
macdoc convert --to md file.pdf
macdoc convert --to docx file.pdf

# SRT → HTML（字幕轉網頁，支援 speaker 偵測）
macdoc convert --to html file.srt --css dark --full

# BibLaTeX → APA 7（HTML / Markdown / JSON）
macdoc convert --to html refs.bib --full
macdoc convert --to md refs.bib
macdoc convert --to json refs.bib

# Note → HTML / PDF（Notability 筆記；僅限舊版容器）
macdoc convert --to html notes.note --full --css dark
macdoc convert --to pdf notes.note --output notes.pdf
```

Notability 轉換目前支援舊版 plist-based `.note`（`Session.plist`）。現代 `.ntb`（FlatBuffers `noteBundle`）會被辨識，但尚不支援轉換；尚未實作 FlatBuffers 的手寫／時間軸重播，也不會抽取錄音、縮圖或其他資產作為替代輸出。

### Token 計數（UTF-8 measurement route）

GPT-4o 使用隨 binary bundled 的 `o200k_base.tiktoken`，先驗證 SHA-256
`446a9538cb6c348e3516120d7c08b09f57c36495e2acfffe59a5bf8b0cfb1a2d`，再於本機計數；
不會下載 vocabulary、連線、寫 tokenizer cache 或寫入 HOME。假設 `sample.txt` 的內容是
`hello world`：

```bash
macdoc convert --to tokens --model gpt-4o sample.txt
```

stdout 的精確 bytes 是一個十進位整數與換行：

```text
2
```

也可寫入檔案；成功時 stdout 保持空白，`tokens.txt` 的內容仍是精確的 `2\n`：

```bash
macdoc convert --to tokens --model gpt-4o --output tokens.txt sample.txt
```

Claude 計數會把**完整、已驗證的輸入文字**送到 Anthropic。每次執行都必須同時提供非空的
`ANTHROPIC_API_KEY` 與明示的 `--allow-network`；API key 只放在 `x-api-key` header：

```bash
export ANTHROPIC_API_KEY='your-key'
macdoc convert --to tokens --model claude-sonnet-4-6 --allow-network sample.txt
```

省略 `--model` 會依固定順序要求 GPT-4o、Claude Sonnet 4.6，因此也需要同一個網路同意與
credential。兩個 provider 都成功後才會一次輸出下列 tab-separated 形狀（數字依檔案與
provider 回應而異）：

```text
Model	Tokens
gpt-4o	1234
claude-sonnet-4-6	1198
```

限制與語意：

- `--model` 僅接受 `gpt-4o`、`claude-sonnet-4-6`，大小寫必須相符。
- 輸入必須是一般檔案、嚴格 UTF-8、最多 1,000,000 bytes；空檔合法，副檔名不參與判斷。
- Anthropic 數值是該 provider 回報的 input-token estimate，可能隨 provider 行為改變；不是本機可重現的離線精確值。
- 任一 provider 失敗時，stdout 不會出現部分表格，既有 `--output` 檔案也不會被改寫。

Markdown → Word 的數學模式預設為 `literal`，因此未指定 `--math omath` 時，
`$...$` 與 `$$...$$` 會保留為一般 Markdown 文字。原生 OMath 轉換採選擇性啟用，
且只適用於 Markdown → DOCX 路由。

`omath` 模式採用 [`latex-math-swift`](https://github.com/PsychQuant/latex-math-swift)
定義的支援子集：分數與根號、上下標、重音符號、成對分隔符號、求和／積分／乘積、
函數與極限、`\text{}`、希臘字母及常用運算子。這項功能不等同完整 TeX 引擎，
也不追求與 Pandoc texmath 相同的語法涵蓋範圍；子集以連結套件的版本化文件為準。

常用選項：

| 選項 | 說明 |
|------|------|
| `--output <path>` | 指定輸出路徑 |
| `--stdout` | 輸出到 stdout |
| `--frontmatter` | 含 YAML frontmatter（Word → MD） |
| `--html-extensions` | 保留 `<u>/<sup>/<sub>/<mark>`（→ MD） |
| `--article` | HTML → MD 只輸出文章正文，公式轉成 `$…$`／`$$…$$`；轉不了的公式保留原始內容並列在 stderr；用單一 `$` 當界線的公式不轉也不列出 |
| `--math literal\|omath` | Markdown → DOCX 數學模式（預設 `literal`；`omath` 為原生 Word 數學） |
| `--images-within-folder` | Markdown → PDF 只嵌入 Markdown 檔所在資料夾（含子資料夾）裡的圖檔；資料夾以外的改顯示替代文字並警告。直接寫在 `data:` 裡的圖不是檔案，照樣嵌入 |
| `--image-ppi <n>` | Markdown → PDF：每英寸像素數超過 n 的圖縮到 n，沒有透明部分的存成 JPEG（預設保留全部像素） |
| `--full` | 輸出完整 HTML 文件 |
| `--css dark\|light` | SRT 主題 |
| `--css minimal\|web` | Bib 樣式 |
| `--model gpt-4o\|claude-sonnet-4-6` | token 計數模型（只適用 `--to tokens`） |
| `--allow-network` | 每次允許把完整輸入送到 Anthropic（只適用含 Claude 的 token 計數） |

### BibLaTeX 工具（`bib`）

```bash
# 列出所有 entries
macdoc bib list refs.bib --show-type

# 產生 APA 7 HTML（可篩選 key）
macdoc bib to-html refs.bib -o refs.html --full
macdoc bib to-html refs.bib --key cheng2025 --key yang2024

# 產生 APA 7 Markdown
macdoc bib to-md refs.bib -o refs.md
```

### PDF → LaTeX Pipeline（`pdf`）

將 PDF 教科書轉為可編譯的 LaTeX 原始碼。分兩階段：

#### Phase 1：提取與轉寫

```bash
# 1. 初始化專案
macdoc pdf init --pdf textbook.pdf --output textbook-latex

# 2. 掃描頁面資訊
macdoc pdf segment --project textbook-latex

# 3. 渲染每頁為 PNG
macdoc pdf render --project textbook-latex

# 4. Vision OCR 偵測文字區塊
macdoc pdf blocks --project textbook-latex

# 5. AI 轉寫為 LaTeX（最耗時）
macdoc pdf transcribe-pages --project textbook-latex

# 可選參數：
#   --backend codex|claude|gemini    AI 後端
#   --model <model-name>             指定模型
#   --first-page 50 --last-page 100  只轉部分頁面
#   --pages-per-request 2            每次送幾頁

# 6. 偵測章節切分
macdoc pdf chapters --project textbook-latex

# 7. 組裝成 .tex 檔案
macdoc pdf assemble --project textbook-latex
```

#### Phase 2：修復與編譯

```bash
# 8. 機械式清理（document class、符號、去重）
macdoc pdf normalize --project textbook-latex

# 9. 修復 \begin/\end 配對問題
macdoc pdf fix-envs --project textbook-latex --fix

# 10. 編譯檢查
macdoc pdf compile-check --project textbook-latex

# 11. 自動修復剩餘錯誤（機械清理 + AI agent 迭代）
macdoc pdf consolidate --project textbook-latex
```

#### 其他 PDF 工具

```bash
# 查看專案狀態
macdoc pdf status --project textbook-latex

# 偵測 PDF 來源格式（LaTeX / Word / 掃描件）
macdoc pdf detect-source textbook.pdf

# 比較原始 PDF 與重製 PDF：文字層、字型，以及頁面幾何（各頁尺寸、是否為精確 A4、尺寸不同的頁）
macdoc pdf compare --original textbook.pdf --reproduced textbook-latex/main.pdf
```

### 表單疊印與逐像素比對（`pdf form-skeleton` / `form-fill` / `visual-diff`）

在空白 PDF 表單上疊印文字，原表不經過 TeX，填完後逐像素證明原表沒被動到。

```bash
# 從空白表單產生 .tex 疊印骨架（bp、原點左上；每個印刷標籤一個欄位巨集與一行註解）
macdoc pdf form-skeleton --pdf blank.pdf --output filled.tex
# 不給 --output 時寫到 stdout（\BlankForm 用絕對路徑）；用 > 轉向會覆寫既有檔案，要防覆寫請用 --output
macdoc pdf form-skeleton --pdf blank.pdf | less

# 編疊印層 → 1:1 蓋到原表副本 → 五項逐像素檢查（預設輸出 filled.pdf，精確 A4）
macdoc pdf form-fill filled.tex --diff-dir diff/

# 指定成品檔名（--output 必須是檔案，不能是資料夾）
macdoc pdf form-fill filled.tex --output filled-final.pdf

# 不接近 A4 的表單：骨架已用原表尺寸，保留原表尺寸填
macdoc pdf form-fill large.tex --page original

# 任意兩份 PDF 的逐像素比對（有號 RGB 差值，不設門檻）
# overlay.pdf 是只含打字內容的疊印層，在 filled.tex 所在資料夾把
# xelatex -jobname=overlay filled.tex 執行兩次編出（tikz 定位要第二次才正確；
# 不加 -jobname 會寫成 filled.pdf，蓋掉 form-fill 的成品）
macdoc pdf visual-diff --original blank.pdf --reproduced filled.pdf --overlay overlay.pdf
```

五項檢查（疊印以外的差異、原表變亮、疊印壓到原表、裁掉的邊條有墨、打的字沒進成品）全部為 0 才以 0 結束；
`--diff-dir` 寫出 `diff_signed.png`、`diff_abs.png`、`diff.bin`、`report.json`。多行欄位用
`\atbox{x}{y}{寬}{字級}{文字}`，在寬度內自動換行。成品不能是原表或 .tex 本身；旋轉或帶註解（連結、表單欄位）
的原表會被拒絕；疊印層的繪圖超出頁緣時也拒絕（離頁緣一頁內逐像素檢查，更遠的從內容串流找），因為被裁掉的部分任何算繪都看不到，帶註解的疊印層同樣拒絕。疊印層有寫在節點外的文字時拒絕（那些字不會印出來；多打的 `;` 也算），疊印層的字型缺字時也拒絕（xelatex 會把那些字略過，要改用有那些字的字型）。寫出的檔案在 stderr 報「已寫入」，
錯誤訊息為繁體中文。.tex 視為可信任的輸入：TeX 能讀使用者能讀的任何檔案，只填自己寫或看過的疊印層。

### Word 檔的 schema 檢查（`docx validate`）

```bash
macdoc docx validate out.docx --original in.docx --schemas ~/ecma376/xsd
```

依 WordprocessingML 的 schema 檢查元素順序、必要屬性與屬性值，回報 part、位置與原因；有問題時以非 0 結束。給 `--original` 時只檢查和原檔不同的 part，原檔本來就有的問題不報，只列出數量。比對看元素與問題種類，不看位置，因為加字會讓位置移動；代價是原檔的錯修好、別處又出現同類的錯時，也會算成原檔本來就有的，不會報出來。主文件無法檢查（例如 Strict 格式），或原檔可以檢查的 part 變成無法檢查時，也以非 0 結束。Word 自己的延伸內容（`w14` 等）與 `mc:Ignorable` 標示的內容不檢查。符合 schema 不代表 Word 一定打得開。

schema 檔不隨 macdoc 提供：從 [ECMA-376 頁面](https://ecma-international.org/publications-and-standards/standards/ecma-376/)下載**第 5 版的 Part 4**，解開裡面的 `OfficeOpenXML-XMLSchema-Transitional.zip`。沒給 `--schemas` 時讀 `~/.config/macdoc/schemas/docx`。第 1 版的 schema 會把新版 Word 正常寫出的內容判成錯誤，所以拒絕使用。

### AI 設定（`config`）

```bash
# 偵測可用的 AI CLI 工具
macdoc config ai detect

# 查看當前設定
macdoc config ai list

# 設定 agent 後端
macdoc config ai set agent claude
macdoc config ai set transcription codex
```

設定檔位置：`~/.config/macdoc/config.json`

### 文件格式設定（CLI 0.9.0+）

[#185](https://github.com/PsychQuant/macdoc/issues/185) 新增的文件格式 profile，建立在 ooxml-swift 3.9.0 的 profile／store 與 pdf-to-latex-swift 0.1.1 的設定保留修正之上。CLI 0.8.0 以前沒有以下命令與參數。

```bash
macdoc config document show
macdoc config document import-official --template /path/to/Normal.dotm
macdoc config document set-default official
macdoc convert --to docx notes.md --profile inherit --output notes.docx
macdoc word render notes.mdocx.swift --to-docx notes.docx --profile official --force
```

CLI 與新版 Word MCP 共用 `~/.config/macdoc/config.json` 的 `document` 區段。新文件採明示 `profile` → `document.defaultProfile` → `inherit`；既有文件與腳本 replay 只有明示 profile 才套用。`inherit` 保留既有文件格式；對尚未序列化的新文件，只移除可由記憶體 provenance 證明為 factory 產生的預設字型，保留呼叫者明示字型，例如程式碼 Menlo。CLI／MCP 的 creation adapter 會在首次序列化前套用；provenance 不寫入 OOXML，所以檔案讀回後的字型視為來源文件所有，不以 style ID 或相同字型值猜測並刪除。

匯入只保存允許的格式快照，不複製範本正文、不修改 Normal、不自動切換預設值。官方繁中字型使用標楷體，OOXML family identifier 為 `DFKai-SB`；core `992a3d67` 產生的 DOCX 已由 Mac Word 16.112.3 與 Windows Word 16.0.20326 實際匯出驗證，兩邊皆為 1 頁 A4、12 pt、左右 90 pt／上下 72 pt、段後 8 pt，PDF 實際嵌入 DFKaiShu-SB-Estd-BF 與 Aptos，PNG 無缺字、裁切或重疊。最終 reader 修補 core `3aa221aa` 以原合成測試的固定 IDs／時間重新產檔，全部 10 個 package parts 與已驗輸入逐位元組相同，沿用該平台證據，本輪未重新執行 Word。其餘支援的格式值來自範本，不代表一套法定公文格式；詳見[最終驗收證據](docs/superpowers/reports/2026-09-09-document-profile-final-evidence.md)。省略 `--template` 時，僅該匯入命令讀取目前帳號 Office 範本目錄的 Normal.dotm；後續產檔使用保存的快照。缺失、損毀或不支援的快照會明確報錯。

文件設定命令接受 `--config /path/to/config.json`；convert/render 接受 `--document-config /path/to/config.json`。`show` 只列文件設定，不列 AI/OCR 機密；設定寫入保留其他區段及未知欄位。convert 保留既有一般檔覆寫語義，拒絕 Word 開檔鎖與目錄；render 覆寫既有檔仍需 `--force`。兩者都先套用格式再檢查及發布，render 驗證失敗不覆寫舊檔。

## Supported Conversions

| Source → Target | 指令 |
|-----------------|------|
| Word → Markdown | `convert --to md` |
| Word → HTML | `convert --to html` |
| HTML → Markdown | `convert --to md` |
| HTML → Word | `convert --to docx` |
| Markdown → HTML | `convert --to html` |
| Markdown → Word | `convert --to docx` |
| PDF → Markdown | `convert --to md` |
| PDF → Word | `convert --to docx` |
| PDF → LaTeX | `pdf init` → pipeline |
| TeX → Word | `convert --to docx` |
| SRT → HTML | `convert --to html` |
| BibLaTeX → HTML | `convert --to html` |
| BibLaTeX → Markdown | `convert --to md` |
| BibLaTeX → JSON | `convert --to json` |
| 舊版 Note → HTML | `convert --to html` |
| 舊版 Note → PDF | `convert --to pdf` |
| UTF-8 text → Token count | `convert --to tokens` |

## MCP Servers

macdoc marketplace 提供四個 MCP server，讓 AI 助手直接操作不同文件格式。各 server 的 binary 由 plugin wrapper 從對應 GitHub Releases 下載，不需要在 macdoc repo 內另外編譯：

| Server | 上游 repo | 用途 |
|--------|-----------|------|
| `che-word-mcp` | [`PsychQuant/che-word-mcp`](https://github.com/PsychQuant/che-word-mcp) | Word / OOXML 文件讀寫 |
| `che-pdf-mcp` | [`PsychQuant/che-pdf-mcp`](https://github.com/PsychQuant/che-pdf-mcp) | PDF 解析與 OCR |
| `che-pptx-mcp` | [`PsychQuant/che-pptx-mcp`](https://github.com/PsychQuant/che-pptx-mcp) | PowerPoint / PresentationML 解析與生成 |
| `che-latex-mcp` | [`PsychQuant/che-latex-mcp`](https://github.com/PsychQuant/che-latex-mcp) | LaTeX 專案的編譯、視覺 diff 與版面檢查 |

安裝範例：

```bash
claude plugin install che-word-mcp@macdoc
claude plugin install che-pdf-mcp@macdoc
claude plugin install che-pptx-mcp@macdoc
claude plugin install che-latex-mcp@macdoc
```

## License

目前此 repository 未附 `LICENSE` 檔案。GitHub 上的 public visibility 本身不等同於授權重製、修改或散布。
