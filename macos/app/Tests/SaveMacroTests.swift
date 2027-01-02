// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge
import XCTest

/// 1.0.2（第 4 次卡死测试）：マクロの中では、保存のパネル・確認に答えてもらうまで待つ。その待ち方が、ほかの所で止まらないこと：
/// - ファイルを開いた後・名前を付けて保存した後の自動実行マクロや起動の引数（-M）のマクロは、メインキュー（DispatchQueue.main）の処理の中で動くことがある。
///   待っている間、メインキューのほかの処理は動かないが、シートの答えは来る
/// - 保存前の自動実行マクロの中で、同じ文書をまた保存する・閉じる：今の保存が終わるまで始まらないので、待つと終わらない
///
/// シートのボタンは、本当のキー・クリックと同じく、メインキューの外（タイマー）から押す
final class SaveMacroTests: FullRetest9TestCase {
    /// 文書に出たシートに、出た順に少し待ってから答える
    private final class Answers {
        /// 出たシート
        private(set) var sheets: [NSWindow] = []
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
                RunLoop.main.add(Timer(timeInterval: 0.5, repeats: false) { _ in Self.press(sheet, ok: ok) }, forMode: .common)
            }
        }

        private static func press(_ sheet: NSWindow, ok: Bool) {
            if let panel = sheet as? NSSavePanel {
                if ok { panel.sheetParent?.endSheet(panel, returnCode: .OK) } else { panel.cancel(nil) }
                return
            }
            func buttons(_ view: NSView) -> [NSButton] { view.subviews.flatMap { ($0 as? NSButton).map { [$0] } ?? buttons($0) } }
            let all = sheet.contentView.map(buttons) ?? []
            (all.first { $0.keyEquivalent == (ok ? "\r" : "\u{1b}") } ?? all.first { !$0.title.isEmpty })?.performClick(nil)
        }
    }

    private var questions = 0, errors: [String] = []

    /// 自動実行マクロにする（nMacroOnSave：保存前、nMacroOnOpened：開いた後）。閉じる確認には「はい」
    private func setMacro(_ code: String, on key: String) throws {
        let saved = (SakuraDocument.macroCloseQuestion, MacroHost.showError)
        restore { (SakuraDocument.macroCloseQuestion, MacroHost.showError) = saved }
        SakuraDocument.macroCloseQuestion = { [unowned self] _ in questions += 1; return 6 }
        MacroHost.showError = { [unowned self] in errors.append("\($0)：\($1)") }
        let url = workDir.appendingPathComponent("macro-\(UUID().uuidString.prefix(8)).js")
        try code.write(to: url, atomically: true, encoding: .utf8)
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
}
