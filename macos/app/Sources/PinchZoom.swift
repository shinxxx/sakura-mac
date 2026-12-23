// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge

/// トラックパッドの 2 本指のピンチで編集画面を拡大・縮小する（1.0.2。Mac 版だけの機能）。
///
/// 決まり（2026-12-23 に決めた）：
/// - 100 %〜500 %。指の動きに合わせて連続で変わり、指の位置を中心に拡大する。縮小は拡大の 1.6 倍の速さ（一気に 100 % に戻せる）
/// - 100 % のときだけ、指の間隔が 10 % 以上広がるまで拡大しない（スクロール中の誤操作を防ぐ）。拡大した後はすぐ反応する
/// - 指を離したときに 105 % 以下なら 100 % に戻す。100 % に着いたらトラックパッドを軽く震わせる
/// - 窓口ごと（分割したペインは一緒に）。ツールバー・タブバー・ステータスバー等は変わらない。保存しない：ファイル・窓口を閉じたら 100 %
///
/// 作り方：排版の字体（核心庫。App 全体で一つ）は変えず、スクロールビューの倍率（NSScrollView.magnification）だけを変える。
/// 本文・行番号は同じ座標のまま大きく見えるので、キャレット・クリック・入力メソッドの候補の位置はそのまま合う。
/// ピンチの間は描いてある絵を拡大するだけ（少しぼやける）。指を離したら新しい倍率で描き直し、「右端で折り返す」なら折り返し直す
struct PinchZoom {
    static let minimum: CGFloat = 1
    static let maximum: CGFloat = 5
    /// 縮小の速さ（拡大の何倍か）
    static let shrinkBoost: CGFloat = 1.6
    /// 100 % のとき、これだけ広がったら拡大を始める
    static let startThreshold: CGFloat = 1.1
    /// 指を離したときにこれ以下なら 100 % に戻す
    static let snapLimit: CGFloat = 1.05

    enum Change: Equatable {
        case none			//!< 変わらない
        case zoomed			//!< 倍率が変わった
        case reachedMinimum	//!< 縮小して 100 % に着いた
    }

    private(set) var zoom: CGFloat = PinchZoom.minimum
    /// 100 % のとき：指の間隔が（一番狭かったときから）どれだけ広がったか
    private var spread: CGFloat = 1

    var isZoomed: Bool { zoom > Self.minimum }

    /// 2 本の指がトラックパッドに触れた
    mutating func begin() { spread = 1 }

    /// 指が動いた。amount は NSEvent.magnification（正は広げる、負はつまむ）
    mutating func change(by amount: CGFloat) -> Change {
        guard amount.isFinite, amount != 0 else { return .none }
        let factor = max(0.1, 1 + (amount < 0 ? Self.shrinkBoost : 1) * amount)
        if !isZoomed {
            spread = max(1, spread * factor)
            guard spread > Self.startThreshold else { return .none }
            // 境目までの分は捨てて、100 % から続ける（いきなり 110 % に跳ばない）
            zoom = min(Self.maximum, spread / Self.startThreshold)
            return .zoomed
        }
        let old = zoom
        zoom = min(Self.maximum, max(Self.minimum, zoom * factor))
        if !isZoomed {
            spread = 1
            return .reachedMinimum
        }
        return zoom == old ? .none : .zoomed
    }

    /// 指を離した
    mutating func end() -> Change {
        spread = 1
        guard isZoomed, zoom <= Self.snapLimit else { return .none }
        zoom = Self.minimum
        return .reachedMinimum
    }
}

/// ピンチの途中で覚えておくもの
struct PinchSession {
    weak var view: EditorTextView?
    /// 指の位置（窓口の座標）
    var location: NSPoint
    /// 指の下の本文の位置（EditorTextView の座標）。拡大しても指の下から動かさない
    var anchor: NSPoint
    /// 前に合わせたときの表示の左上（ほかの理由でスクロールしたら anchor を取り直す）
    var origin: NSPoint
    /// 倍率が一度でも変わった
    var changed = false
}

