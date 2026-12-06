# 第 79 步：第 7 次全面对照的差异表

这一步只对照，不改 App 的代码（只加了对照用的宏・脚本・CI 任务）。第 78 步已经修好的项目不再列出。

建議（最后一列）：**要修**＝第 80 步修；**可接受**＝不必改。
影響：**中**＝用到这个功能（多数是「フリーカーソル」）就会碰到；**低**＝少用的操作・边角情况（默认设置下行末以后的光标只在矩形选择开始后移动、宏的 `MoveCursorLayout` 时才有）。

## 怎么对照的

1. **第 78 步的复核**：第 78 步的 PR CI 上 compare77-report 三个宏全部 0 差异（以前 33 项）。
2. **新对照：特殊位置的光标上的编辑・上書き・移动**（宏 `WindowsCompare79N`＝默认设置，`WindowsCompare79F`＝フリーカーソル，内容相同）：
   - 光标的位置 13 种：半角字前・全角字前・TAB 前・TAB 中间・全角字中间・行末・空行・最后一行的末尾（EOF）・行末以后・空行的行末以后・最后一行的行末以后・普通选择・矩形选择。
   - 编辑 30 种（文字・全角字・TAB・换行的输入、InsText、普通／矩形／行模式剪贴板的粘贴、InsBoxText、Delete・BackSpace・Cut・Copy、行命令 7 种、单词命令 4 种、缩进 3 种、SelectWord、上書き输入）：
     记录之后的全文・光标・选择・剪贴板，插入「|」看光标的横位置（`.probe`），再撤销一次（`.undo`）。
   - 上書き模式 10 种（文字・全角・TAB・换行・连续 3 字・InsText・粘贴・矩形粘贴・Delete・BackSpace）。
   - 光标移动 14 种（上下左右・单词・行头行末，加上 Shift 选择的 6 种）。
3. Windows 版（官方 sakura.exe v2.4.3）在 CI 上跑（workflow_dispatch `refresh_windows79`，run 47714562910，79F 用 `compare73/apply_ini73.py` 在 sakura.ini 里打开フリーカーソル），输出存进
   `macos/tools/compare79/windows-reference/`；Mac 版是 `compare79-mac`（Step64DumpTests.testMacros），比较是 `compare79/compare79.py`。

## 结果概要

| 宏 | 项目数 | 不同 |
| --- | --- | --- |
| WindowsCompare79N（默认设置） | 1924 | 135 |
| WindowsCompare79F（フリーカーソル） | 1924 | 164 |

- 普通位置（字前・行末・空行・EOF・普通选择）上的 30 种编辑・10 种上書き・14 种移动，默认设置下完全一样；フリーカーソル下有番号 12；番号 10 是 TAB・全角中间和行末以后。矩形选择上的移动有番号 8。
- 差异集中在「行末以后」（番号 1〜5・7）和「TAB・全角字的中间」（番号 6・9）。
- 原版在两种设置下的结果有 80 项不同（フリーカーソル的效果），Mac 版也按同样的方向变化，只有下表的地方不同。

## 差异表

