# Windows 原版 v2.4.3 の出力（保存版）

官方发布的 sakura.exe v2.4.3（sakura-version.txt）を GitHub CI（windows-latest）で動かした compare69-windows の出力です。
原版は変わらないので、ふだんの CI は Windows 版を動かさず、ここにあるデータと Mac 版の出力を比べます。

作り直すとき（比べる項目・マクロを変えたとき）：Actions の「macOS Build」を Run workflow で refresh_windows にチェックを入れて動かし、
compare69-windows ジョブのログから `bash macos/tools/compare64/fetch.sh <run> compare69-windows <dir>` で取り出して、ここに置き換えます。

第 69 步：WindowsCompare69F3 は Mac 版で止まったので F3・F4・F5 に分けた。ここの F3〜F5 は分ける前の F3 の出力をセクションごとに分けたもの（中身は同じ）。

第 70 步：分けたときに、InsFile（UTF-16 を自動判別で挿入）の後の保存で出た「改行コードが混在しています」を F5 に入れていた（分ける前の出力では「file open error」の前）。F3 に移した（差異表 22 は Mac 版の違いではなかった）。
