# 第 78 步：修第 77 步差异表的 5 项

第 77 步的差异表（`phase5-step77.md`）里「要修」的 5 项（番号 1〜5）。

| 番号 | 項目 | 改法 | 测试 |
| --- | --- | --- | --- |
| 1 | 光标在 TAB 中间时的矩形粘贴（PasteBox・InsBoxText・矩形剪贴板的 Paste） | 没有选择时从光标的排版位置（`caretLayout`，可以在 TAB 中间・行末以后）贴，贴完光标回到那个排版位置（原版 `Command_PASTEBOX` 直接用 `GetCaretLayoutPos`） | `Step78Tests.testPasteBoxAtTabMiddleUsesLayoutColumn`・`testInsBoxTextAtTabMiddleUsesLayoutColumn`・`testPasteOfBoxClipboardAtTabMiddle`、77P `*@tabMid` |
| 2 | 光标在行末以后时的 Delete・BackSpace・Paste・Cut・CutLine | Delete：补空格到光标再删改行（一步撤销；没有改行的行什么都不做。原版 `DeleteData`）。BackSpace：只往左移一列，不删（原版 `Command_DELETE_BACK`）。Paste：补空格再贴（原版 `InsertData_CEditView`）。Cut（无选择）・CutLine・DeleteLine：用光标的排版位置，删后的横位置按原版 `LineColumnToIndex2` 的算法 | `Step78Tests.testDeleteBeyondLineEndPadsAndJoins`・`testBackSpaceBeyondLineEndOnlyMovesLeft`・`testPasteBeyondLineEndPads`・`testCutBeyondLineEndKeepsColumnQuirk`・`testCutLineBeyondLineEndKeepsColumnQuirk`、77P `beyond.*` |
| 3 | 宏 `MoveCursor(行, 超过行长的桁, 1)` 的选择 | 光标在有改行的行的行末以后、选择从前面开始时，选择包括这一行的改行（复制以改行结尾，剪切把下一行连上来）。第 76 步番号 2（空行）的一般化 | `Step78Tests.testMoveCursorSelectionBeyondLineEndIncludesEol`、77P `*@toEol` |
| 4 | 缩进・矩形输入的重做（Redo）后的光标 | 命令的最后把做完时的光标位置加进撤销的一步（原版 `Command_INDENT`・`Command_UNINDENT` 最后的 `CMoveCaretOpe`），重做后光标回到那里 | `Step78Tests.testRedoIndentPutsCaretAtCommandEnd`・`testRedoBoxTypingPutsCaretAtCommandEnd`、77U `indent.redo`・`boxType.redo` |
| 5 | ←→ 经过半角浊点（`ﾅﾞ`）・结合字符（e＋U+0301） | 光标移动和 Delete・BackSpace 的「一个字」改成原版 `CNativeW::GetSizeOfChar`：UTF-16 一个单位，只有代理对和「字＋IVS（U+E0100〜E01EF）」是一起（以前按字形 grapheme） | `Step78Tests.testLeftRightStepPerOriginalCharacter`・`testDeleteAndBackSpaceRemoveOneOriginalCharacter`、77W `mix@*` |

## code-review 的结果

合并前用 `/code-review`（medium）审查了这个 PR，找到 2 处，都修了：

- 自由光标模式下点击行末以后、或在那里按 F6 后，起点和光标在同一位置，却被当成「选择包括改行」（输入会把下一行连上来）→ 只在起点的排版位置真的在光标前面、而且起点不在行末以后时才包括改行；点击和 F6 也记下起点的排版位置（测试 `testBeginSelectionBeyondLineEndSelectsNothing`）。
- ←→ 改成原版的字符单位后，鼠标点击的位置和上書き模式的光标宽度还按字形 → 也改成原版的单位（测试 `testOverwriteCaretWidthIsOneOriginalCharacter`）。

## 这一步新增・修改的文件

- `macos/docs/phase5-step78.md`（本文件）
- `macos/app/Tests/Step78Tests.swift`（新增）
- `macos/app/Sources/EditorTextView.swift`、`LineEditCommands.swift`、`CursorCommands.swift`、`ModeCommands.swift`
