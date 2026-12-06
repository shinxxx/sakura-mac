// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge
import XCTest

/// 第 70 步：編集画面の差異（差異表 36〜40）。指定桁縦線・折り返し桁縦線・ノート線・[EOF] より下の行の背景・
/// カーソル位置縦線・ミニマップの表示範囲。原版の絵との対照は CI の compare69-mac（display・shots の截图）
final class Step70DisplayTests: XCTestCase {
    private var window: NSWindow!
    private var view: EditorTextView!
    private var overrides: [(section: String, key: String, original: String?)] = []

    override func setUpWithError() throws {
        _ = TestCore.home
        _ = NSApplication.shared
        let document = try XCTUnwrap(EditorDocument())
        window = NSWindow(contentRect: NSRect(x: 200, y: 200, width: 600, height: 400),
                          styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
        view = EditorTextView(document: document)
        scrollView.documentView = view
        window.contentView = scrollView
        view.contentDidChange()
    }

    override func tearDown() {
        for o in overrides.reversed() {
            if let original = o.original { _ = EditorCore.setCommonSetting(original, section: o.section, key: o.key) }
        }
        if !overrides.isEmpty { _ = view.document.applyTypeSettingChange(view.document.typeIndex) }
        overrides = []
        window.close()
        window = nil
        view = nil
    }

    /// タイプ別設定の値を変える（tearDown で戻す）
    private func setType(_ key: String, _ value: String) {
        let section = "Types(\(view.document.typeIndex))"
        overrides.append((section, key, EditorCore.commonSetting(section: section, key: key)))
        _ = EditorCore.setCommonSetting(value, section: section, key: key)
        _ = view.document.applyTypeSettingChange(view.document.typeIndex)
        view.typeSettingsReloaded()
    }

    private func load(_ text: String) {
        XCTAssertEqual(view.document.insert(text, at: EditorPosition(line: 0, column: 0)), .success)
        view.contentDidChange()
        view.setCaret(EditorPosition(line: 0, column: 0))
    }

    /// 視図の絵（0xRRGGBB の配列。1 点 = 1 画素）
    private struct Bitmap {
        let width: Int, height: Int
        let pixels: [UInt32]
        func at(_ x: CGFloat, _ y: CGFloat) -> UInt32 {
            let ix = min(max(0, Int(x)), width - 1), iy = min(max(0, Int(y)), height - 1)
            return pixels[iy * width + ix]
        }
    }

    private func render(_ target: NSView? = nil) -> Bitmap {
        let v = target ?? view!
        let width = Int(v.bounds.width), height = Int(v.bounds.height)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            return Bitmap(width: 1, height: 1, pixels: [0xDEAD])
        }
        v.displayIgnoringOpacity(v.bounds, in: NSGraphicsContext(cgContext: context, flipped: false))
        let bytes = context.data!.assumingMemoryBound(to: UInt8.self)
        var pixels = [UInt32](repeating: 0, count: width * height)
        for y in 0..<height {
            for x in 0..<width {
                let o = y * context.bytesPerRow + x * 4
                pixels[y * width + x] = (UInt32(bytes[o]) << 16) | (UInt32(bytes[o + 1]) << 8) | UInt32(bytes[o + 2])
            }
        }
        return Bitmap(width: width, height: height, pixels: pixels)
    }

    // MARK: - 差異表 36：指定桁縦線

    func testVerticalLineColumns() {
        XCTAssertEqual(EditorTextView.verticalLineColumns([20], wrapColumns: 80), [20])
        XCTAssertEqual(EditorTextView.verticalLineColumns([-10, 40, 10], wrapColumns: 80), [10, 20, 30, 40], "−開始・終了・間隔の繰り返し")
        XCTAssertEqual(EditorTextView.verticalLineColumns([-10, 40, 10], wrapColumns: 25), [10, 20], "折り返し桁より右は引かない")
        XCTAssertEqual(EditorTextView.verticalLineColumns([-10, 5, 1], wrapColumns: 80), [], "終了が開始より前なら引かない")
        XCTAssertEqual(EditorTextView.verticalLineColumns([5, -10, 30, 10, 3], wrapColumns: 80), [5, 10, 20, 30, 3])
        XCTAssertEqual(EditorTextView.verticalLineColumns([100], wrapColumns: 80), [])
    }

