// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge
import XCTest

/// 性能第 10 步：保存的写出放到别的线程（LongOperationProgress.runInBackground、SakuraDocument.writeSafely）。
///
/// - 写出来的文件和在主线程写的一样（核心库的测试 MacSaveBackgroundTest 比全部的编码；这里比经过 App 的路）
/// - 很快写完的文件不交给别的线程
/// - 写的期间：别的文档的编辑画面里打的字马上进去；正在保存的文档的输入、命令的快捷键等留到保存完，顺序不变
/// - 不是上書き保存的命令・自动保存开始的保存：输入全部留到保存完
/// - 写的期间：再保存一次、保存别的文档、关闭文档、退出 App 都不出错，文件完整
/// 收到的快捷键记下来的窗口
private final class ShortcutRecordingWindow: NSWindow {
    var shortcuts: [String] = []
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        shortcuts.append(event.charactersIgnoringModifiers ?? "")
        return true
    }
}

final class BackgroundSaveTests: XCTestCase {
    private var workDir: URL!
    private var windows: [NSWindow] = []

    override func setUpWithError() throws {
        _ = TestCore.home
        _ = NSApplication.shared
        workDir = FileManager.default.temporaryDirectory.appendingPathComponent("background-save-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: workDir, withIntermediateDirectories: true)
        LongOperationProgress.showDelay = 60
        LongOperationProgress.last = nil
        EditorDocument.backgroundSaveAfterMs = 0	// 写了 64 行就交给别的线程
        // 别的线程慢一点：主线程一定能转几轮（最多的测试要 5 轮）。写出本身很快（1.0.2 用几个线程写），机器忙的时候等 0.12 秒不够
        LongOperationProgress.backgroundWorkDelay = 0.5
        while NSApp.nextEvent(matching: .any, until: nil, inMode: .default, dequeue: true) != nil {}
    }

    override func tearDown() {
        LongOperationProgress.showDelay = 0.3
        LongOperationProgress.onUpdate = nil
        LongOperationProgress.onFinish = nil
        LongOperationProgress.onBackgroundPump = nil
        LongOperationProgress.backgroundWorkDelay = 0
        LongOperationProgress.exclusiveDepth = 0
        LongOperationProgress.terminate = { NSApp.terminate(nil) }
        LongOperationProgress.last = nil
        EditorDocument.backgroundSaveAfterMs = 50
        windows.forEach { $0.close() }
        windows = []
        while NSApp.nextEvent(matching: .any, until: nil, inMode: .default, dequeue: true) != nil {}
        try? FileManager.default.removeItem(at: workDir)
    }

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

    private func open(_ url: URL) throws -> SakuraDocument {
        let document = SakuraDocument()
        try document.read(from: url, ofType: "public.plain-text")
        return document
    }

    /// 文档的编辑画面放进一个窗口
    @discardableResult
    private func show(_ editor: EditorDocument) -> EditorTextView {
        let window = ShortcutRecordingWindow(contentRect: NSRect(x: 200, y: 200, width: 640, height: 420),
                                             styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        windows.append(window)
        let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 640, height: 420))
        let view = EditorTextView(document: editor)
        scrollView.documentView = view
        window.contentView = scrollView
        window.makeFirstResponder(view)
        view.contentDidChange()
        window.orderFront(nil)
        return view
    }

