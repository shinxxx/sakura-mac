// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge
import XCTest

/// JScript マクロ（第 45 步）：原版のヘルプのサンプル（help/macro/source/sample の JScript の部分、Tests/MacroSamples/）と
/// tools/macro/CopyDirPath.js を実行して結果を確かめる。WScript.Shell の Popup・エラーのメッセージは差し替える。
/// ほかに：大文字小文字を区別しない名前・Editor.、エラーの行番号、ActiveXObject、ExecExternalMacro、登録マクロ、自動実行、キャンセル、記録しないこと
final class JSMacroTests: XCTestCase {
    private var window: NSWindow!
    private var view: EditorTextView!
    private var errors: [(String, String)] = []
    private var popups: [(text: String, title: String)] = []
    private var savedPopup: ((String, Int, String, Int) -> Int)!
    private var savedSettings: [String: String] = [:]
    private var tempDir: URL!

    override func setUpWithError() throws {
        _ = TestCore.home
        _ = NSApplication.shared
        let document = try XCTUnwrap(EditorDocument())
        window = NSWindow(contentRect: NSRect(x: 200, y: 200, width: 600, height: 400), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
        view = EditorTextView(document: document)
        view.pasteboard = NSPasteboard(name: NSPasteboard.Name("SakuraJSMacroTests"))
        scrollView.documentView = view
        window.contentView = scrollView
        window.makeFirstResponder(view)
        view.contentDidChange()
        errors = []
        popups = []
        MacroHost.showError = { [weak self] in self?.errors.append(($0, $1)) }
        savedPopup = JSMacroRunner.popup
        JSMacroRunner.popup = { [weak self] text, _, title, _ in
            self?.popups.append((text, title))
            return 1
        }
        tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("JSMacroTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        MacroCommands.forgetLoaded()
    }

    override func tearDown() {
        JSMacroRunner.popup = savedPopup
        JSMacroRunner.cancelPanelDidShow = nil
        var bySection: [String: [String: String]] = [:]
        for (key, value) in savedSettings {
            let parts = key.split(separator: "/", maxSplits: 1).map(String.init)
            bySection[parts[0], default: [:]][parts[1]] = value
        }
        for (section, values) in bySection { EditorCore.setCommonSettings(values, section: section) }
        savedSettings = [:]
        MacroCommands.forgetLoaded()
        try? FileManager.default.removeItem(at: tempDir)
        window.close()
        window = nil
        view = nil
    }

    /// 共通設定を一時的に変える（tearDown で戻す）。[Macro] の Name・File は一緒に読むので一度に書く
    private func setSettings(_ section: String, _ values: [String: String]) {
        for key in values.keys {
            let k = section + "/" + key
            if savedSettings[k] == nil { savedSettings[k] = EditorCore.commonSetting(section: section, key: key) ?? "" }
        }
        XCTAssertTrue(EditorCore.setCommonSettings(values, section: section), "\(values)")
    }

    private func setSetting(_ section: String, _ key: String, _ value: String) {
        setSettings(section, [key: value])
    }

    private func load(_ text: String) {
        XCTAssertEqual(view.document.insert(text, at: EditorPosition(line: 0, column: 0)), .success)
        view.contentDidChange()
        view.setCaret(EditorPosition(line: 0, column: 0))
    }

    private var text: String { view.document.text.replacingOccurrences(of: "\r\n", with: "\n") }

    private func samplePath(_ name: String) throws -> String {
        try XCTUnwrap(Bundle(for: Self.self).path(forResource: name, ofType: "js", inDirectory: "MacroSamples"), name)
    }

    /// ヘルプのサンプルを実行する（名前を指定してマクロ実行と同じ道）
    private func runSample(_ name: String) throws {
        view.execExternalMacro(path: try samplePath(name), type: nil)
        XCTAssertTrue(errors.isEmpty, "\(name): \(errors)")
    }

    @discardableResult
    private func runJS(_ source: String) -> Bool {
        JSMacroRunner(view: view, source: source, path: tempDir.appendingPathComponent("t.js").path).run()
    }

    // MARK: - ヘルプのサンプル

    func testSampleChar() throws {
        try runSample("SampleChar")
        // Unicode 版：Char は UTF-16 の一文字。CharIme(33440) は U+82A0
        XCTAssertEqual("\u{82}\u{A0}\u{82A0}あ", text)
    }

    func testSampleExpandParameter() throws {
        try runSample("SampleExpandParameter")
        XCTAssertEqual(1, popups.count)
        XCTAssertEqual("ファイル情報", popups.first?.title)
        XCTAssertTrue(popups.first?.text.hasPrefix("現在開いているファイルのタイムスタンプは\n") == true, popups.first?.text ?? "")
        XCTAssertTrue(popups.first?.text.hasSuffix("編集可能なファイルです。") == true, popups.first?.text ?? "")
    }

    func testSampleGetCharCode() throws {
        try runSample("SampleGetCharCode")
        let names = [0: "SJIS", 1: "JIS", 2: "EUC", 3: "Unicode", 4: "UTF-8", 5: "UTF-7", 6: "UnicodeBE"]
        let expected = names[view.document.encoding].map { $0 + "で開いています" } ?? "不明"
        XCTAssertEqual([expected], popups.map(\.text))
        XCTAssertEqual("現在の文字コード", popups.first?.title)
    }

    func testSampleGetFilename() throws {
        let url = tempDir.appendingPathComponent("a.txt")
        try "x\n".write(to: url, atomically: true, encoding: .utf8)
        XCTAssertEqual(.success, view.document.open(path: url.path))
        view.contentDidChange()
        try runSample("SampleGetFilename")
        XCTAssertEqual(["ファイル名は\"\(url.path)\"です"], popups.map(\.text))
    }

    func testSampleGetLineCode() throws {
        try runSample("SampleGetLineCode")
        let names: [EditorEol: String] = [.crlf: "CRLF", .cr: "CR", .lf: "LF"]
        XCTAssertEqual([names[view.document.newLineEol] ?? "不明"], popups.map(\.text))
    }

    func testSampleGetLineCount() throws {
        // GetLineStr は改行も返すので、空行は ["\r\n"] == 0（Number は空白を捨てて 0）で数える。「0」だけの行も 0 と等しい
        load("abc\n\n0\n 0\n")
        try runSample("SampleGetLineCount")
        XCTAssertEqual(["3"], popups.map(\.text))
    }

    func testSampleGetLineStr() throws {
        load("first\nsecond\nlast")
        view.setCaret(EditorPosition(line: 1, column: 0))
        try runSample("SampleGetLineStr")
        let eol = EditorCore.text(ofEol: view.document.eol(ofLine: 0))
        XCTAssertEqual(["先頭行の内容は\nfirst\(eol)\n\n現在キャレット行の内容は\nsecond\(eol)\n\n最終行の内容は\nlast"], popups.map(\.text))
    }

    func testSampleGetSelectedString() throws {
        load("hello world")
        view.setSelection(from: EditorPosition(line: 0, column: 6), to: EditorPosition(line: 0, column: 11))
        try runSample("SampleGetSelectedString")
        XCTAssertEqual(["world"], popups.map(\.text))
        XCTAssertEqual("選択中の文字列", popups.first?.title)
    }

    func testSampleGetSelectxxx() throws {
        load("say hello now")
        view.setCaret(EditorPosition(line: 0, column: 5))
        try runSample("SampleGetSelectxxx")
        // 第 66 步：GetSelectColmFrom/To は原版と同じくレイアウトの内部単位（半角 1 桁 = 文字の幅）。「hello」5 桁
        XCTAssertEqual(["\(5 * Int(view.charWidth))byte"], popups.map(\.text))
    }

    func testSampleIsInsMode() throws {
        try runSample("SampleIsInsMode")
        XCTAssertEqual([view.document.insertMode ? "挿入モードです" : "上書モードです"], popups.map(\.text))
    }

    /// 第 59 步：マクロの中の編集の直後も IsPossibleUndo は 1、IsPossibleRedo は 0（原版は命令ごとに取り消し単位になる）
    func testIsPossibleUndoInsideMacro() throws {
        XCTAssertFalse(view.document.canUndo)
        XCTAssertTrue(runJS("""
            var a = Editor.IsPossibleUndo() + "," + Editor.IsPossibleRedo();
            Editor.InsText("x");
            var b = Editor.IsPossibleUndo() + "," + Editor.IsPossibleRedo();
            Editor.Undo();
            var c = Editor.IsPossibleUndo() + "," + Editor.IsPossibleRedo();
            Editor.InsText(a + " " + b + " " + c);
            """))
        XCTAssertEqual("0,0 1,0 0,1", text)
        XCTAssertTrue(errors.isEmpty, "\(errors)")
    }

    func testSampleIsPossibleUndo() throws {
        view.insertText("abc", replacementRange: NSRange(location: NSNotFound, length: 0))
        view.insertText("def", replacementRange: NSRange(location: NSNotFound, length: 0))
        XCTAssertTrue(view.document.canUndo)
        try runSample("SampleIsPossibleUndo")
        XCTAssertEqual("", text)
        XCTAssertFalse(view.document.canUndo)
    }

    func testSampleIsTextSelected() throws {
        load("abc def")
        try runSample("SampleIsTextSelected")
        view.setSelection(from: EditorPosition(line: 0, column: 0), to: EditorPosition(line: 0, column: 3))
        try runSample("SampleIsTextSelected")
        XCTAssertEqual(["選択されたテキストはありません。", "選択中の文字列は\n\nabc"], popups.map(\.text))
    }

    /// Windows 版との比較（第 45 步）：CI の macro-windows が官方发布的 sakura.exe で同じマクロを実行して同じ期待値と比べる
    /// （macos/tools/macro/windows-macro.ps1）。無題の空の文書で実行し、最後の文書を比べる
    func testWindowsCompare() throws {
        let expectedPath = try XCTUnwrap(Bundle(for: Self.self).path(forResource: "WindowsCompare", ofType: "txt", inDirectory: "MacroSamples"))
        let expected = try String(contentsOfFile: expectedPath, encoding: .utf8)
        try runSample("WindowsCompare")
        // 期待値は行を LF でつないだもの（最後の空行を除く）
        var lines = text.components(separatedBy: "\n")
        if lines.last == "" { lines.removeLast() }
        let actual = lines.joined(separator: "\n")
        let expectedLines = expected.components(separatedBy: "\n")
        let actualLines = actual.components(separatedBy: "\n")
        for i in 0..<max(expectedLines.count, actualLines.count) {
            let e = i < expectedLines.count ? expectedLines[i] : "<なし>"
            let a = i < actualLines.count ? actualLines[i] : "<なし>"
            XCTAssertEqual(e, a, "行 \(i + 1)")
        }
    }

    /// 第 55 步：宏用的小命令（PutFile・InsFile・FileSaveAs 等）を Windows 版と比べる。
    /// マクロはファイルをマクロと同じフォルダーに書くので、一時フォルダーにコピーして実行する
    func testWindowsCompare55() throws {
        let source = try samplePath("WindowsCompare55")
        let macro = tempDir.appendingPathComponent("WindowsCompare55.js")
        try FileManager.default.copyItem(at: URL(fileURLWithPath: source), to: macro)
        var warnings: [String] = []
        let savedWarning = MacroHost.showWarning
        MacroHost.showWarning = { warnings.append($0) }
        defer { MacroHost.showWarning = savedWarning }
        view.execExternalMacro(path: macro.path, type: nil)
        XCTAssertTrue(errors.isEmpty, "\(errors)")
        XCTAssertTrue(warnings.isEmpty, "\(warnings)")
        XCTAssertTrue(popups.isEmpty, "\(popups)")
        var lines = text.components(separatedBy: "\n")
        if lines.last == "" { lines.removeLast() }
        let actual = lines.joined(separator: "\n")
        guard let expectedPath = Bundle(for: Self.self).path(forResource: "WindowsCompare55", ofType: "txt", inDirectory: "MacroSamples") else {
            XCTFail("期待値（Windows 版の結果）がない。Mac 版の結果：\n\(actual)")
            return
        }
        let expectedLines = try String(contentsOfFile: expectedPath, encoding: .utf8).components(separatedBy: "\n")
        let actualLines = actual.components(separatedBy: "\n")
        for i in 0..<max(expectedLines.count, actualLines.count) {
            let e = i < expectedLines.count ? expectedLines[i] : "<なし>"
            let a = i < actualLines.count ? actualLines[i] : "<なし>"
            XCTAssertEqual(e, a, "行 \(i + 1)")
        }
    }

    /// 第 56 步：単語・行単位の編集（18 个命令）を Windows 版と比べる。Merge のメッセージは Windows 側
    /// （windows-macro.ps1）と同じく「dialog=<文字>」の行で最後に足す（ビープは足さない）
    func testWindowsCompare56() throws {
        var dialogs: [String] = []
        let savedHandler = EditorTextView.messageHandler
        EditorTextView.messageHandler = { if let text = $0 { dialogs.append(text) } }
        defer { EditorTextView.messageHandler = savedHandler }
        try runSample("WindowsCompare56")
        XCTAssertTrue(popups.isEmpty, "\(popups)")
        var lines = text.components(separatedBy: "\n")
        if lines.last == "" { lines.removeLast() }
        lines += dialogs.map { "dialog=" + $0.replacingOccurrences(of: "\n", with: "<LF>") }
        let actual = lines.joined(separator: "\n")
        guard let expectedPath = Bundle(for: Self.self).path(forResource: "WindowsCompare56", ofType: "txt", inDirectory: "MacroSamples") else {
            XCTFail("期待値（Windows 版の結果）がない。Mac 版の結果：\n\(actual)")
            return
        }
        let expectedLines = try String(contentsOfFile: expectedPath, encoding: .utf8).components(separatedBy: "\n")
        let actualLines = actual.components(separatedBy: "\n")
        for i in 0..<max(expectedLines.count, actualLines.count) {
            let e = i < expectedLines.count ? expectedLines[i] : "<なし>"
            let a = i < actualLines.count ? actualLines[i] : "<なし>"
            XCTAssertEqual(e, a, "行 \(i + 1)")
        }
    }

    /// 第 57 步：大文字・小文字、全角・半角、TAB・空白の変換、日付・時刻の挿入、CtrlCode を Windows 版と比べる
    func testWindowsCompare57() throws {
        try runSample("WindowsCompare57")
        XCTAssertTrue(popups.isEmpty, "\(popups)")
        XCTAssertTrue(errors.isEmpty, "\(errors)")
        var lines = text.components(separatedBy: "\n")
        if lines.last == "" { lines.removeLast() }
        let actual = lines.joined(separator: "\n")
        guard let expectedPath = Bundle(for: Self.self).path(forResource: "WindowsCompare57", ofType: "txt", inDirectory: "MacroSamples") else {
            XCTFail("期待値（Windows 版の結果）がない。Mac 版の結果：\n\(actual)")
            return
        }
        let expectedLines = try String(contentsOfFile: expectedPath, encoding: .utf8).components(separatedBy: "\n")
        let actualLines = actual.components(separatedBy: "\n")
        for i in 0..<max(expectedLines.count, actualLines.count) {
            let e = i < expectedLines.count ? expectedLines[i] : "<なし>"
            let a = i < actualLines.count ? actualLines[i] : "<なし>"
            XCTAssertEqual(e, a, "行 \(i + 1)")
        }
    }

    /// 第 58 步：コード変換 11 個とビューモード（書き換えの機能が何もしない）を Windows 版と比べる
    func testWindowsCompare58() throws {
        // コード変換の失敗（原版 CConversionFacade::ConvMemory の ErrorMessage）は Windows 側と同じく「dialog=<文字>」で最後に足す
        var dialogs: [String] = []
        let savedHandler = EditorTextView.messageHandler
        EditorTextView.messageHandler = { if let text = $0 { dialogs.append(text) } }
        defer { EditorTextView.messageHandler = savedHandler }
        try runSample("WindowsCompare58")
        XCTAssertTrue(popups.isEmpty, "\(popups)")
        XCTAssertTrue(errors.isEmpty, "\(errors)")
        var lines = text.components(separatedBy: "\n")
        if lines.last == "" { lines.removeLast() }
        lines += dialogs.map { "dialog=" + $0.replacingOccurrences(of: "\n", with: "<LF>") }
        let actual = lines.joined(separator: "\n")
        guard let expectedPath = Bundle(for: Self.self).path(forResource: "WindowsCompare58", ofType: "txt", inDirectory: "MacroSamples") else {
            XCTFail("期待値（Windows 版の結果）がない。Mac 版の結果：\n\(actual)")
            return
        }
        let expectedLines = try String(contentsOfFile: expectedPath, encoding: .utf8).components(separatedBy: "\n")
        let actualLines = actual.components(separatedBy: "\n")
        for i in 0..<max(expectedLines.count, actualLines.count) {
            let e = i < expectedLines.count ? expectedLines[i] : "<なし>"
            let a = i < actualLines.count ? actualLines[i] : "<なし>"
            XCTAssertEqual(e, a, "行 \(i + 1)")
        }
    }

    func testWindowsCompare59() throws {
        // コピーの各種とクリップボード形式。パス名とカーソル位置のコピーは名前を付けて保存するので、マクロを一時フォルダーに写す
        let source = try samplePath("WindowsCompare59")
        let macro = tempDir.appendingPathComponent("WindowsCompare59.js")
        try FileManager.default.copyItem(at: URL(fileURLWithPath: source), to: macro)
        view.execExternalMacro(path: macro.path, type: nil)
        XCTAssertTrue(errors.isEmpty, "\(errors)")
        XCTAssertTrue(popups.isEmpty, "\(popups)")
        var lines = text.components(separatedBy: "\n")
        if lines.last == "" { lines.removeLast() }
        let actual = lines.joined(separator: "\n")
        guard let expectedPath = Bundle(for: Self.self).path(forResource: "WindowsCompare59", ofType: "txt", inDirectory: "MacroSamples") else {
            XCTFail("期待値（Windows 版の結果）がない。Mac 版の結果：\n\(actual)")
            return
        }
        var expectedLines = try String(contentsOfFile: expectedPath, encoding: .utf8).components(separatedBy: "\n")
        // 故意不同（用户 2026-12-19）：機能名 F_EXITALL は Windows 版「サクラエディタの全終了」（11 字）、Mac 版「Sakura Note の全終了」（16 字）。
        // キー割り当て一覧（Ctrl+Alt+F4 の行）が 5 字長くなり、hash も変わる。ほかの行は Windows 版の結果のまま
        let windowsKeybind = "keybind.count=304 len=12091 hash=959479098"
        let macKeybind = "keybind.count=304 len=12096 hash=855551626"
        let keybindRow = try XCTUnwrap(expectedLines.firstIndex(of: windowsKeybind), "Windows 版の結果に keybind.count の行がない")
        expectedLines[keybindRow] = macKeybind
        let actualLines = actual.components(separatedBy: "\n")
        for i in 0..<max(expectedLines.count, actualLines.count) {
            let e = i < expectedLines.count ? expectedLines[i] : "<なし>"
            let a = i < actualLines.count ? actualLines[i] : "<なし>"
            XCTAssertEqual(e, a, "行 \(i + 1)")
        }
    }

    /// 第 65 步：取り消しのまとまり・ChgmodEOL・InsBoxText・TABインデントの後の選択範囲を Windows 版と比べる
    func testWindowsCompare65() throws {
        try runSample("WindowsCompare65")
        XCTAssertTrue(popups.isEmpty, "\(popups)")
        XCTAssertTrue(errors.isEmpty, "\(errors)")
        var lines = text.components(separatedBy: "\n")
        if lines.last == "" { lines.removeLast() }
        let actual = lines.joined(separator: "\n")
        guard let expectedPath = Bundle(for: Self.self).path(forResource: "WindowsCompare65", ofType: "txt", inDirectory: "MacroSamples") else {
            XCTFail("期待値（Windows 版の結果）がない。Mac 版の結果：\n\(actual)")
            return
        }
        let expectedLines = try String(contentsOfFile: expectedPath, encoding: .utf8).components(separatedBy: "\n")
        let actualLines = actual.components(separatedBy: "\n")
        for i in 0..<max(expectedLines.count, actualLines.count) {
            let e = i < expectedLines.count ? expectedLines[i] : "<なし>"
            let a = i < actualLines.count ? actualLines[i] : "<なし>"
            XCTAssertEqual(e, a, "行 \(i + 1)")
        }
    }

    /// 第 63 步：TraceOut（マクロ用アウトプットウインドウに出力）の文字を Windows 版と比べる（output= の行はアウトプットウィンドウの全文）
    func testWindowsCompare63() throws {
        var outputs: [SakuraDocument] = []
        let savedMake = OutputWindow.makeDocument
        OutputWindow.makeDocument = {
            let document = SakuraDocument()
            document.makeWindowControllers()
            outputs.append(document)
            return document
        }
        defer {
            OutputWindow.makeDocument = savedMake
            for document in outputs { document.close() }
        }
        view.execExternalMacro(path: try samplePath("WindowsCompare63"), type: nil)
        XCTAssertTrue(errors.isEmpty, "\(errors)")
        XCTAssertEqual(outputs.count, 1, "アウトプットウィンドウは 1 つ")
        let output = try XCTUnwrap(OutputWindow.textView)
        XCTAssertTrue(output.isOutputMode)
        XCTAssertFalse(try XCTUnwrap(outputs.first).isDocumentEdited, "保存を確認しない")
        func esc(_ s: String) -> String {
            var t = s.replacingOccurrences(of: "\r\n", with: "<CRLF>").replacingOccurrences(of: "\r", with: "<CR>")
                .replacingOccurrences(of: "\n", with: "<LF>").replacingOccurrences(of: "\t", with: "<TAB>")
            t = t.unicodeScalars.map { $0.value < 0x20 || $0.value == 0x7f ? "<\($0.value)>" : String($0) }.joined()
            return t
        }
        var lines = text.components(separatedBy: "\n")
        if lines.last == "" { lines.removeLast() }
        lines.append("output=" + esc(output.document.text))
        let expectedPath = try XCTUnwrap(Bundle(for: Self.self).path(forResource: "WindowsCompare63", ofType: "txt", inDirectory: "MacroSamples"))
        let expectedLines = try String(contentsOfFile: expectedPath, encoding: .utf8).components(separatedBy: "\n")
        for i in 0..<max(expectedLines.count, lines.count) {
            let e = i < expectedLines.count ? expectedLines[i] : "<なし>"
            let a = i < lines.count ? lines[i] : "<なし>"
            XCTAssertEqual(e, a, "行 \(i + 1)")
        }
    }

    func testCopyDirPath() throws {
        let url = tempDir.appendingPathComponent("b.txt")
        try "x".write(to: url, atomically: true, encoding: .utf8)
        XCTAssertEqual(.success, view.document.open(path: url.path))
        view.contentDidChange()
        view.execExternalMacro(path: try XCTUnwrap(Bundle(for: Self.self).path(forResource: "CopyDirPath", ofType: "js", inDirectory: "MacroSamples")), type: nil)
        XCTAssertTrue(errors.isEmpty, "\(errors)")
        XCTAssertEqual(tempDir.path, view.clipboardText)
    }

    // MARK: - 名前・引数・戻り値

    func testNamesAreCaseInsensitiveAndEditorObject() {
        load("abc")
        XCTAssertTrue(runJS("insText('1'); Editor.InsText('2'); editor_dummy = typeof NoSuchName; INSTEXT(String(GetLineCount(0)));\nEditor.GoFileEnd(); Editor.AddTail(typeof Editor.NoSuch);"), "\(errors)")
        XCTAssertEqual("121abcundefined", text)
        XCTAssertTrue(errors.isEmpty, "\(errors)")
        // 括弧なし（前処理で () を足す）、var で宣言した名前は変えない
        XCTAssertTrue(runJS("var n = IsTextSelected; GoFileTop; var Left = 'L'; InsText(n + Left);"))
        XCTAssertEqual("0L121abcundefined", text)
    }

    func testArgumentConversion() {
        // 命令の引数は文字列に（数値は整数、真偽は True/False）、関数の戻り値は数値・文字列
        XCTAssertTrue(runJS("InsText(12); InsText(1.5); InsText(true); InsText(null); var t = typeof GetLineCount(0) + typeof GetLineStr(1); InsText(t);"))
        XCTAssertEqual("121.5Truenumberstring", text)
        // 関数が失敗すると例外（原版 E_FAIL）
        XCTAssertFalse(runJS("var x = 1;\nGetLineCount(5);"))
        XCTAssertEqual("JScript 実行時エラー", errors.first?.0)
        XCTAssertEqual("[Line 2] エラーを特定できません", errors.first?.1)
    }

    func testScriptErrors() {
        XCTAssertFalse(runJS("InsText('a');\nvar x = ;"))
        XCTAssertEqual("JScript コンパイル エラー", errors.first?.0)
        XCTAssertTrue(errors.first?.1.hasPrefix("[Line 2] ") == true, "\(errors)")
        XCTAssertEqual("", text, "文法の誤りがあれば何もしない")
        errors = []
        XCTAssertFalse(runJS("InsText('a');\n\nfoo();\nInsText('b');"))
        XCTAssertEqual("JScript 実行時エラー", errors.first?.0)
        XCTAssertTrue(errors.first?.1.hasPrefix("[Line 3] ") == true, "\(errors)")
        XCTAssertEqual("a", text, "誤りの前までは実行する")
        // 誤りの前の InsText('a') を元に戻す
        view.undo(nil)
        XCTAssertEqual("", text)
    }

    func testActiveXObject() {
        XCTAssertTrue(runJS("var s = new ActiveXObject('WScript.Shell'); var r = s.Popup('hi', 0, 'T', 0); InsText(String(r));"))
        XCTAssertEqual("1", text)
        XCTAssertEqual(["hi"], popups.map(\.text))
        XCTAssertFalse(runJS("var fso = new ActiveXObject('Scripting.FileSystemObject');"))
        XCTAssertEqual("[Line 1] オートメーション サーバーはオブジェクトを作成できません", errors.first?.1)
    }

    // MARK: - 名前を指定してマクロ実行・登録マクロ・自動実行

    func testExecExternalMacroKinds() throws {
        let js = tempDir.appendingPathComponent("m.js")
        try "\u{FEFF}InsText('js');".write(to: js, atomically: true, encoding: .utf8)
        let mac = tempDir.appendingPathComponent("m.mac")
        try "InsText('mac');".write(to: mac, atomically: true, encoding: .utf8)
        let vbs = tempDir.appendingPathComponent("m.vbs")
        try "InsText \"x\"".write(to: vbs, atomically: true, encoding: .utf8)
        EditorTextView.chooseMacroFile = { _, _ in js }
        defer { EditorTextView.chooseMacroFile = { _, _ in nil } }
        view.execExternalMacro(nil)
        view.execExternalMacro(path: mac.path, type: nil)
        XCTAssertEqual("jsmac", text)
        view.execExternalMacro(path: vbs.path, type: nil)
        XCTAssertEqual(1, errors.count)
        XCTAssertTrue(errors.first?.1.hasPrefix("このマクロ（.vbs）は Mac 版では実行できません。") == true, "\(errors)")
        errors = []
        view.execExternalMacro(path: tempDir.appendingPathComponent("none.js").path, type: nil)
        XCTAssertEqual(["マクロの読み込みに失敗しました。\n\n" + tempDir.appendingPathComponent("none.js").path], errors.map(\.1))
        errors = []
        // マクロの中から（コードと言語）
        XCTAssertTrue(runJS("ExecExternalMacro(\"InsText('+');\", 'js'); ExecExternalMacro('InsText(\\'*\\');', 'mac');"))
        XCTAssertEqual("jsmac+*", text)
        XCTAssertTrue(errors.isEmpty, "\(errors)")
    }

    func testUserMacroAndReload() throws {
        let file = tempDir.appendingPathComponent("u.js")
        try "InsText('1');".write(to: file, atomically: true, encoding: .utf8)
        setSettings("Macro", ["Name[007]": "ユーザー", "File[007]": file.path, "ReloadWhenExecute[007]": "0"])
        XCTAssertEqual(MacroEntry(name: "ユーザー", file: file.path, reloadWhenExecute: false), MacroCommands.entry(7))
        XCTAssertTrue(CommandTable.perform(31607, from: view))
        // 読んだものを覚えている（ファイルを変えても前のまま）
        try "InsText('2');".write(to: file, atomically: true, encoding: .utf8)
        XCTAssertTrue(CommandTable.perform(31607, from: view))
        XCTAssertEqual("11", text)
        // 実行するたびに読み込みなおす
        setSetting("Macro", "ReloadWhenExecute[007]", "1")
        XCTAssertTrue(CommandTable.perform(31607, from: view))
        XCTAssertEqual("112", text)
        // メニュー（名前がなければファイル名）
        let menu = NSMenu()
        UserMacroMenu.shared.menuNeedsUpdate(menu)
        XCTAssertTrue(menu.items.contains { $0.title == "ユーザー" && $0.tag == 31607 })
        // 登録マクロのファイルがない
        setSettings("Macro", ["Name[008]": "", "File[008]": tempDir.appendingPathComponent("none.js").path])
        XCTAssertTrue(CommandTable.perform(31608, from: view))
        XCTAssertEqual(["マクロ 8 (\(tempDir.appendingPathComponent("none.js").path)) の実行に失敗しました。"], errors.map(\.1))
    }

    func testAutoMacroAndSaveFilename() throws {
        let file = tempDir.appendingPathComponent("auto.js")
        try "InsText(GetSaveFilename() + '|');".write(to: file, atomically: true, encoding: .utf8)
        setSettings("Macro", ["Name[009]": "", "File[009]": file.path, "ReloadWhenExecute[009]": "1", "nMacroOnSave": "9"])
        MacroCommands.runAuto("nMacroOnSave", view: view, savePath: "/tmp/saved.txt")
        XCTAssertEqual("/tmp/saved.txt|", text)
        MacroCommands.runAuto("nMacroOnOpened", view: view)	// 設定がなければ何もしない
        XCTAssertEqual("/tmp/saved.txt|", text)
    }

    /// 全面重测 4 補测（P0162 マクロ「タイプ変更後」）：タイプが変わると登録マクロを実行する。未設定（-1）なら実行しない
    /// （原版 CEditDoc::OnChangeType → RunAutoMacro(m_nMacroOnTypeChanged)。ChangeType は Command_CHANGETYPE）
    func testAutoMacroOnTypeChanged() throws {
        let file = tempDir.appendingPathComponent("type.js")
        try "InsText('T');".write(to: file, atomically: true, encoding: .utf8)
        setSettings("Macro", ["Name[009]": "", "File[009]": file.path, "ReloadWhenExecute[009]": "1", "nMacroOnTypeChanged": "-1"])
        let start = view.document.typeIndex
        XCTAssertTrue(runJS("ChangeType(\((start + 1) % 3 + 1));"))
        XCTAssertEqual("", text, "未設定なら実行しない")
        setSetting("Macro", "nMacroOnTypeChanged", "9")
        XCTAssertTrue(runJS("ChangeType(\((start + 2) % 3 + 1));"))
        XCTAssertEqual("T", text, "タイプが変わったので 1 回実行")
    }

    // MARK: - キャンセル・記録

    func testCancelLongRunningMacro() {
        setSetting("Macro", "nMacroCancelTimer", "1")
        var shown = false
        JSMacroRunner.cancelPanelDidShow = { runner in
            shown = true
            runner.cancel()
        }
        XCTAssertFalse(runJS("var i = 0;\nwhile (true) { GetLineCount(0); i++; }"))
        XCTAssertTrue(shown)
        XCTAssertEqual("[Line 2] マクロの実行を中断しました。", errors.first?.1)
    }

    /// 第 70 步（差異表 13）：命令・関数 1 回の時間。原版は 0.02 ms 前後、以前の Mac 版は 60〜420 ms だった。
    /// スレッドの乗り換えがあるので原版と同じにはならないが、1 回 2 ms を超えたら失敗にする
    func testMacroCallSpeed() {
        let source = """
        var R = [];
        function time(name, n, f) {
            var t0 = new Date().getTime();
            for (var i = 0; i < n; i++) f(i);
            R.push(name + "=" + ((new Date().getTime() - t0) / n));
        }
        InsText("line 1 abc\\r\\nline 2 def\\r\\nline 3 ghi");
        time("GetLineStr", 300, function (i) { GetLineStr(1 + i % 3); });
        time("MoveCursor", 300, function (i) { MoveCursor(1 + i % 3, 3, 0); });
        time("InsText+DeleteBack", 150, function () { InsText("a"); DeleteBack(); });
        // キャンセルの窓口が出たあとも遅くならない
        var t1 = new Date().getTime();
        while (new Date().getTime() - t1 < 1500) GetLineCount(0);
        time("AfterPanel", 300, function (i) { GetLineStr(1 + i % 3); });
        SelectAll(); Delete(); InsText(R.join("\\n"));
        """
        setSetting("Macro", "nMacroCancelTimer", "1")
        var shown = false
        JSMacroRunner.cancelPanelDidShow = { _ in shown = true }
        defer { JSMacroRunner.cancelPanelDidShow = nil }
        XCTAssertTrue(runJS(source), "\(errors)")
        XCTAssertTrue(shown)
        let lines = text.split(separator: "\n")
        XCTAssertEqual(4, lines.count, text)
        for line in lines {
            let parts = line.split(separator: "=")
            let ms = Double(parts.last ?? "") ?? .infinity
            print("macro speed \(line) ms")
            XCTAssertLessThan(ms, 2, String(line))
        }
    }

    func testMacroCommandsAreNotRecorded() {
        view.recKeyMacro(nil)
        defer { if KeyMacroRecorder.shared.isRecording { KeyMacroRecorder.shared.stop() } }
        XCTAssertTrue(runJS("InsText('a'); Down();"))
        view.execExternalMacro(path: "InsText('b');", type: "js")
        XCTAssertEqual([MacroHost.Code.execExtMacro], KeyMacroRecorder.shared.calls.map(\.code))
        KeyMacroRecorder.shared.stop()
    }

    // MARK: - そのほかの命令・関数

    func testWrapTypeQuoteAndDialogs() {
        let savedQuote = EditorCore.commonSetting(section: "Common", key: "szInyouKigou") ?? "> "
        defer { EditorCore.setCommonSetting(savedQuote, section: "Common", key: "szInyouKigou") }
        XCTAssertTrue(runJS("var old = ChangeWrapColumn(40); InsText(String(ChangeWrapColumn(0)));"))
        XCTAssertEqual("40", text)
        XCTAssertEqual(.settingWidth, view.document.viewSettings.wrapMethod)
        XCTAssertTrue(runJS("TextWrapMethod(0);"))
        XCTAssertEqual(.none, view.document.viewSettings.wrapMethod)
        XCTAssertTrue(runJS("SetMsgQuoteStr('# ');"))
        XCTAssertEqual("# ", EditorCore.commonSetting(section: "Common", key: "szInyouKigou"))
        let typeBefore = view.document.typeIndex
        XCTAssertTrue(runJS("ChangeType(2);"))
        XCTAssertEqual(1, view.document.typeIndex)
        _ = view.document.changeTypeTemporarily(typeBefore)
        // ファイル・フォルダーのダイアログ（差し替え）
        let savedFile = MacroHost.fileDialog
        let savedFolder = CommonSettingsPages.chooseFolder
        defer {
            MacroHost.fileDialog = savedFile
            CommonSettingsPages.chooseFolder = savedFolder
        }
        MacroHost.fileDialog = { save, initial in save ? "/s/" + initial : nil }
        CommonSettingsPages.chooseFolder = { message, initial in message + initial }
        XCTAssertTrue(runJS("InsText('|' + FileSaveDialog('a.txt', '*.txt') + '|' + FileOpenDialog() + '|' + FolderDialog('m', '/d'));"))
        XCTAssertTrue(text.hasSuffix("|/s/a.txt||m/d"), text)
    }
}
