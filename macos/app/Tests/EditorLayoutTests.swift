// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge
import XCTest

/// 排版和按排版显示的测试（计划第 27 步）。
///
/// 换行位置本身（禁则、TAB 等）在核心库的测试里按原版的规则确认（macos/core/tests/test-mac-layout.cpp）。
/// 这里确认 Mac 上的部分：
/// - 用 Core Text 测的文字宽度：等宽字体的半角一格、汉字两格（与原版的规则相同）
/// - 桥接层的排版接口
/// - 视图按排版行显示：折り返した行里的上下移动、行末（End）、点击、「右端で折り返す」随窗口宽度变化
final class EditorLayoutTests: XCTestCase {
    private var window: NSWindow!
    private var scrollView: NSScrollView!
    private var view: EditorTextView!
    private var document: EditorDocument { view.document }

    override func setUpWithError() throws {
        _ = TestCore.home
        _ = NSApplication.shared
        let document = try XCTUnwrap(EditorDocument())
        window = NSWindow(contentRect: NSRect(x: 200, y: 200, width: 600, height: 400),
                          styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        view = EditorTextView(document: document)
        scrollView.documentView = view
        window.contentView = scrollView
        window.makeFirstResponder(view)
        view.contentDidChange()
    }

    override func tearDown() {
        window.close()
        window = nil
        scrollView = nil
        view = nil
    }

    private func load(_ text: String, wrapColumns: Int = 10) {
        XCTAssertEqual(document.insert(text, at: EditorPosition(line: 0, column: 0)), .success)
        XCTAssertTrue(document.setWrap(.settingWidth, columns: wrapColumns) || document.viewSettings.wrapColumns == wrapColumns)
        view.setCaret(EditorPosition(line: 0, column: 0))
    }

    /// 排版行的文字
    private func rows() -> [String] {
        (0..<document.layoutLineCount).map { i in
            let l = document.layoutLine(at: i)
            return (document.line(at: l.start.line) as NSString).substring(with: NSRange(location: l.start.column, length: l.length))
        }
    }

    // MARK: - Core Text 的文字宽度

    /// 等宽字体（Menlo）：半角一格，汉字（由 Core Text 换成别的字体）两格
    func testCoreTextWidthsFollowOriginalRule() {
        let width = document.charWidth
        XCTAssertGreaterThanOrEqual(width, 7)
        XCTAssertLessThanOrEqual(width, 9)
        XCTAssertEqual(document.insert("aあ\tb", at: EditorPosition(line: 0, column: 0)), .success)
        _ = document.setWrap(.none, columns: 0)
        let xs = document.charPositions(ofLayoutLine: 0).map(\.intValue)
        // a | あ | TAB（到第 4 桁）| b
        XCTAssertEqual(xs, [0, width, 3 * width, 4 * width, 5 * width])
    }

    /// 日文的各种字（shin 2026-11-29 问「日文也没问题吗」）：平假名・片假名・全角英数・记号占两格，
    /// 半角片假名（Menlo 里没有，换成的字体比半角窄）也占一格，与原版ＭＳ ゴシック相同，上下的列对齐
    func testJapaneseWidthsOnGrid() {
        let w = document.charWidth
        let full = "あアＡ０＠「」、。・ー～漢　"
        let half = "aｱｲﾞﾟｰ"
        XCTAssertEqual(document.insert(full + half + "\n", at: EditorPosition(line: 0, column: 0)), .success)
        _ = document.setWrap(.none, columns: 0)
        let xs = document.charPositions(ofLayoutLine: 0).map(\.intValue)
        var expected = [0]
        for _ in full { expected.append(expected.last! + 2 * w) }
        for _ in half { expected.append(expected.last! + w) }
        XCTAssertEqual(Array(xs.prefix(expected.count)), expected)
    }

    // MARK: - 桥接层

    func testBridgeLayoutLines() {
        load("0123456789ABCDEFGHIJKL\nxyz\n")
        XCTAssertEqual(rows(), ["0123456789", "ABCDEFGHIJ", "KL", "xyz"])
        XCTAssertEqual(document.layoutLine(at: 1).start.column, 10)
        XCTAssertEqual(document.layoutLine(at: 1).eol, .none)
        XCTAssertEqual(document.layoutLine(at: 2).eol, .lf)
        let p = document.layoutPosition(of: EditorPosition(line: 0, column: 12))
        XCTAssertEqual(p.line, 1)
        XCTAssertEqual(p.x, 2 * document.charWidth)
        let back = document.logicPosition(of: p)
        XCTAssertEqual(back.line, 0)
        XCTAssertEqual(back.column, 12)
        XCTAssertEqual(document.viewSettings.wrapMethod, .settingWidth)
        XCTAssertEqual(document.layoutWidth, 10 * document.charWidth)

        // 编辑后排版跟着变
        XCTAssertEqual(document.replace(EditorRange(from: EditorPosition(line: 0, column: 0), to: EditorPosition(line: 0, column: 10)), with: ""), .success)
        XCTAssertEqual(rows(), ["ABCDEFGHIJ", "KL", "xyz"])
        // 正好 10 桁的行：换行符到下一行（与原版相同）
        XCTAssertEqual(document.replace(EditorRange(from: EditorPosition(line: 0, column: 0), to: EditorPosition(line: 0, column: 2)), with: ""), .success)
        XCTAssertEqual(rows(), ["CDEFGHIJKL", "", "xyz"])
    }

    // MARK: - 视图

    func testViewShowsLayoutLines() {
        load("0123456789ABCDEFGHIJKL\nxyz\n")
        // 4 个排版行 + 最后的空行（[EOF] 的行）
        XCTAssertEqual(view.displayLineCount, 5)
    }

    /// 上下移动按排版行：折り返した行里也一行一行地移动
    func testMoveDownWithinWrappedLine() {
        load("0123456789ABCDEFGHIJKL\nxyz\n")
        view.setCaret(EditorPosition(line: 0, column: 3))
        let firstY = view.caretRect.minY
        view.doCommand(by: #selector(NSResponder.moveDown(_:)))
        XCTAssertEqual(view.caret.line, 0)
        XCTAssertEqual(view.caret.column, 13)
        XCTAssertEqual(view.caretRect.minY, firstY + view.lineHeight, accuracy: 0.5)
        view.doCommand(by: #selector(NSResponder.moveDown(_:)))
        XCTAssertEqual(view.caret.column, 22, "短的行到行末")
        view.doCommand(by: #selector(NSResponder.moveDown(_:)))
        XCTAssertEqual(view.caret.line, 1)
        XCTAssertEqual(view.caret.column, 3, "横向位置保持在第一行的第 3 桁")
    }

    /// 行末（End）：折り返した行里是这一行的末尾。光标留在同一行（不跳到下一行的开头）
    func testEndOfWrappedLineStaysOnSameRow() {
        load("0123456789ABCDEFGHIJKL\n")
        view.setCaret(EditorPosition(line: 0, column: 3))
        let y = view.caretRect.minY
        view.doCommand(by: #selector(NSResponder.moveToEndOfLine(_:)))
        XCTAssertEqual(view.caret.column, 10)
        XCTAssertEqual(view.caretRect.minY, y, accuracy: 0.5)
        // 行首：这一行的开头
        view.doCommand(by: #selector(NSResponder.moveToBeginningOfLine(_:)))
        XCTAssertEqual(view.caret.column, 0)
        // 在第 2 个排版行按行首
        view.doCommand(by: #selector(NSResponder.moveDown(_:)))
        view.doCommand(by: #selector(NSResponder.moveToBeginningOfLine(_:)))
        XCTAssertEqual(view.caret.column, 10)
        XCTAssertEqual(view.caretRect.minY, y + view.lineHeight, accuracy: 0.5)
    }

    /// 点击：排版行和字符的位置
    func testClickPositions() {
        load("0123456789ABCDEFGHIJKL\n")
        let w = CGFloat(document.charWidth)
        let rect = view.caretRect   // 第 0 行、第 0 字
        // 第 2 个排版行（"ABCDEFGHIJ"）的第 3 个字的左半
        let p = view.position(at: NSPoint(x: rect.minX + 3 * w + 1, y: rect.midY + view.lineHeight))
        XCTAssertEqual(p.line, 0)
        XCTAssertEqual(p.column, 13)
    }

    /// 输入法的候选窗口位置：折り返した行在下一行
    func testFirstRectOnWrappedLine() {
        load("0123456789ABCDEFGHIJKL\n")
        let first = view.firstRect(forCharacterRange: NSRange(location: 0, length: 1), actualRange: nil)
        let wrapped = view.firstRect(forCharacterRange: NSRange(location: 10, length: 1), actualRange: nil)
        XCTAssertEqual(wrapped.minX, first.minX, accuracy: 0.5)
        XCTAssertLessThan(wrapped.minY, first.minY)
        // 跨越折り返し的范围只回答第一行的部分
        var actual = NSRange()
        _ = view.firstRect(forCharacterRange: NSRange(location: 8, length: 4), actualRange: &actual)
        XCTAssertEqual(actual, NSRange(location: 8, length: 2))
    }

    /// 卡死测试后的修正：全文只复制一份（桥接层直接写进 NSString 的内存）。内容和原来一样
    func testFullTextIsExact() {
        XCTAssertEqual(document.text, "", "空文档")
        let text = "0123456789\r\nあいう\tえお😀\n\rlast line without eol"
        XCTAssertEqual(document.insert(text, at: EditorPosition(line: 0, column: 0)), .success)
        XCTAssertEqual(document.text, text)
        XCTAssertEqual((document.text as NSString).length, document.textLength)
        XCTAssertEqual(view.accessibilityValue() as? String, text, "辅助功能读到的也是全文")
    }

    /// 卡死测试后的修正：firstRect 的终点直接算。各种范围的结果和原来一个字一个字找的做法完全一样
    func testFirstRectMatchesSteppingEveryCharacter() {
        defer { EditorTextView.firstRectStepsEveryCharacterForTesting = false }
        let text = "0123456789ABCDEFGHIJKL\r\nあいう\tえお😀かきくけこさしすせそ\n\nlast"
        load(text)
        let length = (text as NSString).length
        // 光标放在各种位置（折り返し的位置、行末、文末），行末的算法两种都试
        for caret in [EditorPosition(line: 0, column: 0), EditorPosition(line: 0, column: 10), EditorPosition(line: 0, column: 22),
                      EditorPosition(line: 1, column: 5), EditorPosition(line: 3, column: 4)] {
            for atLineEnd in [false, true] {
                view.setCaret(caret)
                view.caretAtLineEnd = atLineEnd
                for location in 0...length {
                    for count in [0, 1, 2, 5, 9, 10, 11, 30, 1000] {
                        let range = NSRange(location: location, length: count)
                        var fast = NSRange(), slow = NSRange()
                        EditorTextView.firstRectStepsEveryCharacterForTesting = false
                        let a = view.firstRect(forCharacterRange: range, actualRange: &fast)
                        EditorTextView.firstRectStepsEveryCharacterForTesting = true
                        let b = view.firstRect(forCharacterRange: range, actualRange: &slow)
                        XCTAssertEqual(fast, slow, "range \(range) caret \(caret.line):\(caret.column) atLineEnd \(atLineEnd)")
                        XCTAssertEqual(a, b, "range \(range) caret \(caret.line):\(caret.column) atLineEnd \(atLineEnd)")
                    }
                }
            }
        }
    }

    /// 长度特别大的范围（Int.max 等）也不闪退（原来加法溢出），答案和问到文末一样。未确定的文字在的时候也一样
    func testFirstRectWithAHugeLength() {
        load("0123456789ABCDEFGHIJKL\r\nあいう\n")
        for marked in [false, true] {
            if marked {
                view.setCaret(EditorPosition(line: 1, column: 1))
                view.setMarkedText("へんかん", selectedRange: NSRange(location: 4, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
                XCTAssertTrue(view.hasMarkedText())
            }
            let end = document.textLength + (marked ? 4 : 0)
            for location in [0, 3, 12, 24, 26, end] {
                var expected = NSRange(), actual = NSRange()
                let toEnd = view.firstRect(forCharacterRange: NSRange(location: location, length: end - location), actualRange: &expected)
                for length in [Int.max, Int.max - 1, Int.max - location] {
                    let rect = view.firstRect(forCharacterRange: NSRange(location: location, length: length), actualRange: &actual)
                    XCTAssertEqual(actual, expected, "location \(location) length \(length) marked \(marked)")
                    XCTAssertEqual(rect, toEnd, "location \(location) length \(length) marked \(marked)")
                }
            }
        }
    }

    /// 很长的一行：问很长的范围也只问两三次排版位置（原来是范围里每个字问一次，一行 200 万字时卡 1.6 秒）
    func testFirstRectOnVeryLongLineAsksLayoutOnlyAFewTimes() {
        let line = String(repeating: "abcdefghi ", count: 20_000)	// 20 万字的一行
        load(line, wrapColumns: 10240)
        view.setCaret(EditorPosition(line: 0, column: 150_000))
        EditorTextView.layoutPositionQueriesForTesting = 0
        var actual = NSRange()
        let rect = view.firstRect(forCharacterRange: NSRange(location: 100_000, length: 5_000), actualRange: &actual)
        XCTAssertLessThanOrEqual(EditorTextView.layoutPositionQueriesForTesting, 6)
        XCTAssertEqual(actual.location, 100_000)
        XCTAssertGreaterThan(actual.length, 0)
        XCTAssertGreaterThan(rect.width, 0)
    }

    /// 設定 > 折り返し方法
    func testWrapMethodMenu() {
        load("0123456789ABCDEFGHIJKL\n")
        view.wrapNone(nil)
        XCTAssertEqual(document.viewSettings.wrapMethod, .none)
        XCTAssertEqual(rows(), ["0123456789ABCDEFGHIJKL"])
        let item = NSMenuItem(title: "", action: #selector(EditorTextView.wrapNone(_:)), keyEquivalent: "")
        XCTAssertTrue(view.validateMenuItem(item))
        XCTAssertEqual(item.state, .on)

        // 指定桁で折り返す：类型别设置的桁数
        view.wrapSettingWidth(nil)
        XCTAssertEqual(document.viewSettings.wrapMethod, .settingWidth)
        XCTAssertEqual(document.viewSettings.wrapColumns, document.viewSettings.typeWrapColumns)
        XCTAssertEqual(item.state, .on)
        XCTAssertTrue(view.validateMenuItem(item))
        XCTAssertEqual(item.state, .off)
    }

    /// 右端で折り返す：窗口宽度变了，折り返し桁数跟着变
    func testWindowWidthWrapFollowsWindowSize() {
        load(String(repeating: "x", count: 200) + "\n")
        view.wrapWindowWidth(nil)
        let wide = document.viewSettings.wrapColumns
        XCTAssertEqual(document.viewSettings.wrapMethod, .windowWidth)
        XCTAssertGreaterThan(wide, 40)
        XCTAssertLessThanOrEqual(CGFloat(wide * document.charWidth), scrollView.contentSize.width)
        window.setContentSize(NSSize(width: 300, height: 400))
        let narrow = document.viewSettings.wrapColumns
        XCTAssertLessThan(narrow, wide)
        XCTAssertEqual(rows().first?.count, narrow)
    }
}
