// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge
import ObjectiveC
import XCTest

/// 第 9 次全面测试：窓口・タブ・フルスクリーン・手前に表示
/// （本当のフルスクリーンの切り替えは UITests/FullRetest9UITests.swift）
final class FullRetest9WindowTests: FullRetest9TestCase {
    // MARK: - B30：各種コードの小さい窓口（macOS 15 では横に長く広がった）

    func testCodeBoxIsNarrow() throws {
        let alert = EditorTextView.makeCodeBox("文字:\t\tl (U+006C)\n\nSJIS:\t\t6C\nJIS:\t\t6C\nEUC:\t\t6C\nLatin1:\t\t6C\nUTF-16:\t\t006C\nUTF-8:\t\t6C\nUTF-7:\t\t6C\nCESU-8:\t\t6C")
        let label = try XCTUnwrap(alert.accessoryView as? NSTextField)
        XCTAssertLessThan(label.frame.width, 400)
        XCTAssertLessThan(alert.window.frame.width, 600)
        let style = try XCTUnwrap(label.attributedStringValue.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle)
        XCTAssertTrue(style.alignment == .left || style.alignment == .natural, "中央寄せだと値がそろわない")
    }

    // MARK: - B33・D53：タブを替える・閉じるときに窓口の動き（拡大・フェード）を付けない

    func testNoWindowAnimationWhileGrouping() throws {
        let window = try XCTUnwrap(controller(open("a.txt", "a\n").0).window)
        set(["bDispTabWnd": "0"])
        XCTAssertEqual(window.animationBehavior, .default, "タブなしのときは今までどおり")
        useTabs(grouping: false)
        XCTAssertEqual(window.animationBehavior, .default, "タブバーだけのときも")
        useTabs()
        XCTAssertEqual(window.animationBehavior, .none)
    }

    // MARK: - B34：何個かのファイルを一度に開いても、見える窓口は一つ

    func testOpeningSeveralFilesShowsOneWindow() throws {
        useTabs()
        for round in 0 ..< 3 {
            var controllers: [EditorWindowController] = []
            for i in 0 ..< 4 { controllers.append(try controller(open("many\(round)-\(i).txt", "\(i)\n").0)) }	// 手前（キー）にはならないまま、次々に出る
            XCTAssertTrue(waitUntil(2) { self.visible(controllers).count == 1 }, "\(visible(controllers))")
            for c in controllers { if let d = c.document as? SakuraDocument { close(d) } }
        }
        // まとめないときは全部見える
        useTabs(grouping: false)
        var controllers: [EditorWindowController] = []
        for i in 0 ..< 3 { controllers.append(try controller(open("apart\(i).txt", "\(i)\n").0)) }
        XCTAssertEqual(visible(controllers).count, 3)
    }

    // MARK: - B37：フルスクリーンだったタブが隠れている間は、絵を手放すための出し入れをしない

    func testHiddenTabImagesLeaveFullScreenGroupsAlone() throws {
        let savedDelay = HiddenTabImages.delay
        HiddenTabImages.delay = 1000
        defer { HiddenTabImages.delay = savedDelay }
        useTabs()
        let tabs = try openTabs((0 ..< 7).map { "t\($0)" })
        HiddenTabImages.tabWasHidden()
        var before = HiddenTabImages.examinedCount
        _ = HiddenTabImages.targets()
        XCTAssertGreaterThan(HiddenTabImages.examinedCount, before, "ふだんは隠れているタブを調べる")
        WindowStub.fullScreen = [try XCTUnwrap(tabs[0].window)]
        defer { WindowStub.reset() }
        HiddenTabImages.tabWasHidden()
        before = HiddenTabImages.examinedCount
        XCTAssertTrue(HiddenTabImages.targets().isEmpty)
        XCTAssertEqual(HiddenTabImages.examinedCount, before)
    }

    // MARK: - B38：「常に手前に表示」の窓口から開いたダイアログ・ヘルプは、その上に出る

