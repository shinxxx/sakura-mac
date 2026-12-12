// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import CoreText
import EditorBridge
import XCTest

/// 性能第 4 步「多开不卡」的测试：开很多窗口时，不是手前的窗口不占时间，关掉以后东西都放掉。
///
/// - 光标只在 key 窗口闪（别的窗口的光标一直亮着，不跑定时器）
/// - 窗口栏（状态栏・工具栏・标签栏）：手前的窗口马上更新，别的窗口稍后一起更新，看不见的窗口等看得见时再更新；更新后的内容一样
/// - 栏的显示设置用记住的值读，设置一变马上跟着变
/// - 自动保存・更新监视：全 App 一个 500 ms 定时器，每个文档的调用和以前一样
/// - 已经启用的字体名字记下来，字体变了作废
/// - 关掉窗口后，文档・窗口・编辑画面・核心库的文档都被释放
final class ManyWindowsTests: XCTestCase {
    private var documents: [SakuraDocument] = []
    private var saved: [String: String] = [:]
    private static let keys = ["bDispTOOLBAR", "bDispSTATUSBAR", "bDispTabWnd", "bDispTabWndMultiWin", "eTabPosition", "bCheckFileTimeStamp"]
    private var savedCaretBlinks: ((NSWindow?) -> Bool)!
    private var savedDelay: TimeInterval = 0

    override func setUpWithError() throws {
        _ = TestCore.home
        _ = NSApplication.shared
        for key in Self.keys { saved[key] = EditorCore.commonSetting(section: "Common", key: key) ?? "" }
        _ = EditorCore.setCommonSettings(["bDispTOOLBAR": "1", "bDispSTATUSBAR": "1", "bDispTabWnd": "0",
                                          "bDispTabWndMultiWin": "1", "eTabPosition": "0"], section: "Common")
        savedCaretBlinks = EditorTextView.caretBlinks
        savedDelay = EditorWindowController.backgroundBarRefreshDelay
    }

    override func tearDown() {
        EditorTextView.caretBlinks = savedCaretBlinks
        EditorWindowController.barRefreshKindOverride = nil
        EditorWindowController.backgroundBarRefreshDelay = savedDelay
        for document in documents { document.close() }
        documents = []
        _ = EditorCore.setCommonSettings(saved, section: "Common")
        NotificationCenter.default.post(name: WindowBarSettings.didChangeNotification, object: nil)
    }

    private func untitled() throws -> EditorWindowController {
        let document = SakuraDocument()
        document.makeWindowControllers()
        documents.append(document)
        return try XCTUnwrap(document.editorWindowController)
    }

    private func type(_ view: EditorTextView, _ text: String) {
        view.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
    }

    private func spin(_ seconds: TimeInterval) {
        RunLoop.main.run(until: Date(timeIntervalSinceNow: seconds))
    }

    // MARK: - 光标

    /// 只有 key 窗口的光标闪：不是 key 时不跑定时器、光标亮着；成为 key 时开始闪，不再是 key 时停
    func testCaretBlinksOnlyInKeyWindow() throws {
        var key = false
        EditorTextView.caretBlinks = { _ in key }
        let controller = try untitled()
        let view = controller.textView
        let window = try XCTUnwrap(controller.window)
        XCTAssertTrue(window.makeFirstResponder(view))
        spin(0.05)	// becomeFirstResponder 里的 async
        XCTAssertFalse(view.isCaretBlinking, "不是 key 的窗口不跑闪烁的定时器")
        XCTAssertTrue(view.isCaretBlinkOn, "光标亮着")

        // 打字・移动光标也不会让定时器跑起来
        type(view, "abc")
        view.moveLeft(nil)
        XCTAssertFalse(view.isCaretBlinking)
        XCTAssertTrue(view.isCaretBlinkOn)

        key = true
        NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: window)
        XCTAssertTrue(view.isCaretBlinking, "成为 key：开始闪")
        XCTAssertTrue(view.isCaretBlinkOn)

