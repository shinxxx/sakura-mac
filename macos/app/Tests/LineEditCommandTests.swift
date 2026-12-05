// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge
import XCTest

/// 第 56 步：单词・行单位的编辑、SPACE インデント、トリム、ソート、マージ（LineEditCommands.swift）的测试。
///
/// 文字的处理在核心库（macos/core/tests/test-mac-line-edit-step56.cpp），这里确认命令（功能编号）把选择范围、光标、
/// 剪贴板正确地交给核心库，选择和光标的结果与原版相同，每个命令是撤销的一步。和 Windows 版的对照是
/// JSMacroTests.testWindowsCompare56（Tests/MacroSamples/WindowsCompare56.js）。
final class LineEditCommandTests: XCTestCase {
    private var window: NSWindow!
    private var view: EditorTextView!
    private var pasteboard: NSPasteboard!
    private var messages: [String?] = []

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
        pasteboard = NSPasteboard(name: NSPasteboard.Name("jp.sakura-editor.tests.\(UUID().uuidString)"))
        pasteboard.clearContents()
        view.pasteboard = pasteboard
        messages = []
        EditorTextView.messageHandler = { [weak self] in self?.messages.append($0) }
    }

    override func tearDown() {
        EditorTextView.messageHandler = nil
        pasteboard.releaseGlobally()
        window.close()
        window = nil
        view = nil
    }

    private func load(_ text: String, caret: EditorPosition = EditorPosition(line: 0, column: 0)) {
        XCTAssertEqual(view.document.insert(text, at: EditorPosition(line: 0, column: 0)), .success)
        view.contentDidChange()
        view.setCaret(caret)
    }

    private var text: String { view.document.text }
    private var w: Int { view.document.charWidth }
    private var clipboard: String? { pasteboard.string(forType: .string) }
    private var beeps: Int { messages.filter { $0 == nil }.count }

    private func pos(_ line: Int, _ column: Int) -> EditorPosition { EditorPosition(line: line, column: column) }

    private func run(_ code: Int, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(CommandTable.perform(code, from: view), "功能 \(code) 已移植", file: file, line: line)
    }

    private func assertCaret(_ line: Int, _ column: Int, file: StaticString = #filePath, line sourceLine: UInt = #line) {
        XCTAssertEqual(view.caret.line, line, "光标的行", file: file, line: sourceLine)
        XCTAssertEqual(view.caret.column, column, "光标的列", file: file, line: sourceLine)
    }

    private func assertSelection(_ from: EditorPosition, _ to: EditorPosition, file: StaticString = #filePath, line: UInt = #line) {
        guard let selection = view.selection else {
            XCTFail("没有选择", file: file, line: line)
            return
        }
        XCTAssertEqual([selection.from.line, selection.from.column, selection.to.line, selection.to.column],
                       [from.line, from.column, to.line, to.column], "选择范围", file: file, line: line)
    }

    /// 撤销一次就回到 expected（命令是撤销的一步）
    private func assertUndo(_ expected: String, file: StaticString = #filePath, line: UInt = #line) {
        let after = text
        XCTAssertEqual(view.document.undo(), .success, file: file, line: line)
        XCTAssertEqual(text, expected, "撤销一次回到原来", file: file, line: line)
        // 重做一次回到操作后，再撤销一次又回到原来（撤销・重做都是一步）
        XCTAssertEqual(view.document.redo(), .success, file: file, line: line)
        XCTAssertEqual(text, after, "重做一次回到操作后", file: file, line: line)
        XCTAssertEqual(view.document.undo(), .success, file: file, line: line)
        XCTAssertEqual(text, expected, "再撤销一次回到原来", file: file, line: line)
        view.contentDidChange()
    }

    typealias Code = EditorTextView.LineEditCode

    // MARK: - 命令表

    func testAllEighteenCommandsArePorted() {
        let codes = [Code.wordDeleteToStart, Code.wordDeleteToEnd, Code.wordCut, Code.wordDelete,
                     Code.lineCutToStart, Code.lineCutToEnd, Code.lineDeleteToStart, Code.lineDeleteToEnd,
                     Code.cutLine, Code.deleteLine, Code.duplicateLine, Code.indentSpace, Code.unindentSpace,
                     Code.lTrim, Code.rTrim, Code.sortAsc, Code.sortDesc, Code.merge]
        XCTAssertEqual(18, Set(codes).count)
        for code in codes {
            let selector = CommandTable.selector(for: code)
            XCTAssertNotNil(selector, "\(code)")
            if let selector { XCTAssertTrue(EditorTextView.lineEditSelectors.contains(selector), "\(code)") }
        }
        // メニュー項目は有効（原版 IsFuncEnable）
        let item = NSMenuItem(title: "", action: CommandTable.selector(for: Code.sortAsc), keyEquivalent: "")
        item.tag = Code.sortAsc
        XCTAssertTrue(view.validateMenuItem(item))
    }

    // MARK: - 単語

    func testWordDeleteToStartAndEnd() {
        load("abc def ghi\n", caret: pos(0, 6))
        var target = EditorPosition()
        XCTAssertTrue(view.document.wordMoveTarget(from: pos(0, 6), left: true, position: &target))
        run(Code.wordDeleteToStart)
        let expected = "abc def ghi\n" as NSString
        XCTAssertEqual(text, expected.replacingCharacters(in: NSRange(location: target.column, length: 6 - target.column), with: ""))
        assertCaret(0, target.column)
        XCTAssertNil(view.selection)
        assertUndo("abc def ghi\n")

        view.setCaret(pos(0, 1))
        XCTAssertTrue(view.document.wordMoveTarget(from: pos(0, 1), left: false, position: &target))
        run(Code.wordDeleteToEnd)
        XCTAssertEqual(text, expected.replacingCharacters(in: NSRange(location: 1, length: target.column - 1), with: ""))
        assertCaret(0, 1)
        XCTAssertEqual(0, beeps)
        assertUndo("abc def ghi\n")
    }

    func testWordDeleteBeepsAtDocumentStartAndInBox() {
        load("abc\n", caret: pos(0, 0))
        run(Code.wordDeleteToStart)
        XCTAssertEqual(text, "abc\n")
        // 第 70 步（差異表 1〜2）：文書の先頭でも Command_WORDLEFT(true) の BeginSelectArea で選択中になるので鳴らさない
        // （幅 0 の選択を削除するだけ。取り消しの単位になる）
        XCTAssertEqual(0, beeps, "文書の先頭")
        // 矩形選択中は実行しない
        view.setBoxSelection(EditorBoxRange(top: 0, bottom: 0, left: 0, right: 2 * w))
        run(Code.wordDeleteToEnd)
        XCTAssertEqual(text, "abc\n")
        XCTAssertEqual(1, beeps)
    }

    func testWordDeleteToEndExtendsTheSelection() {
        // 選択中は選択を単語の右端まで広げて削除（原版 Command_WORDRIGHT(true)）
        load("ab cd ef\n")
        view.setSelection(from: pos(0, 0), to: pos(0, 1))
        var target = EditorPosition()
        XCTAssertTrue(view.document.wordMoveTarget(from: pos(0, 1), left: false, position: &target))
        run(Code.wordDeleteToEnd)
        XCTAssertEqual(text, String("ab cd ef\n".dropFirst(target.column)))
    }

    func testWordCutAndWordDelete() {
        load("abc def\n", caret: pos(0, 5))
        run(Code.wordCut)
        XCTAssertEqual(text, "abc \n")
        XCTAssertEqual(clipboard, "def")
        assertCaret(0, 4)
        assertUndo("abc def\n")
        // 選択中は選択範囲の切り取り
        view.setSelection(from: pos(0, 1), to: pos(0, 2))
        run(Code.wordCut)
        XCTAssertEqual(text, "ac def\n")
        XCTAssertEqual(clipboard, "b")
        assertUndo("abc def\n")

        pasteboard.clearContents()
        view.setCaret(pos(0, 1))
        run(Code.wordDelete)
        XCTAssertEqual(text, " def\n")
        XCTAssertNil(clipboard, "単語削除はクリップボードを使わない")
        assertCaret(0, 0)
        assertUndo("abc def\n")
        // 選択中は選択範囲の削除（矩形も）
        view.setBoxSelection(EditorBoxRange(top: 0, bottom: 0, left: 0, right: 2 * w))
        run(Code.wordDelete)
        XCTAssertEqual(text, "c def\n")
    }

    // MARK: - 行頭・行末まで

    func testLineCutToStartAndEnd() {
        load("abc\ndef\n", caret: pos(1, 2))
        run(Code.lineCutToStart)
        XCTAssertEqual(text, "abc\nf\n")
        XCTAssertEqual(clipboard, "de")
        assertCaret(1, 0)
        assertUndo("abc\ndef\n")

        view.setCaret(pos(0, 1))
        run(Code.lineCutToEnd)
        XCTAssertEqual(text, "a\ndef\n")
        XCTAssertEqual(clipboard, "bc", "改行は入らない")
        assertCaret(0, 1)
        assertUndo("abc\ndef\n")
        XCTAssertEqual(0, beeps)
    }

    func testLineDeleteToStartAndEndKeepClipboard() {
        load("abc\ndef", caret: pos(1, 1))
        pasteboard.clearContents()
        run(Code.lineDeleteToEnd)
        XCTAssertEqual(text, "abc\nd")
        run(Code.lineDeleteToStart)
        XCTAssertEqual(text, "abc\n")
        XCTAssertNil(clipboard)
        assertCaret(1, 0)
    }

    func testLineCutBeepsAtLineStartEndAndEof() {
        load("abc\n", caret: pos(0, 0))
        run(Code.lineCutToStart)
        run(Code.lineDeleteToStart)
        view.setCaret(pos(0, 3))
        run(Code.lineCutToEnd)
        run(Code.lineDeleteToEnd)
        view.setCaret(pos(1, 0))	// [EOF] の行
        run(Code.lineCutToEnd)
        XCTAssertEqual(text, "abc\n")
        XCTAssertEqual(5, beeps)
        XCTAssertNil(clipboard)
    }

    func testLineCutWithSelectionCutsTheSelection() {
        load("abc\ndef\n")
        view.setSelection(from: pos(0, 2), to: pos(1, 1))
        run(Code.lineCutToEnd)
        XCTAssertEqual(text, "abef\n")
        XCTAssertEqual(clipboard, "c\nd")
    }

    // MARK: - 行（折り返し単位）

    func testCutLineAndDeleteLine() {
        load("abc\ndef\nghi", caret: pos(0, 1))
        run(Code.cutLine)
        XCTAssertEqual(text, "def\nghi")
        XCTAssertEqual(clipboard, "abc\n")
        XCTAssertEqual(pasteboard.types?.contains(EditorTextView.lineSelectType) ?? false, view.document.editSettings.lineModePaste,
                       "ラインモード貼り付けの形式（共通設定）")
        assertCaret(0, 1)
        assertUndo("abc\ndef\nghi")

        view.setCaret(pos(1, 2))
        run(Code.deleteLine)
        XCTAssertEqual(text, "abc\nghi")
        assertCaret(1, 2)
        assertUndo("abc\ndef\nghi")
        XCTAssertEqual(0, beeps)
    }

    func testCutLineAndDeleteLineBeepWithSelectionOrAtEof() {
        load("abc\n")
        view.setSelection(from: pos(0, 0), to: pos(0, 1))
        run(Code.cutLine)
        run(Code.deleteLine)
        view.setCaret(pos(1, 0))
        run(Code.deleteLine)
        run(Code.cutLine)
        XCTAssertEqual(text, "abc\n")
        XCTAssertEqual(4, beeps)
    }

    func testDuplicateLine() {
        load("abc\ndef", caret: pos(0, 2))
        view.setSelection(from: pos(0, 0), to: pos(0, 2))
        run(Code.duplicateLine)
        XCTAssertEqual(text, "abc\nabc\ndef")
        assertCaret(1, 2)
        XCTAssertNil(view.selection, "選択は解除")
        assertUndo("abc\ndef")
        // 改行のない最後の行：入力改行コードを付ける
        view.setCaret(pos(1, 3))
        run(Code.duplicateLine)
        XCTAssertEqual(text, "abc\ndef" + EditorCore.text(ofEol: view.document.newLineEol) + "def")
        assertCaret(2, 3)
        XCTAssertEqual(0, beeps)
        // [EOF] だけの行（最後の改行の後）は何もしない
        assertUndo("abc\ndef")
        view.setCaret(pos(1, 3))
        view.insertNewline(nil)
        let before = text
        view.setCaret(pos(2, 0))
        run(Code.duplicateLine)
        XCTAssertEqual(text, before)
    }

    // MARK: - SPACE インデント

    func testIndentAndUnindentSpace() {
        load("a\n b\n\nc\n")
        view.setSelection(from: pos(0, 0), to: pos(3, 0))
        run(Code.indentSpace)
        XCTAssertEqual(text, " a\n  b\n\nc\n", "空行と終点の行（行頭）には入れない")
        assertSelection(pos(0, 0), pos(3, 0))
        assertUndo("a\n b\n\nc\n")
        view.setSelection(from: pos(0, 0), to: pos(3, 1))
        run(Code.unindentSpace)
        XCTAssertEqual(text, "a\nb\n\nc\n")
        assertSelection(pos(0, 0), pos(4, 0))
        assertUndo("a\n b\n\nc\n")
    }

    func testIndentSpaceWithoutSelectionTypesASpace() {
        load("ab\n", caret: pos(0, 1))
        run(Code.indentSpace)
        XCTAssertEqual(text, "a b\n")
        assertCaret(0, 2)
        // 逆SPACEインデントも空白を入れて「★逆インデントは選択時のみ」
        run(Code.unindentSpace)
        XCTAssertEqual(text, "a  b\n")
        XCTAssertEqual(view.statusMessage.trimmingCharacters(in: .whitespaces),
                       L10n.tr("★逆インデントは選択時のみ", comment: "STR_ERR_UNINDENT1"))
    }

    /// 1 行（排版行）の中の選択は空白の入力で置き換える（原版 GetSelect().IsLineOne() → Command_WCHAR）
    func testIndentSpaceWithSelectionInOneLineReplacesIt() {
        load("abc\ndef\n")
        view.setSelection(from: pos(0, 0), to: pos(0, 2))
        run(Code.indentSpace)
        XCTAssertEqual(text, " c\ndef\n")
        assertCaret(0, 1)
        XCTAssertNil(view.selection)
        assertUndo("abc\ndef\n")
    }

    func testIndentSpaceInBox() {
        load("abcd\nefgh\n")
        view.setBoxSelection(EditorBoxRange(top: 0, bottom: 1, left: w, right: 2 * w))
        run(Code.indentSpace)
        XCTAssertEqual(text, "a bcd\ne fgh\n")
        XCTAssertEqual(view.boxRange?.left, 2 * w, "矩形は空白の後ろへ")
        // 逆SPACEインデントは矩形選択ではビープ
        run(Code.unindentSpace)
        XCTAssertEqual(text, "a bcd\ne fgh\n")
        XCTAssertEqual(1, beeps)
    }

    // MARK: - TRIM

    func testTrimSelection() {
        load("  a  \n\t b \nx\n")
        view.setSelection(from: pos(0, 0), to: pos(2, 0))
        run(Code.lTrim)
        XCTAssertEqual(text, "a  \nb \nx\n")
        assertSelection(pos(0, 0), pos(2, 0))
        assertUndo("  a  \n\t b \nx\n")
        view.setSelection(from: pos(0, 0), to: pos(2, 0))
        run(Code.rTrim)
        XCTAssertEqual(text, "  a\n\t b\nx\n")
        assertSelection(pos(0, 0), pos(2, 0))
    }

    func testTrimWithoutSelectionTrimsTheCaretRow() {
        load("  a  \n  b  \n", caret: pos(1, 1))
        run(Code.rTrim)
        XCTAssertEqual(text, "  a  \n  b\n")
        XCTAssertNil(view.selection, "選択は解除")
        // 選択の終わりは排版行の最大幅（原版 GetMaxLineLayout）。行がそれより短いので改行まで含み、カーソルは次の行の先頭
        assertCaret(2, 0)
        view.setCaret(pos(1, 2))
        run(Code.lTrim)
        XCTAssertEqual(text, "  a  \nb\n")
        assertCaret(2, 0)
        assertUndo("  a  \n  b\n")
    }

    func testTrimBox() {
        load("x  a  y\nx  b  y\n")
        view.setBoxSelection(EditorBoxRange(top: 0, bottom: 1, left: w, right: 6 * w))
        run(Code.rTrim)
        XCTAssertEqual(text, "x  ay\nx  by\n")
        XCTAssertNil(view.boxRange, "矩形選択は解除")
        assertCaret(0, 1)
        assertUndo("x  a  y\nx  b  y\n")
    }

    // MARK: - ソート・マージ

    func testSortSelectedLines() {
        load("c\na\nb\nz")
        view.setSelection(from: pos(0, 0), to: pos(2, 1))
        run(Code.sortAsc)
        XCTAssertEqual(text, "a\nb\nc\nz")
        assertSelection(pos(0, 0), pos(3, 0))
        assertCaret(3, 0)
        assertUndo("c\na\nb\nz")
        // カーソルが始点の行にあればカーソルは始点
        view.setSelection(from: pos(2, 1), to: pos(0, 0))
        run(Code.sortDesc)
        XCTAssertEqual(text, "c\nb\na\nz")
        assertSelection(pos(0, 0), pos(3, 0))
        assertCaret(0, 0)
    }

    func testSortWithoutSelectionDoesNothing() {
        load("b\na\n", caret: pos(0, 0))
        run(Code.sortAsc)
        run(Code.merge)
        XCTAssertEqual(text, "b\na\n")
        XCTAssertTrue(messages.isEmpty)
    }

    func testSortBoxKeepsTheBoxSelection() {
        load("x3\ny1\nz2\n")
        let box = EditorBoxRange(top: 0, bottom: 2, left: w, right: 2 * w)
        view.setBoxSelection(box)
        run(Code.sortAsc)
        XCTAssertEqual(text, "y1\nz2\nx3\n")
        let after = view.boxRange
        XCTAssertEqual([after?.top, after?.bottom, after?.left, after?.right], [box.top, box.bottom, box.left, box.right], "矩形選択はそのまま")
        assertCaret(0, 1)
    }

    func testMerge() {
        load("a\na\nb\nb\nb\nc\n", caret: pos(0, 0))
        view.setSelection(from: pos(0, 0), to: pos(6, 0))
        run(Code.merge)
        XCTAssertEqual(text, "a\nb\nc\n")
        assertSelection(pos(0, 0), pos(3, 0))
        XCTAssertEqual(messages, [String(format: L10n.tr("%d行をマージしました。", comment: "STR_ERR_DLGEDITVWCMDNW7"), 3)])
        assertUndo("a\na\nb\nb\nb\nc\n")

        messages = []
        // 1 行の中の選択：改行のある行は行全体になる（原版：終点が行頭でなく改行があれば次の行まで）ので 1 行のマージ
        view.setSelection(from: pos(0, 0), to: pos(0, 1))
        run(Code.merge)
        view.setSelection(from: pos(1, 0), to: pos(3, 0))
        run(Code.merge)
        XCTAssertEqual(text, "a\na\nb\nb\nb\nc\n")
        let notFound = L10n.tr("マージ可能な行がみつかりませんでした。", comment: "STR_ERR_DLGEDITVWCMDNW8")
        XCTAssertEqual(messages, [notFound, notFound])
    }

    /// 改行のない最後の行の中の選択（原版 IsLineOne）：何もしない
    func testMergeInLastLineDoesNothing() {
        load("x", caret: pos(0, 0))
        view.setSelection(from: pos(0, 0), to: pos(0, 1))
        run(Code.merge)
        XCTAssertEqual(text, "x")
        XCTAssertTrue(messages.isEmpty)
    }

    func testMergeInBoxDoesNothing() {
        load("a\na\n")
        view.setBoxSelection(EditorBoxRange(top: 0, bottom: 1, left: 0, right: w))
        run(Code.merge)
        XCTAssertEqual(text, "a\na\n")
        XCTAssertTrue(messages.isEmpty)
    }
}
