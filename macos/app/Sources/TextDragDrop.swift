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
    static var usesTextDragDrop: Bool { Ini.cachedCommonBool("bUseOLE_DragDrop") }
    static var usesTextDragSource: Bool { usesTextDragDrop && Ini.cachedCommonBool("bUseOLE_DropSource") }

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
        guard Self.usesTextDragSource, point.x >= textAreaLeft - charWidth else { return false }	// 原版：行選択エリア（行番号）からは普通の選択
        if let box = validBoxRange {	// 第 8 次全面测试（D30）：矩形選択も
            let row = rowIndex(atY: point.y), x = point.x - textOriginX
            return !isBelowText(point) && row >= box.top && row <= box.bottom && x >= CGFloat(box.left) && x < CGFloat(box.right)
        }
        return selection != nil && !isBoxSelection && isInsideSelection(position(at: point))
    }

    /// マウスを押したとき：選択範囲の中ならドラッグの準備（離したら選択をやめてそこへキャレット）
    func beginTextDragIfNeeded(_ event: NSEvent) -> Bool {
        let point = convert(event.locationInWindow, from: nil)
        // ⌥ は先に押していても、ドラッグ（複写）になる：原版は選択範囲の中かどうかを、Alt（矩形選択）より先に見る
        guard event.clickCount == 1, event.modifierFlags.intersection([.shift, .command]).isEmpty,
              canDragSelection(from: point) else { return false }
        window?.makeFirstResponder(self)
        pendingTextDrag = point
        mouseSelectUnit = .none	// 途中で選択が消えて（自動の再読み込み）ドラッグにならなかったとき、前の単位で選び始めない（D80）
        return true
    }

    /// ドラッグ：少し動いたら選択範囲をドラッグする
    func continueTextDrag(_ event: NSEvent) -> Bool {
        guard let start = pendingTextDrag else { return false }
        let point = convert(event.locationInWindow, from: nil)
        guard hypot(point.x - start.x, point.y - start.y) >= 3 else { return true }
        pendingTextDrag = nil
        let item: NSDraggingItem, whole: NSRect
        if let box = validBoxRange {
            item = NSDraggingItem(pasteboardWriter: Self.dragWriter(document.boxText(box), box: true))
            whole = NSRect(x: textOriginX + CGFloat(box.left), y: lineTop(box.top), width: CGFloat(max(1, box.right - box.left)),
                           height: lineHeight * CGFloat(box.bottom - box.top + 1))
        } else {
            guard let selection else { return true }
            item = NSDraggingItem(pasteboardWriter: Self.dragWriter(document.text(in: selection), box: false))
            let rows = rowAndIndex(of: selection.from).row...rowAndIndex(of: selection.to).row
            whole = NSRect(x: textAreaLeft, y: lineTop(rows.lowerBound), width: max(1, visibleRect.maxX - textAreaLeft),
                           height: lineHeight * CGFloat(rows.count))
        }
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
        guard operation == .move, !textDragMovedInside, isDocumentEditable else { return }
        if let box = validBoxRange {
            deleteBoxSelection(box)
            return
        }
        guard let selection else { return }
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
              sender.draggingPasteboard.availableType(from: [.string]) != nil else {	// 中身は落としたときに読む（動かすたびに読むと、大きな文字では動きが止まる）
            textDropPosition = nil
            return []
        }
        let point = convert(sender.draggingLocation, from: nil)
        textDropBoxPoint = Self.hasBoxText(sender.draggingPasteboard) ? boxPoint(at: point) : nil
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

    /// ドラッグされてきた文字は矩形か（原版 m_bDragBoxData）
    static func hasBoxText(_ pasteboard: NSPasteboard) -> Bool { pasteboard.types?.contains(columnSelectType) == true }

    /// 文字をドロップした（原版 CEditView::Drop）
    func performTextDrop(_ sender: NSDraggingInfo) -> Bool {
        defer { textDropBoxPoint = nil; textDropPosition = nil }
        guard Self.usesTextDragDrop, isDocumentEditable, !hasMarkedText(),
              let text = Self.text(on: sender.draggingPasteboard) else { return false }
        document.setUndoCaret(caret)	// 作業中でないペインに落としたときも、取り消したらこのペインのカーソルへ（第 8 次全面测试 D39）
        let point = convert(sender.draggingLocation, from: nil)
        let source = sender.draggingSource as? EditorTextView
        let move = source != nil && !NSEvent.modifierFlags.contains(.option) && sender.draggingSourceOperationMask.contains(.move)
        let here = source?.document === document ? source : nil	// 同じ文書の中のドラッグ
        if Self.hasBoxText(sender.draggingPasteboard) { return performBoxDrop(text, at: boxPoint(at: point), from: here, move: move) }
        let at = position(at: point)
        if move, let here, here.selection != nil { return moveText(text, to: at, from: here) }
        // 複写も、選択範囲の中へ落としたら何もしない（ちょうど両端なら入れる。原版 IsCurrentPositionSelected。第 8 次全面测试 D28）
        if let selection = here?.selection, Self.less(selection.from, at), Self.less(at, selection.to) { return false }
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

    /// 矩形の文字をドロップした（原版 CEditView::Drop の bBoxData：矩形貼り付け。第 8 次全面测试 D30）。source：同じ文書の中のドラッグ元
    private func performBoxDrop(_ text: String, at point: BoxPoint, from source: EditorTextView?, move: Bool) -> Bool {
        let drop = EditorLayoutPosition(line: point.row, x: Int(point.x))
        if let source, let box = source.validBoxRange {
            // 元の矩形の中へは何もしない（移動は両端も、複写は両端なら入れる。原版 IsCurrentPositionSelected）
            if drop.line >= box.top && drop.line <= box.bottom
                && (move ? drop.x >= box.left && drop.x <= box.right : drop.x > box.left && drop.x < box.right) { return false }
            if move {
                moveBoxText(text, of: box, to: drop, from: source)
                return true
            }
        }
        clearSelection()
        setCaretLayout(drop)
        insertBoxText(text)
        window?.makeFirstResponder(self)
        return true
    }

    /// 矩形の文字を同じ文書の中で動かす。消すのと貼るのを 1 回の操作にする。キャレットは落とした所、選択はなし（原版）。
    /// 原版は後ろへ動かすとき、貼ってから元の場所を消す。落とした所が元の矩形の桁の中で行が一部だけ重なるときや、折り返した行では、
    /// 消す場所がずれて別の文字が消えることがあるので、先に消して、落とした所の文字の位置（消した分だけ動いた所）に貼る
    private func moveBoxText(_ text: String, of box: EditorBoxRange, to drop: EditorLayoutPosition, from source: EditorTextView) {
        if pastesBeforeDeleting(box, at: drop) {
            source.textDragMovedInside = true
            document.beginEdit()
            document.appendMoveCaret(source.caretLogicRaw)
            source.clearSelection()
            clearSelection()
            document.pasteBox(text, at: drop)
            _ = document.deleteBox(box)
            finishBoxCommand(caretAt: drop)
            document.endEdit()
            window?.makeFirstResponder(self)
            return
        }
        let removed = text.components(separatedBy: "\r\n").map(\.utf16.count)	// 各行で消える文字
        let start = row(drop.line).start, at = document.logicPosition(of: drop), beyond = isBeyondLineEnd(drop)
        let isRight = drop.line >= box.top && drop.line <= box.bottom && drop.x >= box.right	// 元の矩形と同じ行の、矩形より右
        var above = 0	// 折り返した行：同じ論理行の、上の行で消える文字
        for r in box.top..<max(box.top, min(box.bottom + 1, drop.line)) where row(r).isLayoutLine && row(r).start.line == start.line {
            above += removed[r - box.top]
        }
        let shift = above + (isRight ? removed[drop.line - box.top] : 0)
        source.textDragMovedInside = true
        document.beginEdit()
        document.appendMoveCaret(source.caretLogicRaw)
        source.clearSelection()
        clearSelection()
        _ = document.deleteBox(box)
        var place = EditorLayoutPosition(line: document.layoutPosition(of: EditorPosition(line: start.line, column: start.column - above)).line, x: drop.x)
        if beyond {
            if isRight { place.x -= box.right - box.left }
        } else if shift > 0 {
            place = document.layoutPosition(of: EditorPosition(line: at.line, column: at.column - shift))
        }
        document.pasteBox(text, at: place)
        finishBoxCommand(caretAt: place.line == drop.line ? drop : place)
        document.endEdit()
        window?.makeFirstResponder(self)
    }

    /// 元の矩形と一部の行が重なる、矩形より右へ動かすとき：原版と同じ順番（貼ってから消す）にすると、重ならない行は落とした桁のままになる。
    /// 折り返しが関わらない（貼っても行の数え方が変わらない）ときだけ
    private func pastesBeforeDeleting(_ box: EditorBoxRange, at drop: EditorLayoutPosition) -> Bool {
        let last = drop.line + box.bottom - box.top	// 貼る最後の行
        guard drop.x >= box.right, drop.line <= box.bottom, last >= box.top else { return false }
        let limit = layoutWrapColumns * Int(charWidth), pasted = box.right - box.left + 2 * Int(charWidth)
        for r in min(drop.line, box.top)...max(last, box.bottom) where r < document.layoutLineCount {
            let line = document.layoutLine(at: r)
            if line.start.column > 0 || (r + 1 < document.layoutLineCount && document.layoutLine(at: r + 1).start.line == line.start.line) { return false }
            if max(Int(row(r).xs.last ?? 0), drop.x) + pasted > limit { return false }
        }
        // 落とした桁が、矩形の右端より左から始まる TAB・全角の途中の行：文字はその前に入るので、後で一緒に消えてしまう
        for r in drop.line...last where r < document.layoutLineCount {
            let at = EditorLayoutPosition(line: r, x: drop.x)
            if !isBeyondLineEnd(at), document.layoutPosition(of: document.logicPosition(of: at)).x < box.right { return false }
        }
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
        let row = textDropBoxPoint?.row ?? c.row
        let x = textDropBoxPoint.map { textOriginX + $0.x } ?? displayX(row: c.row, index: c.index)
        NSColor.textColor.setFill()
        NSRect(x: x, y: lineTop(row), width: 2, height: lineHeight).fillPixels()
    }
}
