# 全面重测的工具

Sakura Note 的全面重测（菜单・对话框・设定画面・系统相关，全部逐项）用的工具。第 6 次全面重测（2026-12，run11）用过的东西整理而成。
**以后全面重测一律用这里的工具，不要重新做。**

平时的 GitHub CI 和 `macos/tools/run-tests.sh` 不编也不跑这里的测试：`src/*.swift` 不在 Xcode 工程里，只有 `run-full-retest.sh` 在编译前临时接到 `macos/app/UITests/SakuraMacUITests.swift` 末尾，编完马上还原。

想知道旧版 macOS 上怎么样时，用 GitHub 的「Old macOS」（`.github/workflows/old-macos.yml`，Run workflow 手动启动，默认 macOS 15）：核心库、App 单元测试、界面测试全部跑一遍，截图和记录在产物里。产物 `old-macos-shots` 是 `unit/LayoutShotsTests.swift` 拍的：全部设定页・对话框・窗口的日文・英文・中文画面（174 张），和自动写出的「放不下的字・重叠」一览（`problems.txt`）。以前的 macOS 按钮的余白比较宽，和现在的 macOS 上拍的比较着看（第 9 次的 S375・S378 就是这样找到的）。App 支持 13.3 以后，更旧的机器 GitHub 已经没有了。

## 怎么跑

```bash
macos/tools/full-retest/run-full-retest.sh                    # 全部，约 11 小时
macos/tools/full-retest/run-full-retest.sh --groups new,menus # 只跑几组
macos/tools/full-retest/run-full-retest.sh --tests testV1_AutoSaveOnly
macos/tools/full-retest/run-full-retest.sh --resume           # 接着上次（成功的跳过）
macos/tools/full-retest/run-full-retest.sh --report-only      # 只出清单和遮截图
```

- 自己用 `caffeinate` 防睡眠。长时间运行时放到后台（`nohup … &`）。
- 开始时记下输入法，结束或被打断时切回（和 `run-tests.sh` 相同）。不改任何系统设置，不需要密码，不需要点「允许」。
- 结束时（被打断时也一样）删掉测试用的 App（`macos/app/build/full-retest-dd` 里的 `Sakura Note.app` 和沙盒副本；跑了 builtin 组时还有 `macos/app/build/Build/Products/Debug/Sakura Note.app`），并从系统的登记里去掉，不和 /Applications 的并存。跑完可用 `macos/tools/system-check/system-check.sh` 确认登记的副本只有 /Applications 的一个。

- 测试版的 bundle ID 是 `com.hanagumo.texteditor.autotest`（和 `run-tests.sh` 相同，环境变量 `SAKURA_APP_ID` 可改），设置和容器与用户自己用的 App 分开。
- 默认不启动 `/Applications` 里的 Sakura Note。要连它的关于窗口一起测时，给 `TEST_RUNNER_SAKURA_TEST_INSTALLED=1`。
- 打印测试可能弹出系统的「查找本地网络中的设备」提示。确认是测试版的提示时，自动按「不允许」（不会按「允许」）。
- `FULL_RETEST_DIR=<结果文件夹>`：`--resume`・`--report-only` 时指定接着哪一次。用那次自己的数据副本（`data/`），不会和后来跑过的别的测试混在一起。
- `--tests` 也可以写「类/测试」（例如 `Retest7FixUITests/testXxx`），后面加 `@2` 可以重复跑。
- `FULL_RETEST_CONFIG=Release`：用正式版的编译方式跑（用户用的就是这种；第 8 次有 2 个闪退只在正式版里出现）。builtin 组总是 Debug。

### 分组（`lists/`，顺序在 `order.txt`）

