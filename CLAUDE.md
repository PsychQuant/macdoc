<!-- SPECTRA:START v1.0.2 -->

# Spectra Instructions

This project uses Spectra for Spec-Driven Development(SDD). Specs live in `openspec/specs/`, change proposals in `openspec/changes/`.

## Use `/spectra-*` skills when:

- A discussion needs structure before coding → `/spectra-discuss`
- User wants to plan, propose, or design a change → `/spectra-propose`
- Tasks are ready to implement → `/spectra-apply`
- There's an in-progress change to continue → `/spectra-ingest`
- User asks about specs or how something works → `/spectra-ask`
- Implementation is done → `/spectra-archive`
- Commit only files related to a specific change → `/spectra-commit`

## Workflow

discuss? → propose → apply ⇄ ingest → archive

- `discuss` is optional — skip if requirements are clear
- Requirements change mid-work? Plan mode → `ingest` → resume `apply`

## Parked Changes

Changes can be parked（暫存）— temporarily moved out of `openspec/changes/`. Parked changes won't appear in `spectra list` but can be found with `spectra list --parked`. To restore: `spectra unpark <name>`. The `/spectra-apply` and `/spectra-ingest` skills handle parked changes automatically.

<!-- SPECTRA:END -->

# CLAUDE.md

This file provides guidance to Claude Code when working with code in this repository.

## Repository Overview

**macdoc** 是一個原生 macOS 文件處理工具集，專注於文件格式解析、轉換和 OCR 功能。整個專案使用 Swift 開發，充分利用 Apple 平台的原生能力。

本 repo 同時是 **Claude Code plugin marketplace**（`.claude-plugin/marketplace.json` + `plugins/`，2026-07 起，#112）：發布 `che-word-mcp`、`che-pdf-mcp`、`che-pptx-mcp`、`macdoc`、`docflow`、`che-latex-mcp` 六個 plugins（`docflow` 2026-11、`che-latex-mcp` 2026-12 由 psychquant-claude-plugins 移入，#256、#258），使用者以 `claude plugin marketplace add PsychQuant/macdoc` 安裝。注意 `plugins/`（plugin shells，正常入版控）與 `packages/`（部分套件在本 repo 追蹤、其餘是 gitignored 的本地 clone，見 Package Update Workflow）的差異；MCP shells 的 wrapper 從各 binary repo 的 GitHub Releases 自動下載 binary，安裝前強制驗證 sha256 + Developer ID 簽章鏈（requirement-based codesign，Team `6W377FS7BS`）。**binary-backed plugin 的 binary pin 只在 binary repo 發新 release 後才改，一律用 `scripts/marketplace-pins.sh update <plugin>`**（`make pins-update PLUGIN=…`，#279）：它同時改 `plugin.json`、marketplace 條目、MCP 的 submodule gitlink、plugin 的 CHANGELOG 與 [`docs/marketplace-pin-history.md`](docs/marketplace-pin-history.md)，改完做全表比對，只 commit 不推送。它不改文件裡寫的工具數：更新 che-word-mcp 的 pin 之後，跑 `CHE_WORD_MCP_BIN=<新的 CheWordMCP> scripts/tests/che-word-mcp-tool-count.sh`，它拿新 binary 的 `tools/list` 比對各處寫的數字，不同時列出檔案與行號（#301）。數字旁寫的 binary 版本也要改成新的：它和 `binary_version` 不同時，這個檢查不設變數也會失敗，所以 ci-gate 會擋到重新量過為止。`status`（`make pins-status`）對照 pin、上游最新 release 與本機已安裝版本，不改工作目錄、index 與本機分支，但會 `git fetch`（更新 remote-tracking refs）。`sync-local`（`make pins-sync`）在本機單純落後時快轉、已同步時略過這一步，接著更新本機已安裝的 plugin；本機領先、分岔、有 `index.lock`、有進行中的 git 操作、沒有 upstream、upstream 分支已不在遠端，或狀態無法判定時一律拒絕。有 `binary_version` 的外掛一律用這支腳本更新版號，`harness-devtools:plugin-update` 只用來更新本機安裝。沒有 `binary_version` 的 `docflow` 與 `che-latex-mcp` 不走這支腳本：改了內容就 bump `version`，`plugin.json` 與 marketplace 條目兩處一起改，這兩個可以用 `plugin-update`；che-latex-mcp 帶有 binary，下一次發版同樣照下一段的同號規則。

**plugin 與它帶的 binary 一律同號**（MCP server 與 CLI 都算；規定在 harness-devtools 的 `rules/mcp-binary-distribution.md`〈一律同號〉）：先以新號碼發布 binary，再用 `marketplace-pins.sh update` 把 plugin 改成同一個號碼。新號碼要大過 binary 與 plugin 目前的版本；只改了 skill 也一樣，binary 以新號碼重新發布一次。macdoc CLI 因此由 0.18.0 直接到 1.15.0（plugin 當時已經是 1.14.0）。還有兩個 plugin 與 binary 不同號，等下一版 binary 發布時再同步（#382）：che-pdf-mcp，以及 che-latex-mcp（binary 的號碼是 wrapper 的 `DESIRED_VERSION`）。

`che-latex-mcp`（#258）的 binary 來自 `PsychQuant/che-latex-mcp` 的 GitHub Releases，但 shell 與上面三個 MCP shells 不同：`plugin.json` 沒有 `binary_version`（要下載的版本寫在 wrapper 的 `DESIRED_VERSION`），所以不由 `scripts/marketplace-pins.sh` 管理；wrapper 把 binary 裝在 `~/bin`。下載後同樣強制驗證 sha256 與 Developer ID 簽章，啟動前再驗一次簽章，驗不過就拒絕；測試在 `scripts/tests/che-latex-mcp-wrapper.sh`。

## Project Structure

