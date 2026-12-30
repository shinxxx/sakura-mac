// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge

/// マクロの値（原版 VARIANT の VT_I4・VT_BSTR）
enum MacroValue: Equatable {
    case int(Int)
    case string(String)

    /// VT_BSTR として（VariantChangeType）
    var text: String {
        switch self {
        case .int(let n): return String(n)
        case .string(let s): return s
        }
    }

    /// VT_I4 として。数字でない文字列は変換できない（VariantChangeType の失敗）。
    /// 1.0.2：Int32 に入らない数も原版と同じく失敗（DISP_E_OVERFLOW）。Int で読むと、-9223372036854775808 から 1 を引く関数で App が終了した（卡死测试）
    var intValue: Int? {
        switch self {
        case .int(let n): return n
        case .string(let s): return Int32(s.trimmingCharacters(in: .whitespaces)).map(Int.init)
        }
    }
}

/// マクロの命令・関数の実行（第 45 步。原版 CMacro::HandleCommand・HandleFunction、CMacro::AddLParam）。
///
/// キーマクロ（KeyMacro.swift）の各行も、JScript マクロ（次の PR）の Editor オブジェクトもここを通る。
/// 命令は原版と同じく、引数を原版の HandleCommand の形に直して Mac 版の機能（CommandTable 等）を呼ぶ。
/// Mac 版にまだない機能は原版の HandleCommand が知らない機能番号のときと同じく何もしない（true を返す）。
/// 関数は値を返す（失敗は nil。原版の HandleFunction の false）。
enum MacroHost {
    // MARK: - 機能番号（Funccode_x.hsrc）

    enum Code {
        static let wchar = 30200, imeChar = 30201, ctrlCode = 30793
        static let paste = 30604, pasteBox = 30605, insText = 30606, addTail = 30607
        static let searchNext = 30902, searchPrev = 30903, replace = 30906, replaceAll = 30907
        static let jump = 30921, bookmarkPattern = 30975
        static let chgCharset = 31010, setFontSize = 31121
        static let recKeyMacro = 31250, saveKeyMacro = 31251, loadKeyMacro = 31252, execKeyMacro = 31253, execExtMacro = 31254
        static let chgmodEol = 32800, setQuoteString = 32801, textWrapMethod = 32805, insBoxText = 32806, moveCursor = 32807, moveCursorLayout = 32808
        static let changeType = 32811
        static let statusMsg = 32809, msgBeep = 32810
        static let commitUndoBuffer = 32813, addRefUndoBuffer = 32814, setUndoBuffer = 32815, appendUndoBufferCursor = 32816
        static let clipboardEmpty = 32817, setViewTop = 32818, setViewLeft = 32819
        static let goLineTop = 30332, goLineEnd = 30333, goLineTopSel = 30432, goLineEndSel = 30433	// 第 66 步：引数あり
        // 第 55 步
        static let fileSaveAs = 30106, putFile = 32803, insFile = 32804, fileOpen2 = 32812
        static let selectCountMode = 31144, redraw = 31360
        // 第 60 步
        static let topMost = 31334
        // 第 95 步
        static let outline = 30930, outlineToggle = 30931
        // 第 63 步
        static let traceOut = 32802, grep = 30911, grepReplace = 30913, diff = 30977
        // 値を返す関数
        static let getFilename = 40001, getSelected = 40002, expandParameter = 40003, getLineStr = 40004, getLineCount = 40005
        static let chgTabWidth = 40006, isTextSelected = 40007
        static let getSelLineFrom = 40008, getSelColumnFrom = 40009, getSelLineTo = 40010, getSelColumnTo = 40011
        static let isInsMode = 40012, getCharCode = 40013, getLineCode = 40014, isPossibleUndo = 40015, isPossibleRedo = 40016
        static let chgWrapColumn = 40017, getSaveFilename = 40018, isCurTypeExt = 40019, isSameTypeExt = 40020
        static let inputBox = 40021, messageBox = 40023, errorMsg = 40024, warnMsg = 40025, infoMsg = 40026
        static let okCancelBox = 40027, yesNoBox = 40028, compareVersion = 40029, macroSleep = 40030
        static let fileOpenDialog = 40031, fileSaveDialog = 40032, folderDialog = 40033
        static let getClipboard = 40034, setClipboard = 40035
        static let layoutToLogicLineNum = 40036, logicToLayoutLineNum = 40037, lineColumnToIndex = 40038, lineIndexToColumn = 40039
        static let getCookie = 40040, getCookieDefault = 40041, setCookie = 40042, deleteCookie = 40043, getCookieNames = 40044
        static let setDrawSwitch = 40045, getDrawSwitch = 40046, isShownStatus = 40047
        static let isTextSelectingLock = 40055, getViewLines = 40056, getViewColumns = 40057, getViewTop = 40059
        static let getStrWidth = 40048, getStrLayoutLength = 40049, getDefaultCharLength = 40050
        static let getLineAttribute = 40054, chgInsSpace = 40060
        static let createMenu = 40058
        static let isIncludeClipboardFormat = 40051, getClipboardByFormat = 40052, setClipboardByFormat = 40053
    }

    /// handleCommand が自分で引数を扱う命令（ここにない命令は CommandTable に渡す）。
    /// 功能对照表的核对（第 50 步，Tests/FeatureMatrixTests.swift）で「マクロから使える」と数える
    static let commandsHandledHere: Set<Int> = [
        Code.wchar, Code.imeChar, Code.ctrlCode, Code.chgmodEol, Code.insText, Code.addTail, Code.insBoxText, Code.chgCharset,
        Code.jump, Code.bookmarkPattern, Code.searchNext, Code.searchPrev, Code.replace, Code.replaceAll,
        Code.moveCursor, Code.moveCursorLayout, Code.messageBox, Code.errorMsg, Code.warnMsg, Code.infoMsg,
        Code.okCancelBox, Code.yesNoBox, Code.macroSleep, Code.setDrawSwitch, Code.chgTabWidth, Code.chgWrapColumn,
        Code.statusMsg, Code.msgBeep, Code.clipboardEmpty, Code.setViewTop, Code.setViewLeft,
        Code.commitUndoBuffer, Code.addRefUndoBuffer, Code.setUndoBuffer, Code.appendUndoBufferCursor,
        Code.setQuoteString, Code.textWrapMethod, Code.changeType, 30210, 30211,
        Code.execExtMacro, Code.recKeyMacro, Code.saveKeyMacro, Code.loadKeyMacro, Code.execKeyMacro,
        Code.fileSaveAs, Code.putFile, Code.insFile, Code.fileOpen2, Code.setFontSize, Code.selectCountMode, Code.chgInsSpace,
        Code.topMost, Code.traceOut, Code.grep, Code.grepReplace, Code.diff,
        Code.goLineTop, Code.goLineEnd, Code.goLineTopSel, Code.goLineEndSel,
        30385, 30386, 30387, 30388, 30389, 30390, 30391, 30392,	// 第 97 步：ホイール（zDelta）
    ]
    /// 原版の CMacro::HandleCommand が自分で実行する命令（CViewCommander::HandleCommand を通らないので、印刷プレビュー中も動く）
    static let commandsOutsideHandleCommand: Set<Int> = [
        Code.grep, Code.grepReplace, 31340, 31341,	// F_NEXTWINDOW・F_PREVWINDOW
        Code.messageBox, Code.errorMsg, Code.warnMsg, Code.infoMsg, Code.okCancelBox, Code.yesNoBox,
        Code.chgTabWidth, Code.chgWrapColumn, Code.macroSleep, Code.setDrawSwitch, Code.chgInsSpace, Code.statusMsg, Code.msgBeep,
        Code.commitUndoBuffer, Code.addRefUndoBuffer, Code.setUndoBuffer, Code.appendUndoBufferCursor,
        Code.clipboardEmpty, Code.setViewTop, Code.setViewLeft,
    ]
    /// handleFunction が値を返す関数（ここにない関数は nil）
    static let functionsHandledHere: Set<Int> = [
        Code.getFilename, Code.getSaveFilename, Code.getSelected, Code.expandParameter, Code.getLineStr, Code.getLineCount,
        Code.isTextSelected, Code.getSelLineFrom, Code.getSelColumnFrom, Code.getSelLineTo, Code.getSelColumnTo,
        Code.isInsMode, Code.getCharCode, Code.getLineCode, Code.isPossibleUndo, Code.isPossibleRedo, Code.compareVersion,
        Code.messageBox, Code.errorMsg, Code.warnMsg, Code.infoMsg, Code.okCancelBox, Code.yesNoBox, Code.inputBox,
        Code.getClipboard, Code.setClipboard, Code.layoutToLogicLineNum, Code.lineColumnToIndex, Code.logicToLayoutLineNum,
        Code.lineIndexToColumn, Code.getCookie, Code.getCookieDefault, Code.setCookie, Code.deleteCookie, Code.getCookieNames,
        Code.setDrawSwitch, Code.getDrawSwitch, Code.chgWrapColumn, Code.fileOpenDialog, Code.fileSaveDialog, Code.folderDialog,
        Code.isShownStatus, Code.isTextSelectingLock, Code.getViewLines, Code.getViewColumns, Code.getViewTop, Code.macroSleep,
        Code.isCurTypeExt, Code.isSameTypeExt, Code.getStrWidth, Code.getStrLayoutLength, Code.getDefaultCharLength,
        Code.getLineAttribute, Code.chgInsSpace, Code.createMenu, Code.chgTabWidth,
        Code.isIncludeClipboardFormat, Code.getClipboardByFormat, Code.setClipboardByFormat,
    ]

    /// 原版 STR_ERR_DLGMACRO02
    static var errorTitle: String { L10n.tr("Macro実行エラー", comment: "STR_ERR_DLGMACRO02") }

