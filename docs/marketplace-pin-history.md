# Marketplace pin 更新紀錄

由 `scripts/marketplace-pins.sh update` 附加，一次更新一列，和 pin 的變更在同一個 commit。

- 日期是臺北時間。
- 「release commit」是上游 tag `v<新 binary>` 指向的 commit；三個 MCP plugin 的 submodule gitlink 也指向它。
- 第一列（2026-11-11）是腳本啟用前手動完成的更新，事後回填；那次一併帶入了沒同步的 4.9.0。

| 日期 | plugin | 舊 binary | 新 binary | release commit |
|---|---|---|---|---|
| 2026-11-11 | che-word-mcp | 4.8.0 | 4.10.0 | f89d287c71b49d51a5ebc6e86229a508a184bcc9 |
| 2026-12-26 | che-word-mcp | 4.10.0 | 5.0.0 | a9b6636c72d6ac6b60a2d9250e26e008ccad1596 |
| 2026-12-26 | che-pdf-mcp | 0.2.0 | 0.3.0 | 2466b91c438d28c247684081364bc754d956e184 |
| 2026-12-26 | che-pptx-mcp | 0.5.0 | 0.6.0 | 8ce2384c111f000b52495325068babbf6fa36802 |
| 2026-12-27 | macdoc | 0.17.0 | 1.15.0 | 5519a0a9331a456afda8deb6ee7281f7dbc399e2 |
| 2026-12-27 | macdoc | 1.15.0 | 1.15.1 | a29b759b3500bef17df88129c166d08e4f94d3de |
| 2026-12-27 | macdoc | 1.15.1 | 1.15.2 | 2139ea30152a9fa0af9dcef3dbbff217097a0a2f |
