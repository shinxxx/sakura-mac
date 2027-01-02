# 自动测试

2026-11-15 起，每一步都用自动测试确认，不再每一步都在 Mac 上手动确认：

- **逻辑的步骤**（编码、排版、编辑命令等）：单元测试全部通过就算完成。
- **每 3～5 步**项目负责人在 Mac 上集中手动确认一次（看画面、手感这类测试看不出来的地方）。
- 每一步的测试由 Claude 通过 Remote Control 在项目负责人的 Mac 上运行 `macos/tools/run-tests.sh`，只报告结果和失败时的截图。

## 三层测试

| 测试 | 位置 | 确认什么 | 在哪里运行 |
|---|---|---|---|
| 核心库测试（C++、GoogleTest） | `macos/core/tests/` | 原版代码在 Mac 上的行为：编码转换、排版、编辑命令 | CI（`core-tests-macos`）、本机 |
| App 单元测试（Swift、XCTest） | `macos/app/Tests/` | 桥接层、编辑区视图、文档的读写（不显示窗口，直接调用） | CI（`build` 的 `Test bridge`）、本机 |
| 界面测试（XCUITest） | `macos/app/UITests/` | 真的启动 App，用键盘和菜单操作一遍主要功能 | CI（`build` 的 `UI tests`）、本机 |

界面测试只走用户实际的操作路线，细节（各种边界情况）由前两层确认。
鼠标拖动的矩形选择这类坐标容易变的操作不放在界面测试里，由 App 单元测试确认。

## 在 Mac 上运行

```sh
cd /Users/shenzhe/sakura-mac/sakura-mac
git checkout macos
git pull
macos/tools/run-tests.sh            # 全部
macos/tools/run-tests.sh --no-ui    # 不跑界面测试
macos/tools/run-tests.sh --manual-check   # 集中确认用的截图（只跑 testManualCheck）
```

集中确认（用户 2026-12-05 要求尽量全自动）：`--manual-check` 只跑界面测试 `testManualCheck`，App 用测试模式（设置在临时目录）
自动打开菜单・对话框・设定画面・文件树等，截图和文字记录（notes-*）按名字放进结果文件夹的 `manual-check/`。
不需要用户在 Mac 上点「允许」（不用 computer use）。Claude 用 device 的文件夹工具把截图取到云端逐张查看，再附在报告里。
以后的集中确认在 `testManualCheck` 里加项目。
CI 的界面测试也跑 `testManualCheck`（`TEST_RUNNER_SAKURA_MANUAL_CHECK=1`），截图・记录由「Print step screenshots」写进日志，
Claude 用 `macos/tools/compare64/fetch.sh <run> build <文件夹>` 取出来查看（不需要用户的 Mac，也不需要推送）。

需要 Xcode、CMake、XcodeGen（`brew install xcodegen cmake`）。不需要开发者账号：测试用本机签名（ad-hoc）。
`xcode-select` 指向 Command Line Tools 时，脚本自动改用 `/Applications` 里的 Xcode（只在这次运行里，不改系统设置）。
界面测试运行时会真的打开窗口、操作键盘，这期间不要动鼠标和键盘。

run-tests.sh 编译的测试版用自己的 Bundle ID `com.hanagumo.texteditor.autotest`（xcodebuild 的 `SAKURA_APP_ID`，见 project.yml），
设置・容器和用户自己用的 App 分开，启动・结束测试版时不碰用户开着的 App（2026-12-22 用户要求）。测试完删掉测试版。
自己用 xcodebuild 编译测试版时也要加 `SAKURA_APP_ID=…`；打开容器外的测试文件要用 `build-for-testing` 编的
（只用 `build` 编的没有下面说的读取的例外，会弹出「没有权限」）。
输入法（第 37 步加，2026-11-28 项目负责人同意）：开始时记下当前的输入法，结束或中途被打断（Ctrl+C 等）时自动切回；
开始时已经停在「Unicode 十六进制输入」（XCUITest 打字时临时切换、中断时留下来的）时先切回 ABC。不动别的输入法的设置。
切换用 `macos/tools/inputsource.swift`（第一次运行时编译到 `build/inputsource`），结果里的「输入法：…」一行就是确认。
有几组单元测试要 App 自己的文档管理（`SakuraDocumentController`）和文档种类，在 xctest 的进程里会被跳过。
run-tests.sh 和 CI 在后面用 `macos/tools/alone-tests.sh` 把它们放进 App 的外壳里再跑一次（画面上什么都不出现，约 30 秒；这里有跳过的也算失败）。
新写的测试里有「先にふつうの NSDocumentController が作られている」就跳过的，要加进这个脚本的清单。
测完删掉测试用的 App（`macos/app/build/Build/Products/Debug/` 的 App 和 `macos/app/build/sandbox-test/`，每次重新生成），免得启动台・App 搜索里多出几个「Sakura Note」。
App 编完后还确认 App、桥接层框架、核心库只含 arm64（`macos/tools/check-arch.sh`，Mac 版只支持 Apple 芯片；结果里的「架构：只含 arm64」）。

