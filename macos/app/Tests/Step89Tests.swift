// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge
import XCTest

/// 第 89 步：第 88 步の差異表（macos/docs/phase5-step88.md）の 6 組（検索の開始位置・選択のロック・ジャンプ・移動履歴）のテスト。
/// 期待値は原版 v2.4.3 の出力（macos/tools/compare88/windows-reference/ の WindowsCompare88S）。選択の桁は半角の桁（原版の出力を換算）。
/// 1 幅 0 の一致の次の検索、2 選択のロック中の検索、3 ロック中・矩形のジャンプ、4 行末より右からの検索、5 移動履歴の位置、6 \n の最後の一致
final class Step89Tests: XCTestCase {
    private var window: NSWindow!
    private var view: EditorTextView!
    private var tempDir: URL!
    private var savedFreeCursor: String?

    /// 対照の宏と同じ文書（WindowsCompare88S.js の BASE）
    private static let base = "abc abc ABC\r\n\tabc あいう abc\r\n\r\nxabcx abc_abc\r\nｱｲｳ abc ＡＢＣ abcabc\r\naaaa abc\r\nlast abc"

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
        var K = 0x1000 | 0x800;
        function lock(l1, c1, l2, c2) { at(l1, c1); Editor.BeginSelect(); if (l1 != l2 || c1 != c2) Editor.MoveCursor(l2, c2, 1); }
        function state() { return caret() + " " + selState(); }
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
        view.pasteboard = NSPasteboard(name: NSPasteboard.Name("jp.sakura-editor.step89-tests.\(UUID().uuidString)"))
        scrollView.documentView = view
        window.contentView = scrollView
        window.makeFirstResponder(view)
        view.contentDidChange()
        MacroHost.showError = { XCTFail("\($0) \($1)") }
        tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("Step89Tests-\(UUID().uuidString)")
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


    /// 1 回の命令を実行して $y:$x と選択
    private func run(_ js: String, file: StaticString = #filePath, line: UInt = #line) -> String {
        runJS(js, file: file, line: line)
        return where_
    }

    // MARK: - 1：幅 0 の一致（原版 b0Match「無限マッチ対策」）

    func testZeroWidthHeadAdvancesLineByLine() {
        XCTAssertEqual(run("setBase(); at(1, 1); Editor.SearchNext('^', 4 | K);"), "1:1 sel1(1:1-1:1)")
        XCTAssertEqual(run("Editor.SearchNext('^', 4 | K);"), "2:1 sel1(2:1-2:1)", "原版 repeat.next.reHead：次の行頭へ進む")
        XCTAssertEqual(run("Editor.SearchNext('^', 4 | K);"), "3:1 sel1(3:1-3:1)")
    }

    func testZeroWidthStarAdvancesCharByChar() {
        XCTAssertEqual(run("setBase(); at(1, 1); Editor.SearchNext('x*', 4 | K);"), "1:1 sel1(1:1-1:1)")
        XCTAssertEqual(run("Editor.SearchNext('x*', 4 | K);"), "1:2 sel1(1:2-1:2)", "原版 repeat.next.reZero：1 文字ずつ右へ")
        XCTAssertEqual(run("Editor.SearchNext('x*', 4 | K);"), "1:3 sel1(1:3-1:3)")
    }

    func testEmptyLineMatchThenNotFound() {
        XCTAssertEqual(run("setBase(); at(1, 1); Editor.SearchNext('^$', 4 | K);"), "3:1 sel1(3:1-3:1)")
        XCTAssertEqual(run("Editor.SearchNext('^$', 4 | K);"), "3:1 nosel", "原版 SearchNext.reEmpty@top.2：見つからない（選択は解除）")
        XCTAssertEqual(run("Editor.SearchNext('^$', 4 | K);"), "3:1 sel1(3:1-3:1)", "原版 repeat.next.reEmpty：交互")
    }

    func testZeroWidthAfterNormalSearchWithoutBackupFlag() {
        // 0x1000 なし（検索条件を戻さない）でも同じ
        XCTAssertEqual(run("setBase(); at(1, 1); Editor.SearchNext('^', 4 | 0x800); Editor.SearchNext('^', 4 | 0x800);"), "2:1 sel1(2:1-2:1)")
    }

    // MARK: - 2：選択のロック中の検索

    func testLockForwardExtendsSelection() {
        XCTAssertEqual(run("setBase(); lock(1, 2, 1, 3); Editor.SearchNext('abc', K);"), "1:5 sel1(1:2-1:8)", "原版 SearchNext.plain@lockFwd")
        XCTAssertEqual(run("Editor.SearchNext('abc', K);"), "1:9 sel1(1:2-1:12)", "原版 SearchNext.plain@lockFwd.2")
        XCTAssertEqual(run("Editor.Right();"), "1:10 sel1(1:2-1:10)", "原版 SearchNext.plain@lockFwd.right：ロックは続く")
    }

