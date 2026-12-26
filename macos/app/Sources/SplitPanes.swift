// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge

/// 窓口に一つのもの（原版 CEditWnd が持つ検索・置換・アウトライン・Grep の対話框、文字カウント方法）。
/// 第 60 步：分割したペインは全部同じものを使う。対話框の相手（view）は作業中のペインに付け替える
final class EditorWindowShared {
    /// 窓口。印刷プレビュー中は編集画面が窓から外れていて view.window が nil なので、ここから探す
    weak var controller: EditorWindowController?
    var selectCountMode = 0
    var findPanel: FindPanelController?
    var replacePanel: ReplacePanelController?
    var outlinePanel: OutlineWindowController?
    var outlineChangingLayout = false
    let grepDialogState = GrepDialogState()
    let grepReplaceDialogState = GrepDialogState()

    /// 窓口と一緒に隠れている対話框（検索・置換・アウトライン）
    private(set) var panelsHiddenWithWindow: [NSWindow] = []

    /// 開いているモードレスの対話框
    private var visiblePanels: [NSWindow] {
        [findPanel?.window, replacePanel?.window, outlinePanel?.window].compactMap { $0 }
            .filter { $0.isVisible && $0 !== controller?.window }
    }

    /// 窓口が隠れた（ほかのタブに替えた）・最小化する：対話框も隠す（原版 MYWM_SHOWOWNEDPOPUPS の ShowOwnedPopups。
    /// 第 8 次全面测试 B17：前は残ったままで、「すべて置換」が見えないファイルを書き換えた）
    func hidePanelsWithWindow() {
        let panels = visiblePanels
        panelsHiddenWithWindow += panels
        panels.forEach { $0.orderOut(nil) }
    }

    /// 窓口がまた見えた：一緒に隠した対話框を出す（入力の対象は変えない）。
    /// 隠れている間に閉じたもの（ほかの窓口でアウトラインの配置を替えたとき等。配置は同期する）は出さない
    func showPanelsWithWindow() {
        let panels = panelsHiddenWithWindow
        panelsHiddenWithWindow = []
        let used = [findPanel?.window, replacePanel?.window, outlinePanel?.window]
        for panel in panels where used.contains(where: { $0 === panel }) { panel.orderFront(nil) }
    }
}

/// 窓口の分割（计划第 60 步。原版 CSplitterWnd の DoSplit・VSplitOnOff・HSplitOnOff・VHSplitOnOff）。
///
/// ペインの番号は原版と同じ：0 左上、1 右上、2 左下、3 右下。位置は入れ物（ミニマップを除く）の左上からの点。
/// 窓口なしで単体テストできるように、決まりだけをここに置く（ペインを動かすのは EditorWindowController）。
struct SplitState: Equatable {
    /// 分割行数・分割桁数（原版 m_nAllSplitRows・m_nAllSplitCols）
    var rows = 1
    var cols = 1
    /// 上下の分割位置（原版 m_nVSplitPos：上のペインの高さ）・左右の分割位置（m_nHSplitPos：左のペインの幅）
    var vPos: CGFloat = 0
    var hPos: CGFloat = 0
    /// 作業中のペイン（原版 m_nActivePane）
    var activePane = 0

    /// 分割バーの太さ（原版 SPLITTER_FRAME_WIDTH = 3）とつかめる余白（SPLITTER_MARGIN = 2）
    static let frameWidth: CGFloat = 3
    static let margin: CGFloat = 2
    /// これより端に近い分割はしない（原版 nLimit = 32）
    static let limit: CGFloat = 32

    /// DoSplit の後にすること
    struct Plan: Equatable {
        /// ペインの表示状態を写す（原版 CopyViewStatus。from の状態を to へ）。順番どおりに
        var copies: [Copy] = []
        /// 上下に分割したとき：下のペインの表示の先頭を上のペインの表示の下に（原版 YAZAKI の SetViewTopLine）
        var bottomBelowTop = false
        /// 上下に分割したとき：下のペインの表示の先頭よりキャレットが下なら下のペインを作業中に（原版 2007.10.01 ryoji）
        var chooseActiveByCaret = false
        /// 新しい作業中のペイン
        var activePane = 0
    }

