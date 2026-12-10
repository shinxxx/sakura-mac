# 第 111 步：对话框的通用部分从 CommonSettingsWindow.swift 搬到 PropPage.swift（代码整理第 5 轮）

全面重测前的代码整理第 5 轮。只搬位置，不改内容，行为不变。第 4 轮（第 110 步）合并后的代码上重新检查后定的内容。

## 以前

`app/Sources/CommonSettingsWindow.swift`（1908 行）里其实有两样东西：

1. 共通設定窗口本身（设定的读写、左边列表加右边一页的窗口、ウィンドウの位置と大きさ 对话框），约 630 行；
2. 按原版对话框模板生成画面的通用部分（`PropDialogs`・`PropFlippedView`・`PropPage`・`PropList`・`PropTree`・`PropOutlineView`・`PropTableView`），约 1280 行。

第 2 部分是第 39 步为共通設定写的，后来検索・Grep・DIFF・タグジャンプ等 30 个左右的对话框都在用，
但一直留在「共通設定窗口」这个文件里，找 `PropPage` 要到名字不相干的文件里找。

## 现在

- 第 2 部分原样搬到新文件 `app/Sources/PropPage.swift`（1293 行）。`CommonSettingsWindow.swift` 剩 627 行，只有共通設定窗口自己的东西。
- 和第 109 步的 `PropDialogPanel.swift`（面板等固定写法）放在一起看：`PropPage.swift` 是画面本体，`PropDialogPanel.swift` 是用它开对话框时的小工具。
- `app/project.yml` 的测试目标里加上新文件。

## 怎么确认「只搬了位置」

- 搬的是连续的一段（原 148～1427 行），用脚本切出来。搬之前和之后把两个文件的非空行合起来比：
  一行不少，多出来的只有新文件的文件头（版权、`import`、说明）。
- 这一段里没有文件级的 `private`・`fileprivate`，类之间本来就不能互相访问 `private` 成员，所以分到两个文件后可见范围不变。

## 这一轮检查过、决定不动的

- `EditorTextView.swift`（3831 行）的「绘制」一段（约 750 行）：拆出去要把 16 个 `private` 的状态（输入法变换中的文字、字体、缓存、光标闪烁等）
  改成整个 App 都能访问，文件短了但封装变差，得失相当，不做。
- `bridge/src/EditorBridge.mm`（3843 行）：Objective-C 的一个类的实现要拆文件就得改成 category、把私有成员移到共用的头文件，不是单纯搬位置，不做。
- `app/UITests/SakuraMacUITests.swift`（3763 行）：按功能拆成多个测试类会改变测试的名字（run-tests.sh、CI 的记录、以前报告里的名字都对不上），不做。
