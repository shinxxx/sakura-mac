// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge
import os

/// 编辑视图的查找状态（第 32 步。原版 CEditView 的 m_strCurSearchKey、m_sCurSearchOption 等）
struct SearchState {
    /// 现在的查找文字（原版 m_strCurSearchKey）
    var key = "" { didSet { markCache.removeAll() } }
    /// 现在的查找条件（原版 m_sCurSearchOption）
    var options: EditorSearchOptions = [] { didSet { markCache.removeAll() } }
    /// 取得查找文字时的历史序号（原版 m_nCurSearchKeySequence。-1 是还没有设置）
    var sequence = -1
    /// 对话框改了查找文字（原版 m_bCurSearchUpdate）
    var updated = false
    /// 显示検索文字列的颜色（原版 m_bCurSrchKeyMark）
    var markOn = false
    /// 検索開始位置（原版 m_ptSrchStartPos_PHY。「検索開始位置へ戻る」用）
    var startPosition: EditorPosition?
    /// 对话框打开后还没有登记検索開始位置（原版 m_bSearch）
    var registerStart = false
    /// 上次长度 0 的匹配的位置（原版是长度 0 的选择范围）
    var zeroMatch: EditorPosition?
    /// 每个逻辑行的検索文字列的位置（绘制用。内容、查找文字变化时清空）
    var markCache: [Int: [EditorSearchMark]] = [:]
}

extension EditorSearchStatus {
    /// 見つからないまま終わった（途中でやめたときも。1.0.2）。画面は「見つからない」ときと同じにする
    var endedWithoutMatch: Bool { self == .notFound || self == .timedOut }
}

/// 查找、置换、指定行へジャンプ的命令（第 32 步。原版 CViewCommander_Search.cpp、CViewCommander_Bookmark.cpp）
extension EditorTextView {
    // MARK: - 消息

    /// 测试用：代替显示消息框和蜂鸣。参数是消息（nil 是蜂鸣）
    static var messageHandler: ((String?) -> Void)?

    /// 显示消息（原版 InfoMessage / OkMessage。原版的消息框是模态的，这里也用模态）
    static func showMessage(_ text: String, informative: String = "", style: NSAlert.Style = .informational) {
        if let handler = messageHandler {
            handler(informative.isEmpty ? text : text + "\n" + informative)
            return
        }
        let alert = NSAlert()
        alert.alertStyle = style
        alert.messageText = text
        alert.informativeText = informative
        alert.runModal()
    }

    /// 核心库的消息框（第 58 步。原版 ErrorMessage・WarningMessage・InfoMessage 等。例：コード変換の失敗
    /// 「変換でエラーが発生しました」）。type は原版 ::MessageBox の uType。
    /// 「はい／いいえ」等の問いは核心库の既定の答え（IDYES／IDOK）を返し、表示しない（今のところ核心库の操作では出ない）。
    /// 1.0.2（卡死测试）：MB_OKCANCEL（CMemory のメモリ不足）は OK だけで表示する。前は何も知らせずに、中身が空になっていた
    static func showCoreMessage(_ text: String, caption: String, type: UInt) -> Int {
        guard type & 0x0F <= 1 else { return defaultCoreMessageAnswer(type) }
        let style: NSAlert.Style = switch type & 0xF0 {
        case 0x10: .critical	// MB_ICONSTOP（ErrorMessage）
        case 0x30: .warning		// MB_ICONEXCLAMATION（WarningMessage）
        default: .informational
        }
        showMessage(text, style: style)
        return 1	// IDOK
    }

    /// 表示しないときの答え（平台层の既定と同じ：はい／いいえの問いは IDYES、ほかは IDOK）
    nonisolated static func defaultCoreMessageAnswer(_ type: UInt) -> Int {
        switch type & 0x0F {
        case 0x04, 0x03: return 6	// MB_YESNO・MB_YESNOCANCEL → IDYES
        default: return 1
        }
    }

    /// 核心库からの表示の依頼。別のスレッド（ファイルを手分けして読むとき等）からは、メインスレッドで表示して、答えは待たない：
    /// メインスレッドがそのスレッドの終わりを待っていることがある（1.0.2。前はそのまま表示しようとして App ごと終了した）
    nonisolated static func receiveCoreMessage(_ text: String, caption: String, type: UInt,
                                               show: @escaping @MainActor (String, String, UInt) -> Int) -> Int {
        guard !Thread.isMainThread else { return MainActor.assumeIsolated { show(text, caption, type) } }
        // 手分けした全部のスレッドが同じことを知らせるので、まだ表示していないものと同じなら一つにする
        if waitingCoreMessages.withLock({ $0.insert(text).inserted }) {
            DispatchQueue.main.async {
                _ = waitingCoreMessages.withLock { $0.remove(text) }
                _ = show(text, caption, type)
            }
        }
        return defaultCoreMessageAnswer(type)
    }
    private nonisolated static let waitingCoreMessages = OSAllocatedUnfairLock(initialState: Set<String>())

    /// 蜂鸣（原版 ErrorBeep / DefaultBeep）
    static func beep() {
        if let handler = messageHandler {
            handler(nil)
        } else {
            NSSound.beep()
        }
    }

    /// 正则表达式的错误（原版 CBregexp：STR_REGEX_COMPILE_ERR_PREAMBLE）
    static func showRegexpError(_ error: String) {
        showMessage(L10n.tr("正規表現の構文に誤りがあります。", comment: "STR_REGEX_COMPILE_ERR_PREAMBLE"),
                    informative: L10n.tr("詳細：", comment: "STR_REGEX_COMPILE_ERR_PREAMBLE") + error,
                    style: .warning)
    }

