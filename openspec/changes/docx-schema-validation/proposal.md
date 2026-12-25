## Why

`macdoc docx apply` 的 Layer 1 能證明沒動的地方沒壞，但改動過的 part 只要 XML 格式正確就通過。元素順序、必要屬性與屬性值不符 schema 的錯誤（`w:pPr`、`w:sectPr` 子元素順序都發生過）查不出來（PsychQuant/macdoc#354）。

## What Changes

- 新增 `macdoc docx validate <in.docx> [--schemas <dir>] [--original <docx>]`，依 ECMA-376 第 5 版 Part 4（Transitional）的 schema 檢查 WordprocessingML 的 part。
- 給 `--original` 時只檢查有改動的 part，只報原檔沒有的問題。
- 新增 library product `DocxSchema`（`packages/docx-workflow-swift`），以系統的 libxml2 驗證。

## Non-Goals

- 不附 schema 檔。標準的下載檔裡沒有寫重新散布的條款，由使用者自己下載。
- 不接進 `docx apply` 的交易與憑證。先當獨立命令用，`word render`、`word form apply` 的輸出也能檢查。
- 不檢查佈景主題、圖表等其他語彙，也不檢查 Strict 文件；這些 part 會列為沒有檢查。
- 不主張 Word 打得開。

## Capabilities

### New Capabilities

- `docx-schema-validation`：WordprocessingML part 的 schema 檢查與跟原檔的比對。

### Modified Capabilities

- `docx-workflow-cli`：`macdoc docx` 多一個子命令 `validate`。

## Impact

- 受影響的程式：`packages/docx-workflow-swift`（新 target `CLibXML2`、`DocxSchema`）、`Sources/MacDocCLI/MacDoc+Docx+Validate.swift`、`Package.swift`、`cli-spec.yaml`
- 新的相依：無。libxml2 是 macOS SDK 內建的，ZIPFoundation 已在相依圖裡。
