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

## 命令を直したあとの対照（Windows 版を動かし直さなくてよい）

Windows 版の結果は `windows-reference/random1.tar.xz`（1 回目、2000 通り）・`random2.tar.xz`（2 回目、4500 通り）と、`../compare-work/windows-reference/typing.tar.xz`（打鍵、3120 通り）に保存してある。
編集・移動・選択の命令を変えたら、直す前と直したあとの Mac 版を動かして 3 つを並べる。画面には何も出さず、マウスもキーボードも使わない。3 組で 10 分くらい。

```
macos/tools/full-retest/probes/bundle.sh make debug                 # テストの束（直す前の版は、別のフォルダーで PROBE_WORK を付けて作る）
macos/tools/compare-random/run_mac.sh macos/tools/compare-random/macros2 WindowsCompareR_ <出力フォルダー>
macos/tools/compare-random/compare_three.py macos/tools/compare-random/windows-reference/random2.tar.xz <前の macros/> <今の macros/>
```

「悪くなった」「違う所が前になった」「同じ所で結果が変わった」が、直したせいで変わった並び。`まだ違う` を付けると、今の版にまだ残っている違いを出す。

## わざと残した違い（第 8 次の全面重測のあと、2026-12-25）

2 回目と打鍵の対照に残っている違いは、全部次のどれか（1 回目は、そのほとんどが最初の項目から始まる）。

- 幅のない矩形選択（⇧F6 の直後・先頭の行での ⌥↑ など）と、選択のない矩形選択モードの残り：原版は、次の入力のあとも幅のない矩形が残る・複数行の貼り付けは 1 行目しか入らない・
  字下げや行の削除が何もしない・切り取りがコピーだけして消さない、などになる。Mac 版は選択がないときと同じに動く
- 元の場所がずれたままの起点：矩形選択で入力・貼り付けをしたあと、行の並べ替え・行の連結・字下げのあとに選択を広げると、原版は前の古い位置から選ぶ。
  行の削除・切り取り・二重化のあとの ↑↓ も古い桁へ行く（「改行時に末尾の空白を削除」のあとの ↑ も同じ）。Mac 版は今の位置から
- 字の幅：U+0001・絵文字・𠮷 は、Windows の実行環境のフォントと幅が違う
- 「指定桁で折り返す」（マクロの `TextWrapMethod(1)`）：一時的に変えた桁から、設定の桁へ戻る
- 移動履歴の、短くなった行の行末より右を指す位置：Mac 版は行末にする
- 矩形の貼り付けが、折り返した行の途中に改行を足すこと。何も選んでいないときの「単語の右端まで削除」がやり直しの記録を消すこと。元に戻す回数（中身のない 1 歩を数えるかどうか）
- 改行のしるしの上から始まる選択（マクロの `MoveCursor` で作れる）。空の文書の「すべて選択」が幅のない選択を残すこと（マクロからだけ見える）
