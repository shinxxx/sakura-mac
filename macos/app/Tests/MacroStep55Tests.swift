// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge
import XCTest

/// 第 55 步：上架前必须的命令和宏用的小命令（App の部分）。
/// - マクロ：FileSaveAs・PutFile・InsFile・FileOpen・SetFontSize・SelectCountMode・ReDraw・ChangeInsertSpace・
///   IsCurTypeExt・IsSameTypeExt・GetStrWidth・GetStrLayoutLength・GetDefaultCharLength・GetLineAttribute（引数の誤り・失敗も）
/// - オートスクロール：中ボタンの押す・動かす・放す、0.2 秒ごとのスクロールの量（原版 relPos / 8 - 1）、光标の形、開始位置の印、終わる条件
/// - 原版の光标ファイル（.cur）の読み込み
/// Windows 版と同じ結果になることは JSMacroTests.testWindowsCompare55 と CI の macro-windows で確かめる
final class MacroStep55Tests: XCTestCase {
    private var window: NSWindow!
    private var scrollView: NSScrollView!
    private var view: EditorTextView!
    private var errors: [(String, String)] = []
    private var warnings: [String] = []
    private var savedShowError: ((String, String) -> Void)!
    private var savedShowWarning: ((String) -> Void)!
    private var savedOpenFile: ((String, Int, Bool, String) -> Void)!
    private var savedFileDialog: ((Bool, String) -> String?)!
    private var savedMouseLocation: (() -> NSPoint)!
    private var savedSettings: [String: [String: String]] = [:]
    private var tempDir: URL!
    private var mouse = NSPoint(x: 500, y: 400)

