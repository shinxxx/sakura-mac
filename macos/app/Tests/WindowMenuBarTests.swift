// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge
import XCTest

/// 編集窓口の中のメニューバー（Windows 版と同じ「ファイル(F) 編集(E) …」の行。WindowMenuBar.swift）のテスト。
///
/// - 項目は上部のメニューバーと同じメニュー（同じ NSMenu）で、文字は Windows 版と同じアクセスキー付き
/// - タイトルバーとツールバーの間、Windows 版と同じ高さ・余白、入りきらないときは折り返す
/// - 押すとそのメニューが項目の下に開く、開いている間にほかの項目へ移るとそのメニューに切り替わる
/// - 共通設定『ウィンドウ』「メニューバー表示(M)」で消える・出る
/// - 画面（$TMPDIR/sakura-dialog-shots/menubar-*.png）と、Windows 版の画面との比較
final class WindowMenuBarTests: XCTestCase {
    private var documents: [SakuraDocument] = []
    private var mainMenu: NSMenu!

    /// Windows 版のメニューバーの文字（原版の既定の MainMenu.ini）
    static let windowsTitles = ["ファイル(F)", "編集(E)", "変換(C)", "検索(S)", "ツール(T)", "設定(O)", "ウィンドウ(W)", "ヘルプ(H)"]

    override func setUpWithError() throws {
        _ = TestCore.home
        _ = NSApplication.shared
        mainMenu = MainMenuBuilder.build(installingAppMenus: false)
        WindowMenuBarSettings.isOn = true
    }

    override func tearDown() {
        for document in documents { document.close() }
        documents = []
        WindowMenuBarSettings.isOn = true
        WindowMenuBarView.popUpForTesting = nil
        NotificationCenter.default.post(name: WindowBarSettings.didChangeNotification, object: nil)
    }

    private func untitled() throws -> EditorWindowController {
        let document = SakuraDocument()
        document.makeWindowControllers()
        documents.append(document)
        return try XCTUnwrap(document.editorWindowController)
    }

    // MARK: - 項目

    /// 上部のメニューバーの App メニュー以外と同じメニュー、文字は Windows 版と同じ
    func testItemsAreSameMenusAsTopMenuBar() {
        let bar = WindowMenuBarView(menu: mainMenu)
        XCTAssertEqual(bar.items.map(\.title), Self.windowsTitles)
        let top = mainMenu.items.dropFirst().filter { $0.submenu != nil }
        XCTAssertEqual(bar.items.count, top.count)
        for (item, topItem) in zip(bar.items, top) {
            XCTAssertTrue(item.menu === topItem.submenu, item.title)
            XCTAssertEqual(item.tag, topItem.tag)
        }
        // アクセシビリティ：項目ごとの要素（押すとメニュー）
        let children = bar.accessibilityChildren() as? [NSView] ?? []
        XCTAssertEqual(children.compactMap { $0.accessibilityLabel() }, Self.windowsTitles)
        XCTAssertEqual(children.first?.accessibilityIdentifier(), "windowMenuBar.\(MainMenuBuilder.MenuCode.file)")
    }

    /// 原版 CKeyBind::MakeMenuLabel と同じ文字
    func testLabelLikeMakeMenuLabel() {
        XCTAssertEqual(WindowMenuBarView.label(name: "ファイル", key: "F", parentheses: true), "ファイル(F)")
        XCTAssertEqual(WindowMenuBarView.label(name: "ファイル", key: "", parentheses: true), "ファイル")
        XCTAssertEqual(WindowMenuBarView.label(name: "File", key: "F", parentheses: false), "File", "欧文風：名前の字に下線")
        XCTAssertEqual(WindowMenuBarView.label(name: "Edit", key: "E", parentheses: true), "Edit(E)")
        XCTAssertEqual(WindowMenuBarView.label(name: "Tool(T)", key: "T", parentheses: true), "Tool(T)", "「(」の後にある")
        XCTAssertEqual(WindowMenuBarView.label(name: "開く...", key: "O", parentheses: true), "開く(O)...", "末尾の ...")
    }

