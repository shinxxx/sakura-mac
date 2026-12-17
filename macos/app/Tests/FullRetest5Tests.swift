// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge
import XCTest

/// 第 5 次全面重测で見つかった問題の修正の確認。
/// NG-1（最近使ったファイル・フォルダーが灰色のまま）は RecentFilesTests.testMainMenuRecentItemsFollowHistory
final class FullRetest5Tests: XCTestCase {
    private var documents: [SakuraDocument] = []
    private var savedLanguage = L10n.language

    override func setUpWithError() throws {
        _ = TestCore.home
        _ = NSApplication.shared
        savedLanguage = L10n.language
    }

    override func tearDown() {
        L10n.language = savedLanguage
        for document in documents { document.close() }
        documents = []
    }

    private func makeView(_ text: String) throws -> EditorTextView {
        let document = SakuraDocument()
        NSDocumentController.shared.addDocument(document)
        document.makeWindowControllers()
        documents.append(document)
        document.showWindows()
        let view = try XCTUnwrap(document.editorWindowController?.textView)
        view.window?.makeFirstResponder(view)
        XCTAssertEqual(view.document.insert(text, at: EditorPosition(line: 0, column: 0)), .success)
        view.textChanged()
        return view
    }

    // MARK: - NG-2：折り返しを変えた後の横スクロール（原版 AdjustScrollBars）

    /// 折り返さないで長い行の右端までスクロールしておく
    private func scrollToLongLineEnd(_ view: EditorTextView, columns: Int) {
        view.wrapNone(nil)
        XCTAssertEqual(view.document.viewSettings.wrapMethod, .none)
        view.setCaret(EditorPosition(line: 0, column: columns))
        view.scrollCaretToVisible()
        XCTAssertGreaterThan(view.visibleRect.minX, view.textOriginX, "行番号と行の頭が隠れるまで右へスクロールした")
    }

    /// 原版 ScrollAtH の限り：右端＋ぶら下げ余白が表示域の右に来るところ。右端が本文の幅に収まれば 0
    private func horizontalLimit(_ view: EditorTextView) -> CGFloat {
        let visible = view.visibleRect
        let right = CGFloat(view.document.rightEdgeForScrollBar(extraRight: 0))
        if visible.width - view.textOriginX >= right { return 0 }
        return max(0, view.textOriginX + right + CGFloat(view.document.wrapOverhang) - visible.width)
    }

    func testWrapWindowWidthReturnsToLeftEdge() throws {
        let view = try makeView(String(repeating: "x", count: 400) + "\nabc\n")
        scrollToLongLineEnd(view, columns: 400)
        view.wrapWindowWidth(nil)	// 折り返し方法 > 右端で折り返す
        XCTAssertEqual(view.document.viewSettings.wrapMethod, .windowWidth)
        XCTAssertEqual(view.visibleRect.minX, 0, "横スクロールが要らなくなったので左端へ（行番号が見える）")
    }

