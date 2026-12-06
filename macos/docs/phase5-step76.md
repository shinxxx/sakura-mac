# 第 76 步：修第 75 步差异表的 6 项

第 75 步的差异表（`phase5-step75.md`）里「要修」的 6 项（番号 1〜6）。

| 番号 | 項目 | 改法 | 测试 |
| --- | --- | --- | --- |
| 1 | 全部置换执行中的「置換中」窗口 | 新加 `ReplaceRunningPanel`（`SearchCommands.swift`）：版面是原版 `IDD_REPLACERUNNING`（`make_prop_dialogs.py` 从 sakura_rc.rc 和语言包生成，进度条 `msctls_progress32` 加了 `progress` 类）。核心的 `ReplaceAll` 每置换一次前调用进度回调（置换数・当前行・行数），返回 false 就停（`ReplaceResult.canceled`），停下时光标在最后置换的文字后面（原版同）。窗口在开始 0.3 秒后才出（很快结束的置换不闪），之后每 16 毫秒更新个数和进度、处理「キャンセル」按钮（原版 `BlockingHook`）。矩形内的全部置换也一样 | `Step76Tests.testReplaceAllShowsRunningDialogAndCanCancel`・`testReplaceAllWithoutDelayDoesNotShowDialogWhenFast` |
| 2 | 宏 `MoveCursor(行, 桁, 1)` 选择到空行的第 2 桁以后 | 原版的逻辑位置在改行码中间（x > 0），行命令把这个空行也算进去。Mac 版的光标放不进改行码，所以移到下一行的行头（选择范围一样） | `Step76Tests.testMoveCursorSelectingIntoEmptyLineIncludesThatLine`、compare75 的 75L `*@*.mid` |
| 3 | 全选后 LTrim・RTrim 的选择终点 | 原因是上一个命令（缩进等，第 65 步）留下的「文书外的选择终点」碰巧起点和光标相同时被拿来用了。选择的起点一变就清掉 | `Step76Tests.testLTrimAfterSelectAllEndsAtLastLineEnd`、75L `LTrim/RTrim@*.all` |
| 4 | 矩形选择开始后光标在行尾以后时的 TAB（IndentTab） | 光标在行尾以后（`caretLayoutOverride`）时先补空格再插 TAB（和第 72・74 步的文字输入・InsText 一样，原版 `InsertData_CEditView`） | `Step76Tests.testIndentTabBeyondLineEndPadsWithSpaces`、75L `*Tab@*.box` |
| 5 | 匹配到改行后再检索找不到时的光标 | 原版把光标放到选择终点的排版位置（那一行的改行后）。Mac 版也放在那里（行尾以后的排版位置），不放到下一行行头 | `Step76Tests.testSearchNextNotFoundAfterMatchEndingAfterEol`、75S `SearchNext(https?://[^ ]+/4)` |
| 6 | ＭＳ ゴシック里没有的字的宽度 | CI 的 charwidth-windows 也量ＭＳ ゴシック里没有的 BMP 字（Windows 用代替字体画的宽度，41264 字），存进 `CharWidthSamples/expected/msgothic-missing.txt`。`make_table.py` 把它也做进 `MSGothicFullWidth.inc`，更纱黑体按这个格数显示（例：`ǅ` U+01C5 是 2 格） | `DefaultFontTests.testCellWidthsOfCharactersMissingFromMSGothic`、CI charwidth-windows 的比较、75C |

## code-review 的结果

合并前用 `/code-review`（medium）审查了这个 PR，找到 6 处，都修了：

- 「置換中」窗口用 `runModalSession` 处理按钮时，编辑到一半的编辑窗口会被重画、计时器（包括宏的中止）会动 → 改成只在专用的 run loop 模式里取出这个窗口的输入来处理（别的窗口的鼠标・键盘输入丢掉，和原版让父窗口不能用一样）。
- 向上选择到空行时（空行是选择的开始）也移到下一行行头，空行反而不在选择里 → 只在空行是选择的结束时这样做（测试加了向上选择）。
- 每次全部置换都读 JSON 做窗口，宏里反复 ReplaceAll 会变慢 → 过了 0.3 秒才做窗口。
- 一个也没置换就取消时光标跳到文件开头 → 光标・选择不动（测试加了）。
- 字宽表的注释还写着「ＭＳ ゴシックにない字は -1」→ 改了注释。
- Windows 的测宽脚本每个字测两次 → 删掉多余的一行。

## 这一步新增・修改的文件

- `macos/docs/phase5-step76.md`（本文件）
- `macos/app/Tests/Step76Tests.swift`（新增）、`DefaultFontTests.swift`
- `macos/app/Tests/CharWidthSamples/expected/msgothic-missing.txt`（新增，Windows 上量的结果）
- `macos/tools/charwidth/windows-charwidth.ps1`・`make_table.py`、`macos/bridge/src/MSGothicFullWidth.inc`
- `macos/tools/settings/make_prop_dialogs.py`、`Resources/*/GrepDialogs.json`（`IDD_REPLACERUNNING`）
- `macos/core`：`ReplaceOptions.progress`・`ReplaceResult.canceled`；`macos/bridge`：`replaceAll(_:with:options:view:progress:)`
- `macos/app/Sources/SearchCommands.swift`、`MacroHost.swift`、`EditorTextView.swift`、`CommonSettingsWindow.swift`
- `.github/workflows/build-macos.yml`：charwidth-windows 也比较 `msgothic-missing.txt`，输出结果
