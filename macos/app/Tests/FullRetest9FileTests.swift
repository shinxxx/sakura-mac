// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge
import ObjectiveC
import XCTest

/// 第 9 次全面测试：ファイル・マクロ・補完・印刷・起動
final class FullRetest9FileTests: FullRetest9TestCase {

    override func setUpWithError() throws {
        try super.setUpWithError()
        try XCTSkipUnless(NSDocumentController.shared is SakuraDocumentController, "先にふつうの NSDocumentController が作られている：macos/tools/alone-tests.sh で動かす")
    }

    /// App の「開く」と同じ道（SakuraDocumentController）で開く
    @discardableResult
    private func openLikeApp(_ url: URL, encoding: EditorEncoding? = nil) throws -> (document: SakuraDocument, view: EditorTextView, already: Bool) {
        if let encoding { SakuraDocument.requestedEncodings[SakuraDocument.encodingKey(url)] = encoding }
        var opened: SakuraDocument?, already = false, done = false
        NSDocumentController.shared.openDocument(withContentsOf: url, display: true) { document, was, _ in
            opened = document as? SakuraDocument
            already = was
            done = true
        }
        XCTAssertTrue(waitUntil { done }, url.lastPathComponent)
        spin(0.05)
        let document = try XCTUnwrap(opened, url.lastPathComponent)
        if !already { documents.append(document) }
        return (document, try XCTUnwrap(document.editorWindowController?.textView), already)
    }

    private func write(_ name: String, _ data: Data) throws -> URL {
        let url = workDir.appendingPathComponent(name)
        try data.write(to: url)
        return url
    }

    private func call(_ view: EditorTextView, _ code: Int, _ arguments: String...) { _ = MacroHost.handleCommand(code, arguments, view: view) }

    // MARK: - A18：ほかの窓口で開いているファイルに「名前を付けて保存」

    func testSaveAsOverAFileOpenInAnotherWindow() throws {
        let text = "first window\r\n", folder = workDir.path
        for (name, saveAs) in [("同じ名前", "used.txt"), ("リンク", "link.txt")] {
            let used = try write("used.txt", text), link = workDir.appendingPathComponent("link.txt")
            try? FileManager.default.removeItem(at: link)
            try FileManager.default.createSymbolicLink(atPath: link.path, withDestinationPath: used.path)
            let (owner, ownerView, _) = try openLikeApp(used), (other, view) = try untitled("second window")
            ownerView.setCaret(pos(0, 0))
            type(ownerView, "not saved yet ")
            messages = []
            var error: Error?, done = false
            other.save(to: URL(fileURLWithPath: folder + "/" + saveAs), ofType: "public.plain-text", for: .saveAsOperation) { error = $0; done = true }
            XCTAssertTrue(waitUntil { done })
            spin(0.2)
            XCTAssertTrue(NSDocumentController.shared.documents.contains(owner), "\(name)：先に開いていた窓口は開いたまま")
            XCTAssertEqual(owner.editor.text, "not saved yet " + text, name)
            XCTAssertEqual(try String(contentsOf: used, encoding: .utf8), text, "\(name)：ファイルは変わらない")
            XCTAssertNotNil(error, name)
            XCTAssertEqual(messages.count, 1, name)
            XCTAssertTrue(messages.first?.contains("他のウィンドウで使用中") == true, "\(messages)")
            XCTAssertNil(other.fileURL, name)
            _ = view
            close(owner)
            close(other)
        }
        // ほかの名前なら保存できる。自分のファイルにも上書きできる
        let (mine, view) = try untitled("new")
        for _ in 0 ..< 2 {
            var done = false, error: Error?
            mine.save(to: workDir.appendingPathComponent("new.txt"), ofType: "public.plain-text", for: .saveAsOperation) { error = $0; done = true }
            XCTAssertTrue(waitUntil { done })
            XCTAssertNil(error)
            type(view, "!")
        }
        XCTAssertEqual(try String(contentsOf: workDir.appendingPathComponent("new.txt"), encoding: .utf8), "!new")
    }

    // MARK: - B27：印刷の、組み合わせて出す文字