    struct Copy: Equatable {
        let from: Int
        let to: Int
    }

    /// 見えているペイン（番号の順。左上・右上・左下・右下）
    var visiblePanes: [Int] { (0 ..< 4).filter(isVisible) }

    /// ペインが見えているか（原版 IsEnablePane）
    func isVisible(_ pane: Int) -> Bool {
        switch pane {
        case 0: return true
        case 1: return cols > 1
        case 2: return rows > 1
        case 3: return rows > 1 && cols > 1
        default: return false
        }
    }

    /// 分割する（原版 DoSplit）。horizontal は左右の分割位置、vertical は上下の分割位置、0 は分割しない。
    /// 両方 -1 は今の位置で（原版の MYWM_DOSPLIT 以外の呼び方）。size は入れ物の大きさ
    mutating func doSplit(horizontal h0: CGFloat, vertical v0: CGFloat, size: NSSize) -> Plan {
        var h = h0, v = v0
        if h == -1 && v == -1 {
            v = vPos
            h = hPos
        }
        var hUp = false, vUp = false
        if h < Self.limit {
            if h > 0 { hUp = true }
            h = 0
        }
        if h > size.width - Self.limit * 2 { h = 0 }
        if v < Self.limit {
            if v > 0 { vUp = true }
            v = 0
        }
        if v > size.height - Self.limit * 2 { v = 0 }
        let oldRows = rows, oldCols = cols
        vPos = v
        hPos = h
        var plan = Plan()
        func copy(_ from: Int, _ to: Int) { plan.copies.append(Copy(from: from, to: to)) }
        if v == 0 && h == 0 {
            rows = 1
            cols = 1
            if oldRows == 1 && oldCols == 1 {
            } else if oldRows > 1 && oldCols == 1 {
                if vUp { copy(2, 0) } else if activePane != 0 { copy(activePane, 0) }
            } else if oldRows == 1 && oldCols > 1 {
                if hUp { copy(1, 0) } else if activePane != 0 { copy(activePane, 0) }
            } else {
                if !vUp && !hUp {
                    if activePane != 0 { copy(activePane, 0) }
                } else if vUp && !hUp {
                    copy(2, 0)
                } else if !vUp && hUp {
                    copy(1, 0)
                } else {
                    copy(3, 0)
                }
            }
            plan.activePane = 0
        } else if v > 0 && h == 0 {
            rows = 2
            cols = 1
            if oldRows == 1 && oldCols == 1 {
                copy(0, 2)	// 上下に分割したとき
                plan.bottomBelowTop = true
            } else if oldRows > 1 && oldCols > 1 {
                if hUp {
                    copy(1, 0)
                    copy(3, 2)
                } else if activePane != 0 && activePane != 2 {
                    copy(1, 0)
                    copy(3, 2)
                }
            }
            if activePane == 0 || activePane == 1 {
                plan.activePane = 0
                plan.chooseActiveByCaret = oldRows == 1 && oldCols == 1
            } else {
                plan.activePane = 2
            }
        } else if v == 0 && h > 0 {
            rows = 1
            cols = 2
            if oldRows == 1 && oldCols == 1 {
                copy(0, 1)
            } else if oldRows > 1 && oldCols > 1 {
                if vUp {
                    copy(2, 0)
                    copy(3, 1)
                } else if activePane != 0 && activePane != 1 {
                    copy(2, 0)
                    copy(3, 1)
                }
            }
            plan.activePane = activePane == 0 || activePane == 2 ? 0 : 1
        } else {
            rows = 2
            cols = 2
            if oldRows == 1 && oldCols == 1 {
                copy(0, 1)
                copy(0, 2)
                copy(0, 3)
            } else if oldRows > 1 && oldCols == 1 {
                copy(0, 1)
                copy(2, 3)
            } else if oldRows == 1 && oldCols > 1 {
                copy(0, 2)
                copy(1, 3)
            }
            plan.activePane = activePane
        }
        activePane = plan.activePane
        return plan
    }

