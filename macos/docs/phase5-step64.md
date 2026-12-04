# 第 64 步：和 Windows 版全面对照的差异表

这一步只对照，不改功能代码。差异表的每一行写位置、原版（Windows）的行为、Mac 版的行为和分类。分类有三种：
**要修的问题**、**Mac 上故意不同**、**做不到**。另外把确认一致的大块也列出来，方便知道哪些已经比过。

同样内容的 CSV：[phase5-step64-diff.csv](phase5-step64-diff.csv)（可以用 Numbers・Excel 打开）。

## 怎么对照的

- 原版：官方发布的 **sakura.exe v2.4.3**（`sakura-tag-v2.4.3-build2916-fe1a4a281-Win32-Release-Exe.zip`），在 GitHub 的 Windows CI 上真的启动，
  用 `macos/tools/compare64/windows-dump.ps1` 把菜单、工具栏、每个对话框和设置页的控件（文字・位置・可用・勾选・选择・Tab 顺序）、
  截图、第一次启动后的 sakura.ini 导出来，并运行三个对照宏（`WindowsCompare64A/B/F.js`）。
- Mac 版：同一个 CI 里用 XCTest（`Step64DumpTests`）导出同样的东西，运行同样的宏。
- 比较：`macos/tools/compare64/` 下的 `compare_ini.py`・`compare_menu.py`・`compare_dialog.py`（和 `sakura_rc.rc` 的模板位置比）・
  `compare_macro.py`，再加上 55 组截图并排逐张看。
- 宏 A：光标・选择・滚动・页面移动（8 个起点 × 18 种命令，画面行数两边都调成 27 行）。
- 宏 B：检索・书签・Diff・撤销单位・输入换行码・折行・TAB 宽・矩形插入・缩进・MessageBox・InputBox 等。
- 宏 F：18 种测试文件（各种编码・换行・BOM）自动识别打开后保存，3 个文件 × 9 种编码 × 3 种换行另存，编辑后保存，指定编码打开・重新打开。
  保存出来的文件两边逐字节比较。
- 469 项功能表：每一项查了用哪种方式比过（宏・对话框・菜单状态），没能比较行为的列在最后。
- 18 项「不移植」逐项重新确认了理由。

## 结果概要

| 分类 | 项数 |
| --- | --- |
| 要修的问题 | 50 |
| Mac 上故意不同 | 29 |
| 做不到 | 10 |
| 确认一致的大块 | 13 |

要修的问题里比较大的是：没有标尺、宏的撤销单位、宏 FileOpen 开到新窗口、指定编码打开时不问上次的编码、
宏里的布局列单位（原版用内部单位，要不要照搬需要你定），其余多是对话框的灰色状态・访问键・小的外观差异和光标移动的边角情况。

## shin 的决定（2026-12-04）

- **Mac 上故意不同（29 项）**：先不改。
- **做不到（10 项）**：
  - 第 1〜7 项从默认菜单和设置画面里藏起来，命令编号保留，导入 Windows 版设置和运行原版的宏不会出错。
    - SQL*Plus、外部コマンド実行、外部ヘルプ・外部HTMLヘルプ：从默认主菜单里拿掉（宏的 ExecCommand 等保留）。
    - コマンドプロンプト・PowerShell を開く：从标签的右键菜单里拿掉。
    - 外部ヘルプ的设置栏、ファイルの排他制御的设置：藏起来。
    - 插件：通用设置的「プラグイン」整页删掉。
    - VBScript・PPA 宏：保留现在的提示（界面上没有可删的）。
  - 第 8〜10 项（主菜单和右键菜单的访问键、CreateMenu 的「B」）是 macOS 菜单的限制，保持现状。
  - 「藏起来」排进之后修 50 项「要修的问题」的步骤里一起做。
- **要修的问题（50 项）**：之后按步骤修。宏的列单位（第 2 项）要不要照搬原版的内部单位，修到那一项时再定。

## 要修的问题（50 项）

