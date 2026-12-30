// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge

/// 窓口の並べ方（计划第 60 步。原版 CViewCommander_Window.cpp の Command_CASCADE・TILE_V・TILE_H・MAXIMIZE_V・MAXIMIZE_H、
/// Command_WINMAXIMIZE・WINMINIMIZE・WINRESTORE・MINIMIZE_ALL、CEditWnd::WindowTopMost）。
///
/// 位置の計算は窓口なしで単体テストできるように、ここでは Windows と同じ「左上が原点、下が正」の座標
/// （作業領域の左上が (0, 0)）で行う。画面の座標（左下が原点）へは screenFrame(_:in:) で直す
enum WindowArrange {
    /// 重ねて表示（原版 Command_CASCADE）：大きさは作業領域の 4/5。delta ずつずらし、右下からはみ出たら左上に戻る
    /// （2 周目からは delta × 周回数だけ右から始める）。並びの最後が今の窓口（いちばん手前）
    static func cascadeFrames(count: Int, desktop: NSSize, wDelta: Int, hDelta: Int) -> [NSRect] {
        let desktopWidth = Int(desktop.width), desktopHeight = Int(desktop.height)
        let width = desktopWidth * 4 / 5
        let height = desktopHeight * 4 / 5
        var wOffset = 0, hOffset = 0
        var roundtrip = 0
        let swOffset = wDelta
        var frames: [NSRect] = []
        for _ in 0..<max(0, count) {
            if wOffset + width > desktopWidth || hOffset + height > desktopHeight {
                roundtrip += 1
                if desktopWidth - swOffset * roundtrip < width {
                    roundtrip = 0	// これ以上右にずらせないときは左上に戻る
                }
                wOffset = swOffset * roundtrip
                hOffset = 0
            }
            frames.append(NSRect(x: wOffset, y: hOffset, width: width, height: height))
            wOffset += wDelta
            hOffset += hDelta
        }
        return frames
    }

    /// 上下に並べて表示（原版 Command_TILE_V）：幅は作業領域いっぱい、高さは等分
    static func tileVerticalFrames(count: Int, desktop: NSSize) -> [NSRect] {
        guard count > 0 else { return [] }
        let height = Int(desktop.height) / count
        return (0..<count).map { NSRect(x: 0, y: height * $0, width: Int(desktop.width), height: height) }
    }

    /// 左右に並べて表示（原版 Command_TILE_H）：高さは作業領域いっぱい、幅は等分
    static func tileHorizontalFrames(count: Int, desktop: NSSize) -> [NSRect] {
        guard count > 0 else { return [] }
        let width = Int(desktop.width) / count
        return (0..<count).map { NSRect(x: width * $0, y: 0, width: width, height: Int(desktop.height)) }
    }

    /// 並べる順（原版 TILE_V・TILE_H：今の窓口を先頭に。先頭だったものは今の窓口の場所へ）
    static func tileOrder<T>(_ items: [T], isCurrent: (T) -> Bool) -> [T] {
        var result: [T] = []
        for item in items {
            if isCurrent(item) {
                if result.isEmpty {
                    result.append(item)
                } else {
                    result.append(result[0])
                    result[0] = item
                }
            } else {
                result.append(item)
            }
        }
        return result
    }

    /// 重ねる順（原版 CASCADE：今の窓口を最後に）
    static func cascadeOrder<T>(_ items: [T], isCurrent: (T) -> Bool) -> [T] {
        items.filter { !isCurrent($0) } + items.filter(isCurrent)
    }

    /// 縦方向に最大化（原版 Command_MAXIMIZE_V）：左右はそのまま、上下は作業領域いっぱい（画面の座標）
    static func maximizeVertically(_ frame: NSRect, visible: NSRect) -> NSRect {
        NSRect(x: frame.minX, y: visible.minY, width: frame.width, height: visible.height)
    }

    /// 横方向に最大化（原版 Command_MAXIMIZE_H）：上下はそのまま、左右は作業領域いっぱい（画面の座標）
    static func maximizeHorizontally(_ frame: NSRect, visible: NSRect) -> NSRect {
        NSRect(x: visible.minX, y: frame.minY, width: visible.width, height: frame.height)
    }

    /// 左上原点の座標 → 画面の座標
    static func screenFrame(_ rect: NSRect, in visible: NSRect) -> NSRect {
        NSRect(x: visible.minX + rect.minX, y: visible.maxY - rect.minY - rect.height, width: rect.width, height: rect.height)
    }