    /// 上下に分割／分割解除（原版 VSplitOnOff）
    mutating func toggleVertical(size: NSSize) -> Plan {
        if rows == 1 && cols == 1 { return doSplit(horizontal: 0, vertical: (size.height / 2).rounded(.down), size: size) }
        if rows == 1 && cols > 1 { return doSplit(horizontal: hPos, vertical: (size.height / 2).rounded(.down), size: size) }
        if rows > 1 && cols == 1 { return doSplit(horizontal: 0, vertical: 0, size: size) }
        return doSplit(horizontal: hPos, vertical: 0, size: size)
    }

    /// 左右に分割／分割解除（原版 HSplitOnOff）
    mutating func toggleHorizontal(size: NSSize) -> Plan {
        if rows == 1 && cols == 1 { return doSplit(horizontal: (size.width / 2).rounded(.down), vertical: 0, size: size) }
        if rows == 1 && cols > 1 { return doSplit(horizontal: 0, vertical: 0, size: size) }
        if rows > 1 && cols == 1 { return doSplit(horizontal: (size.width / 2).rounded(.down), vertical: vPos, size: size) }
        return doSplit(horizontal: 0, vertical: vPos, size: size)
    }

    /// 縦横に分割／分割解除（原版 VHSplitOnOff）
    mutating func toggleBoth(size: NSSize) -> Plan {
        if rows > 1 && cols > 1 { return doSplit(horizontal: 0, vertical: 0, size: size) }
        let y = rows == 1 ? (size.height / 2).rounded(.down) : vPos
        let x = cols == 1 ? (size.width / 2).rounded(.down) : hPos
        return doSplit(horizontal: x, vertical: y, size: size)
    }

    /// ペインの場所（原版 CSplitterWnd::OnSize。上が 0 の座標）。見えないペインは nil
    func frame(of pane: Int, in size: NSSize) -> NSRect? {
        guard isVisible(pane) else { return nil }
        let fw = Self.frameWidth
        let left = cols > 1 ? hPos : size.width
        let top = rows > 1 ? vPos : size.height
        let x = pane == 1 || pane == 3 ? hPos + fw : 0
        let y = pane == 2 || pane == 3 ? vPos + fw : 0
        let width = pane == 1 || pane == 3 ? size.width - (hPos + fw) : left
        let height = pane == 2 || pane == 3 ? size.height - (vPos + fw) : top
        return NSRect(x: x, y: y, width: max(0, width), height: max(0, height))
    }

    /// 分割バーへのヒットテスト（原版 HitTestSplitter）：0 なし、1 上下の分割バー、2 左右の分割バー、3 交わるところ
    func hitTest(_ point: NSPoint) -> Int {
        let fw = Self.frameWidth, m = Self.margin
        let onV = vPos - m < point.y && point.y < vPos + fw + m
        let onH = hPos - m < point.x && point.x < hPos + fw + m
        switch (rows, cols) {
        case (1, 1): return 0
        case (2, 1): return onV ? 1 : 0
        case (1, 2): return onH ? 2 : 0
        default:
            if onV && onH { return 3 }
            if onV { return 1 }
            if onH { return 2 }
            return 0
        }
    }
}

/// ペインとミニマップの入れ物（原版 CSplitterWnd と、その右のミニマップ CEditWnd::m_cMiniMapView）。
/// 分割バー（3 点の隙間）をドラッグすると分割位置が変わる。端（32 点）まで動かすと分割をやめる。ダブルクリックでもやめる
final class EditorPaneArea: NSView {
    weak var controller: EditorWindowController?
    /// ペインのスクロールビュー（番号は SplitState と同じ）。分割したときに作る
    private(set) var scrollViews: [NSScrollView]
    /// ミニマップ（MiniMap.swift。表示していないとき nil）
    var miniMap: MiniMapScrollView? {
        didSet {
            if oldValue !== miniMap { oldValue?.removeFromSuperview() }
            if let miniMap, miniMap.superview !== self { addSubview(miniMap) }
            arrange()
        }
    }
    /// ドラッグ中の分割バー（原版 m_bDragging：1 上下、2 左右、3 両方）と位置
    private(set) var dragging = 0
    private(set) var dragPoint = NSPoint.zero
    private let tracker = NSView()

