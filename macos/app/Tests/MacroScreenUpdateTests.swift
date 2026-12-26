// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge
import XCTest

/// JS 宏一次把画面更新完（1.0.2 的性能优化 P17）。
///
/// 以前 JS 宏每执行一条命令就把整个画面重新整理一次，现在攒着，回到运行循环（画面能画出来的时候）之前一起做。
///
/// - 几百条命令只整理几次
/// - 宏的中途弹出消息・输入框・选文件・错误之前，画面已经是最新的（弹出的窗口在运行循环里等，这时后面的画面看得见）
/// - 中途取消・出错・开别的窗口・关窗口・分割，结果都和以前一样，不留下没做的更新
/// - 宏里读到的「画面上的行・桁」和每条命令都更新时一样
final class MacroScreenUpdateTests: XCTestCase {
    private var documents: [SakuraDocument] = []
    private var saved: [String: [String: String]] = [:]
    private var savedShowError = MacroHost.showError
    private var savedMessageBox = MacroHost.messageBox
    private var savedInputBox = MacroHost.inputBox
    private var savedFileDialog = MacroHost.fileDialog
    private var savedChooseFolder = CommonSettingsPages.chooseFolder
    private var savedPopup = JSMacroRunner.popup
    private var errors: [String] = []

    override func setUpWithError() throws {
        _ = TestCore.home
        _ = NSApplication.shared
        change("Common", ["bDispTOOLBAR": "0", "bDispSTATUSBAR": "1", "bDispTabWnd": "0"])
        change("Macro", ["nMacroCancelTimer": "0"])
        savedShowError = MacroHost.showError
        savedMessageBox = MacroHost.messageBox
        savedInputBox = MacroHost.inputBox
        savedFileDialog = MacroHost.fileDialog
        savedChooseFolder = CommonSettingsPages.chooseFolder
        savedPopup = JSMacroRunner.popup
        errors = []
        MacroHost.showError = { [unowned self] in errors.append($1) }
    }

    override func tearDown() {
        MacroHost.showError = savedShowError
        MacroHost.messageBox = savedMessageBox
        MacroHost.inputBox = savedInputBox
        MacroHost.fileDialog = savedFileDialog
        CommonSettingsPages.chooseFolder = savedChooseFolder
        JSMacroRunner.popup = savedPopup
        JSMacroRunner.cancelPanelDidShow = nil
        for document in documents {
            document.updateChangeCount(.changeCleared)
            document.close()
        }
        documents = []
        for (section, values) in saved { _ = EditorCore.setCommonSettings(values, section: section) }
        saved = [:]
        spin(0.02)
    }

    // MARK: - 帮手

    private func change(_ section: String, _ values: [String: String]) {
        for key in values.keys where saved[section]?[key] == nil {
            saved[section, default: [:]][key] = EditorCore.commonSetting(section: section, key: key) ?? ""
        }
        XCTAssertTrue(EditorCore.setCommonSettings(values, section: section), "\(values)")
    }

    private func spin(_ seconds: TimeInterval) { RunLoop.main.run(until: Date(timeIntervalSinceNow: seconds)) }

    private func open(_ text: String = "") throws -> EditorWindowController {
        let document = SakuraDocument()
        NSDocumentController.shared.addDocument(document)
        document.makeWindowControllers()
        documents.append(document)
        let controller = try XCTUnwrap(document.editorWindowController)
        if !text.isEmpty {
            XCTAssertEqual(document.editor.insert(text, at: EditorPosition(line: 0, column: 0)), .success)
            controller.textView.contentDidChange()
            controller.textView.setCaret(EditorPosition(line: 0, column: 0))
        }
        document.updateChangeCount(.changeCleared)
        document.showWindows()
        controller.window?.setContentSize(NSSize(width: 700, height: 420))
        controller.window?.layoutIfNeeded()
        spin(0.05)
        return controller
    }

    @discardableResult
    private func run(_ view: EditorTextView, _ source: String) -> Bool {
        JSMacroRunner(view: view, source: source, path: "/tmp/t.js").run()
    }

    private func text(_ view: EditorTextView) -> String { view.document.text.replacingOccurrences(of: "\r\n", with: "\n") }

