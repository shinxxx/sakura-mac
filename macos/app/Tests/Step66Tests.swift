// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge
import XCTest

/// 第 66 步：第 64 步の差異表の「要修的问题」1〜13。
/// - 1 ルーラー（原版 CRuler）：目盛り・数字・キャレットの桁の位置と、描いた画素
/// - 2 マクロの桁はレイアウトの内部単位、3 ChangeTabWidth、4 E_FAIL の e.message
/// - 5〜13 カーソル・スクロール：キャレットのスクロール（原版 CCaret::MoveCursor）、行末より右・文字の途中のキャレット
/// マクロ A（WindowsCompare64A）の全部の値が Windows 版と同じことは CI の compare64-check（check_fixed.py）で確かめる
final class Step66Tests: XCTestCase {
    private var documents: [SakuraDocument] = []
    private var errors: [String] = []
    private var savedShowError: ((String, String) -> Void)!

    override func setUpWithError() throws {
        _ = TestCore.home
        _ = NSApplication.shared
        errors = []
        savedShowError = MacroHost.showError
        MacroHost.showError = { [unowned self] _, message in errors.append(message) }
    }

    override func tearDown() {
        MacroHost.showError = savedShowError
        for document in documents { document.close() }
        documents = []
    }

    private func makeView(_ text: String = "") throws -> EditorTextView {
        let document = SakuraDocument()
        NSDocumentController.shared.addDocument(document)
        document.makeWindowControllers()
        documents.append(document)
        document.showWindows()
        let view = try XCTUnwrap(document.editorWindowController?.textView)
        view.window?.makeFirstResponder(view)
        if !text.isEmpty {
            XCTAssertEqual(view.document.insert(text, at: EditorPosition(line: 0, column: 0)), .success)
            view.textChanged()
            view.setCaret(EditorPosition(line: 0, column: 0))
        }
        return view
    }

    private func runJS(_ view: EditorTextView, _ source: String) {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent("step66-\(UUID().uuidString).js").path
        _ = JSMacroRunner(view: view, source: source, path: path).run()
    }

    // MARK: - 1 ルーラー

    func testRulerIsAbovePaneText() throws {
        let view = try makeView("0123456789012345678901234567890\nabc")
        let scrollView = try XCTUnwrap(view.enclosingScrollView as? EditorPaneScrollView)
        let ruler = try XCTUnwrap(scrollView.rulerView)
        XCTAssertTrue(view.color(.ruler).display, "既定ではカラー「ルーラー」を表示する")
        XCTAssertTrue(scrollView.isRulerVisible)
        XCTAssertFalse(ruler.isHidden)
        XCTAssertEqual(scrollView.rulerThickness, EditorRulerView.rulerHeight + EditorRulerView.bottomSpace)
        XCTAssertEqual(EditorRulerView.rulerHeight, 13, "原版の既定の高さ")
        // 本文はルーラーの下
        scrollView.tile()
        scrollView.layoutSubtreeIfNeeded()
        // 窓の座標（下から上）：ルーラーの下端が本文の上端より上
        let rulerFrame = ruler.convert(ruler.bounds, to: nil)
        let clipFrame = scrollView.contentView.convert(scrollView.contentView.bounds, to: nil)
        XCTAssertGreaterThanOrEqual(rulerFrame.minY, clipFrame.maxY - 0.5, "ルーラー \(rulerFrame)、本文 \(clipFrame)")
        XCTAssertEqual(rulerFrame.height, scrollView.rulerThickness, accuracy: 0.5)
        XCTAssertEqual(rulerFrame.maxY, scrollView.convert(scrollView.bounds, to: nil).maxY, accuracy: 0.5, "ペインの一番上")
        XCTAssertLessThanOrEqual(scrollView.contentSize.height, scrollView.contentView.frame.height + 0.5, "本文の高さはルーラーの分を除く")
    }

