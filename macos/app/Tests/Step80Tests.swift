// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge
import XCTest

/// 第 80 步：第 79 步の差異表（macos/docs/phase5-step79.md）の要修の 12 項目のテスト。
/// 期待値は原版 v2.4.3 の出力（macos/tools/compare79/windows-reference/ の WindowsCompare79N・79F）。
/// 1 行末より右の改行、2 上書きモード、3 最後の行の Delete、4 行末より右のロジック位置（選択・行頭まで削除・単語の命令）、
/// 5 行モード貼り付け・行の二重化のキャレット、6 TAB・全角の途中の BackSpace・単語左、7 最後の行の行末より右の →、
/// 8 矩形選択の Home・End と解除、9 フリーカーソルの TAB・全角の途中の →、10 フリーカーソルの行削除のキャレット、
/// 11 行削除の取り消しのキャレット、12 フリーカーソルの WordCut
final class Step80Tests: XCTestCase {
    private var window: NSWindow!
    private var view: EditorTextView!
    private var tempDir: URL!
    private var savedFreeCursor: String?

    /// 対照の宏と同じ文書（WindowsCompare79N.js の BASE）
    private static let base = "ab\tcdあいef\r\n12345678\r\n漢字かな\r\n\r\nx\r\nlast"
    private static let head = "ab\tcdあいef\r\n12345678\r\n漢字かな\r\n"

    /// 対照の宏の位置（JScript）。beyond は矩形選択を始めてから MoveCursorLayout（選択は解除、キャレットはそのレイアウト位置）
    private static let prelude = """
        var U = Editor.GetDefaultCharLength();
        function beyond(line, col) { Editor.MoveCursor(line, 1, 0); Editor.BeginBoxSelect(); Editor.MoveCursorLayout(line, 1 + (col - 1) * U, 0); }
        function tabMid() { Editor.MoveCursorLayout(1, 1 + 3 * U, 0); }
        function fullMid() { Editor.MoveCursorLayout(3, 1 + 1 * U, 0); }
        function box() { Editor.MoveCursor(1, 2, 0); Editor.BeginBoxSelect(); Editor.MoveCursor(3, 3, 2); }

        """