    /// 真的对话框（NSAlert.runModal 等）弹出来以后在运行循环里等，这时后面的窗口会画出来
    private func dialogAppears() { RunLoop.current.run(mode: .modalPanel, before: Date()) }

    /// 画面知道的文字，是不是现在的文字：看画面整理时的样子（onChange）和正文的大小
    private final class Screen {
        let view: EditorTextView
        private(set) var updates = 0
        private var seen: UInt
        init(_ view: EditorTextView) {
            self.view = view
            seen = view.document.changeCount
            let previous = view.onChange
            view.onChange = { [unowned self, unowned view] in
                updates += 1
                seen = view.document.changeCount
                previous?()
            }
        }
        var isCurrent: Bool { seen == view.document.changeCount && !view.pendingMacroContentUpdate }
    }

    private func hasObserver(_ view: EditorTextView) -> Bool {
        guard let value = Mirror(reflecting: view).children.first(where: { $0.label == "macroBatchObserver" })?.value else { return false }
        return Mirror(reflecting: value).children.first != nil
    }

    /// 宏以后没有留下东西
    private func assertFinished(_ view: EditorTextView, _ what: String = "", file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(view.macroBatchDepth, 0, what, file: file, line: line)
        XCTAssertFalse(view.pendingMacroContentUpdate, what, file: file, line: line)
        XCTAssertFalse(hasObserver(view), what, file: file, line: line)
        XCTAssertFalse(MacroHost.isRunningMacro, what, file: file, line: line)
    }

    // MARK: - 整理几次

    /// 400 条命令：画面只整理几次（以前是每条一次）
    func testManyCommandsUpdateTheScreenAFewTimes() throws {
        let controller = try open()
        let view = controller.textView, screen = Screen(view)
        XCTAssertTrue(run(view, "for (var i = 0; i < 400; i++) InsText('x');"), "\(errors)")
        XCTAssertEqual(text(view), String(repeating: "x", count: 400))
        XCTAssertGreaterThan(screen.updates, 0)
        XCTAssertLessThan(screen.updates, 150)
        XCTAssertTrue(screen.isCurrent)
        assertFinished(view)
        // 标题・状态栏也是最新的
        XCTAssertTrue(controller.window?.title.contains("(更新)") == true, controller.window?.title ?? "")
        controller.updateBarsIfNeeded()
        XCTAssertEqual(view.caret.column, 400)
        // 只移动光标的宏也一样
        XCTAssertTrue(run(view, "for (var i = 0; i < 100; i++) Left();"))
        XCTAssertEqual(view.caret.column, 300)
        XCTAssertTrue(screen.isCurrent)
        assertFinished(view)
    }

    // MARK: - 中途弹出窗口

    /// 各种弹出的窗口：出来的时候，画面已经是最新的；关掉以后宏接着跑
    func testScreenIsCurrentWhenADialogAppears() throws {
        let controller = try open("first\nsecond\n")
        let view = controller.textView, screen = Screen(view)
        var shown: [String] = []
        func check(_ what: String) {
            dialogAppears()
            shown.append(what)
            XCTAssertTrue(screen.isCurrent, "\(what)：画面是旧的")
            XCTAssertEqual(view.document.text, view.accessibilityValue() as? String ?? view.document.text)
            XCTAssertGreaterThanOrEqual(view.frame.height, view.lineTop(view.displayLineCount) - 0.5, "\(what)：正文的高度")
        }
        MacroHost.messageBox = { message, _ in check(message); return 1 }
        MacroHost.showError = { _, message in check(message) }
        MacroHost.inputBox = { message, _, _ in check(message); return "in" }
        MacroHost.fileDialog = { save, _ in check(save ? "存" : "开"); return "/x/y.txt" }
        CommonSettingsPages.chooseFolder = { message, _ in check(message); return "/x" }
        JSMacroRunner.popup = { message, _, _, _ in check(message); return 1 }
        let dialogs = ["MessageBox('消息', 0)", "ErrorMsg('错误')", "WarnMsg('警告')", "InfoMsg('信息')", "OkCancelBox('可以吗')", "YesNoBox('是吗')",
                       "InputBox('输入', '', 10)", "FileOpenDialog('', '')", "FileSaveDialog('', '')", "FolderDialog('文件夹', '')",
                       "new ActiveXObject('WScript.Shell').Popup('弹出')"]
        let names = ["消息", "错误", "警告", "信息", "可以吗", "是吗", "输入", "开", "存", "文件夹", "弹出"]
        let source = dialogs.map { "InsText('a\\r\\n'); Up(); InsText('b\\r\\n'); \($0); InsText('c');" }.joined(separator: "\n")
        XCTAssertTrue(run(view, source))
        XCTAssertEqual(shown, names, "全部弹出来了")
        XCTAssertTrue(screen.isCurrent)
        XCTAssertEqual(view.document.lineCount, 2 + 2 * dialogs.count)
        assertFinished(view)
    }

