// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge
import XCTest

/// 第 97 步：第 96 步の差異表（macos/docs/phase5-step96.md）の 4 組のテスト。
/// 期待値は原版 v2.4.3 の出力（macos/tools/compare96/windows-reference/macros/WindowsCompare96L・WindowsCompare96V）。
/// 選択の桁は半角の桁（原版の出力を換算）。画面は原版の CI と同じ 27 行。
/// 1 矩形選択のロック中のブックマーク次/前・対括弧・移動履歴（矩形を広げる）、2 CurLineTop・CurLineCenter（最後のページより先まで）、
/// 3 ホイールのコマンドの zDelta（行数の計算と持ち越し）、4 SetDrawSwitch(0) の間の Up2・Down2（スクロールしない）
final class Step97Tests: XCTestCase {
    private var window: NSWindow!
    private var view: EditorTextView!
    private var tempDir: URL!

    /// 対照の宏（WindowsCompare96L.js・WindowsCompare96V.js）と同じ見本と関数
    private static let prelude = """
        var U = Editor.GetDefaultCharLength();
        function setText(text) {
            Editor.CancelMode();
            if (!Editor.IsInsMode()) Editor.ChgmodINS();
            Editor.SelectAll(); Editor.Delete();
            if (text != "") Editor.InsText(text);
            Editor.GoFileTop(); Editor.CancelMode();
        }
        function at(line, col) { Editor.CancelMode(); Editor.MoveCursor(line, col, 0); }
        function caret() { return Editor.ExpandParameter("$y") + ":" + Editor.ExpandParameter("$x"); }
        function col(c) { var x = c - 1; var r = x % U; return (Math.floor(x / U) + 1) + (r ? "+" + r : ""); }
        function sel() {
            var t = Editor.IsTextSelected();
            if (t == 0) return "nosel";
            return "sel" + t + "(" + Editor.GetSelectLineFrom() + ":" + col(Editor.GetSelectColmFrom()) + "-" + Editor.GetSelectLineTo() + ":" + col(Editor.GetSelectColmTo()) + ")";
        }
        function state() { return caret() + " " + sel(); }
        function view() { return "top=" + Editor.GetViewTop() + " " + caret(); }
        // 96L：20 行。3 行目の { と 5 行目の } が対。ブックマークは 8・14 行目
        var LINES = [];
        for (var i = 1; i <= 20; i++) LINES.push("line" + (i < 10 ? "0" : "") + i + " text abcdef");
        LINES[0] = "line01 (alpha [beta] gamma)";
        LINES[2] = "line03 {brace open";
        LINES[4] = "line05 } brace close";
        function loadL() {
            setText(LINES.join("\\r\\n"));
            Editor.BookmarkReset();
            at(8, 1); Editor.BookmarkSet();
            at(14, 1); Editor.BookmarkSet();
            at(1, 1);
        }
        function box(l, c) { at(l - 1, c - 1); Editor.BeginBoxSelect(); Editor.Down(); Editor.Right(); }
        function box0(l, c) { at(l, c); Editor.BeginBoxSelect(); }
        function lockRun(start, l, c, f) {
            Editor.CancelMode(); start(l, c);
            var before = state(); f(); var a = state(); Editor.Down(); var b = state(); Editor.CancelMode();
            return before + " -> " + a + " | down " + b;
        }
        // 96V：200 行（51 行目は長くて折り返す）
        var a = [];
        for (var i = 1; i <= 200; i++) a.push("line" + (i < 10 ? "00" : i < 100 ? "0" : "") + i + " abcdefghijklmnopqrstuvwxyz");
        a[49] = "s50";
        a[50] = "line051 " + new Array(30).join("long ");
        var LONG = a.join("\\r\\n");
        function resetWheel() { Editor.WheelLeft(120); }
        function loadV(top, line, col) {
            if (Editor.GetLineCount(0) != 200) setText(LONG);
            at(line, col);
            Editor.SetViewTop(top);
            resetWheel();
        }
        function wheel(top, line, f) { loadV(top, line, 3); var b = view(); f(); return b + " -> " + view() + " " + sel(); }

        """

