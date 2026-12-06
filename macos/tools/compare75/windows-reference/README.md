# 第 75 步：Windows 原版 v2.4.3 の出力（保存データ）

CI の compare75-windows（workflow_dispatch の refresh_windows75、run 47646729532）が官方发布の sakura.exe で
`macos/app/Tests/MacroSamples/WindowsCompare75*.js` を実行した結果。ふだんは Mac 版（compare75-mac）だけ動かしてこれと比べる
（`compare75-report`、`macos/tools/compare75/compare75.py`）。マクロを変えたときだけ refresh_windows75 で作り直す。