| 组 | 内容 | 大约 |
|---|---|---|
| builtin | `run-tests.sh --full-retest` 和 `--manual-check`（设定的每一页・对话框的截图） | 0.5 小时 |
| new | 改名、隔离标记、卡顿、上次问题的回归、关于窗口 | 0.2 小时 |
| menus | 9 种状态的菜单清单、逐项执行、右键菜单、工具栏、状态栏、系统菜单 | 4.3 小时 |
| dialogs | 每个对话框的每个控件、检查框、正则按钮、导入导出 | 3.2 小时 |
| settings | 共通设定・タイプ別設定的每个设定改了以后的实际效果 | 1.1 小时 |
| system | 编码、另存、大文件、外部修改、自动保存、备份、打印成 PDF、深色、标签、最近文件、重启 | 0.9 小时 |

`--groups suspects`（第 7 次全面重测时，看代码找出的可疑点的实测，大约 1〜2 小时）不在上面的「全部」里，要单独指定。多数项目只记下实际情况（结果是「?」），要看记录和截图判断。
第 8 次加的 `suspects8`（可疑清单 S101〜，约 1.5 小时）、`pinch`（捏合放大和其他功能的配合，约 20 分钟）、`effect`（改了设定以后是不是真的起作用，约 40 分钟）也要单独指定。
第 9 次加的 `suspects9`（可疑清单 S286〜 里要占屏幕的 42 个测试：全屏时的窗口・标签・文件比较、对话框关掉以后的焦点、设定里第二层的对话框、只用键盘操作一览、macOS 自带的辅助功能检查、「絵文字と記号」的面板、别的语言的 Mac、设定里的字体面板、退出要多久、macOS 恢复以前的窗口（重新登录以后）、「常に手前に表示」时的对话框、从 Finder 印刷、保存等面板开着时的快捷键等，约 3 小时）也要单独指定。
testT16（磁盘写满）和 testT22 的 S20 要先准备，没准备时自动跳过并写进记录：

```bash
hdiutil create -size 1m -fs HFS+ -volname S7SMALL /tmp/s7small.dmg && hdiutil attach -nobrowse /tmp/s7small.dmg
yes 0123456789abcdefghijklmnop | head -c 280000 > /Volumes/S7SMALL/s7full.txt
mkdir -p /private/tmp/s7new
mkdir -p /tmp/s8ro && echo readme > /tmp/s8ro/readme.txt && hdiutil create -ov -srcfolder /tmp/s8ro -volname S8RO -fs HFS+ -format UDRO /tmp/s8ro.dmg && hdiutil attach -nobrowse -readonly /tmp/s8ro.dmg
# 测完：hdiutil detach /Volumes/S7SMALL; rm -r /tmp/s7small.dmg /private/tmp/s7new
#       hdiutil detach /Volumes/S8RO; rm -r /tmp/s8ro /tmp/s8ro.dmg
```

时间是第 6 次实测的（每组各个测试最后一次的用时之和）。第 6 次连同之前的基线（`run-tests.sh` 全部，约 1.3 小时）、出问题后的重跑和补测，一共用了约 21 小时，安排时按一天算。

### 测试源文件（`src/`）

