// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge

/// ルーラー（第 66 步。原版 view/CRuler.cpp の CRuler::DispRuler・DrawRulerBg・_DrawRulerCaret）。
///
/// 本文の上に桁の目盛りを描き、キャレットのある桁を反転して示す。
/// 色はタイプ別設定のカラー「ルーラー」（表示しないときはルーラーもない）、高さは共通設定 > ウィンドウ「ルーラー高さ」、
/// 本文との隙間は「ルーラーとテキストの隙間」（sakura.ini の nRulerHeight・nRulerBottomSpace）。
/// 目盛り：1 桁ごとに小（3）、5 桁ごとに中（6）、10 桁ごとに大（上まで）と桁数 ÷ 10 の数字、折り返し桁にも大。
/// Mac 版はペインのスクロールビュー（EditorPaneScrollView）の上端に置き、本文と一緒に横にスクロールする（描き直すときに本文の位置から桁を求める）。
/// 行番号の上は空けておく（行番号は横にスクロールしない。原版も GetAreaLeft から描く。第 8 次全面测试 B9）。
/// NSScrollView 自身のルーラー（horizontalRulerView）は本文の上に重なって浮かぶ（クリップビューが下に潜る）ので使わない。
final class EditorRulerView: NSView {
    weak var textView: EditorTextView?

