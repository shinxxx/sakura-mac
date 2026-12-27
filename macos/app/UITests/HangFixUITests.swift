// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import XCTest

/// 卡死测试（1.0.2）で見つけた問題の修正を、構築した App を実際に動かして確かめる：
/// - 保存のパネル・保存の確認を出したままほかのタブへ移っても、保存も、閉じることも、終了もできる
/// - 保存の途中で App が終わっても、次に起動したとき元の内容に戻せる
/// - 1 行が長すぎるファイルは、開かずに理由を知らせる
///
/// 単体テスト（CloseQuestionTests・SaveProtectionTests・RegexTimeLimitTests）で確かめられないもの：本当の保存パネル・シートのキー操作・⌘Q・起動し直し。
/// 設定は测试用の設定フォルダー（ユーザーの設定・履歴は使わない）。截图は「hang-」で始まる
final class HangFixUITests: XCTestCase {
    private var app: XCUIApplication!
    private static let tabs = "Common/bDispTabWnd=1;Common/bDispTabWndMultiWin=0"
    /// App が作るファイルの中身（UITesting.testFileContent）
    private static let content = "line1\nline2\nline3\nline4\n"

    override func setUp() {
        continueAfterFailure = false
    }

    override func tearDown() {
        if let app, app.state != .notRunning { app.terminate() }
        app = nil
    }

    // MARK: - 共通の操作

    /// App が自分の設定フォルダー（home。前の起動と同じ名前なら同じフォルダー）に作るファイルを開いて起動する。
    /// path を渡すと、代わりにそのファイルを開く（開けないときはエラーを表示する）
    private func launch(_ name: String, path: String? = nil, home: String? = nil, settings: String = "", extra: [String] = []) {
        app = XCUIApplication()
        app.launchArguments = ["-SakuraUITesting", "YES", "-ApplePersistenceIgnoreState", "YES", "-AppleLanguages", "(ja)",
                               "-SakuraUITestingHome", home ?? "hang-\(UUID().uuidString.prefix(8))",
                               path == nil ? "-SakuraUITestingOpenFile" : "-SakuraUITestingOpenPath", path ?? name]
            + (settings.isEmpty ? [] : ["-SakuraUITestingSettings", settings]) + extra
        app.launch()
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
        a.name = "hang-" + name
        a.lifetime = .keepAlways
        add(a)
    }

    private var text: String { app.textViews.matching(identifier: "editor").firstMatch.value as? String ?? "" }
    private var sheet: XCUIElement { app.sheets.firstMatch }

    /// 題名でボタンを探す（macOS の版でボタンの名前が変わるときのため、なければ順番）
    private func button(in element: XCUIElement, _ titles: [String], or index: Int) -> XCUIElement {
        let named = element.buttons.matching(NSPredicate(format: "title IN %@ OR label IN %@", titles, titles)).firstMatch
        return named.exists ? named : element.buttons.element(boundBy: index)
    }

    private func dontSave() { button(in: sheet, ["保存しない", "削除"], or: 1).click() }

    /// App に頼む（UITesting.swift の `jp.sakura-editor.uitesting.space`：tab・open・status）。返事の値
    @discardableResult
    private func ask(_ command: String, file: StaticString = #filePath, line: UInt = #line) -> [String: String] {
        let board = NSPasteboard(name: NSPasteboard.Name("jp.sakura-editor.uitesting.space"))
        board.clearContents()
        board.setString(command, forType: .string)
        XCTAssertTrue(waitFor { board.string(forType: .string)?.hasPrefix("DONE") == true }, "App が「\(command)」をした", file: file, line: line)
        let result = board.string(forType: .string) ?? ""
        print("App「\(command)」：\(result)")
        var values: [String: String] = [:]
        for part in result.split(separator: " ").dropFirst() {
            let kv = part.split(separator: "=", maxSplits: 1).map(String.init)
            if kv.count == 2 { values[kv[0]] = kv[1] }
        }
        XCTAssertNil(values["error"], "「\(command)」ができなかった：\(result)", file: file, line: line)
        return values
    }

    /// 手前のタブの番号、タブの数
    private var tabs: (selected: Int, count: Int) {
        let v = ask("status")
        return (Int(v["selected"] ?? "") ?? -1, Int(v["tabs"] ?? "") ?? -1)
    }

