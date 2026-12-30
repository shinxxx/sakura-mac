// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge
import XCTest

/// 滚动时的鼠标形状（1.0.2 的性能优化 P16）。
///
/// 以前「鼠标进来了」的区域（.cursorUpdate）加在随着滚动移动的正文上，每滚一格 AppKit 都要去问画面那边
/// 「鼠标下面是哪个窗口」，一次几毫秒，所以滚动不顺。现在区域加在不动的滚动视图上，滚动停下以后正文自己看一次。
///
/// - 滚动的途中一次也不问，停下以后只问一次；正文上没有这种区域
/// - 停下以后，文字・选中的文字・网址・行号上的形状都对
/// - 按着鼠标、别的窗口在前面、鼠标不在正文上、自动滚动的时候不动它
/// - 计时器不会让关掉的窗口留在内存里
final class PointerShapeTests: XCTestCase {
    private var documents: [SakuraDocument] = []
    private var saved: [String: String] = [:]
    private static let keys = ["bDispTOOLBAR", "bDispSTATUSBAR", "bDispTabWnd"]
    private var savedMouseLocation = EditorTextView.mouseLocation
    private var savedIsFront = EditorTextView.isFrontAtMouse
    private var savedButton = EditorTextView.isMouseButtonDown
    /// 鼠标在窗口里的位置
    private var mouse = NSPoint.zero
    /// 问了几次「鼠标下面是不是这个窗口」
    private var asked = 0
    /// 鼠标下面最前面的窗口（nil：哪个都算）
    private var front: NSWindow?
    private var buttonDown = false

    /// 第 4 行・第 8 行……有网址
    private static let text = (0..<400).map { $0 % 4 == 0 ? "see https://example.com/page.html here" : "alpha bravo charlie delta echo foxtrot" }
        .joined(separator: "\n") + "\n"

    override func setUpWithError() throws {
        _ = TestCore.home
        _ = NSApplication.shared
        for key in Self.keys { saved[key] = EditorCore.commonSetting(section: "Common", key: key) ?? "" }
        _ = EditorCore.setCommonSettings(["bDispTOOLBAR": "0", "bDispSTATUSBAR": "1", "bDispTabWnd": "0"], section: "Common")
        savedMouseLocation = EditorTextView.mouseLocation
        savedIsFront = EditorTextView.isFrontAtMouse
        savedButton = EditorTextView.isMouseButtonDown
        asked = 0
        front = nil
        buttonDown = false
        EditorTextView.mouseLocation = { [unowned self] _ in mouse }
        EditorTextView.isFrontAtMouse = { [unowned self] window in
            asked += 1
            return front == nil || front === window
        }
        EditorTextView.isMouseButtonDown = { [unowned self] in buttonDown }
    }

    override func tearDown() {
        EditorTextView.mouseLocation = savedMouseLocation
        EditorTextView.isFrontAtMouse = savedIsFront
        EditorTextView.isMouseButtonDown = savedButton
        for document in documents { document.close() }
        documents = []
        _ = EditorCore.setCommonSettings(saved, section: "Common")
        NSCursor.arrow.set()
    }

    // MARK: - 帮手

    private func open(_ text: String = PointerShapeTests.text) throws -> EditorWindowController {
        let document = SakuraDocument()
        NSDocumentController.shared.addDocument(document)
        document.makeWindowControllers()
        documents.append(document)
        let controller = try XCTUnwrap(document.editorWindowController)
        XCTAssertEqual(document.editor.insert(text, at: EditorPosition(line: 0, column: 0)), .success)
        controller.textView.contentDidChange()
        controller.textView.setCaret(EditorPosition(line: 0, column: 0))
        document.updateChangeCount(.changeCleared)
        document.showWindows()
        controller.window?.setContentSize(NSSize(width: 700, height: 420))
        controller.window?.layoutIfNeeded()
        settle()
        asked = 0
        return controller
    }

    private func spin(_ seconds: TimeInterval, mode: RunLoop.Mode = .default) {
        let end = Date(timeIntervalSinceNow: seconds)
        while Date() < end { RunLoop.main.run(mode: mode, before: min(end, Date(timeIntervalSinceNow: 0.01))) }
    }

    /// 等到滚动后的计时器响过（电脑很忙的时候响得晚，所以看它还在不在，不只看时间）
    private func settle(mode: RunLoop.Mode = .default) {
        spin(EditorTextView.pointerRefreshDelay + 0.05, mode: mode)
        let limit = Date(timeIntervalSinceNow: 5)
        while Date() < limit, documents.contains(where: { $0.editorWindowController?.panes.contains { $0.pointerTimer != nil } == true }) { spin(0.02, mode: mode) }
    }

