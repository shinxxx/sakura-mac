// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge

/// 第 58 步：Base64デコードして保存・uudecodeして保存、ビューモード、ファイルのプロパティ。
/// （同じ步のコード変換 11 個は ConvertCommands.swift の convertSelection）
///
/// 原版 CViewCommander_Convert.cpp（Command_BASE64DECODE・Command_UUDECODE）、CViewCommander_File.cpp（Command_VIEWMODE・
/// Command_PROPERTY_FILE）、CEditDoc::IsModificationForbidden（ビューモードで使えない機能）、CDlgProperty（ファイルのプロパティ）。
extension EditorTextView {
    /// 功能编号（Funccode_x.hsrc）
    enum ViewModeCode {
        static let viewMode = 30185, propertyFile = 30190
        static let base64Decode = 30870, uudecode = 30880
    }

    /// 原版の文字列（sakura_rc.h）
    enum ViewModeString {
        static let captionView = 34878			// STR_CAPTION_ACTIVE_VIEW「(ビューモード)」
        static let saveViewFile = 34309			// STR_SAVEAGENT_VIEW_FILE
        static let closeViewModified = 34328	// STR_ERR_DLGEDITDOC30
        static let convertError = 34783			// STR_CONVERT_ERR
        static let base64WriteError = 34398		// STR_ERR_CEDITVIEW_CMD14
        static let uudecodeWriteError = 34399	// STR_ERR_CEDITVIEW_CMD16
    }

    // MARK: - ビューモード

    /// ビューモードで使えない機能（原版 CEditDoc.cpp の EIsModificationForbidden。順も同じ）
    static let modificationForbiddenCodes: Set<Int> = [
        30200, 30201,							// F_WCHAR・F_IME_CHAR
        30210, 30211,							// F_UNDO・F_REDO
        30221, 30222,							// F_DELETE・F_DELETE_BACK
        30230, 30231, 30232, 30233,				// F_WordDeleteToStart・F_WordDeleteToEnd・F_WordCut・F_WordDelete
        30240, 30241, 30242, 30243,				// F_LineCutToStart・F_LineCutToEnd・F_LineDeleteToStart・F_LineDeleteToEnd
        30244, 30245, 30250,					// F_CUT_LINE・F_DELETE_LINE・F_DUPLICATELINE
        30260, 30261, 30262, 30263,				// F_INDENT_TAB・F_UNINDENT_TAB・F_INDENT_SPACE・F_UNINDENT_SPACE
        30280, 30281, 30282, 30283, 30284,		// F_LTRIM・F_RTRIM・F_SORT_ASC・F_SORT_DESC・F_MERGE
        30601, 30604, 30605, 30606, 30607,		// F_CUT・F_PASTE・F_PASTEBOX・F_INSTEXT_W・F_ADDTAIL_W
        30790, 30791, 30792, 30794, 30795,		// F_INS_DATE・F_INS_TIME・F_CTRL_CODE_DIALOG・F_INS_FILE_USED_RECENTLY・F_INS_FOLDER_USED_RECENTLY
        30800, 30801,							// F_TOLOWER・F_TOUPPER
        30810, 30811, 30812, 30813, 30814, 30815, 30816, 30817,	// F_TOHANKAKU～F_TOHANKATA
        30830, 30831,							// F_TABTOSPACE・F_SPACETOTAB
        30850, 30851, 30852, 30853, 30854, 30855, 30856,		// F_CODECNV_*2SJIS
        30860, 30861, 30862, 30863,				// F_CODECNV_SJIS2*
        30904, 30906, 30907,					// F_REPLACE_DIALOG・F_REPLACE・F_REPLACE_ALL
        31001, 31430,							// F_CHGMOD_INS・F_HOKAN
    ]

    /// 書き換えが禁止された機能か（原版 IsModificationForbidden：編集できないとき）
    func isModificationForbidden(_ code: Int) -> Bool {
        !isDocumentEditable && Self.modificationForbiddenCodes.contains(code)
    }

    /// 第 72 步（差異表 10）：編集できるか（原版 CEditDoc::IsEditable）。ビューモードでなく、
    /// 上書き禁止（読み取り専用のファイル）で共通設定「上書き禁止検出時は編集禁止にする」のときでもない
    var isDocumentEditable: Bool {
        !document.viewMode && !(document.unwritable && GrepDialogController.commonBool("bUneditableIfUnwritable"))
    }

