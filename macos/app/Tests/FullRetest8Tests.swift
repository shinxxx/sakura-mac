// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import Carbon.HIToolbox
import EditorBridge
import XCTest

/// 第 8 次全面测试で見つかった問題の修正の確認（A・B・C・D の番号は問題のリストと同じ）
final class FullRetest8Tests: XCTestCase {
    private var workDir: URL!
    private var documents: [SakuraDocument] = []
    private var savedStartDrag = EditorTextView.startDrag
    private var savedMessage = EditorTextView.messageHandler
    /// 出たメッセージ
    private var messages: [String] = []
    /// 読めなくしたフォルダー（終わったら戻す）
    private var lockedFolders: [URL] = []

    override func setUpWithError() throws {
        _ = TestCore.home
        _ = NSApplication.shared
        workDir = TestCore.home.appendingPathComponent("retest8-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: workDir, withIntermediateDirectories: true)
        savedStartDrag = EditorTextView.startDrag
        EditorTextView.startDrag = { _, _, _ in }	// 本当にはドラッグしない
        savedMessage = EditorTextView.messageHandler
        messages = []
        EditorTextView.messageHandler = { [unowned self] in self.messages.append($0 ?? "（ビープ）") }
    }

    override func tearDown() {
        EditorTextView.startDrag = savedStartDrag
        EditorTextView.messageHandler = savedMessage
        for document in documents {
            document.editorWindowController?.printPreview?.close()
            if let window = document.windowControllers.first?.window, let sheet = window.attachedSheet { window.endSheet(sheet) }
            document.close()
        }
        documents = []
        for folder in lockedFolders { lock(folder, false) }
        lockedFolders = []
        try? FileManager.default.removeItem(at: workDir)
    }

    // MARK: - 補助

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
        spin(0.05)
        return (document, try XCTUnwrap(document.editorWindowController?.textView))
    }

    private func open(_ name: String, _ text: String) throws -> (SakuraDocument, EditorTextView) {
        try open(write(name, text))
    }

    private func spin(_ seconds: TimeInterval) {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end { RunLoop.main.run(mode: .default, before: min(end, Date().addingTimeInterval(0.02))) }
    }

    /// 条件が成り立つまで（最大 timeout 秒）待つ
    private func waitUntil(_ timeout: TimeInterval = 5, _ condition: () -> Bool) -> Bool {
        let end = Date().addingTimeInterval(timeout)
        while !condition() {
            if Date() >= end { return false }
            spin(0.02)
        }
        return true
    }

    private func type(_ view: EditorTextView, _ text: String) {
        view.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
    }

    private func pos(_ line: Int, _ column: Int) -> EditorPosition { EditorPosition(line: line, column: column) }
    private func selected(_ view: EditorTextView) -> String { view.selection.map { view.document.text(in: $0) } ?? "" }
    private func lines(_ count: Int, _ text: String = "alpha bravo charlie delta") -> String {
        (1 ... count).map { "row\($0) \(text)" }.joined(separator: "\n") + "\n"
    }

    private func mouse(_ type: NSEvent.EventType, _ view: NSView, _ point: NSPoint, clicks: Int = 1, flags: NSEvent.ModifierFlags = []) -> NSEvent {
        NSEvent.mouseEvent(with: type, location: view.convert(point, to: nil), modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
                           windowNumber: view.window?.windowNumber ?? 0, context: nil, eventNumber: 0, clickCount: clicks, pressure: 1)!
    }

    // MARK: - A1：終了の準備のあとで窓を片付けても落ちない

    /// ⌘Q：applicationWillTerminate の後も AppKit は窓を片付け、アウトライン・ウィンドウの大きさの記憶などが設定を読み書きする。
    /// 共有データはプロセスが終わるまで残す（前は解放していて、ドッキングしたアウトラインがあると落ちた）
    func testClosingWindowsAfterPrepareForExit() throws {
        let (document, view) = try open("exit.cpp", "int main()\n{\n}\nvoid sub()\n{\n}\n")
        CommandTable.perform(30930, from: view)	// F_OUTLINE
        XCTAssertTrue(waitUntil { view.outlinePanel?.isOpen == true }, "アウトラインを開いた")
        EditorCore.prepareForExit(savingSettings: false)
        XCTAssertTrue(EditorCore.isStarted)
        view.contentDidChange()
        view.outlinePanel?.close()
        document.close()
        documents.removeAll { $0 === document }
        spin(0.1)
        XCTAssertGreaterThan(EditorCore.typeSettings.count, 0, "設定はまだ読める")
    }

    // MARK: - A4・A5：印刷プレビュー中に文書が変わる

    private func openPreview(_ document: SakuraDocument) throws -> PrintPreviewController {
        let controller = try XCTUnwrap(document.editorWindowController)
        controller.togglePrintPreview()
        return try XCTUnwrap(controller.printPreview)
    }

    /// プレビューのページの文字（行の先頭の「row数字」だけ）
    private func rows(_ preview: PrintPreviewController) -> [String] {
        preview.previewView.page?.runs.map(\.text).filter { $0.hasPrefix("row") }.map { String($0.prefix { $0 != " " }) } ?? []
    }

    /// 文書が短くなったら、ページを移るとき・知らせが来たときに作り直す（前は なくなった行を描こうとして落ちた）
    func testPreviewIsRebuiltWhenTheTextGetsShorter() throws {
        let (document, _) = try open("preview.txt", lines(400))
        let preview = try openPreview(document)
        let count = preview.pageCount
        XCTAssertGreaterThan(count, 3)
        preview.goPage(1)
        XCTAssertFalse(rows(preview).isEmpty)
        let before = try XCTUnwrap(preview.layout)
        XCTAssertFalse(before.isStale)

        // 知らせのない変更（核心库を直接）→ 次頁
        document.editor.delete(EditorRange(from: pos(10, 0), to: pos(400, 0)))
        XCTAssertTrue(before.isStale)
        XCTAssertTrue(before.page(1, view: document.editorWindowController!.textView.expandParameterView).runs.isEmpty, "前の排版からは何も描かない")
        preview.page.onButton?("IDC_BUTTON_NEXTPAGE")
        XCTAssertEqual(preview.pageCount, 1)
        XCTAssertEqual(preview.currentPage, 0)
        XCTAssertEqual(rows(preview), (1 ... 10).map { "row\($0)" })
        XCTAssertEqual(preview.page.text("IDC_STATIC_PAGENUM"), "1/1頁")

        // 知らせのある変更：今のページもすぐ新しくなる
        document.editor.delete(EditorRange(from: pos(5, 0), to: pos(10, 0)))
        document.contentDidChange()
        XCTAssertEqual(rows(preview), (1 ... 5).map { "row\($0)" })
        XCTAssertFalse(preview.layout?.isStale ?? true)
    }

