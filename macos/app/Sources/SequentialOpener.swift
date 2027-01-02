// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit

/// 画面を描いて、届いた入力を処理してから body（1.0.2）。画面を描くのは実行ループが眠る直前だけ：DispatchQueue.main.async や短い asyncAfter で続けると、
/// 眠らないまま次の処理に入ることがあって、その間ずっと画面が変わらない。
/// body はタイマーから呼ぶ：DispatchQueue.main から呼ぶと、body がダイアログを出している間、DispatchQueue.main のほかの処理が全部止まる
func afterDrawing(in mode: RunLoop.Mode = .common, _ body: @escaping () -> Void) {
    let observer = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.beforeWaiting.rawValue, false, .max) { _, _ in	// .max：描いた後
        RunLoop.main.add(Timer(timeInterval: 0.001, repeats: false) { _ in body() }, forMode: mode)
    }
    CFRunLoopAddObserver(CFRunLoopGetMain(), observer, CFRunLoopMode(mode.rawValue as CFString))
}

/// いくつものファイルを新しい窓口に開く（ドロップ・「開く」・「閉じて開く」）。1.0.2：一度に全部頼むと、読み込みも窓口づくりも実行ループの一回に
/// まとまって、100 個で 5 秒、画面が変わらずキーも効かなかった。一つ開くたびに画面を描いて、届いた入力を処理してから次へ。
///
/// 開き終わると手前にあるのは最後のファイル：それを先に出して、ほかは入力先を替えずに足していく。まとめて表示しているとき（TabGroup.isGrouping）は
/// 隠れたままのタブとして、まとめないときはその窓口の後ろ（macOS のタブになるときは、選ばないタブ）に。順に手前へ出すと、そのたびに入力先が替わって、
/// 打った字がいくつものファイルに入る
final class SequentialOpener {
    /// 開く。completion：全部開いた後（開けなかったものも、時間がかかっていて待たなかったものもある）。単体テストで差し替える
    static var open: (_ urls: [URL], _ completion: @escaping () -> Void) -> Void = { urls, completion in
        guard !urls.isEmpty else { return completion() }
        let opener = SequentialOpener(urls, completion)
        running.append(opener)
        LastWindowCheck.beginOpening()	// 途中で窓口を全部閉じても、App を終わらせない
        opener.start()
    }
    /// 一つ開く。単体テストで差し替える
    static var openOne: (_ url: URL, _ display: Bool, _ completion: @escaping (NSDocument?, Bool, Error?) -> Void) -> Void = { url, display, completion in
        NSDocumentController.shared.openDocument(withContentsOf: url, display: display, completionHandler: completion)
    }

    private static var running: [SequentialOpener] = []
    static var isRunning: Bool { !running.isEmpty }

    private struct File {
        let index: Int, url: URL
        /// もう開いている macOS のタブで、選んでも、すぐ同じ束の後のファイルに替わる（start）
        var isPassed = false
    }
    /// 開いた窓口。index：一覧の何番目のファイルか
    private struct Opened {
        let index: Int
        weak var tab: EditorWindowController?
        /// その間に閉じていないか。まとめないときは、Dock にしまってもいないか（その後ろには足せない）
        var isOpen: Bool {
            guard let tab, TabGroup.group(of: tab) != nil else { return false }
            return TabGroup.isGrouping || tab.window?.isMiniaturized != true
        }
    }
    /// まだ頼んでいないもの・頼んだもの（読んでいる途中）
    private var rest: [File], reading: [File] = []
    /// 開いたもの・そのうち手前に出したもの
    private var tabs: [Opened] = [], shown: [Opened] = []
    /// ほかのファイルはこの後ろに足す：手前に出したファイル
    private var front: Opened?
    /// この前見たとき、ユーザーは front を使っていた
    private var isUsingFront = false
    /// front を出したときのグループ
    private var group: Int?
    /// もう開かないファイル（willClose）
    private var dropped: Set<Int> = []
    /// 窓口をまとめて閉じている間は休む（willClose）：いくつ閉じているか
    private var pauses = 0
    private let completion: () -> Void
    /// 時間のかかるファイル（iCloud からのダウンロード・遅いネットワークのディスク）は、これだけ待ったら次へ進む（前は全部同時に頼んでいた）。
    /// 遅いものがあれば、その次からはあまり待たない
    private var patience = 0.5
    /// when で待っている数
    private var held = 0