```
macdoc/                        # Monorepo 根目錄（同時也是 CLI 專案）
├── Package.swift              # CLI 的 Swift Package 定義
├── Sources/
│   ├── MacDocCLI/             # CLI 入口點
│       ├── MacDoc.swift       # 主命令（Convert + PDF + Bib + Config + OCR + Docx + Word 子命令群）
│       ├── MacDoc+Convert.swift # Convert 統一轉換入口（18 種轉換，textutil-compatible）
│       ├── MacDoc+PDF.swift   # PDF 子命令群（Phase 1 pipeline）
│       ├── MacDoc+PDFForm.swift / MacDoc+PDFFormSupport.swift  # pdf form-skeleton / form-fill / visual-diff（#240）
│       ├── MacDoc+PDF+Phase2.swift # PDF Phase 2 consolidation 子命令
│       ├── MacDoc+Bib.swift   # Bib 子命令群（.bib → APA 7 HTML/Markdown/JSON）
│       ├── MacDoc+Config.swift# Config 子命令群（AI 設定管理）
│       └── CLIHelpers.swift   # 共用 helpers（validatedInputURL, writeStringOutput 等）
├── Tests/
├── docs/                      # 開發文檔和對話記錄
│   └── plans/                 # 實作計畫
├── packages/                  # 本地套件：18 個在本 repo 追蹤（path: 依賴），其餘是獨立 repo 的本地 clone（.gitignore 忽略）；見 Package Update Workflow
│   ├── common-converter-swift/   # Layer 2: 轉換器協議（DocumentConverter, StreamingOutput）
│   ├── word-to-md-swift/      # Layer 3: Word → Markdown
│   ├── html-to-md-swift/      # Layer 3: HTML → Markdown
│   ├── md-to-html-swift/      # Layer 3: Markdown → HTML
│   ├── md-to-pdf-swift/       # Layer 3: Markdown → PDF（PagedLayout 分頁排版引擎 + MDToPDF）
│   ├── word-to-html-swift/    # Layer 3: Word → HTML
│   ├── html-to-word-swift/    # Layer 3: HTML → Word
│   ├── md-to-word-swift/      # Layer 3: Markdown → Word
│   ├── pdf-to-md-swift/       # Layer 3: PDF → Markdown
│   ├── pdf-to-docx-swift/     # Layer 3: PDF → DOCX
│   ├── srt-to-html-swift/     # Layer 3: SRT → HTML
│   ├── marker-word-converter-swift/ # Layer 3: Word → Marker 模式
│   ├── bib-apa-to-html-swift/ # Layer 3: BibLaTeX → APA 7 HTML
│   ├── bib-apa-to-md-swift/   # Layer 3: BibLaTeX → APA 7 Markdown
│   ├── bib-apa-to-json-swift/ # Layer 3: BibLaTeX → APA 7 JSON
│   ├── bib-apa-swift/         # APA 7 styling engine
│   ├── ooxml-swift/           # Layer 1: OOXML (Word/Excel) 解析
│   ├── markdown-swift/        # Layer 1: Markdown 生成
│   ├── marker-swift/          # Layer 1: 圖片分類 + Marker 輸出
│   ├── surya-swift/           # Layer 1: OCR 文字辨識
│   └── pdf-to-latex-swift/    # PDF → LaTeX pipeline（簡化: GLM-OCR + Phase 2）
├── mcp/                       # MCP 工具（各自獨立 git repo，.gitignore 忽略）
│   ├── che-word-mcp/          # Layer 4: Word 文件處理 MCP（248 工具，binary 5.0.0 實測）
│   └── che-pdf-mcp/           # Layer 4: PDF 文件處理 MCP（25 工具）
├── cli/                       # CLI 實驗專案（預設 .gitignore；FastOCR 為 submodule）
│   └── FastOCR/               # GLM-OCR PDF→Markdown CLI + 實驗 harness（submodule）
└── reference/                 # 參考專案（.gitignore 忽略）
```

## Package Dependencies

```
Layer 4 (Consumers)         Layer 3 (Converters)       Layer 2 (Protocols)     Layer 1 (Formats)

macdoc CLI ──────────┐
                     ├──→ word-to-md-swift ──┬──→ common-converter-swift    ooxml-swift
che-word-mcp ────────┘                       ├──→ ooxml-swift            markdown-swift
  └──→ ooxml-swift (直接讀寫)                 └──→ markdown-swift         marker-swift
                                                                        surya-swift
macdoc CLI ──→ pdf-to-latex-swift (PDFToLaTeXCore)                      pdf-to-latex-swift
macdoc CLI ──→ pdf-form-fill-swift ──→ pdf-visual-diff-swift (form overlay + pixel verification, #240)
pdf-to-latex-swift ──→ pdf-visual-diff-swift (page geometry in compare)
macdoc CLI ──→ md-to-pdf-swift (MDToPDF ──→ PagedLayout; swift-markdown + swift-cmark + TextKit 1 + CoreText + CoreGraphics, #305)
macdoc CLI ──→ bib-apa-to-html-swift ──→ bib-apa-swift ──→ biblatex-apa-swift
macdoc CLI ──→ bib-apa-to-md-swift  ──→ bib-apa-swift ──→ biblatex-apa-swift
macdoc CLI ──→ word-builder-swift ──→ ooxml-swift (lens-model authoring API for .docx: `LensDocument` + edits, wraps OOXMLSwift.WordDocument; no longer a docx.js mirror since 1.0.0)
macdoc CLI ──→ ooxml-swift's DocxForm product (string-level form normalization for `word form`, ZIPFoundation only — does not use OOXMLSwift; ooxml-swift 3.21.0+, moved out of this repo in #274)

che-pdf-mcp
└──→ Vision.framework / surya-swift
```

詳見 [`docs/modular-architecture.md`](docs/modular-architecture.md)。

## Development Commands

### Build, Install & Run

```bash
# 建構主專案（debug，快速迭代）
swift build

# 建構 release（推薦，效能差 10-50x）
swift build -c release

# 安裝到 PATH（~/bin 需在 $PATH 中）
cp .build/release/macdoc ~/bin/macdoc

# 驗證
macdoc --version
```

