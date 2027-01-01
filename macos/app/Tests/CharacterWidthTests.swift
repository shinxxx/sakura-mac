// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import CoreText
import EditorBridge
import XCTest

/// 字的宽度（1.0.2 的性能优化 P19・P20）。
///
/// 以前每一种字都要让 Core Text 量一次；哪个字体里都没有的字（用错编码打开的文件・二进制文件里有几千种），量一个要 15 毫秒，
/// 打开一个文件要等几十秒。现在表里有的字不量，哪个字体里都没有的字只量一次。
///
/// - 量的次数
/// - 宽度和直接让 Core Text 量的一样；没有分配的编号，只有真的哪个字体里都没有的才用记住的宽度，装了有那个字的字体就用它的宽度
///
/// 全部的字（U+0000〜U+10FFFF）× 几种字体的比较，2026-12-26 用别的工具做过，和 1.0.2 之前完全一样。这里只看有代表性的
final class CharacterWidthTests: XCTestCase {
    private var windows: [NSWindow] = []

    override func setUp() {
        super.setUp()
        _ = TestCore.home
        _ = NSApplication.shared
        BundledFonts.register()
    }

    override func tearDown() {
        windows.forEach { $0.close() }
        windows = []
        EditorTextView.resetFont()
        super.tearDown()
    }

    // MARK: - 帮手

    private static func units(_ code: UInt32) -> [unichar] {
        code < 0x10000 ? [unichar(code)] : [unichar(0xD800 + ((code - 0x10000) >> 10)), unichar(0xDC00 + ((code - 0x10000) & 0x3FF))]
    }

    private func font(_ name: String, _ size: CGFloat) throws -> NSFont { try XCTUnwrap(NSFont(name: name, size: size), name) }