    /// 正規表現の検索に時間がかかりすぎて、途中でやめた（1.0.2，卡死测试。Mac 版独有）。見つからなかったのとは違うので、
    /// 「見つからないときにメッセージを表示」の設定にかかわらず知らせる
    static func showSearchTimedOut() {
        showMessage(L10n.tr("検索に時間がかかりすぎるため、途中でやめました。", comment: "正規表現の検索（Mac 版）"),
                    informative: L10n.tr("(a+)+ のように繰り返しを重ねた正規表現は、行の中身によってはとても時間がかかります。検索文字列を見直してください。",
                                         comment: "正規表現の検索（Mac 版）"),
                    style: .warning)
    }

    /// 正则表达式的语法检查（原版 CheckRegexpSyntax）。没有错误时 true
    static func checkRegexpSyntax(_ pattern: String, options: EditorSearchOptions) -> Bool {
        guard options.contains(.regularExpression) else { return true }
        if let error = EditorCore.regexpSyntaxError(pattern, matchCase: options.contains(.matchCase)) {
            showRegexpError(error)
            return false
        }
        return true
    }

    /// 找不到时（原版 AlertNotFound）：设置了「見つからないときにメッセージを表示」时显示消息，否则蜂鸣
    static func alertNotFound(_ message: String, replaceAll: Bool = false) {
        if EditorCore.searchSettings.notifyNotFound && !replaceAll {
            showMessage(message)
        } else {
            beep()
        }
    }

    /// 找不到时的消息里的查找文字（原版：_MAX_PATH 字为止，长的加「...」）
    static func keyName(_ key: String) -> String {
        let utf16 = Array(key.utf16)
        let maxPath = 260
        guard utf16.count > maxPath else { return key }
        return String(utf16CodeUnits: utf16, count: maxPath) + "..."
    }

    // MARK: - 查找的状态

    /// 查找命令的输入：光标和选择（长度 0 的匹配也算选择）
    var searchView: EditorSearchView {
        if let selection {
            return EditorSearchView(caret: caret, hasSelection: true, selection: selection)
        }
        let empty = EditorRange(from: caret, to: caret)
        if let zero = searchState.zeroMatch, Self.same(zero, caret), !isBoxSelection {
            return EditorSearchView(caret: caret, hasSelection: true, selection: empty)
        }
        return EditorSearchView(caret: caret, hasSelection: false, selection: empty)
    }

    /// 查找命令的结果放到画面上：找到的范围选中，光标在开头（原版 SetSelectArea + MoveCursor）
    func applySearchView(_ view: EditorSearchView) {
        if view.hasSelection && !Self.same(view.selection.from, view.selection.to) {
            let anchor = Self.same(view.caret, view.selection.from) ? view.selection.to : view.selection.from
            setSelection(from: anchor, to: view.caret)
            // 第 8 次全面测试（B18）：⇧ で広げるときの起点は見つけた文字の始め（原版 SetSelectArea の m_sSelectBgn）
            selectionBase = EditorRange(from: view.selection.from, to: view.selection.from)
            searchState.zeroMatch = nil
            // 第 70 步（差異表 9）：改行の後で終わる一致（正規表現の \n 等）の終わりは、原版では次の行の先頭ではなく
            // 同じ行の改行の後（LogicToLayout(行, 改行込みの長さ)）。マクロの GetSelectLineTo・GetSelectColumnTo 用
            let to = view.selection.to
            if to.column == 0 && to.line > view.selection.from.line, let anchor = selectionAnchor {
                let line = to.line - 1
                let end = document.layoutPosition(of: EditorPosition(line: line, column: document.line(at: line, withEol: true).utf16.count))
                selectionEndBeyondText = (anchor: anchor, caret: caret, to: end)
            }
        } else {
            setCaret(view.caret)
            searchState.zeroMatch = view.hasSelection ? view.caret : nil
            // 第 70 步（差異表 7）：幅 0 の一致も選択中（原版 SetSelectArea で始点＝終点。マクロの IsTextSelected は 1）
            if view.hasSelection {
                selectionAnchor = view.caret
                emptySelectionKept = true
            }
        }
    }

    /// 对话框设置查找文字（原版 CDlgFind::GetData / CDlgReplace::GetData 的后半）
    func setSearchKey(_ key: String, options: EditorSearchOptions) {
        if searchState.key != key || searchState.options != options {
            searchState.key = key
            searchState.options = options
            searchState.updated = true
        }
        searchState.sequence = EditorCore.searchKeySequence
    }

    /// 决定现在的查找文字（原版 CEditView::ChangeCurRegexp）。
    /// 视图的查找文字是空的、或者别的视图查找过（「次・前検索で他のビューの検索条件を引き継ぐ」）时，用历史的第一个。
    /// 正则表达式有错误时显示消息，返回 false
    @discardableResult
    func changeCurrentRegexp() -> Bool {
        let settings = EditorCore.searchSettings
        var changed = false
        if searchState.key.isEmpty || (settings.inheritKeyOtherView && searchState.sequence < EditorCore.searchKeySequence) {
            searchState.key = EditorCore.searchKeyHistory.first ?? ""
            searchState.options = settings.options
            searchState.sequence = EditorCore.searchKeySequence
            changed = true
        } else if searchState.updated {
            changed = true
        }
        searchState.updated = false
        if changed {
            if !searchState.key.isEmpty && !Self.checkRegexpSyntax(searchState.key, options: searchState.options) {
                searchState.markOn = false
                needsDisplay = true
                return false
            }
            searchState.markOn = true
            needsDisplay = true
            return true
        }
        if !searchState.markOn {
            searchState.markOn = true
            needsDisplay = true
        }
        return true
    }

