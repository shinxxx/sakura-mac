// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge
import XCTest

/// 性能第 6 步：ミニマップは変わった行だけ描き直す。
/// 画面の模擬（RowRedrawTests と同じ考え方）：ミニマップ全体の大きさの位図に、App が描き直させた範囲だけ描いていき、
/// 操作のたびに「最初から全部描いたもの」と見えている範囲の全部の点を比べる。
final class MiniMapRedrawTests: XCTestCase {
    private static let settingKeys = ["bDispMiniMap", "nMiniMapWidth", "nMiniMapFontSize"]
    private var savedSettings: [String: String] = [:]
    private var controller: EditorWindowController!
    private var view: EditorTextView { controller.textView }
    private var map: MiniMapView!
    private var screen: CGContext!
    private var workDir: URL!
    private var paintCount = 0

    override func setUpWithError() throws {
        _ = TestCore.home
        _ = NSApplication.shared
        for key in Self.settingKeys {
            savedSettings[key] = EditorCore.commonSetting(section: "Common", key: key) ?? ""
        }
        _ = EditorCore.setCommonSetting("0", section: "Common", key: "bDispMiniMap")
        _ = EditorCore.setCommonSetting("150", section: "Common", key: "nMiniMapWidth")
        _ = EditorCore.setCommonSetting("-2", section: "Common", key: "nMiniMapFontSize")
        MiniMapSettings.forget()
        workDir = FileManager.default.temporaryDirectory.appendingPathComponent("minimap-redraw-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: workDir, withIntermediateDirectories: true)
        MiniMapView.partialRedrawEnabled = true
    }

    override func tearDown() {
        controller?.window?.orderOut(nil)
        controller = nil
        map = nil
        screen = nil
        MiniMapView.partialRedrawEnabled = true
        for (key, value) in savedSettings {
            _ = EditorCore.setCommonSetting(value, section: "Common", key: key)
        }
        MiniMapSettings.forget()
        try? FileManager.default.removeItem(at: workDir)
    }

    private static let text: String = {
        var lines: [String] = ["#include <stdio.h>", "", "/* 最初のコメント", " * 二行目 the quick brown fox", " */"]
        for i in 0..<45 {
            lines.append("static int calc\(i)(int value, const char* name)\t// 計算 \(i)")
            lines.append("{")
            lines.append("\tint result = value * \(i) + 42;\t/* 結果 */")
            lines.append("\tif (result > 1000 && name[0] != 'x') { result -= (int)sizeof(name); }")
            lines.append("\tprintf(\"result = %d, 名前 = %s\\n\", result, name);\u{3000}// 全角空白")
            lines.append("\treturn result;")
            lines.append("}")
            lines.append("")
        }
        return lines.joined(separator: "\r\n") + "\r\n"
    }()

    private func open() throws {
        let url = workDir.appendingPathComponent("map.cpp")
        try Data(Self.text.utf8).write(to: url)
        let document = try XCTUnwrap(EditorDocument())
        XCTAssertEqual(document.open(path: url.path), .success)
        controller = EditorWindowController(document: document)
        controller.window?.setFrame(NSRect(x: 100, y: 100, width: 800, height: 600), display: false)
        controller.window?.contentView?.layoutSubtreeIfNeeded()
        view.pasteboard = NSPasteboard(name: NSPasteboard.Name("minimap-redraw-tests-\(UUID().uuidString)"))
        view.contentDidChange()
        XCTAssertTrue(CommandTable.perform(31104, from: controller.textView))
        map = try XCTUnwrap(controller.paneArea.miniMap?.mapView, "ミニマップ")
        controller.window?.contentView?.layoutSubtreeIfNeeded()
        controller.window?.makeFirstResponder(view)
        map.partialRectsLog = []
        resetScreen()
    }

    // MARK: - 画面の模擬

    /// 位図の高さは決まった値（ミニマップの高さより大きい）：行が増減してミニマップの高さが変わっても、
    /// 同じ行は位図の同じ所に、同じ変換で描かれる（高さに合わせて位図を作り直すと、上下を返す変換の平行移動が変わり、
    /// 字形の位置の端数が浮動小数の誤差の分だけ違って、点の途中にかかる字の濃さがわずかに変わることがあった）
    private static let screenHeight = 2048

    private func makeContext() -> CGContext {
        let width = max(1, Int(map.bounds.width.rounded(.up))), height = Self.screenHeight
        XCTAssertLessThanOrEqual(map.bounds.height, CGFloat(height))
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)
        return context
    }

