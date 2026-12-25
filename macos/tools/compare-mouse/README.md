# マウスの対照（compare-mouse）

第 8 次の全面重測で作った。Windows 版（公式の sakura.exe v2.4.3）を本物のマウスで操作して、キャレット・選択範囲・文書を 1 操作ごとに書き、Mac 版と比べる。
App のコードは変えない。

- `make_ops.py`：操作の一覧 `ops/<組>.tsv` を作る。組は `s`（1 回の操作だけ）、`h`（⇧ を押しながら）、`c`（選択の中を押すとドラッグになる既定の設定で、クリックだけ）、`k`（マウスのあとのキーの命令）、`w`（Ctrl＋クリック・ドラッグ）。
- `windows-mouse.ps1`：Windows 版を動かす。状態は登録マクロ（`common.js` の `state()`）で読む。
- `.github/workflows/mouse-compare.yml`：Actions の画面から手で動かす（Run workflow。push では動かない）。