    /// 一行一个字的文档里，每个字排了多宽（点）
    private func widths(_ codes: [UInt32], _ font: NSFont) throws -> [CGFloat] {
        let units: [unichar] = codes.flatMap { Self.units($0) + [0x0A] }
        let text = units.withUnsafeBufferPointer { NSString(characters: $0.baseAddress!, length: $0.count) } as String	// 不成对的代理也照原样
        EditorTextView.setFont(font)
        let document = try XCTUnwrap(EditorDocument())
        let view = EditorTextView(document: document, font: font)
        let window = NSWindow(contentRect: NSRect(x: 200, y: 200, width: 600, height: 300), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        windows.append(window)
        let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 600, height: 300))
        scrollView.documentView = view
        window.contentView = scrollView
        XCTAssertEqual(document.insert(text, at: EditorPosition(line: 0, column: 0)), .success)
        view.contentDidChange()
        XCTAssertEqual(document.lineCount, codes.count)
        return codes.indices.map { i in
            let row = view.row(i)
            XCTAssertEqual(row.start.line, i)
            return (row.xs.last ?? 0) - (row.xs.first ?? 0)
        }
    }

    /// 应该排多宽：直接让 Core Text 量，再按原版的规则凑整（等宽的字体：BMP 的字比半格宽就是两个半格，不到半格但有一半以上就是半格。最少 1 点）
    private func expected(_ code: UInt32, _ font: NSFont) -> CGFloat {
        let width = measured(code, font), half = measured(0x78, font)
        if font.isFixedPitch && code < 0x10000 {
            if width > half { return half * 2 }
            if width * 2 >= half { return half }
        }
        return max(1, width)
    }

    /// 直接让 Core Text 量（和画的时候一样，不用连字），四舍五入成整数。同梱的更紗黒体：比半格宽的补助平面的字正好一格全角
    private func measured(_ code: UInt32, _ font: NSFont) -> CGFloat {
        let units = Self.units(code)
        let string = NSString(characters: units, length: units.count) as String
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: string, attributes: [.font: font, .ligature: 0]))
        let width = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
        if font.fontName.hasPrefix("Sarasa-Mono-"), code >= 0x10000, width > font.pointSize * 0.75 { return font.pointSize }
        return width.rounded(.toNearestOrAwayFromZero)
    }

    /// 没有分配的补助平面的编号（第 14 面的前半除外：看不见的字），从 start 开始每隔 step 一个
    private func unassigned(from start: UInt32, step: UInt32, count: Int) -> [UInt32] {
        let illegal = CFCharacterSetGetPredefined(.illegal)
        var codes: [UInt32] = [], code = start
        while codes.count < count && code < 0xF0000 {
            if !(0xE0000...0xE0FFF).contains(code), CFCharacterSetIsLongCharacterMember(illegal, code) { codes.append(code) }
            code += step
        }
        XCTAssertEqual(codes.count, count)
        return codes
    }

    /// 等「哪个字体里都没有的字」的表做好（找到几种这样的字以后，在别的线程里做；做好以前，新的一种字还是量一次）
    private func waitForTable() throws {
        let text = String(String.UnicodeScalarView(unassigned(from: 0x50000, step: 101, count: 40).compactMap(UnicodeScalar.init)))
        _ = EditorTextView.markingMissingCharacters(text, font: try font("Menlo-Regular", 12))
        let limit = Date(timeIntervalSinceNow: 20)
        while !EditorCore.hasMissingCharacterTable && Date() < limit { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01)) }
        XCTAssertTrue(EditorCore.hasMissingCharacterTable)
    }

    // MARK: - 量几次

    /// 表里有的字（ＭＳ ゴシック的宽度）：不量
    func testCharactersInTheTableAreNotMeasured() throws {
        let font = try font(EditorTextView.defaultFontName, 32)
        let before = EditorCore.measuredTextCount
        let widths = try widths(Array(0x4E00..<0x5E00), font)
        XCTAssertLessThan(EditorCore.measuredTextCount - before, 60, "4096 个汉字，一个也不用量")
        XCTAssertEqual(Set(widths), [32], "都是一格全角")
    }

    /// 哪个字体里都没有的字：表做好以后，几百种只量十几次
    func testCharactersInNoFontAreMeasuredOnce() throws {
        try waitForTable()
        for (name, size) in [(EditorTextView.defaultFontName, CGFloat(33)), ("Menlo-Regular", 33)] {
            let font = try font(name, size)
            let codes = unassigned(from: 0x40000, step: 37, count: 300) + (0..<300).map { 0xD800 + UInt32($0) * 6 }	// 后一半是不成对的代理
            let before = EditorCore.measuredTextCount
            let widths = try widths(codes, font)
            XCTAssertLessThan(EditorCore.measuredTextCount - before, 60, name)
            XCTAssertEqual(Set(widths.prefix(300)).count, 1, "\(name)：都是同样的方框")
            XCTAssertEqual(widths[0], expected(codes[0], font), name)
            XCTAssertEqual(widths[300], expected(codes[300], font), name)
        }
    }

    // MARK: - 宽度一样

    /// 有代表性的字 × 几种字体：和直接量的一样
    func testWidthsAreWhatCoreTextMeasures() throws {
        try waitForTable()	// 之后用查好的表来判断
        let codes: [UInt32] = [
            0xD800, 0xD8FF, 0xDBFF, 0xDC00, 0xDFFF,	// 不成对的代理
            0x10000, 0x10400, 0x12000, 0x13000, 0x1B000, 0x1D400, 0x1F1E6, 0x1F3FB, 0x1F600, 0x1F9D1, 0x1E900, 0x20000, 0x2A6DF, 0x30000,	// 分配了的
            0xE0001, 0xE0020, 0xE007F, 0xE0100, 0xE01EF, 0xE0200, 0xE0FFF,	// 看不见的字
            0x1FFFE, 0x1FFFF, 0x2FA20, 0x2FFFF, 0x3FFFD, 0x40000, 0x5ABCD, 0x9FFFF, 0xCFFFF, 0xD1234, 0xE1000, 0xEFFFF,	// 没有分配的
            0xF0000, 0xFFFFD, 0x100000, 0x10FFFD, 0x10FFFF,	// 私用
        ]
        for (name, size) in [(EditorTextView.defaultFontName, CGFloat(17)), (EditorTextView.defaultFontName, 28), ("Menlo-Regular", 17), ("Menlo-Regular", 9),
                             ("Helvetica", 17), ("HiraginoSans-W3", 17)] {
            let font = try font(name, size)
            let widths = try widths(codes, font)
            for (code, width) in zip(codes, widths) {
                XCTAssertEqual(width, expected(code, font), "\(name) \(size) U+\(String(code, radix: 16, uppercase: true))")
            }
        }
        // BMP：别的字体（没有表）里有・没有的字
        let bmp: [UInt32] = [0x20, 0x41, 0xA0, 0xE9, 0x300, 0x3B1, 0x410, 0x5D0, 0x627, 0xE01, 0x1100, 0x200B, 0x200D, 0x2014, 0x20AC,
                             0x2500, 0x3042, 0x4E00, 0xA504, 0xA984, 0xAC00, 0xE000, 0xF8FF, 0xFE0F, 0xFEFF, 0xFF71, 0xFFFD, 0xFFFF]
        for name in ["Menlo-Regular", "Helvetica", "HiraginoSans-W3"] {
            let font = try font(name, 17)
            for (code, width) in zip(bmp, try widths(bmp, font)) {
                XCTAssertEqual(width, expected(code, font), "\(name) U+\(String(code, radix: 16, uppercase: true))")
            }
        }
    }

    // MARK: - 有那个字的字体

    /// 装了有「没有分配的编号」的字的字体（新的 Unicode 的字）：用它的宽度，不是方框的宽度。取下以后又是方框
    func testFontThatHasAnUnassignedCharacter() throws {
        let codes: [UInt32] = [0x9ABCD, 0x9ABCF], other: UInt32 = 0x9ABCE
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("SakuraTestFont-\(UUID().uuidString).ttf")
        try TinyFont.data(name: "SakuraTestFont", characters: codes, advance: 270).write(to: url)
        defer {
            CTFontManagerUnregisterFontsForURL(url as CFURL, .process, nil)
            try? FileManager.default.removeItem(at: url)
        }
        // 先查好「全部字体里有的字」
        _ = try widths(unassigned(from: 0x60000, step: 101, count: 40), font("Menlo-Regular", 12))
        func check(_ size: CGFloat, _ what: String) throws -> [CGFloat] {	// 每次换一个大小（量过的宽度会记住，和以前一样）
            let font = try font("Menlo-Regular", size)
            let widths = try widths(codes + [other], font)
            for (code, width) in zip(codes + [other], widths) { XCTAssertEqual(width, expected(code, font), "\(what)：U+\(String(code, radix: 16))") }
            return widths
        }
        let box = try check(40, "装之前")
        XCTAssertEqual(Set(box).count, 1)
        var error: Unmanaged<CFError>?
        XCTAssertTrue(CTFontManagerRegisterFontsForURL(url as CFURL, .process, &error), "\(String(describing: error?.takeRetainedValue()))")
        // 选那个字体：刚装好（系统的通知还没到）就是它的字的宽度，不是方框的
        func checkOwn(_ size: CGFloat, _ what: String) throws {
            let own = try font("SakuraTestFont", size)
            XCTAssertEqual(try widths(codes + [other], own), [27 * size / 100, 27 * size / 100, measured(other, own)].map { $0.rounded(.toNearestOrAwayFromZero) }, what)
        }
        try checkOwn(70, "刚装好")
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.2))
        _ = try check(41, "装了以后")
        try checkOwn(60, "通知到了以后")
        XCTAssertTrue(CTFontManagerUnregisterFontsForURL(url as CFURL, .process, nil))
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.2))
        XCTAssertEqual(Set(try check(42, "取下以后")).count, 1)
    }

    /// 量的途中（别的线程在调查全部的字体）装・取下字体：不会互相等着不动，宽度也对
    func testFontsChangeWhileMeasuring() throws {
        let code: UInt32 = 0x9ABCD
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("SakuraTestFont2-\(UUID().uuidString).ttf")
        try TinyFont.data(name: "SakuraTestFont2", characters: [code], advance: 270).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        _ = try widths(unassigned(from: 0x70000, step: 101, count: 40), font("Menlo-Regular", 12))
        let finished = expectation(description: "装・取下")
        DispatchQueue.global().async {
            for _ in 0..<4 {
                CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
                usleep(100_000)
                CTFontManagerUnregisterFontsForURL(url as CFURL, .process, nil)
                usleep(100_000)
            }
            finished.fulfill()
        }
        let codes = unassigned(from: 0x80000, step: 53, count: 60)
        for size in 20..<26 {
            let font = try font("Menlo-Regular", CGFloat(size))
            let widths = try widths(codes, font)
            XCTAssertEqual(Set(widths), [expected(codes[0], font)])
        }
        wait(for: [finished], timeout: 30)
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.2))
        let font = try font("Menlo-Regular", 27)
        XCTAssertEqual(try widths([code], font), [expected(code, font)])
    }
}

