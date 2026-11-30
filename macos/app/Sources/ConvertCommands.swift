// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import Carbon.HIToolbox
import EditorBridge

/// 第 57 步：大文字・小文字、全角・半角、TAB・空白の変換（12 个命令）と挿入（日付・時刻・コントロールコード・
/// 最近使ったファイル・フォルダー）、再変換。
///
/// 原版 CViewCommander_Convert.cpp（Command_TOLOWER～Command_SPACETOTAB → CEditView::ConvSelectedArea）、
/// CViewCommander_Insert.cpp（Command_INS_DATE・INS_TIME・CtrlCode_Dialog・INS_FILE_USED_RECENTLY・INS_FOLDER_USED_RECENTLY）、
/// CViewCommander_Edit_advanced.cpp（Command_Reconvert）。変換そのものは核心库（原版 CConversionFacade）。
extension EditorTextView {
    /// 功能编号（Funccode_x.hsrc）
    enum ConvertCode {
        static let toLower = 30800, toUpper = 30801
        static let toHankaku = 30810, toZenkakuKata = 30811, toZenkakuHira = 30812
        static let hankataToZenkata = 30813, hankataToZenhira = 30814
        static let toZenei = 30815, toHanei = 30816, toHankata = 30817
        static let tabToSpace = 30830, spaceToTab = 30831
        static let insDate = 30790, insTime = 30791, ctrlCodeDialog = 30792
        static let insFileUsedRecently = 30794, insFolderUsedRecently = 30795
        static let reconvert = 30285
    }

    /// 選択範囲の変換の命令（原版 IsFuncEnable：テキストが選択されていれば有効）
    static let selectionConvertCodes: Set<Int> = [
        ConvertCode.toLower, ConvertCode.toUpper, ConvertCode.toHankaku, ConvertCode.toZenkakuKata, ConvertCode.toZenkakuHira,
        ConvertCode.hankataToZenkata, ConvertCode.hankataToZenhira, ConvertCode.toZenei, ConvertCode.toHanei, ConvertCode.toHankata,
        ConvertCode.tabToSpace, ConvertCode.spaceToTab,
    ]

    // MARK: - 選択範囲の変換

    /// 小文字・大文字・全角⇔半角・TAB⇔空白（原版 Command_TOLOWER 等 → ConvSelectedArea）。
    /// 選択がなければ何もしない。普通の選択は変換後の文字を選択、矩形選択は選択を解除してカーソルを矩形の左上へ
    @objc func convertSelection(_ sender: Any?) {
        guard let code = Self.commandCode(of: sender), Self.selectionConvertCodes.contains(code),
              !hasMarkedText(), hasSelection else { return }
        convertSelectedArea(code: code)
    }

    // MARK: - 挿入

    /// 日付挿入（F_INS_DATE。原版 Command_INS_DATE）：共通設定 > 書式 の日付の書式で、テキストを貼り付け（Command_INSTEXT）
    @objc func insertDate(_ sender: Any?) {
        guard !hasMarkedText() else { return }
        insertCommandText(Self.dateText(Date()))
    }

    /// 時刻挿入（F_INS_TIME。原版 Command_INS_TIME）
    @objc func insertTime(_ sender: Any?) {
        guard !hasMarkedText() else { return }
        insertCommandText(Self.timeText(Date()))
    }

    private static func formatSetting(_ key: String) -> String {
        EditorCore.commonSetting(section: "Common", key: key) ?? ""
    }

    /// 日付の文字（原版 CFormatManager::MyGetDateFormat）
    static func dateText(_ date: Date) -> String {
        WindowsDateFormat.date(date, type: Int(formatSetting("nDateFormatType")) ?? 0, format: formatSetting("szDateFormat"))
    }

    /// 時刻の文字（原版 CFormatManager::MyGetTimeFormat）
    static func timeText(_ date: Date) -> String {
        WindowsDateFormat.time(date, type: Int(formatSetting("nTimeFormatType")) ?? 0, format: formatSetting("szTimeFormat"))
    }

    /// 最近使ったファイル挿入（F_INS_FILE_USED_RECENTLY。原版 Command_INS_FILE_USED_RECENTLY）：
    /// 履歴のパス（「ファイルの履歴MAX」まで、新しい順）を一行ずつ、入力改行コードを付けて貼り付け
    @objc func insertRecentFiles(_ sender: Any?) {
        guard !hasMarkedText() else { return }
        insertCommandText(Self.pathLines(EditorCore.recentFiles.map(\.path), eol: document.newLineEol))
    }

