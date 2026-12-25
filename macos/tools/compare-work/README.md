# 打鍵・タグジャンプ・バックアップの対照（第 8 次の全面重測）

`make_work.py <出力フォルダー> [V] [J] [U]` が 3 種類のマクロを作る（同じ種なら同じ内容）。

| 名前 | 内容 | 元 |
|---|---|---|
| `WindowsCompareV_nnn` | コードを `Editor.Char` で 1 文字ずつ打つ。自動インデント・スマートインデント（C/C++・Java ほか）、元に戻す・やり直し | `typing.js` |
| `WindowsCompareJ_nnn` | 自分のファイルを指す行（Grep の結果・コンパイラーのメッセージなど）でのタグジャンプと戻り、`tags` ファイルのダイレクトタグジャンプ | `jump.js` |
| `WindowsCompareU_nnn` | バックアップの設定（名前の付け方・世代・フォルダー・詳細設定）ごとに保存し、できたファイルの名前と中身を `make_work.py list <フォルダー>` で一覧にする | `backup.js` |

- Windows 版：`.github/workflows/work-compare.yml`（公式の sakura.exe v2.4.3）。Actions の画面から手で動かす（Run workflow。push では動かない）。
- Mac 版：`Step64DumpTests.testMacros`（`SAKURA_STEP64_DUMP=1`）と同じ仕組み。マクロの中の `%SEP%` は `/` にしておく。
- 結果は `compare_typing.py`・`compare_jump.py`・`compare_backup.py <windows の macros/> <mac の macros/>` で比べる。
  Mac 版のタグジャンプは文書を開くのを待つ必要があるので、`macos/tools/full-retest/probes/app/jumprun.swift` で動かす。
- 打鍵の Windows 版の結果は `windows-reference/typing.tar.xz` に保存してある。使い方は `../compare-random/README.md` の「命令を直したあとの対照」。
