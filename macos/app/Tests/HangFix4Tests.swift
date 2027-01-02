// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge
import XCTest

/// 第 4 次卡死测试（1.0.2）で見つけて直した、保存まわりと小さめの問題：
/// - いくつもの文書を続けて保存する（「すべて上書き保存」・ウィンドウ一覧の「上書き保存」）ときは、一つずつ。前は、保存できなかったファイルの
///   メッセージが隠れているタブに付いて、だれも気づかなかった（全部保存できたように見えた）
/// - 「右端で折り返す」の大きいファイルを閉じるとき、捨てる文書を折り返し直していた
/// - 「開く」「保存」のパネルを出している間、CPU を使い続けていた
///
/// ほかは CloseQuestionTests・TabGroupTests・HiddenTabsTests・SequentialOpenerTests・DisconnectedVolumeTests・SaveProtectionTests・
/// FileSafetyTests、核心库の test-mac-hang.cpp・test-mac-replace-fast.cpp。保存のパネルに答えるものは界面测试（HangFixUITests）
final class HangFix4Tests: FullRetest9TestCase {
    // MARK: - 続けて保存する

    /// ファイルの中身（改行は LF で）
    private func contents(_ name: String) -> String {
        ((try? String(contentsOf: workDir.appendingPathComponent("\(name).txt"), encoding: .utf8)) ?? "（読めない）").replacingOccurrences(of: "\r\n", with: "\n")
    }

    /// 開いた後で、書けないファイルになった
    private func lock(_ name: String) throws {
        try FileManager.default.setAttributes([.posixPermissions: 0o444], ofItemAtPath: workDir.appendingPathComponent("\(name).txt").path)
    }

    /// メッセージの「OK」を押す
    private func dismiss(_ sheet: NSWindow) throws {
        func buttons(_ view: NSView) -> [NSButton] { view.subviews.flatMap { ($0 as? NSButton).map { [$0] } ?? buttons($0) } }
        let all = buttons(try XCTUnwrap(sheet.contentView))
        try XCTUnwrap(all.first { $0.keyEquivalent == "\r" } ?? all.first { !$0.title.isEmpty }, "\(all.map(\.title))").performClick(nil)
    }

    /// 一つずつ保存する。保存できなかったファイルのメッセージは、そのタブを見せて出し、答えてから次へ。その間に閉じた文書は保存しない。
    /// quietly（「すべて上書き保存」）なら、無題の文書は保存しない
    func testSavingInOrder() throws {
        useTabs()
        for quietly in [true, false] {
            let names = ["a", "b", "c", "d"].map { $0 + (quietly ? "1" : "2") }, name = "quietly: \(quietly)"
            let blank = quietly ? [try untitled("blank").0] : []
            let tabs = try openTabs(names), files = try tabs.map { try XCTUnwrap($0.document as? SakuraDocument) }
            for tab in tabs { type(tab.textView, "x") }
            try lock(names[1])
            bringToFront(tabs[3])
            XCTAssertEqual(visible(tabs).count, 1)
            var done = 0
            SakuraDocumentController.saveOneByOne(blank + files, quietly: quietly) { done += 1 }
            XCTAssertTrue(waitUntil(20) { tabs[1].window?.attachedSheet != nil }, "\(name)：保存できないと知らせる")
            let sheet = try XCTUnwrap(tabs[1].window?.attachedSheet, name)
            XCTAssertEqual(tabs[1].window?.isVisible, true, "\(name)：隠れているタブのものは、見せてから")
            spin(0.3)
            XCTAssertEqual(names.map(contents), ["x\(names[0])\n", "\(names[1])\n", "\(names[2])\n", "\(names[3])\n"], "\(name)：答えるまで、次は保存しない")
            XCTAssertEqual(done, 0, name)
            close(files[2])	// 「保存しない」で閉じた
            try dismiss(sheet)
            XCTAssertTrue(waitUntil(20) { done > 0 }, name)
            spin(0.2)
            XCTAssertEqual(done, 1, name)
            XCTAssertEqual(names.map(contents), ["x\(names[0])\n", "\(names[1])\n", "\(names[2])\n", "x\(names[3])\n"], name)
            XCTAssertEqual([0, 1, 3].map { files[$0].isDocumentEdited }, [false, true, false], name)	// c は閉じた
            XCTAssertNil(tabs[1].window?.attachedSheet, name)
            for document in blank {
                XCTAssertTrue(document.isDocumentEdited)
                XCTAssertNil(document.editorWindowController?.window?.attachedSheet, "無題の文書に保存のパネルは出さない")
            }
            for document in documents { close(document) }
        }
    }

