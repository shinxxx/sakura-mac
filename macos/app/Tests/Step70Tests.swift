// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge
import XCTest

/// 第 70 步：第 69 步の差異表（macos/docs/phase5-step69.md）の要修の項目のテスト。
/// Windows 原版との対照は CI の compare69-mac・compare69-report（WindowsCompare69*.js と保存した原版の出力）。
final class Step70Tests: XCTestCase {
    private var window: NSWindow!
    private var view: EditorTextView!
    private var pasteboard: NSPasteboard!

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
        EditorTextView.messageHandler = { _ in }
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

    private func pos(_ line: Int, _ column: Int) -> EditorPosition { EditorPosition(line: line, column: column) }
    private var text: String { view.document.text }
    private func assertCaret(_ line: Int, _ column: Int, file: StaticString = #filePath, line sourceLine: UInt = #line) {
        XCTAssertEqual("\(line),\(column)", "\(view.caret.line),\(view.caret.column)", "カーソル", file: file, line: sourceLine)
    }

    // MARK: - 差異表 1：取り消した後のカーソルは操作の前の位置

    func testUndoReturnsCaretToBeforeDelete() {
        let original = "zeta\r\nalpha\r\nalpha\r\nBeta 123\r\n"
        load(original)
        view.setSelection(from: pos(0, 1), to: pos(3, 2))	// 原版 4:2〜7:3 の選択と同じ形（カーソルは終わり）
        view.deleteBackward(nil)
        XCTAssertEqual("zta 123\r\n", text)
        view.undo(nil)
        XCTAssertEqual(original, text)
        assertCaret(3, 2)	// 以前は範囲の始め（0,1）

        view.setCaret(pos(1, 3))
        view.deleteBackward(nil)
        view.undo(nil)
        XCTAssertEqual(original, text)
        assertCaret(1, 3)	// 以前は 1,2
    }

    func testUndoReturnsCaretToBeforeLineCommand() {
        let original = "one\r\ntwo two\r\nthree\r\n"
        load(original, caret: pos(1, 4))
        view.deleteLine(nil)
        view.undo(nil)
        XCTAssertEqual(original, text)
        assertCaret(1, 4)	// 以前は行頭

        view.setCaret(pos(1, 4))
        view.duplicateLine(nil)
        view.undo(nil)
        XCTAssertEqual(original, text)
        assertCaret(1, 4)
    }

    /// CI の対照（宏 A1〜A5 の .undo）で残っていた命令：原版がカーソルを動かさずに消す命令は命令の前、
    /// 編集の場所へ動いてから編集する命令（インデント・すべて置換・矩形・AddTail）は最初の編集の場所
    private func runMacro(_ source: String) -> Bool {
        JSMacroRunner(view: view, source: source, path: NSTemporaryDirectory() + "step70-\(UUID().uuidString).js").run()
    }

    func testUndoCaretOfSelectAndDeleteCommands() {
        let original = "  Hello World  \r\n\tTAB\r\nzeta\r\nalpha\r\n"
        load(original)
        for command in [view.wordDeleteToEnd, view.lineDeleteToEnd, view.lineCutToEnd, view.lTrim, view.rTrim] as [(Any?) -> Void] {
            view.setCaret(pos(0, 3))
            command(nil)
            view.undo(nil)
            XCTAssertEqual(original, text)
            assertCaret(0, 3)
        }
        // TABインデント（普通の選択）：最初に挿入した行の先頭（原版 4:2〜7:3 の選択 → 4:1）
        view.setSelection(from: pos(1, 1), to: pos(3, 2))
        view.indentTab(nil)
        view.undo(nil)
        XCTAssertEqual(original, text)
        assertCaret(1, 0)
        // すべて置換：最初の一致の位置（英大文字小文字を区別しないので「TAB」の A）
        view.setCaret(pos(3, 2))
        XCTAssertTrue(runMacro("Editor.ReplaceAll('a', 'x', 0);"))
        view.undo(nil)
        XCTAssertEqual(original, text)
        assertCaret(1, 2)
        // AddTail：文書の末尾
        view.setCaret(pos(0, 3))
        XCTAssertTrue(runMacro("Editor.AddTail('x');"))
        view.undo(nil)
        XCTAssertEqual(original, text)
        assertCaret(4, 0)
    }

    // MARK: - 差異表 2：何も変えなかった命令も取り消しの 1 歩