    /// 键盘宏（.mac）也一样：以前（1.0.2 之前）整个宏跑完才更新，弹出消息时后面的画面是旧的
    func testKeyMacroShowsTheCurrentScreenBehindAMessage() throws {
        let controller = try open("first\n")
        let view = controller.textView, screen = Screen(view)
        var current: [Bool] = []
        MacroHost.messageBox = { [unowned self] _, _ in
            dialogAppears()
            current.append(screen.isCurrent)
            return 1
        }
        let code = MacroHost.Code.self
        view.runKeyMacro([MacroCall(code: code.insText, args: [.string("new\r\n")]), MacroCall(code: code.messageBox, args: [.string("看"), .int(0)]),
                          MacroCall(code: code.insText, args: [.string("er\r\n")]), MacroCall(code: code.messageBox, args: [.string("看"), .int(0)])])
        XCTAssertEqual(current, [true, true])
        XCTAssertEqual(text(view), "new\ner\nfirst\n")
        assertFinished(view)
    }

    /// 弹出窗口的时候只更新画面，不把宏放好的位置滚走（SetViewTop 等）
    func testUpdatingForADialogDoesNotScroll() throws {
        let controller = try open((1...300).map { "line \($0)\n" }.joined())
        let view = controller.textView
        var tops: [Int] = []
        MacroHost.messageBox = { [unowned self] _, _ in
            tops.append(view.topVisibleRow + 1)
            dialogAppears()
            tops.append(view.topVisibleRow + 1)
            return 1
        }
        XCTAssertTrue(run(view, """
        InsText('a'); SetViewTop(100); MessageBox('1', 0); var a = GetViewTop();
        Jump(250, 1); InsText('b'); var b = GetViewTop(); MessageBox('2', 0); var c = GetViewTop();
        SetViewTop(20); MessageBox('3', 0); var d = GetViewTop();
        if (a != 100 || b != c || d != 20) ErrorMsg(a + ' ' + b + ' ' + c + ' ' + d);
        """), "\(errors)")
        XCTAssertEqual(tops.count, 6)
        for i in stride(from: 0, to: tops.count - 1, by: 2) { XCTAssertEqual(tops[i], tops[i + 1], "第 \(i / 2 + 1) 个") }
        XCTAssertEqual(errors, [])
    }

    // MARK: - 中途停下

    /// 出错：错误的消息出来的时候画面・标题都是最新的
    func testScreenIsCurrentWhenTheScriptFails() throws {
        let controller = try open("first\n")
        let view = controller.textView, screen = Screen(view)
        var checked = 0
        MacroHost.showError = { [unowned self] _, message in
            XCTAssertFalse(MacroHost.isRunningMacro)
            XCTAssertTrue(controller.window?.title.contains("(更新)") == true, controller.window?.title ?? "")
            dialogAppears()
            XCTAssertTrue(screen.isCurrent)
            XCTAssertTrue(message.hasPrefix("[Line 3]"), message)
            checked += 1
        }
        XCTAssertFalse(run(view, "InsText('a\\r\\n');\nInsText('b');\nNoSuchCommand();\nInsText('c');"))
        XCTAssertEqual(checked, 1)
        XCTAssertEqual(text(view), "a\nbfirst\n")
        assertFinished(view)
    }

