// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import XCTest

/// 第 7 次全面重測で見つけた問題の修正を、構築した App を実際に動かして確かめる（S の番号は問題のリストと同じ）。
/// 設定は测试用の設定フォルダー（毎回新しい。ユーザーの設定・履歴は使わない）。截图は「fix7-」で始まる
final class Retest7FixUITests: XCTestCase {
    private var app: XCUIApplication!
    private var folder: URL!

    override func setUpWithError() throws {
        continueAfterFailure = false
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("fix7-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDown() {
        app?.terminate()
        app = nil
        try? FileManager.default.removeItem(at: folder)
    }

    /// 新しい設定フォルダーで起動し、text のファイルを開く
    private func launch(_ name: String, _ text: String, extra: [String] = []) throws {
        let file = folder.appendingPathComponent(name)
        try Data(text.utf8).write(to: file)
        app?.terminate()
        app = XCUIApplication()
        app.launchArguments = ["-SakuraUITesting", "YES", "-ApplePersistenceIgnoreState", "YES", "-AppleLanguages", "(ja)",
                               "-SakuraUITestingHome", "fix7-\(UUID().uuidString.prefix(8))",
                               "-SakuraUITestingOpenPath", file.path] + extra
        app.launch()
        XCTAssertTrue(app.windows.matching(NSPredicate(format: "title BEGINSWITH %@", name)).firstMatch.waitForExistence(timeout: 10),
                      "\(name) を開いた")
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
        a.name = "fix7-" + name
        a.lifetime = .keepAlways
        add(a)
    }

    private func menu(_ titles: [String]) {
        var item = app.menuBars.menuBarItems[titles[0]]
        item.click()
        for title in titles.dropFirst() {
            item = item.menuItems[title].firstMatch
            XCTAssertTrue(item.waitForExistence(timeout: 3), title)
            item.click()
        }
    }

    private var editors: XCUIElementQuery { app.textViews.matching(identifier: "editor") }
    private var text: String { editors.firstMatch.value as? String ?? "" }

    /// 本文の左上から（x, y）の所
    private func point(_ view: XCUIElement, _ x: CGFloat, _ y: CGFloat) -> XCUICoordinate {
        view.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x, dy: y))
    }

    // MARK: - S15：分割したペインの間のドラッグ（別の文字が消えない・1 回で元に戻る）

    func testDragTextBetweenPanes() throws {
        let original = "alpha bravo charlie\nsecond\nthird"
        try launch("drag.txt", original)
        menu(["ウィンドウ", "上下に分割"])
        XCTAssertTrue(waitFor { self.editors.count == 2 }, "2 つのペイン")
        let panes = editors.allElementsBoundByIndex.sorted { $0.frame.minY < $1.frame.minY }
        // 上のペインで 1 行目の「alpha 」を選ぶ
        point(panes[0], 29, 8).click()
        for _ in 0..<6 { app.typeKey(.rightArrow, modifierFlags: .shift) }	// 「alpha 」
        // 下のペインの 2 行目の行末へ
        point(panes[0], 45, 8).click(forDuration: 0.6, thenDragTo: point(panes[1], 400, 26))
        XCTAssertTrue(waitFor { self.text != original }, "移動した")
        shot(app.windows.firstMatch, "S15-ペインの間のドラッグ")
        XCTAssertEqual(text, "bravo charlie\nsecondalpha \nthird")
        app.typeKey("z", modifierFlags: .command)
        XCTAssertTrue(waitFor { self.text == original }, "1 回で元に戻る：\(text)")
    }

    // MARK: - S28・S29：ダブルクリックで単語、続けて動かすと単語の単位、行番号のクリックで行

    func testDoubleClickAndLineNumber() throws {
        try launch("click.txt", "alpha bravo charlie\nsecond\nthird")
        let view = editors.firstMatch
        point(view, 45, 8).doubleClick()
        shot(app.windows.firstMatch, "S28-ダブルクリックで単語")
        app.typeText("X")
        XCTAssertTrue(waitFor { self.text == "X bravo charlie\nsecond\nthird" }, "単語を選んで置き換えた：\(text)")
        app.typeKey("z", modifierFlags: .command)
        XCTAssertTrue(waitFor { self.text.hasPrefix("alpha") }, text)
        // 行番号（左の帯）をクリック：2 行目
        point(view, 6, 26).click()
        shot(app.windows.firstMatch, "S29-行番号のクリック")
        app.typeKey(.delete, modifierFlags: [])
        XCTAssertTrue(waitFor { self.text == "alpha bravo charlie\nthird" }, "2 行目だけ消えた：\(text)")
    }

    // MARK: - S39：タブのドラッグで並べ替え、タブのない所のダブルクリックで新規作成

    func testDragTabs() throws {
        try launch("first.txt", "1", extra: ["-SakuraUITestingSettings", "Common/bDispTabWnd=1;Common/bDispTabWndMultiWin=0"])
        let window = app.windows.firstMatch
        func title(_ prefix: String) -> Bool { waitFor { self.app.windows.firstMatch.title.hasPrefix(prefix) } }
        app.typeKey("n", modifierFlags: .command)
        XCTAssertTrue(title("(無題)"), "新しいタブ")
        let bar = app.descendants(matching: .any)["tabBar"].firstMatch
        XCTAssertTrue(bar.waitForExistence(timeout: 5))
        // タブの中の決まった所（幅は 40〜50 ポイント）
        func tab(_ x: CGFloat) -> XCUICoordinate { point(bar, x, bar.frame.height / 2) }
        tab(18).click()
        XCTAssertTrue(title("first.txt"), "左のタブは first.txt")
        tab(18).click(forDuration: 0.3, thenDragTo: tab(85))
        shot(window, "S39-タブの並べ替え")
        tab(18).click()
        XCTAssertTrue(title("(無題)"), "左のタブは (無題) になった")
        tab(75).click()
        XCTAssertTrue(title("first.txt"), "右のタブは first.txt になった")
        // 最後のタブの右の何もない所
        tab(300).doubleClick()
        XCTAssertTrue(title("(無題)"), "新規作成")
        shot(app.windows.firstMatch, "S39-ダブルクリックで新規作成")
    }

    // MARK: - S78：ヘルプが手前のとき、⌘Z・⌘V・Delete が後ろの文書に届かない

    func testKeysInHelpDoNotReachDocument() throws {
        try launch("help.txt", "keep")
        editors.firstMatch.click()
        app.typeText("one ")
        let before = text
        menu(["ヘルプ", "ヘルプ目次"])
        let help = app.descendants(matching: .any).matching(identifier: "HelpWindow").firstMatch
        XCTAssertTrue(help.waitForExistence(timeout: 10))
        help.click()
        app.typeKey("z", modifierFlags: .command)
        app.typeKey("v", modifierFlags: .command)
        app.typeKey(.delete, modifierFlags: [])
        usleep(500_000)
        shot(help, "S78-ヘルプ")
        XCTAssertEqual(text, before)
    }
}
