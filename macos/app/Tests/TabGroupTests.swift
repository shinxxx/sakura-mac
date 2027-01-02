// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge
import XCTest

/// タブのグループ・ウィンドウ一覧（计划第 61 步）的测试。
///
/// - グループの持ち方（原版 CAppNodeManager：MRU の並び、グループ番号、タブの並び）
/// - タブの移動、新規グループ・次（前）のグループに移動、次（前）のグループ、閉じた後に見せるタブ、左・右・ほかを閉じる
/// - 新規グループの位置（原版 CTabWnd::Separate）
/// - メニューの名前・使える／使えない（原版 IsFuncEnable・IsFuncChecked）
/// - まとめて閉じるときの確認（原版 RequestCloseEditor：STR_ERR_CSHAREDATA19）
/// - ウィンドウ一覧のメニュー・ダイアログ（原版 WinListMenu・CDlgWindowList）
/// - 行単位のスクロール（2026-12-03：すべて選択で末尾へ行ったとき先頭の行が半分にならない）
final class TabGroupTests: XCTestCase {
    private var documents: [SakuraDocument] = []
    private var saved: [String: String] = [:]
    private static let keys = ["bDispTabWnd", "bDispTabWndMultiWin", "bCloseAllConfirm", "bTab_ListFull", "bSortTabList", "bTab_RetainEmptyWin",
                                "bNewWindow", "bTab_CloseOneWin", "bChgWndByWheel"]
    private var savedConfirm: ((String) -> Bool)!
    private var savedClose: (([EditorWindowController], @escaping (Bool) -> Void) -> Void)!
    private var savedSave: (([EditorWindowController], @escaping () -> Void) -> Void)!

    override func setUpWithError() throws {
        _ = TestCore.home
        _ = NSApplication.shared
        for key in Self.keys { saved[key] = EditorCore.commonSetting(section: "Common", key: key) ?? "" }
        _ = EditorCore.setCommonSettings(["bDispTabWnd": "1", "bDispTabWndMultiWin": "0", "bCloseAllConfirm": "0", "bTab_RetainEmptyWin": "0",
                                          "bTab_ListFull": "0", "bSortTabList": "0"], section: "Common")
        savedConfirm = EditorTextView.confirmCloseAll
        savedClose = TabGroup.closeControllers
        savedSave = WindowListDialog.save
        TabGroup.resetGroups()
    }

    override func tearDown() {
        EditorTextView.confirmCloseAll = savedConfirm
        TabGroup.closeControllers = savedClose
        WindowListDialog.save = savedSave
        WindowListDialog.current?.close()
        for document in documents { document.close() }
        documents = []
        _ = EditorCore.setCommonSettings(saved, section: "Common")
        NotificationCenter.default.post(name: WindowBarSettings.didChangeNotification, object: nil)
        TabGroup.sync()
    }

    private func untitled(_ text: String = "") throws -> EditorWindowController {
        let document = SakuraDocument()
        NSDocumentController.shared.addDocument(document)	// 開いている窓口（EditorWindowController.allControllers）に入る
        document.makeWindowControllers()
        documents.append(document)
        let controller = try XCTUnwrap(document.editorWindowController)
        if !text.isEmpty {
            controller.textView.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
        }
        return controller
    }

    // MARK: - グループの持ち方（窓口なし）

    private let objects = (0..<6).map { _ in NSObject() }
    private func id(_ i: Int) -> ObjectIdentifier { ObjectIdentifier(objects[i]) }

    /// 新しい窓口は最近手前に来た窓口のグループに入る。MRU とタブの並び
    func testModelAddAndOrder() {
        var model = TabGroupModel()
        model.add(id(0)); model.add(id(1)); model.add(id(2))
        XCTAssertEqual(model.groupsByRecent.count, 1)
        XCTAssertEqual(model.tabs(inGroupOf: id(0)), [id(0), id(1), id(2)])	// タブは開いた順
        XCTAssertEqual(model.recent(inGroup: model.group(of: id(0))!), [id(2), id(1), id(0)])	// MRU
        model.activate(id(0))
        XCTAssertEqual(model.top(ofGroup: model.group(of: id(0))!), id(0))
        XCTAssertEqual(model.tabs(inGroupOf: id(0)), [id(0), id(1), id(2)])	// 手前に来てもタブの並びは同じ
        model.retain([id(0), id(2)])
        XCTAssertEqual(model.allByTabOrder, [id(0), id(2)])
    }

    /// 第 7 次全面重测（S39）：ドラッグの並べ替え（原版 CAppNodeManager::ReorderTab：間のタブを 1 つずつずらす）
    func testModelReorder() {
        var model = TabGroupModel()
        for i in 0..<4 { model.add(id(i)) }
        XCTAssertTrue(model.reorder(id(0), to: id(2)))
        XCTAssertEqual(model.tabs(inGroupOf: id(0)), [id(1), id(2), id(0), id(3)])
        XCTAssertTrue(model.reorder(id(3), to: id(1)))
        XCTAssertEqual(model.tabs(inGroupOf: id(0)), [id(3), id(1), id(2), id(0)])
        XCTAssertFalse(model.reorder(id(3), to: id(3)))
        model.separate(id(1))
        XCTAssertFalse(model.reorder(id(3), to: id(1)), "別のグループのタブとは入れ替えない")
    }

    /// 1.0.2：手前に出さないで足したファイル（SequentialOpener）は、手前のもののすぐ次に。タブの並びはそのまま
    func testModelPlaceNext() {
        var model = TabGroupModel()
        for i in 0..<4 { model.add(id(i)) }
        model.placeNext(id(0), to: id(3))
        XCTAssertEqual(model.allByRecent, [id(3), id(0), id(2), id(1)])
        model.placeNext(id(3), to: id(3))
        model.placeNext(id(5), to: id(3))	// 一覧にない
        XCTAssertEqual(model.allByRecent, [id(3), id(0), id(2), id(1)])
        XCTAssertEqual(model.tabs(inGroupOf: id(0)), (0..<4).map(id))
    }

    /// タブバーのマウス
    private func mouse(_ bar: TabBarView, _ type: NSEvent.EventType, _ point: NSPoint, clicks: Int = 1) throws {
        let event = try XCTUnwrap(NSEvent.mouseEvent(with: type, location: bar.convert(point, to: nil), modifierFlags: [], timestamp: 0,
                                                     windowNumber: bar.window?.windowNumber ?? 0, context: nil, eventNumber: 0,
                                                     clickCount: clicks, pressure: 1))
        switch type {
        case .leftMouseDown: bar.mouseDown(with: event)
        case .leftMouseDragged: bar.mouseDragged(with: event)
        default: bar.mouseUp(with: event)
        }
    }

