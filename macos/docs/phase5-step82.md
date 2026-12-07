# 第 82 步：第 8 次全面对照的差异表（矩形选择的编辑）

这一步只对照，不改 App 的代码（只加了对照用的宏・脚本・CI 任务）。

建議（最后一列）：**要修**＝下一步（第 83 步）修；**可接受**＝不必改。
影響：**中**＝用矩形选择编辑时常会碰到；**低**＝少用的操作・边角情况（零宽的矩形、整个在行末以后的矩形、宏才看得到的值）。

## 怎么对照的

1. **范围**：以前矩形选择只对照过很少的形状（第 77 步 6 种矩形 × 7 种操作，第 79 步 1 种矩形 × 编辑，第 75 步 1 种矩形 × 行命令）。这次把矩形选择上的编辑做全：
   - 文本 8 行：TAB 在中间的行・全角行・短行・空行・TAB 和空格（行末有空格）・半角行・半角片假名和全角・最后一行（没有改行）。
   - 矩形 11 种：普通・两边切在 TAB 中间・两边切在全角字中间・整个在行末以后・一部分在行末以后・宽 0・包括最后一行・反方向（右下→左上）・全部・一行・从空行开始。
   - 操作 43 种：Copy・CopyAddCRLF・CopyCRLF・CopyLines、Cut・Delete・BackSpace、文字输入（半角・两个字・全角・TAB・换行・空格）、InsText（一行・两行）、粘贴（普通一行・普通两行・矩形・PasteBox・行模式・InsBoxText）、
     变换 8 种（ToUpper・ToLower・ToZenEi・ToHanEi・ToZenKata・ToHankaku・TABToSPACE・SPACEToTAB）、缩进 4 种、LTrim・RTrim、SortAsc・SortDesc・Merge、上書き模式 5 种（文字・全角・InsText・粘贴・Delete）。
     记录之后的全文・光标・选择・剪贴板，插入「|」看光标的横位置（`.probe`），再撤销・重做一次（`.undo`）。
   - 从矩形选择出发的移动 14 种（CancelMode・上下左右・行头行末・单词・Shift 选择・BeginBoxSelect）。
   - 键盘扩展矩形（`*_BoxSel`）：起点 8 种（半角・TAB 中间・全角字前・全角字中间・行末・行末以后・空行・EOF）× 移动 13 种（上下左右・行头行末・单词・文件头尾的组合），再按 Delete。
2. 宏 `WindowsCompare82N`＝默认设置，`WindowsCompare82F`＝フリーカーソル（内容相同，82F 由 `compare82/make82.py` 生成）。
3. Windows 版（官方 sakura.exe v2.4.3）在 CI 上跑（workflow_dispatch `refresh_windows82`，run 47766055913），输出存进
   `macos/tools/compare82/windows-reference/`；Mac 版是 `compare82-mac`（Step64DumpTests.testMacros），比较是 `compare82/compare82.py`。

## 结果概要

| 宏 | 项目数 | 不同 |
| --- | --- | --- |
| WindowsCompare82N（默认设置） | 1946 | 281 |
| WindowsCompare82F（フリーカーソル） | 1946 | 292 |

- 矩形的范围・选到的文字、Copy 系列 4 种、文字输入・InsText・普通粘贴・行模式粘贴、Merge、上書き模式的输入和粘贴、变换后的文字，在 11 种矩形上**全部一样**（矩形切在 TAB・全角中间时补空格的方式也一样）。
- 差异的一半（140 项）是**重做后的光标位置**（番号 7），其他集中在「零宽・空的矩形」（番号 1〜3）、「矩形模式下的单词移动」（番号 4）和「行末以后・字中间的光标」（番号 5・6・8）。
- フリーカーソル下多出的 11 项都是番号 4・5 的光标位置不同带出来的 `.probe`。

## 差异表