    /// エラーのメッセージボックス（原版 MYMESSAGEBOX MB_ICONSTOP）。単体テストで差し替える。引数はタイトル、メッセージ
    static var showError: (String, String) -> Void = { title, message in
        let alert = NSAlert()
        alert.alertStyle = .critical
        alert.messageText = title
        alert.informativeText = message
        alert.runModal()
    }

    /// メッセージボックス（原版 ::MessageBox。タイトル「sakura macro」）。単体テストで差し替える。
    /// 引数はメッセージと uType（MB_*）、戻り値は押したボタンの ID（IDOK 1・IDCANCEL 2・IDABORT 3・IDRETRY 4・IDIGNORE 5・
    /// IDYES 6・IDNO 7・IDTRYAGAIN 10・IDCONTINUE 11）
    static var messageBox: (String, Int) -> Int = { message, type in
        let box = messageBoxAlert(message, type)
        let index = box.alert.runModal().rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
        return box.results.indices.contains(index) ? box.results[index] : box.results[0]
    }

    /// 第 67 步：MessageBox のボタンの組み合わせ（原版 Windows の MB_OK・MB_OKCANCEL・MB_ABORTRETRYIGNORE・MB_YESNOCANCEL・
    /// MB_YESNO・MB_RETRYCANCEL・MB_CANCELTRYCONTINUE）。results はボタンの順に押したときの戻り値。
    /// 既定のボタン（Return）は MB_DEFBUTTON2〜4、Esc はキャンセルのボタン（MB_OK は OK。はい・いいえ と 中止・再試行・無視 は Esc では閉じない。Windows と同じ）
    static func messageBoxAlert(_ message: String, _ type: Int) -> (alert: NSAlert, results: [Int]) {
        let alert = NSAlert()
        alert.messageText = "sakura macro"
        alert.informativeText = message
        switch type & 0xF0 {
        case 0x10: alert.alertStyle = .critical			// MB_ICONSTOP
        case 0x30: alert.alertStyle = .warning			// MB_ICONEXCLAMATION
        default: alert.alertStyle = .informational
        }
        let ok = (L10n.tr("OK", comment: "MB_OK"), 1), cancel = (L10n.tr("キャンセル", comment: "MB_CANCEL"), 2)
        let yes = (L10n.tr("はい", comment: "MB_YES"), 6), no = (L10n.tr("いいえ", comment: "MB_NO"), 7)
        let abort = (L10n.tr("中止", comment: "MB_ABORTRETRYIGNORE：中止(A)"), 3)
        let retry = (L10n.tr("再試行", comment: "MB_ABORTRETRYIGNORE・MB_RETRYCANCEL：再試行(R)"), 4)
        let ignore = (L10n.tr("無視", comment: "MB_ABORTRETRYIGNORE：無視(I)"), 5)
        let tryAgain = (L10n.tr("再実行", comment: "MB_CANCELTRYCONTINUE：再実行(T)"), 10)
        let resume = (L10n.tr("続行", comment: "MB_CANCELTRYCONTINUE：続行(C)"), 11)
        let buttons: [(String, Int)]
        switch type & 0x0F {
        case 1: buttons = [ok, cancel]					// MB_OKCANCEL
        case 2: buttons = [abort, retry, ignore]		// MB_ABORTRETRYIGNORE
        case 3: buttons = [yes, no, cancel]				// MB_YESNOCANCEL
        case 4: buttons = [yes, no]						// MB_YESNO
        case 5: buttons = [retry, cancel]				// MB_RETRYCANCEL
        case 6: buttons = [cancel, tryAgain, resume]	// MB_CANCELTRYCONTINUE
        default: buttons = [ok]							// MB_OK
        }
        for button in buttons { alert.addButton(withTitle: button.0) }
        let defaultIndex = min((type >> 8) & 0x0F, buttons.count - 1)	// MB_DEFBUTTON1〜4（0x000〜0x300）
        for (i, button) in alert.buttons.enumerated() {
            if buttons[i].1 == 2 || buttons.count == 1 {
                button.keyEquivalent = "\u{1b}"	// Esc（IDCANCEL。MB_OK は IDOK）
            } else {
                button.keyEquivalent = ""
            }
        }
        // Return は既定のボタン（Esc と同じボタンなら Return を優先）
        alert.buttons[defaultIndex].keyEquivalent = "\r"
        return (alert, buttons.map(\.1))
    }

    /// 入力ダイアログ（原版 CDlgInput1。InputBox）。単体テストで差し替える。引数はメッセージ、既定値、最大長。キャンセルは nil
    static var inputBox: (String, String, Int) -> String? = { message, defaultValue, maxLength in
        let alert = NSAlert()
        alert.messageText = "sakura macro"
        alert.informativeText = message
        let field = SingleLineTextField(frame: NSRect(x: 0, y: 0, width: 300, height: 22))
        field.stringValue = defaultValue
        alert.accessoryView = field
        alert.addButton(withTitle: L10n.tr("OK", comment: "IDD_INPUT1"))
        alert.addButton(withTitle: L10n.tr("キャンセル", comment: "IDD_INPUT1"))
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        let utf16 = Array(field.stringValue.utf16.prefix(maxLength))
        return String(utf16CodeUnits: utf16, count: utf16.count)
    }

    /// ファイルを開く・保存のダイアログ（FileOpenDialog・FileSaveDialog。単体テストで差し替える）。引数は保存か、既定のファイル名
    static var fileDialog: (Bool, String) -> String? = { save, initial in
        let panel: NSSavePanel = save ? NSSavePanel() : NSOpenPanel()
        if !initial.isEmpty {
            let url = URL(fileURLWithPath: initial)
            panel.directoryURL = initial.hasSuffix("/") ? url : url.deletingLastPathComponent()
            if !initial.hasSuffix("/") { panel.nameFieldStringValue = url.lastPathComponent }
        }
        return panel.runModal() == .OK ? panel.url?.path : nil
    }

    /// 実行中のマクロのファイル（ExpandParameter の $M）
    static var currentMacroPath = ""
    /// 第 74 步：実行中のマクロの入れ子の数（パスのないマクロ・ExecExternalMacro の中も数える）
    static var runningMacroDepth = 0 {
        didSet {
            // 第 81 步：実行中に後回しにした窓口のタイトル（「(更新)」）を終わったら直す
            if runningMacroDepth == 0 && oldValue > 0 { SakuraDocument.flushDeferredTitles() }
            if runningMacroDepth == 0 { nestedTooDeep = false }
        }
    }
    static var isRunningMacro: Bool { runningMacroDepth > 0 }

    /// マクロの入れ子の上限（1.0.2，卡死测试）。自分自身を実行するマクロは、スタックを使い切って App が終了した
    static let maxMacroDepth = 50
    /// 入れ子が上限を超えた：一番外のマクロまで、どの段のマクロも続きを実行しない
    /// （いちばん内側だけ止めると、自分を 2 回ずつ実行するマクロはいつまでも終わらない）
    private(set) static var nestedTooDeep = false

    /// マクロを始めてよいか。入れ子が深すぎれば一度だけ知らせて false
    static func canStartMacro(path: String) -> Bool {
        if nestedTooDeep { return false }
        if runningMacroDepth < maxMacroDepth { return true }
        nestedTooDeep = true
        showError(AboutPanel.appName, String(format: L10n.tr(
            "マクロの中から実行したマクロの入れ子が深すぎるため、マクロの実行をやめました。\nマクロが自分自身を実行していないか確認してください。\n\n%@", comment: "マクロの入れ子の上限（Mac 版）"), path))
        return false
    }

    /// マクロの実行の前後（原版 CMacroBeforeAfter::ExecKeyMacroBefore・After）。
    /// 第 65 步：原版と同じくマクロの中の命令はそれぞれ一つの取り消し単位（マクロ全体をまとめない）。
    /// AddRefUndoBuffer 等で開いたまとまりは、マクロの前に開いていなければ最後に閉じる。戻り値は前の深さ
    static func beginMacroEdit(_ document: EditorDocument) -> Int {
        document.editDepth
    }

    static func endMacroEdit(_ document: EditorDocument, before depth: Int) {
        var now = document.editDepth
        if 0 < depth {
            // 前から開いていた：深さを前と同じにする（原版 SetRefCount( m_nOpeBlkCount )）
            while now < depth { document.beginEdit(); now += 1 }
            while now > depth { document.endEdit(); now -= 1 }
        } else {
            // 開いたまま：強制的に閉じる（原版 SetRefCount(1) → SetUndoBuffer）
            while now > 0 { document.endEdit(); now -= 1 }
        }
    }

    /// 開いているまとまりを閉じて、同じ深さで開き直す（原版 F_COMMITUNDOBUFFER、Command_UNDO の前の処理）
    private static func commitOpenEdit(_ document: EditorDocument, then body: () -> Void = {}) {
        let depth = document.editDepth
        for _ in 0..<depth { document.endEdit() }
        body()
        for _ in 0..<depth { document.beginEdit() }
    }

    /// 元に戻す・やり直しはまとまりを閉じてから（原版 Command_UNDO・Command_REDO。ヘルプのサンプル SampleIsPossibleUndo）
    private static func undoRedo(_ code: Int, view: EditorTextView) {
        commitOpenEdit(view.document) { _ = CommandTable.perform(code, from: view) }
    }

    // MARK: - 命令（原版 CMacro::HandleCommand）

    /// キーマクロの一行（原版 CMacro::Exec）
    @discardableResult
    static func execute(_ call: MacroCall, view: EditorTextView) -> Bool {
        handleCommand(call.code, call.args.map(\.text), view: view)
    }

