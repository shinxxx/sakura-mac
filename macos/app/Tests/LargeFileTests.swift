// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge
import XCTest

/// 大文件・超长的行（性能第 5 步）。
///
/// 快慢由 macos/tools/perf/run-perf.sh（large1m、large5m、typing-long）量。这里确认为了变快而改的地方
/// 结果和以前一样：
/// - 超长的一行，语法颜色只算到画面上用到的部分，画面上每个字的颜色和算整行时相同
/// - 排版行里每个字的位置：不经过 NSNumber 的数组的取法和原来的取法相同
/// - 文档的偏移和位置的换算（输入法每次打字都要用）在行很多的文档里和一行一行数的结果相同
final class LargeFileTests: XCTestCase {
    private var window: NSWindow!
    private var view: EditorTextView!
    private var document: EditorDocument { view.document }
    private var workDir: URL!

    override func setUpWithError() throws {
        _ = TestCore.home
        _ = NSApplication.shared
        workDir = FileManager.default.temporaryDirectory.appendingPathComponent("large-file-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: workDir, withIntermediateDirectories: true)
    }

    override func tearDown() {
        window?.close()
        window = nil
        view = nil
        try? FileManager.default.removeItem(at: workDir)
    }

    private func open(_ name: String, _ text: String) throws {
        let url = workDir.appendingPathComponent(name)
        try Data(text.utf8).write(to: url)
        let document = try XCTUnwrap(EditorDocument())
        XCTAssertEqual(document.open(path: url.path), .success)
        window = NSWindow(contentRect: NSRect(x: 200, y: 200, width: 640, height: 420),
                          styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 640, height: 420))
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        view = EditorTextView(document: document)
        view.pasteboard = NSPasteboard(name: NSPasteboard.Name("large-file-tests-\(UUID().uuidString)"))
        scrollView.documentView = view
        window.contentView = scrollView
        window.makeFirstResponder(view)
        view.contentDidChange()
    }

    /// 一行 40 万字的 C++：关键字、数字、字符串、注释、URL 混在一起
    private static let longLine: String = {
        let pieces = ["int x = 12345; ", "return \"text\"; ", "/* note */ ", "while (1) { } ", "'c' ", "https://example.com/a ", "foo_bar(0x1F); "]
        var s = ""
        var i = 0
        while s.utf16.count < 400_000 {
            s += pieces[(i * 7 + i / 3) % pieces.count]
            i += 1
        }
        return s
    }()

    /// 从整行的结果做出来的、画面上第 r 行每个字的颜色（以前的算法）
    private func colorsFromWholeLine(row r: Int) -> [EditorColorSetting?] {
        let current = view.row(r)
        var result = [EditorColorSetting?](repeating: nil, count: current.text.length)
        for run in document.syntaxColors(line: current.start.line) {
            let lo = max(0, run.from - current.start.column)
            let hi = min(current.text.length, run.to - current.start.column)
            let info = view.color(run.color)
            if lo < hi && info.display {
                for i in lo..<hi { result[i] = info }
            }
        }
        return result
    }

    private static func bytes(_ c: EditorColorSetting?) -> [UInt8] {
        guard var c else { return [] }
        return withUnsafeBytes(of: &c) { Array($0) }
    }

    /// 两组颜色第一个不同的下标（相同是 nil）
    private func firstDifference(_ a: [EditorColorSetting?], _ b: [EditorColorSetting?]) -> Int? {
        if a.count != b.count { return min(a.count, b.count) }
        return a.indices.first { Self.bytes(a[$0]) != Self.bytes(b[$0]) }
    }

    /// 测试自己定的可见范围（不靠窗口实际显示的情况：CI 的机器上 visibleRect 是整个视图）：上面 8 行
    /// （按行数定：别的测试改过字体的大小时行高不一样）
    private var visibleHeight: CGFloat { view.lineHeight * 8 }

