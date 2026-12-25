// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import XCTest

/// 没有别的窗口时打开大文件，App 不自己退出（1.0.2，LastWindowCheck.swift）。
///
/// 进度的小窗口关掉以后、文件的窗口出来以前，一个窗口也没有。AppKit 这时来问「最后一个窗口关了，要不要退出」。
/// 平时这段时间很短，偶尔才碰上；测试用 `-SakuraUITestingOpenGap` 把它拉长，每次都碰上。
/// 真的关掉最后一个窗口・取消了打开（没有窗口留下）时，和以前一样退出。
/// （标签栏的「最後のファイルを閉じたとき(無題)文書を残す」默认是开的，关掉最后一个文件会留下(無題)，所以那个测试把它关掉。
/// 留下(無題)由 Retest8FixUITests 确认）
final class LastWindowUITests: XCTestCase {
    private var app: XCUIApplication!
    private var folder: URL!

    override func setUpWithError() throws {
        continueAfterFailure = false
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("last-window-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDown() {
        if app?.state != .notRunning { app?.terminate() }
        app = nil
        try? FileManager.default.removeItem(at: folder)
    }

    private func launchOpening(_ extra: [String] = [], fileExists: Bool = true) throws {
        let file = folder.appendingPathComponent("large.txt")
        if fileExists { try Data(String(repeating: "0123456789 abcdefghij\n", count: 200_000).utf8).write(to: file) }
        let trigger = folder.appendingPathComponent("open")
        app = XCUIApplication()
        app.launchArguments = ["-SakuraUITesting", "YES", "-ApplePersistenceIgnoreState", "YES", "-AppleLanguages", "(ja)",
                               "-SakuraUITestingOpenPath", file.path, "-SakuraUITestingOpenGap", "1.5",
                               "-SakuraUITestingOpenWhenExists", trigger.path] + extra
        app.launch()
        XCTAssertFalse(app.wait(for: .notRunning, timeout: 1), "还没有打开文件：没有窗口也不退出（启动时）")
        try Data().write(to: trigger)
    }

    private var documentWindow: XCUIElement {
        app.windows.matching(NSPredicate(format: "title BEGINSWITH %@", "large.txt – ")).firstMatch
    }

    /// 打开以后窗口出来，App 还在；关掉这个窗口（最后一个）时退出
    func testAppStaysWhileOpeningLargeFileAndQuitsWhenItIsClosed() throws {
        try launchOpening(["-SakuraUITestingSettings", "Common/bTab_RetainEmptyWin=0"])
        XCTAssertTrue(documentWindow.waitForExistence(timeout: 30), "文件的窗口出来了（App 没有自己退出）")
        XCTAssertFalse(app.wait(for: .notRunning, timeout: 2), "打开以后也不退出")
        XCTAssertTrue(documentWindow.exists)
        app.typeKey("w", modifierFlags: .command)
        XCTAssertTrue(app.wait(for: .notRunning, timeout: 10), "关掉最后一个窗口时 App 退出")
    }

    /// 读的途中取消、没有别的窗口：App 退出（不会留下没有窗口的 App）
    func testAppQuitsWhenOpeningIsCanceledWithoutWindows() throws {
        try launchOpening(["-SakuraUITestingCancelOpen", "YES"])
        XCTAssertTrue(app.wait(for: .notRunning, timeout: 20), "取消以后没有窗口：App 退出")
    }

    /// 打不开（文件不存在）、没有别的窗口：先出错误的对话框，关掉以后 App 退出
    func testAppQuitsAfterOpenErrorWithoutWindows() throws {
        try launchOpening(fileExists: false)
        let button = app.dialogs.buttons.firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 20), "错误的对话框")
        XCTAssertFalse(app.wait(for: .notRunning, timeout: 2), "对话框出着的时候不退出")
        button.click()
        XCTAssertTrue(app.wait(for: .notRunning, timeout: 10), "关掉错误的对话框以后没有窗口：App 退出")
    }
}