    /// 並べる窓口（原版 GetOpenedWindowArr：開いた順。最小化・非表示の窓口は除く）。
    /// 第 8 次全面测试（C35）：macOS のタブは見えているものだけ（同じ窓口なので）、全画面の窓口も除く
    static func arrangeableControllers() -> [EditorWindowController] {
        EditorWindowController.allControllers.filter { controller in
            guard let window = controller.window else { return false }
            return window.isVisible && !window.isMiniaturized && !window.fillsScreen && !isBackgroundTab(window)
        }
    }

    /// macOS のタブで、今は見えていないもの
    static func isBackgroundTab(_ window: NSWindow) -> Bool {
        guard let tabs = window.tabbedWindows, tabs.count > 1, let selected = window.tabGroup?.selectedWindow else { return false }
        return selected !== window
    }

    /// 窓口がいちばん多く掛かっている画面の作業領域。どの画面にも掛かっていなければ、いちばん近い画面（原版 MONITOR_DEFAULTTONEAREST）
    static func nearestWorkArea(to frame: NSRect,
                                screens: [(frame: NSRect, visible: NSRect)] = NSScreen.screens.map { ($0.frame, $0.visibleFrame) }) -> NSRect? {
        func overlap(_ screen: NSRect) -> CGFloat {
            let part = screen.intersection(frame)
            return part.isNull ? 0 : part.width * part.height
        }
        func distance(_ screen: NSRect) -> CGFloat {
            hypot(max(screen.minX - frame.midX, 0, frame.midX - screen.maxX), max(screen.minY - frame.midY, 0, frame.midY - screen.maxY))
        }
        if let most = screens.max(by: { overlap($0.frame) < overlap($1.frame) }), overlap(most.frame) > 0 { return most.visible }
        return screens.min { distance($0.frame) < distance($1.frame) }?.visible
    }

    /// 作業領域の中に収める（原版 CEditWnd::_AdjustInMonitor：右下にはみ出したらずらし、左上にはみ出したら左上に合わせ、大きすぎたら縮める）
    static func adjustedInWorkArea(_ frame: NSRect, work: NSRect) -> NSRect {
        var left = frame.minX, right = frame.maxX, top = frame.maxY, bottom = frame.minY	// 画面の座標（上が大きい）
        if bottom < work.minY { top += work.minY - bottom; bottom = work.minY }
        if right > work.maxX { left -= right - work.maxX; right = work.maxX }
        if top > work.maxY { bottom -= top - work.maxY; top = work.maxY }
        if left < work.minX { right += work.minX - left; left = work.minX }
        bottom = max(bottom, work.minY)
        right = min(right, work.maxX)
        return NSRect(x: left, y: bottom, width: right - left, height: top - bottom)
    }

    /// 覚えていた位置が、どの画面にも掛からなくなっていれば（ディスプレイを外した）、いちばん近い画面の中へ
    static func onScreen(_ frame: NSRect,
                         screens: [(frame: NSRect, visible: NSRect)] = NSScreen.screens.map { ($0.frame, $0.visibleFrame) }) -> NSRect {
        guard !screens.contains(where: { $0.frame.intersects(frame) }), let work = nearestWorkArea(to: frame, screens: screens) else { return frame }
        return adjustedInWorkArea(frame, work: work)
    }

    /// 作業領域（原版 GetMonitorWorkRect：今の窓口のある画面の、Dock・メニューバーを除いた範囲）
    static func workArea(for window: NSWindow?) -> NSRect {
        (window?.screen ?? NSScreen.main)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
    }

    /// その点のある画面の作業領域（原版 GetMonitorWorkRect）
    static func workArea(at point: NSPoint) -> NSRect {
        NSScreen.screens.first { NSMouseInRect(point, $0.frame, false) }?.visibleFrame ?? workArea(for: nil)
    }
}

extension NSWindow {
    var isFullScreen: Bool { styleMask.contains(.fullScreen) }

    /// フルスクリーンの窓口と、その上に重ねているタブ
    var fillsScreen: Bool { isFullScreen || (self as? EditorWindow)?.coversFullScreen == true }
}

extension EditorWindowController {
    /// 最大化している（Mac 版：作業領域いっぱいの大きさ）
    var isMaximized: Bool {
        guard let window, frameBeforeMaximize != nil else { return false }
        return window.frame == WindowArrange.workArea(for: window)
    }

