// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge
import XCTest

/// 默认字体 BIZ UDゴシック（2026-12-01）：英文正好是汉字的一半宽，汉字之间没有空隙，也不用放大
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

    /// 默认字体没下载时请系统下载（App 启动时也一样）。GitHub 的 Mac 上也真的下载
    private func ensureDefaultFont() throws -> NSFont {
        BundledFonts.register()	// App に同梱（2026-12-01）。下载只是保险
        if !DefaultFontDownloader.isDefaultFontAvailable {
            let done = expectation(description: "download")
            var result = false
            DefaultFontDownloader.download(name: EditorTextView.defaultFontName) { ok in
                result = ok
                done.fulfill()
            }
            wait(for: [done], timeout: 300)
            XCTAssertTrue(result, "BIZ UDゴシック 下载失败")
        }
        return try XCTUnwrap(NSFont(name: EditorTextView.defaultFontName, size: CGFloat(EditorTextView.defaultFontSize)), "BIZ UDゴシック 不能用")
    }

    func testDefaultFontNames() {
        XCTAssertEqual(EditorTextView.defaultFontName, "BIZUDGothic-Regular")
        XCTAssertEqual(EditorTextView.fallbackFontNames, ["Osaka-Mono", "Menlo"])
        // 能用的默认字体是候补里第一个有的
        let first = ([EditorTextView.defaultFontName] + EditorTextView.fallbackFontNames).first { EditorTextView.isFontInstalled($0) }
        XCTAssertEqual(EditorTextView.availableDefaultFontName, first)
        XCTAssertTrue(EditorTextView.isFontInstalled("Menlo-Regular"))
        XCTAssertFalse(EditorTextView.isFontInstalled("NoSuchFont-Regular"))
    }

    /// 下载好的字体算“装好了”（下载后 App 换成默认字体）
    func testDownloadedFontIsInstalled() throws {
        _ = try ensureDefaultFont()
        XCTAssertTrue(EditorTextView.isFontInstalled(EditorTextView.defaultFontName))
        XCTAssertTrue(DefaultFontDownloader.isDefaultFontAvailable)
    }

    /// 字体的宽度：英文一个字正好是汉字・假名的一半，所有英文字一样宽
    func testDefaultFontHalfWidthIsHalfOfKanji() throws {
        let font = try ensureDefaultFont()
        func advance(_ s: String) -> CGFloat {
            NSAttributedString(string: s, attributes: [.font: font]).size().width
        }
        let m = advance("M")
        XCTAssertEqual(advance("i"), m, accuracy: 0.01)
        XCTAssertEqual(advance("国"), 2 * m, accuracy: 0.05)
        XCTAssertEqual(advance("あ"), 2 * m, accuracy: 0.05)
        XCTAssertEqual(advance("ア"), 2 * m, accuracy: 0.05)
        XCTAssertEqual(advance("申哲"), 4 * m, accuracy: 0.1)
    }

    /// 下载好时，没选过字体的话所有窗口换成默认字体
    func testDefaultFontUsedWhenAvailable() throws {
        _ = try ensureDefaultFont()
        EditorTextView.resetFont()
        XCTAssertFalse(EditorTextView.hasUserFont)
        XCTAssertEqual(EditorTextView.fontName, EditorTextView.defaultFontName)
        XCTAssertEqual(EditorTextView.currentFont.fontName, EditorTextView.defaultFontName)
        // 选过字体时不换
        let menlo = try XCTUnwrap(NSFont(name: "Menlo", size: 13))
        EditorTextView.setFont(menlo)
        XCTAssertTrue(EditorTextView.hasUserFont)
        EditorTextView.applyDefaultFont()
        XCTAssertEqual(EditorTextView.fontName, menlo.fontName)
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