    /// 開いている間は、ファイルの更新を調べない（原版 CAutoReloadAgent::_ToDoChecking）。閉じたらまた調べる
    func testPreviewDoesNotCheckForFileUpdates() throws {
        let savedActive = FileSafetyAgent.isActiveWindow
        defer { FileSafetyAgent.isActiveWindow = savedActive }
        FileSafetyAgent.isActiveWindow = { _ in true }
        let savedCheck = Ini.common.string("bCheckFileTimeStamp")
        defer { Ini.common.set("bCheckFileTimeStamp", savedCheck ?? "1") }
        Ini.common.set("bCheckFileTimeStamp", "1")
        let (document, _) = try open("watch.txt", lines(200))
        XCTAssertTrue(document.fileSafety.toDoChecking())
        let preview = try openPreview(document)
        XCTAssertFalse(document.fileSafety.toDoChecking())
        preview.close()
        XCTAssertTrue(document.fileSafety.toDoChecking())
    }

    /// マクロ：プレビュー中は印刷プレビューのほかの命令は受け付けない（原版 HandleCommand）。もう一度 PrintPreview で閉じる
    func testCommandsAreRefusedDuringPreview() throws {
        let text = lines(200)
        let (document, view) = try open("macro.txt", text)
        XCTAssertTrue(MacroHost.handleCommand(30151, [], view: view))
        let preview = try XCTUnwrap(document.editorWindowController?.printPreview)
        XCTAssertTrue(view.isPrintPreview)
        for (code, args) in [(30401, []), (30221, []), (MacroHost.Code.insText, ["INSERTED"]), (MacroHost.Code.wchar, ["65"]),
                             (MacroHost.Code.replaceAll, ["row", "X", "0"])] as [(Int, [String])] {
            XCTAssertTrue(MacroHost.handleCommand(code, args, view: view), "\(code)")
            XCTAssertEqual(document.editor.text, text, "\(code)")
        }
        CommandTable.perform(30221, from: view)	// F_DELETE
        XCTAssertEqual(document.editor.text, text)
        // HandleCommand を通らない命令は動く
        XCTAssertTrue(MacroHost.handleCommand(MacroHost.Code.statusMsg, ["hello"], view: view))
        XCTAssertEqual(MacroHost.handleFunction(MacroHost.Code.getLineCount, [.int(0)], view: view)?.intValue, 200)
        for number in 0 ..< preview.pageCount { preview.goPage(number) }
        XCTAssertTrue(MacroHost.handleCommand(30151, [], view: view))
        XCTAssertNil(document.editorWindowController?.printPreview, "もう一度でプレビューを閉じる")
        XCTAssertFalse(view.isPrintPreview)
        XCTAssertTrue(MacroHost.handleCommand(MacroHost.Code.insText, ["A"], view: view))
        XCTAssertEqual(document.editor.text, "A" + text)
    }

    /// 「検索」「置換」はプレビューの間隠して、閉じたら戻す（原版 PrintPreviewModeONOFF）。閉じていたものは出さない
    func testSearchWindowsAreHiddenDuringPreview() throws {
        let (document, view) = try open("find.txt", lines(200))
        view.showFindPanel(nil)
        let find = try XCTUnwrap(view.findPanel?.window)
        view.showReplacePanel(nil)
        let replace = try XCTUnwrap(view.replacePanel?.window)
        XCTAssertTrue(find.isVisible && replace.isVisible)
        var preview = try openPreview(document)
        XCTAssertFalse(find.isVisible)
        XCTAssertFalse(replace.isVisible)
        preview.close()
        XCTAssertTrue(find.isVisible)
        XCTAssertTrue(replace.isVisible)
        view.findPanel?.close()
        preview = try openPreview(document)
        preview.close()
        XCTAssertFalse(find.isVisible, "閉じていた「検索」は出さない")
        XCTAssertTrue(replace.isVisible)
        view.replacePanel?.close()
    }

    // MARK: - A8：選択範囲のドラッグの絵

    /// 絵は見えている所だけ（前は選択した全部の行を描いて、1000 行で約 210 MB 使った）。運ぶ文字は全部
    func testDragImageCoversOnlyTheVisiblePart() throws {
        let text = lines(3000)
        let (_, view) = try open("drag.txt", text)
        var item: NSDraggingItem?
        EditorTextView.startDrag = { _, i, _ in item = i }
        for top in [0, 1500] {
            view.setSelection(from: pos(0, 0), to: pos(3000, 0))
            view.scrollRow(toTop: top)
            spin(0.02)
            let point = NSPoint(x: view.textOriginX + view.charWidth * 6, y: view.visibleRect.minY + view.lineHeight * 2.5)
            item = nil
            view.mouseDown(with: mouse(.leftMouseDown, view, point))
            view.mouseDragged(with: mouse(.leftMouseDragged, view, NSPoint(x: point.x + 8, y: point.y)))
            let frame = try XCTUnwrap(item?.draggingFrame, "ドラッグが始まった（\(top) 行目から）")
            XCTAssertGreaterThan(frame.height, view.lineHeight * 3)
            XCTAssertTrue(view.visibleRect.insetBy(dx: -1, dy: -1).contains(frame), "\(frame) は見えている所 \(view.visibleRect) の中")
            XCTAssertEqual((item?.item as? NSString)?.length ?? -1, (text as NSString).length, "文字は全部")
            view.mouseUp(with: mouse(.leftMouseUp, view, point))
        }
        XCTAssertEqual(EditorTextView.dragImageFrame(NSRect(x: 0, y: 900, width: 10, height: 10), visible: NSRect(x: 0, y: 0, width: 100, height: 100),
                                                     around: NSPoint(x: 3, y: 4), lineHeight: 12), NSRect(x: 3, y: 4, width: 1, height: 12))
    }

    // MARK: - B1：保存した後の「変更あり」の点

