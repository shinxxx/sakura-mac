// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge
import XCTest

/// 性能第 6 步：排好的行的缓存、行号和 TAB 記号的新画法。
/// 画出来的每个点都必须和原来的画法（每次重新排、NSString.draw）相同。
final class TypesetCacheTests: XCTestCase {
    private var window: NSWindow!
    private var view: EditorTextView!
    private var document: EditorDocument { view.document }
    private var overrides: [TypeColorOverride] = []
    private var workDir: URL!

    override func setUpWithError() throws {
        _ = TestCore.home
        _ = NSApplication.shared
        workDir = FileManager.default.temporaryDirectory.appendingPathComponent("typeset-cache-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: workDir, withIntermediateDirectories: true)
        EditorTextView.typesetCacheEnabled = true
        EditorTextView.clearTypesetCache()
    }

    override func tearDown() {
        for override in overrides.reversed() { override.restore(document) }
        overrides = []
        window?.close()
        window = nil
        view = nil
        EditorTextView.typesetCacheEnabled = true
        EditorTextView.typesetPrewarmFarJumpInterval = 0.1
        EditorTextView.typesetPrewarmEnabled = true
        EditorTextView.clearTypesetCache()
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
        view.pasteboard = NSPasteboard(name: NSPasteboard.Name("typeset-cache-tests-\(UUID().uuidString)"))
        scrollView.documentView = view
        window.contentView = scrollView
        window.makeFirstResponder(view)
        view.contentDidChange()
    }

    // MARK: - 对不上的代用对的半边（用不对的文字コード读进来的字节）

    private func open(_ name: String, data: Data, encoding: EditorEncoding) throws {
        let url = workDir.appendingPathComponent(name)
        try data.write(to: url)
        let document = try XCTUnwrap(EditorDocument())
        _ = document.open(path: url.path, encoding: encoding)	// 解不出来的字节有时返回「有的字丢了」
        window = NSWindow(contentRect: NSRect(x: 200, y: 200, width: 640, height: 420),
                          styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 640, height: 420))
        view = EditorTextView(document: document)
        scrollView.documentView = view
        window.contentView = scrollView
        view.contentDidChange()
    }

    /// 排出来的每一段：字体（名字・大小・变形）、字形、间距、位置、对应的文字的下标
    private func describe(_ line: CTLine) -> [String] {
        ((CTLineGetGlyphRuns(line) as? [CTRun]) ?? []).map { run in
            let font = (CTRunGetAttributes(run) as NSDictionary)[kCTFontAttributeName as String] as! CTFont
            let n = CTRunGetGlyphCount(run)
            var glyphs = [CGGlyph](repeating: 0, count: n)
            var advances = [CGSize](repeating: .zero, count: n)
            var positions = [CGPoint](repeating: .zero, count: n)
            var indices = [CFIndex](repeating: 0, count: n)
            CTRunGetGlyphs(run, CFRange(location: 0, length: n), &glyphs)
            CTRunGetAdvances(run, CFRange(location: 0, length: n), &advances)
            CTRunGetPositions(run, CFRange(location: 0, length: n), &positions)
            CTRunGetStringIndices(run, CFRange(location: 0, length: n), &indices)
            return "\(CTFontCopyPostScriptName(font)) \(CTFontGetSize(font)) \(CTFontGetMatrix(font)) \(glyphs) \(advances) \(positions) \(indices) "
                + "\(CTRunGetStatus(run).rawValue) \(CTRunGetTextMatrix(run))"
        }
    }

    /// UTF-8 的日文当成 EUC・SJIS 读、UTF-16 里对不上的代用对：解不出来的字节是代用对的半边
    private static let garbled: [(name: String, data: Data, encoding: EditorEncoding)] = {
        var utf8 = ""
        for i in 0..<12 {
            utf8 += "// 関数 \(i)：値を計算して返す\r\n\tint result = value * \(i) + 42;\t// 計算する ｶﾅ \"quoted\"\r\n * 長いコメントの \(i) 行目 the quick brown fox\r\n"
        }
        // UTF-16LE：前半だけ・後半だけ・逆さま・前半が二つ続いた後の対・対・行末の前半
        let units: [UInt16] = [0x61, 0xD83D, 0x62, 0xDE00, 0x63, 0xDE00, 0xD83D, 0x64, 0xD83D, 0xD83D, 0xDE00, 0x65, 0xD83D, 0xDE00,
                               0x3042, 0xDC80, 0xDCFF, 0x6F22, 0xDBFF, 0x0D, 0x0A, 0xDFFF, 0x66, 0xD800, 0x0D, 0x0A, 0xD83D]
        var utf16 = Data()
        for u in units { utf16.append(UInt8(u & 0xFF)); utf16.append(UInt8(u >> 8)) }
        return [("euc.txt", Data(utf8.utf8), ECEncodingEUC), ("sjis.txt", Data(utf8.utf8), ECEncodingSJIS),
                ("utf16.txt", utf16, ECEncodingUTF16LE)]
    }()

