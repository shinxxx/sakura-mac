// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge
import XCTest

/// 1.0.2（第 4 次卡死测试）：マクロの中では、保存のパネル・確認に答えてもらうまで待つ。その待ち方が、ほかの所で止まらないこと：
/// - ファイルを開いた後・名前を付けて保存した後の自動実行マクロや起動の引数（-M）のマクロは、メインキュー（DispatchQueue.main）の処理の中で動くことがある。
///   待っている間、メインキューのほかの処理は動かないが、シートの答えは来る
/// - 保存前の自動実行マクロの中で、同じ文書をまた保存する・閉じる：保存のパネルは今の保存が終わるまで出ないので、待つと終わらない
/// - スクリプトが始めた別のスクリプトの中では、外側の「マクロ実行中・・・」の窓口もしまわないと、シートに答えられない
/// - 「すべて上書き保存」は、前のメッセージにまだ答えていない文書で止まらないで、ほかの文書を先に保存する
/// - 保存の前の確認・閉じる確認に答えた後で動くマクロの中で、またシートが出る：答え終わったシートが付いたままだと、次のシートはどこにも出ない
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
        private var answers: [Bool?]
        private let onShow: (NSWindow) -> Void
        private var timer: Timer?
        private let limit = Date().addingTimeInterval(20)

        /// answers：true は「保存」「OK」「はい」、false は「キャンセル」、nil は「保存しない」「いいえ」。足りなければ「キャンセル」
        init(_ answers: [Bool?], onShow: @escaping (NSWindow) -> Void = { _ in }) {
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

        static func press(_ sheet: NSWindow, ok: Bool?, until limit: Date = Date().addingTimeInterval(10)) {
            if let panel = sheet as? NSSavePanel {
                guard ok == true else { return panel.cancel(nil) }
                guard let parent = panel.sheetParent else { return }	// 待っている間に閉じた
                // テストのフォルダーの外（ユーザーの「書類」など）には保存しない：saveAsDefaults がないと、パネルはいつもの場所で出る。
                // 頼んだ場所に替わるのは、出てからしばらく後のことがある（GitHub の macOS 26 で、0.5 秒たってもまだ「書類」だった）：替わるまで待つ
                if panel.url?.path.contains("/retest9-") == true { return parent.endSheet(panel, returnCode: .OK) }
                guard Date() > limit else {
                    return RunLoop.main.add(Timer(timeInterval: 0.1, repeats: false) { _ in press(sheet, ok: ok, until: limit) }, forMode: .common)
                }
                XCTFail("保存する所がテストのフォルダーではない：\(panel.url?.path ?? "")、頼んだ所 \(panel.directoryURL?.path ?? "")")
                return panel.cancel(nil)
            }
            func buttons(_ view: NSView) -> [NSButton] { view.subviews.flatMap { ($0 as? NSButton).map { [$0] } ?? buttons($0) } }
            let all = (sheet.contentView.map(buttons) ?? []).filter { !$0.isHidden && $0.bezelStyle != .helpButton && !$0.title.isEmpty }
            if let ok {
                (all.first { $0.keyEquivalent == (ok ? "\r" : "\u{1b}") } ?? all.first)?.performClick(nil)
            } else if let button = all.first(where: { $0.cell !== sheet.defaultButtonCell && !["\r", "\u{1b}"].contains($0.keyEquivalent) }) {	// 出すと、既定のボタンの keyEquivalent は空になる
                button.performClick(nil)
            } else {
                XCTFail("「いいえ」「保存しない」がない：\(all.map(\.title))")
            }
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

    /// 名前のある文書では、保存前の自動実行マクロの中の FileSave・FileSaveAs は、その場で書く（前と同じ）：後の命令が、保存したファイルを使える。
    /// 名前を付けて保存のときの FileSave は、今のファイルに書く。パネルの出る FileSaveAsDialog は待たない：FileSaveAs で一度保存した後も
    func testSavingToDiskInsideTheMacroBeforeSaving() throws {
        useTabs()
        let copy = "FileSaveAs('COPY', 4, 0);", third = workDir.appendingPathComponent("third.txt")
        // マクロ（この前に InsText('m')。FILE は開いているファイル、COPY は写し）、開いているファイル・写し・新しい名前のファイルの中身、画面、閉じる確認の数、シートの数
        struct Case { let code: String, file: String, copy: String?, named: String?, text: String, questions: Int, sheets: Int }
        let cases = [
            Case(code: "FileSave();InsFile('FILE');", file: "xmxm", copy: nil, named: nil, text: "xmxm", questions: 0, sheets: 0),
            Case(code: "FileSaveAll();InsFile('FILE');", file: "xmxm", copy: nil, named: nil, text: "xmxm", questions: 0, sheets: 0),
            Case(code: "FileSave();FileClose();", file: "xm", copy: nil, named: nil, text: "", questions: 0, sheets: 0),
            Case(code: "FileSave();InsText('n');", file: "xm", copy: nil, named: "xmn", text: "xmn", questions: 0, sheets: 1),
            Case(code: copy + "FileSaveAsDialog('\(third.path)');InsText('n');", file: "xmn", copy: "xm", named: nil, text: "xmn", questions: 0, sheets: 1),
            Case(code: copy + "InsText('n');FileSave();InsText('o');", file: "xmno", copy: "xmn", named: nil, text: "xmno", questions: 0, sheets: 0),
            Case(code: copy + "InsText('n');FileClose();", file: "xmn", copy: "xm", named: nil, text: "xmn", questions: 1, sheets: 0),
        ]
        for (i, c) in cases.enumerated() {
            for untitled in (c.copy == nil ? [false] : [false, true]) {	// 無題の文書のパネルで選んだファイルも「開いているファイル」
                let name = "\(c.code) \(untitled ? "無題" : "")", stem = "disk\(i)-\(untitled)"
                let url = untitled ? workDir.appendingPathComponent("\(stem).txt") : try write("\(stem).txt", "")
                let copied = workDir.appendingPathComponent("\(stem)-copy.txt"), renamed = workDir.appendingPathComponent("\(stem)-new.txt")
                let (document, view) = untitled ? try self.untitled(savingTo: url) : try open(url)
                if !untitled { type(view, "x") }
                try setMacro("InsText('m');" + c.code.replacingOccurrences(of: "FILE", with: url.path).replacingOccurrences(of: "COPY", with: copied.path), on: "nMacroOnSave")
                (questions, closeAnswer) = (0, yes)
                let answers = Answers(untitled || c.named != nil ? [true] : [])
                if c.named == nil {
                    save(view)
                } else {
                    document.saveAsDefaults = (path: renamed.path, charset: Int(document.editor.encoding), eol: 0)
                    document.saveAs(nil)
                }
                XCTAssertTrue(waitUntil(25) { contents(c.named == nil ? url : renamed) == c.named ?? c.file }, "\(name) \(contents(url)) \(contents(renamed))")
                XCTAssertTrue(waitUntil(25) { answers.sheets.count == (untitled ? 1 : c.sheets) && document.windowForSheet?.attachedSheet == nil }, "\(name) \(answers.sheets.count)")
                spin(0.5)
                answers.stop()
                XCTAssertEqual([url, copied, renamed, third].map(contents), [c.file, c.copy ?? "（ない）", c.named ?? "（ない）", "（ない）"], name)
                XCTAssertEqual(text(view), c.text, name)
                XCTAssertFalse(document.isDocumentEdited, name)
                XCTAssertEqual(questions, c.questions, name)
                XCTAssertEqual(answers.sheets.count, untitled ? 1 : c.sheets, name)
                set(["nMacroOnSave": "-1"], section: "Macro")
                for document in documents { close(document) }
            }
        }
        XCTAssertEqual(errors, [])
    }

    /// 名前を付けて保存でタイプが変わったときの自動実行マクロ（nMacroOnTypeChanged）は、書き終わった後に動く：その中の保存・閉じる・保存のパネルは、
    /// ふつうのマクロと同じに、その場で終わってから次の命令へ進む。マクロの後の変更は、保存していないまま残る
    func testMacroAfterTheTypeChanged() throws {
        useTabs()
        let second = workDir.appendingPathComponent("second.cpp"), none = "（ない）"
        let opens = "FileOpen('ANOTHER');InsText('z');", dialog = "FileSaveAsDialog('\(second.path)');InsText('n');"
        /// マクロ（この前に InsText('m')。ANOTHER は別のファイル）、閉じる確認への答え、シートへの答え（初めは保存のパネル）、保存したファイルと second.cpp の中身、画面、閉じる確認の数
        struct Case { let code: String, answer: Int, sheets: [Bool], file: String, second: String, text: String, questions: Int }
        let cases = [
            Case(code: "", answer: yes, sheets: [true], file: "x", second: none, text: "xm", questions: 0),
            Case(code: "FileSave();", answer: yes, sheets: [true], file: "xm", second: none, text: "xm", questions: 0),
            Case(code: "FileSave();InsText('n');", answer: yes, sheets: [true], file: "xm", second: none, text: "xmn", questions: 0),
            Case(code: "FileSaveAll();InsText('n');", answer: yes, sheets: [true], file: "xm", second: none, text: "xmn", questions: 0),
            Case(code: "FileClose();", answer: yes, sheets: [true], file: "xm", second: none, text: "", questions: 1),
            Case(code: "FileClose();", answer: no, sheets: [true], file: "x", second: none, text: "", questions: 1),
            Case(code: "FileClose();" + opens, answer: yes, sheets: [true], file: "xm", second: none, text: "zb\n", questions: 1),
            Case(code: "FileClose();" + opens, answer: no, sheets: [true], file: "x", second: none, text: "zb\n", questions: 1),
            Case(code: "FileSave();FileClose();" + opens, answer: no, sheets: [true], file: "xm", second: none, text: "zb\n", questions: 0),
            Case(code: dialog, answer: yes, sheets: [true, true], file: "x", second: "xm", text: "xmn", questions: 0),
            Case(code: dialog, answer: yes, sheets: [true, false], file: "x", second: none, text: "xmn", questions: 0),
            Case(code: "FileClose();InsText('z');FileClose();", answer: yes, sheets: [true, false], file: "xm", second: none, text: "z", questions: 2),
        ]
        for (i, c) in cases.enumerated() {
            let name = "\(i) \(c.code) \(c.answer) \(c.sheets)", url = workDir.appendingPathComponent("type\(i).cpp")
            let another = try write("another\(i).txt", "b\n")	// 二度目に開くと、前のカーソルの位置に戻る
            try? FileManager.default.removeItem(at: second)
            let (document, view) = try untitled(savingTo: url)
            try setMacro("InsText('m');" + c.code.replacingOccurrences(of: "ANOTHER", with: another.path), on: "nMacroOnTypeChanged")
            (questions, closeAnswer) = (0, c.answer)
            let answers = Answers(c.sheets)
            save(view)
            XCTAssertTrue(waitUntil(25) { contents(url) == c.file && text(view) == c.text && answers.sheets.count == c.sheets.count }, "\(name) \(contents(url)) \(text(view))")
            XCTAssertTrue(waitUntil(5) { document.windowForSheet?.attachedSheet == nil }, name)
            spin(0.5)
            answers.stop()
            XCTAssertEqual([url, second, another].map(contents), [c.file, c.second, "b\n"], name)
            XCTAssertEqual(text(view), c.text, name)
            XCTAssertEqual(document.isDocumentEdited, !c.text.isEmpty && c.text != c.file, name)
            XCTAssertEqual(questions, c.questions, name)
            XCTAssertEqual(answers.sheets.count, c.sheets.count, name)
            // その後も、ふつうに保存できる（前の保存がまだ終わっていないと見て、飛ばさない）
            set(["nMacroOnTypeChanged": "-1"], section: "Macro")
            if let file = document.fileURL, document.isDocumentEdited {
                save(view)
                XCTAssertTrue(waitUntil { contents(file) == c.text }, "\(name) \(contents(file))")
            }
            for document in documents { close(document) }
        }
        XCTAssertEqual(errors, [])
    }

    /// 保存して閉じる：タイプ変更後のマクロが、また保存した・閉じた後でも、閉じる。保存した後でまた変えたら、閉じる前に聞く
    func testSavingAndClosingWithTheMacroAfterTheTypeChanged() throws {
        useTabs()
        for (i, (code, answer, file, closes)) in [("FileSave();", yes, "xm", true), ("FileClose();", yes, "xm", true), ("FileClose();", no, "x", true),
                                                  ("FileSave();InsText('n');", yes, "xm", false)].enumerated() {
            let name = "\(code) \(answer)", url = workDir.appendingPathComponent("close\(i).cpp"), (document, view) = try untitled(savingTo: url)
            try setMacro("InsText('m');" + code, on: "nMacroOnTypeChanged")
            (questions, closeAnswer) = (0, answer)
            let answers = Answers([true, false])	// 保存のパネル、閉じる確認（キャンセル）
            CommandTable.perform(30109, from: view)
            XCTAssertTrue(waitUntil(25) { contents(url) == file && (closes ? document.windowControllers.isEmpty : answers.sheets.count == 2) }, "\(name) \(contents(url))")
            XCTAssertTrue(waitUntil(5) { closes || document.windowForSheet?.attachedSheet == nil }, name)
            spin(0.5)
            answers.stop()
            XCTAssertEqual(contents(url), file, name)
            XCTAssertEqual(answers.sheets.count, closes ? 1 : 2, name)
            XCTAssertEqual(document.windowControllers.isEmpty, closes, name)
            XCTAssertEqual(questions, code == "FileClose();" ? 1 : 0, name)
            if !closes { XCTAssertEqual(text(view), "xmn", name) }
            set(["nMacroOnTypeChanged": "-1"], section: "Macro")
            for document in documents { close(document) }
        }
        XCTAssertEqual(errors, [])
    }

    /// 保存の前の確認（改行コードの混在）に答えた後の自動実行マクロの中で、同じ確認・保存のパネルがまた出る：答えられて、先へ進む。
    /// 前は、FileSaveAs で写しを保存するマクロがそこで止まったままになった（答え終わった確認が付いたままで、次の確認がどこにも出なかった）
    func testMacrosAfterAnsweringAQuestion() throws {
        useTabs()
        let macroSaveTimeout = SakuraDocument.macroSaveTimeout
        restore { SakuraDocument.macroSaveTimeout = macroSaveTimeout }
        SakuraDocument.macroSaveTimeout = 5
        let second = workDir.appendingPathComponent("second.txt"), none = "（ない）", no: Bool? = nil
        let dialog = "FileSaveAsDialog('SECOND');InsText('n');", copy = "FileSaveAs('SECOND', 4, 0);InsText('n');"
        enum Start { case save, saveAs(eol: Int), untitled(String), close }
        /// 何をするか（初めの中身は before の先頭に x、カーソルは x の後ろ）、自動実行マクロ（この前に InsText('m')。SECOND は second.txt）、シートへの答え、
        /// 保存したファイルと second.txt の中身、画面（nil は閉じた）、答える前に閉じてもよいシートの数
        struct Case {
            let start: Start, key: String, code: String, answers: [Bool?], file: String, second: String, text: String?
            var unanswered = 0, before = "a\r\nb\n"
        }
        let cases = [
            // 名前のある文書の上書き保存。マクロの FileSaveAll は FileSave と同じ：その場でもう一度聞いて、答えは待たない（ここでは、今の保存が書いた後で「キャンセル」）
            Case(start: .save, key: "nMacroOnSave", code: "FileSaveAll();InsText('n');", answers: [no, false], file: "xmna\nb\n", second: none, text: "xmna\nb\n"),
            Case(start: .save, key: "nMacroOnSave", code: "FileSaveAll();InsText('n');", answers: [true, false], file: "xmna\nb\n", second: none, text: "xmna\nb\n"),
            Case(start: .save, key: "nMacroOnSave", code: "FileSave();InsText('n');", answers: [no, false], file: "xmna\nb\n", second: none, text: "xmna\nb\n"),
            Case(start: .save, key: "nMacroOnSave", code: copy, answers: [no, no], file: "xmna\nb\n", second: "xma\nb\n", text: "xmna\nb\n"),
            Case(start: .save, key: "nMacroOnSave", code: copy, answers: [true, true], file: "xmna\nb\n", second: "xma\nb\n", text: "xmna\nb\n"),
            // 名前を付けて保存：パネルで改行コードを選んだ（1：CR+LF）ときは、パネルのすぐ後のマクロの中で初めて聞かれる
            Case(start: .saveAs(eol: 0), key: "nMacroOnSave", code: copy, answers: [true, no, no], file: "xmna\nb\n", second: "xma\nb\n", text: "xmna\nb\n"),
            Case(start: .saveAs(eol: 1), key: "nMacroOnSave", code: copy, answers: [true, no], file: "xmna\nb\n", second: "xma\nb\n", text: "xmna\nb\n"),
            Case(start: .saveAs(eol: 1), key: "nMacroOnSave", code: "FileSaveAll();InsText('n');", answers: [true, false], file: "xmna\nb\n", second: none, text: "xmna\nb\n"),
            // 無題の文書を保存した後のマクロ（タイプ変更後・開いた後）：ふつうのマクロと同じに、答えるまで待つ
            Case(start: .untitled("cpp"), key: "nMacroOnTypeChanged", code: dialog, answers: [true, no, true, no], file: "xa\nb\n", second: "xma\nb\n", text: "xmna\nb\n"),
            Case(start: .untitled("cpp"), key: "nMacroOnTypeChanged", code: "FileSaveAll();InsText('n');", answers: [true, no, no], file: "xma\nb\n", second: none, text: "xmna\nb\n"),
            Case(start: .untitled("txt"), key: "nMacroOnOpened", code: dialog, answers: [true, no, true, no], file: "xa\nb\n", second: "xma\nb\n", text: "xmna\nb\n"),
            Case(start: .untitled("txt"), key: "nMacroOnOpened", code: "FileSaveAll();InsText('n');", answers: [true, no, no], file: "xma\nb\n", second: none, text: "xmna\nb\n"),
            // ⌘W の確認に「保存」と答えた（macOS の確認）
            Case(start: .close, key: "nMacroOnSave", code: "FileSave();", answers: [true, no, false], file: "xma\nb\n", second: none, text: nil, unanswered: 1),
            Case(start: .close, key: "nMacroOnSave", code: copy, answers: [true, no, no], file: "xmna\nb\n", second: "xma\nb\n", text: nil),
            // 「保存」のすぐ後のマクロの中で初めて聞かれる（シフト JIS では、絵文字が失われる）
            Case(start: .close, key: "nMacroOnSave", code: "FileSaveAs('SECOND', 0, 0);InsText('n');", answers: [true, true],
                 file: "xmna😀\nb\n", second: "xma\nb\n", text: nil, before: "a😀\nb\n"),
        ]
        for (i, c) in cases.enumerated() {
            let name = "\(i) \(c.start) \(c.key) \(c.code)", windows = NSApp.windows.filter(\.isVisible)
            try? FileManager.default.removeItem(at: second)
            let source = workDir.appendingPathComponent("question\(i).txt")
            var url = source
            let made: (SakuraDocument, EditorTextView)
            if case .untitled(let ext) = c.start {
                url = url.deletingPathExtension().appendingPathExtension(ext)
                made = try untitled(c.before)
                made.0.saveAsDefaults = (path: url.path, charset: Int(made.0.editor.encoding), eol: 0)
            } else {
                made = try open(write("question\(i).txt", c.before))
            }
            let (document, view) = made
            view.setCaret(pos(0, 0))
            type(view, "x")
            XCTAssertEqual(document.editor.checkSave(encoding: document.editor.encoding, eol: .none).eolMixed, c.before.unicodeScalars.contains("\r"), name)
            try setMacro("InsText('m');" + c.code.replacingOccurrences(of: "SECOND", with: second.path), on: c.key)
            let answers = Answers(c.answers)
            switch c.start {
            case .save, .untitled: save(view)
            case .saveAs(let eol):
                url = workDir.appendingPathComponent("renamed\(i).txt")
                document.saveAsDefaults = (path: url.path, charset: Int(document.editor.encoding), eol: eol)
                document.saveAs(nil)
            case .close: view.window?.performClose(nil)
            }
            let copied = { self.contents(second).replacingOccurrences(of: "?", with: "") }	// 失われた文字は「?」
            let isDone = {
                answers.sheets.count >= c.answers.count - c.unanswered && self.contents(url) == c.file && copied() == c.second
                    && (c.text == nil ? document.windowControllers.isEmpty : document.windowForSheet?.attachedSheet == nil)
            }
            XCTAssertTrue(waitUntil(25, isDone), "\(name) シート \(answers.sheets.count)「\(contents(url))」「\(contents(second))」")
            spin(0.5)
            answers.stop()
            XCTAssertTrue((c.answers.count - c.unanswered ... c.answers.count).contains(answers.sheets.count), "\(name) シート \(answers.sheets.count)")
            XCTAssertEqual([contents(url), copied()], [c.file, c.second], name)
            if case .saveAs = c.start { XCTAssertEqual(contents(source), "a\nb\n", name) }
            XCTAssertEqual(document.windowControllers.isEmpty, c.text == nil, name)
            if let expected = c.text {
                XCTAssertEqual(text(view), expected, name)
                XCTAssertEqual(document.isDocumentEdited, c.text != c.file, name)
                XCTAssertNil(document.saveAsDefaults, name)
            }
            set(["nMacroOnSave": "-1", "nMacroOnTypeChanged": "-1", "nMacroOnOpened": "-1"], section: "Macro")
            for document in documents { close(document) }
            func left() -> [String] {
                NSApp.windows.filter { window in window.isVisible && !windows.contains { $0 === window } }.map { "\(Swift.type(of: $0)) \($0.title)" }
            }
            XCTAssertTrue(waitUntil { left().isEmpty }, "\(name) 閉じた後に残っている窓口 \(left())")
        }
        XCTAssertEqual(errors, [])
    }

    /// 保存前の自動実行マクロの FileSave がもう一度聞いた確認が残ったまま、「閉じて(無題)」「閉じて開く」が終わった：
    /// 後で答えても、空の・ほかのファイルの中身で、保存したばかりのファイルを上書きしない
    func testAQuestionLeftAfterClosingDoesNotOverwriteTheFile() throws {
        useTabs()
        let cases: [(Bool, Bool?)] = [(false, nil), (false, true), (false, false), (true, nil), (true, true)]
        for (i, (opensOther, answer)) in cases.enumerated() {
            let name = "\(i) \(opensOther) \(String(describing: answer))", other = try write("other\(i).txt", "c\n")
            let (document, view) = try open("left\(i).txt", "a\r\nb\n"), url = workDir.appendingPathComponent("left\(i).txt")
            view.setCaret(pos(0, 0))
            type(view, "x")
            try setMacro("InsText('m');FileSave();", on: "nMacroOnSave")
            var shown = 0
            // 閉じる確認に「保存」、改行コードの混在に「いいえ」。マクロの FileSave の確認には、閉じ終わってから答える
            let answers = Answers([true, nil, answer]) { [unowned self] _ in
                shown += 1
                if shown == 3 { waitUntil { document.fileURL?.lastPathComponent != url.lastPathComponent } }
            }
            if opensOther {
                document.confirmClose { document.replace(with: other) }
            } else {
                CommandTable.perform(30105, from: view)
            }
            XCTAssertTrue(waitUntil(25) { answers.sheets.count == 3 && document.windowForSheet?.attachedSheet == nil }, "\(name) シート \(answers.sheets.count)")
            spin(0.5)
            answers.stop()
            XCTAssertEqual(answers.sheets.count, 3, name)
            XCTAssertEqual([url, other].map(contents), ["xma\nb\n", "c\n"], name)
            XCTAssertEqual(document.fileURL?.lastPathComponent, opensOther ? other.lastPathComponent : nil, name)
            XCTAssertEqual(text(view), opensOther ? "c\n" : "", name)
            XCTAssertFalse(document.isDocumentEdited, name)
            set(["nMacroOnSave": "-1"], section: "Macro")
            for document in documents { close(document) }
        }
        XCTAssertEqual(errors, [])
    }

    /// 「閉じて(無題)」「閉じて開く」・ファイルのドロップ：閉じる確認（macOS のもの）に答えた後の「開いた後」の自動実行マクロの中で、保存のパネルが出る
    func testMacroAfterTheCloseQuestion() throws {
        useTabs()
        let second = workDir.appendingPathComponent("second.txt"), cases: [(Bool, Bool?)] = [(false, nil), (false, true), (true, nil), (true, true)]
        for (i, (opensOther, saves)) in cases.enumerated() {
            let name = "\(i) \(opensOther) \(saves == true)", other = try write("other\(i).txt", "b\n")
            try? FileManager.default.removeItem(at: second)
            let (document, view) = try open("closing\(i).txt", "a\n"), url = workDir.appendingPathComponent("closing\(i).txt")
            type(view, "x")
            try setMacro("InsText('m');FileSaveAsDialog('\(second.path)');InsText('n');", on: "nMacroOnOpened")
            let answers = Answers([saves, true])
            if opensOther {
                document.confirmClose { document.replace(with: other) }
            } else {
                CommandTable.perform(30105, from: view)
            }
            let after = opensOther ? "mnb\n" : "mn", saved = opensOther ? "mb\n" : "m"
            XCTAssertTrue(waitUntil(25) { text(view) == after && contents(second) == saved }, "\(name) シート \(answers.sheets.count)「\(text(view))」「\(contents(second))」")
            spin(0.5)
            answers.stop()
            XCTAssertEqual(answers.sheets.count, 2, name)
            XCTAssertEqual(text(view), after, name)
            XCTAssertEqual([url, second, other].map(contents), [saves == true ? "xa\n" : "a\n", saved, "b\n"], name)
            XCTAssertEqual(document.fileURL?.lastPathComponent, "second.txt", name)
            XCTAssertNil(document.windowForSheet?.attachedSheet, name)
            set(["nMacroOnOpened": "-1"], section: "Macro")
            for document in documents { close(document) }
        }
        XCTAssertEqual(errors, [])
    }

    /// 断った保存のパネルの初めの名前（マクロの引数）は、次に出すパネルに残らない
    func testDefaultsOfARefusedPanelAreForgotten() throws {
        let first = workDir.appendingPathComponent("first.txt"), (document, view) = try untitled(savingTo: first)
        save(view)
        XCTAssertTrue(waitUntil { document.windowForSheet?.attachedSheet is NSSavePanel })
        let panel = try XCTUnwrap(document.windowForSheet?.attachedSheet as? NSSavePanel)
        XCTAssertEqual(panel.nameFieldStringValue, "first.txt")
        document.saveAsDefaults = (path: workDir.appendingPathComponent("refused.txt").path, charset: -1, eol: 0)
        document.runModalSavePanel(for: .saveAsOperation, delegate: nil, didSave: nil, contextInfo: nil)
        XCTAssertNil(document.saveAsDefaults)
        XCTAssertTrue(document.windowForSheet?.attachedSheet === panel)
        Answers.press(panel, ok: false)
        XCTAssertTrue(waitUntil { document.windowForSheet?.attachedSheet == nil })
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
