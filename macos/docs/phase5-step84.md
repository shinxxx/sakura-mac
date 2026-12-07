# 第 84 步：第 9 次全面对照的差异表（行的标记：书签・变更行）

这一步只对照，不改 App 的代码（只加了对照用的宏・脚本・CI 任务）。

建議（最后一列）：**要修**＝下一步（第 85 步）修；**可接受**＝不必改。
影響：**中**＝常用的操作就会碰到；**低**＝少用的操作・边角情况・宏才看得到的值。

## 怎么对照的

1. **范围**：以前书签只在第 64 步对照过最基本的几项（BookmarkSet・Next・Prev・Reset・4 种 BookmarkPattern），变更行的标记、
   编辑后标记跟着哪一行走、GoModifyLineNext/Prev 都没有对照过。这次做全：
   - **保存后的编辑 59 种**：文本 10 行（书签在第 2・5・9 行），保存后做一种编辑，记下全文・光标・选择・书签的行（B）・变更行（M）・文档是否已改（mod），
     再撤销・重做・保存・保存后撤销各记一次（`.undo`・`.redo`・`.save`・`.saveUndo`），以及每行的变更编号（`GetLineAttribute(n, 1)`，`.seq`）。
     编辑有：输入（行中・行头・最后一行）、换行（行头・行中・行末・空行・最后一行）、BackSpace／Delete 合并行、DeleteLine・CutLine・DuplicateLine・LineCutToEnd・LineDeleteToStart、
     多行 InsText・空字符串 InsText、行模式粘贴・多行粘贴、跨行选择的删除（行中・整行・到最后・全部）、选择后输入、SortAsc・SortDesc・Merge、IndentTab・没有可删缩进的 UnindentTab、
     ToUpper・RTrim（没有可删的）・TABToSPACE、ReplaceAll（普通・没找到・正则・换成同样的字）・Replace、矩形删除・矩形输入、上書き（不同的字・同样的字）、输入后马上 BackSpace、改两行。
   - **保存・撤销的组合**：保存两次之间的撤销、撤销回到保存时的状态、没保存的文档。
   - **移动**：BookmarkNext/Prev・GoModifyLineNext/Prev・GoModifyLineNext_Sel/Prev_Sel 从 11 个位置出发、有选择时、连按两次、没有标记时、折行的长行上。
   - **BookmarkPattern** 15 种模式（大小写・单词・正则 `^$`・`^`・空模式・`|` 等）、已经有书签的行、执行两次、撤销；**BookmarkSet**（多行选择・空行・EOF 行・空文档・撤销）。
   - **GetLineAttribute** 的参数（第 0 行・范围外・种类 3/4/5/-1）。
   - **重新打开**：FileReopen 后的书签、FileClose 后 FileOpen 同一文件时书签的恢复（原版「ブックマーク復元」默认开）。
2. 宏 `WindowsCompare84N`＝默认设置，`WindowsCompare84W`＝「先頭（末尾）から再検索」开（`bSearchAll`，书签移动到头时是否绕回；84W 由 `compare84/make84.py` 生成）。
3. Windows 版（官方 sakura.exe v2.4.3）在 CI 上跑（workflow_dispatch `refresh_windows84`，run 47809379412），输出存进
   `macos/tools/compare84/windows-reference/`；Mac 版是 `compare84-mac`（Step64DumpTests.testMacros），比较是 `compare84/compare84.py`。

## 宏的用时

| 宏 | Windows 原版 | Mac 版 |
| --- | --- | --- |
| WindowsCompare84N（默认设置） | 36.7 秒 | 4.1 秒 |
| WindowsCompare84W（再検索） | 6.4 秒 | 3.3 秒 |

Windows 是 CI 的 `MACRO-TIME`（含启动 sakura.exe，以及「見つかりません」等 32 个消息框由 CI 的脚本找到并关掉的等待；84N 是这次 CI 上第一次启动，最慢），
Mac 是 `STEP64-MACRO-TIME`（只算宏本身，不含测试程序启动；消息框由测试每 0.3 秒关一次）。
代码审查前的第一次运行（宏里的置换没有加 0x1000，消息框较少）：Windows 约 11.8／3.3 秒，Mac 3.8／2.9 秒。

## 结果概要

| 宏 | 项目数 | 不同 |
| --- | --- | --- |
| WindowsCompare84N（默认设置） | 517 | 50 |
| WindowsCompare84W（再検索） | 492 | 50 |

