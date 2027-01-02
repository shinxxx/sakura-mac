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
    /// 開くように頼んだファイル。*：手前に出す
    private var requested: [String] = []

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

    /// 足したタブを、同じファイルをもう一度開いて手前に出す：新しい窓口の扱い（いちばん右のタブに・前回が最大化なら最大化）はしない
    func testOpeningAnAddedTabAgain() throws {
        useTabs()
        _ = try openTabs(["current"])
        XCTAssertTrue(open(try files(["o1", "o2", "o3"])))
        let frame = try XCTUnwrap(controller("o3")?.window).frame, enabled = WindowSizeMemory.isEnabled
        restore { WindowSizeMemory.isEnabled = enabled }
        WindowSizeMemory.isEnabled = true
        set(["bSaveWindowSize": "2", "nWinSizeType": "2"], section: "Common")
        XCTAssertTrue(open([url("o1")]))
        XCTAssertEqual(shown, ["o1"])
        XCTAssertEqual(controller("o1")?.window?.frame, frame)
        XCTAssertEqual(order, ["current", "o1", "o2", "o3"])
        XCTAssertEqual(recent, ["o1", "o3", "o2", "current"])
    }

    /// 終わって開き直すと戻るように、足したタブも App の状態に残す（HiddenTabs）。足した後に何もしないで終わっても
    func testAddedTabsAreRecorded() throws {
        useTabs()
        _ = try openTabs(["current"])
        let record = HiddenTabs.record
        var recorded: [String] = []
        HiddenTabs.record = { recorded = TabGroup.hiddenFilePaths.map { (($0 as NSString).lastPathComponent as NSString).deletingPathExtension } }
        restore { HiddenTabs.record = record }
        XCTAssertTrue(open(try files(["rr1", "rr2", "rr3"])))
        XCTAssertEqual(recorded, ["current", "rr1", "rr2"])
    }

    /// 「起動時の IME」は、手前に出すファイルでだけ：後から足すファイルのたびに、打っている途中の入力法を替えない
    func testStartupImeIsForTheFrontFileOnly() throws {
        var count = 0
        for grouping in [true, false] {
            if grouping { useTabs() } else { useWindows() }
            setType(try openTabs(["current"])[0].textView, ["nImeState": "1"])	// 常に ON
            EditorTextView.selectImeTarget = { _ in count += 1 }
            count = 0
            let names = ["im1", "im2", "im3"]
            XCTAssertTrue(open(try files(names)))
            XCTAssertEqual(count, 1)
            for name in ["current"] + names { close(try XCTUnwrap(controller(name)?.document as? SakuraDocument)) }
        }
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
        recordArrival()
        XCTAssertTrue(open(try files(names)))
        XCTAssertEqual(names.map { controller($0)?.editorDocument.cookie(scope: "window", name: "n") }, ["ran", "ran", "ran"])
        XCTAssertEqual(order, ["current"] + names)
        XCTAssertEqual(recent, arrived.reversed() + ["current"])
        XCTAssertEqual(shown, Array(arrived.suffix(1)))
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
        var opened: [String] = [], closed: [EditorWindowController] = []
        SequentialOpener.openOne = { [savedOne] url, display, completion in
            opened.append(url.deletingPathExtension().lastPathComponent + (display ? "*" : ""))
            if opened.count == 4 {	// f6・f1・f2 が開いた後
                closed = EditorWindowController.allControllers	// 閉じた窓口が、まだなくなっていない
                for controller in EditorWindowController.allControllers { self.close(controller.document as! SakuraDocument) }
                XCTAssertFalse(LastWindowCheck.shouldTerminate(), "開いている途中")
            }
            savedOne!(url, display, completion)
        }
        XCTAssertTrue(open(urls))
        XCTAssertEqual(opened, ["f6*", "f1", "f2", "f3", "f5*", "f4"], "*：前に出す")
        XCTAssertEqual(order, ["f3", "f4", "f5"])
        XCTAssertEqual(all, order)
        XCTAssertEqual(NSDocumentController.shared.documents.compactMap { $0.fileURL?.lastPathComponent }, ["f3.txt", "f4.txt", "f5.txt"], "閉じた文書は戻さない")
        XCTAssertEqual(shown, ["f5"])
        XCTAssertEqual(closed.count, 4)
    }

    /// names のうち、at を開き始めるところ（まだ読んでいない）で body
    private func whileOpening(_ at: String, _ body: @escaping () -> Void) {
        SequentialOpener.openOne = { [savedOne] url, display, completion in
            self.requested.append(url.deletingPathExtension().lastPathComponent + (display ? "*" : ""))
            if url.lastPathComponent == "\(at).txt" { body() }
            savedOne!(url, display, completion)
        }
    }

    /// 手前に出すファイルを一度に頼んだとき、macOS が開いた順。頼んだ順とは限らない（GitHub の macOS 15 で、3 つ目が 2 つ目より先に開いた）
    private var arrived: [String] = []
    /// late：ほかが全部開いてから開くファイル
    private func recordArrival(late: String? = nil) {
        arrived = []
        var held: (() -> Void)?
        SequentialOpener.openOne = { [savedOne] url, display, completion in
            let name = url.deletingPathExtension().lastPathComponent
            self.requested.append(name + (display ? "*" : ""))
            let open = {
                savedOne!(url, display) { document, alreadyOpen, error in
                    self.arrived.append(name)
                    completion(document, alreadyOpen, error)
                    guard self.arrived.count == self.requested.count - 1 else { return }
                    held?()
                    held = nil
                }
            }
            if name == late { held = open } else { open() }
        }
    }

    /// 開いている途中で、ほかの窓口に移って、手前に出したファイルを閉じた：移った先から引き離さない。残りは同じグループの隠れたタブ・後ろの窓口に
    func testClosingTheFrontFileWhileUsingAnotherWindow() throws {
        for grouping in [true, false] {
            if grouping { useTabs() } else { useWindows() }
            let current = try openTabs(["other", "current"])[1]
            let names = (1 ... 6).map { "q\($0)" }, urls = try files(names)
            (requested, keys) = ([], [])
            whileOpening("q2") { TabGroup.activate(ObjectIdentifier(current)) }
            let two = SequentialOpener.openOne
            SequentialOpener.openOne = { url, display, completion in
                if url.lastPathComponent == "q4.txt" { self.close(self.controller("q6")!.document as! SakuraDocument) }
                two(url, display, completion)
            }
            XCTAssertTrue(open(urls))
            XCTAssertEqual(requested, ["q6*", "q1", "q2", "q3", "q4", "q5"], "*：前に出す")
            XCTAssertEqual(keys, ["q6", "current"])
            XCTAssertEqual(order, ["other", "current", "q1", "q2", "q3", "q4", "q5"])
            XCTAssertEqual(shown, grouping ? ["current"] : order)
            XCTAssertEqual(stack.first, "current")
            XCTAssertEqual(recent.first, "current")
            XCTAssertEqual(recent.last, "other")
            SequentialOpener.openOne = savedOne
            for name in order { close(try XCTUnwrap(controller(name)?.document as? SakuraDocument)) }
        }
    }

    /// 途中でほかの窓口に移った後で、読むときに文字が失われたファイル：知らせたら、最後のファイルではなく、移った先へ戻る。
    /// 移った先が別のグループでも、ファイルは初めのグループに入る
    func testLostCharactersWhileUsingAnotherWindow() throws {
        let hook = SakuraDocument.lostSomeMessageHook
        var told = 0
        SakuraDocument.lostSomeMessageHook = { _ in told += 1 }
        restore { SakuraDocument.lostSomeMessageHook = hook }
        for grouping in [true, false] {
            if grouping { useTabs() } else { useWindows() }
            let tabs = try openTabs(["other", "current"])
            TabGroup.separate(tabs[0])
            bringToFront(tabs[1])
            let names = (1 ... 5).map { "r\($0)" }, urls = try files(names)
            try (Data([0xFF, 0xFE]) + "途中で切れた UTF-16".data(using: .utf16LittleEndian)!.dropLast()).write(to: urls[2])
            (told, keys) = (0, [])
            whileOpening("r2") { tabs[0].window?.makeKeyAndOrderFront(nil) }
            XCTAssertTrue(open(urls))
            XCTAssertEqual(told, 1)
            XCTAssertEqual(keys, ["r5", "other", "r3"] + (grouping ? ["r5"] : []) + ["other"], "グループの中で見せるのは最後のファイル")
            XCTAssertEqual(stack.first, "other")
            if !grouping { XCTAssertEqual(stack, ["other", "r5", "r4", "r3", "r2", "r1", "current"], "知らせがないときと同じ順") }
            if grouping {
                XCTAssertEqual(shown.sorted(), ["other", "r5"].sorted(), "それぞれのグループに一つ")
                XCTAssertEqual(Set((["current"] + names).map { controller($0).flatMap(TabGroup.group) }).count, 1)
                XCTAssertNotEqual(controller("r3").flatMap(TabGroup.group), TabGroup.group(of: tabs[0]))
            }
            SequentialOpener.openOne = savedOne
            for name in ["other", "current"] + names { close(try XCTUnwrap(controller(name)?.document as? SakuraDocument)) }
        }
    }

    /// 検索ダイアログなどで打っている間に、読むときに文字が失われたファイル：知らせたら、またそこで打てる。
    /// まとめないときは、知らせる窓口もほかと同じくデスクトップに出す（フルスクリーンのタブにならない）
    func testLostCharactersWhileUsingADialog() throws {
        final class Dialog: NSPanel {
            var made = 0
            override func makeKey() { made += 1 }
        }
        let hook = SakuraDocument.lostSomeMessageHook
        var onDesktop: [Bool?] = []
        SakuraDocument.lostSomeMessageHook = { onDesktop.append($0.editorWindowController?.window?.collectionBehavior.contains(.fullScreenNone)) }
        restore { SakuraDocument.lostSomeMessageHook = hook }
        restore { AppKeyStub.window = nil }
        for grouping in [true, false] {
            if grouping { useTabs() } else { useWindows() }
            _ = try openTabs(["current"])
            let names = (1 ... 3).map { "ld\($0)" }, urls = try files(names)
            try (Data([0xFF, 0xFE]) + "途中で切れた UTF-16".data(using: .utf16LittleEndian)!.dropLast()).write(to: urls[1])
            let dialog = Dialog(contentRect: NSRect(x: 0, y: 0, width: 200, height: 100), styleMask: [.titled], backing: .buffered, defer: true)
            dialog.isReleasedWhenClosed = false
            defer { dialog.close() }
            onDesktop = []
            whileOpening("ld2") {
                dialog.orderFront(nil)
                AppKeyStub.window = dialog
            }
            XCTAssertTrue(open(urls))
            XCTAssertEqual(onDesktop, [!grouping])
            XCTAssertEqual(dialog.made, 1)
            AppKeyStub.window = nil
            SequentialOpener.openOne = savedOne
            for name in ["current"] + names { close(try XCTUnwrap(controller(name)?.document as? SakuraDocument)) }
        }
    }

    /// 途中で「すべて閉じる」・「このタブ以外を閉じる」・「左（右）をすべて閉じる」：まだ開いていないファイルも、先に全部開いていたら閉じるものは開かない
    func testClosingManyMidway() throws {
        typealias Code = EditorTextView.TabCommandCode
        let names = (1 ... 6).map { "z\($0)" }
        for grouping in [true, false] {
            for (code, from, left) in [(Code.winCloseAll, "z6", []), (Code.winCloseAll, "current", []), (Code.tabCloseOther, "z6", ["z6"]), (Code.tabCloseOther, "current", ["current"]),
                                       (Code.tabCloseLeft, "z6", ["z6"]), (Code.tabCloseLeft, "z2", ["z2", "z3", "z4", "z5", "z6"]), (Code.tabCloseLeft, "current", ["current"] + names),
                                       (Code.tabCloseRight, "z6", ["other", "current"] + names), (Code.tabCloseRight, "z2", ["other", "current", "z1", "z2"]), (Code.tabCloseRight, "current", ["other", "current"])] {
                useTabs(grouping: grouping)
                _ = try openTabs(["other", "current"])
                let urls = try files(names), what = "\(grouping ? "まとめる" : "まとめない") \(code) \(from)"
                requested = []
                whileOpening("z4") {
                    TabGroup.activate(ObjectIdentifier(self.controller(from)!))
                    CommandTable.perform(code, from: self.controller(from)!.textView)
                }
                XCTAssertTrue(open(urls), what)
                spin(0.1)
                XCTAssertEqual(order, left, what)
                XCTAssertEqual(all.sorted(), left.sorted(), "\(what)：読んでいる途中だったものも残っていない")
                XCTAssertEqual(requested.last, left.contains("z5") ? "z5" : "z4", what)
                SequentialOpener.openOne = savedOne
                for name in order { close(try XCTUnwrap(controller(name)?.document as? SakuraDocument)) }
            }
        }
    }

    /// 左にある窓口はまだ一つもないときに「左をすべて閉じる」：これから開くものは、もう開かない
    func testClosingTheLeftBeforeAnythingIsThere() throws {
        useTabs()
        let names = (1 ... 4).map { "ee\($0)" }, urls = try files(names)
        whileOpening("ee1") { CommandTable.perform(EditorTextView.TabCommandCode.tabCloseLeft, from: self.controller("ee4")!.textView) }
        XCTAssertTrue(open(urls))
        XCTAssertEqual(requested, ["ee4*", "ee1"])
        XCTAssertEqual(all, ["ee4"])
    }

    /// App を隠している間に読み終わって、出すのを待っているファイル。「編集の全終了」が、保存の確認の前にそれを閉じていた：
    /// 「キャンセル」の後で、閉じた文書の窓口を出さない。残りは続けて開く
    func testFileWaitingToBeShownIsClosedWithTheOthers() throws {
        useWindows()
        let question = SakuraDocument.viewModeCloseQuestion, hidden = TabGroup.isAppHidden
        restore {
            SakuraDocument.viewModeCloseQuestion = question
            TabGroup.isAppHidden = hidden
        }
        let names = (1 ... 4).map { "ff\($0)" }, urls = try files(names)
        whileOpening("ff2") { TabGroup.isAppHidden = { true } }
        var done = false, answers: [(NSApplication.ModalResponse) -> Void] = []
        SakuraDocument.viewModeCloseQuestion = { _, _, answer in answers.append(answer) }
        SequentialOpener.open(urls) { done = true }
        let waiting = { NSDocumentController.shared.document(for: urls[1]) as? SakuraDocument }
        XCTAssertTrue(waitUntil(10) { waiting() != nil })
        spin(0.4)
        XCTAssertNil(controller("ff2"))
        let front = try XCTUnwrap(controller("ff4"))
        front.textView.insertText("x", replacementRange: NSRange(location: NSNotFound, length: 0))
        front.textView.document.viewMode = true
        CommandTable.perform(30194, from: front.textView)	// F_EXITALLEDITORS
        XCTAssertTrue(waitUntil(10) { !answers.isEmpty })
        let isClosed = waiting() == nil
        answers.first?(.alertThirdButtonReturn)	// キャンセル
        TabGroup.isAppHidden = hidden
        XCTAssertTrue(waitUntil(10) { done })
        adopt()
        XCTAssertEqual(all.contains("ff2"), !isClosed)
        XCTAssertEqual(shown.sorted(), all.sorted(), "窓口だけ残っていない")
        XCTAssertEqual(order.suffix(2), ["ff3", "ff4"])
        XCTAssertEqual(NSApp.windows.filter { $0.isVisible && $0 is EditorWindow }.count, all.count)
    }

    /// 別のグループをまとめて閉じても、開いている途中のファイルには関係がない。「編集の全終了」なら全部
    func testClosingAnotherGroupMidway() throws {
        useTabs()
        let closeAll = EditorTextView.closeAllDocuments
        restore { EditorTextView.closeAllDocuments = closeAll }
        for exits in [false, true] {
            let other = try openTabs(["current", "other"])[1]
            TabGroup.separate(other)
            bringToFront(try XCTUnwrap(controller("current")))
            let names = (1 ... 5).map { "y\($0)" }, urls = try files(names)
            requested = []
            whileOpening("y3") { CommandTable.perform(exits ? 30194 : EditorTextView.TabCommandCode.winCloseAll, from: other.textView) }	// 30194：F_EXITALLEDITORS
            XCTAssertTrue(open(urls))
            spin(0.1)
            XCTAssertEqual(requested, ["y5*", "y1", "y2", "y3"] + (exits ? [] : ["y4"]))
            XCTAssertEqual(order, exits ? [] : ["current"] + names)
            SequentialOpener.openOne = savedOne
            for name in order { close(try XCTUnwrap(controller(name)?.document as? SakuraDocument)) }
        }
    }

    /// 次のファイルを頼む前に閉じ始めた：答えるまでは頼みもしない（大きいファイルなら、保存の確認の上に進み具合の窓口が出る）
    func testNothingIsReadWhileAsking() throws {
        useTabs()
        _ = try openTabs(["current"])
        let names = (1 ... 5).map { "nn\($0)" }, urls = try files(names), record = HiddenTabs.record
        restore { HiddenTabs.record = record }
        var end: ((Bool) -> Void)?, done = false
        HiddenTabs.record = {	// nn2 を足したところ
            if end == nil, self.controller("nn2")?.document != nil { end = SequentialOpener.willClose(nil, from: nil) }
        }
        requested = []
        whileOpening("") {}
        SequentialOpener.open(urls) { done = true }
        XCTAssertTrue(waitUntil(10) { end != nil })
        spin(0.8)
        XCTAssertEqual(requested, ["nn5*", "nn1", "nn2"])
        end?(false)
        XCTAssertTrue(waitUntil(10) { done })
        spin(0.15)
        adopt()
        XCTAssertEqual(order, ["current"] + names)
    }

    /// まとめて閉じる途中の保存の確認：答えるまで休む。「キャンセル」なら、まだ開いていなかったファイルも続けて開く。
    /// 閉じたのなら、もう開かない：「開く」で選んだ文字コード・「読み取り専用」も残さない（次に Finder から開いたときに使われる）
    func testCancellingToCloseManyMidway() throws {
        let question = SakuraDocument.viewModeCloseQuestion, closeAll = EditorTextView.closeAllDocuments
        restore {
            SakuraDocument.viewModeCloseQuestion = question
            EditorTextView.closeAllDocuments = closeAll
        }
        let names = (1 ... 6).map { "cc\($0)" }, keys = names.map { SakuraDocument.encodingKey(url($0)) }
        for grouping in [true, false] {
            for command in ["すべて閉じる", "左をすべて閉じる", "編集の全終了", "設定のインポート"] {
                for cancels in [true, false] {
                    useTabs(grouping: grouping)
                    _ = try openTabs(["other", "current"])
                    let urls = try files(names), what = "\(grouping ? "まとめる" : "まとめない") \(command) \(cancels ? "キャンセル" : "いいえ")"
                    SakuraDocument.requestedEncodings[keys[4]] = ECEncodingUTF8
                    SakuraDocument.requestedViewModes.insert(keys[4])
                    var answers: [(NSApplication.ModalResponse) -> Void] = [], importing: Bool?
                    SakuraDocument.viewModeCloseQuestion = { _, _, answer in answers.append(answer) }
                    requested = []
                    whileOpening("cc4") {
                        let front = self.controller("cc6")!, changed = command == "左をすべて閉じる" ? self.controller("cc2")! : front
                        TabGroup.activate(ObjectIdentifier(front))
                        changed.textView.insertText("x", replacementRange: NSRange(location: NSNotFound, length: 0))
                        changed.textView.document.viewMode = true	// ビューモードの確認は差し替えられる
                        switch command {
                        case "すべて閉じる": CommandTable.perform(EditorTextView.TabCommandCode.winCloseAll, from: front.textView)
                        case "左をすべて閉じる": CommandTable.perform(EditorTextView.TabCommandCode.tabCloseLeft, from: front.textView)
                        case "編集の全終了": CommandTable.perform(30194, from: front.textView)	// F_EXITALLEDITORS
                        default: SettingsImporter.closeAllDocuments { importing = $0 }
                        }
                    }
                    var done = false
                    SequentialOpener.open(urls) { done = true }
                    XCTAssertTrue(waitUntil(10) { !answers.isEmpty }, what)
                    spin(0.8)
                    XCTAssertEqual(requested, ["cc6*", "cc1", "cc2", "cc3", "cc4"], "\(what)：答えるまで休む")
                    XCTAssertNil(controller("cc4"), what)
                    XCTAssertFalse(done, what)
                    XCTAssertEqual(answers.count, 1, what)
                    answers.first?(cancels ? .alertThirdButtonReturn : .alertSecondButtonReturn)
                    XCTAssertTrue(waitUntil(10) { done }, what)
                    spin(0.15)
                    adopt()
                    if cancels {
                        XCTAssertEqual(requested.last, "cc5", what)
                        XCTAssertEqual(order.suffix(3), ["cc4", "cc5", "cc6"], what)
                        XCTAssertEqual(order.sorted(), all.sorted(), what)
                        XCTAssertEqual(controller("cc5")?.textView.document.viewMode, true, "\(what)：「開く」で選んだとおりに")
                    } else {
                        XCTAssertEqual(order, command == "左をすべて閉じる" ? ["cc6"] : [], what)
                        XCTAssertEqual(all, order, "\(what)：読んでいる途中だったものも残っていない")
                        XCTAssertEqual(requested.last, "cc4", what)
                    }
                    XCTAssertEqual(importing, command == "設定のインポート" ? !cancels : nil, what)
                    XCTAssertNil(SakuraDocument.requestedEncodings[keys[4]], what)
                    XCTAssertFalse(SakuraDocument.requestedViewModes.contains(keys[4]), what)
                    XCTAssertFalse(TabGroup.suppressRetainEmpty, what)
                    SequentialOpener.openOne = savedOne
                    for case let document as SakuraDocument in NSDocumentController.shared.documents { close(document) }
                }
            }
        }
    }

    /// 保存の確認が出たのは、手前に出したファイルではない窓口：手前のファイルはもう閉じている。「キャンセル」の後は、その窓口から引き離さない
    func testCancellingKeepsTheWindowThatAsked() throws {
        let question = SakuraDocument.viewModeCloseQuestion, closeAll = EditorTextView.closeAllDocuments
        restore {
            SakuraDocument.viewModeCloseQuestion = question
            EditorTextView.closeAllDocuments = closeAll
        }
        let names = (1 ... 6).map { "jj\($0)" }
        for grouping in [true, false] {
            for command in ["すべて閉じる", "このタブ以外を閉じる", "編集の全終了"] {
                useTabs(grouping: grouping)
                _ = try openTabs(["other", "current"])
                let urls = try files(names), what = "\(grouping ? "まとめる" : "まとめない") \(command)"
                var answers: [(NSApplication.ModalResponse) -> Void] = []
                SakuraDocument.viewModeCloseQuestion = { document, _, answer in
                    XCTAssertEqual(self.title(document.editorWindowController), "other", what)
                    answers.append(answer)
                }
                requested = []
                whileOpening("jj4") {
                    let other = self.controller("other")!, from = self.controller(command == "このタブ以外を閉じる" ? "current" : "jj6")!
                    other.textView.insertText("x", replacementRange: NSRange(location: NSNotFound, length: 0))
                    other.textView.document.viewMode = true
                    TabGroup.activate(ObjectIdentifier(from))
                    CommandTable.perform(command == "すべて閉じる" ? EditorTextView.TabCommandCode.winCloseAll : command == "編集の全終了" ? 30194 : EditorTextView.TabCommandCode.tabCloseOther,
                                         from: from.textView)
                }
                var done = false
                SequentialOpener.open(urls) { done = true }
                XCTAssertTrue(waitUntil(10) { !answers.isEmpty }, what)
                TabGroup.activate(ObjectIdentifier(controller("other")!))	// 確認はこの窓口に出ている
                keys = []
                answers.first?(.alertThirdButtonReturn)	// キャンセル
                XCTAssertTrue(waitUntil(10) { done }, what)
                spin(0.15)
                adopt()
                XCTAssertEqual(keys.filter { $0 != "other" }, [], "\(what)：入力先は替わらない")
                XCTAssertEqual(requested, ["jj6*", "jj1", "jj2", "jj3", "jj4", "jj5"], "\(what)：残りは後ろに")
                XCTAssertEqual(stack.first, "other", what)
                XCTAssertEqual(recent.first, "other", what)
                XCTAssertEqual(order.filter { ["jj4", "jj5"].contains($0) }, ["jj4", "jj5"], what)
                XCTAssertEqual(shown.sorted(), grouping ? ["other"] : order.sorted(), what)
                SequentialOpener.openOne = savedOne
                for case let document as SakuraDocument in NSDocumentController.shared.documents { close(document) }
            }
        }
    }

    /// まとめて閉じている間に開いた文書に、もう文字を打っていた：黙って閉じない
    func testTypingWhileClosingMany() throws {
        useTabs()
        _ = try openTabs(["current"])
        let urls = try files(["dd1", "dd2"])
        var ended: ((Bool) -> Void)?
        SequentialOpener.openOne = { [savedOne] url, display, completion in
            guard url.lastPathComponent == "dd2.txt" else { return savedOne!(url, display, completion) }
            ended = SequentialOpener.willClose(nil, from: self.controller("current"))	// まだ何も出ていない
            savedOne!(url, display) { document, alreadyOpen, error in
                completion(document, alreadyOpen, error)
                (document as? SakuraDocument)?.editorWindowController?.textView.insertText("x", replacementRange: NSRange(location: NSNotFound, length: 0))
            }
        }
        var done = false
        SequentialOpener.open(urls) { done = true }
        XCTAssertTrue(waitUntil(10) { self.controller("dd2")?.textView.document.text == "xdd2\n" })
        close(try XCTUnwrap(controller("current")?.document as? SakuraDocument))
        ended?(true)
        XCTAssertTrue(waitUntil(10) { done })
        adopt()
        XCTAssertEqual(all, ["dd2"])
        XCTAssertEqual(order, ["dd2"])
    }

    /// 途中で、手前に出したファイルだけを「新規グループ」に：残りは元のグループに
    func testSeparatingTheFrontFileMidway() throws {
        useTabs()
        _ = try openTabs(["current"])
        let names = (1 ... 6).map { "aa\($0)" }, urls = try files(names)
        whileOpening("aa3") { TabGroup.separate(self.controller("aa6")!) }
        XCTAssertTrue(open(urls))
        let front = try XCTUnwrap(controller("aa6")), rest = try XCTUnwrap(controller("aa1"))
        XCTAssertEqual(TabGroup.controllers(TabGroup.model.tabs(inGroupOf: ObjectIdentifier(front))).map(title), ["aa6"])
        XCTAssertEqual(TabGroup.controllers(TabGroup.model.tabs(inGroupOf: ObjectIdentifier(rest))).map(title), ["current", "aa1", "aa2", "aa3", "aa4", "aa5"])
        XCTAssertEqual(stack.first, "aa6")
        XCTAssertEqual(shown.sorted(), ["aa2", "aa6"], "それぞれのグループに一つ")
        // 元のグループがなくなった：手前のファイルと一緒に
        for name in order { close(try XCTUnwrap(controller(name)?.document as? SakuraDocument)) }
        keys = []
        whileOpening("aa1") { TabGroup.separate(self.controller("aa5")!) }
        XCTAssertTrue(open(Array(urls.prefix(5))))
        XCTAssertEqual(Set(keys), ["aa5"], "入力先は替えない")
        XCTAssertEqual(shown, ["aa5"])
        XCTAssertEqual(TabGroup.controllers(TabGroup.model.tabs(inGroupOf: ObjectIdentifier(try XCTUnwrap(controller("aa5"))))).map(title), ["aa1", "aa2", "aa3", "aa4", "aa5"])
    }

    /// 途中で App を隠した（⌘H）：窓口を出すと App がまた現れるので、出すのを待つ。隠れたままのタブなら待たない
    func testHidingTheAppMidway() throws {
        let hidden = TabGroup.isAppHidden
        restore { TabGroup.isAppHidden = hidden }
        for grouping in [true, false] {
            if grouping { useTabs() } else { useWindows() }
            _ = try openTabs(["current"])
            let names = (1 ... 5).map { "s\($0)" }, urls = try files(names)
            requested = []
            whileOpening("s2") { TabGroup.isAppHidden = { true } }
            var done = false
            SequentialOpener.open(urls) { done = true }
            spin(1.2)
            adopt()
            XCTAssertEqual(done, grouping)
            XCTAssertEqual(requested, ["s5*", "s1", "s2"] + (grouping ? ["s3", "s4"] : []), "待っている間に、次のファイルも読まない")
            if !grouping { XCTAssertEqual(shown, ["current", "s5", "s1"]) }
            TabGroup.isAppHidden = hidden
            XCTAssertTrue(waitUntil(10) { done })
            spin(0.15)
            adopt()
            XCTAssertEqual(order, ["current"] + names)
            XCTAssertEqual(recent, names.reversed() + ["current"])
            XCTAssertEqual(shown, grouping ? ["s5"] : ["current"] + names)
            SequentialOpener.openOne = savedOne
            for name in ["current"] + names { close(try XCTUnwrap(controller(name)?.document as? SakuraDocument)) }
        }
    }

    /// 途中でほかの操作スペース（デスクトップ）へ移った：窓口はそこに出さない。戻ってきたら続ける
    func testVisitingAnotherSpaceMidway() throws {
        useWindows()
        _ = try openTabs(["current"])
        let names = (1 ... 5).map { "t\($0)" }, urls = try files(names)
        restore { WindowStub.reset() }
        whileOpening("t2") { WindowStub.elsewhere = EditorWindowController.allControllers.compactMap(\.window) }
        var done = false
        SequentialOpener.open(urls) { done = true }
        spin(1.2)
        adopt()
        XCTAssertFalse(done)
        XCTAssertEqual(requested, ["t5*", "t1", "t2"])
        XCTAssertEqual(shown, ["current", "t5", "t1"])
        WindowStub.reset()
        XCTAssertTrue(waitUntil(10) { done })
        spin(0.15)
        adopt()
        XCTAssertEqual(order, ["current"] + names)
        XCTAssertEqual(stack, names.reversed() + ["current"])
    }

    /// 開き始めたときに App が隠れている：出てくるまで何も出さない
    func testOpeningWhileTheAppIsHidden() throws {
        let hidden = TabGroup.isAppHidden
        restore { TabGroup.isAppHidden = hidden }
        useTabs()
        _ = try openTabs(["current"])
        let names = (1 ... 3).map { "gg\($0)" }, urls = try files(names)
        whileOpening("") {}
        TabGroup.isAppHidden = { true }
        var done = false
        SequentialOpener.open(urls) { done = true }
        spin(0.8)
        XCTAssertEqual(requested, [])
        TabGroup.isAppHidden = hidden
        XCTAssertTrue(waitUntil(10) { done })
        spin(0.15)
        adopt()
        XCTAssertEqual(requested, ["gg3*", "gg1", "gg2"])
        XCTAssertEqual(shown, ["gg3"])
        XCTAssertEqual(order, ["current"] + names)
    }

    /// フルスクリーンにした最後のファイルから、デスクトップへ戻ってきた：残りはそこに出る（App が手前にある間だけ）
    func testReturningToTheDesktopMidway() throws {
        useWindows()
        _ = try openTabs(["current"])
        let names = (1 ... 4).map { "hh\($0)" }, urls = try files(names)
        restore {
            WindowStub.reset()
            ActiveStub.isActive = nil
        }
        ActiveStub.isActive = false
        whileOpening("hh2") {
            let window = self.controller("hh4")!.window!
            WindowStub.fullScreen = [window]
            WindowStub.elsewhere = [window]
        }
        var done = false
        SequentialOpener.open(urls) { done = true }
        spin(0.8)
        XCTAssertFalse(done, "ほかの App のフルスクリーンかもしれない")
        XCTAssertNil(controller("hh2"))
        ActiveStub.isActive = true
        XCTAssertTrue(waitUntil(10) { done })
        adopt()
        XCTAssertEqual(order, ["current"] + names)
    }

    /// 開けないファイルの知らせも、App を隠している間は待つ
    func testErrorsWaitWhileTheAppIsHidden() throws {
        useTabs()
        _ = try openTabs(["current"])
        let urls = try files(["u1", "u2", "u3"]), hidden = TabGroup.isAppHidden
        try FileManager.default.removeItem(at: urls[1])
        restore { TabGroup.isAppHidden = hidden }
        whileOpening("u2") { TabGroup.isAppHidden = { true } }
        var done = false
        let early = closingModals { SequentialOpener.open(urls) { done = true }; spin(1.2) }
        XCTAssertEqual(early, [])
        XCTAssertFalse(done)
        let errors = closingModals { TabGroup.isAppHidden = hidden; XCTAssertTrue(waitUntil(10) { done }) }
        XCTAssertEqual(errors.count, 1, "\(errors)")
        adopt()
        XCTAssertEqual(order, ["current", "u1", "u3"])
    }

    /// まとめないとき、途中で最後のファイルをフルスクリーンにした：なり終わるまで窓口を出さない（途中で出すと、macOS がやめてしまう）。
    /// ほかは、先に全部開いていたときと同じく、デスクトップの窓口に
    func testEnteringFullScreenMidway() throws {
        useWindows()
        _ = try openTabs(["current"])
        let names = (1 ... 6).map { "v\($0)" }, urls = try files(names), center = NotificationCenter.default
        restore { WindowStub.reset() }
        for (change, end) in [(NSWindow.willEnterFullScreenNotification, NSWindow.didEnterFullScreenNotification), (NSWindow.willExitFullScreenNotification, NSWindow.didExitFullScreenNotification)] {
            var done = false, front: NSWindow?
            requested = []
            whileOpening("v4") {
                front = self.controller("v6")?.window
                if change == NSWindow.willEnterFullScreenNotification { WindowStub.fullScreen = [front!] }
                center.post(name: change, object: front)
            }
            SequentialOpener.open(urls) { done = true }
            spin(1.2)
            adopt()
            XCTAssertFalse(done)
            XCTAssertEqual(requested, ["v6*", "v1", "v2", "v3", "v4"])
            XCTAssertEqual(shown, ["current", "v6", "v1", "v2", "v3"])
            XCTAssertEqual(controller("v3")?.window?.collectionBehavior.contains(.fullScreenNone), false, "後でフルスクリーンにできる")
            center.post(name: end, object: front)
            XCTAssertTrue(waitUntil(1) { controller("v4") != nil }, "すぐ続ける")
            XCTAssertEqual(controller("v4")?.window?.collectionBehavior.contains(.fullScreenNone), true, "出すとき、フルスクリーンにもタブにもしない")
            XCTAssertEqual(controller("v4")?.window?.tabbingMode, .disallowed)
            XCTAssertTrue(waitUntil(10) { done })
            adopt()
            XCTAssertEqual(stack, names.reversed() + ["current"])
            spin(0.6)
            for name in names.dropLast() {
                let window = try XCTUnwrap(controller(name)?.window)
                XCTAssertFalse(window.collectionBehavior.contains(.fullScreenNone), name)
                XCTAssertEqual(window.tabbingMode, .automatic, name)
            }
            SequentialOpener.openOne = savedOne
            for name in names { close(try XCTUnwrap(controller(name)?.document as? SakuraDocument)) }
            WindowStub.reset()
        }
    }

    /// フルスクリーンになれなかった（macOS は終わった知らせを送らない）：いつまでも待たない
    func testFullScreenThatNeverEnds() throws {
        useWindows()
        _ = try openTabs(["current"])
        let names = (1 ... 3).map { "bb\($0)" }
        whileOpening("bb1") { NotificationCenter.default.post(name: NSWindow.willEnterFullScreenNotification, object: self.controller("bb3")?.window) }
        XCTAssertTrue(open(try files(names)))
        XCTAssertEqual(stack, names.reversed() + ["current"])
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

    /// 大きいファイルを読んでいる途中（進捗の小窗口が出ている）：どれだけかかっても、読み終わってから次へ（進捗がいくつも重ならない）
    func testLargeFilesAreReadOneByOne() throws {
        useTabs()
        _ = try openTabs(["current"])
        let names = (1 ... 3).map { "lf\($0)" }
        var during: [String] = []
        whileOpening("lf1") {}
        let ask = SequentialOpener.openOne
        SequentialOpener.openOne = { url, display, completion in
            guard url.lastPathComponent == "lf1.txt" else { return ask(url, display, completion) }
            LongOperationProgress.loadingPaths.insert("lf1")
            Timer.scheduledTimer(withTimeInterval: 1.3, repeats: false) { _ in
                during = self.requested
                LongOperationProgress.loadingPaths.remove("lf1")
                ask(url, display, completion)
            }
        }
        XCTAssertTrue(open(try files(names)))
        XCTAssertEqual(during, ["lf3*"], "待っている間、ほかを頼まない")
        XCTAssertEqual(requested, ["lf3*", "lf1", "lf2"])
        XCTAssertEqual(order, ["current"] + names)
    }

    /// 遅いファイルが二つ：最後のファイルが出た後で、その前のファイルも手前に出てくる。残りは最後のファイルの後ろに（前と同じ順）
    func testTwoSlowFilesAreShown() throws {
        for grouping in [true, false] {
            if grouping { useTabs() } else { useWindows() }
            _ = try openTabs(["current"])
            let names = (1 ... 5).map { "mm\($0)" }, urls = try files(names)
            requested = []
            var late: (() -> Void)?
            SequentialOpener.openOne = { [savedOne] url, display, completion in
                self.requested.append(url.deletingPathExtension().lastPathComponent + (display ? "*" : ""))
                if url.lastPathComponent == "mm5.txt" { return late = { savedOne!(url, display, completion) } }
                if url.lastPathComponent == "mm4.txt" {	// これも手前に出すことにした後で、mm5 が先に、すぐ続いて mm4
                    late?()
                    XCTAssertTrue(self.waitUntil { self.controller("mm5")?.window?.isVisible == true })
                }
                savedOne!(url, display, completion)
            }
            XCTAssertTrue(open(urls))
            XCTAssertEqual(requested, ["mm5*", "mm4*", "mm1", "mm2", "mm3"])
            XCTAssertEqual(order, ["current"] + names)
            XCTAssertEqual(recent, ["mm4", "mm5", "mm3", "mm2", "mm1", "current"])
            if !grouping { XCTAssertEqual(stack, recent) }
            SequentialOpener.openOne = savedOne
            for name in order { close(try XCTUnwrap(controller(name)?.document as? SakuraDocument)) }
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
    }

    /// 途中で最後のファイルを Dock にしまった：閉じたときと同じく、残りの最後のファイルが手前。ほかはその後ろ
    func testMinimizingTheFrontFileMidway() throws {
        useWindows()
        _ = try openTabs(["current"])
        restore { WindowStub.reset() }
        let names = (1 ... 6).map { "o\($0)" }, urls = try files(names)
        keys = []
        whileOpening("o3") {
            let window = self.controller("o6")!.window!
            window.orderOut(nil)
            WindowStub.miniaturized = [window]
        }
        XCTAssertTrue(open(urls))
        XCTAssertEqual(requested, ["o6*", "o1", "o2", "o3", "o5*", "o4"])
        XCTAssertEqual(keys, ["o6", "o3", "o5"])
        XCTAssertEqual(stack, ["o5", "o4", "o3", "o2", "o1", "current"])
        XCTAssertEqual(all, ["current"] + names, "開いた順")
        XCTAssertEqual(EditorCore.recentFiles.prefix(6).map { ($0.path as NSString).lastPathComponent }, names.reversed().map { "\($0).txt" })
    }

    /// まとめないで、どの窓口にもタブバーを出しているとき：後ろに足しても、見えているタブバーに全部ある
    func testTabBarOfTheFrontWindowIsUpdated() throws {
        useTabs(grouping: false)
        _ = try openTabs(["current"])
        let names = (1 ... 8).map { "w\($0)" }
        XCTAssertTrue(open(try files(names)))
        XCTAssertEqual(stack, names.reversed() + ["current"])
        XCTAssertEqual(controller("w8")?.tabBarView?.tabs.map(\.title), (["current"] + names).map { "\($0).txt" })
    }

    /// フルスクリーンで、macOS のタブを使わないとき（システム設定が「しない」・どの窓口にもタブバーを出している）は、前と同じく、一つずつ手前へ。
    /// 一度に頼むので、後から開いたものが手前に来る。どの順に開いても、タブの順は頼んだ順
    func testFullScreenWindowsAreShownInOrder() throws {
        restore {
            WindowStub.reset()
            TabbingStub.preference = nil
        }
        for (showsTabBar, late) in [(false, nil), (true, nil), (false, "p2"), (true, "p2")] as [(Bool, String?)] {
            if showsTabBar { useTabs(grouping: false) } else { useWindows() }
            let current = try openTabs(["current"])[0], names = (1 ... 3).map { "p\($0)" }, urls = try files(names)
            WindowStub.fullScreen = [current.window!]
            TabbingStub.preference = showsTabBar ? .inFullScreen : .manual
            (requested, keys) = ([], [])
            recordArrival(late: late)
            XCTAssertTrue(open(urls))
            XCTAssertEqual(requested, ["p1*", "p2*", "p3*"])
            XCTAssertEqual(arrived.sorted(), names)
            if let late { XCTAssertEqual(arrived.last, late) }
            XCTAssertEqual(keys, arrived, "一つに一回ずつ")
            XCTAssertEqual(recent, arrived.reversed() + ["current"])
            XCTAssertEqual(order, ["current"] + names)
            SequentialOpener.openOne = savedOne
            WindowStub.reset()
            for name in order { close(try XCTUnwrap(controller(name)?.document as? SakuraDocument)) }
        }
    }

    /// macOS のタブになるとき（フルスクリーン・システム設定「書類をタブで開く」が「常に」）：最後のファイルだけを手前に出して、ほかは選ばないで、そのすぐ左のタブに
    /// （1.0.2。前は一つずつ手前に出していて、フルスクリーンで 60 個開くと、12 秒の間、画面もキーも動かなかった）
    func testMacTabsAreAddedWithoutBeingSelected() throws {
        restore {
            WindowStub.reset()
            TabbingStub.preference = nil
        }
        for isFullScreen in [true, false] {
            useWindows()
            let current = try openTabs(["current"])[0], names = (1 ... 5).map { "nn\($0)" }, urls = try files(names)
            TabbingStub.preference = isFullScreen ? .inFullScreen : .always
            if isFullScreen { WindowStub.fullScreen = [current.window!] }
            var separate: NSWindow?
            (requested, keys) = ([], [])
            SequentialOpener.openOne = { [savedOne] url, display, completion in
                self.requested.append(url.deletingPathExtension().lastPathComponent + (display ? "*" : ""))
                savedOne!(url, display) { document, isOpen, error in
                    // macOS が、手前に出した窓口を、見ていた窓口の隣のタブ（フルスクリーンならフルスクリーンの）にする。その代わり（離した窓口は、そのまま手前に来るだけ）
                    if display, let window = (document as? SakuraDocument)?.editorWindowController?.window, window !== separate {
                        if isFullScreen { WindowStub.fullScreen.append(window) }
                        if current.window!.tabbedWindows?.contains(window) != true { current.window!.addTabbedWindow(window, ordered: .above) }
                        window.tabGroup?.selectedWindow = window
                    }
                    completion(document, isOpen, error)
                }
            }
            let counts = sleeps { XCTAssertTrue(open(urls)) }
            XCTAssertTrue(counts.isSuperset(of: 2 ... 6), "一つ開くたびに画面を描く：\(counts.sorted())")
            XCTAssertEqual(requested, ["nn5*", "nn1", "nn2", "nn3", "nn4"])
            XCTAssertEqual(keys, ["nn5"], "入力先は最後のファイルのまま")
            let front = try XCTUnwrap(controller("nn5")?.window)
            XCTAssertEqual(front.tabbedWindows?.map { title($0.windowController as? EditorWindowController) }, ["current"] + names, "macOS のタブの順")
            XCTAssertTrue(front.tabGroup?.selectedWindow === front, "選んでいるタブはそのまま")
            XCTAssertEqual(order, ["current"] + names)
            XCTAssertEqual(all, order, "開いた順")
            XCTAssertEqual(recent, names.reversed() + ["current"])
            // 選ぶと、ふつうのタブと同じ
            let second = try XCTUnwrap(controller("nn2"))
            second.window?.makeKeyAndOrderFront(nil)
            XCTAssertTrue(front.tabGroup?.selectedWindow === second.window)
            XCTAssertEqual(second.textView.document.text, "nn2\n")
            // 同じファイルをもう一度開く：最後のものだけを選ぶ（一つずつ選ぶと、まだ選んだことのないタブのたびに macOS が並べ直して、60 個で 28 秒止まった）
            (requested, keys) = ([], [])
            XCTAssertTrue(open(urls))
            XCTAssertEqual(requested, ["nn1", "nn2", "nn3", "nn4", "nn5*"])
            XCTAssertEqual(keys, ["nn5"])
            XCTAssertTrue(front.tabGroup?.selectedWindow === front)
            XCTAssertEqual(recent, names.reversed() + ["current"], "一つずつ手前に出したときと同じ")
            // 最後のファイルを見ているときに、もう一度：もうキーなので、手前に出しても知らせは来ない
            let made = KeyStub.made
            KeyStub.made = { if $0 !== front { made($0) } }
            (requested, keys) = ([], [])
            XCTAssertTrue(open(urls))
            KeyStub.made = made
            XCTAssertEqual(requested, ["nn1", "nn2", "nn3", "nn4", "nn5*"])
            XCTAssertEqual(keys, [])
            XCTAssertEqual(recent, names.reversed() + ["current"], "見ているファイルが先頭のまま")
            // 順を変えて一部だけと、まだ開いていないファイル
            let more = try files(["nn6", "nn7"])
            (requested, keys) = ([], [])
            XCTAssertTrue(open([urls[3], urls[0], more[0], urls[1], more[1]]))
            XCTAssertEqual(requested, ["nn4", "nn1", "nn2*", "nn7*", "nn6"])
            XCTAssertEqual(keys, ["nn2", "nn7"])
            XCTAssertEqual(recent, ["nn7", "nn6", "nn2", "nn1", "nn4", "nn5", "nn3", "current"])
            XCTAssertEqual(order, ["current"] + names + ["nn6", "nn7"])
            // ほかの窓口にあるファイルは、前と同じく手前に出す
            separate = try XCTUnwrap(controller("nn3")?.window)
            separate?.tabGroup?.removeWindow(separate!)
            (requested, keys) = ([], [])
            XCTAssertTrue(open([urls[0], urls[2], urls[3]]))
            XCTAssertEqual(requested, ["nn1", "nn3*", "nn4*"])
            XCTAssertEqual(keys, ["nn3", "nn4"])
            XCTAssertEqual(recent.prefix(3), ["nn4", "nn3", "nn1"])
            SequentialOpener.openOne = savedOne
            WindowStub.reset()
            TabbingStub.preference = nil
            for name in order { close(try XCTUnwrap(controller(name)?.document as? SakuraDocument)) }
        }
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

    /// ファイルとフォルダーをいくつもドロップして、開いている途中でその窓口を閉じた：フォルダーの「開く」ダイアログも、その後のものも出る
    func testClosingTheWindowThatReceivedTheDrop() throws {
        useTabs()
        let folders = try ["folder1", "folder2"].map { name in
            let url = workDir.appendingPathComponent(name)
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            return url
        }
        let x = try files(["x1", "x2", "x3", "x4", "x5"]), choose = EditorTextView.chooseFilesInFolder
        restore { EditorTextView.chooseFilesInFolder = choose }
        var asked: [String] = []
        weak var view: EditorTextView?
        EditorTextView.chooseFilesInFolder = { folder, completion in
            asked.append(folder.lastPathComponent)
            var left = 60
            Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { timer in
                left -= 1
                guard view == nil || left == 0 else { return }
                timer.invalidate()
                XCTAssertNil(view, "閉じた窓口がなくなった後で選ぶ")
                completion(folder == folders[0] ? [x[2]] : [x[3]])
            }
        }
        try autoreleasepool {
            view = try open("target.txt", "target\n").1
            ActivateStub.run { view?.openDroppedFiles([x[0], x[1], folders[0], folders[1], x[4]]) }
            close(try XCTUnwrap(controller("target")?.document as? SakuraDocument))
            OrderStub.isOn = false	// 記録した窓口を放す
        }
        for _ in 0 ..< 200 where controller("x5") == nil || SequentialOpener.isRunning { autoreleasepool { spin(0.05) } }
        adopt()
        XCTAssertEqual(asked, ["folder1", "folder2"])
        XCTAssertEqual(order, ["x1", "x2", "x3", "x4", "x5"])
    }

    /// 無題の窓口に落としたフォルダー：「開く」で選んだ最初のファイルは、その窓口に読む
    func testFolderDroppedOnTheUntitledWindow() throws {
        useTabs()
        let folder = workDir.appendingPathComponent("folder"), u = try files(["u1", "u2"]), choose = EditorTextView.chooseFilesInFolder
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        restore { EditorTextView.chooseFilesInFolder = choose }
        EditorTextView.chooseFilesInFolder = { _, completion in completion(u) }
        let (document, view) = try untitled()
        ActivateStub.run { view.openDroppedFiles([folder]) }
        XCTAssertTrue(waitUntil { controller("u2") != nil && !SequentialOpener.isRunning })
        spin(0.05)
        adopt()
        XCTAssertEqual(document.fileURL?.lastPathComponent, "u1.txt")
        XCTAssertEqual(order, ["u1", "u2"])
        XCTAssertEqual(shown, ["u2"])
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

    /// 今の窓口に読む最初のファイルが開けなかった：知らせるのは一度だけ（ほかのファイルと一緒に、もう一度は開かない）
    func testFirstChosenFileThatCannotBeOpened() throws {
        useTabs()
        let (document, _) = try untitled(), missing = workDir.appendingPathComponent("missing.txt")
        for (choice, names) in [["v1", "v2"], ["w1", "w2"]].enumerated() {
            let urls = [missing] + (try files(names))
            let errors = closingModals {
                if choice == 0 {
                    (NSDocumentController.shared as? SakuraDocumentController)?.openChosenFiles(urls, from: document)
                } else {
                    document.closeAndOpenChosen(urls, confirmed: document.editor.changeCount)
                }
                XCTAssertTrue(waitUntil { !SequentialOpener.isRunning })
                spin(0.05)
            }
            adopt()
            XCTAssertEqual(errors.count, 1, "\(errors)")
            XCTAssertEqual(shown, [names[1]])
            XCTAssertNil(document.fileURL)
        }
        XCTAssertEqual(order.suffix(4), ["v1", "v2", "w1", "w2"])
        // 「開く」のダイアログが出ている間に、その窓口が閉じた：最初のファイルも新しく開く
        close(document)
        document.closeAndOpenChosen(try files(["x1", "x2"]), confirmed: document.editor.changeCount)
        XCTAssertTrue(waitUntil { !SequentialOpener.isRunning })
        spin(0.05)
        adopt()
        XCTAssertEqual(order.suffix(2), ["x1", "x2"])
        XCTAssertEqual(shown, ["x2"])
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

/// 打っている窓口（NSApp.keyWindow）
private enum AppKeyStub {
    static var window: NSWindow? {
        didSet {
            guard (window == nil) != (oldValue == nil) else { return }
            method_exchangeImplementations(class_getInstanceMethod(NSApplication.self, #selector(getter: NSApplication.keyWindow))!,
                                           class_getInstanceMethod(NSApplication.self, #selector(NSApplication.sequential_keyWindow))!)
        }
    }
}

/// App が手前にあるか（NSApp.isActive）
private enum ActiveStub {
    static var isActive: Bool? {
        didSet {
            guard (isActive == nil) != (oldValue == nil) else { return }
            method_exchangeImplementations(class_getInstanceMethod(NSApplication.self, #selector(getter: NSApplication.isActive))!,
                                           class_getInstanceMethod(NSApplication.self, #selector(NSApplication.sequential_isActive))!)
        }
    }
}

private extension NSApplication {
    @objc dynamic func sequential_isActive() -> Bool { ActiveStub.isActive ?? false }
    @objc dynamic func sequential_keyWindow() -> NSWindow? { AppKeyStub.window }
}

/// macOS の設定「書類をタブで開く」（nil：この Mac の設定のまま）
private enum TabbingStub {
    static var preference: NSWindow.UserTabbingPreference? {
        didSet {
            guard (preference == nil) != (oldValue == nil) else { return }
            method_exchangeImplementations(class_getClassMethod(NSWindow.self, #selector(getter: NSWindow.userTabbingPreference))!,
                                           class_getClassMethod(NSWindow.self, #selector(NSWindow.sequential_userTabbingPreference))!)
        }
    }
}

private extension NSWindow {
    @objc dynamic class func sequential_userTabbingPreference() -> NSWindow.UserTabbingPreference { TabbingStub.preference ?? .inFullScreen }
}
