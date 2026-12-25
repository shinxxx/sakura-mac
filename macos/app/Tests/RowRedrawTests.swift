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
    private var controller: EditorWindowController?
    private var fullCount = 0
    private var paintCount = 0
    /// 视图的大小变了、但只重画了一部分的次数
    private var resizedWithoutFullRedraw = 0

    override func setUpWithError() throws {
        _ = TestCore.home
        _ = NSApplication.shared
        workDir = FileManager.default.temporaryDirectory.appendingPathComponent("row-redraw-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: workDir, withIntermediateDirectories: true)
    }

    override func tearDown() {
        if let controller {
            controller.window?.orderOut(nil)
            window = nil
        }
        controller = nil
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

    // 画面的模拟（照最严的情况）：位图是整个视图那么大，画过的东西一直留着（AppKit 把画过的留着，滚动回来时不再画）。
    // valid 记着哪些点是「画好的」：整个重画（needsDisplay = true）时全部作废；App 让重画的范围（setNeedsDisplay(rect)）作废；
    // 然后把看得见的范围里作废的・从来没画过的部分画上（真的窗口里 AppKit 做的事）。
    // 所以滚动出去的行变了而 App 没让它重画的话，滚动回来时留着的旧东西会被比较查出来。

    /// 每个点是不是画好的（1：画好的）。和 screen 一样大
    private var valid: [UInt8] = []

    private func markValid(_ rect: NSRect, _ value: UInt8) {
        let width = screen.width, height = screen.height
        let x0 = max(0, Int(rect.minX.rounded(.down))), x1 = min(width, Int(rect.maxX.rounded(.up)))
        let y0 = max(0, Int(rect.minY.rounded(.down))), y1 = min(height, Int(rect.maxY.rounded(.up)))
        guard x0 < x1, y0 < y1 else { return }
        valid.withUnsafeMutableBufferPointer { buffer in
            for y in y0..<y1 { memset(buffer.baseAddress! + y * width + x0, Int32(value), x1 - x0) }
        }
    }

    /// 看得见的范围里还没画好的部分（几个长方形）
    private func invalidPieces(in visible: NSRect) -> [NSRect] {
        let width = screen.width, height = screen.height
        let x0 = max(0, Int(visible.minX.rounded(.down))), x1 = min(width, Int(visible.maxX.rounded(.up)))
        let y0 = max(0, Int(visible.minY.rounded(.down))), y1 = min(height, Int(visible.maxY.rounded(.up)))
        var pieces: [NSRect] = []
        var open: [(runs: [Int], top: Int)] = []	// 正在往下延伸的一组（runs：x 的起点・终点交替）
        func close(_ bottom: Int) {
            for group in open {
                var i = 0
                while i + 1 < group.runs.count {
                    pieces.append(NSRect(x: group.runs[i], y: group.top, width: group.runs[i + 1] - group.runs[i], height: bottom - group.top))
                    i += 2
                }
            }
            open = []
        }
        guard x0 < x1, y0 < y1 else { return [] }
        valid.withUnsafeBufferPointer { buffer in
            for y in y0..<y1 {
                var runs: [Int] = []
                let row = buffer.baseAddress! + y * width
                // 整行都画好的最常见：先快速看一遍
                if memchr(row + x0, 0, x1 - x0) != nil {
                    var x = x0
                    while x < x1 {
                        if row[x] == 0 {
                            let start = x
                            while x < x1 && row[x] == 0 { x += 1 }
                            runs.append(start)
                            runs.append(x)
                        } else {
                            x += 1
                        }
                    }
                }
                if let last = open.last, last.runs == runs { continue }
                close(y)
                if !runs.isEmpty { open = [(runs, y)] }
            }
        }
        close(y1)
        return pieces
    }

    /// 把看得见的范围里没画好的部分画上
    private func display(_ visible: NSRect) {
        let pieces = invalidPieces(in: visible)
        guard !pieces.isEmpty else { return }
        // AppKit 有时一块一块地让画，有时把几块合成一次（dirtyRect 是包起来的范围，画的范围剪成那几块）：轮流试
        paintCount += 1
        if paintCount % 2 == 0 || pieces.count < 2 || pieces.count > 32 {
            for rect in pieces { paint(rect, into: screen) }
        } else {
            let box = pieces.dropFirst().reduce(pieces[0]) { $0.union($1) }
            screen.saveGState()
            screen.clip(to: pieces)
            view.drawRectsOverride = pieces
            view.displayIgnoringOpacity(box, in: NSGraphicsContext(cgContext: screen, flipped: true))
            view.drawRectsOverride = nil
            screen.restoreGState()
        }
        for rect in pieces { markValid(rect, 1) }
    }

    /// 画面从头画一遍（窗口刚显示、整个重画）
    private func resetScreen() {
        screen = makeContext()
        valid = [UInt8](repeating: 0, count: screen.width * screen.height)
        display(view.visibleRect)
        fullCount = view.fullInvalidationCount
        view.invalidatedRects = []
    }

    /// 操作之后：照 App 让重画的范围画到画面上（滚动后露出来的、还没画好的部分也画），再和从头画的比较
    @discardableResult
    private func refreshAndCompare(_ what: String, file: StaticString = #filePath, line: UInt = #line) -> Bool {
        let visible = view.visibleRect
        let partial = view.fullInvalidationCount == fullCount ? view.lastRedrawRects : nil
        if let partial {
            // 视图的大小变了但没有整个重画（性能第 3 步）：已经画好的部分留在左上，新增加的部分还什么都没画。
            // 新增加的部分要 App 自己让它重画：涂成紫红色并当作「画好的」，App 没让它重画的话，比较时就会发现
            if screen.width != Int(view.bounds.width.rounded(.up)) || screen.height != Int(view.bounds.height.rounded(.up)) {
                let old = screen!, oldValid = valid
                let new = makeContext()
                var newValid = [UInt8](repeating: 1, count: new.width * new.height)
                if let from = old.data, let to = new.data {
                    let pixels = to.bindMemory(to: UInt32.self, capacity: new.bytesPerRow / 4 * new.height)
                    for i in 0..<(new.bytesPerRow / 4 * new.height) { pixels[i] = 0xFFFF_00FF }
                    let columns = min(old.width, new.width)
                    oldValid.withUnsafeBufferPointer { source in
                        newValid.withUnsafeMutableBufferPointer { target in
                            for y in 0..<min(old.height, new.height) {
                                memcpy(to + y * new.bytesPerRow, from + y * old.bytesPerRow, columns * 4)
                                memcpy(target.baseAddress! + y * new.width, source.baseAddress! + y * old.width, columns)
                            }
                        }
                    }
                }
                screen = new
                valid = newValid
                resizedWithoutFullRedraw += 1
            }
            for rect in partial + (view.invalidatedRects ?? []) { markValid(rect, 0) }	// 横向滚动后行号移动的地方也是（第 8 次全面测试 B9）
            display(visible)
            fullCount = view.fullInvalidationCount
        } else {
            resetScreen()
        }
        view.invalidatedRects = []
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
                // 只在很忙的时候偶尔失败过一次：把不同的地方写得详细一点，好查原因
                let columns = (0..<(x1 - x0)).filter { x in (0..<4).contains { abs(Int(pa[x * 4 + $0]) - Int(pb[x * 4 + $0])) > 3 } }
                let first = columns.first ?? 0, last = columns.last ?? 0
                let colors = (0..<4).map { "\(pa[first * 4 + $0])/\(pb[first * 4 + $0])" }.joined(separator: " ")
                let texts = (max(0, row - 1)...min(view.displayLineCount - 1, row + 1)).map { "\($0)「\(view.row($0).text)」" }.joined(separator: " ")
                XCTFail("\(what)：画面的第 \(row) 行（y = \(y)）和整个重画时不一样。重画的行：\(String(describing: view.lastRedrawnRows))。"
                        + "x = \(x0 + first)〜\(x0 + last)（\(columns.count) 点，颜色 \(colors)），看得见的范围 \(visible)，光标 \(view.caretRect)，行的文字 \(texts)",
                        file: file, line: line)
                // 两张图（留在画面上的、从头画的）存到临时文件夹：不同的那一行和上下各一行
                for (name, context) in [("screen", screen!), ("fresh", fresh)] {
                    let crop = CGRect(x: CGFloat(x0), y: view.lineTop(max(0, row - 1)), width: CGFloat(x1 - x0), height: view.lineHeight * 3)
                    guard let image = context.makeImage()?.cropping(to: crop) else { continue }
                    let url = FileManager.default.temporaryDirectory.appendingPathComponent("row-redraw-failure-\(name).png")
                    try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: url)
                    print("画像：\(url.path)")
                }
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
        var large = false
        for step in 0..<500 {
            let op = random.next(29)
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
            case 23:
                name = "ブックマーク"
                view.bookmarkSet(nil)
            case 24:
                name = "删 2 行"
                view.moveToBeginningOfLine(nil)
                view.moveDownAndModifySelection(nil)
                view.moveDownAndModifySelection(nil)
                view.deleteBackward(nil)
            case 25, 26:
                name = "行末加长（最宽的行变长）"
                view.moveToEndOfLine(nil)
                XCTAssertTrue(refreshAndCompare("第 \(step) 步 到行末"))
                view.insertText(String(repeating: "wide 0123 ", count: 1 + random.next(4)), replacementRange: notFound)
            case 27:
                name = "行末删 8 个字（最宽的行变短）"
                view.moveToEndOfLine(nil)
                XCTAssertTrue(refreshAndCompare("第 \(step) 步 到行末"))
                for _ in 0..<8 {
                    view.deleteBackward(nil)
                    XCTAssertTrue(refreshAndCompare("第 \(step) 步 行末 BackSpace"))
                }
            default:
                name = "改窗口的大小"
                large.toggle()
                window.setContentSize(large ? NSSize(width: 760, height: 520) : NSSize(width: 640, height: 420))
                window.contentView?.layoutSubtreeIfNeeded()
            }
            total += 1
            if view.fullInvalidationCount == fullCount && view.lastRedrawRects != nil { partial += 1 }
            if !refreshAndCompare("第 \(step) 步 \(name)") { break }
        }
        XCTAssertGreaterThan(partial * 2, total, "大部分操作只重画几行（\(partial) / \(total)）")
        XCTAssertGreaterThan(resizedWithoutFullRedraw, 20, "视图的大小变了（回车・删行・最宽的行变长变短）也只重画一部分")
    }

    // MARK: - 视图的大小变了（性能第 3 步）

    /// 回车（高度变）・最宽的行变长变短（宽度变）：不整个重画，画面和整个重画时一样
    func testSizeChangeRedrawsOnlyChangedRows() throws {
        try open("size.cpp", Self.cppText)
        // 画面下半部分的行（在上半部分回车的话，下面一大半的行都变了，照规则整个重画）
        let line = view.topVisibleRow + view.viewRowCount - 5
        view.setCaret(EditorPosition(line: line, column: 4))
        refreshAndCompare("移动光标")
        var height = view.frame.height
        view.insertNewline(nil)
        XCTAssertGreaterThan(view.frame.height, height, "多了一行，视图变高")
        XCTAssertEqual(view.fullInvalidationCount, fullCount, "回车：没有整个重画")
        XCTAssertNotNil(view.lastRedrawRects)
        refreshAndCompare("回车")
        height = view.frame.height
        view.setCaret(EditorPosition(line: line + 1, column: 0))	// 自动缩进的空白前面：BackSpace 并行
        refreshAndCompare("到行首")
        view.deleteBackward(nil)
        XCTAssertLessThan(view.frame.height, height, "少了一行，视图变矮")
        XCTAssertEqual(view.fullInvalidationCount, fullCount, "并行：没有整个重画")
        refreshAndCompare("BackSpace 并行")
        // 最宽的行
        view.moveToEndOfLine(nil)
        refreshAndCompare("到行末")
        view.insertText(String(repeating: "wide ", count: 30), replacementRange: notFound)
        refreshAndCompare("加长")
        var width = view.frame.width
        XCTAssertGreaterThan(width, view.enclosingScrollView?.contentSize.width ?? 0, "这一行比窗口宽")
        view.insertText("x", replacementRange: notFound)
        XCTAssertGreaterThan(view.frame.width, width, "最宽的行变长，视图变宽")
        XCTAssertEqual(view.fullInvalidationCount, fullCount, "最宽的行打字：没有整个重画")
        XCTAssertEqual(view.lastRedrawnRows?.count, 1)
        refreshAndCompare("最宽的行打字")
        width = view.frame.width
        view.deleteBackward(nil)
        XCTAssertLessThan(view.frame.width, width, "最宽的行变短，视图变窄")
        XCTAssertEqual(view.fullInvalidationCount, fullCount, "最宽的行 BackSpace：没有整个重画")
        refreshAndCompare("最宽的行 BackSpace")
        // 文档末尾：回车后新增加的部分（下面）
        view.setCaret(document.endPosition)
        refreshAndCompare("文档末尾")
        for i in 0..<5 {
            view.insertNewline(nil)
            refreshAndCompare("文档末尾回车 \(i)")
        }
        for i in 0..<5 {
            view.deleteBackward(nil)
            refreshAndCompare("文档末尾 BackSpace \(i)")
        }
        XCTAssertGreaterThan(resizedWithoutFullRedraw, 4)
    }

    /// 横向滚动出去再回来（真窗口的截图对照里查出的残影）：行首（光标・下划线画在左边）→ 行末（横向滚动，左边滚出去）
    /// → 上面的行（滚动回来）。滚出去的左边留着旧的光标和下划线的话，这里查得出来
    func testHorizontalScrollAwayAndBack() throws {
        try open("hscroll.cpp", Self.cppText)
        let line = view.topVisibleRow + 12
        view.setCaret(EditorPosition(line: line, column: 0))
        refreshAndCompare("移动光标")
        view.moveToEndOfLine(nil)
        refreshAndCompare("行末")
        view.insertText(String(repeating: "wide line 0123456789 ", count: 12), replacementRange: notFound)
        refreshAndCompare("加长")
        XCTAssertGreaterThan(view.visibleRect.minX, 200, "横向滚动了")
        view.moveToBeginningOfLine(nil)
        XCTAssertTrue(refreshAndCompare("行首（滚动回左边）"))
        XCTAssertLessThan(view.visibleRect.minX, 100)
        view.moveToEndOfLine(nil)
        XCTAssertTrue(refreshAndCompare("行末（左边滚出去）"))
        XCTAssertGreaterThan(view.visibleRect.minX, 200)
        XCTAssertEqual(view.fullInvalidationCount, fullCount, "只重画了几行")
        for i in 0..<6 {
            view.moveUp(nil)
            XCTAssertTrue(refreshAndCompare("↑ \(i)（滚动回左边）"))
        }
        XCTAssertLessThan(view.visibleRect.minX, 100)
        // 纵向也一样：光标行滚出去以后光标跳到远处，再滚动回来
        view.setCaret(EditorPosition(line: line + 3, column: 2))
        refreshAndCompare("移动光标")
        view.scrollRow(toTop: line + 40)
        refreshAndCompare("滚动（光标行滚出去）")
        view.suppressCaretScroll = true
        view.setCaret(EditorPosition(line: line + 50, column: 1))
        view.suppressCaretScroll = false
        refreshAndCompare("光标跳到看得见的行")
        view.scrollRow(toTop: max(0, line - 10))
        XCTAssertTrue(refreshAndCompare("滚动回来"))
    }

    /// 连按两次回车：每次都让光标的新位置重画（真窗口的截图对照里有一张「连按两次回车后没有光标」，查清不是漏画）。
    /// 光标亮着（刚输入）时，画面上光标的位置是光标的颜色
    func testCaretIsRedrawnAfterReturns() throws {
        try open("caret-return.cpp", Self.cppText)
        view.setCaret(EditorPosition(line: view.topVisibleRow + view.viewRowCount - 6, column: 4))
        refreshAndCompare("移动光标")
        for i in 0..<3 {
            view.insertNewline(nil)
            XCTAssertEqual(view.fullInvalidationCount, fullCount, "回车 \(i)：没有整个重画")
            let caret = view.caretRect
            let rects = try XCTUnwrap(view.lastRedrawRects)
            XCTAssertTrue(rects.contains { $0.contains(caret) }, "回车 \(i)：光标的新位置 \(caret) 在重画的范围里：\(rects)")
            XCTAssertTrue(view.isCaretBlinkOn, "回车 \(i)：刚输入时光标亮着")
            XCTAssertTrue(refreshAndCompare("回车 \(i)"))
            // 画面上光标的位置的点：和文字的背景色不一样（光标画上了）
            let x = Int(caret.minX.rounded(.down)), y = Int(caret.midY)
            let pixel = screen.data!.load(fromByteOffset: y * screen.bytesPerRow + x * 4, as: UInt32.self)
            let back = screen.data!.load(fromByteOffset: y * screen.bytesPerRow + (x + 40) * 4, as: UInt32.self)
            XCTAssertNotEqual(pixel, back, "回车 \(i)：光标画在 (\(x), \(y))")
        }
    }

    /// 真的编辑窗口（ルーラー・分割できるペイン付き）
    private func openController(_ name: String) throws -> EditorWindowController {
        let url = workDir.appendingPathComponent(name)
        try Data(Self.cppText.utf8).write(to: url)
        let document = try XCTUnwrap(EditorDocument())
        XCTAssertEqual(document.open(path: url.path), .success)
        let controller = EditorWindowController(document: document)
        self.controller = controller
        controller.window?.setFrame(NSRect(x: 100, y: 100, width: 800, height: 600), display: false)
        controller.window?.contentView?.layoutSubtreeIfNeeded()
        window = controller.window
        view = controller.textView
        window.makeFirstResponder(view)
        view.pasteboard = NSPasteboard(name: NSPasteboard.Name("row-redraw-tests-\(UUID().uuidString)"))
        view.contentDidChange()
        resetScreen()
        return controller
    }

    // MARK: - ルーラー（性能第 3 步）

    /// ルーラー：光标在同一个画面里动时只重画以前和现在的桁那两小块，画出来和整条重画时一样；横向滚动时整条重画
    func testRulerRedrawsOnlyCaretColumn() throws {
        _ = try openController("ruler.cpp")
        let ruler = try XCTUnwrap(view.rulerView)
        XCTAssertFalse(ruler.isHidden)
        func makeRulerContext() -> CGContext {
            let width = max(1, Int(ruler.bounds.width.rounded(.up))), height = max(1, Int(ruler.bounds.height.rounded(.up)))
            let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            context.translateBy(x: 0, y: CGFloat(height))
            context.scaleBy(x: 1, y: -1)
            return context
        }
        func paintRuler(_ rect: NSRect, into context: CGContext) {
            let clipped = rect.intersection(ruler.bounds)
            guard !clipped.isEmpty else { return }
            context.saveGState()
            context.clip(to: clipped)
            ruler.displayIgnoringOpacity(clipped, in: NSGraphicsContext(cgContext: context, flipped: true))
            context.restoreGState()
        }
        view.setCaret(EditorPosition(line: 7, column: 5))
        var rulerScreen = makeRulerContext()
        paintRuler(ruler.bounds, into: rulerScreen)
        var partialCount = 0, fullCount = 0
        func check(_ what: String, expectPartial: Bool? = nil, _ action: () -> Void) {
            let before = ruler.fullInvalidationCount
            action()
            let partial = ruler.fullInvalidationCount == before && rulerScreen.width == Int(ruler.bounds.width.rounded(.up))
            if let expectPartial { XCTAssertEqual(partial, expectPartial, "\(what)：只重画光标的桁") }
            if partial {
                partialCount += 1
                for rect in ruler.lastPartialRects { paintRuler(rect, into: rulerScreen) }
            } else {
                fullCount += 1
                rulerScreen = makeRulerContext()
                paintRuler(ruler.bounds, into: rulerScreen)
            }
            let fresh = makeRulerContext()
            paintRuler(ruler.bounds, into: fresh)
            let a = rulerScreen.data!.assumingMemoryBound(to: UInt8.self), b = fresh.data!.assumingMemoryBound(to: UInt8.self)
            let count = rulerScreen.bytesPerRow * rulerScreen.height
            if let index = (0..<count).first(where: { abs(Int(a[$0]) - Int(b[$0])) > 3 }) {
                XCTFail("\(what)：ルーラー的 x = \(index % rulerScreen.bytesPerRow / 4)、y = \(index / rulerScreen.bytesPerRow) 和整条重画时不一样。重画的范围：\(ruler.lastPartialRects)")
                rulerScreen = fresh
            }
        }
        check("→", expectPartial: true) { view.moveRight(nil) }
        XCTAssertEqual(ruler.lastPartialRects.count, 2, "以前的桁和现在的桁")
        check("打字", expectPartial: true) { view.insertText("a", replacementRange: notFound) }
        check("BackSpace", expectPartial: true) { view.deleteBackward(nil) }
        check("↓", expectPartial: true) { view.moveDown(nil) }
        check("同一个位置", expectPartial: true) { view.setCaret(view.caret) }
        XCTAssertEqual(ruler.lastPartialRects.count, 0, "光标没动：什么都不重画")
        check("回车", expectPartial: true) { view.insertNewline(nil) }
        check("跳到 30 桁", expectPartial: true) { view.setCaret(EditorPosition(line: 8, column: 30)) }
        check("TAB", expectPartial: true) { view.insertTab(nil) }
        // 行号的位数变了（99 → 100 行以上不会在这里发生）、横向滚动：整条重画
        check("行末加长到窗口外（横向滚动）") {
            view.moveToEndOfLine(nil)
            view.insertText(String(repeating: "wide ", count: 40), replacementRange: notFound)
        }
        var random = Random(state: 5)
        for step in 0..<200 {
            check("第 \(step) 步") {
                switch random.next(9) {
                case 0, 1: view.insertText(["a", "日", " ", ")"][random.next(4)], replacementRange: notFound)
                case 2: view.deleteBackward(nil)
                case 3: view.moveLeft(nil)
                case 4: view.moveRight(nil)
                case 5: view.moveDown(nil)
                case 6: view.insertNewline(nil)
                case 7: view.setCaret(EditorPosition(line: random.next(max(1, view.document.lineCount)), column: random.next(90)))
                default: view.moveToBeginningOfLine(nil)
                }
            }
        }
        XCTAssertGreaterThan(partialCount, fullCount, "大部分操作只重画光标的桁（\(partialCount) / \(partialCount + fullCount)）")
    }

    /// 分割窗口：作業中的ペイン只重画变了的行，别的ペイン整个重画
    func testSplitPanes() throws {
        let controller = try openController("split.cpp")
        let document = controller.textView.document
        XCTAssertTrue(CommandTable.perform(EditorTextView.splitVCode, from: controller.textView))
        controller.window?.contentView?.layoutSubtreeIfNeeded()
        let top = controller.panes[0], bottom = controller.panes[2]
        XCTAssertTrue(controller.textView === top)
        view = top
        window.makeFirstResponder(top)
        view.contentDidChange()
        resetScreen()
        view.setCaret(EditorPosition(line: 7, column: 5))
        refreshAndCompare("移动光标")
        var random = Random(state: 31)
        let typed = ["a", "(", "}", "/", "*", "日", " "]
        for step in 0..<120 {
            let otherBefore = bottom.fullInvalidationCount
            let changeBefore = document.changeCount
            switch random.next(8) {
            case 0...2: view.insertText(typed[random.next(typed.count)], replacementRange: notFound)
            case 3: view.insertNewline(nil)
            case 4: view.deleteBackward(nil)
            case 5: view.moveDown(nil)
            case 6: view.undo(nil)
            default:
                view.moveToEndOfLine(nil)
                view.insertText(String(repeating: "wide ", count: 12), replacementRange: notFound)
            }
            _ = (otherBefore, changeBefore)
            if !refreshAndCompare("第 \(step) 步") { break }
        }
        XCTAssertGreaterThan(resizedWithoutFullRedraw, 5)
    }

    /// 性能第 8 步：分割窗口里不是作業中的ペイン也只重画变了的行（以前每按一键整个重画）。
    /// 在上面的ペイン里打字，看下面的ペイン的画面：和整个重画时逐点相同
    func testSplitOtherPaneRedrawsOnlyChangedRows() throws {
        let controller = try openController("split-other.cpp")
        let document = controller.textView.document
        XCTAssertTrue(CommandTable.perform(EditorTextView.splitVCode, from: controller.textView))
        controller.window?.contentView?.layoutSubtreeIfNeeded()
        let top = controller.panes[0], bottom = controller.panes[2]
        window.makeFirstResponder(top)
        top.setCaret(EditorPosition(line: 7, column: 5))
        top.contentDidChange()
        view = bottom	// 画面は下のペインを見る
        resetScreen()
        var random = Random(state: 47)
        let typed = ["a", "(", "}", "/", "*", "日", " "]
        var partialCount = 0, changes = 0
        for step in 0..<160 {
            let otherBefore = bottom.fullInvalidationCount
            let changeBefore = document.changeCount
            switch random.next(9) {
            case 0...2: top.insertText(typed[random.next(typed.count)], replacementRange: notFound)
            case 3: top.insertNewline(nil)
            case 4: top.deleteBackward(nil)
            case 5: top.moveDown(nil)
            case 6: top.undo(nil)
            case 7: top.moveUp(nil)
            default:
                top.moveToEndOfLine(nil)
                top.insertText(String(repeating: "wide ", count: 12), replacementRange: notFound)
            }
            if document.changeCount != changeBefore {
                changes += 1
                if bottom.fullInvalidationCount == otherBefore { partialCount += 1 }
            }
            if !refreshAndCompare("第 \(step) 步") { break }
        }
        XCTAssertGreaterThan(changes, 60)
        XCTAssertGreaterThan(partialCount * 10, changes * 6, "大部分编辑下面的ペイン只重画变了的行（\(partialCount) / \(changes)）")
    }

    /// 窗口的宽度で折り返す：打字・回车・改窗口的大小（宽度变了行会重排）
    func testWrapAtWindowWidth() throws {
        let long = String(repeating: "wrap 折り返し text ", count: 40)
        try open("wrap-window.txt", "first\r\n\(long)\r\n\(long)\r\nlast\r\n" + String(repeating: "line\r\n", count: 40))
        view.wrapWindowWidth(nil)
        XCTAssertEqual(view.settings.wrapMethod, .windowWidth)
        resetScreen()
        var random = Random(state: 11)
        var large = false
        for step in 0..<200 {
            switch random.next(10) {
            case 0...2: view.insertText(["a", "あ", " ", "long words "][random.next(4)], replacementRange: notFound)
            case 3: view.deleteBackward(nil)
            case 4: view.insertNewline(nil)
            case 5: view.moveDown(nil)
            case 6: view.setCaret(document.endPosition)
            case 7: view.undo(nil)
            case 8:
                large.toggle()
                window.setContentSize(large ? NSSize(width: 520, height: 300) : NSSize(width: 640, height: 420))
                window.contentView?.layoutSubtreeIfNeeded()
            default: view.setCaret(EditorPosition(line: random.next(max(1, document.lineCount)), column: random.next(200)))
            }
            if !refreshAndCompare("第 \(step) 步") { break }
        }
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