```bash
# 執行 CLI — 統一轉換入口（textutil-compatible，18 種轉換 + tokens 測量路由）
swift run macdoc convert --to md file.docx          # Word → Markdown
swift run macdoc convert --to md file.docx --frontmatter  # Word → Markdown（含 YAML frontmatter）
swift run macdoc convert --to html file.docx         # Word → HTML
swift run macdoc convert --to marker file.docx       # Word → Marker 目錄（.md + _meta.json + images/）
swift run macdoc convert --to html file.md [--full]  # Markdown → HTML
swift run macdoc convert --to docx file.md           # Markdown → Word
swift run macdoc convert --to pdf file.md            # Markdown → PDF（內建分頁排版，A4；不需要外部工具）
swift run macdoc convert --to md file.html           # HTML → Markdown
swift run macdoc convert --to md file.html --html-extensions  # HTML → Markdown（保留 <u>/<sup>/<sub>/<mark> 為 raw HTML）
swift run macdoc convert --to md file.html --article  # HTML 文章 → Markdown（只輸出正文，公式轉成 TeX，#346）
swift run macdoc convert --to docx file.html         # HTML → Word
swift run macdoc convert --to pdf file.html          # HTML → PDF（需要 playwright CLI）
swift run macdoc convert --to html file.srt [--full] [--css dark|light]  # SRT → HTML（支援 speaker 偵測；沒帶 --css 時預設 dark，#216）
swift run macdoc convert --to md file.pdf            # PDF → Markdown
swift run macdoc convert --to docx file.pdf          # PDF → Word
swift run macdoc convert --to docx file.tex          # TeX → Word
swift run macdoc convert --to html file.bib [--full] [--css minimal|web]  # Bib → HTML（沒帶 --css 時預設 web，#216）
swift run macdoc convert --to md file.bib            # Bib → Markdown
swift run macdoc convert --to json file.bib          # Bib → JSON

# 執行 CLI — PDF pipeline（OCR + Phase 2 consolidation）
swift run macdoc pdf ocr --project /path/to/project              # 整頁 GLM-OCR（未設定 set-backend 時預設 local MLX）
swift run macdoc pdf ocr --project /path/to/project --mode ollama # 透過 Ollama HTTP API
swift run macdoc pdf migrate-figures --project /path/to/project   # 0.4.0 前的舊專案：重新裁切成帶頁碼的圖檔名（不呼叫 AI，#222）
swift run macdoc pdf normalize --project /path/to/project
swift run macdoc pdf fix-envs --project /path/to/project [--fix]
swift run macdoc pdf compile-check --project /path/to/project
swift run macdoc pdf consolidate --project /path/to/project [--dry-run] [--agent codex|claude|gemini]
# （deprecated）舊的 block-level 轉寫命令，已被 pdf ocr 取代：
# swift run macdoc pdf transcribe --project /path/to/project --backend codex|claude|gemini
# swift run macdoc pdf transcribe-pages --project /path/to/project

# 執行 CLI — Bib（APA 7 格式轉換）
swift run macdoc bib list paper.bib [--show-type]
swift run macdoc bib validate paper.bib [--key cheng2025]   # APA 7 欄位檢查；有錯誤時結束碼 1（#379）
swift run macdoc bib fix paper.bib [--key …] [--apply]      # 預設只顯示，--apply 才寫回
swift run macdoc bib diff-zotero paper.bib [--database …]   # 比對本機 Zotero，只讀取
swift run macdoc bib to-html paper.bib -o refs.html [--full] [--css minimal|web]
swift run macdoc bib to-md paper.bib -o refs.md [--heading]
swift run macdoc bib to-html paper.bib --key cheng2025 --key yang2024

# AI 設定管理
swift run macdoc config ai detect
swift run macdoc config ai list
swift run macdoc config ai set agent claude

# OCR 設定管理（v1.1+：具名 host profile；pdf ocr 讀取，見下，#218）
swift run macdoc config ocr list
swift run macdoc config ocr add-host kyle localhost:11435  # 例：SSH tunnel 到遠端 Ollama
swift run macdoc config ocr set-default kyle
swift run macdoc config ocr set-backend ollama             # pdf ocr 沒給 --mode 時的預設（mlx 即 local）
# pdf ocr 的優先序一律是：明確給的 flag > 這裡的設定 > 內建預設。
# --mode 看 set-backend 設定的值（pdf-to-latex-swift#11），都沒設時用 local；只認經由
# set-backend 設定的值，設定檔裡舊的 ocrDefaultBackend 欄位（預設值 "ollama"）不算。
# --host／--model 只在 --mode ollama 時讀這裡的設定（#218）；明確給 --mode local 時完全不讀設定檔。
# 通用文字辨識入口 `macdoc ocr` 已移除（#145），改用 bestocr。

# 建構個別套件
cd packages/ooxml-swift && swift build
cd packages/markdown-swift && swift build
cd packages/marker-swift && swift build
cd packages/surya-swift && swift build

# 建構 MCP 工具（release 模式）
cd mcp/che-word-mcp && swift build -c release
cd mcp/che-pdf-mcp && swift build -c release
```

### CLI 規格（`cli-spec.yaml`，#72）

`cli-spec.yaml`（repo 根目錄）是 macdoc CLI 的機器可讀規格，**由程式碼產生、不可手改**（code-first）：命令路徑、positional／option／flag、必填、預設值、允許值與 help 文字取自 ArgumentParser 宣告（`macdoc --experimental-dump-help`）；輸入輸出格式、命令狀態（deprecated／removed）、重疊路徑與外部依賴取自 overlay `Sources/CLISpec/MacDocCLIMetadata.swift`。改了任何命令宣告、help 文字、版本號或 overlay 之後都要重新產生並提交；新增 `convert` 路由時 `MacDoc+Convert.swift`、overlay、`CONVERSIONS.md` 三處一起改。

```bash
make cli-spec                 # swift build + 以 record mode 重寫 cli-spec.yaml
swift test --filter CLISpec   # 漂移測試（committed ≠ 即時產生就失敗）＋契約、route probe、CONVERSIONS.md 一致性
```

### Testing

```bash
# 測試主專案（在 repo 根目錄）
swift test

# 測試個別套件
cd packages/ooxml-swift && swift test
cd packages/marker-swift && swift test
```

### Clean Build

```bash
# 清除快取（更新本地套件後建議執行）
swift package clean && swift build
```

## Package Details

### Layer 1: Format Packages

#### ooxml-swift
- **用途**：解析 Office Open XML 格式（.docx）
- **功能**：段落、表格、清單解析、圖片提取、語義標註、樣式解析
- **依賴**：ZIPFoundation

#### markdown-swift
- **用途**：生成 Markdown 文本
- **功能**：Streaming 輸出、行內格式、特殊字元跳脫
- **依賴**：無