    /// 「マクロ実行中・・・」的窗口出来的时候画面是最新的；取消以后也没有留下没做的更新
    func testCancelLeavesTheScreenCurrent() throws {
        change("Macro", ["nMacroCancelTimer": "1"])
        let controller = try open()
        let view = controller.textView, screen = Screen(view)
        var shown = false
        JSMacroRunner.cancelPanelDidShow = { [unowned self] runner in
            shown = true
            dialogAppears()
            XCTAssertTrue(screen.isCurrent, "取消的窗口出来时")
            runner.cancel()
        }
        XCTAssertFalse(run(view, "while (true) { InsText('x'); if (GetLineCount(0) > 5) break; if (IsPossibleUndo) { SelectAll(); InsText('y'); } }"))
        XCTAssertTrue(shown)
        XCTAssertEqual(errors.count, 1)
        XCTAssertTrue(screen.isCurrent)
        assertFinished(view)
        // 取消以后还能照常打字
        let before = screen.updates
        view.insertText("z", replacementRange: NSRange(location: NSNotFound, length: 0))
        XCTAssertGreaterThan(screen.updates, before)
        XCTAssertTrue(screen.isCurrent)
    }

    // MARK: - 别的窗口・分割

    /// 宏的中途开新的窗口：原来的和新的都是最新的
    func testMacroThatOpensAWindow() throws {
        // 单元测试的进程里没有 App 自己的文书管理（SakuraDocumentController）：FileNew 不知道该做哪一种文书，会弹出错误的对话框一直等。
        // 所以把 newDocument 换成和 App 里同样的几步
        let newDocument = CallSpy(NSDocumentController.self, #selector(NSDocumentController.newDocument(_:))) { _ in
            let block: @convention(block) (NSDocumentController, AnyObject?) -> Void = { controller, _ in
                let document = SakuraDocument()
                controller.addDocument(document)
                document.makeWindowControllers()
                document.showWindows()
            }
            return CallSpy.block(block)
        }
        defer { newDocument.stop() }
        let controller = try open("first\n")
        let view = controller.textView, screen = Screen(view)
        let before = Set(EditorWindowController.allControllers.map(ObjectIdentifier.init))
        XCTAssertTrue(run(view, "InsText('a'); FileNew(); InsText('b'); InsText('c');"), "\(errors)")
        spin(0.05)
        let opened = EditorWindowController.allControllers.filter { !before.contains(ObjectIdentifier($0)) }
        for new in opened { if let document = new.document as? SakuraDocument { documents.append(document) } }
        XCTAssertEqual(opened.count, 1)
        XCTAssertEqual(text(view), "abcfirst\n", "宏一直作用于原来的窗口")
        XCTAssertEqual(opened.first?.textView.document.text, "")
        XCTAssertTrue(screen.isCurrent)
        assertFinished(view)
        for new in opened { assertFinished(new.textView) }
    }

    /// 宏关掉自己的窗口：没有事，窗口也放掉
    func testMacroThatClosesItsWindowIsReleased() throws {
        weak var weakView: EditorTextView?
        weak var weakWindow: NSWindow?
        _ = try open("other\n")	// 不是最后一个窗口
        try autoreleasepool {
            let controller = try open()
            let view = controller.textView
            weakView = view
            weakWindow = controller.window
            // 都撤销了就不算修改，关的时候不问
            _ = run(view, "for (var i = 0; i < 20; i++) InsText('x'); while (IsPossibleUndo()) Undo(); MoveCursor(1, 1, 0); WinClose();")
            XCTAssertEqual(errors, [])
            XCTAssertNil(controller.window?.attachedSheet)
            assertFinished(view)
            documents.removeLast().close()
        }
        for _ in 0..<40 where weakView != nil || weakWindow != nil { autoreleasepool { spin(0.05) } }
        XCTAssertNil(weakView)
        XCTAssertNil(weakWindow)
    }