    init(first: NSScrollView) {
        scrollViews = [first]
        super.init(frame: first.frame)
        addSubview(first)
        tracker.wantsLayer = true
        tracker.layer?.backgroundColor = NSColor.gray.withAlphaComponent(0.5).cgColor
        tracker.isHidden = true
        setAccessibilityIdentifier("EditorPaneArea")
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override var isFlipped: Bool { true }

    /// 分割バーは窓口が作業中でなくても一度でつかめる（原版の分割バーも最初のクリックで動く）
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }

    /// 界面测试の診断用：最後の分割バーの操作（失敗したときの手がかり）
    private var draggedCount = 0
    private(set) var lastMouseNote = "" {
        didSet { setAccessibilityValue(lastMouseNote) }
    }

    func addPane(_ scrollView: NSScrollView) {
        scrollViews.append(scrollView)
        addSubview(scrollView, positioned: .below, relativeTo: miniMap)
    }

    /// 分割の入れ物の大きさ（ミニマップを除く。原版 CSplitterWnd のクライアント領域）
    var splitterSize: NSSize {
        NSSize(width: max(0, bounds.width - (miniMap?.frame.width ?? 0)), height: bounds.height)
    }

    override func resizeSubviews(withOldSize oldSize: NSSize) {
        arrange()
    }

    override func layout() {
        super.layout()
        arrange()
    }

    /// 並べる（原版 CEditWnd::OnSize のミニマップ、CSplitterWnd::OnSize のペイン）
    func arrange() {
        var miniWidth: CGFloat = 0
        if let miniMap {
            miniWidth = min(MiniMapSettings.width, bounds.width)
            miniMap.frame = NSRect(x: bounds.width - miniWidth, y: 0, width: miniWidth, height: bounds.height)
        }
        let size = NSSize(width: max(0, bounds.width - miniWidth), height: bounds.height)
        let state = controller?.splitState ?? SplitState()
        for (index, scroll) in scrollViews.enumerated() {
            if let frame = state.frame(of: index, in: size) {
                if scroll.frame != frame { scroll.frame = frame }
                scroll.isHidden = false
            } else {
                scroll.isHidden = true
            }
        }
        needsDisplay = true
        window?.invalidateCursorRects(for: self)
    }

    // MARK: 分割バー（原版 CSplitterWnd::OnPaint：3DFACE の色）

