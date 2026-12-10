# 第 109 步：对话框里重复的固定写法合成一处（代码整理第 3 轮）

全面重测前的代码整理第 3 轮（`/mnt/project-files/reviews/2026-12-06-代码整理检查.md` 的第 3、5 项）。只整理，不加功能，行为不变。
第 2 轮（第 108 步）合并后的代码上重新检查后定的内容。

## 以前

用原版对话框模板（`PropPage`）做的对话框有十几个，每个都自己写一遍同样的几段：

- 按模板的大小建一个面板、设标题、把模板放进去、关闭时不释放（4 行，13 处）。
- IDOK 设成 Return、IDCANCEL 设成 Esc（2 行，7 处）。
- 测试里按按钮：按钮接了动作就真的按，否则直接调用处理函数（5 行，4 处）。
- 如果是这个窗口的模态就结束模态，再把窗口藏起来（2 行，5 处）。
- 有父窗口就放在父窗口正中，没有就放在屏幕正中（5～6 行，两种写法共 9 处）。

## 现在（`app/Sources/PropDialogPanel.swift`）

```swift
window = page.makePanel(title: definition.name)                    // 可选 styleMask:、deferred:
page.setDefaultKeys()                                              // IDOK＝Return、IDCANCEL＝Esc
page.press(id, otherwise: buttonClicked)                           // 测试用
window.endModalAndHide()
window.center(on: parent)
```

- 20 个文件改用这几个写法，少了约 130 行。每处换之前和换之后做的事相同（只有 IDOK 或只有 IDCANCEL 的对话框不动，保持原样）。
- 顺便删掉 3 个没有任何地方调用的函数：`EditorTextView.isEditorFont`、`FavoriteDialog.isFavoriteChecked`、`OutlineTreeView.textFits`。

## 自动检查（`app/Tests/PropDialogPanelTests.swift`）

- 5 个写法各自的动作（面板的标题・大小・样式、两个键、按按钮的两条路、放在父窗口正中、藏起来）。
- 扫一遍 `Sources`：上面这些重复的写法没有再出现（以后新加对话框时如果又抄了一遍，测试会指出该用哪个写法）。

## 这一轮检查过、决定不动的

- 桥接层里只有数据类的个别属性没人读（10 个左右），属于一组数据的一部分，留着。
- 命令编号的注释和 `Funccode_x.hsrc` 对照了 327 行，没有不一致。
