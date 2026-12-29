// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit

/// 原版的功能编号（EFunctionCode，Funccode_x.hsrc）→ Mac 版的动作（第 34 步）。
///
/// 菜单（MainMenuBuilder）和快捷键（KeyCommands）都按这个表执行：菜单项的 tag 是功能编号，
/// action 是这里的选择子，目标是 nil（沿响应链找编辑画面、文档、App）。
/// 表里没有的功能还没有移植：菜单项没有动作，macOS 自动变灰；分配了这个功能的按键按普通的输入处理。
/// 各功能在哪一步移植见 macos/docs/feature-matrix.csv。
enum CommandTable {
    /// 印刷プレビュー中も使える機能：印刷・印刷プレビュー・印刷ページ設定
    /// （原版は F_PRINT_PREVIEW だけ。Mac 版は ⌘P とメニューの印刷・印刷設定も。SakuraDocument.validateUserInterfaceItem と同じ）
    static let acceptedInPrintPreview: Set<Int> = [30150, 30151, 30152]

    /// 功能编号 → 选择子。AppDelegate 的动作写成字符串（单元测试里没有 AppDelegate）
    static let selectors: [Int: Selector] = [
        // ファイル（第 26 步：NSDocumentController / NSDocument）
        30101: #selector(NSDocumentController.newDocument(_:)),		// F_FILENEW 新規作成
        30102: #selector(NSDocumentController.openDocument(_:)),	// F_FILEOPEN 開く
        30103: #selector(NSDocument.save(_:)),						// F_FILESAVE 上書き保存
        30104: #selector(NSDocument.saveAs(_:)),					// F_FILESAVEAS_DIALOG 名前を付けて保存
        // 第 34 步：FileCommands.swift
        30105: #selector(SakuraDocument.closeToUntitled(_:)),		// F_FILECLOSE 閉じて(無題)
        30107: #selector(SakuraDocument.closeAndOpen(_:)),			// F_FILECLOSE_OPEN 閉じて開く
        30109: #selector(SakuraDocument.saveAndClose(_:)),			// F_FILESAVECLOSE 保存して閉じる
        30110: #selector(NSDocumentController.newDocument(_:)),	// F_FILENEW_NEWWINDOW（Mac 版は一つのプロセスで新しいウィンドウ）
        30111: #selector(SakuraDocument.reopenWithEncoding(_:)),	// F_FILE_REOPEN_SJIS
        30112: #selector(SakuraDocument.reopenWithEncoding(_:)),	// F_FILE_REOPEN_JIS
        30113: #selector(SakuraDocument.reopenWithEncoding(_:)),	// F_FILE_REOPEN_EUC
        30114: #selector(SakuraDocument.reopenWithEncoding(_:)),	// F_FILE_REOPEN_UNICODE
        30115: #selector(SakuraDocument.reopenWithEncoding(_:)),	// F_FILE_REOPEN_UTF8
        30116: #selector(SakuraDocument.reopenWithEncoding(_:)),	// F_FILE_REOPEN_UTF7
        30117: #selector(SakuraDocument.reopenWithEncoding(_:)),	// F_FILE_REOPEN_UNICODEBE
        30118: #selector(SakuraDocument.reopenWithEncoding(_:)),	// F_FILE_REOPEN_CESU8
        30119: #selector(SakuraDocument.reopenWithEncoding(_:)),	// F_FILE_REOPEN 開き直す
        30120: #selector(SakuraDocumentController.saveAllQuietly(_:)),	// F_FILESAVEALL すべて上書き保存
        30121: #selector(SakuraDocument.saveQuietly(_:)),			// F_FILESAVE_QUIET 上書き保存(限定動作)
        30122: #selector(SakuraDocument.reopenWithEncoding(_:)),	// F_FILE_REOPEN_LATIN1
        // 第 47 步：印刷（PrintPreview.swift）
        30150: #selector(SakuraDocument.printCommand(_:)),			// F_PRINT 印刷
        30151: #selector(SakuraDocument.printPreviewCommand(_:)),	// F_PRINT_PREVIEW 印刷プレビュー
        30152: #selector(SakuraDocument.printPageSetupCommand(_:)),	// F_PRINT_PAGESETUP 印刷ページ設定
        30195: #selector(NSApplication.terminate(_:)),				// F_EXITALL サクラエディタの全終了（Mac 版の機能名は「Sakura Note の全終了」：rc_supplement.json）

        // 編集（第 25、28、29 步）
        30210: #selector(EditorTextView.undoCommand(_:)),					// F_UNDO
        30211: #selector(EditorTextView.redoCommand(_:)),					// F_REDO
        30601: #selector(EditorTextView.cut(_:)),					// F_CUT
        30602: #selector(EditorTextView.copy(_:)),					// F_COPY
        30604: #selector(EditorTextView.paste(_:)),					// F_PASTE
        30605: #selector(EditorTextView.pasteAsBox(_:)),			// F_PASTEBOX 矩形貼り付け
        30221: #selector(EditorTextView.delete(_:)),				// F_DELETE
        30222: #selector(EditorTextView.deleteBack(_:)),			// F_DELETE_BACK
        30401: #selector(EditorTextView.selectAll(_:)),				// F_SELECTALL
        30260: #selector(EditorTextView.indentTab(_:)),				// F_INDENT_TAB
        30261: #selector(EditorTextView.unindentTab(_:)),			// F_UNINDENT_TAB
        // 第 56 步：単語・行単位の編集、SPACEインデント、TRIM、ソート、マージ（LineEditCommands.swift）
        30230: #selector(EditorTextView.wordDeleteToStart(_:)),		// F_WordDeleteToStart 単語の左端まで削除
        30231: #selector(EditorTextView.wordDeleteToEnd(_:)),		// F_WordDeleteToEnd 単語の右端まで削除
        30232: #selector(EditorTextView.wordCut(_:)),				// F_WordCut 単語切り取り
        30233: #selector(EditorTextView.wordDelete(_:)),			// F_WordDelete 単語削除
        30240: #selector(EditorTextView.lineCutToStart(_:)),		// F_LineCutToStart 行頭まで切り取り(改行単位)
        30241: #selector(EditorTextView.lineCutToEnd(_:)),			// F_LineCutToEnd 行末まで切り取り(改行単位)
        30242: #selector(EditorTextView.lineDeleteToStart(_:)),		// F_LineDeleteToStart 行頭まで削除(改行単位)
        30243: #selector(EditorTextView.lineDeleteToEnd(_:)),		// F_LineDeleteToEnd 行末まで削除(改行単位)
        30244: #selector(EditorTextView.cutLine(_:)),				// F_CUT_LINE 行切り取り(折り返し単位)
        30245: #selector(EditorTextView.deleteLine(_:)),			// F_DELETE_LINE 行削除(折り返し単位)
        30250: #selector(EditorTextView.duplicateLine(_:)),			// F_DUPLICATELINE 行の二重化(折り返し単位)
        30262: #selector(EditorTextView.indentSpace(_:)),			// F_INDENT_SPACE SPACEインデント
        30263: #selector(EditorTextView.unindentSpace(_:)),			// F_UNINDENT_SPACE 逆SPACEインデント
        30280: #selector(EditorTextView.lTrim(_:)),					// F_LTRIM 左(先頭)の空白を削除
        30281: #selector(EditorTextView.rTrim(_:)),					// F_RTRIM 右(末尾)の空白を削除
        30282: #selector(EditorTextView.sortAsc(_:)),				// F_SORT_ASC 選択行の昇順ソート
        30283: #selector(EditorTextView.sortDesc(_:)),				// F_SORT_DESC 選択行の降順ソート
        30284: #selector(EditorTextView.merge(_:)),					// F_MERGE 選択行のマージ
        // 第 57 步：大文字・小文字、全角・半角、TAB・空白の変換、挿入、再変換（ConvertCommands.swift）
        30800: #selector(EditorTextView.convertSelection(_:)),		// F_TOLOWER 小文字
        30801: #selector(EditorTextView.convertSelection(_:)),		// F_TOUPPER 大文字
        30810: #selector(EditorTextView.convertSelection(_:)),		// F_TOHANKAKU 全角→半角
        30811: #selector(EditorTextView.convertSelection(_:)),		// F_TOZENKAKUKATA 半角＋全ひら→全角・カタカナ
        30812: #selector(EditorTextView.convertSelection(_:)),		// F_TOZENKAKUHIRA 半角＋全カタ→全角・ひらがな
        30813: #selector(EditorTextView.convertSelection(_:)),		// F_HANKATATOZENKATA 半角カタカナ→全角カタカナ
        30814: #selector(EditorTextView.convertSelection(_:)),		// F_HANKATATOZENHIRA 半角カタカナ→全角ひらがな
        30815: #selector(EditorTextView.convertSelection(_:)),		// F_TOZENEI 半角英数→全角英数
        30816: #selector(EditorTextView.convertSelection(_:)),		// F_TOHANEI 全角英数→半角英数
        30817: #selector(EditorTextView.convertSelection(_:)),		// F_TOHANKATA 全角カタカナ→半角カタカナ
        30830: #selector(EditorTextView.convertSelection(_:)),		// F_TABTOSPACE TAB→空白
        30831: #selector(EditorTextView.convertSelection(_:)),		// F_SPACETOTAB 空白→TAB
        30790: #selector(EditorTextView.insertDate(_:)),			// F_INS_DATE 日付挿入
        30791: #selector(EditorTextView.insertTime(_:)),			// F_INS_TIME 時刻挿入
        30792: #selector(EditorTextView.ctrlCodeDialog(_:)),		// F_CTRL_CODE_DIALOG コントロールコードの入力(ダイアログ)
        30794: #selector(EditorTextView.insertRecentFiles(_:)),		// F_INS_FILE_USED_RECENTLY 最近使ったファイル挿入
        30795: #selector(EditorTextView.insertRecentFolders(_:)),	// F_INS_FOLDER_USED_RECENTLY 最近使ったフォルダー挿入
        30285: #selector(EditorTextView.reconvert(_:)),				// F_RECONVERT 再変換

        // 第 58 步：コード変換（ConvertCommands.swift）、デコードして保存・ビューモード・ファイルのプロパティ（ViewModeCommands.swift）
        30850: #selector(EditorTextView.convertSelection(_:)),		// F_CODECNV_AUTO2SJIS 自動判別→SJISコード変換
        30851: #selector(EditorTextView.convertSelection(_:)),		// F_CODECNV_EMAIL E-Mail(JIS→SJIS)コード変換
        30852: #selector(EditorTextView.convertSelection(_:)),		// F_CODECNV_EUC2SJIS EUC→SJISコード変換
        30853: #selector(EditorTextView.convertSelection(_:)),		// F_CODECNV_UNICODE2SJIS Unicode→SJISコード変換
        30856: #selector(EditorTextView.convertSelection(_:)),		// F_CODECNV_UNICODEBE2SJIS UnicodeBE→SJISコード変換
        30854: #selector(EditorTextView.convertSelection(_:)),		// F_CODECNV_UTF82SJIS UTF-8→SJISコード変換
        30855: #selector(EditorTextView.convertSelection(_:)),		// F_CODECNV_UTF72SJIS UTF-7→SJISコード変換
        30860: #selector(EditorTextView.convertSelection(_:)),		// F_CODECNV_SJIS2JIS SJIS→JISコード変換
        30861: #selector(EditorTextView.convertSelection(_:)),		// F_CODECNV_SJIS2EUC SJIS→EUCコード変換
        30862: #selector(EditorTextView.convertSelection(_:)),		// F_CODECNV_SJIS2UTF8 SJIS→UTF-8コード変換
        30863: #selector(EditorTextView.convertSelection(_:)),		// F_CODECNV_SJIS2UTF7 SJIS→UTF-7コード変換
        30870: #selector(EditorTextView.base64DecodeAndSave(_:)),	// F_BASE64DECODE Base64デコードして保存
        30880: #selector(EditorTextView.uudecodeAndSave(_:)),		// F_UUDECODE uudecodeして保存
        30185: #selector(EditorTextView.toggleViewMode(_:)),		// F_VIEWMODE ビューモード
        30190: #selector(EditorTextView.showFileProperty(_:)),		// F_PROPERTY_FILE ファイルのプロパティ

        // 移動・選択・矩形選択（第 34 步：CursorCommands.swift。普通、(範囲選択)、(矩形選択) 都经过 cursorCommandAction）
        30360: #selector(EditorTextView.curLineCenter(_:)),			// F_CURLINECENTER
        30361: #selector(EditorTextView.curLineTop(_:)),			// F_CURLINETOP
        30362: #selector(EditorTextView.curLineBottom(_:)),			// F_CURLINEBOTTOM
        30370: #selector(EditorTextView.jumpHistoryPrev(_:)),		// F_JUMPHIST_PREV
        30371: #selector(EditorTextView.jumpHistoryNext(_:)),		// F_JUMPHIST_NEXT
        30372: #selector(EditorTextView.jumpHistorySet(_:)),		// F_JUMPHIST_SET
        30380: #selector(EditorTextView.wndScrollDown(_:)),			// F_WndScrollDown
        30381: #selector(EditorTextView.wndScrollUp(_:)),			// F_WndScrollUp
        30384: #selector(EditorTextView.autoScrollCommand(_:)),		// F_AUTOSCROLL オートスクロール（第 55 步：AutoScroll.swift）
        30400: #selector(EditorTextView.selectCurrentWord(_:)),		// F_SELECTWORD
        30403: #selector(EditorTextView.selectCurrentLine(_:)),		// F_SELECTLINE
        30410: #selector(EditorTextView.beginSelection(_:)),		// F_BEGIN_SEL
        30510: #selector(EditorTextView.beginBoxSelectionAction(_:)),	// F_BEGIN_BOX
        31099: #selector(NSResponder.cancelOperation(_:)),			// F_CANCEL_MODE 各種モードの取り消し

        // モード切り替え（第 34 步：ModeCommands.swift）
        31001: #selector(EditorTextView.toggleInsertMode(_:)),		// F_CHGMOD_INS 挿入／上書きモード切り替え
        31010: #selector(EditorTextView.changeCharset(_:)),			// F_CHG_CHARSET 文字コードセット指定
        31081: #selector(EditorTextView.changeNewLineEol(_:)),		// F_CHGMOD_EOL_CRLF 入力改行コード指定
        31082: #selector(EditorTextView.changeNewLineEol(_:)),		// F_CHGMOD_EOL_LF
        31083: #selector(EditorTextView.changeNewLineEol(_:)),		// F_CHGMOD_EOL_CR
        31084: #selector(EditorTextView.changeNewLineEol(_:)),		// F_CHGMOD_EOL_NEL
        31085: #selector(EditorTextView.changeNewLineEol(_:)),		// F_CHGMOD_EOL_PS
        31086: #selector(EditorTextView.changeNewLineEol(_:)),		// F_CHGMOD_EOL_LS

        // 検索（第 32 步）
        30901: #selector(EditorTextView.showFindPanel(_:)),			// F_SEARCH_DIALOG
        30902: #selector(EditorTextView.searchNext(_:)),			// F_SEARCH_NEXT
        30903: #selector(EditorTextView.searchPrevious(_:)),		// F_SEARCH_PREV
        30904: #selector(EditorTextView.showReplacePanel(_:)),		// F_REPLACE_DIALOG
        30905: #selector(EditorTextView.toggleSearchMark(_:)),		// F_SEARCH_CLEARMARK
        30909: #selector(EditorTextView.jumpToSearchStart(_:)),		// F_JUMP_SRCHSTARTPOS
        30920: #selector(EditorTextView.showJumpDialog(_:)),		// F_JUMP_DIALOG
        // 第 43 步：Grep・Grep置換・タグジャンプ（GrepDialog.swift、GrepRunner.swift、TagJump.swift）
        30910: #selector(EditorTextView.showGrepDialog(_:)),		// F_GREP_DIALOG Grep
        30912: #selector(EditorTextView.showGrepReplaceDialog(_:)),	// F_GREP_REPLACE_DLG Grep置換
        30940: #selector(EditorTextView.tagJump(_:)),				// F_TAGJUMP タグジャンプ
        30941: #selector(EditorTextView.tagJumpBack(_:)),			// F_TAGJUMPBACK タグジャンプバック
        30945: #selector(EditorTextView.tagJumpClose(_:)),			// F_TAGJUMP_CLOSE 閉じてタグジャンプ
        30944: #selector(EditorTextView.directTagJump(_:)),		// F_DIRECT_TAGJUMP ダイレクトタグジャンプ（第 44 步，TagJumpList.swift）
        30946: #selector(EditorTextView.tagJumpKeyword(_:)),		// F_TAGJUMP_KEYWORD キーワードを指定してタグジャンプ
        // F_TAGJUMP_LIST（30942）は原版にも処理がない。F_TAGS_MAKE（30943）は ctags（GPL）を附带しないので Mac 版にない（変灰）
        // 第 44 步：編集支援（BracketPair.swift 等）
        30950: #selector(EditorTextView.compareFiles(_:)),			// F_COMPARE ファイル内容比較（DiffCommands.swift）
        30960: #selector(EditorTextView.bracketPair(_:)),			// F_BRACKETPAIR 対括弧の検索
        30976: #selector(EditorTextView.diffDialog(_:)),			// F_DIFF_DIALOG DIFF差分表示
        30978: #selector(EditorTextView.diffNext(_:)),				// F_DIFF_NEXT 次の差分へ
        30979: #selector(EditorTextView.diffPrev(_:)),				// F_DIFF_PREV 前の差分へ
        30980: #selector(EditorTextView.diffReset(_:)),				// F_DIFF_RESET 差分の全解除
        30970: #selector(EditorTextView.bookmarkSet(_:)),			// F_BOOKMARK_SET ブックマーク設定・解除（Bookmark.swift）
        30971: #selector(EditorTextView.bookmarkNext(_:)),			// F_BOOKMARK_NEXT 次のブックマークへ
        30972: #selector(EditorTextView.bookmarkPrev(_:)),			// F_BOOKMARK_PREV 前のブックマークへ
        30973: #selector(EditorTextView.bookmarkReset(_:)),			// F_BOOKMARK_RESET ブックマークの全解除
        30974: #selector(EditorTextView.bookmarkView(_:)),			// F_BOOKMARK_VIEW ブックマークの一覧
        30975: #selector(EditorTextView.bookmarkPattern(_:)),		// F_BOOKMARK_PATTERN パターンに一致する行をマーク
        30981: #selector(EditorTextView.isearchCommand(_:)),		// F_ISEARCH_NEXT 前方インクリメンタルサーチ（ISearch.swift）
        30982: #selector(EditorTextView.isearchCommand(_:)),		// F_ISEARCH_PREV 後方インクリメンタルサーチ
        30983: #selector(EditorTextView.isearchCommand(_:)),		// F_ISEARCH_REGEXP_NEXT 前方正規表現インクリメンタルサーチ
        30984: #selector(EditorTextView.isearchCommand(_:)),		// F_ISEARCH_REGEXP_PREV 後方正規表現インクリメンタルサーチ
        30985: #selector(EditorTextView.isearchCommand(_:)),		// F_ISEARCH_MIGEMO_NEXT 前方MIGEMOインクリメンタルサーチ
        30986: #selector(EditorTextView.isearchCommand(_:)),		// F_ISEARCH_MIGEMO_PREV 後方MIGEMOインクリメンタルサーチ
        31430: #selector(EditorTextView.hokanCommand(_:)),			// F_HOKAN 入力補完（Hokan.swift）
        31431: #selector(EditorTextView.toggleKeySearch(_:)),		// F_TOGGLE_KEY_SEARCH キーワードヘルプ自動表示（KeywordHelp.swift）
        // 第 42 步：アウトライン解析（OutlineWindow.swift）
        30930: #selector(EditorTextView.showOutline(_:)),			// F_OUTLINE アウトライン解析
        30931: #selector(EditorTextView.toggleOutline(_:)),			// F_OUTLINE_TOGGLE アウトライン解析(toggle)
        30990: #selector(EditorTextView.showFileTree(_:)),			// F_FILETREE ファイルツリー
        30988: #selector(EditorTextView.funcListNext(_:)),			// F_FUNCLIST_NEXT 次の関数リストマークへ
        30989: #selector(EditorTextView.funcListPrev(_:)),			// F_FUNCLIST_PREV 前の関数リストマークへ

        // 設定（第 27、28 步）
        31120: #selector(EditorTextView.showFontPanel(_:)),			// F_FONT フォント設定
        31122: #selector(EditorTextView.fontSizeUp(_:)),			// F_SETFONTSIZEUP フォントサイズ拡大（第 34 步）
        31144: #selector(EditorTextView.selectCountModeCommand(_:)),	// F_SELECT_COUNT_MODE 文字カウントの方法（第 55 步：MacroFileCommands.swift）
        31123: #selector(EditorTextView.fontSizeDown(_:)),			// F_SETFONTSIZEDOWN フォントサイズ縮小
        31140: #selector(EditorTextView.wrapWindowWidthToggle(_:)),	// F_WRAPWINDOWWIDTH 現在のウィンドウ幅で折り返し
        31141: #selector(EditorTextView.wrapNone(_:)),				// F_TMPWRAPNOWRAP
        31142: #selector(EditorTextView.wrapSettingWidth(_:)),		// F_TMPWRAPSETTING
        31143: #selector(EditorTextView.wrapWindowWidth(_:)),		// F_TMPWRAPWINDOW
        // 第 39 步：共通設定（CommonSettingsWindow.swift）。各页的功能打开那一页
        31112: #selector(NSApplication.showCommonSettings(_:)),	// F_OPTION 共通設定
        32000: #selector(NSApplication.showCommonSettings(_:)),	// F_OPTION_GENERAL 共通設定『全般』
        32001: #selector(NSApplication.showCommonSettings(_:)),	// F_OPTION_WINDOW
        32002: #selector(NSApplication.showCommonSettings(_:)),	// F_OPTION_EDIT
        32003: #selector(NSApplication.showCommonSettings(_:)),	// F_OPTION_FILE
        32004: #selector(NSApplication.showCommonSettings(_:)),	// F_OPTION_BACKUP
        32005: #selector(NSApplication.showCommonSettings(_:)),	// F_OPTION_FORMAT
        32007: #selector(NSApplication.showCommonSettings(_:)),	// F_OPTION_GREP
        32008: #selector(NSApplication.showCommonSettings(_:)),	// F_OPTION_KEYBIND
        32009: #selector(NSApplication.showCommonSettings(_:)),	// F_OPTION_CUSTMENU
        32010: #selector(NSApplication.showCommonSettings(_:)),	// F_OPTION_TOOLBAR
        32011: #selector(NSApplication.showCommonSettings(_:)),	// F_OPTION_KEYWORD
        32012: #selector(NSApplication.showCommonSettings(_:)),	// F_OPTION_HELPER
        32013: #selector(NSApplication.showCommonSettings(_:)),	// F_OPTION_MACRO
        32014: #selector(NSApplication.showCommonSettings(_:)),	// F_OPTION_FNAME
        32015: #selector(NSApplication.showCommonSettings(_:)),	// F_OPTION_TAB
        32016: #selector(NSApplication.showCommonSettings(_:)),	// F_OPTION_STATUSBAR
        32017: #selector(NSApplication.showCommonSettings(_:)),	// F_OPTION_PLUGIN
        32018: #selector(NSApplication.showCommonSettings(_:)),	// F_OPTION_MAINMENU

        // 第 40 步：タイプ別設定（TypeSettingsWindow.swift）。この文書のタイプ。各页的功能打开那一页
        31110: #selector(EditorTextView.showTypeList(_:)),			// F_TYPE_LIST タイプ別設定一覧
        31111: #selector(EditorTextView.showTypeSettings(_:)),		// F_OPTION_TYPE タイプ別設定
        31114: #selector(EditorTextView.showTypeSettings(_:)),		// F_TYPE_WINDOW タイプ別設定『ウィンドウ』
        31115: #selector(EditorTextView.showTypeSettings(_:)),		// F_TYPE_SCREEN タイプ別設定『スクリーン』
        31116: #selector(EditorTextView.showTypeSettings(_:)),		// F_TYPE_COLOR
        31117: #selector(EditorTextView.showTypeSettings(_:)),		// F_TYPE_HELPER
        31118: #selector(EditorTextView.showTypeSettings(_:)),		// F_TYPE_REGEX_KEYWORD
        31119: #selector(EditorTextView.showTypeSettings(_:)),		// F_TYPE_KEYHELP

        // 第 38 步：ツールバー・ステータスバー・タブバーの表示（WindowBars.swift）
        31100: #selector(EditorTextView.toggleWindowBar(_:)),		// F_SHOWTOOLBAR ツールバーの表示
        31102: #selector(EditorTextView.toggleWindowBar(_:)),		// F_SHOWSTATUSBAR ステータスバーの表示
        31103: #selector(EditorTextView.toggleWindowBar(_:)),		// F_SHOWTAB タブバーの表示
        31104: #selector(EditorTextView.toggleWindowBar(_:)),		// F_SHOWMINIMAP ミニマップの表示（第 60 步。MiniMap.swift）
        30108: #selector(NSDocumentController.openDocument(_:)),	// F_FILEOPEN_DROPDOWN 開く(ドロップダウン)（ツールバーの▼は EditorToolbar.swift）

        // 第 63 步：アウトプットウィンドウ・検索ボックス・Grep・DIFF・ファンクションキー・履歴の管理・プロファイルマネージャ
        31370: #selector(EditorTextView.showOutputWindow(_:)),		// F_WIN_OUTPUT アウトプットウィンドウ表示（OutputWindow.swift）
        30908: #selector(EditorTextView.focusSearchBox(_:)),		// F_SEARCH_BOX 検索(ボックス)（EditorToolbar.swift）
        30911: #selector(EditorTextView.grepCommand(_:)),			// F_GREP Grep（GrepRunner.swift）
        30913: #selector(EditorTextView.grepReplaceCommand(_:)),	// F_GREP_REPLACE Grep置換
        30977: #selector(EditorTextView.diffCommand(_:)),			// F_DIFF DIFF差分表示（DiffCommands.swift）
        31101: #selector(EditorTextView.toggleWindowBar(_:)),		// F_SHOWFUNCKEY ファンクションキーの表示（FunctionKeyBar.swift）
        31113: #selector(EditorTextView.showFavoriteDialog(_:)),	// F_FAVORITE 履歴の管理（FavoriteDialog.swift）
        30191: #selector(NSApplication.showProfileManager(_:)),	// F_PROFILEMGR プロファイルマネージャ（ProfileManager.swift）

        // ウィンドウ（第 26 步）
        31320: #selector(NSWindow.performClose(_:)),				// F_WINCLOSE 閉じる
        31360: #selector(EditorTextView.redrawCommand(_:)),			// F_REDRAW 再描画（第 55 步）
        31340: Selector(("activateNextWindow:")),					// F_NEXTWINDOW（AppDelegate）
        31341: Selector(("activatePreviousWindow:")),				// F_PREVWINDOW（AppDelegate）
        // 第 60 步：分割（SplitPanes.swift）、窓口の並べ方（WindowArrange.swift）
        31310: #selector(EditorTextView.splitWindowCommand(_:)),	// F_SPLIT_V 上下に分割
        31311: #selector(EditorTextView.splitWindowCommand(_:)),	// F_SPLIT_H 左右に分割
        31312: #selector(EditorTextView.splitWindowCommand(_:)),	// F_SPLIT_VH 縦横に分割
        31330: #selector(EditorTextView.cascadeWindows(_:)),		// F_CASCADE 重ねて表示
        31331: #selector(EditorTextView.tileWindows(_:)),			// F_TILE_V 上下に並べて表示
        31332: #selector(EditorTextView.tileWindows(_:)),			// F_TILE_H 左右に並べて表示
        31334: #selector(EditorTextView.toggleTopMost(_:)),			// F_TOPMOST 常に手前に表示
        31350: #selector(EditorTextView.maximizeDirection(_:)),		// F_MAXIMIZE_V 縦方向に最大化
        31351: #selector(EditorTextView.minimizeAllWindows(_:)),	// F_MINIMIZE_ALL すべて最小化
        31352: #selector(EditorTextView.maximizeDirection(_:)),		// F_MAXIMIZE_H 横方向に最大化
        // 第 61 步：タブ・グループ・ウィンドウ一覧（TabGroups.swift、WindowListDialog.swift）
        31321: #selector(EditorTextView.winCloseAllCommand(_:)),		// F_WIN_CLOSEALL すべて閉じる
        31333: #selector(EditorTextView.bindWindowCommand(_:)),		// F_BIND_WINDOW グループ化
        31336: #selector(EditorTextView.winListCommand(_:)),			// F_WINLIST ウィンドウ一覧
        31337: #selector(EditorTextView.dlgWinListCommand(_:)),		// F_DLGWINLIST ウィンドウ一覧表示
        31380: #selector(EditorTextView.groupCloseCommand(_:)),		// F_GROUPCLOSE グループを閉じる
        31381: #selector(EditorTextView.neighborGroupCommand(_:)),	// F_NEXTGROUP 次のグループ
        31382: #selector(EditorTextView.neighborGroupCommand(_:)),	// F_PREVGROUP 前のグループ
        31383: #selector(EditorTextView.tabMoveCommand(_:)),			// F_TAB_MOVERIGHT タブを右に移動
        31384: #selector(EditorTextView.tabMoveCommand(_:)),			// F_TAB_MOVELEFT タブを左に移動
        31385: #selector(EditorTextView.tabSeparateCommand(_:)),		// F_TAB_SEPARATE 新規グループ
        31386: #selector(EditorTextView.tabJoinCommand(_:)),			// F_TAB_JOINTNEXT 次のグループに移動
        31387: #selector(EditorTextView.tabJoinCommand(_:)),			// F_TAB_JOINTPREV 前のグループに移動
        31388: #selector(EditorTextView.tabCloseCommand(_:)),			// F_TAB_CLOSEOTHER このタブ以外を閉じる
        31389: #selector(EditorTextView.tabCloseCommand(_:)),			// F_TAB_CLOSELEFT 左をすべて閉じる
        31390: #selector(EditorTextView.tabCloseCommand(_:)),			// F_TAB_CLOSERIGHT 右をすべて閉じる
        32820: #selector(EditorTextView.windowSizeCommand(_:)),		// F_WINMAXIMIZE 最大化
        32821: #selector(EditorTextView.windowSizeCommand(_:)),		// F_WINMINIMIZE 最小化
        32822: #selector(EditorTextView.windowSizeCommand(_:)),		// F_WINRESTORE 元に戻す

        // 第 45 步：キーマクロ（KeyMacro.swift）
        31250: #selector(EditorTextView.recKeyMacro(_:)),			// F_RECKEYMACRO キーマクロの記録開始／終了
        31251: #selector(EditorTextView.saveKeyMacro(_:)),			// F_SAVEKEYMACRO キーマクロの保存
        31252: #selector(EditorTextView.loadKeyMacro(_:)),			// F_LOADKEYMACRO キーマクロの読み込み
        31253: #selector(EditorTextView.execKeyMacro(_:)),			// F_EXECKEYMACRO キーマクロの実行
        31254: #selector(EditorTextView.execExternalMacro(_:)),	// F_EXECEXTMACRO 名前を指定してマクロ実行（MacroCommands.swift）
        30620: #selector(EditorTextView.copyPathCommand(_:)),		// F_COPYPATH このファイルのパス名をコピー
        30622: #selector(EditorTextView.copyPathCommand(_:)),		// F_COPYFNAME このファイル名をコピー
        30631: #selector(EditorTextView.copyPathCommand(_:)),		// F_COPYDIRPATH このファイルのフォルダー名をコピー

        // 第 59 步：复制的各种方式（CopyCommands.swift）
        30608: #selector(EditorTextView.copyAddCRLF(_:)),			// F_COPY_ADDCRLF 折り返し位置に改行をつけてコピー
        30603: #selector(EditorTextView.copyCRLF(_:)),				// F_COPY_CRLF CRLF改行でコピー
        30610: #selector(EditorTextView.copyLines(_:)),				// F_COPYLINES 選択範囲内全行コピー
        30611: #selector(EditorTextView.copyLinesAsPassage(_:)),	// F_COPYLINESASPASSAGE 選択範囲内全行引用符付きコピー
        30612: #selector(EditorTextView.copyLinesWithLineNumber(_:)),	// F_COPYLINESWITHLINENUMBER 選択範囲内全行行番号付きコピー
        30613: #selector(EditorTextView.copyColorHtml(_:)),			// F_COPY_COLOR_HTML 選択範囲内色付きHTMLコピー
        30614: #selector(EditorTextView.copyColorHtmlLineNumber(_:)),	// F_COPY_COLOR_HTML_LINENUMBER 選択範囲内行番号色付きHTMLコピー
        30621: #selector(EditorTextView.copyTag(_:)),				// F_COPYTAG このファイルのパス名とカーソル位置をコピー
        30630: #selector(EditorTextView.createKeyBindList(_:)),		// F_CREATEKEYBINDLIST キー割り当て一覧をコピー
        // 第 59 步：文件操作（FileOperationCommands.swift）
        30162: #selector(EditorTextView.openHfromtoC(_:)),			// F_OPEN_HfromtoC 同名のC/C++ヘッダー(ソース)を開く
        30180: #selector(EditorTextView.browse(_:)),				// F_BROWSE ブラウズ
        30196: #selector(EditorTextView.openFolderInFinder(_:)),	// F_OPEN_FOLDER_IN_EXPLORER ファイルの場所を開く（访达で表示）
        30194: #selector(EditorTextView.exitAllEditors(_:)),		// F_EXITALLEDITORS 編集の全終了

        // ヘルプ（第 34 步：AboutPanel.swift，原版的内容）
        31455: #selector(NSApplication.showSakuraAbout(_:)),		// F_ABOUT バージョン情報
        // 第 49 步：ヘルプ（Help.swift、HelpWindow.swift）。外部ヘルプ１・外部HTMLヘルプ は Windows のヘルプ（偏离项 9）
        31440: #selector(NSApplication.showHelpContents(_:)),		// F_HELP_CONTENTS ヘルプ目次
        31441: #selector(NSApplication.showHelpSearch(_:)),			// F_HELP_SEARCH ヘルプキーワード検索
        31445: #selector(EditorTextView.showAllFunctions(_:)),		// F_MENU_ALLFUNC コマンド一覧
    ]

