// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import Carbon.HIToolbox
import EditorBridge
import XCTest

/// 第 8 次全面测试で見つかった問題の修正の確認（A・B・C・D の番号は問題のリストと同じ）
final class FullRetest8Tests: XCTestCase {
    var workDir: URL!
    var documents: [SakuraDocument] = []
    var savedStartDrag = EditorTextView.startDrag
    var savedMessage = EditorTextView.messageHandler
    /// 出たメッセージ
    var messages: [String] = []
    /// 読めなくしたフォルダー（終わったら戻す）
    var lockedFolders: [URL] = []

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

    func write(_ name: String, _ text: String) throws -> URL {
        let url = workDir.appendingPathComponent(name)
        try Data(text.utf8).write(to: url)
        return url
    }

    func open(_ url: URL) throws -> (SakuraDocument, EditorTextView) {
        let document = try SakuraDocument(contentsOf: url, ofType: "public.plain-text")
        NSDocumentController.shared.addDocument(document)
        document.makeWindowControllers()
        documents.append(document)
        document.showWindows()
        spin(0.05)
        return (document, try XCTUnwrap(document.editorWindowController?.textView))
    }

    func open(_ name: String, _ text: String) throws -> (SakuraDocument, EditorTextView) {
        try open(write(name, text))
    }

    func spin(_ seconds: TimeInterval) {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end { RunLoop.main.run(mode: .default, before: min(end, Date().addingTimeInterval(0.02))) }
    }

    /// 条件が成り立つまで（最大 timeout 秒）待つ
    func waitUntil(_ timeout: TimeInterval = 5, _ condition: () -> Bool) -> Bool {
        let end = Date().addingTimeInterval(timeout)
        while !condition() {
            if Date() >= end { return false }
            spin(0.02)
        }
        return true
    }

    func type(_ view: EditorTextView, _ text: String) {
        view.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
    }

    func pos(_ line: Int, _ column: Int) -> EditorPosition { EditorPosition(line: line, column: column) }
    func same(_ a: EditorPosition, _ b: EditorPosition) -> Bool { a.line == b.line && a.column == b.column }
    func selected(_ view: EditorTextView) -> String { view.selection.map { view.document.text(in: $0) } ?? "" }
    func lines(_ count: Int, _ text: String = "alpha bravo charlie delta") -> String {
        (1 ... count).map { "row\($0) \(text)" }.joined(separator: "\n") + "\n"
    }

