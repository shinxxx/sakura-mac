// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge

/// 共通設定窗口（计划第 39 步。原版 CPropCommon：設定 > 共通設定）。
///
/// - 页的顺序、每页的控件（位置、文字）用原版的对话框模板（sakura_rc.rc 的 IDD_PROP_*）：
///   macos/tools/settings/make_prop_dialogs.py 生成 Resources/CommonSettingsDialogs.json，这里按对话框单位排列。
///   控件是 Mac 的标准控件（已确认的偏离项 4：布局、项目、文字照原版，外观是 Mac 的）。
/// - 每页的 SetData / GetData / Enable…Input 移植在 CommonSettingsPages.swift。
///   值按 sakura.ini 的「节/项目」读写（核心库 GetCommonSetting / SetCommonSetting，用原版 CShareData_IO），
///   所以范围限制、写法与原版完全相同。
/// - 与原版相同：打开时复制设置，OK 时写回（没看过的页不改），然后保存 sakura.ini，通知所有窗口；キャンセル 什么也不改。
/// - 原版的属性页是标签，18 页 Mac 的标签放不下，换成左边的列表（偏离项 4）。
/// - Mac 版做不到的项目（任务托盘、DLL 等）变灰（偏离项 7、9）；以后的步骤移植的页（メインメニュー 等）现在只显示。

// MARK: - 设置的读写

/// 共通設定的读写（sakura.ini 的「节/项目」）。平时是核心库，测试可以换
protocol CommonSettingsStore: AnyObject {
    func value(section: String, key: String) -> String?
    /// 一次改同一节的几项（项目 → 值）。有一项不行时什么也不改，返回 false
    func setValues(_ values: [String: String], section: String) -> Bool
    func save() -> Bool
}

/// 核心库的共通設定（sakura::core::GetCommonSetting 等）
final class CoreCommonSettingsStore: CommonSettingsStore {
    func value(section: String, key: String) -> String? {
        // Mac 版で追加した項目（sakura.ini にない。App の設定）：「メニューバー表示」
        if section == WindowMenuBarSettings.section { return WindowMenuBarSettings.value(key: key) }
        return EditorCore.commonSetting(section: section, key: key)
    }

    func setValues(_ values: [String: String], section: String) -> Bool {
        if section == WindowMenuBarSettings.section { return WindowMenuBarSettings.setValues(values) }
        MiniMapSettings.forget()
        return EditorCore.setCommonSettings(values, section: section)
    }

    func save() -> Bool {
        EditorCore.saveSettings()
    }
}

/// 窗口里的设置的值（原版 CPropCommon::m_Common：打开时复制，OK 时写回）
final class CommonSettingsValues {
    struct Item: Hashable {
        let section: String
        let key: String
    }

    let store: CommonSettingsStore
    /// 不指定节时的节：共通設定是 Common，タイプ別設定是 Types(N)（第 40 步）
    let defaultSection: String
    /// 上次 apply 写的节（第 40 步：強調キーワード・タイプ別設定变了时各文档重新排版）
    private(set) var appliedSections: Set<String> = []
    /// 強調キーワードのページで削除したセットの番号（削除した順。その時点での番号）
    var removedKeywordSets: [Int] = []
    private var original: [Item: String] = [:]
    private var current: [Item: String] = [:]
    private var order: [Item] = []
    /// 元の値と同じでも書く項目（マクロの Name と File は、片方だけでは核心がその番号を読まない）
    private var forced: Set<Item> = []

    /// 共通設定 > キー割り当て・メインメニュー・ツールバー・カスタムメニュー 共用的复制（第 41 步。原版 CPropCommon::m_Common）
    lazy var commandEditor: EditorCommandSettingsEditor? = EditorCommandSettingsEditor()

    init(store: CommonSettingsStore, defaultSection: String = "Common") {
        self.store = store
        self.defaultSection = defaultSection
    }

    /// 值（sakura.ini 的写法）。第一次读时从核心库取
    func string(_ key: String, section: String? = nil) -> String {
        let section = section ?? defaultSection
        let item = Item(section: section, key: key)
        if let value = current[item] { return value }
        let value = store.value(section: section, key: key) ?? ""
        original[item] = value
        current[item] = value
        return value
    }

