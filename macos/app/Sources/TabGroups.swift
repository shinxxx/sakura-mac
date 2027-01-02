// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge

/// タブのグループ（计划第 61 步。原版 CAppNodeManager・CAppNodeGroupHandle の EditNode の m_nGroup・m_nIndex と MRU の並び）。
///
/// 窓口なしで単体テストできるように、ここでは窓口の識別子（ObjectIdentifier）だけを扱う。
/// - entries は原版 m_pEditArr と同じく最近手前に来た順（先頭がいちばん最近。CRecentEditNode::AppendItem で先頭へ）。
/// - group：グループの番号（原版 m_nGroupSequences から振る）。order：タブの並びの番号（原版 m_nIndex。m_nSequences から振る）。
/// - 新しい窓口は最近手前に来た窓口のグループに入る（原版 AddEditWndList）。最初の窓口は新しいグループ。
struct TabGroupModel {
    struct Entry: Equatable {
        let id: ObjectIdentifier
        var group: Int
        var order: Int
    }

    /// 最近手前に来た順
    private(set) var entries: [Entry] = []
    private(set) var groupSequence = 0
    private(set) var orderSequence = 0
    /// 次に登録する窓口を新しいグループにする
    var newGroupForNextWindow = false
    /// 次に登録する窓口をこのグループにする（最後のタブを閉じたときの(無題)）
    var forcedGroupForNextWindow: Int?

    func group(of id: ObjectIdentifier) -> Int? { entries.first { $0.id == id }?.group }

    /// 窓口を登録する（原版 AddEditWndList）。登録済みならいちばん手前にする（TWNT_ORDER）。
    /// atFront：false のときは最後に足す（App が作った順に後から見つけた窓口）
    mutating func add(_ id: ObjectIdentifier, atFront: Bool = true) {
        if let index = entries.firstIndex(where: { $0.id == id }) {
            if atFront { entries.insert(entries.remove(at: index), at: 0) }
            return
        }
        let group: Int
        if let forced = forcedGroupForNextWindow {
            forcedGroupForNextWindow = nil
            group = forced
        } else if newGroupForNextWindow {
            // 第 72 步（差異表 28）：外から開いたファイルは新しいグループ（共通設定『タブバー』の「外部から起動するときは新しいウインドウで開く」）
            newGroupForNextWindow = false
            groupSequence += 1
            group = groupSequence
        } else if let recent = entries.first?.group {
            group = recent	// 最近アクティブのグループ
        } else {
            groupSequence += 1
            group = groupSequence	// 新規グループ
        }
        orderSequence += 1
        let entry = Entry(id: id, group: group, order: orderSequence)
        if atFront { entries.insert(entry, at: 0) } else { entries.append(entry) }
    }

    /// 手前に来た（原版 AddEditWndList の TWNT_ORDER）
    mutating func activate(_ id: ObjectIdentifier) { add(id) }

    /// 手前に来た順で、target のすぐ次にする（一度に開いたファイル：前に出さないで足したもの）
    mutating func placeNext(_ id: ObjectIdentifier, to target: ObjectIdentifier) {
        guard id != target, let index = entries.firstIndex(where: { $0.id == id }) else { return }
        let entry = entries.remove(at: index)
        entries.insert(entry, at: entries.firstIndex { $0.id == target }.map { $0 + 1 } ?? entries.count)
    }

    mutating func remove(_ id: ObjectIdentifier) { entries.removeAll { $0.id == id } }

    /// ないものを除く
    mutating func retain(_ live: Set<ObjectIdentifier>) { entries.removeAll { !live.contains($0.id) } }

    /// 同じグループのタブ（タブの並び。原版 GetOpenedWindowArr(bSort=TRUE) の自グループ）
    func tabs(inGroupOf id: ObjectIdentifier) -> [ObjectIdentifier] {
        guard let group = group(of: id) else { return [] }
        return tabs(inGroup: group)
    }

    func tabs(inGroup group: Int) -> [ObjectIdentifier] {
        entries.filter { $0.group == group }.sorted { $0.order < $1.order }.map(\.id)
    }

    /// 同じグループの窓口（最近手前に来た順）
    func recent(inGroup group: Int) -> [ObjectIdentifier] {
        entries.filter { $0.group == group }.map(\.id)
    }

    /// グループの先頭（見えている）窓口（原版 GetTopEditNode：グループの中でいちばん最近手前に来たもの）
    func top(ofGroup group: Int) -> ObjectIdentifier? { entries.first { $0.group == group }?.id }

    /// グループ（最近手前に来た順。原版 GetOpenedWindowArr のグループ MRU 順）
    var groupsByRecent: [Int] {
        var result: [Int] = []
        for entry in entries where !result.contains(entry.group) { result.append(entry.group) }
        return result
    }

    /// 全部の窓口：グループ MRU 順、グループの中はタブの並び（原版 GetOpenedWindowArr(bSort=TRUE)）。
    /// ウィンドウ一覧・タブ一覧のメニュー、ウィンドウ一覧ダイアログの順
    var allByTabOrder: [ObjectIdentifier] { groupsByRecent.flatMap { tabs(inGroup: $0) } }

    /// 全部の窓口：グループ MRU 順、グループの中は最近手前に来た順（原版 GetOpenedWindowArr(bSort=FALSE)）。
    /// すべて閉じる・グループを閉じるの順
    var allByRecent: [ObjectIdentifier] { groupsByRecent.flatMap { recent(inGroup: $0) } }

    /// 次・前のグループの先頭の窓口（原版 CTabWnd::GetNextGroupWnd・GetPrevGroupWnd：グループ番号の順に並べて、
    /// 自分の後ろ（前）で別のグループのもの。端まで行ったら反対の端から）
    func neighborGroupTop(of id: ObjectIdentifier, forward: Bool) -> ObjectIdentifier? {
        // グループ番号順、グループの中は最近手前に来た順（GetOpenedWindowArr(bSort=FALSE, bGSort=TRUE)）
        let list = entries.enumerated().sorted { a, b in
            a.element.group != b.element.group ? a.element.group < b.element.group : a.offset < b.offset
        }.map(\.element)
        guard let i = list.firstIndex(where: { $0.id == id }) else { return nil }
        let mine = list[i].group
        let order: [Int] = forward ? Array(i + 1 ..< list.count) + Array(0 ..< i)
                                   : Array((0 ..< i).reversed()) + Array((i + 1 ..< list.count).reversed())
        guard let j = order.first(where: { list[$0].group != mine }) else { return nil }
        return top(ofGroup: list[j].group)
    }

    /// タブを右（delta = 1）・左（-1）へ（原版 CTabWnd::MoveRight・MoveLeft → CAppNodeManager::ReorderTab：隣と並びの番号を入れ替える）。
    /// 端なら何もしないで false
    @discardableResult
    mutating func moveTab(_ id: ObjectIdentifier, by delta: Int) -> Bool {
        let tabs = tabs(inGroupOf: id)
        guard let index = tabs.firstIndex(of: id), tabs.indices.contains(index + delta),
              let a = entries.firstIndex(where: { $0.id == id }),
              let b = entries.firstIndex(where: { $0.id == tabs[index + delta] }) else { return false }
        let order = entries[a].order
        entries[a].order = entries[b].order
        entries[b].order = order
        return true
    }

    /// 第 7 次全面重测（S39）：タブを target の位置へ（原版 CAppNodeManager::ReorderTab：間のタブを 1 つずつずらす）。
    /// 動かさなかったら false
    @discardableResult
    mutating func reorder(_ id: ObjectIdentifier, to target: ObjectIdentifier) -> Bool {
        let tabs = tabs(inGroupOf: id)
        guard let from = tabs.firstIndex(of: id), let to = tabs.firstIndex(of: target), from != to else { return false }
        for _ in 0..<abs(to - from) { moveTab(id, by: from < to ? 1 : -1) }
        return true
    }

    /// 新規グループ（原版 CAppNodeManager::SeparateGroup の hwndDst = NULL）：新しいグループの番号を返す。タブは並びの最後
    @discardableResult
    mutating func separate(_ id: ObjectIdentifier) -> Int? {
        guard let a = entries.firstIndex(where: { $0.id == id }) else { return nil }
        groupSequence += 1
        orderSequence += 1
        entries[a].group = groupSequence
        entries[a].order = orderSequence
        return groupSequence
    }

    /// 別のグループへ（原版 SeparateGroup の hwndDst あり）：target のグループのタブの最後に
    mutating func join(_ id: ObjectIdentifier, toGroupOf target: ObjectIdentifier) {
        guard let a = entries.firstIndex(where: { $0.id == id }), let group = group(of: target) else { return }
        orderSequence += 1
        entries[a].group = group
        entries[a].order = orderSequence
    }

    /// 全部を一つのグループに（原版 CAppNodeManager::ResetGroupId）
    mutating func resetGroups() {
        groupSequence += 1
        for i in entries.indices { entries[i].group = groupSequence }
    }

    /// 閉じた後に見せる窓口（原版 CAppNodeManager::GetNextTab：同じグループで、最近手前に来た順に自分の次。
    /// 自分が最後なら最初のもの。つまり普通は一つ前に見ていたタブ）
    func nextAfterClosing(_ id: ObjectIdentifier) -> ObjectIdentifier? {
        guard let group = group(of: id) else { return nil }
        let list = recent(inGroup: group)
        guard let i = list.firstIndex(of: id) else { return nil }
        if i + 1 < list.count { return list[i + 1] }
        return list.first { $0 != id }
    }

    enum CloseRange { case others, left, right }

