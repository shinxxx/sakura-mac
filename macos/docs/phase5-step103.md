# 第 103 步：修正第 102 步的差异（$C・空的剪贴板的粘贴・选择锁定中宽度 0 的 Delete・宏里 FileClose 的保存确认）

第 102 步差异表（`macos/docs/phase5-step102.md`）的要修 4 条（番号 1〜4）都修了。番号 5〜8 是可接受，不改。

| 番号 | 項目 | 修正 |
| --- | --- | --- |
| 1 | `$C`（原版 `GetCurrentTextForSearch`、`bStripMaxPath = true`） | 选择范围・矩形・光标处的单词都只取到第一个改行为止，最长 259 字（`_MAX_PATH - 1`，サロゲートペア不分开，原版 `LimitStringLengthW`）（`MacroHost.swift` `expandParameterView`、`EditorTextView.limitStringLength`）。检索・置換・Grep 对话框的初始文字（原版 `bStripMaxPath = false`）照旧不限制 |
| 2 | 剪贴板是空的文字列时粘贴 | 原版 `MyGetClipboardData` 有文字就算空也成功，`Command_INSTEXT` 记一步撤销、变成「変更あり」。Mac 版也一样（剪贴板上没有文字时照旧只响一声）；有选择时用空文字替换（`EditorTextView.paste`） |
| 3 | 选择锁定（`BeginSelect`）中宽度 0 的选择上 `Delete`・`DeleteBack` | 当作有选择：删除空的范围（文字不变），记一步撤销（「変更あり」），选择解除（原版 `DeleteData`）。在行末より右（没有文字的地方）只解除选择（`EditorTextView.deleteEmptyLockedSelection`） |
| 4 | 宏里的 `FileClose`（`閉じて(無題)`・`閉じて開く`）需要保存的确认 | 宏执行中跟原版一样用模态的「はい・いいえ・キャンセル」问（文字也是原版的 `STR_CHANGE_CHARSET`・`STR_ERR_DLGEDITDOC31`），回答（和保存）完了才返回，下一个命令在关闭后的文档上执行。はい＝保存（无题是名前を付けて保存）后关闭，いいえ＝不保存关闭，キャンセル＝不关闭（`FileCommands.swift` `confirmClose`・`macroConfirmClose`・`saveAndWait`）。不是宏执行中时照旧用 macOS 标准的表单（第 71 步番号 37） |

## 测试

- `macos/app/Tests/Step103Tests.swift`（新增，16 项）：1（多行・从改行开始・空行开始・矩形・259 字・サロゲートペア・检索对话框不限制）、2（空的剪贴板・有选择时）、3（Delete・DeleteBack・有宽度的选择・没有选择）、4（はい・いいえ・キャンセル・只改了文字コード的文字・没有变更时不问）。
- `Step64DumpTests`：宏里 FileClose 的保存确认也记成 `dialog=`，回答和 Windows 的 CI 一样是最初的按钮（はい）。
- `compare102.py`：`dialog=` 的第一行的文件路径换成 `<DATA>/名前`（Windows 是 `D:\…`，Mac 是临时文件夹）。
- 对照：`compare102-mac` 和保存的 Windows 原版输出比较，结果见下。

## 对照结果

CI run 48445441536（compare102-report，提交 5e9c147；dba1511 只改了测试，CI 的 compare102 也通过，Mac 版和保存的原版输出比较）：

| 宏 | 第 102 步 不同／项目数 | 第 103 步 不同／项目数 |
| --- | --- | --- |
| WindowsCompare102E | 51/723 | 48/723 |
| WindowsCompare102C | 25/175 | 0/175 |

剩下的 48 项都是第 102 步差异表里定为**可接受**的番号 5〜8（`$A`・`$V`・标题栏・`$S`・`$M`・`$e`・`x102.`），**可修的差异 0**。
番号 4 的 `dialog`（保存确认的文字）在路径换成 `<DATA>/名前` 之后也和原版相同。

## 测试的结果

- GitHub CI（run 48451196539，提交 dba1511）：全部通过（build・单元测试・界面测试・compare64〜compare102）。
- 用户的 Mac（`macos/tools/run-tests.sh`，dba1511）：核心库 1670 项、App 单元测试和界面测试 1109 项全部通过（跳过 11 项），Step103Tests 16 项通过。

## 代码审查（/code-review）

指出 1 处：剪贴板上是空文字时，菜单的「貼り付け」还是灰的（Cmd+V 也到不了新的处理）。原版 `IsEnablePaste` 只看有没有文字的形式，改成空文字也能选（`validateMenuItem`）。