    func mouse(_ type: NSEvent.EventType, _ view: NSView, _ point: NSPoint, clicks: Int = 1, flags: NSEvent.ModifierFlags = []) -> NSEvent {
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

    func openPreview(_ document: SakuraDocument) throws -> PrintPreviewController {
        let controller = try XCTUnwrap(document.editorWindowController)
        controller.togglePrintPreview()
        return try XCTUnwrap(controller.printPreview)
    }

    /// プレビューのページの文字（行の先頭の「row数字」だけ）
    func rows(_ preview: PrintPreviewController) -> [String] {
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

    func key(_ code: Int, _ characters: String, _ flags: NSEvent.ModifierFlags = []) -> NSEvent {
        NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil, characters: characters,
                         charactersIgnoringModifiers: characters, isARepeat: false, keyCode: UInt16(code))!
    }
    func run(_ view: EditorTextView, _ selectors: String...) { for s in selectors { view.doCommand(by: Selector(s)) } }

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
        // 1 画面の行数は、窓口ごとに見る（開く場所によって、窓口の高さが少し違うことがある）
        for (name, selector, sign) in [("PageUp・⌃↑", "scrollPageUp:", -1), ("PageDown・⌃↓", "scrollPageDown:", 1)] {
            let (document, view) = try open(url)
            view.setCaret(pos(line, column))
            view.scrollCaretToVisible()
            let page = view.viewRowCount - 1
            XCTAssertGreaterThan(page, 5)
            run(view, selector)
            XCTAssertEqual("\(view.caret.line):\(view.caret.column)", "\(line + sign * page):\(column)", name)
            XCTAssertEqual(selected(view), "", name)
            document.close()
            documents.removeAll { $0 === document }
        }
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

    func find(_ id: String, in view: NSView?) -> NSView? {
        guard let view else { return nil }
        if view.accessibilityIdentifier() == id { return view }
        for child in view.subviews { if let hit = find(id, in: child) { return hit } }
        return nil
    }

    /// 貼り付けと同じ道（NSTextView.readSelection）で入れる。共用のクリップボードは使わない
    @discardableResult
    func paste(_ text: String, into field: NSTextField, replacing range: NSRange? = nil) throws -> String {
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

    func dockTitles(_ view: NSView?) -> Int {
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
    func lockedFolder(_ name: String, _ files: [String: Data]) throws -> URL {
        let folder = workDir.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for (file, data) in files { try data.write(to: folder.appendingPathComponent(file)) }
        lock(folder, true)
        lockedFolders.append(folder)
        return folder
    }

    func lock(_ folder: URL, _ locked: Bool) {
        if !locked { chmod(folder.path, 0o755) }
        for file in lockedFiles(folder) { chmod(file, locked ? 0 : 0o644) }
        if locked { chmod(folder.path, 0o111) }
    }

    func lockedFiles(_ folder: URL) -> [String] {
        (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).map(\.path)) ?? []
    }

    /// 許可の対話框を差し替える。allow なら本当に読めるようにして選んだことにする
    func withPermissionPanel(allow: Bool, _ body: (_ asked: () -> [(path: String, message: String)]) throws -> Void) rethrows {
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

    // MARK: - B8：設定の変更・再描画で見ている所が動かない

    func testViewKeepsPlaceAndSelection() throws {
        let post = { (name: Notification.Name, info: [String: Any]?) in NotificationCenter.default.post(name: name, object: nil, userInfo: info) }
        let savedFont = EditorTextView.currentFont
        defer { EditorTextView.setFont(savedFont) }
        let operations: [(String, (EditorTextView) -> Void)] = [
            ("再描画", { $0.redrawCommand(nil) }),
            ("共通設定の OK", { _ in post(EditorTextView.commonSettingsDidChangeNotification, nil) }),
            ("タイプ別設定の OK", { _ in post(TypeSettingsWindowController.didChangeNotification, ["index": -1]) }),
            ("タイプ別設定一覧の OK", { _ in post(TypeSettingsWindowController.listDidChangeNotification, nil) }),
            ("フォント設定", { _ in post(EditorTextView.fontDidChangeNotification, nil) }),
            ("フォントサイズ拡大", { CommandTable.perform(31122, from: $0) }),
            ("フォントサイズ縮小", { CommandTable.perform(31123, from: $0) }),
            ("大きいフォント", { _ in EditorTextView.setFont(NSFont(descriptor: savedFont.fontDescriptor, size: savedFont.pointSize + 7) ?? savedFont) }),
        ]
        for split in [0, 31310] {
            let (document, view) = try open("place\(split).txt", lines(400))
            let controller = try XCTUnwrap(document.editorWindowController)
            if split != 0 { controller.toggleSplit(split); spin(0.05) }
            let panes = controller.panes.isEmpty ? [view] : controller.panes.filter { !($0.enclosingScrollView?.isHidden ?? true) }
            for (name, operate) in operations {
                for (kind, select) in [
                    ("選択なし", { (v: EditorTextView) in v.clearSelection(); v.setCaret(self.pos(2, 3)) }),
                    ("選択", { v in v.setCaret(self.pos(2, 3)); self.run(v, "moveDownAndModifySelection:", "moveRightAndModifySelection:") }),
                    ("矩形選択", { v in
                        v.setCaret(self.pos(2, 3)); v.isBoxSelection = true
                        v.boxAnchor = EditorTextView.BoxPoint(row: 2, x: v.charWidth * 3); v.boxEnd = EditorTextView.BoxPoint(row: 5, x: v.charWidth * 9)
                    }),
                ] as [(String, (EditorTextView) -> Void)] {
                    let active = controller.textView
                    select(active)
                    for (i, pane) in panes.enumerated() { pane.scrollRow(toTop: 150 + i * 30) }
                    spin(0.02)
                    let before = panes.map(\.topVisibleRow), caret = active.caret, chosen = selected(active), box = active.boxRange.map { active.document.boxText($0) }
                    operate(active)
                    spin(0.05)
                    let what = "\(name)（\(kind)、分割 \(split)）"
                    XCTAssertEqual(panes.map(\.topVisibleRow), before, "\(what)：見ている所")
                    XCTAssertTrue(same(active.caret, caret), "\(what)：キャレット")
                    XCTAssertEqual(selected(active), chosen, "\(what)：選択")
                    XCTAssertEqual(active.boxRange.map { active.document.boxText($0) }, box, "\(what)：矩形選択")
                }
            }
        }
    }

    // MARK: - B9：行番号は横にスクロールしない

    /// ペインの見えている所を描いた絵（1 点 = 1 画素）
    func picture(_ view: EditorTextView, _ rect: NSRect? = nil) throws -> [[UInt32]] {
        let area = rect ?? view.visibleRect
        let width = Int(area.width), height = Int(area.height)
        let context = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                              space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.translateBy(x: -area.minX, y: CGFloat(height) + area.minY)
        context.scaleBy(x: 1, y: -1)
        context.clip(to: area)
        view.displayIgnoringOpacity(area, in: NSGraphicsContext(cgContext: context, flipped: true))
        let data = try XCTUnwrap(context.data)
        return (0..<height).map { y in (0..<width).map { x in data.load(fromByteOffset: y * context.bytesPerRow + x * 4, as: UInt32.self) } }
    }

    func testLineNumbersStayAtTheLeftEdge() throws {
        let row = "0123456789 " + String(repeating: "long line of text ", count: 40)
        let text = (1...60).map { "\($0) \(row)" }.joined(separator: "\n") + "\n"
        let savedGap = Ini.common.int("nLineNumberRightSpace", default: 0)
        defer { Ini.common.set("nLineNumberRightSpace", savedGap); NotificationCenter.default.post(name: EditorTextView.commonSettingsDidChangeNotification, object: nil) }
        for (gap, numbers) in [(0, true), (6, true), (0, false)] {
            Ini.common.set("nLineNumberRightSpace", gap)
            let (document, view) = try open("wide\(gap)\(numbers).txt", text)
            view.wrapNone(nil)
            let color = TypeColorOverride(document: view.document, name: "LNO", value: "\(numbers ? 1 : 0),0,0000ff,efefef,0")
            defer { color.restore(view.document) }
            view.typeSettingsReloaded()
            NotificationCenter.default.post(name: EditorTextView.commonSettingsDidChangeNotification, object: nil)
            XCTAssertEqual(view.settings.showLineNumbers, numbers)
            view.document.setBookmark(true, line: 4)
            view.setCaret(pos(2, 0))
            view.window?.makeFirstResponder(nil)	// キャレットは描かない
            spin(0.05)
            let what = "隙間 \(gap)・行番号 \(view.settings.showLineNumbers)"
            XCTAssertEqual(view.textOriginX - view.gutterWidth, CGFloat(gap), what)
            let strip = Int(view.textOriginX), before = try picture(view)
            // 字の幅の倍数だけ右へ：本文は同じ字が左へずれて見え、行番号は動かない
            for columns in [1, 7, 40, 200] {
                let shift = Int(view.charWidth) * columns
                view.scroll(NSPoint(x: CGFloat(shift), y: view.visibleRect.minY))
                XCTAssertEqual(view.visibleRect.minX, CGFloat(shift), what)
                XCTAssertEqual(view.textAreaLeft, CGFloat(shift) + view.textOriginX, what)
                let after = try picture(view)
                XCTAssertEqual(after.count, before.count)
                var wrongStrip = 0, wrongText = 0
                for y in 0..<after.count {
                    if after[y][0..<strip] != before[y][0..<strip] { wrongStrip += 1 }
                    // 端の字は行番号の所で切れるので、1 字目から
                    let from = strip + 2, to = after[y].count - shift - 2
                    if from < to, after[y][from..<to] != before[y][(from + shift)..<(to + shift)] { wrongText += 1 }
                }
                XCTAssertEqual(wrongStrip, 0, "\(what)：\(columns) 桁：行番号の所が変わった行（画素）")
                XCTAssertEqual(wrongText, 0, "\(what)：\(columns) 桁：本文が違う行（画素）")
            }
            // ルーラー：行番号の上は空いていて、目盛りは本文の桁の上
            if let ruler = view.rulerView, let layout = ruler.makeLayout() {
                XCTAssertEqual(layout.baseline.from, view.textOriginX, accuracy: 0.01, what)
                XCTAssertGreaterThanOrEqual(layout.ticks.first?.x ?? -1, view.textOriginX - 0.01, what)
                XCTAssertEqual(layout.ticks.first?.column, 200, what)
            }
            // 行番号を押すと行が選ばれ、行の先頭が見えるところまで戻る。本文は今までどおり
            view.scroll(NSPoint(x: view.charWidth * 40, y: 0))
            view.window?.makeFirstResponder(view)
            let left = view.gutterLeft
            XCTAssertEqual(view.pointerShape(at: NSPoint(x: left + 3, y: view.lineTop(3) + 3)), .lineNumber)
            XCTAssertNotEqual(view.pointerShape(at: NSPoint(x: left + view.textOriginX + 3, y: view.lineTop(3) + 3)), .lineNumber)
            let inText = NSPoint(x: view.textOriginX + view.charWidth * 50, y: view.lineTop(5) + 3)
            view.mouseDown(with: mouse(.leftMouseDown, view, inText)); view.mouseUp(with: mouse(.leftMouseUp, view, inText))
            XCTAssertTrue(same(view.caret, pos(5, 50)), "\(what)：\(view.caret)")
            let onNumber = NSPoint(x: view.gutterLeft + 3, y: view.lineTop(3) + 3)
            view.mouseDown(with: mouse(.leftMouseDown, view, onNumber)); view.mouseUp(with: mouse(.leftMouseUp, view, onNumber))
            XCTAssertEqual(selected(view), "4 " + row + "\n", what)
            // ⇧ を押しながら行番号：行の先頭まで
            view.clearSelection(); view.setCaret(pos(6, 45)); view.scroll(NSPoint(x: view.charWidth * 30, y: 0))
            let shifted = NSPoint(x: view.gutterLeft + 3, y: view.lineTop(4) + 3)
            view.mouseDown(with: mouse(.leftMouseDown, view, shifted, flags: .shift)); view.mouseUp(with: mouse(.leftMouseUp, view, shifted, flags: .shift))
            XCTAssertTrue(view.selection.map { same($0.from, pos(4, 0)) && same($0.to, pos(6, 45)) } ?? false, "\(what)：\(String(describing: view.selection))")
            // キャレットは行番号の下に隠れない
            view.clearSelection(); view.setCaret(pos(7, 200))
            for _ in 0..<200 {
                view.moveLeft(nil)
                XCTAssertGreaterThanOrEqual(view.caretRect.minX, view.textAreaLeft, "\(what)：\(view.caret.column) 桁")
            }
            XCTAssertEqual(view.visibleRect.minX, 0, "行の先頭まで戻った")
            document.close(); documents.removeAll { $0 === document }
        }
    }

    // MARK: - B10：拡大してもルーラーの上・本文との間に隙間ができない

    func testNoGapAroundTheRulerWhileZoomed() throws {
        let (probe, first) = try open("ruler-fit.txt", "x\n")
        let fit = Int((first.enclosingScrollView?.bounds.height ?? 500) / (first.lineHeight * 1.98))
        probe.close(); documents.removeAll { $0 === probe }
        for style in [NSScroller.Style.overlay, .legacy] {
            for count in Array((fit - 5) ... (fit + 2)) + [300] {
                let (document, view) = try open("ruler\(count).txt", lines(count))
                let controller = try XCTUnwrap(document.editorWindowController), window = try XCTUnwrap(controller.window)
                let scroll = try XCTUnwrap(view.enclosingScrollView as? EditorPaneScrollView), ruler = try XCTUnwrap(scroll.rulerView)
                scroll.scrollerStyle = style
                func check(_ when: String) {
                    let what = "\(count) 行・スクロールバー \(style == .overlay ? "重ねる" : "いつも表示")・\(when)"
                    let above = scroll.isFlipped ? ruler.frame.minY : scroll.bounds.height - ruler.frame.maxY
                    let clip = scroll.contentView.frame, top = scroll.isFlipped ? clip.minY : scroll.bounds.height - clip.maxY
                    XCTAssertEqual(above, 0, accuracy: 0.01, "\(what)：ルーラーの上")
                    XCTAssertEqual(top, ruler.frame.height, accuracy: 0.01, "\(what)：本文の上端")
                    XCTAssertEqual(scroll.isFlipped ? clip.maxY : scroll.bounds.height - clip.minY,
                                   scroll.horizontalScroller.map { style == .legacy && !$0.isHidden ? scroll.bounds.height - $0.frame.height : scroll.bounds.height } ?? scroll.bounds.height,
                                   accuracy: 0.01, "\(what)：本文の下端")
                    if let bar = scroll.verticalScroller, !bar.isHidden, bar.superview === scroll {
                        XCTAssertEqual(scroll.isFlipped ? bar.frame.minY : scroll.bounds.height - bar.frame.maxY, ruler.frame.height, accuracy: 0.01, "\(what)：スクロールバー")
                    }
                }
                let at = scroll.convert(NSPoint(x: scroll.bounds.width * 0.4, y: scroll.bounds.midY), to: nil)
                check("開いた後")
                controller.pinch(in: view, by: 0, phase: .began, at: at)
                for i in 1 ... 16 { controller.pinch(in: view, by: 0.05, phase: .changed, at: at); check("途中 \(i)") }
                controller.pinch(in: view, by: 0, phase: .ended, at: at)
                spin(0.05); check("離した後 \(Int(controller.pinchZoom.zoom * 100)) %")
                var frame = window.frame
                frame.size.height -= 40; window.setFrame(frame, display: true); check("窓口を縮めた後")
                frame.size.height += 40; window.setFrame(frame, display: true); check("窓口を戻した後")
                controller.pinch(in: view, by: 0, phase: .began, at: at)
                for _ in 0 ..< 40 { controller.pinch(in: view, by: -0.05, phase: .changed, at: at) }
                controller.pinch(in: view, by: 0, phase: .ended, at: at)
                spin(0.05); check("100 % に戻した後")
                document.close(); documents.removeAll { $0 === document }
            }
        }
    }

    // MARK: - B11：設定の画面の控件は、どれもマウスで押せる

    /// 見えている控件の枠の中の点を押したとき、その控件に届く割合
    func clickable(_ control: NSView, in page: NSView) -> Double {
        let area = control.convert(control.bounds, to: page).intersection(page.bounds).insetBy(dx: 2, dy: 2)
        guard area.width > 0, area.height > 0 else { return 1 }
        var all = 0, reached = 0
        for row in 0 ..< 5 {
            for column in 0 ..< 9 {
                let point = NSPoint(x: area.minX + area.width * (CGFloat(column) + 0.5) / 9, y: area.minY + area.height * (CGFloat(row) + 0.5) / 5)
                all += 1
                guard let superview = page.superview else { return 0 }
                if let hit = page.hitTest(page.convert(point, to: superview)), hit === control || hit.isDescendant(of: control) { reached += 1 }
            }
        }
        return Double(reached) / Double(all)
    }

    func testEveryControlCanBeClicked() throws {
        let holder = PropFlippedView(frame: NSRect(x: 0, y: 0, width: 2000, height: 2000))
        var count = 0
        func check(_ page: PropPage, _ name: String) {
            func walk(_ view: NSView) {
                for child in view.subviews where !child.isHidden {
                    let isControl = child is NSButton || child is NSScrollView || child is NSSlider || child is NSStepper || ((child as? NSTextField)?.isEditable ?? false)
                    guard isControl else { walk(child); continue }
                    count += 1
                    let rate = clickable(child, in: page.view)
                    // 押しボタンの枠は左右に見えない余白がある（隣のボタンの余白と少し重なってもよい）
                    let push = (child as? NSButton)?.bezelStyle == .rounded && !(child is NSPopUpButton)
                    XCTAssertGreaterThan(rate, push ? 0.7 : 0.9, "\(name)：\(child.identifier?.rawValue ?? child.accessibilityIdentifier()) \((child as? NSButton)?.title ?? "")：押せるのは \(Int(rate * 100)) %")
                }
            }
            walk(page.view)
        }
        // 共通設定・タイプ別設定：Mac 版で隠すものを隠した、実際の画面
        let sheets: [(String, PropSheetWindowController)] = [("共通設定", try XCTUnwrap(CommonSettingsWindowController())),
                                                              ("タイプ別設定", try XCTUnwrap(TypeSettingsWindowController(typeIndex: 0)))]
        for (name, sheet) in sheets {
            for i in 0 ..< sheet.pageCount {
                sheet.showPage(i)
                let page = sheet.page(i)
                check(page, "\(name) > \(sheet.pageName(i))")
                if sheet.pageName(i) == "バックアップ" {	// 「詳細設定」のときは別の控件が出る
                    let button = try XCTUnwrap(page.control("IDC_CHECK_BACKUP_ADVANCED") as? NSButton)
                    button.state = button.state == .on ? .off : .on
                    page.onChange?("IDC_CHECK_BACKUP_ADVANCED")
                    check(page, "\(name) > バックアップ（詳細設定 \(button.state == .on ? "ON" : "OFF")）")
                }
            }
            sheet.window?.close()
        }
        // ほかのダイアログ。設定のページと、控件を重ねて置いて切り替えるもの（履歴の一覧・アウトラインの一覧とツリー）は除く
        for resource in ["CommonSettingsDialogs", "TypeSettingsDialogs", "EditSupportDialogs", "FileSafetyDialogs", "GrepDialogs", "OutlineDialogs", "PrintDialogs"] {
            let dialogs = try XCTUnwrap(PropDialogs.load(resource))
            let pages = resource == "CommonSettingsDialogs" || resource == "TypeSettingsDialogs" ? [] : dialogs.pages
            for definition in pages + (dialogs.dialogs ?? []) where !["IDD_FAVORITE", "IDD_FUNCLIST"].contains(definition.dialog) {
                let page = PropPage(definition: definition)
                holder.addSubview(page.view)
                check(page, "\(resource) \(definition.dialog)")
                page.view.removeFromSuperview()
            }
        }
        XCTAssertGreaterThan(count, 550)
    }

    /// Tab キー：どのページでも、使える欄に全部、原版と同じ順番（模板の順番）で行ける。前は最初のページの後は行けなかった
    func testTabReachesEveryFieldInOrder() throws {
        for sheet in [try XCTUnwrap(CommonSettingsWindowController()) as PropSheetWindowController, try XCTUnwrap(TypeSettingsWindowController(typeIndex: 0))] {
            let window = try XCTUnwrap(sheet.window)
            window.orderFront(nil)
            var checked = 0
            for i in 0 ..< sheet.pageCount {
                sheet.showPage(i)
                let page = sheet.page(i)
                let expected = page.definition.controls.filter { ["edit", "combo"].contains($0.kind) }.compactMap { page.control($0.id) as? NSTextField }
                    .filter { $0.isEditable && $0.isEnabled && !$0.isHidden }
                var visited: [NSTextField] = []
                var current = try XCTUnwrap(window.initialFirstResponder)
                window.makeFirstResponder(current)
                for _ in 0 ..< 200 {
                    window.selectKeyView(following: current)	// Tab（欄の中では、欄がこれを呼ぶ）
                    var responder = window.firstResponder as? NSView
                    if let editor = responder as? NSTextView, editor.isFieldEditor { responder = editor.delegate as? NSView }
                    guard let responder, responder !== window.initialFirstResponder else { break }
                    if let field = responder as? NSTextField { visited.append(field) }
                    current = responder
                }
                XCTAssertEqual(visited.map { $0.identifier?.rawValue ?? "" }.joined(separator: " "),
                               expected.map { $0.identifier?.rawValue ?? "" }.joined(separator: " "), sheet.pageName(i))
                checked += expected.count
            }
            XCTAssertGreaterThan(checked, 15)
            window.close()
        }
    }

    // MARK: - B13：次／前のウィンドウの順番

    /// 共通設定を変えて body をして、元に戻す
    func withCommon(_ values: [String: String], _ body: () throws -> Void) rethrows {
        let saved = values.keys.reduce(into: [String: String]()) { $0[$1] = EditorCore.commonSetting(section: "Common", key: $1) ?? "" }
        _ = EditorCore.setCommonSettings(values, section: "Common")
        TabGroup.settingsChanged()
        defer {
            _ = EditorCore.setCommonSettings(saved, section: "Common")
            TabGroup.settingsChanged()
        }
        try body()
    }

    func frontController() -> EditorWindowController? {
        NSApp.orderedWindows.lazy.compactMap { $0.windowController as? EditorWindowController }.first { $0.window?.isVisible == true }
    }

    /// 開いた順ではなく、同じグループのタブの順。分割しているときは先にペイン
    func testNextWindowFollowsTabOrderAndPanes() throws {
        try withCommon(["bDispTabWnd": "1", "bDispTabWndMultiWin": "0"]) {
            var names: [ObjectIdentifier: String] = [:], all: [String: EditorWindowController] = [:]
            for name in ["A", "B", "C", "D"] {
                let controller = try XCTUnwrap(open("next\(name).txt", lines(30)).0.editorWindowController)
                names[ObjectIdentifier(controller)] = name; all[name] = controller
            }
            TabGroup.resetGroups()
            let a = try XCTUnwrap(all["A"]), b = try XCTUnwrap(all["B"]), d = try XCTUnwrap(all["D"])
            XCTAssertTrue(TabGroup.reorder(ObjectIdentifier(a), to: ObjectIdentifier(b)))	// タブは B A C D
            TabGroup.model.separate(ObjectIdentifier(d))	// D は別のグループ
            func walk(from start: EditorWindowController, _ offset: Int, _ count: Int) -> String {
                TabGroup.activate(ObjectIdentifier(start)); TabGroup.windowBecameKey(start)
                var current = start, result: [String] = []
                for _ in 0 ..< count {
                    TabGroup.activateNeighborWindow(of: current, offset: offset)
                    guard let next = frontController() else { break }
                    TabGroup.windowBecameKey(next)
                    current = next
                    result.append((names[ObjectIdentifier(next)] ?? "?") + (next.splitState.visiblePanes.count > 1 ? String(next.activePaneIndex) : ""))
                }
                return result.joined(separator: " ")
            }
            XCTAssertEqual(walk(from: a, 1, 4), "C B A C", "次のウィンドウ")
            XCTAssertEqual(walk(from: a, -1, 4), "B C A B", "前のウィンドウ")
            XCTAssertEqual(walk(from: d, 1, 1), "D", "一つだけのグループ")
            // A を上下に分割（ペイン 0 と 2）：次は 0 → 2 → C、前は B から来ると 2 → 0
            a.toggleSplit(EditorTextView.splitVCode); spin(0.05)
            a.setActivePane(0, focus: true)
            XCTAssertEqual(walk(from: a, 1, 5), "A2 C B A0 A2")
            a.setActivePane(2, focus: true)
            XCTAssertEqual(walk(from: a, -1, 5), "A0 B C A2 A0")
            // 分割した窓口が一つだけ：ペインの間を回る
            d.toggleSplit(EditorTextView.splitVHCode); spin(0.05)
            d.setActivePane(0, focus: true)
            XCTAssertEqual(walk(from: d, 1, 5), "D1 D2 D3 D0 D1")
            d.setActivePane(0, focus: true)
            XCTAssertEqual(walk(from: d, -1, 3), "D3 D2 D1")
        }
    }

    // MARK: - B14：ブックマーク・DIFF の印は分割したほかのペインにもすぐ出る

    func testMarksAreRedrawnInEveryPane() throws {
        let (document, first) = try open("marks.txt", lines(40))
        let controller = try XCTUnwrap(document.editorWindowController)
        controller.toggleSplit(EditorTextView.splitVHCode); spin(0.05)
        let panes = controller.panes
        XCTAssertEqual(panes.count, 4)
        for pane in panes { pane.scrollRow(toTop: 0) }
        var changed = lines(40).components(separatedBy: "\n"); changed[2] = "CHANGED"
        let other = changed.joined(separator: "\n")
        let operations: [(String, (EditorTextView) -> Void)] = [
            ("ブックマーク設定", { $0.setCaret(self.pos(2, 0)); $0.bookmarkSet(nil) }),
            ("アウトラインのブックマーク削除", { view in
                view.setCaret(self.pos(2, 0))
                if !view.document.isBookmarked(2) { view.bookmarkSet(nil) }
                view.outlineCommand(action: .reload, type: .bookmark, focus: false)
                guard let panel = view.outlinePanel else { return XCTFail("一覧") }
                panel.listView.selectRowIndexes([0], byExtendingSelection: false)
                for pane in panes { pane.displayIfNeeded(); pane.invalidatedRects = [] }
                panel.menuDeleteBookmark(nil)
                panel.close()
            }),
            ("ブックマークの全解除", { $0.bookmarkReset(nil) }),
            ("該当行マーク", { $0.searchState.key = "row3 "; $0.searchState.sequence = EditorCore.searchKeySequence; $0.bookmarkPattern(nil) }),
            ("DIFF差分表示", { $0.viewDiff(other, flags: 0) }),
            ("差分表示の全解除", { $0.diffReset(nil) }),
        ]
        for active in panes {
            controller.setActivePane(try XCTUnwrap(panes.firstIndex { $0 === active }), focus: false)
            for (name, operate) in operations {
                spin(0.02)
                for pane in panes { pane.displayIfNeeded(); pane.invalidatedRects = [] }
                operate(active)
                for (i, pane) in panes.enumerated() {
                    let row = NSRect(x: pane.visibleRect.minX, y: pane.lineTop(2), width: 20, height: pane.lineHeight)
                    XCTAssertTrue((pane.invalidatedRects ?? []).contains { $0.contains(row) } || pane.needsDisplay, "\(name)：ペイン \(i)")
                }
            }
        }
        for pane in panes { pane.invalidatedRects = nil }
        _ = first
    }

    // MARK: - B15：焦点がアウトラインにあっても、上のメニューの編集画面の命令は使える

    func testEditorCommandsAreFoundFromTheOutline() throws {
        try withCommon(["nOutlineDockSet": "0", "bOutlineDockSync": "0", "bOutlineDockDisp": "0", "eOutlineDockSide": "1"]) {
            let (document, view) = try open("target.cpp", "void a()\n{\n}\nvoid b()\n{\n}\n")
            let controller = try XCTUnwrap(document.editorWindowController)
            CommandTable.perform(30930, from: view)
            let panel = try XCTUnwrap(view.outlinePanel)
            XCTAssertTrue(panel.isDocking)
            // 編集画面の命令のうち、アウトラインが自分で受けるのはコピーと切り取り（と Esc の取り消し）だけ
            let editorSelectors = Set((30000 ... 32767).compactMap { CommandTable.selector(for: $0) }.filter { EditorTextView.instancesRespond(to: $0) })
                .subtracting([#selector(NSResponder.cancelOperation(_:))])
            XCTAssertGreaterThan(editorSelectors.count, 100)
            func answered(_ responder: NSResponder) -> [String] { editorSelectors.filter { responder.responds(to: $0) }.map(NSStringFromSelector).sorted() }
            for list in [panel.treeView, panel.listView] as [NSView] {
                XCTAssertEqual(answered(list), ["copy:", "cut:"], "\(Swift.type(of: list))")
            }
            // 上の視図・窓口も受けない（受けると編集画面まで届かない）
            var responder = panel.treeView.nextResponder, passed: [String] = []
            while let current = responder, current !== controller {
                XCTAssertEqual(answered(current), [], "\(Swift.type(of: current))")
                passed.append("\(Swift.type(of: current))")
                responder = current.nextResponder
            }
            XCTAssertTrue(responder === controller && passed.contains("OutlineDockView") && passed.contains("EditorWindow"), "\(passed)")
            for selector in editorSelectors {
                XCTAssertTrue(controller.supplementalTarget(forAction: selector, sender: nil) as AnyObject? === view, NSStringFromSelector(selector))
            }
            XCTAssertTrue(controller.supplementalTarget(forAction: #selector(SakuraDocument.printCommand(_:)), sender: nil) as AnyObject? === document, "書類の命令は今までどおり")
            // 分割したら作業中のペイン
            controller.toggleSplit(EditorTextView.splitVCode); spin(0.05)
            for i in [0, 2] {
                controller.setActivePane(i, focus: false)
                XCTAssertTrue(controller.supplementalTarget(forAction: #selector(EditorTextView.selectAll(_:)), sender: nil) as AnyObject? === controller.panes[i])
            }
            // 印刷プレビュー中は渡さない
            let preview = try openPreview(document)
            XCTAssertFalse(controller.supplementalTarget(forAction: #selector(EditorTextView.selectAll(_:)), sender: nil) is EditorTextView)
            preview.close()
            panel.close()
        }
    }

    // MARK: - B16：ホイール・サイドボタンに割り当てた機能

    /// lines：マウスのホイール（行の量）、points：トラックパッド（点の量）
    func wheel(_ y: Int32, _ x: Int32 = 0, flags: CGEventFlags = [], points: Bool = false, phase: Int64 = 0, momentum: Int64 = 0) throws -> NSEvent {
        let cg = try XCTUnwrap(CGEvent(scrollWheelEvent2Source: nil, units: points ? .pixel : .line, wheelCount: 2, wheel1: y, wheel2: x, wheel3: 0))
        cg.flags = flags
        cg.setIntegerValueField(.scrollWheelEventScrollPhase, value: phase)
        cg.setIntegerValueField(.scrollWheelEventMomentumPhase, value: momentum)
        let event = try XCTUnwrap(NSEvent(cgEvent: cg))
        XCTAssertEqual(event.hasPreciseScrollingDeltas, points)
        return event
    }

    func sideButton(_ number: Int, _ type: CGEventType, flags: CGEventFlags = []) throws -> NSEvent {
        let cg = try XCTUnwrap(CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: .zero, mouseButton: XCTUnwrap(CGMouseButton(rawValue: UInt32(number)))))
        cg.flags = flags
        let event = try XCTUnwrap(NSEvent(cgEvent: cg))
        XCTAssertEqual(event.buttonNumber, number)
        return event
    }

    /// マウスの行（0 ダブルクリック 〜 3 左サイド 4 右サイド 7〜10 ホイール上下左右）に機能を割り当てて body をする
    func withAssignments(_ assignments: [(key: Int, modifiers: Int, code: Int)], _ body: () throws -> Void) throws {
        let editor = try XCTUnwrap(EditorCommandSettingsEditor())
        let saved = editor.iniValues(section: "KeyBind")
        for item in assignments { editor.setFunction(item.code, ofKey: item.key, modifiers: item.modifiers) }
        _ = EditorCore.setCommonSettings(editor.iniValues(section: "KeyBind"), section: "KeyBind")
        defer { _ = EditorCore.setCommonSettings(saved, section: "KeyBind") }
        for item in assignments {
            XCTAssertEqual(EditorCore.command(forMouseButton: item.key, modifiers: EditorKeyModifiers(rawValue: UInt(item.modifiers))), item.code, "割り当て \(item)")
        }
        try body()
    }

    func testWheelChangesTheFontSize() throws {
        let savedFont = EditorTextView.currentFont
        defer { EditorTextView.setFont(savedFont) }
        let (_, view) = try open("wheel.txt", lines(200))
        view.scrollRow(toTop: 50)
        let top = view.topVisibleRow, height = view.lineHeight
        func size(_ name: String, _ change: Int, _ events: NSEvent...) {
            EditorTextView.setFont(savedFont)
            for event in events { view.scrollWheel(with: event) }
            let now = view.lineHeight
            XCTAssertEqual(now > height ? 1 : (now < height ? -1 : 0), change, name)
            XCTAssertEqual(view.topVisibleRow, top, "\(name)：スクロールしない")
        }
        size("⌃＋上", 1, try wheel(1, flags: .maskControl))
        size("⌃＋下", -1, try wheel(-1, flags: .maskControl))
        size("⌘＋上", 1, try wheel(1, flags: .maskCommand))
        size("⌘＋下", -1, try wheel(-1, flags: .maskCommand))
        // トラックパッド：3 行分で 1 回。足りない分はためる
        let notch = Int32((height * 3).rounded(.up))
        size("⌃＋少しだけ", 0, try wheel(notch / 3, flags: .maskControl, points: true, phase: 1))
        size("⌃＋3 行分", 1, try wheel(notch / 2, flags: .maskControl, points: true, phase: 1), try wheel(notch / 2 + 2, flags: .maskControl, points: true, phase: 2))
        // 指を離した後の慣性ではしない・スクロールもしない
        size("⌃＋慣性", 0, try wheel(notch / 3, flags: .maskControl, points: true, phase: 1), try wheel(notch * 4, flags: .maskControl, points: true, momentum: 1))
        EditorTextView.setFont(savedFont)
        // 押さないで動かし始めた後に ⌘ を押しても（⌘C など）、字の大きさは変わらない
        view.scrollWheel(with: try wheel(-4, points: true, phase: 1))
        view.scrollWheel(with: try wheel(-notch * 3, flags: .maskCommand, points: true, phase: 2))
        view.scrollWheel(with: try wheel(-notch * 3, flags: .maskCommand, points: true, momentum: 2))
        XCTAssertEqual(view.lineHeight, height, "途中で押した ⌘")
    }

    func testWheelAndSideButtonAssignments() throws {
        let (_, view) = try open("wheel2.txt", lines(300))
        func top(_ start: Int, _ events: NSEvent...) -> Int {
            view.scrollRow(toTop: start); spin(0.01)
            for event in events { view.scrollWheel(with: event) }
            return view.topVisibleRow - start
        }
        // 0 → F_WHEELPAGEDOWN（30390）・F_WHEELUP（30385）・割り当てなし・行選択（30403）・すべて選択（30401）・検索マーク切替
        try withAssignments([(8, 4, 30390), (7, 5, 30386), (8, 6, 0), (7, 4, 30403), (3, 0, 30401), (4, 1, 30403)]) {
            XCTAssertEqual(top(50, try wheel(-1, flags: .maskAlternate)), view.viewRowCount - 1, "⌥＋下：1 画面")
            XCTAssertEqual(top(50, try wheel(1, flags: [.maskAlternate, .maskShift])), 3, "⌥⇧＋上に「ホイールダウン」")
            XCTAssertEqual(top(50, try wheel(0, 1, flags: [.maskAlternate, .maskShift])), 3, "Mac は ⇧ で横の動きにして届ける")
            XCTAssertEqual(top(50, try wheel(-1, flags: [.maskAlternate, .maskControl])), 0, "割り当てなし：何もしない")
            view.clearSelection(); view.setCaret(pos(3, 2))
            XCTAssertEqual(top(0, try wheel(1, flags: .maskAlternate)), 0)
            XCTAssertEqual(selected(view), "row4 alpha bravo charlie delta\n", "⌥＋上に「現在行選択」")
            // サイドボタンは離したとき
            view.clearSelection()
            view.otherMouseDown(with: try sideButton(3, .otherMouseDown)); XCTAssertFalse(view.hasSelection)
            view.otherMouseUp(with: try sideButton(3, .otherMouseUp)); XCTAssertEqual(selected(view), view.document.text, "左サイド")
            view.clearSelection(); view.setCaret(pos(5, 0))
            view.otherMouseUp(with: try sideButton(4, .otherMouseUp)); XCTAssertFalse(view.hasSelection, "右サイドだけは割り当てなし")
            view.otherMouseUp(with: try sideButton(4, .otherMouseUp, flags: .maskShift))
            XCTAssertEqual(selected(view), "row6 alpha bravo charlie delta\n", "⇧＋右サイド")
            // ボタン＋ホイールでスクロールした後に離しても、機能はしない（原版 IsPageScrollByWheel）
            try withCommon(["nPageScrollByWheel": "3"]) {
                view.clearSelection(); view.wheelScrolledWithButton = true
                view.otherMouseUp(with: try sideButton(3, .otherMouseUp)); XCTAssertFalse(view.hasSelection)
                view.otherMouseUp(with: try sideButton(3, .otherMouseUp)); XCTAssertTrue(view.hasSelection, "次は普通にする")
            }
            view.clearSelection()
        }
        // 既定：⇧・⌥ は普通のスクロール（標準の動きに任せる）
        for flags in [CGEventFlags.maskShift, .maskAlternate, []] {
            let down = top(50, try wheel(-3, flags: flags))
            XCTAssertGreaterThanOrEqual(down, 0)
        }
    }

    // MARK: - B17：検索・置換・アウトラインの窓口は編集窓口と一緒に隠れる

    func testDialogsFollowTheirWindow() throws {
        let hides = (SearchPanelBase.hidesOnDeactivate, OutlineWindowController.hidesOnDeactivate)
        SearchPanelBase.hidesOnDeactivate = false; OutlineWindowController.hidesOnDeactivate = false
        defer { (SearchPanelBase.hidesOnDeactivate, OutlineWindowController.hidesOnDeactivate) = hides }
        try withCommon(["bDispTabWnd": "1", "bDispTabWndMultiWin": "0", "nOutlineDockSet": "0", "eOutlineDockSide": "0", "bOutlineDockDisp": "0"]) {
            let (a, view) = try open("ownerA.cpp", "void a()\n{\n}\nvoid a2()\n{\n}\n"), (b, other) = try open("ownerB.cpp", "void b()\n{\n}\n")
            let first = try XCTUnwrap(a.editorWindowController), second = try XCTUnwrap(b.editorWindowController)
            func show(_ controller: EditorWindowController) { TabGroup.activate(ObjectIdentifier(controller)); TabGroup.windowBecameKey(controller) }
            TabGroup.resetGroups()
            show(first)
            view.showFindPanel(nil); view.showReplacePanel(nil); CommandTable.perform(30930, from: view)
            let outline = try XCTUnwrap(view.outlinePanel)
            XCTAssertFalse(outline.isDocking)
            let panels = try [XCTUnwrap(view.findPanel?.window), XCTUnwrap(view.replacePanel?.window), XCTUnwrap(outline.window)]
            func visible() -> [Bool] { panels.map(\.isVisible) }
            XCTAssertEqual(visible(), [true, true, true])
            show(second)
            XCTAssertEqual(first.window?.isVisible, false)
            XCTAssertEqual(visible(), [false, false, false], "ほかのタブを見ている間")
            XCTAssertTrue(outline.isOpen, "閉じたのではない")
            // 隠れている間に解析し直しても、絵を手放しても出てこない
            type(view, "void a3()\n{\n}\n"); view.refreshOutline()
            XCTAssertEqual(visible(), [false, false, false], "再解析")
            (first.window as? EditorWindow)?.releaseImages(behind: try XCTUnwrap(second.window))
            XCTAssertEqual(visible(), [false, false, false], "絵を手放すとき")
            other.showFindPanel(nil)
            show(first)
            XCTAssertEqual(visible(), [true, true, true], "戻ると出る")
            XCTAssertEqual(other.findPanel?.window?.isVisible, false, "B の検索は B と一緒に隠れる")
            // 隠した後に閉じた対話框は戻らない
            view.replacePanel?.close()
            show(second); show(first)
            XCTAssertEqual(visible(), [true, false, true])
            // 最小化
            let window = try XCTUnwrap(first.window)
            NotificationCenter.default.post(name: NSWindow.willMiniaturizeNotification, object: window)
            XCTAssertEqual(visible(), [false, false, false], "最小化")
            NotificationCenter.default.post(name: NSWindow.didDeminiaturizeNotification, object: window)
            XCTAssertEqual(visible(), [true, false, true], "元に戻した")
            // 隠れているタブを閉じる
            show(second); a.close(); documents.removeAll { $0 === a }; spin(0.05)
            XCTAssertEqual(visible(), [false, false, false], "閉じた")
            XCTAssertEqual(other.findPanel?.window?.isVisible, true)
        }
    }

    // MARK: - B12：最後の行より下を押すと文書の終わり

    func testClickBelowTheLastLineGoesToTheEnd() throws {
        for (name, text) in [("改行なし", "first line alpha\nlast line without newline"), ("改行あり", "first line alpha\nlast line\n"), ("空", "")] {
            let (_, view) = try open("below-\(name).txt", text)
            let end = view.document.endPosition
            func click(_ point: NSPoint, clicks: Int = 1, flags: NSEvent.ModifierFlags = [], drag: NSPoint? = nil) {
                view.mouseDown(with: mouse(.leftMouseDown, view, point, clicks: clicks, flags: flags))
                if let drag { view.mouseDragged(with: mouse(.leftMouseDragged, view, drag, clicks: clicks, flags: flags)) }
                view.mouseUp(with: mouse(.leftMouseUp, view, drag ?? point, clicks: clicks, flags: flags))
            }
            let below = NSPoint(x: view.textOriginX + view.charWidth * 3, y: view.lineTop(view.displayLineCount + 3) + 3)
            XCTAssertTrue(view.isBelowText(below))
            XCTAssertFalse(view.isBelowText(NSPoint(x: 0, y: view.lineTop(view.displayLineCount) - 1)))
            view.setCaret(pos(0, 0)); click(below)
            XCTAssertTrue(same(view.caret, end), "\(name)：クリック \(view.caret)")
            view.clearSelection(); view.setCaret(pos(0, 0))
            let head = NSPoint(x: view.textOriginX + 1, y: view.lineTop(0) + 3)
            click(head, drag: below)
            XCTAssertEqual(selected(view), text, "\(name)：先頭からドラッグ")
            view.clearSelection(); view.setCaret(pos(0, 0)); click(below, flags: .shift)
            XCTAssertEqual(selected(view), text, "\(name)：⇧ クリック")
            view.clearSelection(); view.setCaret(pos(0, 0)); click(below); click(below, clicks: 2)
            XCTAssertEqual(selected(view), "", "\(name)：ダブルクリックでは選ばない")
            XCTAssertTrue(same(view.caret, end), name)
            // 矩形選択のドラッグは最後の行の、マウスの桁（3 桁目）まで（D21：Windows 版と同じ）
            view.clearSelection(); click(head, flags: .option, drag: below)
            let last = max(0, view.document.layoutLineCount - 1)
            XCTAssertEqual(view.boxEnd.row, last, name)
            XCTAssertEqual(view.boxEnd.x, text.isEmpty ? 0 : view.charWidth * 3, accuracy: 0.01, name)
            view.clearSelection()
        }
    }

    // MARK: - B19：コピーしたら選択のロックは解ける

    func testCopyReleasesTheSelectionLock() throws {
        let (_, view) = try open("lock.txt", lines(20, "abcdefgh ijklmnop"))
        view.pasteboard = NSPasteboard(name: NSPasteboard.Name("retest8-\(UUID().uuidString)"))
        defer { view.pasteboard.releaseGlobally() }
        for (name, begin) in [("範囲選択開始", 30410), ("矩形範囲選択開始", 30510)] {
            view.clearSelection(); view.setCaret(pos(1, 1))
            CommandTable.perform(begin, from: view)
            run(view, "moveRight:", "moveRight:", "moveDown:")
            XCTAssertTrue(view.selectingLock, name)
            view.copy(nil)
            XCTAssertFalse(view.selectingLock, name)
            run(view, "moveDown:")
            XCTAssertFalse(view.hasSelection, "\(name)：コピーの後の移動は選択を広げない")
            let before = view.document.text
            view.pasteboard.clearContents(); view.pasteboard.setString("X", forType: .string)
            view.paste(nil)
            XCTAssertEqual(view.document.text.count, before.count + 1, "\(name)：貼り付けは何も消さない")
        }
        // 1 行選択
        view.clearSelection(); view.setCaret(pos(1, 1))
        CommandTable.perform(30410, from: view); run(view, "moveRight:")
        CommandTable.perform(30403, from: view)
        XCTAssertFalse(view.selectingLock)
        XCTAssertFalse(selected(view).isEmpty)
        run(view, "moveDown:")
        XCTAssertFalse(view.hasSelection)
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
