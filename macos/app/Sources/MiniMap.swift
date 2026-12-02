// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge

/// ミニマップの設定（共通設定。原版 CommonSetting_Window の m_bDispMiniMap・m_nMiniMapFontSize・m_nMiniMapQuality・m_nMiniMapWidth）。
/// 表示（F_SHOWMINIMAP）は WindowBarSettings.toggle で全部の窓口に知らせる（原版も共通設定を変えて全部の窓口に通知）
enum MiniMapSettings {
    static let key = "bDispMiniMap"
    static var isOn: Bool { WindowBarSettings.isOn(key) }

    private static func intSetting(_ key: String) -> Int? {
        Int(EditorCore.commonSetting(section: "Common", key: key)?.trimmingCharacters(in: .whitespaces) ?? "")
    }

    /// 幅（原版 m_nMiniMapWidth、既定 150）
    static var width: CGFloat {
        CGFloat(max(1, intSetting("nMiniMapWidth") ?? 150))
    }

    /// 字の高さ（原版 m_nMiniMapFontSize：LOGFONT の lfHeight、既定 -2 = 2 ドット）
    static var fontSize: CGFloat {
        CGFloat(max(1, abs(intSetting("nMiniMapFontSize") ?? -2)))
    }

    /// 字の描き方（原版 m_nMiniMapQuality：LOGFONT の lfQuality、既定 NONANTIALIASED_QUALITY = 3）
    static var quality: Int { intSetting("nMiniMapQuality") ?? 3 }

    /// 1 行の高さ（原版：ミニマップのフォントの高さ。行間なし）。字の高さの 1.2 倍を切り上げ（2 ドットなら 3）
    static func lineHeight(fontSize: CGFloat) -> CGFloat {
        ceil(fontSize * 1.2)
    }

    /// マウスの位置の行からの 4 行（原版 MiniMapCursorLineTip）：各行は左から 80 桁まで、続くタブ・空白は 1 つの空白
    static func tipText(lines: [String]) -> String {
        lines.map { line -> String in
            var out = ""
            var used = 0
            var inSpace = false
            for ch in line {
                let width = ch == "\t" || ch == " " ? 1 : Self.columns(of: ch)
                if used + width > 80 { break }
                if ch == "\t" || ch == " " {
                    if !inSpace { out.append(" ") }
                    inSpace = true
                } else {
                    out.append(ch)
                    inSpace = false
                }
                used += width
            }
            return out
        }.joined(separator: "\n")
    }

    /// 文字の桁数（全角 2、半角 1。原版 CNativeW::GetKetaOfChar）
    static func columns(of ch: Character) -> Int {
        guard let scalar = ch.unicodeScalars.first?.value else { return 1 }
        switch scalar {
        case 0x1100...0x115F, 0x2E80...0x303E, 0x3041...0x33FF, 0x3400...0x4DBF, 0x4E00...0x9FFF, 0xA000...0xA4CF,
             0xAC00...0xD7A3, 0xF900...0xFAFF, 0xFE30...0xFE4F, 0xFF00...0xFF60, 0xFFE0...0xFFE6, 0x1F300...0x1FAFF,
             0x20000...0x3FFFD:
            return 2
        default:
            return 1
        }
    }

    /// ミニマップの中で上下にスクロールする行数（原版 OnMOUSEMOVE の m_bMiniMapMouseDown：上下 15 行（表示行数の半分まで）に入ったら）。
    /// 正は上へ（表示の先頭を減らす）
    static func dragScrollRows(row: Int, top: Int, viewRows: Int, lineCount: Int) -> Int {
        let margin = min(15, viewRows / 2)
        if lineCount > viewRows && row > top + viewRows - margin {
            return (top + viewRows - margin) - row
        }
        if top > 0 && row < top + margin {
            var n = top + margin - row
            if top - n < 0 { n = top }
            return n
        }
        return 0
    }
}

/// ミニマップ（原版 CEditWnd::m_cMiniMapView：m_bMiniMap の CEditView）。分割の右に置く。
/// 縦のスクロールバーだけ。作業中のペインに付いては動かない（原版も自分のスクロール位置のまま）
final class MiniMapScrollView: NSScrollView {
    let mapView: MiniMapView