    /// 命令を実行する。args は原版の Argument[]（数値も文字列）。false はマクロの中断（引数のエラー）
    @discardableResult
    static func handleCommand(_ code: Int, _ args: [String], view: EditorTextView) -> Bool {
        func arg(_ i: Int) -> String? { i < args.count ? args[i] : nil }
        func int(_ i: Int, _ def: Int = 0) -> Int { arg(i).map(wtoi) ?? def }
        func error(_ message: String) -> Bool {
            showError(errorTitle, message)
            return false
        }
        // 第 58 步：ビューモードでは書き換えの機能は何もしない（原版 CMacro::HandleCommand → HandleCommand → IsFuncEnable）
        if view.isModificationForbidden(code) { return true }
        // 第 8 次全面测试（A4）：印刷プレビュー中は、原版の CViewCommander::HandleCommand を通る命令は受け付けない（ErrorBeep）
        if view.isPrintPreview && !CommandTable.acceptedInPrintPreview.contains(code) && !commandsOutsideHandleCommand.contains(code) {
            NSSound.beep()
            return true
        }
        view.stopMouseSelecting(for: code)	// 第 9 次全面测试（D80）

        switch code {
        case Code.wchar, Code.imeChar, Code.ctrlCode:
            guard let a = arg(0) else {
                return error(L10n.tr("挿入すべき文字コードが指定されていません．", comment: "STR_ERR_DLGMACRO03"))
            }
            view.macroInsertCharacter(wtoi(a), code: code)
        case Code.chgmodEol:
            guard let a = arg(0) else {
                return error(L10n.tr("入力改行コードが指定されていません．", comment: "STR_ERR_DLGMACRO03_1"))
            }
            // マクロ引数値 → EOL（原版：1 CRLF、3 LF、4 CR、5 NEL、6 LS、7 PS。それ以外は何もしない）
            // 第 65 步：原版はマクロの F_CHGMOD_EOL を直接 Command_CHGMOD_EOL に渡す（NEL・LS・PS も「改行コードNEL,LS,PSを有効にする」に関係なく設定できる）
            let eolCommands = [1: 31081, 3: 31082, 4: 31083, 5: 31084, 6: 31086, 7: 31085]
            if let eolCode = eolCommands[wtoi(a)] { _ = view.document.execute(eolCode) }
        case Code.insText, Code.addTail, Code.insBoxText:
            guard let text = arg(0) else {
                return error(L10n.tr("引数(文字列)が指定されていません．", comment: "STR_ERR_DLGMACRO04"))
            }
            switch code {
            case Code.insText: view.macroInsertText(text, recordEmpty: true)
            case Code.addTail: view.macroAddTail(text)
            default: view.insertBoxText(text)	// 第 65 步：矩形テキスト挿入（原版 Command_INSBOXTEXT）
            }
        case Code.traceOut:
            // 第 63 步：マクロ用アウトプットウインドウに出力（原版 F_TRACEOUT：引数がないと STR_ERR_DLGMACRO07）
            guard let text = arg(0) else { return error(EditorCore.resourceString(34487)) }
            view.traceOut(text, flags: int(1))
        case Code.diff:
            // 第 63 步：DIFF差分表示（原版 F_DIFF：引数がないと STR_ERR_DLGMACRO07）
            guard let file = arg(0) else { return error(EditorCore.resourceString(34487)) }
            view.macroDiff(file: file, flags: int(1))
        case Code.grep, Code.grepReplace:
            // 第 63 步：Grep・GrepReplace（原版 CMacro::HandleCommand の F_GREP・F_GREP_REPLACE）
            guard let key = arg(0) else { return error(EditorCore.resourceString(34491)) }	// STR_ERR_DLGMACRO11
            var index = 0
            if code == Code.grepReplace {
                if key.isEmpty { return error(EditorCore.resourceString(34491)) }
                index = 1
                if arg(1) == nil { return error(EditorCore.resourceString(34997)) }	// STR_ERR_DLGMACRO17
            }
            guard let file = arg(index + 1) else { return error(EditorCore.resourceString(34492)) }	// STR_ERR_DLGMACRO12
            guard let folder = arg(index + 2) else { return error(EditorCore.resourceString(34493)) }	// STR_ERR_DLGMACRO13
            let flag = arg(index + 3).map(wtoi) ?? 5
            let charSet = args.count >= index + 5 ? wtoi(args[index + 4]) : nil
            view.macroGrep(key: key, replacement: code == Code.grepReplace ? arg(1) : nil, file: file, folder: folder,
                           flag: flag, charSet: charSet)
        case Code.chgCharset:
            // 文字コードセット指定：引数がないか CODE_NONE（-1）ならダイアログ
            let charset = arg(0).flatMap { $0.isEmpty ? nil : wtoi($0) } ?? -1
            if charset == -1 || charset == Int(ECEncodingAutoDetect) {	// 原版 Command_CHG_CHARSET：自動選択もダイアログ
                _ = CommandTable.perform(code, from: view)
            } else {
                view.document.setEncoding(EditorEncoding(charset), bom: int(1) != 0)
                view.window?.windowController?.synchronizeWindowTitleWithDocumentName()
            }
        case Code.jump:
            guard let a = arg(0) else {
                return error(L10n.tr("ジャンプ先行番号が指定されていません．", comment: "STR_ERR_DLGMACRO05"))
            }
            let flag = int(1, 1)	// 省略時 1（改行単位）
            let settings = EditorCore.searchSettings
            settings.jumpLineNumIsCRLF = flag & 0x01 != 0	// 原版 m_bLineNumIsCRLF_ForJump
            EditorCore.searchSettings = settings
            view.jumpCommand(EditorJumpOptions(lineNumber: wtoi(a), lineNumIsCRLF: flag & 0x01 != 0,
                                               plsql: flag & 0x02 != 0, plsqlBlockFirstLine: JumpDialogController.plsqlState(of: view.window).firstLine))
        case Code.bookmarkPattern, Code.searchNext, Code.searchPrev:
            if code == Code.bookmarkPattern && arg(0) == nil {
                return error(L10n.tr("マーク行のパターンが指定されていません．", comment: "STR_ERR_DLGMACRO06"))
            }
            macroSearch(code, key: arg(0) ?? "", flag: int(1), view: view)
        case Code.replace, Code.replaceAll:
            guard let key = arg(0), !key.isEmpty else {
                return error(L10n.tr("置換元パターンが指定されていません．", comment: "STR_ERR_DLGMACRO09"))
            }
            guard let replacement = arg(1) else {
                return error(L10n.tr("置換先パターンが指定されていません．", comment: "STR_ERR_DLGMACRO10"))
            }
            macroReplace(code, key: key, replacement: replacement, flag: int(2), view: view)
        case Code.moveCursor, Code.moveCursorLayout:
            guard let l = arg(0), let c = arg(1), let o = arg(2) else {
                return error(L10n.tr("数値を指定してください．", comment: "STR_ERR_DLGMACRO16"))
            }
            view.macroMoveCursor(line: wtoi(l) - 1, column: wtoi(c) - 1, option: wtoi(o), layout: code == Code.moveCursorLayout)
        case Code.messageBox, Code.errorMsg, Code.warnMsg, Code.infoMsg, Code.okCancelBox, Code.yesNoBox:
            guard let message = arg(0) else { break }
            var values: [MacroValue] = [.string(message)]
            if code == Code.messageBox { values.append(.int(int(1))) }
            return handleFunction(code, values, view: view) != nil
        case Code.macroSleep, Code.setDrawSwitch:
            return handleFunction(code, [.int(int(0))], view: view) != nil
        case Code.chgTabWidth, Code.chgWrapColumn:
            // 原版：一つ目の引数を数値にして HandleFunction（第 66 步：ChangeTabWidth も）
            _ = handleFunction(code, [.int(int(0))], view: view)
        case Code.statusMsg:
            guard let message = arg(0) else {
                return error(L10n.tr("引数(文字列)が指定されていません．", comment: "STR_ERR_DLGMACRO07"))
            }
            // 0：ステータスバー、1：ステータスバーがなければメッセージボックス、2：ステータスバーの 2 つ目。Mac 版はどれも編集画面の左下
            view.sendStatusMessage(message)
        case Code.msgBeep:
            if int(0) != -1 { NSSound.beep() }
        case Code.clipboardEmpty:
            view.pasteboard.clearContents()
        case Code.setViewTop:
            guard let a = arg(0), let first = a.unicodeScalars.first, ("0"..."9").contains(first) else { return false }
            view.scrollRow(toTop: max(0, wtoi(a) - 1))
        case Code.setViewLeft:
            guard let a = arg(0), let first = a.unicodeScalars.first, ("0"..."9").contains(first) else { return false }
            let x = CGFloat(max(0, wtoi(a) - 1)) * view.charWidth
            view.scroll(NSPoint(x: x, y: view.visibleRect.minY))
        // 第 65 步：取り消しのまとまり（原版 COpeBlk の参照カウント = Mac 版の beginEdit の深さ）
        case Code.addRefUndoBuffer:
            view.document.beginEdit()
        case Code.setUndoBuffer:
            if 0 < view.document.editDepth { view.document.endEdit() }
        case Code.commitUndoBuffer:
            commitOpenEdit(view.document)
        case Code.appendUndoBufferCursor:
            view.document.beginEdit()
            view.document.appendMoveCaret(view.caret)
            view.document.endEdit()
        case Code.setQuoteString:
            // 共通設定: 引用符の設定（原版 Command_SET_QUOTESTRING）
            guard let quote = arg(0) else {
                return error(L10n.tr("引数(文字列)が指定されていません．", comment: "STR_ERR_DLGMACRO04"))
            }
            Ini.common.set("szInyouKigou", quote)
        case Code.textWrapMethod:
            // テキストの折り返し方法：0 折り返さない、1 指定桁、2 右端（原版 WRAP_NO_TEXT_WRAP 等）
            let commands = [0: 31141, 1: 31142, 2: 31143]
            if let c = commands[int(0)] { _ = CommandTable.perform(c, from: view) }
        case Code.changeType:
            // タイプ別設定一時適用（原版 Command_CHANGETYPE：引数は番号 + 1。0 は今のタイプ）
            let n = int(0)
            let index = n == 0 ? view.document.typeIndex : n - 1
            // 第 91 步：選択・選択のロック・キャレット・表示の先頭は保つ（原版 OnChangeType → OnChangeSetting の SavePhysPosOfAllView）
            if index >= 0 && index < EditorCore.typeSettings.count && view.changeLayout({
                guard view.document.changeTypeTemporarily(index) else { return false }
                view.typeSettingsReloaded(keepSelection: true)
                return true
            }) {
                view.refreshOutline()
                MacroCommands.runAuto("nMacroOnTypeChanged", view: view)	// 原版 CEditDoc::OnChangeType
            }
        case 30210, 30211:	// F_UNDO、F_REDO
            undoRedo(code, view: view)
        case Code.execExtMacro:
            // 名前を指定してマクロ実行（引数：ファイル名かコード、言語の拡張子）。引数がなければパネル
            if let path = arg(0) { view.execExternalMacro(path: path, type: arg(1)) } else { _ = CommandTable.perform(code, from: view) }
        case Code.recKeyMacro, Code.saveKeyMacro, Code.loadKeyMacro, Code.execKeyMacro:
            _ = CommandTable.perform(code, from: view)
        // ----- 第 55 步（MacroFileCommands.swift） -----
        case Code.fileSaveAs:
            guard let path = arg(0), !path.isEmpty else {
                return error(L10n.tr("保存ファイル名が指定されていません．", comment: "STR_ERR_DLGMACRO15"))
            }
            // 改行コード：0 変換しない、1 CRLF、2 LF、3 CR（原版 HandleCommand の F_FILESAVEAS）
            let eols: [Int: EditorEol] = [1: .crlf, 2: .lf, 3: .cr]
            view.macroFileSaveAs(path, charset: arg(1).map(wtoi) ?? -1, eol: eols[int(2)] ?? EditorEol.none)
        case Code.putFile, Code.insFile:
            guard let path = arg(0) else {
                return error(L10n.tr("ファイル名が指定されていません．", comment: "STR_ERR_DLGMACRO08"))
            }
            if code == Code.putFile {
                view.macroPutFile(path, charset: int(1), option: int(2))
            } else {
                view.macroInsertFile(path, charset: int(1))
            }
        case Code.fileOpen2:
            guard let path = arg(0) else {
                return error(L10n.tr("読み込みファイル名が指定されていません．", comment: "STR_ERR_DLGMACRO14"))
            }
            // 文字コード（省略時 CODE_AUTODETECT）、ビューモード、既定のファイル名（ファイル名が空のときのダイアログだけで使う）。
            // 第 65 步：今の窓口が無題で未変更なら同じ窓口に読み、マクロはその文書で続く（原版 CDocFileOperation::FileLoad の IsAcceptLoad）
            let charset = int(1, Int(ECEncodingAutoDetect)), viewMode = int(2) != 0
            if let document = view.sakuraDocument, document.isAcceptLoad,
               !path.isEmpty, FileManager.default.isReadableFile(atPath: path) {
                document.macroLoad(URL(fileURLWithPath: path), charset: charset, viewMode: viewMode)
            } else {
                openFile(path, charset, viewMode, arg(3) ?? "")
            }
        case Code.setFontSize:
            view.macroSetFontSize(int(0), shift: int(1), mode: int(2))
        case Code.selectCountMode:
            view.setSelectCountMode(int(0))
        case Code.topMost:
            // 常に手前に表示（WindowTopMost(n)：0 切り替え、1 する、2 解除。原版：引数がないときは何もしない）
            if arg(0) != nil { (view.window?.windowController as? EditorWindowController)?.setTopMost(int(0)) }
        case Code.chgInsSpace:
            return handleFunction(code, [.int(int(0))], view: view) != nil
        case Code.outline:
            // 第 95 步：アウトライン解析（Outline(n)。原版 Command_FUNCLIST( lparam1 )：0 SHOW_NORMAL、2 SHOW_TOGGLE、
            // 1 SHOW_RELOAD。そのほかの値も、開いている同じ種別を再解析する）
            view.outlineCommand(action: MacroHost.outlineAction(int(0)), type: .default, deferFloatingClose: true)
        case Code.outlineToggle:
            view.outlineCommand(action: .toggle, type: .default, deferFloatingClose: true)	// 原版：引数は使わない
        case 30385...30392:
            // 第 97 步：ホイールのコマンドの引数 zDelta（原版 Command_WHEELUP( lparam1 ) 等。0 は 120）
            view.wheelCommand(code, zDelta: int(0))
        case Code.goLineTop, Code.goLineTopSel:
            // 第 66 步：引数（原版 Command_GOLINETOP の lparam：1 行頭だけ、4 選択して、8 改行単位）
            view.macroGoLineTop(lparam: int(0), select: code == Code.goLineTopSel)
        case Code.goLineEnd, Code.goLineEndSel:
            view.macroGoLineEnd(lparam: int(0), select: code == Code.goLineEndSel)
        case 30511...30516, 30520, 30521, 30530, 30532, 30533, 30540...30543, 30550, 30551:
            // (矩形選択) の移動：最後の引数は選択のロック（原版 Sub_BoxSelectLock：0 共通設定、1 する＝省略時、2 しない）
            let hasNumber = (30530...30543).contains(code), lock = int(hasNumber ? 1 : 0, 1)
            if !view.isBoxSelection { view.beginBoxSelection(lock: lock == 0 ? view.document.editSettings.boxSelectLock : lock == 1) }
            if hasNumber && code < 30540 && int(0) != 0 {	// 行頭・行末の種類（GoLineTop・GoLineEnd と同じ）
                if code == 30533 { view.macroGoLineEnd(lparam: int(0), select: true) } else { view.macroGoLineTop(lparam: int(0) | (code == 30530 ? 8 : 0), select: true) }
                break
            }
            view.macroPageRows = hasNumber ? int(0) : 0
            defer { view.macroPageRows = 0 }
            _ = CommandTable.perform(code, from: view)
        case 30340...30343, 30440...30443:	// 半ページ・１ページの移動の行数
            view.macroPageRows = int(0)
            defer { view.macroPageRows = 0 }
            _ = CommandTable.perform(code, from: view)
        case 30104:	// F_FILESAVEAS_DIALOG
            view.sakuraDocument?.saveAsDefaults = arg(0).map { ($0, arg(1).map(wtoi) ?? -1, int(2)) }
            _ = CommandTable.perform(code, from: view)
        default:
            // 引数が一つ目だけの命令・引数なしの命令（原版：HandleCommand( Index, true, 0 or Argument[0] )）
            _ = CommandTable.perform(code, from: view, argument: arg(0))
        }
        return true
    }

