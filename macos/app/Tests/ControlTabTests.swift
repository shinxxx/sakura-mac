// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import Carbon.HIToolbox
import EditorBridge
import XCTest

/// ⌃Tab・⌃⇧Tab（キー割り当てが「Windows」のとき 次・前のウィンドウ）と、⌃＋矢印。
///
/// macOS の窓口（NSWindow.sendEvent）はこれを「次・前の入力先へ移る」等のキーとして自分で使い、編集画面の keyDown に渡さないので、
/// 割り当てがあっても何も起きなかった（矢印は 1 字動くだけだった）。割り当てがあるときだけ EditorWindow が編集画面へ渡すこと、割り当てがないとき・変換の途中・
/// 入力先が編集画面ではないときは macOS のまま（NSWindow.sendEvent に渡す）のことを、本当に窓口へキーのイベントを送って確かめる。
/// 渡したあとの macOS の動きは確かめない：環境によって違う（GitHub の機械では selectNextKeyView を送らない）
final class ControlTabTests: XCTestCase {
    /// AppDelegate の代わり（単体テストには入っていない）：次・前のウィンドウの命令を受けて、手前の窓口から移る
    private final class WindowCommands: NSObject, NSApplicationDelegate {
        @objc func activateNextWindow(_ sender: Any?) { move(1) }
        @objc func activatePreviousWindow(_ sender: Any?) { move(-1) }
        private func move(_ offset: Int) {
            guard let controller = ControlTabTests.front else { return XCTFail("編集の窓口がない") }
            TabGroup.activateNeighborWindow(of: controller, offset: offset)
        }
    }

    /// F_NEXTWINDOW・F_SELECTALL
    private static let nextWindow = 31340, selectAll = 30401
    private let commands = WindowCommands()
    private var savedDelegate: NSApplicationDelegate?
    private var folder: URL!
    private var documents: [SakuraDocument] = []
    private var saved: [String: String] = [:]
    private var savedKeys: [String: String] = [:]
    /// 最後の press で送られた動作（NSApplication.sendAction）
    private var sent: [String] = []
    /// 最後の press で macOS（NSWindow.sendEvent）に渡したか。渡していなければ、EditorWindow が編集画面へ直接渡した
    private var isLeftToMacOS = false

