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

    /// 全面重测第 2 次：空文档里光标在 [EOF] 的黑色背景上也看得见（原版的光标和画面 XOR）
    func testCaretOnEofMarkIsVisible() {
        let eof = view.color(.eof), textBack = view.color(.text).back
        XCTAssertNotEqual(eof.back, textBack, "默认的 [EOF] 有自己的背景色")
        XCTAssertTrue(view.isCaretOnEofMark, "空文档：光标在 [EOF] 上")
        // XOR の色（黒い光标 → 本文の背景色）は左隣の背景と同じで見えないので、[EOF] の文字色になる
        XCTAssertEqual(view.caretDrawColor, EditorTextView.eofCaretColor(
            caret: view.caretColor, textBack: textBack, rowBack: view.rowBackColor(0), eofBack: eof.back, eofText: eof.text, overwrite: false))
        // 既定の配色（黒い光标・本文の背景 0xFFFBF0・[EOF] は黒地に水色）：XOR は本文の背景と同じなので [EOF] の文字色
        XCTAssertEqual(EditorTextView.eofCaretColor(caret: 0x000000, textBack: 0xFFFBF0, rowBack: 0xFFFBF0, eofBack: 0x000000, eofText: 0x00FFFF, overwrite: false), 0x00FFFF)
        // XOR の色が行の背景と見分けられるときは XOR のまま（IME の赤い光标）
        XCTAssertEqual(EditorTextView.eofCaretColor(caret: 0xFF0000, textBack: 0xFFFBF0, rowBack: 0xFFFBF0, eofBack: 0x000000, eofText: 0x00FFFF, overwrite: false), 0x00FBF0)
        // 上書きモードは XOR のまま
        XCTAssertEqual(EditorTextView.eofCaretColor(caret: 0x000000, textBack: 0xFFFBF0, rowBack: 0xFFFBF0, eofBack: 0x000000, eofText: 0x00FFFF, overwrite: true), 0xFFFBF0)
        // [EOF] の文字色も行の背景に近い配色：行の背景を反転した色
        XCTAssertEqual(EditorTextView.eofCaretColor(caret: 0x000000, textBack: 0xFFFBF0, rowBack: 0xFFFBF0, eofBack: 0x000000, eofText: 0xFFFFFF, overwrite: false), 0x00040F)
        XCTAssertNotEqual(view.caretDrawColor, eof.back, "和 [EOF] 的背景色不同")
        XCTAssertFalse(EditorTextView.colorsAreClose(view.caretDrawColor, textBack), "和左边的本文背景也分得清")
        XCTAssertFalse(EditorTextView.colorsAreClose(view.caretDrawColor, eof.back))
        XCTAssertTrue(EditorTextView.colorsAreClose(0xFFFBF0, 0xFFFBF1))
        XCTAssertFalse(EditorTextView.colorsAreClose(0x00FFFF, 0x000000))
        // 本文的背景色上是光标色本身
        XCTAssertEqual(EditorTextView.xorCaretColor(caret: 0x000000, textBack: 0xFFFBF0, under: 0xFFFBF0), 0x000000)
        XCTAssertEqual(EditorTextView.xorCaretColor(caret: 0x000000, textBack: 0xFFFBF0, under: 0x000000), 0xFFFBF0)
        load("abc\ndef")
        XCTAssertFalse(view.isCaretOnEofMark, "第 1 行的开头不在 [EOF] 上")
        XCTAssertEqual(view.caretDrawColor, view.caretColor)
        view.setCaret(EditorPosition(line: 1, column: 3))
        XCTAssertTrue(view.isCaretOnEofMark, "最后一行的末尾")
        // 行末より右に置いたキャレット：記号より右は本文の背景なので光标色のまま
        let endX = Int(view.caretRect.minX - view.textOriginX)
        view.setCaretLayout(EditorLayoutPosition(line: 1, x: endX + Int(view.charWidth) * 20))
        XCTAssertNotNil(view.caretLayoutOverride)
        // 全面重测第 3 次：ステータスバーの桁は行末（4 桁）ではなく、キャレットのあるレイアウト位置
        XCTAssertEqual(view.caretLayoutPositionForStatus.x, endX + Int(view.charWidth) * 20)
        let rowCol = view.statusBarTexts(encoding: view.document.encoding, bom: false)[.rowCol] ?? ""
        let numbers = rowCol.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
        let column = numbers.last ?? -1
        XCTAssertGreaterThan(column, 4, "行末より右の桁：\(rowCol)")
        XCTAssertFalse(view.isCaretOnEofMark, "[EOF] より右")
        XCTAssertEqual(view.caretDrawColor, view.caretColor)
        view.setCaret(EditorPosition(line: 0, column: 3))
        XCTAssertFalse(view.isCaretOnEofMark, "有换行的行末不是")
    }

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
        XCTAssertEqual(view.caretColor, view.isInputMethodOn && view.color(.caretIme).display ? 0xFF0000 : 0x000000, "光标颜色跟着输入法的状态")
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

        // 第 65 步：输入法开始输入时不删掉选择范围（原版），确定时替换
        view.insertText("hello", replacementRange: notFound)
        view.doCommand(by: #selector(NSResponder.moveToBeginningOfLineAndModifySelection(_:)))
        view.setMarkedText("か", selectedRange: NSRange(location: 1, length: 0), replacementRange: notFound)
        XCTAssertEqual(document.line(at: 0), "hello")
        XCTAssertNotNil(view.selection, "输入中选择范围留着")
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

        view.clearSelection()	// 選択範囲の中から始めると、⌥ を押していても文字のドラッグになる（原版と同じ）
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

    /// 代わりのフォントの位置：全角的字放在两格的正中，半角的字原样
    func testCellOffset() {
        XCTAssertEqual(EditorTextView.cellOffset(advance: 13, cell: 16), 1.5, accuracy: 0.001)
        XCTAssertEqual(EditorTextView.cellOffset(advance: 8, cell: 8), 0)
        XCTAssertEqual(EditorTextView.cellOffset(advance: 16, cell: 13), 0)
        XCTAssertEqual(EditorTextView.cellOffset(advance: 0, cell: 16), 0)
    }

    /// 汉字・假名用 Mac 的字体照原来的大小画（shin 2026-12-01：用 Mac 的字体就好；放大到填满一格时显得大）：
    /// 「国」的墨迹不超过字号（Menlo 13 点时 13 点以内。放大版约 14 点），比英文大写高不到 1.35 倍（放大版约 1.45 倍）。
    /// 放在两格的正中，汉字之间的空白在一格的 35% 以内（2026-11-29「申哲」像夹着空格时，空白全在右边）
    func testFullWidthGlyphsNaturalSizeCentered() {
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
        XCTAssertGreaterThanOrEqual(heightRatio, 1.0, "汉字 \(kanjiRows) 大写 \(capRows)")
        XCTAssertLessThan(heightRatio, 1.35, "汉字 \(kanjiRows) 大写 \(capRows)")
        XCTAssertLessThanOrEqual(CGFloat(kanjiRows.count), view.font.pointSize + 1, "汉字的墨迹 \(kanjiRows)")
        XCTAssertLessThanOrEqual(CGFloat(ink[0].count), view.font.pointSize + 1, "汉字的墨迹 \(ink)")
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

    /// 假名也照原来的大小：不比汉字大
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
        load("!!\nab\n")	// 「=」在有的字体里占满一格、两个连在一起，所以用「!」
        view.setCaret(EditorPosition(line: 1, column: 0))
        let w = CGFloat(document.charWidth)
        let top = view.lineTop(0)
        let ink = inkColumns(y0: Int(top), y1: Int(top + view.lineHeight), x0: Int(view.textOriginX) + 1, x1: Int(view.textOriginX + 2 * w))
        XCTAssertEqual(ink.count, 2, "两个「!」：\(ink)")
        for range in ink { XCTAssertLessThan(CGFloat(range.count), w, "「!」在一格之内：\(ink)") }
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
