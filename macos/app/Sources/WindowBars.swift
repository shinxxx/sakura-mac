// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge

/// 編集窓口のツールバー・タブバー・ステータスバー（计划第 38 步。原版 CEditWnd::LayoutToolBar・LayoutTabBar・LayoutStatusBar）。
///
/// - 表示するかは共通設定（bDispTOOLBAR、bDispTabWnd、bDispSTATUSBAR）。設定 > ツールバーの表示・タブバーの表示・
///   ステータスバーの表示（F_SHOWTOOLBAR、F_SHOWTAB、F_SHOWSTATUSBAR）で切り替えると全部の窓口が変わる（原版も共通設定を変えて全部の窓口に通知）。
/// - 中身（行・桁、ボタンの状態、タブ）は窓口の更新ごと（NSWindow.didUpdateNotification：イベントを処理した後）に新しくする。
///   原版はキャレットが動くたびの ShowCaretPosInfo とタイマーの UpdateToolbar。
enum WindowBarSettings {
    static let toolbarKey = "bDispTOOLBAR"
    static let statusBarKey = "bDispSTATUSBAR"
    static let tabBarKey = "bDispTabWnd"
    /// 表示の切り替えを全部の窓口に知らせる
    static let didChangeNotification = Notification.Name("SakuraWindowBarsDidChange")

    static func isOn(_ key: String) -> Bool {
        Ini.cachedCommonBool(key)	// 性能第 4 步：窓口の更新・メニューの確認のたびに読むので覚えた値で
    }

    static var showsToolbar: Bool { isOn(toolbarKey) }
    /// 共通設定『ウィンドウ』「メニューにアイコンを表示する」（bMenuIcon）。原版はこれが on のとき、表示の項目の名前を状態で変える（SetMenuFuncSel）
    static var menuIcon: Bool { Ini.common.bool("bMenuIcon", default: true) }

    /// 表示の項目の名前（第 67 步。原版 sFuncMenuName：表示していないときは「…を表示」、表示中は「表示中の…を隠す」）
    static func menuTitle(forCommand code: Int, shown: Bool) -> String? {
        let show = !menuIcon || !shown	// 原版 !m_bMenuIcon | !hwnd
        switch code {
        case 31100: return show ? L10n.tr("ツールバーを表示", comment: "F_SHOWTOOLBAR_ON") : L10n.tr("表示中のツールバーを隠す", comment: "F_SHOWTOOLBAR_OFF")
        case 31101: return show ? L10n.tr("ファンクションキーを表示", comment: "F_SHOWFUNCKEY_ON") : L10n.tr("表示中のファンクションキーを隠す", comment: "F_SHOWFUNCKEY_OFF")
        case 31102: return show ? L10n.tr("ステータスバーを表示", comment: "F_SHOWSTATUSBAR_ON") : L10n.tr("表示中のステータスバーを隠す", comment: "F_SHOWSTATUSBAR_OFF")
        case 31103: return show ? L10n.tr("タブバーを表示", comment: "F_SHOWTAB_ON") : L10n.tr("表示中のタブバーを隠す", comment: "F_SHOWTAB_OFF")
        case 31104: return show ? L10n.tr("ミニマップを表示", comment: "F_SHOWMINIMAP_ON") : L10n.tr("表示中のミニマップを隠す", comment: "F_SHOWMINIMAP_OFF")
        default: return nil
        }
    }
    static var showsStatusBar: Bool { isOn(statusBarKey) }
    static var showsTabBar: Bool { isOn(tabBarKey) }

    /// 表示を切り替える（原版 Command_SHOWTOOLBAR 等）
    static func toggle(_ key: String) {
        Ini.common.set(key, isOn(key) ? "0" : "1")
        if key == tabBarKey { TabGroup.resetGroups() }	// 第 61 步：原版 Command_SHOWTAB の ResetGroupId
        NotificationCenter.default.post(name: didChangeNotification, object: nil)
    }

    /// 機能番号 → 設定（F_SHOWTOOLBAR、F_SHOWSTATUSBAR、F_SHOWTAB）
    static func key(forCommand code: Int) -> String? {
        switch code {
        case 31100: return toolbarKey
        case 31102: return statusBarKey
        case 31103: return tabBarKey
        case 31104: return MiniMapSettings.key	// 第 60 步：F_SHOWMINIMAP ミニマップの表示（MiniMap.swift）
        case 31101: return FunctionKeyBarView.settingKey	// 第 63 步：F_SHOWFUNCKEY ファンクションキーの表示（FunctionKeyBar.swift）
        default: return nil
        }
    }
}

