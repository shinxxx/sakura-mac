# でたらめなファイルの対照：文字コードの自動判別・読み込み・保存（Windows 版と Mac 版）

第 8 次の全面重測で作った。`make_files.py <フォルダー> <種> [数]` が、いろいろな文字コードの文書・壊れたバイト・2 つの文字コードが混じったバイト・
でたらめなバイトのファイルを作る（種が同じならどの OS でも同じバイト）。`files.js` は 1 つずつ自動判別と文字コードの指定（`codes.txt`）で開き、
文字コード・改行・文字数・文字を書いて、そのまま別の名前で保存する。公式の sakura.exe v2.4.3（`.github/workflows/files-compare.yml`）と Mac 版で、
結果の行と保存したファイルのバイトを比べる。

Mac 版：`make_files.py` の出力を `MacroSamples/compare64-data/rand<番号>` に、`%SEED%` を番号（3 桁）に換えた `files.js` を
`MacroSamples/WindowsCompareY_<番号>.js` に置いて、`Step64DumpTests.testMacros`（`SAKURA_STEP64_MACROS=WindowsCompareY_`）を動かす。
UTF-7 を指定して開くのは、v2.4.3 がときどき止まる（第 65 步）ので除く。

結果は `compare_files.py` で比べる（`DATA=<make_files.py の出力>`、今のフォルダーに `win/`・`mac/`）。UTF-16 で最後の 1 バイトが余り、それが 1 行になるファイルだけは違う（原版は捨てる、Mac 版は残して警告を出す）。