| 番号 | 分類 | 項目 | 原版 | Mac 版 | 対照方法（项数 N／F） | 影響 | 建議 |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 1 | 输入 | 光标在行末以后时输入换行（包括上書き模式） | 先补空格到光标位置再换行（「x␣␣␣␣␣」＋改行；空行・最后一行也一样） | 不补空格 | `charCR@beyond*`・`over.charCR@beyond*`（6／6） | 中（フリーカーソル） | 要修 |
| 2 | 上書き | 光标在行末以后时上書き模式的输入（半角・全角・TAB・连续输入、InsText） | 先补空格再输入（和插入模式一样） | 不补空格，字贴在行末 | `over.char*@beyond*`・`overwrite@beyond*`（33／33） | 中（フリーカーソル） | 要修 |
| 3 | 删除 | 最后一行（没有改行）的行末以后按 Delete | 补空格到光标位置（没有要连的下一行，只补空格），能撤销 | 什么也不做（第 78 步按「没有改行就不动」做的，不对） | `Delete@beyondLast`・`over.Delete@beyondLast`（4／4） | 低 | 要修 |
| 4 | 选择・删除 | 行末以后的光标的逻辑位置 | 当作「这一行的改行之后」：从那里 Shift 选择时选择包括改行（上・行头方向）或从下一行开始（下方向）；`LineDeleteToStart`・`LineCutToStart` 连改行一起删；`WordDeleteToStart` 删改行（和下一行连起来）；`WordDeleteToEnd`・`WordCut` 只把光标移到下一行头；`WordDelete` 什么也不删 | 当作「行末」：选择不包括改行；行头删除只删到行末；单词删除补空格后连行 | `*_Sel@beyond*`・`LineDeleteToStart`・`LineCutToStart`・`Word*@beyond*`，フリーカーソルで上下移动到行末以后再 Shift 选择（`Up_Sel@lastEnd`）（47／50） | 中（フリーカーソル） | 要修（第 78 步番号 3 的一般化） |
| 5 | 光标 | 光标在行末以后时的行模式粘贴・`DuplicateLine` 之后的光标 | 光标保持原来的排版横位置（在行末以后） | 光标被拉回到行末 | `pasteLine@beyond*`・`DuplicateLine@beyond*`（13／13） | 低 | 要修 |
| 6 | 删除・光标 | 光标在 TAB・全角字的中间时的 BackSpace、单词左移・行头方向删除 | BackSpace：删的是光标所在的那个 TAB・全角字（原版＝先「←」到字头再删右边的字）；WordLeft・WordDeleteToStart：到那个字的头（行头）为止；LineDeleteToStart：不删也记一步撤销 | BackSpace 删了前一个字（或和上一行连起来）；单词左移到上一行的末尾 | `DeleteBack@tabMid/fullMid`・`over.DeleteBack@*`・`WordLeft@fullMid`・`WordDeleteToStart@fullMid`・`Line*ToStart@fullMid`（15／15） | 低 | 要修 |
| 7 | 光标 | 最后一行的行末以后（默认设置）按 → ・单词右移 | 光标回到文件末尾（行末） | 光标留在行末以后 | `Right@beyondLast`・`Right_Sel@beyondLast`・`WordRight@beyondLast`（4／1） | 低 | 要修 |
| 8 | 矩形选择 | 矩形选择开始（BeginBoxSelect＝Shift+F6）后按 Home・End・单词左移 | 矩形选择继续扩展（选择是锁定的）；下移到空行后取消，光标回到行头 | 变成普通选择；取消后光标留在原来的横位置 | `GoLineTop*@box`・`GoLineEnd*@box`・`WordLeft@box`・`Down*@box`（7／5） | 低 | 要修 |
| 9 | 光标 | フリーカーソル模式下光标在 TAB・全角字的中间按 → | 移到下一个字的边界（TAB 的后面・全角字的后面） | 一下子跳到行末 | `Right@tabMid/fullMid`・`Right_Sel@*`（0／8） | 中（フリーカーソル） | 要修 |
| 10 | 光标 | フリーカーソル模式下 Cut（无选择）・CutLine・DeleteLine 后的光标 | 保持原来的横位置（不拉回到行末，原版 `Command_DELETE_LINE` 的「フリーカーソルでないとき」） | 拉回到行末（「las\|t」） | `Cut@`・`CutLine@`・`DeleteLine@` 的 `fullMid`・`beyond`・`beyondEmpty`（0／18） | 中（フリーカーソル） | 要修 |
| 11 | 撤销 | 光标在行末以后时 Cut・CutLine・DeleteLine 后撤销 | 撤销后光标在命令前的排版位置（行末以后） | 光标在行末 | `*.undo`（6／6） | 低 | 要修 |
| 12 | 单词 | フリーカーソル模式下在行末・空行・EOF 的 `WordCut` | 什么也不切（EOF），撤销后光标在原位置的右一列 | 切了前面的单词「last」；撤销后的光标不同 | `WordCut@eol/empty/lastEnd`（0／5） | 低 | 要修（先查原版源码确认） |

## 这次没能对照的地方

- 宏只能看到逻辑位置（`$y:$x`），行末以后的横位置用插入「|」来看。画面上光标的样子留给「全面重测」。
- フリーカーソル以外的设定（上書き模式的「改行を上書き」等）只在第 73 步对照过默认情况。

## 这一步新增・修改的文件

- `macos/docs/phase5-step79.md`（本文件）
- `macos/app/Tests/MacroSamples/WindowsCompare79N.js`（新增）・`WindowsCompare79F.js`（新增，`compare79/make79.py` 从 79N 生成）
- `macos/tools/compare79/compare79.py`（比较）・`make79.py`・`windows-reference/`（保存的原版输出）
- `macos/app/Tests/Step64DumpTests.swift`：Compare79 的宏也在停住时中断（25 分钟）
- `.github/workflows/build-macos.yml`：compare79-windows（只在 refresh_windows・refresh_windows79 时）・compare79-mac・compare79-report，check-encoding 里检查 79F 是不是从 79N 生成的