    private func isLone(_ text: NSString, _ i: Int) -> Bool {
        let c = text.character(at: i)
        if UTF16.isLeadSurrogate(c) { return !(i + 1 < text.length && UTF16.isTrailSurrogate(text.character(at: i + 1))) }
        if UTF16.isTrailSurrogate(c) { return !(i > 0 && UTF16.isLeadSurrogate(text.character(at: i - 1))) }
        return false
    }

    /// 卡死测试后的修正：对不上的代用对的半边先指好 LastResort 字体。
    /// 排出来的每一段（字体・字形・间距・位置）和让 Core Text 自己找时完全相同；别的字的属性不变
    func testLoneSurrogatesAreTypesetExactlyAsCoreTextFallsBack() throws {
        defer { EditorTextView.loneSurrogateFontEnabled = true }
        var loneTotal = 0
        for sample in Self.garbled {
            try open(sample.name, data: sample.data, encoding: sample.encoding)
            XCTAssertGreaterThan(document.layoutLineCount, 2, sample.name)
            for r in 0..<document.layoutLineCount {
                EditorTextView.loneSurrogateFontEnabled = false
                let plain = view.attributedTextForTesting(row: r)
                EditorTextView.loneSurrogateFontEnabled = true
                let pinned = view.attributedTextForTesting(row: r)
                XCTAssertEqual(plain.string, pinned.string)
                let text = plain.string as NSString
                var lone = 0
                for i in 0..<text.length {
                    let before = plain.attributes(at: i, effectiveRange: nil) as NSDictionary
                    let after = pinned.attributes(at: i, effectiveRange: nil) as NSDictionary
                    if isLone(text, i) {
                        lone += 1
                        let font = try XCTUnwrap(after[NSAttributedString.Key.font]) as! CTFont
                        XCTAssertEqual(CTFontCopyPostScriptName(font) as String, "LastResort", "\(sample.name) 行 \(r) 第 \(i) 个")
                        XCTAssertEqual(CTFontGetSize(font), (before[NSAttributedString.Key.font] as! NSFont).pointSize)
                        let rest = NSMutableDictionary(dictionary: after), restBefore = NSMutableDictionary(dictionary: before)
                        rest.removeObject(forKey: NSAttributedString.Key.font)
                        restBefore.removeObject(forKey: NSAttributedString.Key.font)
                        XCTAssertEqual(rest, restBefore, "字体以外的属性不变")
                    } else {
                        XCTAssertEqual(after, before, "\(sample.name) 行 \(r) 第 \(i) 个：别的字不变")
                    }
                }
                loneTotal += lone
                guard lone > 0 else { continue }
                XCTAssertEqual(describe(CTLineCreateWithAttributedString(pinned)), describe(CTLineCreateWithAttributedString(plain)),
                               "\(sample.name) 行 \(r)")
            }
            window.close()
        }
        XCTAssertGreaterThan(loneTotal, 100, "样本里确实有解不出来的字节")
    }

    /// 同上：画出来的每个点相同（先指字体・让 Core Text 自己找）
    func testLoneSurrogatePixelsAreTheSame() throws {
        defer { EditorTextView.loneSurrogateFontEnabled = true }
        for sample in Self.garbled {
            try open(sample.name, data: sample.data.prefix(sample.encoding == ECEncodingUTF16LE ? 1000 : 330), encoding: sample.encoding)
            for scale in [CGFloat(1), 2] {
                EditorTextView.loneSurrogateFontEnabled = false
                EditorTextView.clearTypesetCache()
                view.contentDidChange()
                let plain = render(scale: scale)
                EditorTextView.loneSurrogateFontEnabled = true
                EditorTextView.clearTypesetCache()
                view.contentDidChange()
                let pinned = render(scale: scale)
                XCTAssertTrue(plain == pinned, "\(sample.name) ×\(scale)")
                XCTAssertTrue(plain.contains { $0 != plain[0] }, "画了东西")
            }
            window.close()
        }
    }

