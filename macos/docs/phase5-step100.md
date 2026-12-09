# 第 100 步：第 17 次全面对照的差异表（输入的路径 Char・CharIme・InsText、特别字符上的编辑）

这一步只对照，不改 App 的代码（只加了对照用的宏・CI 任务・保存的原版输出）。

建議（最后一列）：**要修**＝下一步（第 101 步）修；**可接受**＝不必改。
影響：**中**＝常用的操作就会碰到；**低**＝少用的操作・边角情况・宏才看得到的值。

## 怎么对照的

1. **范围**：以前的对照（第 64〜98 步）输入几乎都用 `Char`（原版 `Command_WCHAR`）。原版还有另外两条输入的路：
   - `CharIme`（原版 `Command_IME_CHAR`）：上書きモードで入力法を確定したとき（`WM_IME_CHAR`）。上位バイトが 0 の文字（`}`・`é`・改行など）は `Command_WCHAR` に回る。
   - `InsText`（原版 `Command_INSTEXT`）：挿入モードで入力法を確定したとき（`WM_IME_COMPOSITION` → `F_INSTEXT_W`，`CEditView.cpp`）。
   特别的字（サロゲートペア・異体字セレクタ・結合文字・ZWJ の絵文字・国旗・半角カナの濁点・制御文字・幅のない文字）上的编辑也只在第 77 步看过一部分光标移动。这次做全：
   - **输入的路径**（`WindowsCompare100I_*`，87 项）：全角字的 CharIme・InsText・Char × 位置（行中・行末・行头・TAB 前・EOF 的行・空文书・折返）、
     选择（正・反・跨行）・矩形选择（普通・宽 0・超过短行）・行末より右；上書きモード（半角上・全角上・TAB 上・行末・EOF・连续 3 字・TAB 前・改行前・选择・矩形・行末より右、
     Char 的半角⇔全角、InsText、全角空白）；CharIme 的上位字节为 0 的字（`x`・`é`・`ā`・CR・LF・TAB）；
     C/C++ 的 `}`・`{`・`:`・改行用 Char・CharIme・InsText・全角 `｝` 输入（スマートインデント・オートインデントがかかるか）；サロゲートペアを半分ずつ Char・CharIme；取り消しの単位。
     同一个宏用 4 种设定跑（`macos/tools/compare100/make_variants100.py` 从 `probe100.js` 生成）：既定・「文字幅に合わせてスペースを詰める」・「改行は上書きしない」关・「矩形入力で選択範囲を削除」。
   - **特别字符上的编辑**（`WindowsCompare100C`，760 项）：10 种文本（😀・𠮷、葛󠄀（U+E0100）、か゚・é（e+U+0301）、👨‍👩‍👧、🇯🇵、❤️（U+FE0F）、ｶﾞｷﾟ、U+0001・U+200B・U+FEFF、TAB 和绘文字、CR・LF・CRLF 混在的文书），
     每个逻辑桁（UTF-16 单位，也放在サロゲート的中间）MoveCursor 后着落的位置，和 Delete・DeleteBack・Right・Left・Right_Sel（选中的字）・SelectWord・上書きの Char(x)・InsText(|)・改行的结果（全文・光标・选择）。
2. Windows 版（官方 sakura.exe v2.4.3）在 CI 上跑（workflow_dispatch `refresh_windows100`，run 48273687820），输出存进
   `macos/tools/compare100/windows-reference/`；Mac 版是 `compare100-mac`（Step64DumpTests.testMacros，一个宏一个宏分开跑），比较是 `compare100/compare100.py`。

## 宏的用时

| 宏 | Windows 原版 | Mac 版 |
| --- | --- | --- |
| WindowsCompare100C | 7.9 秒 | 2.7 秒 |
| WindowsCompare100I_0Base | 1.1 秒 | 0.7 秒 |
| WindowsCompare100I_1FixMode | 1.1 秒 | 0.7 秒 |
| WindowsCompare100I_2CRLF | 1.1 秒 | 0.7 秒 |
| WindowsCompare100I_3BoxDelete | 1.1 秒 | 0.8 秒 |
| 合计 | 12.3 秒 | 5.6 秒 |

Windows 是 CI 的 `MACRO-TIME`（含启动 sakura.exe），Mac 是 `STEP64-MACRO-TIME`（只算宏本身）。都是 run 48273687820。

## 结果概要

| 宏 | 项目数 | 不同 |
| --- | --- | --- |
| WindowsCompare100C | 760 | 62 |
| WindowsCompare100I_0Base | 87 | 6 |
| WindowsCompare100I_1FixMode | 87 | 6 |
| WindowsCompare100I_2CRLF | 87 | 7 |
| WindowsCompare100I_3BoxDelete | 87 | 7 |
| 合计 | 1108 | 88 |

- **一致的部分**：全角字的 CharIme・InsText・Char 在所有位置・选择・矩形・行末より右・折返的结果和撤销；上書きモード（含「文字幅に合わせてスペースを詰める」）；
  CharIme 的上位字节为 0 的字走 `Command_WCHAR`（CharIme 的 `}` 也スマートインデント、CR 也オートインデント）；InsText 的 `}`・`{`・`:`・改行都**不**スマートインデント・不オートインデント；
  上書きモード的 InsText 不上書き（插入）；特别字符上的 Delete・DeleteBack・Right・Left・SelectWord・上書き・InsText・改行的文本和光标（逻辑位置）、选中的字，**都和原版相同**。
- 100C 的 62 项全是**选择范围的排版桁**（`GetSelectColmFrom/To`，像素单位）不同，即字的显示宽度（番号 5・6）。文本・光标・选中的字都一致。

