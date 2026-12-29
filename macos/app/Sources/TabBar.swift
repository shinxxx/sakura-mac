// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge

/// タブバー（计划第 38 步。原版 CTabWnd）。
///
/// - 開いている編集窓口を 1 つずつタブにする（開いた順）。押すとその窓口に切り替える。
/// - 共通設定『タブバー』に従う：表示位置（上・下）、等幅、アイコン、閉じるボタン（なし・常に表示・自動表示）、多段、
///   マウスホイールで切り替え、「ウィンドウをまとめてグループ化する」（bDispTabWndMultiWin の反対）。
/// - まとめるとき（原版の既定）：窓口は 1 つだけ見せ、ほかは同じ位置・大きさで隠す（原版 CTabWnd の ShowHideWindow と同じやり方）。
///   まとめないとき：窓口はそれぞれ表示したまま、どの窓口のタブバーにも全部のタブを出す。
/// - 右端のボタン：▼ タブの一覧、× 今のタブを閉じる（原版 TAB_MARGIN_RIGHT の 2 つのボタン）。
/// - タブバーを表示するときは macOS の窓口のタブ（tabbingMode）は使わない。表示しないときは今までどおり macOS のタブ。
/// - 一段のときに入りきらないタブは幅を最小まで縮め、それでも入らないときは選んでいるタブが見えるようにずらす（ほかは一覧から選ぶ）。
final class TabBarView: NSView, WindowBarSizing {
    /// タブの文字の既定のフォント（原版 lfTabFont の既定：アイコンのタイトルのフォント 9pt）
    static let defaultFont = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
    /// タブの文字のフォント（共通設定『タブバー』の「フォント」。第 8 次全面测试 C9）
    static var font: NSFont { Settings.current.font ?? defaultFont }
    /// タブの高さ（原版 TAB_ITEM_HEIGHT = 文字の高さ + 7）
    static var itemHeight: CGFloat { ceil(font.ascender - font.descender) + 7 }
    /// 上の余白（原版 TAB_MARGIN_TOP）、左（TAB_MARGIN_LEFT）、右のボタンの分（TAB_MARGIN_RIGHT）
    static let marginTop: CGFloat = 3
    static let marginLeft: CGFloat = 1
    static let marginRight: CGFloat = 47
    /// タブの文字の左右の余白（原版 TabCtrl_SetPadding の 6）
    static let padding: CGFloat = 6
    static let closeButtonSize: CGFloat = 14
    static let iconSize: CGFloat = 16

    /// 設定（原版 CommonSetting_TabBar）
    struct Settings: Equatable {
        var atBottom = false
        var sameWidth = false
        var showIcon = false
        var closeButton = 0		// 0 なし、1 常に表示、2 自動表示（原版 EDispTabClose）
        var multiLine = false
        var wheelSwitch = false
        var group = true		// ウィンドウをまとめてグループ化する
        var closeOneWin = false	// タブモードでもウィンドウの閉じるボタンで現在のファイルのみ閉じる（m_bTab_CloseOneWin）
        var maxWidth: CGFloat = 200
        var minWidth: CGFloat = 60
        var minWidthMulti: CGFloat = 100
        /// 選んだフォント（既定のままなら nil）
        var font: NSFont?

        /// 性能第 4 步：窓口の更新・メニューの確認のたびに読むので、設定が変わるまで覚えておく（Ini.cachedCommon と同じ世代）
        private static var cache: (generation: Int, settings: Settings)?

        static var current: Settings {
            let generation = EditorCore.commonSettingsGeneration
            if let cache, cache.generation == generation { return cache.settings }
            let s = read()
            cache = (generation, s)
            return s
        }

        private static func read() -> Settings {
            var s = Settings()
            s.atBottom = Ini.common.int("eTabPosition", default: 0) == 1
            s.sameWidth = Ini.common.bool("bSameTabWidth")
            s.showIcon = Ini.common.bool("bDispTabIcon")
            s.closeButton = Ini.common.int("bDispTabClose", default: 0)
            s.multiLine = Ini.common.bool("bTabMultiLine")
            s.wheelSwitch = Ini.common.bool("bChgWndByWheel")
            s.group = Ini.common.int("bDispTabWndMultiWin", default: 0) == 0
            s.closeOneWin = Ini.common.bool("bTab_CloseOneWin")
            s.maxWidth = CGFloat(max(1, Ini.common.int("nTabMaxWidth", default: 200)))
            s.minWidth = CGFloat(max(1, Ini.common.int("nTabMinWidth", default: 60)))
            s.minWidthMulti = CGFloat(max(1, Ini.common.int("nTabMinWidthOnMulti", default: 100)))
            s.font = readFont()
            return s
        }

