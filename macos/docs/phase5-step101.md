# 第 101 步：修正第 100 步的差异（输入法的确定・サロゲートの半分ずつ・行末より右の改行の上書き・制御文字の幅・矩形入力の取り消し）

第 100 步差异表（`macos/docs/phase5-step100.md`）的要修 6 组（番号 1・2・3・4・6・7）都修了。番号 5（サロゲートペア的字・国旗的宽度）是可接受，不改。

| 番号 | 項目 | 修正 |
| --- | --- | --- |
| 1 | 挿入モードで入力法の未確定文字を確定 | 原版 `F_INSTEXT_W`（`Command_INSTEXT`）と同じく**スマートインデントしない**（行末より右も）。未確定文字のない入力（原版 `WM_CHAR`）・上書きモードの確定（`WM_IME_CHAR`）は今まで通りスマートインデント（`EditorTextView.insertText`） |
| 2 | キーマクロの記録 | 挿入モードの確定 1 回で `InsText('…')` 1 つ（上書きモードは今まで通り一字ずつ `CharIme`）（`KeyMacro.swift` `recordKeyMacro(typed:fromInputMethod:asInsText:)`） |
| 3 | マクロの `Char`・`CharIme` でサロゲートを半分ずつ | 前半は U+FFFD で入れて覚えておき、すぐ次が後半なら 1 字（サロゲートペア）に入れ直す。取り消しは原版と同じく 2 歩（1 歩目は後半の分だけ戻り、字は残る）。半分だけのときは U+FFFD のまま（Mac 版の文字列は半分のサロゲートを持てない。可接受）（`MacroHost.swift` `macroInsertCharacter`・`combineSurrogate`） |
| 4 | 「改行は上書きしない」切の上書きモードで行末より右に入力 | 空白で埋めて 1 字目を入れ、改行を上書きして次の行をつなげる（原版 `DelCharForOverwrite` の `bEol` → `Command_DELETE`）。2 字目からはつながった字を上書き。取り消しは 1 回（`EditorTextView.insertBeyondLineEnd`） |
| 6 | 制御文字の幅 | Windows（CI の charwidth-windows）で U+0001〜U+001F（TAB・LF・CR を除く）・U+007F〜U+009F の幅を測って字の幅の表に入れた：U+0001 は 13 px（全角 14 px ちょうどではないので、`MeasureWithCoreText` で半角の 13/7）、ほかの C0・DEL は半角、C1（U+0080〜U+009F）は幅 0（`windows-charwidth.ps1` → `CharWidthSamples/expected/msgothic-control.txt` → `make_table.py` → `MSGothicFullWidth.inc`、`EditorBridge.mm`） |
| 7 | 「矩形入力で選択範囲を削除」：上書きモードの幅 0 の矩形に入力して取り消し | 取り消すとキャレットは命令の前の位置（原版 `DeleteData` の矩形：先に `CMoveCaretOpe`）（`EditorTextView.indentBox`） |

## 測试

- `macos/app/Tests/Step101Tests.swift`（新增，14 项）：1（挿入モードの確定・普通の入力・上書きモードの確定・行末より右）、2（キーマクロの記録）、3（Char・CharIme・上書き・半分だけ）、4（改行の上書き・確定 2 字・既定の設定）、6（U+0001 の幅）、7（取り消しのキャレット）。
- `DefaultFontTests.testCellWidthsOfControlCharacters`（新增）：制御文字の桁が Windows で測った `msgothic-control.txt` と同じ。
- 对照：`compare100-mac` 和保存的 Windows 原版输出（`macos/tools/compare100/windows-reference/`）比较，结果见下。

## 对照结果

（CI の結果を待って書く）

## 这一步新增・修改的文件

- 新增：`macos/docs/phase5-step101.md`（本文件）、`macos/app/Tests/Step101Tests.swift`、`macos/app/Tests/CharWidthSamples/expected/msgothic-control.txt`
- 修改：`macos/app/Sources/EditorTextView.swift`・`KeyMacro.swift`・`MacroHost.swift`、`macos/app/Tests/DefaultFontTests.swift`、
  `macos/tools/charwidth/windows-charwidth.ps1`・`make_table.py`、`macos/bridge/src/MSGothicFullWidth.inc`・`EditorBridge.mm`、`.github/workflows/build-macos.yml`（charwidth-windows で `msgothic-control.txt` も比べる）
