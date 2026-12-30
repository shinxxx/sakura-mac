# 第 58 步：编码转换・解码保存・ビューモード・ファイルのプロパティ

功能对照表的 15 项。菜单・快捷键・宏都通过 `CommandTable`（功能编号）调用同一个实现。

| 功能 | 功能编号 | 宏的名字 |
| --- | --- | --- |
| 自動判別・E-Mail(JIS)・EUC・Unicode・UnicodeBE・UTF-8・UTF-7 → SJISコード変換 | F_CODECNV_AUTO2SJIS 30850・EMAIL 30851・EUC2SJIS 30852・UNICODE2SJIS 30853・UNICODEBE2SJIS 30856・UTF82SJIS 30854・UTF72SJIS 30855 | AutoToSJIS・JIStoSJIS・EUCtoSJIS・CodeCnvUNICODEtoSJIS・CodeCnvUNICODEBEtoSJIS・UTF8toSJIS・UTF7toSJIS |
| SJIS → JIS・EUC・UTF-8・UTF-7コード変換 | F_CODECNV_SJIS2JIS 30860・SJIS2EUC 30861・SJIS2UTF8 30862・SJIS2UTF7 30863 | SJIStoJIS・SJIStoEUC・SJIStoUTF8・SJIStoUTF7 |
| Base64デコードして保存・uudecodeして保存 | F_BASE64DECODE 30870・F_UUDECODE 30880 | Base64Decode・Uudecode |
| ビューモード | F_VIEWMODE 30185 | ViewMode（ReadOnly） |
| ファイルのプロパティ | F_PROPERTY_FILE 30190 | PropertyFile |

## 做法

- 编码转换：原版 Command_CODECNV_* 也是 `CEditView::ConvSelectedArea`，与第 57 步的转换相同（`ConvertCommands.swift` 的 `convertSelection`，
  核心库 `Document::ConvertRange`・`ConvertBox` → 原版 `CConversionFacade`）。Mac 的 CP_ACP 是 UTF-8，但与原版相同用 SJIS 转换
  （`CConvert_CodeToSjis`・`CodeAutoToSjis`・`CodeFromSjis`）。
- Base64・uudecode：选择范围的文字（原版 GetSelectedDataSimple）用原版的 `CDecode_Base64Decode`・`CDecode_UuDecode` 解码
  （核心库 `Base64Decode`・`UuDecode`，桥 `EditorCore.base64Decode`・`uudecode(_:fileName:)`），系统的保存面板选文件，字节原样写出。
  uudecode 的 begin 行的文件名作为面板的初始名字，初始文件夹是文档的文件夹。解码失败时是原版的「変換でエラーが発生しました」，
  写不了时是「ファイルの書き込みに失敗しました。」＋路径。
- ビューモード：每个文档的 `EditorDocument.viewMode`。原版 `EIsModificationForbidden` 的 64 个功能（`modificationForbiddenCodes`）在
  `CommandTable.perform`（菜单・快捷键・宏）、菜单的有效状态、宏的 `handleCommand` 里不执行；键盘・输入法的输入（insertText・setMarkedText）、
  没有分配功能的 Enter・Tab・Backspace（doCommand）也不执行。菜单打勾，标题加「(ビューモード)」，ExpandParameter 的 `$R`。
  上書き保存不能用，保存到同一个文件时是「ビューモードでは同一ファイルへの保存はできません。」，名前を付けて保存 不填文件名，
  有修改时关闭是原版的「…ビューモードで開いているので、名前を付けて保存すればいいと思います。」（はい＝名前を付けて保存、いいえ、キャンセル）。
  开き直す 后仍是ビューモード。打开时有字丢失（「一部の文字情報が、ロード時の変換により失われました」）也会变成ビューモード（原版 CLoadAgent::OnFinalLoad。第 9 次全面测试 C53），
  这种情况换成正确的编码重新打开就自动解除（原版要自己解除；Mac 版以前重新打开后马上能打字，保持这样）。
- ファイルのプロパティ：对话框 `FilePropertyDialog`（布局是原版 IDD_PROPERTY_FILE，`EditSupportDialogs.json`），
  文字按原版 `CDlgProperty::SetData` 的顺序和字符串（STR_DLGFLPROP_*，三种语言）：ファイル名・設定のタイプ・文字コード（BOM 付）・行数・
  レイアウト行数・ビューモード・変更・コマンド実行回数・ファイル情報（ロック・属性・作成／更新／アクセス日時・MS-DOSファイル名・サイズ）。
  コマンド実行回数（`EditorDocument.commandExecCount`）在执行功能和输入文字时加 1，打开文件时是 0（原版 m_nCommandExecNum）。

### 和原版不同的地方

- ビューモード：原版是每个窗口（进程）的 CAppMode，Mac 版是每个文档。Mac 版不锁文件，所以没有排他制御的切换。
- ファイルのプロパティ：Mac 版不锁文件（偏离项 9），总是「ロックしていません」。属性只有 macOS 有的「隠し」「読み取り専用」，两个都没有时是「ノーマル」
  （Windows 的アーカイブ・システム等没有）。MS-DOSファイル名是空。原版的调试版加的文字编码判定信息（_DEBUG）没有（与发布版相同）。
  文字显示在可以选择・复制、可以纵向滚动的文字框里。
- Base64・uudecode：保存用系统的文件面板（功能对照表的「保存时改用系统文件面板」）。

## 测试

- 核心库：`test-mac-codecnv-step58.cpp`（11 种编码转换（与原版 tests1 的 ConvTest 相同的例子）、往复、撤销；Base64・uudecode（与原版 tests1 的 test-cdecode.cpp 相同的例子、文件名、失败））。
  原版的 `test-cdecode.cpp` 本身也在核心库测试里运行。
- App 单元测试：`ViewModeCommandTests`（15 个命令、编码转换的选择・撤销・重做、菜单的有效・无效、Base64・uudecode 的保存（字节、文件名、文件夹）、错误消息、
  ビューモード（64 个功能全部不执行・菜单无效、输入・输入法・宏、CtrlCode 与原版相同仍能输入、标题、打勾、保存的限制、关闭时的消息、开き直す）、
  ファイルのプロパティ（文字的每一行与原版的字符串、未保存的文档、对话框、三种语言）；11 种编码转换全部确认撤销・重做各一步；
  转换失败（自動判別で SJIS のまま）时与原版相同出「変換でエラーが発生しました」）。核心库的消息框（原版 ErrorMessage 等）由 App 用对话框显示。
- 与 Windows 版比较：`Tests/MacroSamples/WindowsCompare58.js`（11 种转换 × 7 种文字（SJIS・JIS・EUC・UTF-7・ASCII・半角カナ・機種依存文字・SJIS 没有的文字）、
  往复、普通・反向・多行・矩形・无选择・折行；ビューモード中的输入・删除・转换・插入・置換・撤销等全部不变，移动可以）。
  CI 的 `macro-windows` 用官方版 sakura.exe 执行，`JSMacroTests.testWindowsCompare58` 在 Mac 上执行，都和 `WindowsCompare58.txt` 比较。
  Base64・uudecode（保存对话框）和ファイルのプロパティ（对话框）不能用宏自动执行，由核心库测试（与原版 tests1 相同的例子）和 App 单元测试确认。
