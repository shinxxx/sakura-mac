// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge
import XCTest

/// 第 64 步（和 Windows 版全面对照）：Mac 版の画面と設定を Windows 版（macos/tools/compare64/windows-dump.ps1）と同じ形で書き出す。
///
/// 比べるのは macos/tools/compare64/compare.py。ここは書き出すだけで、差があっても失敗にしない（差別表に書く）。
/// 環境変数 SAKURA_STEP64_DUMP があるときだけ動く（xcodebuild では TEST_RUNNER_SAKURA_STEP64_DUMP=1）。
/// 出力先は SAKURA_STEP64_OUT（ないときは $TMPDIR/sakura-step64-mac）。
///   default.ini      : 何もない所から起動した核心库が保存する sakura.ini
///   menu-main.txt    : メインメニュー（項目・区切線・灰色・機能番号）
///   toolbar.txt      : ツールバーのボタン
///   dialogs/<名前>.txt・.png : 機能番号で開く対話框・共通設定・タイプ別設定の全ページ
final class Step64DumpTests: XCTestCase {
    static var outDir: URL {
        if let path = ProcessInfo.processInfo.environment["SAKURA_STEP64_OUT"] { return URL(fileURLWithPath: path) }
        return FileManager.default.temporaryDirectory.appendingPathComponent("sakura-step64-mac")
    }
    private var dialogDir: URL { Self.outDir.appendingPathComponent("dialogs") }
    private var documents: [SakuraDocument] = []
    private var sample: URL!

