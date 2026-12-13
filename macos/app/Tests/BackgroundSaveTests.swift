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
        LongOperationProgress.backgroundWorkDelay = 0.12	// 别的线程慢一点：主线程一定能转几轮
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
        let window = NSWindow(contentRect: NSRect(x: 200, y: 200, width: 640, height: 420),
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
        var again: URL?, another: URL?
        var nestedRounds = 0
        LongOperationProgress.onBackgroundPump = { progress, round in
            if progress.savingDocument === other { nestedRounds += 1 }
            guard progress.savingDocument === document, round == 1 else { return }
            // 同一个文档再保存一次：不再交给别的线程，当场写完
            again = try? self.write(document, to: "nested-again.txt")
            // 别的文档的保存：照样交给别的线程，嵌套着等
            another = try? self.write(other, to: "nested-another.txt")
        }
        let target = try write(document, to: "nested-out.txt")
        XCTAssertGreaterThan(nestedRounds, 0)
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
        let target = try write(document, to: "close-out.txt")
        XCTAssertTrue(closed)
        XCTAssertEqual(try Data(contentsOf: target), try Data(contentsOf: url))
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
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        XCTAssertEqual(terminated, 1, "保存结束后退出")
        assertIdle()
    }

    func testAutoSaveSkipsTheDocumentBeingWritten() throws {
        let url = try makeFile("auto.txt", lines: 120_000)
        let document = try open(url)
        let saved = FileSafetyAgent.performAutoSave
        defer { FileSafetyAgent.performAutoSave = saved }
        var autoSaves = 0
        FileSafetyAgent.performAutoSave = { _, completion in
            autoSaves += 1
            completion()
        }
        var sawWriting = false
        LongOperationProgress.onBackgroundPump = { _, round in
            guard round == 2 else { return }
            sawWriting = document.isWritingInBackground
            document.fileSafety.checkAutoSave()
        }
        _ = try write(document, to: "auto-out.txt")
        XCTAssertTrue(sawWriting)
        XCTAssertEqual(autoSaves, 0)
        assertIdle()
    }
}