    /// 共通設定『メインメニュー』で変えた名前もそのまま（上部のメニューバーを作り直すと窓口の中も）
    func testReloadFollowsMainMenu() throws {
        let controller = try untitled()
        let bar = try XCTUnwrap(controller.menuBarView)
        let menu = NSMenu()
        menu.addItem(NSMenuItem(title: "App", action: nil, keyEquivalent: ""))
        let sub = NSMenuItem(title: "テスト", action: nil, keyEquivalent: "")
        sub.submenu = NSMenu(title: "テスト")
        menu.addItem(sub)
        bar.reload(from: menu)
        XCTAssertEqual(bar.items.map(\.title), ["テスト"])
        bar.reload(from: mainMenu)
        XCTAssertEqual(bar.items.map(\.title), Self.windowsTitles)
    }

    // MARK: - 並び

    /// タイトルバーのすぐ下、ツールバーの上。Windows 版と同じ高さ 20、項目の左右の余白 8、1 段に並ぶ
    func testPlacedAboveToolbar() throws {
        let controller = try untitled()
        let container = controller.container
        container.frame = NSRect(x: 0, y: 0, width: 760, height: 400)
        container.arrange()
        let bar = try XCTUnwrap(controller.menuBarView)
        bar.reload(from: mainMenu)
        container.arrange()
        XCTAssertEqual(bar.frame.minY, 0)
        XCTAssertEqual(bar.frame.height, 20)
        // メニューの機能は編集画面へ（上部のメニューバーと同じ）：すべて選択が編集画面に届く
        XCTAssertTrue(bar.nextResponder === controller.textView)
        controller.textView.insertText("abc", replacementRange: NSRange(location: NSNotFound, length: 0))
        XCTAssertTrue(bar.tryToPerform(#selector(NSText.selectAll(_:)), with: bar))
        XCTAssertNotNil(controller.textView.selection, "すべて選択")
        XCTAssertEqual(bar.frame.width, 760)
        if let toolbar = controller.toolbarView {
            XCTAssertEqual(toolbar.frame.minY, bar.frame.maxY, "ツールバーはメニューバーのすぐ下")
        }
        XCTAssertGreaterThanOrEqual(container.editorArea.minY, controller.toolbarView?.frame.maxY ?? bar.frame.maxY, "編集画面はその下")
        // 項目：左から隙間なく、文字＋左右 8
        var x: CGFloat = 0
        for (i, item) in bar.items.enumerated() {
            let rect = try XCTUnwrap(bar.rect(ofItem: i))
            XCTAssertEqual(rect.minX, x, item.title)
            XCTAssertEqual(rect.minY, 0, item.title)
            XCTAssertEqual(rect.width, WindowMenuBarView.titleWidth(item.title) + 16, item.title)
            x = rect.maxX
        }
        XCTAssertLessThan(x, 760, "Windows 版（幅 768）と同じく 1 段に入る")
    }

    /// 幅が足りないときは Windows 版と同じく次の段へ
    func testWrapsWhenNarrow() throws {
        let bar = WindowMenuBarView(menu: mainMenu)
        let height = bar.fittingHeight(forWidth: 200)
        XCTAssertGreaterThanOrEqual(height, 40)
        bar.frame = NSRect(x: 0, y: 0, width: 200, height: height)
        bar.layoutSubtreeIfNeeded()
        bar.resizeSubviews(withOldSize: .zero)
        for i in bar.items.indices {
            let rect = try XCTUnwrap(bar.rect(ofItem: i))
            XCTAssertTrue(rect.maxX <= 200 || rect.minX == 0, bar.items[i].title)
            XCTAssertLessThanOrEqual(rect.maxY, height)
        }
        XCTAssertEqual(bar.fittingHeight(forWidth: 2000), 20)
    }

    // MARK: - メニューを開く

    /// 押すと項目の左下にそのメニュー
    func testClickOpensMenuBelowItem() throws {
        let bar = WindowMenuBarView(menu: mainMenu)
        bar.frame = NSRect(x: 0, y: 0, width: 760, height: 20)
        bar.resizeSubviews(withOldSize: .zero)
        var opened: [(NSMenu, NSPoint)] = []
        WindowMenuBarView.popUpForTesting = { menu, point, view in
            XCTAssertTrue(view === bar)
            XCTAssertNotNil(bar.openIndex, "開いている間は印")
            opened.append((menu, point))
        }
        bar.openMenu(at: 1)
        XCTAssertEqual(opened.count, 1)
        XCTAssertTrue(opened.first?.0 === bar.items[1].menu, "編集(E)")
        let rect = try XCTUnwrap(bar.rect(ofItem: 1))
        XCTAssertEqual(opened.first?.1, NSPoint(x: rect.minX, y: rect.maxY))
        XCTAssertNil(bar.openIndex, "閉じたら開いている印はなし")
        // アクセシビリティの「押す」でも開く
        let child = try XCTUnwrap((bar.accessibilityChildren() as? [NSView])?[2])
        XCTAssertTrue(child.accessibilityPerformPress())
        let done = expectation(description: "open")
        DispatchQueue.main.async { done.fulfill() }
        wait(for: [done], timeout: 2)
        XCTAssertTrue(opened.last?.0 === bar.items[2].menu, "変換(C)")
    }

    /// 開いている間にほかの項目へ移ると、閉じてからそのメニューを開く（Windows 版と同じ）
    func testSwitchMenuWhileOpen() {
        let bar = WindowMenuBarView(menu: mainMenu)
        bar.frame = NSRect(x: 0, y: 0, width: 760, height: 20)
        bar.resizeSubviews(withOldSize: .zero)
        var opened: [NSMenu] = []
        WindowMenuBarView.popUpForTesting = { menu, _, _ in
            opened.append(menu)
            if opened.count == 1 { bar.switchMenu(to: 3, closing: nil) }
        }
        bar.openMenu(at: 0)
        XCTAssertEqual(opened.count, 2)
        XCTAssertTrue(opened[0] === bar.items[0].menu)
        XCTAssertTrue(opened[1] === bar.items[3].menu, "検索(S) に切り替わる")
    }

    /// 第 91 步：ヘルプ(H) は NSApp.helpMenu そのものではなく写しを開く（macOS が特別に扱うので、窓口の中では項目が灰色で動かなかった）。
    /// 項目の機能・番号・ショートカットは同じ、検索欄（view のある項目）はない。ほかのメニューは同じ NSMenu のまま
    func testHelpMenuOpensCopy() throws {
        let bar = WindowMenuBarView(menu: mainMenu)
        bar.frame = NSRect(x: 0, y: 0, width: 760, height: 20)
        bar.resizeSubviews(withOldSize: .zero)
        let helpIndex = try XCTUnwrap(bar.items.firstIndex { $0.title == "ヘルプ(H)" })
        let help = bar.items[helpIndex].menu
        let savedHelpMenu = NSApp.helpMenu
        NSApp.helpMenu = help
        defer { NSApp.helpMenu = savedHelpMenu }
        // macOS が付ける検索欄の代わり（view のある項目）
        let searchField = NSMenuItem()
        searchField.view = NSSearchField(frame: NSRect(x: 0, y: 0, width: 100, height: 22))
        help.insertItem(searchField, at: 0)
        defer { help.removeItem(searchField) }
        var opened: [NSMenu] = []
        WindowMenuBarView.popUpForTesting = { menu, _, _ in opened.append(menu) }
        bar.openMenu(at: helpIndex)
        bar.openMenu(at: 1)
        XCTAssertEqual(opened.count, 2)
        let shown = try XCTUnwrap(opened.first)
        XCTAssertFalse(shown === help, "ヘルプは写し")
        XCTAssertFalse(shown.items.contains { $0.view != nil }, "検索欄はない")
        let original = help.items.filter { $0.view == nil }
        XCTAssertEqual(shown.items.map(\.title), original.map(\.title))
        XCTAssertEqual(shown.items.map(\.tag), original.map(\.tag))
        XCTAssertEqual(shown.items.map { $0.action.map(NSStringFromSelector) ?? "" }, original.map { $0.action.map(NSStringFromSelector) ?? "" })
        XCTAssertEqual(shown.items.map(\.keyEquivalent), original.map(\.keyEquivalent))
        XCTAssertEqual(shown.items.map(\.keyEquivalentModifierMask), original.map(\.keyEquivalentModifierMask))
        for tag in [31440, 31441, 31445, 30630] {
            XCTAssertTrue(shown.items.contains { $0.tag == tag }, "ヘルプ目次・ヘルプキーワード検索・コマンド一覧・キー割り当て一覧をコピー：\(tag)")
        }
        XCTAssertTrue(opened[1] === bar.items[1].menu, "編集(E) は同じ NSMenu")
    }

    /// 項目の位置
    func testIndexAtPoint() throws {
        let bar = WindowMenuBarView(menu: mainMenu)
        bar.frame = NSRect(x: 0, y: 0, width: 760, height: 20)
        bar.resizeSubviews(withOldSize: .zero)
        let rect = try XCTUnwrap(bar.rect(ofItem: 4))
        XCTAssertEqual(bar.index(at: NSPoint(x: rect.midX, y: 10)), 4)
        XCTAssertNil(bar.index(at: NSPoint(x: 755, y: 10)), "最後の項目の右は何もない")
    }

    // MARK: - 共通設定

    /// 「メニューバー表示(M)」を外すと全部の窓口から消える、付けると出る
    func testCommonSettingsCheckBox() throws {
        let controller = try untitled()
        XCTAssertNotNil(controller.menuBarView, "既定は表示（Windows 版と同じ）")
        XCTAssertTrue(controller.container.subviews.contains { $0 === controller.menuBarView })

        let store = CommonSettingsTests.FakeStore()
        let settings = try XCTUnwrap(CommonSettingsWindowController(store: store, page: 1))
        defer { settings.cancel(nil) }
        let page = settings.page(1)
        XCTAssertEqual(settings.pageName(1), "ウィンドウ")
        let check = try XCTUnwrap(page.control("IDC_CHECK_DispMENUBAR") as? NSButton)
        XCTAssertEqual(check.title, "メニューバー表示(M)")
        XCTAssertFalse(check.isHidden)
        XCTAssertTrue(check.isEnabled)

        // 本物の設定（CoreCommonSettingsStore の節「Mac」）
        let core = CoreCommonSettingsStore()
        XCTAssertEqual(core.value(section: "Mac", key: "bDispMENUBAR"), "1")
        XCTAssertNil(core.value(section: "Mac", key: "nothing"))
        XCTAssertFalse(core.setValues(["nothing": "1"], section: "Mac"))
        XCTAssertTrue(core.setValues(["bDispMENUBAR": "0"], section: "Mac"))
        XCTAssertFalse(WindowMenuBarSettings.isOn)
        NotificationCenter.default.post(name: EditorTextView.commonSettingsDidChangeNotification, object: nil)
        XCTAssertNil(controller.menuBarView)
        XCTAssertFalse(controller.container.subviews.contains { $0 is WindowMenuBarView })
        XCTAssertTrue(core.setValues(["bDispMENUBAR": "1"], section: "Mac"))
        NotificationCenter.default.post(name: EditorTextView.commonSettingsDidChangeNotification, object: nil)
        XCTAssertNotNil(controller.menuBarView)
    }

    /// 共通設定の窓口：チェックを外して OK → 節「Mac」に 0
    func testCommonSettingsPageStoresValue() throws {
        let store = CommonSettingsTests.FakeStore()
        let settings = try XCTUnwrap(CommonSettingsWindowController(store: store, page: 1))
        let page = settings.page(1)
        XCTAssertTrue(page.isChecked("IDC_CHECK_DispMENUBAR"), "FakeStore にない値は本物から：既定は表示")
        page.setChecked("IDC_CHECK_DispMENUBAR", false)
        settings.ok(nil)
        XCTAssertEqual(store.value(section: "Mac", key: "bDispMENUBAR"), "0")
    }

    // MARK: - 画面（Windows 版と見比べる）

    /// 窓口の画面（$TMPDIR/sakura-dialog-shots/menubar-window.png、menubar-hover.png）。
    /// 自動で確かめる：メニューバーはタイトルバーのすぐ下・ツールバーの上、文字は欠けずに項目の中、背景はツールバーと同じ
    func testScreenshot() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("sakura-dialog-shots")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        print("截图：\(directory.path)")
        let controller = try untitled()
        let window = try XCTUnwrap(controller.window)
        window.setContentSize(NSSize(width: 760, height: 360))
        let bar = try XCTUnwrap(controller.menuBarView)
        bar.reload(from: mainMenu)
        controller.container.arrange()
        controller.updateWindowBars()
        let frameView = try XCTUnwrap(window.contentView?.superview ?? window.contentView)
        func shot(_ name: String) throws -> NSBitmapImageRep {
            frameView.layoutSubtreeIfNeeded()
            frameView.display()
            let rep = try XCTUnwrap(frameView.bitmapImageRepForCachingDisplay(in: frameView.bounds))
            frameView.cacheDisplay(in: frameView.bounds, to: rep)
            try XCTUnwrap(rep.representation(using: .png, properties: [:])).write(to: directory.appendingPathComponent(name + ".png"))
            return rep
        }
        _ = try shot("menubar-window")

        // メニューバーだけの画：文字が項目の中に収まり、項目の外（右の空き）は背景だけ
        let rep = try XCTUnwrap(bar.bitmapImageRepForCachingDisplay(in: bar.bounds))
        bar.cacheDisplay(in: bar.bounds, to: rep)
        let scale = CGFloat(rep.pixelsWide) / bar.bounds.width
        func isInk(_ x: CGFloat, _ y: CGFloat) -> Bool {
            guard let c = rep.colorAt(x: Int(x * scale), y: Int(y * scale))?.usingColorSpace(.sRGB) else { return false }
            let bg = NSColor.windowBackgroundColor.usingColorSpace(.sRGB) ?? .white
            return abs(c.redComponent - bg.redComponent) + abs(c.greenComponent - bg.greenComponent) + abs(c.blueComponent - bg.blueComponent) > 0.3
        }
        for i in bar.items.indices {
            let rect = try XCTUnwrap(bar.rect(ofItem: i))
            // 文字がある（項目の中の真ん中の行に字の色）
            let inkColumns = stride(from: rect.minX, to: rect.maxX, by: 0.5).filter { x in
                stride(from: rect.minY + 3, to: rect.maxY - 3, by: 0.5).contains { isInk(x, $0) }
            }
            XCTAssertFalse(inkColumns.isEmpty, "\(bar.items[i].title) の文字")
            // 文字は左右の余白の内側（隣の項目にはみ出さない）
            if let first = inkColumns.first, let last = inkColumns.last {
                XCTAssertGreaterThanOrEqual(first, rect.minX + 4, bar.items[i].title)
                XCTAssertLessThanOrEqual(last, rect.maxX - 4, bar.items[i].title)
            }
            // 上下の端に字がかからない（縦に切れていない）
            XCTAssertFalse(stride(from: rect.minX, to: rect.maxX, by: 0.5).contains { isInk($0, 0.25) || isInk($0, rect.maxY - 0.25) },
                           "\(bar.items[i].title) 上下")
        }
        let last = try XCTUnwrap(bar.rect(ofItem: bar.items.count - 1))
        XCTAssertFalse(stride(from: last.maxX + 1, to: bar.bounds.width, by: 1).contains { x in
            stride(from: 0, to: bar.bounds.height, by: 1).contains { isInk(x, $0) }
        }, "項目の右は空き")

        // 色：マウスの下・開いている（明るいときは Windows 10 と同じ）
        let hover = WindowMenuBarView.highlightColors(open: false, dark: false)
        XCTAssertEqual(hover.fill.usingColorSpace(.sRGB)?.redComponent ?? 0, 229.0 / 255, accuracy: 0.01)
        let open = WindowMenuBarView.highlightColors(open: true, dark: false)
        XCTAssertEqual(open.fill.usingColorSpace(.sRGB)?.redComponent ?? 0, 204.0 / 255, accuracy: 0.01)
    }
}