    /// 保存できないというメッセージを出したまま、その文書が閉じた（変更を元に戻して、ほかの窓口から）：次の文書へ進む。前は、だれも答えられないまま待っていた
    func testSavingGoesOnWhenADocumentCloses() throws {
        useTabs()
        let names = ["gone", "next"], tabs = try openTabs(names)
        for tab in tabs { type(tab.textView, "x") }
        try lock(names[0])
        var done = 0
        SakuraDocumentController.saveOneByOne(documents, quietly: true) { done += 1 }
        XCTAssertTrue(waitUntil(20) { tabs[0].window?.attachedSheet != nil })
        spin(0.3)
        XCTAssertEqual(done, 0)
        XCTAssertEqual(contents(names[1]), "next\n")
        let document = documents.removeFirst(), window = try XCTUnwrap(tabs[0].window), sheet = try XCTUnwrap(window.attachedSheet)
        document.updateChangeCount(.changeCleared)
        document.close()
        XCTAssertTrue(waitUntil(20) { done > 0 }, "止まったまま")
        XCTAssertEqual(contents(names[1]), "xnext\n")
        if window.attachedSheet === sheet { window.endSheet(sheet) }	// AppKit の答えが後から来ても、もう数えない
        spin(0.3)
        XCTAssertEqual(done, 1)
    }

    /// マクロの「すべて上書き保存」は、全部の文書が終わるまで（メッセージに答えるまで）戻らない。マクロの外では、すぐに戻る
    func testMacroWaitsForSavingAll() throws {
        useTabs()
        let names = ["m1", "m2", "m3"], tabs = try openTabs(names)
        for tab in tabs { type(tab.textView, "x") }
        try lock(names[0])
        // ほかのテストが先に NSDocumentController を作っていると、共用のものは SakuraDocumentController ではない
        let controller = (NSDocumentController.shared as? SakuraDocumentController) ?? SakuraDocumentController(), opened = documents
        if controller !== NSDocumentController.shared {
            opened.forEach(controller.addDocument)
            restore { opened.forEach(controller.removeDocument) }
        }
        var during: [String] = [], seen = 0, count = 0
        let timer = Timer(timeInterval: 0.1, repeats: true) { [self] timer in
            count += 1
            if tabs[0].window?.attachedSheet != nil { seen += 1 }
            guard seen == 5 || count == 200 else { return }	// 出てから少し後。20 秒たっても出なければ閉じる（待つのをやめる）
            timer.invalidate()
            during = names.map(contents)
            if let sheet = tabs[0].window?.attachedSheet { try? dismiss(sheet) } else { documents.forEach { $0.close() } }
        }
        RunLoop.main.add(timer, forMode: .common)
        defer { timer.invalidate() }
        MacroHost.runningMacroDepth += 1
        controller.saveAllQuietly(nil)
        MacroHost.runningMacroDepth -= 1
        XCTAssertEqual(during, ["m1\n", "m2\n", "m3\n"], "答えるまで待つ")
        XCTAssertEqual(names.map(contents), ["m1\n", "xm2\n", "xm3\n"])
        XCTAssertNil(tabs[0].window?.attachedSheet)

        type(tabs[1].textView, "z")
        controller.saveAllQuietly(nil)
        XCTAssertEqual(contents(names[1]), "xm2\n", "マクロの外では待たない")
        XCTAssertTrue(waitUntil(20) { tabs[0].window?.attachedSheet != nil })
        spin(0.3)
        try dismiss(try XCTUnwrap(tabs[0].window?.attachedSheet))
        XCTAssertTrue(waitUntil(20) { contents(names[1]) == "xzm2\n" }, contents(names[1]))
    }

