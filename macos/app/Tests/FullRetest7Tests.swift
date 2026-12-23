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

    // MARK: - S49：クラスの多いアウトライン

    /// 6000 個のクラスでもすぐ終わる（以前は 3 分以上）
    func testOutlineWithManyClasses() throws {
        let text = (0..<6000).map { "class C\($0) {\n\tvoid f();\n};\nvoid C\($0)::f()\n{\n}\n" }.joined()
        let (_, view) = try open(write("many.cpp", text))
        let start = Date()
        view.showOutline(nil)
        let panel = try XCTUnwrap(view.outlinePanel)
        XCTAssertGreaterThan(panel.treeView.numberOfRows, 12000, "第一層は開いている")
        XCTAssertLessThan(Date().timeIntervalSince(start), 30)
        panel.close()
    }

    // MARK: - S72・S74：起動の引数

    func testLaunchWindowSizeLimits() throws {
        let (_, view) = try open(write("size.txt", "x"))
        let window = try XCTUnwrap(view.window)
        var o = CommandLineOptions()
        o.windowSizeX = 0	// -SX=1 -SY=1
        o.windowSizeY = 0
        LaunchOptions.applyWindowFrame(window, options: o)
        XCTAssertGreaterThanOrEqual(window.frame.width, LaunchOptions.minimumWindowSize.width)
        XCTAssertGreaterThanOrEqual(window.frame.height, LaunchOptions.minimumWindowSize.height)
        o.windowSizeX = Int(Int32.max)
        o.windowSizeY = Int(Int32.max)
        LaunchOptions.applyWindowFrame(window, options: o)
        let screen = try XCTUnwrap(window.screen ?? NSScreen.main).frame
        XCTAssertLessThanOrEqual(window.frame.width, screen.width)
        XCTAssertLessThanOrEqual(window.frame.height, screen.height)
    }

    func testUnknownEncodingNumberOpensWithDefault() throws {
        let url = try write("code.txt", "abc")
        let key = SakuraDocument.encodingKey(url)
        SakuraDocument.requestedEncodings[key] = EditorEncoding(12345)
        defer { SakuraDocument.requestedEncodings.removeValue(forKey: key) }
        let (document, _) = try open(url)
        XCTAssertEqual(document.editor.text, "abc")
        XCTAssertNotEqual(document.editor.encoding, EditorEncoding(12345))
    }

    // MARK: - S55：タブが多いとき

    /// 選んだタブがいつも見える所にあり、右端のボタンに重ならない
    func testSelectedTabIsVisible() {
        let objects = (0..<20).map { _ in NSObject() }
        let tabs = objects.enumerated().map { TabBarView.Tab(id: ObjectIdentifier($1), title: "document\($0).txt", toolTip: "", path: "") }
        let bar = TabBarView(settings: TabBarView.Settings())
        bar.frame = NSRect(x: 0, y: 0, width: 600, height: 24)
        let right = bar.bounds.width - TabBarView.marginRight
        for i in [19, 0, 10, 11, 9, 19] {
            bar.setTabs(tabs, selected: tabs[i].id)
            XCTAssertGreaterThanOrEqual(bar.tabRects[i].minX, 0, "\(i)")
            XCTAssertLessThanOrEqual(bar.tabRects[i].maxX, right, "\(i)")
            XCTAssertEqual(bar.tabIndex(at: NSPoint(x: bar.tabRects[i].midX, y: bar.tabRects[i].midY)), i)
        }
        XCTAssertNil(bar.tabIndex(at: NSPoint(x: right + 10, y: 12)), "▼・✕ の下は押せない")
        // タブが減ったら詰める。全部入るならずらさない
        bar.setTabs(Array(tabs.prefix(3)), selected: tabs[2].id)
        XCTAssertEqual(bar.scrollOffset, 0)
        XCTAssertEqual(bar.tabRects[0].minX, TabBarView.marginLeft)
    }

    /// 押したタブの窓口に替わっても、タブは同じ所にある。ドラッグの間は動かさず、放したら選んだタブが見える
    func testTabScrollIsKept() throws {
        let objects = (0..<20).map { _ in NSObject() }
        let tabs = objects.enumerated().map { TabBarView.Tab(id: ObjectIdentifier($1), title: "document\($0).txt", toolTip: "", path: "") }
        func bar(_ selected: Int) -> TabBarView {
            let bar = TabBarView(settings: TabBarView.Settings())
            bar.frame = NSRect(x: 0, y: 0, width: 600, height: 24)
            bar.setTabs(tabs, selected: tabs[selected].id)
            return bar
        }
        let front = bar(19)
        let visible = try XCTUnwrap(front.tabRects.firstIndex { $0.minX >= TabBarView.marginLeft })
        let other = bar(visible)
        XCTAssertNotEqual(other.tabRects[visible].minX, front.tabRects[visible].minX)
        other.adoptScroll(from: front)
        XCTAssertEqual(other.tabRects[visible], front.tabRects[visible])

        // 右端で切れているタブの上へ、最初の 1 回の mouseDragged で動かす
        let window = NSWindow(contentRect: NSRect(x: 100, y: 100, width: 600, height: 24), styleMask: [.titled], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let drag = bar(0)
        window.contentView?.addSubview(drag)
        let area = TabBarView.marginLeft...(drag.bounds.width - TabBarView.marginRight)
        let clipped = try XCTUnwrap(drag.tabRects.firstIndex { $0.maxX > area.upperBound })
        try XCTSkipIf(drag.tabRects[clipped].minX + 2 > area.upperBound)
        var order = tabs
        drag.setTabs(order, selected: tabs[clipped - 1].id)
        XCTAssertEqual(drag.scrollOffset, 0)
        drag.onReorder = { source, target in
            let from = order.firstIndex { $0.id == source }!, to = order.firstIndex { $0.id == target }!
            order.insert(order.remove(at: from), at: to)
            drag.setTabs(order, selected: source)
        }
        func event(_ type: NSEvent.EventType, _ x: CGFloat) throws -> NSEvent {
            try XCTUnwrap(NSEvent.mouseEvent(with: type, location: drag.convert(NSPoint(x: x, y: 12), to: nil), modifierFlags: [], timestamp: 0,
                                             windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        }
        drag.mouseDown(with: try event(.leftMouseDown, drag.tabRects[clipped - 1].midX))
        drag.mouseDragged(with: try event(.leftMouseDragged, drag.tabRects[clipped].minX + 1))
        XCTAssertEqual(order[clipped].id, tabs[clipped - 1].id, "1 つ右へ")
        XCTAssertEqual(drag.scrollOffset, 0, "ドラッグの間は動かさない")
        drag.mouseUp(with: try event(.leftMouseUp, drag.tabRects[clipped].minX + 1))
        XCTAssertGreaterThan(drag.scrollOffset, 0, "放したら選んだタブが見える")
        XCTAssertLessThanOrEqual(drag.tabRects[clipped].maxX, area.upperBound)
    }

    // MARK: - S77：小さい背景画像の繰り返し

    /// まとめて描いても、並べる位置は 1 枚ずつのときと同じ。描く回数は少ない
    func testSmallBackgroundImageTiles() throws {
        let area = NSRect(x: 30, y: 10, width: 1500, height: 900)
        XCTAssertEqual(EditorTextView.backgroundTileCount(1, repeats: true), 256)
        XCTAssertEqual(EditorTextView.backgroundTileCount(7, repeats: false), 1)
        XCTAssertEqual(EditorTextView.backgroundTileCount(200, repeats: true), 1)
        for size in [NSSize(width: 1, height: 1), NSSize(width: 7, height: 13)] {
            let x = EditorTextView.backgroundTileCount(size.width, repeats: true), y = EditorTextView.backgroundTileCount(size.height, repeats: true)
            for position in 0...8 {
                func origins(_ x: Int, _ y: Int) -> [NSPoint] {
                    EditorTextView.backgroundImageOrigins(area: area, imageSize: size, position: position, offset: NSPoint(x: 3, y: 2), repeatX: true, repeatY: true,
                                                          scrollX: true, scrollY: true, scroll: NSPoint(x: 5, y: 40), tileX: x, tileY: y)
                }
                let tiles = origins(x, y), first = try XCTUnwrap(origins(1, 1).first), tile = try XCTUnwrap(tiles.first)
                XCTAssertLessThan(tiles.count, 60)
                XCTAssertEqual((first.x - tile.x).truncatingRemainder(dividingBy: size.width), 0, "\(size) \(position)")
                XCTAssertEqual((first.y - tile.y).truncatingRemainder(dividingBy: size.height), 0, "\(size) \(position)")
                XCTAssertLessThanOrEqual(tile.x, area.minX)
                XCTAssertLessThanOrEqual(tile.y, area.minY)
                XCTAssertGreaterThanOrEqual(tiles.map(\.x).max()! + size.width * CGFloat(x), area.maxX)
                XCTAssertGreaterThanOrEqual(tiles.map(\.y).max()! + size.height * CGFloat(y), area.maxY)
            }
        }
        // 上が赤・下が青の 2×2 の画像：まとめた 1 枚も同じ向き
        func bitmap(_ image: NSImage) throws -> NSBitmapImageRep {
            let rep = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(image.size.width), pixelsHigh: Int(image.size.height), bitsPerSample: 8,
                                                     samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
            image.draw(in: NSRect(origin: .zero, size: image.size))
            NSGraphicsContext.restoreGraphicsState()
            return rep
        }
        let image = NSImage(size: NSSize(width: 2, height: 2), flipped: true) { _ in
            NSColor.red.setFill(); NSRect(x: 0, y: 0, width: 2, height: 1).fill()
            NSColor.blue.setFill(); NSRect(x: 0, y: 1, width: 2, height: 1).fill()
            return true
        }
        let one = try bitmap(image), many = try bitmap(EditorTextView.backgroundTile(image, x: 3, y: 3))
        for y in 0..<6 {
            for x in 0..<6 { XCTAssertEqual(many.colorAt(x: x, y: y), one.colorAt(x: x % 2, y: y % 2), "\(x),\(y)") }
        }
        XCTAssertGreaterThan(try XCTUnwrap(one.colorAt(x: 0, y: 0)).redComponent, 0.9)
    }

    // MARK: - S60・S64：一覧のキーと右クリック

    private func key(_ code: UInt16, _ character: Int) throws -> NSEvent {
        let text = String(utf16CodeUnits: [UInt16(character)], count: 1)
        return try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.function, .numericPad], timestamp: 0, windowNumber: 0,
                                              context: nil, characters: text, charactersIgnoringModifiers: text, isARepeat: false, keyCode: code))
    }

    func testArrowKeysInMultiColumnList() throws {
        let list = PropList(header: false)
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 300, height: 120))
        scroll.documentView = list.table
        list.setMultiColumn()
        list.setRows((0..<20).map { ["k\($0)"] })
        let n = list.rowsPerColumn
        XCTAssertGreaterThan(20, n * 2)
        var notified = 0
        list.onSelect = { notified += 1 }
        func press(_ code: UInt16, _ character: Int) throws -> Int {
            list.table.keyDown(with: try key(code, character))
            return list.selectedRow
        }
        list.select(0)
        XCTAssertEqual(try press(125, NSDownArrowFunctionKey), 1)
        XCTAssertEqual(try press(124, NSRightArrowFunctionKey), 1 + n)
        XCTAssertEqual(try press(126, NSUpArrowFunctionKey), n)
        XCTAssertEqual(try press(123, NSLeftArrowFunctionKey), 0)
        XCTAssertEqual(try press(126, NSUpArrowFunctionKey), 0, "端では動かない")
        XCTAssertEqual(try press(119, NSEndFunctionKey), 19)
        XCTAssertEqual(try press(125, NSDownArrowFunctionKey), 19)
        XCTAssertEqual(try press(115, NSHomeFunctionKey), 0)
        XCTAssertEqual(notified, 7, "選択が変わったときだけ知らせる")
        // Tab・Return などは一覧で止めない（空の一覧・何も選んでいないときも）
        for rows in [[], ["a"]] {
            list.setRows(rows.map { [$0] })
            for (code, character) in [(UInt16(48), 9), (36, 13), (117, NSDeleteFunctionKey)] {
                XCTAssertFalse(try XCTUnwrap(list.table.onMoveKey)(try XCTUnwrap(key(code, character).specialKey)), "\(rows) \(code)")
            }
            XCTAssertLessThan(list.selectedRow, 0)
        }
    }

    func testRightClickKeepsMultipleSelection() throws {
        let list = PropList(header: false)
        let window = NSWindow(contentRect: NSRect(x: 100, y: 100, width: 300, height: 200), styleMask: [.titled], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 300, height: 200))
        scroll.documentView = list.table
        window.contentView?.addSubview(scroll)
        list.table.allowsMultipleSelection = true
        list.setRows((0..<6).map { ["r\($0)"] })
        var clicked: [Int] = []
        list.onRightClick = { row, _ in clicked.append(row) }
        list.table.selectRowIndexes([1, 2, 3], byExtendingSelection: false)
        func rightClick(_ row: Int) throws {
            let rect = list.table.rect(ofRow: row)
            let event = try XCTUnwrap(NSEvent.mouseEvent(with: .rightMouseDown, location: list.table.convert(NSPoint(x: 20, y: rect.midY), to: nil),
                                                         modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
                                                         eventNumber: 0, clickCount: 1, pressure: 1))
            list.table.rightMouseDown(with: event)
        }
        try rightClick(2)
        XCTAssertEqual(list.table.selectedRowIndexes, [1, 2, 3], "選んでいる項目の上")
        try rightClick(5)
        XCTAssertEqual(list.table.selectedRowIndexes, [5], "ほかの項目の上")
        XCTAssertEqual(clicked, [2, 5])
        window.close()
    }

    // MARK: - S93：OK だけのメッセージボックスは Esc で閉じる

    func testEscapeClosesOneButtonAlert() throws {
        func run(_ buttons: [String]) throws -> NSApplication.ModalResponse? {
            let alert = NSAlert()
            alert.messageText = "message"
            for title in buttons { alert.addButton(withTitle: title) }
            alert.layout()
            let escape = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                                        windowNumber: alert.window.windowNumber, context: nil, characters: "\u{1b}",
                                                        charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53))
            var handled = false
            let timer = Timer(timeInterval: 0.3, repeats: false) { _ in
                handled = AlertEscape.handle(escape, in: alert.window)
                if !handled { NSApp.abortModal() }
            }
            RunLoop.main.add(timer, forMode: .modalPanel)
            let response = alert.runModal()
            alert.window.orderOut(nil)
            return handled ? response : nil
        }
        XCTAssertNotNil(try run([]), "既定の OK")
        XCTAssertEqual(try run(["OK"]), .alertFirstButtonReturn)
        XCTAssertNil(try run(["はい", "いいえ"]), "ボタンが 2 つなら何もしない")
    }

    // MARK: - S43：タブで隠れている文書と左右に並べて比べる

    func testCompareWithHiddenTabTiles() throws {
        let keys = ["bDispTabWnd", "bDispTabWndMultiWin", "bCompareAndTileHorz"]
        let before = keys.reduce(into: [String: String]()) { $0[$1] = EditorCore.commonSetting(section: "Common", key: $1) ?? "" }
        _ = EditorCore.setCommonSettings(["bDispTabWnd": "1", "bDispTabWndMultiWin": "0"], section: "Common")
        TabGroup.resetGroups()
        let savedModal = CompareDialogController.runModal
        EditorTextView.messageHandler = { _ in }
        defer {
            CompareDialogController.runModal = savedModal
            EditorTextView.messageHandler = nil
            _ = EditorCore.setCommonSettings(before, section: "Common")
            NotificationCenter.default.post(name: WindowBarSettings.didChangeNotification, object: nil)
        }
        let (hidden, _) = try open(write("left.txt", "a\n"))
        let (_, view) = try open(write("right.txt", "b\n"))
        TabGroup.sync()
        let mine = try XCTUnwrap(view.window), other = try XCTUnwrap(hidden.windowControllers.first?.window)
        mine.makeKeyAndOrderFront(nil)
        TabGroup.windowBecameKey(try XCTUnwrap(view.window?.windowController as? EditorWindowController))
        CompareDialogController.runModal = { dialog in
            let row = dialog.others.firstIndex { $0.document === hidden.editor } ?? -1
            dialog.page.list("IDC_LIST_FILES")?.select(row)
            dialog.page.setChecked("IDC_CHECK_TILE_H", true)
            dialog.press("IDOK")
            return dialog.isAccepted
        }
        view.compareFiles(nil)
        XCTAssertTrue(mine.isVisible && other.isVisible, "両方見える")
        XCTAssertEqual(mine.frame.maxX, other.frame.minX, accuracy: 1)
        XCTAssertEqual(mine.frame.width, other.frame.width, accuracy: 1)
    }

    // MARK: - S46：マクロの FileSaveAs は確認に答えるまで待つ

    func testMacroSaveWaitsForAnswer() throws {
        let saved = SakuraDocument.macroSaveTimeout
        SakuraDocument.macroSaveTimeout = 0.5
        defer { SakuraDocument.macroSaveTimeout = saved }
        let (document, _) = try open(write("emoji.txt", "a😀\n"))
        let window = try XCTUnwrap(document.windowControllers.first?.window)
        var answered = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            guard let sheet = window.attachedSheet else { return }
            answered = true
            window.endSheet(sheet, returnCode: .alertFirstButtonReturn)
        }
        let target = workDir.appendingPathComponent("sjis.txt")
        let error = document.macroSave(to: target, settings: SakuraDocument.SaveSettings(encoding: ECEncodingSJIS, bom: false, eol: .none))
        XCTAssertTrue(answered, "確認のシートが出て、2 秒後に答えた")
        XCTAssertNil(error)
        XCTAssertTrue(FileManager.default.fileExists(atPath: target.path))
    }

    /// 「マクロ実行中・・・」の窓口が出ているときの保存の確認：窓口をしまって答えられるようにし、終わったらまた出す
    func testMacroSaveWithCancelPanel() throws {
        let saved = (SakuraDocument.macroSaveTimeout, EditorCore.commonSetting(section: "Macro", key: "nMacroCancelTimer") ?? "10", MacroHost.showError)
        defer {
            (SakuraDocument.macroSaveTimeout, MacroHost.showError) = (saved.0, saved.2)
            EditorCore.setCommonSetting(saved.1, section: "Macro", key: "nMacroCancelTimer")
            JSMacroRunner.cancelPanelDidShow = nil
        }
        var errors: [String] = []
        MacroHost.showError = { errors.append("\($0) \($1)") }
        EditorCore.setCommonSetting("1", section: "Macro", key: "nMacroCancelTimer")
        let (document, view) = try open(write("emoji.txt", "a😀\n"))
        let window = try XCTUnwrap(document.windowControllers.first?.window)
        var shown = false, modalAtAnswer: NSWindow?, answered = false
        JSMacroRunner.cancelPanelDidShow = { _ in shown = true }
        let timer = Timer(timeInterval: 0.2, repeats: true) { timer in
            guard let sheet = window.attachedSheet, NSApp.modalWindow == nil else { return }
            modalAtAnswer = NSApp.modalWindow
            answered = true
            timer.invalidate()
            window.endSheet(sheet, returnCode: .alertFirstButtonReturn)
        }
        RunLoop.main.add(timer, forMode: .common)
        // 直らないときに止まったままにしない
        let limit = Timer(timeInterval: 20, repeats: false) { _ in
            if let sheet = window.attachedSheet { window.endSheet(sheet, returnCode: .cancel) }
        }
        RunLoop.main.add(limit, forMode: .common)
        defer { timer.invalidate(); limit.invalidate() }
        let target = workDir.appendingPathComponent("macro.txt")
        let source = "var t = new Date().getTime(); while (new Date().getTime() - t < 1500) { GetLineCount(0); }\n"
            + "FileSaveAs('\(target.path)', 0, 0);\nGetLineCount(0);"
        XCTAssertTrue(JSMacroRunner(view: view, source: source, path: workDir.appendingPathComponent("t.js").path).run(), "\(errors)")
        XCTAssertTrue(shown)
        XCTAssertTrue(answered, "確認のシートが出て、押せる（モーダルの窓口がない）")
        XCTAssertNil(modalAtAnswer)
        XCTAssertTrue(FileManager.default.fileExists(atPath: target.path))
        XCTAssertNil(NSApp.modalWindow)
        XCTAssertNil(JSMacroRunner.cancelPanelWindow)
    }

    // MARK: - S68：ほかのタイプのタイプ別設定

    /// 片方の窓口で強調キーワードのセットを削除したら、開いているほかの窓口の番号も直す
    func testKeywordSetRemovedWhileOtherTypeIsOpen() throws {
        let cpp = EditorCore.typeIndex(ofExtension: "cpp"), html = EditorCore.typeIndex(ofExtension: "html")
        TypeSettingsWindowController.show(typeIndex: cpp, page: 1)
        TypeSettingsWindowController.show(typeIndex: html, page: 0)
        defer { TypeSettingsWindowController.open.forEach { $0.cancel(nil) } }
        let controllers = [cpp, html].map { type in TypeSettingsWindowController.open.first { $0.typeIndex == type }! }
        for controller in controllers {
            controller.values.set("0,120,0,4,5,2,0,1,0,0,0,0", "nInts")
            controller.values.set(7, "nKeywordSelect3")
        }
        let color = try XCTUnwrap(controllers[0].loadedPages.compactMap { $0.logic as? TypeColorPage }.first)
        color.keywordSets = [5, 2, 7] + Array(repeating: -1, count: 7)
        TypeSettingsWindowController.keywordSetsDidChange(removed: [2, 6], except: html)
        XCTAssertEqual(TypeInts.keywordSet1.get(controllers[0].values), 4)
        XCTAssertEqual(TypeInts.keywordSet2.get(controllers[0].values), -1)
        XCTAssertEqual(controllers[0].values.int("nKeywordSelect3"), -1, "7 → 6 → 削除")
        XCTAssertEqual(Array(color.keywordSets[1...2]), [-1, -1])
        XCTAssertEqual(TypeInts.keywordSet1.get(controllers[1].values), 5, "変えた窓口は自分で直す")
    }

    func testTypeSettingsForEachType() throws {
        let cpp = EditorCore.typeIndex(ofExtension: "cpp"), html = EditorCore.typeIndex(ofExtension: "html")
        XCTAssertNotEqual(cpp, html)
        defer { TypeSettingsWindowController.open.forEach { $0.cancel(nil) } }
        TypeSettingsWindowController.show(typeIndex: cpp)
        TypeSettingsWindowController.show(typeIndex: html)
        XCTAssertEqual(TypeSettingsWindowController.shared?.typeIndex, html)
        XCTAssertEqual(TypeSettingsWindowController.open.map(\.typeIndex), [cpp, html])
        TypeSettingsWindowController.show(typeIndex: cpp, page: 1)
        XCTAssertEqual(TypeSettingsWindowController.open.map(\.typeIndex), [html, cpp], "開いているものは前に出す")
        XCTAssertEqual(TypeSettingsWindowController.shared?.currentIndex, 1)
        TypeSettingsWindowController.shared?.cancel(nil)
        XCTAssertEqual(TypeSettingsWindowController.open.map(\.typeIndex), [html])
    }
}
