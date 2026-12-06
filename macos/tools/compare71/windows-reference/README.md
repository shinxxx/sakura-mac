# 第 71 步：Windows 原版の出力（保存）

`macOS Build` を Run workflow で `refresh_windows` にチェックを入れて動かした compare71-windows の出力（2026-12-06、提交 ccb645d）。
原版 sakura.exe v2.4.3 は変わらないので、ふだんの CI（compare71-report）はこの保存データと Mac 版の出力を比べる。
比べる対話框や操作を変えたときだけ作り直す。

- `toggles/<名前>.txt`：対話框・設定画面のチェック・ラジオ・ドロップダウンを 1 つずつ操作して、変わった控件（`鍵=使える,見える,チェック`）
- 作り方：`macos/tools/compare71/windows-dump71.ps1`
