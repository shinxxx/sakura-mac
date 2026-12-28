# 阶段 3：Grep・Grep置換（计划第 43 步）

原版「検索 > Grep」「Grep置換」（`CGrepAgent`、`grep/CGrepEnum*.h`、`CDlgGrep`、`CDlgGrepReplace`、`CViewCommander_Grep.cpp`）和
アウトライン解析 的ファイルツリー（`CDlgFuncList::SetTreeFile`、`CDlgFileTree`）做成 Mac 版。
完成标志：用户先授权文件夹，再在其中搜索，结果可跳转；授权记忆在重启后仍然有效；
grep 文件枚举头文件按 Mac 路径规则改写，`test-cgrepenumkeys`、`test-grepenum`、`test-grep-exclude-regex`、`test-grepinfo` 通过；`CGrepAgent` 的 `std::to_wstring` 改掉。

这一步分几个 PR：

1. **第 1 个 PR（#45）**：核心库的 Grep・Grep置換（文件的枚举、原版的 `CGrepAgent::DoGrep` 在 Mac 上运行）、与 Windows 官方版的对照，
   Grep 对话框的数据部分和タグジャンプ（核心库）。
2. **第 2 个 PR**：Grep・Grep置換 的对话框、「Grep実行中」、结果的窗口、タグジャンプ、文件夹的授权。
3. **第 3 个 PR**：ファイルツリー。

## 核心库（第 1 个 PR）

| 部分 | 文件 | 内容 |
|---|---|---|
| 文件的枚举 | 原版 `grep/CGrepEnum*.h` | 原版用 Win32 的 `FindFirstFile`。Mac 版由平台层提供 `FindFirstFileW`・`FindNextFileW`・`FindClose`（`macos/platform/src/file_api.cpp`），头文件只把路径的分隔 `\` 换成 `PATH_DELIMITER`（`util/file.h`，Mac 版是 `/`） |
| 检索 | 原版 `agent/CGrepAgent.cpp` | 原版的 `DoGrep` 用编辑窗口（撤销、光标、绘制、「Grep実行中」对话框、图标）。这些部分用 `#if defined(_WIN32)` 分开，Mac 版的结果的文档是 `IGrepResultView`（`CGrepAgent.h`），检索、标题、结果的格式、置換、文件的写回照原版的代码运行 |
| 接口 | `GrepSession`（`macos/core/api/Grep.cpp`，`SakuraCore.h`） | App 在别的线程运行 `Run`，在界面的线程用 `TakeOutput` 取出结果、`Progress` 显示进度、`Cancel` 中断。代替原版「Grep実行中」对话框（中断的检查间隔 100ms、文件名的显示 15ms 与原版相同）和结果的文档 |
| 編集中のテキストから検索 | `GrepSourceText`、`IGrepSourceDoc` | 原版用 `:HWND:` 向别的窗口要每一行。Mac 版在界面的线程先取出文档的全部行，`:HWND:` 后面是文档的番号（`GrepSourceToken`），结果的格式与原版相同（无题时是 `:HWND:[番号](無題)1(行,桁): …`） |
| 删除・改名 | `DeleteFileW`、`MoveFileW`（平台层） | Grep置換 写回文件（原版 `CWriteData`：写 `.skrnew`，删除或改名成 `.skrold`，再改名）。与 Windows 相同：只读文件不能删除，改名时新的名字已经有文件则失败 |

### 文件的顺序

Windows 的 `FindFirstFile`（NTFS）按名字的大写的 UTF-16 顺序返回，Grep 的结果也是这个顺序。Mac 的文件系统（APFS）的顺序不同，
所以 Mac 版的 `FindFirstFileW` 读完文件夹以后按同样的规则排序（`.`、`..` 在前）。大写的变换做常用的部分：ASCII、Latin-1、希腊文、西里尔文、全角英文字母。
样本里有大小写、记号、数字、日文的名字，结果的顺序与 Windows 官方版相同（下面的对照）。

### 与原版不同的地方

- 当前文件夹：原版 Grep 以后把当前文件夹改成检索的文件夹（不加 `-GOPT=X` 时）。Mac 版的进程里只有一个当前文件夹，不改（总是 X）。
- 标准输出（`-GOPT=U`）、命令行的 Grep（`-GREPMODE`）：Mac 版没有命令行，不用。
- 文件的属性：Mac 没有系统属性；隐藏是名字以 `.` 开头或 Finder 的隐藏标志。Grep 不看属性（原版也是），ファイルツリー 用。
- 正规表现库的版本（结果的标题「(正規表現:…)」）：Mac 版内置 bregonig，Windows 版是 bregonig.dll，文字可能不同。

