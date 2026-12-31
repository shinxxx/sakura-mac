// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import Carbon.HIToolbox
import EditorBridge
import XCTest

/// 種の決まった乱数（splitmix64）：失敗したら同じ番号で必ず再現する
struct Seeded: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// ドロップの情報を自分で作る（マウスは動かさない）。mask が .copy だけなら ⌥ を押した複写
final class FakeDrop: NSObject, NSDraggingInfo {
    let window: NSWindow?, mask: NSDragOperation, place: NSPoint, source: Any?, board: NSPasteboard
    init(_ view: NSView, _ point: NSPoint, _ board: NSPasteboard, source: Any? = nil, mask: NSDragOperation = [.move, .copy]) {
        window = view.window
        self.mask = mask
        place = view.convert(point, to: nil)
        self.source = source
        self.board = board
    }
    var draggingDestinationWindow: NSWindow? { window }
    var draggingSourceOperationMask: NSDragOperation { mask }
    var draggingLocation: NSPoint { place }
    var draggedImageLocation: NSPoint { place }
    var draggedImage: NSImage? { nil }
    var draggingPasteboard: NSPasteboard { board }
    var draggingSource: Any? { source }
    var draggingSequenceNumber: Int { 1 }
    func slideDraggedImage(to screenPoint: NSPoint) {}
    var draggingFormation: NSDraggingFormation = .default
    var animatesToDestination = false
    var numberOfValidItemsForDrop = 1
    func enumerateDraggingItems(options enumOpts: NSDraggingItemEnumerationOptions, for view: NSView?, classes classArray: [AnyClass],
                                searchOptions: [NSPasteboard.ReadingOptionKey: Any],
                                using block: @escaping (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void) {}
    var springLoadingHighlight: NSSpringLoadingHighlight { .none }
    func resetSpringLoading() {}
}

/// 第 8 次全面测试の D（小さい問題）の確認。補助の関数は FullRetest8Tests.swift
extension FullRetest8Tests {
    // MARK: - 補助

    /// 自分で名前を付けたクリップボード（共用のものは使わない）を渡して body をする
    func withBoard(_ body: (NSPasteboard) throws -> Void) rethrows {
        let board = NSPasteboard(name: NSPasteboard.Name("retest8-small-\(UUID().uuidString)"))
        defer { board.releaseGlobally() }
        board.clearContents()
        try body(board)
    }

    /// row 行目・column 桁目（半角）の、文字の境目の点
    func point(_ view: EditorTextView, _ row: Int, _ column: CGFloat) -> NSPoint {
        NSPoint(x: view.textOriginX + view.charWidth * column, y: view.lineTop(row) + view.lineHeight / 2)
    }

    /// 矩形選択を（上の行, 下の行, 左の桁, 右の桁）で。なければ nil
    func box(_ view: EditorTextView) -> [Int]? {
        view.validBoxRange.map { [$0.top, $0.bottom, Int((CGFloat($0.left) / view.charWidth).rounded()), Int((CGFloat($0.right) / view.charWidth).rounded())] }
    }

    /// ⌥ を押したままドラッグして矩形選択する
    func dragBox(_ view: EditorTextView, from: NSPoint, to: NSPoint) {
        view.mouseDown(with: mouse(.leftMouseDown, view, from, flags: .option))
        view.mouseDragged(with: mouse(.leftMouseDragged, view, to, flags: .option))
        view.mouseUp(with: mouse(.leftMouseUp, view, to, flags: .option))
    }

    func click(_ view: EditorTextView, _ point: NSPoint, flags: NSEvent.ModifierFlags = []) {
        view.mouseDown(with: mouse(.leftMouseDown, view, point, flags: flags))
        view.mouseUp(with: mouse(.leftMouseUp, view, point, flags: flags))
    }

    /// 折り返しの桁数を一時的に変える
    func wrap(_ view: EditorTextView, _ columns: Int) {
        _ = view.changeLayout { view.document.setWrap(.settingWidth, columns: columns) }
        view.contentDidChange()
    }

    // MARK: - D1：分割しても、窓口の大きさを変えても、先頭の行の上が欠けない

    func testPanesStartAtAWholeRow() throws {
        /// 表示の先頭が行の途中になっているペイン・下にまだ行があるのに終わりまでスクロールできないペイン
        func wrong(_ controller: EditorWindowController) -> [String] {
            controller.splitState.visiblePanes.compactMap { index in
                let pane = controller.panes[index]
                guard let clip = pane.enclosingScrollView?.contentView else { return "ペイン \(index) がない" }
                let y = clip.bounds.minY, off = y - (y / pane.lineHeight).rounded() * pane.lineHeight
                if abs(off) >= 0.1 { return "ペイン \(index)：\(String(format: "%.2f", off)) 点ずれている" }
                // いちばん下までスクロールしたところも行の先頭
                let bottom = max(0, pane.frame.height - clip.bounds.height), rest = bottom - (bottom / pane.lineHeight).rounded() * pane.lineHeight
                return abs(rest) >= 0.1 ? "ペイン \(index)：下の端 \(String(format: "%.2f", rest)) 点ずれている" : nil
            }
        }
        let codes = [(EditorTextView.splitVCode, "上下"), (EditorTextView.splitHCode, "左右"), (EditorTextView.splitVHCode, "縦横")]
        for count in [5, 12, 13, 14, 40, 200] {
            for (code, name) in codes {
                for caret in [0, count - 1] {
                    try autoreleasepool {
                        let (document, view) = try open("rows.txt", lines(count, "x").trimmingCharacters(in: .newlines))
                        let controller = try XCTUnwrap(document.editorWindowController), window = try XCTUnwrap(controller.window)
                        let what = "\(count) 行・キャレット \(caret + 1) 行目・\(name)"
                        func resize(_ change: CGFloat) {
                            var frame = window.frame
                            frame.size.height += change
                            window.setFrame(frame, display: true)
                            window.contentView?.layoutSubtreeIfNeeded()
                        }
                        view.setCaret(pos(caret, 0))
                        view.scrollCaretToVisible()
                        XCTAssertEqual(wrong(controller), [], "\(what)：始め")
                        controller.toggleSplit(code)
                        XCTAssertEqual(wrong(controller), [], "\(what)：分割した")
                        for change in [-53, 53, 106, -7, -7, -7, 21] as [CGFloat] {
                            resize(change)
                            XCTAssertEqual(wrong(controller), [], "\(what)：高さを \(Int(change)) 点変えた")
                        }
                        // 分割したペインを終わりまでスクロールしてから、また広げる
                        for index in controller.splitState.visiblePanes { controller.panes[index].scrollRow(toTop: count) }
                        resize(77)
                        XCTAssertEqual(wrong(controller), [], "\(what)：下の端で広げた")
                        controller.toggleSplit(code)
                        XCTAssertEqual(wrong(controller), [], "\(what)：分割をやめた")
                        document.close()
                        documents.removeAll { $0 === document }
                    }
                }
            }
        }
    }

    /// 「右端で折り返す」：分割・窓口の幅で折り返しが変わっても、先頭の行の文字は同じ
    func testTopRowIsKeptWhenTheWrappingFollowsTheWindow() throws {
        let (document, view) = try open("wide.txt", (1 ... 60).map { "\($0) " + String(repeating: "abcdefghi ", count: 30) }.joined(separator: "\n"))
        let controller = try XCTUnwrap(document.editorWindowController), window = try XCTUnwrap(controller.window)
        window.setFrame(NSRect(x: 60, y: 60, width: 900, height: 500), display: true)
        try withType(view, ["nTextWrapMethod": "2"]) {
            window.contentView?.layoutSubtreeIfNeeded()
            XCTAssertEqual(view.document.viewSettings.wrapMethod, .windowWidth)
            view.scrollRow(toTop: 40)
            /// 先頭の行の真ん中の文字（原版 SavePhysPosOfAllView が覚える所）
            func top(_ pane: EditorTextView) -> EditorPosition {
                let line = pane.document.layoutLine(at: pane.topVisibleRow)
                return EditorPosition(line: line.start.line, column: line.start.column + line.length / 2)
            }
            for (name, rewraps, change) in [("狭くした", true, { window.setFrame(NSRect(x: 60, y: 60, width: 520, height: 500), display: true) }),
                                            ("広くした", true, { window.setFrame(NSRect(x: 60, y: 60, width: 1000, height: 500), display: true) }),
                                            ("左右に分割した", true, { controller.toggleSplit(EditorTextView.splitHCode) }),
                                            ("分割をやめた", true, { controller.toggleSplit(EditorTextView.splitHCode) }),
                                            ("上下に分割した", false, { controller.toggleSplit(EditorTextView.splitVCode) }),
                                            ("上下の分割をやめた", false, { controller.toggleSplit(EditorTextView.splitVCode) }),
                                            ("左を狭く分割した", true, { controller.doSplit(horizontal: 300, vertical: 0) }),
                                            ("縦横に分割した", false, { controller.doSplit(horizontal: 300, vertical: 200) })] as [(String, Bool, () -> Void)] {
                let before = top(view), columns = view.document.viewSettings.wrapColumns
                change()
                window.contentView?.layoutSubtreeIfNeeded()
                XCTAssertEqual(view.document.viewSettings.wrapColumns != columns, rewraps, "\(name)：折り返しが変わったか")
                // 桁数は左上のペインの幅（原版「左側のウィンドウ幅を使用する」）
                let left = controller.panes[0], width = (left.enclosingScrollView?.contentView.bounds.width ?? 0) - left.textOriginX
                XCTAssertEqual(view.document.viewSettings.wrapColumns, view.document.wrapColumns(forWidth: Int(width)), "\(name)：桁数")
                for index in controller.splitState.visiblePanes {
                    let pane = controller.panes[index], y = pane.enclosingScrollView?.contentView.bounds.minY ?? -1, now = pane.topVisibleRow
                    XCTAssertEqual(y, pane.rowOriginY(now), accuracy: 0.1, "\(name)：ペイン \(index)")
                    // 下のペインは、上下だけに分割したときは上のペインの続き、左右に分割した後は上のペインと同じ所（原版 CSplitterWnd::DoSplit）
                    if index >= 2 {
                        XCTAssertEqual(now, left.topVisibleRow + (controller.splitState.cols == 1 ? left.viewRowCount : 0), "\(name)：ペイン \(index)")
                        continue
                    }
                    XCTAssertEqual(pane.document.layoutPosition(of: before).line, now, "\(name)：ペイン \(index)：前の先頭の行の真ん中の文字が、今の先頭の行にある")
                }
            }
            // 右のペインで分割をやめる：残る左のペインが、右のペインの所を表示する（原版 CopyViewStatus）
            for sync in [true, false] {
                try withCommon(["bSplitterWndVScroll": sync ? "1" : "0"]) {
                    if controller.splitState.visiblePanes.count > 1 { controller.doSplit(horizontal: 0, vertical: 0) }
                    controller.doSplit(horizontal: 300, vertical: 0)
                    window.contentView?.layoutSubtreeIfNeeded()
                    let right = controller.panes[1]
                    controller.setActivePane(1, focus: true)
                    right.scrollRow(toTop: 90)
                    XCTAssertEqual(right.topVisibleRow, 90, "同期 \(sync)")
                    XCTAssertEqual(controller.panes[0].topVisibleRow == 90, sync, "同期 \(sync)")
                    let before = top(right)
                    controller.toggleSplit(EditorTextView.splitHCode)
                    window.contentView?.layoutSubtreeIfNeeded()
                    XCTAssertEqual(controller.splitState.visiblePanes, [0], "同期 \(sync)")
                    XCTAssertEqual(view.document.layoutPosition(of: before).line, view.topVisibleRow, "同期 \(sync)：右のペインの先頭の行の文字")
                }
            }
        }
    }

    /// いつも見えるスクロールバー：文字がちょうど収まるあたりで、バーの出入りと大きさの直し合いが終わらなくならない
    func testLayoutSettlesWithAlwaysVisibleScrollers() throws {
        for method in ["0", "2"] {
            let (document, view) = try open("scrollers\(method).txt", (1 ... 22).map { "\($0) " + String(repeating: "abcdefghi ", count: 8) }.joined(separator: "\n"))
            let window = try XCTUnwrap(document.editorWindowController?.window), scroll = try XCTUnwrap(view.enclosingScrollView as? EditorPaneScrollView)
            scroll.scrollerStyle = .legacy
            try withType(view, ["nTextWrapMethod": method]) {
                for (width, height) in stride(from: 760, through: 560, by: -10).flatMap({ w in [480, 430, 410].map { (w, $0) } }) {
                    window.setFrame(NSRect(x: 60, y: 60, width: width, height: height), display: true)
                    window.contentView?.layoutSubtreeIfNeeded()
                    let clip = scroll.contentView, what = "折り返し \(method)・\(width)×\(height)"
                    XCTAssertFalse(scroll.isTiling, what)
                    XCTAssertEqual(clip.frame.minY, scroll.rulerView?.frame.maxY ?? 0, accuracy: 0.1, "\(what)：ルーラーのすぐ下")
                    XCTAssertGreaterThanOrEqual(view.frame.width, clip.bounds.width - 0.1, "\(what)：右端まで描く")
                    XCTAssertGreaterThanOrEqual(view.frame.height, clip.bounds.height - 0.1, "\(what)：下まで描く")
                    let y = clip.bounds.minY
                    XCTAssertEqual(y, (y / view.lineHeight).rounded() * view.lineHeight, accuracy: 0.1, what)
                    if method == "2" { XCTAssertEqual(view.document.viewSettings.wrapColumns, view.windowWrapColumns, what) }
                }
            }
        }
    }

    // MARK: - D2・D14：説明の文字の位置

    /// 原版の SS_CENTERIMAGE（上下の真ん中）を、左右の真ん中と取り違えない
    func testVerticallyCenteredLabels() throws {
        let expected = [("PrintDialogs", "IDD_PRINTSETTING", "IDC_STATIC_FONT_HEAD"), ("PrintDialogs", "IDD_PRINTSETTING", "IDC_STATIC_FONT_FOOT"),
                        ("EditSupportDialogs", "IDD_FAVORITE", "IDC_STATIC_BUTTONS"), ("TypeSettingsDialogs", "IDD_PROP_SCREEN", "IDC_STATIC_TYPEFONT"),
                        ("TypeSettingsDialogs", "IDD_SAMECOLOR", "IDC_STATIC_COLOR")]
        for language in ["ja"] + LocalizationTests.languages {
            try LocalizationTests.inLanguage(language) {
                for (resource, dialog, id) in expected {
                    let what = "\(language) \(dialog) \(id)", dialogs = try XCTUnwrap(PropDialogs.load(resource))
                    let definition = try XCTUnwrap(dialogs.dialog(dialog) ?? dialogs.pages.first { $0.dialog == dialog }, what)
                    let control = try XCTUnwrap(definition.controls.first { $0.id == id }, what)
                    XCTAssertTrue(control.has("vcenter"), what)
                    XCTAssertFalse(control.has("center"), what)
                    let page = PropPage(definition: definition)
                    page.setText(id, "ヒラギノ角ゴシック W3 12pt")
                    let label = try XCTUnwrap(page.control(id) as? NSTextField, what)
                    XCTAssertNotEqual(label.alignment, .center, what)
                    XCTAssertGreaterThanOrEqual(label.frame.height, label.fittingSize.height - 0.5, "\(what)：上下が切れない")
                }
            }
        }
    }

    /// 欄・ボタンの左の説明は、その欄と上下がそろっている（7 つの資料の全部の画面、3 つの言語）
    func testLabelsLineUpWithTheirFields() throws {
        var pairs = 0
        for language in ["ja"] + LocalizationTests.languages {
            LocalizationTests.inLanguage(language) {
                for resource in ["CommonSettingsDialogs", "TypeSettingsDialogs", "EditSupportDialogs", "FileSafetyDialogs", "GrepDialogs", "OutlineDialogs", "PrintDialogs"] {
                    guard let all = PropDialogs.load(resource) else { XCTFail(resource); continue }
                    for definition in all.pages + (all.dialogs ?? []) {
                        let page = PropPage(definition: definition), name = "\(language) \(definition.dialog)"
                        var labels: [(NSTextField, PropDialogs.Control)] = []
                        for x in definition.controls where x.kind == "label" && !(x.text ?? "").isEmpty && !(x.text ?? "").contains("\n") {
                            if let label = page.label(x.text!) ?? page.control(x.id) as? NSTextField { labels.append((label, x)) }
                        }
                        for (label, x) in labels {
                            // 原版で縦の真ん中が 2 単位以内の、すぐ横の欄・ボタン
                            func height(_ c: PropDialogs.Control) -> Double { c.kind == "combo" ? 12 : c.frame[3] }
                            func gap(_ y: PropDialogs.Control) -> Double { max(y.frame[0] - (x.frame[0] + x.frame[2]), x.frame[0] - (y.frame[0] + y.frame[2])) }
                            let middle = x.has("vcenter") ? x.frame[1] + x.frame[3] / 2 : x.frame[1] + 4
                            let near = definition.controls.filter { y in
                                ["edit", "combo", "button", "check", "radio", "hotkey"].contains(y.kind) && y.id != "IDC_STATIC" && y.frame[2] > 0
                                    && !(y.kind == "edit" && y.has("multiline"))
                                    && abs(y.frame[1] + height(y) / 2 - middle) <= 2 && gap(y) > -3 && gap(y) < 25
                            }
                            guard let y = near.min(by: { gap($0) < gap($1) }), let other = page.control(y.id), other.superview != nil, !other.isHidden, !label.isHidden else { continue }
                            pairs += 1
                            let text = page.view.convert(label.bounds, from: label)
                            let tall = min(ceil(label.cell?.cellSize.height ?? 0), text.height)
                            let off = text.minY + tall / 2 - page.view.convert(other.bounds, from: other).midY
                            // 動かすとほかの部品に重なるものは、そのまま（原版の位置）
                            let moved = text.offsetBy(dx: 0, dy: -off)
                            let blocked = page.view.subviews.contains { $0 !== label && !($0 is NSBox) && !$0.isHidden && $0.frame.intersects(moved) && !$0.frame.intersects(text) }
                            if abs(off) > 1.5 && !blocked { XCTFail("\(name)「\(x.text!)」は \(y.id) と \(off) 点ずれている") }
                            XCTAssertGreaterThanOrEqual(text.minY, 0, "\(name)「\(x.text!)」")
                            XCTAssertLessThanOrEqual(text.maxY, page.view.frame.height + 0.5, "\(name)「\(x.text!)」")
                        }
                    }
                }
            }
        }
        XCTAssertGreaterThan(pairs, 300, "調べた組の数")
    }

