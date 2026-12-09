// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge
import XCTest

/// 第 101 步：第 100 步の差異表（macos/docs/phase5-step100.md）の要修の項目のテスト。
/// 挿入モードの入力法の確定（原版 F_INSTEXT_W）、サロゲートの半分ずつの入力、行末より右の改行の上書き、制御文字の幅、矩形入力の取り消し
final class Step101Tests: XCTestCase {
    private var workDir: URL!
    private var documents: [SakuraDocument] = []
    private var savedSettings: [(section: String, key: String, value: String)] = []

    override func setUpWithError() throws {
        _ = TestCore.home
        _ = NSApplication.shared
        workDir = TestCore.home.appendingPathComponent("step101-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: workDir, withIntermediateDirectories: true)
        EditorTextView.messageHandler = { _ in }
    }

    override func tearDown() {
        for document in documents {
            for controller in document.windowControllers {
                controller.window?.orderOut(nil)
                document.removeWindowController(controller)
            }
        }
        documents = []
        for saved in savedSettings.reversed() {
            _ = EditorCore.setCommonSetting(saved.value, section: saved.section, key: saved.key)
        }
        savedSettings = []
        EditorTextView.messageHandler = nil
        if let workDir, let files = try? FileManager.default.contentsOfDirectory(atPath: workDir.path) {
            for file in files {
                try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: workDir.appendingPathComponent(file).path)
            }
        }
        try? FileManager.default.removeItem(at: workDir)
    }

    /// 設定を変える（テストの後で元に戻す）
    private func set(_ value: String, section: String = "Common", key: String) {
        savedSettings.append((section, key, EditorCore.commonSetting(section: section, key: key) ?? "0"))
        _ = EditorCore.setCommonSetting(value, section: section, key: key)
    }

    private func write(_ name: String, _ text: String) throws -> URL {
        let url = workDir.appendingPathComponent(name)
        try Data(text.utf8).write(to: url)
        return url
    }

    private func open(_ url: URL) throws -> (SakuraDocument, EditorTextView) {
        let document = try SakuraDocument(contentsOf: url, ofType: "public.plain-text")
        document.makeWindowControllers()
        documents.append(document)
        let view = try XCTUnwrap(document.windowControllers.first as? EditorWindowController).textView
        return (document, view)
    }

    private func type(_ view: EditorTextView, _ text: String) {
        view.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
    }

    private func pos(_ line: Int, _ column: Int) -> EditorPosition { EditorPosition(line: line, column: column) }

    private let F = "int f() {\n"
    private let notFound = NSRange(location: NSNotFound, length: 0)

    /// 入力法で未確定文字を出してから確定する
    private func commit(_ view: EditorTextView, _ text: String) {
        view.setMarkedText(text, selectedRange: NSRange(location: text.utf16.count, length: 0), replacementRange: notFound)
        XCTAssertTrue(view.hasMarkedText())
        view.insertText(text, replacementRange: notFound)
        XCTAssertFalse(view.hasMarkedText())
    }

    private func run(_ view: EditorTextView, _ source: String) {
        let r = MacroCore.parseKeyMacro(source)
        XCTAssertEqual(.success, r.result, r.errorMessage)
        view.runKeyMacro(r.calls)
    }

    private func str(_ p: EditorPosition) -> String { "\(p.line):\(p.column)" }

    // MARK: - 差異表 1：挿入モードの入力法の確定はスマートインデントしない

    func testInsertModeIMECommitDoesNotSmartIndent() throws {
        let (_, view) = try open(write("i1.cpp", F + "\tif (a) {\n\t\tb;\n\t\t"))
        view.setCaret(pos(3, 2))
        commit(view, "}")
        XCTAssertEqual(F + "\tif (a) {\n\t\tb;\n\t\t}", view.document.text, "原版 Command_INSTEXT：インデントは変えない")
        view.undo(nil)
        XCTAssertEqual(F + "\tif (a) {\n\t\tb;\n\t\t", view.document.text)
    }

    func testTypedCloseBraceStillSmartIndents() throws {
        let (_, view) = try open(write("i2.cpp", F + "\tif (a) {\n\t\tb;\n\t\t"))
        view.setCaret(pos(3, 2))
        type(view, "}")
        XCTAssertEqual(F + "\tif (a) {\n\t\tb;\n\t}", view.document.text, "未確定文字のない入力（原版 WM_CHAR → Command_WCHAR）はスマートインデント")
    }