    /// 现在开着的画面：每一行逐段对比（先指字体・让 Core Text 自己找），再逐点对比。
    /// 返回这种字的个数、其中原来的字体是粗体的个数
    private func assertLoneSurrogatesSame(_ label: String, file: StaticString = #filePath, line: UInt = #line) -> (lone: Int, bold: Int) {
        defer { EditorTextView.loneSurrogateFontEnabled = true }
        var lone = 0, bold = 0
        for r in 0..<document.layoutLineCount {
            EditorTextView.loneSurrogateFontEnabled = false
            let plain = view.attributedTextForTesting(row: r)
            EditorTextView.loneSurrogateFontEnabled = true
            let pinned = view.attributedTextForTesting(row: r)
            let text = plain.string as NSString
            var count = 0
            for i in 0..<text.length where isLone(text, i) {
                count += 1
                let before = plain.attribute(.font, at: i, effectiveRange: nil) as! NSFont
                let after = pinned.attribute(.font, at: i, effectiveRange: nil) as! CTFont
                XCTAssertEqual(CTFontCopyPostScriptName(after) as String, "LastResort", "\(label) 行 \(r)", file: file, line: line)
                XCTAssertEqual(CTFontGetSize(after), before.pointSize, "\(label) 行 \(r)", file: file, line: line)
                if NSFontManager.shared.traits(of: before).contains(.boldFontMask) { bold += 1 }
            }
            lone += count
            guard count > 0 else { continue }
            XCTAssertEqual(describe(CTLineCreateWithAttributedString(pinned)), describe(CTLineCreateWithAttributedString(plain)),
                           "\(label) 行 \(r)", file: file, line: line)
        }
        for scale in [CGFloat(1), 2] {
            EditorTextView.loneSurrogateFontEnabled = false
            EditorTextView.clearTypesetCache()
            view.contentDidChange()
            let plain = render(scale: scale)
            EditorTextView.loneSurrogateFontEnabled = true
            EditorTextView.clearTypesetCache()
            view.contentDidChange()
            XCTAssertTrue(plain == render(scale: scale), "\(label) ×\(scale)", file: file, line: line)
        }
        return (lone, bold)
    }

    /// 同上：这种字在粗体・带下划线的色分け里、别的字体・字号（小数的字号）、别的地区的行里时也完全相同。
    /// （斜体在编辑画面里没有；下划线是另外画的线，不是文字的属性）
    func testLoneSurrogatesSameInBoldOtherFontsSizesAndLanguages() throws {
        defer {
            EditorTextView.resetFont()
            NotificationCenter.default.post(name: EditorTextView.fontDidChangeNotification, object: nil)
        }
        // C++ 的色分け：// 的注释、"…" 的字符串、数字里夹着解不出来的字节。
        // 各行的地区不同：假名（日文）、只有汉字、谚文、只有 ASCII；旁边有换成全角字形的字（罫线）
        var data = Data()
        func add(_ text: String, _ bytes: [UInt8]) {
            data.append(contentsOf: Array(text.utf8))
            data.append(contentsOf: bytes)
            data.append(contentsOf: [0x0D, 0x0A])
        }
        add("// comment かな ", [0x80, 0xFF, 0x41, 0x90])
        add("// 汉字 ", [0xFE, 0x42, 0x81, 0x81])
        add("// 한글 ", [0x85, 0x43, 0xC0])
        add("int value = 42; \"str ", [0x88, 0x22, 0x3B, 0x20, 0x99])
        add("─│┌ × α ", [0xF8, 0xF9, 0x20, 0xE3, 0x81])
        add("/* block ", [0x9A, 0x20, 0x2A, 0x2F, 0x20, 0x9B])
        try open("lone.cpp", data: data, encoding: ECEncodingUTF8)
        let base = assertLoneSurrogatesSame("普通")
        XCTAssertGreaterThanOrEqual(base.lone, 14, "解不出来的字节是代用对的半边")
        XCTAssertEqual(base.bold, 0)

        // 粗体・下划线：注释、字符串、普通的文字
        setColor("CMT", "1,1,008000,ffffff,1")
        setColor("WQT", "1,1,800000,ffffff,0")
        let bold = assertLoneSurrogatesSame("注释・字符串：粗体＋下划线")
        XCTAssertGreaterThan(bold.bold, 0, "有的在粗体的范围里")
        XCTAssertLessThan(bold.bold, bold.lone, "有的不在")
        setColor("TXT", "1,1,000000,ffffff,1")
        let allBold = assertLoneSurrogatesSame("普通的文字也粗体＋下划线")
        XCTAssertGreaterThan(allBold.bold, 0, "普通的文字是粗体时（别的色分け的范围里的不一定）")

        // 别的字体・字号（小数、很小、很大）。粗体的设置还开着
        for (name, size) in [("Menlo", CGFloat(9)), ("Menlo", 11.5), ("Monaco", 13.3), ("Courier New", 14), ("Hiragino Sans", 12),
                             ("Menlo", 27.25), ("Menlo", 4)] {
            guard let font = NSFont(name: name, size: size) else { continue }
            EditorTextView.setFont(font)
            let result = assertLoneSurrogatesSame("\(name) \(size)")
            XCTAssertEqual(result.lone, base.lone, "\(name) \(size)")
        }
    }