    /// 閉じるボタンの点（NSWindow.isDocumentEdited）は、上書き保存・名前を付けて保存・すべて上書き保存の後に消える
    func testEditedDotDisappearsAfterSaving() throws {
        let (document, view) = try open("dot.txt", "first\nsecond\n")
        let window = try XCTUnwrap(view.window)
        XCTAssertFalse(window.isDocumentEdited)
        type(view, "A")
        XCTAssertTrue(window.isDocumentEdited)
        document.save(nil)
        XCTAssertTrue(waitUntil { !document.isDocumentEdited }, "保存できた")
        XCTAssertTrue(waitUntil { !window.isDocumentEdited }, "上書き保存で点が消える")
        XCTAssertFalse(window.title.contains("(更新)"), window.title)
        view.undo(nil)
        XCTAssertTrue(window.isDocumentEdited, "保存したものと違う")
        view.redo(nil)
        XCTAssertFalse(window.isDocumentEdited, "保存したものと同じ")

        type(view, "B")
        let done = expectation(description: "save as")
        document.save(to: workDir.appendingPathComponent("dot2.txt"), ofType: "public.plain-text", for: .saveAsOperation) { error in
            XCTAssertNil(error)
            done.fulfill()
        }
        wait(for: [done], timeout: 10)
        XCTAssertFalse(window.isDocumentEdited, "名前を付けて保存")
        type(view, "C")
        XCTAssertTrue(window.isDocumentEdited)
        document.saveQuietly(nil)	// すべて上書き保存（SakuraDocumentController.saveAllQuietly）が文書ごとに呼ぶもの
        XCTAssertTrue(waitUntil { !window.isDocumentEdited }, "すべて上書き保存")
        XCTAssertEqual(try String(contentsOf: workDir.appendingPathComponent("dot2.txt"), encoding: .utf8), document.editor.text)
    }

    // MARK: - B2：macOS の標準のキー