每步的 PR 合并之后（2026-12-02 shin 同意）：在 Mac 上把 `macos` 分支的 Release 版装到 `/Applications`，双击打开的总是最新版。

```sh
git checkout macos && git pull --ff-only
macos/tools/install-app.sh            # 构建 Release → 检查（只含 arm64、同梱字体 6 个、签名、没有 Hardened Runtime、能启动）→ 旧版移到废纸篓 → 装新版
macos/tools/install-app.sh --dry-run  # 只构建和检查
```

App 正在运行时不装（请先退出）。构建号是「年月日.时分」。旧版是 root 等别的用户的时候不装（移动它要密码），请先自己把它拖到废纸篓，只需一次。设置（`~/Library/Containers/com.hanagumo.texteditor`）不动。日志在 `macos/app/build/install/<时间>/`。

`testSandboxedFileReopensFromRecentFilesAfterRestart`（第 31 步）只在 run-tests.sh 里运行（CI 上跳过）：
为界面测试编译的 App 被 Xcode 加了「整个磁盘可以读」的沙盒例外（`temporary-exception.files.absolute-path.read-only = /`），
所以 run-tests.sh 复制一份 App 到 `macos/app/build/sandbox-test/`，去掉这个例外、换一个 bundle ID 重新签名，测试用这一份。
它在测试程序自己的容器（测试程序也在沙盒里）的 `SakuraMacUITest/` 放一个文件（对 App 来说是沙盒外），先确认不经过对话框打不开（App 真的在沙盒里），
再用「開く」对话框选它打开，退出重开后从「最近使ったファイル」打开，确认安全书签有效。测试完删掉文件。
第一次运行界面测试时，macOS 可能要求允许 Xcode 控制电脑（「辅助功能」或「自动化」），点允许即可。

结果放在 `macos/app/build/test-results/<时间>/`：

- `summary.txt`：结果摘要（屏幕上打印的内容）
- `app.xcresult`：Xcode 的完整结果，双击用 Xcode 打开
- `failures/`：失败的界面测试当时的截图
- `screenshots/`：界面测试留下的截图（全部，`manifest.json` 里有名字）
- `store-screenshots/`：商店用的截图（第 53 步，`testStoreScreenshots` 的截图合成的 2880×1800 的图，见 [phase4-store.md](phase4-store.md)）
- `*.log`：各阶段的完整日志

核心库的测试之后还运行商店资料的检查（`macos/tools/store/check_store.py`，含审核备注；它的测试 `test_check_store.py`）和发布工具的测试（`test_store_upload.py`、`test_asc.py`，不连网）。

全部通过时脚本返回 0，有失败时返回 1。

## 界面测试模式

界面测试用 `-SakuraUITesting YES` 启动 App（`macos/app/Sources/UITesting.swift`），这时：

- 设置文件放在临时目录，退出时不保存设置，不影响自己平时用的设置；
- 复制、粘贴用测试专用的剪贴板，不影响系统剪贴板；
- 编辑区只用英文输入；对话框的输入栏成为输入对象时切换成「ABC」（不限制输入法：XCUITest 输入汉字时要用「Unicode 16 进制输入」）。不被中文、日文输入法影响。

界面测试里做不出来的情况，用只在 Debug 版有的参数和命令做出来（1.0.2 起，`HangFixUITests`）：`-SakuraUITestingQuitWhileSaving YES`（保存刚开始写就结束 App）、
`-SakuraUITestingMaxLineBytes 字节数`（把「一行太长」的上限变小）；写到测试专用的剪贴板 `jp.sakura-editor.uitesting.space` 的命令 `tab <序号>`（按手前窗口的标签）、`window <序号>`（把那个编辑窗口拿到前面）、`open <名字>`（在设置文件夹里做一个文件并打开）、
`openmany <名字> <名字>…`（和在「開く」里选了这几个文件一样）、`away`・`back`（把编辑窗口移到别的桌面・移回来）。

