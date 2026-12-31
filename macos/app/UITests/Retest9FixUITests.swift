// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import XCTest

/// 第 9 次全面テストで見つけた問題の修正のうち、本当のフルスクリーン・本当の終了でないと確かめられないもの（B・C・D の番号は問題のリストと同じ）。
/// ほかは単体テスト（FullRetest9EditorTests・FullRetest9WindowTests・FullRetest9DialogTests・FullRetest9FileTests・HiddenTabsTests・test-mac-retest9.cpp）。
/// 窓口が見えているか・大きさは、アクセシビリティではなく画面に出ている窓口の一覧（CGWindowList）で見る：隠れているタブも、アクセシビリティでは同じように見えるため
final class Retest9FixUITests: XCTestCase {
    private var app: XCUIApplication!
    private static let tabs = "Common/bDispTabWnd=1;Common/bDispTabWndMultiWin=0"
    /// App に頼むための剪贴板（UITesting.swift）
    private static let commands = NSPasteboard.Name("jp.sakura-editor.uitesting.space")

    override func setUpWithError() throws { continueAfterFailure = false }

    override func tearDown() {
        if let app, app.state != .notRunning { app.terminate() }
        app = nil
    }

    // MARK: - 共通の操作

    /// restoring：前に終わったときの窓口を macOS が戻す（⌥「終了（ほかのウインドウは保持）」と同じ）
    private func launch(_ settings: String = "", home: String = "fix9-\(UUID().uuidString.prefix(8))", restoring: Bool = false, extra: [String] = [], at url: URL? = nil) {
        app = url.map { XCUIApplication(url: $0) } ?? XCUIApplication()
        let state = restoring ? ["-NSQuitAlwaysKeepsWindows", "YES"] : ["-ApplePersistenceIgnoreState", "YES"]
        app.launchArguments = ["-SakuraUITesting", "YES"] + state + ["-AppleLanguages", "(ja)", "-SakuraUITestingHome", home,
                               "-SakuraUITestingSettings", "KeyBind/KeyBind[018]#1=31340" + (settings.isEmpty ? "" : ";" + settings)] + extra	// F8＝次のウィンドウ（⌃Tab は「Windows」方式だけ）
        app.launch()
        XCTAssertTrue(editor.waitForExistence(timeout: 15))
        XCTAssertTrue(waitFor { self.windows.count == 1 }, "\(windows)")
        editor.click()
        // macOS 15：前のテストがフルスクリーンの窓口を閉じていると、起動したすぐ後はキーの行き先がまだ App になく、押したのが届くまで 0.6 秒ほどかかる。
        // それより先に打ったキー（⌘N）は、App に届かないで消える
        sleep(1)
    }

    private var editor: XCUIElement { app.textViews.matching(identifier: "editor").firstMatch }