    func testPrintedCombiningCharacters() throws {
        /// 印刷した 1 行の、インクのある範囲（左端・右端。点）と、赤い点があるか
        func ink(_ text: String) throws -> (left: Int, right: Int, red: Bool) {
            let (document, view) = try open("print.txt", text + "\n")
            defer { close(document) }
            let setting = PrintCore.setting(at: 0)
            setting.fontHeight = 60
            setting.fontWidth = 30
            setting.lineNumber = false
            setting.headers = ["", "", ""]
            setting.footers = ["", "", ""]
            let layout = document.editor.makePrintLayout(setting)
            let pages = PrintPagesView(layout: layout, renderer: PrintPageRenderer(layout: layout), view: view.expandParameterView)
            let width = Int(CGFloat(layout.paperWidth) * PrintPagesView.unitsToPoints), height = Int(CGFloat(layout.paperHeight) * PrintPagesView.unitsToPoints / 4)
            let context = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.setFillColor(CGColor(gray: 1, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            context.translateBy(x: 0, y: CGFloat(height))
            context.scaleBy(x: 1, y: -1)
            pages.drawPage(0, in: context)
            let data = context.data!.assumingMemoryBound(to: UInt8.self)
            var left = Int.max, right = -1, red = false
            for y in 0 ..< height {
                for x in 0 ..< width {
                    let i = (y * width + x) * 4, (r, g, b) = (Int(data[i]), Int(data[i + 1]), Int(data[i + 2]))
                    guard min(r, g, b) < 200 else { continue }
                    left = min(left, x)
                    right = max(right, x)
                    if r > g + 80, r > b + 80 { red = true }
                }
            }
            return (left, right, red)
        }
        let em = try ink("■").right - ink("■").left
        XCTAssertGreaterThan(em, 8)
        for (text, like) in [("か\u{3099}", "が"), ("ハ\u{309A}", "パ"), ("e\u{301}", "é"), ("\u{1112}\u{1161}\u{11AB}", "한"), ("👍🏽", "👍"), ("👨\u{200D}👩\u{200D}👧", "👍"), ("🇯🇵", "👍"),
                             ("a\u{202E}", "a"), ("a\u{2066}", "a"), ("a\u{200D}", "a")] {
            let got = try ink(text), want = try ink(like)
            XCTAssertLessThan(abs(got.right - want.right), em / 3 + 1, "「\(text)」の右端 \(got.right)、「\(like)」の右端 \(want.right)（全角 1 字 \(em)）")
            XCTAssertLessThan(abs(got.left - want.left), em / 3 + 1, "「\(text)」の左端 \(got.left)、「\(like)」の左端 \(want.left)")
        }
        XCTAssertTrue(try ink("❤\u{FE0F}").red, "色の付いた絵文字")
        // 後ろの字の位置は変わらない（送り幅の合計は同じ）
        for text in ["か\u{3099}■", "👍🏽■", "a\u{202E}■"] {
            let (document, view) = try open("advance.txt", text + "\n"), layout = document.editor.makePrintLayout(PrintCore.setting(at: 0))
            let runs = layout.page(0, view: view.expandParameterView).runs
            XCTAssertTrue(runs.contains { $0.text.contains("■") }, "\(runs.map(\.text))")
            close(document)
        }
    }

    // MARK: - B42：開き直しても、ブックマークと一時的なタイプが残る

    func testReopenKeepsBookmarksAndType() throws {
        let url = try write("marks.txt", lines(30)), (document, view, _) = try openLikeApp(url), editor = document.editor
        func marks() -> [Int] { (0 ..< editor.lineCount).filter { editor.isBookmarked($0) } }
        editor.setBookmark(true, line: 4)
        editor.setBookmark(true, line: 9)
        view.setCaret(pos(12, 0))
        document.reopen(encoding: editor.encoding, confirm: false)
        XCTAssertEqual(marks(), [4, 9], "開き直す")
        editor.setBookmark(false, line: 4)
        document.reopen(encoding: editor.encoding, confirm: false)
        XCTAssertEqual(marks(), [9], "消したものは戻らない")
        // ほかの App が書き足した
        try Data(lines(31).utf8).write(to: url)
        document.reopen(encoding: editor.encoding, confirm: false)
        XCTAssertEqual(marks(), [9], "書き足されたファイルの再読込")
        XCTAssertEqual(editor.lineCount, 31)
        let was = editor.typeIndex, other = was == 1 ? 2 : 1
        XCTAssertTrue(editor.changeTypeTemporarily(other))
        document.reopen(encoding: editor.encoding, confirm: false)
        XCTAssertEqual(editor.typeIndex, other, "一時適用したタイプ")
        // 文字コードを替えて開き直したら、「最近使ったファイル」の文字コードも新しいもの（次に選んでも「違う文字コードで開く」と言わない）
        document.reopen(encoding: 0, confirm: false)
        XCTAssertEqual(editor.encoding, 0)
        XCTAssertEqual(EditorCore.recentFile(path: url.path)?.encoding, 0)
        messages = []
        (NSDocumentController.shared as? SakuraDocumentController)?.openRecentFile(path: url.path)
        spin(0.2)
        XCTAssertEqual(messages, [])
    }

    // MARK: - C44：オプションを付けてファイルを開いたとき、無題の窓口を作らない

    func testLaunchWithOptionsAndAFileFromFinder() throws {
        for document in NSDocumentController.shared.documents { document.close() }
        try XCTSkipUnless(NSDocumentController.shared.documents.isEmpty, "ほかのテストの文書が残っている")
        let saved = (LaunchOptions.current, LaunchOptions.isLaunching, LaunchOptions.untitledDeferred, LaunchOptions.opensTestFile)
        defer { (LaunchOptions.current, LaunchOptions.isLaunching, LaunchOptions.untitledDeferred, LaunchOptions.opensTestFile) = saved }
        restore { for case let document as SakuraDocument in NSDocumentController.shared.documents { self.close(document) } }
        let macro = try write("launch.mac", "InsText('from macro ');\r\n")
        LaunchOptions.current = CommandLineOptions.parse(["-Y=2", "-M=\(macro.path)"])
        LaunchOptions.opensTestFile = false
        LaunchOptions.isLaunching = true
        // macOS から渡されたファイルを開いている途中で、起動の終わりになった
        LastWindowCheck.beginOpening()
        LaunchOptions.finishLaunching()
        XCTAssertEqual(NSDocumentController.shared.documents.count, 0, "無題の窓口を作らない")
        spin(0.4)
        XCTAssertEqual(NSDocumentController.shared.documents.count, 0)
        let (document, view) = try open("given.txt", "a\nb\nc\n")
        LastWindowCheck.endOpening()
        view.setCaret(pos(0, 0))
        XCTAssertTrue(waitUntil(3) { document.editor.text.hasPrefix("from macro ") }, "マクロは、開いたファイルで動く：\(document.editor.text)")
        XCTAssertEqual(NSDocumentController.shared.documents.count, 1)
        // ファイルがなければ、無題の窓口で動く
        close(document)
        LaunchOptions.isLaunching = true
        LaunchOptions.finishLaunching()
        let blank = try XCTUnwrap(NSDocumentController.shared.documents.first as? SakuraDocument, "無題の窓口")
        documents.append(blank)
        XCTAssertTrue(waitUntil(3) { blank.editor.text == "from macro " }, blank.editor.text)
    }

    // MARK: - C45：「置換中」の小さい窓口を閉じたら、前の入力先へ

    func testReplaceRunningPanelGivesTheKeyBack() throws {
        final class Window: NSPanel {
            var made = 0
            override func makeKey() { made += 1; super.makeKey() }
        }
        func window(_ x: CGFloat) -> Window {
            let window = Window(contentRect: NSRect(x: x, y: 200, width: 300, height: 200), styleMask: [.titled], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.orderFront(nil)
            restore { window.orderOut(nil) }
            return window
        }
        let editor = window(100), dialog = window(500), delay = ReplaceRunningPanel.showDelay
        ReplaceRunningPanel.showDelay = 0
        defer { ReplaceRunningPanel.showDelay = delay }
        for dialogShown in [true, false] {
            KeyWindowStub.start(dialogShown ? dialog : editor)
            NSApp.retest9_exchangeKeyWindow()
            defer {
                NSApp.retest9_exchangeKeyWindow()
                KeyWindowStub.stop()
            }
            let running = ReplaceRunningPanel(parent: editor)
            _ = running.update(count: 1, line: 1, lineCount: 10)
            XCTAssertTrue(running.isShown)
            (editor.made, dialog.made) = (0, 0)
            running.close()
            XCTAssertEqual([editor.made, dialog.made], dialogShown ? [0, 1] : [1, 0], dialogShown ? "置換ダイアログに戻る" : "編集画面に戻る")
        }
    }

    // MARK: - C52：「置換」の範囲

    func testReplaceDialogChoosesTheSelection() throws {
        let (document, view) = try open("range.txt", String(repeating: "0123456789", count: 12) + "\nsecond line\nthird line\n")
        func area() throws -> Bool {
            view.showReplacePanel(nil)
            let panel = try XCTUnwrap(view.replacePanel?.window), radio = try XCTUnwrap(find("replaceSelectedArea", in: panel.contentView) as? NSButton)
            defer { panel.orderOut(nil) }
            return radio.state == .on
        }
        view.clearSelection()
        XCTAssertFalse(try area(), "選択なし")
        view.setSelection(from: pos(1, 0), to: pos(2, 3))
        XCTAssertTrue(try area(), "2 行の選択")
        view.setSelection(from: pos(1, 0), to: pos(1, 3))
        XCTAssertFalse(try area(), "1 行の中の選択")
        view.setBoxSelection(EditorBoxRange(top: 0, bottom: 2, left: 1, right: 4))
        XCTAssertTrue(try area(), "3 行の矩形選択")
        view.setBoxSelection(EditorBoxRange(top: 1, bottom: 1, left: 1, right: 4))
        XCTAssertFalse(try area(), "1 行の矩形選択")
        view.clearSelection()
        // 折り返した 1 行の中
        _ = document.editor.setWrap(.settingWidth, columns: 20)
        view.contentDidChange()
        view.setSelection(from: pos(0, 4), to: pos(0, 11))
        XCTAssertFalse(try area(), "画面の 1 行の中")
        view.setSelection(from: pos(0, 4), to: pos(0, 50))
        XCTAssertTrue(try area(), "折り返した長い行の、画面の 3 行")
    }

    // MARK: - C53：字が失われたら、ビューモード

    func testLossyFilesOpenInViewMode() throws {
        let hook = SakuraDocument.lostSomeMessageHook
        defer { SakuraDocument.lostSomeMessageHook = hook }
        var lost = 0
        SakuraDocument.lostSomeMessageHook = { _ in lost += 1 }
        let wide = "日本語の文章です。\r\n二行目です。\r\n".data(using: .utf16LittleEndian)!, bom = Data([0xFF, 0xFE])
        let whole = try write("whole.txt", bom + wide), cut = try write("cut.txt", bom + wide.dropLast()), utf8 = try write("utf8.txt", "UTF-8 の文章、漢字、カタカナ\r\n")
        func check(_ name: String, _ document: SakuraDocument, _ want: Bool) throws {
            spin(0.1)
            XCTAssertEqual(lost > 0, want, "\(name)：知らせ")
            XCTAssertEqual(document.editor.viewMode, want, "\(name)：ビューモード")
            let before = document.editor.changeCount
            type(try XCTUnwrap(document.editorWindowController?.textView), "x")
            XCTAssertEqual(document.editor.changeCount == before, want, "\(name)：打っても入らない")
            document.updateChangeCount(.changeCleared)
            lost = 0
        }
        try check("ふつうの UTF-16", openLikeApp(whole).document, false)
        let broken = try openLikeApp(cut).document
        try check("途中で切れた UTF-16", broken, true)
        close(broken)
        let again = try openLikeApp(utf8).document
        again.reopen(encoding: 1, confirm: false)
        try check("違う文字コードで開き直す", again, true)
        again.reopen(encoding: 1, confirm: false)
        try check("もう一度（ファイルが変わったときの再読込なども同じ）", again, true)
        again.reopen(encoding: 4, confirm: false)
        XCTAssertEqual(again.editor.text, "UTF-8 の文章、漢字、カタカナ\r\n")
        try check("正しい文字コードで開き直したら打てる（知らせもない）", again, false)
        let blank = try untitled().0
        blank.replace(with: cut)
        try check("閉じて開く", blank, true)
    }

    /// 自分で決めた・頼んだビューモードは、開き直してもそのまま（原版 ReloadCurrentFile）
    func testChosenViewModeStaysAfterReopening() throws {
        let hook = SakuraDocument.lostSomeMessageHook
        defer { SakuraDocument.lostSomeMessageHook = hook }
        SakuraDocument.lostSomeMessageHook = { _ in }
        let utf8 = try write("utf8.txt", "UTF-8 の文章、漢字、カタカナ\r\n"), key = SakuraDocument.encodingKey(utf8)
        func reopen(_ document: SakuraDocument, lossy: Bool) { document.reopen(encoding: lossy ? 1 : 4, confirm: false) }
        let (document, view, _) = try openLikeApp(utf8)
        view.toggleViewMode(nil)
        reopen(document, lossy: false)
        XCTAssertTrue(document.editor.viewMode, "メニューで入れた")
        reopen(document, lossy: true)
        reopen(document, lossy: false)
        XCTAssertTrue(document.editor.viewMode, "その後で字が失われて、直った")
        view.toggleViewMode(nil)
        reopen(document, lossy: false)
        XCTAssertFalse(document.editor.viewMode, "メニューでやめた")
        reopen(document, lossy: true)
        view.toggleViewMode(nil)
        view.toggleViewMode(nil)
        reopen(document, lossy: false)
        XCTAssertTrue(document.editor.viewMode, "字が失われてから、自分で入れ直した")
        // 「読み取り専用ファイルとして開く」・コマンドラインの -R で、字が失われた
        let asked = try untitled().0
        close(document)
        SakuraDocument.requestedViewModes.insert(key)
        SakuraDocument.requestedEncodings[key] = 1
        asked.replace(with: utf8)
        XCTAssertTrue(asked.editor.viewMode)
        reopen(asked, lossy: false)
        XCTAssertTrue(asked.editor.viewMode, "読み取り専用で開いた")
        asked.closeToUntitled(nil)
        asked.replace(with: utf8)
        reopen(asked, lossy: true)
        LaunchOptions.apply(to: try XCTUnwrap(asked.editorWindowController?.textView), isNew: true, options: CommandLineOptions.parse(["-R"]))
        reopen(asked, lossy: false)
        XCTAssertTrue(asked.editor.viewMode, "-R")
    }

    /// ビューモードは、その文書を閉じるまで（原版 CEditDoc::InitDoc）：同じ窓口に次のファイルを開いたら打てる
    func testViewModeEndsWithTheDocument() throws {
        let hook = SakuraDocument.lostSomeMessageHook
        defer { SakuraDocument.lostSomeMessageHook = hook }
        SakuraDocument.lostSomeMessageHook = { _ in }
        let utf8 = try write("utf8.txt", "UTF-8 の文章、漢字、カタカナ\r\n")
        let next = try write("next.txt", "plain\n"), last = try write("last.txt", "plain\n")	// 別のファイル：前にいた位置が履歴から戻る
        func check(_ name: String, _ document: SakuraDocument, _ text: String) throws {
            XCTAssertFalse(document.editor.viewMode, name)
            type(try XCTUnwrap(document.editorWindowController?.textView), "x")
            XCTAssertEqual(document.editor.text, "x" + text, "\(name)：打てる")
            document.updateChangeCount(.changeCleared)
            close(document)
        }
        func lossy() throws -> SakuraDocument {
            let document = try openLikeApp(utf8).document
            document.reopen(encoding: 1, confirm: false)	// JIS：字が失われる
            XCTAssertTrue(document.editor.viewMode)
            return document
        }
        let first = try lossy()
        first.closeToUntitled(nil)
        try check("閉じて(無題)", first, "")
        let second = try lossy()
        second.closeAndOpenChosen([next], confirmed: second.editor.changeCount)
        try check("閉じて開く", second, "plain\n")
        let third = try untitled().0
        SakuraDocument.requestedViewModes.insert(SakuraDocument.encodingKey(utf8))	// 「開く」の「読み取り専用ファイルとして開く」
        third.replace(with: utf8)
        XCTAssertTrue(third.editor.viewMode)
        third.closeAndOpenChosen([last], confirmed: third.editor.changeCount)
        try check("読み取り専用で開いた後", third, "plain\n")
        // マクロの FileReopenJIS(1)・FileClose()・InsText()
        let (fourth, view, _) = try openLikeApp(utf8)
        call(view, 30112, "1")
        XCTAssertTrue(fourth.editor.viewMode)
        call(view, 30105)
        call(view, 30606, "macro")
        XCTAssertEqual(fourth.editor.text, "macro")
        fourth.updateChangeCount(.changeCleared)
    }

    /// 「閉じて開く」の間に打って、もう一度の確認で「キャンセル」：選んだ文字コードと「読み取り専用」を残さない
    func testCancelledCloseAndOpenForgetsTheChoices() throws {
        let (document, view) = try open("first.txt", "first"), second = try write("second.txt", "second"), key = SakuraDocument.encodingKey(second)
        func choose() throws -> NSWindow {
            SakuraDocument.requestedViewModes.insert(key)
            SakuraDocument.requestedEncodings[key] = 0
            let confirmed = document.editor.changeCount
            type(view, "a")
            document.closeAndOpenChosen([second], confirmed: confirmed)
            XCTAssertTrue(waitUntil { document.editorWindowController?.window?.attachedSheet != nil })
            return try XCTUnwrap(document.editorWindowController?.window?.attachedSheet, "もう一度の確認")
        }
        func buttons(_ view: NSView?) -> [NSButton] { (view?.subviews ?? []).flatMap { ($0 as? NSButton).map { [$0] } ?? buttons($0) } }
        func answer(_ sheet: NSWindow, cancel: Bool) throws {
            let all = buttons(sheet.contentView).filter { !$0.isHidden && $0.bezelStyle != .helpButton && !$0.title.isEmpty }
            let escape = try XCTUnwrap(all.first { $0.keyEquivalent == "\u{1b}" })
            (cancel ? escape : try XCTUnwrap(all.first { $0 !== escape && $0.keyEquivalent != "\r" })).performClick(nil)
            XCTAssertTrue(waitUntil { document.editorWindowController?.window?.attachedSheet == nil })
            spin(0.1)
        }
        try answer(choose(), cancel: true)
        XCTAssertEqual(document.fileURL?.lastPathComponent, "first.txt")
        XCTAssertFalse(SakuraDocument.requestedViewModes.contains(key))
        XCTAssertNil(SakuraDocument.requestedEncodings[key])
        // 閉じてよければ、選んだとおりに開く
        try answer(choose(), cancel: false)
        XCTAssertEqual(document.fileURL?.lastPathComponent, "second.txt")
        XCTAssertTrue(document.editor.viewMode, "読み取り専用")
        XCTAssertEqual(document.editor.encoding, 0, "選んだ文字コード")
        XCTAssertFalse(SakuraDocument.requestedViewModes.contains(key))
        XCTAssertNil(SakuraDocument.requestedEncodings[key])
    }

    // MARK: - D41：キーマクロを書けなかったら、知らせて、前のファイルを残す

    func testKeyMacroOnAFullDisk() throws {
        let old = "// 前からあるマクロ\r\n", target = try write("saved.mac", old)
        let long = try write("long.mac", String(repeating: "InsText('0123456789');\r\n", count: 400))
        let (_, view) = try untitled()
        let recorder = KeyMacroRecorder.shared, saved = (recorder.calls, recorder.loadedKeyMacro, EditorTextView.chooseKeyMacroSaveURL, MacroHost.showError)
        var shown: [String] = []
        defer { (recorder.calls, recorder.loadedKeyMacro, EditorTextView.chooseKeyMacroSaveURL, MacroHost.showError) = saved }
        MacroHost.showError = { shown.append($1) }
        EditorTextView.chooseKeyMacroSaveURL = { _, _ in target }
        recorder.calls = MacroCore.loadKeyMacroFile(long.path).calls
        XCTAssertEqual(recorder.calls.count, 400)
        // 1000 バイトより後は書けない（ディスクがいっぱいのときと同じように、書くのが途中で失敗する）
        let signal = signal(SIGXFSZ, SIG_IGN)
        var limit = rlimit()
        getrlimit(RLIMIT_FSIZE, &limit)
        var small = rlimit(rlim_cur: 1000, rlim_max: limit.rlim_max)
        setrlimit(RLIMIT_FSIZE, &small)
        view.saveKeyMacro(nil)
        setrlimit(RLIMIT_FSIZE, &limit)
        Darwin.signal(SIGXFSZ, signal)
        XCTAssertEqual(shown.count, 1, "書けなかったと知らせる")
        XCTAssertEqual(try String(contentsOf: target, encoding: .utf8), old, "前のファイルが残る")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: workDir.path).filter { $0.hasPrefix("saved") }, ["saved.mac"], "作りかけのファイルを残さない")
        // 書けるようになったら保存できる
        shown = []
        view.saveKeyMacro(nil)
        XCTAssertEqual(shown, [])
        XCTAssertEqual(MacroCore.loadKeyMacroFile(target.path).calls.count, 400)
    }

    // MARK: - D47：マクロのヘルプのリンク

    func testEveryLinkOfTheMacroHelpExists() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../../help/macro/source").standardizedFileURL
        let files = try XCTUnwrap(FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil)).compactMap { $0 as? URL }.filter { $0.pathExtension == "html" }
        XCTAssertGreaterThan(files.count, 300)
        let link = try NSRegularExpression(pattern: "(?:href|src)=\"([^\"#?:]+)[\"#?]", options: .caseInsensitive)
        var count = 0, seen: [String: Bool] = [:]
        for file in files {
            guard let text = (try? String(contentsOf: file, encoding: .utf8)) ?? (try? String(contentsOf: file, encoding: .shiftJIS)) else { XCTFail("読めない \(file.path)"); continue }
            for match in link.matches(in: text, range: NSRange(location: 0, length: (text as NSString).length)) {
                let target = (text as NSString).substring(with: match.range(at: 1)), path = file.deletingLastPathComponent().appendingPathComponent(target).standardizedFileURL.path
                count += 1
                let exists = seen[path] ?? FileManager.default.fileExists(atPath: path)
                seen[path] = exists
                XCTAssertTrue(exists, "\(file.path.dropFirst(root.path.count)) → \(target)")
            }
        }
        XCTAssertGreaterThan(count, 1500)
    }

    // MARK: - D51：応答ファイルの頭の BOM

    func testResponseFileWithBOM() {
        for text in ["-R\r\n", "\u{FEFF}-R\r\n"] {
            let options = CommandLineOptions.parse(["-@=resp.txt"], currentDirectory: "/tmp") { $0.hasSuffix("resp.txt") ? text : nil }
            XCTAssertTrue(options.viewMode, "\(text.debugDescription) の -R")
            XCTAssertEqual(options.allFiles, [], text.debugDescription)
        }
    }

    // MARK: - D55：F6 で選んで「次を検索」が見つからなかったとき、なくなった選択の色が残らない

    func testSelectionColorsAfterAFailedSearch() throws {
        let (_, view) = try open("lock.txt", lines(12))
        for first in ["F6 → 選ぶ", "選ぶ → F6"] {
            for up in [true, false] {
                view.clearSelection()
                view.setCaret(pos(6, 3))
                view.scroll(.zero)
                view.needsDisplay = true
                let kept = KeptPicture(view), move = { for _ in 0 ..< 3 { up ? view.moveUpAndModifySelection(nil) : view.moveDownAndModifySelection(nil) } }
                if first.hasPrefix("F6") { view.beginSelection(nil) }
                move()
                if !first.hasPrefix("F6") { view.beginSelection(nil) }
                XCTAssertEqual(kept.differences(), 0, "\(first)・\(up ? "上へ" : "下へ") \(kept.detail)")
                view.setSearchKey("zzzz", options: EditorCore.searchSettings.options)
                for time in 1 ... 2 {
                    view.searchNextCommand()
                    XCTAssertEqual(kept.differences(), 0, "\(first)・\(up ? "上へ" : "下へ")・見つからない \(time) 回目 \(kept.detail)")
                }
                view.clearSelection()
            }
        }
    }

    // MARK: - D58：フルスクリーンのとき、「ファイル内容比較」の「左右に並べて表示」は並べない

    func testCompareDoesNotTileFullScreenWindows() throws {
        keepSettings()
        let left = try controller(open("left.txt", "abc\n").0), right = try controller(open("right.txt", "abd\n").0)
        let hook = CompareDialogController.runModal
        defer {
            WindowStub.reset()
            CompareDialogController.runModal = hook
        }
        CompareDialogController.runModal = { dialog in
            dialog.page.setChecked("IDC_CHECK_TILE_H", true)
            dialog.press("IDOK")
            return dialog.isAccepted
        }
        for full in [left, right] {
            let frames = try [left, right].map { try XCTUnwrap($0.window).frame }
            WindowStub.fullScreen = [try XCTUnwrap(full.window)]
            messages = []
            left.textView.setCaret(pos(0, 0))
            right.textView.setCaret(pos(0, 0))
            left.textView.compareFiles(nil)
            XCTAssertEqual(try [left, right].map { try XCTUnwrap($0.window).frame }, frames, "大きさ・位置を変えない")
            XCTAssertEqual(messages, ["異なる箇所が見つかりました。"], "比べるのはする")
            WindowStub.reset()
        }
        left.textView.setCaret(pos(0, 0))
        right.textView.setCaret(pos(0, 0))
        left.textView.compareFiles(nil)
        let area = try XCTUnwrap(left.window?.screen ?? NSScreen.main).visibleFrame
        XCTAssertEqual(left.window?.frame.width ?? 0, area.width / 2, accuracy: 1, "ふつうの窓口は並べる")
        XCTAssertEqual(right.window?.frame.minX ?? 0, area.midX, accuracy: 1)
    }

    // MARK: - D66：Finder からフォルダーを落としたら、App を手前に

    func testDroppingAFolderActivatesTheApp() throws {
        let (_, view) = try open("drop.txt", "a\n"), choose = EditorTextView.chooseFilesInFolder
        var asked: [URL] = []
        EditorTextView.chooseFilesInFolder = { folder, completion in asked.append(folder); completion(nil) }
        defer { EditorTextView.chooseFilesInFolder = choose }
        let folder = workDir.appendingPathComponent("folder")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        ActivateStub.count = 0
        ActivateStub.run { view.openDroppedFiles([folder]) }
        XCTAssertEqual(asked.map(\.lastPathComponent), ["folder"])
        XCTAssertGreaterThan(ActivateStub.count, 0, "Finder が手前のままだと、「開く」ダイアログがその後ろに隠れる")
    }

    // MARK: - D75：「DIFF差分表示」の一覧のダブルクリック

    func testDiffListDoubleClickIsOK() throws {
        let (_, view) = try open("one.txt", "a\n")
        _ = try open("two.txt", "b\n")
        let dialog = try XCTUnwrap(DiffDialogController(view: view)), list = try XCTUnwrap(dialog.page.list("IDC_LIST_DIFF_FILES"))
        XCTAssertGreaterThan(list.rows.count, 0)
        XCTAssertNotNil(list.onDoubleClick, "原版 OnLbnDblclk：OK と同じ")
    }

    // MARK: - D81：もう開いているファイルを、違う文字コードで開く

    func testOpeningAnOpenFileWithAnotherEncoding() throws {
        let url = try write("same.txt", "abc\n日本語\n"), document = try openLikeApp(url).document
        for (name, encoding, told) in [("自動選択", nil, false), ("同じ UTF-8", 4, false), ("SJIS", 0, true)] as [(String, EditorEncoding?, Bool)] {
            messages = []
            let again = try openLikeApp(url, encoding: encoding)
            XCTAssertTrue(again.already && again.document === document, name)
            XCTAssertEqual(document.editor.encoding, 4, "\(name)：文字コードは替えない")
            XCTAssertEqual(messages.count, told ? 1 : 0, "\(name)：\(messages)")
            if told { XCTAssertTrue(messages.first?.contains("開き直す") == true, "\(messages)") }
        }
        // 「閉じて開く」
        let other = try untitled().0
        messages = []
        SakuraDocument.requestedEncodings[SakuraDocument.encodingKey(url)] = 0
        other.replace(with: url)
        XCTAssertEqual(messages.count, 1, "閉じて開く：\(messages)")
        XCTAssertNil(SakuraDocument.requestedEncodings[SakuraDocument.encodingKey(url)])
    }

    // MARK: - D82：「開く」の「読み取り専用ファイルとして開く」

    private func outermost(_ view: NSView) -> NSView { view.superview.map(outermost) ?? view }

    func testOpenPanelHasReadOnlyCheck() throws {
        let language = L10n.language
        defer { L10n.language = language; EditorCore.uiLanguage = L10n.coreLanguage }
        for (name, word) in [("ja", "読み取り専用"), ("en", "read-only"), ("zh-Hans", "只读")] {
            L10n.language = name
            EditorCore.uiLanguage = L10n.coreLanguage
            var boxes: [NSView] = []	// 部品は上の view を持っていないので、比べ終わるまで残しておく
            func buttons(_ mode: FileDialogAccessory.Mode) -> [NSButton] {
                let accessory = FileDialogAccessory(mode: mode, encoding: mode == .open ? ECEncodingAutoDetect : 4), box = NSView(frame: NSRect(x: 0, y: 0, width: 700, height: 140))
                boxes.append(box)
                accessory.view.translatesAutoresizingMaskIntoConstraints = false
                box.addSubview(accessory.view)
                NSLayoutConstraint.activate([accessory.view.leadingAnchor.constraint(equalTo: box.leadingAnchor), accessory.view.trailingAnchor.constraint(equalTo: box.trailingAnchor),
                                             accessory.view.topAnchor.constraint(equalTo: box.topAnchor)])
                box.layoutSubtreeIfNeeded()
                func all(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(all) }
                return all(accessory.view).compactMap { $0 as? NSButton }
            }
            func checks(_ mode: FileDialogAccessory.Mode) -> [NSButton] { buttons(mode).filter { !($0 is NSPopUpButton) } }
            let open = checks(.open)
            XCTAssertTrue(open.contains { $0.title.contains(word) }, "\(name)：\(open.map(\.title))")
            for button in open { XCTAssertGreaterThanOrEqual(button.frame.width + 0.5, button.fittingSize.width, "\(name)「\(button.title)」が切れない") }
            XCTAssertFalse(open.contains { $0.title.contains("&") || $0.title.contains("(R)") }, "\(open.map(\.title))")
            XCTAssertFalse(checks(.save).contains { $0.title.contains(word) }, "\(name)：保存のパネルには出ない")
            // 「CP」は文字コードの欄のすぐ右、「読み取り専用…」は欄の下
            let all = buttons(.open), code = try XCTUnwrap(all.first { $0 is NSPopUpButton }), top = outermost(code)
            let popup = code.convert(code.bounds, to: top), cp = try XCTUnwrap(all.first { $0.title == "CP" }), only = try XCTUnwrap(all.first { $0.title.contains(word) })
            let cpFrame = cp.convert(cp.bounds, to: top), onlyFrame = only.convert(only.bounds, to: top)
            XCTAssertLessThan(abs(cpFrame.minX - popup.maxX), 14, "\(name)：欄 \(popup)、CP \(cpFrame)")
            XCTAssertEqual(cpFrame.midY, popup.midY, accuracy: 4, name)
            XCTAssertEqual(onlyFrame.minX, popup.minX, accuracy: 6, name)
            XCTAssertFalse(onlyFrame.insetBy(dx: 0, dy: 1).intersects(popup), "\(name)：重ならない")
        }
    }

    // MARK: - D83：「閉じて(無題)」の後の「オープン後自動実行マクロ」

    func testOpenedMacroRunsAfterCloseToUntitled() throws {
        keepSettings()
        restore { MacroCommands.forgetLoaded() }
        let macro = try write("opened.js", "SetCookie('window', 'n', String(Number(GetCookieDefault('window', 'n', '0')) + 1));")
        set(["Name[011]": "", "File[011]": macro.path, "ReloadWhenExecute[011]": "1", "nMacroOnOpened": "11"], section: "Macro")
        let document = try openLikeApp(write("text.txt", "text\n")).document
        func count() -> String { document.editor.cookie(scope: "window", name: "n") ?? "0" }
        XCTAssertTrue(waitUntil { count() == "1" }, "開いたとき：\(count()) 回")
        document.closeToUntitled(nil)
        XCTAssertTrue(waitUntil(1) { count() == "2" }, "「閉じて(無題)」の後：\(count()) 回")
        XCTAssertNil(document.fileURL)
    }

    // MARK: - D84：補完の一覧の、最初の候補の説明

    func testKeywordHelpOfTheFirstCandidate() throws {
        let help = try write("tip.khp", "apple /// a red fruit\napricot /// an orange fruit\n")
        let (_, view) = try open("words.txt", "apple apricot banana\nap"), window = try XCTUnwrap(view.window)
        setType(view, ["bUseKeyWordHelp": "1", "KDct[00]": "1,help,\(help.path)", "bUseHokanByFile": "1", "szHokanFile": "", "bUseHokanByKeyword": "0", "bHokanLoHiCase": "0"])
        restore { view.hokanHide() }
        window.setFrame(NSRect(x: 100, y: 200, width: 700, height: 400), display: false)
        func tip() -> String? { view.keywordTip.flatMap { $0.isVisible ? $0.label.stringValue : nil } }
        func press(_ code: Int, _ character: Int) {
            _ = view.hokanHandleKey(key(code, String(UnicodeScalar(character)!), window: window))
            spin(0.02)
        }
        view.setCaret(pos(1, 2))
        CommandTable.perform(31430, from: view)
        spin(0.05)
        XCTAssertEqual(view.hokanWindow?.selectedWord, "apple")
        XCTAssertEqual(tip(), "a red fruit", "一覧が出たときから")
        press(125, NSDownArrowFunctionKey)
        XCTAssertEqual(tip(), "an orange fruit")
        press(126, NSUpArrowFunctionKey)
        XCTAssertEqual(tip(), "a red fruit")
        view.hokanHide()
        XCTAssertNil(tip(), "一覧を閉じたら消える")
        // 画面の右端：説明は一覧の左に。一覧に重ならず、画面からはみ出さない
        let screen = try XCTUnwrap(window.screen ?? NSScreen.main).visibleFrame
        window.setFrame(NSRect(x: screen.maxX - 330, y: 200, width: 330, height: 400), display: false)
        view.selectAll(nil)
        type(view, "apple apricot banana\n" + String(repeating: " ", count: 24) + "ap")
        view.setCaret(pos(1, 26))
        CommandTable.perform(31430, from: view)
        spin(0.05)
        press(125, NSDownArrowFunctionKey)
        let list = try XCTUnwrap(view.hokanWindow?.panel.frame), shown = try XCTUnwrap(view.keywordTip)
        XCTAssertTrue(shown.isVisible)
        XCTAssertFalse(shown.frame.intersects(list.insetBy(dx: 2, dy: 2)), "一覧 \(list)、説明 \(shown.frame)")
        XCTAssertTrue(screen.contains(shown.frame), "画面 \(screen)、説明 \(shown.frame)")
    }

    // MARK: - D85：新しい文書のタイプを変えたら、そのタイプの文字コード・改行コード

    func testNewDocumentTakesTheDefaultsOfTheType() throws {
        let type = EditorCore.typeIndex(ofExtension: "bat")
        set(["eDefaultCodetype": "0", "bDefaultBom": "0", "eDefaultEoltype": "2"], section: "Types(\(type))")
        func check(_ name: String, _ document: SakuraDocument, _ encoding: EditorEncoding, _ eol: EditorEol) {
            XCTAssertEqual(document.editor.encoding, encoding, "\(name)：文字コード")
            XCTAssertEqual(document.editor.newLineEol, eol, "\(name)：改行コード")
            XCTAssertFalse(document.editor.isModified, name)
        }
        let blank = try untitled()
        XCTAssertTrue(blank.0.editor.changeTypeTemporarily(type))
        blank.1.typeSettingsReloaded()
        check("空の新しい文書の一時適用", blank.0, 0, .lf)
        let written = try untitled("text"), before = (written.0.editor.encoding, written.0.editor.newLineEol)
        XCTAssertTrue(written.0.editor.changeTypeTemporarily(type))
        XCTAssertEqual(written.0.editor.encoding, before.0, "字を打った後は変わらない")
        XCTAssertEqual(written.0.editor.newLineEol, before.1)
        var options = CommandLineOptions()
        options.docType = "bat"
        let launched = try untitled()
        LaunchOptions.apply(to: launched.1, isNew: true, options: options)
        check("起動の引数 -TYPE=bat", launched.0, 0, .lf)
        options = CommandLineOptions()
        options.charCode = 2
        let coded = try untitled()
        LaunchOptions.apply(to: coded.1, isNew: true, options: options)
        check("起動の引数 -CODE=2", coded.0, 2, .crlf)
        let missing = SakuraDocument.openNonexistent(workDir.appendingPathComponent("none.bat"))
        documents.append(missing)
        check("まだないファイル .bat", missing, 0, .lf)
    }

    // MARK: - D87：ミニマップの説明は、マウスの左に

    func testMiniMapTipIsLeftOfTheMouse() throws {
        set(["bDispMiniMap": "1", "nMiniMapWidth": "150"])
        defer { commonSettingsChanged() }
        let editor = try controller(open("tip.txt", lines(200)).0), window = try XCTUnwrap(editor.window), delay = EditorTextView.keywordTipDelay
        if editor.paneArea.miniMap == nil { CommandTable.perform(31104, from: editor.textView) }
        window.contentView?.layoutSubtreeIfNeeded()
        let map = try XCTUnwrap(editor.paneArea.miniMap?.mapView), place = NSPoint(x: map.visibleRect.midX, y: map.visibleRect.minY + 40)
        EditorTextView.keywordTipDelay = 0.02
        KeyWindowStub.start(window)
        MouseStub.start(window.convertPoint(toScreen: map.convert(place, to: nil)))
        defer {
            MouseStub.stop()
            KeyWindowStub.stop()
            EditorTextView.keywordTipDelay = delay
            map.hideTip()
        }
        func tip() -> NSWindow? { NSApp.windows.first { $0 is KeywordTipWindow && $0.isVisible } }
        map.mouseMoved(with: mouse(.mouseMoved, map, place))
        XCTAssertTrue(waitUntil(2) { tip() != nil }, "説明が出る")
        let shown = try XCTUnwrap(tip()).frame, mouse = NSEvent.mouseLocation
        XCTAssertLessThanOrEqual(shown.maxX, mouse.x + 1, "ミニマップに重ならないように、マウスの左に出る：説明 \(shown)、マウス \(mouse)")
        XCTAssertGreaterThan(shown.maxX, mouse.x - 40)
    }

    // MARK: - D89：マクロの命令の引数

    func testMacroMoveArguments() throws {
        let (_, view) = try open("move.txt", lines(200))
        func from(_ line: Int, _ code: Int, _ arguments: String...) -> Int {
            view.clearSelection()
            view.selectingLock = false
            view.setCaret(pos(line, 2))
            view.scrollCaretToVisible()
            _ = MacroHost.handleCommand(code, arguments, view: view)
            return view.caret.line
        }
        for (name, first) in [("", 30340), ("_Sel", 30440)] {
            XCTAssertEqual([from(0, first + 1, "5"), from(50, first, "3"), from(0, first + 3, "7"), from(50, first + 2, "4")], [5, 47, 7, 46], "HalfPageDown\(name)(5)・HalfPageUp\(name)(3)・PageDown\(name)(7)・PageUp\(name)(4)")
        }
        XCTAssertEqual([from(0, 30541, "5", "1"), from(50, 30540, "3", "1"), from(0, 30543, "7", "1"), from(50, 30542, "4", "1")], [5, 47, 7, 46], "…_BoxSel")
        // 引数がなければ、これまでどおり画面の半分・1 画面
        let rows = view.viewRowCount
        XCTAssertGreaterThan(rows, 12)
        for (code, want) in [(30341, rows / 2), (30343, rows)] { XCTAssertEqual(from(0, code), want, accuracy: 2, "\(code)：引数なし") }
        XCTAssertEqual(from(0, 30341, "0"), from(0, 30341), "0 も引数なしと同じ")
        // 矩形選択のロック
        for common in [true, false] {
            set(["bBoxSelectLock": common ? "1" : "0"])
            for (name, code, arguments, lock) in [("Right_BoxSel()", 30514, [], true), ("Right_BoxSel(0)", 30514, ["0"], common), ("Right_BoxSel(1)", 30514, ["1"], true), ("Right_BoxSel(2)", 30514, ["2"], false),
                                                  ("GoLineEnd_BoxSel(0,2)", 30533, ["0", "2"], false), ("PageDown_BoxSel(0,1)", 30543, ["0", "1"], true)] as [(String, Int, [String], Bool)] {
                view.clearSelection()
                view.selectingLock = false
                view.setCaret(pos(3, 2))
                _ = MacroHost.handleCommand(code, arguments, view: view)
                XCTAssertTrue(view.isBoxSelection, name)
                XCTAssertEqual(view.selectingLock, lock, "\(name)（共通設定 \(common)）")
            }
        }
        view.clearSelection()
        view.selectingLock = false
    }

    func testMacroPasteOptions() throws {
        func paste(_ text: String, _ type: NSPasteboard.PasteboardType?, _ option: String, _ settings: String) throws -> String {
            set(["bConvertEOLPaste": settings, "bEnableLineModePaste": settings, "bAutoColmnPaste": settings])
            let (document, view) = try untitled("ab\r\ncd\r\n"), board = view.pasteboard
            defer { close(document) }
            board.clearContents()
            board.declareTypes([.string] + (type.map { [$0] } ?? []), owner: nil)
            board.setString(text, forType: .string)
            if let type { board.setData(Data(), forType: type) }
            view.setCaret(pos(0, 1))
            call(view, 30604, option)
            return document.editor.text.replacingOccurrences(of: "\r\n", with: "↵").replacingOccurrences(of: "\n", with: "↓").replacingOccurrences(of: "\r", with: "←")
        }
        // 共通設定はそれぞれ逆にしておく
        XCTAssertEqual(try paste("x\ny", nil, "1", "0"), "ax↵yb↵cd↵", "改行コード変換有効")
        XCTAssertEqual(try paste("x\ny", nil, "2", "1"), "ax↓yb↵cd↵", "改行コード変換無効")
        XCTAssertEqual(try paste("xy", EditorTextView.lineSelectType, "4", "0"), "xy↵ab↵cd↵", "ラインモード貼り付け有効")
        XCTAssertEqual(try paste("xy", EditorTextView.lineSelectType, "8", "1"), "axyb↵cd↵", "ラインモード貼り付け無効")
        XCTAssertEqual(try paste("xx\r\nyy\r\n", EditorTextView.columnSelectType, "16", "0"), "axxb↵cyyd↵", "矩形コピーは矩形貼り付け")
        XCTAssertEqual(try paste("xx\r\nyy\r\n", EditorTextView.columnSelectType, "32", "1"), "axx↵yy↵b↵cd↵", "矩形コピーも通常貼り付け")
    }

    func testOtherMacroArguments() throws {
        let (document, view, _) = try openLikeApp(write("args.txt", "abc\r\n")), editor = document.editor
        // FileReopen(1)：確認しない
        let confirm = SakuraDocument.confirmReload
        defer { SakuraDocument.confirmReload = confirm }
        var asked = 0
        SakuraDocument.confirmReload = { _ in asked += 1; return false }
        editor.insert("x", at: pos(0, 0))
        view.contentDidChange()
        call(view, 30119)
        XCTAssertEqual(asked, 1, "FileReopen()：確認する")
        XCTAssertTrue(editor.line(at: 0).hasPrefix("xabc"))
        call(view, 30119, "1")
        XCTAssertEqual(asked, 1, "FileReopen(1)：確認しない")
        XCTAssertTrue(editor.line(at: 0).hasPrefix("abc"))
        // ToggleKeySearch
        let keep = EditorTextView.useCaretKeyWord
        defer { EditorTextView.useCaretKeyWord = keep }
        for (argument, was, want) in [("1", true, true), ("1", false, true), ("2", true, false), ("2", false, false), ("0", true, false), ("0", false, true)] {
            EditorTextView.useCaretKeyWord = was
            call(view, 31431, argument)
            XCTAssertEqual(EditorTextView.useCaretKeyWord, want, "ToggleKeySearch(\(argument))、前は \(was)")
        }
        // TagJumpKeyword("foo")
        var word: String?
        TagJumpListDialogController.runModal = { word = $0.page.text("IDC_KEYWORD"); return false }
        defer { TagJumpListDialogController.runModal = nil }
        call(view, 30946, "foo")
        XCTAssertEqual(word, "foo", "TagJumpKeyword")
        // ChgCharSet(99)：ダイアログを出す
        let choose = EditorTextView.chooseCharset
        defer { EditorTextView.chooseCharset = choose }
        var chosen = 0
        EditorTextView.chooseCharset = { _, _, _, completion in chosen += 1; completion(nil) }
        call(view, 31010, "99")
        XCTAssertEqual(chosen, 1, "ChgCharSet(99)")
        XCTAssertEqual(editor.encoding, 4)
        call(view, 31010, "0")
        XCTAssertEqual(chosen, 1)
        XCTAssertEqual(editor.encoding, 0, "ChgCharSet(0)")
    }

    func testMacroFileSaveAsDialogArguments() throws {
        let (document, view, _) = try openLikeApp(write("args2.txt", "abc\r\n"))
        // 保存パネルは出さずに、用意のところだけ（AppKit は runModalSavePanel の前に prepareSavePanel を呼ぶ）
        SavePanelStub.prepared = nil
        SavePanelStub.run {
            call(view, 30104, "given.txt", "0", "2")
            waitUntil(3) { SavePanelStub.prepared != nil }
        }
        let panel = try XCTUnwrap(SavePanelStub.prepared, "保存のパネルを出そうとした")
        XCTAssertEqual(panel.nameFieldStringValue, "given.txt")
        func popups(_ view: NSView?) -> [NSPopUpButton] { guard let view else { return [] }; return (view as? NSPopUpButton).map { [$0] } ?? view.subviews.flatMap(popups) }
        let all = popups(panel.accessoryView)
        XCTAssertTrue(all.first { $0.accessibilityIdentifier() == "encoding" }?.titleOfSelectedItem?.contains("SJIS") == true)
        XCTAssertTrue(all.first { $0.accessibilityIdentifier() == "eol" }?.titleOfSelectedItem?.contains("LF (UNIX)") == true)
        withExtendedLifetime(document) {}
    }

    // MARK: - D90：「キーマクロの読み込み」で選んだ .js の実行

    func testExecKeyMacroDecidesByExtension() throws {
        let js = try write("load.js", "Editor.InsText('from js');\r\n"), mac = try write("load.mac", "InsText('from mac');\r\n"), (document, view) = try untitled()
        let recorder = KeyMacroRecorder.shared, saved = (recorder.keyMacroFileName, recorder.calls, recorder.loadedKeyMacro, MacroHost.showError)
        defer { (recorder.keyMacroFileName, recorder.calls, recorder.loadedKeyMacro, MacroHost.showError) = saved }
        var shown: [String] = []
        MacroHost.showError = { shown.append($1) }
        // 知らない拡張子・拡張子なし：前からできたとおり、キーマクロとして読む
        let text = try write("load.txt", "InsText('from txt');\r\n"), bare = try write("load", "InsText('from bare');\r\n")
        for (url, want) in [(mac, "from mac"), (js, "from js"), (mac, "from mac"), (text, "from txt"), (bare, "from bare")] {
            view.selectAll(nil)
            view.deleteBackward(nil)
            recorder.keyMacroFileName = url.path
            view.execKeyMacro(nil)
            spin(0.05)
            XCTAssertEqual(document.editor.text, want, url.lastPathComponent)
        }
        XCTAssertEqual(shown, [])
        recorder.keyMacroFileName = workDir.appendingPathComponent("none.mac").path
        view.execKeyMacro(nil)
        XCTAssertEqual(shown.count, 1, "ないファイルは知らせる")
    }
}