    /// 最大化（原版 Command_WINMAXIMIZE：SW_MAXIMIZE）。Mac 版は作業領域いっぱいにして、元の大きさを覚える
    func maximizeWindow() {
        guard let window else { return }
        if window.isMiniaturized { window.deminiaturize(nil) }
        let area = WindowArrange.workArea(for: window)
        if window.frame != area {
            frameBeforeMaximize = window.frame
            window.setFrame(area, display: true)
        }
        window.makeKeyAndOrderFront(nil)
    }

    /// 最小化（原版 Command_WINMINIMIZE：SW_MINIMIZE）
    func minimizeWindow() {
        window?.miniaturize(nil)
    }

    /// 元に戻す（原版 Command_WINRESTORE：SW_RESTORE）：最小化していれば戻す、最大化していれば元の大きさ
    func restoreWindow() {
        guard let window else { return }
        if window.isMiniaturized {
            window.deminiaturize(nil)
            return
        }
        if isMaximized, let frame = frameBeforeMaximize {
            window.setFrame(frame, display: true)
        }
        frameBeforeMaximize = nil
    }

    /// 並べる前に最大化を元に戻す（原版 SW_RESTORE）
    func restoreFromMaximized() {
        if isMaximized { restoreWindow() }
        frameBeforeMaximize = nil
    }

    // MARK: - 常に手前に表示（原版 CEditWnd::WindowTopMost）

    var isTopMost: Bool { window?.level == .floating }

    /// 第 7 次全面重测（S37）：新しい窓口は、同じグループの今の先頭の窓口の「常に手前に表示」を引き継ぐ
    /// （原版 CEditWnd::Create：m_bDispTabWnd && !m_bDispTabWndMultiWin のとき）
    func inheritTopMost() {
        guard TabGroup.isGrouping, let window, let group = TabGroup.group(of: self),
              let top = TabGroup.controllers(TabGroup.model.recent(inGroup: group)).first(where: { $0 !== self }) else { return }
        window.level = top.isTopMost ? .floating : .normal
    }

    /// top：0 切り替え、1 手前に表示、2 解除、ほかは何もしない
    func setTopMost(_ top: Int) {
        guard let window else { return }
        var mode = top
        if mode == 0 { mode = isTopMost ? 2 : 1 }
        let level: NSWindow.Level
        switch mode {
        case 1: level = .floating
        case 2: level = .normal
        default: return
        }
        window.level = level
        // タブまとめ時は全ウィンドウで同期する（原版 2007.05.18 ryoji）。macOS の窓口のタブも同じ。
        // ほかのグループの窓口はそのまま（原版 IsSameGroup。第 8 次全面测试 C11）
        var others: [NSWindow] = window.tabbedWindows ?? []
        if TabGroup.isGrouping, let group = TabGroup.group(of: self) {
            others += TabGroup.controllers(TabGroup.model.recent(inGroup: group)).compactMap(\.window)
        }
        for other in others where other !== window {
            other.level = level
        }
        DialogsOverTopMost.topMostChanged()
    }
}

/// 「常に手前に表示」の編集の窓口があるとき、ほかの窓口（ダイアログ・ヘルプなど）をその一つ上の段に出す。
/// 原版のダイアログは編集の窓口が持つ窓口なので、いつも編集の窓口より上にある。Mac では段（level）の低い窓口は後ろに隠れてしまう
enum DialogsOverTopMost {
    private static var observer: NSObjectProtocol?
    private static let raised = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 1)
    private static let base = NSMapTable<NSWindow, NSNumber>.weakToStrongObjects()	// 上げた窓口の、もとの段

    /// 「常に手前に表示」を切り替えた。一度も使わなければ何もしない
    static func topMostChanged() {
        if observer == nil {
            observer = NotificationCenter.default.addObserver(forName: NSWindow.didBecomeKeyNotification, object: nil, queue: nil) { _ in adjustAll() }
        }
        adjustAll()
    }

    private static func adjustAll() {
        let top = NSApp.windows.contains { $0 is EditorWindow && $0.isVisible && $0.level == .floating }
        for window in NSApp.windows where !(window is EditorWindow) && window.canBecomeKey && window.sheetParent == nil && window.parent == nil {
            if top, window.isVisible, window.level.rawValue < raised.rawValue {
                base.setObject(NSNumber(value: window.level.rawValue), forKey: window)
                window.level = raised
            } else if !top, let level = base.object(forKey: window) {
                base.removeObject(forKey: window)
                window.level = NSWindow.Level(rawValue: level.intValue)
            }
        }
    }
}

