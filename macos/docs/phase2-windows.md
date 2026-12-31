# 阶段 2 第 26 步：窗口框架

**结论**：编辑窗口改由 AppKit 的文档框架（`NSDocument`）管理。一个文件一个窗口，所有窗口都在同一个进程里。能同时打开多个文件，用「ウィンドウ」菜单、Cmd+\`、窗口标签切换。同一个文件不会被打开两次。修改过的文件关闭时会问是否保存，也可以「上書き保存」和「名前を付けて保存」。自动测试 6 个全部通过（合计 24 个）。

## 与原版的对应

| 原版（Windows） | Mac 版 |
| --- | --- |
| 一个编辑窗口一个进程（`CNormalProcess`），由控制进程（`CControlProcess`）管理共通设置 | 一个进程。共通设置由核心库在启动时读入（第 24 步），所有窗口共用 |
| 编辑窗口 `CEditWnd` | `EditorWindowController`（一个文件一个） |
| 文档 `CEditDoc` | `SakuraDocument`（`NSDocument` 的子类），内容在核心库的文档里 |
| 已经打开的文件再打开时，切换到那个窗口 | 相同（`NSDocumentController` 处理） |
| 标题「ファイル名 (更新)」、无题时「(無題)」 | 相同。副标题显示编码 |
| 关闭修改过的文件时询问是否保存 | 相同（macOS 标准的对话框） |
| 「タブまとめ表示」 | macOS 的窗口标签。默认按系统设置（「打开文稿时首选标签页」），在「ウィンドウ」菜单里可以合并全部窗口、显示标签栏 |
| 「次のウィンドウ」「前のウィンドウ」 | 「ウィンドウ」菜单里，按打开的顺序切换（标签也算一个窗口） |
| 最后一个窗口关闭后，控制进程留在任务托盘 | 最后一个窗口关闭时 App 退出（第 9 步已确认的偏离项） |

## 关闭和退出的询问（1.0.2，卡死测试）

以前有几种顺序会让 App 退不出去，只能强制结束：

- **保存・打开的面板开着时切到别的标签**：把窗口藏起来时，macOS 会把面板从窗口上摘掉，切回来也不再出现，文档一直在等它的答案。现在切走之前先取消面板（和按「キャンセル」一样：打了一半的文件名没有了，内容不动），可以再按 ⌘S。
- **⌘W 的「変更を保存しますか?」没有答，又去别的窗口按 ⌘Q**（或「このタブ以外を閉じる」等）：同一个文档会叠出两个询问，后一个留在已经关掉的窗口上，谁也答不了。现在一个文档只问一次，答案交给所有在等的（`SakuraDocument.canClose`）。
- **退出的询问在别的标签后面时再按 ⌘Q**：macOS 什么也不做，看起来像没反应。现在切到正在等答案的询问（`SakuraApplication.terminate`）。
- 询问开着切到别的标签再切回来，Esc・Return 不管用：焦点移回询问（`TabGroups.focusSheetShownAgain`）。
- ビューモード 里改过的文档，用「すべて閉じる」时回答什么都关不掉：告诉 macOS 是哪个文档（以前传的是空的）。

测试：App `CloseQuestionTests.swift`，界面测试 `HangFixUITests`（保存面板、两个询问、⌘Q）。

## 一次打开很多文件（1.0.2）

拖进来很多文件、或者在「開く」里选了很多个时，以前一次全部打开，100 个文件画面要停 5 秒左右。现在一个一个地打开，每打开一个就画一次画面、处理一次按键（`SequentialOpener.swift`）：

- 最后一个文件最先出来，马上能打字，打的字都进这个文件。其余的不换输入对象，加在它后面：合并标签时是藏着的标签（切过去才画），不合并时是后面的窗口。
- 全部打开以后，标签的顺序、窗口的前后顺序、「最近使ったファイル」和以前一样。
- 打开的途中做了别的事，结果也和「先全部打开再做」一样：
  - 关掉最前面的文件：剩下的里最后一个出来。要是已经换到别的窗口，就留在那里。
  - 进入全屏：等全屏的动画做完再接着（动画的途中出现新窗口，macOS 会中断全屏）。其余的窗口在桌面上（合并标签时是全屏里的标签）。
  - 隐藏 App、换到别的桌面：回来以后再接着出窗口（合并标签时不用等）。
  - 「すべて閉じる」「このタブ以外を閉じる」「編集の全終了」等：先停下来。关完了，还没打开的文件里本来会一起关掉的，不再打开；在保存的确认里选了「キャンセル」，就接着打开。
- 仍然按顺序一个一个拿到最前面的情况：设了「オープン後自動実行マクロ」（要在那个文件里运行）；会变成 macOS 的标签（系统设置「打开文稿时首选标签页」是「始终」，或者不合并标签、正在看全屏的窗口）。
- 从 Finder、Dock 一次打开很多文件是 macOS 打开的，不经过这里。

启动时恢复藏着的标签（`HiddenTabs`）也一样：一个一个地读，窗口和画面等切过去才做。沙盒里要有书签才读得了，所以开着的文件的书签都留着；超过 36 个时，光标的位置等也另外存着（[phase2-sandbox-files.md](phase2-sandbox-files.md)）。

测试：App `SequentialOpenerTests.swift`・`HiddenTabsTests.swift`，界面测试 `Retest9FixUITests`（打开的途中打字、全屏、隐藏、换到别的 App・桌面，在沙盒里开着 40 个标签退出再启动）。

## 这一步加进来的功能

- **新建**（Cmd+N）、**打开**（Cmd+O，可以多选）：打开对话框、Finder 的「打开方式」、拖到 Dock 图标都走同一个处理。Finder 的「打开方式」里会列出这个 App，但不会抢走默认的打开程序。
- **保存**：「上書き保存」（Cmd+S）、「名前を付けて保存」（Shift+Cmd+S）。用核心库直接写进目标文件（与原版相同，不经过临时文件），沿用打开时的编码和 BOM。保存对话框里选编码、换行符在第 30 步加入。原版没有自动保存到原文件和版本浏览，这里也关掉了。
- **修改标记**：是否修改以核心库为准，撤销回到保存时的内容就不算修改（与原版相同），标题的「(更新)」和关闭按钮上的圆点一起变。
- **窗口标签**：所有编辑窗口可以合并成标签，标签之间可以切换和拖开。

## 两处宽字符用法的处理

阶段 1 的字符类型方案（`phase1-char-type.md`）里，有两处 `char16_t` 用不了的标准库写法留到这一步：

- `_main/CCommandLine.cpp`（`std::wregex`）：解析启动参数（文件名、`-R`、`-CODE=` 等）。Mac 的 App 由 Finder、Dock、`open` 命令用 Apple Event 打开文件，不经过这个命令行，所以 **Mac 版不编译这个文件**。以后如果要做命令行工具（例如在终端里 `sakura 文件名`），再用 Onigmo 改写这一处。
- `util/window.cpp`（`std::wostringstream`）：整个文件是 Win32 窗口和对话框的辅助函数（字体、DPI、对话框控件），Mac 版的窗口用 AppKit，**不编译**。

两个文件都没有修改，Windows 版不受影响。

## 现在还没有的

- 原版的设置「タブまとめ表示」等还没有接到 macOS 的标签上（第 39 步，共通设置窗口）。
- 「最近使ったファイル」菜单、重启后的权限保留（第 31 步，沙盒文件访问）。
- 保存时选编码、换行符，SJIS 表示不了的字符的警告（第 30 步）。
- 原版的 Grep 结果窗口、大纲窗口等辅助窗口（阶段 3）。

## 请你确认（可选）

在终端里逐条运行（第一次构建要几分钟）：

```sh
cd /Users/shenzhe/sakura-mac/sakura-mac
git checkout macos
git pull
git submodule update --init externals/Onigmo externals/bregonig externals/cmigemo
cd macos/app
xcodegen generate
open SakuraMac.xcodeproj
```

Xcode 打开后按 Cmd+R 运行，然后试：

1. Cmd+O 打开两三个文件（可以在对话框里按住 Cmd 多选），每个文件一个窗口，标题是文件名。
2. 「ウィンドウ」菜单里有打开的窗口一览，点一下就切换；「次のウィンドウ」「前のウィンドウ」也能切换。
3. 「ウィンドウ」菜单里选「すべてのウインドウを結合」（macOS 自动加的项目），窗口变成标签。
4. 在一个窗口里输入几个字，标题出现「(更新)」；Cmd+W 关闭时问是否保存。
5. 再打开一次已经打开的文件，不会多出一个窗口，而是切换到原来的窗口。

## 测试

`macos/app/Tests/SakuraDocumentTests.swift` 的 6 个测试：

- **同时打开多个文件并切换**（完成标志）：两个文件各自一个窗口，标题是文件名，类型按扩展名；切换到哪个窗口，输入就进哪个文件。
- 窗口合并成标签，标签之间切换。
- 修改后标题加「(更新)」，撤销后去掉，关闭按钮的标记一起变。
- 新建的文档是「(無題)」；另存为、覆盖保存的字节正确，按扩展名换类型。
- SJIS 的文件保存后还是 SJIS，字节不变。
- 打开不存在的文件报错。

以前的 18 个测试（桥接层、输入法）照旧通过。

## Touch Bar（2026-12-01 去掉）

原版 Windows 没有 Touch Bar，2023 年以后的新 Mac 也都没有。Mac 版自己没有写 Touch Bar 的代码，但 AppKit 会自动给输入框（`NSTextView`、对话框输入框的字段编辑器）在 Touch Bar 上放候选词、表情符号、文字格式的按钮。shin 决定不用 Touch Bar：`macos/app/Sources/TouchBarDisabler.swift` 在 App 启动时调用桥接层的 `macos/bridge/src/TouchBarSupport.mm`，把 `NSResponder` 和它全部子类的 `touchBar`・`makeTouchBar()` 换成返回 nil（遍历全部的类要用 Objective-C 写：Swift 里把类的一览转成 AnyClass 时，遇到 CloudKit 的代理类会崩溃），菜单里也不出现「Touch Bar 的自定义」。测试是 `macos/app/Tests/TouchBarTests.swift`（`NSTextView`、字段编辑器、搜索框、编辑画面、窗口、App 都没有 Touch Bar；菜单里没有自定义项）。

## 文件

新建：

- `macos/app/Sources/SakuraDocument.swift`：文档（`NSDocument`）
- `macos/app/Tests/SakuraDocumentTests.swift`：测试
- `macos/docs/phase2-windows.md`：本文档

修改：

- `macos/app/Sources/EditorWindowController.swift`：由文档管理，窗口标签、标题
- `macos/app/Sources/AppDelegate.swift`：启动顺序（在打开文件之前启动核心库），次／前のウィンドウ
- `macos/app/Sources/MainMenuBuilder.swift`：新規作成、開く、上書き保存、名前を付けて保存、次／前のウィンドウ
- `macos/app/Config/Info.plist`：文档类型（任何文件都能打开）
- `macos/app/project.yml`：测试编入文档和窗口的源文件
- `macos/docs/phase1-char-type.md`：两处宽字符用法的结论
- `macos/README.md`：文档链接

原版 `sakura_core` 的文件和核心库这一步没有修改。