    private func selectTab(_ index: Int, file: StaticString = #filePath, line: UInt = #line) {
        ask("tab \(index)", file: file, line: line)
        XCTAssertTrue(waitFor { self.tabs.selected == index }, "\(index) 番目のタブ：\(tabs)", file: file, line: line)
    }

    /// タブを 2 つ：0 番目は変更のないファイル、1 番目は変更のある（無題）
    private func launchWithTwoTabs() {
        launch("first.txt", settings: Self.tabs)
        XCTAssertTrue(waitFor(timeout: 15) { self.text == Self.content }, "first.txt を開いた")
        app.typeKey("n", modifierFlags: .command)
        XCTAssertTrue(waitFor { self.tabs == (1, 2) }, "2 つ目のタブ：\(tabs)")
        app.typeText("draft")
        XCTAssertTrue(waitFor { self.text == "draft" })
    }

    // MARK: - パネル・確認を出したままほかのタブへ

    /// 保存のパネルを出したままほかのタブへ移って戻る：前はパネルが消えたままで、その文書は保存も閉じることもできず、App も終了できなかった
    func testSavePanelLeftOpenWhenSwitchingTabs() throws {
        launchWithTwoTabs()
        app.typeKey("s", modifierFlags: .command)
        XCTAssertTrue(sheet.waitForExistence(timeout: 10), "保存パネル")
        selectTab(0)
        XCTAssertEqual(text, Self.content)
        XCTAssertFalse(sheet.exists, "手前のタブにシートはない")
        selectTab(1)
        XCTAssertEqual(text, "draft", "内容はそのまま")
        XCTAssertTrue(waitFor { !self.sheet.exists }, "パネルはキャンセルした")

        // Finder でほかのファイルを開いたときも同じ
        app.typeKey("s", modifierFlags: .command)
        XCTAssertTrue(sheet.waitForExistence(timeout: 10), "保存パネルをまた出せる")
        ask("open second.txt")
        XCTAssertTrue(waitFor(timeout: 10) { self.tabs == (2, 3) }, "3 つ目のタブ：\(tabs)")
        selectTab(1)
        app.typeKey("s", modifierFlags: .command)
        XCTAssertTrue(sheet.waitForExistence(timeout: 10), "またまた出せる")
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(waitFor { !self.sheet.exists })

        // 閉じられる
        app.typeKey("w", modifierFlags: .command)
        XCTAssertTrue(sheet.waitForExistence(timeout: 5), "保存の確認")
        dontSave()
        XCTAssertTrue(waitFor { self.tabs.count == 2 }, "閉じた：\(tabs)")
        app.typeKey("q", modifierFlags: .command)
        XCTAssertTrue(app.wait(for: .notRunning, timeout: 10), "⌘Q で終わる")
    }

    /// ⌘W の保存の確認を出したままほかのタブへ移って ⌘Q：前は確認が二つ重なり、一つが閉じた窓口に付いたまま残って、終了できなかった
    func testCloseQuestionLeftOpenThenQuit() throws {
        launchWithTwoTabs()
        app.typeKey("w", modifierFlags: .command)
        XCTAssertTrue(sheet.waitForExistence(timeout: 5), "保存の確認")
        selectTab(0)
        XCTAssertFalse(sheet.exists)
        app.typeKey("q", modifierFlags: .command)
        XCTAssertTrue(sheet.waitForExistence(timeout: 10), "⌘Q：待っていた確認が手前に出る")
        XCTAssertEqual(tabs.selected, 1)
        XCTAssertEqual(app.sheets.count, 1, "確認は一つだけ")
        shot(app.windows.firstMatch, "1-終了の確認")
        dontSave()
        XCTAssertTrue(app.wait(for: .notRunning, timeout: 10), "「保存しない」で終わる")
    }

    /// ⌘Q の確認を出したままほかのタブへ移って、もう一度 ⌘Q：前は何も起きなかった。確認が手前に出て、Esc で取り消せる
    func testQuitQuestionBehindOtherTab() throws {
        launchWithTwoTabs()
        selectTab(0)
        app.typeKey("q", modifierFlags: .command)
        XCTAssertTrue(sheet.waitForExistence(timeout: 10), "変更のあるタブの確認")
        XCTAssertEqual(tabs.selected, 1)
        for round in 1...2 {
            selectTab(0)
            XCTAssertFalse(sheet.exists)
            app.typeKey("q", modifierFlags: .command)
            XCTAssertTrue(sheet.waitForExistence(timeout: 10), "\(round) 回目：もう一度 ⌘Q で確認が手前に出る")
            XCTAssertEqual(app.sheets.count, 1)
            XCTAssertTrue(waitFor { self.ask("status")["key"] == "sheet" }, "\(round) 回目：キーボードは確認に届く")
        }
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(waitFor { !self.sheet.exists }, "Esc で取り消す")
        XCTAssertEqual(tabs.count, 2, "終わらないで残る")
        XCTAssertEqual(text, "draft")
        app.typeText("!")
        XCTAssertTrue(waitFor { self.text.contains("!") }, "続けて打てる：\(text)")

        app.typeKey("q", modifierFlags: .command)
        XCTAssertTrue(sheet.waitForExistence(timeout: 10))
        dontSave()
        XCTAssertTrue(app.wait(for: .notRunning, timeout: 10), "終わる")
    }

