// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge
import XCTest

/// 第 76 步：第 75 步の差異表（macos/docs/phase5-step75.md）の要修の 6 項目のテスト。
/// 1 すべて置換の「置換中」ダイアログ、2 MoveCursor で空行の 2 桁目、3 全選択の LTrim・RTrim の選択の終わり、
/// 4 行末より右のキャレットでの TAB、5 改行の後で終わる一致の後の見つからない検索、
/// 6（ＭＳ ゴシックにない字の幅）は DefaultFontTests.testCellWidthsOfCharactersMissingFromMSGothic
final class Step76Tests: XCTestCase {
    private var window: NSWindow!
    private var view: EditorTextView!
    private var messages: [String?] = []
    private var savedSettings: EditorSearchSettings!
    private var tempDir: URL!

    override func setUpWithError() throws {
        _ = TestCore.home
        _ = NSApplication.shared
        savedSettings = EditorCore.searchSettings
        let settings = EditorCore.searchSettings
        settings.options = []
        settings.notifyNotFound = true
        settings.searchAll = false
        settings.consecutiveAll = false
        settings.selectedArea = false
        EditorCore.searchSettings = settings
        let document = try XCTUnwrap(EditorDocument())
        window = NSWindow(contentRect: NSRect(x: 200, y: 200, width: 600, height: 400), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
        view = EditorTextView(document: document)
        scrollView.documentView = view
        window.contentView = scrollView
        window.makeFirstResponder(view)
        view.contentDidChange()
        messages = []
        EditorTextView.messageHandler = { [unowned self] in messages.append($0) }
        MacroHost.showError = { XCTFail("\($0) \($1)") }
        tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("Step76Tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDown() {
        ReplaceRunningPanel.showDelay = 0.3
        ReplaceRunningPanel.onUpdate = nil
        EditorTextView.messageHandler = nil
        EditorCore.searchSettings = savedSettings
        try? FileManager.default.removeItem(at: tempDir)
        window.close()
        window = nil
        view = nil
    }

    private func load(_ text: String) {
        XCTAssertEqual(view.document.insert(text, at: EditorPosition(line: 0, column: 0)), .success)
        view.contentDidChange()
        view.setCaret(EditorPosition(line: 0, column: 0))
    }

    private var text: String { view.document.text }
    private var unit: Int { view.layoutUnit }

    @discardableResult
    private func runJS(_ source: String) -> Bool {
        JSMacroRunner(view: view, source: source, path: tempDir.appendingPathComponent("t.js").path).run()
    }

    // MARK: - 1：置換中

    func testReplaceAllShowsRunningDialogAndCanCancel() throws {
        load(String(repeating: "a\n", count: 100))
        EditorCore.addSearchKey("a")
        view.setSearchKey("a", options: [])
        ReplaceRunningPanel.showDelay = 0
        var counts: [String] = []
        var progress: [Double] = []
        var title = ""
        var visible = true
        ReplaceRunningPanel.onUpdate = { panel in
            counts.append(panel.countText)
            progress.append(panel.progressBar?.doubleValue ?? -1)
            title = panel.window?.title ?? ""
            visible = visible && panel.window?.isVisible == true
            if counts.count == 10 { panel.pressCancel() }
        }
        let options = EditorReplaceOptions(search: [], target: .selection, paste: false, searchAll: false,
                                           consecutiveAll: false, selectedArea: false)
        XCTAssertEqual(view.replaceAllCommand("b", options: options), 9, "キャンセルまでに置換した数")
        XCTAssertEqual(title, "置換中")
        XCTAssertTrue(visible)
        XCTAssertEqual(counts.first, "0")
        XCTAssertEqual(counts.last, "9", "原版 IDC_STATIC_KENSUU：置換した数")
        XCTAssertEqual(progress.sorted(), progress, "進捗は増えるだけ")
        XCTAssertGreaterThan(progress.last ?? 0, 0)
        XCTAssertNotNil(ReplaceRunningPanel.last?.progressBar, "IDC_PROGRESS_REPLACE")
        XCTAssertEqual(ReplaceRunningPanel.last?.window?.isVisible, false, "終わったら閉じる")
        XCTAssertTrue(text.hasPrefix(String(repeating: "b\n", count: 9) + "a\n"))
        XCTAssertEqual(view.caret.line, 8, "キャンセルしたときも最後に置換した文字の後（原版）")
        XCTAssertEqual(view.caret.column, 1)
        XCTAssertEqual(view.document.undo(), .success)
        XCTAssertEqual(text, String(repeating: "a\n", count: 100), "取り消しは 1 歩")
    }

    func testReplaceAllCanceledBeforeFirstReplacementKeepsCaret() throws {
        load("x\na\na\n")
        view.setCaret(EditorPosition(line: 2, column: 1))
        EditorCore.addSearchKey("a")
        view.setSearchKey("a", options: [])
        ReplaceRunningPanel.showDelay = 0
        ReplaceRunningPanel.onUpdate = { $0.pressCancel() }
        let options = EditorReplaceOptions(search: [], target: .selection, paste: false, searchAll: false,
                                           consecutiveAll: false, selectedArea: false)
        XCTAssertEqual(view.replaceAllCommand("b", options: options), 0)
        XCTAssertEqual(text, "x\na\na\n")
        XCTAssertEqual(view.caret.line, 2, "何も置換しないうちのキャンセルはキャレットを動かさない")
        XCTAssertEqual(view.caret.column, 1)
    }

    func testReplaceAllWithoutDelayDoesNotShowDialogWhenFast() throws {
        load("a a\na\n")
        EditorCore.addSearchKey("a")
        view.setSearchKey("a", options: [])
        ReplaceRunningPanel.showDelay = 60
        let options = EditorReplaceOptions(search: [], target: .selection, paste: false, searchAll: false,
                                           consecutiveAll: false, selectedArea: false)
        XCTAssertEqual(view.replaceAllCommand("x", options: options), 3)
        XCTAssertEqual(ReplaceRunningPanel.last?.isShown, false, "すぐ終わる置換ではダイアログを作らない")
    }

    // MARK: - 2：MoveCursor で空行の 2 桁目を選択の終わりに

    func testMoveCursorSelectingIntoEmptyLineIncludesThatLine() {
        load("a\na\nb\n\n\nb\n")
        XCTAssertTrue(runJS("Editor.MoveCursor(2, 2, 0); Editor.MoveCursor(5, 2, 1); Editor.SortAsc();"))
        XCTAssertEqual(text, "a\n\n\na\nb\nb\n", "原版 75L SortAsc@dup.mid：2〜5 行目を並べ替える")
        let selection = view.macroLayoutSelection
        XCTAssertEqual(selection.from.line, 1)
        XCTAssertEqual(selection.to.line, 5)
        XCTAssertEqual(selection.to.x, 0)
        view.clearSelection()
        // 上へ選択するときは空行が選択の始まり：その行も含める
        view.document.undo()
        view.clearSelection()
        XCTAssertEqual(text, "a\na\nb\n\n\nb\n")
        XCTAssertTrue(runJS("Editor.MoveCursor(6, 2, 0); Editor.MoveCursor(4, 2, 1); Editor.SortDesc();"))
        XCTAssertEqual(text, "a\na\nb\nb\n\n\n", "4〜6 行目（空行から）を並べ替える")
        view.clearSelection()
        // 行の途中・空行の 1 桁目は今までどおり
        XCTAssertTrue(runJS("Editor.MoveCursor(1, 1, 0); Editor.MoveCursor(2, 1, 1);"))
        XCTAssertEqual(view.caret.line, 1)
        XCTAssertEqual(view.caret.column, 0)
    }

    // MARK: - 3：全選択の LTrim の後の選択の終わり

    func testLTrimAfterSelectAllEndsAtLastLineEnd() {
        load("  x\n  last")
        view.selectAll(nil)
        view.unindentSpace(nil)	// 選択の終わりが文書の外（第 65 步）になる命令の後
        XCTAssertEqual(text, " x\n last")
        view.selectAll(nil)
        XCTAssertNil(view.macroSelectionEndBeyondText, "起点が変わったら前の命令の値は使わない")
        view.lTrim(nil)
        XCTAssertEqual(text, "x\nlast")
        let selection = view.macroLayoutSelection
        XCTAssertEqual(selection.to.line, 1, "原版 75L LTrim@ind.all：最後の行の行末まで")
        XCTAssertEqual(selection.to.x, 4 * unit)
    }

    // MARK: - 4：矩形選択の開始の後、行末より右での TAB

    func testIndentTabBeyondLineEndPadsWithSpaces() {
        load("a\nb\nc\n")
        XCTAssertTrue(runJS("Editor.MoveCursor(1, 2, 0); Editor.BeginBoxSelect(); Editor.MoveCursor(2, 4, 0); Editor.IndentTab();"))
        XCTAssertEqual(text, "a\nb \t\nc\n", "原版 75L IndentTab@dup.box：空白で埋めてから TAB")
        XCTAssertEqual(view.caret.line, 1)
        XCTAssertEqual(view.caret.column, 3)
        XCTAssertEqual(view.document.undo(), .success)
        XCTAssertEqual(text, "a\nb\nc\n")
    }

    // MARK: - 5：改行の後で終わる一致の後で見つからない検索

    func testSearchNextNotFoundAfterMatchEndingAfterEol() {
        load("u: http://x.y\nnext\n")
        XCTAssertTrue(runJS("Editor.SearchNext('https?://[^ ]+', 4); Editor.SearchNext('https?://[^ ]+', 4);"))
        XCTAssertNil(view.selection)
        XCTAssertEqual(view.caretLayout.line, 0, "原版 75S SearchNext(https?://[^ ]+/4)：その行の改行の後（次の行の先頭ではない）")
        XCTAssertEqual(view.caretLayout.x, 13 * unit + 1, "行の幅 + 1（原版 LogicToLayout の改行の後。選択の終わり 5:373 と同じ）")
        XCTAssertEqual(view.caret.line, 0)
        XCTAssertEqual(messages.count, 1, "見つからないメッセージ")
    }
}
