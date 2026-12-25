// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge
import ObjectiveC
import XCTest

/// 第 107 步：キー入力の入口を一つにした（KeyInput.swift）ことの测试。
///
/// 同じ機能をキー割り当て（runKeyCommand・CommandTable.perform）から実行しても、macOS の既定のキー（doCommand(by:) の選択子）から
/// 実行しても、文書・カーソル・選択・実行回数・キーマクロの記録・ビューモード・補完ウィンドウ・インクリメンタルサーチの結果が同じこと。
/// 編集画面が自分で実装している既定のキーの選択子が、すべて機能番号を通る（または書き換えない動き）こと
final class KeyInputTests: XCTestCase {
    private var windows: [NSWindow] = []
    private var savedSearch: EditorSearchSettings!

    override func setUpWithError() throws {
        _ = TestCore.home
        _ = NSApplication.shared
        savedSearch = EditorCore.searchSettings
    }

    override func tearDown() {
        if KeyMacroRecorder.shared.isRecording { KeyMacroRecorder.shared.stop() }
        KeyMacroRecorder.shared.calls = []
        EditorCore.searchSettings = savedSearch
        for window in windows {
            (window.contentView as? NSScrollView)?.documentView.flatMap { $0 as? EditorTextView }?.isearchExit()
            window.close()
        }
        windows = []
    }

    private static let sample = "abc def\r\nghi jkl mno\r\n\r\npqr stu\r\nvwx"

