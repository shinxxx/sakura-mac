// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge
import XCTest

/// 第 67 步：メニューの名前・灰色（差異表 23〜28）、マクロの MessageBox（29）、フォルダー選択の題（30）、
/// Mac 版で隠す機能（差異表「做不到」1〜7）
final class Step67Tests: XCTestCase {
    private var documents: [SakuraDocument] = []
    private var errors: [String] = []
    private var savedShowError: ((String, String) -> Void)!
    private var savedSettings: [String: [String: String]] = [:]
    private var savedUseCaretKeyWord = false

    override func setUpWithError() throws {
        _ = TestCore.home
        _ = NSApplication.shared
        errors = []
        savedShowError = MacroHost.showError
        MacroHost.showError = { [unowned self] _, message in errors.append(message) }
        savedUseCaretKeyWord = EditorTextView.useCaretKeyWord
    }

    override func tearDown() {
        MacroHost.showError = savedShowError
        EditorTextView.useCaretKeyWord = savedUseCaretKeyWord
        for document in documents { document.close() }
        documents = []
        for (section, values) in savedSettings { _ = EditorCore.setCommonSettings(values, section: section) }
        savedSettings = [:]
        NotificationCenter.default.post(name: WindowBarSettings.didChangeNotification, object: nil)
        let recorder = KeyMacroRecorder.shared
        if recorder.isRecording { recorder.stop() }
        recorder.calls = []
        recorder.loadedKeyMacro = false
        MacroCommands.forgetLoaded()
    }

    /// 共通設定を一時的に変える（tearDown で戻す）
    private func set(_ section: String, _ values: [String: String]) {
        for key in values.keys where savedSettings[section]?[key] == nil {
            savedSettings[section, default: [:]][key] = EditorCore.commonSetting(section: section, key: key) ?? ""
        }
        XCTAssertTrue(EditorCore.setCommonSettings(values, section: section), "\(values)")
    }

    private func makeView(_ text: String = "") throws -> EditorTextView {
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
        return view
    }

    /// メニューの項目（主菜单と同じ作り方）を view で判定する。戻り値は使えるか
    @discardableResult
    private func validate(_ item: NSMenuItem, _ view: EditorTextView) -> Bool {
        view.validateMenuItem(item)
    }

    private func item(_ code: Int) -> NSMenuItem {
        let item = NSMenuItem(title: EditorCore.name(ofCommand: code), action: CommandTable.selector(for: code), keyEquivalent: "")
        item.tag = code
        return item
    }

    // MARK: - 23：ツールバー等の表示（状態で名前が変わる）

    func testWindowBarMenuTitles() throws {
        let view = try makeView()
        set("Common", ["bMenuIcon": "1", "bDispTOOLBAR": "1", "bDispFUNCKEYWND": "0", "bDispSTATUSBAR": "1", "bDispTabWnd": "0", "bDispMiniMap": "0"])
        // 原版（Windows 版 v2.4.3 の既定：ツールバー・ステータスバーを表示）と同じ
        let expected: [(Int, String, NSControl.StateValue)] = [
            (31100, "表示中のツールバーを隠す", .on), (31101, "ファンクションキーを表示", .off), (31103, "タブバーを表示", .off),
            (31102, "表示中のステータスバーを隠す", .on), (31104, "ミニマップを表示", .off),
        ]
        for (code, title, state) in expected {
            let menuItem = item(code)
            XCTAssertTrue(validate(menuItem, view))
            XCTAssertEqual(menuItem.title, title, "\(code)")
            XCTAssertEqual(menuItem.state, state, "\(code)")
        }
        // 切り替えると名前も変わる
        let toolbar = item(31100)
        view.toggleWindowBar(toolbar)
        validate(toolbar, view)
        XCTAssertEqual(toolbar.title, "ツールバーを表示")
        XCTAssertEqual(toolbar.state, .off)
        let funcKey = item(31101)
        view.toggleWindowBar(funcKey)
        validate(funcKey, view)
        XCTAssertEqual(funcKey.title, "表示中のファンクションキーを隠す")
        XCTAssertEqual(funcKey.state, .on)
        // 「メニューにアイコンを表示する」がオフ：いつも「…を表示」（原版 !m_bMenuIcon | !hwnd）。表示中は打勾
        set("Common", ["bMenuIcon": "0"])
        validate(funcKey, view)
        XCTAssertEqual(funcKey.title, "ファンクションキーを表示")
        XCTAssertEqual(funcKey.state, .on)
    }

