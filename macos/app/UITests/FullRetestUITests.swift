// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import XCTest

/// 第 112 步：全面重测（用户 2026-12-05・12-06・12-11 要求：每一项都测到）。
///
/// App 自动操作，把所有的菜单（上部的菜单栏・窗口里的菜单栏・子菜单・右键菜单）、菜单里能打开的所有对话框、
/// 共通設定・タイプ別設定的每一页和页里按钮打开的对话框、窗口的各种显示状态都截图，并把菜单的项目・灰色・勾选写成文字（fr-notes-*），
/// 由 Claude 逐张对照原版检查。`macos/tools/run-tests.sh --full-retest` 运行（平时的测试里跳过）。
/// 用测试模式（设置在临时目录），不改用户的设置。截图都以「fr-」开头
final class FullRetestUITests: XCTestCase {
    private var app: XCUIApplication!
    private let home = "fullretest-\(UUID().uuidString.prefix(8))"

    override func setUpWithError() throws {
        guard ProcessInfo.processInfo.environment["SAKURA_FULL_RETEST"] != nil else {
            throw XCTSkip("只在 macos/tools/run-tests.sh --full-retest 里运行")
        }
        continueAfterFailure = true	// 一项不行也接着拍后面的
    }

    override func tearDown() {
        app?.terminate()
        app = nil
    }

    // MARK: - 共通的辅助

    private func launch(_ extra: [String] = ["-SakuraUITestingOpenFile", "sample.cpp"]) {
        app?.terminate()
        app = XCUIApplication()
        app.launchArguments = ["-SakuraUITesting", "YES", "-ApplePersistenceIgnoreState", "YES", "-AppleLanguages", "(ja)",
                               "-SakuraUITestingHome", home] + extra
        app.launch()
        XCTAssertTrue(app.textViews["editor"].firstMatch.waitForExistence(timeout: 10), "启动后有编辑窗口")
        if extra.contains("sample.cpp") {
            _ = waitFor(timeout: 10) { self.app.windows.matching(NSPredicate(format: "title BEGINSWITH 'sample.cpp'")).firstMatch.exists }
        }
        // 起動直後は窓口の作り直しでアクセシビリティの要素が変わることがある（run4 の test1 で一度失敗）。押せるようになってから
        _ = waitFor(timeout: 10) { self.app.textViews["editor"].firstMatch.isHittable }
        // run-tests.sh が入力法を ABC に切り替えた直後は、入力位置の横に macOS の入力法の表示（「A」の小さい丸）が出て、
        // アクセシビリティでは App の Dialog に見える。消える途中に押すと XCTest の割り込み処理が失敗するので、消えるまで待つ
        _ = waitFor(timeout: 6) { self.app.dialogs.count == 0 }
        usleep(500_000)
        app.textViews["editor"].firstMatch.click()
    }

    private var editor: XCUIElement { app.textViews["editor"].firstMatch }
    private var mainWindow: XCUIElement { app.windows.firstMatch }

    private func shot(_ element: XCUIScreenshotProviding, _ name: String) {
        let a = XCTAttachment(screenshot: element.screenshot())
        a.name = "fr-" + name
        a.lifetime = .keepAlways
        add(a)
    }

    /// 屏幕上的一块（窗口和打开的菜单一起）。全屏截图会拍到用户桌面上的东西，所以只留这一块
    private func shotRegion(_ rect: CGRect, _ name: String) {
        let screen = XCUIScreen.main.screenshot()
        guard let cg = screen.image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
        let points = NSScreen.screens.first?.frame.size ?? screen.image.size
        let scale = CGFloat(cg.width) / points.width
        let r = rect.insetBy(dx: -8, dy: -8).intersection(CGRect(origin: .zero, size: points))
        let px = CGRect(x: r.minX * scale, y: r.minY * scale, width: r.width * scale, height: r.height * scale).integral
        guard let cropped = cg.cropping(to: px),
              let png = NSBitmapImageRep(cgImage: cropped).representation(using: .png, properties: [:]) else { return }
        let a = XCTAttachment(data: png, uniformTypeIdentifier: "public.png")
        a.name = "fr-" + name
        a.lifetime = .keepAlways
        add(a)
    }

