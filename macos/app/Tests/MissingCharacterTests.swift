// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import CoreText
import EditorBridge
import XCTest

/// どのフォントにもない字（珍しい漢字・割り当てのない番号・私用領域の字。1.0.2，卡死测试）。
///
/// Core Text はそういう字を LastResort の枠で描くが、組むたびに 1 字ごとに全部のフォントを調べる（5〜20 ms）：
/// 珍しい漢字が何千字もある文書では、スクロールするたびに何秒も、アウトラインの一覧を出すだけで何十秒も止まった。
/// 今は全部のフォントの字の表を見て、先に LastResort を指して組む。
/// - 「どのフォントにもない」と言う字は、本当に Core Text も LastResort にする
/// - 組んだ結果（フォント・字形・間隔）と描いた点は、Core Text に任せたときと同じ：本文、太字、別のフォントと大きさ、アウトライン、印刷
/// - 画面いっぱいのそういう字も、すぐ組み終わる
///
/// 字の幅は CharacterWidthTests
final class MissingCharacterTests: XCTestCase {
    private var window: NSWindow?
    private var view: EditorTextView!
    private var document: EditorDocument { view.document }
    private var overrides: [TypeColorOverride] = []

    /// 珍しい字の範囲：BMP の漢字（拡張 A・追加分）・ハングル・私用領域、拡張 B〜J、割り当てのない面、第 15・16 面の私用領域
    private static let ranges: [ClosedRange<UInt32>] = [
        0x3400...0x4DBF, 0x9FA6...0x9FFF, 0xA000...0xABFF, 0xD7A4...0xD7FF, 0xE000...0xF8FF,
        0x10000...0x1FFFF, 0x20000...0x2A6DF, 0x2A700...0x2B73F, 0x2B740...0x2B81D, 0x2B820...0x2CEAD, 0x2CEB0...0x2EBE0, 0x2EBF0...0x2EE5D,
        0x30000...0x3134A, 0x31350...0x323AF, 0x323B0...0x33479, 0x40000...0x4FFFF, 0xDFFFF...0xDFFFF, 0xE1000...0xEFFFD,
        0xF0000...0xFFFFD, 0x100000...0x10FFFD,
    ]

    override func setUpWithError() throws {
        _ = TestCore.home
        _ = NSApplication.shared
        BundledFonts.register()
        try prepareTable()
    }

    override func tearDown() {
        for override in overrides.reversed() { override.restore(document) }
        overrides = []
        window?.close()
        window = nil
        view = nil
        EditorTextView.missingFontEnabled = true
        EditorTextView.resetFont()
        NotificationCenter.default.post(name: EditorTextView.fontDidChangeNotification, object: nil)
        EditorTextView.clearTypesetCache()
    }

    // MARK: - 補助

    private static func string(_ code: UInt32) -> String { UnicodeScalar(code).map { String($0) } ?? "" }

