// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import XCTest

/// 第 5 次全面重测で見つけた 3 つの問題（NG-1 最近使ったファイルが灰色のまま、NG-2 折り返しを変えても横スクロールが戻らない、
/// NG-3 文字コードの窓口の JIS: の列）を、構築した App を実際に動かして確かめる。
/// 設定は测试用の設定フォルダー（毎回新しい。ユーザーの設定・履歴は使わない）。截图は「fix5-」で始まる
final class Retest5FixUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    override func tearDown() {
        app?.terminate()
        app = nil
    }

    /// 履歴が空の新しい設定フォルダーで起動し、テスト用のファイルを開く
    private func launch(file: String = "fix5.txt") {
        app?.terminate()
        app = XCUIApplication()
        app.launchArguments = ["-SakuraUITesting", "YES", "-ApplePersistenceIgnoreState", "YES", "-AppleLanguages", "(ja)",
                               "-SakuraUITestingHome", "fix5-\(UUID().uuidString.prefix(8))", "-SakuraUITestingOpenFile", file]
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
        a.name = "fix5-" + name
        a.lifetime = .keepAlways
        add(a)
    }

    private var window: XCUIElement { app.windows.firstMatch }
    private var editor: XCUIElement { app.textViews["editor"].firstMatch }

    // MARK: - NG-1：履歴が空のとき開いたファイルが「最近使ったファイル」「最近使ったフォルダー」に入り、使える

    func testRecentMenusEnabledAfterOpeningWithEmptyHistory() {
        launch()
        let file = app.menuBars.menuBarItems["ファイル"]
        for round in 1...2 {
            file.click()
            let files = file.menuItems["最近使ったファイル"]
            let folders = file.menuItems["最近使ったフォルダー"]
            XCTAssertTrue(files.waitForExistence(timeout: 3))
            XCTAssertTrue(files.isEnabled, "開いたファイルが履歴に入ったので使える（\(round) 回目）")
            XCTAssertTrue(folders.isEnabled, "フォルダーも使える（\(round) 回目）")
            files.hover()
            let entry = files.menuItems.matching(NSPredicate(format: "title CONTAINS 'fix5.txt'")).firstMatch
            XCTAssertTrue(entry.waitForExistence(timeout: 3), "子メニューに開いたファイル")
            shot(window, "1-recent-files-\(round)")
            app.typeKey(.escape, modifierFlags: [])
            app.typeKey(.escape, modifierFlags: [])
            _ = waitFor(timeout: 2) { !entry.exists }
        }
    }

    // MARK: - NG-2：横にスクロールした後「折り返し桁数」を「右端」にすると左端に戻る（行番号と行の始めが見える）

    /// 行番号の所で青い画素がある画素行の数（行番号の色は既定で青。キャレット行の下線は 1〜2 画素行だけ）
    private func lineNumberPixels() -> Int {
        // 行番号の帯：スクロール領域の左から 24 点、上から 5 行ぶん
        pixelRows(NSRect(x: 0, y: 0, width: 24, height: 100)) { $0.blueComponent > 0.6 && $0.redComponent < 0.4 && $0.greenComponent < 0.4 }
    }

    /// 2〜4 行目（line2〜line4 の短い行）の始めの所で黒い画素がある画素行の数。右へスクロールしていると何も見えないので 0
    private func shortLinePixels() -> Int {
        pixelRows(NSRect(x: 28, y: 34, width: 34, height: 48)) { $0.blueComponent < 0.4 && $0.redComponent < 0.4 && $0.greenComponent < 0.4 }
    }

    /// スクロール領域の左上から area（点）の中で、条件に合う画素がある画素行の数
    private func pixelRows(_ area: NSRect, where matches: (NSColor) -> Bool) -> Int {
        let image = window.screenshot().image
        let scroll = app.scrollViews.containing(.textView, identifier: "editor").firstMatch.frame
        let windowFrame = window.frame
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil), windowFrame.width > 0 else { return 0 }
        let scale = CGFloat(cg.width) / windowFrame.width
        let rect = CGRect(x: (scroll.minX - windowFrame.minX + area.minX) * scale, y: (scroll.minY - windowFrame.minY + area.minY) * scale,
                          width: area.width * scale, height: area.height * scale).integral
        guard let crop = cg.cropping(to: rect) else { return 0 }
        let rep = NSBitmapImageRep(cgImage: crop)
        var rows = 0
        for y in 0..<rep.pixelsHigh {
            for x in 0..<rep.pixelsWide {
                guard let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) else { continue }
                if matches(c) { rows += 1; break }
            }
        }
        return rows
    }

    /// 設定 > 折り返し桁数 の項目（名前は押したときの桁数と種類。原版 GetWrapMode の順：右端 → 最大 → 指定 → 右端）
    private func wrapWidthItem() -> XCUIElement {
        let settings = app.menuBars.menuBarItems["設定"]
        settings.click()
        let item = settings.menuItems.matching(NSPredicate(format: "title BEGINSWITH %@", "折り返し桁数")).firstMatch
        XCTAssertTrue(item.waitForExistence(timeout: 3), "設定 > 折り返し桁数")
        return item
    }

    func testWrapToWindowWidthAfterHorizontalScrollShowsLineNumbers() {
        launch()
        // 次に押すと「右端」になるところまで進める（原版 GetWrapMode の順。そのときは 120 桁（指定）で折り返していて、
        // 窓口は 120 桁より狭い）
        var ready = false
        for _ in 0..<4 {
            let item = wrapWidthItem()
            if item.title.contains("右端") {
                app.typeKey(.escape, modifierFlags: [])
                ready = true
                break
            }
            item.click()
        }
        XCTAssertTrue(ready, "「折り返し桁数: N 桁（右端）」が出る")
        XCTAssertGreaterThan(lineNumberPixels(), 20, "最初は行番号が見える")
        XCTAssertGreaterThan(shortLinePixels(), 20, "最初は 2〜4 行目の始めが見える")
        // 1 行目の末尾に文字を足して 118 桁目まで行き、右へスクロールさせる（120 桁で折り返すので窓口からはみ出す）
        editor.click()
        editor.typeKey(.upArrow, modifierFlags: .command)
        editor.typeKey(.rightArrow, modifierFlags: .command)
        editor.typeText(String(repeating: "x", count: 113))
        shot(window, "2-before-wrap")
        XCTAssertEqual(shortLinePixels(), 0, "右へスクロールして 2〜4 行目の始めが隠れた")
        XCTAssertGreaterThan(lineNumberPixels(), 20, "行番号は右へスクロールしても見える（第 8 次全面测试 B9）")
        // 設定 > 折り返し桁数: N 桁（右端）
        let item = wrapWidthItem()
        XCTAssertTrue(item.title.contains("右端"), item.title)
        item.click()
        XCTAssertTrue(waitFor { self.shortLinePixels() > 20 }, "右端で折り返したので左端に戻り、2〜4 行目の始めが見える")
        XCTAssertGreaterThan(lineNumberPixels(), 20, "行番号も見える")
        shot(window, "2-after-wrap-window-width")
    }

    // MARK: - NG-3：文字コードの窓口で全部の行の値が同じ列

    func testCharCodeBoxIsAligned() {
        launch()
        let code = app.staticTexts["statusBar.charCode"]
        XCTAssertTrue(code.waitForExistence(timeout: 5))
        code.doubleClick()
        let text = app.staticTexts["codeBox.text"]
        XCTAssertTrue(text.waitForExistence(timeout: 5), "そろえた説明の文字欄")
        let value = (text.value as? String) ?? text.label
        XCTAssertTrue(value.contains("JIS:\t"), value)
        XCTAssertFalse(value.contains("\t\t"), "タブは 1 つ（列はタブ位置で決める）：\(value)")
        // 説明の文字は題（App の名前）と同じ左端から（右に寄らない）
        let title = app.staticTexts["Sakura Note"].firstMatch
        if title.exists {
            XCTAssertEqual(text.frame.minX, title.frame.minX, accuracy: 4, "題と同じ左端")
        }
        shot(app.sheets.count > 0 ? app.sheets.firstMatch : window, "3-char-code-box")
        // 窓口の中の OK だけを押す（app.buttons["OK"] だと Touch Bar の OK に当たることがあり、それは押せない）
        let box = app.sheets.count > 0 ? app.sheets.firstMatch : app.dialogs.firstMatch
        let ok = box.buttons["OK"].firstMatch
        if ok.exists { ok.click() } else { app.typeKey(.return, modifierFlags: []) }
    }
}