- `harness6.swift`：测试类 `R6UITests` 和共用的辅助函数（启动、菜单、对话框、截图、记录）。
- `new6.swift`：改名 N1、隔离标记 N2、卡顿 N3、上次问题回归 N4。
- `fix6.swift`：补测（关于窗口、备份的许可面板、卡顿对照组、ファイル 菜单后半、「閉じる」类）。
- `suspects7.swift`：第 7 次的可疑清单（S 编号）的实测，testT01〜testT36。改好的 bug 也用它确认。
- `helpers8.swift`：第 8 次加的共用函数（捏合・中键的命令、按控件编号改设定、画面的像素比较）。
- `suspects8.swift`（分组 `suspects8`）：第 8 次的可疑清单（S101〜S283）的实测，testU01〜testU78（带 b 的是改了方法重测的）。testU75（对话框的 3 种关法）只想重测几个时用 `TEST_RUNNER_U75_ONLY=印刷,バージョン情報`。
- `edgeguard.swift`：Dock 看守。测试算出来的位置在屏幕外面、或者贴着屏幕最下边时，macOS 会把鼠标停在屏幕边上，藏着的 Dock 就出来，点击会落在用户的图标上（第 8 次动到过图标；第 9 次发现 testT24 从第 7 次起一直在 Dock 上按右键）。所有用坐标的点击・拖动・移动都先在这里检查：移动改到屏幕里面，点击和拖动不做，并在结果里记一行 NG（testU121 确认它有效）。**文字很多的编辑区、行数很多的一览，框的高度是全部内容的高度，不要按比例取位置**：用 `app.scrollViews["editorPane"]`，或者从左上角算几点
- `suspects9.swift`（分组 `suspects9`）：第 9 次的可疑清单（S286〜）里要占屏幕的实测，testU79〜testU129（testU100 是随机操作，没有放进 `lists/`；testU126・testU128 只在 GitHub 上跑：会切换输入源、打开保存面板，在平时用的 Mac 上直接结束；种子和秒数用 `TEST_RUNNER_U100_SEED`・`TEST_RUNNER_U100_SECONDS` 指定。testU109 只想反复跑其中几组步骤时，用 `TEST_RUNNER_U109_ONLY='⌘N のあと履歴の管理,タブ 5 つで切り替える'`・`TEST_RUNNER_U109_ROUNDS=3`；testU115 同样可以用 `TEST_RUNNER_U115_ONLY=印刷` 只跑一种面板。testU129 反复 5 分钟确认「共通設定」的下拉选单选完以后不会跑到编辑窗口后面）。不用占屏幕的在 `probes/`。
- `pinch8.swift`（分组 `pinch`）：捏合放大和其他功能的配合，testZ01〜testZ12。
- `effect8.swift`（分组 `effect`）：以前没有真正改过的设定，从设定画面改、核对存住、再看是不是真的起作用，testE01〜testE14。
- `../unit/*.swift`：不用鼠标键盘的测量（App 单元测试）。编译时临时放进 `app/Tests`，编完删掉。跑法 `--tests SakuraMacTests/Round8ProbeTests`，结果在 `unit.tsv`。不想占用鼠标键盘时用 `probes/host.sh`（见下）。
- `verify6.swift`〜`verify6d.swift`：自动保存、重启后最近文件、範囲選択開始、沙盒版备份（「許可」→ 确认框「はい」）、タブバー、单词两端停・自动缩进。

沙盒相关的测试用一个沙盒签名的副本（bundle ID `com.hanagumo.texteditor.sandboxtest`，环境变量 `SAKURA_SANDBOX_APP`），脚本自动做。

## 不占用鼠标键盘的检查（`probes/`）

第 8 次加的。随机操作、奇怪的输入、内存和线程的检查、控件能不能点到、Tab 键的顺序等，界面测试跑着的时候也能跑。用法和一览见 `probes/README.md`。
## 在 GitHub 的机器上跑（几台同时）

占不了自己的 Mac 的屏幕、或者想早点跑完时，用 GitHub 的「Full retest」（`.github/workflows/retest-ci.yml`，Run workflow 手动启动）：写上组（`suspects8` 等）和分成几台机器，`tools/shard.py` 按上次的用时（`lists/minutes.tsv`）平均分开。结果和截图在产物 `retest-<番号>` 里。
机器的 macOS 版本、屏幕大小和自己的 Mac 不同，有些项目会因此变成 NG：和以前在 GitHub 上跑的结果比，不要直接看 NG 的个数。

## 改之前和改之后的比较（`compare/`）

第 9 次加的。一次改了很多地方以后，找「有没有新带来的问题」：让改之前和改之后的 App 做**同样的**随机操作，每一步都记下字、光标和选择的位置、窗口的画面、没画好的点数，再逐步比较。不一样的地方，必须能用这次改的内容说明。不占屏幕・鼠标・键盘。

```bash
macos/tools/full-retest/compare/compare.sh make origin/macos       # 两份都编译（改之前＝origin/macos，改之后＝现在的工作文件夹）
macos/tools/full-retest/compare/compare.sh run events 1 50 3       # 编辑操作：种子 1〜、1000001〜、2000001〜 各 50 秒
SHOT=1 macos/tools/full-retest/compare/compare.sh run events 1 50 1 && macos/tools/full-retest/compare/compare.sh pair events 12-7	# 看种子 12 第 7 步的画面
macos/tools/full-retest/compare/compare.sh dialogs                 # 设定页・对话框・窗口的图（日・英・中）
```

