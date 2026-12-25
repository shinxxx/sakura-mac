// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import Carbon.HIToolbox
import EditorBridge
import XCTest

/// 第 8 次全面测试の C（特殊な場合の問題）の確認。補助の関数は FullRetest8Tests.swift
extension FullRetest8Tests {
    // MARK: - C1・C2：「履歴の管理」のチェック

    /// 開いたままほかのファイルを開いても、お気に入りは付けたファイルに付く（前は番号で書いて、別のファイルに移った）
    func testFavoriteCheckStaysOnItsFile() throws {
        for i in 0 ..< 4 { try open("favorite\(i).txt", "\(i)\n").0.addToRecent() }
        let history = HistoryList(kind: .file)
        let paths = documents.map(\.editor.path)
        XCTAssertEqual(paths.map { history.findItem($0) }, [3, 2, 1, 0])
        let dialog = try XCTUnwrap(FavoriteDialog())
        defer {
            for index in 0 ..< history.itemCount { history.setFavorite(false, at: index) }
            dialog.close()
        }
        dialog.selectTab(HistoryKind.file.rawValue)
        dialog.setFavoriteCheck(index: history.findItem(paths[1]), true)
        dialog.selectRows([history.findItem(paths[2])])
        // 開いている間にほかのファイルが履歴に入る：番号が 1 つずれる
        try open("favorite-new.txt", "new\n").0.addToRecent()
        XCTAssertEqual(history.findItem(paths[1]), 3)
        dialog.getData()	// 閉じるとき・App を終わるとき（AppDelegate.applicationWillTerminate。C2）
        let on = (0 ..< history.itemCount).filter { history.isFavorite($0) }.map { (history.itemText($0) as NSString).lastPathComponent }
        XCTAssertEqual(on, ["favorite1.txt"])
        // 作り直しても、選んでいた項目を選んだまま（このあとの「選択項目削除」で別の項目を消さない）
        XCTAssertTrue(dialog.refreshList())
        XCTAssertEqual(dialog.selectedIndexes.map { history.itemText($0) }, [paths[2]])
        XCTAssertFalse(dialog.refreshList(), "変わっていなければ作り直さない")
        // 履歴がいっぱいのとき（1 つ増えると 1 つ消えて、数は同じ）も気づく
        while history.itemCount < history.arrayCount { try open("favorite-more\(history.itemCount).txt", "x\n").0.addToRecent() }
        dialog.refreshList()
        let full = history.itemCount
        dialog.selectRows([history.findItem(paths[2])])
        try open("favorite-last.txt", "last\n").0.addToRecent()
        XCTAssertEqual(history.itemCount, full)
        XCTAssertTrue(dialog.refreshList())
        XCTAssertEqual(dialog.selectedIndexes.map { history.itemText($0) }, [paths[2]])
        XCTAssertFalse(dialog.refreshList())
    }

    // MARK: - C3：大きいファイルの警告で「いいえ」にしたら、指定した文字コードを残さない

    func testEncodingIsForgottenAfterRefusingALargeFile() throws {
        let saved = SakuraDocument.askOpenLargeFile
        defer { SakuraDocument.askOpenLargeFile = saved }
        var asked = 0, answer = false
        SakuraDocument.askOpenLargeFile = { _ in asked += 1; return answer }
        try withCommon(["bAlertIfLargeFile": "1", "nAlertFileSize": "0"]) {
            let url = try write("large.txt", "日本語のテキスト\n"), key = SakuraDocument.encodingKey(url)
            let controller = (NSDocumentController.shared as? SakuraDocumentController) ?? SakuraDocumentController()
            SakuraDocument.requestedEncodings[key] = 0
            SakuraDocument.requestedViewModes.insert(key)
            var done = false
            controller.openDocument(withContentsOf: url, display: false) { document, _, _ in XCTAssertNil(document); done = true }
            XCTAssertTrue(waitUntil { done })
            XCTAssertEqual(asked, 1)
            XCTAssertNil(SakuraDocument.requestedEncodings[key])
            XCTAssertFalse(SakuraDocument.requestedViewModes.contains(key))
            // 同じ窓口に読むとき（閉じて開く・宏 FileOpen）も
            let (document, view) = try open("current.txt", "x\n")
            SakuraDocument.requestedEncodings[key] = 0
            document.replace(with: url)
            XCTAssertEqual(asked, 2)
            XCTAssertNil(SakuraDocument.requestedEncodings[key])
            XCTAssertEqual(view.document.text, "x\n", "「いいえ」なら前の文書のまま")
            answer = true
            document.replace(with: url)
            XCTAssertEqual(view.document.text, "日本語のテキスト\n")
        }
    }

    // MARK: - C4：「閉じて開く」の「開く」が出ている間に窓口が閉じられた

    func testCloseAndOpenAfterTheWindowWasClosed() throws {
        let saved = SakuraDocument.openInNewWindow
        defer { SakuraDocument.openInNewWindow = saved }
        var opened: [String] = []
        SakuraDocument.openInNewWindow = { opened.append($0.lastPathComponent) }
        let first = try write("next1.txt", "1\n"), second = try write("next2.txt", "2\n")
        let (document, view) = try open("closing.txt", "before\n")
        document.closeAndOpenChosen([first, second], confirmed: document.editor.changeCount)
        XCTAssertEqual(view.document.text, "1\n", "窓口があれば、1 つ目は同じ窓口に")
        XCTAssertEqual(opened, ["next2.txt"], "残りは新しい窓口に")
        opened = []
        let confirmed = document.editor.changeCount
        document.close()
        documents.removeAll { $0 === document }
        document.closeAndOpenChosen([first, second], confirmed: confirmed)
        XCTAssertEqual(opened, ["next1.txt", "next2.txt"], "窓口がなければ、全部新しい窓口に")
    }

    // MARK: - C5：Grep の途中の「保存して閉じる」

    func testSaveAndCloseDuringGrep() throws {
        let (document, view) = try open("grepping.txt", "a\n")
        document.grepRunner = GrepRunner(view: view, options: GrepOptions(), sources: [])
        document.saveAndClose(nil)
        XCTAssertEqual(messages, ["Grepの処理中です。"])
        XCTAssertFalse(document.windowControllers.isEmpty, "閉じない")
        document.grepRunner = nil
    }

    // MARK: - C6：印刷のパネルに用紙の大きさ・向きを出さない

    func testPrintPanelHasNoPaperOptions() throws {
        let saved = PrintPreviewController.runPrintOperation
        defer { PrintPreviewController.runPrintOperation = saved }
        var options: NSPrintPanel.Options?
        PrintPreviewController.runPrintOperation = { operation, _, completion in
            options = operation.printPanel.options
            completion(false)
        }
        let (document, _) = try open("print.txt", lines(20))
        try openPreview(document).print()
        let shown = try XCTUnwrap(options)
        XCTAssertFalse(shown.contains(.showsPaperSize))
        XCTAssertFalse(shown.contains(.showsOrientation))
        XCTAssertTrue(shown.contains([.showsCopies, .showsPageRange, .showsPreview]))
    }

    // MARK: - C7：日付の書式の年号

    func testEraInDateFormat() throws {
        let date = try XCTUnwrap(DateComponents(calendar: Calendar(identifier: .gregorian), year: 2026, month: 12, day: 25).date)
        XCTAssertEqual(WindowsDateFormat.date(date, type: 1, format: "ggyy'年'M'月'"), "西暦26年12月", "年は西暦なので、年号も西暦")
        XCTAssertEqual(WindowsDateFormat.date(date, type: 1, format: "g"), "西暦")
    }

    // MARK: - C8：タイトルバー・タブの書式

    func testCustomCaptionFormats() throws {
        let saved = EditorWindowController.isActiveForCaption
        defer { EditorWindowController.isActiveForCaption = saved }
        var active = true
        EditorWindowController.isActiveForCaption = { _ in active }
        let (document, view) = try open("caption.txt", "abc\n")
        let controller = try XCTUnwrap(document.editorWindowController), window = try XCTUnwrap(controller.window)
        XCTAssertEqual(window.title, "caption.txt")
        XCTAssertEqual(controller.tabTitle, "caption.txt")
        let subtitle = window.subtitle
        XCTAssertTrue(subtitle.contains("UTF-8"), subtitle)
        try withCommon(["szWinCaptionActive": "前 $f${U?(更新)$}", "szWinCaptionInactive": "後ろ $f", "szTabWndCaption": "<$f>${U?*$}"]) {
            controller.captionMayHaveChanged(settings: true)
            XCTAssertEqual(window.title, "前 caption.txt")
            XCTAssertEqual(window.subtitle, "", "出すものは全部書式で決める")
            XCTAssertEqual(controller.tabTitle, "<caption.txt>")
            type(view, "x")
            XCTAssertEqual(window.title, "前 caption.txt(更新)")
            XCTAssertEqual(controller.tabTitle, "<caption.txt>*")
            active = false
            NotificationCenter.default.post(name: NSWindow.didResignMainNotification, object: window)
            XCTAssertEqual(window.title, "後ろ caption.txt", "後ろに回った")
            active = true
            NotificationCenter.default.post(name: NSWindow.didBecomeMainNotification, object: window)
            XCTAssertEqual(window.title, "前 caption.txt(更新)")
            view.undo(nil)
            XCTAssertEqual(window.title, "前 caption.txt")
        }
        controller.captionMayHaveChanged(settings: true)
        XCTAssertEqual(window.title, "caption.txt", "既定の書式に戻した")
        XCTAssertEqual(window.subtitle, subtitle)
        // 書式の結果が空なら、タブは「(無題)」（原版 CTabWnd::GetTabName）
        withCommon(["szTabWndCaption": "${U?*$}"]) {
            controller.captionMayHaveChanged(settings: true)
            XCTAssertEqual(controller.tabTitle, "(無題)")
        }
        controller.captionMayHaveChanged(settings: true)
    }

    /// 既定の書式のままなら、どの言語でも Mac 版の表示（ファイル名とサブタイトル）のまま
    func testDefaultCaptionFormatsInEveryLanguage() {
        func check(_ language: String) {
            for format in CaptionFormat.allCases { XCTAssertNil(format.custom, "\(language)：\(format)：\(format.custom ?? "")") }
        }
        check("ja")
        for language in LocalizationTests.languages { LocalizationTests.inLanguage(language) { check(language) } }
        check("ja に戻した")
    }

    // MARK: - C9：タブのフォント・タイプ別フォント

