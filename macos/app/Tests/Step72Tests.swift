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
        XCTAssertEqual("abc\n", view.document.text.replacingOccurrences(of: "\r\n", with: "\n"), "改行コードは既定（CRLF のことがある）")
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

    // MARK: - 差異表 3・4：ウィンドウ一覧の「*」、無題の通し番号

    func testWindowListLabelShowsModifiedMark() throws {
        let (document, view) = try open(write("modified.txt", "abc\n"))
        _ = CommandTable.perform(30250, from: view)	// F_DUPLICATELINE
        XCTAssertTrue(view.document.isModified)
        let controller = try XCTUnwrap(document.editorWindowController)
        let label = WindowListMenu.label(controller, index: 0)
        XCTAssertTrue(label.contains("modified.txt *"), label)
    }

    func testUntitledNumberInTitleAndWindowList() throws {
        let document = SakuraDocument()
        document.makeWindowControllers()
        documents.append(document)
        let number = EditorTextView.untitledNumber(for: document.editor)
        XCTAssertEqual("(無題)\(number)", document.displayName)
        let controller = try XCTUnwrap(document.editorWindowController)
        XCTAssertTrue(WindowListMenu.label(controller, index: 0).contains("(無題)\(number)"), WindowListMenu.label(controller, index: 0))
        let other = SakuraDocument()
        other.makeWindowControllers()
        documents.append(other)
        XCTAssertNotEqual(document.displayName, other.displayName, "無題ごとに違う番号")
    }

    // MARK: - 差異表 19：キーリピート時の移動数

    func testKeyRepeatMovesSeveralCharacters() throws {
        set("3", key: "nRepeatedMoveCaretNum")
        set("4", key: "nRepeatedScrollLineNum")
        let (_, view) = try open(write("repeat.txt", "abcdefgh\n" + String(repeating: "12345678\n", count: 6)))
        view.setCaret(pos(0, 0))
        EditorTextView.keyRepeatOverride = true
        defer { EditorTextView.keyRepeatOverride = nil }
        view.moveRight(nil)
        XCTAssertEqual(3, view.caret.column, "キーリピート中は nRepeatedMoveCaretNum 文字")
        view.moveDown(nil)
        XCTAssertEqual(4, view.caret.line, "キーリピート中は nRepeatedScrollLineNum 行")
        EditorTextView.keyRepeatOverride = false
        view.moveRight(nil)
        XCTAssertEqual(4, view.caret.line)
        XCTAssertEqual(4, view.caret.column, "キーリピートでないときは 1 文字")
    }

    // MARK: - 差異表 16：カーソル形状

    func testDosCaretShape() throws {
        let (_, view) = try open(write("caret.txt", "abc\n"))
        view.setCaret(pos(0, 1))
        set("0", key: "nCaretType")
        XCTAssertEqual(view.caretRect, view.caretDrawRect, "Windows 風")
        set("1", key: "nCaretType")
        view.document.insertMode = true
        let insert = view.caretDrawRect
        XCTAssertEqual(view.caretCharWidth, insert.width, accuracy: 0.01, "MS-DOS 風は一字の幅")
        XCTAssertEqual(floor(view.caretRect.height / 2), insert.height, accuracy: 0.01, "挿入モードは高さ半分")
        XCTAssertEqual(view.caretRect.maxY, insert.maxY, accuracy: 0.01, "下寄せ")
        view.document.insertMode = false
        XCTAssertEqual(view.caretRect.height, view.caretDrawRect.height, accuracy: 0.01, "上書きモードは高さ全部")
        view.document.insertMode = true
    }

    // MARK: - 差異表 17：クリックでのアクティブ化

    func testActivationClickMovesCaretByDefault() throws {
        let (_, view) = try open(write("activate.txt", "abc\n"))
        set("0", key: "NoCaretMoveByActivation")
        XCTAssertTrue(view.acceptsFirstMouse(for: nil))
        set("1", key: "NoCaretMoveByActivation")
        XCTAssertFalse(view.acceptsFirstMouse(for: nil))
    }

    // MARK: - 差異表 18：キー＋ホイール

    func testWheelScrollModes() {
        XCTAssertTrue(EditorTextView.isSpecialScrollMode(17, flags: .control, buttons: 0))
        XCTAssertFalse(EditorTextView.isSpecialScrollMode(17, flags: .shift, buttons: 0))
        XCTAssertTrue(EditorTextView.isSpecialScrollMode(16, flags: .shift, buttons: 0))
        XCTAssertTrue(EditorTextView.isSpecialScrollMode(2, flags: [], buttons: 1 << 2), "中ボタン")
        XCTAssertFalse(EditorTextView.isSpecialScrollMode(0, flags: [.shift, .control], buttons: 0xFF), "組み合わせなし")
        set("17", key: "nPageScrollByWheel")
        set("16", key: "nHorizontalScrollByWheel")
        XCTAssertEqual(.page, EditorTextView.wheelScrollMode(flags: .control, buttons: 0))
        XCTAssertEqual(.horizontal, EditorTextView.wheelScrollMode(flags: .shift, buttons: 0))
        XCTAssertEqual(.horizontalPage, EditorTextView.wheelScrollMode(flags: [.shift, .control], buttons: 0))
        XCTAssertEqual(.normal, EditorTextView.wheelScrollMode(flags: [], buttons: 0))
    }

    // MARK: - 差異表 20・21：水平スクロールバー、行番号とテキストの隙間

    func testHorizontalScrollerAndLineNumberSpace() throws {
        let (_, view) = try open(write("bars.txt", "abc\n"))
        set("0", key: "bScrollBarHorz")
        set("6", key: "nLineNumberRightSpace")
        NotificationCenter.default.post(name: EditorTextView.commonSettingsDidChangeNotification, object: nil)
        XCTAssertEqual(false, view.enclosingScrollView?.hasHorizontalScroller)
        XCTAssertEqual(6, view.lineNumberRightSpace, accuracy: 0.01)
        XCTAssertEqual(view.gutterWidth + 6, view.textOriginX, accuracy: 0.01)
        set("1", key: "bScrollBarHorz")
        NotificationCenter.default.post(name: EditorTextView.commonSettingsDidChangeNotification, object: nil)
        XCTAssertEqual(true, view.enclosingScrollView?.hasHorizontalScroller)
    }

    // MARK: - 差異表 22：文字のドラッグ＆ドロップ

    func testTextDragSettings() {
        set("1", key: "bUseOLE_DragDrop")
        set("1", key: "bUseOLE_DropSource")
        XCTAssertTrue(EditorTextView.usesTextDragSource)
        set("0", key: "bUseOLE_DropSource")
        XCTAssertTrue(EditorTextView.usesTextDragDrop)
        XCTAssertFalse(EditorTextView.usesTextDragSource, "ドロップ元にしない")
        set("1", key: "bUseOLE_DropSource")
        set("0", key: "bUseOLE_DragDrop")
        XCTAssertFalse(EditorTextView.usesTextDragDrop)
        XCTAssertFalse(EditorTextView.usesTextDragSource)
    }

    func testDropPositionAfterRemovingSelection() {
        let range = EditorRange(from: pos(1, 2), to: pos(3, 4))
        XCTAssertEqual(0, EditorTextView.shifted(pos(0, 5), removing: range).line, "前はそのまま")
        let sameLine = EditorTextView.shifted(pos(3, 7), removing: range)
        XCTAssertEqual(1, sameLine.line)
        XCTAssertEqual(5, sameLine.column, "選択の終わりの行は選択の始まりの桁＋残り")
        let later = EditorTextView.shifted(pos(5, 1), removing: range)
        XCTAssertEqual(3, later.line)
        XCTAssertEqual(1, later.column)
    }

    func testInsideSelection() throws {
        let (_, view) = try open(write("inside.txt", "abcdef\n"))
        view.setSelection(from: pos(0, 1), to: pos(0, 4))
        XCTAssertTrue(view.isInsideSelection(pos(0, 2)))
        XCTAssertFalse(view.isInsideSelection(pos(0, 4)))
        XCTAssertFalse(view.isInsideSelection(pos(0, 0)))
    }

    // MARK: - 差異表 23：矩形入力で選択範囲を削除する

    func testOverwriteBoxDelete() throws {
        let (_, view) = try open(write("box.txt", "abcd\nefgh\n"))
        let w = view.document.charWidth
        set("1", key: "bOverWriteBoxDelete")
        view.document.insertMode = false
        defer { view.document.insertMode = true }
        view.setBoxSelection(EditorBoxRange(top: 0, bottom: 1, left: 1 * w, right: 3 * w))
        type(view, "X")
        XCTAssertEqual("aXd\neXh\n", view.document.text, "上書きモードでは矩形の中を消してから入れる")
    }

    func testOverwriteBoxKeepsTextWhenSettingOff() throws {
        let (_, view) = try open(write("box2.txt", "abcd\nefgh\n"))
        let w = view.document.charWidth
        set("0", key: "bOverWriteBoxDelete")
        view.document.insertMode = false
        defer { view.document.insertMode = true }
        view.setBoxSelection(EditorBoxRange(top: 0, bottom: 1, left: 1 * w, right: 3 * w))
        type(view, "X")
        XCTAssertEqual("aXbcd\neXfgh\n", view.document.text)
    }

    // MARK: - 差異表 24：クリックで URL を選択する

    func testClickSelectsURL() throws {
        set("1", key: "bSelectClickedURL")
        let (_, view) = try open(write("url.txt", "see https://example.com/a now\n"))
        view.setCaret(pos(0, 10))
        view.selectionAnchor = view.caret
        view.selectClickedURL()
        let selection = try XCTUnwrap(view.selection)
        XCTAssertEqual(4, selection.from.column)
        XCTAssertEqual(25, selection.to.column)
    }

    func testClickDoesNotSelectURLWhenOff() throws {
        set("0", key: "bSelectClickedURL")
        let (_, view) = try open(write("url2.txt", "see https://example.com/a now\n"))
        view.setCaret(pos(0, 10))
        view.selectionAnchor = view.caret
        view.selectClickedURL()
        XCTAssertNil(view.selection)
    }

    // MARK: - 差異表 25：ファイルダイアログの初期位置

    func testInitialOpenDirectory() throws {
        set("2", key: "eOpenDialogDir")
        set(workDir.path, key: "szOpenDialogSelDir")
        XCTAssertEqual(workDir.standardizedFileURL.path, SakuraDocumentController.initialOpenDirectory(current: nil)?.standardizedFileURL.path)
        set("0", key: "eOpenDialogDir")
        XCTAssertNil(SakuraDocumentController.initialOpenDirectory(current: nil), "カレントは macOS の既定")
        let (document, _) = try open(write("dir.txt", "a"))
        XCTAssertEqual(workDir.standardizedFileURL.resolvingSymlinksInPath().path,
                       SakuraDocumentController.initialOpenDirectory(current: document)?.standardizedFileURL.resolvingSymlinksInPath().path,
                       "ファイルがあればそのフォルダー")
    }

    // MARK: - 差異表 26：大きいファイル・存在しないファイル

    func testLargeFileWarning() throws {
        let url = try write("big.txt", String(repeating: "a", count: 1 << 20))
        var asked: [String] = []
        let saved = SakuraDocument.askOpenLargeFile
        defer { SakuraDocument.askOpenLargeFile = saved }
        SakuraDocument.askOpenLargeFile = { asked.append($0); return false }
        set("1", key: "bAlertIfLargeFile")
        set("1", key: "nAlertFileSize")
        XCTAssertFalse(SakuraDocument.confirmOpenLargeFile(url), "「いいえ」なら開かない")
        XCTAssertEqual(1, asked.count)
        XCTAssertTrue(asked[0].contains("big.txt") && asked[0].contains("1MB"), asked[0])
        set("2", key: "nAlertFileSize")
        XCTAssertTrue(SakuraDocument.confirmOpenLargeFile(url), "閾値より小さい")
        set("0", key: "bAlertIfLargeFile")
        set("1", key: "nAlertFileSize")
        XCTAssertTrue(SakuraDocument.confirmOpenLargeFile(url), "設定が OFF")
        XCTAssertEqual(1, asked.count)
    }

    func testOpenNonexistentFile() throws {
        var shown: [String] = []
        let saved = SakuraDocument.showFileNotExist
        defer { SakuraDocument.showFileNotExist = saved }
        SakuraDocument.showFileNotExist = { shown.append($0) }
        set("1", key: "bAlertIfFileNotExist")
        let url = workDir.appendingPathComponent("new-file.cpp")
        let document = SakuraDocument.openNonexistent(url)
        documents.append(document)
        XCTAssertEqual(url, document.fileURL)
        XCTAssertEqual(1, shown.count)
        XCTAssertTrue(shown[0].contains("new-file.cpp"), shown[0])
        let view = try XCTUnwrap(document.editorWindowController?.textView)
        type(view, "int x;")
        document.save(nil)
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        XCTAssertEqual("int x;", try String(contentsOf: url, encoding: .utf8), "保存するとファイルを作る")
    }

    // MARK: - 差異表 28：外部から開くときは新しいウインドウ

    func testModelNewGroupForNextWindow() {
        let objects = (0..<3).map { _ in NSObject() }
        var model = TabGroupModel()
        model.add(ObjectIdentifier(objects[0]))
        model.newGroupForNextWindow = true
        model.add(ObjectIdentifier(objects[1]))
        XCTAssertNotEqual(model.group(of: ObjectIdentifier(objects[0])), model.group(of: ObjectIdentifier(objects[1])), "新しいグループ")
        model.forcedGroupForNextWindow = model.group(of: ObjectIdentifier(objects[0]))
        model.add(ObjectIdentifier(objects[2]))
        XCTAssertEqual(model.group(of: ObjectIdentifier(objects[0])), model.group(of: ObjectIdentifier(objects[2])), "指定のグループ")
    }

    // MARK: - 差異表 30・31：文書アイコン、ダークモード

    func testDocumentIconSetting() {
        let tab = TabBarView.Tab(id: ObjectIdentifier(self), title: "a", toolTip: "", path: "/tmp/a.txt", useDocumentIcon: false)
        XCTAssertTrue(TabBarView.icon(for: tab) === NSApp.applicationIconImage, "文書アイコンを使わないときは App のアイコン")
        var on = tab
        on.useDocumentIcon = true
        XCTAssertFalse(TabBarView.icon(for: on) === NSApp.applicationIconImage)
    }

    func testDarkModeAppearance() {
        XCTAssertEqual(NSAppearance.Name.darkAqua, DarkModeSetting.appearance(darkMode: true)?.name)
        XCTAssertNil(DarkModeSetting.appearance(darkMode: false), "OFF は macOS の外観に従う")
    }

    // MARK: - 差異表 32：ダイアログの位置・大きさ

    func testDialogRectMemory() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 200), styleMask: [.titled, .resizable], backing: .buffered, defer: true)
        set("0,0,0,0", key: "rcFavoriteDialog")
        XCTAssertNil(DialogRectMemory.rect("rcFavoriteDialog"))
        XCTAssertFalse(DialogRectMemory.restore(window, key: "rcFavoriteDialog"))
        set("100,120,500,420", key: "rcFavoriteDialog")
        XCTAssertTrue(DialogRectMemory.restore(window, key: "rcFavoriteDialog"))
        XCTAssertEqual(400, window.frame.width, accuracy: 0.5)
        XCTAssertEqual(300, window.frame.height, accuracy: 0.5)
        DialogRectMemory.save(window, key: "rcFavoriteDialog")
        let r = DialogRectMemory.rect("rcFavoriteDialog")
        XCTAssertEqual(400, (r?.right ?? 0) - (r?.left ?? 0))
        XCTAssertEqual(300, (r?.bottom ?? 0) - (r?.top ?? 0))
    }

    // MARK: - 差異表 2：マクロの ExpandParameter で使う値だけ求める

    func testExpandParameterComputesOnlyUsedValues() throws {
        let (_, view) = try open(write("expand.txt", "abc\n"))
        let lazy = view.expandParameterView(for: "$f")
        XCTAssertEqual("", lazy.date)
        XCTAssertEqual("", lazy.time)
        let full = view.expandParameterView(for: "$d $t")
        XCTAssertFalse(full.date.isEmpty)
        XCTAssertFalse(full.time.isEmpty)
    }

    func testMacroBatchDefersUpdates() throws {
        let (_, view) = try open(write("batch.txt", "abc\n"))
        var changes = 0
        let previous = view.onChange
        view.onChange = { changes += 1; previous?() }
        view.beginMacroBatch()
        type(view, "x")
        type(view, "y")
        XCTAssertEqual(0, changes, "マクロの実行中はまとめる")
        view.endMacroBatch()
        XCTAssertEqual(1, changes, "終わったら 1 回")
        XCTAssertEqual("xyabc\n", view.document.text)
    }

    // MARK: - 日本語入力のスペース（全角スペース）は入力メソッドに渡す

    private func spaceKey(_ view: EditorTextView, flags: NSEvent.ModifierFlags = []) -> NSEvent {
        NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0,
                         windowNumber: view.window?.windowNumber ?? 0, context: nil, characters: " ",
                         charactersIgnoringModifiers: " ", isARepeat: false, keyCode: 49)!
    }

    func testSpaceGoesToInputMethodWhenActive() throws {
        let (_, view) = try open(write("ime-space.txt", "a\nb\n"))
        defer { EditorTextView.inputMethodActiveOverride = nil }
        EditorTextView.inputMethodActiveOverride = true
        XCTAssertTrue(view.passesKeyToInputMethod(spaceKey(view)))
        XCTAssertFalse(view.passesKeyToInputMethod(spaceKey(view, flags: .command)), "⌘スペースは入力メソッドに渡さない")
        XCTAssertFalse(view.passesKeyToInputMethod(spaceKey(view, flags: .control)), "⌃スペース（F_HOKAN）も")
        XCTAssertTrue(view.passesKeyToInputMethod(spaceKey(view, flags: .shift)), "⇧スペースは入力メソッド（原版も IME が受け取る）")
        view.setSelection(from: pos(0, 0), to: pos(1, 1))
        view.keyDown(with: spaceKey(view))
        XCTAssertEqual(" \n", view.document.text.replacingOccurrences(of: "\r\n", with: "\n"), "入力メソッドの文字で選択範囲を置き換える（字下げにしない）")
    }

    func testSpaceIndentsWithoutInputMethod() throws {
        let (_, view) = try open(write("ime-space2.txt", "a\nb\n"))
        defer { EditorTextView.inputMethodActiveOverride = nil }
        EditorTextView.inputMethodActiveOverride = false
        XCTAssertFalse(view.passesKeyToInputMethod(spaceKey(view)))
        view.setSelection(from: pos(0, 0), to: pos(1, 1))
        view.keyDown(with: spaceKey(view))
        XCTAssertEqual(" a\n b\n", view.document.text.replacingOccurrences(of: "\r\n", with: "\n"), "原版 Space = F_INDENT_SPACE")
    }

    func testConvertingInputSources() {
        XCTAssertFalse(EditorTextView.isConvertingInputSource("com.apple.keylayout.ABC"))
        XCTAssertFalse(EditorTextView.isConvertingInputSource("com.apple.keylayout.US"))
        XCTAssertTrue(EditorTextView.isConvertingInputSource("com.apple.inputmethod.Kotoeri.RomajiTyping.Japanese"), "ひらがな")
        XCTAssertTrue(EditorTextView.isConvertingInputSource("com.apple.inputmethod.Kotoeri.RomajiTyping.Japanese.Katakana"))
        XCTAssertTrue(EditorTextView.isConvertingInputSource("com.apple.inputmethod.Kotoeri.RomajiTyping.Japanese.FullWidthRoman"), "全角英字")
        XCTAssertFalse(EditorTextView.isConvertingInputSource("com.apple.inputmethod.Kotoeri.RomajiTyping.Roman"), "英字モード")
        XCTAssertFalse(EditorTextView.isConvertingInputSource("com.google.inputmethod.Japanese.Roman"))
        XCTAssertTrue(EditorTextView.isConvertingInputSource("com.google.inputmethod.Japanese.base"))
        XCTAssertTrue(EditorTextView.isConvertingInputSource("com.apple.inputmethod.SCIM.ITABC"), "中国語ピンイン")
    }

    func testArrowAndTabKeepKeyBinding() throws {
        let (_, view) = try open(write("ime-keys.txt", "a\n"))
        defer { EditorTextView.inputMethodActiveOverride = nil }
        EditorTextView.inputMethodActiveOverride = true
        func key(_ chars: String, _ code: UInt16) -> NSEvent {
            NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
                             characters: chars, charactersIgnoringModifiers: chars, isARepeat: false, keyCode: code)!
        }
        XCTAssertFalse(view.passesKeyToInputMethod(key("\t", 48)), "Tab")
        XCTAssertFalse(view.passesKeyToInputMethod(key("\r", 36)), "Return")
        XCTAssertFalse(view.passesKeyToInputMethod(key(String(UnicodeScalar(0xF702)!), 123)), "←")
        XCTAssertFalse(view.passesKeyToInputMethod(key(String(UnicodeScalar(0xF704)!), 122)), "F1")
        XCTAssertTrue(view.passesKeyToInputMethod(key("a", 0)), "文字のキー")
    }
}