    func testDialogsAreAboveTopMostWindow() throws {
        let editor = try controller(open("top.txt", "a\n").0), window = try XCTUnwrap(editor.window)
        func dialog(_ level: NSWindow.Level = .normal) -> NSWindow {
            let w = NSWindow(contentRect: NSRect(x: 200, y: 200, width: 300, height: 200), styleMask: [.titled, .closable], backing: .buffered, defer: false)
            w.isReleasedWhenClosed = false
            w.level = level
            w.orderFront(nil)
            NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: w)
            return w
        }
        let early = dialog()
        editor.setTopMost(1)
        XCTAssertEqual(window.level, .floating)
        XCTAssertGreaterThan(early.level.rawValue, window.level.rawValue, "もう開いていたダイアログ")
        let late = dialog(), high = dialog(.modalPanel)
        XCTAssertGreaterThan(late.level.rawValue, window.level.rawValue, "後から開いたダイアログ")
        XCTAssertEqual(high.level, .modalPanel, "もっと上の窓口はそのまま")
        // 編集の窓口を押しても、下がらない
        NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: window)
        XCTAssertGreaterThan(late.level.rawValue, window.level.rawValue)
        // ほかの、ふつうの編集の窓口は上げない
        let other = try controller(open("other.txt", "b\n").0)
        NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: other.window)
        XCTAssertEqual(other.window?.level, .normal)
        editor.setTopMost(2)
        XCTAssertEqual(window.level, .normal)
        XCTAssertEqual([early.level, late.level, high.level], [.normal, .normal, .modalPanel], "やめたら元の段に戻る")
        // 「常に手前」の窓口を閉じたときも戻る
        editor.setTopMost(1)
        XCTAssertGreaterThan(early.level.rawValue, NSWindow.Level.floating.rawValue)
        if let document = editor.document as? SakuraDocument { close(document) }
        NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: early)
        XCTAssertEqual(early.level, .normal)
        for w in [early, late, high] { w.close() }
    }

    // MARK: - B40・D70：タブを押して少し動いた・外へドラッグしたときのマウスの形

    func testPressingTabsAndDragCursors() throws {
        useTabs()
        let savedWindowAt = TabGroup.windowAt
        defer { TabGroup.windowAt = savedWindowAt }
        let tabs = try openTabs(["a", "b", "c"])
        TabGroup.separate(tabs[2])
        bringToFront(tabs[1])
        let front = tabs[1], window = try XCTUnwrap(front.window), away = try XCTUnwrap(tabs[2].window)
        window.setFrame(NSRect(x: 100, y: 300, width: 600, height: 300), display: false)
        away.setFrame(NSRect(x: 800, y: 300, width: 500, height: 300), display: false)
        window.layoutIfNeeded()
        spin(0.05)
        let bar = try XCTUnwrap(front.tabBarView)
        XCTAssertEqual(bar.tabRects.count, 2)
        TabGroup.windowAt = { point in [window, away].first { $0.frame.contains(point) } }	// 画面に出ているほかの App に左右されない
        func event(_ type: NSEvent.EventType, _ point: NSPoint) -> NSEvent {
            NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
                               eventNumber: 0, clickCount: 1, pressure: 1)!
        }
        let other = try XCTUnwrap(bar.tabs.firstIndex { $0.id == ObjectIdentifier(tabs[0]) }), rect = bar.tabRects[other]
        let start = bar.convert(NSPoint(x: rect.midX, y: rect.midY), to: nil)
        // 押したタブの上なら、少し動いても（4 点以上）放したときに切り替わる
        let saved = bar.onSelect
        var picked: [ObjectIdentifier] = []
        bar.onSelect = { picked.append($0) }
        for (dx, dy) in [(0, 0), (3, 0), (6, 0), (-9, 0), (0, -5), (0, 5)] as [(CGFloat, CGFloat)] {
            picked = []
            let end = NSPoint(x: start.x + dx, y: start.y + dy)
            bar.mouseDown(with: event(.leftMouseDown, start))
            for step in 1 ... 3 { bar.mouseDragged(with: event(.leftMouseDragged, NSPoint(x: start.x + dx * CGFloat(step) / 3, y: start.y + dy * CGFloat(step) / 3))) }
            bar.mouseUp(with: event(.leftMouseUp, end))
            XCTAssertEqual(picked, [ObjectIdentifier(tabs[0])], "(\(dx), \(dy)) 動いて放す")
        }
        bar.onSelect = saved
        // ドラッグしている間のマウスの形（原版：外は分離、ほかの窓口の上は結合、自分の窓口の中は禁止）
        func cursor(at point: NSPoint) -> NSCursor {
            NSCursor.iBeam.set()
            bar.mouseDown(with: event(.leftMouseDown, start))
            bar.mouseDragged(with: event(.leftMouseDragged, NSPoint(x: start.x + 6, y: start.y)))
            bar.mouseDragged(with: event(.leftMouseDragged, point))
            defer { bar.mouseUp(with: event(.leftMouseUp, start)) }	// 元の所で放す：何も起きない
            return NSCursor.current
        }
        let selfRect = bar.tabRects[1 - other]
        XCTAssertEqual(cursor(at: bar.convert(NSPoint(x: selfRect.midX, y: selfRect.midY), to: nil)), .arrow, "ほかのタブの上")
        XCTAssertEqual(cursor(at: NSPoint(x: 300, y: 80)), .operationNotAllowed, "自分の窓口の本文の上")
        let outside = cursor(at: NSPoint(x: 300, y: -120)), over = cursor(at: window.convertPoint(fromScreen: NSPoint(x: away.frame.midX, y: away.frame.midY)))
        XCTAssertEqual(outside, EditorTextView.originalCursor("cursor_tab_separate"), "窓口の外")
        XCTAssertEqual(over, EditorTextView.originalCursor("cursor_tab_join"), "ほかの編集の窓口の上")
        XCTAssertNotNil(EditorTextView.originalCursor("cursor_tab_separate"))
        XCTAssertNotNil(EditorTextView.originalCursor("cursor_tab_join"))
    }

    // MARK: - C40：しまった（最小化した）グループの手前のタブを一覧から閉じる

    func testClosingAMinimizedTabShowsTheNextOne() throws {
        useTabs()
        for minimized in [false, true] {
            let tabs = try openTabs(["a", "b", "c", "d"].map { $0 + (minimized ? "2" : "1") })
            TabGroup.separate(tabs[3])
            bringToFront(tabs[3])
            bringToFront(tabs[0])
            if minimized {
                let window = try XCTUnwrap(tabs[0].window)
                WindowStub.miniaturized = [window]
                window.orderOut(nil)
            }
            XCTAssertFalse([tabs[1], tabs[2]].contains { $0.window?.isVisible == true })
            TabGroup.requestClose([ObjectIdentifier(tabs[0])], checkConfirm: false) { _ in }
            XCTAssertTrue(waitUntil(2) { [tabs[1], tabs[2]].contains { $0.window?.isVisible == true } }, "同じグループの次のタブが見える（\(minimized ? "しまっていた" : "見えていた")）")
            WindowStub.reset()
            documents.removeAll { $0 === tabs[0].document }
            for c in tabs[1...] { if let d = c.document as? SakuraDocument { close(d) } }
        }
    }

    // MARK: - C42：しまった窓口が最後に閉じても、App が終わる

    func testClosingTheLastMiniaturizedWindowTerminates() throws {
        let saved = (LastWindowCheck.terminate, LastWindowCheck.hasWindows, LastWindowCheck.hasDocuments, LastWindowCheck.isBusy)
        defer { (LastWindowCheck.terminate, LastWindowCheck.hasWindows, LastWindowCheck.hasDocuments, LastWindowCheck.isBusy) = saved }
        spin(0.05)
        try XCTSkipIf(LastWindowCheck.openingCount != 0, "ほかのテストの「開く」がまだ終わっていない")
        for grouping in [false, true] {
            if grouping { useTabs() }
            let (document, _) = try open("min\(grouping).txt", "a\n"), window = try XCTUnwrap(document.editorWindowController?.window)
            // 前のテストの「聞かれた」が残っていれば、先に済ませる
            var ended = 0
            (LastWindowCheck.terminate, LastWindowCheck.hasWindows, LastWindowCheck.hasDocuments, LastWindowCheck.isBusy) = ({ ended += 1 }, { false }, { false }, { false })
            LastWindowCheck.documentRemoved()
            spin(0.05)
            ended = 0
            WindowStub.miniaturized = [window]
            defer { WindowStub.reset() }
            window.orderOut(nil)
            close(document)
            LastWindowCheck.documentRemoved()	// SakuraDocumentController.removeDocument
            spin(0.05)
            XCTAssertEqual(ended, 1, "AppKit は聞きに来ないので、自分で終わる（グループ化 \(grouping)）")
        }
    }

    // MARK: - C46：フルスクリーンの大きさ・位置を「前回の大きさ」として覚えない

    func testFullScreenSizeIsNotRemembered() throws {
        let enabled = WindowSizeMemory.isEnabled
        defer { WindowSizeMemory.isEnabled = enabled }
        set(["bSaveWindowSize": "1", "nWinSizeType": "0", "nWinSizeCX": "777", "nWinSizeCY": "555", "nSaveWindowPos": "1", "nWinPosX": "33", "nWinPosY": "44"])
        let editor = try controller(open("size.txt", "a\n").0), window = try XCTUnwrap(editor.window)
        WindowSizeMemory.isEnabled = true
        func values() -> [String] { ["nWinSizeCX", "nWinSizeCY", "nWinPosX", "nWinPosY"].map { Ini.common.string($0) ?? "" } }
        Ini.common.set(["nWinSizeCX": "777", "nWinSizeCY": "555", "nWinPosX": "33", "nWinPosY": "44"])
        WindowStub.fullScreen = [window]
        defer { WindowStub.reset() }
        window.setFrame(NSRect(x: 0, y: 0, width: 1200, height: 800), display: false)
        editor.rememberWindowSize()
        NotificationCenter.default.post(name: NSWindow.didMoveNotification, object: window)
        NotificationCenter.default.post(name: NSWindow.didEndLiveResizeNotification, object: window)
        spin(0.05)
        XCTAssertEqual(values(), ["777", "555", "33", "44"])
        // ふつうの窓口は覚える
        WindowStub.reset()
        window.setFrame(NSRect(x: 50, y: 100, width: 640, height: 480), display: false)
        editor.rememberWindowSize()
        XCTAssertEqual(Array(values().prefix(2)), ["640", "480"])
    }

    // MARK: - C51・B39：フルスクリーンの中でタブを替える・閉じる（状態だけ。本当の切り替えは UI テスト）

    func testSwitchingTabsOverAFullScreenTab() throws {
        useTabs()
        let tabs = try openTabs(["f1", "f2", "f3"]), windows = try tabs.map { try XCTUnwrap($0.window) }
        windows[2].setFrame(normal, display: false)
        TabGroup.windowMoved(tabs[2])
        bringToFront(tabs[0])
        XCTAssertEqual(windows[0].frame, normal)
        // f1 がフルスクリーンになった
        WindowStub.fullScreen = [windows[0]]
        defer { WindowStub.reset() }
        windows[0].setFrame(big, display: false)
        TabGroup.windowMoved(tabs[0])
        for i in [1, 2, 1] {
            bringToFront(tabs[i])
            XCTAssertTrue(windows[0].isVisible, "フルスクリーンのタブは隠さない（隠すと黒い画面が残る）")
            XCTAssertEqual(windows[0].frame, big, "フルスクリーンの窓口の大きさは変えない（上に黒い帯が出る）")
            XCTAssertTrue(windows[i].isVisible)
            XCTAssertEqual(windows[i].frame, big, "上にぴったり重ねる")
            XCTAssertFalse(windows[3 - i].isVisible)
        }
        bringToFront(tabs[0])
        XCTAssertEqual(visible(tabs), ["f1.txt"].map { name in windows[0].title.contains("f1") ? windows[0].title : name })
        // フルスクリーンをやめたら、ほかのタブも元の大きさ
        WindowStub.reset()
        windows[0].setFrame(normal, display: false)
        TabGroup.windowMoved(tabs[0])
        for i in [1, 2, 0] {
            bringToFront(tabs[i])
            XCTAssertEqual(windows[i].frame, normal, "\(i)：ほかのタブが画面いっぱいにならない")
            XCTAssertEqual(visible(tabs).count, 1)
        }
    }

    private let normal = NSRect(x: 120, y: 160, width: 700, height: 500)
    /// 「画面いっぱい」。フルスクリーンの窓口が画面より大きいと、macOS が画面の大きさに直す（GitHub の画面は 1024×768）
    private let big: NSRect = {
        let screen = NSScreen.main?.frame.size ?? NSSize(width: 1024, height: 768)
        return NSRect(x: 0, y: 0, width: min(1300, screen.width), height: min(780, screen.height))
    }()

    /// names[0] がフルスクリーンで、最後のタブが上に重なって見えている（ほかも一度ずつ重ねた）
    private func openOverFullScreen(_ names: [String]) throws -> [EditorWindowController] {
        useTabs()
        let tabs = try openTabs(names), full = try XCTUnwrap(tabs[0].window)
        bringToFront(tabs[0])
        full.setFrame(normal, display: false)
        TabGroup.windowMoved(tabs[0])
        NotificationCenter.default.post(name: NSWindow.willEnterFullScreenNotification, object: full)
        WindowStub.fullScreen = [full]
        restore { WindowStub.reset() }
        full.setFrame(big, display: false)
        for tab in tabs[1...] {
            bringToFront(tab)
            XCTAssertEqual(tab.window?.frame, big)
        }
        return tabs
    }
    private func covers(_ tab: EditorWindowController) -> Bool { (tab.window as? EditorWindow)?.coversFullScreen == true }

    /// 重ねたタブを見ている間にツールバーなどの表示を切り替えても、画面いっぱいのまま
    func testTogglingBarsOverAFullScreenTab() throws {
        let tabs = try openOverFullScreen(["bar1", "bar2", "bar3"])
        KeyWindowStub.start(try XCTUnwrap(tabs[2].window))
        defer { KeyWindowStub.stop() }
        for key in [WindowBarSettings.toolbarKey, WindowBarSettings.statusBarKey, FunctionKeyBarView.settingKey] {
            let old = Ini.common.string(key) ?? ""
            for _ in 0 ..< 2 {
                WindowBarSettings.toggle(key)
                spin(0.02)
                XCTAssertEqual(tabs[2].window?.frame, big, key)
                XCTAssertTrue(covers(tabs[2]), key)
                XCTAssertEqual(tabs[0].window?.frame, big)
            }
            Ini.common.set(key, old)
        }
        XCTAssertEqual(TabGroup.group(of: tabs[2]).flatMap { TabGroup.frames[$0] }, normal, "グループの大きさは元のまま")
    }

    /// 見ていないタブ（下のフルスクリーンのタブ・しまってあるタブ）を閉じても、見ているタブのまま
    func testClosingATabThatIsNotShownKeepsTheShownOne() throws {
        for minimized in [false, true] {
            let names = ["one", "two", "three"].map { $0 + (minimized ? "m" : "f") }
            var tabs: [EditorWindowController]
            if minimized {
                useTabs()
                tabs = try openTabs(names)
                bringToFront(tabs[0])
                let window = try XCTUnwrap(tabs[0].window)
                WindowStub.miniaturized = [window]
                window.orderOut(nil)
                bringToFront(tabs[2])
            } else {
                tabs = try openOverFullScreen(names)
            }
            // 見た順：3 番目、1 番目、2 番目（1 番目を閉じると、前は 2 番目に替わった）
            TabGroup.model.activate(ObjectIdentifier(tabs[1]))
            TabGroup.model.activate(ObjectIdentifier(tabs[0]))
            TabGroup.model.activate(ObjectIdentifier(tabs[2]))
            KeyWindowStub.start(try XCTUnwrap(tabs[2].window))
            defer { KeyWindowStub.stop() }
            let closed = try XCTUnwrap(tabs[0].document as? SakuraDocument)
            TabGroup.close(ObjectIdentifier(tabs[0]))
            XCTAssertTrue(waitUntil(2) { closed.windowControllers.isEmpty })
            WindowStub.reset()
            spin(0.2)
            XCTAssertEqual(visible(tabs), [tabs[2].window?.title ?? ""], minimized ? "しまってあるタブ" : "下のフルスクリーンのタブ")
            documents.removeAll { $0 === closed }
            for c in tabs[1...] { if let d = c.document as? SakuraDocument { close(d) } }
        }
    }

    /// フルスクリーンが終わったら、重ねたことのあるタブも元の大きさ（まとめるのをやめても、画面いっぱいの窓口が残らない）
    func testTabsComeBackToTheirSizeAfterFullScreen() throws {
        for (name, end) in [("フルスクリーンをやめた", 0), ("フルスクリーンのタブを閉じた", 1), ("フルスクリーンのままグループ化をやめた", 2)] {
            let tabs = try openOverFullScreen((1 ... 4).map { "back\(end)\($0)" }), full = try XCTUnwrap(tabs[0].window)
            XCTAssertTrue(covers(tabs[1]) && covers(tabs[2]))
            switch end {
            case 0:
                bringToFront(tabs[0])
                WindowStub.reset()
                full.setFrame(normal, display: false)
                NotificationCenter.default.post(name: NSWindow.didExitFullScreenNotification, object: full)
            case 1:
                bringToFront(tabs[0])
                let document = try XCTUnwrap(tabs[0].document as? SakuraDocument)
                close(document)
                WindowStub.reset()
            default: break
            }
            spin(0.1)
            if end < 2 { XCTAssertFalse(tabs[1...].contains(where: covers), name) }
            Ini.common.set("bDispTabWndMultiWin", true)
            NotificationCenter.default.post(name: WindowBarSettings.didChangeNotification, object: nil)
            spin(0.05)
            for tab in tabs[1...] {
                XCTAssertFalse(covers(tab), name)
                XCTAssertEqual(tab.window?.frame, normal, name)
                XCTAssertTrue(tab.window?.isVisible == true, name)
                XCTAssertFalse(tab.window?.fillsScreen == true, "\(name)：最大化・並べて表示などが使える")
            }
            WindowStub.reset()
            for c in tabs { if let d = c.document as? SakuraDocument, documents.contains(d) { close(d) } }
        }
    }

    /// 重ねたタブを新しいグループにする・下のフルスクリーンのタブを外に落とす・左右に並べて比べる
    func testMovingTabsOverAFullScreenTab() throws {
        let tabs = try openOverFullScreen(["move1", "move2", "move3"])
        // 比べる：フルスクリーンのときと同じで、並べない
        let savedModal = CompareDialogController.runModal, tile = Ini.common.string("bCompareAndTileHorz") ?? "0"
        defer { CompareDialogController.runModal = savedModal; Ini.common.set("bCompareAndTileHorz", tile) }
        CompareDialogController.runModal = { dialog in
            dialog.page.list("IDC_LIST_FILES")?.select(0)
            dialog.page.setChecked("IDC_CHECK_TILE_H", true)
            dialog.press("IDOK")
            return dialog.isAccepted
        }
        tabs[2].textView.compareFiles(nil)
        XCTAssertEqual(tabs.map { TabGroup.group(of: $0) }, Array(repeating: TabGroup.group(of: tabs[0]), count: 3), "グループから出さない")
        XCTAssertEqual(tabs[2].window?.frame, big)
        // 下のフルスクリーンのタブを外に落としても、その大きさは変えない
        TabGroup.separate(tabs[0], drag: (tabs[2], NSPoint(x: 100, y: 700), NSPoint(x: 400, y: 300)))
        XCTAssertEqual(tabs[0].window?.frame, big)
        XCTAssertNotEqual(TabGroup.group(of: tabs[0]), TabGroup.group(of: tabs[2]))
    }

    func testSeparatingATabOverAFullScreenTab() throws {
        let tabs = try openOverFullScreen(["apart1", "apart2", "apart3"])
        TabGroup.model.activate(ObjectIdentifier(tabs[1]))
        TabGroup.model.activate(ObjectIdentifier(tabs[2]))
        TabGroup.separate(tabs[2])
        XCTAssertEqual(tabs[2].window?.frame.size, normal.size, "新しいグループは、もとの大きさ")
        XCTAssertFalse(covers(tabs[2]))
        XCTAssertEqual(tabs[1].window?.frame, big, "残りのタブは画面いっぱいのまま")
        XCTAssertTrue(covers(tabs[1]))
        // フルスクリーンのタブのほうを新しいグループにすると、残りはふつうの窓口
        TabGroup.separate(tabs[0])
        XCTAssertFalse(covers(tabs[1]))
        XCTAssertEqual(tabs[1].window?.frame, normal)
    }

    // 2 回目の代码审查：フルスクリーンの大きさを、タブの「もとの大きさ」にしない

    private func closeTab(_ tab: EditorWindowController) throws {
        let document = try XCTUnwrap(tab.document as? SakuraDocument)
        TabGroup.close(ObjectIdentifier(tab))
        XCTAssertTrue(waitUntil(2) { document.windowControllers.isEmpty })
        documents.removeAll { $0 === document }
    }
    private func checkNormal(_ tabs: [EditorWindowController], _ name: String, line: UInt = #line) {
        for tab in tabs {
            XCTAssertFalse(covers(tab), "\(name)：\(tab.window?.title ?? "")", line: line)
            XCTAssertEqual(tab.window?.frame, normal, "\(name)：\(tab.window?.title ?? "")", line: line)
        }
    }
    private func setTabs(_ key: String, _ value: String) {
        Ini.common.set(key, value)
        Self.tabSettingsChanged()
        spin(0.02)
    }

    /// タブバーの表示・グループ化を切り替えると、グループの位置を忘れる。そのあとでフルスクリーンが終わっても、残りはもとの大きさ
    func testSizesAfterTogglingTheTabBarOverAFullScreenTab() throws {
        for (name, end) in [("× で閉じた", 0), ("手前にして閉じた", 1), ("フルスクリーンをやめた", 2)] {
            let tabs = try openOverFullScreen((1 ... 4).map { "toggle\(end)\($0)" }), full = try XCTUnwrap(tabs[0].window)
            KeyWindowStub.start(try XCTUnwrap(tabs[3].window))
            defer { KeyWindowStub.stop() }
            for key in ["bDispTabWnd", "bDispTabWndMultiWin"] {
                let old = Ini.common.string(key) ?? ""
                setTabs(key, old == "1" ? "0" : "1")
                checkNormal(Array(tabs[1...]), "\(name)・まとめない \(key)")
                XCTAssertEqual(visible(tabs).count, 4)
                setTabs(key, old)
                XCTAssertEqual(Set(visible(tabs)), Set([tabs[0], tabs[3]].map { $0.window?.title ?? "" }), "\(name)・またまとめる \(key)")
            }
            for tab in [tabs[1], tabs[3]] {
                KeyWindowStub.start(try XCTUnwrap(tab.window))
                bringToFront(tab)
                XCTAssertEqual(tab.window?.frame, big, name)
            }
            if end > 0 {
                KeyWindowStub.start(full)
                bringToFront(tabs[0])
            }
            if end < 2 {
                try closeTab(tabs[0])
                WindowStub.reset()
            } else {
                WindowStub.reset()
                full.setFrame(normal, display: false)
                NotificationCenter.default.post(name: NSWindow.didExitFullScreenNotification, object: full)
            }
            spin(0.1)
            for tab in [tabs[3], tabs[1], tabs[2]] {	// 見えているタブから
                KeyWindowStub.start(try XCTUnwrap(tab.window))
                bringToFront(tab)
            }
            checkNormal(Array(tabs[1...]), name)
            for c in tabs { if let d = c.document as? SakuraDocument, documents.contains(d) { close(d) } }
        }
    }

    /// その起動で初めて設定を変えたとき：グループは一つに戻り、画面いっぱいの窓口も残らない
    func testFirstSettingsChangeResetsTheGroups() throws {
        useTabs()
        TabGroup.lastGrouping = nil	// 起動した直後
        let tabs = try openTabs(["first1", "first2"])
        XCTAssertEqual(TabGroup.lastGrouping, true)
        TabGroup.separate(tabs[1])
        XCTAssertNotEqual(TabGroup.group(of: tabs[0]), TabGroup.group(of: tabs[1]))
        setTabs("bDispTabWndMultiWin", "1")
        XCTAssertEqual(TabGroup.group(of: tabs[0]), TabGroup.group(of: tabs[1]), "グループは一つに")
        let more = try openOverFullScreen(["first3", "first4", "first5"])
        TabGroup.lastGrouping = nil
        setTabs("bDispTabWnd", "0")
        checkNormal(Array(more[1...]), "まとめない")
    }

    /// macOS が復元した窓口だけのとき（showWindow を通らない）も、初めて設定を変えたときからグループは一つに戻る
    func testFirstSettingsChangeWithRestoredWindows() throws {
        useTabs()
        let tabs = try openTabs(["back1", "back2"])
        TabGroup.lastGrouping = nil	// 起動した直後
        bringToFront(tabs[0])
        TabGroup.separate(tabs[1])
        XCTAssertNotEqual(TabGroup.group(of: tabs[0]), TabGroup.group(of: tabs[1]))
        setTabs("bDispTabWndMultiWin", "1")
        XCTAssertEqual(TabGroup.group(of: tabs[0]), TabGroup.group(of: tabs[1]))
    }

    /// macOS がフルスクリーンのまま復元した窓口（もとの大きさがわからない）を閉じる：ほかのタブは自分の大きさ
    func testClosingARestoredFullScreenTab() throws {
        useTabs()
        let tabs = try openTabs(["restored1", "restored2", "restored3"]), full = try XCTUnwrap(tabs[0].window)
        TabGroup.resetGroups()	// 位置をまだ覚えていない
        for tab in tabs { tab.window?.setFrame(normal, display: false) }
        TabGroup.frames = [:]
        WindowStub.fullScreen = [full]
        restore { WindowStub.reset() }
        full.setFrame(big, display: false)
        for tab in [tabs[1], tabs[0]] { bringToFront(tab) }
        XCTAssertTrue(covers(tabs[1]))
        try closeTab(tabs[0])
        spin(0.1)
        for tab in tabs[1...] { bringToFront(tab) }
        checkNormal(Array(tabs[1...]), "閉じた後")
    }

    /// ウィンドウ一覧（手前は対話框）からタブを閉じる
    func testClosingFromTheWindowListOverAFullScreenTab() throws {
        let tabs = try openOverFullScreen((1 ... 5).map { "list\($0)" })
        let dialog = NSPanel(contentRect: NSRect(x: 100, y: 100, width: 300, height: 200), styleMask: [.titled], backing: .buffered, defer: false)
        KeyWindowStub.start(dialog)
        defer { KeyWindowStub.stop() }
        // フルスクリーンのタブを見ていて、しまってあるタブを閉じる：見ているタブのまま（前は、3 番目がその上に出た）
        bringToFront(tabs[0])
        for tab in tabs[1...] { tab.window?.orderOut(nil) }
        WindowStub.miniaturized = [try XCTUnwrap(tabs[1].window)]
        for i in [4, 0, 2, 1] { TabGroup.model.activate(ObjectIdentifier(tabs[i])) }
        try closeTab(tabs[1])
        spin(0.1)
        XCTAssertEqual(visible(tabs), [tabs[0].window?.title ?? ""])
        // 重ねたタブを見ていて、それを閉じる：その前に見ていたタブ（下にいつも見えているフルスクリーンのタブではなく）
        WindowStub.miniaturized = []
        bringToFront(tabs[4])
        bringToFront(tabs[3])
        try closeTab(tabs[3])
        spin(0.1)
        XCTAssertEqual(visible(tabs), [tabs[0], tabs[4]].map { $0.window?.title ?? "" })
        XCTAssertEqual(tabs[4].window?.frame, big)
        XCTAssertTrue(covers(tabs[4]))
    }

    /// フルスクリーンのタブがほかのグループへ移った：隠れているタブも、もとの大きさ（残ると「ファイル内容比較」で左右に並ばない）
    func testHiddenTabsAfterTheFullScreenTabMovedAway() throws {
        let tabs = try openOverFullScreen((1 ... 4).map { "away\($0)" })
        TabGroup.separate(tabs[0])
        checkNormal(Array(tabs[1...]), "新しいグループ")
        XCTAssertEqual(tabs[0].window?.frame, big)
        for tab in tabs[1...] { bringToFront(tab) }
        checkNormal(Array(tabs[1...]), "見た後も")
        XCTAssertEqual(visible(Array(tabs[1...])).count, 1)
    }

    /// 重ねたタブを見ている間にフルスクリーンが終わった（Mission Control の縮小図から）：見ているタブだけがもとの大きさで見える
    func testFullScreenEndedWhileLookingAtATabOverIt() throws {
        let tabs = try openOverFullScreen(["mission1", "mission2", "mission3"]), full = try XCTUnwrap(tabs[0].window)
        KeyWindowStub.start(try XCTUnwrap(tabs[2].window))
        defer { KeyWindowStub.stop() }
        WindowStub.reset()
        full.setFrame(normal, display: false)
        NotificationCenter.default.post(name: NSWindow.didExitFullScreenNotification, object: full)
        spin(0.05)
        XCTAssertEqual(visible(tabs), [tabs[2].window?.title ?? ""])
        checkNormal(tabs, "終わった後")
    }

    /// 下のフルスクリーンの窓口を閉じると、macOS は重ねていた窓口をフルスクリーンにする。それをやめたら、もとの大きさ
    /// （macOS は、重ねていたときの画面いっぱいの大きさに戻す）
    func testTabThatMacOSMadeFullScreen() throws {
        for known in [true, false] {
            let name = known ? "グループの位置を覚えている" : "忘れた", tabs = try openOverFullScreen((1 ... 3).map { "taken\(known)\($0)" })
            let full = try XCTUnwrap(tabs[0].window), next = try XCTUnwrap(tabs[2].window)
            KeyWindowStub.start(next)
            defer { KeyWindowStub.stop() }
            if !known {
                setTabs("bDispTabWnd", "0")
                setTabs("bDispTabWnd", "1")
                bringToFront(tabs[2])
                XCTAssertEqual(next.frame, big)
            }
            WindowStub.fullScreen = [full, next]
            try closeTab(tabs[0])
            spin(0.1)
            XCTAssertEqual(next.frame, big, name)
            XCTAssertEqual(visible(tabs), [next.title], name)
            WindowStub.reset()
            NotificationCenter.default.post(name: NSWindow.didExitFullScreenNotification, object: next)
            spin(0.05)
            checkNormal([tabs[2]], name)
            KeyWindowStub.start(try XCTUnwrap(tabs[1].window))
            bringToFront(tabs[1])
            checkNormal(Array(tabs[1...]), name)
            for c in tabs { if let d = c.document as? SakuraDocument, documents.contains(d) { close(d) } }
        }
    }

    /// 重ねている間は、マウスでも macOS の位置直しでも、下のフルスクリーンの窓口とずれない（macOS 26 は、ほかの App から戻ったときに、
    /// 動かせる窓口を重ねる前の大きさに戻してしまう）。画面の大きさが変わったら、下の窓口に合わせる。終わったらふつうの窓口
    func testTabsOverAFullScreenTabStayInPlace() throws {
        func isFixed(_ tab: EditorWindowController) -> Bool { tab.window?.isMovable == false && tab.window?.delegate != nil }
        for (name, end) in [("フルスクリーンをやめた", 0), ("新しいグループにした", 1), ("まとめるのをやめた", 2), ("下のタブを閉じた", 3)] {
            let tabs = try openOverFullScreen((1 ... 3).map { "fixed\(end)\($0)" }), full = try XCTUnwrap(tabs[0].window), window = try XCTUnwrap(tabs[2].window)
            XCTAssertEqual(tabs.map(isFixed), [false, true, true], "\(name)：フルスクリーンの窓口は macOS にまかせる")
            window.zoom(nil)	// タイトルバーのダブルクリック
            spin(0.05)
            XCTAssertEqual(window.frame, big, name)
            // ディスプレイの解像度が変わった：macOS はフルスクリーンの窓口だけを直す
            let small = NSRect(x: 0, y: 0, width: big.width - 120, height: big.height - 90)
            full.setFrame(small, display: false)
            XCTAssertEqual(window.frame, small, name)
            bringToFront(tabs[1])
            XCTAssertEqual(tabs[1].window?.frame, small, name)
            bringToFront(tabs[2])
            switch end {
            case 0:
                WindowStub.reset()
                full.setFrame(normal, display: false)	// 縮んでいく途中
                NotificationCenter.default.post(name: NSWindow.didExitFullScreenNotification, object: full)
            case 1: for tab in [tabs[1], tabs[2]] { TabGroup.separate(tab) }
            case 2: setTabs("bDispTabWndMultiWin", "1")
            default:
                try closeTab(tabs[0])
                WindowStub.reset()
            }
            spin(0.1)
            for tab in tabs[1...] {
                if end != 2 { bringToFront(tab) }
                XCTAssertFalse(isFixed(tab), name)
                XCTAssertTrue(tab.window?.isMovable == true && tab.window?.delegate == nil, name)
                XCTAssertEqual(tab.window?.frame.size, normal.size, name)
            }
            window.setFrame(NSRect(x: 60, y: 90, width: 640, height: 420), display: false)
            window.zoom(nil)
            XCTAssertNotEqual(window.frame.size, NSSize(width: 640, height: 420), "\(name)：ふつうに最大化できる")
            WindowStub.reset()
            setTabs("bDispTabWndMultiWin", "0")
            for c in tabs { if let d = c.document as? SakuraDocument, documents.contains(d) { close(d) } }
        }
    }

    /// 隠れているタブの重なりを解いた後に、画面の様子が変わった（フルスクリーンの出入り・ディスプレイの付け外し）：macOS はその窓口を次に見せるときに、
    /// 前に見えていたときの大きさ（画面いっぱい）へ戻そうとする。まとめるのをやめて一度に出しても、もとの大きさのまま
    func testHiddenTabsKeepTheirSizeWhenTheScreenChangedBeforeTheyAreShown() throws {
        let tabs = try openOverFullScreen(["stale1", "stale2", "stale3", "stale4"]), windows = try tabs.map { try XCTUnwrap($0.window) }
        WindowStub.reset()
        windows[0].setFrame(normal, display: false)
        NotificationCenter.default.post(name: NSWindow.didExitFullScreenNotification, object: windows[0])
        spin(0.05)
        checkNormal(Array(tabs[1...]), "やめた後")
        // macOS が画面の様子の変化を窓口に知らせるところ（公開されていないので、あるときだけ）。隠れている窓口だけ：
        // 見えている窓口は macOS がその場で動かす（macOS 26 では、はじめに出した位置へ。App が決めた位置は覚えていない）
        let changed = NSSelectorFromString("_displayChanged"), hidden = windows.filter { !$0.isVisible }
        XCTAssertEqual(hidden.count, 2)
        for window in hidden where window.responds(to: changed) { window.perform(changed) }
        setTabs("bDispTabWnd", "0")
        XCTAssertEqual(visible(tabs).count, 4)
        checkNormal(Array(tabs[1...]), "まとめるのをやめた")
    }

    /// ディスプレイが 2 つ、同じグループのフルスクリーンのタブも 2 つ：重ねた相手の大きさが変わったときだけ合わせる
    func testTabOverOneOfTwoFullScreenTabs() throws {
        let tabs = try openOverFullScreen(["pair1", "pair2", "pair3"]), windows = try tabs.map { try XCTUnwrap($0.window) }
        WindowStub.fullScreen = [windows[0], windows[1]]
        for i in [1, 0, 2] { bringToFront(tabs[i]) }	// 1 番目の上に 3 番目
        windows[1].setFrame(big.insetBy(dx: 50, dy: 40), display: false)
        XCTAssertEqual(windows[2].frame, big)
        // ディスプレイを外した・足したとき、macOS が操作スペースを並べ直している途中でも合わせる
        for (i, elsewhere) in [[], [windows[0]], [windows[2]], [windows[0], windows[2]]].enumerated() {
            WindowStub.elsewhere = elsewhere
            let size = big.insetBy(dx: CGFloat(70 + i * 10), dy: 60)
            windows[0].setFrame(size, display: false)
            XCTAssertEqual(windows[2].frame, size, "\(i)")
            XCTAssertTrue(covers(tabs[2]), "\(i)")
        }
    }

    /// 重ねていた窓口を macOS がフルスクリーンにする途中に、その窓口がまた手前に来た（もう一つのディスプレイに、同じグループのフルスクリーンのタブがある）：
    /// なった後は macOS にまかせる（動かせないままだと、画面の大きさが変わっても合わない）
    func testTabBecomingFullScreenWhileAnotherFullScreenTabExists() throws {
        let tabs = try openOverFullScreen(["both1", "both2", "both3"]), windows = try tabs.map { try XCTUnwrap($0.window) }
        WindowStub.fullScreen = [windows[0], windows[1]]
        bringToFront(tabs[2])
        NotificationCenter.default.post(name: NSWindow.willEnterFullScreenNotification, object: windows[2])
        bringToFront(tabs[2])
        WindowStub.fullScreen = windows
        NotificationCenter.default.post(name: NSWindow.didEnterFullScreenNotification, object: windows[2])
        XCTAssertTrue(windows[2].isMovable)
        XCTAssertNil(windows[2].delegate)
        XCTAssertFalse(covers(tabs[2]))
        // やめたら、もとの大きさ
        WindowStub.fullScreen = [windows[0], windows[1]]
        NotificationCenter.default.post(name: NSWindow.didExitFullScreenNotification, object: windows[2])
        WindowStub.reset()
        for tab in tabs { bringToFront(tab) }
        checkNormal([tabs[2]], "やめた後")
    }

    /// フルスクリーンの間に、もとの位置のディスプレイを外した：下のタブを閉じたら、残っている画面の中に出る
    func testTabOverAFullScreenTabAfterItsDisplayIsGone() throws {
        let tabs = try openOverFullScreen(["gone1", "gone2"]), window = try XCTUnwrap(tabs[1].window)
        TabGroup.frames[try XCTUnwrap(TabGroup.group(of: tabs[0]))] = normal.offsetBy(dx: 9000, dy: 4000)
        try closeTab(tabs[0])
        WindowStub.reset()
        spin(0.1)
        XCTAssertFalse(covers(tabs[1]))
        XCTAssertEqual(window.frame.size, normal.size)
        XCTAssertTrue(NSScreen.screens.contains { $0.frame.contains(window.frame) }, "\(window.frame)")
    }

    /// グループの位置をまだ覚えていなくて（タブバーの表示を切り替えた後など）、フルスクリーンにする前の位置を使うときも
    func testGroupFrameFromAFullScreenTabAfterItsDisplayIsGone() throws {
        let tabs = try openOverFullScreen(["lost1", "lost2"]), full = try XCTUnwrap(tabs[0].window)
        WindowStub.reset()
        full.orderOut(nil)	// 見えている窓口は、画面の外へ動かしても macOS が少し戻す
        full.setFrame(normal.offsetBy(dx: 9000, dy: 4000), display: false)
        NotificationCenter.default.post(name: NSWindow.willEnterFullScreenNotification, object: full)
        WindowStub.fullScreen = [full]
        full.setFrame(big, display: false)
        bringToFront(tabs[0])
        TabGroup.frames = [:]
        let frame = try XCTUnwrap(TabGroup.frame(ofGroup: XCTUnwrap(TabGroup.group(of: tabs[0]))))
        XCTAssertEqual(frame.size, normal.size)
        XCTAssertTrue(NSScreen.screens.contains { $0.frame.contains(frame) }, "\(frame)")
    }

    /// 覚えていた位置：どこかの画面に掛かっていればそのまま。掛かっていなければ、いちばん近い画面の作業領域の中（大きすぎれば縮める）
    func testRememberedFrameOnMissingDisplay() {
        let left = (frame: NSRect(x: 0, y: 0, width: 1680, height: 1050), visible: NSRect(x: 0, y: 70, width: 1680, height: 950))
        let right = (frame: NSRect(x: 1680, y: 0, width: 1920, height: 1080), visible: NSRect(x: 1680, y: 0, width: 1920, height: 1055))
        for (frame, screens, want) in [
            (NSRect(x: 2000, y: 300, width: 900, height: 560), [left, right], NSRect(x: 2000, y: 300, width: 900, height: 560)),
            (NSRect(x: 1600, y: 300, width: 900, height: 560), [left], NSRect(x: 1600, y: 300, width: 900, height: 560)),
            (NSRect(x: 2000, y: 300, width: 900, height: 560), [left], NSRect(x: 780, y: 300, width: 900, height: 560)),
            (NSRect(x: -900, y: -700, width: 800, height: 600), [left], NSRect(x: 0, y: 70, width: 800, height: 600)),
            (NSRect(x: 1700, y: 0, width: 1900, height: 1055), [left], NSRect(x: 0, y: 70, width: 1680, height: 950)),
            (NSRect(x: 2000, y: 300, width: 900, height: 560), [], NSRect(x: 2000, y: 300, width: 900, height: 560)),
        ] { XCTAssertEqual(WindowArrange.onScreen(frame, screens: screens), want, "\(frame) \(screens.count)") }
    }

    /// 重ねていた窓口を macOS がフルスクリーンにした：その間は、画面の大きさが変わったときなど macOS が動かせる
    func testTabThatMacOSMadeFullScreenIsMovable() throws {
        let tabs = try openOverFullScreen(["movable1", "movable2"]), window = try XCTUnwrap(tabs[1].window)
        XCTAssertFalse(window.isMovable)
        NotificationCenter.default.post(name: NSWindow.willEnterFullScreenNotification, object: window)
        XCTAssertTrue(window.isMovable)
        XCTAssertNil(window.delegate)
        XCTAssertNotEqual((window as? EditorWindow)?.normalFrame, big, "もとの大きさは、重ねる前のもの")
    }

    /// 窓口の復元をまねる：encode が書いた状態を、新しい窓口に読ませる
    private func restored(_ encode: (NSKeyedArchiver) -> Void) throws -> NSRect {
        let archiver = NSKeyedArchiver(requiringSecureCoding: true), filter = NoResponders()
        archiver.delegate = filter
        encode(archiver)
        archiver.finishEncoding()
        let coder = try NSKeyedUnarchiver(forReadingFrom: archiver.encodedData)
        let other = EditorWindow(contentRect: NSRect(x: 10, y: 20, width: 300, height: 200), styleMask: [.titled, .resizable], backing: .buffered, defer: true)
        other.isReleasedWhenClosed = false
        other.restoreState(with: coder)
        return other.frame
    }

    /// 窓口の復元：App が変えた大きさ（最大化・並べて表示など）でも、終わったときの所に戻す（macOS 26 までは、macOS が変える前の所へ動かす）
    func testRestoredWindowKeepsTheSizeTheAppSet() throws {
        let before = EditorWindow.restoresFrameAgain
        EditorWindow.restoresFrameAgain = true
        defer { EditorWindow.restoresFrameAgain = before; WindowStub.reset() }
        let window = try XCTUnwrap(try open("restored.txt", "a").0.editorWindowController?.window as? EditorWindow), screen = try XCTUnwrap(window.screen).frame
        let first = NSRect(x: 60, y: 200, width: 500, height: 300), last = NSRect(x: 90, y: 160, width: 640, height: 420)
        window.setFrame(first, display: false)
        window.orderFront(nil)		// macOS が「画面ごとの窓口の位置」に覚える
        window.orderOut(nil)
        window.setFrame(last, display: false)	// 見えない間に変えた大きさは、macOS 27 も覚えない（26 までの、見えている間に変えたときと同じになる）
        XCTAssertEqual(try restored(window.encodeRestorableState), last)
        func state(_ screen: NSRect) -> (NSKeyedArchiver) -> Void {
            { $0.encode(last, forKey: "SakuraFrame"); $0.encode(screen, forKey: "SakuraScreen") }
        }
        let untouched = try restored { _ in }
        XCTAssertEqual(try restored(state(screen)), last)
        XCTAssertEqual(try restored(state(screen.offsetBy(dx: 5000, dy: 0))), untouched, "ディスプレイが変わった：macOS にまかせる")
        // フルスクリーンの大きさは、もとの大きさとして戻さない
        window.setFrame(screen, display: false)
        WindowStub.fullScreen = [window]
        XCTAssertNotEqual(try restored(window.encodeRestorableState).size, screen.size)
        WindowStub.fullScreen = []
        // macOS 27 からは何もしない
        window.setFrame(last, display: false)
        EditorWindow.restoresFrameAgain = false
        XCTAssertEqual(try restored(state(screen)), untouched)
    }

    /// 重ねたタブを見たまま再ログインした（macOS の窓口の復元）：その窓口はもとの大きさ・位置で戻す。フルスクリーンは macOS が戻す
    func testTabOverAFullScreenTabIsRestoredInItsNormalSize() throws {
        let tabs = try openOverFullScreen(["login1", "login2"]), over = try XCTUnwrap(tabs[1].window)
        XCTAssertEqual(over.frame, big)
        XCTAssertEqual(try restored(over.encodeRestorableState), normal)
        // その位置のディスプレイを、終わる前・後に外した
        let gone = normal.offsetBy(dx: 9000, dy: 4000)
        TabGroup.frames[try XCTUnwrap(TabGroup.group(of: tabs[1]))] = gone
        for (name, encode) in [("前", over.encodeRestorableState), ("後", { $0.encode(gone, forKey: "SakuraNormalFrame") })] as [(String, (NSKeyedArchiver) -> Void)] {
            let frame = try restored(encode)
            XCTAssertEqual(frame.size, normal.size, name)
            XCTAssertTrue(NSScreen.screens.contains { $0.frame.contains(frame) }, "\(name)：\(frame)")
        }
        // 重ねていない窓口は macOS のまま
        TabGroup.separate(tabs[1])
        over.setFrame(normal.offsetBy(dx: 30, dy: 40), display: false)
        XCTAssertNotEqual(try restored(over.encodeRestorableState), normal)
    }

    /// まとめるのをやめる・タブバーを消す：使っていた窓口が手前のまま、隠れていたタブはその後ろに（前は、打った字が見えない窓口に入った）
    func testHiddenTabsComeOutBehindTheFrontWindow() throws {
        useTabs()
        let tabs = try openTabs(["behind1", "behind2", "behind3", "behind4"])
        bringToFront(tabs[1])
        setTabs("bDispTabWnd", "0")
        XCTAssertEqual(visible(tabs).count, 4)
        XCTAssertEqual(NSApp.orderedWindows.compactMap { window in tabs.firstIndex { $0.window === window } }, [1, 3, 2, 0], "見ていたタブ、あとは最近見た順")
    }

    /// 隠れていたタブを出すときも、窓口の動き（拡大・フェード）を付けない。その後で新しく開く窓口は、今までどおり
    func testHiddenTabsComeOutWithoutAnimation() throws {
        useTabs()
        let tabs = try openTabs(["still1", "still2", "still3"])
        OrderStub.isOn = true
        defer { OrderStub.isOn = false }
        setTabs("bDispTabWnd", "0")
        XCTAssertEqual(OrderStub.shown.compactMap { window, behavior in tabs.firstIndex { $0.window === window }.map { "\($0) \(behavior.rawValue)" } },
                       ["0 \(NSWindow.AnimationBehavior.none.rawValue)", "1 \(NSWindow.AnimationBehavior.none.rawValue)"])
        XCTAssertEqual(tabs.map { $0.window?.animationBehavior }, [.default, .default, .default])
    }

    /// 同じことを、本当に画面に出ている窓口で（NSWindow.isVisible ではなく、ウィンドウサーバーの一覧）。出たまま、消えない
    func testHiddenTabsAreReallyOnTheScreen() throws {
        useTabs()
        let tabs = try openTabs(["real1", "real2", "real3"]), numbers = tabs.map { $0.window?.windowNumber }
        func onScreen() -> [Int] {	// 手前から
            (CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []).compactMap { info in numbers.firstIndex(of: info[kCGWindowNumber as String] as? Int) }
        }
        func watch(_ seconds: TimeInterval) -> [String] {
            var seen: [String] = []
            let start = Date()
            while Date().timeIntervalSince(start) < seconds {
                let now = "\(onScreen())"
                if seen.last?.hasSuffix(now) != true { seen.append("\(Int(Date().timeIntervalSince(start) * 1000)) ミリ秒 \(now)") }
                spin(0.02)
            }
            return seen
        }
        _ = watch(0.5)
        XCTAssertEqual(onScreen(), [2])
        for time in 1 ... 2 {
            setTabs("bDispTabWnd", "0")
            let shown = watch(1.5)
            XCTAssertEqual(onScreen(), [2, 1, 0], "\(time) 回目に消した：\(shown)")
            setTabs("bDispTabWnd", "1")
            let hidden = watch(1)
            XCTAssertEqual(onScreen(), [2], "\(time) 回目にまた出した：\(hidden)")
        }
    }

    /// ほかのグループに「常に手前に表示」の窓口がある：隠れていたタブは、いちばん手前のその窓口ではなく、使っていた窓口の後ろに
    func testHiddenTabsComeOutBehindTheWindowInUse() throws {
        useTabs()
        let tabs = try openTabs(["always1", "inuse1", "inuse2", "inuse3"])
        TabGroup.separate(tabs[0])
        tabs[0].setTopMost(1)
        XCTAssertEqual(tabs.map(\.isTopMost), [true, false, false, false])
        for tab in [tabs[0], tabs[3], tabs[2], tabs[1]] { bringToFront(tab) }
        XCTAssertEqual(visible(tabs), [tabs[0], tabs[1]].compactMap { $0.window?.title })
        setTabs("bDispTabWnd", "0")
        XCTAssertEqual(NSApp.orderedWindows.compactMap { window in tabs.firstIndex { $0.window === window } }, [0, 1, 2, 3], "常に手前の窓口、使っていた窓口、隠れていたタブ")
    }

    /// フルスクリーンの操作スペースにいる間に、隠れていたタブを後ろに出す：macOS がフルスクリーンにしてそちらへ移らないように、
    /// 出す間だけ印（.fullScreenNone）を付ける。印は残さない（実際の画面では Retest9FixUITests）
    func testTabsShownBehindAFullScreenTabStayOnTheDesktop() throws {
        let tabs = try openOverFullScreen((1 ... 4).map { "desktop\($0)" }), before = tabs.map { $0.window?.collectionBehavior }
        func marked() -> [Int] { tabs.indices.filter { tabs[$0].window?.collectionBehavior.contains(.fullScreenNone) == true } }
        KeyWindowStub.start(try XCTUnwrap(tabs[3].window))
        defer { KeyWindowStub.stop() }
        XCTAssertEqual(marked(), [])
        setTabs("bDispTabWnd", "0")
        XCTAssertEqual(marked(), [1, 2], "タブバーを消す：隠れていたタブだけ")
        spin(0.6)
        XCTAssertEqual(tabs.map { $0.window?.collectionBehavior }, before, "印は残さない")
        setTabs("bDispTabWnd", "1")
        XCTAssertEqual(marked(), [], "またまとめる")
        // フルスクリーンのタブを新しいグループに：残ったグループの次のタブが後ろに出る
        KeyWindowStub.start(try XCTUnwrap(tabs[0].window))
        bringToFront(tabs[0])
        TabGroup.separate(tabs[0])
        XCTAssertEqual(marked().count, 1)
        // すぐ後で今の操作スペースへ移す（保存の確認など）：印は外して、元に戻すときにも付けない
        let shown = try XCTUnwrap(marked().first.flatMap { tabs[$0].window })
        shown.moveToActiveSpaceWhenShown()
        XCTAssertEqual(marked(), [])
        XCTAssertTrue(shown.collectionBehavior.contains(.moveToActiveSpace))
        spin(0.7)
        XCTAssertEqual(tabs.map { $0.window?.collectionBehavior }, before, "どちらの印も残さない")
        // フルスクリーンのタブがなければ、印は付けない
        WindowStub.reset()
        shown.stayOutOfFullScreenWhenShown()
        XCTAssertEqual(marked(), [])
    }

    // MARK: - 「開く」のパネルから開いた窓口が、いつもほかの窓口の前に残らない

    /// macOS は、動きの間だけ窓口を一つ上の段にする。まれに戻さないので、残っていれば戻す（可疑清单の testU108 で一度、修正の前の testU06 でも一度）
    func testWindowDoesNotStayAboveAfterTheOpeningAnimation() throws {
        let saved = EditorWindow.openingAnimationLimit
        EditorWindow.openingAnimationLimit = 0.5
        OpeningAnimationStub.isOn = true
        defer { OpeningAnimationStub.isOn = false; EditorWindow.openingAnimationLimit = saved }
        set(["bDispTabWnd": "0"])
        let documents = try ["before", "opened"].map { try open("\($0).txt", "\($0)\n").0 }, opened = try XCTUnwrap(controller(documents[1]).window)
        XCTAssertEqual(opened.level.rawValue, 1, "動きの間")
        var windows = try documents.map { try XCTUnwrap(controller($0).window) }
        func order() -> [Int] {	// 本当に画面に出ている順（手前から）
            let numbers = (CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []).compactMap { $0[kCGWindowNumber as String] as? Int }
            return numbers.compactMap { n in windows.firstIndex { $0.windowNumber == n } }
        }
        func settle() {
            XCTAssertTrue(waitUntil(2) { windows.allSatisfy { $0.level == .normal } }, "\(windows.map(\.level.rawValue))")
            spin(0.1)
        }
        settle()
        XCTAssertEqual(order(), [1, 0], "ほかに何も開かなければ、開いた窓口が手前のまま")
        // 戻る前に次の窓口を開いた
        windows.append(try XCTUnwrap(controller(open("third.txt", "third\n").0).window))
        OpeningAnimationStub.isOn = false
        windows.append(try XCTUnwrap(controller(open("fourth.txt", "fourth\n").0).window))
        XCTAssertEqual(order(), [2, 3, 1, 0], "上の段に残っている間は、後から開いた窓口が隠れる")
        settle()
        XCTAssertEqual(order(), [3, 2, 1, 0], "後から開いた窓口が手前に")
        // その間に「常に手前に表示」にした・macOS が自分で戻した：そのまま
        OpeningAnimationStub.isOn = true
        let top = try controller(open("top.txt", "top\n").0), usual = try controller(open("usual.txt", "usual\n").0)
        top.setTopMost(1)
        usual.window?.level = .normal
        spin(0.8)
        XCTAssertEqual([top.window?.level, usual.window?.level], [.floating, .normal])
    }

    // MARK: - D94：ほかのペインのスクロールバー・ルーラーを押したら、そのペインに切り替わる

    func testPressingScrollersActivatesThePane() throws {
        let (document, view) = try open("split.txt", lines(300))
        let ruler = EditorCore.commonSetting(section: "Types(\(document.editor.typeIndex))", key: "C[RUL]") ?? "1,0,000000,ffffff,0"
        setType(view, ["C[RUL]": "1" + ruler.drop(while: { $0 != "," })])
        let editor = try controller(document), window = try XCTUnwrap(editor.window)
        window.setFrame(NSRect(x: 100, y: 200, width: 700, height: 520), display: false)
        CommandTable.perform(31310, from: view)	// 上下に分割
        spin(0.1)
        let shown = Array(editor.splitState.visiblePanes)
        XCTAssertEqual(shown.count, 2)
        func press(_ part: NSView, _ point: NSPoint, _ type: NSEvent.EventType = .leftMouseDown) {
            let at = part.convert(point, to: nil)
            func make(_ type: NSEvent.EventType) -> NSEvent {
                NSEvent.mouseEvent(with: type, location: at, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
                                   eventNumber: 0, clickCount: 1, pressure: type == .leftMouseDown ? 1 : 0)!
            }
            if type == .leftMouseDown { NSApp.postEvent(make(.leftMouseUp), atStart: false) }	// スクロールバーは放すまで戻ってこない
            window.sendEvent(make(type))
            spin(0.02)
        }
        for (from, to) in [(shown[0], shown[1]), (shown[1], shown[0])] {
            let pane = editor.panes[to], scroll = try XCTUnwrap(pane.enclosingScrollView)
            scroll.scrollerStyle = .legacy
            scroll.tile()
            for part in ["本文", "縦のスクロールバー", "ルーラー", "本文を中ボタンで"] {
                editor.setActivePane(from, focus: true)
                XCTAssertEqual(editor.activePaneIndex, from)
                switch part {
                case "本文": press(pane, NSPoint(x: pane.textOriginX + 20, y: pane.visibleRect.minY + 30))
                case "本文を中ボタンで": press(pane, NSPoint(x: pane.textOriginX + 20, y: pane.visibleRect.minY + 30), .otherMouseDown)
                case "ルーラー":
                    guard let ruler = pane.rulerView else { XCTFail("ルーラーがない"); continue }
                    press(ruler, NSPoint(x: ruler.bounds.midX, y: ruler.bounds.midY))
                default:
                    let bar = try XCTUnwrap(scroll.verticalScroller)
                    press(bar, NSPoint(x: bar.bounds.midX, y: bar.isFlipped ? bar.bounds.maxY - 20 : 20))
                }
                XCTAssertEqual(editor.activePaneIndex, to, "\(part)")
                XCTAssertTrue(window.firstResponder === pane, "\(part)：打つ字もそのペインへ")
            }
        }
    }
}