extension EditorTextView {
    /// 窓口の機能（Funccode_x.hsrc）
    static let winMaximizeCode = 32820, winMinimizeCode = 32821, winRestoreCode = 32822
    static let cascadeCode = 31330, tileVCode = 31331, tileHCode = 31332, topMostCode = 31334
    static let maximizeVCode = 31350, minimizeAllCode = 31351, maximizeHCode = 31352

    private var arrangeController: EditorWindowController? {
        window?.windowController as? EditorWindowController
    }

    /// 最大化（F_WINMAXIMIZE）・最小化（F_WINMINIMIZE）・元に戻す（F_WINRESTORE）
    @objc func windowSizeCommand(_ sender: Any?) {
        guard let code = Self.commandCode(of: sender), let controller = arrangeController, window?.fillsScreen != true else { return }
        switch code {
        case Self.winMaximizeCode: controller.maximizeWindow()
        case Self.winMinimizeCode: controller.minimizeWindow()
        case Self.winRestoreCode: controller.restoreWindow()
        default: break
        }
    }

    /// 常に手前に表示（F_TOPMOST。メニュー・キーからは切り替え）
    @objc func toggleTopMost(_ sender: Any?) {
        arrangeController?.setTopMost(0)
    }

    /// 重ねて表示（F_CASCADE）
    @objc func cascadeWindows(_ sender: Any?) {
        guard window?.fillsScreen != true else { return }	// 第 8 次全面测试（C35）
        let current = arrangeController
        let controllers = WindowArrange.cascadeOrder(WindowArrange.arrangeableControllers()) { $0 === current }
        guard !controllers.isEmpty else { return }
        let area = WindowArrange.workArea(for: window)
        // ずらす幅：原版はタイトルバーのボタンの大きさ + 枠。Mac 版はタイトルバーの高さ
        let titleBar = window.map { $0.frame.height - $0.contentLayoutRect.height } ?? 28
        let delta = Int(max(1, titleBar.rounded()))
        let frames = WindowArrange.cascadeFrames(count: controllers.count, desktop: area.size, wDelta: delta, hDelta: delta)
        for controller in controllers { controller.restoreFromMaximized() }
        // 奥から順に手前へ。最後（今の窓口）がいちばん手前
        for (controller, frame) in zip(controllers, frames) {
            controller.window?.setFrame(WindowArrange.screenFrame(frame, in: area), display: true)
            controller.window?.orderFront(nil)
        }
        controllers.last?.window?.makeKeyAndOrderFront(nil)
    }

    /// 上下に並べて表示（F_TILE_V）・左右に並べて表示（F_TILE_H）
    @objc func tileWindows(_ sender: Any?) {
        guard let code = Self.commandCode(of: sender), window?.fillsScreen != true else { return }
        let current = arrangeController
        let controllers = WindowArrange.tileOrder(WindowArrange.arrangeableControllers()) { $0 === current }
        guard !controllers.isEmpty else { return }
        let area = WindowArrange.workArea(for: window)
        let frames = code == Self.tileVCode
            ? WindowArrange.tileVerticalFrames(count: controllers.count, desktop: area.size)
            : WindowArrange.tileHorizontalFrames(count: controllers.count, desktop: area.size)
        for (controller, frame) in zip(controllers, frames) {
            controller.restoreFromMaximized()
            controller.window?.setFrame(WindowArrange.screenFrame(frame, in: area), display: true)
        }
        controllers.first?.window?.makeKeyAndOrderFront(nil)	// 原版 SetFocus( phwndArr[0] )
    }

    /// 縦方向に最大化（F_MAXIMIZE_V）・横方向に最大化（F_MAXIMIZE_H）
    @objc func maximizeDirection(_ sender: Any?) {
        guard let code = Self.commandCode(of: sender), let window, !window.fillsScreen else { return }
        let area = WindowArrange.workArea(for: window)
        let frame = code == Self.maximizeVCode
            ? WindowArrange.maximizeVertically(window.frame, visible: area)
            : WindowArrange.maximizeHorizontally(window.frame, visible: area)
        window.setFrame(frame, display: true)
    }