    private func key(_ text: String, window: NSWindow, command: Bool = false, keyCode: UInt16 = 0) -> NSEvent {
        NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: command ? [.command] : [], timestamp: 0,
                         windowNumber: window.windowNumber, context: nil, characters: text,
                         charactersIgnoringModifiers: text, isARepeat: false, keyCode: keyCode)!
    }

    private func mouse(_ type: NSEvent.EventType, window: NSWindow, at point: NSPoint = NSPoint(x: 100, y: 100)) -> NSEvent {
        NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: 0,
                           windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1,
                           pressure: type == .leftMouseDown || type == .rightMouseDown ? 1 : 0)!
    }

    private func write(_ document: SakuraDocument, to name: String) throws -> URL {
        let target = workDir.appendingPathComponent(name)
        try document.writeSafely(to: target, ofType: "public.plain-text", for: .saveAsOperation)
        return target
    }

    private func assertIdle(file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(LongOperationProgress.active.isEmpty, file: file, line: line)
        XCTAssertNil(LongOperationProgress.last?.window, file: file, line: line)
    }

    // MARK: - 写出来的文件

    func testBackgroundSaveWritesTheSameFile() throws {
        let url = try makeFile("same.txt", lines: 120_000)
        let original = try Data(contentsOf: url)
        var rounds = 0, writing = 0
        let document = try open(url)
        LongOperationProgress.onBackgroundPump = { progress, _ in
            rounds += 1
            if document.isWritingInBackground { writing += 1 }
            XCTAssertTrue(progress.isRunningInBackground)
            XCTAssertNil(progress.window, "不到 showDelay：小窗口不出")
        }
        // 改一个字再保存：保存后没有修改
        document.editor.insert("Z", at: EditorPosition(line: 0, column: 0))
        XCTAssertTrue(document.editor.isModified)
        let target = try write(document, to: "same-out.txt")
        XCTAssertGreaterThan(rounds, 2, "写的期间主线程在转")
        XCTAssertEqual(writing, rounds)
        XCTAssertFalse(document.isWritingInBackground)
        XCTAssertEqual(try Data(contentsOf: target), Data("Z".utf8) + original)
        XCTAssertFalse(document.editor.isModified)
        // 主线程一口气写的（没有交出去）也一样
        EditorDocument.backgroundSaveAfterMs = 60_000
        rounds = 0
        let direct = try write(document, to: "same-direct.txt")
        XCTAssertEqual(rounds, 0)
        XCTAssertEqual(try Data(contentsOf: direct), try Data(contentsOf: target))
        assertIdle()
    }

    func testEncodingAndEolOptionsGiveTheSameFile() throws {
        let url = try makeFile("options.txt", lines: 60_000)
        for (index, settings) in [SakuraDocument.SaveSettings(encoding: ECEncodingSJIS, bom: false, eol: .crlf),
                                  SakuraDocument.SaveSettings(encoding: ECEncodingUTF16LE, bom: true, eol: .cr),
                                  SakuraDocument.SaveSettings(encoding: ECEncodingUTF8, bom: true, eol: EditorEol.none)].enumerated() {
            var rounds = 0
            LongOperationProgress.onBackgroundPump = { _, _ in rounds += 1 }
            let background = try open(url)
            background.nextSaveSettings = settings
            EditorDocument.backgroundSaveAfterMs = 0
            let a = try write(background, to: "options-a-\(index).txt")
            XCTAssertGreaterThan(rounds, 0)
            rounds = 0
            let direct = try open(url)
            direct.nextSaveSettings = settings
            EditorDocument.backgroundSaveAfterMs = 60_000
            let b = try write(direct, to: "options-b-\(index).txt")
            XCTAssertEqual(rounds, 0)
            XCTAssertEqual(try Data(contentsOf: a), try Data(contentsOf: b), "\(index)")
            XCTAssertEqual(background.editor.text, direct.editor.text, "换行符统一后的文档也一样")
            XCTAssertEqual(background.editor.isModified, direct.editor.isModified)
            XCTAssertEqual(background.editor.canUndo, direct.editor.canUndo)
        }
        assertIdle()
    }

    func testQuickSaveStaysOnTheMainThread() throws {
        EditorDocument.backgroundSaveAfterMs = 50
        let url = try makeFile("small.txt", lines: 2000)
        var rounds = 0
        LongOperationProgress.onBackgroundPump = { _, _ in rounds += 1 }
        let document = try open(url)
        let target = try write(document, to: "small-out.txt")
        XCTAssertEqual(rounds, 0, "很快写完：不交给别的线程，不处理事件")
        XCTAssertEqual(try Data(contentsOf: target), try Data(contentsOf: url))
        assertIdle()
    }

    func testFailureThrowsTheSameError() throws {
        let document = try open(try makeFile("fail.txt", lines: 50_000))
        let target = workDir.appendingPathComponent("no-such-dir/x.txt")
        XCTAssertThrowsError(try document.writeSafely(to: target, ofType: "public.plain-text", for: .saveAsOperation)) { error in
            XCTAssertEqual((error as? CocoaError)?.code, .fileWriteUnknown)
        }
        XCTAssertFalse(document.isWritingInBackground)
        assertIdle()
    }

    // MARK: - 写的期间的输入

    /// 上書き保存・自动保存开始的保存：别的文档里打的字马上进去；正在保存的文档的字留到保存完
    func testOtherDocumentAcceptsTypingWhileSaving() throws {
        let url = try makeFile("typing.txt", lines: 120_000)
        let original = try Data(contentsOf: url)
        let document = try open(url)
        let own = show(document.editor)
        let other = show(try XCTUnwrap(EditorDocument()))
        let ownWindow = try XCTUnwrap(own.window), otherWindow = try XCTUnwrap(other.window)
        var during: [String] = []
        var dispatched = -1, deferred = -1
        LongOperationProgress.onBackgroundPump = { progress, round in
            if round == 1 {
                NSApp.postEvent(self.key("a", window: otherWindow), atStart: false)
                NSApp.postEvent(self.key("b", window: otherWindow), atStart: false)
            } else if round == 3 {
                during.append(other.document.text)	// 这时别的线程还在写
                XCTAssertTrue(document.isWritingInBackground)
                dispatched = progress.dispatchedInputCount
                NSApp.postEvent(self.key("x", window: ownWindow), atStart: false)	// 正在保存的文档：留着
                NSApp.postEvent(self.key("c", window: otherWindow), atStart: false)	// 有留着的以后：也留着（顺序不变）
            } else if round == 5 {
                during.append(other.document.text)
                during.append(String(own.document.text.prefix(6)))
                deferred = progress.deferredEventCount
            }
        }
        document.saveAllowsOtherWindowInput = true
        let target = try write(document, to: "typing-out.txt")
        XCTAssertEqual(during, ["ab", "ab", "line 0"], "别的文档的字在保存的期间进去了；正在保存的文档没有变")
        XCTAssertEqual(dispatched, 2)
        XCTAssertEqual(deferred, 2)
        XCTAssertEqual(try Data(contentsOf: target), original, "写出去的是保存开始时的内容")
        // 保存完：留着的按顺序补上
        XCTAssertEqual(other.document.text, "abc")
        XCTAssertTrue(own.document.text.hasPrefix("xline 0"), String(own.document.text.prefix(10)))
        XCTAssertTrue(document.editor.isModified, "保存后打进去的字：有修改")
        XCTAssertFalse(document.saveAllowsOtherWindowInput, "只管这一次保存")
        XCTAssertNil(NSApp.nextEvent(matching: .keyDown, until: nil, inMode: .default, dequeue: true))
        assertIdle()
    }

    /// 经过 NSDocument 的保存（上書き保存的路）：保存期间打给这个文档的字，在保存的后处理全部做完以后才进去
    func testInputForTheSavingDocumentArrivesAfterTheWholeSave() throws {
        let url = try makeFile("flow.txt", lines: 120_000)
        let original = try Data(contentsOf: url)
        let document = try open(url)
        document.fileURL = url
        let own = show(document.editor)
        let ownWindow = try XCTUnwrap(own.window)
        document.editor.insert("Z", at: EditorPosition(line: 0, column: 0))
        var rounds = 0
        LongOperationProgress.onBackgroundPump = { _, round in
            rounds += 1
            if round == 1 {
                NSApp.postEvent(self.key("x", window: ownWindow), atStart: false)
                NSApp.postEvent(self.key("y", window: ownWindow), atStart: false)
            }
        }
        var finished = false
        var textAtCompletion = "", modifiedAtCompletion = true
        document.save(to: url, ofType: "public.plain-text", for: .saveOperation) { error in
            XCTAssertNil(error)
            finished = true
            textAtCompletion = String(own.document.text.prefix(8))
            modifiedAtCompletion = document.isDocumentEdited
        }
        let limit = Date().addingTimeInterval(20)
        while !finished && Date() < limit { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
        XCTAssertTrue(finished)
        XCTAssertGreaterThan(rounds, 2)
        XCTAssertEqual(textAtCompletion, "Zline 0\t", "保存完成的时候字还没有进去")
        XCTAssertFalse(modifiedAtCompletion, "保存完成的时候没有修改")
        XCTAssertEqual(try Data(contentsOf: url), Data("Z".utf8) + original)
        XCTAssertTrue(own.document.text.hasPrefix("xyZline 0"), String(own.document.text.prefix(12)))
        XCTAssertTrue(document.isDocumentEdited, "保存后进去的字：有修改")
        XCTAssertNil(NSApp.nextEvent(matching: .keyDown, until: nil, inMode: .default, dequeue: true))
        assertIdle()
    }

    /// 关闭前的确认・退出・宏等开始的保存（没有立 saveAllowsOtherWindowInput）：输入全部留到保存完
    func testInputIsDeferredForOtherKindsOfSave() throws {
        let document = try open(try makeFile("deferred.txt", lines: 120_000))
        let other = show(try XCTUnwrap(EditorDocument()))
        let otherWindow = try XCTUnwrap(other.window)
        var during = "?"
        LongOperationProgress.onBackgroundPump = { progress, round in
            if round == 1 {
                NSApp.postEvent(self.key("a", window: otherWindow), atStart: false)
                NSApp.postEvent(self.key("b", window: otherWindow), atStart: false)
            } else if round == 4 {
                during = other.document.text
                XCTAssertEqual(progress.dispatchedInputCount, 0)
                XCTAssertEqual(progress.deferredEventCount, 2)
            }
        }
        _ = try write(document, to: "deferred-out.txt")
        XCTAssertEqual(during, "")
        XCTAssertEqual(other.document.text, "ab", "保存完按顺序补上")
        assertIdle()
    }

    /// 放行的规则：只动那个画面的键可以，命令的快捷键・正在保存的窗口・右键・标题栏不行
    func testWhichInputIsLetThrough() throws {
        let document = try open(try makeFile("rules.txt", lines: 120_000))
        let own = show(document.editor)
        let other = show(try XCTUnwrap(EditorDocument()))
        let ownWindow = try XCTUnwrap(own.window), otherWindow = try XCTUnwrap(other.window)
        var checked = false
        LongOperationProgress.onBackgroundPump = { progress, round in
            guard round == 2 else { return }
            checked = true
            XCTAssertTrue(progress.canDispatchWhileBackground(self.key("a", window: otherWindow)), "打字")
            XCTAssertTrue(progress.canDispatchWhileBackground(self.key("\u{F700}", window: otherWindow, keyCode: 126)), "↑")
            XCTAssertTrue(progress.canDispatchWhileBackground(self.key("\u{7F}", window: otherWindow, keyCode: 51)), "BackSpace")
            XCTAssertTrue(progress.canDispatchWhileBackground(self.key("\r", window: otherWindow, keyCode: 36)), "Enter")
            XCTAssertFalse(progress.canDispatchWhileBackground(self.key("s", window: otherWindow, command: true, keyCode: 1)), "⌘S")
            XCTAssertFalse(progress.canDispatchWhileBackground(self.key("w", window: otherWindow, command: true, keyCode: 13)), "⌘W")
            XCTAssertFalse(progress.canDispatchWhileBackground(self.key("q", window: otherWindow, command: true, keyCode: 12)), "⌘Q")
            XCTAssertFalse(progress.canDispatchWhileBackground(self.key("\u{F706}", window: otherWindow, keyCode: 99)), "F3（検索）")
            XCTAssertFalse(progress.canDispatchWhileBackground(self.key("a", window: ownWindow)), "正在保存的窗口")
            XCTAssertFalse(progress.canDispatchWhileBackground(self.mouse(.rightMouseDown, window: otherWindow)), "右键")
            XCTAssertTrue(progress.canDispatchWhileBackground(self.mouse(.leftMouseDown, window: otherWindow)), "文字区里的左键")
            XCTAssertTrue(progress.canDispatchWhileBackground(self.mouse(.leftMouseUp, window: otherWindow)), "接着的抬起")
            XCTAssertFalse(progress.canDispatchWhileBackground(self.mouse(.leftMouseDown, window: ownWindow)), "正在保存的窗口的左键")
            let titleBar = NSPoint(x: 100, y: otherWindow.frame.height - 8)
            XCTAssertFalse(progress.canDispatchWhileBackground(self.mouse(.leftMouseDown, window: otherWindow, at: titleBar)), "标题栏")
            LongOperationProgress.exclusiveDepth = 1
            XCTAssertFalse(progress.canDispatchWhileBackground(self.key("a", window: otherWindow)), "一个接一个地保存的途中")
            LongOperationProgress.exclusiveDepth = 0
            progress.allowsOtherWindowInput = false
            XCTAssertFalse(progress.canDispatchWhileBackground(self.key("a", window: otherWindow)))
        }
        document.saveAllowsOtherWindowInput = true
        _ = try write(document, to: "rules-out.txt")
        XCTAssertTrue(checked)
        // 功能的范围
        for code in [30200, 30210, 30211, 30221, 30222, 30260, 30311, 30351, 30401, 30451, 30601, 30602, 30604, 31099] {
            XCTAssertTrue(LongOperationProgress.isSafeWhileSaving(command: code), "\(code)")
        }
        for code in [30103, 30104, 30370, 30371, 30606, 30620, 30800, 31000, 31310, 31400, 0] {
            XCTAssertFalse(LongOperationProgress.isSafeWhileSaving(command: code), "\(code)")
        }
        assertIdle()
    }

    /// 小窗口（超过 showDelay）：有进度，不抢输入
    func testPanelShowsProgressWithoutTakingKey() throws {
        LongOperationProgress.showDelay = 0
        let document = try open(try makeFile("panel.txt", lines: 120_000))
        show(document.editor)
        var shown = 0
        LongOperationProgress.onUpdate = { progress in
            shown += 1
            XCTAssertEqual(progress.phase, .writing)
            XCTAssertEqual(progress.messageText, "ファイルを保存しています…")
            XCTAssertTrue(progress.window?.isVisible ?? false)
            XCTAssertFalse(progress.window?.isKeyWindow ?? true, "不抢输入")
            XCTAssertEqual(progress.window?.contentView?.subviews.compactMap { $0 as? NSButton }.count, 0, "没有キャンセル")
        }
        _ = try write(document, to: "panel-out.txt")
        XCTAssertGreaterThan(shown, 1)
        assertIdle()
    }

    // MARK: - 写的期间的别的操作

    func testSavingAgainAndSavingAnotherDocumentWhileSaving() throws {
        let url = try makeFile("nested.txt", lines: 120_000)
        let otherURL = try makeFile("nested-other.txt", lines: 80_000)
        let document = try open(url)
        let other = try open(otherURL)
        var again: URL?, another: URL?, samePath: URL?
        var nestedRounds = 0
        LongOperationProgress.onBackgroundPump = { progress, round in
            if progress.savingDocument === other { nestedRounds += 1 }
            guard progress.savingDocument === document, round == 1 else { return }
            // 同一个文档再保存一次（存到别的文件、存到同一个文件）：等别的线程写完，当场写（两个保存不同时写一个文件）
            again = try? self.write(document, to: "nested-again.txt")
            samePath = try? self.write(document, to: "nested-out.txt")
            // 别的文档的保存：也不再交给别的线程（同时只有一个），当场写完
            another = try? self.write(other, to: "nested-another.txt")
            XCTAssertTrue(document.isWritingInBackground, "外面的保存还没有收尾")
        }
        let target = try write(document, to: "nested-out.txt")
        XCTAssertEqual(nestedRounds, 0, "保存的途中不再开始第二个在别的线程写的保存")
        XCTAssertEqual(samePath, target)
        XCTAssertEqual(try Data(contentsOf: target), try Data(contentsOf: url))
        XCTAssertEqual(try Data(contentsOf: try XCTUnwrap(again)), try Data(contentsOf: url))
        XCTAssertEqual(try Data(contentsOf: try XCTUnwrap(another)), try Data(contentsOf: otherURL))
        XCTAssertFalse(document.editor.isModified)
        XCTAssertFalse(other.editor.isModified)
        assertIdle()
    }

    func testClosingTheDocumentWhileSavingKeepsTheFileWhole() throws {
        let url = try makeFile("close.txt", lines: 120_000)
        let document = try open(url)
        var closed = false
        LongOperationProgress.onBackgroundPump = { _, round in
            guard round == 2 else { return }
            closed = true
            document.close()
            document.editor.closeToUntitled()	// 行的数据丢掉：核心库等写完才丢
        }
        // 文件按清空之前的内容写完；但文档已经不是它了：这次保存不算数（报失败，不把旧的文件名和「没有修改」安到空文档上）
        XCTAssertThrowsError(try write(document, to: "close-out.txt"))
        XCTAssertTrue(closed)
        XCTAssertEqual(try Data(contentsOf: workDir.appendingPathComponent("close-out.txt")), try Data(contentsOf: url))
        XCTAssertEqual(document.editor.text, "")
        assertIdle()
    }

    func testQuitWhileSavingWaitsForTheSave() throws {
        let url = try makeFile("quit.txt", lines: 120_000)
        let document = try open(url)
        var terminated = 0, asked = false
        LongOperationProgress.terminate = { terminated += 1 }
        LongOperationProgress.onBackgroundPump = { _, round in
            guard round == 2 else { return }
            asked = true
            XCTAssertTrue(LongOperationProgress.deferTerminateIfBusy(), "保存中：这一次不退出")
            XCTAssertEqual(terminated, 0)
        }
        let target = try write(document, to: "quit-out.txt")
        XCTAssertTrue(asked)
        XCTAssertEqual(terminated, 0)
        XCTAssertEqual(try Data(contentsOf: target), try Data(contentsOf: url), "保存做完了")
        // 延后的退出排在主队列里：等到它前面的都做完（固定等 0.05 秒时，机器慢、第一轮实行循环忙着重画就轮不到）
        var drained = false
        DispatchQueue.main.async { drained = true }
        let limit = Date().addingTimeInterval(5)
        while !drained, Date() < limit { RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.01)) }
        XCTAssertTrue(drained)
        XCTAssertEqual(terminated, 1, "保存结束后退出")
        assertIdle()
    }

    /// 有文档在别的线程写的期间，所有文档的自动保存都推迟（保存里不再开始第二个保存），写完以后的下一次检查才保存
    func testAutoSaveOfEveryDocumentWaitsWhileOneIsBeingWritten() throws {
        let url = try makeFile("auto.txt", lines: 120_000)
        let document = try open(url)
        let other = try open(try makeFile("auto-other.txt", lines: 100))
        other.fileURL = workDir.appendingPathComponent("auto-other.txt")
        other.editor.insert("Z", at: EditorPosition(line: 0, column: 0))
        document.fileURL = url
        document.editor.insert("Z", at: EditorPosition(line: 0, column: 0))
        let saved = FileSafetyAgent.performAutoSave, savedClock = FileSafetyAgent.clock
        defer { FileSafetyAgent.performAutoSave = saved; FileSafetyAgent.clock = savedClock }
        var autoSaved: [SakuraDocument] = []
        FileSafetyAgent.performAutoSave = { document, completion in
            autoSaved.append(document)
            completion()
        }
        var now: TimeInterval = 1000
        FileSafetyAgent.clock = { now }
        for agent in [document.fileSafety, other.fileSafety] {
            agent.autoSaveTimer.setInterval(minutes: 1)
            agent.autoSaveTimer.enable(true)
            agent.autoSaveTimer.reset()
        }
        now += 3600	// 两个文档的自动保存都到时间了
        var sawWriting = false
        LongOperationProgress.onBackgroundPump = { _, round in
            guard round == 2 else { return }
            sawWriting = document.isWritingInBackground && LongOperationProgress.isWritingInBackground
            document.fileSafety.checkAutoSave()
            other.fileSafety.checkAutoSave()
        }
        _ = try write(document, to: "auto-out.txt")
        XCTAssertTrue(sawWriting)
        XCTAssertTrue(autoSaved.isEmpty, "写的期间哪个文档都不自动保存")
        XCTAssertFalse(LongOperationProgress.isWritingInBackground)
        other.fileSafety.checkAutoSave()
        XCTAssertEqual(autoSaved.count, 1, "写完以后的下一次检查：保存")
        XCTAssertTrue(autoSaved.first === other)
        assertIdle()
    }

    /// 保存的途中开始的另一个保存（当场写完）结束时，留着的输入还不补：等最外面的保存全部做完
    func testHeldInputWaitsForTheOutermostSave() throws {
        let document = try open(try makeFile("outer.txt", lines: 120_000))
        let other = try open(try makeFile("outer-other.txt", lines: 2000))
        let own = show(document.editor)
        let ownWindow = try XCTUnwrap(own.window)
        var afterNested = "?", heldAfterNested = -1
        LongOperationProgress.onBackgroundPump = { progress, round in
            guard progress.savingDocument === document else { return }
            if round == 1 {
                NSApp.postEvent(self.key("x", window: ownWindow), atStart: false)
                NSApp.postEvent(self.key("y", window: ownWindow), atStart: false)
            } else if round == 3 {
                _ = try? self.write(other, to: "outer-nested.txt")
                afterNested = String(own.document.text.prefix(6))
                heldAfterNested = LongOperationProgress.heldEventCount
                XCTAssertTrue(document.isWritingInBackground)
            }
        }
        _ = try write(document, to: "outer-out.txt")
        XCTAssertEqual(afterNested, "line 0", "里面的保存结束时字还没有进去（外面的还在写）")
        XCTAssertEqual(heldAfterNested, 2)
        XCTAssertTrue(own.document.text.hasPrefix("xyline 0"), String(own.document.text.prefix(10)))
        XCTAssertEqual(LongOperationProgress.heldEventCount, 0)
        assertIdle()
    }

    /// 保存的期间在这个文档的窗口里先点别的位置再打字：补的时候也是先点再打（字打在点的位置，不是原来的光标）
    func testClickThenTypingIsReplayedInOrder() throws {
        let document = try open(try makeFile("click.txt", lines: 120_000))
        let own = show(document.editor)
        let ownWindow = try XCTUnwrap(own.window)
        ownWindow.makeKeyAndOrderFront(nil)
        // 点的位置：先直接点一次，记下光标到了哪里，再回到文件的开头
        let point = NSPoint(x: 200, y: 200)
        ownWindow.sendEvent(mouse(.leftMouseDown, window: ownWindow, at: point))
        ownWindow.sendEvent(mouse(.leftMouseUp, window: ownWindow, at: point))
        let clicked = own.caret
        XCTAssertGreaterThan(clicked.line, 2)
        _ = own.runKeyCommand(30350)	// F_GOFILETOP
        XCTAssertEqual(own.caret.line, 0)
        LongOperationProgress.onBackgroundPump = { _, round in
            guard round == 1 else { return }
            NSApp.postEvent(self.mouse(.leftMouseDown, window: ownWindow, at: point), atStart: false)
            NSApp.postEvent(self.mouse(.leftMouseUp, window: ownWindow, at: point), atStart: false)
            for text in ["a", "b", "c"] { NSApp.postEvent(self.key(text, window: ownWindow), atStart: false) }
            // 再点回去一次、再打：鼠标和按键交替也按顺序
            NSApp.postEvent(self.mouse(.leftMouseDown, window: ownWindow, at: point), atStart: false)
            NSApp.postEvent(self.mouse(.leftMouseUp, window: ownWindow, at: point), atStart: false)
            NSApp.postEvent(self.key("d", window: ownWindow), atStart: false)
        }
        document.saveAllowsOtherWindowInput = true
        _ = try write(document, to: "click-out.txt")
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        XCTAssertFalse(own.document.text.hasPrefix("a"), "字没有打在原来的光标（文件的开头）")
        let line = own.document.text.split(separator: "\n", omittingEmptySubsequences: false)[clicked.line]
        let column = line.index(line.startIndex, offsetBy: clicked.column)
        XCTAssertTrue(line[column...].hasPrefix("dabc"), "点的位置：先 abc，再点回同一个位置打 d。实际 \(line)")
        XCTAssertEqual(LongOperationProgress.heldEventCount, 0)
        assertIdle()
    }

    /// 输入全部留下的保存（关闭前的确认等）的期间，点了别的窗口再按键：补的时候键交给点过的那个窗口
    /// （按下的时候 key 窗口还是原来的：不能交给原来的窗口。⌘W 会关错窗口）
    func testKeysAfterClickingAnotherWindowGoToThatWindow() throws {
        let document = try open(try makeFile("other-click.txt", lines: 120_000))
        let own = show(document.editor)
        let other = show(try XCTUnwrap(EditorDocument()))
        let ownWindow = try XCTUnwrap(own.window), otherWindow = try XCTUnwrap(other.window)
        // 测试的 App 不一定在前面（那时 key 窗口换不了）：key 窗口照「鼠标按在哪个窗口上」来算
        var keyWindow: NSWindow? = ownWindow
        let monitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { event in
            keyWindow = event.window
            return event
        }
        let savedKeyWindow = LongOperationProgress.currentKeyWindow
        LongOperationProgress.currentKeyWindow = { keyWindow }
        defer {
            LongOperationProgress.currentKeyWindow = savedKeyWindow
            monitor.map { NSEvent.removeMonitor($0) }
        }
        let point = NSPoint(x: 200, y: 200)
        var keyDuring: NSWindow?
        LongOperationProgress.onBackgroundPump = { _, round in
            if round == 1 {
                NSApp.postEvent(self.key("p", window: ownWindow), atStart: false)	// 点之前的键：原来的窗口
                NSApp.postEvent(self.mouse(.leftMouseDown, window: otherWindow, at: point), atStart: false)
                NSApp.postEvent(self.mouse(.leftMouseUp, window: otherWindow, at: point), atStart: false)
                // 这时 key 窗口还没有换（点击留着）：系统给的按键事件的窗口还是原来的
                NSApp.postEvent(self.key("q", window: ownWindow), atStart: false)
                NSApp.postEvent(self.key("w", window: ownWindow, command: true, keyCode: 13), atStart: false)
            } else if round == 3 {
                keyDuring = keyWindow
            }
        }
        _ = try write(document, to: "other-click-out.txt")	// 没有立 saveAllowsOtherWindowInput：输入全部留下
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        XCTAssertTrue(keyDuring === ownWindow)
        XCTAssertTrue(own.document.text.hasPrefix("pline 0"), String(own.document.text.prefix(10)))
        XCTAssertEqual(other.document.text, "q", "点了别的窗口以后的键进那个窗口")
        XCTAssertEqual((ownWindow as? ShortcutRecordingWindow)?.shortcuts, [], "⌘W 没有交给原来的窗口（不会关错窗口）")
        XCTAssertEqual((otherWindow as? ShortcutRecordingWindow)?.shortcuts, ["w"], "⌘W 交给点过的窗口")
        XCTAssertEqual(LongOperationProgress.heldEventCount, 0)
        assertIdle()
    }

    /// 补留着的输入的途中（鼠标事件放回队列处理的时候）：自动保存不开始，开始的保存也不交给别的线程
    /// （不然还没处理的点击会被收到列表的最后，后面的键先进去）
    func testNoSaveGoesToTheBackgroundWhileReplaying() throws {
        let document = try open(try makeFile("replay.txt", lines: 120_000))
        let big = try open(try makeFile("replay-big.txt", lines: 120_000))
        let auto = try open(try makeFile("replay-auto.txt", lines: 100))
        auto.fileURL = workDir.appendingPathComponent("replay-auto.txt")
        auto.editor.insert("Z", at: EditorPosition(line: 0, column: 0))
        let saved = FileSafetyAgent.performAutoSave, savedClock = FileSafetyAgent.clock
        defer { FileSafetyAgent.performAutoSave = saved; FileSafetyAgent.clock = savedClock }
        var autoSaves = 0
        FileSafetyAgent.performAutoSave = { _, completion in autoSaves += 1; completion() }
        var now: TimeInterval = 1000
        FileSafetyAgent.clock = { now }
        auto.fileSafety.autoSaveTimer.setInterval(minutes: 1)
        auto.fileSafety.autoSaveTimer.enable(true)
        auto.fileSafety.autoSaveTimer.reset()
        now += 3600
        let own = show(document.editor)
        let ownWindow = try XCTUnwrap(own.window)
        let point = NSPoint(x: 200, y: 200)
        ownWindow.sendEvent(mouse(.leftMouseDown, window: ownWindow, at: point))
        ownWindow.sendEvent(mouse(.leftMouseUp, window: ownWindow, at: point))
        let clicked = own.caret
        _ = own.runKeyCommand(30350)	// F_GOFILETOP
        var bigRounds = 0, replayingSeen = false, bigWritten: URL?
        LongOperationProgress.onBackgroundPump = { progress, round in
            if progress.savingDocument === big { bigRounds += 1 }
            guard progress.savingDocument === document, round == 1 else { return }
            NSApp.postEvent(self.mouse(.leftMouseDown, window: ownWindow, at: point), atStart: false)
            NSApp.postEvent(self.mouse(.leftMouseUp, window: ownWindow, at: point), atStart: false)
            NSApp.postEvent(self.key("a", window: ownWindow), atStart: false)
        }
        // 补的途中处理到鼠标按下的时候：定时器的自动保存、别的大文档的保存
        var monitor: Any?
        monitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { event in
            guard LongOperationProgress.isReplayingHeldInput, bigWritten == nil else { return event }
            replayingSeen = true
            auto.fileSafety.checkAutoSave()
            bigWritten = try? self.write(big, to: "replay-big-out.txt")
            return event
        }
        defer { monitor.map { NSEvent.removeMonitor($0) } }
        _ = try write(document, to: "replay-out.txt")
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        XCTAssertTrue(replayingSeen)
        XCTAssertEqual(autoSaves, 0, "补的途中不自动保存")
        XCTAssertEqual(bigRounds, 0, "补的途中开始的保存当场写")
        XCTAssertEqual(try Data(contentsOf: try XCTUnwrap(bigWritten)), try Data(contentsOf: workDir.appendingPathComponent("replay-big.txt")))
        let line = own.document.text.split(separator: "\n", omittingEmptySubsequences: false)[clicked.line]
        XCTAssertTrue(line[line.index(line.startIndex, offsetBy: clicked.column)...].hasPrefix("a"), "字打在点的位置。实际 \(line)")
        auto.fileSafety.checkAutoSave()
        XCTAssertEqual(autoSaves, 1, "补完以后的下一次检查：保存")
        assertIdle()
    }

    /// 输入全部留下的保存（关闭时选了保存）的期间点进别的窗口打字，保存完原来的窗口关了、别的窗口已经是 key：
    /// 字交给现在的 key 窗口（事件里记的是已经关了的窗口：不能丢）
    func testKeysForAClosedWindowGoToTheKeyWindow() throws {
        for withClick in [true, false] {
            let document = try open(try makeFile("closed-\(withClick).txt", lines: 120_000))
            let own = show(document.editor)
            let other = show(try XCTUnwrap(EditorDocument()))
            let ownWindow = try XCTUnwrap(own.window), otherWindow = try XCTUnwrap(other.window)
            var keyWindow: NSWindow? = ownWindow
            let savedKeyWindow = LongOperationProgress.currentKeyWindow
            LongOperationProgress.currentKeyWindow = { keyWindow }
            defer { LongOperationProgress.currentKeyWindow = savedKeyWindow }
            let point = NSPoint(x: 200, y: 200)
            LongOperationProgress.onBackgroundPump = { _, round in
                guard round == 1 else { return }
                if withClick {
                    NSApp.postEvent(self.mouse(.leftMouseDown, window: otherWindow, at: point), atStart: false)
                    NSApp.postEvent(self.mouse(.leftMouseUp, window: otherWindow, at: point), atStart: false)
                }
                NSApp.postEvent(self.key("q", window: ownWindow), atStart: false)
                NSApp.postEvent(self.key("r", window: ownWindow), atStart: false)
            }
            // 保存完（补之前）：原来的窗口关了，别的窗口成了 key
            LongOperationProgress.onFinish = { _ in
                ownWindow.orderOut(nil)
                keyWindow = otherWindow
            }
            _ = try write(document, to: "closed-out-\(withClick).txt")
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
            LongOperationProgress.onFinish = nil
            XCTAssertEqual(other.document.text, "qr", "有点击：\(withClick)")
            XCTAssertTrue(own.document.text.hasPrefix("line 0"))
            XCTAssertEqual(LongOperationProgress.heldEventCount, 0)
            assertIdle()
        }
    }
}