    // MARK: - D4：履歴・設定は、変わって少したったら書く

    func testHistoriesAreSavedSoon() throws {
        let saved = (SettingsSaver.delay, SettingsSaver.save, SettingsSaver.isBusy), search = EditorCore.searchSettings
        defer {
            SettingsSaver.stop()
            (SettingsSaver.delay, SettingsSaver.save, SettingsSaver.isBusy) = saved
            EditorCore.searchSettings = search
        }
        var count = 0, busy = false
        SettingsSaver.delay = 0.2
        SettingsSaver.save = { count += 1 }
        SettingsSaver.isBusy = { busy }
        let url = try write("saved.txt", "abc\n")
        try open(url).0.addToRecent()
        XCTAssertFalse(SettingsSaver.isPending, "見張り始める前は何もしない")
        SettingsSaver.start()
        // 書く前に続けて変わっても、書くのは 1 回
        EditorCore.addSearchKey("retest8-a")
        XCTAssertTrue(SettingsSaver.isPending)
        for i in 0 ..< 20 { EditorCore.addSearchKey("retest8-\(i)") }
        XCTAssertEqual(count, 0, "すぐには書かない")
        XCTAssertTrue(waitUntil { count == 1 })
        XCTAssertFalse(SettingsSaver.isPending)
        spin(0.4)
        XCTAssertEqual(count, 1, "変わらなければ書かない")
        // 変わるもの全部
        let common = EditorCore.commonSetting(section: "Common", key: "bDispTOOLBAR") ?? "1"
        let changes: [(String, () -> Void)] = [
            ("検索", { EditorCore.addSearchKey("retest8-b") }),
            ("置換", { EditorCore.addReplaceKey("retest8-c") }),
            ("検索の条件", { let s = EditorCore.searchSettings; s.searchAll.toggle(); EditorCore.searchSettings = s }),
            ("Grep のファイル", { GrepCore.addHistory("*.retest8", kind: .file) }),
            ("タグジャンプ", { EditorCore.addTagJumpKeyword("retest8") }),
            ("ファイルを開いた・閉じた", { [unowned self] in documents[0].addToRecent() }),
            ("お気に入り", { let list = HistoryList(kind: .file); list.setFavorite(true, at: 0); list.setFavorite(false, at: 0) }),
            ("共通設定", { _ = EditorCore.setCommonSetting(common, section: "Common", key: "bDispTOOLBAR") }),
            ("タイプ別設定", { _ = EditorCore.setCommonSettings(["bUseTypeFont": "0"], section: "Types(1)") }),
        ]
        for (name, change) in changes {
            let before = count
            change()
            XCTAssertTrue(SettingsSaver.isPending, name)
            XCTAssertTrue(waitUntil { count == before + 1 }, name)
        }
        // 長い処理の途中は、終わるまで待つ
        busy = true
        let before = count
        EditorCore.addSearchKey("retest8-d")
        spin(0.7)
        XCTAssertEqual(count, before, "処理の途中は書かない")
        XCTAssertTrue(SettingsSaver.isPending)
        busy = false
        XCTAssertTrue(waitUntil { count == before + 1 })
        // 終了するとき：もう書かない（終了の処理が全部書く）
        EditorCore.addSearchKey("retest8-e")
        SettingsSaver.stop()
        XCTAssertFalse(SettingsSaver.isPending)
        EditorCore.addSearchKey("retest8-f")
        spin(0.5)
        XCTAssertEqual(count, before + 1)
        // 本当に書く：ファイルに入る（App が落ちても残る）
        SettingsSaver.save = saved.1
        SettingsSaver.start()
        EditorCore.addSearchKey("retest8-really-saved")
        let path = EditorCore.settingsFilePath
        XCTAssertTrue(path.hasPrefix(TestCore.home.path), "テスト用の場所：\(path)")
        XCTAssertTrue(waitUntil { (try? String(contentsOfFile: path, encoding: .utf8))?.contains("retest8-really-saved") == true })
    }

    // MARK: - D5：続けて起動に失敗したら、設定を初期値にして起動できる

    func testRepeatedFailedStartsOfferDefaultSettings() throws {
        let path = workDir.appendingPathComponent("sakura.ini").path, savedAsk = StartGuard.askReset
        defer { StartGuard.askReset = savedAsk; StartGuard.finished() }
        var asked: [String] = [], reset = false
        StartGuard.askReset = { asked.append($0); return reset }
        func count() -> Int { StartGuard.failedStarts(settingsPath: path) }
        func exists(_ path: String) -> Bool { FileManager.default.fileExists(atPath: path) }
        // 設定ファイルがない（初めての起動）：何もしない
        StartGuard.begin(settingsPath: path)
        XCTAssertFalse(exists(StartGuard.countPath(settingsPath: path)))
        try "broken".write(toFile: path, atomically: true, encoding: .utf8)
        // 無事に起動した・正しく終えた：何も残らない
        for _ in 0 ..< 3 {
            StartGuard.begin(settingsPath: path)
            XCTAssertEqual(count(), 1)
            StartGuard.finished()
            XCTAssertFalse(exists(StartGuard.countPath(settingsPath: path)))
        }
        // 2 回続けて途中で終わった（finished が呼ばれない）
        StartGuard.begin(settingsPath: path)
        StartGuard.begin(settingsPath: path)
        XCTAssertEqual(count(), 2)
        XCTAssertEqual(asked, [], "2 回目の起動までは聞かない")
        // 標準出力に書く Grep は聞かない
        StartGuard.begin(settingsPath: path, asks: false)
        XCTAssertEqual(asked, [])
        // 次の起動：聞く。「そのまま起動」なら設定はそのまま
        StartGuard.begin(settingsPath: path)
        XCTAssertEqual(asked.count, 1)
        XCTAssertTrue(exists(path))
        XCTAssertGreaterThan(count(), 2, "また途中で終わったら、また聞く")
        // 「初期設定に戻して起動」：設定ファイルは名前を変えて残す
        reset = true
        StartGuard.begin(settingsPath: path)
        XCTAssertEqual(asked.count, 2)
        XCTAssertFalse(exists(path))
        XCTAssertEqual(try String(contentsOfFile: XCTUnwrap(asked.last), encoding: .utf8), "broken", "前の設定ファイル")
        XCTAssertEqual(count(), 1, "この起動が失敗しても、すぐには聞かない")
        // 起動して少したったら、無事に起動した
        StartGuard.launched()
        XCTAssertEqual(count(), 1)
        XCTAssertTrue(waitUntil(StartGuard.settleTime + 3) { count() == 0 })
        // 数を書いたファイルが壊れていても落ちない
        for (text, value) in [("", 1), ("x", 1), ("-5", 0), (" 3\n", 3), ("2 99999999999999", 2), ("x y", 1)] {
            try text.write(toFile: StartGuard.countPath(settingsPath: path), atomically: true, encoding: .utf8)
            XCTAssertEqual(count(), value, text.debugDescription)
        }
        // 利用者が設定ファイルを自分で消した：前の回数は忘れる（次に設定ファイルができた後の起動で聞かない）
        XCTAssertFalse(exists(path))
        StartGuard.begin(settingsPath: path)
        XCTAssertEqual(count(), 0)
        XCTAssertEqual(asked.count, 2)
    }

    /// `open -n` で続けていくつも起動したとき：前の App はまだ起動の途中なだけで、失敗したのではない
    func testStartingSeveralAtOnceIsNotAFailure() throws {
        let path = workDir.appendingPathComponent("sakura.ini").path, saved = (StartGuard.askReset, StartGuard.isRunning)
        defer { (StartGuard.askReset, StartGuard.isRunning) = saved; StartGuard.finished() }
        var asked = 0
        StartGuard.askReset = { _ in asked += 1; return false }
        try "[Common]".write(toFile: path, atomically: true, encoding: .utf8)
        StartGuard.write(failedStarts: StartGuard.limit, settingsPath: path, process: 12345)
        StartGuard.isRunning = { $0 == 12345 }
        StartGuard.begin(settingsPath: path)
        XCTAssertEqual(asked, 0)
        StartGuard.finished()
        XCTAssertEqual(StartGuard.failedStarts(settingsPath: path), StartGuard.limit, "動いている App の記録には触らない")
        // その App が落ちていたら聞く
        StartGuard.isRunning = { _ in false }
        StartGuard.begin(settingsPath: path)
        XCTAssertEqual(asked, 1)
        // 本物：自分の番号・Sakura Note ではないもの（launchd）・ない番号は、動いている Sakura Note ではない
        for process in [getpid(), 1, 99_999_999] { XCTAssertFalse(saved.1(process), "\(process)") }
    }

    // MARK: - D6：コマンドラインの Grep（標準出力）は、許可がなくても終わる

    func testCommandLineGrepEndsWhenTheFolderIsRefused() throws {
        let saved = (LaunchOptions.current, LaunchOptions.writeStandardOutput, LaunchOptions.writeStandardError, LaunchOptions.terminate, EditorTextView.makeGrepDocument)
        defer {
            (LaunchOptions.current, LaunchOptions.writeStandardOutput, LaunchOptions.writeStandardError, LaunchOptions.terminate, EditorTextView.makeGrepDocument) = saved
        }
        var output = "", errors = "", ended = 0
        LaunchOptions.writeStandardOutput = { output += $0 }
        LaunchOptions.writeStandardError = { errors += $0 }
        LaunchOptions.terminate = { ended += 1 }
        EditorTextView.makeGrepDocument = { [unowned self] in
            let document = SakuraDocument()
            document.makeWindowControllers()
            documents.append(document)
            return document
        }
        let folder = try lockedFolder("grep-locked", ["a.txt": Data("one\nneedle\n".utf8)])
        let arguments = ["-GREPMODE", "-GKEY=needle", "-GFILE=*.txt", "-GFOLDER=\(folder.path)"]
        // 標準出力に書かないとき：窓口が残る（前と同じ）
        LaunchOptions.current = CommandLineOptions.parse(arguments)
        withPermissionPanel(allow: false) { asked in
            LaunchOptions.runGrep()
            XCTAssertEqual(asked().map(\.path), [folder.path])
        }
        XCTAssertEqual(ended, 0)
        XCTAssertEqual(errors, "")
        // 標準出力に書くとき：理由を書いて終わる
        LaunchOptions.current = CommandLineOptions.parse(arguments + ["-GOPT=U"])
        XCTAssertTrue(LaunchOptions.current.grepStdout)
        withPermissionPanel(allow: false) { _ in LaunchOptions.runGrep() }
        XCTAssertEqual(ended, 1)
        XCTAssertEqual(errors, "フォルダーを読む許可がないので、Grep をしないで終わりました。\n")
        XCTAssertEqual(output, "")
        XCTAssertEqual(documents.last?.isDocumentEdited, false, "終わるときに保存を聞かない")
        XCTAssertFalse(LaunchOptions.current.quitsAfterGrep, "確認でキャンセルして終わらなかったら、ふつうの App として使い続ける")
        // 許可したら結果を書いて終わる
        LaunchOptions.current = CommandLineOptions.parse(arguments + ["-GOPT=U"])
        withPermissionPanel(allow: true) { _ in
            LaunchOptions.runGrep()
            XCTAssertTrue(waitUntil(15) { ended == 2 })
        }
        XCTAssertTrue(output.contains("a.txt(2,1)"), output)
        XCTAssertEqual(errors.components(separatedBy: "\n").count, 2)
    }

    // MARK: - D8：タブバーの上のトラックパッド

    func testTabsFollowTheAmountOfScrolling() throws {
        let objects = (0 ..< 10).map { _ in NSObject() }
        let tabs = objects.enumerated().map { TabBarView.Tab(id: ObjectIdentifier($1), title: "t\($0)", toolTip: "", path: "") }
        defer { TabBarView.wheelRest = 0 }
        /// events を送って選ばれたタブの番号（1 番から始める）
        func chosen(_ events: [NSEvent]) -> [Int] {
            var settings = TabBarView.Settings()
            settings.wheelSwitch = true
            var bar = TabBarView(settings: settings), result: [Int] = []
            func select(_ id: ObjectIdentifier) {
                result.append(tabs.firstIndex { $0.id == id } ?? -1)
                // 切り替わると別の窓口のタブバーが続きを受け取る
                bar = TabBarView(settings: settings)
                bar.setTabs(tabs, selected: id)
                bar.onSelect = select
            }
            bar.setTabs(tabs, selected: tabs[1].id)
            bar.onSelect = select
            for event in events { bar.scrollWheel(with: event) }
            return result
        }
        // マウスのホイール：1 目盛りで 1 つ（端では反対側へ）
        XCTAssertEqual(chosen([try wheel(-1)]), [2])
        XCTAssertEqual(chosen([try wheel(1), try wheel(1), try wheel(1)]), [0, 9, 8])
        XCTAssertEqual(chosen([try wheel(-3)]), [2], "1 つのイベントで 1 つ")
        // 軽く払う（指を動かしている間 83 点のうち前の 8 個、残りは慣性）
        let began: Int64 = 1, changed: Int64 = 2	// CGScrollPhase・CGMomentumScrollPhase の値（NSEvent.Phase とは違う）
        func swipe(_ deltas: [Int32], momentum: [Int32] = []) throws -> [NSEvent] {
            try deltas.enumerated().map { try wheel($1, points: true, phase: $0 == 0 ? began : changed) } + momentum.map { try wheel($0, points: true, momentum: changed) }
        }
        XCTAssertEqual(try wheel(-1, points: true, phase: began).phase, .began)
        XCTAssertEqual(try wheel(-1, points: true, momentum: changed).momentumPhase, .changed)
        XCTAssertEqual(chosen(try swipe([-1, -2, -4, -7, -9, -8, -6, -3], momentum: [-8, -7, -6, -5, -4, -3, -3, -2, -2, -1, -1, -1])), [2], "軽く払うと 1 つ（前は 20 個）")
        XCTAssertEqual(chosen(try swipe([Int32](repeating: -10, count: 12))), [2, 3, 4, 5], "120 点で 4 つ")
        XCTAssertEqual(chosen(try swipe([-29])), [], "足りない")
        XCTAssertEqual(chosen(try swipe([-29, -1])), [2], "たまったら 1 つ")
        XCTAssertEqual(chosen(try swipe([-29]) + swipe([-29])), [], "指を置き直したら始めから")
        XCTAssertEqual(chosen(try swipe([-29, 5, -28])), [], "向きを変えたら始めから")
        XCTAssertEqual(chosen(try swipe([-65])), [3], "一度に 2 つ分")
    }

    // MARK: - D12：たくさんあるとき

    /// 見積もりで選んだものを測っても、全部測ったときの一番広い幅と同じ
    func testWidestTextIsExact() {
        var random = Seeded(state: 1)
        let pieces = ["i", "l", "W", "m", "あ", "漢字", "ｱ", " ", "\t", "é", "e\u{301}", "😀", "👨‍👩‍👧", "AV", "fi", "1", ".", "한글", "ก", "\u{200B}"]
        for round in 0 ..< 30 {
            var widest = WidestText(), exact: CGFloat = 0
            for _ in 0 ..< 400 {
                let text = (0 ..< Int.random(in: 0 ... 30, using: &random)).map { _ in pieces.randomElement(using: &random)! }.joined()
                let offset = CGFloat(Int.random(in: 0 ... 5, using: &random) * 16)
                widest.add(text, offset: offset)
                exact = max(exact, offset + ceil((text as NSString).size(withAttributes: [.font: PropPage.font]).width))
            }
            XCTAssertEqual(widest.width, exact, accuracy: 2, "\(round) 回目")
        }
        XCTAssertEqual(WidestText().width, 0)
    }

    func testListsWithManyItemsAreFast() throws {
        func seconds(_ body: () -> Void) -> TimeInterval {
            let start = Date()
            body()
            return Date().timeIntervalSince(start)
        }
        // 5 万個のファイルのあるフォルダー（前は 8 秒）
        let root = FileTreeNode(kind: .group, label: "root", path: "", item: nil)
        let nodes = (0 ..< 50_000).map { FileTreeNode(kind: .grepFile, label: "f\($0)", path: "/f\($0)", item: nil) }
        XCTAssertLessThan(seconds { for node in nodes { root.add(node) } }, 1)
        XCTAssertEqual(root.children?.count, nodes.count)
        XCTAssertTrue(nodes.allSatisfy { $0.parent === root })
        // ブックマーク 10 万個の一覧（前は 4 秒）。列の幅は全部の文字が入る
        let (document, view) = try open("many.txt", (1 ... 100_000).map { $0 == 70_007 ? "the widest line of all WWWWWWWWWW" : "item \($0) text" }.joined(separator: "\n") + "\n")
        document.editor.toggleBookmarks(from: 0, to: 99_999)
        XCTAssertLessThan(seconds { view.bookmarkView(nil) }, 4)
        let panel = try XCTUnwrap(view.outlinePanel)
        defer { panel.close() }
        XCTAssertEqual(panel.listView.numberOfRows, 100_000)
        let widest = ceil(("the widest line of all WWWWWWWWWW" as NSString).size(withAttributes: [.font: PropPage.font]).width)
        XCTAssertTrue(panel.listView.tableColumns.contains { $0.width >= widest && $0.width < widest + 60 }, "\(panel.listView.tableColumns.map(\.width))・\(widest)")
    }

