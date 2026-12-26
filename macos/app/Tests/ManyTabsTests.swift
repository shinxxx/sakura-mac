// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge
import XCTest

/// 开着很多标签时的速度（1.0.2）：关标签・切标签只做必要的事，结果和以前一样。
///
/// - 一次关很多标签：看不见的窗口不重排标签栏，切到前面时才更新；标签的文字只量一次宽度；画面外的标签不画
/// - 关闭其他・左侧・右侧・整组：剩下的标签、顺序、当前标签；中间有没保存的文件时按取消
/// - 标签栏还没有重排的 0.1 秒里点标签：去的是点到的那个，已经关掉的不会去别的窗口
/// - 隐藏的窗口切到前面时，标签栏马上是新的；释放画面时不用看全部窗口
final class ManyTabsTests: XCTestCase {
    private var folder: URL!
    private var documents: [SakuraDocument] = []
    private var saved: [String: String] = [:]
    private static let keys = ["bDispTabWnd", "bDispTabWndMultiWin", "bCloseAllConfirm", "bTab_RetainEmptyWin", "bTab_CloseOneWin", "bTabMultiLine",
                                "bSameTabWidth", "bDispTabIcon", "lfTabFont", "lfTabFontPs", "lfTabFaceName", "szTabWndCaption"]

    override func setUpWithError() throws {
        _ = TestCore.home
        _ = NSApplication.shared
        folder = TestCore.home.appendingPathComponent("many-tabs-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for key in Self.keys { saved[key] = EditorCore.commonSetting(section: "Common", key: key) }
        _ = EditorCore.setCommonSettings(["bDispTabWnd": "1", "bDispTabWndMultiWin": "0", "bCloseAllConfirm": "0", "bTab_RetainEmptyWin": "0",
                                          "bTab_CloseOneWin": "0", "bTabMultiLine": "0", "bSameTabWidth": "0", "bDispTabIcon": "0"], section: "Common")
        // 测试的环境里窗口不一定真的看得见（occlusionState）：按「出着没有」决定
        EditorWindowController.barRefreshKindOverride = { $0.window?.isVisible == true ? .now : .hidden }
        HiddenTabImages.delay = 1000	// 自己释放
        TabGroup.resetGroups()
    }

    override func tearDown() {
        for document in documents {
            if let window = document.editorWindowController?.window, let sheet = window.attachedSheet { window.endSheet(sheet) }
        }
        let limit = Date(timeIntervalSinceNow: 5)
        while SequentialCloser.isRunning && Date() < limit { spin(0.01) }
        for document in documents where isOpen(document) { document.close() }
        documents = []
        spin(0.15)	// 约好的重排在下一个测试之前做完
        EditorWindowController.barRefreshKindOverride = nil
        HiddenTabImages.delay = 2
        _ = EditorCore.setCommonSettings(saved, section: "Common")
        NotificationCenter.default.post(name: WindowBarSettings.didChangeNotification, object: nil)
        TabGroup.sync()
        try? FileManager.default.removeItem(at: folder)
    }

    private func spin(_ seconds: TimeInterval) { RunLoop.main.run(until: Date(timeIntervalSinceNow: seconds)) }

    private func isOpen(_ document: SakuraDocument) -> Bool { NSDocumentController.shared.documents.contains { $0 === document } }

    /// 打开 count 个文件（tab00.txt…），第一个在前面
    private func openTabs(_ count: Int) throws -> [EditorWindowController] {
        var controllers: [EditorWindowController] = []
        for i in 0..<count {
            try autoreleasepool {
                let url = folder.appendingPathComponent(String(format: "tab%02d.txt", i))
                try Data("file \(i)\n".utf8).write(to: url)
                let document = try SakuraDocument(contentsOf: url, ofType: "public.plain-text")
                NSDocumentController.shared.addDocument(document)
                document.makeWindowControllers()
                documents.append(document)
                controllers.append(try XCTUnwrap(document.editorWindowController))
            }
        }
        spin(0.05)	// 约好的重排
        show(controllers[0])
        return controllers
    }

    /// 切到这个标签（别的藏起来）。测试的环境里窗口不一定成为 key，也没有事件，所以通知自己发
    private func show(_ controller: EditorWindowController) {
        TabGroup.activate(ObjectIdentifier(controller))
        NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: controller.window)
        for each in EditorWindowController.allControllers { NotificationCenter.default.post(name: NSWindow.didUpdateNotification, object: each.window) }
    }