    /// 第 7 次全面重测（S39）：タブをドラッグすると並べ替え、離すと終わり。動かさずに離せば切り替え。
    /// 外に落とすと分ける。タブのない所のダブルクリックは新規作成
    func testTabBarDragAndDoubleClick() throws {
        let bar = TabBarView(settings: TabBarView.Settings())
        let window = NSWindow(contentRect: NSRect(x: 100, y: 100, width: 700, height: 200), styleMask: [.titled], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        bar.frame = NSRect(x: 0, y: 150, width: 700, height: 24)
        window.contentView?.addSubview(bar)
        var order = [0, 1, 2]
        let titles = ["a.txt", "とても長い名前のファイル.txt", "c.txt"]
        func refresh() {
            bar.setTabs(order.map { TabBarView.Tab(id: id($0), title: titles[$0], toolTip: "", path: "") }, selected: id(0))
        }
        refresh()
        var selected: [ObjectIdentifier] = [], ends = 0, dropped: [ObjectIdentifier] = [], created = 0
        bar.onSelect = { selected.append($0) }
        bar.onReorder = { [unowned self] source, target in
            let from = order.firstIndex { self.id($0) == source }!, to = order.firstIndex { self.id($0) == target }!
            order.insert(order.remove(at: from), at: to)
            refresh()
        }
        bar.onReorderEnd = { ends += 1 }
        bar.onDropOutside = { source, _, _ in dropped.append(source) }
        bar.onNewFile = { created += 1 }
        func center(_ i: Int) -> NSPoint { NSPoint(x: bar.tabRects[i].midX, y: bar.tabRects[i].midY) }

        // クリック：離したときに切り替える
        try mouse(bar, .leftMouseDown, center(1))
        XCTAssertTrue(selected.isEmpty)
        try mouse(bar, .leftMouseUp, center(1))
        XCTAssertEqual(selected, [id(1)])
        // 先頭のタブを 2 番目（長いタブ）へ。少し動いても行き来しない
        let target = center(1)
        try mouse(bar, .leftMouseDown, center(0))
        try mouse(bar, .leftMouseDragged, target)
        XCTAssertEqual(order, [1, 0, 2])
        try mouse(bar, .leftMouseDragged, NSPoint(x: target.x - 2, y: target.y))
        XCTAssertEqual(order, [1, 0, 2])
        // 最後のタブより右は最後
        try mouse(bar, .leftMouseDragged, NSPoint(x: 600, y: target.y))
        XCTAssertEqual(order, [1, 2, 0])
        XCTAssertEqual(ends, 0)
        try mouse(bar, .leftMouseUp, NSPoint(x: 600, y: target.y))
        XCTAssertEqual(ends, 1)
        XCTAssertEqual(selected, [id(1)], "ドラッグでは切り替えない")
        XCTAssertTrue(dropped.isEmpty)
        // 外に落とす
        try mouse(bar, .leftMouseDown, center(0))
        try mouse(bar, .leftMouseDragged, NSPoint(x: 50, y: 300))
        try mouse(bar, .leftMouseUp, NSPoint(x: 50, y: 300))
        XCTAssertEqual(dropped, [id(1)])
        XCTAssertEqual(order, [1, 2, 0])
        // タブのない所のダブルクリック
        try mouse(bar, .leftMouseDown, NSPoint(x: 600, y: target.y))
        XCTAssertEqual(created, 0)
        try mouse(bar, .leftMouseDown, NSPoint(x: 600, y: target.y), clicks: 2)
        XCTAssertEqual(created, 1)
        // 1 回目がタブの上（閉じるボタンなど）なら新規作成しない
        try mouse(bar, .leftMouseDown, center(1))
        try mouse(bar, .leftMouseUp, center(1))
        try mouse(bar, .leftMouseDown, NSPoint(x: 600, y: target.y), clicks: 2)
        XCTAssertEqual(created, 1)
        // 多段でも、幅の違うタブを入れ替えて行き来しない
        var settings = TabBarView.Settings()
        settings.multiLine = true
        bar.settings = settings
        order = [0, 1, 2]
        refresh()
        let wide = center(1)
        try mouse(bar, .leftMouseDown, center(0))
        for dx in 0..<4 {
            try mouse(bar, .leftMouseDragged, NSPoint(x: wide.x + CGFloat(dx), y: wide.y))
            XCTAssertEqual(order, [1, 0, 2])
        }
        try mouse(bar, .leftMouseUp, wide)
        window.close()
    }

    /// 落とした位置（原版 SeparateGroup）：動かした分だけずらす。別の画面ならその画面の中、最大化していればその画面いっぱい
    func testDroppedFrame() {
        let right = NSRect(x: 1000, y: 0, width: 1000, height: 800), frame = NSRect(x: 100, y: 300, width: 400, height: 300)
        func dropped(_ dx: CGFloat, _ dy: CGFloat, maximized: Bool = false) -> NSRect {
            TabGroup.droppedFrame(frame, start: NSPoint(x: 150, y: 590), end: NSPoint(x: 150 + dx, y: 590 + dy), titleBar: 28, work: right, maximized: maximized)
        }
        XCTAssertEqual(dropped(1100, -50), NSRect(x: 1200, y: 250, width: 400, height: 300), "別の画面へ")
        XCTAssertEqual(dropped(1100, 400).maxY, 800, "上から出ない")
        XCTAssertEqual(dropped(1100, -900).maxY, 28, "タイトルバーは見える")
        XCTAssertEqual(dropped(1100, -50, maximized: true), right)
    }

    /// 第 7 次全面重测（S39）：タブを窓口の外に落とすと新しいグループ、別のグループの窓口の上ならそのグループへ、同じ窓口の中なら何もしない
    func testDropTabOutside() throws {
        let saved = TabGroup.windowAt
        defer { TabGroup.windowAt = saved }
        let a = try untitled("a"), b = try untitled("b")
        TabGroup.sync()
        b.window?.makeKeyAndOrderFront(nil)
        TabGroup.windowBecameKey(b)
        let old = try XCTUnwrap(TabGroup.group(of: a))
        TabGroup.windowAt = { _ in b.window }
        TabGroup.drop(ObjectIdentifier(a), from: b, start: .zero, end: NSPoint(x: 40, y: -30))
        XCTAssertEqual(TabGroup.group(of: a), old, "同じ窓口の中")
        TabGroup.windowAt = { _ in nil }
        TabGroup.drop(ObjectIdentifier(a), from: b, start: .zero, end: NSPoint(x: 40, y: -30))
        XCTAssertNotEqual(TabGroup.group(of: a), old, "新しいグループ")
        XCTAssertEqual(TabGroup.group(of: b), old)
        XCTAssertTrue(a.window?.isVisible == true && b.window?.isVisible == true, "両方見える")
        // 「常に手前に表示」の窓口に落とすと、それを引き継ぐ
        b.window?.level = .floating
        TabGroup.windowAt = { _ in b.window }
        TabGroup.drop(ObjectIdentifier(a), from: a, start: .zero, end: .zero)
        XCTAssertEqual(TabGroup.group(of: a), old, "落とした窓口のグループへ")
        XCTAssertTrue(a.isTopMost)
        XCTAssertTrue(a.window?.isVisible == true && b.window?.isVisible == false)
        // 後ろのタブ（b）を別のグループの窓口（c）へ：タブだけ移り、見えている窓口は変わらない
        let c = try untitled("c")
        TabGroup.sync()
        TabGroup.separate(c)
        let other = try XCTUnwrap(TabGroup.group(of: c))
        XCTAssertNotEqual(other, old)
        TabGroup.windowAt = { _ in c.window }
        TabGroup.drop(ObjectIdentifier(b), from: a, start: .zero, end: .zero)
        XCTAssertEqual(TabGroup.group(of: b), other)
        XCTAssertEqual([a, b, c].map { $0.window?.isVisible }, [true, false, true])
        XCTAssertEqual(TabGroup.model.recent(inGroup: other).first, ObjectIdentifier(c))
    }

    /// 第 7 次全面重测（S37）：まとめて表示なら、新しい窓口は今の先頭の窓口の「常に手前に表示」を引き継ぐ（原版 CEditWnd::Create）
    func testNewWindowInheritsTopMost() throws {
        let a = try untitled()
        documents.last?.showWindows()
        TabGroup.windowBecameKey(a)
        a.setTopMost(1)
        let b = try untitled()
        documents.last?.showWindows()
        XCTAssertTrue(b.isTopMost)
        TabGroup.windowBecameKey(b)
        b.setTopMost(2)
        XCTAssertFalse(a.isTopMost, "同じグループは同じ")
        let c = try untitled()
        documents.last?.showWindows()
        XCTAssertFalse(c.isTopMost)
        // まとめないときは引き継がない
        _ = EditorCore.setCommonSettings(["bDispTabWndMultiWin": "1"], section: "Common")
        c.window?.level = .floating
        TabGroup.windowBecameKey(c)
        let d = try untitled()
        documents.last?.showWindows()
        XCTAssertFalse(d.isTopMost)
    }

    /// 第 7 次全面重测（S34・S65）：ウィンドウ一覧・履歴の管理を動かして閉じると、位置を覚えて次もそこに出る
    func testListDialogsRememberPosition() throws {
        for key in ["rcWindowListDialog", "rcFavoriteDialog"] {
            let before = EditorCore.commonSetting(section: "Common", key: key) ?? ""
            defer { _ = EditorCore.setCommonSettings([key: before], section: "Common") }
            _ = EditorCore.setCommonSettings([key: "0,0,0,0"], section: "Common")
            let isList = key == "rcWindowListDialog"
            func show() throws -> NSWindow {
                isList ? try XCTUnwrap(WindowListDialog.show(parent: nil)).window : try XCTUnwrap(FavoriteDialog.show(parent: nil)).window
            }
            func close() { if isList { WindowListDialog.current?.close() } else { FavoriteDialog.current?.close() } }
            let window = try show()
            let visible = try XCTUnwrap(window.screen ?? NSScreen.main).visibleFrame
            window.setFrameOrigin(NSPoint(x: visible.minX + 40, y: visible.minY + 50))
            let moved = window.frame
            close()
            let again = try show()
            XCTAssertEqual(again.frame, moved, key)
            // 出したまま終了しても覚える
            again.setFrameOrigin(NSPoint(x: visible.minX + 70, y: visible.minY + 90))
            let last = DialogRectMemory.rect(key)
            DialogRectMemory.saveOpenDialogs()
            XCTAssertEqual(DialogRectMemory.rect(key)?.left, (last?.left ?? 0) + 30, key)
            close()
        }
    }

    /// タブを右へ・左へ（端なら何もしない）
    func testModelMoveTab() {
        var model = TabGroupModel()
        for i in 0..<3 { model.add(id(i)) }
        XCTAssertFalse(model.moveTab(id(0), by: -1))
        XCTAssertTrue(model.moveTab(id(0), by: 1))
        XCTAssertEqual(model.tabs(inGroupOf: id(0)), [id(1), id(0), id(2)])
        XCTAssertTrue(model.moveTab(id(0), by: 1))
        XCTAssertFalse(model.moveTab(id(0), by: 1))
        XCTAssertEqual(model.tabs(inGroupOf: id(0)), [id(1), id(2), id(0)])
        XCTAssertTrue(model.moveTab(id(2), by: -1))
        XCTAssertEqual(model.tabs(inGroupOf: id(0)), [id(2), id(1), id(0)])
    }

    /// 新規グループ・次（前）のグループに移動・次（前）のグループ（端まで行ったら反対の端から）
    func testModelSeparateJoinNeighbor() {
        var model = TabGroupModel()
        for i in 0..<4 { model.add(id(i)) }
        let g1 = model.group(of: id(0))!
        let g2 = model.separate(id(1))!
        let g3 = model.separate(id(2))!
        XCTAssertNotEqual(g1, g2); XCTAssertNotEqual(g2, g3)
        XCTAssertEqual(model.tabs(inGroup: g1), [id(0), id(3)])
        XCTAssertEqual(model.tabs(inGroup: g2), [id(1)])
        // 次のグループ：番号の順（g1 → g2 → g3 → g1）で、そのグループのいちばん最近のもの
        XCTAssertEqual(model.neighborGroupTop(of: id(3), forward: true), id(1))
        XCTAssertEqual(model.neighborGroupTop(of: id(1), forward: true), id(2))
        XCTAssertEqual(model.neighborGroupTop(of: id(2), forward: true), id(3))	// g1 のいちばん最近は 3
        XCTAssertEqual(model.neighborGroupTop(of: id(3), forward: false), id(2))
        // 次のグループに移動：g2 のタブの最後に
        model.join(id(0), toGroupOf: id(1))
        XCTAssertEqual(model.tabs(inGroup: g2), [id(1), id(0)])
        XCTAssertEqual(model.tabs(inGroup: g1), [id(3)])
        // グループが一つなら次のグループはない
        model.resetGroups()
        XCTAssertEqual(model.groupsByRecent.count, 1)
        XCTAssertNil(model.neighborGroupTop(of: id(0), forward: true))
    }

    /// 閉じた後は同じグループの一つ前に見ていたタブ（原版 GetNextTab）
    func testModelNextAfterClosing() {
        var model = TabGroupModel()
        for i in 0..<3 { model.add(id(i)) }		// MRU：2, 1, 0
        XCTAssertEqual(model.nextAfterClosing(id(2)), id(1))
        XCTAssertEqual(model.nextAfterClosing(id(0)), id(2))	// 最後なら最初
        model.separate(id(1))
        XCTAssertNil(model.nextAfterClosing(id(1)))				// 一つだけのグループ
    }

    /// このタブ以外・左・右（同じグループのタブの並び）
    func testModelTabsToClose() {
        var model = TabGroupModel()
        for i in 0..<5 { model.add(id(i)) }
        model.separate(id(4))
        XCTAssertEqual(model.tabsToClose(.others, from: id(2)), [id(0), id(1), id(3)])
        XCTAssertEqual(model.tabsToClose(.left, from: id(2)), [id(0), id(1)])
        XCTAssertEqual(model.tabsToClose(.right, from: id(2)), [id(3)])
        XCTAssertEqual(model.tabsToClose(.right, from: id(3)), [])
        XCTAssertEqual(model.tabsToClose(.others, from: id(4)), [])
    }

    /// 全部の窓口の順：グループ MRU 順、中はタブの並び（一覧）・MRU（閉じる）
    func testModelAllOrders() {
        var model = TabGroupModel()
        for i in 0..<4 { model.add(id(i)) }
        model.separate(id(1))
        model.activate(id(1))				// g2 がいちばん最近
        XCTAssertEqual(model.allByTabOrder, [id(1), id(0), id(2), id(3)])
        XCTAssertEqual(model.allByRecent, [id(1), id(3), id(2), id(0)])
    }

    /// 新規グループの位置：タイトルバーの高さだけ右下へ、作業領域からはみ出たら戻す、最大化はそのまま
    func testSeparatedFrame() {
        let work = NSRect(x: 0, y: 0, width: 1000, height: 800)
        XCTAssertEqual(TabGroup.separatedFrame(NSRect(x: 100, y: 300, width: 400, height: 300), titleBar: 28, work: work, maximized: false),
                       NSRect(x: 128, y: 272, width: 400, height: 300))
        XCTAssertEqual(TabGroup.separatedFrame(NSRect(x: 590, y: 10, width: 400, height: 300), titleBar: 28, work: work, maximized: false),
                       NSRect(x: 600, y: 0, width: 400, height: 300))
        XCTAssertEqual(TabGroup.separatedFrame(work, titleBar: 28, work: work, maximized: true), work)
    }

    // MARK: - 行単位のスクロール

    /// 表示の先頭はいつも行の先頭（行の高さの倍数）。下へ行くときは対象の下が入るいちばん上の行
    func testLineAlignedOrigin() {
        let lh: CGFloat = 17
        let bounds = NSSize(width: 500, height: 17 * 100 + 300)
        let visible = NSRect(x: 0, y: 0, width: 500, height: 300)
        // 下へ：caret が 50 行目
        let caret = NSRect(x: 10, y: 2 + 17 * 50, width: 2, height: 17)
        let down = EditorTextView.lineAlignedOrigin(for: caret, visible: visible, bounds: bounds, lineHeight: lh)
        XCTAssertEqual(down.y.truncatingRemainder(dividingBy: lh), 0)
        XCTAssertGreaterThanOrEqual(down.y + visible.height, caret.maxY)
        XCTAssertLessThan(down.y + visible.height - lh, caret.maxY)
        // 上へ
        let up = EditorTextView.lineAlignedOrigin(for: NSRect(x: 10, y: 2 + 17 * 10, width: 2, height: 17),
                                                  visible: NSRect(x: 0, y: 17 * 40, width: 500, height: 300), bounds: bounds, lineHeight: lh)
        XCTAssertEqual(up.y, 17 * 10)
        // 見えていれば動かさない
        let same = EditorTextView.lineAlignedOrigin(for: NSRect(x: 10, y: 2 + 17 * 3, width: 2, height: 17), visible: visible, bounds: bounds, lineHeight: lh)
        XCTAssertEqual(same, visible.origin)
    }

    /// 文書の高さ：スクロールできる量が行の高さの倍数（いちばん下でも先頭の行が欠けない）
    func testDocumentHeight() {
        XCTAssertEqual(EditorTextView.documentHeight(content: 100, visible: 300, lineHeight: 17), 300)
        let h = EditorTextView.documentHeight(content: 1000, visible: 300, lineHeight: 17)
        XCTAssertGreaterThanOrEqual(h, 1000)
        XCTAssertEqual((h - 300).truncatingRemainder(dividingBy: 17), 0, accuracy: 0.0001)
    }

    /// すべて選択して末尾へ行っても表示の先頭は行の先頭
    func testSelectAllScrollsByWholeLines() throws {
        let text = (1...300).map { "line \($0)" }.joined(separator: "\n")
        let controller = try untitled(text)
        controller.window?.setContentSize(NSSize(width: 500, height: 333))
        controller.window?.layoutIfNeeded()
        let view = controller.textView
        view.moveToBeginningOfDocument(nil)
        view.selectAll(nil)
        // 第 70 步（差異表 10）：すべて選択はカーソルを動かさない（原版 Command_SELECTALL）のでスクロールしない
        XCTAssertEqual(view.visibleRect.origin.y, 0)
        view.moveToEndOfDocument(nil)
        let origin = view.visibleRect.origin.y
        XCTAssertGreaterThan(origin, 0)
        XCTAssertEqual(origin.truncatingRemainder(dividingBy: view.lineHeight), 0, accuracy: 0.5)
    }

    // MARK: - 窓口

    /// タブバーのタブは同じグループだけ。新規グループ・次のグループに移動でタブが変わる
    func testWindowsSeparateAndJoin() throws {
        let a = try untitled(), b = try untitled(), c = try untitled()
        TabGroup.sync()
        XCTAssertTrue(TabGroup.isGrouping)
        XCTAssertEqual(TabGroup.tabs(for: a).map(\.id).count, 3)
        TabGroup.separate(c)
        XCTAssertEqual(TabGroup.tabs(for: c).map(\.id), [ObjectIdentifier(c)])
        XCTAssertEqual(Set(TabGroup.tabs(for: a).map(\.id)), [ObjectIdentifier(a), ObjectIdentifier(b)])
        XCTAssertEqual(TabGroup.otherGroupTabs(for: a).map(\.id), [ObjectIdentifier(c)])
        TabGroup.join(b, forward: true)
        XCTAssertEqual(TabGroup.tabs(for: c).map(\.id), [ObjectIdentifier(c), ObjectIdentifier(b)])
        XCTAssertEqual(TabGroup.tabs(for: a).map(\.id), [ObjectIdentifier(a)])
        // 移動した窓口だけ見え、同じグループのほか（c）は隠れる（移動する窓口がもう手前でも）
        XCTAssertTrue(b.window?.isVisible == true)
        XCTAssertFalse(c.window?.isVisible == true)
        // グループ化を解除すると一つに
        c.textView.bindWindowCommand(nil)
        XCTAssertFalse(TabGroup.isGrouping)
        XCTAssertEqual(TabGroup.tabs(for: a).count, 3)
    }

    /// 見えている窓口を閉じると、同じグループの次の窓口はすぐ見える（見えている窓口が一つもない間に AppKit が App を終えないように）
    func testClosingShownWindowShowsNextAtOnce() throws {
        let a = try untitled(), b = try untitled()
        TabGroup.sync()
        XCTAssertTrue(TabGroup.isGrouping)
        b.window?.makeKeyAndOrderFront(nil)
        TabGroup.windowBecameKey(b)
        XCTAssertFalse(a.window?.isVisible == true)
        b.close()
        XCTAssertTrue(a.window?.isVisible == true)	// 非同期の activate を待たずに
    }

    // MARK: - 隠れているタブの窓口の絵を手放す（1.0.2。EditorWindow.swift）

    private func show(_ controller: EditorWindowController) {
        controller.window?.makeKeyAndOrderFront(nil)
        TabGroup.windowBecameKey(controller)
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.1))
    }

    /// 層に描いてある絵（画面に出ているもの）
    private func layerImage(_ controller: EditorWindowController) throws -> [UInt8] {
        controller.textView.displayIfNeeded()
        CATransaction.flush()
        let layer = try XCTUnwrap(controller.window?.contentView?.layer)
        let width = Int(layer.bounds.width), height = Int(layer.bounds.height)
        var buffer = [UInt8](repeating: 0, count: width * height * 4)
        try buffer.withUnsafeMutableBytes { bytes in
            let context = try XCTUnwrap(CGContext(data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            layer.render(in: context)
        }
        return buffer
    }

    /// 編集画面の層と、その下の AppKit の層に絵があるか
    private func hasImage(_ controller: EditorWindowController) -> Bool {
        func has(_ layer: CALayer) -> Bool {
            layer.contents != nil || (layer.sublayers ?? []).contains { !($0.delegate is NSView) && has($0) }
        }
        return controller.textView.layer.map(has) ?? false
    }

    /// 古いタブの窓口だけ手放し、見せると同じ絵に戻る。手放している間も見えている窓口・作業中の窓口は変わらない
    func testHiddenTabsReleaseImagesAndRedrawWhenShown() throws {
        HiddenTabImages.delay = 1000	// 自分で手放す
        defer { HiddenTabImages.delay = 2 }
        let controllers = try (0..<6).map { try untitled("tab \($0)\nあいう 漢字\n") }
        for controller in controllers { show(controller) }
        let first = controllers[0], last = controllers[5]
        show(first)
        first.window?.makeFirstResponder(nil)	// カーソルを消す
        let before = try layerImage(first)
        XCTAssertTrue(hasImage(first))
        XCTAssertGreaterThan(Set(before).count, 2)	// 何か描いてある
        for controller in controllers.dropFirst() { show(controller) }

        // 隠れているのは 5 つ。最近の 3 つ（4・3・2）は残し、古い 2 つ（1・0）
        XCTAssertEqual(HiddenTabImages.targets().map { ObjectIdentifier($0.window) },
                       [controllers[1], controllers[0]].map { ObjectIdentifier($0.window!) })
        let key = NSApp.keyWindow
        XCTAssertTrue(HiddenTabImages.releaseNext())
        XCTAssertFalse(HiddenTabImages.releaseNext())
        XCTAssertFalse(HiddenTabImages.releaseNext())
        for (index, controller) in controllers.enumerated() {
            let window = try XCTUnwrap(controller.window as? EditorWindow)
            XCTAssertEqual(window.holdsImages, index >= 2, "\(index)")
            XCTAssertEqual(window.isVisible, index == 5, "\(index)")
            XCTAssertEqual(window.alphaValue, 1, "\(index)")
        }
        XCTAssertTrue(NSApp.keyWindow === key)
        XCTAssertFalse(hasImage(first))
        XCTAssertTrue(hasImage(last))

        // 見せると描き直す。見た目は同じ
        show(first)
        XCTAssertTrue(try XCTUnwrap(first.window as? EditorWindow).holdsImages)
        XCTAssertTrue(hasImage(first))
        first.window?.makeFirstResponder(nil)	// カーソルを消す
        let after = try layerImage(first)
        XCTAssertEqual(before.count, after.count)
        XCTAssertEqual(zip(before, after).filter { $0 != $1 }.count, 0)
    }

    /// 手放した後に隠れたまま中身が変わっても、見せると新しい中身
    func testReleasedTabShowsNewText() throws {
        HiddenTabImages.delay = 1000
        defer { HiddenTabImages.delay = 2 }
        let controllers = try (0..<5).map { try untitled("tab \($0)\n") }
        for controller in controllers { show(controller) }
        while HiddenTabImages.releaseNext() {}
        let first = controllers[0]
        XCTAssertFalse(try XCTUnwrap(first.window as? EditorWindow).holdsImages)
        first.textView.insertText("new text", replacementRange: NSRange(location: NSNotFound, length: 0))
        show(first)
        first.window?.makeFirstResponder(nil)	// カーソルを消す
        let shown = try layerImage(first)
        first.textView.needsDisplay = true
        let redrawn = try layerImage(first)
        XCTAssertEqual(zip(shown, redrawn).filter { $0 != $1 }.count, 0)
    }

    /// 隠れたまま描き直された窓口（入力ソースの切り替え等）は、また手放す
    func testHiddenTabRedrawnWhileHiddenIsReleasedAgain() throws {
        HiddenTabImages.delay = 1000
        defer { HiddenTabImages.delay = 2 }
        let controllers = try (0..<5).map { try untitled("tab \($0)\n") }
        for controller in controllers { show(controller) }
        while HiddenTabImages.releaseNext() {}
        let window = try XCTUnwrap(controllers[0].window as? EditorWindow)
        XCTAssertFalse(window.holdsImages)
        XCTAssertTrue(HiddenTabImages.targets().isEmpty)
        controllers[0].textView.needsDisplay = true
        controllers[0].textView.displayIfNeeded()
        CATransaction.flush()
        XCTAssertTrue(window.holdsImages)
        XCTAssertEqual(HiddenTabImages.targets().map { ObjectIdentifier($0.window) }, [ObjectIdentifier(window)])
        while HiddenTabImages.releaseNext() {}
        XCTAssertFalse(window.holdsImages)
    }

    /// シートのある窓口は手放さず、ほかの窓口はそのまま続ける。画面の外の窓口も動かない（グループの位置が変わらない）
    func testReleaseSkipsSheetsAndDoesNotMoveWindows() throws {
        HiddenTabImages.delay = 1000
        defer { HiddenTabImages.delay = 2 }
        let controllers = try (0..<6).map { try untitled("tab \($0)\n") }
        for controller in controllers { show(controller) }
        let withSheet = try XCTUnwrap(controllers[1].window as? EditorWindow), other = try XCTUnwrap(controllers[0].window as? EditorWindow)
        let child = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 100, height: 60), styleMask: [.titled], backing: .buffered, defer: true)
        child.isReleasedWhenClosed = false
        withSheet.addChildWindow(child, ordered: .above)
        defer { withSheet.removeChildWindow(child); child.orderOut(nil) }
        withSheet.orderOut(nil)
        let far = NSRect(x: -20000, y: -20000, width: other.frame.width, height: other.frame.height)
        other.setFrame(far, display: false)
        let shown = try XCTUnwrap(controllers[5].window).frame
        while HiddenTabImages.releaseNext() {}
        XCTAssertTrue(withSheet.holdsImages)
        XCTAssertFalse(other.holdsImages)
        XCTAssertEqual(other.frame, far)
        XCTAssertEqual(TabGroup.group(of: controllers[5]).flatMap { TabGroup.frames[$0] }, shown)
    }

    /// まとめて表示しないときは何も手放さない
    func testImagesStayWithoutGrouping() throws {
        _ = EditorCore.setCommonSettings(["bDispTabWndMultiWin": "1"], section: "Common")
        for controller in try (0..<6).map({ try untitled("tab \($0)") }) { show(controller) }
        XCTAssertTrue(HiddenTabImages.targets().isEmpty)
    }

    /// 編集の窓口の絵は 1 色 8 ビット（既定は 16 ビットで、メモリが 2 倍）
    func testEditorWindowUses8BitImages() throws {
        XCTAssertEqual(try untitled().window?.depthLimit, .twentyfourBitRGB)
    }

    /// 第 72 步（差異表 28）：まとめて表示で最後のタブを閉じるボタン・「閉じる」で閉じると(無題)を残す（原版 MYWM_CLOSE）。
    /// 窓口そのものを閉じる（WM_CLOSE 相当）ときは残さない
    func testRetainEmptyWindowOnLastTabClose() throws {
        _ = EditorCore.setCommonSettings(["bTab_RetainEmptyWin": "1"], section: "Common")
        let a = try untitled()
        TabGroup.sync()
        XCTAssertTrue(TabGroup.isGrouping)
        let before = Set(EditorWindowController.allControllers.map(ObjectIdentifier.init))
        TabGroup.close(ObjectIdentifier(a))
        let added = EditorWindowController.allControllers.filter { !before.contains(ObjectIdentifier($0)) }
        XCTAssertEqual(1, added.count, "(無題)を残す")
        for controller in added { if let d = controller.document as? SakuraDocument { documents.append(d) } }
        XCTAssertTrue(added.first?.editorDocument.path.isEmpty == true)
        // 窓口を直接閉じるときは残さない
        let b = try XCTUnwrap(added.first)
        let before2 = Set(EditorWindowController.allControllers.map(ObjectIdentifier.init))
        b.close()
        XCTAssertTrue(EditorWindowController.allControllers.allSatisfy { before2.contains(ObjectIdentifier($0)) })
    }

    /// 第 8 次全面测试（B7）：最後のタブを命令で閉じると(無題)を残す（閉じる＝メニュー・⌘W・キー、保存して閉じる、すべて閉じる。原版 MYWM_CLOSE）。
    /// グループを閉じる・タイトルバーの閉じるボタン・全終了では残さない
    func testEveryCloseCommandRetainsEmptyWindow() throws {
        _ = EditorCore.setCommonSettings(["bTab_RetainEmptyWin": "1"], section: "Common")
        func added(_ name: String, _ count: Int, _ close: (EditorWindowController) -> Void, line: UInt = #line) throws {
            let last = try untitled(), document = last.document as? SakuraDocument
            TabGroup.sync()
            XCTAssertNil(TabGroup.model.nextAfterClosing(ObjectIdentifier(last)), "\(name)：グループの最後のタブ", line: line)
            let before = Set(EditorWindowController.allControllers.map(ObjectIdentifier.init))
            close(last)
            let until = Date(timeIntervalSinceNow: 1)
            while Date() < until, EditorWindowController.allControllers.contains(where: { $0 === last }) { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01)) }
            XCTAssertFalse(EditorWindowController.allControllers.contains { $0 === last }, "\(name)：閉じた", line: line)
            documents.removeAll { $0 === document }
            let new = EditorWindowController.allControllers.filter { !before.contains(ObjectIdentifier($0)) }
            XCTAssertEqual(new.count, count, name, line: line)
            for controller in new {
                XCTAssertTrue(controller.editorDocument.path.isEmpty, name, line: line)
                (controller.document as? SakuraDocument)?.close()
            }
        }
        try added("メニュー・⌘W の「閉じる」", 1) { $0.window?.performClose(NSMenuItem()) }
        try added("キーの「閉じる」", 1) { CommandTable.perform(31320, from: $0.textView) }
        try added("保存して閉じる", 1) { ($0.document as? SakuraDocument)?.saveAndClose(nil) }
        try added("すべて閉じる", 1) { $0.textView.winCloseAllCommand(nil) }
        try added("グループを閉じる", 0) { $0.textView.groupCloseCommand(nil) }
        try added("タイトルバーの閉じるボタン", 0) { $0.titleBarClose(nil) }
        try added("全終了", 0) { controller in
            TabGroup.suppressRetainEmpty = true
            controller.window?.performClose(nil)
            TabGroup.suppressRetainEmpty = false
        }
        _ = EditorCore.setCommonSettings(["bTab_RetainEmptyWin": "0"], section: "Common")
        try added("設定が切のとき", 0) { $0.window?.performClose(nil) }
    }

    /// 左・右・ほかを閉じる：同じグループの並び。2 つ以上なら確認（bCloseAllConfirm）、キャンセルなら閉じない
    func testCloseLeftRightOthers() throws {
        let a = try untitled(), b = try untitled(), c = try untitled(), d = try untitled()
        TabGroup.sync()
        var closing: [EditorWindowController] = []
        TabGroup.closeControllers = { controllers, completion in closing = controllers; completion(true) }
        b.textView.tabCloseCommand(CommandSender(EditorTextView.TabCommandCode.tabCloseLeft))
        XCTAssertEqual(closing.map(ObjectIdentifier.init), [ObjectIdentifier(a)])
        b.textView.tabCloseCommand(CommandSender(EditorTextView.TabCommandCode.tabCloseRight))
        XCTAssertEqual(closing.map(ObjectIdentifier.init), [ObjectIdentifier(c), ObjectIdentifier(d)])
        // 確認
        _ = EditorCore.setCommonSetting("1", section: "Common", key: "bCloseAllConfirm")
        var asked: String?
        EditorTextView.confirmCloseAll = { message in asked = message; return false }
        closing = []
        b.textView.tabCloseCommand(CommandSender(EditorTextView.TabCommandCode.tabCloseOther))
        XCTAssertEqual(asked, EditorCore.resourceString(34656))
        XCTAssertTrue(closing.isEmpty)
        EditorTextView.confirmCloseAll = { _ in true }
        b.textView.tabCloseCommand(CommandSender(EditorTextView.TabCommandCode.tabCloseOther))
        XCTAssertEqual(Set(closing.map(ObjectIdentifier.init)), [ObjectIdentifier(a), ObjectIdentifier(c), ObjectIdentifier(d)])
        // 1 つだけなら確認しない
        asked = nil
        a.textView.tabCloseCommand(CommandSender(EditorTextView.TabCommandCode.tabCloseLeft))
        XCTAssertNil(asked)
    }

    /// すべて閉じる・グループを閉じる：自分のグループだけ
    func testCloseAllOwnGroup() throws {
        let a = try untitled(), b = try untitled(), c = try untitled()
        TabGroup.sync()
        TabGroup.separate(c)
        var closing: [EditorWindowController] = []
        TabGroup.closeControllers = { controllers, completion in closing = controllers; completion(true) }
        a.textView.winCloseAllCommand(nil)
        XCTAssertEqual(Set(closing.map(ObjectIdentifier.init)), [ObjectIdentifier(a), ObjectIdentifier(b)])
        c.textView.groupCloseCommand(nil)
        XCTAssertEqual(closing.map(ObjectIdentifier.init), [ObjectIdentifier(c)])
    }

    /// 本当に閉じる：変更のない窓口は順に閉じる
    func testSequentialCloserClosesUnmodified() throws {
        let a = try untitled(), b = try untitled()
        let done = expectation(description: "closed")
        TabGroup.requestClose([ObjectIdentifier(a), ObjectIdentifier(b)], checkConfirm: false) { ok in
            XCTAssertTrue(ok)
            done.fulfill()
        }
        wait(for: [done], timeout: 5)
        XCTAssertFalse(EditorWindowController.allControllers.contains { $0 === a || $0 === b })
    }

    /// 1.0.2（卡死测试）：いくつものタブを閉じる前に、最後に閉じるものを先に見せる（一つ閉じるたびに次のタブを作らない）。
    /// 二つまで・見ているタブが入っていない・まとめていないときは、そのまま
    func testLastTabToCloseIsShownFirst() throws {
        let tabs = try (0..<4).map { _ in try untitled() }
        TabGroup.sync()
        func shown(_ body: () -> Void) -> [Int] {
            TabGroup.activate(ObjectIdentifier(tabs[0]))
            TabGroup.windowBecameKey(tabs[0])
            body()
            return tabs.indices.filter { tabs[$0].window?.isVisible == true }
        }
        XCTAssertEqual(shown { TabGroup.showLastToClose(Array(tabs[0...1])) }, [0])
        XCTAssertEqual(shown { TabGroup.showLastToClose(Array(tabs[1...3])) }, [0])
        XCTAssertTrue(shown { TabGroup.showLastToClose(Array(tabs[0...2])) }.contains(2))
        XCTAssertTrue(shown { TabGroup.showLastToClose([tabs[3], tabs[0], tabs[1]]) }.contains(1), "閉じる順の最後")
        // 閉じないタブも見えている（フルスクリーンのタブの上に重ねて見ているときなど）：その上に出さない
        XCTAssertEqual(shown {
            tabs.dropFirst().forEach { $0.window?.orderOut(nil) }
            tabs[3].window?.orderFront(nil)
            TabGroup.showLastToClose(Array(tabs[0...2]))
        }, [0, 3])
        _ = EditorCore.setCommonSettings(["bDispTabWndMultiWin": "1"], section: "Common")
        TabGroup.settingsChanged()
        TabGroup.lastShown = nil
        TabGroup.showLastToClose(tabs)
        XCTAssertNil(TabGroup.lastShown)
    }

    /// 1.0.2（卡死测试）：閉じた窓口は、全部閉じ終わるのを待たないで手放す（前は、最後にまとめて手放す間、画面が止まった）。閉じる順は頼んだとおり
    func testClosedTabsAreReleasedOnTheWay() throws {
        struct Weak { weak var controller: EditorWindowController? }
        var tabs: [Weak] = [], order: [Int] = [], left = 0
        let count = 40
        autoreleasepool {
            for _ in 0..<count { if let tab = try? untitled() { tabs.append(Weak(controller: tab)) } }
            documents = []	// 持っていない
            TabGroup.sync()
        }
        XCTAssertEqual(tabs.count, count)
        let observer = NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: nil, queue: nil) { note in
            guard let window = note.object as? NSWindow, let i = tabs.firstIndex(where: { $0.controller != nil && $0.controller?.window === window }) else { return }
            order.append(i)
            if i == count - 1 { left = tabs.filter { $0.controller != nil }.count }	// 最後の一つを閉じるとき、まだ残っている数
        }
        defer { NotificationCenter.default.removeObserver(observer) }
        let done = expectation(description: "closed")
        autoreleasepool {
            TabGroup.requestClose(tabs.compactMap { $0.controller.map { ObjectIdentifier($0) } }, checkConfirm: false) { ok in
                XCTAssertTrue(ok)
                done.fulfill()
            }
        }
        wait(for: [done], timeout: 60)
        XCTAssertEqual(order, Array(0..<count))
        XCTAssertLessThan(left, count / 2)
    }

    /// 1.0.2（卡死测试）：macOS のタブを全部閉じるときも、最後に閉じるタブを先に選ぶ（閉じるたびに隣のタブへ替わらない）。
    /// 残るタブがあるときは、macOS に任せる
    func testClosingAllMacTabsSelectsTheLastOneFirst() throws {
        _ = EditorCore.setCommonSettings(["bDispTabWnd": "0"], section: "Common")
        NotificationCenter.default.post(name: WindowBarSettings.didChangeNotification, object: nil)
        TabGroup.settingsChanged()
        XCTAssertFalse(TabGroup.isGrouping)
        for count in [5, 4] {	// 5 つのうち閉じる数
            let tabs = try (0..<5).map { _ in try untitled() }, windows = try tabs.map { try XCTUnwrap($0.window) }
            windows[0].orderFront(nil)
            for (left, right) in zip(windows, windows.dropFirst()) { left.addTabbedWindow(right, ordered: .above) }
            let group = try XCTUnwrap(windows[0].tabGroup)
            XCTAssertEqual(group.windows.count, 5)
            group.selectedWindow = windows[0]
            XCTAssertTrue(group.selectedWindow === windows[0])
            var selected: [Int?] = []	// 閉じるときに選んでいたタブ
            let observer = NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: nil, queue: nil) { note in
                guard let window = note.object as? NSWindow, windows.contains(window) else { return }
                selected.append(windows.firstIndex { $0 === group.selectedWindow })
            }
            let done = expectation(description: "closed")
            TabGroup.requestClose(tabs.prefix(count).map { ObjectIdentifier($0) }, checkConfirm: false) { ok in
                XCTAssertTrue(ok)
                done.fulfill()
            }
            wait(for: [done], timeout: 20)
            NotificationCenter.default.removeObserver(observer)
            XCTAssertEqual(selected.count, count)
            // 最後の一つを閉じるときは、もうタブのグループがない。一つ残るときは、閉じるたびに macOS が次のタブを選ぶ
            if count == 5 { XCTAssertEqual(selected.prefix(4), [4, 4, 4, 4]) } else { XCTAssertNotEqual(selected.first, 4) }
            XCTAssertEqual(windows.filter(\.isVisible).count, count == 5 ? 0 : 1)
            XCTAssertEqual(EditorWindowController.allControllers.filter { tab in tabs.contains { $0 === tab } }.count, 5 - count)
        }
    }

    /// タブを右へ・左へ（命令）
    func testMoveTabCommand() throws {
        let a = try untitled(), b = try untitled()
        TabGroup.sync()
        a.textView.tabMoveCommand(CommandSender(EditorTextView.TabCommandCode.tabMoveRight))
        XCTAssertEqual(TabGroup.tabs(for: a).map(\.id), [ObjectIdentifier(b), ObjectIdentifier(a)])
        a.textView.tabMoveCommand(CommandSender(EditorTextView.TabCommandCode.tabMoveLeft))
        XCTAssertEqual(TabGroup.tabs(for: a).map(\.id), [ObjectIdentifier(a), ObjectIdentifier(b)])
    }

    /// メニューの名前・打勾・使える／使えない（原版 IsFuncEnable・IsFuncChecked・SetMenuFuncSel）
    func testValidateMenuItems() throws {
        let a = try untitled()
        func item(_ selector: Selector, _ tag: Int) -> NSMenuItem {
            let item = NSMenuItem(title: "x", action: selector, keyEquivalent: "")
            item.tag = tag
            return item
        }
        let view = a.textView
        typealias C = EditorTextView.TabCommandCode
        let bind = item(#selector(EditorTextView.bindWindowCommand(_:)), C.bindWindow)
        let other = item(#selector(EditorTextView.tabCloseCommand(_:)), C.tabCloseOther)
        let left = item(#selector(EditorTextView.tabCloseCommand(_:)), C.tabCloseLeft)
        let next = item(#selector(EditorTextView.neighborGroupCommand(_:)), C.nextGroup)
        let move = item(#selector(EditorTextView.tabMoveCommand(_:)), C.tabMoveRight)
        // まとめている
        XCTAssertEqual(view.validateTabGroupMenuItem(bind), true)
        XCTAssertEqual(bind.title, L10n.tr("グループ化を解除", comment: "F_TAB_GROUPDEL"))
        XCTAssertEqual(bind.state, .on)
        XCTAssertEqual(view.validateTabGroupMenuItem(next), true)
        XCTAssertEqual(view.validateTabGroupMenuItem(other), true)
        XCTAssertEqual(other.title, L10n.tr("このタブ以外を閉じる", comment: "F_TAB_CLOSEOTHER_TAB"))
        // まとめない（タブバーはある）
        _ = EditorCore.setCommonSetting("1", section: "Common", key: "bDispTabWndMultiWin")
        XCTAssertEqual(view.validateTabGroupMenuItem(bind), true)
        XCTAssertEqual(bind.title, L10n.tr("グループ化", comment: "F_TAB_GROUPIZE"))
        XCTAssertEqual(bind.state, .off)
        XCTAssertEqual(view.validateTabGroupMenuItem(next), false)
        XCTAssertEqual(view.validateTabGroupMenuItem(move), true)
        // タブバーなし
        _ = EditorCore.setCommonSetting("0", section: "Common", key: "bDispTabWnd")
        XCTAssertEqual(view.validateTabGroupMenuItem(bind), false)
        XCTAssertEqual(view.validateTabGroupMenuItem(left), false)
        XCTAssertEqual(view.validateTabGroupMenuItem(move), false)
        XCTAssertEqual(view.validateTabGroupMenuItem(other), true)
        XCTAssertEqual(other.title, L10n.tr("このウィンドウ以外を閉じる", comment: "F_TAB_CLOSEOTHER_WINDOW"))
        XCTAssertEqual(view.validateTabGroupMenuItem(item(#selector(EditorTextView.dlgWinListCommand(_:)), C.dlgWinList)), true)
    }

    /// 命令の表：15 の功能编号が命令につながっている
    func testCommandTable() {
        for code in [31321, 31333, 31336, 31337] + Array(31380...31390) {
            XCTAssertNotNil(CommandTable.selector(for: code), "\(code)")
        }
    }

    // MARK: - ウィンドウ一覧

    /// ウィンドウ一覧のメニュー：全部の窓口（隠れているタブも）、今の窓口に打勾、「1 パス」の形
    func testWindowListMenu() throws {
        let a = try untitled(), b = try untitled()
        TabGroup.sync()
        let items = WindowListMenu.items(current: b)
        XCTAssertGreaterThanOrEqual(items.count, 2)
        let mine = items.filter { ($0.representedObject as? ObjectIdentifier).map { [ObjectIdentifier(a), ObjectIdentifier(b)].contains($0) } ?? false }
        XCTAssertEqual(mine.count, 2)
        XCTAssertEqual(mine.first { $0.representedObject as? ObjectIdentifier == ObjectIdentifier(b) }?.state, .on)
        XCTAssertTrue(items[0].title.contains("1"), items[0].title)
        // タブバーのタブ一覧：表示切替・ほかのグループは「すべて表示」か並べる
        TabGroup.separate(b)
        a.updateWindowBars()
        let tabBar = try XCTUnwrap(a.tabBarView)
        let menu = tabBar.listMenu(paths: false, switchable: true, showOthers: false)
        XCTAssertNotNil(menu.item(withTag: 100))
        XCTAssertEqual(menu.item(withTag: 101)?.title, RecentMenu.labelWithoutMnemonic(EditorCore.resourceString(34738)))
        XCTAssertNil(menu.items.first { $0.representedObject as? ObjectIdentifier == ObjectIdentifier(b) })
        let all = tabBar.listMenu(paths: false, switchable: true, showOthers: true)
        XCTAssertNil(all.item(withTag: 101))
        XCTAssertNotNil(all.items.first { $0.representedObject as? ObjectIdentifier == ObjectIdentifier(b) })
    }

    /// ウィンドウ一覧ダイアログ：一覧、チェック、閉じる・上書き保存はチェックした窓口だけ
    func testWindowListDialog() throws {
        let a = try untitled(), b = try untitled()
        let dialog = try XCTUnwrap(WindowListDialog.show(parent: a.window))
        XCTAssertEqual(dialog.window.identifier?.rawValue, "WindowListDialog")
        XCTAssertTrue(dialog.window.styleMask.contains(.resizable))
        let ids = dialog.entries.map(\.id)
        XCTAssertTrue(ids.contains(ObjectIdentifier(a)) && ids.contains(ObjectIdentifier(b)))
        let rowB = try XCTUnwrap(ids.firstIndex(of: ObjectIdentifier(b)))
        dialog.setChecked(rowB, true)
        XCTAssertEqual(dialog.checkedControllers.map(ObjectIdentifier.init), [ObjectIdentifier(b)])
        var savedList: [EditorWindowController] = []
        WindowListDialog.save = { controllers, completion in savedList += controllers; completion() }
        dialog.buttonClicked("IDC_BUTTON_SAVE")
        XCTAssertEqual(savedList.map(ObjectIdentifier.init), [ObjectIdentifier(b)])
        var closing: [EditorWindowController] = []
        TabGroup.closeControllers = { controllers, completion in closing = controllers; completion(true) }
        dialog.buttonClicked("IDC_BUTTON_CLOSE")
        XCTAssertEqual(closing.map(ObjectIdentifier.init), [ObjectIdentifier(b)])
        // 2 度目は同じダイアログ
        XCTAssertTrue(WindowListDialog.show(parent: nil) === dialog)
        dialog.buttonClicked("IDOK")
        XCTAssertNil(WindowListDialog.current)
        XCTAssertFalse(dialog.window.isVisible)
    }

    // MARK: - 第 4 次全面重测の補测（タブバー：OpenNewWin・CloseOneWin・ChgWndByWheel）

    /// 外から開くときは新しいウインドウ（原版 CControlTray::OpenNewEditor(…, m_bNewWindow)：設定があれば新しいグループ）。
    /// 単体テストの xctest は文書の種類を持たず openDocument を最後まで通せないので、判断（opensInNewGroup）と
    /// その後の新しいグループ（TabGroupModel.newGroupForNextWindow：Step72Tests.testModelNewGroupForNextWindow）を分けて確かめる
    func testOpenFromOutsideFollowsNewWindowSetting() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("outside-\(UUID().uuidString).txt")
        let controller = SakuraDocumentController()
        defer { SakuraDocumentController.externalOpenOverride = nil }
        _ = try untitled()
        TabGroup.sync()
        XCTAssertTrue(TabGroup.isGrouping)
        SakuraDocumentController.externalOpenOverride = true
        _ = EditorCore.setCommonSettings(["bNewWindow": "1"], section: "Common")
        XCTAssertTrue(controller.opensInNewGroup(url), "外から開くと新しいグループ")
        _ = EditorCore.setCommonSettings(["bNewWindow": "0"], section: "Common")
        XCTAssertFalse(controller.opensInNewGroup(url), "設定がなければ同じグループのタブ")
        _ = EditorCore.setCommonSettings(["bNewWindow": "1"], section: "Common")
        SakuraDocumentController.externalOpenOverride = false
        XCTAssertFalse(controller.opensInNewGroup(url), "App の中（開くダイアログ等）から開くときは設定を見ない")
    }

    /// タブバーの右端の閉じるボタン（原版 CTabWnd::OnLButtonUp・OnMouseMove：まとめて表示で m_bTab_CloseOneWin が偽なら
    /// 「タブを閉じる」（F_WINCLOSE）、真なら「グループを閉じる」（F_GROUPCLOSE）。まとめないときは「編集の全終了」（F_EXITALLEDITORS））
    func testTabBarCloseButtonFollowsCloseOneWin() throws {
        func bar() -> (TabBarView, NSButton?) {
            let bar = TabBarView(settings: TabBarView.Settings.current)
            return (bar, bar.subviews.compactMap { $0 as? NSButton }.first { $0.accessibilityIdentifier() == "tabBar.close" })
        }
        func press() throws -> Int? {
            let (tabBar, button) = bar()
            var run: Int?
            tabBar.onCloseButton = { run = $0 }
            try XCTUnwrap(button).performClick(nil)
            return run
        }
        _ = EditorCore.setCommonSettings(["bTab_CloseOneWin": "0"], section: "Common")
        XCTAssertEqual(bar().1?.toolTip, "タブを閉じる")
        XCTAssertEqual(try press(), 31320, "F_WINCLOSE")
        _ = EditorCore.setCommonSettings(["bTab_CloseOneWin": "1"], section: "Common")
        XCTAssertEqual(bar().1?.toolTip, "グループを閉じる")
        XCTAssertEqual(try press(), 31380, "F_GROUPCLOSE")
        _ = EditorCore.setCommonSettings(["bDispTabWndMultiWin": "1"], section: "Common")
        XCTAssertEqual(bar().1?.toolTip, "編集の全終了")
        XCTAssertEqual(try press(), 30194, "F_EXITALLEDITORS")
        // 設定が変わると今あるタブバーのツールチップも変わる
        let (live, button) = bar()
        _ = EditorCore.setCommonSettings(["bDispTabWndMultiWin": "0", "bTab_CloseOneWin": "0"], section: "Common")
        live.settings = TabBarView.Settings.current
        XCTAssertEqual(button?.toolTip, "タブを閉じる")
    }

    /// タイトルバーの閉じるボタン（原版 CEditWnd の SC_CLOSE → CKeyBind::GetDefFuncCode(VK_F4, ALT)：
    /// まとめて表示で m_bTab_CloseOneWin が偽なら F_GROUPCLOSE（グループを全部閉じる。変更のある文書は 1 つずつ確認）、真なら F_WINCLOSE（このタブだけ））
    func testTitleBarCloseFollowsCloseOneWin() throws {
        var closed: [ObjectIdentifier] = []
        TabGroup.closeControllers = { controllers, done in
            closed += controllers.map(ObjectIdentifier.init)
            done(true)
        }
        _ = EditorCore.setCommonSettings(["bTab_CloseOneWin": "1", "bCloseAllConfirm": "0"], section: "Common")
        let a = try untitled(), b = try untitled()
        TabGroup.sync()
        b.window?.makeKeyAndOrderFront(nil)
        TabGroup.windowBecameKey(b)
        let button = try XCTUnwrap(b.window?.standardWindowButton(.closeButton))
        XCTAssertTrue(button.target === b && button.action == #selector(EditorWindowController.closeButtonPressed(_:)))
        XCTAssertEqual(EditorWindowController.titleBarCloseCommand, 31320)
        b.titleBarClose(button)
        XCTAssertFalse(EditorWindowController.allControllers.contains { $0 === b }, "このタブだけ閉じる")
        XCTAssertTrue(EditorWindowController.allControllers.contains { $0 === a })
        XCTAssertTrue(closed.isEmpty)

        _ = EditorCore.setCommonSettings(["bTab_CloseOneWin": "0"], section: "Common")
        let c = try untitled()
        TabGroup.sync()
        c.window?.makeKeyAndOrderFront(nil)
        TabGroup.windowBecameKey(c)
        XCTAssertEqual(EditorWindowController.titleBarCloseCommand, 31380)
        c.titleBarClose(nil)
        XCTAssertEqual(Set(closed), [ObjectIdentifier(a), ObjectIdentifier(c)], "グループを全部閉じる（a も）")

        // performClose（⌘W の「閉じる」など）はボタンを押す形になるが、タイトルバーの閉じるとは扱わない（グループを閉じない）
        closed = []
        let d = try untitled(), e = try untitled()
        TabGroup.sync()
        e.window?.makeKeyAndOrderFront(nil)
        TabGroup.windowBecameKey(e)
        XCTAssertTrue(CommandTable.perform(31320, from: e.textView), "F_WINCLOSE")
        XCTAssertFalse(EditorWindowController.allControllers.contains { $0 === e }, "このタブだけ閉じる")
        XCTAssertTrue(EditorWindowController.allControllers.contains { $0 === d })
        XCTAssertTrue(closed.isEmpty, "グループは閉じない")

        // まとめないときは設定に関係なくこの窓口だけ（F_WINCLOSE）
        _ = EditorCore.setCommonSettings(["bDispTabWndMultiWin": "1"], section: "Common")
        XCTAssertEqual(EditorWindowController.titleBarCloseCommand, 31320)
    }

    /// ⌘W（Mac 方案の 閉じる）はいつも F_WINCLOSE（このタブだけ）。⌥F4 などのデフォルト機能はメニューにも出る（原版 GetMenuLabel）
    func testCloseShortcutsFollowTheOriginal() {
        _ = EditorCore.setCommonSettings(["bTab_CloseOneWin": "0"], section: "Common")
        XCTAssertEqual(KeyCommands.command(for: KeyStroke(0x57, .ctrl), scheme: .mac), 31320, "⌘W は 閉じる")
        XCTAssertEqual(KeyCommands.command(for: KeyStroke(115, .alt), scheme: .windows), 31380, "⌥F4 はグループを閉じる")
        XCTAssertEqual(KeyCommands.command(for: KeyStroke(115, .ctrl), scheme: .windows), 31320, "⌃F4 は 閉じる")
        XCTAssertEqual(KeyCommands.menuStroke(for: 31380, scheme: .windows), KeyStroke(115, .alt))
        _ = EditorCore.setCommonSettings(["bTab_CloseOneWin": "1"], section: "Common")
        XCTAssertEqual(KeyCommands.command(for: KeyStroke(115, .alt), scheme: .windows), 31320, "⌥F4 は 閉じる")
        XCTAssertNil(KeyCommands.menuStroke(for: 31380, scheme: .windows), "グループを閉じる にキーはない")
    }

    /// マウスホイールでウィンドウ切替（原版 CEditWnd::DoMouseWheel：m_bChgWndByWheel のときタブの上のホイールで前後の窓口）
    func testWheelOnTabBarFollowsSetting() throws {
        let objects = (0..<3).map { _ in NSObject() }
        let tabs = objects.map { TabBarView.Tab(id: ObjectIdentifier($0), title: "t", toolTip: "", path: "") }
        func wheel(_ on: Bool, delta: Int32) -> ObjectIdentifier? {
            var settings = TabBarView.Settings()
            settings.wheelSwitch = on
            let bar = TabBarView(settings: settings)
            bar.setTabs(tabs, selected: tabs[1].id)
            var selected: ObjectIdentifier?
            bar.onSelect = { selected = $0 }
            let cg = try? XCTUnwrap(CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: delta, wheel2: 0, wheel3: 0))
            if let cg, let event = NSEvent(cgEvent: cg) { bar.scrollWheel(with: event) }
            return selected
        }
        XCTAssertNil(wheel(false, delta: -1), "設定がなければ切り替えない")
        XCTAssertEqual(wheel(true, delta: -1), tabs[2].id, "下に回すと次")
        XCTAssertEqual(wheel(true, delta: 1), tabs[0].id, "上に回すと前")
        // 設定が現在の設定から読まれる
        _ = EditorCore.setCommonSettings(["bChgWndByWheel": "1"], section: "Common")
        XCTAssertTrue(TabBarView.Settings.current.wheelSwitch)
        _ = EditorCore.setCommonSettings(["bChgWndByWheel": "0"], section: "Common")
        XCTAssertFalse(TabBarView.Settings.current.wheelSwitch)
    }
}
