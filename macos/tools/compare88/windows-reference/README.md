# 第 88 步：Windows 原版 v2.4.3 の出力（保存データ）

CI の compare88-windows（workflow_dispatch の refresh_windows88、run 47958486686）が官方发布の sakura.exe で
`macos/app/Tests/MacroSamples/WindowsCompare88*.js` を実行した結果。ふだんは Mac 版（compare88-mac）だけ動かしてこれと比べる
（`compare88-report`、`macos/tools/compare88/compare88.py`）。マクロを変えたときだけ refresh_windows88 で作り直す。