#### marker-swift
- **用途**：圖片分類和 Marker 格式輸出
- **依賴**：markdown-swift

#### surya-swift
- **用途**：OCR 文字辨識（Detection、Recognition、Table、ReadingOrder、LaTeX）
- **依賴**：swift-async-algorithms
- **平台**：macOS 14+, iOS 17+

### Layer 2: Protocol Package

#### common-converter-swift
- **用途**：轉換器共用協議和模型
- **內容**：`DocumentConverter` protocol, `StreamingOutput` protocol, `ConversionOptions`, `ConversionError`
- **依賴**：無

### Layer 3: Converter Packages

#### word-to-md-swift
- **用途**：Word → Markdown 轉換
- **功能**：streaming 轉換、標題/清單/表格偵測、行內格式、YAML frontmatter
- **依賴**：common-converter-swift + ooxml-swift + markdown-swift
- **API**：`WordConverter.convert(input:)` / `WordConverter.convert(document:)` / `convertToString()`

### Layer 4: Consumers

#### pdf-to-latex-swift
- **用途**：PDF → LaTeX 轉換 pipeline
- **Phase 1**：PDF 掃描、頁面渲染、GLM-OCR 整頁轉錄、章節偵測、TeX 組裝（舊的 block-level AI 轉寫已 deprecated）
- **Phase 2（consolidation）**：
  - `AIConfig` — AI CLI 工具設定（codex/claude/gemini 自動偵測，`~/.config/macdoc/config.json`）
  - `LaTeXNormalizer` — document class 修正、符號正規化、跨頁去重
  - `LaTeXEnvChecker` — `\begin`/`\end` 配對檢查與修復
  - `TexCompileChecker` — pdflatex log 解析（支援 `!` 和 file-line-error 格式）
  - `Consolidator` — 機械步驟 + agent 迭代修復 orchestrator
  - `PageGeometryComparison` — compare 的頁面幾何層（各頁尺寸、A4 分類、尺寸不同的頁；#240）
- **依賴**：swift-argument-parser、pdf-visual-diff-swift（頁面幾何）
- **平台**：macOS 14+

#### macdoc (CLI)
- **用途**：CLI 工具，整合各套件功能
- **Convert**：統一轉換入口（`macdoc convert --to <format> <file>`），textutil-compatible 語法，18 種轉換
- **PDF**：簡化 pipeline（init → render → ocr → chapters → assemble）+ Phase 2（normalize → fix-envs → compile-check → consolidate）。舊的 block-level transcribe 已 deprecated，改用整頁 GLM-OCR。另有表單疊印與逐像素比對（form-skeleton → form-fill，visual-diff；#240），compare 會列頁面幾何。
- **Bib**：BibLaTeX → APA 7 HTML/Markdown（to-html, to-md, list，支援 --key 過濾）；檢查與修正（validate, fix, diff-zotero，#379，取代 che-biblatex-mcp）
- **Config**：AI 後端設定管理
- **依賴**：word-to-md-swift + marker-word-converter-swift + word-to-html-swift + html-to-word-swift + md-to-word-swift + md-to-pdf-swift + pdf-to-md-swift + pdf-to-docx-swift + marker-swift + pdf-to-latex-swift + html-to-md-swift + md-to-html-swift + srt-to-html-swift + bib-apa-to-html-swift + bib-apa-to-json-swift + bib-apa-to-md-swift + pdf-visual-diff-swift + pdf-form-fill-swift + ArgumentParser

#### che-word-mcp（248 工具，binary 5.0.0 實測）
- **用途**：Word 文件處理 MCP，讓 Claude 能讀取和分析 Word 文件
- **功能**：OOXML 讀寫（段落、表格、清單、圖片、樣式）+ Markdown 匯出 + 腳本管線（`export_script` / `get_script_coverage` / `execute_script`——與 `macdoc word reverse` 同一條 ooxml-swift transcoder code path，byte-equal parity 由共享 library 結構保證，見 Spectra change `che-word-mcp-script-pipeline-parity`）
- **依賴**：ooxml-swift + word-to-md-swift
- **架構**：Server.swift（~16,000 行）+ satellite tool 檔（MarkdownExportTools / ReadbackTools / ScriptPipelineTools）
- **Binary**：`.build/release/CheWordMCP`
- **規格**：工具的行為規格在 che-word-mcp repo 的 `docs/spectra/specs/`（2026-11-17 從本 repo 的 `openspec/specs/` 搬過去 14 份）。CLI 與 MCP 共用腳本管線的約定 `che-word-mcp-script-pipeline-tools` 是跨 repo 的，留在本 repo。改 che-word-mcp 工具的行為時，在 che-word-mcp 開 change，不在這裡新增 `che-word-mcp-*` 規格。

### che-pdf-mcp（25 工具）
- **用途**：PDF 文件處理 MCP，讓 Claude 能讀取和分析 PDF 文件
- **功能**：
  - PDF 解析和文字提取
  - Vision OCR（原生 macOS）
  - 圖片提取
  - 頁面資訊
- **依賴**：Vision.framework, PDFKit
- **架構**：模組化（分離 OCR、解析邏輯）
- **Binary**：`.build/release/ChePDFMCP`

### MCP 配置範例
```json
{
  "mcpServers": {
    "che-word-mcp": {
      "command": "/path/to/macdoc/mcp/che-word-mcp/.build/release/CheWordMCP"
    },
    "che-pdf-mcp": {
      "command": "/path/to/macdoc/mcp/che-pdf-mcp/.build/release/ChePDFMCP"
    }
  }
}
```

## Architecture Principles

### Streaming Architecture
所有轉換器採用 streaming 設計，避免將整份文件載入記憶體：
```swift
protocol StreamingOutput {
    func write(_ text: String) throws
    func writeLine(_ text: String) throws
}
```

### Semantic Annotation
ooxml-swift 在解析階段產生語義標註，讓轉換器直接使用：
```swift
// 解析時標註
paragraph.semantic = .heading(level: 1)
paragraph.semantic = .bulletListItem(level: 0)
run.semantic = .formula(.omml)

// 轉換時直接使用
switch paragraph.semantic?.type {
case .heading(let level): // ...
case .paragraph: // ...
}
```