    private func paint(_ rects: [NSRect], into context: CGContext) {
        let pieces = rects.map { $0.intersection(map.bounds) }.filter { !$0.isEmpty }
        guard !pieces.isEmpty else { return }
        // AppKit は一块ずつ描かせることも、何块かまとめて 1 回で描かせることもある：交互に試す
        paintCount += 1
        if paintCount % 2 == 0 || pieces.count < 2 {
            for rect in pieces {
                context.saveGState()
                context.clip(to: rect)
                map.displayIgnoringOpacity(rect, in: NSGraphicsContext(cgContext: context, flipped: true))
                context.restoreGState()
            }
        } else {
            let box = pieces.dropFirst().reduce(pieces[0]) { $0.union($1) }
            context.saveGState()
            context.clip(to: pieces)
            map.drawRectsOverride = pieces
            map.displayIgnoringOpacity(box, in: NSGraphicsContext(cgContext: context, flipped: true))
            map.drawRectsOverride = nil
            context.restoreGState()
        }
    }

    private var fullCount = 0
    /// 直前の操作で描き直させた範囲
    private var lastRects: [NSRect] = []
    private var history: [String] = []

    private func resetScreen() {
        screen = makeContext()
        paint([map.bounds], into: screen)
        fullCount = map.fullInvalidationCount
        map.partialRectsLog = []
    }

    private func bytes(_ context: CGContext) -> [UInt8] {
        Array(UnsafeBufferPointer(start: context.data!.assumingMemoryBound(to: UInt8.self), count: context.bytesPerRow * context.height))
    }

    /// 操作のあと：App が描き直させた範囲だけ画面に描き、全部描いたものと比べる。部分的に描いたら true
    @discardableResult
    private func refreshAndCompare(_ what: String, file: StaticString = #filePath, line: UInt = #line) -> Bool {
        var partial = false
        if map.fullInvalidationCount != fullCount || screen.width != Int(map.bounds.width.rounded(.up)) {
            if screen.width != Int(map.bounds.width.rounded(.up)) { screen = makeContext() }
            paint([map.bounds], into: screen)
            fullCount = map.fullInvalidationCount
        } else {
            partial = true
            paint(map.partialRectsLog ?? [], into: screen)
        }
        lastRects = map.partialRectsLog ?? []
        history.append("\(what)\(partial ? "" : "(全部)"): " + lastRects.map { "\(Int($0.minY))-\(Int($0.maxY))" }.joined(separator: " "))
        map.partialRectsLog = []
        let reference = makeContext()
        MiniMapView.partialRedrawEnabled = false
        paint([map.bounds], into: reference)
        MiniMapView.partialRedrawEnabled = true
        // ミニマップの今の高さの分だけ比べる（位図の上から）
        let used = screen.bytesPerRow * min(Self.screenHeight, Int(map.bounds.height.rounded(.up)))
        let a = Array(bytes(screen).prefix(used)), b = Array(bytes(reference).prefix(used))
        var different = 0, firstY = -1
        var points: [String] = []
        if a.count == b.count {
            let stride = screen.bytesPerRow
            for i in Swift.stride(from: 0, to: a.count, by: 4) where a[i] != b[i] || a[i + 1] != b[i + 1] || a[i + 2] != b[i + 2] {
                different += 1
                if firstY < 0 { firstY = i / stride }
                if points.count < 8 { points.append("(\((i % stride) / 4),\(i / stride)) \(a[i]),\(a[i+1]),\(a[i+2])→\(b[i]),\(b[i+1]),\(b[i+2])") }
            }
        } else {
            different = -1
        }
        XCTAssertEqual(different, 0, "\(what)：全部描いたものと違う点（最初は y = \(firstY)、高さ \(map.bounds.height)、行 \(map.renderer.displayLineCount)、描き直し \(lastRects.map { "\($0.minY)-\($0.maxY)" })、点 \(points)、履歴 \(history.suffix(6))、見える範囲 \(map.visibleRect.minY)-\(map.visibleRect.maxY)、表示範囲 \(String(describing: map.renderer.miniMapPageRows?()))、キャレット \(view.caretRowAndIndex.row)）", file: file, line: line)
        if different != 0 { resetScreen() }
        return partial
    }

