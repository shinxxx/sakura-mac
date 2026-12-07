# 第 82 步：Windows 原版 v2.4.3 の出力（保存データ）

CI の compare82-windows（workflow_dispatch の refresh_windows82、run 47766055913）が官方发布の sakura.exe で
`macos/app/Tests/MacroSamples/WindowsCompare82*.js` を実行した結果。ふだんは Mac 版（compare82-mac）だけ動かしてこれと比べる
（`compare82-report`、`macos/tools/compare82/compare82.py`）。マクロを変えたときだけ refresh_windows82 で作り直す。
