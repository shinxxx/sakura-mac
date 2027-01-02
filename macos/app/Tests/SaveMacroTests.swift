// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge
import XCTest

/// 1.0.2（第 4 次卡死测试）：マクロの中では、保存のパネル・確認に答えてもらうまで待つ。その待ち方が、ほかの所で止まらないこと：
/// - ファイルを開いた後・名前を付けて保存した後の自動実行マクロや起動の引数（-M）のマクロは、メインキュー（DispatchQueue.main）の処理の中で動くことがある。
///   待っている間、メインキューのほかの処理は動かないが、シートの答えは来る
/// - 保存の途中の自動実行マクロ（保存前・タイプ変更後）の中で、同じ文書をまた保存する・閉じる：今の保存が終わるまで始まらないので、待つと終わらない
/// - スクリプトが始めた別のスクリプトの中では、外側の「マクロ実行中・・・」の窓口もしまわないと、シートに答えられない
/// - 「すべて上書き保存」は、前のメッセージにまだ答えていない文書で止まらないで、ほかの文書を先に保存する
///
/// シートのボタンは、本当のキー・クリックと同じく、メインキューの外（タイマー）から押す
final class SaveMacroTests: FullRetest9TestCase {
    override func setUpWithError() throws {
        try super.setUpWithError()
        try XCTSkipUnless(NSDocumentController.shared is SakuraDocumentController, "先にふつうの NSDocumentController が作られている：macos/tools/alone-tests.sh で動かす")
    }

    /// 文書に出たシートに、出た順に少し待ってから答える
    private final class Answers {
        /// 出たシート
        private(set) var sheets: [NSWindow] = []
        /// 押すとき、モーダルの窓口が出ていた（本当のクリックは届かない）
        private(set) var blocked = 0
        private var answers: [Bool]
        private let onShow: (NSWindow) -> Void
        private var timer: Timer?
        private let limit = Date().addingTimeInterval(20)

        /// answers：true は「保存」「OK」「はい」、false は「キャンセル」。足りなければ「キャンセル」
        init(_ answers: [Bool], onShow: @escaping (NSWindow) -> Void = { _ in }) {
            (self.answers, self.onShow) = (answers, onShow)
            let timer = Timer(timeInterval: 0.1, repeats: true) { [unowned self] _ in look() }
            self.timer = timer
            RunLoop.main.add(timer, forMode: .common)
        }

        func stop() { timer?.invalidate() }

        private func look() {
            let documents = NSDocumentController.shared.documents.compactMap { $0 as? SakuraDocument }
            if Date() > limit {	// 止まった：文書を閉じると、待つのをやめる
                stop()
                documents.forEach { $0.close() }
                return XCTFail("止まったまま")
            }
            for window in documents.compactMap(\.editorWindowController?.window) {
                guard let sheet = window.attachedSheet, !sheets.contains(where: { $0 === sheet }) else { continue }
                sheets.append(sheet)
                onShow(sheet)
                let ok = answers.isEmpty ? false : answers.removeFirst()
                RunLoop.main.add(Timer(timeInterval: 0.5, repeats: false) { [weak self] _ in
                    if NSApp.modalWindow != nil { self?.blocked += 1 }
                    Self.press(sheet, ok: ok)
                }, forMode: .common)
            }
        }

        static func press(_ sheet: NSWindow, ok: Bool) {
            if let panel = sheet as? NSSavePanel {
                // テストのフォルダーの外（ユーザーの「書類」など）には保存しない：saveAsDefaults がないと、パネルはいつもの場所で出る
                let isSafe = panel.url?.path.contains("/retest9-") == true
                if ok, !isSafe { XCTFail("保存する所がテストのフォルダーではない：\(panel.url?.path ?? "")") }
                if ok, isSafe { panel.sheetParent?.endSheet(panel, returnCode: .OK) } else { panel.cancel(nil) }
                return
            }
            func buttons(_ view: NSView) -> [NSButton] { view.subviews.flatMap { ($0 as? NSButton).map { [$0] } ?? buttons($0) } }
            let all = sheet.contentView.map(buttons) ?? []
            (all.first { $0.keyEquivalent == (ok ? "\r" : "\u{1b}") } ?? all.first { !$0.title.isEmpty })?.performClick(nil)
        }
    }

    private let yes = 6, no = 7
    /// 閉じる確認への答え
    private var closeAnswer = 6
    private var questions = 0, errors: [String] = []

