# 第 68 步：对话框・设定画面与原版的不同（差异表 31〜50）

修第 64 步差异表（[phase5-step64.md](phase5-step64.md)）「要修的问题」的第 31〜50 项。20 项一步做完，没有再分。

| # | 内容 | 修法 | 测试 |
| --- | --- | --- | --- |
| 31 | 検索・置換・指定行へジャンプ・文字コードの指定・バージョン情報 的访问键 | 照原版 rc 加上「(W)」等：「単語単位で探す(W)」「選択始点(1)挿入」「置換(R)」「ジャンプ(J)」「キャンセル(X)」「ヘルプ(H)」「文字コードセット(C):」「情報をコピー(C)」。英文・中文从原版语言包生成 | `Step68Tests.testSearchDialogMnemonics`・`testJumpDialogSteppersAndDisabledLabels` |
| 32 | タグジャンプ一覧「キーワード」 | 检索中「キーワード 検索中...」，之后「キーワード」（原版 STR_DLGTAGJMP3・LIST1） | compare64-check |
| 33 | 指定行へジャンプ的上下按钮 | 行番号・PL/SQL「行目」加上下按钮（范围 1〜INT_MAX，与输入框同步），输入框缩短按钮的宽度（原版 UDS_ALIGNRIGHT） | `testJumpDialogSteppersAndDisabledLabels` |
| 34 | PL/SQL 的 3 个标签 | 不处理 PL/SQL 时灰色 | 同上 |
| 35 | ウィンドウの位置と大きさ | 未设定的 CW_USEDEFAULT 显示「-0」；「継承する」时宽・高・位置是现在编辑窗口的值；上下按钮总是可用 | `testWinSizeDialogShowsOriginalValues` |
| 36 | DIFF 的文件列表灰色 | 属性页的列表不可用时文字变灰（以前只是不能点） | `testDisabledListAndGroupBox`、compare64-check |
| 37 | ファイルツリー「コピー」 | 文件树时灰色（原版只在大纲时可用） | compare64-check |
| 38 | ファイルツリー 最上层的路径被截断 | 列和树的宽度跟着最长的项目（可以横向滚动看全） | 在用户 Mac 上截图确认 |
| 39 | 「順序」下拉框 | 只在有排序时放项目；文件树・书签一览是空的 | compare64-check |
| 40 | プロファイルマネージャー | 没有 sakura.ini 的配置时也是「(default)*」、「デフォルト解除」可用（原版 v2.4.3 的 m_nDefaultIndex 没有初始化，实际显示是这样；照原版的显示） | `Step63Tests.testProfileManagerCreateRenameDelete`、compare64-check |
| 41 | 履歴とお気に入りの管理 フォルダー・GREPファイル | Mac 版本来就有这些行；差异是导出只写了显示中的标签。导出补上其他标签的行 | compare64-check |
| 42 | Grep・Grep置換 的历史下拉框 | 打开列表时才放历史（原版 CBN_DROPDOWN，列表空时） | compare64-check |
| 43 | マクロ「File」下拉框 | 打开列表时才列文件（原版 CBN_DROPDOWN）。原版也列出全部文件（`*.*`），差异表写的「只列宏文件」不对，实际的差异是放项目的时机 | compare64-check |
| 44 | ファンクションキー「グループボタン数」的上下按钮 | 总是可用 | `testCommonSettingsSteppers`、compare64-check |
| 45 | 「分ごと」「個までとする」的位置 | 上下按钮放在输入框原来的右端内侧（输入框缩短），后面的标签留在模板的位置 | `testCommonSettingsSteppers`、compare64-check |
| 46 | 強調キーワード 列表 | 多列显示（原版 LVS_LIST：从上到下，到底后换到右边一列，横向滚动） | `testKeywordListIsMultiColumn`、compare64-check |
| 47 | カラー 色指定 列表 | 列宽算上间隔，背景色的色块也显示出来 | 在用户 Mac 上截图确认 |
| 48 | 行コメント的位置 | 打开时不再根据复选框变灰（原版只在点复选框时 EnableTypesPropInput） | `TypeSettingsTests.testColorPageCommentsAndLines`、compare64-check |
| 49 | キーワードヘルプ 辞書ファイル一覧 | 组框标题和列表在不可用时变灰 | `testDisabledListAndGroupBox`、compare64-check |
| 50 | 行番号「桁数」输入框的宽度 | 不用改：原版的输入框也被上下按钮占了宽度（38px ≈ 22 对话框单位），与 Mac 版一样。差异表的 31 是模板上的宽度 | compare64-check（按 Windows 实际像素换算比较） |

## 第 67 步遗留的问题

第 67 步隐藏「排他制御」后，「自動読込時遅延」的上下按钮没有跟着输入框上移（留在下一行）。现在隐藏行时上下按钮和输入框一起移动（`testCommonSettingsSteppers`）。

## compare64-check

`tools/compare64/check_fixed.py` 加上 `check_dialogs`：比较 Windows 版・Mac 版对话框的导出，检查上面第 31〜37、39〜46、48〜50 项（85 处）。导出（`Step64DumpTests`）也改了：列表・组框的可用状态按实际导出，多列列表写列数，履歴とお気に入り 写所有标签的行。

## 集中确认（第 65〜68 步）后的修正（2026-12-05）

- 第 38 项 NG：文件树的长路径滚到最右也看不全。一覧の幅は fitColumn で広げても、後から縮められることがあった（スクロールビューが見える幅に合わせる・項目だけ読み直す）。`OutlineTreeView` が `setFrameSize` で文字の入る幅より狭くしない、`tile`・`reloadItem` のたびに測る。测试：`FileTreeTests.testLongPathScrollsToTheEnd`（開いたとき・窓口を広げた／狭めた後・項目を開いた後に、右端までスクロールすると最後の文字が見える）
- 共通設定 > ファイル：排他制御を隠した组框の題を「ファイルの監視」に、组框の下の空白をなくした（`hideAndCollapse` が组框も縮める）。测试：`CommonSettingsTests.testHiddenWindowsOnlySettings`
- 検索・置換・Grep 等の正規表現ライブラリの版：Mac 版には DLL がないので「bregonig.dll」の「.dll」を出さない（「bregonig Ver.4.20 with Onigmo 6.2.0」）。测试：核心库 `MacSearchTest`
- 共通設定 > ウィンドウ「グループボタン数」の上下ボタン：原版と同じ（変えない）
- 集中确认の截图を全自動に：`run-tests.sh --manual-check`（界面测试 `testManualCheck`）。[testing.md](testing.md)