    /// 这个功能的动作。还没有移植时是 nil
    static func selector(for code: Int) -> Selector? {
        if let selector = selectors[code] { return selector }
        if EditorTextView.cursorCommands[code] != nil { return #selector(EditorTextView.cursorCommandAction(_:)) }
        if (30385...30392).contains(code) { return #selector(EditorTextView.wheelCommandAction(_:)) }
        // 第 62 步：F_MENU_RBUTTON 右クリックメニュー、F_CUSTMENU_1〜24 カスタムメニュー（CustomMenus.swift）
        if CustomMenus.index(ofCode: code) != nil { return #selector(EditorTextView.customMenuCommand(_:)) }
        if (MacroCommands.userMacroCode..<MacroCommands.userMacroCode + MacroCommands.maxCount).contains(code) {
            return #selector(EditorTextView.userMacro(_:))	// F_USERMACRO_0 + n 登録済みマクロ（第 45 步）
        }	// F_WHEELUP～F_WHEELPAGERIGHT
        return nil
    }

    /// 按功能编号执行：先从 view 沿响应链找（单元测试里窗口不是 key 也能用），再交给 NSApp。
    /// sender 是带着功能编号的 CommandSender（几个功能共用一个动作时用来区分）。执行了时返回 true
    @discardableResult
    static func perform(_ code: Int, from responder: NSResponder?, argument: String? = nil) -> Bool {
        guard let selector = selector(for: code) else { return false }
        // 第 58 步：ビューモードでは書き換えの機能を実行しない（原版 HandleCommand → IsFuncEnable → IsModificationForbidden。
        // 記録・実行回数の前に戻る）
        let target = (responder as? EditorTextView) ?? (NSApp.keyWindow?.firstResponder as? EditorTextView)
        if let target, target.isModificationForbidden(code) {
            if target.isMouseSelecting { EditorTextView.beep() }	// D80
            return true
        }
        if let target, target.isPrintPreview, !acceptedInPrintPreview.contains(code) {
            NSSound.beep()	// 第 8 次全面测试（A4）：印刷プレビュー中は受け付けない（原版 HandleCommand の ErrorBeep）
            return true
        }
        target?.document.commandExecCount += 1	// 原版 ++m_nCommandExecNum（ファイルのプロパティ）
        // 第 55 步：F_AUTOSCROLL 以外の命令でオートスクロールを終わる（原版 CViewCommander::HandleCommand）
        if let view = responder as? EditorTextView, view.autoScroll.mode != 0, code != EditorTextView.autoScrollCode {
            view.autoScrollExit()
        }
        // 第 45 步：キーマクロの記録中なら記録する（原版 CViewCommander::HandleCommand）
        if let view = responder as? EditorTextView { KeyMacroRecorder.shared.record(code, view: view) }
        let sender = CommandSender(code, argument: argument)
        if let responder, responder.tryToPerform(selector, with: sender) { return true }
        // 書類の命令（保存など）：マクロの取消の窓口（モーダル）が開いているときは sendAction が書類に届かない（第 63 步）
        // 印刷プレビュー中は編集画面が窓から外れているので、窓口の控えから探す
        let controller = (responder as? NSView)?.window?.windowController ?? (responder as? EditorTextView)?.windowShared.controller
        if let document = controller?.document as? NSDocument, document.responds(to: selector) {
            document.perform(selector, with: sender)
            return true
        }
        return NSApp.sendAction(selector, to: nil, from: sender)
    }
}
