// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge
import XCTest

/// 只重画变了的行（性能第 2 步，EditorTextView.invalidateChangedRows）。
///
/// 打字・移动光标之后不再整屏重画，只重画「画出来会不一样」的行。这里确认两件事：
/// - 画面和整屏重画时一模一样：用一张位图当作画面，每次操作之后只画 App 让重画的范围，再和从头画的一张逐点比较
/// - 真的只重画了几行（打一个字只重画那一行）
final class RowRedrawTests: XCTestCase {
    private var window: NSWindow!
    private var view: EditorTextView!
    private var document: EditorDocument { view.document }
    private var workDir: URL!
    private let notFound = NSRange(location: NSNotFound, length: 0)

    /// 当作画面的位图（和视图一样大，第 0 行是上端）
    private var screen: CGContext!
    private var screenVisible = NSRect.zero
    private var fullCount = 0

    override func setUpWithError() throws {
        _ = TestCore.home
        _ = NSApplication.shared
        workDir = FileManager.default.temporaryDirectory.appendingPathComponent("row-redraw-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: workDir, withIntermediateDirectories: true)
    }

    override func tearDown() {
        window?.close()
        window = nil
        view = nil
        screen = nil
        EditorTextView.partialRedrawEnabled = true
        try? FileManager.default.removeItem(at: workDir)
    }

    private func open(_ name: String, _ text: String) throws {
        let url = workDir.appendingPathComponent(name)
        try Data(text.utf8).write(to: url)
        let document = try XCTUnwrap(EditorDocument())
        XCTAssertEqual(document.open(path: url.path), .success)
        window = NSWindow(contentRect: NSRect(x: 200, y: 200, width: 640, height: 420),
                          styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 640, height: 420))
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        view = EditorTextView(document: document)
        view.pasteboard = NSPasteboard(name: NSPasteboard.Name("row-redraw-tests-\(UUID().uuidString)"))
        scrollView.documentView = view
        window.contentView = scrollView
        window.makeFirstResponder(view)
        view.contentDidChange()
        resetScreen()
    }

    private static let cppText: String = {
        var lines: [String] = ["#include <stdio.h>", "", "/* 最初のコメント", " * 二行目 the quick brown fox", " */"]
        for i in 0..<120 {
            lines.append("static int calc\(i)(int value, const char* name)\t// 計算 \(i)")
            lines.append("{")
            lines.append("\tint result = value * \(i) + 42;\t/* 結果 */")
            lines.append("\tif (result > 1000 && name[0] != 'x') { result -= (int)sizeof(name); }")
            lines.append("\tprintf(\"result = %d, 名前 = %s\\n\", result, name);\u{3000}// 全角空白")
            lines.append("\treturn result;")
            lines.append("}")
            lines.append("")
        }
        return lines.joined(separator: "\r\n") + "\r\n"
    }()

    // MARK: - 画面的模拟

