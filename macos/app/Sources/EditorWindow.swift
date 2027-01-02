// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import Carbon.HIToolbox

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
    /// releaseImages の途中（透明にして一度出している間）
    private(set) var isReleasingImages = false

    /// 大きな絵を持っているか。手放した後でも、隠れたまま描き直された（入力ソース・フォント・設定の変更）ら true。
    /// 隠れたまま作ってまだ出していない窓口（EditorWindowController の hidden）は、描かれないので false
    var holdsImages: Bool { contentView.map { root in largeViews(root).contains { Self.hasContents($0.layer) } } ?? false }

    /// 隠れている窓口の絵を手放す。cover：同じグループの見えている窓口。
    ///
    /// 隠れている窓口では、絵を手放したことが画面側（Core Animation）に届かず、メモリが返らない。
    /// そこで透明にして cover の後ろに出し、手放してすぐ隠す（この関数の中だけ。目に見えず、作業中の窓口も変わらない）
    func releaseImages(behind cover: NSWindow) {
        guard canReleaseImages, let contentView else { return }
        isReleasingImages = true
        defer { isReleasingImages = false }
        let alpha = alphaValue
        alphaValue = 0
        super.order(.below, relativeTo: cover.windowNumber)
        for view in largeViews(contentView) {
            guard let layer = view.layer, Self.hasContents(layer) else { continue }
            Self.dropContents(layer)
            if !releasedViews.contains(where: { $0.view === view }) { releasedViews.append(WeakView(view: view)) }
        }
        CATransaction.flush()
        super.orderOut(nil)
        alphaValue = alpha
    }

    /// タブで隠れていて、一度出しても目に見えるものがない（シート・子の窓口は透明にならないので、あれば手放さない）
    var canReleaseImages: Bool {
        !isVisible && !isMiniaturized && attachedSheet == nil && (childWindows ?? []).isEmpty
    }

    /// 出している間に AppKit が画面の中へ動かさないように（動くと、グループの位置として覚えてしまう）
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        isReleasingImages || coversFullScreen ? frameRect : super.constrainFrameRect(frameRect, to: screen)
    }

    /// 同じグループのフルスクリーンのタブの上に、ぴったり重ねて出している（TabGroup.cover）。
    /// 下のフルスクリーンの窓口を閉じると、macOS は重ねていた窓口をフルスクリーンにする：その間は false。
    /// それをやめても macOS は画面いっぱいのままにするので、また true になって、もとの大きさに戻す（TabGroup.fullScreenEnded）
    var coversFullScreen: Bool {
        get { isCovering && !isFullScreen }
        set {
            if newValue, !isCovering { frameBeforeFilling = frame }
            isCovering = newValue
            keepsFrame = newValue
        }
    }
    /// 重ねている相手（下のフルスクリーンの窓口）
    weak var windowUnderneath: NSWindow?
    private var isCovering = false {
        didSet { if isCovering != oldValue { invalidateRestorableState() } }	// normalFrameKey
    }
    /// 重ねている間は、下のフルスクリーンの窓口とずれないように、動かさない・大きさを変えない：タイトルバーを引く・ダブルクリックする、端を引く、
    /// macOS の位置直し（isMovable が真だと、macOS 26 はほかの App から戻ったときに、重ねる前の大きさに戻してしまう）
    private var keepsFrame = false {
        didSet {
            guard keepsFrame != oldValue else { return }
            isMovable = !keepsFrame
            delegate = keepsFrame ? CoveringWindowDelegate.shared : nil
        }
    }
    /// 画面いっぱい（フルスクリーン・重ねる）になる前の大きさ・位置
    private var frameBeforeFilling: NSRect?
    /// もとの（ふつうの窓口のときの）大きさ・位置。画面いっぱいの間は、その前のもの（macOS がフルスクリーンのまま復元した窓口ではわからない：nil）
    var normalFrame: NSRect? { isCovering || isFullScreen ? frameBeforeFilling : frame }

    /// フルスクリーンになるところ（NSWindow.willEnterFullScreenNotification）。重ねていた窓口を macOS がフルスクリーンにするときも
    func willEnterFullScreen() {
        if !isCovering { frameBeforeFilling = frame }
        keepsFrame = false
        Self.fullScreenChange = Date()
    }

    /// フルスクリーンになった（NSWindow.didEnterFullScreenNotification）。なる途中にまた手前に来て、もう一つのフルスクリーンのタブに重ねたことになっていても、macOS にまかせる
    func didEnterFullScreen() {
        keepsFrame = false
        Self.fullScreenChange = nil
    }

    /// フルスクリーンをやめるところ・やめた（NSWindow.willExitFullScreenNotification・didExitFullScreenNotification）
    func willExitFullScreen() { Self.fullScreenChange = Date() }
    func didExitFullScreen() { Self.fullScreenChange = nil }

    /// どれかの窓口がフルスクリーンになる・やめる途中（1 秒ほど）。その間にほかの窓口を出すと、macOS は途中でやめてしまう（SequentialOpener が待つ）
    static var isChangingFullScreen: Bool { fullScreenChange.map { Date().timeIntervalSince($0) < 5 } ?? false }	// 失敗すると、終わった知らせが来ない
    private static var fullScreenChange: Date?

    private static let normalFrameKey = "SakuraNormalFrame", frameKey = "SakuraFrame", screenKey = "SakuraScreen"

    /// macOS 26 までは、App が変えた大きさ・位置（最大化・並べて表示など。マウスで変えたものは別）を「画面ごとの窓口の位置」に覚えないので、
    /// 窓口の復元のとき、いったん正しい所に置いてから、変える前の所へ動かしてしまう。もう一度置き直す（macOS 27 では要らない）
    static var restoresFrameAgain: Bool = { if #available(macOS 27, *) { return false } else { return true } }()

    /// macOS の窓口の復元（再ログイン・⌥「終了（ほかのウインドウは保持）」）：重ねている窓口は、もとの大きさ・位置で戻す。
    /// 画面いっぱいのまま戻すと、それがグループの位置になって、ほかのタブも画面いっぱいのふつうの窓口になる
    override func encodeRestorableState(with coder: NSCoder) {
        super.encodeRestorableState(with: coder)
        if coversFullScreen {
            if let frame = TabGroup.frameUnderCover(of: self) { coder.encode(frame, forKey: Self.normalFrameKey) }
        } else if Self.restoresFrameAgain, !isFullScreen, let screen {
            coder.encode(frame, forKey: Self.frameKey)
            coder.encode(screen.frame, forKey: Self.screenKey)
        }
    }

    override func restoreState(with coder: NSCoder) {
        super.restoreState(with: coder)
        guard !isFullScreen else { return }
        if coder.containsValue(forKey: Self.normalFrameKey) {
            setFrame(WindowArrange.onScreen(coder.decodeRect(forKey: Self.normalFrameKey)), display: false)
        } else if Self.restoresFrameAgain, coder.containsValue(forKey: Self.frameKey) {
            let saved = coder.decodeRect(forKey: Self.frameKey), old = coder.decodeRect(forKey: Self.screenKey)
            // ディスプレイの大きさ・並びが変わっていたら、macOS の決めた所のまま
            if frame != saved, NSScreen.screens.contains(where: { $0.frame == old }) { setFrame(saved, display: false) }
        }
    }

    private func largeViews(_ view: NSView) -> [NSView] {
        // macOS 14 から visibleRect は視図の外も含む（clipsToBounds が false のとき）
        let visible = view.visibleRect.intersection(view.bounds)
        let shown = view.convert(visible, to: nil)	// 画面での大きさ（ピンチで拡大しているとき）
        let mine = shown.width * shown.height >= Self.releasedImageArea ? [view] : []
        return mine + view.subviews.flatMap(largeViews)
    }

    /// 層と、その下の視図のものではない層（AppKit は draw で描いた絵をそこに持つ）
    private static func hasContents(_ layer: CALayer?) -> Bool {
        guard let layer else { return false }
        return layer.contents != nil || (layer.sublayers ?? []).contains { !($0.delegate is NSView) && hasContents($0) }
    }

    private static func dropContents(_ layer: CALayer) {
        if layer.contents != nil { layer.contents = nil }
        for child in layer.sublayers ?? [] where !(child.delegate is NSView) { dropContents(child) }
    }

    /// 窓口を出す前：見えない間にためておいたバーの更新（ほかのタブの増減・名前等）をしてから、手放した絵を描き直させる（AppKit は出す前に描く）。
    /// 印は出すときに付ける：隠れている間に付けると AppKit がすぐ描いて、またメモリを使う
    private func prepareToShow() {
        (windowController as? EditorWindowController)?.updateBarsIfNeeded()
        guard !releasedViews.isEmpty else { return }
        let views = releasedViews
        releasedViews = []
        for entry in views { entry.view?.needsDisplay = true }
    }

    /// 「閉じる」（F_WINCLOSE。メニュー・⌘W・タブの閉じるボタン・閉じてタグジャンプ）。タイトルバーの閉じるボタンはここを通らない。
    /// まとめて表示の最後のタブなら(無題)を残す（原版 MYWM_CLOSE）。第 8 次全面测试 B7：メニューと ⌘W では残らず App が終わっていた
    override func performClose(_ sender: Any?) {
        (windowController as? EditorWindowController)?.closingByCommand = true
        super.performClose(sender)
    }

    // MARK: - キー

    /// ⌃ を付けると NSWindow.sendEvent が入力先を移すキーとして自分で使うキー：Tab・矢印
    private static let focusKeys: Set<Int> = [kVK_Tab, kVK_LeftArrow, kVK_RightArrow, kVK_UpArrow, kVK_DownArrow]

    /// ⌃Tab・⌃⇧Tab：NSWindow.sendEvent は「次・前の入力先へ移る」キー（selectNextKeyView・selectPreviousKeyView）として自分で使い、
    /// 編集画面の keyDown に渡さない（⌃＋矢印も同じ。⌃⌥→ などは 1 字動くだけだった）。キー割り当てに機能があるときだけ
    /// （「Windows」方式：次・前のウィンドウ、（矩形選択）単語の右端に移動 等）、ほかのキーと同じ道（KeyInput.swift）へ渡す。
    /// 割り当てがない・変換の途中・入力先が編集画面でないときは macOS のまま。
    /// メニューのキー（macOS のタブを使っているときの「次のタブを表示」等）はここより先に調べられるので変わらない
    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, event.modifierFlags.contains(.control), Self.focusKeys.contains(Int(event.keyCode)),
           let view = firstResponder as? EditorTextView, !view.hasMarkedText(), KeyCommands.command(for: event) != 0 {
            view.keyDown(with: event)
            return
        }
        if event.type == .leftMouseDown || event.type == .otherMouseDown { activatePane(under: event) }
        super.sendEvent(event)
    }

    /// 第 9 次全面测试（D94）：押したペインを作業中のペインにする。本文だけでなく、スクロールバー・ルーラー・中ボタンでも
    /// （原版 CEditView の WM_MOUSEACTIVATE → SetActivePane。ミニマップは除く）
    private func activatePane(under event: NSEvent) {
        guard attachedSheet == nil else { return }
        var view = contentView?.superview?.hitTest(event.locationInWindow)
        while let current = view, !(current is EditorPaneScrollView) { view = current.superview }
        if let pane = (view as? EditorPaneScrollView)?.documentView as? EditorTextView, firstResponder !== pane { makeFirstResponder(pane) }
    }

    // MARK: - フルスクリーン

    /// 「常に手前に表示」（段 .floating）の窓口を、macOS はフルスクリーンにしない・フルスクリーンから出さない（⌃⌘F が効かない）。
    /// 切り替える間だけ普通の段にして、終わったら戻す
    override func toggleFullScreen(_ sender: Any?) {
        if coversFullScreen {
            if TabGroup.leaveFullScreen(showing: self) { return }
            if let controller = windowController as? EditorWindowController { TabGroup.uncover(controller) }	// 下のフルスクリーンがもうない：もとの大きさから
        }
        guard level == .floating else { return super.toggleFullScreen(sender) }
        level = .normal
        let center = NotificationCenter.default
        var observers: [NSObjectProtocol] = []
        for name in [NSWindow.didEnterFullScreenNotification, NSWindow.didExitFullScreenNotification] {
            observers.append(center.addObserver(forName: name, object: self, queue: .main) { [weak self] _ in
                observers.forEach(center.removeObserver)
                self?.level = .floating
            })
        }
        super.toggleFullScreen(sender)
    }

    /// 同じ理由で、「フルスクリーンにする」「フルスクリーンをやめる」のメニューも灰色になる
    override func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        super.validateMenuItem(menuItem) || (level == .floating && menuItem.action == #selector(toggleFullScreen(_:)))
    }

    // MARK: - 出す・隠す

    override func order(_ place: NSWindow.OrderingMode, relativeTo otherWin: Int) {
        if place != .out { prepareToShow() }
        super.order(place, relativeTo: otherWin)
        ownedPanelsFollow()
    }

    /// タブをまとめるのをやめて、隠れていた窓口を一度に出しているところ（TabGroup.settingsChanged）
    static var isShowingHiddenTabs = false

    override var animationBehavior: NSWindow.AnimationBehavior {
        get { TabGroup.isGrouping || Self.isShowingHiddenTabs ? .none : super.animationBehavior }
        set { super.animationBehavior = newValue }
    }

    /// macOS の動きが終わったはずの時間（秒。動きは 0.4 秒ほど。単体テストで短くする）
    static var openingAnimationLimit: TimeInterval = 2

    /// 「開く」のパネルから開いたとき、macOS（QuickLook）は窓口が項目から広がる動きを付け、その間だけ窓口を一つ上の段（level）にする。
    /// 終わると元の段に戻すが、機械が忙しいとまれに戻さず、その窓口がいつもほかの窓口やパネルの前に残った（第 9 次）。残っていれば戻す。
    /// level：出す前の段。その後で変わっていれば（macOS が戻した・「常に手前に表示」にした）何もしない
    func endOpeningAnimation(restoring level: NSWindow.Level) {
        let raised = self.level
        guard raised != level else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.openingAnimationLimit) { [weak self] in
            if let self, self.level == raised { self.level = level }
        }
    }

    override func orderFront(_ sender: Any?) {
        prepareToShow()
        super.orderFront(sender)
        ownedPanelsFollow()
    }

    override func orderBack(_ sender: Any?) {
        prepareToShow()
        super.orderBack(sender)
        ownedPanelsFollow()
    }

    override func orderFrontRegardless() {
        prepareToShow()
        super.orderFrontRegardless()
        ownedPanelsFollow()
    }

    /// 今出す窓口を、入力先にしないで、この窓口のすぐ後ろに（SequentialOpener）
    static weak var showsBehind: NSWindow?
    /// 今出す窓口を、選ばないで、この窓口のすぐ左の macOS のタブに（SequentialOpener。1.0.2（卡死测试））
    static weak var showsAsTabOf: NSWindow?

    override func makeKeyAndOrderFront(_ sender: Any?) {
        if let front = Self.showsBehind { return order(.below, relativeTo: front.windowNumber) }
        if let front = Self.showsAsTabOf {
            prepareToShow()
            front.addTabbedWindow(self, ordered: .below)
            return ownedPanelsFollow()
        }
        prepareToShow()
        super.makeKeyAndOrderFront(sender)
        ownedPanelsFollow()
    }

    override func orderOut(_ sender: Any?) {
        super.orderOut(sender)
        ownedPanelsFollow()
    }

    /// この窓口の検索・置換・アウトラインの対話框は、窓口が見えている間だけ見せる（第 8 次全面测试 B17。SplitPanes.swift。
    /// 最小化は WindowBars.swift の setUpWindowBars）
    private func ownedPanelsFollow() {
        guard let shared = (windowController as? EditorWindowController)?.textView.windowShared else { return }
        if isVisible { shared.showPanelsWithWindow() } else { shared.hidePanelsWithWindow() }
    }
}

