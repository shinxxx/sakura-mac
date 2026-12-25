// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge
import XCTest

/// 第 65 步：第 64 步の差異表の「要修的问题」14〜22（打字・取り消し・ファイル）。
/// - 22 入力メソッド：変換を始めても選択範囲を消さず、確定で置き換える（一回の取り消しで戻る）。Esc の取り消しでは選択範囲が残る
/// - 14 マクロの取り消し単位：命令ごと。AddRefUndoBuffer・SetUndoBuffer・CommitUndoBuffer・AppendUndoBufferCursor（原版 COpeBlk の参照カウント）
/// - 15 ChgmodEOL の NEL・LS・PS、16 InsBoxText、17 インデントの後の選択範囲（文書の外の行頭まで）
/// - 18 宏 FileOpen：無題・未変更の窓口に読み、マクロはその文書で続く。19 前回と違う文字コードの問い合わせ
/// - 20 保存の後に「セーブ時の変換により失われました」を出さない。21 同じ窓口に読んだファイルの上書き保存で「移動されました」を出さない
/// Windows 版との値の対照は JSMacroTests.testWindowsCompare65（14〜17）と CI の compare64-check（第 64 步の対照の 14〜21）
final class Step65Tests: XCTestCase {
    private var documents: [SakuraDocument] = []
    private var directory: URL!
    private var errors: [String] = []
    private var dialogs: [String] = []
    private var saved: (((String, String) -> Void), ((String, EditorEncoding, EditorEncoding) -> Bool), ((String, Int, Bool, String) -> Void))!
    private var savedCommon: [String: String] = [:]
    private let notFound = NSRange(location: NSNotFound, length: 0)

