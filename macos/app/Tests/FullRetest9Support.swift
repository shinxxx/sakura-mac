// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge
import XCTest

/// 第 9 次全面测试で見つかった問題の確認（FullRetest9*Tests.swift）の共通の準備。A・B・C・D の番号は問題のリストと同じ
class FullRetest9TestCase: XCTestCase {
    var workDir: URL!
    var documents: [SakuraDocument] = []
    /// 出たメッセージ
    var messages: [String] = []
    /// 終わったら元に戻すこと（後に頼んだものから）
    private var restores: [() -> Void] = []

    override func setUpWithError() throws {
        try super.setUpWithError()
        _ = TestCore.home
        _ = NSApplication.shared
        workDir = TestCore.home.appendingPathComponent("retest9-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: workDir, withIntermediateDirectories: true)
        let saved = (EditorTextView.startDrag, EditorTextView.messageHandler, EditorTextView.defaultPasteboard, EditorTextView.selectImeTarget, EditorTextView.isMouseButtonDown)
        restore { (EditorTextView.startDrag, EditorTextView.messageHandler, EditorTextView.defaultPasteboard, EditorTextView.selectImeTarget, EditorTextView.isMouseButtonDown) = saved }
        EditorTextView.startDrag = { _, _, _ in }	// 本当にはドラッグしない
        let board = NSPasteboard(name: NSPasteboard.Name("SakuraFullRetest9.\(UUID().uuidString)"))
        EditorTextView.defaultPasteboard = board	// 共用のクリップボードは使わない
        restore { board.releaseGlobally() }
        EditorTextView.selectImeTarget = { _ in }
        messages = []
        EditorTextView.messageHandler = { [unowned self] in self.messages.append($0 ?? "（ビープ）") }
        watchModals()
        LastWindowCheck.terminate = {}	// 最後の窓口を閉じても、テストの App は終わらない（後から判断することがあるので、元に戻さない）
    }

    override func tearDown() {
        for document in documents { close(document) }
        documents = []
        for body in restores.reversed() { body() }
        restores = []
        try? FileManager.default.removeItem(at: workDir)
        super.tearDown()
    }

    func restore(_ body: @escaping () -> Void) { restores.append(body) }

    /// 思いがけないモーダルのダイアログで止まったままにしない：4 秒続いたら閉じて、失敗にする
    private func watchModals() {
        var since: (window: NSWindow, date: Date)?
        let timer = Timer(timeInterval: 0.5, repeats: true) { [unowned self] _ in
            guard let window = NSApp.modalWindow else { since = nil; return }
            guard let start = since, start.window === window else { since = (window, Date()); return }
            guard Date().timeIntervalSince(start.date) > 4 else { return }
            since = nil
            XCTFail("思いがけないモーダル：\(window.title)｜\(self.words(window.contentView))")
            NSApp.abortModal()
        }
        RunLoop.main.add(timer, forMode: .common)
        restore { timer.invalidate() }
    }

    // MARK: - 文書

    func write(_ name: String, _ text: String) throws -> URL {
        let url = workDir.appendingPathComponent(name)
        try Data(text.utf8).write(to: url)
        return url
    }

    func open(_ url: URL) throws -> (SakuraDocument, EditorTextView) {
        let document = try SakuraDocument(contentsOf: url, ofType: "public.plain-text")
        NSDocumentController.shared.addDocument(document)
        document.makeWindowControllers()
        documents.append(document)
        document.showWindows()
        spin(0.05)
        return (document, try XCTUnwrap(document.editorWindowController?.textView))
    }

    func open(_ name: String, _ text: String) throws -> (SakuraDocument, EditorTextView) {
        try open(write(name, text))
    }

    func untitled(_ text: String = "") throws -> (SakuraDocument, EditorTextView) {
        let document = SakuraDocument()
        NSDocumentController.shared.addDocument(document)
        document.makeWindowControllers()
        documents.append(document)
        document.showWindows()
        spin(0.05)
        let view = try XCTUnwrap(document.editorWindowController?.textView)
        if !text.isEmpty {
            document.editor.insert(text, at: pos(0, 0))
            view.contentDidChange()
        }
        return (document, view)
    }

    func close(_ document: SakuraDocument) {
        documents.removeAll { $0 === document }
        document.editorWindowController?.printPreview?.close()
        if let window = document.windowControllers.first?.window, let sheet = window.attachedSheet { window.endSheet(sheet) }
        document.updateChangeCount(.changeCleared)
        document.close()
    }

    // MARK: - 待つ

    /// seconds 秒待つ。その前に頼んであった「あとでする」（DispatchQueue.main.async）が終わるまでは、遅い機械でも待つ
    func spin(_ seconds: TimeInterval) {
        let end = Date().addingTimeInterval(seconds)
        var done = false
        DispatchQueue.main.async { done = true }
        while Date() < end || (!done && Date() < end.addingTimeInterval(5)) { RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.02)) }
    }

    /// 条件が成り立つまで（最大 timeout 秒）待つ
    @discardableResult
    func waitUntil(_ timeout: TimeInterval = 5, _ condition: () -> Bool) -> Bool {
        let end = Date().addingTimeInterval(timeout)
        while !condition() {
            if Date() >= end { return false }
            spin(0.02)
        }
        return true
    }

    // MARK: - 位置・選択・入力

    let nowhere = NSRange(location: NSNotFound, length: 0)
    func pos(_ line: Int, _ column: Int) -> EditorPosition { EditorPosition(line: line, column: column) }
    func same(_ a: EditorPosition, _ b: EditorPosition) -> Bool { a.line == b.line && a.column == b.column }
    func selected(_ view: EditorTextView) -> String { view.selection.map { view.document.text(in: $0) } ?? "" }
    func lines(_ count: Int, _ text: String = "alpha bravo charlie delta") -> String {
        (1 ... count).map { "row\($0) \(text)" }.joined(separator: "\n") + "\n"
    }
    func type(_ view: EditorTextView, _ text: String) { view.insertText(text, replacementRange: nowhere) }
    /// 変換中の文字（まだ確定していない）
    func mark(_ view: EditorTextView, _ text: String) {
        view.setMarkedText(text, selectedRange: NSRange(location: (text as NSString).length, length: 0), replacementRange: nowhere)
    }

    func mouse(_ type: NSEvent.EventType, _ view: NSView, _ point: NSPoint, clicks: Int = 1, flags: NSEvent.ModifierFlags = []) -> NSEvent {
        NSEvent.mouseEvent(with: type, location: view.convert(point, to: nil), modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
                           windowNumber: view.window?.windowNumber ?? 0, context: nil, eventNumber: 0, clickCount: clicks, pressure: type == .leftMouseUp ? 0 : 1)!
    }
    /// 行 line・column 桁の字の真ん中（編集画面の座標）
    func middle(_ view: EditorTextView, _ line: Int, _ column: CGFloat) -> NSPoint {
        let row = view.rowAndIndex(of: pos(line, 0)).row
        return NSPoint(x: view.textOriginX + view.charWidth * (column + 0.5), y: view.lineTop(row) + view.lineHeight / 2)
    }
    func click(_ view: EditorTextView, _ point: NSPoint, flags: NSEvent.ModifierFlags = []) {
        view.mouseDown(with: mouse(.leftMouseDown, view, point, flags: flags))
        view.mouseUp(with: mouse(.leftMouseUp, view, point, flags: flags))
    }
    func key(_ code: Int, _ characters: String, _ flags: NSEvent.ModifierFlags = [], window: NSWindow? = nil) -> NSEvent {
        NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window?.windowNumber ?? 0,
                         context: nil, characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: UInt16(code))!
    }

    // MARK: - 設定

    /// 設定を変える。テストが終わったら元に戻す
    func set(_ values: [String: String], section: String = "Common") {
        let saved = values.keys.reduce(into: [String: String]()) { $0[$1] = EditorCore.commonSetting(section: section, key: $1) ?? "" }
        XCTAssertTrue(EditorCore.setCommonSettings(values, section: section), "\(section) \(values)")
        MiniMapSettings.forget()
        restore {
            _ = EditorCore.setCommonSettings(saved, section: section)
            MiniMapSettings.forget()
        }
    }
    /// sakura.ini の全部の項目を覚えて、テストが終わったら元に戻す（設定画面の OK などで、どの項目が変わるか決まっていないとき）
    func keepSettings() {
        func read() -> [String: [String: String]] {
            _ = EditorCore.saveSettings()
            var all: [String: [String: String]] = [:], section = ""
            for line in ((try? String(contentsOfFile: EditorCore.settingsFilePath, encoding: .utf8)) ?? "").components(separatedBy: "\r\n") {
                if line.hasPrefix("["), line.hasSuffix("]") { section = String(line.dropFirst().dropLast()); continue }
                guard let equal = line.firstIndex(of: "=") else { continue }
                all[section, default: [:]][String(line[..<equal])] = String(line[line.index(after: equal)...])
            }
            return all
        }
        let saved = read()
        XCTAssertGreaterThan(saved.count, 5, "sakura.ini が読めない")
        restore {
            let now = read()
            for section in Set(saved.keys).union(now.keys) {
                let old = saved[section] ?? [:], new = now[section] ?? [:]
                let changed = Set(old.keys).union(new.keys).filter { old[$0] != new[$0] }.reduce(into: [String: String]()) { $0[$1] = old[$1] ?? "" }
                if !changed.isEmpty { _ = EditorCore.setCommonSettings(changed, section: section) }
            }
        }
    }
    func commonSettingsChanged() {
        NotificationCenter.default.post(name: EditorTextView.commonSettingsDidChangeNotification, object: nil)
    }
    /// この文書のタイプの設定を変える
    func setType(_ view: EditorTextView, _ values: [String: String]) {
        let index = view.document.typeIndex
        set(values, section: "Types(\(index))")
        _ = view.document.applyTypeSettingChange(index)
        view.typeSettingsReloaded()
    }

    // MARK: - タブ

    /// タブバーを出す。grouping：一つの窓口にまとめる
    func useTabs(grouping: Bool = true) {
        restore { Self.tabSettingsChanged() }	// 設定を戻した後で
        set(["bDispTabWnd": "1", "bDispTabWndMultiWin": grouping ? "0" : "1", "bTab_RetainEmptyWin": "0", "bCloseAllConfirm": "0", "bTab_CloseOneWin": "0", "bNewWindow": "0"])
        Self.tabSettingsChanged()
        TabGroup.resetGroups()
    }

    static func tabSettingsChanged() {
        TabGroup.settingsChanged()
        NotificationCenter.default.post(name: WindowBarSettings.didChangeNotification, object: nil)
    }

    func controller(_ document: SakuraDocument) throws -> EditorWindowController { try XCTUnwrap(document.editorWindowController) }

    /// 手前に来た（単体テストの窓口はキーの窓口にならないことがある）
    func bringToFront(_ controller: EditorWindowController) {
        TabGroup.activate(ObjectIdentifier(controller))
        TabGroup.windowBecameKey(controller)
        spin(0.02)
    }

    /// タブを開いて、一つずつ手前にする
    func openTabs(_ names: [String]) throws -> [EditorWindowController] {
        try names.map { name in
            let c = try controller(open("\(name).txt", "\(name)\n").0)
            bringToFront(c)
            return c
        }
    }

    func visible(_ controllers: [EditorWindowController]) -> [String] {
        controllers.filter { $0.window?.isVisible == true }.map { $0.window?.title ?? "" }
    }

    // MARK: - 部品

    func find(_ id: String, in view: NSView?) -> NSView? {
        guard let view else { return nil }
        if view.accessibilityIdentifier() == id { return view }
        for child in view.subviews { if let hit = find(id, in: child) { return hit } }
        return nil
    }
    func words(_ view: NSView?) -> String {
        guard let view else { return "" }
        let own = (view as? NSTextField)?.stringValue ?? (view as? NSTextView)?.string ?? (view as? NSButton)?.title ?? ""
        return ([own] + view.subviews.map(words)).filter { !$0.isEmpty }.joined(separator: "｜")
    }

    /// 出てきた対話框を記録して閉じる（止まらないように）。body の間だけ
    func closingModals(_ body: () throws -> Void) rethrows -> [String] {
        var seen: [String] = [], last: NSWindow?
        let timer = Timer(timeInterval: 0.1, repeats: true) { [unowned self] _ in
            if let window = NSApp.modalWindow {
                if window !== last { seen.append("\(window.title)｜\(self.words(window.contentView))") }	// 閉じている途中のものを、もう一度数えない
                last = window
                NSApp.abortModal()
            }
        }
        for mode in [RunLoop.Mode.default, .modalPanel, .eventTracking] { RunLoop.main.add(timer, forMode: mode) }
        defer { timer.invalidate() }
        try body()
        return seen
    }
}

