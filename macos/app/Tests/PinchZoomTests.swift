// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge
import XCTest

/// トラックパッドのピンチで拡大・縮小（PinchZoom.swift。1.0.2）の測試。
///
/// 倍率の決まり（100〜500 %・100 % のときの遊び・縮小の速さ・105 % 以下で 100 %）は PinchZoom だけで、
/// 画面の動き（指の下が動かない・行番号とルーラーが揃う・状態欄・折り返し・分割・入力）は本物の EditorWindowController で確かめる。
/// 画面での見え方は界面テスト testPinchZoom の截图、流暢さは run-perf.sh の pinch
final class PinchZoomTests: XCTestCase {
    private static let settingKeys = ["bSplitterWndVScroll", "bSplitterWndHScroll", "bDispMiniMap", "bDispSTATUSBAR"]
    private var savedSettings: [String: String] = [:]
    private var controllers: [EditorWindowController] = []
    private var savedHaptic: () -> Void = {}
    private var haptics = 0

    override func setUpWithError() throws {
        _ = TestCore.home
        _ = NSApplication.shared
        for key in Self.settingKeys {
            savedSettings[key] = EditorCore.commonSetting(section: "Common", key: key) ?? ""
        }
        for (key, value) in ["bSplitterWndVScroll": "1", "bSplitterWndHScroll": "1", "bDispMiniMap": "0", "bDispSTATUSBAR": "1"] {
            _ = EditorCore.setCommonSetting(value, section: "Common", key: key)
        }
        haptics = 0
        savedHaptic = EditorWindowController.pinchHaptic
        EditorWindowController.pinchHaptic = { [weak self] in self?.haptics += 1 }
    }

    override func tearDown() {
        EditorWindowController.pinchHaptic = savedHaptic
        for controller in controllers { controller.window?.orderOut(nil) }
        controllers = []
        for (key, value) in savedSettings { _ = EditorCore.setCommonSetting(value, section: "Common", key: key) }
    }

    private func makeController(lines: Int = 300, text: ((Int) -> String)? = nil) throws -> EditorWindowController {
        let document = try XCTUnwrap(EditorDocument())
        let content = (1...lines).map { text?($0) ?? "line \($0) \(String(repeating: "abcdefghi ", count: 12))" }.joined(separator: "\n")
        XCTAssertEqual(document.insert(content, at: EditorPosition(line: 0, column: 0)), .success)
        let controller = EditorWindowController(document: document)
        controllers.append(controller)
        controller.window?.setFrame(NSRect(x: 100, y: 100, width: 800, height: 600), display: false)
        controller.window?.contentView?.layoutSubtreeIfNeeded()
        controller.textView.wrapNone(nil)
        controller.textView.setCaret(EditorPosition(line: 0, column: 0))
        return controller
    }

    /// 本物のピンチの NSEvent（XCTest には作る方法がないので CGEvent の種類 29 から）。location は窓口の座標
    private func magnifyEvent(_ amount: CGFloat, _ phase: NSEvent.Phase, at location: NSPoint) throws -> NSEvent {
        let cg = try XCTUnwrap(CGEvent(source: nil))
        cg.type = try XCTUnwrap(CGEventType(rawValue: 29))
        cg.setIntegerValueField(try XCTUnwrap(CGEventField(rawValue: 110)), value: 8)
        cg.setDoubleValueField(try XCTUnwrap(CGEventField(rawValue: 113)), value: Double(amount))
        let phases: [(NSEvent.Phase, Int64)] = [(.began, 1), (.changed, 2), (.ended, 4), (.cancelled, 8)]
        cg.setIntegerValueField(try XCTUnwrap(CGEventField(rawValue: 132)), value: try XCTUnwrap(phases.first { $0.0 == phase }).1)
        let event = try XCTUnwrap(NSEvent(cgEvent: cg))
        XCTAssertEqual(event.type, .magnify)
        return event
    }

