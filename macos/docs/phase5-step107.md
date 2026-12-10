# 第 107 步：按键和命令的入口合成一条路（代码整理第 1 步）

全面重测前的代码整理第 1 步（`/mnt/project-files/reviews/2026-12-06-代码整理检查.md` 的第 1、3 项）。只整理，不加功能。
代码是 2026-12-06 写好放在草稿 PR 99 里的，因为用户把「和 Windows 版反复对照」排到前面而暂停；第 106 步以后搬到最新的代码上（加上 PR 98 之后的「输入法变换模式下的文字键先给输入法」`passesKeyToInputMethod`）。

## 以前

按键进到编辑画面后有两条路：

- A 路：按键分配表（`KeyCommands`）里有的键 → `CommandTable.perform(功能编号)`。这里做ビューモード的书き換え禁止、命令执行次数、结束オートスクロール、键宏记录。
- B 路：表里没有的键交给 macOS／输入法 → `doCommand(by:)` → `moveLeft:`、`deleteBackward:` 等选择子。这里自己又写了一遍检查：
  ビューモード按选择子名字的开头判断（`isEditingSelector`）、键宏用另一张「选择子 → 功能编号」表（`keyMacroSelectorCodes`）、
  インクリメンタルサーチ另有一个函数（`isearchHandleSelector`）、命令执行次数不加。

## 现在（`app/Sources/KeyInput.swift`）

- `keySelectorCodes`：macOS 的选择子 → 原版功能编号（一张表）。`doCommand(by:)` 先换成功能编号，再走 `runKeyCommand`。
- `runKeyCommand(code)`：两条路共同的入口。补完窗口的前处理 → インクリメンタルサーチ中的处理 → `CommandTable.perform`（ビューモード・记录・次数・オートスクロール）。
- `handleKeyBeforeInputMethod(event)`：`keyDown` 里的先后顺序写成一个函数：有未确定文字 → 输入法；补完窗口的一览移动・决定；按键分配表 → `runKeyCommand`。
- `typeNewline()`：没有分配的 Enter（原版 F_WCHAR 的 CR）。インクリメンタルサーチ中只退出；ビューモード不输入；和文字输入一样计数，键宏记 `Char(13)`。
- 删除：`isEditingSelector`、`keyMacroSelectorCodes`・`recordKeyMacro(selector:)`、`isearchHandleSelector`。

## 行为的变化（两条路原来不一致的地方）

- B 路的移动・删除等现在也计入「ファイルのプロパティ」的命令执行次数（原版所有命令都在 HandleCommand 里 `++m_nCommandExecNum`）。
  `ViewModeCommandTests.testViewModeIgnoresTypingAndInputMethod` 的次数因此从 1 改为 2。
- 没有分配的 Enter 也计入执行次数（和文字输入 `insertText` 一样）。
- B 路的 Esc・全选・单词选择・行选择・画面中央・一行滚动等现在也记入键宏（以前 B 路的表里没有）。
- ビューモード中进行インクリメンタルサーチ时，B 路的 Backspace・Tab 现在和 A 路一样作用于搜索字符串（以前直接被ビューモード挡掉）。

## 删除的没人调用的桥接方法

`EditorBridge.h/.mm` 里 App 和测试都没有调用的 8 个：`profileDirectory(_:)`、`MacroCore.findFunction(_:)`、`formatKeyMacro(_:)`、
`BackupCore.makeBackup(of:handler:)`、`PrintCore.headerHeight(_:)`・`footerHeight(_:)`・`correct(_:field:)`、`hasFuncListMark(_:)`。
核心库里对应的函数有自己的测试，不删。检查报告里列的 `findBookmark`・`findDiffMark`・`putFile`・`compare(with:)`・`findBracketPair(at:)` 实际上有人用，不删。

## 测试

`app/Tests/KeyInputTests.swift`：

- 表里每个功能编号都已移植；编辑画面自己实现的所有 macOS 选择子都经过功能编号（或者是不改写的段落移动、或者是 Enter）。
- 同一功能从按键分配和从 macOS 选择子走，文书・光标・选择・执行次数・键宏记录都相同（有选择／无选择各一遍）。
- 剪贴板・撤销、ビューモード、インクリメンタルサーチ中，两条路结果相同。
- Enter 的计数・键宏・ビューモード。
