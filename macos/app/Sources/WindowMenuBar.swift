// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge

/// 編集窓口の中のメニューバー（Windows 版と同じ見た目：タイトルバーとツールバーの間の「ファイル(F) 編集(E) …」の行）。
///
/// - 中身は macOS の画面上部のメニューバー（MainMenuBuilder：共通設定『メインメニュー』の MainMenu.ini）と同じもの。
///   App メニュー（macOS の決まり）を除いた最上位のメニューを並べ、押すとそのメニュー（NSApp.mainMenu の同じ NSMenu）を下に開く。
///   項目・順序・サブメニュー・ショートカット・使える／使えないの状態はいつも上部のメニューバーと同じ。
/// - 文字の大きさ・高さはタブバーと同じく Windows 版の 9pt を Mac の小さいシステムフォントに。項目の左右の余白は Windows 版のメニューバーと同じ。
///   幅に入りきらないときは Windows 版と同じく次の段に折り返す。
/// - メニューを開いている間にマウスをほかの項目へ動かすと、そのメニューに切り替わる（Windows 版のメニューバーと同じ）。
/// - 表示するかは共通設定『ウィンドウ』「メニューバー表示(M)」（Mac 版で追加。既定は表示。原版は常に表示）。
final class WindowMenuBarView: NSView, WindowBarSizing {
    /// 文字（原版のメニューの 9pt。タブバーと同じ）
    static let font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
    /// 項目の左右の余白（Windows 版：文字の前後に 8px 程度）
    static let itemPadding: CGFloat = 8
    /// 一段の高さ（Windows 版の SM_CYMENU 20px と同じ）
    static var rowHeight: CGFloat { max(20, ceil(font.ascender - font.descender) + 6) }

    /// 並べる項目（最上位のメニュー）
    struct Item {
        let title: String
        let tag: Int
        let menu: NSMenu
        /// 最上位に直接置いた機能（第 8 次全面测试 C10）：押すとメニューを開かずに実行する。メニューなら nil
        var command: NSMenuItem? { (menu as? MainMenuBuilder.TopCommandMenu)?.command }
    }

