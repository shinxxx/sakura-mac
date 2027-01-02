// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import XCTest

/// 卡死测试（1.0.2）で見つけた問題の修正を、構築した App を実際に動かして確かめる：
/// - 保存のパネル・保存の確認を出したままほかのタブへ移っても、保存も、閉じることも、終了もできる
/// - 保存の途中で App が終わっても、次に起動したとき元の内容に戻せる
/// - 1 行が長すぎるファイルは、開かずに理由を知らせる
/// - 第 4 次卡死测试：保存のパネル・「指定行へジャンプ」などを出したままの文書を、ほかの所から閉じる。⌘Q の確認が次のタブに隠れない。
///   いくつもの文書を続けて保存する・マクロで保存して閉じるとき、パネルに一つずつ答える。保存できなかった隠れているタブのメッセージが見える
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

    // MARK: - シートの出ている文書を、ほかの所から閉じる（第 4 次卡死测试）

    private func menu(_ path: [String], file: StaticString = #filePath, line: UInt = #line) {
        let top = app.menuBars.menuBarItems[path[0]]
        top.click()
        let item = top.menuItems.matching(NSPredicate(format: "title BEGINSWITH %@", path[1])).firstMatch
        XCTAssertTrue(item.waitForExistence(timeout: 5), "メニュー \(path)", file: file, line: line)
        XCTAssertTrue(item.isEnabled, "メニュー \(path) が使える", file: file, line: line)
        item.click()
    }

    /// 保存の確認（保存のパネルには「保存しない」がない）
    private var question: XCUIElement { sheet.buttons.matching(NSPredicate(format: "title IN %@ OR label IN %@", ["保存しない", "削除"], ["保存しない", "削除"])).firstMatch }

    /// 終わって、確認も出ない
    private func quit(file: StaticString = #filePath, line: UInt = #line) {
        app.typeKey("q", modifierFlags: .command)
        XCTAssertTrue(app.wait(for: .notRunning, timeout: 10), "⌘Q で終わる", file: file, line: line)
    }

    /// 既定の設定（タブなし）：無題の文書に保存のパネルを出したまま、別の窓口で「このウィンドウ以外を閉じる」：パネルが手前に来て、やめた後で
    /// 保存の確認が出る。前は確認がどこにも出ないまま、その文書はもう閉じられず、⌘Q も効かなかった
    func testClosingFromAnotherWindowWithSavePanel() throws {
        launch("first.txt")
        XCTAssertTrue(waitFor(timeout: 15) { self.text == Self.content }, "first.txt を開いた")
        app.typeKey("n", modifierFlags: .command)
        XCTAssertTrue(waitFor { self.ask("status")["visible"] == "2" }, "2 つ目の窓口")
        app.typeText("draft")
        XCTAssertTrue(waitFor { self.text == "draft" })
        app.typeKey("s", modifierFlags: .command)
        XCTAssertTrue(sheet.waitForExistence(timeout: 10), "保存パネル")
        ask("window 0")
        XCTAssertTrue(waitFor { self.ask("status")["key"] == "editor" }, "first.txt の窓口へ")
        menu(["ウィンドウ", "このウィンドウ以外を閉じる"])
        XCTAssertTrue(waitFor { self.ask("status")["key"] == "sheet" }, "パネルが手前に来る")
        XCTAssertFalse(question.exists, "まだ聞かない")
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(waitFor(timeout: 10) { self.question.exists }, "パネルをやめたら、保存の確認")
        XCTAssertEqual(app.sheets.count, 1)
        shot(app.windows.firstMatch, "4-パネルの後の確認")
        dontSave()
        XCTAssertTrue(waitFor { self.ask("status")["visible"] == "1" }, "閉じた")
        XCTAssertEqual(text, Self.content)
        quit()
    }

    /// 「指定行へジャンプ」を出したままほかのタブへ移って、「このタブ以外を閉じる」：そのタブを見せて、終わってから聞く。「キャンセル」なら残る
    func testClosingFromAnotherTabWithJumpSheet() throws {
        launchWithTwoTabs()
        app.typeKey("j", modifierFlags: .command)
        XCTAssertTrue(app.textFields["jumpLine"].waitForExistence(timeout: 5), "指定行へジャンプ")
        for cancels in [true, false] {
            selectTab(0)
            menu(["ウィンドウ", "このタブ以外を閉じる"])
            XCTAssertTrue(waitFor { self.tabs.selected == 1 }, "シートの出ているタブを見せる：\(tabs)")
            if cancels {	// 2 回目は、もうジャンプのシートはない
                XCTAssertTrue(app.textFields["jumpLine"].waitForExistence(timeout: 5))
                XCTAssertFalse(question.exists, "まだ聞かない")
                selectTab(0)	// 答えないでほかのタブへ移っても、引き戻さないし、見えないところで聞かない
                usleep(700_000)
                XCTAssertEqual(tabs.selected, 0)
                selectTab(1)
                XCTAssertTrue(app.textFields["jumpLine"].waitForExistence(timeout: 5), "ジャンプのシートがまた見える")
                XCTAssertFalse(question.exists, "まだ聞かない")
                app.typeKey(.escape, modifierFlags: [])
            }
            XCTAssertTrue(waitFor(timeout: 10) { self.question.exists }, "保存の確認")
            XCTAssertEqual(app.sheets.count, 1)
            if cancels {
                app.typeKey(.escape, modifierFlags: [])
                XCTAssertTrue(waitFor { !self.sheet.exists })
                XCTAssertTrue(waitFor { self.tabs == (1, 2) }, "残る：\(tabs)")
                XCTAssertEqual(text, "draft")
            } else {
                dontSave()
                XCTAssertTrue(waitFor { self.tabs.count == 1 }, "閉じた：\(tabs)")
            }
        }
        quit()
    }

    /// 「指定行へジャンプ」を出したままほかのタブへ移って ⌘Q：そのタブを見せて、終わってから聞く。それから App が終わる
    func testQuitWithJumpSheetOnAHiddenTab() throws {
        launchWithTwoTabs()
        app.typeKey("j", modifierFlags: .command)
        XCTAssertTrue(app.textFields["jumpLine"].waitForExistence(timeout: 5), "指定行へジャンプ")
        selectTab(0)
        app.typeKey("q", modifierFlags: .command)
        XCTAssertTrue(waitFor { self.tabs.selected == 1 }, "シートの出ているタブを見せる：\(tabs)")
        XCTAssertTrue(app.textFields["jumpLine"].waitForExistence(timeout: 5))
        XCTAssertFalse(question.exists, "まだ聞かない")
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(waitFor(timeout: 10) { self.question.exists }, "保存の確認")
        dontSave()
        XCTAssertTrue(app.wait(for: .notRunning, timeout: 10), "終わる")
    }

    /// ⌘Q：見ているタブ（変更なし）を閉じて、続けて、隠れているタブに聞く。次のタブがその確認の上に出ない
    /// （前は確認が窓口ごと隠れて、⌘Q を押しても何も起きないように見えた）
    func testQuitQuestionIsNotHiddenByTheNextTab() throws {
        launchWithTwoTabs()
        ask("open second.txt")
        XCTAssertTrue(waitFor(timeout: 10) { self.tabs == (2, 3) }, "3 つ目のタブ：\(tabs)")
        selectTab(0)
        selectTab(2)	// 閉じると、次は 0 番目
        app.typeKey("q", modifierFlags: .command)
        XCTAssertTrue(waitFor(timeout: 10) { self.question.exists }, "変更のあるタブの確認")
        usleep(1_500_000)
        XCTAssertTrue(question.exists, "そのまま見えている")
        XCTAssertEqual(text, "draft")
        XCTAssertEqual(ask("status")["key"], "sheet")
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(waitFor { !self.sheet.exists }, "Esc で取り消す")
        XCTAssertEqual(text, "draft")
        app.typeKey("q", modifierFlags: .command)
        XCTAssertTrue(waitFor(timeout: 10) { self.question.exists })
        dontSave()
        XCTAssertTrue(app.wait(for: .notRunning, timeout: 10), "終わる")
    }

    // MARK: - 続けて保存する（第 4 次卡死测试）

    /// ウィンドウ一覧の「上書き保存」で無題の文書を二つ：保存のパネルに一つずつ答える（前は後ろの一つだけで、前の一つは何も言わずに保存しなかった）。
    /// 答えないでほかのタブへ移ると、そのパネルは「キャンセル」と同じで、次の文書のパネルが見える（窓口がみんな隠れない）
    func testSavingSeveralUntitledFilesFromTheWindowList() throws {
        launchWithTwoTabs()
        app.typeKey("n", modifierFlags: .command)
        XCTAssertTrue(waitFor { self.tabs == (2, 3) }, "3 つ目のタブ：\(tabs)")
        app.typeText("another")
        XCTAssertTrue(waitFor { self.text == "another" })
        for switchesTab in [false, true] {
            menu(["ウィンドウ", "ウィンドウ一覧表示"])
            let dialog = app.dialogs["WindowListDialog"]
            XCTAssertTrue(dialog.waitForExistence(timeout: 5))
            var checked = 0
            for row in 0..<3 {
                let check = dialog.checkBoxes["WindowList.check.\(row)"]
                XCTAssertTrue(check.waitForExistence(timeout: 5))
                if check.title.contains("first.txt") || check.label.contains("first.txt") { continue }
                if check.value as? Int != 1 {	// 一覧は開いたままなので、2 回目はもう付いている
                    check.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5)).withOffset(CGVector(dx: 9, dy: 0)).click()	// 行の真ん中は題の右の空いた所で、チェックは付かない
                }
                XCTAssertEqual(check.value as? Int, 1, check.title)
                checked += 1
            }
            XCTAssertEqual(checked, 2)
            dialog.buttons.matching(NSPredicate(format: "title BEGINSWITH '上書き保存' OR label BEGINSWITH '上書き保存'")).firstMatch.click()
            var asked: Set<Int> = []
            for i in 1...2 {
                XCTAssertTrue(waitFor(timeout: 10) { self.sheet.exists && self.ask("status")["key"] == "sheet" && !asked.contains(self.tabs.selected) }, "\(i) つ目の保存パネル：\(tabs)")
                asked.insert(tabs.selected)
                XCTAssertEqual(ask("status")["visible"], "1", "パネルの出ている窓口だけが見えている（移った先のタブが、その上に残らない）")
                if switchesTab && i == 1 { ask("tab 0") } else { app.typeKey(.escape, modifierFlags: []) }
            }
            XCTAssertEqual(asked, [1, 2])
            XCTAssertTrue(waitFor { !self.sheet.exists }, "もう出ない")
            XCTAssertEqual(ask("status")["visible"], "1", "見えている窓口")
            XCTAssertEqual(tabs.count, 3)
        }
    }

    /// （無題）だけで起動して、JScript のマクロを実行する（引用符などは % で符号化して渡す。SakuraMacUITests.jsMacroArg と同じ）
    private func launchMacro(_ code: String, settings: String = "") {
        app = XCUIApplication()
        app.launchArguments = ["-SakuraUITesting", "YES", "-ApplePersistenceIgnoreState", "YES", "-AppleLanguages", "(ja)", "-SakuraUITestingHome", "hang-\(UUID().uuidString.prefix(8))"]
            + (settings.isEmpty ? [] : ["-SakuraUITestingSettings", settings])
            + ["-MTYPE=js", "-M=eval(decodeURIComponent(/" + code.addingPercentEncoding(withAllowedCharacters: .alphanumerics)! + "/.source))"]
        app.launch()
    }

    /// マクロの FileSave();FileClose();：保存のパネルに答えてから、次の命令へ。前はパネルが出たまま FileClose の確認が出て、「はい」と答えると、
    /// 二つ目のパネルが出ないまま、いつまでも待った
    func testMacroSavesThenCloses() throws {
        launchMacro("InsText('macro');FileSave();FileClose();InsText('after');")
        XCTAssertTrue(sheet.waitForExistence(timeout: 15), "FileSave の保存パネル")
        let no = app.dialogs.buttons["いいえ"]
        usleep(1_000_000)
        XCTAssertFalse(no.exists, "パネルに答えるまで、FileClose は始まらない")
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(no.waitForExistence(timeout: 10), "FileClose の確認")
        XCTAssertFalse(sheet.exists, "二つ目のパネルは出ない")
        no.click()
        XCTAssertTrue(waitFor(timeout: 10) { self.text == "after" }, "閉じて（無題）にして、続きを実行した：\(text)")
    }

    /// 「すべて上書き保存」で、隠れているタブのファイルを保存できなかった：そのタブを見せて知らせる（前は隠れたタブに付いて、全部保存できたように見えた）。
    /// マクロは、答えるまで次の命令へ進まない
    func testFailedSaveOfAHiddenTabIsShown() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("hang-locked-\(UUID().uuidString.prefix(8)).txt")
        try Data("locked\n".utf8).write(to: file)
        try FileManager.default.setAttributes([.posixPermissions: 0o444], ofItemAtPath: file.path)
        defer { try? FileManager.default.removeItem(at: file) }
        launchMacro("FileOpen('\(file.path)');InsText('x');FileNew();FileSaveAll();InsText('y');", settings: Self.tabs + ";Common/bUneditableIfUnwritable=0")
        XCTAssertTrue(sheet.waitForExistence(timeout: 20), "保存できないと知らせる")
        XCTAssertEqual(tabs.count, 2)
        XCTAssertEqual(tabs.selected, 0, "そのタブを見せる")
        usleep(1_000_000)
        XCTAssertEqual(text, "xlocked\n", "答えるまで待つ")
        XCTAssertEqual(ask("status")["key"], "sheet")
        shot(app.windows.firstMatch, "5-隠れているタブの保存の失敗")
        app.typeKey(.return, modifierFlags: [])
        XCTAssertTrue(waitFor { !self.sheet.exists }, "OK で閉じる")
        XCTAssertTrue(waitFor { self.text == "xylocked\n" }, "続きを実行した：\(text)")
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), "locked\n")
        XCTAssertTrue(ask("status")["windows"]?.contains("(更新)") == true, "まだ保存していない")
    }

    /// 「保存できませんでした」に答えないままほかのタブへ移る：戻ると、まだ出ている（前は消えた）。答えないまま「すべて上書き保存」をすると、
    /// ほかの文書は先に保存して、そのタブを見せる（前は、その文書だけ保存しないで、何も言わなかった）。答えると、その文書ももう一度保存する
    func testMessageLeftOpenWhenSwitchingTabs() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("hang-locked-\(UUID().uuidString.prefix(8)).txt")
        try Data("locked\n".utf8).write(to: file)
        try FileManager.default.setAttributes([.posixPermissions: 0o444], ofItemAtPath: file.path)
        defer { try? FileManager.default.removeItem(at: file) }
        launchMacro("FileOpen('\(file.path)');InsText('x');", settings: Self.tabs + ";Common/bUneditableIfUnwritable=0")
        XCTAssertTrue(waitFor(timeout: 20) { self.text == "xlocked\n" }, "開いて打った：\(text)")
        ask("open second.txt")
        XCTAssertTrue(waitFor(timeout: 10) { self.tabs == (1, 2) }, "2 つ目のタブ：\(tabs)")
        app.typeText("y")
        selectTab(0)
        app.typeKey("s", modifierFlags: .command)
        XCTAssertTrue(sheet.waitForExistence(timeout: 10), "保存できないと知らせる")
        for savesAll in [false, true] {
            selectTab(1)
            XCTAssertFalse(sheet.exists)
            XCTAssertTrue(app.windows.firstMatch.title.contains("(更新)"), "まだ保存していない：\(app.windows.firstMatch.title)")
            if savesAll { menu(["ファイル", "すべて上書き保存"]) } else { selectTab(0) }
            XCTAssertTrue(waitFor(timeout: 10) { self.tabs.selected == 0 && self.sheet.exists && self.ask("status")["key"] == "sheet" }, "メッセージが見えて、キーが届く：\(tabs)")
        }
        usleep(1_000_000)
        XCTAssertEqual(app.sheets.count, 1, "同じメッセージは重ならない")
        XCTAssertFalse(ask("status")["windows"]?.contains("second.txt_(更新)") == true, "ほかの文書は、もう保存した")
        // 答えると、その文書も保存する。App は沙盒の中なので、このファイルには（書き込みの権限を付けても）書けないことがある：読み取り専用のままにして、もう一度知らせるのを見る
        app.typeKey(.return, modifierFlags: [])
        usleep(1_500_000)
        XCTAssertTrue(sheet.exists && ask("status")["key"] == "sheet", "答えてから、もう一度保存した")
        XCTAssertEqual(app.sheets.count, 1)
        app.typeKey(.return, modifierFlags: [])
        XCTAssertTrue(waitFor { !self.sheet.exists }, "OK で閉じる")
        usleep(1_000_000)
        XCTAssertFalse(sheet.exists, "もう出ない")
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), "locked\n")
        selectTab(1)
        XCTAssertEqual(text, "y" + Self.content)
        app.typeKey("q", modifierFlags: .command)	// 聞かれるのは、保存できなかった文書だけ
        XCTAssertTrue(waitFor(timeout: 10) { self.question.exists && self.tabs.selected == 0 }, "保存の確認：\(tabs)")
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
