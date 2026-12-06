// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge
import XCTest

/// 第 74 步：第 73 步の差異表（macos/docs/phase5-step73.md）の要修の 7 項目のテスト。
/// 1 フリーカーソルの InsText、2 読み込みの警告の時機、3 文字コードの確認のパス、4 「少し滑らかにする」、
/// 8 強調キーワードの一覧の横スクロールバー、9 タイプ別設定 > ウィンドウ の見出し。
/// 10（右クリックメニューのショートカットの字）は macOS が描くもの（docs/phase5-step74.md）。
final class Step74Tests: XCTestCase {
    private var workDir: URL!
    private var documents: [SakuraDocument] = []
    private var savedSettings: [(section: String, key: String, value: String)] = []

    override func setUpWithError() throws {
        _ = TestCore.home
        _ = NSApplication.shared
        workDir = TestCore.home.appendingPathComponent("step74-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: workDir, withIntermediateDirectories: true)
        EditorTextView.messageHandler = { _ in }
    }

    override func tearDown() {
        for document in documents {
            for controller in document.windowControllers {
                controller.window?.orderOut(nil)
                document.removeWindowController(controller)
            }
        }
        documents = []
        for saved in savedSettings.reversed() {
            _ = EditorCore.setCommonSetting(saved.value, section: saved.section, key: saved.key)
        }
        savedSettings = []
        EditorTextView.messageHandler = nil
        EditorTextView.keyRepeatOverride = nil
        SakuraDocument.requestedEncodings.removeAll()
        try? FileManager.default.removeItem(at: workDir)
    }

    private func set(_ value: String, section: String = "Common", key: String) {
        savedSettings.append((section, key, EditorCore.commonSetting(section: section, key: key) ?? "0"))
        _ = EditorCore.setCommonSetting(value, section: section, key: key)
    }

    private func write(_ name: String, _ text: String) throws -> URL {
        let url = workDir.appendingPathComponent(name)
        try Data(text.utf8).write(to: url)
        return url
    }

    private func open(_ url: URL) throws -> (SakuraDocument, EditorTextView) {
        let document = try SakuraDocument(contentsOf: url, ofType: "public.plain-text")
        document.makeWindowControllers()
        documents.append(document)
        let view = try XCTUnwrap(document.windowControllers.first as? EditorWindowController).textView
        return (document, view)
    }

    private func pos(_ line: Int, _ column: Int) -> EditorPosition { EditorPosition(line: line, column: column) }

    // MARK: - 1：フリーカーソルで行末より右の InsText

    func testMacroInsTextPadsBeyondLineEnd() throws {
        set("1", key: "bIsFreeCursorMode")
        let (_, view) = try open(write("free.txt", "ab\n\nlonger line\n"))
        view.setCaret(pos(0, 2))
        view.moveRight(nil)
        view.moveRight(nil)
        XCTAssertNotNil(view.caretLayoutOverride)
        view.macroInsertText("X")
        XCTAssertEqual("ab  X\n\nlonger line\n", view.document.text, "原版 Command_INSTEXT：キャレットまで空白で埋める")
        XCTAssertEqual(0, view.caret.line)
        XCTAssertEqual(5, view.caret.column)
        // 空行でも（第 73 步 V_11FreeCursor の move.free）
        view.setCaret(pos(1, 0))
        for _ in 0..<3 { view.moveRight(nil) }
        view.macroInsertText("Y")
        XCTAssertEqual("ab  X\n   Y\nlonger line\n", view.document.text)
    }

    func testMacroInsTextPadsOnEofLine() throws {
        set("1", key: "bIsFreeCursorMode")
        let (_, view) = try open(write("eof.txt", "ab\n"))
        view.setCaret(pos(1, 0))
        for _ in 0..<3 { view.moveRight(nil) }
        XCTAssertNotNil(view.caretLayoutOverride)
        view.macroInsertText("X")
        XCTAssertEqual("ab\n   X", view.document.text, "EOF の行でも行頭から空白で埋める")
    }

    func testMacroInsTextAtLineEndWithoutFreeCursor() throws {
        set("0", key: "bIsFreeCursorMode")
        let (_, view) = try open(write("nofree.txt", "ab\ncd\n"))
        view.setCaret(pos(0, 2))
        view.macroInsertText("X")
        XCTAssertEqual("abX\ncd\n", view.document.text)
    }

    // MARK: - 2：マクロ実行中の「ロード時の変換により失われました」はその場で出る

    func testLostSomeMessageIsModalDuringMacro() throws {
        let (document, _) = try open(write("lost.txt", "abc\n"))
        // パスのないマクロ（ExecExternalMacro のコード・キーマクロ）でも同じ
        MacroHost.runningMacroDepth += 1
        defer { MacroHost.runningMacroDepth -= 1 }
        var shown: [String] = []
        let timer = Timer(timeInterval: 0.1, repeats: true) { _ in
            MainActor.assumeIsolated {
                if let modal = NSApp.modalWindow {
                    func texts(_ v: NSView) -> [String] { ((v as? NSTextField).map { [$0.stringValue] } ?? []) + v.subviews.flatMap(texts) }
                    shown += modal.contentView.map(texts) ?? []
                    NSApp.stopModal(withCode: .alertFirstButtonReturn)
                    modal.orderOut(nil)
                }
            }
        }
        RunLoop.main.add(timer, forMode: .modalPanel)
        defer { timer.invalidate() }
        document.showLostSomeMessage()
        // 戻ったときにはもう出て閉じている（マクロの次の命令はその後）
        XCTAssertTrue(shown.contains(L10n.tr("一部の文字情報が、ロード時の変換により失われました", comment: "STR_CODECHECKER_LOSESOME_ROAD")), "\(shown)")
    }

    // MARK: - 3：「前回と異なる文字コード」の確認のパス

    func testPreviousEncodingPromptShowsPathWithoutPrivate() throws {
        let file = try write("enc.txt", "日本語のテキスト\n")
        var path = file.standardizedFileURL.resolvingSymlinksInPath().path
        if !path.hasPrefix("/private/") { path = "/private" + path }
        let privateURL = URL(fileURLWithPath: path)
        try XCTSkipUnless(FileManager.default.fileExists(atPath: privateURL.path), "一時フォルダーが /private の下にない")
        let savedAsk = SakuraDocument.askUsePreviousEncoding
        defer { SakuraDocument.askUsePreviousEncoding = savedAsk }
        SakuraDocument.askUsePreviousEncoding = { _, _, _ in false }
        SakuraDocument.requestedEncodings[SakuraDocument.encodingKey(privateURL)] = ECEncodingEUC
        let (first, _) = try open(privateURL)
        first.close()
        documents.removeAll { $0 === first }
        var asked: [String] = []
        SakuraDocument.askUsePreviousEncoding = { path, _, _ in asked.append(path); return false }
        _ = try open(privateURL)
        XCTAssertEqual(1, asked.count)
        XCTAssertFalse(asked.first?.hasPrefix("/private/") ?? true, "\(asked)")
        XCTAssertEqual(SakuraDocument.displayPath(path), asked.first)
    }

    // MARK: - 4：キーリピート時のスクロール「少し滑らかにする」

    func testSmoothRepeatedScrollMovesLineByLine() throws {
        set("4", key: "nRepeatedScrollLineNum")
        let (_, view) = try open(write("smooth.txt", String(repeating: "line\n", count: 10)))
        var steps = 0
        let savedStep = EditorTextView.repeatedScrollStep
        EditorTextView.repeatedScrollStep = { _ in steps += 1 }
        defer { EditorTextView.repeatedScrollStep = savedStep }
        EditorTextView.keyRepeatOverride = true

        set("1", key: "nRepeatedScroll_Smooth")
        view.setCaret(pos(0, 0))
        view.moveDown(nil)
        XCTAssertEqual(4, view.caret.line, "同じ 4 行")
        XCTAssertEqual(3, steps, "1 行ずつ動かして間で描き直す（原版 UpdateWindow）")
        view.moveUp(nil)
        XCTAssertEqual(0, view.caret.line)
        XCTAssertEqual(6, steps)
        // 端で動けなくなったらやめる
        view.setCaret(pos(8, 0))
        steps = 0
        view.moveDown(nil)
        XCTAssertEqual(10, view.caret.line, "EOF の行まで")
        XCTAssertLessThanOrEqual(steps, 2)

        set("0", key: "nRepeatedScroll_Smooth")
        view.setCaret(pos(0, 0))
        steps = 0
        view.moveDown(nil)
        XCTAssertEqual(4, view.caret.line)
        XCTAssertEqual(0, steps, "滑らかにしないときは一度に動かす")
    }

    // MARK: - 8：強調キーワードの一覧の横スクロールバー

    func testKeywordListAlwaysShowsHorizontalScroller() throws {
        let store = CommonSettingsTests.FakeStore()
        let probe = try XCTUnwrap(CommonSettingsWindowController(store: store))
        let index = try XCTUnwrap(probe.pageIndex(named: "強調キーワード"))
        probe.cancel(nil)
        let controller = try XCTUnwrap(CommonSettingsWindowController(store: store, page: index))
        defer { controller.cancel(nil) }
        let list = try XCTUnwrap(controller.page(index).list("IDC_LIST_KEYWORD"))
        let scroll = try XCTUnwrap(list.table.enclosingScrollView)
        XCTAssertTrue(scroll.hasHorizontalScroller)
        XCTAssertEqual(.legacy, scroll.scrollerStyle, "重ねて出す形（スクロール中だけ）にしない")
    }

    // MARK: - 9：タイプ別設定 > ウィンドウ の見出し

    func testTypeWindowSectionTitlesAlignWithGroupTitles() throws {
        let definition = try XCTUnwrap(PropDialogs.load("TypeSettingsDialogs")?.pages.first { $0.dialog == "IDD_PROP_WINDOW" })
        let page = PropPage(definition: definition)
        let boxes = page.view.subviews.compactMap { $0 as? NSBox }
        func titleX(_ title: String) throws -> CGFloat {
            let box = try XCTUnwrap(boxes.first { $0.title == title }, title)
            return box.frame.minX + box.titleRect.minX
        }
        // ラベルの文字の左端（NSTextField の左の余白 2 点）
        func textX(_ text: String) throws -> CGFloat { try XCTUnwrap(page.frame(of: text), text).minX + 2 }
        XCTAssertEqual(try titleX("デフォルトの文字コード"), try textX("入力モード"), accuracy: 1)
        XCTAssertEqual(try titleX("行番号の表示"), try textX("ウィンドウ"), accuracy: 1)
        // 組枠の中のラベルは動かさない
        let inner = try XCTUnwrap(page.frame(of: "改行コード(E)"))
        XCTAssertEqual(PropPage.pointsX(8), inner.minX, accuracy: 1)
        // 同じ行に入力欄のある項目名（スクリーン の「設定の名前(N)」）も動かさない
        let screen = try XCTUnwrap(PropDialogs.load("TypeSettingsDialogs")?.pages.first { $0.dialog == "IDD_PROP_SCREEN" })
        let name = try XCTUnwrap(PropPage(definition: screen).frame(of: "設定の名前(N)"))
        XCTAssertEqual(PropPage.pointsX(5), name.minX, accuracy: 1)
    }
}