    func testTabFontSetting() throws {
        XCTAssertEqual(TabBarView.font, TabBarView.defaultFont, "既定のまま")
        let small = TabBarView.itemHeight
        let logFont = "-19,0,0,0,700,0,0,0,128,3,2,1,49"
        withCommon(["bDispTabWnd": "1", "lfTabFaceName": "Menlo", "lfTabFontPs": "140", "lfTabFont": logFont]) {
            XCTAssertEqual(TabBarView.font.familyName, "Menlo")
            XCTAssertEqual(TabBarView.font.pointSize, 14)
            XCTAssertTrue(TabBarView.font.fontDescriptor.symbolicTraits.contains(.bold))
            XCTAssertGreaterThan(TabBarView.itemHeight, small, "タブの高さは文字に合わせる")
        }
        XCTAssertEqual(TabBarView.font, TabBarView.defaultFont)
    }

    /// タイプ別設定『スクリーン』の「タイプ別フォント」：そのタイプの文書だけ、どのペインも
    func testTypeFontIsUsedOnScreen() throws {
        let (document, view) = try open("typefont.txt", lines(200, "alpha 全角 bravo"))
        let (_, other) = try open("typefont.cpp", lines(50))
        XCTAssertNotEqual(document.editor.typeIndex, other.document.typeIndex)
        let controller = try XCTUnwrap(document.editorWindowController)
        let section = "Types(\(document.editor.typeIndex))", keys = ["bUseTypeFont", "nPointSize", "lf", "lfFaceName"]
        let saved = keys.reduce(into: [String: String]()) { $0[$1] = EditorCore.commonSetting(section: section, key: $1) ?? "" }
        func post() {
            NotificationCenter.default.post(name: TypeSettingsWindowController.didChangeNotification, object: nil, userInfo: ["index": document.editor.typeIndex])
        }
        defer { EditorCore.setCommonSettings(saved, section: section); post() }
        let before = (font: view.font, width: view.charWidth, height: view.lineHeight), otherBefore = (other.font, other.charWidth)
        controller.toggleSplit(EditorTextView.splitVCode); spin(0.05)
        view.setCaret(pos(100, 3)); view.scrollRow(toTop: 90)
        view.setSelection(from: pos(100, 3), to: pos(102, 5))
        let unit = view.layoutUnit, top = view.topVisibleRow

        view.macroSetFontSize(240, shift: 0, mode: 1)	// 宏 SetFontSize(240, 0, 1)：タイプ別フォントを使う
        XCTAssertEqual(EditorCore.commonSetting(section: section, key: "bUseTypeFont"), "1")
        for pane in controller.panes {
            XCTAssertEqual(pane.font.pointSize, 24, "どのペインも")
            XCTAssertEqual(pane.font.familyName, before.font.familyName)
        }
        XCTAssertGreaterThan(view.charWidth, before.width)
        XCTAssertGreaterThan(view.lineHeight, before.height)
        XCTAssertEqual(selected(view), "101 alpha 全角 bravo\nrow102 alpha 全角 bravo\nrow10", "選択はそのまま")
        XCTAssertEqual(view.topVisibleRow, top, "見えている所もそのまま")
        XCTAssertEqual(other.font, otherBefore.0, "ほかのタイプの文書は変わらない")
        XCTAssertEqual(other.charWidth, otherBefore.1)
        XCTAssertNotEqual(view.layoutUnit, 0)
        // 字の位置は大きい字の幅で並んでいる（半角 1 字 = 1 単位、全角 2 単位）
        let x = { (column: Int) in view.document.layoutPosition(of: self.pos(100, column)).x }
        XCTAssertEqual(x(1) - x(0), view.layoutUnit)
        XCTAssertEqual(x(14) - x(13), view.layoutUnit * 2, "全角（\(view.document.line(at: 100, withEol: false))）")
        XCTAssertEqual(other.document.layoutPosition(of: pos(3, 1)).x - other.document.layoutPosition(of: pos(3, 0)).x, unit, "ほかの文書の排版も変わらない")

        // 名前を選んだフォント、太字
        EditorCore.setCommonSettings(["lfFaceName": "Courier New", "nPointSize": "180", "lf": "-24,0,0,0,700,0,0,0,128,3,2,1,49"], section: section); post()
        for pane in controller.panes {
            XCTAssertEqual(pane.font.familyName, "Courier New")
            XCTAssertEqual(pane.font.pointSize, 18)
            XCTAssertTrue(pane.font.fontDescriptor.symbolicTraits.contains(.bold))
        }
        // この Mac にないフォント（Windows の設定を読み込んだ等）は大きさだけ
        EditorCore.setCommonSettings(["lfFaceName": "ＭＳ ゴシック", "nPointSize": "160", "lf": "-21,0,0,0,400,0,0,0,128,3,2,1,49"], section: section); post()
        XCTAssertEqual(view.font.pointSize, 16)
        XCTAssertEqual(view.font.familyName, before.font.familyName)
        // 名前を付けて保存でタイプが変わったら、新しいタイプのフォント
        let done = expectation(description: "保存")
        document.save(to: workDir.appendingPathComponent("typefont-new.cpp"), ofType: "public.plain-text", for: .saveAsOperation) { error in
            XCTAssertNil(error); done.fulfill()
        }
        wait(for: [done], timeout: 10)
        XCTAssertEqual(document.editor.typeIndex, other.document.typeIndex)
        for index in controller.splitState.visiblePanes { XCTAssertEqual(controller.panes[index].font, before.font, "C/C++ は共通のフォント（ペイン \(index)）") }
        controller.toggleSplit(EditorTextView.splitVHCode); spin(0.05)	// 隠れていたペインも、出すときに新しいフォントになる
        XCTAssertEqual(controller.splitState.visiblePanes.count, 4)
        for pane in controller.panes { XCTAssertEqual(pane.font, before.font) }
        XCTAssertEqual(view.charWidth, before.width)
    }

    // MARK: - C10：最上位に直接置いた機能

    func testTopLevelCommandsInMainMenu() throws {
        let editor = try XCTUnwrap(EditorCommandSettingsEditor())
        let saved = editor.iniValues(section: "MainMenu")
        defer { XCTAssertTrue(EditorCore.setCommonSettings(saved, section: "MainMenu")) }
        // 上書き保存（機能）・ウィンドウ一覧・最近使ったファイル（特別機能）を最上位に
        let entries = editor.mainMenuEntries
        let command = EditorMainMenuEntry(level: 0, isNode: false, code: 30103, name: "", accessKey: "Q")
        let windows = EditorMainMenuEntry(level: 0, isNode: false, code: CustomMenus.Special.windowList, name: "", accessKey: "")
        let recent = EditorMainMenuEntry(level: 0, isNode: false, code: CustomMenus.Special.recentFiles, name: "", accessKey: "")
        XCTAssertTrue(editor.setMainMenu([command] + entries + [windows, recent], keyParentheses: true))
        XCTAssertTrue(EditorCore.setCommonSettings(editor.iniValues(section: "MainMenu"), section: "MainMenu"))
        let menu = MainMenuBuilder.build(installingAppMenus: false)
        let first = try XCTUnwrap(menu.items.dropFirst().first)	// App メニューの次
        XCTAssertEqual(first.tag, 30103)
        XCTAssertEqual(first.submenu?.items.map(\.tag), [30103], "macOS のメニューバーでは、その機能だけの子菜单")
        XCTAssertEqual(first.submenu?.items.first?.action, CommandTable.selector(for: 30103))
        XCTAssertFalse(first.submenu?.title.isEmpty ?? true)
        for code in [CustomMenus.Special.windowList, CustomMenus.Special.recentFiles] {
            XCTAssertNotNil(menu.items.first { $0.tag == code }?.submenu, "\(code)")
        }
        // 窓口の中のメニューバー：原版と同じく、押すとすぐ実行する
        let bar = WindowMenuBarView(menu: menu)
        XCTAssertEqual(bar.items.count, menu.items.count - 1)
        XCTAssertTrue(bar.items[0].title.hasSuffix("(Q)"), bar.items[0].title)
        var performed: [Int] = [], opened: [NSMenu] = []
        WindowMenuBarView.performForTesting = { performed.append($0.tag) }
        WindowMenuBarView.popUpForTesting = { menu, _, _ in opened.append(menu) }
        defer { WindowMenuBarView.performForTesting = nil; WindowMenuBarView.popUpForTesting = nil }
        bar.frame = NSRect(x: 0, y: 0, width: 1200, height: 20)
        bar.layoutSubtreeIfNeeded()
        bar.openMenu(at: 0)
        XCTAssertEqual(performed, [30103])
        XCTAssertTrue(opened.isEmpty)
        bar.openMenu(at: 1)
        XCTAssertEqual(opened.count, 1, "ほかはメニューが開く")
        XCTAssertEqual(performed, [30103])
        let children = bar.accessibilityChildren() as? [NSView] ?? []
        XCTAssertEqual(children.prefix(2).map { $0.accessibilityRole() }, [.button, .menuButton])
    }

    // MARK: - C11：「常に手前に表示」は同じグループの窓口だけ

    func testTopMostOnlyInTheSameGroup() throws {
        try withCommon(["bDispTabWnd": "1", "bDispTabWndMultiWin": "0"]) {
            let controllers = try (0 ..< 4).map { try XCTUnwrap(open("top\($0).txt", "\($0)\n").0.editorWindowController) }
            TabGroup.resetGroups()
            TabGroup.model.separate(ObjectIdentifier(controllers[3]))
            defer { controllers.forEach { $0.window?.level = .normal } }
            controllers[0].setTopMost(1)
            XCTAssertEqual(controllers.map { $0.window?.level == .floating }, [true, true, true, false])
            controllers[3].setTopMost(1)
            controllers[1].setTopMost(2)
            XCTAssertEqual(controllers.map { $0.window?.level == .floating }, [false, false, false, true])
        }
    }

    // MARK: - C12：背景画像は画素の大きさ