    /// すべて最小化（F_MINIMIZE_ALL）：見えている編集窓口を全部
    @objc func minimizeAllWindows(_ sender: Any?) {
        for window in EditorWindowController.allControllers.compactMap(\.window)
        where window.isVisible && !window.fillsScreen && !WindowArrange.isBackgroundTab(window) {
            window.miniaturize(nil)
        }
    }

    /// 常に手前に表示のメニュー：状態で名前が変わる（原版 SetMenuFuncSel：F_TOPMOST_SET・F_TOPMOST_REL）、手前のときは打勾（IsFuncChecked）
    func validateWindowArrangeMenuItem(_ item: NSMenuItem) -> Bool? {
        if item.action == #selector(toggleTopMost(_:)) {
            let on = arrangeController?.isTopMost ?? false
            let title = on ? L10n.tr("常に手前を解除", comment: "F_TOPMOST_REL") : L10n.tr("常に手前に表示", comment: "F_TOPMOST_SET")
            if item.title != title { item.title = title }
            item.state = on ? .on : .off
            return arrangeController != nil
        }
        let actions: [Selector] = [#selector(windowSizeCommand(_:)), #selector(cascadeWindows(_:)), #selector(tileWindows(_:)),
                                   #selector(maximizeDirection(_:)), #selector(minimizeAllWindows(_:))]
        guard let action = item.action, actions.contains(action) else { return nil }
        guard let window else { return false }
        // 第 8 次全面测试（C35）：全画面の窓口は大きさを変えられない（並べると画面の半分が黒くなった）。ほかの窓口の最小化はできる
        return !window.fillsScreen || action == #selector(minimizeAllWindows(_:))
    }
}

// MARK: - 第 70 步：ウィンドウサイズ継承（原版 CEditWnd::OnSize・CEditWnd::Create。差異表 23）

/// 共通設定『ウィンドウ』の「ウィンドウの位置と大きさ」の大きさ（bSaveWindowSize・nWinSizeType・nWinSizeCX・nWinSizeCY）
enum WindowSizeMemory {
    /// 原版 EWinSizeMode
    static let modeDefault = 0, modeSave = 1, modeSet = 2
    /// 原版 SIZE_RESTORED・SIZE_MAXIMIZED
    static let sizeRestored = 0, sizeMaximized = 2
    /// App 単体テストでは止める（窓を並べる・最大化するテストの後で、ほかのテストの窓の大きさが変わらないように）
    static var isEnabled = true

    /// 新しい窓の大きさ（原版 CEditWnd::_CreateMainWindow：指定なし以外は nWinSizeCX・CY。CW_USEDEFAULT は既定のまま）
    static func initialSize() -> NSSize? {
        guard isEnabled, Ini.common.int("bSaveWindowSize", default: 0) != modeDefault else { return nil }
        let width = Ini.common.int("nWinSizeCX", default: 0), height = Ini.common.int("nWinSizeCY", default: 0)
        guard width > 0, height > 0 else { return nil }
        return NSSize(width: min(width, maxLength), height: min(height, maxLength))
    }

    /// macOS の窓の幅・高さの上限（NSWindow の説明）。1.0.2：設定の値が Int32 の端に近いと、窓が一つも出なかったり、起動してすぐ終了したりした（卡死测试）
    static let maxLength = 10_000

    /// 新しい窓を最大化して開く（原版 CEditWnd::Create：指定なし以外で nWinSizeType が SIZE_MAXIMIZED）
    static func opensMaximized() -> Bool {
        isEnabled && Ini.common.int("bSaveWindowSize", default: 0) != modeDefault && Ini.common.int("nWinSizeType", default: 0) == sizeMaximized
    }

    /// 大きさが変わった（原版 CEditWnd::OnSize）：継承するときだけ覚える。最小化は覚えない、最大化は種類だけ
    static func remember(frame: NSRect, maximized: Bool, minimized: Bool) {
        guard isEnabled, !minimized, Ini.common.int("bSaveWindowSize", default: 0) == modeSave else { return }
        var values = ["nWinSizeType": String(maximized ? sizeMaximized : sizeRestored)]
        if !maximized {
            values["nWinSizeCX"] = String(Int(frame.width.rounded()))
            values["nWinSizeCY"] = String(Int(frame.height.rounded()))
        }
        let changed = values.contains { Ini.common.string($0.key) != $0.value }
        if changed { Ini.common.set(values) }
    }
}