    /// ビューモードの文字入力（キーボード・入力法）・削除の選択子。原版の F_WCHAR・F_IME_CHAR・F_DELETE 等
    /// （キーの割り当てのない Enter・Tab・Backspace 等は interpretKeyEvents → doCommand(by:) で来る）
    static func isEditingSelector(_ selector: Selector) -> Bool {
        let name = NSStringFromSelector(selector)
        return name.hasPrefix("insert") || name.hasPrefix("delete") || name.hasPrefix("yank") || name.hasPrefix("transpose")
            || name.hasPrefix("capitalize") || name.hasPrefix("uppercase") || name.hasPrefix("lowercase")
            || name.hasPrefix("paste") || name.hasPrefix("cut:") || name.hasPrefix("undo") || name.hasPrefix("redo")
    }

    /// ビューモード（F_VIEWMODE。原版 Command_VIEWMODE）：反転してタイトルを更新。Mac 版はファイルをロックしないので排他制御はない
    @objc func toggleViewMode(_ sender: Any?) {
        document.viewMode.toggle()
        window?.windowController?.synchronizeWindowTitleWithDocumentName()
    }

    // MARK: - デコードして保存

    /// 保存ダイアログ（原版 CDocFileOperation::SaveFileDialog(szPath)。すべてのファイル）。単体テストで差し替える。
    /// 引数は初期フォルダー（空は既定）、ファイル名、窓
    static var chooseDecodeSaveURL: (String, String, NSWindow?) -> URL? = { folder, name, _ in
        let panel = NSSavePanel()
        if !folder.isEmpty { panel.directoryURL = URL(fileURLWithPath: folder, isDirectory: true) }
        panel.nameFieldStringValue = name
        panel.allowsOtherFileTypes = true
        panel.isExtensionHidden = false
        panel.canCreateDirectories = true
        return panel.runModal() == .OK ? panel.url : nil
    }

    /// エラーのメッセージ（原版 ErrorMessage：タイトルはアプリ名）。単体テストで差し替える
    static var decodeErrorMessage: (String) -> Void = { message in
        MacroHost.showError(AboutPanel.appName, message)
    }

    /// Base64デコードして保存（F_BASE64DECODE。原版 Command_BASE64DECODE）：
    /// 選択範囲（GetSelectedDataSimple）をデコードし、保存ダイアログで選んだファイルにそのまま（バイト列）書く
    @objc func base64DecodeAndSave(_ sender: Any?) {
        guard !hasMarkedText(), hasSelection else { return }	// 原版 IsFuncEnable：テキストが選択されていれば
        guard let data = EditorCore.base64Decode(macroSelectedText) else {
            Self.decodeErrorMessage(EditorCore.resourceString(ViewModeString.convertError))	// 原版 CDecode::CallDecode
            return
        }
        guard let url = Self.chooseDecodeSaveURL(decodeFolder, "", window) else { return }
        writeDecoded(data, to: url, errorID: ViewModeString.base64WriteError)
    }

    /// uudecodeして保存（F_UUDECODE。原版 Command_UUDECODE）：begin 行のファイル名を保存ダイアログの初めの名前に
    @objc func uudecodeAndSave(_ sender: Any?) {
        guard !hasMarkedText(), hasSelection else { return }
        var name: NSString?
        guard let data = EditorCore.uudecode(macroSelectedText, fileName: &name) else {
            Self.decodeErrorMessage(EditorCore.resourceString(ViewModeString.convertError))
            return
        }
        guard let url = Self.chooseDecodeSaveURL(decodeFolder, (name as String?) ?? "", window) else { return }
        writeDecoded(data, to: url, errorID: ViewModeString.uudecodeWriteError)
    }

    /// 保存ダイアログの初めのフォルダー：文書のフォルダー（無題は既定）
    private var decodeFolder: String {
        document.path.isEmpty ? "" : (document.path as NSString).deletingLastPathComponent
    }

    private func writeDecoded(_ data: Data, to url: URL, errorID: Int) {
        do {
            try data.write(to: url)
        } catch {
            NSSound.beep()	// 原版 ErrorBeep
            Self.decodeErrorMessage(String(format: Self.printfToCocoa(EditorCore.resourceString(errorID)), url.path))
        }
    }