    override func setUpWithError() throws {
        _ = TestCore.home
        _ = NSApplication.shared
        let document = try XCTUnwrap(EditorDocument())
        window = NSWindow(contentRect: NSRect(x: 200, y: 100, width: 700, height: 500), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        view = EditorTextView(document: document)
        view.pasteboard = NSPasteboard(name: NSPasteboard.Name("jp.sakura-editor.step97-tests.\(UUID().uuidString)"))
        // App と同じペインのスクロールビュー（ルーラーつき。最後のページより先までのスクロールはルーラーの分の高さも見る）
        let scrollView = EditorWindowController.makePaneScrollView(view)
        scrollView.frame = NSRect(x: 0, y: 0, width: 700, height: 500)
        scrollView.autoresizingMask = [.width, .height]
        window.contentView = scrollView
        window.makeFirstResponder(view)
        view.contentDidChange()
        // 原版の CI と同じ 27 行の画面（ページの量を同じにする。Step64DumpTests と同じやり方）
        for _ in 0..<3 where view.viewRowCount != 27 {
            var frame = window.frame
            frame.size.height += CGFloat(27 - view.viewRowCount) * view.lineHeight
            window.setFrame(frame, display: true)
            window.contentView?.layoutSubtreeIfNeeded()
            view.contentDidChange()
        }
        XCTAssertEqual(view.viewRowCount, 27)
        EditorTextView.messageHandler = { _ in }
        MacroHost.showError = { XCTFail("\($0) \($1)") }
        tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("Step97Tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        XCTAssertTrue(runJS("Editor.ChangeType(2); Editor.ChangeTabWidth(4); Editor.ChangeWrapColumn(120);"))
    }

    override func tearDown() {
        EditorTextView.messageHandler = nil
        view?.pasteboard.releaseGlobally()
        try? FileManager.default.removeItem(at: tempDir)
        window.close()
        window = nil
        view = nil
    }

    @discardableResult
    private func runJS(_ source: String, file: StaticString = #filePath, line: UInt = #line) -> Bool {
        let ok = JSMacroRunner(view: view, source: Self.prelude + source, path: tempDir.appendingPathComponent("t.js").path).run()
        XCTAssertTrue(ok, source, file: file, line: line)
        return ok
    }

    /// 式の値（クリップボード経由）。対照の宏と同じく描画を止めて（SetDrawSwitch(0)）実行する
    private func eval(_ js: String, file: StaticString = #filePath, line: UInt = #line) -> String {
        runJS("Editor.SetDrawSwitch(0); var v = (function () { \(js) })(); Editor.SetClipboard(0, String(v));", file: file, line: line)
        return view.pasteboard.string(forType: .string) ?? ""
    }

    // MARK: - 1：矩形選択のロック中の移動（原版 MoveCursorSelecting( …, m_bSelectingLock )）

    func testBookmarkNextPrevExtendBox() {
        XCTAssertEqual(eval("loadL(); return lockRun(box, 4, 3, function () { Editor.BookmarkNext(); });"),
                       "4:3 sel2(3:2-4:3) -> 8:1 sel2(3:2-8:1) | down 9:1 sel2(3:2-9:1)", "原版 BookmarkNext.box")
        XCTAssertEqual(eval("loadL(); return lockRun(box0, 4, 3, function () { Editor.BookmarkNext(); });"),
                       "4:3 sel2(4:3-4:3) -> 8:1 sel2(4:3-8:1) | down 9:1 sel2(4:3-9:1)", "原版 BookmarkNext.box0")
        XCTAssertEqual(eval("loadL(); return lockRun(box, 17, 3, function () { Editor.BookmarkPrev(); });"),
                       "17:3 sel2(16:2-17:3) -> 14:1 sel2(14:1-16:2) | down 15:1 sel2(15:1-16:2)", "原版 BookmarkPrev.box")
    }

    func testBracketPairExtendsBox() {
        XCTAssertEqual(eval("loadL(); return lockRun(box, 3, 8, function () { Editor.BracketPair(); });"),
                       "3:8 sel2(2:7-3:8) -> 5:8 sel2(2:7-5:8) | down 6:8 sel2(2:7-6:8)", "原版 BracketPairFwd.box")
        XCTAssertEqual(eval("loadL(); return lockRun(box0, 5, 8, function () { Editor.BracketPair(); });"),
                       "5:8 sel2(5:8-5:8) -> 3:8 sel2(3:8-5:8) | down 4:8 sel2(4:8-5:8)", "原版 BracketPairBack.box0")
        XCTAssertEqual(eval("loadL(); return lockRun(box, 5, 9, function () { Editor.BracketPair(); });"),
                       "5:9 sel2(4:8-5:9) -> 3:8 sel2(3:8-4:8) | down 4:8 nosel", "原版 BracketPairAfter.box")
    }

    func testMoveHistoryExtendsBox() {
        XCTAssertEqual(eval("loadL(); at(17, 2); Editor.MoveHistSet(); return lockRun(box, 4, 3, function () { Editor.MoveHistPrev(); });"),
                       "4:3 sel2(3:2-4:3) -> 17:2 sel2(3:2-17:2) | down 18:2 sel2(3:2-18:2)", "原版 MoveHistPrev.box")
        XCTAssertEqual(eval("""
            loadL(); at(17, 2); Editor.MoveHistSet(); at(9, 4); Editor.MoveHistSet(); Editor.MoveHistPrev(); Editor.MoveHistPrev();
            return lockRun(box0, 4, 3, function () { Editor.MoveHistNext(); });
            """), "4:3 sel2(4:3-4:3) -> 9:4 sel2(4:3-9:4) | down 10:4 sel2(4:3-10:4)", "原版 MoveHistNext.box0")
    }

    /// 普通の選択のロック・ロックなしの選択は今までどおり
    func testLockedAndUnlockedSelectionUnchanged() {
        XCTAssertEqual(eval("loadL(); return lockRun(function (l, c) { at(l - 1, c); Editor.BeginSelect(); Editor.Down(); }, 4, 3, function () { Editor.BookmarkNext(); });"),
                       "4:3 sel1(3:3-4:3) -> 8:1 sel1(3:3-8:1) | down 9:1 sel1(3:3-9:1)")
        XCTAssertEqual(eval("loadL(); return lockRun(function (l, c) { at(l - 1, c); Editor.MoveCursor(l, c, 1); }, 4, 3, function () { Editor.BookmarkNext(); });"),
                       "4:3 sel1(3:3-4:3) -> 8:1 nosel | down 9:1 nosel")
    }

    // MARK: - 2：CurLineTop・CurLineCenter（原版 MoveViewTopLine：上の限りなし）

    func testCurLineTopBeyondLastPage() {
        XCTAssertEqual(eval("loadV(180, 185, 1); var b = view(); Editor.CurLineTop(); return b + ' -> ' + view();"), "top=177 185:1 -> top=186 185:1")
        XCTAssertEqual(eval("loadV(180, 199, 1); var b = view(); Editor.CurLineTop(); return b + ' -> ' + view();"), "top=177 199:1 -> top=200 199:1")
        XCTAssertEqual(eval("loadV(180, 200, 5); var b = view(); Editor.CurLineTop(); return b + ' -> ' + view();"), "top=177 200:5 -> top=201 200:5")
        XCTAssertEqual(eval("loadV(100, 100, 1); Editor.CurLineTop(); return view();"), "top=101 100:1", "文書の中ほどは今までどおり")
    }

    func testCurLineCenterBeyondLastPage() {
        XCTAssertEqual(eval("loadV(180, 199, 1); Editor.CurLineCenter(); return view();"), "top=187 199:1")
        XCTAssertEqual(eval("loadV(180, 200, 5); Editor.CurLineCenter(); return view();"), "top=188 200:5")
        XCTAssertEqual(eval("loadV(180, 185, 1); Editor.CurLineCenter(); return view();"), "top=173 185:1")
        XCTAssertEqual(eval("loadV(180, 199, 1); Editor.CurLineBottom(); return view();"), "top=173 199:1")
    }

    func testCurLineTopShortDocument() {
        XCTAssertEqual(eval("setText('a\\r\\nb\\r\\nc'); at(3, 1); Editor.CurLineTop(); return view();"), "top=3 3:1", "原版 CurLineTop.short")
    }

    /// 最後のページより先から普通のスクロール（ScrollAtV）で戻ると、限りの中になり、伸ばした frame も元に戻る
    func testOverscrollReturnsToLimit() {
        _ = eval("loadV(180, 199, 1); return '';")
        let normalHeight = view.frame.height
        XCTAssertEqual(eval("Editor.CurLineTop(); return view();"), "top=200 199:1")
        XCTAssertEqual(view.overscrollTopRow, 199)
        XCTAssertGreaterThan(view.frame.height, normalHeight)
        XCTAssertEqual(eval("Editor.WheelUp(0); return view();"), "top=177 199:1", "原版 ScrollAtV：限り（レイアウト行数 + 2 − 27）")
        XCTAssertEqual(view.overscrollTopRow, 0)
        XCTAssertEqual(view.topVisibleRow, view.scrollTopLimit)
        XCTAssertEqual(view.frame.height, normalHeight, "frame は元の大きさ")
    }

    // MARK: - 3：ホイールのコマンドの zDelta（原版 OnMOUSEWHEEL2）

    func testWheelDownAmounts() {
        let cases: [(String, String)] = [
            ("Editor.WheelDown(0);", "top=53"), ("Editor.WheelDown(120);", "top=53"), ("Editor.WheelDown(240);", "top=56"),
            ("Editor.WheelDown(360);", "top=59"), ("Editor.WheelDown(40);", "top=51"), ("Editor.WheelDown(60);", "top=51"),
            ("Editor.WheelDown(60); Editor.WheelDown(60);", "top=53"),
            ("Editor.WheelDown(60); Editor.WheelDown(60); Editor.WheelDown(60); Editor.WheelDown(60);", "top=56"),
            ("Editor.WheelDown(30); Editor.WheelDown(30); Editor.WheelDown(30); Editor.WheelDown(30);", "top=53"),
            ("Editor.WheelDown(-120);", "top=53"), ("Editor.WheelDown(1200);", "top=80"), ("Editor.WheelDown(12000);", "top=177"),
        ]
        for (js, top) in cases {
            XCTAssertEqual(eval("return wheel(50, 60, function () { \(js) });"), "top=50 60:3 -> \(top) 60:3 nosel", js)
        }
    }

    func testWheelUpAndDirectionChange() {
        let cases: [(String, String)] = [
            ("Editor.WheelUp(0);", "top=47"), ("Editor.WheelUp(240);", "top=44"), ("Editor.WheelUp(60); Editor.WheelUp(60);", "top=47"),
            ("Editor.WheelUp(-120);", "top=47"), ("Editor.WheelDown(60); Editor.WheelUp(60);", "top=50"),
            ("Editor.WheelDown(60); Editor.WheelUp(60); Editor.WheelDown(60);", "top=51"),
        ]
        for (js, top) in cases {
            XCTAssertEqual(eval("return wheel(50, 60, function () { \(js) });"), "top=50 60:3 -> \(top) 60:3 nosel", js)
        }
        // 文末：下へは動けないが、向きが変わると持ち越しは消えて 1 行上へ（原版 down60up60.top190）
        XCTAssertEqual(eval("return wheel(190, 200, function () { Editor.WheelDown(60); Editor.WheelUp(60); });"), "top=177 200:3 -> top=176 200:3 nosel")
    }

    func testWheelPageAmounts() {
        let cases: [(String, String)] = [
            ("Editor.WheelPageDown(0);", "top=76"), ("Editor.WheelPageDown(240);", "top=102"), ("Editor.WheelPageDown(60);", "top=63"),
            ("Editor.WheelPageDown(60); Editor.WheelPageDown(60);", "top=76"), ("Editor.WheelPageUp(0);", "top=24"),
            ("Editor.WheelPageUp(240);", "top=1"), ("Editor.WheelDown(60); Editor.WheelPageDown(60);", "top=64"),
            ("Editor.WheelLeft(0);", "top=50"), ("Editor.WheelRight(0);", "top=50"),
        ]
        for (js, top) in cases {
            XCTAssertEqual(eval("return wheel(50, 60, function () { \(js) });"), "top=50 60:3 -> \(top) 60:3 nosel", js)
        }
    }

    /// キー・メニューから（引数なし＝120）は今までどおり 3 行
    func testWheelCommandFromMenu() {
        _ = eval("loadV(50, 60, 3); return '';")
        view.wheelCommandAction(CommandSender(30386))
        XCTAssertEqual(eval("return view();"), "top=53 60:3")
    }

    // MARK: - 4：SetDrawSwitch(0) の間の Up2・Down2（原版 Cursor_UPDOWN の MoveCursor( …, GetDrawSwitch() )）

    func testUpDown2DoNotScrollWhileDrawSwitchOff() {
        XCTAssertEqual(eval("""
            loadV(50, 60, 5); var r = []; for (var n = 0; n < 6; n++) { Editor.Up2(); r.push(view()); } return r.join(' ');
            """), "top=50 58:5 top=50 56:5 top=50 54:5 top=50 52:5 top=50 51:5 top=50 49:5", "原版 up2.scroll")
        XCTAssertEqual(eval("""
            loadV(10, 32, 5); var r = []; for (var n = 0; n < 4; n++) { Editor.Down2(); r.push(view()); } return r.join(' ');
            """), "top=10 34:5 top=10 36:5 top=10 38:5 top=10 40:5", "原版 down2.scroll")
    }

    /// 描画を止めていなければ今までどおりスクロールする。マクロが終わると描画のスイッチは元に戻る（原版 ExecKeyMacroAfter）
    func testUpDown2ScrollWhileDrawSwitchOn() {
        let result = eval("""
            Editor.SetDrawSwitch(1); loadV(10, 32, 5); for (var n = 0; n < 4; n++) Editor.Down2(); return view();
            """)
        XCTAssertNotEqual(result, "top=10 40:5")
        XCTAssertTrue(result.hasSuffix(" 40:5"), result)
        XCTAssertTrue(view.macroDrawSwitch, "マクロのあとは元の値")
        XCTAssertTrue(runJS("Editor.SetDrawSwitch(0);"))
        XCTAssertTrue(view.macroDrawSwitch, "SetDrawSwitch(0) で終わったマクロのあとも元に戻る")
    }
}
