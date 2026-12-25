// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge

/// 履歴とお気に入りの管理（第 63 步。原版 CDlgFavorite・IDD_FAVORITE。F_FAVORITE 設定 > 履歴の管理）。
///
/// - タブは原版と同じ 9 種類（ファイル、フォルダー、ファイル・フォルダー除外、検索、置換、GREPファイル、GREPフォルダー、
///   コマンド、カレントディレクトリ）。データは核心库の HistoryList（原版 CRecent）で、sakura.ini の履歴そのもの。
/// - 1 列目は「0 〜 Z」の連番とメニューに出ない項目の「(非表示)」（原版 FormatFavoriteColumn）、ファイル・フォルダーは
///   お気に入りのチェックボックス。2 列目は文字。見出しを押すと並べ替え（▼昇順・▲降順。原版 ListViewSort）。
/// - ボタン：追加（編集できる種類）、すべて・お気に入り以外・存在しない項目（確認あり）・選択項目の削除、閉じる、ヘルプ。
///   右クリックのメニュー（編集・新規追加・除外リストに追加・各削除）、ダブルクリックで編集、Delete キーで選択項目の削除。
/// - チェックの変更は閉じるとき・削除などの前に履歴に書く（原版 GetFavorite・GetData）。
/// - 手前に来たとき、ほかの窓口が履歴を変えていたら作り直してメッセージを出す（原版 OnActivate → RefreshList）。
/// - 原版はモーダルの対話框。Mac 版は一つだけ開くモードレスのパネル（ウィンドウ一覧と同じ）。
///   タブ（原版 SysTabControl32）は NSSegmentedControl。全部のタブが見えるように最初の幅を広げることがある。
///   大きさは変えられる（原版 WS_THICKFRAME：一覧は四方、ボタンは下。最小は最初の大きさ、最大は 2 倍）
final class FavoriteDialog: NSObject, NSWindowDelegate {
    static private(set) var current: FavoriteDialog?

    /// 確認（原版 ConfirmMessage：はい・いいえ）。単体テストで差し替える
    static var confirm: (String, NSWindow?) -> Bool = { message, _ in
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = message
        alert.addButton(withTitle: L10n.tr("はい", comment: "MB_YESNO"))
        alert.addButton(withTitle: L10n.tr("いいえ", comment: "MB_YESNO"))
        return alert.runModal() == .alertFirstButtonReturn
    }
    /// 警告（原版 WarningMessage）。単体テストで差し替える
    static var warning: (String, NSWindow?) -> Void = { message, _ in
        EditorTextView.showMessage(message, style: .warning)
    }
    /// 右クリックのメニューを出す（単体テストで差し替える：メニューと、選ばれた項目を返す）
    static var popUpMenu: ((NSMenu, NSView, NSPoint) -> Void) = { menu, view, point in
        menu.popUp(positioning: nil, at: point, in: view)
    }

    // 文字（sakura_rc.h の STR_DLGFAV_*）
    enum Str {
        static let favorite = 34141, confDelFav = 34142, confDelNotFav = 34143, confDelPath = 34144
        static let delimiter = 34145, favRefresh = 34146
        static let add = 34149, addPrompt = 34150, edit = 34151, editPrompt = 34152
        static let menuEdit = 34153, menuAdd = 34154, menuExclude = 34155, menuDelAll = 34156
        static let menuDelNotFav = 34157, menuDelInvalid = 34158, menuDelSel = 34159, listLimitOver = 34160
    }

    static let listIDs = ["IDC_LIST_FAVORITE_FILE", "IDC_LIST_FAVORITE_FOLDER", "IDC_LIST_FAVORITE_EXCEPTMRU",
                          "IDC_LIST_FAVORITE_SEARCH", "IDC_LIST_FAVORITE_REPLACE", "IDC_LIST_FAVORITE_GREP_FILE",
                          "IDC_LIST_FAVORITE_GREP_FOLDER", "IDC_LIST_FAVORITE_CMD", "IDC_LIST_FAVORITE_CUR_DIR"]