    /// 閉じる確認に答える
    private func answerQuestions() {
        let saved = (SakuraDocument.macroCloseQuestion, MacroHost.showError)
        restore { (SakuraDocument.macroCloseQuestion, MacroHost.showError) = saved }
        SakuraDocument.macroCloseQuestion = { [unowned self] _ in questions += 1; return closeAnswer }
        MacroHost.showError = { [unowned self] in errors.append("\($0)：\($1)") }
    }
    private func script(_ code: String) throws -> URL {
        let url = workDir.appendingPathComponent("macro-\(UUID().uuidString.prefix(8)).js")
        try code.write(to: url, atomically: true, encoding: .utf8)
        return url
    }
    /// 自動実行マクロにする（nMacroOnSave：保存前、nMacroOnTypeChanged：タイプ変更後、nMacroOnOpened：開いた後）
    private func setMacro(_ code: String, on key: String) throws {
        answerQuestions()
        let url = try script(code)
        var values = ["Name[009]": "", "File[009]": url.path, "ReloadWhenExecute[009]": "1", "nMacroOnSave": "-1", "nMacroOnOpened": "-1", "nMacroOnTypeChanged": "-1"]
        values[key] = "9"
        set(values, section: "Macro")
    }

    /// 改行は LF で
    private func contents(_ url: URL) -> String { ((try? String(contentsOf: url, encoding: .utf8)) ?? "（ない）").replacingOccurrences(of: "\r\n", with: "\n") }
    private func text(_ view: EditorTextView) -> String { view.document.text.replacingOccurrences(of: "\r\n", with: "\n") }
    private func save(_ view: EditorTextView) { CommandTable.perform(30103, from: view) }

    /// 無題の文書。保存のパネルで選ぶファイルは、ユーザーのフォルダーではなく target
    private func untitled(savingTo target: URL) throws -> (SakuraDocument, EditorTextView) {
        let (document, view) = try untitled()
        document.saveAsDefaults = (path: target.path, charset: Int(document.editor.encoding), eol: 0)
        type(view, "x")
        return (document, view)
    }