    private init(_ urls: [URL], _ completion: @escaping () -> Void) {
        rest = urls.enumerated().map { File(index: $0, url: $1) }
        self.completion = completion
    }

    /// 一つずつ手前に出さなければならない：「オープン後自動実行マクロ」（そのファイルを手前に出して動かす）と、
    /// フルスクリーンで macOS のタブを使わないとき（タブバーを出していて、まとめない）。前と同じく一度に全部頼む
    private static var showsInOrder: Bool {
        if MacroCommands.autoMacro("nMacroOnOpened") != nil { return true }
        guard !TabGroup.isGrouping, !usesMacTabs else { return false }
        return NSApp.orderedWindows.lazy.filter(\.isVisible).compactMap { $0 as? EditorWindow }.first?.isFullScreen == true
    }
    /// 新しい窓口が macOS のタブになる設定か（システム設定「書類を開くときはタブで開く」：フルスクリーンのとき（既定）・常に）
    private static var usesMacTabs: Bool { !WindowBarSettings.showsTabBar && NSWindow.userTabbingPreference != .manual }
    /// 1.0.2（卡死测试）：front が macOS のタブになった：ほかも、選ばないで、そのタブに足す。一つずつ手前に出すと、macOS はそのたびにタブを切り替えて、
    /// フルスクリーンの画面とタブバーを全部並べ直す（60 個で 12 秒、その間は画面もキーも動かない）
    private var joinsMacTabs = false

    /// もう開いているファイルを先に手前へ（前も、読まなくてよいので、ほかのファイルより先に出ていた）
    ///
    /// macOS のタブは、束（窓口）ごとに最後のものだけ：一つずつ選ぶと、まだ選んだことのないタブ（joinsMacTabs）のたびに、macOS が画面いっぱいにして描いて、
    /// タブバーも並べ直す（フルスクリーンで 60 個開いて、同じ 60 個をもう一度「開く」と、28 秒、画面もキーも動かなかった）
    private func start() {
        var known: [File] = [], bundles: Set<ObjectIdentifier> = []
        for var file in rest.reversed() {
            guard let document = NSDocumentController.shared.document(for: SakuraDocument.realFileURL(file.url)) else { continue }
            if let window = document.windowControllers.first?.window, window.tabbedWindows != nil, let tabs = window.tabGroup {
                file.isPassed = !bundles.insert(ObjectIdentifier(tabs)).inserted
            }
            known.append(file)
        }
        known.reverse()
        guard !known.isEmpty else { return next() }
        rest.removeAll { file in known.contains { $0.index == file.index } }
        open(known, shows: true)
    }

    // MARK: - 開いている間に、ユーザーがしたこと

    /// 今使っている編集窓口（検索ダイアログなどを使っているときは、その前の窓口）。App が後ろにあるときは、いちばん手前の窓口
    private static var current: EditorWindowController? {
        NSApp.mainWindow?.windowController as? EditorWindowController
            ?? NSApp.orderedWindows.lazy.filter(\.isVisible).compactMap { $0.windowController as? EditorWindowController }.first
    }

    /// 手前に出したファイルを、その間に閉じた：残りの最後のファイルをまた手前に出す（nil）。
    /// ただし、もうほかの窓口を使っていたなら、そこから引き離さない：ほかのファイル（どれも残っていなければ、使っている窓口）の後ろに足していく
    private func checkFront() {
        if front?.isOpen == false {
            front = isUsingFront ? nil : tabs.last(where: \.isOpen) ?? Self.current.map { Opened(index: -1, tab: $0) }
        }
        isUsingFront = front?.tab === Self.current
    }