    // 1.0.2：draw で塗ると、一色なのに窓口の大きさの絵（800×632 の 2 倍で約 8 MB）を窓口ごとに持つ。層の背景色なら要らない
    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
        }
    }

    /// 層を使わずに描くとき（cacheDisplay 等）
    override func draw(_ dirtyRect: NSRect) {
        NSColor.windowBackgroundColor.setFill()
        dirtyRect.fill()
    }

    override func resetCursorRects() {
        guard let state = controller?.splitState, state.rows > 1 || state.cols > 1 else { return }
        let size = splitterSize
        let fw = SplitState.frameWidth, m = SplitState.margin
        if state.rows > 1 {
            addCursorRect(NSRect(x: 0, y: state.vPos - m, width: size.width, height: fw + m * 2), cursor: .resizeUpDown)
        }
        if state.cols > 1 {
            addCursorRect(NSRect(x: state.hPos - m, y: 0, width: fw + m * 2, height: size.height), cursor: .resizeLeftRight)
        }
    }

    override func mouseDown(with event: NSEvent) {
        guard let controller else { return }
        let point = convert(event.locationInWindow, from: nil)
        let hit = controller.splitState.hitTest(point)
        draggedCount = 0
        lastMouseNote = "down point=\(Int(point.x)),\(Int(point.y)) hit=\(hit) vPos=\(Int(controller.splitState.vPos))"
        controller.window?.makeFirstResponder(controller.textView)	// 原版 SetFocus( GetParentHwnd() )
        guard hit != 0 else { return }
        if event.clickCount == 2 {
            // 原版 OnLButtonDblClk：その分割をやめる
            let state = controller.splitState
            switch hit {
            case 1: controller.doSplit(horizontal: state.cols == 1 ? 0 : state.hPos, vertical: 0)
            case 2: controller.doSplit(horizontal: 0, vertical: state.rows == 1 ? 0 : state.vPos)
            default: controller.doSplit(horizontal: 0, vertical: 0)
            }
            return
        }
        dragging = hit
        moveTracker(to: point)
    }

    override func mouseDragged(with event: NSEvent) {
        guard dragging != 0 else { return }
        draggedCount += 1
        moveTracker(to: convert(event.locationInWindow, from: nil))
    }

    override func mouseUp(with event: NSEvent) {
        guard dragging != 0, let controller else { lastMouseNote += " up(no drag)"; return }
        let hit = dragging
        lastMouseNote += " dragged=\(draggedCount) up y=\(Int(dragPoint.y))"
        endDrag()
        let state = controller.splitState
        // 原版 OnLButtonUp
        let y = state.rows == 1 ? 0 : dragPoint.y
        let x = state.cols == 1 ? 0 : dragPoint.x
        switch hit {
        case 1: controller.doSplit(horizontal: state.hPos, vertical: y)
        case 2: controller.doSplit(horizontal: x, vertical: state.vPos)
        default: controller.doSplit(horizontal: x, vertical: y)
        }
    }

    /// ドラッグ中の分割トラッカー（原版 DrawSplitter：幅 6 の反転の四角）。位置は入れ物の中に収める（原版 OnMouseMove）
    func moveTracker(to point: NSPoint) {
        let size = splitterSize
        let x = min(max(1, point.x), size.width - 6)
        let y = min(max(1, point.y), size.height - 6)
        dragPoint = NSPoint(x: x, y: y)
        if tracker.superview == nil { addSubview(tracker, positioned: .above, relativeTo: nil) }
        tracker.isHidden = false
        // 上下・左右の両方のときは十字。ここでは動いている方を一本ずつ（左右の線を上に重ねる）
        if dragging & 1 != 0 && dragging & 2 != 0 {
            tracker.frame = NSRect(x: 0, y: y, width: size.width, height: 6)
            crossTracker.frame = NSRect(x: x, y: 0, width: 6, height: size.height)
            if crossTracker.superview == nil { addSubview(crossTracker, positioned: .above, relativeTo: nil) }
            crossTracker.isHidden = false
        } else if dragging & 1 != 0 {
            tracker.frame = NSRect(x: 0, y: y, width: size.width, height: 6)
        } else {
            tracker.frame = NSRect(x: x, y: 0, width: 6, height: size.height)
        }
    }

    private lazy var crossTracker: NSView = {
        let view = NSView()
        view.wantsLayer = true
        view.layer?.backgroundColor = NSColor.gray.withAlphaComponent(0.5).cgColor
        return view
    }()

    func endDrag() {
        dragging = 0
        tracker.isHidden = true
        crossTracker.isHidden = true
    }

    /// 単体テスト・界面テスト用：分割バーをドラッグしたのと同じ（hit は 1 上下・2 左右・3 両方）
    func simulateDrag(hit: Int, to point: NSPoint) {
        dragging = hit
        moveTracker(to: point)
        guard let controller else { return }
        let state = controller.splitState
        endDrag()
        let y = state.rows == 1 ? 0 : dragPoint.y
        let x = state.cols == 1 ? 0 : dragPoint.x
        switch hit {
        case 1: controller.doSplit(horizontal: state.hPos, vertical: y)
        case 2: controller.doSplit(horizontal: x, vertical: state.vPos)
        default: controller.doSplit(horizontal: x, vertical: y)
        }
    }
}

extension EditorWindowController {
    /// ペインのスクロールビュー（作り方は最初のペインと同じ）
    static func makePaneScrollView(_ view: EditorTextView) -> EditorPaneScrollView {
        let scrollView = EditorPaneScrollView()	// 第 66 步：上端にルーラー
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = Ini.common.bool("bScrollBarHorz", default: true)	// 第 72 步（差異表 20）
        scrollView.documentView = view
        // 第 66 步：ルーラー（原版 CRuler。本文の上。表示はカラー「ルーラー」の表示で決まる）
        scrollView.installRuler(for: view)
        scrollView.setAccessibilityIdentifier("editorPane")	// 界面测试：ペインの見えている範囲（テキストビューの frame は文書全体の大きさ）
        return scrollView
    }