    /// 还开着的标签的编号（按标签的顺序）
    private func open(_ controllers: [EditorWindowController]) -> [Int] {
        TabGroup.sync()
        return TabGroup.model.allByTabOrder.compactMap { id in controllers.firstIndex { ObjectIdentifier($0) == id } }
    }

    /// 标签栏上的名字
    private func names(_ controller: EditorWindowController) -> [String] { controller.tabBarView?.tabs.map(\.title) ?? [] }

    private func names(_ numbers: [Int]) -> [String] { numbers.map { String(format: "tab%02d.txt", $0) } }

    /// 等到全部关完（或者停在保存的确认上）
    private func waitForClosing(file: StaticString = #filePath, line: UInt = #line) {
        let limit = Date(timeIntervalSinceNow: 30)
        while SequentialCloser.isRunning && !documents.contains(where: { $0.editorWindowController?.window?.attachedSheet != nil }) && Date() < limit { spin(0.005) }
        XCTAssertLessThan(Date(), limit, "没有关完", file: file, line: line)
    }

    private func visible(_ controllers: [EditorWindowController]) -> [Int] { controllers.indices.filter { controllers[$0].window?.isVisible == true } }

    // MARK: - 次数

    /// 一次关很多标签：每关一个，只更新看得见的窗口。以前每关一个就把剩下的全部窗口更新一遍（40 个里关 30 个：700 多次）
    func testClosingManyTabsUpdatesOnlyTheShownWindow() throws {
        let tabs = try openTabs(40)
        let before = EditorWindowController.barUpdateCount
        var done: Bool?
        TabGroup.requestClose(tabs[10...].map { ObjectIdentifier($0) }, checkConfirm: false) { done = $0 }
        waitForClosing()
        XCTAssertEqual(done, true)
        let updates = EditorWindowController.barUpdateCount - before
        XCTAssertLessThanOrEqual(updates, 30 * 3, "和剩下的标签数没有关系")
        XCTAssertEqual(open(tabs), Array(0..<10))
        XCTAssertEqual(visible(tabs), [0])
        XCTAssertEqual(names(tabs[0]), names(Array(0..<10)), "关完马上重排，不等 0.1 秒")
        // 藏着的窗口：切过去时是新的（下一次画之前）
        show(tabs[7])
        XCTAssertEqual(names(tabs[7]), names(Array(0..<10)))
        XCTAssertEqual(visible(tabs), [7])
    }

    /// 标签的文字宽度：一样的名字只量一次。以前每个窗口每次重排都把全部标签量一遍
    func testTabTitlesAreMeasuredOnce() throws {
        let spy = StringDrawingSpy()
        defer { spy.stop() }
        let tabs = try openTabs(20)
        for tab in tabs { show(tab) }
        show(tabs[0])
        TabGroup.requestClose(tabs[15...].map { ObjectIdentifier($0) }, checkConfirm: false)
        waitForClosing()
        XCTAssertEqual(names(tabs[0]), names(Array(0..<15)))
        let measured = spy.measured.filter { $0.key.hasPrefix("tab") }
        XCTAssertLessThanOrEqual(measured.values.max() ?? 0, 1, "\(measured)")
    }

    /// 只画看得见的标签
    func testTabsOutsideTheBarAreNotDrawn() throws {
        let objects = (0..<200).map { _ in NSObject() }
        let tabs = objects.enumerated().map { TabBarView.Tab(id: ObjectIdentifier($1), title: "document\($0).txt", toolTip: "", path: "") }
        for multiLine in [false, true] {
            var settings = TabBarView.Settings()
            settings.multiLine = multiLine
            let bar = TabBarView(settings: settings)
            bar.frame = NSRect(x: 0, y: 0, width: 600, height: 26)
            for selected in [0, 100, 199] {
                bar.setTabs(tabs, selected: tabs[selected].id)
                let image = try XCTUnwrap(bar.bitmapImageRepForCachingDisplay(in: bar.bounds))
                let spy = StringDrawingSpy()
                bar.cacheDisplay(in: bar.bounds, to: image)
                spy.stop()
                let area = NSRect(x: 0, y: 0, width: multiLine ? 600 : 600 - TabBarView.marginRight, height: 26)
                let shown = zip(tabs, bar.tabRects).filter { $1.intersects(area) }.map(\.0.title)
                XCTAssertGreaterThan(shown.count, multiLine ? 3 : 5)
                XCTAssertTrue(shown.allSatisfy { spy.drawn[$0] == 1 }, "看得见的都画")
                XCTAssertLessThanOrEqual(spy.drawn.count, shown.count + 2 + (multiLine ? shown.count : 0), "看不见的不画（紧挨着的除外）")
            }
        }
    }

