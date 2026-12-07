// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge
import XCTest

/// 第 85 步：第 84 步の差異表（macos/docs/phase5-step84.md）の 6 項目（行の印・取り消し）のテスト。
/// 期待値は原版 v2.4.3 の出力（macos/tools/compare84/windows-reference/ の WindowsCompare84N）。
/// 1 空の文字列の InsText、2 行削除・行の二重化・ラインモード貼り付けのやり直し、3 全部のソートのやり直し、
/// 4 置換の取り消し、5 選択中に変更行へ移動して起点に戻る、6 何も削らない逆インデント
final class Step85Tests: XCTestCase {
    private var window: NSWindow!
    private var view: EditorTextView!
    private var tempDir: URL!
    private var savedFreeCursor: String?

    /// 対照の宏と同じ文書（WindowsCompare84N.js の BASE）
    private static let base = "line1 alpha\r\nline2 TODO beta\r\n\r\nline4 あいう\r\nline5 todo\r\nline6\tgamma\r\nline7\r\n\r\nline9 TODO\r\nlast"

    /// 対照の宏の at・selRange・caret・sel
    private static let prelude = """
        function at(line, col) { Editor.CancelMode(); Editor.MoveCursor(line, col, 0); }
        function selRange(l1, c1, l2, c2) { at(l1, c1); Editor.BeginSelect(); Editor.MoveCursor(l2, c2, 1); }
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
        view.pasteboard = NSPasteboard(name: NSPasteboard.Name("jp.sakura-editor.step85-tests.\(UUID().uuidString)"))
        scrollView.documentView = view
        window.contentView = scrollView
        window.makeFirstResponder(view)
        view.contentDidChange()
        MacroHost.showError = { XCTFail("\($0) \($1)") }
        tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("Step85Tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        XCTAssertEqual(view.document.insert(Self.base, at: EditorPosition(line: 0, column: 0)), .success)
        view.contentDidChange()
        view.setCaret(EditorPosition(line: 0, column: 0))
        XCTAssertTrue(runJS("Editor.ChangeTabWidth(4);"))
        // 対照の宏の prep：保存したところ（変更行の印なし、変更なし）
        view.document.setUnmodified()
        XCTAssertFalse(view.document.isModified)
    }

    override func tearDown() {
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
        let ok = JSMacroRunner(view: view, source: Self.prelude + source, path: tempDir.appendingPathComponent("t.js").path).run()
        XCTAssertTrue(ok, source, file: file, line: line)
        return ok
    }

    private func evalJS(_ expression: String) -> String {
        runJS("Editor.SetClipboard(0, String(\(expression)));")
        return clipboard ?? ""
    }

    /// $y:$x と選択の有無（nosel・sel1・sel2）
    private var where_: String { evalJS("caret() + ' ' + sel()") }

    // MARK: - 1：空の文字列の InsText

    func testInsertEmptyTextIsUndoStepAndModifies() {
        runJS("at(2, 1); Editor.InsText('');")
        XCTAssertEqual(view.document.text, Self.base)
        XCTAssertTrue(view.document.isModified, "原版 insTextSame：mod=1")
        XCTAssertEqual(where_, "2:1 nosel")
        runJS("Editor.Undo();")
        XCTAssertEqual(view.document.text, Self.base, "原版 insTextSame.undo：空の挿入だけを取り消す（前の編集は残る）")
        XCTAssertFalse(view.document.isModified, "原版 insTextSame.undo：mod=0")
        XCTAssertEqual(where_, "2:1 nosel")
        runJS("Editor.Redo();")
        XCTAssertTrue(view.document.isModified, "原版 insTextSame.redo：mod=1")
        XCTAssertEqual(where_, "2:1 nosel")
    }

    // MARK: - 2：行削除・行の二重化・ラインモード貼り付けのやり直し

    func testRedoDeleteLineKeepsColumn() {
        runJS("at(4, 3); Editor.DeleteLine();")
        XCTAssertEqual(where_, "4:3 nosel", "原版 DeleteLine4")
        runJS("Editor.Undo();")
        XCTAssertEqual(where_, "4:3 nosel", "原版 DeleteLine4.undo")
        runJS("Editor.Redo();")
        XCTAssertEqual(where_, "4:3 nosel", "原版 DeleteLine4.redo：命令の後の位置（行頭ではない）")
    }

    func testRedoDuplicateLineKeepsColumn() {
        runJS("at(2, 3); Editor.DuplicateLine();")
        XCTAssertEqual(where_, "3:3 nosel", "原版 DuplicateLine2")
        runJS("Editor.Undo();")
        XCTAssertEqual(where_, "2:3 nosel", "原版 DuplicateLine2.undo")
        runJS("Editor.Redo();")
        XCTAssertEqual(where_, "3:3 nosel", "原版 DuplicateLine2.redo")
        runJS("at(11, 2); Editor.DuplicateLine(); Editor.Undo(); Editor.Redo();")
        XCTAssertEqual(where_, "12:2 nosel", "原版 DuplicateLine10.redo（最後の行、改行なし）")
    }

    func testRedoLineModePasteKeepsColumn() {
        runJS("Editor.SetClipboard(2, 'L\\r\\n'); at(2, 3); Editor.Paste();")
        XCTAssertEqual(view.document.line(at: 1), "L")
        XCTAssertEqual(where_, "3:3 nosel", "原版 pasteLine2")
        runJS("Editor.Undo();")
        XCTAssertEqual(where_, "2:3 nosel", "原版 pasteLine2.undo")
        runJS("Editor.Redo();")
        XCTAssertEqual(where_, "3:3 nosel", "原版 pasteLine2.redo")
    }

    // MARK: - 3：全部のソートのやり直し

    func testRedoSortAllGoesToTop() {
        runJS("Editor.SelectAll(); Editor.SortAsc();")
        XCTAssertEqual(where_, "1:1 sel1", "原版 SortAscAll")
        runJS("Editor.Undo();")
        XCTAssertEqual(where_, "1:1 nosel", "原版 SortAscAll.undo")
        runJS("Editor.Redo();")
        XCTAssertEqual(where_, "1:1 nosel", "原版 SortAscAll.redo：最後の行の行頭ではない")
    }

    // MARK: - 4：置換の取り消し

    func testUndoReplaceGoesToReplacedPosition() {
        runJS("Editor.GoFileTop(); Editor.Replace('todo', 'XX', 0x1000);")
        XCTAssertEqual(view.document.line(at: 1), "line2 XX beta")
        runJS("Editor.Undo();")
        XCTAssertEqual(view.document.text, Self.base)
        XCTAssertEqual(where_, "2:7 nosel", "原版 Replace1.undo：置換した位置（命令の前のキャレット 1:1 ではない）")
        runJS("Editor.Redo();")
        XCTAssertEqual(where_, "2:9 nosel", "原版 Replace1.redo")
    }

    // MARK: - 5：選択中に変更行へ移動して起点に戻る

    func testMoveToModifiedLineBackToAnchorClearsSelection() {
        runJS("at(3, 1); Editor.Char(0x5A); at(6, 1); Editor.Char(0x5A); at(7, 1); Editor.Char(0x5A);")
        runJS("selRange(3, 1, 4, 3); Editor.GoModifyLinePrev();")
        XCTAssertEqual(where_, "3:1 nosel", "原版 GoModifyLinePrev@sel")
        runJS("selRange(3, 1, 4, 3); Editor.GoModifyLinePrev_Sel();")
        XCTAssertEqual(where_, "3:1 nosel", "原版 GoModifyLinePrev_Sel@sel")
        // 起点から離れればまた選択（範囲選択の固定は続く）
        runJS("Editor.Right();")
        XCTAssertEqual(where_, "3:2 sel1")
        runJS("Editor.GoModifyLineNext();")
        XCTAssertEqual(where_, "4:1 sel1", "原版 GoModifyLineNext@3:1 と同じく変更行の続きの終わり（4:1）へ、選択を伸ばす")
    }

    func testBeginSelectWithoutMoveStillSelected() {
        // 変えていないところ：範囲選択の開始の直後（動いていない）は選択あり（原版 BeginSelectArea の m_sSelect.Set）
        runJS("at(2, 3); Editor.BeginSelect();")
        XCTAssertEqual(where_, "2:3 sel1")
        runJS("Editor.Right(); Editor.Left();")
        XCTAssertEqual(where_, "2:3 nosel", "起点に戻ったら選択なし（原版 Clear(-1)）")
    }

    // MARK: - 6：何も削らない逆インデント

    func testUnindentNothingMarksModified() {
        runJS("selRange(2, 1, 6, 1); Editor.UnindentTab();")
        XCTAssertEqual(view.document.text, Self.base)
        XCTAssertTrue(view.document.isModified, "原版 UnindentNone：mod=1")
        XCTAssertEqual(where_, "6:1 sel1", "原版 UnindentNone：選択はそのまま")
        runJS("Editor.Undo();")
        XCTAssertFalse(view.document.isModified, "原版 UnindentNone.undo：mod=0")
        XCTAssertEqual(where_, "6:1 nosel")
        runJS("Editor.Redo();")
        XCTAssertTrue(view.document.isModified, "原版 UnindentNone.redo：mod=1")
    }
}
