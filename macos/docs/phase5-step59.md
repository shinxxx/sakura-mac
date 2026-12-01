# 第 59 步：复制的各种方式・剪贴板格式的宏函数・文件操作

功能对照表的 16 项。菜单・快捷键・宏都通过 `CommandTable`（功能编号）调用同一个实现。

| 功能 | 功能编号 | 宏的名字 | 菜单 |
| --- | --- | --- | --- |
| 折り返し位置に改行をつけてコピー | F_COPY_ADDCRLF 30608 | CopyAddCRLF | 編集 |
| CRLF改行でコピー | F_COPY_CRLF 30603 | CopyCRLF | 編集 |
| 選択範囲内全行コピー・引用符付き・行番号付き | F_COPYLINES 30610・F_COPYLINESASPASSAGE 30611・F_COPYLINESWITHLINENUMBER 30612 | CopyLines・CopyLinesAsPassage・CopyLinesWithLineNumber | 編集 > 高度な操作 |
| 選択範囲内色付きHTMLコピー・行番号色付きHTMLコピー | F_COPY_COLOR_HTML 30613・F_COPY_COLOR_HTML_LINENUMBER 30614 | CopyColorHtml・CopyColorHtmlWithLineNumber | 編集 > 高度な操作 |
| このファイルのパス名とカーソル位置をコピー | F_COPYTAG 30621 | CopyTag | 編集 > 高度な操作 |
| キー割り当て一覧をコピー | F_CREATEKEYBINDLIST 30630 | CopyKeyBindList | ヘルプ |
| クリップボードの形式取得・指定形式で取得・指定形式で設定 | F_ISINCLUDECLIPBOARDFORMAT 40051・F_GETCLIPBOARDBYFORMAT 40052・F_SETCLIPBOARDBYFORMAT 40053 | IsIncludeClipboardFormat・GetClipboardByFormat・SetClipboardByFormat | （宏函数） |
| 同名のC/C++ヘッダー(ソース)を開く | F_OPEN_HfromtoC 30162 | OpenHfromtoC | 検索 |
| ブラウズ | F_BROWSE 30180 | Browse | ファイル |
| ファイルの場所を開く | F_OPEN_FOLDER_IN_EXPLORER 30196 | （原版也没有宏名） | ヘルプ > コマンド一覧（原版是标签的右键菜单） |
| 編集の全終了 | F_EXITALLEDITORS 30194 | ExitAllEditors | ファイル |

## 做法

- 复制的文字由核心库做，与原版相同的代码：`Document::GetCopyText`（原版 `CEditView::GetSelectedData`：折り返し位置の改行、改行コードの指定、
  引用符、行番号 `" %d:"` を行番号の幅＋1 に右寄せ）、`GetLayoutLineCopyText`（`CopyCurLine`：選択なしのコピー）、
  `GetAllLinesSelection`（`CopySelectedAllLines` の選択範囲：先頭行の頭から最後の行の次の行頭まで、`GetAdjustCursorPos`）、
  `GetColorHtml`（`Command_COPY_COLOR_HTML` を全部移植：色・太字・下線の `<span>`・`<b>`・`<u>`、`<pre>` の背景、行番号、矩形、
  検索文字列の色は画面と同じく検索マークを出しているとき）。原版の癖（普通の選択でも `TwoPointToRect` で左右を入れ替える、
  最後の改行の次の行の行番号は付けない、改行のない最後の行にも「折り返しに改行」で改行が付く）もそのまま。
  App（`CopyCommands.swift`）は選択・矩形選択・共通設定（折り返し行に改行を付けてコピー・選択なしでコピー・コピーしたら選択解除・
  ラインモード貼り付け・引用符）を渡して、剪贴板に入れる。全行コピーは選択を全行に広げる（矩形選択は解除）。
- キー割り当て一覧：原版 `CKeyBind::CreateKeyBindList` をそのまま（`#if defined(_WIN32)` を外した）。
- 色付きHTML：原版は Windows の「HTML Format」（CF_HTML）と文字（HTML の源码）。Mac 版は `public.html` に HTML 文書全体
  （`<meta charset="utf-8">`、原版の `<!--StartFragment -->`・`<!--EndFragment-->` の目印）、文字は原版と同じ HTML の源码。
  宏的 `GetClipboardByFormat("HTML Format", …)` は原版 `CClipboard::SetHtmlText` と同じバイト列（ヘッダーの数値も原版のまま）を作って返す
  （核心库 `CfHtmlFromFragment`・`FragmentFromCfHtml`）。
