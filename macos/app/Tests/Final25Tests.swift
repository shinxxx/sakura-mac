// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge
import XCTest

/// 全面重测第 4 次で「自動では測れない」とした 25 項目の収尾のうち、単元テストで確かめるもの：
/// 15 バージョン情報の URL を開く処理、21 日本語入力の未確定文字（下線）、23 設定 > 折り返し方法 のチェック、
/// 25 ⌃⌘F の押しっぱなし（キーの繰り返し）でフルスクリーンを何度も切り替えない。
/// 入力メソッドは切り替えない（setMarkedText を直接呼ぶ）。截图は $TMPDIR/sakura-final25-shots/
final class Final25Tests: XCTestCase {
    private var documents: [SakuraDocument] = []
    private var directory: URL!
    private var savedOpenURL: ((URL) -> Void)!

    override func setUpWithError() throws {
        _ = TestCore.home
        _ = NSApplication.shared
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("sakura-final25-shots")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        savedOpenURL = AboutPanel.openURL
    }

    override func tearDown() {
        AboutPanel.openURL = savedOpenURL
        for document in documents { document.close() }
        documents = []
    }

    private func makeView(_ text: String = "") throws -> EditorTextView {
        let document = SakuraDocument()
        NSDocumentController.shared.addDocument(document)
        document.makeWindowControllers()
        documents.append(document)
        document.showWindows()
        let view = try XCTUnwrap(document.editorWindowController?.textView)
        view.window?.makeFirstResponder(view)
        if !text.isEmpty {
            XCTAssertEqual(view.document.insert(text, at: EditorPosition(line: 0, column: 0)), .success)
            view.textChanged()
            view.setCaret(EditorPosition(line: 0, column: 0))
        }
        return view
    }

    // MARK: - 15 バージョン情報の URL

    /// 原版 IDS_AUTHOR_PAGE と同じ URL。押したときに開く処理（AboutPanel.openURL）にその URL を渡す
    func testAboutPanelOpensProjectURL() throws {
        XCTAssertEqual(AboutPanel.projectURL.absoluteString, "https://sakura-editor.github.io/")
        var opened: [URL] = []
        AboutPanel.openURL = { opened.append($0) }
        let panel = AboutPanel.shared
        XCTAssertTrue(panel.responds(to: Selector(("openProjectURL:"))))
        panel.perform(Selector(("openProjectURL:")), with: nil)
        XCTAssertEqual(opened, [AboutPanel.projectURL], "ブラウザーは開かずに、開く処理に渡った URL を確かめる")
    }

    // MARK: - 21 日本語入力の未確定文字

    /// 画像の中で、横に続く黒っぽい画素がいちばん長い長さ（ピクセル）。下線は文字よりずっと長く続く
    private func longestDarkRun(_ rep: NSBitmapImageRep, rows: Range<Int>, columns: Range<Int>) -> Int {
        var longest = 0
        for y in rows {
            var run = 0
            for x in columns {
                guard let color = rep.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) else { run = 0; continue }
                // 黒・灰色だけ（カーソル行の青い下線は数えない）
                if max(color.redComponent, color.greenComponent, color.blueComponent) < 0.45 { run += 1; longest = max(longest, run) } else { run = 0 }
            }
        }
        return longest
    }

    private func render(_ view: EditorTextView, _ name: String) throws -> NSBitmapImageRep {
        view.display()
        let rep = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: rep)
        try XCTUnwrap(rep.representation(using: .png, properties: [:])).write(to: directory.appendingPathComponent(name + ".png"))
        return rep
    }

    /// 未確定の「にほんご」は文字の位置に出て、下に線を引く。確定すると線は消え、文字が本文に入る
    func testMarkedTextIsDrawnWithUnderline() throws {
        let view = try makeView("abc\n")
        view.setCaret(EditorPosition(line: 0, column: 3))
        let notFound = NSRange(location: NSNotFound, length: 0)
        let before = try render(view, "21-before")
        let scale = CGFloat(before.pixelsWide) / view.bounds.width
        let rows = 0..<Int(view.lineHeight * 2 * scale)		// 1 行目のあたり
        let columns = 0..<before.pixelsWide
        let plainRun = longestDarkRun(before, rows: rows, columns: columns)

        view.setMarkedText("にほんご", selectedRange: NSRange(location: 4, length: 0), replacementRange: notFound)
        XCTAssertTrue(view.hasMarkedText())
        XCTAssertEqual(view.markedRange().length, 4)
        XCTAssertEqual(view.document.text, "abc\n", "未確定のあいだ本文は変えない")
        let marked = try render(view, "21-marked")
        let markedRun = longestDarkRun(marked, rows: rows, columns: columns)
        // 「にほんご」4 文字ぶんの幅の 7 割以上続く濃い横線（下線）がある
        let fourChars = view.font.pointSize * 4 * scale
        XCTAssertGreaterThan(CGFloat(markedRun), fourChars * 0.7, "未確定文字の下線：\(markedRun) px（文字なし \(plainRun) px）")

        view.insertText("日本語", replacementRange: notFound)
        XCTAssertFalse(view.hasMarkedText())
        XCTAssertEqual(view.document.text, "abc日本語\n")
        let committed = try render(view, "21-committed")
        XCTAssertLessThan(CGFloat(longestDarkRun(committed, rows: rows, columns: columns)), fourChars * 0.7, "確定したら下線は消える")
    }

    // MARK: - 23 設定 > 折り返し方法 のチェック

    /// 3 つの方法を順に選ぶと、選んだものだけにチェックが付く（原版 IsFuncChecked F_TMPWRAPNOWRAP・F_TMPWRAPSETTING・F_TMPWRAPWINDOW）
    func testWrapMenuChecksCurrentMethod() throws {
        let view = try makeView("abc\n")
        let items = [#selector(EditorTextView.wrapNone(_:)), #selector(EditorTextView.wrapSettingWidth(_:)), #selector(EditorTextView.wrapWindowWidth(_:))]
            .map { NSMenuItem(title: "", action: $0, keyEquivalent: "") }
        for (index, item) in items.enumerated() {
            view.perform(item.action, with: item)
            for (other, check) in items.enumerated() {
                XCTAssertTrue(view.validateMenuItem(check))
                XCTAssertEqual(check.state, other == index ? .on : .off, "\(item.action!) を選んだあとの \(check.action!)")
            }
        }
    }

    // MARK: - 25 ⌃⌘F の押しっぱなし

    private func keyEvent(_ view: EditorTextView, repeat isRepeat: Bool) -> NSEvent {
        NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.control, .command], timestamp: 0,
                         windowNumber: view.window?.windowNumber ?? 0, context: nil, characters: "f",
                         charactersIgnoringModifiers: "f", isARepeat: isRepeat, keyCode: 3)!
    }

    /// キーの繰り返し（押しっぱなし）の ⌃⌘F はキーを使ったことにするが、フルスクリーンは切り替えない
    func testRepeatedFullScreenKeyDoesNotToggle() throws {
        let view = try makeView()
        let window = try XCTUnwrap(view.window)
        XCTAssertFalse(window.styleMask.contains(.fullScreen))
        for _ in 0..<5 {
            XCTAssertTrue(view.handleKeyBeforeInputMethod(keyEvent(view, repeat: true)), "繰り返しのキーも本文には入れない")
        }
        RunLoop.current.run(until: Date().addingTimeInterval(1.5))
        XCTAssertFalse(window.styleMask.contains(.fullScreen), "繰り返しのキーでは切り替えない")
    }
}