    /// 倍率が zoom になるまでつまむ・広げる（指は離さない）
    private func pinch(_ controller: EditorWindowController, to zoom: CGFloat, at location: NSPoint, in pane: EditorTextView? = nil) {
        let view = pane ?? controller.textView
        controller.pinch(in: view, by: 0, phase: .began, at: location)
        for _ in 0..<1000 where abs(controller.pinchZoom.zoom - zoom) > 0.0001 {
            let current = controller.pinchZoom.zoom
            var amount = zoom / current - 1
            if amount < 0 { amount /= PinchZoom.shrinkBoost }
            // 100 % からは遊びの分も広げる
            if current == 1 { amount = zoom * PinchZoom.startThreshold - 1 }
            if zoom == 1 { amount = -0.05 }
            controller.pinch(in: view, by: min(0.05, max(-0.05, amount)), phase: .changed, at: location)
        }
    }

    private func release(_ controller: EditorWindowController, at location: NSPoint, in pane: EditorTextView? = nil) {
        controller.pinch(in: pane ?? controller.textView, by: 0, phase: .ended, at: location)
    }

    private func middle(_ view: EditorTextView) -> NSPoint {
        let rect = view.convert(view.visibleRect, to: nil)
        return NSPoint(x: rect.minX + rect.width * 0.4, y: rect.midY)
    }

    // MARK: - 倍率の決まり

    func testRangeAndSpeed() {
        var zoom = PinchZoom()
        zoom.begin()
        // 100 % より小さくならない
        XCTAssertEqual(zoom.change(by: -0.5), .none)
        XCTAssertEqual(zoom.zoom, 1)
        // 指の間隔が 10 % 広がるまでは変わらない
        XCTAssertEqual(zoom.change(by: 0.05), .none)
        XCTAssertEqual(zoom.change(by: 0.04), .none)
        XCTAssertEqual(zoom.zoom, 1)
        // 越えたら 100 % から続ける（跳ばない）
        XCTAssertEqual(zoom.change(by: 0.02), .zoomed)
        XCTAssertEqual(zoom.zoom, 1.05 * 1.04 * 1.02 / 1.1, accuracy: 1e-9)
        // 拡大した後は小さな動きにもすぐ反応する
        var before = zoom.zoom
        XCTAssertEqual(zoom.change(by: 0.001), .zoomed)
        XCTAssertEqual(zoom.zoom, before * 1.001, accuracy: 1e-9)
        // 500 % まで
        for _ in 0..<100 { _ = zoom.change(by: 0.05) }
        XCTAssertEqual(zoom.zoom, 5)
        XCTAssertEqual(zoom.change(by: 0.05), .none)
        // 縮小は 1.6 倍の速さ
        before = zoom.zoom
        XCTAssertEqual(zoom.change(by: -0.01), .zoomed)
        XCTAssertEqual(zoom.zoom, before * 0.984, accuracy: 1e-9)
        // 100 % に着いたことは一度だけ知らせる
        var reached = 0
        for _ in 0..<200 where zoom.change(by: -0.05) == .reachedMinimum { reached += 1 }
        XCTAssertEqual(zoom.zoom, 1)
        XCTAssertEqual(reached, 1)
        XCTAssertEqual(zoom.end(), .none)
        // 数でない量は無視する
        XCTAssertEqual(zoom.change(by: .nan), .none)
        XCTAssertEqual(zoom.change(by: .infinity), .none)
        XCTAssertEqual(zoom.zoom, 1)
    }

    /// スクロール中の小さな揺れ（広がったり縮んだり）では拡大しない。離すと揺れはたまらない
    func testSmallJitterDoesNotZoom() {
        var zoom = PinchZoom()
        for _ in 0..<50 {
            zoom.begin()
            for amount in [0.03, -0.02, 0.03, -0.03, 0.02, 0.03] as [CGFloat] { XCTAssertEqual(zoom.change(by: amount), .none) }
            XCTAssertEqual(zoom.end(), .none)
        }
        XCTAssertEqual(zoom.zoom, 1)
    }