编辑区把全部文字作为辅助功能的值（`accessibilityValue`）公开，标识是 `editor`，测试用 `app.textViews["editor"].value` 读出文字来比较。

### 中文・日文输入法的测试（第 50 步）

- 单元测试 `CJKInputTests`：用 `NSTextInputClient` 的 `setMarkedText`・`insertText` 模拟输入法（未确定文字、分文节转换、确定、Esc 取消），再测贴付、撤销、字形的绘制（宽度、不重叠、各字形不同），以及 UTF-8・UTF-16・SJIS・EUC-JP・GBK・GB18030・Big5 的保存（逐字节对照）和重新打开。不依赖用户 Mac 上的输入法，GitHub 上也跑。
- 界面测试 `testJapaneseInputMethod`・`testChineseInputMethod`：用真的输入法（日文ローマ字入力、简体拼音）。`-SakuraUITestingInputSource <ID>` 让编辑区成为输入对象时切换到这个输入法。按键的经过：测试把要按的键写到测试专用的剪贴板 `jp.sakura-editor.uitesting.keys`，App 看到后按 US 配列的虚拟键码一个一个做成按键事件，交给编辑区的 input context（输入法）。不用 `XCUIApplication.typeText`（把文字直接交给 App，经过不了输入法；按键时还会临时切换键盘，日文输入法因此把输入中的文字确定掉），也不从测试程序发送 `CGEvent`（需要「辅助功能」的权限）。未确定文字通过编辑区的 `accessibilityPlaceholderValue` 读出。没有启用这个输入法的机器（GitHub）上跳过，不替用户启用。测试结束时切回开始时的输入法，run-tests.sh 结束时再确认一次。
- 界面测试的截图（`keepScreenshot`，只截窗口；失败时的截图也只截 App 的窗口，不截全屏）由 run-tests.sh 导出到 `<输出目录>/screenshots/`。

## 加测试

- 每一步加新功能时，在对应的层加测试；界面测试只加用户会走的主要操作。
- 核心库加了测试文件后要重新运行 `cmake -S macos/core -B build/mac-core`。
- App 的测试文件放进 `Tests/` 或 `UITests/` 后重新运行 `xcodegen generate`。

## 性能测试（第 36 步）

- 核心库的 `MacPerfTest.*`、App 的 `PerformanceTests` 在普通的测试里一起运行（Debug，上限定得宽，只防止明显变慢）。
- CI 的 `core-perf-macos` 用 Release 构建量核心库的时间，`perf-windows` 在 Windows 上用官方版的宏量同样的操作，
  两边的时间写在各自 job 的 Summary 里。详见 [phase2-performance.md](phase2-performance.md)。

## 共通設定窗口（第 39 步）

- App 的 `CommonSettingsTests` 大多用假的设置（没写过的项从核心库读，写的值留在测试里），不改测试进程的设置；`testOKAppliesToCore` 用真的核心库，结束时改回去。
- 确认对话框、文件夹的选择换成测试用的、字体的选择、「ウィンドウの位置と大きさ」对话框换成测试用的（`CommonSettingsPages.confirm`、`inform`、`chooseFolder`、`chooseFont`、`runWinSizeDialog`），不出模态窗口。详见 [phase3-common-settings.md](phase3-common-settings.md)。

## タイプ別設定窗口（第 40 步）

- App 的 `TypeSettingsTests` 与共通設定相同，大多用假的设置（`CommonSettingsTests.FakeStore`，节是 `Types(N)`）；
  `testOKAppliesToCoreAndOpenEditors` 用真的核心库，结束时改回去。
- 文件的选择、编辑画面的字体、颜色的选择、文字色統一・強調キーワード 的对话框、消息换成测试用的（`TypeSettingsPages.chooseFile`、`editorFont`、
  `chooseColor`、`runSameColorDialog`、`runKeywordSelectDialog`、`chooseImportFile`、`chooseExportFile`、`showMessage`），不出模态窗口。详见 [phase3-type-settings.md](phase3-type-settings.md)。

## キー割り当て・メニュー的设置（第 41 步）