| # | 区域 | 位置 | 原版（Windows v2.4.3） | Mac 版 | 依据 |
| --- | --- | --- | --- | --- | --- |
| 1 | 编辑画面 | 标尺（列刻度。类型设置的颜色「ルーラー」默认显示） | 文本上方显示列刻度，并标出光标所在列 | 没有标尺（绘制和设置都没做） | 截图·像素 |
| 2 | 宏/光标 | GetSelectColmFrom・GetSelectColmTo・LineColumnToIndex・LineIndexToColumn・MoveCursorLayout 的列 | 2.4.3 用布局的内部单位传列（这台 CI 上 1 列 = 7，例：第 9 列 → 57），是原版本身的做法 | 用字符列（第 9 列 → 9）。原版的宏原样拿来跑，值会不一样（是否照搬原版的单位，需要你定） | 宏 A |
| 3 | 宏 | JScript 用 try/catch 接到 E_FAIL 时的 e.message | 空字符串 | 「エラーを特定できません」 | 宏 A·B |
| 4 | 宏 | ChangeTabWidth（F_CHGTABWIDTH 40006） | 临时改 TAB 宽并返回原来的值 | 没有作为函数实现，报「エラーを特定できません」后停止 | 宏 A·B |
| 5 | 光标 | GoLineTop・GoLineEnd 的参数 4（边选择边移动） | 做出选择范围再移动 | 不选择，只移动 | 宏 A |
| 6 | 光标 | GoLineTop 的参数 1・9（按换行单位）从 TAB 开头的行中间执行 | 到第 1 列 | 到第 2 列（空白之后） | 宏 A |
| 7 | 光标 | BeginSelect・BeginBoxSelect 之后马上 IsTextSelected | 1（矩形是 2），范围为空 | 0（没有选择） | 宏 A |
| 8 | 光标 | 选择中按 Up・Down（取消选择并移动） | 到选择起点那一侧的列（151:4・152:4） | 保持现在光标的列（151:11・152:11） | 宏 A |
| 9 | 光标 | 矩形选择时越过行尾上下移动（Up_BoxSel・Down_BoxSel，Down2_BoxSel 两次） | 可以到行尾再往右 1 列（第 42 列） | 停在行尾（第 41 列） | 宏 A |
| 10 | 光标 | 折行的第 2 段上 Left・WordLeft（154 行 50 列） | 到 154 行的第 1 列 | 到 153 行第 41 列 | 宏 A |
| 11 | 光标 | 从行尾右边（152 行 100 列）GoNextParagraph・GoPrevParagraph | 接近原来列的位置（155:29・148:41） | 行首附近（155:2・148:4） | 宏 A |
| 12 | 光标 | 矩形选择从全角字符中间开始（box.zenkaku） | 按全角字符的一半处理，选择位置和文字与 Mac 不同 | — | 宏 A |
| 13 | 滚动 | F_WndScrollDown（文本向下滚 1 行） | 光标移到仍在画面内的位置（149:41） | 光标移动得很远（89:40） | 宏 A |
| 14 | 撤销 | 宏里的撤销单位（AddRefUndoBuffer/SetUndoBuffer/CommitUndoBuffer） | 宏里的每个命令各是一个撤销单位。撤销 3 次：base1234→base123→base12→base，重做回到 base12 | 整个宏（连宏前半段的输入）是一个单位。撤销 1 次就变成空，重做回到 base1234（光标 1:1） | 宏 B |
| 15 | 编辑 | ChgmodEOL(5/6/7/0/9) 之后按 Enter | 5=NEL、6=LS、7=PS 可以设为输入换行码（GetLineCode=3/4/5）；0/9 保持之前的设置 | 5〜9 被忽略，多插入一个 CR，GetLineCode=1 | 宏 B |
| 16 | 编辑 | InsBoxText（矩形粘贴） | 在光标位置按矩形插入，行不够就加行，短行用空格补齐 | 什么也没插入 | 宏 B |
| 17 | 编辑 | 全选后 UnindentTab 的选择范围 | 1:1〜5:1（到最后一行下一行的行首） | 1:1〜4:3（到最后一行的行尾） | 宏 B |
| 18 | 文件 | 宏里 FileClose 之后 FileOpen（窗口是无标题且未修改） | 在同一个窗口读入，宏接着对这个文件操作（CDocFileOperation::FileLoad 的 IsAcceptLoad） | 在新窗口异步打开，宏还在原来的无标题窗口上继续，后面的 GetLineStr・FileSaveAs 都对空文档操作（另存的文件是 0 字节） | 宏 F |
| 19 | 文件 | 指定字符编码打开（FileOpen 的第 2 个参数、FileReopen*） | 和上次的编码不同时问「前回は別の文字コード X で開かれています。前回と同じ文字コードを使いますか？」（通用设置 > 文件「前回と異なる文字コードのとき問い合わせを行う」打开时） | 不问，直接用指定的编码打开（这个设置在 Mac 上也是打开的） | 宏 F |
| 20 | 文件 | 会丢字的保存（SJIS・JIS・EUC・Latin1） | 保存前只问一次「…一部の文字情報が失われます。保存処理を続行しますか？」 | 问过之后，保存完又提示一次「一部の文字情報が、セーブ時の変換により失われました」 | 宏 F |
| 21 | 文件 | 用「閉じて開く」同样的方式在同一窗口读入的文件，再「上書き保存」 | 直接覆盖保存 | 出现 macOS 的「文稿“noeol.txt”已被移动」确认（在英文 macOS 的 CI 上看到） | 宏 F |
| 22 | IME | 有选择范围时开始输入日文 | 选择范围保留到确定，用确定的文字替换（一次撤销就恢复）；按 Esc 取消转换时选择范围不变 | 开始转换时就删掉选择范围；按 Esc 取消后选中的文字已经没了 | 源码对照 |
| 23 | 菜单 | 随状态改名的项目：工具栏・功能键・标签栏・状态栏・小地图的显示（31100〜31104） | 「表示中のツールバーを隠す」／「ツールバーを表示」这样随状态改名 | 总是「ツールバーの表示／非表示」，显示时打勾 | 菜单导出 |
| 24 | 菜单 | 设置 > 折り返し桁数（F_WRAPWINDOWWIDTH） | 显示「折り返し桁数: 99 桁（右端）」这样的现在列数和切换目标；不折行时是灰色空白 | 总是「折り返し桁数」 | 菜单导出 |
| 25 | 菜单 | 设置 > キーワードヘルプ自動表示（F_TOGGLE_KEY_SEARCH） | 随状态显示「キーワードヘルプ自動表示する／しない」 | 总是「キーワードヘルプ自動表示」 | 菜单导出 |
| 26 | 菜单 | 検索開始位置へ戻る（F_JUMP_SRCHSTARTPOS）的灰色 | 没有检索开始位置时是灰色 | 总能用 | 菜单导出 |
| 27 | 菜单 | ツール > キーマクロの保存（F_SAVEKEYMACRO）的灰色 | 没有记录的键盘宏时是灰色（IsSaveOk） | 总能用 | 菜单导出 |
| 28 | 菜单 | ツール > 登録済みマクロ 的灰色 | 没有登记宏时子菜单是灰色 | 不变灰 | 菜单导出 |
| 29 | 提示文字 | 宏的 MessageBox（MB_YESNOCANCEL / MB_ABORTRETRYIGNORE / MB_RETRYCANCEL） | Windows 的这些按钮组合 | JSMacro 的 popup 支持；MacroHost.messageBox 只支持 MB_OK / OKCANCEL / YESNO | 源码对照 |
| 30 | 提示文字 | 通用设置 > 編集 >「参照」按钮选文件夹时的标题 | 「ファイルダイアログの指定フォルダーの選択」 | 「フォルダーを選んでください」 | 源码对照 |
| 31 | 对话框 | 検索・置換・指定行へジャンプ・文字コードの指定・バージョン情報 的控件文字 | 「単語単位で探す(&W)」这样带访问键 | 「単語単位で探す」没有访问键文字（其他对话框和设置页都显示「(W)」） | 控件导出·截图 |
| 32 | 对话框 | タグジャンプ一覧（キーワード指定）的「キーワード」 | 「キーワード」（没有访问键） | 「キーワード(K)」 | 控件导出·截图 |
| 33 | 对话框 | 指定行へジャンプ > 行番号・PL/SQL「行目」的上下按钮 | 输入框右边有上下按钮 | 没有上下按钮 | 截图 |
| 34 | 对话框 | 指定行へジャンプ > PL/SQL 的 3 个标签 | 不处理 PL/SQL 时是灰色 | 总是可用 | 控件导出·截图 |
| 35 | 对话框 | ウィンドウの位置と大きさ（通用设置 > ウィンドウ > 位置と大きさの設定） | X 坐标「-0」，宽・高是现在窗口的大小（768・519），上下按钮可用 | X 坐标和宽显示 -2147483648（未设定的值原样显示），高 0，上下按钮不可用 | 控件导出·截图 |
| 36 | 对话框 | DIFF差分表示 > 打开的文件列表 | 选「外部ファイルを指定」时是灰色 | 可用 | 控件导出 |
| 37 | 对话框 | ファイルツリー >「コピー」按钮 | 什么都没选时是灰色 | 可用 | 控件导出·截图 |
| 38 | 对话框 | ファイルツリー > 最上层文件夹的名字 | 显示整个路径 | 在列表宽度处被截断（右边还有空也截断） | 截图 |
| 39 | 对话框 | アウトライン（ブックマーク一覧・ファイルツリー）的「順序」下拉框 | 空（只有大纲时才有项目） | 有 4 个项目 | 控件导出 |
| 40 | 对话框 | プロファイルマネージャー > 默认配置的标记和「デフォルト解除」 | 「(default)*」带 *，「デフォルト解除」可用 | 没有 *，「デフォルト解除」不可用 | 控件导出·截图 |
| 41 | 对话框 | 履歴とお気に入りの管理 > フォルダー・GREPファイル 标签 | 打开过的文件的文件夹、「*.*」各有 1 条 | 0 条（主菜单的「最近使ったフォルダー」里有） | 控件导出 |
| 42 | 对话框 | Grep・Grep置換 的对象文件・除外下拉框 | 默认值只在输入框里（历史列表是空的） | 默认值也进了列表（1 条） | 控件导出 |
| 43 | 设置 | 通用设置 > マクロ >「File」下拉框 | 只列宏文件夹里的宏文件（*.js 等） | 列出文件夹里所有文件（bookmarks.plist・sakura.ini 也出现） | 控件导出 |
| 44 | 设置 | 通用设置 > ウィンドウ > ファンクションキー「グループボタン数」的上下按钮 | 可用 | 灰色 | 控件导出·截图 |
| 45 | 设置 | 通用设置 > ファイル > 自動保存的「分ごと」・拖放的「個までとする」文字位置 | 模板的位置 | 向右偏 6〜8 个对话框单位 | 控件导出 |
| 46 | 设置 | 通用设置 > 強調キーワード > 关键字列表 | 分成多列显示（横向滚动） | 只有 1 列（纵向滚动） | 截图 |
| 47 | 设置 | 类型设置 > カラー > 色指定 列表 | 每行有文字色和背景色 2 个色块 | 只有文字色的色块 | 截图 |
| 48 | 设置 | 类型设置 > カラー > 行コメント的位置（3 个列指定・标签・上下按钮） | C/C++ 时可用 | 灰色 | 控件导出·截图 |
| 49 | 设置 | 类型设置 > キーワードヘルプ > 辞書ファイル一覧 的框和列表 | 「キーワードヘルプ機能を使う」关闭时是灰色 | 关闭时也可用 | 控件导出·截图 |
| 50 | 设置 | 类型设置 > ウィンドウ > 行番号的「桁数」输入框 | 宽 31 | 宽 22 | 控件导出 |

