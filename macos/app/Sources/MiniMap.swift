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

    /// 幅（原版 m_nMiniMapWidth、既定 150）
    static var width: CGFloat { values.width }

    /// 字の高さ（原版 m_nMiniMapFontSize：LOGFONT の lfHeight、既定 -2 = 2 ドット）
    static var fontSize: CGFloat { values.fontSize }

    /// 字の描き方（原版 m_nMiniMapQuality：LOGFONT の lfQuality、既定 NONANTIALIASED_QUALITY = 3）
    static var quality: Int { values.quality }

    /// 性能第 8 步：三つの設定を実行ループの一回りの間だけ覚えておく。
    /// 共通設定の一項を読むたびに核心库は共通設定を全部書き出すので（約 0.5 ms）、ミニマップが 1 行ごとに
    /// 行の位置（scale → 字の高さ）を計算するたびに読んでいると、分割した 4 画面で 1 回の打鍵に 20 ms 以上かかっていた。
    /// 次の実行ループの回では読み直す。設定を変えたとき（Ini の set、共通設定の変更の通知）はその場で忘れる
    private struct Values {
        let width: CGFloat
        let fontSize: CGFloat
        let quality: Int
    }
    private static var cached: Values?
    private static var observer: NSObjectProtocol?
    static var readCountForTesting = 0

    private static var values: Values {
        if let cached { return cached }
        guard Thread.isMainThread else { return read() }
        let fresh = read()
        cached = fresh
        if observer == nil {
            observer = NotificationCenter.default.addObserver(forName: EditorTextView.commonSettingsDidChangeNotification, object: nil, queue: nil) { _ in
                forget()
            }
        }
        DispatchQueue.main.async { cached = nil }
        return fresh
    }

    private static func read() -> Values {
        readCountForTesting += 1
        return Values(width: CGFloat(max(1, Ini.common.int("nMiniMapWidth") ?? 150)),
                      fontSize: CGFloat(max(1, abs(Ini.common.int("nMiniMapFontSize") ?? -2))),
                      quality: Ini.common.int("nMiniMapQuality") ?? 3)
    }

    /// 設定が変わった：覚えているのを忘れる
    static func forget() {
        if Thread.isMainThread { cached = nil } else { DispatchQueue.main.async { cached = nil } }
    }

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
    func refresh(rowsOnly: Bool = false) {
        mapView.refresh(rowsOnly: rowsOnly)
    }

    /// 作業中のペインがスクロールした・替わった：表示範囲の色の行を描き直す（原版 MiniMapRedraw）
    func pageRangeDidChange() {
        mapView.pageRangeDidChange()
    }

    override func tile() {
        super.tile()
        mapView.fitWidth()
    }

    /// ホイールは 10 倍の行（原版 OnMOUSEWHEEL：m_bMiniMap なら nRollLineNum *= 10）
    override func scrollWheel(with event: NSEvent) {
        // ホイールに割り当てた機能（⌃＋ホイールのフォントサイズなど）は編集画面と同じ
        if mapView.controller?.textView.runWheelCommand(event) == true { return }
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
        // 大きさが変わっても AppKit に全部を描き直させない（増えた部分・変わった行は自分で描かせる。性能第 6 步）
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        // 高さが変わったとき（改行・行の削除）、描き直さない行の絵は左上に置いたまま（上が原点の flipped な視図）。
        // 既定（scaleAxesIndependently）だと、次に全部描き直すまで古い絵が 新しい高さ/古い高さ に引き伸ばされる
        layerContentsPlacement = .topLeft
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
    /// rowsOnly：文書だけ変わった（打字など。設定は同じ）。変わった行だけ描き直す
    func refresh(rowsOnly: Bool = false) {
        renderer.miniMapGutter = 4 / scale	// 原版：ミニマップの左は 4 ドットの余白
        let oldColors = renderer.colors
        renderer.otherPaneDidChangeContent()
        fitWidth()
        let rows = CGFloat(renderer.displayLineCount + 1)
        // 高さは整数の点に（性能第 6 步：下の端が点の途中だと、一部だけ描き直したとき最後の点の行が半端に重ね塗りになる）
        let height = max(enclosingScrollView?.contentSize.height ?? 0, ceil(renderer.topMargin * 2 * scale + rows * miniLineHeight))
        let oldSize = frame.size
        if frame.height != height { setFrameSize(NSSize(width: frame.width, height: height)) }
        if rowsOnly && EditorTextView.sameColors(oldColors, renderer.colors) {
            invalidateChangedRows(candidates: nil, oldSize: oldSize)
        } else {
            lastPartialRects = nil
            needsDisplay = true
        }
    }

    /// 作業中のペインがスクロールした・替わった：表示範囲の色が変わる行だけ描き直す
    func pageRangeDidChange() {
        let new = renderer.miniMapPageRows?() ?? 0..<0
        let old = notedPageRows
        notedPageRows = new
        guard let old else {
            lastPartialRects = nil
            needsDisplay = true
            return
        }
        let low = min(old.lowerBound, new.lowerBound), high = max(old.upperBound, new.upperBound)
        invalidateChangedRows(candidates: low..<max(low, high), oldSize: frame.size)
    }

    // MARK: - 変わった行だけ描き直す（性能第 6 步）
    //
    // 以前は、編集画面が 1 行スクロールするたび・1 字打つたびに、ミニマップの見えている行（200 行ほど）を全部描き直していた
    // （1 帧 28〜32 ms）。編集画面（EditorTextView の「只重画变了的行」）と同じく、描いた行の摘要（rowSignature）を覚えておき、
    // 摘要が変わった行だけ描き直す。描き直す範囲は行の上下 1 行ずつ広げた整数の点の長方形（横は全幅）

    /// 切ると毎回全部描き直す（単体テストの対照用）
    static var partialRedrawEnabled = true
    /// 描いてある行の摘要（行 → 摘要）
    private var drawnSignatures: [Int: Int] = [:]
    /// 描いたが次は必ず描き直す行（摘要のない行・一部だけ描いた行で摘要が違った行）
    private var drawnStaleRows: Set<Int> = []
    /// 描いたときの大きさなど（変わったら全部描き直す）
    private var drawnGeometry: [CGFloat] = []
    /// 表示範囲（描いたとき・知らされたときの行の範囲を合わせたもの）
    private var notedPageRows: Range<Int>?
    /// 全部描き直した回数・最後に描き直させた範囲（nil：全部。単体テスト用）
    private(set) var fullInvalidationCount = 0
    private(set) var lastPartialRects: [NSRect]?
    /// 単体テスト用：この draw で描く範囲（getRectsBeingDrawn の代わり）
    var drawRectsOverride: [NSRect]?

    override var needsDisplay: Bool {
        get { super.needsDisplay }
        set {
            if newValue {
                fullInvalidationCount &+= 1
                drawnSignatures.removeAll(keepingCapacity: true)
                drawnStaleRows.removeAll(keepingCapacity: true)
                if partialRectsLog != nil { partialRectsLog = [] }
            }
            super.needsDisplay = newValue
        }
    }

    override func setFrameSize(_ newSize: NSSize) {
        let old = frame.size
        super.setFrameSize(newSize)
        // 幅が変わったら全部（高さだけなら、増えた部分は invalidateChangedRows が描かせる）
        if frame.width != old.width { needsDisplay = true }
    }

    private var geometry: [CGFloat] {
        [scale, miniLineHeight, bounds.width, renderer.topMargin, renderer.lineHeight, renderer.charWidth, renderer.textOriginX,
         CGFloat(MiniMapSettings.quality)]
    }

    /// ミニマップの座標での行の上端
    private func rowTop(_ r: Int) -> CGFloat { (renderer.topMargin + CGFloat(r) * renderer.lineHeight) * scale }

    /// candidates：調べる行（nil：描いてある見えている行すべて）
    private func invalidateChangedRows(candidates: Range<Int>?, oldSize: NSSize) {
        lastPartialRects = nil
        let visible = visibleRect
        let lineHeight = renderer.lineHeight
        guard Self.partialRedrawEnabled, window != nil, lineHeight > 0, scale > 0, geometry == drawnGeometry,
              visible.height > 0, visible.minY.isFinite, visible.height.isFinite,
              EditorTextView.backgroundImage(renderer.settings.backgroundImagePath) == nil else {
            needsDisplay = true
            return
        }
        let visibleFirst = Int(floor((visible.minY / scale - renderer.topMargin) / lineHeight))
        let visibleLast = Int(ceil((visible.maxY / scale - renderer.topMargin) / lineHeight))
        let margin = 8
        let first = visibleFirst - margin, last = visibleLast + margin
        guard visibleFirst < visibleLast, visibleLast - visibleFirst <= 4096, drawnSignatures.count + drawnStaleRows.count <= 16384 else {
            needsDisplay = true
            return
        }
        let lineCount = renderer.displayLineCount
        renderer.document.beginColoring()
        var rows = Set(drawnStaleRows)
        var changed = 0
        if let candidates {
            for r in candidates {
                guard let signature = drawnSignatures[r] else { continue }
                if r < first || r >= last || renderer.rowSignature(r, lineCount: lineCount) != signature {
                    rows.insert(r)
                    if r >= visibleFirst && r < visibleLast { changed += 1 }
                }
            }
        } else {
            for (r, signature) in drawnSignatures {
                // 見えていない遠くの行：比べないで描き直させる（戻ってきたときに描く）
                if r < first || r >= last {
                    rows.insert(r)
                } else if renderer.rowSignature(r, lineCount: lineCount) != signature {
                    rows.insert(r)
                    changed += 1
                }
            }
        }
        guard changed * 2 <= visibleLast - visibleFirst else {
            needsDisplay = true
            return
        }
        let sorted = rows.sorted()
        var rects: [NSRect] = []
        var i = 0
        while i < sorted.count {
            var j = i
            while j + 1 < sorted.count && sorted[j + 1] <= sorted[j] + 3 { j += 1 }
            // 上下の行（はみ出した字形）も。整数の点にそろえる（半端な所で切ると、切り口の字の濃さが全部描いたときと変わる）
            let top = floor(rowTop(sorted[i] - 1)), bottom = ceil(rowTop(sorted[j] + 2))
            rects.append(NSRect(x: 0, y: top, width: bounds.width, height: bottom - top))
            // これらの行は描いたときに覚え直す（端が半端で一部だけかかる隣の行は、覚えたまま）
            for r in (sorted[i] - 1)...(sorted[j] + 1) {
                drawnSignatures[r] = nil
                drawnStaleRows.remove(r)
            }
            i = j + 1
        }
        if frame.height > oldSize.height {
            rects.append(NSRect(x: 0, y: floor(oldSize.height), width: bounds.width, height: ceil(frame.height) - floor(oldSize.height)))
        }
        for rect in rects { setNeedsDisplay(rect) }
        lastPartialRects = rects
        if partialRectsLog != nil { partialRectsLog?.append(contentsOf: rects) }
    }

    /// 単体テスト用：描き直させた範囲をためておく（nil：ためない。全部描き直させたら空に戻す）
    var partialRectsLog: [NSRect]?

    /// rect にかかる行の範囲
    private func rowRange(_ rect: NSRect) -> Range<Int>? {
        let lineHeight = renderer.lineHeight
        guard lineHeight > 0, scale > 0, rect.minY.isFinite, rect.height.isFinite else { return nil }
        let first = Int(floor((rect.minY / scale - renderer.topMargin) / lineHeight))
        let last = Int(ceil((rect.maxY / scale - renderer.topMargin) / lineHeight))
        guard first < last, last - first <= 16384 else { return nil }
        return first..<last
    }

    /// draw の最後：描いた行を覚える
    private func recordDrawn(_ rects: [NSRect]) {
        let key = geometry
        if key != drawnGeometry {
            drawnGeometry = key
            drawnSignatures.removeAll()
            drawnStaleRows.removeAll()
        }
        let lineCount = renderer.displayLineCount
        for rect in rects {
            guard let range = rowRange(rect) else {
                // 覚えきれない：次は全部
                drawnGeometry = []
                return
            }
            let fullWidth = rect.minX <= 0 && rect.maxX >= bounds.width
            for r in range {
                let signature = renderer.rowSignature(r, lineCount: lineCount)
                let whole = fullWidth && rowTop(r) >= rect.minY - 0.01 && rowTop(r + 1) <= rect.maxY + 0.01
                if whole, let signature {
                    drawnSignatures[r] = signature
                    drawnStaleRows.remove(r)
                } else if signature == nil || (drawnSignatures[r] != nil && drawnSignatures[r] != signature) {
                    // 摘要のない行、一部だけ描いた行で覚えているのと違う：残りは古いかもしれない。次は必ず描き直す
                    drawnSignatures[r] = nil
                    drawnStaleRows.insert(r)
                } else if drawnSignatures[r] == nil, !drawnStaleRows.contains(r), let signature {
                    // 覚えていない行の一部だけ描いた：残りはまだ描いていない（見えたときに AppKit が描かせる）。描いた分は、変わったら描き直す
                    // （第 9 次全面测试 D44：いちばん下の、途中までしか見えない行が古いままだった）
                    drawnSignatures[r] = signature
                }
            }
        }
        // 表示範囲：描いたときの範囲も合わせておく（知らされないまま描いたとき）
        if let live = renderer.miniMapPageRows?() {
            if let noted = notedPageRows {
                notedPageRows = min(noted.lowerBound, live.lowerBound)..<max(noted.upperBound, live.upperBound)
            } else {
                notedPageRows = live
            }
        }
    }

    private func rectsBeingDrawn(_ dirtyRect: NSRect) -> [NSRect] {
        if let drawRectsOverride { return drawRectsOverride }
        var rects: UnsafePointer<NSRect>?
        var count = 0
        getRectsBeingDrawn(&rects, count: &count)
        guard let rects, count > 1, count <= 32 else { return [dirtyRect] }
        return Array(UnsafeBufferPointer(start: rects, count: count))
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
        HiddenTabImages.viewWasDrawn(in: window)
        renderer.document.beginColoring()
        let s = scale
        context.saveGState()
        if MiniMapSettings.quality == 3 {
            // 原版 NONANTIALIASED_QUALITY：字のなめらかにしない
            context.setShouldSmoothFonts(false)
        }
        context.scaleBy(x: s, y: s)
        // 描く範囲が何個かに分かれているとき（表示範囲の上の端と下の端など）：それぞれにかかる行だけ描く（性能第 6 步）
        let pieces = rectsBeingDrawn(dirtyRect)
        for piece in pieces {
            let rect = NSRect(x: piece.minX / s, y: piece.minY / s, width: piece.width / s, height: piece.height / s)
            if pieces.count > 1 {
                context.saveGState()
                context.clip(to: rect)
                renderer.drawMiniMap(rect, context: context)
                context.restoreGState()
            } else {
                renderer.drawMiniMap(rect, context: context)
            }
        }
        context.restoreGState()
        recordDrawn(pieces)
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
        // 第 9 次全面测试（D87）：マウスの左に（原版「右側固定で表示(MiniMap)」）。前は右に出て、ミニマップを隠していた
        tip.show(text, at: NSPoint(x: mouse.x, y: mouse.y - mainLineHeight), parent: window, alignRight: true)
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