/// 只有几个字（同样的方块）的 TrueType 字体
enum TinyFont {
    static func data(name: String, characters: [UInt32], advance: UInt16) -> Data {
        func u16(_ values: Int...) -> Data { Data(values.flatMap { [UInt8(truncatingIfNeeded: $0 >> 8), UInt8(truncatingIfNeeded: $0)] }) }
        func u32(_ values: Int...) -> Data { Data(values.flatMap { v in [24, 16, 8, 0].map { UInt8(truncatingIfNeeded: v >> $0) } }) }
        let sorted = characters.sorted()
        // 字形 1：方块（4 个点）
        var glyph = u16(1, 0, 0, 200, 700, 3, 0) + Data([1, 1, 1, 1])
        glyph += u16(0, 200, 0, -200) + u16(0, 0, 700, 0)
        while glyph.count % 4 != 0 { glyph.append(0) }
        var map = u16(12, 0) + u32(16 + 12 * sorted.count, 0, sorted.count)
        for code in sorted { map += u32(Int(code), Int(code), 1) }
        let cmap = u16(0, 2, 0, 4) + u32(20) + u16(3, 10) + u32(20) + map
        let names = [(1, name), (2, "Regular"), (3, name + " 1.0"), (4, name), (5, "Version 1.0"), (6, name)]
        var records = Data(), strings = Data()
        for (id, value) in names {
            let bytes = value.data(using: .utf16BigEndian)!
            records += u16(3, 1, 0x409, id, bytes.count, strings.count)
            strings += bytes
        }
        let tables: [(String, Data)] = [
            ("OS/2", u16(4, Int(advance), 400, 5, 0, 650, 600, 0, 75, 650, 600, 0, 350, 50, 250, 0) + Data(count: 10) + u32(0, 1 << 25, 0, 0) + Data("SKRA".utf8)
                + u16(0x40, 0xFFFF, 0xFFFF, 800, -200, 0, 800, 200) + u32(1, 0) + u16(500, 700, 0, 32, 1)),
            ("cmap", cmap),
            ("glyf", glyph),
            ("head", u32(0x10000, 0x10000, 0, 0x5F0F3CF5) + u16(3, 1000) + u32(0, 0, 0, 0) + u16(0, 0, 200, 700, 0, 8, 2, 0, 0)),
            ("hhea", u32(0x10000) + u16(800, -200, 0, Int(advance), 0, 0, 200, 1, 0, 0, 0, 0, 0, 0, 0, 2)),
            ("hmtx", u16(500, 0, Int(advance), 0)),
            ("loca", u16(0, 0, glyph.count / 2)),
            ("maxp", u32(0x10000) + u16(2, 4, 1, 0, 0, 2, 0, 0, 0, 0, 0, 0, 0, 0)),
            ("name", u16(0, names.count, 6 + 12 * names.count) + records + strings),
            ("post", u32(0x30000, 0) + u16(-100, 50) + u32(0, 0, 0, 0, 0)),
        ]
        func checksum(_ data: Data) -> Int {
            var padded = data
            while padded.count % 4 != 0 { padded.append(0) }
            return stride(from: 0, to: padded.count, by: 4).reduce(0) { sum, i in
                (sum + (0..<4).reduce(0) { $0 << 8 | Int(padded[i + $1]) }) & 0xFFFF_FFFF
            }
        }
        var directory = u32(0x10000) + u16(tables.count, 128, 3, tables.count * 16 - 128), body = Data()
        let start = 12 + 16 * tables.count
        for (tag, content) in tables {
            directory += Data(tag.utf8) + u32(checksum(content), start + body.count, content.count)
            body += content
            while body.count % 4 != 0 { body.append(0) }
        }
        return directory + body
    }
}
