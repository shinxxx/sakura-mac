# 第 77 步：Windows 原版 v2.4.3 の出力（保存データ）

CI の compare77-windows（workflow_dispatch の refresh_windows77、run 47684188436）が官方发布の sakura.exe で
`macos/app/Tests/MacroSamples/WindowsCompare77*.js` を実行した結果。ふだんは Mac 版（compare77-mac）だけ動かしてこれと比べる
（`compare77-report`、`macos/tools/compare77/compare77.py`）。マクロを変えたときだけ refresh_windows77 で作り直す。
