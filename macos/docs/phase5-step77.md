# 第 77 步：第 6 次全面对照的差异表

这一步只对照，不改 App 的代码（只加了对照用的宏・脚本・CI 任务）。第 64〜75 步已经列过、第 76 步已经修好的项目不再列出。

建議（最后一列）：**要修**＝第 78 步修；**可接受**＝原因在 macOS 本身・测试环境等，不必改；**一致**＝看起来像差异，查过和原版相同。
影響：**高**＝默认设置下大多数人都会碰到；**中**＝用到这个功能就会碰到；**低**＝少用的操作・边角情况。

## 怎么对照的

1. **第 76 步的复核**：第 76 步的 PR CI 上 compare75-report 四个宏全部 0 差异（以前 44 项）。
2. **新对照①：折行和光标移动**（宏 `WindowsCompare77W`）：
   7 种文本（英文・日文（句读点・括号・长音・小写假名的禁则）・TAB・全角半角混合（半角片假名的浊点・emoji・结合字符・IVS 异体字）・长 URL・连续空格・多行）
   × 指定桁折行 10・17・40 桁：排版行数、每个排版行的开始和结束位置、上下移动、左右一个字一个字地移动、单词移动、在折行处输入一个字后的结果。
3. **新对照②：撤销・重做的单位**（宏 `WindowsCompare77U`）：
   21 种操作（连续输入・换行・日文・中间移动光标・BackSpace・Delete・上書き・InsText・粘贴・选择后输入・缩进・行命令・删单词・矩形删除和输入・全部置换・变换・AddTail・撤销后再输入），
   每种做完后一次一次地撤销（记录每一步的全文和光标），再全部重做。
4. **新对照③：粘贴・复制・矩形**（宏 `WindowsCompare77P`）：
   剪贴板 5 种（普通 1 行・2 行・末尾有换行・矩形・行模式）× 粘贴命令 3 种（Paste・PasteBox・InsBoxText）× 位置 6 种（行中・行末・最后一行・TAB 中间・普通选择・矩形选择）；
   切到 TAB・全角字中间的矩形 6 种 × 7 种操作（选中的字・复制・删除・剪切・输入・SPACE 缩进・InsText）；
   行末以后的光标（矩形选择开始后移动）上的 7 种编辑；5 种选择 × 7 种复制命令（Copy・CopyLines・行号・引用・CopyAddCRLF・CopyCRLF・Cut）。
5. Windows 版（官方 sakura.exe v2.4.3）在 CI 上跑（workflow_dispatch `refresh_windows77`，run 47687829502），输出存进
   `macos/tools/compare77/windows-reference/`；Mac 版是 `compare77-mac`（Step64DumpTests.testMacros），比较是 `compare77/compare77.py`。
   （中途改了 4 次宏：原版没有 `ChangeWrapColm`、`GetLineCount(1)` 在原版出错、矩形选择要用 MoveCursor 的选项 2；code-review 后「行末」改成真的行末、行末以后的光标位置用插入「|」来看。）

## 结果概要

| 宏 | 项目数 | 不同 |
| --- | --- | --- |
| WindowsCompare77W（折行・光标） | 210 | 6（都是番号 5） |
| WindowsCompare77U（撤销・重做） | 63 | 2（番号 4） |
| WindowsCompare77P（粘贴・复制・矩形） | 230 | 25（番号 1・2・3） |

- 21 种「文本 × 折行宽度」的排版（每行在哪里折、禁则、TAB、全角、URL）和上下・单词移动完全一样。
- 撤销的单位（连续输入合成一步、换行・移动光标后分开等）和每一步撤销后的全文・光标完全一样。
- 切到 TAB・全角中间的矩形的选择・复制・删除・输入・缩进 84 项完全一样。

## 差异表

| 番号 | 分類 | 項目 | 原版 | Mac 版 | 対照方法 | 影響 | 建議 |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 1 | 矩形粘贴 | 光标在 TAB 中间（`MoveCursorLayout` 到 TAB 的中间）时的 PasteBox・InsBoxText・矩形剪贴板的 Paste | 第 2 行以后按光标的排版位置（TAB 的中间那一列）插入；光标留在原来的排版位置（1:4） | 光标先被拉到 TAB 的前面，第 2 行以后在那一列插入（差 1 列）；光标 1:3 | 77P `*@tabMid`（11 项） | 低 | 要修 |
| 2 | 编辑 | 光标在行末以后（矩形选择开始后移动、フリーカーソル）时的 Delete・BackSpace・粘贴・剪切 | Delete：补空格到光标位置再和下一行连起来；BackSpace：不删字，光标往左移一列（插入「|」看到前面补 4 个空格）；Paste：补空格再插入；Cut・CutLine（无选择＝整行）：光标在下一行的第 4 列（「las|t」） | Delete・Paste 不补空格；BackSpace 删了行末的字；Cut 后光标在第 2 列（「l|ast」） | 77P `beyond.*`（10 项，包括插入「|」看光标位置的 `.probe`） | 低 | 要修 |
| 3 | 选择・复制 | 宏 `MoveCursor(行, 桁, 1)` 选到行末以后（桁超过行长）时复制・剪切 | 选择包括这一行的换行码（复制的字以 CRLF 结尾；剪切会把下一行连上来） | 选择只到行末，不包括换行码 | 77P `Copy@toEol`・`CopyAddCRLF@toEol`・`CopyCRLF@toEol`・`Cut@toEol` | 低 | 要修（第 76 步番号 2 的一般化：不只是空行） |
| 4 | 撤销・重做 | 重做（Redo）缩进・矩形输入后的光标 | 光标回到命令做完时的位置（缩进后 4:1、矩形输入后 1:3） | 光标在最后改的地方（3:2） | 77U `indent.redo`・`boxType.redo` | 低 | 要修 |
| 5 | 光标 | ←→ 经过半角片假名＋半角浊点（`ﾅﾞ`）、结合字符（`é` = e＋U+0301）时 | 一个 UTF-16 字一个字地移动（在 `ﾅ` 和 `ﾞ`、`e` 和结合符号之间也停）。代理对和 IVS 异体字是一起移动 | 按字形（grapheme）移动，中间不停 | 77W `mix@*.right`・`mix@*.left`（6 项） | 低 | 要修 |
| 6 | 折行・移动 | 7 种文本 × 3 种宽度的折行、上下・单词移动；撤销单位；TAB・全角中间的矩形 | — | 相同 | 77W・77U・77P | — | 一致 |

## 这次没能对照的地方

- 宏只能看到逻辑位置（`$y:$x`），排版行里的横位置只能间接看（行头・行末・上下移动）。画面上的样子留给「全面重测」。
- 输入法（IME）的输入、拖放、鼠标选择不在宏里。

## 这一步新增・修改的文件

- `macos/docs/phase5-step77.md`（本文件）
- `macos/app/Tests/MacroSamples/WindowsCompare77W.js`・`WindowsCompare77U.js`・`WindowsCompare77P.js`（新增）
- `macos/tools/compare77/compare77.py`（比较）・`windows-reference/`（保存的原版输出）
- `macos/app/Tests/Step64DumpTests.swift`：Compare77 的宏也在停住时中断（15 分钟）
- `.github/workflows/build-macos.yml`：compare77-windows（只在 refresh_windows・refresh_windows77 时）・compare77-mac・compare77-report