    /// 足す所：front。まとめていて、front だけをほかのグループに移した（「新規グループ」など）なら、元のグループの見えているタブ
    private var anchor: EditorWindowController? {
        guard let tab = front?.tab else { return nil }
        guard TabGroup.isGrouping, let group, TabGroup.group(of: tab) != group else { return tab }
        return TabGroup.model.top(ofGroup: group).flatMap(TabGroup.controller) ?? tab
    }

    /// 窓口をまとめて閉じる（range：tab から見て閉じるほう。nil なら tab のグループを全部。tab が nil なら全部のグループ）：
    /// まだ開いていないファイルも、先に開いていたら閉じるものは、もう開かない。
    /// 閉じ終わったら true、途中でやめた（保存の確認で「キャンセル」）ら false で、返すものを呼ぶ。それまでは休んで、やめたときは続きを開く
    static func willClose(_ range: TabGroupModel.CloseRange?, from tab: EditorWindowController?) -> (_ closed: Bool) -> Void {
        TabGroup.sync()
        let ends = running.compactMap { $0.pause($0.unopened(range, from: tab)) }
        return { closed in ends.forEach { $0(closed) } }
    }
    private func pause(_ files: [File]) -> ((_ closed: Bool) -> Void)? {
        guard !files.isEmpty else { return nil }
        pauses += 1
        return { [self] closed in
            pauses -= 1
            guard closed else {
                // front を閉じたのはこのコマンドで、ユーザーは保存の確認が出た窓口にいる：そこから引き離さない
                if front?.isOpen == false { isUsingFront = false }
                return
            }
            dropped.formUnion(files.map(\.index))
            // 「開く」で選んだ文字コード・「読み取り専用」を残さない（次に Finder から開いたときに使われる）
            for file in rest where dropped.contains(file.index) { SakuraDocument.clearRequests(SakuraDocument.encodingKey(file.url)) }
            rest.removeAll { dropped.contains($0.index) }
        }
    }
    private func unopened(_ range: TabGroupModel.CloseRange?, from tab: EditorWindowController?) -> [File] {
        let all = rest + reading
        guard let tab else { return all }
        if let anchor, TabGroup.group(of: anchor) != TabGroup.group(of: tab) { return [] }
        guard range == .left || range == .right else { return all }
        let order = TabGroup.model.tabs(inGroupOf: ObjectIdentifier(tab)), here = order.firstIndex(of: ObjectIdentifier(tab)) ?? 0
        return all.filter { file in
            let next = opened(after: file).flatMap { order.firstIndex(of: ObjectIdentifier($0)) } ?? order.count
            return (next <= here) == (range == .left)
        }
    }

    /// 開いた後、この左に並べるタブ
    private func opened(after file: File) -> EditorWindowController? {
        tabs.filter { $0.index > file.index && $0.isOpen }.min { $0.index < $1.index }?.tab
    }

    /// 今は窓口を出せない：App を隠している間（⌘H）に出すと、App がまた現れる。フルスクリーンになる・やめる途中に出すと、それが途中で終わる
    private static var isBusy: Bool { TabGroup.isAppHidden() || EditorWindow.isChangingFullScreen }

    /// document の窓口・error の知らせを、今出してよいか。ほかの操作スペースへ移っている間は、そこに出てしまう
    /// （フルスクリーンにした front から、デスクトップへ戻ってきているのなら出す）
    private func canShow(_ document: SakuraDocument?, _ error: Error? = nil) -> Bool {
        checkFront()
        if error == nil {
            guard let document, document.windowControllers.isEmpty else { return true }	// もう出ている
            if TabGroup.isGrouping, front != nil, !document.lostSomeOnLoad { return true }	// 隠れたままのタブを足すだけ
        }
        guard !Self.isBusy else { return false }
        guard let front = front?.tab, let window = (TabGroup.isGrouping ? Self.current ?? front : front).window else { return true }
        return window.isOnActiveSpace || window.isFullScreen && NSApp.isActive
    }

