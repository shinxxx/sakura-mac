// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge
import XCTest

/// 第 95 步：第 94 步の差異表（macos/docs/phase5-step94.md）の 2 組のテスト。
/// 期待値は原版 v2.4.3 の出力（macos/tools/compare94/windows-reference/macros/WindowsCompare94F）。選択の桁は半角の桁（原版の出力を換算）。
/// 1 矩形選択のロック中の次/前の関数リストマーク（矩形を広げる）、2 マクロの Outline(1)（SHOW_RELOAD：解析し直す）
final class Step95Tests: XCTestCase {
    private var window: NSWindow!
    private var view: EditorTextView!
    private var tempDir: URL!
    private var savedSearchAll = false
    private var savedAutoClose: String?
    private var savedHidesOnDeactivate = true

    /// 対照の宏（WindowsCompare94F.js）と同じ見本と関数。見出し（■）は 3・8・9・15・22・30 行目
    private static let prelude = """
        var U = Editor.GetDefaultCharLength();
        function setText(text) {
            Editor.CancelMode();
            if (!Editor.IsInsMode()) Editor.ChgmodINS();
            Editor.SelectAll(); Editor.Delete();
            if (text != "") Editor.InsText(text);
            Editor.GoFileTop(); Editor.CancelMode();
        }
        function marks() {
            var n = Editor.GetLineCount(0), a = [];
            for (var i = 1; i <= n; i++) { if (Editor.GetLineAttribute(i, 4) == 1) a.push(i); }
            return a.length + ":" + a.join(",");
        }
        function analyze(type) {
            var dummy = type == 15 ? 2 : 15;
            Editor.ChangeType(dummy); Editor.Outline(0);
            Editor.ChangeType(type); Editor.Outline(0);
        }
        var LINES = [];
        for (var i = 1; i <= 30; i++) LINES.push("line " + i + " text");
        LINES[2] = "■three"; LINES[7] = "■eight"; LINES[8] = "  ■nine indented"; LINES[14] = "■fifteen 日本語";
        LINES[20] = "long " + new Array(40).join("abcd "); LINES[21] = "■twentytwo"; LINES[29] = "■thirty";
        function load() { setText(LINES.join("\\r\\n")); analyze(2); }
        function at(line, col) { Editor.CancelMode(); Editor.MoveCursor(line, col, 0); }
        function caret() { return Editor.ExpandParameter("$y") + ":" + Editor.ExpandParameter("$x"); }
        function col(c) { var x = c - 1; var r = x % U; return (Math.floor(x / U) + 1) + (r ? "+" + r : ""); }
        function sel() {
            var t = Editor.IsTextSelected();
            if (t == 0) return "nosel";
            return "sel" + t + "(" + Editor.GetSelectLineFrom() + ":" + col(Editor.GetSelectColmFrom()) + "-" + Editor.GetSelectLineTo() + ":" + col(Editor.GetSelectColmTo()) + ")";
        }
        function state() { return caret() + " " + sel(); }

        """

