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

    /// マウスが動かなくても形を合わせる：マウスの下にウィンドウが開いたとき・前に出たとき
    /// （AppKit は key になったときに矢印に戻す。Windows ではウィンドウが動くと WM_SETCURSOR が来る）
    func refreshPointer() {
        guard let window, window.isKeyWindow, NSApp.isActive,
              NSWindow.windowNumber(at: NSEvent.mouseLocation, belowWindowWithWindowNumber: 0) == window.windowNumber else { return }
        pointer(atWindowPoint: window.mouseLocationOutsideOfEventStream)?.set()
    }

    /// 編集画面に入ったとき（トラッキングエリアの .cursorUpdate）
    override func cursorUpdate(with event: NSEvent) {
        if autoScroll.mode == 0 { updatePointer(event) } else { autoScrollUpdateCursor() }
    }
}