    func int(_ key: String, section: String? = nil) -> Int {
        Int(string(key, section: section).trimmingCharacters(in: .whitespaces)) ?? 0
    }

    func bool(_ key: String, section: String? = nil) -> Bool {
        int(key, section: section) != 0
    }

    func set(_ value: String, _ key: String, section: String? = nil) {
        let section = section ?? defaultSection
        let item = Item(section: section, key: key)
        _ = string(key, section: section)	// 先记下原来的值
        current[item] = value
        if !order.contains(item) { order.append(item) }
    }

    /// まだ書いていない変更をやめる（読んだときの値のまま。書かない）
    func revert(_ key: String, section: String? = nil) {
        let item = Item(section: section ?? defaultSection, key: key)
        if let value = original[item] { current[item] = value }
    }

    /// 元の値（なし・空）と同じでも書く
    func setAlways(_ value: String, _ key: String, section: String? = nil) {
        set(value, key, section: section)
        forced.insert(Item(section: section ?? defaultSection, key: key))
    }

    func set(_ value: Int, _ key: String, section: String? = nil) {
        set(String(value), key, section: section)
    }

    func set(_ value: Bool, _ key: String, section: String? = nil) {
        set(value ? 1 : 0, key, section: section)
    }

    /// ほかの窓口が sakura.ini の値を書き換えたとき：読んである値（元の値と編集中の値）も同じように直す
    func rebase(_ key: String, _ transform: (String) -> String) {
        let item = Item(section: defaultSection, key: key)
        if let value = original[item] { original[item] = transform(value) }
        if let value = current[item] { current[item] = transform(value) }
    }

    /// 与打开时不同的项，按改的顺序
    var changes: [(item: Item, value: String)] {
        order.compactMap { item in
            guard let value = current[item], value != original[item] || forced.contains(item) else { return nil }
            return (item, value)
        }
    }

    /// 不指定节的节里还没 OK 的值（项目 → 值）。タイプ別設定的导入・导出用（第 40 步）
    var pending: [String: String] {
        var result: [String: String] = [:]
        for (item, value) in changes where item.section == defaultSection { result[item.key] = value }
        return result
    }

    /// 写回核心库，保存 sakura.ini（原版 CPropCommon::ApplyData 以后 CShareData_IO::SaveShareData）。都成功时 true
    @discardableResult
    func apply() -> Bool {
        let changes = self.changes
        guard !changes.isEmpty else { return true }
        var succeeded = true
        // 按节一起写（ファイル名表示 的置換リスト：ArrNum 和 From%02d、To%02d 要一起读入）
        var sections: [String] = []
        var bySection: [String: [String: String]] = [:]
        for (item, value) in changes {
            if bySection[item.section] == nil { sections.append(item.section) }
            bySection[item.section, default: [:]][item.key] = value
        }
        appliedSections = Set(sections)
        for section in sections where !store.setValues(bySection[section] ?? [:], section: section) {
            succeeded = false
        }
        if !store.save() { succeeded = false }
        // 下次从核心库重新读（范围限制以后的值）
        original.removeAll()
        current.removeAll()
        order.removeAll()
        forced.removeAll()
        return succeeded
    }
}

// MARK: - 窗口

/// 属性表的窗口（原版 PropertySheet）：左边是页的列表，右边是页，下边是 キャンセル、OK。
/// 共通設定（CommonSettingsWindowController）和タイプ別設定（TypeSettingsWindowController，第 40 步）共用
class PropSheetWindowController: NSWindowController, NSWindowDelegate, NSTableViewDataSource, NSTableViewDelegate {
    let dialogs: PropDialogs
    let values: CommonSettingsValues
    /// 辅助功能的标识的前缀（"CommonSettings"、"TypeSettings"）：窗口、OK、キャンセル、页的列表
    let identifierPrefix: String
    private var pages: [PropPage?]
    private var logics: [CommonSettingsPageLogic?]
    private(set) var currentIndex = -1
    private let sidebar = NSTableView()
    private let pageContainer = PropFlippedView()
    /// 窗口下边的按钮（Tab 键的顺序：页的列表 → 页里的控件 → 这些）
    fileprivate var bottomButtons: [NSButton] = []
    fileprivate let noteLabel = NSTextField(wrappingLabelWithString: "")