    override func setUpWithError() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["SAKURA_STEP64_DUMP"] != nil, "第 64 步の書き出し（SAKURA_STEP64_DUMP）")
        _ = TestCore.home
        _ = NSApplication.shared
        OutlineWindowController.hidesOnDeactivate = false
        try FileManager.default.createDirectory(at: dialogDir, withIntermediateDirectories: true)
        print("第 64 步の書き出し：\(Self.outDir.path)")
        // Windows 版と同じ文書（windows-dump.ps1 の sample.cpp）
        sample = TestCore.home.appendingPathComponent("step64/sample.cpp")
        try FileManager.default.createDirectory(at: sample.deletingLastPathComponent(), withIntermediateDirectories: true)
        try "// sample\r\n#include <stdio.h>\r\nint main(void)\r\n{\r\n\tprintf(\"hello\\n\");\r\n\treturn 0;\r\n}\r\n"
            .write(to: sample, atomically: true, encoding: .utf8)
    }

    override func tearDown() {
        for document in documents { document.close() }
        documents = []
        for window in NSApp.windows where window.isVisible { window.orderOut(nil) }
    }

    private func write(_ lines: [String], _ name: String, in dir: URL? = nil) throws {
        try (lines.joined(separator: "\n") + "\n").write(to: (dir ?? Self.outDir).appendingPathComponent(name), atomically: true, encoding: .utf8)
    }

    private func openSample() throws -> EditorTextView {
        let document = try SakuraDocument(contentsOf: sample, ofType: "public.plain-text")
        // ウィンドウ一覧・DIFF の「他の編集中のファイル」に出るように App の書類に入れる（ふつうに開いたときと同じ）
        NSDocumentController.shared.addDocument(document)
        document.makeWindowControllers()
        documents.append(document)
        document.showWindows()
        let view = try XCTUnwrap(document.editorWindowController?.textView)
        view.window?.makeFirstResponder(view)
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        return view
    }

    // MARK: - 既定の sakura.ini（最初に。ほかのテストが設定を変える前）

    func test0DefaultIni() throws {
        XCTAssertTrue(EditorCore.saveSettings())
        let path = EditorCore.settingsFilePath
        let target = Self.outDir.appendingPathComponent("default.ini")
        try? FileManager.default.removeItem(at: target)
        try FileManager.default.copyItem(atPath: path, toPath: target.path)
    }

    // MARK: - メインメニュー

    func testMainMenu() throws {
        let view = try openSample()
        let menu = MainMenuBuilder.build(installingAppMenus: false)
        var lines = ["== sample.cpp"]
        Self.dumpMenu(menu, indent: "", view: view, into: &lines)
        try write(lines, "menu-main.txt")
    }

    static func dumpMenu(_ menu: NSMenu, indent: String, view: EditorTextView, into lines: inout [String]) {
        menu.delegate?.menuNeedsUpdate?(menu)
        for item in menu.items {
            if item.isSeparatorItem { lines.append(indent + "----"); continue }
            // 第 67 步：先に判定する（validateMenuItem で状態の名前に変わる。原版 SetMenuFuncSel）
            let enabled = item.submenu == nil || (item.action != nil && item.target != nil) ? Self.isEnabled(item, view: view) : true
            var s = indent + Self.esc(item.title)
            if !item.keyEquivalent.isEmpty { s += "\\t" + Self.keyText(item) }
            if let submenu = item.submenu {
                // 子菜单の灰色（第 67 步：登録済みマクロ。原版 CheckFreeSubMenu）
                lines.append(s + (enabled ? "" : " [grayed]") + " >")
                Self.dumpMenu(submenu, indent: indent + "  ", view: view, into: &lines)
                continue
            }
            if !enabled { s += " [grayed]" }
            if item.state == .on { s += " [checked]" }
            lines.append(s + " #\(item.tag)")
        }
    }

    /// 応答チェーン（編集画面 → 窓口 → 書類 → 書類コントローラ → App）で動作を持つものの validateMenuItem
    static func isEnabled(_ item: NSMenuItem, view: EditorTextView) -> Bool {
        guard let action = item.action else { return false }
        var chain: [AnyObject] = []
        if let target = item.target { chain.append(target as AnyObject) }
        var responder: NSResponder? = view
        while let r = responder { chain.append(r); responder = r.nextResponder }
        if let window = view.window {
            if let controller = window.windowController { chain.append(controller) }
            if let document = window.windowController?.document { chain.append(document as AnyObject) }
        }
        chain.append(NSDocumentController.shared)
        chain.append(NSApp)
        if let delegate = NSApp.delegate { chain.append(delegate) }
        for object in chain where object.responds(to: action) {
            if let validator = object as? NSMenuItemValidation { return validator.validateMenuItem(item) }
            if let validator = object as? NSUserInterfaceValidations { return validator.validateUserInterfaceItem(item) }
            return true
        }
        return false
    }

    static func keyText(_ item: NSMenuItem) -> String {
        var s = ""
        let m = item.keyEquivalentModifierMask
        if m.contains(.control) { s += "⌃" }
        if m.contains(.option) { s += "⌥" }
        if m.contains(.shift) { s += "⇧" }
        if m.contains(.command) { s += "⌘" }
        return s + item.keyEquivalent.uppercased()
    }

    // MARK: - ツールバー・窓口

    func testToolbar() throws {
        let view = try openSample()
        let window = try XCTUnwrap(view.window)
        var lines: [String] = []
        if let toolbar = Self.find(window.contentView, EditorToolbarView.self) {
            lines = Self.dumpView(toolbar, scale: nil)
        } else {
            lines = ["none"]
        }
        try write(lines, "toolbar.txt")
        try Self.shot(window, Self.outDir.appendingPathComponent("editor-window.png"))
        var children: [String] = []
        for sub in window.contentView?.subviews ?? [] {
            children.append("child class=\(type(of: sub)) visible=\(sub.isHidden ? 0 : 1) size=\(Int(sub.frame.width)),\(Int(sub.frame.height)) id=\(sub.accessibilityIdentifier())")
        }
        try write(children, "editor-children.txt")
    }

    static func find<T: NSView>(_ root: NSView?, _ type: T.Type) -> T? {
        guard let root else { return nil }
        if let v = root as? T { return v }
        for sub in root.subviews { if let v = find(sub, type) { return v } }
        return nil
    }

    // MARK: - 対話框

    /// windows-dump.ps1 の $dialogCommands と同じ
    static let dialogCommands: [(String, Int)] = [
        ("F_OPTION", 31112), ("F_OPTION_TYPE", 31111), ("F_TYPE_LIST", 31110),
        ("F_SEARCH_DIALOG", 30901), ("F_REPLACE_DIALOG", 30904), ("F_GREP_DIALOG", 30910), ("F_GREP_REPLACE_DLG", 30912),
        ("F_JUMP_DIALOG", 30920), ("F_OUTLINE", 30930), ("F_FILETREE", 30990), ("F_COMPARE", 30950), ("F_DIFF_DIALOG", 30976),
        ("F_PRINT_PAGESETUP", 30152), ("F_FAVORITE", 31113), ("F_CTRL_CODE_DIALOG", 30792), ("F_CHG_CHARSET", 31010),
        ("F_PROPERTY_FILE", 30190), ("F_ABOUT", 31455), ("F_TAGJUMP_KEYWORD", 30946), ("F_DLGWINLIST", 31337),
        ("F_PROFILEMGR", 30191), ("F_BOOKMARK_VIEW", 30974), ("F_EXECMD_DIALOG", 31270), ("F_TAGS_MAKE", 30943),
        ("F_DIFF", 30977), ("F_TAGJUMP", 30940), ("F_EXECKEYMACRO", 31253), ("F_PRINT_PREVIEW", 30151),
    ]

    func testDialogs() throws {
        for (name, code) in Self.dialogCommands {
            let view = try openSample()
            try dumpCommand(name, code, view: view)
            for document in documents { document.close() }
            documents = []
        }
    }

    /// windows-dump.ps1 の $subDialogs と同じ：属性表のページのボタンで開く対話框（名前、機能番号、ページ、ボタンの ID）
    static let subDialogs: [(String, Int, Int, String)] = [
        ("IDD_WINPOSSIZE", 31112, 1, "IDC_BUTTON_WINSIZE"),
        ("IDD_SAMECOLOR", 31111, 1, "IDC_BUTTON_SAMETEXTCOLOR"),
        ("IDD_DIALOG_KEYWORD_SELECT", 31111, 1, "IDC_BUTTON_KEYWORD_SELECT"),
        ("IDD_PLUGIN_OPTION", 31112, 17, "IDC_PLUGIN_OPTION"),
    ]

    func testSubDialogs() throws {
        for (name, code, pageIndex, buttonID) in Self.subDialogs {
            let view = try openSample()
            let before = Set(NSApp.windows.filter(\.isVisible).map(ObjectIdentifier.init))
            _ = CommandTable.perform(code, from: view)
            RunLoop.main.run(until: Date().addingTimeInterval(0.5))
            let sheetWindow = NSApp.windows.first { $0.isVisible && !before.contains(ObjectIdentifier($0)) && $0.windowController is PropSheetWindowController }
            var lines = ["dialog \(name)", "none"]
            if let window = sheetWindow, let sheet = window.windowController as? PropSheetWindowController, pageIndex < sheet.pageCount {
                sheet.showPage(pageIndex)
                let page = sheet.page(pageIndex)
                if let button = Self.findIdentifier(page.view, buttonID) as? NSButton, button.isEnabled {
                    var captured: [String]?
                    var capturedWindow: NSWindow?
                    let timer = Timer(timeInterval: 0.3, repeats: true) { [weak self] _ in
                        MainActor.assumeIsolated {
                            guard captured == nil, let modal = NSApp.modalWindow, modal !== window else { return }
                            captured = self?.dumpWindow(name, modal)
                            capturedWindow = modal
                            NSApp.stopModal()
                        }
                    }
                    RunLoop.main.add(timer, forMode: .common)
                    button.performClick(nil)
                    RunLoop.main.run(until: Date().addingTimeInterval(0.8))
                    timer.invalidate()
                    capturedWindow?.orderOut(nil)
                    if captured == nil, let attached = window.attachedSheet {
                        captured = dumpWindow(name, attached)
                        window.endSheet(attached)
                    }
                    lines = captured ?? ["dialog \(name)", "none"]
                } else {
                    lines = ["dialog \(name)", "none (button \(buttonID) not found or disabled)"]
                }
                sheet.cancel(nil)
                window.orderOut(nil)
            }
            try write(lines, "\(name).txt", in: dialogDir)
            for document in documents { document.close() }
            documents = []
        }
    }

    private static func findIdentifier(_ root: NSView, _ id: String) -> NSView? {
        if root.identifier?.rawValue == id || root.accessibilityIdentifier() == id { return root }
        for sub in root.subviews { if let v = findIdentifier(sub, id) { return v } }
        return nil
    }

    /// 命令を実行して、出てきた窓口（モーダルならモーダルの中で）を書く
    private func dumpCommand(_ name: String, _ code: Int, view: EditorTextView) throws {
        let before = Set(NSApp.windows.filter(\.isVisible).map(ObjectIdentifier.init))
        var captured: [String]?
        var capturedWindow: NSWindow?
        let timer = Timer(timeInterval: 0.3, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard captured == nil, let modal = NSApp.modalWindow else { return }
                captured = self?.dumpWindow(name, modal)
                capturedWindow = modal
                NSApp.stopModal()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        let performed = CommandTable.perform(code, from: view)
        RunLoop.main.run(until: Date().addingTimeInterval(0.8))
        timer.invalidate()
        capturedWindow?.orderOut(nil)
        if captured == nil, let sheet = view.window?.attachedSheet {
            captured = dumpWindow(name, sheet)
            view.window?.endSheet(sheet)
        }
        if captured == nil {
            let new = NSApp.windows.filter { $0.isVisible && !before.contains(ObjectIdentifier($0)) && $0 !== view.window }
            if let window = new.first {
                captured = dumpWindow(name, window)
                if let sheet = window.windowController as? PropSheetWindowController { sheet.cancel(nil) }
                for w in new { w.orderOut(nil); w.close() }
            }
        }
        try write(captured ?? ["dialog \(name)", performed ? "none" : "none (no command)"], "\(name).txt", in: dialogDir)
    }

    /// 窓口を書く（属性表ならページごと）
    private func dumpWindow(_ name: String, _ window: NSWindow) -> [String] {
        var lines = ["dialog \(name)", "title \(Self.esc(window.title))", "class \(type(of: window.windowController ?? NSObject()))"]
        if let sheet = window.windowController as? PropSheetWindowController {
            lines.append("sheet pages=\(sheet.pageCount)")
            for i in 0..<sheet.pageCount {
                sheet.showPage(i)
                let page = sheet.page(i)
                lines.append("page \(i) \(Self.esc(sheet.dialogs.pages[i].title ?? sheet.pageName(i)))")
                // 第 70 步（差異表 49・50）：書き出しはツリーを全部開くので、画面はその前に撮る
                try? Self.shot(window, dialogDir.appendingPathComponent(String(format: "%@-p%02d.png", name, i)))
                lines += Self.dumpView(page.view, scale: (PropPage.scaleX, PropPage.scale))
            }
        } else if let content = window.contentView {
            // PropPage の対話框（原版のテンプレート）なら対話框単位も
            let isProp = Self.find(content, PropFlippedView.self) != nil
            try? Self.shot(window, dialogDir.appendingPathComponent("\(name).png"))
            lines += Self.dumpView(content, scale: isProp ? (PropPage.scaleX, PropPage.scale) : nil)
        }
        if let favorite = FavoriteDialog.current, favorite.window === window { lines = Self.fillFavoriteTabs(lines, favorite) }
        return lines
    }

    /// 第 68 步：履歴とお気に入りの管理：Mac 版は一覧が 1 つ（タブで中身を入れ替える）。原版はタブごとに ListView があり、
    /// 隠れたタブの一覧も書かれるので、2 番目からのタブの一覧（IDC_LIST_FAVORITE_*）の行を入れる
    static func fillFavoriteTabs(_ lines: [String], _ dialog: FavoriteDialog) -> [String] {
        var result: [String] = []
        for line in lines {
            if let tab = FavoriteDialog.listIDs.indices.dropFirst().first(where: { line.hasPrefix("ctrl id=\(FavoriteDialog.listIDs[$0]) ") }) {
                let rows = dialog.rowTexts(tab: tab)
                result.append(line.replacingOccurrences(of: #"count=\d+$"#, with: "count=\(rows.count)", options: .regularExpression))
                result += rows.map { "  row " + esc($0) }
            } else {
                result.append(line)
            }
        }
        return result
    }

    static func shot(_ window: NSWindow, _ url: URL) throws {
        guard let view = window.contentView else { return }
        view.layoutSubtreeIfNeeded()
        view.display()
        // cacheDisplay だけでは窓口の地が透明（黒く見える）、PDF ではボタン・チェックボックスが描かれないので、
        // cacheDisplay の画像を窓口の地の色の上に重ねる（第 64 步）
        guard let cached = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: cached)
        let image = NSImage(size: view.bounds.size)
        image.addRepresentation(cached)
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: cached.pixelsWide, pixelsHigh: cached.pixelsHigh,
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return }
        rep.size = view.bounds.size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSColor.windowBackgroundColor.setFill()
        NSRect(origin: .zero, size: view.bounds.size).fill()
        image.draw(in: NSRect(origin: .zero, size: view.bounds.size), from: .zero, operation: .sourceOver, fraction: 1)
        NSGraphicsContext.restoreGraphicsState()
        try rep.representation(using: .png, properties: [:])?.write(to: url)
    }

    // MARK: - マクロ（WindowsCompare64*.js）

    /// MacroSamples/WindowsCompare64*.js を実行し、結果の文書とメッセージボックスの文字を macros/<名前>.txt に書く。
    /// %DATA% はマクロ用のデータ（compare64/data を一時フォルダーにコピーしたもの）、%OUT% は書き出すフォルダー（Windows 版も同じ置き換え）
    /// 第 69 步：実行するマクロの名前の始め（SAKURA_STEP64_MACROS。既定は WindowsCompare64。第 69 步の CI は WindowsCompare69）
    static var macroPrefix: String { ProcessInfo.processInfo.environment["SAKURA_STEP64_MACROS"] ?? "WindowsCompare64" }

    func testMacros() throws {
        let macroDir = Self.outDir.appendingPathComponent("macros")
        try FileManager.default.createDirectory(at: macroDir, withIntermediateDirectories: true)
        let samples = try XCTUnwrap(Bundle(for: Self.self).resourceURL?.appendingPathComponent("MacroSamples"))
        let names = try FileManager.default.contentsOfDirectory(atPath: samples.path)
            .filter { $0.hasPrefix(Self.macroPrefix) && $0.hasSuffix(".js") }.sorted()
        let data = TestCore.home.appendingPathComponent("step64/data")
        try? FileManager.default.removeItem(at: data)
        if FileManager.default.fileExists(atPath: samples.appendingPathComponent("compare64-data").path) {
            try FileManager.default.copyItem(at: samples.appendingPathComponent("compare64-data"), to: data)
        } else {
            try FileManager.default.createDirectory(at: data, withIntermediateDirectories: true)
        }
        var dialogs: [String] = []
        let saved = (MacroHost.showError, MacroHost.messageBox, MacroHost.inputBox, MacroHost.showWarning, JSMacroRunner.popup, EditorTextView.messageHandler,
                     SakuraDocument.askUsePreviousEncoding, SakuraDocument.macroCloseQuestion)
        defer {
            SakuraDocument.macroCloseQuestion = saved.7
            MacroHost.showError = saved.0; MacroHost.messageBox = saved.1; MacroHost.inputBox = saved.2
            MacroHost.showWarning = saved.3; JSMacroRunner.popup = saved.4; EditorTextView.messageHandler = saved.5
            SakuraDocument.askUsePreviousEncoding = saved.6
        }
        func line(_ s: String) -> String { s.replacingOccurrences(of: "\r\n", with: "<LF>").replacingOccurrences(of: "\n", with: "<LF>") }
        MacroHost.showError = { title, message in dialogs.append("dialog=" + line(message)); _ = title }
        MacroHost.messageBox = { message, type in
            dialogs.append("dialog=" + line(message))
            // Windows 版の CI と同じ「最初のボタン」の答え（MB_OK・OKCANCEL → IDOK、ABORTRETRYIGNORE → IDABORT、YESNO(CANCEL) → IDYES、RETRYCANCEL → IDRETRY）
            return [0: 1, 1: 1, 2: 3, 3: 6, 4: 6, 5: 4][type & 0x0F] ?? 1
        }
        // 本物の inputBox と同じく最大長（UTF-16 の数）で切る
        MacroHost.inputBox = { message, def, max in
            dialogs.append("dialog=" + line(message))
            let utf16 = Array(def.utf16.prefix(max))
            return String(utf16CodeUnits: utf16, count: utf16.count)
        }
        // 第 65 步：宏 FileOpen は本物の処理（無題・未変更の窓口に読む）。前回と違う文字コードの問い合わせ（原版 STR_ERR_DLGEDITDOC6）は
        // Windows の CI と同じく文字を記録して「はい」（前回の文字コード）
        SakuraDocument.askUsePreviousEncoding = { path, current, previous in
            let currentName = EditorCore.name(ofEncoding: current), previousName = EditorCore.name(ofEncoding: previous)
            dialogs.append("dialog=" + line(String(
                format: "%@\n\nこのファイルを文字コード %@ で開こうとしていますが、前回は別の文字コード %@ で開かれています。\n前回と同じ文字コードを使いますか？\n\n・[はい(Y)]  ＝%@\n・[いいえ(N)]＝%@\n",
                path, currentName, previousName, previousName, currentName)))
            return true
        }
        // 第 103 步：マクロの FileClose の保存確認（原版 OnFileClose の MB_YESNOCANCEL）。Windows の CI と同じく最初のボタン（はい）
        SakuraDocument.macroCloseQuestion = { message in
            dialogs.append("dialog=" + line(message))
            return 6
        }
        MacroHost.showWarning = { message in dialogs.append("dialog=" + line(message)) }
        JSMacroRunner.popup = { text, _, title, _ in dialogs.append("dialog=" + line(text)); _ = title; return 1 }
        EditorTextView.messageHandler = { if let text = $0 { dialogs.append("dialog=" + line(text)) } }
        for name in names {
            let base = (name as NSString).deletingPathExtension
            let out = macroDir.appendingPathComponent(base)
            try? FileManager.default.removeItem(at: out)
            try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
            var source = try String(contentsOf: samples.appendingPathComponent(name), encoding: .utf8)
            source = source.replacingOccurrences(of: "%DATA%", with: data.path).replacingOccurrences(of: "%OUT%", with: out.path)
            let macro = TestCore.home.appendingPathComponent("step64/" + name)
            try source.write(to: macro, atomically: true, encoding: .utf8)
            // 第 73 步：頭の「// SAKURA-INI: 節<TAB>キー<TAB>値」の設定を入れて実行し、終わったら戻す
            // （Windows 版は compare73/apply_ini73.py でその設定を入れた sakura.ini で起動する）
            let restore = Self.applyIniOverrides(source)
            defer { Self.restoreIniOverrides(restore) }
            let document = SakuraDocument()
            NSDocumentController.shared.addDocument(document)
            document.makeWindowControllers()
            documents.append(document)
            document.showWindows()
            let view = try XCTUnwrap(document.editorWindowController?.textView)
            view.window?.makeFirstResponder(view)
            // 画面の行数を Windows の CI（既定の大きさの窓口）と同じ 27 行にする（ページ・半ページの移動量を同じにする）
            if let window = view.window {
                for _ in 0..<3 where view.viewRowCount != 27 {
                    var frame = window.frame
                    frame.size.height += CGFloat(27 - view.viewRowCount) * view.lineHeight
                    window.setFrame(frame, display: true)
                    view.superview?.layoutSubtreeIfNeeded()
                }
            }
            dialogs = []
            // マクロの中で出る確認（保存時の文字コード・改行コードの確認、文字コードの指定の確認など）：
            // Windows の CI と同じく文字を記録して最初のボタン（はい・OK）で閉じる。モーダル（runModal）もシートも
            let started = Date()
            var lastReport = Date()
            let timer = Timer(timeInterval: 0.3, repeats: true) { _ in
                MainActor.assumeIsolated {
                    // 止まったときの手がかり（1 分ごとに今の窓口をログへ）。5 分（編集命令の 69A* は 40 分。第 79 步は 10 分。第 81 步でマクロの呼び出しを速くした）を過ぎたら「マクロ実行中」の中断を押す
                    if Date().timeIntervalSince(lastReport) >= 60 {
                        lastReport = Date()
                        let elapsed = Int(Date().timeIntervalSince(started))
                        let windows = NSApp.windows.filter { $0.isVisible }.map { "\(type(of: $0))[\($0.title)]" + (Self.alertText($0).isEmpty ? "" : "{" + line(String(Self.alertText($0).prefix(120))) + "}") }
                        print("STEP64-MACRO-WAIT \(name) \(elapsed)s modal=\(NSApp.modalWindow.map { "\(type(of: $0))[\($0.title)]" } ?? "-") windows=\(windows.joined(separator: " | "))")
                        // 第 64 步のマクロ（compare64-check が全部の結果を見る）は中断しない。第 69 步は止まったものだけ中断する
                        if let limit = Self.macroTimeLimits.first(where: { name.contains($0.key) })?.seconds, elapsed >= limit {
                            for window in NSApp.windows where window.isVisible && Self.alertText(window).hasPrefix("マクロ実行中") {
                                func buttons(_ v: NSView) -> [NSButton] { ((v as? NSButton).map { [$0] } ?? []) + v.subviews.flatMap(buttons) }
                                if let content = window.contentView { buttons(content).first?.performClick(nil) }
                                print("STEP64-MACRO-WAIT \(name) cancel")
                            }
                        }
                    }
                    // 「マクロ実行中・・・」（原版 IDD_MACRORUNNING。Windows の CI も閉じない）は除く
                    if let modal = NSApp.modalWindow, !Self.alertText(modal).hasPrefix("マクロ実行中") {
                        dialogs.append("dialog=" + line(Self.alertText(modal)))
                        NSApp.stopModal(withCode: .alertFirstButtonReturn)
                        modal.orderOut(nil)
                    }
                    for window in NSApp.windows {
                        if let sheet = window.attachedSheet, !Self.alertText(sheet).hasPrefix("マクロ実行中") {
                            dialogs.append("dialog=" + line(Self.alertText(sheet)))
                            window.endSheet(sheet, returnCode: .alertFirstButtonReturn)
                        }
                    }
                }
            }
            RunLoop.main.add(timer, forMode: .common)
            RunLoop.main.add(timer, forMode: .modalPanel)
            defer { timer.invalidate() }
            view.execExternalMacro(path: macro.path, type: nil)
            // 第 84 步：マクロごとの実行時間（報告に書く）
            print(String(format: "STEP64-MACRO-TIME %@ %.1fs", name, Date().timeIntervalSince(started)))
            RunLoop.main.run(until: Date().addingTimeInterval(0.3))
            timer.invalidate()
            var lines = view.document.text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
            if lines.last == "" { lines.removeLast() }
            lines += dialogs
            // マクロが %OUT% に書いたファイルのバイト（compare64-windows と同じ形：名前順、512 バイトまで 16 進）
            let written = try FileManager.default.contentsOfDirectory(atPath: out.path).filter { $0 != base + ".txt" }.sorted()
            for file in written {
                var isFolder: ObjCBool = false	// バックアップのマクロはフォルダも作る（compare_backup.py は files.txt で比べる）
                if FileManager.default.fileExists(atPath: out.appendingPathComponent(file).path, isDirectory: &isFolder), isFolder.boolValue { continue }
                let bytes = try Data(contentsOf: out.appendingPathComponent(file))
                lines.append("file=\(file) size=\(bytes.count) hex=" + bytes.prefix(512).map { String(format: "%02x", $0) }.joined())
            }
            try write(lines, base + ".txt", in: out)
            for document in documents { document.close() }
            documents = []
        }
    }

    /// 止まったマクロを中断するまでの秒（名前に key を含む最初のもの。第 64 步のマクロは compare64-check が全部の結果を見るので中断しない）
    static let macroTimeLimits: [(key: String, seconds: Int)] = [
        ("69A", 2400), ("Compare69", 300), ("Compare73", 600), ("Compare75", 900), ("Compare77", 900),
        ("Compare79", 600), ("Compare82", 600), ("Compare84", 600), ("Compare86", 600), ("Compare88", 600), ("Compare90", 600), ("Compare92", 600), ("Compare94", 600), ("Compare96", 600), ("Compare98", 600), ("Compare100", 600), ("Compare102", 600), ("Compare104", 600), ("Compare106", 600),
    ]

    /// 第 73 步：マクロの頭の「// SAKURA-INI: 節<TAB>キー<TAB>値」を共通設定・タイプ別設定に入れる。戻すための前の値を返す
    static func applyIniOverrides(_ source: String) -> [(section: String, key: String, value: String)] {
        var items: [(section: String, key: String, value: String)] = []
        for line in source.components(separatedBy: "\n") where line.hasPrefix("// SAKURA-INI: ") {
            let parts = line.dropFirst("// SAKURA-INI: ".count).trimmingCharacters(in: .newlines).components(separatedBy: "\t")
            guard parts.count >= 3 else { continue }
            items.append((parts[0], parts[1], parts[2...].joined(separator: "\t")))
        }
        guard !items.isEmpty else { return [] }
        var before: [(section: String, key: String, value: String)] = []
        for item in items {
            before.append((item.section, item.key, EditorCore.commonSetting(section: item.section, key: item.key) ?? ""))
        }
        var bySection: [String: [String: String]] = [:]
        var order: [String] = []
        for item in items {
            if bySection[item.section] == nil { order.append(item.section) }
            bySection[item.section, default: [:]][item.key] = item.value
        }
        for section in order {
            let ok = EditorCore.setCommonSettings(bySection[section] ?? [:], section: section)
            print("STEP73-INI [\(section)] \(bySection[section] ?? [:]) ok=\(ok)")
        }
        NotificationCenter.default.post(name: EditorTextView.commonSettingsDidChangeNotification, object: nil)
        return before
    }

    static func restoreIniOverrides(_ before: [(section: String, key: String, value: String)]) {
        guard !before.isEmpty else { return }
        for item in before.reversed() {
            _ = EditorCore.setCommonSetting(item.value, section: item.section, key: item.key)
        }
        NotificationCenter.default.post(name: EditorTextView.commonSettingsDidChangeNotification, object: nil)
    }

    /// メッセージボックス（NSAlert）の文字：押しボタン以外の文字を上から順に改行でつなぐ
    static func alertText(_ window: NSWindow) -> String {
        var texts: [String] = []
        func walk(_ v: NSView) {
            if let field = v as? NSTextField, !field.isEditable, !field.stringValue.isEmpty, !field.isHidden { texts.append(field.stringValue) }
            for sub in v.subviews { walk(sub) }
        }
        if let content = window.contentView { walk(content) }
        return texts.joined(separator: "\n")
    }

    // MARK: - 控件を行に

    /// root の中の控件（windows-dump.ps1 の Dump-Controls と同じ形）。scale は対話框単位 → 点（横、縦）
    static func dumpView(_ root: NSView, scale: (CGFloat, CGFloat)?) -> [String] {
        var lines = ["size pt=\(Int(root.bounds.width)),\(Int(root.bounds.height))" + (scale.map { String(format: " dlu=%.1f,%.1f", root.bounds.width / $0.0, root.bounds.height / $0.1) } ?? "")]
        var keyViews: [NSView] = []
        walk(root, root: root, scale: scale, lines: &lines, keyViews: &keyViews)
        // Tab キーの順（nextValidKeyView）
        var order: [String] = []
        if let first = keyViews.first {
            var v: NSView? = first
            var seen = Set<ObjectIdentifier>()
            while let view = v, !seen.contains(ObjectIdentifier(view)), view.isDescendant(of: root) {
                seen.insert(ObjectIdentifier(view))
                order.append(idOf(view))
                v = view.nextValidKeyView
            }
        }
        lines.append("taborder \(order.joined(separator: ","))")
        return lines
    }

    private static func idOf(_ view: NSView) -> String {
        var v: NSView? = view
        while let x = v {
            if let id = x.identifier?.rawValue, !id.isEmpty, !id.hasPrefix("_NS") { return id }
            let a = x.accessibilityIdentifier()
            if !a.isEmpty { return a }
            v = x.superview
            if x is NSScrollView { break }
        }
        return "-"
    }

    private static func walk(_ view: NSView, root: NSView, scale: (CGFloat, CGFloat)?, lines: inout [String], keyViews: inout [NSView]) {
        for sub in view.subviews {
            var leaf = true
            var s = ""
            let frame = rootFrame(sub, root: root)
            let id = idOf(sub)
            var extra = ""
            var kind = ""
            switch sub {
            case let box as NSBox:
                kind = "group"; extra = " text=" + esc(box.title)
                leaf = false
            case let popup as NSPopUpButton:
                kind = "popup"
                extra = " count=\(popup.numberOfItems) sel=\(popup.indexOfSelectedItem) items=" + popup.itemTitles.map(esc).joined(separator: "|") + " text=" + esc(popup.titleOfSelectedItem ?? "")
            case let combo as NSComboBox:
                kind = "combo"
                let items = (0..<combo.numberOfItems).map { esc("\(combo.itemObjectValue(at: $0))") }
                extra = " count=\(combo.numberOfItems) sel=\(combo.indexOfSelectedItem) items=" + items.joined(separator: "|") + " text=" + esc(combo.stringValue)
            case let button as NSButton:
                let type = buttonKind(button)
                kind = type
                // チェック・ラジオか見分けられないことがあるので、状態はいつも書く（Windows も押しボタンは check=0）
                extra = " check=\(button.state == .on ? 1 : (button.state == .mixed ? 2 : 0)) text=" + esc(button.title)
            case let stepper as NSStepper:
                kind = "stepper"; extra = " pos=\(stepper.integerValue) min=\(Int(stepper.minValue)) max=\(Int(stepper.maxValue))"
            case let slider as NSSlider:
                kind = "slider"; extra = " pos=\(slider.integerValue)"
            case let seg as NSSegmentedControl:
                kind = "tabs"
                extra = " count=\(seg.segmentCount) sel=\(seg.selectedSegment) items=" + (0..<seg.segmentCount).map { esc(seg.label(forSegment: $0) ?? "") }.joined(separator: "|")
            case let tab as NSTabView:
                kind = "tabs"
                extra = " count=\(tab.numberOfTabViewItems) items=" + tab.tabViewItems.map { esc($0.label) }.joined(separator: "|")
                leaf = false
            case let field as NSTextField:
                kind = field.isEditable ? "edit" : "label"
                extra = " text=" + esc(field.stringValue)
            case let scroll as NSScrollView:
                if let outline = scroll.documentView as? NSOutlineView {
                    outline.expandItem(nil, expandChildren: true)	// Windows の TreeView は畳んだ枝も読むので、全部開いてから
                    kind = "tree"
                    extra = " count=\(outline.numberOfRows)"
                    s = "ctrl id=\(id) kind=\(kind) class=\(type(of: sub)) visible=\(isShown(sub)) enabled=\(outline.isEnabled ? 1 : 0) " + frameText(frame, scale) + extra
                    lines.append(s)
                    for row in 0..<min(outline.numberOfRows, 2000) {
                        let item = outline.item(atRow: row)
                        let text = cellText(outline, row: row, column: 0) ?? "\(item.map { "\($0)" } ?? "")"
                        lines.append("  node " + String(repeating: "  ", count: outline.level(forRow: row)) + esc(text))
                    }
                    if !keyViews.contains(outline), outline.canBecomeKeyView { keyViews.append(outline) }
                    continue
                } else if let table = scroll.documentView as? NSTableView {
                    kind = "list"
                    // 第 68 步：無効なリスト（原版 EnableWindow）も書く
                    let enabled = table.isEnabled ? 1 : 0
                    if let list = table.delegate as? PropList, list.isMultiColumn {
                        // 第 68 步：LVS_LIST（何列にも並べる）。項目の数と、表示の列数・1 列の項目数
                        extra = " columns=@\(Int(table.tableColumns.first?.width ?? 0)) count=\(list.rows.count) multicolumn=\(list.displayColumnCount) percolumn=\(list.rowsPerColumn)"
                        lines.append("ctrl id=\(id) kind=\(kind) class=\(type(of: sub)) visible=\(isShown(sub)) enabled=\(enabled) " + frameText(frame, scale) + extra)
                        for (index, row) in list.rows.prefix(300).enumerated() {
                            lines.append("  row " + (index == list.selectedRow ? "*" : "") + esc(row.first ?? ""))
                        }
                        continue
                    }
                    let columns = table.tableColumns.map { esc($0.title) + "@\(Int($0.width))" }
                    extra = " columns=\(columns.joined(separator: "|")) count=\(table.numberOfRows)"
                    s = "ctrl id=\(id) kind=\(kind) class=\(type(of: sub)) visible=\(isShown(sub)) enabled=\(enabled) " + frameText(frame, scale) + extra
                    lines.append(s)
                    for row in 0..<min(table.numberOfRows, 300) {
                        let cols = (0..<max(1, table.numberOfColumns)).map { esc(cellText(table, row: row, column: $0) ?? "") }
                        lines.append("  row " + (table.selectedRowIndexes.contains(row) ? "*" : "") + cols.joined(separator: "\t"))
                    }
                    if !keyViews.contains(table), table.canBecomeKeyView { keyViews.append(table) }
                    continue
                } else if let text = scroll.documentView as? NSTextView {
                    kind = "edit"; extra = " text=" + esc(text.string)
                } else {
                    kind = "scroll"; leaf = false
                }
            case is NSImageView:
                kind = "image"
            default:
                kind = ""
                leaf = false
            }
            if !kind.isEmpty {
                var enabled = (sub as? NSControl)?.isEnabled ?? true
                if let box = sub as? NSBox { enabled = PropPage.isBoxEnabled(box) }	// 第 68 步：组框の見出しの灰色
                lines.append("ctrl id=\(id) kind=\(kind) class=\(type(of: sub)) visible=\(isShown(sub)) enabled=\(enabled ? 1 : 0) " + frameText(frame, scale) + extra)
                if sub.canBecomeKeyView && !sub.isHidden { keyViews.append(sub) }
            }
            if !leaf || kind == "group" {
                if let box = sub as? NSBox, let content = box.contentView { walk(content, root: root, scale: scale, lines: &lines, keyViews: &keyViews) } else { walk(sub, root: root, scale: scale, lines: &lines, keyViews: &keyViews) }
            }
        }
    }

    private static func isShown(_ view: NSView) -> Int { view.isHiddenOrHasHiddenAncestor ? 0 : 1 }

    private static func cellText(_ table: NSTableView, row: Int, column: Int) -> String? {
        guard column < table.numberOfColumns else { return nil }
        if let cell = table.view(atColumn: column, row: row, makeIfNecessary: true) {
            if let tv = cell as? NSTableCellView, let field = tv.textField { return field.stringValue }
            if let field = cell as? NSTextField { return field.stringValue }
            if let button = cell as? NSButton { return "[\(button.state == .on ? 1 : 0)]" + button.title }
            if let f = find(cell, NSTextField.self) { return f.stringValue }
        }
        if let source = table.dataSource, let value = source.tableView?(table, objectValueFor: table.tableColumns[column], row: row) { return "\(value)" }
        return nil
    }

    private static func buttonKind(_ button: NSButton) -> String {
        // NSButton の種類（アクセシビリティの役割：チェック・ラジオ・押しボタン）
        switch button.accessibilityRole() {
        case .some(.checkBox): return "check"
        case .some(.radioButton): return "radio"
        default:
            if button.bezelStyle == .helpButton { return "help" }
            return button.isBordered ? "button" : "button-borderless"
        }
    }

    private static func rootFrame(_ view: NSView, root: NSView) -> NSRect {
        guard let superview = view.superview else { return view.frame }
        var r = superview.convert(view.frame, to: root)
        if !root.isFlipped { r.origin.y = root.bounds.height - r.maxY }
        return r
    }

    private static func frameText(_ r: NSRect, _ scale: (CGFloat, CGFloat)?) -> String {
        var s = String(format: "pt=%d,%d,%d,%d", Int(r.minX.rounded()), Int(r.minY.rounded()), Int(r.width.rounded()), Int(r.height.rounded()))
        if let scale { s = String(format: "dlu=%.1f,%.1f,%.1f,%.1f ", r.minX / scale.0, r.minY / scale.1, r.width / scale.0, r.height / scale.1) + s }
        return s
    }

    static func esc(_ s: String) -> String {
        s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\r", with: "\\r").replacingOccurrences(of: "\n", with: "\\n")
            .replacingOccurrences(of: "\t", with: "\\t").replacingOccurrences(of: "|", with: "\\|")
    }
}