/// フルスクリーンのタブの上に重ねている間だけの、窓口の代理（EditorWindow.keepsFrame）：マウスで大きさを変えさせない
private final class CoveringWindowDelegate: NSObject, NSWindowDelegate {
    static let shared = CoveringWindowDelegate()

    func windowWillResize(_ sender: NSWindow, to frameSize: NSSize) -> NSSize { sender.inLiveResize ? sender.frame.size : frameSize }
    func windowShouldZoom(_ window: NSWindow, toFrame newFrame: NSRect) -> Bool { false }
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
    /// 今回もう手放した・絵がないと分かった窓口（手放しても絵が残る窓口で止まったり、同じ窓口を何度も調べたりしないように）
    private static var done: Set<ObjectIdentifier> = []
    /// 絵を持っているか調べた窓口の数（単体テスト用）
    private(set) static var examinedCount = 0

    /// タブを切り替えた：delay 秒の間切り替えがなければ手放し始める
    static func tabWasHidden() {
        done = []
        schedule(after: delay)
    }

    /// 編集画面が描かれた：隠れている窓口なら（入力ソース・フォント・設定の変更）、後でまた手放す
    static func viewWasDrawn(in window: NSWindow?) {
        guard let window = window as? EditorWindow, !window.isVisible, !window.isReleasingImages, TabGroup.isGrouping else { return }
        tabWasHidden()
    }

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

