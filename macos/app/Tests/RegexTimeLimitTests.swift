// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge
import XCTest

/// 正規表現の検索に時間がかかりすぎるとき（1.0.2，卡死测试）。
///
/// (a+)+$ のように繰り返しを重ねた式は、一致しないと分かるまでに何日もかかる行がある。前は App ごと止まって、終了するしかなかった。
/// 今は 3 秒（ここでは 0.2 秒）で途中でやめて知らせる：次・前を検索、置換、すべて置換、該当行マーク、インクリメンタルサーチ、
/// ルールファイルのアウトライン解析、正規表現キーワードの色。
/// 核心库の側（どこで止まるか、Grep、普通の検索は止まらないこと）は macos/core/tests/test-mac-hang.cpp
final class RegexTimeLimitTests: XCTestCase {
    private var window: NSWindow!
    private var view: EditorTextView!
    private var savedSettings: EditorSearchSettings!
    /// 表示したメッセージ（nil は音だけ）
    private var messages: [String?] = []
    private var folder: URL!
    private var savedTypeSettings: [String: String] = [:]

    private static let timedOut = "検索に時間がかかりすぎるため、途中でやめました。\n"
        + "(a+)+ のように繰り返しを重ねた正規表現は、行の中身によってはとても時間がかかります。検索文字列を見直してください。"
    /// 一致しないと分かるまでに 2 の 40 乗ほどの手間がかかる式と行
    private static let slowPattern = "(a+)+$"
    private static let slowLine = String(repeating: "a", count: 40) + "!"

