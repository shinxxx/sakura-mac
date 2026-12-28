# 第 63 步：アウトプットウィンドウ・Grep/DIFF の命令・ファンクションキー・履歴の管理・プロファイル・コマンドライン引数

功能对照表的 10 项。菜单・快捷键・宏都通过 `CommandTable`（功能编号）调用同一个实现。

| 功能 | 功能编号 | 实现 |
| --- | --- | --- |
| アウトプットウィンドウ表示 | F_WIN_OUTPUT 31370 | `OutputWindow.swift` |
| マクロ用アウトプットウインドウに出力 | F_TRACEOUT 32802（宏） | `OutputWindow.swift`、`MacroHost.swift` |
| 検索(ボックス) | F_SEARCH_BOX 30908 | `EditorToolbar.swift`（ツールバーの検索ボックスにフォーカス） |
| Grep・Grep置換 | F_GREP 30911・F_GREP_REPLACE 30913（菜单・快捷键・宏） | `GrepRunner.swift` |
| DIFF差分表示 | F_DIFF 30977（菜单・快捷键・宏） | `DiffCommands.swift` |
| ファンクションキーの表示 | F_SHOWFUNCKEY 31101 | `FunctionKeyBar.swift`、`WindowBars.swift` |
| 履歴の管理 | F_FAVORITE 31113 | `FavoriteDialog.swift`、核心库 `api/History.cpp` |
| プロファイルマネージャ | F_PROFILEMGR 30191 | `ProfileManager.swift`、核心库 `api/History.cpp` |
| コマンドライン引数 | （非命令功能） | `CommandLineOptions.swift` |

汎用入力ダイアログ（原版 CDlgInput1・IDD_INPUT1）は `InputDialog.swift`（履歴の管理の追加・編集、プロファイルの新規作成・名前変更）。

## 做法

- アウトプットウィンドウ：App に 1 つ（原版 `m_hwndDebug`）。ないときに新しい窓口を作る。タイトル「アウトプット」、タイプは拡張子
  `output` のタイプ（原版 -DEBUGMODE は -TYPE=output 扱い）。閉じるときに保存を確認しない。保存・閉じて(無題)でふつうの窓口になる。
  Grep の結果は出さない。TraceOut は最後に足してカーソルを最後へ（原版 `MYWM_ADDSTRINGLEN_W`）。第 2 引数 0x01 は
  `ExpandParameter` で展開（2047 文字まで）、0x02 は改行を付けない。
- Grep（F_GREP）・Grep置換（F_GREP_REPLACE）：その窓口で最後に OK したダイアログの条件で実行する。マクロの `Grep`・`GrepReplace` は
  原版 CMacro と同じ引数（フラグ・文字コード）で、いつも新しい窓口。DIFF（F_DIFF）：メニューからはファイルが指定されないので
  原版と同じ「比較するファイルが見つかりません」。マクロの `Diff(ファイル, オプション)` は比べる。
- ファンクションキー：F1〜F12 のボタンに今の修飾キー（Shift・Ctrl・Alt）の機能の名前（原版 `CFuncKeyWnd`）。0.1 秒ごとに修飾キーを、
  0.3 秒ごとに使えるかを調べる。グループの数・位置（上・下）は共通設定『ウィンドウ』。
- 履歴の管理：9 種類のタブ（ファイル・フォルダー・除外・検索・置換・GREPファイル・GREPフォルダー・コマンド・カレントディレクトリ）。
  データは sakura.ini の履歴そのもの（核心库 `HistoryList` → 原版 `CRecent*`）。お気に入りのチェック、見出しで並べ替え、追加・編集
  （入力ダイアログ）、削除（すべて・お気に入り以外・存在しない項目は確認あり・選択項目）、右クリックのメニュー、Delete キー。
  ほかの窓口で履歴が変わったら手前に来たときに作り直してメッセージ（原版 `RefreshList`）。
- プロファイル：原版と同じく設定フォルダーの下の `プロファイル名/` に sakura.ini（履歴・最近使ったファイルなども）を置き、
  一覧とデフォルトは設定フォルダーの `sakura_prof.ini`（形式も原版と同じ）。マクロの `$<profile>` はプロファイル名。
- コマンドライン引数：原版 `CCommandLine` と同じ解析（大文字小文字を区別しない、`=` と `:`、値の `"`、値のないオプションは無視、
  `--`、`-@` の応答ファイル、`file:///`、相対パス）。全部の引数：-X・-Y・-VX・-VY・-SX・-SY・-WX・-WY・-CODE・-TYPE・-R・
  -NOWIN・-GREPMODE・-GREPDLG・-GKEY・-GREPR・-GFILE・-GFOLDER・-GOPT・-GCODE・-GROUP・-DEBUGMODE・-M・-MTYPE・-PROF・-PROFMGR・-@・--。

## 原版との違い（选择的推荐做法）