### Module Naming — repo 帶 `-swift`，module 不帶

**新套件的 target / product / `Sources/` 目錄名一律不加 `Swift` 後綴。** repo 叫
`foo-to-bar-swift`，module 就叫 `FooToBar`。

這是 Swift 生態系的慣例，不是本 repo 的偏好 —— Apple 自己的套件就是這個形狀：

| Repo | Module |
|------|--------|
| `swift-markdown` | `Markdown` |
| `swift-argument-parser` | `ArgumentParser` |
| `swift-async-algorithms` | `AsyncAlgorithms` |

repo 名負責標示語言，module 名不必再說一次；在 Swift 檔案裡寫 `import OOXMLSwift`
是把「Swift」講兩遍。本 repo 的 29 個 target 已有 20 個是這個形狀（`HTMLToMD`、
`PDFToDOCX`、`NoteToPDF`、`BibAPAToHTML`…），所以這是把既有多數寫下來，不是新規定。

**既有的 9 個帶後綴者不做大掃除。** 改 module 名是對每個 consumer 的 breaking change
（所有 `import` 都要跟著改），成本與消費者數量成正比：

| 類別 | 例 | 消費者 | 何時改 |
|------|-----|--------|--------|
| Converter，只有 macdoc 用 | `WordToMDSwift` → `WordToMD`（**已完成**，word-to-md-swift 1.0.0） | 少數 | 該套件本來就要發 breaking release 時順手 |
| 廣用函式庫 | `OOXMLSwift` | 25+ 套件跨 3 repo | **不改** —— 為了美觀發一輪全圖 major bump 不划算 |

判準是「這次改名有沒有搭上一班本來就要開的車」。沒有就別發車。

### Protocol-Based Extensibility
- `DocumentConverter` - 文件轉換協議
- `ImageClassifier` - 圖片分類協議
- `StreamingOutput` - 輸出協議

## 第一方依賴一律用版本範圍，不用 `branch:`（#184）

**任何第一方 `Package.swift` 都不得宣告 `branch:`。** 這不是風格偏好，是踩過的坑：

`branch:` 記的是一個 revision，`swift build` **永不推進它**；而且它是 unversioned requirement，會**壓過整張圖的版本範圍**。所以它不是「追最新」，是「凍結，並且讓別人的版本需求失效」。

2026-09-08 實測到的後果（macdoc#184）：

- word-builder-swift 的一條 `branch: "main"` 宣告，**同時解出兩個不同的舊 revision** —— macdoc 拿到 ooxml-swift v3.2.0、word-builder 自己的 resolve 停在 v3.0.0，而宣告旁的註解寫著「always picks up the latest」。
- 它還被烤進已發布的 `v1.0.0` tag，於是每個外部消費者都繼承一個不可重現的建置。
- 拿掉它之後才發現**版本圖本來就無解**：六個套件宣告 `from: "0.5.x"` / `"0.7.0"`，SwiftPM 的 `from:` 封頂在下一個 major，等於 `< 1.0.0`，與另外四個的 `2.0.0..<4.0.0` 互斥。pin 遮的不只是落後，是不可滿足性。
- 它同時遮住了 macdoc CLI 自己的編譯破口（`TranscodeError.rawSlotExecutionFailure`，ooxml-swift v3.5.0 新增卻從未處理）。

**反模式會靠引用繁殖**：docx-workflow-swift 當初就是照抄 word-builder 的做法，理由寫「per the word-builder-swift v1.0.0 policy」。所以這條要寫成規則而不是留在 issue 裡。

現況（2026-09-08）：`from: "3.7.0"`（ooxml-swift）與 `from: "1.0.2"`（word-builder-swift），**第一方 manifest 零 `branch:`**。`packages/token-counter-swift` 的 `revision:` 是第三方 fork 的刻意釘選，不在此規則內。

## Package Update Workflow

`packages/` 底下的套件有兩種，`Package.swift` 用不同的依賴寫法（#312）：

| 種類 | 依賴寫法 | 哪些 | 怎麼改 |
|------|----------|------|--------|
| 在本 repo 追蹤 | `path: "packages/<pkg>"` | `.gitignore` 以 `!packages/<pkg>/` 放行的 18 個：bib-apa-swift、bib-apa-to-html-swift、bib-apa-to-json-swift、bib-apa-to-md-swift、biblatex-apa-swift、docx-workflow-swift、html-to-md-swift、html-to-word-swift、marker-word-converter-swift、md-to-html-swift、md-to-pdf-swift、md-to-word-swift、pdf-to-docx-swift、pdf-to-md-swift、srt-to-html-swift、tex-to-docx-swift、token-counter-swift、word-to-html-swift | 直接在本 repo 改、跟著 macdoc 的 PR 走，不另外打 tag |
| 獨立 repo | `url:` 加版本範圍（不用 `branch:`，見上一節） | ooxml-swift、word-to-md-swift、common-converter-swift、pdf-to-latex-swift、ocr-swift、pdf-visual-diff-swift、pdf-form-fill-swift、note-*-swift 等 | 在套件自己的 repo 發版，再回來更新版本範圍（下面的流程） |

`packages/` 裡也可能有獨立 repo 的本地 clone（例如 `packages/ooxml-swift`），它們被 `packages/*` 忽略，不進本 repo。

新增套件時怎麼選：只有 macdoc 用、會跟著 CLI 一起改的轉換器，放進本 repo 追蹤，在 `.gitignore` 加一行 `!packages/<new-pkg>/`（`.gitignore` 的註解寫了做法），`Package.swift` 用 `path:`；別的 repo 也要依賴的函式庫，開獨立 repo、發版，`Package.swift` 用 `url:` 加版本範圍。`scripts/tests/gitignore-packages-rules.sh` 檢查「有追蹤檔案的套件」與「`.gitignore` 放行的套件」一致。

獨立 repo 套件的更新流程：

```bash
# 1. 在套件目錄提交、推送、打 tag
cd packages/ooxml-swift
git add . && git commit -m "feat: 描述"
git push origin main
git tag v0.3.0 && git push --tags

# 2. 回到主專案更新依賴
cd ../..
swift package update
swift build
```