    /// 同上：一屏都是解不出来的字节时也很快排完（以前每一个约 9 ms：这里的 4000 个要 36 秒）
    func testScreenOfUndecodableBytesIsTypesetQuickly() throws {
        var bytes = Data()
        for _ in 0..<50 {
            for k in 0..<80 { bytes.append(UInt8(0x80 + k % 0x20)) }	// EUC で読めないバイト
            bytes.append(contentsOf: [0x0D, 0x0A])
        }
        try open("bytes.txt", data: bytes, encoding: ECEncodingEUC)
        var lone = 0
        let start = Date()
        for r in 0..<document.layoutLineCount {
            let attributed = view.attributedTextForTesting(row: r)
            let text = attributed.string as NSString
            for i in 0..<text.length where isLone(text, i) { lone += 1 }
            _ = EditorTextView.typesetLine(attributed)
        }
        let elapsed = Date().timeIntervalSince(start)
        XCTAssertGreaterThanOrEqual(lone, 3000, "解不出来的字节是代用对的半边")
        XCTAssertLessThan(elapsed, 3, "\(lone) 个，\(elapsed) 秒")
        print("LONE-SURROGATE typeset \(lone) units in \(Int(elapsed * 1000)) ms")
    }

    private static let text: String = {
        var lines: [String] = ["#include <stdio.h>", "", "/* 最初のコメント", " * 二行目 the quick brown fox", " */"]
        for i in 0..<150 {
            lines.append("static int calc\(i)(int value, const char* name)\t// 計算 \(i)")
            lines.append("{")
            lines.append("\tint result = value * \(i) + 42;\t/* 結果 */")
            lines.append("\tif (result > 1000 && name[0] != 'x') { result -= (int)sizeof(name); }")
            lines.append("\t\tprintf(\"result = %d, 名前 = %s\\n\", result, name);\u{3000}// 全角空白 ｶﾀｶﾅ")
            lines.append("  \treturn result;   // 汉字 한글 ↔ ▶ × α “ ” ─ 𠮷 é")
            lines.append("}")
            lines.append("")
        }
        return lines.joined(separator: "\r\n") + "\r\n"
    }()

    /// 看得见的范围画成位图（scale：1 倍・2 倍的屏幕）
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

    /// 新画法（缓存：第一次・第二次）和原来的画法比较
    private func assertSameAsOriginal(_ message: String, file: StaticString = #filePath, line: UInt = #line) {
        for scale in [CGFloat(1), 2] {
            EditorTextView.typesetCacheEnabled = false
            let original = render(scale: scale)
            EditorTextView.typesetCacheEnabled = true
            EditorTextView.clearTypesetCache()
            let first = render(scale: scale)
            let second = render(scale: scale)
            XCTAssertTrue(original.contains { $0 != original[0] }, "画了东西", file: file, line: line)
            XCTAssertTrue(first == original, "\(message)：第一次（\(scale) 倍）和原来的画法不同 \(Self.difference(first, original))", file: file, line: line)
            XCTAssertTrue(second == original, "\(message)：用缓存（\(scale) 倍）和原来的画法不同 \(Self.difference(second, original))", file: file, line: line)
        }
    }

    private static func difference(_ a: [UInt8], _ b: [UInt8]) -> String {
        guard a.count == b.count else { return "大小不同" }
        var count = 0
        for i in stride(from: 0, to: a.count, by: 4) where a[i] != b[i] || a[i + 1] != b[i + 1] || a[i + 2] != b[i + 2] { count += 1 }
        return "\(count) 个点"
    }

    private func setColor(_ name: String, _ value: String) {
        overrides.append(TypeColorOverride(document: document, name: name, value: value))
        view.typeSettingsReloaded()
    }

    private func scroll(toRow row: Int) {
        view.scroll(NSPoint(x: 0, y: CGFloat(row) * view.lineHeight))
        view.enclosingScrollView?.reflectScrolledClipView(view.enclosingScrollView!.contentView)
    }

    // MARK: - 逐点相同

    /// 默认的设置：各个滚动位置、有选择、打字以后
    func testPixelsSameAsOriginalDrawing() throws {
        try open("pixels.cpp", Self.text)
        assertSameAsOriginal("开头")
        for row in [3, 40, 41, 200, 777] {
            scroll(toRow: row)
            assertSameAsOriginal("第 \(row) 行")
        }
        // 半行的位置（滚轮、触控板）
        view.scroll(NSPoint(x: 0, y: 123.5))
        assertSameAsOriginal("半行")
        view.scroll(NSPoint(x: 37, y: 300))
        assertSameAsOriginal("横向滚动")
        // 选择、改过的行（行号粗体）
        scroll(toRow: 0)
        view.setCaret(EditorPosition(line: 6, column: 3))
        for _ in 0..<5 { view.moveDownAndModifySelection(nil) }
        assertSameAsOriginal("选择")
        view.insertText("abc\tあ x", replacementRange: NSRange(location: NSNotFound, length: 0))
        view.insertNewline(nil)
        assertSameAsOriginal("打字以后")
    }

