// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import Carbon
import XCTest

/// 第 8 次全面重測で見つけた問題の修正を、構築した App を実際に動かして確かめる（A・B・C の番号は問題のリストと同じ）。
/// 単体テスト（FullRetest8Tests・FullRetest8SpecialTests）で確かめられないもの：本当の終了・本当のキーとマウス・タブと別の窓口・沙盒。
/// 設定は测试用の設定フォルダー（毎回新しい。ユーザーの設定・履歴は使わない）。截图は「fix8-」で始まる
final class Retest8FixUITests: XCTestCase {
    private var app: XCUIApplication!
    private var folder: URL!
    private static let tabs = "Common/bDispTabWnd=1;Common/bDispTabWndMultiWin=0"
    /// アウトライン解析などを窓口の左にドッキングする
    private static let dockLeft = "Common/bOutlineDockDisp=0;Common/eOutlineDockSide=1"
    /// 1 行の高さ（既定のフォント。ルーラーは表示しない）
    private static let row: CGFloat = 18

    override func setUpWithError() throws {
        continueAfterFailure = false
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("fix8-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDown() {
        if let app, app.state != .notRunning { app.terminate() }
        app = nil
        try? FileManager.default.removeItem(at: folder)
    }

    // MARK: - 共通の操作

    /// text のファイルを開いて起動する。settings は `節/キー=値;…`、home を指定すると前の起動と同じ設定フォルダーを使う
    /// own：渡したファイルではなく、App が自分の一時フォルダーに作るファイル（書ける。中身は UITesting.testFileContent）
    private func launch(_ name: String, _ text: String, settings: String = "", home: String? = nil, own: Bool = false) throws {
        let file = folder.appendingPathComponent(name)
        try Data(text.utf8).write(to: file)
        if let app, app.state != .notRunning { app.terminate() }
        app = XCUIApplication()
        app.launchArguments = ["-SakuraUITesting", "YES", "-ApplePersistenceIgnoreState", "YES", "-AppleLanguages", "(ja)",
                               "-SakuraUITestingHome", home ?? "fix8-\(UUID().uuidString.prefix(8))",
                               own ? "-SakuraUITestingOpenFile" : "-SakuraUITestingOpenPath", own ? name : file.path] + (settings.isEmpty ? [] : ["-SakuraUITestingSettings", settings])
        app.launch()
        XCTAssertTrue(window(name).waitForExistence(timeout: 15), "\(name) を開いた")
    }

    private func window(_ name: String) -> XCUIElement {
        app.windows.matching(NSPredicate(format: "title BEGINSWITH %@", name)).firstMatch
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
        a.name = "fix8-" + name
        a.lifetime = .keepAlways
        add(a)
    }

    private func menu(_ titles: [String], file: StaticString = #filePath, line: UInt = #line) {
        var item = app.menuBars.menuBarItems[titles[0]]
        item.click()
        for title in titles.dropFirst() {
            item = item.menuItems[title].firstMatch
            XCTAssertTrue(item.waitForExistence(timeout: 3), title, file: file, line: line)
            item.click()
        }
    }

    private var editors: XCUIElementQuery { app.textViews.matching(identifier: "editor") }
    private var text: String { editors.firstMatch.value as? String ?? "" }
    private var title: String { app.windows.firstMatch.title }

    /// 本文の左上から（x, y）の所。行番号は x が 0〜24、文字は 29 から
    private func point(_ view: XCUIElement, _ x: CGFloat, _ y: CGFloat) -> XCUICoordinate {
        view.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x, dy: y))
    }

    /// ステータスバーの「100 行 15 桁」
    private var place: [Int] {
        (app.staticTexts["statusBar.rowCol"].firstMatch.value as? String ?? "").split { !$0.isNumber }.compactMap { Int($0) }
    }

    private func at(_ line: Int, _ column: Int, _ name: String, file: StaticString = #filePath, at callLine: UInt = #line) {
        XCTAssertTrue(waitFor { self.place == [line, column] }, "\(name)：\(place)", file: file, line: callLine)
    }

    private func jump(_ line: Int) {
        app.typeKey("j", modifierFlags: .command)
        let field = app.textFields["jumpLine"]
        XCTAssertTrue(field.waitForExistence(timeout: 5), "指定行へジャンプ")
        field.typeKey("a", modifierFlags: .command)
        field.typeText("\(line)\r")
        XCTAssertTrue(waitFor { self.place.first == line && !field.exists }, "\(line) 行へ：\(place)")
    }

    private func dialog(_ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func lines(_ count: Int, _ text: String = "alpha bravo charlie") -> String {
        (1 ... count).map { "row\($0) \(text)" }.joined(separator: "\n") + "\n"
    }

    private func functions(_ count: Int) -> String {
        (1 ... count).map { "void func\($0)()\n{\n\tint a;\n}\n" }.joined()
    }

    // MARK: - A1：ドッキングしたアウトライン・ファイルツリーがあるとき ⌘Q で落ちない

    func testQuitWithDockedPanel() throws {
        for item in ["アウトライン解析...", "ファイルツリー"] {
            try launch("quit.cpp", functions(60), settings: Self.dockLeft)
            menu(["検索", item])
            XCTAssertTrue(app.staticTexts["outlineDockTitle"].firstMatch.waitForExistence(timeout: 5), item)
            point(editors.firstMatch, 60, Self.row * 1.5).click()
            app.typeKey("q", modifierFlags: .command)
            XCTAssertTrue(app.wait(for: .notRunning, timeout: 10), "\(item)：⌘Q で終わる")
        }
        sleep(3)	// 落ちた記録（XCTest の失敗になる）は少し遅れて届く
    }

    // MARK: - A4・A5：印刷プレビュー中にファイルが変わる・置換のウィンドウ

    func testPreviewWhileTheFileChanges() throws {
        try launch("preview.txt", lines(300))
        app.typeKey("r", modifierFlags: .command)
        let replace = app.comboBoxes["replaceText"].firstMatch
        XCTAssertTrue(replace.waitForExistence(timeout: 5), "置換")
        menu(["ファイル", "印刷プレビュー"])
        let page = app.staticTexts["IDC_STATIC_PAGENUM"].firstMatch
        XCTAssertTrue(page.waitForExistence(timeout: 10), "プレビュー")
        XCTAssertTrue(waitFor { !replace.exists }, "プレビュー中は置換のウィンドウを隠す")
        try Data("only one line now\n".utf8).write(to: folder.appendingPathComponent("preview.txt"))
        let query = dialog("FileUpdateQueryDialog")
        XCTAssertFalse(query.waitForExistence(timeout: 5), "プレビュー中は確認しない")
        app.buttons["IDC_BUTTON_NEXTPAGE"].firstMatch.click()
        XCTAssertTrue(waitFor { (page.value as? String)?.hasPrefix("2/") == true }, "次のページ：\(page.value ?? "")")
        shot(app.windows.firstMatch, "A4-プレビュー")
        app.buttons["IDCANCEL"].firstMatch.click()
        XCTAssertTrue(waitFor { !page.exists }, "編集画面に戻る")
        XCTAssertTrue(replace.waitForExistence(timeout: 5), "置換のウィンドウも戻る")
        app.windows.matching(NSPredicate(format: "title BEGINSWITH 'preview.txt'")).firstMatch
            .coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.9)).click()
        XCTAssertTrue(query.waitForExistence(timeout: 15), "戻ったら確認する")
        query.buttons["IDC_BTN_RELOAD"].firstMatch.click()
        XCTAssertTrue(waitFor { self.text.hasPrefix("only one line now") && !self.text.contains("row2") }, "再読込：\(text.prefix(40))")
    }

    // MARK: - B2：macOS の標準のキー（本当のキーボードの道で。1 つずつは単体テスト testStandardMacKeys）

    func testStandardMacKeys() throws {
        try launch("keys.txt", lines(200))
        func line(_ n: Int) -> String { text.components(separatedBy: "\n")[n - 1] }
        let whole = "row100 alpha bravo charlie", last = whole.count + 1
        jump(100)
        app.typeKey(.end, modifierFlags: []); at(100, last, "End")
        app.typeKey(.home, modifierFlags: []); at(100, 1, "Home")
        app.typeKey(.pageDown, modifierFlags: [])
        XCTAssertTrue(waitFor { (self.place.first ?? 0) > 105 }, "PageDown：\(place)")
        app.typeKey(.pageUp, modifierFlags: []); at(100, 1, "PageUp")
        app.typeKey("f", modifierFlags: .control); at(100, 2, "⌃F")
        app.typeKey("b", modifierFlags: .control); at(100, 1, "⌃B")
        // 書き換えるキー：⌥⌫・⌘⌫・⌥⌦・⌃K・⌃Y
        app.typeKey(.end, modifierFlags: [])
        app.typeKey(.delete, modifierFlags: .option)
        XCTAssertTrue(waitFor { line(100) == "row100 alpha bravo " }, "⌥⌫：\(line(100))")
        app.typeKey(.delete, modifierFlags: .command)
        XCTAssertTrue(waitFor { line(100).isEmpty }, "⌘⌫：\(line(100))")
        app.typeKey("z", modifierFlags: .command)
        app.typeKey("z", modifierFlags: .command)
        XCTAssertTrue(waitFor { line(100) == whole }, "⌘Z 2 回：\(line(100))")
        app.typeKey(.home, modifierFlags: [])
        app.typeKey(.forwardDelete, modifierFlags: .option)
        XCTAssertTrue(waitFor { line(100).hasSuffix("alpha bravo charlie") && !line(100).hasPrefix("row100") }, "⌥⌦：\(line(100))")
        app.typeKey("z", modifierFlags: .command)
        app.typeKey(.home, modifierFlags: [])
        app.typeKey("k", modifierFlags: .control)
        XCTAssertTrue(waitFor { line(100).isEmpty }, "⌃K：\(line(100))")
        app.typeKey("y", modifierFlags: .control)
        XCTAssertTrue(waitFor { line(100) == whole }, "⌃Y：\(line(100))")
        // ⌃⌥A などの見えない制御文字は入らない（原版：コントロールコード入力禁止）
        app.typeKey("a", modifierFlags: [.control, .option])
        app.typeKey("]", modifierFlags: .control)
        usleep(500_000)
        XCTAssertEqual(line(100), whole, "制御文字は入らない")
    }

    // MARK: - B3：マウスカーソルの形

    func testPointerShapes() throws {
        _ = NSApplication.shared	// これがないとテストのプロセスでは NSCursor.iBeam・arrow の大きさが 0 のまま
        guard NSCursor.currentSystem != nil, NSCursor.iBeam.image.size.width > 0 else { throw XCTSkip("マウスカーソルの形を読めない") }
        try launch("pointer.txt", "alpha bravo charlie delta\nsee https://example.com/page.html now\nthird line\n")
        let view = editors.firstMatch
        func matches(_ cursor: NSCursor) -> Bool {
            guard let now = NSCursor.currentSystem else { return false }
            return now.image.size == cursor.image.size && now.hotSpot == cursor.hotSpot
        }
        func over(_ x: CGFloat, _ line: Int) { point(view, x, Self.row * (CGFloat(line) - 0.5)).hover() }
        over(120, 3)
        XCTAssertTrue(waitFor { matches(.iBeam) }, "文字の上は I 形")
        over(100, 2)
        XCTAssertTrue(waitFor { matches(.pointingHand) }, "URL の上は手")
        over(8, 3)
        XCTAssertTrue(waitFor { !matches(.iBeam) && !matches(.pointingHand) }, "行番号の上は矢印")
        over(120, 3)
        XCTAssertTrue(waitFor { matches(.iBeam) }, "また文字の上")
        point(view, 45, Self.row * 0.5).doubleClick()
        over(50, 1)
        XCTAssertTrue(waitFor { matches(.arrow) }, "ドラッグできる選択範囲の上は矢印")
        over(120, 3)
        XCTAssertTrue(waitFor { matches(.iBeam) })
        app.staticTexts["statusBar.rowCol"].firstMatch.hover()
        XCTAssertTrue(waitFor { matches(.arrow) }, "本文の外は矢印に戻る")
        // 止まっているマウスの下にウィンドウが開いたとき・ダイアログから戻ったとき
        over(120, 3)
        XCTAssertTrue(waitFor { matches(.iBeam) })
        app.typeKey("f", modifierFlags: .command)
        let find = app.comboBoxes["findText"].firstMatch
        XCTAssertTrue(find.waitForExistence(timeout: 5), "検索のウィンドウ")
        find.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(waitFor { !find.exists && matches(.iBeam) }, "検索のウィンドウを閉じた後")
        try launch("pointer.txt", "alpha bravo charlie delta\nsee https://example.com/page.html now\nthird line\n")
        XCTAssertTrue(waitFor { matches(.iBeam) }, "止まっているマウスの下にウィンドウが開いた")
    }

    // MARK: - B4：窓口の外で止めても選択しながらスクロールし続ける

    func testHoldingTheDragOutsideKeepsScrolling() throws {
        try launch("hold.txt", lines(300))
        let pane = app.scrollViews["editorPane"].firstMatch
        let visible = Int(pane.frame.height / Self.row)
        point(editors.firstMatch, 120, Self.row * 1.5)
            .click(forDuration: 0.2, thenDragTo: pane.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 1)).withOffset(CGVector(dx: 120, dy: 25)),
                   withVelocity: .default, thenHoldForDuration: 3)
        XCTAssertTrue(waitFor { (self.place.first ?? 0) > visible + 10 }, "止めている間も進む（1 画面 \(visible) 行）：\(place)")
        shot(app.windows.firstMatch, "B4-外で止めたドラッグ")
    }

    // MARK: - B6・B15：分割した窓口のドッキングしたアウトライン、フォーカスがあるときのメニュー

    func testDockedOutlineInSplitWindow() throws {
        try launch("dock.cpp", functions(12), settings: Self.dockLeft)
        menu(["ウィンドウ", "上下に分割"])
        XCTAssertTrue(waitFor { self.editors.count == 2 }, "2 つのペイン")
        menu(["検索", "アウトライン解析..."])
        let dock = app.staticTexts["outlineDockTitle"].firstMatch
        XCTAssertTrue(dock.waitForExistence(timeout: 5), "アウトライン")
        func row(_ name: String) -> XCUIElement {
            app.outlines.firstMatch.staticTexts.matching(NSPredicate(format: "value CONTAINS %@", name)).firstMatch
        }
        row("func7").doubleClick()
        XCTAssertTrue(waitFor { self.place.first == 25 }, "項目へ跳ぶ：\(place)")
        shot(app.windows.firstMatch, "B6-分割とアウトライン")
        // アウトラインにフォーカスがあっても、画面の上のメニューの編集の命令が使える
        row("func3").click()
        let search = app.menuBars.menuBarItems["検索"]
        search.click()
        for name in ["検索...", "置換...", "指定行へジャンプ..."] {
            XCTAssertTrue(search.menuItems[name].firstMatch.waitForExistence(timeout: 3), name)
            XCTAssertTrue(search.menuItems[name].firstMatch.isEnabled, "\(name)が使える")
        }
        search.menuItems["検索..."].firstMatch.click()
        let find = app.comboBoxes["findText"].firstMatch
        XCTAssertTrue(find.waitForExistence(timeout: 5), "検索のウィンドウ")
        find.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(waitFor { !find.exists })
        app.buttons["outlineDockClose"].firstMatch.click()
        XCTAssertTrue(waitFor { !dock.exists }, "× で閉じる")
    }

    // MARK: - B7：最後のタブを閉じると (無題) が残る

    func testLastTabLeavesAnUntitledWindow() throws {
        // own：App が自分の一時フォルダーに作ったファイル（渡したパスのファイルは、テスト用の App では読めるだけで書けない）
        let ways: [(name: String, own: Bool, close: () -> Void)] = [
            ("⌘W", false, { self.app.typeKey("w", modifierFlags: .command) }),
            ("保存して閉じる", true, { self.app.typeText("Z"); self.menu(["ファイル", "保存して閉じる"]) }),
            ("すべて閉じる", false, { self.menu(["ウィンドウ", "すべて閉じる"]) }),
        ]
        for (name, own, close) in ways {
            try launch("last.txt", "abc", settings: Self.tabs, own: own)
            close()
            XCTAssertTrue(waitFor { self.window("(無題)").exists && !self.window("last.txt").exists }, "\(name)：(無題) が残る：\(title)")
            XCTAssertFalse(app.wait(for: .notRunning, timeout: 1), "\(name)：App は終わらない")
            XCTAssertEqual(text, "", name)
        }
        XCTAssertEqual(try String(contentsOf: folder.appendingPathComponent("last.txt"), encoding: .utf8), "abc")
        try launch("last.txt", "abc", settings: Self.tabs)
        menu(["ファイル", "グループを閉じる"])
        XCTAssertTrue(app.wait(for: .notRunning, timeout: 10), "グループを閉じる：App が終わる")
    }

    // MARK: - B12：最後の行より下をクリックすると文書の終わり

    func testClickBelowTheLastLine() throws {
        try launch("below.txt", "alpha\nlast line")
        point(editors.firstMatch, 45, Self.row * 0.5).click()
        at(1, 3, "1 行目")
        point(app.scrollViews["editorPane"].firstMatch, 45, 200).click()
        at(2, 10, "文書の終わり")
        app.typeText("X")
        XCTAssertTrue(waitFor { self.text == "alpha\nlast lineX" }, text)
    }

    // MARK: - B13・B17：タブの順のウィンドウ切り替え、検索のウィンドウはタブと一緒に隠れる

    func testWindowOrderAndSearchWindowFollowTheTabs() throws {
        try launch("order.txt", "A", settings: Self.tabs)
        for text in ["B", "C"] {
            app.typeKey("n", modifierFlags: .command)
            XCTAssertTrue(waitFor { self.title.hasPrefix("(無題)") && self.text.isEmpty }, "新しいタブ")
            app.typeText(text)
        }
        func go(_ name: String, _ want: String) {
            menu(["ウィンドウ", name])
            XCTAssertTrue(waitFor { self.text == want }, "\(name) → \(want)：\(text)")
        }
        go("次のウィンドウ", "A")
        menu(["ウィンドウ", "タブの操作", "タブを右に移動"])	// B A C
        go("次のウィンドウ", "C")
        go("次のウィンドウ", "B")
        go("次のウィンドウ", "A")
        go("前のウィンドウ", "B")
        go("次のウィンドウ", "A")
        // 検索のウィンドウは A のもの：ほかのタブに移ると隠れ、戻ると出る
        app.typeKey("f", modifierFlags: .command)
        let find = app.comboBoxes["findText"].firstMatch
        XCTAssertTrue(find.waitForExistence(timeout: 5), "検索")
        go("次のウィンドウ", "C")
        XCTAssertTrue(waitFor { !find.exists }, "ほかのタブでは隠れる")
        shot(app.windows.firstMatch, "B17-ほかのタブ")
        go("前のウィンドウ", "A")
        XCTAssertTrue(find.waitForExistence(timeout: 5), "戻ると出る")
        find.click()	// 戻ったときのキー入力は編集画面のまま（原版と同じ）
        find.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(waitFor { !find.exists }, "Esc で閉じる")
        // 分割しているときは先にペインを回る
        menu(["ウィンドウ", "上下に分割"])
        XCTAssertTrue(waitFor { self.editors.count == 2 }, "2 つのペイン")
        menu(["ウィンドウ", "次のウィンドウ"])
        usleep(700_000)
        XCTAssertTrue(title.hasPrefix("order.txt"), "先に下のペインへ：\(title)")
        go("次のウィンドウ", "C")
    }

    // MARK: - B14：両方のペインのしおりがすぐ変わる

    func testBookmarkIsDrawnInBothPanes() throws {
        try launch("marks.txt", lines(5))
        menu(["ウィンドウ", "上下に分割"])
        XCTAssertTrue(waitFor { self.editors.count == 2 }, "2 つのペイン")
        let panes = app.scrollViews.matching(identifier: "editorPane").allElementsBoundByIndex.sorted { $0.frame.minY < $1.frame.minY }
        point(panes[0], 60, Self.row * 1.5).click()
        usleep(500_000)
        func below() -> Data { panes[1].screenshot().pngRepresentation }	// 作業していないペイン：キャレットの点滅はない
        let before = below()
        XCTAssertEqual(below(), before, "何もしなければ変わらない")
        menu(["検索", "ブックマーク", "ブックマーク設定・解除"])
        XCTAssertTrue(waitFor { below() != before }, "下のペインにもしおりが出る")
        shot(app.windows.firstMatch, "B14-両方のペインのしおり")
        menu(["検索", "ブックマーク", "ブックマーク設定・解除"])
        XCTAssertTrue(waitFor { below() == before }, "下のペインのしおりも消える")
    }

    // MARK: - B16：⌃＋ホイールで文字の大きさ

    func testControlWheelChangesTheFontSize() throws {
        try launch("wheel.txt", lines(50))
        let zoom = app.staticTexts["statusBar.zoom"].firstMatch
        func percent() -> Int { (zoom.value as? String ?? "").split { !$0.isNumber }.compactMap { Int($0) }.first ?? 0 }
        XCTAssertTrue(waitFor { percent() == 100 }, "\(zoom.value ?? "")")
        let view = editors.firstMatch
        view.click()
        XCUIElement.perform(withKeyModifiers: .control) { view.scroll(byDeltaX: 0, deltaY: 120) }
        XCTAssertTrue(waitFor { percent() > 100 }, "上に回すと大きくなる：\(percent())")
        XCUIElement.perform(withKeyModifiers: .control) { view.scroll(byDeltaX: 0, deltaY: -400) }
        XCTAssertTrue(waitFor { percent() < 100 }, "下に回すと小さくなる：\(percent())")
        shot(app.windows.firstMatch, "B16-文字の大きさ")
    }

    // MARK: - C2：履歴とお気に入りの管理を開いたまま ⌘Q しても、付けたお気に入りが残る

    func testFavoriteIsSavedWhenQuittingWithTheListOpen() throws {
        let home = "fix8-\(UUID().uuidString.prefix(8))"
        func box() -> XCUIElement {
            menu(["設定", "履歴の管理..."])
            let list = dialog("FavoriteDialog")
            XCTAssertTrue(list.waitForExistence(timeout: 5), "履歴とお気に入りの管理")
            let row = list.tables.tableRows.containing(NSPredicate(format: "value CONTAINS 'favorite.txt'")).firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 5), "favorite.txt の行")
            return row.checkBoxes.firstMatch
        }
        try launch("favorite.txt", "abc", home: home)
        let first = box()
        XCTAssertEqual(first.value as? Int, 0)
        // 行の左の四角（名前の所を押すと行を選ぶだけ）
        first.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5)).withOffset(CGVector(dx: 9, dy: 0)).click()
        XCTAssertTrue(waitFor { first.value as? Int == 1 }, "チェックを付けた")
        app.typeKey("q", modifierFlags: .command)
        XCTAssertTrue(app.wait(for: .notRunning, timeout: 10), "⌘Q で終わる")
        try launch("favorite.txt", "abc", home: home)
        XCTAssertEqual(box().value as? Int, 1, "次の起動でもチェックが付いている")
    }

    // MARK: - D39：ミニマップ・分割しているときも、⌘Z で編集した所に戻る

    func testUndoComesBackToTheEditedPlace() throws {
        try launch("undo.txt", lines(300))
        for (name, item, line) in [("ミニマップ", ["設定", "ミニマップを表示"], 150), ("分割", ["ウィンドウ", "上下に分割"], 220)] {
            menu(item)
            usleep(700_000)
            jump(line)
            let before = text
            app.typeText("xyz")
            XCTAssertTrue(waitFor { self.text != before && self.place == [line, 4] }, "\(name)：打つ：\(place)")
            for column in [3, 2, 1] {
                app.typeKey("z", modifierFlags: .command)
                at(line, column, "\(name)：⌘Z")
            }
            XCTAssertEqual(text, before, name)
            shot(app.windows.firstMatch, "D39-\(name)で元に戻した")
        }
    }

    // MARK: - D4：App が落ちても、それまでの履歴は残る

    /// 終わる処理をしないで止める（XCUIApplication.terminate は applicationWillTerminate を呼ばない）：
    /// 開いたファイルが、次の起動の「最近使ったファイル」にある（前は正しく終えたときだけ書いていた）
    func testHistorySurvivesAKill() throws {
        let home = "fix8-kill-\(UUID().uuidString.prefix(8))"
        func recent(_ name: String) -> Bool {
            let file = app.menuBars.menuBarItems["ファイル"]
            file.click()
            let recent = file.menuItems["最近使ったファイル"]
            XCTAssertTrue(recent.waitForExistence(timeout: 3), "「ファイル」>「最近使ったファイル」")
            recent.hover()
            let found = recent.menuItems.matching(NSPredicate(format: "title CONTAINS %@", name)).firstMatch.waitForExistence(timeout: 3)
            app.typeKey(.escape, modifierFlags: [])
            app.typeKey(.escape, modifierFlags: [])
            return found
        }
        try launch("survivor.txt", "abc\n", home: home)
        sleep(8)	// 変わってから 5 秒（遅れても 6 秒）で書く
        app.terminate()
        XCTAssertTrue(app.wait(for: .notRunning, timeout: 10))
        try launch("next.txt", "abc\n", home: home)
        XCTAssertTrue(recent("survivor.txt"), "止める前に開いたファイル")
    }

    // MARK: - D5：続けて起動の途中で終わったら、初期設定に戻して起動できる

    func testDefaultSettingsAfterFailedStarts() throws {
        let home = "fix8-start-\(UUID().uuidString.prefix(8))"
        func start(_ failed: Int) {
            if app.state != .notRunning { app.terminate() }
            app = XCUIApplication()
            app.launchArguments = ["-SakuraUITesting", "YES", "-ApplePersistenceIgnoreState", "YES", "-AppleLanguages", "(ja)", "-SakuraUITestingHome", home,
                                   "-SakuraUITestingFailedStarts", String(failed)]
            app.launch()
        }
        let question = "Sakura Note が続けて起動の途中で終了しました。設定を初期設定に戻して起動しますか?"
        func toolbar() -> Bool { app.descendants(matching: .any)["toolbar"].firstMatch.exists }
        // ツールバーを隠した設定を書いて終える
        try launch("start.txt", "abc\n", settings: "Common/bDispTOOLBAR=0", home: home)
        XCTAssertFalse(toolbar())
        app.typeKey("q", modifierFlags: .command)
        XCTAssertTrue(app.wait(for: .notRunning, timeout: 10))
        // 1 回だけ：聞かない
        start(1)
        XCTAssertTrue(editors.firstMatch.waitForExistence(timeout: 15))
        XCTAssertFalse(app.staticTexts[question].exists)
        XCTAssertFalse(toolbar(), "設定はそのまま")
        // 2 回続けて：聞く。「そのまま起動」（Esc）
        start(2)
        XCTAssertTrue(app.staticTexts[question].waitForExistence(timeout: 15), "聞く")
        shot(app.dialogs.firstMatch.exists ? app.dialogs.firstMatch : app.windows.firstMatch, "D5-起動できなかったとき")
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(editors.firstMatch.waitForExistence(timeout: 15))
        XCTAssertFalse(toolbar(), "設定はそのまま")
        // 「初期設定に戻して起動」
        start(2)
        XCTAssertTrue(app.buttons["初期設定に戻して起動"].firstMatch.waitForExistence(timeout: 15))
        app.buttons["初期設定に戻して起動"].firstMatch.click()
        XCTAssertTrue(editors.firstMatch.waitForExistence(timeout: 15))
        XCTAssertTrue(waitFor { toolbar() }, "初期設定（ツールバーがある）")
        // 無事に起動したので、次は聞かない（終わりに書いた設定で起動する）
        sleep(3)
        app.typeKey("q", modifierFlags: .command)
        XCTAssertTrue(app.wait(for: .notRunning, timeout: 10))
        start(0)
        XCTAssertTrue(editors.firstMatch.waitForExistence(timeout: 15))
        XCTAssertFalse(app.staticTexts[question].exists)
        XCTAssertTrue(toolbar())
    }

    // MARK: - D30：矩形選択した文字を本当のマウスで動かす

    func testDraggingABoxSelection() throws {
        try launch("box.txt", "abcdefgh\nijklmnop\nqrstuvwx\nyz\n")
        let view = editors.firstMatch, width: CGFloat = 7
        func at(_ row: Int, _ column: CGFloat) -> XCUICoordinate { point(view, 29 + width * column, Self.row * (CGFloat(row) + 0.5)) }
        XCUIElement.perform(withKeyModifiers: .option) { at(0, 1).click(forDuration: 0.2, thenDragTo: at(1, 3)) }
        shot(app.windows.firstMatch, "D30-矩形選択")
        // 中を押して、3 行目の 5 桁目へ
        at(0, 2).click(forDuration: 0.4, thenDragTo: at(2, 5))
        XCTAssertTrue(waitFor { self.text == "adefgh\nilmnop\nqrstubcvwx\nyz   jk\n" }, text.debugDescription)
        shot(app.windows.firstMatch, "D30-動かした後")
        app.typeKey("z", modifierFlags: .command)
        XCTAssertTrue(waitFor { self.text == "abcdefgh\nijklmnop\nqrstuvwx\nyz\n" }, "1 回で元に戻る：\(text.debugDescription)")
    }

    // MARK: - 沙盒（App Store・TestFlight 版と同じ制限。macos/tools/run-tests.sh が用意する沙盒署名の App で。自分の Mac だけ）

    /// 沙盒の App は `SAKURA_SANDBOX_APP`。ファイルは测试程序の容器の中（App にとってはほかの App の場所なので、許可がないと読めない）
    private func sandbox(_ files: [String: Data]) throws -> (app: URL, folder: URL) {
        guard let path = ProcessInfo.processInfo.environment["SAKURA_SANDBOX_APP"] else { throw XCTSkip("只在 macos/tools/run-tests.sh 里运行") }
        let dir = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("SakuraMacUITest8-\(UUID().uuidString.prefix(8))")
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        do {
            for (name, data) in files {
                let file = dir.appendingPathComponent(name)
                try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                try data.write(to: file)
            }
        } catch {
            throw XCTSkip("测试程序写不了 \(dir.path)：\(error)")
        }
        // パスを打つ間は英字の入力（ユーザーの入力法は run-tests.sh が最後に戻す）
        let saved = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue()
        let filter = [kTISPropertyInputSourceID as String: "com.apple.keylayout.ABC"] as CFDictionary
        let abc = (TISCreateInputSourceList(filter, false)?.takeRetainedValue() as? [TISInputSource])?.first
        if let ascii = abc ?? TISCopyCurrentASCIICapableKeyboardInputSource()?.takeRetainedValue() { TISSelectInputSource(ascii) }
        addTeardownBlock { if let saved { TISSelectInputSource(saved) } }
        return (URL(fileURLWithPath: path), dir)
    }

    private func launchSandbox(_ url: URL, home: String) {
        app = XCUIApplication(url: url)
        app.launchArguments = ["-SakuraUITesting", "YES", "-ApplePersistenceIgnoreState", "YES", "-AppleLanguages", "(ja)", "-SakuraUITestingHome", home]
        app.launch()
        XCTAssertTrue(editors.firstMatch.waitForExistence(timeout: 15), "無題の窓口")
    }

    /// 開く・保存のパネル
    private func panel() -> XCUIElement {
        var found: XCUIElement?
        _ = waitFor(timeout: 10) {
            for id in ["open-panel", "save-panel"] {
                for query in [self.app.dialogs, self.app.windows, self.app.sheets] where query[id].firstMatch.exists { found = query[id].firstMatch; return true }
            }
            return false
        }
        XCTAssertNotNil(found, "ファイルのパネル")
        return found ?? app.dialogs.firstMatch
    }

    /// パネルにパスを打って選ぶ（⇧⌘G）
    private func choose(_ url: URL) {
        let panel = panel()
        panel.typeKey("g", modifierFlags: [.command, .shift])
        sleep(1)
        app.typeText(url.path)
        app.typeKey(.return, modifierFlags: [])
        sleep(2)
        let ok = panel.buttons["OKButton"].firstMatch
        XCTAssertTrue(ok.waitForExistence(timeout: 5) && ok.isEnabled, "\(url.lastPathComponent) を選べる")
        ok.click()
        XCTAssertTrue(waitFor(timeout: 10) { !ok.exists }, "パネルが閉じた")
    }

    private func settings(_ kind: String, _ page: String) -> XCUIElement {
        if kind == "CommonSettings" {
            app.typeKey(",", modifierFlags: .command)
        } else {
            let menu = app.menuBars.menuBarItems["設定"]
            menu.click()
            menu.menuItems.matching(NSPredicate(format: "title BEGINSWITH 'タイプ別設定' AND NOT (title CONTAINS '一覧')")).firstMatch.click()
        }
        let window = app.windows[kind]
        XCTAssertTrue(window.waitForExistence(timeout: 5), kind)
        window.staticTexts["\(kind)Page_\(page)"].click()
        return window
    }

    private func enter(_ field: XCUIElement, _ value: String) {
        XCTAssertTrue(field.waitForExistence(timeout: 3), field.identifier)
        field.click()
        field.typeKey("a", modifierFlags: .command)
        field.typeText(value)
        field.typeKey(.tab, modifierFlags: [])
    }

    /// B22：許可のないフォルダーのファイルへのタグジャンプ：フォルダーの許可を求めて、許可したらすぐ開く
    func testSandboxedTagJumpAsksForTheFolder() throws {
        let (url, dir) = try sandbox(["src/target.c": Data("int a;\nint b;\nint c;\n".utf8), "log/log.txt": Data()])
        let log = dir.appendingPathComponent("log/log.txt"), target = dir.appendingPathComponent("src/target.c")
        try Data("\(target.path)(3): error C2065\n".utf8).write(to: log)
        launchSandbox(url, home: "fix8-\(UUID().uuidString.prefix(8))")
        app.typeKey("o", modifierFlags: .command)
        choose(log)
        XCTAssertTrue(window("log.txt").waitForExistence(timeout: 10), "log.txt")
        app.typeKey(.F12, modifierFlags: [])
        let allow = app.buttons.matching(NSPredicate(format: "title == '許可' OR label == '許可'")).firstMatch
        XCTAssertTrue(allow.waitForExistence(timeout: 10), "フォルダーの許可を求める")
        shot(panel(), "B22-フォルダーの許可")
        allow.click()
        XCTAssertTrue(window("target.c").waitForExistence(timeout: 10), "許可したらすぐ開く：\(app.windows.allElementsBoundByIndex.map(\.title))")
        XCTAssertTrue(waitFor { self.place.first == 3 }, "3 行目：\(place)")
    }

    /// B21：設定で選んだ背景画像・マクロのフォルダーは、終了して起動し直しても使える
    func testSandboxedSettingFilesAfterRestart() throws {
        let picture = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 300, pixelsHigh: 200, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                                     isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        let context = try XCTUnwrap(NSGraphicsContext(bitmapImageRep: picture))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        NSColor(deviceRed: 0, green: 1, blue: 0, alpha: 1).setFill()
        NSRect(x: 0, y: 0, width: 300, height: 200).fill()
        NSGraphicsContext.restoreGraphicsState()
        let (url, dir) = try sandbox(["back.png": try XCTUnwrap(picture.representation(using: .png, properties: [:])),
                                      "macro/fix8.js": Data("Editor.InsText('MACRO-OK');".utf8)])
        let home = "fix8-\(UUID().uuidString.prefix(8))"
        /// 緑の点の数（背景画像）
        func green() -> Int {
            guard let image = app.scrollViews["editorPane"].firstMatch.screenshot().image.cgImage(forProposedRect: nil, context: nil, hints: nil),
                  let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let bitmap = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4, space: space,
                                         bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return -1 }
            bitmap.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            guard let bytes = bitmap.data?.assumingMemoryBound(to: UInt8.self) else { return -1 }
            return (0 ..< image.width * image.height).reduce(0) { n, i in n + (bytes[i * 4 + 1] > 180 && bytes[i * 4] < 140 && bytes[i * 4 + 2] < 140 ? 1 : 0) }
        }
        func check(_ name: String) {
            XCTAssertTrue(waitFor(timeout: 10) { green() > 1000 }, "\(name)：背景画像（緑の点 \(green())）")
            menu(["ツール", "登録済みマクロ", "Fix8Macro"])
            XCTAssertTrue(waitFor(timeout: 10) { self.text.contains("MACRO-OK") }, "\(name)：登録マクロ：\(text)")
        }
        launchSandbox(url, home: home)
        var window = settings("TypeSettings", "ウィンドウ")
        window.buttons["IDC_BUTTON_BACKIMG_PATH_SEL"].firstMatch.click()
        choose(dir.appendingPathComponent("back.png"))
        window.buttons["TypeSettingsOK"].click()
        window = settings("CommonSettings", "マクロ")
        window.buttons["IDC_MACRODIRREF"].firstMatch.click()
        choose(dir.appendingPathComponent("macro"))
        enter(window.textFields["IDC_MACRONAME"].firstMatch, "Fix8Macro")
        enter(window.comboBoxes["IDC_MACROPATH"].firstMatch, "fix8.js")
        window.buttons["IDC_MACRO_REG"].firstMatch.click()
        window.buttons["CommonSettingsOK"].click()
        check("設定した後")
        app.typeKey("z", modifierFlags: .command)	// 保存の確認を出さない
        app.typeKey("q", modifierFlags: .command)
        XCTAssertTrue(app.wait(for: .notRunning, timeout: 10), "⌘Q で終わる")
        launchSandbox(url, home: home)
        check("起動し直した後")
    }

    /// B20：設定のエクスポート（前は「エクスポート出来ませんでした。」）。キー割り当てはそのまま書き出せる。
    /// 強調キーワードのあるタイプ別設定は、隣に .kwd も書くのでフォルダーの許可を求める
    func testSandboxedExport() throws {
        let (url, dir) = try sandbox(["readme.txt": Data("x".utf8)])
        launchSandbox(url, home: "fix8-\(UUID().uuidString.prefix(8))")
        let made = { (try? FileManager.default.contentsOfDirectory(atPath: dir.path))?.sorted() ?? [] }
        func save(_ name: String) {
            let save = panel(), field = save.textFields["saveAsNameTextField"].firstMatch
            XCTAssertTrue(field.waitForExistence(timeout: 5), "保存のパネル")
            save.typeKey("g", modifierFlags: [.command, .shift])
            sleep(1)
            app.typeText(dir.path)
            app.typeKey(.return, modifierFlags: [])
            sleep(2)
            field.click()
            field.typeKey("a", modifierFlags: .command)
            field.typeText(name)
            app.typeKey(.return, modifierFlags: [])
        }
        func exported(_ name: String) {
            let message = app.staticTexts.matching(NSPredicate(format: "value BEGINSWITH 'ファイルをエクスポートしました'")).firstMatch
            XCTAssertTrue(message.waitForExistence(timeout: 10), "\(name)：書き出した：\(made())")
            shot(app.windows.firstMatch, "B20-\(name)")
            app.buttons["OK"].firstMatch.click()
            XCTAssertTrue(waitFor { !message.exists })
        }
        let window = settings("CommonSettings", "キー割り当て")
        window.buttons["IDC_BUTTON_EXPORT"].firstMatch.click()
        save("fix8key")
        exported("キー割り当て")
        XCTAssertEqual(made(), ["fix8key.key", "readme.txt"], ".tmp は残らない")
        let key = String(decoding: try Data(contentsOf: dir.appendingPathComponent("fix8key.key")), as: UTF8.self)
        XCTAssertTrue(key.contains("KeyBind[000]"), "中身：\(key.prefix(80))")
        window.buttons["CommonSettingsCancel"].click()

        let menu = app.menuBars.menuBarItems["設定"]
        menu.click()
        menu.menuItems.matching(NSPredicate(format: "title BEGINSWITH 'タイプ別設定一覧'")).firstMatch.click()
        let table = app.tables["IDC_LIST_TYPES_table"]
        XCTAssertTrue(table.waitForExistence(timeout: 5), "タイプ別設定一覧")
        table.staticTexts.matching(NSPredicate(format: "value BEGINSWITH 'C/C++'")).firstMatch.click()
        app.buttons["IDC_BUTTON_EXPORT"].firstMatch.click()
        save("fix8type")
        let allow = app.buttons.matching(NSPredicate(format: "title == '許可' OR label == '許可'")).firstMatch
        XCTAssertTrue(allow.waitForExistence(timeout: 10), "フォルダーの許可を求める")
        shot(panel(), "B20-フォルダーの許可")
        allow.click()
        exported("タイプ別設定")
        XCTAssertTrue(made().contains("fix8type.ini") && made().contains { $0.hasSuffix(".kwd") } && !made().contains { $0.hasSuffix(".tmp") },
                      "設定と強調キーワード：\(made())")
    }
}
