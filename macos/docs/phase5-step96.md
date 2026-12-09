# 第 96 步：第 15 次全面对照的差异表（锁定・矩形中的移动命令、対括弧、滚动・滚轮・2 行移动）

这一步只对照，不改 App 的代码（只加了对照用的宏・CI 任务・保存的原版输出）。

建議（最后一列）：**要修**＝下一步（第 97 步）修；**可接受**＝不必改。
影響：**中**＝常用的操作就会碰到；**低**＝少用的操作・边角情况・宏才看得到的值。

## 怎么对照的

1. **范围**：
   - 第 95 步审查时记下的旧差异：原版 ブックマーク次/前・対括弧・変更行次/前・移動履歴 前/次・検索開始位置へ戻る・指定行へジャンプ 都用
     `MoveCursorSelecting(…, m_bSelectingLock)`，Up2・Down2 用 `Cursor_UPDOWN(±2, m_bSelectingLock)`，矩形选择锁定中也扩大矩形。
     以前只对照过普通的选择锁定（第 84・88 步），矩形选择锁定中没有对照过。
     検索開始位置へ戻る（SearchStartPos）的开始位置只由检索对话框・インクリメンタルサーチ记下（宏的 SearchNext 不记），宏里它什么也不做，所以没有放进来。
   - 以前的对照（第 64〜94 步）都没有用宏对照过的：**対括弧の検索**（BracketPair）的细节、**カーソル行をウィンドウ上部/中央/下部へ**（CurLineTop・CurLineCenter・CurLineBottom）、
     **ホイール**命令（WheelUp・WheelDown・WheelPageUp・WheelPageDown・WheelLeft・WheelRight・WheelPageLeft・WheelPageRight 和参数 zDelta）、**2 行ずつの上下移動**（Up2・Down2）。
2. 宏 3 个：
   - `WindowsCompare96L`（98 项）：13 个命令（BookmarkNext/Prev、BracketPair 往前・往后・括弧后面、GoModifyLineNext/Prev、Up2、Down2、MoveHistPrev/Next、Jump 往下・往上）
     × 6 种开始状态（没有选择・不锁定的选择・选择锁定・宽 0 的选择锁定・矩形锁定・宽 0 的矩形锁定），记录执行后和再按一次 Down 后的光标・选择；
     找不到时（BookmarkNext・BracketPair・Up2・Down2）锁定・矩形是否留着。
   - `WindowsCompare96B`（129 项）：BracketPair 的 49 种见本（光标在括号上・括号后・括号里・行头・行末、嵌套、不同种类混在、没闭合、TAB、全角、サロゲートペア、
     跨行・空行、改行码（CRLF・LF・最后一行没有改行）、字符串和注释里）、括号 18 种＋不是括号的 4 种 × 3 个位置、300 行外的对括号（画面外也找）、折返 10 桁、C/C++ 类型、上書き模式、选择中、全选、空文书。
   - `WindowsCompare96V`（248 项）：200 行的见本、画面 27 行。CurLineTop/Center/Bottom × 11 个位置（文头・文末附近・折返）、
     滚轮 31 种（zDelta 0・120・240・360・40・60・60×2・60×4・30×4・-120・1200・12000、往上、方向反过来、ページ、横）× 6 个画面位置、选择中・锁定中・折返・短文书，
     Up2・Down2 的 20 种（文头・文末・列的记忆・短行・长行・光标移出画面上下・折返・TAB・全角・选择・上書き）。
3. Windows 版（官方 sakura.exe v2.4.3）在 CI 上跑（workflow_dispatch `refresh_windows96`，审查后改了宏重跑：run 48199807222），输出存进
   `macos/tools/compare96/windows-reference/`；Mac 版是 `compare96-mac`（Step64DumpTests.testMacros，一个宏一个宏分开跑），比较是 `compare96/compare96.py`。

## 宏的用时

| 宏 | Windows 原版 | Mac 版 |
| --- | --- | --- |
| WindowsCompare96B | 5.3 秒 | 0.3 秒 |
| WindowsCompare96L | 3.1 秒 | 0.5 秒 |
| WindowsCompare96V | 0.6 秒 | 1.0 秒 |
| 合计 | 9.0 秒 | 1.8 秒 |

Windows 是 CI 的 `MACRO-TIME`（含启动 sakura.exe；96L 有 4 次「前方(↓) にブックマークが見つかりません。」消息框），Mac 是 `STEP64-MACRO-TIME`（只算宏本身）。
Windows 是 run 48199807222，Mac 是 run 48194876121（改宏前；96L・96V 的 Mac 用时差不多）。

## 结果概要

| 宏 | 项目数 | 不同 |
| --- | --- | --- |
| WindowsCompare96B | 129 | 0 |
| WindowsCompare96L | 98 | 14 |
| WindowsCompare96V | 248 | 77 |
| 合计 | 475 | 91 |