// MARK: - 替え玉

/// App を手前にしようとした回数（本当には手前にしない）
enum ActivateStub {
    static var count = 0
    static func run(_ body: () -> Void) { exchange(); defer { exchange() }; body() }
    private static func exchange() {
        method_exchangeImplementations(class_getInstanceMethod(NSApplication.self, #selector(NSApplication.activate(ignoringOtherApps:)))!,
                                       class_getInstanceMethod(NSApplication.self, #selector(NSApplication.retest9_activate(ignoringOtherApps:)))!)
    }
}

private extension NSApplication {
    @objc dynamic func retest9_activate(ignoringOtherApps flag: Bool) { ActivateStub.count += 1 }
}

/// マウスの位置
enum MouseStub {
    fileprivate static var place: NSPoint?
    static func start(_ point: NSPoint) { if place == nil { exchange() }; place = point }
    static func stop() { if place != nil { exchange() }; place = nil }
    private static func exchange() {
        method_exchangeImplementations(class_getClassMethod(NSEvent.self, #selector(getter: NSEvent.mouseLocation))!, class_getClassMethod(NSEvent.self, #selector(NSEvent.retest9_mouseLocation))!)
    }
}

private extension NSEvent {
    @objc dynamic class func retest9_mouseLocation() -> NSPoint { MouseStub.place ?? .zero }
}

/// 保存のパネルを出さずに、出す前の中身を取っておく
enum SavePanelStub {
    static var prepared: NSSavePanel?
    static func run(_ body: () -> Void) { exchange(); defer { exchange() }; body() }
    private static func exchange() {
        method_exchangeImplementations(class_getInstanceMethod(NSSavePanel.self, #selector(NSSavePanel.beginSheetModal(for:completionHandler:)))!,
                                       class_getInstanceMethod(NSSavePanel.self, #selector(NSSavePanel.retest9_begin(for:completionHandler:)))!)
    }
}

private extension NSSavePanel {
    @objc dynamic func retest9_begin(for window: NSWindow, completionHandler: @escaping (NSApplication.ModalResponse) -> Void) {
        SavePanelStub.prepared = self
        completionHandler(.cancel)
    }
}
