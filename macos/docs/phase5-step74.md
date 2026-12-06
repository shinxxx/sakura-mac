# 第 74 步：修第 73 步差异表的 7 项

第 73 步的差异表（`phase5-step73.md`）里「要修」的 7 项（番号 1・2・3・4・8・9・10）。

| 番号 | 項目 | 改法 | 测试 |
| --- | --- | --- | --- |
| 1 | フリーカーソル：行末以后的位置 InsText | 宏的 `InsText`（`macroInsertText`）在行末以后的光标位置先补空格到光标位置再插入（原版 `Command_INSTEXT` → `InsertData_CEditView`。和键盘输入的处理相同，第 72 步差异表 11） | `Step74Tests.testMacroInsTextPadsBeyondLineEnd`、compare73 的 V_11FreeCursor |
| 2 | 读入时字符变换丢失的警告的时机 | 宏执行中（`MacroHost.currentMacroPath` 不是空）用 `runModal` 马上出，关掉后宏才继续（原版是消息框）。不在宏里时仍然是窗口的 sheet | `Step74Tests.testLostSomeMessageIsModalDuringMacro`、compare64-check 的对话框顺序 |
| 3 | 「前回と異なる文字コード」确认里的路径 | 打开・重新读入时把 `SakuraDocument.displayPath`（`/private/var` → `/var`）后的路径交给确认（以前只在显示时转换，测试用的替身・compare64 看到的是 `/private/var`） | `Step74Tests.testPreviousEncodingPromptShowsPathWithoutPrivate`、compare64-check |
| 4 | 共通設定 > 全般「少し滑らかにする」 | 按住 ↑↓ 键重复时，打开这个设定就一行一行地移动、每行之间重画（原版 `Command_UP`・`Command_DOWN` 的 `m_nRepeatedScroll_Smooth` 和 `UpdateWindow`），动不了时停下。滚轮・触控板的滚动是 macOS 自己的平滑滚动，不受这个设定影响 | `Step74Tests.testSmoothRepeatedScrollMovesLineByLine` |
| 8 | 強調キーワード 的关键字列表 | 横向滚动条改成一直显示的样式（`scrollerStyle = .legacy`。以前是 macOS 的「滚动时才出现」，看不出右边还有列）；每列的行数按去掉滚动条后的高度算 | `Step74Tests.testKeywordListAlwaysShowsHorizontalScroller`、manual-check 截图 |
| 9 | タイプ別設定 > ウィンドウ 的标题 | 组框外面、紧挨着组框上方并且左边和组框对齐的标题（「入力モード」「ウィンドウ」）对齐到组框标题的文字位置（组框标题的文字在 titleRect 里还往右缩 3.5 点，按用户 Mac 的截图量的）（原版两者几乎在同一位置，Mac 的组框标题往里缩） | `Step74Tests.testTypeWindowSectionTitlesAlignWithGroupTitles`、截图 F_OPTION_TYPE-p02 |
| 10 | 右键菜单快捷键列的字号 | 见下 | manual-check 截图 |

## code-review 的结果

合并前用 `/code-review`（medium）审查了这个 PR，找到 4 处，都修了：

- 标题对齐的规则也会挪动其他页上「セット名(N)」「設定の名前(N)」这种同一行有输入框的项目名 → 同一行有别的控件时不挪（测试加了スクリーン页）。
- 用路径判断「宏执行中」，没有路径的宏（ExecExternalMacro 的代码、キーマクロ）判断不到 → 改成执行中的宏的层数 `MacroHost.runningMacroDepth`。
- 插拔鼠标时 macOS 会把滚动条样式改回去 → 收到 `NSScroller.preferredScrollerStyleDidChangeNotification` 时重新设成一直显示。
- EOF 行（文件最后的空行）上行头以后的位置 InsText 不补空格 → 判断改成也包括 EOF 行（键盘输入也一样）。不过 Mac 版的光标在 EOF 行上不会到行头以后（→ 键不动），所以实际碰不到，测试没加。

## 番号 10

右键菜单和菜单栏的快捷键都是 `NSMenuItem.keyEquivalent`，由 macOS 自己画（App 没有改字体）。F 键的名字（F8・F9）macOS 画得比菜单项的字小一些，菜单栏里的 F 键（例如「検索」菜单的 F3）也一样。这是 macOS 的样式，不改。

## 这一步新增・修改的文件

- `macos/docs/phase5-step74.md`（本文件）
- `macos/app/Tests/Step74Tests.swift`（新增）
- `macos/app/Sources/MacroHost.swift`、`SakuraDocument.swift`、`FileCommands.swift`、`CursorCommands.swift`、`CommonSettingsWindow.swift`