    // MARK: - 24：折り返し桁数

    func testWrapWindowWidthMenuTitle() throws {
        let view = try makeView(String(repeating: "x", count: 300) + "\n")
        let pattern = try NSRegularExpression(pattern: "^折り返し桁数: (\\d+) 桁（(最大|右端|指定)）$")
        var kinds: [String] = []
        for _ in 0..<4 {
            let menuItem = item(31140)
            XCTAssertTrue(validate(menuItem, view))
            let title = menuItem.title
            let match = try XCTUnwrap(pattern.firstMatch(in: title, range: NSRange(title.startIndex..., in: title)), title)
            let columns = try XCTUnwrap(Int((title as NSString).substring(with: match.range(at: 1))))
            kinds.append((title as NSString).substring(with: match.range(at: 2)))
            // 押すと名前の桁数で折り返す（原版 Command_WRAPWINDOWWIDTH と GetWrapMode が同じ判定）
            view.wrapWindowWidthToggle(menuItem)
            XCTAssertEqual(view.document.viewSettings.wrapColumns, columns, title)
            XCTAssertEqual(view.document.viewSettings.wrapMethod, .settingWidth)
        }
        // ウィンドウ幅 → 最大値 → 設定値 → ウィンドウ幅 の順（原版 GetWrapMode）
        XCTAssertTrue(kinds.contains("右端"), "\(kinds)")
        XCTAssertTrue(kinds.contains("最大"), "\(kinds)")
        if let window = kinds.firstIndex(of: "右端"), window + 1 < kinds.count {
            XCTAssertEqual(kinds[window + 1], "最大", "\(kinds)")
        }
    }

    // MARK: - 25：キーワードヘルプ自動表示する／しない

    func testKeySearchMenuTitle() throws {
        let view = try makeView()
        set("Common", ["bMenuIcon": "1"])
        EditorTextView.useCaretKeyWord = false
        let menuItem = item(31431)
        XCTAssertTrue(validate(menuItem, view))
        XCTAssertEqual(menuItem.title, "キーワードヘルプ自動表示する")
        XCTAssertEqual(menuItem.state, .off)
        view.toggleKeySearch(menuItem)
        validate(menuItem, view)
        XCTAssertEqual(menuItem.title, "キーワードヘルプ自動表示しない")
        XCTAssertEqual(menuItem.state, .on)
        set("Common", ["bMenuIcon": "0"])
        validate(menuItem, view)
        XCTAssertEqual(menuItem.title, "キーワードヘルプ自動表示する")
    }

    // MARK: - 26〜28：使えないときは灰色

    func testJumpToSearchStartIsGrayedWithoutStartPosition() throws {
        let view = try makeView("abc\nabc\n")
        let menuItem = item(30909)
        XCTAssertFalse(validate(menuItem, view), "検索開始位置がない")
        view.setCaret(EditorPosition(line: 0, column: 1))
        let panel = FindPanelController(view: view)
        panel.open(text: "abc")
        panel.searchNext(nil)
        panel.close()
        XCTAssertTrue(validate(menuItem, view))
    }

    func testSaveKeyMacroIsGrayedWithoutKeyMacro() throws {
        let view = try makeView("abc\n")
        let recorder = KeyMacroRecorder.shared
        recorder.calls = []
        recorder.loadedKeyMacro = false
        let save = item(MacroHost.Code.saveKeyMacro)
        XCTAssertFalse(validate(save, view), "キーマクロのバッファがない（原版 IsSaveOk）")
        // 記録中は記録しているウィンドウで使える
        recorder.start(in: view.window)
        XCTAssertTrue(validate(save, view))
        recorder.record(30401, view: view)	// すべて選択
        recorder.stop()
        XCTAssertTrue(validate(save, view), "記録した")
        XCTAssertEqual(save.title, "キーマクロの保存")
        // 記録を始め直して何もしないで終わる：バッファは空
        recorder.start(in: view.window)
        recorder.stop()
        XCTAssertFalse(validate(save, view))
    }