    /// 離したときに 105 % 以下なら 100 %、それより大きければそのまま
    func testSnapsBackOnRelease() {
        var zoom = PinchZoom()
        zoom.begin()
        _ = zoom.change(by: 0.1 + 1e-9)
        _ = zoom.change(by: 0.04)
        XCTAssertGreaterThan(zoom.zoom, 1)
        XCTAssertEqual(zoom.end(), .reachedMinimum)
        XCTAssertEqual(zoom.zoom, 1)
        zoom.begin()
        _ = zoom.change(by: 0.1 + 1e-9)
        _ = zoom.change(by: 0.07)
        let kept = zoom.zoom
        XCTAssertGreaterThan(kept, 1.05)
        XCTAssertEqual(zoom.end(), .none)
        XCTAssertEqual(zoom.zoom, kept)
    }

    /// 指の間隔を 2 倍に広げると約 2 倍。300 %・500 % からは、普通のつまみ（間隔を 4 割まで縮める）2 回以内で 100 %
    func testFingerDistance() {
        /// 間隔が ratio 倍になるピンチを 60 個の事件で
        func gesture(_ zoom: inout PinchZoom, ratio: Double) {
            zoom.begin()
            let step = CGFloat(pow(ratio, 1.0 / 60) - 1)
            for _ in 0..<60 { _ = zoom.change(by: step) }
            _ = zoom.end()
        }
        var zoom = PinchZoom()
        gesture(&zoom, ratio: 2.2)	// 100 % からは 10 % の遊びがある
        XCTAssertEqual(zoom.zoom, 2, accuracy: 0.02)
        gesture(&zoom, ratio: 2)
        XCTAssertEqual(zoom.zoom, 4, accuracy: 0.05)
        for start in [3.0, 5.0] {
            var zoom = PinchZoom()
            gesture(&zoom, ratio: start * 1.1 + 0.01)
            XCTAssertEqual(zoom.zoom, CGFloat(start), accuracy: 0.02)
            var count = 0
            while zoom.isZoomed && count < 10 {
                gesture(&zoom, ratio: 0.4)
                count += 1
            }
            print("\(Int(start * 100)) % から 100 % まで：つまむ \(count) 回")
            XCTAssertLessThanOrEqual(count, 2)
        }
    }

    // MARK: - 画面

    /// 本物の事件が編集画面からスクロールビューに届いて拡大する。文書・フォント・設定は変わらない
    func testMagnifyEventZoomsOnlyThisWindow() throws {
        let controller = try makeController(), other = try makeController()
        let view = controller.textView
        let status = try XCTUnwrap(controller.statusBar)
        controller.updateWindowBars()
        other.updateWindowBars()
        let normal = status.text(.zoom).trimmingCharacters(in: .whitespaces)
        XCTAssertEqual(normal, "100 %")
        let font = EditorTextView.displayFontSize, text = view.document.text, lineHeight = view.lineHeight
        let toolbar = controller.toolbarView?.frame, tabs = controller.tabBarView?.frame, bar = status.frame

        view.magnify(with: try magnifyEvent(0, .began, at: .zero))
        for _ in 0..<30 { view.magnify(with: try magnifyEvent(0.03, .changed, at: .zero)) }
        let zoom = controller.pinchZoom.zoom
        XCTAssertEqual(zoom, CGFloat(pow(1.03, 30) / 1.1), accuracy: 0.001)
        XCTAssertEqual(status.text(.zoom), StatusBarText.zoom(Double(zoom)), "指を動かしている間も右下の倍率が変わる")
        view.magnify(with: try magnifyEvent(0, .ended, at: .zero))
        XCTAssertNil(controller.pinchSession)

        XCTAssertEqual(view.paneZoom, zoom)
        XCTAssertEqual(status.text(.zoom), StatusBarText.zoom(Double(zoom)))
        XCTAssertEqual(view.convert(NSRect(x: 0, y: 0, width: 10, height: 10), to: nil).width, 10 * zoom, accuracy: 0.01, "本文が大きくなる")
        // ほかの窓口・この窓口のほかの部分・文書は変わらない
        other.updateWindowBars()
        XCTAssertEqual(other.textView.paneZoom, 1)
        XCTAssertEqual(other.statusBar?.text(.zoom).trimmingCharacters(in: .whitespaces), "100 %")
        XCTAssertEqual(controller.toolbarView?.frame, toolbar)
        XCTAssertEqual(controller.tabBarView?.frame, tabs)
        XCTAssertEqual(status.frame, bar)
        XCTAssertEqual(EditorTextView.displayFontSize, font)
        XCTAssertEqual(EditorTextView.fontZoom, 1)
        XCTAssertEqual(view.lineHeight, lineHeight)
        XCTAssertEqual(view.document.text, text)
    }