    func testWrapWidthToggleToWindowWidthReturnsToLeftEdge() throws {
        let view = try makeView(String(repeating: "x", count: 400) + "\nabc\n")
        scrollToLongLineEnd(view, columns: 400)
        // 設定 > 折り返し桁数（F_WRAPWINDOWWIDTH）。折り返さないときは「N 桁（右端）」（第 5 次全面重测で見つけた手順）
        let item = NSMenuItem(title: "", action: #selector(EditorTextView.wrapWindowWidthToggle(_:)), keyEquivalent: "")
        item.tag = 31140
        XCTAssertTrue(view.validateMenuItem(item))
        XCTAssertTrue(item.title.contains("右端"), item.title)
        view.wrapWindowWidthToggle(item)
        XCTAssertEqual(view.document.viewSettings.wrapMethod, .settingWidth)
        XCTAssertEqual(view.visibleRect.minX, 0, "右端の桁数で折り返したので左端へ")
    }

    func testWrapStillWiderKeepsWithinOriginalLimit() throws {
        let view = try makeView(String(repeating: "x", count: 400) + "\nabc\n")
        scrollToLongLineEnd(view, columns: 400)
        // 表示域より広い桁数で折り返す：まだ横スクロールは要るが、原版 ScrollAtH の限りより右には行かない
        let columns = view.document.wrapColumns(forWidth: Int(view.visibleRect.width - view.textOriginX)) + 30
        XCTAssertTrue(view.changeLayout { view.document.setWrap(.settingWidth, columns: columns) })
        let limit = horizontalLimit(view)
        XCTAssertGreaterThan(limit, 0, "まだ横スクロールが要る")
        XCTAssertLessThanOrEqual(view.visibleRect.minX, limit + 0.5)
    }

    func testWideningWindowReturnsToLeftEdge() throws {
        let view = try makeView(String(repeating: "y", count: 100) + "\nabc\n")
        let window = try XCTUnwrap(view.window)
        // 長い行が少しだけはみ出す幅にする
        let charWidth = CGFloat(view.document.charWidth)
        let scrollWidth = try XCTUnwrap(view.enclosingScrollView).frame.width
        let extra = window.frame.width - scrollWidth
        window.setContentSize(NSSize(width: view.textOriginX + 90 * charWidth + extra, height: window.contentLayoutRect.height))
        scrollToLongLineEnd(view, columns: 100)
        // 広げて全部が収まる：原版 OnSize → AdjustScrollBars で左端へ
        window.setContentSize(NSSize(width: view.textOriginX + 130 * charWidth + extra, height: window.contentLayoutRect.height))
        XCTAssertEqual(horizontalLimit(view), 0)
        XCTAssertEqual(view.visibleRect.minX, 0, "広げて横スクロールが要らなくなったので左端へ")
    }

    // MARK: - NG-3：文字コードの窓口の値の列（原版 STR_ERR_DLGEDITWND13 の \t\t）

    /// 「名前\t値」の各行の値の頭の x と、名前の右端の x
    private func columns(_ text: NSAttributedString) -> (values: [CGFloat], labelEnds: [CGFloat]) {
        let storage = NSTextStorage(attributedString: text)
        let layout = NSLayoutManager()
        let container = NSTextContainer(size: NSSize(width: 4000, height: 4000))
        container.lineFragmentPadding = 0
        layout.addTextContainer(container)
        storage.addLayoutManager(layout)
        layout.ensureLayout(for: container)
        var values: [CGFloat] = []
        var labelEnds: [CGFloat] = []
        var start = 0
        for line in text.string.components(separatedBy: "\n") {
            let ns = line as NSString
            var tab = ns.range(of: "\t")
            if tab.location != NSNotFound {
                // 続くタブの後ろが値の頭
                while tab.location + tab.length < ns.length, ns.character(at: tab.location + tab.length) == 0x09 { tab.length += 1 }
                let valueGlyph = layout.glyphIndexForCharacter(at: start + tab.location + tab.length)
                values.append(layout.lineFragmentRect(forGlyphAt: valueGlyph, effectiveRange: nil).minX + layout.location(forGlyphAt: valueGlyph).x)
                let labelRange = layout.glyphRange(forCharacterRange: NSRange(location: start, length: tab.location), actualCharacterRange: nil)
                labelEnds.append(layout.boundingRect(forGlyphRange: labelRange, in: container).maxX)
            }
            start += ns.length + 1
        }
        return (values, labelEnds)
    }

    private func codeBoxMessage() -> String {
        let format = L10n.tr("文字:\t\t%@ (%@)\n\nSJIS:\t\t%@\nJIS:\t\t%@\nEUC:\t\t%@\nLatin1:\t\t%@\nUTF-16:\t\t%@\nUTF-8:\t\t%@\nCESU-8:\t\t%@",
                             comment: "STR_ERR_DLGEDITWND13")
        return String(format: format, "あ", "U+3042", "82A0", "2422", "A4A2", "-", "U+3042", "E38182", "E38182")
    }

    private func assertAligned(_ text: NSAttributedString, _ name: String, file: StaticString = #filePath, line: UInt = #line) {
        let (values, labelEnds) = columns(text)
        XCTAssertEqual(values.count, 8, "\(name)：文字・SJIS・JIS・EUC・Latin1・UTF-16・UTF-8・CESU-8", file: file, line: line)
        guard let first = values.first else { return }
        for (i, x) in values.enumerated() {
            XCTAssertEqual(x, first, accuracy: 0.5, "\(name)：\(i + 1) 行目の値の列が違う \(values)", file: file, line: line)
        }
        XCTAssertGreaterThan(first, labelEnds.max() ?? 0, "\(name)：値はいちばん長い名前より右", file: file, line: line)
    }

    func testCodeBoxValuesAlignedInAllLanguages() {
        for language in L10n.languages {
            L10n.language = language
            let message = codeBoxMessage()
            for size: CGFloat in [NSFont.smallSystemFontSize, NSFont.systemFontSize, 20] {
                assertAligned(EditorTextView.alignedCodeBoxText(message, font: .systemFont(ofSize: size)), "\(language) \(size)pt")
            }
        }
    }

    private func textField(in view: NSView?, _ identifier: NSUserInterfaceItemIdentifier) -> NSTextField? {
        guard let view else { return nil }
        if let field = view as? NSTextField, field.identifier == identifier { return field }
        return view.subviews.lazy.compactMap { self.textField(in: $0, identifier) }.first
    }

    func testCodeBoxAlertTextIsAligned() throws {
        for language in L10n.languages {
            L10n.language = language
            let message = codeBoxMessage()
            let alert = EditorTextView.makeCodeBox(message)
            let field = try XCTUnwrap(textField(in: alert.window.contentView, EditorTextView.codeBoxTextIdentifier), "そろえた説明の文字欄（\(language)）")
            assertAligned(field.attributedStringValue, "窓口の文字（\(language)）")
            // 値はそのまま（タブが 1 つになっただけ）
            XCTAssertEqual(field.stringValue.replacingOccurrences(of: "\t", with: ""), message.replacingOccurrences(of: "\t", with: ""))
            // 値の列まで文字欄に収まる（右に切れない）
            let (values, _) = columns(field.attributedStringValue)
            XCTAssertLessThan(values.first ?? .infinity, field.frame.width, language)
        }
    }
}