    private func key(_ code: Int, _ characters: String, _ flags: NSEvent.ModifierFlags = []) -> NSEvent {
        NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil, characters: characters,
                         charactersIgnoringModifiers: characters, isARepeat: false, keyCode: UInt16(code))!
    }
    private func run(_ view: EditorTextView, _ selectors: String...) { for s in selectors { view.doCommand(by: Selector(s)) } }

    /// macOS がキーを変える選択子（StandardKeyBinding.dict）のうち、前は何も起きなかったもの。1 行の決まりは「キー・選択子・結果の行・キャレット」
    func testStandardMacKeys() throws {
        let body = (1 ... 200).map { "row\($0) alpha bravo charlie" }.joined(separator: "\n") + "\n"
        let url = try write("keys.txt", body)
        let line = 99, column = 14, length = "row100 alpha bravo charlie".count	// row100 alpha b|ravo charlie
        func check(_ name: String, _ selectors: [String], _ text: String, _ caret: (Int, Int), selected chosen: String = "", select: Int? = nil) throws {
            let (document, view) = try open(url)
            view.setCaret(pos(line, column))
            view.scrollCaretToVisible()
            if let select { view.setSelection(from: pos(line, column), to: pos(line, column + select)) }
            for s in selectors { view.doCommand(by: Selector(s)) }
            let now = view.document.text.components(separatedBy: "\n")[line]
            XCTAssertEqual(now, text, name)
            XCTAssertEqual("\(view.caret.line):\(view.caret.column)", "\(caret.0):\(caret.1)", name)
            XCTAssertEqual(selected(view), chosen, name)
            document.close()
            documents.removeAll { $0 === document }
        }
        let same = "row100 alpha bravo charlie"
        let page = try { () throws -> Int in
            let (document, view) = try open(url)
            defer { document.close(); documents.removeAll { $0 === document } }
            return view.viewRowCount - 1
        }()
        XCTAssertGreaterThan(page, 5)
        try check("PageUp・⌃↑", ["scrollPageUp:"], same, (line - page, column))
        try check("PageDown・⌃↓", ["scrollPageDown:"], same, (line + page, column))
        try check("Home", ["scrollToBeginningOfDocument:"], same, (line, 0))
        try check("End", ["scrollToEndOfDocument:"], same, (line, length))
        try check("⌃B", ["moveBackward:"], same, (line, column - 1))
        try check("⌃F", ["moveForward:"], same, (line, column + 1))
        try check("⌃⇧B", ["moveBackwardAndModifySelection:"], same, (line, column - 1), selected: "b")
        try check("⌃⇧F", ["moveForwardAndModifySelection:"], same, (line, column + 1), selected: "r")
        try check("⌥↑ 2 回", ["moveBackward:", "moveToBeginningOfParagraph:", "moveBackward:", "moveToBeginningOfParagraph:"], same, (line - 1, 0))
        try check("⌥↓ 2 回", ["moveForward:", "moveToEndOfParagraph:", "moveForward:", "moveToEndOfParagraph:"], same, (line + 1, length))
        try check("⌥⌫", ["deleteWordBackward:"], "row100 alpha ravo charlie", (line, column - 1))
        try check("⌥⌦", ["deleteWordForward:"], "row100 alpha bcharlie", (line, column))
        try check("⌘⌫", ["deleteToBeginningOfLine:"], "ravo charlie", (line, 0))
        try check("⌃K", ["deleteToEndOfParagraph:"], "row100 alpha b", (line, column))
        try check("⌃K 2 回：改行も消す", ["deleteToEndOfParagraph:", "deleteToEndOfParagraph:"], "row100 alpha brow101 alpha bravo charlie", (line, column))
        try check("⌃⌫", ["deleteBackwardByDecomposingPreviousCharacter:"], "row100 alpha ravo charlie", (line, column - 1))
        // 選択があれば選択だけ（macOS の文字の入力欄と同じ）
        for name in ["deleteWordBackward:", "deleteWordForward:", "deleteToBeginningOfLine:", "deleteToEndOfParagraph:", "deleteBackwardByDecomposingPreviousCharacter:"] {
            try check("選択して \(name)", [name], "row100 alpha bo charlie", (line, column), select: 3)
        }
        try check("⌃K・⌃Y", ["deleteToEndOfParagraph:", "yank:"], same, (line, length))
        try check("⌃K・⌃K・⌃Y：続けて消した分は全部戻る", ["deleteToEndOfParagraph:", "deleteToEndOfParagraph:", "yank:"], same, (line + 1, 0))
        try check("⌃T", ["transpose:"], "row100 alpha rbavo charlie", (line, column + 1))
        try check("⌃T（選択中は何もしない）", ["transpose:"], same, (line, column + 3), selected: "rav", select: 3)
        try check("行末の ⌃T", ["moveToEndOfLine:", "transpose:"], "row100 alpha bravo charlei", (line, length))
        try check("行頭の ⌃T", ["moveToBeginningOfLine:", "transpose:"], same, (line, 0))
        try check("⌥Return", ["insertNewlineIgnoringFieldEditor:"], "row100 alpha b", (line + 1, 0))
        try check("⌃Return", ["insertLineBreak:"], "row100 alpha b", (line + 1, 0))
        try check("⌃O", ["insertNewlineIgnoringFieldEditor:", "moveBackward:"], "row100 alpha b", (line, column))
        try check("⌥Tab", ["insertTabIgnoringFieldEditor:"], "row100 alpha b\travo charlie", (line, column + 1))
        try check("⌃\"", ["insertDoubleQuoteIgnoringSubstitution:"], "row100 alpha b\"ravo charlie", (line, column + 1))
        try check("⌃'", ["insertSingleQuoteIgnoringSubstitution:"], "row100 alpha b'ravo charlie", (line, column + 1))
    }

    /// 書き換えるキーは 1 回で取り消せる。ビューモードでは何もしない
    func testStandardMacKeysUndoAndViewMode() throws {
        let editing = ["deleteWordBackward:", "deleteWordForward:", "deleteToBeginningOfLine:", "deleteToEndOfParagraph:", "deleteBackwardByDecomposingPreviousCharacter:",
                       "transpose:", "yank:", "insertNewlineIgnoringFieldEditor:", "insertLineBreak:", "insertTabIgnoringFieldEditor:",
                       "insertDoubleQuoteIgnoringSubstitution:", "insertSingleQuoteIgnoringSubstitution:"]
        let text = "one two three\nfour five six\n"
        let (document, view) = try open("undo.txt", text)
        view.setCaret(pos(0, 5))
        run(view, "deleteToEndOfParagraph:")	// ⌃Y のために覚えさせる
        view.undo(nil)
        XCTAssertEqual(document.editor.text, text)
        for name in editing {
            view.setCaret(pos(1, 6))
            run(view, name)
            XCTAssertNotEqual(document.editor.text, text, name)
            view.undo(nil)
            XCTAssertEqual(document.editor.text, text, "\(name)：1 回で取り消せる")
        }
        document.editor.viewMode = true
        for name in editing {
            view.setCaret(pos(1, 6))
            run(view, name)
            XCTAssertEqual(document.editor.text, text, "ビューモードの \(name)")
        }
    }

    /// ⌃T を記録したキーマクロを実行すると同じ結果になる
    func testTransposeIsRecordedAsEquivalentCommands() throws {
        for (column, want) in [(2, "acbdef"), (6, "abcdfe")] {
            let (document, view) = try open("rec\(column).txt", "abcdef\nabcdef\n")
            view.setCaret(pos(0, column))
            KeyMacroRecorder.shared.start(in: view.window)
            run(view, "transpose:")
            KeyMacroRecorder.shared.stop()
            XCTAssertEqual(document.editor.text, want + "\nabcdef\n")
            let at = view.caret.column
            view.setCaret(pos(1, column))
            for call in KeyMacroRecorder.shared.calls { XCTAssertTrue(MacroHost.handleCommand(call.code, call.args.map(\.text), view: view)) }
            XCTAssertEqual(document.editor.text, want + "\n" + want + "\n")
            XCTAssertEqual(view.caret.column, at)
            KeyMacroRecorder.shared.calls = []
        }
    }

    /// Home・End（MacBook は fn＋← →）：原版と同じ行頭・行末。⇧ で選択、⌘ でファイルの先頭・最後
    func testHomeAndEndKeys() throws {
        let (document, view) = try open("home.txt", lines(50))
        let home = Int(kVK_Home), end = Int(kVK_End), h = "\u{F729}", e = "\u{F72B}"
        let length = document.editor.lineLength(at: 20)
        let cases: [(String, NSEvent, EditorPosition, Int)] = [
            ("Home", key(home, h, .function), pos(20, 0), 0), ("End", key(end, e, .function), pos(20, length), 0),
            ("⇧Home", key(home, h, [.function, .shift]), pos(20, 0), 5), ("⇧End", key(end, e, [.function, .shift]), pos(20, length), length - 5),
            ("⌘Home", key(home, h, [.function, .command]), pos(0, 0), 0), ("⌘End", key(end, e, [.function, .command]), document.editor.endPosition, 0),
        ]
        for (name, event, want, count) in cases {
            view.setCaret(pos(20, 5))
            XCTAssertTrue(view.handleKeyBeforeInputMethod(event), name)
            XCTAssertEqual("\(view.caret.line):\(view.caret.column)", "\(want.line):\(want.column)", name)
            XCTAssertEqual(selected(view).utf16.count, count, name)
        }
        XCTAssertNil(KeyCommands.stroke(keyCode: UInt16(kVK_Home), charactersIgnoringModifiers: h, flags: [.option], scheme: .mac), "⌥Home は macOS と同じく何もしない")
        XCTAssertNil(KeyCommands.stroke(keyCode: UInt16(kVK_PageUp), charactersIgnoringModifiers: "\u{F72C}", flags: [], scheme: .mac), "PageUp は macOS の選択子から")
    }

    // MARK: - B18：最初に選んだ単語・行は、⇧ で広げても選んだまま

    /// 原版 ChangeSelectAreaByCurrentCursorTEST：選択の起点は範囲（単語・行）。キャレットがその前へ行けば範囲の終わりから、後ろへ行けば始めから
    func testExtendingKeepsTheFirstWordOrLine() throws {
        let (_, view) = try open("base.txt", (0 ..< 12).map { "\($0)aaa bbb ccc ddd" }.joined(separator: "\n") + "\n")
        func at(_ line: Int, _ column: Int) -> NSPoint {
            NSPoint(x: view.textOriginX + view.charWidth * (CGFloat(column) + 0.3), y: view.lineTop(line) + view.lineHeight / 2)
        }
        func click(_ point: NSPoint, clicks: Int = 1, flags: NSEvent.ModifierFlags = []) {
            for n in 1 ... clicks {
                view.mouseDown(with: mouse(.leftMouseDown, view, point, clicks: n, flags: flags))
                view.mouseUp(with: mouse(.leftMouseUp, view, point, clicks: n, flags: flags))
            }
        }
        /// 「5bbb」の行（5 行目）の「bbb」をダブルクリック
        func word() { click(at(5, 6), clicks: 2); XCTAssertEqual(selected(view), "bbb") }
        word()
        run(view, "moveToBeginningOfLineAndModifySelection:")
        XCTAssertEqual(selected(view), "5aaa bbb", "⇧行頭")
        run(view, "moveToEndOfLineAndModifySelection:")
        XCTAssertEqual(selected(view), "bbb ccc ddd", "反対側へ：単語の始めから")
        word()
        run(view, "moveUpAndModifySelection:")
        XCTAssertEqual(selected(view), " ccc ddd\n5aaa bbb", "⇧↑")
        word()
        run(view, "moveLeftAndModifySelection:")
        XCTAssertEqual(selected(view), "bb", "単語の中では始めから")
        word()
        click(at(5, 2), flags: .shift)
        XCTAssertEqual(selected(view), "aa bbb", "⇧クリック（前）")
        word()
        click(at(5, 10), flags: .shift)
        XCTAssertEqual(selected(view), "bbb c", "⇧クリック（後ろ）")
        // 行番号：6 行目を選んで、2 行目を ⇧クリック
        let gutter = view.textOriginX / 2
        click(NSPoint(x: gutter, y: at(6, 0).y))
        XCTAssertEqual(selected(view), "6aaa bbb ccc ddd\n")
        click(NSPoint(x: gutter, y: at(2, 0).y), flags: .shift)
        XCTAssertEqual(view.selection.map { "\($0.from.line):\($0.from.column)-\($0.to.line):\($0.to.column)" }, "2:0-7:0", "2〜6 行目")
        // 1 行選択（F_SELECTLINE）
        view.setCaret(pos(4, 3))
        CommandTable.perform(30403, from: view)
        run(view, "moveUpAndModifySelection:", "moveUpAndModifySelection:")
        XCTAssertEqual(view.selection.map { "\($0.from.line):\($0.from.column)-\($0.to.line):\($0.to.column)" }, "3:0-5:0", "1 行選択の後の ⇧↑ 2 回")
    }

    /// 検索で見つけた後：起点は見つけた文字の始め（原版 SetSelectArea）
    func testExtendingAfterSearchStartsAtTheMatch() throws {
        let text = "one two three four\n"
        let (document, view) = try open("search.txt", text)
        func search() {
            view.setCaret(pos(0, 0))
            view.setSearchKey("three", options: EditorSearchOptions())
            view.searchNextCommand()
            XCTAssertEqual(selected(view), "three")
            XCTAssertEqual(view.caret.column, 8)
        }
        search()
        run(view, "moveToEndOfLineAndModifySelection:")
        XCTAssertEqual(selected(view), "three four")
        search()
        run(view, "moveLeftAndModifySelection:")
        XCTAssertEqual(selected(view), " ", "左へ：見つけた文字は入らない")
        search()
        CommandTable.perform(30230, from: view)	// 単語の左端まで削除
        XCTAssertEqual(document.editor.text, "one three four\n", "前の単語だけ消える")
        view.undo(nil)
        XCTAssertEqual(document.editor.text, text)
        search()
        run(view, "deleteWordBackward:")	// ⌥⌫ は選択だけ
        XCTAssertEqual(document.editor.text, "one two  four\n")
    }

    // MARK: - B3：マウスカーソルの形

    func testPointerShapes() throws {
        let (document, view) = try open("pointer.txt", "alpha bravo charlie\nsee https://example.com/a.html here\n")
        func at(_ line: Int, _ column: CGFloat) -> NSPoint {
            NSPoint(x: view.textOriginX + view.charWidth * (column + 0.3), y: view.lineTop(line) + view.lineHeight / 2)
        }
        XCTAssertEqual(view.pointerShape(at: at(0, 7)), .text)
        XCTAssertEqual(view.pointerShape(at: NSPoint(x: view.textOriginX / 2, y: at(0, 0).y)), .lineNumber)
        XCTAssertEqual(view.pointerShape(at: at(1, 10)), .link)
        XCTAssertEqual(view.pointerShape(at: at(1, 1)), .text, "URL の前")
        XCTAssertEqual(view.pointerShape(at: at(1, 50)), .text, "行の右の何もない所")
        XCTAssertEqual(view.pointerShape(at: at(8, 10)), .text, "最後の行の下の何もない所")
        view.setSelection(from: pos(0, 6), to: pos(0, 11))
        XCTAssertEqual(view.pointerShape(at: at(0, 8)), .selection, "ドラッグできる")
        XCTAssertEqual(view.pointerShape(at: at(0, 14)), .text)
        document.editor.viewMode = true
        XCTAssertEqual(view.pointerShape(at: at(0, 14)), .text)
        document.editor.viewMode = false
        view.clearSelection()
        view.isearchEnter(.normal, forward: true)
        XCTAssertEqual(view.pointerShape(at: at(0, 7)), .searchForward)
        view.isearchExit()
        view.isearchEnter(.normal, forward: false)
        XCTAssertEqual(view.pointerShape(at: at(0, 7)), .searchBackward)
        view.isearchExit()
        XCTAssertEqual(view.pointerShape(at: at(0, 7)), .text)
        // 実際に形が変わる（いちばん外のウィンドウで動かしたとき）
        XCTAssertEqual(EditorTextView.pointer(.text), .iBeam)
        XCTAssertEqual(EditorTextView.pointer(.link), .pointingHand)
        XCTAssertEqual(EditorTextView.pointer(.selection), .arrow)
        for (point, shape) in [(at(0, 7), EditorTextView.PointerShape.text), (at(1, 10), .link), (NSPoint(x: view.textOriginX / 2, y: at(0, 0).y), .lineNumber)] {
            NSCursor.crosshair.set()
            view.mouseMoved(with: mouse(.mouseMoved, view, point, clicks: 0))
            XCTAssertEqual(NSCursor.current, EditorTextView.pointer(shape), "\(shape)")
        }
    }

    /// 原版の光标（.cur）：行番号の右向きの矢印（1 bpp）、インクリメンタルサーチの双眼鏡（4 bpp）
    func testOriginalPointerImages() throws {
        for (name, x, y, colors) in [("cursor_rvarrow", 11, 0, Set<UInt32>([0, 0xffffff])), ("cursor_isf", 7, 14, [0, 0xffffff, 0xff0000, 0x800000]), ("cursor_isb", 7, 1, [0, 0xffffff, 0xff0000, 0x800000])] {
            let url = try XCTUnwrap(Bundle(for: EditorTextView.self).url(forResource: name, withExtension: "cur"), name)
            let cursor = try XCTUnwrap(WindowsCursor(data: Data(contentsOf: url)), name)
            XCTAssertEqual([cursor.width, cursor.height, cursor.hotSpotX, cursor.hotSpotY], [32, 32, x, y], name)
            XCTAssertEqual(Set(cursor.colors.joined().compactMap { $0 }), colors, name)
            XCTAssertNil(cursor.colors[31][31], "\(name)：透明な所")
            XCTAssertNotNil(EditorTextView.originalCursor(name), name)
        }
        let arrow = try XCTUnwrap(WindowsCursor(data: Data(contentsOf: XCTUnwrap(Bundle(for: EditorTextView.self).url(forResource: "cursor_rvarrow", withExtension: "cur")))))
        XCTAssertEqual(arrow.pixels[0].prefix(13).map { $0 == nil ? " " : ($0 == true ? "." : "#") }.joined(), "          ## ", "右向き：先が右")
        XCTAssertNil(EditorTextView.originalCursor("no_such_cursor"))
    }

    // MARK: - B5：1 行の欄に改行のある文字を貼り付ける

    private func find(_ id: String, in view: NSView?) -> NSView? {
        guard let view else { return nil }
        if view.accessibilityIdentifier() == id { return view }
        for child in view.subviews { if let hit = find(id, in: child) { return hit } }
        return nil
    }

    /// 貼り付けと同じ道（NSTextView.readSelection）で入れる。共用のクリップボードは使わない
    @discardableResult
    private func paste(_ text: String, into field: NSTextField, replacing range: NSRange? = nil) throws -> String {
        let board = NSPasteboard(name: .init("SakuraFullRetest8"))
        defer { board.releaseGlobally() }
        board.clearContents()
        board.setString(text, forType: .string)
        field.window?.makeFirstResponder(field)
        let editor = try XCTUnwrap(field.currentEditor() as? NSTextView)
        if let range { editor.setSelectedRange(range) } else { editor.selectAll(nil) }
        XCTAssertTrue(editor.readSelection(from: board, type: .string))
        return field.stringValue
    }

    func testPastingLinesIntoSearchFields() throws {
        let (document, view) = try open("fields.txt", "abc def\nxyz abc\nabc\nend\n")
        view.showFindPanel(nil)
        let find = try XCTUnwrap(view.findPanel)
        let text = try XCTUnwrap(self.find("findText", in: find.window?.contentView) as? NSTextField)
        for (paste, want) in [("xyz abc\n", "xyz abc"), ("xyz abc\r\n", "xyz abc"), ("abc def\nxyz abc", "abc def"), ("xyz abc", "xyz abc"), ("a\u{2028}b", "a"), ("\nabc", "")] {
            XCTAssertEqual(try self.paste(paste, into: text), want, paste.debugDescription)
        }
        text.stringValue = "[12345]"
        XCTAssertEqual(try self.paste("one\ntwo", into: text, replacing: NSRange(location: 3, length: 2)), "[12one5]", "途中に貼り付ける")
        try self.paste("xyz abc\r\n", into: text)
        find.searchNext(nil)
        XCTAssertEqual(selected(view), "xyz abc", "行ごとコピーした文字を貼り付けて検索できる")
        find.close()

        view.showReplacePanel(nil)
        let replace = try XCTUnwrap(view.replacePanel)
        try self.paste("abc\n", into: XCTUnwrap(self.find("replaceText", in: replace.window?.contentView) as? NSTextField))
        try self.paste("X\n", into: XCTUnwrap(self.find("replaceText2", in: replace.window?.contentView) as? NSTextField))
        replace.replaceAll(nil)
        XCTAssertEqual(document.editor.text, "X def\nxyz X\nX\nend\n")
        replace.close()
    }

    /// ほかの 1 行の欄も同じ（ツールバーの検索ボックス・設定画面・Grep・入力ダイアログ）
    func testEverySingleLineFieldDropsLaterLines() throws {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 200), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let bar = EditorToolbarView(items: [.button(code: EditorToolbarView.searchBox, icon: 0)], flat: true)
        window.contentView?.addSubview(bar)
        XCTAssertEqual(try paste("one\ntwo", into: XCTUnwrap(bar.searchBox)), "one", "ツールバーの検索ボックス")
        let search = SingleLineSearchField(frame: NSRect(x: 0, y: 100, width: 200, height: 24))
        window.contentView?.addSubview(search)
        XCTAssertEqual(try paste("one\ntwo", into: search), "one", "ヘルプの検索")
        for resource in ["CommonSettingsDialogs", "TypeSettingsDialogs"] {
            let dialogs = try XCTUnwrap(PropDialogs.load(resource))
            var count = 0, many = 0
            func check(_ view: NSView, _ page: String) {
                if let field = view as? NSTextField, field.isEditable {
                    if field.cell?.wraps == true {
                        many += 1
                    } else {
                        XCTAssertTrue(field is SingleLineTextField || field is SingleLineComboBox, "\(page)：\(field.accessibilityIdentifier())")
                        count += 1
                    }
                }
                for child in view.subviews { check(child, page) }
            }
            for definition in dialogs.pages + (dialogs.dialogs ?? []) { check(PropPage(definition: definition).view, definition.dialog) }
            XCTAssertGreaterThan(count, 20, resource)
            XCTAssertLessThan(many, 4, "\(resource)：何行も書ける欄は少しだけ")
        }
    }

    // MARK: - B6：分割した窓口のドッキングしたアウトライン

    private func dockTitles(_ view: NSView?) -> Int {
        guard let view else { return 0 }
        return (view is OutlineDockView ? 1 : 0) + view.subviews.map(dockTitles).reduce(0, +)
    }

    /// 「ドッキング配置を同期」のとき、同じ窓口のほかのペインがもう一つパネルを作って、見えているパネルが操作できなくなっていた
    func testDockedOutlineWorksInSplitWindow() throws {
        let keys = ["nOutlineDockSet", "bOutlineDockSync", "bOutlineDockDisp", "eOutlineDockSide", "bFunclistSetFocusOnJump"]
        let saved = keys.reduce(into: [String: String]()) { $0[$1] = EditorCore.commonSetting(section: "Common", key: $1) ?? "" }
        defer { _ = EditorCore.setCommonSettings(saved, section: "Common") }
        _ = EditorCore.setCommonSettings(["nOutlineDockSet": "0", "bOutlineDockSync": "1", "bOutlineDockDisp": "0", "eOutlineDockSide": "1", "bFunclistSetFocusOnJump": "0"], section: "Common")
        let source = (1 ... 12).map { "void func\($0)()\n{\n\tint a;\n}\n" }.joined()
        for (name, split) in [("分割なし", 0), ("上下", 31310), ("左右", 31311), ("縦横", 31312)] {
            let (document, first) = try open("dock\(split).cpp", source)
            let controller = try XCTUnwrap(document.editorWindowController)
            controller.window?.orderFront(nil)
            if split != 0 { CommandTable.perform(split, from: first) }
            for (kind, code) in [("アウトライン", 30930), ("ブックマークの一覧", 30974)] {
                let view = controller.textView
                for round in 1 ... 2 {
                    CommandTable.perform(code, from: view)
                    let panel = try XCTUnwrap(view.outlinePanel, "\(name)・\(kind)・\(round) 回目：開いた")
                    XCTAssertTrue(panel.isOpen && panel.isDocking, name)
                    XCTAssertEqual(dockTitles(controller.window?.contentView), 1, "\(name)：パネルは一つ")
                    XCTAssertTrue(panel.dockView?.window === controller.window, "\(name)：見えているのは今のパネル")
                    XCTAssertTrue(panel.view === view, "\(name)：相手は作業中のペイン")
                    panel.close()
                    XCTAssertNil(view.outlinePanel, name)
                    XCTAssertEqual(dockTitles(controller.window?.contentView), 0, "\(name)・\(kind)・\(round) 回目：閉じた")
                }
            }
            document.close()
            documents.removeAll { $0 === document }
        }
    }

    /// 同期はほかの窓口には効いたまま：開くと両方で開き、閉じると両方で閉じる
    func testDockedOutlineStillSyncsToOtherWindows() throws {
        let keys = ["nOutlineDockSet", "bOutlineDockSync", "bOutlineDockDisp", "eOutlineDockSide"]
        let saved = keys.reduce(into: [String: String]()) { $0[$1] = EditorCore.commonSetting(section: "Common", key: $1) ?? "" }
        defer { _ = EditorCore.setCommonSettings(saved, section: "Common") }
        _ = EditorCore.setCommonSettings(["nOutlineDockSet": "0", "bOutlineDockSync": "1", "bOutlineDockDisp": "0", "eOutlineDockSide": "1"], section: "Common")
        let (a, first) = try open("sync1.cpp", "void a()\n{\n}\n"), (b, second) = try open("sync2.cpp", "void b()\n{\n}\n")
        for document in [a, b] { document.editorWindowController?.window?.orderFront(nil) }
        CommandTable.perform(31312, from: second)
        CommandTable.perform(30930, from: first)
        XCTAssertEqual(dockTitles(a.editorWindowController?.window?.contentView), 1)
        XCTAssertEqual(dockTitles(b.editorWindowController?.window?.contentView), 1, "ほかの窓口でも開く（一つだけ）")
        first.outlinePanel?.close()
        XCTAssertEqual(dockTitles(a.editorWindowController?.window?.contentView), 0)
        XCTAssertEqual(dockTitles(b.editorWindowController?.window?.contentView), 0, "ほかの窓口でも閉じる")
    }

    // MARK: - B20・B21・B22：沙盒でフォルダーの許可を求める・取り戻す（本物の沙盒では界面测试 Retest8FixUITests が確かめる）

    /// 許可のないフォルダー（一覧も中のファイルも読めない。ファイルがあることだけは分かる：沙盒と同じ）
    private func lockedFolder(_ name: String, _ files: [String: Data]) throws -> URL {
        let folder = workDir.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for (file, data) in files { try data.write(to: folder.appendingPathComponent(file)) }
        lock(folder, true)
        lockedFolders.append(folder)
        return folder
    }

    private func lock(_ folder: URL, _ locked: Bool) {
        if !locked { chmod(folder.path, 0o755) }
        for file in lockedFiles(folder) { chmod(file, locked ? 0 : 0o644) }
        if locked { chmod(folder.path, 0o111) }
    }

    private func lockedFiles(_ folder: URL) -> [String] {
        (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).map(\.path)) ?? []
    }

    /// 許可の対話框を差し替える。allow なら本当に読めるようにして選んだことにする
    private func withPermissionPanel(allow: Bool, _ body: (_ asked: () -> [(path: String, message: String)]) throws -> Void) rethrows {
        let saved = FolderAccess.choose
        defer { FolderAccess.choose = saved }
        var asked: [(path: String, message: String)] = []
        FolderAccess.choose = { [unowned self] path, message, _ in
            asked.append((path, message))
            guard allow else { return nil }
            let url = URL(fileURLWithPath: path, isDirectory: true)
            self.lock(url, false)
            return url
        }
        try body { asked }
    }

    /// B22：F12 で許可のないフォルダーのファイルへ：許可を求めて、許可されたらそのまま開く。取り消したら何もしない
    func testTagJumpAsksForFolderPermission() throws {
        let savedOpen = EditorTextView.openForTagJump
        defer { EditorTextView.openForTagJump = savedOpen; TagJumpStack.entries = [] }
        var opened: [URL] = []
        EditorTextView.openForTagJump = { url, completion in opened.append(url); completion(nil, nil) }
        let folder = try lockedFolder("locked", ["target.c": Data("int a;\nint b;\nint c;\n".utf8)])
        let (_, view) = try open("log.txt", "\(folder.path)/target.c(3): error C2065\nno file here\n")
        view.setCaret(pos(0, 0))
        TagJumpStack.entries = []
        withPermissionPanel(allow: false) { asked in
            XCTAssertTrue(view.tagJump(close: false))
            XCTAssertEqual(asked().map(\.path), [folder.path])
            XCTAssertTrue(asked().first?.message.contains("ファイルを開くには") == true, "\(asked())")
            XCTAssertTrue(opened.isEmpty, "許可しなければ開かない")
            XCTAssertTrue(TagJumpStack.entries.isEmpty, "飛んでいないので戻り先もない")
        }
        withPermissionPanel(allow: true) { asked in
            XCTAssertTrue(view.tagJump(close: false))
            XCTAssertEqual(asked().count, 1)
            XCTAssertEqual(opened.map(\.path), [folder.path + "/target.c"], "許可したらすぐ開く")
            // 二度目は聞かない
            XCTAssertTrue(view.tagJump(close: false))
            XCTAssertEqual(asked().count, 1)
            XCTAssertEqual(opened.count, 2)
        }
        // 無いファイルは許可を求めない（開くときに「見つかりません」）
        withPermissionPanel(allow: true) { asked in
            XCTAssertTrue(view.allowTagJump(to: workDir.appendingPathComponent("no/such.c").path))
            XCTAssertTrue(asked().isEmpty)
        }
    }

    /// B20：タイプ別設定のエクスポート・インポート：強調キーワードのファイル（.kwd）のためにフォルダーの許可を求める
    func testTypeSettingExportAndImportAskForFolderPermission() throws {
        let types = EditorCore.typeSettings
        let cpp = try XCTUnwrap(types.first { $0.name == "C/C++" }?.index), basis = 0
        XCTAssertTrue(EditorCore.typeSettingHasKeywordFiles(cpp))
        XCTAssertFalse(EditorCore.typeSettingHasKeywordFiles(basis))
        let saved = (TypeSettingsPages.chooseExportFile, TypeSettingsPages.chooseImportFile, TypeSettingsPages.showMessage, TypeSettingsPages.runTypeAscertainDialog, CommonSettingsPages.confirm)
        defer { (TypeSettingsPages.chooseExportFile, TypeSettingsPages.chooseImportFile, TypeSettingsPages.showMessage, TypeSettingsPages.runTypeAscertainDialog, CommonSettingsPages.confirm) = saved }
        var shown: [String] = []
        TypeSettingsPages.showMessage = { shown.append($0) }
        CommonSettingsPages.confirm = { _ in true }

        // エクスポート
        let out = try lockedFolder("out", [:])
        TypeSettingsPages.chooseExportFile = { _, _, _ in out.appendingPathComponent("type.ini").path }
        let dialog = try XCTUnwrap(TypeListDialog(selectedIndex: cpp, enableTempChange: false))
        withPermissionPanel(allow: false) { asked in
            dialog.button("IDC_BUTTON_EXPORT")
            XCTAssertEqual(asked().map(\.path), [out.path])
            XCTAssertTrue(shown.isEmpty, "取り消したら書き出さない")
        }
        withPermissionPanel(allow: true) { asked in
            dialog.button("IDC_BUTTON_EXPORT")
            XCTAssertEqual(asked().count, 1)
            XCTAssertTrue(asked().first?.message.contains(".kwd") == true)
        }
        XCTAssertEqual(shown.count, 1)
        XCTAssertTrue(shown.first?.contains("エクスポートしました") == true, "\(shown)")
        let files = lockedFiles(out).map { ($0 as NSString).lastPathComponent }.sorted()
        XCTAssertTrue(files.contains("type.ini") && files.contains { $0.hasSuffix(".kwd") }, "\(files)")

        // 強調キーワードのないタイプは聞かない
        let basisDialog = try XCTUnwrap(TypeListDialog(selectedIndex: basis, enableTempChange: false))
        withPermissionPanel(allow: true) { asked in
            basisDialog.button("IDC_BUTTON_EXPORT")
            XCTAssertTrue(asked().isEmpty)
        }

        // インポート：.ini だけ読めて、フォルダーと .kwd は読めない（まだ許可していない別のフォルダー）
        dialog.button("IDC_BUTTON_EXPORT")	// もう一度 C/C++
        let from = try lockedFolder("in", Dictionary(uniqueKeysWithValues: try lockedFiles(out).map { (($0 as NSString).lastPathComponent, try Data(contentsOf: URL(fileURLWithPath: $0))) }))
        chmod(from.appendingPathComponent("type.ini").path, 0o644)
        shown = []
        TypeSettingsPages.chooseImportFile = { _, _ in from.appendingPathComponent("type.ini").path }
        TypeSettingsPages.runTypeAscertainDialog = { dialog, _ in
            dialog.ok()
            return true
        }
        let count = EditorCore.typeSettings.count
        withPermissionPanel(allow: true) { asked in
            dialog.button("IDC_BUTTON_IMPORT")
            XCTAssertEqual(asked().map(\.path), [from.path])
        }
        XCTAssertEqual(EditorCore.typeSettings.count, count + 1, "新規追加した")
        XCTAssertTrue(shown.first?.contains(".kwd") == true && shown.first?.contains("×") == false, "キーワードも読めた：\(shown)")
        XCTAssertTrue(EditorCore.deleteTypeSetting(count))
    }

    /// B21：読めなかった背景画像は、許可が増えたら読み直す（前は更新日時が同じだと「読めない」をずっと覚えていた）
    func testBackgroundImageIsReadAgainAfterPermission() throws {
        let rep = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 4, pixelsHigh: 3, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                                 colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        let folder = try lockedFolder("images", ["bg.png": try XCTUnwrap(rep.representation(using: .png, properties: [:]))])
        let path = folder.appendingPathComponent("bg.png").path
        XCTAssertNil(EditorTextView.backgroundImage(path), "許可がない")
        lock(folder, false)
        XCTAssertTrue(BookmarkStore.settingFiles.remember(URL(fileURLWithPath: path)), "設定の画面で選んだ")
        XCTAssertEqual(EditorTextView.backgroundImage(path)?.size, NSSize(width: 4, height: 3))
        XCTAssertTrue(EditorTextView.backgroundImage(path) === EditorTextView.backgroundImage(path), "読んだものは覚えておく")
    }

    /// B21：登録マクロ・キーマクロは、フォルダーで残した許可を取り戻してから読む・書く
    func testMacroFolderPermissionIsRestored() throws {
        let folder = workDir.appendingPathComponent("macros")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("Editor.InsText('ok');".utf8).write(to: folder.appendingPathComponent("a.js"))
        guard case .success(.script(let source)) = MacroCommands.load(path: folder.appendingPathComponent("a.js").path) else { return XCTFail("読めない") }
        XCTAssertTrue(source.hasPrefix("Editor.InsText('ok');"), source)
    }

    // MARK: - B4：窗格の外で止めている間もスクロールし続ける

    func testHoldingOutsideKeepsScrolling() throws {
        let saved = EditorTextView.isMouseButtonDown
        defer { EditorTextView.isMouseButtonDown = saved }
        var down = true
        EditorTextView.isMouseButtonDown = { down }
        let (_, view) = try open("hold.txt", lines(1000))
        for (name, step) in [("下", CGFloat(30)), ("上", CGFloat(-30))] {
            down = true
            view.setCaret(pos(500, 0))
            view.scrollRow(toTop: 490)
            spin(0.05)
            let visible = view.visibleRect
            let away = mouse(.leftMouseDragged, view, NSPoint(x: 200, y: step > 0 ? visible.maxY + step : visible.minY + step))
            view.mouseDown(with: mouse(.leftMouseDown, view, NSPoint(x: 200, y: visible.midY)))
            view.mouseDragged(with: away)
            let first = view.topVisibleRow
            let selectedFirst = selected(view).count
            spin(0.5)
            let held = view.topVisibleRow
            XCTAssertGreaterThan((held - first) * (step > 0 ? 1 : -1), 5, "\(name)：止めている間もスクロールする（\(first)→\(held)）")
            XCTAssertGreaterThan(selected(view).count, selectedFirst, "\(name)：選択も広がる")
            // 中へ戻したら止まる
            let inside = view.visibleRect
            view.mouseDragged(with: mouse(.leftMouseDragged, view, NSPoint(x: 200, y: inside.midY)))
            let back = view.topVisibleRow
            spin(0.2)
            XCTAssertEqual(view.topVisibleRow, back, "\(name)：中へ戻したら止まる")
            // 離したら止まる
            view.mouseDragged(with: away)
            view.mouseUp(with: mouse(.leftMouseUp, view, view.convert(away.locationInWindow, from: nil)))
            let released = view.topVisibleRow
            spin(0.2)
            XCTAssertEqual(view.topVisibleRow, released, "\(name)：離したら止まる")
            // mouseUp が来なくても、ボタンが離れていたら止まる
            view.mouseDown(with: mouse(.leftMouseDown, view, NSPoint(x: 200, y: view.visibleRect.midY)))
            view.mouseDragged(with: away)
            down = false
            spin(0.1)
            let lost = view.topVisibleRow
            spin(0.2)
            XCTAssertEqual(view.topVisibleRow, lost, "\(name)：mouseUp が来なくても止まる")
        }
    }
}
