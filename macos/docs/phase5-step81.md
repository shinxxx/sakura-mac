# 第 81 步：宏的运行速度提到原版的水平

第 79 步的对照宏（`WindowsCompare79N.js`・`WindowsCompare79F.js`，各有几万个编辑・移动命令）在 Windows 原版的 CI 上两本合计约 18 秒，
Mac 版每本要 13〜23 分钟。在用户的 Mac 上跑基准测试并用 `sample` 做性能分析，找到 4 个原因，全部修掉。

## 原因和修改

| 番号 | 原因（实测） | 修改 | 改的地方 |
| --- | --- | --- | --- |
| 1 | 宏跑过「キャンセル確認待ち時間」（默认 10 秒）、「マクロ実行中・・・」窗口弹出以后，每个命令・函数要多等约 0.05 秒（每次 50〜90 ms）。窗口的模态会话（`NSApp.runModalSession`）里的运行循环处理掉了唤醒用的输入源（以前它的 perform 什么也不做），请求只能等到 0.05 秒的期限。对照宏几乎全程都在这个状态，这是 CI 慢 50〜100 倍的主要原因 | 请求在输入源的 perform 里直接执行（不管哪个运行循环处理了它） | `JSMacro.swift`：`drainRequests`・`installWakeSource` |
| 2 | 每次编辑都调用 `updateRuler`，标尺的高度・间隙各读一次 `EditorCore.commonSetting`，而它每次都把整个共通設定写成 profile 再取一项（编辑命令约 80% 的时间）。画面描画时的光标形状（`nCaretType`）也一样 | `EditorCore.cachedCommonSetting`：记住值，`setCommonSetting(s)`・启动・结束时（桥接层的 `commonSettingsGeneration` 变了）重读 | `RulerView.swift`・`ModeCommands.swift`・`EditorBridge.h/.mm` |
| 3 | 命令执行完马上回到运行循环，Core Animation 在等待之前提交画面，重画并等显示器的一帧（120 Hz 时 8.3 ms） | 执行完请求后，再等下一个请求 2 ms（宏连续调用命令时不回运行循环）；每 0.05 秒还是回一次，画面和停止窗口不会卡住。原版宏运行中也不处理 WM_PAINT | `JSMacro.swift`：`drainRequests` |
| 4 | 每次编辑都重设窗口标题（`synchronizeWindowTitleWithDocumentName`），整个标题栏重新排列（修完 1〜3 后编辑命令一半以上的时间） | 宏运行中先不更新，宏结束后更新一次 | `SakuraDocument.contentDidChange`・`flushDeferredTitles`，`MacroHost.runningMacroDepth` |

另外：宏的命令名的查找（`MacroCore.findFunctionIgnoreCase` 是不分大小写地从表头开始比较）按名字记住；
脚本线程的 QoS 改成 userInteractive（主线程等它，避免优先级反转，Thread Performance Checker 的警告消失）。

## 每个命令的时间（用户的 Mac，Debug 构建，μs/次）

| 命令 | 修改前 | 修改前（停止窗口弹出后） | 修改后 |
| --- | ---: | ---: | ---: |
| ExpandParameter | 73.5 | 72.5 | 49.0 |
| GetLineStr | 44.0 | 42.5 | 19.5 |
| MoveCursor | 711.5 | 1590 | 51.5 |
| Up・Down | 712.5 | 1361.5 | 48.0 |
| Char＋Undo | 901.5 | 1739.5 | 68.5 |
| InsText＋Undo | 1227.5 | 51209.5 | 73.5 |
| SetClipboard＋GetClipboard | 242.5 | 66927.0 | 242.5 |
| 重设文档（SelectAll・Delete・InsText 等） | 480.5 | 73712.5 | 38.5 |
| 第 79 步的混合 | 489.0 | 90004.5 | 81.5 |

剪贴板是系统的 NSPasteboard（XPC），没有再快的余地。
第 79 步的对照宏在用户的 Mac 上：**79F 1.75 秒、79N 1.65 秒**（以前 CI 上每本 13〜23 分钟），对照结果 0/1924・0/1924。

## 测试

- App 单元测试 `macos/app/Tests/MacroPerfTests.swift`（新增，2 个）：和第 79 步对照同样种类的命令・函数各调用 2000 次（停止窗口弹出的情况 1000 次），
  每次的时间超过上限就失败（上限按 Debug・CI 的机器留几倍的余量）。`testJScriptMacroCallSpeedWithCancelPanel` 把「キャンセル確認待ち時間」设成 1 秒，确认窗口弹出后也不变慢。
- CI 的 compare79-mac 的限时：作业 120 → 55 分钟，Dump 100 → 40 分钟（构建约 10 分钟＋两本各 10 分钟的停住判断）；`Step64DumpTests` 的 Compare79 停住判断 40 → 10 分钟。

另外在 CI 上发现第 5 个原因：CI 上 App 在后台，主线程的 QoS 是 Utility，比脚本线程（userInteractive）低，
Debug 的 Thread Performance Checker 每个命令都打印一次警告和调用栈（一本宏 1.5 万次），对照宏每本还要 2〜4 分钟。
脚本线程改成和当时的主线程相同的 QoS（`JSMacroRunner.currentQualityOfService`），加了 `testScriptThreadHasMainThreadQoS`。

## 结果

- CI（PR 108，run 47751794185）：**compare79-mac 的 testMacros 8.3 秒**（79F・79N 两本合计。Windows 原版约 18 秒，以前每本 13〜23 分钟）；
  compare79-report **79N 0/1924・79F 0/1924**；compare64・69・71・73・75・77 照旧全部 0 差异。App 单元测试・界面测试・核心库测试全部通过。
- CI 上的 MacroPerfTests（μs/次）：ExpandParameter 55.5・GetLineStr 29.0・MoveCursor 76.5・Char＋Undo 92.5・InsText＋Undo 110.0・剪贴板 305.5・重设文档 61.5・混合 89.5；
  停止窗口弹出后也差不多（剪贴板 517）。剪贴板的上限改成 2000（系统的剪贴板 XPC 揺れ大）。
- 用户的 Mac：run-tests.sh 全部通过（核心库 1654、App 单元・界面测试 969 通过 0 失败）；对照宏 79F 1.86 秒・79N 1.64 秒，0 差异。

## 这一步新增・修改的文件

- `macos/docs/phase5-step81.md`（本文件，新增）
- `macos/app/Tests/MacroPerfTests.swift`（新增）
- `macos/app/Sources/JSMacro.swift`・`RulerView.swift`・`ModeCommands.swift`・`SakuraDocument.swift`・`MacroHost.swift`
- `macos/bridge/include/EditorBridge.h`・`macos/bridge/src/EditorBridge.mm`
- `macos/app/Tests/Step64DumpTests.swift`・`.github/workflows/build-macos.yml`（Compare79 的限时）