    /// このタブ以外・左・右（原版 Command_TAB_CLOSEOTHER・CLOSELEFT・CLOSERIGHT：同じグループのタブの並び）
    func tabsToClose(_ range: CloseRange, from id: ObjectIdentifier) -> [ObjectIdentifier] {
        let tabs = tabs(inGroupOf: id)
        guard let i = tabs.firstIndex(of: id) else { return [] }
        switch range {
        case .others: return tabs.filter { $0 != id }
        case .left: return Array(tabs[..<i])
        case .right: return Array(tabs[(i + 1)...])
        }
    }
}

/// タブのまとめ表示（原版 CTabWnd：まとめるときは各グループで 1 つだけ見せる。ShowHideWindow）。
/// まとめるグループごとに位置・大きさを覚え、そのグループの窓口は同じ位置・大きさにする
enum TabGroup {
    static var model = TabGroupModel()
    /// グループの位置・大きさ
    static var frames: [Int: NSRect] = [:]
    static var lastGrouping: Bool?

    /// まとめて表示する（原版 m_bDispTabWnd && !m_bDispTabWndMultiWin）
    static var isGrouping: Bool {
        WindowBarSettings.showsTabBar && TabBarView.Settings.current.group
    }

    /// 開いている窓口と合わせる（閉じたものを除き、まだないものを最後に足す）
    static func sync() {
        if lastGrouping == nil { lastGrouping = isGrouping }	// 最初の設定の変更でも、変わったかどうかがわかるように（settingsChanged）
        let all = EditorWindowController.allControllers
        model.retain(Set(all.map { ObjectIdentifier($0) }))
        // 窓口ごとに model を端から探すと窓口の数の二乗になる（この関数はタブを並べ直すたびに何度も呼ばれる）
        var known = Set(model.entries.map(\.id))
        for controller in all where known.insert(ObjectIdentifier(controller)).inserted {
            model.add(ObjectIdentifier(controller), atFront: false)
        }
    }

    static func controller(_ id: ObjectIdentifier) -> EditorWindowController? {
        EditorWindowController.allControllers.first { ObjectIdentifier($0) == id }
    }

    static func controllers(_ ids: [ObjectIdentifier]) -> [EditorWindowController] {
        // 一つの id ごとに全部の窓口を探さない（タブが 200 個なら 1 回で 4 万回比べることになる）
        let byID = Dictionary(EditorWindowController.allControllers.map { (ObjectIdentifier($0), $0) }, uniquingKeysWith: { first, _ in first })
        return ids.compactMap { byID[$0] }
    }

    static func group(of controller: EditorWindowController) -> Int? {
        sync()
        return model.group(of: ObjectIdentifier(controller))
    }

    static func tab(_ controller: EditorWindowController) -> TabBarView.Tab {
        let path = controller.editorDocument.path
        return TabBarView.Tab(id: ObjectIdentifier(controller), title: controller.tabTitle,
                              toolTip: path.isEmpty ? controller.tabTitle : path, path: path,
                              useDocumentIcon: controller.textView.settings.useDocumentIcon)
    }

    /// この窓口のタブバーのタブ（原版 CTabWnd::Refresh：自グループのウィンドウ、タブの並び）
    static func tabs(for controller: EditorWindowController) -> [TabBarView.Tab] {
        sync()
        let ids = model.tabs(inGroupOf: ObjectIdentifier(controller))
        return controllers(ids.isEmpty ? [ObjectIdentifier(controller)] : ids).map(tab)
    }

    /// 他のグループのタブ（タブ一覧のメニューの下の段。原版 TabListMenu の bOtherGroup）
    static func otherGroupTabs(for controller: EditorWindowController) -> [TabBarView.Tab] {
        sync()
        guard let mine = model.group(of: ObjectIdentifier(controller)) else { return [] }
        return controllers(model.allByTabOrder.filter { model.group(of: $0) != mine }).map(tab)
    }

    /// 全部のタブを並べ直す。見えない窓口（まとめて隠れているタブ等）は印だけ付け、見せる直前に新しくする
    /// （EditorWindowController.updateBarsIfNeeded）：隠れている窓口もその場で並べ直すと、タブの数の二乗の時間がかかる
    static func refreshAll() {
        for controller in EditorWindowController.allControllers {
            if controller.barRefreshKind == .hidden { controller.barsNeedUpdate = true } else { controller.updateWindowBars() }
        }
    }

    private static var refreshAllScheduled = false
    /// まとめて閉じて（開いて）いる間に残りのタブを並べ直す間隔（秒）
    static let refreshIntervalWhileClosing: TimeInterval = 0.1

    /// 窓口が閉じた後・隠れたままのタブを足した後：今の処理が終わったら全部のタブを並べ直す。続けて呼ばれた分は 1 回にまとめる。
    /// いくつもまとめて閉じている間（SequentialCloser）は 0.1 秒に 1 回だけ：一つ閉じるたびに並べ直していたので、
    /// 200 個のうち 100 個を閉じるのに 1 分以上かかっていた。閉じ終わったら requestClose がすぐ並べ直す。
    /// 間に合っていないタブを押しても、タブは窓口の id で選ぶので、別の窓口には行かない（もう閉じた窓口のタブなら何も起きない）
    static func refreshAllSoon() {
        guard !refreshAllScheduled else { return }
        refreshAllScheduled = true
        let isOpening = SequentialOpener.isRunning
        let refresh = {
            refreshAllScheduled = false
            // まとめないで開いている間は、どの窓口も見えている：使っている窓口だけすぐ、ほかは後で少しずつ
            if isOpening { EditorWindowController.allControllers.forEach { $0.windowBarsMayHaveChanged() } } else { refreshAll() }
        }
        if SequentialCloser.isRunning || SequentialOpener.isRunning {
            DispatchQueue.main.asyncAfter(deadline: .now() + refreshIntervalWhileClosing, execute: refresh)
        } else {
            DispatchQueue.main.async(execute: refresh)
        }
    }

    /// 覚えているグループの位置（フルスクリーンの間に、そのディスプレイを外していることがある）
    private static func rememberedFrame(_ group: Int) -> NSRect? { frames[group].map { WindowArrange.onScreen($0) } }

    /// グループの位置・大きさ。まだ覚えていなければ（タブバーの表示・グループ化を切り替えた後、macOS が窓口を復元した後など）、見えているタブのもとの大きさ。
    /// フルスクリーンの大きさは返さない：使うと、ほかのタブが画面いっぱいのふつうの窓口になって、もとの大きさがわからなくなる
    static func frame(ofGroup group: Int) -> NSRect? {
        if let frame = rememberedFrame(group) { return frame }
        let windows = controllers(model.recent(inGroup: group)).compactMap { $0.window as? EditorWindow }
        return (windows.filter(\.isVisible) + windows).lazy.compactMap(\.normalFrame).first.map { WindowArrange.onScreen($0) }
    }

    /// グループの位置をまだ覚えていなければ、この窓口の位置にする
    static func rememberFrame(of controller: EditorWindowController) {
        guard isGrouping, let group = group(of: controller), frames[group] == nil else { return }
        frames[group] = (controller.window as? EditorWindow)?.normalFrame
    }

    /// タブを押した：その窓口へ（まとめるときはそのグループの位置で見せる）
    static func activate(_ id: ObjectIdentifier) {
        guard let controller = controller(id), let window = controller.window else { return }
        lastShown = window
        if isGrouping, let group = group(of: controller) {
            let frame = frame(ofGroup: group)
            if !cover(controller, in: group), !window.isFullScreen, let frame { window.setFrame(frame, display: false) }
            controller.updateBarsIfNeeded()	// 隠れている間に変わったタブ（ずらせる量はタブの並びの幅で決まるので、位置を写す前に）
            // 今見えている窓口のタブバーと同じ位置に
            if let front = NSApp.orderedWindows.lazy.compactMap({ $0.windowController as? EditorWindowController })
                .first(where: { self.group(of: $0) == group }), let bar = front.tabBarView {
                controller.tabBarView?.adoptScroll(from: bar)
            }
        }
        window.makeKeyAndOrderFront(nil)
    }

    /// 次のウィンドウ（offset 1）・前のウィンドウ（−1）。第 8 次全面测试（B13）：開いた順ではなく原版と同じ順番：
    /// 分割しているときは先に次の（前の）ペインへ（CSplitterWnd::GetNextPane・GetPrevPane）。その先は同じグループの中を
    /// タブの順に回り（CControlTray::ActivePrevWindow・ActiveNextWindow）、移った先は最初の（最後の）ペイン（MYWM_SETACTIVEPANE）
    static func activateNeighborWindow(of controller: EditorWindowController, offset: Int) {
        let panes = controller.splitState.visiblePanes
        if let index = panes.firstIndex(of: controller.activePaneIndex), panes.indices.contains(index + offset) {
            return controller.setActivePane(panes[index + offset], focus: true)
        }
        sync()
        let id = ObjectIdentifier(controller), tabs = model.tabs(inGroupOf: id)
        guard let index = tabs.firstIndex(of: id), let next = self.controller(tabs[(index + offset + tabs.count) % tabs.count]) else { return }
        if next !== controller { activate(ObjectIdentifier(next)) }
        let target = next.splitState.visiblePanes
        if target.count > 1, let pane = offset > 0 ? target.first : target.last { next.setActivePane(pane, focus: true) }
    }