/// 編集画面の「取っておいた絵」。AppKit は見えていない所も先に描いて取っておき、スクロールして見えてきても描き直さないことがある。
/// いちばん厳しい形（文書の全部を描いて取っておく）を真似て、App が描き直させた所だけを描き直し、全部描いたものと比べる
final class KeptPicture {
    let view: EditorTextView
    private(set) var context: CGContext

    init(_ view: EditorTextView) {
        self.view = view
        context = Self.make(view)
        paint([view.bounds], into: context)
        view.invalidatedRects = []
    }

    private static func make(_ view: EditorTextView) -> CGContext {
        let width = Int(view.bounds.width.rounded(.up)), height = Int(view.bounds.height.rounded(.up))
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)
        return context
    }

    private func paint(_ rects: [NSRect], into context: CGContext) {
        for rect in rects {
            let area = rect.intersection(view.bounds).integral	// 描き直す範囲は、macOS（CALayer）が点にそろえて広げる
            guard !area.isEmpty else { continue }
            context.saveGState()
            context.clip(to: area)
            view.displayIgnoringOpacity(area, in: NSGraphicsContext(cgContext: context, flipped: true))
            context.restoreGState()
        }
    }

    /// 最後の differences() で違った点（初めのいくつか）
    private(set) var detail = ""

    /// App が描き直させた所を描いてから、見えている所を、最初から描いたものと比べる。違う点の数
    func differences() -> Int {
        let width = Int(view.bounds.width.rounded(.up)), height = Int(view.bounds.height.rounded(.up))
        if width != context.width || height != context.height { resize(width, height) }
        paint(view.invalidatedRects ?? [], into: context)
        view.invalidatedRects = []
        let fresh = Self.make(view), visible = view.visibleRect
        paint([visible], into: fresh)
        let a = context.data!.assumingMemoryBound(to: UInt8.self), b = fresh.data!.assumingMemoryBound(to: UInt8.self)
        var count = 0
        detail = ""
        let left = Int(visible.minX.rounded(.up)), right = min(width, Int(visible.maxX))
        guard right > left else { return 0 }
        for y in Int(visible.minY.rounded(.up)) ..< max(Int(visible.minY.rounded(.up)), min(height, Int(visible.maxY))) {
            let row = y * context.bytesPerRow + left * 4
            if memcmp(a + row, b + row, (right - left) * 4) == 0 { continue }	// 同じ行はすぐ分かる
            for x in left ..< right {
                let i = y * context.bytesPerRow + x * 4
                if (0 ..< 3).contains(where: { abs(Int(a[i + $0]) - Int(b[i + $0])) > 24 }) {
                    count += 1
                    if count <= 4 { detail += "(\(x - Int(visible.minX)),\(y - Int(visible.minY))) \(a[i]),\(a[i + 1]),\(a[i + 2])→\(b[i]),\(b[i + 1]),\(b[i + 2]) " }
                }
            }
        }
        return count
    }

    /// 編集画面の大きさが変わった：前に描いたものは左上にそのまま残り、増えた所だけ新しく描く
    private func resize(_ width: Int, _ height: Int) {
        let old = context
        context = Self.make(view)
        for y in 0 ..< min(height, old.height) {
            memcpy(context.data! + y * context.bytesPerRow, old.data! + y * old.bytesPerRow, min(context.bytesPerRow, old.bytesPerRow))
        }
        if width > old.width { paint([NSRect(x: old.width, y: 0, width: width - old.width, height: height)], into: context) }
        if height > old.height { paint([NSRect(x: 0, y: old.height, width: width, height: height - old.height)], into: context) }
    }

    /// 見えている所の 1 点の色（赤・緑・青）。x・y は見えている所の左上から
    static func color(_ view: EditorTextView, x: CGFloat, y: CGFloat) -> [Int] {
        let context = make(view), visible = view.visibleRect
        context.clip(to: visible)
        view.displayIgnoringOpacity(visible, in: NSGraphicsContext(cgContext: context, flipped: true))
        let i = (Int(visible.minY + y) * context.width + Int(visible.minX + x)) * 4
        let data = context.data!.assumingMemoryBound(to: UInt8.self)
        return (0 ..< 3).map { Int(data[i + $0]) }
    }
}