    private func makeContext() -> CGContext {
        let width = max(1, Int(view.bounds.width.rounded(.up))), height = max(1, Int(view.bounds.height.rounded(.up)))
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        // 视图是上下颠倒的坐标（isFlipped）：位图也倒过来，视图的 y 就是位图的第 y 行
        // （displayIgnoringOpacity(_:in:) 不会自己倒，不这样做的话画出来的是上下颠倒的，比较的也不是看得见的部分）
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)
        return context
    }

    private func paint(_ rect: NSRect, into context: CGContext) {
        let clipped = rect.intersection(view.bounds)
        guard !clipped.isEmpty else { return }
        // 真的窗口里 AppKit 只让画进要重画的范围：这里也剪掉范围以外的（不剪的话 draw 多画的上下各一行会盖住没重画的行，残影查不出来）
        context.saveGState()
        context.clip(to: clipped)
        view.displayIgnoringOpacity(clipped, in: NSGraphicsContext(cgContext: context, flipped: true))
        context.restoreGState()
    }

    /// 画面从头画一遍（窗口刚显示、整个重画）
    private func resetScreen() {
        screen = makeContext()
        screenVisible = view.visibleRect
        paint(screenVisible, into: screen)
        fullCount = view.fullInvalidationCount
    }

    /// 操作之后：照 App 让重画的范围画到画面上（滚动后新露出来的部分也画），再和从头画的比较
    @discardableResult
    private func refreshAndCompare(_ what: String, file: StaticString = #filePath, line: UInt = #line) -> Bool {
        let visible = view.visibleRect
        let partial = view.fullInvalidationCount == fullCount ? view.lastRedrawRects : nil
        if let partial, screen.width == Int(view.bounds.width.rounded(.up)), screen.height == Int(view.bounds.height.rounded(.up)) {
            // 滚动后新露出来的部分（AppKit 会让它重画）
            if visible != screenVisible {
                if visible.minX == screenVisible.minX && visible.width == screenVisible.width && visible.intersects(screenVisible) {
                    if visible.minY < screenVisible.minY {
                        paint(NSRect(x: visible.minX, y: visible.minY, width: visible.width, height: screenVisible.minY - visible.minY), into: screen)
                    }
                    if visible.maxY > screenVisible.maxY {
                        paint(NSRect(x: visible.minX, y: screenVisible.maxY, width: visible.width, height: visible.maxY - screenVisible.maxY), into: screen)
                    }
                } else {
                    paint(visible, into: screen)
                }
            }
            for rect in partial { paint(rect.intersection(visible), into: screen) }
            screenVisible = visible
            fullCount = view.fullInvalidationCount
        } else {
            resetScreen()
        }
        // 从头画的一张（不记到「画面上的行」里）
        view.recordsDrawnRows = false
        let fresh = makeContext()
        paint(visible, into: fresh)
        view.recordsDrawnRows = true
        guard let a = screen.data, let b = fresh.data, screen.bytesPerRow == fresh.bytesPerRow else {
            XCTFail("没有位图", file: file, line: line)
            return false
        }
        let x0 = max(0, Int(visible.minX.rounded(.up))), x1 = min(screen.width, Int(visible.maxX.rounded(.down)))
        let y0 = max(0, Int(visible.minY.rounded(.up))), y1 = min(screen.height, Int(visible.maxY.rounded(.down)))
        guard x0 < x1, y0 < y1 else { return true }
        for y in y0..<y1 {
            let offset = y * screen.bytesPerRow + x0 * 4
            if memcmp(a + offset, b + offset, (x1 - x0) * 4) != 0 {
                // 颜色只差一点点（每个成分 3 以内）的点不算：改行記号等带抗锯齿的线，被重画范围的边切到时，
                // Core Graphics 算出的边上那一点的浓度会差 1〜2（255 级里，肉眼看不出），和光标闪烁时重画光标的范围一样。
                // 残影（没擦掉的字、光标、下划线）差得远比这个多
                let pa = (a + offset).assumingMemoryBound(to: UInt8.self), pb = (b + offset).assumingMemoryBound(to: UInt8.self)
                if !(0..<(x1 - x0) * 4).contains(where: { abs(Int(pa[$0]) - Int(pb[$0])) > 3 }) { continue }
                let row = Int((CGFloat(y) - view.lineTop(0)) / view.lineHeight)
                XCTFail("\(what)：画面的第 \(row) 行（y = \(y)）和整个重画时不一样。重画的行：\(String(describing: view.lastRedrawnRows))", file: file, line: line)
                resetScreen()
                return false
            }
        }
        return true
    }

    // MARK: - 只重画几行

    /// 打一个字、删一个字：只重画那一行
    func testTypingRedrawsOnlyTheLine() throws {
        try open("typing.cpp", Self.cppText)
        view.setCaret(EditorPosition(line: 7, column: 5))
        refreshAndCompare("移动光标")
        view.insertText("a", replacementRange: notFound)
        XCTAssertEqual(view.lastRedrawnRows, [7], "打一个字只重画那一行")
        XCTAssertEqual(view.fullInvalidationCount, fullCount, "没有整个重画")
        refreshAndCompare("打字")
        view.deleteBackward(nil)
        XCTAssertEqual(view.lastRedrawnRows, [7])
        XCTAssertEqual(view.fullInvalidationCount, fullCount)
        refreshAndCompare("BackSpace")
        view.insertTab(nil)
        XCTAssertEqual(view.lastRedrawnRows, [7])
        refreshAndCompare("TAB")
    }

    /// 移动光标：重画以前的行和现在的行（カーソル行アンダーライン）
    func testCaretMoveRedrawsOldAndNewLine() throws {
        try open("caret.cpp", Self.cppText)
        view.setCaret(EditorPosition(line: 7, column: 5))
        refreshAndCompare("移动光标")
        view.moveDown(nil)
        XCTAssertEqual(view.lastRedrawnRows, [7, 8])
        XCTAssertEqual(view.fullInvalidationCount, fullCount)
        refreshAndCompare("↓")
        view.setCaret(EditorPosition(line: 10, column: 3))	// return result; 的行：旁边没有括号
        refreshAndCompare("移动光标")
        view.moveRight(nil)
        XCTAssertEqual(view.lastRedrawnRows, [], "同一行里移动：只重画光标")
        XCTAssertEqual(view.fullInvalidationCount, fullCount)
        refreshAndCompare("→")
    }

    /// 输入 /* ：后面的行都变成注释的颜色，全部重画
    func testCommentStartRedrawsFollowingLines() throws {
        try open("comment.cpp", Self.cppText)
        // if 的行：注释一直到下一个函数的「/* 結果 */」的行才结束（第 8〜15 行变色）。
        // 第 6 行（{）不行：下一行就有「*/」，只有两行变色
        view.setCaret(EditorPosition(line: 8, column: 0))
        refreshAndCompare("移动光标")
        view.insertText("/", replacementRange: notFound)
        refreshAndCompare("/")
        view.insertText("*", replacementRange: notFound)
        let rows = view.lastRedrawnRows
        XCTAssertTrue(rows == nil || (rows?.count ?? 0) > 3, "后面的行也重画：\(String(describing: rows))")
        refreshAndCompare("/*")
        view.undo(nil)
        refreshAndCompare("撤销")
    }

    /// 关掉时和以前一样整个重画
    func testDisabledRedrawsEverything() throws {
        try open("disabled.cpp", Self.cppText)
        EditorTextView.partialRedrawEnabled = false
        view.setCaret(EditorPosition(line: 7, column: 5))
        let before = view.fullInvalidationCount
        view.insertText("a", replacementRange: notFound)
        XCTAssertNil(view.lastRedrawnRows)
        XCTAssertGreaterThan(view.fullInvalidationCount, before)
    }

    /// 很长的逻辑行（折り返して何千行）：不算每行的摘要（要算整个逻辑行的颜色，比画还慢），和以前一样整个重画
    func testVeryLongLogicalLineRedrawsEverything() throws {
        let long = String(repeating: "long line 長い行 ", count: EditorTextView.rowSignatureMaxLineLength / 14 + 100)
        try open("long.txt", "short\r\n\(long)\r\nshort")
        _ = document.setWrap(.settingWidth, columns: 60)
        view.contentDidChange()
        resetScreen()
        view.setCaret(EditorPosition(line: 1, column: 30))
        refreshAndCompare("移动光标")
        XCTAssertNil(view.rowSignature(1, lineCount: view.displayLineCount))
        XCTAssertNotNil(view.rowSignature(0, lineCount: view.displayLineCount))
        view.insertText("a", replacementRange: notFound)
        XCTAssertNil(view.lastRedrawnRows, "整个重画")
        refreshAndCompare("打字")
    }

    // MARK: - 画面和整个重画时一样

    private struct Random {
        var state: UInt64
        mutating func next(_ n: Int) -> Int {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return Int((state >> 33) % UInt64(n))
        }
    }

    /// 一连串的编辑・移动・选择・输入法操作，每一步之后画面都和整个重画时一模一样
    func testScreenMatchesFullRedrawAfterEveryOperation() throws {
        try open("random.cpp", Self.cppText)
        var random = Random(state: 20261212)
        var partial = 0, total = 0
        let typed = ["a", "x", " ", "(", ")", "{", "}", "\"", "/", "*", ";", "日", "本", "\u{3000}", "0", "'"]
        for step in 0..<400 {
            let op = random.next(24)
            let name: String
            switch op {
            case 0...6:
                let s = typed[random.next(typed.count)]
                name = "打字 \(s)"
                view.insertText(s, replacementRange: notFound)
            case 7: name = "回车"; view.insertNewline(nil)
            case 8: name = "TAB"; view.insertTab(nil)
            case 9, 10: name = "BackSpace"; view.deleteBackward(nil)
            case 11: name = "Delete"; view.deleteForward(nil)
            case 12: name = "←"; view.moveLeft(nil)
            case 13: name = "→"; view.moveRight(nil)
            case 14: name = "↑"; view.moveUp(nil)
            case 15: name = "↓"; view.moveDown(nil)
            case 16: name = "撤销"; view.undo(nil)
            case 17: name = "重做"; view.redo(nil)
            case 18: name = "Shift+↓"; view.moveDownAndModifySelection(nil)
            case 19: name = "Shift+→"; view.moveRightAndModifySelection(nil)
            case 20:
                name = "跳到别的行"
                view.setCaret(EditorPosition(line: random.next(max(1, document.lineCount)), column: random.next(12)))
            case 21:
                name = "粘贴 3 行"
                view.pasteboard.clearContents()
                view.pasteboard.setString("\tint pasted = 1;\t// 貼り付け\r\n\t/* x */\r\n\treturn;\r\n", forType: .string)
                view.paste(nil)
            case 22:
                name = "输入法：未确定文字 → 确定"
                view.setMarkedText("にほ", selectedRange: NSRange(location: 2, length: 0), replacementRange: notFound)
                XCTAssertTrue(refreshAndCompare("第 \(step) 步 输入法：未确定文字"))
                view.setMarkedText("日本", selectedRange: NSRange(location: 0, length: 2), replacementRange: notFound)
                XCTAssertTrue(refreshAndCompare("第 \(step) 步 输入法：转换"))
                view.insertText("日本", replacementRange: notFound)
            default:
                name = "ブックマーク"
                view.bookmarkSet(nil)
            }
            total += 1
            if view.fullInvalidationCount == fullCount && view.lastRedrawRects != nil { partial += 1 }
            if !refreshAndCompare("第 \(step) 步 \(name)") { break }
        }
        XCTAssertGreaterThan(partial * 2, total, "大部分操作只重画几行（\(partial) / \(total)）")
    }

    /// 折り返した长行、文档末尾（[EOF]）附近的编辑
    func testWrappedLinesAndEndOfFile() throws {
        let long = String(repeating: "wrap 折り返し text ", count: 40)
        try open("wrap.txt", "first\r\n\(long)\r\n\(long)\r\nlast")
        _ = document.setWrap(.settingWidth, columns: 40)
        view.contentDidChange()
        resetScreen()
        var random = Random(state: 7)
        for step in 0..<150 {
            switch random.next(8) {
            case 0...2: view.insertText(["a", "あ", " "][random.next(3)], replacementRange: notFound)
            case 3: view.deleteBackward(nil)
            case 4: view.insertNewline(nil)
            case 5: view.moveDown(nil)
            case 6: view.setCaret(document.endPosition)
            default: view.setCaret(EditorPosition(line: random.next(max(1, document.lineCount)), column: random.next(200)))
            }
            if !refreshAndCompare("第 \(step) 步") { break }
        }
    }
}