    /// 保存できるものだけなら、何も出ないで全部保存する。保存しないもの（変更なし・ビューモード）が混じっていても、最後まで進む
    func testSavingManyFiles() throws {
        useTabs()
        let names = (0..<12).map { "many\($0)" }, tabs = try openTabs(names)
        for (i, tab) in tabs.enumerated() where i % 3 != 1 { type(tab.textView, "x") }
        tabs[2].textView.document.viewMode = true
        var done = false
        SakuraDocumentController.saveOneByOne(documents, quietly: true) { done = true }
        XCTAssertTrue(waitUntil(20) { done })
        XCTAssertEqual(names.map(contents), names.indices.map { $0 % 3 != 1 && $0 != 2 ? "x\(names[$0])\n" : "\(names[$0])\n" })
        XCTAssertEqual(tabs.compactMap { $0.window?.attachedSheet }.count, 0)
        XCTAssertEqual(tabs.map { $0.window?.isVisible == true }, names.map { $0 == "many11" }, "見ているタブは変わらない")
        var empty = false
        SakuraDocumentController.saveOneByOne([], quietly: false) { empty = true }
        XCTAssertTrue(empty)
    }

    /// 隠れているタブのエラー（自動保存など）：タブを見せてから出す。やめた（userCancelled）ときは何も出ないので、そのまま
    func testErrorIsShownOverItsTab() throws {
        useTabs()
        let tabs = try openTabs(["hidden", "front"]), window = try XCTUnwrap(tabs[0].window), document = documents[0]
        XCTAssertFalse(window.isVisible)
        document.presentError(CocoaError(.userCancelled), modalFor: window, delegate: nil, didPresent: nil, contextInfo: nil)
        spin(0.2)
        XCTAssertFalse(window.isVisible)
        XCTAssertNil(window.attachedSheet)
        document.presentError(CocoaError(.fileWriteNoPermission), modalFor: window, delegate: nil, didPresent: nil, contextInfo: nil)
        XCTAssertTrue(waitUntil { window.attachedSheet != nil })
        XCTAssertTrue(window.isVisible)
        try dismiss(try XCTUnwrap(window.attachedSheet))
        XCTAssertTrue(waitUntil { window.attachedSheet == nil })
    }

    /// presentError の答え
    private final class ErrorReply: NSObject {
        private(set) var answers: [Bool] = []
        @objc func didPresent(_ recovered: Bool, contextInfo: UnsafeMutableRawPointer?) { answers.append(recovered) }
    }