    override func setUpWithError() throws {
        _ = TestCore.home
        _ = NSApplication.shared
        folder = TestCore.home.appendingPathComponent("control-tab-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for key in ["bDispTabWnd", "bDispTabWndMultiWin"] { saved[key] = EditorCore.commonSetting(section: "Common", key: key) ?? "" }
        _ = EditorCore.setCommonSettings(["bDispTabWnd": "1", "bDispTabWndMultiWin": "0"], section: "Common")
        TabGroup.resetGroups()
        KeyScheme.current = .windows
        savedDelegate = NSApp.delegate
        NSApp.delegate = commands
    }

    override func tearDown() {
        NSApp.delegate = savedDelegate
        for document in documents { document.close() }
        documents = []
        if !savedKeys.isEmpty {
            _ = EditorCore.setCommonSettings(savedKeys, section: "KeyBind")
            KeyCommands.reloadBindings()
            savedKeys = [:]
        }
        KeyScheme.current = .mac
        UserDefaults.standard.removeObject(forKey: KeyScheme.defaultsKey)
        _ = EditorCore.setCommonSettings(saved, section: "Common")
        NotificationCenter.default.post(name: WindowBarSettings.didChangeNotification, object: nil)
        TabGroup.sync()
        try? FileManager.default.removeItem(at: folder)
    }

    /// A.txt・B.txt・C.txt…（中身は名前と同じ 1 文字）を開いて、A を手前にする
    private func openTabs(_ names: String) throws -> [EditorWindowController] {
        let controllers = try names.map { name -> EditorWindowController in
            let url = folder.appendingPathComponent("\(name).txt")
            try Data("\(name)\n".utf8).write(to: url)
            let document = try SakuraDocument(contentsOf: url, ofType: "public.plain-text")
            NSDocumentController.shared.addDocument(document)
            document.makeWindowControllers()
            documents.append(document)
            document.showWindows()
            return try XCTUnwrap(document.editorWindowController)
        }
        TabGroup.resetGroups()
        show(controllers[0])
        return controllers
    }

    /// 測試の環境では App が前に来ないことがあり、窓口が key になった知らせが来ないので、自分で知らせる
    private func show(_ controller: EditorWindowController) {
        TabGroup.activate(ObjectIdentifier(controller))
        TabGroup.windowBecameKey(controller)
        controller.window?.makeFirstResponder(controller.textView)
    }

    private static var front: EditorWindowController? {
        NSApp.orderedWindows.lazy.compactMap { $0.windowController as? EditorWindowController }.first { $0.window?.isVisible == true }
    }

    /// Tab（key を渡せば矢印）のキーのイベントを、NSApplication と同じように手前の窓口に送る。戻り値は、そのあと手前にあるタブの名前。
    ///
    /// NSWindow.sendEvent が ⌃Tab で送る「次・前の入力先へ」（selectNextKeyView・selectPreviousKeyView）は行き先が nil で、
    /// 本当の App では手前の窓口（key）が受け取り、キーはそこで終わる。測試の環境の窓口は key にならず、誰も受け取らないと
    /// キーが編集画面まで届いてしまうので、本当の App と同じようにその窓口へ渡す
    @discardableResult
    private func press(_ flags: NSEvent.ModifierFlags, _ key: Int = kVK_Tab) throws -> String {
        let window = try XCTUnwrap(Self.front?.window)
        let arrows = [kVK_LeftArrow: NSLeftArrowFunctionKey, kVK_RightArrow: NSRightArrowFunctionKey, kVK_UpArrow: NSUpArrowFunctionKey, kVK_DownArrow: NSDownArrowFunctionKey]
        let arrow = arrows[key].flatMap { UnicodeScalar($0) }.map { String($0) }
        let characters = arrow ?? (flags.contains(.shift) ? "\u{19}" : "\t")
        let event = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: arrow == nil ? flags : flags.union([.numericPad, .function]),
                                                   timestamp: ProcessInfo.processInfo.systemUptime,
                                                   windowNumber: window.windowNumber, context: nil, characters: characters,
                                                   charactersIgnoringModifiers: characters, isARepeat: false, keyCode: UInt16(key)))
        let selector = #selector(NSApplication.sendAction(_:to:from:))
        typealias Send = @convention(c) (AnyObject, Selector, Selector, AnyObject?, AnyObject?) -> Bool
        let keyViewActions = [#selector(NSWindow.selectNextKeyView(_:)), #selector(NSWindow.selectPreviousKeyView(_:))]
        sent = []
        let spy = CallSpy(NSApplication.self, selector) { original in
            let block: @convention(block) (AnyObject, Selector, AnyObject?, AnyObject?) -> Bool = { [unowned self] app, action, target, sender in
                sent.append(NSStringFromSelector(action))
                return unsafeBitCast(original, to: Send.self)(app, selector, action, target ?? (keyViewActions.contains(action) ? window : nil), sender)
            }
            return CallSpy.block(block)
        }
        let sendEvent = #selector(NSWindow.sendEvent(_:))
        typealias SendEvent = @convention(c) (AnyObject, Selector, NSEvent) -> Void
        isLeftToMacOS = false
        let windowSpy = CallSpy(NSWindow.self, sendEvent) { original in
            let block: @convention(block) (AnyObject, NSEvent) -> Void = { [unowned self] receiver, received in
                if received === event { isLeftToMacOS = true }
                unsafeBitCast(original, to: SendEvent.self)(receiver, sendEvent, received)
            }
            return CallSpy.block(block)
        }
        window.sendEvent(event)
        windowSpy.stop()
        spy.stop()
        let shown = try XCTUnwrap(Self.front)
        TabGroup.windowBecameKey(shown)
        return String(shown.tabTitle.prefix(1))
    }

    private func walk(_ flags: NSEvent.ModifierFlags, _ count: Int) throws -> String {
        try (0 ..< count).map { _ in try press(flags) }.joined(separator: " ")
    }