    /// 第 62 步：タブの右クリック：その窓口を手前にして、その窓口でタブメニュー（カスタムメニュー24）を出す（原版 ExecTabCommand）
    static func showTabMenu(_ id: ObjectIdentifier) {
        guard let controller = controller(id) else { return }
        activate(id)
        CommandTable.perform(CustomMenus.code(ofIndex: CustomMenus.tabMenuIndex), from: controller.textView)
    }

    /// タブの閉じるボタン：その窓口を閉じる（保存の確認は普通に閉じるときと同じ）
    static func close(_ id: ObjectIdentifier) {
        controller(id)?.window?.performClose(nil)
    }

    /// 新しい窓口を見せる：いちばん手前に（原版 AddEditWndList）。Finder から一度にいくつも開くと、App が後ろにいる間は
    /// 最後の窓口しか windowBecameKey が来ないので、ここで並べておく（閉じると、一つ前に開いたファイルに戻る）
    static func windowCreated(_ controller: EditorWindowController) {
        sync()
        model.activate(ObjectIdentifier(controller))
    }

    /// 窓口を初めて見せた後。何個かのファイルを一度に開くと、AppKit が入力先にするのは最後のファイルだけで、ほかの窓口はその後から出ることがある
    /// （windowBecameKey は来ない）：まとめているのに 2 つ以上見えたままにしない
    static func windowShown(_ controller: EditorWindowController) {
        guard isGrouping, controller.window?.isVisible == true, let group = model.group(of: ObjectIdentifier(controller)) else { return }
        let members = controllers(model.recent(inGroup: group))
        let front = members.first { $0.window?.isKeyWindow == true } ?? controller
        for other in members where other !== front { hide(other) }
        HiddenTabs.changed()
    }

    /// まとめて隠れているタブのファイル（タブの順）。macOS の窓口の復元は見えている窓口しか覚えないので、App の状態として一緒に残す（HiddenTabs）
    static var hiddenFilePaths: [String] { isGrouping ? hiddenFiles(controllers(model.allByTabOrder)) : [] }

    /// 見ているタブより左にある、隠れているファイルの数（戻したあとで同じ順に並べる）
    static var hiddenFilesBeforeFront: Int {
        let front = restoredFront
        return hiddenFiles(controllers(model.allByTabOrder).prefix { $0 !== front }).count
    }

    /// 見ているタブ：macOS が戻す窓口のうち、いちばん最近のもの
    static var restoredFront: EditorWindowController? { controllers(model.entries.map(\.id)).first(where: isRestored) }

    private static func hiddenFiles(_ controllers: some Sequence<EditorWindowController>) -> [String] {
        controllers.filter { !isRestored($0) }.compactMap { ($0.document as? NSDocument)?.fileURL?.path }
    }

    /// macOS が戻す窓口か：見えているか、Dock にしまってある。⌘H で App を隠している間はどの窓口も見えない（isVisible が偽）ので、グループの先頭
    private static func isRestored(_ controller: EditorWindowController) -> Bool {
        guard let window = controller.window else { return false }
        if window.isVisible || window.isMiniaturized { return true }
        let id = ObjectIdentifier(controller)
        return isAppHidden() && model.group(of: id).flatMap(model.top) == id
    }
    /// 単体テストで差し替える
    static var isAppHidden: () -> Bool = { NSApp.isHidden }

    /// 隠れたままのタブ：窓口を作るだけで出さない（出すのは、そのタブを選んだとき）。窓口の復元で開き直したもの（HiddenTabs）と、
    /// 一度に開いたファイル（SequentialOpener）。front のグループの next のすぐ左か、最後に
    static func makeHiddenTab(_ document: SakuraDocument, besides front: EditorWindowController?, leftOf next: EditorWindowController?) {
        guard document.windowControllers.isEmpty else { return }	// その間に、ユーザーが開いた
        // 外から開いている途中のファイルのための印（新しいグループで開く）は、使わないで残す
        let newGroup = model.newGroupForNextWindow
        model.newGroupForNextWindow = false
        document.makeWindowController(hidden: true)
        sync()
        model.newGroupForNextWindow = newGroup
        guard let tab = document.editorWindowController else { return }
        document.restoredByMacOS()
        guard let front else { return }
        model.join(ObjectIdentifier(tab), toGroupOf: ObjectIdentifier(front))
        if let next { model.reorder(ObjectIdentifier(tab), to: ObjectIdentifier(next)) }
        tab.inheritTopMost()
        // 位置・大きさも同じに：一度も選ばないうちにタブをまとめなくすると、そのまま出る
        if let group = model.group(of: ObjectIdentifier(front)), let frame = frame(ofGroup: group) { tab.window?.setFrame(frame, display: false) }
    }

    /// いちばん後に、この App が自分で手前に出した編集の窓口（activate・bringToUser・開いたファイル）。macOS が出したものは入れない
    static weak var lastShown: NSWindow?
    /// 見えている窓口を閉じた時刻（まだなければ nil。DispatchTime の 0 は「今」の意味なので、印には使えない）
    private static var closedAt: DispatchTime?

    /// 窓口が手前に来た：いちばん手前に。まとめるときは同じグループのほかを隠す（原版 ShowHideWindow）
    static func windowBecameKey(_ controller: EditorWindowController) {
        sync()
        // 1.0.2（卡死测试）：フルスクリーンの窓口を閉じると、macOS が少し後で、自分で次の窓口をキーにする。その間に別のタブに「変更を保存しますか？」を
        // 出していたら、それを隠さないで、もう一度見せる（ユーザーがタブを選んだ・ファイルを開いたときは lastShown が替わるので、ここへは来ない）
        if isGrouping, let closedAt, .now() < closedAt + 3, let asking = lastShown, asking !== controller.window, SakuraDocument.isAskingToClose(asking),
           let other = asking.windowController as? EditorWindowController, model.group(of: ObjectIdentifier(other)) == model.group(of: ObjectIdentifier(controller)) {
            DispatchQueue.main.async {
                guard lastShown === asking, SakuraDocument.isAskingToClose(asking) else {	// その間に答え終わった・ユーザーがほかのタブを選んだ
                    if controller.window?.isKeyWindow == true { windowBecameKey(controller) }
                    return
                }
                asking.bringToUser()
                hide(controller)	// キーになるのは確認（シート）なので、windowBecameKey は来ない。残すと、キャンセルした後も後ろに見えたまま
            }
            return
        }
        model.activate(ObjectIdentifier(controller))
        focusSheetShownAgain(controller)
        guard isGrouping, let window = controller.window, let group = model.group(of: ObjectIdentifier(controller)) else { return }
        if cover(controller, in: group) || window.isFullScreen {
            // フルスクリーンの大きさは、ほかのタブに写さない
        } else if let frame = rememberedFrame(group), window.frame != frame {
            window.setFrame(frame, display: true)
        } else {
            frames[group] = window.frame
        }
        for other in controllers(model.recent(inGroup: group)) where other !== controller {
            hide(other)
        }
        HiddenTabs.changed()
    }

    /// 同じグループのフルスクリーンのタブを見ている間は、ほかのタブもその操作スペースへ移して、上にぴったり重ねる
    /// （macOS のフルスクリーンは窓口一つのもの。移さないと、タブを替えるたびにデスクトップへ戻る）。グループの位置としては覚えない
    private static func cover(_ controller: EditorWindowController, in group: Int) -> Bool {
        guard let window = controller.window as? EditorWindow, !window.isFullScreen else { return false }
        // ほかの App から戻った直後は、まだ前の操作スペースにいる（どちらも isOnActiveSpace が偽）：重ねていたものはそのまま
        let full = controllers(model.recent(inGroup: group)).compactMap(\.window).first {
            $0 !== window && $0 !== closing && $0.isFullScreen && ($0.isOnActiveSpace || (window.coversFullScreen && !window.isOnActiveSpace))
        }
        guard let full else { uncover(controller); return false }	// 重ねていたフルスクリーンのタブがもうない
        window.coversFullScreen = true
        window.windowUnderneath = full
        if full.isOnActiveSpace && !window.isOnActiveSpace { window.moveToActiveSpaceWhenShown() }
        if window.frame != full.frame { window.setFrame(full.frame, display: true) }
        return true
    }

    /// 重ねるのをやめて、もとの大きさへ。残すと、まとめるのをやめた後も画面いっぱいのまま出て、最大化・並べて表示なども効かない
    static func uncover(_ controller: EditorWindowController) {
        guard let window = controller.window as? EditorWindow, window.coversFullScreen else { return }
        let frame = frameUnderCover(of: window)
        window.coversFullScreen = false
        if let frame { window.setFrame(frame, display: window.isVisible) }
    }

    /// 重ねている窓口の、もとの大きさ・位置（グループの位置。まだ覚えていなければ、重ねる前のその窓口のもの）
    static func frameUnderCover(of window: EditorWindow) -> NSRect? {
        let group = (window.windowController as? EditorWindowController).flatMap { model.group(of: ObjectIdentifier($0)) }
        return group.flatMap(rememberedFrame) ?? window.normalFrame.map { WindowArrange.onScreen($0) }
    }

    /// グループからフルスクリーンのタブがなくなった（やめた・閉じた・ほかのグループへ移った）：上に重ねたことのあるタブをもとの大きさへ。
    /// 見えているタブは、下に別のフルスクリーンのタブがまだあればそのまま
    private static func uncoverTabs(inGroup group: Int, shownToo: Bool) {
        for tab in controllers(model.recent(inGroup: group)) {
            guard let window = tab.window as? EditorWindow, window.coversFullScreen, !window.isMiniaturized else { continue }
            if !window.isVisible { uncover(tab) } else if shownToo { _ = cover(tab, in: group) }
        }
    }

