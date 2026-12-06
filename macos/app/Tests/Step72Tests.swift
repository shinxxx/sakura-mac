// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge
import XCTest

/// 第 72 步：第 71 步の差異表（macos/docs/phase5-step71.md）の要修の項目のテスト（App の部分）。
/// 核心库の部分は core/tests/test-mac-step72.cpp。
final class Step72Tests: XCTestCase {
    private var workDir: URL!
    private var documents: [SakuraDocument] = []
    private var savedSettings: [(section: String, key: String, value: String)] = []

    override func setUpWithError() throws {
        _ = TestCore.home
        _ = NSApplication.shared
        workDir = TestCore.home.appendingPathComponent("step72-\(UUID().uuidString)")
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

    // MARK: - 差異表 8：ファイル読み込み時にインデントスタイルを検出する

    func testDetectSpaceIndentOnOpen() throws {
        let (_, view) = try open(write("space.txt", "a\n  b\n    c\n  d\n"))
        XCTAssertTrue(view.document.insertSpace, "空白でインデントしたファイルはスペースの挿入")
        XCTAssertEqual(2, view.document.tabWidth, "TAB 幅はインデント幅に一時設定")
        view.setCaret(pos(0, 1))
        view.insertTab(nil)
        XCTAssertEqual("a \n  b\n    c\n  d\n", view.document.text, "TAB キーで次の TAB 位置（2 桁）まで空白")
    }

    func testDetectTabIndentOnOpen() throws {
        set("1", section: "Types(1)", key: "bInsSpace")	// テキスト：スペースの挿入を ON にしておいても
        let (_, view) = try open(write("tab.txt", "a\n\tb\n\t\tc\n\td\n"))
        XCTAssertFalse(view.document.insertSpace, "TAB でインデントしたファイルはスペースの挿入なし")
    }

    // MARK: - 差異表 9：スマートインデント（C/C++）

    func testSmartIndentCloseBrace() throws {
        let (_, view) = try open(write("a.cpp", "void f()\n{\n\tif (x) {\n\t\tg();\n\t\t"))
        view.setCaret(pos(4, 2))
        type(view, "}")
        XCTAssertEqual("void f()\n{\n\tif (x) {\n\t\tg();\n\t}", view.document.text)
        XCTAssertEqual(4, view.caret.line)
        XCTAssertEqual(2, view.caret.column)
        view.undo(nil)
        XCTAssertEqual("void f()\n{\n\tif (x) {\n\t\tg();\n\t\t", view.document.text, "入力とインデントで取り消しの 1 歩")
    }

    func testSmartIndentNewLineAfterBrace() throws {
        let (_, view) = try open(write("b.cpp", "int f()\n{"))
        view.setCaret(pos(1, 1))
        view.insertNewline(nil)
        XCTAssertEqual("int f()\n{\n\t", view.document.text)
        XCTAssertEqual(2, view.caret.line)
        XCTAssertEqual(1, view.caret.column)
    }

    func testSmartIndentUndoSeparate() throws {
        set("1", section: "Types(2)", key: "bIndentCppUndoSep")	// C/C++：キー入力とインデントを別のアンドゥバッファにする
        let (_, view) = try open(write("c.cpp", "{\n\t\t"))
        XCTAssertTrue(view.document.editSettings.smartIndentUndoSeparate)
        view.setCaret(pos(1, 2))
        type(view, "}")
        XCTAssertEqual("{\n}", view.document.text)
        view.undo(nil)
        XCTAssertEqual("{\n\t\t}", view.document.text, "1 回目の取り消しはインデントだけ")
        view.undo(nil)
        XCTAssertEqual("{\n\t\t", view.document.text)
    }

    func testNoSmartIndentForText() throws {
        let (_, view) = try open(write("d.txt", "{\n\t\t"))
        view.setCaret(pos(1, 2))
        type(view, "}")
        XCTAssertEqual("{\n\t\t}", view.document.text)
    }

    // MARK: - 差異表 12：改行時に末尾の空白を削除

    func testRTrimPrevLineOnNewline() throws {
        set("1", section: "Types(1)", key: "bRTrimPrevLine")
        let (_, view) = try open(write("e.txt", "abc  \t"))
        view.setCaret(pos(0, 6))
        view.insertNewline(nil)
        XCTAssertEqual("abc\n", view.document.text)
        XCTAssertEqual(1, view.caret.line)
        view.undo(nil)
        XCTAssertEqual("abc  \t", view.document.text, "改行と削除で取り消しの 1 歩")
    }

    // MARK: - 差異表 10：上書き禁止検出時は編集禁止にする

    func testUnwritableFileIsNotEditable() throws {
        let url = try write("readonly.txt", "abc")
        try FileManager.default.setAttributes([.posixPermissions: 0o444], ofItemAtPath: url.path)
        set("1", key: "bUneditableIfUnwritable")
        let (document, view) = try open(url)
        XCTAssertTrue(view.document.unwritable)
        XCTAssertFalse(view.isDocumentEditable)
        view.setCaret(pos(0, 3))
        type(view, "x")
        view.insertNewline(nil)
        view.deleteBackward(nil)
        XCTAssertEqual("abc", view.document.text, "書き換えられない")
        XCTAssertTrue(view.isModificationForbidden(30604), "貼り付けは使えない")
        let title = try XCTUnwrap(document.windowControllers.first).windowTitle(forDocumentDisplayName: "readonly.txt")
        XCTAssertTrue(title.contains(EditorCore.resourceString(34879)), "タイトルに「(上書き禁止)」: \(title)")
    }

    func testUnwritableFileEditableWhenSettingOff() throws {
        let url = try write("readonly2.txt", "abc")
        try FileManager.default.setAttributes([.posixPermissions: 0o444], ofItemAtPath: url.path)
        set("0", key: "bUneditableIfUnwritable")
        let (_, view) = try open(url)
        XCTAssertTrue(view.document.unwritable)
        XCTAssertTrue(view.isDocumentEditable)
        view.setCaret(pos(0, 3))
        type(view, "x")
        XCTAssertEqual("abcx", view.document.text)
    }

    func testWritableFileIsEditable() throws {
        set("1", key: "bUneditableIfUnwritable")
        let (_, view) = try open(write("normal.txt", "abc"))
        XCTAssertFalse(view.document.unwritable)
        XCTAssertTrue(view.isDocumentEditable)
    }

    // MARK: - 差異表 1：開き直したときの「ロード時の変換により失われました」

    func testReopenUtf8AsJisReportsLostCharacters() throws {
        let bytes = "ASCII abc\r\n日本語ひらがな\r\n絵文字😀 é ß\r\n"
        let (document, _) = try open(write("utf8-crlf.txt", bytes))
        var reported: [String] = []
        SakuraDocument.lostSomeMessageHook = { _ in reported.append("lost") }
        defer { SakuraDocument.lostSomeMessageHook = nil }
        for (name, encoding) in [("SJIS", ECEncodingSJIS), ("JIS", ECEncodingJIS), ("EUC", ECEncodingEUC), ("UTF8", ECEncodingUTF8)] {
            document.reopen(encoding: encoding, confirm: false)
            reported.append(name)
        }
        // 原版 v2.4.3（compare64 の WindowsCompare64F）：JIS で開き直したときだけ
        XCTAssertEqual(["SJIS", "lost", "JIS", "EUC", "UTF8"], reported)
    }

    // MARK: - 差異表 11：フリーカーソルモード

    func testFreeCursorMovesBeyondLineEnd() throws {
        set("1", key: "bIsFreeCursorMode")
        let (_, view) = try open(write("free.txt", "ab\nlonger line\n"))
        view.setCaret(pos(0, 2))
        view.moveRight(nil)
        XCTAssertNotNil(view.caretLayoutOverride, "行末より右へ動く")
        type(view, "x")
        XCTAssertEqual("ab x\nlonger line\n", view.document.text, "行末より右で入力すると空白で埋める")
    }

    func testNoFreeCursorWrapsToNextLine() throws {
        set("0", key: "bIsFreeCursorMode")
        let (_, view) = try open(write("nofree.txt", "ab\ncd\n"))
        view.setCaret(pos(0, 2))
        view.moveRight(nil)
        XCTAssertNil(view.caretLayoutOverride)
        XCTAssertEqual(1, view.caret.line, "フリーカーソルでなければ次の行の先頭")
        XCTAssertEqual(0, view.caret.column)
    }

    // MARK: - 差異表 13：ウィンドウの位置

    func testWindowPositionConversionRoundTrips() {
        let topLeft = WindowPosMemory.topLeft(x: 120, y: 80)
        let back = WindowPosMemory.windowsPoint(of: topLeft)
        XCTAssertEqual(120, back.x)
        XCTAssertEqual(80, back.y)
    }

    func testWindowPositionSpecifiedIsUsed() {
        let enabled = WindowSizeMemory.isEnabled
        WindowSizeMemory.isEnabled = true
        defer { WindowSizeMemory.isEnabled = enabled }
        set(String(WindowSizeMemory.modeSet), key: "nSaveWindowPos")
        set("200", key: "nWinPosX")
        set("150", key: "nWinPosY")
        XCTAssertEqual(WindowPosMemory.topLeft(x: 200, y: 150), WindowPosMemory.initialTopLeft())
        set(String(WindowSizeMemory.modeDefault), key: "nSaveWindowPos")
        XCTAssertNil(WindowPosMemory.initialTopLeft(), "指定なしは macOS の既定")
    }

    // MARK: - 差異表 14：背景画像の置き方

    func testBackgroundImageOrigins() {
        let area = NSRect(x: 0, y: 0, width: 100, height: 80)
        let size = NSSize(width: 30, height: 20)
        func origins(_ position: Int, repeatX: Bool = false, repeatY: Bool = false) -> [NSPoint] {
            EditorTextView.backgroundImageOrigins(area: area, imageSize: size, position: position, offset: .zero,
                                                  repeatX: repeatX, repeatY: repeatY, scrollX: false, scrollY: false, scroll: .zero)
        }
        XCTAssertEqual([NSPoint(x: 0, y: 0)], origins(0), "左上")
        XCTAssertEqual([NSPoint(x: 70, y: 60)], origins(3), "右下")
        XCTAssertEqual([NSPoint(x: 35, y: 30)], origins(4), "中央")
        XCTAssertEqual(4, origins(0, repeatX: true).count, "横に繰り返す（100 ÷ 30 → 4 枚）")
        XCTAssertEqual(16, origins(0, repeatX: true, repeatY: true).count, "縦横に繰り返す（4 × 4 枚）")
    }

    // MARK: - 差異表 15：起動時の IME

    func testStartupImeTarget() {
        XCTAssertNil(EditorTextView.imeTarget(state: 0, japaneseActive: false), "指定なしは変えない")
        XCTAssertEqual(.ascii, EditorTextView.imeTarget(state: 2, japaneseActive: true), "OFF")
        XCTAssertEqual(.hiragana, EditorTextView.imeTarget(state: 1, japaneseActive: false), "ON")
        XCTAssertEqual(.katakana, EditorTextView.imeTarget(state: 1 | (3 << 2), japaneseActive: false), "ON・カタカナ")
        XCTAssertNil(EditorTextView.imeTarget(state: 2 << 2, japaneseActive: false), "モードだけの指定は英字入力のときは変えない")
        XCTAssertEqual(.hiragana, EditorTextView.imeTarget(state: 2 << 2, japaneseActive: true))
    }

    // MARK: - 差異表 35・27：ファイルのドロップ

    private func chooseDrop(_ choice: EditorTextView.DropFileChoice) {
        EditorTextView.chooseDropFileAction = { _, _ in choice }
    }

    func testDropMenuStrings() {
        let titles = EditorTextView.dropMenuStrings.map { EditorTextView.dropMenuTitle($0.1) }
        XCTAssertEqual(4, titles.count)
        XCTAssertTrue(titles.allSatisfy { !$0.isEmpty && !$0.contains("&") }, "\(titles)")
        XCTAssertTrue(titles[0].contains("パス名"), titles[0])
        XCTAssertTrue(titles[2].contains("開く"), titles[2])
    }

    func testDropPastesPathNames() throws {
        let saved = EditorTextView.chooseDropFileAction
        defer { EditorTextView.chooseDropFileAction = saved }
        chooseDrop(.path)
        let (_, view) = try open(write("target.txt", "hello\n"))
        let a = try write("a.txt", "a"), b = try write("b.txt", "b")
        view.dropFiles([a, b], at: .zero)
        XCTAssertEqual(a.path + "\n" + b.path + "hello\n", view.document.text)
        XCTAssertTrue(view.hasSelection, "貼り付けた文字を選択する")
    }

    func testDropPastesFileNames() throws {
        let saved = EditorTextView.chooseDropFileAction
        defer { EditorTextView.chooseDropFileAction = saved }
        chooseDrop(.fileName)
        let (_, view) = try open(write("target.txt", "hello\n"))
        view.dropFiles([try write("a.txt", "a")], at: .zero)
        XCTAssertEqual("a.txthello\n", view.document.text)
    }

    func testDropCancelDoesNothing() throws {
        let saved = EditorTextView.chooseDropFileAction
        defer { EditorTextView.chooseDropFileAction = saved }
        chooseDrop(.cancel)
        let (_, view) = try open(write("target.txt", "hello\n"))
        view.dropFiles([try write("a.txt", "a")], at: .zero)
        XCTAssertEqual("hello\n", view.document.text)
    }

    func testDropPasteRefusedWhenViewMode() throws {
        let saved = EditorTextView.chooseDropFileAction
        defer { EditorTextView.chooseDropFileAction = saved }
        chooseDrop(.path)
        let (document, view) = try open(write("target.txt", "hello\n"))
        view.document.viewMode = true
        view.dropFiles([try write("a.txt", "a")], at: .zero)
        XCTAssertEqual("hello\n", view.document.text, "ビューモードでは貼り付けない")
    }
}