    private func waitFor(timeout: TimeInterval = 8, _ condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return true }
            usleep(200_000)
        }
        return condition()
    }

    private struct Window: Equatable, CustomStringConvertible {
        let number: Int, layer: Int, box: CGRect
        var description: String { "#\(number) 段 \(layer) \(Int(box.minX)),\(Int(box.minY)) \(Int(box.width))×\(Int(box.height))" }
        static func == (a: Window, b: Window) -> Bool { a.layer == b.layer && a.box == b.box }
    }

    /// 画面に出ている、この App の編集画面（手前から）
    private var windows: [Window] {
        let id = "com.hanagumo.texteditor", all = (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]) ?? []
        let pids = NSWorkspace.shared.runningApplications.filter { $0.bundleIdentifier?.hasPrefix(id) == true && !$0.isTerminated && $0.bundleIdentifier?.contains("xctrunner") != true }.map { Int($0.processIdentifier) }
        let tested = testedPID.map { [$0] } ?? pids
        return all.compactMap { info in
            guard let pid = info[kCGWindowOwnerPID as String] as? Int, tested.contains(pid), ((info[kCGWindowAlpha as String] as? Double) ?? 1) > 0.05, let layer = info[kCGWindowLayer as String] as? Int, layer < 20,
                  let box = (info[kCGWindowBounds as String] as? NSDictionary).flatMap({ CGRect(dictionaryRepresentation: $0) }), box.width > 200, box.height > 100 else { return nil }
            return Window(number: info[kCGWindowNumber as String] as? Int ?? 0, layer: layer, box: box)
        }
    }

    /// 失敗したときの説明用：画面に出ていない窓口も
    private var allWindows: String {
        let all = (CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]]) ?? []
        return all.compactMap { info in
            guard let pid = info[kCGWindowOwnerPID as String] as? Int, pid == testedPID, let box = (info[kCGWindowBounds as String] as? NSDictionary).flatMap({ CGRect(dictionaryRepresentation: $0) }), box.width > 200, box.height > 100 else { return nil }
            return "#\(info[kCGWindowNumber as String] ?? 0) \((info[kCGWindowIsOnscreen as String] as? Bool) == true ? "出ている" : "出ていない") 段 \(info[kCGWindowLayer as String] ?? 0) 濃さ \(info[kCGWindowAlpha as String] ?? 1) \(Int(box.minX)),\(Int(box.minY)) \(Int(box.width))×\(Int(box.height))"
        }.joined(separator: "｜")
    }

    /// テストの App のプロセス（同じ名前の App がもう一つ動いていても、取り違えない）
    private var testedPID: Int? { (app.value(forKey: "processID") as? NSNumber).map(\.intValue).flatMap { $0 > 0 ? $0 : nil } }

    private var screen: CGSize { NSScreen.main?.frame.size ?? .zero }
    private var isFull: Bool { windows.contains { $0.box.width == screen.width && $0.box.height > screen.height - 100 } }

    private func toggleFullScreen(_ full: Bool, file: StaticString = #filePath, line: UInt = #line) {
        app.typeKey("f", modifierFlags: [.command, .control])
        XCTAssertTrue(waitFor(timeout: 12) { self.isFull == full && !self.windows.isEmpty }, "フルスクリーン \(full)：\(windows)", file: file, line: line)
        sleep(1)	// 切り替えの動きが終わるまで
    }

    /// 画面いっぱいの窓口が見えていて、打った字が入る
    private func check(_ name: String, types letter: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(waitFor { self.isFull }, "\(name)：画面いっぱいの窓口が見える \(windows)", file: file, line: line)
        app.typeText(letter)
        XCTAssertTrue(waitFor { self.app.textViews.matching(identifier: "editor").allElementsBoundByIndex.contains { ($0.value as? String ?? "").contains(letter) } }, "\(name)：打てる", file: file, line: line)
        XCTAssertTrue(isFull, "\(name)：打った後も \(windows)", file: file, line: line)
    }

    // MARK: - B37・B39・C51：タブをまとめているときのフルスクリーン

    func testTabsInFullScreen() {
        launch(Self.tabs)
        let normal = windows
        // B37：隠れたタブの絵を手放す（2 秒後、4 つ目から）とき、見えている窓口を消さない
        for _ in 0 ..< 3 { app.typeKey("n", modifierFlags: .command); usleep(700_000) }
        XCTAssertEqual(windows.map(\.box.size), normal.map(\.box.size), "見えているのは 1 つ")
        toggleFullScreen(true)
        app.typeKey("n", modifierFlags: .command)
        sleep(3)
        check("タブ 4 つでフルスクリーンにして ⌘N", types: "a")
        // C51：タブを替えても、画面いっぱいのまま
        let full = windows.first { $0.box.width == screen.width }?.box
        for time in 1 ... 6 {
            nextTab()
            XCTAssertTrue(waitFor { self.windows.first?.box == full }, "タブの切り替え \(time) 回目：\(windows)、はじめは \(String(describing: full))")
        }
        sleep(3)
        check("タブを替えた後", types: "b")
        toggleFullScreen(false)
        XCTAssertTrue(waitFor { self.windows.map(\.box.size) == normal.map(\.box.size) }, "もとの大きさに戻る：\(normal) → \(windows)")
        for time in 1 ... 6 {
            nextTab()
            XCTAssertEqual(windows.map(\.box.size), normal.map(\.box.size), "フルスクリーンをやめた後の切り替え \(time) 回目")
        }
    }

    /// ほかの App へ行って戻っても、重ねたタブは画面いっぱいのまま（macOS 26 は、戻ったときに、動かせる窓口を重ねる前の大きさに戻してしまう。
    /// その後のタブの切り替えでは、小さい窓口がフルスクリーンのタブの上に出ていた）
    func testTabsInFullScreenAfterVisitingAnotherApp() {
        launch(Self.tabs)
        let normal = windows
        openTabs(["two", "three"])
        toggleFullScreen(true)
        let full = windows.first?.box, finder = XCUIApplication(bundleIdentifier: "com.apple.finder")
        nextTab()
        for time in 1 ... 3 {
            finder.activate()
            XCTAssertTrue(waitFor { !self.isFull }, "\(time) 回目：Finder へ \(windows)")
            sleep(1)
            app.activate()
            XCTAssertTrue(waitFor { self.windows.first?.box == full }, "\(time) 回目：戻った \(windows)")
            sleep(1)
            for tab in 1 ... 3 {
                nextTab()
                XCTAssertTrue(waitFor { self.windows.allSatisfy { $0.box == full } }, "\(time) 回目：次のタブ \(tab)：\(windows)")
            }
        }
        check("戻った後", types: "a")
        toggleFullScreen(false)
        // 位置は macOS しだい（GitHub の macOS 15 は、Dock の大きさが変わって 3 点ずれる）
        XCTAssertTrue(waitFor { self.windows.map(\.box.size) == normal.map(\.box.size) }, "もとの大きさに戻る：\(normal) → \(windows)")
    }

    /// 重ねたタブのタイトルバーを引く・ダブルクリックする・角を引く：下のフルスクリーンのタブからずれない
    func testDraggingATabOverTheFullScreenTab() throws {
        launch(Self.tabs, extra: ["-AppleActionOnDoubleClick", "Maximize"])
        openTabs(["two"])
        toggleFullScreen(true)
        let full = try XCTUnwrap(windows.first).box
        nextTab()
        XCTAssertEqual(windows.map(\.box), [full, full], "\(windows)")
        let window = app.windows.firstMatch, title = window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0)).withOffset(CGVector(dx: 0, dy: 14))
        let corner = window.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 1)).withOffset(CGVector(dx: -2, dy: -2))
        for (name, act) in [("タイトルバーを引いた", { title.click(forDuration: 0.3, thenDragTo: title.withOffset(CGVector(dx: 160, dy: 220))) }),
                            ("ダブルクリックした", { title.doubleClick() }),
                            ("角を引いた", { corner.click(forDuration: 0.3, thenDragTo: corner.withOffset(CGVector(dx: -200, dy: -150))) })] as [(String, () -> Void)] {
            act()
            sleep(1)
            XCTAssertEqual(windows.map(\.box), [full, full], "\(name)：\(windows)")
        }
        check("その後", types: "a")
        // 閉じるときの保存の確認は、ふつうの窓口と同じに出る
        app.typeKey("w", modifierFlags: .command)
        XCTAssertTrue(app.sheets.firstMatch.waitForExistence(timeout: 5), "保存の確認：\(windows)")
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(waitFor { !self.app.sheets.firstMatch.exists }, "\(windows)")
        check("確認をやめた後", types: "b")
        toggleFullScreen(false)
        // ふつうの窓口に戻ったら動かせる
        let normal = try XCTUnwrap(windows.first).box
        let bar = app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0)).withOffset(CGVector(dx: 0, dy: 14))
        bar.click(forDuration: 0.3, thenDragTo: bar.withOffset(CGVector(dx: 90, dy: -40)))
        XCTAssertTrue(waitFor { self.windows.first.map { $0.box.size == normal.size && $0.box.minX > normal.minX + 50 } == true }, "\(normal) → \(windows)")
    }

    /// 重ねたタブを見ながら終わって、開き直す（macOS の窓口の復元）：フルスクリーンのまま戻り、タブバーを消しても、ほかの窓口はふつうの大きさ
    func testReopeningWithATabOverTheFullScreenTab() {
        let home = "fix9-\(UUID().uuidString.prefix(8))", settings = Self.tabs + ";KeyBind/KeyBind[019]#1=31103"	// F9＝タブバーの表示
        forgetWindows()
        launch(settings, home: home, restoring: true)
        let normal = windows
        XCTAssertFalse(isFull, "\(normal)")
        for name in ["one.txt", "two.txt"] { openFile(name) }
        toggleFullScreen(true)
        nextTab()	// (無題)
        XCTAssertEqual(windows.count, 2, "重ねた：\(windows)")
        app.typeKey("q", modifierFlags: .command)
        XCTAssertTrue(app.wait(for: .notRunning, timeout: 10))
        launch(settings, home: home, restoring: true)
        XCTAssertTrue(waitFor { self.isFull }, "フルスクリーンで戻る：\(windows)")
        sleep(2)
        app.typeKey(.F9, modifierFlags: [])	// まとめない：全部の窓口が見える
        sleep(2)
        changesFront("次のウィンドウ", file: #filePath, line: #line) { app.typeKey(.F8, modifierFlags: []) }
        sleep(2)
        XCTAssertFalse(windows.isEmpty)
        XCTAssertTrue(windows.allSatisfy { $0.box.size == normal.first?.box.size }, "ほかの窓口はもとの大きさ：\(normal) → \(windows)")
    }

    /// 前のテストの窓口を忘れる（その大きさも覚えないように、別の設定フォルダーで）。前のテストは App を強制終了するので、しばらく動いていると macOS に記録が残る
    /// （窓口がなくて App の状態だけのこともある：そのまま戻すと、App が手前でなければ AppKit は無題の窓口も開かない）。
    /// -ApplePersistenceIgnoreState では読まないだけで、消えない。ふつうの設定（終了時に窓口を閉じる）で起動して、終わると消える
    private func forgetWindows(at url: URL? = nil) {
        app = url.map { XCUIApplication(url: $0) } ?? XCUIApplication()
        app.launchArguments = ["-SakuraUITesting", "YES", "-NSQuitAlwaysKeepsWindows", "NO", "-AppleLanguages", "(ja)", "-SakuraUITestingHome", "fix9-\(UUID().uuidString.prefix(8))"]
        app.launch()
        quitWithoutKeys()
    }

    /// キーを使わないで終わる（App が手前にいないとき、⌘Q はほかの App に届く）
    private func quitWithoutKeys(file: StaticString = #filePath, line: UInt = #line) {
        sleep(1)
        let board = NSPasteboard(name: Self.commands)
        board.clearContents()
        board.setString("terminate", forType: .string)
        XCTAssertTrue(app.wait(for: .notRunning, timeout: 10), "終わる", file: file, line: line)
    }

    /// C49：まとめて隠れているタブも、終わって開き直すと戻る。⌘H で隠したまま終わっても、順は同じ。ファイルをダブルクリックして起動したときは、そのファイルが手前
    func testReopeningHiddenTabs() {
        let home = "fix9-\(UUID().uuidString.prefix(8))", files = ["one.txt", "two.txt", "three.txt"]
        let settings = Self.tabs + ";KeyBind/KeyBind[019]#1=31103;KeyBind/KeyBind[020]#1=32820"	// F9＝タブの表示、F10＝最大化
        forgetWindows()
        launch(settings, home: home, restoring: true)
        for name in files { openFile(name) }
        nextTab()	// (無題)
        nextTab()
        nextTab()
        XCTAssertEqual(tabs.dropFirst(), ["one.txt", "[two.txt]", "three.txt"], "(無題)の右：\(tabs)")
        // 新しい窓口とは違う大きさ・位置に（App が変えた大きさは、macOS 26 までは App も覚えて戻す：EditorWindow.restoresFrameAgain）
        app.typeKey(.F10, modifierFlags: [])
        XCTAssertTrue(waitFor { self.windows.first?.box.width == self.screen.width }, "最大化：\(windows)")
        app.typeKey("q", modifierFlags: .command)
        XCTAssertTrue(app.wait(for: .notRunning, timeout: 10))

        launch(settings, home: home, restoring: true)	// 何も入れていない(無題)は、macOS の決まりで戻らない
        XCTAssertTrue(waitFor { self.tabs == ["one.txt", "[two.txt]", "three.txt"] }, "開き直した：\(tabs)")
        let place = windows.map(\.box)
        XCTAssertEqual(place.map(\.width), [screen.width], "\(windows)")
        app.typeKey(.F9, modifierFlags: [])	// 一度も見ていないタブも、同じ所に出る
        XCTAssertTrue(waitFor { self.windows.map(\.box) == Array(repeating: place[0], count: 3) }, "タブの表示をやめた：\(windows)")
        app.typeKey(.F9, modifierFlags: [])
        XCTAssertTrue(waitFor { self.windows.count == 1 && self.tabs == ["one.txt", "[two.txt]", "three.txt"] }, "また表示した：\(tabs)")
        app.typeKey("h", modifierFlags: .command)
        XCTAssertTrue(waitFor { self.windows.isEmpty }, "⌘H：\(windows)")
        quitWithoutKeys()

        launch(settings, home: home, restoring: true, extra: ["-SakuraUITestingOpenFile", "other.txt"])
        XCTAssertTrue(waitFor { self.tabs.count == 4 }, "\(tabs)")
        sleep(1)
        XCTAssertEqual(tabs.filter { $0.hasPrefix("[") }, ["[other.txt]"], "開いたファイルが手前：\(tabs)")
        XCTAssertEqual(tabs.filter { !$0.hasPrefix("[") }, files, "ほかのタブの順：\(tabs)")
        XCTAssertEqual(windows.count, 1, "\(windows)")
        for _ in 0 ..< 4 { nextTab() }	// どのタブも、選ぶと見える
        XCTAssertEqual(tabs.filter { $0.hasPrefix("[") }, ["[other.txt]"], "一回りした：\(tabs)")
    }

    /// 沙盒では、前に開いたファイルは書签がないと読めない。隠れているタブが「最近使ったファイル」（多くて 36 個）より多いと、その分は戻らなかった。
    /// カーソルの位置も戻る（前は、入りきらない分だけでなく、ほとんどのタブで先頭の行に戻った）。
    /// Finder からいくつも一度に開いたファイル。沙盒の App は `SAKURA_SANDBOX_APP`（ふつうのテストの App は、書签がなくても読める）
    func testReopeningManyHiddenTabsInTheSandbox() throws {
        guard let path = ProcessInfo.processInfo.environment["SAKURA_SANDBOX_APP"] else { throw XCTSkip("只在 macos/tools/run-tests.sh 里运行") }
        let sandboxed = URL(fileURLWithPath: path), home = "fix9-\(UUID().uuidString.prefix(8))", names = (1 ... 40).map { "h\($0).txt" }
        let folder = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("SakuraMacUITest9-\(UUID().uuidString.prefix(8))")
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for name in names { try "\(name)\n".write(to: folder.appendingPathComponent(name), atomically: true, encoding: .utf8) }
        func opened() -> Set<String> { Set(states.map(\.title)).subtracting(["(無題)1"]) }
        let settings = Self.tabs + ";KeyBind/KeyBind[019]#1=31341"	// F9＝前のウィンドウ
        func seen() -> String { "\(tabs.first { $0.hasPrefix("[") } ?? "") \((app.staticTexts["statusBar.rowCol"].firstMatch.value as? String ?? "").replacingOccurrences(of: " ", with: ""))" }

        forgetWindows(at: sandboxed)
        launch(settings, home: home, restoring: true, at: sandboxed)
        NSWorkspace.shared.open(names.map { folder.appendingPathComponent($0) }, withApplicationAt: sandboxed, configuration: NSWorkspace.OpenConfiguration())
        XCTAssertTrue(waitFor(timeout: 30) { opened() == Set(names) && seen().hasPrefix("[h40.txt]") }, "開いた：\(opened()) \(seen())")
        for _ in 0 ..< 2 { nextTab() }	// 最初のタブ（(無題)）、その次の h1：いちばん古くて、履歴に入りきらない
        app.typeKey(.downArrow, modifierFlags: [])
        XCTAssertTrue(waitFor { seen().hasPrefix("[h1.txt] 2行") }, seen())
        nextTab()
        quitWithoutKeys()
        launch(settings, home: home, restoring: true, at: sandboxed)
        XCTAssertTrue(waitFor(timeout: 30) { opened() == Set(names) }, "開き直した。戻らない：\(Set(names).subtracting(opened()).sorted())")
        XCTAssertEqual(windows.count, 1, "\(windows)")
        XCTAssertTrue(seen().hasPrefix("[h2.txt]"), seen())
        app.typeKey(.F9, modifierFlags: [])
        XCTAssertTrue(waitFor { seen() == "[h1.txt] 2行1桁" }, "カーソルの位置も：\(seen())")
    }

    /// 手前の窓口のタブ（左から。[ ] は見ているタブ）
    private var tabs: [String] {
        func find(_ element: XCUIElementSnapshot) -> [XCUIElementSnapshot] { element.identifier.hasPrefix("tabBar.tab.") ? [element] : element.children.flatMap(find) }
        guard let window = try? app.windows.firstMatch.snapshot() else { return [] }
        return find(window).map { "\($0.value ?? "")" == "1" ? "[\($0.label)]" : $0.label }
    }

    /// B39：フルスクリーンの中で作ったタブを閉じていっても、残りのタブが見える
    func testClosingTabsInFullScreen() {
        launch(Self.tabs)
        let normal = windows
        toggleFullScreen(true)
        for _ in 0 ..< 3 { app.typeKey("n", modifierFlags: .command); sleep(1) }
        check("⌘N 3 回", types: "x")
        app.typeKey("z", modifierFlags: .command)
        usleep(500_000)
        for time in 1 ... 3 {
            app.typeKey("w", modifierFlags: .command)
            sleep(2)
            XCTAssertTrue(isFull, "⌘W \(time) 回目：\(windows)")
        }
        check("⌘W 3 回", types: "y")
        app.typeKey("z", modifierFlags: .command)
        toggleFullScreen(false)
        XCTAssertTrue(waitFor { self.windows.map(\.box.size) == normal.map(\.box.size) }, "もとの大きさに戻る：\(normal) → \(windows)")
    }

    // MARK: - 下にフルスクリーンのタブ、その上に重ねたタブを見ているとき

    /// 新しいタブを作って打つ。はじめのタブは空のまま（閉じるときに確認が出ない）
    private func openTabs(_ texts: [String], file: StaticString = #filePath, line: UInt = #line) {
        for text in texts {
            changesFront("⌘N", file: file, line: line) { app.typeKey("n", modifierFlags: .command) }
            usleep(700_000)
            app.typeText(text)
        }
    }
    /// 手前の窓口が本当に替わるまで待つ（フルスクリーンでは、重ねたタブが手前）
    private func changesFront(_ name: String, file: StaticString, line: UInt, _ action: () -> Void) {
        let front = windows.first?.number
        action()
        XCTAssertTrue(waitFor { self.windows.first.map { $0.number != front } == true }, "\(name)：\(windows)", file: file, line: line)
    }
    /// 設定フォルダーにファイルを作って開く（Finder でダブルクリックしたのと同じ。UITesting.swift）
    private func openFile(_ name: String, file: StaticString = #filePath, line: UInt = #line) {
        let board = NSPasteboard(name: Self.commands)
        changesFront(name, file: file, line: line) {
            board.clearContents()
            board.setString("open \(name)", forType: .string)
        }
    }
    private var texts: [String] { app.textViews.matching(identifier: "editor").allElementsBoundByIndex.map { $0.value as? String ?? "" } }
    private func typing(_ letter: String, goesTo text: String, _ name: String, file: StaticString = #filePath, line: UInt = #line) {
        app.typeText(letter)
        XCTAssertTrue(waitFor { self.texts.contains { $0.contains(text) && $0.contains(letter) } }, "\(name)：「\(letter)」が「\(text)」に入る \(texts)", file: file, line: line)
    }
    private func nextTab(file: StaticString = #filePath, line: UInt = #line) {
        changesFront("次のタブ", file: file, line: line) { app.typeKey(.F8, modifierFlags: []) }
        sleep(1)
    }

    /// ツールバーを切り替えても画面いっぱい。下のフルスクリーンのタブを、タブの × で閉じても、見ているタブのまま
    func testClosingTheFullScreenTabBelow() throws {
        launch(Self.tabs + ";Common/bDispTabClose=1;KeyBind/KeyBind[019]#1=31100")	// F9＝ツールバーの表示
        let normal = windows
        openTabs(["two", "three"])
        nextTab()	// 1 番目
        toggleFullScreen(true)
        nextTab()	// 2 番目
        check("2 番目を重ねた", types: "a")
        for letter in ["b", "c"] {
            app.typeKey(.F9, modifierFlags: [])
            sleep(1)
            check("ツールバーの表示を切り替えた", types: letter)
        }
        let shown = try XCTUnwrap(windows.first).number
        try closeTab(0)
        sleep(3)
        XCTAssertEqual(windows.map(\.number), [shown], "見ていたタブだけが見える：\(windows)")
        typing("d", goesTo: "two", "閉じた後")
        if isFull { toggleFullScreen(false) }	// macOS は、重ねていた窓口をフルスクリーンにする
        XCTAssertTrue(waitFor { self.windows.map(\.box.size) == normal.map(\.box.size) }, "もとの大きさ：\(normal) → \(windows)")
        nextTab()
        XCTAssertEqual(windows.map(\.box.size), normal.map(\.box.size), "次のタブも")
        typing("e", goesTo: "three", "次のタブ")
    }

    /// 重ねたタブを見ているときに、タブの × で閉じる。重ねたタブの窓口にはタイトルバーがあるので、タブバーは下のフルスクリーンのタブのものより下にある
    private func closeTab(_ index: Int) throws {
        let tab = try XCTUnwrap(app.descendants(matching: .any).matching(identifier: "tabBar.tab.\(index)").allElementsBoundByIndex.filter { $0.frame.minX < 600 && $0.frame.minY < 200 }.max { $0.frame.minY < $1.frame.minY })
        tab.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 0.5)).withOffset(CGVector(dx: -10, dy: 0)).click()
    }

    /// 下のフルスクリーンのタブを閉じて、すぐ（macOS が操作スペースを替えている途中でも）フルスクリーンをやめる：見ていたタブはもとの大きさ
    func testLeavingFullScreenRightAfterClosingTheTabBelow() throws {
        launch(Self.tabs + ";Common/bDispTabClose=1")
        let normal = windows, waits: [UInt32] = [0, 500_000, 1_000_000, 2_000_000]
        openTabs(["two", "three"])
        for (time, wait) in waits.enumerated() {
            if time > 0 { app.typeKey("n", modifierFlags: .command) } else { nextTab() }	// 空のタブ（1 回目は 1 番目、あとは最後）
            sleep(1)
            toggleFullScreen(true)
            nextTab()
            check("\(time) 回目：重ねた", types: "\(time)")
            try closeTab(time > 0 ? 2 : 0)
            usleep(wait)
            app.typeKey("f", modifierFlags: [.command, .control])
            sleep(5)
            if isFull { toggleFullScreen(false) }	// 切り替えの途中で、macOS が聞かなかったとき
            XCTAssertTrue(waitFor { self.windows.map(\.box.size) == normal.map(\.box.size) }, "\(time) 回目：もとの大きさ：\(normal) → \(windows)")
            nextTab()
            XCTAssertEqual(windows.map(\.box.size), normal.map(\.box.size), "\(time) 回目：もう一つのタブ")
        }
    }

    /// ほかのタブも見てから、フルスクリーンのタブに戻って閉じる：残りのタブはもとの大きさ
    func testClosingTheFullScreenTabAfterLookingAtOthers() {
        launch(Self.tabs)
        let normal = windows
        openTabs(["two", "three"])
        nextTab()
        toggleFullScreen(true)
        for _ in 0 ..< 3 { nextTab() }	// 2 番目・3 番目・1 番目
        closeFullScreenTab(normal)
    }
    private func closeFullScreenTab(_ normal: [Window], file: StaticString = #filePath, line: UInt = #line) {
        app.typeKey("w", modifierFlags: .command)
        sleep(3)
        typing("x", goesTo: "three", "一つ前に見ていたタブ", file: file, line: line)
        XCTAssertEqual(windows.count, 1, "\(windows)", file: file, line: line)
        if isFull { toggleFullScreen(false) }	// macOS は、フルスクリーンの中で出した次のタブもフルスクリーンにする
        XCTAssertTrue(waitFor { self.windows.map(\.box.size) == normal.map(\.box.size) }, "残りのタブはもとの大きさ：\(normal) → \(windows)", file: file, line: line)
        nextTab()
        XCTAssertEqual(windows.map(\.box.size), normal.map(\.box.size), file: file, line: line)
        typing("y", goesTo: "two", "もう一つのタブ", file: file, line: line)
    }

    /// タブの表示をやめる：打っていた窓口が手前のまま。フルスクリーンの上に重ねていたタブも、もとの大きさ
    func testHidingTheTabBar() throws {
        launch(Self.tabs + ";KeyBind/KeyBind[019]#1=31103")	// F9＝タブの表示
        let normal = windows
        openTabs(["two", "three"])
        for (count, letter) in [(3, "a"), (1, "b")] {
            let front = try XCTUnwrap(windows.first).number
            app.typeKey(.F9, modifierFlags: [])
            var seen: [String] = []
            XCTAssertTrue(waitFor {
                let now = self.windows
                if seen.last != "\(now)" { seen.append("\(now)") }
                return now.count == count
            }, "\(count) 個見える：\(seen.joined(separator: " → "))。全部：\(allWindows)")
            sleep(1)
            XCTAssertEqual(windows.first?.number, front, "打っていた窓口が手前のまま")
            typing(letter, goesTo: "three", "タブの表示を切り替えた後")
        }
        nextTab()
        toggleFullScreen(true)
        nextTab()
        nextTab()	// 3 番目を重ねた
        let front = try XCTUnwrap(windows.first).number
        app.typeKey(.F9, modifierFlags: [])
        sleep(3)
        XCTAssertEqual(windows.first?.number, front, "\(windows)")
        XCTAssertEqual(windows.filter { $0.box.size != normal[0].box.size }.map(\.box.width), [screen.width], "画面いっぱいなのは、フルスクリーンの窓口だけ：\(windows)")
        typing("c", goesTo: "three", "フルスクリーンでタブの表示をやめた後")
        // また表示すると、もう一度重なる。フルスクリーンのタブに戻って閉じても、残りはもとの大きさ
        app.typeKey(.F9, modifierFlags: [])
        sleep(1)
        XCTAssertEqual(windows.map(\.box.width), [screen.width, screen.width], "\(windows)")
        XCTAssertEqual(windows.first?.number, front, "\(windows)")
        typing("d", goesTo: "three", "フルスクリーンでまた表示した後")
        nextTab()
        closeFullScreenTab(normal)
    }

    /// ほかのグループが「常に手前に表示」のときに、タブの表示をやめる：隠れていたタブは、打っていた窓口の後ろに
    func testHidingTheTabBarWithATopMostGroup() throws {
        // ⌘⌥⇧ と F6＝常に手前に表示、F7＝次のグループ、F9＝タブの表示、F10＝新規グループ
        let all: XCUIElement.KeyModifierFlags = [.command, .option, .shift]
        launch(Self.tabs + ";KeyBind/KeyBind[016]#8=31334;KeyBind/KeyBind[017]#8=31381;KeyBind/KeyBind[019]#8=31103;KeyBind/KeyBind[020]#8=31385")
        openTabs(["two", "three"])
        app.typeKey(.F10, modifierFlags: all)
        XCTAssertTrue(waitFor { self.windows.count == 2 }, "\(windows)")
        app.typeKey(.F6, modifierFlags: all)
        XCTAssertTrue(waitFor { self.windows.first.map { $0.layer > 0 } == true }, "\(windows)")
        app.typeKey(.F7, modifierFlags: all)
        sleep(1)
        typing("a", goesTo: "two", "前のグループへ")
        let front = try XCTUnwrap(windows.first { $0.layer == 0 }).number
        app.typeKey(.F9, modifierFlags: all)
        XCTAssertTrue(waitFor { self.windows.count == 3 }, "\(windows)")
        sleep(1)
        XCTAssertEqual(windows.map { $0.layer > 0 }, [true, false, false], "\(windows)")
        XCTAssertEqual(windows.first { $0.layer == 0 }?.number, front, "打っていた窓口が、ふつうの窓口の中で手前：\(windows)")
        typing("b", goesTo: "two", "タブの表示をやめた後")
    }

    /// フルスクリーンのタブそのものを見ているときに、タブの表示をやめる・また表示する
    func testHidingTheTabBarOfTheFullScreenTab() throws {
        launch(Self.tabs + ";KeyBind/KeyBind[019]#1=31103")	// F9＝タブの表示
        let normal = windows
        openTabs(["two", "three"])
        toggleFullScreen(true)	// 3 番目
        let front = try XCTUnwrap(windows.first).number
        for letter in ["a", "b"] {
            app.typeKey(.F9, modifierFlags: [])
            sleep(3)
            XCTAssertEqual(windows.first?.number, front, "\(windows)")
            typing(letter, goesTo: "three", "タブの表示を切り替えた後")
        }
        toggleFullScreen(false)
        XCTAssertTrue(waitFor { self.windows.map(\.box.size) == normal.map(\.box.size) }, "もとの大きさ：\(normal) → \(windows)")
        nextTab()
        nextTab()
        XCTAssertEqual(windows.map(\.box.size), normal.map(\.box.size))
        typing("c", goesTo: "two", "2 番目のタブ")
    }

    /// 前のフルスクリーンで重ねて見たタブが隠れたまま、もう一度フルスクリーンにしてからタブの表示をやめる：全部もとの大きさで出る
    /// （隠れている間に画面の様子が変わった窓口を、macOS は見せるときに、前に見えていた大きさに戻す：画面いっぱいの、ふつうの窓口になっていた）
    func testHidingTheTabBarAfterAnEarlierFullScreen() {
        launch(Self.tabs + ";KeyBind/KeyBind[019]#1=31103")	// F9＝タブの表示
        let normal = windows
        toggleFullScreen(true)
        openTabs(["two", "three"])
        toggleFullScreen(false)
        toggleFullScreen(true)
        app.typeKey(.F9, modifierFlags: [])
        sleep(2)
        toggleFullScreen(false)
        XCTAssertTrue(waitFor { self.windows.count == 3 && self.windows.allSatisfy { $0.box.size == normal.first?.box.size } }, "どれももとの大きさ：\(normal) → \(windows)")
        typing("c", goesTo: "three", "フルスクリーンをやめた後")
    }

    /// フルスクリーンのタブを新しいグループに・元のグループに：見ているのはそのまま
    func testSeparatingTheFullScreenTab() throws {
        launch(Self.tabs + ";KeyBind/KeyBind[019]#1=31385;KeyBind/KeyBind[020]#1=31386")	// F9＝新規グループ、F10＝次のグループに移動
        let normal = windows
        openTabs(["two", "three"])
        toggleFullScreen(true)	// 3 番目
        let front = try XCTUnwrap(windows.first).number
        app.typeKey(.F9, modifierFlags: [])
        sleep(3)
        XCTAssertEqual(windows.first?.number, front, "\(windows)")
        typing("a", goesTo: "three", "新しいグループ")
        toggleFullScreen(false)
        sleep(1)
        XCTAssertEqual(windows.map(\.box.size), [normal[0].box.size, normal[0].box.size], "それぞれのグループで 1 つずつ：\(windows)")
        XCTAssertEqual(windows.first?.number, front, "\(windows)")
        typing("b", goesTo: "three", "フルスクリーンをやめた後")
        toggleFullScreen(true)
        app.typeKey(.F10, modifierFlags: [])
        sleep(3)
        XCTAssertEqual(windows.first?.number, front, "\(windows)")
        typing("c", goesTo: "three", "元のグループ")
        toggleFullScreen(false)
        sleep(1)
        XCTAssertEqual(windows.map(\.box.size), [normal[0].box.size], "\(windows)")
        typing("d", goesTo: "three", "またフルスクリーンをやめた後")
        nextTab()
        XCTAssertEqual(windows.map(\.box.size), [normal[0].box.size], "\(windows)")
    }

    // MARK: - 1.0.2：いくつものファイルを一度に開く（SequentialOpener.swift）

    /// 「開く」でこれらのファイルを選んだのと同じ（UITesting.swift）
    private func openMany(_ names: [String]) {
        let board = NSPasteboard(name: Self.commands)
        board.clearContents()
        board.setString("openmany " + names.joined(separator: " "), forType: .string)
    }
    private var frontTitle: String { app.windows.firstMatch.title }

    /// 最後のファイルが先に出て、すぐ打てる：開いている途中に打った字は、全部そのファイルに入る。終わった後の重なりの順は、一つずつ開いたときと同じ
    func testTypingWhileOpeningManyFiles() {
        launch("Common/bDispTabWnd=0")
        let names = (1 ... 30).map { "m\($0).txt" }
        openMany(names)
        XCTAssertTrue(waitFor { self.frontTitle.contains("m30.txt") }, "最後のファイルが出る：\(frontTitle)")
        for letter in ["a", "b", "c", "d", "e", "f"] { app.typeText(letter) }
        XCTAssertTrue(waitFor(timeout: 20) { self.windows.count == 31 }, "\(windows.count)")
        sleep(1)
        XCTAssertEqual(texts.filter { $0.hasPrefix("abcdef") }.count, 1, "\(texts.map { $0.prefix(12) })")
        XCTAssertTrue(frontTitle.contains("m30.txt"), frontTitle)
        XCTAssertEqual(Set(windows.map(\.box.size.width)).count, 1, "\(windows)")
        app.typeKey("s", modifierFlags: .command)
        for name in ["m29.txt", "m28.txt", "m27.txt"] {
            sleep(1)
            app.typeKey("w", modifierFlags: .command)
            XCTAssertTrue(waitFor { self.frontTitle.contains(name) }, "閉じると \(name)：\(frontTitle)")
        }
    }

    /// App に頼んで、返事（UITesting の status と同じ形）を待つ
    @discardableResult
    private func ask(_ command: String) -> String {
        let board = NSPasteboard(name: Self.commands)
        board.clearContents()
        board.setString(command, forType: .string)
        for _ in 0 ..< 100 {
            usleep(100_000)
            if let answer = board.string(forType: .string), answer.hasPrefix("DONE") { return answer }
        }
        XCTFail("返事がない：\(command)")
        return ""
    }
    /// 編集窓口の題名と、今の操作スペースで見えているか
    private var states: [(title: String, isHere: Bool)] {
        (ask("status").components(separatedBy: "windows=").last?.components(separatedBy: " alert").first?.components(separatedBy: ";") ?? []).map {
            let parts = $0.components(separatedBy: "|")
            return (parts[0], parts.count > 2 && parts[1] == "1" && parts[2] == "1")
        }
    }

    /// まとめないで 30 個のファイルを開いている途中で action。中ほどのファイルを開く前に終わっていることも確かめる
    private func whileOpeningManyFiles(_ settings: String, _ action: () -> Void) {
        launch(settings)
        openMany(manyNames)
        XCTAssertTrue(waitFor { self.frontTitle.contains("p30.txt") }, frontTitle)
        action()
    }
    private let manyNames = (1 ... 30).map { "p\($0).txt" }
    /// 全部の窓口がふつうの大きさで見えていて、重なりの順は一つずつ開いたときと同じ（最後のファイルが手前）
    private func checkManyFiles(_ name: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(waitFor(timeout: 30) { self.windows.count == 31 }, "\(name)：\(windows.count) 個", file: file, line: line)
        XCTAssertTrue(waitFor { Set(self.windows.map { "\($0.box.size)" }).count == 1 }, "\(name)：\(windows)", file: file, line: line)	// 出てくる動きが終わるまで
        let titles = app.windows.allElementsBoundByIndex.map { $0.title.components(separatedBy: " ")[0] }
        XCTAssertEqual(titles, manyNames.reversed() + ["(無題)1"], name, file: file, line: line)
    }
    private static let separate = ["Common/bDispTabWnd=0", "Common/bDispTabWnd=1;Common/bDispTabWndMultiWin=1"]

    /// 途中で最後のファイルをフルスクリーンに：ほかはデスクトップの窓口（macOS のタブになったり、一つずつ全部フルスクリーンになったりしない）
    func testFullScreenWhileOpeningManyFiles() {
        for settings in Self.separate {
            whileOpeningManyFiles(settings) { app.typeKey("f", modifierFlags: [.command, .control]) }
            XCTAssertTrue(waitFor(timeout: 30) { self.isFull && self.states.count == 31 }, "\(windows)")
            sleep(2)
            XCTAssertEqual(states.filter(\.isHere).map(\.title), ["p30.txt"], "\(settings)：ほかはデスクトップ")
            check(settings, types: "a")
            toggleFullScreen(false)
            checkManyFiles(settings)
            app.terminate()
        }
    }

    /// 途中で App を隠した：また現れない。出したら続き
    func testHidingTheAppWhileOpeningManyFiles() {
        whileOpeningManyFiles(Self.separate[0]) { app.typeKey("h", modifierFlags: .command) }
        XCTAssertTrue(waitFor { self.windows.isEmpty }, "\(windows)")
        sleep(3)
        XCTAssertEqual(windows, [], "また現れた")
        app.activate()
        checkManyFiles("出した後")
    }

    /// 途中で Finder へ：手前に来ない。後ろで全部開いて、順は同じ
    func testVisitingAnotherAppWhileOpeningManyFiles() {
        let finder = "com.apple.finder"
        whileOpeningManyFiles(Self.separate[1]) { XCUIApplication(bundleIdentifier: finder).activate() }
        XCTAssertTrue(waitFor(timeout: 30) { self.states.count == 31 })
        sleep(1)
        XCTAssertEqual(NSWorkspace.shared.frontmostApplication?.bundleIdentifier, finder)
        app.activate()
        checkManyFiles("戻った後")
    }

    /// 途中でほかの操作スペースへ：そこには出てこない。戻ったら続き
    func testVisitingAnotherSpaceWhileOpeningManyFiles() {
        whileOpeningManyFiles(Self.separate[0]) { XCTAssertTrue(ask("away").contains("away=")) }
        sleep(3)
        XCTAssertEqual(states.filter(\.isHere).map(\.title), [])
        XCTAssertLessThan(states.count, 31, "出すのを待っている")
        XCTAssertTrue(ask("back").contains("back="))
        app.activate()
        checkManyFiles("戻った後")
    }

    /// フルスクリーンのタブを見ながら：画面いっぱいのまま。ほかのタブも、選ぶと画面いっぱい。やめたら、どのタブももとの大きさ
    func testOpeningManyFilesInFullScreen() {
        launch(Self.tabs)
        let normal = windows, names = ["one.txt", "two.txt", "three.txt", "four.txt"]
        toggleFullScreen(true)
        let full = windows.first { $0.box.width == screen.width }?.box
        openMany(names)
        XCTAssertTrue(waitFor { self.tabs.dropFirst() == ["one.txt", "two.txt", "three.txt", "[four.txt]"] }, "\(tabs)")
        XCTAssertTrue(waitFor { self.windows.allSatisfy { $0.box == full } }, "\(windows)、はじめは \(String(describing: full))")
        check("開いた後", types: "a")
        for time in 1 ... 5 {
            nextTab()
            XCTAssertTrue(waitFor { self.windows.allSatisfy { $0.box == full } }, "\(time) 回目：\(windows)")
        }
        XCTAssertEqual(tabs.last, "[four.txt (更新)]", "一回りした：\(tabs)")
        toggleFullScreen(false)
        for time in 1 ... 5 {
            XCTAssertTrue(waitFor { self.windows.map(\.box.size) == normal.map(\.box.size) }, "やめた後 \(time) 回目：\(normal) → \(windows)")
            nextTab()
        }
    }

    /// タブを使わないで、フルスクリーンの窓口を見ながら（macOS のタブになる）：前と同じく、最後のファイルが手前で、画面いっぱい
    func testOpeningManyFilesInFullScreenWithoutTabs() {
        launch("Common/bDispTabWnd=0")
        toggleFullScreen(true)
        openMany(["one.txt", "two.txt", "three.txt"])
        XCTAssertTrue(waitFor { self.frontTitle.contains("three.txt") }, frontTitle)
        sleep(2)
        check("開いた後", types: "a")
        XCTAssertTrue(frontTitle.contains("three.txt"), frontTitle)
        XCTAssertEqual(texts.filter { $0.hasPrefix("a") }.count, 1, "\(texts)")
    }

    // MARK: - D67：「常に手前に表示」とフルスクリーン

    func testTopMostWindowInFullScreen() {
        launch("KeyBind/KeyBind[019]#1=31334")	// F9＝常に手前に表示
        let normal = windows
        XCTAssertEqual(normal.first?.layer, 0)
        app.typeKey(.F9, modifierFlags: [])
        XCTAssertTrue(waitFor { self.windows.first?.layer == 3 }, "常に手前：\(windows)")
        toggleFullScreen(true)
        check("常に手前に表示のままフルスクリーン", types: "a")
        toggleFullScreen(false)
        XCTAssertTrue(waitFor { self.windows == [Window(number: 0, layer: 3, box: normal[0].box)] }, "はじめの大きさ、「常に手前」のまま：\(normal) → \(windows)")
        app.typeKey(.F9, modifierFlags: [])
        XCTAssertTrue(waitFor { self.windows == normal }, "\(windows)")
        // フルスクリーンの中でオンにする
        toggleFullScreen(true)
        app.typeKey(.F9, modifierFlags: [])
        sleep(1)
        check("フルスクリーンの中で常に手前に表示", types: "b")
        toggleFullScreen(false)
        XCTAssertTrue(waitFor { self.windows.map(\.box) == normal.map(\.box) }, "\(normal) → \(windows)")
    }

    // MARK: - C47：「絵文字と記号」の小さい一覧を出したまま保存する

    /// macOS の「絵文字と記号」（別のプロセス）が編集画面の上に出している小さい一覧の数
    private var smallEmojiLists: Int {
        guard let editor = windows.first?.box else { return 0 }
        let all = (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]) ?? []
        return all.filter { info in
            guard let pid = info[kCGWindowOwnerPID as String] as? pid_t, NSRunningApplication(processIdentifier: pid)?.bundleIdentifier == "com.apple.CharacterPaletteIM",
                  let box = (info[kCGWindowBounds as String] as? NSDictionary).flatMap({ CGRect(dictionaryRepresentation: $0) }) else { return false }
            return editor.intersects(box) && box.height < 100
        }.count
    }

    /// 語を選んで「絵文字と記号」：macOS は語を「変換中の文字」にして（文書からは外れる）、合う絵文字の小さい一覧を出す。
    /// そのまま ⌘S：語は本文に戻り、一覧は閉じて、そのあとの矢印・打った字は本文に効く。この小さい一覧を出さない macOS では飛ばす
    func testSavingWithTheSmallEmojiList() throws {
        let text = "apple banana cherry\nsecond line\n"
        launch(extra: ["-SakuraUITestingOpenFile", "emoji.txt"])
        app.typeKey("a", modifierFlags: .command)
        app.typeText(text)
        app.typeKey("s", modifierFlags: .command)
        app.typeKey(.upArrow, modifierFlags: .command)
        for _ in 0 ..< 6 { app.typeKey(.rightArrow, modifierFlags: []) }
        for _ in 0 ..< 6 { app.typeKey(.rightArrow, modifierFlags: .shift) }
        XCTAssertEqual(texts, [text])
        app.menuBars.menuBarItems["編集"].click()
        app.menuBars.menuItems["絵文字と記号"].firstMatch.click()
        guard waitFor(timeout: 5, { self.smallEmojiLists > 0 && self.texts == ["apple  cherry\nsecond line\n"] }) else {
            app.typeKey(.escape, modifierFlags: [])
            throw XCTSkip("この macOS は、選んだ語に合う絵文字の小さい一覧を出さない：\(texts)")
        }
        app.typeKey("s", modifierFlags: .command)
        XCTAssertTrue(waitFor { self.smallEmojiLists == 0 }, "保存したら一覧は閉じる")
        XCTAssertEqual(texts, [text], "語は本文に戻る")
        XCTAssertFalse(app.windows.firstMatch.title.contains("更新"), "保存した後に変わっていない：\(app.windows.firstMatch.title)")
        app.typeKey(.rightArrow, modifierFlags: [])
        app.typeText("x")
        XCTAssertTrue(waitFor { self.texts == ["apple banana xcherry\nsecond line\n"] }, "続けて打てる：\(texts)")
    }

    // MARK: - フォントのパネル

    /// 「フォント設定」を出した窓口を閉じた後も、開いたままのパネルで選んだ大きさは残りの窓口に効き、設定画面の「フォント...」も開ける。
    /// macOS 15 までの NSFontManager は、なくなった窓口を忘れない：前は、どちらも App が落ちた
    func testFontPanelAfterClosingItsWindow() {
        launch()
        app.typeText(String(repeating: "\n", count: 60))
        app.typeKey(.upArrow, modifierFlags: .command)
        /// 編集画面の上から 300 の所の行番号（字が大きいほど小さい）
        func row() -> Int {
            editor.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 80, dy: 300)).click()
            usleep(300_000)
            return (app.staticTexts["statusBar.rowCol"].firstMatch.value as? String ?? "").split { !$0.isNumber }.first.flatMap { Int($0) } ?? 0
        }
        func choose(_ title: String) {
            let menu = app.menuBars.menuBarItems["設定"]
            menu.click()
            menu.menuItems.matching(NSPredicate(format: "title BEGINSWITH %@ AND NOT (title CONTAINS '一覧')", title)).firstMatch.click()
        }
        var panel: XCUIElement { app.dialogs["フォント"].exists ? app.dialogs["フォント"].firstMatch : app.windows["フォント"].firstMatch }
        let small = row()
        XCTAssertGreaterThan(small, 10)
        app.typeKey("n", modifierFlags: .command)
        XCTAssertTrue(waitFor { self.windows.filter { $0.layer == 0 }.count == 2 }, "\(windows)")
        choose("フォント設定")
        XCTAssertTrue(waitFor { panel.exists }, "フォントのパネル")
        app.typeKey("w", modifierFlags: .command)
        XCTAssertTrue(waitFor { self.windows.filter { $0.layer == 0 }.count == 1 }, "出した窓口を閉じた：\(windows)")
        XCTAssertTrue(panel.exists, "パネルは開いたまま")
        let size = panel.comboBoxes.firstMatch.exists ? panel.comboBoxes.firstMatch : panel.textFields.firstMatch
        size.click()
        size.typeKey("a", modifierFlags: .command)
        size.typeText("30")
        size.typeKey(.tab, modifierFlags: [])
        usleep(700_000)
        panel.buttons[XCUIIdentifierCloseWindow].firstMatch.click()
        XCTAssertTrue(waitFor { !panel.exists })
        let large = row()
        XCTAssertTrue(large > 0 && large * 3 < small * 2, "残りの窓口の字が大きくなる：\(small) 行 → \(large) 行")

        choose("タイプ別設定")
        let settings = app.windows["TypeSettings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 5))
        settings.staticTexts["TypeSettingsPage_スクリーン"].click()
        settings.buttons["IDC_BUTTON_TYPEFONT"].firstMatch.click()
        XCTAssertTrue(waitFor { panel.exists }, "設定画面からフォントのパネル")
        panel.buttons["キャンセル"].firstMatch.click()
        XCTAssertTrue(waitFor { !panel.exists })
        settings.buttons["TypeSettingsCancel"].click()
        XCTAssertTrue(waitFor { !settings.exists })
        XCTAssertEqual(row(), large, "閉じただけでは変わらない")
    }

    // MARK: - C46：フルスクリーンのまま終わった後の、次の窓口の大きさ

    func testSizeAfterQuittingInFullScreen() {
        let home = "fix9-\(UUID().uuidString.prefix(8))"
        launch(home: home)
        let normal = windows
        toggleFullScreen(true)
        app.typeKey("q", modifierFlags: .command)
        XCTAssertTrue(app.wait(for: .notRunning, timeout: 10))
        launch(home: home)
        XCTAssertTrue(waitFor { self.windows.map(\.box.size) == normal.map(\.box.size) }, "フルスクリーンにする前の大きさ：\(normal) → \(windows)")
    }
}