    let window: NSPanel
    let page: PropPage
    let tabs: NSSegmentedControl
    /// 種類ごとの履歴（原版 m_aFavoriteInfo[].m_pRecent）
    let histories: [HistoryList]
    private(set) var currentTab = 0
    /// 一覧の行 → 履歴の番号（原版 lParam。並べ替えると変わる）
    private(set) var rowIndexes: [Int] = []
    /// 一覧のチェック（履歴の番号 → お気に入り）。種類ごと
    private var favorites: [[Bool]]
    /// 一覧を作ったときの文字（履歴の番号 → 文字）。種類ごと。
    /// 第 8 次全面测试（C1）：このパネルはモードレスなので、開いている間にほかのファイルを開くと履歴の番号がずれる。
    /// チェックを履歴に書くときは番号ではなく文字で探す（前は、お気に入りが別のファイルに移った）
    private var itemTexts: [[String]]
    /// 種類ごとの表示数（原版 m_nViewCount）と並べ替え（原版 m_aListViewInfo：列、昇順）
    private var viewCounts: [Int]
    private var sorts: [(column: Int, ascending: Bool)]
    /// 履歴が変わったときのメッセージ（原版 m_szMsg）
    private(set) var refreshMessage = ""

    /// 設定 > 履歴の管理（F_FAVORITE。原版 Command_Favorite）
    @discardableResult
    static func show(parent: NSWindow?) -> FavoriteDialog? {
        if let current {
            current.window.makeKeyAndOrderFront(nil)
            return current
        }
        guard let dialog = FavoriteDialog() else { return nil }
        current = dialog
        DialogRectMemory.place(dialog.window, key: "rcFavoriteDialog", parent: parent, saveOnClose: false)	// 第 72 步（差異表 32）
        dialog.window.makeKeyAndOrderFront(nil)
        return dialog
    }

    init?(dialogID: String = "IDD_FAVORITE") {
        guard let definition = PropDialogs.load("EditSupportDialogs")?.dialog(dialogID) else { return nil }
        page = PropPage(definition: definition)
        histories = (0..<HistoryList.kindCount).compactMap { HistoryKind(rawValue: $0).map(HistoryList.init(kind:)) }
        favorites = Array(repeating: [], count: histories.count)
        itemTexts = Array(repeating: [], count: histories.count)
        viewCounts = Array(repeating: 0, count: histories.count)
        sorts = Array(repeating: (column: -1, ascending: true), count: histories.count)
        tabs = NSSegmentedControl(labels: histories.map(\.caption), trackingMode: .selectOne, target: nil, action: nil)
        window = NSPanel(contentRect: NSRect(origin: .zero, size: page.view.frame.size), styleMask: [.titled, .closable, .resizable],
                         backing: .buffered, defer: true)
        window.title = definition.name
        window.isReleasedWhenClosed = false
        window.hidesOnDeactivate = false
        window.identifier = NSUserInterfaceItemIdentifier("FavoriteDialog")
        super.init()
        window.delegate = self
        setUpControls()
        window.setContentSize(page.view.frame.size)	// タブのために広げた大きさ（contentView を入れると窓口の大きさに合わせられる）
        window.contentView = page.view
        // 原版 OnMinMaxInfo：最初の大きさより小さくしない、2 倍まで
        window.contentMinSize = page.view.frame.size
        window.contentMaxSize = NSSize(width: page.view.frame.width * 2, height: page.view.frame.height * 2)
        for tab in histories.indices { setDataOne(tab, select: 0) }
        page.setText("IDC_STATIC_FAVORITE_MSG", "")
        selectTab(0)
    }

    var list: PropList? { page.list(Self.listIDs[0]) }

