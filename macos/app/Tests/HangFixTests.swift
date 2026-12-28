// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge
import XCTest

/// 卡死测试（1.0.2）で見つけて直した、小さめの問題：
/// - 自分自身を実行するマクロ・大きすぎる数を渡すマクロ
/// - 設定ファイルの窓の大きさ・位置、背景画像の位置のずれが、とんでもない数
/// - 文字のキーだけでメニューの項目が動く（アウトラインで D を押すと、音声入力の確認が出た）
/// - 長すぎるプロファイル名
/// - 核心库のメッセージが、別のスレッドから来たとき
///
/// ほかは SaveProtectionTests・CloseQuestionTests・RegexTimeLimitTests・MissingCharacterTests・ControlTabTests、核心库の test-mac-hang.cpp
final class HangFixTests: XCTestCase {
    private var directory: URL!
    private var windows: [NSWindow] = []
    private var errors: [(title: String, message: String)] = []
    private var savedShowError: ((String, String) -> Void)!
    private var savedSettings: [String: String] = [:]

    override func setUpWithError() throws {
        _ = TestCore.home
        _ = NSApplication.shared
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("HangFixTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        errors = []
        savedShowError = MacroHost.showError
        MacroHost.showError = { [weak self] in self?.errors.append(($0, $1)) }
    }

    override func tearDown() {
        MacroHost.showError = savedShowError
        InputDialog.runHook = nil
        if !savedSettings.isEmpty { XCTAssertTrue(EditorCore.setCommonSettings(savedSettings, section: "Common")) }
        savedSettings = [:]
        windows.forEach { $0.close() }
        windows = []
        try? FileManager.default.removeItem(at: directory)
    }

    // MARK: - 補助

    private func makeView(_ text: String = "") throws -> EditorTextView {
        let document = try XCTUnwrap(EditorDocument())
        if !text.isEmpty { XCTAssertEqual(document.insert(text, at: EditorPosition(line: 0, column: 0)), .success) }
        let window = NSWindow(contentRect: NSRect(x: 200, y: 200, width: 600, height: 400), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        windows.append(window)
        let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
        let view = EditorTextView(document: document)
        view.pasteboard = NSPasteboard(name: NSPasteboard.Name("SakuraHangFixTests"))
        scrollView.documentView = view
        window.contentView = scrollView
        window.makeFirstResponder(view)
        view.contentDidChange()
        return view
    }

    private func write(_ name: String, _ text: String) throws -> URL {
        let url = directory.appendingPathComponent(name)
        try Data(text.utf8).write(to: url)
        return url
    }

    /// 共通設定を一時的に変える（tearDown で戻す）
    private func set(_ values: [String: String]) {
        for key in values.keys where savedSettings[key] == nil { savedSettings[key] = EditorCore.commonSetting(section: "Common", key: key) ?? "0" }
        XCTAssertTrue(EditorCore.setCommonSettings(values, section: "Common"), "\(values)")
    }

    // MARK: - マクロ

    /// 自分自身を実行するマクロ（前はスタックを使い切って App が終了した）：50 段でやめて、一度だけ知らせる。どの段も続きは実行しない
    func testMacroThatRunsItselfStops() throws {
        let macros = [
            ("self.mac", "S_InsText('a');\r\nS_ExecExternalMacro('%@');\r\nS_InsText('z');\r\n"),
            ("self.js", "InsText('a');\nExecExternalMacro('%@');\nInsText('z');\n"),
            // 2 回ずつ：いちばん内側だけ止めると、2 の 50 乗回実行することになる
            ("twice.mac", "S_InsText('a');\r\nS_ExecExternalMacro('%@');\r\nS_ExecExternalMacro('%@');\r\nS_InsText('z');\r\n"),
            ("twice.js", "InsText('a');\nfor (var i = 0; i < 2; i++) { ExecExternalMacro('%@'); }\nInsText('z');\n"),
        ]
        for (name, source) in macros {
            let url = directory.appendingPathComponent(name)
            _ = try write(name, source.replacingOccurrences(of: "%@", with: url.path))
            let view = try makeView()
            errors = []
            let start = Date()
            view.execExternalMacro(path: url.path, type: nil)
            XCTAssertLessThan(Date().timeIntervalSince(start), 20, name)
            XCTAssertEqual(view.document.text, String(repeating: "a", count: MacroHost.maxMacroDepth), name)
            XCTAssertEqual(errors.count, 1, "\(name)：\(errors)")
            XCTAssertEqual(errors.first?.title, AboutPanel.appName, name)
            XCTAssertTrue(errors.first?.message.contains(url.path) == true, "\(name)：\(errors)")
            XCTAssertEqual(MacroHost.runningMacroDepth, 0, name)
            XCTAssertFalse(MacroHost.nestedTooDeep, "\(name)：終わったら忘れる")

            // このあとのマクロはふつうに動く
            errors = []
            view.execExternalMacro(path: "InsText('!');", type: "js")
            view.runKeyMacro([MacroCall(code: MacroHost.Code.insText, args: [.string("?")])])
            XCTAssertTrue(view.document.text.contains("!") && view.document.text.contains("?"), name)
            XCTAssertTrue(errors.isEmpty, "\(name)：\(errors)")
        }
    }

    /// 50 段までの入れ子は、前と同じく全部実行する（.mac と .js を交互に）
    func testNestedMacrosUpToTheLimit() throws {
        let depth = MacroHost.maxMacroDepth
        for i in 0..<depth {
            let next = directory.appendingPathComponent("m\(i + 1).\(i % 2 == 0 ? "js" : "mac")").path
            let run = i + 1 < depth ? next : ""
            _ = try i % 2 == 0
                ? write("m\(i).mac", "S_InsText('(');\r\n" + (run.isEmpty ? "" : "S_ExecExternalMacro('\(run)');\r\n") + "S_InsText(')');\r\n")
                : write("m\(i).js", "InsText('[');\n" + (run.isEmpty ? "" : "ExecExternalMacro('\(run)');\n") + "InsText(']');\n")
        }
        let view = try makeView()
        view.execExternalMacro(path: directory.appendingPathComponent("m0.mac").path, type: nil)
        XCTAssertTrue(errors.isEmpty, "\(errors)")
        let open = (0..<depth).map { $0 % 2 == 0 ? "(" : "[" }, close = (0..<depth).reversed().map { $0 % 2 == 0 ? ")" : "]" }
        XCTAssertEqual(view.document.text, (open + close).joined())
        XCTAssertEqual(MacroHost.runningMacroDepth, 0)
    }

    /// 数の引数：Int32 に入らない文字列は変換できない（原版の VariantChangeType）。前は -9223372036854775808 から 1 を引いて App が終了した
    func testHugeNumbersInMacros() throws {
        XCTAssertEqual(MacroValue.string("2147483647").intValue, 2147483647)
        XCTAssertEqual(MacroValue.string(" -2147483648 ").intValue, -2147483648)
        for text in ["2147483648", "-2147483649", "9223372036854775807", "-9223372036854775808", "99999999999999999999999", "", "abc", "1.5"] {
            XCTAssertNil(MacroValue.string(text).intValue, text)
        }
        let view = try makeView("あいう\tabc\n二行目\n")
        typealias Code = MacroHost.Code
        let one = [Code.getLineStr, Code.getLineCount, Code.layoutToLogicLineNum, Code.chgTabWidth, Code.chgWrapColumn, Code.chgInsSpace, Code.setDrawSwitch]
        let two = [Code.logicToLayoutLineNum, Code.lineColumnToIndex, Code.lineIndexToColumn, Code.getLineAttribute]
        let numbers = ["-9223372036854775808", "9223372036854775807", "-2147483648", "2147483647", "-1", "0", "1"]
        for a in numbers {
            let outside = Int32(a) == nil
            for code in one {
                let result = MacroHost.handleFunction(code, [.string(a)], view: view)
                if outside { XCTAssertNil(result, "\(code) \(a)") }
            }
            for code in [Code.getStrWidth, Code.getStrLayoutLength] {
                let result = MacroHost.handleFunction(code, [.string("あ\tb"), .string(a)], view: view)
                if outside { XCTAssertNil(result, "\(code) \(a)") }
            }
            for b in numbers {
                for code in two { _ = MacroHost.handleFunction(code, [.string(a), .string(b)], view: view) }
            }
        }
        view.runKeyMacro([MacroCall(code: Code.jump, args: [.string("-9223372036854775808"), .int(0)]),
                          MacroCall(code: Code.moveCursor, args: [.string("9223372036854775807"), .string("-9223372036854775808"), .int(0)])])
        XCTAssertEqual(view.document.text, "あいう\tabc\n二行目\n")
    }

    // MARK: - 窓の大きさ・位置、背景画像

    /// 設定の窓の大きさ・位置が Int32 の端でも、窓は画面の中に出る（前は窓が一つも出なかったり、起動してすぐ終了したりした）
    func testHugeWindowSizeAndPositionInSettings() throws {
        WindowSizeMemory.isEnabled = true
        defer { WindowSizeMemory.isEnabled = false }
        for (size, position) in [("2147483647", "2147483647"), ("2147483647", "-2147483647"), ("800", "2147483647"), ("800", "-2147483648"), ("-2147483648", "-1000000")] {
            set(["bSaveWindowSize": "2", "nWinSizeType": "0", "nWinSizeCX": size, "nWinSizeCY": size,
                 "nSaveWindowPos": "2", "nWinPosX": position, "nWinPosY": position])
            let what = "大きさ \(size)・位置 \(position)"
            if let size = WindowSizeMemory.initialSize() {
                XCTAssertTrue((1...10_000).contains(size.width) && (1...10_000).contains(size.height), what)
            }
            if let point = WindowPosMemory.initialTopLeft() {
                XCTAssertTrue(abs(point.x) <= 40_000 && abs(point.y) <= 40_000, "\(what)：\(point)")
            } else {
                XCTAssertEqual(position, "-2147483648", "まだ覚えていないとき（CW_USEDEFAULT）だけ macOS の既定")
            }
            let controller = EditorWindowController(document: try XCTUnwrap(EditorDocument()))
            let window = try XCTUnwrap(controller.window)
            window.isReleasedWhenClosed = false
            controller.showWindow(nil)
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
            XCTAssertTrue(window.isVisible, what)
            XCTAssertTrue(NSScreen.screens.contains { $0.frame.intersects(window.frame) }, "\(what)：\(window.frame)")
            window.close()
        }
    }

    /// 覚えたダイアログの位置・大きさ
    func testHugeDialogRectInSettings() throws {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 200), styleMask: [.titled, .resizable], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        windows.append(window)
        for rect in ["-2147483648,-2147483648,2147483647,2147483647", "2147483647,2147483647,2147483647,2147483647", "2000000000,-2000000000,2000000400,-1999999700"] {
            set(["rcFavoriteDialog": rect])
            XCTAssertTrue(DialogRectMemory.restore(window, key: "rcFavoriteDialog"), rect)
            let frame = window.frame
            XCTAssertTrue(frame.width <= 10_000 && frame.height <= 10_000 && abs(frame.minX) <= 40_000 && abs(frame.maxY) <= 40_000, "\(rect)：\(frame)")
        }
        // ふつうの値は前と同じ
        set(["rcFavoriteDialog": "100,120,500,420"])
        XCTAssertTrue(DialogRectMemory.restore(window, key: "rcFavoriteDialog"))
        XCTAssertEqual(window.frame.size, NSSize(width: 400, height: 300))
    }

    /// 背景画像の位置のずれが大きな負の数でも、すぐ描ける（前は 1 回描くのに何億回も回った）。置く場所は、1 枚ずつ並べたときと同じ
    func testBackgroundImageOffset() {
        let area = NSRect(x: 40, y: 20, width: 200, height: 120)
        for size in [NSSize(width: 1, height: 1), NSSize(width: 7, height: 5), NSSize(width: 333, height: 222)] {
            for offset in [CGFloat(0), 3, -1, -7, -700, -1003, 5000, -2_147_483_648, 2_147_483_647] {
                for (tileX, tileY) in [(1, 1), (3, 2)] {
                    let what = "\(size) ずれ \(offset) \(tileX)×\(tileY)"
                    let start = Date()
                    let origins = EditorTextView.backgroundImageOrigins(area: area, imageSize: size, position: 0, offset: NSPoint(x: offset, y: offset),
                                                                        repeatX: true, repeatY: true, scrollX: false, scrollY: false, scroll: .zero,
                                                                        tileX: tileX, tileY: tileY)
                    XCTAssertLessThan(Date().timeIntervalSince(start), 1, what)
                    // 領域に見える画像の左上：area の左上＋ずれ から、画像の大きさの倍数
                    func expected(_ low: CGFloat, _ high: CGFloat, _ length: CGFloat) -> Set<CGFloat> {
                        let first = low + offset - ((offset + length - 1) / length).rounded(.down) * length
                        return Set(stride(from: first, to: high, by: length).filter { $0 + length > low })
                    }
                    func visible(_ values: Set<CGFloat>, _ tiles: Int, _ low: CGFloat, _ high: CGFloat, _ length: CGFloat) -> Set<CGFloat> {
                        Set(values.flatMap { value in (0..<tiles).map { value + CGFloat($0) * length } }.filter { $0 < high && $0 + length > low })
                    }
                    XCTAssertEqual(visible(Set(origins.map(\.x)), tileX, area.minX, area.maxX, size.width), expected(area.minX, area.maxX, size.width), what)
                    XCTAssertEqual(visible(Set(origins.map(\.y)), tileY, area.minY, area.maxY, size.height), expected(area.minY, area.maxY, size.height), what)
                    XCTAssertEqual(origins.count, Set(origins.map(\.x)).count * Set(origins.map(\.y)).count, what)
                }
            }
        }
    }

    // MARK: - メニューのキー

    private final class Target: NSObject {
        var count = 0
        @objc func run(_ sender: Any?) { count += 1 }
    }

    private func key(_ characters: String, _ keyCode: UInt16, _ flags: NSEvent.ModifierFlags = []) throws -> NSEvent {
        try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: 0,
                                       context: nil, characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: keyCode))
    }

    /// 文字のキーだけでは、メニューの項目（macOS が足す 🌐E・🌐D など）を実行しない
    func testPlainCharacterDoesNotRunMenuItem() throws {
        let target = Target()
        let menu = MainMenu()
        let edit = NSMenuItem(title: "編集", action: nil, keyEquivalent: "")
        edit.submenu = NSMenu(title: "編集")
        menu.addItem(edit)
        for (key, flags) in [("e", NSEvent.ModifierFlags.function), ("c", .command), ("\u{F708}", [])] {
            let item = NSMenuItem(title: key, action: #selector(Target.run(_:)), keyEquivalent: key)
            item.keyEquivalentModifierMask = flags
            item.target = target
            edit.submenu?.addItem(item)
        }
        XCTAssertFalse(menu.performKeyEquivalent(with: try key("e", 14)))
        XCTAssertFalse(menu.performKeyEquivalent(with: try key("E", 14, .shift)))
        XCTAssertFalse(menu.performKeyEquivalent(with: try key("e", 14, .capsLock)))
        XCTAssertEqual(target.count, 0)
        XCTAssertTrue(menu.performKeyEquivalent(with: try key("c", 8, .command)))
        XCTAssertEqual(target.count, 1, "⌘ のキーは動く")
        XCTAssertTrue(menu.performKeyEquivalent(with: try key("\u{F708}", 96, .function)))
        XCTAssertEqual(target.count, 2, "F5 は動く")

        XCTAssertTrue(MainMenuBuilder.build(installingAppMenus: false) is MainMenu)
        EditorTextView.registerInputDefaults()
        XCTAssertTrue(UserDefaults.standard.bool(forKey: "NSDisabledDictationMenuItem"), "「音声入力を開始…」は足させない")
    }

    func testIsPlainCharacter() throws {
        for (characters, code) in [("e", 14), ("D", 2), ("あ", 20), ("1", 18), (" ", 49), ("/", 44)] as [(String, UInt16)] {
            XCTAssertTrue(MainMenu.isPlainCharacter(try key(characters, code)), characters)
            XCTAssertTrue(MainMenu.isPlainCharacter(try key(characters, code, .shift)), characters)
            for flags in [NSEvent.ModifierFlags.command, .control, .option, .function, [.command, .shift]] {
                XCTAssertFalse(MainMenu.isPlainCharacter(try key(characters, code, flags)), "\(characters) \(flags)")
            }
        }
        // 矢印・F5・Return・Tab・Esc・delete・死んだキー
        for (characters, code) in [("\u{F702}", 123), ("\u{F708}", 96), ("\r", 36), ("\t", 48), ("\u{1B}", 53), ("\u{7F}", 51), ("", 0)] as [(String, UInt16)] {
            XCTAssertFalse(MainMenu.isPlainCharacter(try key(characters, code)), "\(code)")
        }
    }

    // MARK: - プロファイル名

    /// 長すぎる名前では作らない・起動しない（設定ファイルのパスが 260 文字を超えて App が終了した）
    func testTooLongProfileName() throws {
        let path = EditorCore.profileSettingsFilePath
        let saved = try? Data(contentsOf: URL(fileURLWithPath: path))
        let savedError = ProfileManagerDialog.showError
        var messages: [String] = []
        ProfileManagerDialog.showError = { text, _ in messages.append(text) }
        defer {
            ProfileManagerDialog.showError = savedError
            if let saved { try? saved.write(to: URL(fileURLWithPath: path)) } else { try? FileManager.default.removeItem(atPath: path) }
        }
        try? FileManager.default.removeItem(atPath: path)

        let long = String(repeating: "長", count: 100), tooLong = L10n.tr("名前が長すぎます。もっと短い名前にしてください。", comment: "プロファイルマネージャ（Mac 版）")
        let dialog = try XCTUnwrap(ProfileManagerDialog())
        InputDialog.runHook = { _, _, _ in long }
        dialog.createProfile()
        XCTAssertEqual(messages, [tooLong])
        XCTAssertEqual(dialog.items.count, 1)
        InputDialog.runHook = { _, _, _ in "短い" }
        dialog.createProfile()
        XCTAssertEqual(dialog.names.last, "短い")
        dialog.selectedIndex = 1
        InputDialog.runHook = { _, _, _ in long }
        dialog.renameProfile()
        XCTAssertEqual(messages, [tooLong, tooLong])
        XCTAssertEqual(EditorCore.readProfileSettings()?.profiles, ["短い"])

        // 前の版で作ったもの：起動もデフォルトにもしない。消すことはできる
        let settings = ProfileSettings()
        settings.profiles = [long]
        settings.defaultIndex = -1
        XCTAssertTrue(EditorCore.writeProfileSettings(settings))
        let old = try XCTUnwrap(ProfileManagerDialog())
        old.selectedIndex = 1
        messages = []
        old.buttonClicked("IDOK")
        XCTAssertEqual(old.profileName, "")
        old.buttonClicked("IDC_BUTTON_PROF_DEFSET")
        XCTAssertEqual(messages, [tooLong, tooLong])
        XCTAssertEqual(EditorCore.readProfileSettings()?.defaultIndex, -1)
        XCTAssertNil(EditorCore.selectStartupProfile(showManager: false, profileArgument: long), "引数でも起動しない：マネージャを出す")
        old.deleteProfile()
        XCTAssertEqual(EditorCore.readProfileSettings()?.profiles, [])
    }

    // MARK: - 核心库のメッセージ

    /// 別のスレッドからのメッセージ：答えを待たずに戻り（メインスレッドがそのスレッドを待っていることがある）、メインスレッドで一度だけ表示する
    func testCoreMessageFromOtherThreads() {
        var shown: [String] = []
        let show: @MainActor (String, String, UInt) -> Int = { text, caption, type in
            XCTAssertTrue(Thread.isMainThread)
            shown.append("\(text)/\(caption)/\(type)")
            return 7
        }
        XCTAssertEqual(EditorTextView.receiveCoreMessage("a", caption: "c", type: 0x10, show: show), 7, "メインスレッドからは、その場で表示した答え")
        XCTAssertEqual(shown, ["a/c/16"])

        // メインスレッドは、手分けしたスレッドが終わるまで待っている（ファイルの読み込み等と同じ）
        let answers = UnsafeMutablePointer<Int>.allocate(capacity: 16)
        defer { answers.deallocate() }
        let finished = DispatchSemaphore(value: 0)
        for i in 0..<16 {
            Thread.detachNewThread {
                answers[i] = EditorTextView.receiveCoreMessage(i % 2 == 0 ? "メモリ" : "ファイル", caption: "c", type: i % 4 == 0 ? 0x04 : 0x31, show: show)
                finished.signal()
            }
        }
        for _ in 0..<16 { XCTAssertEqual(finished.wait(timeout: .now() + 10), .success) }
        for i in 0..<16 { XCTAssertEqual(answers[i], i % 4 == 0 ? 6 : 1, "表示しないときの答え（IDYES・IDOK）") }
        XCTAssertEqual(shown.count, 1, "まだ表示していない")
        drainMainQueue()
        XCTAssertEqual(shown.count, 3, "同じものは一つ：\(shown)")

        // 表示したあとの同じメッセージは、また表示する
        let again = expectation(description: "もう一度")
        Thread.detachNewThread {
            _ = EditorTextView.receiveCoreMessage("メモリ", caption: "c", type: 0x31, show: show)
            again.fulfill()
        }
        wait(for: [again], timeout: 10)
        drainMainQueue()
        XCTAssertEqual(shown.count, 4)
    }

    /// メインスレッドに頼んだことが全部終わるまで待つ。決まった時間だけ待つと、ほかのテストと同時に走らせたとき、順番が回ってこないことがある
    private func drainMainQueue() {
        let drained = expectation(description: "メインスレッドの順番")
        DispatchQueue.main.async { drained.fulfill() }
        wait(for: [drained], timeout: 10)
    }

    /// OK・キャンセルの知らせ（メモリ不足）は、OK だけで表示する（前は何も知らせずに、中身が空になっていた）
    func testCoreMessageWithCancelIsShown() {
        let saved = EditorTextView.messageHandler
        defer { EditorTextView.messageHandler = saved }
        var messages: [String] = []
        EditorTextView.messageHandler = { messages.append($0 ?? "beep") }
        XCTAssertEqual(EditorTextView.showCoreMessage("メモリが足りません", caption: "c", type: 0x01 | 0x10), 1)
        XCTAssertEqual(messages, ["メモリが足りません"])
        XCTAssertEqual(EditorTextView.showCoreMessage("続けますか", caption: "c", type: 0x04 | 0x20), 6)
        XCTAssertEqual(messages.count, 1, "はい・いいえの問いは表示しない（前と同じ）")
    }
}
