# でたらめな入力の対照：折り返し・検索と置換・アウトライン解析（Windows 版と Mac 版）

第 8 次の全面重測で作った。種から決まるでたらめな文書で、次の 3 つを公式の sakura.exe v2.4.3 と Mac 版で書き出して比べる。

- `w`：折り返し。各論理行のレイアウト行の始まり（何文字目・何桁目）と行末の桁。種ごとに禁則（行頭・行末・改行・句読点のぶら下げ）、
  英文ワードラップ、折り返し行インデント、TAB 幅、TSV／CSV モードの設定を変える
- `x`：検索と置換。文書に合う正規表現をでたらめに作り、SearchNext・SearchPrev の選択範囲と ReplaceAll の結果
- `o`：アウトライン解析。17 のタイプの部品を並べた文書で、関数リストマークの付く行

使い方は `../compare-color/README.md` と同じ（`make_more.py`・`more.js`・`.github/workflows/more-compare.yml`、マクロの名前は `WindowsCompareX_`）。
