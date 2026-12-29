// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import Carbon
import XCTest

/// 第 4 次全面重测で「自動では測れない」とした 25 項目の収尾（2026-12-16）。
/// 構建した App を実際に操作して確かめ、截图（「f25-」で始まる）を残す。
/// 設定は測試モードの一時フォルダー（ユーザーの設定は変えない）。入力法は切り替えない
final class Final25UITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    override func tearDown() {
        if let run = testRun, run.totalFailureCount > 0, let app, app.windows.firstMatch.exists {
            let shot = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
            shot.name = "f25-failure"
            shot.lifetime = .keepAlways
            add(shot)
        }
        app?.terminate()
        app = nil
    }

    // MARK: - 共通

    private func launch(_ extra: [String] = [], settings: [String] = []) {
        app?.terminate()
        app = XCUIApplication()
        var arguments = ["-SakuraUITesting", "YES", "-ApplePersistenceIgnoreState", "YES", "-AppleLanguages", "(ja)",
                         "-SakuraUITestingHome", "final25-\(UUID().uuidString.prefix(8))"] + extra
        if !settings.isEmpty { arguments += ["-SakuraUITestingSettings", settings.joined(separator: ";")] }
        app.launchArguments = arguments
        app.launch()
        XCTAssertTrue(editor.waitForExistence(timeout: 10), "起動して編集窓口が出た")
        _ = waitFor(timeout: 10) { self.editor.isHittable }
        _ = waitFor(timeout: 6) { self.app.dialogs.count == 0 }
        usleep(500_000)
    }

    private var editor: XCUIElement { app.textViews["editor"].firstMatch }

    private func waitFor(timeout: TimeInterval = 5, _ condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return true }
            usleep(200_000)
        }
        return condition()
    }

    private func shot(_ element: XCUIScreenshotProviding, _ name: String) {
        let a = XCTAttachment(screenshot: element.screenshot())
        a.name = "f25-" + name
        a.lifetime = .keepAlways
        add(a)
    }

    private func documentWindow(_ name: String) -> XCUIElement {
        app.windows.matching(NSPredicate(format: "title == %@ OR title BEGINSWITH %@", name, name + " ")).firstMatch
    }

    /// 今の入力法が英字（ABC 等）か。英字でなければ文字の入力を伴う確認は飛ばす（入力法を切り替えない約束）
    private var asciiInput: Bool {
        guard let source = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue(),
              let raw = TISGetInputSourceProperty(source, kTISPropertyInputSourceIsASCIICapable) else { return false }
        let capable = Unmanaged<CFBoolean>.fromOpaque(raw).takeUnretainedValue() == kCFBooleanTrue
        guard let idRaw = TISGetInputSourceProperty(source, kTISPropertyInputSourceID) else { return capable }
        let id = Unmanaged<CFString>.fromOpaque(idRaw).takeUnretainedValue() as String
        return capable && id.hasPrefix("com.apple.keylayout.")
    }

    /// テストプログラムから見えるフォルダー（App から見ると沙盒の外）
    private func makeFolder(_ files: [String: String]) throws -> URL {
        let dir = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("SakuraMacUITest/final25-\(UUID().uuidString.prefix(8))")
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            for (name, text) in files {
                let url = dir.appendingPathComponent(name)
                try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try text.write(to: url, atomically: true, encoding: .utf8)
            }
        } catch {
            throw XCTSkip("测试程序写不了 \(dir.path)：\(error)")
        }
        return dir
    }

    /// 表の各行の文字（列の順）
    private func rows(_ table: XCUIElement) -> [[String]] {
        table.tableRows.allElementsBoundByIndex.map { row in
            row.staticTexts.allElementsBoundByIndex.map { ($0.value as? String) ?? $0.label }
        }
    }

    /// 表の列名（ヘッダーのボタン）。見つからなければ nil
    private func header(_ container: XCUIElement, _ title: String) -> XCUIElement? {
        let candidates = [container.buttons[title], container.groups.buttons[title], app.buttons[title]]
        return candidates.first { $0.exists }
    }

    // MARK: - A 1-6 キーワードを指定してタグジャンプの列名（原版 IDC_LIST_TAGJUMP は LVS_NOSORTHEADER：押しても何も起きない）

    func testTagJumpListHeadersDoNothing() throws {
        guard asciiInput else { throw XCTSkip("入力法が英字でないので飛ばす（キーワードの入力が要る。入力法は切り替えない）") }
        let dir = try makeFolder([
            "tags": "!_TAG_FILE_SORTED\t1\t/sorted/\nTagA\tb.txt\t1;\"\tf\nTagB\ta.txt\t3;\"\tv\nTagC\tc.txt\t2;\"\tm\n",
            "a.txt": "one\ntwo\nthree\n", "b.txt": "b\n", "c.txt": "c\nc2\n", "main.txt": "TagB\n",
        ])
        defer { try? FileManager.default.removeItem(at: dir) }
        launch(["-SakuraUITestingOpenPath", dir.appendingPathComponent("main.txt").path])
        guard documentWindow("main.txt").waitForExistence(timeout: 10) else {
            throw XCTSkip("沙盒の外のファイルを直接は開けない（-SakuraUITestingOpenPath）")
        }
        let search = app.menuBars.menuBarItems["検索"]
        search.click()
        search.menuItems.matching(NSPredicate(format: "title BEGINSWITH 'キーワードを指定してタグジャンプ'")).firstMatch.click()
        let keyword = app.comboBoxes["IDC_KEYWORD"]
        XCTAssertTrue(keyword.waitForExistence(timeout: 5), "タグジャンプの対話框")
        keyword.click()
        keyword.typeKey("a", modifierFlags: .command)
        keyword.typeText("Tag")
        let table = app.tables["IDC_LIST_TAGJUMP_table"]
        XCTAssertTrue(waitFor(timeout: 5) { self.rows(table).count == 3 }, "3 件：\(rows(table))")
        let before = rows(table)
        let dialog = app.dialogs.containing(.table, identifier: "IDC_LIST_TAGJUMP_table").firstMatch
        XCTAssertTrue(dialog.exists, "対話框")
        for title in ["キーワード", "階層", "行番号", "種類", "ファイル名", "備考"] {
            guard let button = header(dialog, title) else { return XCTFail("列名「\(title)」が見つからない") }
            button.click()
            usleep(300_000)
            XCTAssertEqual(rows(table), before, "「\(title)」を押しても並びは変わらない")
            XCTAssertTrue(header(dialog, title) != nil, "列名「\(title)」はそのまま（印が付かない）")
        }
        shot(dialog, "1-6-tagjump-after-header-clicks")
        app.buttons["IDCANCEL"].firstMatch.click()
    }

    // MARK: - A 7-12 ブックマークの一覧（原版 CDlgFuncList：列名で並べ替え・同じ列は昇順・降順、「 *」の印）

    func testBookmarkListHeadersAndButtons() throws {
        launch(["-SakuraUITestingOpenFile", "f25.txt"])
        editor.click()
        editor.typeKey(XCUIKeyboardKey.upArrow.rawValue, modifierFlags: .command)
        editor.typeKey(XCUIKeyboardKey.downArrow.rawValue, modifierFlags: [])		// line2
        editor.typeKey(XCUIKeyboardKey.F2.rawValue, modifierFlags: .command)
        editor.typeKey(XCUIKeyboardKey.downArrow.rawValue, modifierFlags: [])
        editor.typeKey(XCUIKeyboardKey.downArrow.rawValue, modifierFlags: [])		// line4
        editor.typeKey(XCUIKeyboardKey.F2.rawValue, modifierFlags: .command)
        editor.typeKey(XCUIKeyboardKey.upArrow.rawValue, modifierFlags: .command)
        let menu = app.menuBars.menuBarItems["検索"]
        menu.click()
        let submenu = menu.menuItems["ブックマーク"]
        submenu.hover()
        submenu.menuItems["ブックマークの一覧..."].click()
        let dialog = app.dialogs["ブックマーク"]
        XCTAssertTrue(dialog.waitForExistence(timeout: 5), "ブックマークの一覧")
        let table = dialog.tables["IDC_LIST_FL_table"]
        XCTAssertTrue(waitFor { self.rows(table).count == 2 }, "\(rows(table))")
        func lines() -> [String] { rows(table).map { $0.first ?? "" } }
        XCTAssertEqual(lines(), ["2", "4"], "最初は行の昇順")
        XCTAssertNotNil(header(dialog, "行 *"), "行に印")
        shot(dialog, "7-bookmark-initial")
        // 7 行：もう一度押すと降順
        header(dialog, "行 *")?.click()
        XCTAssertTrue(waitFor { lines() == ["4", "2"] }, "行の降順：\(rows(table))")
        // 8 桁：桁で並べ替え（印が桁へ移る）
        header(dialog, "桁")?.click()
        XCTAssertTrue(waitFor { self.header(dialog, "桁 *") != nil }, "桁に印")
        XCTAssertNotNil(header(dialog, "行"))
        // 9 テキスト：別の列へ移るときは昇順・降順を引き継ぐ（原版 m_bSortDesc は同じ列のときだけ反転）。今は降順
        header(dialog, "テキスト")?.click()
        XCTAssertTrue(waitFor { self.header(dialog, "テキスト *") != nil }, "テキストに印")
        func texts() -> [String] { rows(table).map { $0.count > 2 ? $0[2] : "" } }
        XCTAssertEqual(texts(), ["line4", "line2"], "テキストの降順（引き継ぎ）：\(rows(table))")
        shot(dialog, "9-bookmark-sorted-by-text-desc")
        header(dialog, "テキスト *")?.click()
        XCTAssertTrue(waitFor { texts() == ["line2", "line4"] }, "もう一度でテキストの昇順：\(rows(table))")
        // 4 列目（備考。原版は名前なし、並べ替えると「*」）
        let fourth = dialog.tables["IDC_LIST_FL_table"].groups.buttons.element(boundBy: 3)
        if fourth.exists {
            fourth.click()
            XCTAssertTrue(waitFor { self.header(dialog, "*") != nil }, "4 列目に印")
        }
        header(dialog, "行")?.click()
        XCTAssertTrue(waitFor { self.header(dialog, "行 *") != nil })
        if lines() != ["2", "4"] { header(dialog, "行 *")?.click() }
        XCTAssertTrue(waitFor { lines() == ["2", "4"] }, "行の昇順に戻す：\(rows(table))")
        // 10 ▼（原版 IDC_BUTTON_MENU：メニュー）
        dialog.buttons["IDC_BUTTON_MENU"].click()
        let popup = app.menus.firstMatch
        XCTAssertTrue(popup.waitForExistence(timeout: 3), "▼ でメニューが出る")
        let titles = popup.menuItems.allElementsBoundByIndex.map(\.title).filter { !$0.isEmpty }
        XCTAssertFalse(titles.isEmpty)
        app.typeKey(XCUIKeyboardKey.escape.rawValue, modifierFlags: [])
        // 11 ■（原版 IDC_BUTTON_WINSIZE：窓口の大きさを覚えるかの切り替え）
        let winsize = dialog.checkBoxes["IDC_BUTTON_WINSIZE"]
        let state = winsize.value as? Int
        winsize.click()
        XCTAssertNotEqual(winsize.value as? Int, state, "■ が切り替わる")
        winsize.click()
        XCTAssertEqual(winsize.value as? Int, state)
        // コピー
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("jp.sakura-editor.uitesting"))
        pasteboard.clearContents()
        if dialog.buttons["IDC_BUTTON_COPY"].isEnabled {
            dialog.buttons["IDC_BUTTON_COPY"].click()
            XCTAssertTrue(waitFor { (pasteboard.string(forType: .string) ?? "").contains("line4") }, "コピー：\(pasteboard.string(forType: .string) ?? "")")
        }
        // 12 IDOK：選んだブックマークの行へ
        table.tableRows.element(boundBy: 1).click()
        dialog.buttons["IDOK"].click()
        let rowCol = app.staticTexts["statusBar.rowCol"].firstMatch
        XCTAssertTrue(waitFor { ((rowCol.value as? String) ?? "").replacingOccurrences(of: " ", with: "").hasPrefix("4行") },
                      "ジャンプで 4 行へ：\(rowCol.value ?? "")")
        shot(app.windows.firstMatch, "12-bookmark-jump")
        // IDCANCEL：閉じる
        if dialog.exists {
            dialog.buttons["IDCANCEL"].click()
            XCTAssertTrue(waitFor { !dialog.exists }, "キャンセルで閉じる")
        }
    }

    // MARK: - A 13-14 ファイルツリーの IDOK（選んだファイルを開く）・IDCANCEL（閉じる）

    func testFileTreeOkAndCancel() throws {
        guard asciiInput else { throw XCTSkip("入力法が英字でないので飛ばす（フォルダーの入力が要る。入力法は切り替えない）") }
        let dir = try makeFolder(["a.txt": "alpha\n", "sub/b.txt": "beta\n"])
        defer { try? FileManager.default.removeItem(at: dir) }
        launch()
        let menu = app.menuBars.menuBarItems["検索"]
        menu.click()
        menu.menuItems["ファイルツリー"].click()
        let panel = app.dialogs["ファイルツリー"]
        XCTAssertTrue(panel.waitForExistence(timeout: 5), "ファイルツリー")
        panel.buttons["設定(S)"].click()
        let dialog = app.dialogs["ファイルツリー設定"]
        XCTAssertTrue(dialog.waitForExistence(timeout: 5))
        let path = dialog.textFields["IDC_EDIT_PATH"]
        path.click()
        path.typeKey("a", modifierFlags: .command)
        path.typeText(dir.path)
        dialog.buttons["更新(P)"].click()
        dialog.buttons["OK"].click()
        let tree = panel.outlines["IDC_TREE_FL_outline"]
        XCTAssertTrue(waitFor { tree.outlineRows.count > 0 }, "ツリー")
        tree.outlineRows.firstMatch.disclosureTriangles.firstMatch.click()
        let file = tree.staticTexts["a.txt"]
        XCTAssertTrue(file.waitForExistence(timeout: 5), "a.txt")
        file.click()
        shot(panel, "13-filetree-selected")
        // 13 IDOK：選んだファイルを開く
        panel.buttons["IDOK"].click()
        XCTAssertTrue(documentWindow("a.txt").waitForExistence(timeout: 10), "ジャンプ（IDOK）でファイルを開いた")
        // 14 IDCANCEL：ファイルツリーを閉じる
        if !panel.exists {
            menu.click()
            menu.menuItems["ファイルツリー"].click()
            XCTAssertTrue(panel.waitForExistence(timeout: 5))
        }
        panel.buttons["IDCANCEL"].click()
        XCTAssertTrue(waitFor { !panel.exists }, "キャンセル（IDCANCEL）で閉じる")
    }

    // MARK: - A 15 バージョン情報の URL（測試モードではブラウザーを開かずに URL を記録：AboutPanel.openURL）

    func testAboutURLOpensProjectPage() {
        launch()
        let board = NSPasteboard(name: NSPasteboard.Name("jp.sakura-editor.uitesting.openedURL"))
        board.clearContents()
        let help = app.menuBars.menuBarItems["ヘルプ"]
        help.click()
        help.menuItems["バージョン情報"].click()
        let link = app.buttons["https://sakura-editor.github.io/"].firstMatch
        XCTAssertTrue(link.waitForExistence(timeout: 5), "URL のボタン")
        if let about = [app.dialogs.firstMatch, app.windows["バージョン情報"]].first(where: { $0.exists }) { shot(about, "15-about") }
        link.click()
        XCTAssertTrue(waitFor { board.string(forType: .string) == "https://sakura-editor.github.io/" },
                      "原版 IDS_AUTHOR_PAGE の URL を開く：\(board.string(forType: .string) ?? "nil")")
    }

    // MARK: - A 16-18 システムのファイルパネルで一覧のファイルを選ぶ

    /// パネルで ⇧⌘G でファイルへ移り（一覧でそのファイルが選ばれる）、一覧の行を押して選び、パネルの既定のボタンで決める。
    /// 一覧の行が画面の外（カラム表示の右端）にあって押せないときは、⇧⌘G で選ばれた状態のまま決める
    private func pick(_ name: String, in folder: URL, shotName: String) -> Bool {
        // 沙盒の App のパネルは別のプロセス（openAndSavePanelService）が出すが、アクセシビリティでは App の窓口。見つからなければ App 全体
        var panel: XCUIElement = app
        for _ in 0..<20 {
            if let found = [app.dialogs.firstMatch, app.sheets.firstMatch].first(where: { $0.exists }) { panel = found; break }
            usleep(250_000)
        }
        panel.typeKey("g", modifierFlags: [.command, .shift])
        sleep(1)
        app.typeText(folder.appendingPathComponent(name).path)
        app.typeKey(.return, modifierFlags: [])
        sleep(2)
        // 一覧の行（カラム表示：Group の中の TextField の値がファイル名）
        let field = panel.textFields.matching(NSPredicate(format: "value == %@", name)).firstMatch
        guard field.waitForExistence(timeout: 5) else { return false }
        if field.isHittable {
            field.click()		// 一覧の行を押して選ぶ
            clickedRow[shotName] = true
        }
        sleep(1)
        shotPanelRow(field, shotName)
        app.typeKey(.return, modifierFlags: [])
        return true
    }
    /// 一覧の行を実際に押せたか（截图の名前ごと）
    private var clickedRow: [String: Bool] = [:]

    /// パネルは全体を截图しない（左の欄・ほかの列に利用者のフォルダー名が出る）。選んだ行だけ
    private func shotPanelRow(_ element: XCUIElement, _ name: String) {
        guard element.exists, element.isHittable else { return }
        let a = XCTAttachment(screenshot: element.screenshot())
        a.name = "f25-" + name
        a.lifetime = .keepAlways
        add(a)
    }

    func testOpenPanelPicksFileFromList() throws {
        guard asciiInput else { throw XCTSkip("入力法が英字でない（⇧⌘G でフォルダーを入れる。入力法は切り替えない）") }
        let dir = try makeFolder(["pick-open.txt": "opened from the list\n", "other.txt": "x\n"])
        defer { try? FileManager.default.removeItem(at: dir) }
        launch()
        let file = app.menuBars.menuBarItems["ファイル"]
        file.click()
        file.menuItems.matching(NSPredicate(format: "title BEGINSWITH '開く'")).firstMatch.click()
        XCTAssertTrue(pick("pick-open.txt", in: dir, shotName: "16-open-panel-row"), "開くパネルの一覧で選ぶ")
        let window = documentWindow("pick-open.txt")
        XCTAssertTrue(window.waitForExistence(timeout: 10), "選んだファイルが開いた")
        XCTAssertEqual(window.textViews["editor"].value as? String, "opened from the list\n")
        shot(window, "16-opened")
    }

    func testImportPanelPicksSettingsFromList() throws {
        guard asciiInput else { throw XCTSkip("入力法が英字でない（⇧⌘G でフォルダーを入れる。入力法は切り替えない）") }
        // Windows 版の既定の sakura.ini（第 64 步の原版の出力）の F8 を「すべて選択」に変えたもの
        let source = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../tools/compare64/windows-reference/default.ini").standardized
        guard var ini = try? Data(contentsOf: source), let range = ini.range(of: Data("KeyBind[018]=0077,30602,".utf8)) else {
            throw XCTSkip("Windows 版の ini が読めない：\(source.path)")
        }
        ini.replaceSubrange(range, with: Data("KeyBind[018]=0077,30401,".utf8))
        let dir = try makeFolder([:])
        defer { try? FileManager.default.removeItem(at: dir) }
        try ini.write(to: dir.appendingPathComponent("windows-sakura.ini"))
        let home = "final25-import-\(UUID().uuidString.prefix(8))"
        app = XCUIApplication()
        let base = ["-SakuraUITesting", "YES", "-ApplePersistenceIgnoreState", "YES", "-AppleLanguages", "(ja)", "-SakuraUITestingHome", home]
        app.launchArguments = base
        app.launch()
        XCTAssertTrue(editor.waitForExistence(timeout: 10))
        let settings = app.menuBars.menuBarItems["設定"]
        settings.click()
        settings.menuItems["Windows 版の設定をインポート…"].click()
        XCTAssertTrue(pick("windows-sakura.ini", in: dir, shotName: "17-import-panel-row"), "インポートのパネルの一覧で選ぶ")
        let ok = app.buttons["インポートして再起動"].firstMatch
        XCTAssertTrue(ok.waitForExistence(timeout: 5), "インポートの確認")
        shot(app.dialogs.firstMatch.exists ? app.dialogs.firstMatch : app.windows.firstMatch, "17-import-confirm")
        ok.click()
        XCTAssertTrue(app.wait(for: .notRunning, timeout: 15), "インポートして終わる（測試モードの再起動）")
        app = XCUIApplication()
        app.launchArguments = base
        app.launch()
        XCTAssertTrue(editor.waitForExistence(timeout: 10))
        editor.click()
        editor.typeText("abc")
        editor.typeKey(XCUIKeyboardKey.F8.rawValue, modifierFlags: [])
        editor.typeText("X")
        XCTAssertEqual(editor.value as? String, "X", "インポートした設定：F8 が「すべて選択」")
    }

    func testMacroPanelPicksMacroFromList() throws {
        guard asciiInput else { throw XCTSkip("入力法が英字でない（⇧⌘G でフォルダーを入れる。入力法は切り替えない）") }
        let dir = try makeFolder(["pick-macro.js": "InsText('macro from list');\n", "other.js": "InsText('no');\n"])
        defer { try? FileManager.default.removeItem(at: dir) }
        launch()
        editor.click()
        let tools = app.menuBars.menuBarItems["ツール"]
        tools.click()
        tools.menuItems["名前を指定してマクロ実行..."].click()
        XCTAssertTrue(pick("pick-macro.js", in: dir, shotName: "18-macro-panel-row"), "マクロのパネルの一覧で選ぶ")
        XCTAssertTrue(waitFor(timeout: 10) { (self.editor.value as? String) == "macro from list" }, "マクロを実行した：\(editor.value ?? "")")
        shot(app.windows.firstMatch, "18-macro-ran")
    }

    // MARK: - B 20 Dock のアイコンへのドロップ：App が受け取る「書類を開く」イベント（kAEOpenDocuments）
    //
    // Finder から本当にドラッグする操作は合成できない（XCUITest の press(thenDragTo:) も画面操作の合成イベントも、
    // Finder はドラッグを始めない）。Dock へのドロップと同じ「書類を開く」イベントを測試の App に送って確かめる。
    // 19（編集窓口へのドロップ）は Step72Tests の dropFiles の単元テストで確かめている。

    func testOpenDocumentsEventLikeDockDrop() throws {
        if #unavailable(macOS 26) {
            throw XCTSkip("macOS 15 では、サンドボックスの中のテストから送った「書類を開く」が App に届かない（Finder や open -a からは届くことを別に確かめた）")
        }
        let dir = try makeFolder(["dropped-dock.txt": "dropped onto the Dock icon\n"])
        defer { try? FileManager.default.removeItem(at: dir) }
        launch()
        XCTAssertTrue(editor.waitForExistence(timeout: 10))
        guard let appURL = NSRunningApplication.runningApplications(withBundleIdentifier: testAppBundleID)
            .first(where: { $0.bundleURL?.path.contains("/Debug/") == true })?.bundleURL else {
            throw XCTSkip("測試の App が見つからない")
        }
        let done = expectation(description: "open")
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.open([dir.appendingPathComponent("dropped-dock.txt")], withApplicationAt: appURL, configuration: configuration) { _, error in
            XCTAssertNil(error)
            done.fulfill()
        }
        wait(for: [done], timeout: 10)
        let window = documentWindow("dropped-dock.txt")
        XCTAssertTrue(window.waitForExistence(timeout: 10), "「書類を開く」でファイルを開いた")
        XCTAssertEqual(window.textViews["editor"].value as? String, "dropped onto the Dock icon\n")
        shot(window, "20-open-documents")
    }

    // MARK: - C 23 設定 > 折り返し方法（チェックの状態は単元テスト Final25Tests。ここは 3 つの方法を選んだときのメニューの截图）

    func testWrapMenuScreenshots() {
        launch()
        editor.click()
        let menu = app.menuBars.menuBarItems["設定"]
        for (index, title) in ["折り返さない", "指定桁で折り返す", "右端で折り返す"].enumerated() {
            menu.click()
            let wrap = menu.menuItems["折り返し方法"]
            wrap.hover()
            XCTAssertTrue(wrap.menuItems[title].waitForExistence(timeout: 3))
            wrap.menuItems[title].click()
            menu.click()
            wrap.hover()
            let submenu = wrap.menus.firstMatch
            XCTAssertTrue(submenu.waitForExistence(timeout: 3))
            shot(submenu, "23-wrap-\(index + 1)")
            app.typeKey(.escape, modifierFlags: [])
            app.typeKey(.escape, modifierFlags: [])
        }
    }

    // MARK: - D 24 共通設定 > ウィンドウ > 言語：変えられない（Mac 版はシステムの言語に従う：偏離項 9）

    func testLanguageComboIsDisabled() {
        launch()
        app.typeKey(",", modifierFlags: .command)
        let window = app.windows["CommonSettings"]
        XCTAssertTrue(window.waitForExistence(timeout: 5), "共通設定")
        window.staticTexts["CommonSettingsPage_ウィンドウ"].click()
        let language = window.popUpButtons["IDC_COMBO_LANGUAGE"].exists ? window.popUpButtons["IDC_COMBO_LANGUAGE"] : window.comboBoxes["IDC_COMBO_LANGUAGE"]
        XCTAssertTrue(language.waitForExistence(timeout: 3), "言語")
        XCTAssertFalse(language.isEnabled, "言語は変えられない（灰色）")
        XCTAssertEqual(language.value as? String, "日本語")
        shot(window, "24-language-disabled")
        window.buttons["IDCANCEL"].firstMatch.exists ? window.buttons["IDCANCEL"].firstMatch.click() : app.typeKey(.escape, modifierFlags: [])
    }
}