| 番号 | 分類 | 項目 | 原版 | Mac 版 | 対照方法（项数 N／F） | 影響 | 建議 |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 1 | 删除 | 键盘扩展矩形回到起点（宽 0・高 0 的矩形，如 Shift+Alt+↑↑ 到第 1 行、Shift+Alt+←← 到行头）后按 Delete | 什么也不删 | 删掉了光标右边的一个字（「abc」→「ac」、TAB、空行的改行） | `kbd.Up2@half/tabMid.delete`・`kbd.Left2@empty.delete`（3／3） | 中 | 要修 |
| 2 | 选择 | 宽 0 的矩形的选中文字（`GetSelectedString`；矩形开始后再按 BeginBoxSelect 也会变成宽 0） | 每行一个改行（「<CRLF>」，几行就几个） | 空字符串 | `BeginBoxSelect@*`・`kbd.*` 的 `text=`（18／18） | 低（宏才看得到；Copy 的结果一样） | 要修 |
| 3 | 选择 | 用 `GoFileTop_BoxSel`・`GoLineEnd_BoxSel` 等扩展后终点和起点在同一位置 | 当作没有选择（`IsTextSelected`＝0），Delete 什么也不做 | 留着一个空的矩形选择，Delete 后选择也还在 | `kbd.FileTop@half/tabMid`・`kbd.*@lastEnd` 和 `.delete`（7／7） | 低 | 要修 |
| 4 | 光标・选择 | 矩形模式下的单词移动（`WordRight_BoxSel`・`WordLeft_BoxSel`，以及矩形选择中按单词右移） | 在本行内移动：行末・行末以后再右移只向右移一列（不换行），选择继续是矩形；全角字中间左移到那个字的头 | 右移到下一行的开头（多选了一行）；从全角字中间左移跳到上一行的末尾，矩形反过来 | `WordRight@*`・`kbd.WordRight/WordLeft@*`（21／23） | 中 | 要修 |
| 5 | 光标 | 对矩形做命令后的光标：矩形左边在行末以后・TAB 中间・全角字中间时（Delete・Cut・BackSpace・变换 8 种・缩进・Trim・排序；默认设置也一样） | 光标留在矩形左上角的排版位置（行末以后・TAB 中间也不拉回，插入「\|」时补空格「12␣␣\|」） | 拉回到行末・字头（「12\|」） | `*@beyond`・`*@beyond.probe`・`Sort*@tabMid/fullMid`・`Indent*@emptyTop`・`*@partBeyond.undo` 等（66／75） | 低 | 要修 |
| 6 | 撤销 | 对整个在行末以后的矩形・宽 0 的矩形做不改文字的命令（变换・Trim・Delete・Cut・缩进・排序） | 也记一步撤销（只有光标），撤销后光标回到命令前 | 不记撤销（`none`） | `*@beyond.undo`・`*@zero.undo`（24／24） | 低 | 要修 |
| 7 | 撤销 | 矩形上的命令（变换 8 种・Trim・排序・矩形粘贴・InsBoxText・Delete 等）撤销后再重做的光标 | 回到矩形的左上角（排版位置，例：`aBc` 的「B」前，TAB 中间的列） | 在别的地方（第一行改的字的后面、最后一行、下一行的开头等） | `*.undo` 的 `redo=`（140／140） | 低 | 要修 |
| 8 | 输入 | 矩形整个在行末以后时输入换行 | 先补空格到矩形左边（「12␣␣」）再换行，撤销・重做也一样 | 不补空格 | `charCR@beyond`（2／2） | 低 | 要修（和第 79 步番号 1 同样的补空格） |

## 这次没能对照的地方

- 鼠标拖动做的矩形选择、Alt+拖动的画面上的样子：宏做不到，留给「全面重测」。
- 矩形选择中的拖放（移动・复制）：宏没有对应命令。
- フリーカーソル以外的设定（上書き模式的「矩形削除」等）：第 73 步只在一种矩形上对照过。

## 这一步新增・修改的文件

- `macos/docs/phase5-step82.md`（本文件）
- `macos/app/Tests/MacroSamples/WindowsCompare82N.js`（新增）・`WindowsCompare82F.js`（新增，`compare82/make82.py` 从 82N 生成）
- `macos/tools/compare82/compare82.py`（比较）・`make82.py`・`windows-reference/`（保存的原版输出）
- `macos/app/Tests/Step64DumpTests.swift`：Compare82 的宏也在停住时中断（10 分钟）
- `.github/workflows/build-macos.yml`：compare82-windows（只在 refresh_windows・refresh_windows82 时）・compare82-mac・compare82-report，check-encoding 里检查 82F 是不是从 82N 生成的

## 代码审查（/code-review medium）

没有正确性问题。两条小建议（不影响结果），留到「代码整理」一起做：
- `compare82.py` 和 `compare79.py` 几乎一样，以后可以合成一个带前缀参数的脚本。
- `Step64DumpTests` 的中断时间是一长串 `name.contains("CompareNN")`，以后可以改成前缀→时间的表。
