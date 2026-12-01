// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge
import XCTest

/// 绘制、颜色、选择、字体的测试（计划第 28 步）。
///
/// - 颜色用类型别设置的值（原版的默认值：米色的背景、蓝色的行号等），与系统的深色模式无关
/// - 选择范围的颜色按原版的规则混合（文字色和背景色相同时 30% 半透明）
/// - 选择：Shift+方向键、拖动、Shift+点击、すべて選択、Option+拖动的矩形选择；有选择时输入替换选择范围
/// - 字体：改变后重新排版
final class EditorDrawingTests: XCTestCase {
    private var window: NSWindow!
    private var view: EditorTextView!
    private var document: EditorDocument { view.document }
    private let notFound = NSRange(location: NSNotFound, length: 0)

    override func setUpWithError() throws {
        _ = TestCore.home
        _ = NSApplication.shared
        let document = try XCTUnwrap(EditorDocument())
        window = NSWindow(contentRect: NSRect(x: 200, y: 200, width: 600, height: 400),
                          styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        view = EditorTextView(document: document)
        scrollView.documentView = view
        window.contentView = scrollView
        window.makeFirstResponder(view)
        view.contentDidChange()
    }

    override func tearDown() {
        window.close()
        window = nil
        view = nil
    }

    private func load(_ text: String) {
        XCTAssertEqual(document.insert(text, at: EditorPosition(line: 0, column: 0)), .success)
        view.setCaret(EditorPosition(line: 0, column: 0))
    }

    private var text: String { document.text }

    // MARK: - 颜色

    /// 默认颜色与原版相同，深色模式下编辑区也不变（shin 选择的方案：照原版用设置里的颜色）
    func testDefaultColorsFromTypeSettings() {
        XCTAssertEqual(view.color(.text).back, 0xFFFBF0)
        XCTAssertEqual(view.color(.text).text, 0x000000)
        XCTAssertEqual(view.color(.lineNumber).text, 0x0000FF)
        XCTAssertTrue(view.color(.caretLineUnderline).display)
        // 光标颜色：输入法关闭时「キャレット」（黑），打开时「IMEキャレット」（红）。
        // 运行测试的 Mac 当时的输入方式决定是哪一个（运行者用中文、日文输入法时是红），两种都确认
        XCTAssertEqual(view.color(.caret).text, 0x000000)
        XCTAssertEqual(view.color(.caretIme).text, 0xFF0000)
        XCTAssertEqual(view.caretColor, view.isInputMethodOn ? 0xFF0000 : 0x000000, "光标颜色跟着输入法的状态")
        let background = view.enclosingScrollView?.backgroundColor.usingColorSpace(.sRGB)
        XCTAssertEqual(background?.redComponent ?? 0, 1.0, accuracy: 0.01)
        XCTAssertEqual(background?.blueComponent ?? 0, 240.0 / 255, accuracy: 0.01)

        for name in [NSAppearance.Name.aqua, .darkAqua] {
            view.appearance = NSAppearance(named: name)
            assertColor(pixel(at: NSPoint(x: 300, y: 200)), 0xFFFBF0, "\(name.rawValue)：编辑区是设置的背景色")
        }
    }

    /// 选择范围的颜色：原版 GetTextColorByColorInfo2 / GetBackColorByColorInfo2（30% 混合）
    func testSelectionColorMixing() {
        let select = view.color(.select)
        XCTAssertEqual(select.text, select.back)
        XCTAssertEqual(view.overlayTextColor(select, on: 0x000000), 0x0E1F3A)
        XCTAssertEqual(view.overlayBackColor(select, on: 0xFFFBF0), 0xC1CFE3)
        // 文字色和背景色不同时，原样用
        var custom = select
        custom.text = 0xFFFFFF
        XCTAssertEqual(view.overlayTextColor(custom, on: 0x000000), 0xFFFFFF)
        XCTAssertEqual(view.overlayBackColor(custom, on: 0xFFFBF0), 0x316AC5)
    }

    /// 画出来的颜色：文字区域、行号区域、选择范围
    func testRenderedColors() {
        load("abcdef\nxyz\n")
        let w = CGFloat(document.charWidth)
        let caret = view.caretRect
        let y = caret.midY + view.lineHeight   // 第 2 行（光标不在这一行，没有アンダーライン）
        assertColor(pixel(at: NSPoint(x: caret.minX + 20 * w, y: y)), 0xFFFBF0, "文字区域：米色")
        assertColor(pixel(at: NSPoint(x: 2, y: y)), 0xEFEFEF, "行号区域：灰色")

        view.selectAll(nil)
        assertColor(pixel(at: NSPoint(x: caret.minX + w * 0.5, y: caret.minY + 1)), 0xC1CFE3, "选择范围的背景")
        assertColor(pixel(at: NSPoint(x: caret.minX + 20 * w, y: caret.minY + 1)), 0xFFFBF0, "行末之后不涂")
    }

    /// 改过的行：行号用「変更行」的设置（粗体）
    func testModifiedLines() {
        XCTAssertFalse(document.isLineModified(0))
        view.insertText("abc", replacementRange: notFound)
        XCTAssertTrue(document.isLineModified(0))
        XCTAssertTrue(view.color(.lineNumberModified).bold)
        view.undo(nil)
        XCTAssertFalse(document.isLineModified(0))
    }

    // MARK: - 选择

    func testShiftArrowSelection() {
        load("abcdef\nxyz\n")
        view.doCommand(by: #selector(NSResponder.moveRightAndModifySelection(_:)))
        view.doCommand(by: #selector(NSResponder.moveRightAndModifySelection(_:)))
        view.doCommand(by: #selector(NSResponder.moveRightAndModifySelection(_:)))
        XCTAssertEqual(view.selection?.from.column, 0)
        XCTAssertEqual(view.selection?.to.column, 3)
        XCTAssertEqual(view.selectedRange(), NSRange(location: 0, length: 3), "输入法看到的选择范围")
        view.doCommand(by: #selector(NSResponder.moveDownAndModifySelection(_:)))
        XCTAssertEqual(view.selection?.to.line, 1)
        view.doCommand(by: #selector(NSResponder.moveUpAndModifySelection(_:)))
        view.doCommand(by: #selector(NSResponder.moveLeftAndModifySelection(_:)))
        XCTAssertEqual(view.selection?.to.column, 2)
        // 不按 Shift 移动：这一次只取消选择，光标在选择范围的末尾（→）或开头（←）（与原版 Command_RIGHT、Command_LEFT 相同）
        view.doCommand(by: #selector(NSResponder.moveRight(_:)))
        XCTAssertNil(view.selection)
        XCTAssertEqual(view.caret.column, 2)
        view.doCommand(by: #selector(NSResponder.moveRight(_:)))
        XCTAssertEqual(view.caret.column, 3)
        view.doCommand(by: #selector(NSResponder.moveLeftAndModifySelection(_:)))
        view.doCommand(by: #selector(NSResponder.moveLeftAndModifySelection(_:)))
        view.doCommand(by: #selector(NSResponder.moveLeft(_:)))
        XCTAssertNil(view.selection)
        XCTAssertEqual(view.caret.column, 1)
        // 文件末尾也一样能取消选择
        view.selectAll(nil)
        view.doCommand(by: #selector(NSResponder.moveRight(_:)))
        XCTAssertNil(view.selection)
        XCTAssertEqual(view.caret.line, document.endPosition.line)
        XCTAssertEqual(view.caret.column, document.endPosition.column)
    }

    /// 有选择时输入、删除：替换选择范围
    func testTypingReplacesSelection() {
        load("abcdef\n")
        view.setCaret(EditorPosition(line: 0, column: 1))
        view.doCommand(by: #selector(NSResponder.moveToEndOfLineAndModifySelection(_:)))
        XCTAssertEqual(view.selection?.to.column, 6)
        view.insertText("X", replacementRange: notFound)
        XCTAssertEqual(document.line(at: 0), "aX")
        XCTAssertNil(view.selection)

        view.doCommand(by: #selector(NSResponder.moveToBeginningOfLineAndModifySelection(_:)))
        view.doCommand(by: #selector(NSResponder.deleteBackward(_:)))
        XCTAssertEqual(document.line(at: 0), "")

        // 输入法开始输入时也先删掉选择范围
        view.insertText("hello", replacementRange: notFound)
        view.doCommand(by: #selector(NSResponder.moveToBeginningOfLineAndModifySelection(_:)))
        view.setMarkedText("か", selectedRange: NSRange(location: 1, length: 0), replacementRange: notFound)
        XCTAssertEqual(document.line(at: 0), "")
        view.unmarkText()
        XCTAssertEqual(document.line(at: 0), "か")
    }

    func testSelectAllAndCancel() {
        load("ab\ncd\n")
        view.selectAll(nil)
        XCTAssertEqual(view.selection?.from.line, 0)
        XCTAssertEqual(view.selection?.to.line, 2)
        let item = NSMenuItem(title: "", action: #selector(EditorTextView.selectAll(_:)), keyEquivalent: "a")
        XCTAssertTrue(view.validateMenuItem(item))
        view.cancelOperation(nil)
        XCTAssertNil(view.selection)
    }

    /// 鼠标：拖动选择、Shift+点击扩展、Option+拖动是矩形选择
    func testMouseSelection() {
        load("0123456789\nabcdefghij\nABCDEFGHIJ\n")
        let w = CGFloat(document.charWidth)
        let origin = view.caretRect
        func point(row: Int, column: Int) -> NSPoint {
            NSPoint(x: origin.minX + CGFloat(column) * w + 1, y: origin.midY + CGFloat(row) * view.lineHeight)
        }

        mouse(.leftMouseDown, at: point(row: 0, column: 2))
        mouse(.leftMouseDragged, at: point(row: 1, column: 4))
        mouse(.leftMouseUp, at: point(row: 1, column: 4))
        XCTAssertEqual(view.selection?.from.column, 2)
        XCTAssertEqual(view.selection?.to.line, 1)
        XCTAssertEqual(view.selection?.to.column, 4)

        mouse(.leftMouseDown, at: point(row: 2, column: 1), flags: .shift)
        XCTAssertEqual(view.selection?.from.column, 2, "起点不变")
        XCTAssertEqual(view.selection?.to.line, 2)

        mouse(.leftMouseDown, at: point(row: 0, column: 2), flags: .option)
        mouse(.leftMouseDragged, at: point(row: 2, column: 5), flags: .option)
        XCTAssertNil(view.selection)
        let box = view.boxSelection
        XCTAssertEqual(box?.top, 0)
        XCTAssertEqual(box?.bottom, 2)
        XCTAssertEqual(box?.left ?? -1, 2 * w, accuracy: 0.5)
        XCTAssertEqual(box?.right ?? -1, 5 * w, accuracy: 0.5)
        XCTAssertTrue(view.hasSelection)
        // 矩形选择的背景（第 2 行的第 3 字）
        let y = point(row: 1, column: 3)
        assertColor(pixel(at: NSPoint(x: y.x + w * 0.5 - 1, y: y.y - view.lineHeight / 2 + 1)), 0xC1CFE3)

        // 普通点击取消
        mouse(.leftMouseDown, at: point(row: 0, column: 0))
        XCTAssertFalse(view.hasSelection)
    }

    // MARK: - 键盘

    /// 按住字母键连续输入：关掉 macOS 的「按住弹出重音字符」（shin 在第 28 步发现的问题）
    func testPressAndHoldDisabled() {
        EditorTextView.registerInputDefaults()
        XCTAssertFalse(UserDefaults.standard.bool(forKey: "ApplePressAndHoldEnabled"))
    }

    // MARK: - 汉字的宽度（代わりのフォント）

    /// 放大率的计算：全角的字按字体的倍数（但不超出排版的宽度），剩下的左右平分；半角的字原样
    func testCellFitScale() {
        let fit = EditorTextView.cellFit(advance: 13, cell: 16, fontScale: 1.05)
        XCTAssertEqual(fit.scale, 1.05, accuracy: 0.001)
        XCTAssertEqual(fit.offset, (16 - 13 * 1.05) / 2, accuracy: 0.001)
        // 不超出排版的宽度
        XCTAssertEqual(EditorTextView.cellFit(advance: 13, cell: 16, fontScale: 1.3).scale, 1.23, accuracy: 0.001)
        // 字体比原版的比例大时缩小
        XCTAssertEqual(EditorTextView.cellFit(advance: 13, cell: 16, fontScale: 0.9).scale, 0.9, accuracy: 0.001)
        XCTAssertEqual(EditorTextView.cellFit(advance: 13, cell: 16, fontScale: 0.9).offset, (16 - 13 * 0.9) / 2, accuracy: 0.001)
        XCTAssertEqual(EditorTextView.cellFit(advance: 8, cell: 8, fontScale: 1.1).scale, 1)
        XCTAssertEqual(EditorTextView.cellFit(advance: 16, cell: 13, fontScale: 1.1).scale, 1)
        XCTAssertEqual(EditorTextView.cellFit(advance: 0, cell: 16, fontScale: 1.1).scale, 1)
    }

    /// 汉字的目标大小：用原版自己的数字（英文大写 9 px、全角一格 14 px）算回来正好是原版的汉字 11 px
    func testTargetKanjiInkMatchesOriginal() {
        XCTAssertEqual(EditorTextView.targetKanjiInk(capHeight: 9, fullWidthCell: 14), 11, accuracy: 0.001)
        // 没有汉字的字体（例如 emoji）不放大
        let emoji = CTFontCreateWithName("AppleColorEmoji" as CFString, 13, nil)
        XCTAssertEqual(EditorTextView.substituteScale(font: emoji, capHeight: 9.5, fullWidthCell: 16), 1)
        // 苹方、ヒラギノ：Menlo 13 点时倍数在 0.9～1.15 之间（第一版填满一格时约 1.23）
        for name in ["PingFangSC-Regular", "HiraginoSans-W3"] {
            let cjk = CTFontCreateWithName(name as CFString, 13, nil)
            guard (CTFontCopyPostScriptName(cjk) as String) == name else { continue }	// 没有这个字体的 Mac
            let scale = EditorTextView.substituteScale(font: cjk, capHeight: view.font.capHeight, fullWidthCell: 2 * view.charWidth)
            XCTAssertGreaterThan(scale, 0.9, name)
            XCTAssertLessThan(scale, 1.15, name)
        }
    }

    /// 汉字・假名的大小和原版的比例相近（shin 2026-12-01 指出汉字・假名显得大）：
    /// 原版ＭＳ ゴシック的汉字比英文大写高 1.22 倍、占全角一格的 79%。
    /// Menlo 的半角比ＭＳ ゴシック宽，两个比例取折中：高 1.15～1.38 倍、宽 68～86%。
    /// 汉字之间留一点空隙（原版也有），但不像夹着空格（2026-11-29「申哲」的问题）：一格的 35% 以内
    func testFullWidthGlyphsProportionLikeOriginal() {
        load("国国  H\nab\n")
        view.setCaret(EditorPosition(line: 1, column: 0))	// 第 1 行没有光标和アンダーライン
        let w = view.charWidth
        let top = Int(view.lineTop(0))
        let bottom = Int(view.lineTop(0) + view.lineHeight)
        let origin = view.textOriginX
        let ink = inkColumns(y0: top, y1: bottom, x0: Int(origin) + 1, x1: Int(origin + 7 * w))
        XCTAssertEqual(ink.count, 3, "「国」「国」「H」：\(ink)")
        guard ink.count == 3,
              let kanjiRows = inkRows(y0: top, y1: bottom, x0: ink[0].lowerBound, x1: ink[0].upperBound),
              let capRows = inkRows(y0: top, y1: bottom, x0: ink[2].lowerBound, x1: ink[2].upperBound) else {
            return XCTFail("墨迹找不到：\(ink)")
        }
        let heightRatio = CGFloat(kanjiRows.count) / CGFloat(capRows.count)
        XCTAssertGreaterThanOrEqual(heightRatio, 1.15, "汉字 \(kanjiRows) 大写 \(capRows)")
        XCTAssertLessThanOrEqual(heightRatio, 1.38, "汉字 \(kanjiRows) 大写 \(capRows)")
        let widthRatio = CGFloat(ink[0].count) / (2 * w)
        XCTAssertGreaterThanOrEqual(widthRatio, 0.68, "\(ink)")
        XCTAssertLessThanOrEqual(widthRatio, 0.86, "\(ink)")
        let gap = CGFloat(ink[1].lowerBound - ink[0].upperBound)
        XCTAssertGreaterThan(gap, 0, "\(ink)")
        XCTAssertLessThanOrEqual(gap, 2 * w * 0.35, "汉字之间的空白（点）：\(ink)")
        // 每个汉字在自己的两格的正中（排版不变：全角＝半角 2 格）
        for (i, range) in ink[0..<2].enumerated() {
            let center = CGFloat(range.lowerBound + range.upperBound) / 2
            XCTAssertEqual(Double(center), Double(origin + CGFloat(2 * i + 1) * w), accuracy: 1.5, "第 \(i) 个「国」：\(ink)")
        }
        // 字形不超出行（行高不变）
        XCTAssertGreaterThanOrEqual(kanjiRows.lowerBound, top)
        XCTAssertLessThan(kanjiRows.upperBound, bottom)
    }

    /// 假名和汉字用相同的倍数：假名不比汉字大
    func testKanaNotLargerThanKanji() {
        load("国ア\nab\n")
        view.setCaret(EditorPosition(line: 1, column: 0))
        let w = view.charWidth
        let top = Int(view.lineTop(0))
        let bottom = Int(view.lineTop(0) + view.lineHeight)
        let origin = view.textOriginX
        let ink = inkColumns(y0: top, y1: bottom, x0: Int(origin) + 1, x1: Int(origin + 4 * w))
        XCTAssertEqual(ink.count, 2, "\(ink)")
        guard ink.count == 2,
              let kanji = inkRows(y0: top, y1: bottom, x0: ink[0].lowerBound, x1: ink[0].upperBound),
              let kana = inkRows(y0: top, y1: bottom, x0: ink[1].lowerBound, x1: ink[1].upperBound) else { return }
        XCTAssertLessThanOrEqual(kana.count, kanji.count, "汉字 \(kanji) 假名 \(kana)")
        XCTAssertLessThanOrEqual(ink[1].count, ink[0].count + 1, "\(ink)")
    }

    /// 半角片假名：每个字在自己的一格里（不跑到下一格，也不和下一个字重叠），与上一行的 ASCII 对齐
    func testHalfWidthKatakanaOnGrid() {
        load("ｱ ｲ ｳ ｴ ｵ\nab\n")	// 隔一格放，墨迹不连在一起
        view.setCaret(EditorPosition(line: 1, column: 0))
        let w = CGFloat(document.charWidth)
        let top = view.lineTop(0)
        let origin = view.textOriginX
        let ink = inkColumns(y0: Int(top), y1: Int(top + view.lineHeight), x0: Int(origin) + 1, x1: Int(origin + 9 * w))
        XCTAssertEqual(ink.count, 5, "5 个半角片假名：\(ink)")
        guard ink.count == 5 else { return }
        for (i, range) in ink.enumerated() {
            let cell = CGFloat(2 * i)
            XCTAssertGreaterThanOrEqual(CGFloat(range.lowerBound), origin + cell * w - 1, "第 \(i) 个字在第 \(2 * i) 格：\(ink)")
            XCTAssertLessThanOrEqual(CGFloat(range.upperBound), origin + (cell + 1) * w + 1, "第 \(i) 个字在第 \(2 * i) 格：\(ink)")
        }
    }

    /// 半角的 ASCII（编辑字体自己的字形）不放大
    func testAsciiGlyphsUnchanged() {
        load("==\nab\n")
        view.setCaret(EditorPosition(line: 1, column: 0))
        let w = CGFloat(document.charWidth)
        let top = view.lineTop(0)
        let ink = inkColumns(y0: Int(top), y1: Int(top + view.lineHeight), x0: Int(view.textOriginX) + 1, x1: Int(view.textOriginX + 2 * w))
        XCTAssertEqual(ink.count, 2, "两个「=」：\(ink)")
        for range in ink { XCTAssertLessThan(CGFloat(range.count), w, "「=」在一格之内：\(ink)") }
    }

    // MARK: - 字体

    func testChangeFontRelayouts() throws {
        defer {
            EditorTextView.resetFont()
            NotificationCenter.default.post(name: EditorTextView.fontDidChangeNotification, object: nil)
        }
        load("abc\n")
        let before = document.charWidth
        let font = try XCTUnwrap(NSFont(name: "Menlo", size: 20))
        EditorTextView.setFont(font)
        XCTAssertEqual(EditorTextView.fontSize, 20)
        XCTAssertEqual(view.font.pointSize, 20)
        XCTAssertGreaterThan(document.charWidth, before)
        XCTAssertGreaterThan(view.lineHeight, 20)
    }

    // MARK: - 辅助

    private func mouse(_ type: NSEvent.EventType, at point: NSPoint, flags: NSEvent.ModifierFlags = []) {
        let location = view.convert(point, to: nil)
        guard let event = NSEvent.mouseEvent(with: type, location: location, modifierFlags: flags, timestamp: 0,
                                             windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                                             clickCount: 1, pressure: 1) else {
            XCTFail("事件")
            return
        }
        switch type {
        case .leftMouseDown: view.mouseDown(with: event)
        case .leftMouseDragged: view.mouseDragged(with: event)
        default: view.mouseUp(with: event)
        }
    }

    /// 颜色相同（颜色空间的换算可能差 1、2）
    private func assertColor(_ actual: UInt32, _ expected: UInt32, _ message: String = "",
                             file: StaticString = #filePath, line: UInt = #line) {
        for shift: UInt32 in [16, 8, 0] {
            let a = Int((actual >> shift) & 0xFF), e = Int((expected >> shift) & 0xFF)
            if abs(a - e) > 3 {
                XCTFail(String(format: "%06X != %06X %@", actual, expected, message), file: file, line: line)
                return
            }
        }
    }

    /// 指定范围里有墨迹的行（最上面到最下面）。没有时 nil
    private func inkRows(y0: Int, y1: Int, x0: Int, x1: Int) -> Range<Int>? {
        var first: Int?, last: Int?
        for y in y0..<y1 where !inkColumns(y0: y, y1: y + 1, x0: x0, x1: x1).isEmpty {
            if first == nil { first = y }
            last = y
        }
        guard let first, let last else { return nil }
        return first..<(last + 1)
    }

    /// 指定范围里有墨迹（比背景暗很多）的列，连起来的列为一段
    private func inkColumns(y0: Int, y1: Int, x0: Int, x1: Int) -> [Range<Int>] {
        let width = Int(view.bounds.width), height = Int(view.bounds.height)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            return []
        }
        view.displayIgnoringOpacity(view.bounds, in: NSGraphicsContext(cgContext: context, flipped: false))
        guard let data = context.data else { return [] }
        let bytes = data.assumingMemoryBound(to: UInt8.self)
        var result: [Range<Int>] = []
        var start: Int?
        for x in max(0, x0)..<min(width, x1) {
            var dark = false
            for y in max(0, y0)..<min(height, y1) {
                let offset = y * context.bytesPerRow + x * 4
                if Int(bytes[offset]) + Int(bytes[offset + 1]) + Int(bytes[offset + 2]) < 3 * 160 { dark = true; break }
            }
            if dark, start == nil { start = x }
            if !dark, let s = start { result.append(s..<x); start = nil }
        }
        if let s = start { result.append(s..<min(width, x1)) }
        return result
    }

    /// 视图上一点画出来的颜色（0xRRGGBB）。画到 sRGB 的位图上，不经过颜色空间的换算
    private func pixel(at point: NSPoint) -> UInt32 {
        let width = Int(view.bounds.width), height = Int(view.bounds.height)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            return 0xDEAD
        }
        view.displayIgnoringOpacity(view.bounds, in: NSGraphicsContext(cgContext: context, flipped: false))
        guard let data = context.data else { return 0xDEAD }
        // 位图的第 0 行是图的上端，与翻转的视图的 y 相同
        let x = min(max(0, Int(point.x)), width - 1), y = min(max(0, Int(point.y)), height - 1)
        let bytes = data.assumingMemoryBound(to: UInt8.self)
        let offset = y * context.bytesPerRow + x * 4
        return (UInt32(bytes[offset]) << 16) | (UInt32(bytes[offset + 1]) << 8) | UInt32(bytes[offset + 2])
    }
}