    init(textView: EditorTextView) {
        self.textView = textView
        super.init(frame: .zero)
        setAccessibilityElement(true)
        setAccessibilityRole(.ruler)
        setAccessibilityIdentifier("ruler")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var isFlipped: Bool { true }

    /// 第 112 步：ルーラーの上の右クリックも本文と同じ右クリックの機能（原版はルーラーも CEditView の中なので
    /// OnRBUTTONUP が右クリックメニューを出す。左クリックは何もしない：OnLBUTTONDOWN の「ルーラクリック」）
    private var controlClickAsRight = false

    override func rightMouseDown(with event: NSEvent) {
        textView?.rightButtonDown()
    }

    override func rightMouseUp(with event: NSEvent) {
        textView?.rightButtonUp(flags: event.modifierFlags)
    }

    override func menu(for event: NSEvent) -> NSMenu? { nil }

    override func mouseDown(with event: NSEvent) {
        // ⌃クリックは右クリック（macOS の決まり）
        if event.modifierFlags.contains(.control) {
            controlClickAsRight = true
            textView?.rightButtonDown()
        }
    }

    override func mouseUp(with event: NSEvent) {
        if controlClickAsRight {
            controlClickAsRight = false
            textView?.rightButtonUp(flags: event.modifierFlags.subtracting(.control))
        }
    }

    /// ルーラーの高さ（共通設定「ルーラー高さ」。原版の既定 13、範囲 2〜32）
    static var rulerHeight: CGFloat {
        CGFloat(min(32, max(2, Int(Ini.cachedCommon("nRulerHeight") ?? "") ?? 13)))
    }

    /// ルーラーと本文の隙間（共通設定「ルーラーとテキストの隙間」。既定 0）
    static var bottomSpace: CGFloat {
        CGFloat(max(0, Int(Ini.cachedCommon("nRulerBottomSpace") ?? "") ?? 0))
    }

    /// ルーラーの部分の高さ（原版 GetAreaTop）
    static var thickness: CGFloat { rulerHeight + bottomSpace }

    /// 数字の字体（原版：Arial、高さ = 1 − ルーラー高さ の LOGFONT）。
    /// 同じ大きさの間は同じものを使う（性能第 3 步：描くたびに NSFont(name:size:) で作ると時間がかかる）
    static func numberFont(height: CGFloat) -> NSFont {
        let size = max(1, height - 1)
        if let cached = cachedNumberFont, cached.size == size { return cached.font }
        let font = NSFont(name: "ArialMT", size: size) ?? NSFont.systemFont(ofSize: size)
        cachedNumberFont = (size, font)
        return font
    }
    private static var cachedNumberFont: (size: CGFloat, font: NSFont)?

    /// 描く内容（単体テストで目盛りの位置を確かめる）。x はこのビューの座標
    struct Layout {
        var background: NSRect					//!< ルーラーの背景
        var gapRect: NSRect?					//!< 本文との隙間（本文の背景色）
        var baseline: (from: CGFloat, to: CGFloat, y: CGFloat)	//!< ルーラーと本文の境界の線
        var ticks: [(x: CGFloat, top: CGFloat, column: Int)]	//!< 目盛り（下端は baseline.y − 1）
        var numbers: [(x: CGFloat, text: String)]	//!< 10 桁ごとの数字
        var caret: NSRect?						//!< キャレットの桁（反転する範囲）
    }

    func makeLayout() -> Layout? {
        guard let view = textView else { return nil }
        let height = Self.rulerHeight
        let unit = view.charWidth
        let toRuler = { (x: CGFloat) in self.convert(NSPoint(x: x, y: 0), from: view).x }
        // 0 桁目の位置（横にスクロールすると左へ動く）と、本文の見える所の左端（行番号の右）
        let areaLeft = toRuler(view.textOriginX)
        let visibleLeft = toRuler(view.textAreaLeft)
        let right = bounds.maxX
        let settings = view.document.viewSettings
        let maxKetas = settings.wrapMethod == .none ? 10240 : max(1, settings.wrapColumns)
        let y = height - 2	// 原版 nY = GetRulerHeight() − 2
        var ticks: [(x: CGFloat, top: CGFloat, column: Int)] = []
        var numbers: [(x: CGFloat, text: String)] = []
        // 見えている最初の桁（先頭が欠けている場合は次の桁から。原版 pxOffset）
        var keta = max(0, Int(ceil((visibleLeft - areaLeft) / unit - 0.001)))
        while keta <= maxKetas {
            let x = areaLeft + CGFloat(keta) * unit
            if x > right + unit { break }
            let top: CGFloat
            if keta == maxKetas || keta % 10 == 0 {
                top = 0	// 折り返し桁・10 桁ごと（大）
                if keta != maxKetas { numbers.append((x + 2, String(keta / 10))) }	// 折り返し桁には書かない（原版 CRuler::DrawRulerBg）
            } else if keta % 5 == 0 {
                top = y - 6	// 5 桁ごと（中）
            } else {
                top = y - 3	// 1 桁ごと（小）
            }
            ticks.append((x, top, keta))
            keta += 1
        }
        let toX = min(areaLeft + CGFloat(maxKetas) * unit + 1, right)
        var caret: NSRect?
        let caretX = toRuler(view.caretRect.minX)
        if caretX >= visibleLeft && caretX <= right {
            // 原版 _DrawRulerCaret：キャレットの左 + 1 から 半角 1 桁 − 1 の幅、上から ルーラー高さ − 1
            caret = NSRect(x: caretX + 1, y: 0, width: max(1, unit - 1), height: max(1, height - 1))
        }
        let gap = Self.bottomSpace > 0 ? NSRect(x: bounds.minX, y: height, width: bounds.width, height: Self.bottomSpace) : nil
        return Layout(background: NSRect(x: bounds.minX, y: 0, width: bounds.width, height: height), gapRect: gap,
                      baseline: (visibleLeft, toX, y + 1), ticks: ticks, numbers: numbers, caret: caret)
    }

    // MARK: - 必要な所だけ描き直す（性能第 3 步）
    //
    // 以前はキャレットが動くたび・文書が変わるたびにルーラー全体を描き直していた（1 文字打つ時間の 3 割近く）。
    // キャレットの桁の反転のほかは、目盛りの位置（横スクロール・行番号の幅）・字の幅・ルーラーの大きさ・色・折り返し桁で決まる
    // （stateKey）。それが前に描いたときと同じなら、キャレットの前の位置と今の位置だけを描き直す。

    /// キャレットのほかの、描く内容を決めるもの
    private var stateKey: [CGFloat]? {
        guard let view = textView else { return nil }
        let settings = view.document.viewSettings
        let ruler = view.color(.ruler)
        return [convert(NSPoint(x: view.textOriginX, y: 0), from: view).x, view.charWidth,
                bounds.minX, bounds.minY, bounds.width, bounds.height, Self.rulerHeight, Self.bottomSpace,
                settings.wrapMethod == .none ? -1 : CGFloat(max(1, settings.wrapColumns)),
                CGFloat(ruler.text), CGFloat(ruler.back), CGFloat(view.color(.text).back)]
    }

    /// 全体を描いたときの stateKey（nil：まだ描いていない）
    private var drawnKey: [CGFloat]?
    /// 描いてあるキャレットの桁の範囲
    private var drawnCaret: NSRect?
    /// キャレットが動いた（かもしれない）のに、まだ今の位置を調べていない
    private var caretCheckPending = false
    /// 全体を描き直すことにした回数・一部だけ描き直すことにした範囲（単体テスト用）
    private(set) var fullInvalidationCount = 0
    private(set) var lastPartialRects: [NSRect] = []

    override var needsDisplay: Bool {
        get { super.needsDisplay }
        set {
            if newValue {
                fullInvalidationCount &+= 1
                caretCheckPending = false
                drawnKey = nil
            }
            super.needsDisplay = newValue
        }
    }

    /// 反転する範囲を描き直す範囲にする（整数の点に広げる。字の幅が整数でないフォントでも欠けない）
    /// 拡大しているときは、さらに画面の点に合わせて外へ広げる（点の途中で切ると、前の反転が薄く残る）
    private func redrawRect(_ caret: NSRect) -> NSRect {
        let rect = caret.insetBy(dx: -1, dy: 0).integral
        return textView?.paneZoom ?? 1 == 1 || window == nil ? rect : backingAlignedRect(rect, options: .alignAllEdgesOutward)
    }

    /// キャレットが動いた（EditorTextView の caret・caretLayoutOverride が変わった）。
    /// このときは排版のキャッシュが古いことがあるので今の位置は調べない：前に描いた位置だけ描き直すことにして、
    /// 今の位置は refresh（contentDidChange → updateRuler、または描く直前の viewWillDraw）で調べる
    func caretMayHaveMoved() {
        guard !caretCheckPending else { return }
        guard EditorTextView.partialRedrawEnabled, drawnKey != nil, let old = drawnCaret else {
            needsDisplay = true
            return
        }
        caretCheckPending = true
        setNeedsDisplay(redrawRect(old))
    }

    /// 文書・設定・キャレットが変わったあと：前に描いたときと目盛りが同じならキャレットの所だけ、違えば全体を描き直す
    func refresh() {
        caretCheckPending = false
        lastPartialRects = []
        guard EditorTextView.partialRedrawEnabled, let key = stateKey, key == drawnKey, let view = textView else {
            needsDisplay = true
            return
        }
        let caret = caretRect(of: view)
        guard caret != drawnCaret else { return }
        var rects: [NSRect] = []
        if let old = drawnCaret { rects.append(redrawRect(old)) }
        if let caret { rects.append(redrawRect(caret)) }
        for rect in rects { setNeedsDisplay(rect) }
        lastPartialRects = rects
    }

    override func viewWillDraw() {
        // caretMayHaveMoved のあと refresh が呼ばれなかったとき：ここで今の位置も描き直す範囲に入れる
        if caretCheckPending { refresh() }
        super.viewWillDraw()
    }

    /// キャレットの桁の反転する範囲（makeLayout の caret と同じ）
    private func caretRect(of view: EditorTextView) -> NSRect? {
        let visibleLeft = convert(NSPoint(x: view.textAreaLeft, y: 0), from: view).x
        let caretX = convert(NSPoint(x: view.caretRect.minX, y: 0), from: view).x
        guard caretX >= visibleLeft && caretX <= bounds.maxX else { return nil }
        return NSRect(x: caretX + 1, y: 0, width: max(1, view.charWidth - 1), height: max(1, Self.rulerHeight - 1))
    }

    /// ルーラーと本文の隙間を塗る（原版 CEditView::OnPaint：本文の背景色で塗り、行番号の幅の分は行番号の背景色）
    private func drawGap(_ gap: NSRect, dirtyRect: NSRect, view: EditorTextView) {
        guard gap.height > 0 else { return }
        EditorTextView.nsColor(view.color(.text).back).setFill()
        gap.intersection(dirtyRect).fillPixels()
        let left = convert(NSPoint(x: view.gutterLeft, y: 0), from: view).x
        let right = convert(NSPoint(x: view.gutterLeft + view.gutterWidth, y: 0), from: view).x
        if right > left {
            EditorTextView.nsColor(view.color(.lineNumber).back).setFill()
            NSRect(x: left, y: gap.minY, width: right - left, height: gap.height).intersection(gap).intersection(dirtyRect).fillPixels()
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let view = textView, let context = NSGraphicsContext.current?.cgContext else { return }
        EditorTextView.isDrawingZoomed = view.paneZoom != 1
        defer { EditorTextView.isDrawingZoomed = false }
        if let scrollView = superview as? EditorPaneScrollView, !scrollView.showsRulerBar {
            // ルーラーを隠しているとき：隙間だけ（原版 OnPaint の「ルーラーとテキストの間の余白」と行番号の帯）
            drawGap(NSRect(x: bounds.minX, y: 0, width: bounds.width, height: bounds.height), dirtyRect: dirtyRect, view: view)
            return
        }
        guard let layout = makeLayout() else { return }
        if dirtyRect.contains(bounds) { drawnKey = stateKey }
        drawnCaret = layout.caret
        let ruler = view.color(.ruler)
        EditorTextView.nsColor(ruler.back).setFill()
        layout.background.intersection(dirtyRect).fillPixels()
        if let gap = layout.gapRect { drawGap(gap, dirtyRect: dirtyRect, view: view) }
        let fore = EditorTextView.nsColor(ruler.text)
        fore.setFill()
        // ルーラーと本文の境界の線
        NSRect(x: layout.baseline.from, y: layout.baseline.y, width: max(0, layout.baseline.to - layout.baseline.from), height: 1)
            .intersection(dirtyRect).fillPixels()
        // 目盛り（原版 PolyPolyline：(nX, nY) から上端の点の手前まで）。描き直す範囲にかかるものだけ
        let bottom = layout.baseline.y - 1
        for tick in layout.ticks where tick.x + 1 > dirtyRect.minX && tick.x < dirtyRect.maxX {
            let top = tick.top + 1
            NSRect(x: tick.x, y: top, width: 1, height: max(0, bottom - top + 1)).fillPixels()
        }
        // 数字（左の数字の字が描き直す範囲にかかることがあるので、左は広めに取る）
        let numberFont = Self.numberFont(height: Self.rulerHeight)
        let numberReach = max(64, Self.rulerHeight * 6)
        for number in layout.numbers where number.x + numberReach > dirtyRect.minX && number.x - 2 < dirtyRect.maxX {
            // 性能第 6 步：排好的数字留着重复用（画出来的每个点和 NSString.draw 相同）
            EditorTextView.drawMarkString(number.text, at: NSPoint(x: number.x, y: -1), font: numberFont, color: fore)
        }
        // キャレットの桁を反転（原版 R2_NOTXORPEN）
        if let caret = layout.caret {
            context.saveGState()
            if EditorTextView.isDrawingZoomed { context.setShouldAntialias(false) }	// 端を画面の点に揃える（fillPixels と同じ）
            context.setBlendMode(.difference)
            context.setFillColor(NSColor.white.cgColor)
            context.fill(caret)
            context.restoreGState()
        }
    }
}

/// ペインのスクロールビュー（第 66 步）：上端にルーラー、その下にクリップビュー・縦のスクロールバー（原版 CEditView の GetAreaTop）
final class EditorPaneScrollView: NSScrollView {
    private(set) var rulerView: EditorRulerView?

    /// ルーラーを付ける（makePaneScrollView）
    func installRuler(for textView: EditorTextView) {
        let ruler = EditorRulerView(textView: textView)
        addSubview(ruler)
        rulerView = ruler
        setRuler(visible: textView.rulerShouldBeVisible)
    }

    /// ルーラーを表示するかを決め、上端の高さを合わせる。原版 CEditView::Create・OnChangeSetting：
    /// 上端 = 「ルーラーとテキストの隙間」（SetTopYohaku）、ルーラーを表示するときだけルーラーの高さを足す。
    /// ルーラーを隠しても隙間は残る（全面重测 4 の差 ①）
    func setRuler(visible: Bool) {
        let changed = showsRulerBar != visible
        showsRulerBar = visible
        rulerThickness = visible ? EditorRulerView.thickness : EditorRulerView.bottomSpace
        if changed { rulerView?.needsDisplay = true }
    }

    /// ルーラー（目盛り）を表示しているか。隠しているときも 隙間 だけは rulerView が本文の背景色で塗る
    private(set) var showsRulerBar = false

    /// ルーラーの部分の高さ（表示しないとき 0）
    var rulerThickness: CGFloat = 0 {
        didSet { if oldValue != rulerThickness { tile() } }
    }

    // MARK: ピンチの拡大（PinchZoom.swift）

    /// 倍率（100 % は 1）
    private(set) var zoom: CGFloat = 1
    /// ピンチの途中：大きさが変わっても折り返し直さない
    var isPinching = false

    /// 倍率を変える。本文・行番号はクリップビューの倍率で、ルーラーは高さと座標の倍率で同じだけ大きくなる
    func setZoom(_ value: CGFloat) {
        guard value != zoom else { return }
        zoom = value
        minMagnification = PinchZoom.minimum
        maxMagnification = PinchZoom.maximum
        magnification = value
        tile()
    }

    /// 2 本指のピンチ（本文・行番号・ルーラーの上）。allowsMagnification は false のまま：
    /// 標準の拡大は速さ・下限・折り返しが決まりと違い、2 本指のダブルタップでも拡大してしまう
    override func magnify(with event: NSEvent) {
        guard let view = documentView as? EditorTextView, let controller = view.paneController else { return super.magnify(with: event) }
        controller.pinch(in: view, by: event.magnification, phase: event.phase, at: event.locationInWindow)
    }

    /// 画面でのルーラーの高さ（倍率をかけて、画面の点に収まるように切り捨てる）
    private var shownRulerThickness: CGFloat {
        let pixels = window?.backingScaleFactor ?? 2
        return zoom == 1 ? rulerThickness : floor(rulerThickness * zoom * pixels) / pixels
    }

    /// 解像度の違う画面へ移ったら、ルーラーの高さをその画面の点に合わせ直す
    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        if zoom != 1 { tile() }
    }

    // MARK: マウスカーソルの形（PointerShape.swift）

    private var pointerArea: NSTrackingArea?

    override var documentView: NSView? {
        didSet { if window != nil { updateTrackingAreas() } }
    }

    /// 本文の所の .cursorUpdate：マウスが入ったら本文が形を決め（EditorTextView.cursorUpdate）、出たら AppKit が矢印に戻す。
    /// 動かないこのビューに付ける：スクロールで動く本文のビューに付けると、AppKit がスクロールのたびにマウスの下のウィンドウを画面側に
    /// 問い合わせ、文字の上にマウスを置いたままのスクロールが 1 回に 5〜8 ミリ秒遅くなる
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        let rect = contentView.frame, owner = documentView
        if let pointerArea, pointerArea.rect == rect, pointerArea.owner === owner { return }
        if let pointerArea { removeTrackingArea(pointerArea) }
        pointerArea = nil
        guard let owner else { return }
        let area = NSTrackingArea(rect: rect, options: [.cursorUpdate, .activeInKeyWindow], owner: owner, userInfo: nil)
        addTrackingArea(area)
        pointerArea = area
    }

