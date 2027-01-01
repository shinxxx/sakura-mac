// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import CoreText
import EditorBridge
import XCTest

/// どのフォントにもない字（珍しい漢字・割り当てのない番号の字など。1.0.2，卡死测试）。
///
/// Core Text はそういう字を LastResort の枠で描くが、組むたびに 1 字ごとに全部のフォントを調べる（5〜20 ms）：
/// 珍しい漢字が何千字もある文書では、スクロールするたびに何秒も、アウトラインの一覧を出すだけで何十秒も止まった。
/// 今は、一度 LastResort になった字は覚えておき、種類が増えたら全部のフォントの字の表を作って、先に LastResort を指して組む。
/// - 「どのフォントにもない」と言う字は、本当に Core Text も LastResort にする
/// - 種類が少なければ表は作らない。表を作っている間も待たない
/// - 組んだ結果（フォント・字形・間隔）と描いた点は、Core Text に任せたときと同じ：本文、太字、別のフォントと大きさ、アウトライン、印刷
/// - 画面いっぱいのそういう字も、すぐ組み終わる
///
/// 字の幅は CharacterWidthTests
final class MissingCharacterTests: XCTestCase {
    private var window: NSWindow?
    private var view: EditorTextView!
    private var document: EditorDocument { view.document }
    private var overrides: [TypeColorOverride] = []

