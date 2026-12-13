// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge
import XCTest

/// 第 60 步：窓口の分割（SplitPanes.swift）、ミニマップ（MiniMap.swift）、窓口の並べ方（WindowArrange.swift）の測試。
///
/// 分割の決まり（原版 CSplitterWnd::DoSplit・VSplitOnOff 等：分割位置、写すペイン、作業中のペイン）は SplitState で窓口なしに、
/// ペインの動き（別々にスクロール、同期スクロール、入力が全部のペインに出る、分割位置が残る）は本物の EditorWindowController で確かめる。
/// 画面での見え方は界面テスト testWindowSplitMiniMapAndArrange の截图
final class WindowSplitTests: XCTestCase {
    private static let settingKeys = ["bSplitterWndVScroll", "bSplitterWndHScroll", "bDispMiniMap", "nMiniMapWidth", "nMiniMapFontSize"]
    private var savedSettings: [String: String] = [:]
    private var controllers: [EditorWindowController] = []
    private let size = NSSize(width: 800, height: 600)

    override func setUpWithError() throws {
        _ = TestCore.home
        _ = NSApplication.shared
        for key in Self.settingKeys {
            savedSettings[key] = EditorCore.commonSetting(section: "Common", key: key) ?? ""
        }
        _ = EditorCore.setCommonSetting("1", section: "Common", key: "bSplitterWndVScroll")
        _ = EditorCore.setCommonSetting("1", section: "Common", key: "bSplitterWndHScroll")
        _ = EditorCore.setCommonSetting("0", section: "Common", key: "bDispMiniMap")
        _ = EditorCore.setCommonSetting("150", section: "Common", key: "nMiniMapWidth")
        _ = EditorCore.setCommonSetting("-2", section: "Common", key: "nMiniMapFontSize")
        MiniMapSettings.forget()
    }

    override func tearDown() {
        for controller in controllers {
            controller.window?.level = .normal
            controller.window?.orderOut(nil)
        }
        controllers = []
        for (key, value) in savedSettings {
            _ = EditorCore.setCommonSetting(value, section: "Common", key: key)
        }
        MiniMapSettings.forget()
    }

    private func makeController(lines: Int = 200) throws -> EditorWindowController {
        let document = try XCTUnwrap(EditorDocument())
        let text = (1...lines).map { "line \($0)" }.joined(separator: "\n")
        XCTAssertEqual(document.insert(text, at: EditorPosition(line: 0, column: 0)), .success)
        let controller = EditorWindowController(document: document)
        controllers.append(controller)
        controller.window?.setFrame(NSRect(x: 100, y: 100, width: 800, height: 600), display: false)
        controller.window?.contentView?.layoutSubtreeIfNeeded()
        controller.textView.contentDidChange()
        return controller
    }

    private func copy(_ from: Int, _ to: Int) -> SplitState.Copy { SplitState.Copy(from: from, to: to) }

    // MARK: - 分割の決まり（原版 CSplitterWnd）