    var isRulerVisible: Bool { showsRulerBar && rulerThickness > 0 }

    /// 本文の見える大きさ（fitFrameToContent など）：ルーラーの分を除く。
    /// 除かないと、窓の幅で折り返すときなどに CI の単体テストが落ちた（2026-12-04、3 件。tile とビューの大きさの直し合い）。
    /// super が返すのは今のクリップビューの大きさなので、もうルーラーの下に置いてある分（tile の後）は引かない：
    /// 2 回引いていて、長い文書はルーラーの高さだけ先までスクロールでき、下の端で先頭の行が切れていた（第 8 次全面测试 D1）
    override var contentSize: NSSize {
        let size = super.contentSize
        let placed = isFlipped ? contentView.frame.minY - bounds.minY : bounds.maxY - contentView.frame.maxY
        return NSSize(width: size.width, height: max(0, size.height - max(0, shownRulerThickness - placed)))
    }

    /// 並べ直している途中（クリップビューは一度ルーラーの分も入った高さになり、AppKit がそれに合わせて表示位置を動かす）
    private(set) var isTiling = false

    /// 並べ終わってから、並べる前の表示位置を渡して本文に知らせる（第 8 次全面测试 D1：下の端で窓口を広げると先頭の行が切れた）
    override func tile() {
        guard !isTiling else { return tileBelowRuler() }
        let clip = contentView, size = clip.frame.size, top = clip.bounds.minY
        isTiling = true
        tileBelowRuler()
        isTiling = false
        if window != nil { updateTrackingAreas() }	// ルーラーの表示・スクロールバーの出入りで本文の所が変わった
        if clip.frame.size != size || abs(clip.bounds.minY - top) > 0.01 { (documentView as? EditorTextView)?.visibleSizeDidChange(from: top) }
    }