    func testNoChangeCommandsAreUndoSteps() {
        let original = "abc\r\nabd\r\n"
        load(original)
        view.setSelection(from: pos(0, 0), to: pos(2, 0))
        view.unindentTab(nil)	// 先頭に TAB がない
        XCTAssertEqual(original, text)
        view.undo(nil)
        XCTAssertEqual(original, text, "逆TABインデントの空の 1 歩を取り消す（前の挿入は残る）")

        view.setSelection(from: pos(0, 0), to: pos(2, 0))
        view.unindentSpace(nil)
        view.undo(nil)
        XCTAssertEqual(original, text)

        view.setSelection(from: pos(0, 0), to: pos(1, 0))
        view.merge(nil)	// 1 行だけ
        view.undo(nil)
        XCTAssertEqual(original, text)

        view.setCaret(pos(0, 0))
        view.wordDeleteToStart(nil)	// 文書の先頭
        view.undo(nil)
        XCTAssertEqual(original, text)
    }

    func testWordDeleteToStartUndoCaret() {
        let original = "foo bar baz\r\n"
        load(original, caret: pos(0, 6))
        view.wordDeleteToStart(nil)
        XCTAssertEqual("foo r baz\r\n", text)
        view.undo(nil)
        XCTAssertEqual(original, text)
        assertCaret(0, 6)
    }

    // MARK: - 差異表 9：改行の後で終わる一致の選択の終わりは同じ行（原版 LogicToLayout）

    func testRegexNewlineSelectionEndsOnSameLine() {
        load("ab\r\ncd\r\n")
        let path = NSTemporaryDirectory() + "step70-\(UUID().uuidString).js"
        XCTAssertTrue(JSMacroRunner(view: view, source: "Editor.SearchNext('\\\\n', 4);", path: path).run())
        XCTAssertNotNil(view.selection)
        func value(_ code: Int) -> Int {
            if case .int(let n)? = MacroHost.handleFunction(code, [], view: view) { return n }
            return -1
        }
        XCTAssertEqual(value(MacroHost.Code.isTextSelected), 1)
        XCTAssertEqual(value(MacroHost.Code.getSelLineFrom), 1)
        XCTAssertEqual(value(MacroHost.Code.getSelLineTo), 1, "次の行の先頭ではなく同じ行")
        XCTAssertGreaterThan(value(MacroHost.Code.getSelColumnTo), value(MacroHost.Code.getSelColumnFrom))
        // カーソルを動かしたら普通の選択の終わり
        view.setCaret(pos(1, 1))
        XCTAssertNil(view.macroSelectionEndBeyondText)
    }

    // MARK: - 差異表 30〜34：メニューの状態（原版 IsFuncEnable・IsFuncChecked）

    private func menuItem(_ code: Int) -> NSMenuItem {
        let item = NSMenuItem(title: "", action: CommandTable.selector(for: code), keyEquivalent: "")
        item.tag = code
        return item
    }

    func testMenuStates() {
        load("abc\r\ndef\r\n")
        // 31：行切り取り・行削除（折り返し単位）は選択があると灰色
        XCTAssertTrue(view.validateMenuItem(menuItem(30244)))
        XCTAssertTrue(view.validateMenuItem(menuItem(30245)))
        view.setSelection(from: pos(0, 0), to: pos(0, 2))
        XCTAssertFalse(view.validateMenuItem(menuItem(30244)), "選択あり")
        XCTAssertFalse(view.validateMenuItem(menuItem(30245)))
        view.clearSelection()
        // 32：無題ではファイル名・パス名をコピーは灰色
        XCTAssertTrue(view.document.path.isEmpty)
        for code in [30620, 30622, 30631] { XCTAssertFalse(view.validateMenuItem(menuItem(code)), "\(code)") }
        // 33：キーマクロがないときは 保存・実行 が灰色
        let recorder = KeyMacroRecorder.shared
        let saved = (recorder.calls, recorder.keyMacroFileName, recorder.loadedKeyMacro)
        defer {
            if recorder.isRecording { recorder.stop() }
            recorder.calls = saved.0
            recorder.keyMacroFileName = saved.1
            recorder.loadedKeyMacro = saved.2
        }
        recorder.calls = []
        recorder.keyMacroFileName = ""
        recorder.loadedKeyMacro = false
        XCTAssertFalse(view.validateMenuItem(menuItem(31251)))
        XCTAssertFalse(view.validateMenuItem(menuItem(31253)))
        // 30：記録中は「キーマクロの記録終了」に印
        let rec = menuItem(31250)
        XCTAssertTrue(view.validateMenuItem(rec))
        XCTAssertEqual(rec.state, .off)
        recorder.start(in: window)
        XCTAssertTrue(view.validateMenuItem(rec))
        XCTAssertEqual(rec.state, .on, "記録中")
        recorder.stop()
        // 34：ビューモード（読み取り専用）でも 挿入／上書きモード切り替え の印は付く（灰色）
        view.document.viewMode = true
        defer { view.document.viewMode = false }
        let ins = menuItem(31001)
        XCTAssertFalse(view.validateMenuItem(ins))
        XCTAssertEqual(ins.state, view.document.insertMode ? .on : .off)
        XCTAssertEqual(ins.state, .on)
    }