    /// メインキューの処理の中で待っていても、答えは来る（中で待つのは saveAndWait・macroSave・macOS の終了の確認など）
    func testAnswersComeInsideAMainQueueBlock() throws {
        for saves in [false, true] {
            let target = workDir.appendingPathComponent("queue-\(saves).txt"), (document, view) = try untitled(savingTo: target)
            var saved: Bool?, during = ""
            let answers = Answers([saves]) { _ in during = self.contents(target) }
            DispatchQueue.main.async { saved = document.saveAndWait(panel: true) }
            XCTAssertTrue(waitUntil(25) { saved != nil })
            answers.stop()
            XCTAssertEqual(saved, saves)
            XCTAssertEqual(answers.sheets.count, 1)
            XCTAssertEqual(during, "（ない）")
            XCTAssertEqual(contents(target), saves ? "x" : "（ない）")
            XCTAssertEqual(text(view), "x")
        }
        // 保存の確認・保存できないというメッセージ
        for (i, fails) in [false, true].enumerated() {
            let (document, view) = try open("queue\(i).txt", "a\n"), url = workDir.appendingPathComponent("queue\(i).txt"), callback = CloseReply()
            type(view, "x")
            if fails { try FileManager.default.setAttributes([.posixPermissions: 0o444], ofItemAtPath: url.path) }
            var ended = false
            let answers = Answers([fails])
            DispatchQueue.main.async {
                if fails {
                    XCTAssertFalse(document.saveAndWait())
                } else {
                    document.canClose(withDelegate: callback, shouldClose: #selector(CloseReply.document(_:shouldClose:contextInfo:)), contextInfo: nil)
                    SakuraDocument.sendEvents { callback.answer != nil || document.windowControllers.isEmpty }
                }
                ended = true
            }
            XCTAssertTrue(waitUntil(25) { ended })
            answers.stop()
            XCTAssertEqual(answers.sheets.count, 1)
            XCTAssertEqual(callback.answer, fails ? nil : false)
            XCTAssertEqual(contents(url), "a\n")
            XCTAssertTrue(document.isDocumentEdited)
        }
    }

    private final class CloseReply: NSObject {
        var answer: Bool?
        @objc func document(_ document: NSDocument, shouldClose: Bool, contextInfo: UnsafeMutableRawPointer?) { answer = shouldClose }
    }

    /// 開いた後の自動実行マクロの FileSaveAsDialog：パネルに答えてから次の命令へ。ファイルを開く処理がメインキューの中でも外でも
    func testMacroAfterOpeningWaitsForThePanel() throws {
        useTabs()
        try setMacro("InsText('m');FileSaveAsDialog();InsText('z');", on: "nMacroOnOpened")
        for queued in [false, true] {
            let url = try write("opened-\(queued).txt", "a\n")
            var opened: EditorTextView?, during: [String] = []
            let answers = Answers([false]) { _ in during.append(self.documents.last?.editorWindowController.map { self.text($0.textView) } ?? "") }
            func run() { opened = try? open(url).1 }
            if queued { DispatchQueue.main.async(execute: run) } else { run() }
            XCTAssertTrue(waitUntil(25) { opened != nil })
            answers.stop()
            XCTAssertEqual(during, ["ma\n"], "答えるまで、次の命令へ進まない")
            XCTAssertEqual(text(try XCTUnwrap(opened)), "mza\n")
            XCTAssertEqual(contents(url), "a\n")
        }
        XCTAssertEqual(errors, [])
    }

    /// 無題の文書を保存のパネルで保存した後の自動実行マクロ（nMacroOnOpened）：その中のもう一つのパネルも、保存も、閉じるのも終わる
    func testMacroAfterSavingAs() throws {
        useTabs()
        for (i, (code, file, after, panels)) in [("FileSaveAsDialog();InsText('z');", "x", "xmz", 2), ("FileSave();InsText('z');", "xm", "xmz", 1),
                                                ("FileSaveAll();InsText('z');", "xm", "xmz", 1), ("FileClose();InsText('z');", "xm", "z", 1)].enumerated() {
            let target = workDir.appendingPathComponent("as\(i).txt")
            set(["nMacroOnOpened": "-1"], section: "Macro")
            let (_, view) = try untitled(savingTo: target)
            try setMacro("InsText('m');" + code, on: "nMacroOnOpened")
            questions = 0
            let answers = Answers([true, false])
            save(view)
            XCTAssertTrue(waitUntil(25) { text(view) == after }, "\(code) \(text(view))")
            spin(0.5)
            answers.stop()
            XCTAssertEqual(text(view), after, code)
            XCTAssertEqual(contents(target), file, code)
            XCTAssertEqual(answers.sheets.count, panels, code)
            XCTAssertEqual(questions, code.hasPrefix("FileClose") ? 1 : 0, code)
            for document in documents { close(document) }
        }
        XCTAssertEqual(errors, [])
    }

    /// 保存前の自動実行マクロの中で、その文書をまた保存する・閉じる：マクロの終わった後の内容で一度だけ保存して、開いたまま。
    /// 前は、無題の文書では保存のパネルがもう一つ出たり、FileClose の確認に「はい」と答えると終わらなかったりした。名前のある文書では、そこで閉じて、空のファイルを保存した
    func testSavingAndClosingInsideTheMacroBeforeSaving() throws {
        useTabs()
        for named in [true, false] {
            for (i, code) in ["FileSave();", "FileSaveAll();", "FileClose();"].enumerated() {
                let name = "\(named ? "named" : "untitled") \(code)", url = named ? try write("named\(i).txt", "") : workDir.appendingPathComponent("new\(i).txt")
                let (document, view) = named ? try open(url) : try untitled(savingTo: url)
                if named { type(view, "x") }
                let (_, other) = try open("other-\(named)-\(i).txt", "b\n")
                type(other, "y")
                try setMacro("InsText('m');" + code, on: "nMacroOnSave")
                questions = 0
                let answers = Answers([true])
                save(view)
                XCTAssertTrue(waitUntil(25) { contents(url) == "xm" }, "\(name) \(contents(url))")
                spin(0.5)
                answers.stop()
                XCTAssertEqual(contents(url), "xm", name)
                XCTAssertEqual(text(view), "xm", name)
                XCTAssertFalse(document.isDocumentEdited, name)
                XCTAssertEqual(document.fileURL?.lastPathComponent, url.lastPathComponent, name)
                XCTAssertEqual(answers.sheets.count, named ? 0 : 1, name)
                XCTAssertEqual(questions, code == "FileClose();" ? 1 : 0, name)
                XCTAssertEqual(contents(workDir.appendingPathComponent("other-\(named)-\(i).txt")), code == "FileSaveAll();" ? "yb\n" : "b\n", name)
                set(["nMacroOnSave": "-1"], section: "Macro")
                for document in documents { close(document) }
            }
        }
        XCTAssertEqual(errors, [])
    }

    /// 保存前の自動実行マクロの中で、ファイルを閉じて「いいえ」と答えた（その後で別のファイルを読んだ）：今の保存はやめる。
    /// 前は、空になった（別のファイルの）中身で、元のファイルを上書きした
    func testClosingWithoutSavingInsideTheMacroBeforeSaving() throws {
        useTabs()
        for named in [true, false] {
            let other = try write("other-\(named).txt", "b\n")	// 二度目に開くと、前のカーソルの位置に戻る
            for (i, code) in ["FileClose();", "FileClose();FileOpen('\(other.path)');"].enumerated() {
                let name = "\(named ? "named" : "untitled") \(code)", url = named ? try write("closed\(i).txt", "a\n") : workDir.appendingPathComponent("unsaved\(i).txt")
                let (document, view) = named ? try open(url) : try untitled(savingTo: url)
                if named { type(view, "x") }
                try setMacro(code, on: "nMacroOnSave")
                (questions, closeAnswer) = (0, no)
                let answers = Answers([true])
                save(view)
                XCTAssertTrue(waitUntil(25) { questions > 0 }, name)
                spin(1)
                answers.stop()
                XCTAssertEqual(questions, 1, name)
                XCTAssertEqual(contents(url), named ? "a\n" : "（ない）", name)
                XCTAssertEqual(text(view), i == 0 ? "" : "b\n", name)
                XCTAssertEqual(document.fileURL?.lastPathComponent, i == 0 ? nil : other.lastPathComponent, name)
                XCTAssertFalse(document.isDocumentEdited, name)
                XCTAssertEqual(contents(other), "b\n", name)
                XCTAssertEqual(answers.sheets.count, named ? 0 : 1, name)
                // その後も、ふつうに打って保存できる
                set(["nMacroOnSave": "-1"], section: "Macro")
                if i == 1 {
                    type(view, "y")
                    save(view)
                    XCTAssertTrue(waitUntil { contents(other) == "yb\n" }, name)
                }
                for document in documents { close(document) }
            }
        }
        XCTAssertEqual(errors, [])
    }

    /// 名前を付けて保存でタイプが変わったときの自動実行マクロ（nMacroOnTypeChanged）は、書いた後に動く。その中で保存・閉じるを頼んだら、
    /// マクロの後の内容ももう一度書く（保存して閉じるときは、閉じる前に）。「いいえ」と答えて閉じたら、保存したファイルはそのまま
    func testSavingInsideTheMacroAfterTheTypeChanged() throws {
        useTabs()
        for (i, (code, answer, file)) in [("FileSave();", yes, "xm"), ("FileSaveAll();", yes, "xm"), ("FileClose();", yes, "xm"), ("FileClose();", no, "x")].enumerated() {
            for closes in [false, true] {
                let name = "\(code) \(answer) \(closes ? "保存して閉じる" : "保存")", url = workDir.appendingPathComponent("type\(i)-\(closes).cpp")
                let (document, view) = try untitled(savingTo: url)
                try setMacro("InsText('m');" + code, on: "nMacroOnTypeChanged")
                (questions, closeAnswer) = (0, answer)
                let answers = Answers([true])
                CommandTable.perform(closes ? 30109 : 30103, from: view)
                XCTAssertTrue(waitUntil(25) { contents(url) == file && document.windowControllers.isEmpty == closes }, "\(name) \(contents(url))")
                spin(0.5)
                answers.stop()
                XCTAssertEqual(contents(url), file, name)
                XCTAssertEqual(answers.sheets.count, 1, name)
                XCTAssertEqual(questions, code == "FileClose();" ? 1 : 0, name)
                XCTAssertEqual(document.windowControllers.isEmpty, closes, name)
                if !closes {
                    XCTAssertEqual(text(view), answer == no ? "" : file, name)
                    XCTAssertFalse(document.isDocumentEdited, name)
                }
                set(["nMacroOnTypeChanged": "-1"], section: "Macro")
                for document in documents { close(document) }
            }
        }
        // 保存を頼んだ後で、閉じて（「いいえ」）、別のファイルを読んだ：その中身を、保存したファイルに書かない
        let other = try write("type-other.txt", "b\n"), url = workDir.appendingPathComponent("type-other.cpp"), (document, view) = try untitled(savingTo: url)
        try setMacro("InsText('m');FileSave();FileClose();FileOpen('\(other.path)');InsText('z');", on: "nMacroOnTypeChanged")
        (questions, closeAnswer) = (0, no)
        let answers = Answers([true])
        save(view)
        XCTAssertTrue(waitUntil(25) { text(view) == "zb\n" }, text(view))
        spin(0.5)
        answers.stop()
        XCTAssertEqual(questions, 1)
        XCTAssertEqual([url, other].map(contents), ["x", "b\n"])
        XCTAssertEqual(document.fileURL?.lastPathComponent, other.lastPathComponent)
        XCTAssertTrue(document.isDocumentEdited)
        XCTAssertEqual(errors, [])
    }

    /// スクリプトが始めた別のスクリプトの中で、保存のパネル・保存できないというメッセージが出る：外側の「マクロ実行中・・・」の窓口もしまって、答えられるようにする。
    /// 前は、モーダルのままの窓口の後ろで、いつまでも待った
    func testSheetsInsideANestedScript() throws {
        answerQuestions()
        set(["nMacroCancelTimer": "1"], section: "Macro")
        var shown = 0
        JSMacroRunner.cancelPanelDidShow = { _ in shown += 1 }
        restore { JSMacroRunner.cancelPanelDidShow = nil }
        func run(_ inner: String, _ view: EditorTextView) throws -> Answers {
            shown = 0
            var before = 0
            let path = try script(inner).path
            let source = "var t = new Date().getTime(); while (new Date().getTime() - t < 1500) { GetLineCount(0); }\nExecExternalMacro('\(path)');InsText('o');"
            let answers = Answers([true]) { _ in before = shown }
            XCTAssertTrue(JSMacroRunner(view: view, source: source, path: workDir.appendingPathComponent("outer.js").path).run(), "\(errors)")
            answers.stop()
            XCTAssertEqual(before, 1, "シートが出たとき、外側の窓口が出ていた")
            XCTAssertEqual(answers.sheets.count, 1, inner)
            XCTAssertEqual(answers.blocked, 0, inner)
            XCTAssertNil(NSApp.modalWindow, inner)
            XCTAssertNil(JSMacroRunner.cancelPanelWindow, inner)
            return answers
        }
        for i in 0...1 {
            let target = workDir.appendingPathComponent("nested\(i).txt"), (_, view) = try untitled(savingTo: target)
            let code = i == 0 ? "FileSave();" : "FileSaveAsDialog('\(target.path)');"	// 引数がないと、saveAsDefaults は消える
            let answers = try run(code + "InsText('i');", view)
            XCTAssertTrue(answers.sheets.first is NSSavePanel, code)
            XCTAssertEqual(contents(target), "x", code)
            XCTAssertEqual(text(view), "xio", code)
        }
        let (document, view) = try open("locked.txt", "a\n"), url = workDir.appendingPathComponent("locked.txt")
        type(view, "x")
        try FileManager.default.setAttributes([.posixPermissions: 0o444], ofItemAtPath: url.path)
        _ = try run("FileClose();InsText('i');", view)
        XCTAssertEqual(questions, 1)
        XCTAssertEqual(contents(url), "a\n")
        XCTAssertEqual(text(view), "xioa\n")
        XCTAssertTrue(document.isDocumentEdited)
        XCTAssertEqual(errors, [])
    }

    /// 「すべて上書き保存」：前の保存（⌘S）のメッセージにまだ答えていない文書があっても、ほかの文書はすぐ保存する。答えを待つ文書は見せる。
    /// 前は、その文書の後ろのものが、答えるまで保存されなかった（隠れているタブなら、だれも気づかない）
    func testSaveAllDoesNotStopAtAnUnansweredMessage() throws {
        useTabs()
        let urls = try ["a", "b", "c"].map { try write("all-\($0).txt", "\($0)\n") }
        let tabs = try urls.map { try open($0) }
        for (_, view) in tabs { type(view, "x") }
        try FileManager.default.setAttributes([.posixPermissions: 0o444], ofItemAtPath: urls[0].path)
        bringToFront(try controller(tabs[0].0))
        save(tabs[0].1)
        let window = try XCTUnwrap(tabs[0].1.window)
        XCTAssertTrue(waitUntil { window.attachedSheet != nil })
        let message = window.attachedSheet
        bringToFront(try controller(tabs[2].0))
        XCTAssertFalse(window.isVisible)
        try XCTUnwrap(NSDocumentController.shared as? SakuraDocumentController).saveAllQuietly(nil)
        XCTAssertTrue(waitUntil { urls.dropFirst().map(contents) == ["xb\n", "xc\n"] }, "\(urls.map(contents))")
        XCTAssertTrue(waitUntil { window.isVisible }, "答えを待っている文書を見せる")
        XCTAssertTrue(window.attachedSheet === message)
        XCTAssertEqual(contents(urls[0]), "a\n")
        // 書けるようにしてから答える：その文書も保存する
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: urls[0].path)
        Answers.press(try XCTUnwrap(message), ok: true)
        XCTAssertTrue(waitUntil { contents(urls[0]) == "xa\n" }, contents(urls[0]))
        XCTAssertTrue(waitUntil { tabs.allSatisfy { !$0.0.isDocumentEdited } })
    }
}