- 正则花太长时间时（1.0.2，卡死测试）：在一个文件的同一个地方停了 3 秒就停下（一直在往前走的大文件不会停）。停下时这个文件找到哪里算哪里，结果里写明，接着找下一个；Grep置換 不改这个文件（数目也不算）。原版没有时限，取消也要等那一行找完。

### 修正的问题

- 几万个文件的文件夹（1.0.2，卡死测试）：每找到一个都和前面的全部比较有没有重复，10 万个文件的ファイルツリー 要停 15 秒。改用集合（`CGrepEnumFileBase.h`）；文件的大小、日期到用的时候才看（`FindFirstFileW`），列举的途中也能取消。
- 大小写不区分的比较（`skr_towlower`・`skr_towupper`，`util/string_ex.cpp`）：Mac 的 `towlower` 在 C 语言环境里只变换 ASCII，
  全角英文字母等在「英大文字と小文字を区別しない」时也找不到（原版的测试 `FullWidthIgnoreCase` 发现）。改成用 UTF-8 语言环境变换，
  256 以下与 Windows 版的变换表相同。这也影响查找・置換（第 32 步），现在与 Windows 版相同。

### 测试

- 原版的测试 `test-cgrepenumkeys`、`test-grepenum`、`test-grep-exclude-regex`、`test-grepinfo` 在 Mac 上运行，全部通过。
  Windows 的绝对路径（`C:\work`）换成 Mac 的（`/work`）、`sub\x.txt` 换成 `sub/x.txt`；`test-grepinfo` 里 `CCommandLine`・`CDlgGrep` 的部分只在 Windows 版
  （Mac 版没有命令行；Grep 对话框的测试在 App，第 2 个 PR）。
- 原版的 `test-grep-cmdline.cpp`（-GREPMODE 的 133 个测试）移到 `macos/core/tests/test-mac-grep.cpp`，测试名与原版相同，经过 `GrepSession`（App 用的同一个接口）：
  结果的文档 → `TakeOutput`，消息框 → `errorMessage`，剪贴板 → `pasteText`，`:HWND:` 的窗口 → `GrepSourceText`，
  不共享地打开的文件 → 没有读的权限（chmod 000），共享读取地打开的文件 → 不能改的文件（chflags uchg）。
  Mac 版没有的（标准输出、改变当前文件夹、`OnBeforeClose`・`OnAfterSave` 是界面层、8.3 形式的短名字）不移。