## Mac 上故意不同（29 项）

| # | 区域 | 位置 | 原版（Windows v2.4.3） | Mac 版 | 依据 |
| --- | --- | --- | --- | --- | --- |
| 51 | 提示文字 | ツール > 名前を指定してマクロ実行 的选文件面板标题 | 「名前を指定してマクロ実行...」（和菜单名一样） | 「名前を指定してマクロ実行」（末尾没有 ...，macOS 面板标题的习惯） | 源码对照 |
| 52 | 提示文字 | 保存时会丢字的确认 | 一个消息框里显示全文（用 \r\n 分行） | 分成 NSAlert 的标题和正文，文字相同 | 源码对照 |
| 53 | 提示文字 | 大纲・文件树的右键菜单 | 「更新(&U)」这样访问键带下划线 | 「更新(U)」用括号文字显示（Mac 菜单不能画下划线） | 源码对照 |
| 54 | 提示文字 | Mac 版专用的文字（App 菜单、文件夹访问许可、导入设置、许可证信息、帮助窗口等约 60 条） | 没有 | 有 | 源码对照 |
| 55 | 不移植 | F_TAGS_MAKE（タグファイルの作成） | 调用 ctags.exe 做标签文件 | 没有（ctags 是 GPL，不随 App 附带，2026-11-26 决定） | 重新确认 |
| 56 | 不移植 | タスクトレイ常驻进程 | 控制进程常驻托盘 | 没有（Mac 版是一个进程，没有托盘） | 重新确认 |
| 57 | 不移植 | Python 宏 | 用 Python DLL 运行 | 没有（项目负责人的决定） | 重新确认 |
| 58 | 菜单 | 快捷键的显示 | Ctrl+N 这样的 Windows 键，也显示 Del・Home・Tab 等不带修饰键的键 | 显示 ⌘ 键（Mac 键位方案），不显示不带修饰键的键和 Mac 方案里没分配的键（70 项） | 菜单导出 |
| 59 | 菜单 | App 菜单（Sakura Editor for Mac）、设置 > Windows のキー割り当てを使う・Windows 版の設定をインポート、ウィンドウ > しまう | 没有 | 有（macOS 的规矩、Mac 版的功能） | 菜单导出 |
| 60 | 菜单 | ツール > カスタムメニュー（29004） | 默认菜单里没有 | 有（为了在 Mac 上打开右键菜单・自定义菜单，第 62 步） | 菜单导出 |
| 61 | 菜单 | ウィンドウ > ウィンドウ一覧（29001） | 用「1 sample.cpp」的形式列出窗口 | 由 macOS 在窗口菜单最后列出 | 菜单导出 |
| 62 | 菜单 | 外部コマンド実行・SQL*Plus・外部ヘルプ・タグファイルの作成 | 可用 | 菜单里有，但是灰色（不移植） | 菜单导出 |
| 63 | 右键菜单 | 快捷键的名字 | 「\tCtrl+X」 | 和主菜单一样显示 ⌘ 快捷键 | 第 62 步 CI |
| 64 | 右键菜单 | Mac 标准标签（不显示 Sakura 标签栏时）的右键 | （没有这种情况） | macOS 的标签菜单 | 第 62 步 CI |
| 65 | IME | 转换中文字的显示 | IME 的组字窗口盖在光标位置上（后面的字不动） | 未确定的字插在正文里显示（后面的字右移，macOS 标准） | 源码对照 |
| 66 | 编辑画面 | 滚动条 | 总是显示（纵・横） | macOS 的覆盖式滚动条（滚动时才显示） | 截图 |
| 67 | sakura.ini | [Common] khlf・lfTabFont・khlfFaceName・lfTabFaceName（关键字帮助・标签的字体） | Segoe UI、CHARSET 1・品质 5 | Hiragino Sans、CHARSET 128・品质 0 | ini 对照 |
| 68 | sakura.ini | [Folders] szIMPORTFOLDER・szMACROFOLDER | sakura.exe 所在文件夹 | ~/Library/Application Support/sakura/（沙盒里） | ini 对照 |
| 69 | sakura.ini | [Common] bGrepExceptFileRegexp、[Other] vStructureVersion | 2.4.3（结构版本 182）没有 | Mac 版基于更新的原版（结构版本 183），多 1 个键 | ini 对照 |
| 70 | 设置 | 通用设置 > 全般 > タスクトレイ（使う・常駐・ショートカットキー）、画面キャッシュ | 可用 | 灰色（Mac 没有托盘和画面缓存） | 控件导出·截图 |
| 71 | 设置 | 通用设置 > ウィンドウ > 言語、編集 > Vistaスタイル、ファイル > 排他制御、検索 > 正規表現ライブラリ、支援 > 外部ヘルプ・HTMLヘルプ・Migemo DLL、マクロ > Python、プラグイン整页 | 可用 | 灰色（Mac 版没有或内置的功能） | 控件导出·截图 |
| 72 | 设置 | 通用设置 > ウィンドウ >「メニューバー表示」、Grep > 除外ファイルの「正規表現」 | 没有 | 有（Mac 版窗口的菜单栏、新版原版的功能） | 控件导出·截图 |
| 73 | 设置 | 类型设置 > 支援 > 入力補完的种类 | 可用（选插件的补全） | 灰色（没有插件） | 控件导出·截图 |
| 74 | 设置 | タイプ別設定一覧 >「右クリックメニューに追加」（关联） | 可用 | 灰色（没有资源管理器的关联） | 控件导出·截图 |
| 75 | 对话框 | バージョン情報 | 版本・GitHash・Source URL・Build URL・GitHub URL | Mac 版的版本・macOS 版本・架构・「ライセンス情報…」。没有 URL 行（不是官方版） | 截图 |
| 76 | 对话框 | 印刷ページ設定 > 字体 | Windows 的字体列表 | Mac 的字体列表 | 截图 |
| 77 | 对话框 | 文字コードの指定 等的按钮顺序 | OK 在上／左 | 取消在左、OK 在右（macOS 的顺序） | 截图 |
| 78 | 宏 | ExpandParameter($A) | 「サクラエディタ32bit」（32 位版） | 「サクラエディタ」 | 宏 B |
| 79 | 宏 | Diff（DiffNext/DiffPrev 的移动） | CI 用的官方 zip 里没有 DIFF.EXE，报「差分コマンド実行は失敗しました」，无法对照 | 用内置的差分，2・4・5 行加标记并移动 | 宏 B（Windows 侧未能确认） |