    func testVerticalLineReachesWindowBottom() throws {
        load("abc\n")
        setType("C[VER]", "1,0,0000ff,f0fbff,0")	// 赤（ini は BGR）
        setType("nVertLineIdx1", "5")
        setType("nVertLineIdx2", "0")
        XCTAssertEqual(view.settings.verticalLines.map { $0.intValue }, [5])
        let bitmap = render()
        let x = view.textOriginX + 4 * view.charWidth - 1	// 5 桁目の左 − 1（nVertLineOffset = −1）
        let bottom = view.bounds.height - 10
        XCTAssertGreaterThan(bottom, view.lineTop(5), "[EOF] より下も見えている")
        XCTAssertEqual(bitmap.at(x, view.lineTop(0) + 3), 0xFF0000, "文字のある行")
        XCTAssertEqual(bitmap.at(x, bottom), 0xFF0000, "窓口の下まで")
        XCTAssertNotEqual(bitmap.at(x + 2, bottom), 0xFF0000)
    }

    // MARK: - 差異表 37：折り返し桁縦線

    func testWrapLineAtWrapColumn() {
        load("abcdefghijklmnopqrstuvwxyz\n")
        _ = view.document.setWrap(.settingWidth, columns: 10)
        view.typeSettingsReloaded()
        XCTAssertEqual(view.settings.wrapColumns, 10)
        let wrap = view.color(.wrapMark)
        XCTAssertTrue(wrap.display, "「折り返し記号」は原版の既定で表示")
        let bitmap = render()
        let x = view.textOriginX + 10 * view.charWidth
        XCTAssertEqual(bitmap.at(x, view.bounds.height - 10), wrap.text, "折り返し桁に「折り返し記号」の色で、窓口の下まで")
        XCTAssertEqual(bitmap.at(x, view.lineTop(0) + 3), wrap.text)
    }

    // MARK: - 差異表 38：ノート線、[EOF] より下の奇数行の背景

    func testNoteLineAndEvenRowsBelowText() {
        load("a\nb\n")
        setType("C[NOT]", "1,0,00ff00,f0fbff,0")	// 緑
        setType("C[EBK]", "1,0,000000,f3f3f3,0")
        let bitmap = render()
        let h = view.lineHeight
        for r in [1, 8, 9] {	// 0 行目はカーソル行アンダーラインと重なる
            let y = view.lineTop(r) + h - 1	// 行の上端 + オフセット 0 − 1 = 前の行の最後の点
            XCTAssertEqual(bitmap.at(view.textOriginX + 20, y), 0x00FF00, "ノート線 \(r)")
        }
        XCTAssertEqual(bitmap.at(2, view.lineTop(8) + h - 1), 0x00FF00, "文書の行がない所は行番号の所も")
        XCTAssertEqual(bitmap.at(view.textOriginX + 20, view.lineTop(7) + 3), 0xF3F3F3, "[EOF] より下の奇数行の背景")
        XCTAssertEqual(bitmap.at(2, view.lineTop(7) + 3), 0xF3F3F3, "行番号の所も行の背景")
        XCTAssertEqual(bitmap.at(view.textOriginX + 20, view.lineTop(8) + 3), view.color(.text).back)
    }

    // MARK: - 差異表 39：カーソル位置縦線は 0 桁目では引かない

    func testCursorColumnLineHiddenAtColumnZero() {
        load("abc\n")
        setType("C[CVL]", "1,0,ff0000,f0fbff,0")	// 青
        window.makeFirstResponder(view)
        view.setCaret(EditorPosition(line: 0, column: 0))
        var bitmap = render()
        let bottom = view.bounds.height - 10
        for dx in -2...1 {
            XCTAssertNotEqual(bitmap.at(view.textOriginX + CGFloat(dx), bottom), 0x0000FF, "0 桁目（原版 IsDrawCursorVLinePos）")
        }
        view.setCaret(EditorPosition(line: 0, column: 2))
        bitmap = render()
        XCTAssertEqual(bitmap.at(view.caretRect.minX - 1, bottom), 0x0000FF, "キャレットの左")
    }

    // MARK: - 差異表 40：ミニマップの表示範囲は画面の高さ分

    func testMiniMapPageViewCoversBelowText() {
        load("a\nb\n")
        let renderer = EditorTextView(document: view.document)
        renderer.miniMapPageRows = { 0..<10 }
        renderer.frame = NSRect(x: 0, y: 0, width: 200, height: 400)
        renderer.contentDidChange()
        let page = renderer.color(.pageView)
        XCTAssertTrue(page.display)
        let width = 200, height = 400
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
        renderer.drawMiniMap(renderer.bounds, context: context)
        NSGraphicsContext.restoreGraphicsState()
        let bytes = context.data!.assumingMemoryBound(to: UInt8.self)
        func at(_ x: CGFloat, _ y: CGFloat) -> UInt32 {
            let o = Int(y) * context.bytesPerRow + Int(x) * 4
            return (UInt32(bytes[o]) << 16) | (UInt32(bytes[o + 1]) << 8) | UInt32(bytes[o + 2])
        }
        XCTAssertLessThan(renderer.lineTop(13), CGFloat(height))
        XCTAssertEqual(at(100, renderer.lineTop(8) + 3), page.back, "[EOF] より下も表示範囲の色")
        XCTAssertEqual(at(100, renderer.lineTop(12) + 3), renderer.color(.text).back, "表示範囲の外")
    }
}