    func testRulerTicksAndCaret() throws {
        let view = try makeView("0123456789012345678901234567890\nabc")
        let ruler = try XCTUnwrap(view.rulerView)
        view.setCaret(EditorPosition(line: 0, column: 3))
        let layout = try XCTUnwrap(ruler.makeLayout())
        let unit = view.charWidth
        let left = ruler.convert(NSPoint(x: view.textOriginX, y: 0), from: view).x
        let y = EditorRulerView.rulerHeight - 2
        // 目盛り：0 桁目から 1 桁ごと。10 桁ごとは上まで、5 桁ごとは中、ほかは小（原版 DrawRulerBg）
        let first = try XCTUnwrap(layout.ticks.first)
        XCTAssertEqual(first.column, 0)
        XCTAssertEqual(first.x, left, accuracy: 0.01)
        for tick in layout.ticks.prefix(21) {
            XCTAssertEqual(tick.x, left + CGFloat(tick.column) * unit, accuracy: 0.01)
            let expected: CGFloat = tick.column % 10 == 0 ? 0 : tick.column % 5 == 0 ? y - 6 : y - 3
            XCTAssertEqual(tick.top, expected, "\(tick.column) 桁")
        }
        // 数字は 10 桁ごとに 桁 ÷ 10（目盛りの 2 右）
        XCTAssertEqual(layout.numbers.prefix(3).map { $0.text }, ["0", "1", "2"])
        XCTAssertEqual(try XCTUnwrap(layout.numbers.dropFirst().first).x, left + 10 * unit + 2, accuracy: 0.01)
        // 境界の線は ルーラー高さ − 1
        XCTAssertEqual(layout.baseline.y, EditorRulerView.rulerHeight - 1)
        XCTAssertEqual(layout.baseline.from, left, accuracy: 0.01)
        // キャレットの桁（原版 _DrawRulerCaret：左 + 1、幅 1 桁 − 1、高さ ルーラー高さ − 1）
        let caret = try XCTUnwrap(layout.caret)
        XCTAssertEqual(caret.minX, left + 3 * unit + 1, accuracy: 0.01)
        XCTAssertEqual(caret.width, unit - 1, accuracy: 0.01)
        XCTAssertEqual(caret.height, EditorRulerView.rulerHeight - 1)
        // キャレットが動けば付いていく。行末より右（第 66 步の caretLayoutOverride）も
        view.setCaretLayout(EditorLayoutPosition(line: 1, x: Int(unit) * 7))
        XCTAssertEqual(try XCTUnwrap(ruler.makeLayout()?.caret).minX, left + 7 * unit + 1, accuracy: 0.01)
        // 折り返し桁にも大きい目盛り
        XCTAssertTrue(view.document.setWrap(.settingWidth, columns: 25))
        view.contentDidChange()
        let wrapped = try XCTUnwrap(ruler.makeLayout())
        XCTAssertEqual(wrapped.ticks.last?.column, 25)
        XCTAssertEqual(wrapped.ticks.last?.top, 0)
        XCTAssertEqual(wrapped.baseline.to, min(left + 25 * unit + 1, ruler.bounds.maxX), accuracy: 0.01)
    }

    /// 描いた画素：背景はカラー「ルーラー」の背景色、10 桁の目盛りは文字色、キャレットの桁は反転
    func testRulerPixels() throws {
        let view = try makeView("0123456789012345678901234567890")
        view.setCaret(EditorPosition(line: 0, column: 3))
        let ruler = try XCTUnwrap(view.rulerView)
        ruler.layoutSubtreeIfNeeded()
        let rep = try XCTUnwrap(ruler.bitmapImageRepForCachingDisplay(in: ruler.bounds))
        ruler.cacheDisplay(in: ruler.bounds, to: rep)
        let scale = CGFloat(rep.pixelsWide) / ruler.bounds.width
        func pixel(_ x: CGFloat, _ y: CGFloat) -> NSColor {
            let c = rep.colorAt(x: Int((x - ruler.bounds.minX) * scale), y: Int((y - ruler.bounds.minY) * scale)) ?? .clear
            return c.usingColorSpace(.sRGB) ?? c
        }
        func rgb(_ value: UInt32) -> NSColor { EditorTextView.nsColor(value) }
        func near(_ a: NSColor, _ b: NSColor, _ message: String) {
            let ok = abs(a.redComponent - b.redComponent) < 0.08 && abs(a.greenComponent - b.greenComponent) < 0.08
                && abs(a.blueComponent - b.blueComponent) < 0.08
            XCTAssertTrue(ok, "\(message)：\(a) ≠ \(b)")
        }
        let layout = try XCTUnwrap(ruler.makeLayout())
        let colors = view.color(.ruler)
        let unit = view.charWidth
        let left = layout.baseline.from
        // 10 桁目の目盛り（上の方）は文字色、1 桁目の目盛りの上の方は背景色
        near(pixel(left + 10 * unit + 0.5, 1.5), rgb(colors.text), "10 桁の目盛り")
        near(pixel(left + 11 * unit + 0.5, 1.5), rgb(colors.back), "11 桁の上は背景")
        near(pixel(left + 11 * unit + 0.5, layout.baseline.y - 1.5), rgb(colors.text), "11 桁の小さい目盛り")
        near(pixel(left + 12 * unit + 3, layout.baseline.y - 1.5), rgb(colors.back), "目盛りの間")
        // キャレットの桁（3 桁目の中）は背景色の反転
        let inverted = 0xFFFFFF ^ colors.back
        near(pixel(left + 3 * unit + unit / 2, 2.5), rgb(inverted), "キャレットの桁")
        // 境界の線
        near(pixel(left + 15 * unit + 3, layout.baseline.y + 0.5), rgb(colors.text), "境界の線")
    }