    // MARK: - 保存の途中で App が終わる

    /// 保存の途中で App が終わった（ファイルは半分しか残っていない）：次に起動したとき、元の内容に戻せる
    func testRestoreAfterQuittingWhileSaving() throws {
        let home = "hang-\(UUID().uuidString.prefix(8))"
        func saveAndQuitHalfway() {
            launch("save.txt", home: home, extra: ["-SakuraUITestingQuitWhileSaving", "YES"])
            XCTAssertTrue(waitFor(timeout: 15) { self.text == Self.content }, "開いた：\(text)")
            app.typeText("new ")
            app.typeKey("s", modifierFlags: .command)
            XCTAssertTrue(app.wait(for: .notRunning, timeout: 10), "保存の途中で終わった")
        }
        let question = "前回、「save.txt」の保存が途中で止まりました。保存を始める前の内容に戻しますか?"
        let half = String(Self.content.prefix(Self.content.utf8.count / 2))

        // あとで決める（Esc）：ファイルは途中までのまま。次に起動したときにまた聞く
        saveAndQuitHalfway()
        launch("save.txt", home: home)
        XCTAssertTrue(app.staticTexts[question].waitForExistence(timeout: 15), "聞く")
        shot(app.dialogs.firstMatch.exists ? app.dialogs.firstMatch : app.windows.firstMatch, "2-保存が途中で止まった")
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(waitFor(timeout: 15) { self.text == half }, "途中までのまま：\(text)")
        app.typeKey("q", modifierFlags: .command)
        XCTAssertTrue(app.wait(for: .notRunning, timeout: 10))

        // 戻す
        launch("save.txt", home: home)
        XCTAssertTrue(app.staticTexts[question].waitForExistence(timeout: 15), "また聞く")
        app.buttons["保存を始める前に戻す"].firstMatch.click()
        XCTAssertTrue(waitFor(timeout: 15) { self.text == Self.content }, "元の内容：\(text)")
        // ふつうに保存できて、次は聞かない
        app.typeText("new ")
        app.typeKey("s", modifierFlags: .command)
        XCTAssertTrue(waitFor { self.ask("status")["windows"]?.contains("(更新)") == false }, "保存した")
        app.typeKey("q", modifierFlags: .command)
        XCTAssertTrue(app.wait(for: .notRunning, timeout: 10))
        launch("save.txt", home: home)
        XCTAssertTrue(waitFor(timeout: 15) { self.text == "new " + Self.content }, "保存した内容：\(text)")
        XCTAssertFalse(app.staticTexts[question].exists, "もう聞かない")
    }

    // MARK: - 1 行が長すぎるファイル

    /// 前は読んでいる途中で App ごと終了した。今は開かずに、理由を知らせる（上限はふだん 512 MB。ここでは小さくする）
    func testFileWithTooLongLine() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("hang-long-\(UUID().uuidString.prefix(8)).txt")
        try Data(("short\n" + String(repeating: "あ", count: 2000) + "\n").utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        launch("", path: file.path, extra: ["-SakuraUITestingMaxLineBytes", "5000"])
        let reason = app.staticTexts.matching(NSPredicate(format: "value CONTAINS '改行のない部分が長すぎます' OR label CONTAINS '改行のない部分が長すぎます'")).firstMatch
        XCTAssertTrue(reason.waitForExistence(timeout: 15), "理由を知らせる")
        shot(app.dialogs.firstMatch.exists ? app.dialogs.firstMatch : app.windows.firstMatch, "3-1行が長すぎる")
        app.typeKey(.return, modifierFlags: [])
        XCTAssertTrue(waitFor { !reason.exists }, "OK で閉じる")
    }
}
