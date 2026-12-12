// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge
import XCTest

/// 性能第 6 步「不占资源」：长时间使用内存不增长。
/// 反复开关窗口、反复编辑以后，文档都放掉了，App 占的内存（活动监视器的「内存」＝phys_footprint）不再往上涨。
final class MemoryGrowthTests: XCTestCase {
    private var workDir: URL!

    override func setUpWithError() throws {
        _ = TestCore.home
        _ = NSApplication.shared
        workDir = FileManager.default.temporaryDirectory.appendingPathComponent("memory-growth-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: workDir, withIntermediateDirectories: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: workDir)
    }

    /// 活动监视器的「内存」，MB
    private func footprintMB() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS ? Double(info.phys_footprint) / 1_048_576 : -1
    }

    private func spin(_ seconds: TimeInterval = 0.01) {
        RunLoop.main.run(until: Date(timeIntervalSinceNow: seconds))
    }

    private static let source: String = {
        var lines: [String] = []
        for i in 0..<400 {
            lines.append("static int calc\(i)(int value, const char* name)\t// 計算 \(i)")
            lines.append("{")
            lines.append("\tprintf(\"result = %d, 名前 = %s\\n\", value * \(i), name);")
            lines.append("}")
        }
        return lines.joined(separator: "\r\n") + "\r\n"
    }()

    /// 开一个窗口（打开文件、显示、画一遍、打几个字），再关掉
    private func openEditClose(_ url: URL) throws {
        try autoreleasepool {
            let document = SakuraDocument()
            try document.read(from: url, ofType: "public.plain-text")
            document.fileURL = url
            document.makeWindowControllers()
            let controller = try XCTUnwrap(document.editorWindowController)
            let view = try XCTUnwrap(controller.textView)
            controller.window?.setFrame(NSRect(x: 120, y: 120, width: 700, height: 500), display: false)
            controller.window?.contentView?.layoutSubtreeIfNeeded()
            view.contentDidChange()
            view.cacheDisplay(in: view.visibleRect, to: try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.visibleRect)))
            view.insertText("abc 日本語\n", replacementRange: NSRange(location: NSNotFound, length: 0))
            view.pageDown(nil)
            view.cacheDisplay(in: view.visibleRect, to: try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.visibleRect)))
            document.updateChangeCount(.changeCleared)
            document.close()
        }
        spin()
    }

    /// 反复开关 80 个窗口：文档都放掉了（活着的文档个数回到原来），内存在头 20 个之后不再涨
    func testOpeningAndClosingWindowsDoesNotGrowMemory() throws {
        let url = workDir.appendingPathComponent("window.cpp")
        try Data(Self.source.utf8).write(to: url)
        try openEditClose(url)	// 第一次：字体、菜单等只做一次的准备
        spin(0.2)
        let alive = EditorDocument.aliveCountForTesting
        for _ in 0..<20 { try openEditClose(url) }
        spin(0.3)
        let warm = footprintMB()
        for _ in 0..<60 { try openEditClose(url) }
        spin(0.3)
        let after = footprintMB()
        XCTAssertEqual(EditorDocument.aliveCountForTesting, alive, "关掉的文档都放掉了")
        XCTAssertGreaterThan(warm, 0)
        // 60 个窗口：漏掉一个文档（约 1 MB 以上）或一个窗口的位图的话，会涨几十 MB
        XCTAssertLessThan(after - warm, 12, "再开关 60 个窗口，内存没有往上涨（\(warm) → \(after) MB）")
    }

    /// 反复编辑（打字、撤销、粘贴、删除、滚动）：内存在头几轮之后不再涨
    func testRepeatedEditingDoesNotGrowMemory() throws {
        let url = workDir.appendingPathComponent("edit.cpp")
        try Data(Self.source.utf8).write(to: url)
        let document = SakuraDocument()
        try document.read(from: url, ofType: "public.plain-text")
        document.makeWindowControllers()
        defer {
            document.updateChangeCount(.changeCleared)
            document.close()
        }
        let controller = try XCTUnwrap(document.editorWindowController)
        let view = try XCTUnwrap(controller.textView)
        view.pasteboard = NSPasteboard(name: NSPasteboard.Name("memory-growth-tests-\(UUID().uuidString)"))
        controller.window?.setFrame(NSRect(x: 120, y: 120, width: 700, height: 500), display: false)
        controller.window?.contentView?.layoutSubtreeIfNeeded()
        let notFound = NSRange(location: NSNotFound, length: 0)
        let lineCount = document.editor.lineCount
        func round(_ n: Int) throws {
            try autoreleasepool {
                // 每一轮：到别的地方打一行字、选几行复制粘贴，然后全部撤销（文档回到原样，撤销的记录不会一直变长）
                view.setCaret(EditorPosition(line: (n * 37) % 1500, column: 0))
                for c in "int value\(n) = \(n); // 値" { view.insertText(String(c), replacementRange: notFound) }
                view.insertNewline(nil)
                for _ in 0..<5 { view.moveDownAndModifySelection(nil) }
                view.copy(nil)
                view.paste(nil)
                view.paste(nil)
                view.pageDown(nil)
                view.cacheDisplay(in: view.visibleRect, to: try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.visibleRect)))
                var guardCount = 0
                while document.editor.canUndo && guardCount < 200 {
                    view.undo(nil)
                    guardCount += 1
                }
                XCTAssertEqual(document.editor.lineCount, lineCount)
            }
            spin(0.002)
        }
        for n in 0..<30 { try round(n) }
        spin(0.3)
        let warm = footprintMB()
        for n in 30..<230 { try round(n) }
        spin(0.3)
        let after = footprintMB()
        XCTAssertFalse(document.editor.isModified)
        XCTAssertLessThan(after - warm, 12, "再编辑 200 轮，内存没有往上涨（\(warm) → \(after) MB）")
        // 排好的行的缓存有上限
        XCTAssertLessThanOrEqual(EditorTextView.typesetCacheCountForTesting, 4096)
    }
}

/// 性能第 6 步「启动快」：启动时提前读的东西（LaunchPrewarm）
final class LaunchPrewarmTests: XCTestCase {
    /// 提前读和不提前读，得到的工具栏图标一样；同时从主线程用也没问题
    func testPrewarmDoesNotChangeToolbarIcons() throws {
        LaunchPrewarm.start()
        let shared = ToolbarIcons.shared
        let fresh = ToolbarIcons()
        XCTAssertGreaterThan(shared.count, 0)
        XCTAssertEqual(shared.count, fresh.count)
        for index in [0, 1, 5, 33, shared.count - 1] {
            XCTAssertEqual(shared.image(index)?.tiffRepresentation, fresh.image(index)?.tiffRepresentation, "\(index)")
            XCTAssertEqual(shared.opaquePixelCount(index), fresh.opaquePixelCount(index), "\(index)")
        }
    }

    /// 量启动以外的时候，不记启动的阶段
    func testLaunchTraceIsOffOutsideStartupMeasurement() {
        XCTAssertFalse(LaunchTrace.isEnabled)
        LaunchTrace.mark("test")
        XCTAssertTrue(LaunchTrace.marks.isEmpty)
        XCTAssertGreaterThan(LaunchTrace.msSinceProcessStart(), 0)
    }
}
