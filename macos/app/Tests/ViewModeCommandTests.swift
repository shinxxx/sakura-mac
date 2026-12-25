// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge
import XCTest

/// 第 58 步：コード変換 11 個（ConvertCommands.swift）、Base64デコードして保存・uudecodeして保存・ビューモード・
/// ファイルのプロパティ（ViewModeCommands.swift）的测试。
///
/// 変換・デコードそのものは核心库（macos/core/tests/test-mac-codecnv-step58.cpp）。ここでは命令が選択範囲を渡すこと、
/// 撤销・重做、保存ダイアログに渡す名前と書いたバイト列、エラーのメッセージ、ビューモードで書き換えの機能・入力・マクロが
/// 何もしないこと、メニュー・タイトル・保存の制限、ファイルのプロパティの文字（原版 CDlgProperty::SetData と同じ順と文字列）を確かめる。
/// Windows 版との対照は JSMacroTests.testWindowsCompare58（Tests/MacroSamples/WindowsCompare58.js）。
final class ViewModeCommandTests: XCTestCase {
    private var workDir: URL!
    private var documents: [SakuraDocument] = []
    private var errors: [String] = []
    private var panels: [(folder: String, name: String)] = []
    private var panelResult: URL?
    private var savedChoose: ((String, String, NSWindow?) -> URL?)!
    private var savedError: ((String) -> Void)!