- App 的 `KeyBindTests`、`MainMenuSettingsTests`、`CustomMenuToolbarTests` 与共通設定相同，大多用假的设置（节是 `KeyBind`、`MainMenu`、`CustMenu`、`Toolbar`）；`testOKAppliesToCore` 用真的核心库，结束时改回去。
- 文件的选择、消息换成测试用的（`TypeSettingsPages.chooseImportFile`、`chooseExportFile`、`showMessage`）。详见 [phase3-command-settings.md](phase3-command-settings.md)。
- 设置窗口的外观：`PropLayoutTests` 确认所有设置页和对话框里没有被截断的文字、字号没有缩小、控件不重叠。

## 编辑辅助功能（第 44 步）

- 核心库 `test-mac-edit-support.cpp` 的 `*WindowsComparison` 把结果写成文字，与 `data/editsupport/expected/` 比较；CI 的 `edit-support-windows`
  在 Windows 上用官方版 sakura.exe 的宏和 GNU diff 做同样的操作，与同一个 `expected/` 比较。`SAKURA_EDITSUPPORT_UPDATE=1` 时写出 `expected/`（改了样本以后）。
- 差分的样本由 `macos/tools/editsupport/make_diff_samples.py` 生成。
- App 的 `ISearchTests.testMigemo` 用仓库里的测试用词典（`externals/cmigemo-dict` 的 zip，App 不附带）。
- 对话框（DIFF差分表示、ファイル内容比較、タグジャンプ一覧）、ファイル的选择换成测试用的（`DiffDialogController.runModal`・`chooseFile`、
  `CompareDialogController.runModal`、`TagJumpListDialogController.runModal`），比较的对象窗口换成测试用的（`EditingDocument.all`）。

## マクロ（第 45 步）

- CI 的 `macro-windows` 在 Windows 上用官方版 sakura.exe 执行 `Tests/MacroSamples/WindowsCompare.js`，与 `WindowsCompare.txt` 比较；Mac 版由 `JSMacroTests.testWindowsCompare` 执行同一个宏、比较同一个文件。详见 [phase3-macro.md](phase3-macro.md)。
  第 55 步的宏用小命令是 `WindowsCompare55.js`・`WindowsCompare55.txt`（`JSMacroTests.testWindowsCompare55`）。
  第 56 步的单词・行单位的编辑是 `WindowsCompare56.js`・`WindowsCompare56.txt`（`JSMacroTests.testWindowsCompare56`）。合并的消息框由 `windows-macro.ps1` 关闭，文字以「dialog=」行加在结果最后。
  第 57 步的大小写・全半角・TAB 转换和插入是 `WindowsCompare57.js`・`WindowsCompare57.txt`（`JSMacroTests.testWindowsCompare57`）。
  第 58 步的编码转换和ビューモード是 `WindowsCompare58.js`・`WindowsCompare58.txt`（`JSMacroTests.testWindowsCompare58`）。
  第 59 步的复制的各种方式和剪贴板格式的宏函数是 `WindowsCompare59.js`・`WindowsCompare59.txt`（`JSMacroTests.testWindowsCompare59`）。

- 核心库 `test-mac-macro.cpp`：関数表、キーマクロ（.mac）の読み書き（原版の書式、エスケープ、読み込みエラーのメッセージ）、ExpandParameter、Cookie、JScript の前処理。
- App 的 `KeyMacroTests`：記録（入力・矢印キー等の選択子・キー割り当て・ダイアログ）→ RecKey.mac → 実行（一つの取り消し単位）、保存・読み込み、
  読み込みエラーのメッセージ、記録する引数（原版 AddLParam）、MacroHost の命令・関数。
  ファイルの選択・エラーとメッセージボックスは換えてある（`EditorTextView.chooseKeyMacroSaveURL`・`chooseKeyMacroOpenURL`、`MacroHost.showError`・`messageBox`・`inputBox`）。
  RecKey.mac はテストの設定フォルダー（マクロ用フォルダーの既定）に書いて、終わったら消す。
- 界面测试 `testKeyMacroRecordAndExecute`：メニューで記録開始 → 入力・矢印キー → 記録終了 → 実行 → 一回の ⌘Z で戻る。タイトルの【キーマクロの記録中】も確かめる。詳しくは [phase3-macro.md](phase3-macro.md)。
- App 的 `JSMacroTests`（PR B）：原版のヘルプの JScript のサンプル（`Tests/MacroSamples/`）と CopyDirPath.js を実行して結果を確かめる。
  WScript.Shell の Popup は `JSMacroRunner.popup`、キャンセルの窓口は `JSMacroRunner.cancelPanelDidShow` で差し替える。登録マクロ・自動実行は本物の核心库の設定を変え、終わったら戻す。
  `CommonSettingsTests.testMacroPage`：共通設定『マクロ』。