    override func setUpWithError() throws {
        _ = TestCore.home
        _ = NSApplication.shared
        errors = []
        dialogs = []
        saved = (MacroHost.showError, SakuraDocument.askUsePreviousEncoding, MacroHost.openFile)
        MacroHost.showError = { [unowned self] _, message in errors.append(message) }
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("step65-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDown() {
        MacroHost.showError = saved.0
        SakuraDocument.askUsePreviousEncoding = saved.1
        MacroHost.openFile = saved.2
        if !savedCommon.isEmpty { _ = EditorCore.setCommonSettings(savedCommon, section: "Common") }
        savedCommon = [:]
        for document in documents { document.close() }
        documents = []
        try? FileManager.default.removeItem(at: directory)
    }

    private func makeDocument(_ text: String = "") throws -> (SakuraDocument, EditorTextView) {
        let document = SakuraDocument()
        NSDocumentController.shared.addDocument(document)
        document.makeWindowControllers()
        documents.append(document)
        document.showWindows()
        let view = try XCTUnwrap(document.editorWindowController?.textView)
        view.window?.makeFirstResponder(view)
        if !text.isEmpty {
            XCTAssertEqual(view.document.insert(text, at: EditorPosition(line: 0, column: 0)), .success)
            view.textChanged()
            view.setCaret(EditorPosition(line: 0, column: 0))
        }
        return (document, view)
    }

    private func pos(_ line: Int, _ column: Int) -> EditorPosition { EditorPosition(line: line, column: column) }

    @discardableResult
    private func runJS(_ view: EditorTextView, _ source: String) -> Bool {
        JSMacroRunner(view: view, source: source, path: directory.appendingPathComponent("t.js").path).run()
    }

    private func function(_ view: EditorTextView, _ code: Int) -> MacroValue? {
        MacroHost.handleFunction(code, [], view: view)
    }

    /// body の間に出たメッセージボックス（モーダル・シート）の文字を記録して、最初のボタン（はい・OK）で閉じる
    private func recordingDialogs(_ body: () throws -> Void) rethrows {
        let timer = Timer(timeInterval: 0.2, repeats: true) { [unowned self] _ in
            MainActor.assumeIsolated {
                if let modal = NSApp.modalWindow, !Step64DumpTests.alertText(modal).hasPrefix("マクロ実行中") {
                    dialogs.append(Step64DumpTests.alertText(modal))
                    NSApp.stopModal(withCode: .alertFirstButtonReturn)
                    modal.orderOut(nil)
                }
                for window in NSApp.windows {
                    if let sheet = window.attachedSheet, !Step64DumpTests.alertText(sheet).hasPrefix("マクロ実行中") {
                        dialogs.append(Step64DumpTests.alertText(sheet))
                        window.endSheet(sheet, returnCode: .alertFirstButtonReturn)
                    }
                }
            }
        }
        for mode in [RunLoop.Mode.common, .modalPanel, RunLoop.Mode("SakuraMacroWait")] { RunLoop.main.add(timer, forMode: mode) }
        defer { timer.invalidate() }
        try body()
        RunLoop.main.run(until: Date().addingTimeInterval(0.6))
    }

    // MARK: - 22 入力メソッド

    func testIMEKeepsSelectionUntilCommit() throws {
        let (_, view) = try makeDocument("abcdef")
        view.setSelection(from: pos(0, 1), to: pos(0, 4))
        view.setMarkedText("か", selectedRange: NSRange(location: 1, length: 0), replacementRange: notFound)
        XCTAssertEqual(view.document.text, "abcdef", "変換を始めても選択範囲の文字は消えない")
        XCTAssertNotNil(view.selection, "選択範囲もそのまま")
        view.setMarkedText("かな", selectedRange: NSRange(location: 2, length: 0), replacementRange: notFound)
        view.setMarkedText("仮名", selectedRange: NSRange(location: 0, length: 2), replacementRange: notFound)
        XCTAssertEqual(view.document.text, "abcdef")
        view.insertText("仮名", replacementRange: notFound)
        XCTAssertEqual(view.document.text, "a仮名ef", "確定の文字で選択範囲を置き換える")
        XCTAssertNil(view.selection)
        XCTAssertEqual(view.caret.column, 3)
        view.undo(nil)
        XCTAssertEqual(view.document.text, "abcdef", "一回の取り消しで元に戻る")
    }

    func testIMECancelKeepsSelection() throws {
        let (_, view) = try makeDocument("abcdef")
        // 後ろから選んだ選択範囲（カーソルが選択の先頭）
        view.setSelection(from: pos(0, 4), to: pos(0, 1))
        view.setMarkedText("か", selectedRange: NSRange(location: 1, length: 0), replacementRange: notFound)
        // Esc：入力メソッドは未確定文字を空にする
        view.setMarkedText("", selectedRange: NSRange(location: 0, length: 0), replacementRange: notFound)
        XCTAssertFalse(view.hasMarkedText())
        XCTAssertEqual(view.document.text, "abcdef")
        XCTAssertEqual(view.selection?.from.column, 1)
        XCTAssertEqual(view.selection?.to.column, 4)
        // 空の確定（insertText("")）でも選択範囲は残る
        view.setMarkedText("か", selectedRange: NSRange(location: 1, length: 0), replacementRange: notFound)
        view.insertText("", replacementRange: notFound)
        XCTAssertEqual(view.document.text, "abcdef")
        XCTAssertNotNil(view.selection)
        // 入力メソッドの確定（unmarkText：ほかをクリックした等）も選択範囲を置き換える
        view.setMarkedText("か", selectedRange: NSRange(location: 1, length: 0), replacementRange: notFound)
        view.unmarkText()
        XCTAssertEqual(view.document.text, "aかef")
        view.undo(nil)
        XCTAssertEqual(view.document.text, "abcdef")
    }

    func testIMEWithSelectionDrawsMarkedTextAfterSelection() throws {
        let (_, view) = try makeDocument("abcdef\nghi")
        view.setSelection(from: pos(0, 2), to: pos(0, 4))
        view.setMarkedText("にほん", selectedRange: NSRange(location: 3, length: 0), replacementRange: notFound)
        // 未確定文字は選択範囲の後ろ（カーソルは選択の終わり）に入り、入力メソッドに渡す位置もそこ
        XCTAssertEqual(view.markedRange(), NSRange(location: 4, length: 3))
        XCTAssertEqual(view.attributedSubstring(forProposedRange: NSRange(location: 0, length: 9), actualRange: nil)?.string, "abcdにほんef")
        // 描いても落ちない
        let image = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 400, pixelsHigh: 100, bitsPerSample: 8, samplesPerPixel: 4,
                                     hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
        if let image { view.cacheDisplay(in: view.visibleRect, to: image) }
        view.insertText("日本", replacementRange: notFound)
        XCTAssertEqual(view.document.text, "ab日本ef\nghi")
    }

    // MARK: - 14 マクロの取り消し単位

    func testMacroCommandsAreSeparateUndoUnits() throws {
        let (_, view) = try makeDocument("base")
        view.setCaret(pos(0, 4))
        XCTAssertTrue(runJS(view, "Editor.InsText('1'); Editor.InsText('2'); Editor.Char(51);"))
        XCTAssertEqual(view.document.text, "base123")
        view.undo(nil)
        XCTAssertEqual(view.document.text, "base12")
        view.undo(nil)
        XCTAssertEqual(view.document.text, "base1")
        view.redo(nil)
        XCTAssertEqual(view.document.text, "base12")
        XCTAssertEqual(view.caret.column, 6, "やり直しの後のカーソルは最後の操作の後（原版 Command_REDO）")
        XCTAssertEqual(view.document.editDepth, 0)
    }

    func testUndoBufferFunctions() throws {
        let (_, view) = try makeDocument("base")
        view.setCaret(pos(0, 4))
        XCTAssertTrue(runJS(view, """
            Editor.AddRefUndoBuffer();
            Editor.InsText("1"); Editor.InsText("2");
            Editor.AppendUndoBufferCursor();
            Editor.SetUndoBuffer();
            Editor.InsText("3");
            Editor.CommitUndoBuffer();
            Editor.InsText("4");
            """))
        XCTAssertEqual(view.document.text, "base1234")
        view.undo(nil)
        XCTAssertEqual(view.document.text, "base123")
        XCTAssertEqual(view.caret.column, 7)
        view.undo(nil)
        XCTAssertEqual(view.document.text, "base12")
        view.undo(nil)
        XCTAssertEqual(view.document.text, "base", "AddRefUndoBuffer〜SetUndoBuffer は一つ")
        XCTAssertEqual(view.caret.column, 4)
        view.redo(nil)
        XCTAssertEqual(view.document.text, "base12")
        XCTAssertEqual(view.caret.column, 6)
    }

    func testOpenUndoBufferIsClosedAtMacroEnd() throws {
        let (_, view) = try makeDocument("x")
        view.setCaret(pos(0, 1))
        // AddRefUndoBuffer を閉じずに終わる：マクロの最後に閉じる（原版 CMacroBeforeAfter::ExecKeyMacroAfter）
        XCTAssertTrue(runJS(view, "Editor.AddRefUndoBuffer(); Editor.AddRefUndoBuffer(); Editor.InsText('a'); Editor.InsText('b');"))
        XCTAssertEqual(view.document.editDepth, 0)
        XCTAssertTrue(view.document.canUndo)
        view.undo(nil)
        XCTAssertEqual(view.document.text, "x", "開いたまとまりは一つ")
        // マクロの中の Undo は開いているまとまりを閉じてから（IsPossibleUndo のサンプル）
        XCTAssertTrue(runJS(view, "Editor.AddRefUndoBuffer(); Editor.InsText('c'); Editor.Undo(); Editor.InsText('d'); Editor.SetUndoBuffer();"))
        XCTAssertEqual(view.document.text, "xd")
        XCTAssertEqual(view.document.editDepth, 0)
        // キーマクロも命令ごと
        let parsed = MacroCore.parseKeyMacro("InsText('P');\r\nInsText('Q');")
        XCTAssertEqual(parsed.result, .success)
        view.runKeyMacro(parsed.calls)
        XCTAssertEqual(view.document.text, "xdPQ")
        view.undo(nil)
        XCTAssertEqual(view.document.text, "xdP")
    }

    // MARK: - 15・16・17

    func testChgmodEOLExtendedWithoutSetting() throws {
        let (_, view) = try makeDocument("a\r\nb")
        XCTAssertEqual(EditorCore.commonSetting(section: "Common", key: "bEnableExtEol"), "0", "NEL・LS・PS は無効のまま")
        for (arg, eol, code) in [(5, EditorEol.nel, 3), (6, .lineSeparator, 4), (7, .paragraphSeparator, 5)] {
            XCTAssertTrue(runJS(view, "Editor.ChgmodEOL(\(arg));"))
            XCTAssertEqual(view.document.newLineEol, eol)
            XCTAssertEqual(function(view, MacroHost.Code.getLineCode), .int(code))
        }
        XCTAssertTrue(runJS(view, "Editor.ChgmodEOL(0); Editor.ChgmodEOL(9); Editor.ChgmodEOL(2);"))
        XCTAssertEqual(view.document.newLineEol, .paragraphSeparator, "0・2・9 は前のまま")
        view.setCaret(pos(0, 1))
        XCTAssertTrue(runJS(view, "Editor.ChgmodEOL(5); Editor.Char(13);"))
        XCTAssertEqual(view.document.text, "a\u{85}\r\nb")
    }

    func testInsBoxText() throws {
        let (_, view) = try makeDocument("abcdef\r\nghijkl\r\nmn\r\nopqrstu")
        view.setCaret(pos(0, 2))
        XCTAssertTrue(runJS(view, "Editor.InsBoxText('XX\\r\\nYY\\r\\nZZZ\\r\\n');"))
        XCTAssertEqual(view.document.text, "abXXcdef\r\nghYYijkl\r\nmnZZZ\r\nopqrstu")
        XCTAssertEqual(view.caret.line, 0)
        XCTAssertEqual(view.caret.column, 2, "カーソルは挿入の前の位置（原版 Command_PASTEBOX）")
        // 行が足りなければ足し、短い行は空白で埋める
        view.setCaret(pos(2, 3))
        XCTAssertTrue(runJS(view, "Editor.InsBoxText('1\\r\\n2\\r\\n3\\r\\n');"))
        XCTAssertEqual(view.document.text, "abXXcdef\r\nghYYijkl\r\nmnZ1ZZ\r\nopq2rstu\r\n   3\r\n")
        view.undo(nil)
        XCTAssertEqual(view.document.text, "abXXcdef\r\nghYYijkl\r\nmnZZZ\r\nopqrstu", "一回の取り消しで戻る")
    }

    func testUnindentSelectionEndsAfterLastLine() throws {
        let (_, view) = try makeDocument("\t\tab\r\n    cd\r\n  \tef\r\ngh")
        XCTAssertTrue(runJS(view, "Editor.SelectAll(); Editor.UnindentTab();"))
        XCTAssertEqual(view.document.text, "\tab\r\ncd\r\n\tef\r\ngh")
        XCTAssertEqual(function(view, MacroHost.Code.getSelLineFrom), .int(1))
        XCTAssertEqual(function(view, MacroHost.Code.getSelColumnFrom), .int(1))
        XCTAssertEqual(function(view, MacroHost.Code.getSelLineTo), .int(5), "最後の行の次の行（原版 1:1〜5:1）")
        XCTAssertEqual(function(view, MacroHost.Code.getSelColumnTo), .int(1))
        XCTAssertEqual(view.caret.line, 3, "カーソルは文書の終わり")
        XCTAssertEqual(view.caret.column, 2)
        // もう一度：同じ行が対象
        XCTAssertTrue(runJS(view, "Editor.UnindentTab();"))
        XCTAssertEqual(view.document.text, "ab\r\ncd\r\nef\r\ngh")
        XCTAssertEqual(function(view, MacroHost.Code.getSelLineTo), .int(5))
        // カーソルを動かすと普通の選択に戻る
        view.setCaret(pos(0, 1))
        view.setSelection(from: pos(0, 0), to: pos(1, 1))
        XCTAssertEqual(function(view, MacroHost.Code.getSelLineTo), .int(2))
        // 途中の行で終わる選択は文書の中
        XCTAssertTrue(runJS(view, "Editor.IndentTab();"))
        XCTAssertEqual(function(view, MacroHost.Code.getSelLineTo), .int(3))
        XCTAssertEqual(function(view, MacroHost.Code.getSelColumnTo), .int(1))
    }

    // MARK: - 18・19 宏 FileOpen

    private func write(_ name: String, _ data: Data) throws -> URL {
        let url = directory.appendingPathComponent(name)
        try data.write(to: url)
        return url
    }

    private func js(_ s: String) -> String {
        s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "'", with: "\\'")
    }

