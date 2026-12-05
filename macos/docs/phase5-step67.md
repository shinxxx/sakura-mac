# 第 67 步：菜单名随状态变化、不能用时灰色、补宏函数、隐藏做不到的功能

修第 64 步差异表（[phase5-step64.md](phase5-step64.md)）的第 23〜30 项，并把「做不到」的 7 项从菜单和设定画面隐藏。内部的功能编号都保留：读入 Windows 版的设定、运行原版的宏都不会出错（隐藏的功能什么也不做）。第 8〜10 项（访问键、菜单栏数）照旧。

| # | 内容 | 修法 | 测试 |
| --- | --- | --- | --- |
| 23 | 工具栏・功能键・状态栏・标签栏・小地图 | 菜单名照原版 CEditWnd：显示中是「表示中の…を隠す」、不显示是「…を表示」；「メニューにアイコンを表示する」关掉时总是「…を表示」（打勾表示显示中） | `Step67Tests.testWindowBarMenuTitles` |
| 24 | 折り返し桁数 | 菜单名照原版 GetWrapMode：「折り返し桁数: N 桁（右端／最大／指定）」，N 是按下后的桁数；不能变时灰色、没有名字 | `testWrapWindowWidthMenuTitle`、核心库 `WrapWindowWidthAction` |
| 25 | キーワードヘルプ | 「キーワードヘルプ自動表示する／しない」 | `testKeySearchMenuTitle` |
| 26 | 検索開始位置へ戻る | 没有検索開始位置时灰色 | `testJumpToSearchStartIsGrayedWithoutStartPosition` |
| 27 | キーマクロの保存 | 没有キーマクロ（没记录也没读入）时灰色（原版 IsSaveOk） | `testSaveKeyMacroIsGrayedWithoutKeyMacro` |
| 28 | 登録済みマクロ | 没有登录的宏时子菜单灰色（原版 CheckFreeSubMenu） | `testRegisteredMacroSubmenuIsGrayedWithoutMacros` |
| 29 | 宏的 MessageBox | 支持全部按钮组合（OK／OK・キャンセル／中止・再試行・無視／はい・いいえ・キャンセル／はい・いいえ／再試行・キャンセル／キャンセル・再実行・続行），MB_DEFBUTTON2・3，返回原版的按钮 ID | `testMessageBoxButtons`、`testMacroMessageBoxReturnsButtonID` |
| 30 | 編集页的文件夹选择 | 面板标题改成原版的「ファイルダイアログの指定フォルダーの選択」 | `testEditPageFolderPanelTitle` |

## 隐藏的功能（差异表「做不到」1〜7）

| 功能 | 编号 | 隐藏的地方 |
| --- | --- | --- |
| SQL*Plus | 30170・30171 | 菜单、键割り当て・カスタムメニュー・ツールバー的功能一览 |
| コマンドプロンプト・PowerShell | 30197・30198・31456・31457 | 同上 |
| 外部コマンド実行 | 31270・31271 | 同上 |
| 外部ヘルプ・外部HTMLヘルプ | 31450・31451 | 同上；共通設定「支援」和类型别设定「支援」的外部ヘルプ设定（下面的控件往上移） |
| ファイルの排他制御 | — | 共通設定「ファイル」的「排他制御」（下面的控件往上移） |
| VBScript・PPA | — | 原来就没有菜单；运行时的提示照旧 |
| プラグイン | 32017、20000〜21998 | 共通設定的「プラグイン」页整页删除；功能分类「プラグイン」删除 |

核心库 `IsHiddenFunction` 判定，`MainMenu`・`CustomMenuItems`・`Functions`・`SpecialFunctions` 去掉这些功能，前后多出来的区切线也去掉（Windows 版的设定读进来时也一样）。测试：核心库 `HiddenFunctionsAreNotInMainMenu`・`CustomMenusHideWindowsOnlyFunctions`，App `testHiddenFunctionsAreNotInMenus`・`testOriginalMacrosWithHiddenFunctionsRun`（JS 宏和キーマクロ调用隐藏的功能也不出错，后面继续运行）・`CommonSettingsTests.testHiddenWindowsOnlySettings`（隐藏后控件的位置）。

`compare64-check`（`tools/compare64/check_fixed.py`）加上菜单的检查：第 23・25 项的名字、第 24 项的名字格式、第 26〜28 项的灰色、隐藏的功能不在菜单里、没有连续的区切线。

## 构建日期和提交编号的修正（第 66 步的遗留）

第 67 步合并后用 `install-app.sh` 安装时发现：Release 构建的 App 的 Info.plist 里没有 `SakuraBuildDate`・`SakuraCommit`。`stamp-build-info.sh` 运行了，但 Xcode 之后又重新生成了 Info.plist（ProcessInfoPlistFile），写进去的两项被覆盖。修法：`project.yml` 里给这个 Run Script 加上输入文件 `$(TARGET_BUILD_DIR)/$(INFOPLIST_PATH)`，Xcode 一定在生成 Info.plist 之后运行它。检查：CI 的 Release 构建后检查 Info.plist 有这两项；`install-app.sh` 安装前也检查（没有就 NG，不安装）。
