// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge
import XCTest

/// 閉じるときの確認の答えを待っている間に、また閉じようとしたとき（1.0.2，卡死测试。SakuraDocument.canClose）。
///
/// ⌘W の確認を出したままほかのタブへ移って ⌘Q を押すと、同じ文書の確認がもう一つ重なった。先の確認に「保存しない」と答えると、
/// 後の確認は閉じた窓口に付いたまま残って、だれも答えられず、App は終了できなくなった。
/// - 確認は一つだけで、答えは待っているみんなに返す。隠れているタブの確認は手前に見せる
/// - 先に閉じられた文書を「すべて閉じる」がもう一度閉じない
/// - ビューモードで変更した文書も「すべて閉じる」で閉じる
///
/// 第 4 次卡死测试：
/// - ほかのシート（「指定行へジャンプ」・保存のパネルなど）が出ている文書は、そのシートが終わってから聞く。前は確認がどこにも出ないまま、
///   その文書はもう閉じられず、App も終わらなかった
/// - 閉じたタブの次のタブを、続けて出した確認の上に出さない
///
/// ⌘Q・保存のパネル・確認の Esc は界面测试（HangFixUITests）で確かめる
final class CloseQuestionTests: XCTestCase {
    private var folder: URL!
    private var documents: [SakuraDocument] = []
    private var saved: [String: String] = [:]

    override func setUpWithError() throws {
        _ = TestCore.home
        _ = NSApplication.shared
        folder = TestCore.home.appendingPathComponent("close-question-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for key in ["bDispTabWnd", "bDispTabWndMultiWin", "bTab_RetainEmptyWin"] { saved[key] = EditorCore.commonSetting(section: "Common", key: key) ?? "" }
        _ = EditorCore.setCommonSettings(["bDispTabWnd": "1", "bDispTabWndMultiWin": "0", "bTab_RetainEmptyWin": "0"], section: "Common")
        TabGroup.resetGroups()
    }

    override func tearDown() {
        SakuraDocument.viewModeCloseQuestion = nil
        for document in documents {
            if let window = document.editorWindowController?.window, let sheet = window.attachedSheet { window.endSheet(sheet) }
        }
        spin { !SequentialCloser.isRunning }
        for document in documents where isOpen(document) { document.close() }
        documents = []
        _ = EditorCore.setCommonSettings(saved, section: "Common")
        NotificationCenter.default.post(name: WindowBarSettings.didChangeNotification, object: nil)
        TabGroup.sync()
        try? FileManager.default.removeItem(at: folder)
    }

    // MARK: - 補助

    /// 閉じてよいかを聞く所（⌘W・⌘Q など）
    private final class Requester: NSObject {
        private(set) var answers: [Bool] = []
        /// 答えが来た文書
        private(set) weak var answered: NSDocument?
        private(set) var context: UnsafeMutableRawPointer?
        /// 「閉じてよい」なら閉じる（⌘W）
        var closes = false

        func ask(_ document: NSDocument, context: UnsafeMutableRawPointer? = nil) {
            document.canClose(withDelegate: self, shouldClose: #selector(reply(_:shouldClose:contextInfo:)), contextInfo: context)
        }

        @objc private func reply(_ document: NSDocument, shouldClose: Bool, contextInfo: UnsafeMutableRawPointer?) {
            answers.append(shouldClose)
            answered = document
            context = contextInfo
            if shouldClose && closes { document.close() }
        }
    }

    /// A.txt・B.txt…（中身は名前と同じ 1 文字）を開いて、A を手前にする
    private func openTabs(_ names: String) throws -> [EditorWindowController] {
        let controllers = try names.map(open)
        TabGroup.resetGroups()
        show(controllers[0])
        return controllers
    }
    private func open(_ name: Character) throws -> EditorWindowController {
        let url = folder.appendingPathComponent("\(name).txt")
        try Data("\(name)\n".utf8).write(to: url)
        let document = try SakuraDocument(contentsOf: url, ofType: "public.plain-text")
        NSDocumentController.shared.addDocument(document)
        document.makeWindowControllers()
        documents.append(document)
        document.showWindows()
        return try XCTUnwrap(document.editorWindowController)
    }

    private func show(_ controller: EditorWindowController) {
        TabGroup.activate(ObjectIdentifier(controller))
        TabGroup.windowBecameKey(controller)
    }

    private func type(_ text: String, in controller: EditorWindowController) throws -> SakuraDocument {
        controller.textView.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
        let document = try XCTUnwrap(controller.document as? SakuraDocument)
        XCTAssertTrue(document.isDocumentEdited)
        return document
    }

    private func isOpen(_ document: NSDocument) -> Bool { NSDocumentController.shared.documents.contains { $0 === document } }

    private func visible(_ controllers: [EditorWindowController]) -> [Int] { controllers.indices.filter { controllers[$0].window?.isVisible == true } }

    /// いちばん手前のタブ。単体テストの窓口はキーにならないので、手前に出てもほかのタブは隠れない
    /// （本当の App では windowDidBecomeKey → TabGroup.windowBecameKey が隠す。HangFixUITests で確かめる）
    private func front(_ controllers: [EditorWindowController]) -> Int? {
        NSApp.orderedWindows.lazy.compactMap { window in controllers.firstIndex { $0.window === window } }.first
    }

    @discardableResult
    private func spin(_ seconds: TimeInterval = 5, until done: () -> Bool) -> Bool {
        let limit = Date(timeIntervalSinceNow: seconds)
        while !done() && Date() < limit { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01)) }
        return done()
    }