    /// 「Ctrl+Tab」の機能を変える（終わったら tearDown が戻す）
    private func assignControlTab(_ code: Int) throws {
        for i in 0 ..< 200 {
            let key = String(format: "KeyBind[%03d]", i)
            guard let value = EditorCore.commonSetting(section: "KeyBind", key: key), !value.isEmpty else { break }
            var fields = value.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
            guard fields.count > 8, Int(fields[0], radix: 16) == KeyCommands.VK.tab else { continue }
            if savedKeys[key] == nil { savedKeys[key] = value }
            // キーコード, なし, Shift, Ctrl, Shift+Ctrl…
            fields[3] = String(code)
            XCTAssertTrue(EditorCore.setCommonSettings([key: fields.joined(separator: ",")], section: "KeyBind"))
            KeyCommands.reloadBindings()
            XCTAssertEqual(EditorCore.command(forKeyCode: KeyCommands.VK.tab, modifiers: .ctrl), code)
            return
        }
        XCTFail("Tab の割り当てが見つからない")
    }

    // MARK: - 切り替え

    /// ⌃Tab は次、⌃⇧Tab は前のタブ。端まで行くと反対の端へ回る
    func testSwitchesTabsAndWrapsAround() throws {
        _ = try openTabs("ABC")
        XCTAssertEqual(try walk(.control, 4), "B C A B", "⌃Tab")
        XCTAssertEqual(try walk([.control, .shift], 4), "A C B A", "⌃⇧Tab")
        XCTAssertEqual(documents.map { $0.editor.text }, ["A\n", "B\n", "C\n"], "文字は入らない")
    }

    /// Tab に割り当てた別の機能（共通設定『キー割り当て』で変えたとき）も動く
    func testRunsAnotherAssignedFunction() throws {
        let tabs = try openTabs("AB")
        try assignControlTab(Self.selectAll)
        XCTAssertEqual(try press(.control), "A", "タブは変わらない")
        XCTAssertEqual(tabs[0].textView.selection.map { "\($0.from.line):\($0.from.column)-\($0.to.line):\($0.to.column)" }, "0:0-1:0", "すべて選択")
        XCTAssertEqual(try press([.control, .shift]), "B", "⌃⇧Tab は前のウィンドウのまま")
    }

    /// ⌃＋矢印：割り当てのある機能（（矩形選択）単語の左端・右端に移動、（矩形選択）２行ごとに上下、単語の右端に移動 等）が、
    /// 機能を直接実行したときと同じになる
    func testControlArrowsRunTheirFunctions() throws {
        let view = try openTabs("A")[0].textView
        view.insertText("alpha beta gamma\n" + String(repeating: "delta epsilon\n", count: 6), replacementRange: NSRange(location: NSNotFound, length: 0))
        /// 3 行目の 6 桁目から
        func result(_ run: () throws -> Void) rethrows -> String {
            view.clearSelection()
            view.setCaret(EditorPosition(line: 2, column: 6))
            try run()
            return "\(view.caret.line):\(view.caret.column) box=\(view.isBoxSelection) sel=\(view.hasSelection)"
        }
        // F_WORDLEFT_BOX・F_WORDRIGHT_BOX・F_UP2_BOX・F_DOWN2_BOX・F_WORDLEFT・F_WORDRIGHT・F_WORDRIGHT_SEL
        let keys: [(NSEvent.ModifierFlags, Int, Int)] = [
            ([.control, .option], kVK_LeftArrow, 30520), ([.control, .option], kVK_RightArrow, 30521),
            ([.control, .option], kVK_UpArrow, 30515), ([.control, .option], kVK_DownArrow, 30516),
            (.control, kVK_LeftArrow, 30320), (.control, kVK_RightArrow, 30321), ([.control, .shift], kVK_RightArrow, 30421),
        ]
        let start = result {}
        for (flags, key, code) in keys {
            let want = result { view.runKeyCommand(code) }
            XCTAssertNotEqual(want, start, "\(code) を直接実行")
            XCTAssertEqual(try result { try press(flags, key) }, want, "\(code)")
            XCTAssertEqual(want.contains("box=true"), flags.contains(.option), "\(code) は矩形選択")
        }
        // Mac 方式では ⌃ は macOS のもの
        KeyScheme.current = .mac
        XCTAssertFalse(try result { try press([.control, .option], kVK_RightArrow) }.contains("box=true"), "Mac 方式")
    }