    func testRegisteredMacroSubmenuIsGrayedWithoutMacros() throws {
        var cleared: [String: String] = [:]
        for i in 0..<MacroCommands.maxCount {
            cleared[MacroCommands.key("File", i)] = ""
            cleared[MacroCommands.key("Name", i)] = ""
        }
        set("Macro", cleared)
        let menu = MainMenuBuilder.build(installingAppMenus: false)
        let tools = try XCTUnwrap(menu.items.first { $0.tag == 34056 }?.submenu)
        let registered = try XCTUnwrap(tools.items.first { $0.submenu?.delegate === UserMacroMenu.shared })
        tools.update()
        XCTAssertFalse(registered.isEnabled, "登録済みマクロがない（原版 CheckFreeSubMenu）")
        set("Macro", [MacroCommands.key("File", 3): "sample.js", MacroCommands.key("Name", 3): "サンプル"])
        tools.update()
        XCTAssertTrue(registered.isEnabled)
        // 子菜单は開ける（項目がある）
        let submenu = try XCTUnwrap(registered.submenu)
        submenu.delegate?.menuNeedsUpdate?(submenu)
        XCTAssertEqual(submenu.items.map(\.title), ["サンプル"])
    }

    // MARK: - 29：MessageBox のボタン

    func testMessageBoxButtons() {
        func check(_ type: Int, _ titles: [String], _ results: [Int], defaultIndex: Int = 0, escape: Int?, file: StaticString = #filePath, line: UInt = #line) {
            let box = MacroHost.messageBoxAlert("m", type)
            XCTAssertEqual(box.alert.buttons.map(\.title), titles, file: file, line: line)
            XCTAssertEqual(box.results, results, file: file, line: line)
            XCTAssertEqual(box.alert.buttons.firstIndex { $0.keyEquivalent == "\r" }, defaultIndex, "Return", file: file, line: line)
            XCTAssertEqual(box.alert.buttons.firstIndex { $0.keyEquivalent == "\u{1b}" }, escape, "Esc", file: file, line: line)
            XCTAssertEqual(box.alert.messageText, "sakura macro", file: file, line: line)
        }
        check(0x00, ["OK"], [1], escape: nil)		// MB_OK（OK が Return。Esc も OK だが Return を優先）
        check(0x01, ["OK", "キャンセル"], [1, 2], escape: 1)
        check(0x02, ["中止", "再試行", "無視"], [3, 4, 5], escape: nil)
        check(0x03, ["はい", "いいえ", "キャンセル"], [6, 7, 2], escape: 2)
        check(0x04, ["はい", "いいえ"], [6, 7], escape: nil)
        check(0x05, ["再試行", "キャンセル"], [4, 2], escape: 1)
        check(0x06, ["キャンセル", "再実行", "続行"], [2, 10, 11], defaultIndex: 0, escape: nil)
        // MB_DEFBUTTON2・3
        check(0x103, ["はい", "いいえ", "キャンセル"], [6, 7, 2], defaultIndex: 1, escape: 2)
        check(0x202, ["中止", "再試行", "無視"], [3, 4, 5], defaultIndex: 2, escape: nil)
        // アイコン（MB_ICONSTOP・MB_ICONEXCLAMATION）
        XCTAssertEqual(MacroHost.messageBoxAlert("m", 0x10).alert.alertStyle, .critical)
        XCTAssertEqual(MacroHost.messageBoxAlert("m", 0x34).alert.alertStyle, .warning)
    }

    /// マクロの MessageBox(文字, 種類) は種類をそのまま渡し、押したボタンの ID を返す
    func testMacroMessageBoxReturnsButtonID() throws {
        let view = try makeView()
        let saved = MacroHost.messageBox
        defer { MacroHost.messageBox = saved }
        var types: [Int] = []
        MacroHost.messageBox = { _, type in
            types.append(type)
            return type & 0x0F == 2 ? 4 : 10
        }
        let runner = JSMacroRunner(view: view, source: "InsText(String(MessageBox('a', 2)) + ',' + String(MessageBox('b', 0x106)));",
                                   path: FileManager.default.temporaryDirectory.appendingPathComponent("step67.js").path)
        XCTAssertTrue(runner.run())
        XCTAssertEqual(types, [2, 0x106])
        XCTAssertEqual(view.document.text, "4,10")
        XCTAssertTrue(errors.isEmpty, "\(errors)")
    }

    // MARK: - 30：フォルダー選択の題

