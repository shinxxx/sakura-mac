// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge

/// 自动界面测试（XCUITest，macos/app/UITests）用的启动方式。
///
/// 测试用启动参数 `-SakuraUITesting YES` 启动 App。这时：
/// - 设置文件 sakura.ini 放在临时目录，结束时不写出（不碰用户自己的设置）
/// - 剪贴板用测试专用的（不碰用户自己的剪贴板）
/// - 编辑区只用英文输入，对话框的输入栏成为输入对象时切换成「ABC」（日文、中文输入法打开时，测试输入的字母会变成未确定文字）。
///   `-SakuraUITestingInputSource 输入法ID` 指定时编辑区用这个输入法（第 50 步，真的日文・中文输入法的测试）
/// - 键位方案用默认的 Mac 方案（第 34 步）
/// 普通启动时什么也不改。
///
/// 第 31 步（重启后从「最近使ったファイル」打开）的测试另外用：
/// - `-SakuraUITestingHome 名字`：设置放在临时目录里这个名字的文件夹（两次启动用同一个），结束时写出设置
/// - `-SakuraUITestingOpenFile 名字`：在这个文件夹里做一个测试用的文件并打开（沙盒里测试那边放不了文件）
/// - `-SakuraUITestingOpenPath 路径`：不经过对话框直接打开这个文件，打不开时显示错误。
///   用来确认 App 真的在沙盒里（沙盒外的文件应该打不开）
///
/// 第 35 步（导入 Windows 版的设置，重启后生效）的测试另外用：
/// - `-SakuraUITestingImportFile 名字`：「Windows 版の設定をインポート…」不出文件对话框，用设置文件夹里这个名字的 ini
///   （没有时做一个：现在的设置的 F8 换成「すべて選択」，相当于在 Windows 版改过的设置）。
///   重新启动换成只结束（测试那边再启动）
///
/// 1.0.2（没有别的窗口时打开大文件，App 自己退出）的测试另外用：
/// - `-SakuraUITestingOpenGap 秒数`：进度的小窗口关掉以后、文件的窗口出来以前多等这么久（实行循环照常转）
/// - `-SakuraUITestingOpenWhenExists 路径`：这个文件出现以后才打开 `-SakuraUITestingOpenPath` 的文件
///   （等测试那边的启动处理做完再开始。启动的途中 App 就退出的话，XCUITest 会一直等）
/// - `-SakuraUITestingCancelOpen YES`：读文件的途中取消（和上面的一起用）
///
/// 1.0.2（保存的途中 App 结束，下次启动时恢复原来的内容。SaveProtection.swift）的测试另外用：
/// - `-SakuraUITestingQuitWhileSaving YES`：保存时，文件写到一半（原来的大小的一半）App 就结束
///
/// 1.0.2（一行太长的文件打不开的说明）的测试另外用：
/// - `-SakuraUITestingMaxLineBytes 字节数`：一行的上限（平时 512 MB）
///
/// 第 8 次全面测试（D5。连续启动失败时问要不要恢复默认设置）的测试另外用：
/// - `-SakuraUITestingFailedStarts 次数`（和 `-SakuraUITestingHome` 一起用）：当作前面已经连续失败了这么多次。
///   没有这个参数时测试模式不数启动失败的次数（测试常常在启动途中就结束 App）
enum UITesting {
    static var isEnabled: Bool {
        UserDefaults.standard.bool(forKey: "SakuraUITesting")
    }

    /// 两次启动共用的设置文件夹的名字
    private static var homeName: String? {
        guard isEnabled else { return nil }
        return UserDefaults.standard.string(forKey: "SakuraUITestingHome")
    }

    /// 结束时写出 sakura.ini：普通启动时写；测试时只有指定了共用的文件夹时写
    static var savesSettings: Bool {
        !isEnabled || homeName != nil
    }

    /// 数启动失败的次数吗（StartGuard）：普通启动时数；测试时只有指定了次数时数
    static var checksFailedStarts: Bool {
        guard isEnabled else { return true }
        guard let count = UserDefaults.standard.string(forKey: "SakuraUITestingFailedStarts").flatMap({ Int($0) }) else { return false }
        StartGuard.write(failedStarts: count, settingsPath: EditorCore.settingsFilePath)
        return true
    }

    /// 测试用文件的内容（测试那边也用这个比较）
    static let testFileContent = "line1\nline2\nline3\nline4\n"

    private static var home: URL?

    /// 测试专用剪贴板的名字（测试那边也用这个名字读写）
    static let pasteboardName = NSPasteboard.Name("jp.sakura-editor.uitesting")
    /// 測試モードで「開こうとした URL」を書く剪贴板の名字（AboutPanel.openURL）
    static let openedURLPasteboardName = NSPasteboard.Name("jp.sakura-editor.uitesting.openedURL")