        key = false
        NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: window)
        XCTAssertFalse(view.isCaretBlinking, "不再是 key：停")
        XCTAssertTrue(view.isCaretBlinkOn, "停的时候光标亮着")
    }

    /// 别的窗口的 key 状态变化和这个窗口无关
    func testOtherWindowKeyChangeDoesNotStartBlink() throws {
        var keyWindow: NSWindow?
        EditorTextView.caretBlinks = { $0 === keyWindow && $0 != nil }
        let a = try untitled(), b = try untitled()
        for c in [a, b] { XCTAssertTrue(try XCTUnwrap(c.window).makeFirstResponder(c.textView)) }
        spin(0.05)
        keyWindow = a.window
        NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: a.window)
        XCTAssertTrue(a.textView.isCaretBlinking)
        XCTAssertFalse(b.textView.isCaretBlinking, "50 个窗口里只有一个光标在闪")
        // 切到 b
        keyWindow = b.window
        NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: a.window)
        NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: b.window)
        XCTAssertFalse(a.textView.isCaretBlinking)
        XCTAssertTrue(b.textView.isCaretBlinking)
    }

    /// 闪烁的间隔：系统没有设置时 0.53 秒（Windows 的默认 530 ms。以前成了 0.2 秒，闪得太快），设了的值照用（下限 0.2 秒）
    func testCaretBlinkIntervalDefaultsTo530ms() throws {
        XCTAssertEqual(EditorTextView.caretBlinkInterval(0), 0.53)
        XCTAssertEqual(EditorTextView.caretBlinkInterval(-1), 0.53)
        XCTAssertEqual(EditorTextView.caretBlinkInterval(.nan), 0.53)
        XCTAssertEqual(EditorTextView.caretBlinkInterval(5000), 0.53)
        XCTAssertEqual(EditorTextView.caretBlinkInterval(560), 0.56)
        XCTAssertEqual(EditorTextView.caretBlinkInterval(1000), 1.0)
        XCTAssertEqual(EditorTextView.caretBlinkInterval(50), 0.2)
        // 实际的定时器
        EditorTextView.caretBlinks = { _ in true }
        let key = "NSTextInsertionPointBlinkPeriodOn"
        let saved = UserDefaults.standard.object(forKey: key)
        defer {
            if let saved { UserDefaults.standard.set(saved, forKey: key) } else { UserDefaults.standard.removeObject(forKey: key) }
        }
        UserDefaults.standard.removeObject(forKey: key)
        let controller = try untitled()
        let view = controller.textView
        let window = try XCTUnwrap(controller.window)
        XCTAssertTrue(window.makeFirstResponder(view))
        NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: window)
        if UserDefaults.standard.object(forKey: key) == nil {	// 系统全局没有设置（平时都是这样）
            XCTAssertEqual(view.caretBlinkIntervalForTesting, 0.53)
        }
        UserDefaults.standard.set(800, forKey: key)
        view.setCaret(EditorPosition(line: 0, column: 0))
        NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: window)
        XCTAssertEqual(view.caretBlinkIntervalForTesting, 0.8)
    }

    /// 停的时候光标正好灭着：让它亮，并且重画光标的地方
    func testCaretIsLitWhenBlinkStops() throws {
        var key = true
        EditorTextView.caretBlinks = { _ in key }
        UserDefaults.standard.set(200, forKey: "NSTextInsertionPointBlinkPeriodOn")
        defer { UserDefaults.standard.removeObject(forKey: "NSTextInsertionPointBlinkPeriodOn") }
        let controller = try untitled()
        let view = controller.textView
        let window = try XCTUnwrap(controller.window)
        XCTAssertTrue(window.makeFirstResponder(view))
        NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: window)
        XCTAssertTrue(view.isCaretBlinking)
        // 等到灭
        let limit = Date(timeIntervalSinceNow: 3)
        while view.isCaretBlinkOn && Date() < limit { spin(0.02) }
        XCTAssertFalse(view.isCaretBlinkOn, "定时器让光标灭了")
        key = false
        NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: window)
        XCTAssertTrue(view.isCaretBlinkOn)
        XCTAssertFalse(view.isCaretBlinking)
    }

    // MARK: - 窗口栏

    private func barTexts(_ controller: EditorWindowController) throws -> [String] {
        let bar = try XCTUnwrap(controller.statusBar)
        return StatusBarView.Part.allCases.filter { $0 != .message }.map { bar.text($0) }
    }

    /// 手前的窗口：窗口的更新（NSWindow.didUpdateNotification）马上反映到状态栏
    func testFrontWindowBarsRefreshAtOnce() throws {
        EditorWindowController.barRefreshKindOverride = { _ in .now }
        let controller = try untitled()
        controller.updateWindowBars()
        let before = try barTexts(controller)
        type(controller.textView, "hello\nworld")
        NotificationCenter.default.post(name: NSWindow.didUpdateNotification, object: controller.window)
        let after = try barTexts(controller)
        XCTAssertNotEqual(before, after, "行・桁が変わった")
        XCTAssertFalse(controller.barsNeedUpdate)
    }

    /// 不是手前的窗口：先不更新，稍后一起更新；更新后的内容和直接更新一样
    func testBackgroundWindowBarsRefreshLater() throws {
        EditorWindowController.barRefreshKindOverride = { _ in .later }
        EditorWindowController.backgroundBarRefreshDelay = 0.05
        var controllers: [EditorWindowController] = []
        for _ in 0..<(EditorWindowController.backgroundBarRefreshChunk * 2 + 1) { controllers.append(try untitled()) }
        for c in controllers { c.updateWindowBars() }
        let before = try controllers.map(barTexts)
        for (i, c) in controllers.enumerated() {
            type(c.textView, String(repeating: "x", count: i + 1) + "\nab")
            NotificationCenter.default.post(name: NSWindow.didUpdateNotification, object: c.window)
        }
        XCTAssertEqual(try controllers.map(barTexts), before, "还没更新")
        XCTAssertTrue(controllers.allSatisfy(\.barsNeedUpdate))
        // 稍后（分几回）全部更新
        let limit = Date(timeIntervalSinceNow: 3)
        while controllers.contains(where: \.barsNeedUpdate) && Date() < limit { spin(0.02) }
        XCTAssertFalse(controllers.contains(where: \.barsNeedUpdate))
        let later = try controllers.map(barTexts)
        XCTAssertNotEqual(later, before)
        // 和直接更新一样
        for c in controllers { c.updateWindowBars() }
        XCTAssertEqual(try controllers.map(barTexts), later)
    }

    /// 看不见的窗口：不更新，看得见时（遮挡状态变化）再更新
    func testHiddenWindowBarsRefreshWhenShown() throws {
        var kind = EditorWindowController.BarRefreshKind.hidden
        EditorWindowController.barRefreshKindOverride = { _ in kind }
        EditorWindowController.backgroundBarRefreshDelay = 0.02
        let controller = try untitled()
        controller.updateWindowBars()
        let before = try barTexts(controller)
        type(controller.textView, "hello\nworld")
        NotificationCenter.default.post(name: NSWindow.didUpdateNotification, object: controller.window)
        spin(0.15)
        XCTAssertEqual(try barTexts(controller), before, "看不见的窗口不更新")
        XCTAssertTrue(controller.barsNeedUpdate)
        // 攒着的更新不会被「稍后一起更新」做掉
        EditorWindowController.refreshBackgroundBars(all: true)
        XCTAssertEqual(try barTexts(controller), before)
        // 看得见了
        kind = .now
        NotificationCenter.default.post(name: NSWindow.didChangeOcclusionStateNotification, object: controller.window)
        XCTAssertNotEqual(try barTexts(controller), before)
        XCTAssertFalse(controller.barsNeedUpdate)
    }

    /// 看不见时攒着的更新：变成看得见但不在手前（.later）时也要更新（代码审查发现：以前不排队，一直不更新）
    func testHiddenWindowBarsRefreshWhenShownInBackground() throws {
        var kind = EditorWindowController.BarRefreshKind.hidden
        EditorWindowController.barRefreshKindOverride = { _ in kind }
        EditorWindowController.backgroundBarRefreshDelay = 0.02
        let controller = try untitled()
        controller.updateWindowBars()
        let before = try barTexts(controller)
        type(controller.textView, "hello\nworld")
        NotificationCenter.default.post(name: NSWindow.didUpdateNotification, object: controller.window)
        XCTAssertTrue(controller.barsNeedUpdate)
        // 排队后又看不见了：被跳过，之后再看得见时还要能排上
        kind = .later
        NotificationCenter.default.post(name: NSWindow.didUpdateNotification, object: controller.window)
        kind = .hidden
        EditorWindowController.refreshBackgroundBars(all: true)
        XCTAssertEqual(try barTexts(controller), before)
        XCTAssertTrue(controller.barsNeedUpdate)
        // 看得见了，但不在手前
        kind = .later
        NotificationCenter.default.post(name: NSWindow.didChangeOcclusionStateNotification, object: controller.window)
        spin(0.3)
        XCTAssertNotEqual(try barTexts(controller), before)
        XCTAssertFalse(controller.barsNeedUpdate)
    }

    /// 没有东西攒着时，遮挡状态变化不做事（不白白更新）
    func testOcclusionChangeWithoutPendingDoesNothing() throws {
        EditorWindowController.barRefreshKindOverride = { _ in .now }
        let controller = try untitled()
        controller.updateWindowBars()
        let before = try barTexts(controller)
        type(controller.textView, "hello")
        NotificationCenter.default.post(name: NSWindow.didChangeOcclusionStateNotification, object: controller.window)
        XCTAssertEqual(try barTexts(controller), before)
    }

    /// 没有换判断时：测试里的窗口（App 没有手前的窗口・窗口没显示）直接调用 updateWindowBars 的结果不变
    func testDefaultKindForWindowStates() throws {
        let controller = try untitled()
        let window = try XCTUnwrap(controller.window)
        if !window.isVisible {
            XCTAssertEqual(controller.barRefreshKind, window.isKeyWindow || window.isMainWindow ? .now : .hidden)
        }
    }

    /// 栏的显示设置用记住的值读：设置一变马上跟着变
    func testCachedBarSettingsFollowChanges() {
        for value in ["0", "1", "0"] {
            Ini.common.set("bDispTabWnd", value)
            XCTAssertEqual(WindowBarSettings.showsTabBar, value == "1")
            XCTAssertEqual(WindowBarSettings.showsTabBar, Ini.common.bool("bDispTabWnd"))
            Ini.common.set("bDispTOOLBAR", value)
            XCTAssertEqual(WindowBarSettings.showsToolbar, value == "1")
            Ini.common.set("eTabPosition", value)
            XCTAssertEqual(TabBarView.Settings.current.atBottom, value == "1")
            Ini.common.set("bDispTabWndMultiWin", value)
            XCTAssertEqual(TabBarView.Settings.current.group, value == "0")
            _ = EditorCore.setCommonSettings(["bDispSTATUSBAR": value], section: "Common")
            XCTAssertEqual(WindowBarSettings.showsStatusBar, value == "1")
        }
        XCTAssertEqual(Ini.cachedCommonInt("nTabMaxWidth"), Ini.common.int("nTabMaxWidth"))
        XCTAssertNil(Ini.cachedCommonInt("NoSuchKeyAtAll"))
        XCTAssertEqual(Ini.cachedCommonInt("NoSuchKeyAtAll", default: 7), 7)
        XCTAssertTrue(Ini.cachedCommonBool("NoSuchKeyAtAll", default: true))
    }

    /// 导入设置（设置整个换掉）时记住的值作废
    func testSettingsImportDropsCachedSettings() {
        let generation = EditorCore.commonSettingsGeneration
        _ = EditorCore.importSettings("/nonexistent/sakura-no-such-file.ini")
        XCTAssertNotEqual(EditorCore.commonSettingsGeneration, generation)
    }

    // MARK: - 自动保存・更新监视的定时器

    /// 全 App 一个定时器：文档再多也是一个；每一跳每个文档的 onEditTimer 各调一次；全部停掉后定时器也停
    func testOneSharedFileSafetyTimer() throws {
        let ticker = FileSafetyAgent.ticker
        let base = ticker.count
        var agents: [FileSafetyAgent] = []
        for _ in 0..<5 { agents.append(try XCTUnwrap(try untitled().document as? SakuraDocument).fileSafety) }
        XCTAssertEqual(ticker.count, base + 5, "开窗口时开始")
        XCTAssertTrue(agents.allSatisfy(\.isTicking))
        let timer = try XCTUnwrap(ticker.timer)
        XCTAssertTrue(timer.isValid)
        XCTAssertEqual(timer.timeInterval, 3, "不用自动保存时 3 秒一次（一次走 6 跳。性能第 6 步）")
        XCTAssertEqual(timer.tolerance, 1.5)
        // 再 start 一次不会重复
        agents[0].start()
        XCTAssertEqual(ticker.count, base + 5)
        XCTAssertTrue(ticker.timer === timer, "只有一个定时器")

        let counts = agents.map(\.timerCount)
        ticker.tick()
        XCTAssertEqual(agents.map(\.timerCount), counts.map { ($0 + 1) % 6 }, "每个文档各一次")

        // 停一个：别的照常
        agents[1].stop()
        XCTAssertFalse(agents[1].isTicking)
        XCTAssertEqual(ticker.count, base + 4)
        let stopped = agents[1].timerCount
        ticker.tick()
        XCTAssertEqual(agents[1].timerCount, stopped, "停了的不再调")
        XCTAssertEqual(agents[0].timerCount, (counts[0] + 2) % 6)

        for agent in agents { agent.stop() }
        XCTAssertEqual(ticker.count, base)
        if base == 0 { XCTAssertNil(ticker.timer, "没有文档时不跑定时器") }
        // 重新开始
        agents[2].start()
        XCTAssertEqual(ticker.count, base + 1)
        XCTAssertNotNil(ticker.timer)
        agents[2].stop()
    }

    /// 定时器真的在跑：用自动保存时 0.5 秒一跳
    func testSharedTimerFires() throws {
        let saved = EditorCore.commonSetting(section: "Common", key: "bBackUpType2_Opt1")
        defer {
            _ = EditorCore.setCommonSetting(saved ?? "0", section: "Common", key: "bBackUpType2_Opt1")
            NotificationCenter.default.post(name: EditorTextView.commonSettingsDidChangeNotification, object: nil)
        }
        _ = EditorCore.setCommonSetting("64", section: "Common", key: "bBackUpType2_Opt1")
        let agent = try XCTUnwrap(try untitled().document as? SakuraDocument).fileSafety
        XCTAssertTrue(agent.isTicking)
        XCTAssertTrue(agent.usesAutoSave)
        XCTAssertEqual(FileSafetyAgent.ticker.timer?.timeInterval, 0.5)
        let start = agent.timerCount
        let limit = Date(timeIntervalSinceNow: 3)
        while agent.timerCount == start && Date() < limit { RunLoop.main.run(mode: .default, before: Date(timeIntervalSinceNow: 0.05)) }
        XCTAssertNotEqual(agent.timerCount, start)
    }

    /// 性能第 6 步：不用自动保存（默认）时 3 秒响一次，一次把 6 跳走完（3 秒查一次文件的更新，和以前一样）；
    /// 打开自动保存的设置就回到 0.5 秒一跳，关掉又回到 3 秒
    func testFileSafetyTimerSlowsDownWithoutAutoSave() throws {
        let saved = EditorCore.commonSetting(section: "Common", key: "bBackUpType2_Opt1")
        defer {
            _ = EditorCore.setCommonSetting(saved ?? "0", section: "Common", key: "bBackUpType2_Opt1")
            NotificationCenter.default.post(name: EditorTextView.commonSettingsDidChangeNotification, object: nil)
        }
        _ = EditorCore.setCommonSetting("0", section: "Common", key: "bBackUpType2_Opt1")
        NotificationCenter.default.post(name: EditorTextView.commonSettingsDidChangeNotification, object: nil)
        let ticker = FileSafetyAgent.ticker
        let agent = try XCTUnwrap(try untitled().document as? SakuraDocument).fileSafety
        XCTAssertFalse(agent.usesAutoSave)
        XCTAssertEqual(ticker.timer?.timeInterval, 3)
        // 一次响：6 跳（数回到原来的值，中间查了一次文件的更新）
        let count = agent.timerCount
        ticker.fire()
        XCTAssertEqual(agent.timerCount, count, "6 跳")
        ticker.tick()
        XCTAssertEqual(agent.timerCount, (count + 1) % 6)
        // 打开自动保存：0.5 秒一跳，一次响一跳
        _ = EditorCore.setCommonSetting("64", section: "Common", key: "bBackUpType2_Opt1")
        NotificationCenter.default.post(name: EditorTextView.commonSettingsDidChangeNotification, object: nil)
        XCTAssertTrue(agent.usesAutoSave)
        XCTAssertEqual(ticker.timer?.timeInterval, 0.5)
        let before = agent.timerCount
        ticker.fire()
        XCTAssertEqual(agent.timerCount, (before + 1) % 6)
        // 关掉：回到 3 秒
        _ = EditorCore.setCommonSetting("0", section: "Common", key: "bBackUpType2_Opt1")
        NotificationCenter.default.post(name: EditorTextView.commonSettingsDidChangeNotification, object: nil)
        XCTAssertEqual(ticker.timer?.timeInterval, 3)
    }

    /// 光标闪烁的定时器允许一点偏差（系统可以和别的定时器一起唤醒）
    func testCaretBlinkTimerHasTolerance() {
        XCTAssertEqual(EditorTextView.caretBlinkTolerance, 0.03)
    }

    /// 文档关掉（被释放）后从定时器里去掉
    func testClosedDocumentLeavesSharedTimer() throws {
        let base = FileSafetyAgent.ticker.count
        autoreleasepool {
            let document = SakuraDocument()
            document.makeWindowControllers()
            XCTAssertEqual(FileSafetyAgent.ticker.count, base + 1)
            document.close()
        }
        XCTAssertEqual(FileSafetyAgent.ticker.count, base)
    }

    // MARK: - 字体名字

    func testInstalledFontNamesAreCached() {
        EditorTextView.installedFontNamesCache = nil
        let system = Set(CTFontManagerCopyAvailablePostScriptNames() as? [String] ?? [])
        XCTAssertEqual(EditorTextView.installedFontNames, system)
        XCTAssertNotNil(EditorTextView.installedFontNamesCache, "记下来了")
        XCTAssertTrue(EditorTextView.isFontInstalled("Menlo-Regular"))
        XCTAssertFalse(EditorTextView.isFontInstalled("NoSuchFont-AtAll"))
        // 记着的时候用记着的
        EditorTextView.installedFontNamesCache = ["OnlyThis"]
        XCTAssertTrue(EditorTextView.isFontInstalled("OnlyThis"))
        XCTAssertFalse(EditorTextView.isFontInstalled("Menlo-Regular"))
        // 字体变了（系统的通知）：作废，重新问系统
        NotificationCenter.default.post(name: kCTFontManagerRegisteredFontsChangedNotification as NSNotification.Name, object: nil)
        XCTAssertNil(EditorTextView.installedFontNamesCache)
        XCTAssertTrue(EditorTextView.isFontInstalled("Menlo-Regular"))
        XCTAssertEqual(EditorTextView.installedFontNames, system)
    }

    // MARK: - 开窗口

    /// 按设置装上各个栏时只排一次版（以前每装一个栏排一次）；排出来的位置和一个一个排的一样
    func testBarsAreArrangedOncePerApply() throws {
        _ = EditorCore.setCommonSettings(["bDispTabWnd": "1"], section: "Common")
        let controller = try untitled()
        let container = controller.editorContainer
        func frames() -> [NSRect?] {
            [container.menuBar?.frame, container.toolbar?.frame, container.tabBar?.frame, container.statusBar?.frame, container.editorArea]
        }
        XCTAssertNotNil(container.toolbar)
        XCTAssertNotNil(container.statusBar)
        XCTAssertNotNil(container.tabBar)
        let before = frames()
        // 全部拆掉再装上
        _ = EditorCore.setCommonSettings(["bDispTOOLBAR": "0", "bDispSTATUSBAR": "0", "bDispTabWnd": "0"], section: "Common")
        var count = container.arrangeCount
        controller.applyWindowBarSettings()
        XCTAssertLessThanOrEqual(container.arrangeCount - count, 2, "拆 3 个栏：栏的部分 1 次 + 最后 1 次")
        XCTAssertNil(container.toolbar)
        XCTAssertNotEqual(frames(), before)
        _ = EditorCore.setCommonSettings(["bDispTOOLBAR": "1", "bDispSTATUSBAR": "1", "bDispTabWnd": "1"], section: "Common")
        count = container.arrangeCount
        controller.applyWindowBarSettings()
        XCTAssertLessThanOrEqual(container.arrangeCount - count, 2)
        XCTAssertEqual(frames(), before, "位置和原来一样")
        // 再排一次也不变（已经是排好的）
        container.arrange()
        XCTAssertEqual(frames(), before)
        // 里面再套一层也只在最外层结束时排
        count = container.arrangeCount
        container.arrangeOnce {
            container.arrangeOnce { container.arrange() }
            container.arrange()
            XCTAssertEqual(container.arrangeCount, count)
        }
        XCTAssertEqual(container.arrangeCount, count + 1)
        // 没有要排的就不排
        container.arrangeOnce {}
        XCTAssertEqual(container.arrangeCount, count + 1)
    }

    /// 窗口里的菜单栏：项目的宽度记下来，和现量的一样
    func testMenuTitleWidthIsCached() {
        for title in ["ファイル(F)", "編集(E)", "Window", "", "ファイル(F)"] {
            let measured = ceil((title as NSString).size(withAttributes: [.font: WindowMenuBarView.font]).width)
            XCTAssertEqual(WindowMenuBarView.titleWidth(title), measured)
            XCTAssertEqual(WindowMenuBarView.titleWidth(title), measured)
        }
    }

    // MARK: - 关掉后放掉

    /// 关掉窗口后，文档・窗口控制器・窗口・编辑画面・核心库的文档都被释放（没有循环引用・留着的观察者・定时器）
    func testClosedWindowIsReleased() throws {
        weak var weakDocument: SakuraDocument?
        weak var weakController: EditorWindowController?
        weak var weakWindow: NSWindow?
        weak var weakView: EditorTextView?
        weak var weakEditor: AnyObject?
        weak var weakAgent: FileSafetyAgent?
        autoreleasepool {
            let document = SakuraDocument()
            document.makeWindowControllers()
            let controller = document.editorWindowController!
            let view = controller.textView
            controller.window?.makeFirstResponder(view)
            type(view, "hello\nworld\n")
            view.moveUp(nil)
            controller.updateWindowBars()
            controller.window?.displayIfNeeded()
            NotificationCenter.default.post(name: NSWindow.didUpdateNotification, object: controller.window)
            weakDocument = document
            weakController = controller
            weakWindow = controller.window
            weakView = view
            weakEditor = document.editor
            weakAgent = document.fileSafety
            spin(0.1)
            document.updateChangeCount(.changeCleared)
            document.close()
        }
        // 关的时候排着的 async・延迟的调用做完
        for _ in 0..<20 where weakDocument != nil || weakView != nil || weakWindow != nil {
            autoreleasepool { spin(0.05) }
        }
        XCTAssertNil(weakView, "编辑画面")
        XCTAssertNil(weakController, "窗口控制器")
        XCTAssertNil(weakWindow, "窗口")
        XCTAssertNil(weakDocument, "文档")
        XCTAssertNil(weakEditor, "核心库的文档")
        XCTAssertNil(weakAgent, "自动保存・更新监视")
    }

    /// 关掉后空出来的内存还给系统：App 用系统内存分配器的省内存方式启动（Info.plist 的 LSEnvironment）。
    /// 不这样的话放掉的内存留在分配器手里：开 50 个再关掉 49 个，正在用的只有 26 MB，进程却还占着 280 MB
    func testAppLaunchesWithSpaceEfficientMalloc() throws {
        // 单元测试不在 App 里跑，读 App 的 Info.plist 的原件
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Config/Info.plist")
        let plist = try XCTUnwrap(NSDictionary(contentsOf: url))
        let environment = try XCTUnwrap(plist["LSEnvironment"] as? [String: String])
        XCTAssertEqual(environment["MallocSpaceEfficient"], "1")
    }

    /// 显示过・切换过・分割过的窗口也一样
    func testShownAndSplitWindowIsReleased() throws {
        weak var weakDocument: SakuraDocument?
        weak var weakController: EditorWindowController?
        weak var weakWindow: NSWindow?
        var weakViews: [() -> EditorTextView?] = []
        autoreleasepool {
            let document = SakuraDocument()
            document.makeWindowControllers()
            document.showWindows()
            let controller = document.editorWindowController!
            let view = controller.textView
            type(view, String(repeating: "line of text\n", count: 100))
            spin(0.1)
            controller.doSplit(horizontal: 200, vertical: 300)
            spin(0.1)
            for pane in controller.panes {
                weakViews.append { [weak pane] in pane }
            }
            weakDocument = document
            weakController = controller
            weakWindow = controller.window
            document.updateChangeCount(.changeCleared)
            document.close()
        }
        for _ in 0..<20 where weakDocument != nil || weakWindow != nil || weakViews.contains(where: { $0() != nil }) {
            autoreleasepool { spin(0.05) }
        }
        XCTAssertGreaterThanOrEqual(weakViews.count, 2)
        XCTAssertEqual(weakViews.filter { $0() != nil }.count, 0, "编辑画面")
        XCTAssertNil(weakController, "窗口控制器")
        XCTAssertNil(weakWindow, "窗口")
        XCTAssertNil(weakDocument, "文档")
    }
}