- 界面测试 `testJScriptMacroFromMenu`（名前を指定してマクロ実行、Popup、エラー）、`testRegisteredMacroAndCancelDialog`（共通設定で登録 → 登録済みマクロ、キャンセルの窓口）。
  キャンセルの窓口はスクリプトの実行中なのでアクセシビリティの一覧に出てこない：画面の写真で確かめて Esc でキャンセルする。

## ファイルの安全機能（第 46 步）

- 核心库 `test-mac-backup.cpp`：备份文件名的书式、作成（世代、文件夹、更新日时）、确认、ごみ箱。`BackupWindowsComparison` 按 `data/backup/cases.tsv` 的步骤做备份，
  把结果写成文字与 `data/backup/expected.txt` 比较；CI 的 `backup-windows` 在 Windows 上用官方版 sakura.exe 做同样的步骤（`macos/tools/backup/windows-backup.ps1`），与同一个 `expected.txt` 比较。
- App 的 `FileSafetyTests`：保存时的备份、外部修改后保存不出 NSDocument 的确认、自动保存、文件更新的监视。
  对话框换成测试用的（`SakuraDocument.backupHandler`、`FileSafetyAgent.queryFileUpdate`），时钟（`FileSafetyAgent.clock`）、活动窗口的判断（`isActiveWindow`）、
  自动保存的保存（`performAutoSave`）也可以换；文档的 500 ms 计时器停掉，测试直接调用 `checkAutoSave`・`checkFileTimeStamp`・`onEditTimer`。
  `FolderAccess.choose` 换成失败的：沙盒外不应该请求文件夹的许可。改的共通设定在 tearDown 里改回去。
- 界面测试 `testFileUpdateQueryReload`・`testFileUpdateAutoload`：测试程序在自己的容器里改 App 打开的文件，「ファイルが更新されました」出来，按 再読込(R)／以後未編集で再読込(L)。
  `testBackupOnSave`：共通設定『バックアップ』打开备份，⌘S 后有 .bak；作成前に確認する 时 キャンセル 不保存、はい 保存。
  测试程序读不了 App 容器里的文件（只知道有没有），内容由 App 重新启动后打开来确认。详见 [phase3-file-safety.md](phase3-file-safety.md)。

## 界面本地化（第 48 步）

- 核心库 `test-mac-l10n.cpp`：日文的全部字符串编号英文、中文都有（语言包缺的由 `macos/tools/l10n/rc_supplement.json` 补）、英文里没有日文、中文里没有假名，
  功能名・主菜单按选的语言，换语言时 タイプ名「基本」・日付書式・szLanguageDll 像原版一样转换。
- App 的 `LocalizationTests`：源代码里的日文都经过 `L10n.tr`、`L10n.tr` 的文字英文・中文都有翻译、对话框布局 JSON 各语言的控件一致且已翻译、
  共通設定・タイプ別設定的全部页在英文・中文下没有日文也没有被截断的文字、主菜单、日付・時刻的书式。
- 界面测试 `testInterfaceFollowsSystemLanguage`：用 `-AppleLanguages (en)`・`(zh-Hans)` 启动，确认菜单、无题的标题、共通設定各页，并保存截图 `l10n-<语言>-<页>`。
  其他界面测试固定用 `-AppleLanguages (ja)`（按原版的日文写）。
- `DialogScreenshotTests.testLocalizedSettingsShots`：英文・中文的共通設定・タイプ別設定・Grep 的截图（`$TMPDIR/sakura-dialog-shots/l10n-*.png`）。
- CI 的 `check-encoding`：重新生成 `Resources/*.lproj` 并确认与提交的一致（`make_prop_dialogs.py`、`make_strings.py --check`）。详见 [phase3-l10n.md](phase3-l10n.md)。

## ヘルプ（第 49 步）

