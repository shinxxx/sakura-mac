# 第 57 步：大小写・全半角・TAB 转换和插入

功能对照表里「追平」的 18 个命令：选择范围的转换 12 个、插入 5 个、再変換。菜单・快捷键・宏都通过 `CommandTable`（功能编号）调用同一个实现。

| 功能 | 功能编号 | 宏的名字 |
| --- | --- | --- |
| 小文字・大文字 | F_TOLOWER 30800・F_TOUPPER 30801 | ToLower・ToUpper |
| 全角→半角・全角カタカナ→半角カタカナ | F_TOHANKAKU 30810・F_TOHANKATA 30817 | ToHankaku・ToHankata |
| 半角＋全ひら→全角・カタカナ・半角＋全カタ→全角・ひらがな | F_TOZENKAKUKATA 30811・F_TOZENKAKUHIRA 30812 | ToZenKata・ToZenHira |
| 半角カタカナ→全角カタカナ・全角ひらがな | F_HANKATATOZENKATA 30813・F_HANKATATOZENHIRA 30814 | HanKataToZenKata・HanKataToZenHira |
| 半角英数→全角英数・全角英数→半角英数 | F_TOZENEI 30815・F_TOHANEI 30816 | ToZenEi・ToHanEi |
| TAB→空白・空白→TAB | F_TABTOSPACE 30830・F_SPACETOTAB 30831 | TABToSPACE・SPACEToTAB |
| 日付挿入・時刻挿入 | F_INS_DATE 30790・F_INS_TIME 30791 | InsertDate・InsertTime |
| コントロールコードの入力(ダイアログ) | F_CTRL_CODE_DIALOG 30792 | CtrlCodeDialog |
| 最近使ったファイル挿入・フォルダー挿入 | F_INS_FILE_USED_RECENTLY 30794・F_INS_FOLDER_USED_RECENTLY 30795 | InsertFileUsedRecently・InsertFolderUsedRecently |
| 再変換 | F_RECONVERT 30285 | — |

## 做法

- 转换：原版 Command_TOLOWER～Command_SPACETOTAB 都是 `CEditView::ConvSelectedArea`。核心库的 `Document::ConvertRange`・`ConvertBox`
  （第 56 步做的）用原版的 `CConversionFacade` 转换。App 是 `Sources/ConvertCommands.swift` 的 `convertSelection`（12 个功能编号共用）。
- 插入：原版 `Command_INSTEXT(true, text, -1, TRUE)` 相当于 App 的 `insertClipboardText(_:linePaste: false)`（选择范围替换、矩形选择时每行插入第一行）。
  - 日付・時刻：共通設定 > 書式（`nDateFormatType`・`szDateFormat` 等），按第 39 步的 `WindowsDateFormat` 展开（与宏的 `$d`・`$t` 相同）。
  - 最近使ったファイル・フォルダー：`EditorCore.recentFiles`・`recentFolders`（「ファイルの履歴MAX」个、新的在前），每行加入力改行コード。
- コントロールコードの入力：对话框 `CtrlCodeDialog`（布局是原版 IDD_CTRLCODE，`EditSupportDialogs.json`）。列表的 4 列（コード・表記・名前・説明）、
  说明文字用原版的字符串表（STR_ERR_DLGCTL5～37，`EditorCore.resourceString`，三种语言）。双击、或者按表記的文字键（A → ^A）也决定。
  决定后与原版相同用 F_CTRL_CODE 输入（CR・LF 也不换成换行），键盘宏记录 `CtrlCode(コード)`。
- 再変換：原版给 IME 发 SCS_SETRECONVERTSTRING。macOS 没有让 App 叫输入法开始重新转换的 API。
  实机（macOS 26、日语输入法）确认过：App 内部做的按键事件（「かな」2 次、⌃⇧R）输入法都不当作再変換
  （「かな」只确定空文字，⌃⇧R 变成 noop:）；用系统事件发送按键需要辅助功能权限，不用。
  所以这个命令在日语输入模式时只做到与原版 `SetReconvertStruct` 相同的范围选择（多行选择时只取光标所在行的部分），
  接着按日语输入法自己的再変換键 ⌃⇧R 就开始重新转换：输入法读取选择范围（`NSTextInputClient` 的 `attributedSubstring`），
  用 `setMarkedText` 的 replacementRange 换成未确定文字，选候补、确定（实机确认）。
  确定后撤销一次就回到再変換之前（输入法先删原文、确定时再插入，两步合成撤销的一步：原版的再変換结果也是一次操作）。
  矩形选择中、不是日语输入法时什么也不做（原版：不支持的 IME）。
- 输入法确定空文字时（没有未确定文字），不删除选择范围（实机发现：日语输入法收到「かな」键时会确定空文字，以前会把选择删掉）。

### 与原版相同的细节

- 转换：没有选择时什么也不做（不蜂鸣）。普通选择时选择转换后的文字，光标在后面；矩形选择时解除选择，光标到矩形的左上。
  TAB→空白・空白→TAB 用选择开始的列计算 TAB 的位置。菜单只在有选择时有效（原版 IsFuncEnable）。每个转换是撤销的一步。
- 日付・時刻・最近使ったファイル等：插入的文字替换选择，矩形选择时每行插入（到第一个换行为止）。

### 和原版不同的地方

- 再変換：命令只选择范围，重新转换用日语输入法的 ⌃⇧R 开始（上面）。英文・中文输入法等日语以外的输入法什么也不做。
- 最近使ったフォルダー 的路径末尾带「/」（Mac 版的历史的写法，第 31 步）。

## 测试

- 核心库：`test-mac-convert-step57.cpp`（12 种转换（期待值与原版 tests1 的 ConvTest 相同）、浊音的半角カナ、多行、长度变化、TAB 的列、矩形、折行）。
- App 单元测试：`ConvertCommandTests`（18 个命令、菜单的有效・无效、选择和光标、撤销・重做、日付・時刻的书式、矩形选择的插入、
  最近使ったファイル・フォルダー、コントロールコード对话框（列表、按键、取消、三种语言、文字不被截断）、再変換的范围、输入法的替换（按实机记录的日语输入法的调用顺序）和撤销一步、空文字的确定不删选择）。
- 与 Windows 版比较：`Tests/MacroSamples/WindowsCompare57.js`（英数・全角・カナ・濁点・ギリシャ・キリル・ラテン 1 的样本，
  普通・反向・多行・折行・矩形选择、无选择；TAB・空白；日付・時刻（与 `$d`・`$t` 相同，文字换成名字）；CtrlCode）。
  CI 的 `macro-windows` 用官方版 sakura.exe 执行，App 单元测试 `JSMacroTests.testWindowsCompare57` 在 Mac 上执行，都和 `WindowsCompare57.txt` 比较。
- 界面测试（只在启用了日语输入法的 Mac 上，GitHub 上跳过）：`SakuraMacUITests.testReconvertCommandWithJapaneseInput`（真的日语输入法下输入・确定，选中后从「編集」>「再変換」执行：文字不被删掉、不出未确定文字）。输入法开始再変換（⌃⇧R）不能由测试按，由单元测试按实机的调用顺序确认。