    /// range 里到第一个换行（CR・LF）为止的部分。查找的初始文字、F1・关键字帮助只用选择的第一行：
    /// 以前把选择的文字全部取出来再切，选了几百万行时每次要几秒。
    /// NEL・LS・PS 换行的行接着看下一行（firstLine 也不在那里切，结果相同）
    func firstLineRange(_ range: EditorRange) -> EditorRange {
        var line = range.from.line
        while line < range.to.line, ![.crlf, .lf, .cr].contains(document.eol(ofLine: line)) { line += 1 }
        guard line < range.to.line else { return range }
        let column = document.lineLength(at: line)
        return EditorRange(from: range.from, to: EditorPosition(line: line, column: line == range.from.line ? max(range.from.column, column) : column))
    }

    /// 选择范围或光标位置的单词（原版 GetCurrentTextForSearch。到第一个换行为止）
    func currentTextForSearch() -> String {
        var text = ""
        if let selection {
            text = document.text(in: firstLineRange(selection))
        } else if var box = boxRange {
            box.bottom = box.top	// 矩形也只取第一行
            text = document.boxText(box)
        } else {
            var range = EditorRange()
            if document.wordRange(at: caret, range: &range) {
                text = document.text(in: range)
            }
        }
        return Self.firstLine(text)
    }

    /// 带进对话框（検索・置換・Grep）的文字的上限（UTF-16 的数）。
    /// 原版不限长度（GetCurrentTextForSearchDlg 的 bStripMaxPath = false，CDlgFind 的 Combo_LimitText 也注释掉了），
    /// 但 Mac 的输入框（NSComboBox）放进几十万字以上的一行会卡几秒（卡死测试：一行 200 万字时 2 秒）。
    /// 上限取 Windows 的组合框能输入的字数的默认值 30,000，截取的办法和原版 LimitStringLengthW 一样（不切开代用对）
    static let searchDialogTextLimit = 30_000

    /// 带进对话框的文字（选择范围或光标位置的单词，到第一个换行为止，不超过 searchDialogTextLimit）
    func currentTextForSearchDialogField() -> String {
        Self.limitStringLength(currentTextForSearch(), Self.searchDialogTextLimit)
    }

    /// 对话框的初始查找文字（原版 GetCurrentTextForSearchDlg）
    func currentTextForSearchDialog() -> String {
        if hasSelection { return currentTextForSearchDialogField() }
        if EditorCore.searchSettings.caretTextForSearch {
            let text = currentTextForSearchDialogField()
            if !text.isEmpty { return text }
        }
        // 历史里有别的视图登记的新的查找文字时用它，否则用这个视图的查找文字
        if let first = EditorCore.searchKeyHistory.first, searchState.sequence < EditorCore.searchKeySequence {
            return first
        }
        return searchState.key
    }

    // MARK: - 命令

    /// 検索 > 検索…（F_SEARCH_DIALOG）
    @objc func showFindPanel(_ sender: Any?) {
        guard !hasMarkedText() else { return }
        let text = currentTextForSearchDialog()
        if let panel = findPanel, panel.window?.isVisible == true {
            panel.activate(text: text)
            return
        }
        let panel = findPanel ?? FindPanelController(view: self)
        findPanel = panel
        panel.open(text: text)
    }

    /// 検索 > 置換…（F_REPLACE_DIALOG）
    @objc func showReplacePanel(_ sender: Any?) {
        guard !hasMarkedText() else { return }
        let text = currentTextForSearchDialog()
        if let panel = replacePanel, panel.window?.isVisible == true {
            panel.activate(text: text)
            return
        }
        let panel = replacePanel ?? ReplacePanelController(view: self)
        replacePanel = panel
        // 選択範囲が複数行のときは「選択範囲」（原版 Command_REPLACE_DIALOG：IsTextSelected() && !IsLineOne()。
        // 折り返した行・矩形選択も、画面の行で数える）
        let selected = boxSelection.map { $0.top != $0.bottom } ?? selectionLayoutRange.map { $0.from.line != $0.to.line } ?? false
        panel.open(text: text, selected: selected)
    }

    /// 検索 > 次を検索（F_SEARCH_NEXT）
    @objc func searchNext(_ sender: Any?) {
        searchNextCommand()
    }

    /// 検索 > 前を検索（F_SEARCH_PREV）
    @objc func searchPrevious(_ sender: Any?) {
        searchPrevCommand()
    }

    /// 次を検索（原版 Command_SEARCH_NEXT）。notFoundMessage は見つからないときのメッセージ（nil は標準）
    func searchNextCommand(notFoundMessage: String? = nil) {
        guard !hasMarkedText() else { return }
        guard changeCurrentRegexp(), !searchState.key.isEmpty else { return }
        let settings = EditorCore.searchSettings
        let result: EditorSearchResult
        let status: EditorSearchStatus
        if let lock = lockedSearchSelect {
            let r = searchLocked(next: true, lock)	// 第 89 步：選択のロック中
            result = r.0
            status = r.1
        } else {
            // 矩形選択は後ろの角（下の行、同じ行なら右）から。見つからなければキャレットはそこに残る
            // （原版：SetCaretLayoutPos( GetSelect().GetTo() )。前はキャレットの位置から探していた）
            let corner = boxSelectionEnd
            let oldView = corner.map { searchView(from: $0, empty: boxAnchor == boxEnd) } ?? searchViewFromLayout
            // 見つからないときのキャレット：選択があればその終わり、なければそのまま。どちらもレイアウト位置で
            // （行末より右・折り返した行の行末のことがある）
            let oldLayout = corner ?? selectionLayoutRange?.to ?? caretLayoutForAnchor
            let start = corner.map { document.logicPosition(of: $0) } ?? (oldView.hasSelection ? oldView.selection.to : caretLogicRaw)
            let keepLock = selectingLock && !isBoxSelection && selectionAnchor != nil
            result = document.searchNext(searchState.key, options: searchState.options, view: oldView, searchAll: settings.searchAll)
            // 移動履歴（第 34 步）。第 89 步：選択があれば原版はキャレットを選択の終わりへ動かしてから積む
            if result.status == .found || result.status == .wrapped { addCurrentLineToHistory(at: start) }
            clearBoxSelectionForSearch()
            applySearchView(result.view)
            // 第 76・89 步：見つからないとき、改行の後で終わる選択からなら同じ行の改行の後（次の行の先頭にしない。原版
            // SetCaretLayoutPos(GetSelect().GetTo())）、行末より右のキャレットはそのまま
            if result.status.endedWithoutMatch, let oldLayout, !result.view.hasSelection { setCaretLayout(oldLayout) }
            if keepLock { keepSelectingLockAfterSearch(result) }
            status = result.status
        }
        switch status {
        case .found:
            break
        case .wrapped:
            sendSearchStatus(next: true, wrapped: true)	// 第 44 步：ステータスメッセージ
        case .invalidPattern:
            Self.showRegexpError(result.error)
        case .timedOut:
            Self.showSearchTimedOut()
        default:
            sendSearchStatus(next: true, wrapped: nil)
            Self.alertNotFound(notFoundMessage ?? String(format: L10n.tr(
                "前方(↓) に文字列 '%@' が１つも見つかりません。", comment: "STR_ERR_SRNEXT3"), Self.keyName(searchState.key)))
        }
    }

