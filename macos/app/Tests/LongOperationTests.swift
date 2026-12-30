// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge
import XCTest

/// 时间长的操作的进度和取消（性能第 5 步，LongOperation.swift）。
///
/// - 打开大文件：出进度的小窗口（读文件 → 排版），内容和不带进度时一样；可以取消（不出错误）
/// - 读文件的期间别的窗口的事情照常处理；排版的期间别的窗口的事件留着，结束后补上
/// - 保存：有进度，不能取消，写出来的文件一样
/// - 改折り返し：有进度，取消了恢复原样
/// - 操作中退出 App：先取消，结束后再退出
/// - 很快做完的操作不出窗口
final class LongOperationTests: XCTestCase {
    private var workDir: URL!
    private var windows: [NSWindow] = []

    override func setUpWithError() throws {
        _ = TestCore.home
        _ = NSApplication.shared
        workDir = FileManager.default.temporaryDirectory.appendingPathComponent("long-operation-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: workDir, withIntermediateDirectories: true)
        LongOperationProgress.showDelay = 0
        LongOperationProgress.last = nil
    }

    override func tearDown() {
        LongOperationProgress.showDelay = 0.3
        LongOperationProgress.pumpDelay = 0.05
        EditorCore.setProgressIntervalForTesting(16)
        LongOperationProgress.onUpdate = nil
        LongOperationProgress.onFinish = nil
        LongOperationProgress.onEarlyPump = nil
        LongOperationProgress.last = nil
        // 延后的退出还排在主队列里时（测试中途失败等）：在这里空跑掉，不留给下一个测试，也不真的退出
        LongOperationProgress.terminate = {}
        _ = drainMainQueue()
        LongOperationProgress.terminate = { NSApp.terminate(nil) }
        windows.forEach { $0.close() }
        windows = []
        try? FileManager.default.removeItem(at: workDir)
    }

    /// 读・写的途中每 1 毫秒报告一次进度，读新文件的时候很快就开始处理别的事情。
    /// 1.0.2 起用几个线程一起读写，十几 MB 只要二三十毫秒：按平常的间隔（16 毫秒），途中的处理来不及发生
    private func reportOften() {
        EditorCore.setProgressIntervalForTesting(1)
        LongOperationProgress.pumpDelay = 0.002
    }

    /// 处理掉队列里的事件，等到 0.3 秒没有新的来为止（最多 3 秒）。窗口出来・成为 key 以后，系统的事件（窗口的激活等）
    /// 会晚一点才来（macOS 15 的 GitHub 机器上遇到过）；有这样的事件等着时不提前处理是设计如此，测试要等它们来完再开始
    private func settleEvents() {
        let limit = Date().addingTimeInterval(3)
        while Date() < limit, NSApp.nextEvent(matching: .any, until: Date().addingTimeInterval(0.3), inMode: .default, dequeue: true) != nil {}
    }

    /// 等到现在排在主队列里的都做完（操作结束后延后的退出等）。不靠固定的时间：
    /// 排一个记号在最后，转实行循环到记号做完为止（主队列先进先出）。5 秒还没轮到算失败。
    /// （以前固定等 0.05 秒：改完折り返し后的第一轮实行循环要重画窗口，机器慢时这一轮就超过 0.05 秒，主队列还没轮到）
    @discardableResult
    private func drainMainQueue(timeout: TimeInterval = 5) -> Bool {
        var done = false
        DispatchQueue.main.async { done = true }
        let limit = Date().addingTimeInterval(timeout)
        while !done, Date() < limit {
            RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.01))
        }
        return done
    }

    /// lines 行的文件
    private func makeFile(_ name: String, lines: Int) throws -> URL {
        var text = ""
        text.reserveCapacity(lines * 60)
        for i in 0..<lines {
            text += "line \(i)\t" + String(repeating: "x", count: i * 7 % 90) + " 日本\n"
        }
        let url = workDir.appendingPathComponent(name)
        try Data(text.utf8).write(to: url)
        return url
    }

    private func plain(_ url: URL) throws -> EditorDocument {
        let document = try XCTUnwrap(EditorDocument())
        XCTAssertEqual(document.open(path: url.path), .success)
        return document
    }

    private func assertIdle(file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(LongOperationProgress.active.isEmpty, file: file, line: line)
        XCTAssertTrue(LongOperationProgress.loadingPaths.isEmpty, file: file, line: line)
        XCTAssertNil(LongOperationProgress.last?.window, "结束后小窗口关掉", file: file, line: line)
    }

    // MARK: - 打开

    func testOpenLargeFileShowsProgressAndGivesSameDocument() throws {
        let url = try makeFile("open.txt", lines: 150_000)
        var phases: [EditorProgressPhase] = []
        var messages: Set<String> = []
        var bars: [Double] = []
        var buttons = 0
        LongOperationProgress.onUpdate = { progress in
            XCTAssertTrue(progress.isShown)
            XCTAssertTrue(progress.window?.isVisible ?? false)
            XCTAssertEqual(progress.window?.title, "open.txt")
            XCTAssertEqual(LongOperationProgress.active.count, 1)
            XCTAssertTrue(LongOperationProgress.loadingPaths.contains(SakuraDocument.encodingKey(url)))
            if phases.last != progress.phase { phases.append(progress.phase) }
            messages.insert(progress.messageText)
            bars.append(progress.barValue)
            XCTAssertEqual(progress.barValue, Double(progress.percent))
            let button = progress.window?.contentView?.subviews.compactMap { $0 as? NSButton }.first
            if let button, button.isEnabled, button.title == "キャンセル" { buttons += 1 }
        }
        let document = SakuraDocument()
        try document.read(from: url, ofType: "public.plain-text")
        XCTAssertEqual(phases, [.reading, .layout])
        XCTAssertEqual(messages, ["ファイルを読み込んでいます…", "レイアウト情報を作成しています…"])
        XCTAssertTrue(bars.allSatisfy { (0...100).contains($0) })
        XCTAssertTrue(bars.contains(100))
        XCTAssertEqual(buttons, bars.count, "每次都有能按的キャンセル")
        assertIdle()
        let expected = try plain(url)
        XCTAssertEqual(document.editor.lineCount, 150_000)
        XCTAssertEqual(document.editor.layoutLineCount, expected.layoutLineCount)
        XCTAssertEqual(document.editor.text, expected.text)
        XCTAssertFalse(document.editor.isModified)
        XCTAssertEqual(document.editor.path, expected.path)
    }

    func testSmallFileShowsNothing() throws {
        LongOperationProgress.showDelay = 0.3
        let url = try makeFile("small.txt", lines: 50)
        var updates = 0
        LongOperationProgress.onUpdate = { _ in updates += 1 }
        let document = SakuraDocument()
        try document.read(from: url, ofType: "public.plain-text")
        XCTAssertEqual(updates, 0, "0.3 秒以内做完：不出窗口、不处理事件")
        XCTAssertEqual(LongOperationProgress.last?.pumpCount, 0)
        XCTAssertEqual(LongOperationProgress.last?.earlyPumpCount, 0)
        XCTAssertEqual(document.editor.lineCount, 50)
        assertIdle()
    }

    /// 性能第 8 步：小窗口出来之前（showDelay 以内），读新文件超过 pumpDelay 就处理别的窗口的事件。
    /// 小窗口不出，读出来的内容相同
    func testOtherWorkRunsBeforePanelWhileReading() throws {
        LongOperationProgress.showDelay = 60
        reportOften()
        let url = try makeFile("early.txt", lines: 200_000)
        settleEvents()	// 前面的测试留下的事件：有按键等着就不提前处理
        var updates = 0
        LongOperationProgress.onUpdate = { _ in updates += 1 }
        var ran = false
        DispatchQueue.main.async { ran = true }
        var ranBeforeFinish = false
        LongOperationProgress.onFinish = { _ in ranBeforeFinish = ran }
        let document = SakuraDocument()
        try document.read(from: url, ofType: "public.plain-text")
        XCTAssertTrue(ranBeforeFinish, "读文件的期间处理了别的事情")
        XCTAssertGreaterThan(LongOperationProgress.last?.earlyPumpCount ?? 0, 0)
        XCTAssertEqual(updates, 0, "小窗口没有出")
        XCTAssertEqual(LongOperationProgress.last?.pumpCount, 0)
        let expected = try plain(url)
        XCTAssertEqual(document.editor.lineCount, 200_000)
        XCTAssertEqual(document.editor.text, expected.text)
        assertIdle()
        // 保存、改折り返し（.panelOnly）不提前处理
        LongOperationProgress.pumpDelay = 0
        let progress = LongOperationProgress(title: "x", cancellable: false, policy: .panelOnly)
        _ = progress.update(phase: .reading, percent: 10)
        XCTAssertEqual(progress.earlyPumpCount, 0)
        progress.finish()
        // 排版的期间不提前处理（别的文档不能动）
        let layout = LongOperationProgress(title: "x", cancellable: true, policy: .allWindows)
        _ = layout.update(phase: .layout, percent: 10)
        XCTAssertEqual(layout.earlyPumpCount, 0)
        layout.finish()
    }

    func testCancelOpenWhileReadingAndWhileLayout() throws {
        let url = try makeFile("cancel.txt", lines: 150_000)
        for target in [EditorProgressPhase.reading, .layout] {
            var sawLayout = false
            LongOperationProgress.onUpdate = { progress in
                if progress.phase == .layout { sawLayout = true }
                if progress.phase == target {
                    // 按「キャンセル」
                    let button = progress.window?.contentView?.subviews.compactMap { $0 as? NSButton }.first
                    button?.performClick(nil)
                }
            }
            let document = SakuraDocument()
            XCTAssertThrowsError(try document.read(from: url, ofType: "public.plain-text")) { error in
                XCTAssertEqual((error as? CocoaError)?.code, .userCancelled, "取消不出错误的对话框")
            }
            XCTAssertEqual(sawLayout, target == .layout)
            XCTAssertTrue(LongOperationProgress.last?.canceled ?? false)
            XCTAssertEqual(document.editor.lineCount, 0, "文档还是原来的空文档")
            assertIdle()
        }
        // 取消以后还能照常打开
        LongOperationProgress.onUpdate = nil
        let document = SakuraDocument()
        try document.read(from: url, ofType: "public.plain-text")
        XCTAssertEqual(document.editor.lineCount, 150_000)
    }

    /// 读文件的期间主线程上等着的事情（别的窗口的操作）照常处理；排版的期间的事件留着，结束后补上
    func testOtherWorkRunsWhileReadingAndIsDeferredWhileLayout() throws {
        let url = try makeFile("pump.txt", lines: 200_000)
        var ranWhileReading = false
        var queued = false
        var postedInLayout = false
        var deliveredInLayout = false
        func marker() -> NSEvent {
            NSEvent.otherEvent(with: .applicationDefined, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
                               context: nil, subtype: 77, data1: 1234, data2: 0)!
        }
        var doneReadingWork = false
        LongOperationProgress.onUpdate = { progress in
            if progress.phase == .reading && !queued {
                queued = true
                DispatchQueue.main.async { doneReadingWork = true }
            }
            if progress.phase == .layout {
                if !postedInLayout {
                    ranWhileReading = doneReadingWork
                    postedInLayout = true
                    NSApp.postEvent(marker(), atStart: false)
                } else if NSApp.nextEvent(matching: .applicationDefined, until: nil, inMode: .default, dequeue: false) == nil {
                    deliveredInLayout = true	// 被取走而没有留着
                }
            }
        }
        let document = SakuraDocument()
        try document.read(from: url, ofType: "public.plain-text")
        XCTAssertTrue(queued && postedInLayout)
        XCTAssertTrue(ranWhileReading, "读文件的期间处理了别的事情")
        _ = deliveredInLayout
        // 排版期间来的事件：结束后还在队列里
        var found = false
        while let event = NSApp.nextEvent(matching: .any, until: nil, inMode: .default, dequeue: true) {
            if event.type == .applicationDefined && event.subtype.rawValue == 77 && event.data1 == 1234 { found = true }
        }
        XCTAssertTrue(found, "排版期间的事件结束后补上")
        XCTAssertEqual(document.editor.lineCount, 200_000)
        assertIdle()
    }

    // MARK: - 保存

    func testSaveShowsProgressAndCannotBeCanceled() throws {
        reportOften()
        let url = try makeFile("save.txt", lines: 200_000)
        LongOperationProgress.showDelay = 10
        let document = SakuraDocument()
        try document.read(from: url, ofType: "public.plain-text")
        let plainTarget = workDir.appendingPathComponent("plain.txt")
        XCTAssertEqual(try plain(url).save(to: plainTarget.path), .success)

        LongOperationProgress.showDelay = 0
        var updates = 0
        LongOperationProgress.onUpdate = { progress in
            updates += 1
            XCTAssertEqual(progress.phase, .writing)
            XCTAssertEqual(progress.messageText, "ファイルを保存しています…")
            XCTAssertEqual(progress.window?.contentView?.subviews.compactMap { $0 as? NSButton }.count, 0, "没有キャンセル")
            progress.cancel()
            XCTAssertFalse(progress.canceled)
        }
        let target = workDir.appendingPathComponent("saved.txt")
        try document.writeSafely(to: target, ofType: "public.plain-text", for: .saveAsOperation)
        XCTAssertGreaterThan(updates, 0)
        XCTAssertEqual(try Data(contentsOf: target), try Data(contentsOf: plainTarget))
        XCTAssertEqual(try Data(contentsOf: target), try Data(contentsOf: url))
        assertIdle()
    }

    // MARK: - 折り返し

    private func makeView(_ url: URL) throws -> EditorTextView {
        let document = try plain(url)
        let window = NSWindow(contentRect: NSRect(x: 200, y: 200, width: 640, height: 420),
                              styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        windows.append(window)
        let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 640, height: 420))
        let view = EditorTextView(document: document)
        scrollView.documentView = view
        window.contentView = scrollView
        window.makeFirstResponder(view)
        view.contentDidChange()
        return view
    }

    func testWrapChangeShowsProgressAndCancelRestores() throws {
        let url = try makeFile("wrap.txt", lines: 150_000)
        let view = try makeView(url)
        let document = view.document
        XCTAssertTrue(document.setWrap(.settingWidth, columns: 80))
        let rows = document.layoutLineCount
        view.setCaret(EditorPosition(line: 100_000, column: 3))

        // 取消：恢复原样
        var updates = 0
        LongOperationProgress.onUpdate = { progress in
            updates += 1
            XCTAssertEqual(progress.phase, .layout)
            XCTAssertTrue(progress.window?.parent === view.window, "小窗口跟着文档的窗口")
            progress.cancel()
        }
        XCTAssertFalse(view.changeLayout(progress: true) { document.setWrap(.settingWidth, columns: 30) })
        XCTAssertGreaterThan(updates, 0)
        XCTAssertEqual(document.viewSettings.wrapMethod, .settingWidth)
        XCTAssertEqual(document.viewSettings.wrapColumns, 80)
        XCTAssertEqual(document.layoutLineCount, rows)
        XCTAssertEqual(view.caret.line, 100_000)
        assertIdle()

        // 不取消：和不带进度时一样
        updates = 0
        LongOperationProgress.onUpdate = { _ in updates += 1 }
        XCTAssertTrue(view.changeLayout(progress: true) { document.setWrap(.settingWidth, columns: 30) })
        XCTAssertGreaterThan(updates, 0)
        let expected = try plain(url)
        XCTAssertTrue(expected.setWrap(.settingWidth, columns: 30))
        XCTAssertEqual(document.layoutLineCount, expected.layoutLineCount)
        XCTAssertGreaterThan(document.layoutLineCount, rows)
        XCTAssertEqual(view.caret.line, 100_000, "光标留在原来的逻辑位置")
        XCTAssertEqual(view.caret.column, 3)
        assertIdle()
    }

    // MARK: - 退出

    func testQuitWhileLoadingCancelsThenTerminates() throws {
        let url = try makeFile("quit.txt", lines: 150_000)
        var terminated = 0
        LongOperationProgress.terminate = { terminated += 1 }
        XCTAssertFalse(LongOperationProgress.deferTerminateIfBusy(), "没有操作在进行：照常退出")
        var asked = false
        LongOperationProgress.onUpdate = { _ in
            guard !asked else { return }
            asked = true
            XCTAssertTrue(LongOperationProgress.deferTerminateIfBusy(), "操作中：这一次不退出")
            XCTAssertEqual(terminated, 0)
        }
        let document = SakuraDocument()
        XCTAssertThrowsError(try document.read(from: url, ofType: "public.plain-text"))
        XCTAssertEqual(terminated, 0)
        XCTAssertTrue(drainMainQueue())
        XCTAssertEqual(terminated, 1, "操作结束后退出")
        XCTAssertFalse(LongOperationProgress.terminatePending)
        assertIdle()
    }

    /// 卡死测试后的补测：改折り返し的途中退出 App。先取消（折り返し恢复原样、光标不动），结束后再退出一次
    func testQuitWhileChangingWrapCancelsRestoresThenTerminates() throws {
        let url = try makeFile("quit-wrap.txt", lines: 150_000)
        let view = try makeView(url)
        let document = view.document
        XCTAssertTrue(document.setWrap(.settingWidth, columns: 80))
        let rows = document.layoutLineCount
        view.setCaret(EditorPosition(line: 100_000, column: 3))
        var terminated = 0
        LongOperationProgress.terminate = { terminated += 1 }
        var asked = 0
        LongOperationProgress.onUpdate = { _ in
            asked += 1
            // 途中来了两次退出的请求（⌘Q 连按）：都不马上退出
            if asked <= 2 {
                XCTAssertTrue(LongOperationProgress.deferTerminateIfBusy(), "操作中：这一次不退出")
                XCTAssertEqual(terminated, 0)
            }
        }
        XCTAssertFalse(view.changeLayout(progress: true) { document.setWrap(.settingWidth, columns: 30) }, "被取消")
        XCTAssertGreaterThan(asked, 0)
        XCTAssertEqual(document.viewSettings.wrapColumns, 80, "恢复原样")
        XCTAssertEqual(document.layoutLineCount, rows)
        XCTAssertEqual(view.caret.line, 100_000)
        XCTAssertEqual(view.caret.column, 3)
        XCTAssertEqual(terminated, 0)
        XCTAssertTrue(drainMainQueue())
        XCTAssertEqual(terminated, 1, "操作结束后只退出一次")
        XCTAssertFalse(LongOperationProgress.terminatePending)
        assertIdle()

        // 退出被用户取消（保存的确认等）之后，同一个窗口还能照常改折り返し
        LongOperationProgress.onUpdate = nil
        XCTAssertTrue(view.changeLayout(progress: true) { document.setWrap(.settingWidth, columns: 30) })
        XCTAssertEqual(document.viewSettings.wrapColumns, 30)
        XCTAssertGreaterThan(document.layoutLineCount, rows)
        assertIdle()
    }

    /// 正在读的文件不重复打开
    func testSameFileIsNotOpenedTwiceWhileLoading() throws {
        let url = try makeFile("twice.txt", lines: 150_000)
        var nested: Error?
        var asked = false
        let controller = SakuraDocumentController()
        LongOperationProgress.onUpdate = { _ in
            guard !asked else { return }
            asked = true
            controller.openDocument(withContentsOf: url, display: false) { document, _, error in
                XCTAssertNil(document)
                nested = error
            }
        }
        let document = SakuraDocument()
        try document.read(from: url, ofType: "public.plain-text")
        XCTAssertTrue(asked)
        XCTAssertEqual((nested as? CocoaError)?.code, .userCancelled)
        XCTAssertEqual(document.editor.lineCount, 150_000)
        assertIdle()
    }

    // MARK: - 排版期间留着的事件（代码审查的修正）

    private func key(_ text: String, window: NSWindow, command: Bool = false) -> NSEvent {
        NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: command ? [.command] : [], timestamp: 0,
                         windowNumber: window.windowNumber, context: nil, characters: text,
                         charactersIgnoringModifiers: text, isARepeat: false, keyCode: 0)!
    }

    private func mouse(_ type: NSEvent.EventType, window: NSWindow) -> NSEvent {
        NSEvent.mouseEvent(with: type, location: NSPoint(x: 100, y: 100), modifierFlags: [], timestamp: 0,
                           windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: type == .mouseMoved ? 0 : 1,
                           pressure: type == .leftMouseDown ? 1 : 0)!
    }

    private func marker(_ n: Int) -> NSEvent {
        NSEvent.otherEvent(with: .applicationDefined, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
                           context: nil, subtype: 79, data1: n, data2: 0)!
    }

    /// 文件开完以后的事情（NSDocument 的 showWindows 相当）：新文档的窗口出来成为 key，然后照队列的顺序处理。
    /// 按键交给那时的 key 窗口，点击让被点的窗口成为 key（NSApplication.sendEvent 的做法。测试的进程不在最前面时
    /// 系统不给 key 窗口，所以这里自己记着）。返回处理的顺序
    private func showAndDrain(_ document: SakuraDocument) -> (order: [String], window: NSWindow) {
        let window = NSWindow(contentRect: NSRect(x: 240, y: 240, width: 640, height: 420),
                              styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        windows.append(window)
        let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 640, height: 420))
        let view = EditorTextView(document: document.editor)
        scrollView.documentView = view
        window.contentView = scrollView
        window.makeFirstResponder(view)
        view.contentDidChange()
        window.makeKeyAndOrderFront(nil)
        var key: NSWindow = window
        var order: [String] = []
        while let event = NSApp.nextEvent(matching: .any, until: nil, inMode: .default, dequeue: true) {
            switch event.type {
            case .keyDown:
                order.append(event.characters ?? "?")
                key.sendEvent(event)
            case .leftMouseDown:
                order.append("down")
                if let target = event.window { key = target }
            case .leftMouseUp:
                order.append("up")
            case .applicationDefined where event.subtype.rawValue == 79:
                order.append("m\(event.data1)")
            default:
                NSApp.sendEvent(event)
            }
        }
        return (order, window)
    }

    /// 性能第 8 步：小窗口出来之前提前处理事件时，按键的去向和以前完全一样。
    /// 读文件期间按的键留在队列里（原来的窗口收不到），文件开完以后照原来的顺序落在新开的窗口里；
    /// 按键之前来的鼠标的移动提前处理了，按键之后来的留在按键后面
    func testKeysTypedBeforePanelStayQueuedForTheNewWindow() throws {
        LongOperationProgress.showDelay = 60
        reportOften()
        let url = try makeFile("early-keys.txt", lines: 200_000)
        let other = try makeView(try makeFile("old.txt", lines: 3))
        let otherWindow = try XCTUnwrap(other.window)
        otherWindow.makeKeyAndOrderFront(nil)
        let otherBefore = other.document.text
        settleEvents()
        var calls = 0, movedGone = false
        LongOperationProgress.onEarlyPump = { _ in
            calls += 1
            if calls == 1 {
                NSApp.postEvent(self.mouse(.mouseMoved, window: otherWindow), atStart: false)	// 按键之前：提前处理
            } else if calls == 2 {
                movedGone = NSApp.nextEvent(matching: .mouseMoved, until: nil, inMode: .default, dequeue: false) == nil
                NSApp.postEvent(self.key("a", window: otherWindow), atStart: false)
                NSApp.postEvent(self.key("b", window: otherWindow), atStart: false)
                NSApp.postEvent(self.mouse(.mouseMoved, window: otherWindow), atStart: false)	// 按键之后：留在按键后面
                NSApp.postEvent(self.marker(2), atStart: false)
            }
        }
        let document = SakuraDocument()
        try document.read(from: url, ofType: "public.plain-text")
        XCTAssertGreaterThan(calls, 3, "读的时间够长")
        XCTAssertTrue(movedGone, "按键之前的鼠标的移动提前处理了")
        XCTAssertNil(LongOperationProgress.last?.window)
        XCTAssertEqual(LongOperationProgress.last?.earlyPumpCount, 1, "有按键等着以后不再处理")
        XCTAssertEqual(other.document.text, otherBefore, "原来的窗口没有收到字")
        XCTAssertFalse(document.editor.isModified)
        XCTAssertNotNil(NSApp.nextEvent(matching: .mouseMoved, until: nil, inMode: .default, dequeue: false), "按键之后的没有提前处理")
        let (order, _) = showAndDrain(document)
        XCTAssertEqual(order, ["a", "b", "m2"], "按键和它后面的事件的顺序不变")
        XCTAssertTrue(document.editor.text.hasPrefix("abline 0"), String(document.editor.text.prefix(12)))
        XCTAssertEqual(other.document.text, otherBefore)
        assertIdle()
    }

    /// 读文件期间先点了别的窗口 B 再打字：点击不提前处理（提前处理的话开完后新窗口成为 key，字会进新文档）。
    /// 点击、按键都照原来的顺序留着，开完以后：新窗口成为 key → 点击让 B 成为 key → 字进 B。和改之前一样
    func testClickThenKeysBeforePanelGoToTheClickedWindow() throws {
        LongOperationProgress.showDelay = 60
        reportOften()
        let url = try makeFile("early-click.txt", lines: 200_000)
        let other = try makeView(try makeFile("b.txt", lines: 3))
        let otherWindow = try XCTUnwrap(other.window)
        otherWindow.orderFront(nil)
        let otherBefore = other.document.text
        settleEvents()
        var calls = 0
        LongOperationProgress.onEarlyPump = { _ in
            calls += 1
            if calls == 1 {
                NSApp.postEvent(self.mouse(.leftMouseDown, window: otherWindow), atStart: false)
                NSApp.postEvent(self.mouse(.leftMouseUp, window: otherWindow), atStart: false)
            } else if calls == 3 {
                NSApp.postEvent(self.mouse(.mouseMoved, window: otherWindow), atStart: false)	// 点击后面的也不提前处理
                NSApp.postEvent(self.key("a", window: otherWindow), atStart: false)
                NSApp.postEvent(self.key("b", window: otherWindow), atStart: false)
            }
        }
        let document = SakuraDocument()
        try document.read(from: url, ofType: "public.plain-text")
        XCTAssertGreaterThan(calls, 4, "读的时间够长")
        XCTAssertEqual(LongOperationProgress.last?.earlyPumpCount, 0, "点击等着：一次也没有提前处理")
        XCTAssertNotNil(NSApp.nextEvent(matching: .mouseMoved, until: nil, inMode: .default, dequeue: false))
        XCTAssertEqual(other.document.text, otherBefore)
        let (order, _) = showAndDrain(document)
        XCTAssertEqual(order, ["down", "up", "a", "b"], "点击和按键的顺序不变")
        XCTAssertTrue(other.document.text.hasPrefix("ab"), "字进了被点的窗口：" + String(other.document.text.prefix(12)))
        XCTAssertTrue(document.editor.text.hasPrefix("line 0"), "新打开的文档没有收到字")
        XCTAssertFalse(document.editor.isModified)
        assertIdle()
    }

    /// 排版期间给别的窗口打的字：结束后送回原来的窗口（不落到新打开的文档上），先后的顺序不变
    /// （最后一次处理事件以后才来的字排在后面）；原来的窗口已经关了的丢掉
    func testKeysTypedDuringLayoutGoToTheirOwnWindowInOrder() throws {
        let url = try makeFile("keys.txt", lines: 200_000)
        let other = try makeView(try makeFile("other.txt", lines: 3))
        let closed = try makeView(try makeFile("closed.txt", lines: 3))
        let otherWindow = try XCTUnwrap(other.window), closedWindow = try XCTUnwrap(closed.window)
        otherWindow.orderFront(nil)
        closedWindow.orderFront(nil)
        let closedBefore = closed.document.text
        var posted = false
        LongOperationProgress.onUpdate = { progress in
            guard progress.phase == .layout, !posted else { return }
            posted = true
            NSApp.postEvent(self.key("a", window: otherWindow), atStart: false)
            NSApp.postEvent(self.key("x", window: closedWindow), atStart: false)
            NSApp.postEvent(self.key("b", window: otherWindow), atStart: false)
        }
        var late = false
        LongOperationProgress.onFinish = { _ in
            // 最后一次处理事件以后才来的
            late = true
            NSApp.postEvent(self.key("c", window: otherWindow), atStart: false)
            closedWindow.orderOut(nil)
        }
        let document = SakuraDocument()
        try document.read(from: url, ofType: "public.plain-text")
        XCTAssertTrue(posted && late)
        XCTAssertTrue(other.document.text.hasPrefix("abcline 0"), String(other.document.text.prefix(12)))
        XCTAssertEqual(closed.document.text, closedBefore, "窗口已经关了：丢掉")
        XCTAssertTrue(document.editor.text.hasPrefix("line 0"), "新打开的文档没有收到字")
        XCTAssertEqual(document.editor.lineCount, 200_000)
        XCTAssertFalse(document.editor.isModified)
        // 队列里没有剩下按键
        XCTAssertNil(NSApp.nextEvent(matching: .keyDown, until: nil, inMode: .default, dequeue: true))
        assertIdle()
    }

    /// 别的事件（鼠标等）按原来的顺序放回队列
    func testOtherEventsDeferredDuringLayoutKeepOrder() throws {
        let url = try makeFile("order.txt", lines: 200_000)
        func marker(_ n: Int) -> NSEvent {
            NSEvent.otherEvent(with: .applicationDefined, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
                               context: nil, subtype: 78, data1: n, data2: 0)!
        }
        var posted = false
        LongOperationProgress.onUpdate = { progress in
            guard progress.phase == .layout, !posted else { return }
            posted = true
            NSApp.postEvent(marker(1), atStart: false)
            NSApp.postEvent(marker(2), atStart: false)
        }
        LongOperationProgress.onFinish = { _ in NSApp.postEvent(marker(3), atStart: false) }
        let document = SakuraDocument()
        try document.read(from: url, ofType: "public.plain-text")
        var order: [Int] = []
        while let event = NSApp.nextEvent(matching: .any, until: nil, inMode: .default, dequeue: true) {
            if event.type == .applicationDefined && event.subtype.rawValue == 78 { order.append(event.data1) }
        }
        XCTAssertEqual(order, [1, 2, 3])
    }

    /// 正在读的文件：「閉じて開く」・拖到无题窗口（replace(with:)）也不重复打开
    func testReplaceWithDoesNotOpenFileThatIsLoading() throws {
        let url = try makeFile("replace.txt", lines: 150_000)
        let untitled = SakuraDocument()
        var asked = false
        LongOperationProgress.onUpdate = { progress in
            guard !asked, progress.phase == .reading else { return }
            asked = true
            untitled.replace(with: url)
        }
        let document = SakuraDocument()
        try document.read(from: url, ofType: "public.plain-text")
        XCTAssertTrue(asked)
        XCTAssertNil(untitled.fileURL, "没有再读一遍")
        XCTAssertEqual(untitled.editor.lineCount, 0)
        XCTAssertEqual(document.editor.lineCount, 150_000)
        // 读完以后照常能打开（这里没有登记到 NSDocumentController，所以读进来）
        LongOperationProgress.onUpdate = nil
        untitled.replace(with: url)
        XCTAssertEqual(untitled.editor.lineCount, 150_000)
        assertIdle()
    }
}