    private func setUpControls() {
        let view = page.view
        // タブ（原版 IDC_TAB_FAVORITE：3,4,374,15）。一覧は 1 つを全部のタブで使う（原版は種類ごとの ListView を出し入れ）
        let listFrame = page.control(Self.listIDs[0])?.frame ?? NSRect(x: 6, y: 27, width: 700, height: 340)
        for id in Self.listIDs.dropFirst() { page.control(id)?.isHidden = true }
        tabs.segmentStyle = .rounded
        tabs.controlSize = .small
        tabs.font = PropPage.font
        tabs.target = self
        tabs.action = #selector(tabChanged(_:))
        tabs.setAccessibilityIdentifier("FavoriteDialog.tabs")
        tabs.sizeToFit()
        let tabWidth = tabs.frame.width
        // 全部のタブが見えるように広げる
        let needed = tabWidth + listFrame.minX * 2
        if needed > view.frame.width {
            let extra = (needed - view.frame.width).rounded(.up)
            view.setFrameSize(NSSize(width: view.frame.width + extra, height: view.frame.height))
            if let scroll = page.control(Self.listIDs[0]) {
                scroll.setFrameSize(NSSize(width: scroll.frame.width + extra, height: scroll.frame.height))
            }
        }
        tabs.frame = NSRect(x: listFrame.minX, y: max(2, listFrame.minY - tabs.frame.height - 2),
                            width: tabWidth, height: tabs.frame.height)
        view.addSubview(tabs)
        // 原版 anchorList：一覧は四方（ANCHOR_ALL）、ボタン・メッセージは下（ANCHOR_BOTTOM）、タブは上（ANCHOR_LEFT_RIGHT）
        view.autoresizesSubviews = true
        for sub in view.subviews where sub !== tabs {
            sub.autoresizingMask = sub is NSScrollView ? [.width, .height] : [.maxXMargin, .minYMargin]
        }
        tabs.autoresizingMask = [.maxXMargin, .maxYMargin]
        (page.control("IDOK") as? NSButton)?.keyEquivalent = "\r"	// DEFPUSHBUTTON
        page.onButton = { [weak self] id in self?.buttonClicked(id) }
        if let list {
            list.table.identifier = NSUserInterfaceItemIdentifier("FavoriteList")
            list.table.allowsMultipleSelection = true	// 原版は LVS_SINGLESEL なし
            list.table.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
            list.cellView = { [weak self] row, column in self?.cell(row: row, column: column) }
            list.onDoubleClick = { [weak self] _, _ in self?.editItem() }
            list.onRightClick = { [weak self] _, _ in self?.rightMenu() }
            list.onHeaderClick = { [weak self] column in self?.sort(column: column, reverse: true) }
            list.onSelect = { [weak self] in self?.updateUIState() }
            list.table.onDeleteKey = { [weak self] in
                self?.deleteSelected()
                return true
            }
        }
    }

    var history: HistoryList { histories[currentTab] }

    // MARK: - 一覧

    /// 列（原版 OnInitDialog：お気に入りの列と種類の名前の列）
    private func setColumns() {
        guard let list, let scroll = page.control(Self.listIDs[0]) else { return }
        let total = scroll.frame.width - 24
        // 1 列目の幅（原版：「M (非表示)」等の一番広い文字。チェックボックスの分を足す）
        let font = PropPage.font
        var first = (EditorCore.resourceString(Str.favorite) as NSString).size(withAttributes: [.font: font]).width + 16
        for i in 0..<40 {
            let w = (HistoryList.columnLabel(i, view: false) as NSString).size(withAttributes: [.font: font]).width + 30
            first = max(first, w)
        }
        let sort = sorts[currentTab]
        var titles = [EditorCore.resourceString(Str.favorite), history.caption]
        if sort.column >= 0 && sort.column < titles.count { titles[sort.column] += sort.ascending ? "▼" : "▲" }
        list.setColumns(titles, widths: [first.rounded(.up), max(60, total - first)])
    }

