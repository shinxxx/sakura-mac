# 第 65 步：打字、宏撤销、文件打开/保存的修正

修第 64 步差异表（[phase5-step64.md](phase5-step64.md)）的第 14〜22 项，照原版（Windows v2.4.3）的做法。

| # | 内容 | 修法 | 测试 |
| --- | --- | --- | --- |
| 22 | 有选择范围时开始日文输入 | `setMarkedText` 不再删选择范围，未确定文字画在选择范围之后；确定（`insertText`・`unmarkText`）时替换选择范围，一次撤销恢复；Esc 取消时选择范围不变 | `Step65Tests.testIME*`、`EditorDrawingTests.testTypingReplacesSelection`、界面测试 `testStep65JapaneseInputKeepsSelection` |
| 14 | 宏里的撤销单位 | 原版 HandleCommand 每个命令一个 COpeBlk：宏的每个命令各是一个撤销单位。AddRefUndoBuffer〜SetUndoBuffer 合成一个、CommitUndoBuffer 结束现在的单位、AppendUndoBufferCursor 记光标（核心库加 `EditDepth`・`AppendMoveCaret`）。撤销・重做后的光标也照原版（撤销到最前的操作之前，重做到最后的操作之后） | `Step65Tests.testMacroCommandsAreSeparateUndoUnits` 等、`KeyMacroTests`、`WindowsCompare65`、界面测试 `testStep65MacroFileOpenUndoAndBoxText`、`testKeyMacroRecordAndExecute` |
| 15 | ChgmodEOL(5/6/7) | NEL・LS・PS 不看「拡張改行コード」的设置也能设（原版也不看）；0・9 保持之前的设置 | `testChgmodEOLExtendedWithoutSetting`、`WindowsCompare65` |
| 16 | InsBoxText | 照原版 Command_PASTEBOX 矩形插入 | `testInsBoxText`、`WindowsCompare65`、界面测试 |
| 17 | 全选后 UnindentTab 的选择范围 | 选择到最后一行的下一行的行首（文档之外），宏的 GetSelectLineTo 等返回 5:1 | `testUnindentSelectionEndsAfterLastLine`、`WindowsCompare65`、界面测试 |
| 18 | 宏 FileClose 后 FileOpen | 窗口无标题且未修改时在同一个窗口读入（原版 IsAcceptLoad），宏接着对这个文件操作 | `testMacroFileOpenLoadsIntoUntitledWindow`、界面测试 |
| 19 | 指定编码打开时问「前回と同じ文字コードを使いますか？」 | App 本来就问；第 64 步的对照测试把打开换成了测试用的替身，所以没问。替身改成照原版回答「はい」，对照结果和 Windows 相同 | `testMacroFileOpenAsksPreviousEncoding`、`compare64-check` |
| 20 | 会丢字的保存 | 保存前问一次，保存后不再提示「一部の文字情報が、セーブ時の変換により失われました」 | `testLossySaveAsksOnlyOnce`、界面测试 `testStep65LossySaveAsksOnce` |
| 21 | 同一窗口读入后上書き保存出现「已被移动」 | NSDocument 的上書き保存在保存前确认「文件被移动了吗」，不经过 NSDocument 的读入而设定 fileURL 的文档即使没移动也会出这个确认。原版不确认：同一窗口读入的文件，文件还在时不经过这个确认直接保存（`loadedInPlaceURL`）。路径也用 realpath 解开符号链接 | `testOverwriteAfterLoadingInSameWindowDoesNotSayMoved`、`compare64-check` |

CI 新加 `compare64-check`：拿第 64 步对照的两边的结果，用 `tools/compare64/check_fixed.py` 确认 14〜21 项的差异已经没有了。
