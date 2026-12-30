// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge
import ObjectiveC
import XCTest

/// 第 9 次全面测试：設定画面・ダイアログ・ヘルプ・ツールバー
final class FullRetest9DialogTests: FullRetest9TestCase {

    private var core: CoreCommonSettingsStore { CoreCommonSettingsStore() }

    /// 「共通設定」の 1 ページ（本物の核心の設定）
    private func common(_ dialog: String) throws -> (window: CommonSettingsWindowController, page: PropPage) {
        let window = try XCTUnwrap(CommonSettingsWindowController(store: core, page: 0))
        let index = try XCTUnwrap(window.dialogs.pages.firstIndex { $0.dialog == dialog }, dialog)
        window.showPage(index)
        return (window, window.page(index))
    }

    private func type(_ dialog: String, _ typeIndex: Int = 1) throws -> (window: TypeSettingsWindowController, page: PropPage) {
        let window = try XCTUnwrap(TypeSettingsWindowController(store: core, typeIndex: typeIndex, page: 0))
        let index = try XCTUnwrap(window.dialogs.pages.firstIndex { $0.dialog == dialog }, dialog)
        window.showPage(index)
        return (window, window.page(index))
    }

    /// 欄に打った
    private func write(_ text: String, in id: String, _ page: PropPage) throws {
        let field = try XCTUnwrap(page.control(id) as? NSTextField, id)
        field.stringValue = text
        page.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: field))
    }

    private func choose(_ index: Int, in id: String, _ page: PropPage) throws {
        let popup = try XCTUnwrap(page.control(id) as? NSPopUpButton, id)
        popup.selectItem(at: index)
        popup.sendAction(popup.action, to: popup.target)
    }

    /// 窓口に入れて見えるようにする
    private func panel(_ view: NSView) -> NSPanel {
        let panel = NSPanel(contentRect: NSRect(origin: NSPoint(x: 200, y: 200), size: view.frame.size), styleMask: [.titled], backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.contentView = view
        panel.orderFront(nil)
        restore { panel.orderOut(nil) }
        return panel
    }

    // MARK: - D43・A16：「共通設定」と「タイプ別設定」の両方で強調キーワードを変える

    func testKeywordPageKeepsWordsAddedElsewhere() throws {
        keepSettings()
        func words() -> [String] { EditorKeywordSetEditor()?.keywords(ofSet: 0) ?? [] }
        let settings = try common("IDD_PROP_KEYWORD").window
        // 開いている間に、「タイプ別設定 > カラー > 共通設定...」で 1 語足して OK
        let dialog = try XCTUnwrap(KeywordSettingsDialog(tempSets: Array(repeating: -1, count: 10), typeIndex: 1, typeName: "C/C++", typeExts: "c,cpp"))
        _ = dialog.logic.editor?.addKeyword("retest9_word", toSet: 0)
        dialog.apply()
        XCTAssertTrue(words().contains("retest9_word"))
        settings.ok(nil)	// こちらでは何も変えていない
        XCTAssertTrue(words().contains("retest9_word"), "先に足した語が消えない")
    }

    /// 見る組を選んだだけなら、その番号だけを書く（開いている間に足した組は残る）
    func testLookingAtAnotherKeywordSetKeepsSetsAddedElsewhere() throws {
        keepSettings()
        func names() -> [String] { EditorKeywordSetEditor().map { e in (0 ..< e.setCount).map { e.name(ofSet: $0) } } ?? [] }
        let before = names()
        XCTAssertGreaterThan(before.count, 3)
        let (settings, page) = try common("IDD_PROP_KEYWORD")
        try choose(2, in: "IDC_COMBO_SET", page)
        let dialog = try XCTUnwrap(KeywordSettingsDialog(tempSets: Array(repeating: -1, count: 10), typeIndex: 1, typeName: "C/C++", typeExts: "c,cpp"))
        XCTAssertEqual(dialog.logic.editor?.addSet("retest9_set"), true)
        dialog.apply()
        XCTAssertEqual(names(), before + ["retest9_set"])
        settings.ok(nil)
        XCTAssertEqual(names(), before + ["retest9_set"], "先に足した組が消えない")
        XCTAssertEqual(EditorKeywordSetEditor()?.currentSet, 2, "選んだ組は覚える")
    }

    /// 足した組をすぐ消した（何も書かない）：開いているタイプ別設定の、ほかの窓口が足した同じ番号の組の指定はそのまま
    func testRemovedKeywordSetsOnlyWhenTheyAreWritten() throws {
        keepSettings()
        let saved = (CommonSettingsPages.input, CommonSettingsPages.confirm)
        defer { (CommonSettingsPages.input, CommonSettingsPages.confirm) = saved }
        CommonSettingsPages.input = { _, _, _, _ in "retest9_new" }
        CommonSettingsPages.confirm = { _ in true }
        let count = try XCTUnwrap(EditorKeywordSetEditor()).setCount
        let (settings, page) = try common("IDD_PROP_KEYWORD"), logic = try XCTUnwrap(settings.loadedPages.lazy.compactMap { $0.logic as? KeywordSettingsPage }.first)
        func removed() -> [Int] {
            logic.getData(page, settings.values)
            return settings.values.removedKeywordSets
        }
        page.onButton?("IDC_BUTTON_ADDSET")
        XCTAssertEqual(logic.editor?.setCount, count + 1)
        page.onButton?("IDC_BUTTON_DELSET")
        XCTAssertEqual(logic.editor?.setCount, count)
        XCTAssertEqual(removed(), [], "足して消しただけなら、番号は変わらない")
        try choose(1, in: "IDC_COMBO_SET", page)
        page.onButton?("IDC_BUTTON_DELSET")
        XCTAssertEqual(removed(), [count, 1], "消した組を書くときは、消した順に全部")
        settings.cancel(nil)
    }

    /// 変えて、別のページを見て、戻ってから元に戻した変更は、書かない
    func testUndoneKeywordChangeIsNotSaved() throws {
        keepSettings()
        func state() -> [String: String] { EditorKeywordSetEditor()?.iniValues ?? [:] }
        let before = state()
        let (settings, page) = try common("IDD_PROP_KEYWORD"), index = settings.currentIndex, id = "IDC_CHECK_KEYWORDCASE"
        let button = try XCTUnwrap(page.control(id) as? NSButton), old = button.state
        button.performClick(nil)
        XCTAssertNotEqual(button.state, old)
        settings.showPage(0)
        settings.showPage(index)
        button.performClick(nil)
        XCTAssertEqual(button.state, old)
        settings.ok(nil)
        XCTAssertEqual(state(), before, "元に戻したので、変わらない")
        // 戻さなければ、別のページを見てから OK しても残る
        let (again, second) = try common("IDD_PROP_KEYWORD")
        try XCTUnwrap(second.control(id) as? NSButton).performClick(nil)
        again.showPage(0)
        again.ok(nil)
        XCTAssertNotEqual(state(), before)
    }

    // MARK: - D78：「参照」で選んだ、欄に入らない長さのパス

    func testLongPathsAreRefusedNotCut() throws {
        let long = "/" + Array(repeating: String(repeating: "深", count: 60), count: 5).joined(separator: "/") + "/words.kwd"
        XCTAssertGreaterThan(long.utf16.count, 259)
        let saved = (TypeSettingsPages.chooseFile, CommonSettingsPages.chooseFolder)
        defer { (TypeSettingsPages.chooseFile, CommonSettingsPages.chooseFolder) = saved }
        var path = long
        TypeSettingsPages.chooseFile = { _, _, _ in path }
        CommonSettingsPages.chooseFolder = { _, _ in path }
        func check(_ page: PropPage, _ button: String, _ field: String, folder: Bool = false) {
            page.setText(field, "/old/file")
            messages = []
            path = long
            page.onButton?(button)
            XCTAssertEqual(messages.count, 1, "\(field)：知らせる \(messages)")
            XCTAssertEqual(page.text(field), "/old/file", "\(field)：切れたパスにしない")
            messages = []
            path = "/new/file"
            page.onButton?(button)
            XCTAssertEqual(messages, [])
            XCTAssertEqual(page.text(field), folder ? "/new/file/" : "/new/file", field)
        }
        check(try type("IDD_PROP_SUPPORT").page, "IDC_BUTTON_HOKANFILE_REF", "IDC_EDIT_HOKANFILE")
        check(try type("IDD_PROP_SCREEN").page, "IDC_BUTTON_RULEFILE_REF", "IDC_EDIT_OUTLINERULEFILE")
        check(try type("IDD_PROP_WINDOW").page, "IDC_BUTTON_BACKIMG_PATH_SEL", "IDC_EDIT_BACKIMG_PATH")
        check(try common("IDD_PROP_EDIT").page, "IDC_BUTTON_FILEOPENDIR", "IDC_EDIT_FILEOPENDIR")
        check(try common("IDD_PROP_HELPER").page, "IDC_BUTTON_OPENMDICT", "IDC_EDIT_MIGEMO_DICT")
        check(try type("IDD_PROP_KEYHELP").page, "IDC_BUTTON_KEYHELP_REF", "IDC_EDIT_KEYHELP")
        let macro = try common("IDD_PROP_MACRO").page
        check(macro, "IDC_MACRODIRREF", "IDC_MACRODIR", folder: true)
        for (count, fits) in [(258, true), (259, false)] {	// 最後の「/」も入れて 259 字まで（原版 szDir[_MAX_PATH]）
            messages = []
            macro.setText("IDC_MACRODIR", "/old")
            path = "/" + String(repeating: "m", count: count - 1)
            macro.onButton?("IDC_MACRODIRREF")
            XCTAssertEqual(macro.text("IDC_MACRODIR"), fits ? path : "/old", "\(count) 字（最後の「/」は、258 字まで読む欄の外。設定に書くときに付く）")
            XCTAssertEqual(messages.count, fits ? 0 : 1, "\(count) 字")
        }
        // ファイルツリー設定
        let tree = try XCTUnwrap(FileTreeDialogController(typeIndex: 0, folder: workDir.path)), page = tree.page
        let savedPanels = (GrepDialogController.chooseFolderPanel, FileTreeDialogController.chooseFiles)
        defer { (GrepDialogController.chooseFolderPanel, FileTreeDialogController.chooseFiles) = savedPanels }
        GrepDialogController.chooseFolderPanel = { _, _ in URL(fileURLWithPath: path) }
        check(page, "IDC_BUTTON_REF1", "IDC_EDIT_DEFINI")
        for kind in ["IDC_RADIO_GREP", "IDC_RADIO_FILE"] {
            for id in ["IDC_RADIO_GREP", "IDC_RADIO_FILE", "IDC_RADIO_FOLDER"] { page.setChecked(id, id == kind) }
            check(page, "IDC_BUTTON_REF2", "IDC_EDIT_PATH")
        }
        path = "/" + String(repeating: "%", count: 140)	// 「%%」にすると入らない
        messages = []
        page.onButton?("IDC_BUTTON_REF2")
        XCTAssertEqual([messages.count, page.text("IDC_EDIT_PATH").count], [1, 9])
        let count = tree.treeItems().count
        FileTreeDialogController.chooseFiles = { _ in ["/ok.txt", long] }
        page.onButton?("IDC_BUTTON_FILEADD")
        XCTAssertEqual([messages.count, tree.treeItems().count], [2, count], "ファイル挿入：切れたパスを入れない")
        FileTreeDialogController.chooseFiles = { _ in ["/ok.txt", "/100%.txt"] }
        page.onButton?("IDC_BUTTON_FILEADD")
        XCTAssertEqual(tree.treeItems().map(\.path).filter { $0.hasSuffix(".txt") }, ["/ok.txt", "/100%%.txt"])
        XCTAssertEqual(messages.count, 2)
    }

    // MARK: - B29：「マクロ」のページの変更が全部残る

    func testMacroPageKeepsEveryChange() throws {
        keepSettings()
        func edit(_ body: (PropPage) throws -> Void) throws {
            let (window, page) = try common("IDD_PROP_MACRO")
            try body(page)
            window.ok(nil)
        }
        func rows() throws -> [[String]] {
            let (window, page) = try common("IDD_PROP_MACRO")
            defer { window.cancel(nil) }
            return try Array(XCTUnwrap(page.list("IDC_MACROLIST")).rows.prefix(4))
        }
        func register(_ page: PropPage, _ number: Int, _ name: String, _ file: String, opened: Bool = false, save: Bool = false, reload: Bool = false) {
            page.select("IDC_COMBO_MACROID", number)
            page.setText("IDC_MACRONAME", name)
            page.setText("IDC_MACROPATH", file)
            page.setChecked("IDC_CHECK_RELOADWHENEXECUTE", reload)
            page.setChecked("IDC_CHECK_MacroOnOpened", opened)
            page.setChecked("IDC_CHECK_MacroOnSave", save)
            page.onButton?("IDC_MACRO_REG")
        }
        try edit { register($0, 1, "一", "one.js", reload: true); register($0, 2, "二", "two.js") }
        XCTAssertEqual(try rows()[1], ["1", "一", "one.js", "on", ""], "新しく登録")
        XCTAssertEqual(try rows()[2], ["2", "二", "two.js", "off", ""], "新しく登録")
        try edit {
            register($0, 1, "一の二", "one2.js", opened: true)
            register($0, 3, "", "three.js", save: true)
            try write("7", in: "IDC_MACROCANCELTIMER", $0)
        }
        XCTAssertEqual(try rows()[1], ["1", "一の二", "one2.js", "off", "O"], "登録したものの名前・ファイル・読み込みなおす・自動実行を変える")
        XCTAssertEqual(try rows()[3], ["3", "", "three.js", "off", "S"], "名前のない登録")
        XCTAssertEqual(EditorCore.commonSetting(section: "Macro", key: "nMacroCancelTimer"), "7")
        try edit { register($0, 2, "", ""); register($0, 1, "一の二", "one2.js") }
        XCTAssertEqual(try rows()[2], ["2", "", "", "off", ""], "消す")
        XCTAssertEqual(try rows()[1], ["1", "一の二", "one2.js", "off", ""], "自動実行をやめる")
        try edit { register($0, 2, "また", "again.js") }
        XCTAssertEqual(try rows()[2], ["2", "また", "again.js", "off", ""], "消した番号にもう一度")
    }

    // MARK: - B35・C48・D63：モーダルのダイアログの中のメニュー・フォントの選択

    func testMenusAndFontPanelWorkWhileModal() throws {
        // macOS はモーダルの間、送る先がこれに答えないと、メニューの項目を灰色にして、changeFont も送らない
        let answer = Selector(("worksWhenModal"))
        XCTAssertTrue(FontPicker.instancesRespond(to: answer), "設定画面のフォントの選択")
        let tree = try XCTUnwrap(FileTreeDialogController(typeIndex: 0, folder: workDir.path)), window = panel(tree.page.view), menu = tree.makePathMenu()
        var enabled: [Bool] = []
        let timer = Timer(timeInterval: 0.05, repeats: false) { _ in
            menu.update()
            enabled = menu.items.filter { !$0.isSeparatorItem }.map(\.isEnabled)
            NSApp.stopModal()
        }
        RunLoop.main.add(timer, forMode: .modalPanel)
        NSApp.runModal(for: window)
        XCTAssertGreaterThan(enabled.count, 3)
        XCTAssertFalse(enabled.contains(false), "ファイルツリー設定の「▼」の項目が選べる：\(enabled)")
    }

    func testHelpTopicMenuIsBelowTheSelectedRowAndUsable() throws {
        let book = try XCTUnwrap(HelpBook.shared, "HelpTopics.json"), help = HelpWindowController(book: book)
        help.showWindow(nil)
        help.selectTab(.index)
        restore { help.close() }
        help.window?.contentView?.layoutSubtreeIfNeeded()
        let several = book.index.filter { $0.topics.count > 1 }
        XCTAssertFalse(several.isEmpty, "説明が 2 つ以上ある語")
        for entry in several {
            _ = help.selectIndex(matching: entry.keyword)
            guard help.selectedIndexKeyword == entry.keyword else { continue }
            MenuStub.shown = []
            MenuStub.run { help.showIndexTopic(nil) }
            let shown = try XCTUnwrap(MenuStub.shown.first, entry.keyword)
            XCTAssertEqual(shown.menu.items.count, entry.topics.count)
            XCTAssertTrue(shown.worksWhenModal, "\(entry.keyword)：モーダルのダイアログから開いたヘルプでも選べる")
            let table = try XCTUnwrap(shown.view as? NSTableView), row = table.rect(ofRow: table.selectedRow)
            XCTAssertTrue(table.visibleRect.insetBy(dx: 0, dy: -1).contains(NSPoint(x: table.visibleRect.midX, y: shown.place.y)), "\(entry.keyword)：一覧の見えている所に出る（\(shown.place)、\(table.visibleRect)）")
            XCTAssertEqual(shown.place.y, row.maxY, accuracy: 1, "\(entry.keyword)：選んだ行のすぐ下")
        }
    }

    // MARK: - D59：ダイアログから開いたヘルプを閉じたら、そのダイアログに戻る

    func testClosingHelpReturnsToTheDialog() throws {
        final class Dialog: NSPanel {
            var shown = 0
            override func makeKeyAndOrderFront(_ sender: Any?) { shown += 1; super.makeKeyAndOrderFront(sender) }
        }
        let help = HelpWindowController(book: try XCTUnwrap(HelpBook.shared, "HelpTopics.json"))
        let dialog = Dialog(contentRect: NSRect(x: 100, y: 100, width: 300, height: 200), styleMask: [.titled], backing: .buffered, defer: false)
        dialog.isReleasedWhenClosed = false
        dialog.orderFront(nil)
        defer { KeyWindowStub.stop(); dialog.orderOut(nil) }
        KeyWindowStub.start(dialog)
        NSApp.retest9_exchangeKeyWindow()
        defer { NSApp.retest9_exchangeKeyWindow() }
        help.show(path: "HLP000001.html")
        KeyWindowStub.start(try XCTUnwrap(help.window))	// ヘルプが手前になった
        dialog.shown = 0
        help.window?.performClose(nil)
        spin(0.05)
        XCTAssertEqual(dialog.shown, 1, "ヘルプを閉じたら、開いたダイアログを手前に")
        // ヘルプを開いた後でほかの窓口を使って、ヘルプに戻ってから閉じた：そのとき使っていた窓口のまま
        let other = Dialog(contentRect: NSRect(x: 150, y: 150, width: 300, height: 200), styleMask: [.titled], backing: .buffered, defer: false)
        other.isReleasedWhenClosed = false
        other.orderFront(nil)
        defer { other.orderOut(nil) }
        KeyWindowStub.start(dialog)
        help.show(path: "HLP000001.html")
        NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: other)
        KeyWindowStub.start(try XCTUnwrap(help.window))
        (dialog.shown, other.shown) = (0, 0)
        help.window?.performClose(nil)
        spin(0.05)
        XCTAssertEqual([dialog.shown, other.shown], [0, 1], "最後に使っていたダイアログ")
        // 編集の窓口を使っていたなら、AppKit に任せる（前に使っていた窓口を手前に出さない）
        let first = try XCTUnwrap(controller(open("first.txt", "1\n").0).window), second = try XCTUnwrap(controller(open("second.txt", "2\n").0).window)
        KeyWindowStub.start(first)
        help.show(path: "HLP000001.html")
        NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: second)
        KeyWindowStub.start(try XCTUnwrap(help.window))
        second.orderFront(nil)
        help.window?.orderFront(nil)
        help.window?.performClose(nil)
        spin(0.05)
        XCTAssertTrue(NSApp.orderedWindows.first { $0 is EditorWindow } === second, "開いた窓口（1 つ目）が手前に出ない")
        // ヘルプから印刷した（シートは、閉じるときにはもうない）：開いたダイアログを手前に
        let sheet = Dialog(contentRect: NSRect(x: 0, y: 0, width: 200, height: 100), styleMask: [.titled], backing: .buffered, defer: false)
        KeyWindowStub.start(dialog)
        help.show(path: "HLP000001.html")
        NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: sheet)
        KeyWindowStub.start(try XCTUnwrap(help.window))
        (dialog.shown, sheet.shown) = (0, 0)
        help.window?.performClose(nil)
        spin(0.05)
        XCTAssertEqual([dialog.shown, sheet.shown], [1, 0], "印刷した後も、開いたダイアログを手前に")
        // ダイアログがもう閉じていれば何もしない
        KeyWindowStub.start(dialog)
        help.show(path: "HLP000001.html")
        KeyWindowStub.start(try XCTUnwrap(help.window))
        dialog.orderOut(nil)
        dialog.shown = 0
        help.window?.performClose(nil)
        spin(0.05)
        XCTAssertEqual(dialog.shown, 0)
    }

    // MARK: - B41：日本語入力のまま打った全角の数字

    func testFullWidthDigits() throws {
        // 設定画面の数値の欄：半角になり、数字でない字は入らない
        let (window, page) = try type("IDD_PROP_SCREEN")
        defer { window.cancel(nil) }
        for (typed, want) in [("１２", 12), ("３a4", 34), ("56", 56), ("あ７", 7)] {
            try write(typed, in: "IDC_EDIT_TABSPACE", page)
            XCTAssertEqual(page.int("IDC_EDIT_TABSPACE"), want, typed)
            XCTAssertEqual(page.text("IDC_EDIT_TABSPACE"), String(want), typed)
        }
        // 指定行へジャンプ
        let (document, view) = try open("jump.txt", lines(30))
        view.showJumpDialog(nil)
        spin(0.05)
        let content = try XCTUnwrap(JumpDialogController.shared.content)
        defer { if let sheet = view.window?.attachedSheet { view.window?.endSheet(sheet) } }
        let line = try XCTUnwrap(find("jumpLine", in: content) as? NSTextField), jump = try XCTUnwrap(find("jumpOK", in: content) as? NSButton)
        line.stringValue = "１２"
        jump.performClick(nil)
        spin(0.05)
        XCTAssertEqual(view.caret.line, 11)
        XCTAssertEqual(messages, [])
        withExtendedLifetime(document) {}
    }

    // MARK: - C43：App だけ「ダークモード」のときの、項目の説明

    func testContextHelpIsReadableInDarkMode() throws {
        let saved = (NSApp.appearance, NSAppearance.current)
        defer {
            ContextHelp.close()
            NSApp.appearance = saved.0
            NSAppearance.current = saved.1
        }
        let button = NSButton(checkboxWithTitle: "項目", target: nil, action: nil), view = NSView(frame: NSRect(x: 0, y: 0, width: 400, height: 200))
        button.setFrameOrigin(NSPoint(x: 150, y: 80))
        view.addSubview(button)
        let window = panel(view)
        for dark in [true, false] {
            NSApp.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            NSAppearance.current = NSAppearance(named: dark ? .aqua : .darkAqua)	// macOS は反対：描画の外で決める色はこちらになる
            window.displayIfNeeded()
            ContextHelp.show("この項目の説明", for: button)
            spin(0.05)
            let container = try XCTUnwrap(ContextHelp.popover?.contentViewController?.view)
            container.displayIfNeeded()
            container.layer?.displayIfNeeded()
            let color = try XCTUnwrap(container.layer?.backgroundColor.flatMap { NSColor(cgColor: $0)?.usingColorSpace(.sRGB) }, "下の色")
            XCTAssertEqual(color.brightnessComponent < 0.5, dark, "App の外観（\(dark ? "ダーク" : "ライト")）に合う下の色：\(color)")
            ContextHelp.close()
        }
    }

    // MARK: - D42：メニューを作り直したら、前のメニューは残らない

    func testRebuiltMenusAreReleased() throws {
        weak var first: NSMenu?
        autoreleasepool {
            let menu = MainMenuBuilder.build(installingAppMenus: false)
            first = menu
            XCTAssertGreaterThan(menu.items.count, 5)
        }
        autoreleasepool { _ = MainMenuBuilder.build(installingAppMenus: false) }
        spin(0.05)
        XCTAssertNil(first, "前のメニューが残っている（通知を受け取り続ける）")
    }

    // MARK: - D52：ボタンの字が切れない

    func testNoButtonTitleIsCut() throws {
        let language = L10n.language
        defer { L10n.language = language }
        for name in ["ja", "en", "zh-Hans"] {
            L10n.language = name
            var count = 0
            for file in ["CommonSettingsDialogs", "TypeSettingsDialogs", "PrintDialogs", "GrepDialogs", "EditSupportDialogs", "FileSafetyDialogs", "OutlineDialogs"] {
                let dialogs = try XCTUnwrap(PropDialogs.load(file), file)
                for definition in dialogs.pages + (dialogs.dialogs ?? []) where definition.name != "IDD_PRINTPREVIEWBAR" {	// 印刷プレビューは下で
                    let page = PropPage(definition: definition)
                    // アウトラインの「▼」（IDC_BUTTON_MENU）は除く：OutlineWindow が余白のない四角いボタンに作り直す
                    for case let button as NSButton in page.view.subviews
                    where button.bezelStyle == .rounded && !(button is NSPopUpButton) && button !== page.control("IDC_BUTTON_MENU") {
                        guard let cell = button.cell as? NSButtonCell else { continue }
                        count += 1
                        let width = cell.attributedTitle.size().width, room = cell.titleRect(forBounds: button.bounds).width
                        XCTAssertLessThanOrEqual(width, room + 0.5, "\(name) \(definition.name)「\(button.title)」")
                        XCTAssertGreaterThanOrEqual(button.font?.pointSize ?? 0, 9, "\(name) \(definition.name)「\(button.title)」")
                    }
                }
            }
            XCTAssertGreaterThan(count, 80)
        }
    }

    /// 印刷プレビューの操作バーはボタンを広げて並べ直すので、どのボタンも同じ大きさの字
    func testPrintPreviewBarButtons() throws {
        let language = L10n.language
        defer { L10n.language = language }
        for name in ["ja", "en", "zh-Hans"] {
            L10n.language = name
            let editor = try controller(open("bar-\(name).txt", "a\n").0)
            editor.togglePrintPreview()
            let page = try XCTUnwrap(editor.printPreview).page
            let buttons = page.view.subviews.compactMap { $0 as? NSButton }.filter { $0.bezelStyle == .rounded && !($0 is NSPopUpButton) }
            XCTAssertGreaterThan(buttons.count, 8)
            for button in buttons {
                XCTAssertEqual(button.font?.pointSize, PropPage.font.pointSize, "\(name)「\(button.title)」の字の大きさ")
                let cell = try XCTUnwrap(button.cell as? NSButtonCell)
                XCTAssertLessThanOrEqual(cell.attributedTitle.size().width, cell.titleRect(forBounds: button.bounds).width + 0.5, "\(name)「\(button.title)」")
            }
            editor.togglePrintPreview()
        }
    }

    // MARK: - D56・D57：スクロールバーの形（スクロール中だけ・常に）が変わる

    func testKeywordListShowsWholeColumns() throws {
        defer { ScrollerStub.stop() }
        var widths: [CGFloat] = []
        for style in [NSScroller.Style.overlay, .legacy] {
            ScrollerStub.start(style)
            let (window, page) = try common("IDD_PROP_KEYWORD")
            window.window?.contentView?.layoutSubtreeIfNeeded()
            let list = try XCTUnwrap(page.list("IDC_LIST_KEYWORD")), scroll = try XCTUnwrap(list.table.enclosingScrollView)
            XCTAssertEqual(scroll.scrollerStyle, .legacy, "横のスクロールバーがいつも見える")
            let column = try XCTUnwrap(list.table.tableColumns.first), pitch = column.width + list.table.intercellSpacing.width
            widths.append(pitch)
            let rest = scroll.contentSize.width.truncatingRemainder(dividingBy: pitch)
            XCTAssertTrue(rest < 3 || pitch - rest < 3, "右の端の列が途中で切れない（見える幅 \(scroll.contentSize.width)、列 \(pitch)）")
            // 開いている間に変わっても、そのまま
            for other in [NSScroller.Style.legacy, .overlay, .legacy, .overlay] {
                ScrollerStub.start(other)
                scroll.scrollerStyle = other	// macOS が変えようとする
                spin(0.02)
                XCTAssertEqual(scroll.scrollerStyle, .legacy)
            }
            window.cancel(nil)
        }
        XCTAssertEqual(widths[0], widths[1], "スクロールバーの出し方で列の幅が変わらない")
    }

    func testColorListFollowsTheScrollerStyle() throws {
        defer { ScrollerStub.stop() }
        ScrollerStub.start(.overlay)
        let (window, page) = try type("IDD_PROP_COLOR")
        defer { window.cancel(nil) }
        window.window?.contentView?.layoutSubtreeIfNeeded()
        let list = try XCTUnwrap(page.list("IDC_LIST_COLORS")), scroll = try XCTUnwrap(list.table.enclosingScrollView)
        func total() -> CGFloat { list.table.tableColumns.reduce(0) { $0 + $1.width + list.table.intercellSpacing.width } }
        XCTAssertLessThanOrEqual(total(), scroll.contentSize.width)
        let wide = scroll.contentSize.width
        for style in [NSScroller.Style.legacy, .overlay, .legacy] {
            ScrollerStub.start(style)
            scroll.scrollerStyle = style
            XCTAssertTrue(waitUntil(2) { (scroll.contentSize.width < wide) == (style == .legacy) }, "見える幅が変わる（macOS によっては少しあと）")
            spin(0.05)
            XCTAssertLessThanOrEqual(total(), scroll.contentSize.width, "右の端の色の見本が隠れない（\(style == .legacy ? "常に表示" : "スクロール中だけ")）")
            XCTAssertGreaterThan(total(), scroll.contentSize.width - 12, "幅をいっぱいに使う")
        }
    }

    func testPrintPreviewFollowsTheScrollerStyle() throws {
        defer { ScrollerStub.stop() }
        ScrollerStub.start(.overlay)
        let editor = try controller(open("preview.txt", lines(300)).0)
        editor.window?.setContentSize(NSSize(width: 1100, height: 600))
        editor.togglePrintPreview()
        spin(0.05)
        defer { if editor.printPreview != nil { editor.togglePrintPreview() } }
        let preview = try XCTUnwrap(editor.printPreview), scroll = preview.scrollView, wide = scroll.contentSize.width
        for style in [NSScroller.Style.legacy, .overlay, .legacy] {
            ScrollerStub.start(style)
            scroll.scrollerStyle = style
            XCTAssertTrue(waitUntil(2) { (scroll.contentSize.width < wide) == (style == .legacy) }, "見える幅が変わる（macOS によっては少しあと）")
            spin(0.05)
            XCTAssertLessThanOrEqual(preview.previewView.frame.width, scroll.contentSize.width + 0.5, "紙は入るのに、横のスクロールバーが出る")
        }
    }

    // MARK: - D60：一覧の下の空いた所を押しても、選択がなくならない

    func testClickingBelowAListKeepsTheSelection() throws {
        /// 何もない所を押したあとに選ばれている行。AppKit は「何も選ばない」でいいかを delegate に聞く（本当に押したときの動きは界面テストで見た：testU83）
        func clickBelow(_ table: NSTableView) -> IndexSet {
            guard table.allowsEmptySelection else { return table.selectedRowIndexes }
            return table.delegate?.tableView?(table, selectionIndexesForProposedSelection: []) ?? []
        }
        let saved = EditorCore.readProfileSettings()
        defer { if let saved { EditorCore.writeProfileSettings(saved) } }
        let settings = ProfileSettings()
        settings.profiles = ["one", "two"]
        settings.defaultIndex = 1
        EditorCore.writeProfileSettings(settings)
        let dialog = try XCTUnwrap(ProfileManagerDialog()), list = try XCTUnwrap(dialog.list)
        dialog.window.orderFront(nil)
        defer { dialog.window.close() }
        XCTAssertGreaterThanOrEqual(dialog.selectedIndex, 0)
        XCTAssertEqual(clickBelow(list.table), [dialog.selectedIndex], "プロファイルマネージャ")
        for sheet in [try XCTUnwrap(CommonSettingsWindowController(store: core)) as PropSheetWindowController, try XCTUnwrap(TypeSettingsWindowController(store: core, typeIndex: 0))] {
            sheet.showWindow(nil)
            sheet.window?.contentView?.layoutSubtreeIfNeeded()
            defer { sheet.cancel(nil) }
            func names(_ view: NSView?) -> NSTableView? {
                guard let view else { return nil }
                if let table = view as? NSTableView, table.headerView == nil, table.rowHeight == 20 { return table }
                for child in view.subviews { if let table = names(child) { return table } }
                return nil
            }
            let table = try XCTUnwrap(names(sheet.window?.contentView), "左のページの一覧")
            table.selectRowIndexes([1], byExtendingSelection: false)
            XCTAssertEqual(clickBelow(table), [1], sheet.window?.title ?? "")
        }
    }

    // MARK: - D61：一覧の Delete・Space

    func testListKeys() throws {
        keepSettings()
        let (window, page) = try common("IDD_PROP_KEYWORD")
        defer { window.cancel(nil) }
        let list = try XCTUnwrap(page.list("IDC_LIST_KEYWORD")), editor = try XCTUnwrap(window.loadedPages.lazy.compactMap { ($0.logic as? KeywordSettingsPage)?.editor }.first)
        let set = editor.currentSet, before = editor.keywords(ofSet: set)
        XCTAssertGreaterThan(before.count, 3)
        list.select(1)
        var asked: [String] = []
        let input = CommonSettingsPages.input
        defer { CommonSettingsPages.input = input }
        CommonSettingsPages.input = { _, _, _, initial in asked.append(initial); return nil }
        list.table.keyDown(with: key(49, " "))
        XCTAssertEqual(asked.count, 1, "Space：編集の欄が出る")
        list.table.keyDown(with: key(51, "\u{7f}"))
        XCTAssertEqual(editor.keywords(ofSet: set).count, before.count - 1, "Delete：選んだ語を消す")
        // 文字色統一・背景色統一：Space でチェック
        let types = try type("IDD_PROP_COLOR").window
        defer { types.cancel(nil) }
        let items = EditorCore.colorItems
        let colors = items.indices.map { ColorSettingValue(display: true, text: UInt32($0 % 3 * 0x101010), back: 0xFFFFFF) }
        guard !items.isEmpty, let dialog = SameColorDialog(items: items, colors: colors, text: true, color: 0) else { return XCTFail("文字色統一が開かない") }
        XCTAssertGreaterThan(dialog.candidates.count, 1)
        let colorList = try XCTUnwrap(dialog.page.definition.controls.lazy.compactMap { dialog.page.list($0.id) }.first { $0.rows.count == dialog.candidates.count })
        colorList.table.selectRowIndexes([1], byExtendingSelection: false)
        let was = dialog.checked[1]
        colorList.table.keyDown(with: key(49, " "))
        XCTAssertEqual(dialog.checked[1], !was, "Space：チェックを付ける・外す")
    }

    // MARK: - D62：日本語・英語・中国語以外の Mac では、macOS の部分も英語

    func testDevelopmentRegionIsEnglish() throws {
        let app = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let info = try XCTUnwrap(NSDictionary(contentsOf: app.appendingPathComponent("Config/Info.plist")))
        XCTAssertEqual(info["CFBundleDevelopmentRegion"] as? String, "en", "App の字（L10n）は、合う言語がなければ英語。macOS の部分も同じに")
        XCTAssertEqual(Bundle.preferredLocalizations(from: L10n.languages, forPreferences: ["ko-KR"]).first, "en")
        XCTAssertTrue(FileManager.default.fileExists(atPath: app.appendingPathComponent("Resources/ja.lproj/InfoPlist.strings").path), "日本語があることを macOS に知らせる")
    }

    // MARK: - D64・B35：打ちかけの数値のまま「OK」

    func testColorPanelTakesTheNumberBeingTyped() throws {
        let color = NSColor(srgbRed: 0.25, green: 0.5, blue: 0.75, alpha: 1)
        final class Field: NSObject, NSTextFieldDelegate {	// カラーパネルの数値の欄と同じ：欄を離れたときに色を変える
            let color: NSColor
            init(_ color: NSColor) { self.color = color }
            func controlTextDidEndEditing(_ notification: Notification) { NSColorPanel.shared.color = color }
        }
        let typed = Field(color)
        let timer = Timer(timeInterval: 0.1, repeats: false) { _ in
            let panel = NSColorPanel.shared
            guard let accessory = panel.accessoryView, let ok = accessory.subviews.lazy.compactMap({ $0 as? NSButton }).first(where: { $0.title == "OK" }) else { return NSApp.abortModal() }
            let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 20, height: 20))
            field.delegate = typed
            panel.contentView?.addSubview(field)	// 本物の欄と同じく、OK のある所（アクセサリー）の外
            panel.makeFirstResponder(field)
            (field.currentEditor() as? NSTextView)?.insertText("3366CC", replacementRange: self.nowhere)
            ok.performClick(nil)
        }
        RunLoop.main.add(timer, forMode: .modalPanel)
        defer { NSColorPanel.shared.contentView?.subviews.filter { ($0 as? NSTextField)?.delegate === typed }.forEach { $0.removeFromSuperview() } }
        let result = TypeSettingsPages.chooseColor(NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 1), nil)?.usingColorSpace(.sRGB)
        XCTAssertEqual(Double(result?.redComponent ?? -1), 0.25, accuracy: 0.02, "打ちかけの数値も使う")
        XCTAssertEqual(Double(result?.blueComponent ?? -1), 0.75, accuracy: 0.02)
    }

    // MARK: - B35：設定画面の「フォント...」

    /// フォントパネルで選んだもの・打ちかけの大きさが、OK で使われる
    func testFontPanelTakesTheSizeBeingTyped() throws {
        final class Field: NSObject, NSTextFieldDelegate {	// フォントパネルの大きさの欄と同じ：欄を離れたときにフォントを変える
            func controlTextDidEndEditing(_ notification: Notification) {
                NSFontPanel.shared.setPanelFont(NSFont(name: "Menlo", size: 23)!, isMultiple: false)
                NSFontManager.shared.modifyFontViaPanel(nil)
            }
        }
        let typed = Field()
        let timer = Timer(timeInterval: 0.1, repeats: false) { _ in
            let panel = NSFontPanel.shared
            guard let ok = panel.accessoryView?.subviews.lazy.compactMap({ $0 as? NSButton }).first(where: { $0.title == "OK" }) else { return NSApp.abortModal() }
            let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 20, height: 20))
            field.delegate = typed
            panel.contentView?.addSubview(field)
            panel.makeFirstResponder(field)
            (field.currentEditor() as? NSTextView)?.insertText("23", replacementRange: self.nowhere)
            ok.performClick(nil)
        }
        RunLoop.main.add(timer, forMode: .modalPanel)
        defer { NSFontPanel.shared.contentView?.subviews.filter { ($0 as? NSTextField)?.delegate === typed }.forEach { $0.removeFromSuperview() } }
        XCTAssertEqual(FontPicker.choose(try XCTUnwrap(NSFont(name: "Menlo", size: 12)), window: nil)?.pointSize, 23, "打ちかけの大きさも使う")
    }

    /// 設定 > フォント設定 のパネルを出した窓口を閉じても、パネルで選んだフォントは使われ、設定画面の「フォント...」も開ける
    /// （前は選んだフォントを窓口が受けていた。macOS 15 の NSFontManager は、なくなった窓口を覚えたままで、App が落ちた）
    func testFontPanelOutlivesTheWindowThatShowedIt() throws {
        let manager = NSFontManager.shared, common = EditorTextView.currentFont, order = EditorTextView.orderFrontFontPanel
        restore { EditorTextView.setFont(common); EditorTextView.orderFrontFontPanel = order; manager.target = nil }
        EditorTextView.orderFrontFontPanel = { _, _ in }	// 画面には出さない
        try autoreleasepool {
            let (document, view) = try open("panel.txt", "abc\n")
            view.showFontPanel(nil)
            XCTAssertTrue(manager.target === FontPanelAccessory.shared, "受けるのは窓口ではない：\(String(describing: manager.target))")
            close(document)
        }
        spin(0.3)
        let bigger = NSMenuItem()	// パネルで 1 つ大きくする
        bigger.tag = Int(NSFontAction.sizeUpFontAction.rawValue)
        manager.modifyFont(bigger)
        XCTAssertEqual(EditorTextView.currentFont.pointSize, common.pointSize + 1, "閉じたあとも、選んだフォントを使う")

        let timer = Timer(timeInterval: 0.1, repeats: false) { _ in NSApp.stopModal(withCode: .cancel) }
        RunLoop.main.add(timer, forMode: .modalPanel)
        XCTAssertNil(FontPicker.choose(common, window: nil), "設定画面の「フォント...」：キャンセル")
        XCTAssertNil(manager.target, "閉じたパネルの受け手は残さない")
    }

    // MARK: - D69：ツールバーの「検索(ボックス)」

    func testToolbarSearchBox() throws {
        keepSettings()
        restore { Self.tabSettingsChanged() }
        set(["bDispTOOLBAR": "1"])
        set(["nToolBarButtonNum": "2", "nTBB[000]": "2", "nTBB[001]": "246"], section: "Toolbar")
        let text = "foo bar\nbaz foo\nqux foo bar\nfoo\n"
        let editor = try controller(open("box.txt", text).0), view = editor.textView, window = try XCTUnwrap(editor.window)
        window.contentView?.layoutSubtreeIfNeeded()
        let box = try XCTUnwrap(editor.toolbarView?.searchBox, "検索(ボックス)")
        func shown(_ c: EditorWindowController) -> String? { c.updateWindowBars(); return c.toolbarView?.searchBox?.stringValue }
        func type(_ text: String) {
            window.makeFirstResponder(box)
            box.currentEditor()?.selectAll(nil)
            (box.currentEditor() as? NSTextView)?.insertText(text, replacementRange: nowhere)
        }
        // 検索ダイアログなどで検索した字が、欄にも出る
        EditorCore.addSearchKey("foo")
        view.setSearchKey("foo", options: EditorCore.searchSettings.options)
        view.searchNextCommand()
        XCTAssertEqual(shown(editor), "foo")
        XCTAssertEqual(shown(try controller(open("box2.txt", text).0)), "foo", "新しい窓口でも")
        // 打ってから本文へ：その字を探す
        type("bar")
        window.makeFirstResponder(view)
        view.setCaret(pos(0, 0))
        view.searchNextCommand()
        XCTAssertEqual(selected(view), "bar")
        XCTAssertEqual(EditorCore.searchKeyHistory.first, "bar")
        // Tab：本文へ戻る
        type("baz")
        window.sendEvent(key(48, "\t", window: window))
        XCTAssertTrue(window.firstResponder === view, "Tab で本文へ：\(String(describing: window.firstResponder))")
        // Return：検索して本文へ。「検索開始位置へ戻る」の位置も覚える
        view.setCaret(pos(0, 0))
        view.searchState.startPosition = nil
        type("qux")
        window.sendEvent(key(36, "\r", window: window))
        XCTAssertEqual(selected(view), "qux")
        XCTAssertTrue(window.firstResponder === view)
        XCTAssertEqual(view.searchState.startPosition.map { [$0.line, $0.column] }, [0, 0])
        // インクリメンタルサーチの後
        view.setCaret(pos(0, 0))
        view.isearchEnter(.normal, forward: true)
        view.isearchAdd("ba")
        view.isearchExit()
        XCTAssertEqual(shown(editor), "ba")
        // 打っている間は、ほかで検索しても欄を書き換えない
        type("half")
        EditorCore.addSearchKey("other")
        XCTAssertEqual(shown(editor), "half")
        window.makeFirstResponder(view)
    }

    // MARK: - D73：検索・置換は、前に閉じた位置に出る

    func testSearchPanelsRememberTheirPosition() throws {
        let (_, view) = try open("panel.txt", lines(10))
        for (name, show, panel) in [("検索", { view.showFindPanel(nil) }, { view.findPanel?.window }), ("置換", { view.showReplacePanel(nil) }, { view.replacePanel?.window })] as [(String, () -> Void, () -> NSWindow?)] {
            show()
            spin(0.02)
            let window = try XCTUnwrap(panel(), name), screen = try XCTUnwrap(NSScreen.main).visibleFrame
            let place = NSPoint(x: screen.minX + 40, y: screen.minY + 60)
            window.setFrameOrigin(place)
            window.performClose(nil)
            show()
            spin(0.02)
            XCTAssertEqual(panel()?.frame.origin, place, "\(name)：閉じた位置に出る")
            window.setFrameOrigin(NSPoint(x: 90_000, y: 90_000))	// 外した画面に置いてあった
            window.performClose(nil)
            show()
            spin(0.02)
            let frame = try XCTUnwrap(panel()).frame
            XCTAssertTrue(NSScreen.screens.contains { $0.frame.intersects(frame) }, "\(name)：見えない所には出ない（\(frame)）")
            window.performClose(nil)
        }
    }

    // MARK: - D74：「指定行へジャンプ」の PL/SQL のブロック

    func testJumpListsPlsqlBlocks() throws {
        let sql = "CREATE OR REPLACE PACKAGE pkg AS\n  PROCEDURE a;\nEND pkg;\n/\nCREATE OR REPLACE PACKAGE BODY pkg AS\n  PROCEDURE a IS\n  BEGIN\n    NULL;\n  END a;\nEND pkg;\n/\n"
        func parts(_ view: EditorTextView) throws -> (blocks: NSComboBox, check: NSButton, line: NSTextField) {
            view.showJumpDialog(nil)
            spin(0.05)
            let content = try XCTUnwrap(JumpDialogController.shared.content)
            return (try XCTUnwrap(find("jumpPlsqlBlocks", in: content) as? NSComboBox), try XCTUnwrap(find("jumpPlsql", in: content) as? NSButton), try XCTUnwrap(find("jumpPlsqlLine", in: content) as? NSTextField))
        }
        func dismiss(_ view: EditorTextView) { if let sheet = view.window?.attachedSheet { view.window?.endSheet(sheet) }; spin(0.02) }
        let (_, view) = try open("pack.sql", sql)
        let (blocks, check, line) = try parts(view)
        XCTAssertEqual(blocks.numberOfItems, 2)
        XCTAssertEqual(check.state, .on)
        XCTAssertEqual(line.stringValue, "5", "本体の行")
        dismiss(view)
        // ほかの文書のジャンプには残らない
        let (_, plain) = try open("plain.txt", lines(10))
        let other = try parts(plain)
        XCTAssertEqual(other.blocks.numberOfItems, 0)
        XCTAssertEqual(other.check.state, .off)
        dismiss(plain)
    }

    // MARK: - D77：「印刷ページ設定」のフォント高

    func testPrintSettingRecalculatesWhenLeavingTheField() throws {
        let dialog = try XCTUnwrap(PrintSettingDialog(currentIndex: 0, lineNumberColumns: 4)), page = dialog.page, window = panel(page.view)
        let field = try XCTUnwrap(page.control("IDC_EDIT_FONTHEIGHT") as? NSTextField), next = try XCTUnwrap(page.control("IDC_EDIT_LINESPACE"))
        for (typed, height) in [("20", 20), ("8", 8), ("3", 7), ("15", 15)] {
            window.makeFirstResponder(field)
            field.selectText(nil)
            (field.currentEditor() as? NSTextView)?.insertText(typed, replacementRange: nowhere)
            window.makeFirstResponder(next)
            spin(0.02)
            let tenth = height * 720 / 254
            XCTAssertEqual(page.text("IDC_EDIT_FONTHEIGHT"), String(height), typed)
            XCTAssertTrue(page.text("IDC_STATIC_FONTSIZE").contains("\(tenth / 10).\(tenth % 10)"), "\(typed)：\(page.text("IDC_STATIC_FONTSIZE"))")
        }
    }

    // MARK: - D78：設定の文字の欄は、核心に入る長さまで

    func testTextFieldsStopAtTheLimit() throws {
        keepSettings()
        func check(_ isType: Bool, _ dialog: String, _ limits: [String: Int]) throws {
            func opened() throws -> (window: PropSheetWindowController, page: PropPage) {
                if isType { let (w, p) = try type(dialog); return (w, p) }
                let (w, p) = try common(dialog)
                return (w, p)
            }
            for (id, limit) in limits.sorted(by: { $0.key < $1.key }) {
                let long = String(repeating: "x", count: limit + 1), (window, page) = try opened()
                try write(long, in: id, page)
                XCTAssertEqual(page.text(id).count, limit, "\(dialog) \(id)：打てるのはここまで")
                window.ok(nil)
                let (again, reopened) = try opened()
                XCTAssertEqual(reopened.text(id), String(repeating: "x", count: limit), "\(dialog) \(id)：全部残る")
                try write("x", in: id, reopened)
                again.ok(nil)
            }
        }
        try check(true, "IDD_PROP_SCREEN", ["IDC_EDIT_TYPEEXTS": 63, "IDC_EDIT_TYPENAME": 63, "IDC_EDIT_INDENTCHARS": 63, "IDC_EDIT_KINSOKUHEAD": 199, "IDC_EDIT_KINSOKUTAIL": 199, "IDC_EDIT_KINSOKUKUTO": 199])
        try check(true, "IDD_PROP_COLOR", ["IDC_EDIT_BLOCKCOMMENT_FROM": 15, "IDC_EDIT_BLOCKCOMMENT_TO": 15, "IDC_EDIT_LINECOMMENT": 15, "IDC_EDIT_LINECOMMENT3": 15])
        try check(false, "IDD_PROP_FORMAT", ["IDC_EDIT_DFORM": 99, "IDC_EDIT_TFORM": 99, "IDC_EDIT_MIDASHIKIGOU": 255, "IDC_EDIT_INYOUKIGOU": 31])
        try check(false, "IDD_PROP_WIN", ["IDC_WINCAPTION_ACTIVE": 255, "IDC_WINCAPTION_INACTIVE": 255])
        try check(false, "IDD_PROP_TAB", ["IDC_TABWND_CAPTION": 255])
        // 一覧に登録する欄・ファイルツリー設定（最後に「/」を付けるマクロのフォルダーは 1 字少ない）
        func stops(_ page: PropPage, _ limits: [String: Int]) throws {
            for (id, limit) in limits {
                try write(String(repeating: "x", count: limit + 1), in: id, page)
                XCTAssertEqual(page.text(id).count, limit, id)
                XCTAssertEqual((page.control(id) as? NSTextField)?.stringValue.count, limit, id)
            }
        }
        let (macros, macro) = try common("IDD_PROP_MACRO")
        try stops(macro, ["IDC_MACRONAME": 63, "IDC_MACROPATH": 259, "IDC_MACRODIR": 258])
        macro.onButton?("IDC_MACRO_REG")
        macros.ok(nil)
        let (againMacros, againMacro) = try common("IDD_PROP_MACRO"), row = try XCTUnwrap(againMacro.list("IDC_MACROLIST")?.rows.first)
        XCTAssertEqual([row[1].count, row[2].count], [63, 259], "全部残る")
        XCTAssertEqual(Ini.folders.string("szMACROFOLDER"), String(repeating: "x", count: 258) + "/")
        againMacros.cancel(nil)
        let (names, name) = try common("IDD_PROP_FNAME")
        try stops(name, ["IDC_EDIT_FNAME_FROM": 259, "IDC_EDIT_FNAME_TO": 259])
        name.onButton?("IDC_BUTTON_FNAME_UPD")
        names.ok(nil)
        let (againNames, againName) = try common("IDD_PROP_FNAME")
        XCTAssertEqual(againName.list("IDC_LIST_FNAME")?.rows.first?.map(\.count), [259, 259], "全部残る")
        againNames.cancel(nil)
        let (help, helpPage) = try type("IDD_PROP_KEYHELP"), (regex, regexPage) = try type("IDD_PROP_REGEX")
        try stops(helpPage, ["IDC_EDIT_KEYHELP": 259])
        try stops(regexPage, ["IDC_EDIT_REGEX": 999])
        help.cancel(nil)
        regex.cancel(nil)
        let tree = try XCTUnwrap(FileTreeDialogController(typeIndex: 0, folder: workDir.path))
        try stops(tree.page, ["IDC_EDIT_DEFINI": 259, "IDC_EDIT_PATH": 259, "IDC_EDIT_LABEL": 259, "IDC_EDIT_FILE": 259])
    }

    // MARK: - D79：ホイールの 2 つの組み合わせは同じにできない

    func testWheelCombinationsAreDifferent() throws {
        let (window, page) = try common("IDD_PROP_GENERAL")
        defer { window.cancel(nil) }
        let ids = ["IDC_COMBO_WHEEL_PAGESCROLL", "IDC_COMBO_WHEEL_HSCROLL"]
        for (first, second) in [(0, 1), (1, 0)] {
            for id in ids { try choose(0, in: id, page) }
            try choose(4, in: ids[first], page)
            try choose(3, in: ids[second], page)
            XCTAssertEqual(ids.map { page.selectedIndex($0) }.sorted(), [3, 4], "違う組み合わせはそのまま")
            try choose(4, in: ids[second], page)
            XCTAssertEqual(page.selectedIndex(ids[first]), 0, "先に選んだ方は「組み合わせなし」に")
            XCTAssertEqual(page.selectedIndex(ids[second]), 4)
            try choose(0, in: ids[second], page)
            XCTAssertEqual(ids.map { page.selectedIndex($0) }, [0, 0], "両方「組み合わせなし」にはできる")
        }
    }

    // MARK: - D88：ツールバーの「折返」

    func testToolbarWrapItems() throws {
        keepSettings()
        let editor = try XCTUnwrap(EditorCommandSettingsEditor())
        let wrap = try XCTUnwrap((0 ..< 600).first { editor.kind(ofToolbarButton: $0) == 2 }, "折返"), button = try XCTUnwrap((1 ..< 600).first { editor.kind(ofToolbarButton: $0) == 0 })
        func items(_ list: String) -> String {
            var values = ["nToolBarButtonNum": String(list.count)]
            for (i, c) in list.enumerated() { values[String(format: "nTBB[%03d]", i)] = String(c == "b" ? button : c == "|" ? 0 : wrap) }
            XCTAssertTrue(EditorCore.setCommonSettings(values, section: "Toolbar"))
            return EditorToolbarView.currentItems().items.map { if case .button = $0 { return "b" }; return $0 == .separator ? "|" : "w" }.joined()
        }
        // 折返は前のボタンの印（原版 TBSTATE_WRAP）：後に区切りが続いても残り、始めの折返・続く折返は何もしない
        for (list, want) in [("bwb", "bwb"), ("bw|b", "bw|b"), ("b|wb", "bwb"), ("wbb", "bb"), ("bwwb", "bwb"), ("b||b", "b|b"), ("b|b", "b|b"), ("wwb", "b")] {
            XCTAssertEqual(items(list), want, list)
        }
    }

    // MARK: - D93：開き直す・閉じて開く・閉じて(無題)

    func testReloadForgetsMarksAndOverwriteMode() throws {
        try XCTSkipUnless(NSDocumentController.shared is SakuraDocumentController, "先にふつうの NSDocumentController が作られている：macos/tools/alone-tests.sh で動かす")
        let other = try write("other.txt", "b\n"), standard = Ini.common.string("bIsINSMode") ?? "1"
        for (name, action) in [("開き直す", { $0.reopen(encoding: $0.editor.encoding, confirm: false) }), ("閉じて開く", { $0.replace(with: other) }), ("閉じて(無題)", { $0.closeToUntitled(nil) })] as [(String, (SakuraDocument) -> Void)] {
            let (document, view) = try open("marks.txt", lines(50))
            view.setCaret(pos(40, 0))
            view.jumpHistorySet(nil)
            view.setCaret(pos(10, 0))
            XCTAssertGreaterThan(view.jumpHistory.marks.count, 0)
            document.editor.insertMode = standard == "0"
            action(document)
            spin(0.1)
            XCTAssertEqual(view.jumpHistory.marks.count, 0, "\(name)：前の文書の移動履歴")
            XCTAssertEqual(document.editor.insertMode, standard != "0", "\(name)：挿入・上書きは共通設定の既定に")
            close(document)
        }
    }
}

