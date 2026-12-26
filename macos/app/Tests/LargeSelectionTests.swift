// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge
import XCTest

/// 选了很多文字时的速度（1.0.2）：选了几百万行以后，做什么都要等几秒的地方。结果和以前一样。
///
/// - 状态栏的「N chars (M lines) selected.」：内容・选择・数法没变就不重新数（以前每次按键、每次移动鼠标都数一遍）
/// - 查找・F1・关键字帮助：只取出选择的第一行
/// - 放不进剪贴板的：不先取出文字
final class LargeSelectionTests: XCTestCase {
    private var document: SakuraDocument!
    private var controller: EditorWindowController!
    private var view: EditorTextView!
    private var pasteboard: NSPasteboard!
    private var folder: URL!
    private var saved: [String: [String: String]] = [:]
    private static let settings = ["Common": ["bDispTabWnd": "0", "bDispSTATUSBAR": "1", "bAddCRLFWhenCopy": "0", "bEnableNoSelectCopy": "1",
                                              "bCopyAndDisablSelection": "0", "bEnableExtEol": "0"],
                                   "Statusbar": ["DispSelectCountByByte": "0"]]

    override func setUpWithError() throws {
        _ = TestCore.home
        _ = NSApplication.shared
        for (section, values) in Self.settings {
            saved[section] = values.keys.reduce(into: [:]) { $0[$1] = EditorCore.commonSetting(section: section, key: $1) }
            _ = EditorCore.setCommonSettings(values, section: section)
        }
        folder = TestCore.home.appendingPathComponent("large-selection-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        document = SakuraDocument()
        document.makeWindowControllers()
        controller = try XCTUnwrap(document.editorWindowController)
        view = controller.textView
        pasteboard = NSPasteboard.withUniqueName()
        view.pasteboard = pasteboard
    }

    override func tearDown() {
        EditorTextView.clipboardSizeLimitForTesting = nil
        pasteboard.releaseGlobally()
        document.close()
        document = nil
        controller = nil
        view = nil
        for (section, values) in saved { _ = EditorCore.setCommonSettings(values, section: section) }
        try? FileManager.default.removeItem(at: folder)
    }

    private func pos(_ line: Int, _ column: Int) -> EditorPosition { EditorPosition(line: line, column: column) }

    private func load(_ text: String) {
        view.clearSelection()
        view.document.delete(EditorRange(from: pos(0, 0), to: view.document.endPosition))
        XCTAssertEqual(view.document.insert(text, at: pos(0, 0)), .success)
        view.contentDidChange()
        view.setCaret(pos(0, 0))
    }

    @discardableResult
    private func command(_ code: Int, _ args: [String] = [], on view: EditorTextView? = nil) -> Bool {
        MacroHost.handleCommand(code, args, view: view ?? self.view)
    }

    // MARK: - 选择的字数

    /// 数选择的字数的次数
    private func countSelectionInfo(_ body: () -> Void) -> Int {
        let selector = #selector(EditorDocument.selectionInfoMessage(hasSelection:from:to:box:selectingLock:byByte:))
        typealias Original = @convention(c) (EditorDocument, Selector, Bool, EditorLayoutPosition, EditorLayoutPosition, Bool, Bool, Bool) -> NSString
        var count = 0
        let spy = CallSpy(EditorDocument.self, selector) { original in
            let block: @convention(block) (EditorDocument, Bool, EditorLayoutPosition, EditorLayoutPosition, Bool, Bool, Bool) -> NSString = {
                count += 1
                return unsafeBitCast(original, to: Original.self)($0, selector, $1, $2, $3, $4, $5, $6)
            }
            return CallSpy.block(block)
        }
        body()
        spy.stop()
        return count
    }

    /// 没有变就不重新数。以前窗口每更新一次（每个按键・鼠标的事件）就数一次
    func testSelectionIsCountedOnce() {
        load((0..<1000).map { "line \($0)\n" }.joined())
        view.selectAll(nil)
        XCTAssertEqual(countSelectionInfo { controller.updateWindowBars() }, 1)
        XCTAssertEqual(view.statusMessage, "8890 chars (1000 lines) selected.")
        XCTAssertEqual(countSelectionInfo { for _ in 0..<10 { controller.updateWindowBars() } }, 0)
        XCTAssertEqual(view.statusMessage, "8890 chars (1000 lines) selected.")
        // 变了就数一次
        XCTAssertEqual(countSelectionInfo {
            view.setSelection(from: pos(0, 0), to: pos(10, 0))
            for _ in 0..<10 { controller.updateWindowBars() }
        }, 1)
        XCTAssertEqual(view.statusMessage, "70 chars (10 lines) selected.")
    }

    /// 记住的数字和重新数的一样
    private func assertCount(_ expected: String? = nil, _ what: String, on target: EditorTextView? = nil, file: StaticString = #filePath, line: UInt = #line) {
        let view = target ?? self.view!
        for _ in 0..<2 {
            let shown = view.selectionInfoMessage
            if let expected { XCTAssertEqual(shown, expected, what, file: file, line: line) }
            view.selectionInfoCache = nil
            XCTAssertEqual(shown, view.selectionInfoMessage, "\(what)：和重新数的不一样", file: file, line: line)
        }
    }

    /// 打字・撤销・重做、换文字编码、按字节数、矩形选择、折行・制表符的宽度
    func testCountIsRightAfterEveryChange() {
        load("abc\r\nあい\r\nxyz\r\n")
        document.editor.setEncoding(4, bom: false)
        assertCount("", "没有选择")
        view.setSelection(from: pos(0, 1), to: pos(1, 1))
        assertCount("5 chars (2 lines) selected.", "bc・CRLF・あ")
        view.setSelection(from: pos(0, 1), to: pos(1, 2))
        assertCount("6 chars (2 lines) selected.", "多选一个字")
        // 数法
        command(MacroHost.Code.selectCountMode, ["2"])
        assertCount("10 bytes (2 lines) selected.", "UTF-8 的字节数")
        document.editor.setEncoding(0, bom: false)
        assertCount("8 bytes (2 lines) selected.", "换成 SJIS")
        document.editor.setEncoding(4, bom: false)
        assertCount("10 bytes (2 lines) selected.", "换回 UTF-8")
        command(MacroHost.Code.selectCountMode, ["1"])
        assertCount("6 chars (2 lines) selected.", "字数")
        view.selectCountMode = 0
        _ = EditorCore.setCommonSettings(["DispSelectCountByByte": "1"], section: "Statusbar")
        assertCount("10 bytes (2 lines) selected.", "改共通设定")
        _ = EditorCore.setCommonSettings(["DispSelectCountByByte": "0"], section: "Statusbar")
        assertCount("6 chars (2 lines) selected.", "改回来")
        // 打字：选择的范围里的内容变了，选择的位置没变
        XCTAssertEqual(document.editor.insert("ZZ", at: pos(0, 2)), .success)
        view.contentDidChange()
        view.setSelection(from: pos(0, 1), to: pos(1, 2))
        assertCount("8 chars (2 lines) selected.", "同样的位置，内容多了两个字")
        view.undo(nil)
        view.setSelection(from: pos(0, 1), to: pos(1, 2))
        assertCount("6 chars (2 lines) selected.", "撤销")
        view.redo(nil)
        view.setSelection(from: pos(0, 1), to: pos(1, 2))
        assertCount("8 chars (2 lines) selected.", "重做")
        view.insertText("q", replacementRange: NSRange(location: NSNotFound, length: 0))
        assertCount("", "打字以后没有选择")
        // 矩形选择
        load("abcdef\r\n\tあい\r\nxyz\r\n")
        let w = view.document.charWidth
        view.setBoxSelection(EditorBoxRange(top: 0, bottom: 2, left: 0, right: 3 * w))
        assertCount("3 col (\(3 * w)px) * 3 lines selected.", "矩形选择")
        view.setBoxSelection(EditorBoxRange(top: 0, bottom: 1, left: w, right: 3 * w))
        assertCount("2 col (\(2 * w)px) * 2 lines selected.", "换一个矩形")
        // 字体：同样的范围，桁数・点数不一样
        let font = EditorTextView.currentFont
        for size in [font.pointSize + 9, font.pointSize] {
            EditorTextView.setFont(NSFont(descriptor: font.fontDescriptor, size: size) ?? font)
            assertCount(nil, "\(size) 点的字体")
        }
        view.clearSelection()
        // 折行・制表符的宽度：同样的位置，行数不一样
        load("a\tb\r\n" + String(repeating: "x", count: 200) + "\r\nend\r\n")
        view.selectAll(nil)
        assertCount("212 chars (3 lines) selected.", "折行以前")
        command(MacroHost.Code.chgWrapColumn, ["50"])
        view.selectAll(nil)
        assertCount("212 chars (7 lines) selected.", "折成 50 桁")
        command(MacroHost.Code.chgTabWidth, ["8"])
        view.selectAll(nil)
        assertCount(nil, "制表符的宽度")
        // 选择锁定
        view.clearSelection()
        view.selectingLock = true
        assertCount("selecting", "选择锁定")
        view.selectingLock = false
        assertCount("", "解除")
    }

    /// 分割的另一格改了内容：这一格的选择位置没变，数字要对
    func testCountIsRightWhenAnotherPaneChangesTheText() throws {
        load("one\ntwo\nthree\nfour\n")
        XCTAssertTrue(CommandTable.perform(EditorTextView.splitVCode, from: view))
        let other = controller.panes[2]
        other.setSelection(from: pos(1, 0), to: pos(3, 0))
        assertCount("10 chars (2 lines) selected.", "下面那格", on: other)
        XCTAssertEqual(view.document.insert("++", at: pos(2, 1)), .success)
        view.textChanged()
        other.setSelection(from: pos(1, 0), to: pos(3, 0))
        assertCount("12 chars (2 lines) selected.", "上面那格打了两个字", on: other)
    }

    /// 重新读入・保存时换换行符以后：同样的位置，数字不一样
    func testCountIsRightAfterReloadingAndSaving() throws {
        let url = folder.appendingPathComponent("a.txt")
        try Data("one\r\ntwo\r\n".utf8).write(to: url)
        XCTAssertEqual(document.editor.open(path: url.path, encoding: 4), .success)
        document.fileURL = url
        view.textChanged()
        view.selectAll(nil)
        assertCount("10 chars (2 lines) selected.", "读入")
        try Data("three\r\nfour\r\n".utf8).write(to: url)
        document.reopen(encoding: 4, confirm: false)
        view.setSelection(from: pos(0, 0), to: pos(2, 0))
        assertCount("13 chars (2 lines) selected.", "别的 App 改了以后重新读入")
        XCTAssertEqual(document.editor.save(to: url.path, encoding: 4, bom: false, eol: .lf), .success)
        view.textChanged()
        view.setSelection(from: pos(0, 0), to: pos(2, 0))
        assertCount("11 chars (2 lines) selected.", "保存时 CRLF → LF")
    }

    // MARK: - 只取出第一行

    /// 取出的文字里最长的一次
    private func longestTextTaken(_ body: () -> Void) -> Int {
        let selector = #selector(EditorDocument.text(in:))
        typealias Original = @convention(c) (EditorDocument, Selector, EditorRange) -> NSString
        var longest = 0
        let spy = CallSpy(EditorDocument.self, selector) { original in
            let block: @convention(block) (EditorDocument, EditorRange) -> NSString = {
                let text = unsafeBitCast(original, to: Original.self)($0, selector, $1)
                longest = max(longest, text.length)
                return text
            }
            return CallSpy.block(block)
        }
        body()
        spy.stop()
        return longest
    }

    /// 查找・F1・关键字帮助：选了很多行也只取第一行。以前把选择的文字全部取出来再切
    func testOnlyTheFirstLineIsTaken() {
        load("word one\r\n" + String(repeating: "0123456789\r\n", count: 5000))
        view.selectAll(nil)
        var search = "", key: String?
        XCTAssertLessThanOrEqual(longestTextTaken { search = view.currentTextForSearch() }, 20)
        XCTAssertLessThanOrEqual(longestTextTaken { key = view.keywordHelpKey() }, 20)
        XCTAssertEqual(search, "word one")
        XCTAssertEqual(key, "word one")
    }

    /// 取出的第一行和以前（全部取出来再切）一样：各种换行符、空行、从行的中间开始・在行的中间结束、行末、矩形
    func testFirstLineIsTheSameAsBefore() {
        for extended in ["0", "1"] {
            _ = EditorCore.setCommonSettings(["bEnableExtEol": extended], section: "Common")
            for eol in ["\r\n", "\n", "\r", "\u{85}", "\u{2028}", "\u{2029}"] {
                let long = String(repeating: "長い行", count: 50)
                load("abc def" + eol + eol + "あいう" + eol + long + eol + "last")
                let lines = view.document.lineCount
                for from in 0..<lines {
                    for to in from..<lines {
                        let fromLength = view.document.lineLength(at: from), toLength = view.document.lineLength(at: to)
                        for a in Set([0, 1, fromLength]) where a <= fromLength {
                            for b in Set([0, 2, toLength]) where b <= toLength && (from < to || a < b) {
                                let what = "\(extended) \(eol.unicodeScalars.map { String($0.value, radix: 16) }) (\(from),\(a))-(\(to),\(b))"
                                let whole = view.document.text(in: EditorRange(from: pos(from, a), to: pos(to, b)))
                                view.setSelection(from: pos(from, a), to: pos(to, b))
                                XCTAssertEqual(view.currentTextForSearch(), EditorTextView.firstLine(whole), what)
                                let first = EditorTextView.firstLine(whole) as NSString
                                XCTAssertEqual(view.keywordHelpKey(), first.substring(to: min(101, first.length)), what)
                                view.setSelection(from: pos(to, b), to: pos(from, a))	// 从后往前选
                                XCTAssertEqual(view.currentTextForSearch(), EditorTextView.firstLine(whole), what)
                            }
                        }
                    }
                }
                let w = view.document.charWidth
                for box in [EditorBoxRange(top: 0, bottom: 3, left: 0, right: 4 * w), EditorBoxRange(top: 1, bottom: 3, left: w, right: 5 * w),
                            EditorBoxRange(top: 2, bottom: 2, left: 2 * w, right: 4 * w)] {
                    view.setBoxSelection(box)
                    XCTAssertEqual(view.currentTextForSearch(), EditorTextView.firstLine(view.document.boxText(box)), "\(box)")
                }
            }
        }
    }

    // MARK: - 放不进剪贴板的复制

    /// 取出选择的文字的次数（普通的选择）
    private func countCopies(_ body: () -> Void) -> Int {
        let selector = #selector(EditorDocument.copyText(in:))
        typealias Original = @convention(c) (EditorDocument, Selector, EditorRange) -> NSString
        var count = 0
        let spy = CallSpy(EditorDocument.self, selector) { original in
            let block: @convention(block) (EditorDocument, EditorRange) -> NSString = {
                count += 1
                return unsafeBitCast(original, to: Original.self)($0, selector, $1)
            }
            return CallSpy.block(block)
        }
        body()
        spy.stop()
        return count
    }

    /// 错误的对话框换成记下来
    private func errors(_ body: () -> Void) -> [String] {
        var errors: [String] = []
        let saved = MacroHost.showError
        MacroHost.showError = { errors.append($1) }
        defer { MacroHost.showError = saved }
        body()
        return errors
    }

    /// 明显太大的：不取出文字就知道放不进。以前先全部取出来，再告诉说放不进。
    /// 剪贴板的上限是 UTF-8 的字节数：日文多的文字，字数没到、字节数超过的也一样
    func testTooLargeSelectionIsRefusedWithoutTakingTheText() {
        let japanese = String(repeating: "日本語の文章です。\r\n", count: 500)
        XCTAssertLessThan(japanese.utf16.count, 6000)
        XCTAssertGreaterThan(japanese.utf8.count, 12000)
        for (text, limit) in [(String(repeating: "0123456789\r\n", count: 500), 1000), (japanese, 6000), (japanese, 12000)] {
            EditorTextView.clipboardSizeLimitForTesting = nil
            load(text)
            pasteboard.clearContents()
            pasteboard.setString("以前的内容", forType: .string)
            EditorTextView.clipboardSizeLimitForTesting = limit
            for cut in [false, true] {
                view.selectAll(nil)
                var shown: [String] = []
                XCTAssertEqual(countCopies { shown = errors { if cut { view.cut(nil) } else { view.copy(nil) } } }, 0, "\(limit)")
                XCTAssertEqual(shown.count, 1)
                XCTAssertEqual(pasteboard.string(forType: .string), "以前的内容")
                XCTAssertEqual(view.document.text, text)
                XCTAssertTrue(view.hasSelection)
            }
        }
    }

    /// 放得进的一定放得进，放不进的一定告诉用户、什么都不变：各种文字 × 各种复制，刚好放得进・差一个
    func testLimitIsExactForEveryKindOfText() {
        let broken = NSString(characters: [0xDC80, 0xDCFF, 0x41, 0xDC81], length: 4) as String
        let texts = ["英文": String(repeating: "0123456789 abcdef\r\n", count: 60), "日文": String(repeating: "日本語の文章です。\r\n", count: 60),
                     "表情": String(repeating: "😀👨‍👩‍👧a\n", count: 60), "坏字节": String(repeating: broken + "\r\n", count: 60),
                     "一行": String(repeating: "x", count: 900), "长短不一": String(repeating: "a\n", count: 300) + String(repeating: "長", count: 300) + "\nend"]
        let whole = { [unowned self] in view.selectAll(nil) }
        let box = { [unowned self] in
            view.setBoxSelection(EditorBoxRange(top: 0, bottom: min(40, view.document.layoutLineCount - 1), left: 0, right: 8 * view.document.charWidth))
        }
        let copies: [(String, () -> Void, () -> Void)] = [
            ("复制", whole, { [unowned self] in view.copy(nil) }), ("剪切", whole, { [unowned self] in view.cut(nil) }),
            ("CRLF", whole, { [unowned self] in view.copyCRLF(nil) }), ("矩形", box, { [unowned self] in view.copy(nil) }),
            ("剪切矩形", box, { [unowned self] in view.cut(nil) }),
            ("带行号", whole, { [unowned self] in XCTAssertTrue(CommandTable.perform(EditorTextView.CopyCode.copyLinesWithLineNumber, from: view)) }),
            ("HTML", whole, { [unowned self] in view.copyColorHtml(nil) }),
        ]
        for (kind, text) in texts {
            for (name, select, copy) in copies {
                let what = "\(kind) \(name)"
                // 没有限制时的内容和大小
                EditorTextView.clipboardSizeLimitForTesting = nil
                load(text)
                select()
                pasteboard.clearContents()
                XCTAssertEqual(errors(copy), [], what)
                guard let content = pasteboard.string(forType: .string), !content.isEmpty else { XCTFail("\(what)：没有内容"); continue }
                let after = view.document.text
                let html = pasteboard.data(forType: EditorTextView.htmlType), raw = pasteboard.data(forType: EditorTextView.rawTextType)
                let size = EditorTextView.clipboardSize(content, limit: 0) + (html?.count ?? 0) + (raw?.count ?? 0)
                // 刚好放得进
                EditorTextView.clipboardSizeLimitForTesting = size
                load(text)
                select()
                pasteboard.clearContents()
                XCTAssertEqual(errors(copy), [], "\(what)：刚好放得进")
                XCTAssertEqual(pasteboard.string(forType: .string), content, what)
                XCTAssertEqual(view.document.text, after, what)
                // 差一个
                EditorTextView.clipboardSizeLimitForTesting = size - 1
                load(text)
                select()
                pasteboard.clearContents()
                pasteboard.setString("以前的内容", forType: .string)
                XCTAssertEqual(errors(copy).count, 1, "\(what)：放不进")
                XCTAssertEqual(pasteboard.string(forType: .string), "以前的内容", what)
                XCTAssertEqual(view.document.text, text, what)
            }
        }
    }

    /// 先估的大小不会多算（多算的话，放得进的也会被拒绝），大很多时一定看得出来
    func testEstimateNeverOvercounts() {
        let uneven = String(repeating: "a\n", count: 200) + String(repeating: "b", count: 5000) + "\n" + String(repeating: "c\n", count: 200)
        let broken = NSString(characters: [0xDC80, 0xDCFF, 0x41, 0xD83D, 0x0A], length: 5) as String	// 不成对的代理
        for text in ["", "abc", "\n", String(repeating: "0123456789\r\n", count: 300), uneven, String(repeating: "x", count: 3000), "a\r\n\r\n\r\nb",
                     String(repeating: "日本語é\r\n", count: 300), String(repeating: "😀a👨‍👩‍👧\n", count: 300), String(repeating: broken, count: 300)] {
            for wrap in ["10240", "40"] {
                load(text)
                command(MacroHost.Code.chgWrapColumn, [wrap])
                let end = view.document.endPosition
                for range in [EditorRange(from: pos(0, 0), to: end), EditorRange(from: pos(0, min(1, view.document.lineLength(at: 0))), to: end)] {
                    let count = EditorTextView.clipboardSize(view.document.copyText(in: range), limit: 0)
                    for limit in Set([1, count / 2, count - 1, count, count + 1, count * 2, 1000]) where limit > 0 {
                        if view.document.copyText(in: range, reaches: limit) { XCTAssertGreaterThanOrEqual(count, limit) }
                    }
                }
            }
        }
        load(String(repeating: "0123456789\r\n", count: 300))
        XCTAssertTrue(view.document.copyText(in: EditorRange(from: pos(0, 0), to: view.document.endPosition), reaches: 3000))
        load(String(repeating: "日本語\r\n", count: 300))	// 字数 1500，UTF-8 是 3300 字节
        XCTAssertTrue(view.document.copyText(in: EditorRange(from: pos(0, 0), to: view.document.endPosition), reaches: 2900))
    }

    /// 真的剪贴板：比「放不进」的大小少 1 个字节就放得进（所以先拒绝的都是真的放不进的）
    func testRefusedSizeIsTheRealLimit() throws {
        try XCTSkipUnless(EditorTextView.refusesClipboardSize, "这个 macOS 在这个大小不拒绝：不先拒绝，取出以后再试")
        autoreleasepool {
            pasteboard.declareTypes([.string], owner: nil)
            XCTAssertTrue(pasteboard.setData(Data(count: EditorTextView.clipboardRefusedSize - 1), forType: .string))
            pasteboard.declareTypes([.string], owner: nil)
            XCTAssertFalse(pasteboard.setData(Data(count: EditorTextView.clipboardRefusedSize), forType: .string))
        }
    }
}