    /// 第 95 步：マクロの Outline(n) の引数（原版 SHOW_NORMAL 0、SHOW_RELOAD 1、SHOW_TOGGLE 2。
    /// Command_FUNCLIST の switch は NORMAL・TOGGLE だけで、ほかの値は再解析になる）
    static func outlineAction(_ n: Int) -> EditorTextView.OutlineAction {
        switch n {
        case 0: return .normal
        case 2: return .toggle
        default: return .reload
        }
    }

    /// 次を検索・前を検索・該当行マーク（原版 HandleCommand の F_SEARCH_NEXT 等）
    private static func macroSearch(_ code: Int, key: String, flag: Int, view: EditorTextView) {
        var options: EditorSearchOptions = []
        if flag & 0x01 != 0 { options.insert(.wholeWord) }
        if flag & 0x02 != 0 { options.insert(.matchCase) }
        if flag & 0x04 != 0 { options.insert(.regularExpression) }
        var addHistory = flag & 0x800 == 0
        let backup = flag & 0x1000 != 0
        let savedSettings = EditorCore.searchSettings
        let savedState = view.searchState
        if backup { addHistory = false }
        if !key.isEmpty {
            if options.contains(.regularExpression) && !EditorTextView.checkRegexpSyntax(key, options: options) { return }
            if (key as NSString).length < 260 && addHistory {
                EditorCore.addSearchKey(key)
                let s = EditorCore.searchSettings
                s.options = options
                EditorCore.searchSettings = s
            }
            view.searchState.key = key
            view.searchState.options = options
            view.searchState.updated = true
            view.searchState.sequence = EditorCore.searchKeySequence
        }
        let s = EditorCore.searchSettings
        s.notifyNotFound = flag & 0x08 != 0
        s.autoCloseFind = flag & 0x10 != 0
        s.searchAll = flag & 0x20 != 0
        EditorCore.searchSettings = s
        switch code {
        case Code.searchNext: view.searchNextCommand()
        case Code.searchPrev: view.searchPrevCommand()
        default: view.bookmarkPattern(nil)
        }
        if backup {
            EditorCore.searchSettings = savedSettings
            // 第 89 步：原版が戻すのは検索文字列・条件・マーク・履歴の番号だけ。幅 0 の一致の位置（原版は幅 0 の選択）・検索開始位置は戻さない
            // （戻すと次の検索が同じ幅 0 の一致から進まない）
            let after = view.searchState
            view.searchState = savedState
            view.searchState.zeroMatch = after.zeroMatch
            view.searchState.startPosition = after.startPosition
            view.searchState.registerStart = after.registerStart
            view.needsDisplay = true
        }
    }

