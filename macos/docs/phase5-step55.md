# 第 55 步：上架前必须的 3 项和宏用的小命令

功能对照表里优先级「MVP」还没有移植的 3 项（名前を付けて保存〔宏用〕、オートスクロール、フォントサイズ設定），
和宏用的 12 个小命令・函数。做完后 MVP 全部已移植（150 项）。

| 功能 | 功能编号 | 宏的名字 | Mac 版 |
| --- | --- | --- | --- |
| 名前を付けて保存 | F_FILESAVEAS 30106 | FileSaveAs(路径, 文字コード, 改行コード) | 不出对话框，按参数保存 |
| オートスクロール | F_AUTOSCROLL 30384 | — | 中ボタン（点一下或拖动） |
| フォントサイズ設定 | F_SETFONTSIZE 31121 | SetFontSize(大小, 增减, 对象) | |
| 作業中ファイルの一時出力 | F_PUTFILE 32803 | PutFile(路径, 文字コード, 选项) | |
| キャレット位置にファイル挿入 | F_INSFILE 32804 | InsFile(路径, 文字コード, 选项) | |
| 開く2 | F_FILEOPEN2 32812 | FileOpen(路径, 文字コード, ビューモード, 默认名) | |
| 文字カウント方法 | F_SELECT_COUNT_MODE 31144 | SelectCountMode(方法) | 状态栏的选择范围信息 |
| 再描画 | F_REDRAW 31360 | ReDraw() | |
| 扩展名的类型 | F_ISCURTYPEEXT 40019・F_ISSAMETYPEEXT 40020 | IsCurTypeExt・IsSameTypeExt | |
| 字符串的宽度 | F_GETSTRWIDTH 40048・F_GETSTRLAYOUTLENGTH 40049・F_GETDEFAULTCHARLENGTH 40050 | GetStrWidth・GetStrLayoutLength・GetDefaultCharLength | |
| 行属性 | F_GETLINEATTRIBUTE 40054 | GetLineAttribute(行, 种类) | |
| SPACEの挿入 | F_CHGINSSPACE 40060 | ChangeInsertSpace(0/1) | |

## 做法

- 核心库（`macos/core/api/SakuraCore.cpp`）：`Document::PutFile`（原版 Command_PUTFILE：改行コード不转换、BOM 按文书、选择范围是 0 字节时不写文件）、
  `ReadFileForInsert`（Command_INSFILE 的读入：AutoDetect 用历史里的编码或文书的编码）、`GetLineAttributes`、`InsertSpace`・`SetInsertSpace`、
  `StrWidth`・`StrLayoutLength`（与原版 HandleFunction 相同的算法）、`SelectionInfoMessage`（原版 PrintSelectionInfoMsg）、
  `TypeIndexOfExtension`（GetDocumentTypeOfExt）、`FunctionForMouse`（キー割り当て的「中クリック」等）。测试 `macos/core/tests/test-mac-macro-step55.cpp`。
- App：`Sources/MacroFileCommands.swift`（宏的命令、文字カウント方法、再描画、フォントサイズ設定）、`Sources/AutoScroll.swift`（オートスクロール）、
  `Sources/MacroHost.swift`（宏的参数，与原版 CMacro::HandleCommand・HandleFunction 相同）。

### 与原版相同的细节

- FileSaveAs：路径是空时「保存ファイル名が指定されていません．」。文字コード改变时 BOM 用**改变前**的文字コード的默认（原版的写法）。
  改行コード 0 不转换、1 CRLF、2 LF、3 CR。保存前的检查・バックアップ・自動実行マクロ与普通的保存相同。
- PutFile：文字コード 99 是现在的文字コード，省略是 0（SJIS）。选项 0x01 只写选择范围。文书的文件名、更新标记不变。写不了时出原版的警告。
- InsFile：选择范围被替换，然后选上插入的部分。打不开时「file open error [路径]」。
- FileOpen：文字コード省略时自动识别。
- SetFontSize：大小是 1/10 点（10～720）。大小是 0 时按增减（+1・-1）用原版的倍率表（0.5 点单位）。
  对象 0 共通设定的字体、1 タイプ別設定的字体（タイプ別フォント打开）、2 一时（不保存）。
