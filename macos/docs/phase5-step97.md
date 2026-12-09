# 第 97 步：修第 96 步对照找到的差异（矩形锁定中的移动・CurLineTop/Center・滚轮的 zDelta・描画关着时的上下移动）

第 96 步（`phase5-step96.md`）找到的 4 组 91 项差异全部照原版修好。

## 修了什么

| 番号 | 项目 | 原版 | 改之前的 Mac 版 | 怎么修的 |
| --- | --- | --- | --- | --- |
| 1 | 矩形选择锁定中的 ブックマーク次/前・対括弧・移動履歴 前/次（还有差分移動・アウトラインからのジャンプ） | `MoveCursorSelecting(…, m_bSelectingLock)`：矩形从起点扩大到移到的位置 | 矩形消失，只移动光标 | `CursorCommands.swift` 的 `moveCursorSelecting` 本身在矩形锁定中用 `extendBox`。第 89・95 步的 `moveCursorSelectingKeepingBox` 合并进去删掉 |
| 2 | CurLineTop・CurLineCenter 在文末附近 | `MoveViewTopLine` 只限制不小于 0，画面顶行可以越过最后一页 | 顶行最多到最后一页 | 新的 `moveViewTopLine`：需要时把 frame 伸长到能把那一行放到最上面（`overscrollTopRow`），普通的滚动（`scrollRow`＝原版 `ScrollAtV`）・光标移动・手动滚动回到限度内时，frame 恢复原来的大小。CurLineBottom 也用它（结果不变） |
| 3 | 滚轮命令的 zDelta | `OnMOUSEWHEEL2`：滚 `|zDelta| × 行数 / 120` 行（行数 3，ページ是画面行数・桁数 − 1），余量留到同一命令・同一方向的下一次；方向由命令决定 | 参数被忽略，固定 3 行（ページ 26 行） | `wheelCommand(_:zDelta:)`（余量是 `wheelScrollCommand`・`wheelScrollDelta`）。宏的 WheelUp 等把参数传进来（`MacroHost`），按键・菜单是 0（＝120）。真的鼠标滚轮会清掉余量（原版 `OnMOUSEWHEEL2(F_0)`） |
| 4 | 宏 `SetDrawSwitch(0)` 中的 Up2・Down2 | `Cursor_UPDOWN` 用 `MoveCursor(…, GetDrawSwitch())`：描画关着时光标移出画面也不滚动 | 照样滚动 | `moveVertically`（＝`Cursor_UPDOWN`：Up・Down・Up2・Down2・半ページ・ページ・段落等）在描画关着时不让画面跟着光标滚动。另外照原版 `ExecKeyMacroAfter`，宏结束时把描画开关恢复成开始前的值（以前宏里 `SetDrawSwitch(0)` 以后一直留着） |

## 自动测试

- `Step97Tests`（App 单元测试，期待值是原版 `WindowsCompare96L`・`WindowsCompare96V` 的输出，画面 27 行，用 App 一样的带ルーラー的スクロールビュー）：
  - 1：`testBookmarkNextPrevExtendBox`・`testBracketPairExtendsBox`・`testMoveHistoryExtendsBox`・`testLockedAndUnlockedSelectionUnchanged`
  - 2：`testCurLineTopBeyondLastPage`・`testCurLineCenterBeyondLastPage`・`testCurLineTopShortDocument`・`testOverscrollReturnsToLimit`
  - 3：`testWheelDownAmounts`・`testWheelUpAndDirectionChange`・`testWheelPageAmounts`・`testWheelCommandFromMenu`
  - 4：`testUpDown2DoNotScrollWhileDrawSwitchOff`・`testUpDown2ScrollWhileDrawSwitchOn`（宏结束后描画开关恢复）
- 对照：CI 的 `compare96-mac` 跑 3 个宏，和保存的原版输出（`macos/tools/compare96/windows-reference/`）比较。宏和对照项目没有改，所以不重跑原版。
  其他对照（第 64〜94 步）也全部重跑，确认没有新的差异。

## 这一步改的文件

- `macos/app/Sources/CursorCommands.swift`・`EditorTextView.swift`・`MacroHost.swift`・`SplitPanes.swift`・`JSMacro.swift`・`KeyMacro.swift`
- `macos/app/Tests/Step97Tests.swift`（新增）
- `macos/docs/phase5-step97.md`（本文件）