    /// condition が成り立ってから body
    private func when(_ condition: @escaping () -> Bool, _ body: @escaping () -> Void) {
        if condition() { return body() }
        held += 1
        let timer = Timer(timeInterval: 0.3, repeats: true) { [self] timer in
            guard condition() else { return }
            timer.invalidate()
            held -= 1
            body()
        }
        RunLoop.main.add(timer, forMode: .default)
    }

    // MARK: - 開く

    private func next() {
        guard pauses == 0 else { return when({ self.pauses == 0 }, next) }
        guard !rest.isEmpty else { return finish() }
        checkFront()
        if front != nil { return open([rest.removeFirst()], shows: false) }
        guard !Self.isBusy else { return when({ !Self.isBusy }, next) }
        // 手前に出すファイル：最後のもの。開けなかった・もう閉じたら、残りの最後のもの
        let files = Self.showsInOrder ? rest : [rest[rest.count - 1]]
        rest.removeLast(files.count)
        open(files, shows: true)
    }

    private func open(_ files: [File], shows: Bool) {
        var waiting = files.count, hasMovedOn = false
        reading += files
        let moveOn = { [self] in
            guard !hasMovedOn else { return }
            hasMovedOn = true
            afterDrawing(in: .default) { self.next() }	// .default：メニューやダイアログを出している間は待つ
        }
        for file in files {
            Self.openOne(file.url, shows && !file.isPassed) { [self] document, alreadyOpen, error in
                let document = document as? SakuraDocument, error = (error as? CocoaError)?.code == .userCancelled ? nil : error
                when({ self.pauses == 0 && (self.dropped.contains(file.index) || self.canShow(document, error)) }) { [self] in
                    reading.removeAll { $0.index == file.index }
                    let isOpen = document.map(NSDocumentController.shared.documents.contains) == true	// 休んでいる間に、ほかの文書と一緒に閉じたかもしれない
                    // もう開かない。ただし、変わっていれば黙って捨てない：手前に出すファイルは、休んでいる間にも読み終わると出て、もう打っているかもしれない
                    if dropped.contains(file.index), document?.isDocumentEdited != true {
                        if isOpen, !alreadyOpen { document?.close() }
                    } else if let error {
                        NSApp.presentError(error)
                    } else if isOpen, let document {
                        opened(document, file, shows: shows, alreadyOpen: alreadyOpen)
                    }
                    waiting -= 1
                    guard waiting == 0 else { return }
                    if !hasMovedOn { patience = 0.5 }
                    moveOn()
                }
            }
        }
        var before = waiting
        let timer = Timer(timeInterval: patience, repeats: true) { [self] timer in
            // 進んでいる間・大きいファイルを読んでいる途中・窓口を出せるのを待っている間は待つ
            guard hasMovedOn || before == waiting && held == 0 && LongOperationProgress.loadingPaths.isEmpty else { return before = waiting }
            timer.invalidate()
            if !hasMovedOn { patience = 0.05 }
            moveOn()
        }
        RunLoop.main.add(timer, forMode: .default)
    }