    /// 最近使ったフォルダー挿入（F_INS_FOLDER_USED_RECENTLY。原版 Command_INS_FOLDER_USED_RECENTLY）
    @objc func insertRecentFolders(_ sender: Any?) {
        guard !hasMarkedText() else { return }
        insertCommandText(Self.pathLines(EditorCore.recentFolders.map(\.path), eol: document.newLineEol))
    }

    /// パスを一行ずつ（各行に改行を付ける）
    static func pathLines(_ paths: [String], eol: EditorEol) -> String {
        let newline = EditorCore.text(ofEol: eol)
        return paths.map { $0 + newline }.joined()
    }

    /// 原版 Command_INSTEXT(true, text, -1, TRUE)：選択範囲を置き換える。矩形選択は各行に最初の行を入れる。空の文字は何もしない
    private func insertCommandText(_ text: String) {
        guard !text.isEmpty || hasSelection else { return }
        insertClipboardText(text, linePaste: false)
    }

    // MARK: - コントロールコードの入力

    /// コントロールコードの入力(ダイアログ)（F_CTRL_CODE_DIALOG。原版 Command_CtrlCode_Dialog）：
    /// 選んだコードを F_CTRL_CODE で入力する（キーマクロにも F_CTRL_CODE で記録する）
    @objc func ctrlCodeDialog(_ sender: Any?) {
        guard !hasMarkedText(), let dialog = CtrlCodeDialog(), dialog.run(parent: window), let code = dialog.selectedCode else { return }
        KeyMacroRecorder.shared.suppressed += 1
        macroInsertCharacter(code, code: MacroHost.Code.ctrlCode)
        KeyMacroRecorder.shared.suppressed -= 1
        KeyMacroRecorder.shared.record(MacroHost.Code.ctrlCode, view: self, lParam: code)
    }

    // MARK: - 再変換

    /// 再変換（F_RECONVERT。原版 Command_Reconvert）：選択範囲（なければカーソルの位置）を入力メソッドで変換し直す。
    ///
    /// 原版は IME に SCS_SETRECONVERTSTRING を渡す。Mac の入力メソッドには再変換を始める API がないので、
    /// 日本語入力（ことえり等）の再変換の操作「かなキーを 2 回」を入力メソッドに送る（このウィンドウの中だけ。
    /// システムのイベントは作らない）。入力メソッドは NSTextInputClient（attributedSubstring・setMarkedText の
    /// replacementRange）で選択範囲を読み、未確定文字にする。
    /// 矩形選択中・再変換できる入力メソッドでないときは何もしない（原版：対応 IME なし）。
    /// 複数行の選択は、原版 SetReconvertStruct と同じくカーソルの行の部分だけにする。
    @objc func reconvert(_ sender: Any?) {
        guard !hasMarkedText(), !isBoxSelection || boxRange == nil else { return }
        guard Self.reconvertInputSourceAvailable() else { return }
        if let range = reconvertRange(), range.from.line != range.to.line || selection != nil {
            setSelection(from: range.from, to: range.to)
        }
        Self.sendReconvertKeys(self)
    }

    /// 原版 SetReconvertStruct の範囲：選択が複数行なら、カーソルの論理行の部分だけ（カーソルが上の行の行末なら次の行、
    /// 下の行の行頭なら前の行）。選択がなければ nil（カーソルの位置）
    func reconvertRange() -> EditorRange? {
        guard let selected = selection else { return nil }
        if selected.from.line == selected.to.line { return selected }
        var targetY = caret.line
        if selected.from.line == caret.line && lineLength(caret.line) == caret.column {
            targetY = min(document.lineCount, caret.line + 1)	// カーソルが上側行末 => 次の行
        } else if selected.to.line == caret.line && caret.column == 0 {
            targetY = caret.line - 1						// カーソルが下側行頭 => 前の行
        }
        let length = targetY < document.lineCount ? lineLength(targetY) : 0
        if targetY == selected.from.line {
            return EditorRange(from: selected.from, to: EditorPosition(line: targetY, column: length))
        }
        if targetY == selected.to.line {
            return EditorRange(from: EditorPosition(line: targetY, column: 0), to: selected.to)
        }
        return EditorRange(from: EditorPosition(line: targetY, column: 0), to: EditorPosition(line: targetY, column: length))
    }

    /// 再変換できる入力メソッド（日本語の入力モード）が選ばれている。単体テストで差し替える
    static var reconvertInputSourceAvailable: () -> Bool = {
        guard let source = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue(),
              let typePtr = TISGetInputSourceProperty(source, kTISPropertyInputSourceType) else { return false }
        let type = Unmanaged<CFString>.fromOpaque(typePtr).takeUnretainedValue() as String
        guard type == (kTISTypeKeyboardInputMode as String) || type == (kTISTypeKeyboardInputMethodModeEnabled as String) else { return false }
        guard let languagesPtr = TISGetInputSourceProperty(source, kTISPropertyInputSourceLanguages),
              let languages = Unmanaged<CFArray>.fromOpaque(languagesPtr).takeUnretainedValue() as? [String] else { return false }
        return languages.first == "ja"
    }