    /// ペインを使えるようにする（内容の変化の知らせ、スクロールの監視）
    func setUpPane(_ view: EditorTextView) {
        view.onChange = { [weak self] in
            (self?.document as? SakuraDocument)?.contentDidChange()
        }
        guard let clip = view.enclosingScrollView?.contentView else { return }
        clip.postsBoundsChangedNotifications = true
        paneScrollObservers.append(NotificationCenter.default.addObserver(
            forName: NSView.boundsDidChangeNotification, object: clip, queue: nil) { [weak self, weak view] _ in
                guard let self, let view else { return }
                self.paneDidScroll(view)
            })
    }

    /// 4 つのペインを作る（原版 CreateEditViewBySplit：分割するときに 4 つまで一度に）
    func createPanesForSplit() {
        guard panes.count < 4 else { return }
        let shared = panes[0].windowShared
        while panes.count < 4 {
            let view = EditorTextView(document: editorDocument)
            view.windowShared = shared
            panes.append(view)
            let scrollView = Self.makePaneScrollView(view)
            paneArea.addPane(scrollView)
            scrollView.setZoom(pinchZoom.zoom)	// 拡大しているときは新しいペインも同じ倍率
            setUpPane(view)
            view.contentDidChange()
        }
    }

    /// 分割する（原版 CSplitterWnd::DoSplit）。位置は入れ物（ミニマップを除く）の左上から
    func doSplit(horizontal: CGFloat, vertical: CGFloat) {
        if horizontal != 0 || vertical != 0 { createPanesForSplit() }
        var state = splitState
        state.activePane = activePaneIndex
        let plan = state.doSplit(horizontal: horizontal, vertical: vertical, size: paneArea.splitterSize)
        apply(state, plan)
    }

    /// 上下に分割（F_SPLIT_V）・左右に分割（F_SPLIT_H）・縦横に分割（F_SPLIT_VH）。分割中なら解除
    func toggleSplit(_ code: Int) {
        var state = splitState
        state.activePane = activePaneIndex
        let size = paneArea.splitterSize
        // 分割するときは先にペインを作る（解除のときは作らない）
        let willSplit: Bool
        switch code {
        case EditorTextView.splitVCode: willSplit = state.rows == 1
        case EditorTextView.splitHCode: willSplit = state.cols == 1
        default: willSplit = state.rows == 1 || state.cols == 1
        }
        if willSplit { createPanesForSplit() }
        let plan: SplitState.Plan
        switch code {
        case EditorTextView.splitVCode: plan = state.toggleVertical(size: size)
        case EditorTextView.splitHCode: plan = state.toggleHorizontal(size: size)
        default: plan = state.toggleBoth(size: size)
        }
        apply(state, plan)
    }

    private func apply(_ state: SplitState, _ plan: SplitState.Plan) {
        flushMacroBatches()
        // 並べ直す前の表示位置（隠れたペインの visibleRect は空になり、大きさが変わったペインは位置が動くことがあるので先に覚える）
        let oldState = splitState
        var origins = panes.map { $0.visibleRect.origin }
        let columns = editorDocument.viewSettings.wrapColumns
        // 並べる間と写す間は同期スクロールを止める（まだ並べていないペイン・隠れたペインのスクロールが、見えているペインを動かさないように。
        // 前は「右端で折り返す」で左右に分割すると、新しいペインの位置 0 に同期して先頭へ飛んでいた。第 8 次全面测试 D1）
        let wasSyncing = isSyncingScroll
        isSyncingScroll = true
        splitState = state
        paneArea.arrange()
        paneArea.layoutSubtreeIfNeeded()
        // 「右端で折り返す」で折り返しが変わった：行が変わったので、前の位置（点）ではなく、並べ直した所（論理の位置を保ってある）
        if editorDocument.viewSettings.wrapColumns != columns {
            origins = panes.map { $0.enclosingScrollView?.contentView.bounds.origin ?? .zero }
        }
        for (index, pane) in panes.enumerated() where oldState.isVisible(index) && state.isVisible(index) {
            if pane.visibleRect.origin != origins[index] { pane.scroll(origins[index]) }
        }
        for copy in plan.copies where copy.from < panes.count && copy.to < panes.count {
            panes[copy.from].copyViewStatus(to: panes[copy.to], origin: origins[copy.from])
        }
        isSyncingScroll = wasSyncing
        var active = plan.activePane
        if plan.bottomBelowTop, panes.count > 2 {
            // 原版 YAZAKI：下のペインの先頭は上のペインの表示の下
            let top = panes[0]
            let bottom = panes[2]
            bottom.scrollRow(toTop: top.topVisibleRow + top.viewRowCount)
            if plan.chooseActiveByCaret {
                active = bottom.topVisibleRow < bottom.caretRowAndIndex.row ? 2 : 0
            }
        }
        splitState.activePane = active
        setActivePane(active, focus: true)
        for (index, pane) in panes.enumerated() where state.isVisible(index) {
            pane.otherPaneDidChangeContent()
        }
        paneArea.miniMap?.refresh()
    }

