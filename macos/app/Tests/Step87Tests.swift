// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge
import XCTest

/// 第 87 步：第 86 步の差異表（macos/docs/phase5-step86.md）の 13 項目（置換の範囲・置換対象・クリップボードから貼り付け）のテスト。
/// 期待値は原版 v2.4.3 の出力（macos/tools/compare86/windows-reference/ の WindowsCompare86R）。選択の桁は半角の桁（原版の出力を換算）。
/// 1 行単位の選択の終わり、2 置換で行が増えたときのキャレット、3 矩形の置換の取り消し、4・5 矩形の中の正規表現、6 矩形で行数が変わる置換、
/// 7 置換（1 つ）は矩形の始めから、8 矩形・9 行モード・10 空のクリップボード、11 行削除の後の選択、12「前に挿入」の後の $x、13 幅 0 の選択
final class Step87Tests: XCTestCase {
    private var window: NSWindow!
    private var view: EditorTextView!
    private var tempDir: URL!
    private var savedFreeCursor: String?

    /// 対照の宏と同じ文書（WindowsCompare86R.js の BASE）
    private static let base = "abc abc ABC\r\n\tabc あいう abc\r\n\r\nxabcx abc\r\nｱｲｳ abc ＡＢＣ abcabc\r\naaaa abc\r\nlast abc"