    /// 指の下の文字は、拡大・縮小の間も離した後も動かない（1 点の丸めまで）
    func testStaysUnderFingers() throws {
        let controller = try makeController()
        let view = controller.textView
        view.scroll(NSPoint(x: 0, y: view.lineTop(120)))
        let location = middle(view)
        let anchor = view.convert(location, from: nil)
        for zoom in [1.3, 2, 3.7, 5, 2.4, 1.2] as [CGFloat] {
            pinch(controller, to: zoom, at: location)
            XCTAssertEqual(controller.pinchZoom.zoom, zoom, accuracy: 0.001)
            var now = view.convert(anchor, to: nil)
            XCTAssertEqual(now.x, location.x, accuracy: 1.5, "\(zoom) 倍の途中")
            XCTAssertEqual(now.y, location.y, accuracy: 1.5, "\(zoom) 倍の途中")
            release(controller, at: location)
            now = view.convert(anchor, to: nil)
            XCTAssertEqual(now.x, location.x, accuracy: 1.5, "\(zoom) 倍で離した後")
            XCTAssertEqual(now.y, location.y, accuracy: 1.5, "\(zoom) 倍で離した後")
        }
    }

    /// 100 % に戻すと、大きさも場所も全部元に戻る
    func testBackToOriginal() throws {
        let controller = try makeController()
        let view = controller.textView
        let scrollView = try XCTUnwrap(view.enclosingScrollView as? EditorPaneScrollView)
        let ruler = try XCTUnwrap(scrollView.rulerView)
        let before = [scrollView.contentView.frame, scrollView.contentView.bounds, view.frame, ruler.frame, ruler.bounds]
        let rows = view.viewRowCount
        let location = middle(view)
        pinch(controller, to: 3, at: location)
        release(controller, at: location)
        XCTAssertEqual(haptics, 0)
        XCTAssertEqual(view.viewRowCount, rows / 3, accuracy: 1)
        pinch(controller, to: 1, at: location)
        XCTAssertEqual(haptics, 1, "100 % に着いたら一度だけ震わせる")
        release(controller, at: location)
        XCTAssertEqual(haptics, 1)
        XCTAssertEqual([scrollView.contentView.frame, scrollView.contentView.bounds, view.frame, ruler.frame, ruler.bounds], before)
        XCTAssertEqual(view.viewRowCount, rows)
        XCTAssertEqual(controller.statusBar?.text(.zoom).trimmingCharacters(in: .whitespaces), "100 %")
        // 小さすぎる拡大も離すと 100 %
        pinch(controller, to: 1.04, at: location)
        release(controller, at: location)
        XCTAssertEqual(controller.pinchZoom.zoom, 1)
        XCTAssertEqual(haptics, 2)
        XCTAssertEqual([scrollView.contentView.frame, scrollView.contentView.bounds, view.frame, ruler.frame, ruler.bounds], before)
    }

