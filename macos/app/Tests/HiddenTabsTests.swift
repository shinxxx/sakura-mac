// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge
import XCTest

/// macOS の窓口の復元で、まとめて隠れているタブのファイルも戻る（第 9 次全面测试 C49。TabGroups.swift の HiddenTabs）
final class HiddenTabsTests: FullRetest9TestCase {
    override func setUpWithError() throws {
        try super.setUpWithError()
        try XCTSkipUnless(NSDocumentController.shared is SakuraDocumentController, "先にふつうの NSDocumentController が作られている：macos/tools/alone-tests.sh で動かす")
    }
    private func title(_ c: EditorWindowController) -> String { (c.document as? NSDocument)?.fileURL?.lastPathComponent ?? "-" }
    private func order() -> [String] { TabGroup.controllers(TabGroup.model.allByTabOrder).map(title) }

    /// App を終えて（見えていた窓口 shown だけが残る）、macOS がその窓口を戻したところまで。prepare の後で HiddenTabs が残りを開く。
    /// meanwhile：残りを開くより先に来たこと（同時に開いたファイルなど）
    private func restart(showing shown: EditorWindowController?, expecting count: Int, prepare: () throws -> Void = {}, meanwhile: () throws -> Void = {}) throws -> Bool {
        let archiver = NSKeyedArchiver(requiringSecureCoding: true)
        HiddenTabs.encode(with: archiver)
        archiver.finishEncoding()
        OpenFileRecords.save()
        for document in documents where shown == nil || document !== shown?.document { close(document) }
        XCTAssertEqual(order(), shown.map { [title($0)] } ?? [])
        try prepare()
        OpenFileRecords.load()
        HiddenTabs.restore(from: try NSKeyedUnarchiver(forReadingFrom: archiver.encodedData))
        try meanwhile()
        // 最後のファイルを開いた後で、画面を描いてから終わる（waiting が空になる）：遅い機械では、窓口がそろってから 0.1 秒以上かかる
        let done = waitUntil(10) { order().count == count && LastWindowCheck.openingCount == 0 && HiddenTabs.waiting.isEmpty }
        spin(0.1)
        for case let document as SakuraDocument in NSDocumentController.shared.documents where !documents.contains(where: { $0 === document }) { documents.append(document) }
        return done
    }
    /// Finder などからファイルを開いた
    private func open(_ name: String) {
        NSDocumentController.shared.openDocument(withContentsOf: workDir.appendingPathComponent(name), display: true) { _, _, _ in }
    }
    /// 残す記録：見ていたタブより左・右のファイル
    private func recorded() throws -> [[String]] {
        let archiver = NSKeyedArchiver(requiringSecureCoding: true)
        HiddenTabs.encode(with: archiver)
        archiver.finishEncoding()
        let coder = try NSKeyedUnarchiver(forReadingFrom: archiver.encodedData)
        let files = (coder.decodeObject(of: [NSArray.self, NSString.self], forKey: "SakuraHiddenTabs") as? [String] ?? []).map { ($0 as NSString).lastPathComponent }
        let left = coder.decodeInteger(forKey: "SakuraTabsBeforeFront")
        return [Array(files.prefix(left)), Array(files.dropFirst(left))]
    }
    /// 見えている編集画面のファイル
    private var shownFiles: [String] { EditorWindowController.allControllers.filter { $0.window?.isVisible == true }.map(title) }

    func testHiddenTabsAreRestored() throws {
        useTabs()
        let tabs = try openTabs(["r1", "r2", "r3", "r4"])
        let (_, _) = try untitled("名前のない文書")	// ファイルではないタブは対象外
        bringToFront(tabs[2])
        XCTAssertEqual(order(), ["r1.txt", "r2.txt", "r3.txt", "r4.txt", "-"])
        let done = try restart(showing: tabs[2], expecting: 3) {
            try FileManager.default.removeItem(at: workDir.appendingPathComponent("r2.txt"))	// なくなったファイルは飛ばす
        }
        XCTAssertTrue(done, "\(order())")
        XCTAssertEqual(order(), ["r1.txt", "r3.txt", "r4.txt"], "タブの順も同じ")
        XCTAssertEqual(visible(documents.compactMap(\.editorWindowController)).count, 1)
        XCTAssertEqual(tabs[2].window?.isVisible, true, "見ていたタブが手前のまま")
        XCTAssertEqual(messages, [])
    }

    /// 戻している間、隠れているタブは画面に出さない：出すと、そのとき打った字がそのファイルに入る
    func testHiddenTabsAreNeverShownWhileRestoring() throws {
        useTabs()
        let tabs = try openTabs(["q1", "q2", "q3", "q4"])
        bringToFront(tabs[1])
        defer { OrderStub.isOn = false }
        let done = try restart(showing: tabs[1], expecting: 4) { OrderStub.isOn = true }
        XCTAssertTrue(done, "\(order())")
        XCTAssertEqual(OrderStub.shown.compactMap { ($0.window.windowController as? EditorWindowController).map(title) }, [], "出した窓口")
        XCTAssertEqual(order(), ["q1.txt", "q2.txt", "q3.txt", "q4.txt"])
        // 選ぶと、ふつうのタブと同じ
        for controller in EditorWindowController.allControllers {
            bringToFront(controller)
            XCTAssertEqual(shownFiles, [title(controller)])
            XCTAssertEqual((controller.document as? SakuraDocument)?.editor.text, String(title(controller).prefix(2)) + "\n")
        }
    }

