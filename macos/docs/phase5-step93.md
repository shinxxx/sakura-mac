# 第 93 步：修第 92 步对照找到的差异（タグジャンプ・入力補完）

第 92 步（`phase5-step92.md`）找到的 4 组 13 项差异全部照原版修好。

## 修了什么

| 番号 | 项目 | 原版 | 改之前的 Mac 版 | 怎么修的 |
| --- | --- | --- | --- | --- |
| 1 | 入力補完：有选择（普通选择・选择锁定）时 | `Command_WordDeleteToStart` 先用 `Command_WORDLEFT(true)` 把选择扩到词头再删。选择的起点在词头时选择变空、不删字，候补插在选择的起点（`appe` → `appendixappe`）；选择的另一端在后面时从词头删到那一端再插入（→ `appendixmore`） | 不管选择，把光标左边的词换成候补 | `Hokan.swift`：有选择（不是矩形）时，照原版先执行「単語の左端まで削除」（`wordDeleteToStart`），再在光标处插入候补，放在同一个撤销单位里 |
| 2 | タグジャンプ：行号超出文件末尾 | 跳到文书的最后（最后一行没有换行就是那一行的行末）。原版 `LogicToLayout` 把超出的行放到最后一行的后面，`GetAdjustCursorPos` 再改成最后的位置 | 最后一行，桁照指定 | `TagJump.swift` 的 `jumpToTagPosition`：行超出时跳到 `document.endPosition` |
| 3 | タグジャンプ：相对路径（`tj92.txt(3,5): x`） | 原版的当前文件夹是打开的文件的文件夹，所以能找到 | Mac 版 App 的当前文件夹是 `/`，找不到 | 核心库 `FindTagJump` 加参数 `baseFolder`（这个文书的文件夹）。`sakura_core/util/file.cpp` 的 `IsFileExists`（Mac 版部分）在 `CRelativePathBase` 指定的文件夹里找相对路径（只在这个线程、只在 `FindTagJump` 里有效）；找到的相对路径变成绝对路径。无题的文书照旧找不到 |
| 4 | タグジャンプ：选择锁定中 | 原版 `MYWM_SETCARETPOS`（lParam 0）→ `MoveCursorSelecting(bSelect=false)`：有选择就 `DisableSelectArea`，选择和锁定一起解除 | 锁定留着，选择从原来的位置扩大到跳转处 | `jumpToTagPosition` 不再用大纲用的 `jumpFromOutline`（那个照原版 `PM_SETCARETPOS_KEEPSELECT` 保留锁定），改成照 `MoveCursorSelecting(false)`：有选择就连锁定一起解除；还没有选择的锁定照原版留着 |

タグジャンプバック也经过 `jumpToTagPosition`，原版也是 `MYWM_SETCARETPOS`（lParam 0），所以一样。

## 自动测试

- 核心库：`test-mac-grep.cpp` 的 `TagJumpTest.RelativePathFromBaseFolder`（相对路径・子文件夹・`..`・不存在的文件・没有 baseFolder 时找不到・用完以后基准文件夹恢复）。
- App：`GrepTests.testTagJumpRelativePath`（从保存的文书里的相对路径跳转、无题文书跳不了）、`GrepTests.testTagJumpPositionBeyondEOFAndSelectingLock`（超出末尾・最后有换行时到 [EOF] 行・选择锁定解除・没有选择的锁定保留）、
  `HokanTests.testDecideWithSelection`・`testDecideWithSelectionOther`・`testDecideWithSelectingLock`（三种选择的补完结果・光标・撤销后的光标）。
- 对照：CI 的 `compare92-mac` 跑 4 个宏，和保存的原版输出（`macos/tools/compare92/windows-reference/`）比较。宏和对照项目没有改，所以不重跑原版。

## 对照结果

PR 120 的 CI（run 48104305043）的 `compare92-mac` 和保存的原版输出比较：

| 宏 | 项目数 | 第 92 步的不同 | 这一步的不同 |
| --- | --- | --- | --- |
| WindowsCompare92J | 117 | 4 | 1（见下） |
| WindowsCompare92H | 131 | 3 | 0 |
| WindowsCompare92HC | 131 | 3 | 0 |
| WindowsCompare92HK | 131 | 3 | 0 |
| 合计 | 510 | 13 | 1 |

剩下的 1 项 `j.beyondEOF`（Windows `10:88`，Mac `10:98`）两边都是**最后一行的行末**：这一行是「`%OUT%` 的全路径 + `(50,2): x`」，
Mac 的 `%OUT%` 路径比 Windows 长 10 个字，所以行末的桁不同。没有路径的同样情况 `j.wzBeyondEOF` 两边都是 `11:17`，已经一致。
改宏把桁换成「行末」要重跑原版，不值得，所以照这样接受。

### 宏的用时（Mac 版，STEP64-MACRO-TIME）

| 宏 | 第 92 步 | 这一步 |
| --- | --- | --- |
| WindowsCompare92J | 2.1 秒 | 2.1 秒 |
| WindowsCompare92H | 0.5 秒 | 0.8 秒 |
| WindowsCompare92HC | 0.6 秒 | 0.9 秒 |
| WindowsCompare92HK | 1.1 秒 | 0.6 秒 |
| 合计 | 4.3 秒 | 4.4 秒 |