    override func setUpWithError() throws {
        _ = TestCore.home
        _ = NSApplication.shared
        savedFreeCursor = EditorCore.commonSetting(section: "Common", key: "bIsFreeCursorMode")
        _ = EditorCore.setCommonSetting("0", section: "Common", key: "bIsFreeCursorMode")
        let document = try XCTUnwrap(EditorDocument())
        window = NSWindow(contentRect: NSRect(x: 200, y: 200, width: 600, height: 400), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
        view = EditorTextView(document: document)
        view.pasteboard = NSPasteboard(name: NSPasteboard.Name("jp.sakura-editor.step80-tests.\(UUID().uuidString)"))
        scrollView.documentView = view
        window.contentView = scrollView
        window.makeFirstResponder(view)
        view.contentDidChange()
        MacroHost.showError = { XCTFail("\($0) \($1)") }
        tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("Step80Tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        load(Self.base)
    }

    override func tearDown() {
        _ = EditorCore.setCommonSetting(savedFreeCursor ?? "0", section: "Common", key: "bIsFreeCursorMode")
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

    private func freeCursor() {
        _ = EditorCore.setCommonSetting("1", section: "Common", key: "bIsFreeCursorMode")
    }

    private var text: String { view.document.text }
    /// 改行を LF にそろえる（新しく入れる改行・矩形のテキストの改行は設定による）
    private func lf(_ s: String?) -> String { (s ?? "").replacingOccurrences(of: "\r\n", with: "\n") }
    private var clipboard: String? { view.pasteboard.string(forType: .string) }

    @discardableResult
    private func runJS(_ source: String, file: StaticString = #filePath, line: UInt = #line) -> Bool {
        let ok = JSMacroRunner(view: view, source: Self.prelude + source, path: tempDir.appendingPathComponent("t.js").path).run()
        XCTAssertTrue(ok, source, file: file, line: line)
        return ok
    }

    private func evalJS(_ expression: String) -> String {
        runJS("Editor.SetClipboard(0, String(\(expression)));")
        return clipboard ?? ""
    }

    private func assertCaret(_ line: Int, _ column: Int, _ message: String, file: StaticString = #filePath, line l: UInt = #line) {
        XCTAssertEqual(view.caret.line, line, message, file: file, line: l)
        XCTAssertEqual(view.caret.column, column, message, file: file, line: l)
    }

    /// 対照の宏の .probe：選択を解除して「|」を入れ、その行を見る（取り消して戻す）
    private func probe() -> String {
        let saved = clipboard
        runJS("Editor.CancelMode(); var y = Number(Editor.ExpandParameter('$y')); Editor.InsText('|'); Editor.SetClipboard(0, Editor.GetLineStr(y).replace(/[\\r\\n]+$/, '')); Editor.Undo();")
        let line = clipboard ?? ""
        if let saved { view.setClipboard(saved) }
        return line
    }

    /// 対照の宏の $y:$x
    private var macroCaret: String { evalJS("Editor.ExpandParameter('$y') + ':' + Editor.ExpandParameter('$x')") }

    // MARK: - 1：行末より右の改行

    func testNewlineBeyondLineEndPads() {
        runJS("beyond(5, 7); Editor.Char(13);")
        XCTAssertEqual(lf(text), lf(Self.head + "\r\nx     \r\n\r\nlast"), "原版 79N charCR@beyond：空白で埋めてから改行")
        assertCaret(5, 0, "原版 @6:1")
    }

    func testNewlineBeyondEmptyLineHasNoIndent() {
        runJS("beyond(4, 4); Editor.Char(13);")
        XCTAssertEqual(lf(text), lf(Self.head + "   \r\n\r\nx\r\nlast"), "原版 79N charCR@beyondEmpty：埋めた空白は新しい行のインデントにしない")
        assertCaret(4, 0, "原版 @5:1")
    }

    // MARK: - 2：上書きモード

    func testOverwriteBeyondLineEndPads() {
        runJS("beyond(5, 7); Editor.ChgmodINS(); Editor.Char(0x5A); Editor.Char(0x5A); Editor.ChgmodINS();")
        XCTAssertEqual(text, Self.head + "\r\nx     ZZ\r\nlast", "原版 79N over.charZZZ@beyond：最初の文字の前に空白で埋める")
        XCTAssertEqual(macroCaret, "5:9")
    }

    // MARK: - 4：行末より右のロジック位置は改行の後ろ

    func testShiftSelectionFromBeyondIncludesEol() {
        runJS("beyond(5, 7); Editor.Up_Sel();")
        XCTAssertEqual(evalJS("Editor.GetSelectedString(0)"), "\r\nx\r\n", "原版 79N Up_Sel@beyond")
        runJS("Editor.CancelMode(); beyond(5, 7); Editor.Down_Sel();")
        XCTAssertEqual(evalJS("Editor.GetSelectedString(0)"), "last", "原版 79N Down_Sel@beyond：次の行の頭から")
        runJS("Editor.CancelMode(); beyond(5, 7); Editor.GoLineEnd_Sel();")
        XCTAssertEqual(evalJS("Editor.GetSelectedString(0)"), "\r\n", "原版 79N GoLineEnd_Sel@beyond")
        runJS("Editor.CancelMode(); beyond(5, 7); Editor.Right_Sel();")
        XCTAssertEqual(evalJS("Editor.IsTextSelected()"), "1", "原版 79N Right_Sel@beyond：選択中だが文字はない")
        XCTAssertEqual(evalJS("Editor.GetSelectedString(0)"), "")
    }

    func testLineDeleteToStartBeyondDeletesEol() {
        runJS("beyond(5, 7); Editor.LineCutToStart();")
        XCTAssertEqual(text, Self.head + "\r\nlast", "原版 79N LineCutToStart@beyond：改行まで")
        XCTAssertEqual(clipboard, "x\r\n")
        assertCaret(4, 0, "原版 @5:1")
        runJS("Editor.Undo();")
        XCTAssertEqual(text, Self.base)
        XCTAssertEqual(macroCaret, "5:3", "原版 .undo：命令の前のロジック位置（改行の中）")
        XCTAssertNotNil(view.caretLayoutOverride, "行末より右")
    }

    func testWordDeleteToStartBeyondJoinsLines() {
        runJS("beyond(5, 7); Editor.WordDeleteToStart();")
        XCTAssertEqual(text, Self.head + "\r\nxlast", "原版 79N WordDeleteToStart@beyond")
        assertCaret(4, 1, "原版 @5:2")
    }

    func testWordDeleteToEndBeyondOnlyMovesCaret() {
        runJS("beyond(5, 7); Editor.WordDeleteToEnd();")
        XCTAssertEqual(text, Self.base, "原版 79N WordDeleteToEnd@beyond：消す文字はない")
        assertCaret(5, 0, "原版 @6:1")
        runJS("Editor.Undo();")
        XCTAssertEqual(macroCaret, "5:3", "原版 .undo：キャレットだけの 1 歩")
    }

    func testWordDeleteBeyondDoesNothing() {
        runJS("beyond(5, 7); Editor.WordDelete();")
        XCTAssertEqual(text, Self.base, "原版 79N WordDelete@beyond")
        XCTAssertEqual(probe(), "x     |", "キャレットはそのまま")
    }

    func testWordCutBeyondCutsNothing() {
        runJS("Editor.SetClipboard(0, '(empty)'); beyond(5, 7); Editor.WordCut();")
        XCTAssertEqual(text, Self.base, "原版 79N WordCut@beyond")
        XCTAssertEqual(clipboard ?? "", "", "クリップボードは空")
        assertCaret(5, 0, "原版 @6:1")
    }

    func testCutAndDeleteOfEmptyBeyondSelectionDeleteNothing() {
        runJS("beyond(5, 7); Editor.Right_Sel(); Editor.Cut();")
        XCTAssertEqual(text, Self.base, "code-review：行末より右だけの選択（文字なし）の切り取りは行を切り取らない")
        XCTAssertEqual(clipboard ?? "", "")
        runJS("beyond(5, 7); Editor.Right_Sel(); Editor.Delete();")
        XCTAssertEqual(text, Self.base, "Delete も行をつながない")
    }

    // MARK: - 5：行モード貼り付け・行の二重化のキャレット

    func testLinePasteBeyondKeepsLogicColumn() {
        runJS("beyond(5, 7); Editor.SetClipboard(2, 'L\\r\\n'); Editor.Paste();")
        XCTAssertEqual(text, Self.head + "\r\nL\r\nx\r\nlast")
        XCTAssertEqual(macroCaret, "6:3", "原版 79N pasteLine@beyond")
        XCTAssertEqual(probe(), "x |")
    }

    func testDuplicateLineBeyondKeepsLayoutColumn() {
        runJS("beyond(5, 7); Editor.DuplicateLine();")
        XCTAssertEqual(text, Self.head + "\r\nx\r\nx\r\nlast")
        XCTAssertEqual(probe(), "x     |", "原版 79N DuplicateLine@beyond")
        runJS("Editor.MoveCursor(1, 1, 0); beyond(7, 8); Editor.DuplicateLine();")
        XCTAssertEqual(probe(), "last   |", "原版 79N DuplicateLine@beyondLast")
    }

    // MARK: - 6：TAB・全角の途中

    func testBackSpaceInsideTabDeletesTab() {
        runJS("tabMid(); Editor.DeleteBack();")
        XCTAssertEqual(text, "abcdあいef\r\n12345678\r\n漢字かな\r\n\r\nx\r\nlast", "原版 79N DeleteBack@tabMid")
        assertCaret(0, 2, "原版 @1:3")
    }

    func testBackSpaceInsideFullWidthDeletesIt() {
        runJS("fullMid(); Editor.DeleteBack();")
        XCTAssertEqual(text, "ab\tcdあいef\r\n12345678\r\n字かな\r\n\r\nx\r\nlast", "原版 79N DeleteBack@fullMid")
        assertCaret(2, 0, "原版 @3:1")
        runJS("Editor.Undo();")
        XCTAssertEqual(text, Self.base)
        assertCaret(2, 0, "原版 .undo @3:1")
    }

    func testWordLeftInsideFullWidthGoesToCharStart() {
        runJS("fullMid(); Editor.WordLeft();")
        assertCaret(2, 0, "原版 79N WordLeft@fullMid")
        runJS("fullMid(); Editor.WordDeleteToStart();")
        XCTAssertEqual(text, Self.base, "原版 WordDeleteToStart@fullMid：消さない")
        assertCaret(2, 0, "")
        runJS("Editor.Undo();")
        XCTAssertEqual(text, Self.base, "キャレットだけの 1 歩（準備の InsText は取り消さない）")
    }

    // MARK: - 7：最後の行の行末より右の →

    func testRightBeyondLastLineClampsToEnd() {
        runJS("beyond(6, 8); Editor.Right();")
        XCTAssertEqual(probe(), "last|", "原版 79N Right@beyondLast")
        runJS("beyond(6, 8); Editor.WordRight();")
        XCTAssertEqual(probe(), "last|", "原版 79N WordRight@beyondLast")
    }

    // MARK: - 8：矩形選択の Home・End と解除

    func testBoxSelectionExtendsWithLineTop() {
        runJS("box(); Editor.GoLineTop();")
        XCTAssertEqual(evalJS("Editor.IsTextSelected()"), "2", "原版 79N GoLineTop@box：矩形のまま")
        let range = evalJS("Editor.GetSelectLineFrom() + ':' + Editor.GetSelectColmFrom() + '-' + Editor.GetSelectLineTo() + ':' + Editor.GetSelectColmTo()")
        XCTAssertEqual(range, "1:\(1 + view.layoutUnit)-3:1", "原版 sel2(1:8-3:1)：2 点の前後の順")
        XCTAssertEqual(lf(evalJS("Editor.GetSelectedString(0)")), "a\n1\n\n")
    }

    func testCancelBoxSelectionClampsCaret() {
        runJS("box(); Editor.Down();")
        XCTAssertEqual(probe(), "|", "原版 79N Down@box.probe：解除で行末へ")
    }

    // MARK: - 9：フリーカーソルの TAB・全角の途中の →

    func testFreeCursorRightInsideTab() {
        freeCursor()
        runJS("tabMid(); Editor.Right();")
        assertCaret(0, 3, "原版 79F Right@tabMid：TAB の後ろ")
        runJS("fullMid(); Editor.Right_Sel();")
        XCTAssertEqual(evalJS("Editor.GetSelectedString(0)"), "漢", "原版 79F Right_Sel@fullMid")
    }

    // MARK: - 10・11：行削除のキャレットと取り消し

    func testFreeCursorCutKeepsColumn() {
        freeCursor()
        runJS("beyond(5, 7); Editor.Cut();")
        XCTAssertEqual(text, Self.head + "\r\nlast")
        XCTAssertEqual(probe(), "last  |", "原版 79F Cut@beyond：同じレイアウト位置")
        runJS("fullMid(); Editor.DeleteLine();")
        XCTAssertEqual(probe(), " |", "原版 79F DeleteLine@fullMid")
    }

    func testUndoCutLineBeyondRestoresBeyondCaret() {
        runJS("beyond(4, 4); Editor.CutLine();")
        XCTAssertEqual(text, Self.head + "x\r\nlast")
        runJS("Editor.Undo();")
        XCTAssertEqual(text, Self.base)
        XCTAssertEqual(macroCaret, "4:2", "原版 79N CutLine@beyondEmpty.undo")
    }

    // MARK: - 12：フリーカーソルの WordCut

    func testFreeCursorWordCutAtEndCutsNothing() {
        freeCursor()
        runJS("Editor.SetClipboard(0, '(empty)'); Editor.MoveCursor(6, 5, 0); Editor.WordCut();")
        XCTAssertEqual(text, Self.base, "原版 79F WordCut@lastEnd：次の文字が行末より右")
        XCTAssertEqual(clipboard ?? "", "")
        XCTAssertEqual(probe(), "last|")
    }

    func testNoFreeCursorWordCutAtEndCutsLine() {
        runJS("Editor.MoveCursor(6, 5, 0); Editor.WordCut();")
        XCTAssertEqual(text, Self.head + "\r\nx\r\n", "原版 79N WordCut@lastEnd：行を切り取る")
        XCTAssertEqual(clipboard, "last")
    }
}
