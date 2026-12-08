# 第 90 步：Windows 原版 v2.4.3 の出力（保存データ）

CI の compare90-windows（workflow_dispatch の refresh_windows90、run 47998517524）が官方发布の sakura.exe で
`macos/app/Tests/MacroSamples/WindowsCompare90*.js` を実行した結果。ふだんは Mac 版（compare90-mac）だけ動かしてこれと比べる
（`compare90-report`、`macos/tools/compare90/compare90.py`）。マクロを変えたときだけ refresh_windows90 で作り直す。
`tsv90.txt` は WindowsCompare90R0・RT・RC が保存したファイル（比べない）。