    override func setUpWithError() throws {
        _ = TestCore.home
        _ = NSApplication.shared
        EditorCore.setRegexTimeLimitForTesting(200)
        savedSettings = EditorCore.searchSettings
        let settings = EditorCore.searchSettings
        settings.options = []
        settings.notifyNotFound = true
        settings.searchAll = false
        settings.selectedArea = false
        settings.inheritKeyOtherView = true
        EditorCore.searchSettings = settings
        messages = []
        EditorTextView.messageHandler = { [unowned self] in messages.append($0) }
        folder = TestCore.home.appendingPathComponent("regex-limit-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        let document = try XCTUnwrap(EditorDocument())
        window = NSWindow(contentRect: NSRect(x: 200, y: 200, width: 600, height: 400),
                          styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
        view = EditorTextView(document: document)
        scrollView.documentView = view
        window.contentView = scrollView
        window.makeFirstResponder(view)
        view.contentDidChange()
    }

    override func tearDown() {
        EditorCore.setRegexTimeLimitForTesting(0)
        view.isearchExit()
        EditorTextView.messageHandler = nil
        EditorCore.searchSettings = savedSettings
        if !savedTypeSettings.isEmpty { setType(savedTypeSettings) }
        savedTypeSettings = [:]
        window.close()
        window = nil
        view = nil
        try? FileManager.default.removeItem(at: folder)
    }

    // MARK: - 補助

    private func pos(_ line: Int, _ column: Int) -> EditorPosition { EditorPosition(line: line, column: column) }

    /// 中身を入れ替えて、検索の式を (a+)+$ にする
    private func load(_ text: String, caret: EditorPosition = EditorPosition(line: 0, column: 0), key: String = slowPattern) {
        view.document.delete(EditorRange(from: pos(0, 0), to: view.document.endPosition))
        XCTAssertEqual(view.document.insert(text, at: pos(0, 0)), .success)
        view.contentDidChange()
        view.setCaret(caret)
        EditorCore.addSearchKey(key)
        view.setSearchKey(key, options: .regularExpression)
        messages = []
    }

    private func setNotify(_ on: Bool) {
        let settings = EditorCore.searchSettings
        settings.notifyNotFound = on
        EditorCore.searchSettings = settings
    }

    /// この文書のタイプ別設定を変える（tearDown で戻す）
    private func setType(_ values: [String: String]) {
        let index = view.document.typeIndex
        for key in values.keys where savedTypeSettings[key] == nil { savedTypeSettings[key] = EditorCore.commonSetting(section: "Types(\(index))", key: key) ?? "" }
        XCTAssertTrue(EditorCore.setCommonSettings(values, section: "Types(\(index))"))
        _ = view.document.applyTypeSettingChange(index)
        view.contentDidChange()
    }

    /// body が 5 秒かからない（前はいつまでも終わらなかった）
    private func quickly(file: StaticString = #filePath, line: UInt = #line, _ body: () throws -> Void) rethrows {
        let start = Date()
        try body()
        XCTAssertLessThan(Date().timeIntervalSince(start), 5, file: file, line: line)
    }

    private func replaceOptions(selectedArea: Bool = false) -> EditorReplaceOptions {
        EditorReplaceOptions(search: .regularExpression, target: .selection, paste: false, searchAll: false, consecutiveAll: false, selectedArea: selectedArea)
    }

    /// キャレットと選択範囲
    private var place: [Int] {
        let selection = view.selection
        return [view.caret.line, view.caret.column, selection?.from.line ?? -1, selection?.from.column ?? -1, selection?.to.line ?? -1, selection?.to.column ?? -1]
    }

    // MARK: - 検索

    /// 次・前を検索：知らせる（「見つからないときにメッセージを表示」がなしでも）。カーソルと選択は見つからないときと同じ
    func testSearching() {
        let text = "bcd\n\(Self.slowLine)\nbcd\n"
        for forward in [true, false] {
            for selected in [false, true] {
                let search = { [unowned self] in forward ? view.searchNextCommand() : view.searchPrevCommand() }
                let start = pos(forward ? 0 : 2, 1)
                load(text, caret: start, key: "xyz")
                if selected { view.setSelection(from: start, to: pos(start.line, 3)) }
                search()
                XCTAssertEqual(messages.count, 1)
                let notFound = place

                for notify in [true, false] {
                    setNotify(notify)
                    load(text, caret: start)
                    if selected { view.setSelection(from: start, to: pos(start.line, 3)) }
                    quickly { search() }
                    XCTAssertEqual(messages, [Self.timedOut], "forward \(forward)・selected \(selected)・notify \(notify)")
                    XCTAssertEqual(place, notFound, "forward \(forward)・selected \(selected)・notify \(notify)")
                }
                setNotify(true)
            }
        }
        // 見つかる所まではふつうに見つかる
        load("aaa\n\(Self.slowLine)\n")
        view.searchNextCommand()
        XCTAssertEqual(messages, [])
        XCTAssertEqual(place, [0, 0, 0, 0, 0, 3])
    }

    /// インクリメンタルサーチ：ステータスバーに出す。前に見つかった所のまま、続けて打てる
    func testIncrementalSearch() {
        load(Self.slowLine + "\n")
        XCTAssertTrue(CommandTable.perform(30983, from: view))	// F_ISEARCH_REGEXP_NEXT
        view.insertText("(a+)+", replacementRange: NSRange(location: NSNotFound, length: 0))
        XCTAssertEqual(place, [0, 0, 0, 0, 0, 40])
        quickly { view.insertText("$", replacementRange: NSRange(location: NSNotFound, length: 0)) }
        XCTAssertTrue(view.statusMessage.contains(" (時間がかかりすぎるため、途中でやめました)"), view.statusMessage)
        XCTAssertEqual(place, [0, 0, 0, 0, 0, 40])
        XCTAssertEqual(messages, [], "確認の窓口は出さない")
        view.doCommand(by: #selector(NSResponder.deleteBackward(_:)))
        XCTAssertEqual(view.searchState.key, "(a+)+")
        XCTAssertFalse(view.statusMessage.contains("途中でやめました"), view.statusMessage)
    }

    /// 該当行マーク：そこまでの行にはマークが付く
    func testBookmarkPattern() {
        load("aaa\n\(Self.slowLine)\naaa\n")
        quickly { view.bookmarkPattern(nil) }
        XCTAssertEqual(messages, [Self.timedOut])
        XCTAssertTrue(view.document.isBookmarked(0))
        XCTAssertFalse(view.document.isBookmarked(1))
        // 普通の式では知らせない
        load("aaa\n\(Self.slowLine)\naaa\n", key: "^a+")
        view.bookmarkPattern(nil)
        XCTAssertEqual(messages, [])
        XCTAssertTrue(view.document.isBookmarked(2))
    }

    // MARK: - 置換

    /// 置換：一つ目は置き換えて、次を探す途中でやめた。そのあとの置換は何も変えない
    func testReplacing() {
        load("aaa\n\(Self.slowLine)\n")
        quickly { XCTAssertTrue(view.replaceCommand("X", options: replaceOptions())) }
        XCTAssertEqual(view.document.text, "X\n\(Self.slowLine)\n")
        XCTAssertEqual(messages, [Self.timedOut])
        messages = []
        quickly { XCTAssertTrue(view.replaceCommand("X", options: replaceOptions())) }
        XCTAssertEqual(view.document.text, "X\n\(Self.slowLine)\n")
        XCTAssertEqual(messages, [Self.timedOut])
        XCTAssertEqual(view.document.undo(), .success)
        XCTAssertEqual(view.document.text, "aaa\n\(Self.slowLine)\n")
    }

    /// すべて置換（文書全体・選択範囲）：それまでに置き換えた分は残り、1 回の取り消しで戻る
    func testReplacingAll() {
        for selectedArea in [false, true] {
            load("aaa\naa\n\(Self.slowLine)\naaa\n")
            if selectedArea { view.setSelection(from: pos(0, 0), to: view.document.endPosition) }
            quickly { XCTAssertEqual(view.replaceAllCommand("X", options: replaceOptions(selectedArea: selectedArea)), 2, "\(selectedArea)") }
            XCTAssertEqual(messages, [Self.timedOut], "\(selectedArea)")
            XCTAssertEqual(view.document.text, "X\nX\n\(Self.slowLine)\naaa\n", "\(selectedArea)")
            XCTAssertEqual(view.document.undo(), .success)
            XCTAssertEqual(view.document.text, "aaa\naa\n\(Self.slowLine)\naaa\n", "\(selectedArea)")
        }
    }

    // MARK: - アウトライン解析・色

    func testRuleFileOutline() throws {
        let rule = folder.appendingPathComponent("slow.rul")
        try Data(";Mode=Regex\n^x /// one\n(a+)+$ /// two\n".utf8).write(to: rule)
        load("x1\n\(Self.slowLine)\nx2\n")
        setType(["szOutlineRuleFilename": rule.path])
        quickly {
            let result = view.analyzeOutlineWithAccess(.ruleFile)
            XCTAssertEqual(result.items.count, 1, "それまでに見つけた分は出す")
        }
        XCTAssertEqual(view.statusMessage.trimmingCharacters(in: .whitespaces), "ルールファイルの正規表現に時間がかかりすぎるため、アウトライン解析を途中でやめました")
        XCTAssertEqual(messages, [])
    }

    private func draw() {
        quickly {
            view.needsDisplay = true
            if let bitmap = view.bitmapImageRepForCachingDisplay(in: view.visibleRect) { view.cacheDisplay(in: view.visibleRect, to: bitmap) }
        }
        waitForMainQueue()	// 知らせるのは描き終わってから
    }

    /// slowPattern の正規表現キーワード。色が「表示しない」のキーワードは調べない
    private static let slowKeyword = ["bUseRegexKeyword": "1", "RxKey[000]": "RK1,/\(slowPattern)/k", "C[RK1]": "1,0,0000ff,f0fbff,0"]

    /// 正規表現キーワード：その色付けをやめて、一度だけ知らせる。タイプ別設定を変えたら、また使ってみる
    func testRegexKeyword() {
        load(String(repeating: Self.slowLine + "\n", count: 30))
        view.sendStatusMessage("")
        let slow = "時間がかかりすぎる正規表現キーワードがあるので、その色付けをやめました"
        setType(Self.slowKeyword)
        draw()
        XCTAssertEqual(view.statusMessage.trimmingCharacters(in: .whitespaces), slow)
        view.sendStatusMessage("")
        view.setCaret(pos(1, 0))
        view.insertText("b", replacementRange: NSRange(location: NSNotFound, length: 0))
        draw()
        XCTAssertEqual(view.statusMessage, "", "一度だけ")
        setType(["RxKey[000]": "RK1,/a+/k"])
        draw()
        XCTAssertEqual(view.statusMessage, "")
        setType(["RxKey[000]": "RK1,/\(Self.slowPattern)/k"])
        draw()
        XCTAssertEqual(view.statusMessage.trimmingCharacters(in: .whitespaces), slow, "設定を変えたら、また使ってみる")
        XCTAssertEqual(messages, [])
    }

    /// 描くのに少し時間がかかるだけのキーワード・検索文字列：何度打って描いても色が付いたまま（時間は 1 回描くごとに計る）
    func testUsableRegexColorsAreKept() {
        EditorCore.setRegexTimeLimitForTesting(0)	// 本当の上限：1 回描く間に 1 秒まで
        // slowPattern と同じ速さで、書き方の違う式：testRegexKeyword で使うのをやめた式は、App が終わるまで長くは待たない（CRegexKeyword::SetTime）
        setType(Self.slowKeyword.merging(["RxKey[000]": "RK1,/(?:\(Self.slowPattern))/k"]) { $1 })
        // 色分けに 40〜80 ミリ秒かかる行（a が 1 つ増えると 2 倍になる）
        for length in 12..<40 {
            load(String(repeating: "a", count: length) + "!\naaa\n")
            view.document.beginColoring()
            let start = Date()
            _ = view.document.syntaxColors(line: 0)
            if Date().timeIntervalSince(start) >= 0.04 { break }
        }
        view.searchState.markOn = true
        view.setCaret(pos(1, 3))
        for _ in 0..<15 {	// 合計 1.2 秒以上
            view.insertText("a", replacementRange: NSRange(location: NSNotFound, length: 0))
            draw()
            view.doCommand(by: #selector(NSResponder.deleteBackward(_:)))
            draw()
        }
        XCTAssertFalse(view.document.hasSlowRegexKeyword)
        XCTAssertFalse(view.document.syntaxColors(line: 1).isEmpty)
        XCTAssertFalse(view.document.searchMarks(line: 1, key: Self.slowPattern, options: .regularExpression).isEmpty)
    }
}

/// 1 行がとても長いファイル（1.0.2，卡死测试）：512 MB を超える行は、読んでいる途中で App ごと終了した。開かずに知らせる。
/// ここでは上限を 1,000 バイトにする
final class LongLineFileTests: XCTestCase {
    private var folder: URL!
    private var savedPresent: ((Error) -> Void)!
    private var errors: [CocoaError] = []
    private var documents: [SakuraDocument] = []
    private static let reason = "改行のない部分が長すぎます（1 行は 512 MB まで）。"

    override func setUpWithError() throws {
        _ = TestCore.home
        _ = NSApplication.shared
        folder = TestCore.home.appendingPathComponent("long-line-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        savedPresent = SakuraDocument.presentReadError
        SakuraDocument.presentReadError = { [unowned self] in self.errors.append($0 as? CocoaError ?? CocoaError(.featureUnsupported)) }
        EditorCore.setMaxLineBytesForTesting(1000)
    }

    override func tearDown() {
        EditorCore.setMaxLineBytesForTesting(0)
        SakuraDocument.presentReadError = savedPresent
        documents.forEach { $0.close() }
        documents = []
        try? FileManager.default.removeItem(at: folder)
    }

    private func file(_ name: String, _ text: String) throws -> URL {
        let url = folder.appendingPathComponent(name)
        try Data(text.utf8).write(to: url)
        return url
    }

    private func check(_ error: CocoaError?, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(error?.code, .fileReadTooLarge, file: file, line: line)
        XCTAssertEqual((error as NSError?)?.localizedRecoverySuggestion, Self.reason, file: file, line: line)
    }

    func testOpening() throws {
        let long = try file("long.txt", "short\n" + String(repeating: "x", count: 3000) + "\n")
        XCTAssertThrowsError(try SakuraDocument(contentsOf: long, ofType: "public.plain-text")) { check($0 as? CocoaError) }
        XCTAssertNoThrow(try SakuraDocument(contentsOf: try file("ok.txt", String(repeating: String(repeating: "x", count: 900) + "\n", count: 5)), ofType: "public.plain-text"))
    }

    /// 開いている窓口で開き直す・閉じて開く：前の内容をなくさない・(無題) に戻る
    func testReopening() throws {
        let url = try file("a.txt", "before\n")
        let document = try SakuraDocument(contentsOf: url, ofType: "public.plain-text")
        document.makeWindowControllers()
        documents.append(document)
        document.fileSafety.stop()
        _ = try file("a.txt", String(repeating: "x", count: 3000))
        document.reopen(encoding: ECEncodingUTF8, confirm: false)
        XCTAssertEqual(errors.count, 1)
        check(errors.last)
        XCTAssertEqual(document.editor.text, "before\n")

        document.replace(with: try file("b.txt", String(repeating: "x", count: 3000)))
        XCTAssertEqual(errors.count, 2)
        check(errors.last)
        XCTAssertNil(document.fileURL)
        XCTAssertEqual(document.editor.text, "")
    }
}