    /// 分割了的窗口：弹出窗口的时候每一格都是最新的；在别的格子里打字，光标在文字的范围里
    func testSplitPanesAreCurrent() throws {
        let controller = try open((1...200).map { "line \($0)\n" }.joined())
        controller.doSplit(horizontal: 0, vertical: 200)
        controller.window?.layoutIfNeeded()
        spin(0.05)
        let panes = controller.splitState.visiblePanes.map { controller.panes[$0] }
        XCTAssertEqual(panes.count, 2)
        let view = controller.textView
        let other = try XCTUnwrap(panes.first { $0 !== view })
        other.setCaret(EditorPosition(line: 190, column: 3))
        var heights: [[CGFloat]] = []
        MacroHost.messageBox = { [unowned self] _, _ in
            dialogAppears()
            heights.append(panes.map { $0.frame.height })
            return 1
        }
        XCTAssertTrue(run(view, """
        SelectAll(); Delete(); InsText('one\\r\\ntwo\\r\\nthree'); MessageBox('1', 0);
        NextWindow(); InsText('X'); MessageBox('2', 0); PrevWindow(); InsText('Y');
        """), "\(errors)")
        XCTAssertEqual(heights.count, 2)
        for each in heights { XCTAssertEqual(each[0], each[1], accuracy: view.lineHeight * 12, "两格都是新的文字的高度") }
        let end = view.document.endPosition
        for pane in panes {
            XCTAssertLessThanOrEqual(pane.caret.line, end.line)
            assertFinished(pane)
        }
        XCTAssertEqual(text(view).filter { $0 == "X" }.count, 1)
        XCTAssertEqual(text(view).filter { $0 == "Y" }.count, 1)
        XCTAssertEqual(text(view).replacingOccurrences(of: "X", with: "").replacingOccurrences(of: "Y", with: ""), "one\ntwo\nthree")
    }

    // MARK: - 宏里读到的值

    /// 每条命令之后写下「画面上的行・桁」：攒着更新，和每条命令之后都停一下（画面马上更新）时完全一样。宏的结果、撤销・重做也一样
    func testValuesReadByTheMacroAreTheSame() throws {
        let commands = [
            "InsText('a\\r\\nb\\r\\nc')", "GoFileEnd()", "for (var i = 0; i < 60; i++) { InsText('line ' + i + '\\r\\n'); }",
            "Up()", "Up_Sel()", "Right_Sel()", "Cut()", "MoveCursor(10, 2, 0)", "PageDown()", "HalfPageUp()", "SetViewTop(12)", "Down()", "InsText('zz')",
            "ChangeWrapColumn(20)", "InsText('12345678901234567890123456789012345')", "Up()", "GoLineTop()", "GoLineEnd()", "ChangeWrapColumn(80)",
            "ChangeTabWidth(8)", "InsText('\\t|\\t|')", "Undo()", "Undo()", "Redo()", "MoveCursorLayout(30, 5, 0)", "SelectAll()", "Copy()", "GoFileTop()",
            "ReplaceAll('line', 'LINE', 2)", "SearchNext('LINE 4', 2)", "ReplaceAll('LINE (\\\\d)', 'x$1', 6)", "GoFileEnd()", "InsText('end')", "SetViewLeft(4)",
            "SetDrawSwitch(0)", "Up()", "Up()", "SetDrawSwitch(1)", "Paste()", "Jump(3, 1)", "DeleteLine()", "BeginSelect()", "Down()", "Down()", "InsText('')",
        ]
        let values = "[GetViewTop(), GetViewLines(), GetViewColumns(), GetLineCount(0), ExpandParameter('$x,$y'), IsTextSelected(), GetSelectLineFrom(), GetSelectColmTo(), IsPossibleUndo(), GetDrawSwitch()].join('/')"
        func transcript(waiting: Bool) throws -> [String] {
            let controller = try open((1...80).map { "text \($0)\n" }.joined())
            let view = controller.textView
            var lines: [String] = []
            view.pasteboard = NSPasteboard(name: NSPasteboard.Name("SakuraMacroScreenTests"))
            MacroHost.messageBox = { message, _ in lines.append(message); return 1 }
            // 每条命令以后记下来，最后一次交出来（中途弹出窗口的话画面会更新，就不是攒着的时候了）
            let record = waiting ? "log(); wait();" : "log();"
            let source = "var L = []; function log() { L.push(\(values)); } function wait() { var t = new Date().getTime() + 8; while (new Date().getTime() < t) {} }\n"
                + commands.map { "\($0); \(record)\n" }.joined() + "MessageBox(L.join('\\n'), 0);"
            XCTAssertTrue(run(view, source), "\(errors)")
            XCTAssertEqual(lines.count, 1)
            lines.append(view.document.text)
            lines.append("\(view.caret.line):\(view.caret.column) \(view.topVisibleRow) \(view.selection.map { "\($0.from.line):\($0.from.column)-\($0.to.line):\($0.to.column)" } ?? "")")
            assertFinished(view)
            // 一步一步撤销回去，再重做回来
            var steps = 0
            while view.document.canUndo, steps < 1000 {
                view.undo(nil)
                steps += 1
                // hashValue 每次启动都不同，和别的版本写出的值比不了
                let text = view.document.text.utf16.reduce(into: UInt64(5381)) { $0 = $0 &* 33 &+ UInt64($1) }
                lines.append("\(text) \(view.caret.line):\(view.caret.column)")
            }
            XCTAssertGreaterThan(steps, 0)
            while view.document.canRedo, steps < 2000 {
                view.redo(nil)
                steps += 1
            }
            lines.append("\(steps) 步 \(view.document.text)")
            return lines[0].components(separatedBy: "\n") + lines.dropFirst()
        }
        let batched = try transcript(waiting: false), waited = try transcript(waiting: true)
        XCTAssertGreaterThan(batched.count, 40)
        XCTAssertGreaterThan(Set(batched).count, 15, "值在变")
        XCTAssertEqual(batched.count, waited.count)
        for (i, (a, b)) in zip(batched, waited).enumerated() where a != b { XCTFail("第 \(i) 个：攒着 \(a) ≠ 每条都更新 \(b)"); break }
        if let path = ProcessInfo.processInfo.environment["SAKURA_MACRO_VALUES"] { try batched.joined(separator: "\n").write(toFile: path, atomically: true, encoding: .utf8) }
    }