    /// 置換・すべて置換（原版 HandleCommand の F_REPLACE、F_REPLACE_ALL）
    private static func macroReplace(_ code: Int, key: String, replacement: String, flag: Int, view: EditorTextView) {
        var options: EditorSearchOptions = []
        if flag & 0x01 != 0 { options.insert(.wholeWord) }
        if flag & 0x02 != 0 { options.insert(.matchCase) }
        if flag & 0x04 != 0 { options.insert(.regularExpression) }
        var addHistory = flag & 0x800 == 0
        let backup = flag & 0x1000 != 0
        let savedSettings = EditorCore.searchSettings
        let savedState = view.searchState
        if backup { addHistory = false }
        if options.contains(.regularExpression) && !EditorTextView.checkRegexpSyntax(key, options: options) { return }
        if (key as NSString).length < 260 && addHistory {
            EditorCore.addSearchKey(key)
            let s = EditorCore.searchSettings
            s.options = options
            EditorCore.searchSettings = s
        }
        view.searchState.key = key
        view.searchState.options = options
        view.searchState.updated = true
        view.searchState.sequence = EditorCore.searchKeySequence
        if (replacement as NSString).length < 260 && addHistory { EditorCore.addReplaceKey(replacement) }
        let s = EditorCore.searchSettings
        s.notifyNotFound = flag & 0x08 != 0
        s.autoCloseFind = flag & 0x10 != 0
        s.searchAll = flag & 0x20 != 0
        let consecutiveAll = flag & 0x400 != 0
        let selectedArea = code == Code.replaceAll && flag & 0x80 != 0	// 置換する時は選べない
        if addHistory {
            s.consecutiveAll = consecutiveAll
            s.selectedArea = selectedArea
        }
        EditorCore.searchSettings = s
        let replaceOptions = EditorReplaceOptions(search: options, target: EditorReplaceTarget(rawValue: (flag >> 8) & 0x03) ?? .selection,
                                                  paste: flag & 0x40 != 0, searchAll: flag & 0x20 != 0,
                                                  consecutiveAll: consecutiveAll, selectedArea: selectedArea)
        if code == Code.replace {
            view.replaceCommand(replacement, options: replaceOptions)
        } else {
            _ = view.replaceAllCommand(replacement, options: replaceOptions)
        }
        if backup {
            EditorCore.searchSettings = savedSettings
            // 第 89 步：原版が戻すのは検索文字列・条件・マーク・履歴の番号だけ。幅 0 の一致の位置（原版は幅 0 の選択）・検索開始位置は戻さない
            // （戻すと次の検索が同じ幅 0 の一致から進まない）
            let after = view.searchState
            view.searchState = savedState
            view.searchState.zeroMatch = after.zeroMatch
            view.searchState.startPosition = after.startPosition
            view.searchState.registerStart = after.registerStart
            view.needsDisplay = true
        }
    }

    // MARK: - 関数（原版 CMacro::HandleFunction）

    /// 値を返す関数。失敗（引数が足りない・変換できない・Mac 版にない関数）は nil
    static func handleFunction(_ code: Int, _ args: [MacroValue], view: EditorTextView) -> MacroValue? {
        func int(_ i: Int) -> Int? { i < args.count ? args[i].intValue : nil }
        func str(_ i: Int) -> String? { i < args.count ? args[i].text : nil }
        let document = view.document

        switch code {
        case Code.getFilename:
            return .string(document.path)
        case Code.getSaveFilename:
            return .string(MacroCommands.saveFilePath ?? document.path)	// 保存前の自動実行マクロでは保存先
        case Code.getSelected:
            return .string(view.macroSelectedText)
        case Code.expandParameter:
            guard args.count == 1, let source = str(0) else { return nil }
            return .string(document.expandParameter(source, view: view.expandParameterView(for: source)))
        case Code.getLineStr:
            guard args.count == 1, let n = int(0), n > -1 else { return nil }
            let line = n == 0 ? view.caret.line : n - 1
            guard line < document.lineCount else { return .string("") }
            return .string(document.line(at: line, withEol: true))
        case Code.getLineCount:
            guard args.count == 1, int(0) == 0 else { return nil }
            return .int(document.lineCount)
        case Code.isTextSelected:
            return .int(view.macroIsTextSelected)
        case Code.getSelLineFrom, Code.getSelColumnFrom, Code.getSelLineTo, Code.getSelColumnTo:
            // 第 70 步（差異表 14）：選択がなければ 0（原版 m_sSelect は無効で -1 + 1）
            if view.macroIsTextSelected == 0 { return .int(0) }
            let sel = view.macroLayoutSelection
            switch code {
            case Code.getSelLineFrom: return .int(sel.from.line + 1)
            case Code.getSelColumnFrom: return .int(sel.from.x + 1)
            case Code.getSelLineTo: return .int(sel.to.line + 1)
            default: return .int(sel.to.x + 1)
            }
        case Code.isInsMode:
            return .int(document.insertMode ? 1 : 0)
        case Code.getCharCode:
            return .int(document.encoding)
        case Code.getLineCode:
            // 原版：0 CRLF、1 CR、2 LF、3 NEL、4 LS、5 PS
            let map: [EditorEol: Int] = [.crlf: 0, .cr: 1, .lf: 2, .nel: 3, .lineSeparator: 4, .paragraphSeparator: 5]
            return .int(map[document.newLineEol] ?? 0)
        case Code.isPossibleUndo:
            // マクロの中の編集は開いているまとまりにある（Undo はまとまりを閉じてから取り消す）。原版は命令ごとに取り消せる
            return .int(document.canUndo || document.hasOpenEdit ? 1 : 0)
        case Code.isPossibleRedo:
            // まとまりに編集があれば、閉じたときにやり直しの履歴は消える（原版は編集した時点で消える）
            return .int(document.canRedo && !document.hasOpenEdit ? 1 : 0)
        case Code.compareVersion:
            guard args.count == 2, let a = str(0), let b = str(1) else { return nil }
            return .int(MacroCore.compareVersion(a, b))
        case Code.messageBox, Code.errorMsg, Code.warnMsg, Code.infoMsg, Code.okCancelBox, Code.yesNoBox:
            guard let message = str(0) else { return nil }
            var type = 0
            switch code {
            case Code.messageBox:
                if args.count >= 2 { guard let t = int(1) else { return nil }; type = t }
            case Code.errorMsg: type = 0x10
            case Code.warnMsg: type = 0x30
            case Code.infoMsg: type = 0x40
            case Code.okCancelBox: type = 0x01 | 0x20
            default: type = 0x04 | 0x20
            }
            return .int(messageBox(message, type))
        case Code.createMenu:
            // 第 62 步：メニュー作成（CustomMenus.swift の MacroMenu）
            guard args.count >= 2, let type = int(0), let text = str(1) else { return nil }
            return .int(MacroMenu.run(text, pointType: type, view: view))
        case Code.inputBox:
            guard let message = str(0) else { return nil }
            let defaultValue = args.count >= 2 ? (str(1) ?? "") : ""
            var maxLength = 260
            if args.count >= 3 { guard let n = int(2) else { return nil }; if n > 0 { maxLength = n } }
            return .string(inputBox(message, defaultValue, maxLength) ?? "")
        case Code.getClipboard:
            if args.count >= 1, int(0) == nil { return nil }
            return .string(view.clipboardText ?? "")
        case Code.setClipboard:
            var option = 0
            if args.count >= 1 { guard let n = int(0) else { return nil }; option = n }
            let value = args.count >= 2 ? (str(1) ?? "") : ""
            return .int(view.macroSetClipboard(value, column: option & 0x01 != 0, line: option & 0x02 != 0) ? 1 : 0)
        case Code.isIncludeClipboardFormat:
            guard let name = str(0) else { return nil }
            return .int(view.macroIsIncludeClipboardFormat(name) ? 1 : 0)
        case Code.getClipboardByFormat:
            // 原版：引数 2 つ以上（形式、モード、終端モード。終端モードの既定は -1）
            guard args.count >= 2, let name = str(0), let mode = int(1) else { return nil }
            var endMode = -1
            if args.count >= 3 { guard let n = int(2) else { return nil }; endMode = n }
            return .string(view.macroGetClipboardByFormat(name, mode: mode, endMode: endMode))
        case Code.setClipboardByFormat:
            // 原版：引数 3 つ以上（文字列、形式、モード、終端モード）。原版は引数 3 つでも 4 つ目を読む（不具合）ので、
            // Mac 版は終端モードの既定 -1 にする
            guard args.count >= 3, let text = str(0), let name = str(1), let mode = int(2) else { return nil }
            var endMode = -1
            if args.count >= 4 { guard let n = int(3) else { return nil }; endMode = n }
            return .int(view.macroSetClipboardByFormat(text, name: name, mode: mode, endMode: endMode) ? 1 : 0)
        case Code.layoutToLogicLineNum:
            guard let n = int(0) else { return nil }
            let line = n - 1
            if line == document.layoutLineCount { return .int(document.lineCount + 1) }
            guard line >= 0, line < document.layoutLineCount else { return nil }
            return .int(document.logicPosition(of: EditorLayoutPosition(line: line, x: 0)).line + 1)
        case Code.lineColumnToIndex:
            // 第 66 步：桁は原版と同じくレイアウトの内部単位（原版 LayoutToLogic の X + 1）
            guard args.count >= 2, let l = int(0), let c = int(1), l - 1 >= 0 else { return nil }
            return .int(document.logicPosition(of: EditorLayoutPosition(line: l - 1, x: c - 1)).column + 1)
        case Code.logicToLayoutLineNum, Code.lineIndexToColumn:
            guard args.count >= 2, let l = int(0), let c = int(1), l - 1 >= 0 else { return nil }
            let p = document.layoutPosition(of: EditorPosition(line: l - 1, column: c - 1))
            return .int((code == Code.logicToLayoutLineNum ? p.line : p.x) + 1)
        case Code.getCookie:
            guard args.count >= 2 else { return nil }
            return .string(document.cookie(scope: args[0].text, name: args[1].text))
        case Code.getCookieDefault:
            guard args.count >= 3 else { return nil }
            return .string(document.cookie(scope: args[0].text, name: args[1].text, defaultValue: args[2].text))
        case Code.setCookie:
            guard args.count >= 3 else { return nil }
            return .int(document.setCookie(scope: args[0].text, name: args[1].text, value: args[2].text))
        case Code.deleteCookie:
            guard args.count >= 2 else { return nil }
            return .int(document.deleteCookie(scope: args[0].text, name: args[1].text))
        case Code.getCookieNames:
            guard args.count >= 1 else { return nil }
            return .string(document.cookieNames(scope: args[0].text))
        case Code.setDrawSwitch:
            guard args.count >= 1, let n = int(0) else { return nil }
            let old = view.macroDrawSwitch
            view.macroDrawSwitch = n != 0
            return .int(old ? 1 : 0)
        case Code.getDrawSwitch:
            return .int(view.macroDrawSwitch ? 1 : 0)
        case Code.chgTabWidth:
            // 第 66 步：タブサイズを取得、設定する（原版 F_CHGTABWIDTH：今の TAB 幅を返し、0 より大きく違えば一時的に変える）
            guard args.count == 1, let n = int(0) else { return nil }
            // 第 91 步：キャレット・選択・表示の先頭は論理の位置で保つ（原版 ChangeLayoutParam）
            var old = 0
            view.changeLayout {
                old = document.changeTabWidth(n)
                return old != n && n > 0
            }
            return .int(old)
        case Code.chgWrapColumn:
            // 折り返し桁を取得、設定する（原版：MINLINEKETAS 10 ～ MAXLINEKETAS 10240 なら指定桁で折り返す）
            guard args.count == 1, let n = int(0) else { return nil }
            // 第 91 步：今の折り返し桁は「折り返さない」なら 10240（原版 GetMaxLineKetas＝MAXLINEKETAS）
            let settings = document.viewSettings
            let current = settings.wrapMethod == .none ? 10240 : settings.wrapColumns
            if (10...10240).contains(n) {
                view.changeLayout(progress: true) { document.setWrap(.settingWidth, columns: n) }	// 第 91 步：位置を保つ
                view.preferredX = nil	// 同じ桁でも（原版は ChangeLayoutParam を呼び、m_nCaretPosX_Prev をキャレットの桁にする）
            }
            return .int(current)
        case Code.fileOpenDialog, Code.fileSaveDialog:
            let initial = args.count >= 1 ? (str(0) ?? "") : ""
            if (initial as NSString).length >= 260 { return nil }
            return .string(fileDialog(code == Code.fileSaveDialog, initial) ?? "")
        case Code.folderDialog:
            let message = args.count >= 1 ? (str(0) ?? "") : ""
            let initial = args.count >= 2 ? (str(1) ?? "") : ""
            if (initial as NSString).length >= 260 { return nil }
            return .string(CommonSettingsPages.chooseFolder(message, initial) ?? "")
        case Code.isShownStatus:
            return .int(view.statusBarView != nil ? 1 : 0)	// ステータスバーを表示しているか（第 38 步）
        case Code.isTextSelectingLock:
            return .int(view.selectingLock ? (view.isBoxSelection ? 2 : 1) : 0)
        case Code.getViewLines:
            return .int(view.viewRowCount)
        case Code.getViewColumns:
            return .int(view.viewColumnCount)
        case Code.getViewTop:
            return .int(view.topVisibleRow + 1)
        // ----- 第 55 步 -----
        case Code.isCurTypeExt:
            guard args.count == 1, let ext = str(0) else { return nil }
            return .int(document.typeIndex == EditorCore.typeIndex(ofExtension: ext) ? 1 : 0)
        case Code.isSameTypeExt:
            guard args.count == 2, let ext1 = str(0), let ext2 = str(1) else { return nil }
            return .int(EditorCore.typeIndex(ofExtension: ext1) == EditorCore.typeIndex(ofExtension: ext2) ? 1 : 0)
        case Code.getStrWidth, Code.getStrLayoutLength:
            guard args.count >= 1, let text = str(0) else { return nil }
            var start = 1
            if args.count >= 2 { guard let n = int(1) else { return nil }; start = n }
            return .int(code == Code.getStrWidth ? document.strWidth(text, startColumn: start)
                                                 : document.strLayoutLength(text, startColumn: start))
        case Code.getDefaultCharLength:
            return .int(view.layoutUnit)	// 原版 GetLayoutXDefault：半角一文字の排版の幅
        case Code.getLineAttribute:
            guard args.count >= 2, let n = int(0), let type = int(1), n >= 0 else { return nil }
            var value = 0
            guard document.lineAttribute(n == 0 ? view.caret.line : n - 1, type: type, value: &value) else { return nil }
            return .int(value)
        case Code.chgInsSpace:
            // SPACEの挿入を取得、設定する（0 しない、1 する、ほかは取得だけ）
            guard args.count == 1, let n = int(0) else { return nil }
            let old = document.insertSpace
            if n == 0 { document.insertSpace = false } else if n == 1 { document.insertSpace = true }
            return .int(old ? 1 : 0)
        case Code.macroSleep:
            guard args.count == 1, let ms = int(0), ms >= 0 else { return nil }
            Thread.sleep(forTimeInterval: Double(ms) / 1000)
            return .int(0)
        default:
            return nil
        }
    }

