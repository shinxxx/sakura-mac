// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge
import XCTest

/// 第 91 步：第 90 步の差異表（macos/docs/phase5-step90.md）の「要修」6 組（レイアウトを変えた後のキャレット・選択・表示の先頭、
/// ChangeWrapColumn の戻り値、CancelMode の後の上下移動）のテスト。TSV モードの折り返し（番号 8）は核心库の MacEditTest.TsvModeNarrowWrapDoesNotHang。
/// 期待値は原版 v2.4.3 の出力（macos/tools/compare90/windows-reference/ の WindowsCompare90L）。選択の桁は半角の桁（原版の出力を換算）。
final class Step91Tests: XCTestCase {
    private var window: NSWindow!
    private var view: EditorTextView!
    private var tempDir: URL!
    private var savedFreeCursor: String?

    /// 対照の宏と同じ文書（WindowsCompare90L.js の BASE）
    private static let base = ["0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJ",
                               "日本語の長い行です。折り返しの位置が変わるとキャレットの位置も変わります。",
                               "\tTAB\t\tの行\tx", "", "short", "a\tb\tc\td\te\tf\tg\th\ti\tj\tk\tl",
                               "last line without eol 0123456789012345678901234567890"].joined(separator: "\r\n")

    /// 対照の宏の at・goLayout・base・開始状態（WindowsCompare90L.js と同じ）
    private static let prelude = """
        var U = Editor.GetDefaultCharLength();
        function at(line, col) { Editor.CancelMode(); Editor.MoveCursor(line, col, 0); }
        function goLayout(line, col) { Editor.CancelMode(); Editor.MoveCursorLayout(line, 1, 0); Editor.BeginBoxSelect(); Editor.MoveCursorLayout(line, 1 + (col - 1) * U, 0); }
        function setText(text) { Editor.CancelMode(); Editor.SelectAll(); Editor.Delete(); if (text != "") Editor.InsText(text); Editor.GoFileTop(); Editor.CancelMode(); }
        function base() { Editor.CancelMode(); Editor.ChangeType(2); setText(BASE); Editor.TextWrapMethod(1); Editor.ChangeWrapColumn(20); Editor.ChangeTabWidth(4); Editor.GoFileTop(); }
        function tabMid() { Editor.CancelMode(); Editor.MoveCursorLayout(8, 1 + 2 * U, 0); }
        function sel(l1, c1, l2, c2) { at(l1, c1); Editor.MoveCursor(l2, c2, 1); }
        function lock(l1, c1, l2, c2) { at(l1, c1); Editor.BeginSelect(); if (l1 != l2 || c1 != c2) Editor.MoveCursor(l2, c2, 1); }
        function box(l1, c1, l2, c2) { goLayout(l1, c1); Editor.BeginBoxSelect(); Editor.MoveCursorLayout(l2, 1 + (c2 - 1) * U, 2); }
        function beyond() { goLayout(10, 15); }
        function caret() { return Editor.ExpandParameter("$y") + ":" + Editor.ExpandParameter("$x"); }
        function col(c) { var x = c - 1; var r = x % U; return (Math.floor(x / U) + 1) + (r ? "+" + r : ""); }
        function selState() {
            var t = Editor.IsTextSelected();
            if (t == 0) return "nosel";
            return "sel" + t + "(" + Editor.GetSelectLineFrom() + ":" + col(Editor.GetSelectColmFrom()) + "-" + Editor.GetSelectLineTo() + ":" + col(Editor.GetSelectColmTo()) + ")";
        }
        function state() { return caret() + " " + selState(); }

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
        view.pasteboard = NSPasteboard(name: NSPasteboard.Name("jp.sakura-editor.step91-tests.\(UUID().uuidString)"))
        scrollView.documentView = view
        window.contentView = scrollView
        window.makeFirstResponder(view)
        view.contentDidChange()
        MacroHost.showError = { XCTFail("\($0) \($1)") }
        tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("Step91Tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        XCTAssertTrue(runJS("base();"))
    }

    override func tearDown() {
        _ = EditorCore.setCommonSetting(savedFreeCursor ?? "0", section: "Common", key: "bIsFreeCursorMode")
        view?.pasteboard.releaseGlobally()
        try? FileManager.default.removeItem(at: tempDir)
        window.close()
        window = nil
        view = nil
    }

    @discardableResult
    private func runJS(_ source: String, file: StaticString = #filePath, line: UInt = #line) -> Bool {
        let base = Self.base.replacingOccurrences(of: "\r", with: "\\r").replacingOccurrences(of: "\n", with: "\\n")
            .replacingOccurrences(of: "\t", with: "\\t")
        let ok = JSMacroRunner(view: view, source: "var BASE = \"\(base)\";\n" + Self.prelude + source,
                               path: tempDir.appendingPathComponent("t.js").path).run()
        XCTAssertTrue(ok, source, file: file, line: line)
        return ok
    }

    /// 式の値（クリップボード経由）
    private func eval(_ expression: String, file: StaticString = #filePath, line: UInt = #line) -> String {
        runJS("Editor.SetClipboard(0, String(\(expression)));", file: file, line: line)
        return view.pasteboard.string(forType: .string) ?? ""
    }

    /// js を実行して $y:$x と選択
    private func run(_ js: String, file: StaticString = #filePath, line: UInt = #line) -> String {
        runJS(js, file: file, line: line)
        return eval("state()", file: file, line: line)
    }

    // MARK: - 1：キャレットが文字の境目にない（TAB の途中・行末より右）ときにレイアウトを変える

    func testTabMiddleCaretStaysInSameLogicalLine() {
        XCTAssertEqual(run("base(); tabMid();"), "3:1 nosel")
        XCTAssertEqual(run("Editor.ChangeWrapColumn(10);"), "3:1 nosel", "原版 wrap10@tabMid：同じ論理行の TAB の前")
        XCTAssertEqual(run("Editor.Down();"), "3:6 nosel", "原版 wrap10@tabMid.down")
        XCTAssertEqual(run("Editor.Right();"), "3:7 nosel", "原版 wrap10@tabMid.right")
        XCTAssertEqual(run("base(); tabMid(); Editor.ChangeWrapColumn(40);"), "3:1 nosel", "原版 wrap40@tabMid")
        XCTAssertEqual(run("Editor.Down();"), "4:1 nosel", "原版 wrap40@tabMid.down")
        XCTAssertEqual(run("base(); tabMid(); Editor.ChangeType(1);"), "3:1 nosel", "原版 type@tabMid")
        XCTAssertEqual(run("base(); tabMid(); Editor.ChangeWrapColumn(10); Editor.InsText('Z');"), "3:2 nosel")
        XCTAssertEqual(eval("Editor.GetLineStr(3)"), "Z\tTAB\t\tの行\tx\r\n", "原版 wrap10@tabMid.ins：入力も同じ論理行")
    }

    func testBeyondLineEndCaretStaysInSameLogicalLine() {
        XCTAssertEqual(run("base(); beyond();"), "4:2 nosel")
        XCTAssertEqual(run("Editor.TextWrapMethod(0);"), "4:2 nosel", "原版 noWrap@beyond：空行の行末より右のまま")
        XCTAssertEqual(run("Editor.Down();"), "5:6 nosel", "原版 noWrap@beyond.down")
        XCTAssertEqual(run("base(); beyond(); Editor.ChangeTabWidth(2);"), "4:2 nosel", "原版 tab2@beyond")
        XCTAssertEqual(run("Editor.Down();"), "5:6 nosel", "原版 tab2@beyond.down")
    }

    // MARK: - 2：矩形選択中にレイアウトを変える

    func testBoxSelectionCornersFollowLogicalPositions() {
        XCTAssertEqual(run("base(); box(1, 3, 4, 8);"), "2:4 sel2(1:3-4:8)")
        XCTAssertEqual(run("Editor.ChangeWrapColumn(10);"), "2:4 sel2(1:3-6:8)", "原版 wrap10@box：2 つの角とも論理の位置で戻す")
        XCTAssertEqual(run("Editor.Down();"), "2:9 sel2(1:3-7:7)", "原版 wrap10@box.down")
    }

    func testBoxSelectionKeptWithoutWrapAndTypeChange() {
        XCTAssertEqual(run("base(); box(1, 3, 4, 8); Editor.TextWrapMethod(0);"), "2:4 sel2(1:3-2:8)", "原版 noWrap@box：矩形は残る")
        XCTAssertEqual(run("Editor.Down();"), "3:5 sel2(1:3-3:8)", "原版 noWrap@box.down")
        XCTAssertEqual(run("base(); box(1, 3, 4, 8); Editor.ChangeType(1);"), "2:4 sel2(1:3-2:8)", "原版 type@box")
        XCTAssertEqual(run("Editor.Down();"), "3:5 sel2(1:3-3:8)", "原版 type@box.down")
    }

    // MARK: - 3：タイプの変更で選択・選択のロックが残る

    func testTypeChangeKeepsSelection() {
        XCTAssertEqual(run("base(); sel(1, 5, 2, 12); Editor.ChangeType(1);"), "2:12 sel1(1:5-2:23)", "原版 type@sel")
        XCTAssertEqual(run("base(); sel(2, 12, 1, 5); Editor.ChangeType(1);"), "1:5 sel1(1:5-2:23)", "原版 type@selRev")
        XCTAssertEqual(run("base(); sel(1, 5, 2, 12); Editor.ChangeType(1); Editor.InsText('Z');"), "1:6 nosel")
        XCTAssertEqual(eval("Editor.GetLineStr(1)"), "0123Zり返しの位置が変わるとキャレットの位置も変わります。\r\n", "原版 type@sel.ins：選択を置き換える")
    }

    func testTypeChangeKeepsSelectionLock() {
        XCTAssertEqual(run("base(); lock(1, 3, 1, 30); Editor.ChangeType(1);"), "1:30 sel1(1:3-1:30)", "原版 type@lock")
        XCTAssertEqual(run("Editor.Down();"), "2:15 sel1(1:3-2:29)", "原版 type@lock.down：ロックは続く")
        XCTAssertEqual(run("Editor.Right();"), "2:16 sel1(1:3-2:31)", "原版 type@lock.right")
        XCTAssertEqual(run("base(); lock(2, 5, 2, 5); Editor.ChangeType(1);"), "2:5 sel1(2:9-2:9)", "原版 type@lockEmpty")
        XCTAssertEqual(run("Editor.Down();"), "3:6 sel1(2:9-3:9)", "原版 type@lockEmpty.down")
    }

    /// 代码审查：すべて選択（キャレットは動かさない）の後にレイアウトを変えても文書全体の選択のまま（原版 m_sSelect の 2 点を戻す）
    func testSelectAllKeptAcrossLayoutChange() {
        runJS("base(); at(2, 5);")
        view.selectAll(nil)
        let end = view.document.endPosition
        func selected() -> [Int] {
            guard let s = view.selection else { return [] }
            return [s.from.line, s.from.column, s.to.line, s.to.column]
        }
        let all = [0, 0, end.line, end.column]
        XCTAssertEqual(selected(), all)
        view.wrapNone(nil)
        XCTAssertEqual(selected(), all, "折り返さない")
        view.wrapSettingWidth(nil)
        XCTAssertEqual(selected(), all, "指定桁で折り返す")
    }

    // MARK: - 4：表示の先頭の行

    func testViewTopFollowsLogicalPositionOfTopLine() {
        let longText = (1...60).map { String(format: "line%02d abcdefghijklmnopqrstuvwxyz0123456789", $0) }.joined(separator: "\\r\\n")
        let setup = "Editor.ChangeType(2); setText('\(longText)'); Editor.TextWrapMethod(1); Editor.ChangeWrapColumn(20); at(30, 25);"
        XCTAssertEqual(eval("(function () { \(setup) Editor.SetViewTop(50); Editor.ChangeWrapColumn(10); return Editor.GetViewTop() + ' ' + state(); })()"),
                       "84 30:25 nosel", "原版 viewTop.wrap10@50：キャレットへはスクロールしない")
        XCTAssertEqual(eval("(function () { \(setup) Editor.SetViewTop(100); Editor.TextWrapMethod(0); return Editor.GetViewTop() + ' ' + state(); })()"),
                       "34 30:25 nosel", "原版 viewTop.noWrap@100")
        XCTAssertEqual(eval("(function () { \(setup) Editor.SetViewTop(61); Editor.ChangeTabWidth(8); return Editor.GetViewTop() + ' ' + state(); })()"),
                       "61 30:25 nosel", "原版 viewTop.tab8@61：レイアウトが同じなら動かない")
    }

    // MARK: - 5：ChangeWrapColumn の戻り値

    func testChangeWrapColumnReturnsMaxAfterNoWrap() {
        XCTAssertEqual(eval("(function () { base(); Editor.TextWrapMethod(0); return Editor.ChangeWrapColumn(0); })()"), "10240", "原版 seq.afterNoWrap")
        XCTAssertEqual(eval("(function () { base(); Editor.ChangeType(1); var w = Editor.ChangeWrapColumn(0); var t = Editor.ChangeTabWidth(0); Editor.ChangeType(2); return w + ',' + t + ',' + Editor.ChangeWrapColumn(0) + ',' + Editor.ChangeTabWidth(0); })()"),
                       "10240,4,10240,4", "原版 seq.afterType")
    }

    // MARK: - 6：選択を CancelMode でやめると上下の移動で保つ横位置は今の位置

    func testCancelModeWithSelectionResetsKeptColumn() {
        XCTAssertEqual(run("Editor.TextWrapMethod(0); setText('abcdefghij\\r\\nab\\r\\nabcdefghij'); at(1, 9); Editor.Down();"), "2:3 nosel")
        XCTAssertEqual(run("Editor.Down();"), "3:9 nosel", "選択がなければ覚えている桁")
        XCTAssertEqual(run("at(1, 9); Editor.Down(); Editor.BeginSelect(); Editor.CancelMode(); Editor.Down();"), "3:3 nosel",
                       "原版 cancelKeepsColumn：BeginSelect の幅 0 の選択も CancelMode で今の桁")
    }
}
