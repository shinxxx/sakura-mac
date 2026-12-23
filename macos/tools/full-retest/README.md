# 全面重测的工具

Sakura Note 的全面重测（菜单・对话框・设定画面・系统相关，全部逐项）用的工具。第 6 次全面重测（2026-12，run11）用过的东西整理而成。
**以后全面重测一律用这里的工具，不要重新做。**

平时的 GitHub CI 和 `macos/tools/run-tests.sh` 不编也不跑这里的测试：`src/*.swift` 不在 Xcode 工程里，只有 `run-full-retest.sh` 在编译前临时接到 `macos/app/UITests/SakuraMacUITests.swift` 末尾，编完马上还原。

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
testT16（磁盘写满）和 testT22 的 S20 要先准备，没准备时自动跳过并写进记录：

```bash
hdiutil create -size 1m -fs HFS+ -volname S7SMALL /tmp/s7small.dmg && hdiutil attach -nobrowse /tmp/s7small.dmg
yes 0123456789abcdefghijklmnop | head -c 280000 > /Volumes/S7SMALL/s7full.txt
mkdir -p /private/tmp/s7new
# 测完：hdiutil detach /Volumes/S7SMALL; rm -r /tmp/s7small.dmg /private/tmp/s7new
```

时间是第 6 次实测的（每组各个测试最后一次的用时之和）。第 6 次连同之前的基线（`run-tests.sh` 全部，约 1.3 小时）、出问题后的重跑和补测，一共用了约 21 小时，安排时按一天算。

### 测试源文件（`src/`）

- `harness6.swift`：测试类 `R6UITests` 和共用的辅助函数（启动、菜单、对话框、截图、记录）。
- `new6.swift`：改名 N1、隔离标记 N2、卡顿 N3、上次问题回归 N4。
- `fix6.swift`：补测（关于窗口、备份的许可面板、卡顿对照组、ファイル 菜单后半、「閉じる」类）。
- `suspects7.swift`：第 7 次的可疑清单（S 编号）的实测，testT01〜testT36。改好的 bug 也用它确认。
- `verify6.swift`〜`verify6d.swift`：自动保存、重启后最近文件、範囲選択開始、沙盒版备份（「許可」→ 确认框「はい」）、タブバー、单词两端停・自动缩进。

沙盒相关的测试用一个沙盒签名的副本（bundle ID `com.hanagumo.texteditor.sandboxtest`，环境变量 `SAKURA_SANDBOX_APP`），脚本自动做。

## 结果在哪

- `macos/app/build/test-results/full-retest-<时间>/`
  - `progress.log`：每个测试的开始・结束・rc
  - `logs/`、`xc/`：每个测试的日志和 xcresult
  - `inventory-menus/dialogs/settings/system/new.tsv`：逐项清单（编号・位置・做了什么・预期・实际・结果・截图）
  - `flags.tsv`、`masked/`：遮好用户名的截图（见下）
- `data/`：原始截图和逐项记录的副本（含用户名，不上传）。跑测试时写在测试程序的容器里：`~/Library/Containers/com.hanagumo.texteditor.uitests.xctrunner/Data/SakuraMacUITest/r6/`（新开始时上次的移到旁边的 `r6.prev-<时间>`，不删）。**平时的界面测试（`run-tests.sh`）会把容器里的 `SakuraMacUITest/` 整个删掉**，所以跑完一定以 `data/` 为准，全面重测进行中也不要同时跑 `run-tests.sh`。
- 整理用的脚本（`tools/`）：`behmap.py`（菜单逐项行为对照）、`build_inventory.py`（清单和计数；判定规则在脚本里的 OVERRIDE・COVER 表）、`build_new.py`（新加检查的清单）、`cmpmenu.py`（和仓库里保存的 Windows 原版菜单对照）、`sheet.py`（截图拼图：源文件夹 输出文件夹 [前缀]）。

## 名字的检查（PR 163 以后）

App 里的名字都应是 Sakura Note：菜单（含「Sakura Note の全終了」）、全般页的勾选框、「すべて初期設定に戻す」「Windows 版の設定をインポート」的确认框。
`testN1_RenameNames`（菜单・窗口・关于・保存确认框）和 `testN1e_RenameDialogs`（全般的勾选框、すべて初期設定に戻す 的确认框 日・英・中）检查，出现旧名（サクラエディタ・Sakura Editor・樱花编辑器）判 NG。
有意保留旧名的只有帮助内容的标题「サクラエディタ ヘルプ」和关于窗口里说明原版・版权的文字。
和 Windows 原版的菜单对照（`tools/cmpmenu.py`）时，「Sakura Note の全終了」当作原版的「サクラエディタの全終了」比较。
「Windows 版の設定をインポート」的确认框要先在文件面板里选文件，界面测试不做；它的文字由 `macos/tools/store/test_check_store.py`（test_restart_messages_use_the_app_name，查源代码和日英中的字符串）检查。

## 只能手动确认的项目

- 从 Finder 拖文件到窗口、拖到 Dock 图标（测试程序不能跨 App 拖文件；放下以后的处理由单元测试覆盖）
- 日语输入法的输入（不切换用户的输入法）
- 真实打印机（打印成 PDF 是自动的）
- 关于窗口的网址链接（不开浏览器）
- 列表的表头（只看截图）

## 截图上传前（必须）

截图里可能有用户名（文件路径）、桌面、个人文件夹名。上传到 GitHub 等之前一定要：

1. 用 `mask/mask-all.sh <截图文件夹> <输出文件夹>`（`run-full-retest.sh` 最后自动跑）。
   - 含用户名或像主目录路径（`/Users/…`、`~/…`、`…/Library/…`）的整行涂黑到行尾。文字识别会认错（第 6 次英文界面的路径被认成「/sers/…」，第一版只认精确用户名而漏遮），所以用户名也按编辑距离 2 以内匹配。
   - 文件名带 `-SCREEN` 的（拍到了测试窗口外面）也当作 FULLSCREEN。
   - **标 PANEL（文件面板，侧栏有个人文件夹）或 FULLSCREEN（整个屏幕，可能拍到桌面和别的 App）的不上传**，不会复制到 `masked/`。
2. 标 MASKEDn 的图上传前人工看一遍。
3. 改了 `mask/mask.swift` 后跑 `mask/selftest.sh [截图文件夹]`（合成图；给了含第 6 次那几张原图的文件夹时也用它们验证）。