    /// 前を検索（原版 Command_SEARCH_PREV）
    func searchPrevCommand() {
        guard !hasMarkedText() else { return }
        guard changeCurrentRegexp(), !searchState.key.isEmpty else { return }
        let settings = EditorCore.searchSettings
        let result: EditorSearchResult
        let status: EditorSearchStatus
        if let lock = lockedSearchSelect {
            let r = searchLocked(next: false, lock)	// 第 89 步：選択のロック中
            result = r.0
            status = r.1
        } else {
            let oldView = searchViewFromLayout
            let oldLayout = caretLayoutForAnchor	// 前を検索は、選択があっても見つからなければキャレットを動かさない
            let keepLock = selectingLock && !isBoxSelection && selectionAnchor != nil
            result = document.searchPrev(searchState.key, options: searchState.options, view: oldView, searchAll: settings.searchAll)
            if result.status == .found || result.status == .wrapped { addCurrentLineToHistory() }	// 移動履歴（第 34 步）
            clearBoxSelectionForSearch()
            applySearchView(result.view)
            if result.status.endedWithoutMatch, let oldLayout {
                setCaretLayout(oldLayout)	// 第 89 步：行末より右のキャレットはそのまま
            }
            if keepLock { keepSelectingLockAfterSearch(result) }
            status = result.status
        }
        switch status {
        case .found:
            break
        case .wrapped:
            sendSearchStatus(next: false, wrapped: true)
        case .invalidPattern:
            Self.showRegexpError(result.error)
        case .timedOut:
            Self.showSearchTimedOut()
        default:
            sendSearchStatus(next: false, wrapped: nil)
            Self.alertNotFound(String(format: L10n.tr(
                "後方(↑) に文字列 '%@' が１つも見つかりません。", comment: "STR_ERR_SRPREV3"), Self.keyName(searchState.key)))
        }
    }

    /// 第 89 步：検索の開始位置。キャレットが改行のある行の行末より右（矩形選択で行末を越えた・改行で終わる一致の後）なら、
    /// 原版 LineColumnToIndex は改行の後ろ（改行を含む行の長さ）を返すので、その行の $ 等は探さない
    var searchViewFromLayout: EditorSearchView {
        let view = searchView
        guard !view.hasSelection, let o = caretLayoutOverride, afterEolPosition(o) != nil else { return view }
        return searchView(from: o, empty: false)
    }

    /// レイアウト位置 at から探す。empty：そこに幅 0 の選択がある（1 文字先から。無限マッチ対策）
    private func searchView(from at: EditorLayoutPosition, empty: Bool) -> EditorSearchView {
        var p = logicPosition(row: at.line, x: at.x)
        if afterEolPosition(at) != nil { p.column = document.line(at: p.line, withEol: true).utf16.count }
        return EditorSearchView(caret: p, hasSelection: empty, selection: EditorRange(from: p, to: p))
    }

    /// 矩形選択の後ろの角（下の行、同じ行なら右。原版 m_sSelect.GetTo()）。矩形選択でなければ nil
    private var boxSelectionEnd: EditorLayoutPosition? {
        guard validBoxRange != nil else { return nil }
        let end = boxAnchor.row > boxEnd.row || (boxAnchor.row == boxEnd.row && boxAnchor.x > boxEnd.x) ? boxAnchor : boxEnd
        return EditorLayoutPosition(line: end.row, x: Int(end.x))
    }

    /// 第 89 步：選択のロック中の検索に使う原版の選択（m_sSelectBgn の点＝起点、m_sSelect）。ロック中で選択がある
    /// （BeginSelect の直後の幅 0 も選択）ときだけ。矩形選択・選択が解除されたとき（起点に戻った）は nil
    var lockedSearchSelect: (bgn: EditorPosition, select: EditorRange)? {
        guard selectingLock, !isBoxSelection, let anchor = selectionAnchor else { return nil }
        if let s = validLockSearchSelection { return (anchor, s) }
        if let sel = selection { return (anchor, sel) }
        if lockedSelectionCleared { return nil }
        return (anchor, EditorRange(from: caret, to: caret))
    }

