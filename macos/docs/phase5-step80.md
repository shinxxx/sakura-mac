# 第 80 步：修第 79 步对照找到的 12 项差异

第 79 步的差异表（`phase5-step79.md`）里「要修」的 12 项全部按原版 v2.4.3 的源码改了。
对照用的宏和保存的原版输出没有改（`compare79/windows-reference/` 照旧用），CI 的 compare79-report 直接看修好了没有。

## 改了什么

| 番号 | 内容 | 原版的出处 | 改的地方 |
| --- | --- | --- | --- |
| 1 | 行末以后输入换行：先补空格再换行，新行的缩进按补空格之前的行算 | `Command_WCHAR` → `InsertData_CEditView` | `EditorTextView.insertNewline` |
| 2 | 上書き模式在行末以后输入：和插入模式一样先补空格 | `Command_WCHAR`（行末以后没有可上書き的字） | `EditorTextView.insertText`（补空格的判断移到上書き之前） |
| 3 | 最后一行（没有改行）的行末以后 Delete：只补空格；折り返し行有下一行时删下一行的第一个字 | `Command_DELETE` | `EditorTextView.deleteForward` |
| 4 | 行末以后的光标・选择起点的逻辑位置当作「改行之后」：Shift 选择包括改行；`LineDeleteToStart`・`LineCutToStart` 删到改行；`WordDeleteToStart` 和下一行连起来；`WordDeleteToEnd`・`WordCut` 只移动光标（剪贴板为空）；`WordDelete` 什么也不做 | `LayoutToLogic`・`DeleteData`（`IsEmptyArea`）・`Command_LineDeleteToStart` 等 | `EditorTextView.selection`（一般化第 78 步的特例）・`afterEolPosition`・`isEmptyArea`・`deleteEmptyLayoutSelection`，`LineEditCommands` 的 `wordDeleteTo`・`wordCut`・`wordDelete`・`lineEdit` |
| 5 | 行末以后的行模式粘贴・`DuplicateLine` 后光标保持位置（粘贴：逻辑位置的桁；二重化：排版横位置） | `Command_INSTEXT`・`Command_DUPLICATELINE` | `insertClipboardText`・`duplicateLine` |
| 6 | TAB・全角字中间的 BackSpace 删那个字；单词左移・`WordDeleteToStart` 到字头；`Line*ToStart` 不删也记一步撤销 | `Command_DELETE_BACK`・`Command_WORDLEFT` → `Command_LEFT` | `deleteBackward`・`moveWord(left:)`・`lineEdit` |
| 7 | 最后一行的行末以后（默认设置）按 →・单词右移：回到行末 | `Command_RIGHT` | `CursorCommands.moveCaretRight` |
| 8 | 矩形选择开始后 Home・End 继续扩展矩形；宏的选择范围按两点的前后顺序；取消矩形选择时（非フリーカーソル）光标回到行末 | `MoveCursorSelecting`・`m_sSelect`・`Command_CANCEL_MODE` | `MacroHost` 的 `macroGoLineTop`・`macroGoLineEnd`・`extendBox`・`macroLayoutSelection`，`cancelOperation` |
| 9 | フリーカーソル下 TAB・全角字中间按 →：到下一个字的边界 | `Command_RIGHT` | `layoutRightFree` |
| 10 | フリーカーソル下 Cut（无选择）・CutLine・DeleteLine 后光标保持排版位置 | `Command_DELETE_LINE` | `LineEditCommands.deleteLayoutLineKeepingCaret` |
| 11 | 行末以后 Cut・CutLine・DeleteLine 后撤销：光标回到命令前的逻辑位置（行末以后） | `DeleteData` 的 `CMoveCaretOpe` | `deleteLayoutLineKeepingCaret`・`deleteSelected`・`afterUndoRedo` |
| 12 | フリーカーソル下在 EOF 的 `WordCut` 什么也不切；在行末・空行切改行后撤销回到行末以后 | `Command_WordCut` → `Command_RIGHT` → `Command_CUT` | 和番号 4・11 同じ处理 |

另外：选择范围的删除（Delete・BackSpace・Cut 等）在光标是行末以后・字中间时，撤销后回到那个逻辑位置（原版 `DeleteData` 的 `CMoveCaretOpe(GetCaretLogicPos())`）。

## 测试

- App 单元测试 `macos/app/Tests/Step80Tests.swift`（新增，23 个）：12 项各自按原版输出（79N・79F）检查。
- `Step78Tests.testDeleteBeyondEndOfLastLineOnlyPads`：第 78 步「最后一行的行末以后 Delete 什么也不做」是错的，改成补空格（番号 3）。
- CI 的 compare79-report：结果写在下面。

## 代码审查（/code-review medium）

找到 5 处，改了 4 处：
1. Shift+→ 从行末以后选到下一行头（选择里没有字）之后，Cut 切了整行、Delete 连了下一行。改成和 WordCut 一样什么也不删（剪贴板为空），加了测试。
2. 取消矩形选择时只在矩形有大小时才把光标拉回行末。改成矩形选择中就拉回（原版看的是矩形模式）。
3. 宏的 `GoLineTop_Sel`・`GoLineEnd_Sel` 在矩形还没有大小时也扩展矩形，和其他移动命令不一致。改成和 `cursorCommand` 一样。
4. `LineDeleteToEnd`・`LineCutToEnd` 的撤销光标也用逻辑位置（和注释一致）。
5. 没改：`deleteSelected` 里替换失败时会留下只移动光标的一步撤销。替换只在文档被禁止修改时失败，这时命令本身就不会执行到这里，所以不改。

## 结果

- compare79-report（PR 107 的 CI，run 47731237675）：**WindowsCompare79N 0/1924、WindowsCompare79F 0/1924**（第 79 步是 135・164 项不同）。
- compare69・71・73・75・77 的对照照旧全部 0 差异。App 单元测试・核心库测试全部通过。
- 这次 CI 的机器慢，79F・79N 的宏各花了 23 分钟左右，接近停住判断的 25 分钟，所以 Compare79 的宏的限时改成 40 分钟（`Step64DumpTests.swift`）。
- 第一次 CI 时 `Step76Tests` 的「从空行开始往上选择」失败：改成选择的开始在改行文字上（`MoveCursor` 放的行末 + 1 点）时用行末，选择的结束在改行文字上或行末以后时用下一行头。

## 这一步新增・修改的文件

- `macos/docs/phase5-step80.md`（本文件，新增）
- `macos/app/Tests/Step80Tests.swift`（新增）
- `macos/app/Sources/EditorTextView.swift`・`LineEditCommands.swift`・`CursorCommands.swift`・`MacroHost.swift`
- `macos/app/Tests/Step78Tests.swift`・`Step64DumpTests.swift`（Compare79 的限时）