## 做不到（10 项）

| # | 区域 | 位置 | 原版（Windows v2.4.3） | Mac 版 | 依据 |
| --- | --- | --- | --- | --- | --- |
| 80 | 不移植 | F_ACTIVATE_SQLPLUS / F_PLSQL_COMPILE_ON_SQLPLUS | 向 SQL*Plus 窗口发消息 | 没有（前提是 Windows 的 SQL*Plus 窗口消息） | 重新确认 |
| 81 | 不移植 | F_OPEN_COMMAND_PROMPT(_AS_ADMIN) / F_OPEN_POWERSHELL(_AS_ADMIN) | 打开命令提示符・PowerShell | 没有（Windows 专用；App Store 沙盒里不能启动终端） | 重新确认 |
| 82 | 不移植 | F_EXECMD_DIALOG / F_EXECMD（外部コマンド実行） | 运行外部命令 | 没有（沙盒里不能运行任意外部程序） | 重新确认 |
| 83 | 不移植 | F_EXTHELP1 / F_EXTHTMLHELP | 打开外部帮助（.hlp / .chm） | 没有（Windows HTML Help 专用；Mac 版帮助是内置 HTML） | 重新确认 |
| 84 | 不移植 | 文件的排他控制 | 用共享模式禁止其他进程写入 | 不加锁（macOS 没有同样的共享模式） | 重新确认 |
| 85 | 不移植 | VBScript 宏 / PPA 宏 | 用 WSH・PPA.DLL 运行 | 没有（前提是 Windows 的脚本宿主・DLL） | 重新确认 |
| 86 | 不移植 | 插件（DLL / WSH） | DLL・WSH 插件 | 没有（沙盒里不能用 DLL・WSH） | 重新确认 |
| 87 | 菜单 | 访问键（ファイル(&F) 等） | 带下划线的访问键 | 菜单名不显示访问键（macOS 菜单没有访问键） | 菜单导出 |
| 88 | 右键菜单 | 菜单的访问键 | 按 (T) 选中该项 | 显示 (T) 但按了选不中；输入首字母会跳到该项（macOS 标准） | 第 62 步 CI |
| 89 | 右键菜单 | 宏 CreateMenu 的「B」（换列） | 菜单分成多列 | Mac 菜单没有列，保持 1 列 | 第 62 步 CI |