    /// フルスクリーンをやめた（NSWindow.didExitFullScreenNotification）
    static func fullScreenEnded(_ controller: EditorWindowController) {
        sync()
        uncover(controller)		// 重ねていて、macOS がフルスクリーンにした窓口
        guard let group = model.group(of: ObjectIdentifier(controller)) else { return }
        uncoverTabs(inGroup: group, shownToo: true)
        // 重ねたタブを見ている間に終わった（Mission Control の画面の縮小図からやめたとき）：まとめているので、見ているタブだけにする
        if isGrouping, controllers(model.recent(inGroup: group)).contains(where: { $0 !== controller && $0.window?.isKeyWindow == true }) { hide(controller) }
    }

    /// ⌃⌘F：重ねているタブを見ているとき。下のフルスクリーンをやめて、見ていたタブを元の大きさで出す
    static func leaveFullScreen(showing window: EditorWindow) -> Bool {
        guard let shown = window.windowController as? EditorWindowController, let group = group(of: shown),
              let full = controllers(model.recent(inGroup: group)).compactMap(\.window).first(where: { $0.isFullScreen && $0.isOnActiveSpace }) else { return false }
        let center = NotificationCenter.default
        var observer: NSObjectProtocol?
        observer = center.addObserver(forName: NSWindow.didExitFullScreenNotification, object: full, queue: .main) { [weak shown] _ in
            if let observer { center.removeObserver(observer) }
            observer = nil
            if let shown { activate(ObjectIdentifier(shown)) }
        }
        full.makeKeyAndOrderFront(nil)	// 重ねていたタブは隠れる（windowBecameKey）
        full.toggleFullScreen(nil)
        return true
    }

    private static func hide(_ controller: EditorWindowController) {
        // フルスクリーンのタブは自分の操作スペースにいるので隠さない。隠すと、だれもいない黒いスペースが残る
        guard let window = controller.window, window.isVisible, !window.isFullScreen else { return }
        // 1.0.2（卡死测试）：保存・開くのパネルを出したままほかのタブに移った：パネルをキャンセルしてから隠す。
        // 隠すと AppKit がパネルを窓口から外してしまい、戻ってきても出てこない。答えようがないので、その文書は保存も
        // 閉じることもできず、App も終了できなかった（もう一度シートとして付けても、答えは待っている所に届かない）
        if let panel = window.attachedSheet as? NSSavePanel { panel.cancel(nil) }
        controller.sheetBeforeHiding = window.attachedSheet
        window.orderOut(nil)
        HiddenTabImages.tabWasHidden()	// 1.0.2：手が空いたら隠れた窓口の絵を手放す
    }

    /// 1.0.2（卡死测试）：確認（「変更を保存しますか？」など）を出したまま隠れていた窓口がまた見えた：確認は AppKit が出し直すが、
    /// キーボードの入力先は窓口のまま（Esc・Return が効かない）。確認へ移す。
    /// 隠す前に出ていたものを一度だけ（今 attachedSheet があるかでは決めない：答え終わって閉じていく途中の確認も、まだ付いている）
    private static func focusSheetShownAgain(_ controller: EditorWindowController) {
        guard let sheet = controller.sheetBeforeHiding else { return }
        controller.sheetBeforeHiding = nil
        DispatchQueue.main.async { [weak controller] in
            guard let window = controller?.window, sheet.sheetParent === window else { return }
            sheet.makeKeyAndOrderFront(nil)
        }
    }

    /// 見えている窓口が動いた・大きさが変わった：そのグループの位置
    static func windowMoved(_ controller: EditorWindowController) {
        guard isGrouping, let window = controller.window, window.isVisible,
              let group = model.group(of: ObjectIdentifier(controller)) else { return }
        if window.isFullScreen {
            // ディスプレイの解像度を変えた・外した：上に重ねているタブも合わせる（重ねている窓口は macOS が動かさない。EditorWindow.keepsFrame）
            for case let above as EditorWindow in controllers(model.recent(inGroup: group)).compactMap(\.window)
            where above.isVisible && above.coversFullScreen && above.windowUnderneath === window && above.frame != window.frame {
                above.setFrame(window.frame, display: true)
            }
        } else if !window.fillsScreen {
            frames[group] = window.frame
        }
    }

    /// 窓口を閉じる：まとめているときは同じグループの一つ前に見ていたタブの窓口を見せる（原版 GetNextTab）
    static func windowWillClose(_ controller: EditorWindowController) {
        if controller.window?.isMiniaturized == true { LastWindowCheck.miniaturizedWindowClosed() }
        sync()
        let id = ObjectIdentifier(controller)
        closing = controller.window
        defer { closing = nil }
        var next = model.nextAfterClosing(id)
        var wasShown = controller.window?.isVisible == true || controller.window?.isKeyWindow == true || controller.window?.isMiniaturized == true
        let closingGroup = model.group(of: id), normal = closingGroup.flatMap { frame(ofGroup: $0) }	// 位置は一覧から除く前に
        // 同じグループの別のタブを見ながら閉じた（しまってあるタブ・上に重ねたタブの下のフルスクリーンのタブを、タブバーや一覧から）：そのまま見せておく。
        // フルスクリーンのタブはいつも見えている（隠さない）ので、その操作スペースにいて、閉じるタブが上に重なっていないときだけ
        let onTop = controller.window.map { $0.isVisible && $0.isOnActiveSpace } == true
        if let closingGroup, controller.window?.isKeyWindow != true, let watched = controllers(model.recent(inGroup: closingGroup)).first(where: { other in
            other !== controller && other.window.map { $0.isKeyWindow || ($0.isVisible && (!$0.isFullScreen || ($0.isOnActiveSpace && !onTop))) } == true
        }) {
            next = ObjectIdentifier(watched)
            wasShown = controller.window?.isFullScreen == true	// 下のフルスクリーンがなくなると操作スペースも変わる：見ているタブを出し直す
        }
        // 見えているタブは、macOS がフルスクリーンにするのでそのまま
        if controller.window?.isFullScreen == true, let closingGroup { uncoverTabs(inGroup: closingGroup, shownToo: false) }
        model.remove(id)
        // 第 72 步（差異表 28）：まとめて表示で、グループの最後のタブを閉じたら(無題)を残す
        // （共通設定『タブバー』の「最後のファイルを閉じたとき(無題)文書を残す」。原版 CEditWnd::OnClose。全終了のときは残さない）
        if isGrouping, next == nil, let closingGroup, controller.closingByCommand, !suppressRetainEmpty, Ini.common.bool("bTab_RetainEmptyWin") {
            model.forcedGroupForNextWindow = closingGroup
            let document = SakuraDocument()
            NSDocumentController.shared.addDocument(document)
            document.makeWindowControllers()
            if let frame = controller.window?.fillsScreen == true ? normal : controller.window?.frame {
                document.editorWindowController?.window?.setFrame(frame, display: false)
            }
            document.showWindows()
            sync()
            model.forcedGroupForNextWindow = nil
        }
        if isGrouping, wasShown, let next {
            // 次の窓口はすぐ見せる（見えている窓口が一つもなくなると、AppKit が最後の窓口を閉じたとみなして App を終えることがある）。
            // 手前に出す（キー）のは閉じ終わってから
            if let nextController = TabGroup.controller(next), let window = nextController.window, !window.isVisible {
                if !window.isFullScreen, let group = TabGroup.group(of: nextController), !cover(nextController, in: group), let frame = rememberedFrame(group) ?? normal {
                    window.setFrame(frame, display: false)
                }
                window.orderFront(nil)
            }
            // 1.0.2（卡死测试）：⌘Q・「編集の全終了」では、AppKit が同じ処理の中で続けて次の文書を閉じにいき、変更があれば「変更を保存しますか？」を出す。
            // 下の activate はその後になるので、次のタブを手前に出すと、確認が窓口ごと隠れて、何も起きない（終了できない）ように見えた
            let time = DispatchTime.now()
            closedAt = time
            if controller.window?.isFullScreen == true { activateAfterSpaceChange(next, unlessAskingSince: time) }
            DispatchQueue.main.async { if !SakuraDocument.isAskingToClose(since: time) { activate(next) } }
        }
        HiddenTabs.changed()
        refreshAllSoon()
    }

    /// フルスクリーンの窓口を閉じると、macOS は自分でほかの操作スペースへ移る。次のタブが別のフルスクリーンにいると
    /// （フルスクリーンの中で ⌘N・⌘N・⌘W とすると、macOS がタブごとに別の操作スペースを作る）、移る途中で手前に出しても効かず、
    /// デスクトップだけが見えたままになる。移り終わってから、見えていなければもう一度手前に出す
    private static func activateAfterSpaceChange(_ id: ObjectIdentifier, unlessAskingSince time: DispatchTime) {
        let center = NSWorkspace.shared.notificationCenter
        var observer: NSObjectProtocol?
        let stop = {
            if let observer { center.removeObserver(observer) }
            observer = nil
        }
        observer = center.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { _ in
            stop()
            guard NSApp.isActive, !SakuraDocument.isAskingToClose(since: time), let controller = controller(id), let window = controller.window else { return }
            if !window.isOnActiveSpace { activate(id) } else if let group = group(of: controller) { _ = cover(controller, in: group) }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3, execute: stop)	// 移らなかった
    }

    /// 閉じている途中の窓口（まだ一覧にある）：ほかのタブを上に重ねない
    private static weak var closing: NSWindow?

    /// 全終了の途中（最後のタブを閉じても(無題)を残さない）
    static var suppressRetainEmpty = false

