# 第 85 步：修正第 84 步找到的书签・变更行差异 6 条

第 84 步（`phase5-step84.md`）的差异表 6 条全部按原版 v2.4.3 的源码修正。修正后 compare84 对照（只跑 Mac，和保存的原版数据比）：

| 宏 | 项目数 | 第 84 步 | 第 85 步 |
| --- | --- | --- | --- |
| WindowsCompare84N（默认设置） | 517 | 50 | **0** |
| WindowsCompare84W（再検索） | 492 | 50 | **0** |

（第 84 步的 50 项里有 30 项是变更编号整体少 2，原因是番号 1，所以实际是 6 条。）

## 宏的用时

| 宏 | Windows 原版（第 84 步保存时） | Mac 版（这次 CI） |
| --- | --- | --- |
| WindowsCompare84N | 36.7 秒 | 6.0 秒 |
| WindowsCompare84W | 6.4 秒 | 5.4 秒 |

Mac 的用时比第 84 步（4.1／3.3 秒）长一些，是 CI 机器的差别（代码没有改宏的处理）。

## 修了什么

| 番号 | 内容 | 做法（原版的对应处理） |
| --- | --- | --- |
| 1 | `InsText("")` 什么也不做 | 空字符串也记一步撤销、文档算已改（原版 InsertData_CEditView 空也加 CInsertOpe）。核心库新增 `InsertEmpty`。InsFile 读到空文件时不这样做（原版 Command_INSFILE 按行调用 INSTEXT，空文件不调用） |
| 2 | DeleteLine・DuplicateLine・行模式粘贴重做后光标在行头 | 命令最后记一个光标位置（原版的最后一个 CMoveCaretOpe），重做后回到命令后的位置 |
| 3 | 全选 SortAsc 重做后光标在最后一行 | Sort・Merge 最后记光标位置（原版 Command_SORT・Command_MERGE 的 CMoveCaretOpe） |
| 4 | Replace（1 个）撤销后光标在命令前的位置 | 原版先用检索把光标移到一致的位置再置换，所以撤销回到置换的位置：核心库 `ReplaceNext` 不插入命令前的光标 |
| 5 | 选择中移到变更行、正好回到选择的起点后还有空的选择 | 选择中光标移动后回到起点就解除选择（原版 ChangeSelectAreaByCurrentCursorTEST 的 Clear(-1)），F6 固定也一样：宏的 IsTextSelected 是 0 |
| 6 | 没有可删缩进的 UnindentTab 文档不算已改 | 文档算已改（原版 Command_UNINDENT 开头的 SetModified(true)）。核心库新增 `MarkModified` |

## 测试

- 新增 `macos/app/Tests/Step85Tests.swift`（9 个）：番号 1〜6 每条至少一个，期待值取自原版的对照数据（84N）；加上「F6 后不动还算选择、动了再回到起点就不算」。
- 核心库 `test-mac-edit.cpp` 加 3 个（`InsertEmpty`・`MarkModified`・`ReplaceNext` 撤销的光标）。
- 对照：compare84-mac 和保存的原版数据比，N・W 都是 0。以前的对照（compare64〜82）结果和修改前一样。

## 代码审查（/code-review medium）

找到 5 个小问题，修了 4 个：
- InsFile 读空文件也会记撤销、文档算已改 → **已修**（只有 InsText 这样做）
- DuplicateLine 没复制成功时也会留一步撤销 → **已修**
- 分割窗口时新的窗格没有带上「选择已解除」的状态 → **已修**
- 核心库头文件的注释写错了命令名 → **已修**
- F6 固定选择中用鼠标拖回起点时宏的 IsTextSelected 仍是 1：只有鼠标才会这样，留到代码整理时把选择的判断合成一处。

## 这一步新增・修改的文件

- `macos/docs/phase5-step85.md`（本文件，新增）
- `macos/app/Tests/Step85Tests.swift`（新增）
- `macos/app/Sources/EditorTextView.swift`・`LineEditCommands.swift`・`MacroHost.swift`
- `macos/core/include/sakura_core/SakuraCore.h`・`macos/core/api/SakuraCore.cpp`・`macos/core/tests/test-mac-edit.cpp`
- `macos/bridge/include/EditorBridge.h`・`macos/bridge/src/EditorBridge.mm`