    // MARK: - キーマクロへの記録（原版 CMacro::AddLParam）

    /// 記録する一行の引数。lParam は原版の HandleCommand の lparam1（文字コード等）。
    /// 検索・置換・ジャンプは原版と同じく画面・ダイアログの今の値を記録する（replace はダイアログの置換後文字列と置換の条件）
    static func recordedArgs(_ code: Int, view: EditorTextView, lParam: Int = 0, text: String? = nil,
                             replace: (text: String, options: EditorReplaceOptions)? = nil,
                             jump: EditorJumpOptions? = nil) -> [MacroArg] {
        let boxLockOption = view.document.editSettings.boxSelectLock ? 0x01 : 0x02
        switch code {
        case 30511, 30512, 30513, 30514, 30515, 30516, 30520, 30521, 30550, 30551:
            // F_UP_BOX 等：オプション（0 なら共通設定の「矩形選択移動で選択をロックする」）
            return [.int(lParam == 0 ? boxLockOption : lParam)]
        case 30530, 30532, 30533, 30540, 30541, 30542, 30543:
            // F_GOLINETOP_BOX、F_HalfPageUp_BOX 等：一つ目は数値（ページ系は行数）、二つ目がオプション
            var first = lParam
            if lParam == 0 && (code == 30540 || code == 30541) { first = view.viewRowCount / 2 }
            if lParam == 0 && (code == 30542 || code == 30543) { first = view.viewRowCount - 1 }
            return [.int(first), .int(boxLockOption)]
        case Code.insText, 30102, Code.execExtMacro:	// F_INSTEXT_W、F_FILEOPEN、F_EXECEXTMACRO
            return [.string(text ?? "")]
        case Code.jump:
            let options = jump ?? EditorJumpOptions(lineNumber: 0, lineNumIsCRLF: EditorCore.searchSettings.jumpLineNumIsCRLF,
                                                    plsql: JumpDialogController.plsqlState(of: view.window).on, plsqlBlockFirstLine: 1)
            return [.int(options.lineNumber), .int((options.lineNumIsCRLF ? 0x01 : 0) | (options.plsql ? 0x02 : 0))]
        case Code.bookmarkPattern, Code.searchNext, Code.searchPrev:
            return [.string(view.searchState.key), .int(searchFlags(view.searchState.options))]
        case Code.replace, Code.replaceAll:
            let r = replace ?? (text: "", options: EditorReplaceOptions(search: view.searchState.options, target: .selection, paste: false,
                                                                         searchAll: false, consecutiveAll: false, selectedArea: false))
            let s = EditorCore.searchSettings
            var flag = searchFlags(view.searchState.options)
            if r.options.paste { flag |= 0x40 }
            if s.selectedArea { flag |= 0x80 }
            flag |= r.options.target.rawValue << 8
            if s.consecutiveAll { flag |= 0x400 }
            return [.string(view.searchState.key), .string(r.text), .int(flag)]
        case Code.chgmodEol:
            let map: [EditorEol: Int] = [.crlf: 1, .lf: 3, .cr: 4, .nel: 5, .lineSeparator: 6, .paragraphSeparator: 7]
            return [.int(map[EditorEol(rawValue: lParam) ?? .none] ?? 0)]
        case 30340, 30341, 30440, 30441:	// F_HalfPageUp・Down（_Sel）
            return [.int(lParam == 0 ? view.viewRowCount / 2 : lParam)]
        case 30342, 30343, 30442, 30443:	// F_1PageUp・Down（_Sel）
            return [.int(lParam == 0 ? view.viewRowCount - 1 : lParam)]
        default:
            return [.int(lParam)]	// 標準も数値を一つ（F_WCHAR の文字コード等）
        }
    }

    /// 検索の条件 → マクロの引数のフラグ
    private static func searchFlags(_ options: EditorSearchOptions) -> Int {
        let s = EditorCore.searchSettings
        var flag = 0
        if options.contains(.wholeWord) { flag |= 0x01 }
        if options.contains(.matchCase) { flag |= 0x02 }
        if options.contains(.regularExpression) { flag |= 0x04 }
        if s.notifyNotFound { flag |= 0x08 }
        if s.autoCloseFind { flag |= 0x10 }
        if s.searchAll { flag |= 0x20 }
        return flag
    }