    func testOverwriteModeIMECommitStillSmartIndents() throws {
        let (_, view) = try open(write("i3.cpp", F + "\t\t\tx"))
        view.document.insertMode = false
        defer { view.document.insertMode = true }
        view.setCaret(pos(1, 3))
        commit(view, "}")
        XCTAssertEqual(F + "}", view.document.text, "上書きモードの確定は一字ずつ WM_IME_CHAR → Command_WCHAR でスマートインデント")
    }

    func testInsertModeIMECommitBeyondLineEndDoesNotSmartIndent() throws {
        set("1", key: "bIsFreeCursorMode")
        let (_, view) = try open(write("i4.cpp", F + "\t"))
        view.setCaret(pos(1, 1))
        for _ in 0..<4 { view.moveRight(nil) }
        XCTAssertNotNil(view.caretLayoutOverride)
        commit(view, "}")
        XCTAssertEqual(F + "\t    }", view.document.text, "空白で埋めて入れるだけ")
    }

    // MARK: - 差異表 2：キーマクロは確定 1 回で InsText 1 つ

    private var recorded: [String] {
        KeyMacroRecorder.shared.calls.map { call in
            let name = MacroCore.function(code: call.code)?.name ?? "?"
            return name + "(" + call.args.map { $0.isString ? "'\($0.text)'" : $0.text }.joined(separator: ", ") + ")"
        }
    }

    func testKeyMacroRecordsIMECommitAsInsText() throws {
        let (_, view) = try open(write("k1.txt", "abc"))
        view.setCaret(pos(0, 3))
        view.recKeyMacro(nil)
        defer { if KeyMacroRecorder.shared.isRecording { KeyMacroRecorder.shared.stop() } }
        XCTAssertTrue(KeyMacroRecorder.shared.isRecording)
        commit(view, "あい")
        type(view, "x")
        view.document.insertMode = false
        commit(view, "う")
        view.document.insertMode = true
        view.recKeyMacro(nil)
        XCTAssertEqual(["InsText('あい')", "Char(120)", "CharIme(12358)"], recorded)
        XCTAssertEqual("abcあいxう", view.document.text)
    }

    // MARK: - 差異表 3：サロゲートペアを半分ずつ

    func testMacroSurrogateHalvesCombine() throws {
        let (_, view) = try open(write("s1.txt", "abcdef"))
        view.setCaret(pos(0, 2))
        run(view, "Char(55357);\r\nChar(56832);")
        XCTAssertEqual("ab😀cdef", view.document.text)
        XCTAssertEqual("0:4", str(view.caret))
        view.undo(nil)
        XCTAssertEqual("ab😀cdef", view.document.text, "原版と同じく取り消し 2 歩。1 歩目は後半の分（文字は残る）")
        XCTAssertEqual("0:4", str(view.caret))
        view.undo(nil)
        XCTAssertEqual("abcdef", view.document.text)
        XCTAssertEqual("0:2", str(view.caret))
    }

    func testMacroSurrogateHalvesCombineWithCharIme() throws {
        let (_, view) = try open(write("s2.txt", "abcdef"))
        view.setCaret(pos(0, 2))
        run(view, "CharIme(55357);\r\nCharIme(56832);")
        XCTAssertEqual("ab😀cdef", view.document.text)
    }

    func testMacroSurrogateHalvesOverwrite() throws {
        let (_, view) = try open(write("s3.txt", "abcdef"))
        view.document.insertMode = false
        defer { view.document.insertMode = true }
        view.setCaret(pos(0, 1))
        run(view, "CharIme(55357);\r\nCharIme(56832);")
        XCTAssertEqual("a😀def", view.document.text, "前半が b、後半が c を上書き")
        XCTAssertEqual("0:3", str(view.caret))
        view.undo(nil)
        XCTAssertEqual("a😀cdef", view.document.text, "1 歩目の取り消しは後半が上書きした c だけ戻る")
        XCTAssertEqual("0:3", str(view.caret))
        view.undo(nil)
        XCTAssertEqual("abcdef", view.document.text)
    }

    func testMacroLoneSurrogateIsReplacementCharacter() throws {
        let (_, view) = try open(write("s4.txt", "abcdef"))
        view.setCaret(pos(0, 2))
        run(view, "Char(55357);\r\nChar(120);\r\nChar(56832);")
        XCTAssertEqual("ab\u{FFFD}x\u{FFFD}cdef", view.document.text, "前半と後半の間に別の字：どちらも U+FFFD")
    }

