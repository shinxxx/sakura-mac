// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge
import XCTest

/// 第 63 步：アウトプットウィンドウ、F_GREP・F_GREP_REPLACE・F_DIFF・F_SEARCH_BOX、ファンクションキー、履歴の管理、
/// プロファイルマネージャ、コマンドライン引数。TraceOut の文字の Windows 版との対照は JSMacroTests.testWindowsCompare63。
/// 履歴・プロファイルのデータの部分は核心库的测试（test-mac-history-step63.cpp）
final class Step63Tests: XCTestCase {
    private var documents: [SakuraDocument] = []
    private var messages: [String] = []
    private var savedCommon: [String: String] = [:]
    private var directory: URL!

    override func setUpWithError() throws {
        _ = TestCore.home
        _ = NSApplication.shared
        messages = []
        EditorTextView.messageHandler = { [unowned self] in messages.append($0 ?? "<beep>") }
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("step63-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        OutputWindow.makeDocument = { [unowned self] in makeDocument() }
    }

    override func tearDown() {
        for document in documents { document.close() }
        documents = []
        if !savedCommon.isEmpty { _ = EditorCore.setCommonSettings(savedCommon, section: "Common") }
        savedCommon = [:]
        EditorTextView.messageHandler = nil
        InputDialog.runHook = nil
        FavoriteDialog.current?.close()
        ProfileManagerDialog.runModalHook = nil
        FunctionKeyBarView.currentModifierFlags = { NSEvent.modifierFlags }
        try? FileManager.default.removeItem(at: directory)
    }

    private func makeDocument(_ text: String = "") -> SakuraDocument {
        let document = SakuraDocument()
        document.makeWindowControllers()
        documents.append(document)
        if !text.isEmpty, let view = document.editorWindowController?.textView {
            view.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
        }
        return document
    }

    private func view(_ document: SakuraDocument) throws -> EditorTextView {
        try XCTUnwrap(document.editorWindowController?.textView)
    }

    private func setCommon(_ values: [String: String]) {
        for key in values.keys where savedCommon[key] == nil {
            savedCommon[key] = EditorCore.commonSetting(section: "Common", key: key) ?? ""
        }
        XCTAssertTrue(EditorCore.setCommonSettings(values, section: "Common"))
    }

    // MARK: - アウトプットウィンドウ（F_WIN_OUTPUT・F_TRACEOUT）

    func testOutputWindowIsSingleAndNotModified() throws {
        let view = try view(makeDocument("abc"))
        view.showOutputWindow(nil)
        let output = try XCTUnwrap(OutputWindow.textView)
        XCTAssertTrue(output.isOutputMode)
        XCTAssertNotEqual(output, view)
        // 2 回目は同じ窓口（原版 m_hwndDebug）
        view.showOutputWindow(nil)
        XCTAssertTrue(OutputWindow.textView === output)
        XCTAssertEqual(documents.count, 2)
        // タイトルは「アウトプット」、文字を足しても保存を確認しない
        view.traceOut("hello", flags: 0)
        XCTAssertEqual(output.document.text, "hello\r\n")
        let document = try XCTUnwrap(output.sakuraDocument)
        XCTAssertEqual(document.displayName, EditorCore.resourceString(34876))
        XCTAssertFalse(document.isDocumentEdited)
        // カーソルは最後（原版 F_GOFILEEND）
        XCTAssertEqual(output.caret.line, 1)
        // ふつうの窓口のタイトルは変わらない
        XCTAssertFalse(view.isOutputMode)
    }

    func testTraceOutFlags() throws {
        let view = try view(makeDocument("12345"))
        view.traceOut("a", flags: 2)
        view.traceOut("[$x]", flags: 3)
        view.traceOut("[$x]", flags: 0)
        let output = try XCTUnwrap(OutputWindow.textView)
        XCTAssertEqual(output.document.text, "a[6][$x]\r\n")
        // 展開すると 2047 文字まで
        let long = String(repeating: "x", count: 3000)
        view.traceOut(long, flags: 3)
        XCTAssertEqual((output.document.text as NSString).length, ("a[6][$x]\r\n" as NSString).length + 2047)
    }

    func testTraceOutMacroErrors() throws {
        let view = try view(makeDocument())
        var errors: [String] = []
        let savedShowError = MacroHost.showError
        MacroHost.showError = { _, text in errors.append(text) }
        defer { MacroHost.showError = savedShowError }
        view.execExternalMacro(path: "Editor.TraceOut();", type: "js")
        XCTAssertEqual(errors.count, 1)
    }

    // MARK: - コマンドの番号（F_GREP・F_GREP_REPLACE・F_DIFF・F_SEARCH_BOX）

    func testCommandNumbersAreRegistered() {
        for code in [31370, 30908, 30911, 30913, 30977, 31101, 31113, 30191] {
            XCTAssertNotNil(CommandTable.selectors[code], "\(code)")
        }
        XCTAssertTrue(MacroHost.commandsHandledHere.contains(32802))
    }

    func testDiffWithoutFileShowsMessage() throws {
        let view = try view(makeDocument("a"))
        view.diffCommand(nil)
        XCTAssertEqual(messages.count, 1)
    }

    func testGrepCommandUsesLastOptionsOrDialog() throws {
        let view = try view(makeDocument("a"))
        var shown = 0
        GrepDialogController.runModal = { _ in
            shown += 1
            return false
        }
        defer { GrepDialogController.runModal = nil }
        view.grepDialogState.lastOptions = nil
        view.grepCommand(nil)
        XCTAssertEqual(shown, 1, "条件がないときはダイアログ")
        view.grepReplaceDialogState.lastOptions = nil
        view.grepReplaceCommand(nil)
        XCTAssertEqual(shown, 2)
    }

    // MARK: - ファンクションキー（F_SHOWFUNCKEY）

    func testFunctionKeyButtonLayout() {
        // 原版 CalcButtonSize：(幅 − 12 − グループの間 × 12) ÷ 12
        XCTAssertEqual(FunctionKeyBarView.buttonWidth(forWidth: 800, groupNum: 4), floor((800 - 12 - 2 * 12) / 12))
        let frames = FunctionKeyBarView.buttonFrames(forWidth: 800, groupNum: 4)
        XCTAssertEqual(frames.count, 12)
        XCTAssertEqual(frames[0].minX, 1)
        // グループの間は 12 空く
        XCTAssertEqual(frames[4].minX - frames[3].maxX, 1 + 12, accuracy: 0.01)
        XCTAssertEqual(frames[1].minX - frames[0].maxX, 1, accuracy: 0.01)
        XCTAssertLessThanOrEqual(frames[11].maxX, 800 - 12)
    }

    func testFunctionKeyLabelsFollowModifiers() throws {
        let view = try view(makeDocument("abc"))
        let bar = FunctionKeyBarView(frame: NSRect(x: 0, y: 0, width: 800, height: 22))
        bar.textView = view
        FunctionKeyBarView.currentModifierFlags = { [] }
        bar.update(force: true)
        for i in 0..<12 {
            let code = FunctionKeyBarView.command(forKey: i, modifiers: 0)
            XCTAssertEqual(bar.codes[i], code)
            XCTAssertEqual(bar.buttons[i].title, code == 0 ? "" : RecentMenu.labelWithoutMnemonic(EditorCore.name(ofCommand: code)))
            if code == 0 { XCTAssertFalse(bar.buttons[i].isEnabled) }
        }
        // Shift を押すと Shift+F1〜F12 の機能
        FunctionKeyBarView.currentModifierFlags = { .shift }
        bar.update()
        XCTAssertEqual(bar.currentModifiers, 1)
        for i in 0..<12 { XCTAssertEqual(bar.codes[i], FunctionKeyBarView.command(forKey: i, modifiers: 1)) }
        // Mac 方式は ⌘ が Ctrl、Windows 方式は control
        XCTAssertEqual(FunctionKeyBarView.modifierState([.command], scheme: .mac), 2)
        XCTAssertEqual(FunctionKeyBarView.modifierState([.control], scheme: .mac), 0)
        XCTAssertEqual(FunctionKeyBarView.modifierState([.control], scheme: .windows), 2)
        XCTAssertEqual(FunctionKeyBarView.modifierState([.option, .shift], scheme: .mac), 5)
    }

    func testFunctionKeyBarToggle() throws {
        let document = makeDocument("abc")
        let controller = try XCTUnwrap(document.editorWindowController)
        setCommon([FunctionKeyBarView.settingKey: "0", "nFUNCKEYWND_Place": "1"])
        controller.applyWindowBarSettings()
        XCTAssertNil(controller.functionKeyBarView)
        controller.textView.toggleWindowBar(menuItem(31101))
        controller.applyWindowBarSettings()
        XCTAssertEqual(EditorCore.commonSetting(section: "Common", key: FunctionKeyBarView.settingKey), "1")
        let bar = try XCTUnwrap(controller.functionKeyBarView)
        XCTAssertNotNil(bar.superview)
        controller.textView.toggleWindowBar(menuItem(31101))
        controller.applyWindowBarSettings()
        XCTAssertNil(controller.functionKeyBarView)
    }

    private func menuItem(_ code: Int) -> NSMenuItem {
        let item = NSMenuItem(title: "", action: nil, keyEquivalent: "")
        item.tag = code
        return item
    }

    // MARK: - 履歴の管理（F_FAVORITE）

    func testFavoriteDialogTabsAndDelete() throws {
        for key in ["s63-one", "s63-two", "s63-three"] { EditorCore.addSearchKey(key) }
        let dialog = try XCTUnwrap(FavoriteDialog())
        defer { dialog.close() }
        XCTAssertEqual(dialog.tabs.segmentCount, 9)
        XCTAssertEqual((0..<9).map { dialog.tabs.label(forSegment: $0) ?? "" }, dialog.histories.map(\.caption))
        // 検索のタブ（原版の順で 4 つ目）
        dialog.selectTab(HistoryKind.searchKey.rawValue)
        let history = dialog.history
        XCTAssertEqual(history.itemText(0), "s63-three")
        let list = try XCTUnwrap(dialog.list)
        XCTAssertEqual(list.rows.count, history.itemCount)
        XCTAssertEqual(list.rows[0][1], "s63-three")
        // 選択項目の削除（一番上）
        dialog.selectRows([0])
        XCTAssertEqual(dialog.deleteSelected(), 1)
        XCTAssertEqual(history.itemText(0), "s63-two")
        XCTAssertEqual(EditorCore.searchKeyHistory.first, "s63-two")
        // すべて削除は確認する
        var asked: [String] = []
        let savedConfirm = FavoriteDialog.confirm
        FavoriteDialog.confirm = { text, _ in asked.append(text); return false }
        defer { FavoriteDialog.confirm = savedConfirm }
        dialog.deleteAll()
        XCTAssertEqual(asked.count, 1)
        XCTAssertTrue(asked[0].contains(history.caption), asked[0])
        XCTAssertGreaterThan(history.itemCount, 0, "いいえ なら消さない")
    }

    func testFavoriteDialogAddEditAndSort() throws {
        let dialog = try XCTUnwrap(FavoriteDialog())
        defer { dialog.close() }
        dialog.selectTab(HistoryKind.command.rawValue)
        let history = dialog.history
        XCTAssertTrue(history.editable)
        history.deleteAllItems()
        var prompts: [String] = []
        InputDialog.runHook = { title, _, text in
            prompts.append(title)
            return text.isEmpty ? "zz-added" : text + "-edited"
        }
        dialog.addItem()
        dialog.addItem()	// 同じ文字は一つ
        InputDialog.runHook = { _, _, _ in "aa-second" }
        dialog.addItem()
        XCTAssertEqual(history.itemCount, 2)
        XCTAssertEqual(prompts.first, EditorCore.resourceString(FavoriteDialog.Str.add))
        // 2 列目（文字）で並べ替え（大文字小文字を区別しない昇順、もう一度押すと降順）
        dialog.sort(column: 1, reverse: true)
        XCTAssertEqual(dialog.list?.rows.map { $0[1] }, ["aa-second", "zz-added"])
        dialog.sort(column: 1, reverse: true)
        XCTAssertEqual(dialog.list?.rows.map { $0[1] }, ["zz-added", "aa-second"])
        XCTAssertTrue(dialog.list?.table.tableColumns[1].title.hasSuffix("▲") ?? false)
        // 編集
        dialog.selectRows([0])
        InputDialog.runHook = { _, _, text in text + "-edited" }
        dialog.editItem()
        XCTAssertNotEqual(history.findItem("zz-added-edited"), -1)
        // 右クリックのメニューの項目（原版 RightMenu）
        let menu = dialog.makeRightMenu()
        XCTAssertEqual(menu.items.filter { !$0.isSeparatorItem }.map(\.tag), [100, 102, 200, 201, 202, 203])
    }

    func testFavoriteCheckIsSavedOnClose() throws {
        let file = directory.appendingPathComponent("fav.txt")
        try "x".write(to: file, atomically: true, encoding: .utf8)
        let document = try SakuraDocument(contentsOf: file, ofType: "public.plain-text")
        document.makeWindowControllers()
        documents.append(document)
        document.addToRecent()
        let dialog = try XCTUnwrap(FavoriteDialog())
        dialog.selectTab(HistoryKind.file.rawValue)
        let index = dialog.history.findItem(file.path)
        XCTAssertGreaterThanOrEqual(index, 0)
        XCTAssertFalse(dialog.history.isFavorite(index))
        dialog.setFavoriteCheck(index: index, true)
        dialog.close()
        XCTAssertTrue(HistoryList(kind: .file).isFavorite(HistoryList(kind: .file).findItem(file.path)))
        HistoryList(kind: .file).setFavorite(false, at: HistoryList(kind: .file).findItem(file.path))
    }

    func testFavoriteRefreshMessage() throws {
        let dialog = try XCTUnwrap(FavoriteDialog())
        defer { dialog.close() }
        XCTAssertFalse(dialog.refreshList())
        EditorCore.addSearchKey("s63-refresh-\(UUID().uuidString)")
        XCTAssertTrue(dialog.refreshList())
        XCTAssertTrue(dialog.refreshMessage.contains(HistoryList(kind: .searchKey).caption), dialog.refreshMessage)
    }

    func testFavoriteAndProfileDialogsAreNotTruncated() throws {
        let favorite = try XCTUnwrap(FavoriteDialog())
        defer { favorite.close() }
        let profile = try XCTUnwrap(ProfileManagerDialog())
        let input = try XCTUnwrap(InputDialog(title: "t", message: EditorCore.resourceString(FavoriteDialog.Str.addPrompt), text: "", maxLength: 10))
        var problems: [String] = []
        problems += PropLayoutTests.truncated(favorite.page).map { "IDD_FAVORITE: \($0)" }
        problems += PropLayoutTests.truncated(profile.page).map { "IDD_PROFILEMGR: \($0)" }
        problems += PropLayoutTests.truncated(input.page).map { "IDD_INPUT1: \($0)" }
        XCTAssertEqual(problems, [], problems.joined(separator: "\n"))
        // タブは全部見える
        XCTAssertLessThanOrEqual(favorite.tabs.frame.maxX, favorite.page.view.frame.width)
    }

    /// 起動時のプロファイルマネージャを閉じたとき（核心库の起動前）に AppKit が無題を開こうとしても書類を作らない（作ると落ちる）。起動の終わりで開く
    func testUntitledIsDeferredUntilCoreStarts() {
        defer { LaunchOptions.untitledDeferred = false }
        LaunchOptions.untitledDeferred = false
        XCTAssertFalse(LaunchOptions.shouldAppKitOpenUntitled(opens: true, coreStarted: false))
        XCTAssertTrue(LaunchOptions.untitledDeferred, "起動の終わりで開く")
        LaunchOptions.untitledDeferred = false
        XCTAssertTrue(LaunchOptions.shouldAppKitOpenUntitled(opens: true, coreStarted: true))
        XCTAssertFalse(LaunchOptions.shouldAppKitOpenUntitled(opens: false, coreStarted: false))
        XCTAssertFalse(LaunchOptions.untitledDeferred)
    }

    // MARK: - マクロの取消の窓口が開いているときの命令

    /// キャンセル確認待ち時間を過ぎて取消の窓口（モーダル）が出ていても、マクロの FileSave で保存する
    /// （界面测试 makeLongFile で見つけた。sendAction はモーダルの窓口から書類に届かない）
    func testFileSaveWhileMacroCancelPanelIsShown() throws {
        let url = directory.appendingPathComponent("cancel-save.txt")
        try "line1\n".write(to: url, atomically: true, encoding: .utf8)
        let document = try SakuraDocument(contentsOf: url, ofType: "public.plain-text")
        document.makeWindowControllers()
        documents.append(document)
        let view = try view(document)
        let saved = EditorCore.commonSetting(section: "Macro", key: "nMacroCancelTimer") ?? "10"
        EditorCore.setCommonSetting("1", section: "Macro", key: "nMacroCancelTimer")
        defer {
            EditorCore.setCommonSetting(saved, section: "Macro", key: "nMacroCancelTimer")
            JSMacroRunner.cancelPanelDidShow = nil
        }
        var shown = false
        JSMacroRunner.cancelPanelDidShow = { _ in shown = true }
        XCTAssertTrue(JSMacroRunner(view: view, source: "var t = new Date().getTime(); while (new Date().getTime() - t < 1500) { GetLineCount(0); }\n"
                                    + "GoFileEnd(); InsText('line2'); FileSave();", path: "").run())
        XCTAssertTrue(shown, "取消の窓口が出た")
        let deadline = Date().addingTimeInterval(5)
        while document.isDocumentEdited && Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.05)) }
        XCTAssertFalse(document.isDocumentEdited, "保存した")
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), "line1\nline2")
    }

    // MARK: - プロファイルマネージャ（F_PROFILEMGR）

    private func withProfileSettings(_ body: () throws -> Void) rethrows {
        let path = EditorCore.profileSettingsFilePath
        let saved = try? Data(contentsOf: URL(fileURLWithPath: path))
        defer {
            if let saved { try? saved.write(to: URL(fileURLWithPath: path)) } else { try? FileManager.default.removeItem(atPath: path) }
        }
        try? FileManager.default.removeItem(atPath: path)
        try body()
    }

    func testProfileManagerCreateRenameDelete() throws {
        try withProfileSettings {
            var errors: [String] = []
            let savedError = ProfileManagerDialog.showError
            ProfileManagerDialog.showError = { text, _ in errors.append(text) }
            defer { ProfileManagerDialog.showError = savedError }
            let dialog = try XCTUnwrap(ProfileManagerDialog())
            // 第 68 步：sakura_prof.ini が無いときは原版 v2.4.3 と同じく「(default)*」、デフォルト解除が使える
            XCTAssertEqual(dialog.items, ["(default)*"])
            XCTAssertTrue(dialog.page.isEnabled("IDC_BUTTON_PROF_DEFCLEAR"))
            XCTAssertFalse(dialog.page.isEnabled("IDC_BUTTON_PROF_DELETE"))
            InputDialog.runHook = { _, _, _ in "Work" }
            dialog.createProfile()
            XCTAssertEqual(dialog.items, ["(default)*", "Work"])
            XCTAssertEqual(EditorCore.readProfileSettings()?.profiles, ["Work"])
            // 同じ名前（大文字小文字を区別しない）・使えない文字
            InputDialog.runHook = { _, _, _ in "work" }
            dialog.createProfile()
            InputDialog.runHook = { _, _, _ in "a/b" }
            dialog.createProfile()
            XCTAssertEqual(errors, [EditorCore.resourceString(ProfileManagerDialog.Str.errAlready),
                                    EditorCore.resourceString(ProfileManagerDialog.Str.errInvalidChar)])
            // デフォルトにして名前変更（「*」はそのまま）
            dialog.selectedIndex = 1
            dialog.buttonClicked("IDC_BUTTON_PROF_DEFSET")
            XCTAssertEqual(dialog.items, ["(default)", "Work*"])
            XCTAssertEqual(EditorCore.readProfileSettings()?.defaultIndex, 1)
            InputDialog.runHook = { _, _, _ in "Office" }
            dialog.renameProfile()
            XCTAssertEqual(dialog.items, ["(default)", "Office*"])
            XCTAssertEqual(EditorCore.readProfileSettings()?.profiles, ["Office"])
            // デフォルト解除・削除
            dialog.buttonClicked("IDC_BUTTON_PROF_DEFCLEAR")
            XCTAssertEqual(EditorCore.readProfileSettings()?.defaultIndex, -1)
            dialog.selectedIndex = 1
            dialog.deleteProfile()
            XCTAssertEqual(dialog.items, ["(default)"])
            XCTAssertEqual(EditorCore.readProfileSettings()?.profiles, [])
        }
    }

    func testProfileManagerStartAndDefaultSelect() throws {
        try withProfileSettings {
            let settings = ProfileSettings()
            settings.profiles = ["Home", "Work"]
            settings.defaultIndex = -1
            XCTAssertTrue(EditorCore.writeProfileSettings(settings))
            let dialog = try XCTUnwrap(ProfileManagerDialog())
            XCTAssertEqual(dialog.items, ["(default)", "Home", "Work"])
            dialog.selectedIndex = 2
            dialog.page.setChecked("IDC_CHECK_PROF_DEFSTART", true)
            dialog.buttonClicked("IDOK")
            XCTAssertEqual(dialog.profileName, "Work")
            // 「デフォルト設定にして起動」：選んだプロファイルがデフォルトに
            let saved = try XCTUnwrap(EditorCore.readProfileSettings())
            XCTAssertEqual(saved.defaultIndex, 2)
            XCTAssertTrue(saved.defaultSelect)
            // 起動のときは聞かずにデフォルト（原版 TrySelectProfile）
            XCTAssertEqual(EditorCore.selectStartupProfile(showManager: false, profileArgument: nil), "Work")
            XCTAssertNil(EditorCore.selectStartupProfile(showManager: true, profileArgument: nil))
            XCTAssertEqual(EditorCore.selectStartupProfile(showManager: false, profileArgument: "Home"), "Home")
        }
    }

    func testProfileManagerFromMenuLaunchesOtherProfile() throws {
        try withProfileSettings {
            var launched: [String] = []
            let savedLaunch = ProfileManagerDialog.launchApp
            ProfileManagerDialog.launchApp = { launched.append($0) }
            defer { ProfileManagerDialog.launchApp = savedLaunch }
            let settings = ProfileSettings()
            settings.profiles = ["Other"]
            settings.defaultIndex = -1
            XCTAssertTrue(EditorCore.writeProfileSettings(settings))
            ProfileManagerDialog.runModalHook = { dialog in
                dialog.selectedIndex = 1
                dialog.buttonClicked("IDOK")
                return true
            }
            NSApp.showProfileManager(nil)
            XCTAssertEqual(launched, ["Other"])
        }
    }

    // MARK: - コマンドライン引数（原版 CCommandLine の単体テストと同じ場合）

    private func parse(_ args: [String]) -> CommandLineOptions {
        CommandLineOptions.parse(args, currentDirectory: "/tmp/cwd", readFile: { [unowned self] path in
            try? String(contentsOfFile: path.replacingOccurrences(of: "/tmp/cwd", with: directory.path), encoding: .utf8)
        })
    }

    func testCommandLineFlags() {
        XCTAssertEqual(parse([]), CommandLineOptions())
        XCTAssertTrue(parse(["-NOWIN"]).noWindow)
        XCTAssertTrue(parse(["-nowin"]).noWindow, "大文字小文字を区別しない")
        let grep = parse(["-GREPMODE"])
        XCTAssertTrue(grep.grepMode)
        XCTAssertEqual(grep.docType, "grepout")
        XCTAssertTrue(parse(["-GREPDLG"]).grepDialog)
        let debug = parse(["-DEBUGMODE"])
        XCTAssertTrue(debug.debugMode)
        XCTAssertEqual(debug.docType, "output")
        XCTAssertEqual(parse(["-TYPE=c", "-DEBUGMODE"]).docType, "c", "-TYPE が先なら -TYPE")
        XCTAssertTrue(parse(["-R"]).viewMode)
        XCTAssertEqual(parse(["-GROUP=2"]).group, 2)
        XCTAssertEqual(parse(["-M=test.mac"]).macro, "test.mac")
        XCTAssertEqual(parse(["-MTYPE=js"]).macroType, "js")
        XCTAssertEqual(parse(["-PROF=WorkProfile"]).profileName, "WorkProfile")
        XCTAssertEqual(parse(["-PROF="]).profileName, "", "-PROF は値なしでもよい")
        XCTAssertTrue(parse(["-PROFMGR"]).profileManager)
        XCTAssertFalse(parse(["-NOWINX"]).noWindow, "知らないオプションは無視")
    }

    func testCommandLineValues() {
        let o = parse(["-X=123", "-Y=45", "-VX=6", "-VY=7", "-SX=800", "-SY=600", "-WX=-10", "-WY=20", "-CODE=4"])
        XCTAssertEqual(o.cursorX, 122)
        XCTAssertEqual(o.cursorY, 44)
        XCTAssertEqual(o.viewLeftCol, 5)
        XCTAssertEqual(o.viewTopLine, 6)
        XCTAssertEqual(o.windowSizeX, 799, "原版と同じく 1 引く")
        XCTAssertEqual(o.windowSizeY, 599)
        XCTAssertEqual(o.windowOriginX, -10)
        XCTAssertEqual(o.windowOriginY, 20)
        XCTAssertEqual(o.charCode, 4)
        XCTAssertEqual(parse(["-X:3"]).cursorX, 2, "「:」も使える")
        XCTAssertEqual(parse(["-X=\"3\""]).cursorX, 2, "値の前後の「\"」")
        XCTAssertEqual(parse(["-X="]).cursorX, -1, "値がないものはオプションでない")
        XCTAssertEqual(parse(["-TYPE=TooLongTypeName"]).docType, "TooLong", "MAX_DOCTYPE_LEN")
        XCTAssertEqual(parse(["-CODE=abc"]).charCode, 0, "_wtoi")
        XCTAssertNil(parse([]).windowOriginX)
    }

    func testCommandLineGrepOptions() {
        let o = parse(["-GKEY=a\"\"b", "-GREPR=", "-GFILE=*.c", "-GFOLDER=src", "-GOPT=SLRWPUHFBDCOE2K", "-GCODE=4"])
        XCTAssertEqual(o.grepKey, "a\"b")
        XCTAssertTrue(o.grepReplace)
        XCTAssertEqual(o.grepReplacement, "")
        XCTAssertEqual(o.grepFile, "*.c")
        XCTAssertEqual(o.grepFolder, "src")
        XCTAssertTrue(o.grepSubFolder && o.grepMatchCase && o.grepRegularExpression && o.grepWholeWord)
        XCTAssertEqual(o.grepOutputLineType, 1)
        XCTAssertTrue(o.grepStdout)
        XCTAssertFalse(o.grepHeader)
        XCTAssertTrue(o.grepFileOnly && o.grepBaseFolder && o.grepSeparateFolder && o.grepPaste && o.grepBackup && o.grepExceptFileRegexp)
        XCTAssertEqual(o.grepOutputStyle, 2)
        XCTAssertEqual(o.grepCharSet, 4, "-GCODE が後")
        XCTAssertEqual(parse(["-GOPT=N"]).grepOutputLineType, 2)
        XCTAssertEqual(parse(["-GOPT=K"]).grepCharSet, 99)
        XCTAssertTrue(parse(["-GOPT=X"]).grepCurFolder)
        let options = o.grepOptions(baseFolder: "/base")
        XCTAssertEqual(options.key, "a\"b")
        XCTAssertEqual(options.files, "*.c")
        XCTAssertEqual(GrepCore.splitFolders(options.folders, base: "/"), ["/base/src"])
        XCTAssertTrue(options.replace)
        XCTAssertFalse(options.header)
        XCTAssertEqual(options.charSet, 4)
    }

    func testCommandLineFiles() {
        let o = parse(["a.txt", "-Y=2", "/abs/b.txt", "\"c d.txt\"", "file:///x/y%20z.txt", "--", "-R", "-X=1"])
        XCTAssertEqual(o.path, "/tmp/cwd/a.txt")
        XCTAssertEqual(o.files, ["/abs/b.txt", "/tmp/cwd/c d.txt", "/x/y z.txt", "/tmp/cwd/-R", "/tmp/cwd/-X=1"])
        XCTAssertEqual(o.cursorY, 1)
        XCTAssertFalse(o.viewMode, "-- より後ろはファイル名")
        XCTAssertTrue(parse(["\"-R\""]).viewMode, "引用符で囲んだオプション")
        XCTAssertEqual(parse(["~/x.txt"]).path, NSHomeDirectory() + "/x.txt")
    }

    func testCommandLineSkipsSystemArguments() {
        let o = parse(["-NSDocumentRevisionsDebugMode", "YES", "-ApplePersistenceIgnoreState", "YES", "-SakuraUITesting", "YES",
                       "-psn_0_12345", "-R", "f.txt"])
        XCTAssertTrue(o.viewMode)
        XCTAssertEqual(o.allFiles, ["/tmp/cwd/f.txt"])
    }

    func testCommandLineResponseFile() throws {
        // 原版 CTextInputStream::ReadLineW は改行を取って区切りなしでつなぐので行末に空白
        try "-X=5 -Y=6 \n\"sp ace.txt\" -@=other.txt".write(to: directory.appendingPathComponent("resp.txt"), atomically: true, encoding: .utf8)
        try "-R".write(to: directory.appendingPathComponent("other.txt"), atomically: true, encoding: .utf8)
        let o = parse(["-@=resp.txt", "first.txt"])
        XCTAssertEqual(o.cursorX, 4)
        XCTAssertEqual(o.cursorY, 5)
        XCTAssertEqual(o.allFiles, ["/tmp/cwd/first.txt", "/tmp/cwd/sp ace.txt"])
        XCTAssertFalse(o.viewMode, "応答ファイルの中の -@ は読まない")
        XCTAssertEqual(CommandLineOptions.split("a \"b c\" -X=\"1 2\" \"d\"\"e\""), ["a", "\"b c\"", "-X=\"1 2\"", "\"d\"\"e\""])
    }

    func testCommandLineApplyToDocument() throws {
        let text = (1...200).map { "line\($0) abcdefghij" }.joined(separator: "\n")
        let document = makeDocument(text)
        let view = try view(document)
        var o = parse(["-X=4", "-Y=10", "-TYPE=c", "-R", "-WX=40", "-WY=60", "-SX=701", "-SY=501"])
        LaunchOptions.apply(to: view, isNew: true, options: o)
        XCTAssertEqual(view.caret.line, 9)
        XCTAssertEqual(view.caret.column, 3)
        XCTAssertTrue(view.document.viewMode)
        XCTAssertEqual(view.document.typeIndex, EditorCore.typeIndex(ofExtension: "c"))
        let window = try XCTUnwrap(view.window)
        let screen = try XCTUnwrap((window.screen ?? NSScreen.main)?.frame)
        XCTAssertEqual(window.frame.width, 700)
        XCTAssertEqual(window.frame.height, 500)
        XCTAssertEqual(window.frame.minX - screen.minX, 40)
        XCTAssertEqual(screen.maxY - window.frame.maxY, 60)
        // 行の長さより右の -X は行末、行数より下の -Y は最後の行
        o = parse(["-X=999", "-Y=999"])
        LaunchOptions.apply(to: view, isNew: false, options: o)
        XCTAssertEqual(view.caret.line, 199)
        XCTAssertEqual(view.caret.column, view.document.lineLength(at: 199))
        // -VX・-VY：両方あるとき表示の先頭
        o = parse(["-VX=1", "-VY=50"])
        LaunchOptions.apply(to: view, isNew: false, options: o)
        XCTAssertEqual(view.topVisibleRow, 49)
    }
}
