// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge

/// 第 91 步：レイアウトの変更（折り返し方法・折り返し桁・TAB 幅・タイプ）の前後でキャレット・選択・表示の先頭の行を保つ
/// （原版 CEditWnd::ChangeLayoutParam・CEditDoc::OnChangeSetting の SavePhysPosOfAllView → RestorePhysPosOfAllView）。
/// 変える前にレイアウトの位置を論理の位置（行末より右・TAB の途中ははみ出した量も。LayoutToLogicEx）にして、
/// 変えた後にその論理の位置のレイアウトの位置（LogicToLayoutEx）に戻す。
extension EditorTextView {
    /// 変える前に覚えておくもの（原版 pptPosArray の 6 点：表示の先頭・選択の起点・選択の 2 点・キャレット）
    struct SavedLayoutPositions {
        /// 表示の先頭のレイアウト行の真ん中の論理の位置（原版 nLineCenter）
        var top: EditorLogicPositionEx
        var caret: EditorLogicPositionEx
        /// 普通の選択の起点
        var anchor: EditorLogicPositionEx?
        /// 矩形選択の 2 点
        var box: (anchor: EditorLogicPositionEx, end: EditorLogicPositionEx)?
        var selectingLock: Bool
        var emptySelectionKept: Bool
        var lockedSelectionCleared: Bool
        var boxSelectionCleared: Bool
        /// すべて選択の終わり・ロック中の検索の後の選択（論理の位置なのでレイアウトが変わってもそのまま。原版 m_sSelect の 2 点）
        var selectAllEnd: EditorPosition?
        var lockSearchSelection: EditorRange?
        /// 選択の起点の範囲（原版 m_sSelectBgn。第 8 次全面测试 B18）
        var selectionBase: EditorRange?
    }

    /// 同じ文書を表示している（分割した）ペイン。原版は全部のビューの位置を保つ
    private var layoutChangeViews: [EditorTextView] {
        guard let panes = paneController?.panes, !panes.isEmpty else { return [self] }
        return panes.contains(where: { $0 === self }) ? panes : [self] + panes
    }

    /// レイアウトを変える。body がレイアウトを変えたら（true を返したら）全部のペインの位置を戻す。body の値を返す
    @discardableResult
    /// - Parameter progress: 大きい文書は進捗とキャンセルの小さい窓口を出す（性能第 5 步。メニュー・マクロからの変更。
    ///   窓口の大きさを変えている途中の折り返しは出さない：ドラッグの途中で入力を取り出せない）。
    ///   キャンセルすると元の折り返しに戻して false
    func changeLayout(progress: Bool = false, _ body: () -> Bool) -> Bool {
        let views = layoutChangeViews
        let saved = views.map { $0.saveLayoutPositions() }
        let changed: Bool
        if progress {
            let panel = LongOperationProgress(title: window?.title ?? "", cancellable: true, policy: .panelOnly, parent: window)
            changed = document.withProgress(panel, body)
        } else {
            changed = body()
        }
        guard changed else { return false }
        for (view, positions) in zip(views, saved) {
            view.restoreLayoutPositions(positions)
        }
        document.setUndoCaret((paneController?.textView ?? self).caret)	// 最後に戻したペインではなく、作業中のペインのカーソル（第 8 次全面测试 D39）
        paneController?.paneArea.miniMap?.refresh()	// ミニマップも新しいレイアウトで（restore はキャッシュを消してから描くので paneContentDidChange を通らない）
        return true
    }

    /// 今の位置を論理の位置にして覚える（原版 SavePhysPosOfAllView）。フォントが変わるときは、変わる前に覚えたもの
    func saveLayoutPositions() -> SavedLayoutPositions {
        if let saved = positionsBeforeFontChange { return saved }
        // 隠れたペイン（分割をやめたとき。この後、残るペインへ表示位置を写す）の visibleRect は空なので、クリップビューの位置から
        let topRow = topRowBeforeResize ?? enclosingScrollView.map { rowIndex(atY: $0.contentView.bounds.minY + lineHeight / 2) } ?? topVisibleRow
        var top = EditorLogicPositionEx(position: EditorPosition(line: 0, column: 0), ext: 0, haba: max(1, document.charWidth))
        if topRow < document.layoutLineCount {
            let line = document.layoutLine(at: topRow)
            top.position = EditorPosition(line: line.start.line, column: line.start.column + line.length / 2)
        }
        var anchor: EditorLogicPositionEx?
        var box: (anchor: EditorLogicPositionEx, end: EditorLogicPositionEx)?
        if isBoxSelection {
            box = (document.logicPositionEx(of: EditorLayoutPosition(line: boxAnchor.row, x: Int(boxAnchor.x))),
                   document.logicPositionEx(of: EditorLayoutPosition(line: boxEnd.row, x: Int(boxEnd.x))))
        } else if let a = selectionAnchorLayoutPosition {
            anchor = document.logicPositionEx(of: a)
        }
        return SavedLayoutPositions(top: top, caret: document.logicPositionEx(of: caretLayout), anchor: anchor, box: box,
                                    selectingLock: selectingLock, emptySelectionKept: emptySelectionKept,
                                    lockedSelectionCleared: lockedSelectionCleared, boxSelectionCleared: boxSelectionCleared,
                                    selectAllEnd: isBoxSelection ? nil : selectAllEnd, lockSearchSelection: validLockSearchSelection,
                                    selectionBase: isBoxSelection ? nil : selectionBase)
    }