    /// 設定が変わった：まとめるようになったらグループごとに一つだけ見せる、まとめなくなったら全部見せる
    static func settingsChanged() {
        sync()
        // まとめる・まとめないが変わったらグループは一つに（原版 CPropertyManager：bGroup が変わったら ResetGroupId）
        if lastGrouping != isGrouping {
            if lastGrouping != nil { resetGroups() }
            lastGrouping = isGrouping
        }
        let all = EditorWindowController.allControllers
        if isGrouping {
            let key = all.first { $0.window?.isKeyWindow == true }
            for group in model.groupsByRecent {
                let members = controllers(model.recent(inGroup: group))
                let shown = members.first { $0 === key } ?? members.first { $0.window?.isVisible == true } ?? members.first
                if let shown { showOnly(shown, in: group) }
            }
            key?.window?.makeKeyAndOrderFront(nil)
        } else {
            all.forEach(uncover)
            frames = [:]
            // 使っている窓口は手前のまま、隠れていたタブはその後ろに（最近見た順）。前に出すと、打った字が見えない窓口に入る。
            // 基準は最近使った窓口。いちばん手前の窓口だと、ほかのグループの「常に手前に表示」の窓口のことがあり、その後ろのどこに入るかは macOS 次第
            let windows = controllers(model.allByRecent).compactMap(\.window)
            let hidden = windows.filter { !$0.isVisible && !$0.isMiniaturized }, front = windows.first(where: \.isVisible)
            // 動き（拡大・フェード）は付けない（B33 と同じ）
            EditorWindow.isShowingHiddenTabs = true
            defer { EditorWindow.isShowingHiddenTabs = false }
            for window in hidden.reversed() {
                // 隠れている間に画面の様子が変わった窓口（フルスクリーンの出入りなど）を、macOS は見せるときに、前に見えていた大きさ・位置に戻す：
                // フルスクリーンのタブに重ねて見たタブは、画面いっぱいのふつうの窓口になっていた。大きさを決め直すと、そのまま出る
                window.setFrame(window.frame, display: false)
                window.stayOutOfFullScreenWhenShown()
                if let front { window.order(.below, relativeTo: front.windowNumber) } else { window.orderFront(nil) }
            }
            HiddenTabs.changed()
        }
    }

    /// グループで一つだけ見せる（手前には出さない）
    private static func showOnly(_ controller: EditorWindowController, in group: Int) {
        guard let window = controller.window else { return }
        if !cover(controller, in: group), !window.isFullScreen {
            if let frame = frames[group], window.frame != frame { window.setFrame(frame, display: false) }
            frames[group] = window.frame
        }
        if !window.isVisible && !window.isMiniaturized { window.orderFront(nil) }
        for other in controllers(model.recent(inGroup: group)) where other !== controller {
            hide(other)
        }
        HiddenTabs.changed()
    }

    /// グループ化を切り替えた・タブバーの表示を変えた（原版 ResetGroupId）：全部を一つのグループに
    static func resetGroups() {
        sync()
        EditorWindowController.allControllers.forEach(uncover)	// 位置を忘れる前に
        model.resetGroups()
        frames = [:]
    }

    // MARK: - 新規グループ・次のグループに移動・前のグループに移動（原版 CTabWnd::Separate・JoinNext・JoinPrev → SeparateGroup）

    /// 新規グループの位置（原版 CTabWnd::Separate：タイトルバーの高さだけ右下へずらし、作業領域からはみ出たら戻す。
    /// 最大化しているときは同じ位置）。座標は画面（左下が原点）
    static func separatedFrame(_ frame: NSRect, titleBar: CGFloat, work: NSRect, maximized: Bool) -> NSRect {
        if maximized { return frame }
        var r = frame.offsetBy(dx: titleBar, dy: -titleBar)
        if r.minY < work.minY { r.origin.y = min(work.minY, work.maxY - r.height) }		// 下へはみ出た（原版 rc.bottom > rcWork.bottom）
        if r.maxX > work.maxX { r.origin.x = max(work.minX, work.maxX - r.width) }
        if r.maxY > work.maxY { r.origin.y = work.maxY - r.height }						// 上（原版 rc.top < rcWork.top）
        if r.minX < work.minX { r.origin.x = work.minX }
        return r
    }

    /// タブを外に落としたときの位置（原版 CTabWnd::SeparateGroup）：ドラッグした分だけ動かし、落とした画面の上から出たら戻す。
    /// 最大化しているときは、落とした画面で最大化。Mac 版はタイトルバーが下（Dock の後ろ）に隠れないようにもする
    static func droppedFrame(_ frame: NSRect, start: NSPoint, end: NSPoint, titleBar: CGFloat, work: NSRect, maximized: Bool) -> NSRect {
        if maximized { return work }
        var r = frame.offsetBy(dx: end.x - start.x, dy: end.y - start.y)
        if r.maxY < work.minY + titleBar { r.origin.y = work.minY + titleBar - r.height }
        if r.maxY > work.maxY { r.origin.y = work.maxY - r.height }
        return r
    }

    /// グループの見えている窓口（なければいちばん最近の窓口）
    private static func front(inGroup group: Int) -> EditorWindowController? {
        let members = controllers(model.recent(inGroup: group))
        return members.first { $0.window?.isVisible == true } ?? members.first
    }

    /// 新規グループ：この窓口だけ新しいグループにして、少しずらした位置に出す。元のグループは一つ前に見ていたタブを後ろに見せる。
    /// drag：タブをドラッグして外に落としたときの、手前の窓口と、押した位置・離した位置（第 7 次全面重测 S39）
    static func separate(_ controller: EditorWindowController, drag: (front: EditorWindowController, start: NSPoint, end: NSPoint)? = nil) {
        guard isGrouping, let window = controller.window else { return }
        sync()
        let id = ObjectIdentifier(controller)
        guard let oldGroup = model.group(of: id) else { return }
        let rest = model.recent(inGroup: oldGroup).filter { $0 != id }
        uncover(controller)
        let oldFrame = frame(ofGroup: oldGroup) ?? window.frame
        let height = window.frame.height - window.contentLayoutRect.height, titleBar = height > 0 ? height : 28
        let front = drag?.front ?? controller
        let newFrame: NSRect
        if let drag {
            let maximized = front.isMaximized, work = WindowArrange.workArea(at: drag.end)
            newFrame = droppedFrame(oldFrame, start: drag.start, end: drag.end, titleBar: titleBar, work: work, maximized: maximized)
            // 元に戻す大きさは、画面の中の同じ位置（原版 rcNormalPosition）
            if maximized, let normal = front.frameBeforeMaximize {
                controller.frameBeforeMaximize = separatedFrame(normal.offsetBy(dx: work.minX - oldFrame.minX, dy: work.maxY - oldFrame.maxY),
                                                                titleBar: 0, work: work, maximized: false)
            }
        } else {
            newFrame = separatedFrame(oldFrame, titleBar: titleBar, work: WindowArrange.workArea(for: window), maximized: controller.isMaximized)
        }
        guard let newGroup = model.separate(id) else { return }
        frames[newGroup] = newFrame
        if front === controller {
            showBehind(rest.first, in: oldGroup, frame: oldFrame, below: controller)
            if !window.isFullScreen { window.setFrame(newFrame, display: true) }
            window.makeKeyAndOrderFront(nil)
        } else {
            // 後ろのタブを外に落とした：元の窓口は手前のまま、そのすぐ後ろに出す（原版 bSrcIsTop が偽のとき）
            model.activate(ObjectIdentifier(front))
            if !window.isFullScreen { window.setFrame(newFrame, display: true) }
            window.order(.below, relativeTo: front.window?.windowNumber ?? 0)
        }
        if window.isFullScreen { uncoverTabs(inGroup: oldGroup, shownToo: true) }
        refreshAll()
    }

    /// 次のグループに移動（forward）・前のグループに移動：そのグループのタブの最後に入り、そのグループの位置で見せる
    static func join(_ controller: EditorWindowController, forward: Bool) {
        guard isGrouping else { return }
        sync()
        guard let target = model.neighborGroupTop(of: ObjectIdentifier(controller), forward: forward) else { return }
        join(controller, to: target)
    }

    /// 第 7 次全面重测（S39）：タブを並べ替える
    static func reorder(_ id: ObjectIdentifier, to target: ObjectIdentifier) -> Bool {
        sync()
        return model.reorder(id, to: target)
    }

    /// 画面のその位置にある窓口（単体テストで差し替える）
    static var windowAt: (NSPoint) -> NSWindow? = { point in
        NSApp.window(withWindowNumber: NSWindow.windowNumber(at: point, belowWindowWithWindowNumber: 0))
    }

    /// 第 7 次全面重测（S39）：タブを外に落とした（原版 CTabWnd::OnTabLButtonUp → SeparateGroup）。
    /// 別のグループの窓口の上ならそのグループへ、ほかの所なら新しいグループにする。同じ窓口の中なら何もしない
    static func drop(_ id: ObjectIdentifier, from owner: EditorWindowController, start: NSPoint, end: NSPoint) {
        guard isGrouping, let source = controller(id) else { return }
        let window = windowAt(end)
        if let window, window === owner.window || window.sheetParent === owner.window { return }
        if let target = window?.windowController as? EditorWindowController {
            join(source, to: ObjectIdentifier(target), from: owner)
        } else {
            separate(source, drag: (owner, start, end))
        }
    }