    /// 入力メソッドに「かな」キーを 2 回送る。単体テストで差し替える
    static var sendReconvertKeys: (EditorTextView) -> Void = { view in
        guard let context = view.inputContext, let window = view.window else { return }
        for _ in 0..<2 {
            for type in [NSEvent.EventType.keyDown, .keyUp] {
                guard let event = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                   windowNumber: window.windowNumber, context: nil, characters: "", charactersIgnoringModifiers: "",
                                                   isARepeat: false, keyCode: UInt16(kVK_JIS_Kana)) else { continue }
                _ = context.handleEvent(event)
            }
        }
    }

    // MARK: - メニュー

    /// 第 57 步の命令のメニュー項目。ほかは nil
    func validateConvertMenuItem(_ menuItem: NSMenuItem) -> Bool? {
        guard let action = menuItem.action, Self.convertSelectors.contains(action) else { return nil }
        if hasMarkedText() { return false }
        if action == #selector(convertSelection(_:)) { return hasSelection }	// 原版：テキストが選択されていれば有効
        return true
    }

    static let convertSelectors: Set<Selector> = [
        #selector(convertSelection(_:)), #selector(insertDate(_:)), #selector(insertTime(_:)), #selector(ctrlCodeDialog(_:)),
        #selector(insertRecentFiles(_:)), #selector(insertRecentFolders(_:)), #selector(reconvert(_:)),
    ]
}

/// コントロールコードの入力（第 57 步。原版 CDlgCtrlCode・IDD_CTRLCODE）：
/// 0x00～0x1F と 0x7F の一覧（コード・表記・名前・説明）から選ぶ。ダブルクリック、または表記の文字のキー
/// （A なら ^A。原版 LVN_KEYDOWN）でも決まる。
final class CtrlCodeDialog: NSObject, NSWindowDelegate {
    /// 原版 p_ctrl_list（コード、表記のキー、名前）。説明は原版の文字列 STR_ERR_DLGCTL5 から順に
    static let entries: [(code: Int, key: String, name: String)] = [
        (0x00, "@", "NUL"), (0x01, "A", "SOH"), (0x02, "B", "STX"), (0x03, "C", "ETX"), (0x04, "D", "EOT"),
        (0x05, "E", "ENQ"), (0x06, "F", "ACK"), (0x07, "G", "BEL"), (0x08, "H", "BS"), (0x09, "I", "HT"),
        (0x0A, "J", "LF"), (0x0B, "K", "VT"), (0x0C, "L", "FF"), (0x0D, "M", "CR"), (0x0E, "N", "SO"),
        (0x0F, "O", "SI"), (0x10, "P", "DLE"), (0x11, "Q", "DC1"), (0x12, "R", "DC2"), (0x13, "S", "DC3"),
        (0x14, "T", "DC4"), (0x15, "U", "NAK"), (0x16, "V", "SYN"), (0x17, "W", "ETB"), (0x18, "X", "CAN"),
        (0x19, "Y", "EM"), (0x1A, "Z", "SUB"), (0x1B, "[", "ESC"), (0x1C, "\\", "FS"), (0x1D, "]", "GS"),
        (0x1E, "^", "RS"), (0x1F, "_", "US"), (0x7F, "?", "DEL"),
    ]
    /// 原版の文字列の番号（sakura_rc.h）：STR_DLGCTRLCODE_CODE（列の名前 4 つ）、STR_ERR_DLGCTL5（説明）
    static let columnTitleID = 34096, descriptionID = 34100

    /// テストで差し替える（ダイアログを出さずに操作する）
    static var runModal: ((CtrlCodeDialog) -> Bool)?

    let page: PropPage
    let window: NSPanel
    private var accepted = false
    /// OK 後：選んだコード
    private(set) var selectedCode: Int?

    /// 一覧の表記（原版 SetData："^@"～"^_"、0x7F は "^?"）
    static func symbol(_ code: Int) -> String {
        code <= 0x1F ? "^" + String(UnicodeScalar(UInt8(0x40 + code))) : "^?"
    }

