// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge
import XCTest

/// 第 83 步：第 82 步の差異表（macos/docs/phase5-step82.md）の 8 項目（矩形選択の編集）のテスト。
/// 期待値は原版 v2.4.3 の出力（macos/tools/compare82/windows-reference/ の WindowsCompare82N・82F）。
/// 1 空の矩形の Delete、2 幅 0 の矩形の選択文字列、3 起点に戻ったら選択なし、4 矩形選択中の単語移動、
/// 5 行末より右・文字の途中のキャレット、6 何も変えない命令の取り消しの 1 歩、7 やり直したときのキャレット、8 行末より右の矩形での改行
final class Step83Tests: XCTestCase {
    private var window: NSWindow!
    private var view: EditorTextView!
    private var tempDir: URL!
    private var savedFreeCursor: String?

    /// 対照の宏と同じ文書（WindowsCompare82N.js の BASE）
    private static let base = "abc\tdef\r\nあいうえお\r\n12\r\n\r\n\tTAB  x \r\nABCDEFGHIJ\r\nｱｲｳ全角z\r\nlast"

    /// 対照の宏の goLayout・box（桁はレイアウトの半角の桁、1 から）
    private static let prelude = """
        var U = Editor.GetDefaultCharLength();
        function goLayout(line, col) { Editor.CancelMode(); Editor.MoveCursor(line, 1, 0); Editor.BeginBoxSelect(); Editor.MoveCursorLayout(line, 1 + (col - 1) * U, 0); }
        function box(l1, c1, l2, c2) { goLayout(l1, c1); Editor.BeginBoxSelect(); Editor.MoveCursorLayout(l2, 1 + (c2 - 1) * U, 2); }
        function caret() { return Editor.ExpandParameter("$y") + ":" + Editor.ExpandParameter("$x"); }
        function sel() { var t = Editor.IsTextSelected(); return t == 0 ? "nosel" : "sel" + t; }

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
        view.pasteboard = NSPasteboard(name: NSPasteboard.Name("jp.sakura-editor.step83-tests.\(UUID().uuidString)"))
        scrollView.documentView = view
        window.contentView = scrollView
        window.makeFirstResponder(view)
        view.contentDidChange()
        MacroHost.showError = { XCTFail("\($0) \($1)") }
        tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("Step83Tests-\(UUID().uuidString)")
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

    // MARK: - 対照の宏と同じ書き方

    /// $y:$x と選択の有無（nosel・sel1・sel2）
    private var where_: String { evalJS("caret() + ' ' + sel()") }

    /// 取り消して見て、やり直して見る（対照の宏の .undo。命令が取り消しの 1 歩を作らなかったら、取り消したのは準備なので戻して nil）
    private func undoRedo() -> (undo: String, redo: String)? {
        guard view.document.canUndo else { return nil }
        runJS("Editor.Undo();")
        if view.document.text.isEmpty {
            runJS("Editor.Redo();")
            return nil
        }
        let undo = where_
        runJS("Editor.Redo();")
        return (undo, where_)
    }

    /// 対照の宏の setText：文書を BASE にして（取り消しの 1 歩）、キャレットを先頭へ
    private func reset() {
        runJS("Editor.CancelMode(); Editor.SelectAll(); Editor.Delete(); Editor.InsText('" + Self.base.replacingOccurrences(of: "\t", with: "\\t").replacingOccurrences(of: "\r", with: "\\r").replacingOccurrences(of: "\n", with: "\\n") + "'); Editor.GoFileTop(); Editor.CancelMode();")
        XCTAssertEqual(view.document.text, Self.base)
    }

    // MARK: - 1・3：空の矩形の Delete、起点に戻ったら選択なし

    func testDeleteOfPointBoxDeletesNothing() {
        runJS("goLayout(1, 2); Editor.Up_BoxSel(); Editor.Up_BoxSel();")
        XCTAssertEqual(where_, "1:2 sel2", "原版 82N kbd.Up2@half：動けなくても点の矩形は選択")
        XCTAssertEqual(evalJS("Editor.GetSelectedString(0)"), "\r\n", "原版 text=<CRLF>")
        runJS("Editor.Delete();")
        XCTAssertEqual(view.document.text, Self.base, "原版 kbd.Up2@half.delete：何も消さない")
        XCTAssertEqual(where_, "1:2 nosel")
    }

    func testCopyOfPointBoxCopiesLikeCut() {
        // 代码审查：点の矩形選択は Cut と同じく Copy でも選択あり（原版 IsTextSelected）。「選択なしでコピー」がオフでも使え、CRLF だけをコピー
        let saved = EditorCore.commonSetting(section: "Common", key: "bEnableNoSelectCopy") ?? "1"
        defer { _ = EditorCore.setCommonSetting(saved, section: "Common", key: "bEnableNoSelectCopy") }
        _ = EditorCore.setCommonSetting("0", section: "Common", key: "bEnableNoSelectCopy")
        runJS("goLayout(1, 2); Editor.Up_BoxSel();")
        XCTAssertTrue(view.validateMenuItem(NSMenuItem(title: "", action: #selector(EditorTextView.cut(_:)), keyEquivalent: "")))
        view.copy(nil)
        XCTAssertEqual(clipboard, "\r\n")
    }

    func testDeleteOfPointBoxOnEmptyLineKeepsEol() {
        runJS("goLayout(4, 1); Editor.Left_BoxSel(); Editor.Left_BoxSel(); Editor.Delete();")
        XCTAssertEqual(view.document.text, Self.base, "原版 82N kbd.Left2@empty.delete：空行の改行を消さない")
        XCTAssertEqual(where_, "4:1 nosel")
    }

    func testBeginBoxSelectTwiceSelectsPoint() {
        runJS("box(1, 2, 3, 3); Editor.BeginBoxSelect();")
        XCTAssertEqual(evalJS("Editor.GetSelectedString(0)"), "\r\n", "原版 82N BeginBoxSelect@inside：text=<CRLF>")
    }

    func testReturnToAnchorClearsBoxSelection() {
        runJS("goLayout(1, 2); Editor.GoFileTop_BoxSel();")
        XCTAssertEqual(where_, "1:2 nosel", "原版 82N kbd.FileTop@half：起点に戻ったら選択なし")
        runJS("Editor.Delete();")
        XCTAssertTrue(view.document.text.hasPrefix("ac\t"), "原版 kbd.FileTop@half.delete：選択なしの Delete")
    }

    func testLineEndAtLastLineEndClearsBoxSelection() {
        runJS("goLayout(8, 5); Editor.Down_BoxSel();")
        XCTAssertEqual(where_, "8:5 sel2", "原版 82N kbd.Down2@lastEnd：動けなくても選択")
        runJS("Editor.GoLineEnd_BoxSel();")
        XCTAssertEqual(where_, "8:5 nosel", "原版 82N kbd.LineEnd@lastEnd")
        runJS("goLayout(8, 5); Editor.Down_BoxSel(); Editor.Delete();")
        XCTAssertEqual(where_, "8:5 nosel", "原版 kbd.Down2@lastEnd.delete：選択を解く")
    }

    // MARK: - 2：幅 0 の矩形の文字列

    func testZeroWidthBoxText() {
        runJS("box(1, 3, 4, 3);")
        XCTAssertEqual(evalJS("Editor.GetSelectedString(0)"), "\r\n\r\n\r\n\r\n", "原版 82N zero：各行に改行")
    }

    // MARK: - 4：矩形選択中の単語移動

    func testWordRightInBoxStaysInLine() {
        runJS("goLayout(2, 3); Editor.Down_BoxSel(); Editor.WordRight_BoxSel();")
        XCTAssertEqual(where_, "3:4 sel2", "原版 82N kbd.WordRight@full：行末から 1 桁右（次の行へ行かない）")
        XCTAssertEqual(evalJS("Editor.GetSelectColmTo()"), String(1 + 3 * view.layoutUnit))
        runJS("goLayout(8, 5); Editor.Down_BoxSel(); Editor.WordRight_BoxSel();")
        XCTAssertEqual(evalJS("Editor.GetSelectColmTo()"), String(1 + 5 * view.layoutUnit), "原版 kbd.WordRight@lastEnd：sel2(8:29-8:36)")
    }

    func testWordRightWithBoxLock() {
        runJS("box(1, 2, 3, 3); Editor.WordRight();")
        XCTAssertEqual(where_, "3:4 sel2", "原版 82N WordRight@inside")
        XCTAssertEqual(lf(evalJS("Editor.GetSelectedString(0)")), "bc\nあ\n2\n")
    }

    func testWordLeftInBoxFromInsideFullWidth() {
        runJS("goLayout(1, 2); Editor.Down_BoxSel(); Editor.WordLeft_BoxSel();")
        XCTAssertEqual(where_, "2:1 sel2", "原版 82N kbd.WordLeft@half：全角の途中から文字の先頭へ（前の行へ行かない）")
        XCTAssertEqual(lf(evalJS("Editor.GetSelectedString(0)")), "a\n\n")
        runJS("goLayout(4, 1); Editor.Down_BoxSel(); Editor.WordLeft_BoxSel();")
        XCTAssertEqual(where_, "5:1 sel2", "原版 82N kbd.WordLeft@empty：行頭から動かない")
    }

    // MARK: - 5・6：行末より右の矩形

    func testDeleteBeyondBoxKeepsCaretBeyond() {
        reset()
        runJS("box(3, 5, 4, 9); Editor.Delete();")
        XCTAssertEqual(where_, "3:4 nosel", "原版 82N Delete@beyond：キャレットは左上（行末より右）")
        XCTAssertNil(undoRedo(), "原版 Delete@beyond.undo=none")
    }

    func testConvertBeyondBoxRecordsUndoStep() {
        reset()
        runJS("box(3, 5, 4, 9); Editor.ToUpper();")
        XCTAssertEqual(where_, "3:4 nosel", "原版 82N ToUpper@beyond")
        let r = undoRedo()
        XCTAssertEqual(r?.undo, "3:4 nosel", "原版 ToUpper@beyond.undo：何も変えなくても 1 歩")
        XCTAssertEqual(r?.redo, "3:4 nosel")
    }

    func testDeleteZeroWidthBoxRecordsUndoStep() {
        reset()
        runJS("box(1, 3, 4, 3); Editor.Delete();")
        XCTAssertEqual(view.document.text, Self.base)
        XCTAssertEqual(where_, "1:3 nosel", "原版 82N Delete@zero")
        let r = undoRedo()
        XCTAssertEqual(r?.undo, "4:2 nosel", "原版 Delete@zero.undo：命令の前のキャレット（空行の行末より右）")
        XCTAssertEqual(r?.redo, "1:3 nosel")
    }

    func testSortBeyondBoxKeepsCaretBeyond() {
        reset()
        runJS("box(3, 5, 4, 9); Editor.SortAsc();")
        XCTAssertEqual(where_, "3:4 sel2", "原版 82N SortAsc@beyond")
        reset()
        runJS("box(3, 5, 4, 9); Editor.SortAsc();")
        let r = undoRedo()
        XCTAssertEqual(r?.undo, "4:2 nosel", "原版 SortAsc@beyond.undo")
        XCTAssertEqual(r?.redo, "3:4 nosel")
    }

    func testIndentEmptyTopBoxKeepsCaretBeyond() {
        runJS("box(4, 1, 6, 4); Editor.IndentTab();")
        XCTAssertEqual(where_, "4:2 sel2", "原版 82N IndentTab@emptyTop：空行の行末より右")
    }

    func testFreeCursorProbeAfterSortBeyond() {
        freeCursor()
        runJS("box(3, 5, 4, 9); Editor.SortAsc();")
        XCTAssertEqual(probe(), "12  |", "原版 82F SortAsc@beyond.probe")
    }

    // MARK: - 7：やり直したときのキャレット

    func testRedoCaretIsTopLeft() {
        let cases: [(String, String, String)] = [
            ("box(1, 2, 3, 3); Editor.ToUpper();", "3:2 nosel", "1:2 nosel"),
            ("box(1, 4, 6, 6); Editor.LTrim();", "6:4 nosel", "1:4 nosel"),
            ("box(1, 2, 3, 3); Editor.SetClipboard(1, 'B1\\r\\nB2'); Editor.Paste();", "3:3 nosel", "1:2 nosel"),
            ("box(1, 2, 3, 3); Editor.InsBoxText('B1\\r\\nB2\\r\\nB3');", "3:3 nosel", "1:2 nosel"),
            ("box(1, 2, 3, 3); Editor.SortDesc();", "3:3 nosel", "1:1 nosel"),
            ("box(5, 3, 8, 6); Editor.Delete();", "8:5 nosel", "5:3 nosel"),
            ("box(4, 1, 6, 4); Editor.Delete();", "6:4 nosel", "4:1 nosel"),
            ("box(1, 6, 3, 10); Editor.Cut();", "3:4 nosel", "1:6 nosel"),
            ("box(3, 5, 4, 9); Editor.SetClipboard(1, 'B1\\r\\nB2'); Editor.Paste();", "3:3 nosel", "3:5 nosel"),
        ]
        for (script, undo, redo) in cases {
            reset()
            runJS(script)
            let r = undoRedo()
            XCTAssertEqual(r?.undo, undo, "原版 82N \(script) undo")
            XCTAssertEqual(r?.redo, redo, "原版 82N \(script) redo")
        }
    }

    // MARK: - 8：行末より右の矩形での改行

    func testNewlineInBeyondBoxPads() {
        reset()
        runJS("box(3, 5, 4, 9); Editor.Char(13);")
        XCTAssertEqual(view.document.text, "abc\tdef\r\nあいうえお\r\n12  \r\n\r\n\r\n\tTAB  x \r\nABCDEFGHIJ\r\nｱｲｳ全角z\r\nlast",
                       "原版 82N charCR@beyond：空白で埋めてから改行")
        XCTAssertEqual(where_, "4:1 nosel")
        let r = undoRedo()
        XCTAssertEqual(r?.undo, "3:3 nosel", "原版 charCR@beyond.undo")
        XCTAssertEqual(r?.redo, "4:1 nosel")
    }
}
