# 第 83 步：修正第 82 步找到的矩形选择差异 8 条

第 82 步（`phase5-step82.md`）的差异表 8 条全部按原版 v2.4.3 的源码修正。修正后 compare82 对照：

| 宏 | 项目数 | 第 82 步 | 第 83 步 |
| --- | --- | --- | --- |
| WindowsCompare82N（默认设置） | 1946 | 281 | **0** |
| WindowsCompare82F（フリーカーソル） | 1946 | 292 | **0** |

以前的对照（compare64・69・71・73・75・77・79）和修改前一样（compare69 原有的差异数不变；compare73 的 `V_15TimeFormat` 只在 CI 跑的时刻分钟是一位数时出现，和这次的修改无关）。

## 修了什么

| 番号 | 内容 | 做法（原版的对应处理） |
| --- | --- | --- |
| 1 | 回到起点的空矩形按 Delete 多删一个字 | `DeleteData`：矩形的每行在左边都是空（`IsEmptyArea`）时只把光标放到左上角，不删也不记撤销 |
| 2 | 宽 0 的矩形的选中文字是空字符串 | 点的矩形（起点＝终点）在选择没被解除时也算选择（`IsTextSelected`），每行一个 CRLF |
| 3 | 扩展回到起点后还留着选择 | `ChangeSelectAreaByCurrentCursor`：光标回到起点就解除选择。动不了的上下左移不改选择（`Cursor_UPDOWN`・`Command_LEFT`），右移・行头行末・文件头总会改（新增 `CursorMove.alwaysChangesBoxSelection`） |
| 4 | 矩形模式的单词移动跳到下一行 | `Command_WORDLEFT/RIGHT`：只在本逻辑行内找单词，找不到就按矩形的左右移动（不换行）；右移时行头是空格・TAB 再试一次 |
| 5 | 命令后光标被拉回行末・字头 | Delete・Cut・变换・Trim・缩进・排序・矩形粘贴后光标放在矩形左上角的排版位置（行末以后・TAB 中间不拉回） |
| 6 | 不改文字的命令不记撤销 | 变换・Trim・排序・缩进・矩形粘贴的最后总是记一个光标移动（`CMoveCaretOpe`），所以也有一步撤销 |
| 7 | 重做后的光标 | 重做后光标＝最后一个操作的「之后」位置（上面的光标移动），所以回到左上角 |
| 8 | 行末以后的矩形里换行不补空格 | 换行先按矩形删除（`DeleteData`）再换行，补空格和普通的行末以后换行一样 |

代码审查后又改的（见下）：点的矩形选择（没被解除）在 Copy 和「切り取り・コピー」菜单里也算选择，和 Cut 一样。

## 测试

- 新增 `macos/app/Tests/Step83Tests.swift`（18 个）：番号 1〜8 每条至少一个，期待值取自原版的对照数据（82N・82F），加上代码审查那条（点的矩形 Copy）。
- 对照：compare82-mac 和保存的原版数据比，N・F 都是 0/1946。

## 代码审查（/code-review medium）

- 点的矩形选择在 Cut・Delete・宏里算选择，Copy 和菜单里不算 → **已修**（Copy・菜单也用同一个判断，加了测试）。TAB 缩进・变换等对「刚开始、还没动」的点矩形的处理暂时不变，留到代码整理时把 `boxRange` 和 `validBoxRange` 合成一个。
- 「行末以后的矩形上粘贴・换行，撤销后光标在矩形左上角而不是命令前的位置」→ 原版也是这样（原版数据 `charCR@beyond.undo` 的光标 `@3:3`），不改。
- 另外三条是第 81 步的代码（宏运行中标题的「(更新)」延后更新、宏线程的 QoS 记录、标尺设置缓存），都是小问题，记下来留给代码整理。

## 这一步新增・修改的文件

- `macos/docs/phase5-step83.md`（本文件，新增）
- `macos/app/Tests/Step83Tests.swift`（新增）
- `macos/app/Sources/EditorTextView.swift`・`CursorCommands.swift`・`LineEditCommands.swift`・`MacroHost.swift`・`CopyCommands.swift`