    /// 第 89 步：選択のロック中の次を検索・前を検索（原版 Command_SEARCH_NEXT・Command_SEARCH_PREV の bSelecting）。
    /// 起点は変えず、選択をマッチまで広げる（ChangeSelectAreaByCurrentCursor：次はマッチの終わり、前はマッチの始めまで）。
    /// キャレットはマッチの始め、ロックは続く。見つからないとき：次は元の選択の始め〜検索前のキャレット、前は元の選択のまま
    func searchLocked(next: Bool, _ lock: (bgn: EditorPosition, select: EditorRange)) -> (EditorSearchResult, EditorSearchStatus) {
        let key = searchState.key, options = searchState.options
        let searchAll = EditorCore.searchSettings.searchAll
        let origCaret = caret
        let bgn = lock.bgn
        var historyAt = origCaret
        var result: EditorSearchResult
        var wrapped = false
        if next {
            // 起点がキャレット以後なら選択の始めから、そうでなければ選択の終わりから。幅 0 の選択は 1 文字進める（無限マッチ対策）
            let flag1 = !Self.less(bgn, origCaret)
            let start = flag1 ? lock.select.from : lock.select.to
            let isOne = Self.same(lock.select.from, lock.select.to)
            historyAt = start
            result = document.searchNext(key, options: options, view: EditorSearchView(
                caret: start, hasSelection: isOne, selection: EditorRange(from: start, to: start)), searchAll: searchAll)
            // 選択の始めから探してキャレットの位置で一致したら、その一致の後ろから探し直す（幅 0 は 1 文字進める）
            if flag1, result.status == .found || result.status == .wrapped, Self.same(result.view.selection.from, start) {
                let m = result.view.selection
                let firstWrapped = result.status == .wrapped
                result = document.searchNext(key, options: options, view: EditorSearchView(
                    caret: m.to, hasSelection: Self.same(m.from, m.to), selection: EditorRange(from: m.to, to: m.to)), searchAll: searchAll)
                if firstWrapped && result.status == .found { wrapped = true }	// 折り返して見つけた（代码审查）
            }
            if result.status == .wrapped || wrapped { historyAt = origCaret }	// 原版：見つからなかったときにキャレットを戻してから先頭から探す
        } else {
            // 行末より右のキャレットは改行の後ろから（searchViewFromLayout と同じ。代码审查）
            var from = origCaret
            if let o = caretLayoutOverride, afterEolPosition(o) != nil {
                from = EditorPosition(line: origCaret.line, column: document.line(at: origCaret.line, withEol: true).utf16.count)
            }
            result = document.searchPrev(key, options: options, view: EditorSearchView(
                caret: from, hasSelection: false, selection: EditorRange(from: from, to: from)), searchAll: searchAll)
        }
        let status: EditorSearchStatus = wrapped ? .wrapped : result.status
        if result.status == .invalidPattern { return (result, status) }
        guard result.status == .found || result.status == .wrapped else {
            if next {
                lockSearchSelection = EditorRange(from: lock.select.from, to: origCaret)
                lockSearchSelectionEndLayout = nil	// 代码审查：前の一致の終わりを残さない
                needsDisplay = true	// 選択が変わる：描き直さないと、もうない選択の色が残る（S384）
            }
            return (result, status)
        }
        addCurrentLineToHistory(at: historyAt)
        let m = result.view.selection
        let end = next ? m.to : m.from
        extendingSelection = true
        setCaret(m.from)
        extendingSelection = false
        searchState.zeroMatch = nil
        selectingLock = true
        if Self.same(end, bgn) {
            // 起点に戻った：選択なし（原版 m_sSelect.Clear(-1)）。次の移動はキャレットから選択を始める（BeginSelectArea）
            selectionAnchor = caret
            lockedSelectionCleared = true
        } else {
            lockSearchSelection = Self.less(end, bgn) ? EditorRange(from: end, to: bgn) : EditorRange(from: bgn, to: end)
            // 改行の後で終わる一致（c\r\n 等）の終わりは、原版では次の行の先頭ではなく同じ行の改行の後（第 70 步と同じ）
            if next, Self.less(bgn, end), end.column == 0, end.line > m.from.line {
                let line = end.line - 1
                lockSearchSelectionEndLayout = document.layoutPosition(
                    of: EditorPosition(line: line, column: document.line(at: line, withEol: true).utf16.count))
            }
        }
        needsDisplay = true
        return (result, status)
    }

    /// 第 89 步：選択のロック中で選択がない（起点に戻って解除された）ときの検索の後も、原版はロックを解かない
    /// （DisableSelectArea を呼ばない）。見つかったら SetSelectArea：起点はマッチの始め
    private func keepSelectingLockAfterSearch(_ result: EditorSearchResult) {
        if result.status == .found || result.status == .wrapped {
            let m = result.view.selection
            selectionAnchor = m.from
            lockSearchSelection = m
            if m.to.column == 0 && m.to.line > m.from.line {	// 改行の後で終わる一致（代码审查）
                let line = m.to.line - 1
                lockSearchSelectionEndLayout = document.layoutPosition(
                    of: EditorPosition(line: line, column: document.line(at: line, withEol: true).utf16.count))
            }
            searchState.zeroMatch = nil
        } else {
            let layout = caretLayoutOverride
            selectionAnchor = caret
            selectionAnchorLayout = layout	// 行末より右のキャレットなら起点もそこ（代码审查）
            lockedSelectionCleared = true
        }
        selectingLock = true
        needsDisplay = true
    }

    /// 矩形選択中に検索したら矩形選択は解除する
    private func clearBoxSelectionForSearch() {
        if isBoxSelection { clearSelection() }
    }