    func testMacroFileOpenLoadsIntoUntitledWindow() throws {
        let a = try write("a.txt", Data("first line\r\nsecond\r\n".utf8))
        let b = try write("b.txt", Data("other\r\n".utf8))
        var opened: [(String, Int)] = []
        MacroHost.openFile = { path, charset, _, _ in opened.append((path, charset)) }
        let (document, view) = try makeDocument()
        XCTAssertTrue(document.isAcceptLoad)
        XCTAssertTrue(runJS(view, """
            Editor.FileOpen('\(js(a.path))');
            var s = Editor.GetLineStr(2) + '|' + Editor.GetFilename();
            Editor.FileClose();
            Editor.FileOpen('\(js(b.path))');
            Editor.GoFileEnd();
            Editor.InsText(s);
            """))
        XCTAssertTrue(opened.isEmpty, "新しい窓口には開かない")
        XCTAssertEqual(document.fileURL?.lastPathComponent, "b.txt", "同じ窓口に読み、マクロはその文書で続く")
        XCTAssertEqual(view.document.text, "other\r\nsecond\r\n|" + a.path, "開いたときのパス（/private を付けない。差異表 51）")
        XCTAssertTrue(errors.isEmpty, "\(errors)")
        // 変更されている（無題でない）窓口からは新しい窓口（原版 IsAcceptLoad）
        XCTAssertFalse(document.isAcceptLoad)
        XCTAssertTrue(runJS(view, "Editor.FileOpen('\(js(a.path))', 4);"))
        XCTAssertEqual(opened.map(\.0), [a.path])
        XCTAssertEqual(opened.map(\.1), [4])
    }

