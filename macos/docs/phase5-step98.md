# 第 98 步：第 16 次全面对照的差异表（C/C++ スマートインデント・オートインデント・改行時に末尾の空白を削除）

这一步只对照，不改 App 的代码（只加了对照用的宏・CI 任务・保存的原版输出）。

建議（最后一列）：**要修**＝下一步（第 99 步）修；**可接受**＝不必改。
影響：**中**＝常用的操作就会碰到；**低**＝少用的操作・边角情况・宏才看得到的值。

## 怎么对照的

1. **范围**：以前スマートインデント只在第 73 步对照过一个打字的见本（设定改变各 1 次），オートインデント・「改行時に末尾の空白を削除」也只有几行。
   这次用文字的输入（宏 `Char`，和键盘输入走同一个 `Command_WCHAR`）把细节做全：
   - **スマートインデント**（原版 `CEditView::SmartIndent_CPP`，`WindowsCompare98I_*`，109 项）：
     きっかけの文字 6 种（改行・`{`・`}`・`(`・`)`・`:`）× 位置（行头・文字后面・只有空白的行・EOF 的行・行中间）；
     找对应括号的范围（嵌套・同一行・前面的行・没闭合的字符串（从行头开始的・行中间的）・跨行的块注释・行注释・`'}'` 这样的字符常量・`"\"{"`）；
     `case`・`default:`・`public:`・`private:`・`protected:`（也有 `caseX:`・`default :` 这样的边角）；`#if`・`#define` 的行；
     全角字符・サロゲートペア・全角空白缩进・空白缩进・TAB 宽 8・折返 20 桁；选择中・矩形选择中・上書きモード・行末より右（矩形选择开始后 `MoveCursorLayout`）；
     Java（有スマートインデント）和テキスト（没有）；从空文书打出整个函数・类。
     同一个宏用 4 种设定跑（`macos/tools/compare98/make_variants98.py` 从 `probe98.js` 生成）：
     既定・「スペースの挿入」（追加的缩进也是空白）・「文字列/コメントの括弧を無視」都关・「キー入力とインデントを別のアンドゥバッファにする」。
   - **オートインデント・改行時に末尾の空白を削除**（`WindowsCompare98A`，51 项）：TAB・空白・混合・全角空白・「その他のインデント対象文字」（设成「＞>*」）、
     光标在缩进中间・行头・文字中间・EOF 的行・行末より右・折返行、选择（正・反方向）・矩形选择・上書き的改行；
     「改行時に末尾の空白を削除」：空白・TAB・全角空白、光标在空白中间、只有空白的行、连按两次改行、选择・矩形・上書き・行末より右・折返。
   - 每一项记下：输入前的光标・选择 → 输入后的全文・光标・选择 | 撤销 1 次后的全文・光标 | 回到输入前要撤销几次。
2. Windows 版（官方 sakura.exe v2.4.3）在 CI 上跑（workflow_dispatch `refresh_windows98`，run 48241875370），输出存进
   `macos/tools/compare98/windows-reference/`；Mac 版是 `compare98-mac`（Step64DumpTests.testMacros，一个宏一个宏分开跑），比较是 `compare98/compare98.py`。

## 宏的用时

| 宏 | Windows 原版 | Mac 版 |
| --- | --- | --- |
| WindowsCompare98A | 11.0 秒 | 0.7 秒 |
| WindowsCompare98I_0Base | 3.1 秒 | 0.9 秒 |
| WindowsCompare98I_1InsSpace | 3.1 秒 | 1.1 秒 |
| WindowsCompare98I_2IgnoreOff | 3.1 秒 | 1.2 秒 |
| WindowsCompare98I_3UndoSep | 3.1 秒 | 1.0 秒 |
| 合计 | 23.4 秒 | 4.9 秒 |

Windows 是 CI 的 `MACRO-TIME`（含启动 sakura.exe；98A 是第一个跑的，多了第一次启动的时间），Mac 是 `STEP64-MACRO-TIME`（只算宏本身）。都是 run 48241875370。

## 结果概要

