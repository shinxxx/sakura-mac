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
}