## 关于「输入法确定的一个 `}` 也スマートインデント」（第 72 步以来的行为）

原版的源码（`CEditView::DispatchEvent` 的 `WM_IME_COMPOSITION`）：**挿入モード**确定的文字走 `F_INSTEXT_W`（`Command_INSTEXT`），不做スマートインデント；
**上書きモード**确定的文字一个一个走 `WM_IME_CHAR` → `Command_IME_CHAR`，`}` 这样上位字节为 0 的字转到 `Command_WCHAR`，会スマートインデント。
宏的对照也确认了：`InsText('}')` 不缩进（`cpp.insClose`），上書き的 `CharIme('}')` 缩进（`cpp.imeCloseOvr`），两边一致。
Mac 版的宏这两条都和原版一致，但**真的输入法确定**时（`EditorTextView.insertText`）不分挿入・上書き都走スマートインデント，挿入モード和原版不同（番号 1）。

## 差异表

| 番号 | 分類 | 項目 | 原版 | Mac 版 | 対照方法（项数） | 影響 | 建議 |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 1 | 编辑 | **挿入モード**用输入法确定 `}`・`{`・`(`・`)`・`:`（C/C++・Java） | `F_INSTEXT_W`：不做スマートインデント | `insertText` 一个字的确定也做スマートインデント | 原版源码 ＋ 宏 `cpp.insClose` 等（InsText 两边一致） | 低 | 要修（有未确定文字时的确定走 InsText 的路，不缩进；上書きモード照旧） |
| 2 | 宏 | 键盘宏记录**挿入モード**的输入法确定 | 一次确定记成一个 `InsText('あい')`（`F_INSTEXT_W` 可记录） | 一个字一个 `CharIme(…)` | 原版源码（`CSMacroMgr::CanFuncIsKeyMacro`・`CEditView.cpp`） | 低 | 要修（挿入モード记 InsText，上書きモード照旧记 CharIme） |
| 3 | 宏 | `Char`・`CharIme` 把サロゲートペア分两次输入（`D83D`、`DE00`） | 两半合成 1 个字 😀；只给一半时那一半照样进文书 | 每一半都变成 U+FFFD（2 个 �） | `sur.charPair`・`sur.imePair`・`sur.imePairOvr`・`sur.charHigh`・`sur.imeHigh`・`sur.imeLow`（4 种设定 × 6＝24） | 低 | 要修（前一半先留着，和后一半合成 1 个字；只有一半时 U+FFFD 可接受） |
| 4 | 编辑 | 「改行は上書きしない」关，上書きモード在**行末より右**输入 | 用空白填到光标后，把改行也上書き掉（下一行接上来）：`abcdef   ああいうえ` | 只填空白插入，不删改行 | `ovr.imeBeyondEol`（CRLF 设定 × 1） | 低 | 要修（`DelCharForOverwrite` 的 `bEol` → `Command_DELETE`） |
| 5 | 显示 | サロゲートペア的字（😀・𠮷・👨‍👩‍👧）・国旗的 Regional Indicator 的宽度 | 代替字体实测的像素：😀 12、𠮷 13、🇯・🇵 各 3〜4（半角 7） | 一律全角 2 格（14） | 100C 的 `sur`・`zwj`・`flag`・`tab` 的 rsel・word（49） | 低 | 可接受（原版是 Windows 的代替字体的宽度，不是整格，Mac 画彩色绘文字要 2 格；ＭＳ ゴシック的表（第 59・76 步）只含 BMP） |
| 6 | 显示 | 制御文字 U+0001 的宽度 | 13（几乎全角） | 7（半角） | 100C 的 `ctrl` 的 rsel・word（13，后面的字的位置跟着错开） | 低 | 要修（BMP 的制御文字 U+0001〜U+001F（TAB 等以外）也照原版实测的宽度，加进 charwidth 的表） |
| 7 | 编辑 | 「矩形入力で選択範囲を削除」开，上書きモード在宽 0 的矩形上输入后撤销 | 撤销后光标在矩形的开始（`3:1`） | 光标在 `1:3` | `ovr.charBoxZero`（BoxDelete 设定 × 1） | 低 | 要修 |

## 代码审查（/code-review）

没有发现问题（CLAUDE.md 的规则（Windows 版的任务平时不跑、和保存的数据比）・生成脚本和 4 种设定的键・CI 任务的连接・宏的记录方法・文档的数字和保存的原版数据都核对过）。

## 这次没能对照的地方

- 真的输入法（未确定文字・变换・再変換）：宏做不到。番号 1・2 是看原版源码找的，第 101 步修的时候用界面测试（`setMarkedText`→`insertText`）确认。
- 字的显示宽度是 CI 的 Windows 上的字体（ＭＳ ゴシック和代替字体）的结果，用户 Windows 上的字体不同时原版也会变。
- 第 69・71・73 步列出的限制（浮动面板・印刷・外部程序）同样适用。

## 这一步新增・修改的文件

- `macos/docs/phase5-step100.md`（本文件）
- `macos/tools/compare100/probe100.js`（ひな形）・`make_variants100.py`（生成 4 种设定的宏）・`compare100.py`（比较）・`windows-reference/`（保存的原版输出）
- `macos/app/Tests/MacroSamples/WindowsCompare100C.js`・`WindowsCompare100I_0Base.js`・`_1FixMode.js`・`_2CRLF.js`・`_3BoxDelete.js`（新增）
- `macos/app/Tests/Step64DumpTests.swift`：Compare100 的宏也在停住时中断（10 分钟）
- `.github/workflows/build-macos.yml`：compare100-windows（只在 refresh_windows・refresh_windows100 时）・compare100-mac・compare100-report