    /// 启动核心库之前调用
    static func prepare() {
        guard isEnabled else { return }
        let home = FileManager.default.temporaryDirectory
            .appendingPathComponent(homeName.map { "sakura-uitest-\($0)" } ?? "sakura-uitest-\(ProcessInfo.processInfo.processIdentifier)")
        try? FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        setenv("HOME", home.path, 1)
        Self.home = home
        EditorTextView.defaultPasteboard = NSPasteboard(name: pasteboardName)
        // アウトライン・ブックマークの一覧の「コピー」、バージョン情報の「情報をコピー」もユーザーのクリップボードを使わない
        OutlineWindowController.pasteboard = NSPasteboard(name: pasteboardName)
        AboutPanel.pasteboard = NSPasteboard(name: pasteboardName)
        // 設定のインポートのあとの再起動：測試モードでは新しい App を起動せずに終わるだけ（測試側が同じ設定フォルダーで起動し直す。
        // 起動し直すと測試モードの引数がなく、ユーザーの設定で動いてしまう）
        SettingsImporter.relaunch = { NSApp.terminate(nil) }
        // 「すべて初期設定に戻す…」：用户の App の設定（フォント等）を消さない（測試用の別の UserDefaults）
        SettingsResetter.defaults = UserDefaults(suiteName: "jp.sakura-editor.uitesting.reset") ?? UserDefaults()
        // バージョン情報の URL：ブラウザーを開かず、開こうとした URL を測試用の剪贴板に書く（測試がそれを読む）
        AboutPanel.openURL = { url in
            let board = NSPasteboard(name: openedURLPasteboardName)
            board.clearContents()
            board.setString(url.absoluteString, forType: .string)
        }
        EditorTextView.openURL = { url in	// 本文の URL のダブルクリック（第 7 次全面重测 S28）
            AboutPanel.openURL(url)
            return true
        }
        // 第 50 步：`-SakuraUITestingInputSource` 指定时，编辑区用这个输入法（真的日文・中文输入法的测试），否则只用英文
        EditorTextView.romanInputOnly = editorInputSource == nil
        if editorInputSource != nil { watchKeysPasteboard() }
        // 性能测量（-SakuraPerfBench）时不看这些测试用的剪贴板：0.1 秒一次的定时器会算进「放着不动时被唤醒的次数」
        // （性能第 6 步：以前量到的每秒 17 次里有 10 次是它）
        if UserDefaults.standard.string(forKey: "SakuraPerfBench") == nil {
            watchMousePasteboard()	// 第 55 步：中ボタンのオートスクロール
#if DEBUG
            watchSpacePasteboard()	// 2026-12-03：別のデスクトップにある窓口の保存の確認
#endif
        }
        // 第 59 步：ブラウズで開くアプリ（ユーザーのブラウザーのタブに触らない）
        if let id = browserBundleID {
            EditorTextView.browserURL = { NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) }
        }
        // 对话框的输入栏（窗口的 field editor）也只用英文输入：中文输入法是默认时，测试输入的小写字母会变成拼音的未确定文字
        // 输入栏每次成为输入对象时都切换（第二个输入栏会拿到新的 input context，只在窗口变成 key 时切换一次不够）
        NotificationCenter.default.addObserver(forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main) { note in
            guard let window = note.object as? NSWindow else { return }
            restrictToRoman(window.fieldEditor(true, for: nil))
            restrictToRoman(window.firstResponder)
            let id = ObjectIdentifier(window)
            guard firstResponderObservations[id] == nil else { return }
            firstResponderObservations[id] = window.observe(\.firstResponder, options: [.new]) { window, _ in
                DispatchQueue.main.async { restrictToRoman(window.firstResponder) }
                restrictToRoman(window.firstResponder)
            }
        }
        NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: nil, queue: .main) { note in
            guard let window = note.object as? NSWindow else { return }
            firstResponderObservations[ObjectIdentifier(window)] = nil
        }
        // 1.0.2：打开文件时每次都出进度的小窗口；小窗口关掉以后、文件的窗口出来以前，让实行循环多转一会儿
        // （没有别的窗口时 AppKit 在这期间来问「最后一个窗口关了，要不要退出」。平时这段时间很短，偶尔才碰上）
        let gap = UserDefaults.standard.double(forKey: "SakuraUITestingOpenGap")
        if gap > 0 {
            LongOperationProgress.showDelay = 0
            SakuraDocument.afterReadHook = {
                let end = Date().addingTimeInterval(gap)
                while Date() < end { RunLoop.main.run(mode: .default, before: min(end, Date().addingTimeInterval(0.05))) }
            }
            // 读到一半按了取消（和按「キャンセル」相同）
            if UserDefaults.standard.bool(forKey: "SakuraUITestingCancelOpen") {
                LongOperationProgress.onUpdate = { $0.cancel() }
            }
        }
        if UserDefaults.standard.bool(forKey: "SakuraUITestingQuitWhileSaving") {
            SaveProtection.afterCopying = { url in
                let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size]) as? Int64 ?? 0
                truncate(url.path, size / 2)
                _exit(0)
            }
        }
        let maxLineBytes = UserDefaults.standard.integer(forKey: "SakuraUITestingMaxLineBytes")
        if maxLineBytes > 0 { EditorCore.setMaxLineBytesForTesting(maxLineBytes) }
        // 第 34 步：键位方案每次从默认（Mac 方案）开始（测试里切换过也不留到下一次）
        UserDefaults.standard.removeObject(forKey: KeyScheme.defaultsKey)
    }

    private static var firstResponderObservations: [ObjectIdentifier: NSKeyValueObservation] = [:]

    /// 输入栏（field editor 等的 NSTextView）成为输入对象时切换成「ABC」。
    /// 不用 allowedInputSourceLocales 限制：XCUITest 输入汉字时用「Unicode 16 进制输入」，限制了就变成 Option 键的符号
    private static let abcInputSource = "com.apple.keylayout.ABC"
    private static func restrictToRoman(_ responder: NSResponder?) {
        if let editor = responder as? EditorTextView {
            selectEditorInputSource(editor)
            return
        }
        guard let textView = responder as? NSTextView, !(textView is EditorTextView),
              let context = textView.inputContext,
              context.selectedKeyboardInputSource != abcInputSource,
              context.keyboardInputSources?.contains(abcInputSource) == true else { return }
        context.selectedKeyboardInputSource = abcInputSource
    }

    /// 第 50 步：`-SakuraUITestingInputSource 输入法ID`：编辑区成为输入对象时切换成这个输入法
    /// （例：com.apple.inputmethod.Kotoeri.RomajiTyping.Japanese、com.apple.inputmethod.SCIM.ITABC）。
    /// 只在已启用的输入法里选，不改输入法的设置。测试结束后 run-tests.sh 切回开始时的输入法
    static var editorInputSource: String? {
        guard isEnabled else { return nil }
        return UserDefaults.standard.string(forKey: "SakuraUITestingInputSource")
    }

    /// 第 59 步：`-SakuraUITestingBrowser BundleID`：ブラウズ（F_BROWSE）で開くアプリ。
    /// 界面测试が使っているブラウザー（ユーザーのタブ）に触らないように、テキストエディット等で代わりに確かめる
    static var browserBundleID: String? {
        guard isEnabled else { return nil }
        return UserDefaults.standard.string(forKey: "SakuraUITestingBrowser")
    }

    /// 第 50 步：真的输入法的测试的按键。
    /// XCUITest 的 typeText 把文字直接交给 App，输入法收不到；测试程序发送 CGEvent 又需要「辅助功能」的权限。
    /// 所以测试那边把要按的键（小写字母・数字・空格・回车・Esc）写到 `jp.sakura-editor.uitesting.keys` 剪贴板，
    /// App 一个一个做成按键的事件，交给编辑区的 input context（输入法）。
    /// 按完在那个剪贴板写「DONE …」，测试那边等它
    static let keysPasteboardName = NSPasteboard.Name("jp.sakura-editor.uitesting.keys")
    private static let keyCodes: [Character: CGKeyCode] = [
        "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9, "b": 11, "q": 12,
        "w": 13, "e": 14, "r": 15, "y": 16, "t": 17, "1": 18, "2": 19, "3": 20, "4": 21, "6": 22, "5": 23,
        "9": 25, "7": 26, "8": 28, "0": 29, "o": 31, "u": 32, "i": 34, "p": 35, "l": 37, "j": 38, "k": 40,
        "n": 45, "m": 46, " ": 49, "\r": 36, "\u{1B}": 53,
    ]
    private static var activatedContexts: Set<ObjectIdentifier> = []
    /// 测试那边写了剪贴板就开始按（每 0.1 秒看 changeCount）。
    /// 不用 XCUITest 的按键触发：XCUITest 按键时会临时切换键盘，日文输入法因此把输入中的文字确定掉
    private static var keysChangeCount = 0
    private static var feeding = false
    private static func watchKeysPasteboard() {
        let board = NSPasteboard(name: keysPasteboardName)
        board.clearContents()
        keysChangeCount = board.changeCount
        Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { _ in
            guard !feeding, let keys = TestCommandBoard.nextCommand(board, seen: &keysChangeCount),
                  let view = NSApp.keyWindow?.firstResponder as? EditorTextView else { return }
            feedKeys(Array(keys), to: view, board: board)
        }
    }

    private static func feedKeys(_ keys: [Character], to view: EditorTextView, board: NSPasteboard) {
        feeding = true
        var log = ""
        func press(_ index: Int) {
            guard index < keys.count else {
                // 按完：把每个键的结果写回去（测试那边等「DONE」，失败时把这一行放进信息里）
                let source = view.inputContext?.selectedKeyboardInputSource ?? "?"
                TestCommandBoard.reply(board, "DONE source=\(source) handled=\(log)")
                feeding = false
                return
            }
            let c = keys[index]
            // 键码做成 CGEvent 再变成 NSEvent（有完整的事件记录，输入法当作真的按键）。不发送 CGEvent，所以不需要辅助功能的权限
            if let code = keyCodes[c], let cg = CGEvent(keyboardEventSource: CGEventSource(stateID: .hidSystemState), virtualKey: code, keyDown: true) {
                cg.flags = []
                if let key = NSEvent(cgEvent: cg), key.type == .keyDown {
                    let handled = view.inputContext?.handleEvent(key) ?? false
                    log += handled ? "Y" : "N"
                    if !handled { view.keyDown(with: key) }
                }

            } else {
                log += "?"
            }
            view.window?.update()	// 普通的事件处理后 AppKit 做的更新（ステータスバー等）。这里不是事件循环来的，自己做
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { press(index + 1) }
        }
        // 第一次：输入法确实换成了指定的，再让 input context 重新开始（日文输入法在 activate 时才准备好这个输入对象），稍等后开始按。
        // 第二次以后不再 activate（会把输入中的文字确定掉）
        if !activatedContexts.contains(ObjectIdentifier(view)), let context = view.inputContext, let id = editorInputSource {
            activatedContexts.insert(ObjectIdentifier(view))
            if context.selectedKeyboardInputSource != id { context.selectedKeyboardInputSource = id }
            context.deactivate()
            context.activate()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { press(0) }
        } else {
            // 输入法被换掉了时换回来（不 activate）
            if let context = view.inputContext, let id = editorInputSource, context.selectedKeyboardInputSource != id {
                context.selectedKeyboardInputSource = id
            }
            press(0)
        }
    }

    // MARK: - 2026-12-03：別のデスクトップ（Space）にある窓口の保存の確認