    // MARK: - 差異表 4：「改行は上書きしない」が切なら行末より右の上書きで改行も上書き

    func testOverwriteBeyondLineEndOverwritesNewline() throws {
        set("1", key: "bIsFreeCursorMode")
        set("0", key: "bNotOverWriteCRLF")
        let (_, view) = try open(write("e1.txt", "abcdef\nあいうえ\n"))
        view.document.insertMode = false
        defer { view.document.insertMode = true }
        view.setCaret(pos(0, 6))
        for _ in 0..<3 { view.moveRight(nil) }
        XCTAssertNotNil(view.caretLayoutOverride)
        type(view, "x")
        XCTAssertEqual("abcdef   xあいうえ\n", view.document.text, "空白で埋めて x を入れ、改行を上書きして次の行がつながる")
        XCTAssertEqual("0:10", str(view.caret))
        view.undo(nil)
        XCTAssertEqual("abcdef\nあいうえ\n", view.document.text, "取り消しは 1 回")
    }

    func testOverwriteBeyondLineEndIMECommitOverwritesFollowingCharacters() throws {
        set("1", key: "bIsFreeCursorMode")
        set("0", key: "bNotOverWriteCRLF")
        let (_, view) = try open(write("e2.txt", "abcdef\nあいうえ\n"))
        view.document.insertMode = false
        defer { view.document.insertMode = true }
        view.setCaret(pos(0, 6))
        for _ in 0..<3 { view.moveRight(nil) }
        commit(view, "かき")
        XCTAssertEqual("abcdef   かきいうえ\n", view.document.text,
                       "1 字目で改行を上書き、2 字目はつながった あ を上書き（原版 WM_IME_CHAR を一字ずつ）")
    }

    func testOverwriteBeyondLineEndKeepsNewlineByDefault() throws {
        set("1", key: "bIsFreeCursorMode")
        set("1", key: "bNotOverWriteCRLF")
        let (_, view) = try open(write("e3.txt", "abcdef\nあいうえ\n"))
        view.document.insertMode = false
        defer { view.document.insertMode = true }
        view.setCaret(pos(0, 6))
        for _ in 0..<3 { view.moveRight(nil) }
        type(view, "x")
        XCTAssertEqual("abcdef   x\nあいうえ\n", view.document.text)
    }

    // MARK: - 差異表 6：制御文字の幅

    func testControlCharacterWidth() throws {
        let (_, view) = try open(write("c1.txt", "a\u{0001}b\u{0002}c"))
        let xs = view.row(0).xs
        XCTAssertEqual(6, xs.count)
        let w = view.charWidth
        XCTAssertEqual(xs[2] - xs[1], (w * 13 / 7).rounded(), accuracy: 0.01, "U+0001 は原版の 13 px（半角 7 px の 13/7）")
        XCTAssertEqual(xs[4] - xs[3], w, accuracy: 0.01, "U+0002 は半角")
    }

    // MARK: - 差異表 7：矩形入力で選択範囲を削除：幅 0 の矩形の入力を取り消すとキャレットは命令の前

    func testBoxDeleteZeroWidthUndoCaret() throws {
        set("1", key: "bOverWriteBoxDelete")
        let (_, view) = try open(write("x1.txt", "abcdef\nあいうえ\n\tx\ny"))
        // 1 行目の 3 桁目から 3 行目の 3 桁目（TAB の途中）まで、幅 0 の矩形（第 100 步 ovr.charBoxZero と同じ）
        let u = view.layoutUnit
        run(view, "MoveCursorLayout(1, \(1 + 2 * u), 0);\r\nBeginBoxSelect(0);\r\nMoveCursorLayout(3, \(1 + 2 * u), 2);")
        view.document.insertMode = false
        defer { view.document.insertMode = true }
        XCTAssertNotNil(view.boxRange)
        let before = view.caret
        type(view, "x")
        XCTAssertEqual("abxcdef\nあxいうえ\nx\tx\ny", view.document.text)
        view.undo(nil)
        XCTAssertEqual("abcdef\nあいうえ\n\tx\ny", view.document.text)
        XCTAssertEqual(str(before), str(view.caret), "原版 DeleteData の矩形：先に CMoveCaretOpe（命令の前のキャレット）")
    }
}