    /// 上下に分割 → 左右に分割（4 つ）→ 左右分割の解除 → 上下分割の解除 → 縦横に分割 → 縦横分割の解除
    func testSplitToggles() {
        var state = SplitState()
        var plan = state.toggleVertical(size: size)
        XCTAssertEqual([state.rows, state.cols], [2, 1])
        XCTAssertEqual(state.vPos, 300, "高さの半分")
        XCTAssertEqual(plan.copies, [copy(0, 2)], "上のペインを下へ写す")
        XCTAssertTrue(plan.bottomBelowTop, "下のペインは上のペインの表示の続き")
        XCTAssertTrue(plan.chooseActiveByCaret)

        plan = state.toggleHorizontal(size: size)
        XCTAssertEqual([state.rows, state.cols], [2, 2])
        XCTAssertEqual(state.hPos, 400, "幅の半分")
        XCTAssertEqual(state.vPos, 300, "上下の位置はそのまま")
        XCTAssertEqual(plan.copies, [copy(0, 1), copy(2, 3)])
        XCTAssertFalse(plan.bottomBelowTop)

        // 右下が作業中で左右分割の解除：右のペインが残る（原版：作業中が 0・2 でなければ 1→0、3→2）
        state.activePane = 3
        plan = state.toggleHorizontal(size: size)
        XCTAssertEqual([state.rows, state.cols], [2, 1])
        XCTAssertEqual(plan.copies, [copy(1, 0), copy(3, 2)])
        XCTAssertEqual(state.activePane, 2)

        plan = state.toggleVertical(size: size)
        XCTAssertEqual([state.rows, state.cols], [1, 1])
        XCTAssertEqual(plan.copies, [copy(2, 0)], "作業中の下のペインを残す")
        XCTAssertEqual(state.activePane, 0)

        plan = state.toggleBoth(size: size)
        XCTAssertEqual([state.rows, state.cols], [2, 2])
        XCTAssertEqual(plan.copies, [copy(0, 1), copy(0, 2), copy(0, 3)])
        plan = state.toggleBoth(size: size)
        XCTAssertEqual([state.rows, state.cols], [1, 1])
        XCTAssertEqual(plan.copies, [], "左上が作業中なら写さない")
    }

    /// 端（32 点）より近い位置・反対側の端（大きさ - 64）より遠い位置は分割しない（原版 nLimit）
    func testSplitLimits() {
        var state = SplitState()
        _ = state.doSplit(horizontal: 0, vertical: 300, size: size)
        var plan = state.doSplit(horizontal: 0, vertical: 20, size: size)
        XCTAssertEqual([state.rows, state.cols], [1, 1], "上の端まで動かすと分割をやめる")
        XCTAssertEqual(plan.copies, [copy(2, 0)], "下のペインが残る（原版 bVUp）")
        _ = state.doSplit(horizontal: 0, vertical: 300, size: size)
        plan = state.doSplit(horizontal: 0, vertical: 540, size: size)
        XCTAssertEqual([state.rows, state.cols], [1, 1], "下の端まで")
        XCTAssertEqual(plan.copies, [], "上のペインが残る")
        _ = state.doSplit(horizontal: 31, vertical: 0, size: size)
        XCTAssertEqual([state.rows, state.cols], [1, 1])
        _ = state.doSplit(horizontal: 32, vertical: 0, size: size)
        XCTAssertEqual([state.rows, state.cols], [1, 2])
        XCTAssertEqual(state.hPos, 32)
    }

    /// ペインの場所（間に 3 点の分割バー）とバーへのヒットテスト（バーの前後 2 点まで）
    func testPaneFramesAndHitTest() {
        var state = SplitState()
        _ = state.doSplit(horizontal: 400, vertical: 300, size: size)
        XCTAssertEqual(state.frame(of: 0, in: size), NSRect(x: 0, y: 0, width: 400, height: 300))
        XCTAssertEqual(state.frame(of: 1, in: size), NSRect(x: 403, y: 0, width: 397, height: 300))
        XCTAssertEqual(state.frame(of: 2, in: size), NSRect(x: 0, y: 303, width: 400, height: 297))
        XCTAssertEqual(state.frame(of: 3, in: size), NSRect(x: 403, y: 303, width: 397, height: 297))
        XCTAssertEqual(state.hitTest(NSPoint(x: 100, y: 301)), 1)
        XCTAssertEqual(state.hitTest(NSPoint(x: 401, y: 100)), 2)
        XCTAssertEqual(state.hitTest(NSPoint(x: 401, y: 301)), 3)
        XCTAssertEqual(state.hitTest(NSPoint(x: 100, y: 298)), 0)
        XCTAssertEqual(state.hitTest(NSPoint(x: 100, y: 299)), 1)
        XCTAssertEqual(state.hitTest(NSPoint(x: 100, y: 100)), 0)
        _ = state.doSplit(horizontal: 0, vertical: 300, size: size)
        XCTAssertNil(state.frame(of: 1, in: size))
        XCTAssertEqual(state.frame(of: 0, in: size), NSRect(x: 0, y: 0, width: 800, height: 300))
        XCTAssertEqual(state.hitTest(NSPoint(x: 401, y: 100)), 0, "左右に分割していないとき")
    }

