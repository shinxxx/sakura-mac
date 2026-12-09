// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge
import XCTest

/// 默认字体 更紗黒体 Mono SC（2026-12-01）：英文正好是汉字的一半宽，汉字之间没有空隙，也不用放大；
/// 连字关掉；汉字按行用日本・大陆・台湾的写法
final class DefaultFontTests: XCTestCase {
    private var window: NSWindow?

    override func setUp() {
        super.setUp()
        _ = TestCore.home
        _ = NSApplication.shared
    }

    override func tearDown() {
        window?.close()
        window = nil
        EditorTextView.resetFont()
        super.tearDown()
    }

    /// 默认字体（App に同梱。测试不启动 App，所以登记到这个进程）
    private func ensureDefaultFont() throws -> NSFont {
        BundledFonts.register()
        return try XCTUnwrap(NSFont(name: EditorTextView.defaultFontName, size: CGFloat(EditorTextView.defaultFontSize)), "更紗黒体 不能用")
    }

    /// 字符串用这些属性排出来的字形
    private func glyphs(_ string: String, _ attributes: [NSAttributedString.Key: Any]) -> [CGGlyph] {
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: string, attributes: attributes))
        var result: [CGGlyph] = []
        for run in CTLineGetGlyphRuns(line) as? [CTRun] ?? [] {
            var g = [CGGlyph](repeating: 0, count: CTRunGetGlyphCount(run))
            CTRunGetGlyphs(run, CFRange(location: 0, length: 0), &g)
            result += g
        }
        return result
    }

    func testDefaultFontNames() {
        XCTAssertEqual(EditorTextView.defaultFontName, "Sarasa-Mono-SC-Regular")
        XCTAssertEqual(EditorTextView.fallbackFontNames, ["Osaka-Mono", "Menlo"])
        // 能用的默认字体是候补里第一个有的
        let first = ([EditorTextView.defaultFontName] + EditorTextView.fallbackFontNames).first { EditorTextView.isFontInstalled($0) }
        XCTAssertEqual(EditorTextView.availableDefaultFontName, first)
        XCTAssertTrue(EditorTextView.isFontInstalled("Menlo-Regular"))
        XCTAssertFalse(EditorTextView.isFontInstalled("NoSuchFont-Regular"))
    }

    /// 字体的宽度：英文等半角字正好是汉字・假名的一半，所有半角字一样宽；全角的字是 2 格
    func testDefaultFontHalfWidthIsHalfOfKanji() throws {
        let font = try ensureDefaultFont()
        func advance(_ s: String) -> CGFloat {
            NSAttributedString(string: s, attributes: [.font: font]).size().width
        }
        let m = advance("M")
        XCTAssertEqual(m, 7, accuracy: 0.01, "14 点的半角是 7 点")
        for half in ["i", "0", "=", "~", "é", "α", "Ж", "─", "│", "ｱ", "\u{201C}"] {
            XCTAssertEqual(advance(half), m, accuracy: 0.01, half)
        }
        for full in ["国", "骨", "あ", "ア", "Ａ", "、", "。", "（", "　"] {
            XCTAssertEqual(advance(full), 2 * m, accuracy: 0.05, full)
        }
        XCTAssertEqual(advance("申哲"), 4 * m, accuracy: 0.1)
    }

    /// 没选过字体时用默认字体；选过时用选的字体
    func testDefaultFontUsedWhenAvailable() throws {
        _ = try ensureDefaultFont()
        EditorTextView.resetFont()
        XCTAssertFalse(EditorTextView.hasUserFont)
        XCTAssertEqual(EditorTextView.fontName, EditorTextView.defaultFontName)
        XCTAssertEqual(EditorTextView.currentFont.fontName, EditorTextView.defaultFontName)
        let menlo = try XCTUnwrap(NSFont(name: "Menlo", size: 13))
        EditorTextView.setFont(menlo)
        XCTAssertTrue(EditorTextView.hasUserFont)
        XCTAssertEqual(EditorTextView.fontName, menlo.fontName)
    }

    /// 连字关掉：「==」「!=」「->」「=>」「<=」「www」画成一个一个的字（与单独的字形相同）。
    /// 不关时更纱黑体会换成连字（确认这个测试真的有意义）
    func testLigaturesAreOff() throws {
        let plain = try ensureDefaultFont()
        let font = EditorTextView.withoutLigatures(plain)
        XCTAssertEqual(font.fontName, plain.fontName)
        XCTAssertEqual(font.pointSize, plain.pointSize)
        let attributes = EditorTextView.textAttributes(font, text: "==")
        for pair in ["==", "!=", "->", "=>", "<=", "===", "www", "fi"] {
            let single = pair.map { glyphs(String($0), [.font: plain]).first ?? 0 }
            XCTAssertEqual(glyphs(pair, attributes), single, pair)
        }
        XCTAssertNotEqual(glyphs("==", [.font: plain]), glyphs("=", [.font: plain]) + glyphs("=", [.font: plain]),
                          "更纱黑体本来把 == 换成连字")
        // 粗体也关掉
        let bold = EditorTextView.boldFont(of: font)
        XCTAssertEqual(glyphs("==", EditorTextView.textAttributes(bold, text: "==")),
                       glyphs("=", [.font: bold]) + glyphs("=", [.font: bold]))
        // 编辑视图的字体
        let view = EditorTextView(document: try XCTUnwrap(EditorDocument()), font: plain)
        XCTAssertNotNil(view.font.fontDescriptor.object(forKey: .featureSettings))
        XCTAssertEqual(glyphs("->", EditorTextView.textAttributes(view.font, text: "->")),
                       glyphs("-", [.font: plain]) + glyphs(">", [.font: plain]))
    }

    /// 同一个汉字按地区用不同的字形（日本・大陆・台湾）：更紗黒体の J・SC・TC を使い分ける。有假名的行是日本写法
    func testRegionalGlyphs() throws {
        BundledFonts.register()
        let sc = EditorTextView.withoutLigatures(try ensureDefaultFont())
        let j = EditorTextView.regionalFont(sc, language: "ja")
        let tc = EditorTextView.regionalFont(sc, language: "zh-Hant")
        XCTAssertEqual(j.fontName, "Sarasa-Mono-J-Regular")
        XCTAssertEqual(tc.fontName, "Sarasa-Mono-TC-Regular")
        XCTAssertEqual(EditorTextView.regionalFont(sc, language: "zh-Hans").fontName, "Sarasa-Mono-SC-Regular")
        XCTAssertEqual(EditorTextView.regionalFont(sc, language: "ko").fontName, "Sarasa-Mono-J-Regular")
        XCTAssertNotNil(j.fontDescriptor.object(forKey: .featureSettings), "連字を切った設定もそのまま")
        let bold = EditorTextView.regionalFont(EditorTextView.boldFont(of: sc), language: "ja")
        XCTAssertEqual(bold.fontName, "Sarasa-Mono-J-Bold")
        // 他の字体は変えない
        let menlo = try XCTUnwrap(NSFont(name: "Menlo", size: 14))
        XCTAssertEqual(EditorTextView.regionalFont(menlo, language: "ja").fontName, menlo.fontName)
        // 字形（輪郭）が違う
        func outline(_ s: String, _ f: NSFont) -> CGPath? {
            var c = Array(s.utf16), g = [CGGlyph](repeating: 0, count: c.count)
            guard CTFontGetGlyphsForCharacters(f as CTFont, &c, &g, c.count) else { return nil }
            return CTFontCreatePathForGlyph(f as CTFont, g[0], nil)
        }
        for kanji in ["骨", "直", "令", "海", "刃"] {
            XCTAssertNotEqual(outline(kanji, j), outline(kanji, sc), "\(kanji) 日本と大陆")
        }
        XCTAssertNotEqual(outline("骨", tc), outline("骨", sc), "台湾と大陆")
        // 字的宽度全部相同（排版は SC で測る）
        func advance(_ s: String, _ f: NSFont) -> CGFloat { NSAttributedString(string: s, attributes: [.font: f]).size().width }
        for s in ["a", "骨", "あ", "─", "×", "“"] {
            XCTAssertEqual(advance(s, j), advance(s, sc), accuracy: 0.01, s)
            XCTAssertEqual(advance(s, tc), advance(s, sc), accuracy: 0.01, s)
        }
        // 编辑视图：有假名的部分は J
        let (view, _) = try makeView("骨ほね\n骨\n")
        XCTAssertEqual(view.fontSet(language: EditorTextView.textLanguage("骨ほね")).regular.fontName, "Sarasa-Mono-J-Regular")
    }

    /// 字形的地区：有假名就是日文，否则跟系统的首选语言
    func testTextLanguage() {
        XCTAssertEqual(EditorTextView.textLanguage("ひらがな"), "ja")
        XCTAssertEqual(EditorTextView.textLanguage("カタカナ"), "ja")
        XCTAssertEqual(EditorTextView.textLanguage("ｶﾀｶﾅ"), "ja")
        XCTAssertEqual(EditorTextView.textLanguage("漢字だけ"), "ja")
        XCTAssertEqual(EditorTextView.textLanguage("汉字"), EditorTextView.defaultTextLanguage)
        XCTAssertEqual(EditorTextView.textLanguage("・ー"), EditorTextView.defaultTextLanguage, "中点・长音不算假名")
        XCTAssertEqual(EditorTextView.textLanguage(""), EditorTextView.defaultTextLanguage)
        let cases: [([String], String)] = [
            (["zh-Hans-CN"], "zh-Hans"), (["zh-Hans"], "zh-Hans"), (["zh-CN"], "zh-Hans"), (["zh-Hans-JP", "ja-JP"], "zh-Hans"),
            (["zh-Hant-TW"], "zh-Hant"), (["zh-Hant"], "zh-Hant"), (["zh-HK"], "zh-Hant"), (["zh-TW"], "zh-Hant"),
            (["ja-JP"], "ja"), (["en-US", "zh-Hans"], "ja"), (["ko-KR"], "ko"), ([], "ja"),
        ]
        for (languages, expected) in cases {
            XCTAssertEqual(EditorTextView.textLanguage(preferredLanguages: languages), expected, "\(languages)")
        }
    }

    /// 默认字体的编辑视图（窗口里）
    private func makeView(_ text: String, document given: EditorDocument? = nil, font other: NSFont? = nil) throws -> (EditorTextView, NSFont) {
        var font = try ensureDefaultFont()
        // 字体を先に決めてから文書を作る（文書の半角幅は作った時の字体）
        EditorTextView.resetFont()
        if let other {
            EditorTextView.setFont(other)
            font = other
        }
        let document = try given ?? XCTUnwrap(EditorDocument())
        let view = EditorTextView(document: document, font: font)
        let window = NSWindow(contentRect: NSRect(x: 200, y: 200, width: 600, height: 300),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        self.window = window
        let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 600, height: 300))
        scrollView.documentView = view
        window.contentView = scrollView
        if given == nil {
            XCTAssertEqual(document.insert(text, at: EditorPosition(line: 0, column: 0)), .success)
        }
        view.setCaret(EditorPosition(line: 0, column: 0))
        view.contentDidChange()
        return (view, font)
    }

    /// 原版のＭＳ ゴシックで全角の字（Shift_JIS の 2 字节字符）：更纱黑体里字形是半角也排两格（2026-12-01，shin 决定）。
    /// Windows 上用罫線画的表在 Mac 版里也对齐
    func testShiftJisFullWidthCharactersTakeTwoCells() throws {
        let (view, _) = try makeView("┌─┬─┐\n│漢│a │\n└─┴─┘\n×°±α Ж“引”‘x’Ⅰ℃№♪\né©\u{E0A0}ｱ\n")
        let w = view.charWidth
        XCTAssertEqual(w, 7)
        func cells(_ r: Int) -> [CGFloat] {
            let row = view.row(r)
            return (0..<row.text.length).map { (row.xs[$0 + 1] - row.xs[$0]) / w }
        }
        XCTAssertEqual(cells(0), [2, 2, 2, 2, 2])
        XCTAssertEqual(cells(1), [2, 2, 2, 1, 1, 2])
        XCTAssertEqual(cells(2), [2, 2, 2, 2, 2])
        // 三行的框线竖着对齐
        XCTAssertEqual(view.row(0).xs.last, view.row(1).xs.last)
        XCTAssertEqual(view.row(0).xs.last, view.row(2).xs.last)
        XCTAssertEqual(cells(3), [2, 2, 2, 2, 1, 2, 2, 2, 2, 2, 1, 2, 2, 2, 2, 2])
        // Shift_JIS にない字、私用領域（Powerline 記号）、半角カタカナは半角
        XCTAssertEqual(cells(4), [1, 1, 1, 1])
    }

    /// 每个字排几格与原版的默认字体ＭＳ ゴシック相同：ＭＳ ゴシックにある BMP の字すべて（Windows 上用 GDI 测的结果：
    /// CI の charwidth-windows、CharWidthSamples/expected/msgothic.txt）。
    /// ＭＳ ゴシックにない BMP の字（韩文等）は Windows が代わりのフォントで描いた幅（下の testCellWidthsOfCharactersMissingFromMSGothic）。
    /// 表にない補助平面の emoji は 2 格、私用領域は 1 格
    func testCellWidthsSameAsMSGothic() throws {
        try checkCellWidths("msgothic.txt", minimum: 7000)
        let (view, _) = try makeView(["\u{AC00}", "\u{D55C}", "\u{1F600}", "\u{1F338}", "\u{E0A0}"].joined(separator: "\n") + "\n")
        let w = view.charWidth
        for (i, (scalar, expected)) in [("AC00", 2), ("D55C", 2), ("1F600", 2), ("1F338", 2), ("E0A0", 1)].enumerated() {
            let row = view.row(i)
            XCTAssertEqual(Int((((row.xs.last ?? 0) - (row.xs.first ?? 0)) / w).rounded()), expected, scalar)
        }
    }

    /// 第 76 步：ＭＳ ゴシックにない BMP の字も原版は代わりのフォントで測った幅で桁を決める（例 U+01C5 ǅ は 2 桁）。
    /// Windows で測った CharWidthSamples/expected/msgothic-missing.txt と同じ
    func testCellWidthsOfCharactersMissingFromMSGothic() throws {
        try checkCellWidths("msgothic-missing.txt", minimum: 40000)
    }

    /// 第 101 步：制御文字（U+0001–U+001F（TAB・LF・CR を除く）・U+007F–U+009F）も原版が測った幅の桁（U+0001 は全角近い幅）。
    /// Windows で測った CharWidthSamples/expected/msgothic-control.txt と同じ
    func testCellWidthsOfControlCharacters() throws {
        try checkCellWidths("msgothic-control.txt", minimum: 60)
    }

    private func checkCellWidths(_ name: String, minimum: Int) throws {
        let file = LicenseTests.root.appendingPathComponent("macos/app/Tests/CharWidthSamples/expected/" + name)
        let lines = try String(contentsOf: file, encoding: .utf8).split(separator: "\n").map { $0.split(separator: "\t").map(String.init) }
        XCTAssertGreaterThan(lines.count, minimum)
        let codes = try lines.map { try XCTUnwrap(UInt32($0[0], radix: 16).flatMap(Unicode.Scalar.init), $0[0]) }
        let (view, _) = try makeView(codes.map { String(Character($0)) }.joined(separator: "\n") + "\n")
        let w = view.charWidth
        func cells(_ i: Int) -> Int {
            let row = view.row(i)
            XCTAssertEqual(row.start.line, i)
            return Int((((row.xs.last ?? 0) - (row.xs.first ?? 0)) / w).rounded())
        }
        var differences: [String] = []
        for (i, line) in lines.enumerated() where String(cells(i)) != line[1] {
            differences.append("\(line[0]) \(String(Character(codes[i]))) Mac \(cells(i)) Windows \(line[1])")
        }
        XCTAssertEqual(differences.prefix(50), [], "\(name)：原版と桁が違う字 \(differences.count) 個")
    }

    /// 字体面板（設定 > フォント設定）の「既定のフォントに戻す」：别的字体・大小から更紗黒体 14 点に戻る（2026-12-01）
    func testRestoreDefaultFontButton() throws {
        let menlo = try XCTUnwrap(NSFont(name: "Menlo", size: 18))
        let (view, _) = try makeView("a漢\n", font: menlo)
        XCTAssertEqual(view.font.fontName, menlo.fontName)
        XCTAssertTrue(EditorTextView.hasUserFont)
        view.showFontPanel(nil)
        let panel = try XCTUnwrap(NSFontManager.shared.fontPanel(false))
        defer { panel.orderOut(nil) }
        let accessory = try XCTUnwrap(panel.accessoryView)
        let button = try XCTUnwrap(accessory.subviews.compactMap { $0 as? NSButton }
            .first { $0.accessibilityIdentifier() == "restoreDefaultFont" })
        XCTAssertEqual(button.title, L10n.tr("既定のフォントに戻す", comment: "フォント設定"))
        XCTAssertGreaterThanOrEqual(button.frame.width, button.intrinsicContentSize.width, "文字が切れない")
        XCTAssertTrue(accessory.bounds.contains(button.frame))
        button.performClick(nil)
        XCTAssertFalse(EditorTextView.hasUserFont)
        XCTAssertEqual(EditorTextView.fontName, EditorTextView.defaultFontName)
        XCTAssertEqual(EditorTextView.fontSize, EditorTextView.defaultFontSize)
        XCTAssertEqual(view.font.fontName, EditorTextView.defaultFontName, "開いている窓も戻る")
        XCTAssertEqual(view.font.pointSize, 14)
        XCTAssertEqual(view.charWidth, 7)
        XCTAssertEqual(NSFontManager.shared.selectedFont?.fontName, EditorTextView.defaultFontName, "字体面板の選択も")
    }

    /// 两格的规则只用于同梱的更紗黒体（原版ＭＳ ゴシックの代わり）。用户选的别的字体照实际的宽度（原版换字体时相同）：
    /// 想要半角框线的人换字体就行
    func testOtherFontsUseMeasuredWidths() throws {
        let menlo = try XCTUnwrap(NSFont(name: "Menlo", size: 14))
        let (view, _) = try makeView("─×α“a漢\n", font: menlo)
        XCTAssertEqual(EditorTextView.fontName, menlo.fontName)
        let row = view.row(0)
        let w = view.charWidth
        XCTAssertEqual((0..<row.text.length).map { (row.xs[$0 + 1] - row.xs[$0]) / w }, [1, 1, 1, 1, 1, 2])
    }

    /// 两格的规则看字本身（这个字是不是日文 Windows 字符集里的全角字），与文件的编码无关：
    /// 同じ文字を UTF-8・Shift_JIS・EUC-JP・UTF-16LE で保存して開くと、桁がすべて同じ
    func testCellWidthsDoNotDependOnFileEncoding() throws {
        let text = "┌─┬─┐ × ° α Ж “引” ok\r\n│漢│a │ ±≠∈℃\r\n└─┴─┘ ｱ\r\n"
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("DefaultFontTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let files: [(String, String.Encoding, EditorEncoding)] = [
            ("utf8.txt", .utf8, ECEncodingUTF8), ("sjis.txt", .shiftJIS, ECEncodingSJIS),
            ("euc.txt", .japaneseEUC, ECEncodingEUC), ("utf16.txt", .utf16LittleEndian, ECEncodingUTF16LE),
        ]
        var results: [String: [[CGFloat]]] = [:]
        for (name, encoding, code) in files {
            let url = dir.appendingPathComponent(name)
            try XCTUnwrap(text.data(using: encoding), name).write(to: url)
            SakuraDocument.requestedEncodings[SakuraDocument.encodingKey(url)] = code
            defer { SakuraDocument.requestedEncodings.removeAll() }
            let document = try SakuraDocument(contentsOf: url, ofType: "public.plain-text")
            XCTAssertEqual(document.editor.encoding, code, name)
            let (view, _) = try makeView("", document: document.editor)
            results[name] = (0..<3).map { view.row($0).xs }
            window?.close()
        }
        let utf8 = try XCTUnwrap(results["utf8.txt"])
        // 罫線の表は 3 行とも同じ幅（10 桁 = 70 点）
        XCTAssertEqual(utf8[0][5] - utf8[0][0], 70)
        XCTAssertEqual(utf8[1][6] - utf8[1][0], 70)
        XCTAssertEqual(utf8[2][5] - utf8[2][0], 70)
        for (name, _, _) in files {
            XCTAssertEqual(results[name], utf8, name)
        }
    }

    /// 全角の罫線は更纱黑体の全角字形（WWID）で 2 格いっぱい：横の線がつながる
    func testBoxDrawingLinesConnect() throws {
        let plain = try ensureDefaultFont()
        func advance(_ s: String, _ f: NSFont) -> CGFloat { NSAttributedString(string: s, attributes: [.font: f]).size().width }
        let wide = EditorTextView.wideForm(EditorTextView.withoutLigatures(plain))
        for c in ["─", "│", "┼", "━", "Ⅰ", "℃", "№"] {
            XCTAssertEqual(advance(c, plain), 7, accuracy: 0.01, c)
            XCTAssertEqual(advance(c, wide), 14, accuracy: 0.01, "\(c) の全角字形")
        }
        XCTAssertEqual(advance("×", wide), 7, accuracy: 0.01, "WWID は罫線など以外を変えない")
        for c in ["↔", "▶", "☺", "⇒"] {
            XCTAssertEqual(advance(c, plain), 14, accuracy: 0.01, c)
        }
        let f = EditorTextView.withoutLigatures(plain)
        XCTAssertEqual(EditorTextView.glyphForm(0x2500, cell: 14, font: f, wide: wide), .wide)
        for c: unichar in [0x2194, 0x25B6, 0x263A, 0x2014] {
            XCTAssertEqual(EditorTextView.glyphForm(c, cell: 7, font: f, wide: wide), .normal, "U+\(String(c, radix: 16)) は半角の字形（NWID）に換えず、横に縮める")
        }
        XCTAssertEqual(EditorTextView.glyphForm(0x00D7, cell: 14, font: f, wide: wide), .normal, "× は正中に置く")
        XCTAssertEqual(EditorTextView.glyphForm(0x6F22, cell: 14, font: f, wide: wide), .normal)
        // 画出来：「────」一段の墨迹がすき間なくつながる
        let (view, _) = try makeView("────────\n")
        let top = Int(view.lineTop(0)), bottom = Int(view.lineTop(0) + view.lineHeight)
        let origin = view.textOriginX
        let ink = InkScanner(view: view).columns(y0: top, y1: bottom, x0: Int(origin), x1: Int(origin + 16 * view.charWidth) + 2)
        XCTAssertEqual(ink.count, 1, "\(ink)")
        if let first = ink.first {
            XCTAssertGreaterThanOrEqual(CGFloat(first.count), 16 * view.charWidth - 2, "\(ink)")
        }
    }

    /// ＭＳ ゴシックで半角、更紗黒体で全角の字形（↔ ▶ ☺ —）：半角 1 格に収まり、隣の字に重ならない
    func testWideGlyphsInOneCellDoNotOverlap() throws {
        let (view, _) = try makeView("\n↔↔▶▶☺☺——    \n")	// 1 行目はカーソル行の下線を避ける、後ろの空白は改行記号を離す
        let w = view.charWidth
        let row = view.row(1)
        XCTAssertEqual((0..<8).map { (row.xs[$0 + 1] - row.xs[$0]) / w }, [1, 1, 1, 1, 1, 1, 1, 1])
        let top = Int(view.lineTop(1)), bottom = Int(view.lineTop(1) + view.lineHeight)
        let origin = view.textOriginX
        let ink = InkScanner(view: view).columns(y0: top, y1: bottom, x0: Int(origin), x1: Int(origin + 12 * w) - 1)  // 左は行番号の区切り線、右は改行記号の手前まで
        XCTAssertFalse(ink.isEmpty)
        XCTAssertGreaterThanOrEqual(ink.first?.lowerBound ?? 0, Int(origin), "左の桁から始まる：\(ink)")
        let f = view.font
        let diag = "↔▶☺—".utf16.map { c in
            "\(String(utf16CodeUnits: [c], count: 1)) adv \(EditorTextView.shapedAdvance(c, f) ?? -1) form \(EditorTextView.glyphForm(c, cell: w, font: f, wide: EditorTextView.wideForm(f)))"
        }.joined(separator: ", ")
        XCTAssertLessThanOrEqual(ink.last?.upperBound ?? 0, Int(origin + 8 * w) + 1, "右にはみ出さない：\(ink) origin \(origin) w \(w) xs \(row.xs) \(diag)")
    }

    /// 半角字形の全角字の置き場所：× などは 2 格の正中、開き引用符 “‘ は右寄せ、閉じ ”’ は左寄せ（ＭＳ ゴシックと同じ）
    func testNarrowGlyphPlacementInTwoCells() {
        XCTAssertEqual(EditorTextView.cellOffset(advance: 7, cell: 14, character: 0x00D7), 3.5)
        XCTAssertEqual(EditorTextView.cellOffset(advance: 7, cell: 14, character: 0x201C), 7)
        XCTAssertEqual(EditorTextView.cellOffset(advance: 7, cell: 14, character: 0x2018), 7)
        XCTAssertEqual(EditorTextView.cellOffset(advance: 7, cell: 14, character: 0x201D), 0)
        XCTAssertEqual(EditorTextView.cellOffset(advance: 7, cell: 14, character: 0x2019), 0)
        XCTAssertEqual(EditorTextView.cellOffset(advance: 14, cell: 14, character: 0x201C), 0)
        XCTAssertEqual(EditorTextView.cellOffset(advance: 7, cell: 7, character: 0x0041), 0)
    }

    /// 以前的默认字体 Menlo 13 点保存着时换回默认（只做一次）；别的字体不动
    func testMigrateOldDefaultFont() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "DefaultFontTests.migrate"))
        defaults.removePersistentDomain(forName: "DefaultFontTests.migrate")
        defaults.set("Menlo-Regular", forKey: "EditorFontName")
        defaults.set(13, forKey: "EditorFontSize")
        EditorTextView.migrateOldDefaultFont(defaults)
        XCTAssertNil(defaults.string(forKey: "EditorFontName"))
        XCTAssertEqual(defaults.integer(forKey: "EditorFontSize"), 0)
        // 第二次以后不动（之后特意选了 Menlo 13 点的人）
        defaults.set("Menlo", forKey: "EditorFontName")
        defaults.set(13, forKey: "EditorFontSize")
        EditorTextView.migrateOldDefaultFont(defaults)
        XCTAssertEqual(defaults.string(forKey: "EditorFontName"), "Menlo")
        // 别的字体・大小不动
        defaults.removePersistentDomain(forName: "DefaultFontTests.migrate")
        defaults.set("Menlo", forKey: "EditorFontName")
        defaults.set(15, forKey: "EditorFontSize")
        EditorTextView.migrateOldDefaultFont(defaults)
        XCTAssertEqual(defaults.string(forKey: "EditorFontName"), "Menlo")
        XCTAssertEqual(defaults.integer(forKey: "EditorFontSize"), 15)
        defaults.removePersistentDomain(forName: "DefaultFontTests.migrate")
    }

    /// 画出来：两个汉字之间的空白只是字形自己的余白（一格的 20% 以内），汉字不放大（墨迹不超过字号），
    /// 行高至少是字号的 1.2 倍、汉字不超出行
    func testNoGapBetweenKanjiWithDefaultFont() throws {
        let font = try ensureDefaultFont()
        let document = try XCTUnwrap(EditorDocument())
        EditorTextView.resetFont()
        let view = EditorTextView(document: document, font: font)
        let window = NSWindow(contentRect: NSRect(x: 200, y: 200, width: 600, height: 300),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        self.window = window
        let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 600, height: 300))
        scrollView.documentView = view
        window.contentView = scrollView
        XCTAssertEqual(document.insert("申哲国国\nab\n", at: EditorPosition(line: 0, column: 0)), .success)
        view.setCaret(EditorPosition(line: 1, column: 0))
        view.contentDidChange()

        XCTAssertEqual(view.font.fontName, EditorTextView.defaultFontName)
        XCTAssertGreaterThanOrEqual(view.lineHeight, ceil(font.pointSize * EditorTextView.minLineHeightRatio))
        let w = view.charWidth
        XCTAssertEqual(EditorTextView.defaultFontSize, 14)
        XCTAssertEqual(w, 7, "半角一格正好 7 点（排版按整数点）")
        let top = Int(view.lineTop(0))
        let bottom = Int(view.lineTop(0) + view.lineHeight)
        let origin = view.textOriginX
        let ink = InkScanner(view: view).columns(y0: top, y1: bottom, x0: Int(origin) + 1, x1: Int(origin + 8 * w) + 1)
        XCTAssertGreaterThanOrEqual(ink.count, 4, "\(ink)")
        guard ink.count >= 4 else { return }
        for i in 0..<(ink.count - 1) {
            let gap = CGFloat(ink[i + 1].lowerBound - ink[i].upperBound)
            XCTAssertLessThanOrEqual(gap, 2 * w * 0.2, "字和字之间的空白（点）：\(ink)")
        }
        let rows = InkScanner(view: view).rows(y0: top, y1: bottom, x0: Int(origin), x1: Int(origin + 8 * w))
        XCTAssertNotNil(rows)
        if let rows {
            XCTAssertLessThanOrEqual(CGFloat(rows.count), font.pointSize, "汉字不放大：\(rows)")
            XCTAssertGreaterThan(rows.lowerBound, top, "汉字不贴着行的上边")
            XCTAssertLessThan(rows.upperBound, bottom, "汉字不超出行")
        }
    }
}