    private func opened(_ document: SakuraDocument, _ file: File, shows: Bool, alreadyOpen: Bool) {
        var isBehind = false
        if !shows || file.isPassed, !alreadyOpen, document.windowControllers.isEmpty {
            if let anchor {
                add(document, besides: anchor)
                isBehind = true
            } else {	// 手前に出したファイルを、その間に閉じた
                document.makeWindowControllers()
                document.showWindows()
            }
        }
        guard let tab = document.editorWindowController else { return }
        let id = ObjectIdentifier(tab)
        guard !alreadyOpen else {
            // macOS のタブ：最近手前に来た順は、一つずつ選んだときと同じに。選ばなかったもの（isPassed）と、前から見ていた最後のものには windowBecameKey が来ない
            if shows, tab.window?.tabbedWindows != nil { TabGroup.model.activate(id) }
            return
        }
        // タブの順・最近手前に来た順は、一つずつ手前に出したときと同じに
        if let next = opened(after: file) { TabGroup.model.reorder(id, to: ObjectIdentifier(next)) }
        if isBehind, let anchor { TabGroup.model.placeNext(id, to: ObjectIdentifier(anchor)) }
        let new = Opened(index: file.index, tab: tab)
        tabs.append(new)
        guard shows else { return }
        shown.append(new)
        // 遅いファイルがいくつもあると、後のファイルを先に出していることがある
        if file.index > front?.index ?? -1 {
            (front, isUsingFront, group) = (new, true, TabGroup.group(of: tab))
            joinsMacTabs = !TabGroup.isGrouping && Self.usesMacTabs && (tab.window?.isFullScreen == true || NSWindow.userTabbingPreference == .always)
        }
    }

    /// 入力先を替えずに足す：隠れたままのタブか、front の後ろの窓口
    private func add(_ document: SakuraDocument, besides front: EditorWindowController) {
        if document.lostSomeOnLoad {	// 知らせは、隠れたままのタブには出ないし、後ろの窓口に出すとその窓口ごと手前に来る：ふつうに出してから、使っていた窓口へ戻る
            let current = Self.current ?? front, key = NSApp.keyWindow
            document.makeWindowControllers()
            if let tab = document.editorWindowController {	// 最近使ったグループに入る。もうほかのグループへ移っているかもしれない
                TabGroup.sync()
                TabGroup.model.join(ObjectIdentifier(tab), toGroupOf: ObjectIdentifier(front))
            }
            if !TabGroup.isGrouping, !joinsMacTabs { document.editorWindowController?.window?.stayOnDesktopWhenShown() }
            document.showWindows()
            // 前後の順は、知らせがなかったときと同じに
            if !TabGroup.isGrouping, let front = front.window, front.isVisible {
                document.editorWindowController?.window?.order(.below, relativeTo: front.windowNumber)
            } else if TabGroup.group(of: current) != TabGroup.group(of: front) {
                TabGroup.activate(ObjectIdentifier(front))
            }
            TabGroup.activate(ObjectIdentifier(current))
            if let key, key !== current.window, key.isVisible { key.makeKey() }	// 検索ダイアログなどで打っていた
        } else if TabGroup.isGrouping {
            TabGroup.makeHiddenTab(document, besides: front, leftOf: nil)
            HiddenTabs.changed()
        } else if joinsMacTabs, Self.usesMacTabs, let window = front.window {
            document.makeWindowControllers()
            document.restoredByMacOS()
            EditorWindow.showsAsTabOf = window
            document.showWindows()
            EditorWindow.showsAsTabOf = nil
        } else {
            document.makeWindowControllers()
            document.restoredByMacOS()	// 「起動時の IME」は front を出したときに済んでいる
            document.editorWindowController?.window?.stayOnDesktopWhenShown()	// その間に front をフルスクリーンにしても、先に全部開いていたときと同じ所に
            EditorWindow.showsBehind = front.window
            document.showWindows()
            EditorWindow.showsBehind = nil
        }
        if WindowBarSettings.showsTabBar { TabGroup.refreshAllSoon() }	// 入力先が替わらないので、見えているタブバーは自分からは新しくならない
    }

    private func finish() {
        Self.running.removeAll { $0 === self }
        // 先に出したファイルを、最後に開いたことに（文書の一覧・「最近使ったファイル」）
        if shown.count < tabs.count {
            for file in shown.sorted(by: { $0.index < $1.index }) {
                guard let document = file.tab?.document as? SakuraDocument else { continue }	// 閉じた窓口には文書がない
                (NSDocumentController.shared as? SakuraDocumentController)?.moveToLast(document)
                document.addToRecent()
            }
        }
        LastWindowCheck.endOpening()
        completion()
    }
}
