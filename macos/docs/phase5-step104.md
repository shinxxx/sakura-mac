# 第 104 步：第 19 次全面对照的差异表（文字的变换表・コード変換・ソートの順・TAB と文字の幅）

建議（最后一列）：**要修**＝修；**可接受**＝不必改。
影響：**中**＝常用的操作就会碰到；**低**＝少用的操作・边角情况・宏才看得到的值。

## 怎么对照的

1. **范围**：第 56・57 步对照过变换・排序的命令在各种选择（普通・反向・多行・矩形・没有选择）下的动作，但每种变换只用了几个字。
   这次换个方向，**按字**对照原版的变换表（原版 `CConvert_*`・`CStringRef_comp`）：
   - **文字ごとの変換**（320 项）：10 种变换（ToLower・ToUpper・ToHankaku・ToHankata・ToZenKata・ToZenHira・HanKataToZenKata・HanKataToZenHira・ToZenEi・ToHanEi）
     × 1001 个字（ASCII・Latin-1・拉丁扩展 A・希腊・西里尔・标点和符号・箭头・`−`・①〜⑳・Ⅰ〜Ⅻ・CJK 的符号・平假名・片假名・片假名扩展・㌀〜㌃・半角／全角形）。
     一个字一个字用 TAB 隔开放在一行里，全选后变换，每 32 个字一项，记下变了的字（16 进）。
   - **浊点・半浊点的组合**（380 项）：`ｶﾞ`・`ﾊﾟ`・`ｳﾞ`・`ﾜﾞ`・`ｦﾞ`・`ｱﾞ`・单独的 `ﾞ` `ﾟ`・`ｶﾞﾞ`・`ﾞｶ`・中间有空白・长音・结合用的 U+3099／U+309A（平假名・片假名・半角）・
     `ヴ` `ゔ` `ヷ` `ヺ`・`ゝゞヽヾ`・小写的 `ヵヶゕゖ`・`゛゜`・`ッっｯ`・`ヰヱヮゐゑゎ`・带重音的拉丁字母・希腊字母・`¥` `￥` `＼`・波浪线・引号・各种横线・空白・
     サロゲートペア（𠮷・😀），38 种 × 10 种变换，记变换后的文字・光标・选择。
   - **コード変換**（136 项）：11 种（AutoToSJIS・JIStoSJIS・EUCtoSJIS・CodeCnvUNICODEtoSJIS・CodeCnvUNICODEBEtoSJIS・UTF8toSJIS・UTF7toSJIS・SJIStoJIS・SJIStoEUC・SJIStoUTF8・SJIStoUTF7）
     × 7 种文字列（日文・英数・半角假名・①Ⅱ㈱～∥－￢・SJIS 里没有的字（é€丂𠮷）・TAB・全角空白・`\`・`~`・空），SJISto* 的结果再用对应的 *toSJIS 和 AutoToSJIS 转回来（往复）；
     只选一部分时的变换・撤销・没有选择时。
   - **ソートの順・マージ**（41 项）：1 个字的行（ASCII 全部・假名・全角・汉字・全角空白・`¥`・`é`・サロゲートペア・`～` `〜`・`ー` `ｰ`）和
     大小写・数字・前后的空白和 TAB・日文・空行・重复的行，SortAsc・SortDesc 以后 Merge；最后一行没有改行时；改行コード不同的行。
   - **TAB→空白・空白→TAB 和文字的宽度**（8 项）：TAB 前面是不同宽度的字（全角・半角假名・あいまい幅的 `─` `※` `①`・サロゲートペア・制御文字・NBSP・全角空白・`ｶﾞ`），TAB 幅 4・8。
2. Windows 版（官方 sakura.exe v2.4.3）在 CI 上跑（workflow_dispatch `refresh_windows104`，run 48461029403），输出存进
   `macos/tools/compare104/windows-reference/`；Mac 版是 `compare104-mac`（Step64DumpTests.testMacros），比较是 `compare104/compare104.py`。

## 宏的用时

| 宏 | Windows 原版 | Mac 版 |
| --- | --- | --- |
| WindowsCompare104T | 19.1 秒 | 4.6 秒 |

Windows 是 CI 的 `MACRO-TIME`（含启动 sakura.exe，run 48461029403），Mac 是 `STEP64-MACRO-TIME`（只算宏本身，PR 131 的 CI run 48466187213）。

## 结果概要

| 宏 | 项目数 | 不同 |
| --- | --- | --- |
| WindowsCompare104T | 896 | 10 |

- **一致的部分**：1001 个字的 10 种变换全部一致（变了的字的组合 81 项也一样）；浊点・半浊点・结合文字的组合（`ｶﾞ`→`ガ`・`ｳﾞ`→`ヴ`・`ﾜﾞ`→`ヷ`・U+3099 的处理・单独的 `ﾞ`・`ヴ`→`ｳﾞ` 等）；
  コード変換 11 种的结果・往复・自动判别・「変換でエラーが発生しました」的消息（7 次）・只选一部分时・撤销；
  排序的顺序（按 UTF-16 的码位，サロゲートペア在 U+D800 的位置）・Merge 的结果和消息；最后一行没有改行时不排序；改行コード跟着行走；
  TAB→空白・空白→TAB 在所有宽度的字后面（TAB 幅 4・8）。
- 不同的 10 项都是番号 2（可接受）。
- 对照的途中发现番号 1（Mac 版的宏不能用命令名作对象的键），这一步就修了。

## 差异表

| 番号 | 分類 | 項目 | 原版 | Mac 版 | 対照方法（项数） | 影響 | 建議 |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 1 | 宏 | JScript 宏里对象的键是宏命令的名字（例 `{ SJIStoJIS: "JIStoSJIS" }`） | 普通的对象的键 | 语法错误（`Unexpected token ':'`），宏一行也不执行：Mac 版为了让不加括号的命令名（`Undo;`）也能调用，在名字后面加 `()`，对象的键也加上了 | 第一次 CI 的 compare104-mac（宏只输出了错误） | 低 | **已修**（这一步：`{` 或 `,` 后面、`:` 前面的名字不加 `()`；三项运算符 `a ? Undo : Redo` 和 `case GetCharCode:` 照旧当作调用。`core/api/Macro.cpp` `PrepareJScriptMacro`，测试 `MacMacroTest.PrepareJScriptMacro`） |
| 2 | 显示 | 含绘文字（😀）的行的选择范围的桁（`GetSelectColmTo`） | 47 等（Windows 的代替字体的像素宽度） | 50 等（彩色绘文字 2 格） | `combo.sur.*`（10） | 低 | 可接受（第 100 步番号 5 同样的原因：变换的结果・光标都相同，只是绘文字的宽度） |

## 测试的结果

- GitHub CI（run 48471104455，提交 b7cd8ea）：全部通过。
- 用户的 Mac（`macos/tools/run-tests.sh`，b7cd8ea）：核心库 1670 项、App 单元测试和界面测试 1109 项全部通过（跳过 11 项）。

## 代码审查（/code-review）

没有发现问题（新的规则在三项运算符・`case`・`Editor.` 后面照旧加 `()`，ES3 的写法、CI 任务的名字和依赖、测试的期待值都核对过）。只把工作流里多出来的一行注释（第 46 步的说明出现了两次）删了。

## 这次没能对照的地方

- 变换命令在折返し行・矩形选择中的动作：第 57 步已对照过，这次只用全选。
- `Base64Decode`・`Uudecode`（保存文件的对话框）：Mac 版用保存面板，宏里不能操作。
- 外部的文字コード（CP932 以外的代码页）：Mac 版用核心库的变换表，第 1 阶段的往复测试（`phase1-roundtrip.md`）已对照过。

## 这一步新增・修改的文件

- `macos/docs/phase5-step104.md`（本文件）
- `macos/app/Tests/MacroSamples/WindowsCompare104T.js`（新增）
- `macos/tools/compare104/compare104.py`（比较）・`windows-reference/`（保存的原版输出）
- `macos/app/Tests/Step64DumpTests.swift`：Compare104 的宏也在停住时中断（10 分钟）
- `.github/workflows/build-macos.yml`：compare104-windows（只在 refresh_windows・refresh_windows104 时）・compare104-mac・compare104-report
- `macos/core/api/Macro.cpp`・`macos/core/tests/test-mac-macro.cpp`：番号 1
