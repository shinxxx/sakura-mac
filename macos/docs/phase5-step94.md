# 第 94 步：第 14 次全面对照的差异表（アウトライン解析的关数リストマーク・次/前の関数）

这一步只对照，不改 App 的代码（只加了对照用的宏・脚本・CI 任务）。

建議（最后一列）：**要修**＝下一步（第 95 步）修；**可接受**＝不必改。
影響：**中**＝常用的操作就会碰到；**低**＝少用的操作・边角情况・宏才看得到的值。

## 怎么对照的

1. **范围**：以前的对照（第 64〜92 步）都没有用宏对照过「アウトライン解析」「次の関数リストマーク」「前の関数リストマーク」（FuncListNext・FuncListPrev）。
   第 42 步只用每种语言 1 个见本对照过アウトライン的树（名字・层次）。这次：
   - **哪些行是项目**（宏 `WindowsCompare94O`）：原版 `CDlgFuncList::SetDocLineFuncList` 在解析出来的项目的行上做「関数リストマーク」，宏用 `GetLineAttribute(行, 4)` 读。
     11 种类型的见本都加了细节：
     - テキスト：見出し記号的全部种类（全角・半角数字、`(1)`/`(a)`/`(A)`、丸数字・○数字・罗马数字・括号数字・漢数字・`第`）、字下げ（全角空格・半角空格・TAB）、不是见出しの行、很长的行、CR/LF 混在、空文书。awk 类型也是テキスト。
     - C/C++（无题＝自动认识）：K&R、函数指针、注释和 `#if 0` 里的、宏、`namespace`・`class`・`template`・`operator()`・lambda・`extern "C"`・function-try-block、字符串里的括号、嵌套的类、`::global`。
     - C/C++ 存成 `.c`・`.cpp`・`.h`・`.hpp`・`.cxx`（原版按扩展名选 C 或 C++ 的解析）：大域的声明・K&R・`const` 声明只在 C++ 时是项目。
     - Java（package・内部类・enum・匿名类・lambda・泛型・注释）、Python（嵌套 def・decorator・async・多行参数・三引号字符串里的・行继续）、Perl（`sub` 的各种写法・`package`・`__END__`・POD）、
       Visual Basic（Sub/Function/Property/Declare/Static/Class/Module/Interface・注释・`Rem`・行继续）、PL/SQL（PACKAGE・BODY・小写・注释・多行・DECLARE 里的・字符串里的）、
       COBOL（DIVISION・SECTION・段落・注释行・没有序号・B 区域）、アセンブラ（标签・proc/endp・注释・字符串）、HTML（h1〜h6・大写・注释里的・多行・`<h7>`・一行两个）、TeX（part〜subparagraph・`*`・注释・`[short]`・字下げ・行中・下一行的 `{}`）。
   - **别的解析方法**（宏 `WindowsCompare94X`，头上的 `SAKURA-INI` 改类型的「アウトライン解析方法」）：階層付きテキスト（WZ）・Erlang・XML・C・C++，和改过的見出し記号（`#＃>■a`）。
   - **次/前的移动**（宏 `WindowsCompare94F`，30 行的见本，见出し在 3・8・9・15・22・30 行）：
     - 从各处往下/往上连着走（到头时不动＋「前方(↓) に関数が見つかりません。」）、在项目行中间、第一个/最后一个项目、文末。
     - 选择中（解除）、选择锁定中（扩大选择）、矩形选择锁定中、上書き模式、折返 10 桁时（跳到逻辑行头，从折返的第 2 段往上）。
     - **编辑后标记怎么动**（25 项）：上面插行・撤销・重做、删标记行、和上一行连接、和下一行连接、在行头/中间/行末按 Enter、行中输入、删掉见出し字、复制行、剪切粘贴、
       剪切行・行模式粘贴、全部置换（普通・正则换行）、排序、缩进、大写、全选后替换、插行后再走、删最后的标记行。
     - 解析し直すかどうか：新写的见出し没有标记、`Outline(0)`（开着同一种时不解析）、`Outline(1)`（SHOW_RELOAD，重新解析）、`Outline(2)` 两次、换类型、ブックマーク一覧（不改标记）。
     - 没有标记时（空文书・没有见出し）。
   - `WindowsCompare94FA`＝`94F` 加「先頭（末尾）から再検索する」（`bSearchAll=1`，`compare94/make94.py` 生成）：到头时从另一头接着找。
2. 宏 4 个（94O 31 项、94X 7 项、94F 73 项、94FA 62 项，共 173 项，含消息框的记录）。
3. Windows 版（官方 sakura.exe v2.4.3）在 CI 上跑（workflow_dispatch `refresh_windows94`，run 48133733188），输出存进
   `macos/tools/compare94/windows-reference/`；Mac 版是 `compare94-mac`（Step64DumpTests.testMacros，一个宏一个宏分开跑），比较是 `compare94/compare94.py`。
4. 每个见本的解析：先用另一种类型（Visual Basic，VB 的见本用テキスト）解析一次，再换回目标类型解析。因为 `Outline(0)` 在开着同一种アウトライン时只激活窗口、不重新解析（两边都是这样），
   这样两边都一定重新解析，不受 `Outline` 参数的差异（番号 2）影响。

### 对照中途做的事

- 原版的アウトライン解析窗口（IDD_FUNCLIST，浮动时是 #32770）会被 CI 的 `windows-macro.ps1` 当成消息框关掉并记录。改成跳过有 TreeView IDC_TREE_FL（1137）的窗口。
- `compare73/apply_ini73.py` 在 Windows 的 CI（标准输出是 cp1252）打印 `＃` 时出错，94X 没跑。改成表示不了的字用 `\uXXXX` 打印。

