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
    static var usesTextDragDrop: Bool { Ini.common.bool("bUseOLE_DragDrop") }
    static var usesTextDragSource: Bool { usesTextDragDrop && Ini.common.bool("bUseOLE_DropSource") }

    /// ドラッグを始める。単体テストで差し替える（作ったイベントではボタンを離したことにならず、ドラッグの絵が画面に残ったままになる）
    static var startDrag: (EditorTextView, NSDraggingItem, NSEvent) -> Void = { view, item, event in
        view.beginDraggingSession(with: [item], event: event, source: view)
    }

    /// 位置が選択範囲の中か（原版 IsCurrentPositionSelected）
    func isInsideSelection(_ position: EditorPosition) -> Bool {
        guard let selection else { return false }
        return !Self.less(position, selection.from) && Self.less(position, selection.to)
    }

    /// ここを押したら選択範囲のドラッグになるか（マウスカーソルの形も同じ決まり）
    func canDragSelection(from point: NSPoint) -> Bool {
        Self.usesTextDragSource && selection != nil && !isBoxSelection &&
            point.x >= textAreaLeft - charWidth &&	// 原版：行選択エリア（行番号）からは普通の選択
            isInsideSelection(position(at: point))
    }

    /// マウスを押したとき：選択範囲の中ならドラッグの準備（離したら選択をやめてそこへキャレット）
    func beginTextDragIfNeeded(_ event: NSEvent) -> Bool {
        let point = convert(event.locationInWindow, from: nil)
        guard event.clickCount == 1, event.modifierFlags.intersection([.shift, .option, .command]).isEmpty,
              canDragSelection(from: point) else { return false }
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
        let whole = NSRect(x: textAreaLeft, y: top, width: max(1, visibleRect.maxX - textAreaLeft), height: lineHeight * CGFloat(rows.count))
        // 第 8 次全面测试（A8）：絵は見えている所だけ（全部描くと 1000 行で約 210 MB。行数の分だけメモリーを使っていた）
        let frame = Self.dragImageFrame(whole, visible: visibleRect, around: point, lineHeight: lineHeight)
        item.setDraggingFrame(frame, contents: dragImage(frame))
        Self.startDrag(self, item, event)
        return true
    }

    /// ドラッグせずに離した：選択をやめて押した所へキャレット（原版 DragDetect が偽のとき）
    func endPendingTextDrag(at point: NSPoint) -> Bool {
        guard pendingTextDrag != nil else { return false }
        pendingTextDrag = nil
        clearSelection()
        mouseTracking = true
        beginMouseSelection(at: point, flags: [], selectsRow: false)
        mouseTracking = false
        selectionAnchor = nil
        return true
    }

    /// ドラッグの絵にする範囲：選択範囲のうち見えている所（押した所は見えているので、ふつうは空にならない）
    static func dragImageFrame(_ whole: NSRect, visible: NSRect, around point: NSPoint, lineHeight: CGFloat) -> NSRect {
        let shown = whole.intersection(visible)
        return shown.width >= 1 && shown.height >= 1 ? shown : NSRect(x: point.x, y: point.y, width: 1, height: max(1, lineHeight))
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

    /// ほかの文書へ移動したとき：元の選択範囲を消す（同じ文書の中の移動は moveText で消す）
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
        if move, let source, source.document === document, source.selection != nil {
            return moveText(text, to: at, from: source)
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

    /// 同じ文書の中の移動。source は選択範囲のある画面（自分か、分割したほかのペイン）。消すのと入れるのを 1 回の操作にする。
    /// 第 7 次全面重测（S15）：ほかのペインからの移動も、ここで元の選択範囲を消す。入れた後に draggingSession(endedAt:) で消すと、
    /// 入れた分だけ位置がずれて別の文字が消えていた
    func moveText(_ text: String, to at: EditorPosition, from source: EditorTextView) -> Bool {
        // 選択範囲の中へ落としたら何もしない（原版）
        guard let selection = source.selection, !source.isInsideSelection(at), !Self.same(at, selection.to) else { return false }
        source.textDragMovedInside = true
        var end = EditorPosition()
        document.beginEdit()
        document.delete(selection)
        let start = Self.shifted(at, removing: selection)
        document.replace(EditorRange(from: start, to: start), with: text, newEnd: &end)
        document.endEdit()
        if source !== self {
            // 元のペインのカーソルは消した所に残す（入れた所へ動かすと、そのペインが入れた所までスクロールしてしまう）
            source.clearSelection()
            source.setCaret(Self.shifted(selection.from, inserting: EditorRange(from: start, to: end)))
            window?.makeFirstResponder(self)
        }
        clearSelection()
        textChanged()
        setSelection(from: start, to: end)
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

    /// range に文字を入れた後の position の位置
    static func shifted(_ position: EditorPosition, inserting range: EditorRange) -> EditorPosition {
        guard less(range.from, position) else { return position }
        if position.line == range.from.line {
            return EditorPosition(line: range.to.line, column: range.to.column + (position.column - range.from.column))
        }
        return EditorPosition(line: position.line + (range.to.line - range.from.line), column: position.column)
    }

    /// ドロップする位置の縦線
    func drawTextDropIndicator() {
        guard let position = textDropPosition else { return }
        let c = rowAndIndex(of: position)
        let x = displayX(row: c.row, index: c.index)
        NSColor.textColor.setFill()
        NSRect(x: x, y: lineTop(c.row), width: 2, height: lineHeight).fillPixels()
    }
}