extension EditorTextView {
    /// ツールバー・ステータスバー・タブバーの表示（F_SHOWTOOLBAR、F_SHOWSTATUSBAR、F_SHOWTAB）
    @objc func toggleWindowBar(_ sender: Any?) {
        guard let code = Self.commandCode(of: sender), let key = WindowBarSettings.key(forCommand: code) else { return }
        WindowBarSettings.toggle(key)
    }

    /// 表示の項目：表示中は打勾（原版 IsFuncChecked）
    func validateWindowBarMenuItem(_ item: NSMenuItem) -> Bool? {
        guard item.action == #selector(toggleWindowBar(_:)) else { return nil }
        if let key = WindowBarSettings.key(forCommand: item.tag) {
            item.state = WindowBarSettings.isOn(key) ? .on : .off
            // 第 67 步：状態で名前が変わる（「表示中のツールバーを隠す」／「ツールバーを表示」）
            if let title = WindowBarSettings.menuTitle(forCommand: item.tag, shown: WindowBarSettings.isOn(key)), item.title != title {
                item.title = title
            }
        }
        return true
    }
}

extension EditorWindowController {
    /// 開いている編集窓口（開いた順。原版のタブの順）
    static var allControllers: [EditorWindowController] {
        NSDocumentController.shared.documents.flatMap { $0.windowControllers.compactMap { $0 as? EditorWindowController } }
    }

