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
        let controllers = try names.map { name -> EditorWindowController in
            let url = folder.appendingPathComponent("\(name).txt")
            try Data("\(name)\n".utf8).write(to: url)
            let document = try SakuraDocument(contentsOf: url, ofType: "public.plain-text")
            NSDocumentController.shared.addDocument(document)
            document.makeWindowControllers()
            documents.append(document)
            document.showWindows()
            return try XCTUnwrap(document.editorWindowController)
        }
        TabGroup.resetGroups()
        show(controllers[0])
        return controllers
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