    // MARK: - ペインの動き

    /// 上下に分割：下のペインは上のペインの表示の続き。別々にスクロールでき、一つのペインの入力は全部のペインに出る
    func testSplitPanesScrollAndEdit() throws {
        let controller = try makeController()
        let view = controller.textView
        view.scrollRow(toTop: 10)
        XCTAssertEqual(view.topVisibleRow, 10, "分割する前")
        XCTAssertTrue(CommandTable.perform(EditorTextView.splitVCode, from: view))
        XCTAssertEqual(controller.panes.count, 4, "分割するときに 4 つ作る（原版 CreateEditViewBySplit）")
        XCTAssertEqual([controller.splitState.rows, controller.splitState.cols], [2, 1])
        XCTAssertEqual(controller.splitState.vPos, (controller.paneArea.splitterSize.height / 2).rounded(.down))
        let top = controller.panes[0], bottom = controller.panes[2]
        XCTAssertEqual(top.enclosingScrollView?.isHidden, false)
        XCTAssertEqual(bottom.enclosingScrollView?.isHidden, false)
        XCTAssertEqual(controller.panes[1].enclosingScrollView?.isHidden, true)
        XCTAssertEqual(top.topVisibleRow, 10)
        XCTAssertEqual(bottom.topVisibleRow, 10 + top.viewRowCount, "下のペインの先頭は上のペインの表示の下")
        XCTAssertTrue(controller.textView === top, "キャレットが上なので上のペインが作業中")

        // 別々にスクロール（上下の分割は横だけ同期）
        let bottomRow = bottom.topVisibleRow
        top.scrollRow(toTop: 50)
        XCTAssertEqual(top.topVisibleRow, 50)
        XCTAssertEqual(bottom.topVisibleRow, bottomRow, "下のペインは動かない")

        // 入力は全部のペインに出る
        top.setCaret(EditorPosition(line: 0, column: 0))
        top.insertText("ABC", replacementRange: NSRange(location: NSNotFound, length: 0))
        XCTAssertEqual(top.row(0).text as String, "ABCline 1")
        XCTAssertEqual(bottom.row(0).text as String, "ABCline 1", "ほかのペインも新しい文書で描く")
        XCTAssertEqual(bottom.topVisibleRow, bottomRow, "ほかのペインはスクロールしない")

        // クリック・キーでペインが入力対象になると作業中のペインになる
        controller.window?.makeFirstResponder(bottom)
        XCTAssertEqual(controller.activePaneIndex, 2)
        XCTAssertTrue(controller.textView === bottom)
        XCTAssertTrue(controller.statusBar?.textView === bottom || controller.statusBar == nil, "ステータスバーは作業中のペイン")

        // メニューの名前が「解除」に
        let item = NSMenuItem(title: "", action: #selector(EditorTextView.splitWindowCommand(_:)), keyEquivalent: "")
        item.tag = EditorTextView.splitVCode
        XCTAssertTrue(bottom.validateMenuItem(item))
        XCTAssertEqual(item.title, L10n.tr("上下分割の解除", comment: "F_SPLIT_V_OFF"))
        item.tag = EditorTextView.splitHCode
        XCTAssertTrue(bottom.validateMenuItem(item))
        XCTAssertEqual(item.title, L10n.tr("左右に分割", comment: "F_SPLIT_H_ON"))

        // 下が作業中で解除：下のペインの表示が残る
        bottom.scrollRow(toTop: 120)
        XCTAssertTrue(CommandTable.perform(EditorTextView.splitVCode, from: bottom))
        XCTAssertEqual([controller.splitState.rows, controller.splitState.cols], [1, 1])
        XCTAssertTrue(controller.textView === top)
        XCTAssertEqual(top.topVisibleRow, 120, "作業中だった下のペインの表示を写す（原版 CopyViewStatus）")
        XCTAssertEqual(bottom.enclosingScrollView?.isHidden, true)
    }

    /// 左右に分割：縦のスクロールは左右のペインで同期（共通設定 bSplitterWndVScroll）。設定を切ると同期しない
    func testSyncScroll() throws {
        let controller = try makeController()
        XCTAssertTrue(CommandTable.perform(EditorTextView.splitHCode, from: controller.textView))
        XCTAssertEqual([controller.splitState.rows, controller.splitState.cols], [1, 2])
        let left = controller.panes[0], right = controller.panes[1]
        left.scrollRow(toTop: 40)
        XCTAssertEqual(right.topVisibleRow, 40, "左右のペインは上下に一緒に動く")
        right.scrollRow(toTop: 60)
        XCTAssertEqual(left.topVisibleRow, 60)
        _ = EditorCore.setCommonSetting("0", section: "Common", key: "bSplitterWndVScroll")
        left.scrollRow(toTop: 10)
        XCTAssertEqual(right.topVisibleRow, 60, "同期しない設定")

        // 縦横に分割：上下のペインは横に一緒に動く（長い行で）
        XCTAssertTrue(CommandTable.perform(EditorTextView.splitVHCode, from: controller.textView))
        XCTAssertEqual([controller.splitState.rows, controller.splitState.cols], [2, 2])
        XCTAssertEqual(controller.panes.filter { $0.enclosingScrollView?.isHidden == false }.count, 4)
    }

    /// 分割バーのドラッグで位置が変わり、窓口の大きさを変えても残る。端までドラッグすると分割をやめる
    func testDragSplitterAndKeepPosition() throws {
        let controller = try makeController()
        XCTAssertTrue(CommandTable.perform(EditorTextView.splitVCode, from: controller.textView))
        controller.paneArea.simulateDrag(hit: 1, to: NSPoint(x: 100, y: 200))
        XCTAssertEqual(controller.splitState.vPos, 200)
        XCTAssertEqual(controller.panes[0].enclosingScrollView?.frame.height, 200)
        controller.window?.setFrame(NSRect(x: 100, y: 50, width: 900, height: 700), display: false)
        controller.window?.contentView?.layoutSubtreeIfNeeded()
        XCTAssertEqual(controller.splitState.vPos, 200, "窓口の大きさを変えても分割位置は同じ")
        XCTAssertEqual(controller.panes[0].enclosingScrollView?.frame.height, 200)
        XCTAssertEqual(controller.panes[2].enclosingScrollView?.frame.minY, 203)
        controller.paneArea.simulateDrag(hit: 1, to: NSPoint(x: 100, y: 10))
        XCTAssertEqual([controller.splitState.rows, controller.splitState.cols], [1, 1], "上の端までドラッグすると分割をやめる")
    }

    // MARK: - ミニマップ

    /// 設定 > ミニマップの表示：右に幅 150。押した行の先頭へキャレット（Shift で選択）。表示範囲は作業中のペインの表示
    func testMiniMap() throws {
        let controller = try makeController()
        XCTAssertNil(controller.paneArea.miniMap)
        XCTAssertTrue(CommandTable.perform(31104, from: controller.textView))
        XCTAssertTrue(MiniMapSettings.isOn)
        let miniMap = try XCTUnwrap(controller.paneArea.miniMap, "ミニマップ")
        let item = NSMenuItem(title: "", action: #selector(EditorTextView.toggleWindowBar(_:)), keyEquivalent: "")
        item.tag = 31104
        XCTAssertTrue(controller.textView.validateMenuItem(item))
        XCTAssertEqual(item.state, .on, "表示中は打勾")
        controller.paneArea.layoutSubtreeIfNeeded()
        let area = controller.paneArea.bounds
        XCTAssertEqual(miniMap.frame, NSRect(x: area.width - 150, y: 0, width: 150, height: area.height))
        XCTAssertEqual(controller.paneArea.splitterSize.width, area.width - 150, "ペインはミニマップの左")
        XCTAssertEqual(controller.panes[0].enclosingScrollView?.frame.width, area.width - 150)
        XCTAssertFalse(miniMap.hasHorizontalScroller)
        let map = miniMap.mapView
        XCTAssertEqual(map.miniLineHeight, 3, "2 ドットの字（原版の既定 -2）の行")
        XCTAssertEqual(map.frame.height, max(miniMap.contentSize.height, ceil(map.renderer.topMargin * 2 * map.scale + 201 * 3)), accuracy: 0.5)

        // 表示範囲
        let view = controller.textView
        view.scrollRow(toTop: 30)
        XCTAssertEqual(map.renderer.miniMapPageRows?(), 30..<(30 + view.viewRowCount))

        // 押すとその行へ
        func point(row: Int) -> NSPoint { NSPoint(x: 40, y: (map.renderer.topMargin + (CGFloat(row) + 0.5) * map.mainLineHeight) * map.scale) }
        XCTAssertEqual(map.row(at: point(row: 100)), 100)
        map.jump(to: point(row: 100), shift: false)
        XCTAssertEqual([view.caret.line, view.caret.column], [100, 0])
        XCTAssertNil(view.selectionAnchor)
        XCTAssertEqual(view.visibleRect.minY.truncatingRemainder(dividingBy: view.lineHeight), 0, accuracy: 0.5,
                       "行単位で止まる（先頭の行が半分切れない）")
        XCTAssertLessThan(view.caretRowAndIndex.row, view.topVisibleRow + view.viewRowCount + 1, "キャレットは見えている")
        map.jump(to: point(row: 110), shift: true)
        XCTAssertEqual([view.caret.line, view.caret.column], [110, 0])
        XCTAssertEqual(view.selectionAnchor.map { [$0.line, $0.column] }, [100, 0], "Shift で選択")
        map.jump(to: point(row: 5), shift: false)
        XCTAssertNil(view.selectionAnchor, "Shift なしは選択を解除")

        // Tip の文字
        XCTAssertEqual(map.tipText(row: 0), "line 1\nline 2\nline 3\nline 4")
        XCTAssertEqual(map.tipText(row: 198), "line 199\nline 200")

        // 隠す
        XCTAssertTrue(CommandTable.perform(31104, from: controller.textView))
        XCTAssertNil(controller.paneArea.miniMap)
        XCTAssertEqual(controller.paneArea.splitterSize.width, controller.paneArea.bounds.width)
    }

    /// ミニマップの Tip は 80 桁まで、続くタブ・空白は 1 つ（原版 MiniMapCursorLineTip）。端でのスクロール
    func testMiniMapRules() {
        XCTAssertEqual(MiniMapSettings.tipText(lines: ["a\t\t  b", "c"]), "a b\nc")
        let wide = String(repeating: "あ", count: 50)
        XCTAssertEqual(MiniMapSettings.tipText(lines: [wide]), String(repeating: "あ", count: 40), "全角は 2 桁")
        XCTAssertEqual(MiniMapSettings.tipText(lines: [String(repeating: "x", count: 90)]), String(repeating: "x", count: 80))
        XCTAssertEqual(MiniMapSettings.lineHeight(fontSize: 2), 3)
        // 下の 15 行に入ると下へ、上の 15 行に入ると上へ（先頭より上へは行かない）
        XCTAssertEqual(MiniMapSettings.dragScrollRows(row: 160, top: 0, viewRows: 100, lineCount: 300), -75)
        XCTAssertEqual(MiniMapSettings.dragScrollRows(row: 50, top: 0, viewRows: 100, lineCount: 300), 0)
        XCTAssertEqual(MiniMapSettings.dragScrollRows(row: 55, top: 50, viewRows: 100, lineCount: 300), 10)
        XCTAssertEqual(MiniMapSettings.dragScrollRows(row: 5, top: 50, viewRows: 100, lineCount: 300), 50)
        XCTAssertEqual(MiniMapSettings.dragScrollRows(row: 99, top: 0, viewRows: 100, lineCount: 50), 0, "全部見えている")
        XCTAssertEqual(MiniMapSettings.dragScrollRows(row: 9, top: 0, viewRows: 10, lineCount: 50), -4, "表示行数の半分まで")
    }

    // MARK: - 窓口の並べ方

    /// 重ねて表示：作業領域の 4/5、タイトルバーの高さずつずらし、右下からはみ出たら左上へ（2 周目は右にずらす）
    func testCascadeFrames() {
        let frames = WindowArrange.cascadeFrames(count: 8, desktop: NSSize(width: 1000, height: 800), wDelta: 28, hDelta: 28)
        XCTAssertEqual(frames[0], NSRect(x: 0, y: 0, width: 800, height: 640))
        XCTAssertEqual(frames[1], NSRect(x: 28, y: 28, width: 800, height: 640))
        XCTAssertEqual(frames[5], NSRect(x: 140, y: 140, width: 800, height: 640))
        XCTAssertEqual(frames[6], NSRect(x: 28, y: 0, width: 800, height: 640), "はみ出たら左上へ（1 周分右）")
        XCTAssertEqual(frames[7], NSRect(x: 56, y: 28, width: 800, height: 640))
        XCTAssertEqual(WindowArrange.cascadeOrder(["a", "b", "c"]) { $0 == "a" }, ["b", "c", "a"], "今の窓口は最後（いちばん手前）")
        // 左上原点 → 画面の座標
        let visible = NSRect(x: 0, y: 25, width: 1000, height: 800)
        XCTAssertEqual(WindowArrange.screenFrame(frames[1], in: visible), NSRect(x: 28, y: 25 + 800 - 28 - 640, width: 800, height: 640))
    }

    /// 上下・左右に並べて表示：等分。今の窓口が先頭（先頭だったものは今の窓口の場所へ）
    func testTileFrames() {
        let desktop = NSSize(width: 1000, height: 800)
        XCTAssertEqual(WindowArrange.tileVerticalFrames(count: 3, desktop: desktop),
                       [NSRect(x: 0, y: 0, width: 1000, height: 266), NSRect(x: 0, y: 266, width: 1000, height: 266),
                        NSRect(x: 0, y: 532, width: 1000, height: 266)])
        XCTAssertEqual(WindowArrange.tileHorizontalFrames(count: 2, desktop: desktop),
                       [NSRect(x: 0, y: 0, width: 500, height: 800), NSRect(x: 500, y: 0, width: 500, height: 800)])
        XCTAssertEqual(WindowArrange.tileOrder(["a", "b", "c", "d"]) { $0 == "c" }, ["c", "b", "a", "d"])
        XCTAssertEqual(WindowArrange.tileOrder(["a", "b"]) { $0 == "a" }, ["a", "b"])
        let visible = NSRect(x: 0, y: 0, width: 1000, height: 800)
        let frame = NSRect(x: 100, y: 200, width: 300, height: 400)
        XCTAssertEqual(WindowArrange.maximizeVertically(frame, visible: visible), NSRect(x: 100, y: 0, width: 300, height: 800))
        XCTAssertEqual(WindowArrange.maximizeHorizontally(frame, visible: visible), NSRect(x: 0, y: 200, width: 1000, height: 400))
    }

    /// 常に手前に表示（WindowTopMost：0 切り替え・1 する・2 解除）、マクロは引数がないと何もしない。メニューの名前が変わる。
    /// 最大化・元に戻す
    /// 窓口を広げると編集区（ペインの中身）も見えている幅まで広がる（キャレット行の下線が途中で切れない）
    func testPaneWidensWithWindow() throws {
        let controller = try makeController(lines: 20)
        let view = controller.textView
        let narrow = try XCTUnwrap(view.enclosingScrollView?.contentSize.width)
        XCTAssertEqual(view.frame.width, narrow, accuracy: 1)
        controller.window?.setFrame(NSRect(x: 100, y: 100, width: 1400, height: 600), display: false)
        controller.window?.contentView?.layoutSubtreeIfNeeded()
        let wide = try XCTUnwrap(view.enclosingScrollView?.contentSize.width)
        XCTAssertGreaterThan(wide, narrow + 500)
        XCTAssertEqual(view.frame.width, wide, accuracy: 1, "広げた幅まで")
    }

    func testTopMostAndMaximize() throws {
        let controller = try makeController(lines: 3)
        let window = try XCTUnwrap(controller.window)
        let view = controller.textView
        XCTAssertFalse(controller.isTopMost)
        XCTAssertTrue(CommandTable.perform(EditorTextView.topMostCode, from: view))
        XCTAssertEqual(window.level, .floating)
        let item = NSMenuItem(title: "", action: #selector(EditorTextView.toggleTopMost(_:)), keyEquivalent: "")
        item.tag = EditorTextView.topMostCode
        XCTAssertTrue(view.validateMenuItem(item))
        XCTAssertEqual(item.title, L10n.tr("常に手前を解除", comment: "F_TOPMOST_REL"))
        XCTAssertEqual(item.state, .on)
        XCTAssertTrue(CommandTable.perform(EditorTextView.topMostCode, from: view))
        XCTAssertEqual(window.level, .normal)
        XCTAssertTrue(view.validateMenuItem(item))
        XCTAssertEqual(item.title, L10n.tr("常に手前に表示", comment: "F_TOPMOST_SET"))
        XCTAssertTrue(MacroHost.handleCommand(EditorTextView.topMostCode, ["1"], view: view))
        XCTAssertEqual(window.level, .floating)
        XCTAssertTrue(MacroHost.handleCommand(EditorTextView.topMostCode, ["1"], view: view))
        XCTAssertEqual(window.level, .floating, "1 はいつも手前")
        XCTAssertTrue(MacroHost.handleCommand(EditorTextView.topMostCode, [], view: view))
        XCTAssertEqual(window.level, .floating, "引数がないときは何もしない（原版 CMacro）")
        XCTAssertTrue(MacroHost.handleCommand(EditorTextView.topMostCode, ["5"], view: view))
        XCTAssertEqual(window.level, .floating, "0・1・2 以外は何もしない")
        XCTAssertTrue(MacroHost.handleCommand(EditorTextView.topMostCode, ["2"], view: view))
        XCTAssertEqual(window.level, .normal)

        let before = window.frame
        XCTAssertTrue(CommandTable.perform(EditorTextView.winMaximizeCode, from: view))
        XCTAssertEqual(window.frame, WindowArrange.workArea(for: window), "作業領域いっぱい")
        XCTAssertTrue(controller.isMaximized)
        XCTAssertTrue(CommandTable.perform(EditorTextView.winRestoreCode, from: view))
        XCTAssertEqual(window.frame, before, "元の大きさ")
        XCTAssertFalse(controller.isMaximized)
        XCTAssertTrue(CommandTable.perform(EditorTextView.maximizeVCode, from: view))
        let area = WindowArrange.workArea(for: window)
        XCTAssertEqual(window.frame, NSRect(x: before.minX, y: area.minY, width: before.width, height: area.height))
    }
}
