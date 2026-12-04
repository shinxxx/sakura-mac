# 第 66 步：标尺、宏的列单位、光标和滚动的修正

修第 64 步差异表（[phase5-step64.md](phase5-step64.md)）的第 1〜13 项，照原版（Windows v2.4.3）的做法。另外按用户 2026-12-04 的要求，「バージョン情報」显示构建日期时间和提交编号。

| # | 内容 | 修法 | 测试 |
| --- | --- | --- | --- |
| 1 | 标尺（ルーラー） | 新加 `RulerView.swift`（原版 CRuler）：每个窗格的本文上方，1 列小刻度、5 列中刻度、10 列大刻度和「列 ÷ 10」的数字，折り返し桁也是大刻度；光标所在列反转。颜色用类型别设置的「ルーラー」（不显示时没有标尺），高度用共通设定的 nRulerHeight・nRulerBottomSpace | `Step66Tests.testRuler*`（位置和像素）、界面测试 `testRuler`（截图） |
| 2 | 宏的列单位 | MoveCursor・MoveCursorLayout・GetSelectColumnFrom/To・LineColumnToIndex 等用排版的内部单位（半角 1 列 = 字宽，9 列 → 57） | `compare64-check`（宏 A 全部相同） |
| 3 | ChangeTabWidth | 核心库加 `TabWidth`・`ChangeTabWidth`（原版 F_CHGTABWIDTH：临时改 TAB 宽，返回原来的） | `testMacroUnitsTabWidthAndFailure`、`compare64-check` |
| 4 | 宏错误的 e.message | 原版的 E_FAIL：try/catch 的 e.message 是空，没接住时显示「エラーを特定できません」 | 同上 |
| 5〜13 | 光标・滚动 | 光标改成原版的排版位置：可以在行末右边、全角字的中间（`caretLayoutOverride`）。滚动照原版 CCaret::MoveCursor（上下各留 画面行数 ÷ 20 行），Up/Down 照 Cursor_UPDOWN，选择中的 Up/Down、矩形选择超出行末、折り返し的第 2 段的 Left、段落移动、GoLineTop/GoLineEnd 的参数、CurLineBottom、WndScrollDown/Up 都照原版的计算 | `testCaretScrollTop`、`testCaretBeyondLineEnd`、`compare64-check` |

`compare64-check`（`tools/compare64/check_fixed.py`）加上宏 A（光标移动・滚动・选择，约 300 个值）：全部和 Windows 版相同，否则 CI 失败。

## 构建日期和提交编号

`app/Scripts/stamp-build-info.sh`（Xcode 的最后一个 Run Script，签名之前）把构建时刻（`SakuraBuildDate`，UTC）和提交编号（`SakuraCommit`，短哈希；有未提交的改动时末尾加「+」）写进 App 的 Info.plist。「バージョン情報」显示：

```
サクラエディタ for Mac Ver. 0.1.0 (1)
ビルド: 2026-12-04 20:47
コミット: 1a2b3c4
```

日期时间是这台 Mac 的时区。英文界面是 Build/Commit，中文界面是 构建/提交。测试：`FileModeCommandTests.testAboutPanel`（格式）、界面测试 `testLicenses`（实际的 App 里有日期和哈希，日期在一天以内）。