    /// 释放藏着的窗口的画面：一次只看两个窗口（这一个，和还有没有）。以前每释放一个就把全部窗口看一遍
    func testReleasingImagesDoesNotLookAtEveryWindow() throws {
        let tabs = try openTabs(16)
        for tab in tabs { show(tab); tab.textView.displayIfNeeded(); CATransaction.flush() }
        let order = HiddenTabImages.targets().map { ObjectIdentifier($0.window) }
        XCTAssertEqual(HiddenTabImages.targets(limit: 2).map { ObjectIdentifier($0.window) }, Array(order.prefix(2)))
        HiddenTabImages.tabWasHidden()
        let before = HiddenTabImages.examinedCount
        var count = 1
        while HiddenTabImages.releaseNext() { count += 1 }
        XCTAssertLessThanOrEqual(HiddenTabImages.examinedCount - before, count * 2 + 16)
        // 释放的是一样的窗口（最近的 3 个留着）
        for (i, tab) in tabs.enumerated() {
            let window = try XCTUnwrap(tab.window as? EditorWindow)
            if order.contains(ObjectIdentifier(window)) { XCTAssertFalse(window.holdsImages, "\(i)") }
        }
        XCTAssertTrue(HiddenTabImages.targets().isEmpty)
    }

    // MARK: - 关标签的结果

    private func close(_ code: Int, from tab: EditorWindowController) {
        let item = NSMenuItem(title: "", action: nil, keyEquivalent: "")
        item.tag = code
        switch code {
        case EditorTextView.TabCommandCode.groupClose: tab.textView.groupCloseCommand(item)
        case EditorTextView.TabCommandCode.winCloseAll: tab.textView.winCloseAllCommand(item)
        default: tab.textView.tabCloseCommand(item)
        }
        waitForClosing()
    }

    /// 关闭其他・左侧・右侧：剩下的标签、顺序、当前标签，每个窗口的标签栏
    func testCloseOthersLeftAndRight() throws {
        typealias Code = EditorTextView.TabCommandCode
        for (code, rest) in [(Code.tabCloseOther, [3]), (Code.tabCloseLeft, [3, 4, 5, 6, 7]), (Code.tabCloseRight, [0, 1, 2, 3])] {
            let tabs = try openTabs(8)
            show(tabs[5])
            show(tabs[3])
            close(code, from: tabs[3])
            XCTAssertEqual(open(tabs), rest, "\(code)")
            XCTAssertEqual(visible(tabs), [3], "\(code)")
            XCTAssertEqual(tabs[3].tabBarView?.selectedID, ObjectIdentifier(tabs[3]))
            for i in rest {
                show(tabs[i])
                XCTAssertEqual(names(tabs[i]), names(rest), "\(code) \(i)")
                XCTAssertEqual(tabs[i].tabBarView?.selectedID, ObjectIdentifier(tabs[i]))
            }
            for document in documents where isOpen(document) { document.close() }
            documents = []
            spin(0.15)
        }
    }

    /// 关闭整组：别的组不动
    func testCloseGroupLeavesOtherGroups() throws {
        let tabs = try openTabs(6)
        show(tabs[4])
        TabGroup.separate(tabs[4])
        TabGroup.join(tabs[5], forward: true)
        TabGroup.sync()
        XCTAssertEqual(TabGroup.tabs(for: tabs[4]).map(\.title), names([4, 5]))
        show(tabs[1])
        close(EditorTextView.TabCommandCode.groupClose, from: tabs[1])
        XCTAssertEqual(open(tabs), [4, 5])
        XCTAssertEqual(visible(tabs), [5], "另一组还是原来的标签在前面")
        XCTAssertEqual(names(tabs[5]), names([4, 5]))
    }

    /// 关闭全部，设定是「留一个(無題)」：只剩一个空的
    func testCloseAllKeepsOneEmptyTab() throws {
        _ = EditorCore.setCommonSettings(["bTab_RetainEmptyWin": "1"], section: "Common")
        let tabs = try openTabs(6)
        let before = Set(NSDocumentController.shared.documents.map { ObjectIdentifier($0) })
        close(EditorTextView.TabCommandCode.winCloseAll, from: tabs[0])
        let left = NSDocumentController.shared.documents.filter { !before.contains(ObjectIdentifier($0)) }.compactMap { $0 as? SakuraDocument }
        documents += left
        XCTAssertEqual(open(tabs), [])
        XCTAssertEqual(left.count, 1)
        XCTAssertNil(left.first?.fileURL)
        let controller = try XCTUnwrap(left.first?.editorWindowController)
        XCTAssertEqual(controller.window?.isVisible, true)
        XCTAssertEqual(controller.tabBarView?.tabs.map(\.id), [ObjectIdentifier(controller)])
    }

