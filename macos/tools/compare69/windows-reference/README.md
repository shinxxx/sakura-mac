# Windows 原版 v2.4.3 の出力（保存版）

官方发布的 sakura.exe v2.4.3（sakura-version.txt）を GitHub CI（windows-latest）で動かした compare69-windows の出力です。
原版は変わらないので、ふだんの CI は Windows 版を動かさず、ここにあるデータと Mac 版の出力を比べます。

作り直すとき（比べる項目・マクロを変えたとき）：Actions の「macOS Build」を Run workflow で refresh_windows にチェックを入れて動かし、
compare69-windows ジョブのログから `bash macos/tools/compare64/fetch.sh <run> compare69-windows <dir>` で取り出して、ここに置き換えます。