/// 第 72 步（差異表 13）：ウィンドウ位置（共通設定『ウィンドウ』の「ウィンドウの位置」。原版 m_eSaveWindowPos・m_nWinPosX・m_nWinPosY）。
/// 位置は原版と同じくメイン画面の左上からの点（Windows のスクリーン座標）で覚える
enum WindowPosMemory {
    /// メイン画面（メニューバーのある画面）の枠。原版のスクリーン座標の原点はその左上
    private static var screenFrame: NSRect { NSScreen.screens.first?.frame ?? NSRect(x: 0, y: 0, width: 1440, height: 900) }

    /// 新しい窓の左上（原版 CEditWnd::_CreateMainWindow：指定なし以外は nWinPosX・nWinPosY）。指定なしと、まだ覚えていないとき（CW_USEDEFAULT）は nil
    static func initialTopLeft() -> NSPoint? {
        guard WindowSizeMemory.isEnabled, Ini.common.int("nSaveWindowPos", default: 0) != WindowSizeMemory.modeDefault else { return nil }
        let x = Ini.common.int("nWinPosX", default: 0), y = Ini.common.int("nWinPosY", default: 0)
        guard x != Int(Int32.min), y != Int(Int32.min) else { return nil }
        return topLeft(x: x, y: y)
    }

    /// 原版の座標（左上原点、y は下向き）→ Mac の窓の左上。
    /// 1.0.2：macOS の窓の位置の範囲（NSWindow の説明：±16,000）に収める。どの画面の外でもあり、macOS が画面の中へ戻す
    static func topLeft(x: Int, y: Int) -> NSPoint {
        let screen = screenFrame, range = -16_000...16_000
        return NSPoint(x: screen.minX + CGFloat(min(max(x, range.lowerBound), range.upperBound)),
                       y: screen.maxY - CGFloat(min(max(y, range.lowerBound), range.upperBound)))
    }

    /// Mac の窓の左上 → 原版の座標
    static func windowsPoint(of topLeft: NSPoint) -> (x: Int, y: Int) {
        let screen = screenFrame
        return (Int((topLeft.x - screen.minX).rounded()), Int((screen.maxY - topLeft.y).rounded()))
    }

    /// 動いた（原版 WM_MOVE）：継承するときだけ覚える。最大化・最小化のときは覚えない
    static func remember(frame: NSRect, maximized: Bool, minimized: Bool) {
        guard WindowSizeMemory.isEnabled, !minimized, !maximized, Ini.common.int("nSaveWindowPos", default: 0) == WindowSizeMemory.modeSave else { return }
        let p = windowsPoint(of: NSPoint(x: frame.minX, y: frame.maxY))
        let values = ["nWinPosX": String(p.x), "nWinPosY": String(p.y)]
        let changed = values.contains { Ini.common.string($0.key) != $0.value }
        if changed { Ini.common.set(values) }
    }
}

extension EditorWindowController {
    /// 窓を作ったとき：覚えている大きさにする（左上をそのままにして）。第 72 步：位置の指定があればその位置
    func applyRememberedWindowSize() {
        guard let window else { return }
        if let size = WindowSizeMemory.initialSize() {
            var frame = window.frame
            frame.origin.y += frame.height - size.height
            frame.size = NSSize(width: max(size.width, window.minSize.width), height: max(size.height, window.minSize.height))
            window.setFrame(frame, display: false)
        }
        if let topLeft = WindowPosMemory.initialTopLeft() {
            shouldCascadeWindows = false	// 原版は位置の指定があればずらさない
            window.setFrameTopLeftPoint(topLeft)
        }
    }

    /// 大きさが変わったら覚える（原版 OnSize）
    func observeWindowSizeForMemory() {
        guard let window else { return }
        // ドラッグ中は終わったときにまとめて（共通設定の読み書きは軽くないので）
        barObservers.append(NotificationCenter.default.addObserver(forName: NSWindow.didResizeNotification, object: window, queue: .main) { [weak self] _ in
            guard let self, self.window?.inLiveResize != true else { return }
            self.rememberWindowSize()
        })
        barObservers.append(NotificationCenter.default.addObserver(forName: NSWindow.didEndLiveResizeNotification, object: window, queue: .main) { [weak self] _ in
            self?.rememberWindowSize()
        })
        // 第 72 步（差異表 13）：動いたら位置を覚える（原版 WM_MOVE）
        barObservers.append(NotificationCenter.default.addObserver(forName: NSWindow.didMoveNotification, object: window, queue: .main) { [weak self] _ in
            guard let self, let window = self.window, window.isVisible, !window.fillsScreen else { return }
            WindowPosMemory.remember(frame: window.frame, maximized: self.isMaximized || window.isZoomed, minimized: window.isMiniaturized)
        })
    }