## 宏的用时

| 宏 | Windows 原版 | Mac 版 |
| --- | --- | --- |
| WindowsCompare94O | 2.6 秒 | 2.3 秒 |
| WindowsCompare94X | 1.2 秒 | 0.2 秒 |
| WindowsCompare94F | 14.4 秒 | 0.9 秒 |
| WindowsCompare94FA | 2.1 秒 | 0.8 秒 |
| 合计 | 20.3 秒 | 4.2 秒 |

Windows 是 CI 的 `MACRO-TIME`（含启动 sakura.exe；94F 有 11 次「見つかりません」消息框，CI 的脚本每次要 0.6 秒左右才关掉，所以长），Mac 是 `STEP64-MACRO-TIME`（只算宏本身）。
Windows 是 run 48133733188，Mac 是 PR 121 的 run 48136974735。

## 结果概要

| 宏 | 项目数 | 不同 |
| --- | --- | --- |
| WindowsCompare94O | 31 | 0 |
| WindowsCompare94X | 7 | 0 |
| WindowsCompare94F | 73 | 3 |
| WindowsCompare94FA | 62 | 3 |
| 合计 | 173 | 6 |

- **一致的部分**：11 种类型和 WZ・Erlang・XML・C・C++ 的全部见本里哪些行是项目（按扩展名分 C・C++ 也一样）、改过的見出し記号；
  FuncListNext/Prev 的移动（连着走、到头不动、「先頭（末尾）から再検索する」时绕回来、项目行中间、文末、折返）、选择中解除、选择锁定中扩大、上書き模式、
  编辑后标记跟着行走的全部 25 项（含撤销・重做・连接・分行・置换・排序）、新写的见出し没有标记、`Outline(0)` 不重新解析、换类型・ブックマーク一覧、
  没有标记时的消息框，**都和原版相同**。
- 差异分成 2 组（番号 1〜2）。94F・94FA 是同样的 3 项。

## 差异表

| 番号 | 分類 | 項目 | 原版 | Mac 版 | 対照方法（项数） | 影響 | 建議 |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 1 | 次/前の関数 | **矩形选择锁定中**（BeginBoxSelect）FuncListNext/Prev | 矩形选择从原来的位置扩大到跳到的行头（`4:2` 下 1 右 1 后 Next → `sel2(4:8-8:1)`，Prev → `sel2(9:1-13:15)`），和普通的选择锁定一样用 `MoveCursorSelecting(…, m_bSelectingLock)` | 矩形选择没了（`nosel`），只移动光标 | `sel.box`・`sel.boxPrev`（2 宏各 2，4） | 低 | 要修 |
| 2 | アウトライン | 宏的 **`Outline(1)`**（SHOW_RELOAD） | 开着同一种アウトライン时也重新解析（新写的见出し第 5 行有了标记 → `7:3,5,…`） | 参数被忽略，和 `Outline(0)` 一样只激活窗口，不重新解析（`6:3,9,…`） | `re.outline1`（2 宏各 1，2） | 低 | 要修（照原版：宏的参数 0＝SHOW_NORMAL、1＝SHOW_RELOAD、2＝SHOW_TOGGLE） |

## 代码审查（/code-review）

发现 1 个问题，已处理（只改宏，改了宏所以重跑了一次原版，上面的数都是重跑后的）：

- `94O` 的按扩展名（`.c`・`.cpp`・`.h`…）和 `94X` 的 C・C++ 的见本，在原版 `MakeFuncList_C` 里 C 和 C++ 走一样的路，结果全部相同，比不出按扩展名选错。
  加了大域的声明（`int proto(int a);`）・K&R 的定义・`const`/`throw()` 的声明（C++ 时是项目，C 时不是），去掉了和 `.c` 一样的 `.C`。重跑后原版的 C 和 C++ 果然不同（`.c` 8 项，`.cpp` 9 项）。

另外两点确认后不改：`94F` 的「没有标记时」4 项原版没有出消息框（Mac 版也没有，结果相同）；`re.outline2`（`Outline(2)` 两次）原版第 2 次也没有重新解析，两边相同，这项照原样记录原版的行为。

## 这次没能对照的地方

- アウトライン的**树的内容**（名字・层次・排序）：宏读不到。第 42 步用每种语言的见本对照过（`outline-windows`），这次没有加。
- ルールファイル（OUTLINE_FILE）・プラグイン的解析：两边的文件路径不同，默认也没有设定。
- アウトライン窗口里的操作（双击跳转、ドッキング、自動的に閉じる）：宏操作不了。第 41・42 步的界面测试（`OutlineTests`）测过 Mac 版。
- 状态栏的消息（「先頭から再検索しました」等）：宏读不到。

## 这一步新增・修改的文件

- `macos/docs/phase5-step94.md`（本文件）
- `macos/app/Tests/MacroSamples/WindowsCompare94O.js`・`WindowsCompare94X.js`・`WindowsCompare94F.js`（新增）・`WindowsCompare94FA.js`（新增，`compare94/make94.py` 从 94F 生成）
- `macos/tools/compare94/compare94.py`（比较）・`make94.py`・`windows-reference/`（保存的原版输出）
- `macos/tools/macro/windows-macro.ps1`：不关アウトライン解析的窗口
- `macos/tools/compare73/apply_ini73.py`：cp1252 表示不了的设定值也能打印
- `macos/app/Tests/Step64DumpTests.swift`：Compare94 的宏也在停住时中断（10 分钟）
- `.github/workflows/build-macos.yml`：compare94-windows（只在 refresh_windows・refresh_windows94 时）・compare94-mac・compare94-report，check-encoding 里检查 94FA 是不是从 94F 生成的
