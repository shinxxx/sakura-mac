# 第 86 步：Windows 原版 v2.4.3 の出力（保存データ）

CI の compare86-windows（workflow_dispatch の refresh_windows86、run 47864979045）が官方发布の sakura.exe で
`macos/app/Tests/MacroSamples/WindowsCompare86*.js` を実行した結果。ふだんは Mac 版（compare86-mac）だけ動かしてこれと比べる
（`compare86-report`、`macos/tools/compare86/compare86.py`）。マクロを変えたときだけ refresh_windows86 で作り直す。