    /// 新しい窓の編集画面（text を入れて、カーソルは caret、selectTo があればそこまで選択）
    private func makeView(_ text: String = sample, caret: EditorPosition = EditorPosition(line: 1, column: 5),
                          selectTo: EditorPosition? = nil) throws -> EditorTextView {
        let document = try XCTUnwrap(EditorDocument())
        let window = NSWindow(contentRect: NSRect(x: 200, y: 200, width: 600, height: 400),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
        scrollView.hasVerticalScroller = true
        let view = EditorTextView(document: document)
        view.pasteboard = NSPasteboard(name: NSPasteboard.Name("SakuraKeyInputTests-\(windows.count)"))
        view.pasteboard.clearContents()
        view.pasteboard.setString("PASTE", forType: .string)
        scrollView.documentView = view
        window.contentView = scrollView
        window.makeFirstResponder(view)
        windows.append(window)
        XCTAssertEqual(document.insert(text, at: EditorPosition()), .success)
        view.contentDidChange()
        if let selectTo {
            view.setSelection(from: caret, to: selectTo)
        } else {
            view.setCaret(caret)
        }
        document.commandExecCount = 0
        return view
    }

    /// 比べる状態：文書、カーソル、選択、矩形選択、実行回数、インクリメンタルサーチ、補完ウィンドウ
    private func state(_ view: EditorTextView) -> String {
        let selection = view.selection.map { "\($0.from.line):\($0.from.column)-\($0.to.line):\($0.to.column)" } ?? "-"
        return [view.document.text, "caret \(view.caret.line):\(view.caret.column)", "sel \(selection)",
                "box \(view.isBoxSelection)", "count \(view.document.commandExecCount)",
                "isearch \(view.isearch.isActive) \(view.searchState.key)", "hokan \(view.hokanActive)"].joined(separator: " | ")
    }

    /// 記録したキーマクロ（名前と引数）
    private func recorded(_ view: EditorTextView, _ body: () -> Void) -> [String] {
        KeyMacroRecorder.shared.start(in: view.window)
        body()
        KeyMacroRecorder.shared.stop()
        return KeyMacroRecorder.shared.calls.map { call in
            let name = MacroCore.function(code: call.code)?.name ?? "?"
            return name + "(" + call.args.map(\.text).joined(separator: ", ") + ")"
        }
    }

    /// 二つの道の比べる対象（クリップボードと取り消しは別に確かめる）
    private var comparedSelectors: [(Selector, Int)] {
        EditorTextView.keySelectorCodes
            .filter { ![30210, 30211, 30601, 30602, 30604].contains($0.value) }
            .map { ($0.key, $0.value) }
            .sorted { NSStringFromSelector($0.0) < NSStringFromSelector($1.0) }
    }

    // MARK: - 表

    func testEverySelectorCodeIsPorted() throws {
        let view = try makeView()
        for (selector, code) in EditorTextView.keySelectorCodes {
            XCTAssertNotNil(CommandTable.selector(for: code), "\(NSStringFromSelector(selector)) → \(code) は移植済み")
            XCTAssertTrue(view.responds(to: selector), NSStringFromSelector(selector))
        }
        XCTAssertNil(EditorTextView.keySelectorCodes[#selector(NSResponder.insertNewline(_:))], "改行は文字の入力（F_WCHAR）")
    }

    /// 編集画面が自分で実装している既定のキーの動き（NSStandardKeyBindingResponding）は、機能番号を通るか、
    /// 機能番号のない書き換えない動き（段落の先頭・末尾）か、改行（typeNewline）のどれか。ほかの書き換えが入口を通らずに動くことはない
    func testEveryImplementedKeySelectorGoesThroughOneEntrance() {
        let noCode: Set<String> = [
            "moveToBeginningOfParagraph:", "moveToEndOfParagraph:",
            "moveToBeginningOfParagraphAndModifySelection:", "moveToEndOfParagraphAndModifySelection:",
        ]
        var implemented: [String] = []
        for name in Self.standardKeySelectors {
            let selector = NSSelectorFromString(name)
            guard EditorTextView.instancesRespond(to: selector) else { continue }
            if NSView.instancesRespond(to: selector),
               class_getMethodImplementation(EditorTextView.self, selector) == class_getMethodImplementation(NSView.self, selector) { continue }
            implemented.append(name)
            let ok = EditorTextView.keySelectorCodes[selector] != nil || EditorTextView.newlineSelectors.contains(selector) || noCode.contains(name)
            XCTAssertTrue(ok, "\(name) は機能番号の表（keySelectorCodes）に入れる")
        }
        XCTAssertGreaterThan(implemented.count, 50, implemented.joined(separator: " "))
    }

    // MARK: - 二つの道で同じ結果

    func testSameResultFromKeyAssignmentAndDefaultKey() throws {
        for selectTo in [nil, EditorPosition(line: 3, column: 2)] as [EditorPosition?] {
            for (selector, code) in comparedSelectors {
                let byKey = try makeView(selectTo: selectTo)
                let byDefault = try makeView(selectTo: selectTo)
                let code = byDefault.keySelectorCode(selector) ?? code	// 選択があるときの ⌥⌫ 等は選択の削除（第 8 次全面测试 B2）
                let keyMacro = recorded(byKey) { XCTAssertTrue(byKey.runKeyCommand(code)) }
                let defaultMacro = recorded(byDefault) { byDefault.doCommand(by: selector) }
                let name = "\(NSStringFromSelector(selector)) / \(code) 選択 \(selectTo != nil)"
                XCTAssertEqual(state(byDefault), state(byKey), name)
                XCTAssertEqual(defaultMacro, keyMacro, name)
                XCTAssertEqual(byDefault.document.commandExecCount, 1, "\(name)：既定のキーも 1 回と数える")
            }
        }
    }

    func testSameResultForClipboardAndUndo() throws {
        for (selector, code) in [(#selector(EditorTextView.copy(_:)), 30602), (#selector(EditorTextView.cut(_:)), 30601),
                                 (#selector(EditorTextView.paste(_:)), 30604)] {
            let byKey = try makeView(selectTo: EditorPosition(line: 1, column: 8))
            let byDefault = try makeView(selectTo: EditorPosition(line: 1, column: 8))
            byKey.runKeyCommand(code)
            byDefault.doCommand(by: selector)
            XCTAssertEqual(state(byDefault), state(byKey), NSStringFromSelector(selector))
            XCTAssertEqual(byDefault.pasteboard.string(forType: .string), byKey.pasteboard.string(forType: .string))
        }
        let byKey = try makeView()
        let byDefault = try makeView()
        for view in [byKey, byDefault] { view.insertText("X", replacementRange: NSRange(location: NSNotFound, length: 0)) }
        byKey.runKeyCommand(30210)
        byDefault.doCommand(by: #selector(EditorTextView.undo(_:)))
        XCTAssertEqual(state(byDefault), state(byKey), "undo")
        XCTAssertEqual(byKey.document.text, Self.sample)
        byKey.runKeyCommand(30211)
        byDefault.doCommand(by: #selector(EditorTextView.redo(_:)))
        XCTAssertEqual(state(byDefault), state(byKey), "redo")
    }

    /// ビューモード：書き換えの機能はどちらの道でも何もせず数えない（原版 IsModificationForbidden）。移動はできる
    func testViewModeSameForBothPaths() throws {
        for (selector, code) in comparedSelectors + [(#selector(EditorTextView.paste(_:)), 30604), (#selector(EditorTextView.cut(_:)), 30601)] {
            let byKey = try makeView(selectTo: EditorPosition(line: 1, column: 8))
            let byDefault = try makeView(selectTo: EditorPosition(line: 1, column: 8))
            byKey.document.viewMode = true
            byDefault.document.viewMode = true
            let code = byDefault.keySelectorCode(selector) ?? code
            let keyMacro = recorded(byKey) { byKey.runKeyCommand(code) }
            let defaultMacro = recorded(byDefault) { byDefault.doCommand(by: selector) }
            let name = NSStringFromSelector(selector)
            XCTAssertEqual(state(byDefault), state(byKey), name)
            XCTAssertEqual(defaultMacro, keyMacro, name)
            XCTAssertEqual(byDefault.document.text, Self.sample, name)
            let forbidden = byDefault.isModificationForbidden(code)
            XCTAssertEqual(byDefault.document.commandExecCount, forbidden ? 0 : 1, name)
        }
    }

    /// 改行（キー割り当てなし）：F_WCHAR と同じに数えて Char(13) を記録。ビューモードでは入れない
    func testNewlineIsCharacterInput() throws {
        let view = try makeView(caret: EditorPosition(line: 0, column: 3))
        let macro = recorded(view) { view.doCommand(by: #selector(NSResponder.insertNewline(_:))) }
        XCTAssertEqual(macro, ["Char(13)"])
        XCTAssertEqual(view.document.commandExecCount, 1)
        XCTAssertEqual(view.document.lineCount, 6, view.document.text)
        let viewMode = try makeView(caret: EditorPosition(line: 0, column: 3))
        viewMode.document.viewMode = true
        XCTAssertEqual(recorded(viewMode) { viewMode.doCommand(by: #selector(NSResponder.insertNewline(_:))) }, [])
        XCTAssertEqual(viewMode.document.text, Self.sample)
        XCTAssertEqual(viewMode.document.commandExecCount, 0)
    }

    /// インクリメンタルサーチ中：Backspace は 1 文字戻る、Tab は TAB 文字、移動は抜けてから実行（原版 TranslateCommand_isearch）
    func testIncrementalSearchSameForBothPaths() throws {
        for (selector, code) in [(#selector(NSResponder.deleteBackward(_:)), 30222), (#selector(NSResponder.insertTab(_:)), 30260),
                                 (#selector(NSResponder.insertBacktab(_:)), 30261), (#selector(NSResponder.moveRight(_:)), 30314),
                                 (#selector(NSResponder.cancelOperation(_:)), 31099)] {
            let byKey = try makeView(caret: EditorPosition())
            let byDefault = try makeView(caret: EditorPosition())
            for view in [byKey, byDefault] {
                XCTAssertTrue(CommandTable.perform(30981, from: view))	// F_ISEARCH_NEXT
                view.insertText("gh", replacementRange: NSRange(location: NSNotFound, length: 0))
            }
            byKey.runKeyCommand(code)
            byDefault.doCommand(by: selector)
            XCTAssertEqual(state(byDefault), state(byKey), NSStringFromSelector(selector))
        }
    }

    /// NSStandardKeyBindingResponding の選択子（AppKit の NSResponder.h）
    static let standardKeySelectors: [String] = [
        "moveForward:", "moveRight:", "moveBackward:", "moveLeft:", "moveUp:", "moveDown:",
        "moveWordForward:", "moveWordBackward:", "moveToBeginningOfLine:", "moveToEndOfLine:",
        "moveToBeginningOfParagraph:", "moveToEndOfParagraph:", "moveToEndOfDocument:", "moveToBeginningOfDocument:",
        "pageDown:", "pageUp:", "centerSelectionInVisibleArea:",
        "moveBackwardAndModifySelection:", "moveForwardAndModifySelection:",
        "moveWordForwardAndModifySelection:", "moveWordBackwardAndModifySelection:",
        "moveUpAndModifySelection:", "moveDownAndModifySelection:",
        "moveToBeginningOfLineAndModifySelection:", "moveToEndOfLineAndModifySelection:",
        "moveToBeginningOfParagraphAndModifySelection:", "moveToEndOfParagraphAndModifySelection:",
        "moveToEndOfDocumentAndModifySelection:", "moveToBeginningOfDocumentAndModifySelection:",
        "pageDownAndModifySelection:", "pageUpAndModifySelection:",
        "moveParagraphForwardAndModifySelection:", "moveParagraphBackwardAndModifySelection:",
        "moveWordRight:", "moveWordLeft:", "moveRightAndModifySelection:", "moveLeftAndModifySelection:",
        "moveWordRightAndModifySelection:", "moveWordLeftAndModifySelection:",
        "moveToLeftEndOfLine:", "moveToRightEndOfLine:",
        "moveToLeftEndOfLineAndModifySelection:", "moveToRightEndOfLineAndModifySelection:",
        "scrollPageUp:", "scrollPageDown:", "scrollLineUp:", "scrollLineDown:",
        "scrollToBeginningOfDocument:", "scrollToEndOfDocument:",
        "transpose:", "transposeWords:", "selectAll:", "selectParagraph:", "selectLine:", "selectWord:",
        "indent:", "insertTab:", "insertBacktab:", "insertNewline:", "insertParagraphSeparator:",
        "insertNewlineIgnoringFieldEditor:", "insertTabIgnoringFieldEditor:", "insertLineBreak:", "insertContainerBreak:",
        "insertSingleQuoteIgnoringSubstitution:", "insertDoubleQuoteIgnoringSubstitution:",
        "changeCaseOfLetter:", "uppercaseWord:", "lowercaseWord:", "capitalizeWord:",
        "deleteForward:", "deleteBackward:", "deleteBackwardByDecomposingPreviousCharacter:",
        "deleteWordForward:", "deleteWordBackward:", "deleteToBeginningOfLine:", "deleteToEndOfLine:",
        "deleteToBeginningOfParagraph:", "deleteToEndOfParagraph:",
        "yank:", "complete:", "setMark:", "deleteToMark:", "selectToMark:", "swapWithMark:", "cancelOperation:",
        "makeBaseWritingDirectionNatural:", "makeBaseWritingDirectionLeftToRight:", "makeBaseWritingDirectionRightToLeft:",
        "makeTextWritingDirectionNatural:", "makeTextWritingDirectionLeftToRight:", "makeTextWritingDirectionRightToLeft:",
        "quickLookPreviewItems:", "showContextMenuForSelection:",
        // キーの既定の動きを変えたとき（DefaultKeyBinding.dict）に来うる編集の選択子
        "undo:", "redo:", "cut:", "copy:", "paste:",
    ]
}