| 宏 | 项目数 | 不同 |
| --- | --- | --- |
| WindowsCompare98A | 51 | 0 |
| WindowsCompare98I_0Base | 109 | 4 |
| WindowsCompare98I_1InsSpace | 109 | 4 |
| WindowsCompare98I_2IgnoreOff | 109 | 4 |
| WindowsCompare98I_3UndoSep | 109 | 4 |
| 合计 | 487 | 16 |

- **一致的部分**：スマートインデント的 105 项 × 4 种设定（改行和 6 种文字、找对应括号、字符串・注释・字符常量的处理和原版的边角（从行头开始没闭合的字符串里的括号也算、块注释的续行里打 `}` 也缩进、行注释里打 `{` 也缩进）、
  `case` 等标签、`#` 的行、选择中・矩形中、行末より右的改行和 `{`、スペースの挿入的空白数、撤销的单位）；
  オートインデント・改行時に末尾の空白を削除的全部 51 项，**都和原版相同**。
- 差异只有 2 组（番号 1・2），4 种设定里是同样的 4 项。

## 差异表

| 番号 | 分類 | 項目 | 原版 | Mac 版 | 対照方法（项数） | 影響 | 建議 |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 1 | 编辑 | **上書きモード**中打 `}`・`{`（C/C++・Java） | `Command_WCHAR`：先 `DelCharForOverwrite` 删掉 1 个字，再插入，然后照样スマートインデント。例 `\t\t\tx` 的 `x` 上打 `}` → `}`（缩进对齐 `int f() {` 的行），`\t\t\t` 的最后一个 TAB 上打 `}` → `}`；`if (a)` 下一行 `\t\t\tx` 上打 `{` → `\t{`（スペースの挿入时 `    {`）。「キー入力とインデントを別のアンドゥバッファにする」时撤销 1 次只撤销缩进 | 上書き（`overwrite`）不做スマートインデント：`\t\t\t}`、`\t\t}`、`\t\t\t{` 原样留着 | `close.overwrite`・`close.overwriteTab`・`open.overwrite`（4 种设定 × 3＝12） | 低 | 要修（上書き的输入后面也调用 `inputWithSmartIndent`） |
| 2 | 编辑 | **行末より右**（矩形选择开始后・フリーカーソル）打 `}` | 先用空白填到光标的位置（`InsertData_CEditView`），再スマートインデント：`int f() {` 下一行 `\t` 的第 9 桁打 `}` → `}`（填的空白也被当作缩进换掉） | 只填空白插入 `}`，不做スマートインデント：`\t    }` | `close.beyondEol`（4 种设定 × 1＝4） | 低 | 要修（行末より右的输入也走 `inputWithSmartIndent`；改行和 EOF 行上的 `{` 现在已经一致） |

## 代码审查（/code-review）

没有发现问题（CLAUDE.md 的规则・宏和生成脚本・CI 任务・文档的数字和保存的原版数据都核对过）。

## 这次没能对照的地方

- 插件的スマートインデント（原版 `PP_SMARTINDENT`）：Mac 版不移植插件。
- 输入法确定的文字（`Command_IME_CHAR`）：全角字不是きっかけの文字，这次没有放进来。
- 键盘的 Enter 键本身（不是 `Char(13)`）：Mac 版两者走同一个 `insertNewline`，第 72 步的界面测试测过。

## 这一步新增・修改的文件

- `macos/docs/phase5-step98.md`（本文件）
- `macos/tools/compare98/probe98.js`（ひな形）・`make_variants98.py`（生成 4 种设定的宏）・`compare98.py`（比较）・`windows-reference/`（保存的原版输出）
- `macos/app/Tests/MacroSamples/WindowsCompare98A.js`・`WindowsCompare98I_0Base.js`・`_1InsSpace.js`・`_2IgnoreOff.js`・`_3UndoSep.js`（新增）
- `macos/app/Tests/Step64DumpTests.swift`：Compare98 的宏也在停住时中断（10 分钟）
- `.github/workflows/build-macos.yml`：compare98-windows（只在 refresh_windows・refresh_windows98 时）・compare98-mac・compare98-report