    func testBackgroundImageIsDrawnInPixels() throws {
        func image(_ dpi: Double, orientation: Int? = nil) throws -> URL {
            let context = try XCTUnwrap(CGContext(data: nil, width: 60, height: 40, bitsPerComponent: 8, bytesPerRow: 0,
                                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
            context.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1)); context.fill(CGRect(x: 0, y: 0, width: 60, height: 40))
            let url = workDir.appendingPathComponent("back-\(Int(dpi))-\(orientation ?? 1).jpg")
            let destination = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, "public.jpeg" as CFString, 1, nil))
            var properties: [CFString: Any] = [kCGImagePropertyDPIWidth: dpi, kCGImagePropertyDPIHeight: dpi]
            if let orientation { properties[kCGImagePropertyOrientation] = orientation }
            CGImageDestinationAddImage(destination, try XCTUnwrap(context.makeImage()), properties as CFDictionary)
            XCTAssertTrue(CGImageDestinationFinalize(destination))
            return url
        }
        for dpi in [72.0, 96, 300, 36] {
            XCTAssertEqual(EditorTextView.backgroundImage(try image(dpi).path)?.size, NSSize(width: 60, height: 40), "\(dpi) dpi")
        }
        // 横に回してある写真（EXIF の向き）：回した後の大きさ
        XCTAssertEqual(EditorTextView.backgroundImage(try image(300, orientation: 6).path)?.size, NSSize(width: 40, height: 60))
    }

    // MARK: - C13：タグジャンプバックは今使っているペイン

    func testTagJumpBackMovesTheActivePane() throws {
        let (document, first) = try open("back.txt", lines(100))
        let controller = try XCTUnwrap(document.editorWindowController)
        controller.toggleSplit(EditorTextView.splitVCode); spin(0.05)
        let second = controller.panes[2]
        TagJumpStack.entries = [TagJumpStack.Entry(view: first, position: pos(40, 3))]
        defer { TagJumpStack.entries = [] }
        first.setCaret(pos(5, 0))
        controller.setActivePane(2, focus: true)
        second.setCaret(pos(80, 0))
        second.tagJumpBack(nil)
        XCTAssertTrue(same(second.caret, pos(40, 3)), "\(second.caret)")
        XCTAssertTrue(same(first.caret, pos(5, 0)), "もう一つのペインは動かない")
        // ジャンプしたペインがもう見えなくても（分割をやめた）、その窓口で戻る
        TagJumpStack.entries = [TagJumpStack.Entry(view: second, position: pos(60, 1))]
        controller.setActivePane(0, focus: true)
        controller.toggleSplit(EditorTextView.splitVCode); spin(0.05)
        first.tagJumpBack(nil)
        XCTAssertTrue(same(first.caret, pos(60, 1)), "\(first.caret)")
    }

    // MARK: - C14：宏 FileOpen のビューモード・既定のファイル名

    func testFileOpenInViewMode() throws {
        let url = try write("view.txt", "read me\n")
        // 同じ窓口に読む
        let (document, view) = try open("empty.txt", "")
        document.macroLoad(url, charset: 99, viewMode: true)
        XCTAssertEqual(view.document.text, "read me\n")
        XCTAssertTrue(view.document.viewMode)
        document.close(); documents.removeAll { $0 === document }
        // 新しい窓口に開く
        SakuraDocument.requestedViewModes.insert(SakuraDocument.encodingKey(url))
        let (_, second) = try open(url)
        XCTAssertTrue(second.document.viewMode)
        SakuraDocument.clearRequests(SakuraDocument.encodingKey(url))
        let (_, third) = try open("normal.txt", "x\n")
        XCTAssertFalse(third.document.viewMode)
        // ダイアログの最初の場所（4 つ目の引数）
        XCTAssertEqual(MacroHost.defaultOpenLocation(url.path)?.path, url.path)
        XCTAssertEqual(MacroHost.defaultOpenLocation(workDir.path)?.path, workDir.path)
        XCTAssertEqual(MacroHost.defaultOpenLocation(workDir.appendingPathComponent("none.txt").path)?.path, workDir.path)
        XCTAssertNil(MacroHost.defaultOpenLocation("/no/such/folder/a.txt"))
        XCTAssertNil(MacroHost.defaultOpenLocation(""))
    }

    // MARK: - C15：長いパス

    /// 260 字以上のパスでも「ウィンドウ」メニューに名前が出る（前は「(無題)」だった）
    func testLongPathInWindowList() throws {
        var folder = workDir!
        while folder.path.utf16.count < 270 { folder.appendPathComponent(String(repeating: "長い名前のフォルダー", count: 4)) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("long-path.txt")
        try Data("x\n".utf8).write(to: url)
        let (document, view) = try open(url)
        XCTAssertGreaterThan(view.document.path.utf16.count, 260)
        let label = WindowListMenu.label(try XCTUnwrap(document.editorWindowController), index: 0)
        XCTAssertTrue(label.contains("long-path.txt"), label)
        XCTAssertFalse(label.contains("無題"), label)
    }

    // MARK: - C16：窓口を画面の中に戻す

    func testWindowIsPulledBackIntoTheWorkArea() throws {
        let work = NSRect(x: 0, y: 60, width: 1000, height: 700)
        func adjusted(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) -> NSRect {
            WindowArrange.adjustedInWorkArea(NSRect(x: x, y: y, width: width, height: height), work: work)
        }
        XCTAssertEqual(adjusted(100, 100, 400, 300), NSRect(x: 100, y: 100, width: 400, height: 300), "中にあれば動かさない")
        XCTAssertEqual(adjusted(99999, 100, 400, 300), NSRect(x: 600, y: 100, width: 400, height: 300), "右")
        XCTAssertEqual(adjusted(-500, 100, 400, 300), NSRect(x: 0, y: 100, width: 400, height: 300), "左")
        XCTAssertEqual(adjusted(100, -900, 400, 300), NSRect(x: 100, y: 60, width: 400, height: 300), "下")
        XCTAssertEqual(adjusted(100, 5000, 400, 300), NSRect(x: 100, y: 460, width: 400, height: 300), "上")
        XCTAssertEqual(adjusted(-50, 0, 3000, 2000), work, "大きすぎれば縮める")
        // いちばん多く掛かっている画面、どこにも掛かっていなければ近い画面
        let screens = [(frame: NSRect(x: 0, y: 0, width: 1000, height: 800), visible: work),
                       (frame: NSRect(x: 1000, y: 0, width: 800, height: 600), visible: NSRect(x: 1000, y: 0, width: 800, height: 580))]
        XCTAssertEqual(WindowArrange.nearestWorkArea(to: NSRect(x: 900, y: 100, width: 300, height: 300), screens: screens), screens[1].visible)
        XCTAssertEqual(WindowArrange.nearestWorkArea(to: NSRect(x: 100, y: 100, width: 300, height: 300), screens: screens), screens[0].visible)
        XCTAssertEqual(WindowArrange.nearestWorkArea(to: NSRect(x: 99999, y: 100, width: 300, height: 300), screens: screens), screens[1].visible)
        XCTAssertEqual(WindowArrange.nearestWorkArea(to: NSRect(x: -5000, y: 100, width: 300, height: 300), screens: screens), screens[0].visible)
    }

    // MARK: - C17：タブの閉じるボタンの「自動表示」

    func testTabCloseButtonAppearsOnlyUnderTheMouse() throws {
        for (setting, expected) in [(0, [false, false, false, false]), (1, [true, true, true, true]), (2, [false, true, false, true])] {
            var settings = TabBarView.Settings()
            settings.closeButton = setting
            let bar = TabBarView(settings: settings)
            let shown = [(true, false), (true, true), (false, false), (false, true)].map { bar.showsCloseButton(selected: $0.0, hover: $0.1) }
            XCTAssertEqual(shown, expected, "閉じるボタン \(setting)（選択中、選択中でマウスの下、ほか、ほかでマウスの下）")
        }
    }

    // MARK: - C18：中国語・英語の訳

    func testCorrectedTranslations() {
        // App の文字（ヘルプの窓口の「< 戻る」：印刷プレビューの「戻る」（Close）の訳になっていた）
        LocalizationTests.inLanguage("en") { XCTAssertEqual(L10n.tr("戻る", comment: ""), "Back") }
        LocalizationTests.inLanguage("zh-Hans") { XCTAssertEqual(L10n.tr("戻る", comment: ""), "后退") }
        // 原版の訳の間違いを直した所：対話框の文字と、核心库の文字（核心库の全部は MacL10nTest）
        func texts(_ language: String, _ resource: String, _ dialog: String) -> [String] {
            var result: [String] = []
            LocalizationTests.inLanguage(language) {
                let dialogs = PropDialogs.load(resource)
                let page = dialogs?.dialog(dialog) ?? dialogs?.pages.first { $0.dialog == dialog }
                result = page?.controls.compactMap(\.text) ?? []
            }
            return result
        }
        let expected: [(resource: String, dialog: String, language: String, good: String, bad: String)] = [
            ("GrepDialogs", "IDD_GREP", "zh-Hans", "代码页(P)", "复制结果"),
            ("OutlineDialogs", "IDD_FUNCLIST", "zh-Hans", "忽略空行(B)", "标记空行"),
            ("OutlineDialogs", "IDD_FUNCLIST", "en", "Ignore Blank Lines", "Mark Blank Lines"),
            ("CommonSettingsDialogs", "IDD_PROP_WIN", "zh-Hans", "每组的按钮数(G)", "\0"),
        ]
        for item in expected {
            let shown = texts(item.language, item.resource, item.dialog)
            XCTAssertTrue(shown.contains(item.good), "\(item)：\(shown)")
            XCTAssertFalse(shown.contains { $0.contains(item.bad) }, "\(item)：\(shown)")
        }
        LocalizationTests.inLanguage("zh-Hans") {
            XCTAssertEqual(PropDialogs.load("CommonSettingsDialogs")?.pages.first { $0.dialog == "IDD_PROP_KEYBIND" }?.title, "按键分配")
        }
    }

    // MARK: - C19：違うプロファイルで起動する App に名前を渡す

    func testProfileHandoff() throws {
        XCTAssertNil(ProfileHandoff.take(), "ふつうの起動：何もない")
        for name in ["Work8", "日本語の名前", ""] {	// 空は (default)
            ProfileHandoff.write(name)
            XCTAssertEqual(ProfileHandoff.take(), name)
            XCTAssertNil(ProfileHandoff.take(), "使うのは 1 回だけ")
        }
        // 起動に失敗して残っていたもの：後のふつうの起動では使わない
        ProfileHandoff.write("Work8")
        XCTAssertNil(ProfileHandoff.take(now: Date().addingTimeInterval(ProfileHandoff.lifetime + 5)))
        XCTAssertFalse(FileManager.default.fileExists(atPath: ProfileHandoff.file.path))
    }

    // MARK: - C21：窓口の高さを変えたら、ミニマップの「見えている範囲」も変わる

    func testMiniMapRangeFollowsTheWindowHeight() throws {
        try withCommon(["bDispMiniMap": "1"]) {
            MiniMapSettings.forget()
            defer { MiniMapSettings.forget() }
            let (document, view) = try open("map.txt", lines(400))
            let controller = try XCTUnwrap(document.editorWindowController), window = try XCTUnwrap(controller.window)
            window.setFrame(NSRect(x: 100, y: 100, width: 800, height: 500), display: true)
            window.contentView?.layoutSubtreeIfNeeded()
            NotificationCenter.default.post(name: WindowBarSettings.didChangeNotification, object: nil)
            let map = try XCTUnwrap(controller.paneArea.miniMap?.mapView)
            map.displayIfNeeded(); spin(0.05)
            func range() -> Range<Int> { map.renderer.miniMapPageRows?() ?? 0 ..< 0 }
            for height in [700, 420] {
                let before = range()
                map.displayIfNeeded()
                XCTAssertFalse(map.needsDisplay)
                window.setFrame(NSRect(x: 100, y: 100, width: 800, height: CGFloat(height)), display: false)
                window.contentView?.layoutSubtreeIfNeeded()
                XCTAssertNotEqual(range(), before, "高さ \(height)")
                XCTAssertEqual(range().count, Int((view.visibleRect.height / view.lineHeight).rounded(.up)), accuracy: 1, "高さ \(height)")
                XCTAssertTrue(map.needsDisplay, "高さ \(height)：描き直す")
            }
        }
    }

    // MARK: - C22：保存したら、変更行の行番号を普通に戻す

    func testLineNumbersAreRedrawnAfterSaving() throws {
        let (document, view) = try open("modified.txt", lines(30))
        let controller = try XCTUnwrap(document.editorWindowController)
        controller.toggleSplit(EditorTextView.splitVCode); spin(0.05)
        view.setCaret(pos(2, 0)); type(view, "x")
        let panes = controller.splitState.visiblePanes.map { controller.panes[$0] }
        XCTAssertEqual(panes.count, 2)
        spin(0.05)
        XCTAssertTrue(view.document.isLineModified(2))
        let before = panes.map(\.fullInvalidationCount)
        let done = expectation(description: "保存")
        document.save(to: try XCTUnwrap(document.fileURL), ofType: "public.plain-text", for: .saveOperation) { error in
            XCTAssertNil(error)
            for (pane, count) in zip(panes, before) { XCTAssertGreaterThan(pane.fullInvalidationCount, count, "どのペインも描き直す") }
            done.fulfill()
        }
        wait(for: [done], timeout: 10)
        XCTAssertFalse(view.document.isLineModified(2))
    }

    // MARK: - C23・C24・CSV のカンマ：記号の描き方

    private func rgb(_ pixel: UInt32) -> UInt32 { (pixel & 0xFF) << 16 | (pixel & 0xFF00) | (pixel >> 16 & 0xFF) }

    /// 行 row の桁 column から width 桁の四角
    private func cell(_ view: EditorTextView, _ row: Int, _ column: Int, _ width: Int = 1) -> NSRect {
        NSRect(x: view.textOriginX + CGFloat(column) * view.charWidth, y: view.lineTop(row), width: CGFloat(width) * view.charWidth, height: view.lineHeight)
    }

    /// 四角の中に color の点がいくつあるか（字の縁はぼけるので、線・塗った所・字の芯だけ数える）
    private func count(_ view: EditorTextView, _ rect: NSRect, _ color: UInt32) throws -> Int {
        try picture(view, rect).joined().filter { rgb($0) == color }.count
    }

    /// 色を順に変えて body をする。values は「C[…]」の値（文字色・背景色は BBGGRR）
    private func withColors(_ view: EditorTextView, _ colors: [String: String], _ body: () throws -> Void) rethrows {
        let overrides = colors.map { TypeColorOverride(document: view.document, name: $0.key, value: $0.value) }
        view.typeSettingsReloaded(keepSelection: true)
        defer { for item in overrides.reversed() { item.restore(view.document) }; view.typeSettingsReloaded(keepSelection: true) }
        try body()
    }

    func testControlCodesAreDrawn() throws {
        let codes: [UInt16] = [0x01, 0x07, 0x0C, 0x1B, 0x7F]
        let text = codes.map { "a" + String(UnicodeScalar(UInt8($0))) + "b" }.joined(separator: "\n") + "\n"
        let (_, view) = try open("control.txt", text)
        view.window?.makeFirstResponder(nil)
        XCTAssertEqual(view.document.text, text)
        let background = "fffbf0"	// 普通の文字の背景（BBGGRR）
        try withColors(view, ["CTL": "1,0,0000ff,\(background),0", "TXT": "1,0,000000,\(background),0"]) {
            for row in codes.indices {
                let red = try picture(view, cell(view, row, 1)).joined().filter { rgb($0) >> 16 > 0xD0 && rgb($0) & 0xFF < 0x80 }.count
                XCTAssertGreaterThan(red, 0, "U+\(String(codes[row], radix: 16))：「･」が見える")
                XCTAssertEqual(try count(view, cell(view, row, 0), 0xFF0000), 0)
            }
        }
        try withColors(view, ["CTL": "1,0,0000ff,00ffff,1"]) {	// 黄色の背景・下線
            for row in codes.indices {
                XCTAssertGreaterThan(try count(view, cell(view, row, 1), 0xFFFF00), Int(view.charWidth * view.lineHeight) / 2, "背景")
                XCTAssertGreaterThanOrEqual(try count(view, cell(view, row, 1), 0xFF0000), Int(view.charWidth), "下線")
            }
        }
        try withColors(view, ["CTL": "0,0,0000ff,00ffff,1"]) {	// 「表示」がオフ
            for row in codes.indices {
                XCTAssertEqual(try count(view, cell(view, row, 1), 0xFF0000) + count(view, cell(view, row, 1), 0xFFFF00), 0)
            }
        }
    }

    /// タイプ別設定の値を変えて body をする（終わったら戻す）
    func withType(_ view: EditorTextView, _ values: [String: String], _ body: () throws -> Void) rethrows {
        let document = view.document, section = "Types(\(document.typeIndex))"
        let saved = values.keys.map { ($0, EditorCore.commonSetting(section: section, key: $0) ?? "") }
        func apply(_ values: [(String, String)]) {
            for (key, value) in values { XCTAssertTrue(EditorCore.setCommonSetting(value, section: section, key: key), key) }
            _ = document.applyTypeSettingChange(document.typeIndex)
            view.typeSettingsReloaded(keepSelection: true)
        }
        apply(values.map { ($0.key, $0.value) })
        defer { apply(saved) }
        try body()
    }

    /// CSV モードのカンマは TAB 記号の色（原版 CFigure_Comma）。ふつうと TSV では文字の色
    func testCommaInCsvMode() throws {
        let (_, view) = try open("comma.txt", "a,b\n")
        view.window?.makeFirstResponder(nil)
        let ints = try XCTUnwrap(EditorCore.commonSetting(section: "Types(\(view.document.typeIndex))", key: "nInts")).split(separator: ",").map(String.init)
        func mode(_ mode: Int) -> [String: String] {
            var ints = ints
            ints[11] = String(mode)	// m_nTsvMode
            return ["nInts": ints.joined(separator: ",")]
        }
        for (value, shown, yellow) in [(0, true, false), (1, true, false), (2, true, true), (2, false, false)] {
            try withType(view, mode(value)) {
                try withColors(view, ["TAB": "\(shown ? 1 : 0),0,0000ff,00ffff,0"]) {
                    let area = try count(view, cell(view, 0, 1), 0xFFFF00)
                    XCTAssertEqual(area > Int(view.charWidth * view.lineHeight) / 2, yellow, "モード \(value)・TAB の表示 \(shown)：背景 \(area)")
                    XCTAssertEqual(try count(view, cell(view, 0, 0), 0xFFFF00), 0)
                    // CSV モードではカンマの幅が次の列までになるので、b の位置は排版から
                    let b = Int((CGFloat(view.document.layoutPosition(of: pos(0, 2)).x) / view.charWidth).rounded())
                    XCTAssertEqual(b > 2, value == 2, "b は \(b) 桁目")
                    XCTAssertEqual(try count(view, cell(view, 0, b), 0xFFFF00), 0)
                }
            }
        }
    }

    // MARK: - C25：タイプ別設定を変えたら、正規表現キーワードの色も変わる

    func testRegexKeywordsChangeAfterTheTypeSettings() throws {
        let (_, view) = try open("regex-key.txt", "abc xyz\n")
        view.window?.makeFirstResponder(nil)
        try withColors(view, ["RK1": "1,0,0000ff,00ffff,0"]) {
            for (regex, column) in [("/abc/k", 0), ("/x.z/k", 4), ("/abc/k", 0)] {
                try withType(view, ["bUseRegexKeyword": "1", "RxKey[000]": "RK1,\(regex)"]) {
                    for start in [0, 4] {
                        XCTAssertEqual(try count(view, cell(view, 0, start, 3), 0xFFFF00) > Int(view.charWidth * view.lineHeight), start == column, "\(regex)：\(start) 桁目")
                    }
                }
            }
        }
    }

    /// 空白・改行・折り返し・[EOF] の記号の背景色・太字・下線
    func testMarkColorsBoldAndUnderline() throws {
        let (_, view) = try open("marks8.txt", "a\tb c\u{3000}d\nx\n")
        view.window?.makeFirstResponder(nil)
        let tab = view.document.viewSettings.tabColumns
        // 0 a、1〜 TAB、tab b、tab+1 空白、tab+2 c、tab+3 全角空白（2 桁）、tab+5 d、tab+6 改行
        let places: [(name: String, rect: NSRect)] = [
            ("TAB", cell(view, 0, 1, tab - 1)), ("SPC", cell(view, 0, tab + 1)), ("ZEN", cell(view, 0, tab + 3, 2)), ("EOL", cell(view, 0, tab + 6)),
            ("EOF", cell(view, 2, 0, 5)),
        ]
        for (name, rect) in places {
            let area = Int(rect.width * rect.height)
            var plain = 0
            try withColors(view, [name: "1,0,0000ff,00ffff,0"]) {
                XCTAssertGreaterThan(try count(view, rect, 0xFFFF00), area / 3, "\(name)：背景色")
                plain = try picture(view, rect).joined().filter { rgb($0) != 0xFFFF00 }.count
                XCTAssertGreaterThan(plain, 0, "\(name)：記号")
            }
            try withColors(view, [name: "1,1,0000ff,00ffff,0"]) {
                let bold = try picture(view, rect).joined().filter { rgb($0) != 0xFFFF00 }.count
                XCTAssertGreaterThan(bold, plain, "\(name)：太字")
            }
            try withColors(view, [name: "1,0,0000ff,00ffff,1"]) {
                let widths: [Int] = try picture(view, rect).map { line in line.filter { rgb($0) == 0xFF0000 }.count }
                let row = widths.max() ?? 0
                XCTAssertGreaterThanOrEqual(row, Int(rect.width) - 1, "\(name)：下線は端から端まで")
            }
        }
        // 「表示」がオフの TAB・空白：背景色と下線もない（原版は TAB だけいつも CFigure_Tab が描く：背景色は出る）
        try withColors(view, ["SPC": "0,0,0000ff,00ffff,1", "ZEN": "0,0,0000ff,00ffff,1"]) {
            XCTAssertEqual(try count(view, cell(view, 0, tab + 1), 0xFFFF00) + count(view, cell(view, 0, tab + 3, 2), 0xFFFF00), 0)
        }
    }

    // MARK: - D17：行番号・記号も本文と同じ基線

    func testLineNumbersShareTheBaselineOfTheText() throws {
        let savedFont = EditorTextView.currentFont
        defer { EditorTextView.setFont(savedFont) }
        let (_, view) = try open("baseline.txt", "1\n\n")
        view.window?.makeFirstResponder(nil)
        view.setCaret(pos(1, 0))	// カーソル行アンダーラインを 1 行目に引かせない
        for name in [savedFont.fontName, "Menlo-Regular", "CourierNewPSMT", "HiraginoSans-W3"] {
            for size in [6, 10, 14, 15, 18, 24, 36, 72] {
                guard let font = NSFont(name: name, size: CGFloat(size)) else { continue }
                EditorTextView.setFont(font)
                try withColors(view, ["LNO": "1,0,000000,fffbf0,0", "TXT": "1,0,000000,fffbf0,0"]) {
                    /// 「1」のいちばん下の点の行（いちばん濃い行の 4 分の 1 より濃い行）
                    func bottom(_ rect: NSRect) throws -> Int {
                        let dark = try picture(view, rect).map { line in line.reduce(0) { $0 + 0xFF - Int(rgb($1) >> 16) } }
                        return dark.lastIndex { $0 * 4 > (dark.max() ?? 0) } ?? -1
                    }
                    let digits = CGFloat(view.lineNumberDigits)
                    let number = try bottom(NSRect(x: digits * view.charWidth, y: view.lineTop(0), width: view.charWidth, height: view.lineHeight))
                    let text = try bottom(cell(view, 0, 0))
                    XCTAssertGreaterThan(text, 0)
                    XCTAssertEqual(number, text, "\(name) \(size) 点：行番号と本文の「1」の下端")
                }
            }
        }
    }

    // MARK: - D34：縦線・ノート線は、見えている右端より先も描く

    func testGuideLinesReachBeyondTheVisibleArea() throws {
        let (_, view) = try open("guides.txt", (1 ... 40).map { "\($0) " + String(repeating: "abcdefghi ", count: 12) }.joined(separator: "\n") + "\n")
        view.wrapNone(nil)
        view.window?.makeFirstResponder(nil)
        let section = "Types(\(view.document.typeIndex))", saved = EditorCore.commonSetting(section: section, key: "nVertLineIdx1") ?? "0"
        let column = Int(view.visibleRect.width / view.charWidth) + 5
        XCTAssertTrue(EditorCore.setCommonSetting("\(column)", section: section, key: "nVertLineIdx1"))
        defer { _ = EditorCore.setCommonSetting(saved, section: section, key: "nVertLineIdx1"); _ = view.document.applyTypeSettingChange(view.document.typeIndex) }
        try withColors(view, ["VER": "1,0,0000ff,fffbf0,0", "NOT": "1,0,00ff00,fffbf0,0"]) {
            let right = NSRect(x: view.visibleRect.maxX, y: 0, width: view.charWidth * 12, height: view.lineHeight * 6)
            XCTAssertGreaterThanOrEqual(try count(view, right, 0xFF0000), Int(right.height) / 2, "指定桁縦線（\(column) 桁）")
            XCTAssertGreaterThanOrEqual(try count(view, right, 0x00FF00), Int(right.width - 1) * 5, "ノート線（縦線と重なる 1 点は除く）")
        }
    }

    // MARK: - C26：フリーカーソルで行末より右まで選んだとき

    func testTabWithSelectionBeyondTheLineEnd() throws {
        try withCommon(["bIsFreeCursorMode": "1"]) {
            let text = "bbb\naaaaaaaaaaaaaaaa\nccc\n"
            for up in [true, false] {
                let (document, view) = try open("beyond\(up).txt", text)
                let from = up ? 1 : 1, to = up ? 0 : 2
                view.setCaret(pos(from, 12))
                run(view, up ? "moveUpAndModifySelection:" : "moveDownAndModifySelection:")
                XCTAssertTrue(view.hasSelection)
                run(view, "insertTab:")
                var expected = text.components(separatedBy: "\n")
                expected[from] = "\t" + expected[from]; expected[to] = "\t" + expected[to]
                XCTAssertEqual(view.document.text, expected.joined(separator: "\n"), up ? "上へ" : "下へ")
                document.close(); documents.removeAll { $0 === document }
            }
            // 行末より右の何もない所だけを選んで打つ：行末に入る（空白で埋めない）
            let (_, view) = try open("beyond-empty.txt", "ab\ncd\n")
            let y = view.lineTop(0) + 3, x = { (column: CGFloat) in view.textOriginX + view.charWidth * column }
            view.mouseDown(with: mouse(.leftMouseDown, view, NSPoint(x: x(6.1), y: y)))
            view.mouseDragged(with: mouse(.leftMouseDragged, view, NSPoint(x: x(10.1), y: y)))
            view.mouseUp(with: mouse(.leftMouseUp, view, NSPoint(x: x(10.1), y: y)))
            let unit = view.layoutUnit
            XCTAssertEqual(view.selectionAnchorLayoutPosition?.x, 6 * unit)
            XCTAssertEqual(view.caretLayout.x, 10 * unit, "ドラッグでも行末より右へ")
            XCTAssertNil(view.selection, "文字は選んでいない")
            // 選んだ所は、文字がなくても選択範囲の色（原版と同じ）。選んでいない所は塗らない
            let yellow = ["SEL": "1,0,000000,00ffff,0"]
            try withColors(view, yellow) {
                XCTAssertEqual(try count(view, cell(view, 0, 6, 4), 0xFFFF00), Int(view.charWidth * 4) * Int(view.lineHeight))
                XCTAssertEqual(try count(view, cell(view, 0, 2, 4), 0xFFFF00) + count(view, cell(view, 0, 11, 4), 0xFFFF00), 0)
            }
            type(view, "Z")
            XCTAssertEqual(view.document.text, "ab    Z\ncd\n", "原版と同じく、選んだ所の左端に（空白で埋めて）入る")
            // 文字の途中から行末より右まで：改行も選ぶ。次の行の行末より右で終わるときは、その行の空いた所も塗る
            view.mouseDown(with: mouse(.leftMouseDown, view, NSPoint(x: x(1.1), y: y)))
            view.mouseDragged(with: mouse(.leftMouseDragged, view, NSPoint(x: x(9.1), y: y + view.lineHeight)))
            view.mouseUp(with: mouse(.leftMouseUp, view, NSPoint(x: x(9.1), y: y + view.lineHeight)))
            XCTAssertEqual(selected(view), "b    Z\ncd\n")
            try withColors(view, yellow) {
                XCTAssertEqual(try count(view, cell(view, 1, 4, 5), 0xFFFF00), Int(view.charWidth * 5) * Int(view.lineHeight))
                XCTAssertEqual(try count(view, cell(view, 1, 10, 4), 0xFFFF00) + count(view, cell(view, 0, 10, 4), 0xFFFF00), 0)
            }
        }
    }

    // MARK: - C27：⌘ クリックで単語

    func testCommandClickSelectsWords() throws {
        let (_, view) = try open("words.txt", "alpha bravo charlie delta\necho foxtrot golf hotel\n")
        func at(_ row: Int, _ column: CGFloat) -> NSPoint { NSPoint(x: view.textOriginX + view.charWidth * column, y: view.lineTop(row) + 3) }
        func click(_ point: NSPoint, _ flags: NSEvent.ModifierFlags = .command, drag: NSPoint? = nil) {
            view.mouseDown(with: mouse(.leftMouseDown, view, point, flags: flags))
            if let drag { view.mouseDragged(with: mouse(.leftMouseDragged, view, drag, flags: flags)) }
            view.mouseUp(with: mouse(.leftMouseUp, view, drag ?? point, flags: flags))
        }
        click(at(0, 8.2))
        XCTAssertEqual(selected(view), "bravo")
        click(at(0, 8.2), drag: at(0, 14.2))
        XCTAssertEqual(selected(view), "bravo charlie", "動かすと単語の単位で広がる")
        click(at(0, 14.2), drag: at(0, 2.2))
        XCTAssertEqual(selected(view), "alpha bravo charlie", "左へも")
        click(at(0, 8.2)); click(at(1, 6.2), [.command, .shift])
        XCTAssertEqual(selected(view), "bravo charlie delta\necho foxtrot", "⇧⌘ クリックで、最初の単語から")
        click(at(0, 2.2), [.command, .shift])
        XCTAssertEqual(selected(view), "alpha bravo", "反対側へ")
        // 選択がないとき：キャレットの所の単語から
        view.clearSelection(); view.setCaret(pos(0, 14)); click(at(0, 21.2), [.command, .shift])
        XCTAssertEqual(selected(view), "charlie delta")
        // 行番号の所は 1 行（⌘ でも）
        view.clearSelection(); click(NSPoint(x: 3, y: view.lineTop(1) + 3))
        XCTAssertEqual(selected(view), "echo foxtrot golf hotel\n")
    }

    // MARK: - D7：2 点以内の動きはドラッグではない

    func testSmallMovesAreNotDrags() throws {
        let (_, view) = try open("jitter.txt", "alpha bravo\ncharlie\n")
        let start = NSPoint(x: view.textOriginX + view.charWidth * 4.45, y: view.lineTop(0) + 5)	// 4 桁と 5 桁の境目の近く
        view.mouseDown(with: mouse(.leftMouseDown, view, start))
        for (dx, dy) in [(1, 0), (2, 0), (2, 2), (-2, -2), (0, 1)] as [(CGFloat, CGFloat)] {
            view.mouseDragged(with: mouse(.leftMouseDragged, view, NSPoint(x: start.x + dx, y: start.y + dy)))
        }
        view.mouseUp(with: mouse(.leftMouseUp, view, NSPoint(x: start.x + 2, y: start.y)))
        XCTAssertFalse(view.hasSelection, "選択：「\(selected(view))」")
        type(view, "X")
        XCTAssertEqual(view.document.text, "alphXa bravo\ncharlie\n", "打った文字は何も消さない")
        view.undo(nil)
        // 3 点動けばドラッグ。戻ってきてもドラッグのまま
        view.mouseDown(with: mouse(.leftMouseDown, view, start))
        view.mouseDragged(with: mouse(.leftMouseDragged, view, NSPoint(x: start.x + 3 * view.charWidth, y: start.y)))
        XCTAssertEqual(selected(view), "a b")
        view.mouseDragged(with: mouse(.leftMouseDragged, view, NSPoint(x: start.x + 1, y: start.y)))
        XCTAssertFalse(selected(view).count > 1, "選択は元の所まで縮む：「\(selected(view))」")
        view.mouseUp(with: mouse(.leftMouseUp, view, start))
    }

    // MARK: - C29・C37：開いているファイルの改名・移動

    /// Finder と同じやり方で動かす（NSFileCoordinator。知らせはほかのスレッドから来る）
    private func moveLikeFinder(_ from: URL, _ to: URL) {
        var done = false
        Thread.detachNewThread {
            let coordinator = NSFileCoordinator(filePresenter: nil)
            coordinator.coordinate(writingItemAt: from, options: .forMoving, writingItemAt: to, options: .forReplacing, error: nil) { a, b in
                coordinator.item(at: a, willMoveTo: b)
                try? FileManager.default.moveItem(at: a, to: b)
                coordinator.item(at: a, didMoveTo: b)
            }
            DispatchQueue.main.async { done = true }
        }
        XCTAssertTrue(waitUntil(10) { done }, "移動が終わらない")
    }

    func testRenamingAnOpenFile() throws {
        for inPlace in [false, true] {
            let name = inPlace ? "空の窓口に読んだ" : "新しい窓口"
            let url = SakuraDocument.realFileURL(try write("before-\(inPlace).txt", lines(20)))
            let renamed = url.deletingLastPathComponent().appendingPathComponent("after-\(inPlace).txt")
            let document: SakuraDocument, view: EditorTextView
            if inPlace {
                (document, view) = try open("blank.txt", "")
                document.replace(with: url)
            } else {
                (document, view) = try open(url)
            }
            let controller = try XCTUnwrap(document.editorWindowController), oldPath = document.editor.path
            document.addToRecent()
            view.setCaret(pos(7, 2))
            moveLikeFinder(url, renamed)
            XCTAssertTrue(waitUntil { document.fileURL?.lastPathComponent == renamed.lastPathComponent }, "\(name)：\(document.fileURL?.path ?? "")")
            XCTAssertTrue(waitUntil { (document.editor.path as NSString).lastPathComponent == renamed.lastPathComponent }, "\(name)：核心库のパス \(document.editor.path)")
            XCTAssertEqual(controller.window?.title, renamed.lastPathComponent, name)
            XCTAssertTrue(WindowListMenu.label(controller, index: 0).contains(renamed.lastPathComponent), name)
            let recent = EditorCore.recentFiles.map(\.path)
            XCTAssertEqual(recent.first, document.editor.path, name)
            XCTAssertFalse(recent.contains(oldPath), "\(name)：古い名前は履歴から消える")
            // キャレットの位置も新しい名前で覚える
            document.close(); documents.removeAll { $0 === document }
            let (_, again) = try open(renamed)
            XCTAssertTrue(same(again.caret, pos(7, 2)), "\(name)：\(again.caret)")
        }
    }

    /// 上のフォルダーの改名：ファイルについて行き、沙盒の許可を前の書签から取り直す（取り直さないと、選んで開いたファイルに保存できない。
    /// 許可そのものは、全面重測の testU64 が沙盒の App で確かめる）
    func testRenamingTheFolderOfAnOpenFile() throws {
        let start = SakuraDocument.startAccess
        defer { SakuraDocument.startAccess = start }
        for inPlace in [false, true] {
            let name = inPlace ? "空の窓口に読んだ" : "新しい窓口"
            let folder = SakuraDocument.realFileURL(workDir).appendingPathComponent("folder-\(inPlace)"), renamed = folder.deletingLastPathComponent().appendingPathComponent("renamed-\(inPlace)")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let url = folder.appendingPathComponent("a.txt")
            try Data(lines(3).utf8).write(to: url)
            let document: SakuraDocument
            if inPlace {
                document = try open("blank.txt", "").0
                document.replace(with: url)
            } else {
                document = try open(url).0
            }
            BookmarkStore.shared.prune { _ in false }	// たくさん開いて「最近使ったファイル」から外れても
            var regained: [String] = []
            SakuraDocument.startAccess = { regained.append(SakuraDocument.displayPath($0.path)); return true }
            moveLikeFinder(folder, renamed)
            let moved = renamed.appendingPathComponent("a.txt")
            XCTAssertTrue(waitUntil { SakuraDocument.encodingKey(URL(fileURLWithPath: document.editor.path)) == SakuraDocument.encodingKey(moved) }, "\(name)：\(document.editor.path)")
            XCTAssertEqual(regained, [SakuraDocument.displayPath(moved.path)], "\(name)：新しい場所の許可")
            XCTAssertTrue(BookmarkStore.shared.hasBookmark(forPath: document.fileURL?.path ?? ""), "\(name)：次に「最近使ったファイル」から開くときの許可")
        }
    }

    /// ごみ箱に入れたファイルは「最近使ったファイル」に載せない
    func testMovingToTheTrashIsNotRecorded() throws {
        let url = SakuraDocument.realFileURL(try write("trashed.txt", "x\n"))
        let trash = url.deletingLastPathComponent().appendingPathComponent(".Trash")
        try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: true)
        let (document, _) = try open(url)
        document.addToRecent()
        let target = trash.appendingPathComponent("trashed.txt")
        try FileManager.default.moveItem(at: url, to: target)
        document.fileURL = target
        XCTAssertEqual((document.editor.path as NSString).lastPathComponent, "trashed.txt")
        XCTAssertTrue(document.editor.path.contains("/.Trash/"))
        XCTAssertFalse(EditorCore.recentFiles.contains { $0.path.contains("/.Trash/") })
    }

    // MARK: - C30：シンボリックリンク・エイリアス

    func testLinksOpenTheirTarget() throws {
        let real = SakuraDocument.realFileURL(try write("real.txt", "中身\n"))
        let folder = real.deletingLastPathComponent(), manager = FileManager.default
        let symbolic = folder.appendingPathComponent("symbolic.txt"), relative = folder.appendingPathComponent("relative.txt")
        try manager.createSymbolicLink(at: symbolic, withDestinationURL: real)
        try manager.createSymbolicLink(atPath: relative.path, withDestinationPath: "real.txt")
        let alias = folder.appendingPathComponent("alias"), linkToAlias = folder.appendingPathComponent("link-to-alias")
        try URL.writeBookmarkData(real.bookmarkData(options: .suitableForBookmarkFile, includingResourceValuesForKeys: nil, relativeTo: nil), to: alias)
        try manager.createSymbolicLink(at: linkToAlias, withDestinationURL: alias)
        for link in [symbolic, relative, alias, linkToAlias] {
            XCTAssertEqual(SakuraDocument.linkTarget(link).path, real.path, link.lastPathComponent)
        }
        XCTAssertEqual(SakuraDocument.linkTarget(real), real, "普通のファイルはそのまま")
        XCTAssertEqual(SakuraDocument.linkTarget(folder), folder, "フォルダーも")
        // 切れたリンク・自分を指すリンクはそのまま（開くときに知らせる）
        let broken = folder.appendingPathComponent("broken.txt"), loop = folder.appendingPathComponent("loop.txt")
        try manager.createSymbolicLink(at: broken, withDestinationURL: folder.appendingPathComponent("no-such-file"))
        try manager.createSymbolicLink(at: loop, withDestinationURL: loop)
        for link in [broken, loop] { XCTAssertEqual(SakuraDocument.linkTarget(link).lastPathComponent, link.lastPathComponent) }
        // 同じ窓口に読む・新しい窓口に開く
        for link in [symbolic, alias] {
            let (document, view) = try open("blank-\(link.lastPathComponent).txt", "")
            document.replace(with: link)
            XCTAssertEqual(view.document.text, "中身\n", link.lastPathComponent)
            XCTAssertEqual(document.fileURL?.lastPathComponent, "real.txt", link.lastPathComponent)
            document.close(); documents.removeAll { $0 === document }
            let controller = (NSDocumentController.shared as? SakuraDocumentController) ?? SakuraDocumentController()
            var opened: SakuraDocument?, failed: Error?
            controller.openDocument(withContentsOf: link, display: false) { result, _, error in opened = result as? SakuraDocument; failed = error }
            XCTAssertTrue(waitUntil { opened != nil || failed != nil })
            if controller.documentClass(forType: "public.plain-text") == nil {
                // xcodebuild の xctest には App の書類の種類（Info.plist）がないので、開けない：指しているファイルを開こうとしたことだけを見る
                XCTAssertTrue(failed?.localizedDescription.contains("real.txt") == true, "\(link.lastPathComponent)：\(String(describing: failed))")
                continue
            }
            XCTAssertNil(failed, "\(link.lastPathComponent)：\(String(describing: failed))")
            XCTAssertEqual(opened?.editor.text, "中身\n", link.lastPathComponent)
            if let opened { opened.close() }
        }
    }

    // MARK: - C31：読み取り専用のディスク

    func testFileOnAReadOnlyDiskIsNotWritable() throws {
        func hdiutil(_ arguments: String...) -> Bool {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
            process.arguments = arguments
            process.standardOutput = FileHandle.nullDevice; process.standardError = FileHandle.nullDevice
            guard (try? process.run()) != nil else { return false }
            process.waitUntilExit()
            return process.terminationStatus == 0
        }
        let source = workDir.appendingPathComponent("disk"), image = workDir.appendingPathComponent("disk.dmg"), mount = workDir.appendingPathComponent("mount")
        for folder in [source, mount] { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
        try Data("read only\n".utf8).write(to: source.appendingPathComponent("note.txt"))
        guard hdiutil("create", "-srcfolder", source.path, "-fs", "HFS+", "-format", "UDRO", "-volname", "retest8", image.path),
              hdiutil("attach", "-readonly", "-nobrowse", "-noautoopen", "-noverify", "-mountpoint", mount.path, image.path) else {
            throw XCTSkip("ディスクイメージを作れない")
        }
        defer { XCTAssertTrue(hdiutil("detach", "-force", mount.path)) }
        let file = mount.appendingPathComponent("note.txt")
        XCTAssertTrue(SakuraDocument.isUnwritable(file.path))
        XCTAssertFalse(SakuraDocument.isUnwritable(source.appendingPathComponent("note.txt").path))
        try withCommon(["bUneditableIfUnwritable": "1"]) {
            let (document, view) = try open(file)
            XCTAssertTrue(document.editorWindowController?.window?.title.contains("(上書き禁止)") ?? false, document.editorWindowController?.window?.title ?? "")
            type(view, "x")
            XCTAssertEqual(view.document.text, "read only\n", "打てない")
            document.close(); documents.removeAll { $0 === document }
        }
    }

    // MARK: - C33：キーで打ったコントロールコードは入れない

    func testTypedControlCodesAreRefused() throws {
        let (_, view) = try open("typed.txt", "ab\n")
        view.setCaret(pos(0, 1))
        for code in [0x01, 0x07, 0x10, 0x13, 0x1B, 0x1F, 0x7F] {
            messages = []
            type(view, String(UnicodeScalar(UInt8(code))))
            XCTAssertEqual(view.document.text, "ab\n", "U+\(String(code, radix: 16))")
            XCTAssertEqual(messages, ["（ビープ）"], "U+\(String(code, radix: 16))")
        }
        messages = []
        type(view, "\u{03}")	// テンキーの ⇧Enter
        XCTAssertEqual(view.document.text, "a\nb\n")
        XCTAssertEqual(messages, [])
        view.undo(nil)
        // 貼り付けた文字・マクロ・「コントロールコードの入力」は今までどおり
        view.setCaret(pos(0, 1))
        view.macroInsertCharacter(0x01, code: MacroHost.Code.wchar)
        view.macroInsertCharacter(0x0C, code: MacroHost.Code.ctrlCode)
        XCTAssertEqual(view.document.text, "a\u{01}\u{0C}b\n")
        view.pasteboard = NSPasteboard(name: NSPasteboard.Name("retest8-\(UUID().uuidString)"))
        defer { view.pasteboard.releaseGlobally() }
        view.pasteboard.clearContents(); view.pasteboard.setString("\u{1B}[0m", forType: .string)
        view.paste(nil)
        XCTAssertEqual(view.document.text, "a\u{01}\u{0C}\u{1B}[0mb\n")
        type(view, "\t")	// TAB はコントロールコードではない
        XCTAssertEqual(view.document.text, "a\u{01}\u{0C}\u{1B}[0m\tb\n")
    }

    // MARK: - C34：設定のファイル選択パネルの「ファイルの種類」

    func testFileTypeChoicesInSettingsPanels() {
        func extensions(_ list: [String], _ addsText: Bool) -> [[String]] { OpenFileTypeMenu.choices(extensions: list, addsText: addsText).map(\.extensions) }
        XCTAssertEqual(extensions(["kwd"], true), [["kwd"], ["txt"], []], "単語ファイル：ユーザー指定・テキスト・すべて")
        XCTAssertEqual(extensions(["ini"], false), [["ini"], []])
        XCTAssertEqual(extensions(["txt"], true), [["txt"], []])
        XCTAssertEqual(extensions([], true), [[]])
        let titles = OpenFileTypeMenu.choices(extensions: ["kwd"], addsText: true).map(\.title)
        XCTAssertTrue(titles[0].contains("*.kwd") && titles[1].contains("*.txt") && titles[2].contains("*.*"), "\(titles)")
        // 選ぶとパネルで選べる種類が変わる
        let panel = NSOpenPanel()
        let menu = OpenFileTypeMenu(panel: panel, extensions: ["ini"], addsText: false)
        XCTAssertEqual(panel.allowedContentTypes.count, 1)
        XCTAssertNotNil(panel.accessoryView)
        menu.popUp.selectItem(at: 1)
        menu.popUp.sendAction(menu.popUp.action, to: menu.popUp.target)
        XCTAssertTrue(panel.allowedContentTypes.isEmpty, "すべてのファイル")
        menu.popUp.selectItem(at: 0)
        menu.popUp.sendAction(menu.popUp.action, to: menu.popUp.target)
        XCTAssertEqual(panel.allowedContentTypes.count, 1)
    }

    // MARK: - C35：macOS のタブ・全画面の窓口は並べない

    func testArrangingSkipsBackgroundTabs() throws {
        let controllers = try (0 ..< 4).map { try XCTUnwrap(open("arrange\($0).txt", "\($0)\n").0.editorWindowController) }
        let windows = controllers.compactMap(\.window)
        for window in windows { window.orderFront(nil) }
        let before = WindowArrange.arrangeableControllers().filter { item in controllers.contains { $0 === item } }.count
        XCTAssertEqual(before, 4)
        windows[0].addTabbedWindow(windows[1], ordered: .above)
        windows[0].addTabbedWindow(windows[2], ordered: .above)
        spin(0.1)
        guard let group = windows[0].tabGroup, group.windows.count == 3 else { throw XCTSkip("macOS のタブにまとめられない") }
        group.selectedWindow = windows[1]
        spin(0.05)
        XCTAssertEqual(windows.map { WindowArrange.isBackgroundTab($0) }, [true, false, true, false])
        let after = WindowArrange.arrangeableControllers().filter { item in controllers.contains { $0 === item } }
        XCTAssertEqual(after.compactMap { $0.window }, [windows[1], windows[3]], "同じ窓口のタブは 1 つに数える")
        // 全画面の窓口ではメニューを灰色に
        let view = controllers[3].textView
        for code in [EditorTextView.cascadeCode, EditorTextView.tileVCode, EditorTextView.tileHCode] {
            let selector = try XCTUnwrap(CommandTable.selector(for: code))
            let item = NSMenuItem(title: "", action: selector, keyEquivalent: ""); item.tag = code
            XCTAssertTrue(view.validateMenuItem(item), "\(code)")
        }
    }

    // MARK: - C36：動かない背景画像は、スクロールしたら描き直す

    func testFixedBackgroundImageIsRedrawnWhenScrolling() throws {
        let context = try XCTUnwrap(CGContext(data: nil, width: 40, height: 40, bitsPerComponent: 8, bytesPerRow: 0,
                                              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        context.setFillColor(CGColor(red: 0, green: 0.8, blue: 0, alpha: 1)); context.fill(CGRect(x: 0, y: 0, width: 40, height: 40))
        let image = workDir.appendingPathComponent("fixed.png")
        let destination = try XCTUnwrap(CGImageDestinationCreateWithURL(image as CFURL, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(destination, try XCTUnwrap(context.makeImage()), nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        let (_, view) = try open("fixed.txt", lines(300, String(repeating: "wide text ", count: 40)))
        let section = "Types(\(view.document.typeIndex))", keys = ["bgImgPath", "bgImgScrollX", "bgImgScrollY"]
        let saved = keys.reduce(into: [String: String]()) { $0[$1] = EditorCore.commonSetting(section: section, key: $1) ?? "" }
        defer { EditorCore.setCommonSettings(saved, section: section); _ = view.document.applyTypeSettingChange(view.document.typeIndex); view.typeSettingsReloaded() }
        view.wrapNone(nil)
        for (scrollX, scrollY) in [(false, false), (true, true), (true, false), (false, true)] {
            EditorCore.setCommonSettings(["bgImgPath": image.path, "bgImgScrollX": scrollX ? "1" : "0", "bgImgScrollY": scrollY ? "1" : "0"], section: section)
            _ = view.document.applyTypeSettingChange(view.document.typeIndex); view.typeSettingsReloaded()
            XCTAssertEqual(view.settings.backgroundImagePath, image.path)
            XCTAssertEqual(view.settings.backgroundImageScrollX, scrollX)
            XCTAssertEqual(view.settings.backgroundImageScrollY, scrollY)
            for (name, dx, dy) in [("縦", 0, 60), ("横", 50, 0)] as [(String, CGFloat, CGFloat)] {
                view.scroll(NSPoint(x: 100, y: 200)); spin(0.05)
                let before = view.fullInvalidationCount
                view.scroll(NSPoint(x: 100 + dx, y: 200 + dy))
                XCTAssertEqual(view.visibleRect.origin, NSPoint(x: 100 + dx, y: 200 + dy))
                let fixed = dy > 0 ? !scrollY : !scrollX
                XCTAssertEqual(view.fullInvalidationCount > before, fixed, "\(name)へスクロール（動かす X \(scrollX)・Y \(scrollY)）")
            }
        }
    }

    // MARK: - コードレビュー（PR 174）で見つかった問題

    /// 同じ窓口にほかのタイプのファイルを読んだとき、折り返し方法は新しいタイプのもの。前は、タイプ別フォントのあるタイプに替わると、
    /// 前のタイプの「右端で折り返す」のままになった（閉じて(無題) にしたときも）
    func testWrapMethodFollowsTheNewTypeWithItsOwnFont() throws {
        let file = try write("own-font.cpp", String(repeating: "0123456789", count: 60) + "\n")
        let first = try open(file)
        let own = first.1.document.typeIndex
        XCTAssertNotEqual(own, 0)
        first.0.close(); documents.removeAll { $0 === first.0 }	// 開いたままだと、読まずにその窓口が前に出る
        func types(basis: Int, own ownWrap: Int, _ body: () throws -> Void) rethrows {
            let font = ["bUseTypeFont": "1", "lfFaceName": "Courier New", "nPointSize": "180", "lf": "-24,0,0,0,400,0,0,0,128,3,2,1,49"]
            let values = [0: ["nTextWrapMethod": "\(basis)"], own: font.merging(["nTextWrapMethod": "\(ownWrap)"]) { $1 }]
            let saved = values.reduce(into: [Int: [String: String]]()) { all, one in
                all[one.key] = one.value.keys.reduce(into: [:]) { $0[$1] = EditorCore.commonSetting(section: "Types(\(one.key))", key: $1) ?? "" }
            }
            func apply(_ all: [Int: [String: String]]) {
                for (index, values) in all { XCTAssertTrue(EditorCore.setCommonSettings(values, section: "Types(\(index))")) }
                NotificationCenter.default.post(name: TypeSettingsWindowController.didChangeNotification, object: nil, userInfo: ["index": -1])
            }
            apply(values)
            defer { apply(saved) }
            try body()
        }
        try types(basis: 2, own: 0) {
            let (document, view) = try open("blank-wrap.txt", "")
            document.resetToUntitled()
            XCTAssertEqual(view.document.viewSettings.wrapMethod, .windowWidth, "基本")
            document.replace(with: file)
            XCTAssertEqual(view.font.familyName, "Courier New")
            XCTAssertEqual(view.document.viewSettings.wrapMethod, .none, "読んだファイルのタイプは折り返さない")
            XCTAssertEqual(view.settings.wrapMethod, .none)
            XCTAssertEqual(view.document.layoutLineCount, 1)
            document.close(); documents.removeAll { $0 === document }
        }
        try types(basis: 0, own: 2) {
            let (document, view) = try open("blank-wrap2.txt", "")
            document.replace(with: file)
            XCTAssertEqual(view.document.viewSettings.wrapMethod, .windowWidth)
            XCTAssertGreaterThan(view.document.layoutLineCount, 1)
            document.resetToUntitled()
            XCTAssertNotEqual(view.font.familyName, "Courier New")
            XCTAssertEqual(view.document.viewSettings.wrapMethod, .none, "閉じて(無題)")
            XCTAssertEqual(view.settings.wrapMethod, .none)
        }
    }

    /// 設定 > フォント設定 は共通のフォント（原版 Command_FONT）。前は、タイプ別フォントの窓口で開くと、そのフォントが全部の窓口のフォントになった
    func testFontPanelIsForTheCommonFont() throws {
        let common = EditorTextView.currentFont, order = EditorTextView.orderFrontFontPanel
        defer { EditorTextView.setFont(common); EditorTextView.orderFrontFontPanel = order }
        let (_, view) = try open("panel.txt", "x\n"), (_, other) = try open("panel.cpp", "x\n")
        try withType(view, ["bUseTypeFont": "1", "lfFaceName": "Courier New", "nPointSize": "180", "lf": "-24,0,0,0,400,0,0,0,128,3,2,1,49"]) {
            XCTAssertEqual(view.font.familyName, "Courier New")
            var shown: [NSFont] = []
            EditorTextView.orderFrontFontPanel = { manager, _ in shown.append(manager.selectedFont ?? view.font) }
            view.showFontPanel(nil)
            XCTAssertEqual(shown.map(\.fontName), [common.fontName], "パネルに出るフォント")
            XCTAssertEqual(shown.map(\.pointSize), [common.pointSize])
            // パネルで 1 つ大きくする（NSFontManager が changeFont を呼ぶ）
            let bigger = NSMenuItem()
            bigger.tag = Int(NSFontAction.sizeUpFontAction.rawValue)
            NSFontManager.shared.modifyFont(bigger)
            XCTAssertEqual(EditorTextView.currentFont.fontName, common.fontName)
            XCTAssertEqual(EditorTextView.currentFont.pointSize, common.pointSize + 1)
            XCTAssertEqual(other.font.pointSize, common.pointSize + 1)
            XCTAssertEqual(view.font.familyName, "Courier New", "タイプ別フォントの窓口はそのまま")
            XCTAssertEqual(view.font.pointSize, 18)
        }
    }

    /// 横の 1 ページと対括弧：動かない行番号の下に隠れた所は見えていない（前は 1 ページごとに 4〜5 桁読めない所ができた）
    func testTextUnderTheLineNumbersIsNotVisible() throws {
        let (_, view) = try open("page.txt", "0123456789(0123456789)" + String(repeating: "0123456789", count: 80) + "\n")
        view.wrapNone(nil)
        let colors = [("LNO", "1,0,0000ff,efefef,0"), ("BRC", "1,1,0000ff,ffffff,0")].map { TypeColorOverride(document: view.document, name: $0, value: $1) }
        defer { colors.forEach { $0.restore(view.document) } }
        view.typeSettingsReloaded()
        let scroll = try XCTUnwrap(view.enclosingScrollView)
        XCTAssertGreaterThan(view.textOriginX, view.charWidth * 2)
        let page = CGFloat(view.viewColumnCount - 1) * view.charWidth
        view.wheelScroll(mode: .horizontalPage, delta: -1, precise: false)
        XCTAssertEqual(view.visibleRect.minX, page, "ホイール")
        view.wheelScroll(mode: .horizontalPage, delta: 1, precise: false)
        XCTAssertEqual(view.visibleRect.minX, 0)
        // スクロールバーの溝を押したとき：AppKit は「見えている幅 − horizontalPageScroll」だけ動かす
        XCTAssertEqual(scroll.horizontalPageScroll, view.textOriginX + view.charWidth, accuracy: 0.01)
        let lines = TypeColorOverride(document: view.document, name: "LNO", value: "0,0,0000ff,efefef,0")
        view.typeSettingsReloaded()
        XCTAssertEqual(scroll.horizontalPageScroll, view.textOriginX + view.charWidth, accuracy: 0.01, "行番号を消した")
        lines.restore(view.document)
        view.typeSettingsReloaded()
        // 対括弧：相手が見えていないときは強調しない
        view.setCaret(pos(0, 21))
        view.scroll(NSPoint(x: 0, y: 0)); view.updateBracketHighlight()
        XCTAssertNotNil(view.bracketHighlight)
        let hidden = view.displayX(row: 0, index: 10) - view.charWidth * 2	// 「(」は行番号の下
        view.scroll(NSPoint(x: hidden, y: 0)); view.updateBracketHighlight()
        XCTAssertEqual(view.visibleRect.minX, hidden)
        XCTAssertNil(view.bracketHighlight, "相手は行番号の下")
        view.scroll(NSPoint(x: hidden - view.textOriginX, y: 0)); view.updateBracketHighlight()
        XCTAssertNotNil(view.bracketHighlight, "行番号のすぐ右")
    }

    /// 「すべて初期設定に戻す…」にも Tab で行ける
    func testResetAllButtonIsInTheTabOrder() throws {
        let sheet = try XCTUnwrap(CommonSettingsWindowController())
        let window = try XCTUnwrap(sheet.window), start = try XCTUnwrap(window.initialFirstResponder)
        for i in [0, sheet.pageCount - 1] {
            sheet.showPage(i)
            var seen = [start], current = start.nextKeyView
            while let view = current, view !== start, seen.count < 500 { seen.append(view); current = view.nextKeyView }
            XCTAssertTrue(current === start, "ひと回りして戻る")
            XCTAssertTrue(seen.contains { $0 === sheet.resetAllButton }, sheet.pageName(i))
        }
        window.close()
    }

    /// 隠れている間に閉じたアウトライン（ほかのタブで配置を「左」に替えた等）は、戻ったときに出てこない。前は、押しても何も起きない窓口が出た
    func testOutlineClosedWhileHiddenStaysClosed() throws {
        let hides = OutlineWindowController.hidesOnDeactivate
        OutlineWindowController.hidesOnDeactivate = false
        defer { OutlineWindowController.hidesOnDeactivate = hides }
        try withCommon(["bDispTabWnd": "1", "bDispTabWndMultiWin": "0", "nOutlineDockSet": "0", "eOutlineDockSide": "0", "bOutlineDockDisp": "0",
                        "bOutlineDockSync": "1"]) {
            let (a, view) = try open("hiddenA.cpp", "void a()\n{\n}\n"), (b, other) = try open("hiddenB.cpp", "void b()\n{\n}\n")
            let first = try XCTUnwrap(a.editorWindowController), second = try XCTUnwrap(b.editorWindowController)
            func show(_ controller: EditorWindowController) { TabGroup.activate(ObjectIdentifier(controller)); TabGroup.windowBecameKey(controller) }
            TabGroup.resetGroups()
            show(first)
            CommandTable.perform(30930, from: view)
            let floating = try XCTUnwrap(view.outlinePanel?.window)
            XCTAssertTrue(floating.isVisible)
            show(second)
            XCTAssertFalse(floating.isVisible)
            CommandTable.perform(30930, from: other)
            try XCTUnwrap(other.outlinePanel).applyDockSide(.left, size: nil)
            XCTAssertEqual(other.outlinePanel?.isDocking, true)
            show(first)
            XCTAssertEqual(view.outlinePanel?.isDocking, true, "A も左に付いた")
            XCTAssertFalse(floating.isVisible, "閉じた窓口が戻ってきた")
            view.outlinePanel?.close()
            other.outlinePanel?.close()
        }
    }

    /// マクロ FileOpen にエイリアスを渡したとき、文字コードの指定は指しているファイルに効いて、残らない
    func testCharsetGivenWithAnAlias() throws {
        let real = SakuraDocument.realFileURL(try write("charset.txt", "中身\n")), alias = real.deletingLastPathComponent().appendingPathComponent("charset-alias")
        try URL.writeBookmarkData(real.bookmarkData(options: .suitableForBookmarkFile, includingResourceValuesForKeys: nil, relativeTo: nil), to: alias)
        SakuraDocument.requestedEncodings = [:]
        let (document, view) = try open("blank-charset.txt", "")
        document.macroLoad(alias, charset: 0)
        XCTAssertEqual(document.fileURL?.lastPathComponent, "charset.txt")
        XCTAssertEqual(view.document.encoding, 0, "Shift_JIS で読む")
        XCTAssertEqual(SakuraDocument.requestedEncodings, [:])
    }

    /// 窓口の中のメニューバーに直接置いた機能も、メニューから選んだときと同じ知らせを出す
    /// （キーマクロの記録、インクリメンタルサーチを抜ける、補完ウィンドウを消す はこの知らせを使う）
    func testTopLevelCommandInTheWindowSendsTheMenuNotification() throws {
        final class Target: NSObject {
            var count = 0
            @objc func run(_ sender: Any?) { count += 1 }
        }
        let editor = try XCTUnwrap(EditorCommandSettingsEditor()), saved = editor.iniValues(section: "MainMenu"), target = Target()
        defer { XCTAssertTrue(EditorCore.setCommonSettings(saved, section: "MainMenu")) }
        let command = EditorMainMenuEntry(level: 0, isNode: false, code: 30103, name: "", accessKey: "Q")
        XCTAssertTrue(editor.setMainMenu([command] + editor.mainMenuEntries, keyParentheses: true))
        XCTAssertTrue(EditorCore.setCommonSettings(editor.iniValues(section: "MainMenu"), section: "MainMenu"))
        let bar = WindowMenuBarView(menu: MainMenuBuilder.build(installingAppMenus: false))
        let item = try XCTUnwrap(bar.items.first?.command)
        XCTAssertEqual(item.tag, 30103)
        (item.target, item.action) = (target, #selector(Target.run(_:)))
        var noted: [NSMenuItem?] = []
        let token = NotificationCenter.default.addObserver(forName: NSMenu.willSendActionNotification, object: nil, queue: nil) { note in
            noted.append(note.userInfo?["MenuItem"] as? NSMenuItem)
        }
        defer { NotificationCenter.default.removeObserver(token) }
        bar.openMenu(at: 0)
        XCTAssertEqual(target.count, 1)
        XCTAssertEqual(noted, [item])
        // 使えないときは何もしない
        item.menu?.autoenablesItems = false
        item.isEnabled = false
        bar.openMenu(at: 0)
        XCTAssertEqual(target.count, 1)
        XCTAssertEqual(noted.count, 1)
    }

    /// 大文字・小文字だけの改名（readme.md → README.md）も、ウィンドウ一覧・ファイルのプロパティ・最近使ったファイルについて来る
    func testRenamingOnlyTheCase() throws {
        let url = SakuraDocument.realFileURL(try write("readme.md", lines(5))), renamed = url.deletingLastPathComponent().appendingPathComponent("README.md")
        let (document, view) = try open(url)
        document.addToRecent()
        moveLikeFinder(url, renamed)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: url.deletingLastPathComponent().path), ["README.md"], "改名できていない")
        XCTAssertTrue(waitUntil { document.fileURL?.lastPathComponent == "README.md" }, document.fileURL?.path ?? "")
        XCTAssertTrue(waitUntil { (view.document.path as NSString).lastPathComponent == "README.md" }, "核心库のパス \(view.document.path)")
        XCTAssertTrue(WindowListMenu.label(try XCTUnwrap(document.editorWindowController), index: 0).contains("README.md"))
        XCTAssertEqual(EditorCore.recentFiles.map(\.path).filter { $0.lowercased().hasSuffix("/readme.md") }, [view.document.path], "最近使ったファイル")
        // その後の普通の改名にもついて来る
        moveLikeFinder(renamed, url.deletingLastPathComponent().appendingPathComponent("other.md"))
        XCTAssertTrue(waitUntil { document.fileURL?.lastPathComponent == "other.md" }, document.fileURL?.path ?? "")
        XCTAssertTrue(waitUntil { (view.document.path as NSString).lastPathComponent == "other.md" }, "核心库のパス \(view.document.path)")
    }
}
