// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge
import XCTest

/// いくつものファイルを一度に開く（1.0.2。SequentialOpener.swift）：ドロップ・「開く」・「閉じて開く」。
/// 前は全部が一回の処理にまとまって、100 個で 4.6 秒、画面が変わらずキーも効かなかった。開き終わった後は、前と同じでなければならない
final class SequentialOpenerTests: FullRetest9TestCase {
    private var savedOne: ((URL, Bool, @escaping (NSDocument?, Bool, Error?) -> Void) -> Void)!

    override func setUpWithError() throws {
        try super.setUpWithError()
        try XCTSkipUnless(NSDocumentController.shared is SakuraDocumentController, "先にふつうの NSDocumentController が作られている：macos/tools/alone-tests.sh で動かす")
        savedOne = SequentialOpener.openOne
        restore { [savedOne] in SequentialOpener.openOne = savedOne! }
        OrderStub.isOn = true
        restore { OrderStub.isOn = false }
        KeyStub.isOn = true
        restore { KeyStub.isOn = false }
        KeyStub.made = { [weak self] window in
            guard let self, let controller = window.windowController as? EditorWindowController else { return }
            self.keys.append(self.title(controller))
            TabGroup.windowBecameKey(controller)	// 単体テストの窓口は本当のキーにならない（知らせが来ない）
        }
    }
    /// 入力先にした窓口
    private var keys: [String] = []

    private func title(_ c: EditorWindowController?) -> String { (c?.document as? NSDocument)?.fileURL?.deletingPathExtension().lastPathComponent ?? "-" }
    private func titles(_ ids: [ObjectIdentifier]) -> [String] { TabGroup.controllers(ids).map(title) }
    /// タブの順
    private var order: [String] { titles(TabGroup.model.allByTabOrder) }
    /// 最近手前に来た順（閉じると次に出るもの）
    private var recent: [String] { titles(TabGroup.model.allByRecent) }
    /// 文書の一覧（開いた順：並べて表示、終了したときの「最近使ったファイル」）
    private var all: [String] { EditorWindowController.allControllers.map(title) }
    private var shown: [String] { EditorWindowController.allControllers.filter { $0.window?.isVisible == true }.map(title) }
    /// 重なりの順（手前から）
    private var stack: [String] { NSApp.orderedWindows.filter(\.isVisible).compactMap { $0.windowController as? EditorWindowController }.map(title) }
    private func url(_ name: String) -> URL { workDir.appendingPathComponent("\(name).txt") }
    private func controller(_ name: String) -> EditorWindowController? { (NSDocumentController.shared.document(for: url(name)) as? SakuraDocument)?.editorWindowController }
    private func files(_ names: [String]) throws -> [URL] { try names.map { try write("\($0).txt", "\($0)\n") } }