    /// 対照の宏の at・sel・box・caret・selState（選択の桁は半角の桁。半角の途中は「桁+点」）
    private static let prelude = """
        var U = Editor.GetDefaultCharLength();
        function at(line, col) { Editor.CancelMode(); Editor.MoveCursor(line, col, 0); }
        function selRange(l1, c1, l2, c2) { at(l1, c1); Editor.BeginSelect(); Editor.MoveCursor(l2, c2, 1); }
        function goLayout(line, col) { Editor.CancelMode(); Editor.MoveCursor(line, 1, 0); Editor.BeginBoxSelect(); Editor.MoveCursorLayout(line, 1 + (col - 1) * U, 0); }
        function box(l1, c1, l2, c2) { goLayout(l1, c1); Editor.BeginBoxSelect(); Editor.MoveCursorLayout(l2, 1 + (c2 - 1) * U, 2); }
        function caret() { return Editor.ExpandParameter("$y") + ":" + Editor.ExpandParameter("$x"); }
        function col(c) { var x = c - 1; var r = x % U; return (Math.floor(x / U) + 1) + (r ? "+" + r : ""); }
        function selState() {
            var t = Editor.IsTextSelected();
            if (t == 0) return "nosel";
            return "sel" + t + "(" + Editor.GetSelectLineFrom() + ":" + col(Editor.GetSelectColmFrom()) + "-" + Editor.GetSelectLineTo() + ":" + col(Editor.GetSelectColmTo()) + ")";
        }
        function setBase() { Editor.SelectAll(); Editor.Delete(); Editor.InsText(BASE); Editor.GoFileTop(); Editor.CancelMode(); }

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
        view.pasteboard = NSPasteboard(name: NSPasteboard.Name("jp.sakura-editor.step87-tests.\(UUID().uuidString)"))
        scrollView.documentView = view
        window.contentView = scrollView
        window.makeFirstResponder(view)
        view.contentDidChange()
        MacroHost.showError = { XCTFail("\($0) \($1)") }
        tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("Step87Tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        XCTAssertEqual(view.document.insert(Self.base, at: EditorPosition(line: 0, column: 0)), .success)
        view.contentDidChange()
        view.setCaret(EditorPosition(line: 0, column: 0))
        XCTAssertTrue(runJS("Editor.ChangeType(2); Editor.ChangeTabWidth(4);"))
    }

    override func tearDown() {
        EditorTextView.messageHandler = nil
        _ = EditorCore.setCommonSetting(savedFreeCursor ?? "0", section: "Common", key: "bIsFreeCursorMode")
        view?.pasteboard.releaseGlobally()
        try? FileManager.default.removeItem(at: tempDir)
        window.close()
        window = nil
        view = nil
    }

    private var clipboard: String? { view.pasteboard.string(forType: .string) }

    @discardableResult
    private func runJS(_ source: String, file: StaticString = #filePath, line: UInt = #line) -> Bool {
        let base = Self.base.replacingOccurrences(of: "\r", with: "\\r").replacingOccurrences(of: "\n", with: "\\n")
            .replacingOccurrences(of: "\t", with: "\\t")
        let ok = JSMacroRunner(view: view, source: "var BASE = \"\(base)\";\n" + Self.prelude + source,
                               path: tempDir.appendingPathComponent("t.js").path).run()
        XCTAssertTrue(ok, source, file: file, line: line)
        return ok
    }

    private func evalJS(_ expression: String) -> String {
        runJS("Editor.SetClipboard(0, String(\(expression)));")
        return clipboard ?? ""
    }

    /// $y:$x と選択（原版の対照の state() の後半）
    private var where_: String { evalJS("caret() + ' ' + selState()") }
    private var text: String { view.document.text }

    // MARK: - 1・2：普通の選択の選択範囲置換

    func testLinesSelectionEndStaysAtLineTop() {
        runJS("setBase(); selRange(2, 1, 5, 1); Editor.ReplaceAll('abc', 'X', 0x80);")
        XCTAssertEqual(text, "abc abc ABC\r\n\tX あいう X\r\n\r\nxXx X\r\nｱｲｳ abc ＡＢＣ abcabc\r\naaaa abc\r\nlast abc")
        XCTAssertEqual(where_, "5:1 sel1(2:1-5:1)", "原版 ReplaceAll.plain@lines：選択の終わりは 5:1 のまま")
    }

    func testCaretAtSelectionEndAfterLineSplit() {
        runJS("setBase(); selRange(1, 5, 1, 8); Editor.ReplaceAll('abc', '1\\r\\n2', 0x80);")
        XCTAssertEqual(where_, "3:3 sel1(1:5-3:2+1)", "原版 ReplaceAll.crlf@inLine：キャレットは選択の終わり（次の行の行頭ではない）")
    }

    // MARK: - 3〜7：矩形選択

    func testBoxReplaceAllUndoGoesToFirstReplacement() {
        runJS("setBase(); box(1, 2, 6, 8); Editor.ReplaceAll('abc', 'X', 0x80);")
        XCTAssertEqual(text, "abc X ABC\r\n\tX あいう abc\r\n\r\nxXx abc\r\nｱｲｳ X ＡＢＣ abcabc\r\naaaa abc\r\nlast abc")
        XCTAssertEqual(where_, "6:8 sel2(1:2-6:8)")
        runJS("Editor.Undo();")
        XCTAssertEqual(text, Self.base)
        XCTAssertEqual(where_, "1:5 nosel", "原版 ReplaceAll.plain@box.undo：矩形の左上の最初の置換の位置")
    }

    func testBoxRegexHeadDoesNotMatchInsideBox() {
        runJS("setBase(); box(1, 2, 6, 8); Editor.ReplaceAll('^', '>', 0x84);")
        XCTAssertEqual(text, Self.base, "原版 ReplaceAll.reHead@box：矩形が 2 桁目からなので ^ は一致しない")
    }

    func testBoxZeroWidthMatchReplacedOnce() {
        runJS("setBase(); box(1, 2, 6, 8); Editor.ReplaceAll('x*', '-', 0x84);")
        XCTAssertEqual(text, "abc abc ABC\r\n\tabc あいう abc\r\n\r\nxabc-- abc\r\nｱｲｳ abc ＡＢＣ abcabc\r\naaaa abc\r\nlast abc",
                       "原版 ReplaceAll.reZero@box：4 行目の 1 か所だけ")
        XCTAssertEqual(where_, "6:8 sel2(1:2-6:8)")
    }

    func testReplaceNextStartsAtBoxStart() {
        runJS("setBase(); box(1, 2, 6, 8); Editor.Replace('abc', 'X', 0);")
        XCTAssertEqual(text.components(separatedBy: "\r\n")[0], "abc X ABC", "原版 Replace.plain@box.1：矩形の始めから探す")
        XCTAssertEqual(where_, "1:7 sel1(1:7-1:10)")
        runJS("Editor.Replace('abc', 'X', 0);")
        XCTAssertEqual(text.components(separatedBy: "\r\n")[0], "abc X X")
        XCTAssertEqual(where_, "2:2 sel1(2:5-2:8)", "原版 Replace.plain@box.2")
    }

    // MARK: - 8〜10：クリップボードから貼り付ける

    func testPasteBoxClipboardPastesAsBox() {
        runJS("setBase(); Editor.SetClipboard(1, 'B1\\r\\nB2'); selRange(1, 5, 1, 8); Editor.ReplaceAll('abc', 'IGNORED', 0xC0);")
        XCTAssertEqual(text, "abc B1 ABC\r\n\tB2abc あいう abc\r\n\r\nxabcx abc\r\nｱｲｳ abc ＡＢＣ abcabc\r\naaaa abc\r\nlast abc",
                       "原版 ReplaceAll.paste.box@inLine：B2 は次の行の同じ桁")
        XCTAssertEqual(where_, "1:5 nosel")
    }

    func testPasteLineClipboardInsertsAboveLine() {
        runJS("setBase(); Editor.SetClipboard(2, 'L\\r\\n'); selRange(1, 5, 1, 8); Editor.ReplaceAll('abc', 'IGNORED', 0xC0);")
        XCTAssertEqual(text, "L\r\nL\r\nabc  \r\n\tabc あいう abc\r\n\r\nxabcx abc\r\nｱｲｳ abc ＡＢＣ abcabc\r\naaaa abc\r\nlast abc",
                       "原版 ReplaceAll.paste.line@inLine：一致した行の上に 1 行ずつ")
        XCTAssertEqual(where_, "3:7 sel1(1:5-3:6+1)")
    }

    func testPasteEmptyClipboardDeletesWithoutMessage() {
        var messages: [String] = []
        EditorTextView.messageHandler = { if let m = $0 { messages.append(m) } }
        runJS("setBase(); Editor.SetClipboard(0, ''); selRange(1, 5, 1, 8); Editor.ReplaceAll('abc', 'IGNORED', 0xC0);")
        XCTAssertEqual(text.components(separatedBy: "\r\n")[0], "abc  ABC", "原版 ReplaceAll.paste.empty@inLine：空の文字列で置換")
        XCTAssertEqual(messages, [], "原版はメッセージを出さない")
        runJS("setBase(); Editor.SetClipboard(0, ''); Editor.ReplaceAll('abc', 'IGNORED', 0x140);")
        XCTAssertEqual(text, Self.base)
        XCTAssertEqual(where_, "7:9 nosel", "原版 ReplaceAll.paste.empty.insert@file")
        runJS("Editor.Undo();")
        XCTAssertEqual(text, Self.base, "原版：空の挿入も取り消しの 1 歩（setText は取り消さない）")
    }

    // MARK: - 11：行削除の後の選択

    func testDeleteLineToEndKeepsReversedSelection() {
        runJS("setBase(); selRange(5, 1, 7, 9); Editor.ReplaceAll('abc', '', 0x380);")
        XCTAssertEqual(text, "abc abc ABC\r\n\tabc あいう abc\r\n\r\nxabcx abc\r\n")
        XCTAssertEqual(where_, "4:10 sel1(5:1-4:10)", "原版 ReplaceAll.deleteLine.plain@toEOF：選択は逆向きのまま残る")
    }

    func testDeleteLineSelectionStartStays() {
        runJS("setBase(); selRange(1, 6, 4, 4); Editor.ReplaceAll('abc', '', 0x380);")
        XCTAssertEqual(where_, "2:4 sel1(1:6-2:4)", "原版 ReplaceAll.deleteLine.plain@midToMid：選択の始めの桁はそのまま")
    }

    func testDeleteLineInBoxKeepsSelectionOrder() {
        runJS("setBase(); box(2, 3, 5, 12); Editor.ReplaceAll('^', '#', 0x384);")
        XCTAssertEqual(text, "abc abc ABC\r\naaaa abc\r\nlast abc")
        XCTAssertEqual(where_, "1:12 sel2(2:3-1:12)", "原版 ReplaceAll.deleteLine.reHead@boxCut（sel2(2:15-1:78)、桁は半角単位に直した値）：矩形の始点の行が終点の行より後のまま")
    }

    // MARK: - 12・13

    func testInsertBeforeLastMatchKeepsLogicCaret() {
        runJS("setBase(); at(7, 3); Editor.Replace('abc', 'X', 0x100);")
        XCTAssertEqual(text.components(separatedBy: "\r\n").last, "last Xabc")
        XCTAssertEqual(where_, "7:7 nosel", "原版 Replace.plain.insert@lastLine.1：$x は挿入した文字の後ろ")
        runJS("Editor.Replace('abc', 'X', 0x100);")
        XCTAssertEqual(text.components(separatedBy: "\r\n").last, "last Xabc", "原版 .2：もう置換しない")
        XCTAssertEqual(where_, "7:7 nosel")
    }

    func testStaleLogicCaretClearedWhenCaretMoves() {
        // 代码审查：キャレットが動いて同じ位置に戻ったら、原版は MoveCursor でロジック位置を作り直す（挿入した文字の前の値は残らない）
        runJS("setBase(); at(7, 3); Editor.Replace('abc', 'X', 0x100); Editor.Left(); Editor.Right();")
        XCTAssertEqual(where_, "7:10 nosel", "レイアウトのキャレットは行末（7:10）")
    }

    func testEmptySelectionReplacesNothing() {
        runJS("setBase(); at(1, 5); Editor.BeginSelect(); Editor.ReplaceAll('abc', 'X', 0x80);")
        XCTAssertEqual(text, Self.base, "原版 ReplaceAll.emptySel：幅 0 の選択の中は何も置換しない")
        XCTAssertEqual(where_, "1:5 nosel")
    }
}
