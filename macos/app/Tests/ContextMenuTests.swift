// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge
import XCTest

/// 第 62 步：右クリックメニュー・カスタムメニュー1〜23・タブメニュー（カスタムメニュー24）・マクロ関数 CreateMenu の测试。
///
/// - Windows 版と同じ（ContextMenuSamples/expected/contextmenu.txt：CI の contextmenu-windows が Windows 版 sakura.exe v2.4.3 で
///   出したメニューを読んだ結果）。項目の文字（アクセスキー・キーの名前）・区切線・灰色・打勾・機能番号・サブメニュー、
///   右クリックの後のキャレットとコピーした文字（右ボタンでは選択範囲もキャレットも変わらない）
/// - 右ボタン・⌃クリック・タブの右クリック、項目がないときは出さない、主菜单の名前と灰色、カスタムメニューリスト、
///   CreateMenu の区切り方と印、選んだ番号
final class ContextMenuTests: XCTestCase {
    private var documents: [SakuraDocument] = []
    private var saved: [String: String] = [:]
    private var savedCustMenu: [String: String] = [:]
    private var savedPresent: ((NSMenu, NSPoint) -> Void)!
    private var pasteboard: NSPasteboard!
    private static let keys = ["bDispTabWnd", "bDispTabWndMultiWin", "bDispSTATUSBAR"]
    /// Mac 版にない機能（功能对照表で「不移植」：Windows のコマンドプロンプト・PowerShell）。Mac 版では灰色
    private static let notPorted: Set<Int> = [30197, 30198, 31456, 31457]

    override func setUpWithError() throws {
        _ = TestCore.home
        _ = NSApplication.shared
        for key in Self.keys { saved[key] = EditorCore.commonSetting(section: "Common", key: key) ?? "" }
        _ = EditorCore.setCommonSettings(["bDispTabWnd": "0", "bDispTabWndMultiWin": "1", "bDispSTATUSBAR": "1"], section: "Common")
        savedPresent = CustomMenus.present
        pasteboard = NSPasteboard(name: NSPasteboard.Name("jp.sakura-editor.contextmenu-tests.\(UUID().uuidString)"))
        TabGroup.resetGroups()
    }

    override func tearDown() {
        CustomMenus.present = savedPresent
        for document in documents { document.close() }
        documents = []
        if !savedCustMenu.isEmpty { _ = EditorCore.setCommonSettings(savedCustMenu, section: "CustMenu") }
        _ = EditorCore.setCommonSettings(saved, section: "Common")
        NotificationCenter.default.post(name: WindowBarSettings.didChangeNotification, object: nil)
        TabGroup.sync()
        pasteboard.releaseGlobally()
    }

    private static var samples: URL {
        Bundle(for: ContextMenuTests.self).url(forResource: "ContextMenuSamples", withExtension: nil)!
    }

    private func open(_ name: String) throws -> EditorWindowController {
        let document = try SakuraDocument(contentsOf: Self.samples.appendingPathComponent(name), ofType: "public.plain-text")
        NSDocumentController.shared.addDocument(document)
        document.makeWindowControllers()
        documents.append(document)
        let controller = try XCTUnwrap(document.editorWindowController)
        controller.textView.pasteboard = pasteboard
        return controller
    }