    /// 一つ開くたびに、画面を描いて、届いた入力を処理する：前は続けて開いていて、読み込みの途中でしか眠らず（画面の更新は眠る前）、
    /// 200 個あると、打った字が 2 秒以上画面に出なかった
    func testScreenIsUpdatedBetweenTheFiles() throws {
        useTabs()
        let names = (1 ... 8).map { "z\($0)" }, tabs = try openTabs(names)
        bringToFront(tabs[3])
        var seen: Set<Int> = []	// 何も開いていないときに、実行ループが眠った（画面を描くのはその前）：そのときのタブの数
        let watcher = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.beforeWaiting.rawValue, true, 0) { _, _ in
            if LastWindowCheck.openingCount == 0 { seen.insert(EditorWindowController.allControllers.count) }
        }
        defer { CFRunLoopRemoveObserver(CFRunLoopGetMain(), watcher, .commonModes) }
        XCTAssertTrue(try restart(showing: tabs[3], expecting: 8, meanwhile: { CFRunLoopAddObserver(CFRunLoopGetMain(), watcher, .commonModes) }), "\(order())")
        XCTAssertEqual(order(), names.map { "\($0).txt" })
        XCTAssertTrue(seen.isSuperset(of: 2 ... 7), "一つ開くたびに眠る：\(seen.sorted())")
    }

    /// 隠れたまま開いたタブは、選ぶまで描かない（絵のメモリも使わない。200 個で 2.9 GB だった）。選んだら、ふつうのタブと同じ
    func testHiddenTabsAreNotDrawnUntilShown() throws {
        useTabs()
        let tabs = try openTabs(["y1", "y2", "y3"])
        XCTAssertTrue(try restart(showing: tabs[2], expecting: 3), "\(order())")
        spin(0.3)
        let restored = try ["y1.txt", "y2.txt"].map { try XCTUnwrap(document($0)?.editorWindowController?.window as? EditorWindow) }
        for window in restored {
            XCTAssertFalse(window.holdsImages, window.title)
            XCTAssertLessThanOrEqual(window.windowNumber, 0, "画面側の窓口もまだない")
        }
        for window in restored {
            bringToFront(try XCTUnwrap(window.windowController as? EditorWindowController))
            XCTAssertTrue(window.isVisible)
            XCTAssertGreaterThan(window.windowNumber, 0)
            XCTAssertTrue(waitUntil(5) { window.holdsImages }, window.title)
        }
    }

    /// 「最近使ったファイル」（36 個）を、消えない「お気に入り」で埋めて、空きを room 個だけにする：それより多く開いていると入りきらない
    private func fillHistory(room: Int) {
        set(["nMRUArrNum_MAX": "36"])	// 「お気に入り」は、メニューに出す数（既定 15）まで
        restore { EditorCore.clearRecentFiles() }
        EditorCore.clearRecentFiles()
        let history = HistoryList(kind: .file)
        for number in 0 ..< history.arrayCount - room {
            EditorCore.addRecentFile(path: "/fill/\(number)", encoding: 4, typeId: -1, caret: pos(0, 0), viewTopLine: 0, bookmarks: "")
            XCTAssertTrue(history.setFavorite(true, at: 0))
        }
        set(["nMRUArrNum_MAX": "15"])	// 既定に戻す：「お気に入り」でないものは、メニューに出ない所にある
    }
    /// 別に残した、このテストのファイル（残していなければ nil）
    private var savedRecords: [String]? {
        guard let data = try? Data(contentsOf: OpenFileRecords.fileURL) else { return nil }
        let paths = (try? PropertyListSerialization.propertyList(from: data, format: nil) as? [[String: Any]])?.compactMap { $0["path"] as? String }
        return paths?.filter { !$0.hasPrefix("/fill/") }.map { ($0 as NSString).lastPathComponent }.sorted()
    }

    /// 「最近使ったファイル」に入りきらないほど開いていても、カーソルの位置・文字コード・タイプ・ブックマークが戻る：
    /// 前は、一つ戻すたびに、次に戻すファイルが履歴から押し出されて、ほとんどのタブが先頭の行に戻り、選んだ文字コードも忘れた
    func testPlacesAreKeptWhenTheHistoryIsFull() throws {
        useTabs()
        fillHistory(room: 2)
        let names = (1 ... 6).map { "p\($0).txt" }, type = EditorCore.typeIndex(ofExtension: "cpp")
        for (index, name) in names.enumerated() {
            let url = try write(name, "")
            try (Data([0x82, 0xA0, 0x0A]) + Data(lines(300).utf8)).write(to: url)	// 自動では SJIS の「あ」
            SakuraDocument.requestedEncodings[SakuraDocument.encodingKey(url)] = 1252
            let (document, view) = try open(url)
            SakuraDocument.requestedEncodings.removeAll()	// 戻すときは、記録の文字コードで（前回と違うと聞かない。テストでは「いいえ」）
            XCTAssertTrue(document.editor.changeTypeTemporarily(type))
            document.editor.setBookmark(true, line: index + 5)
            view.setCaret(pos(100 + index, 3))
            view.scrollRow(toTop: 90 + index)
        }
        let front = try XCTUnwrap(document("p6.txt")?.editorWindowController), tops = try names.map { try XCTUnwrap(document($0)?.editorWindowController).textView.topVisibleRow }
        XCTAssertGreaterThan(tops[0], 80)
        let gone = try write("p7.txt", "p7\n")
        _ = try open(gone)
        bringToFront(front)
        XCTAssertTrue(try restart(showing: front, expecting: 6, prepare: {
            // 終了した後で消したファイル（履歴からは押し出されている）
            try FileManager.default.removeItem(at: gone)
            EditorCore.removeRecentFile(path: gone.path)
            // 前に起動したとき、p5 を動かして閉じて、その後で落ちた：履歴のほうが新しい
            let p5 = try XCTUnwrap(EditorCore.recentFile(path: workDir.appendingPathComponent("p5.txt").path))
            EditorCore.addRecentFile(path: p5.path, encoding: p5.encoding, typeId: p5.typeId, caret: pos(120, 3), viewTopLine: p5.viewTopLine, bookmarks: p5.bookmarks)
        }, meanwhile: {
            XCTAssertEqual(savedRecords, names + ["p7.txt"], "戻している途中で落ちても、次にまた戻せる")
            // p1 を読んでいる途中で、また終わる
            OpenFileRecords.putBack(workDir.appendingPathComponent("p1.txt").path)
            OpenFileRecords.save()
            XCTAssertEqual(savedRecords, names + ["p7.txt"])
            // 戻している間に、ユーザーが p5 を開いて（前の位置で開く。文字コードは SJIS にした）、別の行へ移って閉じた。その後で履歴から押し出されても、新しいほうを使う
            let (document, view) = try open(workDir.appendingPathComponent("p5.txt"))
            XCTAssertTrue(same(view.caret, pos(120, 3)), "\(view.caret)")
            view.setCaret(pos(200, 0))
            close(document)
        }), "\(order())")
        for (index, name) in names.enumerated() {
            let document = try XCTUnwrap(document(name)), view = try XCTUnwrap(document.editorWindowController?.textView)
            XCTAssertEqual(document.editor.encoding, index == 4 ? 0 : 1252, name)
            XCTAssertEqual(document.editor.typeIndex, type, name)
            XCTAssertTrue(document.editor.isBookmarked(index + 5), name)
            XCTAssertTrue(same(view.caret, index == 4 ? pos(200, 0) : pos(100 + index, 3)), "\(name) \(view.caret)")
            if index != 4 { XCTAssertEqual(view.topVisibleRow, tops[index], name) }
        }
        XCTAssertNil(EditorCore.recentFile(path: gone.path), "開けないものは履歴に入れない（ほかのファイルを押し出さない）")
        try assertOnlyTheHistoryIsUsed("p1.txt")
    }
    /// 戻し終わったら、いつもの通り履歴だけを使う：履歴を消した後は、先頭から開く。入りきるときは別に残さない
    private func assertOnlyTheHistoryIsUsed(_ name: String, line: UInt = #line) throws {
        XCTAssertNil(savedRecords, "この後で文字コードを変えて保存して、落ちても、前の文字コードで開かない", line: line)
        close(try XCTUnwrap(document(name)))
        EditorCore.clearRecentFiles()
        let caret = try open(workDir.appendingPathComponent(name)).1.caret
        XCTAssertTrue(same(caret, pos(0, 0)), "\(caret)", line: line)
        OpenFileRecords.save()
        XCTAssertNil(savedRecords, line: line)
    }

    /// ちょうど入りきっていても、戻す前にほかのファイルを開く（ファイルをダブルクリックして起動した）と、次に戻すファイルが押し出される
    func testPlacesAreKeptWhenAnotherFileIsOpenedAtLaunch() throws {
        useTabs()
        fillHistory(room: 3)
        let tabs = try openTabs(["k1", "k2", "k3"])
        for tab in tabs { tab.textView.setCaret(pos(1, 0)) }
        XCTAssertTrue(try restart(showing: tabs[2], expecting: 3, prepare: { XCTAssertNil(savedRecords) }, meanwhile: {
            for number in 1 ... 3 {
                EditorCore.addRecentFile(path: "/new/\(number)", encoding: 4, typeId: -1, caret: pos(0, 0), viewTopLine: 0, bookmarks: "")
            }
            for name in ["k1.txt", "k2.txt"] { XCTAssertNil(EditorCore.recentFile(path: workDir.appendingPathComponent(name).path)) }
        }), "\(order())")
        XCTAssertEqual(["k1.txt", "k2.txt"].map { document($0)?.editorWindowController?.textView.caret.line }, [1, 1])
    }

    /// 窓口を別々に開いているとき（macOS が全部戻す）も同じ
    func testPlacesOfWindowsAreKeptWhenTheHistoryIsFull() throws {
        useTabs(grouping: false)
        fillHistory(room: 2)
        let names = (1 ... 5).map { "q\($0).txt" }
        for (index, name) in names.enumerated() { try open(name, lines(50)).1.setCaret(pos(20 + index, 3)) }
        OpenFileRecords.save()
        for document in documents { close(document) }
        let (blank, _) = try untitled()
        OpenFileRecords.load()
        OpenFileRecords.save()
        XCTAssertEqual(savedRecords, names, "まだ戻していないうちに終わっても、次にまた戻せる")
        names.dropFirst().forEach { requestReopening($0) }	// macOS は、読み終わるのを待たずに全部頼む
        XCTAssertNil(EditorCore.recentFile(path: workDir.appendingPathComponent("q1.txt").path))
        blank.replace(with: workDir.appendingPathComponent("q1.txt"))	// その間に、ユーザーが無題の窓口に開いた
        XCTAssertTrue(waitUntil(5) { names.allSatisfy { document($0)?.editorWindowController != nil } })
        for (index, name) in names.enumerated() {
            let caret = try XCTUnwrap(document(name)?.editorWindowController).textView.caret
            XCTAssertTrue(same(caret, pos(20 + index, 3)), "\(name) \(caret)")
        }
        XCTAssertTrue(document("q1.txt")?.fileURL?.path.hasPrefix("/private/") == true, "履歴の書き方（/var/…）とは違う")
        XCTAssertTrue(waitUntil(5) { savedRecords == nil })
        try assertOnlyTheHistoryIsUsed("q2.txt")
        fillHistory(room: 2)	// もう一度終わる
        OpenFileRecords.save()
        XCTAssertEqual(savedRecords, names)
    }

    /// 結果を出して終わるコマンドラインの Grep（-GOPT=U）は別のプロセス：使っている App が残した記録と、開いているファイルの書签を捨てない。
    /// ほかのとき（ダイアログを出す Grep など）は、ふつうに使い続ける
    func testGrepFromTheCommandLineKeepsTheRecords() throws {
        useTabs()
        fillHistory(room: 1)
        let names = ["g1.txt", "g2.txt"], path = workDir.appendingPathComponent("g1.txt").path, options = LaunchOptions.current
        restore { LaunchOptions.current = options }
        for (arguments, quits) in [("-GREPMODE -GKEY=x -GOPT=U", true), ("-GREPMODE -GREPDLG -GOPT=U", false), ("-GREPMODE -GKEY=x", false), ("-GOPT=U", false)] {
            for ending in [OpenFileRecords.finish, OpenFileRecords.save] {
                LaunchOptions.current = options
                _ = try openTabs(["g1", "g2"])
                OpenFileRecords.save()
                XCTAssertEqual(savedRecords, names)
                for document in documents { close(document) }
                LaunchOptions.current = CommandLineOptions.parse(arguments.components(separatedBy: " "))
                ending()
                XCTAssertEqual(savedRecords, quits ? names : nil, arguments)
            }
            XCTAssertEqual(BookmarkStore.shared.hasBookmark(forPath: path), quits, arguments)
        }
    }

    /// 沙盒では、前に開いたファイルは書签がないと読めない。書签は「最近使ったファイル」の分（多くて 36 個）しか残していなかったので、
    /// それより多いタブは、終わって開き直すと戻らなかった（テストの App は書签がなくても読めるので、書签があるかで見る。
    /// 本当の沙盒では Retest9FixUITests.testReopeningManyHiddenTabsInTheSandbox）
    func testOpenFilesKeepTheirBookmarks() throws {
        useTabs()
        let names = ["b1", "b2", "b3"], paths = names.map { workDir.appendingPathComponent("\($0).txt").path }
        func kept() -> [String] { zip(names, paths).filter { BookmarkStore.shared.hasBookmark(forPath: $1) }.map(\.0) }
        let tabs = try openTabs(names)
        paths.forEach(EditorCore.removeRecentFile)	// もっと後に開いたファイルに押し出された
        BookmarkStore.shared.pruneToRecentFiles()
        XCTAssertEqual(kept(), names)
        // 戻している途中で終わっても、まだ開いていないものを忘れない。閉じたものは「最近使ったファイル」にあるものだけ（増え続けない）
        for tab in tabs { close(try XCTUnwrap(tab.document as? SakuraDocument)) }
        paths.prefix(2).forEach(EditorCore.removeRecentFile)
        let waiting = HiddenTabs.waiting
        defer { HiddenTabs.waiting = waiting }
        HiddenTabs.waiting = [paths[0]]
        BookmarkStore.shared.pruneToRecentFiles()
        XCTAssertEqual(kept(), ["b1", "b3"])
    }

    /// Finder からいくつものファイルを一度に開くと、AppKit は全部読んでから文書の一覧に入れる：その間に、先に読んだものの書签を捨てない
    func testFilesOpenedTogetherKeepTheirBookmarks() throws {
        useTabs()
        let except = HistoryList(kind: .exceptMRU)	// 「最近使ったファイル」に載せないフォルダー
        XCTAssertTrue(except.appendItem(workDir.path))
        defer { XCTAssertTrue(except.deleteItem(except.findItem(workDir.path))) }
        let files = try (1 ... 4).map { try write("e\($0).txt", "e\n") }
        for file in files { open(file.lastPathComponent) }
        XCTAssertTrue(waitUntil(5) { files.allSatisfy { document($0.lastPathComponent) != nil } && LastWindowCheck.openingCount == 0 })
        spin(0.2)
        for file in files { documents.append(try XCTUnwrap(document(file.lastPathComponent))) }
        XCTAssertNil(EditorCore.recentFile(path: files[0].path))
        func kept() -> [String] { files.filter { BookmarkStore.shared.hasBookmark(forPath: $0.path) }.map(\.lastPathComponent) }
        XCTAssertEqual(kept(), files.map(\.lastPathComponent))
        // 閉じたものは、次にファイルを開いたときに捨てる。ただし、ほかのファイルを開いている途中なら、それが終わってから
        for document in documents { close(document) }
        LastWindowCheck.beginOpening()
        _ = try openTabs(["e5"])
        spin(0.3)
        XCTAssertEqual(kept(), files.map(\.lastPathComponent))
        LastWindowCheck.endOpening()
        XCTAssertTrue(waitUntil { kept().isEmpty }, "\(kept())")
    }

    /// 終了したときのカーソル・スクロールの位置も戻る（ふつうに開いたファイルと同じ）
    func testRestoredTabsKeepTheirPlaceInTheFile() throws {
        useTabs()
        let (_, view) = try open("w1.txt", lines(400)), (front, _) = try open("w2.txt", lines(400))
        view.setCaret(pos(200, 3))
        view.scrollRow(toTop: 185)
        let top = view.topVisibleRow
        XCTAssertGreaterThan(top, 150)
        XCTAssertTrue(try restart(showing: front.editorWindowController, expecting: 2), "\(order())")
        let restored = try XCTUnwrap(document("w1.txt")?.editorWindowController)
        for _ in 0 ..< 2 {	// 出す前・出した後
            XCTAssertTrue(same(restored.textView.caret, pos(200, 3)), "\(restored.textView.caret)")
            XCTAssertEqual(restored.textView.topVisibleRow, top)
            bringToFront(restored)
            spin(0.1)
        }
    }

    /// ファイルをダブルクリックして起動した（復元と同時）：そのファイルが手前のまま。前は、見ていたタブが手前に戻って、開いたファイルは隠れていた
    func testFileOpenedWhileRestoringStaysInFront() throws {
        useTabs()
        let tabs = try openTabs(["s1", "s2", "s3"])
        bringToFront(tabs[1])
        _ = try write("other.txt", "other\n")
        let done = try restart(showing: tabs[1], expecting: 4, meanwhile: { open("other.txt") })
        XCTAssertTrue(done, "\(order())")
        XCTAssertEqual(shownFiles, ["other.txt"])
        XCTAssertEqual(order().filter { $0 != "other.txt" }, ["s1.txt", "s2.txt", "s3.txt"], "ほかのタブの順は同じ \(order())")
        XCTAssertLessThan(try XCTUnwrap(order().firstIndex(of: "s2.txt")), try XCTUnwrap(order().firstIndex(of: "other.txt")), "\(order())")
    }

    /// 隠れているタブのファイルをダブルクリックして起動した：二重に開かないで、そのタブが手前
    func testHiddenTabOpenedWhileRestoringIsShown() throws {
        useTabs()
        let tabs = try openTabs(["t1", "t2", "t3"])
        bringToFront(tabs[0])
        let done = try restart(showing: tabs[0], expecting: 3, meanwhile: { open("t3.txt") })
        XCTAssertTrue(done, "\(order())")
        XCTAssertEqual(shownFiles, ["t3.txt"])
        XCTAssertEqual(order().sorted(), ["t1.txt", "t2.txt", "t3.txt"])
    }

    /// 「外部から起動するときは新しいウインドウで開く」：新しいグループになるのは開いたファイル。隠れているタブは、見ていたタブのグループのまま
    func testNewGroupIsForTheOpenedFile() throws {
        useTabs()
        let tabs = try openTabs(["g1", "g2"])
        let done = try restart(showing: tabs[1], expecting: 2) { TabGroup.model.newGroupForNextWindow = true }
        XCTAssertTrue(done, "\(order())")
        XCTAssertTrue(TabGroup.model.newGroupForNextWindow, "外から開いている途中のファイルのための印")
        TabGroup.model.newGroupForNextWindow = false
        XCTAssertEqual(TabGroup.model.groupsByRecent.count, 1)
        XCTAssertEqual(order(), ["g1.txt", "g2.txt"])
    }

    /// 起動の途中・見ていたファイルをまだ読んでいる（大きいファイルは、読んでいる間もイベントが届く）：終わって窓口が出てから、残りを開く
    func testWaitsForTheFileBeingOpened() throws {
        useTabs()
        let tabs = try openTabs(["f1", "f2", "f3"])
        bringToFront(tabs[1])
        defer { LaunchOptions.isLaunching = false }
        let done = try restart(showing: tabs[1], expecting: 3, meanwhile: {
            LaunchOptions.isLaunching = true
            spin(0.3)
            XCTAssertEqual(order(), ["f2.txt"], "起動の途中")
            LastWindowCheck.beginOpening()
            LaunchOptions.isLaunching = false
            spin(0.3)
            XCTAssertEqual(order(), ["f2.txt"], "読んでいる途中")
            LastWindowCheck.endOpening()
        })
        XCTAssertTrue(done, "\(order())")
        XCTAssertEqual(order(), ["f1.txt", "f2.txt", "f3.txt"])
        XCTAssertEqual(shownFiles, ["f2.txt"])
    }

    /// 戻している途中で終わっても、まだ開いていないタブを忘れない
    func testTabsNotReopenedYetAreNotForgotten() throws {
        useTabs()
        let tabs = try openTabs(["v1", "v2", "v3"])
        bringToFront(tabs[1])
        var early: [[String]]?
        let done = try restart(showing: tabs[1], expecting: 3, meanwhile: { early = try? recorded() })
        XCTAssertTrue(done, "\(order())")
        XCTAssertEqual(early, [["v1.txt"], ["v3.txt"]], "まだ一つも開いていない")
        XCTAssertEqual(try recorded(), [["v1.txt"], ["v3.txt"]])
        XCTAssertEqual(HiddenTabs.waiting, [])
    }

    /// 大きいファイルを読んでいる途中で終了した：App は読み込みを取り消してから終わる。取り消したファイルも記録に残っている
    func testFileBeingReadWhenQuittingIsNotForgotten() throws {
        useTabs()
        let tabs = try openTabs(["b1", "b2", "b3"])
        bringToFront(tabs[1])
        set(["bAlertIfLargeFile": "1", "nAlertFileSize": "1"])
        let ask = SakuraDocument.askOpenLargeFile
        defer { SakuraDocument.askOpenLargeFile = ask }
        var quitting: [[String]]?
        SakuraDocument.askOpenLargeFile = { _ in	// 読むのをやめるのは同じ（取り消し）。終了はその後の順番
            DispatchQueue.main.async { quitting = try? self.recorded() }
            return false
        }
        let done = try restart(showing: tabs[1], expecting: 2) {
            _ = try write("b1.txt", String(repeating: "a", count: 1 << 20))
        }
        XCTAssertTrue(done, "\(order())")
        XCTAssertEqual(quitting, [["b1.txt"], ["b3.txt"]])
        XCTAssertEqual(order(), ["b2.txt", "b3.txt"], "終わらなければ、取り消したファイルは飛ばす")
        XCTAssertEqual(try recorded(), [[], ["b3.txt"]])
    }

    private func document(_ name: String) -> SakuraDocument? { NSDocumentController.shared.document(for: workDir.appendingPathComponent(name)) as? SakuraDocument }
    /// 開いた後の自動実行マクロ（動いたら Cookie に残す）
    private func useOpenedMacro() throws {
        restore { MacroCommands.forgetLoaded() }
        let macro = try write("opened.js", "SetCookie('window', 'n', 'ran');")
        set(["Name[011]": "", "File[011]": macro.path, "ReloadWhenExecute[011]": "1", "nMacroOnOpened": "11"], section: "Macro")
    }
    /// macOS が窓口を戻した
    private func reopen(_ name: String, line: UInt = #line) {
        requestReopening(name, line: line)
        XCTAssertTrue(waitUntil(5) { document(name)?.editorWindowController?.window?.isVisible == true }, name, line: line)
    }
    private func requestReopening(_ name: String, line: UInt = #line) {
        let url = workDir.appendingPathComponent(name)
        NSDocumentController.shared.reopenDocument(for: url, withContentsOf: url, display: false) { document, _, _ in
            guard let document = document as? SakuraDocument else { return XCTFail("開けない", line: line) }
            document.makeWindowControllers()
            document.editorWindowController?.window?.orderFront(nil)
            self.documents.append(document)
        }
    }
    private func open(_ name: String, runs: Bool, line: UInt = #line) {
        open(name)
        XCTAssertTrue(waitUntil(5) { document(name)?.editorWindowController?.window?.isVisible == true }, name, line: line)
        XCTAssertEqual(waitUntil(runs ? 5 : 0.5) { document(name)?.editor.cookie(scope: "window", name: "n") == "ran" }, runs, name, line: line)
    }

    /// 開いた後の自動実行マクロは、戻した窓口では実行しない（macOS は showWindows を呼ばない）。あとで同じファイルをもう一度開いたときにも：編集の途中で動いた。
    /// ただし、そのファイルをダブルクリックして起動したとき（戻した後で開く）は、ふつうに開いたのと同じ
    func testOpenedMacroDoesNotRunWhileEditingARestoredFile() throws {
        useTabs()
        try useOpenedMacro()
        let tabs = try openTabs(["o1", "o2"])
        XCTAssertTrue(try restart(showing: tabs[1], expecting: 2), "\(order())")
        for name in ["o3.txt", "o4.txt", "new.txt"] { _ = try write(name, "x\n") }
        reopen("o3.txt")
        XCTAssertTrue(waitUntil { LastWindowCheck.openingCount == 0 })
        spin(0.3)	// 印を付けるのは、開いている途中のファイルがなくなってから（0.1 秒ごとに見る）
        open("o1.txt", runs: false)
        open("o3.txt", runs: false)
        open("new.txt", runs: true)
        documents.append(try XCTUnwrap(document("new.txt")))
        // 起動の途中
        defer { LaunchOptions.isLaunching = false }
        LaunchOptions.isLaunching = true
        reopen("o4.txt")
        spin(0.3)
        open("o4.txt", runs: true)
    }

    /// 隠れているタブを戻している間（大きいファイルを読んでいるときなど）に、見ているファイルをもう一度開いても、マクロは実行しない
    func testOpenedMacroDoesNotRunWhileHiddenTabsAreRestored() throws {
        useTabs()
        let tabs = try openTabs(["w1", "w2", "w3", "w4"])
        bringToFront(tabs[0])
        try useOpenedMacro()
        defer { LaunchOptions.isLaunching = false }
        let done = try restart(showing: nil, expecting: 4, prepare: { LaunchOptions.isLaunching = true }, meanwhile: {
            reopen("w1.txt")	// macOS が窓口を戻すのは、restore の後
            LaunchOptions.isLaunching = false
            XCTAssertTrue(waitUntil(5) { order().count > 1 }, "\(order())")
            open("w1.txt", runs: false)
        })
        XCTAssertTrue(done, "\(order())")
        XCTAssertEqual(order(), ["w1.txt", "w2.txt", "w3.txt", "w4.txt"])
    }

    /// 見ていたファイルがなくなって、macOS が窓口を一つも戻さなかった：戻したタブを一つ見せる（何も見えないまま動いていない）
    func testATabIsShownWhenNoWindowCameBack() throws {
        useTabs()
        _ = try openTabs(["n1", "n2", "n3"])
        let done = try restart(showing: nil, expecting: 2) { try FileManager.default.removeItem(at: workDir.appendingPathComponent("n3.txt")) }
        XCTAssertTrue(done, "\(order())")
        XCTAssertEqual(shownFiles, ["n1.txt"])
        XCTAssertEqual(order(), ["n1.txt", "n2.txt"])
    }

    /// 終わったあとで「タブをまとめない」にしていた：隠れたままにしないで、全部見せる（見ていた窓口が手前）
    func testAllTabsAreShownWhenNotGroupedAnyMore() throws {
        useTabs()
        let tabs = try openTabs(["u1", "u2", "u3"])
        let done = try restart(showing: tabs[2], expecting: 3) {
            set(["bDispTabWndMultiWin": "1"])
            Self.tabSettingsChanged()
        }
        XCTAssertTrue(done, "\(order())")
        XCTAssertEqual(shownFiles.sorted(), ["u1.txt", "u2.txt", "u3.txt"])
        XCTAssertEqual(documents.compactMap { $0.editorWindowController?.window?.frame }, Array(repeating: try XCTUnwrap(tabs[2].window?.frame), count: 3))
        XCTAssertTrue(NSApp.orderedWindows.first { $0.windowController is EditorWindowController } === tabs[2].window)
    }

    // MARK: - 戻している途中で、まとめて閉じる（1.0.2。卡死测试）

    private func run(_ code: Int, from tab: EditorWindowController) { CommandTable.perform(code, from: tab.textView) }
    /// condition になったら（5 秒たっても）body（入れ子の実行ループの中でも）
    private func when(_ condition: @escaping () -> Bool, _ body: @escaping () -> Void) {
        let limit = Date(timeIntervalSinceNow: 5)
        let timer = Timer(timeInterval: 0.05, repeats: true) { timer in
            guard condition() || Date() > limit else { return }
            timer.invalidate()
            body()
        }
        RunLoop.main.add(timer, forMode: .common)
    }
    /// names のうち shown を見ていて終わり、起動し直して、name を読み始めたところで body（name は大きいファイル：読む前に聞くので、そこで呼ぶ。
    /// 窓口を作るのは body の後）。終わりに残るタブの数が count
    private func whileRestoring(_ names: [String], showing shown: Int, at name: String, expecting count: Int, line: UInt = #line, _ body: @escaping ([EditorWindowController]) -> Void) throws {
        useTabs()
        let tabs = try openTabs(names)
        bringToFront(tabs[shown])
        set(["bAlertIfLargeFile": "1", "nAlertFileSize": "1"])
        let ask = SakuraDocument.askOpenLargeFile
        defer { SakuraDocument.askOpenLargeFile = ask }
        var asked = 0
        SakuraDocument.askOpenLargeFile = { _ in
            asked += 1
            if asked == 1 { RunLoop.main.perform { body(tabs) } }	// メインキューの中では呼ばない：body の中の spin が進まない
            return true
        }
        let done = try restart(showing: tabs[shown], expecting: count, prepare: { _ = try write("\(name).txt", String(repeating: "a", count: 1 << 20)) })
        XCTAssertEqual(asked, 1, line: line)
        XCTAssertTrue(done, "\(order())", line: line)
        spin(0.4)	// 後から現れない
        XCTAssertEqual(order().count, count, "\(order())", line: line)
        assertNothingIsLeftBehind(line: line)
    }
    private func assertNothingIsLeftBehind(line: UInt = #line) {
        let all = NSDocumentController.shared.documents, mine = all.filter { $0.fileURL?.deletingLastPathComponent().lastPathComponent == workDir.lastPathComponent }
        XCTAssertEqual(mine.filter(\.windowControllers.isEmpty).map { $0.fileURL?.lastPathComponent }, [], "窓口のない文書", line: line)
        XCTAssertEqual(EditorWindowController.allControllers.filter { tab in !all.contains { $0 === tab.document } }.count, 0, "文書のない窓口", line: line)
    }

    /// 「すべて閉じる」・「このタブ以外を閉じる」・「左（右）をすべて閉じる」・「編集の全終了」：まだ戻していないファイルも、先に戻っていたら閉じるものは、もう戻さない。
    /// 前は、閉じた後に、残りのタブが次々に現れた
    func testClosingManyWhileRestoring() throws {
        typealias Code = EditorTextView.TabCommandCode
        let names = ["k1", "k2", "k3", "k4", "k5"]
        for (code, at, left) in [(Code.winCloseAll, "k1", []), (Code.winCloseAll, "k4", []), (30194, "k4", []),
                                 (Code.tabCloseOther, "k1", ["k3"]), (Code.tabCloseOther, "k4", ["k3"]),
                                 (Code.tabCloseLeft, "k1", ["k3", "k4", "k5"]), (Code.tabCloseLeft, "k4", ["k3", "k4", "k5"]),
                                 (Code.tabCloseRight, "k1", ["k1", "k2", "k3"]), (Code.tabCloseRight, "k4", ["k1", "k2", "k3"])] {
            try whileRestoring(names, showing: 2, at: at, expecting: left.count) { self.run(code, from: $0[2]) }
            XCTAssertEqual(order(), left.map { "\($0).txt" }, "\(code) \(at)")
            XCTAssertEqual(HiddenTabs.waiting, [])
            XCTAssertEqual(try recorded(), [left.filter { $0 < "k3" }, left.filter { $0 > "k3" }].map { $0.map { "\($0).txt" } }, "次に起動したときも")
            for document in documents { close(document) }
        }
    }

    /// 途中で「キャンセル」した：答えるまで休んで、残りを続けて戻す。一緒に閉じた文書の窓口は出さない
    func testCancellingToCloseWhileRestoring() throws {
        let question = SakuraDocument.viewModeCloseQuestion
        restore { SakuraDocument.viewModeCloseQuestion = question }
        let names = ["c1", "c2", "c3", "c4", "c5"]
        // 「すべて閉じる」は見ているタブ（c3）から聞くので、やめたら何も閉じない。「編集の全終了」は後に開いたものから閉じるので、c1・c2 はもう閉じている。
        // loaded：c4 を読み終わって、窓口を作る前（ほかでも閉じている途中）。c4 も c3 より先に閉じる
        for (code, loaded, left) in [(EditorTextView.TabCommandCode.winCloseAll, false, names), (30194, false, ["c3", "c4", "c5"]), (30194, true, ["c3", "c5"])] {
            var answers: [(NSApplication.ModalResponse) -> Void] = [], during: [String] = []
            SakuraDocument.viewModeCloseQuestion = { document, _, answer in
                if let tab = document.editorWindowController { TabGroup.windowBecameKey(tab) }	// 聞く前に手前に出している。単体テストの窓口はキーにならないことがある
                answers.append(answer)
            }
            try whileRestoring(names, showing: 2, at: "c4", expecting: left.count) { tabs in
                self.type(tabs[2].textView, "x")
                tabs[2].textView.document.viewMode = true	// ビューモードの確認は差し替えられる
                let other = loaded ? HiddenTabs.willClose(nil, from: nil) : { _ in }
                func closeAll() {
                    self.run(code, from: tabs[2])
                    self.when({ !answers.isEmpty }) {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                            during = self.order()
                            answers.first?(.alertThirdButtonReturn)	// キャンセル
                            other(false)
                        }
                    }
                }
                if loaded {
                    self.when({ NSDocumentController.shared.documents.contains { $0.fileURL?.lastPathComponent == "c4.txt" } }, closeAll)
                } else {
                    closeAll()	// c4 を読む前に
                }
            }
            XCTAssertEqual(answers.count, 1)
            XCTAssertEqual(during.filter { $0 > "c3.txt" }, [], "聞いている間は戻さない")
            XCTAssertEqual(order(), left.map { "\($0).txt" }, "\(code) \(loaded)")
            XCTAssertEqual(shownFiles, ["c3.txt"])
            XCTAssertEqual(HiddenTabs.waiting, [])
            for document in documents { close(document) }
        }
    }

    /// 別のグループを閉じても、戻している途中のタブには関係がない
    func testClosingAnotherGroupWhileRestoring() throws {
        try whileRestoring(["o1", "o2", "o3", "o4"], showing: 1, at: "o3", expecting: 4) { _ in
            guard let other = try? self.controller(self.untitled().0) else { return XCTFail("無題") }
            TabGroup.separate(other)
            self.run(EditorTextView.TabCommandCode.winCloseAll, from: other)
        }
        XCTAssertEqual(order(), ["o1.txt", "o2.txt", "o3.txt", "o4.txt"])
    }

    // MARK: - 外れているネットワークのボリューム（1.0.2。卡死测试。DisconnectedVolumeTests）

    /// names を開いて shown を見ていて終わり、missing のボリュームが外れている。つなぎに行くと 1 秒かかる（遅い機械がときどき止まるより、ずっと長く）
    private func restartDisconnected(_ names: [String], showing shown: Int, missing: [String], connects: Bool, expecting count: Int, meanwhile: @escaping () -> Void = {}) throws {
        useTabs()
        let tabs = try openTabs(names)
        bringToFront(tabs[shown])
        defer { VolumeStub.stop() }
        var longest = 0.0, last = Date()	// メインスレッドが止まった長さ
        let timer = Timer(timeInterval: 0.02, repeats: true) { _ in
            longest = max(longest, Date().timeIntervalSince(last))
            last = Date()
        }
        defer { timer.invalidate() }
        let done = try restart(showing: tabs[shown], expecting: count, prepare: {
            let files = missing.map { workDir.appendingPathComponent("\($0).txt") }
            for file in files {
                XCTAssertTrue(BookmarkStore.shared.hasBookmark(forPath: file.path))
                try FileManager.default.removeItem(at: file)
            }
            VolumeStub.start(wait: 1) { _ in
                guard connects else { return false }
                for file in files { FileManager.default.createFile(atPath: file.path, contents: Data((file.deletingPathExtension().lastPathComponent + "\n").utf8)) }
                return true
            }
        }, meanwhile: {
            last = Date()
            RunLoop.main.add(timer, forMode: .common)
            meanwhile()
        })
        XCTAssertTrue(done, "\(order())")
        XCTAssertTrue(waitUntil(5) { !VolumeStub.isConnecting })
        spin(0.3)
        XCTAssertEqual([VolumeStub.attempts, VolumeStub.onMainThread], [1, 0], "一つのボリュームに一度だけ、裏で")
        XCTAssertLessThan(longest, 0.8, "画面は止まらない")
        XCTAssertEqual(HiddenTabs.waiting, [])
    }

    /// つながらないサーバーのファイルは飛ばして、ほかを戻す。前は、ファイルの数だけ、起動した後に何十秒も止まった
    func testTabsOnAnUnreachableVolume() throws {
        try restartDisconnected(["s1", "s2", "s3", "s4", "s5"], showing: 1, missing: ["s1", "s3", "s5"], connects: false, expecting: 2)
        XCTAssertEqual(order(), ["s2.txt", "s4.txt"])
        XCTAssertEqual(shownFiles, ["s2.txt"])
    }

    /// つながれば、全部戻る
    func testTabsOnAVolumeThatConnects() throws {
        try restartDisconnected(["s1", "s2", "s3", "s4"], showing: 1, missing: ["s1", "s3"], connects: true, expecting: 4)
        XCTAssertEqual(order(), ["s1.txt", "s2.txt", "s3.txt", "s4.txt"])
        XCTAssertEqual(document("s3.txt")?.editor.text, "s3\n")
        XCTAssertEqual(shownFiles, ["s2.txt"])
    }

    /// つないでいる間に「すべて閉じる」：つながった後も、何も現れない
    func testClosingAllWhileConnecting() throws {
        try restartDisconnected(["s1", "s2", "s3"], showing: 1, missing: ["s1"], connects: true, expecting: 0) { [self] in
            XCTAssertTrue(waitUntil(5) { VolumeStub.attempts == 1 })
            run(EditorTextView.TabCommandCode.winCloseAll, from: document("s2.txt")!.editorWindowController!)
        }
        assertNothingIsLeftBehind()
    }

    /// 「最近使ったファイル」から選んだときは、前と同じくつなぎに行く（一度だけ）
    func testRecentFileIsConnectedWhenChosen() throws {
        useTabs()
        let url = try write("recent.txt", "recent\n"), controller = try XCTUnwrap(NSDocumentController.shared as? SakuraDocumentController)
        close(try open(url).0)
        XCTAssertTrue(BookmarkStore.shared.remember(url))
        try FileManager.default.removeItem(at: url)
        defer { VolumeStub.stop() }
        VolumeStub.start { _ in FileManager.default.createFile(atPath: url.path, contents: Data("recent\n".utf8)) }
        var opened: SakuraDocument?
        controller.openRecentFile(path: url.path) { opened = $0 }
        XCTAssertTrue(waitUntil(5) { opened != nil })
        documents.append(try XCTUnwrap(opened))
        XCTAssertEqual(opened?.editor.text, "recent\n")
        XCTAssertEqual([VolumeStub.attempts, VolumeStub.onMainThread], [1, 1])
    }

    /// ⌘H で App を隠している間に終わった：どの窓口も isVisible が偽だが、見ていたタブと順は同じ
    func testTabsWhileTheAppIsHidden() throws {
        useTabs()
        let tabs = try openTabs(["h1", "h2", "h3"])
        bringToFront(tabs[1])
        let hidden = TabGroup.isAppHidden
        defer { TabGroup.isAppHidden = hidden }
        TabGroup.isAppHidden = { true }
        tabs[1].window?.orderOut(nil)
        XCTAssertEqual(TabGroup.hiddenFilePaths.map { ($0 as NSString).lastPathComponent }, ["h1.txt", "h3.txt"])
        XCTAssertEqual(TabGroup.hiddenFilesBeforeFront, 1)
        XCTAssertTrue(TabGroup.restoredFront === tabs[1])
        let done = try restart(showing: tabs[1], expecting: 3) {
            TabGroup.isAppHidden = hidden
            tabs[1].window?.orderFront(nil)
        }
        XCTAssertTrue(done, "\(order())")
        XCTAssertEqual(order(), ["h1.txt", "h2.txt", "h3.txt"])
        XCTAssertEqual(shownFiles, ["h2.txt"])
    }

    /// 見ていたタブを Dock にしまって終わった：ほかのタブは隠れたまま
    func testFrontTabInTheDock() throws {
        defer { WindowStub.reset() }
        useTabs()
        let tabs = try openTabs(["d1", "d2", "d3"])
        bringToFront(tabs[1])
        tabs[1].window?.orderOut(nil)
        WindowStub.miniaturized = [try XCTUnwrap(tabs[1].window)]
        XCTAssertEqual(TabGroup.hiddenFilesBeforeFront, 1)
        let done = try restart(showing: tabs[1], expecting: 3)
        XCTAssertTrue(done, "\(order())")
        XCTAssertEqual(shownFiles, [])
        XCTAssertEqual(order(), ["d1.txt", "d2.txt", "d3.txt"])
    }

    /// 隠れているファイルが一度もなければ、App の状態を残さない（窓口の記録がないのに App の状態があると、起動しても窓口が出ないことがある）
    func testNothingIsRecordedWithoutHiddenFiles() throws {
        var count = 0
        let record = HiddenTabs.record
        HiddenTabs.isRecorded = false
        HiddenTabs.record = { count += 1 }
        defer { HiddenTabs.record = record }
        useTabs(grouping: false)
        for document in try [open("x1.txt", "x\n").0, open("x2.txt", "x\n").0] { bringToFront(try controller(document)) }
        for document in documents { close(document) }
        XCTAssertEqual(count, 0, "まとめていない")
        useTabs()
        for _ in 0 ..< 3 { bringToFront(try controller(untitled("字").0)) }
        XCTAssertEqual(count, 0, "(無題)だけ（見えているのは 1 つ）")
        let tab = try controller(open("x3.txt", "x\n").0)
        bringToFront(tab)
        bringToFront(try controller(documents[0]))
        XCTAssertGreaterThan(count, 0, "x3.txt が隠れた")
        count = 0
        close(try XCTUnwrap(tab.document as? SakuraDocument))
        XCTAssertGreaterThan(count, 0, "なくなったことも残す")
    }

    /// 後ろで起動して（再ログイン）、触らないまままた終わっても、隠れているタブを忘れない
    func testRestoredTabsAreRecordedAgain() throws {
        useTabs()
        let tabs = try openTabs(["w1", "w2"])
        let record = HiddenTabs.record
        defer { HiddenTabs.record = record }
        var count = 0
        let done = try restart(showing: tabs[1], expecting: 2) {
            HiddenTabs.isRecorded = false
            HiddenTabs.record = { count += 1 }
        }
        XCTAssertTrue(done, "\(order())")
        XCTAssertGreaterThan(count, 0)
        XCTAssertEqual(TabGroup.hiddenFilePaths.map { ($0 as NSString).lastPathComponent }, ["w1.txt"])
    }

    /// Dock にしまったタブは macOS が戻すので、一覧にも、見えているタブより左の数にも入れない（数だけに入れると、戻した後の順が変わる）
    func testMiniaturizedTabsAreNotCounted() throws {
        defer { WindowStub.reset() }
        useTabs()
        let tabs = try openTabs(["m1", "m2", "m3", "m4"])
        bringToFront(tabs[2])
        XCTAssertEqual(TabGroup.hiddenFilePaths.map { ($0 as NSString).lastPathComponent }, ["m1.txt", "m2.txt", "m4.txt"])
        XCTAssertEqual(TabGroup.hiddenFilesBeforeFront, 2)
        WindowStub.miniaturized = [try XCTUnwrap(tabs[0].window)]
        XCTAssertEqual(TabGroup.hiddenFilePaths.map { ($0 as NSString).lastPathComponent }, ["m2.txt", "m4.txt"])
        XCTAssertEqual(TabGroup.hiddenFilesBeforeFront, 1)
        WindowStub.miniaturized = [try XCTUnwrap(tabs[0].window), try XCTUnwrap(tabs[1].window)]
        XCTAssertEqual(TabGroup.hiddenFilePaths.map { ($0 as NSString).lastPathComponent }, ["m4.txt"])
        XCTAssertEqual(TabGroup.hiddenFilesBeforeFront, 0)
    }

    /// 再ログインのときは App が後ろにいて、戻した窓口に windowBecameKey が来ない（グループの位置をまだ覚えていない）：
    /// 見ていた窓口の位置・大きさは変わらず、開き直したタブも同じ所に出る（初めの位置に飛ばない）
    func testRestoredWindowKeepsItsPlace() throws {
        useTabs()
        let tabs = try openTabs(["p1", "p2", "p3"]), shown = try XCTUnwrap(tabs[1].window), place = NSRect(x: 173, y: 219, width: 611, height: 433)
        bringToFront(tabs[1])
        let done = try restart(showing: tabs[1], expecting: 3) {
            shown.setFrame(place, display: false)
            TabGroup.frames = [:]
        }
        XCTAssertTrue(done, "\(order())")
        XCTAssertEqual(shown.frame, place, "見ていた窓口")
        XCTAssertEqual(visible(documents.compactMap(\.editorWindowController)), [shown.title])
        XCTAssertEqual(documents.compactMap { $0.editorWindowController?.window?.frame }, [place, place, place], "まだ見ていないタブも")
        for controller in documents.compactMap(\.editorWindowController) {
            bringToFront(controller)
            XCTAssertEqual(controller.window?.frame, place, title(controller))
        }
    }
}
