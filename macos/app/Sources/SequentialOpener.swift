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
/// 隠れたままのタブとして、まとめないときはその窓口の後ろに。順に手前へ出すと、そのたびに入力先が替わって、打った字がいくつものファイルに入る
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

    private struct File { let index: Int, url: URL }
    /// 開いた窓口。index：一覧の何番目のファイルか
    private struct Opened {
        let index: Int
        weak var tab: EditorWindowController?
        /// その間に閉じていないか
        var isOpen: Bool { tab.map { TabGroup.group(of: $0) != nil } ?? false }
    }
    private var rest: [File]
    private var tabs: [Opened] = []
    /// 手前に出したファイル
    private var front: Opened?
    private let completion: () -> Void
    /// 時間のかかるファイル（iCloud からのダウンロード・遅いネットワークのディスク）は、これだけ待ったら次へ進む（前は全部同時に頼んでいた）。
    /// 遅いものがあれば、その次からはあまり待たない
    private var patience = 0.5

    private init(_ urls: [URL], _ completion: @escaping () -> Void) {
        rest = urls.enumerated().map { File(index: $0, url: $1) }
        self.completion = completion
    }

    /// 一つずつ手前に出さなければならない：「オープン後自動実行マクロ」（そのファイルを手前に出して動かす）と、
    /// macOS のタブになるとき（タブで開く設定・フルスクリーン。手前に出した窓口に付く）。前と同じく一度に全部頼む
    private static var showsInOrder: Bool {
        if MacroCommands.autoMacro("nMacroOnOpened") != nil { return true }
        guard !TabGroup.isGrouping else { return false }
        return NSWindow.userTabbingPreference == .always || NSApp.orderedWindows.lazy.filter(\.isVisible).compactMap { $0 as? EditorWindow }.first?.isFullScreen == true
    }

    /// もう開いているファイルを先に手前へ（前も、読まなくてよいので、ほかのファイルより先に出ていた）
    private func start() {
        let known = rest.filter { NSDocumentController.shared.document(for: SakuraDocument.realFileURL($0.url)) != nil }
        guard !known.isEmpty else { return next() }
        rest.removeAll { file in known.contains { $0.index == file.index } }
        open(known, shows: true)
    }

    private func next() {
        guard !rest.isEmpty else { return finish() }
        if front?.isOpen == true { return open([rest.removeFirst()], shows: false) }
        // 手前に出すファイル：最後のもの。開けなかった・もう閉じたら、残りの最後のもの
        let files = Self.showsInOrder ? rest : [rest[rest.count - 1]]
        rest.removeLast(files.count)
        open(files, shows: true)
    }

    private func open(_ files: [File], shows: Bool) {
        var waiting = files.count, hasMovedOn = false
        let moveOn = { [self] in
            guard !hasMovedOn else { return }
            hasMovedOn = true
            afterDrawing(in: .default) { self.next() }	// .default：メニューやダイアログを出している間は待つ
        }
        for file in files {
            Self.openOne(file.url, shows) { [self] document, alreadyOpen, error in
                if let error, (error as? CocoaError)?.code != .userCancelled { NSApp.presentError(error) }
                if let document = document as? SakuraDocument { opened(document, file, shows: shows, alreadyOpen: alreadyOpen) }
                waiting -= 1
                guard waiting == 0 else { return }
                if !hasMovedOn { patience = 0.5 }
                moveOn()
            }
        }
        var before = waiting
        let timer = Timer(timeInterval: patience, repeats: true) { [self] timer in
            // 進んでいる間・大きいファイルを読んでいる途中は待つ
            guard hasMovedOn || before == waiting && LongOperationProgress.loadingPaths.isEmpty else { return before = waiting }
            timer.invalidate()
            if !hasMovedOn { patience = 0.05 }
            moveOn()
        }
        RunLoop.main.add(timer, forMode: .default)
    }

    private func opened(_ document: SakuraDocument, _ file: File, shows: Bool, alreadyOpen: Bool) {
        if front?.isOpen == false { front = nil }
        var isBehind = false
        if !shows, !alreadyOpen, document.windowControllers.isEmpty {
            if let front = front?.tab {
                add(document, besides: front)
                isBehind = true
            } else {	// 手前に出したファイルを、その間に閉じた
                document.makeWindowControllers()
                document.showWindows()
            }
        }
        guard !alreadyOpen, let tab = document.editorWindowController, let group = TabGroup.group(of: tab) else { return }
        let id = ObjectIdentifier(tab)
        // タブの順・最近手前に来た順は、一つずつ手前に出したときと同じに
        if let later = tabs.filter({ $0.index > file.index && $0.isOpen }).min(by: { $0.index < $1.index })?.tab {
            TabGroup.model.reorder(id, to: ObjectIdentifier(later))
        }
        if isBehind, let front = front?.tab, !TabGroup.isGrouping || TabGroup.group(of: front) == group {
            TabGroup.model.placeNext(id, to: ObjectIdentifier(front))
        }
        tabs.append(Opened(index: file.index, tab: tab))
        if shows, file.index > front?.index ?? -1 { front = tabs.last }
    }

    /// 入力先を替えずに足す：隠れたままのタブか、front の後ろの窓口
    private func add(_ document: SakuraDocument, besides front: EditorWindowController) {
        if document.lostSomeOnLoad {	// 知らせは、隠れたままのタブには出ないし、後ろの窓口に出すとその窓口ごと手前に来る：ふつうに出してから、また front へ
            document.makeWindowControllers()
            document.showWindows()
            TabGroup.activate(ObjectIdentifier(front))
        } else if TabGroup.isGrouping {
            TabGroup.makeHiddenTab(document, besides: front, leftOf: nil)
            TabGroup.refreshAllSoon()
            HiddenTabs.changed()
        } else {
            document.makeWindowControllers()
            document.restoredByMacOS()	// 「起動時の IME」は front を出したときに済んでいる
            EditorWindow.showsBehind = front.window
            document.showWindows()
            EditorWindow.showsBehind = nil
        }
    }

    private func finish() {
        Self.running.removeAll { $0 === self }
        // 先に出したファイルを、最後に開いたことに（文書の一覧・「最近使ったファイル」）
        if let front, front.isOpen, front.index > tabs.last?.index ?? 0, let document = front.tab?.document as? SakuraDocument {
            (NSDocumentController.shared as? SakuraDocumentController)?.moveToLast(document)
            document.addToRecent()
        }
        LastWindowCheck.endOpening()
        completion()
    }
}