    func testLockForwardFromBackwardSelection() {
        XCTAssertEqual(run("setBase(); lock(4, 4, 4, 2); Editor.SearchNext('abc', K);"), "4:7 sel1(4:4-4:10)", "原版 SearchNext.plain@lockBack")
        XCTAssertEqual(run("Editor.SearchNext('abc', K);"), "4:11 sel1(4:4-4:14)")
        XCTAssertEqual(run("Editor.Right();"), "4:12 sel1(4:4-4:12)")
    }

    func testLockPrevExtendsSelectionBackward() {
        XCTAssertEqual(run("setBase(); lock(4, 4, 4, 2); Editor.SearchPrev('abc', K);"), "2:10 sel1(2:16-4:4)", "原版 SearchPrev.plain@lockBack")
        XCTAssertEqual(run("Editor.SearchPrev('abc', K);"), "2:2 sel1(2:5-4:4)")
        XCTAssertEqual(run("Editor.Right();"), "2:3 sel1(2:6-4:4)")
    }

    func testLockEmptySelection() {
        XCTAssertEqual(run("setBase(); lock(2, 3, 2, 3); Editor.SearchNext('abc', K);"), "2:10 sel1(2:6-2:19)", "原版 SearchNext.plain@lockEmpty")
        XCTAssertEqual(run("setBase(); lock(2, 3, 2, 3); Editor.SearchPrev('abc', K);"), "2:2 sel1(2:5-2:6)", "原版 SearchPrev.plain@lockEmpty")
    }

    func testLockNotFoundKeepsSelection() {
        XCTAssertEqual(run("setBase(); lock(1, 2, 1, 3); Editor.SearchNext('zzz', K);"), "1:3 sel1(1:2-1:3)", "原版 SearchNext.none@lockFwd")
        XCTAssertEqual(run("Editor.Right();"), "1:4 sel1(1:2-1:4)")
        XCTAssertEqual(run("setBase(); lock(4, 4, 4, 2); Editor.SearchNext('zzz', K);"), "4:2 sel1(4:2-4:2)", "原版 SearchNext.none@lockBack")
        XCTAssertEqual(run("Editor.Right();"), "4:3 sel1(4:3-4:4)")
        XCTAssertEqual(run("setBase(); lock(4, 4, 4, 2); Editor.SearchPrev('zzz', K);"), "4:2 sel1(4:2-4:4)", "原版 SearchPrev.none@lockBack")
    }

    func testLockZeroWidthBackToAnchorClearsSelection() {
        XCTAssertEqual(run("setBase(); lock(4, 4, 4, 2); Editor.SearchNext('x*', 4 | K);"), "4:3 sel1(4:3-4:4)", "原版 SearchNext.reZero@lockBack")
        XCTAssertEqual(run("Editor.SearchNext('x*', 4 | K);"), "4:4 nosel", "原版 SearchNext.reZero@lockBack.2：起点に戻ったので選択なし")
        XCTAssertEqual(run("Editor.Right();"), "4:5 sel1(4:4-4:5)")
    }

    func testLockClearedThenSearchKeepsLock() {
        XCTAssertEqual(run("setBase(); lock(1, 2, 1, 3); Editor.SearchPrev('x*', 4 | K);"), "1:2 nosel", "原版 SearchPrev.reZero@lockFwd：起点に戻った")
        XCTAssertEqual(run("Editor.SearchPrev('x*', 4 | K);"), "1:1 sel1(1:1-1:1)")
        XCTAssertEqual(run("Editor.Right();"), "1:2 sel1(1:1-1:2)", "原版 SearchPrev.reZero@lockFwd.right：ロックは続く")
    }

    func testLockMatchEndingAfterNewline() {
        XCTAssertEqual(run("setBase(); lock(1, 2, 1, 3); Editor.SearchNext('c\\r\\n', 4 | K);"), "1:11 sel1(1:2-1:12+1)",
                       "原版 SearchNext.reCross@lockFwd：選択の終わりは同じ行の改行の後")
        XCTAssertEqual(run("Editor.SearchNext('c\\r\\n', 4 | K);"), "2:12 sel1(1:2-2:19+1)")
    }

    func testLockHeadRegexAndWrap() {
        XCTAssertEqual(run("setBase(); lock(1, 2, 1, 3); Editor.SearchNext('^', 4 | K);"), "2:1 sel1(1:2-2:1)", "原版 SearchNext.reHead@lockFwd")
        XCTAssertEqual(run("Editor.SearchNext('^', 4 | K);"), "2:1 sel1(1:2-2:1)")
        XCTAssertEqual(run("setBase(); lock(1, 2, 1, 3); Editor.SearchPrev('abc', K | 0x20); Editor.SearchPrev('abc', K | 0x20);"),
                       "7:6 sel1(1:2-7:6)", "原版 wrap.SearchPrev.plain@lockFwd.2")
    }

    func testSearchStartPosAfterLock() {
        XCTAssertEqual(run("setBase(); lock(4, 4, 4, 2); Editor.SearchNext('abc', K); Editor.SearchStartPos();"), "4:7 sel1(4:4-4:10)")
    }

    // MARK: - 3：ジャンプ