    private func spin(_ seconds: TimeInterval, until done: () -> Bool) -> Bool {
        let limit = Date(timeIntervalSinceNow: seconds)
        while !done() && Date() < limit { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01)) }
        return done()
    }

    /// そういう字をいくつも組んで、全部のフォントの字の表（別のスレッドで作る）ができるまで待つ
    private func prepareTable() throws {
        guard !EditorCore.isMissingCharacter(0x40000) else { return }
        let text = (0..<20).map { Self.string(0x40000 + $0 * 37) }.joined()
        _ = EditorTextView.markingMissingCharacters(text, font: try XCTUnwrap(NSFont(name: "Menlo-Regular", size: 13)))
        XCTAssertTrue(EditorCore.hasFoundMissingCharacters)
        XCTAssertTrue(spin(20) { EditorCore.isMissingCharacter(0x40000) }, "表ができない")
    }

    /// Core Text は、この字をどのフォントで描くか
    private func fallbackName(_ code: UInt32, _ font: NSFont) -> String {
        let string = Self.string(code) as CFString
        return CTFontCopyPostScriptName(CTFontCreateForString(font as CTFont, string, CFRange(location: 0, length: CFStringGetLength(string)))) as String
    }

    /// 範囲ごとに、どのフォントにもない字を each 個まで
    private func missingCharacters(each: Int) -> [UInt32] {
        Self.ranges.flatMap { range -> [UInt32] in
            let candidates = stride(from: range.lowerBound, through: range.upperBound, by: max(1, range.count / 97))
            return Array(candidates.lazy.filter { EditorCore.isMissingCharacter($0) }.prefix(each))
        }
    }

    private func open(_ text: String, type: String? = nil) throws {
        window?.close()
        let document = try XCTUnwrap(EditorDocument())
        if let type { XCTAssertTrue(document.changeTypeTemporarily(EditorCore.typeIndex(ofExtension: type))) }
        XCTAssertEqual(document.insert(text, at: EditorPosition(line: 0, column: 0)), .success)
        let window = NSWindow(contentRect: NSRect(x: 200, y: 200, width: 640, height: 420), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        self.window = window
        let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 640, height: 420))
        view = EditorTextView(document: document)
        scrollView.documentView = view
        window.contentView = scrollView
        view.contentDidChange()
    }

    /// 組んだ行：字形のまとまりごとの、フォント（名前・大きさ・変形）、字形、間隔、位置、文字の番号
    private func describe(_ line: CTLine) -> [String] {
        ((CTLineGetGlyphRuns(line) as? [CTRun]) ?? []).map { run in
            let font = (CTRunGetAttributes(run) as NSDictionary)[kCTFontAttributeName as String] as! CTFont
            let n = CTRunGetGlyphCount(run), all = CFRange(location: 0, length: n)
            var glyphs = [CGGlyph](repeating: 0, count: n)
            var advances = [CGSize](repeating: .zero, count: n)
            var positions = [CGPoint](repeating: .zero, count: n)
            var indices = [CFIndex](repeating: 0, count: n)
            CTRunGetGlyphs(run, all, &glyphs)
            CTRunGetAdvances(run, all, &advances)
            CTRunGetPositions(run, all, &positions)
            CTRunGetStringIndices(run, all, &indices)
            return "\(CTFontCopyPostScriptName(font)) \(CTFontGetSize(font)) \(CTFontGetMatrix(font)) \(glyphs) \(advances) \(positions) \(indices)"
        }
    }

    /// 見えている範囲を描いた点（scale：1 倍・2 倍の画面）
    private func render(scale: CGFloat) -> [UInt8] {
        let rect = view.visibleRect
        let width = Int((rect.width * scale).rounded(.up)), height = Int((rect.height * scale).rounded(.up))
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.scaleBy(x: scale, y: scale)
        context.translateBy(x: 0, y: rect.height)
        context.scaleBy(x: 1, y: -1)
        context.translateBy(x: -rect.minX, y: -rect.minY)
        view.displayIgnoringOpacity(rect, in: NSGraphicsContext(cgContext: context, flipped: true))
        return Array(UnsafeBufferPointer(start: context.data!.assumingMemoryBound(to: UInt8.self), count: width * height * 4))
    }

    /// ビューを描いた点（行ごと。行の後ろの余りは入れない）
    private func picture(of view: NSView) throws -> [[UInt8]] {
        let image = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: image)
        let data = try XCTUnwrap(image.bitmapData)
        return (0..<image.pixelsHigh).map { y in
            Array(UnsafeBufferPointer(start: data + y * image.bytesPerRow, count: image.pixelsWide * image.bitsPerPixel / 8))
        }
    }

    /// LastResort を指した字の数
    private func markedCount(_ text: NSAttributedString) -> Int {
        var count = 0
        text.enumerateAttribute(.font, in: NSRange(location: 0, length: text.length)) { value, range, _ in
            guard let value, CTFontCopyPostScriptName(value as! CTFont) as String == "LastResort" else { return }
            count += (text.string as NSString).substring(with: range).unicodeScalars.count
        }
        return count
    }

    /// 開いている画面が、Core Text に任せたときと同じ：行ごとの組んだ結果と、描いた点。LastResort を指した字の数を返す
    @discardableResult
    private func assertSameAsCoreText(_ what: String, file: StaticString = #filePath, line: UInt = #line) -> Int {
        defer { EditorTextView.missingFontEnabled = true }
        var count = 0
        for r in 0..<document.layoutLineCount {
            EditorTextView.missingFontEnabled = false
            let plain = view.attributedTextForTesting(row: r)
            EditorTextView.missingFontEnabled = true
            let marked = view.attributedTextForTesting(row: r)
            XCTAssertEqual(plain.string, marked.string, file: file, line: line)
            guard !plain.isEqual(to: marked) else { continue }
            count += markedCount(marked)
            XCTAssertEqual(describe(CTLineCreateWithAttributedString(marked)), describe(CTLineCreateWithAttributedString(plain)),
                           "\(what)：\(r) 行目", file: file, line: line)
        }
        for scale in [CGFloat(1), 2] {
            EditorTextView.missingFontEnabled = false
            EditorTextView.clearTypesetCache()
            view.contentDidChange()
            let plain = render(scale: scale)
            EditorTextView.missingFontEnabled = true
            EditorTextView.clearTypesetCache()
            view.contentDidChange()
            XCTAssertTrue(plain == render(scale: scale), "\(what)：描いた点 ×\(scale)", file: file, line: line)
            XCTAssertTrue(plain.contains { $0 != plain[0] }, file: file, line: line)
        }
        return count
    }

    // MARK: - 表

    /// 「どのフォントにもない」と言う字は、Core Text も LastResort にする。逆に、Core Text が LastResort にする字はほとんど見つける（速さのため）
    func testTableAgreesWithCoreText() throws {
        var missing = 0, found = 0
        func check(_ code: UInt32, _ font: NSFont) {
            let name = fallbackName(code, font)
            let said = EditorCore.isMissingCharacter(code)
            if said { XCTAssertEqual(name, "LastResort", "\(font.fontName) U+\(String(code, radix: 16, uppercase: true))") }
            if name == "LastResort" { missing += 1 }
            if name == "LastResort" && said { found += 1 }
        }
        for name in [EditorTextView.defaultFontName, "Menlo-Regular"] {
            let font = try XCTUnwrap(NSFont(name: name, size: 13))
            for range in Self.ranges {
                for code in stride(from: range.lowerBound, through: range.upperBound, by: max(1, range.count / 5)) { check(code, font) }
            }
        }
        XCTAssertGreaterThan(missing, 40)
        XCTAssertGreaterThanOrEqual(found * 10, missing * 9, "\(missing) 字のうち \(found) 字")

        // 割り当てのある字は、128 字ごとに 2 字ずつ全部の文字体系を見る。
        // 楔形文字・ヒエログリフ・ジャワ文字などのフォントは、macOS が代わりのフォントとしてだけ使い、使えるフォントの一覧には出ない
        let menlo = try XCTUnwrap(NSFont(name: "Menlo-Regular", size: 13))
        var scripts = 0
        for block in stride(from: UInt32(0x3400), to: 0x20000, by: 0x80) {
            let assigned = (block..<block + 0x80).filter { code in
                UnicodeScalar(code).map { ![.unassigned, .privateUse].contains($0.properties.generalCategory) } ?? false
            }
            guard let first = assigned.first else { continue }
            check(first, menlo)
            check(assigned[assigned.count / 2], menlo)
            scripts += 1
        }
        XCTAssertGreaterThan(scripts, 300)
        for code: UInt32 in [0xA504, 0xA984, 0xAA01, 0x10000, 0x12000, 0x13000, 0x1E900] where fallbackName(code, menlo) != "LastResort" {
            XCTAssertFalse(EditorCore.isMissingCharacter(code), String(code, radix: 16))
        }
        // ふつうの字・見えない字・結合する字・異体字セレクタは、いつも false
        for code: UInt32 in [0x20, 0x41, 0x3042, 0x4E00, 0x6F22, 0xAC00, 0x1F600, 0x20B9F, 0x200B, 0x300, 0xFE0F, 0xFEFF, 0xFFFE, 0xFFFF, 0xE0001, 0xE0100, 0xE0FFF] {
            XCTAssertFalse(EditorCore.isMissingCharacter(code), String(code, radix: 16))
        }
    }

    // MARK: - 本文

    /// 珍しい字だけの行、ふつうの字と混ざった行、色分け（太字）、別のフォントと大きさ
    func testTextIsTypesetExactlyAsCoreTextDoes() throws {
        let codes = missingCharacters(each: 3)
        XCTAssertGreaterThan(codes.count, 25, "そういう字が見つからない")
        let characters = codes.map(Self.string)
        var lines = [characters.prefix(20).joined(), characters.suffix(20).joined()]
        for (i, c) in characters.enumerated() {
            lines.append(["// 珍しい漢字\(c)と\(c)仮名", "\"ab\(c)c\" 한\(c)글", "\t\(c)\(characters[(i + 7) % characters.count])x\u{3000}😀\(c)",
                          "─\(c)│𠮷\(c)é"][i % 4])
        }
        try open(lines.joined(separator: "\n") + "\n", type: "cpp")
        XCTAssertGreaterThanOrEqual(assertSameAsCoreText("ふつう"), codes.count)
        // 色分け・フォント：同じ種類の行を 1 組ずつ（Core Text に任せるほうは 1 字 5〜20 ms かかる）
        try open((lines.prefix(1) + lines.dropFirst(2).prefix(10)).joined(separator: "\n") + "\n", type: "cpp")
        overrides.append(TypeColorOverride(document: document, name: "CMT", value: "1,1,008000,ffffff,1"))
        overrides.append(TypeColorOverride(document: document, name: "WQT", value: "1,1,800000,ffffff,0"))
        view.contentDidChange()
        assertSameAsCoreText("太字の注釈・文字列")
        for (name, size) in [("Menlo", CGFloat(11.5)), ("Hiragino Sans", 12), ("Courier New", 27.25)] {
            guard let font = NSFont(name: name, size: size) else { continue }
            EditorTextView.setFont(font)
            assertSameAsCoreText("\(name) \(size)")
        }
    }

    /// そういう字のすぐ後ろの、結合する文字・見えない文字。Core Text に任せると（macOS 27.3）、元のフォントの字形の番号のまま別のフォントで描いて、
    /// 関係のない字になることがある（´ が「ā」、見えない ZWJ が国旗）。先に LastResort を指した組み方では、いつもそのフォントの、その文字の字形
    func testCombiningCharactersAfterMissingCharacters() throws {
        let codes = missingCharacters(each: 1)
        try open(codes.map { code -> String in
            let c = Self.string(code)
            return "\(c)\u{301}\(c)\u{E0100}漢\(c)\u{200D}\(c)\u{3099}"
        }.joined(separator: "\n") + "\n", type: "cpp")
        for name in ["", "Menlo", "Hiragino Sans", "Courier New"] {
            if !name.isEmpty { EditorTextView.setFont(try XCTUnwrap(NSFont(name: name, size: 14))) }
            for r in 0..<codes.count {
                let text = view.attributedTextForTesting(row: r)
                XCTAssertEqual(markedCount(text), 4)
                let string = text.string as NSString
                var marks = 0
                for run in (CTLineGetGlyphRuns(CTLineCreateWithAttributedString(text)) as? [CTRun]) ?? [] {
                    let font = (CTRunGetAttributes(run) as NSDictionary)[kCTFontAttributeName as String] as! CTFont
                    let all = CFRange(location: 0, length: CTRunGetGlyphCount(run))
                    var glyphs = [CGGlyph](repeating: 0, count: all.length)
                    var indices = [CFIndex](repeating: 0, count: all.length)
                    CTRunGetGlyphs(run, all, &glyphs)
                    CTRunGetStringIndices(run, all, &indices)
                    for (glyph, index) in zip(glyphs, indices) {
                        var c = string.character(at: index), glyph = glyph, own = CGGlyph(0)
                        let what = "\(name) U+\(String(codes[r], radix: 16)) の後ろの U+\(String(c, radix: 16))：\(CTFontCopyPostScriptName(font)) の \(glyph)"
                        switch c {
                        case 0x301, 0x3099, 0x6F22:
                            XCTAssertTrue(CTFontGetGlyphsForCharacters(font, &c, &own, 1), what)
                            XCTAssertEqual(glyph, own, what)
                            marks += 1
                        case 0x200D:	// 何も描かない字形（ふつうは空白の字形になる。まったくないフォントもある）
                            XCTAssertTrue(CTFontGetBoundingRectsForGlyphs(font, .default, &glyph, nil, 1).isEmpty, what)
                        default: break
                        }
                    }
                }
                XCTAssertEqual(marks, 3, name)
            }
        }
    }

    /// 画面いっぱいのそういう字も、すぐ組み終わる（前は 1 字 5〜20 ms：ここでは 4 秒以上）
    func testScreenOfMissingCharactersIsFast() throws {
        let codes = (0..<800).map { UInt32(0x50000 + $0 * 41) }
        try open(stride(from: 0, to: codes.count, by: 40).map { codes[$0 ..< $0 + 40].map(Self.string).joined() }.joined(separator: "\n") + "\n")
        EditorTextView.clearTypesetCache()
        let start = Date()
        var count = 0
        for r in 0..<document.layoutLineCount {
            let text = view.attributedTextForTesting(row: r)
            _ = EditorTextView.typesetLine(text)
            count += markedCount(text)
        }
        XCTAssertLessThan(Date().timeIntervalSince(start), 1.5)
        XCTAssertEqual(count, codes.count)
    }

    // MARK: - アウトライン・印刷

    /// アウトラインの一覧の項目：文字の色（ふつう・選んだ・ドッキングの色）と、はみ出した所の切り方も同じ
    func testOutlineCells() throws {
        let rare = missingCharacters(each: 1).prefix(6).map(Self.string).joined(separator: "あ")
        let text = "関数 \(rare)::名前(\(rare)) とても長い名前の項目 the quick brown fox"
        XCTAssertNotNil(EditorTextView.markingMissingCharacters(text, font: PropPage.font))
        XCTAssertNil(EditorTextView.markingMissingCharacters("ふつうの文字 漢字 abc", font: PropPage.font))
        for color in [nil, NSColor(srgbRed: 0.8, green: 0.1, blue: 0.1, alpha: 1)] {
            for style in [NSView.BackgroundStyle.normal, .emphasized] {
                for width in [CGFloat(700), 90] {
                    let pictures = try [false, true].map { enabled -> [[UInt8]] in
                        EditorTextView.missingFontEnabled = enabled
                        defer { EditorTextView.missingFontEnabled = true }
                        let cell = OutlineCell(text: text, color: color)
                        cell.frame = NSRect(x: 0, y: 0, width: width, height: 20)
                        cell.appearance = NSAppearance(named: .aqua)
                        cell.backgroundStyle = style
                        cell.layoutSubtreeIfNeeded()
                        XCTAssertEqual(cell.textField?.stringValue, text)
                        return try picture(of: cell)
                    }
                    let what = "\(color == nil ? "ふつう" : "ドッキング")・\(style == .normal ? "選んでいない" : "選んだ")・幅 \(width)"
                    XCTAssertTrue(pictures[0].contains { $0 != pictures[0][0] }, "\(what)：何も描いていない")
                    XCTAssertTrue(pictures[0] == pictures[1], what)
                }
            }
        }
        // 列の幅
        func width() -> CGFloat {
            var widest = WidestText()
            widest.add(text)
            widest.add("短い")
            return widest.width
        }
        EditorTextView.missingFontEnabled = false
        let plain = width()
        EditorTextView.missingFontEnabled = true
        XCTAssertEqual(width(), plain)
    }

    /// 印刷プレビュー：そういう字のフォントは、Core Text が選ぶもの（LastResort）と同じ字形
    func testLastResortGlyphsForPrinting() throws {
        let font = try XCTUnwrap(NSFont(name: "Menlo-Regular", size: 12)) as CTFont
        let lastResort = try XCTUnwrap(EditorTextView.lastResortFont(size: 12)) as CTFont
        for code in missingCharacters(each: 2) {
            let units = Array(Self.string(code).utf16)
            let fallback = CTFontCreateForString(font, Self.string(code) as CFString, CFRange(location: 0, length: units.count))
            var a = [CGGlyph](repeating: 0, count: 2), b = a
            XCTAssertTrue(CTFontGetGlyphsForCharacters(fallback, units, &a, units.count))
            XCTAssertTrue(CTFontGetGlyphsForCharacters(lastResort, units, &b, units.count))
            XCTAssertNotEqual(b[0], 0)
            XCTAssertEqual(a, b, String(code, radix: 16))
            XCTAssertEqual(CTFontGetSize(fallback), CTFontGetSize(lastResort))
        }
    }

    // MARK: - フォントを入れた・外した

    /// その字のあるフォントを入れたら、そのフォントで描く。外したらまた枠
    func testInstallingAFontWithTheCharacter() throws {
        let code: UInt32 = 0x4ABCD
        XCTAssertTrue(EditorCore.isMissingCharacter(code))
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("SakuraTestFont3-\(UUID().uuidString).ttf")
        try TinyFont.data(name: "SakuraTestFont3", characters: [code], advance: 270).write(to: url)
        defer {
            CTFontManagerUnregisterFontsForURL(url as CFURL, .process, nil)
            try? FileManager.default.removeItem(at: url)
        }
        try open("a\(Self.string(code))b\n")
        XCTAssertEqual(assertSameAsCoreText("入れる前"), 1)
        XCTAssertTrue(CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil))
        // 知らせが来て、別のスレッドで表を作り直すまで（その間は Core Text に任せる）
        XCTAssertTrue(spin(20) { !EditorCore.isMissingCharacter(code) && EditorCore.isMissingCharacter(0x40000) })
        EditorTextView.clearTypesetCache()
        XCTAssertEqual(assertSameAsCoreText("入れたあと"), 0)
        XCTAssertTrue(CTFontManagerUnregisterFontsForURL(url as CFURL, .process, nil))
        XCTAssertTrue(spin(20) { EditorCore.isMissingCharacter(code) })
        EditorTextView.clearTypesetCache()
        XCTAssertEqual(assertSameAsCoreText("外したあと"), 1)
    }
}
