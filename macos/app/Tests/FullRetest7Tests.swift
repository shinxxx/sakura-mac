// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge
import XCTest

/// 第 7 次全面重测で見つかった問題の修正の確認（S の番号は問題のリストと同じ）
final class FullRetest7Tests: XCTestCase {
    private var workDir: URL!
    private var documents: [SakuraDocument] = []
    private var savedPresent: ((Error) -> Void)!
    private var errors: [CocoaError] = []

    override func setUpWithError() throws {
        _ = TestCore.home
        _ = NSApplication.shared
        workDir = TestCore.home.appendingPathComponent("retest7-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: workDir, withIntermediateDirectories: true)
        savedPresent = SakuraDocument.presentReadError
        errors = []
        SakuraDocument.presentReadError = { [unowned self] in self.errors.append($0 as? CocoaError ?? CocoaError(.featureUnsupported)) }
    }

    override func tearDown() {
        SakuraDocument.presentReadError = savedPresent
        for document in documents {
            if let window = document.windowControllers.first?.window, let sheet = window.attachedSheet { window.endSheet(sheet) }
            document.close()
        }
        documents = []
        try? FileManager.default.removeItem(at: workDir)
    }

    private func write(_ name: String, _ text: String) throws -> URL {
        let url = workDir.appendingPathComponent(name)
        try Data(text.utf8).write(to: url)
        return url
    }

    private func open(_ url: URL) throws -> (SakuraDocument, EditorTextView) {
        let document = try SakuraDocument(contentsOf: url, ofType: "public.plain-text")
        NSDocumentController.shared.addDocument(document)
        document.makeWindowControllers()
        documents.append(document)
        document.showWindows()
        return (document, try XCTUnwrap(document.editorWindowController?.textView))
    }

    private func type(_ view: EditorTextView, _ text: String) {
        view.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
    }

    private func pos(_ line: Int, _ column: Int) -> EditorPosition { EditorPosition(line: line, column: column) }

    // MARK: - S5：読めないファイルの「開き直す」

    /// 読めなかったら知らせて、本文・ファイル名・変更の印はそのまま。上書き保存してもファイルは空にならない
    func testReopenUnreadableFileKeepsText() throws {
        let url = try write("locked.txt", "one\ntwo\n")
        let (document, view) = try open(url)
        type(view, "x")
        try FileManager.default.setAttributes([.posixPermissions: 0o200], ofItemAtPath: url.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path) }
        let encoding = document.editor.encoding
        document.reopen(encoding: ECEncodingSJIS, confirm: false)
        XCTAssertEqual(errors.map(\.code), [.fileReadNoPermission], "読めないことを知らせる")
        XCTAssertEqual(document.editor.text, "xone\ntwo\n", "本文はそのまま")
        XCTAssertEqual(document.editor.encoding, encoding)
        XCTAssertTrue(document.editor.isModified, "変更の印もそのまま")
        XCTAssertEqual(document.fileURL?.lastPathComponent, "locked.txt")
        XCTAssertTrue(document.editor.canUndo, "元に戻すもそのまま")

        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        let done = expectation(description: "save")
        document.save(to: try XCTUnwrap(document.fileURL), ofType: "public.plain-text", for: .saveOperation) { error in
            XCTAssertNil(error)
            done.fulfill()
        }
        wait(for: [done], timeout: 10)
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), "xone\ntwo\n", "0 バイトにならない")
        // 読めるようになったら開き直せる
        try Data("new\n".utf8).write(to: url)
        document.reopen(encoding: document.editor.encoding, confirm: false)
        XCTAssertEqual(document.editor.text, "new\n")
        XCTAssertEqual(errors.count, 1)
    }

    // MARK: - S15：分割したペインの間のドラッグ

    /// 上のペインで選んだ文字を下のペインの行頭へ移す：選んだ文字だけが動き、1 回の取り消しで戻る
    func testMoveTextBetweenPanes() throws {
        let (document, view) = try open(write("drag.txt", "one alpha two\nsecond\n"))
        let controller = try XCTUnwrap(document.editorWindowController)
        controller.toggleSplit(EditorTextView.splitVCode)
        let target = try XCTUnwrap(controller.panes.first { $0 !== view && $0.document === view.document && !$0.isHidden })
        view.setSelection(from: pos(0, 4), to: pos(0, 9))
        XCTAssertTrue(target.moveText("alpha", to: pos(0, 0), from: view))
        XCTAssertTrue(view.textDragMovedInside, "ドラッグの終わりにもう一度消さない")
        XCTAssertEqual(document.editor.text, "alphaone  two\nsecond\n")
        XCTAssertEqual(target.selection.map { document.editor.text(in: $0) }, "alpha", "移した文字を選択")
        XCTAssertNil(view.selection)
        XCTAssertTrue(EditorTextView.same(view.caret, pos(0, 9)), "元のペインのカーソルは消した所：\(view.caret)")
        _ = document.editor.undo()
        XCTAssertEqual(document.editor.text, "one alpha two\nsecond\n", "1 回で戻る")

        // 後ろの行へ
        view.setSelection(from: pos(0, 4), to: pos(0, 9))
        XCTAssertTrue(target.moveText("alpha", to: pos(1, 6), from: view))
        XCTAssertEqual(document.editor.text, "one  two\nsecondalpha\n")
        XCTAssertTrue(EditorTextView.same(view.caret, pos(0, 4)), "後ろに入れたときは動かない：\(view.caret)")
        _ = document.editor.undo()
        // 選択範囲の中へは動かさない
        view.setSelection(from: pos(0, 4), to: pos(0, 9))
        XCTAssertFalse(target.moveText("alpha", to: pos(0, 6), from: view))
        XCTAssertEqual(document.editor.text, "one alpha two\nsecond\n")
    }

    // MARK: - S12：「閉じて開く」のダイアログが出ている間に打った文字

    /// 確認の後で変わっていたら、もう一度確認するまで閉じない
    func testCloseAndOpenAsksAgainAfterTyping() throws {
        let (document, view) = try open(write("first.txt", "first"))
        let second = try write("second.txt", "second")
        let confirmed = document.editor.changeCount
        type(view, "typed ")
        document.closeAndOpenChosen([second], confirmed: confirmed)
        XCTAssertEqual(document.editor.text, "typed first", "黙って捨てない")
        XCTAssertEqual(document.fileURL?.lastPathComponent, "first.txt")
        XCTAssertNotNil(document.windowControllers.first?.window?.attachedSheet, "保存の確認が出る")
    }

    /// 変わっていなければそのまま開く（最初の確認で「保存しない」を選んだときも、二度は聞かない）
    func testCloseAndOpenDoesNotAskTwice() throws {
        let (document, view) = try open(write("first.txt", "first"))
        let second = try write("second.txt", "second")
        type(view, "typed ")
        document.closeAndOpenChosen([second], confirmed: document.editor.changeCount)
        XCTAssertEqual(document.editor.text, "second")
        XCTAssertEqual(document.fileURL?.lastPathComponent, "second.txt")
        XCTAssertNil(document.windowControllers.first?.window?.attachedSheet)
    }

    // MARK: - S67：縦線桁指定の長い数字

    func testVerticalLinesWithTooManyDigits() {
        let long = "12345678901234567890123"
        let limit = Int(Int32.max)
        XCTAssertEqual(VerticalLines.values(long), [limit, 0])
        XCTAssertEqual(VerticalLines.values("\(long)(\(long),\(long)),10"), [-limit, limit, limit, 10, 0])
        XCTAssertEqual(VerticalLines.values("80,\(long)"), [80, limit, 0])
        XCTAssertEqual(EditorTextView.verticalLineColumns([80, limit], wrapColumns: 120), [80])
        XCTAssertEqual(EditorTextView.verticalLineColumns([-1, limit, limit], wrapColumns: 120), [1])
    }
}