    init(controller: EditorWindowController) {
        mapView = MiniMapView(controller: controller)
        super.init(frame: NSRect(x: 0, y: 0, width: MiniMapSettings.width, height: 100))
        hasVerticalScroller = true
        hasHorizontalScroller = false
        documentView = mapView
        setAccessibilityIdentifier("miniMap")
        contentView.postsBoundsChangedNotifications = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    /// 文書・設定が変わった（原版 RedrawAllViews・OnChangeSetting）
    func refresh() {
        mapView.refresh()
    }

    /// 作業中のペインがスクロールした・替わった：表示範囲の色の行を描き直す（原版 MiniMapRedraw）
    func pageRangeDidChange() {
        mapView.needsDisplay = true
    }

    override func tile() {
        super.tile()
        mapView.fitWidth()
    }

    /// ホイールは 10 倍の行（原版 OnMOUSEWHEEL：m_bMiniMap なら nRollLineNum *= 10）
    override func scrollWheel(with event: NSEvent) {
        let rows: CGFloat = event.hasPreciseScrollingDeltas
            ? event.scrollingDeltaY / max(1, mapView.mainLineHeight) * 10
            : event.scrollingDeltaY * 3 * 10
        scrollRows(-rows)
    }

    /// rows 行スクロールする（正は下へ。原版 ScrollAtV）
    func scrollRows(_ rows: CGFloat) {
        var origin = contentView.bounds.origin
        let maxY = max(0, mapView.frame.height - contentView.bounds.height)
        origin.y = min(max(0, origin.y + rows * mapView.miniLineHeight), maxY)
        contentView.scroll(to: origin)
        reflectScrolledClipView(contentView)
    }
}

final class MiniMapView: NSView {
    weak var controller: EditorWindowController?
    /// 絵を描く編集画面（作業中のペインと同じ文書。行の描き方はそのまま使い、縮小して描く）
    let renderer: EditorTextView
    private var tipTimer: Timer?
    private var tip: KeywordTipWindow?
    private var tipRow: Int?
    private var mouseIsDown = false

    init(controller: EditorWindowController) {
        self.controller = controller
        renderer = EditorTextView(document: controller.editorDocument)
        super.init(frame: NSRect(x: 0, y: 0, width: MiniMapSettings.width, height: 100))
        renderer.miniMapPageRows = { [weak controller] in
            guard let view = controller?.textView else { return 0..<0 }
            let top = view.topVisibleRow
            return top..<(top + view.viewRowCount)
        }
        renderer.windowShared = EditorWindowShared()
        setAccessibilityIdentifier("miniMapView")
        refresh()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override var isFlipped: Bool { true }

    /// ミニマップの 1 行の高さ
    var miniLineHeight: CGFloat { MiniMapSettings.lineHeight(fontSize: MiniMapSettings.fontSize) }
    /// 編集画面の 1 行の高さ（Tip を出す位置。原版 GetActiveView().GetTextMetrics().GetHankakuHeight()）
    var mainLineHeight: CGFloat { max(1, renderer.lineHeight) }
    /// 縮小率（編集画面の 1 行をミニマップの 1 行に）
    var scale: CGFloat { miniLineHeight / mainLineHeight }

    /// 文書・設定が変わった：描き直し、高さを直す
    func refresh() {
        renderer.miniMapGutter = 4 / scale	// 原版：ミニマップの左は 4 ドットの余白
        renderer.otherPaneDidChangeContent()
        fitWidth()
        let rows = CGFloat(renderer.displayLineCount + 1)
        let height = max(enclosingScrollView?.contentSize.height ?? 0, renderer.topMargin * 2 * scale + rows * miniLineHeight)
        if frame.height != height { setFrameSize(NSSize(width: frame.width, height: height)) }
        needsDisplay = true
    }

    func fitWidth() {
        let width = enclosingScrollView?.contentSize.width ?? frame.width
        if frame.width != width { setFrameSize(NSSize(width: width, height: frame.height)) }
        let rendererWidth = width / scale
        if renderer.frame.width != rendererWidth {
            renderer.setFrameSize(NSSize(width: rendererWidth, height: renderer.frame.height))
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let s = scale
        context.saveGState()
        if MiniMapSettings.quality == 3 {
            // 原版 NONANTIALIASED_QUALITY：字のなめらかにしない
            context.setShouldSmoothFonts(false)
        }
        context.scaleBy(x: s, y: s)
        let rect = NSRect(x: dirtyRect.minX / s, y: dirtyRect.minY / s, width: dirtyRect.width / s, height: dirtyRect.height / s)
        renderer.drawMiniMap(rect, context: context)
        context.restoreGState()
    }

    /// ミニマップの点 → 画面上の行
    func row(at point: NSPoint) -> Int {
        renderer.rowIndex(atY: point.y / scale)
    }

    /// 表示している先頭の行と行数（原版 GetViewTopLine・m_nViewRowNum）
    var viewTopRow: Int { Int(floor(max(0, visibleRect.minY - renderer.topMargin * scale) / miniLineHeight)) }
    var viewRowCount: Int { max(1, Int(floor(visibleRect.height / miniLineHeight))) }

    // MARK: - マウス（原版 OnLBUTTONDOWN・OnMOUSEMOVE の m_bMiniMap）

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        hideTip()
        mouseIsDown = true
        if let view = controller?.textView, view.autoScroll.mode != 0 { view.autoScrollExit() }
        jump(to: convert(event.locationInWindow, from: nil), shift: event.modifierFlags.contains(.shift))
    }

    override func mouseDragged(with event: NSEvent) {
        guard mouseIsDown else { return }
        jump(to: convert(event.locationInWindow, from: nil), shift: event.modifierFlags.contains(.shift))
    }

    override func mouseUp(with event: NSEvent) {
        mouseIsDown = false
    }

    /// マウスの行へ作業中のペインのキャレットを動かす。ミニマップの端に近ければミニマップを先にスクロール
    func jump(to point: NSPoint, shift: Bool) {
        guard let controller else { return }
        var r = max(0, row(at: point))
        let scrollRows = MiniMapSettings.dragScrollRows(row: r, top: viewTopRow, viewRows: viewRowCount, lineCount: renderer.document.layoutLineCount)
        if scrollRows != 0, let scrollView = enclosingScrollView as? MiniMapScrollView {
            // 同じ画面上の点はスクロールした分だけ違う行になる（原版：ScrollAtV の後でもう一度 ClientToLayout）
            let before = visibleRect.minY
            scrollView.scrollRows(CGFloat(-scrollRows))
            r = max(0, min(renderer.displayLineCount - 1, r + Int(((visibleRect.minY - before) / miniLineHeight).rounded())))
        }
        let document = renderer.document
        // 行頭（x = 0）。EOF の行は文書の最後（原版 GetAdjustCursorPos → LayoutToLogic）
        let position = r < document.layoutLineCount ? document.layoutLine(at: r).start : document.endPosition
        let view = controller.textView
        if shift {
            view.modifySelection { view.setCaret(position) }
        } else {
            view.clearSelection()
            view.setCaret(position)
        }
        // 原版は行単位でスクロールする：キャレットを見せるために半端な位置で止まったら、切れた先頭の行を送る
        let lineHeight = view.lineHeight, top = view.visibleRect.minY
        let rest = lineHeight > 0 ? top.truncatingRemainder(dividingBy: lineHeight) : 0
        if rest > 0.5 && lineHeight - rest > 0.5 {
            let maxY = max(0, view.bounds.height - view.visibleRect.height)
            view.scroll(NSPoint(x: view.visibleRect.minX, y: min(top - rest + lineHeight, maxY)))
        }
        controller.window?.makeFirstResponder(view)
        needsDisplay = true
    }

    // MARK: - 行の Tip（原版 MiniMapCursorLineTip：マウスを 300ms 止めると、その行から 4 行）

    private var trackingArea: NSTrackingArea?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self)
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseMoved(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if let tipRow, tip?.isVisible == true, tipRow == row(at: point) { return }	// 同じ行なら出したまま
        hideTip()
        tipTimer?.invalidate()
        let timer = Timer(timeInterval: EditorTextView.keywordTipDelay, repeats: false) { [weak self] _ in self?.tipTimerFired() }
        RunLoop.main.add(timer, forMode: .common)
        tipTimer = timer
    }