    override func setUpWithError() throws {
        _ = TestCore.home
        _ = NSApplication.shared
        workDir = TestCore.home.appendingPathComponent("viewmode-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: workDir, withIntermediateDirectories: true)
        savedChoose = EditorTextView.chooseDecodeSaveURL
        savedError = EditorTextView.decodeErrorMessage
        errors = []
        panels = []
        panelResult = nil
        EditorTextView.chooseDecodeSaveURL = { [unowned self] folder, name, _ in
            panels.append((folder, name))
            return panelResult
        }
        EditorTextView.decodeErrorMessage = { [unowned self] in errors.append($0) }
    }

    override func tearDown() {
        EditorTextView.chooseDecodeSaveURL = savedChoose
        EditorTextView.decodeErrorMessage = savedError
        SakuraDocument.viewModeCloseQuestion = nil
        SakuraDocument.viewModeSaveMessage = nil
        FilePropertyDialog.runModal = nil
        for document in documents {
            for controller in document.windowControllers {
                controller.window?.orderOut(nil)
                document.removeWindowController(controller)
            }
        }
        documents = []
        try? FileManager.default.removeItem(at: workDir)
    }

    private func untitled() -> SakuraDocument {
        let document = SakuraDocument()
        document.makeWindowControllers()
        documents.append(document)
        return document
    }

    private func open(_ name: String, _ text: String) throws -> SakuraDocument {
        let url = workDir.appendingPathComponent(name)
        try Data(text.utf8).write(to: url)
        let document = try SakuraDocument(contentsOf: url, ofType: "public.plain-text")
        document.makeWindowControllers()
        documents.append(document)
        return document
    }

    private func view(_ document: SakuraDocument) throws -> EditorTextView {
        try XCTUnwrap(document.editorWindowController?.textView)
    }

    /// 無題の文書に text を入れて全部を選択した窓
    private func editor(_ text: String) throws -> EditorTextView {
        let view = try view(untitled())
        load(view, text)
        return view
    }

    private func load(_ view: EditorTextView, _ text: String) {
        view.clearSelection()
        view.document.delete(EditorRange(from: EditorPosition(), to: view.document.endPosition))
        _ = view.document.insert(text, at: EditorPosition())
        view.contentDidChange()
        view.setSelection(from: EditorPosition(), to: view.document.endPosition)
    }

    private func run(_ view: EditorTextView, _ code: Int, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(CommandTable.perform(code, from: view), "功能 \(code) 已移植", file: file, line: line)
    }

    private func menuItem(_ code: Int) -> NSMenuItem {
        let item = NSMenuItem(title: "", action: CommandTable.selector(for: code), keyEquivalent: "")
        item.tag = code
        return item
    }

    typealias Code = EditorTextView.ViewModeCode

    // MARK: - 15 の命令

    func testAllFifteenCommandsArePorted() {
        let codes = [30850, 30851, 30852, 30853, 30856, 30854, 30855, 30860, 30861, 30862, 30863,
                     Code.base64Decode, Code.uudecode, Code.viewMode, Code.propertyFile]
        XCTAssertEqual(15, Set(codes).count)
        for code in codes { XCTAssertNotNil(CommandTable.selector(for: code), "\(code)") }
        XCTAssertEqual(EditorTextView.codeConvertCodes.count, 11)
        XCTAssertTrue(EditorTextView.codeConvertCodes.isSubset(of: EditorTextView.selectionConvertCodes))
    }

    // MARK: - コード変換

    /// 原版 tests1 の ConvTest と同じ文字。選択は変換後の文字、撤销・重做は一歩
    func testCodeConversionsOnSelection() throws {
        let cases: [(Int, String, String)] = [
            (30851, "\u{1b}$B2=$1%i%C%?\u{1b}(B!!", "化けラッタ!!"),	// E-Mail(JIS→SJIS)
            (30852, "ｲｽ､ｱ･鬣ﾃ･ｿ!!", "化けラッタ!!"),				// EUC→SJIS
            (30855, "+UxYwUTDpMMMwvwAhACE-", "化けラッタ!!"),			// UTF-7→SJIS
            (30850, "ｲｽ､ｱ･鬣ﾃ･ｿ!!", "化けラッタ!!"),				// 自動判別→SJIS
            (30860, "化けラッタ!!", "\u{1b}$B2=$1%i%C%?\u{1b}(B!!"),	// SJIS→JIS
            (30861, "化けラッタ!!", "ｲｽ､ｱ･鬣ﾃ･ｿ!!"),				// SJIS→EUC
            (30863, "化けラッタ!!", "+UxYwUTDpMMMwvwAhACE-"),			// SJIS→UTF-7
        ]
        let view = try editor("")
        for (code, source, expected) in cases {
            load(view, "[" + source + "]")
            view.setSelection(from: EditorPosition(line: 0, column: 1),
                              to: EditorPosition(line: 0, column: 1 + (source as NSString).length))
            run(view, code)
            XCTAssertEqual(view.document.text, "[" + expected + "]", "\(code)")
            XCTAssertEqual(view.selection?.to.column, 1 + (expected as NSString).length, "\(code) 変換後の文字を選択")
            XCTAssertEqual(view.document.undo(), .success)
            XCTAssertEqual(view.document.text, "[" + source + "]", "\(code) 撤销一次")
            XCTAssertEqual(view.document.redo(), .success)
            XCTAssertEqual(view.document.text, "[" + expected + "]", "\(code) 重做一次")
        }
    }

    /// 残りの 4 つ（Unicode・UnicodeBE→SJIS、UTF-8 との往復）も撤销・重做は一歩。
    /// 結果は Windows 版の結果（WindowsCompare58.txt の CodeCnvUNICODEtoSJIS.4・CodeCnvUNICODEBEtoSJIS.4・round.SJIStoUTF8.UTF8toSJIS）と同じ
    func testOtherCodeConversionsAreOneUndoEach() throws {
        let view = try editor("")
        func check(_ code: Int, _ source: String, _ expected: String) {
            load(view, "[" + source + "]")
            view.setSelection(from: EditorPosition(line: 0, column: 1),
                              to: EditorPosition(line: 0, column: 1 + (source as NSString).length))
            run(view, code)
            XCTAssertEqual(view.document.text, "[" + expected + "]", "\(code)")
            XCTAssertEqual(view.selection?.to.column, 1 + (expected as NSString).length, "\(code) 変換後の文字を選択")
            XCTAssertEqual(view.document.undo(), .success)
            XCTAssertEqual(view.document.text, "[" + source + "]", "\(code) 撤销一次")
            XCTAssertEqual(view.document.redo(), .success)
            XCTAssertEqual(view.document.text, "[" + expected + "]", "\(code) 重做一次")
            XCTAssertFalse(view.document.canRedo)
        }
        check(30853, "ABCD", "䉁䑃")	// Unicode→SJIS（2 バイトずつ UTF-16LE として読む）
        check(30856, "ABCD", "䅂䍄")	// UnicodeBE→SJIS
        // SJIS→UTF-8 → UTF-8→SJIS で元に戻る（それぞれ一歩）
        let original = "化けラッタ!! ｶﾅ ABC"
        load(view, original)
        run(view, 30862)
        let utf8 = view.document.text
        XCTAssertNotEqual(utf8, original)
        view.setSelection(from: EditorPosition(), to: view.document.endPosition)
        run(view, 30854)
        XCTAssertEqual(view.document.text, original)
        XCTAssertEqual(view.document.undo(), .success)
        XCTAssertEqual(view.document.text, utf8, "UTF-8→SJIS を撤销")
        XCTAssertEqual(view.document.undo(), .success)
        XCTAssertEqual(view.document.text, original, "SJIS→UTF-8 を撤销")
        XCTAssertEqual(view.document.redo(), .success)
        XCTAssertEqual(view.document.redo(), .success)
        XCTAssertEqual(view.document.text, original)
    }

    /// 変換の失敗（原版 CConversionFacade::ConvMemory：自動判別で対応していない文字コード＝SJIS のまま）は
    /// 「変換でエラーが発生しました」を出し、文字はそのまま（原版 ConvSelectedArea も置き換える）
    func testAutoDetectFailureShowsTheOriginalMessage() throws {
        var messages: [String?] = []
        let saved = EditorTextView.messageHandler
        EditorTextView.messageHandler = { messages.append($0) }
        defer { EditorTextView.messageHandler = saved }
        let view = try editor("化けラッタ!!")
        run(view, 30850)
        XCTAssertEqual(messages, [EditorCore.resourceString(EditorTextView.ViewModeString.convertError)])
        XCTAssertEqual(view.document.text, "化けラッタ!!")
        // 変換できたときはメッセージなし
        messages = []
        load(view, "ｲｽ､ｱ･鬣ﾃ･ｿ!!")
        run(view, 30850)
        XCTAssertEqual(view.document.text, "化けラッタ!!")
        XCTAssertTrue(messages.isEmpty, "\(messages)")
    }

    func testCodeConversionMenusNeedSelection() throws {
        let view = try editor("abc")
        view.clearSelection()
        for code in EditorTextView.codeConvertCodes.union([Code.base64Decode, Code.uudecode]) {
            XCTAssertFalse(view.validateMenuItem(menuItem(code)), "\(code) 選択なし（原版 IsFuncEnable）")
        }
        view.setSelection(from: EditorPosition(), to: EditorPosition(line: 0, column: 2))
        for code in EditorTextView.codeConvertCodes.union([Code.base64Decode, Code.uudecode]) {
            XCTAssertTrue(view.validateMenuItem(menuItem(code)), "\(code) 選択あり")
        }
        // 選択なしで実行しても何もしない
        view.clearSelection()
        run(view, 30861)
        run(view, Code.base64Decode)
        XCTAssertEqual(view.document.text, "abc")
        XCTAssertTrue(panels.isEmpty)
    }

    // MARK: - デコードして保存

    func testBase64DecodeWritesTheBytes() throws {
        let view = try editor("AP+A\r\nAQ==")	// 改行は無視される（バイナリ：0・0xFF・0x80・1）
        let url = workDir.appendingPathComponent("out.bin")
        panelResult = url
        run(view, Code.base64Decode)
        XCTAssertEqual(panels.count, 1)
        XCTAssertEqual(panels.first?.name, "", "Base64 はファイル名なし")
        XCTAssertEqual(try Data(contentsOf: url), Data([0x00, 0xFF, 0x80, 0x01]))
        XCTAssertEqual(view.document.text, "AP+A\r\nAQ==", "文書は変わらない")
        XCTAssertTrue(errors.isEmpty)
    }

    func testUudecodeUsesTheFileNameOfTheBeginLine() throws {
        let document = try open("mail.txt", "x\r\n")
        let view = try view(document)
        load(view, "begin 644 sakura.txt\r\n&<V%K=7)A\r\n \r\nend\r\n")
        let url = workDir.appendingPathComponent("sakura.txt")
        panelResult = url
        run(view, Code.uudecode)
        XCTAssertEqual(panels.first?.name, "sakura.txt")
        XCTAssertEqual(panels.first?.folder, (view.document.path as NSString).deletingLastPathComponent, "初めのフォルダーは文書のフォルダー")
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), "sakura")
    }

    func testDecodeErrorsShowTheOriginalMessages() throws {
        let view = try editor("c2Fr?dQ==")
        run(view, Code.base64Decode)
        XCTAssertEqual(errors, [EditorCore.resourceString(EditorTextView.ViewModeString.convertError)])
        XCTAssertTrue(panels.isEmpty, "デコードできないときは保存ダイアログを出さない")

        errors = []
        load(view, "begin 666 test\n!<P  \n \nend\n")	// 改行が CRLF でない（原版と同じく失敗）
        run(view, Code.uudecode)
        XCTAssertEqual(errors.count, 1)

        // 保存ダイアログのキャンセル：何もしない
        errors = []
        load(view, "c2FrdXJh")
        run(view, Code.base64Decode)
        XCTAssertTrue(errors.isEmpty)

        // 書けないとき：STR_ERR_CEDITVIEW_CMD14（パスつき）
        let bad = workDir.appendingPathComponent("no-such-folder/out.bin")
        panelResult = bad
        run(view, Code.base64Decode)
        XCTAssertEqual(errors.count, 1)
        XCTAssertTrue(errors.first?.contains(bad.path) ?? false, errors.first ?? "")
        XCTAssertTrue(errors.first?.hasPrefix(String(EditorCore.resourceString(EditorTextView.ViewModeString.base64WriteError)
            .prefix(6))) ?? false)
    }

    // MARK: - ビューモード

    func testViewModeTogglesTheTitleAndTheCheck() throws {
        let document = try open("view.txt", "abc")
        let view = try view(document)
        let controller = try XCTUnwrap(document.editorWindowController)
        let caption = EditorCore.resourceString(EditorTextView.ViewModeString.captionView)
        XCTAssertFalse(controller.windowTitle(forDocumentDisplayName: "view.txt").contains(caption))
        let item = menuItem(Code.viewMode)
        XCTAssertTrue(view.validateMenuItem(item))
        XCTAssertEqual(item.state, .off)
        run(view, Code.viewMode)
        XCTAssertTrue(view.document.viewMode)
        XCTAssertEqual(controller.windowTitle(forDocumentDisplayName: "view.txt"), "view.txt " + caption)
        XCTAssertTrue(view.validateMenuItem(item))
        XCTAssertEqual(item.state, .on, "原版 IsFuncChecked")
        XCTAssertEqual(view.expandParameterView.viewMode, true, "ExpandParameter の $R")
        run(view, Code.viewMode)
        XCTAssertFalse(view.document.viewMode)
        XCTAssertEqual(controller.windowTitle(forDocumentDisplayName: "view.txt"), "view.txt")
    }

    /// 原版 EIsModificationForbidden の機能は全部、メニューが無効で、実行しても文書が変わらない
    func testViewModeForbidsEveryModifyingCommand() throws {
        let view = try editor("abc def\r\nghi")
        // ユーザーの共用の剪贴板は使わない（第 8 次全面重測で見つけた：テストのたびにコピーしたものが消えていた）
        view.pasteboard = NSPasteboard(name: NSPasteboard.Name("viewmode-\(UUID().uuidString)"))
        defer { view.pasteboard.releaseGlobally() }
        view.pasteboard.clearContents()
        view.pasteboard.setString("PASTE", forType: .string)
        _ = view.document.insert("x", at: EditorPosition())	// 撤销できる状態
        _ = view.document.undo()
        view.contentDidChange()
        view.document.viewMode = true
        var tried = 0
        for code in EditorTextView.modificationForbiddenCodes.sorted() {
            view.setSelection(from: EditorPosition(line: 0, column: 1), to: EditorPosition(line: 0, column: 5))
            XCTAssertFalse(view.validateMenuItem(menuItem(code)), "\(code) のメニューは無効")
            guard CommandTable.selector(for: code) != nil else { continue }
            tried += 1
            _ = CommandTable.perform(code, from: view)
            XCTAssertEqual(view.document.text, "abc def\r\nghi", "\(code) は何もしない")
            XCTAssertNil(NSApp.modalWindow, "\(code) はダイアログを出さない")
        }
        XCTAssertGreaterThan(tried, 50)
        XCTAssertEqual(view.document.commandExecCount, 0, "実行しなかった命令は数えない")
        // 書き換えない機能は使える（コピー・移動・ビューモードの解除）
        XCTAssertTrue(view.validateMenuItem(menuItem(30602)), "コピー")
        run(view, 30602)
        XCTAssertEqual(view.document.commandExecCount, 1)
        run(view, Code.viewMode)
        XCTAssertFalse(view.document.viewMode)
        run(view, 30801)
        XCTAssertEqual(view.document.text, "aBC Def\r\nghi", "解除すると変換できる")
    }

    func testViewModeIgnoresTypingAndInputMethod() throws {
        let view = try editor("abc")
        view.setCaret(EditorPosition(line: 0, column: 1))
        view.document.viewMode = true
        view.insertText("x", replacementRange: NSRange(location: NSNotFound, length: 0))
        view.setMarkedText("か", selectedRange: NSRange(location: 1, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
        XCTAssertFalse(view.hasMarkedText(), "未確定文字も出さない")
        view.insertText("漢字", replacementRange: NSRange(location: 0, length: 1))
        for selector in [#selector(NSResponder.insertNewline(_:)), #selector(NSResponder.insertTab(_:)),
                         #selector(NSResponder.deleteBackward(_:)), #selector(NSResponder.deleteForward(_:))] {
            view.doCommand(by: selector)
        }
        XCTAssertEqual(view.document.text, "abc")
        XCTAssertEqual(view.document.commandExecCount, 0)
        // カーソルの移動はできる
        view.doCommand(by: #selector(NSResponder.moveRight(_:)))
        XCTAssertEqual(view.caret.column, 2)
        XCTAssertEqual(view.document.commandExecCount, 1, "第 107 步：既定のキーの移動もキー割り当てと同じく数える（原版 F_RIGHT も HandleCommand）")
        view.document.viewMode = false
        view.insertText("x", replacementRange: NSRange(location: NSNotFound, length: 0))
        XCTAssertEqual(view.document.text, "abxc")
        XCTAssertEqual(view.document.commandExecCount, 2, "原版 F_WCHAR も ++m_nCommandExecNum")
    }

    func testViewModeIgnoresMacroCommands() throws {
        let view = try editor("abc")
        view.setCaret(EditorPosition(line: 0, column: 1))
        view.document.viewMode = true
        XCTAssertTrue(MacroHost.handleCommand(MacroHost.Code.insText, ["x"], view: view), "マクロは止まらない")
        XCTAssertTrue(MacroHost.handleCommand(30800, [], view: view))
        XCTAssertEqual(view.document.text, "abc")
        // F_CTRL_CODE は原版の表にない：ビューモードでも入る（原版と同じ）
        XCTAssertTrue(MacroHost.handleCommand(MacroHost.Code.ctrlCode, ["1"], view: view))
        XCTAssertEqual(view.document.text, "a\u{01}bc")
    }

    /// 全面重测第 3 次：上書き保存は変更があるときだけ使える（原版 IsFuncEnable の F_FILESAVE。ツールバーのボタンも同じ判定）
    func testSaveEnabledOnlyWhenModified() throws {
        let document = try open("unmodified.txt", "abc")
        let view = try view(document)
        let save = NSMenuItem(title: "", action: #selector(NSDocument.save(_:)), keyEquivalent: "")
        save.tag = 30103
        XCTAssertFalse(document.validateUserInterfaceItem(save), "変更なし：灰色")
        XCTAssertFalse(CommandTable.validate(30103, from: view).enabled, "ツールバーのボタンも灰色")
        view.insertText("x", replacementRange: NSRange(location: NSNotFound, length: 0))
        XCTAssertTrue(document.validateUserInterfaceItem(save), "変更あり：使える")
        XCTAssertTrue(CommandTable.validate(30103, from: view).enabled)
        // 無題の文書：何も入れていないときは灰色、入力したら使える（⌘S で「名前を付けて保存」）
        let blank = untitled()
        let blankView = try self.view(blank)
        XCTAssertFalse(blank.validateUserInterfaceItem(save), "無題・変更なし：灰色")
        XCTAssertFalse(CommandTable.validate(30103, from: blankView).enabled)
        blankView.insertText("x", replacementRange: NSRange(location: NSNotFound, length: 0))
        XCTAssertTrue(blank.validateUserInterfaceItem(save), "無題・変更あり：使える")
        XCTAssertTrue(CommandTable.validate(30103, from: blankView).enabled)
    }

    func testViewModeSaving() throws {
        let document = try open("keep.txt", "abc")
        let view = try view(document)
        view.document.viewMode = true
        let save = NSMenuItem(title: "", action: #selector(NSDocument.save(_:)), keyEquivalent: "")
        XCTAssertFalse(document.validateUserInterfaceItem(save), "上書き保存は無効（原版 IsFuncEnable の F_FILESAVE）")
        XCTAssertFalse(document.canSaveInPlace)
        // 同じファイルへの保存は止める（原版 STR_SAVEAGENT_VIEW_FILE）
        var messages: [String] = []
        SakuraDocument.viewModeSaveMessage = { messages.append($0) }
        let done = expectation(description: "save")
        document.save(to: try XCTUnwrap(document.fileURL), ofType: "public.plain-text", for: .saveOperation) { error in
            XCTAssertNotNil(error)
            done.fulfill()
        }
        wait(for: [done], timeout: 5)
        XCTAssertEqual(messages, [EditorCore.resourceString(EditorTextView.ViewModeString.saveViewFile)])
        XCTAssertEqual(try String(contentsOf: try XCTUnwrap(document.fileURL), encoding: .utf8), "abc")
        // 名前を付けて保存のダイアログはファイル名を入れない
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "keep.txt"
        _ = document.prepareSavePanel(panel)
        XCTAssertEqual(panel.nameFieldStringValue, "")
        // 開き直してもビューモードのまま（原版 CAppMode）
        try document.read(from: try XCTUnwrap(document.fileURL), ofType: "public.plain-text")
        XCTAssertTrue(document.editor.viewMode)
        XCTAssertEqual(document.editor.commandExecCount, 0, "開いたら 0（原版 CLoadAgent）")
    }

    func testViewModeCloseAsksWithTheOriginalMessage() throws {
        let document = try open("close.txt", "abc")
        let view = try view(document)
        view.insertText("x", replacementRange: NSRange(location: NSNotFound, length: 0))
        document.updateChangeCount(.changeDone)
        view.document.viewMode = true
        var asked: [String] = []
        SakuraDocument.viewModeCloseQuestion = { _, message, answer in
            asked.append(message)
            answer(.alertThirdButtonReturn)	// キャンセル
        }
        let receiver = CloseReceiver()
        document.canClose(withDelegate: receiver, shouldClose: #selector(CloseReceiver.document(_:shouldClose:contextInfo:)), contextInfo: nil)
        XCTAssertEqual(asked.count, 1)
        XCTAssertTrue(asked.first?.hasPrefix(document.displayName + "\n") ?? false, asked.first ?? "")
        XCTAssertEqual(receiver.answers, [false])
        SakuraDocument.viewModeCloseQuestion = { _, _, answer in answer(.alertSecondButtonReturn) }	// いいえ：保存しないで閉じる
        document.canClose(withDelegate: receiver, shouldClose: #selector(CloseReceiver.document(_:shouldClose:contextInfo:)), contextInfo: nil)
        XCTAssertEqual(receiver.answers, [false, true])
    }

    // MARK: - ファイルのプロパティ

    func testFilePropertyTextFollowsTheOriginal() throws {
        let document = try open("prop.txt", "abc\r\ndef\r\n")
        let view = try view(document)
        view.document.viewMode = true
        run(view, 30602)	// コピー：コマンド実行回数 1
        let text = EditorTextView.filePropertyText(of: view.document)
        let lines = text.components(separatedBy: "\r\n")
        func ls(_ id: Int) -> String { EditorCore.resourceString(id) }
        let path = view.document.path
        XCTAssertEqual(lines[0], ls(34241) + path)
        XCTAssertEqual(lines[1], ls(34242) + view.document.typeName)
        XCTAssertEqual(lines[2], ls(34243) + EditorCore.name(ofEncoding: view.document.encoding))
        XCTAssertEqual(view.document.lineCount, 2, "原版 CDocLineMgr::GetLineCount：最後の改行の後は行にならない")
        XCTAssertEqual(lines[3] + "\r\n", String(format: EditorTextView.printfToCocoa(ls(34245)), 2))
        XCTAssertEqual(lines[4] + "\r\n", String(format: EditorTextView.printfToCocoa(ls(34246)), view.document.layoutLineCount))
        XCTAssertEqual(lines[5] + "\r\n", ls(34247), "ビューモード")
        XCTAssertEqual(lines[6] + "\r\n", ls(34249), "変更されていません")
        XCTAssertEqual(lines[7], "")
        XCTAssertEqual("\r\n" + lines[8] + "\r\n", String(format: EditorTextView.printfToCocoa(ls(34250)), 1))
        XCTAssertEqual(lines[9] + "\r\n", ls(34251))
        XCTAssertEqual(lines[10] + "\r\n", ls(34255), "ロックしていない")
        XCTAssertEqual(lines[11], ls(34256) + ls(34261), "ノーマル")
        XCTAssertTrue(lines[12].hasPrefix(ls(34266)))
        XCTAssertTrue(lines[13].hasPrefix(ls(34268)))
        XCTAssertTrue(lines[14].hasPrefix(ls(34269)))
        XCTAssertEqual(lines[15] + "\r\n", String(format: EditorTextView.printfToCocoa(ls(34270)), ""))
        XCTAssertEqual(lines[16] + "\r\n", String(format: EditorTextView.printfToCocoa(ls(34271)), 10))
        XCTAssertEqual(lines.count, 18)
        // 日時の書式（原版 STR_DLGFLPROP_YMDHMS）：更新日時はファイルの更新日時
        let modified = try XCTUnwrap(try FileManager.default.attributesOfItem(atPath: path)[.modificationDate] as? Date)
        XCTAssertEqual(lines[13], ls(34268) + EditorTextView.ymdhms(modified))
        // 読み取り専用・BOM・変更あり
        try FileManager.default.setAttributes([.posixPermissions: 0o444], ofItemAtPath: path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: path) }
        view.document.viewMode = false
        view.document.setEncoding(view.document.encoding, bom: true)
        view.insertText("x", replacementRange: NSRange(location: NSNotFound, length: 0))
        let changed = EditorTextView.filePropertyText(of: view.document).components(separatedBy: "\r\n")
        XCTAssertEqual(changed[5] + "\r\n", ls(34248), "変更されています")
        XCTAssertTrue(changed.contains(ls(34256) + ls(34263)), "読み取り専用")
        if view.document.hasBOM { XCTAssertTrue(changed[2].hasSuffix(ls(34244))) }
    }

    func testFilePropertyOfUntitledHasNoFileInformation() throws {
        let view = try editor("")
        let text = EditorTextView.filePropertyText(of: view.document)
        XCTAssertTrue(text.hasPrefix(EditorCore.resourceString(34241) + "\r\n"))
        XCTAssertTrue(text.hasSuffix(EditorCore.resourceString(34251)), "ファイルがないときは情報なし（原版 FindFirstFile）")
    }

    func testFilePropertyDialogShowsTheText() throws {
        let view = try editor("abc")
        var shown: [FilePropertyDialog] = []
        FilePropertyDialog.runModal = { shown.append($0) }
        run(view, Code.propertyFile)
        let dialog = try XCTUnwrap(shown.first)
        XCTAssertEqual(dialog.text, EditorTextView.filePropertyText(of: view.document).replacingOccurrences(of: "\r\n", with: "\n"))
        XCTAssertFalse(dialog.textView.isEditable)
        XCTAssertTrue(dialog.textView.isSelectable)
        XCTAssertTrue(dialog.textView.enclosingScrollView?.hasVerticalScroller ?? false)
        for language in ["ja", "en", "zh-Hans"] {
            try LocalizationTests.inLanguage(language) {
                let dialog = try XCTUnwrap(FilePropertyDialog(text: "x"))
                let close = try XCTUnwrap(dialog.page.control("IDOK") as? NSButton)
                XCTAssertGreaterThanOrEqual(close.frame.width, ceil(close.fittingSize.width), language)
            }
        }
    }
}

/// canClose の返事を受ける
private final class CloseReceiver: NSObject {
    var answers: [Bool] = []

    @objc func document(_ document: NSDocument, shouldClose: Bool, contextInfo: UnsafeMutableRawPointer?) {
        answers.append(shouldClose)
    }
}