    /// 窓口を作ったとき（init の最後）
    func setUpWindowBars() {
        let center = NotificationCenter.default
        barObservers.append(center.addObserver(forName: NSWindow.didUpdateNotification, object: window, queue: .main) { [weak self] _ in
            self?.windowBarsMayHaveChanged()
        })
        // 性能第 4 步：見えるようになったら、ためておいた更新をする
        barObservers.append(center.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: window, queue: .main) { [weak self] _ in
            guard let self, self.barsNeedUpdate, self.barRefreshKind != .hidden else { return }
            self.windowBarsMayHaveChanged()
        })
        // 上部のメニューバーを作り直した（共通設定『メインメニュー』・キー割り当て）：窓口の中のメニューバーも
        barObservers.append(center.addObserver(forName: MainMenuBuilder.mainMenuDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            DispatchQueue.main.async { self?.menuBarView?.reload() }	// AppDelegate が NSApp.mainMenu を作り直した後
        })
        for name in [WindowBarSettings.didChangeNotification, EditorTextView.commonSettingsDidChangeNotification] {
            barObservers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.applyWindowBarSettings()
            })
        }
        barObservers.append(center.addObserver(forName: EditorTextView.fontDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.updateWindowBars()
        })
        barObservers.append(center.addObserver(forName: NSWindow.didBecomeKeyNotification, object: window, queue: .main) { [weak self] _ in
            self?.windowBecameKey()
        })
        // シート・ダイアログ等が前に出ると、指を離した知らせが来ないことがある（PinchZoom.swift）
        barObservers.append(center.addObserver(forName: NSWindow.didResignKeyNotification, object: window, queue: .main) { [weak self] _ in
            self?.endPinch()
        })
        barObservers.append(center.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { [weak self] _ in
            self?.windowWillCloseForTabs()
        })
        // 第 8 次全面测试（C8）：タイトルの書式は前にある窓口と後ろの窓口で違う。最小化しているかも書式に出せる
        for name in [NSWindow.didBecomeMainNotification, NSWindow.didResignMainNotification,
                     NSWindow.didMiniaturizeNotification, NSWindow.didDeminiaturizeNotification] {
            barObservers.append(center.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                self?.captionMayHaveChanged()
            })
        }
        // 第 8 次全面测试（B17）：最小化している間は検索・置換・アウトラインの対話框も隠す（原版 ShowOwnedPopups）
        barObservers.append(center.addObserver(forName: NSWindow.willMiniaturizeNotification, object: window, queue: .main) { [weak self] _ in
            self?.textView.windowShared.hidePanelsWithWindow()
        })
        barObservers.append(center.addObserver(forName: NSWindow.didDeminiaturizeNotification, object: window, queue: .main) { [weak self] _ in
            self?.textView.windowShared.showPanelsWithWindow()
        })
        for name in [NSWindow.didMoveNotification, NSWindow.didResizeNotification] {
            barObservers.append(center.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                guard let self else { return }
                TabGroup.windowMoved(self)	// 第 61 步：グループごとの位置（TabGroups.swift）
            })
        }
        barObservers.append(center.addObserver(forName: NSWindow.willEnterFullScreenNotification, object: window, queue: .main) { [weak self] _ in
            (self?.window as? EditorWindow)?.willEnterFullScreen()
        })
        barObservers.append(center.addObserver(forName: NSWindow.didEnterFullScreenNotification, object: window, queue: .main) { [weak self] _ in
            (self?.window as? EditorWindow)?.didEnterFullScreen()
        })
        barObservers.append(center.addObserver(forName: NSWindow.willExitFullScreenNotification, object: window, queue: .main) { [weak self] _ in
            (self?.window as? EditorWindow)?.willExitFullScreen()
        })
        barObservers.append(center.addObserver(forName: NSWindow.didExitFullScreenNotification, object: window, queue: .main) { [weak self] _ in
            (self?.window as? EditorWindow)?.didExitFullScreen()
            if let self { TabGroup.fullScreenEnded(self) }
        })
        applyWindowBarSettings(initial: true)
    }

    /// 設定に合わせてバーを作る・外す（原版 LayoutToolBar・LayoutTabBar・LayoutStatusBar）。
    /// initial：窓口を作ったとき（ほかの窓口のまとめ表示は変えない）
    func applyWindowBarSettings(initial: Bool = false) {
        let container = editorContainer
        // バーの付け外しの間は並べ直さない（下の container.arrange() で 1 回。性能第 4 步）
        container.arrangeOnce {
            // メニューバー（Windows 版と同じ窓口の中のメニュー。WindowMenuBar.swift）
            if WindowMenuBarSettings.isOn {
                if menuBarView == nil {
                    let bar = WindowMenuBarView()
                    bar.textView = textView
                    menuBarView = bar
                    container.menuBar = bar
                }
            } else if menuBarView != nil {
                menuBarView = nil
                container.menuBar = nil
            }
            // ツールバー（並びが変わったら作り直す）
            if WindowBarSettings.showsToolbar {
                let current = EditorToolbarView.currentItems()
                if let toolbar = toolbarView, toolbar.items == current.items, toolbar.isFlat == current.flat {
                    // そのまま
                } else {
                    let toolbar = EditorToolbarView(items: current.items, flat: current.flat)
                    toolbar.textView = textView
                    toolbarView = toolbar
                    container.toolbar = toolbar
                }
            } else if toolbarView != nil {
                toolbarView = nil
                container.toolbar = nil
            }
            // タブバー
            if WindowBarSettings.showsTabBar {
                let settings = TabBarView.Settings.current
                if let tabBar = tabBarView {
                    tabBar.settings = settings
                } else {
                    let tabBar = TabBarView(settings: settings)
                    tabBar.onSelect = { id in TabGroup.activate(id) }
                    tabBar.onClose = { id in TabGroup.close(id) }
                    tabBar.onCloseButton = { [weak self] code in
                        guard let self else { return }
                        CommandTable.perform(code, from: textView)
                    }
                    tabBar.onContextMenu = { id in TabGroup.showTabMenu(id) }
                    // 第 7 次全面重测（S39）
                    tabBar.onReorder = { [weak self] id, target in
                        if TabGroup.reorder(id, to: target) { self?.updateWindowBars() }
                    }
                    tabBar.onReorderEnd = { TabGroup.refreshAll() }
                    tabBar.onDropOutside = { [weak self] id, start, end in
                        self.map { TabGroup.drop(id, from: $0, start: start, end: end) }
                    }
                    tabBar.dragCursor = { [weak self] point in
                        self.map { TabGroup.dragCursor(from: $0, at: point) } ?? .operationNotAllowed
                    }
                    tabBar.onNewFile = { [weak self] in
                        guard let self else { return }
                        CommandTable.perform(30101, from: textView)	// F_FILENEW
                    }
                    tabBar.otherGroupTabs = { [weak self] in self.map { TabGroup.otherGroupTabs(for: $0) } ?? [] }
                    tabBarView = tabBar
                    container.tabBar = tabBar
                }
                container.tabBarAtBottom = settings.atBottom
                // macOS の窓口のタブは使わない
                window?.tabbingMode = .disallowed
                if let window, (window.tabbedWindows?.count ?? 0) > 1 { window.moveTabToNewWindow(nil) }
            } else {
                if tabBarView != nil {
                    tabBarView = nil
                    container.tabBar = nil
                }
                window?.tabbingMode = .automatic
            }
            // ステータスバー
            if WindowBarSettings.showsStatusBar {
                if statusBar == nil {
                    let bar = StatusBarView(frame: .zero)
                    bar.textView = textView
                    statusBar = bar
                    container.statusBar = bar
                    // 編集画面の左下に出していたメッセージはステータスバーへ
                    if let label = textView.statusLabel, !label.isHidden {
                        label.isHidden = true
                        bar.setText(.message, label.stringValue.trimmingCharacters(in: .whitespaces))
                    }
                }
            } else if statusBar != nil {
                let message = statusBar?.text(.message) ?? ""
                statusBar = nil
                container.statusBar = nil
                if !message.isEmpty { textView.sendStatusMessage(message) }
            }
            // 第 63 步：ファンクションキー（グループの数が変わったら作り直す）
            if WindowBarSettings.isOn(FunctionKeyBarView.settingKey) {
                if functionKeyBarView == nil || functionKeyBarView?.groupNum != FunctionKeyBarView.groupNum {
                    let bar = FunctionKeyBarView(frame: .zero)
                    bar.textView = textView
                    functionKeyBarView = bar
                    container.functionKeyBar = bar
                }
                container.functionKeyBarAtBottom = FunctionKeyBarView.atBottom
                functionKeyBarView?.update(force: true)	// キー割り当てが変わったとき
            } else if functionKeyBarView != nil {
                functionKeyBarView = nil
                container.functionKeyBar = nil
            }
        }
        applyMiniMapSetting()	// 第 60 步：ミニマップ（MiniMap.swift）
        container.arrange()
        if !initial {
            TabGroup.settingsChanged()
            captionMayHaveChanged(settings: true)	// 第 8 次全面测试（C8）
        }
        updateWindowBars()
    }

    // MARK: - 更新をまとめる（性能第 4 步）

    /// バーの中身をいつ新しくするか
    enum BarRefreshKind {
        case now		//!< 手前の窓口（key・main）：すぐ
        case later		//!< 見えているが手前でない窓口：少し後でまとめて
        case hidden		//!< 見えない窓口（隠れている・全部ほかの窓口の下・しまってある）：見えるようになったとき
    }

    /// 単元测试换える（nil：窓口の状態で決める）
    static var barRefreshKindOverride: ((EditorWindowController) -> BarRefreshKind)?
    /// 手前でない窓口をまとめて新しくするまでの時間（秒）
    static var backgroundBarRefreshDelay: TimeInterval = 0.25
    /// 一度に新しくする窓口の数（残りは次の回：入力を待たせない）
    static let backgroundBarRefreshChunk = 6

    var barRefreshKind: BarRefreshKind {
        if let override = Self.barRefreshKindOverride { return override(self) }
        guard let window else { return .hidden }
        if window.isKeyWindow || window.isMainWindow { return .now }
        if !window.isVisible || window.isMiniaturized || !window.occlusionState.contains(.visible) { return .hidden }
        // App に手前の窓口がない（別の App が手前・単元测试）ときはすぐ：イベントが来た窓口だけが更新される
        if NSApp.keyWindow == nil && NSApp.mainWindow == nil { return .now }
        return .later
    }

    /// 窓口の更新（NSWindow.didUpdateNotification：イベントを一つ処理するたびに、全部の窓口に来る）・ほかの窓口の変化で
    /// バーの中身が変わったかもしれない。以前は毎回全部の窓口で updateWindowBars をしていた：50 個開いていると 1 回の打鍵で 50 回。
    /// 手前の窓口だけすぐ新しくし、ほかは少し後でまとめて（見えない窓口は見えるようになったとき）。落ち着いた後の表示は以前と同じ
    func windowBarsMayHaveChanged() {
        barsStale = false
        switch barRefreshKind {
        case .now:
            updateWindowBars()
        case .later:
            // 並んでいるかは barsNeedUpdate と別に覚える：見えない間にためた更新（.hidden）は並んでいない
            if !barsQueued {
                barsQueued = true
                Self.pendingBars.append { [weak self] in self }
            }
            barsNeedUpdate = true
            Self.scheduleBackgroundBarRefresh()
        case .hidden:
            barsNeedUpdate = true
        }
    }

    /// 文・キャレット・選択・題名が変わった。キーやマウスのイベントの中なら、すぐ後に窓口の更新（didUpdateNotification）が来て新しくなる。
    /// タイマー（ドラッグを外で止めている間・自動保存・自動の再読み込み・Grep の結果）、ドロップ、別のスレッドの仕事の終わりでは来ないので、
    /// 次の操作までバーが前のままだった（第 8 次全面测试 D37）。今の処理が終わってもまだ古いときだけ、ここから新しくする
    func windowBarsAreStale() {
        guard !barsStale else { return }
        barsStale = true
        DispatchQueue.main.async { [weak self] in
            guard let self, self.barsStale else { return }
            self.windowBarsMayHaveChanged()
        }
    }

    private static var backgroundBarRefreshTimer: Timer?
    /// 少し後で新しくする窓口（頼まれた順）
    private static var pendingBars: [() -> EditorWindowController?] = []

    private static func scheduleBackgroundBarRefresh() {
        // 最後の変化から backgroundBarRefreshDelay 後（打鍵が続いている間は待つ）
        if let timer = backgroundBarRefreshTimer, timer.isValid {
            timer.fireDate = Date(timeIntervalSinceNow: backgroundBarRefreshDelay)
            return
        }
        let timer = Timer(timeInterval: backgroundBarRefreshDelay, repeats: false) { _ in
            backgroundBarRefreshTimer = nil
            refreshBackgroundBars()
        }
        RunLoop.main.add(timer, forMode: .common)
        backgroundBarRefreshTimer = timer
    }

    /// ためておいた更新をする（見えている窓口だけ。一度に backgroundBarRefreshChunk 個まで、残りは次の回）
    static func refreshBackgroundBars(all: Bool = false) {
        var done = 0
        while !pendingBars.isEmpty {
            if !all && done >= backgroundBarRefreshChunk {
                DispatchQueue.main.async { refreshBackgroundBars() }
                return
            }
            // もう新しくした（手前に来た等）・閉じた・見えなくなった（見えるようになったときに新しくする）ものは飛ばす
            guard let controller = pendingBars.removeFirst()() else { continue }
            controller.barsQueued = false
            guard controller.barsNeedUpdate, controller.window != nil, controller.barRefreshKind != .hidden else { continue }
            controller.updateWindowBars()
            done += 1
        }
    }

    /// 見えない間（.hidden）にためておいた更新をする。窓口を出す直前（EditorWindow）：出した後の知らせ（didChangeOcclusionState）を
    /// 待つと、前のタブが一瞬見える
    func updateBarsIfNeeded() {
        if barsNeedUpdate { updateWindowBars() }
    }

    /// 中身を新しくする（行・桁、ボタンの状態、タブ）
    func updateWindowBars() {
        Self.barUpdateCount += 1
        barsNeedUpdate = false
        barsStale = false
        if let statusBar {
            let texts = textView.statusBarTexts(encoding: editorDocument.encoding, bom: editorDocument.hasBOM)
            for (part, text) in texts { statusBar.setText(part, text) }
            statusBar.isRecording = KeyMacroRecorder.shared.isRecording(in: window)
            textView.updateSelectionInfo()	// 第 55 步：選択範囲情報メッセージ（原版 PrintSelectionInfoMsg）
            menuBarView?.caretInfo = ""
        } else if let menuBarView {
            // 第 70 步（差異表 41）：ステータスバーがないときはメニューバーの右端に（原版 PrintMenubarMessage）
            menuBarView.caretInfo = textView.menuBarCaretText(encoding: editorDocument.encoding, bom: editorDocument.hasBOM)
        }
        if let toolbarView {
            toolbarView.updateStates()
            toolbarView.updateSearchHistory()
        }
        if let tabBarView {
            tabBarView.setTabs(TabGroup.tabs(for: self), selected: ObjectIdentifier(self))
        }
    }

    /// 編集窓口の中身（第 42 步のドッキングの入れ物。印刷プレビュー中も同じもの）
    var editorContainer: EditorContainerView { container }

    // MARK: - タブのまとめ表示（原版 CTabWnd：まとめるときは 1 つだけ見せる）

    fileprivate func windowBecameKey() {
        TabGroup.windowBecameKey(self)	// 第 61 步：タブバーがなくても最近手前に来た順を覚える（原版 AddEditWndList）
        guard tabBarView != nil else { return }
        // ほかの窓口のタブバーの「選んでいるタブ」は変わらないが、並びの更新のため
        for controller in Self.allControllers where controller !== self { controller.windowBarsMayHaveChanged() }
    }

    fileprivate func windowWillCloseForTabs() {
        TabGroup.windowWillClose(self)
    }

    /// タブの文字（原版のタブの名前：窓口のタイトルと同じ「ファイル名(更新)」等。第 8 次全面测试 C8：『タブバー』の書式があればそれ。
    /// 書式の結果が空なら「(無題)」（原版 CTabWnd::GetTabName））
    var tabTitle: String {
        guard let caption = tabCaption ?? window?.title else { return "" }
        return caption.isEmpty ? L10n.tr("(無題)", comment: "無題の文書の名前（原版 STR_NO_TITLE1）") : caption
    }
}