    private func adopt() {
        for case let document as SakuraDocument in NSDocumentController.shared.documents where !documents.contains(where: { $0 === document }) { documents.append(document) }
    }
    /// 開き終わるまで
    @discardableResult
    private func open(_ urls: [URL], timeout: TimeInterval = 10) -> Bool {
        var done = false
        SequentialOpener.open(urls) { done = true }
        let result = waitUntil(timeout) { done }
        spin(0.15)	// 最後のタブの並べ直し
        adopt()
        XCTAssertEqual(LastWindowCheck.openingCount, 0)
        XCTAssertFalse(SequentialOpener.isRunning)
        return result
    }
    /// 何も開いていないときに実行ループが眠った（画面を描いて、入力を待った）：そのときの窓口の数
    private func sleeps(_ body: () throws -> Void) rethrows -> Set<Int> {
        var counts: Set<Int> = []
        let watcher = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.beforeWaiting.rawValue, true, 0) { _, _ in
            if LastWindowCheck.openingCount <= 1 { counts.insert(EditorWindowController.allControllers.count) }	// 1：まとめて開いている間
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), watcher, .commonModes)
        defer { CFRunLoopRemoveObserver(CFRunLoopGetMain(), watcher, .commonModes) }
        try body()
        return counts
    }

    // MARK: - まとめて表示

    func testTabsAreAddedBehindTheLastFile() throws {
        useTabs()
        _ = try openTabs(["before", "current"])
        let names = (1 ... 8).map { "a\($0)" }, urls = try files(names)
        OrderStub.shown = []
        keys = []
        let counts = sleeps { XCTAssertTrue(open(urls)) }
        XCTAssertTrue(counts.isSuperset(of: 3 ... 10), "一つ開くたびに画面を描く：\(counts.sorted())")
        // 前（一つずつ出していた）と同じ
        XCTAssertEqual(order, ["before", "current"] + names)
        XCTAssertEqual(all, order, "開いた順")
        XCTAssertEqual(recent, names.reversed() + ["current", "before"])
        XCTAssertEqual(shown, ["a8"])
        XCTAssertEqual(EditorCore.recentFiles.prefix(8).map { ($0.path as NSString).lastPathComponent }, names.reversed().map { "\($0).txt" }, "最近使ったファイル")
        // 途中で出したのは最後のファイルだけ
        XCTAssertEqual(keys, ["a8"])
        XCTAssertEqual(Set(OrderStub.shown.compactMap { $0.window.windowController as? EditorWindowController }.map(title)), ["a8"])
        for name in names.dropLast() {
            let window = try XCTUnwrap(controller(name)?.window as? EditorWindow)
            XCTAssertLessThanOrEqual(window.windowNumber, 0, "\(name)：まだ描かない")
        }
        // 見えているタブバーに全部ある
        XCTAssertEqual(controller("a8")?.tabBarView?.tabs.map(\.title), (["before", "current"] + names).map { "\($0).txt" })
        // 閉じると、一つ前のファイル
        close(try XCTUnwrap(controller("a8")?.document as? SakuraDocument))
        spin(0.05)
        XCTAssertEqual(shown, ["a7"])
        XCTAssertEqual(controller("a7")?.textView.document.text, "a7\n")
        XCTAssertEqual(controller("a7")?.window?.frame, controller("current")?.window?.frame, "グループの位置")
        XCTAssertEqual(messages, [])
    }

    /// 開けないファイル：知らせて、ほかは開く。最後のファイルなら、その前のファイルが手前
    func testFilesThatCannotBeOpened() throws {
        useTabs()
        _ = try openTabs(["current"])
        let urls = try files(["b1", "b2", "b3", "b4"])
        try FileManager.default.removeItem(at: urls[1])
        try FileManager.default.removeItem(at: urls[3])
        let errors = closingModals { XCTAssertTrue(open(urls)) }
        XCTAssertEqual(errors.count, 2, "\(errors)")
        XCTAssertEqual(order, ["current", "b1", "b3"])
        XCTAssertEqual(recent, ["b3", "b1", "current"])
        XCTAssertEqual(shown, ["b3"])
    }

    /// もう開いているファイルが混じっている：二重に開かない。前と同じく、先に順に手前へ出してから（読まなくてよいので）、ほかのファイル
    func testFilesAlreadyOpen() throws {
        useTabs()
        _ = try openTabs(["c2", "c5", "current"])
        _ = try files(["c1", "c3", "c4", "c6", "c7"])
        keys = []
        XCTAssertTrue(open(["c1", "c2", "c3", "c5", "c4"].map(url)))
        XCTAssertEqual(keys, ["c2", "c5", "c4"])
        XCTAssertEqual(order, ["c2", "c5", "current", "c1", "c3", "c4"])
        XCTAssertEqual(recent, ["c4", "c3", "c1", "c5", "c2", "current"])
        XCTAssertEqual(shown, ["c4"])
        XCTAssertTrue(open(["c6", "c7", "c5"].map(url)))
        XCTAssertEqual(order, ["c2", "c5", "current", "c1", "c3", "c4", "c6", "c7"])
        XCTAssertEqual(recent, ["c7", "c6", "c5", "c4", "c3", "c1", "c2", "current"])
        XCTAssertEqual(shown, ["c7"])
        XCTAssertTrue(open(["c1", "c2"].map(url)), "全部開いている")
        XCTAssertEqual(recent.prefix(3), ["c2", "c1", "c7"])
        XCTAssertEqual(shown, ["c2"])
    }

    /// 「オープン後自動実行マクロ」があるとき：前と同じく、一つずつ前に出して動かす
    func testOpenedMacroRunsForEveryFile() throws {
        useTabs()
        _ = try openTabs(["current"])
        restore { MacroCommands.forgetLoaded() }
        let macro = try write("opened.js", "SetCookie('window', 'n', 'ran');")
        set(["Name[011]": "", "File[011]": macro.path, "ReloadWhenExecute[011]": "1", "nMacroOnOpened": "11"], section: "Macro")
        let names = ["d1", "d2", "d3"]
        XCTAssertTrue(open(try files(names)))
        XCTAssertEqual(names.map { controller($0)?.editorDocument.cookie(scope: "window", name: "n") }, ["ran", "ran", "ran"])
        XCTAssertEqual(order, ["current"] + names)
        XCTAssertEqual(recent, names.reversed() + ["current"])
        XCTAssertEqual(shown, ["d3"])
    }

    /// 読むときに失われた文字がある：前と同じく知らせる。終わりは最後のファイルが手前
    func testLostCharactersAreTold() throws {
        var told: [String] = []
        let hook = SakuraDocument.lostSomeMessageHook
        SakuraDocument.lostSomeMessageHook = { told.append(self.title($0.editorWindowController) + (self.keys.last == "e2" ? "（手前）" : "")) }
        restore { SakuraDocument.lostSomeMessageHook = hook }
        for grouping in [true, false] {
            if grouping { useTabs() } else { useWindows() }
            _ = try openTabs(["current"])
            let names = ["current", "e1", "e2", "e3"], urls = try files(Array(names.dropFirst()))
            try (Data([0xFF, 0xFE]) + "途中で切れた UTF-16".data(using: .utf16LittleEndian)!.dropLast()).write(to: urls[1])
            told = []
            keys = []
            XCTAssertTrue(open(urls))
            XCTAssertEqual(told, ["e2（手前）"])
            XCTAssertEqual(keys, ["e3", "e2", "e3"])
            XCTAssertEqual(order, names)
            XCTAssertEqual(recent, names.reversed())
            XCTAssertEqual(shown, grouping ? ["e3"] : names)
            for name in names { close(try XCTUnwrap(controller(name)?.document as? SakuraDocument)) }
        }
    }

    /// 開いている途中で、前に出したファイル・全部の窓口を閉じた：残りの最後のファイルが手前。App は終わらない
    func testClosingTheFrontFileMidway() throws {
        useTabs()
        _ = try openTabs(["current"])
        let names = (1 ... 6).map { "f\($0)" }, urls = try files(names)
        var opened: [String] = []
        SequentialOpener.openOne = { [savedOne] url, display, completion in
            opened.append(url.deletingPathExtension().lastPathComponent + (display ? "*" : ""))
            if opened.count == 4 {	// f6・f1・f2 が開いた後
                for controller in EditorWindowController.allControllers { self.close(controller.document as! SakuraDocument) }
                XCTAssertFalse(LastWindowCheck.shouldTerminate(), "開いている途中")
            }
            savedOne!(url, display, completion)
        }
        XCTAssertTrue(open(urls))
        XCTAssertEqual(opened, ["f6*", "f1", "f2", "f3", "f5*", "f4"], "*：前に出す")
        XCTAssertEqual(order, ["f3", "f4", "f5"])
        XCTAssertEqual(all, order)
        XCTAssertEqual(shown, ["f5"])
    }

    /// 途中でまとめるのをやめた：残りも全部見える
    func testGroupingIsTurnedOffMidway() throws {
        useTabs()
        _ = try openTabs(["current"])
        let names = (1 ... 5).map { "g\($0)" }, urls = try files(names)
        var count = 0
        SequentialOpener.openOne = { [savedOne] url, display, completion in
            count += 1
            if count == 4 {
                self.set(["bDispTabWndMultiWin": "1"])
                Self.tabSettingsChanged()
            }
            savedOne!(url, display, completion)
        }
        XCTAssertTrue(open(urls))
        XCTAssertEqual(order, ["current"] + names)
        XCTAssertEqual(shown.sorted(), ["current"] + names)
    }

    /// 開くのに時間のかかるファイル（iCloud からのダウンロードなど）：待たないで、ほかを先に。あとから開いても、タブの順は同じ
    func testSlowFilesDoNotBlockTheOthers() throws {
        useTabs()
        _ = try openTabs(["current"])
        for slow in ["h2", "h5"] {
            let names = (1 ... 5).map { "h\($0)" }, urls = try files(names)
            var late: (() -> Void)?
            SequentialOpener.openOne = { [savedOne] url, display, completion in
                if url.lastPathComponent == "\(slow).txt" { late = { savedOne!(url, display, completion) } } else { savedOne!(url, display, completion) }
            }
            XCTAssertTrue(open(urls))
            XCTAssertEqual(order, ["current"] + names.filter { $0 != slow })
            XCTAssertEqual(shown, [names.last { $0 != slow }!])
            try XCTUnwrap(late)()
            XCTAssertTrue(waitUntil { controller(slow) != nil })
            spin(0.05)
            adopt()
            XCTAssertEqual(order, ["current"] + names)
            XCTAssertEqual(shown, ["h5"], "最後のファイルが手前")
            for name in names { close(try XCTUnwrap(controller(name)?.document as? SakuraDocument)) }
        }
    }

    /// 常に手前に表示しているグループに足したタブも、常に手前に
    func testTopMostIsInherited() throws {
        useTabs()
        let current = try openTabs(["current"])[0]
        current.setTopMost(1)
        XCTAssertTrue(open(try files(["i1", "i2", "i3"])))
        XCTAssertEqual(["i1", "i2", "i3"].map { controller($0)?.isTopMost }, [true, true, true])
    }

    // MARK: - まとめない

    private func useWindows() {
        useTabs(grouping: false)
        set(["bDispTabWnd": "0"])
        Self.tabSettingsChanged()
    }

    func testWindowsAreAddedBehindTheLastFile() throws {
        useWindows()
        let current = try openTabs(["current"])[0], names = (1 ... 8).map { "j\($0)" }, urls = try files(names)
        keys = []
        let counts = sleeps { XCTAssertTrue(open(urls)) }
        XCTAssertTrue(counts.isSuperset(of: 2 ... 9), "一つ開くたびに画面を描く：\(counts.sorted())")
        XCTAssertEqual(keys, ["j8"], "入力先は最後のファイルのまま")
        XCTAssertEqual(shown, ["current"] + names)
        XCTAssertEqual(stack, names.reversed() + ["current"], "後のファイルほど手前")
        XCTAssertEqual(recent, names.reversed() + ["current"])
        XCTAssertEqual(order, ["current"] + names)
        XCTAssertEqual(EditorCore.recentFiles.prefix(8).map { ($0.path as NSString).lastPathComponent }, names.reversed().map { "\($0).txt" })
        XCTAssertEqual(Set(names.compactMap { controller($0)?.window?.frame }), [current.window!.frame])
        // 途中で最後のファイルを Dock にしまった：残りはふつうに手前へ
        keys = []
        let more = try files(["o1", "o2", "o3"])
        SequentialOpener.openOne = { [savedOne] url, display, completion in
            if url.lastPathComponent == "o2.txt" { self.controller("o3")?.window?.orderOut(nil) }
            savedOne!(url, display, completion)
        }
        XCTAssertTrue(open(more))
        XCTAssertEqual(keys, ["o3", "o2"])
        XCTAssertEqual(stack.prefix(3), ["o2", "o1", "j8"])
    }

    /// 一つずつ手前に出さなければならないとき（オープン後自動実行マクロ・macOS のタブになるフルスクリーン）は、前と同じく順に
    func testFullScreenWindowsAreShownInOrder() throws {
        useWindows()
        let current = try openTabs(["current"])[0], names = (1 ... 3).map { "p\($0)" }, urls = try files(names)
        restore { WindowStub.reset() }
        WindowStub.fullScreen = [current.window!]
        var opened: [String] = []
        SequentialOpener.openOne = { [savedOne] url, display, completion in
            opened.append(url.deletingPathExtension().lastPathComponent + (display ? "*" : ""))
            savedOne!(url, display, completion)
        }
        XCTAssertTrue(open(urls))
        XCTAssertEqual(opened, ["p1*", "p2*", "p3*"])
        XCTAssertEqual(recent, ["p3", "p2", "p1", "current"])
        XCTAssertEqual(order, ["current"] + names)
    }

    // MARK: - 使う所

    /// ドロップ：変更がなく読み込んでいない窓口には最初のファイル。ほかは新しい窓口に
    func testDroppingFilesOnAnUntitledWindow() throws {
        useTabs()
        let (document, view) = try untitled()
        let names = (1 ... 4).map { "k\($0)" }, urls = try files(names)
        ActivateStub.run { view.openDroppedFiles(urls) }
        XCTAssertTrue(waitUntil { !SequentialOpener.isRunning })
        spin(0.05)
        adopt()
        XCTAssertEqual(document.fileURL?.lastPathComponent, "k1.txt")
        XCTAssertEqual(order, names)
        XCTAssertEqual(shown, ["k4"])
        // 一度にドロップ可能なファイル数
        set(["nDropFileNumMax": "2"])
        let more = try files(["l1", "l2", "l3"])
        ActivateStub.run { controller("k4")!.textView.openDroppedFiles(more) }
        XCTAssertTrue(waitUntil { !SequentialOpener.isRunning })
        spin(0.05)
        adopt()
        XCTAssertEqual(order, names + ["l1", "l2"])
    }

    /// 「開く」・「閉じて開く」でいくつも選んだ
    func testOpenPanelWithManyFiles() throws {
        useTabs()
        let (document, _) = try untitled(), names = (1 ... 4).map { "m\($0)" }
        (NSDocumentController.shared as? SakuraDocumentController)?.openChosenFiles(try files(names), from: document, viewMode: true)
        XCTAssertTrue(waitUntil { !SequentialOpener.isRunning })
        spin(0.05)
        adopt()
        XCTAssertEqual(document.fileURL?.lastPathComponent, "m1.txt")
        XCTAssertEqual(order, names)
        XCTAssertEqual(shown, ["m4"])
        XCTAssertEqual(names.map { controller($0)?.editorDocument.viewMode }, [true, true, true, true])
        XCTAssertEqual(SakuraDocument.requestedViewModes, [])
        let next = ["n1", "n2", "n3"]
        try XCTUnwrap(controller("m4")?.document as? SakuraDocument).closeAndOpenChosen(try files(next), confirmed: controller("m4")!.editorDocument.changeCount)
        XCTAssertTrue(waitUntil { !SequentialOpener.isRunning })
        spin(0.05)
        adopt()
        XCTAssertEqual(order, ["m1", "m2", "m3"] + next)
        XCTAssertEqual(shown, ["n3"])
    }
}

/// makeKeyAndOrderFront（NSWindow のほう）で手前に出した窓口
private enum KeyStub {
    static var made: (NSWindow) -> Void = { _ in }
    static var isOn = false {
        didSet {
            guard isOn != oldValue else { return }
            method_exchangeImplementations(class_getInstanceMethod(NSWindow.self, #selector(NSWindow.makeKeyAndOrderFront(_:)))!,
                                           class_getInstanceMethod(NSWindow.self, #selector(NSWindow.sequential_makeKeyAndOrderFront(_:)))!)
        }
    }
}

private extension NSWindow {
    @objc dynamic func sequential_makeKeyAndOrderFront(_ sender: Any?) {
        sequential_makeKeyAndOrderFront(sender)
        KeyStub.made(self)
    }
}