    private func visibleRows() -> ClosedRange<Int> {
        let last = min(view.displayLineCount - 1, Int((visibleHeight / view.lineHeight).rounded(.up)))
        return 0...max(0, last)
    }

    func testLongLineColorsOnlyScannedAsFarAsVisibleAndMatchWholeLine() throws {
        try open("long.cpp", Self.longLine + "\nint tail = 1;\n")
        let length = document.line(at: 0).utf16.count
        XCTAssertGreaterThan(view.displayLineCount, 30, "一行分成很多排版行（原版：折り返さない也在 10240 桁处折）")
        view.syntaxScanVisibleMaxY = visibleHeight
        XCTAssertLessThan(visibleRows().upperBound, view.displayLineCount - 3, "可见范围里只有这一行的前面一部分")

        // 开头：只算到画面上最后一个排版行
        let rows = visibleRows()
        for r in rows {
            let actual = view.syntaxColors(row: r)
            XCTAssertFalse(actual.isEmpty)
            XCTAssertNil(firstDifference(actual, colorsFromWholeLine(row: r)), "row \(r)")
            XCTAssertGreaterThan(actual.compactMap { $0 }.count, 100, "有颜色的字很多")
        }
        let scanned = try XCTUnwrap(view.syntaxScannedLimitForTesting(line: 0))
        XCTAssertLessThan(scanned, length, "没有算整行")
        let lastVisible = view.row(rows.upperBound)
        XCTAssertGreaterThanOrEqual(scanned, lastVisible.start.line == 0 ? lastVisible.start.column + lastVisible.text.length : 0)

        // 打一个字：重新算，也只算到画面内
        view.setCaret(EditorPosition(line: 0, column: 5))
        view.insertText("Z", replacementRange: NSRange(location: NSNotFound, length: 0))
        XCTAssertNil(view.syntaxScannedLimitForTesting(line: 0), "文字变了，以前算的不能用")
        for r in visibleRows() {
            XCTAssertNil(firstDifference(view.syntaxColors(row: r), colorsFromWholeLine(row: r)), "after typing: row \(r)")
        }
        XCTAssertLessThan(try XCTUnwrap(view.syntaxScannedLimitForTesting(line: 0)), length)

        // 画面外后面的排版行要用时：算整行，结果一样
        let far = view.displayLineCount - 3
        XCTAssertEqual(view.row(far).start.line, 0)
        XCTAssertNil(firstDifference(view.syntaxColors(row: far), colorsFromWholeLine(row: far)), "far row")
        XCTAssertEqual(view.syntaxScannedLimitForTesting(line: 0), Int.max, "这次算了整行")

        // 普通的行总是整行
        let tailRow = view.displayLineCount - 2
        XCTAssertEqual(view.row(tailRow).start.line, 1)
        XCTAssertFalse(view.syntaxColors(row: tailRow).isEmpty)
        XCTAssertEqual(view.syntaxScannedLimitForTesting(line: 1), Int.max)
    }

    func testCharPositionDataMatchesNumberArray() throws {
        try open("positions.txt", "a\tあ😀b\tｱｲ 漢字 e\u{301}\n\n" + Self.longLine.prefix(30_000) + "\nlast")
        for r in 0..<document.layoutLineCount {
            let numbers = document.charPositions(ofLayoutLine: r).map { CGFloat($0.intValue) }
            XCTAssertEqual(EditorTextView.charPositions(document, layoutLine: r), numbers, "row \(r)")
            XCTAssertEqual(view.row(r).xs, numbers, "row \(r)")
        }
        // 范围外：和原来一样只有一个 0
        XCTAssertEqual(EditorTextView.charPositions(document, layoutLine: 9999), [0])
        XCTAssertEqual(EditorTextView.charPositions(document, layoutLine: -1), [0])
    }