#if DEBUG
    /// 界面测试は実際のデスクトップを切り替えられない（ユーザーのデスクトップを動かしてしまう）。
    /// 代わりに App が自分の窓口を「別のデスクトップ」（CGS の非公開 API で作る、どこにも表示されない Space）へ移す。
    /// 窓口は今のデスクトップから消え（isOnActiveSpace = false）、別のデスクトップにあるのと同じになる（2026-12-03 に実機で確認）。
    /// 非公開 API はテスト用の Debug ビルドだけ（Release・App Store 版には入らない）。dlsym で探すのでリンクもしない。
    /// 測試那边は `jp.sakura-editor.uitesting.space` 剪贴板に命令を書く：
    /// - `away`：全部の編集窓口を別のデスクトップへ移す。`back`：今のデスクトップへ戻す（1.0.2）
    /// - `terminate`：App を終了する（Dock の「終了」と同じ。キーを送ると App が手前に来て条件が変わる）
    /// - `close`：手前の編集窓口を閉じる（赤いボタンと同じ performClose）
    /// - `tab <番号>`：手前の窓口のタブバーの、左から 0・1・2…番目のタブを押す（1.0.2：シートが出ていても移れる。ウィンドウ一覧・Finder と同じ）
    /// - `window <番号>`：windows の 0・1・2…番目の編集窓口を手前に出す（タブバーがないとき、見えている窓口を押したのと同じ。1.0.2）
    /// - `open <名前>`：設定フォルダーにこの名前のファイルを作って（あれば作らない）開く（Finder でダブルクリックしたのと同じ。1.0.2）
    /// - `openmany <名前> <名前>…`：「開く」でこれらのファイルを選んだのと同じ（いくつものファイルを一度に。1.0.2）
    /// - `status`：今の様子を返すだけ
    /// 返事は「DONE active=1 windows=… alert=…」。windows は窓口ごとに「題名|今のデスクトップか|表示中か|シート（なし -、今のデスクトップ 1、ほか 0）」を `;` で区切る。
    /// alert は App 全体のモーダル（複数の書類の「変更を確認」の問い合わせ）が今のデスクトップにあるか（なし -）。
    /// key はキーボードの入力先（シート sheet、編集窓口 editor、ほか other、なし none。1.0.2）。
    /// 確認のシート・問い合わせが出ている間も返事ができるように、タイマーは common モード（モーダルの間も動く）
    static let spacePasteboardName = NSPasteboard.Name("jp.sakura-editor.uitesting.space")
    private static var spaceChangeCount = 0
    private static var otherSpace: UInt64?

    private typealias MainConnection = @convention(c) () -> Int32
    private typealias SpaceCreate = @convention(c) (Int32, Int32, CFDictionary?) -> UInt64
    private typealias SpaceDestroy = @convention(c) (Int32, UInt64) -> Void
    private typealias WindowsSpaces = @convention(c) (Int32, CFArray, CFArray) -> Void
    private typealias ActiveSpace = @convention(c) (Int32) -> UInt64

    private static func cgs<T>(_ name: String, _ type: T.Type) -> T? {
        guard let handle = dlopen(nil, RTLD_NOW), let symbol = dlsym(handle, name) else { return nil }
        return unsafeBitCast(symbol, to: type)
    }

    /// 0.1 秒ごとに呼ぶ：命令が書かれていたら実行して返事を書く（見落とさない読み方は TestCommandBoard）
    private static func pollSpacePasteboard(_ board: NSPasteboard) {
        guard let command = TestCommandBoard.nextCommand(board, seen: &spaceChangeCount) else { return }
        var result = ""
        let words = command.split(separator: " ", maxSplits: 1).map(String.init), argument = words.count > 1 ? words[1] : ""
        switch words.first {
        case "away": result = moveWindows(away: true)
        case "back": result = moveWindows(away: false)
        case "terminate": DispatchQueue.main.async { NSApp.terminate(nil) }
        case "close": DispatchQueue.main.async { (AppDelegate.editorWindows().first { $0.isKeyWindow || $0.isMainWindow } ?? AppDelegate.editorWindows().first)?.performClose(nil) }
        case "tab":
            if let bar = frontController?.tabBarView, let index = Int(argument), bar.tabs.indices.contains(index) {
                bar.onSelect?(bar.tabs[index].id)
            } else {
                result = "error=notab "
            }
        case "window":
            let windows = AppDelegate.editorWindows()
            if let index = Int(argument), windows.indices.contains(index) { windows[index].makeKeyAndOrderFront(nil) } else { result = "error=nowindow " }
        case "open":
            if let url = testFile(argument) {
                DispatchQueue.main.async {
                    NSDocumentController.shared.openDocument(withContentsOf: url, display: true) { _, _, error in if let error { NSApp.presentError(error) } }
                }
            } else {
                result = "error=nofile "
            }
        case "openmany":
            let urls = argument.split(separator: " ").compactMap { testFile(String($0)) }
            DispatchQueue.main.async { (NSDocumentController.shared as? SakuraDocumentController)?.openChosenFiles(urls, from: nil) }
        case "status": break
        default: result = "error=unknown "
        }
        TestCommandBoard.reply(board, "DONE " + result + spaceStatus())
    }

    private static func watchSpacePasteboard() {
        let board = NSPasteboard(name: spacePasteboardName)
        board.clearContents()
        spaceChangeCount = board.changeCount
        let timer = Timer(timeInterval: 0.1, repeats: true) { _ in pollSpacePasteboard(board) }
        RunLoop.main.add(timer, forMode: .common)
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: nil) { _ in
            if let space = otherSpace, let connection = cgs("CGSMainConnectionID", MainConnection.self),
               let destroy = cgs("CGSSpaceDestroy", SpaceDestroy.self) {
                destroy(connection(), space)
            }
        }
    }

    private static func moveWindows(away: Bool) -> String {
        guard let main = cgs("CGSMainConnectionID", MainConnection.self), let create = cgs("CGSSpaceCreate", SpaceCreate.self),
              let add = cgs("CGSAddWindowsToSpaces", WindowsSpaces.self), let remove = cgs("CGSRemoveWindowsFromSpaces", WindowsSpaces.self),
              let active = cgs("CGSGetActiveSpace", ActiveSpace.self) else { return "error=nocgs " }
        let connection = main()
        let space = otherSpace ?? create(connection, 1, nil)
        otherSpace = space
        let numbers = AppDelegate.editorWindows().filter(\.isVisible).map(\.windowNumber), here = active(connection)
        add(connection, numbers as CFArray, [away ? space : here] as CFArray)
        remove(connection, numbers as CFArray, [away ? here : space] as CFArray)
        return "\(away ? "away" : "back")=\(numbers.count) "
    }

    private static func spaceStatus() -> String {
        func flag(_ b: Bool) -> String { b ? "1" : "0" }
        let windows = AppDelegate.editorWindows().map { window in
            let sheet = window.attachedSheet.map { flag($0.isOnActiveSpace && $0.isVisible) } ?? "-"
            return [window.title.replacingOccurrences(of: " ", with: "_"), flag(window.isOnActiveSpace), flag(window.isVisible), sheet].joined(separator: "|")
        }
        let modal = NSApp.modalWindow.map { flag($0.isOnActiveSpace && $0.isVisible) } ?? "-"
        let key = NSApp.keyWindow.map { $0.sheetParent != nil ? "sheet" : $0.windowController is EditorWindowController ? "editor" : "other" } ?? "none"
        // 第 61 步：手前の編集窓口のタブバー（タブの数・選んでいるタブ。なし -1）と見えている編集窓口の数
        let tabBar = frontController?.tabBarView
        let selected = tabBar.flatMap { bar in bar.tabs.firstIndex { $0.id == bar.selectedID } } ?? -1
        let tabs = "tabs=\(tabBar?.tabs.count ?? -1) selected=\(selected) visible=\(AppDelegate.editorWindows().filter(\.isVisible).count) "
        return tabs + "brought=\(NSWindow.bringToUserCount) pid=\(ProcessInfo.processInfo.processIdentifier) active=\(flag(NSApp.isActive)) key=\(key) windows=\(windows.joined(separator: ";")) alert=\(modal)"
    }

    /// 手前の編集窓口
    private static var frontController: EditorWindowController? {
        (AppDelegate.editorWindows().first { $0.isKeyWindow } ?? AppDelegate.editorWindows().first { $0.isMainWindow })?
            .windowController as? EditorWindowController
    }