    /// 原版の書式（%s・%d）を String(format:) の書式（%@・%ld）に
    static func printfToCocoa(_ format: String) -> String {
        format.replacingOccurrences(of: "%s", with: "%@")
            .replacingOccurrences(of: "%([0-9]*)d", with: "%$1ld", options: .regularExpression)
    }

    // MARK: - ファイルのプロパティ

    /// ファイルのプロパティ（F_PROPERTY_FILE。原版 Command_PROPERTY_FILE → CDlgProperty）
    @objc func showFileProperty(_ sender: Any?) {
        guard let dialog = FilePropertyDialog(text: Self.filePropertyText(of: document)) else { return }
        dialog.run(parent: window)
    }

    /// ファイルのプロパティの文字（原版 CDlgProperty::SetData。リリース版：デバッグ版の文字コードの調べた結果はない）。
    /// ファイルの情報は、ファイルがあるときだけ（原版 FindFirstFile）
    static func filePropertyText(of document: EditorDocument, fileManager: FileManager = .default) -> String {
        func ls(_ id: Int) -> String { EditorCore.resourceString(id) }
        func lsf(_ id: Int, _ args: CVarArg...) -> String { String(format: printfToCocoa(ls(id)), arguments: args) }
        var text = ls(34241) + document.path + "\r\n"							// STR_DLGFLPROP_FILENAME
        text += ls(34242) + document.typeName + "\r\n"							// STR_DLGFLPROP_FILETYPE
        text += ls(34243) + EditorCore.name(ofEncoding: document.encoding)		// STR_DLGFLPROP_ENCODING
        if document.hasBOM { text += ls(34244) }								// STR_DLGFLPROP_WITH_BOM
        text += "\r\n"
        text += lsf(34245, document.lineCount)									// STR_DLGFLPROP_LINE_COUNT
        text += lsf(34246, document.layoutLineCount)							// STR_DLGFLPROP_LAYOUT_LINE
        if document.viewMode { text += ls(34247) }								// STR_DLGFLPROP_VIEW_MODE
        text += ls(document.isModified ? 34248 : 34249)							// STR_DLGFLPROP_MODIFIED・NOT_MODIFIED
        text += lsf(34250, document.commandExecCount)							// STR_DLGFLPROP_CMD_COUNT
        text += ls(34251)														// STR_DLGFLPROP_FILE_INFO
        guard !document.path.isEmpty, let attributes = try? fileManager.attributesOfItem(atPath: document.path) else { return text }
        // Mac 版はファイルをロックしない（偏离项 9）
        text += ls(34255)														// STR_DLGFLPROP_NOT_LOCK
        // 属性：macOS にあるのは「隠し」「読み取り専用」だけ。どちらもないときは「ノーマル」（原版 FILE_ATTRIBUTE_NORMAL）
        text += ls(34256)														// STR_DLGFLPROP_ATTRIBUTES
        let url = URL(fileURLWithPath: document.path)
        let hidden = (try? url.resourceValues(forKeys: [.isHiddenKey]))?.isHidden ?? false
        let readOnly = !fileManager.isWritableFile(atPath: document.path)
            || (attributes[.immutable] as? Bool ?? false)
        if hidden { text += ls(34260) }											// STR_DLGFLPROP_AT_HIDDEN
        if !hidden && !readOnly { text += ls(34261) }							// STR_DLGFLPROP_AT_NORMAL
        if readOnly { text += ls(34263) }										// STR_DLGFLPROP_AT_READONLY
        text += "\r\n"
        let values = try? url.resourceValues(forKeys: [.creationDateKey, .contentModificationDateKey, .contentAccessDateKey])
        let dates: [(Int, Date?)] = [
            (34266, values?.creationDate ?? attributes[.creationDate] as? Date),				// STR_DLGFLPROP_CREATE_DT
            (34268, values?.contentModificationDate ?? attributes[.modificationDate] as? Date),	// STR_DLGFLPROP_UPDATE_DT
            (34269, values?.contentAccessDate),													// STR_DLGFLPROP_ACCESS_DT
        ]
        for (id, date) in dates {
            text += ls(id) + ymdhms(date ?? Date(timeIntervalSince1970: 0)) + "\r\n"
        }
        text += lsf(34270, "")													// STR_DLGFLPROP_DOS_NAME（Mac にはない）
        let size = (attributes[.size] as? NSNumber)?.uint64Value ?? 0
        text += lsf(34271, Int(Int32(truncatingIfNeeded: size)))				// STR_DLGFLPROP_FILE_SIZE（原版 nFileSizeLow を %d）
        return text
    }