- **一致的部分**：BracketPair 的全部 129 项（括号 18 种和不算括号的字、嵌套只数同一种、光标后面的括号、サロゲートペア跳过、跨行・画面外・折返・改行码、
  不看字符串和注释）；没有选择・不锁定的选择（解除）・选择锁定（扩大）时的 13 个移动命令；矩形锁定中的 GoModifyLineNext/Prev・Up2・Down2・Jump；
  找不到时锁定・矩形留着；CurLineTop/Center/Bottom 在文书中间和文头附近；Down2・Up2 的列的记忆・文头文末・折返・TAB・全角；
  滚轮 zDelta 0（＝120）和 120 时的行数、ページ（画面 27 行 − 1）、横的滚轮不动光标，**都和原版相同**。
- 差异分成 4 组（番号 1〜4）。

## 差异表

| 番号 | 分類 | 項目 | 原版 | Mac 版 | 対照方法（项数） | 影響 | 建議 |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 1 | 选择 | **矩形选择锁定中**（BeginBoxSelect）的 BookmarkNext/Prev・BracketPair・MoveHistPrev/Next | 矩形从原来的起点扩大到移到的位置（例 `4:3` 的矩形锁定中 BookmarkNext → `sel2(3:8-8:1)`，之后 Down 继续扩大），和 FuncListNext/Prev・Jump 一样 | 矩形没了（`nosel`），只移动光标。`moveCursorSelecting` 在矩形时只 `setCaret`（第 95 步审查指出的地方） | `*.box`・`*.box0`（14） | 低 | 要修（这几个命令改用 `moveCursorSelectingKeepingBox`，或者让 `moveCursorSelecting` 本身在矩形锁定中扩大矩形） |
| 2 | 画面 | **CurLineTop・CurLineCenter** 在文末附近 | `MoveViewTopLine` 只限制不小于 0，不限制上面：画面顶行可以越过最后一页（200 行的文书光标在 199 行时 CurLineTop → 顶行 200；3 行的文书光标在 3 行 → 顶行 3） | 顶行最多到最后一页（177），3 行的文书是 1 | `CurLineTop.top180.*`・`CurLineCenter.top180.at199/at200`・`CurLineTop.short`（6） | 低 | 要修（照原版：让画面能滚到文末后面） |
| 3 | 画面 | **滚轮命令的 zDelta**（WheelUp/Down/PageUp/PageDown 的参数） | `OnMOUSEWHEEL2`：滚 `|zDelta| × 行数 / 120` 行（行数＝WheelScrollLines 3，ページ是画面行数 − 1＝26），余下的量留到下一次（同一个命令、同一个方向时累加，换命令或方向反过来时清零）。例 WheelDown(240) → 6 行，WheelDown(60) → 1 行、再一次 → 再 2 行，WheelDown(12000) → 300 行（到底），WheelPageDown(60) → 13 行 | 参数被忽略，每次固定 3 行（ページ 26 行），没有余量的累加 | `wheel.down240/360/40/60/60x2/60x4/30x4/1200/12000`・`up240/60x2`・`down60up60*`・`pageDown240/60/60x2`・`pageUp240`・`down60page60`（69） | 低 | 要修（照原版的计算；宏和按键分配都用这个命令） |
| 4 | 画面 | 宏里 `SetDrawSwitch(0)` 中的 **Up2・Down2**（光标移到画面外时） | `Cursor_UPDOWN` 用 `MoveCursor(…, GetDrawSwitch())`：描画关着时不滚动画面（顶行 50 时光标移到 49；顶行 10 时光标移到 40，顶行都不变） | 照样滚动（顶行 48；顶行 12・14・16） | `up2.scroll`・`down2.scroll`（2） | 低 | 要修（描画关着时上下移动不滚动；先查 Up・Down 等别的 `Cursor_UPDOWN` 命令是不是也一样） |

## 代码审查（/code-review）

发现 2 个问题，已处理（只改宏，所以重跑了一次原版，上面的数都是重跑后的）：

- `96L` 的 SearchStartPos 6 项：原版的开始位置只由检索对话框・インクリメンタルサーチ记下，宏的 SearchNext 不记，所以原版什么也不做（不锁定的选择也没解除），比不出锁定・矩形的处理。去掉了，在宏的头上写了原因。
- `96V` 的 `down2.scroll`：光标一直在画面里，没有测到往下出画面的情况。改成从画面最下面附近开始（顶行 10，光标 32 → 40）。改后也看到了和 Up2 一样的差异（番号 4）。

## 这次没能对照的地方

- 横的滚动量（WheelLeft/Right・WheelPageLeft/Right）：宏读不到画面左端的桁。只确认了光标不动。
- 移動履歴里哪些命令会记下位置：第 88 步对照过检索・Jump，这次只在锁定的组合里用到 MoveHistSet。
- 対括弧的强调表示（颜色）：宏读不到。第 44 步的界面测试测过 Mac 版。
- 用鼠标的滚轮本身（不是命令）：宏做不到。

## 这一步新增・修改的文件

- `macos/docs/phase5-step96.md`（本文件）
- `macos/app/Tests/MacroSamples/WindowsCompare96L.js`・`WindowsCompare96B.js`・`WindowsCompare96V.js`（新增）
- `macos/tools/compare96/compare96.py`（比较）・`windows-reference/`（保存的原版输出）
- `macos/app/Tests/Step64DumpTests.swift`：Compare96 的宏也在停住时中断（10 分钟）
- `.github/workflows/build-macos.yml`：compare96-windows（只在 refresh_windows・refresh_windows96 时）・compare96-mac・compare96-report
