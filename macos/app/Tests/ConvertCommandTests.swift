// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge
import XCTest

/// 第 57 步：大文字・小文字、全角・半角、TAB・空白の変換、日付・時刻・コントロールコード・最近使ったファイル・フォルダーの
/// 挿入、再変換（ConvertCommands.swift）的测试。
///
/// 変換そのものは核心库（macos/core/tests/test-mac-convert-step57.cpp）。ここでは命令（功能编号）が選択範囲・矩形選択を
/// 核心库に渡すこと、選択とカーソルの結果、撤销・重做が一歩であること、メニューの有効・無効、挿入の文字を確かめる。
/// Windows 版との対照は JSMacroTests.testWindowsCompare57（Tests/MacroSamples/WindowsCompare57.js）。
final class ConvertCommandTests: XCTestCase {
    private var window: NSWindow!
    private var view: EditorTextView!
    private var messages: [String?] = []
    private var savedSettings: [String: String] = [:]
    private var savedReconvertAvailable: (() -> Bool)!
    private var savedSendReconvertKeys: ((EditorTextView) -> Void)!

    override func setUpWithError() throws {
        _ = TestCore.home
        _ = NSApplication.shared
        let document = try XCTUnwrap(EditorDocument())
        window = NSWindow(contentRect: NSRect(x: 200, y: 200, width: 600, height: 400),
                          styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
        view = EditorTextView(document: document)
        scrollView.documentView = view
        window.contentView = scrollView
        window.makeFirstResponder(view)
        view.contentDidChange()
        messages = []
        EditorTextView.messageHandler = { [weak self] in self?.messages.append($0) }
        for key in ["nDateFormatType", "szDateFormat", "nTimeFormatType", "szTimeFormat"] {
            savedSettings[key] = EditorCore.commonSetting(section: "Common", key: key) ?? ""
        }
        savedReconvertAvailable = EditorTextView.reconvertInputSourceAvailable
        savedSendReconvertKeys = EditorTextView.sendReconvertKeys
        KeyMacroRecorder.shared.calls = []
    }

    override func tearDown() {
        EditorTextView.messageHandler = nil
        for (key, value) in savedSettings { _ = EditorCore.setCommonSetting(value, section: "Common", key: key) }
        EditorTextView.reconvertInputSourceAvailable = savedReconvertAvailable
        EditorTextView.sendReconvertKeys = savedSendReconvertKeys
        CtrlCodeDialog.runModal = nil
        if KeyMacroRecorder.shared.isRecording { KeyMacroRecorder.shared.stop() }
        KeyMacroRecorder.shared.calls = []
        window.close()
        window = nil
        view = nil
    }

    private func load(_ text: String, caret: EditorPosition = EditorPosition(line: 0, column: 0)) {
        view.clearSelection()
        view.document.delete(EditorRange(from: pos(0, 0), to: view.document.endPosition))
        XCTAssertEqual(view.document.insert(text, at: EditorPosition(line: 0, column: 0)), .success)
        view.contentDidChange()
        view.setCaret(caret)
    }

    private var text: String { view.document.text }
    private var w: Int { view.document.charWidth }
    private var beeps: Int { messages.filter { $0 == nil }.count }

    private func pos(_ line: Int, _ column: Int) -> EditorPosition { EditorPosition(line: line, column: column) }

    private func run(_ code: Int, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(CommandTable.perform(code, from: view), "功能 \(code) 已移植", file: file, line: line)
    }

    private func assertCaret(_ line: Int, _ column: Int, file: StaticString = #filePath, line sourceLine: UInt = #line) {
        XCTAssertEqual([view.caret.line, view.caret.column], [line, column], "光标", file: file, line: sourceLine)
    }

    private func assertSelection(_ from: EditorPosition, _ to: EditorPosition, file: StaticString = #filePath, line: UInt = #line) {
        guard let selection = view.selection else {
            XCTFail("没有选择", file: file, line: line)
            return
        }
        XCTAssertEqual([selection.from.line, selection.from.column, selection.to.line, selection.to.column],
                       [from.line, from.column, to.line, to.column], "选择范围", file: file, line: line)
    }

    /// 撤销一次就回到 expected。重做一次回到操作后，再撤销一次又回到 expected（撤销・重做都是一步）
    private func assertUndo(_ expected: String, file: StaticString = #filePath, line: UInt = #line) {
        let after = text
        XCTAssertEqual(view.document.undo(), .success, file: file, line: line)
        XCTAssertEqual(text, expected, "撤销一次回到原来", file: file, line: line)
        XCTAssertEqual(view.document.redo(), .success, file: file, line: line)
        XCTAssertEqual(text, after, "重做一次回到操作后", file: file, line: line)
        XCTAssertEqual(view.document.undo(), .success, file: file, line: line)
        XCTAssertEqual(text, expected, "再撤销一次回到原来", file: file, line: line)
        view.contentDidChange()
    }

    private func menuItem(_ code: Int) -> NSMenuItem {
        let item = NSMenuItem(title: "", action: CommandTable.selector(for: code), keyEquivalent: "")
        item.tag = code
        return item
    }

    typealias Code = EditorTextView.ConvertCode

    static let conversions: [(code: Int, source: String, expected: String)] = [
        // 原版 tests1 の ConvTest と同じ文字
        (Code.toLower, "AbＣｄ", "abｃｄ"),
        (Code.toUpper, "AbＣｄ", "ABＣＤ"),
        (Code.toHankaku, "カナかなｶﾅ", "ｶﾅｶﾅｶﾅ"),
        (Code.toHankata, "カナかなｶﾅ", "ｶﾅかなｶﾅ"),
        (Code.toZenei, "AbＣｄ", "ＡｂＣｄ"),
        (Code.toHanei, "AbＣｄ", "AbCd"),
        (Code.toZenkakuKata, "カナかなｶﾅ", "カナカナカナ"),
        (Code.toZenkakuHira, "カナかなｶﾅ", "かなかなかな"),
        (Code.hankataToZenkata, "カナかなｶﾅ", "カナかなカナ"),
        (Code.hankataToZenhira, "カナかなｶﾅ", "カナかなかな"),
        // 選択は 1 列目（「[」の後）から。TAB 幅 4：1 列目の TAB は 3 桁、1～4 列目の空白 4 つは TAB（4 列目まで）＋空白 1 つ
        (Code.tabToSpace, "\t", "   "),
        (Code.spaceToTab, "    ", "\t "),
    ]

    // MARK: - 命令表

    func testAllEighteenCommandsArePorted() {
        let codes = [Code.toLower, Code.toUpper, Code.toHankaku, Code.toHankata, Code.toZenkakuKata, Code.toZenkakuHira,
                     Code.hankataToZenkata, Code.hankataToZenhira, Code.toZenei, Code.toHanei, Code.tabToSpace, Code.spaceToTab,
                     Code.insDate, Code.insTime, Code.ctrlCodeDialog, Code.insFileUsedRecently, Code.insFolderUsedRecently,
                     Code.reconvert]
        XCTAssertEqual(18, Set(codes).count)
        for code in codes {
            let selector = CommandTable.selector(for: code)
            XCTAssertNotNil(selector, "\(code)")
            if let selector { XCTAssertTrue(EditorTextView.convertSelectors.contains(selector), "\(code)") }
        }
    }

    func testConvertMenuNeedsSelection() {
        // 原版 IsFuncEnable：変換はテキストが選択されていれば有効。挿入・再変換はいつも有効
        load("abc")
        for code in EditorTextView.selectionConvertCodes {
            XCTAssertFalse(view.validateMenuItem(menuItem(code)), "\(code) 選択なし")
        }
        for code in [Code.insDate, Code.insTime, Code.ctrlCodeDialog, Code.insFileUsedRecently, Code.insFolderUsedRecently, Code.reconvert] {
            XCTAssertTrue(view.validateMenuItem(menuItem(code)), "\(code)")
        }
        view.setSelection(from: pos(0, 0), to: pos(0, 2))
        for code in EditorTextView.selectionConvertCodes {
            XCTAssertTrue(view.validateMenuItem(menuItem(code)), "\(code) 選択あり")
        }
    }

    // MARK: - 選択範囲の変換

    func testEachConversionOnSelection() {
        for c in Self.conversions {
            load("[" + c.source + "]")
            let length = (c.source as NSString).length
            view.setSelection(from: pos(0, 1), to: pos(0, 1 + length))
            run(c.code)
            XCTAssertEqual(text, "[" + c.expected + "]", "\(c.code)")
            // 変換後の文字を選択、カーソルは終わり
            assertSelection(pos(0, 1), pos(0, 1 + (c.expected as NSString).length))
            assertCaret(0, 1 + (c.expected as NSString).length)
            assertUndo("[" + c.source + "]")
        }
    }

    func testNoSelectionDoesNothing() {
        load("abc", caret: pos(0, 1))
        run(Code.toUpper)
        XCTAssertEqual(text, "abc")
        XCTAssertFalse(view.hasSelection)
        assertCaret(0, 1)
        XCTAssertEqual(beeps, 0, "原版はビープもしない")
    }

    func testBackwardSelectionSelectsTheResult() {
        // 後ろから選択しても、変換後は始点から終点の選択（原版 ConvSelectedArea はカーソルを変換後の文字の後に）
        load("abc def")
        view.setSelection(from: pos(0, 7), to: pos(0, 4))
        run(Code.toUpper)
        XCTAssertEqual(text, "abc DEF")
        assertSelection(pos(0, 4), pos(0, 7))
    }

    func testMultiLineSelection() {
        load("ab\ncd\nef")
        view.setSelection(from: pos(0, 1), to: pos(2, 1))
        run(Code.toUpper)
        XCTAssertEqual(text, "aB\nCD\nEf")
        assertSelection(pos(0, 1), pos(2, 1))
        assertUndo("ab\ncd\nef")
    }

    func testBoxConversionClearsSelectionAndMovesCaretToTopLeft() {
        load("abcdef\nghijkl\nmnopqr")
        view.setBoxSelection(EditorBoxRange(top: 0, bottom: 2, left: 1 * w, right: 3 * w))
        run(Code.toUpper)
        XCTAssertEqual(text, "aBCdef\ngHIjkl\nmNOpqr")
        XCTAssertFalse(view.hasSelection, "矩形選択は解除")
        assertCaret(0, 1)
        assertUndo("abcdef\nghijkl\nmnopqr")
    }

    func testTabToSpaceUsesTheColumn() {
        // 選択の始まりの桁で TAB の幅が決まる（TAB 幅 4）
        load("ab\tc")
        view.setSelection(from: pos(0, 2), to: pos(0, 3))
        run(Code.tabToSpace)
        XCTAssertEqual(text, "ab  c")
        assertSelection(pos(0, 2), pos(0, 4))
    }

    // MARK: - 日付・時刻

    func testInsertDateUsesTheFormatSetting() {
        // 書式の「カスタム」（原版 共通設定 > 書式）
        _ = EditorCore.setCommonSetting("1", section: "Common", key: "nDateFormatType")
        _ = EditorCore.setCommonSetting("yyyy'/'MM'/'dd", section: "Common", key: "szDateFormat")
        let date = Date(timeIntervalSince1970: 1_796_000_000)	// 2026-11-30
        XCTAssertEqual(EditorTextView.dateText(date), WindowsDateFormat.date(date, type: 1, format: "yyyy'/'MM'/'dd"))
        load("[]", caret: pos(0, 1))
        let before = EditorTextView.dateText(Date())
        run(Code.insDate)
        let after = EditorTextView.dateText(Date())
        XCTAssertTrue(text == "[" + before + "]" || text == "[" + after + "]", text)
        XCTAssertEqual(text.count, 12, "yyyy/MM/dd")
        assertCaret(0, 11)
        assertUndo("[]")
    }

    func testInsertTimeReplacesSelection() {
        _ = EditorCore.setCommonSetting("1", section: "Common", key: "nTimeFormatType")
        _ = EditorCore.setCommonSetting("HH'h'mm", section: "Common", key: "szTimeFormat")
        load("a-b")
        view.setSelection(from: pos(0, 1), to: pos(0, 2))
        let before = EditorTextView.timeText(Date())
        run(Code.insTime)
        let after = EditorTextView.timeText(Date())
        XCTAssertTrue(text == "a" + before + "b" || text == "a" + after + "b", text)
        XCTAssertFalse(view.hasSelection)
        assertCaret(0, 6)
        assertUndo("a-b")
    }

    func testInsertDateInBoxSelectionInsertsOnEachLine() {
        // 原版 Command_INSTEXT：矩形選択は各行に入れる（Command_INDENT）
        _ = EditorCore.setCommonSetting("1", section: "Common", key: "nDateFormatType")
        _ = EditorCore.setCommonSetting("'D'", section: "Common", key: "szDateFormat")
        load("ab\ncd")
        view.setBoxSelection(EditorBoxRange(top: 0, bottom: 1, left: 1 * w, right: 1 * w))
        run(Code.insDate)
        XCTAssertEqual(text, "aDb\ncDd")
        assertUndo("ab\ncd")
    }

    func testStandardDateFormat() {
        // 「標準」は長い日付（原版 DATE_LONGDATE）、時刻は H:mm:ss
        _ = EditorCore.setCommonSetting("0", section: "Common", key: "nDateFormatType")
        _ = EditorCore.setCommonSetting("0", section: "Common", key: "nTimeFormatType")
        let date = Date(timeIntervalSince1970: 1_796_000_000)
        XCTAssertEqual(EditorTextView.dateText(date), WindowsDateFormat.date(date, type: 0, format: ""))
        XCTAssertEqual(EditorTextView.timeText(date), WindowsDateFormat.time(date, type: 0, format: ""))
    }

    // MARK: - 最近使ったファイル・フォルダー

    func testInsertRecentFilesAndFolders() throws {
        let url = TestCore.home.appendingPathComponent("convert-recent.txt")
        try "x\n".write(to: url, atomically: true, encoding: .utf8)
        let other = try XCTUnwrap(EditorDocument())
        XCTAssertEqual(other.open(path: url.path), .success)
        other.addToRecent(caret: pos(0, 0), viewTopLine: 0)
        XCTAssertEqual(EditorCore.recentFiles.first?.path, url.path)

        view.document.newLineEol = .crlf
        load("")
        run(Code.insFileUsedRecently)
        let files = EditorCore.recentFiles.map(\.path)
        XCTAssertEqual(text, files.map { $0 + "\r\n" }.joined(), "履歴の順、入力改行コード")
        XCTAssertTrue(text.hasPrefix(url.path + "\r\n"))
        assertUndo("")

        view.document.newLineEol = .lf
        load("")
        run(Code.insFolderUsedRecently)
        XCTAssertEqual(text, EditorCore.recentFolders.map { $0.path + "\n" }.joined())
        XCTAssertEqual(EditorTextView.pathLines(["/a/", "/b/"], eol: .crlf), "/a/\r\n/b/\r\n")
        XCTAssertEqual(EditorTextView.pathLines([], eol: .crlf), "")
    }

    // MARK: - コントロールコード

    func testCtrlCodeDialogListsTheOriginalCodes() throws {
        let dialog = try XCTUnwrap(CtrlCodeDialog())
        let list = try XCTUnwrap(dialog.list)
        XCTAssertEqual(list.rows.count, 33, "0x00～0x1F と 0x7F")
        XCTAssertEqual(list.rows[0], ["0x00", "^@", "NUL", "空文字"])
        XCTAssertEqual(list.rows[9], ["0x09", "^I", "HT", "タブ"])
        XCTAssertEqual(list.rows[27], ["0x1B", "^[", "ESC", "エスケープ"])
        XCTAssertEqual(list.rows[32], ["0x7F", "^?", "DEL", "削除"])
        XCTAssertEqual(list.table.tableColumns.map(\.title), ["コード", "表記", "名前", "説明"])
        XCTAssertEqual(list.selectedRow, 0, "最初の行を選択")
        XCTAssertEqual(dialog.window.title, "コントロールコード")
    }

    /// 一覧の文字が列の幅に収まる（切れない）。日本語・英語・中国語
    func testCtrlCodeListTextsFitTheColumns() throws {
        for language in ["ja", "en", "zh-Hans"] {
            try LocalizationTests.inLanguage(language) {
                let dialog = try XCTUnwrap(CtrlCodeDialog())
                let list = try XCTUnwrap(dialog.list)
                let columns = list.table.tableColumns
                for (index, column) in columns.enumerated() {
                    let texts = [column.title] + list.rows.map { $0[index] }
                    for text in texts {
                        let width = (text as NSString).size(withAttributes: [.font: PropPage.font]).width
                        XCTAssertLessThanOrEqual(width + 4, column.width, "\(language) 列 \(index)：\(text)")
                    }
                }
                // 列の合計は一覧の幅に収まる（横スクロールしない）
                let total = columns.reduce(0) { $0 + $1.width + list.table.intercellSpacing.width }
                XCTAssertLessThanOrEqual(total, (list.table.enclosingScrollView?.contentSize.width ?? 0) + 1, language)
                // ボタンの右端は一覧の右端に揃う（原版）
                let scroll = try XCTUnwrap(list.table.enclosingScrollView)
                let help = try XCTUnwrap(dialog.window.contentView?.subviews.compactMap { $0 as? NSButton }.map(\.frame.maxX).max())
                XCTAssertEqual(help, scroll.frame.maxX, accuracy: 0.5, language)
            }
        }
    }

    func testCtrlCodeDialogInsertsTheChosenCode() throws {
        load("ab", caret: pos(0, 1))
        CtrlCodeDialog.runModal = { dialog in
            dialog.list?.select(13)	// CR
            dialog.buttonClicked("IDOK")
            return true
        }
        KeyMacroRecorder.shared.start(in: window)
        run(Code.ctrlCodeDialog)
        KeyMacroRecorder.shared.stop()
        XCTAssertEqual(text, "a\rb", "CR はそのまま（改行にしない。原版 F_CTRL_CODE）")
        assertUndo("ab")
        // キーマクロには F_CTRL_CODE(13) を記録
        XCTAssertEqual(KeyMacroRecorder.shared.calls.map(\.code), [MacroHost.Code.ctrlCode])
        XCTAssertEqual(KeyMacroRecorder.shared.calls.first?.args.first?.text, "13")
    }

    func testCtrlCodeDialogKeyAndCancel() throws {
        load("", caret: pos(0, 0))
        CtrlCodeDialog.runModal = { dialog in dialog.selectKey("a") }	// A キー → ^A（SOH）で決定
        run(Code.ctrlCodeDialog)
        XCTAssertEqual(text, "\u{01}")
        CtrlCodeDialog.runModal = { dialog in
            dialog.buttonClicked("IDCANCEL")
            return false
        }
        run(Code.ctrlCodeDialog)
        XCTAssertEqual(text, "\u{01}", "キャンセルは何もしない")
        let dialog = try XCTUnwrap(CtrlCodeDialog())
        XCTAssertFalse(dialog.selectKey("1"), "表記にない文字")
        XCTAssertTrue(dialog.selectKey("?"))
        XCTAssertEqual(dialog.selectedCode, 0x7F)
    }

    func testCtrlCodeDialogInOtherLanguages() throws {
        try LocalizationTests.inLanguage("en") {
            let dialog = try XCTUnwrap(CtrlCodeDialog())
            XCTAssertEqual(dialog.list?.rows[0], ["0x00", "^@", "NUL", "Empty Code"])
            XCTAssertEqual(dialog.list?.table.tableColumns.map(\.title), ["Code", "Symbol", "Name", "Desc."])
        }
        try LocalizationTests.inLanguage("zh-Hans") {
            let dialog = try XCTUnwrap(CtrlCodeDialog())
            XCTAssertEqual(dialog.list?.rows[32], ["0x7F", "^?", "DEL", "删除符"])
        }
    }

    // MARK: - 再変換

    func testReconvertSendsKeysOnlyWithJapaneseInput() {
        var sent = 0
        EditorTextView.sendReconvertKeys = { _ in sent += 1 }
        load("かんじ")
        view.setSelection(from: pos(0, 0), to: pos(0, 3))
        EditorTextView.reconvertInputSourceAvailable = { false }
        run(Code.reconvert)
        XCTAssertEqual(sent, 0, "再変換できる入力メソッドでなければ何もしない")
        EditorTextView.reconvertInputSourceAvailable = { true }
        run(Code.reconvert)
        XCTAssertEqual(sent, 1)
        assertSelection(pos(0, 0), pos(0, 3))
        // 矩形選択中は何もしない（原版 SetReconvertStruct）
        view.setBoxSelection(EditorBoxRange(top: 0, bottom: 0, left: 0, right: 2 * w))
        run(Code.reconvert)
        XCTAssertEqual(sent, 1)
    }

    func testReconvertRangeOfMultiLineSelection() {
        // 原版 SetReconvertStruct：複数行の選択はカーソルの行の部分だけ
        load("abc\ndef\nghi")
        view.setSelection(from: pos(0, 1), to: pos(2, 2))	// カーソルは 2 行目（下）
        XCTAssertEqual(rangeText(view.reconvertRange()), "2:0-2:2")
        view.setSelection(from: pos(2, 2), to: pos(0, 1))	// カーソルは 0 行目（上）
        XCTAssertEqual(rangeText(view.reconvertRange()), "0:1-0:3")
        view.setSelection(from: pos(0, 1), to: pos(2, 0))	// カーソルが下側行頭 → 前の行の全体
        XCTAssertEqual(rangeText(view.reconvertRange()), "1:0-1:3")
        view.setSelection(from: pos(2, 1), to: pos(0, 3))	// カーソルが上側行末 → 次の行の全体
        XCTAssertEqual(rangeText(view.reconvertRange()), "1:0-1:3")
        view.setSelection(from: pos(1, 1), to: pos(1, 2))
        XCTAssertEqual(rangeText(view.reconvertRange()), "1:1-1:2")
        view.clearSelection()
        XCTAssertNil(view.reconvertRange(), "選択なし：カーソルの位置")
        // 再変換は選択をその範囲にしてから入力メソッドに渡す
        EditorTextView.reconvertInputSourceAvailable = { true }
        EditorTextView.sendReconvertKeys = { _ in }
        view.setSelection(from: pos(0, 1), to: pos(2, 2))
        run(Code.reconvert)
        assertSelection(pos(2, 0), pos(2, 2))
    }

    func testReconvertReplacesTheRangeWithMarkedText() {
        // 入力メソッドの再変換：setMarkedText の replacementRange で選択範囲を未確定文字にして、確定する
        load("xかんじy")
        view.setSelection(from: pos(0, 1), to: pos(0, 4))
        let range = view.selectedRange()
        XCTAssertEqual(view.attributedSubstring(forProposedRange: range, actualRange: nil)?.string, "かんじ")
        view.setMarkedText("漢字", selectedRange: NSRange(location: 0, length: 2), replacementRange: range)
        XCTAssertTrue(view.hasMarkedText())
        view.insertText("漢字", replacementRange: NSRange(location: NSNotFound, length: 0))
        XCTAssertEqual(text, "x漢字y")
        assertUndo("xかんじy")
    }

    /// ことえり（macOS 26）の再変換の実際の呼び出し（実機の记录）：選択範囲を replacementRange で未確定の空白に換え、
    /// 空の未確定文字を経て候補を出し、確定する。撤销一次就回到再変換之前（原版：再変換的结果是一次操作）
    func testKotoeriReconversionSequenceIsOneUndo() {
        let none = NSRange(location: NSNotFound, length: 0)
        load("xかんじy")
        view.setSelection(from: pos(0, 1), to: pos(0, 4))
        view.setMarkedText(" ", selectedRange: NSRange(location: 0, length: 1), replacementRange: NSRange(location: 1, length: 3))
        XCTAssertEqual(text, "xy")
        view.setMarkedText("", selectedRange: NSRange(location: 0, length: 0), replacementRange: none)
        view.setMarkedText("かんじ", selectedRange: NSRange(location: 0, length: 3), replacementRange: none)
        view.setMarkedText("漢字", selectedRange: NSRange(location: 0, length: 2), replacementRange: none)
        view.insertText("漢字", replacementRange: none)
        XCTAssertFalse(view.hasMarkedText())
        XCTAssertEqual(text, "x漢字y")
        assertCaret(0, 3)
        assertUndo("xかんじy")
        // 确定是 unmarkText（例：别的窗口抢走焦点）时也一样
        load("xかんじy")
        view.setMarkedText("かんじ", selectedRange: NSRange(location: 0, length: 3), replacementRange: NSRange(location: 1, length: 3))
        view.unmarkText()
        XCTAssertEqual(text, "xかんじy")
        XCTAssertFalse(view.document.canRedo)
        XCTAssertEqual(view.document.undo(), .success)
        XCTAssertEqual(text, "xかんじy", "撤销的是再変換（换成同样的文字），不是删除")
    }

    func testReconversionCancelledDoesNotMergeLaterInput() {
        // 再変換被取消（未确定文字清空）后，在别的地方输入：不把以前的删除撤销
        let none = NSRange(location: NSNotFound, length: 0)
        load("xかんじy")
        view.setMarkedText(" ", selectedRange: NSRange(location: 0, length: 1), replacementRange: NSRange(location: 1, length: 3))
        view.setMarkedText("", selectedRange: NSRange(location: 0, length: 0), replacementRange: none)
        XCTAssertEqual(text, "xy")
        view.setCaret(pos(0, 2))
        view.insertText("z", replacementRange: none)
        XCTAssertEqual(text, "xyz")
    }

    func testEmptyCommitKeepsSelection() {
        // 输入法确定空文字（实机：日文输入法收到「かな」键时）：没有未确定文字时不删除选择范围
        load("日本語")
        view.setSelection(from: pos(0, 0), to: pos(0, 3))
        view.insertText("", replacementRange: NSRange(location: NSNotFound, length: 0))
        XCTAssertEqual(text, "日本語")
        assertSelection(pos(0, 0), pos(0, 3))
    }

    private func rangeText(_ range: EditorRange?) -> String {
        guard let range else { return "nil" }
        return "\(range.from.line):\(range.from.column)-\(range.to.line):\(range.to.column)"
    }
}