    /// タブをドラッグしている間のマウスの形（原版 OnTabMouseMove の DRAG_DRAG）。放したときにすること（drop）と同じ見分け方：
    /// 自分の窓口の中は禁止、ほかの編集の窓口の上は結合、それ以外は分離
    static func dragCursor(from owner: EditorWindowController, at point: NSPoint) -> NSCursor {
        let window = windowAt(point)
        guard isGrouping, window == nil || (window !== owner.window && window?.sheetParent !== owner.window) else { return .operationNotAllowed }
        let joins = window?.windowController is EditorWindowController
        return EditorTextView.originalCursor(joins ? "cursor_tab_join" : "cursor_tab_separate") ?? .arrow
    }

    /// target のグループへ。owner：タブをドラッグして落としたときの手前の窓口
    static func join(_ controller: EditorWindowController, to target: ObjectIdentifier, from owner: EditorWindowController? = nil) {
        guard isGrouping, let window = controller.window else { return }
        sync()
        let id = ObjectIdentifier(controller)
        guard let oldGroup = model.group(of: id), let newGroup = model.group(of: target), oldGroup != newGroup else { return }
        let rest = model.recent(inGroup: oldGroup).filter { $0 != id }
        uncover(controller)
        let oldFrame = frame(ofGroup: oldGroup) ?? window.frame, newFrame = frame(ofGroup: newGroup)
        let newFront = front(inGroup: newGroup)
        model.join(id, toGroupOf: target)
        if window.isFullScreen { uncoverTabs(inGroup: oldGroup, shownToo: true) }
        if rest.isEmpty { frames[oldGroup] = nil }
        if let level = newFront?.window?.level { window.level = level }	// 「常に手前に表示」は移動先と同じ（原版 WS_EX_TOPMOST）
        if let owner, owner !== controller {
            // 後ろのタブを別のグループに落とした：タブだけ移す（どちらの窓口も見えているタブはそのまま。原版 bSrcIsTop が偽のとき）
            if let newFront { model.activate(ObjectIdentifier(newFront)) }
            model.activate(ObjectIdentifier(owner))
            refreshAll()
            return
        }
        showBehind(rest.first, in: oldGroup, frame: oldFrame, below: controller)
        if !window.isFullScreen, let newFrame { window.setFrame(newFrame, display: true) }
        window.makeKeyAndOrderFront(nil)
        windowBecameKey(controller)	// そのグループのほかを隠す（もう手前の窓口なら didBecomeKey は来ない）
        refreshAll()
    }

    /// 元のグループの次の窓口を見せる（手前には出さない。原版 TWNT_WNDPL_ADJUST・SW_SHOWNA）
    private static func showBehind(_ id: ObjectIdentifier?, in group: Int, frame: NSRect, below front: EditorWindowController) {
        guard let id, let next = controller(id), let nextWindow = next.window, let window = front.window else { return }
        model.activate(id)
        model.activate(ObjectIdentifier(front))	// 今の窓口がいちばん手前のまま
        frames[group] = frame
        if !cover(next, in: group), !nextWindow.isFullScreen {
            nextWindow.setFrame(frame, display: false)
            nextWindow.stayOutOfFullScreenWhenShown()
        }
        nextWindow.order(.below, relativeTo: window.windowNumber)
    }

    /// 次のグループ・前のグループ（原版 CTabWnd::NextGroup・PrevGroup）
    static func activateNeighborGroup(of controller: EditorWindowController, forward: Bool) {
        guard isGrouping else { return }
        sync()
        if let target = model.neighborGroupTop(of: ObjectIdentifier(controller), forward: forward) { activate(target) }
    }

    /// タブを右へ・左へ
    static func moveTab(_ controller: EditorWindowController, by delta: Int) {
        guard WindowBarSettings.showsTabBar else { return }
        sync()
        if model.moveTab(ObjectIdentifier(controller), by: delta) { refreshAll() }
    }

    // MARK: - まとめて閉じる（原版 CAppNodeGroupHandle::RequestCloseEditor）

    /// 確認（単体テストで差し替える）。STR_ERR_CSHAREDATA19 の問い合わせは EditorTextView.confirmCloseAll
    /// 窓口を順に閉じる。変更のある文書は保存を問い合わせ、キャンセルしたらそこで止まる（原版：MYWM_CLOSE が FALSE を返したら止める）。
    /// 単体テストで差し替える
    static var closeControllers: (_ controllers: [EditorWindowController], _ completion: @escaping (Bool) -> Void) -> Void = { controllers, completion in
        SequentialCloser.start(controllers, completion: completion)
    }

    /// 窓口をまとめて閉じる。checkConfirm：2 つ以上閉じるときは「すべて閉じる」の確認（共通設定『全般』bCloseAllConfirm）。
    /// exiting：グループの最後のタブを閉じても(無題)を残さない（原版 PM_CLOSE_EXIT）。
    /// unopened：まだ開いていない・戻していないファイルも、このタブから見て range のほうなら（SequentialOpener・HiddenTabs の willClose）
    static func requestClose(_ ids: [ObjectIdentifier], checkConfirm: Bool, exiting: Bool = false,
                             unopened: (range: TabGroupModel.CloseRange?, tab: EditorWindowController)? = nil, completion: ((Bool) -> Void)? = nil) {
        let targets = controllers(ids)
        if checkConfirm, targets.count > 1, Ini.common.bool("bCloseAllConfirm") {
            guard EditorTextView.confirmCloseAll(EditorCore.resourceString(34656)) else { completion?(false); return }	// STR_ERR_CSHAREDATA19
        }
        let ended = unopened.map { [SequentialOpener.willClose($0.range, from: $0.tab), HiddenTabs.willClose($0.range, from: $0.tab)] } ?? []
        guard !targets.isEmpty else { ended.forEach { $0(true) }; completion?(true); return }
        for controller in targets { controller.closingByCommand = !exiting }
        showLastToClose(targets)
        let isClosing = targets.map { controller in { [weak controller] in controller } }	// 1.0.2（卡死测试）：閉じた窓口を最後まで持っていない（SequentialCloser.next）
        closeControllers(targets) { done in
            for controller in isClosing { controller()?.closingByCommand = false }	// 途中でやめたとき
            ended.forEach { $0(done) }
            refreshAll()
            completion?(done)
        }
    }

    /// 1.0.2（卡死测试）：いくつものタブを閉じる前に、最後に閉じるものを先に手前へ（targets は閉じる順。原版 RequestCloseEditor の「アクティブ化制御ウィンドウ」）。
    /// 見ているタブから閉じると、一つ閉じるたびに、次のタブの窓口を作って、描いて、すぐにまた閉じていた（300 個で 16 秒・2.2 GB）
    static func showLastToClose(_ targets: [EditorWindowController]) {
        guard isGrouping, targets.count > 2, targets.contains(where: { $0.window?.isVisible == true }),
              let last = targets.last(where: { $0.window?.isMiniaturized != true }) else { return }	// Dock にしまってあるものは出さない
        // 閉じないタブが見えていれば、そのまま：手前に出すと、それが隠れる（フルスクリーンのタブの上に重ねて見ているとき・別のグループのタブも一緒に閉じるとき）
        let group = group(of: last).map { controllers(model.recent(inGroup: $0)) } ?? []
        guard !group.contains(where: { tab in tab.window?.isVisible == true && tab.window?.isFullScreen != true && !targets.contains { $0 === tab } }) else { return }
        activate(ObjectIdentifier(last))
    }
}

/// macOS の窓口の復元（再ログイン・⌥「終了（ほかのウインドウは保持）」）：見えている窓口しか戻らないので、まとめて隠れているタブのファイルを
/// App の状態として一緒に残し、窓口が戻ったあとで開く（第 9 次全面测试 C49）。開いたタブは隠れたまま：出すと、戻している間に打った字がそこに入り、
/// 同時に開いたファイル（Finder でダブルクリックして起動したとき）がその後ろに隠れる
enum HiddenTabs {
    private static let filesKey = "SakuraHiddenTabs", beforeKey = "SakuraTabsBeforeFront", frontKey = "SakuraFrontTab"

    /// まだ開き直していないファイル（戻している途中で終わっても忘れない）
    static var waiting: [String] = []
    /// 見ていたタブより左にあったファイル
    private static var onLeft: Set<String> = []
    /// 隠れているファイルがあった（App の状態を残した）
    static var isRecorded = false
    /// 単体テストで差し替える
    static var record: () -> Void = { NSApp.invalidateRestorableState() }

    /// 隠れているタブ（TabGroup.hiddenFilePaths）が変わったかもしれない。一度も隠れたことがなければ何も残さない：窓口の記録がなくて App の状態だけが
    /// あると、AppKit は起動のときに（App が後ろなら）(無題)の窓口も開かない
    static func changed() {
        if !isRecorded { isRecorded = !TabGroup.hiddenFilePaths.isEmpty || !waiting.isEmpty }
        if isRecorded { record() }
    }

    static func encode(with coder: NSCoder) {
        coder.encode((TabGroup.hiddenFilePaths + waiting) as NSArray, forKey: filesKey)
        coder.encode(TabGroup.hiddenFilesBeforeFront + waiting.filter(onLeft.contains).count, forKey: beforeKey)
        coder.encode(path(TabGroup.restoredFront) as NSString?, forKey: frontKey)
    }
    private static func path(_ tab: EditorWindowController?) -> String? { (tab?.document as? NSDocument)?.fileURL?.path }