若需要本地開發迭代，可暫時將 `Package.swift` 中的 `url:` 改為 `path:` 指向本地路徑，完成後再改回。

## Sub-Repositories

套件與外部 repo 有三種放法：

- **Submodule**（`.gitmodules`）：`mcp/` 下三個 MCP server。Clone 主 repo 時加 `--recurse-submodules` 會自動拉齊，或事後 `git submodule update --init --recursive`
- **在本 repo 追蹤**：`packages/` 下 `.gitignore` 放行的 18 個套件（見 Package Update Workflow），clone 主 repo 就有
- **Gitignore 忽略**（各自獨立管理）：`packages/` 下其餘的獨立 repo 本地 clone、`reference/`。重建環境時在對應目錄 `git clone` 即可

| 目錄 | Git Remote | 說明 |
|------|-----------|------|
| `.` (root) | https://github.com/PsychQuant/macdoc.git | 主專案 CLI |
| `packages/common-converter-swift` | https://github.com/PsychQuant/doc-converter-swift.git | 轉換器協議（remote 名 doc-converter-swift） |
| `packages/word-to-md-swift` | https://github.com/PsychQuant/word-to-md-swift.git | Word → MD 轉換 |
| `packages/word-builder-swift` | https://github.com/PsychQuant/word-builder-swift.git | Lens-model authoring surface for .docx (v1.0.2+) — wraps OOXMLSwift.WordDocument |
| `packages/docx-workflow-swift` | (local only — not yet published) | Layer 3 manifest-driven docx-edit library on top of word-builder-swift v1.0.2 |
| `packages/ooxml-swift` | https://github.com/PsychQuant/ooxml-swift.git | OOXML 解析 |
| `packages/markdown-swift` | https://github.com/PsychQuant/markdown-swift.git | Markdown 生成 |
| `packages/marker-swift` | https://github.com/PsychQuant/marker-swift.git | 圖片分類 |
| `packages/surya-swift` | (local only) | OCR 文字辨識 |
| `packages/pptx-swift` | https://github.com/PsychQuant/pptx-swift.git | PresentationML (.pptx) 解析與生成（v0.1.0+；v0.2.0 起有公分↔EMU 幾何模組與圖片原生比例，#90） |
| `packages/pdf-to-latex-swift` | https://github.com/PsychQuant/pdf-to-latex-swift.git | PDF → LaTeX pipeline (consumed via remote url dep since #79) |
| `packages/ocr-swift` | https://github.com/PsychQuant/ocr-swift.git | OCR pipeline (MLX + Ollama backends, PDFKit extractor; consumed via remote url dep since #79) |
| (remote only) | https://github.com/PsychQuant/pdf-visual-diff-swift.git | Threshold-free pixel verification of PDFs: signed RGB difference, overlay checks, preserved regions, A4 geometry (#240) |
| (remote only) | https://github.com/PsychQuant/pdf-form-fill-swift.git | Blank-form overlay filling: skeleton, xelatex overlay, 1:1 stamping, built-in verification (#240) |
| `mcp/che-word-mcp` | https://github.com/PsychQuant/che-word-mcp.git | Word MCP（submodule） |
| `mcp/che-pdf-mcp` | https://github.com/PsychQuant/che-pdf-mcp.git | PDF MCP（submodule） |
| `mcp/che-pptx-mcp` | https://github.com/PsychQuant/che-pptx-mcp.git | PPTX MCP（submodule） |
| `reference/*` | 見 [`reference/README.md`](reference/README.md) | 外部參考 repo（docx-js、pandoc、mlx-swift-lm、swift-argument-parser）— clone-on-demand，只有 README 進版控 |

> **MeasureOCR 已遷出（2026-07-18）**：原 `cli/FastOCR`（後改名 MeasureOCR）是研究儀器而非文件工具，已遷至 `~/Developer/bestOCR/repos/measureOCR`（GitHub repo 同步改名 `PsychQuant/measureOCR`，舊 URL 自動轉址）。OCR **能力**不受影響——macdoc 的 PDF 工具照常透過 published package `packages/ocr-swift`（`PsychQuant/ocr-swift`）取用 OCR；搬走的只是 benchmark 儀器。遷移全紀錄見 bestOCR repo 的 `docs/migration-2026-07-18.md`。

## Key Files

