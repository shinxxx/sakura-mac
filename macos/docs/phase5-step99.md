# 第 99 步：修正第 98 步的差异（上書きモード・行末より右の スマートインデント）

第 98 步差异表（`macos/docs/phase5-step98.md`）的 2 组（4 种设定 × 4 项＝16 项）都修了。

| 番号 | 項目 | 修正 |
| --- | --- | --- |
| 1 | 上書きモード中打 `}`・`{`・`(`・`)`・`:` | 上書き（`document.overwrite`）之后也走 `inputWithSmartIndent`（原版 `Command_WCHAR`：`DelCharForOverwrite` → `InsertData` → `SmartIndent_CPP`）。「キー入力とインデントを別のアンドゥバッファにする」时撤销 1 次只撤销缩进 |
| 2 | 行末より右打 `}` 等 | 用空白填到光标位置后（`document.insert(_:atLayout:)`）也走 `inputWithSmartIndent`，填的空白也当作缩进换掉 |

都在 `EditorTextView.insertText`。一文字是不是スマートインデント的きっかけ，统一用新的 `smartIndentCharacter(_:)` 判断（原来普通输入里的判断也换成它）。

## 测试

- `macos/app/Tests/Step99Tests.swift`（新增，7 项）：上書き的 `}`（文字上・TAB 上）・`{`・撤销分开・きっかけ以外的字；行末より右的 `}`（含撤销）・きっかけ以外的字。
- 对照：`compare98-mac` 和保存的 Windows 原版输出（`macos/tools/compare98/windows-reference/`）比较，结果见下。

## 对照结果

（CI 结果出来后填写）