/// 视图画出来的墨迹（比背景暗很多的像素）
struct InkScanner {
    let view: NSView

    private func render() -> (CGContext, UnsafeMutablePointer<UInt8>)? {
        let width = Int(view.bounds.width), height = Int(view.bounds.height)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        view.displayIgnoringOpacity(view.bounds, in: NSGraphicsContext(cgContext: context, flipped: false))
        guard let data = context.data else { return nil }
        return (context, data.assumingMemoryBound(to: UInt8.self))
    }

    private func dark(_ bytes: UnsafeMutablePointer<UInt8>, _ context: CGContext, _ x: Int, _ y: Int) -> Bool {
        let offset = y * context.bytesPerRow + x * 4
        return Int(bytes[offset]) + Int(bytes[offset + 1]) + Int(bytes[offset + 2]) < 3 * 160
    }

    /// 有墨迹的列，连起来的列为一段
    func columns(y0: Int, y1: Int, x0: Int, x1: Int) -> [Range<Int>] {
        guard let (context, bytes) = render() else { return [] }
        let width = context.width, height = context.height
        var result: [Range<Int>] = []
        var start: Int?
        for x in max(0, x0)..<min(width, x1) {
            let isDark = (max(0, y0)..<min(height, y1)).contains { dark(bytes, context, x, $0) }
            if isDark, start == nil { start = x }
            if !isDark, let s = start { result.append(s..<x); start = nil }
        }
        if let s = start { result.append(s..<min(width, x1)) }
        return result
    }

    /// 有墨迹的行（最上面到最下面）
    func rows(y0: Int, y1: Int, x0: Int, x1: Int) -> Range<Int>? {
        guard let (context, bytes) = render() else { return nil }
        let width = context.width, height = context.height
        let ys = (max(0, y0)..<min(height, y1)).filter { y in (max(0, x0)..<min(width, x1)).contains { dark(bytes, context, $0, y) } }
        guard let first = ys.first, let last = ys.last else { return nil }
        return first..<(last + 1)
    }
}