    /// 珍しい字の範囲：BMP の漢字（拡張 A・追加分）・ハングル、拡張 B〜J、割り当てのない面、第 15・16 面の私用領域
    private static let ranges: [ClosedRange<UInt32>] = [
        0x3400...0x4DBF, 0x9FA6...0x9FFF, 0xA000...0xABFF, 0xD7A4...0xD7FF,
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

    private var menlo: NSFont { get throws { try XCTUnwrap(NSFont(name: "Menlo-Regular", size: 13)) } }

    /// そういう字をいくつも組んで、全部のフォントの字の表（別のスレッドで作る）ができるまで待つ
    private func prepareTable() throws {
        // 前のテストがフォントを入れた・外したら作り直すので、聞いてから
        if EditorCore.isMissingCharacter(0x40000), EditorCore.hasMissingCharacterTable { return }
        let text = (0..<20).map { Self.string(0x40000 + $0 * 37) }.joined()
        _ = EditorTextView.markingMissingCharacters(text, font: try menlo)
        XCTAssertTrue(EditorCore.hasFoundMissingCharacters)
        XCTAssertTrue(spin(20) { EditorCore.isMissingCharacter(0x40000) && EditorCore.hasMissingCharacterTable }, "表ができない")
    }

    /// まだ何も見つけていないところから始める。表は作り始めても、テストの終わりまでできない
    private func startWithoutTable() {
        _ = spin(0.1) { false }	// 前のテストのフォントの知らせ
        XCTAssertTrue(spin(20) { !EditorCore.isBuildingMissingCharacterTableForTesting })
        EditorCore.holdsMissingCharacterTableForTesting = true
        EditorCore.resetMissingCharactersForTesting()
        addTeardownBlock {
            EditorCore.resetMissingCharactersForTesting()
            EditorCore.holdsMissingCharacterTableForTesting = false
        }
        EditorTextView.clearTypesetCache()
        XCTAssertFalse(EditorCore.hasFoundMissingCharacters)
        XCTAssertFalse(EditorCore.hasMissingCharacterTable)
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

    /// markingMissingCharacters が印を付けた字の数（フォントはそのままで、代わりのフォントの一覧だけが違う）
    private func markedFallbackCount(_ text: NSAttributedString) -> Int {
        var count = 0
        text.enumerateAttribute(.font, in: NSRange(location: 0, length: text.length)) { value, range, _ in
            guard let value, let list = CTFontCopyAttribute(value as! CTFont, kCTFontCascadeListAttribute) as? [CTFontDescriptor], list.count == 1 else { return }
            count += range.length > 0 ? (text.string as NSString).substring(with: range).unicodeScalars.count : 0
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

    /// 表は、文字と字形の対応表が同じフォントを 1 回しか調べない。全部のフォントを 1 つずつ調べたのと同じ字になっている
    func testTableHasTheCharactersOfEveryFont() throws {
        var urls = CTFontManagerCopyAvailableFontURLs() as? [URL] ?? []
        let listed = Set(urls.map(\.standardizedFileURL.path))
        let system = try XCTUnwrap(FileManager.default.enumerator(at: URL(fileURLWithPath: "/System/Library/Fonts"), includingPropertiesForKeys: nil))
        for case let url as URL in system where ["ttf", "ttc", "otf", "otc"].contains(url.pathExtension.lowercased()) && !listed.contains(url.standardizedFileURL.path) { urls.append(url) }
        let all = NSMutableCharacterSet(), lock = NSLock()
        DispatchQueue.concurrentPerform(iterations: urls.count) { i in
            autoreleasepool {
                for descriptor in CTFontManagerCreateFontDescriptorsFromURL(urls[i] as CFURL) as? [CTFontDescriptor] ?? [] {
                    let name = CTFontDescriptorCopyAttribute(descriptor, kCTFontNameAttribute) as? String ?? ""
                    guard !name.hasSuffix("LastResort"), let characters = CTFontDescriptorCopyAttribute(descriptor, kCTFontCharacterSetAttribute) as? NSCharacterSet else { continue }
                    lock.withLock { all.formUnion(with: characters as CharacterSet) }
                }
            }
        }
        let others = NSMutableCharacterSet.nonBase()	// いつも「どれかのフォントにある」と答える字
        others.formUnion(with: .controlCharacters)
        var missing = 0, wrong: [String] = []
        for code in (Self.ranges + [0xE000...0xF8FF]).joined() where !others.longCharacterIsMember(code) {
            let said = EditorCore.isMissingCharacter(code)
            if said { missing += 1 }
            if said == all.longCharacterIsMember(code) { wrong.append(String(code, radix: 16)) }
        }
        XCTAssertEqual(wrong.prefix(20), [], "\(wrong.count) 字")
        XCTAssertGreaterThan(missing, 100_000)
    }

    // MARK: - 表ができるまで

    /// 種類が少なければ、同じ字が何千個あっても表は作らない。測ったときに LastResort になった字を覚えて、画面・アウトラインではもう探させない。
    /// 前は繰り返しも数えて表を作り始め、できるまで主スレッドが待った（起動して最初の 1 回、約 1 秒）
    func testFewKindsAreRememberedWithoutATable() throws {
        startWithoutTable()
        let codes: [UInt32] = [0x46001, 0x46111, 0x46222]
        let line = codes.map { Self.string($0) + "漢" }.joined()
        try open(Array(repeating: String(repeating: line, count: 8), count: 30).joined(separator: "\n") + "\n")
        XCTAssertTrue(EditorCore.hasFoundMissingCharacters)
        for code in codes { XCTAssertTrue(EditorCore.isMissingCharacter(code), String(code, radix: 16)) }
        for code: UInt32 in [0x46002, 0x6F22, 0x1F600, 0x20B9F] { XCTAssertFalse(EditorCore.isMissingCharacter(code), String(code, radix: 16)) }
        let start = Date()
        let text = view.attributedTextForTesting(row: 0)
        _ = EditorTextView.typesetLine(text)
        XCTAssertLessThan(Date().timeIntervalSince(start), 0.1)	// Core Text に任せると 24 字で 0.1〜0.5 秒
        XCTAssertEqual(markedCount(text), 24)
        assertSameAsCoreText("3 種類")
        XCTAssertNotNil(EditorTextView.markingMissingCharacters(line, font: PropPage.font))
        XCTAssertFalse(EditorCore.isBuildingMissingCharacterTableForTesting)
        XCTAssertFalse(EditorCore.hasMissingCharacterTable)
        _ = EditorTextView.markingMissingCharacters(Self.string(0x46333), font: PropPage.font)
        XCTAssertTrue(EditorCore.isBuildingMissingCharacterTableForTesting, "4 種類目から")
    }

    /// 種類が多くて表を作り始めても、できるまで待たない（このテストでは表はずっとできない）。できていなくても、組んだ結果は同じ
    func testManyKindsDoNotWaitForTheTable() throws {
        startWithoutTable()
        let codes = (0..<60).map { UInt32(0x47000 + $0 * 41) }
        try open(stride(from: 0, to: 60, by: 12).map { codes[$0 ..< $0 + 12].map(Self.string).joined() + "漢字" }.joined(separator: "\n") + "\n")
        XCTAssertTrue(EditorCore.isBuildingMissingCharacterTableForTesting)
        XCTAssertFalse(EditorCore.hasMissingCharacterTable)
        XCTAssertEqual(codes.filter { !EditorCore.isMissingCharacter($0) }, [])
        XCTAssertEqual(assertSameAsCoreText("表を作っている間"), 60)
        // アウトラインだけに出てきた字も、組んでみて覚える
        let other = Self.string(0x48123)
        XCTAssertFalse(EditorCore.isMissingCharacter(0x48123))
        XCTAssertEqual(EditorTextView.markingMissingCharacters("関数\(other)", font: PropPage.font).map(markedFallbackCount), 1)
        XCTAssertTrue(EditorCore.isMissingCharacter(0x48123))
        // 続きを作らせる：全部、表で分かる
        EditorCore.holdsMissingCharacterTableForTesting = false
        XCTAssertTrue(spin(20) { EditorCore.hasMissingCharacterTable })
        XCTAssertEqual((codes + [0x48123, 0x48124]).filter { !EditorCore.isMissingCharacter($0) }, [])
        XCTAssertEqual(assertSameAsCoreText("表ができたあと"), 60)
    }

    /// BMP の私用領域の字（違う文字コードで開いたファイルに多い）は、Core Text がすぐ LastResort に決めるので任せておく：何百種類あっても、覚えず、表も作らない。
    /// ほかの字のために表ができたら、表で答える（バイナリファイルを開くと何千種類もあって、任せると 1 秒かかった）
    func testPrivateUseCharactersAreLeftToCoreText() throws {
        startWithoutTable()
        let codes = (0..<640).map { UInt32(0xE000 + $0 * 10) }	// U+E000〜F8F6
        let start = Date()
        try open(stride(from: 0, to: codes.count, by: 40).map { codes[$0 ..< $0 + 40].map(Self.string).joined() }.joined(separator: "\n") + "\n")
        for r in 0..<document.layoutLineCount {
            let text = view.attributedTextForTesting(row: r)
            let line = EditorTextView.typesetLine(text)
            if r == 0 { XCTAssertTrue(describe(line).contains { $0.hasPrefix("LastResort") }) }
        }
        XCTAssertLessThan(Date().timeIntervalSince(start), 3)	// ほかの字は 1 種類 11 ms かかる（640 種類で 7 秒）
        XCTAssertFalse(EditorCore.hasFoundMissingCharacters)
        XCTAssertNil(EditorTextView.markingMissingCharacters(codes.map(Self.string).joined(), font: try menlo))
        // 本当にどこにもない字が見つかったあとも同じ
        _ = EditorTextView.markingMissingCharacters(Self.string(0x4ABD3), font: try menlo)
        XCTAssertTrue(EditorCore.isMissingCharacter(0x4ABD3))
        XCTAssertEqual(codes.filter(EditorCore.isMissingCharacter), [])
        EditorCore.resetMissingCharactersForTesting()
        EditorCore.holdsMissingCharacterTableForTesting = false
        try prepareTable()
        XCTAssertFalse(EditorCore.isMissingCharacter(0xF8FF), "Apple のマークはある")
        XCTAssertTrue(EditorCore.isMissingCharacter(0xF1234))	// 補助平面の私用領域は、ほかの字と同じだけかかる
        // どれかのフォントにある字のほうが多い（それも Core Text は LastResort にする）
        let missing = codes.filter(EditorCore.isMissingCharacter).prefix(40)
        XCTAssertGreaterThan(missing.count, 5)
        // 間に漢字を入れる：続いていると、字形も位置も同じだが、LastResort を指した所でまとまりが分かれる
        try open((missing + codes.suffix(40)).map { Self.string($0) + "漢" }.joined() + "\n")
        XCTAssertGreaterThanOrEqual(assertSameAsCoreText("私用領域、表ができたあと"), missing.count)
    }

    /// 新しく見つけた字を 1 字ずつ確かめるのは速い：言語も付けて組むと、Core Text は 1 行ごとに代わりのフォントの一覧を作り直す（2.5 ms）
    func testCheckingEachNewCharacterIsFast() throws {
        startWithoutTable()
        let characters = (0..<60).map { Self.string(UInt32(0x4B000 + $0 * 13)) }
        let attributes = EditorTextView.textAttributes(try menlo, language: "ja")
        let text = NSAttributedString(string: characters.joined(), attributes: attributes)
        let line = CTLineCreateWithAttributedString(text)
        XCTAssertTrue(EditorCore.learnMissingCharacters(in: line, text: text))	// 初めての字は、フォントを全部探す（1 種類 11 ms）
        for c in characters { XCTAssertTrue(EditorCore.isMissingCharacter(c.unicodeScalars.first!.value)) }
        var learning = TimeInterval.infinity, withLanguage = TimeInterval.infinity
        for _ in 0..<3 {
            EditorCore.resetMissingCharactersForTesting()
            var start = Date()
            XCTAssertTrue(EditorCore.learnMissingCharacters(in: line, text: text))
            learning = min(learning, Date().timeIntervalSince(start))
            start = Date()
            for c in characters { _ = CTLineCreateWithAttributedString(NSAttributedString(string: c, attributes: attributes)) }
            withLanguage = min(withLanguage, Date().timeIntervalSince(start))
        }
        XCTAssertLessThan(learning, withLanguage / 3)
    }

    /// 初めて出てきたときも、次に描くときと同じ絵になる：後ろに結合文字が付いていると、Core Text に任せたときと違う（testCombiningCharactersAfterMissingCharacters）
    func testTheFirstTimeLooksTheSameAsLater() throws {
        startWithoutTable()
        let code: UInt32 = 0x4ABD1, c = Self.string(code)
        let plain = NSAttributedString(string: "\(c)\u{301}漢\(c)\u{3099}", attributes: [.font: try menlo])
        XCTAssertFalse(EditorCore.isMissingCharacter(code))
        let first = describe(EditorTextView.typesetLine(plain))
        XCTAssertTrue(EditorCore.isMissingCharacter(code))
        let pointed = NSMutableAttributedString(attributedString: plain)
        for i in [0, 4] { pointed.addAttribute(.font, value: try XCTUnwrap(EditorTextView.lastResortFont(size: 13)), range: NSRange(location: i, length: 2)) }
        XCTAssertEqual(first, describe(CTLineCreateWithAttributedString(pointed)))
        XCTAssertEqual(describe(EditorTextView.typesetLine(plain)), first)
    }

    /// 表で分からない字（U+3400 より前、見えない字など）は数えない：要らない表を作らない
    func testOtherCharactersDoNotCount() throws {
        startWithoutTable()
        let text = NSAttributedString(string: (0x2E5E...0x2E7F).map { Self.string($0) }.joined() + "\u{E0FFF}\u{378}", attributes: [.font: try menlo])
        let line = CTLineCreateWithAttributedString(text)
        XCTAssertTrue(describe(line).contains { $0.hasPrefix("LastResort") })
        XCTAssertFalse(EditorCore.learnMissingCharacters(in: line, text: text))
        XCTAssertFalse(EditorCore.hasFoundMissingCharacters)
        // 対にならない代用对は、覚えなくてもいつも LastResort を指す
        let lone = NSString(characters: [0x6F22, 0xDC80, 0x5B57], length: 3) as String
        XCTAssertEqual(EditorTextView.markingMissingCharacters(lone, font: try menlo).map(markedFallbackCount), 1)
        XCTAssertFalse(EditorCore.hasFoundMissingCharacters)
    }

    /// つながったまとまりが、フォントにある字もまとめて LastResort になっても、本当にない字だけを覚える。
    /// macOS 27 の Core Text でそうなる字は見つからなかったので、LastResort で組んだ行を渡して確かめる
    func testOnlyMissingCharactersOfARunAreRemembered() throws {
        startWithoutTable()
        let text = "漢\(Self.string(0x2FA20))字", lastResort = try XCTUnwrap(EditorTextView.lastResortFont(size: 13))
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: lastResort]))
        XCTAssertTrue(EditorCore.learnMissingCharacters(in: line, text: NSAttributedString(string: text, attributes: [.font: try menlo])))
        XCTAssertEqual([0x6F22, 0x2FA20, 0x5B57].map(EditorCore.isMissingCharacter), [false, true, false])
    }

    /// 覚えた字でも、使うフォント自身にあれば、そのフォントで組む（登録していないフォントなので、ほかのフォントで組むときは見つからない）
    func testTheFontInUseComesFirst() throws {
        startWithoutTable()
        let code: UInt32 = 0x4ABCE
        let data = try TinyFont.data(name: "SakuraTestFont4", characters: [0x61, code], advance: 270)
        let descriptor = try XCTUnwrap(CTFontManagerCreateFontDescriptorFromData(data as CFData))
        let own = CTFontCreateWithFontDescriptor(descriptor, 13, nil) as NSFont
        XCTAssertNotNil(EditorTextView.markingMissingCharacters("a\(Self.string(code))", font: try menlo))
        XCTAssertTrue(EditorCore.isMissingCharacter(code))
        XCTAssertNil(EditorTextView.markingMissingCharacters("a\(Self.string(code))", font: own))
        // 本文も。入れたばかりのフォントに替えたときは、フォントを入れた知らせがまだ来ていない
        try open("a\(Self.string(code))\n")
        XCTAssertEqual(markedCount(view.attributedTextForTesting(row: 0)), 1)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("SakuraTestFont4-\(UUID().uuidString).ttf")
        try data.write(to: url)
        defer {
            CTFontManagerUnregisterFontsForURL(url as CFURL, .process, nil)
            try? FileManager.default.removeItem(at: url)
        }
        XCTAssertTrue(CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil))
        EditorTextView.setFont(try XCTUnwrap(NSFont(name: "SakuraTestFont4", size: 13)))
        XCTAssertTrue(EditorCore.isMissingCharacter(code))
        XCTAssertEqual(markedCount(view.attributedTextForTesting(row: 0)), 0)
    }

