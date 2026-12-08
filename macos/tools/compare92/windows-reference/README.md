# 第 92 步：Windows 原版 v2.4.3 の出力（保存データ）

CI の compare92-windows（workflow_dispatch の refresh_windows92、run 48061131425）が官方发布の sakura.exe で
`macos/app/Tests/MacroSamples/WindowsCompare92*.js` を実行した結果。ふだんは Mac 版（compare92-mac）だけ動かしてこれと比べる
（`compare92-report`、`macos/tools/compare92/compare92.py`）。マクロを変えたときだけ refresh_windows92 で作り直す。
`tj92.txt` は WindowsCompare92J が保存したファイル（タグジャンプの飛び先。比べない）。