    /// 记号：半角空白、TAB 的各种表示、行号的下划线・粗体、各种换行符
    func testPixelsSameWithMarksAndLineNumberStyles() throws {
        try open("marks.cpp", Self.text + "a\rb\nc\r\n")
        setColor("SPC", "1,0,808080,fffbf0,0")
        assertSameAsOriginal("半角空白")
        setColor("LNO", "1,1,0000ff,efefef,1")
        assertSameAsOriginal("行号：粗体＋下划线")
        setColor("LNO", "1,1,0000ff,efefef,0")
        assertSameAsOriginal("行号：粗体")
        setColor("TAB", "1,1,ff8000,fffbf0,0")
        assertSameAsOriginal("TAB：粗体的颜色设置")
        scroll(toRow: view.displayLineCount)
        assertSameAsOriginal("末尾（EOF、各种换行符）")
        // TAB 表示文字列里有这个字体没有的字、非 ASCII 的字：仍然照原来的画法
        let section = "Types(\(document.typeIndex))"
        let saved = EditorCore.commonSetting(section: section, key: "szTabViewString")
        defer {
            if let saved { _ = EditorCore.setCommonSetting(saved, section: section, key: "szTabViewString") }
            _ = document.applyTypeSettingChange(document.typeIndex)
        }
        for string in ["»→あ>    ", ">-------", "|   .   "] {
            _ = EditorCore.setCommonSetting(string, section: section, key: "szTabViewString")
            _ = document.applyTypeSettingChange(document.typeIndex)
            view.typeSettingsReloaded()
            XCTAssertEqual(view.settings.tabString, string)
            scroll(toRow: 5)
            assertSameAsOriginal("TAB 表示文字列 \(string)")
        }
    }

    /// 别的字体、字号
    func testPixelsSameWithOtherFonts() throws {
        defer {
            EditorTextView.resetFont()
            NotificationCenter.default.post(name: EditorTextView.fontDidChangeNotification, object: nil)
        }
        try open("fonts.cpp", Self.text)
        for (name, size) in [("Menlo", CGFloat(9)), ("Monaco", 13), ("Courier New", 14), ("Hiragino Sans", 12), ("Menlo", 20)] {
            guard let font = NSFont(name: name, size: size) else { continue }
            EditorTextView.setFont(font)
            scroll(toRow: 2)
            assertSameAsOriginal("\(name) \(size)")
        }
    }

    /// ルーラーの数字
    func testRulerPixelsSameAsOriginalDrawing() throws {
        let url = workDir.appendingPathComponent("ruler.cpp")
        try Data(Self.text.utf8).write(to: url)
        let document = try XCTUnwrap(EditorDocument())
        XCTAssertEqual(document.open(path: url.path), .success)
        let controller = EditorWindowController(document: document)
        defer { controller.window?.orderOut(nil) }
        controller.window?.setFrame(NSRect(x: 100, y: 100, width: 900, height: 500), display: false)
        controller.window?.contentView?.layoutSubtreeIfNeeded()
        let textView = try XCTUnwrap(controller.textView)
        let ruler = try XCTUnwrap(textView.rulerView)
        XCTAssertFalse(ruler.isHidden)
        func renderRuler(scale: CGFloat) -> [UInt8] {
            let width = Int((ruler.bounds.width * scale).rounded(.up)), height = Int((ruler.bounds.height * scale).rounded(.up))
            let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            context.scaleBy(x: scale, y: scale)
            context.translateBy(x: 0, y: ruler.bounds.height)
            context.scaleBy(x: 1, y: -1)
            ruler.displayIgnoringOpacity(ruler.bounds, in: NSGraphicsContext(cgContext: context, flipped: true))
            return Array(UnsafeBufferPointer(start: context.data!.assumingMemoryBound(to: UInt8.self), count: width * height * 4))
        }
        for (step, x) in [CGFloat(0), 37, 250].enumerated() {
            textView.scroll(NSPoint(x: x, y: 0))
            textView.setCaret(EditorPosition(line: 7, column: 3 + step * 4))
            for scale in [CGFloat(1), 2] {
                EditorTextView.typesetCacheEnabled = false
                let original = renderRuler(scale: scale)
                EditorTextView.typesetCacheEnabled = true
                EditorTextView.clearTypesetCache()
                XCTAssertTrue(original.contains { $0 != original[0] })
                XCTAssertTrue(renderRuler(scale: scale) == original, "横向 \(x)、\(scale) 倍：第一次")
                XCTAssertTrue(renderRuler(scale: scale) == original, "横向 \(x)、\(scale) 倍：用缓存")
                XCTAssertGreaterThan(EditorTextView.typesetCacheHits, 0)
            }
        }
    }