    private func untitled(_ text: String = "") throws -> EditorWindowController {
        let document = SakuraDocument()
        NSDocumentController.shared.addDocument(document)
        document.makeWindowControllers()
        documents.append(document)
        let controller = try XCTUnwrap(document.editorWindowController)
        controller.textView.pasteboard = pasteboard
        if !text.isEmpty { controller.textView.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0)) }
        return controller
    }

    /// メニューを出す代わりに覚える（choose があればその項目を選ぶ）
    private func capture(choose: ((NSMenu) -> Void)? = nil) -> () -> [NSMenu] {
        var menus: [NSMenu] = []
        CustomMenus.present = { menu, _ in
            menus.append(menu)
            choose?(menu)
        }
        return { menus }
    }

    /// 共通設定の [CustMenu] を custmenu.txt の値に（tearDown で戻す）
    private func applyCustMenuSample() throws {
        let text = try String(contentsOf: Self.samples.appendingPathComponent("custmenu.txt"), encoding: .utf8)
        var values: [String: String] = [:]
        for line in text.split(separator: "\n") where !line.hasPrefix("#") {
            guard let eq = line.firstIndex(of: "=") else { continue }
            values[String(line[..<eq])] = String(line[line.index(after: eq)...])
        }
        for key in values.keys where savedCustMenu[key] == nil {
            savedCustMenu[key] = EditorCore.commonSetting(section: "CustMenu", key: key) ?? ""
        }
        XCTAssertTrue(EditorCore.setCommonSettings(values, section: "CustMenu"))
    }

    private func caretText(_ controller: EditorWindowController) throws -> String {
        controller.updateWindowBars()
        let bar = try XCTUnwrap(controller.statusBar)
        let numbers = bar.text(.rowCol).split(whereSeparator: { !$0.isNumber })
        return numbers.count >= 2 ? "\(numbers[0]),\(numbers[1])" : "?(\(bar.text(.rowCol)))"
    }

    private func escaped(_ s: String) -> String {
        s.replacingOccurrences(of: "\r", with: "\\r").replacingOccurrences(of: "\n", with: "\\n")
    }

    /// Mac 版にない機能の行の [grayed] を外す（Windows 版では使える。Mac 版では主菜单と同じく灰色）
    private func ignoringNotPorted(_ lines: [String]) -> [String] {
        lines.map { line in
            guard let hash = line.range(of: " #", options: .backwards), let code = Int(line[hash.upperBound...]),
                  Self.notPorted.contains(code) else { return line }
            return line.replacingOccurrences(of: " [grayed]", with: "")
        }
    }

    /// 本物の右ボタン（押して離す）のイベント
    private func rightClick(_ view: NSView, modifiers: NSEvent.ModifierFlags = []) throws {
        let window = try XCTUnwrap(view.window)
        let point = view.convert(NSPoint(x: view.bounds.midX, y: 30), to: nil)
        for type in [NSEvent.EventType.rightMouseDown, .rightMouseUp] {
            let event = try XCTUnwrap(NSEvent.mouseEvent(with: type, location: point, modifierFlags: modifiers, timestamp: 0,
                                                         windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                                                         clickCount: 1, pressure: 1))
            if type == .rightMouseDown { view.rightMouseDown(with: event) } else { view.rightMouseUp(with: event) }
        }
    }

    // MARK: - Windows 版と同じ

    func testSameAsWindows() throws {
        var out: [String] = []

        // 1. 右クリック：選択なし・選択の外・選択の中・Shift＋選択の外（右ボタンでは選択範囲もキャレットも変わらない）
        let rcases: [(String, Bool, NSEvent.ModifierFlags)] = [
            ("rmenu-noselect", false, []), ("rmenu-outside", true, []), ("rmenu-inside", true, []), ("rmenu-shift-outside", true, .shift),
        ]
        for (name, select, flags) in rcases {
            out.append("== \(name)")
            let controller = try open("sample.txt")
            let view = controller.textView
            view.setClipboard("clip")
            view.moveToBeginningOfDocument(nil)
            for _ in 0..<3 { view.moveDown(nil) }
            for _ in 0..<2 { view.moveRight(nil) }
            if select {
                view.moveToBeginningOfDocument(nil)
                view.moveDownAndModifySelection(nil)
                view.moveDownAndModifySelection(nil)
            }
            let menus = capture()
            try rightClick(view, modifiers: flags)
            XCTAssertEqual(menus().count, 1, name)
            if let menu = menus().first { out += CustomMenus.dump(menu) }
            out.append("caret=\(try caretText(controller))")
            _ = CommandTable.perform(30602, from: view)	// Ctrl+C
            out.append("clip=\(escaped(pasteboard.string(forType: .string) ?? ""))")
            documents.removeLast().close()
        }

        // 2. タブメニュー：sample.txt と sample2.txt を開き、sample.txt のタブを右クリック
        out.append("== tab")
        _ = EditorCore.setCommonSettings(["bDispTabWnd": "1", "bDispTabWndMultiWin": "0"], section: "Common")
        NotificationCenter.default.post(name: WindowBarSettings.didChangeNotification, object: nil)
        let first = try open("sample.txt")
        let second = try open("sample2.txt")
        TabGroup.activate(ObjectIdentifier(second))
        second.updateWindowBars()
        let tabBar = try XCTUnwrap(second.tabBarView)
        tabBar.layoutSubtreeIfNeeded()
        let tabMenus = capture()
        let rect = try XCTUnwrap(tabBar.tabRects.first)
        let window = try XCTUnwrap(tabBar.window)
        let location = tabBar.convert(NSPoint(x: rect.midX, y: rect.midY), to: nil)
        for type in [NSEvent.EventType.rightMouseDown, .rightMouseUp] {
            let event = try XCTUnwrap(NSEvent.mouseEvent(with: type, location: location, modifierFlags: [], timestamp: 0,
                                                         windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                                                         clickCount: 1, pressure: 1))
            if type == .rightMouseDown { tabBar.rightMouseDown(with: event) } else { tabBar.rightMouseUp(with: event) }
        }
        XCTAssertEqual(tabMenus().count, 1)
        if let menu = tabMenus().first {
            out += CustomMenus.dump(menu)
            // メニューの宛先（右クリックしたタブの窓口）
            let target = menu.items.compactMap { ($0.representedObject as? CustomMenus.Info)?.view }.first
            XCTAssertTrue(target === first.textView)
            out.append("active=\(target.map { URL(fileURLWithPath: $0.document.path).lastPathComponent } ?? "")")
        }
        documents.forEach { $0.close() }
        documents = []
        _ = EditorCore.setCommonSettings(["bDispTabWnd": "0", "bDispTabWndMultiWin": "1"], section: "Common")
        NotificationCenter.default.post(name: WindowBarSettings.didChangeNotification, object: nil)

        // 3. カスタムメニュー1（custmenu.txt の設定）
        out.append("== custmenu1")
        try applyCustMenuSample()
        let custom = try open("sample.txt")
        let customMenus = capture()
        _ = CommandTable.perform(31501, from: custom.textView)
        XCTAssertEqual(customMenus().count, 1)
        if let menu = customMenus().first { out += CustomMenus.dump(menu) }
        documents.removeLast().close()

        // 4. マクロ関数 CreateMenu
        let macroView = try untitled("text").textView
        let cases = try String(contentsOf: Self.samples.appendingPathComponent("createmenu.txt"), encoding: .utf8)
            .split(separator: "\n").map(String.init).filter { !$0.isEmpty && !$0.hasPrefix("#") }
        for line in cases {
            let f = line.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
            out.append("== createmenu \(f[0])")
            let menus = capture { menu in
                guard f[2].hasPrefix("click:") else { return }
                var current = menu
                let path = f[2].dropFirst("click:".count).split(separator: "/").map(String.init)
                for (i, title) in path.enumerated() {
                    guard let index = current.items.firstIndex(where: { $0.title == title }) else { return XCTFail(line) }
                    if i == path.count - 1 {
                        current.performActionForItem(at: index)
                    } else if let sub = current.items[index].submenu {
                        current = sub
                    }
                }
            }
            let result = MacroHost.handleFunction(MacroHost.Code.createMenu, [.int(0), .string(f[1])], view: macroView)
            if let menu = menus().first { out += CustomMenus.dump(menu) }
            out.append("result=\(result?.intValue ?? -1)")
        }

        let actual = ignoringNotPorted(out).joined(separator: "\n") + "\n"
        let expectedLines = try String(contentsOf: Self.samples.appendingPathComponent("expected/contextmenu.txt"), encoding: .utf8)
            .split(separator: "\n", omittingEmptySubsequences: false).map(String.init).dropLast()
        let expected = ignoringNotPorted(Array(expectedLines)).joined(separator: "\n") + "\n"
        XCTAssertEqual(actual, expected)
        if actual != expected {
            // 違う行を見やすく
            let a = actual.split(separator: "\n", omittingEmptySubsequences: false)
            let e = expected.split(separator: "\n", omittingEmptySubsequences: false)
            for i in 0..<max(a.count, e.count) where (i < a.count ? a[i] : "") != (i < e.count ? e[i] : "") {
                print("contextmenu diff line \(i + 1): mac=\(i < a.count ? String(a[i]) : "") windows=\(i < e.count ? String(e[i]) : "")")
            }
        }
    }

    /// Mac 版にない機能は不移植のものだけ（ほかは全部 Mac 版で使える）
    func testOnlyNotPortedFunctionsAreMissing() throws {
        let text = try String(contentsOf: Self.samples.appendingPathComponent("expected/contextmenu.txt"), encoding: .utf8)
        var missing: Set<Int> = []
        for line in text.split(separator: "\n") where !line.hasPrefix("== createmenu") {
            guard let hash = line.range(of: " #", options: .backwards), let code = Int(line[hash.upperBound...]), code > 30000 else { continue }
            if CommandTable.selector(for: code) == nil { missing.insert(code) }
        }
        XCTAssertEqual(missing, Self.notPorted)
    }

    // MARK: - マウス

    /// ⌃クリックも右クリック（macOS の決まり）。キャレット・選択範囲は変わらない
    func testControlClickIsRightClick() throws {
        let controller = try untitled("abc\ndef\n")
        let view = controller.textView
        view.moveToBeginningOfDocument(nil)
        view.moveRightAndModifySelection(nil)
        let before = view.selectedRange()
        let menus = capture()
        let window = try XCTUnwrap(view.window)
        let point = view.convert(NSPoint(x: view.bounds.midX, y: view.bounds.maxY - 5), to: nil)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseDragged, .leftMouseUp] {
            let event = try XCTUnwrap(NSEvent.mouseEvent(with: type, location: point, modifierFlags: .control, timestamp: 0,
                                                         windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                                                         clickCount: 1, pressure: 1))
            switch type {
            case .leftMouseDown: view.mouseDown(with: event)
            case .leftMouseDragged: view.mouseDragged(with: event)
            default: view.mouseUp(with: event)
            }
        }
        XCTAssertEqual(menus().count, 1)
        XCTAssertEqual(view.selectedRange(), before)
        // ふつうのクリックはメニューを出さない
        let plain = try XCTUnwrap(NSEvent.mouseEvent(with: .leftMouseDown, location: point, modifierFlags: [], timestamp: 0,
                                                     windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                                                     clickCount: 1, pressure: 1))
        view.mouseDown(with: plain)
        view.mouseUp(with: plain)
        XCTAssertEqual(menus().count, 1)
        XCTAssertNotEqual(view.selectedRange(), before)
        XCTAssertNil(view.menu(for: plain), "AppKit のメニューは出さない")
    }

    /// 右クリックの機能は共通設定『キー割り当て』の「右クリック」（Alt＋右クリックは初期設定で何もしない）
    func testRightClickFunctionFromKeyBinding() throws {
        let view = try untitled("abc").textView
        let menus = capture()
        view.rightButtonUp(flags: [])
        view.rightButtonUp(flags: .command)		// Ctrl
        view.rightButtonUp(flags: [.command, .shift])
        XCTAssertEqual(menus().count, 3)
        XCTAssertEqual(EditorCore.command(forMouseButton: 1, modifiers: EditorTextView.mouseModifiers(.option)), 0)
        view.rightButtonUp(flags: .option)
        XCTAssertEqual(menus().count, 3)
    }

    // MARK: - カスタムメニュー

    /// 項目がないカスタムメニューは出さない（原版 Command_CUSTMENU）。主菜单では灰色、名前は Custmenu2Name
    func testEmptyCustomMenu() throws {
        try applyCustMenuSample()
        let view = try untitled("abc").textView
        let menus = capture()
        _ = CommandTable.perform(31504, from: view)		// カスタムメニュー4：項目なし
        XCTAssertEqual(menus().count, 0)
        _ = CommandTable.perform(31503, from: view)		// Sub3
        XCTAssertEqual(menus().count, 1)
        XCTAssertEqual(menus().first?.items.map(\.title), ["すべて選択(A)"])

        let item = NSMenuItem(title: "x", action: #selector(EditorTextView.customMenuCommand(_:)), keyEquivalent: "")
        item.tag = 31504
        XCTAssertEqual(view.validateCustomMenuItem(item), false)
        XCTAssertEqual(item.title, "メニュー4")
        item.tag = 31501
        XCTAssertEqual(view.validateCustomMenuItem(item), true)
        XCTAssertEqual(item.title, "マイメニュー")
    }

    /// 選んだ項目の機能を実行する。サブメニューにしないカスタムメニューの項目はそのメニューを出す
    func testChoosingItemRunsFunction() throws {
        try applyCustMenuSample()
        let view = try untitled("abc\ndef").textView
        view.moveToEndOfDocument(nil)
        var count = 0
        CustomMenus.present = { menu, _ in
            count += 1
            if count == 1, let i = menu.items.firstIndex(where: { $0.title == "Sub3(N)" }) {
                menu.performActionForItem(at: i)	// カスタムメニュー3 を出す
            } else if count == 2, let i = menu.items.firstIndex(where: { $0.title == "すべて選択(A)" }) {
                menu.performActionForItem(at: i)
            }
        }
        _ = CommandTable.perform(31501, from: view)
        XCTAssertEqual(count, 2)
        XCTAssertEqual(view.selectedRange(), NSRange(location: 0, length: 7))
    }

    /// Mac のメニューの文字：「&」を取り、キーは菜单の快捷键（⌘X 等）
    func testMacTitlesAndKeyEquivalents() throws {
        let view = try untitled("abc").textView
        let menus = capture()
        view.rightButtonUp(flags: [])
        let menu = try XCTUnwrap(menus().first)
        let cut = try XCTUnwrap(menu.items.first { $0.tag == 30601 })
        XCTAssertEqual(cut.title, "切り取り(T)")
        XCTAssertEqual(cut.keyEquivalent, KeyCommands.menuKeyEquivalent(for: 30601)?.key ?? "")
        XCTAssertEqual(CustomMenus.macTitle("A&&B(&X)\tCtrl+X"), "A&B(X)")
    }

    /// ツール > カスタムメニュー：項目のある右クリックメニュー・カスタムメニュー（原版 F_CUSTMENU_LIST）。開くたびに作り直す
    func testCustomMenuList() throws {
        try applyCustMenuSample()
        let view = try untitled("abc").textView
        _ = view
        let menu = NSMenu()
        menu.addItem(CustomMenuListUpdater.placeholder())
        CustomMenuListUpdater.shared.menuNeedsUpdate(menu)
        let titles = menu.items.filter { !$0.isHidden }.map(\.title)
        XCTAssertTrue(titles.contains("右クリックメニュー"))
        XCTAssertTrue(titles.contains("マイメニュー"))
        XCTAssertTrue(titles.contains("メニュー2"))
        XCTAssertTrue(titles.contains("Sub3"))
        XCTAssertFalse(titles.contains("メニュー4"), "項目なし")
        CustomMenuListUpdater.shared.menuNeedsUpdate(menu)
        XCTAssertEqual(menu.items.filter { !$0.isHidden }.map(\.title), titles, "二重にならない")
    }

    // MARK: - CreateMenu

    func testCreateMenuTokens() {
        XCTAssertEqual(MacroMenu.tokens("a,b,,c"), ["a", "b", "c"])
        XCTAssertEqual(MacroMenu.tokens("\"x,y\",z"), ["\"x,y\"", "z"])
        XCTAssertEqual(MacroMenu.tokens(",,"), [])
    }

    /// マクロから：JScript の Editor.CreateMenu。選ばなければ 0
    func testCreateMenuFromMacro() throws {
        let view = try untitled("abc").textView
        CustomMenus.present = { menu, _ in
            if let i = menu.items.firstIndex(where: { $0.title == "B" }) { menu.performActionForItem(at: i) }
        }
        XCTAssertEqual(MacroHost.handleFunction(MacroHost.Code.createMenu, [.int(1), .string("A,B")], view: view), .int(2))
        CustomMenus.present = { _, _ in }
        XCTAssertEqual(MacroHost.handleFunction(MacroHost.Code.createMenu, [.int(0), .string("A,B")], view: view), .int(0))
        XCTAssertNil(MacroHost.handleFunction(MacroHost.Code.createMenu, [.int(0)], view: view), "引数が足りない")
    }
}