    /// _wtoi：先頭の空白・符号・数字だけ読む（数字がなければ 0）
    static func wtoi(_ s: String) -> Int {
        var result = 0
        var sign = 1
        var started = false
        for ch in s.unicodeScalars {
            if !started {
                if ch == " " || ch == "\t" || ch == "\n" || ch == "\r" { continue }
                started = true
                if ch == "-" { sign = -1; continue }
                if ch == "+" { continue }
            }
            guard let d = Int(String(ch)), ("0"..."9").contains(ch) else { break }
            result = result &* 10 &+ d
            if result > Int(Int32.max) { return sign > 0 ? Int(Int32.max) : Int(Int32.min) }
        }
        return Int(Int32(truncatingIfNeeded: result * sign))
    }
}

// MARK: - 編集画面の側（マクロ用の操作）

extension EditorTextView {
    /// 文字入力（原版 Command_WCHAR、Command_IME_CHAR）：CR・LF は改行、ほかは一文字入力。
    /// TAB もその文字（第 55 步：原版の Command_WCHAR は「SPACEの挿入」を見ない。SPACE にするのは TAB インデント F_INDENT_TAB）
    func macroInsertCharacter(_ value: Int, code: Int) {
        var value = value, code = code
        // CharIme の上位バイトが 0 なら Char と同じ（原版 Command_IME_CHAR）
        if code == MacroHost.Code.imeChar && value & 0xff00 == 0 {
            value &= 0xff
            code = MacroHost.Code.wchar
        }
        if code == MacroHost.Code.wchar && (value == 0x0D || value == 0x0A) {
            insertNewline(nil)
            return
        }
        // 第 101 步（第 100 步差異表 3）：サロゲートペアを半分ずつ 2 回で入れたら 1 字にする（原版は UTF-16 のまま文書に入り、並べば 1 字）。
        // 半分だけのときは U+FFFD（Mac 版の文字列は半分のサロゲートを持てない）
        let unit = UInt16(truncatingIfNeeded: value & 0xFFFF)
        let pending = pendingHighSurrogate
        pendingHighSurrogate = nil
        if code != MacroHost.Code.ctrlCode, UTF16.isTrailSurrogate(unit), let pending, combineSurrogate(pending, low: unit) { return }
        guard let scalar = Unicode.Scalar(UInt32(unit)) ?? Unicode.Scalar(0xFFFD) else { return }
        // CtrlCode（F_CTRL_CODE）はビューモードでも入る（原版 EIsModificationForbidden にない）
        viewModeInputAllowed = code == MacroHost.Code.ctrlCode
        controlCodeAllowed = true	// 第 8 次全面测试（C33）
        defer {
            viewModeInputAllowed = false
            controlCodeAllowed = false
        }
        let before = caret
        let canCombine = code != MacroHost.Code.ctrlCode && UTF16.isLeadSurrogate(unit) && selection == nil && boxRange == nil
            && !isearch.isActive && caretLayoutOverride.map { isBeyondLineEnd($0) } != true
        let changeCount = document.changeCount
        insertText(String(Character(scalar)), replacementRange: NSRange(location: NSNotFound, length: 0))
        if canCombine, document.changeCount != changeCount {
            pendingHighSurrogate = (unit, before, caret, document.insertMode, document.changeCount)
        }
    }

    /// 第 101 步：前半（U+FFFD で入れた 1 歩）を取り消して、サロゲートペアの 1 字を同じように入れ直し、後半の分は別の 1 歩にする
    /// （原版も Char 2 回で取り消し 2 歩。1 回取り消すと後半の分だけ戻り、ペアの字は残る：挿入は空の 1 歩、上書きは後半が上書きした文字を消す 1 歩）。
    /// 前半を入れた後に文書・キャレットが変わっていたら false（後半も U+FFFD）
    private func combineSurrogate(_ pending: (unit: UInt16, before: EditorPosition, after: EditorPosition, insertMode: Bool, changeCount: UInt),
                                  low: UInt16) -> Bool {
        guard document.changeCount == pending.changeCount, Self.same(caret, pending.after), selection == nil, boxRange == nil,
              document.insertMode == pending.insertMode, document.canUndo, document.undo() == .success else { return false }
        textChanged()
        setCaret(pending.before)
        insertText(String(utf16CodeUnits: [pending.unit, low], count: 2), replacementRange: NSRange(location: NSNotFound, length: 0))
        let at = caret
        if document.insertMode {
            document.insertEmpty(at: at)
        } else {
            // 後半が上書きで消す文字（「文字幅に合わせてスペースを詰める」も同じ）だけ消す
            document.beginEdit()
            var end = EditorPosition()
            if document.overwrite("\u{FFFD}", at: at, newCaret: &end) == .success {
                document.delete(EditorRange(from: at, to: end))
            }
            document.endEdit()
        }
        textChanged()
        setCaret(at)
        return true
    }

    /// 第 74 步：行末より右（EOF の行では行頭より右）のレイアウト位置。入れるときは空白で埋める（原版 InsertData_CEditView）
    func isBeyondLineEnd(_ o: EditorLayoutPosition) -> Bool {
        if o.line >= document.layoutLineCount { return o.line == document.layoutLineCount && o.x > 0 }
        return o.x > Int(row(o.line).xs.last ?? 0)
    }

    /// テキストを貼り付け（原版 Command_INSTEXT）：選択範囲を置き換え、カーソルは挿入した文字の後
    /// recordEmpty：InsText の空の文字列も取り消しの 1 歩（第 85 步）。InsFile の空のファイルは何もしない（原版 Command_INSFILE は行ごとに INSTEXT）
    func macroInsertText(_ text: String, recordEmpty: Bool = false) {
        collapseEmptyLayoutSelection()	// 第 8 次全面测试（C26）
        // 第 70 步（差異表 3）：矩形選択中は各行に最初の行を入れる（原版 Command_INSTEXT → Command_INDENT）
        if let box = boxRange {
            insertFirstLine(of: text, into: box)
            return
        }
        // 第 74 步（第 73 步差異表 1）：行末より右のキャレット（フリーカーソル）では空白で埋めてから入れる
        // （原版 Command_INSTEXT → InsertData_CEditView。キー入力の insertText と同じ）
        if selection == nil, let o = caretLayoutOverride, isBeyondLineEnd(o) {
            let end = document.insert(text, atLayout: o)
            textChanged()
            setCaretLayout(end)
            return
        }
        // 第 85 步：空の文字列でも取り消しの 1 歩になり、文書は変更あり（原版 InsertData_CEditView は空でも CInsertOpe を足す）
        if text.isEmpty, recordEmpty, selection == nil {
            document.insertEmpty(at: caret)
            textChanged()
            return
        }
        document.beginEdit()
        var at = caret
        if let box = boxRange {
            at = document.deleteBox(box)
        } else if let selection {
            document.delete(selection)
            at = selection.from
        }
        var end = EditorPosition()
        document.replace(EditorRange(from: at, to: at), with: text, newEnd: &end)
        document.endEdit()
        clearSelection()
        setCaret(end)
        textChanged()
    }

    /// 最後にテキストを追加（原版 Command_ADDTAIL）：ファイルの最後に移動して挿入
    func macroAddTail(_ text: String) {
        clearSelection()
        let at = document.endPosition
        setCaret(at)	// 第 70 步：原版 Command_ADDTAIL は先に Command_GOFILEEND（取り消すと文書の末尾）
        var end = EditorPosition()
        document.replace(EditorRange(from: at, to: at), with: text, newEnd: &end)
        setCaret(end)
        textChanged()
    }

    /// カーソル移動（原版 Command_MOVECURSOR・MOVECURSORLAYOUT）。option：0x01 選択、0x02 矩形選択。
    /// 第 66 步：MoveCursorLayout の桁は原版と同じくレイアウトの内部単位（半角 1 桁 = layoutUnit）。
    /// 原版はロジック位置をレイアウト位置にして（行末より右は行の幅 + 1）、そのレイアウト位置にキャレットを置く
    func macroMoveCursor(line: Int, column: Int, option: Int, layout: Bool) {
        guard line >= 0, column >= 0 else {
            NSSound.beep()	// 原版 ErrorBeep
            return
        }
        let target: EditorLayoutPosition
        if layout {
            target = EditorLayoutPosition(line: line, x: column)
        } else if line >= document.lineCount {
            target = EditorLayoutPosition(line: displayLineCount, x: 0)	// 文書より後ろは最後（GetAdjustCursorPos）
        } else if option & 0x03 == 0x01, !isBoxSelection, column > 0, document.lineLength(at: line) == 0, document.eol(ofLine: line) != .none,
                  (selectionAnchor ?? caret).line <= line {
            // 第 76 步：空行の 2 桁目以降を選択の終わりにすると、原版はロジック位置が改行の中（x > 0）になり
            // 行の命令（並べ替え・インデント等）がその空行も含める。Mac 版のキャレットは改行の中に置けないので次の行頭にする。
            // 上へ選択するとき（空行が選択の始まり）は空行の行頭のままでその行が含まれる
            target = document.layoutPosition(of: EditorPosition(line: line + 1, column: 0))
        } else {
            target = document.layoutPosition(of: EditorPosition(line: line, column: column))
        }
        let move = { self.setCaretLayout(target) }
        if option & 0x02 != 0 {
            // 矩形選択（通常選択からも矩形選択に変える。選択がなければ始める。原版 Command_BEGIN_BOXSELECT：ロックなし）
            if validBoxRange == nil { beginBoxSelection(lock: false) }
            extendBox(move)
        } else {
            moveSelecting(option & 0x01 != 0, move)	// 矩形選択中の 1 は矩形を広げる（原版）
        }
        preferredX = nil	// 原版 m_nCaretPosX_Prev = キャレットの X
    }