- 核心库 `test-mac-help.cpp`：`HelpContextID`（原版 `FuncID_To_HelpContextID`）的编号与原版相同，「種別」里全部功能的话题的页（`help/sakura/res/HLPnnnnnn.html`）都在（`sakura.hhp` 的 [ALIAS] 有 2 处书写遗漏，`make_help_data.py` 用同名的页补上）。
- App 的 `HelpTests`：目次・キーワード・话题・注记的页都在 bundle 里，全部页（help/sakura、help/macro）里的链接不断（原版自身的 1 处书写错误除外），
  功能・对话框・设置的页打开原版的那一页（「ヘルプ」按钮有 13 个对话框、设置窗口的「?」），右键显示原版 Cshelp.txt 的说明，Mac 版没有的功能的页有注记，
  ヘルプ窗口的目次同步・戻る・進む・ホーム・非表示・キーワード・検索、帮助以外的链接用浏览器（换成测试用的），コマンド一覧，macOS 帮助菜单的搜索。
- 界面测试 `testHelpWindow`：ヘルプ > ヘルプ目次・キーワード検索、検索 的タブ、戻る・ホーム、検索ダイアログの「ヘルプ」、项目的右键说明，保存截图 `step49-*`。
- CI 的 `check-encoding`：`make_help_data.py --check`（`HelpTopics.json` 与原版的帮助生成的结果相同）。详见 [phase3-help.md](phase3-help.md)。

## ツールバー・タブバー・ステータスバー（第 38 步）

- 核心库 `test-mac-statusbar.cpp`：行・桁（排版位置、`bLineNumIsCRLF`、`bDispColByChar`）、改行コードの名前、カーソル位置の文字コード（文書の文字コード、
  `bDispUtf8Codepoint`・`bDispSPCodepoint`、SJIS で Unicode 表示）、各種コード（原版 ShowCodeBox）。
- App 的 `StatusBarTests`：`testSameAsWindows` 按 `Tests/StatusBarSamples/cases.txt` 打开样本文件、从开头向下 N 次・向右 M 次移动，把各栏的文字与
  `expected/statusbar.txt` 比较；CI 的 `statusbar-windows` 在 Windows 上用官方版 sakura.exe 做同样的操作（`macos/tools/statusbar/windows-statusbar.ps1`，SB_GETTEXTW 读各栏），
  与同一个文件比较，并保存 Windows 的窗口截图。其他：栏的宽度、双击・右键的功能、各种代码的对话框、消息进状态栏、显示的切换、工具栏的按钮・提示、标签的宽度・列表。
  `testScreenshots` 写出 `$TMPDIR/sakura-dialog-shots/statusbar-window.png`・`tabbar-window.png`（与 Windows 的截图对照）。
- 界面测试 `testWindowBars`：默认显示工具栏和状态栏、输入后行・桁变化、設定 > タブの表示 显示标签栏。
- 画面（左 Mac 版、右 Windows 版。Windows 版は CI の `statusbar-windows` の画面）：
  ![](images/step38/mac-statusbar.png) ![](images/step38/windows-statusbar.png)
  ![](images/step38/mac-tabbar.png) ![](images/step38/windows-tabbar.png)

## 窗口里的菜单栏（2026-11-29）

- App 的 `WindowMenuBarTests`：项目与上方菜单栏是同一组菜单、文字与 Windows 版相同（「ファイル(F)」…）、在标题栏下・工具栏上、高度和余白、窄时折行、
  点了在项目下打开、打开中换到别的项目、共通設定『ウィンドウ』「メニューバー表示(M)」。截图 `$TMPDIR/sakura-dialog-shots/menubar-window.png`，
  并自动确认每个项目的文字在项目里面（不被截断、不跑到隔壁）。打开菜单换成测试用的（`WindowMenuBarView.popUpForTesting`）。
- 单元测试・界面测试中「メニューバー表示」只存在内存里（不改自己平时用的设置），每次从显示开始。
- 界面测试 `testWindowMenuBar`：用窗口里的菜单操作（編集(E) > すべて選択 → 削除、変換(C) を開く），截图 `menubar-window`、`menubar-edit-open`、`menubar-select-all`、`menubar-search-open`、`menubar-common-settings`。详见 [phase2-menu-keys.md](phase2-menu-keys.md)。

## 宏用的小命令・オートスクロール（第 55 步）

- 核心库 `test-mac-macro-step55.cpp`、App 的 `MacroStep55Tests`、与 Windows 版比较 `WindowsCompare55.js`（CI 的 `macro-windows`）。
- 界面测试 `testAutoScrollMiddleButton`：XCUITest 不能按中ボタン。测试把操作（`down 0 80`・`click`・`move 0 -40`・`up`）写到
  测试专用的剪贴板 `jp.sakura-editor.uitesting.mouse`，App（`UITesting.swift`）做成中ボタン的事件交给编辑区，
  鼠标的位置也换成模拟的。不发送系统事件，所以不需要辅助功能的权限。详见 [phase5-step55.md](phase5-step55.md)。