    override func setUpWithError() throws {
        _ = TestCore.home
        _ = NSApplication.shared
        let document = try XCTUnwrap(EditorDocument())
        window = NSWindow(contentRect: NSRect(x: 200, y: 200, width: 600, height: 400), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
        scrollView.hasVerticalScroller = true
        view = EditorTextView(document: document)
        view.pasteboard = NSPasteboard(name: NSPasteboard.Name("SakuraMacroStep55Tests"))
        scrollView.documentView = view
        window.contentView = scrollView
        window.makeFirstResponder(view)
        view.contentDidChange()
        errors = []
        warnings = []
        savedShowError = MacroHost.showError
        savedShowWarning = MacroHost.showWarning
        savedOpenFile = MacroHost.openFile
        savedFileDialog = MacroHost.fileDialog
        savedMouseLocation = EditorTextView.autoScrollMouseLocation
        MacroHost.showError = { [weak self] in self?.errors.append(($0, $1)) }
        MacroHost.showWarning = { [weak self] in self?.warnings.append($0) }
        EditorTextView.autoScrollMouseLocation = { [weak self] in self?.mouse ?? .zero }
        EditorTextView.autoScrollUsesTimer = false
        tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("MacroStep55Tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDown() {
        view.autoScrollExit()
        MacroHost.showError = savedShowError
        MacroHost.showWarning = savedShowWarning
        MacroHost.openFile = savedOpenFile
        MacroHost.fileDialog = savedFileDialog
        EditorTextView.autoScrollMouseLocation = savedMouseLocation
        EditorTextView.autoScrollUsesTimer = true
        for (section, values) in savedSettings { EditorCore.setCommonSettings(values, section: section) }
        savedSettings = [:]
        EditorTextView.resetFont()
        try? FileManager.default.removeItem(at: tempDir)
        window.close()
        window = nil
        view = nil
    }

    /// 共通設定を一時的に変える（tearDown で戻す）
    private func setSettings(_ section: String, _ values: [String: String]) {
        for key in values.keys where savedSettings[section]?[key] == nil {
            savedSettings[section, default: [:]][key] = EditorCore.commonSetting(section: section, key: key) ?? ""
        }
        XCTAssertTrue(EditorCore.setCommonSettings(values, section: section), "\(values)")
    }

    private func load(_ text: String) {
        XCTAssertEqual(view.document.insert(text, at: EditorPosition(line: 0, column: 0)), .success)
        view.contentDidChange()
        view.setCaret(EditorPosition(line: 0, column: 0))
    }

    private var text: String { view.document.text }

    @discardableResult
    private func command(_ code: Int, _ args: [String]) -> Bool {
        MacroHost.handleCommand(code, args, view: view)
    }

    private func function(_ code: Int, _ args: [MacroValue]) -> MacroValue? {
        MacroHost.handleFunction(code, args, view: view)
    }

    private func path(_ name: String) -> String { tempDir.appendingPathComponent(name).path }

    private func bytes(_ name: String) -> [UInt8]? {
        (try? Data(contentsOf: tempDir.appendingPathComponent(name))).map { [UInt8]($0) }
    }

    // MARK: - PutFile・InsFile

    func testPutFileWholeAndSelection() {
        load("abc\r\nあい")
        view.document.setEncoding(4, bom: false)	// UTF-8
        XCTAssertTrue(command(MacroHost.Code.putFile, [path("sjis.txt"), "0", "0"]))
        XCTAssertEqual(bytes("sjis.txt"), [0x61, 0x62, 0x63, 0x0D, 0x0A, 0x82, 0xA0, 0x82, 0xA2])
        XCTAssertTrue(command(MacroHost.Code.putFile, [path("auto.txt"), "99"]))	// 今の文字コード（UTF-8）
        XCTAssertEqual(bytes("auto.txt"), [0x61, 0x62, 0x63, 0x0D, 0x0A, 0xE3, 0x81, 0x82, 0xE3, 0x81, 0x84])
        XCTAssertTrue(command(MacroHost.Code.putFile, [path("default.txt")]))	// 省略は 0（SJIS）
        XCTAssertEqual(bytes("default.txt"), bytes("sjis.txt"))
        // 選択範囲だけ。選択がなければファイルを作らない（原版：0 バイトなら書かない）
        XCTAssertTrue(command(MacroHost.Code.putFile, [path("nosel.txt"), "0", "1"]))
        XCTAssertNil(bytes("nosel.txt"))
        view.setSelection(from: EditorPosition(line: 0, column: 2), to: EditorPosition(line: 1, column: 1))
        XCTAssertTrue(command(MacroHost.Code.putFile, [path("sel.txt"), "0", "1"]))
        XCTAssertEqual(bytes("sel.txt"), [0x63, 0x0D, 0x0A, 0x82, 0xA0])
        // 文書のファイル名・更新は変わらない
        XCTAssertEqual(view.document.path, "")
        XCTAssertEqual(view.document.encoding, 4)
        XCTAssertTrue(errors.isEmpty && warnings.isEmpty, "\(errors) \(warnings)")
    }

    func testPutFileErrors() {
        load("abc")
        XCTAssertFalse(command(MacroHost.Code.putFile, []), "ファイル名がない")
        XCTAssertEqual(errors.map(\.1), ["ファイル名が指定されていません．"])
        XCTAssertTrue(command(MacroHost.Code.putFile, [""]), "空のファイル名は何もしない（マクロは続く）")
        XCTAssertTrue(warnings.isEmpty)
        let bad = tempDir.appendingPathComponent("no/such/dir/x.txt").path
        XCTAssertTrue(command(MacroHost.Code.putFile, [bad, "0", "0"]))
        XCTAssertEqual(warnings.count, 1)
        XCTAssertTrue(warnings.first?.hasPrefix("'\(bad)'\n") == true, warnings.first ?? "")
    }

    func testInsFileAtCaretAndReplacingSelection() throws {
        try Data([0x82, 0xA0, 0x0D, 0x0A, 0x78]).write(to: tempDir.appendingPathComponent("in.txt"))	// 「あ」CRLF「x」
        load("12345")
        view.setCaret(EditorPosition(line: 0, column: 2))
        XCTAssertTrue(command(MacroHost.Code.insFile, [path("in.txt"), "0", "0"]))
        XCTAssertEqual(text, "12あ\r\nx345")
        XCTAssertEqual([view.caret.line, view.caret.column], [1, 1], "挿入した文字の後")
        XCTAssertFalse(view.hasSelection)
        // 選択範囲は置き換えて、挿入した部分を選ぶ
        view.setSelection(from: EditorPosition(line: 1, column: 1), to: EditorPosition(line: 1, column: 3))
        try Data("ÀB".utf8).write(to: tempDir.appendingPathComponent("u8.txt"))
        XCTAssertTrue(command(MacroHost.Code.insFile, [path("u8.txt"), "4"]))
        XCTAssertEqual(text, "12あ\r\nxÀB5")
        XCTAssertEqual(view.macroSelectedText, "ÀB")
        XCTAssertTrue(warnings.isEmpty, "\(warnings)")
        // 開けないファイル（原版 STR_GREP_ERR_FILEOPEN）
        XCTAssertTrue(command(MacroHost.Code.insFile, [path("none.txt"), "0"]))
        XCTAssertEqual(warnings, ["file open error [\(path("none.txt"))]\r\n"])
        XCTAssertEqual(text, "12あ\r\nxÀB5", "変わらない")
        XCTAssertFalse(command(MacroHost.Code.insFile, []))
        XCTAssertEqual(errors.map(\.1), ["ファイル名が指定されていません．"])
    }

    // MARK: - FileSaveAs・FileOpen

    func testFileSaveAs() {
        load("a\r\nあ\r\n")
        view.document.setEncoding(4, bom: false)
        XCTAssertFalse(command(MacroHost.Code.fileSaveAs, [""]))
        XCTAssertFalse(command(MacroHost.Code.fileSaveAs, []))
        XCTAssertEqual(errors.map(\.1), ["保存ファイル名が指定されていません．", "保存ファイル名が指定されていません．"])
        // SJIS・LF
        XCTAssertTrue(command(MacroHost.Code.fileSaveAs, [path("s.txt"), "0", "2"]))
        XCTAssertEqual(bytes("s.txt"), [0x61, 0x0A, 0x82, 0xA0, 0x0A])
        XCTAssertEqual(view.document.path, path("s.txt"))
        XCTAssertEqual(view.document.encoding, 0)
        XCTAssertFalse(view.document.isModified)
        // 文字コードを変えるとき BOM は変える前の文字コードの既定（SJIS → なし）。改行 1 は CRLF
        XCTAssertTrue(command(MacroHost.Code.fileSaveAs, [path("u.txt"), "4", "1"]))
        XCTAssertEqual(bytes("u.txt"), [0x61, 0x0D, 0x0A, 0xE3, 0x81, 0x82, 0x0D, 0x0A])
        // 文字コードの省略・不正な文字コード（-1、12345）は変えない
        XCTAssertTrue(command(MacroHost.Code.fileSaveAs, [path("k.txt"), "12345"]))
        XCTAssertEqual(view.document.encoding, 4)
        XCTAssertEqual(bytes("k.txt"), bytes("u.txt"))
        XCTAssertEqual(errors.count, 2)
    }

    func testFileOpenArguments() {
        var opened: [(String, Int, Bool, String)] = []
        MacroHost.openFile = { opened.append(($0, $1, $2, $3)) }
        XCTAssertFalse(command(MacroHost.Code.fileOpen2, []))
        XCTAssertEqual(errors.map(\.1), ["読み込みファイル名が指定されていません．"])
        XCTAssertTrue(command(MacroHost.Code.fileOpen2, [path("a.txt")]))
        XCTAssertTrue(command(MacroHost.Code.fileOpen2, [path("b.txt"), "4", "1", "def.txt"]))
        XCTAssertEqual(opened.map(\.0), [path("a.txt"), path("b.txt")])
        XCTAssertEqual(opened.map(\.1), [99, 4], "省略は自動選択（CODE_AUTODETECT）")
        // 第 8 次全面测试（C14）：3 つ目はビューモード、4 つ目は既定のファイル名
        XCTAssertEqual(opened.map(\.2), [false, true])
        XCTAssertEqual(opened.map(\.3), ["", "def.txt"])
    }

    // MARK: - 関数

    func testTypeExtensions() {
        let txt = EditorCore.typeIndex(ofExtension: "txt")
        XCTAssertNotEqual(txt, EditorCore.typeIndex(ofExtension: "cpp"))
        XCTAssertEqual(EditorCore.typeIndex(ofExtension: "c"), EditorCore.typeIndex(ofExtension: "cpp"))
        XCTAssertEqual(function(MacroHost.Code.isSameTypeExt, [.string("c"), .string("cpp")]), .int(1))
        XCTAssertEqual(function(MacroHost.Code.isSameTypeExt, [.string("c"), .string("txt")]), .int(0))
        XCTAssertNil(function(MacroHost.Code.isSameTypeExt, [.string("c")]), "引数は 2 つ")
        let cur = view.document.typeIndex
        XCTAssertEqual(function(MacroHost.Code.isCurTypeExt, [.string("txt")]), .int(cur == txt ? 1 : 0))
        XCTAssertNil(function(MacroHost.Code.isCurTypeExt, []))
    }

    func testStrWidthAndLayoutLength() {
        XCTAssertEqual(function(MacroHost.Code.getStrWidth, [.string("ab\tあ")]), .int(view.document.strWidth("ab\tあ", startColumn: 1)))
        XCTAssertEqual(function(MacroHost.Code.getStrWidth, [.string("abc"), .int(5)]), .int(3))
        XCTAssertEqual(function(MacroHost.Code.getStrWidth, [.string("あ"), .string("1")]), .int(2))
        XCTAssertNil(function(MacroHost.Code.getStrWidth, [.string("a"), .string("x")]), "桁が数でない")
        XCTAssertNil(function(MacroHost.Code.getStrWidth, []))
        let unit = view.layoutUnit
        XCTAssertEqual(function(MacroHost.Code.getDefaultCharLength, []), .int(unit))
        XCTAssertEqual(function(MacroHost.Code.getStrLayoutLength, [.string("abc")]), .int(3 * unit))
        XCTAssertEqual(function(MacroHost.Code.getStrLayoutLength, [.string("あ")]), .int(2 * unit))
        XCTAssertNil(function(MacroHost.Code.getStrLayoutLength, []))
    }

    func testLineAttributes() {
        load("a\nb\nc")
        view.setCaret(EditorPosition(line: 1, column: 0))
        XCTAssertEqual(function(MacroHost.Code.getLineAttribute, [.int(1), .int(0)]), .int(1), "変更行")
        XCTAssertEqual(function(MacroHost.Code.getLineAttribute, [.int(0), .int(2)]), .int(0), "0 はカーソル行")
        view.document.setBookmark(true, line: 1)
        XCTAssertEqual(function(MacroHost.Code.getLineAttribute, [.int(0), .int(2)]), .int(1), "ブックマーク")
        XCTAssertEqual(function(MacroHost.Code.getLineAttribute, [.int(2), .int(2)]), .int(1))
        XCTAssertEqual(function(MacroHost.Code.getLineAttribute, [.int(1), .int(2)]), .int(0))
        XCTAssertEqual(function(MacroHost.Code.getLineAttribute, [.int(3), .int(3)]), .int(0), "差分なし")
        XCTAssertEqual(function(MacroHost.Code.getLineAttribute, [.int(3), .int(4)]), .int(0))
        XCTAssertNil(function(MacroHost.Code.getLineAttribute, [.int(-1), .int(0)]), "負の行")
        XCTAssertNil(function(MacroHost.Code.getLineAttribute, [.int(4), .int(0)]), "ない行")
        XCTAssertNil(function(MacroHost.Code.getLineAttribute, [.int(1), .int(5)]), "ない種類")
        XCTAssertNil(function(MacroHost.Code.getLineAttribute, [.int(1)]))
    }

    func testChangeInsertSpace() {
        let before = view.document.insertSpace
        defer { view.document.insertSpace = before }
        view.document.insertSpace = false
        XCTAssertEqual(function(MacroHost.Code.chgInsSpace, [.int(1)]), .int(0))
        XCTAssertTrue(view.document.insertSpace)
        XCTAssertEqual(function(MacroHost.Code.chgInsSpace, [.int(2)]), .int(1), "0・1 以外は取得だけ")
        XCTAssertTrue(view.document.insertSpace)
        _ = CommandTable.perform(30260, from: view)	// F_INDENT_TAB（TAB キー）
        XCTAssertEqual(text, String(repeating: " ", count: view.document.viewSettings.tabColumns), "TAB の代わりに空白")
        view.macroInsertCharacter(9, code: MacroHost.Code.wchar)
        XCTAssertTrue(text.hasSuffix("\t"), "Char(9) はいつも TAB の文字（原版 Command_WCHAR）")
        XCTAssertTrue(command(MacroHost.Code.chgInsSpace, ["0"]), "命令としても使える")
        XCTAssertFalse(view.document.insertSpace)
        XCTAssertNil(function(MacroHost.Code.chgInsSpace, []))
    }

    // MARK: - フォントサイズ設定

    func testSetFontSize() {
        EditorTextView.resetFont()
        command(MacroHost.Code.setFontSize, ["140", "0", "0"])	// 共通設定 14pt
        XCTAssertEqual(EditorTextView.fontSize, 14)
        XCTAssertNil(EditorTextView.zoomedFontSize)
        command(MacroHost.Code.setFontSize, ["0", "1", "0"])	// 一段大きく（原版の倍率表、0.5pt 単位）
        XCTAssertGreaterThan(EditorTextView.fontSize, 14)
        command(MacroHost.Code.setFontSize, ["5000", "0", "0"])	// 上限 72pt
        XCTAssertEqual(EditorTextView.fontSize, 72)
        command(MacroHost.Code.setFontSize, ["120", "0", "0"])
        // 一時的（mode 2）：共通設定は変えない
        command(MacroHost.Code.setFontSize, ["200", "0", "2"])
        XCTAssertEqual(EditorTextView.fontSize, 12)
        XCTAssertEqual(EditorTextView.displayFontSize, 20)
        command(MacroHost.Code.setFontSize, ["0", "0", "2"])	// 変わらない
        XCTAssertEqual(EditorTextView.displayFontSize, 20)
        command(MacroHost.Code.setFontSize, ["100", "0", "3"])	// mode が範囲外：何もしない
        XCTAssertEqual(EditorTextView.displayFontSize, 20)
        // タイプ別設定（mode 1）：タイプ別フォントを有効にして大きさを書く
        let section = "Types(\(view.document.typeIndex))"
        setSettings(section, ["bUseTypeFont": "0", "nPointSize": "0", "lf": "", "lfFaceName": ""])
        command(MacroHost.Code.setFontSize, ["160", "0", "1"])
        XCTAssertEqual(EditorCore.commonSetting(section: section, key: "bUseTypeFont"), "1")
        XCTAssertEqual(EditorCore.commonSetting(section: section, key: "nPointSize"), "160")
        XCTAssertEqual(EditorCore.commonSetting(section: section, key: "lf")?.split(separator: ",").first, "-21")	// 96 DPI の 16pt
        XCTAssertEqual(EditorCore.commonSetting(section: section, key: "lfFaceName"), EditorTextView.fontName)
        command(MacroHost.Code.setFontSize, ["0", "-1", "1"])	// タイプ別フォントの大きさから一段小さく
        XCTAssertLessThan(Int(EditorCore.commonSetting(section: section, key: "nPointSize") ?? "") ?? 999, 160)
        XCTAssertEqual(EditorTextView.fontSize, 12, "共通設定のフォントは変わらない")
    }

    // MARK: - 文字カウント方法・再描画

    func testSelectCountModeAndSelectionInfo() {
        setSettings("Statusbar", ["DispSelectCountByByte": "0"])
        load("abc\r\nあい")
        view.document.setEncoding(4, bom: false)
        XCTAssertEqual(view.selectionInfoMessage, "")
        view.setSelection(from: EditorPosition(line: 0, column: 1), to: EditorPosition(line: 1, column: 2))
        XCTAssertEqual(view.selectionInfoMessage, "6 chars (2 lines) selected.")	// bc + CRLF(2) + あい
        XCTAssertFalse(view.selectCountByByte)
        command(MacroHost.Code.selectCountMode, ["2"])
        XCTAssertEqual(view.selectionInfoMessage, "10 bytes (2 lines) selected.")	// UTF-8：2 + 2 + 6
        command(MacroHost.Code.selectCountMode, ["0"])	// トグル
        XCTAssertEqual(view.selectCountMode, 1)
        XCTAssertEqual(view.selectionInfoMessage, "6 chars (2 lines) selected.")
        _ = CommandTable.perform(MacroHost.Code.selectCountMode, from: view)	// メニュー・キー：トグル
        XCTAssertEqual(view.selectCountMode, 2)
        command(MacroHost.Code.selectCountMode, ["7"])	// ほかの値は何もしない
        XCTAssertEqual(view.selectCountMode, 2)
        let item = NSMenuItem(title: "", action: #selector(EditorTextView.selectCountModeCommand(_:)), keyEquivalent: "")
        XCTAssertTrue(view.validateMenuItem(item))
        XCTAssertEqual(item.state, .on, "バイト数のときチェック")
        // 窓口の設定が 0 のときは共通設定
        view.selectCountMode = 0
        setSettings("Statusbar", ["DispSelectCountByByte": "1"])
        XCTAssertTrue(view.selectCountByByte)
        XCTAssertTrue(view.validateMenuItem(item))
        XCTAssertEqual(item.state, .on)
        // 選択がないとき：矩形選択中・選択ロック中
        view.clearSelection()
        view.selectingLock = true
        XCTAssertEqual(view.selectionInfoMessage, "selecting")
        view.selectingLock = false
        XCTAssertTrue(errors.isEmpty, "\(errors)")
    }

    func testRedraw() {
        load("abc")
        view.needsDisplay = false
        XCTAssertTrue(CommandTable.perform(MacroHost.Code.redraw, from: view))
        XCTAssertTrue(view.needsDisplay)
        XCTAssertTrue(command(MacroHost.Code.redraw, []))
    }

    // MARK: - オートスクロール

    private func longDocument() {
        load((1...300).map { "line \($0)" }.joined(separator: "\n"))
        view.scrollRow(toTop: 0)
    }

    private func middle(_ type: CGEventType) -> NSEvent {
        let cg = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: .zero, mouseButton: .center)!
        return NSEvent(cgEvent: cg)!
    }

    func testMiddleButtonIsAutoScrollByDefault() {
        XCTAssertEqual(EditorCore.command(forMouseButton: 2, modifiers: []), 30384, "中クリック = オートスクロール（原版の既定）")
        XCTAssertEqual(middle(.otherMouseDown).buttonNumber, 2)
    }

    func testAutoScrollStep() {
        // 原版 AutoScrollOnTimer：relPos / 8（0 方向に切り捨て）を、さらに 0 に 1 近づける
        let cases: [((Int, Int), (Int, Int))] = [
            ((0, 0), (0, 0)), ((0, 7), (0, 0)), ((0, 15), (0, 0)), ((0, 16), (0, 1)), ((0, 80), (0, 9)),
            ((0, -80), (0, -9)), ((-17, 23), (-1, 1)), ((100, -100), (11, -11)), ((-15, -16), (0, -1)),
        ]
        for (offset, expected) in cases {
            let s = EditorTextView.autoScrollStep(offset)
            XCTAssertEqual(s.x, expected.0, "\(offset)")
            XCTAssertEqual(s.y, expected.1, "\(offset)")
        }
    }

    func testAutoScrollDragScrollsAndStopsOnRelease() {
        longDocument()
        mouse = NSPoint(x: 500, y: 400)
        view.otherMouseDown(with: middle(.otherMouseDown))
        XCTAssertEqual(view.autoScroll.mode, 1, "押しただけ")
        mouse.y -= 3	// 4 点以内は始まらない
        view.otherMouseDragged(with: middle(.otherMouseDragged))
        XCTAssertEqual(view.autoScroll.mode, 1)
        mouse.y = 400 - 80	// 下へ 80 点
        view.otherMouseDragged(with: middle(.otherMouseDragged))
        XCTAssertEqual(view.autoScroll.mode, 2)
        XCTAssertTrue(view.autoScroll.dragMode)
        XCTAssertTrue(view.autoScroll.vertical)
        XCTAssertEqual(view.autoScrollCursorName, "down")
        let marker = try? XCTUnwrap(view.autoScroll.marker)
        XCTAssertTrue(marker?.superview === scrollView, "開始位置の印")
        XCTAssertEqual(marker?.frame.size, NSSize(width: 32, height: 32))
        XCTAssertEqual(view.topVisibleRow, 0)
        view.autoScrollTick()
        XCTAssertEqual(view.topVisibleRow, 9, "1 回 9 行")
        view.autoScrollTick()
        XCTAssertEqual(view.topVisibleRow, 18)
        mouse.y = 400 + 40	// 上へ 40 点：4 行ずつ上へ
        view.autoScrollTick()
        XCTAssertEqual(view.topVisibleRow, 14)
        XCTAssertEqual(view.autoScrollCursorName, "up")
        mouse.y = 400 - 10	// 16 点以内：止まる、真ん中の形
        view.autoScrollTick()
        XCTAssertEqual(view.topVisibleRow, 14)
        XCTAssertEqual(view.autoScrollCursorName, "vertical", "縦だけスクロールできるときの真ん中")
        view.otherMouseUp(with: middle(.otherMouseUp))
        XCTAssertEqual(view.autoScroll.mode, 0, "ドラッグは放すと終わる")
        XCTAssertNil(view.autoScroll.marker)
        XCTAssertNil(marker?.superview)
        mouse.y = 400 - 80
        view.autoScrollTick()
        XCTAssertEqual(view.topVisibleRow, 14, "終わったら動かない")
    }

    func testAutoScrollClickAndExitConditions() {
        longDocument()
        // クリック（押して放す）で始まり、もう一度押すと終わる
        view.otherMouseDown(with: middle(.otherMouseDown))
        view.otherMouseUp(with: middle(.otherMouseUp))
        XCTAssertEqual(view.autoScroll.mode, 2)
        XCTAssertFalse(view.autoScroll.dragMode)
        mouse.y -= 80
        view.autoScrollTick()
        XCTAssertEqual(view.topVisibleRow, 9)
        view.otherMouseDown(with: middle(.otherMouseDown))
        XCTAssertEqual(view.autoScroll.mode, 0)
        view.otherMouseUp(with: middle(.otherMouseUp))
        XCTAssertEqual(view.autoScroll.mode, 0, "放しても始まらない")
        // F_AUTOSCROLL の命令（キー・マクロ）：始める・終わる
        XCTAssertTrue(CommandTable.perform(EditorTextView.autoScrollCode, from: view))
        XCTAssertEqual(view.autoScroll.mode, 2)
        XCTAssertTrue(CommandTable.perform(EditorTextView.autoScrollCode, from: view))
        XCTAssertEqual(view.autoScroll.mode, 0)
        // ほかの命令で終わる
        view.autoScrollCommand(nil)
        XCTAssertTrue(CommandTable.perform(30400, from: view))	// F_SELECTWORD
        XCTAssertEqual(view.autoScroll.mode, 0, "ほかの命令で終わる")
        // フォーカスを失うと終わる
        view.autoScrollCommand(nil)
        XCTAssertEqual(view.autoScroll.mode, 2)
        _ = view.resignFirstResponder()
        XCTAssertEqual(view.autoScroll.mode, 0)
    }

    func testAutoScrollNeedsScrollableContent() {
        load("short")
        view.autoScrollCommand(nil)
        XCTAssertEqual(view.autoScroll.mode, 0, "スクロールできないときは始まらない（原版 AutoScrollEnter）")
        XCTAssertNil(view.autoScroll.marker)
    }

    func testMiddleButtonModifiers() {
        // 中ボタンの修飾キー → 原版の Shift・Ctrl・Alt（⌘ と Control はどちらも Ctrl）
        XCTAssertEqual(EditorTextView.mouseModifiers([.shift, .option]), [.shift, .alt])
        XCTAssertEqual(EditorTextView.mouseModifiers([.command]), [.ctrl])
        XCTAssertEqual(EditorTextView.mouseModifiers([.control]), [.ctrl])
        XCTAssertEqual(EditorTextView.middleButtonCommand([.shift, .option]), EditorCore.command(forMouseButton: 2, modifiers: [.shift, .alt]))
    }

    // MARK: - 原版の光标（.cur）

    func testWindowsCursorFiles() throws {
        let images = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../../src/main/resources/images").standardizedFileURL
        let names = ["center", "vertical", "horizontal", "up", "down", "left", "right", "up_left", "up_right", "down_left", "down_right"]
        for name in names {
            let data = try Data(contentsOf: images.appendingPathComponent("auto_scroll_\(name).cur"))
            let cursor = try XCTUnwrap(WindowsCursor(data: data), name)
            XCTAssertEqual(cursor.width, 32, name)
            XCTAssertEqual(cursor.height, 32, name)
            XCTAssertEqual(cursor.hotSpotX, 16, name)
            XCTAssertEqual(cursor.hotSpotY, 16, name)
            let opaque = cursor.pixels.joined().filter { $0 != nil }.count
            XCTAssertGreaterThan(opaque, 20, name)
            XCTAssertLessThan(opaque, 32 * 32, "\(name)：透明な部分がある")
            XCTAssertEqual(cursor.image.size, NSSize(width: 32, height: 32))
        }
        XCTAssertNil(WindowsCursor(data: Data([0, 0, 1, 0])), "壊れたファイル")
        // 開始位置の印（BMP）も読める
        for name in ["center", "vertical", "horizontal"] {
            let image = try XCTUnwrap(NSImage(contentsOf: images.appendingPathComponent("auto_scroll_\(name).bmp")), name)
            XCTAssertEqual(image.representations.first?.pixelsWide, 32, name)
            XCTAssertEqual(image.representations.first?.pixelsHigh, 32, name)
        }
    }
}