    /// 1 つのタブの一覧を作る（原版 SetDataOne）。select：選ぶ行（-1 は選ばない）
    private func setDataOne(_ tab: Int, select: Int) {
        let h = histories[tab]
        viewCounts[tab] = h.viewCount
        favorites[tab] = (0..<h.itemCount).map { h.isFavorite($0) }
        itemTexts[tab] = (0..<h.itemCount).map { h.itemText($0) }
        guard tab == currentTab else { return }
        rowIndexes = Array(0..<h.itemCount)
        applySort()
        reloadList()
        var row = -1
        if select >= 0 && select < rowIndexes.count { row = select }
        if rowIndexes.count > 0 && select >= 0 && row == -1 { row = select > 0 ? rowIndexes.count - 1 : 0 }
        if row >= 0 { list?.select(row) }
    }

    /// 第 68 步：あるタブの一覧の文字（原版はタブごとに ListView があり、隠れたタブの一覧も読める。测试・対照用）
    func rowTexts(tab: Int) -> [String] {
        guard histories.indices.contains(tab) else { return [] }
        let h = histories[tab]
        let viewCount = h.viewCount
        return (0..<h.itemCount).map { HistoryList.columnLabel($0, view: $0 < viewCount) + "\t" + h.itemText($0) }
    }

    private func reloadList() {
        list?.setRows(rowIndexes.map { [HistoryList.columnLabel($0, view: $0 < viewCounts[currentTab]), history.itemText($0)] })
    }