    func testMacroFileOpenAsksPreviousEncoding() throws {
        let sjis = try XCTUnwrap("日本語のテキストです。ひらがな、カタカナ、漢字。\r\n".data(using: .shiftJIS))
        let url = try write("sjis.txt", sjis)
        var asked: [(EditorEncoding, EditorEncoding)] = []
        var answer = true
        SakuraDocument.askUsePreviousEncoding = { _, current, previous in
            asked.append((current, previous))
            return answer
        }
        let (document, view) = try makeDocument()
        let path = js(url.path)
        // 自動判別で開いて（SJIS、履歴に残る）、閉じて、UTF-8 を指定して開く → 問い合わせ、「はい」なら前回の SJIS
        try recordingDialogs {
            XCTAssertTrue(runJS(view, "Editor.FileOpen('\(path)'); Editor.FileClose(); Editor.FileOpen('\(path)', 4);"))
        }
        XCTAssertEqual(asked.count, 1)
        XCTAssertEqual(asked.first?.0, ECEncodingUTF8)
        XCTAssertEqual(asked.first?.1, ECEncodingSJIS)
        XCTAssertEqual(function(view, MacroHost.Code.getCharCode), .int(Int(ECEncodingSJIS)))
        XCTAssertTrue(view.document.text.hasPrefix("日本語"))
        // 「いいえ」なら指定の文字コード
        answer = false
        recordingDialogs {	// UTF-8 で読むと「ロード時の変換により失われました」
            XCTAssertTrue(runJS(view, "Editor.FileClose(); Editor.FileOpen('\(path)', 4);"))
        }
        XCTAssertEqual(asked.count, 2)
        XCTAssertEqual(function(view, MacroHost.Code.getCharCode), .int(Int(ECEncodingUTF8)))
        XCTAssertEqual(document.fileURL?.lastPathComponent, "sjis.txt")
        // 同じ文字コードなら問い合わせない
        recordingDialogs {
            XCTAssertTrue(runJS(view, "Editor.FileClose(); Editor.FileOpen('\(path)', 4);"))
        }
        XCTAssertEqual(asked.count, 2)
    }