    // MARK: - macOS のまま

    /// 割り当てがないとき（Mac 方式・割り当てを外したとき）：macOS の動き（次・前の入力先へ移る）のまま
    func testKeyStaysWithMacOSWithoutAssignment() throws {
        _ = try openTabs("AB")
        KeyScheme.current = .mac
        XCTAssertEqual(try press(.control), "A", "Mac 方式")
        XCTAssertTrue(isLeftToMacOS, "Mac 方式")
        XCTAssertEqual(try press([.control, .shift]), "A", "Mac 方式")
        XCTAssertTrue(isLeftToMacOS, "Mac 方式")

        KeyScheme.current = .windows
        try assignControlTab(0)
        XCTAssertEqual(try press(.control), "A", "割り当てなし")
        XCTAssertTrue(isLeftToMacOS, "割り当てなし")

        try assignControlTab(Self.nextWindow)
        XCTAssertEqual(try press(.control), "B", "割り当てあり")
        XCTAssertFalse(isLeftToMacOS, "割り当てあり")
        XCTAssertEqual(sent, ["activateNextWindow:"], "割り当てあり")
    }

    /// 日本語入力などの変換の途中：切り替えない。未確定の文字もそのまま
    func testMarkedTextIsNotDisturbed() throws {
        let view = try openTabs("AB")[0].textView
        view.setMarkedText("かな", selectedRange: NSRange(location: 2, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
        XCTAssertEqual(try press(.control), "A")
        XCTAssertTrue(isLeftToMacOS)
        XCTAssertEqual(try press([.control, .shift]), "A")
        XCTAssertTrue(isLeftToMacOS)
        XCTAssertTrue(view.hasMarkedText())
        view.unmarkText()
        XCTAssertEqual(try press(.control), "B", "確定したあとは切り替わる")
        XCTAssertFalse(isLeftToMacOS)
    }

    /// 入力先が編集画面ではないとき（ツールバーの検索ボックス等の文字の欄）：キーはその欄に届き、タブは変わらない
    func testOtherFieldsAreNotAffected() throws {
        let window = try XCTUnwrap(openTabs("AB")[0].window)
        let field = NSTextField(frame: NSRect(x: 10, y: 10, width: 100, height: 22))
        window.contentView?.addSubview(field)
        let selector = #selector(NSResponder.keyDown(with:))
        typealias KeyDown = @convention(c) (AnyObject, Selector, NSEvent) -> Void
        var received = 0
        let spy = CallSpy(NSTextView.self, selector) { original in
            let block: @convention(block) (AnyObject, NSEvent) -> Void = { view, event in
                received += 1
                unsafeBitCast(original, to: KeyDown.self)(view, selector, event)
            }
            return CallSpy.block(block)
        }
        defer { spy.stop() }
        for flags: NSEvent.ModifierFlags in [.control, [.control, .shift]] {
            XCTAssertTrue(window.makeFirstResponder(field))
            XCTAssertTrue((window.firstResponder as? NSText)?.delegate === field, "欄に入力先がある")
            received = 0
            XCTAssertEqual(try press(flags), "A")
            XCTAssertEqual(received, 1, "欄に届く")
        }
        XCTAssertEqual(field.stringValue, "")
    }

    /// ⌃ のない Tab・⇧Tab は前と同じ（インデント・逆インデント）
    func testPlainTabIsUnchanged() throws {
        let tabs = try openTabs("AB"), view = tabs[0].textView
        view.setCaret(EditorPosition(line: 0, column: 0))
        XCTAssertEqual(try press([]), "A")
        XCTAssertEqual(view.document.text, "\tA\n")
        view.selectAll(nil)
        XCTAssertEqual(try press(.shift), "A")
        XCTAssertEqual(view.document.text, "A\n", "選択があるときの ⇧Tab は逆インデント（原版と同じ）")
    }
}