    /// 原版 STR_DLGFLPROP_YMDHMS（地方時）
    static func ymdhms(_ date: Date) -> String {
        let c = Calendar(identifier: .gregorian).dateComponents(in: .current, from: date)
        return String(format: printfToCocoa(EditorCore.resourceString(34267)),
                      c.year ?? 0, c.month ?? 0, c.day ?? 0, c.hour ?? 0, c.minute ?? 0, c.second ?? 0)
    }

    func validateViewModeMenuItem(_ menuItem: NSMenuItem) -> Bool? {
        switch menuItem.action {
        case #selector(toggleViewMode(_:)):
            menuItem.state = document.viewMode ? .on : .off	// 原版 IsFuncChecked
            return true
        case #selector(base64DecodeAndSave(_:)), #selector(uudecodeAndSave(_:)):
            return !hasMarkedText() && hasSelection
        case #selector(showFileProperty(_:)):
            return true
        default:
            return nil
        }
    }
}

/// ファイルのプロパティ（第 58 步。原版 CDlgProperty・IDD_PROPERTY_FILE）：読み取り専用の複数行の欄と「閉じる」「ヘルプ」
final class FilePropertyDialog: NSObject, NSWindowDelegate {
    /// 単体テスト用：モーダルの代わり
    static var runModal: ((FilePropertyDialog) -> Void)?

    let window: NSPanel
    let page: PropPage
    /// 原版 IDC_EDIT_PROPERTY（ES_MULTILINE | ES_READONLY | WS_VSCROLL）。選択・コピーはできる
    let textView: NSTextView

    init?(text: String, dialogID: String = "IDD_PROPERTY_FILE") {
        guard let definition = PropDialogs.load("EditSupportDialogs")?.dialog(dialogID) else { return nil }
        page = PropPage(definition: definition)
        window = NSPanel(contentRect: NSRect(origin: .zero, size: page.view.frame.size), styleMask: [.titled, .closable],
                         backing: .buffered, defer: true)
        window.title = definition.name
        window.contentView = page.view
        window.isReleasedWhenClosed = false
        window.identifier = NSUserInterfaceItemIdentifier("FilePropertyDialog")
        // 欄は縦スクロールのある文字の表示に置き換える（NSTextField はスクロールできない）
        let field = page.control("IDC_EDIT_PROPERTY")
        let frame = field?.frame ?? page.view.bounds
        field?.isHidden = true
        let scroll = NSScrollView(frame: frame)
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        textView = NSTextView(frame: NSRect(origin: .zero, size: scroll.contentSize))
        textView.isEditable = false
        textView.isSelectable = true
        textView.font = PropPage.font
        textView.textContainerInset = NSSize(width: 2, height: 2)
        textView.autoresizingMask = [.width]
        textView.isVerticallyResizable = true
        textView.textContainer?.widthTracksTextView = true
        // 原版の改行は CRLF。NSTextView では CR と LF が 2 つの改行になるので LF に
        textView.string = text.replacingOccurrences(of: "\r\n", with: "\n")
        textView.identifier = NSUserInterfaceItemIdentifier("FilePropertyText")
        scroll.documentView = textView
        page.view.addSubview(scroll)
        super.init()
        window.delegate = self
        (page.control("IDOK") as? NSButton)?.keyEquivalent = "\r"
        page.onButton = { [weak self] id in
            if id == "IDOK" { self?.close() }
        }
    }

    var text: String { textView.string }

    func run(parent: NSWindow?) {
        if let hook = Self.runModal {
            hook(self)
            return
        }
        if let parent {
            let frame = parent.frame
            window.setFrameOrigin(NSPoint(x: frame.midX - window.frame.width / 2, y: frame.midY - window.frame.height / 2))
        } else {
            window.center()
        }
        window.makeFirstResponder(page.control("IDOK"))
        NSApp.runModal(for: window)
    }

    func close() {
        if NSApp.modalWindow === window { NSApp.stopModal() }
        window.orderOut(nil)
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        close()
        return false
    }
}
