// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge
import XCTest

/// 性能第 9 步：すべて置換の速い進め方（置換が多いと分かったら、行のデータだけ書き換えて最後に全体のレイアウトを 1 回作り直す）。
/// 画面から見た動き（「置換中」の進み具合・中止・結果・キャレット・取り消し）が、1 つずつレイアウトを直す進め方
/// （第 8 步までの処理）と同じことを確かめる。文書・レイアウト・取り消しバッファの中身の比較は核心库の
/// test-mac-replace-fast.cpp
final class ReplaceAllFastTests: XCTestCase {
    private var window: NSWindow!
    private var view: EditorTextView!
    private var savedSettings: EditorSearchSettings!

    override func setUpWithError() throws {
        _ = TestCore.home
        _ = NSApplication.shared
        savedSettings = EditorCore.searchSettings
        let settings = EditorCore.searchSettings
        settings.options = []
        settings.notifyNotFound = true
        settings.searchAll = false
        settings.consecutiveAll = false
        settings.selectedArea = false
        EditorCore.searchSettings = settings
        EditorTextView.messageHandler = { _ in }
    }

    override func tearDown() {
        EditorDocument.setReplaceAllPathForTest(0)
        ReplaceRunningPanel.showDelay = 0.3
        ReplaceRunningPanel.onUpdate = nil
        EditorTextView.messageHandler = nil
        EditorCore.searchSettings = savedSettings
        window?.close()
        window = nil
        view = nil
    }