    /// ほかのタブで保存のパネル・確認などに答えている途中なら、それが終わってから、一つずつ出す（自動保存の失敗）。前は、タブが替わって、答えている途中の
    /// パネルが消えた。待っている間に閉じた文書のものは出さない
    func testErrorWaitsWhileAnsweringInAnotherTab() throws {
        useTabs()
        let tabs = try openTabs(["hidden1", "hidden2", "hidden3", "front"]), windows = try tabs.map { try XCTUnwrap($0.window) }, replies = (0..<3).map { _ in ErrorReply() }
        let sheet = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 240, height: 80), styleMask: .titled, backing: .buffered, defer: false)
        windows[3].beginSheet(sheet)
        XCTAssertTrue(waitUntil { windows[3].attachedSheet === sheet })
        for i in 0..<3 {
            documents[i].presentError(CocoaError(.fileWriteNoPermission), modalFor: windows[i], delegate: replies[i], didPresent: #selector(ErrorReply.didPresent(_:contextInfo:)), contextInfo: nil)
        }
        spin(0.5)
        XCTAssertEqual(windows.map(\.isVisible), [false, false, false, true])
        XCTAssertTrue(windows[3].attachedSheet === sheet)
        XCTAssertEqual(windows.prefix(3).compactMap(\.attachedSheet), [])
        close(documents[0])
        windows[3].endSheet(sheet)
        for i in 1...2 {
            XCTAssertTrue(waitUntil { windows[i].attachedSheet != nil }, "\(i)")
            XCTAssertTrue(windows[i].isVisible)
            if i == 1 {
                spin(0.3)
                XCTAssertNil(windows[2].attachedSheet, "一つずつ")
            }
            XCTAssertEqual(replies[i].answers, [])
            try dismiss(try XCTUnwrap(windows[i].attachedSheet))
            XCTAssertTrue(waitUntil { !replies[i].answers.isEmpty })
        }
        XCTAssertNil(windows[0].attachedSheet)
        XCTAssertEqual(replies.map(\.answers), [[false], [false], [false]])
    }

    // MARK: - 閉じるときの折り返し

    /// 「右端で折り返す」：編集画面を外したとき（窓口を閉じた）は折り返し直さない。付けたときは、その幅で
    func testRemovedViewDoesNotWrapAgain() throws {
        let (document, view) = try open("wrap.txt", lines(30)), scrollView = try XCTUnwrap(view.enclosingScrollView)
        setType(view, ["nTextWrapMethod": "2"])
        XCTAssertEqual(view.settings.wrapMethod, .windowWidth)
        XCTAssertNotEqual(view.windowWrapColumns, 37)
        XCTAssertEqual(document.editor.viewSettings.wrapColumns, view.windowWrapColumns)
        _ = document.editor.setWrap(.windowWidth, columns: 37)
        view.removeFromSuperview()
        XCTAssertNil(view.superview)
        XCTAssertEqual(document.editor.viewSettings.wrapColumns, 37, "捨てる文書を並べ直さない")
        scrollView.documentView = view
        XCTAssertEqual(document.editor.viewSettings.wrapColumns, view.windowWrapColumns)
        XCTAssertNotEqual(document.editor.viewSettings.wrapColumns, 37)
    }

    // MARK: - 「開く」「保存」のパネル

    /// パネルの下の部品を、文字の基線でそろえない：macOS 27 では、そういう制約があると、パネルが出ている間ずっと大きさを計算し直して、
    /// CPU を 20 % 使い続けた。上下の真ん中でそろえても、見た目は同じ
    func testFileDialogRowsDoNotUseBaselines() throws {
        func all(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(all) }
        for mode in [FileDialogAccessory.Mode.open, .save, .charset] {
            let accessory = FileDialogAccessory(mode: mode, encoding: mode == .open ? ECEncodingAutoDetect : 4), box = NSView(frame: NSRect(x: 0, y: 0, width: 700, height: 140))
            accessory.view.translatesAutoresizingMaskIntoConstraints = false
            box.addSubview(accessory.view)
            NSLayoutConstraint.activate([accessory.view.leadingAnchor.constraint(equalTo: box.leadingAnchor), accessory.view.trailingAnchor.constraint(equalTo: box.trailingAnchor),
                                         accessory.view.topAnchor.constraint(equalTo: box.topAnchor)])
            box.layoutSubtreeIfNeeded()
            // 部品の中のもの（NSButton など）は macOS が決める：置き方だけを見る
            let holders = all(accessory.view).filter { !($0 is NSControl) && ($0 === accessory.view || $0 is NSGridView || $0 is NSStackView) }, constraints = holders.flatMap(\.constraints)
            XCTAssertGreaterThan(constraints.count, 8, "\(mode)")
            let baselines: [NSLayoutConstraint.Attribute] = [.firstBaseline, .lastBaseline]
            XCTAssertEqual(constraints.filter { baselines.contains($0.firstAttribute) || baselines.contains($0.secondAttribute) }, [], "\(mode)")

            func middle(_ view: NSView) throws -> CGFloat { try XCTUnwrap(view.superview).convert(view.alignmentRect(forFrame: view.frame), to: box).midY }
            func label(_ text: String) throws -> NSView { try XCTUnwrap(all(accessory.view).first { ($0 as? NSTextField)?.stringValue.hasPrefix(text) == true }, "\(mode) \(text)") }
            func rows(_ text: String, _ ids: [String]) throws {
                let expected = try middle(label(text))
                for id in ids { XCTAssertEqual(try middle(XCTUnwrap(find(id, in: accessory.view), "\(mode) \(id)")), expected, accuracy: 1, "\(mode) \(id)") }
            }
            try rows(mode == .charset ? L10n.tr("文字コードセット(C):", comment: "IDD_SETCHARSET") : L10n.tr("文字コードセット:", comment: "ファイルダイアログ"),
                     mode == .open ? ["encoding", "codePage"] : ["encoding", "codePage", "bom"])
            if mode == .save { try rows(L10n.tr("改行コード:", comment: "保存ダイアログ"), ["eol"]) }
        }
    }
}