    // MARK: - 缓存

    /// 滚动一行：只有新露出来的行重新排，别的行用缓存
    func testScrollingReusesTypesetLines() throws {
        try open("reuse.cpp", Self.text)
        _ = render(scale: 1)
        let rows = Int((view.visibleRect.height / view.lineHeight).rounded(.up))
        var hits = EditorTextView.typesetCacheHits, misses = EditorTextView.typesetCacheMisses
        scroll(toRow: 1)
        _ = render(scale: 1)
        XCTAssertGreaterThanOrEqual(EditorTextView.typesetCacheHits - hits, rows / 2, "大部分的行用缓存")
        XCTAssertLessThanOrEqual(EditorTextView.typesetCacheMisses - misses, 6, "只有新露出来的行重新排")
        // 同一个画面再画一次：不再排
        hits = EditorTextView.typesetCacheHits
        misses = EditorTextView.typesetCacheMisses
        _ = render(scale: 1)
        XCTAssertEqual(EditorTextView.typesetCacheMisses, misses)
        XCTAssertGreaterThan(EditorTextView.typesetCacheHits, hits)
    }

    /// 安排了的预先排版都做完（或者发现不用做）为止等（最长 10 秒。不用固定的时间：CI 的机器慢）
    private func waitForPrewarm(file: StaticString = #filePath, line: UInt = #line) {
        let deadline = Date().addingTimeInterval(10)
        repeat {
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        } while EditorTextView.typesetPrewarmPending > 0 && Date() < deadline
        XCTAssertEqual(EditorTextView.typesetPrewarmPending, 0, file: file, line: line)
    }