    /// 新しい窓口に text を入れる
    private func open(_ text: String) throws {
        window?.close()
        let document = try XCTUnwrap(EditorDocument())
        window = NSWindow(contentRect: NSRect(x: 200, y: 200, width: 600, height: 400), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
        view = EditorTextView(document: document)
        scrollView.documentView = view
        window.contentView = scrollView
        window.makeFirstResponder(view)
        XCTAssertEqual(view.document.insert(text, at: EditorPosition(line: 0, column: 0)), .success)
        view.contentDidChange()
        view.setCaret(EditorPosition(line: 0, column: 0))
    }

    private let options = EditorReplaceOptions(search: [], target: .selection, paste: false, searchAll: false,
                                               consecutiveAll: false, selectedArea: false)

    /// 1 回のすべて置換の、画面から見える結果
    private struct Outcome: Equatable {
        var result: Int?
        var counts: [String] = []        // 「置換中」に出た置換の数（同じ数の続きは 1 つにまとめる）
        var progressIncreases = true
        var lastProgress = 0.0
        var title = ""
        var visible = true
        var closed = false
        var text = ""
        var caret = ""
        var layoutLines = 0
        var modified = false
        var undone = ""
        var undoCaret = ""
        var canUndoMore = false
    }

    /// path：0 自動、1 いつも 1 つずつレイアウトを直す。cancelAt：この回の更新で「キャンセル」を押す
    private func run(path: Int, text: String, key: String, replacement: String, cancelAt: Int?,
                     during: ((Int) -> Void)? = nil) throws -> (Outcome, fastCount: Int) {
        try open(text)
        EditorCore.addSearchKey(key)
        view.setSearchKey(key, options: [])
        ReplaceRunningPanel.showDelay = 0
        var o = Outcome()
        var updates = 0
        var progress: [Double] = []
        ReplaceRunningPanel.onUpdate = { panel in
            updates += 1
            if o.counts.last != panel.countText { o.counts.append(panel.countText) }
            progress.append(panel.progressBar?.doubleValue ?? -1)
            o.title = panel.window?.title ?? ""
            o.visible = o.visible && panel.window?.isVisible == true
            during?(updates)
            if updates == cancelAt { panel.pressCancel() }
        }
        EditorDocument.setReplaceAllPathForTest(path)
        o.result = view.replaceAllCommand(replacement, options: options)
        EditorDocument.setReplaceAllPathForTest(0)
        ReplaceRunningPanel.onUpdate = nil
        let fastCount = EditorDocument.lastReplaceAllFastCountForTest()
        o.progressIncreases = progress.sorted() == progress
        o.lastProgress = progress.last ?? -1
        o.closed = ReplaceRunningPanel.last?.window?.isVisible == false
        o.text = view.document.text
        o.caret = "\(view.caret.line):\(view.caret.column)"
        o.layoutLines = view.document.layoutLineCount
        o.modified = view.document.isModified
        view.undo(nil)
        o.undone = view.document.text
        o.undoCaret = "\(view.caret.line):\(view.caret.column)"
        view.undo(nil)	// 文書を入れた挿入
        o.canUndoMore = view.document.canUndo
        return (o, fastCount)
    }

    private func lines(_ n: Int) -> String {
        (0..<n).map { "\($0) a b a\r\n" }.joined() + "end a"
    }

    // 最後まで置換：「置換中」に出る数・進み具合・結果・キャレット・取り消しが同じ
    func testProgressAndResultAreTheSameOnBothPaths() throws {
        let text = lines(1500)
        let (slow, slowFast) = try run(path: 1, text: text, key: "a", replacement: "xy", cancelAt: nil)
        let (auto, autoFast) = try run(path: 0, text: text, key: "a", replacement: "xy", cancelAt: nil)
        XCTAssertEqual(slowFast, 0)
        XCTAssertEqual(autoFast, 3001 - 50, "50 個置換したところで先を数えて、残りはレイアウトを直さない")
        XCTAssertEqual(auto, slow)
        XCTAssertEqual(slow.result, 3001)
        XCTAssertEqual(slow.title, "置換中")
        XCTAssertTrue(slow.visible)
        XCTAssertTrue(slow.closed, "終わったら閉じる")
        XCTAssertEqual(slow.counts.first, "0")
        XCTAssertEqual(slow.counts.last, "3000", "置換を続ける前に出す：最後は 3000")
        XCTAssertEqual(slow.counts.count, 3001, "置換のたびに 1 つずつ増える")
        XCTAssertTrue(slow.progressIncreases, "進捗は増えるだけ")
        XCTAssertTrue(slow.text.hasPrefix("0 xy b xy\r\n1 xy b xy\r\n"))
        XCTAssertTrue(slow.text.hasSuffix("end xy"))
        XCTAssertEqual(slow.caret, "1500:6", "最後に置換した文字の後")
        XCTAssertEqual(slow.undone, text, "取り消しは 1 歩")
        XCTAssertEqual(slow.undoCaret, "0:2", "取り消すと最初の一致の位置")
        XCTAssertFalse(slow.canUndoMore)
    }

    // 途中で中止：中止までに置換した数・文書・キャレット・取り消しが同じ（速い進め方に切り替わった後の中止）
    func testCancelIsTheSameOnBothPaths() throws {
        let text = lines(1500)
        let (slow, slowFast) = try run(path: 1, text: text, key: "a", replacement: "x\r\ny", cancelAt: 400)
        let (auto, autoFast) = try run(path: 0, text: text, key: "a", replacement: "x\r\ny", cancelAt: 400)
        XCTAssertEqual(slowFast, 0)
        XCTAssertEqual(autoFast, 399 - 50)
        XCTAssertEqual(auto, slow)
        XCTAssertEqual(slow.result, 399, "キャンセルまでに置換した数")
        XCTAssertEqual(slow.counts.last, "399")
        XCTAssertTrue(slow.text.hasPrefix("0 x\r\ny b x\r\ny\r\n1 x\r\ny b x\r\ny\r\n"))
        XCTAssertTrue(slow.text.hasSuffix("\r\n200 a b a\r\n" + (201..<1500).map { "\($0) a b a\r\n" }.joined() + "end a"), "中止した後ろはそのまま")
        XCTAssertEqual(slow.layoutLines, 1501 + 399)
        XCTAssertEqual(slow.undone, text)
        // 切り替わる前（50 個より前）の中止
        let (slow2, _) = try run(path: 1, text: text, key: "a", replacement: "x", cancelAt: 10)
        let (auto2, auto2Fast) = try run(path: 0, text: text, key: "a", replacement: "x", cancelAt: 10)
        XCTAssertEqual(auto2Fast, 0)
        XCTAssertEqual(auto2, slow2)
        XCTAssertEqual(slow2.result, 9)
    }

    // 置換の途中（行のデータだけ書き換えていて、レイアウトがまだない間）に画面を描いても落ちない。終わった後は置換後の文書を描く
    func testDrawingInTheMiddleIsSafe() throws {
        let text = lines(1500)
        var drawsInMiddle = 0
        let (o, fastCount) = try run(path: 0, text: text, key: "a", replacement: "x\r\ny", cancelAt: nil) { [unowned self] update in
            guard update == 600 || update == 2000 else { return }
            let before = EditorTextView.drawPasses
            let rep = view.bitmapImageRepForCachingDisplay(in: view.visibleRect)!
            view.cacheDisplay(in: view.visibleRect, to: rep)
            drawsInMiddle += EditorTextView.drawPasses - before
            _ = view.document.layoutLineCount
            _ = view.document.layoutLine(at: 0)
        }
        XCTAssertGreaterThan(fastCount, 2000)
        XCTAssertGreaterThanOrEqual(drawsInMiddle, 2, "途中で描いた")
        XCTAssertEqual(o.result, 3001)
        XCTAssertEqual(o.layoutLines, 1501 + 3001, "終わった後のレイアウトは置換後の文書")
        XCTAssertEqual(o.undone, text)
    }

    // 「置換中」が入力を処理している間、編集画面は自分からは描き直さない（レイアウトのない文書を画面に出さない）
    func testEditorIsNotRedrawnWhileReplacing() throws {
        let text = lines(1500)
        var draws = 0
        var last = 0
        let (o, fastCount) = try run(path: 0, text: text, key: "a", replacement: "xy", cancelAt: nil) { [unowned self] update in
            if update == 1 {
                last = EditorTextView.drawPasses
            } else {
                draws += EditorTextView.drawPasses - last
                last = EditorTextView.drawPasses
            }
            if update == 100 { view.needsDisplay = true }
        }
        XCTAssertGreaterThan(fastCount, 2000)
        XCTAssertEqual(o.result, 3001)
        XCTAssertEqual(draws, 0)
    }
}