    func rememberWindowSize() {
        guard let window, window.isVisible, !window.fillsScreen else { return }
        WindowSizeMemory.remember(frame: window.frame, maximized: isMaximized || window.isZoomed, minimized: window.isMiniaturized)
    }
}

/// 第 72 步（差異表 32）：ダイアログの位置・大きさを覚える（sakura.ini の rcCompareDialog・rcDiffDialog・rcFavoriteDialog・
/// rcTagJumpDialog・rcWindowListDialog。原版 CDialog の m_xPos・m_yPos・m_nWidth・m_nHeight を OnDestroy で保存、OnInitDialog で使う）。
/// 値は「左,上,右,下」（メイン画面の左上からの点）。0,0,0,0 は未設定（親の窓口の真ん中に出す）
enum DialogRectMemory {
    private static var observers: [ObjectIdentifier: NSObjectProtocol] = [:]

    /// 覚えている位置（と、大きさを変えられるダイアログでは大きさ）に置く。なければ親の真ん中。閉じたら覚える
    static func place(_ window: NSWindow, key: String, parent: NSWindow?, saveOnClose: Bool = true) {
        if !restore(window, key: key) {
            window.center(on: parent)
        }
        let id = ObjectIdentifier(window)
        if saveOnClose && observers[id] == nil {
            observers[id] = NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { [weak window] _ in
                if let window { save(window, key: key) }
                if let observer = observers.removeValue(forKey: id) { NotificationCenter.default.removeObserver(observer) }
            }
        }
    }

    static func rect(_ key: String) -> (left: Int, top: Int, right: Int, bottom: Int)? {
        let parts = Ini.common.string(key, default: "").split(separator: ",")
            .map { Int($0.trimmingCharacters(in: .whitespaces)) ?? 0 }
        guard parts.count == 4, parts[0] != 0 || parts[3] != 0 else { return nil }
        return (parts[0], parts[1], parts[2], parts[3])
    }

    @discardableResult
    static func restore(_ window: NSWindow, key: String) -> Bool {
        guard let r = rect(key) else { return false }
        if window.styleMask.contains(.resizable), r.right > r.left, r.bottom > r.top {
            let size = NSSize(width: max(CGFloat(min(r.right - r.left, WindowSizeMemory.maxLength)), window.minSize.width),
                              height: max(CGFloat(min(r.bottom - r.top, WindowSizeMemory.maxLength)), window.minSize.height))
            window.setFrame(NSRect(origin: window.frame.origin, size: size), display: false)
        }
        window.setFrameTopLeftPoint(WindowPosMemory.topLeft(x: r.left, y: r.top))
        // 画面の外に出ないように（原版 SetDialogPosSize：作業領域に収める）
        if let screen = window.screen ?? NSScreen.main {
            let visible = screen.visibleFrame
            var frame = window.frame
            frame.origin.x = min(max(frame.minX, visible.minX), max(visible.minX, visible.maxX - frame.width))
            frame.origin.y = min(max(frame.minY, visible.minY), max(visible.minY, visible.maxY - frame.height))
            window.setFrameOrigin(frame.origin)
        }
        return true
    }

    /// 「ウィンドウ一覧」「履歴の管理」を出したまま終了するとき（原版は終了のときも OnDestroy で覚える）
    static func saveOpenDialogs() {
        for (window, key) in [(WindowListDialog.current?.window, "rcWindowListDialog"), (FavoriteDialog.current?.window, "rcFavoriteDialog")] {
            if let window, window.isVisible { save(window, key: key) }
        }
    }

    static func save(_ window: NSWindow, key: String) {
        let frame = window.frame
        let p = WindowPosMemory.windowsPoint(of: NSPoint(x: frame.minX, y: frame.maxY))
        let value = "\(p.x),\(p.y),\(p.x + Int(frame.width.rounded())),\(p.y + Int(frame.height.rounded()))"
        if Ini.common.string(key) != value { Ini.common.set(key, value) }
    }
}
