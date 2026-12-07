# 第 79 步：Windows 原版 v2.4.3 の出力（保存データ）

CI の compare79-windows（workflow_dispatch の refresh_windows79、run 47719172423）が官方发布の sakura.exe で
`macos/app/Tests/MacroSamples/WindowsCompare79*.js` を実行した結果。ふだんは Mac 版（compare79-mac）だけ動かしてこれと比べる
（`compare79-report`、`macos/tools/compare79/compare79.py`）。マクロを変えたときだけ refresh_windows79 で作り直す。
