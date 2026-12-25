# でたらめな入力の対照：折り返し・検索と置換・アウトライン解析（Windows 版と Mac 版）

第 8 次の全面重測で作った。種から決まるでたらめな文書で、次の 3 つを公式の sakura.exe v2.4.3 と Mac 版で書き出して比べる。

- `w`：折り返し。各論理行のレイアウト行の始まり（何文字目・何桁目）と行末の桁。種ごとに禁則（行頭・行末・改行・句読点のぶら下げ）、
  英文ワードラップ、折り返し行インデント、TAB 幅、TSV／CSV モードの設定を変える
- `x`：検索と置換。文書に合う正規表現をでたらめに作り、SearchNext・SearchPrev の選択範囲と ReplaceAll の結果
- `o`：アウトライン解析。17 のタイプの部品を並べた文書で、関数リストマークの付く行

使い方は `../compare-color/README.md` と同じ（`make_more.py`・`more.js`・`.github/workflows/more-compare.yml`、マクロの名前は `WindowsCompareX_`）。
原版は途中で落ちることがある（「実行に失敗しました」）。そのときは落ちた 1 件を `CRASH` と書いて、続きからやり直す。

## 結果を比べる

- `compare_more.py w|x|o|d`：`w`・`x`・`o` の結果を行ごとに比べる。`compare_search.py` は検索の違いを文字の位置に直して比べる
  （𠮷 の幅が Windows の実行環境では 13/7 桁、Mac では 2 桁なので、桁のままだと違って見える）
- `make_convert.py`・`convert.js`：「変換」メニューの 27 個の命令。`macros/WindowsCompareL_001.js`：大文字小文字の対応・空白・強調キーワードに使える字
- `grep/`：Grep のでたらめな条件（`make_grep.py` が文書とコマンドラインを作り、`compare_grep.py` が出力を比べる）。Windows 側は `.github/workflows/grep-random-compare.yml`
- `path-match/`：ファイル名の条件（`*`・`?`）。Windows の `PathMatchSpecW` を 9177 組で測った。規則は `rule.py`

原版 v2.4.3 のまちがいなので合わせないもの（第 8 回で分かった）：TSV／CSV モードで、折り返し幅より広い列があると止まらなくなる・上方向の単語検索が最後の行を見落とす（上流では直っている）・「選択始点へ挿入」のすべて置換が TAB の前に 2 回入れる。