    /// 作業中のペインを変える（原版 SetActivePane）。対話框の相手も付け替える
    func setActivePane(_ index: Int, focus: Bool) {
        guard index >= 0 && index < panes.count else { return }
        flushMacroBatches()
        activePaneIndex = index
        splitState.activePane = index
        let view = panes[index]
        editorDocument.setUndoCaret(view.caret)	// 次の編集を取り消した後の位置は、このペインのカーソル（第 8 次全面测试 D39）
        let shared = view.windowShared
        shared.findPanel?.view = view
        shared.replacePanel?.view = view
        shared.outlinePanel?.view = view
        toolbarView?.textView = view
        menuBarView?.textView = view
        statusBar?.textView = view
        if focus, let window, window.firstResponder !== view { window.makeFirstResponder(view) }
        paneArea.miniMap?.refresh()
    }

    /// マクロの途中で分割・作業中のペインを変える前に、ためた画面の更新を済ませる
    /// （ほかのペインのキャレット・選択を今の文書の範囲に収めてから使う）
    private func flushMacroBatches() {
        for pane in panes { pane.flushMacroBatch() }
    }

    /// ペインが入力対象になった（クリック・キー操作。原版 MYWM_SETACTIVEPANE）
    func paneBecameFirstResponder(_ view: EditorTextView) {
        guard let index = panes.firstIndex(where: { $0 === view }), index != activePaneIndex else { return }
        setActivePane(index, focus: false)
    }

    /// あるペインで文書・排版が変わった：ほかのペインとミニマップを描き直す（原版 RedrawAllViews）
    /// rowsOnly：打字・移动光标（設定は変わっていない）。ミニマップは変わった行だけ描き直す（性能第 6 步）
    func paneContentDidChange(_ source: EditorTextView, rowsOnly: Bool = false) {
        for (index, pane) in panes.enumerated() where pane !== source && splitState.isVisible(index) {
            pane.otherPaneDidChangeContent(rowsOnly: rowsOnly)
        }
        paneArea.miniMap?.refresh(rowsOnly: rowsOnly)
    }

    /// 全部のペインとミニマップを描き直す（原版 CEditWnd::Views_Redraw。行の印だけが変わったとき）
    func redrawAllPanes() {
        for (index, pane) in panes.enumerated() where splitState.isVisible(index) { pane.needsDisplay = true }
        paneArea.miniMap?.refresh()
    }

    /// ペインがスクロールした：同期スクロール（原版 SyncScrollV・SyncScrollH）とミニマップの表示範囲
    func paneDidScroll(_ view: EditorTextView) {
        view.rulerView?.needsDisplay = true	// 第 66 步：ルーラーは本文と一緒に横へスクロールする
        view.dropOverscrollIfNeeded()	// 第 97 步：最後のページより先から限りの中へ戻った
        view.redrawFixedBackgroundImage()	// 第 8 次全面测试（C36）
        guard let index = panes.firstIndex(where: { $0 === view }) else { return }
        // 隠れたペインのスクロールは同期しない（原版では隠れたペインはスクロールしない）
        if !isSyncingScroll && splitState.isVisible(index) {
            isSyncingScroll = true
            defer { isSyncingScroll = false }
            let origin = view.visibleRect.origin
            // 垂直：左右のペイン（index ^ 1）、水平：上下のペイン（index ^ 2）
            let vPartner = index ^ 1, hPartner = index ^ 2
            if Self.syncScrollV, splitState.isVisible(vPartner), vPartner < panes.count,
               let partner = panes[vPartner] as EditorTextView?, partner.visibleRect.minY != origin.y {
                partner.scroll(NSPoint(x: partner.visibleRect.minX, y: origin.y))
            }
            if Self.syncScrollH, splitState.isVisible(hPartner), hPartner < panes.count,
               let partner = panes[hPartner] as EditorTextView?, partner.visibleRect.minX != origin.x {
                partner.scroll(NSPoint(x: origin.x, y: partner.visibleRect.minY))
            }
        }
        if index == activePaneIndex { paneArea.miniMap?.pageRangeDidChange() }
    }

