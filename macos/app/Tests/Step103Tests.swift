// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge
import XCTest

/// 第 103 步：第 102 步の差異表（macos/docs/phase5-step102.md）の要修の項目のテスト。
/// $C（最初の改行まで・259 字まで）、空のクリップボードの貼り付け、範囲選択の固定中の幅 0 の選択の Delete、マクロの FileClose の保存確認
final class Step103Tests: XCTestCase {
    private var workDir: URL!
    private var documents: [SakuraDocument] = []
    private var savedQuestion: ((String) -> Int)!

    override func setUpWithError() throws {
        _ = TestCore.home
        _ = NSApplication.shared
        workDir = TestCore.home.appendingPathComponent("step103-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: workDir, withIntermediateDirectories: true)
        EditorTextView.messageHandler = { _ in }
        savedQuestion = SakuraDocument.macroCloseQuestion
    }

    override func tearDown() {
        SakuraDocument.macroCloseQuestion = savedQuestion
        for document in documents {
            for controller in document.windowControllers {
                controller.window?.orderOut(nil)
                document.removeWindowController(controller)
            }
        }
        documents = []
        EditorTextView.messageHandler = nil
        try? FileManager.default.removeItem(at: workDir)
    }

    private func write(_ name: String, _ text: String) throws -> URL {
        let url = workDir.appendingPathComponent(name)
        try Data(text.utf8).write(to: url)
        return url
    }

    private func open(_ url: URL) throws -> (SakuraDocument, EditorTextView) {
        let document = try SakuraDocument(contentsOf: url, ofType: "public.plain-text")
        document.makeWindowControllers()
        documents.append(document)
        let view = try XCTUnwrap(document.windowControllers.first as? EditorWindowController).textView
        return (document, view)
    }

    private func run(_ view: EditorTextView, _ source: String) {
        let r = MacroCore.parseKeyMacro(source)
        XCTAssertEqual(.success, r.result, r.errorMessage)
        view.runKeyMacro(r.calls)
    }

    private func pos(_ line: Int, _ column: Int) -> EditorPosition { EditorPosition(line: line, column: column) }
    private func str(_ p: EditorPosition) -> String { "\(p.line):\(p.column)" }

    private func expandC(_ view: EditorTextView) -> String {
        view.document.expandParameter("$C", view: view.expandParameterView(for: "$C"))
    }

    // MARK: - 差異表 1：$C は最初の改行まで、259 字まで

    func testDollarCStopsAtFirstNewline() throws {
        let (_, view) = try open(write("c1.txt", "foo bar_baz 123 x\n日本語テキスト\n\nzz"))
        view.setSelection(from: pos(0, 4), to: pos(1, 3))
        XCTAssertEqual("bar_baz 123 x", expandC(view), "複数行の選択は最初の行だけ")
        view.setSelection(from: pos(0, 17), to: pos(1, 3))
        XCTAssertEqual("", expandC(view), "改行から始まる選択は空")
        view.setSelection(from: pos(2, 0), to: pos(3, 2))
        XCTAssertEqual("", expandC(view), "空行から始まる選択は空")
    }

    func testDollarCBoxIsFirstRow() throws {
        let (_, view) = try open(write("c2.txt", "abcdef\nghijkl\n"))
        run(view, "MoveCursor(1, 2, 0);\r\nBeginBoxSelect(0);\r\nMoveCursor(2, 5, 2);")
        XCTAssertNotNil(view.validBoxRange)
        XCTAssertEqual("bcd", expandC(view), "矩形は最初の行だけ")
    }

    func testDollarCIsLimitedTo259() throws {
        let long = String(repeating: "a", count: 300)
        let (_, view) = try open(write("c3.txt", long + "\nb"))
        view.setCaret(pos(0, 10))
        XCTAssertEqual(String(repeating: "a", count: 259), expandC(view), "カーソル位置の単語も 259 字まで")
        view.setSelection(from: pos(0, 0), to: pos(1, 1))
        XCTAssertEqual(String(repeating: "a", count: 259), expandC(view), "選択も 259 字まで")
        view.setSelection(from: pos(0, 0), to: pos(0, 259))
        XCTAssertEqual(String(repeating: "a", count: 259), expandC(view))
        view.setSelection(from: pos(0, 0), to: pos(0, 100))
        XCTAssertEqual(String(repeating: "a", count: 100), expandC(view))
    }

    func testLimitStringLengthKeepsSurrogatePairs() {
        XCTAssertEqual("ab", EditorTextView.limitStringLength("ab😀", 3), "サロゲートペアは分けない（原版 LimitStringLengthW）")
        XCTAssertEqual("ab😀", EditorTextView.limitStringLength("ab😀", 4))
        XCTAssertEqual("abc", EditorTextView.limitStringLength("abc", 259))
    }

    func testSearchDialogTextIsNotLimited() throws {
        let long = String(repeating: "a", count: 300)
        let (_, view) = try open(write("c4.txt", long))
        view.setSelection(from: pos(0, 0), to: pos(0, 300))
        XCTAssertEqual(long, view.currentTextForSearchDialog(), "検索の窓口の初期文字は切らない（原版 bStripMaxPath = false）")
    }

    // MARK: - 差異表 2：空のクリップボードの貼り付けも 1 回の編集

    func testPasteEmptyClipboardIsAnEdit() throws {
        let (document, view) = try open(write("p1.txt", "abc\nabc\ndef"))
        view.setCaret(pos(2, 3))
        XCTAssertFalse(document.isDocumentEdited)
        XCTAssertTrue(view.macroSetClipboard("", column: false, line: false))
        run(view, "Paste();")
        XCTAssertEqual("abc\nabc\ndef", view.document.text)
        XCTAssertTrue(document.isDocumentEdited, "原版：空の文字列でも Command_INSTEXT で変更あり")
        XCTAssertTrue(view.document.canUndo)
        XCTAssertEqual("2:3", str(view.caret))
    }

    func testPasteEmptyClipboardDeletesSelection() throws {
        let (_, view) = try open(write("p2.txt", "abcdef"))
        view.setSelection(from: pos(0, 1), to: pos(0, 3))
        XCTAssertTrue(view.macroSetClipboard("", column: false, line: false))
        run(view, "Paste();")
        XCTAssertEqual("adef", view.document.text, "選択は空の文字列で置き換わる")
    }

    // MARK: - 差異表 3：範囲選択の固定中の幅 0 の選択で Delete は文字を消さない

    func testDeleteOnEmptyLockedSelection() throws {
        let (document, view) = try open(write("d1.txt", "abc\nabc\ndef"))
        run(view, "MoveCursor(1, 2, 0);\r\nBeginSelect();\r\nDelete();")
        XCTAssertEqual("abc\nabc\ndef", view.document.text, "原版：空の範囲を消す")
        XCTAssertTrue(document.isDocumentEdited)
        XCTAssertTrue(view.document.canUndo)
        XCTAssertEqual("0:1", str(view.caret))
        XCTAssertFalse(view.selectingLock, "選択は解除")
    }

    func testDeleteBackOnEmptyLockedSelection() throws {
        let (document, view) = try open(write("d2.txt", "abc\nabc\ndef"))
        run(view, "MoveCursor(1, 2, 0);\r\nBeginSelect();\r\nDeleteBack();")
        XCTAssertEqual("abc\nabc\ndef", view.document.text)
        XCTAssertTrue(document.isDocumentEdited)
        XCTAssertEqual("0:1", str(view.caret))
    }

    func testDeleteOnLockedSelectionWithWidthStillDeletes() throws {
        let (_, view) = try open(write("d3.txt", "abcdef"))
        run(view, "MoveCursor(1, 2, 0);\r\nBeginSelect();\r\nRight();\r\nRight();\r\nDelete();")
        XCTAssertEqual("adef", view.document.text, "幅のある選択（b・c）は今まで通り消す")
    }

    func testDeleteWithoutSelectionStillDeletesCharacter() throws {
        let (_, view) = try open(write("d4.txt", "abcdef"))
        run(view, "MoveCursor(1, 2, 0);\r\nDelete();")
        XCTAssertEqual("acdef", view.document.text)
    }

    // MARK: - 差異表 4：マクロの FileClose は保存確認の答えを待ってから閉じる

    func testMacroFileCloseWaitsForAnswerAndSaves() throws {
        let url = try write("f1.txt", "abc")
        let (document, view) = try open(url)
        var asked: [String] = []
        SakuraDocument.macroCloseQuestion = { message in
            asked.append(message)
            return 6	// はい
        }
        run(view, "InsText('x');\r\nFileClose();\r\nInsText('new');")
        XCTAssertEqual(1, asked.count)
        XCTAssertTrue(asked.first?.contains("は変更されています。") ?? false, asked.first ?? "")
        XCTAssertNil(document.fileURL, "閉じて(無題)になってから次の命令")
        XCTAssertEqual("new", view.document.text)
        XCTAssertEqual("xabc", try String(contentsOf: url, encoding: .utf8), "はい：保存してから閉じた")
    }

    func testMacroFileCloseNoDoesNotSave() throws {
        let url = try write("f2.txt", "abc")
        let (document, view) = try open(url)
        SakuraDocument.macroCloseQuestion = { _ in 7 }	// いいえ
        run(view, "InsText('x');\r\nFileClose();")
        XCTAssertNil(document.fileURL)
        XCTAssertEqual("", view.document.text)
        XCTAssertEqual("abc", try String(contentsOf: url, encoding: .utf8))
    }

    func testMacroFileCloseCancelKeepsDocument() throws {
        let url = try write("f3.txt", "abc")
        let (document, view) = try open(url)
        SakuraDocument.macroCloseQuestion = { _ in 2 }	// キャンセル
        run(view, "InsText('x');\r\nFileClose();\r\nInsText('y');")
        XCTAssertEqual(url.standardizedFileURL.path, document.fileURL?.standardizedFileURL.path)
        XCTAssertEqual("xyabc", view.document.text, "閉じないで続く")
    }

    func testMacroFileCloseCharsetOnlyMessage() throws {
        let url = try write("f4.txt", "abc")
        let (_, view) = try open(url)
        var asked: [String] = []
        SakuraDocument.macroCloseQuestion = { message in
            asked.append(message)
            return 7
        }
        run(view, "ChgCharSet(1, 0);\r\nFileClose();")
        XCTAssertEqual(1, asked.count)
        XCTAssertTrue(asked.first?.contains("はテキストの変更は有りませんが、\n文字コードセットが変更されています。\n閉じる前に保存しますか？") ?? false,
                      asked.first ?? "")
        XCTAssertTrue(asked.first?.hasSuffix("閉じる前に保存しますか？") ?? false, "原版 STR_CHANGE_CHARSET")
    }

    func testMacroFileCloseWithoutChangesDoesNotAsk() throws {
        let (document, view) = try open(write("f5.txt", "abc"))
        var asked = 0
        SakuraDocument.macroCloseQuestion = { _ in asked += 1; return 6 }
        run(view, "FileClose();")
        XCTAssertEqual(0, asked)
        XCTAssertNil(document.fileURL)
    }
}