| 测试 | 内容 |
|---|---|
| events | 键盘・鼠标・滚轮・捏合・输入法・命令・改设定。除了和改之前比，还比「只重画变了的地方」和「全部重画」（「残り」栏：没画好的点数，应该一直是 0） |
| macros | 随机的宏（各种参数） |
| tabs | 打开・关闭・移动标签，标签合在一起・分开 |
| settings | 设定画面的每一页随机改，看画面和存下的 sakura.ini |
| panels | 检索・置换・跳转、アウトライン（停靠）、入力補完、工具栏的检索框 |
| files | 各种编码・坏掉的字节：打开 → 换编码・BOM・换行保存 → 重新打开 |
| prints | 随机的文书和印刷设定：每页的字・位置・图、预览 |
| analyses | アウトライン解析（全部种类）、DIFF、Grep |
| menus | 主菜单・右键菜单・自定义菜单（3 种语言）：标题・按键・能不能用・打勾 |

- 先用 `WHO="base base" compare.sh run …` 看测试本身有没有误差（应该 0 处不同）。不是 0 时，多半是时刻、临时文件夹的名字、还没停下来的动画。
- 已经知道的差别太多、挡住别的差别时：把工作文件夹复制一份，在那里把已知的改法一个一个改回去再比（第 9 次就是这样，剩下的差别才看得清）。
- 加新的测试时，只能用改之前也有的函数（同一份 `CompareTests.swift` 要在两边都能编译）。

和 Windows 原版的随机对照在 `macos/tools/compare-random`・`compare-more`・`compare-mouse`・`compare-color`・`compare-files`・`compare-work`（各有 README）。

## 只在 GitHub 的一次性 Mac 上跑的（`ci-only/`）

第 9 次加的。要改系统的设定、屏幕、Dock，或者要真的跨 App 拖文件的测试。**在平时用的 Mac 上会自己拒绝运行**（看 `GITHUB_ACTIONS=true`）。不用 XCTest，直接用系统的鼠标・键盘事件和辅助功能（GitHub 的 Mac 上 bash 有这些权限）。

- **一起跑**：GitHub 的「Full retest」（`.github/workflows/retest-ci.yml`，Run workflow）的 `real` 里写 `mouse ime`（两台机器，各约 1 小时）。`real.sh mouse` 编译 App、准备打印机和 NFS，跑下面 3 个；`real.sh ime` 跑 `probes/app/realime`（真的日文・中文输入法随机打字，种用 `seed` 换）。
- `run.sh dragtest <App 的路径> <结果的文件夹> [场面名的一部分,…]`：把文件从 Finder 拖到窗口・行号・工具栏・Dock 图标、Dock 图标的菜单、标题栏的文件图标、和 TextEdit 之间拖文字。
- `run.sh envtest …`：两个屏幕（1 倍・2 倍，中途拔掉）、台前调度、「コントラストを上げる」等 3 种显示辅助、网络上的文件夹（NFS）、真的印刷、「絵文字と記号」、换标签时窗口有没有一瞬间不见（全屏・台前调度・两个屏幕・两个桌面）。虚拟的屏幕由 `vdisplay.m` 做；打印机（`ippeveprinter`）和 NFS 要由工作流先准备好（写法在 `envtest.swift` 的开头）。
- `run.sh mousetest …`：真的鼠标中键・侧键・按着按钮滚轮・⌥ 拖动（XCTest 的「中键」是直接送给编辑画面的，中间有别的部件时看不出来；小程序里直接调用部件的 `otherMouseDown` 也会报出假的问题）。
- `autocorr.swift`：macOS 在输入框里自动改字的功能，读的是哪个设定名（单独的小程序；只有「K」可以在平时用的 Mac 上跑）。