    /// 宏的中途换了类型（用别的扩展名保存，那个类型不显示标尺，看得见的行多一行）：接着读到的行数是新的，弹出消息时画面也是新的
    func testTypeChangeInTheMiddleOfTheMacro() throws {
        let section = "Types(\(EditorCore.typeIndex(ofExtension: "c")))"
        let ruler = EditorCore.commonSetting(section: section, key: "C[RUL]") ?? "1,0,000000,ffffff,0"
        change(section, ["C[RUL]": "0" + ruler.drop { $0 != "," }])
        let folder = TestCore.home.appendingPathComponent("macro-type-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        for wait in ["", "var t = new Date().getTime() + 30; while (new Date().getTime() < t) {}"] {
            let controller = try open((1...200).map { "line \($0)\n" }.joined())
            let view = controller.textView, screen = Screen(view)
            let scrollView = try XCTUnwrap(view.enclosingScrollView as? EditorPaneScrollView), window = try XCTUnwrap(controller.window)
            XCTAssertTrue(scrollView.isRulerVisible)
            // 标尺没有了就正好多一行的高度
            let height = scrollView.contentView.frame.height + scrollView.rulerThickness, content = try XCTUnwrap(window.contentView).frame.size
            let extra = (view.lineHeight + 2 - height.truncatingRemainder(dividingBy: view.lineHeight)).truncatingRemainder(dividingBy: view.lineHeight)
            window.setContentSize(NSSize(width: content.width, height: content.height + extra))
            window.layoutIfNeeded()
            spin(0.05)
            var messages: [String] = []
            MacroHost.messageBox = { [unowned self] message, _ in
                dialogAppears()
                messages.append(message)
                XCTAssertTrue(screen.isCurrent)
                XCTAssertFalse(scrollView.isRulerVisible, "弹出消息的时候标尺已经没有了")
                return 1
            }
            let path = folder.appendingPathComponent(wait.isEmpty ? "a.c" : "b.c").path
            XCTAssertTrue(run(view, """
            var a = GetViewLines(); InsText('x'); FileSaveAs('\(path)', 4, 0); \(wait)
            var b = GetViewLines(); InsText('y'); \(wait) MessageBox(a + ' ' + b + ' ' + GetViewLines(), 0);
            """), "\(errors)")
            let numbers = messages.first?.split(separator: " ").compactMap { Int($0) } ?? []
            XCTAssertEqual(numbers.count, 3)
            if numbers.count == 3 {
                XCTAssertEqual(numbers[1], numbers[0] + 1, "多了一行")
                XCTAssertEqual(numbers[2], numbers[1])
            }
            XCTAssertEqual(view.document.path, path)
            assertFinished(view)
        }
    }