/// 第 70 步：ステータスバーを隠したときのメニューバーの右端（差異表 41）、記録中の REC（差異表 42）
final class Step70WindowBarTests: XCTestCase {
    private var documents: [SakuraDocument] = []
    private var saved: [String: String] = [:]
    private static let keys = ["bDispSTATUSBAR", "bDispTOOLBAR"]

    override func setUpWithError() throws {
        _ = TestCore.home
        _ = NSApplication.shared
        for key in Self.keys { saved[key] = EditorCore.commonSetting(section: "Common", key: key) ?? "" }
        WindowMenuBarSettings.isOn = true
    }

    override func tearDown() {
        if KeyMacroRecorder.shared.isRecording { KeyMacroRecorder.shared.stop() }
        for document in documents { document.close() }
        documents = []
        _ = EditorCore.setCommonSettings(saved, section: "Common")
        NotificationCenter.default.post(name: WindowBarSettings.didChangeNotification, object: nil)
    }

    private func untitled(statusBar: Bool) throws -> EditorWindowController {
        _ = EditorCore.setCommonSettings(["bDispSTATUSBAR": statusBar ? "1" : "0", "bDispTOOLBAR": "1"], section: "Common")
        let document = SakuraDocument()
        document.makeWindowControllers()
        documents.append(document)
        return try XCTUnwrap(document.editorWindowController)
    }

    func testMenuBarText() {
        // 原版 2.4.3 の画面：「UTF-8(CRLF)[U+002F]     1:1   」（30 文字）
        let text = StatusBarText.menuBarText(codeName: "UTF-8", eol: "CRLF", caretChar: "U+002F", line: 1, column: 1)
        XCTAssertEqual(text, "UTF-8(CRLF)[U+002F]     1:1   ")
        XCTAssertEqual(text.count, 30)
        XCTAssertEqual(StatusBarText.menuBarText(codeName: "SJIS#", eol: "LF", caretChar: "", line: 12, column: 345),
                       "SJIS#(LF)" + String(repeating: " ", count: 14) + "12:345 ", "文字がないときは括弧もなし")
        XCTAssertEqual(StatusBarText.menuBarText(codeName: "UTF-8#", eol: "CRLF", caretChar: "U+1F600", line: 99999, column: 99999),
                       "UTF-8#(CRLF)[U+1F600]99999:99999", "足りないときは右に伸びる")
    }

    func testCaretInfoInMenuBarWhenStatusBarHidden() throws {
        let hidden = try untitled(statusBar: false)
        XCTAssertNil(hidden.statusBar)
        let bar = try XCTUnwrap(hidden.menuBarView)
        hidden.textView.insertText("/a", replacementRange: NSRange(location: NSNotFound, length: 0))
        hidden.textView.setCaret(EditorPosition(line: 0, column: 0))
        hidden.updateWindowBars()
        XCTAssertTrue(bar.caretInfo.hasSuffix("[U+002F]     1:1   "), bar.caretInfo)
        XCTAssertEqual(bar.caretInfo.count, 30)
        let rect = try XCTUnwrap(bar.caretInfoRect)
        XCTAssertLessThanOrEqual(rect.maxX, bar.bounds.maxX - 6, "右端")

        let shown = try untitled(statusBar: true)
        XCTAssertNotNil(shown.statusBar)
        XCTAssertEqual(shown.menuBarView?.caretInfo, "", "ステータスバーがあるときは出さない")
    }

    func testRecIsBoldWhileRecording() throws {
        let controller = try untitled(statusBar: true)
        let bar = try XCTUnwrap(controller.statusBar)
        XCTAssertEqual(bar.text(.rec), "")
        KeyMacroRecorder.shared.start(in: controller.window)
        XCTAssertEqual(bar.text(.rec), "REC", "記録を始めたらすぐ（カーソルを動かさなくても）")
        XCTAssertTrue(bar.isRecording)
        KeyMacroRecorder.shared.stop()
        XCTAssertFalse(bar.isRecording)
    }
}