    static func restore(from coder: NSCoder) {
        guard let paths = coder.decodeObject(of: [NSArray.self, NSString.self], forKey: filesKey) as? [String], !paths.isEmpty,
              let controller = NSDocumentController.shared as? SakuraDocumentController else { return }
        onLeft = Set(paths.prefix(max(0, coder.decodeInteger(forKey: beforeKey))))
        besides = nil
        let frontPath = coder.decodeObject(of: NSString.self, forKey: frontKey) as String?
        waiting = paths
        changed()
        whenNothingIsOpening {
            markRestored()
            // 見ていたタブ。同時に開いたファイルが手前にいることがあるので、ファイルで探す（(無題)なら、手前の窓口）
            let all = EditorWindowController.allControllers
            let front = all.first { frontPath != nil && path($0) == frontPath }
                ?? NSApp.orderedWindows.lazy.compactMap { $0.windowController as? EditorWindowController }.first { $0.window?.isVisible == true } ?? all.first
            if let front { TabGroup.rememberFrame(of: front) }	// 後ろにいて windowBecameKey が来ていないと、次に選んだタブの所へ動く
            besides = front.map(ObjectIdentifier.init)
            controller.reopenHiddenTabs { path, document in
                TabGroup.makeHiddenTab(document, besides: front, leftOf: onLeft.contains(path) ? front : nil)
            } completion: {
                if !TabGroup.isGrouping { TabGroup.settingsChanged() }	// まとめない設定に変わっていた：全部見せる
                // 見ていたファイルがなくなっていた：何も見えないままにしない
                if TabGroup.restoredFront == nil, let first = TabGroup.model.allByTabOrder.first { TabGroup.activate(first) }
                TabGroup.refreshAll()
                changed()
                OpenFileRecords.finish()
            }
        }
    }

    /// macOS が戻した文書（窓口は AppKit が出して、showWindows は呼ばない）。このファイルをダブルクリックして起動したときは、戻した後で開く：
    /// 印を付けるのは、それまで待ってから（ふつうに開いたのと同じになる）。隠れているタブを読んでいる間には待たない
    private static var restored: [SakuraDocument] = []
    static func macOSRestored(_ document: SakuraDocument) {
        restored.append(document)
        whenNothingIsOpening(markRestored)
    }
    private static func markRestored() {
        restored.forEach { $0.restoredByMacOS() }
        restored = []
    }

    // MARK: 戻している途中で、窓口をまとめて閉じる（1.0.2（卡死测试））

    /// 見ていたタブ：ほかはこのすぐ左か、最後に足す（戻し始める前は nil）
    private static var besides: ObjectIdentifier?
    /// まとめて閉じている間は休む：いくつ閉じているか
    private static var pauses = 0

    /// 窓口をまとめて閉じる（引数と返すものは SequentialOpener.willClose と同じ）：まだ戻していないファイルも、先に戻っていたら閉じるものは、もう戻さない。
    /// 前は、全部閉じた後に、残りのタブが次々に現れた。閉じている間は休んで、途中でやめたら続きを戻す
    static func willClose(_ range: TabGroupModel.CloseRange?, from tab: EditorWindowController?) -> (_ closed: Bool) -> Void {
        let files = notRestored(range, from: tab)
        guard !files.isEmpty else { return { _ in } }
        pauses += 1
        return { closed in
            pauses -= 1
            guard closed else { return }
            waiting.removeAll(where: files.contains)
            changed()
        }
    }
    private static func notRestored(_ range: TabGroupModel.CloseRange?, from tab: EditorWindowController?) -> [String] {
        guard let tab, let group = TabGroup.group(of: tab) else { return waiting }
        // 見ていたタブをもう閉じていたら、最近使ったグループの最後に足す
        guard group == besides.flatMap(TabGroup.model.group) ?? TabGroup.model.groupsByRecent.first else { return [] }
        guard range == .left || range == .right else { return waiting }
        let order = TabGroup.model.tabs(inGroup: group), here = order.firstIndex(of: ObjectIdentifier(tab)) ?? 0
        let place = besides.map { order.firstIndex(of: $0) ?? order.count } ?? here
        return waiting.filter { (onLeft.contains($0) && place <= here) == (range == .left) }
    }

    /// まとめて閉じている途中なら、終わってから body
    static func whenNotClosing(_ body: @escaping () -> Void) {
        guard pauses > 0 else { return body() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { whenNotClosing(body) }
    }

    /// 起動が終わって、開いている途中のファイルもなくなったら。AppKit が窓口を戻すのは restore の後で、大きいファイルを読んでいる間にもここへ来る
    static func whenNothingIsOpening(_ body: @escaping () -> Void) {
        DispatchQueue.main.async {
            if !LaunchOptions.isLaunching, LastWindowCheck.openingCount == 0, pauses == 0 { return body() }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { whenNothingIsOpening(body) }
        }
    }
}

/// 窓口を一つずつ閉じる。保存の確認は窓口を見せてから（まとめて隠れている窓口も。WindowToUser.swift の bringToUser）
final class SequentialCloser: NSObject {
    private var queue: [EditorWindowController]
    private let completion: (Bool) -> Void
    private static var running: [SequentialCloser] = []
    /// まとめて閉じている途中（保存の確認で待っている間も）
    static var isRunning: Bool { !running.isEmpty }

    private init(_ controllers: [EditorWindowController], completion: @escaping (Bool) -> Void) {
        queue = controllers
        self.completion = completion
    }

    static func start(_ controllers: [EditorWindowController], completion: @escaping (Bool) -> Void) {
        let closer = SequentialCloser(controllers, completion: completion)
        running.append(closer)
        closer.next()
    }

    private func finish(_ done: Bool) {
        Self.running.removeAll { $0 === self }
        completion(done)
    }

    /// 閉じた数
    private var closed = 0

    private func next() {
        guard !queue.isEmpty else { finish(true); return }
        // 1.0.2（卡死测试）：閉じた窓口はその場で手放す。最後にまとめて手放すと、その間画面が止まる（1,000 個で 13 秒）
        autoreleasepool {
            let controller = queue.removeFirst()
            guard let document = controller.document as? NSDocument else { controller.close(); next(); return }
            if document.isDocumentEdited { controller.window?.bringToUser() }
            document.canClose(withDelegate: self, shouldClose: #selector(document(_:shouldClose:contextInfo:)), contextInfo: nil)
        }
    }

    @objc private func document(_ document: NSDocument, shouldClose: Bool, contextInfo: UnsafeMutableRawPointer?) {
        guard shouldClose else { finish(false); return }
        // 同じ確認の答えを先に待っていた所（⌘W など）が、もう閉じている（1.0.2。SakuraDocument.canClose）
        if !document.windowControllers.isEmpty {
            if let window = document.windowControllers.first?.window { selectLastMacTab(insteadOf: window) }
            document.close()
        }
        closed += 1
        // 16 個ごとに画面を描いて、届いた入力を処理する
        if closed % 16 == 0 { afterDrawing { self.next() } } else { DispatchQueue.main.async { self.next() } }
    }

    /// 1.0.2（卡死测试）：macOS のタブ（フルスクリーンなど）を全部閉じるときも、最後に閉じるタブを先に選んでおく（TabGroup.showLastToClose と同じ）。選んでいるタブを
    /// 閉じるたびに、macOS が隣のタブへ切り替えて並べ直していた（フルスクリーンで 100 個 16 秒）。残るタブがあるときは macOS に任せる：どれを手前に残すかは macOS が決める
    private func selectLastMacTab(insteadOf window: NSWindow) {
        guard !TabGroup.isGrouping, let all = window.tabbedWindows, all.count > 2, let tabs = window.tabGroup, tabs.selectedWindow === window else { return }
        let rest = queue.compactMap(\.window), ids = Set(rest.map(ObjectIdentifier.init))
        guard all.allSatisfy({ $0 === window || ids.contains(ObjectIdentifier($0)) }), let last = rest.last(where: all.contains) else { return }
        tabs.selectedWindow = last
    }
}

// MARK: - 命令（原版 CViewCommander_Window.cpp）

extension EditorTextView {
    /// 功能编号（Funccode_x.hsrc）
    enum TabCommandCode {
        static let winCloseAll = 31321, bindWindow = 31333, winList = 31336, dlgWinList = 31337
        static let groupClose = 31380, nextGroup = 31381, prevGroup = 31382, tabMoveRight = 31383, tabMoveLeft = 31384
        static let tabSeparate = 31385, tabJointNext = 31386, tabJointPrev = 31387
        static let tabCloseOther = 31388, tabCloseLeft = 31389, tabCloseRight = 31390
    }

    private var tabController: EditorWindowController? {
        window?.windowController as? EditorWindowController
    }

    /// グループ化（F_BIND_WINDOW。原版 Command_BIND_WINDOW）：タブバーを表示しているときだけ、「ウィンドウをまとめてグループ化する」を切り替える。
    /// グループは一つに戻る（ResetGroupId）。まとめるときは常に手前を全部の窓口で同じに
    @objc func bindWindowCommand(_ sender: Any?) {
        guard WindowBarSettings.showsTabBar else { return }
        let multi = TabBarView.Settings.current.group	// 今まとめている → まとめない
        Ini.common.set("bDispTabWndMultiWin", multi)
        TabGroup.resetGroups()
        if !multi, let controller = tabController { controller.setTopMost(controller.isTopMost ? 1 : 2) }
        NotificationCenter.default.post(name: WindowBarSettings.didChangeNotification, object: nil)
    }

    /// すべて閉じる（F_WIN_CLOSEALL。原版 Command_FILECLOSEALL：自分のグループの窓口を全部。確認あり）
    @objc func winCloseAllCommand(_ sender: Any?) {
        closeOwnGroup(exiting: false)
    }