extension EditorWindowController {
    /// 100 % に着いたときの軽い振動（単体テストで差し替える）
    static var pinchHaptic: () -> Void = {
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .default)
    }

    /// ペインの上のピンチ（EditorPaneScrollView.magnify）
    func pinch(in view: EditorTextView, by amount: CGFloat, phase: NSEvent.Phase, at location: NSPoint) {
        guard panes.contains(where: { $0 === view }) else { return }
        // 前のピンチが終わっていない（終わりの知らせが来なかった・ほかのペインで始めた）：先に終わらせる
        if let session = pinchSession, phase.contains(.began) || session.view !== view { endPinch() }
        if pinchSession == nil {
            if !phase.isDisjoint(with: [.ended, .cancelled]) { return }
            pinchZoom.begin()
            pinchSession = PinchSession(view: view, location: location, anchor: view.convert(location, from: nil),
                                        origin: view.visibleRect.origin)
        }
        let change = pinchZoom.change(by: amount)
        if change != .none {
            pinchSession?.location = location
            applyPinchZoom()
        }
        if change == .reachedMinimum { Self.pinchHaptic() }
        if !phase.isDisjoint(with: [.ended, .cancelled]) { endPinch() }
    }

    /// 今の倍率を全部のペインに付ける（ピンチの途中：絵を拡大するだけで、折り返し・描き直しは endPinch で）
    private func applyPinchZoom() {
        guard var session = pinchSession, let view = session.view else { return }
        if !session.changed {
            session.changed = true
            for pane in panes { pane.beginPinch() }
        }
        if view.visibleRect.origin != session.origin {
            session.anchor = view.convert(session.location, from: nil)
        }
        let zoom = pinchZoom.zoom
        // 同期スクロールは最後に一度だけ（倍率が揃う前に合わせない）
        let syncing = isSyncingScroll
        isSyncingScroll = true
        for pane in panes where pane !== view { pane.setPaneZoom(zoom, keeping: pane.visibleRect.origin, at: nil) }
        view.setPaneZoom(zoom, keeping: session.anchor, at: session.location)
        isSyncingScroll = syncing
        paneDidScroll(view)
        session.origin = view.visibleRect.origin
        pinchSession = session
        statusBar?.setText(.zoom, textView.zoomStatusText)
    }

    /// 指を離した（取り消された）：105 % 以下なら 100 % に戻し、折り返し直して、はっきり描き直す
    func endPinch() {
        guard pinchSession != nil else { return }
        if pinchZoom.end() == .reachedMinimum {
            applyPinchZoom()
            Self.pinchHaptic()
        }
        let session = pinchSession
        pinchSession = nil
        guard let session, session.changed else { return }
        finishZoomChange(view: session.view ?? textView, location: session.location)
    }

    /// 全部の窓口のピンチを終わらせる。時間のかかる操作（保存・置換等）の間は指を離した知らせが捨てられることがあるので、始める前に
    static func endAllPinches() {
        for controller in allControllers { controller.endPinch() }
    }

    /// 100 % に戻す（ファイルを閉じたとき。窓口は同じでも次のファイルは 100 % から）
    func resetPinchZoom() {
        guard pinchZoom.isZoomed || pinchSession != nil else { return }
        pinchSession = nil
        pinchZoom = PinchZoom()
        for pane in panes {
            pane.beginPinch()
            pane.setPaneZoom(pinchZoom.zoom, keeping: pane.visibleRect.origin, at: nil)
        }
        finishZoomChange(view: textView, location: nil)
    }

    /// 倍率が決まった後の片付け。location：指の位置（窓口の座標）。折り返し直しても、指の下の行をそこから動かさない
    private func finishZoomChange(view: EditorTextView, location: NSPoint?) {
        for pane in panes { pane.finishPinch() }
        // 「右端で折り返す」：新しい倍率で見える桁数に。幅の違うペインがあるときは、窓口の大きさを変えたときと同じく最後のペインの幅
        if view.settings.wrapMethod == .windowWidth {
            let last = panes.indices.last { splitState.isVisible($0) }.map { panes[$0] } ?? view
            view.rewrap(columnsOf: last, keepingRowAt: location)
        }
        for pane in panes {
            pane.fitFrameToContent()
            pane.adjustHorizontalScroll()
            pane.needsDisplay = true
            pane.rulerView?.needsDisplay = true
        }
        view.inputContext?.invalidateCharacterCoordinates()
        paneArea.miniMap?.refresh()
        updateWindowBars()
    }
}