### macdoc
- `cli-spec.yaml` - 產生的 CLI 規格（schema_version 1，`make cli-spec`；契約見 Spectra change `cli-spec-yaml` 的 `cli-spec` capability）。產生器在 `Sources/CLISpec/`（dump-help decoder、builder、決定性 YAML emitter，只被測試 target 連結，不進 macdoc binary），metadata overlay 在 `Sources/CLISpec/MacDocCLIMetadata.swift`
- `Sources/MacDocCLI/MacDoc.swift` - CLI 入口點（Convert + PDF + Bib + Config + OCR + Docx + Word 子命令群）
- `Sources/MacDocCLI/MacDoc+Docx.swift` - `macdoc docx ...` 子命令（apply / plan / verify / diff —— manifest-driven .docx edit workflows，per openspec change `macdoc-docx-workflow-cli`，library 在 `packages/docx-workflow-swift`）
- `Sources/MacDocCLI/MacDoc+Docx+Validate.swift` - `macdoc docx validate <in.docx> [--schemas <dir>] [--original <docx>]`（#354）：依 ECMA-376 第 5 版 Part 4 的 schema 檢查，用系統的 libxml2。library 是 `packages/docx-workflow-swift` 的 `DocxSchema` product。schema 檔的重新散布條款不明，不放進 repo，由使用者自備；測試用自己寫的小 schema，設 `DOCX_SCHEMA_DIR` 時另跑正式的
- `Sources/MacDocCLI/MacDoc+Word+Render.swift` - `macdoc word render <script.mdocx.swift|.mdocx> --to-docx <out> [--verify-against <ref.docx>] [--force]`（腳本 → docx；`word reverse` 的反向半邊，補實 `mdocx-grammar` 早已具名卻從未實作的命令）。與 che-word-mcp 的 `execute_script` **呼叫同一個** shared entry point（ooxml-swift `Transcode/ScriptPipelineExecute.swift` 的 `scriptPipelineExecute`，v2.1.0 起），兩面因此由結構保證一致而非靠慣例。**`--verify-against` 是 opt-in**：不給就不驗、也不印任何驗證結論——沉默永遠不等於通過；給了則不符時 exit 非零並列出不符的 part。ordering contract：參考檔在**任何寫入之前**先讀進記憶體，因此 `--to-docx` 與 `--verify-against` 指向同一路徑時比對的是寫入前的位元組，不會自我比對出假通過。
- `Sources/MacDocCLI/MacDoc+Word.swift` - `macdoc word reverse <docx> --to-mdocx <out> [--from-oplog] [--force] [--coverage] [--paragraphs-only] [--slot name=paraId]…`（docx → `.mdocx.swift` 腳本反向轉換；transcoder 本體在 ooxml-swift 的 `ScriptExporter`/`ScriptImporter`）。**預設 full-fidelity**（format-alignment-engine Phase C #130）：全 parts 騎在腳本上（raw channel byte-equal floor）+ typed DSL 升級（`ReverseExtractor` 的 trial-rebuild byte-equal gate 通過才升級，涵蓋 run rPr / paragraph pPr / sections / canonical tables 五層）；執行腳本重建出 Stage B byte-equal 的 docx。**真實 Word 文件的 document.xml 現在會升級**（word-canonical-forms #131，ooxml-swift v1.4.0）：新增 Word-canonical 詞彙（root namespace 雲、rsid 家族、`xml:space`、inline passthrough markers（bookmark/proofErr）、pPr/rPr 長尾、docGrid/section-type/pgSz、CRLF prolog）後，`90_template_ja.docx`（JPA 日文學術 template）的 document.xml 由 0% 升到 **per-part 100%**（aggregate 53.5%，餘量為尚無 typed 表示的 sibling parts）。`--paragraphs-only` 退回舊的段落 text+styleId 反向（無 byte-equal 保證）；有 oplog sidecar 時仍優先匯出現況 log。`--coverage` 印出 dual-track 覆蓋率報告：每個 part 的 DSL/raw split + aggregate %（DSL 份額 = byte-equal 證明過的 typed 重建；raw = 逐字搬運；基線數字見 [docs/format-alignment-baselines.md](docs/format-alignment-baselines.md)）。`--slot name=paraId`（可重複，Phase D + #131）：指定段落的文字成為腳本的 Swift 函式參數；**DSL-spellable 段落**走 script-text 參數，**raw-form 格式化段落**（真實 template 常見）走 op-level 替換（`// @slot` directive + 替換 `setRuns` run text；**多 run 段落**自 ooxml-swift v3.8.0 起也可指定（#131 / ooxml-swift PR #92）：新文字放進第一個非空白的 carrier run、其餘 run 文字清空但保留格式，呼叫端無法指定 carrier），**raw-channel 文件**（整個 document.xml 落 raw，如含表格的官方表單）走 carried XML 內 paraId 定位的 run 級手術（`// @slot-raw` directive；#171，ooxml-swift v3.5.0——結構感知定位、identity-shortcut default、fail-loud import＋術後 well-formedness 驗證；fail-loud 涵蓋格式錯誤的 `// @slot-raw`、找不到／重複／不在段落上的 paraId、缺 call-site 值——但 directive 被刪掉、或寫成 importer 不認得的 `// @` 關鍵字時，對應參數沒被綁定，render 仍沉默輸出預設值，見 PsychQuant/ooxml-swift#95；CLI 需 0.8.0+，0.7.0 會把 `// @slot-raw` 當註解，見 #198），三者都 strict mode 明確指定、不推斷；無 slot 時腳本逐字重建 byte-equal。**能拼寫 ≠ 理解渲染效果**（render-effect-semantics 第三層）：typed 欄位對排版的實際效果由 [docs/render-effect-registry.md](docs/render-effect-registry.md) 台帳記錄——每條 entry 須經 gated perturbation probe（`RUN_WORD_INTEGRATION=1 swift test --filter RenderEffectProbeTests`，真實 Word 渲染 + PDFKit 幾何量測）驗證方標 `verified`（no probe, no claim）；slot 換內容另有渲染驗收（RealTemplateUpgradeTests scenario (d)：頁數/頁框/被替換頁行距結構不變、未動頁 pixel-equal）
- `Sources/MacDocCLI/MacDoc+Word+Form.swift` - `macdoc word form classify <in.docx> [--grid]`（列出帶 `w14:paraId` 的段落與類型 `list-checkbox`／`checkbox-line`／`table-field`／`body`；`--grid` 多印儲存格的格線位置）與 `macdoc word form apply <in.docx> --to-docx <out> [--field <paraId>]… [--table-defaults <paraId>=col:<欄>/row:<列>]… [--field-size <pt>] [--checkbox-font <font>] [--tick-list <paraId>]… [--insert-after <paraId>=<text>]… [--remove <paraId>]… [--remove-table <paraId>]… [--truncate-from <paraId>] [--force]`（render 之後整理填好的表單，#249；`--remove-table`、本文層的結構規則與 `--table-defaults`，#250）；也提供 `word reverse --slot` 的整理提示（`SlotFollowUp`）。library 是 ooxml-swift 的 `DocxForm` product（見下方 DocxForm 一節，#274），規格在 openspec change `docx-form-normalization`
- `Sources/MacDocCLI/MacDoc+Convert.swift` - Convert 統一轉換入口（18 種轉換，textutil-compatible）
- `Sources/MacDocCLI/MacDoc+PDF.swift` - PDF 子命令（簡化 pipeline: ocr + Phase 2 consolidation）
- `Sources/MacDocCLI/MacDoc+PDFForm.swift`、`MacDoc+PDFFormSupport.swift` - `pdf form-skeleton` / `form-fill` / `visual-diff`（#240；核心在 pdf-visual-diff-swift、pdf-form-fill-swift）
- `Sources/MacDocCLI/MacDoc+OCR.swift` - deprecation shim（#145）：`macdoc ocr` 已移除，印遷移訊息指向 bestocr 並以 exit 2 結束。通用文字辨識歸 PsychQuant/bestOCR 單點；pdf-to-latex 內部頁級 OCR（PageOCRRunner）不受影響，其委派屬第二期（bestOCR#55 介面定案後）
- `Sources/MacDocCLI/MacDoc+Bib.swift` - Bib 子命令（.bib → APA 7 HTML/Markdown，支援 --key 過濾）
- `Sources/MacDocCLI/MacDoc+Config.swift` - Config 子命令（AI 設定管理）