    private func note(_ name: String, _ text: String) {
        let a = XCTAttachment(string: text)
        a.name = "fr-notes-" + name
        a.lifetime = .keepAlways
        add(a)
    }

    private func waitFor(timeout: TimeInterval = 5, _ condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return true }
            usleep(200_000)
        }
        return condition()
    }

    private func escape() { app.typeKey(XCUIKeyboardKey.escape.rawValue, modifierFlags: []) }

    /// 文件名に使えるように
    private func slug(_ s: String) -> String {
        let bad = CharacterSet(charactersIn: "/\\:*?\"<>|\t\n ")
        return String(s.unicodeScalars.map { bad.contains($0) ? "_" : Character($0) }).replacingOccurrences(of: "...", with: "")
            .replacingOccurrences(of: "…", with: "")
    }

    /// メニューの項目：灰色・勾选・子菜单
    private func describe(_ menu: XCUIElement) -> String {
        menu.menuItems.allElementsBoundByIndex.map { item in
            let title = item.title.isEmpty ? "----" : item.title
            var flags = ""
            if !item.isEnabled { flags += " [灰]" }
            if (item.value as? String).map({ !$0.isEmpty && $0 != "0" }) == true || (item.value as? Int) == 1 { flags += " [✓]" }
            if item.menus.count > 0 { flags += " >" }
            return "  " + title + flags
        }.joined(separator: "\n")
    }

    /// 今いちばん前にある対話框（シート・NSPanel・窓口）。なければ nil
    private func frontDialog(excluding baseline: Int) -> XCUIElement? {
        if app.sheets.firstMatch.exists { return app.sheets.firstMatch }
        if app.dialogs.firstMatch.exists { return app.dialogs.firstMatch }
        if app.windows.count > baseline { return app.windows.firstMatch }
        return nil
    }

    /// 対話框を閉じる：Esc → キャンセル・閉じる等のボタン → ⌘. 。それでも残れば App を起動し直す
    private func closeDialogs(baseline: Int) {
        func clean() -> Bool { !app.sheets.firstMatch.exists && !app.dialogs.firstMatch.exists && app.windows.count <= baseline }
        for _ in 0..<2 where !clean() {
            escape()
            _ = waitFor(timeout: 1.5, clean)
        }
        let names = ["キャンセル", "キャンセル(X)", "閉じる(C)", "閉じる(X)", "閉じる", "OK", "Cancel", "完了", "終了"]
        for _ in 0..<3 where !clean() {
            let top: XCUIElement = frontDialog(excluding: baseline) ?? (app as XCUIElement)
            guard let button = names.lazy.map({ top.buttons[$0] }).first(where: { $0.exists && $0.isHittable }) else { break }
            button.click()
            _ = waitFor(timeout: 1.5, clean)
        }
        if !clean() {
            app.typeKey(".", modifierFlags: .command)
            _ = waitFor(timeout: 1.5, clean)
        }
        if !clean() {
            note("closeDialogs-relaunch-\(Date().timeIntervalSince1970)", "对话框关不掉，重新启动 App")
            launch()
        }
    }

    // MARK: - 1. 上部のメニューバー：全部のメニューと子菜单

    func test1MenuBar() throws {
        launch()
        typeSample()
        let tops = app.menuBars.firstMatch.menuBarItems.allElementsBoundByIndex.filter { $0.title != "Apple" }
        var all = ""
        for (i, top) in tops.enumerated() {
            let title = top.title
            top.click()
            let menu = top.menus.firstMatch
            guard menu.waitForExistence(timeout: 3) else { escape(); continue }
            let name = String(format: "menu%02d-%@", i, slug(title))
            all += "== \(title)\n" + describe(menu) + "\n"
            shot(menu, name)
            // 子菜单
            for item in menu.menuItems.allElementsBoundByIndex where item.menus.count > 0 && item.isEnabled {
                item.hover()
                let sub = item.menus.firstMatch
                if waitFor(timeout: 2, { sub.isHittable }) {
                    all += "== \(title) > \(item.title)\n" + describe(sub) + "\n"
                    shot(sub, name + "-" + slug(item.title))
                }
            }
            escape(); escape()
        }
        note("menubar", all)
        // 第 113 步：第 112 步で直した macOS が足す項目は、どのメニューにも出ない（截图だけでなく自動で）
        let lines = all.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        for bad in ["自動入力", "音声入力を開始…", "最近使った項目を開く", "すべてを閉じる", "連絡先…", "パスワード…", "クレジットカード…"] {
            XCTAssertFalse(lines.contains { $0.hasPrefix(bad) }, "メニューに macOS の「\(bad)」が出ている")
        }
        // ウィンドウ一覧 の子菜单はファイルだけ（macOS の窓口の項目が混ざらない）
        if let range = all.range(of: "== ウィンドウ > ウィンドウ一覧\n") {
            let sub = all[range.upperBound...].split(separator: "\n").prefix { !$0.hasPrefix("==") }
            for bad in ["画面全体に表示", "移動とサイズ変更", "タブバーを表示", "すべてのタブを表示", "しまう", "すべてを手前に移動"] {
                XCTAssertFalse(sub.contains { $0.trimmingCharacters(in: .whitespaces).hasPrefix(bad) }, "ウィンドウ一覧 に「\(bad)」")
            }
        }
    }

    // MARK: - 2. 窓口の中のメニューバー（Windows 版と同じ「ファイル(F) …」）

    func test2WindowMenuBar() throws {
        launch()
        typeSample()
        let bar = app.descendants(matching: .any)["windowMenuBar"]
        guard bar.waitForExistence(timeout: 5) else { return XCTFail("窓口の中のメニューバー") }
        let titles = bar.children(matching: .any).allElementsBoundByIndex.map(\.label)
        note("windowmenubar", titles.joined(separator: " / "))
        for (i, label) in titles.enumerated() {
            let item = bar.children(matching: .any).matching(NSPredicate(format: "label == %@", label)).firstMatch
            item.click()
            // 開いたメニュー：項目のすぐ下に出ている、当たり判定のあるメニュー
            let menu = app.menus.allElementsBoundByIndex.first { m in
                m.isHittable && abs(m.frame.minX - item.frame.minX) < 40 && m.frame.minY >= item.frame.maxY - 6
            }
            let window = mainWindow.frame
            XCTAssertNotNil(menu, "窓口の中の「\(label)」を押すとメニューが開く")
            shotRegion(menu.map { window.union($0.frame) } ?? window, String(format: "wmenu%02d-%@", i, slug(label)))
            escape(); escape()
            usleep(500_000)	// 閉じる途中のメニューがあるうちに次の項目へ動くと、動いただけで次のメニューが開き、続けて押すと閉じてしまう
        }
    }

    // MARK: - 3. メニューから開く対話框をすべて（「…」の付いた項目）

    func test3MenuDialogs() throws {
        launch()
        typeSample()
        let baseline = app.windows.count
        // 「…」で終わる項目の道（上部のメニュー > 項目、または > 子菜单 > 項目）を先に集める
        var paths: [[String]] = []
        let tops = app.menuBars.firstMatch.menuBarItems.allElementsBoundByIndex.filter { $0.title != "Apple" }.map(\.title)
        for top in tops {
            let bar = app.menuBars.firstMatch.menuBarItems[top]
            bar.click()
            let menu = bar.menus.firstMatch
            _ = menu.waitForExistence(timeout: 3)
            for item in menu.menuItems.allElementsBoundByIndex {
                if item.menus.count > 0 {
                    for sub in item.menus.firstMatch.menuItems.allElementsBoundByIndex where isDialogItem(sub.title) {
                        paths.append([top, item.title, sub.title])
                    }
                } else if isDialogItem(item.title) {
                    paths.append([top, item.title])
                }
            }
            escape(); escape()
        }
        note("dialog-items", paths.map { $0.joined(separator: " > ") }.joined(separator: "\n"))

        var log = ""
        for (n, path) in paths.enumerated() {
            let name = String(format: "dlg%02d-%@", n, slug(path.last!))
            // 「印刷...」はプリンタを探すので「ローカルネットワーク」の許可を求めるシステムの対話框が出て、後の画面を覆う。最後の test9Print で
            if path.last!.hasPrefix("印刷") && !path.last!.hasPrefix("印刷ページ設定") {
                log += "\(path.joined(separator: " > ")): test9Print で\n"
                continue
            }
            guard clickMenu(path) else {
                log += "\(path.joined(separator: " > ")): 灰色（没有打开）\n"
                continue
            }
            // 対話框が出るのを待つ（シート・NSPanel・窓口が増える・システムのパネル）
            _ = waitFor(timeout: 4) { self.frontDialog(excluding: baseline) != nil }
            usleep(600_000)
            if let dlg = frontDialog(excluding: baseline) {
                shot(dlg, name)
                log += "\(path.joined(separator: " > ")): \(dlg.elementType == .sheet ? "sheet" : dlg.elementType == .dialog ? "dialog" : "window") 「\(dlg.title)」\n"
            } else if let popup = openContextMenu() {
                shotRegion(mainWindow.frame.union(popup.frame), name + "-popup")
                log += "\(path.joined(separator: " > ")): 弹出菜单\n" + describe(popup) + "\n"
                escape()
            } else {
                shot(mainWindow, name + "-nodialog")
                log += "\(path.joined(separator: " > ")): 没有出对话框（窗口的截图）\n"
            }
            closeDialogs(baseline: baseline)
            if !editor.exists { launch(); typeSample() }
        }
        note("dialogs", log)
    }

    /// macOS が足す項目（サービス・自動入力・音声入力）は押さない（システム設定が開く・システムのパネルが落ちる）
    private static let systemItems: Set<String> = ["サービス設定…", "連絡先…", "パスワード…", "クレジットカード…", "音声入力を開始…"]

    private func isDialogItem(_ title: String) -> Bool {
        !Self.systemItems.contains(title)
            && (title.hasSuffix("...") || title.hasSuffix("…") || title.contains("...\t") || title.contains("…\t"))
    }

    /// メニューの道をたどって押す。灰色なら押さずに false
    private func clickMenu(_ path: [String]) -> Bool {
        let bar = app.menuBars.firstMatch.menuBarItems[path[0]]
        bar.click()
        var menu = bar.menus.firstMatch
        guard menu.waitForExistence(timeout: 3) else { escape(); return false }
        for (i, title) in path.dropFirst().enumerated() {
            let item = menu.menuItems[title]
            guard item.exists, item.isEnabled else { escape(); escape(); return false }
            if i == path.count - 2 {
                item.click()
                return true
            }
            item.hover()
            menu = item.menus.firstMatch
            _ = waitFor(timeout: 2) { menu.isHittable }
        }
        return false
    }

    // MARK: - 4. 共通設定：全部のページと、ページのボタンで開く対話框

    func test4CommonSettings() throws {
        launch()
        app.typeKey(",", modifierFlags: .command)
        let common = app.windows["CommonSettings"]
        guard common.waitForExistence(timeout: 5) else { return XCTFail("共通設定が開かない") }
        try settingsPages(common, prefix: "CommonSettingsPage_", name: "common")
        common.buttons["CommonSettingsCancel"].click()
    }

    // MARK: - 5. タイプ別設定：全部のページと、ページのボタンで開く対話框。タイプ別設定一覧

    func test5TypeSettings() throws {
        launch()
        let settings = app.menuBars.menuBarItems["設定"]
        settings.click()
        settings.menuItems.matching(NSPredicate(format: "title BEGINSWITH 'タイプ別設定' AND NOT (title CONTAINS '一覧')")).firstMatch.click()
        let types = app.windows["TypeSettings"]
        guard types.waitForExistence(timeout: 5) else { return XCTFail("タイプ別設定が開かない") }
        try settingsPages(types, prefix: "TypeSettingsPage_", name: "type")
        types.buttons["TypeSettingsCancel"].click()
    }

    /// 各ページの画面、ページの中のポップアップ（種別などの選択肢）、「…」のボタンで開く対話框
    private func settingsPages(_ window: XCUIElement, prefix: String, name: String) throws {
        let pages = window.staticTexts.matching(NSPredicate(format: "identifier BEGINSWITH %@", prefix)).allElementsBoundByIndex.map(\.identifier)
        note(name + "-pages", pages.joined(separator: "\n"))
        let baseline = app.windows.count
        for (i, id) in pages.enumerated() {
            let page = String(id.dropFirst(prefix.count))
            window.staticTexts[id].click()
            usleep(400_000)
            let base = String(format: "%@-p%02d-%@", name, i, slug(page))
            shot(window, base)
            // コントロールの一覧（灰色・値）：一回のスナップショットで（要素ごとに問い合わせると 1 ページ数分かかる）
            note(base, window.debugDescription)
            // ポップアップの選択肢（開いた状態の画面）
            for (j, popup) in window.popUpButtons.allElementsBoundByIndex.enumerated() where popup.isEnabled && popup.isHittable {
                popup.click()
                let menu = popup.menus.firstMatch
                if menu.waitForExistence(timeout: 2) {
                    shotRegion(window.frame.union(menu.frame), base + String(format: "-popup%02d", j))
                }
                escape()
                _ = waitFor(timeout: 1) { !menu.exists }
            }
            // 「…」のボタン（インポート・エクスポートのファイルパネルも）
            let buttons = window.buttons.allElementsBoundByIndex.filter { b in
                let t = b.title
                return b.isEnabled && b.isHittable && (t.hasSuffix("...") || t.hasSuffix("…") || t.hasSuffix(")...") || t == "..." || t.hasPrefix("2〜10"))
            }.map(\.title)
            for (k, title) in buttons.enumerated() {
                let button = window.buttons[title].firstMatch
                guard button.exists, button.isHittable else { continue }
                button.click()
                _ = waitFor(timeout: 3) { self.app.sheets.firstMatch.exists || self.app.dialogs.firstMatch.exists || self.app.windows.count > baseline }
                usleep(600_000)
                let sheet = app.sheets.firstMatch
                var target: XCUIElement?
                if sheet.exists {
                    target = sheet
                } else if app.dialogs.firstMatch.exists {
                    target = app.dialogs.firstMatch
                } else if app.windows.count > baseline {
                    target = app.windows.firstMatch
                }
                if let target {
                    shot(target, base + String(format: "-btn%02d-%@", k, slug(title)))
                } else {
                    shotRegion(window.frame, base + String(format: "-btn%02d-%@-none", k, slug(title)))
                }
                closeSubDialogs(window: window, baseline: baseline)
            }
        }
    }

    /// 設定画面から開いた対話框を閉じる（設定画面は閉じない）
    private func closeSubDialogs(window: XCUIElement, baseline: Int) {
        func clean() -> Bool { !app.sheets.firstMatch.exists && !app.dialogs.firstMatch.exists && app.windows.count <= baseline }
        for _ in 0..<2 where !clean() {
            escape()
            _ = waitFor(timeout: 1.5, clean)
        }
        let names = ["キャンセル", "キャンセル(X)", "閉じる(C)", "閉じる", "Cancel"]
        for _ in 0..<3 where !clean() {
            let top: XCUIElement
            if app.sheets.firstMatch.exists { top = app.sheets.firstMatch } else if app.dialogs.firstMatch.exists { top = app.dialogs.firstMatch } else { top = app.windows.firstMatch }
            guard top.identifier != window.identifier,
                  let button = names.lazy.map({ top.buttons[$0] }).first(where: { $0.exists && $0.isHittable }) else { break }
            button.click()
            _ = waitFor(timeout: 1.5, clean)
        }
        if !clean() { note("closeSubDialogs-\(Date().timeIntervalSince1970)", "对话框没有关掉：windows=\(app.windows.count)") }
    }

    // MARK: - 6. 窓口の表示状態（ツールバー・ファンクションキー・タブ・ステータスバー・ミニマップ・分割・アウトプット等）と右クリックメニュー

    func test6WindowStates() throws {
        launch()
        typeSample()
        shot(mainWindow, "win00-default")
        let toggles: [[String]] = [
            ["設定", "ファンクションキー"], ["設定", "タブバー"], ["設定", "ツールバー"], ["設定", "ステータスバー"], ["設定", "ミニマップ"],
            ["ウィンドウ", "上下に分割"], ["ウィンドウ", "左右に分割"], ["ウィンドウ", "縦横に分割"], ["設定", "ビューモード"],
            ["設定", "右端で折り返す"], ["設定", "指定桁で折り返す"],
        ]
        for (i, t) in toggles.enumerated() {
            guard let title = menuTitle(t) else { note("win-missing-\(i)", t.joined(separator: " > ")); continue }
            _ = clickMenu([t[0]] + title)
            usleep(500_000)
            shot(mainWindow, String(format: "win%02d-%@", i + 1, slug(t[1])))
            // 元に戻す（折り返しは「折り返さない」に）。分割は起動し直す（第 113 步：もう一度選んでも戻らないことがあり、
            // 後の「縦横に分割」がメニューに見つからず、後の截图も 4 つに分かれたままだった）
            if t[1].contains("分割") {
                launch()
                typeSample()
            } else if t[1].contains("折り返す") {
                if let back = menuTitle(["設定", "折り返さない"]) { _ = clickMenu(["設定"] + back) }
            } else if let again = menuTitle(t) {
                _ = clickMenu([t[0]] + again)
            }
            usleep(300_000)
        }
        // アウトプット・アウトライン解析（ドッキング）
        if let out = menuTitle(["ウィンドウ", "アウトプット"]) {
            _ = clickMenu(["ウィンドウ"] + out)
            usleep(800_000)
            let output = app.windows.matching(NSPredicate(format: "title BEGINSWITH 'アウトプット'")).firstMatch
            if output.waitForExistence(timeout: 3) { shot(output, "win20-output"); output.typeKey("w", modifierFlags: .command) }
        }
        mainWindow.click()

        // 検索のハイライト、選択範囲、矩形選択
        editor.click()
        editor.typeKey(XCUIKeyboardKey.home.rawValue, modifierFlags: .command)
        app.typeKey("f", modifierFlags: .command)
        let find = app.comboBoxes["findText"]
        if find.waitForExistence(timeout: 5) {
            find.typeText("return\r")
            usleep(800_000)
            shot(mainWindow, "win21-search-highlight")
            // 見つからないときのメッセージ（分割の別のペインから探したとき）が残ると、後の右クリックが効かない（run3・run4）
            for alert in [app.dialogs.firstMatch, app.sheets.firstMatch] where alert.exists && alert.buttons["OK"].exists {
                alert.buttons["OK"].click()
            }
            if app.comboBoxes["findText"].exists { escape() }
        }
        editor.typeKey(XCUIKeyboardKey.home.rawValue, modifierFlags: .command)
        editor.typeKey(XCUIKeyboardKey.downArrow.rawValue, modifierFlags: .shift)
        editor.typeKey(XCUIKeyboardKey.downArrow.rawValue, modifierFlags: .shift)
        shot(mainWindow, "win22-selection")

        // 右クリックメニュー：編集画面・行番号・ルーラー・ツールバー・ステータスバー・タブ
        rightClickShot(editor, "ctx01-editor", offset: CGVector(dx: 0.5, dy: 0.3))
        if let ruler = app.descendants(matching: .any).matching(identifier: "ruler").allElementsBoundByIndex.first {
            rightClickShot(ruler, "ctx02-ruler", offset: CGVector(dx: 0.3, dy: 0.5))
        }
        let toolbar = app.descendants(matching: .any)["toolbar"]
        if toolbar.exists { rightClickShot(toolbar, "ctx03-toolbar", offset: CGVector(dx: 0.8, dy: 0.5)) }
        let status = app.descendants(matching: .any)["statusBar"]
        if status.exists { rightClickShot(status, "ctx04-statusbar", offset: CGVector(dx: 0.3, dy: 0.5)) }
        if let tabs = menuTitle(["設定", "タブバー"]) { _ = clickMenu(["設定"] + tabs) }
        let tabBar = app.descendants(matching: .any)["tabBar"]
        if tabBar.waitForExistence(timeout: 5) {
            tabBar.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5)).withOffset(CGVector(dx: 40, dy: 0)).rightClick()
            if let menu = openContextMenu() {
                shotRegion(mainWindow.frame.union(menu.frame), "ctx05-tab")
                note("ctx05-tab", describe(menu))
            }
            escape()
        }
        // ツールバーのボタンの説明（ツールチップ）：ボタンの一覧
        note("toolbar-buttons", toolbar.buttons.allElementsBoundByIndex.map { "\($0.label)\t\($0.isEnabled ? "" : "[灰]")" }.joined(separator: "\n"))
        let fkeys = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'functionKey.'")).allElementsBoundByIndex
        note("functionkeys", fkeys.map { "\($0.identifier)\t\($0.label)" }.joined(separator: "\n"))
        let statusTexts = app.staticTexts.matching(NSPredicate(format: "identifier BEGINSWITH 'statusBar.'")).allElementsBoundByIndex
        note("statusbar", statusTexts.map { "\($0.identifier)\t\($0.value as? String ?? "")" }.joined(separator: "\n"))
    }

    // MARK: - 7. Grep の結果・アウトライン解析・ファイルツリー・ブックマーク（結果の窓口）

    func test7ResultWindows() throws {
        launch()
        typeSample()
        app.typeKey("s", modifierFlags: .command)
        usleep(800_000)
        // アウトライン解析
        if let outline = menuTitle(["検索", "アウトライン解析"]) {
            _ = clickMenu(["検索"] + outline)
            usleep(1_200_000)
            shot(mainWindow, "res01-outline-docked")
            if app.dialogs.firstMatch.exists { shot(app.dialogs.firstMatch, "res01-outline-panel") }
            closeDialogs(baseline: 1)
        }
        // Grep：「return」を検索場所（テスト用のフォルダー）で
        if let grep = menuTitle(["検索", "Grep..."]) ?? menuTitle(["検索", "Grep"]) {
            let before = app.windows.count
            _ = clickMenu(["検索"] + grep)
            let text = app.comboBoxes.firstMatch
            if text.waitForExistence(timeout: 5) {
                text.click()
                text.typeKey("a", modifierFlags: .command)
                text.typeText("return")
                let run = app.buttons["検索(F)"].firstMatch.exists ? app.buttons["検索(F)"].firstMatch : app.buttons["検索"].firstMatch
                run.click()
                _ = waitFor(timeout: 10) { self.app.windows.count > before }
                usleep(2_000_000)
                shot(app.windows.firstMatch, "res02-grep-result")
            }
        }
    }

    // MARK: - 9. 印刷（最後に：プリンタを探すとシステムの「ローカルネットワーク」の許可の対話框が出ることがある）

    func test9Print() throws {
        launch()
        typeSample()
        let baseline = app.windows.count
        for title in ["印刷プレビュー", "印刷..."] {
            guard let path = menuTitle(["ファイル", title]) else { note("print-missing-" + slug(title), title); continue }
            _ = clickMenu(["ファイル"] + path)
            _ = waitFor(timeout: 4) { self.frontDialog(excluding: baseline) != nil }
            usleep(1_500_000)
            shot(frontDialog(excluding: baseline) ?? mainWindow, "print-" + slug(title))
            closeDialogs(baseline: baseline)
        }
    }

    // MARK: - 共通の手順

    /// sample.cpp に色分けを見る C++ のコード（コメント・文字列・キーワード・数字・全角空白・TAB）
    /// キーで打たずに、測試用の剪贴板から貼り付ける。XCUITest は ASCII でない文字を ⌥ を押しながら 16 進数で打つので、
    /// ⌥ を続けて 2 回押すと開くほかの App（Claude のクイック入力）が前に出て、残りの文字がそちらに入ることがあった（第 8 次全面测试）
    private func typeSample() {
        let board = NSPasteboard(name: NSPasteboard.Name("jp.sakura-editor.uitesting"))
        board.clearContents()
        board.setString("// sample コメント\n#include <stdio.h>\n/* block */\nint main(void)\n{\n\tprintf(\"hello\\n\");\t// TAB\n\treturn 0;\u{3000}// 全角空白\n}\n", forType: .string)
        editor.click()
        editor.typeKey("a", modifierFlags: .command)
        editor.typeKey("v", modifierFlags: .command)
        usleep(300_000)
    }

    /// メニューの中で、名前に keyword を含む項目の道（子菜单の中も探す）
    private func menuTitle(_ t: [String]) -> [String]? {
        let bar = app.menuBars.firstMatch.menuBarItems[t[0]]
        bar.click()
        let menu = bar.menus.firstMatch
        defer { escape(); escape() }
        guard menu.waitForExistence(timeout: 3) else { return nil }
        let keyword = t[1]
        for item in menu.menuItems.allElementsBoundByIndex {
            if item.title.contains(keyword) { return [item.title] }
            if item.menus.count > 0, let sub = item.menus.firstMatch.menuItems.allElementsBoundByIndex.first(where: { $0.title.contains(keyword) }) {
                return [item.title, sub.title]
            }
        }
        return nil
    }

    /// 右クリックで出たメニュー（メニューバーのメニューではなく、画面に出ていて項目のあるもの）
    private func openContextMenu() -> XCUIElement? {
        var found: XCUIElement?
        _ = waitFor(timeout: 4) {
            // 開いているメニューだけ大きさがある（メニューバーの閉じたメニューは 0）。isHittable は右クリックメニューで false になることがあるので見ない
            found = self.app.menus.allElementsBoundByIndex.first { m in
                m.frame.width > 20 && m.frame.height > 20 && m.menuItems.count > 0
            }
            return found != nil
        }
        return found
    }

    private func rightClickShot(_ element: XCUIElement, _ name: String, offset: CGVector) {
        if offset == CGVector(dx: 0.5, dy: 0.5) { element.rightClick() } else { element.coordinate(withNormalizedOffset: offset).rightClick() }
        if let menu = openContextMenu() {
            shotRegion(mainWindow.frame.union(menu.frame), name)
            note(name, describe(menu))
        } else {
            shot(mainWindow, name + "-nomenu")	// 窓口の外を写すとデスクトップが写るので窓口だけ
            note(name + "-nomenu", "menus: " + app.menus.allElementsBoundByIndex.map { "\($0.frame)" }.joined(separator: " "))
        }
        escape()
        usleep(300_000)
    }
}
