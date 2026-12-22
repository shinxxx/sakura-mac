// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge
import XCTest

/// 第 59 步：复制的各种方式（CopyCommands.swift）、マクロの剪贴板格式函数（ClipboardFormats.swift）、
/// 文件操作（FileOperationCommands.swift）的测试。
///
/// コピーの文字そのものは核心库（macos/core/tests/test-mac-copy-step59.cpp）。ここでは命令（功能编号）が選択・矩形選択・
/// 設定を核心库に渡し、剪贴板に入れること、選択の変化、文書と撤销・重做の履歴を変えないこと、メニューの有効・無効、
/// マクロの GetClipboardByFormat 等のバイト列、文件操作の対象（ファイル・アプリ・访达）と確認を確かめる。
/// Windows 版との対照は JSMacroTests.testWindowsCompare59（Tests/MacroSamples/WindowsCompare59.js）。
final class CopyCommandTests: XCTestCase {
    private var window: NSWindow!
    private var view: EditorTextView!
    private var pasteboard: NSPasteboard!
    private var messages: [String?] = []
    private var savedSettings: [String: String] = [:]
    private var directory: URL!
    private var documents: [SakuraDocument] = []
    private var opened: [URL] = []
    private var savedOpenDocuments: (() -> [NSDocument])!
    private var savedOpenForTagJump: ((URL, @escaping (NSDocument?, Error?) -> Void) -> Void)!
    private var savedBrowserURL: (() -> URL?)!
    private var savedOpenFile: ((URL, URL?) -> Void)!
    private var savedReveal: ((URL) -> Void)!
    private var savedConfirm: ((String) -> Bool)!
    private var savedCloseAll: (() -> Void)!

    private static let settingKeys = ["bAddCRLFWhenCopy", "bEnableNoSelectCopy", "bCopyAndDisablSelection", "bEnableLineModePaste",
                                      "szInyouKigou", "bCloseAllConfirm"]