        /// lfTabFont・lfTabFontPs・lfTabFaceName。原版の既定（CShareData::InitShareData の「Hiragino Sans」9pt・標準）のままなら nil
        private static func readFont() -> NSFont? {
            guard let face = Ini.common.string("lfTabFaceName"), !face.isEmpty,
                  let size = Ini.common.int("lfTabFontPs"), size > 0 else { return nil }
            let lf = Ini.common.string("lfTabFont", default: "").split(separator: ",").map { Int($0.trimmingCharacters(in: .whitespaces)) ?? 0 }
            let bold = lf.count == 13 && lf[4] >= 600, italic = lf.count == 13 && lf[5] != 0
            if face == "Hiragino Sans" && size == 90 && !bold && !italic { return nil }
            return LogFontSetting.font(face: face, pointSize: size, bold: bold, italic: italic)
        }
    }

    /// 1 つのタブ
    struct Tab: Equatable {
        let id: ObjectIdentifier
        let title: String
        let toolTip: String
        let path: String
        /// 第 72 步（差異表 30）：タイプ別設定『ウィンドウ』の「文書アイコンを使う」。OFF なら App のアイコン（原版の窓口のアイコン）
        var useDocumentIcon = true
    }

    /// タブのアイコン（原版 CEditWnd::SetDocumentTypeIcon：文書アイコンを使うときはファイルの種類のアイコン、ほかは App のアイコン）
    static func icon(for tab: Tab) -> NSImage? {
        guard tab.useDocumentIcon else { return NSApp.applicationIconImage }
        return tab.path.isEmpty ? NSImage(named: NSImage.multipleDocumentsName) : NSWorkspace.shared.icon(forFile: tab.path)
    }

    var settings: Settings {
        didSet {
            guard oldValue != settings else { return }
            closeButton.toolTip = Self.closeButtonToolTip(settings)
            relayout()
        }
    }
    private(set) var tabs: [Tab] = []
    /// 選んでいるタブ（この窓口）
    private(set) var selectedID: ObjectIdentifier?
    /// タブの位置
    private(set) var tabRects: [NSRect] = []
    private var hoverIndex: Int?
    private var trackingArea: NSTrackingArea?
    /// タブを押した（窓口を切り替える）
    var onSelect: ((ObjectIdentifier) -> Void)?
    /// タブの閉じるボタン（このタブの窓口を閉じる）
    var onClose: ((ObjectIdentifier) -> Void)?
    /// タブバーの右端の閉じるボタン：機能（closeButtonCommand）を実行する
    var onCloseButton: ((Int) -> Void)?
    /// 第 62 步：タブを右クリックした（原版 OnTabRButtonUp → ExecTabCommand：その窓口を手前にしてタブメニュー）
    var onContextMenu: ((ObjectIdentifier) -> Void)?
    /// 第 7 次全面重测（S39）：タブをドラッグして並べ替えた（動かすタブ・移動先のタブ。原版 ReorderTab）
    var onReorder: ((ObjectIdentifier, ObjectIdentifier) -> Void)?
    /// 並べ替えのドラッグが終わった（ほかの窓口のタブバーも合わせる。原版 BroadcastRefreshToGroup）
    var onReorderEnd: (() -> Void)?
    /// タブを窓口の外に落とした（タブ・押した位置・離した位置。画面の座標。原版 SeparateGroup）
    var onDropOutside: ((ObjectIdentifier, NSPoint, NSPoint) -> Void)?
    /// ドラッグしていてタブの上にないときのマウスの形（画面の位置から）
    var dragCursor: (NSPoint) -> NSCursor = { _ in .operationNotAllowed }
    /// タブのない所をダブルクリックした（原版 OnLButtonDblClk：新規作成）
    var onNewFile: (() -> Void)?