// MARK: - 替え玉

/// メニューを出す代わりに、何をどこに出そうとしたかを記録する
enum MenuStub {
    static var shown: [(menu: NSMenu, place: NSPoint, view: NSView?, worksWhenModal: Bool)] = []
    static func run(_ body: () -> Void) { exchange(); defer { exchange() }; body() }
    private static func exchange() {
        method_exchangeImplementations(class_getInstanceMethod(NSMenu.self, #selector(NSMenu.popUp(positioning:at:in:)))!, class_getInstanceMethod(NSMenu.self, #selector(NSMenu.retest9_popUp(positioning:at:in:)))!)
    }
}

private extension NSMenu {
    @objc dynamic func retest9_popUp(positioning item: NSMenuItem?, at place: NSPoint, in view: NSView?) -> Bool {
        let answers = items.allSatisfy { ($0.target as? NSObject)?.responds(to: Selector(("worksWhenModal"))) == true }	// target は弱い参照：後では見られない
        MenuStub.shown.append((self, place, view, answers))
        return false
    }
}

/// スクロールバーの出し方（システム設定「スクロールバーを表示」・マウスの抜き差し）を替える
enum ScrollerStub {
    fileprivate static var style: NSScroller.Style?
    static func start(_ new: NSScroller.Style) {
        if style == nil { exchange() }
        style = new
        notify(new)
    }
    static func stop() {
        guard style != nil else { return }
        style = nil
        exchange()
        notify(NSScroller.preferredScrollerStyle)
    }
    private static func notify(_ style: NSScroller.Style) {
        NotificationCenter.default.post(name: NSScroller.preferredScrollerStyleDidChangeNotification, object: nil, userInfo: ["NSScrollerStyle": NSNumber(value: style.rawValue)])
    }
    private static func exchange() {
        method_exchangeImplementations(class_getClassMethod(NSScroller.self, #selector(getter: NSScroller.preferredScrollerStyle))!, class_getClassMethod(NSScroller.self, #selector(NSScroller.retest9_preferred))!)
    }
}

private extension NSScroller {
    @objc dynamic class func retest9_preferred() -> NSScroller.Style { ScrollerStub.style ?? retest9_preferred() }
}

extension NSApplication {
    /// NSApp.keyWindow も KeyWindowStub の窓口にする（もう一度呼ぶと元に戻る）
    func retest9_exchangeKeyWindow() {
        method_exchangeImplementations(class_getInstanceMethod(NSApplication.self, #selector(getter: NSApplication.keyWindow))!, class_getInstanceMethod(NSApplication.self, #selector(NSApplication.retest9_keyWindow))!)
    }
    @objc dynamic func retest9_keyWindow() -> NSWindow? { KeyWindowStub.window ?? retest9_keyWindow() }
}