写新的场面时：`common.swift` 里有共用的函数（`rec`・`shot`・`mouse`・`key`・`wait` 等）；最前面的 App 用 `lsappinfo` 问（没有 run loop 的程序里 `NSWorkspace` 的值不会更新）；鼠标事件的 `flags` 要清空（不清的话会带着前面按过的 ⌘）；印刷的面板放到最后（打开以后 macOS 会问「要不要允许找本地网络上的设备」，那个窗口会一直留着挡住别的）。

## 改测试时要注意的（踩过的坑）

- **不要用 `typeText` 打日文等 ASCII 以外的字。** XCUITest 会按着 ⌥ 打 16 进制数，连着两次就等于连按两下 ⌥，会叫出 Claude 桌面版的快捷输入窗口，后面的字都打到那里去。用 `typeSample()` 那样从测试专用的剪贴板粘贴。
- 不要从画面最下面开始拖，也不要拖到那里（会动到用户的 Dock；第 8 次真的把图标拖掉过）。
- 别的程序（自己写的小 App 等）变成最前面时会抢走键盘，正在打开的菜单就会关掉。菜单自己关掉时，先看系统记录里 WindowServer 的「key thief」。
- 帮助窗口现在是普通的窗口（能成为主窗口），点过「ヘルプ」以后要用 `closeHelp()` 关掉。`dismiss8()` 不关设定窗口，用 `esc()`。
- 点下一个菜单以前，等前一个菜单真的关掉。
- App 里有几个地方（Grep置換 的「クリップボードから貼り付け」等）看的是共用的剪贴板，不是测试专用的那个；用户的剪贴板空着时会出提示「クリップボードに有効なデータがありません！」，那不是 bug（`dialogSweep` 会按 OK 继续）。
- 用启动参数打开的文件，沙盒里的测试版存不了。先另存到 App 自己的临时文件夹（`containerTmp`），或者从文件面板打开（`openViaPanel`）。
- Mac 的按键方案里，单独的 Home・End・PageUp・PageDown 不动光标。
- 设定的逐项检查（`settingsSweep`）会把前面几页改过的设定带到后面，从「ウィンドウ」页打开「ダークモード」以后的画面都是深色的。
- 结果文件的名字是 NFD（「ダ」是两个字），用名字查找前先换成 NFC。
- 按了对话框里的「検索」以后会打开结果窗口。以前 `dialogSweep` 会把它当成对话框，后面的「キャンセル」、Esc、Tab、Return 其实都没有测到，却记成「对话框还在」（到第 7 次为止的 Grep・Grep置換）。另外 5 个也有几行没测到：アウトライン解析・ブックマークの一覧・ファイルツリー・バージョン情報（按了标题栏的最小化，窗口收进 Dock）、印刷ページ設定（字体面板挡在前面）。第 8 次改好了：有结果窗口时重新启动再继续，不按最小化・放大，按钮打开的别的窗口先关掉。看到「对话框还在」「被别的窗口挡住」的行，要看截图确认。每种窗口能不能关掉，用 testU75・testU75b・testU75c 直接看。
- 全屏时屏幕上部的菜单栏是藏起来的，`menu(...)` 点不到。用窗口里的菜单栏：`barMenu(...)`。

## 结果在哪

- `macos/app/build/test-results/full-retest-<时间>/`
  - `progress.log`：每个测试的开始・结束・rc
  - `logs/`、`xc/`：每个测试的日志和 xcresult
  - `inventory-menus/dialogs/settings/system/new.tsv`：逐项清单（编号・位置・做了什么・预期・实际・结果・截图）
  - `flags.tsv`、`masked/`：遮好用户名的截图（见下）