    /// 置換（原版 Command_REPLACE）。置換後の文字列 replacement（paste 时是剪贴板的文字）。
    /// 剪贴板没有文字时返回 false（对话框关掉「クリップボードから貼り付ける」）。
    /// 第 87 步：原版と同じくレイアウト位置で（矩形選択は矩形の始めから探す、矩形・行モードのクリップボードは矩形・ラインモード貼り付け）
    @discardableResult
    func replaceCommand(_ replacement: String, options: EditorReplaceOptions) -> Bool {
        guard !hasMarkedText() else { return true }
        guard changeCurrentRegexp(), !searchState.key.isEmpty else { return true }
        var options = options
        options.search = searchState.options
        if options.target == .deleteLine { options.paste = false }
        var text = replacement
        var clip = EditorClipboardKind.normal
        if options.paste {
            guard let c = replaceClipboard else {
                Self.showMessage(L10n.tr("クリップボードに有効なデータがありません！", comment: "STR_ERR_CEDITVIEW_CMD10"))
                return false
            }
            text = c.text
            clip = c.kind
        }
        // 矩形選択では、2 つの角の点の上のほう（左上ではない）から探す（原版 MoveCursor( GetSelect().GetFrom() )）
        var layoutView = replaceLayoutView
        if layoutView.box {
            let range = macroLayoutSelection
            layoutView.selectFrom = range.from
            layoutView.selectTo = range.to
        }
        let result = document.replaceNextLayout(searchState.key, with: text, options: options, view: layoutView, clip: clip)
        if result.count > 0 { textChanged() }
        // 移動履歴（原版：置換の前と後の Command_SEARCH_NEXT で、探し始めた位置が入る）
        for (status, position) in [(result.status, result.searchedFrom), (result.next, result.searchedAgainFrom)] where status == .found || status == .wrapped {
            addCurrentLineToHistory(at: position)
        }
        applyReplaceLayoutView(result.layoutView)
        switch result.status {
        case .invalidPattern:
            Self.showRegexpError(result.error)
        case .timedOut:
            Self.showSearchTimedOut()
        case .notFound:
            Self.alertNotFound(String(format: L10n.tr(
                "前方(↓) に文字列 '%@' が１つも見つかりません。", comment: "STR_ERR_SRNEXT3"), Self.keyName(searchState.key)))
        default:
            if result.next == .notFound {
                Self.alertNotFound(L10n.tr("最後まで置換しました。", comment: "STR_ERR_CEDITVIEW_CMD11"))
            } else if result.next == .timedOut {
                Self.showSearchTimedOut()
            }
        }
        return true
    }

    /// すべて置換（原版 Command_REPLACE_ALL）。置換した数を返す。剪贴板没有文字时 nil
    func replaceAllCommand(_ replacement: String, options: EditorReplaceOptions) -> Int? {
        guard !hasMarkedText() else { return 0 }
        guard changeCurrentRegexp(), !searchState.key.isEmpty else { return 0 }
        var options = options
        options.search = searchState.options
        if options.target == .deleteLine { options.paste = false }
        var text = replacement
        var clip = EditorClipboardKind.normal
        if options.paste {
            guard let c = replaceClipboard else {
                Self.showMessage(L10n.tr("クリップボードに有効なデータがありません！", comment: "STR_ERR_CEDITVIEW_CMD10"))
                return nil
            }
            text = c.text
            clip = c.kind
        }
        // 第 87 步：「選択範囲」（矩形・幅 0 の選択も）と貼り付けは、原版と同じくレイアウト位置で置換する（原版 bFastMode でない処理）
        let layoutView = replaceLayoutView
        // 文書全体の置換の前の位置は移動履歴に入る（原版は Command_GOFILETOP から始める）：「前へ」で元の場所に戻れる
        if !(options.selectedArea && layoutView.selected) { addCurrentLineToHistory() }
        if options.paste || (options.selectedArea && layoutView.selected) {
            let panel = ReplaceRunningPanel(parent: window)
            let result = document.replaceAllLayout(searchState.key, with: text, options: options, view: layoutView, clip: clip) { count, line, lineCount in
                panel.update(count: count, line: line, lineCount: lineCount)
            }
            panel.close()
            if result.status == .invalidPattern {
                Self.showRegexpError(result.error)
                return 0
            }
            if result.count > 0 { textChanged() }
            applyReplaceLayoutView(result.layoutView)
            if result.timedOut { Self.showSearchTimedOut() }	// 置換した数は、呼び出し元（置換ダイアログ）がこのあと知らせる
            return result.count
        }
        options.selectedArea = false
        if isBoxSelection { clearSelection() }
        let panel = ReplaceRunningPanel(parent: window)
        let result = document.replaceAll(searchState.key, with: text, options: options, view: searchView) { count, line, lineCount in
            panel.update(count: count, line: line, lineCount: lineCount)
        }
        panel.close()
        if result.status == .invalidPattern {
            Self.showRegexpError(result.error)
            return 0
        }
        if result.count > 0 { textChanged() }
        applySearchView(result.view)
        if result.timedOut { Self.showSearchTimedOut() }
        return result.count
    }

    /// 第 87 步：置換に貼り付けるクリップボードのテキストと種類（原版 MyGetClipboardData・Command_PASTE）。
    /// 空の文字列も有効（原版：テキストがあれば空でも貼り付ける）。テキストがないときは nil
    var replaceClipboard: (text: String, kind: EditorClipboardKind)? {
        guard let text = pasteboardText else { return nil }
        let settings = document.editSettings
        let types = pasteboard.types ?? []
        if settings.autoColumnPaste && types.contains(Self.columnSelectType) { return (text, .box) }
        if settings.lineModePaste && types.contains(Self.lineSelectType) { return (text, .line) }
        return (text, .normal)
    }