    init?(dialogs: PropDialogs?, values: CommonSettingsValues, title: String, identifierPrefix: String,
          logic: (String) -> CommonSettingsPageLogic?, page: Int) {
        guard let dialogs, !dialogs.pages.isEmpty else { return nil }
        self.dialogs = dialogs
        self.values = values
        self.identifierPrefix = identifierPrefix
        pages = Array(repeating: nil, count: dialogs.pages.count)
        logics = dialogs.pages.map { logic($0.dialog) }

        let pageWidth = PropPage.pointsX(dialogs.pages[0].size[0])
        let pageHeight = PropPage.points(dialogs.pages[0].size[1])
        let margin: CGFloat = 12, sidebarWidth: CGFloat = 150, buttonsHeight: CGFloat = 32
        let width = margin + sidebarWidth + margin + pageWidth + margin
        let height = margin + buttonsHeight + margin + pageHeight + margin
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: height),
                              styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = title
        window.isReleasedWhenClosed = false
        window.setAccessibilityIdentifier(identifierPrefix)
        super.init(window: window)
        window.delegate = self

        let content = NSView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        window.contentView = content
        let top = margin + buttonsHeight + margin

        // 左边：页的列表（原版是标签）
        let scroll = NSScrollView(frame: NSRect(x: margin, y: top, width: sidebarWidth, height: pageHeight))
        scroll.borderType = .bezelBorder
        scroll.hasVerticalScroller = true
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("page"))
        column.width = sidebarWidth - 4
        sidebar.addTableColumn(column)
        sidebar.headerView = nil
        sidebar.rowHeight = 20
        sidebar.dataSource = self
        sidebar.delegate = self
        sidebar.setAccessibilityIdentifier(identifierPrefix + "Pages")
        scroll.documentView = sidebar
        content.addSubview(scroll)

        pageContainer.frame = NSRect(x: margin + sidebarWidth + margin, y: top, width: pageWidth, height: pageHeight)
        content.addSubview(pageContainer)

        // 下边：说明、キャンセル、OK（按钮的顺序按 Mac 的习惯：确定在右）
        let okButton = NSButton(title: "OK", target: self, action: #selector(ok(_:)))
        okButton.keyEquivalent = "\r"
        okButton.frame = NSRect(x: width - margin - 90, y: margin, width: 90, height: 28)
        okButton.setAccessibilityIdentifier(identifierPrefix + "OK")
        let cancelButton = NSButton(title: L10n.tr("キャンセル", comment: "共通設定窗口的按钮"), target: self, action: #selector(cancel(_:)))
        cancelButton.keyEquivalent = "\u{1b}"
        cancelButton.frame = NSRect(x: width - margin - 90 - 8 - 90, y: margin, width: 90, height: 28)
        cancelButton.setAccessibilityIdentifier(identifierPrefix + "Cancel")
        for button in [okButton, cancelButton] {
            button.bezelStyle = .rounded
            content.addSubview(button)
        }
        // 第 49 步：ヘルプ（原版 プロパティシートの「ヘルプ」→ PSN_HELP → CPropCommon::OnHelp、CPropTypes::OnHelp）。
        // Mac の設定ウィンドウの習慣で左下の「?」ボタン
        let helpButton = NSButton(title: "", target: self, action: #selector(showHelp(_:)))
        helpButton.bezelStyle = .helpButton
        helpButton.frame = NSRect(x: margin, y: margin + 2, width: 25, height: 25)
        helpButton.setAccessibilityIdentifier(identifierPrefix + "Help")
        helpButton.toolTip = L10n.tr("ヘルプ", comment: "IDD_FIND")
        content.addSubview(helpButton)
        noteLabel.font = PropPage.font
        noteLabel.textColor = .secondaryLabelColor
        noteLabel.frame = NSRect(x: margin + sidebarWidth + margin, y: margin, width: cancelButton.frame.minX - (margin + sidebarWidth + margin) - 8, height: buttonsHeight)
        noteLabel.setAccessibilityIdentifier(identifierPrefix + "Note")
        content.addSubview(noteLabel)
        bottomButtons = [okButton, cancelButton, helpButton]
        window.initialFirstResponder = sidebar	// Tab の順番は linkKeyViews で決める（AppKit に計算し直させない）

        sidebar.reloadData()
        showPage(page)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    // MARK: 子类决定的地方

    /// 显示了这一页（下次从这页开始：原版 m_nPageNum）
    func pageDidShow(_ index: Int) {}

    /// OK 写回以后（changed：有改过的项）。通知各窗口
    func didApply(changed: Bool) {}

    /// 窗口关了
    func didClose() {}

    /// 以后的步骤移植的页的说明
    func laterNote(for dialog: String) -> String {
        L10n.tr("このページは今後のバージョンで対応します。現在の設定を表示しています。", comment: "共通設定：以后的版本移植的页")
    }

    // MARK: 页

    var pageCount: Int { dialogs.pages.count }

    /// 这页（第一次时生成，原版 WM_INITDIALOG + SetData）
    func page(_ index: Int) -> PropPage {
        if let page = pages[index] { return page }
        let page = PropPage(definition: dialogs.pages[index])
        if let logic = logics[index] {
            for (id, range) in logic.ranges { page.setRange(id, range) }
            logic.setData(page, values)
            for (id, range) in logic.ranges { page.setRange(id, range) }
            page.setUnavailable(logic.unavailable, reason: L10n.tr("Mac 版では使用できません。", comment: "共通設定：Mac 版不能用的项目"))
            page.setUnavailable(logic.notYet, reason: L10n.tr("この項目は今後のバージョンで対応します。", comment: "共通設定：以后的版本移植的项目"))
            logic.adjustLayout(page)	// 第 67 步：Mac 版で隠す項目
            logic.enable(page)
            page.onChange = { [weak self, weak page] id in
                guard let self, let page else { return }
                logic.changed(id, page, self.values)
                logic.enable(page)
            }
            page.onButton = { [weak self, weak page] id in
                guard let self, let page else { return }
                logic.buttonPressed(id, page, self.values, window: self.window)
                logic.enable(page)
            }
        } else {
            page.disableAll(reason: laterNote(for: dialogs.pages[index].dialog))
        }
        pages[index] = page
        return page
    }

    /// もう作ってあるページとその処理
    var loadedPages: [(page: PropPage, logic: CommonSettingsPageLogic)] {
        zip(pages, logics).compactMap { page, logic in
            guard let page, let logic else { return nil }
            return (page, logic)
        }
    }

    /// 页的名字（原版的标签）
    func pageName(_ index: Int) -> String {
        dialogs.pages[index].name
    }

    func pageIndex(named name: String) -> Int? {
        dialogs.pages.firstIndex { $0.name == name }
    }

    /// 换页（原版 PSN_KILLACTIVE 时 GetData）
    func showPage(_ index: Int) {
        let index = min(max(0, index), pageCount - 1)
        guard index != currentIndex else { return }
        leaveCurrentPage()
        currentIndex = index
        pageDidShow(index)
        let isNew = pages[index] == nil
        let page = self.page(index)
        if !isNew, let logic = logics[index] {
            logic.activate(page, values)	// 原版 PSN_SETACTIVE
            logic.enable(page)
        }
        pageContainer.subviews.forEach { $0.removeFromSuperview() }
        page.view.frame.origin = .zero
        pageContainer.addSubview(page.view)
        linkKeyViews(page)
        noteLabel.stringValue = logics[index] == nil ? laterNote(for: dialogs.pages[index].dialog) : ""
        if sidebar.selectedRow != index {
            sidebar.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
        }
    }

    /// 第 8 次全面测试（B11）：ページを替えたら Tab の順番もつなぎ直す（最初のページの後は、Tab でページの中の欄へ行けなかった）
    fileprivate func linkKeyViews(_ page: PropPage) {
        var last = page.linkKeyViews(after: sidebar)
        for button in bottomButtons {
            last.nextKeyView = button
            last = button
        }
        last.nextKeyView = sidebar
    }

    private func leaveCurrentPage() {
        guard currentIndex >= 0, let page = pages[currentIndex], let logic = logics[currentIndex] else { return }
        logic.getData(page, values)
    }

    // MARK: ヘルプ

    /// 显示着的页的ヘルプ（第 49 步。原版 PSN_HELP）
    @objc func showHelp(_ sender: Any?) {
        guard currentIndex >= 0, HelpViewer.show(dialog: dialogs.pages[currentIndex].dialog) else { return NSSound.beep() }
    }

    // MARK: OK / キャンセル

    /// OK：看过的页的值写回，保存 sakura.ini，通知所有窗口（原版 PSN_APPLY → ApplyData → MYWM_CHANGESETTING）
    @objc func ok(_ sender: Any?) {
        leaveCurrentPage()
        let changed = !values.changes.isEmpty
        let succeeded = values.apply()
        didApply(changed: changed)
        if !succeeded {
            NSSound.beep()
        }
        closeWindow()
    }

    /// キャンセル：什么也不改
    @objc func cancel(_ sender: Any?) {
        closeWindow()
    }

    private func closeWindow() {
        window?.close()
    }

    func windowWillClose(_ notification: Notification) {
        didClose()
    }

    // MARK: 页的列表

    func numberOfRows(in tableView: NSTableView) -> Int {
        pageCount
    }

    /// 一覧の下の空いた所を押しても、選んでいるページの印を残す（原版はタブ：いつもどれかが選ばれている）
    func tableView(_ tableView: NSTableView, selectionIndexesForProposedSelection proposed: IndexSet) -> IndexSet {
        proposed.isEmpty ? tableView.selectedRowIndexes : proposed
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let label = NSTextField(labelWithString: dialogs.pages[row].title ?? dialogs.pages[row].name)
        label.font = NSFont.systemFont(ofSize: NSFont.systemFontSize)
        label.setAccessibilityIdentifier("\(identifierPrefix)Page_\(dialogs.pages[row].name)")
        return label
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        let row = sidebar.selectedRow
        if row >= 0 { showPage(row) }
    }
}

/// 共通設定窗口。一次只有一个（原版也是）
final class CommonSettingsWindowController: PropSheetWindowController {
    /// 打开着的窗口
    private(set) static var shared: CommonSettingsWindowController?
    /// 上次的页（原版 CPropCommon::m_nPageNum：下次从这页开始）
    static var lastPage = 0

    /// F_OPTION_*（設定 > 共通設定 的各页）→ 页（原版 CViewCommander::Command_OPTION_* 的 ID_PROPCOM_PAGENUM_*）
    static let pageOfCommand: [Int: Int] = [
        32000: 0,	// F_OPTION_GENERAL 全般
        32001: 1,	// F_OPTION_WINDOW ウィンドウ
        32018: 2,	// F_OPTION_MAINMENU メインメニュー
        32010: 3,	// F_OPTION_TOOLBAR ツールバー
        32015: 4,	// F_OPTION_TAB タブバー
        32016: 5,	// F_OPTION_STATUSBAR ステータスバー
        32002: 6,	// F_OPTION_EDIT 編集
        32003: 7,	// F_OPTION_FILE ファイル
        32014: 8,	// F_OPTION_FNAME ファイル名表示
        32004: 9,	// F_OPTION_BACKUP バックアップ
        32005: 10,	// F_OPTION_FORMAT 書式
        32007: 11,	// F_OPTION_GREP 検索
        32008: 12,	// F_OPTION_KEYBIND キー割り当て
        32009: 13,	// F_OPTION_CUSTMENU カスタムメニュー
        32011: 14,	// F_OPTION_KEYWORD 強調キーワード
        32012: 15,	// F_OPTION_HELPER 支援
        32013: 16,	// F_OPTION_MACRO マクロ
        // 32017 F_OPTION_PLUGIN プラグイン：第 67 步からページがない（Mac 版にはプラグインがない。前回のページを開く）
    ]

    /// 第 67 步：Mac 版にない機能のページ（差異表「做不到」7：プラグイン）は出さない
    static let hiddenPages: Set<String> = ["IDD_PROP_PLUGIN"]

    static func withoutHiddenPages(_ dialogs: PropDialogs) -> PropDialogs {
        PropDialogs(pages: dialogs.pages.filter { !hiddenPages.contains($0.dialog) }, dialogs: dialogs.dialogs)
    }

    init?(store: CommonSettingsStore = CoreCommonSettingsStore(), page: Int = 0) {
        super.init(dialogs: PropDialogs.load().map(Self.withoutHiddenPages), values: CommonSettingsValues(store: store),
                   title: L10n.tr("共通設定", comment: "共通設定窗口的标题（原版 STR_PROPCOMMON）"),
                   identifierPrefix: "CommonSettings", logic: CommonSettingsPages.logic(for:), page: page)
        addResetAllButton()
    }

    /// 左下、ヘルプの「?」の右の「すべて初期設定に戻す…」（Mac 版独有。SettingsReset.swift）。
    /// OK・キャンセルから離して置く（押し間違えにくい）。押すと確認が出る
    private(set) lazy var resetAllButton: NSButton = {
        let button = NSButton(title: L10n.tr("すべて初期設定に戻す…", comment: "共通設定窗口左下的按钮（Mac 版）"),
                              target: SettingsResetter.shared, action: #selector(SettingsResetter.resetAllSettings(_:)))
        button.bezelStyle = .rounded
        button.setAccessibilityIdentifier("CommonSettingsResetAll")
        return button
    }()

    private func addResetAllButton() {
        guard let content = window?.contentView,
              let help = content.subviews.first(where: { ($0 as? NSButton)?.bezelStyle == .helpButton }) else { return }
        let button = resetAllButton
        button.sizeToFit()
        button.frame = NSRect(x: help.frame.maxX + 8, y: 12, width: button.frame.width, height: 28)
        content.addSubview(button)
        bottomButtons.append(button)	// Tab でも行ける
        linkKeyViews(page(currentIndex))
        // 下の説明（今後対応のページの注記）はボタンの右から
        let left = max(noteLabel.frame.minX, button.frame.maxX + 8)
        noteLabel.frame = NSRect(x: left, y: noteLabel.frame.minY, width: max(0, noteLabel.frame.maxX - left), height: noteLabel.frame.height)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    /// 打开（已经打开时到前面，换到这页）。page 是 nil 时是上次的页
    static func show(page: Int? = nil) {
        if let shared {
            if let page { shared.showPage(page) }
            shared.showWindow(nil)
            return
        }
        guard let controller = CommonSettingsWindowController(page: page ?? lastPage) else {
            NSSound.beep()
            return
        }
        shared = controller
        controller.window?.center()
        controller.showWindow(nil)
    }

    override func pageDidShow(_ index: Int) {
        Self.lastPage = index
    }

    override func didApply(changed: Bool) {
        if changed {
            EditorCore.resetMigemo()	// 第 44 步：Migemo の辞書を次に使うときに読み直す（原版は再起動まで読み直さない）
            NotificationCenter.default.post(name: EditorTextView.commonSettingsDidChangeNotification, object: nil)
        }
        // キー割り当て が変わった：メニューのショートカットを新しい割り当てで（第 41 步）
        if values.appliedSections.contains("KeyBind") {
            KeyCommands.reloadBindings()
            NotificationCenter.default.post(name: MainMenuBuilder.keyBindingsDidChangeNotification, object: nil)
        }
        // メインメニュー が変わった：菜单栏を作り直す（第 41 步）
        if values.appliedSections.contains("MainMenu") {
            NotificationCenter.default.post(name: MainMenuBuilder.mainMenuDidChangeNotification, object: nil)
        }
        // 強調キーワード（とそれを使うタイプ別設定）が変わった：全部の文書を新しい設定で（原版 F_REDRAW）
        if values.appliedSections.contains(where: { $0 == "KeyWords" || $0.hasPrefix("Types(") }) {
            TypeSettingsWindowController.keywordSetsDidChange(removed: values.removedKeywordSets, except: nil)
            NotificationCenter.default.post(name: TypeSettingsWindowController.didChangeNotification, object: nil, userInfo: ["index": -1])
        }
    }

    override func didClose() {
        if Self.shared === self { Self.shared = nil }
    }

}

// MARK: - 菜单的动作

extension NSApplication {
    /// 設定 > 共通設定（F_OPTION）、各页（F_OPTION_GENERAL 等）、App 菜单的「設定…」（第 39 步）
    @objc func showCommonSettings(_ sender: Any?) {
        let code = EditorTextView.commandCode(of: sender) ?? 0
        CommonSettingsWindowController.show(page: CommonSettingsWindowController.pageOfCommand[code])
    }
}

// MARK: - ウィンドウの位置と大きさ

/// ウィンドウの位置と大きさ（原版 CDlgWinSize：共通設定 > ウィンドウ の「位置と大きさの設定」）。
/// 布局是原版的对话框模板 IDD_WINPOSSIZE。「閉じる」でも閉じるボタンでも値を取る（原版 IDOK、IDCANCEL とも GetData）
final class WinSizeDialog: NSObject, NSWindowDelegate {
    /// 原版 DoModal の引数（eSaveWinSize、eSaveWinPos、nWinSizeType、rc）
    struct Values: Equatable {
        /// 大きさ：0 指定しない、1 継承する、2 直接指定（WINSIZEMODE_*）
        var saveSize: Int
        /// 起動時の位置：同上
        var savePosition: Int
        /// 0 普通、2 最大化、1 最小化（SIZE_RESTORED、SIZE_MAXIMIZED、SIZE_MINIMIZED）
        var sizeType: Int
        var width: Int
        var height: Int
        var x: Int
        var y: Int
    }

    let page: PropPage
    let title: String
    private(set) var values: Values
    private var window: NSWindow?

    init?(values: Values) {
        guard let definition = PropDialogs.load()?.dialog("IDD_WINPOSSIZE") else { return nil }
        page = PropPage(definition: definition)
        title = definition.name
        self.values = values
        super.init()
        // 原版 OnInitDialog
        page.setItems("IDC_COMBO_WINTYPE", [L10n.tr("普通", comment: "STR_DLGWINSZ_NORMAL"),
                                            L10n.tr("最大化", comment: "STR_DLGWINSZ_MAXIMIZE"),
                                            L10n.tr("(最小化)", comment: "STR_DLGWINSZ_MINIMIZE")], selected: 0)
        setData()
        page.setRange("IDC_EDIT_SX", 0...30000)
        page.setRange("IDC_EDIT_SY", 0...30000)
        page.setRange("IDC_EDIT_WX", -30000...30000)
        page.setRange("IDC_EDIT_WY", -30000...30000)
        page.onChange = { [weak self] _ in self?.renewItemState() }
        page.onButton = { [weak self] id in
            if id == "IDOK" { self?.close() }
        }
    }

    private static let sizeButtons = ["IDC_RADIO_WINSIZE_DEF", "IDC_RADIO_WINSIZE_SAVE", "IDC_RADIO_WINSIZE_SET"]
    private static let positionButtons = ["IDC_RADIO_WINPOS_DEF", "IDC_RADIO_WINPOS_SAVE", "IDC_RADIO_WINPOS_SET"]

    /// 原版 SetData
    private func setData() {
        page.setChecked(Self.sizeButtons[(1...2).contains(values.saveSize) ? values.saveSize : 0], true)
        page.setChecked(Self.positionButtons[(1...2).contains(values.savePosition) ? values.savePosition : 0], true)
        page.select("IDC_COMBO_WINTYPE", values.sizeType == 1 ? 2 : values.sizeType == 2 ? 1 : 0)
        page.setText("IDC_EDIT_SX", Self.dlgItemIntText(values.width))
        page.setText("IDC_EDIT_SY", Self.dlgItemIntText(values.height))
        page.setText("IDC_EDIT_WX", Self.dlgItemIntText(values.x))
        page.setText("IDC_EDIT_WY", Self.dlgItemIntText(values.y))
        renewItemState()
    }

    /// 原版 SetDlgItemInt(…, TRUE) の文字。第 68 步：未設定の CW_USEDEFAULT（0x80000000）は原版の表示と同じ「-0」
    static func dlgItemIntText(_ value: Int) -> String {
        value == Int(Int32.min) ? "-0" : String(value)
    }

    /// 第 68 步：原版は編集窓口の大きさ・位置が変わるたびに共通設定へ書く（CEditWnd の WM_SIZE・WM_MOVE。「継承する」のとき）。
    /// Mac 版は窓口の大きさを共通設定に書かないので、対話框を開くときに今の編集窓口の値を入れる（原版で表示される値と同じ）
    static func withCurrentWindow(_ values: Values, frame: NSRect?) -> Values {
        guard let frame else { return values }
        var result = values
        if values.saveSize == 1 {
            result.width = Int(frame.width.rounded())
            result.height = Int(frame.height.rounded())
        }
        if values.savePosition == 1 {
            // 原版の座標は画面の左上が原点
            let top = (NSScreen.screens.first?.frame.maxY ?? frame.maxY)
            result.x = Int(frame.minX.rounded())
            result.y = Int((top - frame.maxY).rounded())
        }
        return result
    }

    /// 今の編集窓口（一番手前）の枠
    static func currentEditorFrame() -> NSRect? {
        NSApp.orderedWindows.first { $0.windowController is EditorWindowController }?.frame
            ?? NSApp.windows.first { $0.windowController is EditorWindowController && $0.isVisible }?.frame
    }

    /// 原版 GetData
    func getData() {
        if let index = Self.sizeButtons.firstIndex(where: page.isChecked) { values.saveSize = index }
        if let index = Self.positionButtons.firstIndex(where: page.isChecked) { values.savePosition = index }
        switch page.selectedIndex("IDC_COMBO_WINTYPE") {
        case 2: values.sizeType = 1	// SIZE_MINIMIZED
        case 1: values.sizeType = 2	// SIZE_MAXIMIZED
        default: values.sizeType = 0	// SIZE_RESTORED
        }
        values.width = page.signedInt("IDC_EDIT_SX")
        values.height = page.signedInt("IDC_EDIT_SY")
        values.x = page.signedInt("IDC_EDIT_WX")
        values.y = page.signedInt("IDC_EDIT_WY")
    }

    /// 原版 RenewItemState：直接指定のときだけ数を変えられる
    func renewItemState() {
        let position = page.isChecked("IDC_RADIO_WINPOS_SET")
        page.setEnabled("IDC_EDIT_WX", position)
        page.setEnabled("IDC_EDIT_WY", position)
        let size = page.isChecked("IDC_RADIO_WINSIZE_SET")
        page.setEnabled("IDC_COMBO_WINTYPE", size)
        page.setEnabled("IDC_EDIT_SX", size)
        page.setEnabled("IDC_EDIT_SY", size)
        // 第 68 步：原版は数値欄だけ無効にする。上下ボタン（IDC_SPIN_*）はいつも使える
        for id in ["IDC_EDIT_WX", "IDC_EDIT_WY", "IDC_EDIT_SX", "IDC_EDIT_SY"] { page.setStepperEnabled(id, true) }
    }

    /// 「閉じる」
    func close() {
        if let window {
            window.close()	// windowWillClose で GetData
        } else {
            getData()
        }
    }

    /// 閉じるまで待つ（原版 DoModal）
    func runModal(parent: NSWindow?) {
        let panel = page.makePanel(title: title, styleMask: [.titled, .closable], deferred: false)
        panel.setAccessibilityIdentifier("WinSizeDialog")
        panel.delegate = self
        (page.control("IDOK") as? NSButton)?.keyEquivalent = "\r"
        panel.center(on: parent)
        window = panel
        _ = NSApp.runModal(for: panel)
        window = nil
    }

    func windowWillClose(_ notification: Notification) {
        getData()
        NSApp.stopModal()
    }
}