    /// 押しているタブ（原版 m_eDragState・m_nSrcTab・m_ptSrcCursor）
    private struct Press {
        let id: ObjectIdentifier
        let start: NSPoint		// 画面の座標
        var closing = false		// 閉じるボタンを押した
        var dragging = false
        var reordered = false
        /// ドラッグを始めたときのタブの位置（幅の違うタブを入れ替えても行き来しないように。原版 m_nTabBorderArray）
        var rects: [NSRect] = []
    }
    private var press: Press?
    /// 前に押したのがタブのない所（ダブルクリックは 2 回ともタブのない所のときだけ）
    private var pressedEmpty = false
    private let listButton = NSButton()
    private let closeButton = NSButton()

    init(settings: Settings) {
        self.settings = settings
        super.init(frame: NSRect(x: 0, y: 0, width: 400, height: Self.itemHeight + Self.marginTop + 2))
        setAccessibilityElement(true)
        setAccessibilityIdentifier("tabBar")
        setAccessibilityRole(.tabGroup)
        for (button, title, id, action) in [(listButton, "▼", "tabBar.list", #selector(showList(_:))),
                                            (closeButton, "✕", "tabBar.close", #selector(closeCurrent(_:)))] {
            button.title = title
            button.isBordered = false
            button.font = NSFont.systemFont(ofSize: 9)
            button.target = self
            button.action = action
            button.setAccessibilityIdentifier(id)
            addSubview(button)
        }
        listButton.toolTip = L10n.tr("左クリック: タブ名一覧\n右クリック: パス名一覧", comment: "STR_TABWND_LR_INFO")
        closeButton.toolTip = Self.closeButtonToolTip(settings)
    }

    /// 全面重测 4 の差 ④：タブバーの右端の閉じるボタンの機能（原版 CTabWnd::OnLButtonUp の CAPT_CLOSE）。
    /// まとめて表示：「…現在のファイルのみ閉じる」でなければ 閉じる（F_WINCLOSE。タイトルバーの閉じるボタンはグループを閉じる）、
    /// そうなら グループを閉じる（F_GROUPCLOSE）。まとめないとき：編集の全終了（F_EXITALLEDITORS）
    static func closeButtonCommand(_ settings: Settings) -> Int {
        guard settings.group else { return 30194 }	// F_EXITALLEDITORS
        return settings.closeOneWin ? 31380 : 31320	// F_GROUPCLOSE : F_WINCLOSE
    }

    /// 閉じるボタンのツールチップ（原版 CTabWnd::OnMouseMove：STR_TABWND_CLOSETAB、F_GROUPCLOSE・F_EXITALLEDITORS の名前）
    static func closeButtonToolTip(_ settings: Settings) -> String {
        switch closeButtonCommand(settings) {
        case 31320: return L10n.tr("タブを閉じる", comment: "STR_TABWND_CLOSETAB")
        default: return EditorCore.name(ofCommand: closeButtonCommand(settings))
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override var isFlipped: Bool { true }

    /// タブを入れ替える
    func setTabs(_ tabs: [Tab], selected: ObjectIdentifier?) {
        guard tabs != self.tabs || selected != selectedID else { return }
        let countChanged = tabs.count != self.tabs.count
        self.tabs = tabs
        selectedID = selected
        if countChanged && settings.multiLine {
            (superview as? EditorContainerView)?.arrange()
        }
        relayout()
        setAccessibilityChildren(nil)
    }

    private func relayout() {
        arrangeTabs()
        needsDisplay = true
    }

    // MARK: - 幅と並び（原版 CTabWnd::LayoutTab）

    private var availableWidth: CGFloat { max(0, bounds.width - Self.marginLeft - Self.marginRight) }

    /// 測ったタブの文字の幅（全部の窓口で共通。フォントが変わったら測り直す）。タブの並びは一つ増減するたびに全部の窓口で作り直すので、
    /// 毎回測ると、タブが多いほど時間がかかる
    private static var titleWidths: (font: NSFont, widths: [NSString: CGFloat]) = (defaultFont, [:])

    static func titleWidth(_ title: String) -> CGFloat {
        let font = Self.font, title = title as NSString	// NSString：濁点を分けた名前（NFD）と分けない名前は別に測る
        if titleWidths.font != font { titleWidths = (font, [:]) }
        if let width = titleWidths.widths[title] { return width }
        if titleWidths.widths.count >= 4096 { titleWidths.widths = [:] }	// 名前は増え続けるので、たまったら捨てる
        let width = ceil(title.size(withAttributes: [.font: font]).width)
        titleWidths.widths[title] = width
        return width
    }

    /// タブの幅（等幅のときは幅を数で割って最小・最大の間、そうでないときは文字の幅＋余白）
    func tabWidths(available: CGFloat) -> [CGFloat] {
        guard !tabs.isEmpty else { return [] }
        let minWidth = settings.multiLine ? settings.minWidthMulti : settings.minWidth
        if settings.sameWidth {
            let w = min(settings.maxWidth, max(minWidth, ((available - 8) / CGFloat(tabs.count)).rounded(.down)))
            return Array(repeating: w, count: tabs.count)
        }
        let extra = (settings.showIcon ? Self.iconSize + 6 : 0) + (settings.closeButton == 1 ? Self.closeButtonSize + 2 : 0)
        var widths = tabs.map { tab in
            min(settings.maxWidth, Self.titleWidth(tab.title) + Self.padding * 2 + extra)
        }
        if !settings.multiLine {
            // 一段で入りきらないときは縮める（最小の幅まで）
            let total = widths.reduce(0, +)
            if total > available && total > 0 {
                let ratio = available / total
                widths = widths.map { max(min(minWidth, $0), ($0 * ratio).rounded(.down)) }
            }
        }
        return widths
    }

    private func layoutRects(width: CGFloat) -> (rects: [NSRect], rows: Int) {
        let available = max(0, width - Self.marginLeft - Self.marginRight)
        var rects: [NSRect] = []
        var x = Self.marginLeft, row = 0
        for w in tabWidths(available: available) {
            if settings.multiLine && x > Self.marginLeft && x + w > Self.marginLeft + available {
                row += 1
                x = Self.marginLeft
            }
            rects.append(NSRect(x: x, y: Self.marginTop + CGFloat(row) * Self.itemHeight, width: w, height: Self.itemHeight))
            x += w
        }
        return (rects, row + 1)
    }

    func fittingHeight(forWidth width: CGFloat) -> CGFloat {
        CGFloat(layoutRects(width: width).rows) * Self.itemHeight + Self.marginTop + 2
    }

    override func layout() {
        super.layout()
        arrangeTabs()
    }

    override func resizeSubviews(withOldSize oldSize: NSSize) {
        arrangeTabs()
    }

    /// 第 7 次全面重测（S55）：一段で入りきらないとき、左へずらした量（原版 SysTabControl32 は選んだタブが見えるまでずらす）
    private(set) var scrollOffset: CGFloat = 0

    /// まとめているほかの窓口のタブバーと同じだけずらす（タブを押して窓口が替わったとき、タブが動いて見えないように）
    func adoptScroll(from other: TabBarView) {
        guard other !== self, scrollOffset != other.scrollOffset else { return }
        scrollOffset = other.scrollOffset
        relayout()
    }

    /// 選んでいるタブが見えるだけずらす。並べ替えのドラッグの間は動かさない
    private func scrollRects(_ rects: [NSRect]) -> [NSRect] {
        guard !settings.multiLine, let last = rects.last else {
            scrollOffset = 0
            return rects
        }
        var offset = scrollOffset
        if press?.dragging != true, let index = tabs.firstIndex(where: { $0.id == selectedID }), index < rects.count {
            let r = rects[index]
            offset = max(offset, r.maxX - Self.marginLeft - availableWidth)
            offset = min(offset, r.minX - Self.marginLeft)
        }
        scrollOffset = max(0, min(offset, last.maxX - Self.marginLeft - availableWidth))
        return scrollOffset == 0 ? rects : rects.map { $0.offsetBy(dx: -scrollOffset, dy: 0) }
    }

    /// タブを出す所（右端の ▼・✕ の下には出さない）
    private var tabArea: NSRect { NSRect(x: Self.marginLeft, y: 0, width: availableWidth, height: bounds.height) }

    private func arrangeTabs() {
        tabRects = scrollRects(layoutRects(width: bounds.width).rects)
        let size: CGFloat = 18
        let y = Self.marginTop + (Self.itemHeight - size) / 2
        closeButton.frame = NSRect(x: bounds.width - 4 - size, y: y, width: size, height: size)
        listButton.frame = NSRect(x: closeButton.frame.minX - 2 - size, y: y, width: size, height: size)
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeInActiveApp], owner: self)
        addTrackingArea(area)
        trackingArea = area
    }

    // MARK: - 描画（原版の SysTabControl32：選んでいるタブは背景の色で少し大きく、ほかは一段暗く）

    override func draw(_ dirtyRect: NSRect) {
        NSColor.windowBackgroundColor.setFill()
        bounds.fill()
        // タブの下の線（選んでいるタブのところは開いている）
        NSColor.separatorColor.setFill()
        let baseY = settings.atBottom ? Self.marginTop : bounds.height - 1
        NSRect(x: 0, y: baseY, width: bounds.width, height: 1).fill()
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        if !settings.multiLine { NSBezierPath(rect: tabArea).addClip() }
        // 出す所の外（一段で入りきらない分）は描かない：名前とアイコンを描く時間が、タブの数だけかかっていた
        let shown = (settings.multiLine ? bounds : tabArea).insetBy(dx: -4, dy: -4)
        for (i, tab) in tabs.enumerated() where i < tabRects.count && tabRects[i].intersects(shown) {
            drawTab(tab, in: tabRects[i], selected: tab.id == selectedID, hover: i == hoverIndex)
        }
    }

    private func drawTab(_ tab: Tab, in rect: NSRect, selected: Bool, hover: Bool) {
        var r = rect
        if !selected { r = settings.atBottom ? NSRect(x: r.minX, y: r.minY, width: r.width, height: r.height - 2) : NSRect(x: r.minX, y: r.minY + 2, width: r.width, height: r.height - 2) }
        let path = NSBezierPath(roundedRect: r.insetBy(dx: 0.5, dy: 0.5), xRadius: 3, yRadius: 3)
        (selected ? NSColor.controlBackgroundColor : (hover ? NSColor.controlAccentColor.withAlphaComponent(0.12) : NSColor.underPageBackgroundColor.withAlphaComponent(0.6))).setFill()
        path.fill()
        NSColor.separatorColor.setStroke()
        path.lineWidth = 1
        path.stroke()
        if selected {
            // タブと下の線のつながり
            NSColor.controlBackgroundColor.setFill()
            let y = settings.atBottom ? r.minY : r.maxY - 1.5
            NSRect(x: r.minX + 1, y: y, width: r.width - 2, height: 2).fill()
        }
        var textLeft = r.minX + Self.padding
        if settings.showIcon {
            let icon = Self.icon(for: tab)
            icon?.draw(in: NSRect(x: textLeft, y: r.midY - Self.iconSize / 2, width: Self.iconSize, height: Self.iconSize),
                       from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            textLeft += Self.iconSize + 6
        }
        var textRight = r.maxX - Self.padding
        if showsCloseButton(selected: selected, hover: hover) {
            let c = closeRect(in: r)
            textRight = c.minX - 2
            let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 9), .foregroundColor: NSColor.secondaryLabelColor]
            let x = "✕" as NSString
            let size = x.size(withAttributes: attrs)
            x.draw(at: NSPoint(x: c.midX - size.width / 2, y: c.midY - size.height / 2), withAttributes: attrs)
        }
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        let attrs: [NSAttributedString.Key: Any] = [.font: Self.font, .foregroundColor: NSColor.labelColor, .paragraphStyle: style]
        let height = ceil(Self.font.ascender - Self.font.descender)
        (tab.title as NSString).draw(in: NSRect(x: textLeft, y: r.midY - height / 2, width: max(0, textRight - textLeft), height: height),
                                     withAttributes: attrs)
    }

    func showsCloseButton(selected: Bool, hover: Bool) -> Bool {
        // 第 8 次全面测试（C17）：自動表示はマウスで指しているタブだけ（原版 CTabWnd の DISPTABCLOSE_AUTO：nTabIndex == m_nTabHover）。
        // 前は選んでいるタブにもいつも出して、名前が切れていた
        settings.closeButton == 1 || (settings.closeButton == 2 && hover)
    }

    private func closeRect(in tabRect: NSRect) -> NSRect {
        NSRect(x: tabRect.maxX - Self.closeButtonSize - 4, y: tabRect.midY - Self.closeButtonSize / 2,
               width: Self.closeButtonSize, height: Self.closeButtonSize)
    }

    // MARK: - マウス

    func tabIndex(at point: NSPoint) -> Int? {
        guard settings.multiLine || tabArea.contains(point) else { return nil }
        return tabRects.firstIndex { $0.contains(point) }
    }

    override func mouseMoved(with event: NSEvent) {
        let index = tabIndex(at: convert(event.locationInWindow, from: nil))
        if index != hoverIndex {
            hoverIndex = index
            needsDisplay = true
        }
    }

    override func mouseExited(with event: NSEvent) {
        hoverIndex = nil
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        // ⌃クリックは右クリック（macOS の決まり）
        if event.modifierFlags.contains(.control) {
            if let index = tabIndex(at: point), index < tabs.count { onContextMenu?(tabs[index].id) }
            return
        }
        press = nil
        let wasEmpty = pressedEmpty
        pressedEmpty = false
        guard let index = tabIndex(at: point), index < tabs.count else {
            pressedEmpty = true
            if event.clickCount == 2 && wasEmpty { onNewFile?() }
            return
        }
        // 窓口の切り替え・閉じるのは離したとき（原版 OnTabLButtonUp。ドラッグなら並べ替え）
        let tab = tabs[index]
        press = Press(id: tab.id, start: screenPoint(event),
                      closing: showsCloseButton(selected: tab.id == selectedID, hover: true) && closeRect(in: tabRects[index]).contains(point))
    }

    private func screenPoint(_ event: NSEvent) -> NSPoint {
        window?.convertPoint(toScreen: event.locationInWindow) ?? event.locationInWindow
    }

    /// ドラッグ：タブの上なら、その位置へすぐに動かす（原版 OnTabMouseMove の DRAG_DRAG）
    override func mouseDragged(with event: NSEvent) {
        guard var press, !press.closing else { return }
        let screen = screenPoint(event)
        let point = convert(event.locationInWindow, from: nil)
        if !press.dragging {
            // 押したタブの上にいる間は、まだドラッグにしない（原版 DRAG_CHECK）。そのまま放すと切り替わる
            guard abs(screen.x - press.start.x) >= 4 || abs(screen.y - press.start.y) >= 4,
                  tabIndex(at: point).flatMap({ $0 < tabs.count ? tabs[$0].id : nil }) != press.id else { return }
            press.dragging = true
            press.rects = tabRects
        }
        if let source = tabs.firstIndex(where: { $0.id == press.id }), let target = dropIndex(at: point, rects: press.rects) {
            NSCursor.arrow.set()
            if source != target {
                press.reordered = true
                self.press = press	// 並べ替えで配置し直すときに、ドラッグ中だとわかるように先に入れる
                onReorder?(press.id, tabs[target].id)
            }
        } else {
            dragCursor(screen).set()
        }
        self.press = press
    }

    /// ドラッグの移動先（最後のタブより右は最後のタブ）。タブバーの外は nil
    private func dropIndex(at point: NSPoint, rects: [NSRect]) -> Int? {
        guard !tabs.isEmpty, bounds.contains(point) else { return nil }
        if settings.multiLine {
            if let index = rects.firstIndex(where: { $0.contains(point) }), index < tabs.count { return index }
            guard let last = rects.last, point.y >= last.minY, point.x >= last.maxX else { return nil }
            return tabs.count - 1
        }
        return min(rects.firstIndex { point.x < $0.maxX } ?? tabs.count - 1, tabs.count - 1)
    }

    override func mouseUp(with event: NSEvent) {
        guard let press else { return super.mouseUp(with: event) }
        self.press = nil
        let point = convert(event.locationInWindow, from: nil)
        let index = tabIndex(at: point).flatMap { $0 < tabs.count ? $0 : nil }
        if press.dragging {
            NSCursor.arrow.set()
            if press.reordered { onReorderEnd?() }
            relayout()	// ドラッグの間はずらさなかったので、選んでいるタブが見えるように
            if !bounds.contains(point) { onDropOutside?(press.id, press.start, screenPoint(event)) }
        } else if let index, tabs[index].id == press.id {
            if !press.closing {
                onSelect?(press.id)
            } else if closeRect(in: tabRects[index]).contains(point) {
                onClose?(press.id)
            }
        }
    }

    override func otherMouseDown(with event: NSEvent) {
        // 中ボタン：タブを閉じる（原版 OnTabMButtonUp）
        if event.buttonNumber == 2, let index = tabIndex(at: convert(event.locationInWindow, from: nil)), index < tabs.count {
            onClose?(tabs[index].id)
            return
        }
        super.otherMouseDown(with: event)
    }

    /// トラックパッドで 1 つ切り替わる量（点）
    static let wheelNotch: CGFloat = 30
    /// まだ 1 つ分になっていない量。切り替わると別の窓口のタブバーが続きを受け取るので、全部のタブバーで 1 つ
    static var wheelRest: CGFloat = 0

    override func scrollWheel(with event: NSEvent) {
        // マウスホイールでウィンドウ切替（原版 m_bChgWndByWheel）
        guard settings.wheelSwitch, !tabs.isEmpty, let current = tabs.firstIndex(where: { $0.id == selectedID }) else {
            super.scrollWheel(with: event)
            return
        }
        var steps = 0
        if event.hasPreciseScrollingDeltas {
            // 第 8 次全面测试（D8）：トラックパッドは指を動かした量で。前は 1 つのイベントごとに 1 つ動いたので、
            // 軽く払うだけで 20 個くらい切り替わった。指を離した後の慣性では動かさない
            if event.phase.contains(.began) || event.phase.contains(.mayBegin) { Self.wheelRest = 0 }
            guard event.momentumPhase.isEmpty else { return }
            let delta = event.scrollingDeltaY
            if delta * Self.wheelRest < 0 { Self.wheelRest = 0 }	// 向きを変えた
            Self.wheelRest += delta
            steps = -Int(Self.wheelRest / Self.wheelNotch)
            Self.wheelRest += CGFloat(steps) * Self.wheelNotch
        } else if event.scrollingDeltaY != 0 {
            steps = event.scrollingDeltaY < 0 ? 1 : -1	// マウスのホイールは 1 目盛りで 1 つ
        }
        guard steps != 0 else { return }
        let count = tabs.count
        onSelect?(tabs[((current + steps) % count + count) % count].id)
    }

    /// タブ一覧（原版 TabListMenu。左クリックはタブ名、右クリックはパス名）
    @objc private func showList(_ sender: Any?) {
        let paths = NSApp.currentEvent?.type == .rightMouseDown
        showListMenu(paths: paths)
    }

    override func rightMouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if listButton.frame.contains(point) {
            showListMenu(paths: true)
            return
        }
        if tabIndex(at: point) != nil { return }	// メニューは離したときに（原版 OnTabRButtonUp）
        super.rightMouseDown(with: event)
    }