    /// カラー「ルーラー」を表示しないとルーラーもない。ミニマップにはない
    func testRulerFollowsColorSetting() throws {
        let view = try makeView("abc")
        let scrollView = try XCTUnwrap(view.enclosingScrollView as? EditorPaneScrollView)
        XCTAssertTrue(scrollView.isRulerVisible)
        var hidden = view.color(.ruler)
        hidden.display = false
        view.colors[EditorColorIndex.ruler.rawValue] = hidden
        view.updateRuler()
        XCTAssertFalse(scrollView.isRulerVisible)
        XCTAssertTrue(scrollView.rulerView?.isHidden ?? false)
        view.reloadColors()
        view.updateRuler()
        XCTAssertTrue(scrollView.isRulerVisible)
    }

    // MARK: - 5〜13 スクロール（原版 CCaret::MoveCursor）

    func testCaretScrollTop() {
        // 27 行：余白 1 行。下へは 画面の行数 − 余白 − 2 = 24 行目まで、上へは 1 行目まで
        XCTAssertEqual(EditorTextView.caretScrollTop(caretRow: 30, top: 0, viewRows: 27, lineCount: 300), 6)
        XCTAssertEqual(EditorTextView.caretScrollTop(caretRow: 23, top: 0, viewRows: 27, lineCount: 300), 0, "まだ見えている")
        XCTAssertEqual(EditorTextView.caretScrollTop(caretRow: 24, top: 0, viewRows: 27, lineCount: 300), 0, "24 行目まで")
        XCTAssertEqual(EditorTextView.caretScrollTop(caretRow: 25, top: 0, viewRows: 27, lineCount: 300), 1, "25 行目で 1 つずれる")
        XCTAssertEqual(EditorTextView.caretScrollTop(caretRow: 5, top: 10, viewRows: 27, lineCount: 300), 4, "上へ：1 行の余白")
        XCTAssertEqual(EditorTextView.caretScrollTop(caretRow: 0, top: 5, viewRows: 27, lineCount: 300), 0)
        // 文書の終わりの近くはスクロールしない
        XCTAssertEqual(EditorTextView.caretScrollTop(caretRow: 299, top: 280, viewRows: 27, lineCount: 300), 280)
        // ISearch・アウトライン解析は余白 27 / 6 = 4 行
        XCTAssertEqual(EditorTextView.caretScrollTop(caretRow: 100, top: 0, viewRows: 27, lineCount: 300, marginRate: 20 / 3), 100 - 21)
        XCTAssertEqual(EditorTextView.caretScrollTop(caretRow: 50, top: 60, viewRows: 27, lineCount: 300, marginRate: 20 / 3), 46)
    }

    /// 行末より右・文字の途中のキャレット（原版のレイアウト位置）：論理位置は行末、表示はその桁
    func testCaretBeyondLineEnd() throws {
        let view = try makeView("abc\nあいう\n")
        let unit = Int(view.charWidth)
        view.setCaretLayout(EditorLayoutPosition(line: 0, x: unit * 10))
        XCTAssertEqual([view.caret.line, view.caret.column], [0, 3], "論理位置は行末")
        XCTAssertEqual(view.caretLayout.x, unit * 10)
        XCTAssertEqual(view.caretRect.minX, view.textOriginX + CGFloat(unit * 10), accuracy: 0.01)
        // 全角の途中（1 桁目）
        view.setCaretLayout(EditorLayoutPosition(line: 1, x: unit))
        XCTAssertEqual(view.caretLayout.x, unit)
        XCTAssertEqual([view.caret.line, view.caret.column], [1, 0])
        // 普通に動かすと元に戻る
        view.setCaret(EditorPosition(line: 0, column: 1))
        XCTAssertNil(view.caretLayoutOverride)
        XCTAssertEqual(view.caretLayout.x, unit)
    }

    // MARK: - 2〜4 マクロ

    /// ChangeTabWidth は前の幅を返す。E_FAIL の e.message は空
    func testMacroUnitsTabWidthAndFailure() throws {
        let view = try makeView("a\tb\n")
        runJS(view, """
            var w1 = Editor.ChangeTabWidth(8);
            var w2 = Editor.ChangeTabWidth(0);
            var m = "?";
            try { Editor.ChangeTabWidth(); } catch (e) { m = "[" + e.message + "]" + e.number; }
            Editor.GoFileEnd(0);
            Editor.InsText(w1 + "," + w2 + "," + m);
            """)
        XCTAssertTrue(errors.isEmpty, "\(errors)")
        XCTAssertTrue(view.document.text.hasSuffix("4,8,[]-2147467259"), view.document.text)
        XCTAssertEqual(view.document.tabWidth, 8)
        // 捕まえない E_FAIL は「エラーを特定できません」
        runJS(view, "Editor.ChangeTabWidth();")
        XCTAssertEqual(errors.count, 1)
        XCTAssertTrue(errors.first?.contains("エラーを特定できません") ?? false, "\(errors)")
    }
}