    private(set) var items: [Item] = []
    /// 第 70 步（差異表 41）：ステータスバーを隠したときのカーソル位置の情報（右端に出す。原版 CEditWnd::PrintMenubarMessage）
    var caretInfo = "" {
        didSet {
            if oldValue != caretInfo {
                setAccessibilityValue(caretInfo)
                needsDisplay = true
            }
        }
    }
    /// カーソル位置の情報の文字（原版 ＭＳ ゴシック 9pt）
    static let caretInfoFont = NSFont.monospacedSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)

    /// カーソル位置の情報を書く所（最後の段の右端。右の余白は原版 SM_CXSIZEFRAME + 2）
    var caretInfoRect: NSRect? {
        guard !caretInfo.isEmpty else { return nil }
        let size = (caretInfo as NSString).size(withAttributes: [.font: Self.caretInfoFont])
        let row = Self.rowHeight
        return NSRect(x: bounds.maxX - ceil(size.width) - 6, y: bounds.maxY - row + ((row - ceil(size.height)) / 2).rounded(.down),
                      width: ceil(size.width), height: ceil(size.height))
    }
    private var itemRects: [NSRect] = []
    private var titleViews: [MenuBarTitleView] = []
    private var trackingArea: NSTrackingArea?
    /// マウスが上にある項目
    private(set) var hoverIndex: Int?
    /// 開いているメニューの項目
    private(set) var openIndex: Int?
    /// メニューを開いている間に移った項目（閉じた後に開く）
    private var pendingIndex: Int?
    /// 編集画面。メニューの機能（宛先なし）はここから応答の連鎖をたどる
    /// （このビューで開いたメニューの機能はこのビューの連鎖に送られる。上部のメニューバーと同じく編集画面へ）
    /// （AppKit は addSubview で親のビューを次に設定するので、設定のたびに編集画面に置き換える）
    weak var textView: NSView? {
        didSet { super.nextResponder = textView ?? superview }
    }

    override var nextResponder: NSResponder? {
        get { textView ?? super.nextResponder }
        set { super.nextResponder = textView ?? newValue }
    }

    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        if let textView { super.nextResponder = textView }
    }

    init(menu: NSMenu? = NSApp.mainMenu) {
        super.init(frame: NSRect(x: 0, y: 0, width: 400, height: Self.rowHeight))
        setAccessibilityElement(true)
        setAccessibilityIdentifier("windowMenuBar")
        setAccessibilityRole(.group)
        setAccessibilityLabel(L10n.tr("メニューバー", comment: "編集窓口の中のメニューバー（アクセシビリティ）"))
        reload(from: menu)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override var isFlipped: Bool { true }

    /// 項目を作り直す（上部のメニューバーを作り直したとき）。最初の App メニューは並べない。
    /// 文字は Windows 版と同じくアクセスキー付き（「ファイル(F)」。原版 CKeyBind::MakeMenuLabel。上部のメニューバーは名前だけ）
    func reload(from menu: NSMenu? = NSApp.mainMenu) {
        // MainMenuBuilder は最上位の項目ごとに 1 つ作る：同じ順で名前とアクセスキーを取る
        let entries = EditorCore.mainMenu.filter(MainMenuBuilder.makesTopItem)
        let topItems = Array((menu?.items ?? []).dropFirst())
        let parentheses = Self.keyParentheses
        items = topItems.enumerated().compactMap { index, item in
            guard let submenu = item.submenu, !item.isHidden else { return nil }
            var title = item.title
            if index < entries.count, entries[index].command == item.tag {
                title = Self.label(name: RecentMenu.labelWithoutMnemonic(entries[index].name), key: entries[index].accessKey,
                                   parentheses: parentheses)
            }
            return Item(title: title, tag: item.tag, menu: submenu)
        }
        titleViews.forEach { $0.removeFromSuperview() }
        titleViews = items.enumerated().map { index, item in
            let view = MenuBarTitleView(bar: self, index: index, title: item.title, tag: item.tag, isMenu: item.command == nil)
            addSubview(view)
            return view
        }
        hoverIndex = nil
        arrangeItems()
        needsDisplay = true
    }

    /// 共通設定『メインメニュー』「()付きでアクセスキーを表示」（bKeyParentheses。原版 m_bMainMenuKeyParentheses）
    static var keyParentheses: Bool {
        Ini.mainMenu.bool("bKeyParentheses", default: true)
    }

    /// 表示する文字（原版 CKeyBind::MakeMenuLabel の結果から & を除いたもの。Windows 版は Alt を押すまで下線を出さない）：
    /// 名前に同じ字がある（括弧なしの設定のとき）・「(」の後にある → 名前のまま、末尾が「...」→「名前(K)...」、それ以外 →「名前(K)」
    static func label(name: String, key: String, parentheses: Bool) -> String {
        guard let k = key.first else { return name }
        if !parentheses && (name.contains(k) || name.contains(Character(k.lowercased()))) {
            return name
        }
        if let open = name.firstIndex(of: "("), name[open...].contains(k) {
            return name
        }
        if name.hasSuffix("...") {
            return String(name.dropLast(3)) + "(\(key))..."
        }
        return name + "(\(key))"
    }

    // MARK: - 並べる（Windows 版：左から順に、入りきらないときは次の段）

    static func titleWidth(_ title: String) -> CGFloat {
        // 性能第 4 步：並べるたび（窓口を開く・大きさを変える）に全部の項目の幅を測っていた。字体は決まっているので覚えておく
        if let width = titleWidths[title] { return width }
        let width = ceil((title as NSString).size(withAttributes: [.font: font]).width)
        titleWidths[title] = width
        return width
    }
    private static var titleWidths: [String: CGFloat] = [:]

    private func layoutRects(width: CGFloat) -> [NSRect] {
        var rects: [NSRect] = []
        var x: CGFloat = 0, y: CGFloat = 0
        for item in items {
            let w = Self.titleWidth(item.title) + Self.itemPadding * 2
            if x > 0 && x + w > width {
                x = 0
                y += Self.rowHeight
            }
            rects.append(NSRect(x: x, y: y, width: w, height: Self.rowHeight))
            x += w
        }
        return rects
    }

    func fittingHeight(forWidth width: CGFloat) -> CGFloat {
        (layoutRects(width: width).map(\.maxY).max() ?? 0).rounded(.up).clamped(min: Self.rowHeight)
    }

    override func layout() {
        super.layout()
        arrangeItems()
    }

    override func resizeSubviews(withOldSize oldSize: NSSize) {
        arrangeItems()
    }

    private func arrangeItems() {
        itemRects = layoutRects(width: bounds.width)
        for (view, rect) in zip(titleViews, itemRects) { view.frame = rect }
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways], owner: self)
        addTrackingArea(area)
        trackingArea = area
    }

    /// 項目の範囲（このビューの座標）
    func rect(ofItem index: Int) -> NSRect? {
        index < itemRects.count ? itemRects[index] : nil
    }

    func index(at point: NSPoint) -> Int? {
        itemRects.firstIndex { $0.contains(point) }
    }

    // MARK: - 描画（Windows 10 のメニューバー：背景は窓口の色、マウスの下・開いている項目は薄い青）

    override func draw(_ dirtyRect: NSRect) {
        NSColor.windowBackgroundColor.setFill()
        bounds.fill()
        for (i, item) in items.enumerated() where i < itemRects.count {
            let rect = itemRects[i]
            if i == openIndex || (openIndex == nil && i == hoverIndex) {
                let colors = Self.highlightColors(open: i == openIndex, dark: isDark)
                colors.fill.setFill()
                rect.fill()
                colors.border.setFill()
                rect.frame(withWidth: 1)
            }
            let attrs: [NSAttributedString.Key: Any] = [.font: Self.font, .foregroundColor: NSColor.labelColor]
            let size = (item.title as NSString).size(withAttributes: attrs)
            let point = NSPoint(x: rect.minX + Self.itemPadding, y: rect.minY + ((rect.height - size.height) / 2).rounded(.down))
            (item.title as NSString).draw(at: point, withAttributes: attrs)
        }
        if let rect = caretInfoRect {
            // 原版：ダイアログの背景色で塗ってから書く（ETO_OPAQUE）
            NSColor.windowBackgroundColor.setFill()
            rect.fill()
            (caretInfo as NSString).draw(at: rect.origin, withAttributes: [.font: Self.caretInfoFont, .foregroundColor: NSColor.labelColor])
        }
    }

    private var isDark: Bool {
        effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
    }

    /// マウスの下（open: false）・開いている（open: true）項目の色。明るいときは Windows 10 のメニューバーと同じ
    static func highlightColors(open: Bool, dark: Bool) -> (fill: NSColor, border: NSColor) {
        if dark {
            return (NSColor.controlAccentColor.withAlphaComponent(open ? 0.40 : 0.25), NSColor.controlAccentColor.withAlphaComponent(open ? 0.70 : 0.45))
        }
        func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> NSColor { NSColor(srgbRed: r / 255, green: g / 255, blue: b / 255, alpha: 1) }
        return open ? (rgb(204, 232, 255), rgb(153, 209, 255)) : (rgb(229, 243, 255), rgb(204, 232, 255))
    }

    // MARK: - マウス

    override func mouseMoved(with event: NSEvent) {
        setHover(index(at: convert(event.locationInWindow, from: nil)))
    }

    override func mouseEntered(with event: NSEvent) {
        setHover(index(at: convert(event.locationInWindow, from: nil)))
    }

    override func mouseExited(with event: NSEvent) {
        setHover(nil)
    }

    private func setHover(_ index: Int?) {
        guard hoverIndex != index else { return }
        hoverIndex = index
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        guard let index = index(at: convert(event.locationInWindow, from: nil)) else { return }
        openMenu(at: index)
    }

    /// 窓口が手前にないときの最初のクリックでも開く（Windows 版と同じ）
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // MARK: - メニューを開く

    /// テスト用：メニューを開く代わりに呼ぶ（nil のときは本当に開く）
    static var popUpForTesting: ((NSMenu, NSPoint, NSView) -> Void)?
    /// テスト用：最上位の機能を実行する代わりに呼ぶ
    static var performForTesting: ((NSMenuItem) -> Void)?

    /// 最上位に直接置いた機能を実行する（第 8 次全面测试 C10。原版：メニューバーの MF_STRING の項目を押すと WM_COMMAND）
    private func performCommand(_ command: NSMenuItem) {
        prepareResponder()
        if let hook = Self.performForTesting { hook(command); return }
        command.menu?.update()	// 使える・使えないを今の状態で決める
        guard command.isEnabled, command.action != nil, let menu = command.menu else { NSSound.beep(); return }
        // メニューから選んだときと同じ知らせ（willSendActionNotification）も出る：キーマクロの記録、インクリメンタルサーチを抜ける 等
        menu.performActionForItem(at: menu.index(of: command))
    }

    /// index の項目のメニューを項目の左下に開く。開いている間にほかの項目へ移ったら、閉じてからその項目のメニューを開く
    func openMenu(at index: Int) {
        if index < items.count, let command = items[index].command {
            performCommand(command)
            return
        }
        var next: Int? = index
        while let current = next, current < items.count, let rect = rect(ofItem: current) {
            next = nil
            pendingIndex = nil
            openIndex = current
            hoverIndex = current
            needsDisplay = true
            displayIfNeeded()
            let menu = Self.menuToShow(items[current].menu)
            let origin = NSPoint(x: rect.minX, y: rect.maxY)
            // メニューの機能・使える状態は手前の窓口の編集画面で決まる：開く前にこの窓口を手前に（裏の窓口のメニューバーを押したとき）、
            // 入力先がどこにもない（窓口自身・このバー）ときは編集画面に戻す
            prepareResponder()
            if let popUp = Self.popUpForTesting {
                popUp(menu, origin, self)
            } else {
                let timer = watchMouseWhileOpen(menu: menu, current: current)
                menu.popUp(positioning: nil, at: origin, in: self)
                timer.invalidate()
            }
            openIndex = nil
            next = pendingIndex
            pendingIndex = nil
        }
        // 閉じた後のマウスの位置で薄い色を付け直す
        if let window {
            hoverIndex = self.index(at: convert(window.mouseLocationOutsideOfEventStream, from: nil))
        }
        needsDisplay = true
    }

    /// 第 91 步：窓口の中で開くメニュー。ヘルプ（NSApp.helpMenu）は macOS が特別に扱う（上に検索欄を付ける）メニューで、
    /// 窓口の中で開くと項目が灰色になり、押しても何も起きなかった。ヘルプだけ写しを開く（検索欄など項目でないものは除く。
    /// 開くたびに作り直すので、共通設定『メインメニュー』の変更にも付いていく）。ほかのメニューは delegate・windowsMenu で
    /// 中身を作るので写さない
    static func menuToShow(_ menu: NSMenu) -> NSMenu {
        guard menu === NSApp.helpMenu, let copy = menu.copy() as? NSMenu else { return menu }
        for item in copy.items.reversed() where item.view != nil {
            copy.removeItem(item)
        }
        return copy
    }

    private func prepareResponder() {
        guard let window else { return }
        if !window.isKeyWindow { window.makeKeyAndOrderFront(nil) }
        if let textView, window.firstResponder === window || window.firstResponder === self || window.firstResponder == nil {
            window.makeFirstResponder(textView)
        }
    }

    /// メニューを開いている間、マウスがほかの項目に来たらそのメニューへ切り替える（メニューの追跡中も動くタイマー）
    private func watchMouseWhileOpen(menu: NSMenu, current: Int) -> Timer {
        let timer = Timer(timeInterval: 0.05, repeats: true) { [weak self, weak menu] _ in
            guard let self, let window = self.window else { return }
            let point = self.convert(window.mouseLocationOutsideOfEventStream, from: nil)
            if let index = self.index(at: point), index != current, self.items[index].command == nil {
                self.switchMenu(to: index, closing: menu)
            }
        }
        RunLoop.current.add(timer, forMode: .common)
        RunLoop.current.add(timer, forMode: .eventTracking)
        return timer
    }

    /// 開いているメニューを閉じて、閉じた後に index のメニューを開く
    func switchMenu(to index: Int, closing menu: NSMenu?) {
        guard pendingIndex == nil else { return }
        pendingIndex = index
        menu?.cancelTrackingWithoutAnimation()
    }

    // MARK: - アクセシビリティ

    override func accessibilityChildren() -> [Any]? {
        titleViews
    }
}