    // MARK: - テスト

    /// 編集画面のスクロール：表示範囲の色が変わる行だけ描き直す
    func testScrollingMainViewRedrawsOnlyPageRangeEdges() throws {
        try open()
        XCTAssertTrue(view.color(.pageView).display, "表示範囲の色")
        for (name, action) in [("1 行下", { self.view.scrollLineDown(nil) }), ("1 行下", { self.view.scrollLineDown(nil) }),
                               ("1 頁下", { self.view.pageDown(nil) }), ("1 行上", { self.view.scrollLineUp(nil) }),
                               ("1 頁上", { self.view.pageUp(nil) })] as [(String, () -> Void)] {
            action()
            XCTAssertTrue(refreshAndCompare(name), "\(name)：全部は描き直さない")
            let visibleRects = lastRects.filter { $0.intersects(map.visibleRect) }
            XCTAssertFalse(visibleRects.isEmpty, name)
            XCTAssertLessThan(visibleRects.reduce(0) { $0 + $1.height }, map.visibleRect.height / 2, "\(name)：描き直すのは一部")
        }
        // 遠くへ飛ぶ
        view.moveToEndOfDocument(nil)
        refreshAndCompare("文書の最後")
        view.moveToBeginningOfDocument(nil)
        refreshAndCompare("文書の最初")
    }

    /// 打字：変わった行だけ。コメントの始まり（後ろの行の色が変わる）・改行（行が増える）も全部描いたものと同じ
    func testTypingRedrawsOnlyChangedRows() throws {
        try open()
        view.setCaret(EditorPosition(line: 10, column: 3))
        refreshAndCompare("光标")
        view.insertText("x", replacementRange: NSRange(location: NSNotFound, length: 0))
        XCTAssertTrue(refreshAndCompare("打字"), "打字：全部は描き直さない")
        let visibleRects = lastRects.filter { $0.intersects(map.visibleRect) }
        XCTAssertFalse(visibleRects.isEmpty)
        XCTAssertLessThan(visibleRects.reduce(0) { $0 + $1.height }, 40, "打字：その行の近くだけ")
        view.insertNewline(nil)
        refreshAndCompare("改行")
        view.insertText("/*", replacementRange: NSRange(location: NSNotFound, length: 0))
        refreshAndCompare("コメントの始まり")
        view.undo(nil)
        refreshAndCompare("元に戻す")
        view.deleteBackward(nil)
        refreshAndCompare("BackSpace（行が減る）")
    }

    /// いろいろな操作を続けて：毎回、全部描いたものと同じ
    func testScreenMatchesFullRedrawAfterEveryOperation() throws {
        try open()
        var state: UInt64 = 20261213
        func next(_ n: Int) -> Int {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return Int((state >> 33) % UInt64(n))
        }
        let typed = ["a", "x", " ", "(", "{", "\"", "/", "*", "日", "\u{3000}", "'"]
        let notFound = NSRange(location: NSNotFound, length: 0)
        var partial = 0, total = 0
        for step in 0..<200 {
            let name: String
            switch next(22) {
            case 0...4:
                let s = typed[next(typed.count)]
                name = "打字 \(s)"
                view.insertText(s, replacementRange: notFound)
            case 5: name = "改行"; view.insertNewline(nil)
            case 6: name = "TAB"; view.insertTab(nil)
            case 7: name = "BackSpace"; view.deleteBackward(nil)
            case 8: name = "Delete"; view.deleteForward(nil)
            case 9: name = "↑"; view.moveUp(nil)
            case 10, 11: name = "↓"; view.moveDown(nil)
            case 12: name = "元に戻す"; view.undo(nil)
            case 13: name = "やり直し"; view.redo(nil)
            case 14: name = "Shift+↓"; view.moveDownAndModifySelection(nil)
            case 15: name = "頁下"; view.pageDown(nil)
            case 16: name = "頁上"; view.pageUp(nil)
            case 17: name = "行スクロール下"; view.scrollLineDown(nil)
            case 18: name = "行スクロール上"; view.scrollLineUp(nil)
            case 19:
                name = "ミニマップのスクロール"
                controller.paneArea.miniMap?.scrollRows(CGFloat(next(60) - 20))
            case 20:
                name = "遠くへ"
                view.setCaret(EditorPosition(line: next(view.document.lineCount), column: 0))
            default:
                name = "行を切り取る"
                view.moveDownAndModifySelection(nil)
                view.cut(nil)
            }
            total += 1
            if refreshAndCompare("\(step) \(name)") { partial += 1 }
        }
        XCTAssertGreaterThan(partial, total / 2, "ほとんどは一部だけ描き直す（\(partial) / \(total)）")
    }