    /// 行頭に移動（マクロの GoLineTop(lparam)。原版 Command_GOLINETOP：1 行頭だけ、4 選択して、8 改行単位）
    func macroGoLineTop(lparam: Int, select: Bool) {
        // [EOF] だけの行では何もしない（選択もそのまま。原版は選択を変える前に return する）
        if lparam & 1 == 0, !row(caretLayout.line).isLayoutLine { return }
        // 第 80 步：矩形選択中は矩形を広げる（原版 MoveCursorSelecting）
        moveSelecting(select || lparam & 4 != 0 || selectingLock) { self.goLineTop(lineTopOnly: lparam & 1 != 0, logical: lparam & 8 != 0) }
    }

    /// 行末に移動（マクロの GoLineEnd(lparam)。原版 Command_GOLINEEND：4 選択して、8 改行単位）
    func macroGoLineEnd(lparam: Int, select: Bool) {
        moveSelecting(select || lparam & 4 != 0 || selectingLock) { self.goLineEnd(logical: lparam & 8 != 0) }
    }

    /// 第 80 步：キャレットを動かして矩形選択を広げる（矩形の終わりはキャレットのレイアウト位置）
    func extendBox(_ move: () -> Void) {
        beginBoxSelectAreaIfCleared()	// 第 83 步：原版 MoveCursorSelecting の BeginSelectArea
        extendingSelection = true
        move()
        extendingSelection = false
        changeBoxSelectionToCaret()	// 第 83 步：起点に戻ったら選択なし（原版 ChangeSelectAreaByCurrentCursor）
    }

    /// 選択範囲の文字（原版 GetSelectedDataSimple。矩形選択は行ごとに改行）
    var macroSelectedText: String {
        if let box = validBoxRange { return document.boxText(box) }	// 第 83 步：点の矩形も 1 行（原版：各行に CRLF）
        if let selection { return document.text(in: selection) }
        return ""
    }

    /// 排版の横位置（点）の半角一桁の幅（原版 GetLayoutXDefault）
    var layoutUnit: Int { max(1, document.charWidth) }

    /// 選択範囲の排版位置（原版 m_sSelect。第 66 步：桁は原版と同じくレイアウトの内部単位（半角 1 桁 = layoutUnit）。
    /// 選択の端はキャレットのレイアウト位置（行末より右・折り返しの行末のこともある）。選択がないときはカーソル位置）
    var macroLayoutSelection: (from: EditorLayoutPosition, to: EditorLayoutPosition) {
        // 第 87 步：置換の後の選択（原版 m_sSelect のまま。逆向きのこともある）
        if let r = replaceSelectionLayout, let anchor = selectionAnchor, !isBoxSelection,
           Self.same(anchor, r.anchor), Self.same(caret, r.caret) {
            return (r.from, r.to)
        }
        if boxRange != nil {
            // 第 80 步：矩形の 2 点を前後の順に（原版 m_sSelect：起点とキャレットの位置。矩形の左上・右下ではない）
            let a = EditorLayoutPosition(line: boxAnchor.row, x: Int(boxAnchor.x))
            let e = EditorLayoutPosition(line: boxEnd.row, x: Int(boxEnd.x))
            if let r = replaceBoxSelection, a.line == r.from.line, a.x == r.from.x, e.line == r.to.line, e.x == r.to.x { return (a, e) }	// 第 87 步
            return a.line < e.line || (a.line == e.line && a.x <= e.x) ? (a, e) : (e, a)
        }
        if let s = validLockSearchSelection {	// 第 89 步：ロック中の検索の後の選択（原版 m_sSelect のまま）
            return (document.layoutPosition(of: s.from), lockSearchSelectionEndLayout ?? document.layoutPosition(of: s.to))
        }
        if let end = selectAllEnd, selection != nil {	// 第 70 步：すべて選択（キャレットは選択の中）
            return (EditorLayoutPosition(line: 0, x: 0), document.layoutPosition(of: end))
        }
        if selectionAnchor != nil, !isBoxSelection, let anchor = selectionAnchorLayoutPosition {
            // 第 65 步：TAB インデント等の後の選択の終わりは文書の外のことがある（原版 1:1〜5:1）
            let c = caretLayout
            if let selection, let to = macroSelectionEndBeyondText {
                return (Self.same(selection.from, caret) ? c : anchor, to)
            }
            let anchorFirst = anchor.line < c.line || (anchor.line == c.line && anchor.x <= c.x)
            return anchorFirst ? (anchor, c) : (c, anchor)
        }
        let p = caretLayout
        return (p, p)
    }

    /// マクロの IsTextSelected（原版 m_sSelect.IsValid：選択を始めたら範囲が空でも選択中）
    var macroIsTextSelected: Int {
        if isBoxSelection { return validBoxRange != nil ? 2 : 0 }	// 第 83 步：起点に戻って選択が解除されたら 0
        guard selectionAnchor != nil else { return 0 }
        if hasSelection || (selectingLock && !lockedSelectionCleared) || emptySelectionKept { return 1 }
        if let anchor = selectionAnchorLayoutPosition, anchor.line != caretLayout.line || anchor.x != caretLayout.x { return 1 }
        return 0
    }

    /// クリップボードに設定（原版 MySetClipboardData）
    func macroSetClipboard(_ text: String, column: Bool, line: Bool) -> Bool {
        Self.writeText(text, column: column, line: line, on: pasteboard)	// 1.0.2：入らなければ false（元の内容は残る）
    }

    /// 再描画スイッチ（原版 SetDrawSwitch。Mac 版は値を覚えるだけ）
    var macroDrawSwitch: Bool {
        get { (objc_getAssociatedObject(self, &MacroDrawSwitchKey.key) as? Bool) ?? true }
        set { objc_setAssociatedObject(self, &MacroDrawSwitchKey.key, newValue, .OBJC_ASSOCIATION_RETAIN_NONATOMIC) }
    }

    /// ExpandParameter の画面の側の値
    var expandParameterView: ExpandParameterView { expandParameterView(for: nil) }

    /// 第 72 步（差異表 2）：source（展開する文字列）で使う値だけ求める（日付・時刻の書式、ファイルの時刻、選択中の文字は重い）
    func expandParameterView(for source: String?) -> ExpandParameterView {
        let uses = { (letter: Character) in source.map { $0.contains("$\(letter)") } ?? true }
        let v = ExpandParameterView()
        // 第 103 步：$C は原版 GetCurrentTextForSearch（bStripMaxPath = true）：最初の改行まで、最長 259 字（_MAX_PATH - 1）
        if uses("C") {
            v.selectedText = Self.limitStringLength(Self.firstLine(hasSelection ? macroSelectedText : currentTextForSearch()), 259)
        }
        v.caret = caretLogicRaw	// 第 66 步：$x・$y は原版 GetCaretLogicPos（行末より右のこともある）
        v.grepMode = sakuraDocument?.isGrepMode ?? false
        v.outputMode = sakuraDocument?.isOutputMode ?? false	// 第 63 步：$w アウトプットウィンドウ
        v.grepKey = sakuraDocument?.grepKey ?? ""
        v.macroPath = MacroHost.currentMacroPath
        let window = window ?? windowShared.controller?.window	// 第 8 次全面测试（C8）：印刷プレビュー中は窓口から外れている
        v.recordingKeyMacro = KeyMacroRecorder.shared.isRecording(in: window)
        v.viewMode = document.viewMode	// 第 58 步：$R・${R?…$}（原版 CAppMode::IsViewMode）
        v.readOnly = document.unwritable	// 第 72 步：${R?…$:上書き禁止$}（原版 CDocLocker::IsDocWritable）
        v.minimized = window?.isMiniaturized ?? false
        let now = Date()
        let common = { (key: String) in Ini.common.string(key, default: "") }
        if uses("d") { v.date = WindowsDateFormat.date(now, type: Int(common("nDateFormatType")) ?? 0, format: common("szDateFormat")) }
        if uses("t") { v.time = WindowsDateFormat.time(now, type: Int(common("nTimeFormatType")) ?? 0, format: common("szTimeFormat")) }
        if uses("D") || uses("T"), !document.path.isEmpty,
           let modified = (try? FileManager.default.attributesOfItem(atPath: document.path))?[.modificationDate] as? Date {
            v.fileDate = WindowsDateFormat.date(modified, type: Int(common("nDateFormatType")) ?? 0, format: common("szDateFormat"))
            v.fileTime = WindowsDateFormat.time(modified, type: Int(common("nTimeFormatType")) ?? 0, format: common("szTimeFormat"))
        }
        v.appName = AboutPanel.appName
        v.appPath = Bundle.main.bundlePath
        v.version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
        // 第 70 步（差異表 16）：$n 無題の通し番号（原版は無題の窓を作るたびに 1 から振る番号）
        if document.path.isEmpty { v.untitledNumber = Self.untitledNumber(for: document) }
        return v
    }

    /// 無題の文書の通し番号（最初に聞かれたときに 1 から振る。文書が閉じても番号は使い回さない）
    private static var untitledNumbers: [ObjectIdentifier: Int] = [:]
    private static var nextUntitledNumber = 1
    static func untitledNumber(for document: EditorDocument) -> Int {
        let key = ObjectIdentifier(document)
        if let n = untitledNumbers[key] { return n }
        let n = nextUntitledNumber
        nextUntitledNumber += 1
        untitledNumbers[key] = n
        return n
    }
}

private enum MacroDrawSwitchKey {
    static var key = 0
}
