# Windows 原版 v2.4.3 の出力（第 73 步・保存版）

官方发布的 sakura.exe v2.4.3（sakura-version.txt）を GitHub CI（windows-latest）で動かした compare73-windows の出力です
（`macros/WindowsCompare73T`：17 個のタイプ、`macros/WindowsCompare73V_*`：設定を 1 つずつ変えた sakura.ini で実行した結果）。
ふだんの CI は Windows 版を動かさず、ここにあるデータと Mac 版（compare73-mac）の出力を compare73.py で比べます。

作り直すとき（probe73.js・make_variants73.py・WindowsCompare73T.js を変えたとき）：Actions の「macOS Build」を Run workflow で
refresh_windows73 にチェックを入れて動かし、`bash macos/tools/compare64/fetch.sh <run> compare73-windows <dir>` で取り出して置き換えます。
