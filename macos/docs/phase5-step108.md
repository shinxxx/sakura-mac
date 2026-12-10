# 第 108 步：设定的读写集中到一个入口（代码整理第 2 步）

全面重测前的代码整理第 2 步（`/mnt/project-files/reviews/2026-12-06-代码整理检查.md` 的第 2 项）。只整理，不加功能，行为不变。

## 以前

- 编辑画面・Grep・宏・タブ・アウトライン等 39 个文件里，约 100 处直接调用 `EditorCore.commonSetting(section: "Common", key: "bXXX")`，
  每处自己把字符串转成数字或开关，转法各不相同（`!= "0"`、`== "1"`、`Int(…) ?? 0`、先去掉空白再转…），没有项目时的默认值也各写各的。
- 读「共通設定」的开关最常用的是 `GrepDialogController.commonBool(…)`——放在 Grep 对话框里的小工具，被 15 个文件借用；
  另外 `OutlineWindow`・`TagJumpList`・`OutlineDock`・`MiniMap`・`TabBar`・`WindowArrange` 各有一个差不多的小工具。
- 项目名是字符串，写错一个字母编译不会报错，只会悄悄读到默认值。

## 现在（`app/Sources/IniSettings.swift`）

```swift
Ini.common.bool("bIsFreeCursorMode")            // [Common]，0 以外是 true
Ini.common.int("nTabMaxWidth", default: 200)    // 没有这一项・不是数时用默认值
Ini.common.string("szInyouKigou", default: "> ")
Ini.other.set("nDiffFlgOpt", 3)                 // 写：String・Int・Bool，或一次几项的 [项目: 值]
Ini.type(typeIndex).int("nOutlineSortType")     // [Types(N)]
Ini.cachedCommon("nRulerHeight")                // 第 81 步的缓存（每次描画都读的项目）
```

- 节：`common`・`other`・`macro`・`folders`・`statusbar`・`mainMenu`・`type(N)`，名字和 sakura.ini 相同。
- 转成数字・开关的方法和默认值只写一次。核心库给的值是 sakura.ini 的写法（数是十进制、开关是 0／1），所以统一以后读到的值和以前一样。
  原来「没有这一项时当作开」的地方（`bScrollBarHorz`・`bMenuIcon`・`bKeyParentheses`・`nFUNCKEYWND_Place`）用 `default: true` 保持原样。
- 上面那些各处的小工具全部删掉，直接写 `Ini.…("项目名")`。
- 共通設定・タイプ別設定的窗口照旧用 `CommonSettingsStore`（打开时复制、OK 时写回，测试可以换掉），只有它和 `Ini` 直接调用核心库。

## 自动检查（`app/Tests/IniSettingsKeyTests.swift`）

- **项目名都存在**：把 Sources 里所有 `Ini.<节>.<读法>("项目名")` 找出来（约 140 处、96 个不同的项目），逐个确认核心库的设定（＝sakura.ini）里有这一项。
  写错项目名时这个测试会指出是哪个文件的哪个名字。用常量・表传项目名的几处（表示栏的 3 个、ミニマップ、補完的 3 个键）在测试里单独列出。
- **只有一个入口**：`Ini` 和设定窗口以外的文件里不许出现 `EditorCore.commonSetting(`・`setCommonSetting(`。
- 读法（字符串・数・开关）、没有项目时的默认值、写入（一项・几项・没有的项目不改）、缓存跟着写入更新。

## 行为

不变。只有一点：`bCloseAllConfirm`・`bSortTabList`・`bTab_ListFull`・`bEnableExtEol` 以前只认 `1`，现在和其他开关一样「0 以外都是开」（原版也是这样）。App 自己只写 0／1，所以只有手改 sakura.ini 写成 2 之类时才有区别。
现有的测试和原版对照数据（compare64〜compare106）应全部保持原样。
