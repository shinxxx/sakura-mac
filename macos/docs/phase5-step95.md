# 第 95 步：修第 94 步对照找到的差异（次/前の関数・宏的 Outline）

第 94 步（`phase5-step94.md`）找到的 2 组 6 项差异全部照原版修好。

## 修了什么

| 番号 | 项目 | 原版 | 改之前的 Mac 版 | 怎么修的 |
| --- | --- | --- | --- | --- |
| 1 | 矩形选择锁定中执行 FuncListNext/Prev | `Command_FUNCLIST_NEXT/PREV` 用 `MoveCursorSelecting(…, m_bSelectingLock)`，矩形选择扩大到跳到的行头 | 矩形选择消失，只移动光标 | `OutlineWindow.swift` 的 `moveToFuncListMark` 改用新的 `moveCursorSelectingKeepingBox`（矩形选择锁定中用 `extendBox`）。第 89 步 Jump 里同样的写法也换成这个函数 |
| 2 | 宏的 `Outline(n)` | `Command_FUNCLIST(lparam1)`：0＝SHOW_NORMAL、1＝SHOW_RELOAD（开着也重新解析）、2＝SHOW_TOGGLE；`switch` 只有 NORMAL・TOGGLE，其他值也重新解析 | 参数被忽略，都当 0 | `MacroHost.swift`：`Outline`（30930）照参数调 `outlineCommand`（`MacroHost.outlineAction`） |

### 宏里的 `Outline(2)`・`OutlineToggle`（关窗口的时机）

参数能用以后，`Outline(2)` 会真的关窗口。但原版浮动窗口是 `SendMessage(WM_CLOSE)`，对话框的默认处理只是 **PostMessage** IDCANCEL，
宏运行中窗口还开着，同一个宏里再一次 `Outline(2)` 也只是再「关」一次、不重新解析（第 94 步 `re.outline2` 原版两次都是 `6:…`）。
Mac 版照这样：从宏关**浮动**的窗口时，等宏结束（或宏里出消息框时）再关（`deferFloatingClose`）。ドッキング中原版是 `DestroyWindow`，马上关，Mac 版也马上关。
键盘・菜单的アウトライン解析(toggle) 照旧马上关（原版的消息循环也马上处理，看不出差别）。

## 自动测试

- `Step95Tests`（App 单元测试，期待值是原版 `WindowsCompare94F` 的输出，选择的桁换算成半角的桁）：
  - `testFuncListNextExtendsBoxSelection`・`testFuncListPrevExtendsBoxSelection`（`sel.box`・`sel.boxPrev`）
  - `testFuncListNextLockedAndUnlockedSelection`（普通的锁定・没锁定的选择照旧）
  - `testOutline0DoesNotReanalyzeSameType`・`testOutline1Reanalyzes`（`re.outline0`・`re.outline1`）
  - `testOutline2TwiceInOneMacro`（`re.outline2`，宏结束后关上，再 `Outline(2)` 重新解析打开）
  - `testOutlineActionMapping`（0・1・2・3 的对应）、`testToggleCommandClosesImmediately`（菜单的 toggle 马上关）
- 对照：CI 的 `compare94-mac` 跑 4 个宏，和保存的原版输出（`macos/tools/compare94/windows-reference/`）比较。宏和对照项目没有改，所以不重跑原版。

## 代码审查（/code-review）

没有发现这次改动带来的错误。处理了 2 个小问题：`Step95Tests` 结束时把 `OutlineWindowController.hidesOnDeactivate` 和 `bAutoCloseDlgFuncList` 恢复原样。

另外指出一个以前就有的地方（这次不改，留给下一轮对照）：原版的 ブックマーク次/前・移動履歴・括弧の対応・アウトラインからのジャンプ・差分移動 等也都用
`MoveCursorSelecting(…, m_bSelectingLock)`，矩形选择锁定中也会扩大矩形；Mac 版的 `moveCursorSelecting` 在矩形时只移动光标。
这些还没有用宏和原版对照过，下一轮对照时加进去确认后再修。
