// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit

/// 編集の窓口（1.0.2）。絵のメモリを減らす：
/// - 描いた絵は 1 色 8 ビット（depthLimit）。既定ではディスプレイに合わせて 16 ビットになり、800×632 の窓口で文字の絵が
///   約 12 MB あった（編集画面の色は全部 8 ビットなので見た目は同じ）
/// - タブをまとめて表示していて隠れている窓口は、大きな絵（編集画面・ミニマップ）を手放し、次に出すときに描き直す（HiddenTabImages）
final class EditorWindow: NSWindow {
    override init(contentRect: NSRect, styleMask style: NSWindow.StyleMask, backing: NSWindow.BackingStoreType, defer flag: Bool) {
        super.init(contentRect: contentRect, styleMask: style, backing: backing, defer: flag)
        depthLimit = .twentyfourBitRGB
    }

    /// これより大きい視図の絵だけを手放す（ポイントの面積。ツールバー・ステータスバー等は小さいので持ったまま）
    static let releasedImageArea: CGFloat = 40000

    private struct WeakView { weak var view: NSView? }
    /// 絵を手放した視図（出すときに描き直す）
    private var releasedViews: [WeakView] = []
    var hasReleasedImages: Bool { !releasedViews.isEmpty }

    /// 隠れている窓口の絵を手放す。cover：同じグループの見えている窓口。
    ///
    /// 隠れている窓口では、絵を手放したことが画面側（Core Animation）に届かず、メモリが返らない。
    /// そこで透明にして cover の後ろに出し、手放してすぐ隠す（この関数の中だけ。目に見えず、作業中の窓口も変わらない）
    func releaseImages(behind cover: NSWindow) {
        guard !isVisible, !isMiniaturized, releasedViews.isEmpty, let contentView else { return }
        let alpha = alphaValue
        alphaValue = 0
        super.order(.below, relativeTo: cover.windowNumber)
        collectImages(contentView)
        CATransaction.flush()
        super.orderOut(nil)
        alphaValue = alpha
    }

    private func collectImages(_ view: NSView) {
        // macOS 14 から visibleRect は視図の外も含む（clipsToBounds が false のとき）
        let visible = view.visibleRect.intersection(view.bounds)
        if visible.width * visible.height >= Self.releasedImageArea, let layer = view.layer, Self.dropContents(layer) {
            releasedViews.append(WeakView(view: view))
        }
        for child in view.subviews { collectImages(child) }
    }

    /// 層と、その下の視図のものではない層（AppKit は draw で描いた絵をそこに持つ）の絵を手放す
    private static func dropContents(_ layer: CALayer) -> Bool {
        var dropped = false
        if layer.contents != nil {
            layer.contents = nil
            dropped = true
        }
        for child in layer.sublayers ?? [] where !(child.delegate is NSView) {
            if dropContents(child) { dropped = true }
        }
        return dropped
    }

    /// 窓口を出す前：手放した絵を描き直させる（AppKit は出す前に描く）。
    /// 印は出すときに付ける：隠れている間に付けると AppKit がすぐ描いて、またメモリを使う
    private func restoreImages() {
        guard !releasedViews.isEmpty else { return }
        let views = releasedViews
        releasedViews = []
        for entry in views { entry.view?.needsDisplay = true }
    }

    override func order(_ place: NSWindow.OrderingMode, relativeTo otherWin: Int) {
        if place != .out { restoreImages() }
        super.order(place, relativeTo: otherWin)
    }

    override func orderFront(_ sender: Any?) {
        restoreImages()
        super.orderFront(sender)
    }

    override func orderBack(_ sender: Any?) {
        restoreImages()
        super.orderBack(sender)
    }

    override func orderFrontRegardless() {
        restoreImages()
        super.orderFrontRegardless()
    }

    override func makeKeyAndOrderFront(_ sender: Any?) {
        restoreImages()
        super.makeKeyAndOrderFront(sender)
    }
}

/// 隠れているタブの窓口の絵を、手が空いたときに手放す（1.0.2）。
/// AppKit は隠した窓口（orderOut）の絵も持ち続ける：31 個のタブで約 500 MB だった。
/// 最近見ていた keepRecent 個はそのまま：二つ三つのタブを行き来するときは描き直さない
enum HiddenTabImages {
    static let keepRecent = 3
    /// 最後にタブを切り替えてから手放し始めるまで・次の窓口まで（秒）
    static var delay: TimeInterval = 2
    static let interval: TimeInterval = 0.1
    private static var timer: Timer?

    /// タブを切り替えた：delay 秒の間切り替えがなければ手放し始める
    static func tabWasHidden() { schedule(after: delay) }

    private static func schedule(after seconds: TimeInterval) {
        timer?.invalidate()
        let new = Timer(timeInterval: seconds, repeats: false) { _ in
            timer = nil
            if releaseNext() { schedule(after: interval) }
        }
        new.tolerance = seconds / 4
        // .default：メニュー・ドラッグ・ダイアログの途中では何もしない
        RunLoop.main.add(new, forMode: .default)
        timer = new
    }

    /// 手放す窓口（最近手前に来た順で古いもの）と、そのグループの見えている窓口
    static func targets() -> [(window: EditorWindow, cover: NSWindow)] {
        // 全画面・ほかの操作スペースの窓口の後ろには出さない
        guard TabGroup.isGrouping, !NSApp.isHidden else { return [] }
        TabGroup.sync()
        var hidden: [(EditorWindow, NSWindow)] = []
        var seen = 0
        for controller in TabGroup.controllers(TabGroup.model.entries.map(\.id)) {
            guard let window = controller.window as? EditorWindow, !window.isVisible, !window.isMiniaturized else { continue }
            seen += 1
            guard seen > keepRecent, !window.hasReleasedImages, let group = TabGroup.group(of: controller),
                  let cover = TabGroup.controllers(TabGroup.model.recent(inGroup: group)).compactMap(\.window).first(where: \.isVisible),
                  cover.isOnActiveSpace, !cover.styleMask.contains(.fullScreen), cover.attachedSheet == nil else { continue }
            hidden.append((window, cover))
        }
        return hidden
    }

    /// 一つ手放す。まだあれば true
    @discardableResult
    static func releaseNext() -> Bool {
        let list = targets()
        guard let first = list.first else { return false }
        first.window.releaseImages(behind: first.cover)
        return list.count > 1 && first.window.hasReleasedImages
    }
}