    override func rightMouseUp(with event: NSEvent) {
        if let index = tabIndex(at: convert(event.locationInWindow, from: nil)), index < tabs.count {
            onContextMenu?(tabs[index].id)
            return
        }
        super.rightMouseUp(with: event)
    }

    override func menu(for event: NSEvent) -> NSMenu? { nil }

    /// ほかのグループのタブ（第 61 步。窓口が設定する。原版 TabListMenu の他グループのウィンドウ）
    var otherGroupTabs: () -> [Tab] = { [] }

    /// タブ一覧のメニューで選んだもの
    enum ListChoice: Equatable {
        case toggleFull		// 表示切替（原版 100）
        case toggleOthers	// すべて表示（原版 101）
        case tab(ObjectIdentifier)
    }
    private var listChoice: ListChoice?

    /// タブ一覧のメニュー（原版 CTabWnd::TabListMenu）。
    /// - paths：パス名で（原版 bFull）。switchable：先頭に「パス名一覧に切替える／タブ名一覧に切替える」（原版 bSel。ウィンドウ一覧の命令）
    /// - showOthers：他グループのタブも並べる（原版 bOtherGroup）。並べないときは「すべて表示」
    /// - 自グループ・他グループそれぞれ、共通設定「タブ一覧をソートする」なら表示の文字の順
    func listMenu(paths: Bool, switchable: Bool = false, showOthers: Bool = false) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        let sorted = Ini.common.bool("bSortTabList")
        func title(_ tab: Tab) -> String { paths && !tab.path.isEmpty ? tab.path : tab.title }
        func ordered(_ list: [Tab]) -> [Tab] {
            sorted ? list.sorted { (title($0) as NSString).localizedStandardCompare(title($1)) == .orderedAscending } : list
        }
        func add(_ tab: Tab) {
            let item = NSMenuItem(title: title(tab), action: #selector(listItemChosen(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = tab.id
            item.state = tab.id == selectedID ? .on : .off
            menu.addItem(item)
        }
        if switchable {
            let id = paths ? 34739 : 34740	// STR_TABWND_SHOWTABNAME・STR_TABWND_SHOWPATHNAME
            let item = NSMenuItem(title: RecentMenu.labelWithoutMnemonic(EditorCore.resourceString(id)),
                                  action: #selector(listSwitchChosen(_:)), keyEquivalent: "")
            item.target = self
            item.tag = 100
            menu.addItem(item)
            menu.addItem(.separator())
        }
        ordered(tabs).forEach(add)
        let others = otherGroupTabs()
        if !others.isEmpty {
            menu.addItem(.separator())
            if showOthers {
                ordered(others).forEach(add)
            } else {
                let item = NSMenuItem(title: RecentMenu.labelWithoutMnemonic(EditorCore.resourceString(34738)),	// STR_TABWND_SHOWALL
                                      action: #selector(listSwitchChosen(_:)), keyEquivalent: "")
                item.target = self
                item.tag = 101
                menu.addItem(item)
            }
        }
        return menu
    }

    /// メニューを出して、選んだものを返す（表示切替・すべて表示なら出し直す。原版 TabListMenu の bRepeat）。
    /// switchable のときは最後の表示（タブ名・パス名）を共通設定 bTab_ListFull に覚える
    func runListMenu(paths: Bool, switchable: Bool, showOthers: Bool, at point: NSPoint, in view: NSView) {
        var full = paths, others = showOthers
        var chosen: ObjectIdentifier?
        while true {
            listChoice = nil
            listMenu(paths: full, switchable: switchable, showOthers: others).popUp(positioning: nil, at: point, in: view)
            if listChoice == .toggleFull {
                full.toggle()
                continue
            }
            if listChoice == .toggleOthers {
                others.toggle()
                continue
            }
            if case .tab(let id)? = listChoice { chosen = id }
            break
        }
        if switchable { Ini.common.set("bTab_ListFull", full) }
        if let chosen { onSelect?(chosen) }
    }

    private func showListMenu(paths: Bool) {
        runListMenu(paths: paths, switchable: false, showOthers: false,
                    at: NSPoint(x: listButton.frame.minX, y: listButton.frame.maxY), in: self)
    }

    @objc private func listItemChosen(_ sender: NSMenuItem) {
        if let id = sender.representedObject as? ObjectIdentifier { listChoice = .tab(id) }
    }

    @objc private func listSwitchChosen(_ sender: NSMenuItem) {
        listChoice = sender.tag == 100 ? .toggleFull : .toggleOthers
    }

    @objc private func closeCurrent(_ sender: Any?) {
        onCloseButton?(Self.closeButtonCommand(settings))
    }

    // MARK: - アクセシビリティ（VoiceOver・UI テスト：タブ 1 つずつをボタンとして）

    /// タブの要素。VoiceOver は受け取った後で名前や位置を聞くので、このビューが持っておく（第 8 次全面测试 D15：
    /// 前は聞かれるたびに作って渡すだけで、すぐに消えて名前のない要素になっていた）
    final class TabElement: NSAccessibilityElement {
        var press: (() -> Void)?
        override func accessibilityPerformPress() -> Bool {
            guard let press else { return false }
            press()
            return true
        }
    }
    private var tabElements: [ObjectIdentifier: TabElement] = [:]

    override func accessibilityChildren() -> [Any]? {
        var children: [Any] = [listButton, closeButton]
        let ids = Set(tabs.map(\.id))
        tabElements = tabElements.filter { ids.contains($0.key) }
        for (i, tab) in tabs.enumerated() where i < tabRects.count {
            let element = tabElements[tab.id] ?? TabElement()
            tabElements[tab.id] = element
            element.press = { [weak self] in self?.onSelect?(tab.id) }
            element.setAccessibilityRole(.radioButton)
            element.setAccessibilityParent(self)
            element.setAccessibilityLabel(tab.title)
            element.setAccessibilityIdentifier("tabBar.tab.\(i)")
            // 見えない所のタブは幅 0（押せない）
            element.setAccessibilityFrameInParentSpace(settings.multiLine ? tabRects[i] : tabRects[i].intersection(tabArea))
            element.setAccessibilityValue(tab.id == selectedID ? 1 : 0)
            children.append(element)
        }
        return children
    }
}