    override func setUpWithError() throws {
        _ = TestCore.home
        _ = NSApplication.shared
        for key in Self.settingKeys {
            savedSettings[key] = EditorCore.commonSetting(section: "Common", key: key) ?? ""
        }
        _ = EditorCore.setCommonSetting("0", section: "Common", key: "bAddCRLFWhenCopy")
        _ = EditorCore.setCommonSetting("1", section: "Common", key: "bEnableNoSelectCopy")
        _ = EditorCore.setCommonSetting("0", section: "Common", key: "bCopyAndDisablSelection")
        _ = EditorCore.setCommonSetting("> ", section: "Common", key: "szInyouKigou")
        let document = try XCTUnwrap(EditorDocument())
        window = NSWindow(contentRect: NSRect(x: 200, y: 200, width: 600, height: 400),
                          styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
        view = EditorTextView(document: document)
        pasteboard = NSPasteboard(name: NSPasteboard.Name("jp.sakura-editor.copy-tests.\(UUID().uuidString)"))
        view.pasteboard = pasteboard
        scrollView.documentView = view
        window.contentView = scrollView
        window.makeFirstResponder(view)
        view.contentDidChange()
        messages = []
        EditorTextView.messageHandler = { [weak self] in self?.messages.append($0) }

        savedOpenDocuments = EditorTextView.openDocuments
        savedOpenForTagJump = EditorTextView.openForTagJump
        savedBrowserURL = EditorTextView.browserURL
        savedOpenFile = EditorTextView.openFileWithApplication
        savedReveal = EditorTextView.revealInFinder
        savedConfirm = EditorTextView.confirmCloseAll
        savedCloseAll = EditorTextView.closeAllDocuments
        documents = []
        opened = []
        EditorTextView.openDocuments = { [unowned self] in documents }
        EditorTextView.openForTagJump = { [unowned self] url, completion in
            opened.append(url)
            let document = try? SakuraDocument(contentsOf: url, ofType: "public.plain-text")
            document?.makeWindowControllers()
            if let document { documents.append(document) }
            completion(document, nil)
        }
        directory = TestCore.home.appendingPathComponent("copy-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDown() {
        for document in documents { document.close() }
        documents = []
        EditorTextView.messageHandler = nil
        for (key, value) in savedSettings { _ = EditorCore.setCommonSetting(value, section: "Common", key: key) }
        EditorTextView.openDocuments = savedOpenDocuments
        EditorTextView.openForTagJump = savedOpenForTagJump
        EditorTextView.browserURL = savedBrowserURL
        EditorTextView.openFileWithApplication = savedOpenFile
        EditorTextView.revealInFinder = savedReveal
        EditorTextView.confirmCloseAll = savedConfirm
        EditorTextView.closeAllDocuments = savedCloseAll
        TagJumpStack.entries = []
        SakuraDocument.requestedEncodings = [:]
        pasteboard.releaseGlobally()
        try? FileManager.default.removeItem(at: directory)
        window.close()
        window = nil
        view = nil
    }

    // MARK: - 補助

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
    private var clipboard: String? { pasteboard.string(forType: .string) }

    private func pos(_ line: Int, _ column: Int) -> EditorPosition { EditorPosition(line: line, column: column) }

    private func run(_ code: Int, on target: EditorTextView? = nil, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(CommandTable.perform(code, from: target ?? view), "功能 \(code) 已移植", file: file, line: line)
    }

    private func menuItem(_ code: Int) -> NSMenuItem {
        let item = NSMenuItem(title: "", action: CommandTable.selector(for: code), keyEquivalent: "")
        item.tag = code
        return item
    }

    private func assertSelection(_ from: EditorPosition, _ to: EditorPosition, file: StaticString = #filePath, line: UInt = #line) {
        guard let selection = view.selection else {
            XCTFail("没有选择", file: file, line: line)
            return
        }
        XCTAssertEqual([selection.from.line, selection.from.column, selection.to.line, selection.to.column],
                       [from.line, from.column, to.line, to.column], "选择范围", file: file, line: line)
    }

    /// 命令を実行しても文書と撤销・重做の履歴は変わらない（撤销一次で編集前、重做で編集後）
    private func assertDocumentUnchanged(by code: Int, file: StaticString = #filePath, line: UInt = #line) {
        load("abc\n")
        XCTAssertEqual(view.document.insert("d", at: pos(0, 3)), .success)	// 撤销できる編集を一つ
        view.contentDidChange()
        view.setSelection(from: pos(0, 1), to: pos(0, 3))
        let before = text
        run(code, file: file, line: line)
        XCTAssertEqual(text, before, "\(code) 文書", file: file, line: line)
        XCTAssertTrue(view.document.canUndo, "\(code) 撤销", file: file, line: line)
        XCTAssertFalse(view.document.canRedo, "\(code) 重做", file: file, line: line)
        XCTAssertEqual(view.document.undo(), .success, file: file, line: line)
        XCTAssertEqual(text, "abc\n", "\(code) 撤销后", file: file, line: line)
        XCTAssertEqual(view.document.redo(), .success, file: file, line: line)
        XCTAssertEqual(text, before, "\(code) 重做后", file: file, line: line)
    }

    typealias Code = EditorTextView.CopyCode
    typealias FileCode = EditorTextView.FileOperationCode

    // MARK: - 折り返し位置に改行をつけてコピー・CRLF改行でコピー

    func testCopyAddCRLFAddsEolAtWrap() {
        XCTAssertTrue(view.document.setWrap(.settingWidth, columns: 10) || view.document.viewSettings.wrapColumns == 10)
        load("abcdefghijklmno\nxyz")
        view.setSelection(from: pos(0, 0), to: pos(1, 3))
        run(Code.copyAddCRLF)
        // 折り返しと改行のない最後の行に入力用の改行（新規文書は CRLF）、行末の改行はそのまま
        let eol = EditorCore.text(ofEol: view.document.newLineEol)
        XCTAssertEqual(clipboard, "abcdefghij" + eol + "klmno\nxyz" + eol)
        // 普通のコピーは折り返しに改行を付けない
        view.copy(nil)
        XCTAssertEqual(clipboard, "abcdefghijklmno\nxyz")
        assertSelection(pos(0, 0), pos(1, 3))	// 選択はそのまま（コピーしたら選択解除しない設定）
    }

    func testCopyCRLFConvertsLineEnds() {
        load("a\nb\rc")
        view.setSelection(from: pos(0, 0), to: pos(2, 1))
        run(Code.copyCRLF)
        XCTAssertEqual(clipboard, "a\r\nb\r\nc")
        // 共通設定「折り返し行に改行を付けてコピー」が効く（最後の行も）
        _ = EditorCore.setCommonSetting("1", section: "Common", key: "bAddCRLFWhenCopy")
        run(Code.copyCRLF)
        XCTAssertEqual(clipboard, "a\r\nb\r\nc\r\n")
    }

    func testCopyWithoutSelectionCopiesCurrentLine() {
        load("ab\ncd", caret: pos(0, 1))
        run(Code.copyCRLF)
        XCTAssertEqual(clipboard, "ab\r\n")
        XCTAssertFalse(view.hasSelection)
        // 「選択なしでコピーを可能にする」がオフなら何もしない
        _ = EditorCore.setCommonSetting("0", section: "Common", key: "bEnableNoSelectCopy")
        pasteboard.clearContents()
        run(Code.copyAddCRLF)
        XCTAssertNil(clipboard)
        XCTAssertEqual(beeps, 0)
        XCTAssertFalse(view.validateMenuItem(menuItem(Code.copyAddCRLF)))
        XCTAssertFalse(view.validateMenuItem(menuItem(Code.copyCRLF)))
    }

    func testCopyClearsSelectionWhenSet() {
        _ = EditorCore.setCommonSetting("1", section: "Common", key: "bCopyAndDisablSelection")
        load("abc")
        view.setSelection(from: pos(0, 0), to: pos(0, 2))
        run(Code.copyCRLF)
        XCTAssertEqual(clipboard, "ab")
        XCTAssertFalse(view.hasSelection)
    }

    func testCopyBoxSelectionIsColumnCopy() {
        load("abcd\nefgh")
        view.setBoxSelection(EditorBoxRange(top: 0, bottom: 1, left: 1 * w, right: 3 * w))
        run(Code.copyCRLF)
        XCTAssertEqual(clipboard, "bc\r\nfg\r\n")
        XCTAssertTrue(pasteboard.types?.contains(EditorTextView.columnSelectType) ?? false)
    }

    // MARK: - 選択範囲内全行コピー・引用符付き・行番号付き

    func testCopyLinesSelectsWholeLines() {
        load("abc\ndef\nghi")
        view.setSelection(from: pos(0, 1), to: pos(1, 2))
        run(Code.copyLines)
        XCTAssertEqual(clipboard, "abc\ndef\n")
        assertSelection(pos(0, 0), pos(2, 0))
        // 終わりが行頭ならその行は含めない
        view.setSelection(from: pos(1, 1), to: pos(2, 0))
        run(Code.copyLines)
        XCTAssertEqual(clipboard, "def\n")
        assertSelection(pos(1, 0), pos(2, 0))
        // 最後の行は行末まで
        view.setSelection(from: pos(2, 1), to: pos(2, 2))
        run(Code.copyLines)
        XCTAssertEqual(clipboard, "ghi")
        assertSelection(pos(2, 0), pos(2, 3))
    }

    func testCopyLinesAsPassageAndWithLineNumber() {
        load("abc\ndef\nghi")
        view.setSelection(from: pos(0, 1), to: pos(1, 1))
        run(Code.copyLinesAsPassage)
        XCTAssertEqual(clipboard, "> abc\n> def\n")
        _ = EditorCore.setCommonSetting("| ", section: "Common", key: "szInyouKigou")
        view.setSelection(from: pos(2, 1), to: pos(2, 2))
        run(Code.copyLinesAsPassage)
        XCTAssertEqual(clipboard, "| ghi" + EditorCore.text(ofEol: view.document.newLineEol))	// 最後の行にも改行
        view.setSelection(from: pos(1, 1), to: pos(2, 1))
        run(Code.copyLinesWithLineNumber)
        let eol = EditorCore.text(ofEol: view.document.newLineEol)
        XCTAssertEqual(clipboard, "  2:def\n  3:ghi" + eol)
    }

    func testCopyLinesFromBoxSelection() {
        load("abcd\nefgh\nijkl")
        view.setBoxSelection(EditorBoxRange(top: 0, bottom: 1, left: 1 * w, right: 2 * w))
        run(Code.copyLines)
        XCTAssertEqual(clipboard, "abcd\nefgh\n")
        XCTAssertFalse(view.isBoxSelection && view.boxRange != nil)	// 矩形選択は解除して普通の選択
        assertSelection(pos(0, 0), pos(2, 0))
    }

    func testCopyLinesNeedsSelection() {
        load("abc")
        for code in [Code.copyLines, Code.copyLinesAsPassage, Code.copyLinesWithLineNumber, Code.copyColorHtml, Code.copyColorHtmlLineNumber] {
            XCTAssertFalse(view.validateMenuItem(menuItem(code)), "\(code) 選択なし")
        }
        view.setSelection(from: pos(0, 0), to: pos(0, 1))
        for code in [Code.copyLines, Code.copyLinesAsPassage, Code.copyLinesWithLineNumber, Code.copyColorHtml, Code.copyColorHtmlLineNumber,
                     Code.copyAddCRLF, Code.copyCRLF] {
            XCTAssertTrue(view.validateMenuItem(menuItem(code)), "\(code)")
        }
    }

    // MARK: - 色付きHTMLコピー

    func testCopyColorHtmlPutsHtmlAndSource() throws {
        load("a<b>&\nxy")
        view.setSelection(from: pos(0, 0), to: pos(1, 1))
        run(Code.copyColorHtml)
        let source = try XCTUnwrap(clipboard)
        XCTAssertTrue(source.hasPrefix("<pre style=\"background-color:#"), source)
        XCTAssertTrue(source.hasSuffix("</pre>"), source)
        XCTAssertTrue(source.contains("a&lt;b&gt;&amp;\nx"), source)
        // public.html は文書全体（UTF-8 の指定と StartFragment・EndFragment の目印）
        let html = try XCTUnwrap(pasteboard.data(forType: .html).flatMap { String(data: $0, encoding: .utf8) })
        XCTAssertEqual(html, EditorTextView.htmlDocument(fragment: source))
        XCTAssertTrue(html.contains("<meta charset=\"utf-8\">"))
        // マクロの「HTML Format」は Windows と同じ CF_HTML
        let cfHtml = EditorCore.cfHtml(fromFragment: source)
        XCTAssertEqual(EditorCore.fragment(fromCfHtml: try XCTUnwrap(pasteboard.data(forType: .html))), source)
        XCTAssertTrue(String(decoding: cfHtml, as: UTF8.self).hasPrefix("Version:0.9\r\nStartHTML:00000097\r\n"))
    }

    func testCopyColorHtmlWithLineNumber() throws {
        load("ab\ncd\n")
        view.setSelection(from: pos(0, 0), to: pos(2, 0))
        run(Code.copyColorHtmlLineNumber)
        let source = try XCTUnwrap(clipboard)
        XCTAssertTrue(source.contains(">1:ab\n2:cd\n</pre>") || source.contains("1:") && source.contains("2:"), source)
        XCTAssertFalse(source.contains("3:"), source)	// 最後の改行の次の行番号は付けない
    }

    func testCopyColorHtmlSyntaxColors() throws {
        let url = directory.appendingPathComponent("color.cpp")
        try "int a; // c\n".write(to: url, atomically: true, encoding: .utf8)
        let document = try SakuraDocument(contentsOf: url, ofType: "public.plain-text")
        document.makeWindowControllers()
        documents.append(document)
        let cpp = try XCTUnwrap(document.editorWindowController?.textView)
        cpp.pasteboard = pasteboard
        cpp.setSelection(from: pos(0, 0), to: pos(1, 0))
        run(Code.copyColorHtml, on: cpp)
        let source = try XCTUnwrap(clipboard)
        // キーワード・コメントはそれぞれの色の <span>
        XCTAssertTrue(source.contains(">int</span>"), source)
        XCTAssertTrue(source.contains(">// c</span>"), source)
        XCTAssertEqual(cpp.document.text, "int a; // c\n")
    }

    // MARK: - パス名とカーソル位置・キー割り当て一覧

    func testCopyTag() throws {
        let url = directory.appendingPathComponent("tag.txt")
        try "abc\ndef\n".write(to: url, atomically: true, encoding: .utf8)
        let document = try SakuraDocument(contentsOf: url, ofType: "public.plain-text")
        document.makeWindowControllers()
        documents.append(document)
        let target = try XCTUnwrap(document.editorWindowController?.textView)
        target.pasteboard = pasteboard
        target.setCaret(pos(1, 2))
        XCTAssertTrue(target.validateMenuItem(menuItem(Code.copyTag)))
        run(Code.copyTag, on: target)
        XCTAssertEqual(clipboard, url.path + " (2,3): ")
        // 無題はビープ、メニューは使えない
        load("x")
        pasteboard.clearContents()
        run(Code.copyTag)
        XCTAssertNil(clipboard)
        XCTAssertEqual(beeps, 1)
        XCTAssertFalse(view.validateMenuItem(menuItem(Code.copyTag)))
    }

    func testCreateKeyBindList() throws {
        run(Code.createKeyBindList)
        let list = try XCTUnwrap(clipboard)
        XCTAssertEqual(list, EditorCore.keyBindListText)
        XCTAssertTrue(list.contains("\r\n"))
        XCTAssertTrue(view.validateMenuItem(menuItem(Code.createKeyBindList)))
    }

    // MARK: - 1.0.2：大きすぎて剪贴板に入らないとき

    /// 剪贴板に入るか試すかどうかを決める大きさ：limit 以上なら UTF-8 のバイト数、小さければ limit より小さい数
    func testClipboardSize() {
        // 文字コードで解けなかったバイトは代用対の片方だけ（U+DC80〜）。65536 文字ごとの区切りをまたぐ対も
        let lone = NSString(characters: [0xDC80, 0xDCFF, 0x41, 0xD83D, 0xDE00, 0xD83D], length: 6) as String
        for text in ["", "abc", "あいう漢字", "a😀é\r\nあ", String(repeating: "aあ😀é", count: 30000), lone,
                     "a" + String(repeating: "😀", count: 40000)] {
            let bytes = text.utf8.count
            XCTAssertEqual(EditorTextView.clipboardSize(text, limit: 0), bytes)
            XCTAssertEqual(EditorTextView.clipboardSize(text, limit: bytes), bytes)
            XCTAssertLessThan(EditorTextView.clipboardSize(text, limit: bytes + 1), bytes + 1)
            XCTAssertLessThan(EditorTextView.clipboardSize(text, limit: bytes * 4 + 1), bytes * 4 + 1)
        }
    }

    /// 知らせを出し、剪贴板の前の内容・文書・選択・取り消しの履歴はそのまま
    func testTooLargeForClipboardKeepsDocumentAndClipboard() {
        var errors: [(String, String)] = []
        let saved = MacroHost.showError
        MacroHost.showError = { errors.append(($0, $1)) }
        EditorTextView.clipboardSizeLimitForTesting = 8
        defer {
            MacroHost.showError = saved
            EditorTextView.clipboardSizeLimitForTesting = nil
        }
        _ = EditorCore.setCommonSetting("1", section: "Common", key: "bCopyAndDisablSelection")
        let source = "0123456789\nabcdefghij\n"
        let whole = { [unowned self] in view.setSelection(from: pos(0, 0), to: pos(2, 0)) }
        let box = { [unowned self] in
            view.setBoxSelection(EditorBoxRange(top: 0, bottom: 1, left: 0, right: 9 * w))
        }
        let cases: [(name: String, prepare: () -> Void, action: () -> Void, cut: Bool)] = [
            ("コピー", whole, { [unowned self] in view.copy(nil) }, false),
            ("CRLF改行でコピー", whole, { [unowned self] in view.copyCRLF(nil) }, false),
            ("色付きHTMLコピー", whole, { [unowned self] in view.copyColorHtml(nil) }, false),
            ("切り取り", whole, { [unowned self] in view.cut(nil) }, true),
            ("矩形の切り取り", box, { [unowned self] in view.cut(nil) }, true),
            ("選択なしの切り取り", {}, { [unowned self] in view.cut(nil) }, true),
            ("行切り取り", {}, { [unowned self] in view.cutLine(nil) }, true),
            ("行末まで切り取り", {}, { [unowned self] in view.lineCutToEnd(nil) }, true),
        ]
        for c in cases {
            load(source)
            c.prepare()
            let selected = view.hasSelection
            pasteboard.clearContents()
            pasteboard.setString("前の内容", forType: .string)
            errors = []
            let undoBefore = view.document.canUndo
            let revision = view.document.text
            c.action()
            XCTAssertEqual(errors.count, 1, c.name)
            XCTAssertEqual(errors.first?.1.contains(c.cut ? "切り取る内容が大きすぎる" : "コピーする内容が大きすぎる"), true, c.name)
            XCTAssertEqual(clipboard, "前の内容", c.name)
            XCTAssertEqual(text, revision, c.name)
            XCTAssertEqual(view.document.canUndo, undoBefore, c.name)
            if selected { XCTAssertTrue(view.hasSelection, "\(c.name)：選択は残る") }
            // 取り消しの 1 歩を作っていない：1 回の取り消しで load の挿入が取り消される
            view.undo(nil)
            XCTAssertEqual(text, "", "\(c.name)：取り消し")
        }
        XCTAssertFalse(view.macroSetClipboard("0123456789", column: false, line: false), "マクロ SetClipboard は失敗を返す")
        XCTAssertEqual(clipboard, "前の内容")
        // 入る大きさなら今までどおり
        load("abc\n")
        view.setSelection(from: pos(0, 0), to: pos(0, 3))
        errors = []
        view.cut(nil)
        XCTAssertEqual(clipboard, "abc")
        XCTAssertEqual(text, "\n")
        XCTAssertTrue(errors.isEmpty)
    }

    /// 本当の剪贴板でも：macOS が断る大きさ（300 MB）は失敗と分かり、前の内容が残る。200 MB（先に試す大きさ）は入る
    func testRealClipboardLimit() {
        pasteboard.clearContents()
        pasteboard.setString("前の内容", forType: .string)
        autoreleasepool {
            let huge = String(repeating: "0123456789abcde\n", count: 300 << 16)
            XCTAssertFalse(EditorTextView.writeText(huge, column: false, line: false, on: pasteboard))
        }
        XCTAssertEqual(clipboard, "前の内容")
        autoreleasepool {
            let large = String(repeating: "0123456789abcde\n", count: 200 << 16)
            XCTAssertTrue(EditorTextView.writeText(large, column: true, line: false, on: pasteboard))
            XCTAssertEqual(clipboard?.utf8.count, large.utf8.count)
        }
        XCTAssertTrue(pasteboard.types?.contains(EditorTextView.columnSelectType) ?? false)
    }

    func testCopyCommandsDoNotChangeDocumentOrUndo() {
        for code in [Code.copyAddCRLF, Code.copyCRLF, Code.copyLines, Code.copyLinesAsPassage, Code.copyLinesWithLineNumber,
                     Code.copyColorHtml, Code.copyColorHtmlLineNumber, Code.createKeyBindList] {
            assertDocumentUnchanged(by: code)
        }
    }

    // MARK: - マクロ：IsIncludeClipboardFormat・GetClipboardByFormat・SetClipboardByFormat

    private func function(_ code: Int, _ args: [MacroValue]) -> MacroValue? {
        MacroHost.handleFunction(code, args, view: view)
    }

    func testClipboardFormatNames() {
        typealias F = EditorTextView.ClipboardFormat
        XCTAssertEqual(EditorTextView.clipboardFormat(named: "CF_UNICODETEXT"), F.unicodeText)
        XCTAssertEqual(EditorTextView.clipboardFormat(named: "cf_unicodetext"), F.unicodeText)
        XCTAssertEqual(EditorTextView.clipboardFormat(named: "13"), F.unicodeText)
        XCTAssertEqual(EditorTextView.clipboardFormat(named: "CF_TEXT"), F.ansiText)
        XCTAssertEqual(EditorTextView.clipboardFormat(named: "7"), F.oemText)
        XCTAssertEqual(EditorTextView.clipboardFormat(named: "CF_HDROP"), F.fileList)
        XCTAssertEqual(EditorTextView.clipboardFormat(named: "SAKURAClipW"), F.sakura)
        XCTAssertEqual(EditorTextView.clipboardFormat(named: "HTML Format"), F.html)
        XCTAssertEqual(EditorTextView.clipboardFormat(named: "CF_BITMAP"), F.unsupported)
        XCTAssertEqual(EditorTextView.clipboardFormat(named: ""), F.invalid)
        XCTAssertEqual(EditorTextView.clipboardFormat(named: "MSDEVColumnSelect"), F.custom(EditorTextView.columnSelectType))
        XCTAssertEqual(EditorTextView.clipboardFormat(named: "public.rtf"), F.custom(.rtf))
        XCTAssertEqual(EditorTextView.clipboardFormat(named: "MyFormat"), F.custom(NSPasteboard.PasteboardType("jp.sakura-editor.clipboard.myformat")))
    }

    func testMacroClipboardByFormatText() {
        typealias C = MacroHost.Code
        pasteboard.clearContents()
        XCTAssertEqual(function(C.isIncludeClipboardFormat, [.string("CF_UNICODETEXT")]), .int(0))
        XCTAssertEqual(function(C.getClipboardByFormat, [.string("CF_UNICODETEXT"), .int(-2)]), .string(""))
        view.setClipboard("aあ")
        for name in ["CF_UNICODETEXT", "SAKURAClipW", "CF_TEXT", "CF_OEMTEXT", "13"] {
            XCTAssertEqual(function(C.isIncludeClipboardFormat, [.string(name)]), .int(1), name)
        }
        XCTAssertEqual(function(C.isIncludeClipboardFormat, [.string("HTML Format")]), .int(0))
        XCTAssertEqual(function(C.isIncludeClipboardFormat, [.string("CF_BITMAP")]), .int(0))
        // mode -2：普通の文字（CF_TEXT は原版 GetText の対象外で空）
        XCTAssertEqual(function(C.getClipboardByFormat, [.string("CF_UNICODETEXT"), .int(-2)]), .string("aあ"))
        XCTAssertEqual(function(C.getClipboardByFormat, [.string("SAKURAClipW"), .int(-2)]), .string("aあ"))
        XCTAssertEqual(function(C.getClipboardByFormat, [.string("CF_OEMTEXT"), .int(-2)]), .string("aあ"))
        XCTAssertEqual(function(C.getClipboardByFormat, [.string("CF_TEXT"), .int(-2)]), .string(""))
        // mode -1（バイナリ）：Windows と同じバイト列（UTF-16LE＋NUL、SJIS＋NUL、文字数＋UTF-16LE＋NUL）
        XCTAssertEqual(function(C.getClipboardByFormat, [.string("CF_UNICODETEXT"), .int(-1)]), .string("a\u{0}\u{42}\u{30}\u{0}\u{0}"))
        XCTAssertEqual(function(C.getClipboardByFormat, [.string("CF_TEXT"), .int(-1)]), .string("a\u{82}\u{a0}\u{0}"))
        XCTAssertEqual(function(C.getClipboardByFormat, [.string("SAKURAClipW"), .int(-1)]),
                       .string("\u{2}\u{0}\u{0}\u{0}a\u{0}\u{42}\u{30}\u{0}\u{0}"))
        // 文字コードの指定（UTF-16LE は wcslen まで、SJIS は strlen まで）
        XCTAssertEqual(function(C.getClipboardByFormat, [.string("CF_UNICODETEXT"), .int(3)]), .string("aあ"))
        XCTAssertEqual(function(C.getClipboardByFormat, [.string("CF_TEXT"), .int(0)]), .string("aあ"))
        XCTAssertEqual(function(C.getClipboardByFormat, [.string("CF_TEXT"), .int(0), .int(0)]), .string("aあ\u{0}"))
        // 引数が足りない・数でない
        XCTAssertNil(function(C.getClipboardByFormat, [.string("CF_TEXT")]))
        XCTAssertNil(function(C.getClipboardByFormat, [.string("CF_TEXT"), .string("x")]))
        XCTAssertNil(function(C.isIncludeClipboardFormat, []))
    }

    func testMacroSetClipboardByFormat() {
        typealias C = MacroHost.Code
        pasteboard.clearContents()
        // mode -2：CF_UNICODETEXT・SAKURAClipW だけ
        // 原版と同じく、文字は設定されるが戻り値は失敗（SetText が片方の形式しか作らない）
        XCTAssertEqual(function(C.setClipboardByFormat, [.string("xy"), .string("CF_UNICODETEXT"), .int(-2), .int(-1)]), .int(0))
        XCTAssertEqual(clipboard, "xy")
        XCTAssertEqual(function(C.setClipboardByFormat, [.string("xy"), .string("CF_TEXT"), .int(-2), .int(-1)]), .int(0))
        // バイナリで CF_UNICODETEXT（UTF-16LE のバイト列）
        XCTAssertEqual(function(C.setClipboardByFormat, [.string("z\u{0}"), .string("CF_UNICODETEXT"), .int(-1), .int(2)]), .int(1))
        XCTAssertEqual(clipboard, "z")
        // SJIS のバイト列を CF_TEXT に
        XCTAssertEqual(function(C.setClipboardByFormat, [.string("あ"), .string("CF_TEXT"), .int(0), .int(-1)]), .int(1))
        XCTAssertEqual(clipboard, "あ")
        // 自分の形式（空にしないで足す）
        XCTAssertEqual(function(C.setClipboardByFormat, [.string("data"), .string("MyFormat"), .int(4), .int(0)]), .int(1))
        XCTAssertEqual(clipboard, "あ")
        XCTAssertEqual(function(C.isIncludeClipboardFormat, [.string("myformat")]), .int(1))	// 原版の登録形式と同じく大文字小文字を区別しない
        XCTAssertEqual(function(C.isIncludeClipboardFormat, [.string("OtherFormat")]), .int(0))
        XCTAssertEqual(function(C.getClipboardByFormat, [.string("MyFormat"), .int(-1)]), .string("data"))
        // HTML Format：public.html は文書、取り出すと CF_HTML
        XCTAssertEqual(function(C.setClipboardByFormat, [.string("<b>x</b>"), .string("HTML Format"), .int(4), .int(-1)]), .int(1))
        XCTAssertEqual(pasteboard.data(forType: .html).flatMap { String(data: $0, encoding: .utf8) },
                       EditorTextView.htmlDocument(fragment: "<b>x</b>"))
        guard case .string(let cfHtml)? = function(C.getClipboardByFormat, [.string("HTML Format"), .int(4)]) else {
            return XCTFail("HTML Format")
        }
        XCTAssertTrue(cfHtml.hasPrefix("Version:0.9\r\nStartHTML:00000097\r\nEndHTML:00000178\r\n"), cfHtml)
        XCTAssertTrue(cfHtml.contains("<!--StartFragment -->\r\n<b>x</b>\r\n<!--EndFragment-->"), cfHtml)
        // 失敗：空の名前、無効な文字コード、バイナリに U+0100 以上、Mac に対応のない形式
        XCTAssertEqual(function(C.setClipboardByFormat, [.string("a"), .string(""), .int(4), .int(-1)]), .int(0))
        XCTAssertEqual(function(C.setClipboardByFormat, [.string("a"), .string("CF_TEXT"), .int(77), .int(-1)]), .int(0))
        XCTAssertEqual(function(C.setClipboardByFormat, [.string("あ"), .string("CF_TEXT"), .int(-1), .int(-1)]), .int(0))
        XCTAssertEqual(function(C.setClipboardByFormat, [.string("a"), .string("CF_BITMAP"), .int(4), .int(-1)]), .int(0))
        XCTAssertNil(function(C.setClipboardByFormat, [.string("a"), .string("CF_TEXT")]))
    }

    func testMacroClipboardFileList() {
        typealias C = MacroHost.Code
        let a = directory.appendingPathComponent("a.txt"), b = directory.appendingPathComponent("b.txt")
        pasteboard.clearContents()
        pasteboard.writeObjects([a as NSURL])
        XCTAssertEqual(function(C.isIncludeClipboardFormat, [.string("CF_HDROP")]), .int(1))
        XCTAssertEqual(function(C.getClipboardByFormat, [.string("CF_HDROP"), .int(-2)]), .string(a.path))
        pasteboard.clearContents()
        pasteboard.writeObjects([a as NSURL, b as NSURL])
        let eol = EditorCore.text(ofEol: view.document.newLineEol)
        XCTAssertEqual(function(C.getClipboardByFormat, [.string("CF_HDROP"), .int(-2)]), .string(a.path + eol + b.path + eol))
        XCTAssertEqual(function(C.getClipboardByFormat, [.string("CF_HDROP"), .int(-1)]), .string(""))	// バイト列はない
    }

    // MARK: - 同名のC/C++ヘッダー(ソース)を開く

    private func openFile(_ name: String, _ text: String = "x\n") throws -> EditorTextView {
        let url = directory.appendingPathComponent(name)
        try text.write(to: url, atomically: true, encoding: .utf8)
        let document = try SakuraDocument(contentsOf: url, ofType: "public.plain-text")
        document.makeWindowControllers()
        documents.append(document)
        return try XCTUnwrap(document.editorWindowController?.textView)
    }

    func testCounterpartPath() {
        let files: Set<String> = ["/p/a.h", "/p/b.cpp", "/p/c.hpp", "/p/c.h", "/p/d.CPP"]
        func find(_ path: String) -> String? { EditorTextView.counterpartPath(of: path) { files.contains($0) } }
        XCTAssertEqual(find("/p/a.c"), "/p/a.h")
        XCTAssertEqual(find("/p/a.CPP"), "/p/a.h")		// 拡張子は大文字小文字を区別しない
        XCTAssertEqual(find("/p/b.h"), "/p/b.cpp")
        XCTAssertEqual(find("/p/c.cc"), "/p/c.h")		// h が hpp より先
        XCTAssertNil(find("/p/a.txt"))
        XCTAssertNil(find("/p/x.c"))
        XCTAssertNil(find(""))
    }

    func testOpenHfromtoCOpensHeaderAndBack() throws {
        try "struct S;\n".write(to: directory.appendingPathComponent("shape.h"), atomically: true, encoding: .utf8)
        let source = try openFile("shape.cpp", "#include \"shape.h\"\nint f();\n")
        source.setCaret(pos(1, 2))
        XCTAssertTrue(source.validateMenuItem(menuItem(FileCode.openHfromtoC)))
        run(FileCode.openHfromtoC, on: source)
        XCTAssertEqual(opened.map { $0.lastPathComponent }, ["shape.h"])
        XCTAssertEqual(TagJumpStack.entries.count, 1)
        XCTAssertTrue(TagJumpStack.entries.first?.view === source)
        XCTAssertEqual(TagJumpStack.entries.first?.position.line, 1)
        // 開いていれば開き直さない（その窓口へ）
        run(FileCode.openHfromtoC, on: source)
        XCTAssertEqual(opened.count, 1)
        XCTAssertEqual(TagJumpStack.entries.count, 2)
        // ヘッダーからソースへ
        let header = try XCTUnwrap(documents.last?.editorWindowController?.textView)
        run(FileCode.openHfromtoC, on: header)
        XCTAssertEqual(opened.count, 1)	// shape.cpp は開いている
        XCTAssertEqual(beeps, 0)
    }

    func testOpenHfromtoCWithoutCounterpartBeeps() throws {
        let source = try openFile("alone.c")
        XCTAssertFalse(source.validateMenuItem(menuItem(FileCode.openHfromtoC)))
        run(FileCode.openHfromtoC, on: source)
        XCTAssertEqual(beeps, 1)
        let text = try openFile("note.txt")
        XCTAssertFalse(text.validateMenuItem(menuItem(FileCode.openHfromtoC)))
        run(FileCode.openHfromtoC, on: text)
        XCTAssertEqual(beeps, 2)
        load("x")	// 無題
        XCTAssertFalse(view.validateMenuItem(menuItem(FileCode.openHfromtoC)))
        XCTAssertTrue(opened.isEmpty)
    }

    // MARK: - ブラウズ・ファイルの場所を開く

    func testBrowseAndRevealInFinder() throws {
        var openedWith: [(URL, URL?)] = []
        var revealed: [URL] = []
        let app = URL(fileURLWithPath: "/Applications/Safari.app")
        EditorTextView.browserURL = { app }
        EditorTextView.openFileWithApplication = { openedWith.append(($0, $1)) }
        EditorTextView.revealInFinder = { revealed.append($0) }
        let page = try openFile("page.html", "<p>x</p>\n")
        XCTAssertTrue(page.validateMenuItem(menuItem(FileCode.browse)))
        XCTAssertTrue(page.validateMenuItem(menuItem(FileCode.openFolderInExplorer)))
        run(FileCode.browse, on: page)
        XCTAssertEqual(openedWith.map { $0.0.lastPathComponent }, ["page.html"])
        XCTAssertEqual(openedWith.first?.1, app)
        run(FileCode.openFolderInExplorer, on: page)
        XCTAssertEqual(revealed.map { $0.standardizedFileURL.path }, [directory.appendingPathComponent("page.html").standardizedFileURL.path])
        // 無題はビープ、メニューは使えない
        load("x")
        XCTAssertFalse(view.validateMenuItem(menuItem(FileCode.browse)))
        XCTAssertFalse(view.validateMenuItem(menuItem(FileCode.openFolderInExplorer)))
        run(FileCode.browse)
        run(FileCode.openFolderInExplorer)
        XCTAssertEqual(beeps, 2)
        XCTAssertEqual(openedWith.count, 1)
        XCTAssertEqual(revealed.count, 1)
    }

    // MARK: - 編集の全終了

    func testExitAllEditorsConfirmsWhenSeveralWindows() throws {
        var confirms: [String] = []
        var answer = false
        var closed = 0
        EditorTextView.confirmCloseAll = { confirms.append($0); return answer }
        EditorTextView.closeAllDocuments = { closed += 1 }
        _ = EditorCore.setCommonSetting("1", section: "Common", key: "bCloseAllConfirm")
        let first = try openFile("one.txt")
        XCTAssertTrue(first.validateMenuItem(menuItem(FileCode.exitAllEditors)))
        // 窓口が 1 つなら確認しない
        run(FileCode.exitAllEditors, on: first)
        XCTAssertEqual(confirms.count, 0)
        XCTAssertEqual(closed, 1)
        // 2 つ以上なら確認（原版 STR_ERR_CSHAREDATA19）。いいえなら閉じない
        _ = try openFile("two.txt")
        run(FileCode.exitAllEditors, on: first)
        XCTAssertEqual(confirms, [EditorCore.resourceString(34656)])
        XCTAssertEqual(closed, 1)
        answer = true
        run(FileCode.exitAllEditors, on: first)
        XCTAssertEqual(closed, 2)
        // 確認しない設定
        _ = EditorCore.setCommonSetting("0", section: "Common", key: "bCloseAllConfirm")
        run(FileCode.exitAllEditors, on: first)
        XCTAssertEqual(confirms.count, 2)
        XCTAssertEqual(closed, 3)
    }

    func testStep59CommandsAreInCommandTable() {
        for code in [30608, 30603, 30610, 30611, 30612, 30613, 30614, 30621, 30630, 30162, 30180, 30196, 30194] {
            XCTAssertNotNil(CommandTable.selector(for: code), "\(code)")
        }
        for code in [MacroHost.Code.isIncludeClipboardFormat, MacroHost.Code.getClipboardByFormat, MacroHost.Code.setClipboardByFormat] {
            XCTAssertTrue(MacroHost.functionsHandledHere.contains(code), "\(code)")
        }
    }
}
