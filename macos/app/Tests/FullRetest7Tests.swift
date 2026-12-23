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

    /// 文字のドラッグを始めた回数
    private var textDrags = 0
    private var savedStartDrag = EditorTextView.startDrag

    override func setUpWithError() throws {
        _ = TestCore.home
        _ = NSApplication.shared
        workDir = TestCore.home.appendingPathComponent("retest7-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: workDir, withIntermediateDirectories: true)
        savedPresent = SakuraDocument.presentReadError
        errors = []
        textDrags = 0
        savedStartDrag = EditorTextView.startDrag
        EditorTextView.startDrag = { [unowned self] _, _, _ in self.textDrags += 1 }	// 本当にはドラッグしない
        SakuraDocument.presentReadError = { [unowned self] in self.errors.append($0 as? CocoaError ?? CocoaError(.featureUnsupported)) }
    }

    override func tearDown() {
        EditorTextView.startDrag = savedStartDrag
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

    // MARK: - S28・S29：ダブルクリックなど、行番号のクリック

    /// row 行（0 から）の column 桁（半角）の字の fraction の所。column < 0 は行番号
    private func click(_ view: EditorTextView, _ row: Int, _ column: Int, count: Int = 1, fraction: CGFloat = 0.8,
                       type: NSEvent.EventType = .leftMouseDown) throws {
        let x = column < 0 ? view.textOriginX / 3 : view.textOriginX + (CGFloat(column) + fraction) * view.charWidth
        let event = try XCTUnwrap(NSEvent.mouseEvent(with: type, location: view.convert(NSPoint(x: x, y: view.lineTop(row) + view.lineHeight / 2), to: nil),
                                                     modifierFlags: [], timestamp: 0, windowNumber: view.window?.windowNumber ?? 0,
                                                     context: nil, eventNumber: 0, clickCount: count, pressure: 1))
        switch type {
        case .leftMouseDown: view.mouseDown(with: event)
        case .leftMouseDragged: view.mouseDragged(with: event)
        default: view.mouseUp(with: event)
        }
    }

    private func selected(_ view: EditorTextView) -> String? { view.selection.map { view.document.text(in: $0) } }

    func testDoubleTripleQuadrupleClick() throws {
        let (_, view) = try open(write("click.txt", "one alpha two\nsecond line\nthird\n"))
        try click(view, 0, 8)
        XCTAssertNil(selected(view))
        try click(view, 0, 8, count: 2)
        XCTAssertEqual(selected(view), "alpha", "単語の最後の字の右半分でも、その単語")
        try click(view, 0, 8, count: 3)
        XCTAssertEqual(selected(view), "one alpha two\n")
        try click(view, 0, 8, count: 4)
        XCTAssertEqual(selected(view), "one alpha two\nsecond line\nthird\n")
        try click(view, 0, 8, count: 5)
        XCTAssertNil(selected(view), "5 回目は普通のクリック")
    }

    /// ダブルクリックのまま動かすと単語の単位、トリプルクリックのままなら行の単位で広がる
    func testDragAfterDoubleAndTripleClick() throws {
        let (_, view) = try open(write("drag2.txt", "one alpha two three\nsecond line\nthird\n"))
        try click(view, 0, 5)
        try click(view, 0, 5, count: 2)
        try click(view, 0, 11, count: 2, type: .leftMouseDragged)
        XCTAssertEqual(selected(view), "alpha two")
        try click(view, 0, 1, count: 2, type: .leftMouseDragged)
        XCTAssertEqual(selected(view), "one alpha")
        try click(view, 0, 6, count: 2, type: .leftMouseDragged)
        XCTAssertEqual(selected(view), "alpha")
        try click(view, 1, 3)
        try click(view, 1, 3, count: 2)
        try click(view, 1, 3, count: 3)
        try click(view, 2, 1, count: 3, type: .leftMouseDragged)
        XCTAssertEqual(selected(view), "second line\nthird\n")
        try click(view, 0, 1, count: 3, type: .leftMouseDragged)
        XCTAssertEqual(selected(view), "one alpha two three\nsecond line\n")
        // 選択範囲の中を押して動かすと、文字のドラッグ（選択は変わらない）
        try click(view, 0, 0, fraction: 0.1)
        try click(view, 0, 2, fraction: 0.1, type: .leftMouseDragged)
        XCTAssertEqual(textDrags, 1)
        XCTAssertEqual(selected(view), "one alpha two three\nsecond line\n")
        // 選択範囲の外なら、次の普通のクリックとドラッグは文字の単位
        try click(view, 2, 1)
        XCTAssertNil(selected(view))
        try click(view, 0, 0, fraction: 0.1)
        try click(view, 0, 2, fraction: 0.1, type: .leftMouseDragged)
        XCTAssertEqual(selected(view), "on")
    }

    func testDoubleClickOpensURL() throws {
        let saved = EditorTextView.openURL
        defer { EditorTextView.openURL = saved }
        var opened: [String] = []
        EditorTextView.openURL = { opened.append($0.absoluteString); return true }
        let (_, view) = try open(write("url.txt", "see https://example.com/abc now\nme@example.com\n"))
        try click(view, 0, 10)
        try click(view, 0, 10, count: 2)
        XCTAssertEqual(opened, ["https://example.com/abc"])
        XCTAssertEqual(selected(view), "https://example.com/abc", "1 回目のクリックで選んだまま（共通設定「クリックでURLを選択する」）")
        try click(view, 1, 3)
        try click(view, 1, 3, count: 2)
        XCTAssertEqual(opened.last, "mailto:me@example.com")
        // 行末より右、URL の外では開かない
        try click(view, 1, 20)
        try click(view, 1, 20, count: 2)
        try click(view, 0, 1)
        try click(view, 0, 1, count: 2)
        XCTAssertEqual(opened.count, 2)
        XCTAssertEqual(selected(view), "see")
    }

    func testClickLineNumberSelectsRow() throws {
        let (_, view) = try open(write("rows.txt", "one\ntwo\nthree\nfour"))
        XCTAssertGreaterThan(view.textOriginX, view.charWidth, "行番号が出ている")
        try click(view, 1, -1)
        XCTAssertEqual(selected(view), "two\n")
        XCTAssertTrue(EditorTextView.same(view.caret, pos(2, 0)), "キャレットは次の行の先頭")
        try click(view, 2, -1, type: .leftMouseDragged)
        XCTAssertEqual(selected(view), "two\nthree\n")
        try click(view, 0, -1, type: .leftMouseDragged)
        XCTAssertEqual(selected(view), "one\ntwo\n")
        // 本文の中まで動かすと文字の単位
        try click(view, 2, 2, fraction: 0.1, type: .leftMouseDragged)
        XCTAssertEqual(selected(view), "two\nth")
        // 改行のない最後の行。続けてクリックしても行のまま
        try click(view, 3, -1)
        try click(view, 3, -1, count: 2)
        XCTAssertEqual(selected(view), "four")
    }

    // MARK: - S7・S8：同じ窓口に開いたときのタイトル

    func testReadOnlyMarkInSameWindow() throws {
        let (document, _) = try open(write("first.txt", "first"))
        let locked = try write("readonly.txt", "locked")
        try FileManager.default.setAttributes([.posixPermissions: 0o400], ofItemAtPath: locked.path)
        document.replace(with: locked)
        XCTAssertTrue(document.editor.unwritable)
        let window = try XCTUnwrap(document.windowControllers.first?.window)
        XCTAssertTrue(window.title.contains("(上書き禁止)"), window.title)
        document.resetToUntitled()
        XCTAssertFalse(document.editor.unwritable)
        XCTAssertFalse(window.title.contains("(上書き禁止)"), window.title)
        // 開き直したときも今の権限に合わせる
        let plain = try write("plain.txt", "plain")
        document.replace(with: plain)
        XCTAssertFalse(document.editor.unwritable)
        try FileManager.default.setAttributes([.posixPermissions: 0o400], ofItemAtPath: plain.path)
        document.reopen(encoding: document.editor.encoding, confirm: false)
        XCTAssertTrue(document.editor.unwritable)
    }

    func testCloseToUntitledClearsGrepMode() throws {
        let (document, _) = try open(write("grep.txt", "x"))
        document.resetToUntitled()
        document.isGrepMode = true
        document.grepKey = "検索した語"
        document.contentDidChange()
        let window = try XCTUnwrap(document.windowControllers.first?.window)
        XCTAssertTrue(window.title.contains("検索した語"), window.title)
        document.resetToUntitled()
        XCTAssertFalse(document.isGrepMode)
        XCTAssertFalse(window.title.contains("検索した語"), window.title)
        XCTAssertTrue(document.isAcceptLoad, "次のファイルを同じ窓口に開ける")
    }

    // MARK: - S17：開いた後の自動実行マクロ

    /// 同じ窓口に開いた・開き直した・名前を付けて保存したときも実行する（原版 CDocFileOperation::FileLoad・ReloadCurrentFile・FileSaveAs）
    func testOpenedMacroRunsOnEveryLoad() throws {
        let macro = try write("opened.js", "InsText('M');")
        let values = ["Name[011]": "", "File[011]": macro.path, "ReloadWhenExecute[011]": "1", "nMacroOnOpened": "11"]
        let before = values.keys.reduce(into: [String: String]()) { $0[$1] = EditorCore.commonSetting(section: "Macro", key: $1) ?? "" }
        _ = EditorCore.setCommonSettings(values, section: "Macro")
        defer {
            _ = EditorCore.setCommonSettings(before.merging(["nMacroOnOpened": "-1"]) { $1 }, section: "Macro")
            MacroCommands.forgetLoaded()
        }
        let (document, _) = try open(write("first.txt", "first"))
        XCTAssertEqual(document.editor.text, "Mfirst")
        document.replace(with: try write("second.txt", "second"))
        XCTAssertEqual(document.editor.text, "Msecond", "同じ窓口に開いた")
        document.reopen(encoding: document.editor.encoding, confirm: false)
        // カーソルの位置（M の後ろ）を戻してから実行する（原版 ReloadCurrentFile）
        XCTAssertEqual(document.editor.text, "sMecond", "開き直した")
        func save(_ url: URL, _ operation: NSDocument.SaveOperationType) {
            let done = expectation(description: "save")
            document.save(to: url, ofType: "public.plain-text", for: operation) { error in
                XCTAssertNil(error)
                done.fulfill()
            }
            wait(for: [done], timeout: 10)
        }
        save(try XCTUnwrap(document.fileURL), .saveOperation)
        XCTAssertEqual(document.editor.text, "sMecond", "上書き保存では実行しない")
        let third = workDir.appendingPathComponent("third.txt")
        save(third, .saveAsOperation)
        XCTAssertEqual(try String(contentsOf: third, encoding: .utf8), "sMecond")
        XCTAssertEqual(document.editor.text.filter { $0 == "M" }.count, 2, "名前を付けて保存した後：\(document.editor.text)")
    }

    // MARK: - S32：指定行へジャンプは窓口ごと

    func testJumpDialogInTwoWindows() throws {
        let (_, first) = try open(write("a.txt", "1\n2\n3\n"))
        let (_, second) = try open(write("b.txt", "1\n2\n3\n"))
        let a = try XCTUnwrap(first.window), b = try XCTUnwrap(second.window)
        first.showJumpDialog(nil)
        XCTAssertNotNil(a.attachedSheet)
        second.showJumpDialog(nil)
        let sheet = try XCTUnwrap(b.attachedSheet, "ほかの窓口で開いていても、この窓口にも出る")
        second.showJumpDialog(nil)
        XCTAssertEqual(JumpDialogController.others.count, 1, "同じ窓口には 1 つだけ")
        func find(_ view: NSView, _ id: String) -> NSView? {
            view.accessibilityIdentifier() == id ? view : view.subviews.lazy.compactMap { find($0, id) }.first
        }
        let content = try XCTUnwrap(sheet.contentView)
        try XCTUnwrap(find(content, "jumpLine") as? NSTextField).stringValue = "3"
        try XCTUnwrap(find(content, "jumpOK") as? NSButton).performClick(nil)
        XCTAssertEqual(second.caret.line, 2, "この窓口で飛ぶ")
        XCTAssertEqual(first.caret.line, 0)
        XCTAssertNil(b.attachedSheet)
        XCTAssertNotNil(a.attachedSheet, "もう一方のシートはそのまま")
        XCTAssertEqual(JumpDialogController.shared.lineNumber, 3, "前回の行番号は共通")
        // 先に開いたほうを閉じた後、もう一方の窓口でもう一度押しても 2 つ目は出ない
        second.showJumpDialog(nil)
        let other = try XCTUnwrap(b.attachedSheet)
        a.endSheet(try XCTUnwrap(a.attachedSheet))
        XCTAssertNil(a.attachedSheet)
        second.showJumpDialog(nil)
        XCTAssertEqual(b.sheets, [other])
    }
}