    // MARK: - 20・21 保存の確認

    func testLossySaveAsksOnlyOnce() throws {
        let url = try write("emoji.txt", Data("abc 😀 def\r\n".utf8))
        let (_, view) = try makeDocument()
        let out = directory.appendingPathComponent("emoji-sjis.txt")
        try recordingDialogs {
            XCTAssertTrue(runJS(view, "Editor.FileOpen('\(js(url.path))'); Editor.FileSaveAs('\(js(out.path))', 0, 0);"))
        }
        XCTAssertEqual(dialogs.filter { $0.contains("一部の文字情報が失われます") }.count, 1, "保存の前に一度だけ：\(dialogs)")
        XCTAssertFalse(dialogs.contains { $0.contains("セーブ時の変換") }, "保存の後には出さない：\(dialogs)")
        let bytes = try Data(contentsOf: out)
        XCTAssertTrue(bytes.starts(with: Data("abc ".utf8)) && !bytes.contains(0xF0), "SJIS で保存した")
    }

    func testOverwriteAfterLoadingInSameWindowDoesNotSayMoved() throws {
        // シンボリックリンクのフォルダーを通るパス（CI の一時フォルダー /var/folders… は /private/var/folders… へのリンク）
        let real = directory.appendingPathComponent("real")
        try FileManager.default.createDirectory(at: real, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: directory.appendingPathComponent("link"), withDestinationURL: real)
        let url = directory.appendingPathComponent("link/noeol.txt")
        try Data("abc".utf8).write(to: url)
        XCTAssertNotEqual(url.path, SakuraDocument.realFileURL(url).path, "シンボリックリンクを通るパスで確かめる")
        let (document, view) = try makeDocument()
        var done = false
        try recordingDialogs {
            XCTAssertTrue(runJS(view, "Editor.FileOpen('\(js(url.path))'); Editor.GoFileEnd(); Editor.InsText('+');"))
            XCTAssertEqual(document.fileURL?.path, SakuraDocument.realFileURL(url).path)
            XCTAssertTrue(document.fileURL?.path.hasPrefix("/private/") == true || !url.path.hasPrefix("/var/"), "/private を外さない")
            document.save(withDelegate: nil, didSave: nil, contextInfo: nil)
            let deadline = Date().addingTimeInterval(5)
            while Date() < deadline && !done {
                RunLoop.main.run(until: Date().addingTimeInterval(0.1))
                done = (try? String(contentsOf: url, encoding: .utf8)) == "abc+"
            }
        }
        XCTAssertTrue(done, "上書き保存された")
        XCTAssertTrue(dialogs.isEmpty, "確認を出さない：\(dialogs)")
        XCTAssertFalse(document.isDocumentEdited)
        // 閉じて開く と同じ道（replace(with:)）でも
        let other = directory.appendingPathComponent("link/other.txt")
        try Data("x".utf8).write(to: other)
        document.replace(with: other)
        XCTAssertEqual(view.document.text, "x")
        view.insertText("y", replacementRange: notFound)
        dialogs = []
        done = false
        recordingDialogs {
            document.save(withDelegate: nil, didSave: nil, contextInfo: nil)
            let deadline = Date().addingTimeInterval(5)
            while Date() < deadline && !done {
                RunLoop.main.run(until: Date().addingTimeInterval(0.1))
                done = (try? String(contentsOf: other, encoding: .utf8)) == "yx"
            }
        }
        XCTAssertTrue(done)
        XCTAssertTrue(dialogs.isEmpty, "\(dialogs)")
    }
}