- 与 Windows 官方版的对照：`macos/core/tests/data/grep/` 的 `tree/`（各种编码、换行、名字的文件，`macos/tools/grep/make_grep_samples.py` 生成）
  用 `cases.txt` 的 23 个条件（结果出力・形式、ベースフォルダー・フォルダー毎、単語単位、大小、正規表現、文字コード 自動選択・固定、除外、ファイル検索、Grep置換 3 个）检索，
  结果与 `expected/` 比较。CI 的 `grep-windows` 用 Windows 官方版 sakura.exe 的 `-GREPMODE`（`-GOPT=U` 的标准输出）检索同样的条件（`macos/tools/grep/windows-grep.ps1`），
  与同一个 `expected/` 比较。比较前两边都把检索的文件夹的绝对路径换成 `{DIR}`（Windows 再把 `\` 换成 `/`），正规表现库的版本换成 `{VERSION}`；
  Grep置換 还比较置換后的全部文件的内容。

## 对话框和结果的窗口（第 2 个 PR）

`macos/app/Sources/GrepDialog.swift`、`GrepRunner.swift`、`TagJump.swift`。布局照原版 IDD_GREP・IDD_GREP_REPLACE・IDD_GREPRUNNING
（`Resources/GrepDialogs.json`，`make_prop_dialogs.py` 生成；入力できるコンボボックス（CBS_DROPDOWN）は NSComboBox）。

与原版相同的地方：

- 命令：検索 > Grep（F_GREP_DIALOG）、Grep置換（F_GREP_REPLACE_DLG）、タグジャンプ（F_TAGJUMP）、タグジャンプバック（F_TAGJUMPBACK）、閉じてタグジャンプ（F_TAGJUMP_CLOSE）。
- 对话框：条件的初始值（选择的文字、光标的单词或历史，原版 GetCurrentTextForSearchDlg）、各组合框的历史、除外 的初始值（历史是空的时候是原版的默认值）、
  共通設定的值（サブフォルダー・文字コードセット・結果出力・形式 等）、カレントフォルダーが初期値、現フォルダー、上階層へ、「...」、
  正規表現 时 単語単位 不能选、結果のみ 时 ベースフォルダー・フォルダー毎 不能选、CP（代码页加到文字コードセット）、
  編集中のテキストから検索（対象・フォルダー显示「(現在のドキュメント)」，Grep置換 不能选）、
  OK 的检查（引用符、ワイルドカード、フルパス、フォルダー、正規表現，消息与原版相同）、历史和共通設定的登记，对话框记着上次的内容（一个窗口一个）。
  Grep置換：置換後（置換後的历史）、クリップボードの内容で置換（剪贴板是空的时候去掉勾）、バックアップ作成、「置換条件を指定してください。」。
- 结果的窗口（原版 Command_GREP）：Grep 的窗口（检索中以外）或没改过的空的无题窗口就用这个窗口，否则开新窗口；类型是扩展名 grepout 的类型；
  标题是条件（32 字以内，长的加「...」）；结束后没有修改，光标在加入之前的行，条件用「検索文字列」的颜色显示。
  关闭时：共通設定「Grepモードで保存確認する」开着时总是确认，关着时不确认（原版 OnFileClose）；检索中不能关闭（「Grepの処理中です。」）；保存后变成普通的窗口。
- 「Grep実行中」：件数、ファイル、フォルダー、リアルタイム表示（共通設定的值开始）、キャンセル（结果里有「中断しました。」）。
- タグジャンプ：Grep 的结果的全部形式（ノーマル・ファイル毎・結果のみ 以外、ベースフォルダー・フォルダー毎）、「ファイル名(行,桁)」的消息；
  Grep 的窗口里 Enter（共通設定「エンターキーでタグジャンプ」，⌃Enter 是閉じてタグジャンプ）、双击（「ダブルクリックでタグジャンプ」）。
  打开着的文件移到那一行，没打开的打开；「編集中のテキストから検索」的结果回到那个窗口。タグジャンプバック 回到跳转之前的窗口和位置。

与原版不同的地方：

- 文件夹的授权（沙盒）：App Store 版只能读用户在对话框里选的文件夹。「...」选的文件夹记安全书签（`FolderAccess`，`folder-bookmarks.plist`）；
  输入的文件夹没有权限时，OK 时出「開く」对话框（显示那个文件夹，按「許可」）。重启后从书签取回权限（上层的文件夹的书签也可以），不再问。
  Grep置換 写回文件也用这个权限（选文件夹的对话框给读写的权限）。
- 相对路径・現フォルダー 的起点：原版是当前文件夹，Mac 版是编辑中的文件的文件夹（新文件时是主文件夹）。
- 进度和中断：原版在编辑窗口的线程检索、一边处理消息；Mac 版在别的线程检索，界面一直能操作（检索中的窗口不能关）。
- 结果的窗口的番号：原版的窗口标题是「$h」（条件），Mac 版的窗口标题只有条件（没有「 - サクラエディタ」等，与 Mac 的其他窗口相同）。
- 状态栏的消息（「タグジャンプできません」等）：Mac 版还没有状态栏，用提示音。
- ヘルプ：第 49 步起打开原版的那一页（[phase3-help.md](phase3-help.md)）。

### 测试

- App `GrepTests`：对话框的外观（文字不截断・不重叠，与 `PropLayoutTests` 相同的检查）、初始值、各控件的联动、OK 的条件・共通設定・历史、OK 的检查的消息、
  編集中のテキストから検索、结果的窗口（哪个窗口、Grep モード、标题、没有修改、光标、検索文字列の色、保存的确认）、检索中不能关闭・保存后不是 Grep 的窗口、
  「Grep実行中」、タグジャンプ（Enter・双击・タグジャンプバック・各形式・编辑中的文档）、Grep置換、貼り付ける文字、文件夹的授权。
- 界面测试 `testGrepAndTagJump`（菜单打开对话框、输入、检索、结果、Enter 打开文件、タグジャンプバック）、
  `testSandboxedGrepFolderAfterRestart`（只在 run-tests.sh：沙盒的 App 检索沙盒外的文件夹，第一次按「許可」，重启后不问就能检索、从结果打开文件）。

## ファイルツリー（第 3 个 PR）

原版 アウトライン解析 的「ファイルツリー」（F_FILETREE：`CDlgFuncList::SetTreeFile`・`SetTreeFileSub`・`LoadFileTreeSetting`）和
「ファイルツリー設定」（`CDlgFileTree`、`CImpExpFileTree`）。

| 部分 | 文件 | 内容 |
|---|---|---|
| 设置・枚举 | `macos/core/api/FileTree.cpp`（`SakuraCore.h` 的 `LoadFileTreeSetting`・`FileTreeRoots`・`ListFileTree`・`SaveFileTreeSetting`・`ImportFileTree`・`ExportFileTree`） | 读设置（各フォルダーの設定ファイル 往上找、デフォルト設定ファイル、共通設定・タイプ別設定）、路径的展开（`%MYDOC%` 等、`<iniroot>`、相对路径）、文件夹的内容（原版的 `CGrepEnumFilterFolders`・`CGrepEnumFilterFiles`，顺序与 Windows 相同）、保存、设置文件的格式（原版 `CImpExpFileTree`，相同） |
| 窗口 | `macos/app/Sources/FileTreeOutline.swift`、`OutlineWindow.swift` | アウトライン的窗口显示树：Grep 的项目展开时读文件夹（原版 TVN_ITEMEXPANDING），空的文件夹去掉 [+]，双击・Enter 打开文件，「設定」按钮 |
| 设置对话框 | `macos/app/Sources/FileTreeDialog.swift` | 布局照原版 IDD_FILETREE（`OutlineDialogs.json`）。上⇒・下⇒・>>・更新・削除・↑↓→←、ファイル挿入、パスの一括置換、「▼」的路径变量、読み込み、インポート・エクスポート；OK 写到 共通設定・タイプ別設定（20 个以内）或读入的设置文件 |

与原版相同的地方：设置的来源（「設定: 共通設定」「設定: タイプ別設定」「+ファイル」「設定: ファイル名」）、ドッキング配置「タイプ別」时用タイプ別設定、
项目的种类（Grep・ファイル・フォルダー）和能输入的栏、子のあるフォルダーをフォルダー以外に「更新」できない、
共通設定・タイプ別設定に保存するとき 20 个を超えたら追加できない・切り捨て（「最大数(20)を超えたため切り捨てました」）、
対象ファイル 的格式错误时「<Wild Card Error>」、「すべて展開」（64 層まで）、再表示（「更新」・設定の OK）还是ファイルツリー。

与原版不同的地方：

- 沙盒：只能显示授权过的文件夹。没有权限的文件夹展开时出「開く」对话框（按「許可」，Grep 共用 `FolderAccess` 的书签，重启后不再问）；
  打开树的时候（原版先读 Grep 项目的内容）只读已经有权限的，不问；「すべて展開」不问（没权限的不展开）。
  「ファイル挿入」・デフォルト設定ファイル 选的文件记书签（`setting-file-bookmarks.plist`），重启后也能读。
- 各フォルダーの設定ファイル 往上找的起点：原版是当前文件夹，Mac 版是编辑中的文件的文件夹（新文件时是主文件夹）。沙盒里没有权限的上层文件夹读不到。
- 打开文件：原版在没改过的空窗口时在这个窗口打开（IsAcceptLoad），Mac 版与タグジャンプ相同（打开着的文件移到那个窗口，否则开新窗口）。
- Grep 项目的设置：原版用树的项目番号找设置（`GetTreeFileFullName` 的 nItem），前面有フォルダー的项目时会取错别的项目的设置（原版的错误）；Mac 版用那个项目自己的设置。
- 「▼」的路径变量：名字与原版相同，Mac 版的 `%MYDOC%` 等是主文件夹下的 書類・ミュージック・ムービー・デスクトップ（第 21 步）。
- 打开时项目超过 20 个的消息：原版每超过一个出一次，Mac 版出一次。
- システムファイル：Mac 没有系统属性，选项不影响结果。

### 测试

- 核心库 `test-mac-filetree.cpp`（11 个）：初始值、各フォルダーの設定ファイル（往上找、`<iniroot>`、关掉时不找、设置文件名）、デフォルト設定ファイル、
  タイプ別設定、路径的展开、文件夹的内容（顺序、対象ファイル・除外、隠しファイル・読み取り専用、错误）、保存（共通設定 20 个、设置文件）、
  インポート・エクスポート（文件的内容与原版的格式相同）、アウトライン解析的结果。
- App `FileTreeTests`：窗口（项目、展开时读、空的文件夹、打开文件、「<Wild Card Error>」、すべて展開、「設定」后重读）、
  设置对话框（外观、初始值、种类的切换、各按钮、20 个的限制、设置文件、読み込み・インポート・エクスポート、路径变量・一括置換・ファイル挿入）。
- 界面测试 `testFileTree`：菜单打开ファイルツリー，「設定」里指定文件夹，展开，双击打开文件。
- 截图 `DialogScreenshotTests`：Grep・Grep置換・Grep実行中・ファイルツリー設定・ファイルツリー 的画面写成 PNG（`$TMPDIR/sakura-dialog-shots/`），对照原版查看。
  ファイルツリー設定 的「...」「▼(3)」原版是紧挨着的小按钮，Mac 的圆角按钮会重叠，改成与アウトライン的 ▼・■ 相同的四角按钮（「▼」，(3) 放在提示里）。