    /// 性能第 8 步：画完以后空闲时把下一页・上一页先排好。翻一页时整屏的行都用缓存（以前整屏重新排，占翻页的一半时间）。
    /// 画面和原来的画法逐点相同
    func testNextAndPreviousPagesAreTypesetAhead() throws {
        var text = ""
        for i in 0..<400 { text += "\tint value_\(i) = \(i * 7);\t// 第 \(i) 行 comment \(i % 13)\r\n" }
        try open("ahead.cpp", text)
        let rows = Int((view.visibleRect.height / view.lineHeight).rounded(.up))
        scroll(toRow: 100)
        _ = render(scale: 1)
        let warmed = EditorTextView.typesetPrewarmedRows
        waitForPrewarm()
        XCTAssertGreaterThanOrEqual(EditorTextView.typesetPrewarmedRows - warmed, rows, "上下各一页")
        // 下一页
        var misses = EditorTextView.typesetCacheMisses
        scroll(toRow: 100 + rows)
        _ = render(scale: 1)
        XCTAssertLessThanOrEqual(EditorTextView.typesetCacheMisses - misses, 2, "下一页的行已经排好")
        assertSameAsOriginal("下一页")
        // 回到原来的地方再往上一页
        scroll(toRow: 100)
        _ = render(scale: 1)
        waitForPrewarm()
        misses = EditorTextView.typesetCacheMisses
        scroll(toRow: 100 - rows)
        _ = render(scale: 1)
        XCTAssertLessThanOrEqual(EditorTextView.typesetCacheMisses - misses, 2, "上一页的行已经排好")
        assertSameAsOriginal("上一页")
        // 打字（没有滚动）不再预先排
        view.setCaret(EditorPosition(line: 100 - rows + 3, column: 2))
        _ = render(scale: 1)
        waitForPrewarm()
        XCTAssertEqual(view.topVisibleRow, 100 - rows)
        var before = EditorTextView.typesetPrewarmedRows
        view.insertText("x", replacementRange: NSRange(location: NSNotFound, length: 0))
        _ = render(scale: 1)
        waitForPrewarm()
        XCTAssertEqual(EditorTextView.typesetPrewarmedRows, before, "看得见的范围没变时不做")
        // 性能第 11 步：编辑带来的滚动（回车・撤销等）不做；之后真的滚动了才做
        view.setCaret(EditorPosition(line: 100 - rows + 3, column: 2))
        view.typeNewline()
        scroll(toRow: 100 - rows + 1)
        _ = render(scale: 1)
        waitForPrewarm()
        XCTAssertEqual(EditorTextView.typesetPrewarmedRows, before, "内容变了的那一次滚动不做")
        assertSameAsOriginal("编辑以后")
        scroll(toRow: 100 - rows + 2)
        _ = render(scale: 1)
        waitForPrewarm()
        let afterEdit = EditorTextView.typesetPrewarmedRows
        XCTAssertGreaterThanOrEqual(afterEdit - before, rows, "内容没有再变的滚动：做（编辑以后以前排的不算数，上下各一页）")
        // 性能第 11 步：再滚 3 行：只排新进来的行（不是每次上下两页）
        scroll(toRow: 100 - rows + 5)
        _ = render(scale: 1)
        waitForPrewarm()
        XCTAssertLessThanOrEqual(EditorTextView.typesetPrewarmedRows - afterEdit, 4, "排过的行不再排")
        XCTAssertGreaterThanOrEqual(EditorTextView.typesetPrewarmedRows - afterEdit, 3)
        misses = EditorTextView.typesetCacheMisses
        scroll(toRow: 100 + 5)
        _ = render(scale: 1)
        XCTAssertLessThanOrEqual(EditorTextView.typesetCacheMisses - misses, 2, "下一页的行还是排好的")
        assertSameAsOriginal("滚了几行再翻页")
        waitForPrewarm()
        // 文字・排版没有变（changeCount 相同）但行的缓存被清掉时（contentDidChange()：显示的设置、检索的高亮等变了）：
        // 排过的行的记录也作废，回到同一个地方时上下两页重新排；再翻页时下一页是排好的
        // （contentDidChange 会滚到光标处：算不算「连着跳得很远」和这里要看的无关，先关掉那条规则）
        EditorTextView.typesetPrewarmFarJumpInterval = 0
        scroll(toRow: 150)
        _ = render(scale: 1)
        waitForPrewarm()
        let changeBefore = document.changeCount
        view.contentDidChange()
        XCTAssertEqual(document.changeCount, changeBefore, "文字・排版没有变")
        _ = render(scale: 1)
        waitForPrewarm()
        let afterSetting = EditorTextView.typesetPrewarmedRows
        scroll(toRow: 150)
        _ = render(scale: 1)
        waitForPrewarm()
        XCTAssertGreaterThanOrEqual(EditorTextView.typesetPrewarmedRows - afterSetting, rows, "缓存清掉以后：重新排上下各一页（以前排的不算数）")
        let afterJump = EditorTextView.typesetPrewarmedRows
        scroll(toRow: 153)
        _ = render(scale: 1)
        waitForPrewarm()
        XCTAssertLessThanOrEqual(EditorTextView.typesetPrewarmedRows - afterJump, 4, "之后滚 3 行：只排新进来的行")
        misses = EditorTextView.typesetCacheMisses
        scroll(toRow: 153 + rows)
        _ = render(scale: 1)
        XCTAssertLessThanOrEqual(EditorTextView.typesetCacheMisses - misses, 2, "缓存清掉以后翻页：下一页的行已经排好")
        assertSameAsOriginal("缓存清掉以后翻页")
        waitForPrewarm()
        EditorTextView.typesetPrewarmFarJumpInterval = 0.1
        before = EditorTextView.typesetPrewarmedRows
        // 连着跳得很远（拖着滚动条快速移动）：不做
        EditorTextView.typesetPrewarmFarJumpInterval = 600	// 机器慢、画一次超过 0.1 秒时也算连着
        scroll(toRow: 300)
        _ = render(scale: 1)
        scroll(toRow: 150)
        _ = render(scale: 1)
        scroll(toRow: 320)
        _ = render(scale: 1)
        waitForPrewarm()
        XCTAssertEqual(EditorTextView.typesetPrewarmedRows, before, "连着跳得很远时不做")
        assertSameAsOriginal("跳了以后")
        // 停下来以后跳一次（跳到指定行、查找）：做
        EditorTextView.typesetPrewarmFarJumpInterval = 0
        scroll(toRow: 60)
        _ = render(scale: 1)
        waitForPrewarm()
        XCTAssertGreaterThan(EditorTextView.typesetPrewarmedRows, before)
        let after = EditorTextView.typesetPrewarmedRows
        // 关掉时不做
        EditorTextView.typesetPrewarmFarJumpInterval = 0.1
        EditorTextView.typesetPrewarmEnabled = false
        defer { EditorTextView.typesetPrewarmEnabled = true }
        scroll(toRow: 200)
        _ = render(scale: 1)
        waitForPrewarm()
        XCTAssertEqual(EditorTextView.typesetPrewarmedRows, after)
    }

    /// 性能第 11 步：文档关闭时排版缓存放掉（关掉的大文件的行不留着占内存）；还开着的窗口画出来不变
    func testClosingADocumentReleasesTheTypesetCache() throws {
        try open("keep.txt", "abc def\r\n\t第二行 xyz\r\n")
        _ = render(scale: 1)
        XCTAssertGreaterThan(EditorTextView.typesetCacheCountForTesting, 0)
        let other = SakuraDocument()
        other.close()
        XCTAssertEqual(EditorTextView.typesetCacheCountForTesting, 0)
        assertSameAsOriginal("别的文档关闭以后")
        XCTAssertGreaterThan(EditorTextView.typesetCacheCountForTesting, 0)
    }

