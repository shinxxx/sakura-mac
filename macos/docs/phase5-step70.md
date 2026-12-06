# 第 70 步：按第 69 步的差异表修改

第 69 步差异表（`macos/docs/phase5-step69.md`）里「要修」的 39 项，按那里建议的顺序修。
对照用 `macos/tools/compare69/compare69.py` 和保存的原版输出（`macos/tools/compare69/windows-reference/`），这一步没有重跑 Windows 版。

## 各项的结果

| 番号 | 項目 | 结果 | 改的地方 |
| --- | --- | --- | --- |
| 13 | 宏的执行速度 | 修好。宏线程每次调用 Editor 的函数都要等主线程的等待循环最多 0.05 秒醒来，改成用 run loop source 马上叫醒 | `JSMacro.swift` |
| 1 | 撤销后的光标位置 | 修好。撤销回到命令执行前的光标位置（原版 COpeBlk 的光标记录） | 核心库 `SakuraCore.cpp`・`LineEditCommands.swift`・`EditorTextView.swift` |
| 2 | 没有改动的命令也记一步撤销 | 修好 | 同上 |
| 3 | 矩形选择中 InsText | 修好（每一行插入） | `MacroHost.swift`・`EditorTextView.swift` |
| 4 | 矩形选择中带 Shift 的移动 | 修好（继续矩形选择） | `CursorCommands.swift` |
| 5 | 矩形选择中 ReplaceAll | 修好（只在矩形内） | `SearchCommands.swift` |
| 6 | 正则 `\r\n` 的 ReplaceAll | 修好 | 同上 |
| 7 | 零宽匹配后的零宽选择 | 修好 | 同上 |
| 8 | ReplaceAll(`$`) 之后的光标 | 修好 | 同上 |
| 9 | 正则 `\n` 匹配 CRLF 时的选择 | 修好（选择末尾留在同一行，宏里读到 6:37） | 同上 |
| 10 | SelectAll 之后的光标 | 修好（光标不动） | `EditorTextView` |
| 11 | 文件末尾的 Down_Sel・GoNextParagraph_Sel | 修好（零宽选择） | `CursorCommands.swift` |
| 14 | 没有选择时 GetSelectLineFrom 等 | 修好（0） | `MacroHost.swift`・核心库 |
| 15 | ChangeTabWidth 的范围 | 修好（64 以上・负数不接受） | 同上 |
| 16 | ExpandParameter("$n") | 修好（"1"） | 同上 |
| 17 | CreateMenu 不存在的菜单名 | 修好（返回 "unknown"） | `MacroHost.swift`・核心库 `Macro.cpp` |
| 21 | 会丢字的确认的换行 | 修好（和原版一样分成 4 行，英文・中文翻译也分开了） | `SakuraDocument.swift`・`translations.json` |
| 22 | 「改行コードが混在しています」的次数 | 不是 Mac 的差异：保存的原版输出在分割对话框记录时把一次算错了地方。按正确的分法两边相同 | 保存的原版输出（`windows-reference/README.md` 有说明） |
| 36 | 指定桁縦線 | 修好（到窗口底部，粗线・虚线也画） | `EditorTextView.swift`（drawGuideLines） |
| 37 | 折り返し桁縦線 | 修好 | 同上 |
| 38 | ノート線 | 修好（画到窗口底部，[EOF] 下面的行也涂背景） | 同上（fillRowsBelowText） |
| 39 | 行号右边的竖线 | 原因是第 0 列的カーソル位置縦線。和原版一样在第 0 列时不画 | 同上 |
| 40 | 小地图的可见范围 | 修好（覆盖可见的高度） | `EditorTextView.swift` |
| 41 | 隐藏状态栏时菜单栏的光标信息 | 修好（「UTF-8(CRLF)[U+002F]     1:1   」，和原版 PrintMenubarMessage 同样的 30 字格式） | `WindowMenuBar.swift`・`StatusBar.swift` |
| 42 | 记录键宏时的 REC | 修好（开始记录时马上变黑） | `KeyMacro.swift` |
| 30 | キーマクロの記録終了 打勾 | 修好 | `KeyMacro.swift` |
| 31 | 有选择时的行切り取り・行削除 | 修好（灰色） | `LineEditCommands.swift` |
| 32 | 无题时的このファイル名をコピー | 修好（灰色） | `EditorTextView.swift` |
| 33 | 没有键宏时的保存・执行 | Mac 本来就是灰色；第 69 步的导出前跑过记录命令，测试里每种状态先清掉键宏再导出 | `Step69DumpTests.swift` |
| 34 | 只读时的挿入／上書きモード 打勾 | 修好（打勾和能否使用分开判断，和原版 IsFuncChecked 一样） | `EditorTextView.swift` |
| 46 | 強調キーワード的顺序 | 修好（不分大小写排序） | `KeywordSettingsPage.swift` |
| 47 | 设置页说明文字像粗体 | 不是 Mac 的差异：测试截图用 cacheDisplay 画在透明背景上，文字看起来变粗。在你的 Mac 上的集中确认截图里再看一次 | — |
| 48 | 列表打开时没有选中 | 不是 Mac 的差异：导出的数据里第一行是选中的（`row *`），只是测试截图画不出选中的颜色。集中确认截图里再看一次 | — |
| 49 | メインメニュー的树展开了 | 不是 App 的差异：测试在截图前把树全部展开来导出内容。改成先截图再导出；App 打开时本来就是折叠的（加了测试） | `Step64DumpTests.swift` |
| 50 | ファイルツリー的树 | 根节点折叠（同 49）；打开时选中根节点（修好） | `OutlineWindow.swift` |
| 51 | `/private/var/...` 形式的路径 | 修好（打开・另存为时把 `/private` 去掉，最近使ったフォルダー不再重复） | `EditorBridge.mm`・`SakuraDocument.swift` |
| 23 | 窗口大小 nWinSizeCX・CY | 修好。和原版 CEditWnd::OnSize 一样：「ウィンドウサイズ継承」时窗口显示・改变大小就记下（最大化只记种类，最小化不记），新窗口用记下的大小，上次是最大化就最大化打开；「直接指定」只用不记 | `WindowArrange.swift`（WindowSizeMemory）・`EditorWindowController.swift` |
| 24 | [KeyBind] 的 3 个键名 | 重新判定为可接受：对照用的 `perturbed.ini` 指定了英文语言 DLL，原版那边的对照脚本把语言 DLL 删掉了，所以原版用日文名；Mac 版有英文资源，用了英文名。原版放着英文 DLL 时也写英文名。用默认设置（日文）时两边都是「^(英語')」等日文名（核心库测试 `MacEnvTest` 已确认） | — |
| 25 | szBackUpFolder 末尾的分隔符 | 重新判定为可接受：Mac 版用的新版上游源码（`ShareData_IO_BackUpFolder`）写出时补上 `\`，v2.4.3 不补。和第 26〜28 项一样是上游源码的更新，只在手改 ini 时才看得出来；改共用的上游代码反而会和上游分开 | — |

## 测试

- App 单元测试：`Step70Tests`（撤销・矩形选择・检索・宏函数・菜单状态・窗口大小继承）、`Step70DisplayTests`（各种竖线・ノート線・[EOF] 以下・小地图・菜单栏的光标信息・REC），
  以及跟着原版行为改了期望值的既有测试（`LineEditCommandTests`、`TabGroupTests`、`KeywordSettingsTests`、`MainMenuSettingsTests`、`FileTreeTests`、`RecentFilesTests`）。
- 核心库测试：`MacEditTest.ViewSettingsVerticalLinesAndNoteLine` 等。
- App 单元测试里关掉了窗口大小继承（`WindowSizeMemory.isEnabled = false`），免得排列・最大化窗口的测试改变后面测试的窗口大小；`Step70Tests` 里单独打开确认。
- 对照：CI 的 compare69-report 和保存的原版数据比，上面修好的项目的差异消失。