extension EditorTextView {
    private var paneScrollView: EditorPaneScrollView? { enclosingScrollView as? EditorPaneScrollView }

    /// ピンチの倍率（ペインでないビューは 1）
    var paneZoom: CGFloat { paneScrollView?.zoom ?? 1 }

    /// ピンチの途中（折り返し・キャレットの点滅は待つ）
    var isPinching: Bool { paneScrollView?.isPinching ?? false }

    /// 見えている大きさ（このビューの座標。NSScrollView.contentSize は拡大する前の点なので倍率で割る）
    var visibleContentSize: NSSize {
        guard let scrollView = enclosingScrollView else { return frame.size }
        let size = scrollView.contentSize, zoom = paneZoom
        return zoom == 1 ? size : NSSize(width: size.width / zoom, height: size.height / zoom)
    }

    /// ステータスバーの倍率：フォントサイズ拡大・縮小の倍率（全部の窓口）× ピンチの倍率（この窓口）
    var zoomStatusText: String {
        StatusBarText.zoom(Self.fontZoom * Double(paneController?.pinchZoom.zoom ?? 1))
    }

    fileprivate func beginPinch() {
        guard let scrollView = paneScrollView, !scrollView.isPinching else { return }
        scrollView.isPinching = true
        pinchStartWidth = frame.width
    }

    fileprivate func finishPinch() {
        paneScrollView?.isPinching = false
        pinchStartWidth = 0
    }

    /// 倍率を変える。anchor（このビューの座標）が、location（窓口の座標。nil は表示の左上）に見えるようにスクロールする
    fileprivate func setPaneZoom(_ zoom: CGFloat, keeping anchor: NSPoint, at location: NSPoint?) {
        guard let scrollView = paneScrollView else { return }
        let growing = zoom > scrollView.zoom
        scrollView.setZoom(zoom)
        resizeForPinch(keepsContent: growing)
        var origin = anchor
        if let location {
            let shown = visibleRect.origin, now = convert(location, from: nil)
            origin = NSPoint(x: anchor.x - (now.x - shown.x), y: anchor.y - (now.y - shown.y))
        }
        // 文書の範囲に収め、画面の点に揃える（100 % に戻ったとき半端な位置に残らないように、クリップビューの位置を直接見る）
        let clip = scrollView.contentView, shown = clip.bounds.size
        origin.x = max(0, min(origin.x, horizontalScrollLimit ?? .greatestFiniteMagnitude, frame.width - shown.width))
        origin.y = max(0, min(origin.y, frame.height - shown.height))
        let pixels = zoom * (window?.backingScaleFactor ?? 2)
        origin = NSPoint(x: (origin.x * pixels).rounded() / pixels, y: (origin.y * pixels).rounded() / pixels)
        guard origin != clip.bounds.origin else { return }
        clip.scroll(to: origin)
        scrollView.reflectScrolledClipView(clip)
    }

    /// 「右端で折り返す」を pane の幅で折り返し直す。location（窓口の座標）の下の行は、折り返しが変わってもその場所に残す
    fileprivate func rewrap(columnsOf pane: EditorTextView, keepingRowAt location: NSPoint?) {
        var kept: (position: EditorPosition, offset: CGFloat)?
        if let location {
            let visible = visibleRect
            var point = convert(location, from: nil)
            point.x = min(max(point.x, visible.minX), visible.maxX)
            point.y = min(max(point.y, visible.minY), max(visible.minY, visible.maxY - 1))
            kept = (position(at: point), lineTop(rowIndex(atY: point.y)) - visible.minY)
        }
        guard changeLayout({ document.setWrap(.windowWidth, columns: pane.windowWrapColumns) }), let kept else { return }
        scroll(NSPoint(x: visibleRect.minX, y: lineTop(rowAndIndex(of: kept.position).row) - kept.offset))
    }
}

extension NSRect {
    /// 塗る。拡大して描いているときは端を画面の点に揃える：揃えないと、上下に並んだ行の背景（選択範囲等）の間に薄い線が見える。
    /// 100 % のときは fill() と同じ
    func fillPixels() {
        guard EditorTextView.isDrawingZoomed, let context = NSGraphicsContext.current?.cgContext else { return fill() }
        context.setShouldAntialias(false)
        fill()
        context.setShouldAntialias(true)
    }
}