#endif

    // MARK: - 第 55 步：中ボタン（オートスクロール）

    /// XCUITest は中ボタンを押せない（クリック・ドラッグは左ボタンだけ）。測試那边把操作を
    /// `jp.sakura-editor.uitesting.mouse` 剪贴板に書くと、App が中ボタンの事件（CGEvent → NSEvent）を作って編集区に渡す
    /// （CGEvent は送らないので辅助功能的权限は要らない）。マウスの位置は EditorTextView.autoScrollMouseLocation を差し替える。
    /// - `down <dx> <dy>`：編集区の真ん中で中ボタンを押し、(dx, dy) 点（右・下が正）動かす（ドラッグ）
    /// - `click`：中ボタンを押して放す（動かさない）
    /// - `move <dx> <dy>`：真ん中から (dx, dy) 点の位置にマウスを動かす（ボタンは押さない）
    /// - `up`：中ボタンを放す
    /// - `pinch <量>…`：編集区の真ん中で 2 本指のピンチ（触る → 量ずつ動かす → 離す）。`hold <量>…` は離さない
    ///   （XCUITest は Mac のピンチを作れない）。答えに `zoom=…` が付く
    /// 終わったら「DONE mode=… drag=… ticks=… top=… cursor=… marker=…」を書く（ticks はその操作までの 0.2 秒ごとのスクロールの回数）
    static let mousePasteboardName = NSPasteboard.Name("jp.sakura-editor.uitesting.mouse")
    private static var mouseChangeCount = 0
    private static var mouseOrigin = NSPoint.zero
    private static var mouseLocation = NSPoint.zero

    private static func watchMousePasteboard() {
        let board = NSPasteboard(name: mousePasteboardName)
        board.clearContents()
        mouseChangeCount = board.changeCount
        EditorTextView.autoScrollMouseLocation = { mouseLocation }
        // 第 60 步：入力先がまだ編集区でないとき（窓口が手前に来る途中など）は命令を捨てずに 0.1 秒ごとにやり直す。
        // 5 秒たってもできなければ、できなかった理由（手前の窓口・入力先）を返す（以前は黙って捨て、測試が時間切れで偶に失敗した）
        var pending: (command: String, since: Date)?
        Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { _ in
            if let command = TestCommandBoard.nextCommand(board, seen: &mouseChangeCount) {
                pending = (command, Date())
            }
            guard let current = pending else { return }
            let result: String
            if let view = NSApp.keyWindow?.firstResponder as? EditorTextView {
                result = performMouse(current.command.split(separator: " ").map(String.init), view: view)
            } else if Date().timeIntervalSince(current.since) >= 5 {
                result = mouseFocusError()
            } else {
                return	// 0.1 秒後にもう一度
            }
            pending = nil
            TestCommandBoard.reply(board, "DONE " + result)
        }
    }

    /// 中ボタンの命令ができなかった理由（空白を含まない値で：error=nofocus keyWindow=… firstResponder=…）
    static func mouseFocusError() -> String {
        func word(_ s: String) -> String { s.isEmpty ? "-" : s.replacingOccurrences(of: " ", with: "_") }
        let key = NSApp.keyWindow
        let keyName = key.map { word(String(describing: type(of: $0)) + ":" + $0.title) } ?? "none"
        let responder = key?.firstResponder.map { word(String(describing: type(of: $0))) } ?? "none"
        return "error=nofocus keyWindow=\(keyName) firstResponder=\(responder) active=\(NSApp.isActive ? 1 : 0)"
    }

    private static func middleEvent(_ type: CGEventType) -> NSEvent? {
        CGEvent(mouseEventSource: CGEventSource(stateID: .hidSystemState), mouseType: type,
                mouseCursorPosition: .zero, mouseButton: .center).flatMap { NSEvent(cgEvent: $0) }
    }

    private static func performMouse(_ words: [String], view: EditorTextView) -> String {
        let dx = words.count > 1 ? CGFloat(Double(words[1]) ?? 0) : 0
        let dy = words.count > 2 ? CGFloat(Double(words[2]) ?? 0) : 0
        func center() {
            guard let window = view.window else { return }
            let rect = view.convert(view.visibleRect, to: nil)
            mouseOrigin = window.convertPoint(toScreen: NSPoint(x: rect.midX, y: rect.midY))
            mouseLocation = mouseOrigin
        }
        switch words.first {
        case "down":
            center()
            EditorTextView.autoScrollTickCount = 0
            if let e = middleEvent(.otherMouseDown) { view.otherMouseDown(with: e) }
            mouseLocation = NSPoint(x: mouseOrigin.x + dx, y: mouseOrigin.y - dy)	// 画面の座標は上が正
            if let e = middleEvent(.otherMouseDragged) { view.otherMouseDragged(with: e) }
        case "click":
            if view.autoScroll.mode == 0 {
                center()
                EditorTextView.autoScrollTickCount = 0
            }
            if let e = middleEvent(.otherMouseDown) { view.otherMouseDown(with: e) }
            if let e = middleEvent(.otherMouseUp) { view.otherMouseUp(with: e) }
        case "move":
            mouseLocation = NSPoint(x: mouseOrigin.x + dx, y: mouseOrigin.y - dy)
            _ = view.autoScrollMouseMoved()
        case "up":
            if let e = middleEvent(.otherMouseUp) { view.otherMouseUp(with: e) }
        case "pinch", "hold":
            guard let controller = view.paneController else { return "error=nopane" }
            let rect = view.convert(view.visibleRect, to: nil), point = NSPoint(x: rect.midX, y: rect.midY)
            controller.pinch(in: view, by: 0, phase: .began, at: point)
            for word in words.dropFirst() { controller.pinch(in: view, by: CGFloat(Double(word) ?? 0), phase: .changed, at: point) }
            if words.first == "pinch" { controller.pinch(in: view, by: 0, phase: .ended, at: point) }
            view.window?.update()
            return "zoom=\(Int((controller.pinchZoom.zoom * 100).rounded())) top=\(view.topVisibleRow)"
                + " columns=\(view.settings.wrapColumns) status=\(controller.statusBar?.text(.zoom).replacingOccurrences(of: " ", with: "") ?? "-")"
        default:
            return "unknown"
        }
        view.window?.update()
        let s = view.autoScroll
        return "mode=\(s.mode) drag=\(s.dragMode ? 1 : 0) ticks=\(EditorTextView.autoScrollTickCount) top=\(view.topVisibleRow)"
            + " cursor=\(s.mode == 2 ? view.autoScrollCursorName : "-") marker=\(s.marker?.superview != nil ? 1 : 0)"
    }

    private static func selectEditorInputSource(_ editor: EditorTextView) {
        guard let id = editorInputSource, let context = editor.inputContext,
              context.selectedKeyboardInputSource != id,
              context.keyboardInputSources?.contains(id) == true else { return }
        context.selectedKeyboardInputSource = id
    }

    /// 第 35 步：`-SakuraUITestingImportFile` 指定时，设置的导入用测试用的 ini。核心库启动以后调用
    static func prepareSettingsImport() {
        guard isEnabled, let home, let name = UserDefaults.standard.string(forKey: "SakuraUITestingImportFile") else { return }
        let url = home.appendingPathComponent(name)
        if !FileManager.default.fileExists(atPath: url.path),
           var ini = try? Data(contentsOf: URL(fileURLWithPath: EditorCore.settingsFilePath)),
           let range = ini.range(of: Data("KeyBind[018]=0077,30602,".utf8)) {
            // 字节单位替换（UTF-8 的 BOM 留着：没有 BOM 的 ini 按 Shift_JIS 读，与 Windows 版相同）
            ini.replaceSubrange(range, with: Data("KeyBind[018]=0077,30401,".utf8))
            try? ini.write(to: url)
        }
        SettingsImporter.chooseFile = { url }
        SettingsImporter.relaunch = { NSApp.terminate(nil) }
    }

    /// 全面重测 4 の差の確認：`-SakuraUITestingSettings "節/キー=値;…"` で起動時に設定を変える（测试用の設定フォルダーの中だけ）。
    /// 節は `Types(.拡張子)` でその拡張子のタイプ別設定。`キー#n=値` はカンマ区切りの n 番目だけ（nInts・C[RUL] など）
    static func applyTestSettings() {
        guard isEnabled, let spec = UserDefaults.standard.string(forKey: "SakuraUITestingSettings") else { return }
        for item in spec.split(separator: ";") {
            guard let slash = item.firstIndex(of: "/"), let equal = item.firstIndex(of: "=") else { continue }
            var section = String(item[..<slash])
            var key = String(item[item.index(after: slash)..<equal])
            var value = String(item[item.index(after: equal)...])
            if section.hasPrefix("Types(."), section.hasSuffix(")") {
                section = "Types(\(EditorCore.typeIndex(ofExtension: String(section.dropFirst(7).dropLast()))))"
            }
            if let hash = key.firstIndex(of: "#"), let n = Int(key[key.index(after: hash)...]) {
                key = String(key[..<hash])
                var fields = (Ini.Section(name: section).string(key) ?? "").split(separator: ",", omittingEmptySubsequences: false).map(String.init)
                while fields.count <= n { fields.append("") }
                fields[n] = value
                value = fields.joined(separator: ",")
            }
            _ = Ini.Section(name: section).set(key, value)
        }
    }

    /// 启动时打开测试用的文件
    static var opensTestFile: Bool {
        isEnabled && (UserDefaults.standard.string(forKey: "SakuraUITestingOpenFile") != nil
                      || UserDefaults.standard.string(forKey: "SakuraUITestingOpenPath") != nil)
    }

    /// `-SakuraUITestingOpenFile` 指定时，做测试用的文件（已经有时不改）并打开
    static func openTestFileIfRequested() {
        guard isEnabled else { return }
        if let trigger = UserDefaults.standard.string(forKey: "SakuraUITestingOpenWhenExists"),
           !FileManager.default.fileExists(atPath: trigger) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { openTestFileIfRequested() }
            return
        }
        if let path = UserDefaults.standard.string(forKey: "SakuraUITestingOpenPath") {
            NSDocumentController.shared.openDocument(withContentsOf: URL(fileURLWithPath: path), display: true) { document, _, error in
                if let error { NSApp.presentError(error) }
                if let scene = storeScene, let controller = document?.windowControllers.first as? EditorWindowController {
                    DispatchQueue.main.async { prepareStoreScene(scene, controller) }
                }
            }
            return
        }
        guard let name = UserDefaults.standard.string(forKey: "SakuraUITestingOpenFile"), let url = testFile(name) else { return }
        NSDocumentController.shared.openDocument(withContentsOf: url, display: true) { _, _, _ in }
    }

    /// 设置文件夹里的测试用的文件（没有时做一个）
    private static func testFile(_ name: String) -> URL? {
        guard let url = home?.appendingPathComponent(name) else { return nil }
        if !FileManager.default.fileExists(atPath: url.path) {
            // 「a/b/c.txt」のようにフォルダーも付けられる（集中确认の長いパス・testManualCheck）
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? testFileContent.write(to: url, atomically: true, encoding: .utf8)
        }
        return url
    }

    // MARK: - 第 53 步：商店的截图

    /// `-SakuraUITestingStoreScene 名字`（和 `-SakuraUITestingOpenPath` 一起用）：文件打开后把窗口调成截图用的大小，再打开这个场面的窗口。
    /// editor：只有编辑画面；outline：アウトライン解析（左ドッキング）；find：検索ダイアログ；settings：タイプ別設定のカラー
    /// （界面测试 testStoreScreenshots 截图，macos/tools/store/compose_screenshots.swift 合成商店用的图）
    static var storeScene: String? {
        isEnabled ? UserDefaults.standard.string(forKey: "SakuraUITestingStoreScene") : nil
    }

    /// 截图用的编辑窗口的大小（点。16:10，Retina 是 2240×1400 像素）
    static let storeWindowSize = NSSize(width: 1120, height: 700)

    static let storeScenes = ["editor", "outline", "find", "settings"]

    static func prepareStoreScene(_ scene: String, _ controller: EditorWindowController) {
        guard let window = controller.window else { return }
        // 截图统一用浅色的外观（与 Mac 的深色模式的设置无关）
        NSApp.appearance = NSAppearance(named: .aqua)
        window.setContentSize(storeWindowSize)
        window.center()
        window.makeKeyAndOrderFront(nil)
        let view = controller.textView
        window.makeFirstResponder(view)
        // カーソルは addLine の行（样本的第 19 行。アウトラインではその関数が選ばれる）
        view.jumpFromOutline(line: 18, column: 9)
        switch scene {
        case "outline":
            OutlineDockSettings.set(["eOutlineDockSide": String(DockSide.left.rawValue)], typeIndex: view.document.typeIndex)
            CommandTable.perform(30930, from: view)	// F_OUTLINE アウトライン解析
            view.outlinePanel?.menuExpandAll(nil)	// すべて展開（クラスの中の関数も見える）
            window.makeFirstResponder(view)
            // 遅い機械（CI）では解析結果の表示が後になることがあるので、少し後にもう一度展開する
            for delay in [0.3, 1.0, 2.0] {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak view] in
                    guard let view else { return }
                    view.outlinePanel?.menuExpandAll(nil)
                    view.window?.makeFirstResponder(view)
                }
            }
        case "find":
            CommandTable.perform(30901, from: view)	// F_SEARCH_DIALOG
        case "settings":
            CommandTable.perform(31116, from: view)	// F_TYPE_COLOR タイプ別設定 > カラー
        default:
            break
        }
    }
}
