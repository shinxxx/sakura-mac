// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge
import XCTest

/// 第 99 步：第 98 步の差異表（macos/docs/phase5-step98.md）の要修の項目のテスト。
/// 上書きモード・行末より右の入力でも C/C++ のスマートインデントをする（原版 Command_WCHAR → SmartIndent_CPP）
final class Step99Tests: XCTestCase {
    private var workDir: URL!
    private var documents: [SakuraDocument] = []
    private var savedSettings: [(section: String, key: String, value: String)] = []

    override func setUpWithError() throws {
        _ = TestCore.home
        _ = NSApplication.shared
        workDir = TestCore.home.appendingPathComponent("step99-\(UUID().uuidString)")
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
        if let workDir, let files = try? FileManager.default.contentsOfDirectory(atPath: workDir.path) {
            for file in files {
                try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: workDir.appendingPathComponent(file).path)
            }
        }
        try? FileManager.default.removeItem(at: workDir)
    }

    /// 設定を変える（テストの後で元に戻す）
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

    private func type(_ view: EditorTextView, _ text: String) {
        view.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
    }

    private func pos(_ line: Int, _ column: Int) -> EditorPosition { EditorPosition(line: line, column: column) }

    private let F = "int f() {\n"

    // MARK: - 差異表 1：上書きモード

    func testOverwriteCloseBraceSmartIndents() throws {
        let (_, view) = try open(write("o1.cpp", F + "\t\t\tx"))
        view.document.insertMode = false
        defer { view.document.insertMode = true }
        view.setCaret(pos(1, 3))
        type(view, "}")
        XCTAssertEqual(F + "}", view.document.text, "x を } で上書きして、インデントを int f() { の行に合わせる")
        XCTAssertEqual(1, view.caret.line)
        XCTAssertEqual(1, view.caret.column)
        view.undo(nil)
        XCTAssertEqual(F + "\t\t\tx", view.document.text, "上書きとインデントで取り消しの 1 歩")
    }

    func testOverwriteCloseBraceOnTab() throws {
        let (_, view) = try open(write("o2.cpp", F + "\t\t\t"))
        view.document.insertMode = false
        defer { view.document.insertMode = true }
        view.setCaret(pos(1, 2))
        type(view, "}")
        XCTAssertEqual(F + "}", view.document.text, "最後の TAB を } で上書きしてインデント")
    }

    func testOverwriteOpenBraceSmartIndents() throws {
        let (_, view) = try open(write("o3.cpp", F + "\tif (a)\n\t\t\tx"))
        view.document.insertMode = false
        defer { view.document.insertMode = true }
        view.setCaret(pos(2, 3))
        type(view, "{")
        XCTAssertEqual(F + "\tif (a)\n\t{", view.document.text, "{ は if の行のインデントに合わせる")
    }

    func testOverwriteUndoSeparate() throws {
        set("1", section: "Types(2)", key: "bIndentCppUndoSep")
        let (_, view) = try open(write("o4.cpp", F + "\t\t\tx"))
        view.document.insertMode = false
        defer { view.document.insertMode = true }
        view.setCaret(pos(1, 3))
        type(view, "}")
        XCTAssertEqual(F + "}", view.document.text)
        view.undo(nil)
        XCTAssertEqual(F + "\t\t\t}", view.document.text, "1 回目の取り消しはインデントだけ")
        view.undo(nil)
        XCTAssertEqual(F + "\t\t\tx", view.document.text)
    }

    func testOverwriteOtherCharacterNoIndent() throws {
        let (_, view) = try open(write("o5.cpp", F + "\t\t\tx"))
        view.document.insertMode = false
        defer { view.document.insertMode = true }
        view.setCaret(pos(1, 3))
        type(view, "y")
        XCTAssertEqual(F + "\t\t\ty", view.document.text, "きっかけでない文字は上書きだけ")
    }

    // MARK: - 差異表 2：行末より右

    func testBeyondLineEndCloseBraceSmartIndents() throws {
        set("1", key: "bIsFreeCursorMode")
        let (_, view) = try open(write("b1.cpp", F + "\t"))
        view.setCaret(pos(1, 1))
        for _ in 0..<4 { view.moveRight(nil) }
        XCTAssertNotNil(view.caretLayoutOverride, "行末より右")
        type(view, "}")
        XCTAssertEqual(F + "}", view.document.text, "埋めた空白もインデントとして } の行を合わせる")
        XCTAssertEqual(1, view.caret.line)
        XCTAssertEqual(1, view.caret.column)
        view.undo(nil)
        XCTAssertEqual(F + "\t", view.document.text, "埋めた空白・入力・インデントで取り消しの 1 歩")
    }

    func testBeyondLineEndOtherCharacterPads() throws {
        set("1", key: "bIsFreeCursorMode")
        let (_, view) = try open(write("b2.cpp", F + "\t"))
        view.setCaret(pos(1, 1))
        for _ in 0..<4 { view.moveRight(nil) }
        type(view, "x")
        XCTAssertEqual(F + "\t    x", view.document.text, "きっかけでない文字は空白で埋めるだけ")
    }
}