    /// 正文里的位置（桁・画面上从上往下第几行的中间）→ 窗口里的位置
    private func windowPoint(_ view: EditorTextView, column: CGFloat, screenRow: Int) -> NSPoint {
        let x = view.textAreaLeft + view.charWidth * (column + 0.3)
        return view.convert(NSPoint(x: x, y: view.visibleRect.minY + view.lineHeight * (CGFloat(screenRow) + 0.5)), to: nil)
    }

    /// 行号上
    private func lineNumberPoint(_ view: EditorTextView, screenRow: Int) -> NSPoint {
        view.convert(NSPoint(x: view.visibleRect.minX + view.textOriginX / 2, y: view.visibleRect.minY + view.lineHeight * (CGFloat(screenRow) + 0.5)), to: nil)
    }

    /// 鼠标不动，把第 line 行滚到鼠标下面
    private func scroll(_ view: EditorTextView, line: Int) {
        let now = view.convert(mouse, from: nil).y
        var origin = view.visibleRect.origin
        origin.y += view.lineTop(line) + view.lineHeight / 2 - now
        view.scroll(origin)
        XCTAssertEqual(view.rowIndex(atY: view.convert(mouse, from: nil).y), line, "第 \(line) 行在鼠标下面")
    }

    private func event(_ type: NSEvent.EventType, _ view: EditorTextView, at point: NSPoint) throws -> NSEvent {
        try XCTUnwrap(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                         windowNumber: view.window?.windowNumber ?? 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
    }

    private func cursorAreas(_ view: NSView) -> [NSTrackingArea] { view.trackingAreas.filter { $0.options.contains(.cursorUpdate) } }

    // MARK: - 问几次

    /// 里面的正文换了・拿掉了：区域也跟着，不留着告诉旧的
    func testCursorAreaFollowsTheDocumentView() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 200), styleMask: [.titled], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let scrollView = EditorPaneScrollView(frame: NSRect(x: 0, y: 0, width: 300, height: 200))
        window.contentView = scrollView
        scrollView.layoutSubtreeIfNeeded()
        XCTAssertTrue(cursorAreas(scrollView).isEmpty, "还没有正文")
        for _ in 0..<2 {
            let view = NSView(frame: NSRect(x: 0, y: 0, width: 500, height: 900))
            scrollView.documentView = view
            XCTAssertEqual(cursorAreas(scrollView).count, 1)
            XCTAssertTrue(cursorAreas(scrollView).first?.owner === view)
            XCTAssertEqual(cursorAreas(scrollView).first?.rect, scrollView.contentView.frame)
        }
        scrollView.documentView = nil
        XCTAssertTrue(cursorAreas(scrollView).isEmpty, "拿掉了")
    }

    /// 连着滚 60 格：途中一次也不问，停下以后只问一次。计时器一直是同一个，每滚一格往后推
    func testScrollingAsksOnceAfterItStops() throws {
        let view = try open().textView
        mouse = windowPoint(view, column: 7, screenRow: 5)
        var timer: Timer?
        var last = Date.distantPast
        for line in 10..<70 {
            scroll(view, line: line)
            let current = try XCTUnwrap(view.pointerTimer)
            if let timer { XCTAssertTrue(timer === current, "不重新做计时器") }
            XCTAssertGreaterThanOrEqual(current.fireDate, last, "往后推")
            timer = current
            last = current.fireDate
        }
        XCTAssertEqual(asked, 0, "滚动的途中不问")
        settle()
        XCTAssertEqual(asked, 1, "停下以后一次")
        XCTAssertNil(view.pointerTimer)
        settle()
        XCTAssertEqual(asked, 1, "不滚就不再问")
        // 再滚：又是一次
        for line in 20..<40 { scroll(view, line: line) }
        settle()
        XCTAssertEqual(asked, 2)
    }

    /// 「鼠标进来了」的区域不在随着滚动移动的正文上：在滚动视图上，只有一个，滚动时不变，正文看得见的范围变了才跟着变
    func testCursorAreaDoesNotMoveWithTheText() throws {
        let controller = try open()
        let view = controller.textView
        let scrollView = try XCTUnwrap(view.enclosingScrollView)
        func check(_ scrollView: NSScrollView, _ what: String) throws -> NSTrackingArea {
            let text = try XCTUnwrap(scrollView.documentView as? EditorTextView)
            XCTAssertTrue(cursorAreas(text).isEmpty, "\(what)：正文上没有")
            XCTAssertTrue(cursorAreas(scrollView.contentView).isEmpty, "\(what)：剪裁的视图上也没有")
            let areas = cursorAreas(scrollView).filter { $0.owner === text }
            XCTAssertEqual(areas.count, 1, what)
            let area = try XCTUnwrap(areas.first)
            XCTAssertEqual(area.rect, scrollView.contentView.frame, "\(what)：正好是正文看得见的范围")
            XCTAssertTrue(area.options.contains(.activeInKeyWindow))
            return area
        }
        let area = try check(scrollView, "刚打开")
        for line in stride(from: 10, to: 200, by: 10) { view.scroll(NSPoint(x: 0, y: view.lineTop(line))) }
        XCTAssertTrue(try check(scrollView, "滚动以后") === area, "滚动时不重新加")
        controller.window?.setContentSize(NSSize(width: 500, height: 600))
        controller.window?.layoutIfNeeded()
        XCTAssertFalse(try check(scrollView, "改了窗口的大小") === area)
        // 分割：每一格都有自己的
        controller.doSplit(horizontal: 200, vertical: 300)
        controller.window?.layoutIfNeeded()
        XCTAssertEqual(controller.splitState.visiblePanes.count, 4)
        for pane in controller.splitState.visiblePanes {
            _ = try check(XCTUnwrap(controller.panes[pane].enclosingScrollView), "第 \(pane) 格")
        }
    }

    // MARK: - 停下以后的形状

    /// 鼠标不动，滚过来的是文字・网址・选中的文字・行号：停下以后形状都对
    func testShapeIsRightAfterScrollingStops() throws {
        let view = try open().textView
        view.setSelection(from: EditorPosition(line: 101, column: 0), to: EditorPosition(line: 102, column: 30))
        let text = windowPoint(view, column: 10, screenRow: 6), number = lineNumberPoint(view, screenRow: 6)
        let cases: [(point: NSPoint, line: Int, shape: EditorTextView.PointerShape, what: String)] = [
            (text, 41, .text, "文字"), (text, 44, .link, "网址"), (text, 50, .text, "又是文字"), (text, 101, .selection, "选中的文字"),
            (text, 104, .link, "选中的下面的网址"), (number, 60, .lineNumber, "行号"), (number, 64, .lineNumber, "有网址的行的行号"),
            (number, 101, .lineNumber, "选中的行的行号"), (text, 200, .link, "网址"), (text, 202, .text, "文字"),
        ]
        for (point, line, shape, what) in cases {
            mouse = point
            NSCursor.crosshair.set()
            scroll(view, line: line)
            XCTAssertEqual(NSCursor.current, .crosshair, "\(what)：滚动的途中不变")
            settle()
            XCTAssertEqual(NSCursor.current, EditorTextView.pointer(shape), what)
        }
        // 最后一行的下面
        mouse = text
        NSCursor.crosshair.set()
        view.scroll(NSPoint(x: 0, y: view.frame.height - view.visibleRect.height))
        settle()
        XCTAssertEqual(NSCursor.current, EditorTextView.pointer(view.pointerShape(at: view.convert(mouse, from: nil))))
    }

    /// 横着滚：网址滚到鼠标下面，再滚走
    func testShapeAfterScrollingSideways() throws {
        let view = try open(String(repeating: "x", count: 200) + " https://example.com/" + String(repeating: "y", count: 200) + "\n").textView
        view.setCaret(EditorPosition(line: 0, column: 0))
        XCTAssertGreaterThan(view.frame.width, view.visibleRect.width + 220 * view.charWidth, "不折行")
        mouse = windowPoint(view, column: 10, screenRow: 0)
        for (column, shape) in [(CGFloat(100), EditorTextView.PointerShape.text), (200, .link), (0, .text)] {
            NSCursor.crosshair.set()
            view.scroll(NSPoint(x: view.charWidth * column, y: 0))
            settle()
            XCTAssertEqual(NSCursor.current, EditorTextView.pointer(shape), "滚到第 \(column) 桁")
        }
    }

    /// 没有滚动，行多了・少了，鼠标下面换成了别的：也看一次
    func testShapeAfterLinesAreAdded() throws {
        let view = try open("one\ntwo\nthree\nsee https://example.com/ here\nfive\n" + String(repeating: "more\n", count: 80)).textView
        mouse = windowPoint(view, column: 10, screenRow: 5)
        NSCursor.crosshair.set()
        view.setCaret(EditorPosition(line: 0, column: 0))
        settle()
        asked = 0
        NSCursor.crosshair.set()
        view.insertText("a\nb\n", replacementRange: NSRange(location: NSNotFound, length: 0))
        XCTAssertEqual(NSCursor.current, .crosshair)
        settle()
        XCTAssertEqual(NSCursor.current, .pointingHand, "网址下来了两行")
        XCTAssertEqual(asked, 1)
        view.undo(nil)
        settle()
        XCTAssertEqual(NSCursor.current, .iBeam, "回去了")
    }

    /// 拖动滚动条的途中（事件在 .eventTracking 里处理）停下来，也会看
    func testTimerRunsInTheTrackingMode() throws {
        let view = try open().textView
        mouse = windowPoint(view, column: 10, screenRow: 6)
        NSCursor.crosshair.set()
        scroll(view, line: 44)
        settle(mode: .eventTracking)
        XCTAssertEqual(NSCursor.current, .pointingHand)
        XCTAssertEqual(asked, 1)
    }

    /// 放大以后也一样（区域在滚动视图上，和倍率无关）
    func testShapeWhileZoomed() throws {
        let controller = try open()
        let view = controller.textView
        (view.enclosingScrollView as? EditorPaneScrollView)?.setZoom(2)
        controller.window?.layoutIfNeeded()
        settle()
        for (line, shape) in [(44, EditorTextView.PointerShape.link), (45, .text)] {
            mouse = windowPoint(view, column: 10, screenRow: 2)
            NSCursor.crosshair.set()
            scroll(view, line: line)
            settle()
            XCTAssertEqual(NSCursor.current, EditorTextView.pointer(shape), "第 \(line) 行")
        }
        let scrollView = try XCTUnwrap(view.enclosingScrollView)
        XCTAssertEqual(cursorAreas(scrollView).first?.rect, scrollView.contentView.frame)
    }

    // MARK: - 不动它的时候

    /// 按着鼠标（拖动选择等）：不问，也不变；松开的时候马上对
    func testNothingChangesWhileTheButtonIsDown() throws {
        let view = try open().textView
        mouse = windowPoint(view, column: 10, screenRow: 6)
        NSCursor.crosshair.set()
        // 滚动停下之前按下
        scroll(view, line: 41)
        XCTAssertNotNil(view.pointerTimer)
        buttonDown = true
        settle()
        XCTAssertEqual(NSCursor.current, .crosshair)
        // 按着的时候滚动
        for line in 42...44 { scroll(view, line: line) }
        settle()
        XCTAssertEqual(NSCursor.current, .crosshair)
        XCTAssertEqual(asked, 0)
        buttonDown = false
        view.mouseUp(with: try event(.leftMouseUp, view, at: mouse))
        XCTAssertEqual(NSCursor.current, .pointingHand, "松开的时候对上")
    }

    /// 拖动选择到窗口外面、停在那里（一直滚动）：放手以后没有留下计时器在跑，形状也对
    func testDraggingASelectionWhileScrolling() throws {
        let view = try open().textView
        mouse = windowPoint(view, column: 10, screenRow: 6)
        view.mouseDown(with: try event(.leftMouseDown, view, at: mouse))
        buttonDown = true
        for row in 7..<20 {
            mouse = windowPoint(view, column: 12, screenRow: min(row, 12))
            view.mouseDragged(with: try event(.leftMouseDragged, view, at: mouse))
            view.scroll(NSPoint(x: 0, y: view.visibleRect.minY + view.lineHeight))
        }
        settle()
        XCTAssertEqual(asked, 0, "拖动的途中不问")
        XCTAssertNotNil(view.selection)
        buttonDown = false
        view.mouseUp(with: try event(.leftMouseUp, view, at: mouse))
        XCTAssertEqual(NSCursor.current, EditorTextView.pointer(view.pointerShape(at: view.convert(mouse, from: nil))))
        settle()
        XCTAssertNil(view.pointerTimer)
    }

    /// 别的窗口在前面：后面的窗口滚动（自动重新读入等）不改鼠标的形状
    func testWindowBehindDoesNotChangeThePointer() throws {
        let view = try open().textView, other = try open().textView
        front = other.window
        mouse = windowPoint(view, column: 10, screenRow: 6)
        NSCursor.crosshair.set()
        scroll(view, line: 44)
        settle()
        XCTAssertEqual(asked, 1)
        XCTAssertEqual(NSCursor.current, .crosshair, "前面是别的窗口")
        // 切到前面：马上对（不用等滚动）
        front = view.window
        NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: view.window)
        spin(0.02)
        XCTAssertEqual(NSCursor.current, .pointingHand)
        // 滚动停下之前切走
        NSCursor.crosshair.set()
        scroll(view, line: 45)
        front = other.window
        settle()
        XCTAssertEqual(NSCursor.current, .crosshair)
    }

    /// 鼠标不在正文上（状态栏・滚动条・窗口外面）：连问都不用问
    func testPointerOutsideTheTextIsLeftAlone() throws {
        let controller = try open()
        let view = controller.textView
        let scrollView = try XCTUnwrap(view.enclosingScrollView), content = try XCTUnwrap(controller.window?.contentView)
        let bar = try XCTUnwrap(controller.statusBar)
        let status = bar.convert(NSPoint(x: bar.bounds.midX, y: bar.bounds.midY), to: nil)
        var points = [("状态栏", status), ("窗口的下面", NSPoint(x: 100, y: -50)), ("窗口的右面", NSPoint(x: content.bounds.maxX + 40, y: 100))]
        if let ruler = scrollView.subviews.first(where: { $0 is EditorRulerView && !$0.isHidden }) {
            points.append(("标尺", ruler.convert(NSPoint(x: ruler.bounds.midX, y: ruler.bounds.midY), to: nil)))
        }
        for (what, point) in points {
            mouse = point
            NSCursor.crosshair.set()
            view.scroll(NSPoint(x: 0, y: view.visibleRect.minY + view.lineHeight * 3))
            settle()
            XCTAssertEqual(NSCursor.current, .crosshair, what)
        }
        XCTAssertEqual(asked, 0)
    }

    /// 自动滚动（中键）的途中：是自动滚动自己的形状
    func testAutoScrollKeepsItsOwnPointer() throws {
        let view = try open().textView
        mouse = windowPoint(view, column: 10, screenRow: 6)
        view.autoScroll.mode = 1
        NSCursor.crosshair.set()
        scroll(view, line: 44)
        settle()
        XCTAssertEqual(NSCursor.current, .crosshair)
        XCTAssertEqual(asked, 0)
        view.autoScroll.mode = 0
        scroll(view, line: 48)
        settle()
        XCTAssertEqual(NSCursor.current, .pointingHand)
    }

    // MARK: - 关窗口

    /// 滚动以后马上关窗口：还没有响的计时器不会让窗口留在内存里，窗口没了它也停了
    func testPendingTimerDoesNotKeepAClosedWindow() throws {
        weak var weakView: EditorTextView?
        weak var weakWindow: NSWindow?
        var timer: Timer?
        try autoreleasepool {
            let controller = try open()
            let view = controller.textView
            mouse = windowPoint(view, column: 10, screenRow: 6)
            scroll(view, line: 44)
            timer = try XCTUnwrap(view.pointerTimer)
            timer?.fireDate = .distantFuture	// 一直不响
            weakView = view
            weakWindow = controller.window
            documents.removeLast().close()
        }
        for _ in 0..<40 where weakView != nil || weakWindow != nil { autoreleasepool { spin(0.05) } }
        XCTAssertNil(weakView, "正文")
        XCTAssertNil(weakWindow, "窗口")
        XCTAssertEqual(timer?.isValid, false, "计时器停了")
        XCTAssertEqual(asked, 0)
    }

    /// 关窗口的时候计时器正好响：没有事
    func testTimerFiringAfterCloseIsHarmless() throws {
        let controller = try open()
        let view = controller.textView
        mouse = windowPoint(view, column: 10, screenRow: 6)
        NSCursor.crosshair.set()
        scroll(view, line: 44)
        documents.removeLast().close()
        controller.window?.orderOut(nil)
        view.enclosingScrollView?.removeFromSuperview()	// 已经不在窗口里
        XCTAssertNil(view.window)
        settle()
        let limit = Date(timeIntervalSinceNow: 5)
        while Date() < limit, view.pointerTimer != nil { spin(0.02) }	// settle は開いている文書しか見ない：閉じた文書のタイマーが鳴るまで待つ
        XCTAssertEqual(NSCursor.current, .crosshair)
        XCTAssertEqual(asked, 0)
        view.refreshPointerSoon()
        XCTAssertNil(view.pointerTimer, "不在窗口里就不做计时器")
    }
}