    /// 出ている確認（AppKit のシート）
    private func question(of controller: EditorWindowController, file: StaticString = #filePath, line: UInt = #line) throws -> NSWindow {
        spin { controller.window?.attachedSheet != nil }
        return try XCTUnwrap(controller.window?.attachedSheet, "確認が出ていない", file: file, line: line)
    }

    private func buttons(_ view: NSView) -> [NSButton] { view.subviews.flatMap { ($0 as? NSButton).map { [$0] } ?? buttons($0) } }

    /// 確認に答える
    private func answer(_ sheet: NSWindow, cancel: Bool) throws {
        let all = buttons(try XCTUnwrap(sheet.contentView)).filter { !$0.isHidden && $0.bezelStyle != .helpButton && !$0.title.isEmpty }
        let escape = try XCTUnwrap(all.first { $0.keyEquivalent == "\u{1b}" }, "\(all.map(\.title))")
        if cancel { return escape.performClick(nil) }
        // 「保存しない」：既定のボタン（保存）でもキャンセルでもないもの
        try XCTUnwrap(all.first { $0 !== escape && $0.keyEquivalent != "\r" }, "\(all.map(\.title))").performClick(nil)
    }

    // MARK: - 答えはみんなに

    /// 答えを待っている間にまた聞かれた：確認は一つだけで、答えはみんなに返す
    func testOneQuestionForSeveralRequests() throws {
        let tabs = try openTabs("A")
        let document = try type("x", in: tabs[0])
        document.editor.viewMode = true	// ビューモードの確認は差し替えられる
        var questions: [(NSApplication.ModalResponse) -> Void] = []
        SakuraDocument.viewModeCloseQuestion = { _, _, answer in questions.append(answer) }
        let first = Requester(), second = Requester()
        var context = 0
        withUnsafeMutablePointer(to: &context) { pointer in
            first.ask(document, context: UnsafeMutableRawPointer(pointer))
            second.ask(document)
            XCTAssertEqual(questions.count, 1)
            XCTAssertEqual(first.answers + second.answers, [])
            questions[0](.alertThirdButtonReturn)	// キャンセル
            XCTAssertEqual(first.context, UnsafeMutableRawPointer(pointer), "聞いた人が渡したもの")
        }
        XCTAssertEqual(first.answers, [false])
        XCTAssertEqual(second.answers, [false])
        XCTAssertNil(second.context)
        XCTAssertTrue(first.answered === document)
        XCTAssertTrue(second.answered === document)
        // 終わったあとは、また聞く
        second.ask(document)
        XCTAssertEqual(questions.count, 2)
        questions[1](.alertSecondButtonReturn)	// いいえ：保存しないで閉じる
        XCTAssertEqual(first.answers, [false])
        XCTAssertEqual(second.answers, [false, true])
    }

    /// ⌘W の確認を出したままほかのタブへ移って、「すべて閉じる」：確認の出ているタブが手前に来て、確認は増えない。
    /// 「保存しない」で両方が先へ進み、文書は一度だけ閉じる
    func testQuestionOfAHiddenTabIsShownAndAnswersBoth() throws {
        let tabs = try openTabs("AB")
        let document = try type("x", in: tabs[0])
        let closing = Requester()
        closing.closes = true
        closing.ask(document)
        let sheet = try question(of: tabs[0])
        show(tabs[1])
        XCTAssertEqual(visible(tabs), [1])

        var done: Bool?
        TabGroup.requestClose(tabs.map { ObjectIdentifier($0) }, checkConfirm: false) { done = $0 }
        spin { front(tabs) == 0 }
        XCTAssertEqual(front(tabs), 0, "確認の出ているタブを見せる")
        TabGroup.windowBecameKey(tabs[0])
        XCTAssertEqual(visible(tabs), [0])
        XCTAssertTrue(tabs[0].window?.attachedSheet === sheet, "先の確認のまま")
        XCTAssertNil(sheet.attachedSheet)
        XCTAssertNil(done)

        try answer(sheet, cancel: false)
        spin { done != nil }
        XCTAssertEqual(closing.answers, [true])
        XCTAssertEqual(done, true)
        XCTAssertFalse(documents.contains { isOpen($0) })
    }

