# でたらめな順番の対照（Windows 版と Mac 版）

第 8 次の全面重測で作った。編集・移動・選択・矩形選択・変換・検索置換・取り消しの命令を、種から決まるでたらめな順番・引数で
Windows 版（公式の sakura.exe v2.4.3）と Mac 版で実行し、1 命令ごとのキャレット・選択・文書・クリップボードを比べる。

1. `make_random.py macros <始めの種> <数> [1 本の並びの数] [並びの長さ]` でマクロを作る（`template.js` から。設定も種ごとに少し変える）。
2. Windows 版：Actions の画面から `.github/workflows/random-compare.yml` を手で動かす（Run workflow。push では動かない）。結果は artifact `random2-windows-0`〜`5`。
3. Mac 版：`WindowsCompareR_*.js` を `app/Tests/MacroSamples/` に置いて `Step64DumpTests.testMacros`（`SAKURA_STEP64_DUMP=1 SAKURA_STEP64_MACROS=WindowsCompareR_ SAKURA_STEP64_OUT=…`）。
4. `compare_random.py <windows の macros/> <mac の macros/> <出力 TSV>`。1 つの並びの中で最初に違った命令だけを数える。

## 2 回目（macros2）

1 回目の違いの多くは、幅 0 の選択・矩形選択のあとの普通の命令・行末より右のキャレット・絵文字の幅（フォントの違い）・前の並びまで戻る取り消しから始まっていて、その先の違いが隠れていた。
`template2.js` はそうした状態になったら選択をやめて続ける。`make_random.py macros2 101 48 100 14 template2.js` で作った（種 101〜148、100 通り × 14 命令）。
