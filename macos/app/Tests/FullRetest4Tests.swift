// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge
import XCTest

/// 第 4 次全面重测で見つけた問題の単体テスト：
/// 無題・未変更の窓口からの「開く」は同じ窓口に読む、「絵文字と記号」で選択した文字が消えない、
/// 編集メニューの「元に戻す」「やり直し」の名前、ダイアログの Return（入力できるコンボボックス・読むだけの文字の表示）、
/// ライセンス情報の Esc、長い行のあと行の先頭へ戻ると行番号が見える。
final class FullRetest4Tests: XCTestCase {
    private var workDir: URL!
    private var documents: [SakuraDocument] = []

    override func setUpWithError() throws {
        _ = TestCore.home
        _ = NSApplication.shared
        workDir = TestCore.home.appendingPathComponent("retest4-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: workDir, withIntermediateDirectories: true)
    }

    override func tearDown() {
        for document in documents {
            NSDocumentController.shared.removeDocument(document)
            document.close()
        }
        documents = []
        LicenseWindowController.shared.closeWindow(nil)
        try? FileManager.default.removeItem(at: workDir)
    }

    private func untitled() -> SakuraDocument {
        let document = SakuraDocument()
        document.makeWindowControllers()
        documents.append(document)
        return document
    }

    private func view(_ document: SakuraDocument) throws -> EditorTextView {
        try XCTUnwrap(document.editorWindowController?.textView)
    }

    private func keyEvent(_ keyCode: UInt16, _ chars: String, _ flags: NSEvent.ModifierFlags = []) throws -> NSEvent {
        try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0,
                                       windowNumber: 0, context: nil, characters: chars,
                                       charactersIgnoringModifiers: chars, isARepeat: false, keyCode: keyCode))
    }

    // MARK: - NG-1 開く

    func testOpenLoadsIntoUnmodifiedUntitledWindow() throws {
        let controller = try XCTUnwrap(NSDocumentController.shared as? SakuraDocumentController)
        let url = workDir.appendingPathComponent("reuse.txt")
        try Data("reuse me\r\n".utf8).write(to: url)
        let blank = untitled()
        controller.addDocument(blank)
        XCTAssertTrue(blank.isAcceptLoad)
        let before = controller.documents.count
        controller.openChosenFiles([url], from: blank)
        XCTAssertEqual(blank.fileURL?.lastPathComponent, "reuse.txt", "無題・未変更の窓口に読む（原版 IsAcceptLoad）")
        XCTAssertEqual(try view(blank).document.text, "reuse me\r\n")
        XCTAssertEqual(controller.documents.count, before, "新しい窓口は開かない")
    }

    func testOpenFromModifiedUntitledWindowKeepsIt() throws {
        let controller = try XCTUnwrap(NSDocumentController.shared as? SakuraDocumentController)
        let url = workDir.appendingPathComponent("other.txt")
        try Data("other\r\n".utf8).write(to: url)
        let edited = untitled()
        controller.addDocument(edited)
        try view(edited).insertText("x", replacementRange: NSRange(location: NSNotFound, length: 0))
        XCTAssertFalse(edited.isAcceptLoad)
        controller.openChosenFiles([url], from: edited)
        XCTAssertNil(edited.fileURL, "変更した無題はそのまま")
        XCTAssertEqual(try view(edited).document.text, "x")
        // 新しい窓口に開く（開き終わるのを待って閉じる）
        let real = SakuraDocument.realFileURL(url)
        let opened = expectation(for: NSPredicate { _, _ in controller.document(for: real) != nil }, evaluatedWith: nil)
        wait(for: [opened], timeout: 10)
        if let other = controller.document(for: real) as? SakuraDocument { documents.append(other) }
    }

    // MARK: - NG-2 絵文字と記号

    func testEmptyReplacementOfSelectionKeepsText() throws {
        let view = try view(untitled())
        view.insertText("Apple apple", replacementRange: NSRange(location: NSNotFound, length: 0))
        view.setSelection(from: EditorPosition(line: 0, column: 0), to: EditorPosition(line: 0, column: 5))
        let selected = view.selectedRange()
        XCTAssertEqual(selected.length, 5)
        // 「絵文字と記号」を開いたとき：空の文字で選択範囲を置き換える依頼
        view.insertText("", replacementRange: selected)
        XCTAssertEqual(view.document.text, "Apple apple", "空の確定で選択した文字は消えない")
        view.setMarkedText("", selectedRange: NSRange(location: 0, length: 0), replacementRange: selected)
        XCTAssertEqual(view.document.text, "Apple apple", "空の未確定文字でも消えない")
        XCTAssertFalse(view.hasMarkedText())
        XCTAssertEqual(view.selectedRange(), selected, "選択範囲もそのまま")
        // 文字のある置き換えは今までどおり（絵文字を選んだとき）
        view.insertText("🍎", replacementRange: selected)
        XCTAssertEqual(view.document.text, "🍎 apple")
    }

    // MARK: - NG-3 元に戻す・やり直し

    func testUndoRedoMenuItemsKeepOriginalNames() throws {
        XCTAssertEqual(CommandTable.selector(for: 30210), #selector(EditorTextView.undoCommand(_:)))
        XCTAssertEqual(CommandTable.selector(for: 30211), #selector(EditorTextView.redoCommand(_:)))
        // 動作が undo:・redo: の項目は AppKit が「取り消す」「やり直す」に書き換えるので、メニューに置かない
        let menu = MainMenuBuilder.build(installingAppMenus: false)
        var titles: [Selector: String] = [:]
        func walk(_ menu: NSMenu) {
            for item in menu.items {
                if let action = item.action { titles[action] = item.title }
                if let sub = item.submenu { walk(sub) }
            }
        }
        walk(menu)
        XCTAssertNil(titles[Selector(("undo:"))])
        XCTAssertNil(titles[Selector(("redo:"))])
        XCTAssertEqual(titles[#selector(EditorTextView.undoCommand(_:))]?.hasPrefix("元に戻す"), true)
        XCTAssertEqual(titles[#selector(EditorTextView.redoCommand(_:))]?.hasPrefix("やり直し"), true)
        // 動作と使える・使えない
        let view = try view(untitled())
        let undo = NSMenuItem(title: "", action: #selector(EditorTextView.undoCommand(_:)), keyEquivalent: "")
        let redo = NSMenuItem(title: "", action: #selector(EditorTextView.redoCommand(_:)), keyEquivalent: "")
        XCTAssertFalse(view.validateMenuItem(undo))
        view.insertText("abc", replacementRange: NSRange(location: NSNotFound, length: 0))
        XCTAssertTrue(view.validateMenuItem(undo))
        XCTAssertFalse(view.validateMenuItem(redo))
        view.undoCommand(nil)
        XCTAssertEqual(view.document.text, "")
        XCTAssertTrue(view.validateMenuItem(redo))
        view.redoCommand(nil)
        XCTAssertEqual(view.document.text, "abc")
    }

    // MARK: - NG-4〜6 ダイアログの Return・Esc

    func testComboBoxReturnPressesDefaultButton() throws {
        let enter = try keyEvent(36, "\r")
        XCTAssertTrue(PropPage.returnPressesDefault(event: enter, listWasOpen: false))
        XCTAssertTrue(PropPage.returnPressesDefault(event: try keyEvent(76, "\u{3}"), listWasOpen: false), "テンキーの Enter")
        XCTAssertFalse(PropPage.returnPressesDefault(event: enter, listWasOpen: true), "一覧を開いているときは項目を選ぶだけ")
        XCTAssertFalse(PropPage.returnPressesDefault(event: try keyEvent(48, "\t"), listWasOpen: false), "Tab で欄を出たとき")
        XCTAssertFalse(PropPage.returnPressesDefault(event: nil, listWasOpen: false))
    }

    func testDialogTextViewPassesReturnAndEscToButtons() throws {
        XCTAssertTrue(DialogTextView.isDialogKey(try keyEvent(36, "\r")))
        XCTAssertTrue(DialogTextView.isDialogKey(try keyEvent(53, "\u{1b}")))
        XCTAssertFalse(DialogTextView.isDialogKey(try keyEvent(36, "\r", [.command])))
        XCTAssertFalse(DialogTextView.isDialogKey(try keyEvent(0, "a")))

        final class Target: NSObject {
            var pressed: [String] = []
            @objc func ok(_ sender: Any?) { pressed.append("ok") }
            @objc func cancel(_ sender: Any?) { pressed.append("cancel") }
        }
        let target = Target()
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 300, height: 200), styleMask: [.titled],
                            backing: .buffered, defer: true)
        panel.isReleasedWhenClosed = false
        let scroll = DialogTextView.makeScrollable()
        scroll.frame = NSRect(x: 10, y: 50, width: 280, height: 140)
        let text = try XCTUnwrap(scroll.documentView as? DialogTextView)
        text.isEditable = false
        text.string = "read only"
        let ok = NSButton(title: "OK", target: target, action: #selector(Target.ok(_:)))
        ok.keyEquivalent = "\r"
        ok.frame = NSRect(x: 200, y: 10, width: 80, height: 28)
        let cancel = NSButton(title: "Cancel", target: target, action: #selector(Target.cancel(_:)))
        cancel.keyEquivalent = "\u{1b}"
        cancel.frame = NSRect(x: 110, y: 10, width: 80, height: 28)
        panel.contentView?.addSubview(scroll)
        panel.contentView?.addSubview(ok)
        panel.contentView?.addSubview(cancel)
        text.keyDown(with: try keyEvent(36, "\r"))
        text.keyDown(with: try keyEvent(53, "\u{1b}"))
        XCTAssertEqual(target.pressed, ["ok", "cancel"])
        XCTAssertEqual(text.string, "read only")
    }

    func testReadOnlyDialogTextsUseDialogTextView() throws {
        // ファイルのプロパティ（原版 閉じる は IDOK）
        let dialog = try XCTUnwrap(FilePropertyDialog(text: "a\r\nb"))
        XCTAssertTrue(dialog.textView is DialogTextView)
        XCTAssertEqual((dialog.page.control("IDOK") as? NSButton)?.keyEquivalent, "\r")
        // ライセンス情報：Return で OK、Esc でも閉じる
        let licenses = LicenseWindowController.shared
        licenses.show()
        let window = try XCTUnwrap(licenses.window)
        XCTAssertTrue(licenses.textView is DialogTextView)
        func buttons(_ view: NSView) -> [NSButton] {
            view.subviews.flatMap { ($0 as? NSButton).map { [$0] } ?? buttons($0) }
        }
        let all = buttons(try XCTUnwrap(window.contentView))
        let escape = try XCTUnwrap(all.first { $0.keyEquivalent == "\u{1b}" }, "Esc のボタン")
        XCTAssertEqual(escape.action, #selector(LicenseWindowController.closeWindow(_:)))
        XCTAssertTrue(escape.frame.isEmpty, "見えない")
        escape.performClick(nil)
        XCTAssertNil(licenses.window, "Esc で閉じる")
    }

    // MARK: - NG-7 行番号

    func testScrollingBackToLineStartShowsLineNumbers() {
        let visible = NSRect(x: 900, y: 0, width: 600, height: 340)
        let bounds = NSSize(width: 4000, height: 340)
        // 行の先頭のキャレット（本文の左端 40 の 8 点左から）：行番号も見えるように 0 まで戻る
        let home = EditorTextView.lineAlignedOrigin(for: NSRect(x: 32, y: 17, width: 18, height: 17), visible: visible,
                                                    bounds: bounds, lineHeight: 17, leftSnap: 40)
        XCTAssertEqual(home.x, 0)
        // 行の途中へ戻るときは今までどおり
        let middle = EditorTextView.lineAlignedOrigin(for: NSRect(x: 300, y: 17, width: 18, height: 17), visible: visible,
                                                      bounds: bounds, lineHeight: 17, leftSnap: 40)
        XCTAssertEqual(middle.x, 300)
        // 右へ・もう見えているときは変わらない
        let right = EditorTextView.lineAlignedOrigin(for: NSRect(x: 1600, y: 17, width: 18, height: 17), visible: visible,
                                                     bounds: bounds, lineHeight: 17, leftSnap: 40)
        XCTAssertEqual(right.x, 1618 - 600)
        let seen = EditorTextView.lineAlignedOrigin(for: NSRect(x: 1000, y: 17, width: 18, height: 17), visible: visible,
                                                    bounds: bounds, lineHeight: 17, leftSnap: 40)
        XCTAssertEqual(seen.x, 900)
    }

    func testLongLineThenNewlineShowsLineNumbers() throws {
        let document = untitled()
        let view = try view(document)
        let window = try XCTUnwrap(view.window)
        window.setFrame(NSRect(x: 0, y: 0, width: 700, height: 400), display: false)
        window.layoutIfNeeded()
        view.insertText(String(repeating: "abcdefghij", count: 40), replacementRange: NSRange(location: NSNotFound, length: 0))
        view.scrollCaretToVisible()
        guard view.visibleRect.minX > 0 else { return }	// 折り返して横へスクロールしない設定のとき
        view.insertNewline(nil)
        view.scrollCaretToVisible()
        XCTAssertEqual(view.visibleRect.minX, 0, "行の先頭へ戻ったら行番号が見える")
    }
}