    /// 「すべて展開」：列の幅は最後に 1 回だけ測る（1 つ開くたびに測ると、2100 個のフォルダーで 9 秒）
    func testExpandingEveryFolderMeasuresTheColumnOnce() throws {
        final class Data: NSObject, NSOutlineViewDataSource, NSOutlineViewDelegate {
            let roots: [FileTreeNode] = (0 ..< 60).map { a in
                let folder = FileTreeNode(kind: .group, label: "d\(a)", path: "", item: nil)
                for b in 0 ..< 20 {
                    let inner = FileTreeNode(kind: .group, label: "e\(b)", path: "", item: nil)
                    for c in 0 ..< 5 { inner.add(FileTreeNode(kind: .file, label: "file \(a)-\(b)-\(c)" + (a == 41 && b == 7 && c == 2 ? " with a very long name.txt" : ""), path: "", item: nil)) }
                    folder.add(inner)
                }
                return folder
            }
            func outlineView(_ v: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int { item == nil ? roots.count : (item as? FileTreeNode)?.children?.count ?? 0 }
            func outlineView(_ v: NSOutlineView, child index: Int, ofItem item: Any?) -> Any { item == nil ? roots[index] : (item as! FileTreeNode).children![index] }
            func outlineView(_ v: NSOutlineView, isItemExpandable item: Any) -> Bool { (item as? FileTreeNode)?.children != nil }
        }
        let (_, view) = try open("tree.cpp", "int main()\n{\n}\n")
        CommandTable.perform(30930, from: view)
        XCTAssertTrue(waitUntil { view.outlinePanel?.isOpen == true })
        let panel = try XCTUnwrap(view.outlinePanel), outline = panel.treeView, data = Data()
        let saved = (outline.dataSource, outline.delegate)
        defer { (outline.dataSource, outline.delegate) = saved; outline.reloadData(); panel.close() }
        outline.dataSource = data
        outline.delegate = nil
        outline.reloadData()
        let start = Date()
        OutlineTreeView.batch(outline) { for folder in data.roots { outline.expandItem(folder, expandChildren: true) } }
        XCTAssertLessThan(Date().timeIntervalSince(start), 3)
        XCTAssertEqual(outline.numberOfRows, 60 * (1 + 20 * 6))
        let long = ceil(("file 41-7-2 with a very long name.txt" as NSString).size(withAttributes: [.font: PropPage.font]).width)
        XCTAssertGreaterThanOrEqual(outline.tableColumns[0].width, long + 3 * outline.indentationPerLevel, "一番広いものが入る")
    }

    // MARK: - D13：ヘルプの検索は、ページの飾りの設定（CSS）を見ない

    func testHelpSearchIgnoresStylesAndScripts() throws {
        XCTAssertEqual(HelpBook.plainText("a<style type=\"text/css\">\nb { margin: 0 }\n</style>c<!-- d\ne -->f<SCRIPT>\ng\n</SCRIPT>h<br>i&amp;j")
            .split(separator: " ").joined(separator: " "), "a c f h i&j")
        let book = try XCTUnwrap(HelpBook.shared)
        for word in ["margin", "border-collapse", "text-align"] {
            for topic in book.search(word) {
                let html = try String(contentsOf: book.url(for: topic.path), encoding: .utf8)
                    .replacingOccurrences(of: "(?is)<!--.*?-->|<style.*?</style>|<script.*?</script>|<[^>]*>", with: " ", options: .regularExpression)
                XCTAssertTrue(html.lowercased().contains(word) || topic.title.lowercased().contains(word), "\(word)：\(topic.title) の本文にはない")
            }
        }
        XCTAssertFalse(book.search("ブックマーク").isEmpty, "ふつうの語は見つかる")
    }

    // MARK: - D15：タブの名前（VoiceOver）

    func testTabElementsStayAlive() throws {
        let objects = (0 ..< 3).map { _ in NSObject() }
        var tabs = objects.enumerated().map { TabBarView.Tab(id: ObjectIdentifier($1), title: "タブ\($0).txt", toolTip: "", path: "") }
        let bar = TabBarView(settings: TabBarView.Settings())
        bar.frame = NSRect(x: 0, y: 0, width: 600, height: 24)
        bar.setTabs(tabs, selected: tabs[1].id)
        bar.layoutSubtreeIfNeeded()
        func elements() -> [TabBarView.TabElement] { (bar.accessibilityChildren() ?? []).compactMap { $0 as? TabBarView.TabElement } }
        weak var first: TabBarView.TabElement?
        autoreleasepool {
            first = elements().first
            XCTAssertEqual(elements().map { $0.accessibilityLabel() }, ["タブ0.txt", "タブ1.txt", "タブ2.txt"])
        }
        XCTAssertNotNil(first, "渡したあとも残っている（前はすぐに消えて、名前のない要素になった）")
        XCTAssertEqual(first?.accessibilityLabel(), "タブ0.txt")
        XCTAssertEqual(first?.accessibilityRole(), .radioButton)
        XCTAssertTrue(elements().first === first, "同じタブは同じ要素")
        // 名前が変わる・閉じる
        tabs[0] = TabBarView.Tab(id: tabs[0].id, title: "新しい名前.txt", toolTip: "", path: "")
        bar.setTabs(tabs, selected: tabs[1].id)
        XCTAssertEqual(elements().first?.accessibilityLabel(), "新しい名前.txt")
        XCTAssertTrue(elements().first === first)
        autoreleasepool {
            bar.setTabs(Array(tabs.dropFirst()), selected: tabs[1].id)
            XCTAssertEqual(elements().map { $0.accessibilityLabel() }, ["タブ1.txt", "タブ2.txt"])
        }
        XCTAssertNil(first, "閉じたタブの要素は残さない")
        // 押すと切り替わる
        var selected: ObjectIdentifier?
        bar.onSelect = { selected = $0 }
        XCTAssertTrue(elements().last?.accessibilityPerformPress() == true)
        XCTAssertEqual(selected, tabs[2].id)
    }

    // MARK: - D18：ブックマークはミニマップにもすぐ出る

    func testMiniMapFollowsBookmarks() throws {
        try withCommon(["bDispMiniMap": "1"]) {
            MiniMapSettings.forget()
            let savedKey = EditorCore.searchSettings
            defer { MiniMapSettings.forget(); EditorCore.searchSettings = savedKey }
            let (document, view) = try open("map-marks.txt", lines(100))
            let controller = try XCTUnwrap(document.editorWindowController)
            NotificationCenter.default.post(name: WindowBarSettings.didChangeNotification, object: nil)
            let map = try XCTUnwrap(controller.paneArea.miniMap?.mapView)
            /// 後台のテストでは needsDisplay が読めないので、描き直しの回数で見る
            func redrawn(_ name: String, marks: Int, _ body: () -> Void) {
                spin(0.05)
                let before = map.fullInvalidationCount
                body()
                XCTAssertEqual((0 ..< 100).filter { document.editor.isBookmarked($0) }.count, marks, name)
                XCTAssertGreaterThan(map.fullInvalidationCount, before, "\(name)：ミニマップも描き直す")
            }
            view.setCaret(pos(4, 0))
            redrawn("設定", marks: 1) { view.bookmarkSet(nil) }
            redrawn("解除", marks: 0) { view.bookmarkSet(nil) }
            redrawn("該当行マーク", marks: 11) {
                view.searchState.key = "row1\\d? "	// row1・row10〜19
                view.searchState.options = [.regularExpression]
                view.searchState.sequence = EditorCore.searchKeySequence
                view.bookmarkPattern(nil)
            }
            redrawn("全解除", marks: 0) { view.bookmarkReset(nil) }
        }
    }

    // MARK: - D19：上書きモードの TAB

    func testTabOverwritesTheNextCharacter() throws {
        let (_, view) = try open("overwrite.txt", "abcdef\n漢字あ\nend\n")
        view.document.insertMode = false
        func check(_ name: String, _ text: String, _ caret: EditorPosition, _ body: () -> Void) {
            let before = view.document.text
            body()
            XCTAssertEqual(view.document.text, text, name)
            XCTAssertTrue(same(view.caret, caret), "\(name)：\(view.caret)")
            XCTAssertTrue(view.document.canUndo, name)
            view.undo(nil)
            XCTAssertEqual(view.document.text, before, "\(name)：1 回で元に戻る")
        }
        view.setCaret(pos(0, 2))
        check("次の 1 字を TAB に", "ab\tdef\n漢字あ\nend\n", pos(0, 3)) { run(view, "insertTab:") }
        view.setCaret(pos(1, 0))
        check("全角", "abcdef\n\t字あ\nend\n", pos(1, 1)) { run(view, "insertTab:") }
        view.setCaret(pos(0, 6))
        check("行末では入れるだけ", "abcdef\t\n漢字あ\nend\n", pos(0, 7)) { run(view, "insertTab:") }
        view.setCaret(pos(0, 2))
        check("選択があれば字下げ", "ab\tdef\n漢字あ\nend\n", pos(0, 3)) {
            view.setSelection(from: pos(0, 2), to: pos(0, 3))
            run(view, "insertTab:")
            view.clearSelection()
            view.setCaret(pos(0, 3))
        }
        // 挿入モードでは入れるだけ
        view.document.insertMode = true
        view.setCaret(pos(0, 2))
        check("挿入モード", "ab\tcdef\n漢字あ\nend\n", pos(0, 3)) { run(view, "insertTab:") }
        // TAB のかわりに空白を入れる設定：消すのは 1 字
        try withType(view, ["bInsSpace": "1"]) {
            view.document.insertMode = false
            view.setCaret(pos(0, 2))
            let width = view.document.tabText(at: view.document.layoutPosition(of: pos(0, 2)).x).utf16.count
            XCTAssertGreaterThan(width, 1)
            check("空白", "ab" + String(repeating: " ", count: width) + "def\n漢字あ\nend\n", pos(0, 2 + width)) { run(view, "insertTab:") }
        }
    }

    // MARK: - D20：幅 0 の選択・段落の移動

    /// 先頭の行の ⇧↑・最後の行の ⇧↓ のあとは、幅 0 の選択がある（原版）：カーソル行や次の文字には何もしない
    func testCommandsOnAnEmptySelectionLeaveTheLine() throws {
        try withBoard { board in
            let text = "first line\nsecond\nlast line"
            for (place, caret, key) in [("先頭の行", pos(0, 4), "moveUpAndModifySelection:"), ("最後の行", pos(2, 4), "moveDownAndModifySelection:")] {
                func check(_ name: String, _ expected: String = text, copied: String? = nil, _ body: (EditorTextView) -> Void) throws {
                    let (document, view) = try open("empty.txt", text)
                    view.pasteboard = board
                    board.clearContents()
                    board.setString("前の中身", forType: .string)
                    view.setCaret(caret)
                    view.doCommand(by: Selector(key))
                    XCTAssertTrue(same(view.caret, caret), "\(place)・\(name)：動かない")
                    body(view)
                    XCTAssertEqual(view.document.text, expected, "\(place)・\(name)")
                    XCTAssertTrue(same(view.caret, caret) || expected != text, "\(place)・\(name)：\(view.caret)")
                    if let copied { XCTAssertEqual(board.string(forType: .string), copied, "\(place)・\(name)") }
                    document.updateChangeCount(.changeCleared)
                    document.close()
                    documents.removeAll { $0 === document }
                }
                try check("切り取り", copied: "") { $0.cut(nil) }
                try check("コピー", copied: "") { $0.copy(nil) }
                try check("Delete") { self.run($0, "deleteForward:") }
                try check("BackSpace") { self.run($0, "deleteBackward:") }
                // 打った文字は入る。上書きモードでも、次の文字は消さない
                let typed = place == "先頭の行" ? "firsXt line\nsecond\nlast line" : "first line\nsecond\nlastX line"
                let row = place == "先頭の行" ? text.replacingOccurrences(of: "first", with: "firsXt") : typed
                try check("上書きモードで打つ", row) { view in
                    view.document.insertMode = false
                    self.type(view, "X")
                    view.document.insertMode = true
                }
            }
        }
    }

    /// ⇧Tab：幅 0 の選択なら、その行の字下げを減らす（原版 Command_UNINDENT）
    func testUnindentOnAnEmptySelection() throws {
        let (_, view) = try open("unindent.txt", "\tabc\nnext\n")
        view.setCaret(pos(0, 3))
        run(view, "moveUpAndModifySelection:", "insertBacktab:")
        XCTAssertEqual(view.document.text, "abc\nnext\n")
    }

    /// 全選択のあとの ⇧↑：最後の行からではなく、全選択の終わりから
    func testSelectionAfterSelectAll() throws {
        let (_, view) = try open("all.txt", "one\ntwo\nthree")
        view.setCaret(pos(1, 1))
        view.selectAll(nil)
        XCTAssertEqual(selected(view), "one\ntwo\nthree")
        run(view, "moveUpAndModifySelection:")
        // 選択の起点は文書の先頭のまま、終わりはキャレットのあった行の 1 つ上（原版 Command_UP）
        XCTAssertEqual(selected(view), "o", "キャレットの桁（1）を保つ")
        view.setCaret(pos(0, 2))
        view.selectAll(nil)
        run(view, "moveUpAndModifySelection:")
        XCTAssertEqual(selected(view), "one\ntwo\nthree", "動けなければ全選択のまま")
    }

    /// 折り返した行の行末からの「次の段落へ」・行き先のない移動
    func testParagraphMoves() throws {
        let (_, view) = try open("paragraph.txt", "aaaaaaaaaabbbbbbbbbbcccc\n\nsecond\n\nlast")
        wrap(view, 10)
        view.setCaret(pos(0, 0))
        run(view, "moveToRightEndOfLine:")
        XCTAssertEqual(view.caretLayout.line, 0)
        XCTAssertTrue(view.caretAtLineEnd, "折り返した行の行末")
        CommandTable.perform(30382, from: view)	// F_GONEXTPARAGRAPH
        XCTAssertEqual(view.caret.line, 1, "段落の終わりの空の行：\(view.caret)")
        // 最後の行のあとへは行かない：選択はそのまま
        view.setSelection(from: pos(4, 0), to: pos(4, 3))
        CommandTable.perform(30382, from: view)
        if view.document.paragraphTarget(fromLine: 4, next: true) < 0 {
            XCTAssertEqual(selected(view), "las", "行き先がなければ選択も残る")
        }
    }

    /// 矩形選択への貼り付け：最初の行が空なら何も入れない（選択もそのまま）
    func testPastingAnEmptyFirstLineIntoABox() throws {
        try withBoard { board in
            let (_, view) = try open("box-paste.txt", "abcdef\nghijkl\nmnopqr\n")
            view.pasteboard = board
            view.setBoxSelection(EditorBoxRange(top: 0, bottom: 1, left: Int(view.charWidth) * 1, right: Int(view.charWidth) * 3))
            board.setString("\nxyz", forType: .string)
            view.paste(nil)
            XCTAssertEqual(view.document.text, "abcdef\nghijkl\nmnopqr\n")
            XCTAssertEqual(box(view), [0, 1, 1, 3])
            XCTAssertTrue(view.document.isModified, "原版は変更ありにする")
            board.clearContents()
            board.setString("X\nyz", forType: .string)
            view.paste(nil)
            XCTAssertEqual(view.document.text, "aXbcdef\ngXhijkl\nmnopqr\n", "ふつうは各行の矩形の左に最初の行を入れる（選んだ文字は残る。原版 Command_INDENT）")
        }
    }

    // MARK: - D21：マウスの矩形選択

    /// Windows 版の 156 回のドラッグで分かった決まり：文字の上ならいちばん近い文字の境目、行末より右は半角の桁、
    /// 最後の行より下は最後の行、折り返し桁より右へは行かない
    func testBoxSelectionByTheMouse() throws {
        let (_, view) = try open("box-mouse.txt", "漢字かな交じり文\nabcdefghijkl\nxy\n\nlast line here")
        for (name, from, to, want) in [
            ("全角の途中（左寄り）", (1, 0.0), (0, 2.9), [0, 1, 0, 2]),
            ("全角の途中（右寄り）", (1, 0.0), (0, 3.1), [0, 1, 0, 4]),
            ("半角", (1, 2.0), (4, 5.4), [1, 4, 2, 5]),
            ("行末より右は半角の桁", (1, 1.0), (2, 7.6), [1, 2, 1, 8]),
            ("右から左へ", (1, 9.0), (4, 3.0), [1, 4, 3, 9]),
            ("最後の行より下", (1, 1.0), (9, 4.0), [1, 4, 1, 4]),
        ] as [(String, (Int, CGFloat), (Int, CGFloat), [Int])] {
            view.clearSelection()
            view.setCaret(pos(0, 0))
            dragBox(view, from: point(view, from.0, from.1), to: point(view, to.0, to.1))
            XCTAssertEqual(box(view), want, name)
            // キャレットも矩形の角：続けて ⇧ と矢印で伸ばせる（前は文字の所に戻って、矩形が消えた）
            XCTAssertEqual(view.caretLayout.line, to.0 > 4 ? 4 : to.0, name)
            let before = box(view)
            run(view, "moveLeftAndModifySelection:")
            XCTAssertNotNil(box(view), "\(name)：⇧← のあとも矩形")
            XCTAssertNotEqual(box(view), before, name)
        }
        // 折り返し桁より右へは行かない
        wrap(view, 20)
        view.clearSelection()	// 選択範囲の中から始めると、⌥ を押していても文字のドラッグになる（原版と同じ）
        dragBox(view, from: point(view, 1, 1), to: point(view, 2, 60))
        XCTAssertEqual(box(view), [1, 2, 1, 20])
        // 動かさずに離したら選択なし
        view.clearSelection()
        click(view, point(view, 1, 3), flags: .option)
        XCTAssertNil(box(view))
    }

    /// 折り返した行の行末より右をクリックしただけでは、選択にならない（マクロの IsTextSelected も）
    func testClickingBesideAWrappedRowSelectsNothing() throws {
        let (document, view) = try open("wrapped.txt", "aaaaaaaaaabbbbbbbbbbcccc\nend\n")
        wrap(view, 10)
        click(view, point(view, 0, 14))
        XCTAssertEqual(view.caretLayout.line, 0)
        XCTAssertEqual(view.macroIsTextSelected, 0)
        XCTAssertFalse(view.hasSelection)
        run(view, "moveRightAndModifySelection:")
        XCTAssertEqual([view.caretLayout.line, Int(view.caretLayout.x)], [1, 0], "⇧→ は次の行の先頭へ（原版と同じ。同じ文字の前なので何も選ばない）")
        XCTAssertEqual(selected(view), "")
        run(view, "moveRightAndModifySelection:")
        XCTAssertEqual(selected(view), "b", "もう一度で、次の行の先頭の文字")
        // 分割したペインにも同じ位置が渡る
        view.clearSelection()
        click(view, point(view, 0, 14))
        let controller = try XCTUnwrap(document.editorWindowController)
        controller.toggleSplit(EditorTextView.splitVCode)
        for index in controller.splitState.visiblePanes {
            XCTAssertEqual(controller.panes[index].caretLayout.line, 0, "ペイン \(index)")
            XCTAssertEqual(controller.panes[index].macroIsTextSelected, 0, "ペイン \(index)")
        }
    }

    // MARK: - Windows 版との対照（編集コマンドの乱数の列）で見つかった、選択の小さな違い

    /// 「abc」を探して次の一致を選ぶ
    private func search(_ view: EditorTextView, _ key: String) {
        view.setSearchKey(key, options: EditorSearchOptions())
        view.searchNextCommand()
    }

    /// 動けない ⇧ の移動では、選択はそのまま（B18 を直したときに、検索で見つけた文字の選択が消えるようになっていた）
    func testMovesThatCannotMoveKeepTheSelection() throws {
        let (_, view) = try open("keep.txt", "head one\nmiddle\nlast tail")
        for (key, selectors) in [
            ("head", ["moveUpAndModifySelection:", "pageUpAndModifySelection:", "moveParagraphBackwardAndModifySelection:", "moveLeftAndModifySelection:",
                      "moveWordLeftAndModifySelection:"]),
            ("tail", ["moveDownAndModifySelection:", "pageDownAndModifySelection:", "moveParagraphForwardAndModifySelection:"]),
        ] {
            for selector in selectors {
                view.setCaret(pos(0, 0))
                search(view, key)
                XCTAssertEqual(selected(view), key)
                run(view, selector)
                XCTAssertEqual(selected(view), key, "検索のあとの \(selector)")
                // ダブルクリックの単語（キャレットは単語の終わり）
                if key == "tail" {
                    let at = point(view, 2, 6)
                    for n in 1 ... 2 {
                        view.mouseDown(with: mouse(.leftMouseDown, view, at, clicks: n))
                        view.mouseUp(with: mouse(.leftMouseUp, view, at, clicks: n))
                    }
                    XCTAssertEqual(selected(view), key)
                    run(view, selector)
                    XCTAssertEqual(selected(view), key, "ダブルクリックのあとの \(selector)")
                }
            }
        }
        // 動ける移動・いつも選択をキャレットに合わせる移動（→・行末）は変わる
        view.setCaret(pos(0, 0))
        search(view, "tail")
        run(view, "moveRightAndModifySelection:")
        XCTAssertEqual(selected(view), "t")
        view.setCaret(pos(0, 0))
        search(view, "last")
        run(view, "moveToEndOfLineAndModifySelection:")
        XCTAssertEqual(selected(view), "last tail")
        // 全選択のあと、動けない ⇧PageUp・⇧←
        view.setCaret(pos(0, 0))
        for selector in ["pageUpAndModifySelection:", "moveLeftAndModifySelection:"] {
            view.selectAll(nil)
            run(view, selector)
            XCTAssertEqual(selected(view), view.document.text, selector)
        }
    }

    /// 選択がないとき：動けない ⇧ の移動は幅 0 の選択を始める（原版 BeginSelectArea）。いつも選択をキャレットに合わせる移動は選択なし
    func testMovesThatCannotMoveBeginAnEmptySelection() throws {
        let (_, view) = try open("begin.txt", "abc\n")
        for (selector, at, want) in [
            ("moveLeftAndModifySelection:", pos(0, 0), 1), ("moveWordLeftAndModifySelection:", pos(0, 0), 1), ("pageUpAndModifySelection:", pos(0, 2), 1),
            ("moveUpAndModifySelection:", pos(0, 2), 1), ("moveDownAndModifySelection:", pos(1, 0), 1), ("moveToEndOfLineAndModifySelection:", pos(0, 3), 0),
            // [EOF] だけの行：行頭へは何もしない、単語の右端へは選択を始めるだけ、→ は選択なし
            ("moveToBeginningOfLineAndModifySelection:", pos(1, 0), 0), ("moveWordRightAndModifySelection:", pos(1, 0), 1),
            ("moveRightAndModifySelection:", pos(1, 0), 0),
        ] {
            view.setCaret(at)
            run(view, selector)
            XCTAssertEqual(view.macroIsTextSelected, want, "\(selector)（\(at.line):\(at.column)）")
            XCTAssertFalse(view.hasSelection, selector)
            XCTAssertTrue(same(view.caret, at), selector)
        }
        // その幅 0 の選択は、⇧ なしの移動で終わる（動けなくても。前は残って、次の Delete が効かなかった）
        view.setCaret(pos(0, 1))
        run(view, "moveUpAndModifySelection:", "moveUp:", "deleteForward:")
        XCTAssertEqual(view.document.text, "ac\n")
    }

    /// 行末より右（改行の上）に置いたキャレットから選択を始めただけでは、何も選ばれない
    func testSelectionBeyondTheLineEndStartsEmpty() throws {
        let (_, view) = try open("beyond.txt", "abc\ndef\n")
        view.macroMoveCursor(line: 0, column: 4, option: 0, layout: false)
        XCTAssertNotNil(view.caretLayoutOverride, "行末より右")
        view.beginSelection(nil)
        XCTAssertNil(view.selection)
        XCTAssertEqual(view.macroIsTextSelected, 1)
        view.clearSelection()
    }

    /// [EOF] だけの行での矩形選択の移動：行頭へ・単語の右端へは、矩形を始めるだけ（点の矩形のまま。原版）
    func testBoxMovesOnTheEndOfFileRow() throws {
        let (_, view) = try open("eof-box.txt", "abc\ndef\n")
        for code in [30532, 30530, 30521] {	// 行頭・改行単位の行頭・単語の右端（矩形選択）
            view.clearSelection()
            view.setCaret(pos(2, 0))
            CommandTable.perform(code, from: view)
            XCTAssertEqual(view.macroIsTextSelected, 2, "\(code)：点の矩形")
            // 上から広げた矩形はそのまま
            view.clearSelection()
            view.setCaret(pos(0, 0))
            CommandTable.perform(30510, from: view)
            run(view, "moveDown:", "moveDown:")
            XCTAssertEqual(box(view), [0, 2, 0, 0], "\(code)")
            CommandTable.perform(code, from: view)
            XCTAssertEqual(box(view), [0, 2, 0, 0], "\(code)")
            CommandTable.perform(30533, from: view)	// 行末
            XCTAssertEqual(view.macroIsTextSelected, 2, "\(code)")
        }
        // マクロの GoLineTop(0)・(4)・(8)：[EOF] だけの行では何もしない（選択もそのまま）。GoLineTop(1) は選択を取り消す
        view.clearSelection()
        view.setSelection(from: pos(1, 1), to: pos(2, 0))
        for flags in [0, 4, 8] {
            view.macroGoLineTop(lparam: flags, select: false)
            XCTAssertEqual(selected(view), "ef\n", "GoLineTop(\(flags))")
        }
        view.macroGoLineTop(lparam: 1, select: false)
        XCTAssertEqual(selected(view), "")
    }

    /// 矩形選択の間の ⇧ の移動・マクロの選択しながらの移動は、点の矩形からでも矩形を広げる（普通の選択に変わっていた）
    func testSelectingMovesExtendTheBox() throws {
        let (_, view) = try open("extend-box.txt", "abcdef\nabcdef\nabcdef\n")
        let unit = Int(view.charWidth)
        for (name, want, move) in [
            ("⇧→", [0, 0, 2, 3], { self.run(view, "moveRightAndModifySelection:") }),
            ("⇧行末", [0, 0, 2, 6], { self.run(view, "moveToEndOfLineAndModifySelection:") }),
            ("MoveCursor(…, 1)", [0, 2, 2, 5], { view.macroMoveCursor(line: 2, column: 5, option: 1, layout: false) }),
            ("MoveCursorLayout(…, 1)", [0, 1, 2, 4], { view.macroMoveCursor(line: 1, column: 4 * unit, option: 1, layout: true) }),
            ("GoLineEnd(4)", [0, 0, 2, 6], { view.macroGoLineEnd(lparam: 4, select: false) }),
            ("GoLineTop(4)", [0, 0, 0, 2], { view.macroGoLineTop(lparam: 4, select: false) }),
        ] as [(String, [Int], () -> Void)] {
            view.clearSelection()
            view.setCaret(pos(0, 2))
            CommandTable.perform(30510, from: view)	// 矩形範囲選択開始
            move()
            XCTAssertTrue(view.isBoxSelection, name)
            XCTAssertEqual(box(view), want, name)
        }
        // ⌥クリックして動かさずに離したら、矩形選択は終わり（原版 OnLBUTTONUP）：続く ⇧→ は普通の選択
        view.clearSelection()
        click(view, point(view, 1, 3), flags: .option)
        XCTAssertFalse(view.isBoxSelection)
        run(view, "moveRightAndModifySelection:")
        XCTAssertEqual(selected(view), "d")
        XCTAssertNil(box(view))
    }

    /// 矩形選択の「ファイルの先頭へ」は同じ桁（短い行でも）、「ファイルの最後へ」は動けなくても点の矩形のまま
    func testBoxToTheTopAndTheEndOfTheFile() throws {
        let (_, view) = try open("box-ends.txt", "ab\nlonger line\nlast")
        view.setCaret(pos(1, 6))
        CommandTable.perform(30550, from: view)
        XCTAssertEqual(box(view), [0, 1, 6, 6])
        XCTAssertEqual(view.caretLayout.line, 0)
        run(view, "moveDown:")
        XCTAssertEqual(view.caretLayout.line, 1)
        XCTAssertEqual(CGFloat(view.caretLayout.x), 6 * view.charWidth, "続く ↓ も同じ桁")
        XCTAssertEqual(view.macroIsTextSelected, 0, "起点に戻ったら選択なし")
        view.clearSelection()
        view.setCaret(pos(2, 2))
        CommandTable.perform(30551, from: view)
        XCTAssertEqual(view.macroIsTextSelected, 2)
        XCTAssertTrue(same(view.caret, pos(2, 2)))
        // 1 行目の同じ桁が全角の途中でも、その桁のまま
        let (_, wide) = try open("box-wide.txt", "漢字\nabcdef")
        wide.setCaret(pos(1, 1))
        CommandTable.perform(30550, from: wide)
        XCTAssertEqual(box(wide), [0, 1, 1, 1])
    }

    /// 矩形選択からの「次を検索」は、矩形の後ろの角（下の行）から。見つからなければキャレットはそこに残る（原版）
    func testSearchNextFromABox() throws {
        let (_, view) = try open("box-search.txt", "abc abc\nabc abc\nabc abc\n")
        for (name, from, to) in [("下へ広げた矩形", (0, 1), (1, 3)), ("上へ広げた矩形", (1, 3), (0, 1))] as [(String, (Int, Int), (Int, Int))] {
            func select() {
                view.clearSelection()
                view.setCaret(pos(from.0, from.1))
                CommandTable.perform(30510, from: view)
                view.macroMoveCursor(line: to.0, column: to.1, option: 1, layout: false)
                XCTAssertEqual(box(view), [0, 1, 1, 3], name)
            }
            select()
            search(view, "abc")
            XCTAssertNil(box(view), name)
            XCTAssertEqual(selected(view), "abc", name)
            XCTAssertTrue(same(view.caret, pos(1, 4)), "\(name)：\(view.caret)")
            select()
            search(view, "zzz")
            XCTAssertNil(box(view), name)
            XCTAssertTrue(same(view.caret, pos(1, 3)), "\(name)、見つからない：\(view.caret)")
        }
    }

    /// 矩形選択を ← → で取り消すと、キャレットは左上・右下の角へ（行末まで。前は動かなかった）
    func testArrowsLeaveABoxAtItsCorners() throws {
        let (_, view) = try open("corners.txt", "abcdef\nab\nabcdef\n")
        for (from, to) in [(pos(0, 1), pos(2, 4)), (pos(2, 4), pos(0, 1)), (pos(0, 4), pos(2, 1))] {
            for (selector, want) in [("moveLeft:", pos(0, 1)), ("moveRight:", pos(2, 4))] {
                view.setCaret(from)
                CommandTable.perform(30511, from: view)	// 矩形選択を始める（ロックは設定による）
                view.clearSelection()
                view.setCaret(from)
                view.beginBoxSelection(lock: false)
                view.macroMoveCursor(line: to.line, column: to.column, option: 1, layout: false)
                XCTAssertEqual(box(view), [0, 2, 1, 4])
                run(view, selector)
                XCTAssertNil(box(view))
                XCTAssertTrue(same(view.caret, want), "\(selector)：\(view.caret)")
            }
        }
        // 右下の角の行が短ければ行末
        view.setCaret(pos(0, 1))
        view.beginBoxSelection(lock: false)
        view.macroMoveCursor(line: 1, column: 5 * Int(view.charWidth), option: 1, layout: true)
        run(view, "moveRight:")
        XCTAssertTrue(same(view.caret, pos(1, 2)), "\(view.caret)")
        XCTAssertNil(view.caretLayoutOverride)
    }

    /// 移動履歴：最後の行より下になった印は文書の終わりへ。置換・すべて置換の前の場所へも戻れる（原版）
    func testMoveHistoryAfterReplacing() throws {
        let (_, view) = try open("history.txt", (0 ..< 30).map { "line \($0) x" }.joined(separator: "\n"))
        func replaceOptions() -> EditorReplaceOptions { EditorReplaceOptions() }
        view.setCaret(pos(25, 4))
        view.jumpHistorySet(nil)
        view.setSelection(from: pos(10, 0), to: view.document.endPosition)
        run(view, "deleteBackward:")
        view.setCaret(pos(0, 0))
        view.jumpHistoryPrev(nil)
        XCTAssertTrue(same(view.caret, view.document.endPosition), "\(view.caret)")
        // すべて置換：前へで元の場所
        view.setCaret(pos(4, 3))
        view.setSearchKey("x", options: EditorSearchOptions())
        XCTAssertEqual(view.replaceAllCommand("yy", options: replaceOptions()), 10)
        XCTAssertFalse(same(view.caret, pos(4, 3)))
        view.jumpHistoryPrev(nil)
        XCTAssertTrue(same(view.caret, pos(4, 3)), "すべて置換の前の場所：\(view.caret)")
        // 置換：探し始めた場所と、置き換えた文字の後ろ
        view.setCaret(pos(2, 0))
        view.setSearchKey("yy", options: EditorSearchOptions())
        view.replaceCommand("z", options: replaceOptions())
        XCTAssertEqual(selected(view), "yy")
        XCTAssertEqual(view.caret.line, 3)
        view.jumpHistoryPrev(nil)
        XCTAssertTrue(same(view.caret, pos(2, 8)), "置き換えた文字の後ろ：\(view.caret)")
        view.jumpHistoryPrev(nil)
        XCTAssertTrue(same(view.caret, pos(2, 0)), "探し始めた場所：\(view.caret)")
    }

    /// 行頭での幅 0 の選択の逆インデント：対象の行がないので何も変えず、選択も幅 0 のまま（原版 Command_UNINDENT）
    func testUnindentKeepsAnEmptySelection() throws {
        let (_, view) = try open("empty-unindent.txt", "\tabc\nnext\n")
        view.setCaret(pos(0, 0))
        run(view, "moveUpAndModifySelection:")
        XCTAssertEqual(view.macroIsTextSelected, 1)
        run(view, "insertBacktab:")
        XCTAssertEqual(view.document.text, "\tabc\nnext\n")
        XCTAssertEqual(view.macroIsTextSelected, 1)
    }

    /// 動けない → でも、上下の移動で保つ桁は今の桁になる（原版 Command_RIGHT）
    func testRightAtTheEndForgetsTheColumn() throws {
        let (_, view) = try open("column.txt", "a long first line\nab")
        view.setCaret(pos(0, 10))
        run(view, "moveDown:", "moveUp:")
        XCTAssertTrue(same(view.caret, pos(0, 10)), "↓↑ は元の桁")
        run(view, "moveDown:", "moveRight:", "moveUp:")
        XCTAssertTrue(same(view.caret, pos(0, 2)), "\(view.caret)")
    }

    /// ⇧ を押しながらの変更行への移動：見つかれば選択が広がり、見つからなければ選択はそのまま
    func testSelectingToTheNextChangedLine() throws {
        let (_, view) = try open("changed.txt", "one\ntwo\nthree\nfour\n")
        view.setCaret(pos(0, 1))
        CommandTable.perform(30484, from: view)
        XCTAssertEqual(view.macroIsTextSelected, 0, "変更行がない：選択を始めない")
        view.setSelection(from: pos(0, 0), to: pos(0, 2))
        CommandTable.perform(30484, from: view)
        XCTAssertEqual(selected(view), "on")
        view.setCaret(pos(2, 0))
        type(view, "x")
        view.setCaret(pos(0, 1))
        CommandTable.perform(30484, from: view)
        XCTAssertEqual(selected(view), "ne\ntwo\n")
    }

    // MARK: - Windows 版とのでたらめな順番の対照で残っていた違い

    /// 起点に戻って選択がない矩形選択のあと：単語の削除・BackSpace は普通の命令で、消す文字がなければ選択も残らない
    func testDeletingAfterAnEmptiedBox() throws {
        let (_, view) = try open("emptied-box.txt", "abc def ghi\n")
        func empty(_ at: EditorPosition) {
            view.clearSelection()
            view.setCaret(at)
            for code in [30514, 30513] { CommandTable.perform(code, from: view) }	// ⌥⇧→・⌥⇧←
            XCTAssertEqual(view.macroIsTextSelected, 0)
            XCTAssertTrue(view.isBoxSelection)
        }
        empty(pos(0, 4))
        CommandTable.perform(30231, from: view)	// 単語の右端まで削除
        XCTAssertEqual(view.document.text, "abc ghi\n")
        XCTAssertEqual(view.macroIsTextSelected, 0)
        XCTAssertFalse(view.isBoxSelection)
        empty(pos(0, 7))
        CommandTable.perform(30230, from: view)	// 単語の左端まで削除
        XCTAssertEqual(view.document.text, "abc \n")
        XCTAssertFalse(view.isBoxSelection)
        empty(pos(0, 3))
        run(view, "deleteBackward:", "moveRightAndModifySelection:")
        XCTAssertEqual(view.document.text, "ab \n")
        XCTAssertEqual(selected(view), " ", "BackSpace のあとの ⇧→ は普通の選択")
        // 点の矩形（⇧F6 の直後）は矩形選択中：実行しない
        view.clearSelection()
        view.setCaret(pos(0, 0))
        view.beginBoxSelection(lock: false)
        CommandTable.perform(30231, from: view)
        XCTAssertEqual(view.document.text, "ab \n")
        XCTAssertEqual(messages, ["（ビープ）"])
        // 文書の終わり：消す文字がない
        view.clearSelection()
        view.setCaret(view.document.endPosition)
        CommandTable.perform(30231, from: view)
        XCTAssertEqual(view.document.text, "ab \n")
        XCTAssertEqual(view.macroIsTextSelected, 0)
        XCTAssertEqual(messages, ["（ビープ）", "（ビープ）"])
    }

    /// 見つけて選んだ改行への入力・貼り付け・TAB・空白：その改行と置き換わる（前は置換のあとでは何も入らず、検索のあとの TAB は行のインデントになった）
    func testTypingOverAFoundNewline() throws {
        for (n, by) in ["置換", "次を検索", "前を検索"].enumerated() {
            for (action, put) in [("Q", "Q"), ("貼り付け", "P1"), ("TAB", "\t"), ("SPACE インデント", " "), ("消す", "")] {
                let (_, view) = try open("newline-\(n)-\(action).txt", "abc def\nxyz\n")
                view.setSearchKey(n == 0 ? #"\s"# : #"\n"#, options: .regularExpression)
                view.setCaret(pos(n == 2 ? 1 : 0, 0))
                if n == 0 { view.replaceCommand("_", options: EditorReplaceOptions()) } else if n == 1 { view.searchNextCommand() } else { view.searchPrevCommand() }
                let name = "\(by)・\(action)"
                XCTAssertEqual(selected(view), "\n", name)
                XCTAssertTrue(same(view.caret, pos(0, 7)), name)
                let range = view.macroLayoutSelection
                XCTAssertEqual([range.from.line, range.to.line], [0, 0], "\(name)：原版は同じ行の改行の後まで")
                switch action {
                case "TAB": run(view, "insertTab:")
                case "SPACE インデント": CommandTable.perform(30262, from: view)
                case "消す": run(view, "deleteForward:")
                case "貼り付け":
                    withBoard { board in
                        board.setString("P1", forType: .string)
                        view.pasteboard = board
                        run(view, "paste:")
                    }
                default: type(view, action)
                }
                XCTAssertEqual(view.document.text, "abc\(n == 0 ? "_" : " ")def\(put)xyz\n", name)
                XCTAssertTrue(same(view.caret, pos(0, 7 + put.count)), "\(name)：\(view.caret)")
            }
        }
        // ⇧→ で広げる：見つけた改行の始めから
        let (_, view) = try open("newline-extend.txt", "abc def\nxyz\n")
        view.setSearchKey(#"\s"#, options: .regularExpression)
        view.replaceCommand("_", options: EditorReplaceOptions())
        run(view, "moveRightAndModifySelection:", "moveRightAndModifySelection:")
        XCTAssertEqual(selected(view), "\nx")
    }

    /// 改行のない最後の行の逆インデントのあとの TAB：選んだ行のインデント（前は行の文字が TAB に置き換わって消えた）
    func testTabAfterUnindentingTheLastLine() throws {
        for (action, want) in [("insertTab:", "one\n\t two"), ("insertBacktab:", "one\n two")] {
            let (_, view) = try open("last-unindent-\(action.dropLast()).txt", "one\n\t two")
            view.setSelection(from: pos(1, 1), to: pos(1, 3))
            run(view, "insertBacktab:")
            XCTAssertEqual(view.document.text, "one\n two")
            run(view, action)
            XCTAssertEqual(view.document.text, action == "insertBacktab:" ? "one\ntwo" : want)
        }
    }

    /// 折り返した行の行末までの選択（1 行の中）への TAB・空白は、選んだ文字と置き換わる（前はその行のインデントになった）
    func testTabOverASelectionUpToAWrappedRowsEnd() throws {
        for (code, put) in [(30260, "\t"), (30262, " ")] {
            let (_, view) = try open("wrapped-\(code).txt", "abcdefghijklmnopqrstuvwxyz\n")
            wrap(view, 10)
            view.setCaret(pos(0, 2))
            CommandTable.perform(30433, from: view)	// ⇧End
            XCTAssertEqual(selected(view), "cdefghij")
            CommandTable.perform(code, from: view)
            XCTAssertEqual(view.document.text, "ab\(put)klmnopqrstuvwxyz\n", "\(code)")
            XCTAssertEqual(view.macroIsTextSelected, 0)
        }
        // 2 行にまたがる選択はインデント（折り返しの続きには入れない）
        let (_, view) = try open("wrapped-two.txt", "abcdefghijklmnopqrstuvwxyz\n")
        wrap(view, 10)
        view.setSelection(from: pos(0, 2), to: pos(0, 14))
        CommandTable.perform(30262, from: view)
        XCTAssertEqual(view.document.text, " abcdefghijklmnopqrstuvwxyz\n")
    }

    /// 折り返しの字下げがある行の逆インデントのあとの選択は、桁 0 から（原版 sSelectOld）
    func testSelectionAfterUnindentingAnIndentedRow() throws {
        let (_, view) = try open("indented.txt", "\t\tabc\tdef ghi jkl\nnext\n")
        try withType(view, ["nIndentLayout": "2"]) {	// 折り返し行インデント：論理行先頭
            wrap(view, 16)
            let first = Int(view.row(1).xs.first ?? 0)
            XCTAssertGreaterThan(first, 0, "折り返した行の字下げ")
            let from = view.position(row: 1, index: 1), to = view.position(row: 1, index: 2)
            view.setSelection(from: from, to: to)
            run(view, "insertBacktab:")
            let range = view.macroLayoutSelection
            XCTAssertEqual([range.from.line, range.from.x, range.to.line, range.to.x], [1, 0, 2, 0])
        }
    }

    /// 矩形選択で「ファイルの最後へ」：途中で桁が 0 になったら [EOF] だけの行まで行く（原版 Command_GOFILEEND の Command_DOWN）
    /// 空の行を行として選んでから ⇧←・⇧→（フリーカーソル）：行末より右のキャレットは、その行の頭より後ろ（前は次の行の頭のほうが起点になった）
    func testExtendingAnEmptyLineBeyondItsEnd() throws {
        try withCommon(["bIsFreeCursorMode": "1"]) {
            let (_, view) = try open("empty-line.txt", "a\n\nb\n")
            view.setCaret(pos(1, 0))
            CommandTable.perform(30403, from: view)	// 1 行選択
            XCTAssertEqual(selected(view), "\n")
            run(view, "moveLeftAndModifySelection:")
            XCTAssertEqual(selected(view), "\n")
            run(view, "moveRightAndModifySelection:")
            let range = view.macroLayoutSelection
            XCTAssertEqual([range.from.line, range.from.x, range.to.line, range.to.x], [1, 0, 1, Int(view.charWidth)])
        }
    }

    func testBoxToTheEndOfFileRow() throws {
        let (_, view) = try open("eof-down.txt", "abcdefghij\nabc\n\t\n")
        view.setCaret(pos(0, 3))
        CommandTable.perform(30551, from: view)
        XCTAssertEqual(box(view), [0, 3, 0, 3], "最後の行の TAB の先頭（桁 0）から、もう 1 行下へ")
        // 桁が 0 でなければ入らない
        view.clearSelection()
        view.setCaret(pos(0, 9))
        CommandTable.perform(30551, from: view)
        XCTAssertEqual(box(view), [0, 2, 9, 9])
        // その矩形から ↓：選択をやめるだけで、[EOF] だけの行へは行かない（原版 Cursor_UPDOWN は選択を取り消す前に調べる）
        view.selectingLock = false
        run(view, "moveDown:")
        XCTAssertNil(box(view))
        XCTAssertEqual(view.caret.line, 2)
        run(view, "moveDown:")
        XCTAssertEqual(view.caret.line, 3, "矩形選択でなければ行く")
    }

    /// フリーカーソル：改行の上（行の幅 + 1 点）から → は、改行の右の桁へ（前は 1 点右にずれた桁で、空白が 1 つ多く入った）
    func testRightFromTheNewlineMark() throws {
        try withCommon(["bIsFreeCursorMode": "1"]) {
            let (_, view) = try open("mark-right.txt", "x\nabc\n")
            view.macroMoveCursor(line: 0, column: 2, option: 0, layout: false)
            XCTAssertEqual(view.caretLayout.x, Int(view.row(0).xs.last ?? 0) + 1, "改行の上")
            run(view, "moveRight:")
            XCTAssertEqual(view.caretLayout.x, 2 * view.layoutUnit)
            type(view, "y")
            XCTAssertEqual(view.document.text, "x y\nabc\n")
        }
    }

    /// 折り返した行の行末から →：次の行の頭へ（同じ文字の前。原版 Command_RIGHT の MOVE_NEXTLINE_IMMEDIATELY）。前は 1 文字先へ行った
    func testRightFromAWrappedRowsEnd() throws {
        for free in ["0", "1"] {
            try withCommon(["bIsFreeCursorMode": free]) {
                let (_, view) = try open("wrapped-right-\(free).txt", "abcdefghijklmnopqrstuvwxyz\nx\n")
                wrap(view, 10)
                func end() {
                    view.clearSelection()
                    view.setCaret(pos(0, 2))
                    CommandTable.perform(30333, from: view)
                    XCTAssertTrue(view.caretAtLineEnd)
                    XCTAssertEqual(view.caretLayout.line, 0)
                }
                end()
                run(view, "moveRight:")
                XCTAssertTrue(same(view.caret, pos(0, 10)), "\(view.caret)")
                XCTAssertEqual([view.caretLayout.line, view.caretLayout.x], [1, 0])
                run(view, "moveRight:")
                XCTAssertTrue(same(view.caret, pos(0, 11)))
                end()
                run(view, "moveRightAndModifySelection:")
                XCTAssertEqual(view.caretLayout.line, 1)
                XCTAssertEqual(selected(view), "", "同じ文字の前なので文字は選ばれない")
                run(view, "moveRightAndModifySelection:")
                XCTAssertEqual(selected(view), "k")
                // 単語の右端へも、行末からは次の行の頭
                end()
                CommandTable.perform(30321, from: view)
                XCTAssertEqual([view.caretLayout.line, view.caretLayout.x], [1, 0])
                // 選択の終わりが行末なら、→ はその行末（⇧End のあと）
                view.setCaret(pos(0, 2))
                CommandTable.perform(30433, from: view)
                run(view, "moveRight:")
                XCTAssertEqual(view.macroIsTextSelected, 0)
                XCTAssertEqual([view.caretLayout.line, view.caretLayout.x], [0, 10 * view.layoutUnit])
            }
        }
    }

    /// ←・→ は、文字のない所だけの選択（行末より右・TAB の中）でも、選択をやめてその端へ動くだけ
    func testArrowsLeaveASelectionWithoutText() throws {
        try withCommon(["bIsFreeCursorMode": "1"]) {
            let (_, view) = try open("no-text.txt", "ab\n\tcd\n")
            let unit = view.layoutUnit
            for (line, from, to) in [(0, 4, 7), (0, 7, 4), (1, 1, 3), (1, 3, 1)] {
                for (selector, want) in [("moveLeft:", min(from, to)), ("moveRight:", max(from, to))] {
                    view.clearSelection()
                    view.macroMoveCursor(line: line, column: from * unit, option: 0, layout: true)
                    view.macroMoveCursor(line: line, column: to * unit, option: 1, layout: true)
                    XCTAssertNil(view.selection)
                    XCTAssertEqual(view.macroIsTextSelected, 1)
                    run(view, selector)
                    XCTAssertEqual(view.macroIsTextSelected, 0)
                    XCTAssertEqual([view.caretLayout.line, view.caretLayout.x], [line, want * unit], "\(line) 行 \(from)〜\(to) \(selector)")
                }
            }
        }
    }

    /// 前を検索・次を検索で見つからないとき、キャレットはそのまま（行末より右・折り返した行の行末でも）
    func testUnsuccessfulSearchKeepsTheCaretsPlace() throws {
        try withCommon(["bIsFreeCursorMode": "1"]) {
            let (_, view) = try open("keep-place.txt", "ab\nabcdefghijklmnopqrstuvwxyz\nx\n")
            wrap(view, 10)
            view.setSearchKey("ZZZ", options: EditorSearchOptions())
            for next in [true, false] {
                // 選択したまま（原版の前を検索はキャレットを動かさない。次を検索は選択の終わりへ）
                view.setCaret(pos(1, 0))
                view.macroMoveCursor(line: 0, column: 5 * view.layoutUnit, option: 1, layout: true)
                if next { view.searchNextCommand() } else { view.searchPrevCommand() }
                XCTAssertEqual(view.macroIsTextSelected, 0)
                XCTAssertEqual([view.caretLayout.line, view.caretLayout.x], next ? [1, 0] : [0, 5 * view.layoutUnit], "次 \(next)")
                // 折り返した行の行末
                view.setCaret(pos(1, 2))
                CommandTable.perform(30333, from: view)
                if next { view.searchNextCommand() } else { view.searchPrevCommand() }
                XCTAssertEqual([view.caretLayout.line, view.caretLayout.x], [1, 10 * view.layoutUnit], "次 \(next)")
            }
        }
    }

    /// 矩形選択からの置換は、上の行の角の点（左上ではなく、起点・キャレットのうち上のほう）から探す（原版 GetSelect().GetFrom()）
    func testReplacingFromABox() throws {
        for (from, to) in [(pos(0, 3), pos(1, 0)), (pos(1, 0), pos(0, 3))] {
            let (_, view) = try open("replace-box-\(from.line).txt", "ax ax\nax ax\n")
            view.setCaret(from)
            view.beginBoxSelection(lock: false)
            view.macroMoveCursor(line: to.line, column: to.column, option: 1, layout: false)
            XCTAssertEqual(box(view), [0, 1, 0, 3])
            view.setSearchKey("a", options: EditorSearchOptions())
            view.replaceCommand("Z", options: EditorReplaceOptions())
            XCTAssertEqual(view.document.text, "ax Zx\nax ax\n")
        }
    }

    /// 前の変更行へ：先頭の空行の行末より右からは、先頭へ戻る（原版はキャレットのロジック位置が (0,0) でなければ動く）
    func testPreviousChangedLineFromBeyondTheFirstLine() throws {
        try withCommon(["bIsFreeCursorMode": "1"]) {
            let (_, view) = try open("changed-top.txt", "a\nb")
            view.setCaret(pos(0, 1))
            run(view, "deleteBackward:")
            XCTAssertEqual(view.document.text, "\nb")
            view.macroMoveCursor(line: 0, column: view.layoutUnit, option: 0, layout: true)
            XCTAssertEqual(view.caretLayout.x, view.layoutUnit)
            CommandTable.perform(30394, from: view)
            XCTAssertEqual([view.caretLayout.line, view.caretLayout.x], [0, 0])
        }
    }

    /// F6：文字のない所だけの選択（行末より右）があるときは、起点を変えずにロックだけ切り替える（原版 IsTextSelected）
    func testBeginSelectKeepsASelectionWithoutText() throws {
        try withCommon(["bIsFreeCursorMode": "1"]) {
            let (_, view) = try open("lock.txt", "ab\ncd\n")
            view.macroMoveCursor(line: 0, column: 4 * view.layoutUnit, option: 0, layout: true)
            run(view, "moveRightAndModifySelection:")
            XCTAssertEqual(view.macroIsTextSelected, 1)
            XCTAssertNil(view.selection)
            view.beginSelection(nil)
            XCTAssertTrue(view.selectingLock)
            XCTAssertEqual(view.selectionAnchorLayoutPosition?.x, 4 * view.layoutUnit)
            // 点の矩形（⇧F6 の直後）でも矩形選択のまま、ロックだけやめる
            view.clearSelection()
            view.setCaret(pos(0, 1))
            CommandTable.perform(30510, from: view)
            view.beginSelection(nil)
            XCTAssertEqual(view.macroIsTextSelected, 2)
            XCTAssertFalse(view.selectingLock)
        }
    }

    /// マクロの折り返し桁の設定は、同じ桁でも、上下の移動で保つ桁を今の桁にする（原版 ChangeLayoutParam）
    func testWrapColumnMacroForgetsTheColumn() throws {
        let (_, view) = try open("wrap-column.txt", "a long first line\nab\n")
        wrap(view, 80)
        view.setCaret(pos(0, 10))
        run(view, "moveDown:")
        XCTAssertTrue(JSMacroRunner(view: view, source: "Editor.ChangeWrapColumn(80);", path: "t.js").run())
        run(view, "moveUp:")
        XCTAssertTrue(same(view.caret, pos(0, 2)), "\(view.caret)")
    }

    /// 選択のない「右の空白を削除」などは、空の行でも選択を残さない（原版 Command_TRIM の最後の DisableSelectArea）
    func testTrimmingAnEmptyRowLeavesNoSelection() throws {
        for code in [30280, 30281] {
            let (_, view) = try open("trim-\(code).txt", "")
            CommandTable.perform(code, from: view)
            XCTAssertEqual(view.macroIsTextSelected, 0, "\(code)")
            XCTAssertNil(view.selectionAnchor)
        }
    }

    /// 選択範囲内全行コピー：行末より右から始まる選択でも、その行から（原版 m_sSelect の行）
    func testCopyingLinesFromBeyondTheLineEnd() throws {
        try withCommon(["bIsFreeCursorMode": "1"]) {
            let (_, view) = try open("lines.txt", "one\ntwo\nthree\n")
            try withBoard { board in
                view.pasteboard = board
                view.macroMoveCursor(line: 0, column: 5 * view.layoutUnit, option: 0, layout: true)
                view.macroMoveCursor(line: 1, column: 1 * view.layoutUnit, option: 1, layout: true)
                view.copyLines(nil)
                XCTAssertEqual(board.string(forType: .string), "one\ntwo\n")
                XCTAssertEqual(selected(view), "one\ntwo\n")
            }
        }
    }

    // MARK: - B23：文字コードで読めないバイトのある文字のコピー・切り取り・ドラッグ（前はクリップボードが空になり、切り取りでは文字がなくなった）

    private static let brokenBytes = [UInt8]("ab漢字".utf8) + [0x97] + [UInt8]("cd\nef".utf8) + [0x97, 0x80] + [UInt8]("ghij\nkl\n".utf8)

    /// UTF-8 として読めないバイトが 3 つある文書（読めないバイトは、対になっていないサロゲート U+DC80〜DCFF の 1 文字）
    private func openBroken() throws -> (SakuraDocument, EditorTextView) {
        let url = workDir.appendingPathComponent("broken.txt"), key = SakuraDocument.encodingKey(url)
        try Data(Self.brokenBytes).write(to: url)
        SakuraDocument.requestedEncodings[key] = EditorEncoding(4)	// UTF-8
        defer { SakuraDocument.requestedEncodings.removeValue(forKey: key) }
        let opened = try open(url)
        XCTAssertEqual(units(opened.1.document.text).filter { $0 & 0xF800 == 0xD800 }, [0xDC97, 0xDC97, 0xDC80])
        return opened
    }

    private func units(_ text: String) -> [UInt16] {
        let string = text as NSString
        return (0 ..< string.length).map { string.character(at: $0) }
    }

    func testCopyingUndecodableBytes() throws {
        try withBoard { board in
            let (document, view) = try openBroken(), before = units(view.document.text)
            view.pasteboard = board
            // 全部を切り取って貼り付け：元のまま。ほかの App には U+FFFD に変えた文字
            run(view, "selectAll:", "cut:")
            XCTAssertEqual(view.document.text, "")
            XCTAssertEqual(board.string(forType: .string), "ab漢字\u{FFFD}cd\nef\u{FFFD}\u{FFFD}ghij\nkl\n")
            XCTAssertTrue(EditorTextView.hasPasteText(board))
            run(view, "paste:")
            XCTAssertEqual(units(view.document.text), before)
            let url = workDir.appendingPathComponent("broken-saved.txt")
            var saved = false
            document.save(to: url, ofType: "public.plain-text", for: .saveAsOperation) { error in
                XCTAssertNil(error)
                saved = true
            }
            XCTAssertTrue(waitUntil { saved })
            XCTAssertEqual([UInt8](try Data(contentsOf: url)), Self.brokenBytes, "保存しても元のバイトのまま")
            // 1 行のコピー（選択なし）
            view.setCaret(pos(1, 1))
            run(view, "copy:", "paste:")
            XCTAssertEqual(units(view.document.text), units("ab漢字") + [0xDC97] + units("cd\nef") + [0xDC97, 0xDC80] + units("ghij\nef") + [0xDC97, 0xDC80] + units("ghij\nkl\n"))
            view.undo(nil)
            // 矩形（2 行）。漢字は 2 桁、読めないバイトは 1 文字
            let row = view.row(1).xs
            view.setBoxSelection(EditorBoxRange(top: 0, bottom: 1, left: Int(row[1]), right: Int(row[4])))
            let boxText = units(view.document.boxText(try XCTUnwrap(view.validBoxRange)))
            XCTAssertTrue(boxText.contains(0xDC97))
            run(view, "copy:")
            view.setCaret(pos(2, 0))
            run(view, "paste:")
            view.setCaret(pos(2, 0))
            view.setBoxSelection(EditorBoxRange(top: 2, bottom: 3, left: 0, right: Int(row[4] - row[1])))
            XCTAssertEqual(units(view.document.boxText(try XCTUnwrap(view.validBoxRange))), boxText)
            view.undo(nil)
            XCTAssertEqual(units(view.document.text), before)
            // 読めないバイトのない文字は、今まで通り文字だけ
            view.setSelection(from: pos(0, 0), to: pos(0, 4))
            run(view, "copy:")
            XCTAssertEqual(board.types?.contains(EditorTextView.rawTextType), false)
            XCTAssertEqual(view.pasteboardText, "ab漢字")
            XCTAssertEqual(messages, [])
        }
    }

    /// 読めないバイトのある文字を矩形選択に貼る（各行に 1 行目が入る）・行単位の貼り付け・ほかの形式で読む
    func testPastingUndecodableBytesElsewhere() throws {
        try withBoard { board in
            let (_, view) = try openBroken(), broken = units("漢字") + [0xDC97] + units("c")
            view.pasteboard = board
            view.setSelection(from: pos(0, 2), to: pos(0, 6))
            run(view, "copy:")
            view.setBoxSelection(EditorBoxRange(top: 1, bottom: 2, left: 0, right: Int(view.charWidth)))
            run(view, "paste:")
            XCTAssertEqual(units(view.document.text), units("ab漢字") + [0xDC97] + units("cd\n") + broken + units("ef") + [0xDC97, 0xDC80] + units("ghij\n") + broken + units("kl\n"))
            view.undo(nil)
            XCTAssertEqual(view.macroGetClipboardByFormat("CF_UNICODETEXT", mode: -1, endMode: 2).utf16.map { $0 },
                           broken.flatMap { [$0 & 0xFF, $0 >> 8] })
            XCTAssertEqual(units(EditorTextView.limitStringLength(view.document.text(in: EditorRange(from: pos(0, 2), to: pos(0, 7))), 4)), broken)
            try withCommon(["bEnableLineModePaste": "1"]) {
                board.clearContents()
                XCTAssertTrue(EditorTextView.writeText(view.document.text(in: EditorRange(from: pos(0, 2), to: pos(0, 6))), column: false, line: true, on: board))
                XCTAssertEqual(units(try XCTUnwrap(view.grepPasteText())), broken + units(EditorCore.text(ofEol: view.document.newLineEol)))
            }
        }
    }

    func testDraggingUndecodableBytes() throws {
        var items: [NSDraggingItem] = []
        EditorTextView.startDrag = { _, item, _ in items.append(item) }
        try withBoard { board in
            for box in [false, true] {
                for copies in [false, true] {
                    let (document, view) = try openBroken(), before = view.document.text, c = view.charWidth
                    let from = point(view, 1, 1), middle = NSPoint(x: from.x + c * 1.5, y: from.y)
                    let to = NSPoint(x: view.textOriginX + view.row(1).xs[5], y: from.y)	// 読めないバイトの幅は半角 1 桁とは限らない
                    items = []
                    if box { dragBox(view, from: from, to: to) } else { view.setSelection(from: pos(1, 1), to: pos(1, 5)) }
                    let moved = units(box ? view.document.boxText(try XCTUnwrap(view.validBoxRange)) : view.document.text(in: try XCTUnwrap(view.selection)))
                    XCTAssertTrue(moved.contains(0xDC97) && moved.contains(0xDC80))
                    view.mouseDown(with: mouse(.leftMouseDown, view, middle))
                    view.mouseDragged(with: mouse(.leftMouseDragged, view, NSPoint(x: middle.x + 10, y: middle.y)))
                    let item = try XCTUnwrap(items.first, "\(box)")
                    board.clearContents()
                    XCTAssertTrue(board.writeObjects([try XCTUnwrap(item.item as? NSPasteboardWriting)]))
                    XCTAssertEqual(board.string(forType: .string)?.contains("\u{FFFD}\u{FFFD}"), true)
                    let drop = FakeDrop(view, point(view, 2, 1), board, source: view, mask: copies ? .copy : [.move, .copy])
                    XCTAssertEqual(view.draggingUpdated(drop), copies ? .copy : .move)
                    XCTAssertTrue(view.performDragOperation(drop))
                    view.draggingSession(unsafeBitCast(NSObject(), to: NSDraggingSession.self), endedAt: .zero, operation: copies ? .copy : .move)
                    let after = units(view.document.text), what = "矩形 \(box)・複写 \(copies)"
                    XCTAssertEqual(after.filter { $0 & 0xF800 == 0xD800 }.count, copies ? 5 : 3, what)
                    XCTAssertEqual(after.filter { $0 != 13 && $0 != 10 }.count, units(before).filter { $0 != 13 && $0 != 10 }.count + (copies ? 4 : 0), what)
                    view.undo(nil)
                    XCTAssertEqual(units(view.document.text), units(before), what)
                    document.updateChangeCount(.changeCleared)
                    document.close()
                    documents.removeAll { $0 === document }
                }
            }
        }
    }

    func testOtherCopiesOfUndecodableBytes() throws {
        try withBoard { board in
            let (_, view) = try openBroken()
            view.pasteboard = board
            // HTML のコピー
            run(view, "selectAll:")
            view.copyColorHtml(lineNumber: false)
            XCTAssertEqual(board.string(forType: .string)?.contains("ab漢字\u{FFFD}cd"), true)
            XCTAssertEqual(board.data(forType: EditorTextView.htmlType).map { String(decoding: $0, as: UTF8.self).contains("ab漢字\u{FFFD}cd") }, true)
            // マクロ：GetSelectedString → SetClipboard → GetClipboard、SetClipboardByFormat
            view.setSelection(from: pos(1, 1), to: pos(1, 5))
            XCTAssertTrue(JSMacroRunner(view: view, source: """
                var s = Editor.GetSelectedString(0), r = [];
                Editor.SetClipboard(0, s);
                r.push(Editor.GetClipboard(0) == s);
                Editor.SetClipboardByFormat("xyz", "CF_UNICODETEXT", -2, 0);
                r.push(Editor.GetClipboard(0) == "xyz");
                Editor.SetClipboardByFormat(s, "CF_UNICODETEXT", -2, 0);
                r.push(Editor.GetClipboard(0) == s, Editor.GetClipboardByFormat("CF_UNICODETEXT", -2, 0) == s, Editor.GetClipboardByFormat("SAKURAClipW", -2, 0) == s);
                Editor.GoFileEnd();
                Editor.InsText(s.length + r.join());
                """, path: "t.js").run())
            XCTAssertEqual(view.document.text(in: EditorRange(from: pos(3, 0), to: view.document.endPosition)), "4true,true,true,true,true")
        }
        // アウトラインのコピー
        try withBoard { board in
            let saved = OutlineWindowController.pasteboard
            OutlineWindowController.pasteboard = board
            defer { OutlineWindowController.pasteboard = saved }
            let (_, view) = try openBroken()
            view.setCaret(pos(1, 0))
            view.bookmarkSet(nil)
            CommandTable.perform(30974, from: view)	// ブックマークの一覧
            let panel = try XCTUnwrap(view.outlinePanel)
            panel.copyToPasteboard()
            XCTAssertEqual(board.string(forType: .string)?.contains("ef\u{FFFD}\u{FFFD}ghij"), true, board.string(forType: .string) ?? "nil")
        }
    }

    // MARK: - D36：貼り付けられるかを調べるだけでは、クリップボードの中身を読まない

    /// 頼まれてから中身を渡すクリップボードの持ち主（読まれた回数を数える）
    private final class ClipboardOwner: NSObject {
        var asked = 0
        @objc func pasteboard(_ sender: NSPasteboard, provideDataForType type: NSPasteboard.PasteboardType) {
            asked += 1
            sender.setString("x", forType: type)
        }
    }

    /// ツールバーは 1 字打つごとに調べる。前は毎回クリップボードの文字を全部読んでいて、20 MB の文字があると 1 字に 65 ms 余計にかかった
    func testPasteAvailabilityDoesNotReadTheClipboard() throws {
        try withBoard { board in
            let (_, view) = try open("paste.txt", "abc\n"), owner = ClipboardOwner()
            view.pasteboard = board
            func enabled(_ name: String) -> Bool { view.validateMenuItem(NSMenuItem(title: "", action: Selector(name), keyEquivalent: "")) }
            for name in ["paste:", "pasteAsBox:"] { XCTAssertFalse(enabled(name), "空のクリップボード \(name)") }
            board.declareTypes([.string], owner: owner)
            for name in ["paste:", "pasteAsBox:"] { XCTAssertTrue(enabled(name), name) }
            XCTAssertEqual(CommandTable.validate(30604, from: view).enabled, true)
            view.insertText("Q", replacementRange: NSRange(location: NSNotFound, length: 0))
            XCTAssertEqual(owner.asked, 0, "調べるだけなら読まない")
            run(view, "paste:")
            XCTAssertEqual(view.document.text, "Qxabc\n")
            XCTAssertEqual(owner.asked, 1)
            // 文字のない絵だけなら使えない。UTF-16 だけの文字・ファイルなら使える
            board.declareTypes([.png], owner: nil)
            board.setData(Data([1, 2, 3]), forType: .png)
            XCTAssertFalse(enabled("paste:"))
            board.declareTypes([NSPasteboard.PasteboardType("public.utf16-plain-text")], owner: nil)
            board.setData(try XCTUnwrap("あ".data(using: .utf16)), forType: NSPasteboard.PasteboardType("public.utf16-plain-text"))
            XCTAssertEqual(enabled("paste:"), view.pasteboardText != nil)
            board.clearContents()
            board.writeObjects([workDir as NSURL])
            XCTAssertTrue(enabled("paste:"))
        }
    }

    // MARK: - D28・D30：文字のドラッグ＆ドロップ

    /// 選択範囲の中へ落としたら、⌥（複写）でも何もしない
    func testCopyingIntoTheSelectionDoesNothing() throws {
        try withBoard { board in
            for (column, mask, want) in [(3, .copy, nil), (3, [.move, .copy], nil), (1, [.move, .copy], nil), (5, [.move, .copy], nil),
                                         (1, .copy, "abcdebcdef gh\n"), (5, .copy, "abcdebcdef gh\n"), (8, .copy, "abcdef gbcdeh\n"), (0, [.move, .copy], "bcdeaf gh\n"),
                                         (8, [.move, .copy], "af gbcdeh\n")] as [(Int, NSDragOperation, String?)] {
                let (document, view) = try open("drop.txt", "abcdef gh\n")
                view.setSelection(from: pos(0, 1), to: pos(0, 5))
                board.clearContents()
                board.setString("bcde", forType: .string)
                let done = view.performDragOperation(FakeDrop(view, point(view, 0, CGFloat(column)), board, source: view, mask: mask))
                XCTAssertEqual(done, want != nil, "\(column) 桁・\(mask.rawValue)")
                XCTAssertEqual(view.document.text, want ?? "abcdef gh\n", "\(column) 桁・\(mask.rawValue)")
                if want != nil {
                    view.undo(nil)
                    XCTAssertEqual(view.document.text, "abcdef gh\n", "1 回で元に戻る")
                } else {
                    XCTAssertEqual(selected(view), "bcde", "選択はそのまま")
                }
                document.updateChangeCount(.changeCleared)
                document.close()
                documents.removeAll { $0 === document }
            }
        }
    }

    /// 矩形選択した文字のドラッグ：始めたときのクリップボードの中身（矩形の目印付き）と、押しただけのとき
    func testBoxSelectionCanBeDragged() throws {
        let (_, view) = try open("box-drag.txt", "abcdef\nghijkl\nmnopqr\n")
        var items: [NSDraggingItem] = []
        EditorTextView.startDrag = { _, item, _ in items.append(item) }
        let c = Int(view.charWidth)
        view.setBoxSelection(EditorBoxRange(top: 0, bottom: 1, left: c * 1, right: c * 3))
        XCTAssertTrue(view.canDragSelection(from: point(view, 0, 2)))
        XCTAssertFalse(view.canDragSelection(from: point(view, 0, 4)), "右の外")
        XCTAssertFalse(view.canDragSelection(from: point(view, 2, 2)), "下の外")
        // 押して少し動かす
        view.mouseDown(with: mouse(.leftMouseDown, view, point(view, 1, 2)))
        view.mouseDragged(with: mouse(.leftMouseDragged, view, point(view, 1, 5)))
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(box(view), [0, 1, 1, 3], "選択は残っている")
        let item = try XCTUnwrap(items.first?.item as? NSPasteboardItem)
        XCTAssertEqual(item.string(forType: .string), "bc\r\nhi\r\n")
        XCTAssertTrue(item.types.contains(EditorTextView.columnSelectType))
        view.mouseUp(with: mouse(.leftMouseUp, view, point(view, 1, 5)))
        // 動かさずに離す：選択をやめて、そこへキャレット
        view.setBoxSelection(EditorBoxRange(top: 0, bottom: 1, left: c * 1, right: c * 3))
        click(view, point(view, 1, 2))
        XCTAssertNil(box(view))
        XCTAssertTrue(same(view.caret, pos(1, 2)), "\(view.caret)")
        XCTAssertEqual(items.count, 1)
        // 設定がオフなら始まらない
        try withCommon(["bUseOLE_DropSource": "0"]) {
            view.setBoxSelection(EditorBoxRange(top: 0, bottom: 1, left: c * 1, right: c * 3))
            XCTAssertFalse(view.canDragSelection(from: point(view, 0, 2)))
        }
    }

    /// 矩形を動かす・複写する。元の矩形は 2 行・1〜3 桁（top が 0 なら bc・hi、1 なら hi・no）
    func testMovingABoxByDragging() throws {
        try withBoard { board in
            let text = "abcdef\nghijkl\nmnopqr\nst\n"
            for (name, top, row, column, copies, want) in [
                ("同じ行の右へ", 0, 0, 5, false, "adebcf\ngjkhil\nmnopqr\nst\n"),
                ("同じ行の左へ", 0, 0, 0, false, "bcadef\nhigjkl\nmnopqr\nst\n"),
                ("下へ", 0, 2, 1, false, "adef\ngjkl\nmbcnopqr\nshit\n"),
                ("1 行下の右へ（重なる）", 0, 1, 5, false, "adef\ngjkbcl\nmnopqhir\nst\n"),	// 重ならない行は落とした桁のまま（原版）
                ("1 行下の左へ（重なる）", 0, 1, 0, false, "adef\nbcgjkl\nhimnopqr\nst\n"),
                ("1 行上の右へ（重なる）", 1, 0, 5, false, "abcdehif\ngjknol\nmpqr\nst\n"),
                ("1 行上の左へ（重なる）", 1, 0, 0, false, "hiabcdef\nnogjkl\nmpqr\nst\n"),
                ("1 行上の矩形の桁の中へ（重なる）", 1, 0, 2, false, "abhicdef\ngjnokl\nmpqr\nst\n"),	// 原版は貼った文字が消える
                ("行末より右へ", 0, 3, 6, false, "adef\ngjkl\nmnopqr\nst    bc\n      hi\n"),	// 最後の行に改行を足す（原版 Command_PASTEBOX）
                ("複写", 0, 2, 1, true, "abcdef\nghijkl\nmbcnopqr\nshit\n"),
                ("複写：右の端", 0, 0, 3, true, "abcbcdef\nghihijkl\nmnopqr\nst\n"),
                ("中へは何もしない", 0, 1, 2, false, nil),
                ("中へは何もしない（複写）", 0, 0, 2, true, nil),
                ("移動は端でも何もしない", 0, 0, 3, false, nil),
            ] as [(String, Int, Int, CGFloat, Bool, String?)] {
                let (document, view) = try open("box-move.txt", text), c = Int(view.charWidth)
                view.setBoxSelection(EditorBoxRange(top: top, bottom: top + 1, left: c * 1, right: c * 3))
                board.clearContents()
                board.declareTypes([.string, EditorTextView.columnSelectType], owner: nil)
                board.setString(top == 0 ? "bc\r\nhi\r\n" : "hi\r\nno\r\n", forType: .string)
                board.setData(Data(), forType: EditorTextView.columnSelectType)
                let drop = FakeDrop(view, point(view, row, column), board, source: view, mask: copies ? .copy : [.move, .copy])
                XCTAssertEqual(view.draggingUpdated(drop), copies ? .copy : .move, name)
                let done = view.performDragOperation(drop)
                view.draggingSession(unsafeBitCast(NSObject(), to: NSDraggingSession.self), endedAt: .zero, operation: done ? (copies ? .copy : .move) : [])
                XCTAssertEqual(done, want != nil, name)
                XCTAssertEqual(view.document.text, want ?? text, name)
                if want != nil {
                    XCTAssertNil(box(view), "\(name)：選択はなし")
                    XCTAssertEqual(view.caretLayout.line, row, name)
                    view.undo(nil)
                    XCTAssertEqual(view.document.text, text, "\(name)：1 回で元に戻る")
                    view.redo(nil)
                    XCTAssertEqual(view.document.text, want, "\(name)：やり直し")
                } else {
                    XCTAssertEqual(box(view), [top, top + 1, 1, 3], "\(name)：選択はそのまま")
                }
                document.updateChangeCount(.changeCleared)
                document.close()
                documents.removeAll { $0 === document }
            }
        }
    }

    /// 折り返さないときの長い行（設定の桁数より長い）でも、重ならない行は落とした桁のまま（原版と同じ順番：貼ってから消す）
    func testMovingABoxInLongLinesWithoutWrapping() throws {
        try withBoard { board in
            let line = String(repeating: "0123456789", count: 13)
            let (_, view) = try open("box-long.txt", [line, line, line].joined(separator: "\n") + "\n"), c = Int(view.charWidth)
            XCTAssertEqual(view.document.viewSettings.wrapMethod, .none)
            XCTAssertLessThan(view.document.viewSettings.wrapColumns, line.count)
            view.setBoxSelection(EditorBoxRange(top: 0, bottom: 1, left: c * 1, right: c * 3))
            board.writeObjects([EditorTextView.dragWriter("12\r\n12\r\n", box: true)])
            XCTAssertTrue(view.performDragOperation(FakeDrop(view, point(view, 1, 5), board, source: view)))
            view.draggingSession(unsafeBitCast(NSObject(), to: NSDraggingSession.self), endedAt: .zero, operation: .move)
            let lines = view.document.text.components(separatedBy: "\n")
            XCTAssertEqual(lines[0], "03456789" + line.dropFirst(10))
            XCTAssertEqual(lines[1], "03412" + line.dropFirst(5))
            XCTAssertEqual(lines[2], "0123412" + line.dropFirst(5))
        }
    }

    /// 落とした桁が、矩形の右端より左から始まる TAB・全角の途中：貼ってから消すと、貼った文字まで消えていた
    func testMovingABoxIntoTheMiddleOfAWideCharacter() throws {
        try withBoard { board in
            for (name, text, rows, columns, want) in [
                ("TAB", "abcdefgh\na\tz\nabcdefgh\n", (0, 2), (0, 2), "cabdefgh\na\tz\ncabdefgh\n"),
                ("全角", "abcdef\nあい\nabcdef\n", (1, 2), (0, 3), "abcあdef\nい abc\ndef\n"),
            ] as [(String, String, (Int, Int), (Int, Int), String)] {
                let (document, view) = try open("box-wide.txt", text), c = Int(view.charWidth)
                view.setBoxSelection(EditorBoxRange(top: rows.0, bottom: rows.1, left: c * columns.0, right: c * columns.1))
                board.clearContents()
                board.writeObjects([EditorTextView.dragWriter(view.document.boxText(try XCTUnwrap(view.validBoxRange)), box: true)])
                XCTAssertTrue(view.performDragOperation(FakeDrop(view, point(view, 0, 3), board, source: view)), name)
                view.draggingSession(unsafeBitCast(NSObject(), to: NSDraggingSession.self), endedAt: .zero, operation: .move)
                XCTAssertEqual(view.document.text, want, name)
                view.undo(nil)
                XCTAssertEqual(view.document.text, text, "\(name)：1 回で元に戻る")
                document.updateChangeCount(.changeCleared)
            }
        }
    }

    /// 矩形をどこへ動かしても、文字はなくならない・増えない（全角・TAB・折り返した行・分割したほかのペイン・読めないバイト）。
    /// 種は決まっているので、失敗したら同じ番号で必ず再現する（SAKURA_RANDOM_ROUNDS で回数、SAKURA_RANDOM_SEED で種を変えられる）
    func testMovingABoxNeverLosesText() throws {
        func number(_ name: String, _ usual: Int) -> Int { ProcessInfo.processInfo.environment[name].flatMap(Int.init) ?? usual }
        let first = number("SAKURA_RANDOM_SEED", 1), rounds = number("SAKURA_RANDOM_ROUNDS", 60)
        try withBoard { board in
            let pieces = ["a", "b", "cd", "漢", "字", "ef", "g", "x", "y", "\t"]
            for round in first ..< first + rounds {
                var random = Seeded(state: UInt64(round))
                let text = (0 ..< 6).map { _ in (0 ..< Int.random(in: 0 ... 14, using: &random)).map { _ in pieces.randomElement(using: &random)! }.joined() }.joined(separator: "\n")
                let (document, view) = try open("box-random.txt", text), controller = try XCTUnwrap(document.editorWindowController)
                if round % 2 == 1 { wrap(view, 10) }
                if round % 3 == 2 { controller.toggleSplit(EditorTextView.splitVCode) }
                let source = controller.textView, rows = view.document.layoutLineCount, c = source.charWidth
                let top = Int.random(in: 0 ..< rows, using: &random), bottom = Int.random(in: top ..< min(rows, top + 3), using: &random)
                dragBox(source, from: point(source, top, CGFloat(Int.random(in: 0 ... 6, using: &random))), to: point(source, bottom, CGFloat(Int.random(in: 7 ... 14, using: &random))))
                guard let range = source.validBoxRange else { document.close(); documents.removeAll { $0 === document }; continue }
                let moved = source.document.boxText(range), before = source.document.text
                let target = controller.panes[controller.splitState.visiblePanes.randomElement(using: &random)!]
                board.clearContents()
                board.writeObjects([EditorTextView.dragWriter(moved, box: true)])	// 短い文書は Shift_JIS と判定されて、読めないバイトが残ることもある
                let place = (Int.random(in: 0 ..< rows, using: &random), CGFloat(Int.random(in: 0 ... 14, using: &random)))
                let done = target.performDragOperation(FakeDrop(target, point(target, place.0, place.1), board, source: source))
                source.draggingSession(unsafeBitCast(NSObject(), to: NSDraggingSession.self), endedAt: .zero, operation: done ? .move : [])
                let what = "\(round) 回目：\(text.debugDescription) 矩形 \(range.top)〜\(range.bottom) 行 \(CGFloat(range.left) / c)〜\(CGFloat(range.right) / c) 桁 → \(place)"
                func letters(_ text: String) -> [unichar] { units(text).filter { ![0x20, 0x0D, 0x0A].contains($0) }.sorted() }
                XCTAssertEqual(letters(source.document.text), letters(before), what)
                if done {
                    target.undo(nil)
                    XCTAssertEqual(source.document.text, before, "\(what)：1 回で元に戻る")
                }
                document.updateChangeCount(.changeCleared)
                document.close()
                documents.removeAll { $0 === document }
            }
        }
    }

    /// 矩形をほかの文書へ動かす：元の文書からは消える
    func testMovingABoxToAnotherDocument() throws {
        try withBoard { board in
            let (_, view) = try open("box-from.txt", "abcdef\nghijkl\n"), (_, other) = try open("box-to.txt", "1234\n5678\n"), c = Int(view.charWidth)
            view.setBoxSelection(EditorBoxRange(top: 0, bottom: 1, left: c * 1, right: c * 3))
            board.declareTypes([.string, EditorTextView.columnSelectType], owner: nil)
            board.setString("bc\r\nhi\r\n", forType: .string)
            board.setData(Data(), forType: EditorTextView.columnSelectType)
            XCTAssertTrue(other.performDragOperation(FakeDrop(other, point(other, 0, 2), board, source: view)))
            view.draggingSession(unsafeBitCast(NSObject(), to: NSDraggingSession.self), endedAt: .zero, operation: .move)
            XCTAssertEqual(other.document.text, "12bc34\n56hi78\n")
            XCTAssertEqual(view.document.text, "adef\ngjkl\n")
        }
    }

    /// D37：ドロップはイベントではないので窓口の更新が来ず、行・桁や選択の情報（ツールバー・タブの名前も）が、次の操作まで前のままだった
    func testBarsFollowADrop() throws {
        EditorWindowController.barRefreshKindOverride = { _ in .now }
        defer { EditorWindowController.barRefreshKindOverride = nil }
        let (_, view) = try open("bars.txt", "abcdef\nghijkl\n")
        let controller = try XCTUnwrap(view.windowShared.controller), bar = try XCTUnwrap(controller.statusBar)
        func expected() -> String? { view.statusBarTexts(encoding: view.document.encoding, bom: false)[.rowCol] }
        view.setCaret(pos(0, 0))
        controller.updateWindowBars()
        let before = bar.text(.rowCol)
        withBoard { board in
            board.setString("QR", forType: .string)
            XCTAssertTrue(view.performDragOperation(FakeDrop(view, point(view, 1, 3), board, mask: .copy)))
        }
        spin(0.05)
        XCTAssertEqual(view.document.text, "abcdef\nghiQRjkl\n")
        XCTAssertNotEqual(bar.text(.rowCol), before)
        XCTAssertEqual(bar.text(.rowCol), expected())
        // ほかの文書へ動かした：元の文書のほうも
        view.selectAll(nil)
        controller.updateWindowBars()
        XCTAssertNotEqual(bar.text(.message), "")
        view.draggingSession(unsafeBitCast(NSObject(), to: NSDraggingSession.self), endedAt: .zero, operation: .move)
        spin(0.05)
        XCTAssertEqual(view.document.text, "")
        XCTAssertEqual(bar.text(.message), "")
        XCTAssertEqual(bar.text(.rowCol), expected())
    }

    /// D37：イベントではないほかの変化（ドラッグを外で止めている間のスクロール、自動保存、ファイルの読み直し）でも、バーはすぐ新しくなる
    func testBarsFollowChangesWithoutAnEvent() throws {
        EditorWindowController.barRefreshKindOverride = { _ in .now }
        let saved = EditorTextView.isMouseButtonDown
        defer {
            EditorWindowController.barRefreshKindOverride = nil
            EditorTextView.isMouseButtonDown = saved
        }
        try withCommon(["bDispTabWnd": "1", "bDispTabWndMultiWin": "0"]) {
            let (document, view) = try open("timer.txt", lines(1000))
            let controller = try XCTUnwrap(view.windowShared.controller), bar = try XCTUnwrap(controller.statusBar)
            controller.applyWindowBarSettings()
            let tabs = try XCTUnwrap(controller.tabBarView)
            func expected() -> String? { view.statusBarTexts(encoding: view.document.encoding, bom: false)[.rowCol] }

            // 窗格の下の外で止めている間
            view.setCaret(pos(500, 0))
            view.scrollRow(toTop: 490)
            spin(0.05)
            let visible = view.visibleRect
            var down = true
            EditorTextView.isMouseButtonDown = { down }
            view.mouseDown(with: mouse(.leftMouseDown, view, NSPoint(x: 200, y: visible.midY)))
            view.mouseDragged(with: mouse(.leftMouseDragged, view, NSPoint(x: 200, y: visible.maxY + 30)))
            controller.updateWindowBars()
            let first = bar.text(.rowCol)
            spin(0.3)
            down = false
            spin(0.1)
            XCTAssertNotEqual(bar.text(.rowCol), first)
            XCTAssertEqual(bar.text(.rowCol), expected())
            view.mouseUp(with: mouse(.leftMouseUp, view, NSPoint(x: 200, y: view.visibleRect.midY)))

            // 保存し終わった（自動保存はタイマーから）：タブの「(更新)」
            view.setCaret(pos(3, 0))
            view.insertText("Q", replacementRange: NSRange(location: NSNotFound, length: 0))
            controller.updateWindowBars()
            XCTAssertTrue(try XCTUnwrap(tabs.tabs.first).title.contains("(更新)"), "\(tabs.tabs)")
            let url = try XCTUnwrap(document.fileURL)
            var done = false
            document.save(to: url, ofType: "public.plain-text", for: .saveOperation) { error in
                XCTAssertNil(error)
                done = true
            }
            XCTAssertTrue(waitUntil(5) { done })
            spin(0.05)
            XCTAssertFalse(document.editor.isModified)
            XCTAssertFalse(try XCTUnwrap(tabs.tabs.first).title.contains("(更新)"), "\(tabs.tabs)")

            // ほかの App が書き直したファイルを読み直した：文字コード
            let code = bar.text(.encoding)
            try Data([0xEF, 0xBB, 0xBF, 0x61, 0x0A]).write(to: url)
            document.reopen(encoding: EditorEncoding(4), confirm: false)
            spin(0.1)
            XCTAssertEqual(view.document.text, "a\n")
            XCTAssertNotEqual(bar.text(.encoding), code)
            XCTAssertEqual(bar.text(.rowCol), expected())
        }
    }

    // MARK: - D29：ファイル・フォルダーのドロップ

    func testDroppedFoldersOpenTheOpenPanelThere() throws {
        let saved = (EditorTextView.chooseDropFileAction, EditorTextView.chooseFilesInFolder, SequentialOpener.open)
        defer { (EditorTextView.chooseDropFileAction, EditorTextView.chooseFilesInFolder, SequentialOpener.open) = saved }
        var asked: [String] = [], opened: [String] = [], answer: [URL]? = nil
        EditorTextView.chooseDropFileAction = { _, _ in .open }
        EditorTextView.chooseFilesInFolder = { folder, completion in asked.append(folder.lastPathComponent); completion(answer) }
        SequentialOpener.open = { urls, completion in opened += urls.map(\.lastPathComponent); completion() }
        let folder = workDir.appendingPathComponent("folder"), bundle = workDir.appendingPathComponent("Something.rtfd")
        for url in [folder, bundle] { try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true) }
        let a = try write("folder/a.txt", "a\n"), b = try write("folder/b.txt", "b\n"), after = try write("after.txt", "z\n")
        XCTAssertTrue(EditorTextView.isDroppedFolder(folder))
        XCTAssertFalse(EditorTextView.isDroppedFolder(a))
        XCTAssertFalse(EditorTextView.isDroppedFolder(bundle), "Finder でファイルに見えるもの")
        let link = workDir.appendingPathComponent("link")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: folder)
        XCTAssertTrue(EditorTextView.isDroppedFolder(link))
        let (_, view) = try open("drop-target.txt", "target\n")
        try withBoard { board in
            func drop(_ urls: [URL], on target: NSView) -> Bool {
                board.clearContents()
                board.writeObjects(urls as [NSURL])
                let info = FakeDrop(target, NSPoint(x: target.bounds.midX, y: target.bounds.midY), board)
                XCTAssertEqual(target.draggingEntered(info), .copy)
                XCTAssertEqual(target.draggingUpdated(info), .copy)
                return target.performDragOperation(info)
            }
            // フォルダー：「開く」ダイアログで選んだファイル。残りはそのあと
            answer = [a, b]
            XCTAssertTrue(drop([folder, after], on: view))
            XCTAssertEqual(asked, ["folder"])
            XCTAssertEqual(opened, ["a.txt", "b.txt", "after.txt"])
            answer = nil
            opened = []
            XCTAssertTrue(drop([folder, after], on: view))
            XCTAssertEqual(opened, ["after.txt"], "やめても残りは開く")
            // 編集画面のほか（ツールバー・タブバー・ステータスバーなど）：メニューを出さずに開く
            opened = []
            EditorTextView.chooseDropFileAction = { _, _ in XCTFail("メニューは出さない"); return .cancel }
            let container = try XCTUnwrap(view.window?.contentView as? EditorContainerView)
            XCTAssertTrue(container.registeredDraggedTypes.contains(.fileURL))
            XCTAssertTrue(drop([after], on: container))
            XCTAssertEqual(opened, ["after.txt"])
            // ファイルでないものは受けない
            board.clearContents()
            board.setString("text", forType: .string)
            XCTAssertEqual(container.draggingEntered(FakeDrop(container, .zero, board)), [])
        }
    }

    /// Grep の「フォルダー」の欄：落としたフォルダーに入れ替える（文字を入れている途中でも）
    func testDroppingAFolderIntoTheGrepDialog() throws {
        let folder = workDir.appendingPathComponent("grep folder"), file = try write("in.txt", "x\n")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let (_, view) = try open("grep.txt", "x\n")
        let dialog = try XCTUnwrap(GrepDialogController(replace: false, state: view.grepDialogState, currentFilePath: "", sourceToken: ""))
        let window = try XCTUnwrap(dialog.window), field = try XCTUnwrap(dialog.page.control("IDC_COMBO_FOLDER") as? SingleLineComboBox)
        defer { window.close() }
        try withBoard { board in
            func drop(_ url: URL) -> Bool {
                board.clearContents()
                board.writeObjects([url as NSURL])
                let info = FakeDrop(field, NSPoint(x: 5, y: 5), board)
                XCTAssertEqual(field.draggingEntered(info), .copy)
                return field.performDragOperation(info)
            }
            dialog.page.setText("IDC_COMBO_FOLDER", "/old/folder")
            XCTAssertTrue(field.registeredDraggedTypes.contains(.fileURL))
            XCTAssertTrue(drop(folder))
            XCTAssertEqual(dialog.page.text("IDC_COMBO_FOLDER"), GrepDialogController.quotedFolder(folder.path))
            XCTAssertTrue(drop(file))
            XCTAssertEqual(dialog.page.text("IDC_COMBO_FOLDER"), GrepDialogController.quotedFolder(workDir.path), "ファイルなら、入っているフォルダー")
            // 入力中：編集用のテキストは落としたものを受けない（欄が受ける）
            window.makeFirstResponder(field)
            let editor = try XCTUnwrap(field.currentEditor())
            XCTAssertTrue(editor is NoDropFieldEditor)
            XCTAssertFalse(editor.registeredDraggedTypes.contains(.fileURL), "\(editor.registeredDraggedTypes)")
            XCTAssertTrue(drop(folder))
            XCTAssertEqual(dialog.page.text("IDC_COMBO_FOLDER"), GrepDialogController.quotedFolder(folder.path))
            // ほかの欄はふつうの編集用のテキスト
            let text = try XCTUnwrap(dialog.page.control("IDC_COMBO_TEXT") as? NSTextField)
            window.makeFirstResponder(text)
            XCTAssertFalse(text.currentEditor() is NoDropFieldEditor)
        }
    }

    // MARK: - D31：フォントのパネルも App の外観に合わせる

    func testFontPanelFollowsTheAppearance() throws {
        let saved = (NSApp.appearance, EditorTextView.orderFrontFontPanel)
        defer {
            NSApp.appearance = saved.0
            EditorTextView.orderFrontFontPanel = saved.1
            NSFontManager.shared.fontPanel(false)?.appearance = nil
        }
        var shown: [NSAppearance.Name?] = []
        EditorTextView.orderFrontFontPanel = { manager, _ in shown.append(manager.fontPanel(true)?.appearance?.name) }
        let (_, view) = try open("font.txt", "abc\n")
        for name in [NSAppearance.Name.darkAqua, .aqua, nil] {
            NSApp.appearance = name.flatMap { NSAppearance(named: $0) }
            view.showFontPanel(nil)
            XCTAssertEqual(shown.last, name)
        }
        XCTAssertEqual(shown.count, 3)
    }

    // MARK: - D32：Finder でコピーしたファイルの貼り付け

    func testPastingFilesCopiedInFinder() throws {
        try withBoard { board in
            func item(_ path: String, _ text: String?) -> NSPasteboardItem {
                let item = NSPasteboardItem()
                item.setString(URL(fileURLWithPath: path).absoluteString, forType: .fileURL)
                if let text { item.setString(text, forType: .string) }
                return item
            }
            func string(_ text: String, _ type: NSPasteboard.PasteboardType = .string) -> NSPasteboardItem {
                let item = NSPasteboardItem()
                item.setString(text, forType: type)
                return item
            }
            let picture = NSPasteboardItem()
            picture.setData(Data([0x89, 0x50, 0x4E, 0x47]), forType: .png)
            for (name, items, want) in [
                ("1 個", [item("/tmp/フォルダー/メモ.txt", "メモ.txt")], "/tmp/フォルダー/メモ.txt"),
                ("2 個", [item("/tmp/a.txt", "a.txt"), item("/tmp/b.txt", "b.txt")], "/tmp/a.txt\r\n/tmp/b.txt\r\n"),	// 改行は文書のもの（空の文書は CRLF）
                ("URL だけ", [item("/tmp/a.txt", nil)], "/tmp/a.txt"),
                ("「/」のある名前（Finder の見え方）", [item("/tmp/a:b.txt", "a/b.txt")], "/tmp/a:b.txt"),
                ("ほかの App が入れた別の文字", [item("/tmp/a.txt", "a.txt の説明")], "a.txt の説明"),
                ("ふつうの文字", [string("a.txt")], "a.txt"),
                ("絵だけ", [picture], nil),
            ] as [(String, [NSPasteboardItem], String?)] {
                let (document, view) = try open("paste.txt", "")
                view.pasteboard = board
                board.clearContents()
                XCTAssertTrue(board.writeObjects(items), name)
                let menu = NSMenuItem(title: "", action: #selector(EditorTextView.paste(_:)), keyEquivalent: "")
                XCTAssertEqual(view.validateMenuItem(menu), want != nil, "\(name)：メニュー")
                if let want {
                    view.paste(nil)
                    XCTAssertEqual(view.document.text, want, name)
                }
                XCTAssertEqual(EditorTextView.hasPasteText(board), want != nil, name)
                document.updateChangeCount(.changeCleared)
                document.close()
                documents.removeAll { $0 === document }
            }
        }
    }

    // MARK: - D33：インクリメンタルサーチのあとのルーラーの印

    func testRulerMarkAfterAnUnsuccessfulIncrementalSearch() throws {
        let search = EditorCore.searchSettings
        defer { EditorCore.searchSettings = search }
        let (_, view) = try open("isearch.txt", "abc def\nxyz\n")
        let ruler = try XCTUnwrap(view.rulerView), none = NSRange(location: NSNotFound, length: 0)
        func drawn() throws -> NSBitmapImageRep {
            let rep = try XCTUnwrap(ruler.bitmapImageRepForCachingDisplay(in: ruler.bounds))
            ruler.cacheDisplay(in: ruler.bounds, to: rep)
            return rep
        }
        view.setCaret(pos(0, 3))
        for code in [30981, 30982, 30983, 30984] {
            _ = try drawn()	// 今の位置を描いた
            CommandTable.perform(code, from: view)
            view.setMarkedText("か", selectedRange: NSRange(location: 1, length: 0), replacementRange: none)
            _ = try drawn()	// 変換中のキャレットの位置を描いた
            view.insertText("か", replacementRange: none)
            XCTAssertFalse(ruler.lastPartialRects.isEmpty, "\(code)：前の印の所を描き直す")
            view.isearchExit()
            view.setCaret(pos(0, 3))
        }
    }

    // MARK: - D35：ラジオボタンの右クリックの説明

    /// ラジオボタンは組ごとの入れ物の中にあるので、右クリックしても説明が出ないか、囲みの枠の説明が出ていた
    func testContextHelpOfRadioButtons() throws {
        let book = try XCTUnwrap(HelpBook.shared)
        var checked = 0
        for resource in ["CommonSettingsDialogs", "TypeSettingsDialogs", "GrepDialogs", "EditSupportDialogs"] {
            let dialogs = try XCTUnwrap(PropDialogs.load(resource))
            for definition in dialogs.pages + (dialogs.dialogs ?? []) where definition.controls.contains(where: { $0.kind == "radio" }) {
                let page = PropPage(definition: definition)
                let window = NSWindow(contentRect: page.view.frame, styleMask: [.titled], backing: .buffered, defer: false)
                window.isReleasedWhenClosed = false
                window.contentView = page.view
                window.orderFront(nil)
                defer { ContextHelp.close(); window.close() }
                func overlaps(_ a: PropDialogs.Control, _ b: PropDialogs.Control) -> Bool {
                    a.id != b.id && a.frame[0] < b.frame[0] + b.frame[2] && b.frame[0] < a.frame[0] + a.frame[2]
                        && a.frame[1] < b.frame[1] + b.frame[3] && b.frame[1] < a.frame[1] + a.frame[3]
                }
                for radio in definition.controls where radio.kind == "radio" {
                    // バックアップの「詳細設定」の前後のように、同じ所にあって片方だけ見えるものは除く
                    if definition.controls.contains(where: { $0.kind == "radio" && overlaps($0, radio) }) { continue }
                    guard let expected = book.popupText(dialog: definition.dialog, control: radio.id) else { continue }
                    let button = try XCTUnwrap(page.control(radio.id)), center = NSPoint(x: button.bounds.midX, y: button.bounds.midY)
                    let event = try XCTUnwrap(NSEvent.mouseEvent(with: .rightMouseDown, location: button.convert(center, to: nil), modifierFlags: [], timestamp: 0,
                                                                 windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
                    ContextHelp.close()
                    button.rightMouseDown(with: event)	// ボタンから上へ、窓口の中身まで伝わる
                    XCTAssertEqual(ContextHelp.shownText, expected, "\(definition.dialog) の \(radio.id)")
                    checked += 1
                }
            }
        }
        XCTAssertGreaterThan(checked, 20)
    }

    // MARK: - D11：異体字セレクタのある文字の途中のカーソル

    /// 正字だけに一致した検索の後や、移動履歴で文字の途中に来たカーソルでも、消す・入れるのは文字の単位（原版）
    func testEditingInTheMiddleOfACharacter() throws {
        let ivs = "葛\u{E0100}", face = "\u{1F600}"
        for (name, text, action, want) in [
            ("検索して Delete", ivs + "城", { $0.deleteForward(nil) }, "城"),
            ("検索して Backspace", ivs + "城", { $0.deleteBackward(nil) }, "城"),
            ("検索して打つ", ivs + "城", { self.type($0, "x") }, "x城"),
            ("途中で Delete", ivs + "城", { $0.clearSelection(); $0.setCaret(self.pos(0, 1)); $0.deleteForward(nil) }, ivs),
            ("途中で Backspace", ivs + "城", { $0.clearSelection(); $0.setCaret(self.pos(0, 1)); $0.deleteBackward(nil) }, "城"),
            ("途中で打つ", ivs + "城", { $0.clearSelection(); $0.setCaret(self.pos(0, 1)); self.type($0, "x") }, ivs + "x城"),
            ("途中で貼る", ivs + "城", { $0.clearSelection(); $0.setCaret(self.pos(0, 1)); $0.insertClipboardText("貼", linePaste: false) }, ivs + "貼城"),
            ("行末の文字の途中で Delete", ivs + "\n城", { $0.clearSelection(); $0.setCaret(self.pos(0, 1)); $0.deleteForward(nil) }, ivs + "城"),
            ("サロゲートの間で打つ", face + "城", { $0.setCaret(self.pos(0, 1)); self.type($0, "x") }, face + "x城"),
            ("サロゲートの間で Delete", face + "城", { $0.setCaret(self.pos(0, 1)); $0.deleteForward(nil) }, face),
        ] as [(String, String, (EditorTextView) -> Void, String)] {
            let (document, view) = try open("ivs.txt", text + "\nabc\n")
            view.setCaret(pos(0, 0))
            if name.hasPrefix("検索") {
                XCTAssertTrue(JSMacroRunner(view: view, source: "Editor.SearchNext('葛', 0);", path: workDir.appendingPathComponent("ivs.js").path).run())
                XCTAssertEqual(selected(view), "葛", "\(name)：正字だけに一致する（原版）")
            }
            action(view)
            XCTAssertEqual(units(view.document.text), units(want + "\nabc\n"), name)
            view.undo(nil)
            XCTAssertEqual(units(view.document.text), units(text + "\nabc\n"), "\(name)：元に戻す")
            document.updateChangeCount(.changeCleared)
        }
    }

    // MARK: - D40：一度にいくつも開いたファイル

    /// タブでまとめているとき、Finder からいくつも一度に開いて閉じると、一つ前に開いたファイルに戻る（原版 AddEditWndList：新しい窓口は
    /// いちばん手前。前は、手前に来た知らせがあるのは最後の窓口だけなので、開く前に見ていたタブに戻った）
    func testClosingAFileOpenedTogetherShowsTheOneBefore() throws {
        try withCommon(["bDispTabWnd": "1", "bDispTabWndMultiWin": "0"]) {
            let before = try XCTUnwrap(open("together-0.txt", "0\n").0.editorWindowController)
            TabGroup.resetGroups()
            TabGroup.windowBecameKey(before)
            let opened = try (1 ... 3).map { try XCTUnwrap(open("together-\($0).txt", "x\n").0.editorWindowController) }
            TabGroup.windowBecameKey(opened[2])
            let recent = TabGroup.controllers(TabGroup.model.recent(inGroup: try XCTUnwrap(TabGroup.group(of: before))))
            XCTAssertEqual(recent.prefix(4).map(\.tabTitle), ["together-3.txt", "together-2.txt", "together-1.txt", "together-0.txt"])
            XCTAssertEqual(TabGroup.model.nextAfterClosing(ObjectIdentifier(opened[2])), ObjectIdentifier(opened[1]))
        }
    }

    // MARK: - D39：ほかのペイン・ミニマップがあるときの取り消し

    /// ミニマップや分割したほかのペインがあると、編集のたびにそのペインのカーソル（ミニマップはファイルの先頭）が
    /// 「取り消した後の位置」になり、元に戻すとカーソルと画面がそこへ跳んでいた
    func testUndoCaretBelongsToTheActivePane() throws {
        let text = (0..<40).map { "\($0) あいうえお abc def\r\n" }.joined()
        func record(_ name: String, _ prepare: (EditorTextView) -> Void) throws -> [String] {
            let (document, first) = try open("undo-caret-\(name).txt", text)
            prepare(first)
            let view = try XCTUnwrap(document.editorWindowController?.textView)
            let none = NSRange(location: NSNotFound, length: 0)
            var log: [String] = []
            func note(_ what: String) { log.append("\(what)：\(view.caret.line),\(view.caret.column) \(document.editor.textLength)") }
            view.setCaret(pos(20, 5))
            view.insertText("x", replacementRange: none)
            view.insertText("y", replacementRange: none)
            run(view, "moveDown:", "deleteBackward:", "deleteForward:", "moveRight:", "insertNewline:")
            view.setSelection(from: pos(30, 2), to: pos(31, 4))
            view.insertText("z", replacementRange: none)
            view.setCaret(pos(10, 3))
            XCTAssertTrue(JSMacroRunner(view: view, source: "Editor.InsText('1'); Editor.InsText('2'); Editor.Delete();", path: workDir.appendingPathComponent("undo.js").path).run())
            CommandTable.perform(30816, from: view)	// 選択なし：何もしない
            view.setCaret(pos(15, 4))
            wrap(view, 24)	// 全部のペインの位置を戻す
            view.insertText("w", replacementRange: none)
            wrap(view, 200)
            view.deleteForward(nil)
            note("編集の後")
            while document.editor.canUndo, log.count < 60 { view.undo(nil); note("元に戻す") }
            XCTAssertEqual(document.editor.text, text, name)
            while document.editor.canRedo, log.count < 60 { view.redo(nil); note("やり直し") }
            return log
        }
        let plain = try record("一つ") { _ in }
        XCTAssertGreaterThan(plain.count, 15, "\(plain)")
        XCTAssertFalse(plain.contains { $0.contains("：0,0 ") }, "\(plain)")
        for (name, code) in [("上下", 31310), ("左右", 31311), ("縦横", 31312)] {
            XCTAssertEqual(try record(name) { CommandTable.perform(code, from: $0) }, plain, name)
        }
        defer { if let view = documents.last?.editorWindowController?.textView { CommandTable.perform(31104, from: view) } }
        XCTAssertEqual(try record("ミニマップ") { CommandTable.perform(31104, from: $0) }, plain, "ミニマップ")
    }

    /// 別のペインに移ってから編集した：取り消すと、そのペインの編集する前の位置（移る前のペインのカーソルではない）
    func testUndoCaretAfterSwitchingPanes() throws {
        let (document, first) = try open("undo-panes.txt", lines(60)), controller = try XCTUnwrap(document.editorWindowController)
        first.setCaret(pos(5, 2))
        CommandTable.perform(31310, from: first)
        let upper = controller.panes[0], lower = controller.panes[2]
        controller.setActivePane(2, focus: true)
        lower.setCaret(pos(40, 3))
        controller.setActivePane(0, focus: true)
        type(upper, "a")
        controller.setActivePane(2, focus: true)
        XCTAssertTrue(same(lower.caret, pos(40, 3)))
        type(lower, "b")
        lower.undo(nil)
        XCTAssertTrue(same(lower.caret, pos(40, 3)), "\(lower.caret)")
        controller.setActivePane(0, focus: true)
        upper.undo(nil)
        XCTAssertTrue(same(upper.caret, pos(5, 2)), "\(upper.caret)")
        XCTAssertFalse(document.editor.canUndo)
        // 作業中でないペインに文字を落とした：落としたペインのカーソルへ戻る（原版は DragEnter で SetActivePane）
        try withBoard { board in
            board.writeObjects([EditorTextView.dragWriter("drop", box: false)])
            XCTAssertTrue(lower.performDragOperation(FakeDrop(lower, point(lower, 42, 1), board, source: nil, mask: .copy)))
            XCTAssertTrue(controller.textView === lower)
            lower.undo(nil)
            XCTAssertTrue(same(lower.caret, pos(40, 3)), "\(lower.caret)")
        }
    }

    // MARK: - D27：ヘルプの「Mac 版について」

    func testHelpDescribesTheMacVersion() throws {
        let book = try XCTUnwrap(HelpBook.shared)
        let options = try XCTUnwrap(book.note(for: "sakura/res/HLP000109.html"))
        XCTAssertTrue(options.contains("open -a &quot;Sakura Note&quot;") || options.contains("open -a \"Sakura Note\""), options)
        XCTAssertTrue(options.contains("--args"))
        XCTAssertFalse(options.contains("使えません。") && options.contains("コマンドラインオプションは使えません"), options)
        let mac = try String(contentsOf: book.url(for: "HelpMac.html"), encoding: .utf8)
        XCTAssertTrue(mac.contains("ピンチ"), "トラックパッドの拡大")
        XCTAssertTrue(mac.contains("500"), "拡大できる大きさ")
        let missing = try XCTUnwrap(mac.range(of: "Mac 版にない機能"))
        XCTAssertFalse(mac[missing.upperBound...].contains("コマンドラインオプション"), "使えるようになった")
    }
}
