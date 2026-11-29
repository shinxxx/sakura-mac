// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge
import XCTest

/// 中文・日文的输入、贴付、显示、保存（计划第 50 步，项目负责人 2026-11-29 的要求）。
///
/// 按日文（ローマ字入力）、中文（简体拼音）输入法的调用顺序直接调用 NSTextInputClient 的方法
/// （未确定文字 → 转换 → 文节 → 确定），再从剪贴板贴付中日文混合的文字，然后：
/// - 显示：画出来的每个汉字、假名都有笔画，而且各不相同（不是缺字的方框），全角占半角的 2 倍宽
/// - 保存：UTF-8、UTF-16LE、Shift_JIS、EUC-JP、GBK（936）、GB18030、Big5（950）的字节与 Windows 相同，重新打开文字不变
/// 真的输入法（候选窗口、确定）由界面测试 testJapaneseInputMethod / testChineseInputMethod 在用户的 Mac 上确认。
final class CJKInputTests: XCTestCase {
    private var workDir: URL!
    private var document: SakuraDocument!
    private var view: EditorTextView!
    private let notFound = NSRange(location: NSNotFound, length: 0)

    override func setUpWithError() throws {
        _ = TestCore.home
        _ = NSApplication.shared
        workDir = TestCore.home.appendingPathComponent("cjk-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: workDir, withIntermediateDirectories: true)
        let url = workDir.appendingPathComponent("cjk.txt")
        try Data().write(to: url)
        document = try SakuraDocument(contentsOf: url, ofType: "public.plain-text")
        document.makeWindowControllers()
        let controller = try XCTUnwrap(document.windowControllers.first as? EditorWindowController)
        view = controller.textView
        view.pasteboard = NSPasteboard(name: NSPasteboard.Name("jp.sakura-editor.cjk-tests.\(UUID().uuidString)"))
        controller.window?.makeFirstResponder(view)
    }

    override func tearDown() {
        view?.pasteboard.releaseGlobally()
        document?.windowControllers.forEach { $0.window?.orderOut(nil); document.removeWindowController($0) }
        document = nil
        view = nil
        try? FileManager.default.removeItem(at: workDir)
    }

    private var text: String { view.document.text }

    /// 光标处的 UTF-16 下标（输入法用的位置）
    private var caretIndex: Int { view.selectedRange().location }

    // MARK: - 输入法的调用顺序

    /// 日文：nihongo → にほんご（未确定）→ 日本語（转换）→ 确定。输入中不进文档，确定后一次撤销回到输入前
    private func typeJapanese() {
        let start = caretIndex
        for (i, kana) in ["に", "にほ", "にほん", "にほんご"].enumerated() {
            view.setMarkedText(kana, selectedRange: NSRange(location: kana.utf16.count, length: 0), replacementRange: notFound)
            XCTAssertEqual(view.markedRange(), NSRange(location: start, length: kana.utf16.count), "第 \(i + 1) 个假名")
        }
        XCTAssertEqual(text, "", "未确定文字不进文档")
        // 空格：转换。「日本語」一个文节，整个选中
        let converted = NSMutableAttributedString(string: "日本語")
        converted.addAttribute(.markedClauseSegment, value: 0, range: NSRange(location: 0, length: 3))
        view.setMarkedText(converted, selectedRange: NSRange(location: 0, length: 3), replacementRange: notFound)
        XCTAssertEqual(view.markedRange(), NSRange(location: start, length: 3))
        XCTAssertEqual(view.attributedSubstring(forProposedRange: NSRange(location: start, length: 3), actualRange: nil)?.string, "日本語")
        // 回车：确定
        view.insertText("日本語", replacementRange: notFound)
        XCTAssertFalse(view.hasMarkedText())
    }

    /// 日文的长句：两个文节（今日は｜いい天気です），用左右键换文节后确定
    private func typeJapaneseSentence() {
        let sentence = NSMutableAttributedString(string: "今日はいい天気です")
        sentence.addAttribute(.markedClauseSegment, value: 0, range: NSRange(location: 0, length: 3))
        sentence.addAttribute(.markedClauseSegment, value: 1, range: NSRange(location: 3, length: 6))
        view.setMarkedText("きょうはいいてんきです", selectedRange: NSRange(location: 11, length: 0), replacementRange: notFound)
        view.setMarkedText(sentence, selectedRange: NSRange(location: 0, length: 3), replacementRange: notFound)
        view.setMarkedText(sentence, selectedRange: NSRange(location: 3, length: 6), replacementRange: notFound)
        XCTAssertEqual(view.markedRange().length, 9)
        view.insertText("今日はいい天気です", replacementRange: notFound)
    }

    /// 中文（简体拼音）：zhongwen → 拼音带空格显示（未确定）→ 选第一个候选「中文」确定
    private func typeChinese() {
        let start = caretIndex
        for pinyin in ["z", "zh", "zho", "zhon", "zhong", "zhong w", "zhong we", "zhong wen"] {
            view.setMarkedText(pinyin, selectedRange: NSRange(location: pinyin.utf16.count, length: 0), replacementRange: notFound)
        }
        XCTAssertEqual(view.markedRange(), NSRange(location: start, length: 9))
        view.insertText("中文", replacementRange: notFound)
        XCTAssertFalse(view.hasMarkedText())
        // 输入中按 Esc：取消（未确定文字删光），文档不变
        let before = text
        view.setMarkedText("ce shi", selectedRange: NSRange(location: 6, length: 0), replacementRange: notFound)
        view.setMarkedText("", selectedRange: NSRange(location: 0, length: 0), replacementRange: notFound)
        XCTAssertFalse(view.hasMarkedText())
        XCTAssertEqual(text, before, "Esc 取消")
    }

    /// 贴付：剪贴板上中日文混合的文字（含繁体字、全角记号、补充平面的汉字「𠮷」）
    private static let pasted = "繁體中文・简体中文、ひらがな・カタカナ（全角）𠮷"

    private func paste() {
        view.pasteboard.clearContents()
        view.pasteboard.setString(Self.pasted, forType: .string)
        view.paste(nil)
    }

    // MARK: - 测试

    func testInputPasteAndUndo() {
        typeJapanese()
        XCTAssertEqual(text, "日本語")
        view.insertNewline(nil)
        typeChinese()
        view.insertNewline(nil)
        typeJapaneseSentence()
        view.insertNewline(nil)
        paste()
        XCTAssertEqual(lines, ["日本語", "中文", "今日はいい天気です", Self.pasted])
        XCTAssertEqual(view.caret.line, 3, "光标在贴付的文字后面")
        XCTAssertEqual(view.caret.column, (Self.pasted as NSString).length)
        // 撤销：贴付、换行、长句……每次确定是一步
        XCTAssertEqual(view.document.undo(), .success)
        XCTAssertEqual(lines, ["日本語", "中文", "今日はいい天気です", ""])
        XCTAssertEqual(view.document.undo(), .success)
        XCTAssertEqual(view.document.undo(), .success)
        XCTAssertEqual(lines, ["日本語", "中文", ""])
    }

    private var lines: [String] {
        text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
    }

    /// 显示：每个字都画出了笔画，各不相同（缺字时会画出同样的方框）；全角字占 2 个半角的宽度
    func testCJKTextIsDrawn() throws {
        typeJapanese()
        typeChinese()
        paste()
        let all = "日本語中文" + Self.pasted
        XCTAssertEqual(text, all)
        let image = try XCTUnwrap(render())
        var patterns: [String: [Bool]] = [:]
        let ns = all as NSString
        var index = 0
        var previousMaxX = -CGFloat.greatestFiniteMagnitude
        while index < ns.length {
            let range = ns.rangeOfComposedCharacterSequence(at: index)
            index = NSMaxRange(range)
            let char = ns.substring(with: range)
            let rect = rectInView(range)
            // 全角比半角宽（补充平面的「𠮷」用别的字体，宽度是那个字体的宽度，约 1.6 倍）
            XCTAssertGreaterThan(rect.width, view.charWidth * 1.5, "全角「\(char)」的宽度")
            XCTAssertGreaterThanOrEqual(rect.minX, previousMaxX - 0.5, "「\(char)」不和前一个字重叠")
            previousMaxX = rect.maxX
            // 上下各去掉 2 点（光标行的下划线不算）。「・」「、」这样的小记号也至少有几个点
            let pattern = image.ink(in: rect.insetBy(dx: 0, dy: 2))
            XCTAssertGreaterThan(pattern.filter { $0 }.count, "・、".contains(char) ? 2 : 10, "「\(char)」画出了笔画")
            patterns[char] = pattern
        }
        // 不同的字画出来不一样（缺字的方框都一样）
        let distinct = Set(patterns.values.map { $0.map { $0 ? "1" : "0" }.joined() })
        XCTAssertEqual(distinct.count, patterns.count, "每个字的形状各不相同")
    }

    /// 保存：各种编码的字节与 Windows 版相同，重新打开文字不变
    func testSaveInCJKEncodings() throws {
        typeJapanese()
        typeChinese()
        let saved = text
        XCTAssertEqual(saved, "日本語中文")
        // 期待值：Windows 的 WideCharToMultiByte 的结果（与 Windows 版保存的文件相同）
        let cases: [(name: String, encoding: EditorEncoding, bytes: [UInt8])] = [
            ("UTF-8", ECEncodingUTF8, Array("日本語中文".utf8)),
            ("UTF-16LE", ECEncodingUTF16LE, Array("日本語中文".data(using: .utf16LittleEndian)!)),
            ("Shift_JIS", ECEncodingSJIS, [0x93, 0xFA, 0x96, 0x7B, 0x8C, 0xEA, 0x92, 0x86, 0x95, 0xB6]),
            ("EUC-JP", ECEncodingEUC, [0xC6, 0xFC, 0xCB, 0xDC, 0xB8, 0xEC, 0xC3, 0xE6, 0xCA, 0xB8]),
            ("GBK (936)", 936, [0xC8, 0xD5, 0xB1, 0xBE, 0xD5, 0x5A, 0xD6, 0xD0, 0xCE, 0xC4]),
            ("GB18030", 54936, [0xC8, 0xD5, 0xB1, 0xBE, 0xD5, 0x5A, 0xD6, 0xD0, 0xCE, 0xC4]),
            ("Big5 (950)", 950, [0xA4, 0xE9, 0xA5, 0xBB, 0xBB, 0x79, 0xA4, 0xA4, 0xA4, 0xE5]),
        ]
        for c in cases {
            let url = workDir.appendingPathComponent("save-\(c.encoding).txt")
            document.nextSaveSettings = .init(encoding: c.encoding, bom: false, eol: .none)
            try document.writeSafely(to: url, ofType: "public.plain-text", for: .saveAsOperation)
            document.nextSaveSettings = nil
            XCTAssertEqual(Array(try Data(contentsOf: url)), c.bytes, c.name)
            // 打开时指定这个编码（短的文字自动识别可能认错），文字不变
            SakuraDocument.requestedEncodings[SakuraDocument.encodingKey(url)] = c.encoding
            let reopened = try SakuraDocument(contentsOf: url, ofType: "public.plain-text")
            SakuraDocument.requestedEncodings.removeAll()
            XCTAssertEqual(reopened.editor.text, saved, c.name)
            XCTAssertFalse(reopened.lostSomeOnLoad, c.name)
        }
        // 贴付的文字（含补充平面的「𠮷」）：GB18030 用 4 字节表示，UTF-8 保存后自动识别打开也不变
        paste()
        let gb = workDir.appendingPathComponent("pasted-gb18030.txt")
        document.nextSaveSettings = .init(encoding: 54936, bom: false, eol: .none)
        try document.writeSafely(to: gb, ofType: "public.plain-text", for: .saveAsOperation)
        document.nextSaveSettings = nil
        // Python 的 "日本語中文繁體中文・简体中文、ひらがな・カタカナ（全角）𠮷".encode("gb18030")
        XCTAssertEqual(try Data(contentsOf: gb).map { String(format: "%02x", $0) }.joined(),
                       "c8d5b1bed55ad6d0cec4" + "b7b1f377d6d0cec48139a739bcf2cce5d6d0cec4a1a2a4d2a4e9a4aca4ca8139a739a5aba5bfa5aba5caa3a8c8abbdc7a3a99534b235")
        let url = workDir.appendingPathComponent("pasted.txt")
        document.nextSaveSettings = .init(encoding: ECEncodingUTF8, bom: false, eol: .none)
        try document.writeSafely(to: url, ofType: "public.plain-text", for: .saveAsOperation)
        document.nextSaveSettings = nil
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), saved + Self.pasted)
        let reopened = try SakuraDocument(contentsOf: url, ofType: "public.plain-text")
        XCTAssertEqual(reopened.editor.encoding, ECEncodingUTF8)
        XCTAssertEqual(reopened.editor.text, saved + Self.pasted)
    }

    // MARK: - 绘制

    /// 文字范围在视图里的位置（firstRect 是屏幕坐标）
    private func rectInView(_ range: NSRange) -> NSRect {
        let screen = view.firstRect(forCharacterRange: range, actualRange: nil)
        guard let window = view.window else { return .zero }
        return view.convert(window.convertFromScreen(screen), from: nil)
    }

    private func render() -> InkImage? {
        let width = Int(view.bounds.width), height = Int(view.bounds.height)
        guard width > 0, height > 0, let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        view.displayIgnoringOpacity(view.bounds, in: NSGraphicsContext(cgContext: context, flipped: false))
        guard let data = context.data else { return nil }
        return InkImage(bytes: Array(UnsafeBufferPointer(start: data.assumingMemoryBound(to: UInt8.self),
                                                         count: context.bytesPerRow * height)),
                        width: width, height: height, bytesPerRow: context.bytesPerRow, flipped: view.isFlipped,
                        background: view.color(.text).back)
    }
}

/// 画好的位图里「有墨的地方」（与背景色差得多的像素）
private struct InkImage {
    let bytes: [UInt8]
    let width: Int
    let height: Int
    let bytesPerRow: Int
    let flipped: Bool
    let background: UInt32

    /// 范围里每个像素是否有墨（用来比较形状）
    func ink(in rect: NSRect) -> [Bool] {
        var result: [Bool] = []
        let br = Int((background >> 16) & 0xFF), bg = Int((background >> 8) & 0xFF), bb = Int(background & 0xFF)
        for vy in Int(rect.minY.rounded()) ..< Int(rect.maxY.rounded()) {
            // 位图的第 0 行是图的上端：翻转的视图的 y 原样用
            let y = flipped ? vy : height - 1 - vy
            guard y >= 0, y < height else { continue }
            for x in Int(rect.minX.rounded()) ..< Int(rect.maxX.rounded()) where x >= 0 && x < width {
                let o = y * bytesPerRow + x * 4
                let diff = abs(Int(bytes[o]) - br) + abs(Int(bytes[o + 1]) - bg) + abs(Int(bytes[o + 2]) - bb)
                result.append(diff > 200)
            }
        }
        return result
    }
}