- **书签和变更行的标记全部一样**：59 种编辑以及撤销・重做・保存后，书签跟着哪一行走（换行・合并行・删行・复制行・排序后）、哪些行算变更行、保存后清掉、撤销回保存时的状态后清掉，**都和原版相同**。
- **移动全部一样**：BookmarkNext/Prev・GoModifyLineNext/Prev(_Sel) 的目的地（包括变更行连在一起时、到头时不绕回／开了再検索时绕回、折行的长行），只有「有选择时」的 2 项不同（番号 5）。到头时出的消息（「前方(↓) にブックマークが見つかりません。」等 31 个）也一样。
- BookmarkPattern 15 种・BookmarkSet・GetLineAttribute 的参数（范围外是错误）・FileReopen・关闭后重新打开时书签的恢复，**全部一样**。
- 两个宏的差异是同样的 50 项。84W（再検索开）里绕回的 25 项（BookmarkNext 从最后的书签往后→第 2 行、GoModifyLinePrev 从第 3 行往前→第 8 行等）Windows 和 Mac 一样。其中 30 项是变更编号（`.seq`、`GetLineAttribute(5,1)`）整体少 2，原因是番号 1（原版空字符串 InsText 记了撤销），不是另外的差异。

## 差异表

| 番号 | 分類 | 項目 | 原版 | Mac 版 | 対照方法（项数 N／W） | 影響 | 建議 |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 1 | 撤销 | `InsText("")`（插入空字符串） | 文档算已改（mod=1），记一步撤销（撤销后回到原来的文字，mod=0）；之后所有变更编号都多 2 | 什么也不做（mod=0，不记撤销，撤销把前一个操作也撤掉了） | `insTextSame*`・所有 `.seq`・`GetLineAttribute(5,1)`（35／35） | 低（宏才会这样调用） | 要修 |
| 2 | 撤销 | 删除・复制・粘贴整行的命令重做后的光标（DeleteLine・DuplicateLine・行模式粘贴） | 回到命令前的列（例：第 4 行第 3 列 DeleteLine，重做后在 4:3） | 回到行头（4:1） | `DeleteLine4/DuplicateLine2/DuplicateLine10/pasteLine2` 的 `.redo`・`.save`（8／8） | 低 | 要修 |
| 3 | 撤销 | 全选 SortAsc 重做后的光标 | 文件头（1:1） | 最后一行的行头（10:1） | `SortAscAll.redo/.save`（2／2） | 低 | 要修 |
| 4 | 撤销 | Replace（置換 1 个）撤销后的光标 | 回到被置换的位置（2:7） | 文件头（1:1，置换前光标的位置） | `Replace1.undo/.saveUndo`（2／2） | 低 | 要修 |
| 5 | 选择 | 有选择时 GoModifyLinePrev・GoModifyLinePrev_Sel，目的地正好是选择的开头（选择 3:1〜4:3，向前的变更行是第 3 行） | 选择变成空的，当作没有选择（nosel） | 留着一个空的选择（3:1-3:1） | `GoModifyLinePrev@sel`・`GoModifyLinePrev_Sel@sel`（2／2） | 低 | 要修 |
| 6 | 撤销 | 没有可删缩进的 UnindentTab（选择第 2〜6 行，每行都没有 TAB） | 文字不变，但文档算已改（mod=1，变更行的标记没有） | 文档不算已改（mod=0） | `UnindentNone`（1／1） | 低 | 要修 |

## 这次没能对照的地方

- 书签・变更行在画面上的样子（行号旁边的标记、颜色）：宏看不到，留给「全面重测」。
- 「ブックマーク一覧」・关数リストマーク（`GetLineAttribute(n,4)`，要先做アウトライン解析）・DIFF 标记（`GetLineAttribute(n,3)`，要先比较文件）：宏没有对应的命令或要打开对话框。
- 「ブックマーク復元」关闭时的行为：只对照了默认设置（开）。

## 代码审查（/code-review）

找到 1 个问题，已修：宏里的 `ReplaceAll`・`Replace`・`BookmarkPattern` 的选项没有加 0x1000（宏专用：执行后恢复检索选项），
原版会把「先頭（末尾）から再検索」改成选项里的值（0）并保留，结果 84W 后面的移动项目其实是在「再検索关」下跑的（第一次的原版输出 84N 和 84W 完全相同）。
加了 0x1000 后重新跑了原版（run 47809379412），84W 的移动项目里绕回的 25 项和 84N 不同了，Mac 也一样。其他（JScript ES3 语法、循环里的闭包、项目名重复、
CI 任务、`compare82.py` 默认行为不变、中断时间表和以前的条件相同）没有问题。

## 这一步新增・修改的文件

- `macos/docs/phase5-step84.md`（本文件）
- `macos/app/Tests/MacroSamples/WindowsCompare84N.js`（新增）・`WindowsCompare84W.js`（新增，`compare84/make84.py` 从 84N 生成）
- `macos/tools/compare84/compare84.py`（比较，用 `compare82.py` 换前缀）・`make84.py`・`windows-reference/`（保存的原版输出）
- `macos/tools/compare82/compare82.py`：可以换前缀（第 82 步代码审查的建议）
- `macos/app/Tests/Step64DumpTests.swift`：中断时间改成表（第 82 步代码审查的建议），加 Compare84；打印每个宏的用时
- `.github/workflows/build-macos.yml`：compare84-windows（只在 refresh_windows・refresh_windows84 时）・compare84-mac・compare84-report，check-encoding 里检查 84W 是不是从 84N 生成的