    // MARK: - 差異表 23：ウィンドウサイズ継承（原版 CEditWnd::OnSize・CEditWnd::Create）

    func testWindowSizeIsRememberedAndUsedForNewWindows() throws {
        let keys = ["bSaveWindowSize", "nWinSizeType", "nWinSizeCX", "nWinSizeCY"]
        let saved = keys.map { EditorCore.commonSetting(section: "Common", key: $0) }
        WindowSizeMemory.isEnabled = true
        defer {
            WindowSizeMemory.isEnabled = false
            for (key, value) in zip(keys, saved) { if let value { _ = EditorCore.setCommonSetting(value, section: "Common", key: key) } }
        }
        func common(_ key: String) -> String? { EditorCore.commonSetting(section: "Common", key: key) }
        func makeController() throws -> EditorWindowController {
            let controller = EditorWindowController(document: try XCTUnwrap(EditorDocument()))
            controller.window?.isReleasedWhenClosed = false
            return controller
        }
        _ = EditorCore.setCommonSettings(["bSaveWindowSize": "1", "nWinSizeType": "0", "nWinSizeCX": "-2147483648", "nWinSizeCY": "0"], section: "Common")

        // 既定（CW_USEDEFAULT）なら今までの大きさ。表示したら覚える（原版は作ったときの WM_SIZE）
        let first = try makeController()
        let defaultSize = try XCTUnwrap(first.window).frame.size
        first.showWindow(nil)
        XCTAssertEqual(common("nWinSizeCX"), String(Int(defaultSize.width.rounded())))
        XCTAssertEqual(common("nWinSizeCY"), String(Int(defaultSize.height.rounded())))

        // 大きさを変えたら覚える
        var frame = try XCTUnwrap(first.window).frame
        frame.size = NSSize(width: 700, height: 500)
        first.window?.setFrame(frame, display: false)
        XCTAssertEqual(common("nWinSizeCX"), "700")
        XCTAssertEqual(common("nWinSizeCY"), "500")
        XCTAssertEqual(common("nWinSizeType"), "0")

        // 最大化は種類だけ（大きさは前のまま）
        first.maximizeWindow()
        XCTAssertEqual(common("nWinSizeType"), "2")
        XCTAssertEqual(common("nWinSizeCX"), "700")
        first.restoreWindow()
        XCTAssertEqual(common("nWinSizeType"), "0")
        first.window?.close()

        // 新しい窓は覚えた大きさ
        let second = try makeController()
        XCTAssertEqual(second.window?.frame.size, NSSize(width: 700, height: 500))
        second.window?.close()

        // 「指定なし」なら使わない・覚えない
        _ = EditorCore.setCommonSetting("0", section: "Common", key: "bSaveWindowSize")
        let third = try makeController()
        XCTAssertEqual(third.window?.frame.size, defaultSize)
        third.showWindow(nil)
        XCTAssertEqual(common("nWinSizeCX"), "700")
        third.window?.close()

        // 「直接指定」なら使うが覚えない
        _ = EditorCore.setCommonSettings(["bSaveWindowSize": "2", "nWinSizeCX": "640", "nWinSizeCY": "480"], section: "Common")
        let fourth = try makeController()
        XCTAssertEqual(fourth.window?.frame.size, NSSize(width: 640, height: 480))
        fourth.showWindow(nil)
        var bigger = try XCTUnwrap(fourth.window).frame
        bigger.size = NSSize(width: 720, height: 520)
        fourth.window?.setFrame(bigger, display: false)
        XCTAssertEqual(common("nWinSizeCX"), "640")
        fourth.window?.close()
    }
}