    /// 行番号・ルーラー・本文が揃う：同じ倍率で、ルーラーの目盛りが本文の桁の上に来る。横にスクロールしても、窓口の大きさを変えても
    func testRulerAndLineNumbersAligned() throws {
        let controller = try makeController()
        let view = controller.textView
        let scrollView = try XCTUnwrap(view.enclosingScrollView as? EditorPaneScrollView)
        let ruler = try XCTUnwrap(scrollView.rulerView)
        XCTAssertTrue(scrollView.isRulerVisible)
        let height = ruler.frame.height
        let location = middle(view)
        func check(_ label: String) throws {
            let zoom = controller.pinchZoom.zoom
            // 高さは画面の 1 点より小さい分だけ切り捨てられる（CI の画面は 1 倍なので 1 ポイントまで）
            XCTAssertEqual(ruler.frame.height, height * zoom, accuracy: 1 / (view.window?.backingScaleFactor ?? 2), label)
            let clip = scrollView.contentView.frame
            XCTAssertEqual(scrollView.isFlipped ? ruler.frame.maxY : ruler.frame.minY, scrollView.isFlipped ? clip.minY : clip.maxY,
                           accuracy: 0.01, "\(label)：ルーラーのすぐ下が本文")
            let layout = try XCTUnwrap(ruler.makeLayout())
            XCTAssertGreaterThan(layout.ticks.count, 5)
            for tick in layout.ticks {
                let x = ruler.convert(NSPoint(x: tick.x, y: 0), to: nil).x
                let text = view.convert(NSPoint(x: view.textOriginX + CGFloat(tick.column) * view.charWidth, y: 0), to: nil).x
                XCTAssertEqual(x, text, accuracy: 0.01, "\(label)：\(tick.column) 桁")
            }
            // 1 桁の幅も倍率どおり
            let a = ruler.convert(NSPoint(x: layout.ticks[0].x, y: 0), to: nil).x, b = ruler.convert(NSPoint(x: layout.ticks[1].x, y: 0), to: nil).x
            XCTAssertEqual(b - a, view.charWidth * zoom, accuracy: 0.01, label)
        }
        try check("100 %")
        pinch(controller, to: 2.35, at: location)
        try check("途中")
        release(controller, at: location)
        try check("離した後")
        view.scroll(NSPoint(x: 0, y: view.visibleRect.minY))
        try check("左端")
        view.scroll(NSPoint(x: 133, y: 400))
        try check("横スクロール")
        controller.window?.setFrame(NSRect(x: 100, y: 100, width: 620, height: 480), display: false)
        controller.window?.contentView?.layoutSubtreeIfNeeded()
        try check("窓口の大きさ")
        XCTAssertEqual(view.visibleContentSize.width, view.visibleRect.width, accuracy: 0.6)
        // contentSize の高さは、100 % のときからルーラーの分だけ小さい（EditorPaneScrollView.contentSize）
        XCTAssertEqual(view.visibleContentSize.height, view.visibleRect.height, accuracy: EditorRulerView.thickness + 0.6)
    }

