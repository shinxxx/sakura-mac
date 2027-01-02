// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge

/// 编辑窗口（原版的 CEditWnd）。
///
/// 一个文件一个窗口，由 SakuraDocument（NSDocument）管理（第 26 步）。
/// 文本区域是自绘的 EditorTextView（第 25 步）。
/// 窗口之间可以合并成标签：macOS 自带的窗口标签，与原版的「タブまとめ表示」相当。
final class EditorWindowController: NSWindowController {
    /// 同一个标识的窗口可以合并成标签
    static let tabbingIdentifier = "SakuraEditorWindow"

    let editorDocument: EditorDocument
    /// 第 72 步（差異表 28）：命令で閉じる（閉じる F_WINCLOSE・保存して閉じる・すべて閉じる・タブの閉じるボタン）。
    /// 原版はこのとき（MYWM_CLOSE）だけ最後のタブで(無題)を残す。窓口の閉じるボタン（WM_CLOSE）・グループを閉じる・全終了では残さない
    var closingByCommand = false
    /// 第 60 步：分割の窓格（ペイン。原版 CEditWnd の m_pcEditViewArr：0 左上、1 右上、2 左下、3 右下）。
    /// 最初は 0 だけ。初めて分割するときに 4 つまで作る（原版 CreateEditViewBySplit）。SplitPanes.swift
    var panes: [EditorTextView]
    /// 作業中のペイン（原版 m_nActivePaneIndex）
    var activePaneIndex = 0
    /// 作業中のペインの編集画面（原版 GetActiveView）。メニュー・ツールバー・ステータスバーはこれを相手にする
    var textView: EditorTextView { panes[min(max(0, activePaneIndex), panes.count - 1)] }
    /// タブの切り替えで隠す前に出ていたシート（保存の確認など。TabGroups.swift の focusSheetShownAgain）
    weak var sheetBeforeHiding: NSWindow?
    /// 分割の状態（原版 CSplitterWnd）
    var splitState = SplitState()
    /// ペインとミニマップの入れ物（原版 CSplitterWnd とミニマップの場所）
    let paneArea: EditorPaneArea
    /// ピンチの倍率とその途中の状態（PinchZoom.swift）。保存しない
    var pinchZoom = PinchZoom()
    var pinchSession: PinchSession?
    /// ペインのスクロールの監視（同期スクロール・ミニマップの表示範囲）
    var paneScrollObservers: [NSObjectProtocol] = []
    /// 第 60 步：最大化する前の大きさ（WindowArrange.swift。原版は Windows の SW_MAXIMIZE・SW_RESTORE）
    var frameBeforeMaximize: NSRect?
    /// 编辑画面、ドッキングしたアウトライン、第 38 步的ツールバー・タブバー・ステータスバー的容器
    let container: EditorContainerView
    /// 第 38 步：ツールバー・タブバー・ステータスバー（WindowBars.swift。不显示时 nil）
    var toolbarView: EditorToolbarView?
    /// 窓口の中のメニューバー（Windows 版と同じ。WindowMenuBar.swift。不显示时 nil）
    var menuBarView: WindowMenuBarView?
    var tabBarView: TabBarView?
    var statusBar: StatusBarView?
    /// 第 63 步：ファンクションキー（FunctionKeyBar.swift。不显示时 nil）
    var functionKeyBarView: FunctionKeyBarView?
    var barObservers: [NSObjectProtocol] = []
    /// 性能第 4 步：バーの中身の更新をためている（WindowBars.swift windowBarsMayHaveChanged）
    var barsNeedUpdate = false
    /// バーの中身を新しくした回数（全部の窓口の合計。単体テスト用）
    static var barUpdateCount = 0
    /// 性能第 4 步：少し後でまとめて新しくする列（pendingBars）に並んでいる
    var barsQueued = false
    /// 中身が変わったのに、まだ窓口の更新が来ていない（windowBarsAreStale。第 8 次全面测试 D37）
    var barsStale = false

