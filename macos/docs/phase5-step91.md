# 第 91 步：修第 90 步对照的差异，TSV 折返卡死，窗口菜单栏的帮助菜单

## 修了什么

| 第 90 步差异表 | 内容 | 修法 |
| --- | --- | --- |
| 1 | TAB 中间・行末以后改排版，光标跑到别的行 | 改排版前把光标・选择的起点・矩形的两角・画面顶行换成逻辑位置（含多出的量，`Document::LayoutToLogicEx`），排版后换回来（`LogicToLayoutEx`）。原版 `CEditWnd::ChangeLayoutParam`・`SavePhysPosOfAllView`・`RestorePhysPosOfAllView`（`LayoutChange.swift`） |
| 2 | 矩形选择中改排版 | 同上（矩形不再解除） |
| 3 | 换类型解除选择・选择锁定 | 换类型（`ChangeType`・タイプ別設定一時適用・タイプ別設定变更）也走同样的保存・恢复，不解除选择 |
| 4 | 改排版后画面顶行 | 顶行那一排版行中间的逻辑位置排版后在哪行就从哪行显示，不滚到光标 |
| 5 | 不折返时 `ChangeWrapColumn` 返回值 | 不折返时返回 10240（原版 MAXLINEKETAS） |
| 6 | 有选择时 `CancelMode` 后的上下移动 | 取消选择时把记住的桁改成现在的位置（原版 `m_nCaretPosX_Prev`） |
| 7 | TSV 改 TAB 宽重新计算栏宽 | 可接受，不改 |
| 8 | TSV・CSV 模式折返桁改窄卡死 | 排版行的第一个字不折返（`CLayoutMgr::_MakeOneLine`）。原版会卡死，Mac 版不卡死 |

另外：窗口里的菜单栏打开「ヘルプ(H)」时弹出 `NSApp.helpMenu` 的副本（`WindowMenuBar.swift`）。
在用户 Mac 上先跑界面测试 `testWindowMenuBarHelpMenu` 确认：修之前测试在弹出的菜单里找不到「ヘルプ目次」（系统特殊处理 helpMenu，从窗口里弹出时项目没有正常交给系统，点了也不执行）；修之后 5 个项目都可用、各自动作正确。

## 对照结果（第 90 步的 7 个宏，只跑 Mac，和保存的 Windows 数据比）

| 宏 | 项目数 | 第 90 步 | 第 91 步 |
| --- | --- | --- | --- |
| WindowsCompare90L | 1028 | 96 | 0 |
| WindowsCompare90N | 118 | 0 | 0 |
| WindowsCompare90T | 118 | 4 | 3 |
| WindowsCompare90C | 118 | 6 | 5 |
| WindowsCompare90R0・RT・RC | 各 6 | 0 | 0 |

剩下的 8 项都是番号 7（可接受）。其他对照（第 64〜88 步）和 macos 分支相比没有新的差异。

## 测试

- 核心库：`MacEditTest.LayoutToLogicExKeepsTabMiddleAndBeyondLineEnd`、`MacEditTest.TsvModeNarrowWrapDoesNotHang`
- App：`Step91Tests`（期待值是原版的输出）、`WindowMenuBarTests.testHelpMenuOpensCopy`
- 界面：`testWindowMenuBarHelpMenu`