    /// 「右端で折り返す」：指を動かしている間は折り返しを変えず、離したら新しい幅で。指の下の行は同じ場所に残る。100 % に戻すと元の桁数
    func testRewrapsAfterReleaseKeepingRow() throws {
        let controller = try makeController(lines: 400) { "\($0): " + String(repeating: "word\($0) ", count: 40) }
        let view = controller.textView
        view.wrapWindowWidth(nil)
        let columns = view.settings.wrapColumns, rows = view.document.layoutLineCount
        view.scroll(NSPoint(x: 0, y: view.lineTop(rows / 2)))
        let location = middle(view)
        for zoom in [2, 3.3, 1] as [CGFloat] {
            let before = view.settings.wrapColumns
            pinch(controller, to: zoom, at: location)
            XCTAssertEqual(view.settings.wrapColumns, before, "指を離すまで折り返しは変わらない")
            let point = view.convert(location, from: nil)
            let position = view.position(at: point)
            let y = view.convert(NSPoint(x: 0, y: view.lineTop(view.rowIndex(atY: point.y))), to: nil).y
            release(controller, at: location)
            if zoom == 1 {
                XCTAssertEqual(view.settings.wrapColumns, columns)
                XCTAssertEqual(view.document.layoutLineCount, rows)
            } else {
                XCTAssertEqual(CGFloat(view.settings.wrapColumns), CGFloat(columns) / zoom, accuracy: 14, "見える幅で折り返す")
                XCTAssertLessThan(view.settings.wrapColumns, columns)
            }
            // 折り返した右端が見えている
            let right = view.textOriginX + CGFloat(view.settings.wrapColumns) * view.charWidth
            XCTAssertLessThanOrEqual(right, view.visibleRect.maxX + 1)
            XCTAssertEqual(view.visibleRect.minX, 0, accuracy: 0.5)
            let after = view.convert(NSPoint(x: 0, y: view.lineTop(view.rowAndIndex(of: position).row)), to: nil).y
            XCTAssertEqual(after, y, accuracy: 1.5, "\(zoom) 倍：見ていた行が同じ場所")
        }
    }

    /// ほかの折り返し方法では折り返しは変わらず、横にスクロールできる
    func testOtherWrapMethodsKeepLayout() throws {
        let controller = try makeController()
        let view = controller.textView
        view.wrapSettingWidth(nil)
        let columns = view.settings.wrapColumns, rows = view.document.layoutLineCount
        let location = middle(view)
        pinch(controller, to: 4, at: location)
        release(controller, at: location)
        XCTAssertEqual(view.settings.wrapColumns, columns)
        XCTAssertEqual(view.document.layoutLineCount, rows)
        XCTAssertGreaterThan(view.frame.width, view.visibleRect.width * 2, "横にスクロールできる")
    }

    /// 分割したペインは一緒に拡大する。拡大してから分割しても同じ倍率
    func testSplitPanesZoomTogether() throws {
        let controller = try makeController()
        let location = middle(controller.textView)
        pinch(controller, to: 2, at: location)
        release(controller, at: location)
        controller.toggleSplit(EditorTextView.splitVHCode)
        XCTAssertEqual(controller.panes.count, 4)
        for view in controller.panes { XCTAssertEqual(view.paneZoom, 2, accuracy: 0.001) }
        // 右下のペインでつまむ
        let pane = controller.panes[3]
        pinch(controller, to: 1.5, at: middle(pane), in: pane)
        release(controller, at: middle(pane), in: pane)
        for view in controller.panes { XCTAssertEqual(view.paneZoom, 1.5, accuracy: 0.001) }
        XCTAssertEqual(controller.panes[2].visibleRect.minY, controller.panes[3].visibleRect.minY, accuracy: 0.6, "左右の同期スクロール")
        XCTAssertEqual(controller.panes[1].visibleRect.minX, controller.panes[3].visibleRect.minX, accuracy: 0.6, "上下の同期スクロール")
        // 終わりの知らせが来ないまま別のペインで始めても続けられる
        controller.pinch(in: pane, by: 0, phase: .began, at: middle(pane))
        controller.pinch(in: pane, by: 0.1, phase: .changed, at: middle(pane))
        let first = controller.panes[0]
        pinch(controller, to: 1, at: middle(first), in: first)
        release(controller, at: middle(first), in: first)
        XCTAssertEqual(controller.panes.map(\.paneZoom), [1, 1, 1, 1])
        XCTAssertFalse(controller.panes.contains { $0.isPinching })
    }

