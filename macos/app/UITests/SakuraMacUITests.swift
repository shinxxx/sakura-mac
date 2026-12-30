// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import Carbon
import XCTest

/// 測試する App の Bundle ID。用户の Mac では run-tests.sh が正式版と違う ID で構築して、その ID を渡す（SAKURA_APP_ID）
let testAppBundleID = ProcessInfo.processInfo.environment["SAKURA_APP_ID"] ?? "com.hanagumo.texteditor"

/// 自动界面测试：真的启动 App，用键盘和菜单操作，确认已经完成的步骤的主要功能。
///
/// 每一步的细节由单元测试（Tests/、macos/core/tests）确认，这里只走一遍用户实际的操作，
/// 代替每一步都在 Mac 上手动确认。测试失败时把当时的画面截图附在结果里（macos/tools/run-tests.sh 会取出来）。
///
/// App 用 `-SakuraUITesting YES` 启动（Sources/UITesting.swift）：设置文件放在临时目录、用测试专用的剪贴板、
/// 编辑区只用英文输入，不碰用户自己的设置和剪贴板。
final class SakuraMacUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        // 不恢复上次的窗口：每次从一个无题窗口开始。
        // 界面的语言是日文（第 48 步：App 跟随系统的语言。测试按原版的日文写，与运行的 Mac 的语言无关）
        app.launchArguments = ["-SakuraUITesting", "YES", "-ApplePersistenceIgnoreState", "YES", "-AppleLanguages", "(ja)"]
        app.launch()
        XCTAssertTrue(editor.waitForExistence(timeout: 10), "启动后有编辑窗口")
        editor.click()
    }

    override func tearDown() {
        // tearDown の時点では testRun は終わっていない（hasSucceeded は常に false）ので失敗の数で調べる
        if let run = testRun, run.totalFailureCount > 0 || run.unexpectedExceptionCount > 0 {
            // 只截 App 的窗口（全屏截图会拍到用户桌面上的文件名）
            let front = app.windows.firstMatch
            guard front.exists else { app.terminate(); app = nil; return }
            let shot = XCTAttachment(screenshot: front.screenshot())
            shot.name = "失败时的画面"
            shot.lifetime = .keepAlways
            add(shot)
        }
        app.terminate()
        app = nil
    }

    private var editor: XCUIElement { app.textViews["editor"] }
    private var text: String { editor.value as? String ?? "" }

    /// 文字里的换行统一成 \n 再比较（无题文档的输入换行符按类型别设置，默认是 CRLF）
    private var normalizedText: String {
        text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
    }

    private func key(_ key: String, _ flags: XCUIElement.KeyModifierFlags = []) {
        editor.typeKey(key, modifierFlags: flags)
    }

    // MARK: - 第 9、26 步：启动、窗口

    func testLaunchOpensUntitledWindow() {
        let window = app.windows.firstMatch
        XCTAssertTrue(window.exists)
        XCTAssertTrue(window.title.contains("(無題)"), "无题窗口的标题：\(window.title)")
        XCTAssertEqual(text, "")
        // 启动时不弹出系统的“要下载字体吗”对话框（以前的默认字体是可下载字体，2026-12-01 CI 上弹出过、挡住了画面。现在同梱字体，也保留这个检查）
        // FontRegistryUIAgent 没在 LaunchServices 里登记，XCUIApplication(bundleIdentifier:) 会抛异常：用窗口一览查
        let deadline = Date().addingTimeInterval(3)
        repeat {
            XCTAssertEqual(fontAgentWindowCount(), 0, "字体下载的对话框")
            Thread.sleep(forTimeInterval: 0.5)
        } while Date() < deadline
    }

    /// 第 66 步：ルーラー（原版 CRuler）。本文の上に桁の目盛りがあり、キャレットの桁が反転している。截图を残す
    func testRuler() {
        editor.typeText("0123456789012345678901234567890\nabc")
        let window = app.windows.firstMatch
        let pane = app.scrollViews.matching(identifier: "editorPane").firstMatch
        XCTAssertTrue(pane.exists)
        let ruler = pane.descendants(matching: .any).matching(identifier: "ruler").firstMatch
        XCTAssertTrue(ruler.waitForExistence(timeout: 3), "ルーラー")
        XCTAssertEqual(ruler.frame.minY, pane.frame.minY, accuracy: 1, "ペインの一番上")
        XCTAssertLessThanOrEqual(ruler.frame.maxY, editor.frame.minY + 1, "本文より上")
        XCTAssertGreaterThan(ruler.frame.height, 2)
        keepScreenshot(window, "ruler-01-ルーラー")
    }

    /// 屏幕上 FontRegistryUIAgent（“要下载字体吗”的对话框）的窗口数
    private func fontAgentWindowCount() -> Int {
        let pids = Set(NSWorkspace.shared.runningApplications
            .filter { $0.bundleIdentifier == "com.apple.FontRegistryUIAgent" }
            .map { $0.processIdentifier })
        guard !pids.isEmpty,
              let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]
        else { return 0 }
        return windows.filter { ($0[kCGWindowOwnerPID as String] as? Int32).map(pids.contains) ?? false }.count
    }

    // MARK: - 第 25、29 步：输入、改行、撤销

    func testTypingNewlineAutoIndentAndUndo() {
        editor.typeText("\tabc\n")
        XCTAssertEqual(normalizedText, "\tabc\n\t", "Enter 接着上一行的缩进（オートインデント）")
        editor.typeText("x")
        XCTAssertEqual(normalizedText, "\tabc\n\tx")
        key("z", .command)
        XCTAssertEqual(normalizedText, "\tabc\n\t", "Cmd+Z 撤销")
        key("z", [.command, .shift])
        XCTAssertEqual(normalizedText, "\tabc\n\tx", "Shift+Cmd+Z 重做")
        let window = app.windows.firstMatch
        XCTAssertTrue(window.title.contains("(更新)"), "修改后标题有「(更新)」：\(window.title)")
    }

    func testDeleteKeys() {
        editor.typeText("abcd")
        key(XCUIKeyboardKey.delete.rawValue)
        XCTAssertEqual(text, "abc", "Delete（⌫）删除光标前的字")
        key(XCUIKeyboardKey.leftArrow.rawValue)
        key(XCUIKeyboardKey.leftArrow.rawValue)
        key(XCUIKeyboardKey.forwardDelete.rawValue)
        XCTAssertEqual(text, "ac", "fn+Delete 删除光标处的字")
    }

    // MARK: - 第 28、29 步：选择、剪贴板

    func testSelectAllCopyAndPaste() {
        editor.typeText("one\ntwo")
        key("a", .command)
        key("c", .command)
        key(XCUIKeyboardKey.rightArrow.rawValue)
        key("v", .command)
        XCTAssertEqual(normalizedText, "one\ntwoone\ntwo")
        key("a", .command)
        key("x", .command)
        XCTAssertEqual(text, "", "Cmd+X 剪切全部")
        key("v", .command)
        XCTAssertEqual(normalizedText, "one\ntwoone\ntwo")
    }

    /// 没有选择时 Cmd+C 复制一行，贴在光标所在行的上面
    func testLineCopyWithoutSelection() {
        editor.typeText("a\nb")
        key(XCUIKeyboardKey.upArrow.rawValue)
        key("c", .command)
        key("v", .command)
        XCTAssertEqual(normalizedText, "a\na\nb")
    }

    func testShiftArrowSelectionIsReplacedByTyping() {
        editor.typeText("hello")
        key(XCUIKeyboardKey.leftArrow.rawValue, .shift)
        key(XCUIKeyboardKey.leftArrow.rawValue, .shift)
        editor.typeText("p!")
        XCTAssertEqual(text, "help!")
    }

    /// 选中几行按 TAB 每行缩进，Shift+TAB 取消
    func testTabIndentsSelectedLines() {
        editor.typeText("a\nb\n")
        key("a", .command)
        key(XCUIKeyboardKey.tab.rawValue)
        XCTAssertEqual(normalizedText, "\ta\n\tb\n")
        key(XCUIKeyboardKey.tab.rawValue, .shift)
        XCTAssertEqual(normalizedText, "a\nb\n")
    }

    // MARK: - 菜单

    /// 「編集」菜单有第 29 步加的项目，并且能从菜单执行
    func testEditMenu() {
        editor.typeText("xyz")
        let menu = app.menuBars.menuBarItems["編集"]
        menu.click()
        for title in ["元に戻す", "やり直し", "切り取り", "コピー", "貼り付け", "削除", "すべて選択", "矩形貼り付け", "カーソル前を削除"] {
            XCTAssertTrue(menu.menuItems[title].exists, "「編集」>「\(title)」")
        }
        // 第 34 步起「選択」子菜单里也有「すべて選択」（与原版相同）：点「編集」直接下面的那个
        menu.menus.firstMatch.children(matching: .menuItem)["すべて選択"].click()
        menu.click()
        menu.menuItems["削除"].click()
        XCTAssertEqual(text, "", "菜单的「削除」删除选择范围")
    }

    /// 「設定」>「折り返し方法」能从菜单选择（打勾的状态 XCUITest 读不出来，由单元测试确认）
    func testWrapMenu() {
        editor.typeText("abc")
        let menu = app.menuBars.menuBarItems["設定"]
        menu.click()
        let wrap = menu.menuItems["折り返し方法"]
        wrap.hover()
        for title in ["折り返さない", "指定桁で折り返す", "右端で折り返す"] {
            XCTAssertTrue(wrap.menuItems[title].waitForExistence(timeout: 3), "「折り返し方法」>「\(title)」")
        }
        wrap.menuItems["折り返さない"].click()
        XCTAssertEqual(text, "abc", "选择后文字不变")
    }

    // MARK: - 第 32 步：検索・置換・指定行へジャンプ

    /// 「検索」菜单有第 32 步的项目
    func testSearchMenu() {
        let menu = app.menuBars.menuBarItems["検索"]
        menu.click()
        for title in ["検索...", "次を検索", "前を検索", "置換...", "検索マークの切替え", "検索開始位置へ戻る", "指定行へジャンプ..."] {
            XCTAssertTrue(menu.menuItems[title].exists, "「検索」>「\(title)」")
        }
        key(XCUIKeyboardKey.escape.rawValue)
    }

    /// 组合框的文字换成 text
    private func setComboText(_ combo: XCUIElement, _ text: String) {
        combo.click()
        combo.typeKey("a", modifierFlags: .command)
        combo.typeText(text)
    }

    /// 关掉还开着的对话框（「検索ダイアログを自動的に閉じる」关着时）
    private func closePanel(_ title: String, cancel: String) {
        let panel = app.windows[title]
        if panel.exists { panel.buttons[cancel].click() }
    }

    /// 消息框的 OK
    private func dismissMessage(containing part: String, file: StaticString = #filePath, line: UInt = #line) {
        let message = app.staticTexts.matching(NSPredicate(format: "value CONTAINS %@", part)).firstMatch
        XCTAssertTrue(message.waitForExistence(timeout: 5), "显示了消息「\(part)」", file: file, line: line)
        app.buttons["OK"].firstMatch.click()
    }

    /// 完成标志：検索ダイアログで下検索、次を検索（⌘G）、指定行へジャンプ（⌘J，第 34 步起与原版的 Ctrl+J 相同）
    func testFindNextAndJump() {
        editor.typeText("apple banana apple\nline2\nline3")
        key(XCUIKeyboardKey.upArrow.rawValue, .command)	// 文档的开头
        key("f", .command)
        let combo = app.comboBoxes["findText"]
        XCTAssertTrue(combo.waitForExistence(timeout: 5), "検索ダイアログが開いた")
        XCTAssertEqual(combo.value as? String, "apple", "カーソル位置の単語が検索文字列")
        app.buttons["findNext"].click()
        closePanel("検索", cancel: "findCancel")
        app.typeText("X")
        XCTAssertEqual(normalizedText, "X banana apple\nline2\nline3", "見つかった文字列が選択されている")

        key("g", .command)	// 次を検索
        app.typeText("Y")
        XCTAssertEqual(normalizedText, "X banana Y\nline2\nline3", "次を検索")

        key("j", .command)	// 指定行へジャンプ
        let line = app.textFields["jumpLine"]
        XCTAssertTrue(line.waitForExistence(timeout: 5), "指定行へジャンプが開いた")
        line.typeText("3\r")
        let closed = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: line)
        wait(for: [closed], timeout: 5)	// ジャンプで閉じる
        app.typeText("Z")
        XCTAssertEqual(normalizedText, "X banana Y\nline2\nZline3", "3 行目の先頭へジャンプ")
    }

    /// 見つからないときにメッセージを表示
    func testFindNotFoundMessage() {
        editor.typeText("abc")
        key("f", .command)
        let combo = app.comboBoxes["findText"]
        XCTAssertTrue(combo.waitForExistence(timeout: 5))
        setComboText(combo, "zzz")
        app.buttons["findNext"].click()
        dismissMessage(containing: "zzz")
        closePanel("検索", cancel: "findCancel")
        XCTAssertEqual(text, "abc")
    }

    /// 完成标志：置換ダイアログですべて置換
    func testReplaceAll() {
        editor.typeText("cat dog cat")
        key(XCUIKeyboardKey.upArrow.rawValue, .command)
        key("r", .command)	// 置換（第 34 步起与原版的 Ctrl+R 相同）
        let combo = app.comboBoxes["replaceText"]
        XCTAssertTrue(combo.waitForExistence(timeout: 5), "置換ダイアログが開いた")
        XCTAssertEqual(combo.value as? String, "cat")
        setComboText(app.comboBoxes["replaceText2"], "cow")
        app.buttons["replaceAll"].click()
        dismissMessage(containing: "2箇所を置換しました。")
        closePanel("置換", cancel: "replaceCancel")
        XCTAssertEqual(text, "cow dog cow")
        key("z", .command)
        XCTAssertEqual(text, "cat dog cat", "すべて置換は 1 回で元に戻る")
    }

    // MARK: - 第 34 步：菜单与快捷键

    /// 菜单栏按原版的 MainMenu.ini：顶层菜单的顺序、子菜单、还没有移植的功能变灰
    func testMenuBarFollowsOriginal() {
        let bar = app.menuBars.firstMatch
        for title in ["ファイル", "編集", "変換", "検索", "ツール", "設定", "ウィンドウ", "ヘルプ"] {
            XCTAssertTrue(bar.menuBarItems[title].exists, "菜单栏「\(title)」")
        }
        let search = bar.menuBarItems["検索"]
        search.click()
        XCTAssertTrue(search.menuItems["次を検索"].isEnabled, "已移植的功能可以用")
        XCTAssertTrue(search.menuItems["Grep..."].isEnabled, "原版的「Grep...」（第 43 步）")
        XCTAssertTrue(search.menuItems["タグファイルの作成..."].exists, "原版的「タグファイルの作成...」")
        XCTAssertFalse(search.menuItems["タグファイルの作成..."].isEnabled, "Mac 版没有的功能变灰（第 44 步：不附带 ctags）")
        let incremental = search.menuItems["インクリメンタルサーチ"]
        incremental.hover()
        XCTAssertTrue(incremental.menuItems["前方インクリメンタルサーチ"].waitForExistence(timeout: 3), "子菜单也与原版相同")
        key(XCUIKeyboardKey.escape.rawValue)
        key(XCUIKeyboardKey.escape.rawValue)
    }

    /// 原版的快捷键：F8 コピー、F9 貼り付け、Esc 取消选择（⌘J、⌘R 在 testFindNextAndJump、testReplaceAll）
    func testOriginalShortcuts() {
        editor.typeText("abc")
        key("a", .command)
        key(XCUIKeyboardKey.F8.rawValue)			// コピー
        key(XCUIKeyboardKey.escape.rawValue)		// 取消选择（光标留在末尾）
        key(XCUIKeyboardKey.F9.rawValue)			// 貼り付け
        XCTAssertEqual(text, "abcabc", "F8 コピー → Esc → F9 貼り付け")
    }

    /// 第 34 步（第 2 个 PR）：⌥→ 単語の右端に移動、F6 範囲選択開始（锁定后方向键扩展选择）
    func testWordMoveAndSelectionLock() {
        editor.typeText("abc def")
        key(XCUIKeyboardKey.leftArrow.rawValue, .command)	// 行頭
        key(XCUIKeyboardKey.rightArrow.rawValue, .option)	// 単語の右端に移動
        editor.typeText("X")
        XCTAssertEqual(text, "abc Xdef")
        key(XCUIKeyboardKey.F6.rawValue)					// 範囲選択開始
        key(XCUIKeyboardKey.rightArrow.rawValue)
        key(XCUIKeyboardKey.rightArrow.rawValue)
        editor.typeText("Y")
        XCTAssertEqual(text, "abc XYf", "F6 之后方向键选择，输入替换选择范围")
    }

    // MARK: - 第 44 步：編集支援

    /// 検索 >「対括弧の検索」：カーソルが対応する括弧へ移る、もう一度で戻る
    func testBracketPair() {
        editor.typeText("f(a(b)c)d")
        key(XCUIKeyboardKey.leftArrow.rawValue, .command)	// 行頭
        key(XCUIKeyboardKey.rightArrow.rawValue)
        let menu = app.menuBars.menuBarItems["検索"]
        menu.click()
        menu.menuItems["対括弧の検索"].click()
        editor.typeText("X")
        XCTAssertEqual(text, "f(a(b)cX)d", "閉じ括弧の前へ移った")
        menu.click()
        menu.menuItems["対括弧の検索"].click()
        editor.typeText("Y")
        XCTAssertEqual(text, "fY(a(b)cX)d", "開き括弧の前へ戻った")
    }

    /// ブックマーク：⌘F2 設定・解除、F2 次へ、⇧F2 前へ（原版の Ctrl+F2・F2・Shift+F2）、検索 > ブックマーク > ブックマークの一覧
    func testBookmarks() {
        editor.typeText("one\ntwo\nthree\nfour")
        key(XCUIKeyboardKey.upArrow.rawValue)			// three
        key(XCUIKeyboardKey.F2.rawValue, .command)		// 設定
        key(XCUIKeyboardKey.upArrow.rawValue, .command)	// 文書の先頭
        key(XCUIKeyboardKey.F2.rawValue)				// 次のブックマークへ
        editor.typeText("X")
        XCTAssertEqual(normalizedText, "one\ntwo\nXthree\nfour", "ブックマークの行の先頭へ移った")
        key(XCUIKeyboardKey.downArrow.rawValue, .command)	// 文書の最後
        key(XCUIKeyboardKey.F2.rawValue, .shift)		// 前のブックマークへ
        editor.typeText("Y")
        XCTAssertEqual(normalizedText, "one\ntwo\nYXthree\nfour")
        let menu = app.menuBars.menuBarItems["検索"]
        menu.click()
        let submenu = menu.menuItems["ブックマーク"]
        XCTAssertTrue(submenu.waitForExistence(timeout: 3))
        submenu.hover()
        let view = submenu.menuItems["ブックマークの一覧..."]
        XCTAssertTrue(view.waitForExistence(timeout: 3), "検索 > ブックマーク > ブックマークの一覧")
        XCTAssertTrue(view.isEnabled)
        app.typeKey(XCUIKeyboardKey.escape.rawValue, modifierFlags: [])
        app.typeKey(XCUIKeyboardKey.escape.rawValue, modifierFlags: [])
    }

    /// 検索 > インクリメンタルサーチ > 前方インクリメンタルサーチ：入力した文字で検索、ステータスメッセージ、Return で抜ける
    func testIncrementalSearch() {
        editor.typeText("abc abd")
        key(XCUIKeyboardKey.upArrow.rawValue, .command)	// 文書の先頭
        let menu = app.menuBars.menuBarItems["検索"]
        menu.click()
        let submenu = menu.menuItems["インクリメンタルサーチ"]
        XCTAssertTrue(submenu.waitForExistence(timeout: 3))
        submenu.hover()
        let item = submenu.menuItems["前方インクリメンタルサーチ"]
        XCTAssertTrue(item.waitForExistence(timeout: 3))
        item.click()
        // 第 38 步：ステータスバーのメッセージ欄に出る
        let status = app.staticTexts["statusBar.message"]
        XCTAssertTrue(status.waitForExistence(timeout: 5), "ステータスバー")
        let started = NSPredicate(format: "value BEGINSWITH 'I-Search'")
        // 子菜单的点击が効かないことがある（XCUITest）：もう一度
        if XCTWaiter.wait(for: [expectation(for: started, evaluatedWith: status)], timeout: 3) != .completed {
            menu.click()
            submenu.hover()
            item.click()
        }
        XCTAssertEqual(XCTWaiter.wait(for: [expectation(for: started, evaluatedWith: status)], timeout: 5), .completed, "ステータスメッセージ")
        editor.typeText("abd")
        XCTAssertEqual((status.value as? String)?.trimmingCharacters(in: .whitespaces), "I-Search: abd")
        editor.typeText("\r")	// 抜ける（改行は入らない）
        editor.typeText("X")		// 見つかった abd が選択されている
        XCTAssertEqual(text, "abc X")
    }

    /// 検索 > DIFF差分表示...：他の編集中のファイルと比べて、次の差分へ移る
    func testDiff() {
        editor.typeText("a\nb\nc")
        key("n", .command)	// 新しい窓口（キー入力はこの窓口へ）
        XCTAssertTrue(waitFor { app.windows.count >= 2 }, "2 つ目の窓口")
        app.typeText("a\nX\nc")
        let menu = app.menuBars.menuBarItems["検索"]
        menu.click()
        menu.menuItems["DIFF差分表示..."].click()
        let ok = app.buttons["IDOK"]
        XCTAssertTrue(ok.waitForExistence(timeout: 5), "DIFF差分表示 のダイアログ")
        ok.click()
        app.typeKey(XCUIKeyboardKey.upArrow.rawValue, modifierFlags: .command)	// 文書の先頭
        menu.click()
        menu.menuItems["次の差分へ"].click()
        app.typeText("Y")
        let texts = app.textViews.matching(identifier: "editor").allElementsBoundByIndex.map {
            ($0.value as? String ?? "").replacingOccurrences(of: "\r\n", with: "\n")
        }
        XCTAssertTrue(texts.contains("a\nYX\nc"), "変更した行へ移った：\(texts)")
    }

    /// ツール > 入力補完：編集中の単語から候補が 1 つならそのまま決まる
    func testInputCompletion() {
        editor.typeText("print_value pri")
        let menu = app.menuBars.menuBarItems["ツール"]
        menu.click()
        menu.menuItems["入力補完"].click()
        XCTAssertEqual(text, "print_value print_value", "候補が 1 つ：すぐに決まる")
    }

    /// ツール > キーマクロ（第 45 步）：記録開始 → 入力・矢印キー → 記録終了（タイトルの【キーマクロの記録中】が消える）→ 実行。
    /// 実行は一回の「元に戻す」で全部戻る
    func testKeyMacroRecordAndExecute() {
        let tools = app.menuBars.menuBarItems["ツール"]
        let window = app.windows.firstMatch
        tools.click()
        tools.menuItems["キーマクロの記録開始"].click()
        XCTAssertTrue(window.title.contains("【キーマクロの記録中】"), "記録中のタイトル：\(window.title)")
        editor.typeText("ab\n")
        key(XCUIKeyboardKey.leftArrow.rawValue)	// 前の行の末尾
        editor.typeText("X")
        tools.click()
        tools.menuItems["キーマクロの記録終了"].click()
        XCTAssertFalse(window.title.contains("【キーマクロの記録中】"), "記録終了後のタイトル：\(window.title)")
        XCTAssertEqual(normalizedText, "abX\n")
        key(XCUIKeyboardKey.downArrow.rawValue)	// 2 行目の先頭
        tools.click()
        tools.menuItems["キーマクロの実行"].click()
        XCTAssertEqual(normalizedText, "abX\nabX\n", "同じ操作をもう一度")
        // 第 65 步：原版と同じく命令ごとに一つの取り消し単位（Char の a・b・改行・X の 4 回）
        key("z", .command)
        XCTAssertEqual(normalizedText, "abX\nab\n", "最後の X だけ戻る")
        for _ in 0..<3 { key("z", .command) }
        XCTAssertEqual(normalizedText, "abX\n", "4 回で全部戻る")
    }

    /// 画面の記録（第 45 步の確認用）：ウィンドウ・パネルの画面を結果に残す（run-tests.sh の後に取り出す）
    private func keepScreenshot(_ element: XCUIScreenshotProviding, _ name: String) {
        let shot = XCTAttachment(screenshot: element.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// ツール > キーマクロの保存・読み込み（第 45 步）：保存パネル、開くパネルでファイルを選ぶ、文法の誤りのあるファイルの実行で原版の 2 つのメッセージ
    func testKeyMacroPanelsAndLoadError() throws {
        let dir = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("SakuraMacUITest")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let bad = dir.appendingPathComponent("bad-\(UUID().uuidString.prefix(8)).mac")
        try "Down(0);\r\nNoSuch(1);\r\n".write(to: bad, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: bad) }

        let tools = app.menuBars.menuBarItems["ツール"]
        let window = app.windows.firstMatch
        tools.click()
        tools.menuItems["キーマクロの記録開始"].click()
        editor.typeText("abc")
        keepScreenshot(window, "step45-recording-title")
        tools.click()
        keepScreenshot(app.menuBars.menuBarItems["ツール"].menus.firstMatch, "step45-tools-menu-recording")
        tools.menuItems["キーマクロの記録終了"].click()

        // 保存パネル（キャンセル）
        tools.click()
        tools.menuItems["キーマクロの保存"].click()
        let save = app.sheets.firstMatch.exists ? app.sheets.firstMatch : app.dialogs.firstMatch
        XCTAssertTrue(save.waitForExistence(timeout: 5), "保存パネル")
        keepScreenshot(save, "step45-save-panel")
        save.typeKey(.escape, modifierFlags: [])

        // 開くパネルでファイルを選ぶ（⇧⌘G でパスを入れる）
        tools.click()
        tools.menuItems["キーマクロの読み込み"].click()
        let open = app.dialogs.firstMatch
        XCTAssertTrue(open.waitForExistence(timeout: 5), "開くパネル")
        keepScreenshot(open, "step45-open-panel")
        open.typeKey("g", modifierFlags: [.command, .shift])
        sleep(1)
        app.typeText(bad.path)
        app.typeKey(.return, modifierFlags: [])
        sleep(1)
        app.typeKey(.return, modifierFlags: [])
        XCTAssertTrue(waitFor { !open.exists }, "開くパネルが閉じた")

        // 実行：文法の誤り → 読み込めない
        tools.click()
        tools.menuItems["キーマクロの実行"].click()
        let first = app.staticTexts.matching(NSPredicate(format: "value CONTAINS %@", "NoSuchは存在しない関数です")).firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 5), "Macro読み込みエラー")
        keepScreenshot(app.dialogs.firstMatch.exists ? app.dialogs.firstMatch : app.windows.firstMatch, "step45-load-error")
        app.buttons["OK"].firstMatch.click()
        let second = app.staticTexts.matching(NSPredicate(format: "value CONTAINS %@", "ファイルを開けませんでした。")).firstMatch
        XCTAssertTrue(second.waitForExistence(timeout: 5), "ファイルを開けませんでした")
        keepScreenshot(app.dialogs.firstMatch.exists ? app.dialogs.firstMatch : app.windows.firstMatch, "step45-open-error")
        app.buttons["OK"].firstMatch.click()
        XCTAssertEqual(normalizedText, "abc", "一行も実行しない")
    }

    /// 第 45 步の UI 用のマクロファイル（テストプログラムの容器。App からは沙盒の外だが UI テストの App は読める）
    private func writeMacro(_ name: String, _ source: String) throws -> URL {
        let dir = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("SakuraMacUITest")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("\(UUID().uuidString.prefix(8))-\(name)")
        try source.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    /// 開くパネルでパスを入れて開く（⇧⌘G）
    private func choose(_ url: URL, in panel: XCUIElement) {
        XCTAssertTrue(panel.waitForExistence(timeout: 5), "開くパネル")
        panel.typeKey("g", modifierFlags: [.command, .shift])
        sleep(1)
        app.typeText(url.path)
        app.typeKey(.return, modifierFlags: [])
        sleep(1)
        app.typeKey(.return, modifierFlags: [])
    }

    /// ツール > 名前を指定してマクロ実行（第 45 步）：JScript のマクロを選んで実行。WScript.Shell の Popup、スクリプトのエラーのメッセージ
    func testJScriptMacroFromMenu() throws {
        let ok = try writeMacro("ok.js", "InsText('JS!');\nvar sh = new ActiveXObject('WScript.Shell');\nsh.Popup('マクロから ' + GetLineStr(1), 0, 'Popup のテスト', 0);\n")
        let bad = try writeMacro("bad.js", "InsText('?');\n\nNoSuchFunction();\n")
        defer {
            try? FileManager.default.removeItem(at: ok)
            try? FileManager.default.removeItem(at: bad)
        }
        let tools = app.menuBars.menuBarItems["ツール"]
        tools.click()
        tools.menuItems["名前を指定してマクロ実行..."].click()
        choose(ok, in: app.dialogs.firstMatch)
        let popup = app.staticTexts.matching(NSPredicate(format: "value CONTAINS %@", "マクロから JS!")).firstMatch
        XCTAssertTrue(popup.waitForExistence(timeout: 10), "Popup")
        keepScreenshot(app.dialogs.firstMatch.exists ? app.dialogs.firstMatch : app.windows.firstMatch, "step45-js-popup")
        app.buttons["OK"].firstMatch.click()
        XCTAssertTrue(waitFor { self.text == "JS!" }, "マクロの結果：\(text)")

        tools.click()
        tools.menuItems["名前を指定してマクロ実行..."].click()
        choose(bad, in: app.dialogs.firstMatch)
        let error = app.staticTexts.matching(NSPredicate(format: "value BEGINSWITH %@", "[Line 3]")).firstMatch
        XCTAssertTrue(error.waitForExistence(timeout: 10), "エラーの行番号")
        keepScreenshot(app.dialogs.firstMatch.exists ? app.dialogs.firstMatch : app.windows.firstMatch, "step45-js-error")
        app.buttons["OK"].firstMatch.click()
        XCTAssertTrue(waitFor { self.text == "JS!?" }, "エラーの前までは実行：\(text)")
        key("z", .command)
        XCTAssertTrue(waitFor { self.text == "JS!" }, "一回の元に戻す")
    }

    /// 共通設定 > マクロ で登録 → ツール > 登録済みマクロ に出て実行できる。キャンセル確認待ち時間を過ぎるとキャンセルの窓口（第 45 步）
    func testRegisteredMacroAndCancelDialog() throws {
        let hello = try writeMacro("hello.js", "InsText('hello');\n")
        let loop = try writeMacro("loop.js", "while (true) { GetLineCount(0); }\n")
        defer {
            try? FileManager.default.removeItem(at: hello)
            try? FileManager.default.removeItem(at: loop)
        }
        key(",", .command)
        let window = app.windows["CommonSettings"]
        XCTAssertTrue(window.waitForExistence(timeout: 5), "共通設定窗口")
        window.staticTexts["CommonSettingsPage_マクロ"].click()
        let name = window.textFields["IDC_MACRONAME"]
        XCTAssertTrue(name.waitForExistence(timeout: 2), "マクロ 页")
        func register(_ id: Int, _ title: String, _ url: URL) {
            let idPopup = window.popUpButtons["IDC_COMBO_MACROID"]
            idPopup.click()
            window.menuItems[String(id)].click()
            name.click()
            name.typeKey("a", modifierFlags: .command)
            name.typeText(title)
            sleep(2)    // 日本語を打つと XCTest が入力ソースを切り替え、macOS の「U+」の小さな窓が下のパスの欄に重なる。消えるのを待つ
            let path = window.comboBoxes["IDC_MACROPATH"]
            path.click()
            path.typeKey("a", modifierFlags: .command)
            path.typeText(url.path)
            window.buttons["IDC_MACRO_REG"].click()
        }
        register(1, "こんにちは", hello)
        register(2, "無限ループ", loop)
        let timer = window.textFields["IDC_MACROCANCELTIMER"]
        timer.click()
        timer.typeKey("a", modifierFlags: .command)
        timer.typeText("1")
        keepScreenshot(window, "step45-macro-settings")
        window.buttons["CommonSettingsOK"].click()
        XCTAssertFalse(window.waitForExistence(timeout: 1), "OK で閉じる")

        let tools = app.menuBars.menuBarItems["ツール"]
        tools.click()
        tools.menuItems["登録済みマクロ"].hover()
        tools.menuItems["こんにちは"].click()
        XCTAssertTrue(waitFor { self.text == "hello" }, "登録マクロの結果：\(text)")

        tools.click()
        tools.menuItems["登録済みマクロ"].hover()
        tools.menuItems["無限ループ"].click()
        // キャンセルの窓口（スクリプトの実行中はアクセシビリティの一覧に出てこないので、画面で確かめて Esc でキャンセル）
        sleep(3)
        keepScreenshot(XCUIScreen.main, "step45-cancel-dialog")
        app.typeKey(.escape, modifierFlags: [])
        let aborted = app.staticTexts.matching(NSPredicate(format: "value CONTAINS %@", "マクロの実行を中断しました。")).firstMatch
        XCTAssertTrue(aborted.waitForExistence(timeout: 10), "中断のメッセージ")
        app.buttons["OK"].firstMatch.click()
    }

    /// 検索 > ダイレクトタグジャンプ：カーソル位置の単語を tags ファイルで探して、そのファイルのその行へ（第 44 步）
    func testDirectTagJump() throws {
        let dir = try makeGrepFolder()
        defer { try? FileManager.default.removeItem(at: dir) }
        try "call TagTarget here\n".write(to: dir.appendingPathComponent("main.txt"), atomically: true, encoding: .utf8)
        try "one\ntwo\nthree\n".write(to: dir.appendingPathComponent("area.txt"), atomically: true, encoding: .utf8)
        try "!_TAG_FILE_SORTED\t1\t/sorted/\nTagTarget\tarea.txt\t3;\"\tf\n".write(to: dir.appendingPathComponent("tags"), atomically: true, encoding: .utf8)
        // main.txt を開く：Grep の結果からタグジャンプ（カーソルは TagTarget の先頭）
        grep(in: app, key: "TagTarget", folder: dir.path)
        XCTAssertTrue(waitFor(timeout: 10) { self.text.contains("\(dir.path)/main.txt(1,6)") }, "Grep の結果：\(text)")
        let lines = normalizedText.components(separatedBy: "\n")
        let target = try XCTUnwrap(lines.firstIndex { $0.hasPrefix("\(dir.path)/main.txt") })
        key(XCUIKeyboardKey.upArrow.rawValue, .command)
        for _ in 0..<target { key(XCUIKeyboardKey.downArrow.rawValue) }
        key(XCUIKeyboardKey.return.rawValue)
        let main = documentWindow(app, "main.txt")
        XCTAssertTrue(main.waitForExistence(timeout: 10), "main.txt が開いた")
        let menu = app.menuBars.menuBarItems["検索"]
        menu.click()
        menu.menuItems["ダイレクトタグジャンプ"].click()
        let area = documentWindow(app, "area.txt")
        XCTAssertTrue(area.waitForExistence(timeout: 10), "tags の area.txt が開いた")
        let areaEditor = area.textViews["editor"]
        areaEditor.typeText("Z")
        XCTAssertEqual(areaEditor.value as? String, "one\ntwo\nZthree\n", "3 行目へ移った")
    }

    /// 設定 >「Windows のキー割り当てを使う」：⌃ 是 Ctrl（⌃A すべて選択）。再选一次回到 Mac 方案
    func testWindowsKeyScheme() {
        editor.typeText("abc")
        let settings = app.menuBars.menuBarItems["設定"]
        settings.click()
        settings.menuItems["Windows のキー割り当てを使う"].click()
        key("a", .control)						// Windows 方案：Ctrl+A すべて選択
        editor.typeText("X")
        XCTAssertEqual(text, "X", "⌃A すべて選択")

        settings.click()
        settings.menuItems["Windows のキー割り当てを使う"].click()
        editor.typeText("yz")
        key("a", .control)						// Mac 方案：⌃ 组合交给 macOS（⌃A 是「段落の先頭へ」），不是すべて選択
        editor.typeText("_")
        XCTAssertEqual(text, "_Xyz", "回到 Mac 方案后 ⌃A 移到行头（第 34 步起 macOS 的移动也走原版的論理行頭に移動），不是すべて選択")
    }

    /// ヘルプ > バージョン情報（第 34 步）：原版的内容的窗口，「OK」关闭
    func testAboutPanel() {
        let help = app.menuBars.menuBarItems["ヘルプ"]
        help.click()
        help.menuItems["バージョン情報"].click()
        // NSPanel 在 XCUITest 里不一定是 window，按里面的元素找
        let author = app.staticTexts["原作者: たけ(竹パンダ) さん"]
        XCTAssertTrue(author.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["copyInfo"].exists, "情報をコピー")
        app.buttons["aboutOK"].click()
        XCTAssertFalse(author.waitForExistence(timeout: 1))
    }

    /// 樱花粉色の画素（图标の底色）がある：灰色の占位图标では false。
    /// 2026-12-17 改名：图标は自己画的（粉色の底・折角の纸）。底色は淡い粉色（彩度 0.16〜0.47）なので、色相も見る
    static func hasPinkPixels(_ image: NSImage) -> Bool {
        guard let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) else { return false }
        var pink = 0
        for y in stride(from: 0, to: rep.pixelsHigh, by: 2) {
            for x in stride(from: 0, to: rep.pixelsWide, by: 2) {
                guard let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) else { continue }
                let hue = c.hueComponent
                if (hue > 0.85 || hue < 0.02) && c.saturationComponent > 0.12 && c.brightnessComponent > 0.6 { pink += 1 }
            }
        }
        return pink >= 30
    }

    /// 第 51 步：バージョン情報の「ライセンス情報…」と App 菜单の「ライセンス情報…」：一覧、選ぶと原文、OK で閉じる。截图を残す
    func testLicenses() {
        let help = app.menuBars.menuBarItems["ヘルプ"]
        help.click()
        help.menuItems["バージョン情報"].click()
        let open = app.buttons["showLicenses"]
        XCTAssertTrue(open.waitForExistence(timeout: 5), "バージョン情報の「ライセンス情報…」")
        let about = app.descendants(matching: .any).matching(identifier: "about").firstMatch
        keepScreenshot(about.exists ? about : app.windows.firstMatch, "license-01-バージョン情報")
        // 第 66 步：构建の日時（この Mac の時刻、さっき構建したもの）と提交编号（短哈希）が出ている
        let versionText = app.staticTexts["version"].value as? String ?? ""
        XCTAssertNotNil(versionText.range(of: #"\nビルド: \d{4}-\d{2}-\d{2} \d{2}:\d{2}\n"#, options: .regularExpression), versionText)
        XCTAssertNotNil(versionText.range(of: #"\nコミット: [0-9a-f]{7,}\+?\n"#, options: .regularExpression), versionText)
        if let line = versionText.split(separator: "\n").first(where: { $0.hasPrefix("ビルド: ") }) {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = "yyyy-MM-dd HH:mm"
            let built = formatter.date(from: String(line.dropFirst("ビルド: ".count)))
            XCTAssertNotNil(built, String(line))
            if let built { XCTAssertLessThan(abs(built.timeIntervalSinceNow), 24 * 3600, "構建から 1 日以内：\(line)") }
        }
        // 图标是自己画的图标（樱花粉色の底）で、灰色の占位图标ではない
        let icon = app.images["aboutIcon"]
        XCTAssertTrue(icon.exists, "バージョン情報の图标")
        XCTAssertTrue(Self.hasPinkPixels(icon.screenshot().image), "图标が灰色（占位图标）")
        open.click()
        let window = app.windows["licenses"]
        XCTAssertTrue(window.waitForExistence(timeout: 5), "ライセンス情報の窓")
        let text = window.textViews["licenseText"]
        XCTAssertTrue((text.value as? String ?? "").hasPrefix("Sakura Editor\nzlib License"), "最初はサクラエディタ")
        let list = window.tables["licenseList"]
        for (title, head) in [("Onigmo 6.2.0", "Onigmo 6.2.0\nBSD 2-Clause License"), ("bregonig 4.20", "bregonig 4.20\nArtistic License"), ("Sarasa Gothic 1.0.44", "Sarasa Gothic 1.0.44\nSIL Open Font License 1.1"), ("C/Migemo 1.3e", "C/Migemo 1.3e\nMIT License")] {
            let row = list.staticTexts[title]
            XCTAssertTrue(row.waitForExistence(timeout: 2), "一覧の \(title)")
            row.click()
            let value = text.value as? String ?? ""
            XCTAssertTrue(value.hasPrefix(head), "\(title)：\(value.prefix(60))")
        }
        XCTAssertTrue((text.value as? String ?? "").contains("SKK 辞書、GPL）は同梱していません"))
        keepScreenshot(window, "license-02-ライセンス情報-C/Migemo")
        window.buttons["licensesOK"].click()
        XCTAssertFalse(window.waitForExistence(timeout: 1))
        if app.buttons["aboutOK"].exists { app.buttons["aboutOK"].click() }

        // App 菜单
        let appMenu = app.menuBars.menuBarItems.element(boundBy: 1)
        appMenu.click()
        appMenu.menuItems["ライセンス情報…"].click()
        XCTAssertTrue(window.waitForExistence(timeout: 5), "App 菜单から")
        window.buttons["licensesOK"].click()
        XCTAssertFalse(window.waitForExistence(timeout: 1))
    }

    // MARK: - 第 39 步：共通設定窗口

    /// ⌘,（App 菜单的「設定…」）打开共通設定：左边是原版的页，换页，改一项按 OK，再打开时是改过的值、上次的页
    func testCommonSettingsWindow() {
        key(",", .command)
        let window = app.windows["CommonSettings"]
        XCTAssertTrue(window.waitForExistence(timeout: 5), "共通設定窗口")
        XCTAssertTrue(window.staticTexts["CommonSettingsPage_バックアップ"].exists, "页的列表")

        window.staticTexts["CommonSettingsPage_タブバー"].click()
        XCTAssertTrue(window.checkBoxes["IDC_CHECK_DispTabWnd"].waitForExistence(timeout: 2), "タブバー 页")

        window.staticTexts["CommonSettingsPage_全般"].click()
        let freeCaret = window.checkBoxes["IDC_CHECK_FREECARET"]
        XCTAssertTrue(freeCaret.waitForExistence(timeout: 2))
        XCTAssertFalse(window.checkBoxes["IDC_CHECK_USETRAYICON"].isEnabled, "タスクトレイ は Mac 版では使えない")
        let before = freeCaret.value as? Int ?? -1
        freeCaret.click()
        window.buttons["CommonSettingsOK"].click()
        XCTAssertFalse(window.waitForExistence(timeout: 1), "OK で閉じる")

        key(",", .command)
        XCTAssertTrue(window.waitForExistence(timeout: 5))
        XCTAssertTrue(freeCaret.waitForExistence(timeout: 2), "上次的页（全般）")
        XCTAssertEqual(freeCaret.value as? Int, before == 1 ? 0 : 1, "OK した値")

        // キャンセル は変えない
        freeCaret.click()
        window.buttons["CommonSettingsCancel"].click()
        key(",", .command)
        XCTAssertTrue(freeCaret.waitForExistence(timeout: 5))
        XCTAssertEqual(freeCaret.value as? Int, before == 1 ? 0 : 1, "キャンセル した値は残らない")
        window.buttons["CommonSettingsCancel"].click()
    }

    /// 共通設定 > ウィンドウ「位置と大きさの設定」（模态的对话框）、ファイル名表示 的置換リスト（第 39 步第 2 个 PR）
    func testCommonSettingsDialogAndList() {
        key(",", .command)
        let window = app.windows["CommonSettings"]
        XCTAssertTrue(window.waitForExistence(timeout: 5), "共通設定窗口")

        window.staticTexts["CommonSettingsPage_ウィンドウ"].click()
        let sizeButton = window.buttons["IDC_BUTTON_WINSIZE"]
        XCTAssertTrue(sizeButton.waitForExistence(timeout: 2))
        sizeButton.click()
        // 模态的面板在可访问性树里不一定是 windows（NSPanel 有时是 dialogs），按控件找
        let sizeSet = app.radioButtons["IDC_RADIO_WINSIZE_SET"]
        XCTAssertTrue(sizeSet.waitForExistence(timeout: 5), "ウィンドウの位置と大きさ")
        sizeSet.click()
        let width = app.textFields["IDC_EDIT_SX"]
        XCTAssertTrue(width.isEnabled, "直接指定 のとき 幅 を変えられる")
        app.radioButtons["IDC_RADIO_WINSIZE_DEF"].click()
        XCTAssertFalse(width.isEnabled)
        app.buttons["IDOK"].click()
        XCTAssertFalse(sizeSet.waitForExistence(timeout: 1), "閉じる で閉じる")

        window.staticTexts["CommonSettingsPage_ファイル名表示"].click()
        let table = window.tables["IDC_LIST_FNAME_table"]
        XCTAssertTrue(table.waitForExistence(timeout: 2), "置換リスト")
        let count = table.tableRows.count
        let from = window.textFields["IDC_EDIT_FNAME_FROM"]
        // 设置窗口的输入框不限制成英文输入：日文、中文输入法打开时路径会变成未确定文字。输入的这段时间换成英文键盘
        let savedInputSource = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue()
        if let ascii = TISCopyCurrentASCIICapableKeyboardInputSource()?.takeRetainedValue() {
            TISSelectInputSource(ascii)
        }
        defer { if let savedInputSource { TISSelectInputSource(savedInputSource) } }
        from.click()
        from.typeKey("a", modifierFlags: .command)
        from.typeText("/Volumes/UITest/")
        window.buttons["IDC_BUTTON_FNAME_ADD"].click()
        XCTAssertEqual(table.tableRows.count, count + 1, "追加")
        window.buttons["IDC_BUTTON_FNAME_DEL"].click()
        XCTAssertEqual(table.tableRows.count, count, "削除")
        window.buttons["CommonSettingsCancel"].click()
    }

    // MARK: - 第 40 步：タイプ別設定窗口

    /// 設定 > タイプ別設定：这个文档的类型（无题是「基本」）。スクリーン 的「SPACEの挿入」打开按 OK → TAB 键输入空白；
    /// 再打开时是改过的值，关掉按 OK → TAB 键输入 TAB。「基本」的名字不能改
    func testTypeSettingsWindow() {
        let window = app.windows["TypeSettings"]
        func openTypeSettings() {
            let settings = app.menuBars.menuBarItems["設定"]
            settings.click()
            let item = settings.menuItems.matching(NSPredicate(format: "title BEGINSWITH 'タイプ別設定' AND NOT (title CONTAINS '一覧')")).firstMatch
            XCTAssertTrue(item.waitForExistence(timeout: 3), "「設定」>「タイプ別設定」")
            item.click()
            XCTAssertTrue(window.waitForExistence(timeout: 5), "タイプ別設定窗口")
        }
        editor.click()
        openTypeSettings()
        XCTAssertTrue(window.staticTexts["TypeSettingsPage_キーワードヘルプ"].exists, "页的列表")
        window.staticTexts["TypeSettingsPage_スクリーン"].click()
        let insSpace = window.checkBoxes["IDC_CHECK_INS_SPACE"]
        XCTAssertTrue(insSpace.waitForExistence(timeout: 2), "スクリーン 页")
        XCTAssertEqual(window.textFields["IDC_EDIT_TYPENAME"].value as? String, "基本", "无题是「基本」")
        XCTAssertFalse(window.textFields["IDC_EDIT_TYPENAME"].isEnabled, "「基本」の名前は変えられない")
        XCTAssertEqual(insSpace.value as? Int, 0)
        insSpace.click()
        window.buttons["TypeSettingsOK"].click()
        XCTAssertFalse(window.waitForExistence(timeout: 1), "OK で閉じる")

        editor.click()
        key(XCUIKeyboardKey.tab.rawValue)
        XCTAssertFalse(text.isEmpty)
        XCTAssertFalse(text.contains("\t"), "SPACEの挿入：TAB 键输入空白")
        XCTAssertTrue(text.allSatisfy { $0 == " " }, "空白：\(text)")

        openTypeSettings()
        XCTAssertTrue(insSpace.waitForExistence(timeout: 2), "上次的页（スクリーン）")
        XCTAssertEqual(insSpace.value as? Int, 1, "OK した値")
        insSpace.click()
        window.buttons["TypeSettingsOK"].click()
        editor.click()
        key("a", .command)
        key(XCUIKeyboardKey.tab.rawValue)
        XCTAssertEqual(text, "\t", "SPACEの挿入 を外すと TAB")
        key("z", .command)
        key("z", .command)
    }

    /// タイプ別設定 > カラー（第 40 步第 2 个 PR）：色指定リストの「コメント」を選び「太字」を切り替えて OK → 再び開くと切り替わっている。
    /// 正規表現キーワード：キーワードを追加して OK → 再び開くと一覧にある
    func testTypeSettingsColorAndRegex() {
        let window = app.windows["TypeSettings"]
        func openTypeSettings() {
            let settings = app.menuBars.menuBarItems["設定"]
            settings.click()
            settings.menuItems.matching(NSPredicate(format: "title BEGINSWITH 'タイプ別設定' AND NOT (title CONTAINS '一覧')")).firstMatch.click()
            XCTAssertTrue(window.waitForExistence(timeout: 5), "タイプ別設定窗口")
        }
        editor.click()
        openTypeSettings()
        window.staticTexts["TypeSettingsPage_カラー"].click()
        let table = window.tables["IDC_LIST_COLORS_table"]
        XCTAssertTrue(table.waitForExistence(timeout: 2), "色指定リスト")
        let comment = table.staticTexts["コメント"]	// 太字にできる色（テキスト・ルーラー等はできない）
        XCTAssertTrue(comment.waitForExistence(timeout: 2))
        comment.click()
        let bold = window.checkBoxes["IDC_CHECK_BOLD"]
        XCTAssertTrue(bold.isEnabled, "コメントは太字にできる")
        let before = bold.value as? Int ?? -1
        bold.click()
        window.buttons["TypeSettingsOK"].click()
        XCTAssertFalse(window.waitForExistence(timeout: 1))

        openTypeSettings()
        XCTAssertTrue(table.waitForExistence(timeout: 2), "上次的页（カラー）")
        comment.click()
        XCTAssertEqual(bold.value as? Int, before == 1 ? 0 : 1, "OK した太字")
        bold.click()	// 元に戻す

        window.staticTexts["TypeSettingsPage_正規表現キーワード"].click()
        let regexTable = window.tables["IDC_LIST_REGEX_table"]
        XCTAssertTrue(regexTable.waitForExistence(timeout: 2))
        let count = regexTable.tableRows.count
        let savedInputSource = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue()
        if let ascii = TISCopyCurrentASCIICapableKeyboardInputSource()?.takeRetainedValue() {
            TISSelectInputSource(ascii)
        }
        defer { if let savedInputSource { TISSelectInputSource(savedInputSource) } }
        let field = window.textFields["IDC_EDIT_REGEX"]
        field.click()
        field.typeKey("a", modifierFlags: .command)
        field.typeText("/uitest[0-9]+/k")
        window.buttons["IDC_BUTTON_REGEX_ADD"].click()
        XCTAssertEqual(regexTable.tableRows.count, count + 1, "追加")
        window.buttons["TypeSettingsOK"].click()
        XCTAssertFalse(window.waitForExistence(timeout: 1))

        openTypeSettings()
        XCTAssertTrue(regexTable.waitForExistence(timeout: 2), "上次的页（正規表現キーワード）")
        XCTAssertEqual(regexTable.tableRows.count, count + 1, "OK した一覧")
        // 界面测试模式的设置不保存（UITesting.swift），戻さなくてよい
        window.buttons["TypeSettingsCancel"].click()
    }

    /// 設定 > タイプ別設定一覧（第 40 步第 3 个 PR）：一覧が出る。追加すると 1 行増え、削除（確認して OK）で戻る。
    /// 共通設定 > 強調キーワード：セット名とキーワードの一覧が出る
    func testTypeListAndKeywordPage() {
        editor.click()
        let settings = app.menuBars.menuBarItems["設定"]
        settings.click()
        let item = settings.menuItems.matching(NSPredicate(format: "title BEGINSWITH 'タイプ別設定一覧'")).firstMatch
        XCTAssertTrue(item.waitForExistence(timeout: 3), "「設定」>「タイプ別設定一覧」")
        item.click()
        let table = app.tables["IDC_LIST_TYPES_table"]
        XCTAssertTrue(table.waitForExistence(timeout: 5), "タイプ別設定一覧")
        let count = table.tableRows.count
        XCTAssertGreaterThan(count, 10)
        XCTAssertTrue(table.staticTexts["基本"].exists)
        app.buttons["IDC_BUTTON_ADD_TYPE"].click()
        XCTAssertEqual(table.tableRows.count, count + 1, "追加")
        app.buttons["IDC_BUTTON_DEL_TYPE"].click()
        let ok = app.buttons["OK"].firstMatch	// 確認（NSAlert）
        XCTAssertTrue(ok.waitForExistence(timeout: 3), "削除の確認")
        ok.click()
        XCTAssertEqual(table.tableRows.count, count, "削除")
        app.buttons["IDCANCEL"].click()
        XCTAssertFalse(table.waitForExistence(timeout: 1), "キャンセルで閉じる")

        key(",", .command)
        let window = app.windows["CommonSettings"]
        XCTAssertTrue(window.waitForExistence(timeout: 5), "共通設定窗口")
        window.staticTexts["CommonSettingsPage_強調キーワード"].click()
        let combo = window.popUpButtons["IDC_COMBO_SET"]
        XCTAssertTrue(combo.waitForExistence(timeout: 2))
        XCTAssertTrue(combo.isEnabled, "強調キーワード のページが使える")
        XCTAssertGreaterThan(window.tables["IDC_LIST_KEYWORD_table"].tableRows.count, 0, "キーワードの一覧")
        window.buttons["CommonSettingsCancel"].click()
    }

    // MARK: - 第 41 步：共通設定 > キー割り当て・メインメニュー・ツールバー・カスタムメニュー

    /// 共通設定 > キー割り当て：種別「選択系」の「すべて選択」を F12 に割り当てて OK → 編集画面で F12 が すべて選択
    func testKeyBindPage() {
        key(",", .command)
        let window = app.windows["CommonSettings"]
        XCTAssertTrue(window.waitForExistence(timeout: 5), "共通設定窗口")
        window.staticTexts["CommonSettingsPage_キー割り当て"].click()
        let combo = window.popUpButtons["IDC_COMBO_FUNCKIND"]
        XCTAssertTrue(combo.waitForExistence(timeout: 2), "キー割り当て のページ")
        combo.click()
        app.menuItems["選択系"].click()
        window.tables["IDC_LIST_FUNC_table"].staticTexts["すべて選択"].click()
        window.tables["IDC_LIST_KEY_table"].staticTexts["F12"].click()
        let keysFunc = window.descendants(matching: .any)["IDC_EDIT_KEYSFUNC"].firstMatch	// 読み取り専用の欄は staticText になることがある
        XCTAssertNotEqual(keysFunc.value as? String, "すべて選択")
        window.buttons["IDC_BUTTON_ASSIGN"].click()
        XCTAssertEqual(keysFunc.value as? String, "すべて選択", "割当")
        XCTAssertTrue(window.tables["IDC_LIST_ASSIGNEDKEYS_table"].staticTexts["F12"].exists, "機能に割り当てられているキー")
        window.buttons["CommonSettingsOK"].click()
        XCTAssertFalse(window.waitForExistence(timeout: 1), "OK で閉じる")

        editor.click()
        editor.typeText("abc")
        editor.typeKey(.F12, modifierFlags: [])
        editor.typeText("x")
        XCTAssertEqual(text, "x", "F12 で すべて選択 して x に置き換わる")
    }

    /// 共通設定 > メインメニュー：「ファイル」を下位項目ごと削除して OK → 菜单栏に「ファイル」が無くなる
    func testMainMenuPage() {
        XCTAssertTrue(app.menuBars.menuBarItems["ファイル"].exists)
        key(",", .command)
        let window = app.windows["CommonSettings"]
        XCTAssertTrue(window.waitForExistence(timeout: 5), "共通設定窗口")
        window.staticTexts["CommonSettingsPage_メインメニュー"].click()
        let outline = window.outlines["IDC_TREE_RES_outline"]
        XCTAssertTrue(outline.waitForExistence(timeout: 2), "メインメニュー のページ")
        outline.staticTexts["ファイル(F)"].click()
        window.buttons["IDC_BUTTON_DELETE"].click()
        let ok = app.buttons["OK"].firstMatch	// 下位項目ごと削除の確認（NSAlert）
        XCTAssertTrue(ok.waitForExistence(timeout: 3), "削除の確認")
        ok.click()
        XCTAssertFalse(outline.staticTexts["ファイル(F)"].exists, "削除")
        window.buttons["CommonSettingsOK"].click()
        XCTAssertFalse(window.waitForExistence(timeout: 1), "OK で閉じる")
        XCTAssertFalse(app.menuBars.menuBarItems["ファイル"].waitForExistence(timeout: 1), "菜单栏を作り直した")
        XCTAssertTrue(app.menuBars.menuBarItems["編集"].exists)
    }

    /// 共通設定 > カスタムメニュー：メニュー名を設定して OK → 開き直してもその名前。ツールバー：アイコン付きの一覧、区切を追加して OK
    func testCustomMenuAndToolbarPages() {
        key(",", .command)
        let window = app.windows["CommonSettings"]
        XCTAssertTrue(window.waitForExistence(timeout: 5), "共通設定窗口")
        window.staticTexts["CommonSettingsPage_カスタムメニュー"].click()
        let menuCombo = window.popUpButtons["IDC_COMBO_MENU"]
        XCTAssertTrue(menuCombo.waitForExistence(timeout: 2), "カスタムメニュー のページ")
        menuCombo.click()
        menuCombo.menuItems["メニュー1"].click()	// 第 62 步：ツール > カスタムメニューにも同じ名前があるので、コンボの中で探す
        let name = window.textFields["IDC_EDIT_MENUNAME"]
        // 日文・中文输入法打开时文字会变成未确定文字：输入的这段时间换成英文键盘
        let savedInputSource = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue()
        if let ascii = TISCopyCurrentASCIICapableKeyboardInputSource()?.takeRetainedValue() {
            TISSelectInputSource(ascii)
        }
        defer { if let savedInputSource { TISSelectInputSource(savedInputSource) } }
        name.click()
        name.typeKey("a", modifierFlags: .command)
        name.typeText("UITest")
        window.buttons["IDC_BUTTON_MENUNAME"].click()
        XCTAssertEqual(menuCombo.value as? String, "UITest", "メニュー名")

        window.staticTexts["CommonSettingsPage_ツールバー"].click()
        let toolbar = window.tables["IDC_LIST_RES_table"]
        XCTAssertTrue(toolbar.waitForExistence(timeout: 2), "ツールバー のページ")
        XCTAssertTrue(toolbar.images.firstMatch.exists, "アイコン")
        let count = toolbar.tableRows.count
        window.buttons["IDC_BUTTON_INSERTSEPARATOR"].click()
        XCTAssertEqual(toolbar.tableRows.count, count + 1, "区切")
        window.buttons["CommonSettingsOK"].click()
        XCTAssertFalse(window.waitForExistence(timeout: 1), "OK で閉じる")

        key(",", .command)
        XCTAssertTrue(window.waitForExistence(timeout: 5))
        XCTAssertEqual(window.tables["IDC_LIST_RES_table"].tableRows.count, count + 1, "上次的页（ツールバー）、OK した値")
        window.staticTexts["CommonSettingsPage_カスタムメニュー"].click()
        menuCombo.click()
        XCTAssertTrue(app.menuItems["UITest"].exists, "OK したメニュー名")
        app.typeKey(.escape, modifierFlags: [])
        window.buttons["CommonSettingsCancel"].click()
    }

    // MARK: - 第 35 步：导入 Windows 版的设置

    /// 設定 >「Windows 版の設定をインポート…」→ 确认 →（窗口关闭）→ 重新启动后，导入的按键分配生效。
    /// 导入的 ini 是 F8 换成「すべて選択」的设置（默认的 F8 是コピー）。
    /// 文件对话框换成测试用的文件（-SakuraUITestingImportFile），重新启动由测试这边做
    func testImportWindowsSettings() {
        app.terminate()
        let home = "import-\(UUID().uuidString)"
        let base = ["-SakuraUITesting", "YES", "-ApplePersistenceIgnoreState", "YES", "-AppleLanguages", "(ja)", "-SakuraUITestingHome", home]

        // 1 回目：导入前 F8 是コピー（不改变文字）
        let first = XCUIApplication()
        first.launchArguments = base + ["-SakuraUITestingImportFile", "windows-sakura.ini"]
        first.launch()
        let firstEditor = first.textViews["editor"]
        XCTAssertTrue(firstEditor.waitForExistence(timeout: 10))
        firstEditor.click()
        firstEditor.typeKey(XCUIKeyboardKey.F8.rawValue, modifierFlags: [])
        firstEditor.typeText("X")
        XCTAssertEqual(firstEditor.value as? String, "X", "导入前 F8 不是すべて選択")
        firstEditor.typeKey("z", modifierFlags: .command)		// 撤销，窗口关闭时不问保存

        let settings = first.menuBars.menuBarItems["設定"]
        settings.click()
        let item = settings.menuItems["Windows 版の設定をインポート…"]
        XCTAssertTrue(item.waitForExistence(timeout: 3), "「設定」>「Windows 版の設定をインポート…」")
        XCTAssertTrue(item.isEnabled)
        item.click()
        let ok = first.buttons["インポートして再起動"].firstMatch	// NSAlert 的按钮在可访问性树里有两个（对话框和窗口）
        XCTAssertTrue(ok.waitForExistence(timeout: 5), "导入前的确认")
        ok.click()
        XCTAssertTrue(first.wait(for: .notRunning, timeout: 10), "窗口关闭、导入以后结束（重新启动）")

        // 2 回目：导入的设置生效：F8 是すべて選択
        app = XCUIApplication()
        app.launchArguments = base
        app.launch()
        XCTAssertTrue(editor.waitForExistence(timeout: 10))
        editor.click()
        editor.typeText("abc")
        key(XCUIKeyboardKey.F8.rawValue)
        editor.typeText("X")
        XCTAssertEqual(text, "X", "导入后 F8 是すべて選択（Windows 版的设置）")
    }

    // MARK: - 共通設定の「すべて初期設定に戻す…」（Mac 版独有）

    /// 共通設定窗口左下的「すべて初期設定に戻す…」→ 确认 →（窗口关闭）→ 重新启动后，改过的设置回到默认。
    /// 改的设置：共通設定『全般』的「フリーカーソル」（默认不选）；
    /// 全部的值恢复默认由核心库的测试（test-mac-reset.cpp）逐字节确认。重新启动由测试这边做
    func testResetAllSettings() {
        let home = "reset-\(UUID().uuidString)"

        /// 共通設定『全般』打开，返回窗口和「フリーカーソル」
        func openGeneral() -> (window: XCUIElement, freeCaret: XCUIElement) {
            XCTAssertTrue(editor.waitForExistence(timeout: 10))
            editor.click()
            key(",", .command)
            let window = app.windows["CommonSettings"]
            XCTAssertTrue(window.waitForExistence(timeout: 5), "共通設定窗口")
            window.staticTexts["CommonSettingsPage_全般"].click()
            let freeCaret = window.checkBoxes["IDC_CHECK_FREECARET"]
            XCTAssertTrue(freeCaret.waitForExistence(timeout: 2))
            return (window, freeCaret)
        }

        // 1 回目：「フリーカーソル」を選んで OK、⌘Q（sakura.ini に書く）
        relaunch(base(home))
        var (window, freeCaret) = openGeneral()
        XCTAssertEqual(freeCaret.value as? Int, 0, "默认不选")
        freeCaret.click()
        window.buttons["CommonSettingsOK"].click()
        XCTAssertFalse(window.waitForExistence(timeout: 1), "OK で閉じる")

        // 2 回目：改过的设置留着。按钮在左下，キャンセル 时什么也不变
        relaunch(base(home))
        (window, freeCaret) = openGeneral()
        XCTAssertEqual(freeCaret.value as? Int, 1, "改过的设置重新启动后留着")
        let reset = window.buttons["CommonSettingsResetAll"]
        XCTAssertTrue(reset.exists, "「すべて初期設定に戻す…」")
        XCTAssertTrue([reset.title, reset.label].contains("すべて初期設定に戻す…"), "\(reset.title)／\(reset.label)")
        XCTAssertLessThan(reset.frame.maxX, window.buttons["CommonSettingsCancel"].frame.minX - 100, "离 キャンセル・OK 远")
        XCTAssertGreaterThan(reset.frame.minX, window.buttons["CommonSettingsHelp"].frame.maxX, "「?」的右边")
        keepScreenshot(window, "reset-01-button-ja")
        reset.click()
        let confirm = app.buttons["初期設定に戻して再起動"].firstMatch	// NSAlert 的按钮在可访问性树里有两个（对话框和窗口）
        XCTAssertTrue(confirm.waitForExistence(timeout: 5), "恢复前的确认")
        XCTAssertTrue(app.staticTexts["すべての設定を初期設定に戻しますか?"].firstMatch.exists)
        keepScreenshot(app.dialogs.firstMatch.exists ? app.dialogs.firstMatch : app.windows.firstMatch, "reset-02-confirm-ja")
        app.typeKey(XCUIKeyboardKey.escape.rawValue, modifierFlags: [])	// キャンセル
        sleep(1)
        XCTAssertFalse(confirm.exists, "キャンセル で閉じる")
        XCTAssertTrue(window.exists, "キャンセル：设置窗口留着")
        XCTAssertEqual(freeCaret.value as? Int, 1)
        XCTAssertTrue(editor.exists, "キャンセル：编辑窗口留着")

        // Return 不会执行（要点按钮）；确认后窗口关闭、结束（重新启动）
        reset.click()
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        app.typeKey(XCUIKeyboardKey.return.rawValue, modifierFlags: [])
        sleep(1)
        XCTAssertTrue(confirm.exists, "Return 不执行")
        XCTAssertEqual(app.state, .runningForeground)
        confirm.click()
        XCTAssertTrue(app.wait(for: .notRunning, timeout: 10), "窗口关闭、恢复以后结束（重新启动）")

        // 3 回目：默认的设置
        app = XCUIApplication()
        app.launchArguments = base(home)
        app.launch()
        (window, freeCaret) = openGeneral()
        XCTAssertEqual(freeCaret.value as? Int, 0, "恢复后「フリーカーソル」是默认（不选）")
        window.buttons["CommonSettingsCancel"].click()

        // 英文・简体中文的按钮和确认（截图由 Claude 查看：文字不截断、不重叠）
        for (language, title, confirmTitle) in [("en", "Restore All Defaults…", "Restore Defaults and Restart"),
                                                ("zh-Hans", "全部恢复默认…", "恢复默认并重新启动")] {
            relaunch(["-SakuraUITesting", "YES", "-ApplePersistenceIgnoreState", "YES", "-AppleLanguages", "(\(language))"])
            XCTAssertTrue(editor.waitForExistence(timeout: 10))
            editor.click()
            key(",", .command)
            let window = app.windows["CommonSettings"]
            XCTAssertTrue(window.waitForExistence(timeout: 5), language)
            let reset = window.buttons["CommonSettingsResetAll"]
            XCTAssertTrue([reset.title, reset.label].contains(title), "\(reset.title)／\(reset.label)")
            keepScreenshot(window, "reset-03-button-\(language)")
            reset.click()
            let confirm = app.buttons[confirmTitle].firstMatch
            XCTAssertTrue(confirm.waitForExistence(timeout: 5), language)
            keepScreenshot(app.dialogs.firstMatch.exists ? app.dialogs.firstMatch : app.windows.firstMatch, "reset-04-confirm-\(language)")
            app.typeKey(XCUIKeyboardKey.escape.rawValue, modifierFlags: [])
            sleep(1)
            XCTAssertFalse(confirm.exists, language)
            window.buttons["CommonSettingsCancel"].click()
        }
    }

    // MARK: - 第 31 步：重启后从「最近使ったファイル」打开

    /// 完成标志：重启 App 后最近文件仍能直接打开，光标回到上次的位置。
    /// 两次启动用同一个设置文件夹（-SakuraUITestingHome），结束时写出 sakura.ini
    func testReopenFromRecentFilesAfterRestart() {
        app.terminate()
        let home = "restart-\(UUID().uuidString)"
        let name = "recent-sample.txt"
        let base = ["-SakuraUITesting", "YES", "-ApplePersistenceIgnoreState", "YES", "-AppleLanguages", "(ja)", "-SakuraUITestingHome", home]
        let byTitle = NSPredicate(format: "title CONTAINS %@", name)

        // 1 回目：测试用的文件打开，光标移到第 3 行，Cmd+Q 结束
        let first = XCUIApplication()
        first.launchArguments = base + ["-SakuraUITestingOpenFile", name]
        first.launch()
        let firstWindow = first.windows.matching(byTitle).firstMatch
        XCTAssertTrue(firstWindow.waitForExistence(timeout: 10), "测试用的文件打开了")
        XCTAssertEqual(firstWindow.textViews["editor"].value as? String, "line1\nline2\nline3\nline4\n")
        first.typeKey(XCUIKeyboardKey.downArrow.rawValue, modifierFlags: [])
        first.typeKey(XCUIKeyboardKey.downArrow.rawValue, modifierFlags: [])
        first.typeKey("q", modifierFlags: .command)
        XCTAssertTrue(first.wait(for: .notRunning, timeout: 10), "Cmd+Q 结束了")

        // 2 回目：ファイル > 最近使ったファイル 里有这个文件，选它打开
        app = XCUIApplication()
        app.launchArguments = base
        app.launch()
        XCTAssertTrue(editor.waitForExistence(timeout: 10), "无题窗口")
        let fileMenu = app.menuBars.menuBarItems["ファイル"]
        fileMenu.click()
        let recent = fileMenu.menuItems["最近使ったファイル"]
        XCTAssertTrue(recent.waitForExistence(timeout: 3), "「ファイル」>「最近使ったファイル」")
        recent.hover()
        let item = recent.menuItems.matching(byTitle).firstMatch
        XCTAssertTrue(item.waitForExistence(timeout: 3), "历史里有上次的文件")
        XCTAssertTrue(fileMenu.menuItems["最近使ったフォルダー"].exists, "「ファイル」>「最近使ったフォルダー」")
        item.click()

        let window = app.windows.matching(byTitle).firstMatch
        // 子菜单的项目的点击が菜单の閉じる動きと重なって効かないことがある（XCUITest）：もう一度菜单から選ぶ
        if !window.waitForExistence(timeout: 5) {
            app.typeKey(XCUIKeyboardKey.escape.rawValue, modifierFlags: [])
            fileMenu.click()
            recent.hover()
            XCTAssertTrue(item.waitForExistence(timeout: 3))
            item.click()
        }
        XCTAssertTrue(window.waitForExistence(timeout: 10), "从历史打开了")
        // 光标在上次的位置（第 3 行的开头）：输入的字在 line3 前面
        app.typeText("X")
        XCTAssertEqual(window.textViews["editor"].value as? String, "line1\nline2\nXline3\nline4\n")
    }

    // MARK: - 第 31 步：沙盒外的文件，重启后从「最近使ったファイル」打开（只在自己的 Mac 上）

    /// 沙盒外的文件用「開く」对话框选了打开，退出再启动后从「最近使ったファイル」还能打开（安全书签有效）。
    ///
    /// 只在 macos/tools/run-tests.sh 里运行：要操作系统的文件对话框，GitHub 的机器上不稳定。
    /// 为界面测试编译的 App 被 Xcode 加了「整个磁盘可以读」的沙盒例外，测不出限制，
    /// 所以用 run-tests.sh 去掉例外重新签名的那一份（SAKURA_SANDBOX_APP 是它的位置）。
    /// 文件放在测试程序的容器里（测试程序也在沙盒里，写不了别处；不放「文稿」：会弹出权限确认）
    func testSandboxedFileReopensFromRecentFilesAfterRestart() throws {
        guard let appPath = ProcessInfo.processInfo.environment["SAKURA_SANDBOX_APP"] else {
            throw XCTSkip("只在 macos/tools/run-tests.sh 里运行")
        }
        app.terminate()
        let appURL = URL(fileURLWithPath: appPath)

        // 沙盒外的文件（App 的容器以外）。测试程序本身也在沙盒里，文件放在测试程序的容器里
        // （~/Library/Containers/…uitests.xctrunner/Data/SakuraMacUITest）：对 App 来说是别的 App 的地方，同样不能直接读。
        // 以前失败时留下的文件先删掉
        let dir = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("SakuraMacUITest")
        try? FileManager.default.removeItem(at: dir)
        let name = "sandbox-\(UUID().uuidString.prefix(8)).txt"
        let file = dir.appendingPathComponent(name)
        let content = "outside\nsandbox\n"
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try content.write(to: file, atomically: true, encoding: .utf8)
        } catch {
            throw XCTSkip("测试程序写不了 \(dir.path)：\(error)")
        }
        defer { try? FileManager.default.removeItem(at: file) }

        let home = "sandbox-\(UUID().uuidString)"
        let base = ["-SakuraUITesting", "YES", "-ApplePersistenceIgnoreState", "YES", "-AppleLanguages", "(ja)", "-SakuraUITestingHome", home]
        let byTitle = NSPredicate(format: "title CONTAINS %@", name)

        // 1. App 在沙盒里：不经过对话框直接打开，应该被拒绝
        let check = XCUIApplication(url: appURL)
        check.launchArguments = base + ["-SakuraUITestingOpenPath", file.path]
        check.launch()
        let opened = check.windows.matching(byTitle).firstMatch.waitForExistence(timeout: 5)
        XCTAssertFalse(opened, "App 没有在沙盒里运行：不经过对话框也打开了沙盒外的文件（这个测试就没有意义了）")
        check.terminate()
        if opened { return }

        // 2. 用「開く」对话框选这个文件打开（Cmd+Shift+G 输入路径）
        let first = XCUIApplication(url: appURL)
        first.launchArguments = base
        first.launch()
        XCTAssertTrue(first.textViews["editor"].waitForExistence(timeout: 10), "无题窗口")
        first.typeKey("o", modifierFlags: .command)
        let panel = openPanel(of: first)
        // 对话框的输入框不像编辑区那样限制成英文输入：日文、中文输入法打开时路径会变成未确定文字。
        // 输入路径的这段时间换成英文键盘，之后换回原来的
        let savedInputSource = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue()
        if let ascii = TISCopyCurrentASCIICapableKeyboardInputSource()?.takeRetainedValue() {
            TISSelectInputSource(ascii)
        }
        defer { if let savedInputSource { TISSelectInputSource(savedInputSource) } }
        panel.typeKey("g", modifierFlags: [.command, .shift])
        sleep(1)
        panel.typeText(file.path + "\n")
        sleep(1)
        // 文件选中后按「開く」（Return 键有时不起作用：按钮直接点）
        let openButton = first.buttons.matching(NSPredicate(format: "title IN %@ OR label IN %@", ["開く", "Open"], ["開く", "Open"])).firstMatch
        if openButton.waitForExistence(timeout: 5) {
            openButton.click()
        } else {
            panel.typeKey(XCUIKeyboardKey.return.rawValue, modifierFlags: [])
        }
        let firstWindow = first.windows.matching(byTitle).firstMatch
        XCTAssertTrue(firstWindow.waitForExistence(timeout: 10), "从对话框打开了沙盒外的文件")
        XCTAssertEqual(firstWindow.textViews["editor"].value as? String, content)
        first.typeKey("q", modifierFlags: .command)
        XCTAssertTrue(first.wait(for: .notRunning, timeout: 10), "Cmd+Q 结束了")

        // 3. 重启后从「最近使ったファイル」打开：用书签取回权限，能读
        app = XCUIApplication(url: appURL)
        app.launchArguments = base
        app.launch()
        XCTAssertTrue(editor.waitForExistence(timeout: 10), "无题窗口")
        let fileMenu = app.menuBars.menuBarItems["ファイル"]
        fileMenu.click()
        let recent = fileMenu.menuItems["最近使ったファイル"]
        XCTAssertTrue(recent.waitForExistence(timeout: 3))
        recent.hover()
        let item = recent.menuItems.matching(byTitle).firstMatch
        XCTAssertTrue(item.waitForExistence(timeout: 3), "历史里有这个文件")
        item.click()
        let window = app.windows.matching(byTitle).firstMatch
        // 子菜单刚弹出时点下去，偶尔只把子菜单关掉（2026-12-24、12-27 的全部测试各一次）。「ファイル」菜单还开着就是没有点到，再点一次
        if !window.waitForExistence(timeout: 3) && fileMenu.isSelected {
            recent.hover()
            XCTAssertTrue(item.waitForExistence(timeout: 3), "历史里有这个文件（第 2 次）")
            item.click()
        }
        XCTAssertTrue(window.waitForExistence(timeout: 10), "重启后从历史打开了沙盒外的文件")
        XCTAssertEqual(window.textViews["editor"].value as? String, content)
    }

    // MARK: - 1.0.1：打开・保存的文件不带隔离标记（只在自己的 Mac 上）

    /// 文件的隔离标记（com.apple.quarantine 的值。没有时 nil）
    private func quarantine(of url: URL) -> String? {
        let size = getxattr(url.path, "com.apple.quarantine", nil, 0, 0, XATTR_NOFOLLOW)
        guard size >= 0 else { return nil }
        var buffer = [UInt8](repeating: 0, count: size)
        let read = getxattr(url.path, "com.apple.quarantine", &buffer, size, 0, XATTR_NOFOLLOW)
        guard read >= 0 else { return nil }
        return String(decoding: buffer.prefix(read), as: UTF8.self)
    }

    /// 沙盒里的 App 打开、上書き保存、名前を付けて保存 的文件都不带隔离标记（com.apple.quarantine）。
    ///
    /// 没有 com.apple.security.files.user-selected.executable 权限时，沙盒给 App 打开（建可读写的安全书签时）・保存的
    /// 每个文件贴上「0082;…;Sakura Note;」，带着单个文件的「打开方式」绑定的文件之后在 Finder 双击被系统拦住
    /// （2026-12-18 shin 的 Mac，1.0.0。macos/docs/phase6-quarantine.md）。
    /// 只看文件的属性，不从 Finder 打开（不会弹出系统的提示框）。只在 macos/tools/run-tests.sh 里运行（理由同上一个测试）
    func testSandboxedOpenAndSaveLeaveNoQuarantine() throws {
        guard let appPath = ProcessInfo.processInfo.environment["SAKURA_SANDBOX_APP"] else {
            throw XCTSkip("只在 macos/tools/run-tests.sh 里运行")
        }
        app.terminate()
        let appURL = URL(fileURLWithPath: appPath)
        let dir = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("SakuraMacUITestQuarantine")
        try? FileManager.default.removeItem(at: dir)
        let id = UUID().uuidString.prefix(8)
        let name = "quarantine-\(id).txt"
        let savedAsName = "quarantine-\(id)-saved.txt"
        let file = dir.appendingPathComponent(name)
        let savedAs = dir.appendingPathComponent(savedAsName)
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try "outside\n".write(to: file, atomically: true, encoding: .utf8)
        } catch {
            throw XCTSkip("测试程序写不了 \(dir.path)：\(error)")
        }
        // 收尾用 addTeardownBlock：这个类 continueAfterFailure = false，断言失败时 defer 不执行
        // （2026-12-18 去掉权限确认测试会失败时，留下了运行中的 App、测试文件夹、切到英文的输入法）
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        // 测试程序自己也在沙盒里：它写的文件已经带着测试程序的标记（0086;…;SakuraMacUITests-Runner;），
        // 所以原文件只能确认值没有变；App 有没有贴由新建的另存文件确认（去掉权限时那里是 0082;…;Sakura Note;，测试失败）
        let before = quarantine(of: file)

        let target = XCUIApplication(url: appURL)
        target.launchArguments = ["-SakuraUITesting", "YES", "-ApplePersistenceIgnoreState", "YES", "-AppleLanguages", "(ja)",
                                  "-SakuraUITestingHome", "quarantine-\(UUID().uuidString)"]
        addTeardownBlock { if target.state != .notRunning { target.terminate() } }
        target.launch()
        XCTAssertTrue(target.textViews["editor"].waitForExistence(timeout: 10), "无题窗口")
        let savedInputSource = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue()
        if let ascii = TISCopyCurrentASCIICapableKeyboardInputSource()?.takeRetainedValue() {
            TISSelectInputSource(ascii)
        }
        // 界面测试开始时系统已经把输入法换成英文，这里存下的多半已是英文；用户原来的输入法由 run-tests.sh 在最后切回
        addTeardownBlock { if let savedInputSource { TISSelectInputSource(savedInputSource) } }

        // 1. 用「開く」对话框打开（这时 App 给文件建可读写的安全书签、登记到系统的最近使用的项目）
        // 沙盒版的「開く」对话框在辅助功能里是窗口（标识符 open-panel），不是 Dialog・Sheet：openPanel(of:) 要找满 20 轮。
        // 按钮在对话框里找（OKButton）：在整个 App 里按标题找，会取到 Touch Bar 上同名的按钮而失败（2026-12-18 shin 的 Mac）
        target.typeKey("o", modifierFlags: .command)
        let panel = target.windows["open-panel"]
        XCTAssertTrue(panel.waitForExistence(timeout: 10), "「開く」对话框")
        panel.typeKey("g", modifierFlags: [.command, .shift])
        sleep(1)
        panel.typeText(file.path + "\n")
        sleep(1)
        let openButton = panel.buttons["OKButton"]
        if openButton.waitForExistence(timeout: 5) {
            openButton.click()
        } else {
            panel.typeKey(XCUIKeyboardKey.return.rawValue, modifierFlags: [])
        }
        let window = target.windows.matching(NSPredicate(format: "title CONTAINS %@", name)).firstMatch
        XCTAssertTrue(window.waitForExistence(timeout: 10), "从对话框打开了文件")
        sleep(5)	// 系统的最近使用的项目在别的队列上登记
        XCTAssertEqual(quarantine(of: file), before, "只是打开，文件就被贴上了隔离标记")

        // 2. 上書き保存
        window.textViews["editor"].typeText("x")
        target.typeKey("s", modifierFlags: .command)
        XCTAssertTrue(waitFor(timeout: 10) { (try? String(contentsOf: file, encoding: .utf8))?.hasPrefix("x") ?? false }, "上書き保存した")
        XCTAssertEqual(quarantine(of: file), before, "上書き保存で文件被贴上了隔离标记")

        // 3. 名前を付けて保存（App 新建的文件：测试程序没有碰过，一定不带标记）
        clickMenu(target, ["ファイル", "名前を付けて保存..."])
        let savePanel = openPanel(of: target)
        let named = savePanel.textFields["saveAsNameTextField"]
        let nameField = named.waitForExistence(timeout: 5) ? named : savePanel.textFields.firstMatch
        XCTAssertTrue(nameField.waitForExistence(timeout: 5), "保存对话框的名字栏")
        nameField.click()
        nameField.typeKey("a", modifierFlags: .command)
        nameField.typeText(savedAsName + "\n")
        XCTAssertTrue(waitFor(timeout: 10) { FileManager.default.fileExists(atPath: savedAs.path) },
                      "另存到了原文件的文件夹：\((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? [])")
        sleep(5)
        XCTAssertNil(quarantine(of: savedAs), "名前を付けて保存 的文件被贴上了隔离标记")
        XCTAssertEqual(quarantine(of: file), before)

        target.typeKey("q", modifierFlags: .command)
        XCTAssertTrue(target.wait(for: .notRunning, timeout: 10), "Cmd+Q 结束了")
        XCTAssertNil(quarantine(of: savedAs), "退出后另存的文件带着隔离标记")
        XCTAssertEqual(quarantine(of: file), before, "退出后原文件的隔离标记变了")
    }

    /// 第 42 步：沙盒の外のルールファイル（タイプ別設定の「参照」で選ぶ）は、再起動後もアウトライン解析で読める（設定ファイルの書签）
    func testSandboxedRuleFileAfterRestart() throws {
        guard let appPath = ProcessInfo.processInfo.environment["SAKURA_SANDBOX_APP"] else {
            throw XCTSkip("只在 macos/tools/run-tests.sh 里运行")
        }
        app.terminate()
        let appURL = URL(fileURLWithPath: appPath)
        let dir = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("SakuraMacUITest")
        try? FileManager.default.removeItem(at: dir)
        let rule = dir.appendingPathComponent("rule-\(UUID().uuidString.prefix(8)).rul")
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try (Data([0xEF, 0xBB, 0xBF]) + ";Title=RULE\n# /// h\n".data(using: .utf8)!).write(to: rule)
        } catch {
            throw XCTSkip("测试程序写不了 \(dir.path)：\(error)")
        }
        defer { try? FileManager.default.removeItem(at: rule) }
        let base = ["-SakuraUITesting", "YES", "-ApplePersistenceIgnoreState", "YES", "-AppleLanguages", "(ja)", "-SakuraUITestingHome", "rule-\(UUID().uuidString)"]

        // 1. タイプ別設定（基本）> スクリーン：ルールファイル を選ぶ（参照 → 「開く」対話框で路径を入力）
        let first = XCUIApplication(url: appURL)
        first.launchArguments = base
        first.launch()
        XCTAssertTrue(first.textViews["editor"].waitForExistence(timeout: 10))
        let settings = first.menuBars.menuBarItems["設定"]
        settings.click()
        settings.menuItems.matching(NSPredicate(format: "title BEGINSWITH 'タイプ別設定' AND NOT (title CONTAINS '一覧')")).firstMatch.click()
        let window = first.windows["TypeSettings"]
        XCTAssertTrue(window.waitForExistence(timeout: 5))
        window.staticTexts["TypeSettingsPage_スクリーン"].click()
        window.radioButtons["IDC_RADIO_OUTLINERULEFILE"].click()
        window.buttons["IDC_BUTTON_RULEFILE_REF"].click()
        let panel = openPanel(of: first)
        let savedInputSource = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue()
        // 「ABC」（なければ英字の入力ができるもの）。中文の拼音も ASCII を入力できる扱いなので、ID で選ぶ
        let abcFilter = [kTISPropertyInputSourceID as String: "com.apple.keylayout.ABC"] as CFDictionary
        let abc = (TISCreateInputSourceList(abcFilter, false)?.takeRetainedValue() as? [TISInputSource])?.first
        if let ascii = abc ?? TISCopyCurrentASCIICapableKeyboardInputSource()?.takeRetainedValue() { TISSelectInputSource(ascii) }
        defer { if let savedInputSource { TISSelectInputSource(savedInputSource) } }
        panel.typeKey("g", modifierFlags: [.command, .shift])
        sleep(1)
        panel.typeText(rule.path + "\n")
        sleep(1)
        let openButton = first.buttons.matching(NSPredicate(format: "title IN %@ OR label IN %@", ["開く", "Open"], ["開く", "Open"])).firstMatch
        if openButton.waitForExistence(timeout: 5) { openButton.click() } else { panel.typeKey(XCUIKeyboardKey.return.rawValue, modifierFlags: []) }
        XCTAssertTrue(waitFor { (window.textFields["IDC_EDIT_OUTLINERULEFILE"].value as? String) == rule.path }, "ルールファイルの路径")
        window.buttons["TypeSettingsOK"].click()
        first.typeKey("q", modifierFlags: .command)
        XCTAssertTrue(first.wait(for: .notRunning, timeout: 10))

        // 2. 再起動して、無題（基本）でアウトライン解析：ルールファイルが読めている
        app = XCUIApplication(url: appURL)
        app.launchArguments = base
        app.launch()
        XCTAssertTrue(editor.waitForExistence(timeout: 10))
        editor.click()
        editor.typeText("# one\n# two\n")
        let menu = app.menuBars.menuBarItems["検索"]
        menu.click()
        menu.menuItems["アウトライン解析..."].click()
        let outline = app.dialogs["RULE"]
        XCTAssertTrue(outline.waitForExistence(timeout: 5), "ルールファイルの Title")
        XCTAssertTrue(outline.outlines["IDC_TREE_FL_outline"].staticTexts["# one"].exists)
        XCTAssertTrue(outline.outlines["IDC_TREE_FL_outline"].staticTexts["# two"].exists)
    }

    // MARK: - 第 33 步：语法高亮

    /// 实际的 App 画出语法颜色：无题文档（「基本」）里的 URL 用蓝色、带下划线显示（原版的默认设置）。
    /// 辅助功能读不到颜色，所以截取编辑区的画面数蓝色的像素
    func testSyntaxColorDrawsUrl() {
        // 行号和カーソル行アンダーライン也是蓝色。每加一行，多一个蓝色的行号（EOF 的空行没有行号），
        // 所以比较「加一行普通文字」和「加一行 URL」各自增加的蓝色像素
        editor.typeText("plain text here\n")
        let start = bluePixels(editor.screenshot().image)
        editor.typeText("plain text more\n")
        let plain = bluePixels(editor.screenshot().image)
        editor.typeText("http://example.com/\n")
        let url = bluePixels(editor.screenshot().image)
        let plainAdded = plain - start, urlAdded = url - plain
        XCTAssertGreaterThan(urlAdded, plainAdded + 100,
                             "URL 用蓝色显示（普通文字的行增加 \(plainAdded)，URL 的行增加 \(urlAdded)）")
    }

    /// 画面里接近纯蓝（0x0000FF）的像素数。截图的颜色空间可能与 sRGB 稍有不同，范围放宽
    private func bluePixels(_ image: NSImage) -> Int {
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: cg.width, height: cg.height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return 0 }
        context.draw(cg, in: CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
        guard let data = context.data else { return 0 }
        let bytes = data.assumingMemoryBound(to: UInt8.self)
        var count = 0
        for y in 0..<cg.height {
            for x in 0..<cg.width {
                let o = y * context.bytesPerRow + x * 4
                if bytes[o] < 90 && bytes[o + 1] < 90 && bytes[o + 2] > 180 { count += 1 }
            }
        }
        return count
    }

    // MARK: - 第 42 步：アウトライン解析

    /// 検索 > アウトライン解析：ツリーに見出し、ダブルクリックでジャンプ、「自動的に閉じる」で閉じて編集画面に戻る
    func testOutlineWindow() {
        editor.typeText("(1) one\n(A) sub\n(2) two\nend")	// 編集画面は英字の入力だけ（UITesting.swift）
        key(XCUIKeyboardKey.upArrow.rawValue, .command)	// 文档的开头
        let menu = app.menuBars.menuBarItems["検索"]
        menu.click()
        menu.menuItems["アウトライン解析..."].click()
        let panel = app.dialogs["テキスト トピックツリー"]
        XCTAssertTrue(panel.waitForExistence(timeout: 5), "アウトライン解析が開いた")
        let tree = panel.outlines["IDC_TREE_FL_outline"]
        XCTAssertTrue(tree.exists)
        XCTAssertTrue(tree.staticTexts["(1) one"].exists)
        XCTAssertTrue(tree.staticTexts["(2) two"].exists)
        XCTAssertTrue(panel.popUpButtons["IDC_COMBO_nSortType"].exists, "順序")
        for title in ["コピー(C)", "ジャンプ(J)", "キャンセル(X)"] {
            XCTAssertTrue(panel.buttons[title].exists, title)
        }
        panel.checkBoxes["自動的に閉じる(D)"].click()
        tree.staticTexts["(2) two"].doubleClick()
        let closed = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: panel)
        wait(for: [closed], timeout: 5)	// 自動的に閉じる
        app.typeText("X")
        XCTAssertEqual(normalizedText, "(1) one\n(A) sub\nX(2) two\nend", "3 行目の先頭へジャンプした")
    }

    /// ▼ >「左ドッキング」：編集窓口の左に入る。項目のクリックでジャンプ、キャプションの × で閉じる
    func testOutlineDocking() {
        editor.typeText("(1) one\n(A) sub\n(2) two\nend")
        key(XCUIKeyboardKey.upArrow.rawValue, .command)
        let menu = app.menuBars.menuBarItems["検索"]
        menu.click()
        menu.menuItems["アウトライン解析..."].click()
        let panel = app.dialogs["テキスト トピックツリー"]
        XCTAssertTrue(panel.waitForExistence(timeout: 5))
        panel.buttons["IDC_BUTTON_MENU"].click()
        app.menuItems["左ドッキング(L)"].click()
        let title = app.staticTexts["outlineDockTitle"]
        XCTAssertTrue(title.waitForExistence(timeout: 5), "ドッキングした")
        XCTAssertEqual(title.value as? String, "テキスト トピックツリー")
        XCTAssertFalse(panel.exists, "フローティングの窓口は閉じた")
        let tree = app.outlines["IDC_TREE_FL_outline"]
        tree.staticTexts["(2) two"].click()	// ドッキングはシングルクリックでジャンプ
        tree.staticTexts["(2) two"].doubleClick()	// ダブルクリックで編集画面へ
        app.typeText("X")
        XCTAssertEqual(normalizedText, "(1) one\n(A) sub\nX(2) two\nend")
        app.buttons["outlineDockClose"].click()
        XCTAssertFalse(title.exists, "閉じた")
    }

    /// キャプション・タイトルバーのドラッグでドッキング配置を変える（原版 Track）：右端へ → 右ドッキング、真ん中へ → フローティング、
    /// フローティングのタイトルバーを左端へ → 左ドッキング
    func testOutlineDockingByDrag() {
        editor.typeText("(1) one\n(2) two\n")
        let menu = app.menuBars.menuBarItems["検索"]
        menu.click()
        menu.menuItems["アウトライン解析..."].click()
        let panel = app.dialogs["テキスト トピックツリー"]
        XCTAssertTrue(panel.waitForExistence(timeout: 5))
        panel.buttons["IDC_BUTTON_MENU"].click()
        app.menuItems["左ドッキング(L)"].click()
        let window = app.windows.firstMatch
        let title = app.staticTexts["outlineDockTitle"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        XCTAssertLessThan(title.frame.midX, window.frame.midX, "左")
        // 右端へ
        title.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .click(forDuration: 0.3, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.99, dy: 0.5)))
        XCTAssertTrue(waitFor { title.exists && title.frame.midX > window.frame.midX }, "右にドッキング")
        // 真ん中へ：フローティング
        title.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .click(forDuration: 0.3, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.4)))
        XCTAssertTrue(panel.waitForExistence(timeout: 5), "フローティングになった")
        XCTAssertFalse(title.exists)
        // フローティングのタイトルバーを左端へ
        panel.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.02))
            .click(forDuration: 0.3, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.01, dy: 0.5)))
        XCTAssertTrue(waitFor { title.exists && title.frame.midX < window.frame.midX }, "左にドッキング")
        XCTAssertFalse(panel.exists)
    }

    // MARK: - 第 43 步：Grep・タグジャンプ

    /// Grep の見本のフォルダー（テストプログラムの容器の中。App から見ると沙盒の外）
    private func makeGrepFolder() throws -> URL {
        let dir = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("SakuraMacUITest/grep-\(UUID().uuidString.prefix(8))")
        do {
            try FileManager.default.createDirectory(at: dir.appendingPathComponent("sub"), withIntermediateDirectories: true)
            try "alpha HIT\nnone\n".write(to: dir.appendingPathComponent("a.txt"), atomically: true, encoding: .utf8)
            try "x\nHIT b\n".write(to: dir.appendingPathComponent("sub/b.txt"), atomically: true, encoding: .utf8)
        } catch {
            throw XCTSkip("测试程序写不了 \(dir.path)：\(error)")
        }
        return dir
    }

    /// 検索 > Grep… の対話框に入れて「検索」
    /// byReturn：「検索」を押す代わりに条件の欄で Return（原版 DEFPUSHBUTTON）
    private func grep(in app: XCUIApplication, key: String, folder: String, byReturn: Bool = false) {
        let menu = app.menuBars.menuBarItems["検索"]
        menu.click()
        menu.menuItems.matching(NSPredicate(format: "title BEGINSWITH 'Grep' AND NOT (title CONTAINS '置換')")).firstMatch.click()
        let dialog = app.dialogs["Grep"]
        XCTAssertTrue(dialog.waitForExistence(timeout: 5), "Grep の対話框")
        // 対話框が出てくる途中（位置が動いている間）に押すと欄の外を押すことがある：位置が止まるまで待つ
        var lastFrame = CGRect.null
        for _ in 0..<20 {
            let frame = dialog.comboBoxes["IDC_COMBO_TEXT"].frame
            if frame == lastFrame && !frame.isEmpty { break }
            lastFrame = frame
            usleep(250_000)
        }
        // 対話框の入力欄は英字の入力にする（编辑区以外は入力法の影響を受ける）
        let savedInputSource = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue()
        // 「ABC」（なければ英字の入力ができるもの）。中文の拼音も ASCII を入力できる扱いなので、ID で選ぶ
        let abcFilter = [kTISPropertyInputSourceID as String: "com.apple.keylayout.ABC"] as CFDictionary
        let abc = (TISCreateInputSourceList(abcFilter, false)?.takeRetainedValue() as? [TISInputSource])?.first
        if let ascii = abc ?? TISCopyCurrentASCIICapableKeyboardInputSource()?.takeRetainedValue() { TISSelectInputSource(ascii) }
        defer { if let savedInputSource { TISSelectInputSource(savedInputSource) } }
        usleep(300_000)	// 入力法の切り替えが効くまで（最初の欄の文字が中文の入力法に入って空になることがあった）
        for (id, value) in [("IDC_COMBO_TEXT", key), ("IDC_COMBO_FILE", "*.txt"), ("IDC_COMBO_FOLDER", folder)] {
            let box = dialog.comboBoxes[id]
            for _ in 0..<3 where (box.value as? String) != value {
                box.click()
                box.typeKey("a", modifierFlags: .command)
                box.typeText(value)
            }
            XCTAssertEqual(box.value as? String, value, id)
        }
        let sub = dialog.checkBoxes["IDC_CHK_SUBFOLDER"]
        if (sub.value as? Int) != 1 { sub.click() }
        if byReturn {
            dialog.comboBoxes["IDC_COMBO_TEXT"].click()
            app.typeKey(XCUIKeyboardKey.return.rawValue, modifierFlags: [])
        } else {
            dialog.buttons["IDOK"].click()
        }
    }

    /// 第 4 次全面重测：キーワードを指定してタグジャンプ。キーワードを入力すると一覧が更新され（以前は更新されなかった）、
    /// キーワードの欄で Return を押すと「ジャンプ」（原版 DEFPUSHBUTTON）。1 回だけ開く
    func testKeywordTagJumpTypingAndReturn() throws {
        let dir = try makeGrepFolder()
        defer { try? FileManager.default.removeItem(at: dir) }
        try "!_TAG_FILE_SORTED\t1\t/sorted/\nTagTarget\tarea.txt\t3;\"\tf\nalpha\tarea.txt\t2;\"\tf\n".write(to: dir.appendingPathComponent("tags"), atomically: true, encoding: .utf8)
        try "one\ntwo\nthree\n".write(to: dir.appendingPathComponent("area.txt"), atomically: true, encoding: .utf8)
        // testDirectTagJump と同じく Grep の結果から a.txt を開き、ダイレクトタグジャンプで tags のフォルダーを読めるようにする
        grep(in: app, key: "alpha", folder: dir.path)
        XCTAssertTrue(waitFor(timeout: 10) { self.text.contains("\(dir.path)/a.txt(1,1)") }, "Grep の結果：\(text)")
        let lines = normalizedText.components(separatedBy: "\n")
        let target = try XCTUnwrap(lines.firstIndex { $0.hasPrefix("\(dir.path)/a.txt") })
        key(XCUIKeyboardKey.upArrow.rawValue, .command)
        for _ in 0..<target { key(XCUIKeyboardKey.downArrow.rawValue) }
        key(XCUIKeyboardKey.return.rawValue)
        let source = documentWindow(app, "a.txt")
        XCTAssertTrue(source.waitForExistence(timeout: 10), "a.txt")
        let search = app.menuBars.menuBarItems["検索"]
        search.click()
        search.menuItems["ダイレクトタグジャンプ"].click()
        let area = documentWindow(app, "area.txt")
        XCTAssertTrue(area.waitForExistence(timeout: 10), "ダイレクトタグジャンプ")
        app.typeKey("w", modifierFlags: .command)
        XCTAssertTrue(waitFor { !area.exists })
        source.click()

        search.click()
        search.menuItems.matching(NSPredicate(format: "title BEGINSWITH 'キーワードを指定してタグジャンプ'")).firstMatch.click()
        let keyword = app.comboBoxes["IDC_KEYWORD"]
        XCTAssertTrue(keyword.waitForExistence(timeout: 5), "タグジャンプの対話框")
        keyword.click()
        keyword.typeKey("a", modifierFlags: .command)
        keyword.typeText("TagTarget")
        let found = app.tables["IDC_LIST_TAGJUMP_table"].staticTexts["area.txt"]
        XCTAssertTrue(found.waitForExistence(timeout: 5), "入力すると一覧が更新される")
        app.typeKey(XCUIKeyboardKey.return.rawValue, modifierFlags: [])
        XCTAssertTrue(area.waitForExistence(timeout: 10), "Return でジャンプ")
        sleep(2)
        XCTAssertEqual(app.windows.matching(NSPredicate(format: "title BEGINSWITH 'area.txt'")).count, 1, "1 回だけ開く")
    }

    /// 第 4 次全面重测：Grep の条件の欄で Return を押すと「検索」（原版 DEFPUSHBUTTON）
    func testGrepReturnRunsSearch() throws {
        let dir = try makeGrepFolder()
        defer { try? FileManager.default.removeItem(at: dir) }
        grep(in: app, key: "HIT", folder: dir.path, byReturn: true)
        XCTAssertTrue(waitFor(timeout: 10) { self.text.contains("個が検索されました。") }, "Return で Grep：\(text)")
        XCTAssertFalse(app.dialogs["Grep"].exists, "対話框は閉じる")
    }

    /// 第 4 次全面重测：バージョン情報・ファイルのプロパティは開いてすぐ Return で閉じる（原版 DEFPUSHBUTTON OK・閉じる）、
    /// ライセンス情報は Esc でも閉じる
    func testReturnAndEscCloseInfoDialogs() {
        let help = app.menuBars.menuBarItems["ヘルプ"]
        help.click()
        help.menuItems["バージョン情報"].click()
        let author = app.staticTexts["原作者: たけ(竹パンダ) さん"]
        XCTAssertTrue(author.waitForExistence(timeout: 5))
        app.typeKey(XCUIKeyboardKey.return.rawValue, modifierFlags: [])
        XCTAssertTrue(waitFor { !author.exists }, "バージョン情報：Return で閉じる")

        help.click()
        help.menuItems["バージョン情報"].click()
        XCTAssertTrue(app.buttons["showLicenses"].waitForExistence(timeout: 5))
        app.buttons["showLicenses"].click()
        let licenses = app.windows["licenses"]
        XCTAssertTrue(licenses.waitForExistence(timeout: 5))
        app.typeKey(XCUIKeyboardKey.escape.rawValue, modifierFlags: [])
        XCTAssertTrue(waitFor { !licenses.exists }, "ライセンス情報：Esc で閉じる")
        if app.buttons["aboutOK"].exists { app.buttons["aboutOK"].click() }

        let file = app.menuBars.menuBarItems["ファイル"]
        file.click()
        file.menuItems.matching(NSPredicate(format: "title BEGINSWITH 'ファイルのプロパティ'")).firstMatch.click()
        let property = app.textViews["FilePropertyText"]
        XCTAssertTrue(property.waitForExistence(timeout: 5), "ファイルのプロパティ")
        app.typeKey(XCUIKeyboardKey.return.rawValue, modifierFlags: [])
        XCTAssertTrue(waitFor { !property.exists }, "ファイルのプロパティ：Return で閉じる")
    }

    /// 第 4 次全面重测：編集メニューは「元に戻す」「やり直し」（macOS が「取り消す」「やり直す」に書き換えない）、
    /// 長い行のあと Enter で行の先頭へ戻ると行番号が見える（截图で確かめる）
    func testUndoMenuNamesAndLineNumbersAfterLongLine() {
        editor.typeText(String(repeating: "abcdefghij", count: 30))
        let edit = app.menuBars.menuBarItems["編集"]
        edit.click()
        let titles = edit.menuItems.allElementsBoundByIndex.prefix(3).map(\.title)
        XCTAssertTrue(titles.first?.hasPrefix("元に戻す") == true, "編集メニューの先頭：\(titles)")
        XCTAssertTrue(titles.dropFirst().first?.hasPrefix("やり直し") == true, "\(titles)")
        app.typeKey(XCUIKeyboardKey.escape.rawValue, modifierFlags: [])
        editor.typeText("\rshort")
        keepScreenshot(app.windows.firstMatch, "retest4-long-line-then-newline")
    }

    /// Grep：結果が編集窓口に出て、タイトルは条件。結果の行で Enter（タグジャンプ）するとそのファイルのその行に移る。
    /// タグジャンプバックで Grep の窓口に戻る
    func testGrepAndTagJump() throws {
        let dir = try makeGrepFolder()
        defer { try? FileManager.default.removeItem(at: dir) }
        grep(in: app, key: "HIT", folder: dir.path)
        XCTAssertTrue(waitFor(timeout: 10) { self.text.contains("個が検索されました。") }, "Grep の結果：\(text)")
        XCTAssertTrue(text.contains("\(dir.path)/a.txt(1,7)"), text)
        XCTAssertTrue(text.contains("\(dir.path)/sub/b.txt(2,1)"), text)
        XCTAssertTrue(app.windows["HIT"].exists, "Grep の窓口のタイトルは条件")
        // sub/b.txt の行へ（見出し 10 行の後：a.txt、sub/b.txt の順）
        let lines = normalizedText.components(separatedBy: "\n")
        let target = try XCTUnwrap(lines.firstIndex { $0.hasPrefix("\(dir.path)/sub/b.txt") })
        key(XCUIKeyboardKey.upArrow.rawValue, .command)
        for _ in 0..<target { key(XCUIKeyboardKey.downArrow.rawValue) }
        key(XCUIKeyboardKey.return.rawValue)
        let opened = documentWindow(app, "b.txt")
        XCTAssertTrue(opened.waitForExistence(timeout: 10), "タグジャンプでファイルが開いた")
        let openedEditor = opened.textViews["editor"]
        XCTAssertEqual(openedEditor.value as? String, "x\nHIT b\n")
        openedEditor.typeText("Z")
        XCTAssertEqual(openedEditor.value as? String, "x\nZHIT b\n", "2 行目の先頭に移った")
        // タグジャンプバック
        let menu = app.menuBars.menuBarItems["検索"]
        menu.click()
        menu.menuItems["タグジャンプバック"].click()
        XCTAssertTrue(waitFor { self.app.windows.firstMatch.title == "HIT" }, "Grep の窓口に戻った")
    }

    /// 第 43 步：沙盒の App で、沙盒の外のフォルダーを Grep する。最初は許可を求める対話框で「許可」、
    /// 再起動後は書签で許可が残っていて、対話框なしで検索できる（完成标志：授权记忆在重启后仍然有效）
    func testSandboxedGrepFolderAfterRestart() throws {
        guard let appPath = ProcessInfo.processInfo.environment["SAKURA_SANDBOX_APP"] else {
            throw XCTSkip("只在 macos/tools/run-tests.sh 里运行")
        }
        app.terminate()
        let appURL = URL(fileURLWithPath: appPath)
        let dir = try makeGrepFolder()
        defer { try? FileManager.default.removeItem(at: dir) }
        let base = ["-SakuraUITesting", "YES", "-ApplePersistenceIgnoreState", "YES", "-AppleLanguages", "(ja)", "-SakuraUITestingHome", "grep-\(UUID().uuidString)"]

        // 1. 許可を求められる：対話框は検索するフォルダーを開いている。「許可」
        let first = XCUIApplication(url: appURL)
        first.launchArguments = base
        first.launch()
        let firstEditor = first.textViews["editor"]
        XCTAssertTrue(firstEditor.waitForExistence(timeout: 10))
        grep(in: first, key: "HIT", folder: dir.path)
        let panel = openPanel(of: first)
        XCTAssertTrue(panel.exists, "許可を求める対話框")
        let allow = first.buttons.matching(NSPredicate(format: "title IN %@ OR label IN %@", ["許可"], ["許可"])).firstMatch
        XCTAssertTrue(allow.waitForExistence(timeout: 5), "「許可」ボタン")
        allow.click()
        XCTAssertTrue(waitFor(timeout: 10) { (firstEditor.value as? String ?? "").contains("個が検索されました。") }, "許可した後に検索した")
        XCTAssertTrue((firstEditor.value as? String ?? "").contains("\(dir.path)/sub/b.txt(2,1)"))
        first.typeKey("q", modifierFlags: .command)
        if first.sheets.firstMatch.waitForExistence(timeout: 2) {
            first.sheets.firstMatch.buttons.element(boundBy: 1).click()	// 保存しない
        }
        XCTAssertTrue(first.wait(for: .notRunning, timeout: 10))

        // 2. 再起動：対話框なしで検索できる。結果からファイルを開ける
        app = XCUIApplication(url: appURL)
        app.launchArguments = base
        app.launch()
        XCTAssertTrue(editor.waitForExistence(timeout: 10))
        grep(in: app, key: "HIT", folder: dir.path)
        XCTAssertTrue(waitFor(timeout: 10) { self.text.contains("個が検索されました。") }, "再起動後も対話框なしで検索した：\(text)")
        XCTAssertFalse(app.buttons["許可"].exists)
        XCTAssertTrue(text.contains("\(dir.path)/a.txt(1,7)"), text)
        let lines = normalizedText.components(separatedBy: "\n")
        let target = try XCTUnwrap(lines.firstIndex { $0.hasPrefix("\(dir.path)/a.txt") })
        key(XCUIKeyboardKey.upArrow.rawValue, .command)
        for _ in 0..<target { key(XCUIKeyboardKey.downArrow.rawValue) }
        key(XCUIKeyboardKey.return.rawValue)
        XCTAssertTrue(documentWindow(app, "a.txt").waitForExistence(timeout: 10), "書签の許可で、結果からファイルを開けた")
        XCTAssertEqual(documentWindow(app, "a.txt").textViews["editor"].value as? String, "alpha HIT\nnone\n")
    }

    /// 第 43 步：検索 > ファイルツリー。「設定」でフォルダーを指定（ファイルツリー設定の「更新」「OK」）、
    /// ツリーでフォルダーを開いて、ファイルをダブルクリックで開く
    func testFileTree() throws {
        let dir = try makeGrepFolder()
        defer { try? FileManager.default.removeItem(at: dir) }
        let menu = app.menuBars.menuBarItems["検索"]
        menu.click()
        menu.menuItems["ファイルツリー"].click()
        let panel = app.dialogs["ファイルツリー"]
        XCTAssertTrue(panel.waitForExistence(timeout: 5), "ファイルツリーが開いた")
        panel.buttons["設定(S)"].click()
        let dialog = app.dialogs["ファイルツリー設定"]
        XCTAssertTrue(dialog.waitForExistence(timeout: 5), "ファイルツリー設定")
        let savedInputSource = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue()
        // 「ABC」（なければ英字の入力ができるもの）。中文の拼音も ASCII を入力できる扱いなので、ID で選ぶ
        let abcFilter = [kTISPropertyInputSourceID as String: "com.apple.keylayout.ABC"] as CFDictionary
        let abc = (TISCreateInputSourceList(abcFilter, false)?.takeRetainedValue() as? [TISInputSource])?.first
        if let ascii = abc ?? TISCopyCurrentASCIICapableKeyboardInputSource()?.takeRetainedValue() { TISSelectInputSource(ascii) }
        defer { if let savedInputSource { TISSelectInputSource(savedInputSource) } }
        let path = dialog.textFields["IDC_EDIT_PATH"]
        path.click()
        path.typeKey("a", modifierFlags: .command)
        path.typeText(dir.path)
        let label = dialog.textFields["IDC_EDIT_LABEL"]
        label.click()
        label.typeText("UITREE")
        dialog.buttons["更新(P)"].click()
        dialog.buttons["OK"].click()
        let tree = panel.outlines["IDC_TREE_FL_outline"]
        let root = tree.staticTexts["UITREE"]
        XCTAssertTrue(root.waitForExistence(timeout: 5), "設定のラベルで表示")
        // フォルダーを開く（開閉の三角）
        tree.outlineRows.firstMatch.disclosureTriangles.firstMatch.click()
        XCTAssertTrue(tree.staticTexts["sub"].waitForExistence(timeout: 5), "フォルダーの中")
        tree.staticTexts["a.txt"].doubleClick()
        XCTAssertTrue(documentWindow(app, "a.txt").waitForExistence(timeout: 10), "ファイルを開いた")
        XCTAssertEqual(documentWindow(app, "a.txt").textViews["editor"].value as? String, "alpha HIT\nnone\n")
    }

    // MARK: - 第 46 步：ファイルの安全機能（更新の監視・バックアップ）

    /// 外部で変わったファイル（測試程序の容器。App は読める）を開いた App を起動する
    private func launchWatching(_ content: String) throws -> (XCUIApplication, URL) {
        let dir = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("SakuraMacUITest/watch-\(UUID().uuidString.prefix(8))")
        let file = dir.appendingPathComponent("watched.txt")
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try content.write(to: file, atomically: false, encoding: .utf8)
        } catch {
            throw XCTSkip("测试程序写不了 \(dir.path)：\(error)")
        }
        app.terminate()
        let watching = XCUIApplication()
        watching.launchArguments = ["-SakuraUITesting", "YES", "-ApplePersistenceIgnoreState", "YES", "-AppleLanguages", "(ja)", "-SakuraUITestingOpenPath", file.path]
        watching.launch()
        app = watching
        XCTAssertTrue(documentWindow(watching, "watched.txt").waitForExistence(timeout: 10), "ファイルを開いた")
        return (watching, file)
    }

    /// 外部のエディタで書き換える（更新日時を確実に進める）
    private func modifyExternally(_ file: URL, _ content: String) throws {
        let old = (try? FileManager.default.attributesOfItem(atPath: file.path))?[.modificationDate] as? Date ?? Date()
        try content.write(to: file, atomically: false, encoding: .utf8)
        try FileManager.default.setAttributes([.modificationDate: max(Date(), old.addingTimeInterval(5))], ofItemAtPath: file.path)
    }

    /// 開いているファイルを外部で変えると「ファイルが更新されました」（3 秒ごとに調べる）。再読込(R) で新しい内容
    func testFileUpdateQueryReload() throws {
        let (app, file) = try launchWatching("first\n")
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let window = documentWindow(app, "watched.txt")
        try modifyExternally(file, "second\n")
        app.activate()
        let reload = app.buttons["IDC_BTN_RELOAD"]
        XCTAssertTrue(reload.waitForExistence(timeout: 10), "「ファイルが更新されました」")
        XCTAssertTrue(app.staticTexts["再ロードしますか?"].exists, "未編集のときのメッセージ")
        XCTAssertTrue(app.buttons["IDC_BTN_CLOSE"].exists && app.buttons["IDC_BTN_AUTOLOAD"].exists
                      && app.buttons["IDC_BTN_NOTIFYONLY"].exists && app.buttons["IDC_BTN_NOSUPERVISION"].exists)
        reload.click()
        XCTAssertTrue(waitFor { window.textViews["editor"].value as? String == "second\n" }, "再読込した")
        XCTAssertFalse(reload.exists)
    }

    /// 以後未編集で再読込(L)：読み直し、次の外部の変更は聞かずに読み直す
    func testFileUpdateAutoload() throws {
        let (app, file) = try launchWatching("one\n")
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let window = documentWindow(app, "watched.txt")
        try modifyExternally(file, "two\n")
        app.activate()
        let autoload = app.buttons["IDC_BTN_AUTOLOAD"]
        XCTAssertTrue(autoload.waitForExistence(timeout: 10), "「ファイルが更新されました」")
        autoload.click()
        XCTAssertTrue(waitFor { window.textViews["editor"].value as? String == "two\n" }, "読み直した")
        try modifyExternally(file, "three\n")
        XCTAssertTrue(waitFor(timeout: 10) { window.textViews["editor"].value as? String == "three\n" }, "聞かずに読み直した")
        XCTAssertFalse(app.buttons["IDC_BTN_AUTOLOAD"].exists, "対話框は出ない")
    }

    /// App の一時フォルダー（沙盒の容器）の、界面测试用の設定フォルダーのファイルのパス。
    /// 测试程序は App の容器の中を読めない（存在は分かる）ので、中身は App で開いて確かめる（contentInApp）
    private func appTestFile(home: String, _ name: String) -> URL? {
        guard let pw = getpwuid(getuid()), let dir = pw.pointee.pw_dir else { return nil }
        let realHome = String(cString: dir)
        let candidates = [
            "\(realHome)/Library/Containers/\(testAppBundleID)/Data/tmp",
            (NSTemporaryDirectory() as NSString).deletingLastPathComponent + "/\(testAppBundleID)",
        ]
        for base in candidates {
            let url = URL(fileURLWithPath: base).appendingPathComponent("sakura-uitest-\(home)").appendingPathComponent(name)
            if FileManager.default.fileExists(atPath: url.path) { return url }
        }
        return nil
    }

    /// App を起動し直してファイルを開き、中身を返す
    private func contentInApp(_ file: URL) -> String? {
        app.terminate()
        app = XCUIApplication()
        app.launchArguments = ["-SakuraUITesting", "YES", "-ApplePersistenceIgnoreState", "YES", "-AppleLanguages", "(ja)", "-SakuraUITestingOpenPath", file.path]
        app.launch()
        let window = documentWindow(app, file.lastPathComponent)
        guard window.waitForExistence(timeout: 10) else { return nil }
        return window.textViews["editor"].value as? String
    }

    /// 共通設定 > バックアップ：保存時にバックアップを作成する（.bak）。作成前に確認する で確認が出て、キャンセルで保存しない
    func testBackupOnSave() throws {
        app.terminate()
        let home = "backup-\(UUID().uuidString.prefix(8))"
        app = XCUIApplication()
        app.launchArguments = ["-SakuraUITesting", "YES", "-ApplePersistenceIgnoreState", "YES", "-AppleLanguages", "(ja)",
                               "-SakuraUITestingHome", home, "-SakuraUITestingOpenFile", "backup.txt"]
        app.launch()
        let window = documentWindow(app, "backup.txt")
        XCTAssertTrue(window.waitForExistence(timeout: 10), "テスト用のファイル")
        let file = try XCTUnwrap(appTestFile(home: home, "backup.txt"), "App の一時フォルダーのファイル")
        let bak = file.deletingPathExtension().appendingPathExtension("bak")
        XCTAssertFalse(FileManager.default.fileExists(atPath: bak.path))

        func setBackup(dialog: Bool) {
            app.typeKey(",", modifierFlags: .command)
            let settings = app.windows["CommonSettings"]
            XCTAssertTrue(settings.waitForExistence(timeout: 5), "共通設定窗口")
            settings.staticTexts["CommonSettingsPage_バックアップ"].click()
            let check = settings.checkBoxes["IDC_CHECK_BACKUP"]
            XCTAssertTrue(check.waitForExistence(timeout: 2), "バックアップ 页")
            if check.value as? Int != 1 { check.click() }
            settings.radioButtons["IDC_RADIO_BACKUP_TYPE1"].click()
            let confirm = settings.checkBoxes["IDC_CHECK_BACKUPDIALOG"]
            if (confirm.value as? Int == 1) != dialog { confirm.click() }
            settings.buttons["CommonSettingsOK"].click()
            XCTAssertFalse(settings.waitForExistence(timeout: 1))
        }

        setBackup(dialog: false)
        let editor = window.textViews["editor"]
        editor.click()	// クリックでカーソルは末尾
        editor.typeText("X")
        app.typeKey("s", modifierFlags: .command)
        XCTAssertTrue(waitFor { !window.title.contains("(更新)") }, "保存した：\(window.title)")
        XCTAssertTrue(waitFor { FileManager.default.fileExists(atPath: bak.path) }, ".bak を作った")

        // 作成前に確認する：キャンセルで保存しない
        setBackup(dialog: true)
        editor.click()
        editor.typeText("Y")
        app.typeKey("s", modifierFlags: .command)
        let cancel = app.buttons["キャンセル"].firstMatch
        XCTAssertTrue(cancel.waitForExistence(timeout: 5), "バックアップ作成の確認")
        XCTAssertTrue(app.staticTexts["バックアップ作成の確認"].exists)
        XCTAssertTrue(app.buttons["はい"].exists && app.buttons["いいえ"].exists)
        cancel.click()
        XCTAssertFalse(cancel.waitForExistence(timeout: 1))
        XCTAssertTrue(window.title.contains("(更新)"), "キャンセル：保存しない、変更は残る：\(window.title)")
        // はい：作って保存
        app.typeKey("s", modifierFlags: .command)
        XCTAssertTrue(app.buttons["はい"].firstMatch.waitForExistence(timeout: 5))
        app.buttons["はい"].firstMatch.click()
        XCTAssertTrue(waitFor { !window.title.contains("(更新)") }, "保存した：\(window.title)")

        // 中身は App で開いて確かめる：.bak は 2 回目の保存の前の内容
        XCTAssertEqual(contentInApp(file), Self.testFileContent + "XY")
        XCTAssertEqual(contentInApp(bak), Self.testFileContent + "X", ".bak は保存の前の内容")
    }

    // MARK: - 第 47 步：印刷

    /// ファイル > 印刷プレビュー：操作バー（ページ・倍率・戻る）、印刷ページ設定
    func testPrintPreviewAndPageSetup() {
        editor.typeText((1 ... 120).map { "line \($0)" }.joined(separator: "\n"))
        let file = app.menuBars.menuBarItems["ファイル"]
        let window = app.windows.firstMatch
        file.click()
        file.menuItems["印刷プレビュー"].click()
        let pageNumber = window.staticTexts["IDC_STATIC_PAGENUM"]
        XCTAssertTrue(pageNumber.waitForExistence(timeout: 5), "操作バー")
        XCTAssertFalse(editor.exists, "編集画面は隠れる")
        let pages = (pageNumber.value as? String ?? "").components(separatedBy: "/").last ?? ""
        XCTAssertEqual(pageNumber.value as? String, "1/" + pages)
        XCTAssertNotEqual(pages, "1頁", "120 行は 2 ページ以上")
        XCTAssertEqual(window.staticTexts["IDC_STATIC_ZOOM"].value as? String, "100 %")
        XCTAssertFalse(window.buttons["IDC_BUTTON_PREVPAGE"].isEnabled)
        keepScreenshot(window, "step47-print-preview")
        window.buttons["IDC_BUTTON_NEXTPAGE"].click()
        XCTAssertEqual(pageNumber.value as? String, "2/" + pages)
        XCTAssertTrue(window.buttons["IDC_BUTTON_PREVPAGE"].isEnabled)
        window.buttons["IDC_BUTTON_ZOOMUP"].click()
        XCTAssertEqual(window.staticTexts["IDC_STATIC_ZOOM"].value as? String, "110 %")
        // プレビュー中は文書の機能は使えない、印刷プレビューは使える
        file.click()
        XCTAssertFalse(file.menuItems["上書き保存"].isEnabled, "プレビュー中は使えない")
        XCTAssertTrue(file.menuItems["印刷プレビュー"].isEnabled)
        file.typeKey(.escape, modifierFlags: [])

        // ページ設定（キャンセル）
        window.buttons["IDC_BUTTON_PRINTSETTING"].click()
        // 閉じるボタンのない NSPanel は dialog として見えることがある
        let dialog = app.descendants(matching: .any).matching(identifier: "PrintSettingDialog").firstMatch
        XCTAssertTrue(dialog.waitForExistence(timeout: 5), "印刷ページ設定")
        XCTAssertTrue(dialog.popUpButtons["IDC_COMBO_SETTINGNAME"].exists)
        XCTAssertTrue(dialog.staticTexts["IDC_STATIC_ENABLECOLUMNS"].exists)
        keepScreenshot(dialog, "step47-print-setting")
        dialog.buttons["IDCANCEL"].click()
        XCTAssertFalse(dialog.waitForExistence(timeout: 1))

        // 印刷のパネルはここでは開かない：プリンターのない CI では、閉じた後にシステムの通知の対話框
        // （UserNotificationCenter）が残り、後の測試の操作を邪魔する。印刷は App の測試 testPrintOperation で確かめる

        // 戻る
        window.buttons["IDCANCEL"].click()
        XCTAssertTrue(editor.waitForExistence(timeout: 5), "編集画面に戻る")
        XCTAssertFalse(pageNumber.exists)

        // ファイル > 印刷ページ設定...（プレビューでないとき）
        file.click()
        file.menuItems["印刷ページ設定..."].click()
        XCTAssertTrue(dialog.waitForExistence(timeout: 5))
        dialog.typeKey(.escape, modifierFlags: [])
        XCTAssertFalse(dialog.waitForExistence(timeout: 1), "Esc で閉じる")
    }

    /// 印刷プレビュー中に ⌘W はプレビューを閉じる（窓は閉じない。原版の SC_CLOSE）
    func testCloseInPrintPreview() {
        editor.typeText("abc")
        let file = app.menuBars.menuBarItems["ファイル"]
        file.click()
        file.menuItems["印刷プレビュー"].click()
        let window = app.windows.firstMatch
        XCTAssertTrue(window.staticTexts["IDC_STATIC_PAGENUM"].waitForExistence(timeout: 5))
        app.typeKey("w", modifierFlags: .command)
        XCTAssertTrue(editor.waitForExistence(timeout: 5), "編集画面に戻る")
        XCTAssertEqual(text, "abc")
    }

    // MARK: - 第 49 步：ヘルプ

    /// ヘルプの窓（NSPanel は dialog として見えることがある）
    private var helpWindow: XCUIElement { app.descendants(matching: .any).matching(identifier: "HelpWindow").firstMatch }

    /// ヘルプのページ（WKWebView）にこの文字がある
    private func helpPageShows(_ part: String, timeout: TimeInterval = 10) -> Bool {
        // WKWebView のページは webView（AXWebArea）の中の文字として見える。
        // 述語の CONTAINS は value が数の要素（チェックボックス等）で例外になるので、一度に取った要素の木から探す
        let page = helpWindow.webViews.firstMatch
        func contains(_ node: XCUIElementSnapshot) -> Bool {
            if (node.value as? String)?.contains(part) == true || node.label.contains(part) { return true }
            return node.children.contains(where: contains)
        }
        let found = waitFor(timeout: timeout) {
            guard page.exists, let snapshot = try? page.snapshot() else { return false }
            return contains(snapshot)
        }
        if found { return true }
        // 見つからないとき：ヘルプの窓の中身を結果に残す（原因を調べる）
        let tree = XCTAttachment(string: helpWindow.debugDescription)
        tree.name = "ヘルプの窓の要素（\(part)）"
        tree.lifetime = .keepAlways
        add(tree)
        print(helpWindow.debugDescription)
        return false
    }

    /// ヘルプのタブ（目次・キーワード・検索）を選ぶ
    private func selectHelpTab(_ title: String) {
        let tabs = helpWindow.descendants(matching: .any).matching(identifier: "HelpTabs").firstMatch
        let tab = tabs.radioButtons[title].exists ? tabs.radioButtons[title] : tabs.tabs[title]
        tab.click()
    }

    private func helpMenuItem(_ part: String) -> XCUIElement {
        let help = app.menuBars.menuBarItems["ヘルプ"]
        help.click()
        return help.menuItems.matching(NSPredicate(format: "title CONTAINS %@", part)).firstMatch
    }

    /// 完成标志：ヘルプ > ヘルプ目次で原版のヘルプ（目次・キーワード・検索）、検索ダイアログの「ヘルプ」でそのページ、
    /// 項目の右クリックで説明（原版 Cshelp.txt）。画面を step49-* として残す
    func testHelpWindow() {
        // ヘルプ目次
        helpMenuItem("ヘルプ目次").click()
        XCTAssertTrue(helpWindow.waitForExistence(timeout: 10), "ヘルプの窓")
        XCTAssertTrue(helpPageShows("サクラエディタ"), "首页")
        XCTAssertTrue(helpWindow.outlines["HelpContents"].exists, "目次")
        keepScreenshot(helpWindow, "step49-help-contents")

        // キーワード検索：キーワードのタブ
        helpMenuItem("キーワード検索").click()
        let indexField = helpWindow.descendants(matching: .any).matching(identifier: "HelpIndexField").firstMatch	// NSSearchField
        XCTAssertTrue(indexField.waitForExistence(timeout: 5), "キーワードのタブ")
        indexField.click()
        // 英字だけで探す（日本語を typeText で打つと ⌥ を押したままの 16 進入力になり、ほかの App のショートカットが動くことがある）
        indexField.typeText("power\r")
        helpWindow.buttons["HelpIndexDisplay"].click()
        XCTAssertTrue(helpPageShows("PowerShell"), "キーワードのページ")
        keepScreenshot(helpWindow, "step49-help-index")

        // 検索のタブ
        selectHelpTab("検索")
        let searchField = helpWindow.descendants(matching: .any).matching(identifier: "HelpSearchField").firstMatch
        XCTAssertTrue(searchField.waitForExistence(timeout: 5), "検索のタブ")
        searchField.click()
        searchField.typeText("ctags\r")
        let results = helpWindow.descendants(matching: .any).matching(identifier: "HelpSearchResults").firstMatch
        XCTAssertTrue(results.waitForExistence(timeout: 5))
        XCTAssertTrue(waitFor { results.tableRows.count > 0 || results.outlineRows.count > 0 }, "検索の結果")
        helpWindow.buttons["HelpSearchDisplay"].click()
        XCTAssertTrue(helpPageShows("ctags"), "検索のページ")
        keepScreenshot(helpWindow, "step49-help-search")

        // 戻る・ホーム、非表示
        helpWindow.buttons["HelpBack"].click()
        XCTAssertTrue(helpPageShows("PowerShell"), "戻る")
        helpWindow.buttons["HelpHome"].click()
        XCTAssertTrue(helpPageShows("サクラエディタ"), "ホーム")
        helpWindow.buttons["HelpHide"].click()
        XCTAssertTrue(waitFor { !self.helpWindow.outlines["HelpContents"].isHittable }, "目次を隠す")
        helpWindow.buttons["HelpHide"].click()

        // 検索ダイアログ：項目の右クリックで説明。画面が狭いと（1024×768 など）ヘルプの窓が編集画面を隠して押せないので、閉じてから
        helpWindow.buttons[XCUIIdentifierCloseWindow].click()
        XCTAssertTrue(waitFor { !self.helpWindow.exists }, "ヘルプの窓を閉じる")
        editor.click()
        key("f", .command)
        let combo = app.comboBoxes["findText"]
        XCTAssertTrue(combo.waitForExistence(timeout: 5), "検索ダイアログ")
        app.checkBoxes["findWord"].rightClick()
        let popover = app.staticTexts["ContextHelp"]
        XCTAssertTrue(popover.waitForExistence(timeout: 5), "項目の説明")
        XCTAssertTrue((popover.value as? String ?? "").hasPrefix("【単語単位で探す】"), popover.value as? String ?? "")
        // NSPanel は XCUITest では Dialog として見える
        keepScreenshot(app.descendants(matching: .any).matching(NSPredicate(format: "title == %@", "検索")).firstMatch, "step49-context-help")
        app.typeKey(XCUIKeyboardKey.escape.rawValue, modifierFlags: [])
        XCTAssertTrue(waitFor { !popover.exists }, "Esc で説明を閉じる")
        XCTAssertTrue(combo.exists, "Esc は説明だけを閉じる（検索ダイアログは開いたまま）")

        // 検索ダイアログの「ヘルプ」：原版の検索のページ
        app.buttons["findHelp"].click()
        XCTAssertTrue(helpPageShows("単語単位で探す"), "検索ダイアログのページ")
        if app.buttons["findCancel"].exists { app.buttons["findCancel"].click() }	// 画面の記録に重ならないように閉じる
        helpWindow.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.02)).click()	// タイトルバー：ヘルプの窓を前に
        keepScreenshot(helpWindow, "step49-help-find-page")
    }

    // MARK: - 第 53 步：商店的截图

    /// 商店用的截图的素材：3 个语言 × 4 个场面（编辑画面、アウトライン解析、検索、タイプ別設定のカラー）。
    /// App 用 `-SakuraUITestingStoreScene` 启动，自己把窗口调成固定的大小、打开场面的窗口（UITesting.swift）。
    /// 截图（编辑窗口的范围，上面的对话框也在里面）附在结果里，名字是 store-<语言>-<序号>-<场面>。
    /// run-tests.sh 之后由 macos/tools/store/compose_screenshots.swift 加上说明文字，合成 2880×1800 的商店用的图
    func testStoreScreenshots() throws {
        let samples = URL(fileURLWithPath: #filePath).deletingLastPathComponent()	// UITests
            .deletingLastPathComponent().deletingLastPathComponent()	// macos
            .appendingPathComponent("store/screenshots")
        for language in ["ja", "en", "zh-Hans"] {
            let sample = samples.appendingPathComponent("sample-\(language).cpp")
            XCTAssertTrue(FileManager.default.fileExists(atPath: sample.path), sample.path)
            for (index, scene) in ["editor", "outline", "find", "settings"].enumerated() {
                app.terminate()
                app = XCUIApplication()
                // 外观统一用浅色（App 那边设 NSApp.appearance）
                app.launchArguments = ["-SakuraUITesting", "YES", "-ApplePersistenceIgnoreState", "YES", "-AppleLanguages", "(\(language))",
                                       "-SakuraUITestingOpenPath", sample.path, "-SakuraUITestingStoreScene", scene]
                app.launch()
                let window = documentWindow(app, sample.lastPathComponent)
                XCTAssertTrue(window.waitForExistence(timeout: 10), "\(language) \(scene)：打开了样本")
                let editor = window.textViews["editor"]
                XCTAssertTrue(waitFor { (editor.value as? String)?.contains("TextStats") == true }, "\(language) \(scene)：样本的内容")
                switch scene {
                case "outline":
                    let tree = app.outlines["IDC_TREE_FL_outline"]
                    XCTAssertTrue(tree.waitForExistence(timeout: 5), "\(language)：アウトライン解析")
                    XCTAssertTrue(app.staticTexts["outlineDockTitle"].exists, "\(language)：左ドッキング")
                    let found = waitFor { tree.staticTexts.allElementsBoundByIndex.contains { ($0.value as? String ?? "").contains("addLine") } }
                    XCTAssertTrue(found, "\(language)：関数の一覧：\(found ? [] : tree.staticTexts.allElementsBoundByIndex.map { $0.value as? String ?? "" })")
                    // 名前空間・クラスはまとまって 1 つずつ（中文で関数ごとに別の項目になっていたことがある）
                    let labels = tree.staticTexts.allElementsBoundByIndex.map { $0.value as? String ?? "" }
                    XCTAssertEqual(labels.filter { $0.hasPrefix("sample") }.count, 1, "\(language)：名前空間は 1 つ：\(labels)")
                    XCTAssertEqual(labels.filter { $0.hasPrefix("TextStats") }.count, 1, "\(language)：クラスは 1 つ：\(labels)")
                case "find":
                    let combo = app.comboBoxes["findText"]
                    XCTAssertTrue(combo.waitForExistence(timeout: 5), "\(language)：検索ダイアログ")
                    combo.click()
                    combo.typeKey("a", modifierFlags: .command)
                    combo.typeText("count\\w*")
                    let regex = app.checkBoxes["findRegex"]
                    if regex.value as? Int != 1 { regex.click() }
                    XCTAssertEqual(regex.value as? Int, 1, "\(language)：正規表現")
                    // 「下検索」は押さない（見つけるとダイアログが閉じる設定がある。截图にはダイアログを残す）
                    XCTAssertEqual(combo.value as? String, "count\\w*")
                case "settings":
                    let settings = app.windows["TypeSettings"]
                    XCTAssertTrue(settings.waitForExistence(timeout: 5), "\(language)：タイプ別設定")
                    XCTAssertTrue(settings.tables["IDC_LIST_COLORS_table"].waitForExistence(timeout: 5), "\(language)：カラーのページ")
                    // 設定の窓は編集窓の中（編集窓の範囲の截图に入る）
                    XCTAssertTrue(window.frame.insetBy(dx: -1, dy: -1).contains(settings.frame), "\(window.frame) \(settings.frame)")
                default:
                    break
                }
                usleep(500_000)	// 描画が落ち着くまで
                let shot = window.screenshot()
                // 16:10 に近い（タイトルバーの分だけ縦が長い）
                let ratio = shot.image.size.width / max(shot.image.size.height, 1)
                XCTAssertGreaterThan(ratio, 1.4, "\(language) \(scene)：\(shot.image.size)")
                let attachment = XCTAttachment(screenshot: shot)
                attachment.name = "store-\(language)-\(index + 1)-\(scene)"
                attachment.lifetime = .keepAlways
                add(attachment)
            }
        }
    }

    // MARK: - 第 48 步：界面本地化

    /// 系统的语言是英文、简体中文时，菜单栏、窗口的标题、共通設定窗口是那个语言（日文的假名、英文时汉字也没有）。
    /// 共通設定的几页留下截图（run-tests.sh 之后从结果里取出来对照查看）
    func testInterfaceFollowsSystemLanguage() {
        let cases: [(language: String, file: String, untitled: String)] = [("en", "File", "(No Title)"), ("zh-Hans", "文件", "(无标题)")]
        for c in cases {
            app.terminate()
            app.launchArguments = ["-SakuraUITesting", "YES", "-ApplePersistenceIgnoreState", "YES", "-AppleLanguages", "(\(c.language))"]
            app.launch()
            XCTAssertTrue(editor.waitForExistence(timeout: 10), c.language)
            editor.click()
            func japanese(_ s: String) -> Bool {
                s.unicodeScalars.contains { u in
                    (0x3040...0x30FA).contains(u.value) || (0x30FC...0x30FF).contains(u.value)
                        || (c.language == "en" && (0x3400...0x9FFF).contains(u.value))
                }
            }
            let menuTitles = app.menuBars.menuBarItems.allElementsBoundByIndex.map(\.title)
            XCTAssertTrue(menuTitles.contains(c.file), "\(c.language) のメニュー: \(menuTitles)")
            XCTAssertEqual(menuTitles.filter(japanese), [], c.language)
            // 「ファイル」メニューの項目
            app.menuBars.menuBarItems[c.file].click()
            let fileItems = app.menuBars.menuBarItems[c.file].menuItems.allElementsBoundByIndex.map(\.title).filter { !$0.isEmpty }
            XCTAssertGreaterThan(fileItems.count, 5)
            XCTAssertEqual(fileItems.filter(japanese), [], c.language)
            app.typeKey(XCUIKeyboardKey.escape.rawValue, modifierFlags: [])
            XCTAssertTrue(app.windows.firstMatch.title.contains(c.untitled), "\(c.language) の無題: \(app.windows.firstMatch.title)")

            key(",", .command)
            let window = app.windows["CommonSettings"]
            XCTAssertTrue(window.waitForExistence(timeout: 5), "\(c.language) 共通設定窗口")
            XCTAssertFalse(japanese(window.title), window.title)
            for page in ["全般", "ウィンドウ", "編集", "検索", "キー割り当て"] {
                window.staticTexts["CommonSettingsPage_\(page)"].click()
                usleep(300_000)
                let texts = (window.staticTexts.allElementsBoundByIndex.map { $0.value as? String ?? "" }
                    + window.checkBoxes.allElementsBoundByIndex.map(\.title)
                    + window.radioButtons.allElementsBoundByIndex.map(\.title)
                    + window.buttons.allElementsBoundByIndex.map(\.title))
                XCTAssertEqual(texts.filter(japanese), [], "\(c.language) \(page)")
                keepScreenshot(window, "l10n-\(c.language)-\(page)")
            }
            window.buttons["CommonSettingsCancel"].click()
        }
    }

    /// UITesting.testFileContent と同じ
    private static let testFileContent = "line1\nline2\nline3\nline4\n"

    /// 文件的窗口（标题是「文件名 – 编码」）
    private func documentWindow(_ app: XCUIApplication, _ name: String) -> XCUIElement {
        app.windows.matching(NSPredicate(format: "title == %@ OR title BEGINSWITH %@", name, name + " ")).firstMatch
    }

    private func waitFor(timeout: TimeInterval = 5, _ condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return true }
            usleep(200_000)
        }
        return condition()
    }

    /// 「開く」对话框。沙盒里的 App 的对话框由系统的另一个进程（openAndSavePanelService）显示，
    /// 但辅助功能里算 App 的窗口。找不到时返回 App 本身（键盘输入照样进对话框）
    private func openPanel(of app: XCUIApplication) -> XCUIElement {
        for _ in 0..<20 {
            for candidate in [app.dialogs.firstMatch, app.sheets.firstMatch] where candidate.exists {
                return candidate
            }
            usleep(500_000)
        }
        return app
    }

    // MARK: - 第 38 步：ステータスバー・ツールバー・タブバー

    /// 既定でツールバーとステータスバーが出る。入力すると行・桁が変わる。設定 > タブバーの表示 でタブが出る
    func testWindowBars() {
        let rowCol = app.staticTexts["statusBar.rowCol"]
        XCTAssertTrue(rowCol.waitForExistence(timeout: 5), "ステータスバーの行・桁")
        XCTAssertEqual(rowCol.value as? String, "    1 行    1 桁")
        XCTAssertEqual(app.staticTexts["statusBar.insMode"].value as? String, "挿入")
        XCTAssertTrue(app.descendants(matching: .any)["toolbar"].exists, "ツールバー")
        editor.typeText("abc")
        let moved = NSPredicate(format: "value == %@", "    1 行    4 桁")
        wait(for: [expectation(for: moved, evaluatedWith: rowCol)], timeout: 5)
        let settings = app.menuBars.menuBarItems["設定"]
        let tabItem = settings.menuItems.matching(NSPredicate(format: "title CONTAINS 'タブ' AND (title CONTAINS '表示' OR title CONTAINS '隠す')")).firstMatch
        settings.click()
        tabItem.click()
        XCTAssertTrue(app.descendants(matching: .any)["tabBar"].waitForExistence(timeout: 5), "タブバー")
        settings.click()
        tabItem.click()
    }

    // MARK: - 窓口の中のメニューバー（Windows 版と同じ。WindowMenuBar.swift）

    /// 窓口の中のメニューバーの項目の下に開いたメニューの項目（上部のメニューバーの同じ項目や、
    /// 閉じているサブメニューの同じ名前の項目（編集 > 選択 > すべて選択 等）ではなく、その項目のすぐ下の列にあるもの）
    private func shownMenuItem(_ title: String, under barItem: XCUIElement, tries: Int = 15) -> XCUIElement? {
        let left = barItem.frame.minX, top = barItem.frame.maxY
        for _ in 0..<tries {
            let candidates = app.menuItems.matching(NSPredicate(format: "title == %@", title)).allElementsBoundByIndex
            if let item = candidates.first(where: { c in
                let f = c.frame
                return !f.isEmpty && abs(f.minX - left) < 30 && f.minY >= top - 4 && c.isHittable
            }) {
                return item
            }
            usleep(200_000)
        }
        return nil
    }

    /// タイトルバーとツールバーの間に「ファイル(F) 編集(E) …」。押すとメニュー、ほかの項目へ移ると切り替わる、
    /// 選んだ機能が動く。共通設定『ウィンドウ』「メニューバー表示(M)」で消える・出る
    func testWindowMenuBar() throws {
        let bar = app.descendants(matching: .any)["windowMenuBar"]
        XCTAssertTrue(bar.waitForExistence(timeout: 5), "窓口の中のメニューバー")
        let window = app.windows.firstMatch
        let toolbar = app.descendants(matching: .any)["toolbar"]
        XCTAssertTrue(toolbar.exists)
        XCTAssertEqual(bar.frame.maxY, toolbar.frame.minY, accuracy: 1, "ツールバーのすぐ上")
        XCTAssertGreaterThan(bar.frame.minY, window.frame.minY + 20, "タイトルバーの下")
        XCTAssertEqual(bar.frame.minX, window.frame.minX, accuracy: 1)
        XCTAssertEqual(bar.frame.height, 20, accuracy: 1, "Windows 版と同じ高さ")
        let titles = bar.children(matching: .any).allElementsBoundByIndex.map(\.label)
        XCTAssertEqual(titles, ["ファイル(F)", "編集(E)", "変換(C)", "検索(S)", "ツール(T)", "設定(O)", "ウィンドウ(W)", "ヘルプ(H)"])
        keepScreenshot(window, "menubar-window")

        // 編集(E) > すべて選択 → 削除
        editor.typeText("abc")
        func title(_ label: String) -> XCUIElement {
            bar.children(matching: .any).matching(NSPredicate(format: "label == %@", label)).firstMatch
        }
        let edit = title("編集(E)")
        edit.click()
        let selectAll = try XCTUnwrap(shownMenuItem("すべて選択", under: edit), "編集(E) のメニュー")
        keepScreenshot(XCUIScreen.main, "menubar-edit-open")
        selectAll.click()
        keepScreenshot(window, "menubar-select-all")
        // 入力先は編集画面のまま（メニューバーを押しても入力先は変わらない）
        let focused = app.descendants(matching: .any).matching(NSPredicate(format: "hasKeyboardFocus == true")).firstMatch
        XCTAssertEqual(app.state, .runningForeground, "App が手前")
        XCTAssertEqual(focused.exists ? focused.identifier : "(なし)", "editor", "入力先")
        // 選んだ範囲を 編集(E) > 削除（変換(C) の機能はまだ移植していないので使えない）
        edit.click()
        try XCTUnwrap(shownMenuItem("削除", under: edit), "編集(E) > 削除").click()
        XCTAssertTrue(waitFor { self.normalizedText.isEmpty }, "編集(E) > すべて選択 → 削除：\(normalizedText)")
        // 変換(C) を開き（項目は上部のメニューバーと同じ）、開いたままほかの項目へ移る → そのメニュー
        let convert = title("変換(C)")
        convert.click()
        XCTAssertNotNil(shownMenuItem("大文字", under: convert), "変換(C) のメニュー")
        let search = title("検索(S)")
        search.hover()
        XCTAssertNotNil(shownMenuItem("次を検索", under: search), "検索(S) に切り替わる")
        keepScreenshot(XCUIScreen.main, "menubar-search-open")
        // 閉じる（Esc。閉じるまで待つ：開いたままだと次の操作がメニューを閉じるだけになる）
        for _ in 0..<3 where shownMenuItem("次を検索", under: search, tries: 1) != nil {
            app.typeKey(XCUIKeyboardKey.escape.rawValue, modifierFlags: [])
            _ = waitFor(timeout: 2) { self.shownMenuItem("次を検索", under: search, tries: 1) == nil }
        }
        XCTAssertNil(shownMenuItem("次を検索", under: search, tries: 1), "検索(S) のメニューが閉じた")

        // 共通設定で消す・出す
        for on in [false, true] {
            key(",", .command)
            let settings = app.windows["CommonSettings"]
            XCTAssertTrue(settings.waitForExistence(timeout: 5))
            settings.staticTexts["CommonSettingsPage_ウィンドウ"].click()
            let check = settings.checkBoxes["IDC_CHECK_DispMENUBAR"]
            XCTAssertTrue(check.waitForExistence(timeout: 2), "メニューバー表示(M)")
            XCTAssertEqual(check.title, "メニューバー表示(M)")
            if !on { keepScreenshot(settings, "menubar-common-settings") }
            check.click()
            settings.buttons["CommonSettingsOK"].click()
            XCTAssertTrue(waitFor { bar.exists == on }, on ? "出る" : "消える")
        }
        XCTAssertEqual(bar.frame.maxY, toolbar.frame.minY, accuracy: 1)
    }

    /// 第 91 步：窓口の中のメニューバーの ヘルプ(H)。以前は上部のメニューバーと同じ NSMenu（NSApp.helpMenu。macOS が検索欄を付けるなど特別に扱う）を
    /// 開いていたので、項目が灰色で押しても何も起きなかった。項目がどれも使え、選ぶとそれぞれ動く（キー割り当て一覧をコピーは原版と同じくクリップボードだけ）
    func testWindowMenuBarHelpMenu() throws {
        let bar = app.descendants(matching: .any)["windowMenuBar"]
        XCTAssertTrue(bar.waitForExistence(timeout: 5), "窓口の中のメニューバー")
        let help = bar.children(matching: .any).matching(NSPredicate(format: "label == %@", "ヘルプ(H)")).firstMatch
        XCTAssertTrue(help.exists, "ヘルプ(H)")
        let editorWindow = app.windows.containing(.textView, identifier: "editor").firstMatch
        /// ヘルプ(H) を開いてその項目。ヘルプの窓が ヘルプ(H) を隠していることがあるので、先に編集窓口を手前に（タイトルバーを押す）
        func item(_ title: String) throws -> XCUIElement {
            if shownMenuItem(title, under: help, tries: 1) == nil {
                if helpWindow.exists { editorWindow.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.01)).click() }
                help.click()
            }
            return try XCTUnwrap(shownMenuItem(title, under: help), "ヘルプ(H) > \(title)")
        }
        func closeMenus(_ probe: () -> Bool) {
            for _ in 0..<3 where probe() {
                app.typeKey(XCUIKeyboardKey.escape.rawValue, modifierFlags: [])
                _ = waitFor(timeout: 2) { !probe() }
            }
        }

        // 1. 項目はどれも使える（灰色でない）
        let titles = ["ヘルプ目次", "ヘルプキーワード検索", "コマンド一覧", "キー割り当て一覧をコピー", "バージョン情報"]
        for title in titles {
            XCTAssertTrue(try item(title).isEnabled, "\(title) が使える")
        }
        keepScreenshot(XCUIScreen.main, "menubar-help-open")

        // 2. ヘルプ目次：ヘルプの窓の目次
        try item("ヘルプ目次").click()
        XCTAssertTrue(helpWindow.waitForExistence(timeout: 10), "ヘルプ目次でヘルプの窓")
        XCTAssertTrue(waitFor { self.helpWindow.outlines["HelpContents"].isHittable }, "目次のタブ")
        keepScreenshot(helpWindow, "menubar-help-contents")
        // ヘルプの窓を閉じる（画面が狭いと窓口の中のメニューバーの ヘルプ(H) を隠す）
        func closeHelpWindow() {
            helpWindow.buttons[XCUIIdentifierCloseWindow].click()
            XCTAssertTrue(waitFor { !self.helpWindow.exists }, "ヘルプの窓を閉じる")
        }
        closeHelpWindow()

        // 3. ヘルプキーワード検索：キーワードのタブ
        try item("ヘルプキーワード検索").click()
        let indexField = helpWindow.descendants(matching: .any).matching(identifier: "HelpIndexField").firstMatch
        XCTAssertTrue(waitFor { indexField.exists && indexField.isHittable }, "キーワードのタブ")
        keepScreenshot(helpWindow, "menubar-help-index")
        closeHelpWindow()

        // 4. コマンド一覧：種別ごとのサブメニューの全機能のメニュー
        try item("コマンド一覧").click()
        let category = app.menuItems.matching(NSPredicate(format: "title == %@", "ファイル操作系")).firstMatch
        XCTAssertTrue(waitFor { category.exists && category.isHittable }, "コマンド一覧のメニュー")
        keepScreenshot(XCUIScreen.main, "menubar-help-allfunc")
        closeMenus { category.exists && category.isHittable }
        XCTAssertFalse(category.exists && category.isHittable, "Esc で閉じる")

        // 5. キー割り当て一覧をコピー：クリップボードに一覧（窓口・メッセージは出ない。原版 Command_CREATEKEYBINDLIST）
        testPasteboard.clearContents()
        try item("キー割り当て一覧をコピー").click()
        XCTAssertTrue(waitFor { self.clipboardText().contains("すべて選択") }, "キー割り当て一覧：\(clipboardText().prefix(200))")

        // 6. バージョン情報
        try item("バージョン情報").click()
        let author = app.staticTexts["原作者: たけ(竹パンダ) さん"]
        XCTAssertTrue(author.waitForExistence(timeout: 5), "バージョン情報")
        keepScreenshot(XCUIScreen.main, "menubar-help-about")
        app.buttons["aboutOK"].click()
        XCTAssertFalse(author.waitForExistence(timeout: 1), "閉じる")
    }

    // MARK: - 第 55 步：オートスクロール（中ボタン）

    /// 中ボタンの操作。XCUITest は中ボタンを押せないので、操作を測試専用の剪贴板に書いて App に事件を作ってもらう（UITesting.swift）。
    /// 戻りは App の状態（mode：0 なし・1 押した・2 オートスクロール中、drag、ticks：スクロールの回数、top：表示の先頭行（0 から）、cursor、marker）
    private func middleButton(_ command: String) -> [String: String] {
        let board = NSPasteboard(name: NSPasteboard.Name("jp.sakura-editor.uitesting.mouse"))
        board.clearContents()
        board.setString(command, forType: .string)
        // 第 60 步：App は入力先が編集区になるまで 0.1 秒ごとにやり直し、5 秒でできなければ理由を返す（UITesting.swift）
        XCTAssertTrue(waitFor(timeout: 8) { board.string(forType: .string)?.hasPrefix("DONE") == true }, "App が中ボタンの「\(command)」をした")
        let result = board.string(forType: .string) ?? ""
        print("中ボタン「\(command)」：\(result)")
        var values: [String: String] = [:]
        for part in result.split(separator: " ").dropFirst() {
            let kv = part.split(separator: "=", maxSplits: 1).map(String.init)
            if kv.count == 2 { values[kv[0]] = kv[1] }
        }
        XCTAssertNil(values["error"], "中ボタンの「\(command)」ができなかった：\(result)")
        return values
    }

    /// 中ボタンでドラッグ：下へ 80 点動かすと 0.2 秒ごとに 9 行（原版 AutoScrollOnTimer：80 / 8 - 1）下へ、放すと終わる。
    /// クリック：押して放すと始まり、上へ動かすと上へ、もう一度クリックで終わる。キーを押しても終わる
    func testAutoScrollMiddleButton() {
        let board = NSPasteboard(name: NSPasteboard.Name("jp.sakura-editor.uitesting"))
        board.clearContents()
        board.setString((1...200).map { "line \($0)" }.joined(separator: "\n"), forType: .string)
        key("v", .command)
        XCTAssertTrue(waitFor { self.normalizedText.hasPrefix("line 1\n") && self.normalizedText.hasSuffix("line 200") }, "200 行")
        key(XCUIKeyboardKey.upArrow.rawValue, .command)	// ファイルの先頭
        let window = app.windows.firstMatch

        // ドラッグ
        let began = Date()
        let start = middleButton("down 0 80")
        XCTAssertEqual(start["mode"], "2", "動かしたらオートスクロール")
        XCTAssertEqual(start["drag"], "1")
        XCTAssertEqual(start["marker"], "1", "開始位置の印")
        XCTAssertEqual(start["cursor"], "down", "下向きの光标")
        XCTAssertEqual(start["top"], "0")
        Thread.sleep(forTimeInterval: 1.0)
        keepScreenshot(window, "autoscroll-1-drag-down")
        let during = middleButton("move 0 80")
        let ticks = Int(during["ticks"] ?? "") ?? 0
        let top = Int(during["top"] ?? "") ?? -1
        XCTAssertGreaterThanOrEqual(ticks, 2, "0.2 秒ごと")
        XCTAssertLessThanOrEqual(ticks, Int(Date().timeIntervalSince(began) / 0.2) + 1, "0.2 秒ごと（遅い機械では、ここまでに 2 秒近くかかる）")
        XCTAssertEqual(top, ticks * 9, "1 回 9 行")
        let released = middleButton("up")
        XCTAssertEqual(released["mode"], "0", "ドラッグは放すと終わる")
        XCTAssertEqual(released["marker"], "0")
        Thread.sleep(forTimeInterval: 0.5)
        XCTAssertEqual(middleButton("move 0 80")["top"], released["top"], "終わったら動かない")

        // クリック
        let click = middleButton("click")
        XCTAssertEqual(click["mode"], "2", "クリックで始まる")
        XCTAssertEqual(click["drag"], "0")
        let topBefore = Int(click["top"] ?? "") ?? -1
        _ = middleButton("move 0 -40")	// 40 / 8 - 1 = 4 行ずつ上へ
        Thread.sleep(forTimeInterval: 0.5)
        keepScreenshot(window, "autoscroll-2-click-up")
        let moved = middleButton("move 0 -40")
        let topAfter = Int(moved["top"] ?? "") ?? -1
        XCTAssertEqual(moved["cursor"], "up", "上向きの光标")
        XCTAssertLessThan(topAfter, topBefore, "上へ")
        XCTAssertEqual((topBefore - topAfter) % 4, 0, "1 回 4 行：\(topBefore) → \(topAfter)")
        let clickedAgain = middleButton("click")
        XCTAssertEqual(clickedAgain["mode"], "0", "もう一度クリックで終わる")

        // キーで終わる
        XCTAssertEqual(middleButton("click")["mode"], "2")
        key(XCUIKeyboardKey.rightArrow.rawValue)
        XCTAssertEqual(middleButton("move 0 0")["mode"], "0", "キーを押すと終わる")
    }

    // MARK: - 1.0.2：トラックパッドのピンチで拡大・縮小

    /// 右下の倍率（ステータスバーに見えている文字）
    private var zoomText: String {
        (app.windows.firstMatch.staticTexts["statusBar.zoom"].value as? String ?? "").trimmingCharacters(in: .whitespaces)
    }

    /// 編集区をピンチで拡大・縮小する：右下の倍率が（指を動かしている間も）変わる、行番号・ルーラーも一緒に大きくなる、
    /// 拡大したまま入力できる、つまむと 100 % に戻る。截图「pinch-」は見え方の確認用
    func testPinchZoom() {
        let board = NSPasteboard(name: NSPasteboard.Name("jp.sakura-editor.uitesting"))
        board.clearContents()
        board.setString((1...200).map { "\($0)行目：拡大の確認 The quick brown fox jumps over the lazy dog. 吾輩は猫である。名前はまだ無い。" }
            .joined(separator: "\n"), forType: .string)
        key("v", .command)
        XCTAssertTrue(waitFor { self.normalizedText.hasSuffix("名前はまだ無い。") }, "200 行")
        key(XCUIKeyboardKey.upArrow.rawValue, .command)	// ファイルの先頭
        let window = app.windows.firstMatch
        XCTAssertTrue(waitFor { self.zoomText == "100 %" }, "始めは 100 %：\(zoomText)")
        keepScreenshot(window, "pinch-1-100")

        // スクロール中の小さな揺れでは変わらない
        XCTAssertEqual(middleButton("pinch 0.03 -0.02 0.04 -0.01")["zoom"], "100")

        // 指を離す前：倍率はもう変わっている
        let grow = Array(repeating: "0.05", count: 16).joined(separator: " ")
        let holding = middleButton("hold \(grow)")
        XCTAssertEqual(holding["zoom"], "198", "1.05^16 ÷ 1.1")
        XCTAssertEqual(holding["status"], "198%")
        XCTAssertTrue(waitFor { self.zoomText == "198 %" }, "見えている倍率：\(zoomText)")
        Thread.sleep(forTimeInterval: 0.3)
        keepScreenshot(window, "pinch-2-holding-198")
        let released = middleButton("pinch 0.01")
        XCTAssertEqual(released["zoom"], "200")
        Thread.sleep(forTimeInterval: 0.5)
        XCTAssertEqual(zoomText, "200 %")
        keepScreenshot(window, "pinch-3-released-200")

        // すべて選択：行の間に線が見えない
        key("a", .command)
        Thread.sleep(forTimeInterval: 0.3)
        keepScreenshot(window, "pinch-4-selected")

        // 拡大したまま入力
        key(XCUIKeyboardKey.upArrow.rawValue, .command)
        app.typeText("ZOOM")
        XCTAssertTrue(waitFor { self.normalizedText.hasPrefix("ZOOM1行目") }, "拡大したまま入力")
        XCTAssertEqual(zoomText, "200 %", "入力しても倍率は変わらない")
        keepScreenshot(window, "pinch-5-typed")

        // 500 % で止まる
        XCTAssertEqual(middleButton("pinch " + Array(repeating: "0.05", count: 40).joined(separator: " "))["zoom"], "500")
        XCTAssertTrue(waitFor { self.zoomText == "500 %" }, zoomText)
        Thread.sleep(forTimeInterval: 0.3)
        keepScreenshot(window, "pinch-6-500")

        // つまむと 100 % で止まる
        XCTAssertEqual(middleButton("pinch " + Array(repeating: "-0.05", count: 60).joined(separator: " "))["zoom"], "100")
        XCTAssertTrue(waitFor { self.zoomText == "100 %" }, zoomText)
        Thread.sleep(forTimeInterval: 0.3)
        keepScreenshot(window, "pinch-7-back-100")
    }

    // MARK: - 第 50 步：真的日文・中文输入法（只在用户的 Mac 上）

    private static let japaneseInputSource = "com.apple.inputmethod.Kotoeri.RomajiTyping.Japanese"
    private static let chineseInputSource = "com.apple.inputmethod.SCIM.ITABC"

    private func currentInputSourceID() -> String? {
        guard let source = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue(),
              let ptr = TISGetInputSourceProperty(source, kTISPropertyInputSourceID) else { return nil }
        return Unmanaged<CFString>.fromOpaque(ptr).takeUnretainedValue() as String
    }

    private func inputSourceEnabled(_ id: String) -> Bool {
        let filter = [kTISPropertyInputSourceID as String: id] as CFDictionary
        let list = TISCreateInputSourceList(filter, false)?.takeRetainedValue() as? [TISInputSource] ?? []
        return !list.isEmpty
    }

    /// 编辑区用这个输入法启动 App，打开测试用的文件，光标放在末尾。
    /// 输入法没有启用时跳过（GitHub 的机器上没有启用日文・中文输入法；不替用户启用）。
    /// 测试结束时切回开始时的输入法（run-tests.sh 结束时也会再确认一次）
    private func launchWithInputSource(_ id: String, home: String, file: String) throws -> (XCUIElement, XCUIElement) {
        // 窗口和编辑区每次重新找（输入法切换时辅助功能的元素会重建，一直用最初找到的元素会找不到）
        try XCTSkipUnless(inputSourceEnabled(id), "没有启用输入法 \(id)")
        imeFile = file
        let saved = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue()
        addTeardownBlock { if let saved { TISSelectInputSource(saved) } }
        app.terminate()
        app = XCUIApplication()
        app.launchArguments = ["-SakuraUITesting", "YES", "-ApplePersistenceIgnoreState", "YES", "-AppleLanguages", "(ja)",
                               "-SakuraUITestingHome", home, "-SakuraUITestingOpenFile", file,
                               "-SakuraUITestingInputSource", id]
        app.launch()
        let window = documentWindow(app, file)
        XCTAssertTrue(window.waitForExistence(timeout: 10), "テスト用のファイル")
        XCTAssertTrue(waitFor { self.currentInputSourceID() == id }, "编辑区换成了 \(id)（现在是 \(currentInputSourceID() ?? "?")）")
        // 光标移到文件末尾（⌘↓：ファイルの最後に移動）。键盘输入给 App（编辑区是输入对象）
        app.typeKey(XCUIKeyboardKey.downArrow.rawValue, modifierFlags: .command)
        return (documentWindow(app, file), documentWindow(app, file).textViews["editor"])
    }

    /// 经过输入法按键。XCUIApplication.typeText 把文字直接交给 App，输入法收不到；用 CGEvent 发送又要「辅助功能」的权限。
    /// 所以把要按的键写到测试专用的剪贴板，App（UITesting.swift）看到后一个一个做成按键的事件，
    /// 像普通的按键一样交给输入法。App 按完后清空剪贴板
    private var lastKeysResult = ""
    private func pressKeys(_ keys: String) {
        let board = NSPasteboard(name: NSPasteboard.Name("jp.sakura-editor.uitesting.keys"))
        board.clearContents()
        board.setString(keys, forType: .string)
        XCTAssertTrue(waitFor(timeout: 15) { board.string(forType: .string)?.hasPrefix("DONE") == true }, "App 按完了「\(keys)」")
        lastKeysResult = board.string(forType: .string) ?? ""
        print("按键「\(keys)」：\(lastKeysResult)")
    }

    /// 输入法的测试的文件（编辑区每次按窗口的标题重新找）
    private var imeFile = ""
    private var imeEditor: XCUIElement { documentWindow(app, imeFile).textViews["editor"] }
    private func marked(_ editor: XCUIElement) -> String { imeEditor.placeholderValue ?? "" }
    private func value(_ editor: XCUIElement) -> String { imeEditor.value as? String ?? "" }

    /// 保存（Cmd+S）后用 App 重新打开，确认文字与保存前相同
    private func saveAndReopen(_ window: XCUIElement, home: String, file: String, expected: String) throws {
        app.typeKey("s", modifierFlags: .command)
        XCTAssertTrue(waitFor { !window.title.contains("(更新)") }, "保存した：\(window.title)")
        let url = try XCTUnwrap(appTestFile(home: home, file), "App の一時フォルダーのファイル")
        XCTAssertEqual(contentInApp(url), expected, "保存して開き直しても同じ")
    }

    /// 贴付：测试专用的剪贴板放中日文混合的文字，Cmd+V
    private static let pastedCJK = "繁體中文・简体中文、ひらがな・カタカナ（全角）𠮷"
    private func pasteCJK(_ editor: XCUIElement) {
        let board = NSPasteboard(name: NSPasteboard.Name("jp.sakura-editor.uitesting"))
        board.clearContents()
        board.setString(Self.pastedCJK, forType: .string)
        app.typeKey("v", modifierFlags: .command)
    }

    /// 回车确定。从预测候选里选了时，第一次回车只关候选窗口（还是未确定），再按一次才确定
    private func commitJapanese() {
        pressKeys("\r")
        if !waitFor(timeout: 2, { self.marked(self.imeEditor).isEmpty }) { pressKeys("\r") }
    }

    /// 日文（ローマ字入力）：nihongo → にほんご（未确定，文档不变）→ 空格转换（候选，以「日本語」开头）→ 回车确定。
    /// Esc 取消、长句的转换、贴付中日文、保存后重新打开
    func testJapaneseInputMethod() throws {
        let home = "ime-ja-\(UUID().uuidString.prefix(8))", file = "ime-ja.txt"
        let (window, editor) = try launchWithInputSource(Self.japaneseInputSource, home: home, file: file)
        var expected = Self.testFileContent

        pressKeys("nihongo")
        XCTAssertTrue(waitFor { !self.marked(editor).isEmpty }, "未确定文字（\(lastKeysResult)）")
        XCTAssertTrue(["にほんご", "日本語"].contains(marked(editor)), "未确定文字：\(marked(editor))（ライブ変換のときは漢字）")
        XCTAssertEqual(value(editor), expected, "未确定文字不进文档")
        keepScreenshot(window, "ime-ja-1-marked")
        // 空格：ライブ変換时选预测候选的第一个（例：「日本語訳」「にほんご」），不是时转换成「日本語」
        pressKeys(" ")
        // 预测候选的顺序随输入法的学习而变：以「日本語」开头的候选或「にほんご」都算
        XCTAssertTrue(waitFor { let m = self.marked(editor); return m.hasPrefix("日本語") || m == "にほんご" }, "空格转换：\(marked(editor))")
        let converted = marked(editor)
        keepScreenshot(window, "ime-ja-2-convert")
        commitJapanese()
        expected += converted
        XCTAssertTrue(waitFor { self.value(editor) == expected }, "回车确定：\(value(editor))")
        XCTAssertEqual(marked(editor), "")
        XCTAssertTrue(window.title.contains("(更新)"))

        // Esc：输入中取消，文档不变
        pressKeys("tesuto")
        XCTAssertTrue(waitFor { !self.marked(editor).isEmpty }, "未确定文字：\(marked(editor))（\(lastKeysResult)）")
        pressKeys("\u{1B}")
        if !waitFor(timeout: 2, { self.marked(editor).isEmpty }) {
            pressKeys("\u{1B}")	// 変換中は 1 回目で読みに戻る
        }
        XCTAssertTrue(waitFor { self.marked(editor).isEmpty }, "Esc で取消：\(marked(editor))")
        XCTAssertEqual(value(editor), expected, "取消しても文档不变")

        // 改行（未确定文字が無いときの回车はアプリに届く）して長い文：文節に分かれて変換される
        pressKeys("\r")
        XCTAssertTrue(waitFor { self.value(editor).hasSuffix(converted + "\n") || self.value(editor).hasSuffix(converted + "\r\n") }, "改行")
        pressKeys("kyouhaiitenkidesu")
        XCTAssertTrue(waitFor { !self.marked(editor).isEmpty })
        pressKeys(" ")
        XCTAssertTrue(waitFor { let m = self.marked(editor); return m.contains("天気") || m.contains("てんき") }, "長い文の変換：\(marked(editor))")
        keepScreenshot(window, "ime-ja-3-sentence")
        commitJapanese()
        XCTAssertTrue(waitFor { self.marked(editor).isEmpty && (self.value(editor).contains("天気") || self.value(editor).contains("てんき")) }, "確定：\(value(editor))")
        let sentence = value(editor).components(separatedBy: .newlines).last ?? ""
        // 予測候補の学習で表記が変わることがある（「ですね」が付く、かなのまま等）
        XCTAssertTrue((sentence.hasPrefix("今日") || sentence.hasPrefix("きょう")) && (sentence.contains("天気") || sentence.contains("てんき")), "長い文：\(sentence)")

        // 貼り付け
        pasteCJK(editor)
        XCTAssertTrue(waitFor { self.value(editor).hasSuffix(Self.pastedCJK) }, "貼り付け：\(value(editor))")
        keepScreenshot(window, "ime-ja-4-pasted")

        try saveAndReopen(window, home: home, file: file, expected: value(editor))
    }

    /// 第 57 步：日文输入法下的「編集」>「再変換」。命令只选中再変換的范围，不删文字、不出未确定文字
    /// （以前命令发出的「かな」键被输入法当作空确定，把选中的文字删掉了）。
    /// 输入法开始再変換要用户按 ⌃⇧R：测试发的按键输入法不当作再変換（macOS 26），这一部分由单元测试
    /// ConvertCommandTests.testKotoeriReconversionSequenceIsOneUndo 按实机的顺序确认
    func testReconvertCommandWithJapaneseInput() throws {
        let home = "ime-reconv-\(UUID().uuidString.prefix(8))", file = "ime-reconv.txt"
        let (window, editor) = try launchWithInputSource(Self.japaneseInputSource, home: home, file: file)
        pressKeys("kanji")
        XCTAssertTrue(waitFor { !self.marked(editor).isEmpty }, "未确定文字（\(lastKeysResult)）")
        pressKeys(" ")
        XCTAssertTrue(waitFor { let m = self.marked(editor); return m.hasPrefix("漢字") || m.hasPrefix("感じ") || m == "かんじ" }, "转换：\(marked(editor))")
        let converted = marked(editor)
        commitJapanese()
        let expected = Self.testFileContent + converted
        XCTAssertTrue(waitFor { self.value(editor) == expected }, "确定：\(value(editor))")
        // 确定的文字用 Shift+← 选中
        for _ in 0..<(converted as NSString).length {
            app.typeKey(XCUIKeyboardKey.leftArrow.rawValue, modifierFlags: .shift)
        }
        let menu = app.menuBars.menuBarItems["編集"]
        menu.click()
        XCTAssertTrue(menu.menuItems["再変換"].exists, "「編集」>「再変換」")
        menu.menuItems["再変換"].click()
        // 命令之后文字不变、没有未确定文字
        XCTAssertFalse(waitFor(timeout: 2) { self.value(editor) != expected || !self.marked(editor).isEmpty },
                       "再変換の命令で文字が消えない：\(value(editor))／未确定：\(marked(editor))")
        keepScreenshot(window, "ime-ja-reconvert-selected")
        XCTAssertEqual(value(editor), expected)
    }

    /// 中文（简体拼音）：zhongwen → 拼音（未确定，文档不变）→ 空格选第一个候选「中文」。
    /// Esc 取消、数字键选候选、贴付中日文、保存后重新打开
    func testChineseInputMethod() throws {
        let home = "ime-zh-\(UUID().uuidString.prefix(8))", file = "ime-zh.txt"
        let (window, editor) = try launchWithInputSource(Self.chineseInputSource, home: home, file: file)
        var expected = Self.testFileContent

        pressKeys("zhongwen")
        XCTAssertTrue(waitFor { !self.marked(editor).isEmpty }, "未确定文字（\(lastKeysResult)）")
        let pinyin = marked(editor).filter { $0.isLetter && $0.isASCII }
        XCTAssertEqual(pinyin, "zhongwen", "未确定文字是拼音：\(marked(editor))")
        XCTAssertEqual(value(editor), expected, "未确定文字不进文档")
        keepScreenshot(window, "ime-zh-1-candidates")
        pressKeys(" ")
        expected += "中文"
        XCTAssertTrue(waitFor { self.value(editor) == expected }, "空格选第一个候选：\(value(editor))")
        XCTAssertEqual(marked(editor), "")

        // Esc：输入中取消
        pressKeys("ceshi")
        XCTAssertTrue(waitFor { !self.marked(editor).isEmpty })
        pressKeys("\u{1B}")
        XCTAssertTrue(waitFor { self.marked(editor).isEmpty }, "Esc で取消：\(marked(editor))")
        XCTAssertEqual(value(editor), expected, "取消しても文档不变")

        // 数字键选候选：nihao → 1「你好」
        pressKeys("nihao")
        XCTAssertTrue(waitFor { !self.marked(editor).isEmpty })
        pressKeys("1")
        expected += "你好"
        XCTAssertTrue(waitFor { self.value(editor) == expected }, "数字键选候选：\(value(editor))")
        keepScreenshot(window, "ime-zh-2-committed")

        // 貼り付け
        pasteCJK(editor)
        expected += Self.pastedCJK
        XCTAssertTrue(waitFor { self.value(editor) == expected }, "貼り付け：\(value(editor))")
        keepScreenshot(window, "ime-zh-3-pasted")

        try saveAndReopen(window, home: home, file: file, expected: expected)
    }

    // MARK: - 第 59 步：コピーの各種・文件操作

    private var testPasteboard: NSPasteboard { NSPasteboard(name: NSPasteboard.Name("jp.sakura-editor.uitesting")) }

    /// メニュー（トップ → 必要ならサブメニュー → 項目）をクリック
    private func clickMenu(_ app: XCUIApplication, _ path: [String], file: StaticString = #filePath, line: UInt = #line) {
        let top = app.menuBars.menuBarItems[path[0]]
        top.click()
        var current: XCUIElement = top
        for (i, title) in path.dropFirst().enumerated() {
            let item = current.menuItems[title]
            XCTAssertTrue(item.waitForExistence(timeout: 3), "メニュー \(path[0...(i + 1)])", file: file, line: line)
            if i + 2 < path.count {
                item.hover()
            } else {
                XCTAssertTrue(item.isEnabled, "メニュー \(path) が使える", file: file, line: line)
                item.click()
            }
            current = item
        }
    }

    private func menuEnabled(_ app: XCUIApplication, _ path: [String]) -> Bool {
        let top = app.menuBars.menuBarItems[path[0]]
        top.click()
        var current: XCUIElement = top
        for title in path.dropFirst().dropLast() {
            current = current.menuItems[title]
            current.hover()
        }
        let item = current.menuItems[path.last!]
        _ = item.waitForExistence(timeout: 3)
        let enabled = item.isEnabled
        app.typeKey(XCUIKeyboardKey.escape.rawValue, modifierFlags: [])
        if path.count > 2 { app.typeKey(XCUIKeyboardKey.escape.rawValue, modifierFlags: []) }
        return enabled
    }

    private func clipboardText() -> String {
        (testPasteboard.string(forType: .string) ?? "").replacingOccurrences(of: "\r\n", with: "\n")
    }

    /// 編集 > CRLF改行でコピー・高度な操作 > 選択範囲内全行行番号付きコピー・色付きHTMLコピー、ヘルプ > キー割り当て一覧をコピー。
    /// 文書は変わらない。無題ではパス名のコピー・ブラウズ・同名のヘッダーを開くは使えない
    func testCopyCommandsFromMenu() {
        editor.typeText("abc\ndef\nghi")
        let typed = text
        key("a", .command)
        testPasteboard.clearContents()
        clickMenu(app, ["編集", "CRLF改行でコピー"])
        XCTAssertTrue(waitFor { self.testPasteboard.string(forType: .string) == "abc\r\ndef\r\nghi" }, "CRLF：\(clipboardText())")
        clickMenu(app, ["編集", "折り返し位置に改行をつけてコピー"])
        XCTAssertTrue(waitFor { self.clipboardText() == "abc\ndef\nghi\n" }, "折り返し・最後の行に改行：\(clipboardText())")
        clickMenu(app, ["編集", "高度な操作", "選択範囲内全行行番号付きコピー"])
        XCTAssertTrue(waitFor { self.clipboardText() == "  1:abc\n  2:def\n  3:ghi\n" }, "行番号付き：\(clipboardText())")
        clickMenu(app, ["編集", "高度な操作", "選択範囲内全行引用符付きコピー"])
        XCTAssertTrue(waitFor { self.clipboardText() == "> abc\n> def\n> ghi\n" }, "引用符付き：\(clipboardText())")
        clickMenu(app, ["編集", "高度な操作", "選択範囲内色付きHTMLコピー"])
        XCTAssertTrue(waitFor { self.clipboardText().hasPrefix("<pre style=\"background-color:#") }, "HTML の源码：\(clipboardText())")
        let html = testPasteboard.data(forType: .html).flatMap { String(data: $0, encoding: .utf8) } ?? ""
        XCTAssertTrue(html.contains("<!--StartFragment -->") && html.contains("abc"), "public.html：\(html)")
        clickMenu(app, ["ヘルプ", "キー割り当て一覧をコピー"])
        XCTAssertTrue(waitFor { self.clipboardText().contains("\n") && self.clipboardText().contains("Ctrl+") }, "キー割り当て一覧")
        XCTAssertEqual(text, typed, "コピーで文書は変わらない")
        XCTAssertFalse(menuEnabled(app, ["編集", "高度な操作", "このファイルのパス名とカーソル位置をコピー"]), "無題")
        XCTAssertFalse(menuEnabled(app, ["ファイル", "ブラウズ"]), "無題")
        XCTAssertFalse(menuEnabled(app, ["検索", "同名のC/C++ヘッダー(ソース)を開く"]), "無題")
        XCTAssertTrue(menuEnabled(app, ["ファイル", "編集の全終了"]))
    }

    /// 第 59 步：沙盒の App で、沙盒の外のフォルダーのファイル（開くパネルで開いた C++ のソース）について
    /// 同名のC/C++ヘッダー(ソース)を開く（フォルダーの許可を求める → 許可 → ヘッダーが開く → タグジャンプバック）、
    /// このファイルのパス名とカーソル位置をコピー、ブラウズ（テキストエディットで開く）、ファイルの場所を開く（访达）、
    /// 編集の全終了（窓口は全部閉じて App も終わる）
    func testSandboxedFileOperations() throws {
        guard let appPath = ProcessInfo.processInfo.environment["SAKURA_SANDBOX_APP"] else {
            throw XCTSkip("只在 macos/tools/run-tests.sh 里运行")
        }
        app.terminate()
        let appURL = URL(fileURLWithPath: appPath)
        // 前の失敗（XCUITest の例外で defer が動かない）で残ったフォルダーも消す
        let home = URL(fileURLWithPath: NSHomeDirectory())
        for old in (try? FileManager.default.contentsOfDirectory(atPath: home.path)) ?? [] where old.hasPrefix("SakuraMacUITest-") {
            try? FileManager.default.removeItem(at: home.appendingPathComponent(old))
        }
        let dir = home.appendingPathComponent("SakuraMacUITest-\(UUID().uuidString.prefix(6))")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        let source = dir.appendingPathComponent("shape.cpp")
        try "#include \"shape.h\"\nint area();\n".write(to: source, atomically: true, encoding: .utf8)
        try "struct Shape;\n".write(to: dir.appendingPathComponent("shape.h"), atomically: true, encoding: .utf8)

        // テキストエディット（ブラウズの代わり）は、最初から動いていなければ最後に終わらせる
        let textEdit = XCUIApplication(bundleIdentifier: "com.apple.TextEdit")
        // 窓口のないまま長く動いているテキストエディットは開く処理が詰まり、XCUITest からも見えなくなることがある
        // （「a session already exists」「Application com.apple.TextEdit is not running」）。XCUITest の windows は読めないので、
        // プロセスと画面の窓口（CGWindowList。最小化した窓口も数える）で調べ、窓口がない（開いている文書がない）ときだけ
        // 終了して起動し直させる。窓口があればユーザーの文書なので触らない
        for running in NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.TextEdit") {
            let windows = (CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]) ?? []
            // ユーザーの文書を閉じないように、どちらかで窓口が見つかれば（または分からなければ）終了しない：
            // (1) CGWindowList：layer 0 で文書の大きさの窓口（隠した・最小化した・別のデスクトップの窓口も大きさは残る）。
            //     文書がなくても画面の外に、高さ 30 の透明な窓口と開く・保存パネル用の (0,550) 500×500 の窓口がある。
            //     タイトルは画面収録の権限がないと読めないので使わない
            let cgHasWindow = windows.contains {
                guard ($0[kCGWindowOwnerPID as String] as? Int32) == running.processIdentifier, ($0[kCGWindowLayer as String] as? Int) == 0,
                      let bounds = $0[kCGWindowBounds as String] as? [String: Any],
                      let x = bounds["X"] as? Double, let y = bounds["Y"] as? Double,
                      let width = bounds["Width"] as? Double, let height = bounds["Height"] as? Double else { return false }
                if x == 0 && y == 550 && width == 500 && height == 500 { return false }
                return width > 100 && height > 100
            }
            // (2) アクセシビリティ：窓口の数（隠したアプリでも読める）。読めなければ CGWindowList だけで判断する
            //     （状態のおかしいテキストエディットは読めないことがある）
            var value: CFTypeRef?
            let axResult = AXUIElementCopyAttributeValue(AXUIElementCreateApplication(running.processIdentifier), kAXWindowsAttribute as CFString, &value)
            let axHasWindow = axResult == .success && ((value as? [AXUIElement])?.isEmpty == false)
            let hasWindow = cgHasWindow || axHasWindow
            if hasWindow { continue }
            running.terminate()
            if !waitFor(timeout: 10, { running.isTerminated }) { running.forceTerminate() }
            _ = waitFor(timeout: 5) { running.isTerminated }
        }
        // XCUIApplication.state は終了直後に古いことがあるのでプロセスで調べる
        let textEditWasRunning = !NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.TextEdit").isEmpty
        let finder = XCUIApplication(bundleIdentifier: "com.apple.finder")

        app = XCUIApplication(url: appURL)
        app.launchArguments = ["-SakuraUITesting", "YES", "-ApplePersistenceIgnoreState", "YES", "-AppleLanguages", "(ja)",
                               "-SakuraUITestingHome", "fileops-\(UUID().uuidString)", "-SakuraUITestingBrowser", "com.apple.TextEdit"]
        app.launch()
        XCTAssertTrue(editor.waitForExistence(timeout: 10), "无题窗口")
        // 開くパネルでソースを開く（ファイルだけの許可。フォルダーは読めない）
        app.typeKey("o", modifierFlags: .command)
        let panel = openPanel(of: app)
        let savedInputSource = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue()
        if let ascii = TISCopyCurrentASCIICapableKeyboardInputSource()?.takeRetainedValue() {
            TISSelectInputSource(ascii)
        }
        panel.typeKey("g", modifierFlags: [.command, .shift])
        sleep(1)
        panel.typeText(source.path + "\n")
        sleep(1)
        let openButton = app.buttons.matching(NSPredicate(format: "title IN %@ OR label IN %@", ["開く", "Open"], ["開く", "Open"])).firstMatch
        if openButton.waitForExistence(timeout: 5) {
            openButton.click()
        } else {
            panel.typeKey(XCUIKeyboardKey.return.rawValue, modifierFlags: [])
        }
        if let savedInputSource { TISSelectInputSource(savedInputSource) }
        let sourceWindow = documentWindow(app, "shape.cpp")
        XCTAssertTrue(sourceWindow.waitForExistence(timeout: 10), "ソースを開いた")
        let sourceEditor = sourceWindow.textViews["editor"]
        sourceEditor.typeKey(XCUIKeyboardKey.downArrow.rawValue, modifierFlags: [])
        sourceEditor.typeKey(XCUIKeyboardKey.rightArrow.rawValue, modifierFlags: [])
        sourceEditor.typeKey(XCUIKeyboardKey.rightArrow.rawValue, modifierFlags: [])

        // このファイルのパス名とカーソル位置をコピー
        clickMenu(app, ["編集", "高度な操作", "このファイルのパス名とカーソル位置をコピー"])
        XCTAssertTrue(waitFor { self.testPasteboard.string(forType: .string) == source.path + " (2,3): " }, "パス名とカーソル位置：\(clipboardText())")

        // 同名のC/C++ヘッダー(ソース)を開く：フォルダーの許可を求められる → 許可 → ヘッダー
        clickMenu(app, ["検索", "同名のC/C++ヘッダー(ソース)を開く"])
        let allow = app.buttons.matching(NSPredicate(format: "title IN %@ OR label IN %@", ["許可"], ["許可"])).firstMatch
        XCTAssertTrue(allow.waitForExistence(timeout: 10), "フォルダーの許可を求める対話框")
        // 対話框（パネル）を撮る。最初に見せるのはソースのフォルダー（パネルの場所のポップアップ等にフォルダー名）
        let allowPredicate = NSPredicate(format: "title == %@ OR label == %@", "許可", "許可")
        let permissionPanel = ([app.sheets.firstMatch, app.dialogs.firstMatch] + app.windows.allElementsBoundByIndex.filter { !$0.title.hasPrefix("shape.") })
            .first(where: { $0.exists && $0.buttons.matching(allowPredicate).count > 0 }) ?? app.windows.firstMatch
        let folderName = dir.lastPathComponent
        XCTAssertTrue(waitFor(timeout: 5) {
            permissionPanel.descendants(matching: .any).matching(NSPredicate(format: "value == %@ OR title == %@ OR label == %@", folderName, folderName, folderName)).count > 0
        }, "許可のパネルはソースのフォルダー（\(folderName)）を見せる")
        keepScreenshot(permissionPanel, "open-h-from-c-1-permission")
        allow.click()
        let headerWindow = documentWindow(app, "shape.h")
        XCTAssertTrue(headerWindow.waitForExistence(timeout: 10), "ヘッダーを開いた")
        XCTAssertEqual(headerWindow.textViews["editor"].value as? String, "struct Shape;\n")
        keepScreenshot(headerWindow, "open-h-from-c-2-header")
        // ヘッダーからは開いているソースへ（開き直さない）、タグジャンプバックでヘッダーに戻る
        clickMenu(app, ["検索", "同名のC/C++ヘッダー(ソース)を開く"])
        XCTAssertTrue(waitFor { self.app.windows.firstMatch.title.hasPrefix("shape.cpp") }, "ソースの窓口へ：\(app.windows.firstMatch.title)")
        XCTAssertEqual(app.windows.matching(NSPredicate(format: "title BEGINSWITH %@", "shape.cpp")).count, 1, "開き直さない")
        // 前に出たソースの窓口が本当にキー窓口になる（入力先がその窓口の編集区になる）のを待ってからメニューを押す。
        // 2026-12-13 の失敗の記録：1 回目の「タグジャンプバック」の直後、エラーは出ずソースが手前のまま（ヘッダーは見えない）。
        // 押し直した 3 回目で「タグジャンプバックできません」＝戻り先は 1・2 回目で取り出されていた。
        // 推定：ソースの窓口がまだキー窓口になっていないうちに押すと、ヘッダーに戻った直後に、遅れたソースのキー化が
        // ヘッダーをまた隠す（確かめられてはいない）。だからキー窓口になるまで待ち、押すのは 1 回だけ（押し直すと戻り先を余分に取り出す）
        let sourceKeyWindow = documentWindow(app, "shape.cpp")
        let focusedInSource = sourceKeyWindow.descendants(matching: .any).matching(NSPredicate(format: "hasKeyboardFocus == true")).firstMatch
        var sourceIsKey = waitFor(timeout: 5) { focusedInSource.exists && focusedInSource.identifier == "editor" }
        if !sourceIsKey {
            // まだなら、タイトルバーを押してキー窓口にする
            app.activate()
            sourceKeyWindow.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0)).withOffset(CGVector(dx: 0, dy: 12)).click()
            sourceIsKey = waitFor(timeout: 5) { focusedInSource.exists && focusedInSource.identifier == "editor" }
        }
        XCTAssertTrue(sourceIsKey, "ソースの窓口がキー窓口（入力先が編集区）")
        clickMenu(app, ["検索", "タグジャンプバック"])
        let jumpedBack = waitFor(timeout: 10) { self.app.windows.firstMatch.title.hasPrefix("shape.h") }
        XCTAssertTrue(jumpedBack, "タグジャンプバックでヘッダーへ：\(app.windows.firstMatch.title)")

        // ブラウズ：テキストエディットでヘッダーが開く。その窓口を閉じる
        clickMenu(app, ["ファイル", "ブラウズ"])
        let browsed = textEdit.windows.matching(NSPredicate(format: "title CONTAINS %@", "shape.h")).firstMatch
        XCTAssertTrue(browsed.waitForExistence(timeout: 30), "テキストエディットで開いた：\(textEdit.windows.allElementsBoundByIndex.map(\.title))")
        if browsed.exists { keepScreenshot(browsed, "browse-1-textedit") }
        // 失敗しても窓口を残さない（臨時ファイルは後で消える）
        if textEditWasRunning {
            for _ in 0..<3 where browsed.exists {
                browsed.typeKey("w", modifierFlags: .command)
                let dontSave = textEdit.buttons["保存しない"]
                if dontSave.waitForExistence(timeout: 1) { dontSave.click() }
                _ = waitFor(timeout: 3) { !browsed.exists }
            }
        } else {
            textEdit.terminate()
        }

        // ファイルの場所を開く（メインメニューにはない：ヘルプ > コマンド一覧 から）：访达にフォルダーの窓口
        app.activate()
        clickMenu(app, ["ヘルプ", "コマンド一覧"])
        let reveal = app.menuItems["ファイルの場所を開く"]
        if !reveal.waitForExistence(timeout: 2) {
            let category = app.menuItems["ファイル操作系"]
            XCTAssertTrue(category.waitForExistence(timeout: 3), "コマンド一覧の分類")
            category.hover()
        }
        XCTAssertTrue(reveal.waitForExistence(timeout: 3), "コマンド一覧のファイルの場所を開く")
        reveal.click()
        let folderWindow = finder.windows.matching(NSPredicate(format: "title == %@", dir.lastPathComponent)).firstMatch
        XCTAssertTrue(folderWindow.waitForExistence(timeout: 15), "访达にフォルダーの窓口")
        if folderWindow.exists {
            keepScreenshot(folderWindow, "reveal-1-finder")
            // 閉じるまで：⌘W が届かないと、フォルダーを消した後も、上のフォルダーの窓口がユーザーの画面に残る
            for _ in 0 ..< 3 where folderWindow.exists {
                folderWindow.typeKey("w", modifierFlags: .command)
                _ = waitFor(timeout: 3) { !folderWindow.exists }
            }
        }

        // 編集の全終了：窓口は全部閉じる（確認は「すべて閉じる」の確認の設定が既定でオフ）。最後の窓口を閉じたときと同じく App も終わる
        // （終わった App の窓口は XCUITest で数えられないので、App の状態で確かめる）
        app.activate()
        clickMenu(app, ["ファイル", "編集の全終了"])
        // XCUIApplication.state は終わった後も更新されないことがあるのでプロセスで調べる
        let sandboxID = Bundle(url: appURL)?.bundleIdentifier ?? ""
        XCTAssertFalse(sandboxID.isEmpty)
        XCTAssertTrue(waitFor(timeout: 15) { NSRunningApplication.runningApplications(withBundleIdentifier: sandboxID).isEmpty },
                      "全部の窓口を閉じて App も終わった")
    }

    // MARK: - 第 60 步：窓口の分割・ミニマップ・窓口の並べ方

    /// 見えているペイン（スクロールビュー。中のテキストビューの frame は文書全体の大きさなので位置の比較には使えない）
    private var editorPanes: [XCUIElement] {
        app.scrollViews.matching(identifier: "editorPane").allElementsBoundByIndex.filter { $0.exists && !$0.frame.isEmpty }
    }

    /// ウィンドウ > 上下に分割 → 左右に分割（4 つ）→ 左右分割の解除 → 上下分割の解除。分割バーのドラッグで位置が変わる。
    /// 一つのペインで入力すると全部のペインに出る。設定 > ミニマップの表示 で右にミニマップ、押すとその行へ。
    /// 2 つの窓口を上下に並べて表示・重ねて表示、常に手前に表示（メニューの名前が変わる）
    func testWindowSplitMiniMapAndArrange() {
        testPasteboard.clearContents()
        testPasteboard.setString((1...200).map { "line \($0)" }.joined(separator: "\n"), forType: .string)
        key("v", .command)
        XCTAssertTrue(waitFor { self.normalizedText.hasSuffix("line 200") }, "200 行")
        key(XCUIKeyboardKey.upArrow.rawValue, .command)	// ファイルの先頭
        let window = app.windows.firstMatch

        // 上下に分割
        clickMenu(app, ["ウィンドウ", "上下に分割"])
        XCTAssertTrue(waitFor { self.editorPanes.count == 2 }, "上下に 2 つ：\(editorPanes.count)")
        var panes = editorPanes.sorted { $0.frame.minY < $1.frame.minY }
        XCTAssertEqual(panes[0].frame.minX, panes[1].frame.minX, accuracy: 1, "左端が同じ")
        XCTAssertEqual(panes[0].frame.width, panes[1].frame.width, accuracy: 1, "幅が同じ")
        XCTAssertLessThanOrEqual(panes[0].frame.maxY, panes[1].frame.minY + 1, "上下に重ならない")
        XCTAssertEqual(panes[1].frame.minY - panes[0].frame.maxY, 3, accuracy: 1.5, "分割バーは 3 点")
        keepScreenshot(window, "split-1-vertical")

        // 分割バーを上へドラッグ：上のペインが低くなる
        let topHeight = panes[0].frame.height
        let bar = window.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: panes[0].frame.midX - window.frame.minX, dy: panes[0].frame.maxY + 1.5 - window.frame.minY))
        // macOS の XCUICoordinate.press(forDuration:thenDragTo:) は App にマウスの事件を送らないので click(forDuration:thenDragTo:) を使う
        bar.click(forDuration: 0.5, thenDragTo: bar.withOffset(CGVector(dx: 0, dy: -80)))
        let paneArea = app.descendants(matching: .any)["EditorPaneArea"].firstMatch
        XCTAssertTrue(waitFor { (self.editorPanes.sorted { $0.frame.minY < $1.frame.minY }.first?.frame.height ?? 0) < topHeight - 60 },
                      "分割バーのドラッグ：\(topHeight) → \(editorPanes.map(\.frame)) 操作：\(paneArea.exists ? (paneArea.value as? String ?? "") : "?")")
        keepScreenshot(window, "split-2-dragged")

        // 左右にも分割：4 つ
        clickMenu(app, ["ウィンドウ", "左右に分割"])
        XCTAssertTrue(waitFor { self.editorPanes.count == 4 }, "縦横に 4 つ：\(editorPanes.count)")
        keepScreenshot(window, "split-3-four")
        // メニューの名前が「解除」に
        clickMenu(app, ["ウィンドウ", "左右分割の解除"])
        XCTAssertTrue(waitFor { self.editorPanes.count == 2 }, "左右分割の解除で 2 つ")

        // 入力は全部のペインに出る
        app.typeText("ZZZ")	// 作業中のペインへ（ペインが 2 つあるので editor では探せない）
        panes = editorPanes.map { $0.textViews["editor"] }
        XCTAssertEqual(panes.count, 2)
        XCTAssertTrue(waitFor { panes.allSatisfy { ($0.value as? String ?? "").contains("ZZZ") } }, "全部のペインに入力が出る")
        clickMenu(app, ["ウィンドウ", "上下分割の解除"])
        XCTAssertTrue(waitFor { self.editorPanes.count == 1 }, "上下分割の解除で 1 つ")
        app.typeKey("z", modifierFlags: .command)

        // ミニマップ
        let settings = app.menuBars.menuBarItems["設定"]
        let miniItem = settings.menuItems.matching(NSPredicate(format: "title CONTAINS 'ミニマップ'")).firstMatch
        settings.click()
        XCTAssertTrue(miniItem.waitForExistence(timeout: 3), "設定 > ミニマップの表示")
        miniItem.click()
        let miniMap = app.scrollViews["miniMap"]
        XCTAssertTrue(miniMap.waitForExistence(timeout: 5), "ミニマップ")
        XCTAssertEqual(miniMap.frame.width, 150, accuracy: 1, "幅 150（原版の既定）")
        XCTAssertEqual(miniMap.frame.maxX, window.frame.maxX, accuracy: 1, "右端")
        XCTAssertLessThanOrEqual(editorPanes.first?.frame.maxX ?? .infinity, miniMap.frame.minX + 1, "編集区の右")
        keepScreenshot(window, "minimap-1-shown")
        let rowCol = app.staticTexts["statusBar.rowCol"]
        miniMap.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5)).click()
        XCTAssertTrue(waitFor { (rowCol.value as? String ?? "").hasSuffix("1 桁") && rowCol.value as? String != "    1 行    1 桁" },
                      "ミニマップを押すとその行の先頭へ：\(rowCol.value as? String ?? "")")
        keepScreenshot(window, "minimap-2-jumped")
        settings.click()
        miniItem.click()
        XCTAssertTrue(waitFor { !miniMap.exists }, "ミニマップを隠す")

        // 窓口の並べ方
        app.typeKey("n", modifierFlags: .command)
        XCTAssertTrue(waitFor { self.app.windows.count >= 2 }, "2 つ目の窓口")
        clickMenu(app, ["ウィンドウ", "上下に並べて表示"])
        let windows = app.windows.allElementsBoundByIndex.filter { $0.textViews["editor"].exists }
        XCTAssertEqual(windows.count, 2)
        XCTAssertTrue(waitFor { abs(windows[0].frame.height - windows[1].frame.height) <= 2 && abs(windows[0].frame.minX - windows[1].frame.minX) <= 1 },
                      "上下に並べて表示：\(windows.map(\.frame))")
        let sorted = windows.sorted { $0.frame.minY < $1.frame.minY }
        XCTAssertLessThanOrEqual(sorted[0].frame.maxY, sorted[1].frame.minY + 1, "重ならない：\(windows.map(\.frame))")
        keepScreenshot(sorted[0], "arrange-1-tile-top")
        clickMenu(app, ["ウィンドウ", "重ねて表示"])
        XCTAssertTrue(waitFor { abs(windows[0].frame.width - windows[1].frame.width) <= 1 && abs(windows[0].frame.minX - windows[1].frame.minX) > 10 },
                      "重ねて表示：\(windows.map(\.frame))")
        let dx = abs(windows[0].frame.minX - windows[1].frame.minX), dy = abs(windows[0].frame.minY - windows[1].frame.minY)
        XCTAssertEqual(dx, dy, accuracy: 1, "右下へ同じだけずらす")
        clickMenu(app, ["ウィンドウ", "常に手前に表示"])
        let window2 = app.menuBars.menuBarItems["ウィンドウ"]
        window2.click()
        XCTAssertTrue(window2.menuItems["常に手前を解除"].waitForExistence(timeout: 3), "常に手前の名前が変わる")
        app.typeKey(XCUIKeyboardKey.escape.rawValue, modifierFlags: [])
        clickMenu(app, ["ウィンドウ", "常に手前を解除"])
    }

    // MARK: - 第 61 步：タブとウィンドウのグループ

    /// App が返す手前の窓口のタブ（UITesting.swift の status：tabs・selected・visible）。
    /// タブバーのタブはアクセシビリティの子として出ないことがあるので App に聞く
    private func tabState() -> (tabs: Int, selected: Int, visible: Int) {
        let v = spaceCommand("status")
        return (Int(v["tabs"] ?? "") ?? -1, Int(v["selected"] ?? "") ?? -1, Int(v["visible"] ?? "") ?? -1)
    }

    private var frontTabCount: Int { tabState().tabs }
    private var selectedTab: Int { tabState().selected }
    private var visibleEditors: Int { tabState().visible }

    /// ウィンドウ > タブの操作 の項目
    private func tabMenu(_ title: String, file: StaticString = #filePath, line: UInt = #line) {
        clickMenu(app, ["ウィンドウ", "タブの操作", title], file: file, line: line)
    }

    /// タブバーを出し、窓口を 3 つにしてグループ化・タブの移動・新規グループ・次（前）のグループ・グループに移動・
    /// ウィンドウ一覧（メニュー・ポップアップ・ダイアログ）・左（右・ほか）を閉じる（保存の確認）・すべて閉じる
    func testTabGroups() {
        let settings = app.menuBars.menuBarItems["設定"]
        let tabItem = settings.menuItems.matching(NSPredicate(format: "title CONTAINS 'タブ' AND (title CONTAINS '表示' OR title CONTAINS '隠す')")).firstMatch
        settings.click()
        tabItem.click()
        XCTAssertTrue(app.descendants(matching: .any)["tabBar"].waitForExistence(timeout: 5), "タブバー")
        editor.typeText("first")
        app.typeKey("n", modifierFlags: .command)
        XCTAssertTrue(waitFor { self.frontTabCount == 2 }, "2 つ目のタブ：\(frontTabCount)")
        app.typeKey("n", modifierFlags: .command)
        XCTAssertTrue(waitFor { self.frontTabCount == 3 }, "3 つ目のタブ：\(frontTabCount)")
        XCTAssertTrue(waitFor { self.visibleEditors == 1 }, "グループ化：見える窓口は 1 つ：\(visibleEditors)")
        XCTAssertEqual(selectedTab, 2, "新しいタブは右端")
        let window = app.windows.firstMatch
        keepScreenshot(window, "tabgroup-1-three-tabs")

        // メニューの名前：グループ化しているので「グループ化を解除」（打勾）
        let windowMenu = app.menuBars.menuBarItems["ウィンドウ"]
        windowMenu.click()
        windowMenu.menuItems["タブの操作"].hover()
        XCTAssertTrue(windowMenu.menuItems["グループ化を解除"].waitForExistence(timeout: 3), "グループ化を解除")
        XCTAssertTrue(windowMenu.menuItems["このタブ以外を閉じる"].exists, "このタブ以外を閉じる（タブバーあり）")
        app.typeKey(XCUIKeyboardKey.escape.rawValue, modifierFlags: [])
        app.typeKey(XCUIKeyboardKey.escape.rawValue, modifierFlags: [])

        // タブを左に・右に移動
        tabMenu("タブを左に移動")
        XCTAssertTrue(waitFor { self.selectedTab == 1 }, "左に移動：\(selectedTab)")
        tabMenu("タブを右に移動")
        XCTAssertTrue(waitFor { self.selectedTab == 2 }, "右に移動：\(selectedTab)")

        // 新規グループ：窓口が 2 つ見える、手前はタブ 1 つ
        tabMenu("新規グループ")
        XCTAssertTrue(waitFor { self.visibleEditors == 2 }, "新規グループ：見える窓口 2 つ：\(visibleEditors)")
        XCTAssertTrue(waitFor { self.frontTabCount == 1 }, "新しいグループのタブは 1 つ：\(frontTabCount)")
        keepScreenshot(app.windows.firstMatch, "tabgroup-2-separated")
        // 次のグループ：元のグループ（タブ 2 つ）が手前
        tabMenu("次のグループ")
        XCTAssertTrue(waitFor { self.frontTabCount == 2 }, "次のグループ：\(frontTabCount)")
        tabMenu("前のグループ")
        XCTAssertTrue(waitFor { self.frontTabCount == 1 }, "前のグループ：\(frontTabCount)")
        // 次のグループに移動：一つのグループに戻る（右端）
        tabMenu("次のグループに移動")
        XCTAssertTrue(waitFor { self.frontTabCount == 3 && self.visibleEditors == 1 },
                      "次のグループに移動：タブ \(frontTabCount)、窓口 \(visibleEditors)")
        XCTAssertEqual(selectedTab, 2, "移動したタブは右端")

        // ウィンドウ > ウィンドウ一覧：隠れているタブも含めて 3 つ、今の窓口に打勾
        windowMenu.click()
        windowMenu.menuItems["ウィンドウ一覧"].hover()
        let listItems = windowMenu.menuItems.matching(NSPredicate(format: "title MATCHES '^[1-9] .*'"))
        XCTAssertTrue(waitFor { listItems.count == 3 }, "ウィンドウ一覧に 3 つ：\(listItems.count)")
        app.typeKey(XCUIKeyboardKey.escape.rawValue, modifierFlags: [])
        app.typeKey(XCUIKeyboardKey.escape.rawValue, modifierFlags: [])

        // ウィンドウ一覧表示（ダイアログ）
        windowMenu.click()
        windowMenu.menuItems.matching(NSPredicate(format: "title BEGINSWITH 'ウィンドウ一覧表示'")).firstMatch.click()
        // NSPanel は Dialog として出る（app.windows では見つからない）
        let dialog = app.dialogs["WindowListDialog"]
        XCTAssertTrue(dialog.waitForExistence(timeout: 5), "ウィンドウ一覧ダイアログ")
        XCTAssertEqual(dialog.title, "ウィンドウ一覧")
        let rows = dialog.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'WindowList.check.'"))
        XCTAssertTrue(waitFor { rows.count == 3 }, "一覧に 3 つ：\(rows.count)")
        keepScreenshot(dialog, "tabgroup-3-winlist-dialog")
        button(in: dialog, ["OK"], or: 0).click()
        XCTAssertTrue(waitFor { !dialog.exists }, "OK で閉じる")

        // 左をすべて閉じる：最初の窓口（変更あり）で保存の確認 → 保存しない
        let editors = { self.app.windows.firstMatch.textViews["editor"] }
        XCTAssertTrue(waitFor { self.selectedTab == 2 })
        tabMenu("タブを左に移動")	// 今のタブ（右端）を 2 番目へ。左は最初の窓口（変更あり）だけ
        XCTAssertTrue(waitFor { self.selectedTab == 1 }, "2 番目のタブ：\(selectedTab)")
        tabMenu("左をすべて閉じる")
        let sheet = app.sheets.firstMatch
        XCTAssertTrue(sheet.waitForExistence(timeout: 5), "変更のあるタブは保存の確認")
        keepScreenshot(app.windows.allElementsBoundByIndex.first { $0.sheets.count > 0 } ?? app.windows.firstMatch, "tabgroup-4-save-sheet")
        button(in: sheet, ["保存しない", "削除"], or: 1).click()
        XCTAssertTrue(waitFor { self.frontTabCount == 2 }, "左を閉じた：\(frontTabCount)")
        XCTAssertEqual(selectedTab, 0)
        // 右をすべて閉じる
        tabMenu("右をすべて閉じる")
        XCTAssertTrue(waitFor { self.frontTabCount == 1 }, "右を閉じた：\(frontTabCount)")

        // グループ化を解除 → タブは残る（まとめない）。このタブ以外を閉じる
        app.typeKey("n", modifierFlags: .command)
        XCTAssertTrue(waitFor { self.frontTabCount == 2 })
        tabMenu("グループ化を解除")
        XCTAssertTrue(waitFor { self.visibleEditors == 2 }, "グループ化を解除：窓口が全部見える：\(visibleEditors)")
        windowMenu.click()
        windowMenu.menuItems["タブの操作"].hover()
        XCTAssertTrue(windowMenu.menuItems["グループ化"].waitForExistence(timeout: 3), "グループ化（解除した後）")
        XCTAssertFalse(windowMenu.menuItems["次のグループ"].isEnabled, "まとめないときは次のグループは使えない")
        app.typeKey(XCUIKeyboardKey.escape.rawValue, modifierFlags: [])
        app.typeKey(XCUIKeyboardKey.escape.rawValue, modifierFlags: [])
        clickMenu(app, ["ウィンドウ", "このタブ以外を閉じる"])
        XCTAssertTrue(waitFor { self.visibleEditors == 1 }, "このタブ以外を閉じる：\(visibleEditors)")
        XCTAssertTrue(editors().exists)
        tabMenu("グループ化")

        // すべて閉じる：まとめて表示の最後のタブの後には (無題) が残る（第 8 次全面重測 B7。原版 CEditWnd::OnClose）。
        // グループを閉じる：残さないので、最後の窓口が閉じて App も終わる（applicationShouldTerminateAfterLastWindowClosed）
        clickMenu(app, ["ウィンドウ", "すべて閉じる"])
        XCTAssertFalse(app.wait(for: .notRunning, timeout: 2), "すべて閉じる：(無題) が残る")
        XCTAssertTrue(waitFor { self.visibleEditors == 1 }, "すべて閉じる：\(visibleEditors)")
        clickMenu(app, ["ファイル", "グループを閉じる"])
        XCTAssertTrue(app.wait(for: .notRunning, timeout: 10), "グループを閉じる：窓口が全部閉じて App が終わる")
    }

    // MARK: - 第 62 步：右クリックメニュー・カスタムメニュー・タブメニュー

    /// 右クリックメニュー：原版と同じ項目（「(T)」等のアクセスキーの印）、選んだ機能の実行、右クリックで選択範囲は変わらない。
    /// ツール > カスタムメニュー の一覧から出す。タブの右クリックでタブメニュー
    func testContextMenus() {
        editor.typeText("alpha beta\ngamma\n")
        key("a", .command)
        testPasteboard.clearContents()
        editor.rightClick()
        let cut = app.menuItems["切り取り(T)"]
        XCTAssertTrue(cut.waitForExistence(timeout: 5), "右クリックメニュー")
        for title in ["元に戻す(U)", "コピー(C)", "貼り付け(P)", "削除(D)", "CRLF改行でコピー(L)", "すべて選択(A)", "タグジャンプ(G)",
                      "選択範囲内全行コピー(@)", "このファイル名をコピー(F)", "ファイルのプロパティ(F)"] {
            XCTAssertTrue(app.menuItems[title].exists, "項目 \(title)")
        }
        XCTAssertFalse(app.menuItems["コマンドプロンプトを開く(W)"].exists, "第 67 步：Mac 版で隠す機能（Windows 専用）は出さない")
        // 画面全体ではなくメニューだけ（デスクトップのファイル名等が写らないように）
        keepScreenshot(app.menus.containing(.menuItem, identifier: "切り取り(T)").firstMatch, "contextmenu-1-rbutton")
        app.menuItems["コピー(C)"].click()
        XCTAssertTrue(waitFor { (self.testPasteboard.string(forType: .string) ?? "").contains("gamma") }, "選択範囲のまま（すべて）コピー")

        // ツール > カスタムメニュー > 右クリックメニュー
        clickMenu(app, ["ツール", "カスタムメニュー", "右クリックメニュー"])
        XCTAssertTrue(app.menuItems["切り取り(T)"].waitForExistence(timeout: 5), "主菜单から右クリックメニュー")
        app.typeKey(XCUIKeyboardKey.escape.rawValue, modifierFlags: [])

        // タブの右クリック：タブメニュー（カスタムメニュー24）
        let settings = app.menuBars.menuBarItems["設定"]
        settings.click()
        settings.menuItems.matching(NSPredicate(format: "title CONTAINS 'タブ' AND (title CONTAINS '表示' OR title CONTAINS '隠す')")).firstMatch.click()
        let tabBar = app.descendants(matching: .any)["tabBar"]
        XCTAssertTrue(tabBar.waitForExistence(timeout: 5), "タブバー")
        tabBar.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5)).withOffset(CGVector(dx: 40, dy: 0)).rightClick()
        XCTAssertTrue(app.menuItems["閉じる(C)"].waitForExistence(timeout: 5), "タブメニュー")
        for title in ["名前を付けて保存(A)...", "閉じて(無題)(R)", "開き直す(W)", "このファイルのパス名をコピー", "このタブ以外を閉じる(O)",
                      "タブを右に移動(0)", "新規グループ(E)"] {
            XCTAssertTrue(app.menuItems[title].exists, "タブメニューの項目 \(title)")
        }
        keepScreenshot(app.menus.containing(.menuItem, identifier: "閉じる(C)").firstMatch, "contextmenu-2-tab")
        app.typeKey(XCUIKeyboardKey.escape.rawValue, modifierFlags: [])
        XCTAssertTrue(waitFor { !self.app.menuItems["閉じる(C)"].exists }, "閉じた")
    }

    /// 2026-12-03：すべて選択でファイルの末尾へ移っても、表示の先頭の行は欠けない（原版は行単位でスクロール）
    func testSelectAllScrollsByWholeLines() {
        testPasteboard.clearContents()
        testPasteboard.setString((1...200).map { "line \($0)" }.joined(separator: "\n"), forType: .string)
        key("v", .command)
        XCTAssertTrue(waitFor { self.normalizedText.hasSuffix("line 200") }, "200 行")
        key(XCUIKeyboardKey.upArrow.rawValue, .command)
        key("a", .command)
        let message = app.staticTexts["statusBar.message"]
        XCTAssertTrue(waitFor { (message.value as? String ?? "").hasSuffix("selected.") }, "選択範囲の情報：\(message.value as? String ?? "")")
        keepScreenshot(app.windows.firstMatch, "selectall-bottom")
        // 上下に分割しても同じ
        clickMenu(app, ["ウィンドウ", "上下に分割"])
        keepScreenshot(app.windows.firstMatch, "selectall-split")
        clickMenu(app, ["ウィンドウ", "上下分割の解除"])
    }

    // MARK: - 2026-12-03：別のデスクトップにある窓口の保存の確認

    /// App に別のデスクトップの命令を送る（UITesting.swift の `jp.sakura-editor.uitesting.space`）。返事の値
    private func spaceCommand(_ command: String, file: StaticString = #filePath, line: UInt = #line) -> [String: String] {
        let board = NSPasteboard(name: NSPasteboard.Name("jp.sakura-editor.uitesting.space"))
        board.clearContents()
        board.setString(command, forType: .string)
        XCTAssertTrue(waitFor(timeout: 5) { board.string(forType: .string)?.hasPrefix("DONE") == true }, "App が「\(command)」をした", file: file, line: line)
        let result = board.string(forType: .string) ?? ""
        print("デスクトップ「\(command)」：\(result)")
        var values: [String: String] = [:]
        for part in result.split(separator: " ").dropFirst() {
            let kv = part.split(separator: "=", maxSplits: 1).map(String.init)
            if kv.count == 2 { values[kv[0]] = kv[1] }
        }
        XCTAssertNil(values["error"], "「\(command)」ができなかった：\(result)", file: file, line: line)
        return values
    }

    /// 題名でボタンを探す（macOS の版でボタンの名前が変わるときのため、なければ順番）
    private func button(in element: XCUIElement, _ titles: [String], or index: Int) -> XCUIElement {
        let named = element.buttons.matching(NSPredicate(format: "title IN %@ OR label IN %@", titles, titles)).firstMatch
        return named.exists ? named : element.buttons.element(boundBy: index)
    }

    /// 窓口を別のデスクトップへ移す。移せないとき（CI の仮想マシンで非公開 API が使えない等）は、
    /// run-tests.sh（ユーザーの Mac。SAKURA_SANDBOX_APP がある）では失敗、ほかでは飛ばす
    private func moveWindowsAway(_ count: Int) throws {
        let board = NSPasteboard(name: NSPasteboard.Name("jp.sakura-editor.uitesting.space"))
        board.clearContents()
        board.setString("away", forType: .string)
        _ = waitFor(timeout: 5) { board.string(forType: .string)?.hasPrefix("DONE") == true }
        let result = board.string(forType: .string) ?? ""
        print("デスクトップ「away」：\(result)")
        let moved = result.contains("away=\(count) ") && waitFor { self.spaceWindows(self.spaceCommand("status")).allSatisfy { !$0.onActive } }
        if !moved && ProcessInfo.processInfo.environment["SAKURA_SANDBOX_APP"] == nil {
            throw XCTSkip("この環境では窓口を別のデスクトップへ移せない（\(result)）。ユーザーの Mac の run-tests.sh で確かめる")
        }
        XCTAssertTrue(moved, "\(count) つの窓口を別のデスクトップへ：\(result)")
        XCTAssertTrue(waitFor { self.appWindowsOnScreen() == 0 }, "画面に App の窓口がない：\(appWindowsOnScreen())")
    }

    /// 窓口ごとの様子（題名、今のデスクトップか、表示中か、シート）
    private func spaceWindows(_ values: [String: String]) -> [(title: String, onActive: Bool, visible: Bool, sheet: String)] {
        (values["windows"] ?? "").split(separator: ";").compactMap { item in
            let f = item.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
            return f.count == 4 ? (title: f[0], onActive: f[1] == "1", visible: f[2] == "1", sheet: f[3]) : nil
        }
    }

    /// 今のデスクトップに App の窓口が画面に出ているか（普通の窓口 0・モーダルの問い合わせ 8 等。メニューバー 24 以上は数えない）（測試那边から見る。CGWindowList は他のデスクトップの窓口を含まない）
    private func appWindowsOnScreen() -> Int {
        // XCUIApplication は pid を公開していない：App の返事から
        guard let pid = pid_t(spaceCommand("status")["pid"] ?? "") else { return -1 }
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return 0 }
        return list.filter { ($0[kCGWindowOwnerPID as String] as? pid_t) == pid && ($0[kCGWindowLayer as String] as? Int ?? 99) < 20 }.count
    }

    /// 保存していない窓口が別のデスクトップにあっても、終了すると「変更を保存しますか？」が今のデスクトップに出る。
    /// 2 つの書類：まず App 全体の「変更内容を確認」の問い合わせ、続いて書類ごとのシート。どれも今のデスクトップに出て、
    /// 窓口も今のデスクトップへ移ってくる（以前はシートが別のデスクトップに出て見えず、終了できないように見えた）
    func testQuitAsksToSaveOnCurrentDesktop() throws {
        editor.typeText("first")
        app.typeKey("n", modifierFlags: .command)
        XCTAssertTrue(waitFor { self.app.windows.matching(NSPredicate(format: "title CONTAINS %@", "(無題)")).count >= 2 || self.app.tabs.count >= 2 }, "2 つ目の窓口")
        app.typeText("second")
        try moveWindowsAway(2)

        _ = spaceCommand("terminate")	// Dock の「終了」と同じ（⌘Q は App が手前にあるときの操作。どちらも NSApp.terminate）
        // App 全体の問い合わせ（変更を保存していない書類が 2 個あります…）：今のデスクトップに
        let alert = app.dialogs.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 5), "変更内容を確認する問い合わせ")
        let status = spaceCommand("status")
        XCTAssertEqual(status["alert"], "1", "問い合わせは今のデスクトップに：\(status)")
        XCTAssertGreaterThan(appWindowsOnScreen(), 0, "画面に出ている")
        keepScreenshot(alert, "desktop-1-review-alert")
        button(in: alert, ["変更内容を確認…", "変更内容を確認..."], or: 0).click()

        // 書類ごとのシート：2 回とも、シートとその窓口が今のデスクトップにある。保存しない
        for round in 1...2 {
            let sheet = app.sheets.firstMatch
            XCTAssertTrue(sheet.waitForExistence(timeout: 5), "\(round) 回目のシート")
            XCTAssertTrue(waitFor {
                let windows = self.spaceWindows(self.spaceCommand("status"))
                return windows.contains { $0.sheet == "1" && $0.onActive && $0.visible }
            }, "\(round) 回目：シートと窓口が今のデスクトップに：\(spaceCommand("status"))")
            XCTAssertFalse(spaceWindows(spaceCommand("status")).contains { $0.sheet == "0" }, "別のデスクトップのシートはない")
            XCTAssertGreaterThan(appWindowsOnScreen(), 0, "画面に出ている")
            if let window = app.windows.allElementsBoundByIndex.first(where: { $0.sheets.count > 0 }) {
                keepScreenshot(window, "desktop-\(round + 1)-save-sheet")
            }
            button(in: sheet, ["保存しない", "削除"], or: 1).click()
        }
        XCTAssertTrue(app.wait(for: .notRunning, timeout: 10), "2 つとも保存しないで終了した")
    }

    /// 窓口を閉じるとき（赤いボタン・⌘W）も同じ：別のデスクトップにあれば今のデスクトップへ移ってからシート。キャンセルするとそのまま残る
    func testCloseAsksToSaveOnCurrentDesktop() throws {
        editor.typeText("edited")
        try moveWindowsAway(1)
        _ = spaceCommand("close")
        let sheet = app.sheets.firstMatch
        XCTAssertTrue(sheet.waitForExistence(timeout: 5), "保存の確認のシート")
        XCTAssertTrue(waitFor {
            let windows = self.spaceWindows(self.spaceCommand("status"))
            return windows.count == 1 && windows[0].onActive && windows[0].sheet == "1"
        }, "シートと窓口が今のデスクトップに：\(spaceCommand("status"))")
        XCTAssertGreaterThan(appWindowsOnScreen(), 0, "画面に出ている")
        keepScreenshot(app.windows.firstMatch, "desktop-4-close-sheet")
        button(in: sheet, ["キャンセル"], or: 2).click()
        XCTAssertTrue(waitFor { !sheet.exists }, "キャンセル")
        XCTAssertEqual(text, "edited", "閉じないで残る")
        XCTAssertTrue(spaceWindows(spaceCommand("status")).first?.onActive == true, "今のデスクトップに残る")
        key("z", .command)	// 撤销，tearDown で終了するときに問わない
    }

    // MARK: - 第 63 步：アウトプットウィンドウ、ファンクションキー、履歴の管理、プロファイル、コマンドライン引数

    private func base(_ home: String) -> [String] {
        ["-SakuraUITesting", "YES", "-ApplePersistenceIgnoreState", "YES", "-AppleLanguages", "(ja)", "-SakuraUITestingHome", home]
    }

    /// NSPanel の対話框（アクセシビリティでは window か dialog）
    private func panel(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "identifier == %@ AND (elementType == %d OR elementType == %d)", identifier,
                                                             XCUIElement.ElementType.window.rawValue,
                                                             XCUIElement.ElementType.dialog.rawValue)).firstMatch
    }

    /// -M の JScript のコード。XCUITest は起動の引数の引用符を消して空白の前に「\」を入れるので、コードを % で符号化して渡す
    private func jsMacroArg(_ code: String) -> String {
        "-M=eval(decodeURIComponent(/" + code.addingPercentEncoding(withAllowedCharacters: .alphanumerics)! + "/.source))"
    }

    /// 引数を付けて起動し直す（設定を書くように ⌘Q で終える）
    private func relaunch(_ arguments: [String]) {
        quitApp()
        app = XCUIApplication()
        app.launchArguments = arguments
        app.launch()
    }

    private func quitApp() {
        guard let app, app.state != .notRunning else { return }
        app.typeKey("q", modifierFlags: .command)
        if !app.wait(for: .notRunning, timeout: 10) { app.terminate() }
    }

    /// -M・-MTYPE（マクロのコード）と TraceOut：アウトプットウィンドウ（タイトル「アウトプット」）に出る。保存を確認しない
    func testStep63OutputWindowFromMacroArgument() {
        relaunch(base("output-\(UUID().uuidString.prefix(8))") + ["-MTYPE=js", jsMacroArg("Editor.InsText('main');Editor.TraceOut('hello output');Editor.TraceOut('[$x]', 3)")])
        let output = app.windows.matching(NSPredicate(format: "title BEGINSWITH 'アウトプット'")).firstMatch
        XCTAssertTrue(output.waitForExistence(timeout: 10), "アウトプットウィンドウ")
        let text = output.textViews["editor"]
        XCTAssertTrue(waitFor { (text.value as? String)?.contains("hello output") == true }, "\(text.value ?? "")")
        XCTAssertTrue(((text.value as? String) ?? "").replacingOccurrences(of: "\r\n", with: "\n").hasSuffix("hello output\n[5]"),
                      "\(text.value ?? "")")
        keepScreenshot(output, "step63-output-window")
        // 閉じるときに保存を確認しない
        output.buttons[XCUIIdentifierCloseWindow].click()
        XCTAssertTrue(waitFor { !output.exists }, "そのまま閉じる")
        XCTAssertFalse(app.sheets.firstMatch.exists)
    }

    /// -DEBUGMODE：アウトプットウィンドウとして起動
    func testStep63DebugModeArgument() {
        relaunch(base("debug-\(UUID().uuidString.prefix(8))") + ["-DEBUGMODE"])
        let output = app.windows.matching(NSPredicate(format: "title BEGINSWITH 'アウトプット'")).firstMatch
        XCTAssertTrue(output.waitForExistence(timeout: 10), "アウトプットウィンドウ")
        XCTAssertEqual(app.windows.matching(NSPredicate(format: "title CONTAINS '(無題)'")).count, 0, "無題の窓口は開かない")
    }

    /// 設定 > ファンクションキーの表示：F1〜F12 のボタン（Shift で文字が変わる）。もう一度で消える
    func testStep63FunctionKeyBar() {
        let settings = app.menuBars.menuBarItems["設定"]
        let item = settings.menuItems.matching(NSPredicate(format: "title CONTAINS 'ファンクションキー'")).firstMatch
        settings.click()
        XCTAssertTrue(item.waitForExistence(timeout: 3), "設定 > ファンクションキーの表示")
        item.click()
        let bar = app.descendants(matching: .any)["functionKeyBar"]
        XCTAssertTrue(bar.waitForExistence(timeout: 5), "ファンクションキー")
        for i in 1...12 { XCTAssertTrue(app.buttons["functionKey.F\(i)"].exists, "F\(i)") }
        let window = app.windows.firstMatch
        // 原版の既定：ステータスバーの上（下）
        XCTAssertGreaterThan(bar.frame.minY, editor.frame.midY, "下に表示")
        keepScreenshot(window, "step63-function-keys")
        let f3 = app.buttons["functionKey.F3"]
        let plain = f3.title
        XCUIElement.perform(withKeyModifiers: .shift) {
            XCTAssertTrue(self.waitFor { f3.title != plain }, "Shift で Shift+F3 の機能：\(f3.title)")
            self.keepScreenshot(window, "step63-function-keys-shift")
        }
        settings.click()
        item.click()
        XCTAssertTrue(waitFor { !bar.exists }, "もう一度で消える")
    }

    /// 設定 > 履歴の管理：9 つのタブ、検索の履歴、閉じる
    func testStep63FavoriteDialog() {
        // 検索の履歴を作る（⌘F の検索ダイアログ）
        editor.typeText("alpha beta")
        key(XCUIKeyboardKey.upArrow.rawValue, .command)	// 文书の先頭：カーソル位置の単語「alpha」が検索文字列
        key("f", .command)
        XCTAssertTrue(app.comboBoxes["findText"].waitForExistence(timeout: 5), "検索ダイアログ")
        app.buttons["findNext"].click()
        closePanel("検索", cancel: "findCancel")
        let settings = app.menuBars.menuBarItems["設定"]
        settings.click()
        let item = settings.menuItems.matching(NSPredicate(format: "title CONTAINS '履歴の管理'")).firstMatch
        XCTAssertTrue(item.waitForExistence(timeout: 3), "設定 > 履歴の管理")
        item.click()
        let dialog = panel("FavoriteDialog")
        XCTAssertTrue(dialog.waitForExistence(timeout: 5), "履歴とお気に入りの管理")
        let tabs = dialog.radioGroups["FavoriteDialog.tabs"]	// NSSegmentedControl（選択は 1 つ）はアクセシビリティでは RadioGroup
        XCTAssertTrue(tabs.exists)
        XCTAssertEqual(tabs.radioButtons.count, 9, "9 つのタブ")
        keepScreenshot(dialog, "step63-favorite-file")
        tabs.radioButtons.element(boundBy: 3).click()	// 検索
        XCTAssertTrue(waitFor { dialog.staticTexts["alpha"].exists || dialog.cells.staticTexts["alpha"].exists }, "検索の履歴")
        keepScreenshot(dialog, "step63-favorite-search")
        tabs.radioButtons.element(boundBy: 7).click()	// コマンド：追加できる
        XCTAssertTrue(dialog.buttons["IDC_BUTTON_ADD_FAVORITE"].isEnabled)
        dialog.buttons["IDC_BUTTON_ADD_FAVORITE"].click()
        let input = panel("InputDialog")
        XCTAssertTrue(input.waitForExistence(timeout: 5), "汎用入力ダイアログ")
        keepScreenshot(input, "step63-input-dialog")
        let field = input.textFields["IDC_EDIT_INPUT1"]
        field.click()
        field.typeText("echo step63")
        input.buttons["IDOK"].click()
        XCTAssertTrue(waitFor { dialog.staticTexts["echo step63"].exists || dialog.cells.staticTexts["echo step63"].exists }, "追加した")
        keepScreenshot(dialog, "step63-favorite-command")
        dialog.buttons["IDOK"].click()
        XCTAssertTrue(waitFor { !dialog.exists }, "閉じる")
    }

    /// テスト用のファイル（App の一時フォルダー）を作り、マクロで 200 行にして保存する。パスを返す
    private func makeLongFile(home: String, _ name: String) throws -> URL {
        relaunch(base(home) + ["-SakuraUITestingOpenFile", name, "-MTYPE=js",
                               jsMacroArg("var s='';for(var i=5;i<=200;i++)s+='line'+i+'\\n';Editor.GoFileEnd();Editor.InsText(s);Editor.FileSave();")])
        let window = documentWindow(app, name)
        XCTAssertTrue(window.waitForExistence(timeout: 10), "テスト用のファイル")
        XCTAssertTrue(waitFor(timeout: 10) { (window.textViews["editor"].value as? String)?.contains("line200") == true && !window.title.contains("(更新)") },
                      "200 行にして保存した")
        return try XCTUnwrap(appTestFile(home: home, name), "App の一時フォルダーのファイル")
    }

    /// ファイル名と -X・-Y・-VX・-VY・-R・-CODE・-TYPE・-WX・-WY・-SX・-SY
    func testStep63FileArguments() throws {
        let home = "cli-\(UUID().uuidString.prefix(8))"
        let file = try makeLongFile(home: home, "cli.txt")
        relaunch(base(home) + [file.path, "-Y=150", "-X=3", "-VX=1", "-VY=130", "-R", "-CODE=1", "-TYPE=c",
                               "-WX=60", "-WY=100", "-SX=801", "-SY=601"])
        // 前回（makeLongFile）は UTF-8 で開いた：-CODE=1 と違うので原版と同じく前回の文字コードを使うか聞く。いいえ＝-CODE=1
        let no = app.dialogs.buttons["いいえ"]
        XCTAssertTrue(no.waitForExistence(timeout: 10), "文字コード情報（前回と違う文字コード）")
        no.click()
        let window = documentWindow(app, "cli.txt")
        XCTAssertTrue(window.waitForExistence(timeout: 10), "引数のファイルを開いた")
        XCTAssertEqual(app.windows.matching(NSPredicate(format: "title CONTAINS '(無題)'")).count, 0, "無題の窓口は開かない")
        let rowCol = window.staticTexts["statusBar.rowCol"]
        XCTAssertTrue(waitFor { rowCol.value as? String == "  150 行    3 桁" }, "-Y=150 -X=3：\(rowCol.value ?? "")")
        XCTAssertTrue((window.staticTexts["statusBar.encoding"].value as? String ?? "").contains("JIS"), "-CODE=1（JIS）")
        XCTAssertEqual(window.frame.width, 800, accuracy: 1, "-SX=801（原版と同じく 1 引く）")
        XCTAssertEqual(window.frame.height, 600, accuracy: 1)
        XCTAssertEqual(window.frame.minX, 60, accuracy: 1, "-WX=60")
        XCTAssertEqual(window.frame.minY, 100, accuracy: 1, "-WY=100")
        keepScreenshot(window, "step63-file-arguments")
        // -R：ビューモード（入力しても変わらない）
        let text = window.textViews["editor"]
        let before = text.value as? String
        text.typeText("X")
        XCTAssertEqual(text.value as? String, before, "-R ビューモード")
    }

    /// -@（応答ファイル）と --（後ろはファイル名）
    func testStep63ResponseFileAndEndOfOptions() throws {
        let home = "resp-\(UUID().uuidString.prefix(8))"
        let file = try makeLongFile(home: home, "target.txt")
        // 応答ファイル：App で書いて保存する
        relaunch(base(home) + ["-SakuraUITestingOpenFile", "resp.txt", "-MTYPE=js",
                               jsMacroArg("Editor.SelectAll();Editor.InsText('-Y=20 -R');Editor.FileSave();")])
        let respWindow = documentWindow(app, "resp.txt")
        XCTAssertTrue(respWindow.waitForExistence(timeout: 10))
        XCTAssertTrue(waitFor(timeout: 10) { (respWindow.textViews["editor"].value as? String) == "-Y=20 -R" && !respWindow.title.contains("(更新)") })
        let resp = try XCTUnwrap(appTestFile(home: home, "resp.txt"))
        relaunch(base(home) + ["-@=\(resp.path)", file.path])
        let window = documentWindow(app, "target.txt")
        XCTAssertTrue(window.waitForExistence(timeout: 10))
        XCTAssertTrue(waitFor { window.staticTexts["statusBar.rowCol"].value as? String == "   20 行    1 桁" },
                      "応答ファイルの -Y=20：\(window.staticTexts["statusBar.rowCol"].value ?? "")")
        let text = window.textViews["editor"]
        let before = text.value as? String
        text.typeText("X")
        XCTAssertEqual(text.value as? String, before, "応答ファイルの -R")
        // -- の後ろの -R はファイル名。ファイルはビューモードでない。
        // 第 72 步（差異表 26）：存在しない「-R」は原版と同じく新しい文書として開く（「存在しないとき警告する」は既定で OFF）
        relaunch(base(home) + [file.path, "--", "-R"])
        let second = documentWindow(app, "target.txt")
        XCTAssertTrue(second.waitForExistence(timeout: 10))
        XCTAssertTrue(documentWindow(app, "-R").waitForExistence(timeout: 10), "「-R」というファイルの窓口")
        keepScreenshot(XCUIScreen.main, "step63-end-of-options")
        XCTAssertFalse(app.dialogs.firstMatch.exists || app.sheets.firstMatch.exists, "警告は出ない")
        let text2 = second.textViews["editor"]
        text2.click()
        text2.typeText("Y")
        XCTAssertTrue((text2.value as? String)?.contains("Y") == true, "ビューモードでない")
        text2.typeKey("z", modifierFlags: .command)
    }

    /// -NOWIN：窓口なしで起動（原版はタスクトレイだけ）
    func testStep63NoWindowArgument() {
        relaunch(base("nowin-\(UUID().uuidString.prefix(8))") + ["-NOWIN"])
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10) || app.state == .runningBackground)
        sleep(2)
        XCTAssertEqual(app.windows.count, 0, "窓口を開かない")
        XCTAssertTrue(app.menuBars.menuBarItems["ファイル"].exists, "メニューは使える")
    }

    /// -GREPMODE・-GKEY・-GFILE・-GFOLDER・-GOPT・-GCODE：Grep の窓口として起動。-GREPR：Grep置換。
    /// -GREPDLG：Grep ダイアログに引数が入る
    func testStep63GrepArguments() throws {
        let home = "grep-arg-\(UUID().uuidString.prefix(8))"
        let file = try makeLongFile(home: home, "g.txt")
        let folder = file.deletingLastPathComponent().path
        relaunch(base(home) + ["-GREPMODE", "-GKEY=line1[0-9]0$", "-GFILE=*.txt", "-GFOLDER=\(folder)", "-GOPT=SRP", "-GCODE=99"])
        let result = app.windows.matching(NSPredicate(format: "title BEGINSWITH %@", "line1[0-9]0$")).firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 10), "Grep の窓口（タイトルは条件）")
        let text = result.textViews["editor"]
        XCTAssertTrue(waitFor(timeout: 10) { (text.value as? String)?.contains("line190") == true }, "正規表現で該当行：\(text.value ?? "")")
        XCTAssertFalse((text.value as? String)?.contains("line191") == true)
        keepScreenshot(result, "step63-grepmode")
        // -GREPDLG
        relaunch(base(home) + ["-GREPMODE", "-GREPDLG", "-GKEY=line42", "-GFILE=*.txt", "-GFOLDER=\(folder)"])
        let key = app.comboBoxes["IDC_COMBO_TEXT"]
        XCTAssertTrue(key.waitForExistence(timeout: 10), "Grep ダイアログ")
        XCTAssertEqual(key.value as? String, "line42")
        XCTAssertEqual(app.comboBoxes["IDC_COMBO_FOLDER"].value as? String, folder)
        let grepDialog = app.descendants(matching: .any).matching(NSPredicate(format: "elementType == %d OR elementType == %d",
                                                                             XCUIElement.ElementType.window.rawValue,
                                                                             XCUIElement.ElementType.dialog.rawValue))
            .containing(.comboBox, identifier: "IDC_COMBO_TEXT").firstMatch
        keepScreenshot(grepDialog, "step63-grepdlg")
        app.buttons["IDCANCEL"].firstMatch.click()
        // -GREPR：置換（ファイルが変わる）
        relaunch(base(home) + ["-GREPMODE", "-GKEY=line77", "-GREPR=LINE-77", "-GFILE=g.txt", "-GFOLDER=\(folder)"])
        let replaced = app.windows.matching(NSPredicate(format: "title BEGINSWITH 'line77'")).firstMatch
        XCTAssertTrue(replaced.waitForExistence(timeout: 10))
        XCTAssertTrue(waitFor(timeout: 10) { (replaced.textViews["editor"].value as? String)?.contains("LINE-77") == true },
                      "\(replaced.textViews["editor"].value ?? "")")
        keepScreenshot(replaced, "step63-grep-replace")
        let content = contentInApp(file) ?? ""
        XCTAssertTrue(content.contains("LINE-77") && !content.contains("line77"), "ファイルを置換した")
    }

    /// -PROF：プロファイルごとに設定を分けて保存する。-PROFMGR：プロファイルマネージャを出す（新規作成、デフォルトにして起動）
    func testStep63Profiles() throws {
        let home = "prof-\(UUID().uuidString.prefix(8))"
        // Work でファンクションキーを表示して終える
        relaunch(base(home) + ["-PROF=Work"])
        XCTAssertTrue(editor.waitForExistence(timeout: 10))
        let bar = app.descendants(matching: .any)["functionKeyBar"]
        XCTAssertFalse(bar.exists)
        let settings = app.menuBars.menuBarItems["設定"]
        settings.click()
        settings.menuItems.matching(NSPredicate(format: "title CONTAINS 'ファンクションキー'")).firstMatch.click()
        XCTAssertTrue(bar.waitForExistence(timeout: 5))
        quitApp()
        XCTAssertNotNil(appTestFile(home: home, "Library/Application Support/sakura/Work/sakura.ini"), "Work の設定は Work/sakura.ini")
        // もう一度 Work：表示している
        relaunch(base(home) + ["-PROF=Work"])
        XCTAssertTrue(editor.waitForExistence(timeout: 10))
        XCTAssertTrue(app.descendants(matching: .any)["functionKeyBar"].waitForExistence(timeout: 5), "Work の設定")
        // (default)：表示していない
        relaunch(base(home))
        XCTAssertTrue(editor.waitForExistence(timeout: 10))
        sleep(1)
        XCTAssertFalse(app.descendants(matching: .any)["functionKeyBar"].exists, "(default) の設定は別")
        // -PROFMGR：新規作成して「デフォルト設定にして起動」
        relaunch(base(home) + ["-PROFMGR"])
        let manager = panel("ProfileManagerDialog")
        XCTAssertTrue(manager.waitForExistence(timeout: 10), "プロファイルマネージャ")
        keepScreenshot(manager, "step63-profile-manager")
        manager.buttons["IDC_BUTTON_PROF_CREATE"].click()
        let input = panel("InputDialog")
        XCTAssertTrue(input.waitForExistence(timeout: 5))
        let field = input.textFields["IDC_EDIT_INPUT1"]
        field.click()
        field.typeText("Team")
        input.buttons["IDOK"].click()
        let row = manager.staticTexts["Team"]
        XCTAssertTrue(row.waitForExistence(timeout: 5), "一覧に Team")
        row.click()
        manager.checkBoxes["IDC_CHECK_PROF_DEFSTART"].click()
        keepScreenshot(manager, "step63-profile-manager-team")
        manager.buttons["IDOK"].click()
        XCTAssertTrue(editor.waitForExistence(timeout: 10), "Team で起動")
        quitApp()
        XCTAssertNotNil(appTestFile(home: home, "Library/Application Support/sakura/sakura_prof.ini"), "sakura_prof.ini")
        XCTAssertNotNil(appTestFile(home: home, "Library/Application Support/sakura/Team/sakura.ini"), "Team の設定")
        // 次からは聞かずに Team（デフォルト）
        relaunch(base(home))
        XCTAssertTrue(editor.waitForExistence(timeout: 10))
        XCTAssertFalse(panel("ProfileManagerDialog").exists)
    }

    // MARK: - 第 65 步：打字・取り消し・ファイル

    /// 宏 FileOpen（同じ窓口に読む・マクロはその文書で続く）、InsBoxText、命令ごとの取り消し単位、ChgmodEOL(5)・IndentTab の後の選択範囲、
    /// 同じ窓口に読んだファイルの上書き保存（確認を出さない）
    func testStep65MacroFileOpenUndoAndBoxText() throws {
        let home = "s65-\(UUID().uuidString.prefix(8))", file = "s65.txt"
        relaunch(base(home) + ["-SakuraUITestingOpenFile", file, "-MTYPE=js", jsMacroArg("""
            var p=Editor.GetFilename();Editor.FileClose();Editor.FileOpen(p);
            Editor.GoFileEnd();Editor.InsText('A');Editor.InsText('B');
            Editor.MoveCursor(1,1,0);Editor.InsBoxText('X\\r\\nY');
            Editor.FileSave();
            Editor.ChgmodEOL(5);Editor.SelectAll();Editor.IndentTab();
            Editor.TraceOut('code='+Editor.GetLineCode()+' selTo='+Editor.GetSelectLineTo()+':'+Editor.GetSelectColmTo()+' windows='+Editor.GetFilename());
            """)])
        let window = documentWindow(app, file)
        XCTAssertTrue(window.waitForExistence(timeout: 10), "テスト用のファイル")
        let output = app.windows.matching(NSPredicate(format: "title BEGINSWITH 'アウトプット'")).firstMatch
        XCTAssertTrue(output.waitForExistence(timeout: 10), "マクロが最後まで動いた（アウトプットウィンドウ）")
        let traced = output.textViews["editor"].value as? String ?? ""
        XCTAssertTrue(traced.contains("code=3 selTo=6:1"), "ChgmodEOL(5) は NEL、IndentTab の後の選択は最後の行の次の行まで：\(traced)")
        XCTAssertTrue(traced.contains(file), "FileOpen の後もマクロは同じ窓口の文書：\(traced)")
        XCTAssertEqual(app.windows.matching(NSPredicate(format: "title CONTAINS '(無題)'")).count, 0, "無題の窓口は残らない（同じ窓口に読んだ）")
        XCTAssertFalse(app.sheets.firstMatch.exists, "上書き保存で確認を出さない")
        XCTAssertFalse(app.dialogs.firstMatch.exists, "上書き保存で確認を出さない")
        let editor = window.textViews["editor"]
        let saved = "Xline1\nYline2\nline3\nline4\nAB"
        XCTAssertEqual((editor.value as? String)?.replacingOccurrences(of: "\t", with: ""), saved, "矩形テキスト挿入")
        keepScreenshot(window, "step65-macro-fileopen")
        // 命令ごとに一つの取り消し単位：IndentTab → InsBoxText → B → A。
        // アウトプットウィンドウ（保存を確認しない）を閉じて、文書の窓口を前にする
        output.buttons[XCUIIdentifierCloseWindow].click()
        XCTAssertTrue(waitFor { !output.exists }, "アウトプットウィンドウを閉じた")
        window.click()
        editor.typeKey("z", modifierFlags: .command)
        XCTAssertTrue(waitFor { (editor.value as? String) == saved }, "IndentTab を戻す：\(editor.value ?? "")")
        editor.typeKey("z", modifierFlags: .command)
        XCTAssertTrue(waitFor { (editor.value as? String) == "line1\nline2\nline3\nline4\nAB" }, "矩形テキスト挿入を戻す：\(editor.value ?? "")")
        editor.typeKey("z", modifierFlags: .command)
        XCTAssertTrue(waitFor { (editor.value as? String) == "line1\nline2\nline3\nline4\nA" }, "B を戻す：\(editor.value ?? "")")
        editor.typeKey("z", modifierFlags: .command)
        XCTAssertTrue(waitFor { (editor.value as? String) == "line1\nline2\nline3\nline4\n" }, "A を戻す：\(editor.value ?? "")")
        // 保存したファイル（App で開き直して確かめる。テストからは App の入れ物の中を読めない Mac がある）
        let url = try XCTUnwrap(appTestFile(home: home, file), "App の一時フォルダーのファイル")
        XCTAssertEqual(contentInApp(url), saved, "保存した")
    }

    /// 文字が失われる保存：保存の前に一度だけ確かめる（保存の後に「セーブ時の変換により失われました」を出さない）
    func testStep65LossySaveAsksOnce() throws {
        let home = "s65l-\(UUID().uuidString.prefix(8))", file = "s65l.txt"
        relaunch(base(home) + ["-SakuraUITestingOpenFile", file, "-MTYPE=js", jsMacroArg("""
            var p=Editor.GetFilename();var d=p.substring(0,p.lastIndexOf('/')+1);
            Editor.GoFileEnd();Editor.InsText('\u{1F600}');Editor.FileSaveAs(d+'s65l-sjis.txt',0,0);
            """)])
        XCTAssertTrue(waitFor(timeout: 10) { self.app.sheets.firstMatch.exists || self.app.dialogs.firstMatch.exists }, "保存の前の確認")
        let sheet = app.sheets.firstMatch.exists ? app.sheets.firstMatch : app.dialogs.firstMatch
        XCTAssertTrue(sheet.staticTexts.matching(NSPredicate(format: "value CONTAINS '一部の文字情報が失われます'")).firstMatch.exists, "文字が失われる確認")
        keepScreenshot(app.windows.firstMatch, "step65-lossy-confirm")
        sheet.buttons["はい"].click()
        let window = app.windows.matching(NSPredicate(format: "title CONTAINS 's65l-sjis.txt'")).firstMatch
        XCTAssertTrue(window.waitForExistence(timeout: 10),
                      "名前を付けて保存した：\(app.windows.allElementsBoundByIndex.map(\.title))")
        // 保存の後のメッセージは出ない
        XCTAssertFalse(waitFor(timeout: 3) { self.app.sheets.firstMatch.exists || self.app.dialogs.firstMatch.exists },
                       "保存の後に確認・メッセージを出さない")
        keepScreenshot(window, "step65-lossy-saved")
        let url = try XCTUnwrap(appTestFile(home: home, "s65l-sjis.txt"), "App の一時フォルダーのファイル")
        XCTAssertEqual(contentInApp(url)?.hasPrefix("line1\nline2\nline3\nline4\n"), true, "SJIS で保存したファイル")
    }

    /// 日文输入法：有选择范围时开始转换，选择范围的文字不消失；Esc 取消后选择范围还在；确定时替换，一次撤销恢复
    func testStep65JapaneseInputKeepsSelection() throws {
        let home = "ime-sel-\(UUID().uuidString.prefix(8))", file = "ime-sel.txt"
        let (window, editor) = try launchWithInputSource(Self.japaneseInputSource, home: home, file: file)
        let base = Self.testFileContent
        app.typeKey(XCUIKeyboardKey.upArrow.rawValue, modifierFlags: .shift)	// 「line4\n」を選ぶ
        pressKeys("kanji")
        XCTAssertTrue(waitFor { !self.marked(editor).isEmpty }, "未确定文字（\(lastKeysResult)）")
        XCTAssertEqual(value(editor), base, "转换中选择范围的文字不消失")
        keepScreenshot(window, "step65-ime-selection-marked")
        pressKeys("\u{1B}")
        if !waitFor(timeout: 2, { self.marked(editor).isEmpty }) { pressKeys("\u{1B}") }
        XCTAssertTrue(waitFor { self.marked(editor).isEmpty }, "Esc で取消：\(marked(editor))")
        XCTAssertEqual(value(editor), base, "取消后文档不变")
        keepScreenshot(window, "step65-ime-selection-cancelled")
        // 选择范围还在：再输入，确定时替换选择范围
        pressKeys("kanji")
        XCTAssertTrue(waitFor { !self.marked(editor).isEmpty })
        pressKeys(" ")
        XCTAssertTrue(waitFor { let m = self.marked(editor); return m.hasPrefix("漢字") || m.hasPrefix("感じ") || m == "かんじ" }, "转换：\(marked(editor))")
        let converted = marked(editor)
        commitJapanese()
        let replaced = "line1\nline2\nline3\n" + converted
        XCTAssertTrue(waitFor { self.value(editor) == replaced }, "确定的文字替换选择范围：\(value(editor))")
        keepScreenshot(window, "step65-ime-selection-replaced")
        app.typeKey("z", modifierFlags: .command)
        XCTAssertTrue(waitFor { self.value(editor) == base }, "一次撤销恢复：\(value(editor))")
    }

    // MARK: - 集中确认（第 68 步后，用户 2026-12-05 要求全自动）

    /// 集中确认用的截图：菜单・对话框・设定画面・文件树等，按名字留截图和文字记录（notes-*），由 Claude 逐张查看。
    /// `macos/tools/run-tests.sh --manual-check` 运行（平时的测试里跳过）。用测试模式（设置在临时目录），不需要用户点「允许」。
    /// 以后的集中确认在这里加项目
    func testManualCheck() throws {
        guard ProcessInfo.processInfo.environment["SAKURA_MANUAL_CHECK"] != nil else {
            throw XCTSkip("只在 macos/tools/run-tests.sh --manual-check 里运行")
        }
        continueAfterFailure = true	// 一项不行也接着拍后面的
        let home = "manual-\(UUID().uuidString.prefix(8))"
        relaunch(base(home))
        XCTAssertTrue(editor.waitForExistence(timeout: 10))
        let window = app.windows.firstMatch

        func note(_ name: String, _ text: String) {
            let attachment = XCTAttachment(string: text)
            attachment.name = "notes-" + name
            attachment.lifetime = .keepAlways
            add(attachment)
        }
        func items(_ menu: XCUIElement) -> String {
            menu.menuItems.allElementsBoundByIndex.map { item in
                let title = item.title.isEmpty ? "----" : item.title
                return (item.isEnabled ? "  " : "灰 ") + title
            }.joined(separator: "\n")
        }
        func escape() { app.typeKey(XCUIKeyboardKey.escape.rawValue, modifierFlags: []) }
        func shotMenu(_ top: String, _ name: String) {
            let bar = app.menuBars.menuBarItems[top]
            bar.click()
            let menu = bar.menus.firstMatch
            if menu.waitForExistence(timeout: 3) {
                note(name, items(menu))
                keepScreenshot(menu, name)
            }
            escape()
        }
        /// NSPanel は window か dialog
        func container(_ title: String) -> XCUIElement {
            app.windows[title].exists ? app.windows[title] : app.dialogs[title]
        }

        // 1. バージョン情報（第 66 步：構建日期・提交编号）
        let help = app.menuBars.menuBarItems["ヘルプ"]
        help.click()
        help.menuItems["バージョン情報"].click()
        let aboutOK = app.buttons["aboutOK"]
        if aboutOK.waitForExistence(timeout: 5) {
            let about = app.windows.containing(.button, identifier: "aboutOK").firstMatch
            keepScreenshot(about.exists ? about : app.dialogs.containing(.button, identifier: "aboutOK").firstMatch, "01-about")
            note("01-about", app.staticTexts.allElementsBoundByIndex.compactMap { $0.value as? String }.filter { !$0.isEmpty }.joined(separator: "\n"))
            aboutOK.click()
        } else {
            XCTFail("バージョン情報が開かない")
        }

        // 2. 標尺（第 66 步）
        editor.click()
        editor.typeText("0123456789 abcdefghij\n\tindent\nlast")
        keepScreenshot(window, "02-ruler")

        // 3. 菜单（第 67 步：名前・灰色・隠す機能）
        shotMenu("設定", "03a-menu-settings")
        shotMenu("ツール", "03b-menu-tools")
        shotMenu("ヘルプ", "03b-menu-help")
        shotMenu("検索", "03b-menu-search")

        // 4. 右クリックメニュー・タブメニュー
        editor.rightClick()
        let cut = app.menuItems["切り取り(T)"]
        if cut.waitForExistence(timeout: 5) {
            let menu = app.menus.containing(.menuItem, identifier: "切り取り(T)").firstMatch
            note("04-editor-contextmenu", items(menu))
            keepScreenshot(menu, "04-editor-contextmenu")
        }
        escape()
        let settings = app.menuBars.menuBarItems["設定"]
        settings.click()
        let tabToggle = settings.menuItems.matching(NSPredicate(format: "title CONTAINS 'タブ' AND (title CONTAINS '表示' OR title CONTAINS '隠す')")).firstMatch
        if tabToggle.waitForExistence(timeout: 3) { tabToggle.click() } else { escape() }
        let tabBar = app.descendants(matching: .any)["tabBar"]
        if tabBar.waitForExistence(timeout: 5) {
            tabBar.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5)).withOffset(CGVector(dx: 40, dy: 0)).rightClick()
            if app.menuItems["閉じる(C)"].waitForExistence(timeout: 5) {
                let menu = app.menus.containing(.menuItem, identifier: "閉じる(C)").firstMatch
                note("04-tab-contextmenu", items(menu))
                keepScreenshot(menu, "04-tab-contextmenu")
            }
            escape()
        }

        // 5. 共通設定（第 67・68 步：隠した設定、组框、上下ボタン、キーワードの多列）
        editor.click()
        key(",", .command)
        let common = app.windows["CommonSettings"]
        if common.waitForExistence(timeout: 5) {
            note("05-common-pages", common.staticTexts.matching(NSPredicate(format: "identifier BEGINSWITH 'CommonSettingsPage_'"))
                .allElementsBoundByIndex.map(\.identifier).joined(separator: "\n"))
            for (page, name) in [("ファイル", "05-common-file"), ("支援", "05-common-support"), ("強調キーワード", "05-common-keyword"),
                                 ("ウィンドウ", "05-common-window"), ("編集", "05-common-edit")] {
                common.staticTexts["CommonSettingsPage_" + page].click()
                keepScreenshot(common, name)
            }
            common.buttons["CommonSettingsCancel"].click()
        } else {
            XCTFail("共通設定が開かない")
        }

        // 6. タイプ別設定（支援・カラー）
        editor.click()
        settings.click()
        let typeItem = settings.menuItems.matching(NSPredicate(format: "title BEGINSWITH 'タイプ別設定' AND NOT (title CONTAINS '一覧')")).firstMatch
        if typeItem.waitForExistence(timeout: 3) {
            typeItem.click()
            let types = app.windows["TypeSettings"]
            if types.waitForExistence(timeout: 5) {
                for (page, name) in [("支援", "06-type-support"), ("カラー", "06-type-color"), ("ウィンドウ", "06-type-window")] {
                    let label = types.staticTexts["TypeSettingsPage_" + page]
                    if label.exists { label.click(); keepScreenshot(types, name) }
                }
                types.buttons["TypeSettingsCancel"].click()
            }
        } else {
            escape()
        }

        // 7. 検索・置換・指定行へジャンプ（第 68 步）
        editor.click()
        key("f", .command)
        if app.comboBoxes["findText"].waitForExistence(timeout: 5) {
            keepScreenshot(container("検索"), "08-find")
            escape()
        }
        editor.click()
        key("r", .command)
        if app.buttons["replaceCancel"].waitForExistence(timeout: 5) {
            keepScreenshot(container("置換"), "08-replace")
            app.buttons["replaceCancel"].click()
        }
        editor.click()
        key("j", .command)
        if app.textFields["jumpLine"].waitForExistence(timeout: 5) {
            // 指定行へジャンプは窓口に付くシート（sheet）
            let sheet = app.sheets.containing(.textField, identifier: "jumpLine").firstMatch
            let dialog = app.dialogs.containing(.textField, identifier: "jumpLine").firstMatch
            keepScreenshot(sheet.exists ? sheet : dialog.exists ? dialog : app.windows.containing(.textField, identifier: "jumpLine").firstMatch, "08-jump")
            escape()
        }

        // 8. マクロの MessageBox（第 67 步：はい・いいえ・キャンセル）
        relaunch(base(home) + ["-SakuraUITestingOpenFile", "messagebox.txt", "-MTYPE=js",
                               jsMacroArg("Editor.SelectAll();Editor.InsText('result=' + MessageBox('test', 3));")])
        let cancel = app.buttons["キャンセル"].firstMatch
        if cancel.waitForExistence(timeout: 10) {
            let box = app.dialogs.firstMatch.exists ? app.dialogs.firstMatch : app.sheets.firstMatch
            keepScreenshot(box.exists ? box : app.windows.firstMatch, "07-messagebox-yesnocancel")
            note("07-messagebox", box.buttons.allElementsBoundByIndex.map(\.title).joined(separator: " / "))
            cancel.click()
            let doc = documentWindow(app, "messagebox.txt")
            _ = waitFor(timeout: 5) { (doc.textViews["editor"].value as? String)?.contains("result=") == true }
            note("07-result", doc.textViews["editor"].value as? String ?? "")
        } else {
            XCTFail("MessageBox が出ない")
        }

        // 9. ファイルツリーの長いパス（第 68 步 差異表 38：横にスクロールして最後まで見える）
        let deep = (1...2).map { "very_long_folder_name_for_horizontal_scroll_check_\($0)" }.joined(separator: "/")
        relaunch(base(home) + ["-SakuraUITestingOpenFile", deep + "/tree.txt"])
        let treeDoc = documentWindow(app, "tree.txt")
        if treeDoc.waitForExistence(timeout: 10) {
            treeDoc.textViews["editor"].click()
            let search = app.menuBars.menuBarItems["検索"]
            search.click()
            search.menuItems["ファイルツリー"].click()
            let panel = container("ファイルツリー")
            if panel.waitForExistence(timeout: 5) {
                let tree = panel.outlines["IDC_TREE_FL_outline"]
                _ = tree.waitForExistence(timeout: 5)
                keepScreenshot(panel, "09-filetree-before-scroll")
                let scroller = panel.scrollBars.allElementsBoundByIndex.first { $0.frame.width > $0.frame.height }
                let before = scroller?.value as? CGFloat ?? -1
                tree.scroll(byDeltaX: -10000, deltaY: 0)
                var after = scroller?.value as? CGFloat ?? -1
                if after <= before { tree.scroll(byDeltaX: 10000, deltaY: 0); after = scroller?.value as? CGFloat ?? -1 }
                keepScreenshot(panel, "09-filetree-after-scroll")
                let row = tree.staticTexts.allElementsBoundByIndex.first
                note("09-filetree", "horizontal scroller: \(before) → \(after)\nfirst row: \(row?.value as? String ?? "")\n"
                     + "row frame: \(row?.frame ?? .zero)\npanel frame: \(panel.frame)")
                escape()
            } else {
                XCTFail("ファイルツリーが開かない")
            }
        }
    }

    // MARK: - 第 112 步：全面重测で見つかった問題

    /// 名前を付けて保存：今のファイル名（拡張子もそのまま）を出す。sample.cpp が sample.txt にならない
    func testStep112SaveAsKeepsFileName() {
        let file = "s112-name.cpp"
        relaunch(base("s112n-\(UUID().uuidString.prefix(8))") + ["-SakuraUITestingOpenFile", file])
        let window = documentWindow(app, file)
        XCTAssertTrue(window.waitForExistence(timeout: 10), "テスト用のファイル")
        clickMenu(app, ["ファイル", "名前を付けて保存..."])
        let panel = openPanel(of: app)
        let named = panel.textFields["saveAsNameTextField"]
        let name = named.waitForExistence(timeout: 5) ? named : panel.textFields.firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 5), "保存ダイアログの名前の欄")
        XCTAssertEqual(name.value as? String, file, "今のファイル名のまま（拡張子を .txt に変えない）")
        keepScreenshot(app.windows.firstMatch, "step112-saveas-name")
        app.typeKey(XCUIKeyboardKey.escape.rawValue, modifierFlags: [])
    }

    /// macOS が足す項目：ファイル・編集 には出ない。窓口の項目は ウィンドウ の最後に入り、ウィンドウ一覧 はファイルだけ
    func testStep112NoInjectedSystemMenuItems() {
        let menuBar = app.menuBars.firstMatch
        func titles(_ top: String) -> [String] {
            let item = menuBar.menuBarItems[top]
            item.click()
            let list = item.menus.firstMatch.children(matching: .menuItem).allElementsBoundByIndex.map(\.title)
            app.typeKey(XCUIKeyboardKey.escape.rawValue, modifierFlags: [])
            return list
        }
        let file = titles("ファイル"), edit = titles("編集")
        XCTAssertFalse(file.contains("最近使った項目を開く"), "ファイル：\(file)")
        XCTAssertFalse(file.contains("すべてを閉じる"), "ファイル：\(file)")	// 第 113 步：問題 5 のもう一つ
        XCTAssertFalse(edit.contains { $0.hasPrefix("自動入力") || $0 == "連絡先…" || $0 == "パスワード…" || $0 == "クレジットカード…" }, "編集：\(edit)")
        XCTAssertFalse(edit.contains { $0.hasPrefix("音声入力") }, "編集：\(edit)")
        XCTAssertTrue(file.contains("最近使ったファイル"), "サクラの項目は残る：\(file)")
        let window = menuBar.menuBarItems["ウィンドウ"]
        window.click()
        let list = window.menus.firstMatch.menuItems["ウィンドウ一覧"]
        XCTAssertTrue(list.waitForExistence(timeout: 3), "ウィンドウ一覧")
        list.hover()
        let sub = list.menus.firstMatch
        XCTAssertTrue(sub.waitForExistence(timeout: 3), "ウィンドウ一覧 のサブメニュー")
        let subTitles = sub.children(matching: .menuItem).allElementsBoundByIndex.map(\.title)
        XCTAssertFalse(subTitles.contains("画面全体に表示") || subTitles.contains("タブバーを表示"), "ウィンドウ一覧：\(subTitles)")
        keepScreenshot(app.windows.firstMatch, "step112-window-list-menu")
        app.typeKey(XCUIKeyboardKey.escape.rawValue, modifierFlags: [])
        app.typeKey(XCUIKeyboardKey.escape.rawValue, modifierFlags: [])
    }

    /// ルーラーの右クリックも本文と同じ右クリックメニュー（原版はルーラーも CEditView の中）
    func testStep112RulerRightClickShowsMenu() {
        let window = app.windows.firstMatch
        let ruler = window.descendants(matching: .any)["ruler"].firstMatch
        XCTAssertTrue(ruler.waitForExistence(timeout: 5), "ルーラー")
        ruler.rightClick()
        // 開いているメニューだけ大きさがある（メニューバーの閉じたメニューは 0）。「元に戻す」はメニューバーの 編集 にもあるので
        // 右クリックメニューにしかない「CRLF改行でコピー(L)」で見分ける
        let shown = waitFor(timeout: 5) {
            self.app.menus.allElementsBoundByIndex.contains { m in
                m.frame.width > 20 && m.frame.height > 20 && m.menuItems["CRLF改行でコピー(L)"].exists
            }
        }
        XCTAssertTrue(shown, "右クリックメニュー（CRLF改行でコピー(L)…）が出る")
        keepScreenshot(window, "step112-ruler-context-menu")
        app.typeKey(XCUIKeyboardKey.escape.rawValue, modifierFlags: [])
    }

    /// 全面重测第 3 次：置換ダイアログの Tab で「置換前」から「置換後」へ移る（⇧Tab で戻る）
    func testReplaceDialogTabMovesBetweenFields() {
        editor.typeText("cat")
        key(XCUIKeyboardKey.upArrow.rawValue, .command)
        key("r", .command)
        let before = app.comboBoxes["replaceText"], after = app.comboBoxes["replaceText2"]
        XCTAssertTrue(before.waitForExistence(timeout: 5), "置換ダイアログが開いた")
        before.click()
        app.typeKey(XCUIKeyboardKey.tab.rawValue, modifierFlags: [])
        app.typeText("cow")
        XCTAssertTrue(waitFor { (after.value as? String) == "cow" }, "Tab で置換後へ：前=\(before.value ?? "") 後=\(after.value ?? "")")
        XCTAssertEqual(before.value as? String, "cat", "置換前は変わらない")
        app.typeKey(XCUIKeyboardKey.tab.rawValue, modifierFlags: [.shift])
        app.typeText("dog")
        XCTAssertTrue(waitFor { (before.value as? String) == "dog" }, "⇧Tab で置換前へ戻る：\(before.value ?? "")")
        keepScreenshot(app.windows.firstMatch, "retest3-replace-tab")	// 置換ダイアログは XCUITest では app.windows に入らない：編集ウィンドウごと撮る
        let cancel = app.buttons["replaceCancel"]
        if cancel.exists { cancel.click() }
    }
}