- 剪贴板格式（`ClipboardFormats.swift`）：原版の形式の名前（標準形式・数値・登録形式。大文字小文字を区別しない）を Mac の剪贴板の型に対応させる。

  | 原版的格式 | Mac | 字节（mode -1 以上） |
  | --- | --- | --- |
  | CF_UNICODETEXT (13) | 文字 | UTF-16LE＋NUL 2 字节（与 Windows 相同） |
  | CF_TEXT (1)・CF_OEMTEXT (7) | 文字 | Shift_JIS＋NUL（日文 Windows 从 CF_UNICODETEXT 自动生成的相同） |
  | SAKURAClipW | 文字 | 字数（int32）＋UTF-16LE＋NUL 2 字节（原版 SetText） |
  | HTML Format | public.html | 原版 SetHtmlText 的 CF_HTML |
  | CF_HDROP (15) | 文件的 URL | 只有 mode -2：路径（多个时每个后面换行，原版 GetText） |
  | MSDEVColumnSelect・MSDEVLineSelect 等 | Sakura 的矩形・行复制的标记 | 原样 |
  | 其他名字 | 含「.」时是那个 UTI，否则 `jp.sakura-editor.clipboard.名字（小写）` | 原样 |

  mode（-2 普通的文字、-1 字节、其他是编码。无效的编码自动识别）和终端 mode（-1 按编码、0 全部、1 strlen、2 wcslen、4 32 位）
  与原版 `GetClipboardByFormat`・`SetClipboardByFormat` 相同（核心库 `ClipboardEncode`・`Document::ClipboardDecode`）。
  SetClipboardByFormat 与原版相同不清空剪贴板，只加（替换）这个格式。
- 文件操作（`FileOperationCommands.swift`）：
  - 同名のC/C++ヘッダー(ソース)を開く：原版 `OPEN_ExtFromtoExt` と同じ拡張子の表と順番（ソース→ヘッダー c・cpp・cxx・cc・cp・c++ → h・hpp・hxx・hh・hp・h++、
    次にヘッダー→ソース。大文字小文字を区別しない）。開いていればその窓口を前に、開いていなければ同じ文字コードで開く。
    どちらもタグジャンプバックで戻れる（原版 PushTagJump）。沙盒で同じフォルダーを読めないときは、Grep と同じくフォルダーの許可を求める（書签で再起動後も残る）。
  - ブラウズ：既定のブラウザーでこのファイルを開く（功能对照表：改用系统默认浏览器打开）。
  - ファイルの場所を開く：访达でこのファイルを選んで表示。原版はタブの右クリックメニューにある。Mac 版のタブバーには右クリックメニューがまだないので、
    ヘルプ > コマンド一覧・キー割り当て・カスタムメニュー・ツールバーから使える。
  - 編集の全終了：全部の窓口を閉じる（変更のある文書は保存を問い合わせ、キャンセルでそこで止まる）。共通設定「[すべて閉じる]で他に編集用のウィンドウがあれば確認する」が
    オンで窓口が 2 つ以上なら原版の確認（STR_ERR_CSHAREDATA19）。

### 和原版不同的地方（选择的做法）

- 編集の全終了：原版は編集ウィンドウを全部閉じる（タスクトレイに常駐していればコントロールプロセスが残る）。Mac 版はタスクトレイに常駐しないので、
  最後の窓口を閉じたときと同じく App も終わる（功能对照表の「退出 App」のとおり）。保存の問い合わせでキャンセルすると、そこで止まる。
- 剪贴板格式：Windows は CF_UNICODETEXT と SAKURAClipW を別々に持てるが、Mac の文字は一つ。片方だけを SetClipboardByFormat すると、
  Windows ではもう片方が前の文字のまま残る（Mac 版は両方とも新しい文字）。CF_BITMAP 等 Mac に対応のない標準形式は「ない」（取得は空、設定は失敗）。
  原版の SetClipboardByFormat は引数 3 つでも 4 つ目を読む（不具合）。Mac 版は終端 mode の既定 -1。