## 一致（13 项）

| # | 区域 | 位置 | 原版（Windows v2.4.3） | Mac 版 | 依据 |
| --- | --- | --- | --- | --- | --- |
| 90 | 不移植 | F_TAGJUMP_LIST | HandleCommand 里没有处理（原版里作为命令也什么都不做；列表从ダイレクトタグジャンプ打开） | 一样（从ダイレクトタグジャンプ打开） | 重新确认 |
| 91 | IME | 覆盖模式下 IME 确定 | 覆盖模式时 WM_IME_CHAR → F_IME_CHAR 一个字一个字覆盖 | 确定的文字一个字一个字覆盖 | 源码对照 |
| 92 | 右键菜单 | 右键菜单・标签菜单・自定义菜单 | 项目・分隔线・灰色・打勾・子菜单 | 一样（CI 的 contextmenu-windows 每次都对照） | 第 62 步 CI |
| 93 | sakura.ini | 默认值（4129 行逐键对照：键分配・主菜单・类型设置・颜色・关键字） | 第一次启动后退出时的 sakura.ini | 除上面「故意不同」的 3 种外全部一样 | ini 对照 |
| 94 | 菜单 | 主菜单整体（打开 sample.cpp 的状态，670 行逐项对照） | 项目・顺序・分隔线・子菜单 | 除 App 菜单等以外，项目・顺序・分隔线・子菜单一样 | 菜单导出 |
| 95 | 编辑画面 | 工具栏 | 19 个按钮・分隔位置・「開く」的下拉 | 同样的按钮・顺序・分隔（分隔线换成间距） | 截图 |
| 96 | 编辑画面 | 行号・光标行下划线・[EOF]・换行符号的颜色和位置 | — | 按像素对照颜色一样（背景 #FFFBF0、下划线 #0000FF） | 截图·像素 |
| 97 | 光标 | Up・Down・Right・WordRight・GoLineTop・GoLineEnd・GoFileTop・GoFileEnd・Up2・Down2・移动历史・GoModifyLine*・矩形选择的组合（8 个起点 × 18 种） | — | 186 项一样 | 宏 A |
| 98 | 宏 | SearchNext・书签・引用符复制・插入/覆盖・MessageBox 种类・ChangeWrapColm・WrapWindowWidth 等 79 项 | — | 一样 | 宏 B |
| 99 | 对话框 | 所有对话框・通用设置 18 页・类型设置 6 页（约 1,400 个控件） | 每个控件的文字・勾选・选择・可用・显示・Tab 顺序 | 勾选的初始状态全部一样；差异只有上面列出的项目 | 控件导出·截图 |
| 100 | 文件 | 文件读写的字节（18 种文件自动识别打开后保存；3 个文件 × 9 种编码 × 3 种换行另存；编辑后保存） | — | 55 个文件逐字节完全一样 | 宏 F |
| 101 | 文件 | 自动识别读到的文字和行数（18 种文件：SJIS・JIS・EUC・UTF-16LE/BE・UTF-8（有无 BOM）・CESU-8・UTF-7・Latin1・混合换行・无换行・空文件・只有 BOM） | — | 一样 | 宏 F |
| 102 | 文件 | 换行混在时的确认「改行コードが混在しています。現在の入力改行コード CRLF に統一しますか？」 | 保存时问 | 同样地问 | 宏 F |

