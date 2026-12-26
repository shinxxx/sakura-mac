// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge

/// 第 8 次全面测试（B3）：マウスカーソルの形（原版 CEditView::OnMOUSEMOVE）。
/// 文字の上は I 形、行番号は右向きの矢印、ドラッグできる選択範囲は矢印、URL は手、インクリメンタルサーチ中は双眼鏡
extension EditorTextView {
    enum PointerShape: Equatable { case lineNumber, selection, link, searchForward, searchBackward, text }

    func pointerShape(at point: NSPoint) -> PointerShape {
        if isOnLineNumber(point) { return .lineNumber }
        if canDragSelection(from: point) { return .selection }
        if urlAddress(at: point) != nil { return .link }
        if isearch.isActive { return isearch.forward ? .searchForward : .searchBackward }
        return .text
    }

    static func pointer(_ shape: PointerShape) -> NSCursor {
        switch shape {
        case .lineNumber: return originalCursor("cursor_rvarrow") ?? .arrow
        case .selection: return .arrow
        case .link: return .pointingHand
        case .searchForward: return originalCursor("cursor_isf") ?? .iBeam
        case .searchBackward: return originalCursor("cursor_isb") ?? .iBeam
        case .text: return .iBeam
        }
    }

    /// マウスの所の形にする。上に別の部品（スクロールバー等）があるときは何もしない
    func updatePointer(_ event: NSEvent) {
        pointer(atWindowPoint: event.locationInWindow)?.set()
    }

    /// ウィンドウの中のこの点での形。別の部品の上やオートスクロール中は nil
    func pointer(atWindowPoint point: NSPoint) -> NSCursor? {
        guard autoScroll.mode == 0, let content = window?.contentView,
              content.hitTest(content.superview?.convert(point, from: nil) ?? point) === self else { return nil }
        return Self.pointer(pointerShape(at: convert(point, from: nil)))
    }

    /// ウィンドウの中のマウスの位置（単体テストで差し替える）
    static var mouseLocation: (NSWindow) -> NSPoint = { $0.mouseLocationOutsideOfEventStream }
    /// マウスの所でいちばん手前にあるのがこのウィンドウか。画面側に問い合わせるので数ミリ秒かかる（単体テストで差し替える）
    static var isFrontAtMouse: (NSWindow) -> Bool = {
        $0.isKeyWindow && NSApp.isActive
            && NSWindow.windowNumber(at: NSEvent.mouseLocation, belowWindowWithWindowNumber: 0) == $0.windowNumber
    }

    /// マウスが動かなくても形を合わせる：マウスの下にウィンドウが開いたとき・前に出たとき
    /// （AppKit は key になったときに矢印に戻す。Windows ではウィンドウが動くと WM_SETCURSOR が来る）
    func refreshPointer() {
        guard let window, let cursor = pointer(atWindowPoint: Self.mouseLocation(window)), Self.isFrontAtMouse(window) else { return }
        cursor.set()
    }

    /// スクロール・行の増減の後、止まっているマウスの下に来た内容に形を合わせるまでの時間（秒）
    static let pointerRefreshDelay: TimeInterval = 0.08

    /// スクロール・行の増減の後：止まってから 1 回だけ形を合わせる。続いている間は合わせない：マウスの下のウィンドウを調べるのに
    /// 数ミリ秒かかり、1 目盛りごとに調べると滑らかに動かない。ボタンを押している間（選択のドラッグ等）は形を変えない（離したときに mouseUp が合わせる）
    func refreshPointerSoon() {
        guard window != nil else { return }
        if let pointerTimer, pointerTimer.isValid {
            pointerTimer.fireDate = Date(timeIntervalSinceNow: Self.pointerRefreshDelay)
            return
        }
        let timer = Timer(timeInterval: Self.pointerRefreshDelay, repeats: false) { [weak self] _ in
            guard let self else { return }
            self.pointerTimer = nil
            if !Self.isMouseButtonDown() { self.refreshPointer() }
        }
        RunLoop.main.add(timer, forMode: .common)
        pointerTimer = timer
    }

    /// 編集画面に入ったとき（EditorPaneScrollView のトラッキングエリアの .cursorUpdate）
    override func cursorUpdate(with event: NSEvent) {
        if autoScroll.mode == 0 { updatePointer(event) } else { autoScrollUpdateCursor() }
    }
}
