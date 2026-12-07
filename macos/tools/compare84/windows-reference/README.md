# 第 84 步：Windows 原版 v2.4.3 の出力（保存データ）

CI の compare84-windows（workflow_dispatch の refresh_windows84、run 47809379412）が官方发布の sakura.exe で
`macos/app/Tests/MacroSamples/WindowsCompare84*.js` を実行した結果。ふだんは Mac 版（compare84-mac）だけ動かしてこれと比べる
（`compare84-report`、`macos/tools/compare84/compare84.py`）。マクロを変えたときだけ refresh_windows84 で作り直す。