    private static let jumpText = "line1\\r\\nabcdefghijklmnopqrstuvwxyz\\r\\nline3\\r\\nあいうえおかきくけこさしすせそ\\r\\nline5\\r\\n\\r\\nline7\\r\\n0123456789012345678901234567890\\r\\nline9\\r\\nlast"

    private func setJumpText() {
        runJS("Editor.SelectAll(); Editor.Delete(); Editor.InsText('\(Self.jumpText)'); Editor.GoFileTop(); Editor.CancelMode();"
              + " Editor.TextWrapMethod(1); Editor.ChangeWrapColumn(10);")
    }

    func testJumpExtendsLockedSelection() {
        setJumpText()
        XCTAssertEqual(run("lock(1, 2, 1, 4); Editor.Jump(3, 1);"), "3:1 sel1(1:2-5:1)", "原版 Jump(3,1)@lock")
        XCTAssertEqual(run("lock(1, 2, 1, 4); Editor.Jump(3, 0);"), "2:11 sel1(1:2-3:1)", "原版 Jump(3,0)@lock")
        XCTAssertEqual(run("lock(1, 2, 1, 4); Editor.Jump(-1, 1);"), "1:1 sel1(1:1-1:2)", "原版 Jump(-1,1)@lock")
        XCTAssertEqual(run("at(1, 2); Editor.MoveCursor(1, 4, 1); Editor.Jump(3, 1);"), "3:1 nosel", "ロックなしの選択は解除（原版 Jump(3,1)@sel）")
    }

    func testJumpExtendsBoxSelection() {
        setJumpText()
        XCTAssertEqual(run("box(1, 2, 3, 4); Editor.Jump(3, 1);"), "3:1 sel2(1:2-5:1)", "原版 Jump(3,1)@box")
        XCTAssertEqual(run("box(1, 2, 3, 4); Editor.Jump(-1, 0);"), "1:1 sel2(1:1-1:2)", "原版 Jump(-1,0)@box")
    }

    // MARK: - 4：行末より右から

    func testSearchFromBeyondLineEnd() {
        XCTAssertEqual(run("setBase(); goLayout(1, 20); Editor.SearchNext('$', 4 | K);"), "2:13 sel1(2:19-2:19)", "原版 SearchNext.reTail@beyond：この行の $ は探さない")
        XCTAssertEqual(run("Editor.SearchNext('$', 4 | K);"), "3:1 sel1(3:1-3:1)")
        XCTAssertEqual(run("setBase(); goLayout(1, 20); Editor.SearchNext('x*', 4 | K);"), "2:1 sel1(2:1-2:1)", "原版 SearchNext.reZero@beyond")
        XCTAssertEqual(run("setBase(); goLayout(1, 20); Editor.SearchPrev('$', 4 | K);"), "1:12 sel1(1:12-1:12)", "原版 SearchPrev.reTail@beyond")
        XCTAssertEqual(run("setBase(); goLayout(1, 20); Editor.SearchPrev('\\\\b', 4 | K);"), "1:12 sel1(1:12-1:12)", "原版 SearchPrev.reB@beyond")
    }

    func testNotFoundFromBeyondLineEndKeepsCaret() {
        XCTAssertEqual(run("setBase(); goLayout(1, 20); Editor.SearchNext('zzz', K);"), "1:13 nosel", "原版 SearchNext.none@beyond")
        XCTAssertEqual(run("setBase(); goLayout(1, 20); Editor.SearchPrev('zzz', K);"), "1:13 nosel", "原版 SearchPrev.none@beyond")
        XCTAssertEqual(run("setBase(); goLayout(1, 20); Editor.SearchPrev('abc', 1 | K);"), "1:13 nosel", "原版 SearchPrev.word@beyond：見つからない")
    }

    // MARK: - 5：移動履歴

    func testHistoryRecordsSelectionEnd() {
        runJS("""
            setBase(); at(1, 1); Editor.MoveHistSet(); Editor.SearchNext('abc', K); Editor.SearchNext('abc', K);
            Editor.Jump(6, 1); Editor.SearchNext('abc', K); Editor.SearchPrev('x', K);
            var a = []; for (var i = 0; i < 6; i++) { Editor.MoveHistPrev(); a.push(state()); }
            Editor.SetClipboard(0, a.join(' | '));
            """)
        XCTAssertEqual(clipboard, "6:6 nosel | 6:1 nosel | 1:5 nosel | 1:4 nosel | 1:1 nosel | 1:1 nosel",
                       "原版 hist.prev：選択があるときは選択の終わり（1:4）を積む")
    }

    // MARK: - 6：\n の最後の一致

    func testNewlineRegexStopsAfterLastMatch() {
        XCTAssertEqual(run("setBase(); at(6, 1); Editor.SearchNext('\\\\n', 4 | K);"), "6:9 sel1(6:9-6:9+1)")
        XCTAssertEqual(run("Editor.SearchNext('\\\\n', 4 | K);"), "6:10 nosel", "原版 repeat.next.reNl")
        XCTAssertEqual(run("Editor.SearchNext('\\\\n', 4 | K);"), "6:10 nosel", "原版 repeat.next.reNl：改行の後ろから探すので見つからない")
    }
}