    /// 保存的确认的按钮
    private func answer(_ sheet: NSWindow, _ cancel: Bool) throws {
        func buttons(_ view: NSView) -> [NSButton] { ((view as? NSButton).map { [$0] } ?? []) + view.subviews.flatMap(buttons) }
        let all = buttons(try XCTUnwrap(sheet.contentView)).filter { !$0.isHidden && $0.bezelStyle != .helpButton && !$0.title.isEmpty }
        let escape = try XCTUnwrap(all.first { $0.keyEquivalent == "\u{1b}" }, "\(all.map(\.title))")
        if cancel { return escape.performClick(nil) }
        // 「保存しない」：既定のボタン（保存）でもキャンセルでもないもの
        try XCTUnwrap(all.first { $0 !== escape && $0.keyEquivalent != "\r" }, "\(all.map(\.title))").performClick(nil)
    }

    /// 中间有没保存的文件：到那里先把它切到前面再问。按取消，剩下的都不关，顺序和标签栏对；按不保存，接着关完
    func testUnsavedTabInTheMiddle() throws {
        for cancel in [true, false] {
            let tabs = try openTabs(8)
            tabs[4].textView.insertText("x", replacementRange: NSRange(location: NSNotFound, length: 0))
            XCTAssertTrue(documents[4].isDocumentEdited)
            show(tabs[1])
            var done: Bool?
            TabGroup.requestClose(TabGroup.model.tabsToClose(.others, from: ObjectIdentifier(tabs[1])), checkConfirm: false) { done = $0 }
            waitForClosing()
            XCTAssertNil(done, "还在问")
            let window = try XCTUnwrap(tabs[4].window)
            let sheet = try XCTUnwrap(window.attachedSheet)
            TabGroup.windowBecameKey(tabs[4])
            XCTAssertEqual(open(tabs), [1, 4, 5, 6, 7])
            XCTAssertEqual(visible(tabs), [4], "问的时候那个标签在前面")
            spin(0.2)	// 问着的时候标签栏也会更新
            XCTAssertEqual(tabs[4].tabBarView?.tabs.map(\.id), [1, 4, 5, 6, 7].map { ObjectIdentifier(tabs[$0]) })
            try answer(sheet, cancel)
            let limit = Date(timeIntervalSinceNow: 10)
            while done == nil && Date() < limit { spin(0.01) }
            XCTAssertEqual(done, !cancel)
            let rest = cancel ? [1, 4, 5, 6, 7] : [1]
            XCTAssertEqual(open(tabs), rest)
            for i in rest {
                show(tabs[i])
                XCTAssertEqual(tabs[i].tabBarView?.tabs.map(\.id), rest.map { ObjectIdentifier(tabs[$0]) }, "\(i)")
            }
            for document in documents where isOpen(document) { document.close() }
            documents = []
            spin(0.15)
        }
    }

    // MARK: - 还没有重排的时候点标签