    /// キャンセルなら、どちらも止まる。タブは残り、次はまた聞く
    func testCancelStopsBoth() throws {
        let tabs = try openTabs("AB")
        let document = try type("x", in: tabs[0])
        let closing = Requester()
        closing.closes = true
        closing.ask(document)
        let sheet = try question(of: tabs[0])
        var done: Bool?
        TabGroup.requestClose(tabs.map { ObjectIdentifier($0) }, checkConfirm: false) { done = $0 }
        try answer(sheet, cancel: true)
        spin { done != nil }
        XCTAssertEqual(closing.answers, [false])
        XCTAssertEqual(done, false)
        XCTAssertTrue(documents.allSatisfy { isOpen($0) })
        spin { tabs[0].window?.attachedSheet == nil }
        closing.ask(document)
        try answer(try question(of: tabs[0]), cancel: false)
        spin { closing.answers.count == 2 }
        XCTAssertEqual(closing.answers, [false, true])
    }

    /// 終了の途中にもう一度 ⌘Q：いちばん後に聞かれた確認のタブを見せる
    func testShowingTheWaitingQuestion() throws {
        let tabs = try openTabs("ABC")
        for i in 0...1 {
            Requester().ask(try type("x", in: tabs[i]))
            _ = try question(of: tabs[i])
        }
        show(tabs[2])
        SakuraDocument.showWaitingCloseQuestion()
        XCTAssertEqual(front(tabs), 1, "あとに聞かれた B")
        show(tabs[2])
        Requester().ask(documents[0])	// A がまた聞かれた：もう A の番
        XCTAssertEqual(front(tabs), 0)
        show(tabs[2])
        SakuraDocument.showWaitingCloseQuestion()
        XCTAssertEqual(front(tabs), 0)
        // 待っている確認がなければ何もしない
        for i in 0...1 { try answer(try question(of: tabs[i]), cancel: true) }
        spin { tabs[0].window?.attachedSheet == nil && tabs[1].window?.attachedSheet == nil }
        show(tabs[2])
        SakuraDocument.showWaitingCloseQuestion()
        XCTAssertEqual(visible(tabs), [2])
    }

    // MARK: - ほかのシートが出ている文書（1.0.2。第 4 次卡死测试）

