# でたらめな文書の色分けの対照（Windows 版と Mac 版）

第 8 次の全面重測で作った。タイプ（既定の 17 種）ごとの書き方の部品（コメント・文字列・数値・キーワード・URL・ヒアドキュメント・全角・TAB など）を、
種から決まるでたらめな順番に並べた文書を、色付き HTML コピー（CopyColorHtml）で書き出して比べる。種ごとにタイプ別設定（色の表示・文字列の種類・
行コメントの桁・ブロックコメント・強調キーワード・正規表現キーワード）も変える（種 % 4 == 1 は既定の設定）。

1. `make_color.py macros <始めの種> <数> [タイプごとの文書の数]` でマクロを作る（`color.js` から）。
2. Windows 版：Actions の画面から `.github/workflows/color-compare.yml` を手で動かす（Run workflow。push では動かない）。結果は artifact `color-windows-0`〜`5`。
3. Mac 版：`WindowsCompareC_*.js` を `app/Tests/MacroSamples/` に置いて `Step64DumpTests.testMacros`（`SAKURA_STEP64_DUMP=1 SAKURA_STEP64_MACROS=WindowsCompareC_ SAKURA_STEP64_OUT=…`）。
4. `<番号>.txt` を行ごとに比べる（1 行が 1 つの文書）。