    private func tileBelowRuler() {
        super.tile()
        guard let ruler = rulerView else { return }
        let t = shownRulerThickness
        ruler.isHidden = t <= 0
        guard t > 0 else { return }
        // クリップビューと縦のスクロールバーの上端を ルーラーの下 にする（下端はそのまま）。
        // 今の位置から下げるのではなく上端の位置を決める：super.tile() や下の frame の変更の途中にもう一度 tile() が来ることがあり、
        // 2 回下げて白い帯ができていた（第 8 次全面测试 B10。拡大した短い文書でスクロールバーが出入りするとき）
        func placeBelowRuler(_ view: NSView) {
            var f = view.frame
            let height = max(0, isFlipped ? f.maxY - (bounds.minY + t) : bounds.maxY - t - f.minY)
            if isFlipped { f.origin.y = f.maxY - height }
            f.size.height = height
            if f != view.frame { view.frame = f }
        }
        placeBelowRuler(contentView)
        if let scroller = verticalScroller, !scroller.isHidden, scroller.superview === self { placeBelowRuler(scroller) }
        let left = contentView.frame.minX
        ruler.frame = NSRect(x: left, y: isFlipped ? bounds.minY : bounds.maxY - t, width: max(0, bounds.width - left), height: t)
        // ルーラーの中の座標は本文と同じ（倍率で大きくなるだけ）
        let unit = NSSize(width: ruler.frame.width / zoom, height: ruler.frame.height / zoom)
        if ruler.bounds.size != unit { ruler.setBoundsSize(unit) }
        ruler.needsDisplay = true
    }
}

extension EditorTextView {
    /// ルーラーを表示するか（タイプ別設定のカラー「ルーラー」の表示。ミニマップには出さない。原版 CEditView::Create）
    var rulerShouldBeVisible: Bool {
        !isMiniMapRenderer && color(.ruler).display
    }

    /// ペインのルーラー（第 66 步）
    var rulerView: EditorRulerView? {
        (enclosingScrollView as? EditorPaneScrollView)?.rulerView
    }

    /// ルーラーの表示・高さを設定に合わせ、描き直す
    func updateRuler() {
        guard let scrollView = enclosingScrollView as? EditorPaneScrollView, let ruler = scrollView.rulerView else { return }
        scrollView.setRuler(visible: rulerShouldBeVisible)
        if scrollView.isRulerVisible { ruler.refresh() }
    }
}