    /// 「指定行へジャンプ」・文字コードの指定などの代わり
    private func beginSheet(on controller: EditorWindowController) throws -> NSWindow {
        let window = try XCTUnwrap(controller.window)
        let sheet = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 240, height: 80), styleMask: .titled, backing: .buffered, defer: false)
        window.beginSheet(sheet)
        XCTAssertTrue(spin { window.attachedSheet === sheet })
        return sheet
    }

    /// ビューモードの文書（確認を差し替えられる）。返すのは、出た確認の数と、答える方法
    private final class Questions {
        var answers: [(NSApplication.ModalResponse) -> Void] = []
        var count: Int { answers.count }
    }
    private func watchQuestions(of document: SakuraDocument) -> Questions {
        document.editor.viewMode = true
        let questions = Questions()
        SakuraDocument.viewModeCloseQuestion = { asked, _, answer in
            if asked === document { questions.answers.append(answer) } else { XCTFail("ほかの文書に聞いた") }
        }
        return questions
    }

    /// シートの出ている文書を、ほかの所から閉じる：そのシートを見せて、終わってから、一度だけ聞く。待っている間にほかのタブへ移っても同じ
    func testQuestionComesAfterAnotherSheet() throws {
        let tabs = try openTabs("AB")
        let document = try type("x", in: tabs[0]), questions = watchQuestions(of: document)
        let sheet = try beginSheet(on: tabs[0])
        show(tabs[1])
        XCTAssertEqual(visible(tabs), [1])
        let first = Requester(), second = Requester()
        first.ask(document)
        XCTAssertEqual(front(tabs), 0, "シートの出ているタブを見せる")
        second.ask(document)
        spin(0.4) { questions.count > 0 }
        XCTAssertEqual(questions.count, 0, "シートが終わるまで聞かない")
        show(tabs[1])
        XCTAssertEqual(visible(tabs), [1])
        spin(0.4) { questions.count > 0 }
        XCTAssertEqual(questions.count, 0, "隠れても、シートは終わっていない")
        show(tabs[0])
        spin(0.4) { questions.count > 0 }
        XCTAssertEqual(questions.count, 0)
        XCTAssertTrue(tabs[0].window?.attachedSheet === sheet)
        tabs[0].window?.endSheet(sheet)
        XCTAssertTrue(spin { questions.count > 0 }, "終わったら聞く")
        spin(0.3) { questions.count > 1 }
        XCTAssertEqual(questions.count, 1, "一度だけ")
        XCTAssertEqual(first.answers + second.answers, [])
        questions.answers[0](.alertSecondButtonReturn)	// いいえ：保存しないで閉じる
        XCTAssertEqual(first.answers, [true])
        XCTAssertEqual(second.answers, [true])
    }

    /// 隠れている間にシートが終わった（ほかの所から閉じた）ときも、聞く
    func testQuestionComesWhenTheSheetEndsInAHiddenTab() throws {
        let tabs = try openTabs("AB")
        let document = try type("x", in: tabs[0]), questions = watchQuestions(of: document)
        let sheet = try beginSheet(on: tabs[0]), requester = Requester()
        requester.ask(document)
        show(tabs[1])
        XCTAssertEqual(visible(tabs), [1])
        tabs[0].window?.endSheet(sheet)
        XCTAssertTrue(spin { questions.count > 0 })
        XCTAssertEqual(front(tabs), 0, "確認のタブを見せる")
        questions.answers[0](.alertThirdButtonReturn)	// キャンセル
        XCTAssertEqual(requester.answers, [false])
    }

    /// シートの出ている文書でも、変更がなければすぐに閉じる。待っている間に文書が閉じたら、「閉じてよい」と答える
    func testClosingWithASheetWithoutQuestion() throws {
        let tabs = try openTabs("AB")
        let plain = Requester(), waiting = Requester()
        let sheets = try tabs.map(beginSheet)
        plain.ask(documents[0])
        XCTAssertTrue(spin { plain.answers == [true] })
        let document = try type("x", in: tabs[1]), window = try XCTUnwrap(tabs[1].window)
        waiting.ask(document)
        spin(0.3) { !waiting.answers.isEmpty }
        XCTAssertEqual(waiting.answers, [])
        document.close()
        XCTAssertTrue(spin { waiting.answers == [true] })
        window.endSheet(sheets[1])
    }

    /// 保存のパネルも、ほかのシートが終わってから出す。一つの文書に一つだけ：二つ目は、やめたと答える（前は、パネルが出ないまま答えも返らなかった）。
    /// パネルを待っている文書を閉じるときは、パネルが終わるまで聞かない。文書が閉じたら、やめたと答える
    func testSavePanelWaitsForAnotherSheet() throws {
        let tabs = try openTabs("AB")
        let document = try type("x", in: tabs[0]), questions = watchQuestions(of: document), window = try XCTUnwrap(tabs[0].window)
        let sheet = try beginSheet(on: tabs[0])
        show(tabs[1])
        var answers: [[Bool]] = [[], []]
        let callbacks = [0, 1].map { i in SaveCallback { answers[i].append($0) } }
        for callback in callbacks {
            document.runModalSavePanel(for: .saveAsOperation, delegate: callback, didSave: #selector(SaveCallback.document(_:didSave:contextInfo:)), contextInfo: nil)
        }
        XCTAssertEqual(front(tabs), 0, "シートの出ているタブを見せる")
        let closing = Requester()
        closing.ask(document)
        spin(0.4) { answers[0] != [] || questions.count > 0 }
        XCTAssertEqual(answers, [[], [false]])
        XCTAssertEqual(questions.count, 0)
        XCTAssertEqual(closing.answers, [])
        XCTAssertTrue(window.attachedSheet === sheet, "パネルは出ていない")
        document.close()
        XCTAssertTrue(spin { answers[0] != [] }, "閉じたら答える")
        XCTAssertTrue(spin { closing.answers != [] })
        spin(0.3) { answers[0].count > 1 || closing.answers.count > 1 }
        XCTAssertEqual(answers, [[false], [false]], "答えるのは一度だけ")
        XCTAssertEqual(closing.answers, [true])
        window.endSheet(sheet)
    }

    // MARK: - 続けて閉じるとき（1.0.2。第 4 次卡死测试）

    /// ⌘Q・「編集の全終了」：見ていたタブを閉じて、同じ処理の中で続けて、次の文書に聞く。閉じたタブの次のタブを、その確認の上に出さない
    /// （前は確認が窓口ごと隠れて、何も起きないように見えた）
    func testNextTabIsNotShownOverTheQuestion() throws {
        let tabs = try openTabs("ABC")
        for i in [1, 2, 0] { show(tabs[i]) }	// A を閉じると、次は C
        let document = try type("x", in: tabs[1]), questions = watchQuestions(of: document), requester = Requester()
        let (b, c) = (try XCTUnwrap(tabs[1].window), try XCTUnwrap(tabs[2].window)), time = DispatchTime.now()
        XCTAssertFalse(SakuraDocument.isAskingToClose(since: time))
        documents[0].close()
        requester.ask(document)
        XCTAssertEqual(questions.count, 1)
        XCTAssertTrue(SakuraDocument.isAskingToClose(since: time))
        XCTAssertFalse(SakuraDocument.isAskingToClose(since: .now()), "それより後には聞いていない")
        XCTAssertTrue(SakuraDocument.isAskingToClose(b))
        XCTAssertFalse(SakuraDocument.isAskingToClose(c))
        spin(0.3) { front(tabs) != 1 }
        XCTAssertEqual(front(tabs), 1)
        // フルスクリーンの窓口を閉じると、macOS が少し後で、自分で次の窓口をキーにする：確認をもう一度見せて、その窓口は隠す
        c.orderFront(nil)
        TabGroup.windowBecameKey(tabs[2])
        XCTAssertTrue(spin { front(tabs) == 1 && !c.isVisible })
        // ユーザーが選んだときは、そのタブへ
        show(tabs[2])
        spin(0.3) { front(tabs) != 2 }
        XCTAssertEqual(visible(tabs), [2])
        questions.answers[0](.alertThirdButtonReturn)
        XCTAssertEqual(requester.answers, [false])
        XCTAssertFalse(SakuraDocument.isAskingToClose(since: time))
    }

    /// 確認が出ている間に、ユーザーが開いたファイル（もう開いているものも）は手前に出る。まだ何も閉じていないときも、ほかのタブを閉じたすぐ後も。
    /// 確認はそのタブと一緒に隠れて、タブへ戻ると答えられる
    func testOpenedFileIsShownOverTheQuestion() throws {
        let tabs = try openTabs("ABC")
        let document = try type("x", in: tabs[1]), questions = watchQuestions(of: document), requester = Requester()
        let names: [Character?] = ["D", "E", nil]	// 最後は、もう開いている C
        for (i, name) in names.enumerated() {
            if i == 1 {
                show(tabs[0])
                documents[0].close()
            }
            show(tabs[1])
            requester.ask(document)
            XCTAssertEqual(questions.count, i + 1)
            let opened = try name.map(open) ?? tabs[2]
            if name == nil { documents[2].showWindows() }
            TabGroup.windowBecameKey(opened)
            spin(0.3) { opened.window?.isVisible != true }
            XCTAssertEqual(opened.window?.isVisible, true, "\(i)")
            XCTAssertEqual(tabs[1].window?.isVisible, false, "\(i)")
            questions.answers[i](.alertThirdButtonReturn)	// キャンセル
        }
        XCTAssertEqual(requester.answers, [false, false, false])
    }

    /// 続けて聞くものがなければ、今までどおり、次のタブを手前に出す
    func testNextTabIsShownWithoutQuestion() throws {
        let tabs = try openTabs("ABC")
        for i in [1, 2, 0] { show(tabs[i]) }
        _ = try type("x", in: tabs[1])
        documents[0].close()
        XCTAssertTrue(spin { front(tabs) == 2 })
        spin(0.3) { front(tabs) != 2 }
        XCTAssertEqual(front(tabs), 2)
    }

    // MARK: - ビューモード

    /// ビューモードで変更した文書も「すべて閉じる」で閉じる（前は返事に文書が入っていないので、「いいえ」と答えても閉じなかった）
    func testViewModeDocumentIsClosedByCloseAll() throws {
        let tabs = try openTabs("AB")
        try type("x", in: tabs[0]).editor.viewMode = true
        var asked = 0
        SakuraDocument.viewModeCloseQuestion = { _, _, answer in
            asked += 1
            answer(.alertSecondButtonReturn)	// いいえ
        }
        var done: Bool?
        TabGroup.requestClose(tabs.map { ObjectIdentifier($0) }, checkConfirm: false) { done = $0 }
        spin { done != nil }
        XCTAssertEqual(asked, 1)
        XCTAssertEqual(done, true)
        XCTAssertFalse(documents.contains { isOpen($0) })
    }
}