- `data/`：原始截图和逐项记录的副本（含用户名，不上传）。跑测试时写在测试程序的容器里：`~/Library/Containers/com.hanagumo.texteditor.uitests.xctrunner/Data/SakuraMacUITest/r6/`（新开始时上次的移到旁边的 `r6.prev-<时间>`，不删）。**平时的界面测试（`run-tests.sh`）会把容器里的 `SakuraMacUITest/` 整个删掉**，所以跑完一定以 `data/` 为准，全面重测进行中也不要同时跑 `run-tests.sh`。
- `tools/outside-files.py`：沙盒测试（testU59・testU60）用的文件。放在 App 的容器外面（测试程序自己写不了那里），`run-full-retest.sh` 每次先做好，结束时和沙盒副本一起删掉
- `tools/mover.swift`：testU64・testU65・testU74 用的小程序，在沙盒外面给打开着的文件改名・移动・替换・删除（像 Finder 那样）；testU108 用它在后台启动测试版（像重新登录那样）。界面测试的运行程序自己也在沙盒里，它改名时 App 收不到通知，所以要请这个程序来做。只动测试用的文件夹，`run-full-retest.sh` 会自动编译、启动和结束它
- 整理用的脚本（`tools/`）：`behmap.py`（菜单逐项行为对照）、`build_inventory.py`（清单和计数；判定规则在脚本里的 OVERRIDE・COVER 表）、`build_new.py`（新加检查的清单）、`cmpmenu.py`（和仓库里保存的 Windows 原版菜单对照）、`sheet.py`（截图拼图：源文件夹 输出文件夹 [前缀]）。

## 名字的检查（PR 163 以后）

App 里的名字都应是 Sakura Note：菜单（含「Sakura Note の全終了」）、全般页的勾选框、「すべて初期設定に戻す」「Windows 版の設定をインポート」的确认框。
`testN1_RenameNames`（菜单・窗口・关于・保存确认框）和 `testN1e_RenameDialogs`（全般的勾选框、すべて初期設定に戻す 的确认框 日・英・中）检查，出现旧名（サクラエディタ・Sakura Editor・樱花编辑器）判 NG。
有意保留旧名的只有帮助内容的标题「サクラエディタ ヘルプ」和关于窗口里说明原版・版权的文字。
和 Windows 原版的菜单对照（`tools/cmpmenu.py`）时，「Sakura Note の全終了」当作原版的「サクラエディタの全終了」比较。
「Windows 版の設定をインポート」的确认框要先在文件面板里选文件，界面测试不做；它的文字由 `macos/tools/store/test_check_store.py`（test_restart_messages_use_the_app_name，查源代码和日英中的字符串）检查。

## 不能自动测的项目

- 关于窗口的网址链接（不开浏览器，只核对网址）
- 列表的表头（只看截图）
- iCloud 里还没下载的文件、SMB 的共享文件夹（网络上的文件夹用 NFS 测）
- 真实的打印机（GitHub 上用虚拟的打印机，见 `ci-only/`）
- 真的重启 Mac（用「退出・强制结束以后让 macOS 恢复窗口」代替：testU108）

从 Finder 拖文件、两个屏幕、台前调度，用真的鼠标（中键・侧键・滚轮・⌥ 拖动。XCTest 按不了中键）在 `ci-only/`；日文、中文输入法的随机操作在 `probes/app/realime`（也只在 GitHub 上跑，平时的界面测试里有 3 个固定步骤的）。

## 截图上传前（必须）

截图里可能有用户名（文件路径）、桌面、个人文件夹名。上传到 GitHub 等之前一定要：

1. 用 `mask/mask-all.sh <截图文件夹> <输出文件夹>`（`run-full-retest.sh` 最后自动跑）。
   - 含用户名或像主目录路径（`/Users/…`、`~/…`、`…/Library/…`）的整行涂黑到行尾。文字识别会认错（第 6 次英文界面的路径被认成「/sers/…」，第一版只认精确用户名而漏遮），所以用户名也按编辑距离 2 以内匹配。
   - 文件名带 `-SCREEN` 的（拍到了测试窗口外面）也当作 FULLSCREEN。
   - **标 PANEL（文件面板，侧栏有个人文件夹）或 FULLSCREEN（整个屏幕，可能拍到桌面和别的 App）的不上传**，不会复制到 `masked/`。
2. 标 MASKEDn 的图上传前人工看一遍。
3. 改了 `mask/mask.swift` 后跑 `mask/selftest.sh [截图文件夹]`（合成图；给了含第 6 次那几张原图的文件夹时也用它们验证）。