/// 窓口の復元の状態から、入力先の視図への参照を除く（macOS は自分の方法で残す。普通の NSKeyedArchiver では読み戻せない）
private final class NoResponders: NSObject, NSKeyedArchiverDelegate {
    func archiver(_ archiver: NSKeyedArchiver, willEncode object: Any) -> Any? { object is NSResponder ? nil : object }
}

/// 窓口の状態（フルスクリーン・しまってある）を真似る。本当にすると、画面の全部を使う・Dock に出る
enum WindowStub {
    static var fullScreen: [NSWindow] = [] { didSet { update() } }
    static var miniaturized: [NSWindow] = [] { didSet { update() } }
    /// 今見えていない操作スペースにいる（isOnActiveSpace が偽）
    static var elsewhere: [NSWindow] = [] { didSet { update() } }
    private static var isOn = false

    static func reset() { fullScreen = []; miniaturized = []; elsewhere = [] }

    private static func update() {
        let needed = !fullScreen.isEmpty || !miniaturized.isEmpty || !elsewhere.isEmpty
        guard needed != isOn else { return }
        isOn = needed
        for (original, stub) in [(#selector(getter: NSWindow.styleMask), #selector(NSWindow.retest9_styleMask)), (#selector(getter: NSWindow.isMiniaturized), #selector(NSWindow.retest9_isMiniaturized)),
                                 (#selector(getter: NSWindow.isOnActiveSpace), #selector(NSWindow.retest9_isOnActiveSpace))] {
            method_exchangeImplementations(class_getInstanceMethod(NSWindow.self, original)!, class_getInstanceMethod(NSWindow.self, stub)!)
        }
    }
}

/// 画面に出した窓口と、そのときの動きの付け方を記録する
enum OrderStub {
    static var shown: [(window: NSWindow, behavior: NSWindow.AnimationBehavior)] = []
    static var isOn = false {
        didSet {
            guard isOn != oldValue else { return }
            shown = []
            method_exchangeImplementations(class_getInstanceMethod(NSWindow.self, #selector(NSWindow.order(_:relativeTo:)))!, class_getInstanceMethod(NSWindow.self, #selector(NSWindow.retest9_order(_:relativeTo:)))!)
        }
    }
}

/// 「開く」のパネルから開いたとき、macOS は窓口を出しながら一つ上の段にする。その代わり（戻さない）
enum OpeningAnimationStub {
    static var isOn = false {
        didSet {
            guard isOn != oldValue else { return }
            method_exchangeImplementations(class_getInstanceMethod(NSWindowController.self, #selector(NSWindowController.showWindow(_:)))!,
                                           class_getInstanceMethod(NSWindowController.self, #selector(NSWindowController.retest9_showWindow(_:)))!)
        }
    }
}

private extension NSWindowController {
    @objc dynamic func retest9_showWindow(_ sender: Any?) {
        retest9_showWindow(sender)
        if let window { window.level = NSWindow.Level(rawValue: window.level.rawValue + 1) }
    }
}

private extension NSWindow {
    @objc dynamic func retest9_order(_ place: NSWindow.OrderingMode, relativeTo other: Int) {
        if place != .out { OrderStub.shown.append((self, animationBehavior)) }
        retest9_order(place, relativeTo: other)
    }
    @objc dynamic func retest9_styleMask() -> NSWindow.StyleMask {
        let own = retest9_styleMask()
        return WindowStub.fullScreen.contains { $0 === self } ? own.union(.fullScreen) : own
    }
    @objc dynamic func retest9_isMiniaturized() -> Bool { WindowStub.miniaturized.contains { $0 === self } || retest9_isMiniaturized() }
    @objc dynamic func retest9_isOnActiveSpace() -> Bool { !WindowStub.elsewhere.contains { $0 === self } && retest9_isOnActiveSpace() }
}