    /// 設定（色）が変わったら全部描き直す
    /// 性能第 8 步：ミニマップの三つの設定は実行ループの一回りに一度だけ読む（1 行ごとに読まない）。
    /// 設定を変えたらその場で新しい値になる。次の回りでは読み直す
    func testSettingsAreReadOncePerRunLoopTurn() throws {
        try open()
        MiniMapSettings.forget()
        let before = MiniMapSettings.readCountForTesting
        map.setNeedsDisplay(map.bounds)
        map.displayIfNeeded()
        refreshAndCompare("設定を覚えたまま")
        for _ in 0..<100 {
            XCTAssertEqual(MiniMapSettings.fontSize, 2)
            XCTAssertEqual(MiniMapSettings.width, 150)
            XCTAssertEqual(MiniMapSettings.quality, 3)
        }
        XCTAssertEqual(MiniMapSettings.readCountForTesting, before + 1)
        // 変えたらすぐ新しい値
        XCTAssertTrue(Ini.common.set("nMiniMapFontSize", "-4"))
        XCTAssertEqual(MiniMapSettings.fontSize, 4)
        XCTAssertEqual(MiniMapSettings.readCountForTesting, before + 2)
        XCTAssertTrue(Ini.common.set("nMiniMapFontSize", "-2"))
        XCTAssertEqual(MiniMapSettings.fontSize, 2)
        // 共通設定の変更の通知でも忘れる
        // （通知を受けた画面がその場で読み直すこともあるので、回数は「増えた」で見る）
        let beforeNotify = MiniMapSettings.readCountForTesting
        NotificationCenter.default.post(name: EditorTextView.commonSettingsDidChangeNotification, object: nil)
        XCTAssertEqual(MiniMapSettings.fontSize, 2)
        XCTAssertGreaterThan(MiniMapSettings.readCountForTesting, beforeNotify)
        // 次の回りでは読み直す（Ini を通さずに変えた場合もここで追いつく）
        _ = EditorCore.setCommonSetting("-3", section: "Common", key: "nMiniMapFontSize")
        // 覚えた値を忘れるのは主キューの次の番（CI の遅い機械では 0.05 秒では回ってこないことがあった）：
        // 新しい値になるまで待つ（最長 10 秒）
        let deadline = Date().addingTimeInterval(10)
        while MiniMapSettings.fontSize != 3 && Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        }
        XCTAssertEqual(MiniMapSettings.fontSize, 3)
    }

    func testSettingChangeRedrawsEverything() throws {
        try open()
        let before = map.fullInvalidationCount
        let override = TypeColorOverride(document: view.document, name: "TAB", value: "1,0,ff0000,fffbf0,0")
        defer { override.restore(view.document) }
        view.typeSettingsReloaded()
        XCTAssertGreaterThan(map.fullInvalidationCount, before)
        refreshAndCompare("TAB の色")
    }

    // MARK: - 真的窗口（图层）

    /// 高度变了以后，没有重画的行的图留在左上角不被拉伸（代码审查 2026-12-13）
    func testLayerKeepsOldContentsAtTopLeft() throws {
        try open()
        XCTAssertTrue(map.wantsLayer)
        XCTAssertTrue(map.isFlipped)
        XCTAssertEqual(map.layerContentsRedrawPolicy, .onSetNeedsDisplay)
        XCTAssertEqual(map.layerContentsPlacement, .topLeft)
    }

    /// 屏幕上这个窗口里ミニマップ看得见的部分（系统合成后的图。拿不到时 nil）
    private func captureMap() -> [UInt8]? {
        typealias Capture = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        guard let window = controller.window, let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage"),
              let primary = NSScreen.screens.first else { return nil }
        let capture = unsafeBitCast(symbol, to: Capture.self)
        let onScreen = window.convertToScreen(map.convert(map.visibleRect, to: nil))
        let rect = CGRect(x: onScreen.minX, y: primary.frame.maxY - onScreen.maxY, width: onScreen.width, height: onScreen.height)
        // 只要这个窗口（kCGWindowListOptionIncludingWindow = 8），不带阴影（kCGWindowImageBoundsIgnoreFraming = 1），按点的大小（NominalResolution = 16）
        guard let image = capture(rect, 8, UInt32(window.windowNumber), 1 | 16)?.takeRetainedValue(), image.width > 1, image.height > 1,
              let context = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let data = context.data else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return Array(UnsafeBufferPointer(start: data.assumingMemoryBound(to: UInt8.self), count: image.width * image.height * 4))
    }

    private func settleOnScreen() {
        controller.window?.displayIfNeeded()
        CATransaction.flush()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.25))
    }

    /// 真的窗口：回车、删行（ミニマップ的高度变了）以后只重画变了的行，屏幕上的ミニマップ和整个重画的一样。
    /// 画进位图的测试看不出图层的缩放，所以在屏幕上比
    func testRealWindowMatchesFullRedrawAfterHeightChange() throws {
        try open()
        controller.window?.orderFrontRegardless()
        settleOnScreen()
        XCTAssertGreaterThan(map.frame.height, map.visibleRect.height, "文档比ミニマップ看得见的部分高")
        guard let first = captureMap(), first.contains(where: { $0 != first[0] }) else {
            throw XCTSkip("拿不到窗口在屏幕上的图（没有画面的环境）")
        }
        let notFound = NSRange(location: NSNotFound, length: 0)
        // 在ミニマップ看得见的部分的下端附近编辑：下面只有几行跟着动（变的行超过一半时本来就整个重画）
        let near = Int(map.visibleRect.maxY / map.miniLineHeight) - 8
        XCTAssertGreaterThan(near, 20)
        var steps: [(String, () -> Void)] = []
        steps.append(("回车 3 次", { [self] in
            view.setCaret(EditorPosition(line: near, column: 0))
            for _ in 0..<3 { view.insertNewline(nil) }
        }))
        steps.append(("打字", { [self] in view.insertText("abc", replacementRange: notFound) }))
        steps.append(("删 5 行", { [self] in
            view.setCaret(EditorPosition(line: near - 2, column: 0))
            for _ in 0..<5 { view.moveDownAndModifySelection(nil) }
            view.deleteBackward(nil)
        }))
        steps.append(("撤销", { [self] in view.undo(nil) }))
        for (name, action) in steps {
            let fullBefore = map.fullInvalidationCount
            let height = map.frame.height
            action()
            settleOnScreen()
            if name != "打字" { XCTAssertNotEqual(map.frame.height, height, "\(name)：高度变了") }
            XCTAssertEqual(map.fullInvalidationCount, fullBefore, "\(name)：没有整个重画")
            let partial = try XCTUnwrap(captureMap(), name)
            map.needsDisplay = true	// 整个重画
            settleOnScreen()
            let full = try XCTUnwrap(captureMap(), name)
            XCTAssertEqual(partial.count, full.count, name)
            let differing = zip(partial, full).filter { $0 != $1 }.count
            XCTAssertEqual(differing, 0, "\(name)：屏幕上只重画变了的行和整个重画不一样")
        }
    }
}
