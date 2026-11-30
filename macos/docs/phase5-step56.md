# 第 56 步：单词・行单位的编辑

功能对照表里「追平」的 18 个编辑命令：单词・行头行末・行（折り返し単位）的删除和切り取り、行的二重化、SPACE インデント、
TRIM、排序、合并。菜单・快捷键・宏都通过 `CommandTable`（功能编号）调用同一个实现。

| 功能 | 功能编号 | 宏的名字 |
| --- | --- | --- |
| 単語の左端まで削除・右端まで削除 | F_WordDeleteToStart 30230・F_WordDeleteToEnd 30231 | WordDeleteToStart・WordDeleteToEnd |
| 単語切り取り・単語削除 | F_WordCut 30232・F_WordDelete 30233 | WordCut・WordDelete |
| 行頭まで切り取り・行末まで切り取り（改行単位） | F_LineCutToStart 30240・F_LineCutToEnd 30241 | LineCutToStart・LineCutToEnd |
| 行頭まで削除・行末まで削除（改行単位） | F_LineDeleteToStart 30242・F_LineDeleteToEnd 30243 | LineDeleteToStart・LineDeleteToEnd |
| 行切り取り・行削除（折り返し単位） | F_CUT_LINE 30244・F_DELETE_LINE 30245 | CutLine・DeleteLine |
| 行の二重化（折り返し単位） | F_DUPLICATELINE 30250 | DuplicateLine |
| SPACEインデント・逆SPACEインデント | F_INDENT_SPACE 30262・F_UNINDENT_SPACE 30263 | IndentSpace・UnindentSpace |
| 左(先頭)・右(末尾)の空白を削除 | F_LTRIM 30280・F_RTRIM 30281 | LTrim・RTrim |
| 選択行の昇順・降順ソート | F_SORT_ASC 30282・F_SORT_DESC 30283 | SortAsc・SortDesc |
| 選択行のマージ | F_MERGE 30284 | Merge |

## 做法

- 核心库（`macos/core/api/SakuraCore.cpp`，`SakuraCore.h` 的「第 56 步」）：
  - `DuplicateLayoutLine`（原版 Command_DUPLICATELINE）。
  - `ConvertRange`・`ConvertBox`（原版 CEditView::ConvSelectedArea ＋ CConversionFacade。第 57 步的大小写・全半角等也用这个）。
  - `SortLines`・`SortBoxLines`・`MergeLines`（原版 Command_SORT・Command_MERGE）。
  - 每个操作是撤销的一步。测试 `macos/core/tests/test-mac-line-edit-step56.cpp`（20 个）。
- 桥接层：`EditorBridge` 的 `duplicateLayoutLine`・`convert`・`convertBox`・`sortLines`・`sortBoxLines`・`mergeLines`。
- App：`Sources/LineEditCommands.swift`（18 个命令、菜单的有效・无效）。
  单词・行头行末的移动和选择用已有的光标命令，删除用原版 DeleteData 相同的处理（矩形也删除）。
  逆TABインデント（Shift+TAB）和逆SPACEインデント共用原版 Command_UNINDENT 的处理。

### 与原版相同的细节

- 単語の左端・右端まで削除：用原版 WORDLEFT・WORDRIGHT 的选择移动后删除。已有选择时从选择扩展。矩形选择中、移动不了时蜂鸣。
- 単語切り取り・単語削除：有选择时切り取り（删除）选择。没有时选择光标处的单词；切り取り选不到单词时选下一个字。
- 行頭・行末まで（改行単位）：折行也按逻辑行。已经在行头（行末）、在 [EOF] 的行时蜂鸣。有选择时切り取り（删除）选择。
- 行切り取り・行削除（折り返し単位）：有选择时蜂鸣。光标留在同一列（超过行末时是行末）。行切り取り按共通设定「折り返し行に改行を付けてコピー」「ラインモード貼り付け」。
- 行の二重化：解除选择，把光标所在的排版行（含排版行的换行）插在前面，光标到下一行的同一位置。最后一行没有换行时加入力改行コード。
- SPACEインデント：普通选择时各行行头（空行、选择终点在行头的那一行除外）加空格，选择整行。矩形选择时在矩形前加空格。没有选择时输入一个空格。
- 逆SPACEインデント：各行行头的一个空格（或 TAB 等空白）删除。没有选择时做 SPACEインデント，状态栏显示「★逆インデントは選択時のみ」。矩形选择中蜂鸣。
- TRIM：删除全角空格、半角空格、TAB。没有选择时对象是光标的排版行，做完解除选择。普通选择时重新选择变换后的范围；矩形选择时解除选择，光标到矩形左上。
- 排序：稳定排序，按 UTF-16 的码位比较（原版 wmemcmp）。普通选择时比较整行（含换行），最后一行没有换行而且选择在那一行中间结束时不参加排序。
  矩形选择时用矩形的列作为键，排序后恢复矩形选择。没有选择时什么也不做。
- 合并：相邻的相同行（含换行）合成一行，消息框显示「%d行をマージしました。」或「マージ可能な行がみつかりませんでした。」。矩形选择中、没有选择时什么也不做。

### 和原版不同的地方

- 没有。原版的蜂鸣用 macOS 的提示音。

## 测试

- 核心库：`test-mac-line-edit-step56.cpp`（折行的二重化、部分行・矩形的 TRIM、排序（升降序、稳定、矩形的键、宽 0 的矩形、超过 EOF 的矩形）、合并）。
- App 单元测试：`LineEditCommandTests`（18 个命令的选择・光标・剪贴板・蜂鸣・撤销一步・菜单）。
- 与 Windows 版比较：`Tests/MacroSamples/WindowsCompare56.js`（折行 10 桁、矩形选择、全角・半角カナ・漢字的样本）。
  CI 的 `macro-windows` 用官方版 sakura.exe 执行，App 单元测试 `JSMacroTests.testWindowsCompare56` 在 Mac 上执行，都和 `WindowsCompare56.txt` 比较。
  合并的消息框：Windows 版由 `macos/tools/macro/windows-macro.ps1` 读出文字后按 OK 关闭，Mac 版由测试接收，都以「dialog=」行加在结果最后。