    func testEditPageFolderPanelTitle() throws {
        let saved = CommonSettingsPages.chooseFolder
        defer { CommonSettingsPages.chooseFolder = saved }
        var titles: [String] = []
        CommonSettingsPages.chooseFolder = { title, _ in titles.append(title); return nil }
        let controller = try XCTUnwrap(CommonSettingsWindowController())
        defer { controller.cancel(nil) }
        let index = try XCTUnwrap(controller.pageIndex(named: "編集"))
        let page = controller.page(index)
        page.onButton?("IDC_BUTTON_FILEOPENDIR")
        XCTAssertEqual(titles, ["ファイルダイアログの指定フォルダーの選択"])	// 原版 STR_PROPEDIT_SELECT_DIR
    }

    // MARK: - 隠す機能（差異表「做不到」1〜7）

    /// Windows 版の既定のメニュー（Windows 版の設定を読み込んだときも同じ）：SQL*Plus・外部コマンド実行・外部ヘルプは出さない
    func testHiddenFunctionsAreNotInMenus() throws {
        let hidden = [30170, 30171, 30197, 30198, 31456, 31457, 31270, 31271, 31450, 31451, 32017]
        for code in hidden { XCTAssertTrue(EditorCore.isHiddenFunction(code), "\(code)") }
        XCTAssertFalse(EditorCore.isHiddenFunction(30943), "タグファイルの作成は灰色のまま（不移植。隠さない）")
        let menu = MainMenuBuilder.build(installingAppMenus: false)
        var codes: [Int] = []
        func walk(_ menu: NSMenu) {
            var previousSeparator = true
            for item in menu.items {
                if item.isSeparatorItem {
                    XCTAssertFalse(previousSeparator, "\(menu.title)：区切線が並ぶ・先頭にある")
                }
                previousSeparator = item.isSeparatorItem
                codes.append(item.tag)
                if let submenu = item.submenu { walk(submenu) }
            }
        }
        walk(menu)
        for code in hidden { XCTAssertFalse(codes.contains(code), "\(code)") }
        let tools = try XCTUnwrap(menu.items.first { $0.tag == 34056 }?.submenu)
        let titles = tools.items.map { $0.isSeparatorItem ? "----" : $0.title }
        let run = try XCTUnwrap(titles.firstIndex(of: "名前を指定してマクロ実行..."))
        XCTAssertEqual(Array(titles[run...].prefix(3)), ["名前を指定してマクロ実行...", "----", "入力補完"])
        let help = try XCTUnwrap(menu.items.first { $0.tag == 34059 }?.submenu)
        XCTAssertEqual(Array(help.items.suffix(3).map { $0.isSeparatorItem ? "----" : $0.title }),
                       ["キー割り当て一覧をコピー", "----", "バージョン情報"])

        // 右クリックメニュー・タブメニュー（カスタムメニュー）にもない
        let editor = try XCTUnwrap(EditorCommandSettingsEditor())
        for index in 0..<editor.customMenuCount {
            for code in editor.codes(ofCustomMenu: index).map(\.intValue) {
                XCTAssertFalse(EditorCore.isHiddenFunction(code), "custom menu \(index): \(code)")
            }
        }
        XCTAssertFalse(editor.specialFunctionCodes.map(\.intValue).contains(29006))
    }

    /// 原版のマクロ：隠した機能（ExecCommand・ActivateSQLPLUS・ExtHelp1 等）を呼んでもエラーにならず、続きが動く
    func testOriginalMacrosWithHiddenFunctionsRun() throws {
        let view = try makeView()
        let source = """
            ExecCommand('ls', 0);
            ExecCommandDialog();
            ActivateSQLPLUS();
            ExecSQLPLUS();
            ExtHelp1();
            ExtHtmlHelp('', '');
            InsText('done');
            """
        let runner = JSMacroRunner(view: view, source: source,
                                   path: FileManager.default.temporaryDirectory.appendingPathComponent("step67-hidden.js").path)
        XCTAssertTrue(runner.run())
        XCTAssertEqual(view.document.text, "done")
        XCTAssertTrue(errors.isEmpty, "\(errors)")
        // キーマクロ（.mac）でも同じ
        view.runKeyMacro([MacroCall(code: 31271, args: [MacroArg.string("ls"), MacroArg.int(0)]), MacroCall(code: 30170, args: []),
                          MacroCall(code: 31450, args: []), MacroCall(code: 30606, args: [MacroArg.string("!")])])
        XCTAssertEqual(view.document.text, "done!")
        XCTAssertTrue(errors.isEmpty, "\(errors)")
    }
}
