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

    override func setUpWithError() throws { continueAfterFailure = false }

    override func tearDown() {
        if let app, app.state != .notRunning { app.terminate() }
        app = nil
    }

    // MARK: - 共通の操作

    private func launch(_ settings: String = "", home: String = "fix9-\(UUID().uuidString.prefix(8))") {
        app = XCUIApplication()
        app.launchArguments = ["-SakuraUITesting", "YES", "-ApplePersistenceIgnoreState", "YES", "-AppleLanguages", "(ja)", "-SakuraUITestingHome", home] + (settings.isEmpty ? [] : ["-SakuraUITestingSettings", settings])
        app.launch()
        XCTAssertTrue(editor.waitForExistence(timeout: 15))
        XCTAssertTrue(waitFor { self.windows.count == 1 }, "\(windows)")
        editor.click()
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
        let layer: Int, box: CGRect
        var description: String { "段 \(layer) \(Int(box.minX)),\(Int(box.minY)) \(Int(box.width))×\(Int(box.height))" }
    }

    /// 画面に出ている、この App の編集画面（手前から）
    private var windows: [Window] {
        let id = "com.hanagumo.texteditor", all = (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]) ?? []
        let pids = NSWorkspace.shared.runningApplications.filter { $0.bundleIdentifier?.hasPrefix(id) == true && !$0.isTerminated && $0.bundleIdentifier?.contains("xctrunner") != true }.map { Int($0.processIdentifier) }
        let tested = testedPID.map { [$0] } ?? pids
        return all.compactMap { info in
            guard let pid = info[kCGWindowOwnerPID as String] as? Int, tested.contains(pid), ((info[kCGWindowAlpha as String] as? Double) ?? 1) > 0.05, let layer = info[kCGWindowLayer as String] as? Int, layer < 20,
                  let box = (info[kCGWindowBounds as String] as? NSDictionary).flatMap({ CGRect(dictionaryRepresentation: $0) }), box.width > 200, box.height > 100 else { return nil }
            return Window(layer: layer, box: box)
        }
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
        for time in 1 ... 5 {
            app.typeKey(.tab, modifierFlags: .control)
            XCTAssertTrue(waitFor { self.windows.first?.box == full }, "⌃Tab \(time) 回目：\(windows)、はじめは \(String(describing: full))")
        }
        sleep(3)
        check("⌃Tab の後", types: "b")
        toggleFullScreen(false)
        XCTAssertTrue(waitFor { self.windows.map(\.box.size) == normal.map(\.box.size) }, "もとの大きさに戻る：\(normal) → \(windows)")
        for time in 1 ... 5 {
            app.typeKey(.tab, modifierFlags: .control)
            usleep(600_000)
            XCTAssertEqual(windows.map(\.box.size), normal.map(\.box.size), "フルスクリーンをやめた後の ⌃Tab \(time) 回目")
        }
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
        XCTAssertTrue(waitFor { self.windows == [Window(layer: 3, box: normal[0].box)] }, "はじめの大きさ、「常に手前」のまま：\(normal) → \(windows)")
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