    /// 覚えた字のあるフォントを入れたら、覚えたことを捨てる。Core Text は、一度探して見つからなかった字は、フォントを入れたあとも（この App だけのフォントなら
    /// ずっと）見つけない：それをまた覚えて、入れたフォントを使わなくなることがないように、種類が少なくても表を作って確かめる
    func testInstallingAFontBeforeThereIsATable() throws {
        startWithoutTable()
        let code: UInt32 = 0x4ABCF
        try open("a\(Self.string(code))b\n")
        XCTAssertTrue(EditorCore.isMissingCharacter(code))
        XCTAssertEqual(assertSameAsCoreText("入れる前"), 1)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("SakuraTestFont5-\(UUID().uuidString).ttf")
        try TinyFont.data(name: "SakuraTestFont5", characters: [code], advance: 270).write(to: url)
        defer {
            CTFontManagerUnregisterFontsForURL(url as CFURL, .process, nil)
            try? FileManager.default.removeItem(at: url)
        }
        XCTAssertTrue(CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil))
        XCTAssertTrue(spin(20) { !EditorCore.isMissingCharacter(code) })
        XCTAssertFalse(EditorCore.hasMissingCharacterTable)
        assertSameAsCoreText("入れたあと")	// Core Text が見つけなければ、また覚える
        EditorCore.holdsMissingCharacterTableForTesting = false
        XCTAssertTrue(spin(20) { EditorCore.hasMissingCharacterTable })
        XCTAssertFalse(EditorCore.isMissingCharacter(code))
        XCTAssertEqual(assertSameAsCoreText("表ができたあと"), 0)
        XCTAssertTrue(CTFontManagerUnregisterFontsForURL(url as CFURL, .process, nil))
        XCTAssertTrue(spin(20) { EditorCore.isMissingCharacter(code) })
        XCTAssertEqual(assertSameAsCoreText("外したあと"), 1)
    }

    /// まだ何も見つけていないうちに入れたフォントも同じ：Core Text がもう探していて（ほかの App の部品など）見つけない字を、1 種類でも表で確かめる
    func testInstallingAFontBeforeAnyCharacterIsFound() throws {
        startWithoutTable()
        let code: UInt32 = 0x4ABD7
        XCTAssertEqual(fallbackName(code, try menlo), "LastResort")
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("SakuraTestFont6-\(UUID().uuidString).ttf")
        try TinyFont.data(name: "SakuraTestFont6", characters: [code], advance: 270).write(to: url)
        defer {
            CTFontManagerUnregisterFontsForURL(url as CFURL, .process, nil)
            try? FileManager.default.removeItem(at: url)
        }
        XCTAssertTrue(CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil))
        _ = spin(0.3) { false }	// 知らせは後から来る
        XCTAssertFalse(EditorCore.hasFoundMissingCharacters)
        try open("a\(Self.string(code))b\n")
        assertSameAsCoreText("入れたあと")
        // Core Text がすぐ見つけたのなら、表も要らない
        guard EditorCore.hasFoundMissingCharacters else { return XCTAssertNotEqual(fallbackName(code, try menlo), "LastResort") }
        XCTAssertTrue(EditorCore.isBuildingMissingCharacterTableForTesting, "1 種類でも表を作る")
        EditorCore.holdsMissingCharacterTableForTesting = false
        XCTAssertTrue(spin(20) { EditorCore.hasMissingCharacterTable })
        XCTAssertFalse(EditorCore.isMissingCharacter(code))
        XCTAssertEqual(assertSameAsCoreText("表ができたあと"), 0)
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

    /// 画面にまだ出ていない字も、幅を測るときに覚える：印刷・印刷プレビューでも、フォントを探し直さない
    func testCharactersAreLearnedBeforeTheyAreShown() throws {
        startWithoutTable()
        let codes = (0..<12).map { UInt32(0x4C000 + $0 * 17) }
        let document = try XCTUnwrap(EditorDocument())
        XCTAssertEqual(document.insert(codes.map(Self.string).joined() + "\n", at: EditorPosition(line: 0, column: 0)), .success)
        XCTAssertGreaterThan(document.layoutLineCount, 0)
        XCTAssertEqual(codes.filter { !EditorCore.isMissingCharacter($0) }, [])
        XCTAssertTrue(EditorCore.isBuildingMissingCharacterTableForTesting)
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