## 单词・行单位的编辑（第 56 步）

- 核心库 `test-mac-line-edit-step56.cpp`、App 的 `LineEditCommandTests`、与 Windows 版比较 `WindowsCompare56.js`（CI 的 `macro-windows`）。详见 [phase5-step56.md](phase5-step56.md)。

## 大小写・全半角・TAB 转换和插入（第 57 步）

- 核心库 `test-mac-convert-step57.cpp`、App 的 `ConvertCommandTests`、与 Windows 版比较 `WindowsCompare57.js`（CI 的 `macro-windows`）。详见 [phase5-step57.md](phase5-step57.md)。

## 编码转换・解码保存・ビューモード・ファイルのプロパティ（第 58 步）

- 核心库 `test-mac-codecnv-step58.cpp`、App 的 `ViewModeCommandTests`、与 Windows 版比较 `WindowsCompare58.js`（CI 的 `macro-windows`）。详见 [phase5-step58.md](phase5-step58.md)。

## 复制的各种方式・剪贴板格式・文件操作（第 59 步）

- 核心库 `test-mac-copy-step59.cpp`、App 的 `CopyCommandTests`、与 Windows 版比较 `WindowsCompare59.js`（CI 的 `macro-windows`）。
- 界面测试 `testCopyCommandsFromMenu`（CI・Mac），沙盒界面测试 `testSandboxedFileOperations`（只在 `run-tests.sh`：文件夹的许可、テキストエディット、访达）。详见 [phase5-step59.md](phase5-step59.md)。

## 窗口分割・缩略图・窗口排列（第 60 步）

- App 的 `WindowSplitTests`、界面测试 `testWindowSplitMiniMapAndArrange`（CI・Mac）。详见 [phase5-step60.md](phase5-step60.md)。


## 输出窗口・Grep/DIFF 的命令・功能键・历史管理・配置文件・命令行参数（第 63 步）

- 核心库 `test-mac-history-step63.cpp`、App 的 `Step63Tests`、与 Windows 版比较 `WindowsCompare63.js`（CI 的 `macro-windows`：读 sakura.exe 的アウトプットウィンドウ）。
- 界面测试 `testStep63*`（CI・Mac）：真的带命令行参数启动 App，每个参数都有界面测试（-GROUP・-GOPT=U 不能做的理由见 [phase5-step63.md](phase5-step63.md)）。

## 别的桌面上的窗口的保存确认（2026-12-03）

- 窗口在别的桌面（Space）上时，退出・关闭的「要保存吗」显示在那个桌面上、看不到，App 像是退不出。现在确认之前先把窗口移到当前桌面并把 App 调到前面（`Sources/WindowToUser.swift`）。
- 界面测试 `testQuitAsksToSaveOnCurrentDesktop`（两个未保存的文档：整体的「変更内容を確認」和每个文档的确认都在当前桌面）、`testCloseAsksToSaveOnCurrentDesktop`（关闭窗口、取消后窗口留在当前桌面）。
  测试不能切换用户真正的桌面，所以 App（只在 Debug 版）用非公开的 CGS API 把自己的窗口放到一个看不见的桌面上，效果与在别的桌面上相同（2026-12-03 在实机上确认）。Release・App Store 版不含这部分。
  CI 的虚拟机上移不走窗口时跳过（XCTSkip）；用户 Mac 上的 run-tests.sh 里移不走就算失败。

## 打字・宏撤销・文件的修正（第 65 步）

- App 的 `Step65Tests`（第 64 步差异表 14〜22 项各有测试）、与 Windows 版比较 `WindowsCompare65.js`（14 撤销单位、15 ChgmodEOL、16 InsBoxText、17 缩进后的选择范围）。
- CI 的 `compare64-check`：拿第 64 步对照（`compare64-windows`・`compare64-mac`）的结果，用 `tools/compare64/check_fixed.py` 确认 14〜21 项的差异已经没有。
- 界面测试 `testStep65MacroFileOpenUndoAndBoxText`、`testStep65LossySaveAsksOnce`、`testStep65JapaneseInputKeepsSelection`（日文输入法，只在启用了日文输入法的 Mac 上跑）。