    /// 第 87 步：置換の前の画面の状態（原版のキャレットと m_sSelect）。矩形選択は左上〜右下
    var replaceLayoutView: EditorReplaceLayoutView {
        var v = EditorReplaceLayoutView()
        v.caret = caretLayout
        v.caretLogic = caretLogicRaw
        if let box = validBoxRange {
            v.selected = true
            v.box = true
            v.selectFrom = EditorLayoutPosition(line: box.top, x: box.left)
            v.selectTo = EditorLayoutPosition(line: box.bottom, x: box.right)
        } else if macroIsTextSelected == 1 || searchView.hasSelection {
            let range = macroLayoutSelection
            v.selected = true
            v.selectFrom = range.from
            v.selectTo = range.to
        }
        return v
    }

    /// 第 87 步：置換の後の画面の状態を画面に（原版 SetSelectArea・MoveCursor。選択の始点・終点は原版のまま、逆向きのこともある）
    func applyReplaceLayoutView(_ v: EditorReplaceLayoutView) {
        clearSelection()
        let caretL = v.caret
        setCaretLayout(caretL)
        if v.selected && v.box {
            selectionAnchor = nil
            isBoxSelection = true
            boxSelectionCleared = false
            boxAnchor = BoxPoint(row: v.selectFrom.line, x: CGFloat(v.selectFrom.x))
            boxEnd = BoxPoint(row: v.selectTo.line, x: CGFloat(v.selectTo.x))
            replaceBoxSelection = (from: v.selectFrom, to: v.selectTo)
        } else if v.selected {
            let atFrom = caretL.line == v.selectFrom.line && caretL.x == v.selectFrom.x
            let anchorL = atFrom ? v.selectTo : v.selectFrom
            var anchor = document.logicPosition(of: anchorL)
            // 改行の後で終わる一致（\s・\n 等）の終わりは、原版では同じ行の改行の後（行の長さより大きい桁）。Mac 版の起点は次の行の頭
            // （検索の applySearchView と同じ）。前はそのままで、選択の文字が空になり、入力・貼り付けが何もしなかった
            let afterNewline = afterEolPosition(anchorL)
            if let afterNewline { anchor = afterNewline }
            let roundTrip = document.layoutPosition(of: anchor)
            selectionAnchor = anchor
            if afterNewline == nil, roundTrip.line != anchorL.line || roundTrip.x != anchorL.x { selectionAnchorLayout = anchorL }
            let from = atFrom ? document.logicPosition(of: v.selectFrom) : anchor
            selectionBase = EditorRange(from: from, to: from)	// 原版 SetSelectArea（B18）
            if v.selectFrom.line == v.selectTo.line && v.selectFrom.x == v.selectTo.x {
                // 幅 0 の一致も選択中（原版 SetSelectArea で始点＝終点。マクロの IsTextSelected は 1）
                searchState.zeroMatch = caret
                emptySelectionKept = true
            }
            replaceSelectionLayout = (anchor: anchor, caret: caret, from: v.selectFrom, to: v.selectTo)
            if afterNewline != nil { selectionEndBeyondText = (anchor: anchor, caret: caret, to: anchorL) }
        }
        // 原版のキャレットのロジック位置がレイアウト位置と合わないとき（「前に挿入」で見つからなかったとき）はその値を残す
        let logic = caretLogicRaw
        if logic.line != v.caretLogic.line || logic.column != v.caretLogic.column {
            staleCaretLogic = (layout: caretL, logic: v.caretLogic, changeCount: document.changeCount)
        }
        needsDisplay = true
    }

    /// 検索 > 検索マークの切替え（F_SEARCH_CLEARMARK）。
    /// 选择中：选择的文字作为查找文字显示颜色（不用正则表达式、单词单位）。没有选择：不显示查找文字的颜色
    @objc func toggleSearchMark(_ sender: Any?) {
        guard !hasMarkedText() else { return }
        if hasSelection {
            let text = currentTextForSearch()
            var options = searchState.options
            if searchState.sequence < EditorCore.searchKeySequence {
                options = EditorCore.searchSettings.options
            }
            options.remove(.regularExpression)
            options.remove(.wholeWord)
            searchState.key = text
            searchState.options = options
            if (text as NSString).length < 260 {
                EditorCore.addSearchKey(text)
                let settings = EditorCore.searchSettings
                settings.options = options
                EditorCore.searchSettings = settings
            }
            searchState.sequence = EditorCore.searchKeySequence
            searchState.updated = true
            changeCurrentRegexp()
        } else {
            searchState.markOn = false
        }
        needsDisplay = true
    }

    /// 検索 > 検索開始位置へ戻る（F_JUMP_SRCHSTARTPOS）
    @objc func jumpToSearchStart(_ sender: Any?) {
        guard !hasMarkedText() else { return }
        guard let start = searchState.startPosition else {
            Self.beep()
            return
        }
        setCaret(start)
    }

    /// 検索 > 指定行へジャンプ…（F_JUMP_DIALOG）
    @objc func showJumpDialog(_ sender: Any?) {
        guard !hasMarkedText(), let window else { return }
        JumpDialogController.shared.begin(for: self, in: window)
    }

    /// 指定行へジャンプ（原版 Command_JUMP）
    func jumpCommand(_ options: EditorJumpOptions) {
        var position = EditorPosition()
        guard document.jumpPosition(options, position: &position) else {
            Self.beep()
            return
        }
        addCurrentLineToHistory()	// 移動履歴（第 34 步，原版 Command_JUMP）
        // 第 89 步：選択のロック中・矩形選択のロック中は選択を広げる（原版 MoveCursorSelecting(…, m_bSelectingLock)。
        // 2006.07.09「選択状態を解除しないように」）
        moveCursorSelecting(position)
    }