    /// 「置換中」・改折行的进度窗口处理输入的时候，文档还在编辑的途中：攒着的更新不能在这时候做，做完以后再做
    func testNoUpdateInTheMiddleOfAnEdit() throws {
        EditorCore.setProgressIntervalForTesting(1)
        ReplaceRunningPanel.showDelay = 0
        LongOperationProgress.showDelay = 0
        defer {
            EditorCore.setProgressIntervalForTesting(16)
            ReplaceRunningPanel.showDelay = 0.3
            LongOperationProgress.showDelay = 0.3
            ReplaceRunningPanel.onUpdate = nil
            LongOperationProgress.onUpdate = nil
        }
        let view = try open((1...100_000).map { "line a \($0) \(String(repeating: "x", count: $0 % 90))\n" }.joined()).textView, screen = Screen(view)
        var rounds: [String: Int] = [:], updates = 0
        let during = { (name: String) in
            if rounds[name] == nil {	// 第一次：做成有更新攒着的样子
                view.pendingMacroContentUpdate = true
                updates = screen.updates
            }
            rounds[name, default: 0] += 1
            XCTAssertTrue(view.pendingMacroContentUpdate, name)
            XCTAssertEqual(screen.updates, updates, name)
        }
        ReplaceRunningPanel.onUpdate = { _ in during("置換中") }
        LongOperationProgress.onUpdate = { _ in during("折り返し") }
        XCTAssertTrue(run(view, "InsText('y'); ReplaceAll('a', 'bb', 0); InsText('z'); TextWrapMethod(0); TextWrapMethod(1);"), "\(errors)")
        XCTAssertGreaterThan(rounds["置換中"] ?? 0, 2)
        XCTAssertGreaterThan(rounds["折り返し"] ?? 0, 2)
        XCTAssertTrue(screen.isCurrent)
        XCTAssertTrue(view.document.text.hasPrefix("yline bb 1 x"))
        assertFinished(view)
    }

    /// 关掉画面更新的命令（SetDrawSwitch）：值照常读写，宏跑完恢复，画面是最新的
    func testDrawSwitch() throws {
        let controller = try open("first\n")
        let view = controller.textView, screen = Screen(view)
        XCTAssertTrue(run(view, """
        var a = GetDrawSwitch(), b = SetDrawSwitch(0), c = GetDrawSwitch(); InsText('q\\r\\n'); ReDraw(); InsText('r\\r\\n');
        if (a != 1 || b != 1 || c != 0) ErrorMsg(a + ' ' + b + ' ' + c);
        """), "\(errors)")
        XCTAssertEqual(errors, [])
        XCTAssertTrue(view.macroDrawSwitch, "恢复了")
        XCTAssertEqual(text(view), "q\nr\nfirst\n")
        XCTAssertTrue(screen.isCurrent)
        assertFinished(view)
        // 关着的时候弹出窗口也一样看得到
        MacroHost.messageBox = { [unowned self] _, _ in
            dialogAppears()
            XCTAssertTrue(screen.isCurrent)
            return 1
        }
        XCTAssertTrue(run(view, "SetDrawSwitch(0); InsText('s'); MessageBox('', 0); InsText('t'); SetDrawSwitch(1);"), "\(errors)")
        XCTAssertEqual(text(view), "q\nr\nstfirst\n")
        assertFinished(view)
    }

    /// 宏里再跑宏（ExecExternalMacro）：里面的弹出窗口时也是最新的，全部跑完才算完
    func testNestedMacros() throws {
        let controller = try open("first\n")
        let view = controller.textView, screen = Screen(view)
        var current: [Bool] = [], depths: [Int] = []
        MacroHost.messageBox = { [unowned self] _, _ in
            dialogAppears()
            current.append(screen.isCurrent)
            depths.append(view.macroBatchDepth)
            return 1
        }
        XCTAssertTrue(run(view, """
        InsText('1'); ExecExternalMacro("InsText('2'); MessageBox('', 0); InsText('3');", 'js'); InsText('4'); MessageBox('', 0);
        """), "\(errors)")
        XCTAssertEqual(current, [true, true])
        XCTAssertEqual(depths, [2, 1])
        XCTAssertEqual(text(view), "1234first\n")
        XCTAssertTrue(screen.isCurrent)
        assertFinished(view)
    }
}