/// メニューバーの 1 項目（アクセシビリティの要素。押すとメニューを開く。描画は WindowMenuBarView）
final class MenuBarTitleView: NSView {
    weak var bar: WindowMenuBarView?
    let index: Int

    init(bar: WindowMenuBarView, index: Int, title: String, tag: Int, isMenu: Bool = true) {
        self.bar = bar
        self.index = index
        super.init(frame: .zero)
        setAccessibilityElement(true)
        setAccessibilityRole(isMenu ? .menuButton : .button)
        setAccessibilityLabel(title)
        setAccessibilityTitle(title)
        setAccessibilityIdentifier("windowMenuBar.\(tag)")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override var isFlipped: Bool { true }

    /// マウスは WindowMenuBarView が受ける
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func accessibilityPerformPress() -> Bool {
        guard let bar else { return false }
        DispatchQueue.main.async { bar.openMenu(at: self.index) }
        return true
    }
}

private extension CGFloat {
    func clamped(min lower: CGFloat) -> CGFloat { Swift.max(self, lower) }
}

// MARK: - 表示の設定

/// 「メニューバー表示」（Mac 版で追加した共通設定。sakura.ini にはないので App の設定（UserDefaults）に置く。既定は表示）
enum WindowMenuBarSettings {
    static let defaultsKey = "SakuraShowWindowMenuBar"
    /// 共通設定の窓口での節と項目（CoreCommonSettingsStore が UserDefaults に読み書きする）
    static let section = "Mac"
    static let key = "bDispMENUBAR"

    /// テスト中の値（ユーザーの設定を変えない。起動ごとに既定の表示から）
    private static var testingValue = true
    /// 界面测试・单元测试（App がテストの宿主のときも）
    private static let isTesting = UserDefaults.standard.bool(forKey: "SakuraUITesting")	// UITesting.isEnabled と同じ（单元测试の対象に UITesting.swift はない）
        || ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil || NSClassFromString("XCTestCase") != nil

    static var isOn: Bool {
        get {
            if isTesting { return testingValue }
            return UserDefaults.standard.object(forKey: defaultsKey) as? Bool ?? true
        }
        set {
            if isTesting {
                testingValue = newValue
            } else {
                UserDefaults.standard.set(newValue, forKey: defaultsKey)
            }
        }
    }

    /// 共通設定の節「Mac」の値（sakura.ini の書き方）
    static func value(key: String) -> String? {
        key == Self.key ? (isOn ? "1" : "0") : nil
    }

    static func setValues(_ values: [String: String]) -> Bool {
        guard values.keys.allSatisfy({ $0 == key }) else { return false }
        if let value = values[key] {
            isOn = (Int(value.trimmingCharacters(in: .whitespaces)) ?? 0) != 0
        }
        return true
    }
}