    override func mouseExited(with event: NSEvent) {
        tipTimer?.invalidate()
        hideTip()
    }

    func tipText(row r: Int) -> String {
        let document = renderer.document
        var lines: [String] = []
        for i in r..<(r + 4) where i >= 0 && i < document.layoutLineCount {
            let layout = document.layoutLine(at: i)
            let end = EditorPosition(line: layout.start.line, column: layout.start.column + layout.length)
            var text = document.text(in: EditorRange(from: layout.start, to: end))
            while let last = text.last, last == "\r" || last == "\n" || last == "\r\n" { text.removeLast() }
            lines.append(text)
        }
        return MiniMapSettings.tipText(lines: lines)
    }

    private func tipTimerFired() {
        tipTimer = nil
        guard !mouseIsDown, let window, window.isKeyWindow else { return }
        let mouse = NSEvent.mouseLocation
        let point = convert(window.convertPoint(fromScreen: mouse), from: nil)
        guard visibleRect.contains(point) else { return }
        let r = row(at: point)
        let text = tipText(row: r)
        guard !text.isEmpty else { return }
        let tip = self.tip ?? KeywordTipWindow()
        self.tip = tip
        tip.onDoubleClick = nil
        tipRow = r
        tip.show(text, at: NSPoint(x: mouse.x, y: mouse.y - mainLineHeight), parent: window)
    }

    func hideTip() {
        tip?.hideTip()
        tipRow = nil
    }

    /// 単体テスト用：表示中の Tip の文字
    var shownTipText: String? { tip?.isVisible == true ? tip?.label.stringValue : nil }
}

extension EditorWindowController {
    /// ミニマップを設定に合わせて出す・消す（原版 CEditWnd::LayoutMiniMap）
    func applyMiniMapSetting() {
        if MiniMapSettings.isOn {
            if paneArea.miniMap == nil {
                paneArea.miniMap = MiniMapScrollView(controller: self)
                paneArea.miniMap?.refresh()
            } else {
                paneArea.arrange()
                paneArea.miniMap?.refresh()
            }
        } else if paneArea.miniMap != nil {
            paneArea.miniMap = nil
        }
    }
}