- マクロの取り消し単位（以前からの違い）：Mac 版はマクロ全体を一つの取り消し単位にする（原版は命令ごと）。第 59 步で、マクロの中で編集した直後の
  IsPossibleUndo が 0 になっていたのを直した（開いているまとまりに編集があれば 1、IsPossibleRedo は 0。核心库 `HasOpenEdit`）。
- 全選択（以前からの違い）：原版の SelectAll はカーソルを動かさないが、Mac 版は末尾へ動かす。Windows との比較のマクロは
  GoFileTop・GoFileEnd_Sel で選ぶ。
- HTML：`public.html` には文書全体（文字コードの指定つき）を入れる。原版の CF_HTML のヘッダーの数値は実際の位置と合わない（原版のまま）ので、
  読むときは目印を先に探す。

## 测试

- 核心库：`test-mac-copy-step59.cpp`（折り返し・改行コードの指定・入力用の改行、引用符・行番号、選択なしの行、全行の選択範囲（行頭・矩形・最後の行・EOF）、
  コピーで文書と撤销・重做が変わらない、色付きHTML（文字・行番号の桁・矩形・C++ の色・検索文字列の色）、CF_HTML のバイト列、
  エンコード・デコードの各 mode と終端、キー割り当て一覧）。
- App 单元测试：`CopyCommandTests`（各命令の剪贴板の文字、選択の変化、共通設定、矩形、メニューの有効・無効、全部の命令で文書と撤销・重做が変わらない、
  public.html、C++ の色、パス名とカーソル位置、キー割り当て一覧、剪贴板格式の名前・取得・設定（バイト列）・ファイルの URL、
  同名のヘッダー・ソース（開く・開いている窓口へ・タグジャンプバックの記録・ビープ）、ブラウズ・ファイルの場所を開く（アプリ・访达の呼び出し）、
  編集の全終了（確認の有無・いいえで閉じない））。
- 界面测试：`testCopyCommandsFromMenu`（メニューから CRLF・折り返し・行番号付き・引用符付き・色付きHTML・キー割り当て一覧、文書は変わらない、無題で使えないメニュー）。
  沙盒界面测试 `testSandboxedFileOperations`（只在 `run-tests.sh`：開くパネルで開いた沙盒の外のソースで、パス名とカーソル位置をコピー、
  同名のヘッダーを開く（フォルダーの許可の対話框 → 許可 → ヘッダー → ソースの窓口へ → タグジャンプバック）、
  ブラウズ（`-SakuraUITestingBrowser com.apple.TextEdit`：ユーザーのブラウザーのタブに触らないようにテキストエディットで開く）、
  ファイルの場所を開く（访达にフォルダーの窓口。確かめたら閉じる）、編集の全終了（窓口が全部閉じて App も終わる））。
- 与 Windows 版比较：`Tests/MacroSamples/WindowsCompare59.js`（普通のコピー・折り返し位置に改行・CRLF を全体・途中・折り返し・矩形・選択なしで、
  改行コードの混ざった文書、全行コピー 3 種 × 7 つの選択、色付きHTML（テキスト・C++、全体・途中・矩形・行番号・折り返し）、HTML Format のバイト列、
  キー割り当て一覧（行数・ハッシュ・最初の行）、パス名とカーソル位置（無題・保存後・選択中）、剪贴板格式（形式の有無 13 種 × 5 つの状態、
  取得の各 mode・終端、設定の各文字コード・終端・失敗、HTML Format の設定）、コピーで撤销・重做が変わらない）。
  CI 的 `macro-windows` 用官方版 sakura.exe 执行，`JSMacroTests.testWindowsCompare59` 在 Mac 上执行，都和 `WindowsCompare59.txt` 比较。
  CF_TEXT・CF_OEMTEXT は Windows（CI は英語版）が ANSI・OEM コードページで作るので ASCII だけで比べる。
  同名のヘッダー・ブラウズ・ファイルの場所を開く・編集の全終了は窓口やほかのアプリを開くので、App 单元测试と界面测试で確かめる。