    func testOffsetsInDocumentWithManyLines() throws {
        // 2 万行（行的块有好几个），行的长度各不相同，CRLF 和 LF 混着
        var text = ""
        var starts: [Int] = [0]
        var lengths: [Int] = []
        for i in 0..<20_000 {
            let body = String(repeating: "x", count: (i * 37) % 23) + "\(i)"
            let eol = i % 5 == 0 ? "\r\n" : "\n"
            text += body + eol
            lengths.append(body.utf16.count)
            starts.append(starts.last! + body.utf16.count + eol.utf16.count)
        }
        try open("many.txt", text)
        XCTAssertEqual(document.lineCount, 20_000)
        XCTAssertEqual(document.textLength, starts.last!)
        var seed: UInt32 = 12345
        func rnd(_ n: Int) -> Int {
            seed = seed &* 1664525 &+ 1013904223
            return Int((seed >> 8) % UInt32(n))
        }
        for _ in 0..<2000 {
            let line = rnd(20_000)
            let column = rnd(lengths[line] + 1)
            let offset = starts[line] + column
            XCTAssertEqual(document.offset(of: EditorPosition(line: line, column: column)), offset)
            let p = document.position(atOffset: offset)
            XCTAssertEqual(p.line, line)
            XCTAssertEqual(p.column, column)
        }
        // 中间加一行以后，后面的都往后移
        XCTAssertEqual(document.insert("inserted\n", at: EditorPosition(line: 10_000, column: 0)), .success)
        XCTAssertEqual(document.textLength, starts.last! + 9)
        XCTAssertEqual(document.offset(of: EditorPosition(line: 15_001, column: 0)), starts[15_000] + 9)
        XCTAssertEqual(document.offset(of: EditorPosition(line: 5_000, column: 0)), starts[5_000])
        let p = document.position(atOffset: starts[19_999] + 9)
        XCTAssertEqual(p.line, 20_000)
        XCTAssertEqual(p.column, 0)
    }

    /// 可见范围是整个视图时（窗口没有显示出来的机器、视图不在窗口里）：算整行，颜色一样
    func testLongLineColorsWhenWholeViewIsVisible() throws {
        try open("whole.cpp", Self.longLine + "\nint tail = 1;\n")
        for maxY in [view.bounds.maxY, 0, CGFloat.infinity, -5] {
            view.syntaxScanVisibleMaxY = maxY
            view.contentDidChange()
            for r in [0, 1, view.displayLineCount - 3] {
                XCTAssertNil(firstDifference(view.syntaxColors(row: r), colorsFromWholeLine(row: r)), "maxY \(maxY) row \(r)")
            }
            if maxY == view.bounds.maxY || maxY == .infinity {
                XCTAssertGreaterThanOrEqual(try XCTUnwrap(view.syntaxScannedLimitForTesting(line: 0)), document.line(at: 0).utf16.count, "整行")
            }
        }
        // 不在窗口里的视图
        let detached = EditorTextView(document: document)
        detached.contentDidChange()
        for r in [0, detached.displayLineCount - 3] {
            XCTAssertNil(firstDifference(detached.syntaxColors(row: r), colorsFromWholeLine(row: r)), "detached row \(r)")
        }
    }

    /// ミニマップを描くための視図（画面に出ていない。大きさがとても大きいこともある）でも语法颜色が取れる：
    /// 颜色を数える範囲を visibleRect から決めていて、Int にできない値で落ちた（第 69 步の対照の F_SHOWMINIMAP）
    func testSyntaxColorsInMiniMapRendererWithHugeFrame() throws {
        try open("mini.cpp", "int a = 1; // note\nreturn \"text\";\n" + Self.longLine + "\n")
        let renderer = EditorTextView(document: document)
        renderer.miniMapPageRows = { 0..<10 }
        renderer.frame = NSRect(x: 0, y: 0, width: 200, height: 1e300)
        renderer.contentDidChange()
        for row in 0..<min(4, renderer.displayLineCount) {
            let colors = renderer.charColors(row: row)
            let expected = view.charColors(row: row)
            XCTAssertEqual(colors.count, expected.count, "row \(row)")
        }
    }
}