    override func setUpWithError() throws {
        _ = TestCore.home
        _ = NSApplication.shared
        savedHidesOnDeactivate = OutlineWindowController.hidesOnDeactivate
        OutlineWindowController.hidesOnDeactivate = false
        savedAutoClose = EditorCore.commonSetting(section: "Common", key: "bAutoCloseDlgFuncList")
        _ = EditorCore.setCommonSetting("0", section: "Common", key: "bAutoCloseDlgFuncList")
        let settings = EditorCore.searchSettings
        savedSearchAll = settings.searchAll
        settings.searchAll = false
        EditorCore.searchSettings = settings
        let document = try XCTUnwrap(EditorDocument())
        window = NSWindow(contentRect: NSRect(x: 200, y: 200, width: 600, height: 400), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
        view = EditorTextView(document: document)
        view.pasteboard = NSPasteboard(name: NSPasteboard.Name("jp.sakura-editor.step95-tests.\(UUID().uuidString)"))
        scrollView.documentView = view
        window.contentView = scrollView
        window.makeFirstResponder(view)
        view.contentDidChange()
        EditorTextView.messageHandler = { _ in }
        MacroHost.showError = { XCTFail("\($0) \($1)") }
        tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("Step95Tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        XCTAssertTrue(runJS("Editor.ChangeType(2); Editor.ChangeTabWidth(4);"))
    }

    override func tearDown() {
        view?.outlinePanel?.close()
        EditorTextView.messageHandler = nil
        let settings = EditorCore.searchSettings
        settings.searchAll = savedSearchAll
        EditorCore.searchSettings = settings
        _ = EditorCore.setCommonSetting(savedAutoClose ?? "", section: "Common", key: "bAutoCloseDlgFuncList")	// OutlineTests と同じ戻し方
        OutlineWindowController.hidesOnDeactivate = savedHidesOnDeactivate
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

    /// 式の値（クリップボード経由）
    private func eval(_ js: String, file: StaticString = #filePath, line: UInt = #line) -> String {
        runJS("var v = (function () { \(js) })(); Editor.SetClipboard(0, String(v));", file: file, line: line)
        return view.pasteboard.string(forType: .string) ?? ""
    }

    // MARK: - 1：矩形選択のロック中の次/前の関数リストマーク

    func testFuncListNextExtendsBoxSelection() {
        XCTAssertEqual(eval("load(); at(4, 2); Editor.BeginBoxSelect(); Editor.Down(); Editor.Right(); Editor.FuncListNext(); var a = state(); Editor.CancelMode(); return a;"),
                       "8:1 sel2(4:2-8:1)", "原版 sel.box")
    }

    func testFuncListPrevExtendsBoxSelection() {
        XCTAssertEqual(eval("load(); at(13, 3); Editor.BeginBoxSelect(); Editor.FuncListPrev(); var a = state(); Editor.CancelMode(); return a;"),
                       "9:1 sel2(9:1-13:3)", "原版 sel.boxPrev")
    }

    /// 普通の選択のロック・ロックなしの選択は今までどおり（原版 sel.lock・sel.normal と同じ動き）
    func testFuncListNextLockedAndUnlockedSelection() {
        XCTAssertEqual(eval("load(); at(4, 2); Editor.BeginSelect(); Editor.FuncListNext(); var a = state(); Editor.CancelMode(); return a;"),
                       "8:1 sel1(4:2-8:1)")
        XCTAssertEqual(eval("load(); at(4, 2); Editor.MoveCursor(4, 4, 1); Editor.FuncListNext(); return state();"),
                       "8:1 nosel")
    }

    // MARK: - 2：マクロの Outline(n)

    func testOutline0DoesNotReanalyzeSameType() {
        XCTAssertEqual(eval("load(); at(5, 1); Editor.InsText('■new\\r\\n'); return marks();"), "6:3,9,10,16,23,31", "原版 re.typed")
        XCTAssertEqual(eval("Editor.Outline(0); return marks();"), "6:3,9,10,16,23,31", "原版 re.outline0")
    }

    func testOutline1Reanalyzes() {
        XCTAssertEqual(eval("load(); at(5, 1); Editor.InsText('■new\\r\\n'); Editor.Outline(0); return marks();"), "6:3,9,10,16,23,31")
        XCTAssertEqual(eval("Editor.Outline(1); return marks();"), "7:3,5,9,10,16,23,31", "原版 re.outline1")
        XCTAssertTrue(view.outlinePanel?.isOpen ?? false)
    }

    /// Outline(2)：同じマクロの中では閉じない（原版は WM_CLOSE → IDCANCEL の PostMessage）ので、2 回目も解析しない。
    /// マクロが終わると閉じる
    func testOutline2TwiceInOneMacro() {
        XCTAssertEqual(eval("load(); at(5, 1); Editor.InsText('■new\\r\\n'); Editor.Outline(2); var a = marks(); Editor.Outline(2); return a + ' / ' + marks();"),
                       "6:3,9,10,16,23,31 / 6:3,9,10,16,23,31", "原版 re.outline2")
        // 閉じると view.outlinePanel は nil になるので、窓口そのものを見る
        let panel = view.outlinePanel
        XCTAssertTrue(panel?.isOpen ?? false, "マクロが終わった直後はまだ開いている")
        // 閉じるのはマクロのあとの実行ループ。遅い機械（CI）では 0.2 秒で足りないことがあるので、閉じるまで待つ（最大 5 秒）
        let limit = Date().addingTimeInterval(5)
        repeat { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) } while (panel?.isOpen ?? false) && Date() < limit
        XCTAssertFalse(panel?.isOpen ?? true, "マクロのあとで閉じる")
        XCTAssertNil(view.outlinePanel)
        // 閉じているので、次の Outline(2) は解析し直して開く
        XCTAssertEqual(eval("Editor.Outline(2); return marks();"), "7:3,5,9,10,16,23,31")
        XCTAssertTrue(view.outlinePanel?.isOpen ?? false)
    }

    /// 引数 3 以上：原版 Command_FUNCLIST の switch にないので再解析
    func testOutlineActionMapping() {
        XCTAssertEqual(MacroHost.outlineAction(0), .normal)
        XCTAssertEqual(MacroHost.outlineAction(1), .reload)
        XCTAssertEqual(MacroHost.outlineAction(2), .toggle)
        XCTAssertEqual(MacroHost.outlineAction(3), .reload)
    }

    /// キーボード・メニューのアウトライン解析(toggle) はすぐ閉じる（今までどおり）
    func testToggleCommandClosesImmediately() {
        _ = eval("load(); return '';")
        let panel = view.outlinePanel
        XCTAssertTrue(panel?.isOpen ?? false)
        view.toggleOutline(nil)
        XCTAssertFalse(panel?.isOpen ?? true)
        XCTAssertNil(view.outlinePanel, "閉じると view.outlinePanel は nil")
    }
}