    /// 手放す窓口（最近手前に来た順で古いもの。先頭から limit 個まで）と、そのグループの見えている窓口
    static func targets(limit: Int = .max) -> [(window: EditorWindow, cover: NSWindow)] {
        // 全画面・ほかの操作スペースの窓口の後ろには出さない
        guard TabGroup.isGrouping, !NSApp.isHidden else { return [] }
        TabGroup.sync()
        var hidden: [(EditorWindow, NSWindow)] = []
        var seen = 0
        // グループと、その見えている窓口（いちばん最近のもの）は先に一度だけ調べておく：窓口ごとに調べると、
        // タブが 200 個なら 1 個手放すたびに 0.2 秒近く画面が止まっていた
        let entries = TabGroup.model.entries
        let controllers = TabGroup.controllers(entries.map(\.id))
        guard !controllers.contains(where: { $0.window?.isFullScreen == true }) else { return [] }	// フルスクリーンだったタブが隠れているときに窓口を出し入れすると、macOS がだれもいないフルスクリーンの操作スペースで止まる（画面が真っ黒になる）
        let groups = Dictionary(entries.map { ($0.id, $0.group) }, uniquingKeysWith: { first, _ in first })
        var covers: [Int: NSWindow] = [:]
        for controller in controllers {
            guard let window = controller.window, window.isVisible, let group = groups[ObjectIdentifier(controller)], covers[group] == nil else { continue }
            covers[group] = window
        }
        for controller in controllers {
            guard let window = controller.window as? EditorWindow, !window.isVisible, !window.isMiniaturized else { continue }
            seen += 1
            guard seen > keepRecent, !done.contains(ObjectIdentifier(window)), window.canReleaseImages else { continue }
            examinedCount += 1
            guard window.holdsImages else { done.insert(ObjectIdentifier(window)); continue }
            guard let group = groups[ObjectIdentifier(controller)], let cover = covers[group],
                  cover.isOnActiveSpace, !cover.styleMask.contains(.fullScreen), cover.attachedSheet == nil else { continue }
            hidden.append((window, cover))
            if hidden.count >= limit { break }
        }
        return hidden
    }

    /// 一つ手放す。まだあれば true
    @discardableResult
    static func releaseNext() -> Bool {
        let list = targets(limit: 2)	// 今回の一つと、まだあるか
        guard let first = list.first else { return false }
        done.insert(ObjectIdentifier(first.window))
        first.window.releaseImages(behind: first.cover)
        return list.count > 1
    }
}
