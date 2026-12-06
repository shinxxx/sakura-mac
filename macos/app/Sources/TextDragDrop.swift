// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge

/// 第 72 步（差異表 22）：文字のドラッグ＆ドロップ編集（原版 CEditView::DragSelection・DragEnter・Drop）。
/// 共通設定『編集』の「ドラッグ＆ドロップ編集する」（bUseOLE_DragDrop）が OFF なら、選択範囲のドラッグも文字のドロップもしない。
/// 「ドロップ元にする」（bUseOLE_DropSource）が OFF なら、選択範囲をドラッグしない（ほかからのドロップは受ける）。
/// 同じ編集画面の中では移動（⌥ で複写）、ほかの窓口・App へは複写（Sakura の別の窓口へは移動）
extension EditorTextView: NSDraggingSource {
    static var usesTextDragDrop: Bool { GrepDialogController.commonBool("bUseOLE_DragDrop") }
    static var usesTextDragSource: Bool { usesTextDragDrop && GrepDialogController.commonBool("bUseOLE_DropSource") }

    /// 位置が選択範囲の中か（原版 IsCurrentPositionSelected）
    func isInsideSelection(_ position: EditorPosition) -> Bool {
        guard let selection else { return false }
        return !Self.less(position, selection.from) && Self.less(position, selection.to)
    }

    /// マウスを押したとき：選択範囲の中ならドラッグの準備（離したら選択をやめてそこへキャレット）
    func beginTextDragIfNeeded(_ event: NSEvent) -> Bool {
        let point = convert(event.locationInWindow, from: nil)
        guard event.clickCount == 1, Self.usesTextDragSource, selection != nil, !isBoxSelection,
              event.modifierFlags.intersection([.shift, .option, .command]).isEmpty,
              point.x >= textOriginX - charWidth,	// 原版：行選択エリア（行番号）からは普通の選択
              isInsideSelection(position(at: point)) else { return false }
        window?.makeFirstResponder(self)
        pendingTextDrag = point
        return true
    }

    /// ドラッグ：少し動いたら選択範囲をドラッグする
    func continueTextDrag(_ event: NSEvent) -> Bool {
        guard let start = pendingTextDrag else { return false }
        let point = convert(event.locationInWindow, from: nil)
        guard hypot(point.x - start.x, point.y - start.y) >= 3 else { return true }
        pendingTextDrag = nil
        guard let selection else { return true }
        let item = NSDraggingItem(pasteboardWriter: document.text(in: selection) as NSString)
        let rows = rowAndIndex(of: selection.from).row...rowAndIndex(of: selection.to).row
        let top = lineTop(rows.lowerBound)
        let frame = NSRect(x: textOriginX, y: top, width: max(1, visibleRect.maxX - textOriginX), height: lineHeight * CGFloat(rows.count))
        item.setDraggingFrame(frame, contents: dragImage(frame))
        beginDraggingSession(with: [item], event: event, source: self)
        return true
    }

    /// ドラッグせずに離した：選択をやめて押した所へキャレット（原版 DragDetect が偽のとき）
    func endPendingTextDrag(at point: NSPoint) -> Bool {
        guard pendingTextDrag != nil else { return false }
        pendingTextDrag = nil
        clearSelection()
        mouseTracking = true
        beginMouseSelection(at: point, flags: [])
        mouseTracking = false
        selectionAnchor = nil
        return true
    }

    private func dragImage(_ frame: NSRect) -> NSImage {
        guard let rep = bitmapImageRepForCachingDisplay(in: frame) else { return NSImage(size: frame.size) }
        cacheDisplay(in: frame, to: rep)
        let image = NSImage(size: frame.size)
        image.addRepresentation(rep)
        return image
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .withinApplication ? [.move, .copy] : .copy
    }

    /// ほかの編集画面へ移動したとき：元の選択範囲を消す（同じ画面の中の移動は performTextDrop で消す）
    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        defer { textDragMovedInside = false }
        guard operation == .move, !textDragMovedInside, isDocumentEditable, let selection else { return }
        edit {
            document.delete(selection)
            return selection.from
        }
        clearSelection()
    }

    // MARK: - ドロップ先

    /// 文字がドラッグされてきた：ドロップできる位置に縦線（原版 DragOver：キャレットを動かす）
    func textDraggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard Self.usesTextDragDrop, isDocumentEditable, !hasMarkedText(),
              sender.draggingPasteboard.string(forType: .string) != nil else {
            textDropPosition = nil
            return []
        }
        let point = convert(sender.draggingLocation, from: nil)
        textDropPosition = position(at: point)
        if let event = NSEvent.mouseEvent(with: .leftMouseDragged, location: sender.draggingLocation, modifierFlags: [], timestamp: 0,
                                          windowNumber: window?.windowNumber ?? 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 0) {
            autoscroll(with: event)
        }
        guard (sender.draggingSource as? EditorTextView) != nil else { return .copy }
        // Sakura の編集画面から：⌥ で複写、ほかは移動（原版：Ctrl で複写）
        if NSEvent.modifierFlags.contains(.option) || !sender.draggingSourceOperationMask.contains(.move) { return .copy }
        return .move
    }

    /// 文字をドロップした（原版 CEditView::Drop）
    func performTextDrop(_ sender: NSDraggingInfo) -> Bool {
        defer { textDropPosition = nil }
        guard Self.usesTextDragDrop, isDocumentEditable, !hasMarkedText(),
              let text = sender.draggingPasteboard.string(forType: .string) else { return false }
        let at = position(at: convert(sender.draggingLocation, from: nil))
        let source = sender.draggingSource as? EditorTextView
        let move = source != nil && !NSEvent.modifierFlags.contains(.option) && sender.draggingSourceOperationMask.contains(.move)
        if source === self, move, let selection {
            // 同じ画面の中の移動：選択範囲の中へ落としたら何もしない（原版）
            if isInsideSelection(at) || Self.same(at, selection.to) { return false }
            textDragMovedInside = true
            var end = EditorPosition()
            var start = at
            document.beginEdit()
            document.delete(selection)
            start = Self.shifted(at, removing: selection)
            document.replace(EditorRange(from: start, to: start), with: text, newEnd: &end)
            document.endEdit()
            clearSelection()
            textChanged()
            setSelection(from: start, to: end)
            return true
        }
        var end = EditorPosition()
        document.beginEdit()
        document.replace(EditorRange(from: at, to: at), with: text, newEnd: &end)
        document.endEdit()
        clearSelection()
        textChanged()
        setSelection(from: at, to: end)
        window?.makeFirstResponder(self)
        return true
    }

    /// range を消した後の position の位置（position は range より後ろ）
    static func shifted(_ position: EditorPosition, removing range: EditorRange) -> EditorPosition {
        guard !less(position, range.to) else { return less(position, range.from) ? position : range.from }
        if position.line == range.to.line {
            return EditorPosition(line: range.from.line, column: range.from.column + (position.column - range.to.column))
        }
        return EditorPosition(line: position.line - (range.to.line - range.from.line), column: position.column)
    }

    /// ドロップする位置の縦線
    func drawTextDropIndicator() {
        guard let position = textDropPosition else { return }
        let c = rowAndIndex(of: position)
        let x = displayX(row: c.row, index: c.index)
        NSColor.textColor.setFill()
        NSRect(x: x, y: lineTop(c.row), width: 2, height: lineHeight).fill()
    }
}