    /// 新しいレイアウトで覚えた位置に戻す（原版 RestorePhysPosOfAllView）。キャレットへはスクロールせず、表示の先頭は覚えた行
    func restoreLayoutPositions(_ saved: SavedLayoutPositions) {
        positionsBeforeFontChange = nil
        let suppressed = suppressCaretScroll
        suppressCaretScroll = true
        defer { suppressCaretScroll = suppressed }
        otherPaneDidChangeContent()	// 行のキャッシュを消して新しい設定を読む
        let topRow = document.layoutPosition(ofEx: saved.top).line
        let caretAt = document.layoutPosition(ofEx: saved.caret)
        extendingSelection = true
        setCaretLayout(caretAt)
        extendingSelection = false
        preferredX = nil	// 原版 m_nCaretPosX_Prev = キャレットの X
        if let box = saved.box {
            let a = document.layoutPosition(ofEx: box.anchor)
            let e = document.layoutPosition(ofEx: box.end)
            selectionAnchor = nil
            isBoxSelection = true
            boxAnchor = BoxPoint(row: a.line, x: CGFloat(a.x))
            boxEnd = BoxPoint(row: e.line, x: CGFloat(e.x))
            boxSelectionCleared = saved.boxSelectionCleared
        } else if let anchor = saved.anchor {
            let a = document.layoutPosition(ofEx: anchor)
            isBoxSelection = false
            selectionAnchor = clamped(anchor.position)
            // 行末より右・TAB の途中はレイアウトの位置のまま（原版 m_sSelectBgn はレイアウトの位置）
            if anchor.ext > 0 { selectionAnchorLayout = a }
            emptySelectionKept = saved.emptySelectionKept
            lockedSelectionCleared = saved.lockedSelectionCleared
            selectAllEnd = saved.selectAllEnd.map(clamped)
            if let range = saved.lockSearchSelection { lockSearchSelection = range }
            selectionBase = saved.selectionBase
        } else {
            selectionAnchor = nil
            isBoxSelection = false
        }
        selectingLock = saved.selectingLock
        contentDidChange(keepCaches: true)
        if window != nil {	// 窓口に入っていないビュー（隠れたペイン等）はスクロールしない
            scrollRow(toTop: topRow)
            adjustHorizontalScroll()	// 原版 ChangeLayoutParam の最後の AdjustScrollBars
        }
        needsDisplay = true
    }

    /// 第 5 次全面重测 NG-2：横スクロールの位置を原版 CEditView::AdjustScrollBars・ScrollAtH の決まりに合わせる。
    /// 本文の幅（表示域の幅 − 行番号）に右端（GetRightEdgeForScrollBar）が収まるなら横スクロールは要らないので左端（0）へ。
    /// 収まらないときは、右端＋ぶら下げ余白が表示域の右に来るところより右へは行かない
    func adjustHorizontalScroll() {
        guard let limit = horizontalScrollLimit, visibleRect.minX > limit else { return }
        scroll(NSPoint(x: limit, y: visibleRect.minY))
        needsDisplay = true
    }

    /// 横スクロールの右の限り（adjustHorizontalScroll の決まり）。窓口に入っていないとき nil
    var horizontalScrollLimit: CGFloat? {
        guard window != nil, !isMiniMapRenderer, enclosingScrollView != nil else { return nil }
        let visible = visibleRect
        guard visible.width.isFinite, visible.width > 0 else { return nil }
        let right = CGFloat(document.rightEdgeForScrollBar(extraRight: horizontalScrollExtraRight))
        let viewWidth = visible.width - textOriginX
        return viewWidth >= right ? 0 : max(0, textOriginX + right + CGFloat(document.wrapOverhang) - visible.width)
    }

    /// 折り返さないときの右端に足すもの（原版 GetRightEdgeForScrollBar：選択範囲の右端、フリーカーソルモードのキャレット）
    private var horizontalScrollExtraRight: Int {
        var extra = 0
        if isBoxSelection {
            extra = max(Int(boxAnchor.x), Int(boxEnd.x))
        } else if let anchor = selectionAnchorLayoutPosition, hasSelection {
            extra = max(anchor.x, caretLayout.x)
        }
        if isFreeCursorMode { extra = max(extra, caretLayout.x) }
        return extra
    }
}