## 没能对照或要注意的地方

- **原版自己的问题**：v2.4.3 把 UTF-8 文件用 FileReopenUTF7 重新打开时会卡住（窗口消失，宏不再往下走），所以这一项从对照里拿掉了。
- **Diff**：CI 用的官方 zip 不带 DIFF.EXE，Windows 侧的 DiffNext/DiffPrev 没能比较（第 63 步已用源码对过）。
- **对照测试本身的做法**：Mac 的宏 FileOpen 会开到新窗口（上面的要修问题），为了比较文件字节，测试里让宏 FileOpen 和原版一样在同一窗口读入（用和「閉じて開く」相同的代码）。
- **截图**：Mac 的对话框截图是窗口不在前台时的样子（勾选框・按钮颜色偏淡），这一点不算差异。大纲・文件树导出时为了读出所有节点会全部展开。
- **469 项功能表的覆盖**：247 项用宏比了行为，27 项用对话框比了，下面这些只比了菜单里的有无・灰色・名字（或者属于窗口操作・设置页直达等宏看不到结果的命令），本步没有逐项比较行为。
  其中很多在第 55〜63 步各自的 Windows 对照里比过；26 项「非命令功能」由上面的文件读写・sakura.ini・界面对照覆盖。

<details><summary>本步没有逐项比较行为的命令（159 项）</summary>

  - F_FILENEW（新規作成）
  - F_FILESAVEAS_DIALOG（名前を付けて保存）
  - F_FILECLOSE_OPEN（閉じて開く）
  - F_FILEOPEN_DROPDOWN（開く(ドロップダウン)）
  - F_FILESAVECLOSE（保存して閉じる）
  - F_FILENEW_NEWWINDOW（新規作成（新しいウインドウで開く））
  - F_FILESAVEALL（すべて上書き保存）
  - F_FILESAVE_QUIET（上書き保存(限定動作)）
  - F_PRINT（印刷）
  - F_OPEN_HfromtoC（同名のC/C++ヘッダー(ソース)を開く）
  - F_BROWSE（ブラウズ）
  - F_VIEWMODE（ビューモード）
  - F_EXITALLEDITORS（編集の全終了）
  - F_EXITALL（サクラエディタの全終了）
  - F_OPEN_FOLDER_IN_EXPLORER（ファイルの場所を開く）
  - F_IME_CHAR（全角文字入力）
  - F_RECONVERT（再変換）
  - F_1PageUp（１ページアップ）
  - F_1PageDown（１ページダウン）
  - F_AUTOSCROLL（オートスクロール）
  - F_1PageUp_Sel（(範囲選択)１ページアップ）
  - F_1PageDown_Sel（(範囲選択)１ページダウン）
  - F_1PageUp_BOX（(矩形選択)１ページアップ）
  - F_1PageDown_BOX（(矩形選択)１ページダウン）
  - F_COPYPATH（このファイルのパス名をクリップボードにコピー）
  - F_COPYFNAME（このファイル名をクリップボードにコピー）
  - F_COPYDIRPATH（このファイルのフォルダー名をクリップボードにコピー）
  - F_INS_FILE_USED_RECENTLY（最近使ったファイル挿入）
  - F_INS_FOLDER_USED_RECENTLY（最近使ったフォルダー挿入）
  - F_BASE64DECODE（Base64デコードして保存）
  - F_UUDECODE（uudecodeして保存）
  - F_SEARCH_BOX（検索(ボックス)）
  - F_GREP（Grep）
  - F_GREP_REPLACE（Grep置換）
  - F_OUTLINE_TOGGLE（アウトライン解析(toggle)）
  - F_TAGJUMPBACK（タグジャンプバック）
  - F_DIRECT_TAGJUMP（ダイレクトタグジャンプ）
  - F_TAGJUMP_CLOSE（閉じてタグジャンプ(元ウィンドウclose)）
  - F_ISEARCH_NEXT（前方インクリメンタルサーチ）
  - F_ISEARCH_PREV（後方インクリメンタルサーチ）
  - F_ISEARCH_REGEXP_NEXT（前方正規表現インクリメンタルサーチ）
  - F_ISEARCH_REGEXP_PREV（後方正規表現インクリメンタルサーチ）
  - F_ISEARCH_MIGEMO_NEXT（前方MIGEMOインクリメンタルサーチ）
  - F_ISEARCH_MIGEMO_PREV（後方MIGEMOインクリメンタルサーチ）
  - F_FUNCLIST_NEXT（次の関数リストマークへ）
  - F_FUNCLIST_PREV（前の関数リストマークへ）
  - F_CHGMOD_EOL_CRLF（入力改行コード指定(CRLF)）
  - F_CHGMOD_EOL_LF（入力改行コード指定(LF)）
  - F_CHGMOD_EOL_CR（入力改行コード指定(CR)）
  - F_CHGMOD_EOL_NEL（入力改行コード指定(NEL)）
  - F_CHGMOD_EOL_PS（入力改行コード指定(PS)）
  - F_CHGMOD_EOL_LS（入力改行コード指定(LS)）
  - F_SHOWTOOLBAR（ツールバーの表示）
  - F_SHOWFUNCKEY（ファンクションキーの表示）
  - F_SHOWSTATUSBAR（ステータスバーの表示）
  - F_SHOWTAB（タブの表示）
  - F_SHOWMINIMAP（ミニマップの表示）
  - F_FONT（フォント設定）
  - F_SETFONTSIZE（フォントサイズ設定）
  - F_SETFONTSIZEUP（フォントサイズ拡大）
  - F_SETFONTSIZEDOWN（フォントサイズ縮小）
  - F_TMPWRAPNOWRAP（折り返さない（一時設定））
  - F_TMPWRAPSETTING（指定桁で折り返す（一時設定））
  - F_TMPWRAPWINDOW（右端で折り返す（一時設定））
  - F_TYPE_SCREEN（タイプ別設定『スクリーン』）
  - F_TYPE_COLOR（タイプ別設定『カラー』）
  - F_TYPE_WINDOW（タイプ別設定『ウィンドウ』）
  - F_TYPE_HELPER（タイプ別設定『支援』）
  - F_TYPE_REGEX_KEYWORD（タイプ別設定『正規表現キーワード』）
  - F_TYPE_KEYHELP（タイプ別設定『キーワードヘルプ』）
  - F_OPTION_GENERAL（共通設定『全般』）
  - F_OPTION_WINDOW（共通設定『ウィンドウ』）
  - F_OPTION_EDIT（共通設定『編集』）
  - F_OPTION_FILE（共通設定『ファイル』）
  - F_OPTION_BACKUP（共通設定『バックアップ』）
  - F_OPTION_FORMAT（共通設定『書式』）
  - F_OPTION_GREP（共通設定『Grep』）
  - F_OPTION_KEYBIND（共通設定『キー割り当て』）
  - F_OPTION_CUSTMENU（共通設定『カスタムメニュー』）
  - F_OPTION_TOOLBAR（共通設定『ツールバー』）
  - F_OPTION_KEYWORD（共通設定『強調キーワード』）
  - F_OPTION_HELPER（共通設定『支援』）
  - F_OPTION_MACRO（共通設定『マクロ』）
  - F_OPTION_FNAME（共通設定『ファイル名表示』）
  - F_OPTION_TAB（共通設定『タブ』）
  - F_OPTION_STATUSBAR（共通設定『ステータスバー』）
  - F_OPTION_PLUGIN（共通設定『プラグイン』）
  - F_OPTION_MAINMENU（共通設定『メインメニュー』）
  - F_RECKEYMACRO（キーマクロの記録開始／終了）
  - F_SAVEKEYMACRO（キーマクロの保存）
  - F_LOADKEYMACRO（キーマクロの読み込み）
  - F_EXECEXTMACRO（名前を指定してマクロ実行）
  - F_SPLIT_V（上下に分割）
  - F_SPLIT_H（左右に分割）
  - F_SPLIT_VH（縦横に分割）
  - F_WINMAXIMIZE（編集ウインドウを最大化）
  - F_WINMINIMIZE（編集ウインドウを最小化）
  - F_WINRESTORE（編集ウインドウを元のサイズに戻す）
  - F_WINCLOSE（閉じる）
  - F_WIN_CLOSEALL（すべて閉じる）
  - F_CASCADE（重ねて表示）
  - F_TILE_V（上下に並べて表示）
  - F_TILE_H（左右に並べて表示）
  - F_BIND_WINDOW（グループ化）
  - F_TOPMOST（常に手前に表示）
  - F_NEXTWINDOW（次のウィンドウ）
  - F_PREVWINDOW（前のウィンドウ）
  - F_WINLIST（ウィンドウ一覧）
  - F_MAXIMIZE_V（縦方向に最大化）
  - F_MINIMIZE_ALL（すべて最小化）
  - F_MAXIMIZE_H（横方向に最大化）
  - F_WIN_OUTPUT（アウトプットウィンドウ表示）
  - F_GROUPCLOSE（グループを閉じる）
  - F_NEXTGROUP（次のグループ）
  - F_PREVGROUP（前のグループ）
  - F_TAB_MOVERIGHT（タブを右に移動）
  - F_TAB_MOVELEFT（タブを左に移動）
  - F_TAB_SEPARATE（新規グループ）
  - F_TAB_JOINTNEXT（次のグループに移動）
  - F_TAB_JOINTPREV（前のグループに移動）
  - F_TAB_CLOSEOTHER（このタブ以外を閉じる）
  - F_TAB_CLOSELEFT（左をすべて閉じる）
  - F_TAB_CLOSERIGHT（右をすべて閉じる）
  - F_HOKAN（入力補完）
  - F_TOGGLE_KEY_SEARCH（キーワードヘルプ自動表示）
  - F_HELP_CONTENTS（ヘルプ目次）
  - F_HELP_SEARCH（ヘルプキーワード検索）
  - F_MENU_ALLFUNC（コマンド一覧）
  - F_MENU_RBUTTON（右クリックメニュー）
  - F_CUSTMENU_1（カスタムメニュー1）
  - F_CUSTMENU_2（カスタムメニュー2）
  - F_CUSTMENU_3（カスタムメニュー3）
  - F_CUSTMENU_4（カスタムメニュー4）
  - F_CUSTMENU_5（カスタムメニュー5）
  - F_CUSTMENU_6（カスタムメニュー6）
  - F_CUSTMENU_7（カスタムメニュー7）
  - F_CUSTMENU_8（カスタムメニュー8）
  - F_CUSTMENU_9（カスタムメニュー9）
  - F_CUSTMENU_10（カスタムメニュー10）
  - F_CUSTMENU_11（カスタムメニュー11）
  - F_CUSTMENU_12（カスタムメニュー12）
  - F_CUSTMENU_13（カスタムメニュー13）
  - F_CUSTMENU_14（カスタムメニュー14）
  - F_CUSTMENU_15（カスタムメニュー15）
  - F_CUSTMENU_16（カスタムメニュー16）
  - F_CUSTMENU_17（カスタムメニュー17）
  - F_CUSTMENU_18（カスタムメニュー18）
  - F_CUSTMENU_19（カスタムメニュー19）
  - F_CUSTMENU_20（カスタムメニュー20）
  - F_CUSTMENU_21（カスタムメニュー21）
  - F_CUSTMENU_22（カスタムメニュー22）
  - F_CUSTMENU_23（カスタムメニュー23）
  - F_CUSTMENU_24（カスタムメニュー24）
  - F_GETSELCOLUMNFROM（選択開始桁の取得）
  - F_GETSELCOLUMNTO（選択終了桁の取得）
  - F_FILEOPENDIALOG（ファイルを開くダイアログの表示）
  - F_FILESAVEDIALOG（ファイルを保存ダイアログの表示）
  - F_FOLDERDIALOG（フォルダーを開くダイアログの表示）
  - F_CREATEMENU（メニュー作成）

</details>