- SelectCountMode：0 文字数⇔バイト数 切换、1 文字数、2 バイト数（每个窗口，不保存）。0 以外的初始状态用共通设定「選択文字数をバイト単位で表示」。
  菜单的勾表示「バイト数」。选择范围信息（「6 chars (2 lines) selected.」「10 bytes (2 lines) selected.」「box selecting」「selecting」）出在状态栏的消息处（原版也只在有状态栏时出）。
- ChangeInsertSpace：只对 TAB インデント（TAB 键、宏 IndentTab）起作用。宏 Char(9) 总是 TAB 字符（原版 Command_WCHAR；Mac 版以前把 Char(9) 当作 TAB 键，改成与原版相同）。
- GetStrLayoutLength 的第 2 个参数（开始位置）是排版的单位（点），Windows 版是一字 7 点，与 Mac 版不同，比较宏里不比较。
- GetLineAttribute：行 0 是光标的行，负数・超出范围・种类 0～4 以外失败。
- オートスクロール（原版 OnMBUTTONDOWN・OnMBUTTONUP・OnMOUSEMOVE・AutoScrollOnTimer）：
  - 「中クリック」分配了オートスクロール（原版的默认）时：点一下开始、再点一下结束；按着拖动（超过 4 点）时放开就结束。
  - 0.2 秒一次，按离开始位置的距离滚动：(距离 / 8) 再向 0 靠近 1（例：80 点是 9 行，40 点是 4 行，16 点以内不动）。横向是桁。
  - 内容比画面小的方向不滚动，两个方向都不能滚动时不开始。
  - 光标（11 种）和开始位置的图标（3 种）用原版的文件（`src/main/resources/images/auto_scroll_*.cur`・`.bmp`，`Resources/AutoScroll/` 是链接）。
    .cur 是 Windows 的单色光标，`WindowsCursor` 读成图像。
  - 点左・右・サイドボタン、按键、执行别的命令、窗口失去焦点时结束。「中クリック」分配了别的功能时，放开中ボタン时执行那个功能。

### 和原版不同的地方（Mac 版的限制）

- 沙盒：PutFile・InsFile・FileSaveAs・FileOpen 只能读写用户允许过的文件。FileSaveAs 写不了时出保存对话框（位置・名字是指定的），
  FileOpen 读不了时在那个文件夹出打开对话框（原版路径不对时也出对话框）。PutFile・InsFile 与原版相同出警告。
- FileOpen 的第 3 个参数（ビューモード）和第 4 个参数（默认的文件名）、SetFontSize 的对象 1（タイプ別設定）：第 8 次全面测试以后与原版相同
  （以前 FileOpen 不用这两个参数，SetFontSize 的对象 1 只写设置、画面不变）。
  Mac 版的排版字体只能用整数点，0.5 点四舍五入。
- 中ボタン的光标：系统的光标换成原版的形状；开始位置的图标显示在编辑区上。

## 测试

- 核心库：`test-mac-macro-step55.cpp`。
- App 单元测试：`MacroStep55Tests`（各命令・函数、参数错误、オートスクロール的滚动量・光标・开始位置的图标・结束的条件、光标文件的读入）。
- 与 Windows 版比较：`Tests/MacroSamples/WindowsCompare55.js`。CI 的 `macro-windows` 用官方版 sakura.exe 执行，
  App 单元测试 `JSMacroTests.testWindowsCompare55` 在 Mac 上执行，都和 `WindowsCompare55.txt` 比较。
  写出的文件用 InsFile 的 Latin1 读回来，比较字节。
- 界面测试 `testAutoScrollMiddleButton`：XCUITest 不能按中ボタン，测试把操作写到测试专用的剪贴板（`jp.sakura-editor.uitesting.mouse`），
  App 做成中ボタン的事件交给编辑区（`UITesting.swift`。不发送系统事件，不需要辅助功能权限）。
  确认：向下拖动 80 点时每 0.2 秒 9 行、放开就停、点一下开始・向上 4 行・再点一下结束、按键结束。截图 `autoscroll-1-drag-down`・`autoscroll-2-click-up`。
