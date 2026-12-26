# Changelog

All notable changes to che-latex-mcp will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [0.9.0] - 2026-12-26

### Changed

- 改用 binary 0.7.0：伺服器閒置時不再耗用 CPU（之前每個 session 每 10 毫秒檢查一次輸入），並支援 MCP 2026-07-28。**需要 macOS 15**；更舊的系統由 wrapper 改裝 0.6.0。見 [release notes](https://github.com/PsychQuant/che-latex-mcp/releases/tag/v0.7.0)。

## [0.8.0] - 2026-12-26

### Changed
- binary 升級到 0.6.0：檢查工具會寫明哪些內容沒有檢查與原因，不再回報成沒有問題；寫錯的 `page_range` 與要密碼的 PDF 不再讓 server 結束。完整內容與已知問題在 [che-latex-mcp v0.6.0](https://github.com/PsychQuant/che-latex-mcp/releases/tag/v0.6.0)。
- `typesetting-rules`、`latex-validate`、`latex-precompile` 改寫工具的範圍，與 0.6.0 的行為一致：widow heading 看的是頁底；`punct_check` 只收 .tex，跳過行尾註解與所有數學環境，並列出略過的檔案。

## [0.7.2] - 2026-12-25

### Changed
- 從 PsychQuant/macdoc 的 marketplace 發布（PsychQuant/macdoc#258）；安裝指令改成 `che-latex-mcp@macdoc`。
- binary 沒有換，仍是 0.5.0。

### Security
- wrapper 和同一個 marketplace 的其他 MCP plugin 一樣，驗不過就拒絕：讀不到 release 公布的 SHA-256 時不再安裝；下載的檔案要有 Developer ID Team `6W377FS7BS` 的簽章；指定的 release 沒有檔案時不再改裝最新版；`~/bin` 裡已安裝的 binary 每次啟動前都重新驗簽章，不符就重新下載；不再使用 `/usr/local/bin` 與 `~/.local/bin` 裡沒有驗過的版本。`~/Developer` 底下自己編譯的版本不受影響。

## [0.7.1] - 2026-12-24

### Fixed
- wrapper 會比對下載檔案的 SHA-256、說明下載失敗的原因，也不再使用 GitHub API；它的額度由同一個網路的人共用，用完時新安裝會失敗。(#170)
- 更新 plugin 時還開著的舊 session，不會再把 binary 換回舊版。從這一版之後開的 session 才有這個保護。(#181)
- 網路用登入頁之類的網頁代替下載內容時，wrapper 不會把網頁裝成 binary。(#179)
- binary 沒有換，仍是 0.5.0。

## [0.7.0] - 2026-11-04

### Added

- `typesetting-rules` skill：中文文件的通用排版規則十條（全形標點、括號以一對為單位、列舉用頓號、字型缺字、首行縮兩字、標題不留在頁底、孤行寡行、引言冒號行同頁、內容不超出版心與欄框、圖表標籤不重疊），各寫 LaTeX 與 Word 的做法與檢查方式，並寫明 `punct_check` 與 `detect_layout_issues` 實際查得到與查不到的範圍

## [0.5.0] - 2026-05-18

### Added — Pillar 5: Annotation-driven workflow

通用的 PDF review 工作流支援。MCP 從 18 → 20 tools。

- `extract_annotations(pdf_path)` — 從 reviewed PDF 抽出所有 annotations（FreeText / Text / Note / Highlight），含 page + bbox + comment + surrounding text，JSON 結構化回傳
- `annotation_to_source(surrounding_text, source_dir)` — 給 annotation surrounding text，grep source 找對應 file:line 候選，支援 `exclude_dirs` / `file_extensions` caller-supplied 參數

設計原則：MCP 只做 **generic primitive**（抽 raw annotation + grep source），**不做 classification / verification**。專案特有的分類規則由 caller skill / script 處理。

### Fixed

- **Server `waitUntilCompleted()` 缺失（CRITICAL）**：v0.4.0 起 `LatexMCPApp.main()` 缺 `await server.waitUntilCompleted()`，導致 stdio MCP server 在 `server.start()` 後立刻 return，process 收到第一個 request 就 exit。Plugin 連線 fragile。v0.5.0 修正
- Plugin description 改為強調 **通用 LaTeX 工具**（不綁定特定領域）

### Internal

- 新增 `Sources/che-latex-mcp/Pillar5Tools.swift` — Pillar 5 tool 實作
- 擴充 `Helpers.swift` — `PDFAnnotationData` / `AnnotationExtractor` / `SourceLine` / `SourceIndex`（全 generic，無 project-specific 假設）
- `SourceIndex.load()` 接 caller-supplied `excludeDirs` + `fileExtensions`，default 不排除任何 dir

## [0.4.0] - 2026-05-18

### Added

- 初版 plugin（wrap che-latex-mcp v0.4.0 binary）
- MCP server 含 18 個 tool（8 既有 + 10 新增）
- 4 個 LaTeX-specific skill：
  - `latex-validate` — 編譯後 layout audit pipeline
  - `latex-visual-diff` — git ref 對照視覺 diff
  - `latex-precompile` — source-level static check（標點/缺字/box）
  - `latex-preview-chunk` — 片段預覽不必編整本
- Wrapper script 從 GitHub Release auto-download binary
- 偏好 `~/Developer/che-mcps/che-latex-mcp` 下的 source build（手動 build 不會被 auto-replace）

### MCP server 新增 tools (v0.3.0 → v0.4.0)

- `compile_diff(git_ref)` — git worktree checkout + 編譯 + 跟當前 PDF 視覺 diff
- `compare_pdfs` — 兩 PDF 像素級 diff
- `compile_chunk` — standalone 編譯片段
- `preview_range` — 批次截多頁
- `get_page_metrics` — 單頁 layout 數據
- `extract_blocks` — block bbox + text
- `find_overlaps` — bbox 重疊偵測
- `detect_layout_issues` — 綜合 audit
- `fonts_check` — `.log` 缺字
- `box_warnings` — `.log` overfull/underfull
- `punct_check` — source 半形標點偵測