    /// dialogID は原版の IDD_CTRLCODE（引数なしの init() は NSObject の init と重なるので名前付きにする）
    init?(dialogID: String = "IDD_CTRLCODE") {
        guard let definition = PropDialogs.load("EditSupportDialogs")?.dialog(dialogID) else { return nil }
        page = PropPage(definition: definition)
        window = NSPanel(contentRect: NSRect(origin: .zero, size: page.view.frame.size), styleMask: [.titled], backing: .buffered, defer: true)
        window.title = definition.name
        window.contentView = page.view
        window.isReleasedWhenClosed = false
        window.identifier = NSUserInterfaceItemIdentifier("CtrlCodeDialog")
        super.init()
        window.delegate = self
        (page.control("IDOK") as? NSButton)?.keyEquivalent = "\r"
        (page.control("IDCANCEL") as? NSButton)?.keyEquivalent = "\u{1b}"
        page.onButton = { [weak self] id in self?.buttonClicked(id) }
        if let list = page.list("IDC_LIST_CTRLCODE") {
            let titles = (0..<4).map { EditorCore.resourceString(Self.columnTitleID + $0) }
            let rows = Self.entries.enumerated().map { index, entry in
                [String(format: "0x%02X", entry.code), Self.symbol(entry.code), entry.name,
                 EditorCore.resourceString(Self.descriptionID + index)]
            }
            list.setColumns(titles, widths: fitColumns(list, titles: titles, rows: rows))
            list.setRows(rows)
            list.onDoubleClick = { [weak self] _, _ in self?.buttonClicked("IDOK") }
            list.select(0)	// 原版：最初の行を選択
            list.table.identifier = NSUserInterfaceItemIdentifier("CtrlCodeList")
            list.table.onCharacter = { [weak self] key in self?.selectKey(key) ?? false }
        }
    }

    var list: PropList? { page.list("IDC_LIST_CTRLCODE") }

    /// 列の幅。原版 OnInitDialog は一覧の幅の 15・15・15・46% だが、Mac の文字は広く説明が切れるので、
    /// 各列を文字に合わせ、残りを説明の列に足す。それでも入らないときは対話框と一覧を右へ広げ、ボタンも右へずらす（第 57 步）
    private func fitColumns(_ list: PropList, titles: [String], rows: [[String]]) -> [CGFloat] {
        guard let scroll = list.table.enclosingScrollView else { return [] }
        list.table.columnAutoresizingStyle = .noColumnAutoresizing
        let font = PropPage.font
        var widths = titles.indices.map { index in
            ([titles[index]] + rows.map { $0[index] })
                .map { ceil(($0 as NSString).size(withAttributes: [.font: font]).width) }.max()! + 12
        }
        let spacing = list.table.intercellSpacing.width * CGFloat(widths.count)
        let available = scroll.contentSize.width - spacing
        let total = widths.reduce(0, +)
        if total <= available {
            widths[widths.count - 1] += available - total
        } else {
            let extra = ceil(total - available)
            for view in page.view.subviews where view !== scroll {
                view.frame.origin.x += extra	// 一覧の下のボタン（一覧の右端に揃えたまま）
            }
            scroll.frame.size.width += extra
            page.view.frame.size.width += extra
            window.setContentSize(page.view.frame.size)
        }
        // 原版はボタンの右端が一覧の右端に揃う。Mac のボタンは枠の内側に余白（約 4 点）があるので、枠の右端を一覧の右端 + 4 にする
        let buttons = page.view.subviews.compactMap { $0 as? NSButton }
        if let right = buttons.map(\.frame.maxX).max() {
            let shift = min(scroll.frame.maxX + 4, page.view.frame.width) - right
            for button in buttons { button.frame.origin.x += shift }
        }
        return widths
    }

    /// 表記の文字のキー（原版 LVN_KEYDOWN の vKey。@ [ \ ] ^ _ ? も）：その行を選んで決定
    func selectKey(_ key: String) -> Bool {
        guard let index = Self.entries.firstIndex(where: { $0.key == key.uppercased() }) else { return false }
        list?.select(index)
        buttonClicked("IDOK")
        return true
    }

    func buttonClicked(_ id: String) {
        switch id {
        case "IDOK":
            // 原版 GetData：選択がなければ FALSE（入力しない）
            let row = list?.selectedRow ?? -1
            selectedCode = Self.entries.indices.contains(row) ? Self.entries[row].code : nil
            accepted = selectedCode != nil
            close()
        case "IDCANCEL":
            accepted = false
            close()
        default:
            break
        }
    }

    func run(parent: NSWindow?) -> Bool {
        if let hook = Self.runModal { return hook(self) }
        if let parent {
            let frame = parent.frame
            window.setFrameOrigin(NSPoint(x: frame.midX - window.frame.width / 2, y: frame.midY - window.frame.height / 2))
        } else {
            window.center()
        }
        window.makeFirstResponder(list?.table)
        NSApp.runModal(for: window)
        return accepted
    }

    private func close() {
        if NSApp.modalWindow === window { NSApp.stopModal() }
        window.orderOut(nil)
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        accepted = false
        close()
        return false
    }
}
