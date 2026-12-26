// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge
import XCTest

/// 功能键栏（ファンクションキー）只在自己的窗口在前面时每 0.1 秒看一次修饰键（1.0.2）。
/// 以前每个窗口（藏着的标签也是）都有自己的计时器，什么都不做时 CPU 也每秒醒「窗口数 × 10」次。
/// 切到前面时马上是对的：后面的期间按下・放开的修饰键、能不能用
final class FunctionKeyBarTests: XCTestCase {
    /// 在不在前面由测试决定的窗口
    private final class Window: NSWindow {
        var inFront = false {
            didSet { NotificationCenter.default.post(name: inFront ? NSWindow.didBecomeKeyNotification : NSWindow.didResignKeyNotification, object: self) }
        }
        override var isKeyWindow: Bool { inFront }
    }

    private var windows: [Window] = []
    private var documents: [SakuraDocument] = []
    private var saved: [String: String] = [:]
    private static let keys = [FunctionKeyBarView.settingKey, "nFUNCKEYWND_Place", "bDispTabWnd"]

    override func setUp() {
        _ = TestCore.home
        _ = NSApplication.shared
        for key in Self.keys { saved[key] = EditorCore.commonSetting(section: "Common", key: key) }
        FunctionKeyBarView.currentModifierFlags = { [] }
    }

    override func tearDown() {
        FunctionKeyBarView.currentModifierFlags = { NSEvent.modifierFlags }
        for window in windows { window.close() }
        windows = []
        for document in documents { document.close() }
        documents = []
        _ = EditorCore.setCommonSettings(saved, section: "Common")
    }

    /// 窗口和里面的功能键栏
    private func makeBar(_ view: EditorTextView? = nil) throws -> (window: Window, bar: FunctionKeyBarView) {
        let window = Window(contentRect: NSRect(x: 0, y: 0, width: 800, height: 60), styleMask: [.titled], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        windows.append(window)
        let bar = FunctionKeyBarView(frame: NSRect(x: 0, y: 0, width: 800, height: 22))
        bar.textView = view
        try XCTUnwrap(window.contentView).addSubview(bar)
        return (window, bar)
    }

    /// 正在动的计时器
    private func timer(_ bar: FunctionKeyBarView) -> Timer? {
        let timer = Mirror(reflecting: bar).descendant("timer") as? Timer
        return timer?.isValid == true ? timer : nil
    }

    private func assertShows(_ bar: FunctionKeyBarView, modifiers: Int, _ message: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(bar.currentModifiers, modifiers, message, file: file, line: line)
        let codes = (0..<12).map { FunctionKeyBarView.command(forKey: $0, modifiers: modifiers) }
        XCTAssertEqual(bar.codes, codes, message, file: file, line: line)
        XCTAssertEqual(bar.buttons.map(\.title), codes.map { $0 == 0 ? "" : RecentMenu.labelWithoutMnemonic(EditorCore.name(ofCommand: $0)) },
                       message, file: file, line: line)
    }

    /// 计时器只有前面的窗口有。以前每个窗口都有
    func testOnlyTheFrontWindowHasATimer() throws {
        let all = try (0..<5).map { _ in try makeBar() }
        XCTAssertEqual(all.filter { timer($0.bar) != nil }.count, 0, "后面的窗口")
        all[2].window.inFront = true
        XCTAssertEqual(all.map { timer($0.bar) != nil }, [false, false, true, false, false])
        all[2].window.inFront = false
        all[4].window.inFront = true
        XCTAssertEqual(all.map { timer($0.bar) != nil }, [false, false, false, false, true])
        all[4].window.inFront = false
        XCTAssertEqual(all.filter { timer($0.bar) != nil }.count, 0, "切到别的 App")
    }

    /// 真的编辑窗口（标签合在一起时藏着的窗口）也一样
    func testHiddenTabsHaveNoTimer() throws {
        _ = EditorCore.setCommonSettings([FunctionKeyBarView.settingKey: "1", "nFUNCKEYWND_Place": "1", "bDispTabWnd": "1"], section: "Common")
        for _ in 0..<4 {
            let document = SakuraDocument()
            NSDocumentController.shared.addDocument(document)
            document.makeWindowControllers()
            documents.append(document)
        }
        let bars = try documents.map { try XCTUnwrap($0.editorWindowController?.functionKeyBarView) }
        XCTAssertEqual(bars.filter { timer($0) != nil }.count, 0)
    }

    /// 在前面时：按下・放开修饰键，文字跟着变
    func testLabelsFollowTheModifierKeysInFront() throws {
        let (window, bar) = try makeBar()
        window.inFront = true
        for (flags, modifiers) in [(NSEvent.ModifierFlags.shift, 1), ([], 0), ([.shift, .option], 5)] {
            FunctionKeyBarView.currentModifierFlags = { flags }
            let limit = Date(timeIntervalSinceNow: 5)
            while bar.currentModifiers != modifiers && Date() < limit { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01)) }
            assertShows(bar, modifiers: modifiers, "\(modifiers)")
        }
    }

    /// 在后面的期间按下・放开的键：切到前面的那一刻就是对的，不用等 0.1 秒
    func testLabelsAreRightTheMomentTheWindowComesToTheFront() throws {
        let (window, bar) = try makeBar()
        assertShows(bar, modifiers: 0, "刚打开")
        FunctionKeyBarView.currentModifierFlags = { .shift }
        window.inFront = true
        assertShows(bar, modifiers: 1, "按着 Shift 切过来")
        window.inFront = false
        FunctionKeyBarView.currentModifierFlags = { [] }
        window.inFront = true
        assertShows(bar, modifiers: 0, "放开以后切过来")
    }

    /// 能不能用（灰色）也是切到前面的那一刻就对
    func testEnabledStateIsRightTheMomentTheWindowComesToTheFront() throws {
        let document = SakuraDocument()
        document.makeWindowControllers()
        documents.append(document)
        let view = try XCTUnwrap(document.editorWindowController?.textView)
        let (window, bar) = try makeBar(view)
        let expected = { bar.codes.map { $0 != 0 && CommandTable.validate($0, from: view).enabled } }
        window.inFront = true
        XCTAssertEqual(bar.buttons.map(\.isEnabled), expected())
        window.inFront = false
        for button in bar.buttons { button.isEnabled.toggle() }	// 后面的期间状态变了
        window.inFront = true
        XCTAssertEqual(bar.buttons.map(\.isEnabled), expected())
    }

    /// 关掉窗口・不显示功能键栏以后不留在内存里（计时器不拿着它）
    func testClosingReleasesTheBar() throws {
        weak var released: FunctionKeyBarView?
        try autoreleasepool {
            let (window, bar) = try makeBar()
            window.inFront = true
            released = bar
            XCTAssertNotNil(timer(bar))
            bar.removeFromSuperview()
            XCTAssertNil(timer(bar))
        }
        XCTAssertNil(released)
    }
}