    /// 拡大したまま入力しても、キャレットがいつも見えていて、入力メソッドに答える位置（候補の窓口はこの下に出る）が画面のキャレットと合う
    func testTypingWhileZoomed() throws {
        let controller = try makeController()
        let view = controller.textView, window = try XCTUnwrap(controller.window)
        window.makeFirstResponder(view)
        let location = middle(view)
        pinch(controller, to: 4, at: location)
        release(controller, at: location)
        view.setCaret(EditorPosition(line: 200, column: 3))
        let anywhere = NSRange(location: NSNotFound, length: 0)
        func check(_ label: String) {
            XCTAssertTrue(view.visibleRect.insetBy(dx: -0.5, dy: -0.5).contains(view.caretRect), "\(label)：キャレットが見える")
            let answered = view.firstRect(forCharacterRange: view.selectedRange(), actualRange: nil)
            let caret = window.convertToScreen(view.convert(view.caretRect, to: nil))
            XCTAssertEqual(answered.minX, caret.minX, accuracy: 0.5, label)
            XCTAssertEqual(answered.minY, caret.minY, accuracy: 0.5, label)
            XCTAssertEqual(answered.height, view.lineHeight * 4, accuracy: 0.5, "\(label)：高さも 4 倍")
            // 画面の点 → 文字（入力メソッド・クリック）も戻る
            XCTAssertEqual(view.characterIndex(for: NSPoint(x: answered.minX + 1, y: answered.midY)), view.selectedRange().location, label)
        }
        check("移動した後")
        for i in 0..<60 {
            view.insertText("あ", replacementRange: anywhere)
            check("\(i + 1) 字目")
        }
        view.setMarkedText("にほんご", selectedRange: NSRange(location: 4, length: 0), replacementRange: anywhere)
        XCTAssertTrue(view.visibleRect.insetBy(dx: -0.5, dy: -0.5).contains(view.caretRect), "変換中もキャレットが見える")
        let marked = view.firstRect(forCharacterRange: view.markedRange(), actualRange: nil)
        let end = window.convertToScreen(view.convert(view.caretRect, to: nil))
        XCTAssertEqual(marked.maxX, end.minX, accuracy: 1)
        XCTAssertEqual(marked.minY, end.minY, accuracy: 0.5)
        view.insertText("日本語", replacementRange: anywhere)
        for _ in 0..<12 { view.insertNewline(nil) }
        check("改行した後")
        XCTAssertEqual(controller.pinchZoom.zoom, 4, accuracy: 0.001, "入力しても倍率は変わらない")
    }

    /// ファイルを閉じたら（窓口は同じでも）100 %。窓口を切り替えただけなら変わらない
    func testClosingFileResets() throws {
        let document = SakuraDocument()
        document.makeWindowControllers()
        let controller = try XCTUnwrap(document.windowControllers.first as? EditorWindowController)
        controllers.append(controller)
        controller.window?.contentView?.layoutSubtreeIfNeeded()
        let view = controller.textView
        let wrapMethod = view.settings.wrapMethod
        XCTAssertNotEqual(wrapMethod, .windowWidth)
        XCTAssertEqual(view.document.insert(String(repeating: "abc\n", count: 200), at: EditorPosition(line: 0, column: 0)), .success)
        view.contentDidChange()
        view.wrapWindowWidth(nil)
        pinch(controller, to: 2, at: middle(view))
        release(controller, at: middle(view))
        controller.window?.resignKey()
        controller.updateWindowBars()
        XCTAssertEqual(view.paneZoom, 2, accuracy: 0.001)
        document.resetToUntitled()
        XCTAssertEqual(view.paneZoom, 1)
        XCTAssertEqual(controller.pinchZoom.zoom, 1)
        XCTAssertEqual(controller.statusBar?.text(.zoom).trimmingCharacters(in: .whitespaces), "100 %")
        XCTAssertEqual(view.settings.wrapMethod, wrapMethod, "折り返し方法は新しい文書のもの（前のファイルのままにしない）")
    }