    /// ペインの大きさが変わった：ミニマップの表示範囲も変わる（第 8 次全面测试 C21）
    func paneDidResize(_ view: EditorTextView) {
        guard activePaneIndex < panes.count, panes[activePaneIndex] === view else { return }
        paneArea.miniMap?.pageRangeDidChange()
    }

    /// 同期スクロール中（相手のスクロールでまた同期しない）
    var isSyncingScroll: Bool {
        get { paneArea.isSyncingScroll }
        set { paneArea.isSyncingScroll = newValue }
    }

    /// 共通設定『ウィンドウ』の「分割ウィンドウの垂直・水平スクロールの同期をとる」（bSplitterWndVScroll・HScroll）
    static var syncScrollV: Bool { WindowBarSettings.isOn("bSplitterWndVScroll") }
    static var syncScrollH: Bool { WindowBarSettings.isOn("bSplitterWndHScroll") }
}

extension EditorPaneArea {
    private static var syncing = Set<ObjectIdentifier>()
    var isSyncingScroll: Bool {
        get { Self.syncing.contains(ObjectIdentifier(self)) }
        set {
            if newValue { Self.syncing.insert(ObjectIdentifier(self)) } else { Self.syncing.remove(ObjectIdentifier(self)) }
        }
    }
}

extension EditorTextView {
    /// 上下に分割・左右に分割・縦横に分割（Funccode_x.hsrc）
    static let splitVCode = 31310, splitHCode = 31311, splitVHCode = 31312

    /// このビューが分割のペインならその窓口（ミニマップの描画用のビューは nil）
    var paneController: EditorWindowController? {
        guard !isMiniMapRenderer, let controller = window?.windowController as? EditorWindowController,
              controller.panes.contains(where: { $0 === self }) else { return nil }
        return controller
    }

    /// 上下に分割（F_SPLIT_V）・左右に分割（F_SPLIT_H）・縦横に分割（F_SPLIT_VH）。分割中なら解除（原版 Command_SPLIT_V 等）
    @objc func splitWindowCommand(_ sender: Any?) {
        guard let code = Self.commandCode(of: sender), let controller = paneController else { return }
        controller.toggleSplit(code)
    }

    /// 分割のメニュー：分割中は「分割の解除」の名前（原版 SetMenuFuncSel：F_SPLIT_V_ON・F_SPLIT_V_OFF 等）
    func validateSplitMenuItem(_ item: NSMenuItem) -> Bool? {
        guard item.action == #selector(splitWindowCommand(_:)) else { return nil }
        guard let controller = paneController else { return false }
        let state = controller.splitState
        let title: String
        switch item.tag {
        case Self.splitVCode:
            title = state.rows == 1 ? L10n.tr("上下に分割", comment: "F_SPLIT_V_ON") : L10n.tr("上下分割の解除", comment: "F_SPLIT_V_OFF")
        case Self.splitHCode:
            title = state.cols == 1 ? L10n.tr("左右に分割", comment: "F_SPLIT_H_ON") : L10n.tr("左右分割の解除", comment: "F_SPLIT_H_OFF")
        case Self.splitVHCode:
            title = state.rows == 1 || state.cols == 1 ? L10n.tr("縦横に分割", comment: "F_SPLIT_VH_ON") : L10n.tr("縦横分割の解除", comment: "F_SPLIT_VH_OFF")
        default:
            return true
        }
        if item.title != title { item.title = title }
        return true
    }
}
