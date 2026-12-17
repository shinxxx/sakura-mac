// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import XCTest

/// 全面重测 4 の補测で見つけた原版との差 4 つ（①ルーラーの隙間 ②保存パネルの絞り込み ③行番号区切り ④CloseOneWin）を、
/// 構築した App を実際に動かして確かめる（沙盒の中の保存パネル・タイトルバーの閉じるボタンのマウス操作を含む）。
/// 設定は `-SakuraUITestingSettings`（测试用の設定フォルダーの中だけ。ユーザーの設定は変えない）。截图は「r4fix-」で始まる
final class Retest4FixUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    override func tearDown() {
        app?.terminate()
        app = nil
    }

    private func launch(_ settings: [String], file: String = "r4fix.txt") {
        app?.terminate()
        app = XCUIApplication()
        app.launchArguments = ["-SakuraUITesting", "YES", "-ApplePersistenceIgnoreState", "YES", "-AppleLanguages", "(ja)",
                               "-SakuraUITestingHome", "r4fix-\(UUID().uuidString.prefix(8))", "-SakuraUITestingOpenFile", file,
                               "-SakuraUITestingSettings", settings.joined(separator: ";")]
        app.launch()
        XCTAssertTrue(app.windows.matching(NSPredicate(format: "title BEGINSWITH %@", file)).firstMatch.waitForExistence(timeout: 10),
                      "\(file) を開いた")
        _ = waitFor(timeout: 6) { self.app.dialogs.count == 0 }
    }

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
        a.name = "r4fix-" + name
        a.lifetime = .keepAlways
        add(a)
    }

    private var window: XCUIElement { app.windows.firstMatch }

    // MARK: - ① ルーラーを隠しても「ルーラーとテキストの隙間」は残る（原版 CEditView.cpp:248-253）

    func testRulerGapIsKeptWhenRulerIsHidden() {
        // 本文の上端は窓口の上端からの距離で比べる（起動のたびに窓口の位置が 1 点ずれることがあり、画面上の位置で比べると 21 になる）
        func editorTop() -> CGFloat { app.textViews["editor"].firstMatch.frame.minY - window.frame.minY }
        launch(["Common/nRulerBottomSpace=20"])
        shot(window, "1-ruler-shown-gap20")
        let shownTop = editorTop()
        launch(["Common/nRulerBottomSpace=20", "Types(.txt)/C[RUL]#0=0"])
        shot(window, "1-ruler-hidden-gap20")
        let hiddenTop = editorTop()
        launch(["Common/nRulerBottomSpace=0", "Types(.txt)/C[RUL]#0=0"])
        shot(window, "1-ruler-hidden-gap0")
        let noGapTop = editorTop()
        XCTAssertEqual(hiddenTop - noGapTop, 20, accuracy: 0.5, "ルーラーを隠しても隙間 20 点だけ本文が下がる")
        XCTAssertGreaterThan(shownTop, hiddenTop, "ルーラーを表示するとその分さらに下がる")
    }

    /// 色だけ変えたとき（タイプ別設定 カラー で背景色を変えて OK）：隙間・行番号の帯が古い色のまま残らない。
    /// 「選択範囲」の背景色で「背景色統一」（全部チェック）→ OK。隙間の色が本文・行番号の新しい背景色と同じになる
    func testRulerGapFollowsColorChange() {
        for shown in [true, false] {
            launch(["Common/nRulerBottomSpace=20", "Types(.txt)/C[RUL]#0=\(shown ? 1 : 0)"])
            let editor = app.textViews["editor"].firstMatch
            let settings = app.menuBars.menuBarItems["設定"]
            settings.click()
            settings.menuItems.matching(NSPredicate(format: "title BEGINSWITH 'タイプ別設定' AND NOT (title CONTAINS '一覧')")).firstMatch.click()
            let dialog = app.windows["TypeSettings"]
            XCTAssertTrue(dialog.waitForExistence(timeout: 5))
            dialog.staticTexts["TypeSettingsPage_カラー"].click()
            let table = dialog.tables["IDC_LIST_COLORS_table"]
            XCTAssertTrue(table.waitForExistence(timeout: 2))
            table.staticTexts["選択範囲"].click()
            dialog.buttons["IDC_BUTTON_SAMEBKCOLOR"].click()
            let selectAll = app.buttons["IDC_BUTTON_SELALL"].firstMatch
            XCTAssertTrue(selectAll.waitForExistence(timeout: 3), "背景色統一")
            selectAll.click()
            app.buttons["IDOK"].firstMatch.click()
            dialog.buttons["TypeSettingsOK"].click()
            XCTAssertFalse(dialog.waitForExistence(timeout: 1))
            sleep(1)
            let name = "1-gap-after-color-change-ruler-\(shown ? "shown" : "hidden")"
            shot(window, name)
            // 隙間（本文の上 5 点）と、本文の下の空き（下から 5 点）を、行番号の帯・本文の所で比べる
            let screen = XCUIScreen.main.screenshot()
            guard let cg = screen.image.cgImage(forProposedRect: nil, context: nil, hints: nil),
                  let rep = Optional(NSBitmapImageRep(cgImage: cg)) else { return XCTFail("截图") }
            let scale = CGFloat(cg.width) / (NSScreen.screens.first?.frame.width ?? screen.image.size.width)
            func color(_ x: CGFloat, _ y: CGFloat) -> NSColor? { rep.colorAt(x: Int(x * scale), y: Int(y * scale))?.usingColorSpace(.sRGB) }
            func same(_ a: NSColor?, _ b: NSColor?) -> Bool {
                guard let a, let b else { return false }
                return abs(a.redComponent - b.redComponent) < 0.03 && abs(a.greenComponent - b.greenComponent) < 0.03 && abs(a.blueComponent - b.blueComponent) < 0.03
            }
            let gapY = editor.frame.minY - 5, bottomY = editor.frame.maxY - 5
            for x in [editor.frame.minX + 4, editor.frame.minX + 300] {
                XCTAssertTrue(same(color(x, gapY), color(x, bottomY)),
                              "\(name) x=\(x)：隙間 \(String(describing: color(x, gapY))) ／ 下 \(String(describing: color(x, bottomY)))")
            }
        }
    }

    // MARK: - ③ 行番号区切り 0 なし・1 縦線・2 任意の文字（原版 CTextDrawer.cpp:481-510）

    func testLineNumberSeparator() {
        for (type, extra) in [(0, ""), (1, ""), (2, ";Types(.txt)/cLineTermChar=|")] {
            launch(["Types(.txt)/nInts#8=\(type)" + extra])
            let editor = app.textViews["editor"].firstMatch
            let gutter = CGRect(x: editor.frame.minX, y: editor.frame.minY, width: 80, height: 80)
            let screen = XCUIScreen.main.screenshot()
            if let cg = screen.image.cgImage(forProposedRect: nil, context: nil, hints: nil) {
                let points = NSScreen.screens.first?.frame.size ?? screen.image.size
                let scale = CGFloat(cg.width) / points.width
                let px = CGRect(x: gutter.minX * scale, y: gutter.minY * scale, width: gutter.width * scale, height: gutter.height * scale).integral
                if let cropped = cg.cropping(to: px), let png = NSBitmapImageRep(cgImage: cropped).representation(using: .png, properties: [:]) {
                    let a = XCTAttachment(data: png, uniformTypeIdentifier: "public.png")
                    a.name = "r4fix-3-line-term-\(type)"
                    a.lifetime = .keepAlways
                    add(a)
                }
            }
            shot(window, "3-line-term-\(type)-window")
        }
    }

    // MARK: - ② 保存パネル：入力した名前はそのまま、確認なしで沙盒の外に保存（原版 CDocFileOperation.cpp:220-249 の絞り込みは一覧だけ）。
    // 一覧の絞り込み（SaveFileFilter）は単体テスト。macOS の保存パネルは今あるファイルをいつも灰色で並べるので截图では区別できない

    /// 名前を付けて保存のパネルで、テスト用のフォルダーへ行き、名前を入れて保存する。パネルが閉じたか
    private func saveAs(into folder: URL, name: String, shotName: String) -> Bool {
        app.typeKey("s", modifierFlags: [.command, .shift])
        let panel = app.sheets.firstMatch
        XCTAssertTrue(panel.waitForExistence(timeout: 5), "保存パネル")
        panel.typeKey("g", modifierFlags: [.command, .shift])
        sleep(1)
        app.typeText(folder.path)
        app.typeKey(.return, modifierFlags: [])
        sleep(2)
        // 一覧を見せる（パネルが小さく畳まれているとき）。リスト表示（⌘2）にして、このフォルダーの中だけ写す
        if panel.outlines.count == 0 && panel.tables.count == 0 && panel.browsers.count == 0 {
            let expand = panel.disclosureTriangles.firstMatch
            if expand.exists { expand.click() } else { panel.buttons.allElementsBoundByIndex.last { $0.label.isEmpty || $0.identifier.contains("xpand") }?.click() }
            sleep(2)
        }
        panel.typeKey("2", modifierFlags: .command)
        sleep(2)
        shot(panel, shotName)
        // 名前の欄（パネルを開いたときの入力先）に入れ直す
        let field = panel.textFields.firstMatch
        if field.exists { field.click() }
        app.typeKey("a", modifierFlags: .command)
        app.typeText(name)
        app.typeKey(.return, modifierFlags: [])
        return waitFor(timeout: 5) { !panel.exists }
    }

    func testSavePanelFilterKeepsTheTypedName() throws {
        let folder = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("SakuraMacUITest/r4fix-\(UUID().uuidString.prefix(8))")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        for name in ["a-source.cpp", "b-header.h", "c-other.xyz", "d-note.txt"] {
            try "x\n".write(to: folder.appendingPathComponent(name), atomically: true, encoding: .utf8)
        }
        // 絞り込む（新規以外から保存時は全ファイル表示 OFF）：一覧で .cpp・.h だけ選べる。名前は .xyz のまま保存できる
        launch(["Common/bNoFilterSaveFile=0"], file: "r4fix.cpp")
        let saved = "saved-\(UUID().uuidString.prefix(6)).xyz"
        XCTAssertTrue(saveAs(into: folder, name: saved, shotName: "2-save-panel-filtered"), "確認なしで保存した")
        XCTAssertFalse(app.sheets.firstMatch.exists || app.dialogs.firstMatch.exists, "拡張子の確認を出さない")
        XCTAssertTrue(waitFor(timeout: 5) { FileManager.default.fileExists(atPath: folder.appendingPathComponent(saved).path) },
                      "入力した名前（\(saved)）のまま、沙盒の外のフォルダーに書けた：\((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [])")
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.appendingPathComponent(saved + ".cpp").path), "拡張子を足さない")
        shot(window, "2-saved-window")
        // 全ファイル表示 ON：全部選べる
        launch(["Common/bNoFilterSaveFile=1"], file: "r4fix.cpp")
        let saved2 = "saved-all-\(UUID().uuidString.prefix(6)).cpp"
        XCTAssertTrue(saveAs(into: folder, name: saved2, shotName: "2-save-panel-all"))
        XCTAssertTrue(waitFor(timeout: 5) { FileManager.default.fileExists(atPath: folder.appendingPathComponent(saved2).path) })
    }

    // MARK: - ④ タブモードでもウィンドウの閉じるボタンで現在のファイルのみ閉じる（原版 CEditWnd.cpp:1450-1456・CKeyBind.cpp:506-512・CTabWnd.cpp）

    /// まとめて表示で 2 つ目のタブ（無題）を作る
    private func addUntitledTab() {
        app.typeKey("n", modifierFlags: .command)
        XCTAssertTrue(waitFor { self.app.windows.count >= 1 && self.app.windows.firstMatch.title.contains("無題") }, "(無題) のタブ")
    }

    func testTitleBarCloseClosesTheGroupByDefault() {
        launch(["Common/bDispTabWnd=1", "Common/bDispTabWndMultiWin=0", "Common/bTab_CloseOneWin=0", "Common/bCloseAllConfirm=0"])
        addUntitledTab()
        app.typeText("abc")	// 変更あり：閉じるときに保存の確認
        shot(window, "4-two-tabs")
        // タブバーの右端の閉じるボタン（ツールチップ「タブを閉じる」・「グループを閉じる」は単体テスト TabGroupTests。画面の外に出るので撮らない）
        XCTAssertTrue(window.buttons["tabBar.close"].firstMatch.exists)
        // タイトルバーの閉じるボタン：グループを閉じる（変更のある(無題)は確認）
        window.buttons[XCUIIdentifierCloseWindow].click()
        let sheet = app.sheets.firstMatch
        XCTAssertTrue(sheet.waitForExistence(timeout: 5), "変更のある文書の保存の確認")
        shot(window, "4-group-close-confirm")
        sheet.buttons.element(boundBy: 1).click()	// 保存しない
        XCTAssertTrue(waitFor(timeout: 5) { self.app.windows.matching(NSPredicate(format: "title BEGINSWITH 'r4fix.txt'")).count == 0 },
                      "r4fix.txt も閉じた（グループを全部）：\(app.windows.allElementsBoundByIndex.map(\.title))")
    }

    func testTitleBarCloseClosesOnlyTheTabWhenSet() {
        launch(["Common/bDispTabWnd=1", "Common/bDispTabWndMultiWin=0", "Common/bTab_CloseOneWin=1"])
        addUntitledTab()
        window.buttons[XCUIIdentifierCloseWindow].click()
        XCTAssertTrue(waitFor(timeout: 5) { self.app.windows.firstMatch.title.hasPrefix("r4fix.txt") }, "(無題) だけ閉じて r4fix.txt が残る")
        shot(window, "4-closed-only-tab")
        // ⌘W（閉じる）はいつもこのタブだけ
        addUntitledTab()
        app.typeKey("w", modifierFlags: .command)
        XCTAssertTrue(waitFor(timeout: 5) { self.app.windows.firstMatch.title.hasPrefix("r4fix.txt") }, "⌘W はこのタブだけ")
    }
}