    /// 格子（1 列目はお気に入りのチェックボックス）
    private func cell(row: Int, column: Int) -> NSView? {
        guard rowIndexes.indices.contains(row) else { return nil }
        let index = rowIndexes[row]
        let text = column == 0 ? HistoryList.columnLabel(index, view: index < viewCounts[currentTab]) : history.itemText(index)
        if column == 0 && history.haveFavorite {
            let check = NSButton(checkboxWithTitle: text, target: self, action: #selector(checkClicked(_:)))
            check.font = PropPage.font
            check.controlSize = .small
            check.tag = index
            check.state = favorites[currentTab].indices.contains(index) && favorites[currentTab][index] ? .on : .off
            check.setAccessibilityIdentifier("FavoriteList.check.\(row)")
            return check
        }
        let label = NSTextField(labelWithString: text)
        label.font = PropPage.font
        label.lineBreakMode = .byTruncatingMiddle
        return label
    }

    @objc private func checkClicked(_ sender: NSButton) {
        setFavoriteCheck(index: sender.tag, sender.state == .on)
    }

    /// 一覧のチェック（履歴の番号）。履歴に書くのは GetFavorite のとき
    func setFavoriteCheck(index: Int, _ on: Bool) {
        guard favorites[currentTab].indices.contains(index) else { return }
        favorites[currentTab][index] = on
    }

    /// 並べ替え（原版 ListViewSort：0 列は番号、1 列は文字の大文字小文字を区別しない比較）。reverse：同じ列なら逆に
    func sort(column: Int, reverse: Bool) {
        var s = sorts[currentTab]
        if s.column != column {
            s.ascending = true
        } else {
            s.ascending = reverse ? !s.ascending : true
        }
        s.column = column
        sorts[currentTab] = s
        let selected = selectedIndexes
        applySort()
        setColumns()
        reloadList()
        for index in selected { if let row = rowIndexes.firstIndex(of: index) { list?.table.selectRowIndexes([row], byExtendingSelection: true) } }
    }

    private func applySort() {
        let s = sorts[currentTab]
        guard s.column >= 0 else { return }
        let h = history
        rowIndexes.sort { a, b in
            let r: Int
            if s.column == 0 {
                r = a - b
            } else {
                switch h.itemText(a).caseInsensitiveCompare(h.itemText(b)) {
                case .orderedAscending: r = -1
                case .orderedDescending: r = 1
                case .orderedSame: r = 0
                }
            }
            return s.ascending ? r < 0 : r > 0
        }
    }

    /// 選んでいる行の履歴の番号（一覧の順）
    var selectedIndexes: [Int] {
        (list?.table.selectedRowIndexes ?? []).compactMap { rowIndexes.indices.contains($0) ? rowIndexes[$0] : nil }
    }

    /// 行を選ぶ（単体テスト・UI テスト用）
    func selectRows(_ rows: [Int]) {
        list?.table.selectRowIndexes(IndexSet(rows), byExtendingSelection: false)
    }

    // MARK: - タブ

    @objc private func tabChanged(_ sender: NSSegmentedControl) {
        selectTab(sender.selectedSegment)
    }

    /// タブを選ぶ（原版 TabSelectChange）
    func selectTab(_ tab: Int) {
        guard histories.indices.contains(tab) else { return }
        page.setText("IDC_STATIC_FAVORITE_MSG", "")
        currentTab = tab
        tabs.selectedSegment = tab
        setColumns()
        setDataOne(tab, select: 0)
        updateUIState()
    }

    // MARK: - 状態

    /// ボタンの有効・無効（原版 UpdateUIState）
    func updateUIState() {
        let h = history
        let count = h.itemCount
        page.setEnabled("IDC_BUTTON_ADD_FAVORITE", h.editable && count <= h.arrayCount)
        page.setEnabled("IDC_BUTTON_CLEAR", count > 0)
        page.setEnabled("IDC_BUTTON_DELETE_NOFAVORATE", h.haveFavorite && count > 0)
        page.setEnabled("IDC_BUTTON_DELETE_NOTFOUND", h.filePath && count > 0)
        page.setEnabled("IDC_BUTTON_DELETE_SELECTED", count > 0)
    }

    /// 一覧のチェックを履歴に書く（原版 GetFavorite）
    func applyFavorites(_ tab: Int) {
        let h = histories[tab]
        guard h.haveFavorite else { return }
        for (text, on) in zip(itemTexts[tab], favorites[tab]) {
            let index = h.findItem(text)
            if index >= 0 { h.setFavorite(on, at: index) }
        }
    }

    /// 閉じるとき（原版 GetData：お気に入りを書いて表示数を更新）。App を終わるときも（第 8 次全面测试 C2）
    func getData() {
        for tab in histories.indices where histories[tab].haveFavorite {
            applyFavorites(tab)
            histories[tab].updateView()
        }
    }

    private func format(_ id: Int, _ arg: String) -> String {
        EditorCore.resourceString(id).replacingOccurrences(of: "%s", with: arg).trimmingCharacters(in: .newlines)
    }

    // MARK: - ボタン

    func buttonClicked(_ id: String) {
        switch id {
        case "IDOK", "IDCANCEL":
            close()
        case "IDC_BUTTON_CLEAR":
            deleteAll()
        case "IDC_BUTTON_DELETE_NOFAVORATE":
            deleteNoFavorite()
        case "IDC_BUTTON_DELETE_NOTFOUND":
            deleteNotFound()
        case "IDC_BUTTON_DELETE_SELECTED":
            deleteSelected()
        case "IDC_BUTTON_ADD_FAVORITE":
            addItem()
        case "IDC_BUTTON_HELP":
            _ = HelpViewer.show(dialog: page.definition.dialog)
        default:
            break
        }
    }

    /// すべて削除（原版 IDC_BUTTON_CLEAR）
    func deleteAll() {
        page.setText("IDC_STATIC_FAVORITE_MSG", "")
        guard Self.confirm(format(Str.confDelFav, history.caption), window) else { return }
        history.deleteAllItems()
        setDataOne(currentTab, select: 0)
        updateUIState()
    }

    /// お気に入り以外削除（原版 IDC_BUTTON_DELETE_NOFAVORATE）
    func deleteNoFavorite() {
        page.setText("IDC_STATIC_FAVORITE_MSG", "")
        guard history.haveFavorite, Self.confirm(format(Str.confDelNotFav, history.caption), window) else { return }
        applyFavorites(currentTab)
        history.deleteItemsNoFavorite()
        history.updateView()
        setDataOne(currentTab, select: 0)
        updateUIState()
    }

    /// 存在しない項目削除（原版 IDC_BUTTON_DELETE_NOTFOUND）
    func deleteNotFound() {
        page.setText("IDC_STATIC_FAVORITE_MSG", "")
        guard history.filePath, Self.confirm(format(Str.confDelPath, history.caption), window) else { return }
        applyFavorites(currentTab)
        history.deleteNotFoundItems()
        history.updateView()
        setDataOne(currentTab, select: 0)
        updateUIState()
    }

    /// 選択項目削除（原版 DeleteSelected：大きい番号から削除し、削除した次の行を選ぶ）
    @discardableResult
    func deleteSelected() -> Int {
        page.setText("IDC_STATIC_FAVORITE_MSG", "")
        guard let table = list?.table, !table.selectedRowIndexes.isEmpty else { return 0 }
        applyFavorites(currentTab)
        let lastRow = table.selectedRowIndexes.last ?? -1
        let indexes = selectedIndexes.sorted(by: >)
        for index in indexes { history.deleteItem(index) }
        history.updateView()
        var next = lastRow + 1 - indexes.count
        if next >= history.itemCount { next = history.itemCount - 1 }
        setDataOne(currentTab, select: next)
        updateUIState()
        return indexes.count
    }

    /// 追加（原版 AddItem：入力ダイアログ）
    func addItem() {
        guard history.editable else { return }
        guard let text = InputDialog.run(title: EditorCore.resourceString(Str.add), message: EditorCore.resourceString(Str.addPrompt),
                                         maxLength: max(0, history.textMaxLength - 1), parent: window) else { return }
        applyFavorites(currentTab)
        if history.appendItem(text) {
            setDataOne(currentTab, select: -1)
            updateUIState()
        }
    }

    /// 編集（原版 EditItem：ダブルクリック・メニュー）
    func editItem() {
        guard history.editable, let index = selectedIndexes.first else { return }
        guard let text = InputDialog.run(title: EditorCore.resourceString(Str.edit), message: EditorCore.resourceString(Str.editPrompt),
                                         text: history.itemText(index), maxLength: max(0, history.textMaxLength - 1),
                                         parent: window) else { return }
        applyFavorites(currentTab)
        if history.editItem(index, text: text) {
            setDataOne(currentTab, select: index)
            updateUIState()
        }
    }

    /// 除外リストに追加（原版 RightMenu の MENU_ADD_EXCEPT）
    func addToExceptList() {
        page.setText("IDC_STATIC_FAVORITE_MSG", "")
        let except = histories[HistoryKind.exceptMRU.rawValue]
        let indexes = selectedIndexes
        guard !indexes.isEmpty else { return }
        var full = false
        for index in indexes {
            if except.arrayCount <= except.itemCount {
                full = true
            } else {
                except.appendItem(history.itemText(index))
            }
        }
        if full { Self.warning(EditorCore.resourceString(Str.listLimitOver), window) }
        setDataOne(HistoryKind.exceptMRU.rawValue, select: -1)
        updateUIState()
    }

    // MARK: - 右クリックのメニュー（原版 RightMenu）

    /// メニューを作る（項目の tag：100 編集、101 除外リストに追加、102 新規追加、200〜203 削除）
    func makeRightMenu() -> NSMenu {
        let h = history
        let except = histories[HistoryKind.exceptMRU.rawValue]
        let menu = NSMenu()
        menu.autoenablesItems = false
        func add(_ id: Int, _ tag: Int, _ enabled: Bool) {
            let item = NSMenuItem(title: RecentMenu.labelWithoutMnemonic(EditorCore.resourceString(id)), action: #selector(menuSelected(_:)),
                                  keyEquivalent: "")
            item.target = self
            item.tag = tag
            item.isEnabled = enabled
            menu.addItem(item)
        }
        add(Str.menuEdit, 100, h.editable && h.itemCount > 0)
        menu.addItem(.separator())
        add(Str.menuAdd, 102, h.editable)
        if h.addExcept { add(Str.menuExclude, 101, except.itemCount <= except.arrayCount) }
        menu.addItem(.separator())
        add(Str.menuDelAll, 200, h.itemCount > 0)
        add(Str.menuDelNotFav, 201, h.haveFavorite && h.itemCount > 0)
        add(Str.menuDelInvalid, 202, h.filePath && h.itemCount > 0)
        add(Str.menuDelSel, 203, h.itemCount > 0)
        return menu
    }

    private func rightMenu() {
        guard let table = list?.table, let event = NSApp.currentEvent else { return }
        Self.popUpMenu(makeRightMenu(), table, table.convert(event.locationInWindow, from: nil))
    }

    @objc func menuSelected(_ sender: NSMenuItem) {
        switch sender.tag {
        case 100: editItem()
        case 101: addToExceptList()
        case 102: addItem()
        case 200: deleteAll()
        case 201: deleteNoFavorite()
        case 202: deleteNotFound()
        case 203: deleteSelected()
        default: break
        }
    }

    // MARK: - 履歴の変化（原版 RefreshList・RefreshListOne）

    /// ほかで履歴が変わった種類を作り直す。変わった種類があれば true とメッセージ
    @discardableResult
    func refreshList() -> Bool {
        var changed: [String] = []
        for tab in histories.indices {
            let h = histories[tab]
            // 原版：項目の数・表示する数・それぞれの文字（一覧に出ている文字）が今の履歴と同じか。
            // 第 8 次全面测试：前は今の履歴どうしを比べていたので、履歴がいっぱいのとき（1 つ増えて 1 つ消える）に気づかなかった
            let same = viewCounts[tab] == h.viewCount && itemTexts[tab] == (0..<h.itemCount).map { h.itemText($0) }
            if !same {
                let selected = tab == currentTab ? (list?.selectedRow ?? 0) : 0
                let text = tab == currentTab && rowIndexes.indices.contains(selected) ? itemTexts[tab][rowIndexes[selected]] : nil
                setDataOne(tab, select: selected)
                // 行の番号ではなく、選んでいた項目を選び直す（このあとの「選択項目削除」で別の項目を消さない）
                if let text, let row = rowIndexes.firstIndex(where: { itemTexts[tab][$0] == text }), row != selected { list?.select(row) }
                changed.append(h.caption)
            }
        }
        refreshMessage = changed.isEmpty ? "" : format(Str.favRefresh, changed.joined(separator: EditorCore.resourceString(Str.delimiter)))
        if !changed.isEmpty { updateUIState() }
        return !changed.isEmpty
    }

    func windowDidBecomeKey(_ notification: Notification) {
        // 原版 OnActivate（WA_ACTIVE）：作り直してメッセージ
        refreshList()
        page.setText("IDC_STATIC_FAVORITE_MSG", refreshMessage)
    }

    func close() {
        getData()
        // 第 7 次全面重测（S34・S65）：orderOut では willClose の通知が来ないので、ここで位置と大きさを覚える（原版 OnDestroy）
        if window.isVisible { DialogRectMemory.save(window, key: "rcFavoriteDialog") }
        window.orderOut(nil)
        if Self.current === self { Self.current = nil }
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        close()	// 原版：[X] も OK と同じ
        return false
    }
}

extension EditorTextView {
    /// 設定 > 履歴の管理（F_FAVORITE。原版 Command_Favorite）
    @objc func showFavoriteDialog(_ sender: Any?) {
        FavoriteDialog.show(parent: window)
    }
}