    /// 検索メニューの有効・無効（原版 IsFuncEnable）。検索メニュー以外は nil
    func validateSearchMenuItem(_ menuItem: NSMenuItem) -> Bool? {
        switch menuItem.action {
        case #selector(showFindPanel(_:)), #selector(searchNext(_:)), #selector(searchPrevious(_:)),
             #selector(showReplacePanel(_:)), #selector(toggleSearchMark(_:)),
             #selector(showJumpDialog(_:)):
            return !hasMarkedText()
        case #selector(jumpToSearchStart(_:)):
            // 第 67 步：検索開始位置がないときは灰色（原版 IsFuncEnable：m_ptSrchStartPos_PHY.BothNatural()）
            return !hasMarkedText() && searchState.startPosition != nil
        default:
            return nil
        }
    }
}

// MARK: - 置換中（第 76 步）

/// すべて置換の「置換中」ダイアログ（原版 IDD_REPLACERUNNING / CDlgCancel）。
/// 原版は最初から出すが、すぐ終わる置換でちらつかないように showDelay 秒たってから作って出す（すぐ終わる置換では何も作らない）。
/// 置換は主スレッドで文書の編集の途中なので、16 ms ごとにこのダイアログあての入力だけを専用の実行ループのモードで取り出して処理する
/// （原版 BlockingHook。親の窓口の描画・タイマー・マクロの中止のタイマーはこのモードでは動かない）
final class ReplaceRunningPanel: NSObject {
    /// 出すまでの秒数（テストでは 0）
    static var showDelay: TimeInterval = 0.3
    /// 更新のたびに呼ぶ（テスト用：キャンセルを押す等）
    static var onUpdate: ((ReplaceRunningPanel) -> Void)?
    /// 最後のすべて置換のダイアログ（テスト用）
    static var last: ReplaceRunningPanel?
    /// 置換中の入力を取り出す実行ループのモード
    static let runLoopMode = RunLoop.Mode("jp.sakura-editor.ReplaceRunning")
    /// ほかの窓口あてなら捨てる入力
    private static let userInputTypes: Set<NSEvent.EventType> = [
        .leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp, .otherMouseDown, .otherMouseUp,
        .leftMouseDragged, .rightMouseDragged, .otherMouseDragged, .mouseMoved, .mouseEntered, .mouseExited,
        .scrollWheel, .keyDown, .keyUp, .flagsChanged, .magnify, .swipe, .rotate, .gesture, .beginGesture, .endGesture,
        .smartMagnify, .pressure, .directTouch, .tabletPoint, .tabletProximity, .cursorUpdate,
    ]

    private(set) var page: PropPage?
    private(set) var window: NSPanel?
    weak var parent: NSWindow?
    private(set) var canceled = false
    var isShown: Bool { window != nil }
    private let start = Date()
    private var lastUpdate = Date.distantPast

    init(parent: NSWindow?) {
        self.parent = parent
        super.init()
        Self.last = self
        EditorWindowController.endAllPinches()
    }

    var progressBar: NSProgressIndicator? { page?.control("IDC_PROGRESS_REPLACE") as? NSProgressIndicator }
    var countText: String { (page?.control("IDC_STATIC_KENSUU") as? NSTextField)?.stringValue ?? "" }

    /// 置換の各回から呼ぶ。false ならキャンセル
    func update(count: Int, line: Int, lineCount: Int) -> Bool {
        let now = Date()
        guard now.timeIntervalSince(lastUpdate) >= 0.016 || Self.onUpdate != nil else { return !canceled }
        lastUpdate = now
        if window == nil {
            guard now.timeIntervalSince(start) >= Self.showDelay, show() else { return !canceled }
        }
        page?.setText("IDC_STATIC_KENSUU", String(count))
        progressBar?.doubleValue = lineCount > 0 ? Double(min(line, lineCount)) * 100 / Double(lineCount) : 0
        window?.displayIfNeeded()
        Self.onUpdate?(self)
        processEvents()
        return !canceled
    }

    /// キャンセルを押したことにする（テスト用）
    func pressCancel() {
        page?.onButton?("IDCANCEL")
    }

    /// このダイアログあての入力だけ処理する。ほかの窓口あては捨てる（原版は親の窓口を使えなくする）
    private func processEvents() {
        guard let window else { return }
        while let event = NSApp.nextEvent(matching: .any, until: .distantPast, inMode: Self.runLoopMode, dequeue: true) {
            if event.window === window || (event.type == .keyDown && event.keyCode == 53) {
                window.sendEvent(event)
            } else if !Self.userInputTypes.contains(event.type) {
                NSApp.sendEvent(event)	// 窓口の作動・システムの通知等は普通に処理する
            }
        }
        window.displayIfNeeded()
    }

    private func show() -> Bool {
        guard let definition = PropDialogs.load("GrepDialogs")?.dialog("IDD_REPLACERUNNING") else { return false }
        let page = PropPage(definition: definition)
        let window = page.makePanel(title: definition.name, deferred: false)
        window.isFloatingPanel = true
        (page.control("IDCANCEL") as? NSButton)?.keyEquivalent = "\u{1b}"
        page.onButton = { [weak self] id in
            if id == "IDCANCEL" { self?.canceled = true }
        }
        self.page = page
        self.window = window
        if let parent {
            let frame = parent.frame
            window.setFrameOrigin(NSPoint(x: frame.midX - window.frame.width / 2, y: frame.midY - window.frame.height / 2))
            parent.addChildWindow(window, ordered: .above)
        }
        previousKey = NSApp.keyWindow
        window.makeKeyAndOrderFront(nil)
        return true
    }
    /// 出す前に入力先だった窓口（置換ダイアログ）。閉じたらそこへ戻す
    private weak var previousKey: NSWindow?

    func close() {
        guard let window else { return }
        parent?.removeChildWindow(window)
        window.orderOut(nil)
        if let previousKey, previousKey.isVisible { previousKey.makeKey() } else { parent?.makeKey() }
    }
}
