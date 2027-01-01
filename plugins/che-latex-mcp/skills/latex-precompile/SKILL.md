---
name: latex-precompile
description: LaTeX source 編譯前的 static check — punct_check（半形/全形標點）+ fonts_check（字型缺字，需既有 .log）+ source-level pattern audit。當用戶說「precompile check」「編譯前檢查」「跑 make check」「source audit」「掃半形標點」「掃缺字」時使用。
---

# LaTeX Precompile Check

編譯之前先跑 source-level static check，把「編譯出來才會發現」的 bug 提前抓出來。比 `make check` 工作流更省事的單一 skill。

## Trigger

用戶說：
- 「precompile check」「編譯前檢查」「source audit」
- 「跑 make check」「掃 LaTeX source」
- 「掃半形標點」「掃缺字」「punct check」「fonts check」
- 直接 `/latex-precompile`

或 implicit：
- 用戶 batch Edit 多處 .tex 後（commit 前）
- 用戶 import 外部 source（如從 Word 轉的 .tex）

## Workflow

### Step 1: punct_check — 半形標點偵測

```
punct_check(source_path)
```

- `source_path` 可以是單一 .tex 或目錄（會遞迴掃所有 .tex，略過底下路徑含 `_archive` 的檔案，並在報告最後列出）
- 偵測 CJK 中間夾雜的半形 `,;:?!()`
- 智能判斷：括號只在「前後都是 CJK」時才報警，避免誤報 `\foo(x)` 這類 LaTeX 語法
- 跳過數學式：`$…$`、`$$…$$`、`\(…\)`、`\[…\]` 與 equation 類環境
- 跳過註解（整行、行尾、`comment` 環境）與 `\url`、`\href` 的網址
- 不是 .tex、讀不到或不是 UTF-8 的檔案回報沒有檢查，不會說成沒有發現

### Step 2: fonts_check — 字型缺字（需要 .log）

```
fonts_check(project_path, main_file?)
```

- 從 `.log` 抽 `Missing character: There is no X in font Y!` warnings
- 自動 dedup（同一字元 + 同一字型只報一次）
- 回傳 unicode 表 + 字型對照

**前置條件**：必須已編譯過一次（`.log` 存在）。如果沒，先 call `compile_latex` 跑一次（缺字字型 fallback 不會 abort 編譯）。

### Step 3: box_warnings — overfull/underfull box

```
box_warnings(project_path, main_file?, severity_min?)
```

- 從 `.log` 抽 box warnings
- `severity_min` 過濾低分（如「10000」只看 badness ≥ 10000）

### Step 4: 整理回報

整理三個 check 結果成 audit 報告：

```
## LaTeX precompile check 報告

### ⚠️ 標點符號（punct_check）
共 N 處：
- chapters/ch04.tex:L432:C18  ',' → '，'  「⋯⋯」
- ...
建議：batch 修這 N 處或跑 autofix_punct.py

### ⚠️ 字型缺字（fonts_check）
共 M 個 unique：
| 字元 | Unicode | 字型 |
|------|---------|------|
| ⋯   | U+22EF  | Times New Roman |
建議：⋯ → \dots / \cdots，→ → $\to$

### ⚠️ box 警告（box_warnings, badness ≥ 10000）
共 K 個：
- Overfull \hbox (15.23pt too wide) at line N
- ⋯
建議：手動檢查指定行，調整 \hyphenpenalty 或加 \\\\ break
```

## 跟既有 make check 的關係

如果 project 已有 `Makefile` 含 `check`/`check-punct`/`check-fonts` target，這 skill 提供更 unified 的 audit — 結果可以 cross-reference 既有 script，但不取代它們（script 跑得快，CI 用 script；互動 audit 用 skill）。

## 注意事項

- **fonts_check 需要 `.log`**：如果 `.log` 不存在會 error。提示用戶先 compile_latex 一次
- **punct_check 會略過路徑含 `_archive` 的檔案**：`99_archive`、`web_archive.tex` 都算；名稱是 `archive` 的不算。報告會列出略過哪些（略過與沒有檢查的清單各最多列 20 項，並寫出總數），先看那一節再說整本都檢查過。直接給那個目錄或檔案就會檢查
- **不要改當作基準的章節**：專案若把某些章節定為基準（baseline），即使 punct_check 報半形也不要動，照專案自己的規則