    /// hidden：窓口の復元で、隠れたままのタブとして作る（TabGroup.makeHiddenTab）。あとで出すときは、はじめて出すときのこと（最大化など）をしない。
    /// 画面側の窓口（defer）は、出すまで作らない：作ると、隠れていても中身を描いて、200 個で絵のメモリを 2.9 GB 使った（1.0.2）
    init(document: EditorDocument, hidden: Bool = false) {
        editorDocument = document
        didShowOnce = hidden
        let window = EditorWindow(
            contentRect: NSRect(x: 0, y: 0, width: 800, height: 600),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: hidden
        )
        // 按系统设置（「打开文稿时首选标签页」）决定新窗口是否作为标签打开。
        // 原版对应的设置（共通設定 > タブバー）在第 39 步接上
        window.tabbingIdentifier = Self.tabbingIdentifier
        window.tabbingMode = .automatic
        // 第 61 步：ウィンドウ > ウィンドウリスト は原版と同じ一覧（まとめて隠れているタブも）を自分で並べる（TabGroups.swift）
        window.isExcludedFromWindowsMenu = true
        let first = EditorTextView(document: document)
        panes = [first]
        paneArea = EditorPaneArea(first: Self.makePaneScrollView(first))
        // 第 42 步：ドッキングしたアウトラインと並べる（OutlineDock.swift）。第 60 步：編集画面は分割の入れ物
        container = EditorContainerView(editor: paneArea)
        window.contentView = container
        window.initialFirstResponder = first
        super.init(window: window)
        paneArea.controller = self
        first.windowShared.controller = self
        // 新窗口错开一点，不完全重叠（原版也是层叠显示）
        shouldCascadeWindows = true
        setUpPane(first)
        first.contentDidChange()
        setUpWindowBars()	// 第 38 步
        applyRememberedWindowSize()	// 第 70 步：ウィンドウサイズ継承
        observeWindowSizeForMemory()
        // 全面重测 4 の差 ④：タイトルバーの閉じるボタン（原版 WM_SYSCOMMAND SC_CLOSE → Alt+F4 のデフォルト機能）
        // NSWindow.performClose（「閉じる」の命令・タブの閉じるボタンなど）もこのボタンを押すので、元の動作を覚えておき、
        // マウスで押したときだけ横取りする
        if let button = window.standardWindowButton(.closeButton) {
            originalCloseAction = (button.target, button.action)
            button.target = self
            button.action = #selector(closeButtonPressed(_:))
        }
    }

    /// 第 8 次全面测试（B15）：焦点が編集画面のほかにあるとき（ドッキングしたアウトライン・ツールバーの検索欄）も、編集画面の命令は
    /// 作業中のペインへ（原版：メニューの WM_COMMAND は焦点に関係なく CEditWnd に届く）。前は上のメニューが全部灰色になった
    override func supplementalTarget(forAction action: Selector, sender: Any?) -> Any? {
        if printPreview == nil, textView.responds(to: action) { return textView }
        return super.supplementalTarget(forAction: action, sender: sender)
    }

    /// タイトルバーの閉じるボタンの機能を実行中
    private var inTitleBarClose = false

    /// タイトルバーの閉じるボタンの元の動作（窓口を閉じる）
    private var originalCloseAction: (target: AnyObject?, action: Selector?) = (nil, nil)

    /// タイトルバーの閉じるボタンが押された：マウスで押したならタイトルバーの閉じる（titleBarClose）、
    /// performClose からならそのまま閉じる
    @objc func closeButtonPressed(_ sender: Any?) {
        // titleBarClose の「閉じる」（F_WINCLOSE）が performClose でまたこのボタンを押す。そのときは閉じるだけ
        if !inTitleBarClose, let event = NSApp.currentEvent, [.leftMouseUp, .leftMouseDown].contains(event.type), event.window === window,
           let button = sender as? NSButton, button.bounds.contains(button.convert(event.locationInWindow, from: nil)) {
            titleBarClose(sender)
            return
        }
        closeWithoutCommand(sender)
    }

    /// 閉じるボタンの元の動作で閉じる（保存の確認など、ふつうに閉じるときと同じ）
    private func closeWithoutCommand(_ sender: Any?) {
        if let action = originalCloseAction.action, NSApp.sendAction(action, to: originalCloseAction.target, from: sender) { return }
        guard let window, window.delegate?.windowShouldClose?(window) ?? true else { return }
        window.close()
    }

    /// タイトルバーの閉じるボタンで実行する機能（原版 CKeyBind::GetDefFuncCode(VK_F4, _ALT)：まとめて表示で
    /// 「タブモードでもウィンドウの閉じるボタンで現在のファイルのみ閉じる」でなければ グループを閉じる、ほかは 閉じる）
    static var titleBarCloseCommand: Int {
        EditorCore.defaultCommand(forKeyCode: 115, modifiers: .alt)
    }

    /// タイトルバーの閉じるボタン（原版 CEditWnd の SC_CLOSE。印刷プレビュー中はプレビューを閉じる）
    @objc func titleBarClose(_ sender: Any?) {
        if printPreview != nil {
            togglePrintPreview()
            return
        }
        let code = Self.titleBarCloseCommand
        inTitleBarClose = true
        defer { inTitleBarClose = false }
        if code == 0 || !CommandTable.perform(code, from: textView) { closeWithoutCommand(sender) }
    }

    /// 第 70 步：表示したときの大きさも覚える（原版は作ったときの WM_SIZE で書く）
    /// 原版 CEditWnd::Create：前回が最大化なら最大化して表示（SW_SHOWMAXIMIZED）
    override func showWindow(_ sender: Any?) {
        let firstShow = window?.isVisible == false && !didShowOnce
        didShowOnce = true
        if firstShow { TabGroup.windowCreated(self) }
        if EditorWindow.showsBehind == nil, EditorWindow.showsAsTabOf == nil { TabGroup.lastShown = window }	// 1.0.2（卡死测试）：ユーザーが開いた
        let level = window?.level
        super.showWindow(sender)
        if let level { (window as? EditorWindow)?.endOpeningAnimation(restoring: level) }
        if firstShow { TabGroup.windowShown(self) }
        if firstShow, WindowSizeMemory.opensMaximized() {
            maximizeWindow()
        }
        rememberWindowSize()
    }
    private var didShowOnce: Bool