    private func click(_ bar: TabBarView, tab index: Int) throws {
        let rect = try XCTUnwrap(bar.tabRects.indices.contains(index) ? bar.tabRects[index] : nil)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = try XCTUnwrap(NSEvent.mouseEvent(with: type, location: bar.convert(NSPoint(x: rect.midX, y: rect.midY), to: nil), modifierFlags: [],
                                                         timestamp: 0, windowNumber: bar.window?.windowNumber ?? 0, context: nil, eventNumber: 0,
                                                         clickCount: 1, pressure: 1))
            if type == .leftMouseDown { bar.mouseDown(with: event) } else { bar.mouseUp(with: event) }
        }
    }

    /// 关着的途中，标签栏上还有已经关掉的标签：点它没有事；点别的，去的是点到的那个（不是排在那个位置的那个）
    func testClickBeforeTheBarIsRefreshed() throws {
        let tabs = try openTabs(8)
        tabs[0].window?.setContentSize(NSSize(width: 1000, height: 300))
        tabs[0].window?.layoutIfNeeded()
        let bar = try XCTUnwrap(tabs[0].tabBarView)
        XCTAssertEqual(names(tabs[0]), names(Array(0..<8)))
        TabGroup.requestClose([2, 3].map { ObjectIdentifier(tabs[$0]) }, checkConfirm: false)
        // 第一个（tab02）已经关掉，标签栏还没有重排
        XCTAssertEqual(open(tabs), [0, 1, 3, 4, 5, 6, 7])
        XCTAssertEqual(names(tabs[0]), names(Array(0..<8)), "还没有重排")
        try click(bar, tab: 2)
        XCTAssertEqual(visible(tabs), [0], "关掉的标签：没有事")
        try click(bar, tab: 5)
        TabGroup.windowBecameKey(tabs[5])
        XCTAssertEqual(visible(tabs), [5], "看着是 tab05，去的也是 tab05")
        XCTAssertEqual(names(tabs[5]), names([0, 1, 3, 4, 5, 6, 7]), "切过去的窗口已经是新的")
        waitForClosing()
        XCTAssertEqual(open(tabs), [0, 1, 4, 5, 6, 7])
        XCTAssertEqual(visible(tabs), [5], "关别的标签不会换走")
        XCTAssertEqual(names(tabs[5]), names([0, 1, 4, 5, 6, 7]))
    }

    /// 关掉正在看的标签：接着看的是最近看过的那个，标签栏在下一次画之前是新的
    func testClosingTheShownTabShowsTheNextWithTheRightBar() throws {
        let tabs = try openTabs(5)
        show(tabs[2])
        show(tabs[4])
        documents[4].close()
        XCTAssertEqual(visible(tabs), [2])
        XCTAssertEqual(tabs[2].tabBarView?.selectedID, ObjectIdentifier(tabs[2]))
        spin(0.02)
        XCTAssertEqual(names(tabs[2]), names([0, 1, 2, 3]))
    }

    // MARK: - 隐藏的窗口

    /// 藏着的期间，别的标签关了・改了名字・换了位置：切到前面时马上是新的（不等下一次事件）
    func testHiddenTabShowsTheCurrentTabsAtOnce() throws {
        let tabs = try openTabs(6)
        for tab in tabs { show(tab) }
        documents[1].close()
        tabs[3].textView.insertText("x", replacementRange: NSRange(location: NSNotFound, length: 0))
        TabGroup.moveTab(tabs[5], by: -1)	// 5 移到 4 的左边
        spin(0.05)
        let expected = TabGroup.tabs(for: tabs[5])
        XCTAssertEqual(expected.map(\.id), [0, 2, 3, 5, 4].map { ObjectIdentifier(tabs[$0]) })
        XCTAssertNotEqual(expected[2].title, "tab03.txt", "名字上有「更新」的记号")
        for tab in [tabs[0], tabs[2], tabs[4]] {
            XCTAssertTrue(tab.barsNeedUpdate, "藏着的窗口先不更新")
            tab.window?.orderFront(nil)	// 不经过 TabGroup.activate 也一样
            XCTAssertEqual(tab.tabBarView?.tabs, expected)
            tab.window?.orderOut(nil)
        }
    }

    // MARK: - 标签的宽度

    /// 记住的宽度和直接量的一样。NFD 的名字、换字体以后也对
    func testTitleWidthIsTheMeasuredWidth() throws {
        func measured(_ s: String) -> CGFloat { ceil((s as NSString).size(withAttributes: [.font: TabBarView.font]).width) }
        let titles = ["", "a.txt", "書類.txt(更新)", "が.txt", "か\u{3099}.txt", "👨‍👩‍👧.md", "𠮷野家", "tab\t1", String(repeating: "長", count: 300)]
        for _ in 0..<2 { for title in titles { XCTAssertEqual(TabBarView.titleWidth(title), measured(title), title) } }
        let normal = titles.map(TabBarView.titleWidth)
        _ = EditorCore.setCommonSettings(["lfTabFaceName": "Hiragino Sans", "lfTabFontPs": "240",
                                          "lfTabFont": "-24,0,0,0,400,0,0,0,128,3,2,1,49"], section: "Common")
        XCTAssertNotEqual(TabBarView.font, TabBarView.defaultFont)
        for title in titles { XCTAssertEqual(TabBarView.titleWidth(title), measured(title), title) }
        XCTAssertNotEqual(titles.map(TabBarView.titleWidth), normal)
        // 名字非常多时也对（记得太多了就从头记）
        for i in 0..<5000 where i % 7 == 0 || i > 4090 { XCTAssertEqual(TabBarView.titleWidth("n\(i)"), measured("n\(i)")) }
        XCTAssertEqual(titles.map(TabBarView.titleWidth), titles.map(measured))
    }
}