    /// 文字相同、颜色设置的粗体不同：不拿错（键里有字体）
    func testCacheKeyIncludesFontAndLanguage() {
        let menlo = NSFont(name: "Menlo", size: 12)!, bold = NSFont(name: "Menlo-Bold", size: 12)!
        let a = EditorTextView.typesetLine(NSAttributedString(string: "abc", attributes: EditorTextView.textAttributes(menlo, language: "ja")))
        let b = EditorTextView.typesetLine(NSAttributedString(string: "abc", attributes: EditorTextView.textAttributes(bold, language: "ja")))
        let c = EditorTextView.typesetLine(NSAttributedString(string: "abc", attributes: EditorTextView.textAttributes(menlo, language: "zh-Hans")))
        let a2 = EditorTextView.typesetLine(NSMutableAttributedString(string: "abc", attributes: EditorTextView.textAttributes(menlo, language: "ja")))
        XCTAssertFalse(a === b)
        XCTAssertFalse(a === c)
        XCTAssertTrue(a === a2)
        // 一部分是粗体
        let partial = NSMutableAttributedString(string: "abc", attributes: EditorTextView.textAttributes(menlo, language: "ja"))
        partial.addAttribute(.font, value: bold, range: NSRange(location: 1, length: 1))
        XCTAssertFalse(EditorTextView.typesetLine(partial) === a)
        // 可变的键以后被改了也不影响缓存里的
        let mutable = NSMutableAttributedString(string: "xyz", attributes: EditorTextView.textAttributes(menlo, language: "ja"))
        let line = EditorTextView.typesetLine(mutable)
        mutable.mutableString.setString("changed")
        XCTAssertTrue(EditorTextView.typesetLine(NSAttributedString(string: "xyz", attributes: EditorTextView.textAttributes(menlo, language: "ja"))) === line)
        XCTAssertEqual(CTLineGetStringRange(line).length, 3)
    }

    /// 缓存有上限：很多不同的行以后不会一直变大
    func testCacheIsBounded() {
        let menlo = NSFont(name: "Menlo", size: 12)!
        let before = EditorTextView.typesetCacheMisses
        for i in 0..<10_000 {
            _ = EditorTextView.typesetLine(NSAttributedString(string: "line \(i)", attributes: EditorTextView.textAttributes(menlo, language: "ja")))
        }
        XCTAssertEqual(EditorTextView.typesetCacheMisses - before, 10_000)
        XCTAssertLessThanOrEqual(EditorTextView.typesetCacheCountForTesting, 4096)
        // 性能第 8 步：满了以后丢掉旧的一半，不整个清空（以前清空的那一帧要释放 4096 个 CTLine，画面上的行全部重新排）
        XCTAssertGreaterThanOrEqual(EditorTextView.typesetCacheCountForTesting, 2048)
        // 满了以后新放进去的行还能拿到同一个（没有被自己挤掉）
        let fresh = NSAttributedString(string: "fresh line", attributes: EditorTextView.textAttributes(menlo, language: "ja"))
        let line = EditorTextView.typesetLine(fresh)
        XCTAssertTrue(EditorTextView.typesetLine(fresh) === line)
        // 一直在用的行不会被丢掉：再放 6000 行，中间每放 500 行用它一次
        var misses = EditorTextView.typesetCacheMisses
        for i in 0..<6_000 {
            _ = EditorTextView.typesetLine(NSAttributedString(string: "other \(i)", attributes: EditorTextView.textAttributes(menlo, language: "ja")))
            if i % 500 == 0 { XCTAssertTrue(EditorTextView.typesetLine(fresh) === line) }
        }
        XCTAssertEqual(EditorTextView.typesetCacheMisses - misses, 6_000, "用着的行没有重新排")
        XCTAssertLessThanOrEqual(EditorTextView.typesetCacheCountForTesting, 4096)
        // 满的时候放进一行的时间和空的时候差不多（一条一条地丢的做法满的时候慢几十倍：带着ミニマップ改窗口大小时一帧 65 ms）
        func insert(_ prefix: String) -> Double {
            let start = CFAbsoluteTimeGetCurrent()
            for i in 0..<3_000 {
                _ = EditorTextView.typesetLine(NSAttributedString(string: "\(prefix) \(i)", attributes: EditorTextView.textAttributes(menlo, language: "ja")))
            }
            return CFAbsoluteTimeGetCurrent() - start
        }
        let full = min(insert("full a"), insert("full b"))
        EditorTextView.clearTypesetCache()
        let empty = insert("empty")
        XCTAssertLessThan(full, empty * 2.5 + 0.02, "满的时候 \(full) 秒，空的时候 \(empty) 秒")
        misses = EditorTextView.typesetCacheMisses
        XCTAssertLessThanOrEqual(EditorTextView.typesetCacheCountForTesting, 4096)
    }
}