    /// 指を離した知らせが来ないとき（ほかの窓口・ダイアログが前に出た、保存などの時間のかかる操作が始まった）も途中のまま残らない
    func testEndsWithoutReleaseEvent() throws {
        let document = SakuraDocument()
        document.makeWindowControllers()
        NSDocumentController.shared.addDocument(document)
        defer { NSDocumentController.shared.removeDocument(document) }
        let controller = try XCTUnwrap(document.windowControllers.first as? EditorWindowController)
        controllers.append(controller)
        controller.window?.contentView?.layoutSubtreeIfNeeded()
        let view = controller.textView
        for (label, interrupt) in [
            ("手前でなくなった", { NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: controller.window) }),
            ("時間のかかる操作", { _ = view.document.withProgress(LongOperationProgress(title: "", cancellable: false, policy: .panelOnly)) { true } }),
        ] as [(String, () -> Void)] {
            pinch(controller, to: controller.pinchZoom.zoom + 0.5, at: middle(view))
            XCTAssertTrue(view.isPinching, label)
            interrupt()
            XCTAssertFalse(view.isPinching, label)
            XCTAssertNil(controller.pinchSession, label)
            let zoom = controller.pinchZoom.zoom
            release(controller, at: middle(view))	// 遅れて来ても何も起きない
            XCTAssertEqual(controller.pinchZoom.zoom, zoom, label)
        }
    }

    /// 半端な倍率でも、選択した行の背景の間に線が見えない（端を画面の点に揃える）
    func testNoSeamsBetweenSelectedRows() throws {
        let controller = try makeController { _ in "" }
        let view = controller.textView
        pinch(controller, to: 1.37, at: middle(view))
        release(controller, at: middle(view))
        view.selectAll(nil)
        view.scroll(.zero)
        let scale = view.paneZoom * 2
        let area = NSRect(x: 0, y: 0, width: 120, height: view.lineHeight * 14)
        let width = Int((area.width * scale).rounded(.up)), height = Int((area.height * scale).rounded(.up))
        let context = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                              space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: scale, y: -scale)
        view.recordsDrawnRows = false
        view.displayIgnoringOpacity(area, in: NSGraphicsContext(cgContext: context, flipped: true))
        view.recordsDrawnRows = true
        XCTAssertFalse(EditorTextView.isDrawingZoomed)
        let data = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt32.self)
        // 選んだ改行の背景（幅は 1 桁 + 4 点）の、改行の矢印がかからない右端の近くを縦に見る：2 行目から 12 行目まで全部同じ色
        let x = Int((view.textOriginX + view.charWidth + 3) * scale)
        let top = Int(((view.lineTop(1) + 2) * scale).rounded()), bottom = Int((view.lineTop(12) * scale).rounded())
        var colors = Set<UInt32>()
        for y in top..<bottom { colors.insert(data[y * width + x]) }
        XCTAssertEqual(colors.count, 1, "縦に \(colors.count) 色")
        // 行番号の背景も
        colors.removeAll()
        for y in top..<bottom { colors.insert(data[y * width + 1]) }
        XCTAssertEqual(colors.count, 1, "行番号の背景：縦に \(colors.count) 色")
    }

    /// 拡大している間も、入力で描き直すのは変わった行だけ。倍率が変わったら全部
    func testPartialRedrawWhileZoomed() throws {
        let controller = try makeController()
        let view = controller.textView
        controller.window?.orderFront(nil)
        controller.window?.makeFirstResponder(view)
        func draw() {
            let image = view.bitmapImageRepForCachingDisplay(in: view.visibleRect)
            if let image { view.cacheDisplay(in: view.visibleRect, to: image) }
        }
        let location = middle(view)
        pinch(controller, to: 2, at: location)
        release(controller, at: location)
        view.setCaret(view.position(at: view.convert(location, from: nil)))
        draw()
        view.setCaret(EditorPosition(line: view.caret.line, column: view.caret.column + 1))
        XCTAssertNotNil(view.lastRedrawRects, "変わった行だけ")
        draw()
        pinch(controller, to: 2.5, at: location)
        view.setCaret(EditorPosition(line: view.caret.line, column: view.caret.column + 1))
        XCTAssertNil(view.lastRedrawRects, "倍率が変わった後は全部")
        release(controller, at: location)
    }
}