### DocxForm（ooxml-swift 的 product，3.21.0 起）
`macdoc word form` 背後的函式庫，#274 起住在 ooxml-swift（`Sources/DocxForm`，PsychQuant/ooxml-swift#238），macdoc 以 `.product(name: "DocxForm", package: "ooxml-swift")` 依賴它。只以字串修改 `word/document.xml` 裡被點名的元素，不經 ooxml-swift 的 typed 模型（typed 重新序列化會改寫正文，ooxml-swift#133）；其他 part 逐位元組不變。檔案說明見 ooxml-swift 的原始碼；修改表單整理的行為在 ooxml-swift 開 issue。
- `Sources/MacDocCLI/WordFormApplyOption.swift` - 段落類型 → `word form apply` 旗標的對照（`ApplyOption`、`ParagraphKind.applyOption`，#255）。它是 CLI 的取用方式，不是格式，所以留在 macdoc，不在 ooxml-swift（#274、`.claude/rules/format-library-vs-access-surface.md`）

### pdf-to-latex-swift
- `Sources/PDFToLaTeXCore/AIConfig.swift` - AI CLI 工具設定
- `Sources/PDFToLaTeXCore/LaTeXNormalizer.swift` - 機械式 LaTeX 清理
- `Sources/PDFToLaTeXCore/LaTeXEnvChecker.swift` - 環境配對檢查
- `Sources/PDFToLaTeXCore/TexCompileChecker.swift` - 編譯錯誤解析
- `Sources/PDFToLaTeXCore/Consolidator.swift` - consolidation orchestrator

### md-to-pdf-swift
- `Sources/PagedLayout/` - 分頁排版引擎，不認得 Markdown：`PagedLayout` protocol（頁數、字元 ↔ 頁面位置、畫某一頁）、`TextKit1PagedLayout`（TextKit 1 決定斷行、行框與分頁，每頁一個 text container）、`LineBuilder`／`LaidOutLine`（每一段一個 CTTypesetter，每一行從它取出一條 CTLine；繪字、字元位置、點選查詢、底色、刪除線與連結範圍都用這一條，不要另外算位置。CoreText 繪字，PDF 文字層才不會把漢字存成康熙部首相容字）、`PDFWriter`（每頁一個 PDF 頁，連結寫成 annotation）
- `Sources/MDToPDF/` - `MarkdownStyler`（GFM → 帶樣式的文字 + `SourceMap`：字元 ↔ 原始檔行與 UTF-8 欄）、`Theme`、`MarkdownPDFConverter`（唯一的接合點：樣式 → 排版 → PDF，回傳資料與警告，自己不印任何東西）
- 規格在 `openspec/specs/paged-layout/` 與 `openspec/specs/md-to-pdf-conversion/`；量測數字在 `docs/md-to-pdf-benchmark.md`
- 字型一律經 descriptor 解析（家族名稱放 family 屬性）。把家族名稱傳給 `NSFont(name:size:)` 時，程序裡第一次呼叫會拿到系統介面用的字型檔，同一份文件會混用兩個字型檔

### srt-to-html-swift
- `Sources/SRTToHTML/SRTConverter.swift` - SRT → HTML 轉換器
- **Speaker 偵測**：自動辨識兩種格式，產出 `<span class="speaker">` badge + `data-speaker="N"` 屬性
  - 冒號格式：`Speaker 1: text`（Otter.ai、Google Meet、部分 Plaud）
  - 方括號格式：`[Speaker 1] text`（Whisper、Assembly AI、部分 Plaud）
- **CSS 主題**：`--css dark`（深色卡片）或 `--css light`（淺色列表，適合列印）
- **輸出模式**：`--full` 輸出完整 HTML 文件，否則只輸出 `<main>` fragment

### common-converter-swift
- `Sources/CommonConverterSwift/Protocols/DocumentConverter.swift` - 轉換器 protocol
- `Sources/CommonConverterSwift/Protocols/StreamingOutput.swift` - 串流輸出 protocol

### word-to-md-swift
- `Sources/WordToMD/WordConverter.swift` - Word → Markdown 轉換器（module 於 1.0.0 由 `WordToMDSwift` 更名）

### ooxml-swift
- `Sources/OOXMLSwift/IO/DocxReader.swift` - Word 文件讀取
- `Sources/OOXMLSwift/Models/SemanticAnnotation.swift` - 語義標註定義

### che-word-mcp
- `Sources/CheWordMCP/Server.swift` - MCP 伺服器主體（248 工具，binary 5.0.0 實測；script-pipeline handlers 在 ScriptPipelineTools.swift）
- `Package.swift` - 依賴 ooxml-swift + word-to-md-swift

### che-pdf-mcp
- `Sources/ChePDFMCP/Server.swift` - MCP 伺服器主體（25 工具）
- `Sources/ChePDFMCP/VisionOCR.swift` - Vision OCR 實作

## Testing Files

測試時可使用任意 `.docx` 文件：
```bash
swift run macdoc convert --to md /path/to/test.docx
swift run macdoc convert --to marker /path/to/test.docx -o /tmp/test_output/
```

### `.note` smoke tests (MacDocCLITests)

`Tests/MacDocCLITests/NotePDFConvertTests.swift` 和 `NoteHTMLConvertTests.swift` 跑 `.note` → pdf/html 的端到端 smoke coverage（#81）。兩個 test 透過 `CLITestHelper.noteFixture()` 找 `test-files/*.note` 樣本，找不到就 `XCTSkip` — CI / clean-clone 不會 fail，只會跳過。

若要在本機實際跑 coverage，把任一 `.note` 檔放到 `test-files/`（該目錄被 `.gitignore` 忽略，檔案不會入版控）。committable 小 fixture 是 follow-up（見 #79 討論 serial）。

## Platform Requirements

- macOS 14+ (macdoc, pdf-to-latex-swift)
- macOS 13+ (ooxml-swift, markdown-swift, marker-swift)
- macOS 14+ / iOS 17+ (surya-swift)
- Swift 5.9+