- アウトプットウィンドウは App の中の窓口（原版は別のエディタのプロセス）。
- 履歴の管理は一つだけ開くモードレスのパネル（原版はモーダル）。タブは NSSegmentedControl、全部のタブが見えるように最初の幅を広げる。
- プロファイル（Mac のやり方）：一つの App の中ではプロファイルは一つ。設定 > プロファイルマネージャで「起動」したとき、
  今と同じプロファイルなら新しい無題の窓口、違うプロファイルなら App をもう一つ起動する（`-PROF=名前`、`NSWorkspace` の
  createsNewApplicationInstance）。起動のとき：-PROFMGR か、デフォルトがない（デフォルト解除した）ときにマネージャを出す。
  「閉じる」で App を終える。デフォルトが (default) のときは出さない（原版は出す。一覧を作っていない人にダイアログが出ないように）。
  名前が長すぎて使えない（設定ファイルのパスが 259 文字を超える、フォルダーの名前が UTF-8 で 255 バイトを超える）ときは作らせない・使わせない。
  デフォルトがそうなっていたら起動のときにマネージャを出す（1.0.2。前は、デフォルトにすると起動のたびに App が終了した）。
  原版の言語の設定（szDllLanguage）は使わない（Mac 版はシステムの言語）。
- コマンドライン引数（Mac のやり方）：
  - App が引数を受け取るのは起動するときだけ（`open -a "Sakura Editor" --args -Y=10 file.txt`、`open -n` で別に起動、
    または App の中の実行ファイルを直接起動）。起動済みの App に後から引数は渡らない（macOS の決まり）。
  - 沙盒：引数で渡したファイルは、許可を覚えているフォルダー（Grep 等）か最近使ったファイルでないと開けない（ふつうのエラー）。
    `open -a "Sakura Editor" file.txt --args -Y=10` のように `open` で渡したファイルは許可があり、引数の指定（-X・-Y・-R・-CODE 等）も使う。
  - -WX・-WY は画面の左上から（原版と同じ向き）、-SX・-SY は窓口の大きさ（ポイント。原版と同じく指定の値から 1 引く）。
  - -NOWIN：窓口を開かずに起動（原版はタスクトレイだけ。Mac にはタスクトレイがない）。
  - -GROUP：起動のときにはまだほかの窓口がないので何もしない（原版はほかのエディタのグループに入る）。
  - -GOPT の U（標準出力）：Grep の結果を標準出力に書いて App を終える（原版と同じ）。
  - AppKit・XCTest が付ける「-NSxxx 値」「-Apple… 値」等の組は読み飛ばす。AppKit が引数をファイル名として開かないように
    `NSTreatUnknownArgumentsAsOpen` を NO にする（-X=1 等をファイル名とみなさない）。

## 测试

- Windows CI（`macro-windows`）：`Tests/MacroSamples/WindowsCompare63.js`（TraceOut の各フラグ・空・タブ・改行・日本語・絵文字・
  2047 文字の切り捨て・$<profile>）を本物の sakura.exe で実行し、アウトプットウィンドウを すべて選択・コピー（WM_COMMAND
  F_SELECTALL・F_COPY）してクリップボードの文字を `WindowsCompare63.txt` と比べる（`windows-macro.ps1 -OutputWindow`）。
- 核心库单元测试：`MacHistoryStep63Test`（種類ごとの扱い、お気に入り、削除、存在しない項目、1 列目の文字、sakura.ini に書く）、
  `MacProfileStep63Test`（プロファイルごとに別の sakura.ini、`$<profile>`、sakura_prof.ini の形式、起動のプロファイルの決め方、名前の確認・変更）。
- App 单元测试：`JSMacroTests.testWindowsCompare63`（Windows 版と同じ期待値）、`Step63Tests`（アウトプットウィンドウ、TraceOut のフラグ、
  命令の番号、DIFF・Grep の命令、ファンクションキーの並び・修飾キー・表示の切り替え、履歴の管理のタブ・削除・追加・編集・並べ替え・
  お気に入り・メッセージ、対話框の文字の切れ、プロファイルマネージャの新規作成・名前変更・削除・デフォルト・起動、
  コマンドライン引数の解析（原版 `test-ccommandline.cpp` と同じ場合）と適用）。`HelpTests`（ヘルプのある対話框 18）、`FeatureMatrixTests`。
- 界面测试（真的 App を引数付きで起動）：
  - `testStep63OutputWindowFromMacroArgument`（-M・-MTYPE・TraceOut）、`testStep63DebugModeArgument`（-DEBUGMODE）
  - `testStep63FunctionKeyBar`、`testStep63FavoriteDialog`（汎用入力ダイアログも）
  - `testStep63FileArguments`（ファイル名・-X・-Y・-VX・-VY・-R・-CODE・-TYPE・-WX・-WY・-SX・-SY）
  - `testStep63ResponseFileAndEndOfOptions`（-@・--）、`testStep63NoWindowArgument`（-NOWIN）
  - `testStep63GrepArguments`（-GREPMODE・-GREPDLG・-GKEY・-GREPR・-GFILE・-GFOLDER・-GOPT・-GCODE）
  - `testStep63Profiles`（-PROF：プロファイルごとに設定を分けて保存、-PROFMGR：新規作成・デフォルト設定にして起動）
  - 截图：`step63-*`
- 界面测试にしなかった引数と理由：
  - -GROUP：起動のときにほかの窓口がないので効果がない（解析は単体テスト）。
  - -GOPT=U：結果を標準出力に書いて App を終えるが、XCUITest は App の標準出力を読めない（解析は単体テスト）。
  - -TYPE：タイプは画面の色でしか見えないので、界面测试は截图で、値は単体テスト（`testCommandLineApplyToDocument`）で確かめる。