    /// グループを閉じる（F_GROUPCLOSE。原版 Command_GROUPCLOSE：まとめているときだけ。(無題)は残さない）
    @objc func groupCloseCommand(_ sender: Any?) {
        guard TabGroup.isGrouping else { return }
        closeOwnGroup(exiting: true)
    }

    private func closeOwnGroup(exiting: Bool) {
        guard let controller = tabController, let group = TabGroup.group(of: controller) else { return }
        let ids = TabGroup.model.allByRecent.filter { TabGroup.model.group(of: $0) == group }
        TabGroup.requestClose(ids, checkConfirm: true, exiting: exiting, unopened: (nil, controller))
    }

    /// このタブ以外を閉じる（F_TAB_CLOSEOTHER）・左をすべて閉じる（F_TAB_CLOSELEFT）・右をすべて閉じる（F_TAB_CLOSERIGHT）
    @objc func tabCloseCommand(_ sender: Any?) {
        guard let code = Self.commandCode(of: sender), let controller = tabController else { return }
        let range: TabGroupModel.CloseRange
        switch code {
        case TabCommandCode.tabCloseLeft: range = .left
        case TabCommandCode.tabCloseRight: range = .right
        default: range = .others
        }
        // 左・右はタブバーを表示しているときだけ（原版：m_bDispTabWnd）
        if range != .others && !WindowBarSettings.showsTabBar { return }
        TabGroup.sync()
        TabGroup.requestClose(TabGroup.model.tabsToClose(range, from: ObjectIdentifier(controller)), checkConfirm: true, unopened: (range, controller))
    }

    /// 次のグループ（F_NEXTGROUP）・前のグループ（F_PREVGROUP）
    @objc func neighborGroupCommand(_ sender: Any?) {
        guard let code = Self.commandCode(of: sender), let controller = tabController else { return }
        TabGroup.activateNeighborGroup(of: controller, forward: code == TabCommandCode.nextGroup)
    }

    /// タブを右に移動（F_TAB_MOVERIGHT）・左に移動（F_TAB_MOVELEFT）
    @objc func tabMoveCommand(_ sender: Any?) {
        guard let code = Self.commandCode(of: sender), let controller = tabController else { return }
        TabGroup.moveTab(controller, by: code == TabCommandCode.tabMoveRight ? 1 : -1)
    }

    /// 新規グループ（F_TAB_SEPARATE）
    @objc func tabSeparateCommand(_ sender: Any?) {
        guard let controller = tabController else { return }
        TabGroup.separate(controller)
    }

    /// 次のグループに移動（F_TAB_JOINTNEXT）・前のグループに移動（F_TAB_JOINTPREV）
    @objc func tabJoinCommand(_ sender: Any?) {
        guard let code = Self.commandCode(of: sender), let controller = tabController else { return }
        TabGroup.join(controller, forward: code == TabCommandCode.tabJointNext)
    }

    /// ウィンドウ一覧（F_WINLIST。原版 CEditWnd::PopupWinList）：タブバーがあればタブ一覧（表示切替つき・他グループも）、
    /// なければ開いている窓口の一覧。キーからは編集画面の右上（右端から 150 点）、メニューからはマウスの位置
    @objc func winListCommand(_ sender: Any?) {
        guard let controller = tabController, let window else { return }
        let point: NSPoint
        if sender is NSMenuItem {
            point = convert(window.mouseLocationOutsideOfEventStream, from: nil)
        } else {
            let visible = visibleRect
            point = NSPoint(x: max(visible.minX, visible.maxX - 150), y: visible.minY)
        }
        if let tabBar = controller.tabBarView {
            tabBar.runListMenu(paths: WindowListMenu.listFull, switchable: true, showOthers: true, at: point, in: self)
        } else {
            WindowListMenu.popupMenu(for: controller).popUp(positioning: nil, at: point, in: self)
        }
    }

    /// ウィンドウ一覧表示（F_DLGWINLIST。原版 CDlgWindowList）
    @objc func dlgWinListCommand(_ sender: Any?) {
        WindowListDialog.show(parent: window)
    }

    /// メニュー（原版 IsFuncEnable・IsFuncChecked・SetMenuFuncSel）
    func validateTabGroupMenuItem(_ item: NSMenuItem) -> Bool? {
        let tabBar = WindowBarSettings.showsTabBar
        let grouping = TabGroup.isGrouping
        switch item.action {
        case #selector(bindWindowCommand(_:)):
            // 名前：まとめているときは「グループ化を解除」。まとめているときは打勾
            let title = grouping ? L10n.tr("グループ化を解除", comment: "F_TAB_GROUPDEL") : L10n.tr("グループ化", comment: "F_TAB_GROUPIZE")
            if item.title != title { item.title = title }
            item.state = grouping ? .on : .off
            return tabBar
        case #selector(tabCloseCommand(_:)):
            if item.tag == TabCommandCode.tabCloseOther {
                let title = tabBar ? L10n.tr("このタブ以外を閉じる", comment: "F_TAB_CLOSEOTHER_TAB")
                                   : L10n.tr("このウィンドウ以外を閉じる", comment: "F_TAB_CLOSEOTHER_WINDOW")
                if item.title != title { item.title = title }
                return tabController != nil
            }
            return tabBar
        case #selector(tabMoveCommand(_:)):
            return tabBar
        case #selector(groupCloseCommand(_:)), #selector(neighborGroupCommand(_:)),
             #selector(tabSeparateCommand(_:)), #selector(tabJoinCommand(_:)):
            return grouping
        case #selector(winCloseAllCommand(_:)), #selector(winListCommand(_:)), #selector(dlgWinListCommand(_:)):
            return tabController != nil
        default:
            return nil
        }
    }
}

/// ウィンドウ一覧のメニュー（原版 CEditWnd::WinListMenu・CTabWnd::TabListMenu）
enum WindowListMenu {
    /// 一覧の文字（原版 GetMenuFullLabel_WinList：「1 パス *  [文字コード]」）
    static func label(_ controller: EditorWindowController, index: Int) -> String {
        let view = controller.textView
        let document = controller.editorDocument
        let grep = view.sakuraDocument?.isGrepMode == true
        return EditorCore.windowListLabel(path: document.path, untitledId: document.path.isEmpty && !grep ? EditorTextView.untitledNumber(for: document) : -1, modified: document.isModified, encoding: document.encoding,
                                          grepKey: grep ? view.sakuraDocument?.grepKey : nil, index: index)
    }

    /// 開いている窓口（原版 GetOpenedWindowArr(bSort=TRUE)：グループ MRU 順、グループの中はタブの並び）
    static func orderedControllers() -> [EditorWindowController] {
        TabGroup.sync()
        return TabGroup.controllers(TabGroup.model.allByTabOrder)
    }

    /// ウィンドウ > ウィンドウリスト・ウィンドウ一覧（タブバーなし）：「1 パス」、今の窓口に打勾。選ぶとその窓口へ
    static func items(current: EditorWindowController?) -> [NSMenuItem] {
        orderedControllers().enumerated().map { index, controller in
            let item = NSMenuItem(title: label(controller, index: index), action: #selector(WindowListTarget.choose(_:)), keyEquivalent: "")
            item.target = WindowListTarget.shared
            item.representedObject = ObjectIdentifier(controller)
            item.state = controller === current ? .on : .off
            return item
        }
    }

    /// ウィンドウ一覧のタブ一覧をパス名で出す（共通設定 bTab_ListFull。原版 TabListMenu の bSel）
    static var listFull: Bool { Ini.common.bool("bTab_ListFull") }

    /// ウィンドウ一覧（F_WINLIST）のメニュー。タブバーがあればタブ一覧（表示切替つき・他グループも）
    static func popupMenu(for controller: EditorWindowController) -> NSMenu {
        if let tabBar = controller.tabBarView {
            return tabBar.listMenu(paths: listFull, switchable: true, showOthers: true)
        }
        let menu = NSMenu()
        for item in items(current: controller) { menu.addItem(item) }
        return menu
    }
}

/// ウィンドウ一覧のメニューの項目を選んだ
final class WindowListTarget: NSObject {
    static let shared = WindowListTarget()

    @objc func choose(_ sender: NSMenuItem) {
        if let id = sender.representedObject as? ObjectIdentifier { TabGroup.activate(id) }
    }
}

/// ウィンドウ > ウィンドウリスト（原版 F_WINDOW_LIST：WinListMenu）。開くたびに作り直す。
/// 編集窓口は macOS の自動の一覧から外し（isExcludedFromWindowsMenu）、まとめて隠れているタブも含めてここに並べる
final class WindowListMenuUpdater: NSObject, NSMenuDelegate {
    static let shared = WindowListMenuUpdater()
    /// ここで足した項目の印
    static let marker = "SakuraWindowList"

    func menuNeedsUpdate(_ menu: NSMenu) {
        for item in menu.items where (item.representedObject as? String) == Self.marker || item.target === WindowListTarget.shared {
            menu.removeItem(item)
        }
        let current = (NSApp.mainWindow?.windowController as? EditorWindowController)
            ?? (NSApp.keyWindow?.windowController as? EditorWindowController)
        let items = WindowListMenu.items(current: current)
        for (i, item) in items.enumerated() { menu.insertItem(item, at: i) }
        if !items.isEmpty && menu.items.count > items.count && !menu.items[items.count].isSeparatorItem {
            let separator = NSMenuItem.separator()
            separator.representedObject = Self.marker
            menu.insertItem(separator, at: items.count)
        }
    }
}
