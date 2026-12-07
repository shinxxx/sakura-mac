// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge
import XCTest

/// 第 78 步：第 77 步の差異表（macos/docs/phase5-step77.md）の要修の 5 項目のテスト。
/// 1 TAB の途中のキャレットでの矩形貼り付け、2 行末より右のキャレットでの Delete・BackSpace・貼り付け・切り取り、
/// 3 MoveCursor で行末より右まで選んだときの改行、4 インデント・矩形入力のやり直しのカーソル、5 ←→ の文字の単位
final class Step78Tests: XCTestCase {
    private var window: NSWindow!
    private var view: EditorTextView!
    private var tempDir: URL!

    private static let base = "ab\tcdあいef\n12345678\n漢字かな\nx\nlast"

    override func setUpWithError() throws {
        _ = TestCore.home
        _ = NSApplication.shared
        let document = try XCTUnwrap(EditorDocument())
        window = NSWindow(contentRect: NSRect(x: 200, y: 200, width: 600, height: 400), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
        view = EditorTextView(document: document)
        view.pasteboard = NSPasteboard(name: NSPasteboard.Name("jp.sakura-editor.step78-tests.\(UUID().uuidString)"))
        scrollView.documentView = view
        window.contentView = scrollView
        window.makeFirstResponder(view)
        view.contentDidChange()
        MacroHost.showError = { XCTFail("\($0) \($1)") }
        tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("Step78Tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDown() {
        view?.pasteboard.releaseGlobally()
        try? FileManager.default.removeItem(at: tempDir)
        window.close()
        window = nil
        view = nil
    }

    private func load(_ text: String) {
        XCTAssertEqual(view.document.insert(text, at: EditorPosition(line: 0, column: 0)), .success)
        view.contentDidChange()
        view.setCaret(EditorPosition(line: 0, column: 0))
        XCTAssertTrue(runJS("Editor.ChangeTabWidth(4);"))
    }

    private var text: String { view.document.text }
    private var unit: Int { view.layoutUnit }
    private var clipboard: String? { view.pasteboard.string(forType: .string) }

    @discardableResult
    private func runJS(_ source: String) -> Bool {
        JSMacroRunner(view: view, source: source, path: tempDir.appendingPathComponent("t.js").path).run()
    }

    private func assertCaret(_ line: Int, _ column: Int, _ message: String, file: StaticString = #filePath, line l: UInt = #line) {
        XCTAssertEqual(view.caret.line, line, message, file: file, line: l)
        XCTAssertEqual(view.caret.column, column, message, file: file, line: l)
    }

    // MARK: - 1：TAB の途中のキャレットでの矩形貼り付け

    private let tabMid = "Editor.MoveCursorLayout(1, 1 + 3 * Editor.GetDefaultCharLength(), 0);"

    func testPasteBoxAtTabMiddleUsesLayoutColumn() {
        load(Self.base)
        XCTAssertTrue(runJS(tabMid + "Editor.SetClipboard(0, 'L1\\r\\nL2'); Editor.PasteBox();"))
        XCTAssertEqual(text, "abL1\tcdあいef\n123L245678\n漢字かな\nx\nlast", "原版 77P PasteBox.n2@tabMid：2 行目は TAB の途中の桁")
        assertCaret(0, 3, "原版 @1:4：キャレットは元のレイアウト位置")
        XCTAssertEqual(view.caretLayout.x, 3 * unit)
    }

    func testInsBoxTextAtTabMiddleUsesLayoutColumn() {
        load(Self.base)
        XCTAssertTrue(runJS(tabMid + "Editor.InsBoxText('L1\\r\\nL2\\r\\n');"))
        XCTAssertEqual(text, "abL1\tcdあいef\n123L245678\n漢字かな\nx\nlast", "原版 77P InsBoxText.n2e@tabMid")
        assertCaret(0, 3, "原版 @1:4")
    }

    func testPasteOfBoxClipboardAtTabMiddle() {
        load(Self.base)
        XCTAssertTrue(runJS(tabMid + "Editor.SetClipboard(1, 'B1\\r\\nB2\\r\\nB3'); Editor.Paste();"))
        XCTAssertEqual(text, "abB1\tcdあいef\n123B245678\n漢B3字かな\nx\nlast", "原版 77P Paste.box@tabMid")
        assertCaret(0, 3, "原版 @1:4")
    }

    func testPasteOfNormalClipboardAtTabMiddleStillInsertsBeforeTab() {
        load(Self.base)
        XCTAssertTrue(runJS(tabMid + "Editor.SetClipboard(0, 'XY'); Editor.Paste();"))
        XCTAssertEqual(text, "abXY\tcdあいef\n12345678\n漢字かな\nx\nlast", "原版 77P Paste.n1@tabMid（変えていない）")
        assertCaret(0, 4, "原版 @1:5")
    }

    // MARK: - 2：行末より右のキャレット

    /// 4 行目「x」の行末より右（6 桁目）。矩形選択の開始の後の MoveCursorLayout（選択は解除）
    private let beyond = "Editor.SetClipboard(0, 'C'); Editor.MoveCursor(4, 1, 0); Editor.BeginBoxSelect(); Editor.MoveCursorLayout(4, 1 + 6 * Editor.GetDefaultCharLength(), 0);"
    private let head = "ab\tcdあいef\n12345678\n漢字かな\n"

    func testDeleteBeyondLineEndPadsAndJoins() {
        load(Self.base)
        XCTAssertTrue(runJS(beyond + "Editor.Delete();"))
        XCTAssertEqual(text, head + "x     last", "原版 77P beyond.Delete：空白で埋めてから次の行とつなぐ")
        assertCaret(3, 6, "原版 @4:7")
        XCTAssertTrue(runJS("Editor.InsText('|');"))
        XCTAssertEqual(text, head + "x     |last")
        XCTAssertTrue(runJS("Editor.Undo(); Editor.Undo();"))
        XCTAssertEqual(text, Self.base, "埋めた空白と改行の削除は取り消しの 1 歩")
    }

    func testDeleteBeyondEndOfLastLineOnlyPads() {
        load(Self.base)
        XCTAssertTrue(runJS("Editor.MoveCursor(5, 1, 0); Editor.BeginBoxSelect(); Editor.MoveCursorLayout(5, 1 + 8 * Editor.GetDefaultCharLength(), 0); Editor.Delete();"))
        XCTAssertEqual(text, head + "x\nlast    ", "第 80 步（第 79 步差異表 3）：つなぐ行がないので空白で埋めるだけ（原版 79N Delete@beyondLast）")
        assertCaret(4, 8, "原版 @6:8 と同じく埋めた空白の後")
    }

    func testBackSpaceBeyondLineEndOnlyMovesLeft() {
        load(Self.base)
        XCTAssertTrue(runJS(beyond + "Editor.DeleteBack();"))
        XCTAssertEqual(text, Self.base, "原版 77P beyond.DeleteBack：消さない")
        XCTAssertTrue(runJS("Editor.InsText('|');"))
        XCTAssertEqual(text, head + "x    |\nlast", "原版 .probe：左へ 1 桁")
    }

    func testPasteBeyondLineEndPads() {
        load(Self.base)
        XCTAssertTrue(runJS(beyond + "Editor.Paste();"))
        XCTAssertEqual(text, head + "x     C\nlast", "原版 77P beyond.Paste")
        assertCaret(3, 7, "原版 @4:8")
    }

    func testCutBeyondLineEndKeepsColumnQuirk() { checkCutBeyond("Cut") }

    func testCutLineBeyondLineEndKeepsColumnQuirk() { checkCutBeyond("CutLine") }

    private func checkCutBeyond(_ command: String, file: StaticString = #filePath, line: UInt = #line) {
        load(Self.base)
        XCTAssertTrue(runJS(beyond + "Editor.\(command)();"), file: file, line: line)
        XCTAssertEqual(text, head + "last", "原版 77P beyond.\(command)", file: file, line: line)
        XCTAssertEqual(clipboard, "x\n", file: file, line: line)
        assertCaret(3, 3, "原版 .probe「las|t」（原版 Command_DELETE_LINE の LineColumnToIndex2）", file: file, line: line)
    }

    // MARK: - 3：行末より右まで選ぶと改行を含む

    func testMoveCursorSelectionBeyondLineEndIncludesEol() {
        load(Self.base)
        XCTAssertTrue(runJS("Editor.MoveCursor(1, 3, 0); Editor.MoveCursor(1, 20, 1); Editor.Copy();"))
        XCTAssertEqual(clipboard, "\tcdあいef\n", "原版 77P Copy@toEol：改行まで")
        XCTAssertTrue(runJS("Editor.CancelMode(); Editor.MoveCursor(1, 3, 0); Editor.MoveCursor(1, 20, 1); Editor.Cut();"))
        XCTAssertEqual(text, "ab12345678\n漢字かな\nx\nlast", "原版 77P Cut@toEol：次の行とつながる")
        assertCaret(0, 2, "原版 @1:3")
    }

    func testBeginSelectionBeyondLineEndSelectsNothing() {
        load(Self.base)
        XCTAssertTrue(runJS(beyond))
        view.beginSelection(nil)
        XCTAssertNil(view.selection, "F6 の直後：起点もキャレットも行末より右の同じ所（code-review）")
        view.beginSelection(nil)
    }

    // MARK: - 4：やり直しのカーソル

    func testRedoIndentPutsCaretAtCommandEnd() {
        load("first line\nsecond line here\n\tindented\nlast")
        XCTAssertTrue(runJS("Editor.MoveCursor(1, 1, 0); Editor.MoveCursor(4, 1, 1); Editor.IndentTab(); Editor.IndentSpace();"))
        let indented = text
        XCTAssertTrue(runJS("Editor.Undo(); Editor.Undo(); Editor.Redo();"))
        assertCaret(3, 0, "原版 77U indent.redo：命令の終わり（4:1）")
        XCTAssertTrue(runJS("Editor.Redo();"))
        XCTAssertEqual(text, indented)
        assertCaret(3, 0, "原版 @4:1")
    }

    func testRedoBoxTypingPutsCaretAtCommandEnd() {
        load("first line\nsecond line here\n\tindented\nlast")
        XCTAssertTrue(runJS("Editor.MoveCursor(1, 2, 0); Editor.BeginBoxSelect(); Editor.MoveCursor(3, 4, 2); Editor.Char(0x5A);"))
        let typed = text
        XCTAssertTrue(runJS("Editor.CancelMode(); Editor.Undo(); Editor.Redo();"))
        XCTAssertEqual(text, typed)
        assertCaret(0, 2, "原版 77U boxType.redo：@1:3")
    }

    // MARK: - 5：←→ は UTF-16 の 1 字ずつ（サロゲートペア・IVS はまとめて）

    func testLeftRightStepPerOriginalCharacter() {
        // ﾅ ﾞ e U+0301 😀(2) 葛 U+E0100(2) z
        load("ﾅﾞe\u{301}😀葛\u{E0100}z")
        var rights: [Int] = []
        for _ in 0..<7 {
            view.moveRight(nil)
            rights.append(view.caret.column)
        }
        XCTAssertEqual(rights, [1, 2, 3, 4, 6, 9, 10], "原版 77W mix@*.right（CNativeW::GetSizeOfChar）")
        var lefts: [Int] = []
        for _ in 0..<7 {
            view.moveLeft(nil)
            lefts.append(view.caret.column)
        }
        XCTAssertEqual(lefts, [9, 6, 4, 3, 2, 1, 0], "原版 77W mix@*.left")
    }

    func testOverwriteCaretWidthIsOneOriginalCharacter() {
        load("ﾅﾞx")
        XCTAssertEqual(view.caretCharWidth, view.charWidth, accuracy: 0.5, "ﾅ だけの幅（ﾞ は別の字）")
    }

    func testDeleteAndBackSpaceRemoveOneOriginalCharacter() {
        load("e\u{301}😀x")
        view.deleteForward(nil)
        XCTAssertEqual(text, "\u{301}😀x", "結合文字の前の e だけ")
        view.setCaret(EditorPosition(line: 0, column: 3))
        view.deleteBackward(nil)
        XCTAssertEqual(text, "\u{301}x", "サロゲートペアはまとめて")
    }
}