    deinit {
        barObservers.forEach { NotificationCenter.default.removeObserver($0) }
        paneScrollObservers.forEach { NotificationCenter.default.removeObserver($0) }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    // MARK: - 印刷プレビュー（第 47 步。PrintPreview.swift）

    /// 印刷プレビュー中（原版 m_pPrintPreview）
    private(set) var printPreview: PrintPreviewController?

    /// 印刷プレビューのオン／オフ（原版 PrintPreviewModeONOFF）
    func togglePrintPreview() {
        if let printPreview {
            printPreview.close()
            return
        }
        guard let preview = PrintPreviewController(windowController: self) else { return }
        printPreview = preview
        preview.open()
    }

    func printPreviewDidClose(_ preview: PrintPreviewController) {
        if printPreview === preview { printPreview = nil }
        panes.forEach { $0.needsDisplay = true }
    }

    /// 印刷ページ設定（原版 CEditWnd::OnPrintPageSetting）。プレビュー中は行番号の桁数を排版から、そうでないときは 3
    @discardableResult
    func showPrintSetting() -> Bool {
        let columns = printPreview?.layout.map { max(3, $0.lineNumberColumns) } ?? 3
        guard let dialog = PrintSettingDialog(currentIndex: editorDocument.printSettingIndex, lineNumberColumns: columns) else { return false }
        guard PrintPreviewController.runPrintSettingDialog(dialog, window) else { return false }
        dialog.apply(to: editorDocument)
        return true
    }

    /// 第 8 次全面测试（C8）：タブの文字（原版 UpdateCaption がタブに知らせるもの。タイトルと一緒に作る）
    private(set) var tabCaption: String?

    /// 标题与原版相同：文件名（无题时是「(無題)」），修改过时加「(更新)」；副标题显示编码
    override func windowTitle(forDocumentDisplayName displayName: String) -> String {
        if #available(macOS 11.0, *), let window {
            if editorDocument.path.isEmpty {
                window.subtitle = ""
            } else {
                var encoding = EditorCore.name(ofEncoding: editorDocument.encoding)
                if editorDocument.hasBOM { encoding += " BOM" }
                window.subtitle = encoding
            }
        }
        // 第 72 步（差異表 30）：文書アイコンを使わないときはタイトルのアイコンも App のアイコン（原版のキャプションのアイコン）
        if let button = window?.standardWindowButton(.documentIconButton) {
            let useDocumentIcon = textView.settings.useDocumentIcon
            if !useDocumentIcon {
                button.image = NSApp.applicationIconImage
            } else if !editorDocument.path.isEmpty {
                button.image = NSWorkspace.shared.icon(forFile: editorDocument.path)
            }
        }
        // 第 45 步：キーマクロの記録中（原版のキャプションの ${M?  【キーマクロの記録中】$}）
        let recording = KeyMacroRecorder.shared.isRecording(in: window) ? KeyMacroRecorder.recordingCaption : ""
        // 第 58 步：ビューモード（原版のキャプションの ${R?(ビューモード)$:(上書き禁止)$}）
        var viewMode = editorDocument.viewMode ? " " + EditorCore.resourceString(EditorTextView.ViewModeString.captionView) : ""
        // 第 72 步（差異表 10）：上書き禁止（STR_CAPTION_ACTIVE_OVERWRITE「(上書き禁止)」）
        if !editorDocument.viewMode && editorDocument.unwritable { viewMode = " " + EditorCore.resourceString(34879) }
        let title = displayName + (editorDocument.isModified ? " " + L10n.tr("(更新)", comment: "ウィンドウのタイトル（原版 STR_CAPTION_ACTIVE_UPDATE）") : "")
            + viewMode + recording
        // 第 8 次全面测试（C8）：書式を変えてあれば、タイトル・タブの文字を書式から作る（原版 CEditWnd::UpdateCaption）
        tabCaption = CaptionFormat.tab.custom.map { expandCaption($0) } ?? title
        guard let format = (Self.isActiveForCaption(self) ? CaptionFormat.active : .inactive).custom else { return title }
        if #available(macOS 11.0, *) { window?.subtitle = "" }	// 出すものは全部書式で決める
        return expandCaption(format)
    }

    private func expandCaption(_ format: String) -> String {
        // 原版は 1024 字のバッファーに展開する
        String(editorDocument.expandParameter(format, view: textView.expandParameterView(for: format)).prefix(1023))
    }

    /// 前に出ている窓口か（原版 IsActiveApp。検索などの対話框が前にあっても、その下の編集窓口は main のまま。
    /// App が後ろに回ると main でなくなる）。単体テストで差し替える
    static var isActiveForCaption: (EditorWindowController) -> Bool = { $0.window?.isMainWindow ?? false }

    /// 前後が替わった・最小化した・設定が変わった：書式を変えてあればタイトルを作り直す（原版 WM_ACTIVATEAPP・WM_SIZE の UpdateCaption）
    func captionMayHaveChanged(settings: Bool = false) {
        guard settings || CaptionFormat.allCases.contains(where: { $0.custom != nil }) else { return }
        synchronizeWindowTitleWithDocumentName()
    }
}
