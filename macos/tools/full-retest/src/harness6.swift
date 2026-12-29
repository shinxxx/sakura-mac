// ===== 第 6 次全面重测（临时，只在本地运行，不提交） =====
import Carbon

final class R6UITests: XCTestCase {
    var app: XCUIApplication!
    var home = "r6-\(UUID().uuidString.prefix(6))"
    static let realHome: String = { String(cString: getpwuid(getuid())!.pointee.pw_dir) }()
    static let dir = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("SakuraMacUITest/r6")
    static let shotDir = dir.appendingPathComponent("shots")
    static let logURL = dir.appendingPathComponent("results.tsv")
    var area = ""

    override func setUpWithError() throws {
        continueAfterFailure = true
        EdgeGuard.test = self; EdgeGuard.install	// 画面の下の端（Dock）を押さないように見張る
        try FileManager.default.createDirectory(at: Self.shotDir, withIntermediateDirectories: true)
    }

    override func tearDown() {
        app?.terminate()
        app = nil
    }

    // MARK: helpers

    /// 印刷のテストで出るシステムの「允许"Sakura Note"查找本地网络中的设备？」が残ると、後のテストの対話框を隠す。
    /// テスト版のものと分かるとき（ユーザー自身の App が動いていない・文言が一致）だけ「不允许」を押す。「允许」は絶対に押さない
    func denyLocalNetworkPrompt() {
        let nc = XCUIApplication(bundleIdentifier: "com.apple.UserNotificationCenter")
        guard nc.state == .runningForeground || nc.state == .runningBackground else { return }
        let d = nc.dialogs.firstMatch
        guard d.exists, NSRunningApplication.runningApplications(withBundleIdentifier: "com.hanagumo.texteditor").isEmpty else { return }
        let t = d.staticTexts.allElementsBoundByIndex.map { ($0.value as? String) ?? $0.label }.joined(separator: " ")
        let deny = d.buttons.allElementsBoundByIndex.filter { ["不允许", "許可しない", "Don’t Allow"].contains($0.title.isEmpty ? $0.label : $0.title) }
        let ok = t.contains("Sakura Note") && (t.contains("本地网络") || t.contains("ローカルネットワーク") || t.contains("local network")) && deny.count == 1
        if ok { deny[0].click(); usleep(700_000) }
        print("DENY-PROMPT 文字=\(t) 按了不允许=\(ok) 还在=\(d.exists)")
    }

    func launch(_ extra: [String] = [], newHome: Bool = false, click: Bool = true) {
        if newHome { home = "r6-\(UUID().uuidString.prefix(6))" }
        app?.terminate()
        denyLocalNetworkPrompt()
        app = XCUIApplication()
        app.launchArguments = ["-SakuraUITesting", "YES", "-ApplePersistenceIgnoreState", "YES", "-AppleLanguages", "(ja)",
                               "-SakuraUITestingHome", home] + extra
        app.launch()
        _ = editor.waitForExistence(timeout: 10)
        _ = waitFor(timeout: 10) { self.editor.isHittable }
        _ = waitFor(timeout: 6) { self.app.dialogs.count == 0 }
        usleep(500_000)
        if click { editor.click() }
    }

    /// 对话框：根据做法不同，可能是 dialogs 或 windows
    func dlgEl(_ id: String) -> XCUIElement { let d = app.dialogs[id].firstMatch; return d.exists ? d : app.windows[id].firstMatch }

    func quit() {
        guard let app, app.state != .notRunning else { return }
        app.typeKey("q", modifierFlags: .command)
        // 保存の確認が出たら「保存しない」
        if waitFor(timeout: 2, { self.app.sheets.firstMatch.exists || self.app.dialogs.firstMatch.exists }) {
            for name in ["削除", "いいえ", "保存しない", "いいえ(N)"] where app.buttons[name].firstMatch.exists { app.buttons[name].firstMatch.click(); break }
        }
        if !app.wait(for: .notRunning, timeout: 10) { app.terminate() }
    }

    var editor: XCUIElement { app.textViews["editor"].firstMatch }
    var window: XCUIElement { app.windows.firstMatch }
    var text: String { (editor.value as? String ?? "").replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n") }
    var rowCol: String { let e = app.staticTexts["statusBar.rowCol"].firstMatch; guard e.exists else { return "（状态栏不显示）" }; return (e.value as? String ?? "?").replacingOccurrences(of: "  ", with: " ").trimmingCharacters(in: .whitespaces) }
    var encodingLabel: String { let e = app.staticTexts["statusBar.encoding"].firstMatch; return e.exists ? (e.value as? String ?? "?") : "（状态栏不显示）" }

    func key(_ k: String, _ f: XCUIElement.KeyModifierFlags = []) { app.typeKey(k, modifierFlags: f) }
    func esc() { key(XCUIKeyboardKey.escape.rawValue) }

    func waitFor(timeout: TimeInterval = 5, _ c: () -> Bool) -> Bool {
        let d = Date().addingTimeInterval(timeout)
        while Date() < d { if c() { return true }; usleep(200_000) }
        return c()
    }

    func esc_(_ s: String) -> String {
        s.replacingOccurrences(of: "\t", with: "\\t").replacingOccurrences(of: "\n", with: "\\n").replacingOccurrences(of: "\r", with: "\\r")
    }

    /// 記録：项目、预期、实际、结果（OK/NG/?/SKIP）。NG と ? のときは App 窗口を截图
    @discardableResult
    func rec(_ item: String, _ expected: String, _ actual: String, _ ok: Bool?, shot: Bool = false) -> Bool {
        let result = ok == nil ? "?" : (ok! ? "OK" : "NG")
        var shotName = ""
        if (ok != true || shot), let app, app.state == .runningForeground, app.windows.count == 0 || app.windows.firstMatch.frame.width > 1 {
            shotName = "\(area)-\(item)".replacingOccurrences(of: "[/\\\\:*?\"<>|`\\s]", with: "_", options: .regularExpression) + ".png"
            let target: XCUIScreenshotProviding = app.windows.count > 0 ? app.windows.firstMatch : XCUIScreen.main
            if app.windows.count > 0 { try? target.screenshot().pngRepresentation.write(to: Self.shotDir.appendingPathComponent(shotName)) }
            else { shotName = "" }
        }
        row(item, expected, actual, result, shotName)
        return ok == true
    }
    private func row(_ item: String, _ expected: String, _ actual: String, _ result: String, _ shotName: String) {
        let line = [area, item, esc_(expected), esc_(actual), result, shotName].joined(separator: "\t") + "\n"
        if let h = try? FileHandle(forWritingTo: Self.logURL) { h.seekToEndOfFile(); h.write(line.data(using: .utf8)!); try? h.close() }
        else { try? line.data(using: .utf8)!.write(to: Self.logURL) }
        print("EXPLORE\t" + line, terminator: "")
    }

    /// App が落ちた回数。XCTest は「… crashed in …」などをテストの失敗として記録するだけで、そこでテストが止まることもある
    /// （第 8 次では、⌘Q で落ちたのに結果の表には「落ちていない」とだけ書いてあった）。だから結果の表にも必ず NG の行を残す
    private(set) var crashes = 0
    override func record(_ issue: XCTIssue) {
        let t = issue.compactDescription
        if t.contains("crashed") || t.contains("has not loaded accessibility") {
            crashes += 1
            row("App が落ちた（このテストで \(crashes) 回目）", "落ちない", String(t.prefix(300)), "NG", "")	// rec は画面を撮ろうとして、また失敗を記録するので使わない
        }
        super.record(issue)
    }
    func skip(_ item: String, _ reason: String) { rec(item, "-", "不能自动：" + reason, nil) ; }

    /// メニューを閉じる（Esc を余分に押すと編集区の選択が解除されるので、メニュー名を押す）
    func closeMenu(_ top: XCUIElement) { if top.menus.firstMatch.menuItems.firstMatch.isHittable { top.click() }; usleep(150_000) }

    /// macOS 27.3 から「移動とサイズ変更」に見出しと同じ名前の項目（4分割）がある：同じ名前が複数なら最後（使える方）
    func pick(_ cur: XCUIElement, _ t: String) -> XCUIElement {
        let kids = cur.menus.firstMatch.children(matching: .menuItem)
        guard t.hasSuffix("分割") else { return kids[t] }
        let q = kids.matching(NSPredicate(format: "title == %@", t)); let n = q.count
        return n > 1 ? q.element(boundBy: n - 1) : kids[t]
    }

    @discardableResult
    func menu(_ path: [String]) -> Bool {
        let top = app.menuBars.menuBarItems[path[0]]
        guard top.exists else { return false }
        top.click()
        var cur: XCUIElement = top
        for (i, t) in path.dropFirst().enumerated() {
            let item = pick(cur, t)	// 子メニューと同じ名前の項目（開き直す > 開き直す）があるので直下だけ
            guard item.waitForExistence(timeout: 3) else { closeMenu(top); return false }
            if i + 2 < path.count { item.hover(); usleep(300_000) }
            else {
                // 子菜单可能还在展开：等它能点
                guard item.isEnabled else { closeMenu(top); return false }
                guard waitFor(timeout: 3, { item.isHittable }) else { print("MENU-NOT-HITTABLE \(path)"); closeMenu(top); return false }
                item.click()
            }
            cur = item
        }
        usleep(300_000)
        return true
    }

    func menuEnabled(_ path: [String]) -> Bool? {
        let top = app.menuBars.menuBarItems[path[0]]
        top.click()
        var cur: XCUIElement = top
        for t in path.dropFirst().dropLast() { cur = cur.menus.firstMatch.children(matching: .menuItem)[t]; guard cur.waitForExistence(timeout: 2) else { closeMenu(top); return nil }; cur.hover(); usleep(300_000) }
        let item = pick(cur, path.last!)
        let r: Bool? = item.waitForExistence(timeout: 2) ? item.isEnabled : nil
        closeMenu(top)
        return r
    }

    func menuChecked(_ path: [String]) -> Bool? {
        let top = app.menuBars.menuBarItems[path[0]]
        top.click()
        var cur: XCUIElement = top
        for t in path.dropFirst().dropLast() { cur = cur.menus.firstMatch.children(matching: .menuItem)[t]; cur.hover(); usleep(300_000) }
        let item = cur.menuItems[path.last!]
        var r: Bool? = nil
        if item.waitForExistence(timeout: 2) {
            let v = item.value
            r = (v as? String).map { !$0.isEmpty && $0 != "0" } ?? ((v as? Int) == 1)
        }
        closeMenu(top)
        return r
    }

    /// 第 5 次：输入法不切换。现在不是这个输入法时只记录（用户的输入法是 ABC，平时什么也不做）
    func setInput(_ id: String) {
        let cur = TISCopyCurrentKeyboardInputSource().takeRetainedValue()
        let curID = Unmanaged<CFString>.fromOpaque(TISGetInputSourceProperty(cur, kTISPropertyInputSourceID)).takeUnretainedValue() as String
        if curID != id { print("R5 WARNING input source is \(curID), not switching") }
    }

    func message() -> String? {
        let d = [app.sheets.firstMatch, app.dialogs.firstMatch]
        for x in d where x.exists {
            return x.staticTexts.allElementsBoundByIndex.compactMap { $0.value as? String }.filter { !$0.isEmpty }.joined(separator: " / ")
        }
        return nil
    }

    func clickButton(_ names: [String]) -> Bool {
        for n in names {
            // Touch Bar のある（ことになっている）機械では、同じ名前のボタンが Touch Bar にもある（押せない）：窓口の中のものから探す
            for b in [app.sheets.buttons[n].firstMatch, app.dialogs.buttons[n].firstMatch, app.windows.buttons[n].firstMatch, app.buttons[n].firstMatch] where b.exists && b.isHittable {
                b.click(); return true
            }
        }
        return false
    }

    func toggle(_ cb: XCUIElement, to on: Bool) {
        for attempt in 0..<3 {
            if ((cb.value as? Int) == 1) == on { return }
            if attempt == 0 { cb.click() } else { cb.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: 0.5)).click() }
            usleep(300_000)
        }
    }

    func setCombo(_ combo: XCUIElement, _ s: String) {
        combo.click(); combo.typeKey("a", modifierFlags: .command); combo.typeText(s)
    }

    /// 開くダイアログ（⌘O）でパスを開く
    func openViaPanel(_ url: URL) -> Bool {
        key("o", .command)
        var panel: XCUIElement = app
        for _ in 0..<6 { if app.dialogs.firstMatch.exists { panel = app.dialogs.firstMatch; break }; if app.sheets.firstMatch.exists { panel = app.sheets.firstMatch; break }; if app.windows["open-panel"].exists { panel = app.windows["open-panel"]; break }; if app.windows["開く"].exists { panel = app.windows["開く"]; break }; usleep(300_000) }
        setInput("com.apple.keylayout.ABC")
        panel.typeKey("g", modifierFlags: [.command, .shift])
        sleep(1)
        app.typeText(url.path)
        app.typeKey(.return, modifierFlags: [])
        sleep(1)
        app.typeKey(.return, modifierFlags: [])
        return documentWindow(url.lastPathComponent).waitForExistence(timeout: 10)
    }

    func documentWindow(_ name: String) -> XCUIElement {
        app.windows.matching(NSPredicate(format: "title == %@ OR title BEGINSWITH %@", name, name + " ")).firstMatch
    }

    func write(_ name: String, _ data: Data) -> URL {
        let u = Self.dir.appendingPathComponent("files").appendingPathComponent(name)
        try? FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: u)
        return u
    }

    func hex(_ d: Data) -> String { d.prefix(48).map { String(format: "%02x", $0) }.joined(separator: " ") + (d.count > 48 ? " …(\(d.count)B)" : "") }

    func pressKeys(_ keys: String) -> Bool {
        let board = NSPasteboard(name: NSPasteboard.Name("jp.sakura-editor.uitesting.keys"))
        board.clearContents()
        board.setString(keys, forType: .string)
        return waitFor(timeout: 15) { board.string(forType: .string)?.hasPrefix("DONE") == true }
    }

    func setClipboard(_ s: String) {
        let b = NSPasteboard(name: NSPasteboard.Name("jp.sakura-editor.uitesting"))
        b.clearContents(); b.setString(s, forType: .string)
    }
    func clipboard() -> String { NSPasteboard(name: NSPasteboard.Name("jp.sakura-editor.uitesting")).string(forType: .string) ?? "" }

    func newDoc(_ s: String) {
        key("a", .command); key(XCUIKeyboardKey.delete.rawValue)
        if !s.isEmpty { typeInEditor(s) }
    }
    /// ASCII でない文字は、キーで打たずに測試用の剪贴板から貼り付ける。XCUITest は ⌥ を押しながら 16 進数で打つので、
    /// ⌥ を続けて 2 回押すと開くほかの App（Claude のクイック入力など）が前に出て、残りの文字がそちらに入ることがあった（第 8 次全面测试）
    func typeInEditor(_ s: String) {
        if s.allSatisfy(\.isASCII) { editor.typeText(s) } else { setClipboard(s); key("v", .command); usleep(200_000) }
    }
    func top() { key(XCUIKeyboardKey.upArrow.rawValue, .command) }
    func end() { key(XCUIKeyboardKey.downArrow.rawValue, .command) }

    // MARK: 1. 编辑
    // MARK: - 第 6 次全面重测：菜单清单・逐项执行

    static let fixture = "#include \"tag4.h\"\nint main() {\n\treturn 0;\n}\nApple apple pineapple APPLE\n  hello world  \nｱｲｳｴｵ ＡＢＣ abc 123\n(x(y)z)\nlast line"
    var fixtureURL: URL { Self.dir.appendingPathComponent("files/sweep4.cpp") }

    func line(_ cols: [String]) {
        let u = Self.dir.appendingPathComponent(area + ".tsv")
        let s = cols.map { esc_($0) }.joined(separator: "\t") + "\n"
        if let h = try? FileHandle(forWritingTo: u) { h.seekToEndOfFile(); h.write(s.data(using: .utf8)!); try? h.close() }
        else { try? s.data(using: .utf8)!.write(to: u) }
    }

    func shot(_ name: String, _ el: XCUIElement? = nil) -> String {
        let n = name.replacingOccurrences(of: "[/\\\\:*?\"<>|`\\s]", with: "_", options: .regularExpression) + ".png"
        let target: XCUIElement = el ?? app.windows.firstMatch
        guard app.state == .runningForeground, target.exists else { return "" }
        try? target.screenshot().pngRepresentation.write(to: Self.shotDir.appendingPathComponent(n))
        return n
    }

    /// 菜单树：路径・可用・有无子菜单
    func walk(_ el: XCUIElement, _ path: [String], _ out: inout [(path: [String], enabled: Bool, sub: Bool)], depth: Int = 0) {
        let items = el.menus.firstMatch.children(matching: .menuItem).allElementsBoundByIndex
        for it in items {
            let t = it.title
            if t.isEmpty { continue }	// 分隔线
            let hasSub = it.menus.count > 0 || it.children(matching: .menu).count > 0
            out.append((path + [t], it.isEnabled, hasSub))
            if hasSub && it.isEnabled && depth < 3 {
                it.hover(); usleep(250_000)
                walk(it, path + [t], &out, depth: depth + 1)
            }
        }
    }

    func menuTree() -> [(path: [String], enabled: Bool, sub: Bool)] {
        var all: [(path: [String], enabled: Bool, sub: Bool)] = []
        for top in app.menuBars.firstMatch.children(matching: .menuBarItem).allElementsBoundByIndex {
            let t = top.title
            if t.isEmpty || t == "Apple" { continue }
            top.click(); usleep(300_000)
            all.append(([t], top.isEnabled, true))
            walk(top, [t], &all)
            top.click(); usleep(200_000)	// Esc を余分に押すと編集区の選択が解除される（モード解除）ので、メニュー名を押して閉じる
        }
        return all
    }

    func openFixture() {
        let u = write("sweep4.cpp", Self.fixture.data(using: .utf8)!)
        _ = openViaPanel(u)
        let w = documentWindow("sweep4.cpp")
        if w.exists { w.textViews["editor"].click() }
    }

    /// 状态：plain（打开的文件，未修改）・sel（选中 1 个词）・box（矩形选择）・modified・untitled・view（ビューモード）
    func setState(_ s: String) {
        switch s {
        case "untitled":
            launch(newHome: true)
        case "untitledText":
            launch(newHome: true); editor.typeText("abc def\nghi")
        default:
            // 開くパネルで開く（起動引数で開くと沙盒で書き込みの許可がなく、上書き保存できない）
            launch(newHome: true); openFixture()
            goLine(5)
            switch s {
            case "sel": key(XCUIKeyboardKey.rightArrow.rawValue, .shift); for _ in 0..<4 { key(XCUIKeyboardKey.rightArrow.rawValue, .shift) }
            case "box": _ = menu(["編集", "矩形選択", "矩形範囲選択開始"]); for _ in 0..<3 { key(XCUIKeyboardKey.rightArrow.rawValue) }; key(XCUIKeyboardKey.downArrow.rawValue)
            case "modified": editor.typeText("x"); key(XCUIKeyboardKey.delete.rawValue); editor.typeText("y")
            case "view": _ = menu(["設定", "ビューモード"])
            default: break
            }
        }
    }

    func goLine(_ n: Int) {
        key("j", .command)
        let jl = app.textFields["jumpLine"]
        if jl.waitForExistence(timeout: 3) { jl.typeKey("a", modifierFlags: .command); jl.typeText("\(n)\r"); _ = waitFor(timeout: 3) { !jl.exists } }
    }

    /// 各状态下菜单的可用・不可用
    func testInv2_MenuStatesSelection() {
        area = "inv-menu-states-sel"
        for st in ["sel", "box"] {
            setState(st)
            let tree = menuTree()
            for e in tree { line([st, e.path.joined(separator: " > "), e.enabled ? "1" : "0", e.sub ? "sub" : ""]) }
            print("R5 state \(st): \(tree.count) items")
        }
        app.terminate()
    }

    func testInv1_MenuStates() {
        area = "inv-menu-states"
        for st in ["untitled", "untitledText", "plain", "sel", "box", "modified", "view"] {
            setState(st)
            let tree = menuTree()
            for e in tree { line([st, e.path.joined(separator: " > "), e.enabled ? "1" : "0", e.sub ? "sub" : ""]) }
            print("R5 state \(st): \(tree.count) items")
        }
        app.terminate()
    }

    /// 逐项执行（叶子命令）。range：要做的顶层菜单
    func sweep(_ tops: [String], from start: Int = 0, to end: Int = .max) {
        launch(newHome: true)
        let tree = menuTree().filter { !$0.sub && $0.path.count >= 2 && tops.contains($0.path[0]) }
        let skip: [String] = ["終了", "Sakura Note を終了", "Sakura Note の全終了", "編集の全終了", "印刷...", "しまう", "最小化", "ズーム", "終了（ほかのウインドウは保持）"]
        for (i, e) in tree.enumerated() where i >= start && i <= end {
            let name = e.path.joined(separator: " > ")
            if skip.contains(e.path.last!) && !name.contains("印刷プレビュー") {
                line([String(i), name, "跳过", "-", "-", "-", "结束/打印/最小化：另外单独测"]); continue
            }
            // macOS が足す項目（サービス：Instruments などほかの App を起動する、ウィンドウの配置・隠す）は App の機能ではないので実行しない
            let system = ["すべてのウインドウを結合", "タブバーを表示", "すべてのタブを表示", "前のタブを表示", "次のタブを表示", "タブを新しいウインドウに移動", "Sakura Note を隠す", "ほかを隠す", "すべてを表示", "すべてをしまう", "画面全体に表示", "中央に配置", "フルスクリーンにする", "ウインドウをセットから削除"]
            if e.path.contains("サービス") || e.path.contains("移動とサイズ変更") || e.path.contains("フルスクリーンのタイル表示") || (e.path[0] != "設定" && system.contains(e.path.last!)) {
                line([String(i), name, "跳过", "-", "-", "-", "macOS 系统提供的项目（不是本 App 的功能）"]); continue
            }
            // 第 5 次：会在用户的浏览器里打开的命令不执行（规定不打开浏览器）
            if e.path.last!.contains("ブラウズ") {
                line([String(i), name, "跳过", "-", "-", "-", "会在用户的浏览器里打开（规定不打开浏览器）"]); continue
            }
            if app.state != .runningForeground || !documentWindow("sweep4.cpp").exists {
                setState("sel")
            } else {
                // 恢复内容和选区
                let w = documentWindow("sweep4.cpp")
                if w.exists && w.isHittable { w.click() } else { setState("sel") }
                for _ in 0..<3 where app.dialogs.count > 0 || app.sheets.count > 0 { esc() }
                setClipboard(Self.fixture); key("a", .command); key("v", .command); key(XCUIKeyboardKey.upArrow.rawValue, .command); for _ in 0..<4 { key(XCUIKeyboardKey.downArrow.rawValue) }
                for _ in 0..<5 { key(XCUIKeyboardKey.rightArrow.rawValue, .shift) }
                setClipboard("CLIP-BEFORE")
            }
            let t0 = text, rc0 = rowCol, wins0 = app.windows.allElementsBoundByIndex.map(\.title)
            let enabled = menuEnabledPath(e.path)
            var clicked = false
            if enabled == true { clicked = menu(e.path) }
            usleep(900_000)
            // 第 5 次：最后一个窗口被关掉时 App 结束（applicationShouldTerminateAfterLastWindowClosed）。查询前先看是否还在运行
            if app.state != .runningForeground {
                line([String(i), name, enabled.map { $0 ? "可用" : "灰" } ?? "?", clicked ? "已执行" : "未执行", "最后一个窗口关闭，App 结束（与原版关闭最后的编辑窗口相同）", "", ""])
                continue
            }
            let wins1 = app.windows.allElementsBoundByIndex.map(\.title)
            let dlg = [app.sheets.firstMatch, app.dialogs.firstMatch].first { $0.exists }
            var dlgInfo = ""
            var shotName = ""
            if let d = dlg {
                // 第 5 次：对话框在列举途中变化时 XCUI 会让测试失败，改用一次快照
                var all: [XCUIElementSnapshot] = []
                func walk(_ n: XCUIElementSnapshot) { all.append(n); n.children.forEach(walk) }
                if let sn = try? d.snapshot() { walk(sn) }
                let btn = all.filter { $0.elementType == .button }.map { $0.title.isEmpty ? $0.identifier : $0.title }.filter { !$0.isEmpty }
                func cnt(_ t: XCUIElement.ElementType) -> Int { all.filter { $0.elementType == t }.count }
                let chk = cnt(.checkBox), rad = cnt(.radioButton), pop = cnt(.popUpButton), tf = cnt(.textField) + cnt(.comboBox)
                let st = all.filter { $0.elementType == .staticText }.compactMap { $0.value as? String }.prefix(3).joined(separator: "/")
                dlgInfo = "对话框：\(st) 按钮=\(btn.prefix(12)) 勾选=\(chk) 单选=\(rad) 下拉=\(pop) 输入=\(tf)"
                shotName = shot("menu-\(i)-\(e.path.last!)", d)
                esc(); usleep(400_000)
                let escOK = !d.exists	// 第 7 次：Esc だけで閉じたか（ボタンが 1 つのメッセージは Return で閉じる：システムの通知に隠れるとクリックできない）
                if d.exists && d.buttons.count == 1 { key(XCUIKeyboardKey.return.rawValue); usleep(400_000) }
                if d.exists { for b in ["キャンセル", "Cancel", "IDCANCEL", "閉じる", "OK", "いいえ"] where d.buttons[b].exists { d.buttons[b].firstMatch.click(); break } }
                usleep(300_000)
                dlgInfo += " Esc后还在=\(d.exists)" + (escOK ? "" : "（Esc 没关掉，用按钮关的）")
            }
            let newWins = wins1.filter { !wins0.contains($0) }
            if !newWins.isEmpty && shotName.isEmpty { shotName = shot("menu-\(i)-\(e.path.last!)") }
            let front = app.windows.firstMatch.title
            let t1 = app.state == .runningForeground ? text : "<App 不在>"
            let diff = t0 == t1 ? "文本不变" : "文本变化：\(String(t1.prefix(60)))"
            let effect = "\(diff)；光标 \(rc0)→\(rowCol)；剪贴板=\(String(clipboard().prefix(40)))；新窗口=\(newWins)；前面=\(front)；\(dlgInfo)"
            line([String(i), name, enabled.map { $0 ? "可用" : "灰" } ?? "?", clicked ? "已执行" : "未执行", effect, shotName, ""])
            // 新开的窗口关掉（回到 sweep4.cpp）
            for w in newWins where !w.isEmpty && w != "sweep4.cpp" {
                let win = app.windows[w]; if win.exists { win.click(); key("w", .command); usleep(400_000); _ = clickButton(["削除", "保存しない", "いいえ"]) }
            }
        }
        app.terminate()
    }

    func menuEnabledPath(_ path: [String]) -> Bool? { menuEnabled(path) }

    /// 「保存して閉じる」の手前まで（最後のウィンドウを閉じると App が終わり、テストが止まる。残りは testSweep1c・testSweep1d）
    func testSweep1_File() { area = "sweep-ファイル"; sweep(["ファイル"], to: 5) }
    func testSweep2_Edit() { area = "sweep-編集"; sweep(["編集"]) }
    func testSweep3_Convert() { area = "sweep-変換"; sweep(["変換"]) }
    func testSweep3b_ConvertRest() { area = "sweep-変換-2"; sweep(["変換"], from: 23) }
    func testSweep4_Search() { area = "sweep-検索"; sweep(["検索"]) }
    func testSweep5_Tools() { area = "sweep-ツール"; sweep(["ツール"]) }
    func testSweep6_Settings() { area = "sweep-設定"; sweep(["設定"]) }
    func testSweep6b_SettingsRest() { area = "sweep-設定-2"; sweep(["設定"], from: 3) }
    func testSweep7_Window() { area = "sweep-ウィンドウ"; sweep(["ウィンドウ"]) }
    func testSweep7b_WindowRest() { area = "sweep-ウィンドウ-2"; sweep(["ウィンドウ"], from: 62) }
    /// ウィンドウ > すべて最小化（原版 F_MINIMIZE_ALL：全部の編集ウィンドウを最小化）。戻すのは Dock ではなく ウィンドウ一覧 から
    func testSweep7c_MinimizeAll() {
        area = "sweep-ウィンドウ-3"
        launch(newHome: true)
        let f = write("minall.txt", "M\n".data(using: .utf8)!)
        _ = openViaPanel(f)
        key("n", .command); usleep(800_000)
        let before = app.windows.allElementsBoundByIndex.filter { $0.isHittable }.map(\.title)
        let clicked = menu(["ウィンドウ", "すべて最小化"]); sleep(2)
        let after = app.windows.allElementsBoundByIndex.filter { $0.isHittable }.map(\.title)
        let all = app.windows.allElementsBoundByIndex.map(\.title)
        let shotN = screenShotCropped("sweep-minimize-all", NSScreen.main.map { CGRect(x: 0, y: 0, width: $0.frame.width, height: 40) } ?? .zero)
        rec("すべて最小化", "原版：全部の編集ウィンドウが最小化される", "点击=\(clicked) 之前可见=\(before) 之后可见=\(after) 窗口=\(all) 菜单栏截图 \(shotN)", clicked && after.isEmpty && !all.isEmpty, shot: false)
        // 戻す：ウィンドウ一覧 の 1 番
        app.activate(); usleep(500_000)
        let wm = app.menuBars.menuBarItems["ウィンドウ"]; wm.click(); usleep(400_000)
        let list = wm.menus.firstMatch.menuItems["ウィンドウ一覧"]; list.hover(); usleep(500_000)
        let first = list.menus.firstMatch.menuItems.element(boundBy: 0)
        let label = first.exists ? first.title : "-"
        if first.exists { first.click() } else { esc() }
        sleep(1)
        let back = app.windows.allElementsBoundByIndex.filter { $0.isHittable }.map(\.title)
        rec("すべて最小化 → ウィンドウ一覧から戻す", "選んだウィンドウが元に戻る", "选=\(label) 之后可见=\(back)", !back.isEmpty, shot: false)
        app.terminate()
    }
    func testSweep8_Help() { area = "sweep-ヘルプ"; sweep(["ヘルプ", "Sakura Note"]) }
}

extension R6UITests {
    func openSettings(_ kind: String) -> XCUIElement {
        let window = app.windows[kind]
        if kind == "CommonSettings" { key(",", .command) }
        else if !window.exists {	// 開いている間は「タイプ別設定...」が押せない（メニューが開いたままになる）
            let s = app.menuBars.menuBarItems["設定"]; s.click()
            let item = s.menuItems.matching(NSPredicate(format: "title BEGINSWITH 'タイプ別設定' AND NOT (title CONTAINS '一覧')")).firstMatch
            if item.waitForExistence(timeout: 3) { item.click() } else { esc() }
        }
        _ = window.waitForExistence(timeout: 5)
        return window
    }

    func pages(_ w: XCUIElement, _ prefix: String) -> [String] {
        w.staticTexts.matching(NSPredicate(format: "identifier BEGINSWITH %@", prefix)).allElementsBoundByIndex.map { String($0.identifier.dropFirst(prefix.count)) }
    }

    struct Ctl { let kind: String; let id: String; let value: String; let enabled: Bool }

    func controls(_ w: XCUIElement) -> [Ctl] {
        var r: [Ctl] = []
        func add(_ q: XCUIElementQuery, _ k: String) {
            for e in q.allElementsBoundByIndex where e.exists && !e.identifier.isEmpty && !e.identifier.hasPrefix("_") && e.isHittable {
                let v: String
                switch k {
                case "check", "radio": v = "\(e.value as? Int ?? -1)"
                default: v = (e.value as? String) ?? "\(e.value ?? "")"
                }
                r.append(Ctl(kind: k, id: e.identifier, value: v, enabled: e.isEnabled))
            }
        }
        add(w.checkBoxes, "check"); add(w.radioButtons, "radio"); add(w.popUpButtons, "popup")
        add(w.textFields, "text"); add(w.comboBoxes, "combo"); add(w.buttons, "button"); add(w.tables, "table")
        return r.filter { !["CommonSettingsOK", "CommonSettingsCancel", "TypeSettingsOK", "TypeSettingsCancel"].contains($0.id) }
    }

    /// 改一个控件：勾选翻转、单选点（未选的）、下拉选下一个、数字栏 +1
    func change(_ w: XCUIElement, _ c: Ctl) -> String? {
        guard c.enabled else { return nil }
        switch c.kind {
        case "check":
            let e = w.checkBoxes[c.id]; e.click(); usleep(150_000)
            let v = "\(e.value as? Int ?? -1)"; return v == c.value ? nil : v
        case "radio":
            if c.value == "1" { return nil }
            let e = w.radioButtons[c.id]; e.click(); usleep(150_000)
            return "\(e.value as? Int ?? -1)"
        case "popup":
            // 前に変えたラジオなどで灰になった一覧は押さない（一覧が開かないので、閉じるための Esc で設定の窓口が閉じてしまう。第 9 次のスクリーンのページ）
            let e = w.popUpButtons[c.id]; guard e.isEnabled else { return nil }; e.click(); usleep(300_000)
            let items = e.menuItems.allElementsBoundByIndex.filter { $0.isEnabled && !$0.title.isEmpty }
            if let next = items.first(where: { $0.title != c.value }) { next.click(); usleep(200_000); return (e.value as? String) ?? next.title }
            esc(); return nil
        case "text":
            let e = w.textFields[c.id]
            if let n = Int(c.value.trimmingCharacters(in: .whitespaces)) {
                // 第 5 次：前のチェックで灰になった欄・フォーカスが入らない欄は改めない（XCUI が止まる）
                guard e.exists, e.isEnabled, e.isHittable else { return nil }
                e.doubleClick(); usleep(150_000)
                guard (e.value(forKey: "hasKeyboardFocus") as? Bool) == true else { return nil }
                e.typeKey("a", modifierFlags: .command); e.typeText("\(n + 1)"); key(XCUIKeyboardKey.tab.rawValue); usleep(150_000)
                return (e.value as? String) ?? ""
            }
            return nil
        default: return nil
        }
    }

    func value(_ w: XCUIElement, _ c: Ctl) -> String {
        switch c.kind {
        case "check": return "\(w.checkBoxes[c.id].value as? Int ?? -1)"
        case "radio": return "\(w.radioButtons[c.id].value as? Int ?? -1)"
        case "popup": return (w.popUpButtons[c.id].value as? String) ?? ""
        case "text": return (w.textFields[c.id].value as? String) ?? ""
        default: return ""
        }
    }

    /// 页面里的值逐个改 → OK → 再打开核对 → 重启核对
    func settingsSweep(_ kind: String, prefix: String, okID: String, from start: Int = 0, only: [String] = [], skip: Set<String> = [], extra: [String] = []) {
        let homeName = "r5set-\(UUID().uuidString.prefix(6))"
        home = homeName
        launch(extra)
        var w = openSettings(kind)
        let allPages = pages(w, prefix)
        line(["页列表", allPages.joined(separator: ","), "\(allPages.count) 页"])
        w.buttons[okID].click(); usleep(500_000)
        for p in allPages.dropFirst(start) where only.isEmpty || only.contains(p) {
            w = openSettings(kind)
            w.staticTexts[prefix + p].click(); usleep(600_000)
            let ctls = controls(w)
            let pageShot = shot("set-\(kind)-\(p)", w)
            var changed: [(Ctl, String)] = []
            for c in ctls where ["check", "radio", "popup", "text"].contains(c.kind) && !skip.contains(c.id) {
                if let nv = change(w, c) { changed.append((c, nv)) }
                else { line([p, c.kind, c.id, c.value, c.enabled ? "可用" : "灰", "没改（灰/已选中/非数字栏）", "", pageShot]) }
            }
            // 按钮：每个点一次，看出什么，关掉
            var btnInfo: [String] = []
            for c in ctls where c.kind == "button" && c.enabled {
                let b = w.buttons[c.id]; guard b.exists, b.isHittable else { continue }
                let before = app.windows.count, sheets = app.sheets.count + w.sheets.count
                b.click(); usleep(700_000)
                let d = [w.sheets.firstMatch, app.sheets.firstMatch, app.dialogs.firstMatch].first { $0.exists }
                var info = "\(c.id)："
                if let d { info += "出 \(d.identifier.isEmpty ? "对话框" : d.identifier) \(d.staticTexts.allElementsBoundByIndex.prefix(2).compactMap { $0.value as? String })"; _ = shot("set-\(kind)-\(p)-\(c.id)", d); esc(); usleep(300_000); if d.exists { _ = clickButton(["キャンセル", "Cancel", "IDCANCEL", "閉じる", "OK"]) } }
                else if app.windows.count > before { info += "出新窗口"; _ = shot("set-\(kind)-\(p)-\(c.id)"); esc() }
                else { info += "没有出窗口（\(sheets)）" }
                btnInfo.append(info)
                if !w.exists { w = openSettings(kind); w.staticTexts[prefix + p].click(); usleep(400_000) }
            }
            if !btnInfo.isEmpty { line([p, "buttons", btnInfo.joined(separator: " | ")]) }
            if !w.exists { line([p, "!", "设定窗口被关掉了"]); continue }
            // 同じ組のラジオボタンは最後に押したものだけが残る：OK を押す前の画面の値と比べる
            changed = changed.map { $0.0.kind == "radio" ? ($0.0, value(w, $0.0)) : $0 }
            w.buttons[okID].click(); usleep(600_000)
            // 再打开
            w = openSettings(kind); w.staticTexts[prefix + p].click(); usleep(500_000)
            var again: [String: String] = [:]
            for (c, _) in changed { again[c.id] = value(w, c) }
            w.buttons[okID].click(); usleep(400_000)
            // 重启
            quit(); launch()
            w = openSettings(kind); w.staticTexts[prefix + p].click(); usleep(500_000)
            for (c, nv) in changed {
                let r = value(w, c)
                let ok = again[c.id] == nv && r == nv
                line([p, c.kind, c.id, c.value, "可用", "改为 \(nv)", "OK 后再开=\(again[c.id] ?? "?")；重启后=\(r)", ok ? "OK" : "NG", pageShot])
            }
            w.buttons[okID].click(); usleep(400_000)
        }
        app.terminate()
    }

    func testSet1_Common() { area = "settings-common"; settingsSweep("CommonSettings", prefix: "CommonSettingsPage_", okID: "CommonSettingsOK") }
    func testSet2_Type() { area = "settings-type"; settingsSweep("TypeSettings", prefix: "TypeSettingsPage_", okID: "TypeSettingsOK") }
    func testSet2c_TypeKeywordHelp() { area = "settings-type-3"; settingsSweep("TypeSettings", prefix: "TypeSettingsPage_", okID: "TypeSettingsOK", from: 5) }
    func testSet2b_TypeRest() { area = "settings-type-2"; settingsSweep("TypeSettings", prefix: "TypeSettingsPage_", okID: "TypeSettingsOK", from: 4) }
    /// スクリーンのページだけ（一覧に入れない。単独で動かし直すとき用）
    func testSet2d_TypeScreen() { area = "settings-type-4"; settingsSweep("TypeSettings", prefix: "TypeSettingsPage_", okID: "TypeSettingsOK", only: ["スクリーン"]) }
    /// 「バックアップファイルを作成する」を押してある状態から（押していないと、このページのほかの項目は灰のまま：第 9 次）。詳細設定でないとき・詳細設定のとき
    func testSet1c_CommonBackup() {
        area = "settings-common-3"
        for more in ["", ";Common/bBackUpPathAdvanced=1"] {
            settingsSweep("CommonSettings", prefix: "CommonSettingsPage_", okID: "CommonSettingsOK", only: ["バックアップ"], skip: ["IDC_CHECK_BACKUP", "IDC_CHECK_BACKUP_ADVANCED", "IDC_CHECK_BACKUPFOLDER"],
                          extra: ["-SakuraUITestingSettings", "Common/bBackUp=1" + more])
        }
        // ファイル名の付け方は 4 つで 1 組：1 つずつ選んで確かめる
        launch(["-SakuraUITestingSettings", "Common/bBackUp=1"], newHome: true)
        func open() -> XCUIElement { let w = openSettings("CommonSettings"); w.staticTexts["CommonSettingsPage_バックアップ"].click(); usleep(500_000); return w }
        func on(_ w: XCUIElement, _ id: String) -> String { "\(w.radioButtons[id].value as? Int ?? -1)" }
        for id in ["IDC_RADIO_BACKUP_TYPE1", "IDC_RADIO_BACKUP_TYPE3", "IDC_RADIO_BACKUP_DATETYPE2", "IDC_RADIO_BACKUP_DATETYPE1"] {
            var w = open(); let first = on(w, id); w.radioButtons[id].click(); usleep(200_000); w.buttons["CommonSettingsOK"].click(); usleep(500_000)
            w = open(); let again = on(w, id); w.buttons["CommonSettingsOK"].click(); usleep(400_000)
            quit(); launch(["-SakuraUITestingSettings", "Common/bBackUp=1"]); w = open(); let r = on(w, id); w.buttons["CommonSettingsOK"].click(); usleep(400_000)
            line(["バックアップ", "radio", id, first, "可用", "改为 1", "OK 后再开=\(again)；重启后=\(r)", again == "1" && r == "1" ? "OK" : "NG", ""])
        }
        app.terminate()
    }
    func testSet1b_CommonRest() { area = "settings-common-2"; settingsSweep("CommonSettings", prefix: "CommonSettingsPage_", okID: "CommonSettingsOK", from: 7) }
}

extension R6UITests {
    /// 前面の対話框（sheet・dialog・編集窓口以外の新しい窓口）
    func topDialog(excluding: [String]) -> XCUIElement? {
        if app.sheets.firstMatch.exists { return app.sheets.firstMatch }
        if app.dialogs.firstMatch.exists { return app.dialogs.firstMatch }
        // 第 8 次：ヘルプの窓口（ふつうの窓口になった、S78）を对话框と取りちがえない
        let w = app.windows.allElementsBoundByIndex.first { $0.identifier != "HelpWindow" && !excluding.contains($0.title) && !$0.title.hasPrefix("sweep4.cpp") && !$0.title.hasPrefix("(無題)") && !$0.textViews["editor"].exists }
        return w
    }

    /// 第 8 次：对话框の「ヘルプ」で開いたヘルプの窓口を閉じる（残っていると次の操作がそちらへ行く）
    func closeHelp() {
        let help = app.windows["HelpWindow"].firstMatch
        guard help.exists else { return }
        help.buttons["_XCUI:CloseWindow"].firstMatch.click(); usleep(400_000)
    }

    func ctlName(_ e: XCUIElement) -> String {
        if !e.identifier.isEmpty && !e.identifier.hasPrefix("_") { return e.identifier }
        if !e.title.isEmpty { return e.title }
        if !e.label.isEmpty { return e.label }
        return ""
    }

    /// 一个对话框：列出所有控件，逐个操作并记录；每个按钮按一次；Esc・Return・Tab
    /// 第 5 次：macOS のファイルパネル（開く・保存・インポート・マクロ）は、一覧の行（ユーザーのフォルダー名）を控件として点かない。
    /// 本 App が足した付属ビューの控件（文字コード・CP・BOM・改行など）と名前のあるボタンだけ
    static var panelMode = false
    /// 第 9 次：find を渡すと、ダイアログの中から開くダイアログ（下のダイアログと取りちがえないように名前で探す。本文は作り直さない。open は下のダイアログから開く）
    func dialogSweep(_ name: String, find: (() -> XCUIElement?)? = nil, open: () -> Void) {
        let base = app.windows.allElementsBoundByIndex.map(\.title)
        func current() -> XCUIElement? { if let find { return find() }; return topDialog(excluding: base) }
        func reopen() -> XCUIElement? {
            if let d = current(), d.exists { return d }
            if find == nil { resetSel() }
            open(); usleep(900_000)
            return current()
        }
        /// 第 8 次：ボタンで開いた別の窓口（フォント・ライセンス情報など）を閉じる。残っていると、あとのボタン・Esc が効かない（第 7 次までの印刷ページ設定・バージョン情報）
        func closeExtra(_ before: [String]) {
            func extra() -> XCUIElement? { app.windows.allElementsBoundByIndex.first { !before.contains($0.title) && !$0.textViews["editor"].exists } }
            guard extra() != nil else { return }
            esc(); usleep(400_000)
            if let x = extra() { let c = x.buttons["_XCUI:CloseWindow"].firstMatch; if c.exists { c.click(); usleep(400_000) } }
        }
        /// 第 8 次：ボタンで検索などが動いて結果の窓口（編集の窓口）が開いたら、起動し直す。
        /// 残っていると、その窓口を対話框と取りちがえて、そのツールバーのボタンを押したり、Esc・Return を「対话框还在」と書いたりしていた（第 7 次までの Grep・Grep置換）
        func dropResults() {
            let extra = app.windows.allElementsBoundByIndex.filter { !base.contains($0.title) && !$0.title.hasPrefix("sweep4.cpp") && !$0.title.hasPrefix("(無題)") && $0.textViews["editor"].exists }
            guard app.state != .runningForeground || !extra.isEmpty else { return }
            app.terminate(); setState("sel")
        }
        func closeAll() {
            for _ in 0..<4 {
                guard let d = current(), d.exists else { return }
                esc(); usleep(400_000)
                if d.exists { for b in ["キャンセル", "Cancel", "IDCANCEL", "閉じる", "閉じる(C)", "キャンセル(X)", "OK"] where d.buttons[b].exists { d.buttons[b].firstMatch.click(); usleep(300_000); break } }
            }
        }
        closeAll(); if find == nil { resetSel() }
        guard let d0 = reopen(), d0.exists else { line([name, "-", "打开", "对话框没出现", "NG"]); return }
        _ = shot("dlg-\(name)", d0)
        // 清单
        var inv: [(String, String, Int)] = []	// kind, name, index
        for (k, q) in [("check", d0.checkBoxes), ("radio", d0.radioButtons), ("popup", d0.popUpButtons), ("text", d0.textFields), ("combo", d0.comboBoxes), ("slider", d0.sliders), ("stepper", d0.steppers), ("table", d0.tables), ("outline", d0.outlines), ("button", d0.buttons)] {
            if Self.panelMode && ["text", "table", "outline"].contains(k) { continue }
            for (i, e) in q.allElementsBoundByIndex.enumerated() where e.exists && e.isHittable {
                let n = ctlName(e)
                if n.hasPrefix("_XCUI") { continue }
                if Self.panelMode && (["text", "table", "outline"].contains(k) || (k == "button" && (n.isEmpty || !e.isEnabled && n.count < 2))) { continue }
                inv.append((k, n, i))
            }
        }
        line([name, "清单", "\(inv.count) 个控件", inv.map { "\($0.0):\($0.1)" }.joined(separator: " | ")])
        // 各控件
        for (k, n, i) in inv where k != "button" {
            guard let d = reopen(), d.exists else { line([name, k, n, "对话框不在", "NG"]); continue }
            let q: XCUIElementQuery
            switch k { case "check": q = d.checkBoxes; case "radio": q = d.radioButtons; case "popup": q = d.popUpButtons; case "text": q = d.textFields; case "combo": q = d.comboBoxes; case "slider": q = d.sliders; case "stepper": q = d.steppers; case "table": q = d.tables; default: q = d.outlines }
            guard i < q.count else { line([name, k, n, "找不到", "?"]); continue }
            let e = q.element(boundBy: i)
            if !e.isEnabled { line([name, k, n, "灰（不可用）", "OK"]); continue }
            let v0 = "\(e.value ?? "")"
            var v1 = "", note = ""
            switch k {
            case "check":
                e.click(); usleep(200_000)
                // チェックを入れただけで確認のメッセージが出る項目（剪贴板が空のときの Grep置換「クリップボードの内容で置換」など）：書いて OK で閉じる
                if !e.exists, let m = message() { _ = clickButton(["OK"]); usleep(400_000); note = "点了以后出提示「\(m)」，按 OK 以后=\(e.exists ? "\(e.value ?? "")" : "?")"; break }
                v1 = "\(e.value ?? "")"; e.click(); usleep(150_000)
                note = "\(v0)→\(v1)→\(e.value ?? "")（还原）"
            case "radio":
                e.click(); usleep(200_000); v1 = "\(e.value ?? "")"; note = "点击后=\(v1)"
            case "popup":
                e.click(); usleep(300_000)
                let items = Array(e.menuItems.allElementsBoundByIndex.prefix(Self.panelMode ? 25 : 10_000)).filter { !$0.title.isEmpty }
                let titles = items.map { "\($0.title)\($0.isEnabled ? "" : "(灰)")" }
                if let next = items.first(where: { $0.isEnabled && $0.title != v0 }) { next.click() } else { esc() }
                usleep(300_000); v1 = "\(e.value ?? "")"
                note = "选项=\(titles.prefix(20))；\(v0)→\(v1)"
                // 还原
                e.click(); usleep(300_000); let back = e.menuItems[v0]; if back.exists { back.click() } else { esc() }
            case "text", "combo":
                e.click(); e.typeKey("a", modifierFlags: .command); e.typeText("r4x"); usleep(200_000)
                v1 = "\(e.value ?? "")"; note = "\(v0)→\(v1)"
                e.typeKey("a", modifierFlags: .command); if v0.isEmpty { e.typeKey(XCUIKeyboardKey.delete.rawValue, modifierFlags: []) } else { e.typeText(v0) }
            case "slider":
                e.adjust(toNormalizedSliderPosition: 0.8); v1 = "\(e.value ?? "")"; note = "\(v0)→\(v1)"
            case "stepper":
                e.buttons.element(boundBy: 0).click(); v1 = "\(e.value ?? "")"; note = "点增加按钮"
            default:
                let rows = e.tableRows.count + e.outlineRows.count
                if rows > 0 { (e.tableRows.count > 0 ? e.tableRows : e.outlineRows).element(boundBy: 0).click() }
                note = "行数=\(rows)，点第一行"
            }
            let still = d.exists
            line([name, k, n, note, still ? "对话框还在" : "对话框关了"])
        }
        // 各按钮（关闭类最后）
        let closers = ["キャンセル", "Cancel", "IDCANCEL", "閉じる", "閉じる(C)", "キャンセル(X)", "OK", "IDOK"]
        let btns = inv.filter { $0.0 == "button" }
        for (_, n, i) in btns.sorted(by: { (closers.contains($0.1) ? 1 : 0) < (closers.contains($1.1) ? 1 : 0) }) {
            guard let d = reopen(), d.exists else { line([name, "button", n, "对话框不在", "NG"]); continue }
            guard i < d.buttons.count else { continue }
            let e = d.buttons.element(boundBy: i)
            if !e.isEnabled { line([name, "button", n, "灰（不可用）", "OK"]); continue }
            if ["_XCUI:MinimizeWindow", "_XCUI:ZoomWindow", "_XCUI:FullScreenWindow"].contains(e.identifier) { line([name, "button", n, "标题栏的最小化・放大：不按（收进 Dock 以后，后面的行测不到）", "跳过"]); continue }
            if n.contains("http") || n.contains("github") || n.contains(".io") { line([name, "button", n, "网页链接：不在用户的浏览器里打开（只确认存在）", "跳过"]); continue }
            if !e.isHittable { line([name, "button", n, "被别的窗口挡住，点不到（脚本的限制；表头另有专门测试）", "跳过"]); continue }
            let wins0 = app.windows.allElementsBoundByIndex.map(\.title), t0 = text, rc0 = rowCol
            let sheets0 = app.sheets.count + app.dialogs.count
            e.click(); usleep(900_000)
            var extra = ""
            let sheets1 = app.sheets.count + app.dialogs.count
            if sheets1 > sheets0 || app.windows.allElementsBoundByIndex.map(\.title) != wins0 {
                let s = shot("dlg-\(name)-btn-\(n)", nil); extra = "出现新对话框/窗口（截图 \(s)）"
            }
            let menuOpen = popup()
            if menuOpen.exists { extra += " 弹出菜单=\(menuOpen.children(matching: .menuItem).allElementsBoundByIndex.prefix(8).map(\.title))"; esc() }
            let closed = !d.exists
            line([name, "button", n, "\(extra) 文本\(t0 == text ? "不变" : "变化") 光标 \(rc0)→\(rowCol)", closed ? "对话框关了" : "对话框还在"])
            if !closed && sheets1 > sheets0 { esc(); usleep(400_000) }
            closeHelp()
            if !closed { closeExtra(wins0) }
            if closed { closeAll() }
            dropResults()
        }
        // Esc・Return・Tab
        closeAll()
        if let d = reopen(), d.exists { esc(); usleep(500_000); line([name, "键", "Esc", d.exists ? "对话框还在" : "关闭", ""]) }
        closeAll()
        if let d = reopen(), d.exists {
            var seq: [String] = []
            for _ in 0..<min(inv.count + 2, 25) {
                app.typeKey(XCUIKeyboardKey.tab.rawValue, modifierFlags: [])
                let f = d.descendants(matching: .any).matching(NSPredicate(format: "hasKeyboardFocus == true")).firstMatch
                seq.append(f.exists ? ctlName(f) : "?")
            }
            line([name, "键", "Tab 顺序", seq.joined(separator: " → "), ""])
        }
        closeAll()
        if let d = reopen(), d.exists {
            let t0 = text
            app.typeKey(XCUIKeyboardKey.return.rawValue, modifierFlags: []); usleep(800_000)
            line([name, "键", "Return（默认按钮）", d.exists ? "对话框还在" : "关闭", "文本\(t0 == text ? "不变" : "变化")"])
        }
        closeAll()
    }

    /// 「フルスクリーンのタイル表示」だけ（全画面の切り替えの間は窓口が見つからないことがある：ほかの項目を巻き込まないように分けた。第 9 次）
    func testSys0b_FullScreenTile() {
        area = "sysmenu"
        setState("plain")
        let w = { self.documentWindow("sweep4.cpp") }
        func frame() -> String { guard waitFor(timeout: 12, { w().exists }) else { return "窓口なし" }; let f = w().frame; return "\(Int(f.minX)),\(Int(f.minY)) \(Int(f.width))x\(Int(f.height))" }
        // フルスクリーンのタイル表示 > 画面左側（もう一つの窓口を選ぶ画面になる。Esc で取消）
        key("n", .command); usleep(600_000); w().click()
        let enT = menuEnabled(["ウィンドウ", "フルスクリーンのタイル表示", "画面左側"])
        if enT == true { _ = menu(["ウィンドウ", "フルスクリーンのタイル表示", "画面左側"]); sleep(3); _ = shot("sysmenu-tile-left", nil); esc(); sleep(1); sleep(2); key("f", [.command, .control]); sleep(3); app.activate(); sleep(1) }
        line(["ウィンドウ > フルスクリーンのタイル表示 > 画面左側", enT == true ? "可用" : "灰/?", "执行后=\(frame())", ""])
        let enR = menuEnabled(["ウィンドウ", "フルスクリーンのタイル表示", "画面右側"])
        line(["ウィンドウ > フルスクリーンのタイル表示 > 画面右側", enR == true ? "可用" : "灰/?", "和左側同样（只确认可用）", ""])
        line(["ウィンドウ > ウインドウをセットから削除", menuEnabled(["ウィンドウ", "ウインドウをセットから削除"]) == true ? "可用" : "灰", "只在 Stage Manager 等的组里有效", ""])
        app.terminate()
    }

    func testD01() { area = "dlg"; setState("sel"); dialogSweep("検索") { _ = menu(["検索", "検索..."]) }; app.terminate() }
    func testD02() { area = "dlg"; setState("sel"); dialogSweep("置換") { _ = menu(["検索", "置換..."]) }; app.terminate() }
    func testD03() { area = "dlg"; setState("sel"); dialogSweep("Grep") { _ = menu(["検索", "Grep..."]) }; app.terminate() }
    func testD04() { area = "dlg"; setState("sel"); dialogSweep("Grep置換") { _ = menu(["検索", "Grep置換..."]) }; app.terminate() }
    func testD05() { area = "dlg"; setState("sel"); dialogSweep("ジャンプ") { _ = menu(["検索", "指定行へジャンプ..."]) }; app.terminate() }
    func testD06() { area = "dlg"; setState("sel"); dialogSweep("アウトライン解析") { _ = menu(["検索", "アウトライン解析..."]) }; app.terminate() }
    func testD19b() { area = "dlg-2"; Self.panelMode = true; setState("sel"); dialogSweep("開く") { _ = menu(["ファイル", "開く..."]) }; Self.panelMode = false; app.terminate() }
    func testD20b() { area = "dlg-2"; Self.panelMode = true; setState("sel"); dialogSweep("名前を付けて保存") { _ = menu(["ファイル", "名前を付けて保存..."]) }; Self.panelMode = false; app.terminate() }
    func testD21b() { area = "dlg-2"; Self.panelMode = true; setState("sel"); dialogSweep("閉じて開く") { _ = menu(["ファイル", "閉じて開く..."]) }; Self.panelMode = false; app.terminate() }
    func testD22b() { area = "dlg-2"; Self.panelMode = true; setState("sel"); dialogSweep("キーマクロの読み込み") { _ = menu(["ツール", "キーマクロの読み込み"]) }; Self.panelMode = false; app.terminate() }
    func testD23b() { area = "dlg-2"; Self.panelMode = true; setState("sel"); dialogSweep("名前を指定してマクロ実行") { _ = menu(["ツール", "名前を指定してマクロ実行..."]) }; Self.panelMode = false; app.terminate() }
    func testD18b() { area = "dlg-2"; Self.panelMode = true; setState("sel"); dialogSweep("Windows 版の設定をインポート") { _ = menu(["設定", "Windows 版の設定をインポート…"]) }; Self.panelMode = false; app.terminate() }
    func testD09b() { area = "dlg-2"; setState("sel"); dialogSweep("ブックマークの一覧") { _ = menu(["検索", "ブックマーク", "ブックマークの一覧..."]) }; app.terminate() }
    func testD07b() { area = "dlg-2"; setState("sel"); dialogSweep("キーワードを指定してタグジャンプ") { _ = menu(["検索", "キーワードを指定してタグジャンプ..."]) }; app.terminate() }
    func testD07() { area = "dlg"; setState("sel"); dialogSweep("キーワードを指定してタグジャンプ") { _ = menu(["検索", "キーワードを指定してタグジャンプ..."]) }; app.terminate() }
    func testD08() { area = "dlg"; setState("sel"); dialogSweep("DIFF差分表示") { _ = menu(["検索", "DIFF差分表示..."]) }; app.terminate() }
    func testD09() { area = "dlg"; setState("sel"); dialogSweep("ブックマークの一覧") { _ = menu(["検索", "ブックマーク", "ブックマークの一覧..."]) }; app.terminate() }
    func testD10() { area = "dlg"; setState("sel"); dialogSweep("印刷ページ設定") { _ = menu(["ファイル", "印刷ページ設定..."]) }; app.terminate() }
    func testD11() { area = "dlg"; setState("sel"); dialogSweep("ファイルのプロパティ") { _ = menu(["ファイル", "ファイルのプロパティ"]) }; app.terminate() }
    func testD12() { area = "dlg"; setState("sel"); dialogSweep("コントロールコード入力") { _ = menu(["編集", "挿入", "コントロールコード入力..."]) }; app.terminate() }
    func testD13() { area = "dlg"; setState("sel"); dialogSweep("ウィンドウ一覧") { _ = menu(["ウィンドウ", "ウィンドウ一覧表示..."]) }; app.terminate() }
    func testD14() { area = "dlg"; setState("sel"); dialogSweep("履歴の管理") { _ = menu(["設定", "履歴の管理..."]) }; app.terminate() }
    func testD15() { area = "dlg"; setState("sel"); dialogSweep("文字コードセット指定") { _ = menu(["設定", "文字コードセット指定..."]) }; app.terminate() }
    func testD16() { area = "dlg"; setState("sel"); dialogSweep("タイプ別設定一覧") { _ = menu(["設定", "タイプ別設定一覧..."]) }; app.terminate() }
    func testD17() { area = "dlg"; setState("sel"); dialogSweep("バージョン情報") { _ = menu(["ヘルプ", "バージョン情報"]) }; app.terminate() }
    func testD18() { area = "dlg"; setState("sel"); dialogSweep("Windows 版の設定をインポート") { _ = menu(["設定", "Windows 版の設定をインポート…"]) }; app.terminate() }
    func testD19() { area = "dlg"; setState("sel"); dialogSweep("開く") { _ = menu(["ファイル", "開く..."]) }; app.terminate() }
    func testD20() { area = "dlg"; setState("sel"); dialogSweep("名前を付けて保存") { _ = menu(["ファイル", "名前を付けて保存..."]) }; app.terminate() }
    func testD21() { area = "dlg"; setState("sel"); dialogSweep("閉じて開く") { _ = menu(["ファイル", "閉じて開く..."]) }; app.terminate() }
    func testD22() { area = "dlg"; setState("sel"); dialogSweep("キーマクロの読み込み") { _ = menu(["ツール", "キーマクロの読み込み"]) }; app.terminate() }
    func testD23() { area = "dlg"; setState("sel"); dialogSweep("名前を指定してマクロ実行") { _ = menu(["ツール", "名前を指定してマクロ実行..."]) }; app.terminate() }
    func testD24() { area = "dlg"; setState("sel"); dialogSweep("ファイルツリー") { _ = menu(["検索", "ファイルツリー"]) }; app.terminate() }
    func testD25() { area = "dlg"; setState("sel"); dialogSweep("ライセンス情報") { _ = menu(["Sakura Note", "ライセンス情報…"]) }; app.terminate() }
    func testD90_Compare() {
        area = "dlg"; setState("sel")
        key("n", .command); usleep(600_000); documentWindow("sweep4.cpp").click()
        dialogSweep("ファイル内容比較") { _ = menu(["検索", "ファイル内容比較..."]) }
        app.terminate()
    }
    /// 印刷・フォント設定：系统面板。控件不逐个改（不打印、不改用户的字体），打开→截图→取消
    func testD91_PrintAndFontPanels() {
        area = "dlg"; setState("sel")
        for (n, p) in [("印刷", ["ファイル", "印刷..."]), ("フォント設定", ["設定", "フォント設定..."])] {
            let wins0 = app.windows.allElementsBoundByIndex.map(\.title)
            _ = menu(p); sleep(2)
            let d = [app.sheets.firstMatch, app.dialogs.firstMatch].first { $0.exists } ?? app.windows.allElementsBoundByIndex.first { !wins0.contains($0.title) }
            let s = d.map { shot("dlg-\(n)", $0) } ?? ""
            let btn = d?.buttons.allElementsBoundByIndex.map { $0.title.isEmpty ? $0.identifier : $0.title }.filter { !$0.isEmpty }.prefix(15) ?? []
            line([n, "清单", "出现=\(d != nil)", "按钮=\(Array(btn))", s])
            esc(); usleep(600_000)
            if let d, d.exists { _ = clickButton(["キャンセル", "Cancel"]) ; if d.exists && n == "フォント設定" { d.buttons[XCUIIdentifierCloseWindow].firstMatch.click() } }
            line([n, "键", "Esc", (d?.exists ?? false) ? "还在" : "关闭", ""])
        }
        app.terminate()
    }
    /// macOS 系统提供的菜单项目（サービス以外）：执行、核对、恢复
    func testSys0_SystemMenuItems() {
        area = "sysmenu"
        setState("plain")
        let w = { self.documentWindow("sweep4.cpp") }
        func frame() -> String { let f = w().frame; return "\(Int(f.minX)),\(Int(f.minY)) \(Int(f.width))x\(Int(f.height))" }
        let app0 = "Sakura Note"
        // 隠す
        _ = menu([app0, "\(app0) を隠す"]); sleep(1)
        let hidden = !w().isHittable
        app.activate(); sleep(1)
        line(["\(app0) を隠す", "App 隐藏", "执行后看不见=\(hidden)，activate 后看得见=\(w().isHittable)", hidden ? "OK" : "NG"])
        // ほかを隠す → すべてを表示（ほかの App は元に戻す）
        let ok1 = menu([app0, "ほかを隠す"]); sleep(1)
        let finder = XCUIApplication(bundleIdentifier: "com.apple.finder")
        let fv = finder.windows.firstMatch.exists && finder.windows.firstMatch.isHittable
        let ok2 = menu([app0, "すべてを表示"]); sleep(1)
        line(["ほかを隠す → すべてを表示", "别的 App 隐藏后恢复", "执行=\(ok1)/\(ok2) 隐藏中 Finder 窗口可见=\(fv) 本 App 可见=\(w().isHittable)", ok1 && ok2 ? "OK" : "NG"])
        // ウィンドウ
        let f0 = frame()
        for item in [["ウィンドウ", "画面全体に表示"], ["ウィンドウ", "中央に配置"], ["ウィンドウ", "移動とサイズ変更", "左"], ["ウィンドウ", "移動とサイズ変更", "右"], ["ウィンドウ", "移動とサイズ変更", "上"], ["ウィンドウ", "移動とサイズ変更", "下"], ["ウィンドウ", "移動とサイズ変更", "左上"], ["ウィンドウ", "移動とサイズ変更", "右上"], ["ウィンドウ", "移動とサイズ変更", "左下"], ["ウィンドウ", "移動とサイズ変更", "右下"], ["ウィンドウ", "移動とサイズ変更", "前のサイズに戻す"]] {
            let b = frame()
            let en = menuEnabled(item); var ok = false
            if en == true { ok = menu(item) }; sleep(1)
            line([item.joined(separator: " > "), en == true ? "可用" : "灰/?", ok ? "已执行" : "未执行", "窗口 \(b) → \(frame())", ""])
        }
        // 2分割・4分割など（子菜单の残り）は配置が変わるだけ：一つずつ
        let m = app.menuBars.menuBarItems["ウィンドウ"]; m.click(); usleep(300_000)
        let sub = m.menus.firstMatch.children(matching: .menuItem)["移動とサイズ変更"]; sub.hover(); usleep(500_000)
        let rest = sub.menus.firstMatch.children(matching: .menuItem).allElementsBoundByIndex.map(\.title).filter { !$0.isEmpty && !["左", "右", "上", "下", "左上", "右上", "左下", "右下", "前のサイズに戻す"].contains($0) }
        closeMenu(m)
        for t in rest {
            let b = frame()
            let en = menuEnabled(["ウィンドウ", "移動とサイズ変更", t]); var ok = false
            if en == true { ok = menu(["ウィンドウ", "移動とサイズ変更", t]) }; sleep(1)
            esc()
            line(["ウィンドウ > 移動とサイズ変更 > \(t)", en == true ? "可用" : "灰/?", ok ? "已执行" : "未执行", "窗口 \(b) → \(frame())", ""])
        }
        _ = menu(["ウィンドウ", "移動とサイズ変更", "前のサイズに戻す"]); sleep(1)
        line(["（还原）前のサイズに戻す", "-", "窗口 → \(frame())（开始时 \(f0)）", ""])
        // フルスクリーン
        _ = menu(["ウィンドウ", "フルスクリーンにする"]); sleep(3)
        let fs = w().frame.width >= (NSScreen.main?.frame.width ?? 9999) - 1
        _ = shot("sysmenu-fullscreen", nil)
        key("f", [.command, .control]); sleep(3)
        line(["ウィンドウ > フルスクリーンにする", "全屏，⌃⌘F 退出", "全屏=\(fs) 退出后=\(frame())", fs ? "OK" : "NG"])
        // しまう・すべてをしまう
        _ = menu(["ウィンドウ", "しまう"]); sleep(2)
        let mini = !w().isHittable
        _ = menu(["ウィンドウ", "ウィンドウ一覧"]); esc()
        app.activate(); sleep(1)
        line(["ウィンドウ > しまう", "最小化", "执行后看不见=\(mini)", mini ? "OK" : "NG"])
        _ = menu(["ウィンドウ", "すべてをしまう"]); sleep(2)
        let allMini = app.windows.allElementsBoundByIndex.allSatisfy { !$0.isHittable }
        line(["ウィンドウ > すべてをしまう", "全部最小化", "全部看不见=\(allMini)", allMini ? "OK" : "NG"])
        app.terminate()
        // 終了系
        setState("plain")
        _ = menu([app0, "\(app0) を終了"]); sleep(2); _ = clickButton(["保存しない", "いいえ", "削除"]); sleep(2)
        line(["\(app0) を終了", "App 结束", "状态=\(app.state.rawValue)（1=未运行）", app.state == .notRunning ? "OK" : "NG"])
        setState("plain")
        _ = menu(["ファイル", "編集の全終了"]); sleep(2); _ = clickButton(["保存しない", "いいえ", "削除"]); sleep(2)
        line(["ファイル > 編集の全終了", "窗口全关，App 结束（原版：编辑窗口全部关闭）", "状态=\(app.state.rawValue) 窗口=\(app.state == .runningForeground ? app.windows.count : 0)", ""])
        setState("plain")
        _ = menu(["ファイル", "Sakura Note の全終了"]); sleep(2); _ = clickButton(["保存しない", "いいえ", "削除"]); sleep(2)
        line(["ファイル > Sakura Note の全終了", "App 结束", "状态=\(app.state.rawValue)", app.state == .notRunning ? "OK" : "NG"])
        // Option の代わり項目：終了（ほかのウインドウは保持）
        setState("plain")
        let q = app.menuBars.menuBarItems[app0]; q.click(); usleep(300_000)
        XCUIElement.perform(withKeyModifiers: .option) {
            let alt = q.menus.firstMatch.children(matching: .menuItem).matching(NSPredicate(format: "title BEGINSWITH '終了'")).firstMatch
            if alt.exists && alt.isHittable { alt.click() }
        }
        sleep(2); _ = clickButton(["保存しない", "いいえ", "削除"]); sleep(2)
        line(["終了（ほかのウインドウは保持）（⌥）", "App 结束（下次启动恢复窗口）", "状态=\(app.state.rawValue)", app.state == .notRunning ? "OK" : "?"])
        if app.state != .notRunning { esc(); app.terminate() }
    }
}

extension R6UITests {
    func openPathLaunch(_ u: URL, _ extra: [String] = []) -> XCUIElement {
        launch(["-SakuraUITestingOpenPath", u.path] + extra, newHome: true)
        let w = documentWindow(u.lastPathComponent)
        _ = w.waitForExistence(timeout: 15)
        return w
    }

    func eolLabel() -> String { app.staticTexts["statusBar.eol"].firstMatch.value as? String ?? "?" }

    /// 各编码・换行的打开
    func testSys01_EncodingsOpen() {
        area = "sys-编码换行"
        let jp = "日本語テキスト\nかな ABC 123\n"
        func enc(_ s: String, _ e: String.Encoding) -> Data { s.data(using: e)! }
        var cases: [(String, Data, String, String)] = [
            ("sjis.txt", enc(jp, .shiftJIS), "SJIS", "日本語テキスト"),
            ("euc.txt", enc(jp, .japaneseEUC), "EUC", "日本語テキスト"),
            ("jis.txt", enc(jp, .iso2022JP), "JIS", "日本語テキスト"),
            ("utf8.txt", enc(jp, .utf8), "UTF-8", "日本語テキスト"),
            ("utf8bom.txt", Data([0xEF, 0xBB, 0xBF]) + enc(jp, .utf8), "UTF-8 BOM", "日本語テキスト"),
            ("utf16le.txt", Data([0xFF, 0xFE]) + enc(jp, .utf16LittleEndian), "UTF-16 BOM", "日本語テキスト"),
            ("utf16be.txt", Data([0xFE, 0xFF]) + enc(jp, .utf16BigEndian), "UTF-16BE BOM", "日本語テキスト"),
            ("latin1.txt", enc("café naïve\n", .isoLatin1), "Latin1", "café"),
        ]
        cases += [("crlf.txt", Data("a\r\nb\r\n".utf8), "CRLF", "a"), ("lf.txt", Data("a\nb\n".utf8), "LF", "a"), ("cr.txt", Data("a\rb\r".utf8), "CR", "a")]
        for (name, data, label, probe) in cases {
            let u = write(name, data)
            let w = openPathLaunch(u)
            let ok = w.exists && text.contains(probe)
            let st = "\(encodingLabel) / \(eolLabel())"
            let labelOK = ["CRLF", "LF", "CR"].contains(label) ? eolLabel() == label : encodingLabel.replacingOccurrences(of: "付", with: "").hasPrefix(label.components(separatedBy: " ").first!)
            rec("打开 \(name)", "文字正确，状态栏 \(label)", "窗口=\(w.exists) 文字=\(String(text.prefix(14))) 状态栏=\(st)", ok && labelOK, shot: !(ok && labelOK))
        }
    }

    /// 另存为：编码 × 换行（经过保存面板，写到测试的文件夹）
    func testSys02_SaveAsMatrix() {
        area = "sys-另存为"
        let src = write("save-src.txt", "日本\nabc\n".data(using: .utf8)!)
        let combos: [(String, String, (Data) -> Bool)] = [
            ("SJIS", "CR+LF", { $0 == "日本\r\nabc\r\n".data(using: .shiftJIS)! }),
            ("EUC", "LF (UNIX)", { $0 == "日本\nabc\n".data(using: .japaneseEUC)! }),
            ("UTF-16", "CR (Mac)", { $0.starts(with: [0xFF, 0xFE]) }),
            ("UTF-8", "LF (UNIX)", { $0 == "日本\nabc\n".data(using: .utf8)! }),
            ("JIS", "CR+LF", { $0 == "日本\r\nabc\r\n".data(using: .iso2022JP)! }),
        ]
        for (i, c) in combos.enumerated() {
            launch(newHome: true)
            guard openViaPanel(src) else { rec("打开 save-src", "打开", "没打开", false); continue }
            documentWindow("save-src.txt").click()
            key("s", [.command, .shift])
            let sheet = app.sheets.firstMatch
            guard sheet.waitForExistence(timeout: 5) else { rec("另存为 \(c.0)+\(c.1)", "保存面板", "没出", false, shot: true); continue }
            let name = "saved\(i).txt"
            let nf = sheet.textFields["saveAsNameTextField"]; nf.click(); nf.typeKey("a", modifierFlags: .command); nf.typeText(name)
            let enc = sheet.popUpButtons["encoding"]; enc.click(); let ei = enc.menuItems.matching(NSPredicate(format: "title BEGINSWITH %@", c.0)).firstMatch; if ei.exists { ei.click() } else { esc() }
            let eol = sheet.popUpButtons["eol"]; eol.click(); let li = eol.menuItems[c.1]; if li.exists { li.click() } else { esc() }
            _ = shot("另存为面板-\(c.0)", sheet)
            sheet.buttons["保存"].firstMatch.click(); usleep(800_000)
            _ = clickButton(["はい", "OK", "置き換え", "置き換える", "保存"])
            usleep(600_000)
            let d = (try? Data(contentsOf: src.deletingLastPathComponent().appendingPathComponent(name))) ?? Data()
            rec("另存为 \(c.0) + \(c.1)", "字节对", "\(hex(d))", c.2(d), shot: !c.2(d))
        }
    }

    func testSys03_LargeFile() {
        area = "sys-大文件"
        var s = ""; s.reserveCapacity(200_000 * 30)
        for i in 1...200_000 { s += "line \(i) abcdefghij 日本語\n" }
        let u = write("big.txt", s.data(using: .utf8)!)
        let t0 = Date()
        let w = openPathLaunch(u)
        let open = Date().timeIntervalSince(t0)
        let st = app.staticTexts["statusBar.rowCol"].firstMatch
        let t1 = Date(); key(XCUIKeyboardKey.downArrow.rawValue, .command); _ = waitFor(timeout: 20) { (st.value as? String ?? "").contains("200001") }
        let t2 = Date().timeIntervalSince(t1)
        rec("20 万行文件打开（含测试开销）", "能打开", "窗口=\(w.exists) \(String(format: "%.1f", open)) 秒", w.exists)
        rec("⌘↓ 到末尾", "200001 行", "\(st.value ?? "") \(String(format: "%.2f", t2)) 秒", (st.value as? String ?? "").contains("200001"))
        key("g", .command); usleep(300_000)
    }

    func testSys04_ExternalChange() {
        area = "sys-外部修改"
        let u = write("ext.txt", "first\n".data(using: .utf8)!)
        let w = openPathLaunch(u)
        sleep(1)
        try? "second\n".write(to: u, atomically: false, encoding: .utf8)
        try? FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(5)], ofItemAtPath: u.path)
        let reload = app.buttons["IDC_BTN_RELOAD"]
        let shown = reload.waitForExistence(timeout: 12)
        rec("外部修改后的提示", "「ファイルが更新されました」", "出现=\(shown) \(message() ?? "")", shown, shot: true)
        if shown { reload.click(); rec("再読込", "内容变 second", text, waitFor { self.text == "second\n" }) }
        _ = w
    }

    func testSys05_AutoSaveAndBackup() {
        area = "sys-自动保存备份"
        let u = write("auto.txt", "a\n".data(using: .utf8)!)
        launch(newHome: true)
        let w = openSettings("CommonSettings")
        w.staticTexts["CommonSettingsPage_ファイル"].click(); usleep(400_000)
        let ctlIDs = controls(w).filter { $0.kind == "check" || $0.kind == "text" }.map { "\($0.id)=\($0.value)" }
        rec("ファイル 页控件", "-", ctlIDs.joined(separator: ","), nil, shot: true)
        let auto = w.checkBoxes.matching(NSPredicate(format: "identifier CONTAINS[c] 'AUTOBACKUP' OR identifier CONTAINS[c] 'AutoSave' OR identifier CONTAINS[c] 'AUTOSAVE'")).firstMatch
        if auto.exists { toggle(auto, to: true) }
        let interval = w.textFields.matching(NSPredicate(format: "identifier CONTAINS[c] 'AUTO'")).firstMatch
        if interval.exists { interval.doubleClick(); interval.typeKey("a", modifierFlags: .command); interval.typeText("1"); key(XCUIKeyboardKey.tab.rawValue) }
        w.staticTexts["CommonSettingsPage_バックアップ"].click(); usleep(400_000)
        let bak = w.checkBoxes["IDC_CHECK_BACKUP"]; if bak.exists { toggle(bak, to: true) }
        let ask = w.checkBoxes["IDC_CHECK_BACKUPDLG"]; if ask.exists { toggle(ask, to: false) }
        _ = shot("自动保存-备份设定", w)
        w.buttons["CommonSettingsOK"].click(); usleep(500_000)
        guard openViaPanel(u) else { rec("打开 auto.txt", "打开", "没打开", false); return }
        let e = documentWindow("auto.txt").textViews["editor"]; e.click(); e.typeText("auto")
        rec("自動的に保存する（1 分）", "约 1 分钟后自动保存", "开关=\(auto.exists) 间隔栏=\(interval.exists)", nil)
        let saved = waitFor(timeout: 80) { (try? String(contentsOf: u, encoding: .utf8))?.contains("auto") == true }
        rec("自动保存后文件内容", "含 auto", (try? String(contentsOf: u, encoding: .utf8)) ?? "?", saved)
        e.typeText("2"); key("s", .command); usleep(800_000); _ = clickButton(["OK", "はい"])
        let files = (try? FileManager.default.contentsOfDirectory(atPath: u.deletingLastPathComponent().path)) ?? []
        let baks = files.filter { $0.hasPrefix("auto") && $0 != "auto.txt" }
        rec("保存时做备份", "同一文件夹有 auto 的备份（.bak 等）", "\(baks)", !baks.isEmpty, shot: baks.isEmpty)
    }

    func testSys06_PrintToPDF() {
        area = "sys-打印PDF"
        launch(newHome: true)
        typeInEditor("print test 印刷テスト\nline2")
        key("p", .command)
        let sheet = app.sheets.firstMatch
        let shown = sheet.waitForExistence(timeout: 8) || app.dialogs.firstMatch.waitForExistence(timeout: 2)
        let panel = sheet.exists ? sheet : app.dialogs.firstMatch
        rec("印刷（⌘P）", "macOS 打印面板", "出现=\(shown)", shown, shot: true)
        guard shown else { return }
        _ = shot("打印面板", panel)
        let pdf = panel.popUpButtons["PDF"].exists ? panel.popUpButtons["PDF"] : panel.menuButtons["PDF"]
        if pdf.exists {
            pdf.click(); usleep(500_000)
            let save = app.menuItems.matching(NSPredicate(format: "title BEGINSWITH 'PDFとして保存' OR title BEGINSWITH 'Save as PDF'")).firstMatch
            if save.waitForExistence(timeout: 3) {
                save.click()
                let sp = app.sheets.matching(NSPredicate(format: "identifier != ''")).firstMatch
                _ = sp.waitForExistence(timeout: 5)
                let target = Self.dir.appendingPathComponent("files/print4.pdf")
                try? FileManager.default.removeItem(at: target)
                app.typeKey("g", modifierFlags: [.command, .shift]); sleep(1)
                app.typeText(target.deletingLastPathComponent().path); app.typeKey(.return, modifierFlags: []); sleep(1)
                let nf = app.textFields["saveAsNameTextField"].firstMatch
                if nf.exists { nf.click(); nf.typeKey("a", modifierFlags: .command); nf.typeText("print4") }
                app.typeKey(.return, modifierFlags: []); sleep(4)
                let d = (try? Data(contentsOf: target)) ?? Data()
                rec("PDFとして保存", "生成 PDF", "大小=\(d.count) 头=\(String(decoding: d.prefix(5), as: UTF8.self))", d.starts(with: Array("%PDF".utf8)), shot: d.isEmpty)
            } else { esc(); rec("PDF 菜单", "有「PDFとして保存」", "没找到", false, shot: true) }
        } else {
            rec("打印面板的 PDF 按钮", "存在", "没找到（按钮=\(panel.buttons.allElementsBoundByIndex.map(\.title).prefix(8))）", false, shot: true)
            esc()
        }
    }

    func testSys07_DarkMode() {
        area = "sys-深色"
        launch(newHome: true)
        typeInEditor("dark mode テスト")
        let w = openSettings("CommonSettings")
        w.staticTexts["CommonSettingsPage_ウィンドウ"].click(); usleep(400_000)
        let d = w.checkBoxes["IDC_CHECK_bDarkMode"]
        rec("共通設定 ダークモード 控件", "存在", "存在=\(d.exists) 可用=\(d.exists && d.isEnabled) 值=\(d.value ?? "")", d.exists, shot: true)
        if d.exists && d.isEnabled { toggle(d, to: true) }
        w.buttons["CommonSettingsOK"].click(); usleep(800_000)
        _ = shot("深色模式-编辑窗口")
        let img = app.windows.firstMatch.screenshot().image
        let rep = NSBitmapImageRep(data: img.tiffRepresentation!)!
        let c = rep.colorAt(x: rep.pixelsWide / 2, y: rep.pixelsHigh / 2)!
        let bright = (c.redComponent + c.greenComponent + c.blueComponent) / 3
        rec("ダークモード ON 后编辑区背景", "暗色（原版的 ダークモード）", "中心像素亮度=\(String(format: "%.2f", bright))", nil, shot: true)
        let w2 = openSettings("CommonSettings"); w2.staticTexts["CommonSettingsPage_ウィンドウ"].click(); usleep(300_000)
        if d.exists && d.isEnabled { toggle(w2.checkBoxes["IDC_CHECK_bDarkMode"], to: false) }
        w2.buttons["CommonSettingsOK"].click()
    }

    func testSys08_WrapAndBoxEdit() {
        area = "sys-折行矩形"
        launch(newHome: true)
        editor.typeText(String(repeating: "abcdefghij", count: 20) + "\nshort\nline3\nline4")
        for m in ["折り返さない", "指定桁で折り返す", "右端で折り返す"] {
            _ = menu(["設定", "折り返し方法", m]); usleep(500_000)
            rec("折り返し方法 > \(m)", "显示随之变化", "rowCol=\(rowCol)", nil, shot: true)
        }
        _ = menu(["設定", "折り返し方法", "折り返さない"])
        key(XCUIKeyboardKey.upArrow.rawValue, .command)
        goLine(2)
        _ = menu(["編集", "矩形選択", "矩形範囲選択開始"])
        key(XCUIKeyboardKey.rightArrow.rawValue); key(XCUIKeyboardKey.rightArrow.rawValue); key(XCUIKeyboardKey.downArrow.rawValue); key(XCUIKeyboardKey.downArrow.rawValue)
        editor.typeText("Z"); usleep(300_000)
        let lines = text.components(separatedBy: "\n")
        rec("矩形选择后输入 Z（矩形入力）", "2〜4 行的前 2 字换成 Z（或每行插入）", lines.suffix(3).joined(separator: "|"), nil, shot: true)
        key("z", .command)
        rec("撤销矩形输入", "恢复", text.components(separatedBy: "\n").suffix(3).joined(separator: "|"), text.hasSuffix("short\nline3\nline4"))
    }

    func testSys09_WindowsTabs() {
        area = "sys-多窗口"
        launch(newHome: true)
        key("n", .command); key("n", .command); sleep(1)
        rec("⌘N ×2", "3 个窗口", "\(app.windows.count) \(app.windows.allElementsBoundByIndex.map(\.title))", app.windows.count >= 3, shot: true)
        _ = menu(["設定", "タブバーを表示"]); usleep(500_000)
        rec("タブバーを表示", "出标签", "tab 数=\(app.tabs.count) radio=\(app.radioButtons.count)", nil, shot: true)
        for c in ["左右に並べて表示", "上下に並べて表示", "重ねて表示"] { let ok = menu(["ウィンドウ", c]); usleep(500_000); rec("ウィンドウ > \(c)", "窗口排列", "执行=\(ok) 位置=\(app.windows.allElementsBoundByIndex.prefix(3).map { "\(Int($0.frame.minX)),\(Int($0.frame.minY))" })", ok, shot: true) }
        key("f", [.command, .control]); sleep(3)
        let fs = app.windows.firstMatch.frame.width >= (NSScreen.main?.frame.width ?? 9999) - 1
        rec("⌃⌘F 全屏（多窗口时）", "全屏", "\(app.windows.firstMatch.frame.size)", fs, shot: true)
        if fs { key("f", [.command, .control]); sleep(3) }
    }

    func testSys10_OpenA() {
        area = "sys-open"
        let u = write("opena.txt", "via open -a\n".data(using: .utf8)!)
        launch(newHome: true)
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        let bundle = Bundle(url: Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent("Sakura Note.app"))?.bundlePath ?? ""
        p.arguments = bundle.isEmpty ? ["-b", testAppBundleID, u.path] : ["-a", bundle, u.path]
        var err = ""
        do { try p.run(); p.waitUntilExit() } catch { err = "\(error)" }
        let w = documentWindow("opena.txt")
        rec("open -a（App 已启动）", "打开 opena.txt", "status=\(p.terminationStatus) \(err) 打开=\(w.waitForExistence(timeout: 10))", w.exists, shot: true)
        if w.exists {
            let p2 = Process(); p2.executableURL = p.executableURL; p2.arguments = p.arguments; try? p2.run(); p2.waitUntilExit(); sleep(2)
            let n = app.windows.matching(NSPredicate(format: "title BEGINSWITH 'opena.txt'")).count
            rec("同一文件再 open", "不开第二个窗口", "窗口数=\(n)", n == 1)
        }
        _ = menu(["ファイル", "最近使ったファイル"])
        let recent = app.menuItems.matching(NSPredicate(format: "title CONTAINS 'opena.txt'")).count
        esc(); esc()
        rec("最近使ったファイル", "有 opena.txt", "数=\(recent)", recent > 0)
    }

    /// B4：Finder から拖放（窗口。Dock は手で確かめる）
    func testSys11_DragFromFinder() {
        area = "sys-拖放"
        let u = write("drag4.txt", "dragged\n".data(using: .utf8)!)
        launch(newHome: true)
        let finder = XCUIApplication(bundleIdentifier: "com.apple.finder")
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/open"); p.arguments = ["-R", u.path]
        try? p.run(); p.waitUntilExit(); sleep(2)
        let item = finder.windows.firstMatch.descendants(matching: .any).matching(NSPredicate(format: "title == 'drag4.txt' OR label == 'drag4.txt' OR value == 'drag4.txt'")).firstMatch
        let found = item.waitForExistence(timeout: 5)
        rec("Finder 里找到 drag4.txt", "找到", "\(found) Finder 窗口=\(finder.windows.count)", found)
        /// この試験で開いた Finder の窓口だけを閉じる（⌘W だけでは残ることがあった：12/25 に利用者の画面に残っていた）
        func closeFinder() {
            let mine = finder.windows.matching(NSPredicate(format: "title == %@", u.deletingLastPathComponent().lastPathComponent)), n = mine.count
            for _ in 0..<n { let b = mine.firstMatch.buttons[XCUIIdentifierCloseWindow].firstMatch; if b.exists { finder.activate(); usleep(500_000); b.click(); usleep(700_000) } }
            rec("测试打开的 Finder 窗口", "都关掉", "开着 \(n) 个 → 剩下 \(mine.count) 个", mine.count == 0, shot: false)
        }
        guard found else { closeFinder(); return }
        // 画面の下の端の近くからドラッグすると、隠れている Dock が出て利用者のアイコンを動かしてしまう（第 8 次で起きた）→ 測らない
        let low = (NSScreen.main?.frame.height ?? 1050) - 130
        guard item.frame.maxY < low else {
            rec("Finder → 编辑窗口拖放", "打开 drag4.txt", "文件的图标离屏幕下边太近（\(Int(item.frame.maxY))），怕碰到 Dock，没有测", nil)
            closeFinder(); return
        }
        app.activate(); let target = editor.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        finder.activate(); sleep(1)
        item.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).click(forDuration: 0.5, thenDragTo: target)
        sleep(2)
        let w = documentWindow("drag4.txt")
        rec("Finder → 编辑窗口拖放", "打开 drag4.txt（原版：打开文件）", "打开=\(w.waitForExistence(timeout: 5)) 前面=\(app.windows.firstMatch.title) 文本=\(String(text.prefix(20)))", w.exists || text.contains("dragged"), shot: true)
        // Dock：自动では確かめない（第 8 次から）。Dock の「Sakura Note」は利用者が自分で使っている App のアイコンで、落とすとその App でファイルが開く。
        // Dock の上でのドラッグは、利用者のアイコンの並びを変えたり外したりするおそれもある
        rec("Finder → Dock 图标拖放", "打开 dock4.txt", "不自动测（Dock 上的图标是用户自己的 App，不碰）。请用手试一次", nil)
        closeFinder()
    }

    /// B4：折り返し方法 菜单的打勾——截打开的菜单的图
    func testSys12_WrapMenuChecks() {
        area = "sys-菜单打勾"
        launch(newHome: true)
        for m in ["折り返さない", "指定桁で折り返す", "右端で折り返す"] {
            _ = menu(["設定", "折り返し方法", m]); usleep(400_000)
            let s = app.menuBars.menuBarItems["設定"]; s.click()
            let sub = s.menuItems["折り返し方法"]; sub.hover(); usleep(600_000)
            let img = XCUIScreen.main.screenshot()
            let f = sub.menus.firstMatch.frame
            let n = "折り返し方法-选\(m).png"
            if let cg = img.image.cgImage(forProposedRect: nil, context: nil, hints: nil) {
                let scale = CGFloat(cg.width) / (NSScreen.main?.frame.width ?? 1)
                if let c = cg.cropping(to: CGRect(x: f.minX * scale, y: f.minY * scale, width: f.width * scale, height: f.height * scale)) {
                    try? NSBitmapImageRep(cgImage: c).representation(using: .png, properties: [:])?.write(to: Self.shotDir.appendingPathComponent(n))
                }
            }
            esc(); esc(); esc()
            rec("折り返し方法 选「\(m)」后菜单的勾", "勾在「\(m)」（看截图）", "截图（只截菜单部分）", nil, shot: false)
        }
    }

    /// B4：键分配实际修改（共通設定 キー割り当て）：F12 → すべて選択，生效・重启后仍有效・改回
    func testSys13_KeyAssign() {
        area = "sys-键分配"
        home = "r4key-\(UUID().uuidString.prefix(6))"
        launch()
        func assign(_ funcName: String?, kind: String) {
            let w = openSettings("CommonSettings")
            w.staticTexts["CommonSettingsPage_キー割り当て"].click(); usleep(500_000)
            let combo = w.popUpButtons["IDC_COMBO_FUNCKIND"]; combo.click(); app.menuItems[kind].click()
            w.tables["IDC_LIST_KEY_table"].staticTexts["F12"].click()
            if let f = funcName { w.tables["IDC_LIST_FUNC_table"].staticTexts[f].click(); w.buttons["IDC_BUTTON_ASSIGN"].click() }
            else { w.buttons["IDC_BUTTON_RELEASE"].click() }
            let kf = w.descendants(matching: .any)["IDC_EDIT_KEYSFUNC"].firstMatch
            rec("F12 → \(funcName ?? "解除")", "键的功能栏显示", "\(kf.value ?? "")", funcName == nil ? true : (kf.value as? String) == funcName, shot: true)
            w.buttons["CommonSettingsOK"].click(); usleep(500_000)
        }
        assign("すべて選択", kind: "選択系")
        editor.click(); editor.typeText("abc"); editor.typeKey(.F12, modifierFlags: []); editor.typeText("x")
        rec("F12 生效", "全选后被 x 替换", text, text == "x")
        quit(); launch()
        editor.typeText("abc"); editor.typeKey(.F12, modifierFlags: []); editor.typeText("x")
        rec("重启后 F12 仍是すべて選択", "x", text, text == "x")
        assign(nil, kind: "選択系")
        key("a", .command); key(XCUIKeyboardKey.delete.rawValue)
        editor.typeText("abc"); editor.typeKey(.F12, modifierFlags: []); editor.typeText("x")
        rec("解除后 F12", "不再全选（abcx 等）", text, text != "x")
    }
}

extension R6UITests {
    /// 開いているポップアップメニュー（メニューバーの閉じたメニューは大きさ 0）
    func popup() -> XCUIElement {
        let all = app.menus.allElementsBoundByIndex
        return all.first { $0.frame.width > 20 && $0.frame.height > 20 && !$0.frame.isInfinite } ?? app.menus.matching(NSPredicate(format: "identifier == '__none__'")).firstMatch
    }

    /// 复原 sweep4.cpp 的内容和选区（第 5 行开头选 5 个字）
    func resetSel() {
        if app.state != .runningForeground || !documentWindow("sweep4.cpp").exists { setState("sel"); return }
        let w = documentWindow("sweep4.cpp"); w.click()
        for _ in 0..<3 where app.dialogs.count > 0 || app.sheets.count > 0 { esc() }
        setClipboard(Self.fixture); key("a", .command); key("v", .command); key(XCUIKeyboardKey.upArrow.rawValue, .command); for _ in 0..<4 { key(XCUIKeyboardKey.downArrow.rawValue) }
        for _ in 0..<5 { key(XCUIKeyboardKey.rightArrow.rawValue, .shift) }
        setClipboard("CLIP-BEFORE")
    }

    /// 执行后的结果（文本・光标・剪贴板・新窗口・对话框），对话框关掉
    func effect(_ label: String, _ t0: String, _ rc0: String, _ wins0: [String]) -> (String, String) {
        usleep(800_000)
        if app.state != .runningForeground { return ("最后一个窗口关闭，App 结束", "") }
        let wins1 = app.windows.allElementsBoundByIndex.map(\.title)
        var dlgInfo = "", shotName = ""
        if let d = [app.sheets.firstMatch, app.dialogs.firstMatch].first(where: { $0.exists }) {
            let btn = d.buttons.allElementsBoundByIndex.map { $0.title.isEmpty ? $0.identifier : $0.title }.filter { !$0.isEmpty }
            dlgInfo = "对话框：\(d.staticTexts.allElementsBoundByIndex.prefix(3).compactMap { $0.value as? String }.joined(separator: "/")) 按钮=\(btn.prefix(10))"
            shotName = shot(label, d)
            esc(); usleep(400_000)
            if d.exists { dlgInfo += "（Esc 没关掉，用按钮关的）" }	// 第 7 次：ボタンが 1 つのメッセージは Return で閉じる（システムの通知に隠れるとクリックできない）
            if d.exists && d.buttons.count == 1 { key(XCUIKeyboardKey.return.rawValue); usleep(400_000) }
            if d.exists { for b in ["キャンセル", "Cancel", "IDCANCEL", "閉じる", "OK", "いいえ"] where d.buttons[b].exists { d.buttons[b].firstMatch.click(); break } }
        }
        let newWins = wins1.filter { !wins0.contains($0) }
        if !newWins.isEmpty && shotName.isEmpty { shotName = shot(label) }
        let t1 = app.state == .runningForeground ? text : "<App 不在>"
        let e = "\(t0 == t1 ? "文本不变" : "文本变化：\(String(t1.prefix(50)))")；光标 \(rc0)→\(rowCol)；剪贴板=\(String(clipboard().prefix(30)))；新窗口=\(newWins)；\(dlgInfo)"
        for w in newWins where !w.isEmpty && !w.hasPrefix("sweep4.cpp") {
            let win = app.windows[w]; if win.exists { win.click(); key("w", .command); usleep(400_000); _ = clickButton(["削除", "保存しない", "いいえ"]) }
        }
        return (e, shotName)
    }

    /// 编辑区右键菜单：无选择・有选择各列出项目，每项执行一次
    func testUI1_EditorContextMenu() {
        area = "ctx-編集区"
        setState("plain")
        editor.rightClick(); usleep(500_000)
        let items0 = popup().menuItems.allElementsBoundByIndex.filter { !$0.title.isEmpty }.map { "\($0.title)=\($0.isEnabled ? 1 : 0)" }
        _ = shot("ctx-editor-nosel", popup()); esc()
        line(["清单", "无选择", items0.joined(separator: " | ")])
        resetSel()
        editor.rightClick(); usleep(500_000)
        let titles = popup().menuItems.allElementsBoundByIndex.map(\.title).filter { !$0.isEmpty }
        let items1 = popup().menuItems.allElementsBoundByIndex.filter { !$0.title.isEmpty }.map { "\($0.title)=\($0.isEnabled ? 1 : 0)" }
        _ = shot("ctx-editor-sel", popup()); esc()
        line(["清单", "有选择", items1.joined(separator: " | ")])
        for (i, t) in titles.enumerated() where t != "サービス" && !t.hasPrefix("Services") && !t.contains("ブラウズ") {
            resetSel()
            let t0 = text, rc0 = rowCol, wins0 = app.windows.allElementsBoundByIndex.map(\.title)
            editor.rightClick(); usleep(400_000)
            let it = popup().menuItems[t]
            let en = it.exists && it.isEnabled
            if en { it.click() } else { esc() }
            let (e, s) = effect("ctx-editor-\(i)-\(t)", t0, rc0, wins0)
            line([String(i), t, en ? "可用" : "灰", en ? "已执行" : "未执行", e, s])
        }
        app.terminate()
    }

    /// 标签栏・标尺的右键菜单
    func testUI2_TabAndRulerContextMenu() {
        area = "ctx-tab-ruler"
        setState("plain")
        let settings = app.menuBars.menuBarItems["設定"]; settings.click()
        settings.menuItems.matching(NSPredicate(format: "title CONTAINS 'タブ' AND (title CONTAINS '表示' OR title CONTAINS '隠す')")).firstMatch.click()
        let tabBar = app.descendants(matching: .any)["tabBar"]
        _ = tabBar.waitForExistence(timeout: 5)
        tabBar.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5)).withOffset(CGVector(dx: 40, dy: 0)).rightClick(); usleep(500_000)
        let tabItems = popup().menuItems.allElementsBoundByIndex.filter { !$0.title.isEmpty }.map { "\($0.title)=\($0.isEnabled ? 1 : 0)" }
        _ = shot("ctx-tab", popup()); esc()
        line(["清单", "タブ", tabItems.joined(separator: " | ")])
        let tabTitles = tabItems.map { String($0.dropLast(2)) }
        for (i, t) in tabTitles.enumerated() where !["閉じる(C)", "閉じて(無題)(R)", "閉じて開く(L)...", "グループを閉じる(G)", "このタブ以外を閉じる(O)", "左をすべて閉じる(H)", "右をすべて閉じる(M)"].contains(t) {
            let t0 = text, rc0 = rowCol, wins0 = app.windows.allElementsBoundByIndex.map(\.title)
            if !tabBar.exists { break }
            tabBar.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5)).withOffset(CGVector(dx: 40, dy: 0)).rightClick(); usleep(400_000)
            let it = popup().menuItems[t]; let en = it.exists && it.isEnabled
            if en { it.click() } else { esc() }
            let (e, s) = effect("ctx-tab-\(i)", t0, rc0, wins0)
            line([String(i), "タブ > \(t)", en ? "可用" : "灰", en ? "已执行" : "未执行", e, s])
        }
        // 闭じる系：一つずつ（2 つ目の窓口を作ってから）
        for t in ["このタブ以外を閉じる(O)", "右をすべて閉じる(M)", "左をすべて閉じる(H)", "閉じて(無題)(R)", "閉じる(C)"] {
            key("n", .command); usleep(600_000)
            let n0 = app.windows.count
            if !tabBar.exists { break }
            tabBar.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5)).withOffset(CGVector(dx: 40, dy: 0)).rightClick(); usleep(400_000)
            let it = popup().menuItems[t]; let en = it.exists && it.isEnabled
            if en { it.click() } else { esc() }
            usleep(800_000); _ = clickButton(["保存しない", "いいえ", "削除"])
            line(["close", "タブ > \(t)", en ? "可用" : "灰", en ? "已执行" : "未执行", "窗口数 \(n0)→\(app.windows.count) \(app.windows.allElementsBoundByIndex.map(\.title))", ""])
            if app.windows.count == 0 { setState("plain"); settings.click(); settings.menuItems.matching(NSPredicate(format: "title CONTAINS 'タブ' AND (title CONTAINS '表示' OR title CONTAINS '隠す')")).firstMatch.click() }
        }
        // ルーラー
        setState("plain")
        let ruler = app.descendants(matching: .any)["ruler"].firstMatch
        let r = ruler.exists ? ruler : documentWindow("sweep4.cpp")
        (ruler.exists ? ruler.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5)) : editor.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0)).withOffset(CGVector(dx: 0, dy: -8))).rightClick(); usleep(500_000)
        let rItems = popup().menuItems.allElementsBoundByIndex.filter { !$0.title.isEmpty }.map { "\($0.title)=\($0.isEnabled ? 1 : 0)" }
        _ = shot("ctx-ruler", popup().exists ? popup() : r); esc()
        line(["清单", "ルーラー（ruler 元素=\(ruler.exists)）", rItems.joined(separator: " | ")])
        app.terminate()
    }

    /// 状态栏：各栏单击・双击・右键（原版：双击 行桁→ジャンプ、文字コード→コード表示、文字コードセット→文字コードセット指定、REC→記録、挿入→切替；右键 改行→改行コードメニュー）
    func testUI3_StatusBar() {
        area = "statusbar"
        setState("plain")
        for id in ["rowCol", "eol", "charCode", "encoding", "rec", "insMode", "zoom", "message"] {
            let f = app.staticTexts["statusBar.\(id)"].firstMatch
            let fb = f.exists ? f : app.descendants(matching: .any)["statusBar.\(id)"].firstMatch
            guard fb.exists else { line([id, "-", "不存在"]); continue }
            for act in ["click", "double", "right"] {
                let t0 = text, rc0 = rowCol, wins0 = app.windows.allElementsBoundByIndex.map(\.title)
                let v0 = fb.value as? String ?? ""
                switch act { case "click": fb.click(); case "double": fb.doubleClick(); default: fb.rightClick() }
                usleep(600_000)
                var menuItems = ""
                if popup().exists && popup().isHittable {
                    menuItems = popup().menuItems.allElementsBoundByIndex.map { "\($0.title)=\($0.isEnabled ? 1 : 0)" }.joined(separator: "|")
                    _ = shot("statusbar-\(id)-\(act)-menu", popup()); esc()
                }
                let v1 = fb.value as? String ?? ""
                let (e, s) = effect("statusbar-\(id)-\(act)", t0, rc0, wins0)
                line([id, act, "值 \(v0)→\(v1)", menuItems.isEmpty ? "" : "菜单：\(menuItems)", e, s])
                if id == "insMode" && v0 != v1 && act != "right" { fb.click() }	// 戻す
                if id == "rec" && v1 != v0 { _ = menu(["ツール", "キーマクロの記録終了"]) }
            }
        }
        app.terminate()
    }

    /// 工具栏：每个按钮（有选择的状态）按一次
    func testUI4_Toolbar() {
        area = "toolbar"
        setState("sel")
        let buttons = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'toolbar.'")).allElementsBoundByIndex
        let ids = buttons.map(\.identifier)
        line(["清单", "\(ids.count) 个", ids.joined(separator: " ")])
        for id in ids {
            resetSel()
            let b = app.descendants(matching: .any)[id].firstMatch
            guard b.exists else { line([id, "-", "不存在"]); continue }
            let tip = b.label.isEmpty ? b.title : b.label
            let t0 = text, rc0 = rowCol, wins0 = app.windows.allElementsBoundByIndex.map(\.title)
            let en = b.isEnabled
            if tip.contains("ブラウズ") { line([id, tip, en ? "可用" : "灰", "未执行", "会在用户的浏览器里打开（规定不打开浏览器）", ""]); continue }
            if en { b.click() }
            var menuItems = ""
            usleep(500_000)
            if popup().exists && popup().isHittable {
                menuItems = popup().menuItems.allElementsBoundByIndex.prefix(15).map(\.title).joined(separator: "|")
                _ = shot("toolbar-\(id)-menu", popup()); esc()
            }
            let (e, s) = effect("toolbar-\(id)", t0, rc0, wins0)
            line([id, tip, en ? "可用" : "灰", en ? "已执行" : "未执行", menuItems.isEmpty ? e : "下拉菜单：\(menuItems)；\(e)", s])
            if app.state != .runningForeground { setState("sel") }
        }
        app.terminate()
    }
}

extension R6UITests {
    /// 补测：元に戻す/やり直し・ファイル 23〜27（非印刷预览）・コマンド一覧
    func testFollow1() {
        area = "follow"
        setState("sel")
        resetSel()
        let edit = app.menuBars.menuBarItems["編集"]; edit.click(); usleep(300_000)
        let titles = edit.menus.firstMatch.children(matching: .menuItem).allElementsBoundByIndex.prefix(4).map { "\($0.title)=\($0.isEnabled ? 1 : 0)" }
        closeMenu(edit)
        line(["undo-titles", titles.joined(separator: " | ")])
        let t0 = text
        editor.typeText("Z")
        let t1 = text
        let u = menu(["編集", "元に戻す"]); usleep(400_000)
        let t2 = text
        let r = menu(["編集", "やり直し"]); usleep(400_000)
        let t3 = text
        line(["元に戻す", u ? "已执行" : "未执行", t2 == t0 ? "OK：恢复" : "NG：\(t2.prefix(40))"])
        line(["やり直し", r ? "已执行" : "未执行", t3 == t1 ? "OK：重做" : "NG：\(t3.prefix(40))"])
        for p in [["ファイル", "ファイルのプロパティ"], ["ファイル", "グループを閉じる"]] {
            resetSel()
            let wins0 = app.windows.allElementsBoundByIndex.map(\.title), rc0 = rowCol, tx = text
            let en = menuEnabled(p); var ok = false
            if en == true { ok = menu(p) }
            let (e, s) = effect("follow-\(p.last!)", tx, rc0, wins0)
            line([p.joined(separator: " > "), en == true ? "可用" : "灰/?", ok ? "已执行" : "未执行", e, s])
        }
        // 最近使ったファイル・フォルダー（サブメニュー）
        for sub in ["最近使ったファイル", "最近使ったフォルダー"] {
            let f = app.menuBars.menuBarItems["ファイル"]; f.click(); usleep(300_000)
            let it = f.menus.firstMatch.children(matching: .menuItem)[sub]
            var items: [String] = []
            if it.exists { it.hover(); usleep(500_000); items = it.menus.firstMatch.children(matching: .menuItem).allElementsBoundByIndex.map { "\($0.title)=\($0.isEnabled ? 1 : 0)" } }
            closeMenu(f)
            line([sub, "子菜单：\(items.joined(separator: " | "))"])
        }
        // コマンド一覧（原版：全機能のポップアップメニュー）
        resetSel()
        _ = menu(["ヘルプ", "コマンド一覧"]); usleep(800_000)
        let pm = popup()
        let n = pm.exists ? pm.children(matching: .menuItem).count : -1
        _ = shot("follow-コマンド一覧", pm.exists ? pm : nil)
        line(["コマンド一覧", "弹出菜单项目数=\(n)", pm.exists ? pm.children(matching: .menuItem).allElementsBoundByIndex.prefix(10).map(\.title).joined(separator: "|") : ""])
        esc(); esc()
        // 絵文字と記号：選択中に開くと選択文字が消えた（sweep 97）。開いた直後と Esc 後の文本を記録
        resetSel()
        let e0 = text
        _ = menu(["編集", "絵文字と記号"]); sleep(2)
        let e1 = text
        _ = shot("follow-絵文字と記号-open", nil)
        esc(); usleep(800_000)
        let e2 = text
        line(["絵文字と記号", "开之前=\(e0 == Self.fixture ? "原文" : String(e0.prefix(40)))", "开之后=\(e1 == e0 ? "不变" : String(e1.prefix(60)))", "Esc后=\(e2 == e0 ? "不变" : String(e2.prefix(60)))", "rowCol=\(rowCol)"])
        app.terminate()
    }

    /// 起動直後の無題（未変更）の窓口で 開く：原版は同じ窓口に読む（CLoadAgent::OnCheckLoad → IsAcceptLoad）
    func testFollow2_OpenReusesUntitled() {
        area = "follow"
        let u = write("reuse4.txt", "reuse\n".data(using: .utf8)!)
        launch(newHome: true)
        let before = app.windows.allElementsBoundByIndex.map(\.title)
        _ = openViaPanel(u); sleep(1)
        let after = app.windows.allElementsBoundByIndex.map(\.title)
        let n = after.filter { $0.hasPrefix("(無題)") }.count
        line(["開く（起動直後の無題）", "前=\(before)", "后=\(after)", n == 0 ? "OK：同じ窓口に読んだ" : "NG：無題の窓口が残った"])
        _ = shot("follow-open-reuse", nil)
        // ⌘N で作った無題でも
        key("n", .command); usleep(600_000)
        let u2 = write("reuse5.txt", "reuse5\n".data(using: .utf8)!)
        let b2 = app.windows.allElementsBoundByIndex.map(\.title)
        _ = openViaPanel(u2); sleep(1)
        let a2 = app.windows.allElementsBoundByIndex.map(\.title)
        line(["開く（⌘N の無題）", "前=\(b2)", "后=\(a2)", a2.filter { $0.hasPrefix("(無題)") }.isEmpty ? "OK：同じ窓口に読んだ" : "NG：無題の窓口が残った"])
        app.terminate()
    }

    /// 設定：ツールバー・ステータスバーの表示切替（sweep で「を隠す」がシステム項目扱いで跳过された分）、折り返し桁数（題名が変わる）
    func testFollow3_SettingsToggles() {
        area = "follow"
        setState("plain")
        func titles() -> [String] {
            let m = app.menuBars.menuBarItems["設定"]; m.click(); usleep(300_000)
            let t = m.menus.firstMatch.children(matching: .menuItem).allElementsBoundByIndex.map(\.title).filter { !$0.isEmpty }
            closeMenu(m); return t
        }
        let t0 = titles()
        let tb0 = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'toolbar.'")).count
        let sb0 = app.staticTexts["statusBar.rowCol"].exists
        let tbTitle = t0.first { $0.contains("ツールバー") } ?? "?"
        _ = menu(["設定", tbTitle]); usleep(500_000)
        let tb1 = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'toolbar.'")).count
        let t1 = titles()
        _ = shot("follow-toolbar-hidden", nil)
        line(["ツールバー", "执行「\(tbTitle)」", "按钮数 \(tb0)→\(tb1)", "菜单名→\(t1.first { $0.contains("ツールバー") } ?? "?")", tb1 == 0 && tb0 > 0 ? "OK" : "NG"])
        _ = menu(["設定", t1.first { $0.contains("ツールバー") }!]); usleep(500_000)
        let tb2 = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'toolbar.'")).count
        line(["ツールバー", "再执行", "按钮数→\(tb2)", tb2 == tb0 ? "OK：恢复" : "NG"])
        let sbTitle = t0.first { $0.contains("ステータスバー") } ?? "?"
        _ = menu(["設定", sbTitle]); usleep(500_000)
        let sb1 = app.staticTexts["statusBar.rowCol"].exists
        let t2 = titles()
        _ = shot("follow-statusbar-hidden", nil)
        line(["ステータスバー", "执行「\(sbTitle)」", "显示 \(sb0)→\(sb1)", "菜单名→\(t2.first { $0.contains("ステータスバー") } ?? "?")", sb0 && !sb1 ? "OK" : "NG"])
        _ = menu(["設定", t2.first { $0.contains("ステータスバー") }!]); usleep(500_000)
        line(["ステータスバー", "再执行", "显示→\(app.staticTexts["statusBar.rowCol"].exists)", app.staticTexts["statusBar.rowCol"].exists ? "OK：恢复" : "NG"])
        // 折り返し桁数（F_WRAPWINDOWWIDTH）：題名は「折り返し桁数: N 桁（右端）」など
        editor.typeText(String(repeating: "x", count: 150))
        for _ in 0..<2 {
            let wt = titles().first { $0.hasPrefix("折り返し桁数") } ?? "?"
            let rc0 = rowCol
            _ = menu(["設定", wt]); usleep(600_000)
            _ = shot("follow-wrapwidth-\(wt)", nil)
            line(["折り返し桁数", "执行「\(wt)」", "光标 \(rc0)→\(rowCol)", "新菜单名=\(titles().first { $0.hasPrefix("折り返し桁数") } ?? "?")"])
        }
        app.terminate()
    }

    /// macOS の窓口のタブ（サクラのタブバーを出していないとき）：結合・次/前のタブ・新しい窓口へ・タブバーを表示・すべてのタブを表示
    func testFollow4_NativeTabs() {
        area = "follow"
        setState("plain")
        key("n", .command); usleep(600_000); key("n", .command); usleep(600_000)
        let w0 = app.windows.count
        for item in ["すべてのウインドウを結合", "次のタブを表示", "前のタブを表示", "タブバーを表示", "タブを新しいウインドウに移動", "すべてのタブを表示"] {
            let en = menuEnabled(["ウィンドウ", item])
            var ok = false
            if en == true { ok = menu(["ウィンドウ", item]) }
            usleep(900_000)
            let n = shot("follow-nativetab-\(item)", nil)
            line(["ウィンドウ > \(item)", en == true ? "可用" : (en == nil ? "?" : "灰"), ok ? "已执行" : "未执行", "窗口数 \(w0)→\(app.windows.count) 前面=\(app.windows.firstMatch.title) tabGroups=\(app.tabGroups.count)", n])
            if item == "すべてのタブを表示" { esc() }
        }
        app.terminate()
    }
}

extension R6UITests {
    /// ウィンドウ菜单最后几项・取り消す（編集菜单的撤销）
    func testFollow5_WindowRestAndUndo() {
        area = "follow5"
        setState("plain")
        for item in ["再描画", "アウトプット", "ウィンドウ一覧表示..."] {
            resetSel()
            let wins0 = app.windows.allElementsBoundByIndex.map(\.title), rc0 = rowCol, t0 = text
            let en = menuEnabled(["ウィンドウ", item]); var ok = false
            if en == true { ok = menu(["ウィンドウ", item]) }
            let (e, s) = effect("follow5-\(item)", t0, rc0, wins0)
            line(["ウィンドウ > \(item)", en == true ? "可用" : "灰/?", ok ? "已执行" : "未执行", e, s])
            if item == "ウィンドウ一覧表示..." { esc() }
        }
        // ウィンドウ一覧 > 文書（いまの窓口へ切り替え）
        let w = app.menuBars.menuBarItems["ウィンドウ"]; w.click(); usleep(300_000)
        let list = w.menus.firstMatch.children(matching: .menuItem)["ウィンドウ一覧"]
        list.hover(); usleep(500_000)
        let docs = list.menus.firstMatch.children(matching: .menuItem).allElementsBoundByIndex
        let names = docs.map(\.title)
        if let d = docs.first(where: { $0.title.contains("sweep4.cpp") }) { d.click() } else { closeMenu(w) }
        usleep(500_000)
        line(["ウィンドウ > ウィンドウ一覧 > 文書", "项目=\(names)", "前面=\(app.windows.firstMatch.title)"])
        // すべて最小化（最後：最小化したら戻す）
        let en = menuEnabled(["ウィンドウ", "すべて最小化"])
        if en == true { _ = menu(["ウィンドウ", "すべて最小化"]); sleep(2) }
        let minimized = app.windows.allElementsBoundByIndex.filter { $0.exists && !$0.isHittable }.count
        line(["ウィンドウ > すべて最小化", en == true ? "可用" : "灰/?", "执行后看不见的窗口数=\(minimized)/\(app.windows.count)"])
        app.activate(); sleep(1)
        // 編集 > 取り消す / やり直す（題名が変わる）
        app.terminate()
        setState("plain")
        let t0 = text
        editor.typeText("Z")
        let t1 = text
        let edit = app.menuBars.menuBarItems["編集"]; edit.click(); usleep(300_000)
        let first = edit.menus.firstMatch.children(matching: .menuItem).allElementsBoundByIndex.prefix(2).map(\.title)
        closeMenu(edit)
        _ = menu(["編集", first[0]]); usleep(500_000)
        let t2 = text
        edit.click(); usleep(300_000)
        let second = edit.menus.firstMatch.children(matching: .menuItem).allElementsBoundByIndex.prefix(2).map(\.title)
        closeMenu(edit)
        _ = menu(["編集", second[1]]); usleep(500_000)
        let t3 = text
        line(["編集 > \(first[0])", t2 == t0 ? "OK：撤销" : "NG", "菜单名（撤销后）=\(second)"])
        line(["編集 > \(second[1])", t3 == t1 ? "OK：重做" : "NG"])
        app.terminate()
    }
}

extension R6UITests {
    /// 検索・置換的几个勾选框：点了值不变？逐个慢慢确认
    func testChk_FindCheckboxes() {
        area = "chk"
        setState("sel")
        for (menuPath, ids) in [(["検索", "検索..."], ["findWord", "findSearchAll", "findCase"]), (["検索", "置換..."], ["replaceWord", "replaceRegex", "replaceCase"])] {
            for id in ids {
                _ = menu(menuPath); sleep(1)
                let found = app.windows.allElementsBoundByIndex.first { $0.checkBoxes[id].exists }
                guard let d = found else {
                    let ids = app.windows.allElementsBoundByIndex.map { "\($0.title):" + $0.checkBoxes.allElementsBoundByIndex.map(\.identifier).joined(separator: ",") }
                    line([menuPath.joined(separator: " > "), id, "找不到这个勾选框；窗口=\(ids)", "?", shot("chk-\(id)-notfound", nil)])
                    esc(); usleep(300_000); continue
                }
                let e = d.checkBoxes[id]
                let v0 = "\(e.value ?? "")", en = e.isEnabled, hit = e.isHittable, fr = e.frame
                e.click(); sleep(1)
                let v1 = "\(e.value ?? "")"
                let s1 = shot("chk-\(id)-after1", d)
                // 标签文字那边再点一次
                e.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.5)).click(); sleep(1)
                let v2 = "\(e.value ?? "")"
                line([id, "enabled=\(en) hittable=\(hit) frame=\(fr)", "初始=\(v0) 点中心后=\(v1) 点左端(方框)后=\(v2)", s1])
                esc(); usleep(500_000)
                if d.exists { d.buttons.matching(NSPredicate(format: "identifier ENDSWITH 'Cancel'")).firstMatch.click() }
            }
        }
        app.terminate()
    }
}

extension R6UITests {
    /// macOS 系统项目的后半（タイル表示之后）
    func testSys0b_SystemMenuRest() {
        area = "sysmenu"
        let app0 = "Sakura Note"
        setState("plain")
        let w = { self.documentWindow("sweep4.cpp") }
        line(["ウィンドウ > フルスクリーンのタイル表示 > 画面右側", menuEnabled(["ウィンドウ", "フルスクリーンのタイル表示", "画面右側"]) == true ? "可用" : "灰", "和画面左側相同的系统功能（左側已实际执行：全屏并排，截图 sysmenu-tile-left.png）", "OK"])
        line(["ウィンドウ > ウインドウをセットから削除", menuEnabled(["ウィンドウ", "ウインドウをセットから削除"]) == true ? "可用" : "灰", "只对台前调度的窗口组有效；没有组时是灰色", "OK"])
        _ = menu(["ウィンドウ", "しまう"]); sleep(2)
        let mini = !w().isHittable
        app.activate(); sleep(1)
        if !w().isHittable { _ = menu(["ウィンドウ", "ウィンドウ一覧"]); key("1", [.command]) }
        line(["ウィンドウ > しまう", "最小化到 Dock", "执行后看不见=\(mini)", mini ? "OK" : "NG"])
        key("n", .command); usleep(800_000)
        _ = menu(["ウィンドウ", "すべてをしまう"]); sleep(2)
        let vis = app.windows.allElementsBoundByIndex.filter { $0.isHittable }.count
        line(["ウィンドウ > すべてをしまう", "全部最小化", "执行后还看得见的窗口=\(vis)", vis == 0 ? "OK" : "NG"])
        app.terminate()
        func quitCheck(_ label: String, _ act: () -> Void) {
            setState("plain"); editor.typeText("Q")
            act(); sleep(2)
            let sheet = app.sheets.firstMatch.exists || app.dialogs.firstMatch.exists
            _ = shot("sysmenu-quit-\(label)", nil)
            _ = clickButton(["保存しない", "いいえ", "削除", "変更を破棄", "いいえ(N)"]); sleep(3)
            line([label, "已修改的文档：先问是否保存，选「保存しない」后结束", "问了=\(sheet) App 状态=\(app.state.rawValue)（1=已结束）", app.state == .notRunning ? "OK" : "NG"])
            if app.state != .notRunning { app.terminate() }
        }
        quitCheck("\(app0) を終了") { _ = self.menu([app0, "\(app0) を終了"]) }
        quitCheck("ファイル > 編集の全終了") { _ = self.menu(["ファイル", "編集の全終了"]) }
        quitCheck("ファイル > Sakura Note の全終了") { _ = self.menu(["ファイル", "Sakura Note の全終了"]) }
        quitCheck("終了（ほかのウインドウは保持）（⌥）") {
            let q = self.app.menuBars.menuBarItems[app0]; q.click(); usleep(400_000)
            XCUIElement.perform(withKeyModifiers: .option) {
                let alt = q.menus.firstMatch.children(matching: .menuItem).matching(NSPredicate(format: "title BEGINSWITH '終了'")).firstMatch
                if alt.exists && alt.isHittable { alt.click() } else { self.closeMenu(q) }
            }
        }
    }
}
extension R6UITests {
    var containerTmp: String { Self.realHome + "/Library/Containers/\(testAppBundleID)/Data/tmp" }
    func iniDir(_ h: String) -> String { containerTmp + "/sakura-uitest-\(h)/Library/Application Support/sakura" }

    func recentFiles() -> [String] {
        let f = app.menuBars.menuBarItems["ファイル"]; f.click()
        let sub = f.menus.firstMatch.children(matching: .menuItem)["最近使ったファイル"]
        guard sub.waitForExistence(timeout: 2) else { closeMenu(f); return ["<no submenu>"] }
        sub.hover(); usleep(500_000)
        let items = sub.menus.firstMatch.children(matching: .menuItem).allElementsBoundByIndex.map { "\($0.title)\($0.isEnabled ? "" : "(灰)")" }.filter { $0 != "(灰)" }
        closeMenu(f)
        return items
    }

    func openGeneral() -> (XCUIElement, XCUIElement) {
        editor.click(); key(",", .command)
        let w = app.windows["CommonSettings"]; _ = w.waitForExistence(timeout: 5)
        w.staticTexts["CommonSettingsPage_全般"].click(); usleep(400_000)
        return (w, w.checkBoxes["IDC_CHECK_FREECARET"])
    }

    func alertTexts() -> [String] {
        let d = app.dialogs.firstMatch.exists ? app.dialogs.firstMatch : (app.sheets.firstMatch.exists ? app.sheets.firstMatch : app.windows.firstMatch)
        return d.staticTexts.allElementsBoundByIndex.compactMap { $0.value as? String }.filter { !$0.isEmpty }
    }

    /// PR 157 「すべて初期設定に戻す…」：测试用的设置文件夹里改各类设置 → 取消 → 存档确认取消 → 执行 → 重启后默认 → 再重启仍默认
    func testP06_ResetDeep() {
        area = "reset"
        let H = "r5reset-\(UUID().uuidString.prefix(6))"
        home = H
        line(["home", H, iniDir(H)])
        // 1. 改：タブバー表示・ルーラーとテキストの隙間 20・txt のルーラー非表示（起動時に設定）＋ フリーカーソル（画面で）＋ 最近使ったファイル
        launch(["-SakuraUITestingSettings", "Common/bDispTabWnd=1;Common/nRulerBottomSpace=20;Types(.txt)/C[RUL]#0=0", "-SakuraUITestingOpenFile", "r5reset.txt"])
        sleep(1)
        var (w, fc) = openGeneral()
        rec("1 默认フリーカーソル", "0", "\(fc.value ?? "")", (fc.value as? Int) == 0)
        fc.click(); w.buttons["CommonSettingsOK"].click(); usleep(500_000)
        quit()
        // 2. 重启后改过的设置还在
        launch()
        (w, fc) = openGeneral()
        let fc1 = fc.value as? Int
        w.buttons["CommonSettingsCancel"].click(); usleep(300_000)
        let tab1 = app.descendants(matching: .any)["tabBar"].firstMatch.exists
        let mru1 = recentFiles()
        rec("2 改过的设置重启后仍在", "フリーカーソル=1、タブバー显示、最近使ったファイルに r5reset.txt", "フリーカーソル=\(fc1 ?? -1) タブバー=\(tab1) 最近=\(mru1.prefix(5))", fc1 == 1 && tab1 && mru1.contains { $0.contains("r5reset.txt") }, shot: true)
        // 3. 多窗口：再开一个无题并修改；设定窗口里改一项不按 OK
        key("n", .command); usleep(800_000); editor.typeText("modified")
        let docs0 = app.windows.count
        (w, fc) = openGeneral()
        let other = w.checkBoxes.allElementsBoundByIndex.first { $0.isEnabled && $0.isHittable && $0.identifier != "IDC_CHECK_FREECARET" && !$0.identifier.isEmpty }
        let otherID = other?.identifier ?? "", otherV0 = other?.value as? Int ?? -1
        other?.click(); usleep(200_000)
        let reset = w.buttons["CommonSettingsResetAll"]
        rec("3 按钮", "在 ? 的右边，离 キャンセル・OK 远；名字「すべて初期設定に戻す…」", "名字=\(reset.title)|\(reset.label) frame=\(reset.frame) help=\(w.buttons["CommonSettingsHelp"].frame) cancel=\(w.buttons["CommonSettingsCancel"].frame)",
            reset.exists && reset.frame.minX > w.buttons["CommonSettingsHelp"].frame.maxX && reset.frame.maxX < w.buttons["CommonSettingsCancel"].frame.minX - 50, shot: true)
        _ = shot("reset-01-window-ja", w)
        reset.click()
        let confirm = app.buttons["初期設定に戻して再起動"].firstMatch
        _ = confirm.waitForExistence(timeout: 5)
        let texts = alertTexts()
        let btns = (app.dialogs.firstMatch.exists ? app.dialogs.firstMatch : app.sheets.firstMatch).buttons.allElementsBoundByIndex.map { $0.title }
        line(["confirm-ja-texts", texts.joined(separator: " ¶ "), btns.joined(separator: "|")])
        _ = shot("reset-02-confirm-ja", app.dialogs.firstMatch.exists ? app.dialogs.firstMatch : nil)
        rec("3 确认文字", "标题・说明（要恢复的种类、备份位置、会重启和关闭文件）・按钮 2 个", texts.joined(separator: " ¶ ") + " 按钮=\(btns)",
            texts.contains("すべての設定を初期設定に戻しますか?") && texts.contains { $0.contains("before-reset") } && btns.contains("キャンセル") && btns.contains("初期設定に戻して再起動"))
        // 3a. キャンセル（按钮）
        app.buttons["キャンセル"].firstMatch.click(); sleep(1)
        let afterCancel = "确认关=\(!confirm.exists) 设定窗口在=\(w.exists) 未保存改动还在=\((w.checkBoxes[otherID].value as? Int ?? -1) != otherV0) 窗口数=\(app.windows.count)(之前 \(docs0 + 1)) App=\(app.state.rawValue)"
        rec("3a キャンセル 什么也不变", "确认关闭；设定窗口・未保存的改动・两个文档都留着", afterCancel, !confirm.exists && w.exists && (w.checkBoxes[otherID].value as? Int ?? -1) != otherV0 && app.state == .runningForeground)
        // 3b. Esc
        reset.click(); _ = confirm.waitForExistence(timeout: 5)
        esc(); sleep(1)
        rec("3b Esc 取消", "确认关闭，设定窗口留着", "确认关=\(!confirm.exists) 设定窗口=\(w.exists)", !confirm.exists && w.exists)
        // 3c. Return 不执行
        reset.click(); _ = confirm.waitForExistence(timeout: 5)
        key(XCUIKeyboardKey.return.rawValue); sleep(1)
        rec("3c Return 不执行", "确认还在", "确认在=\(confirm.exists) App=\(app.state.rawValue)", confirm.exists && app.state == .runningForeground)
        // 4. 执行 → 修改过的文档问保存 → 在那里キャンセル：什么也不做
        confirm.click(); sleep(2)
        let saveMsg = message() ?? "<无>"
        _ = shot("reset-03-save-prompt", app.sheets.firstMatch.exists ? app.sheets.firstMatch : nil)
        let cancelled = clickButton(["キャンセル"])
        sleep(1)
        let running = app.state == .runningForeground
        var fcAfter = -1
        if running { (w, fc) = openGeneral(); fcAfter = fc.value as? Int ?? -1; w.buttons["CommonSettingsCancel"].click(); usleep(300_000) }
        rec("4 存档确认时取消", "问是否保存；取消后 App 继续运行，设置不恢复（フリーカーソル=1），设定窗口里没按 OK 的改动丢弃", "问=\(saveMsg) 取消=\(cancelled) 运行=\(running) フリーカーソル=\(fcAfter) 窗口数=\(app.windows.count)", running && fcAfter == 1)
        // 5. 执行 → 保存しない → 结束
        (w, fc) = openGeneral()
        w.buttons["CommonSettingsResetAll"].click(); _ = confirm.waitForExistence(timeout: 5)
        let backupLine = alertTexts().joined(separator: "\n").split(separator: "\n").first { $0.contains("before-reset") }.map(String.init) ?? ""
        line(["backup", backupLine])
        confirm.click(); sleep(2)
        _ = clickButton(["保存しない", "削除"])
        let ended = app.wait(for: .notRunning, timeout: 15)
        rec("5 执行后结束（测试模式下的重新启动）", "窗口全关后结束", "结束=\(ended)", ended)
        // 6. 重启：默认
        func checkDefaults(_ label: String) {
            launch()
            let tab = app.descendants(matching: .any)["tabBar"].firstMatch.exists
            let mru = recentFiles()
            (w, fc) = openGeneral()
            let v = fc.value as? Int
            let ov = w.checkBoxes[otherID].value as? Int
            _ = shot("reset-\(label)-general", w)
            w.buttons["CommonSettingsCancel"].click(); usleep(300_000)
            rec("\(label) 全部默认", "フリーカーソル=0、\(otherID)=\(otherV0)、タブバー不显示、最近使ったファイル空", "フリーカーソル=\(v ?? -1) \(otherID)=\(ov ?? -1) タブバー=\(tab) 最近=\(mru.prefix(5))", v == 0 && ov == otherV0 && !tab && !mru.contains { $0.contains("r5reset") }, shot: true)
        }
        checkDefaults("6 重启后")
        // 7. txt 的ルーラー・ルーラーの隙間：打开 txt 看
        key("n", .command); usleep(500_000)
        quit()
        checkDefaults("7 再次重启后")
        quit()
        // 8. 备份的内容：用 App 打开备份（App 自己的 tmp 里）
        if let r = backupLine.range(of: "/") {
            let path = String(backupLine[r.lowerBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
            launch(["-SakuraUITestingOpenPath", path])
            sleep(2)
            let t = text
            rec("8 备份的内容", "含 bIsFreeCursorMode=1, bDispTabWnd=1, nRulerBottomSpace=20, MRU r5reset.txt", "长度=\(t.count) free=\(t.contains("bIsFreeCursorMode=1")) tab=\(t.contains("bDispTabWnd=1")) gap=\(t.contains("nRulerBottomSpace=20")) mru=\(t.contains("r5reset.txt"))",
                t.contains("bIsFreeCursorMode=1") && t.contains("bDispTabWnd=1") && t.contains("nRulerBottomSpace=20") && t.contains("r5reset.txt"))
            // 新的 sakura.ini
            app.terminate()
            launch(["-SakuraUITestingOpenPath", iniDir(H).replacingOccurrences(of: Self.realHome, with: Self.realHome) + "/sakura.ini"])
            sleep(2)
            let n = text
            rec("8b 重启后写出的 sakura.ini", "默认值：bIsFreeCursorMode=0, bDispTabWnd=0, nRulerBottomSpace=0, 没有 r5reset.txt", "长度=\(n.count) free0=\(n.contains("bIsFreeCursorMode=0")) tab0=\(n.contains("bDispTabWnd=0")) gap0=\(n.contains("nRulerBottomSpace=0")) mru=\(n.contains("r5reset.txt"))",
                n.contains("bIsFreeCursorMode=0") && n.contains("bDispTabWnd=0") && !n.contains("r5reset.txt"))
            app.terminate()
        } else {
            rec("8 备份的内容", "确认文字里有备份路径", "没找到：\(backupLine)", false)
        }
    }

    /// PR 157：英文・中文的按钮和确认（全文、截图）
    func testP07_ResetLanguages() {
        area = "reset"
        for (lang, title, confirmTitle, cancel) in [("ja", "すべて初期設定に戻す…", "初期設定に戻して再起動", "キャンセル"), ("en", "Restore All Defaults…", "Restore Defaults and Restart", "Cancel"), ("zh-Hans", "全部恢复默认…", "恢复默认并重新启动", "取消")] {
            app?.terminate()
            app = XCUIApplication()
            app.launchArguments = ["-SakuraUITesting", "YES", "-ApplePersistenceIgnoreState", "YES", "-AppleLanguages", "(\(lang))", "-SakuraUITestingHome", "r5lang-\(lang)-\(UUID().uuidString.prefix(4))"]
            app.launch(); _ = editor.waitForExistence(timeout: 10); editor.click()
            key(",", .command)
            let w = app.windows["CommonSettings"]; _ = w.waitForExistence(timeout: 5)
            let r = w.buttons["CommonSettingsResetAll"]
            let h = w.buttons["CommonSettingsHelp"], c = w.buttons["CommonSettingsCancel"], ok = w.buttons["CommonSettingsOK"]
            _ = shot("reset-lang-\(lang)-window", w)
            rec("语言 \(lang) 按钮", title, "\(r.title)|\(r.label) r=\(r.frame) help=\(h.frame) cancel=\(c.frame) ok=\(ok.frame)", [r.title, r.label].contains(title) && r.frame.minX > h.frame.maxX && r.frame.maxX < c.frame.minX)
            r.click()
            let cf = app.buttons[confirmTitle].firstMatch
            _ = cf.waitForExistence(timeout: 5)
            let texts = alertTexts()
            let d = app.dialogs.firstMatch.exists ? app.dialogs.firstMatch : app.sheets.firstMatch
            _ = shot("reset-lang-\(lang)-confirm", d.exists ? d : nil)
            line(["confirm-\(lang)", texts.joined(separator: " ¶ "), d.buttons.allElementsBoundByIndex.map(\.title).joined(separator: "|")])
            rec("语言 \(lang) 确认", "确认按钮「\(confirmTitle)」・「\(cancel)」，说明全文", texts.joined(separator: " ¶ "), cf.exists && app.buttons[cancel].firstMatch.exists)
            esc(); sleep(1)
            rec("语言 \(lang) Esc", "取消", "确认还在=\(cf.exists)", !cf.exists)
            // ヘルプ：共通設定の ? → ヘルプの中に初期化の説明
            if h.exists { h.click(); sleep(2); _ = shot("reset-lang-\(lang)-help", nil) }
            app.terminate()
        }
    }

    /// PR 154 #7：长行输入后回到行首，行号又能看到
    func testP01_LongLineLineNumbers() {
        area = "pr154"
        launch(newHome: true)
        editor.typeText(String(repeating: "abcdefghij", count: 40))
        _ = shot("pr154-7-longline-end")
        key(XCUIKeyboardKey.leftArrow.rawValue, .command); sleep(1)
        let s = shot("pr154-7-longline-home")
        rec("PR154-7 长行后回行首", "行号区能看到（截图看）", "截图 \(s) 光标 \(rowCol)", nil, shot: true)
        key(XCUIKeyboardKey.home.rawValue); sleep(1)
        _ = shot("pr154-7-longline-homekey")
        app.terminate()
    }
}

extension R6UITests {
    /// 菜单清单里发现：開くで無題の窓口に読んだあと 最近使ったファイル が灰。确认
    func testP02_RecentAfterOpenIntoUntitled() {
        area = "recent"
        let a = write("recentA.txt", "AAA\n".data(using: .utf8)!)
        let b = write("recentB.txt", "BBB\n".data(using: .utf8)!)
        launch(newHome: true)
        let h = home
        let ok1 = openViaPanel(a)
        let wins1 = app.windows.allElementsBoundByIndex.map(\.title)
        let r1 = recentFiles()
        _ = menu(["ファイル", "最近使ったファイル"]); usleep(300_000); _ = shot("recent-1-after-open-into-untitled", nil); esc(); esc()
        rec("A 無題（未変更）の窓口に 開く → 最近使ったファイル", "原版 CMruListener::OnAfterLoad：読み込み後に MRU に登録（recentA.txt が出る）", "开=\(ok1) 窗口=\(wins1) 最近=\(r1)", r1.contains { $0.contains("recentA.txt") }, shot: true)
        // B：修改过的无题窗口から開く（新しい窓口）
        key("n", .command); usleep(600_000); editor.typeText("x")
        let ok2 = openViaPanel(b)
        let r2 = recentFiles()
        rec("B 変更した無題から 開く（新しい窓口）→ 最近使ったファイル", "recentB.txt が出る", "开=\(ok2) 最近=\(r2)", r2.contains { $0.contains("recentB.txt") }, shot: true)
        let fo = { () -> [String] in
            let f = self.app.menuBars.menuBarItems["ファイル"]; f.click()
            let sub = f.menus.firstMatch.children(matching: .menuItem)["最近使ったフォルダー"]; sub.hover(); usleep(500_000)
            let items = sub.menus.firstMatch.children(matching: .menuItem).allElementsBoundByIndex.map(\.title)
            self.closeMenu(f); return items
        }()
        rec("C 最近使ったフォルダー", "files/ が出る", "\(fo)", fo.contains { $0.contains("files") })
        quit()
        home = h
        launch()
        let r3 = recentFiles()
        rec("D 重启后 最近使ったファイル", "recentA・recentB 都在", "\(r3)", r3.contains { $0.contains("recentA.txt") } && r3.contains { $0.contains("recentB.txt") }, shot: true)
        // 点 recentA（沙盒书签）
        let f = app.menuBars.menuBarItems["ファイル"]; f.click()
        let sub = f.menus.firstMatch.children(matching: .menuItem)["最近使ったファイル"]; sub.hover(); usleep(500_000)
        let item = sub.menus.firstMatch.children(matching: .menuItem).matching(NSPredicate(format: "title CONTAINS 'recentA.txt'")).firstMatch
        if item.exists { item.click() } else { closeMenu(f) }
        sleep(2)
        let opened = documentWindow("recentA.txt").exists
        rec("E 重启后从 最近使ったファイル 打开 recentA", "能打开（沙盒书签），内容 AAA", "打开=\(opened) 文本=\(text.prefix(10)) 消息=\(message() ?? "")", opened && text.hasPrefix("AAA"), shot: true)
        app.terminate()
    }

    /// 菜单清单里发现：矩形範囲選択開始 后 →→→↓ 时 変換 等是灰。确认矩形选择
    func testP03_BoxSelection() {
        area = "box"
        setState("plain")
        _ = menu(["編集", "矩形選択", "矩形範囲選択開始"]); usleep(300_000)
        for _ in 0..<3 { key(XCUIKeyboardKey.rightArrow.rawValue) }
        key(XCUIKeyboardKey.downArrow.rawValue); usleep(300_000)
        let s1 = shot("box-1-menu-start-arrows")
        let en1 = menuEnabled(["変換", "大文字"])
        rec("A 矩形範囲選択開始 → →→→↓", "原版 F_BEGIN_BOXSELECT：之后的光标移动扩展矩形选择；変換 > 大文字 可用", "大文字可用=\(en1.map { "\($0)" } ?? "?") 光标 \(rowCol) 截图 \(s1)", en1 == true, shot: true)
        // ⌥⇧→ 等（Mac の矩形選択キー）
        goLine(5); key(XCUIKeyboardKey.home.rawValue)
        for _ in 0..<3 { key(XCUIKeyboardKey.rightArrow.rawValue, [.option, .shift]) }
        key(XCUIKeyboardKey.downArrow.rawValue, [.option, .shift]); usleep(300_000)
        let en2 = menuEnabled(["変換", "大文字"])
        rec("B ⌥⇧ 方向键 矩形选择", "変換 > 大文字 可用", "大文字可用=\(en2.map { "\($0)" } ?? "?") 光标 \(rowCol)", en2 == true, shot: true)
        // 原版：矩形範囲選択開始 后 Shift+方向键
        goLine(5); key(XCUIKeyboardKey.home.rawValue)
        _ = menu(["編集", "矩形選択", "矩形範囲選択開始"]); usleep(300_000)
        for _ in 0..<3 { key(XCUIKeyboardKey.rightArrow.rawValue, .shift) }
        key(XCUIKeyboardKey.downArrow.rawValue, .shift); usleep(300_000)
        let en3 = menuEnabled(["変換", "大文字"])
        rec("C 矩形範囲選択開始 → ⇧方向键", "変換 > 大文字 可用", "大文字可用=\(en3.map { "\($0)" } ?? "?") 光标 \(rowCol)", en3 == true, shot: true)
        app.terminate()
    }
}

extension R6UITests {
    /// 重启后 最近使ったファイル 为空的条件
    func testP04_RecentAfterRestartVariants() {
        area = "recent2"
        for (label, modifiedUntitled, intoUntitled) in [("V1 無題に開く・未変更で終了", false, true), ("V2 無題に開く・変更した無題ありで終了（保存しない）", true, true), ("V3 変更した無題から開く（新しい窓口）・未変更で終了", false, false)] {
            let f = write("r2-\(label.prefix(2)).txt", "R2\n".data(using: .utf8)!)
            launch(newHome: true)
            let h = home
            if !intoUntitled { editor.typeText("x") }
            _ = openViaPanel(f)
            if !intoUntitled {
                // 変更した無題を閉じる（保存しない）→ 未変更で終了
                let u = app.windows.matching(NSPredicate(format: "title BEGINSWITH '(無題)'")).firstMatch
                if u.exists { u.click(); key("w", .command); usleep(800_000); _ = clickButton(["削除", "保存しない", "いいえ"]); usleep(500_000) }
            }
            if modifiedUntitled { key("n", .command); usleep(500_000); editor.typeText("y") }
            let before = recentFiles()
            quit()
            home = h
            launch()
            let after = recentFiles()
            rec("\(label)", "重启后 最近使ったファイル 有 \(f.lastPathComponent)", "终了前=\(before) 重启后=\(after)", after.contains { $0.contains(f.lastPathComponent) }, shot: true)
            app.terminate()
        }
    }
}

extension R6UITests {
    /// 矩形範囲選択開始 → 方向键：条件对照（无题直接输入／開く读进无题窗口／開く到新窗口）
    func testP05_BoxSelectVariants() {
        area = "box2"
        func probe(_ label: String) {
            _ = menu(["編集", "矩形選択", "矩形範囲選択開始"]); usleep(500_000)
            for _ in 0..<3 { key(XCUIKeyboardKey.rightArrow.rawValue) }
            key(XCUIKeyboardKey.downArrow.rawValue); usleep(400_000)
            let en = menuEnabled(["変換", "大文字"])
            let s = shot("box2-\(label)")
            rec(label, "矩形選択が広がる（変換 > 大文字 可用）", "大文字可用=\(en.map { "\($0)" } ?? "?") 光标 \(rowCol) 截图 \(s)", en == true, shot: true)
        }
        // V1：無題に直接入力
        launch(newHome: true)
        editor.typeText("abcdef\nghijkl\nmnopqr\n"); top()
        probe("V1 無題に入力した文書")
        // V1b：同じ文書で Shift+F6 相当は無いので、範囲選択開始（F_BEGIN_SEL）→ 方向键
        top()
        _ = menu(["編集", "選択", "範囲選択開始"]); usleep(400_000)
        for _ in 0..<3 { key(XCUIKeyboardKey.rightArrow.rawValue) }
        let en = menuEnabled(["変換", "大文字"])
        rec("V1b 範囲選択開始 → →→→", "選択が広がる（大文字 可用）", "大文字可用=\(en.map { "\($0)" } ?? "?") 光标 \(rowCol)", en == true, shot: true)
        app.terminate()
        // V2：開くで無題の窓口に読む
        let f = write("box2.txt", "abcdef\nghijkl\nmnopqr\n".data(using: .utf8)!)
        launch(newHome: true)
        _ = openViaPanel(f); top()
        probe("V2 開くで無題の窓口に読んだ文書")
        app.terminate()
        // V3：変更した無題から開く（新しい窓口）
        launch(newHome: true)
        editor.typeText("x")
        _ = openViaPanel(f); documentWindow("box2.txt").click(); top()
        probe("V3 開くで新しい窓口に読んだ文書")
        app.terminate()
    }

    /// ⌘Q で変更した無題があるとき：确认的按钮（削除）→ 重启后历史还在
    func testP06_QuitWithModifiedUntitled() {
        area = "recent3"
        let f = write("r3.txt", "R3\n".data(using: .utf8)!)
        launch(newHome: true)
        let h = home
        _ = openViaPanel(f)
        key("n", .command); usleep(500_000); editor.typeText("y")
        key("q", .command); sleep(2)
        let d = [app.sheets.firstMatch, app.dialogs.firstMatch].first { $0.exists }
        let btns = d?.buttons.allElementsBoundByIndex.map { $0.title.isEmpty ? $0.identifier : $0.title }.filter { !$0.isEmpty } ?? []
        let msg = message() ?? ""
        _ = shot("recent3-quit-prompt", d)
        rec("A ⌘Q 时的保存确认", "原版：変更を保存しますか（はい／いいえ／キャンセル）。Mac 版用 macOS 的对话框（保存／削除／キャンセル）", "消息=\(msg) 按钮=\(btns)", d != nil, shot: false)
        _ = clickButton(["削除", "保存しない", "いいえ"])
        let ended = app.wait(for: .notRunning, timeout: 10)
        rec("B 削除 后结束", "App 结束", "结束=\(ended)", ended)
        if !ended { app.terminate() }
        home = h
        launch()
        let r = recentFiles()
        rec("C 重启后 最近使ったファイル", "有 r3.txt", "\(r)", r.contains { $0.contains("r3.txt") }, shot: true)
        app.terminate()
    }
}

extension R6UITests {
    /// 屏幕截图，只留 App 窗口的范围（不拍桌面）
    func screenShotCropped(_ name: String, _ rect: CGRect) -> String {
        let img = XCUIScreen.main.screenshot().image
        guard let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return "" }
        let scale = CGFloat(cg.width) / (NSScreen.main?.frame.width ?? img.size.width)
        let r = CGRect(x: rect.minX * scale, y: rect.minY * scale, width: rect.width * scale, height: rect.height * scale).integral
        guard let c = cg.cropping(to: r) else { return "" }
        let rep = NSBitmapImageRep(cgImage: c)
        // 超出测试 App 的窗口的部分可能拍到桌面和别的 App：名字加 -SCREEN，mask-all.sh 不复制到 masked/
        let inApp = app.state == .runningForeground && (app.windows.allElementsBoundByIndex + app.dialogs.allElementsBoundByIndex).contains { $0.frame.insetBy(dx: -1, dy: -1).contains(rect) }
        let n = name + (inApp ? "" : "-SCREEN") + ".png"
        try? rep.representation(using: .png, properties: [:])?.write(to: Self.shotDir.appendingPathComponent(n))
        return n
    }

    /// 開くで無題の窓口に読んだ直後の「最近使ったファイル」（真的菜单截图）
    func testP07_RecentMenuRightAfterOpen() {
        area = "recent4"
        let f = write("recent4.txt", "R4\n".data(using: .utf8)!)
        for (label, intoUntitled) in [("A 無題の窓口に読む", true), ("B 新しい窓口に読む", false)] {
            launch(newHome: true)
            if !intoUntitled { editor.typeText("x") }
            _ = openViaPanel(f)
            documentWindow("recent4.txt").click()
            let wf = documentWindow("recent4.txt").frame
            var states: [String] = []
            for k in 1...2 {
                let fm = app.menuBars.menuBarItems["ファイル"]; fm.click(); usleep(500_000)
                let p = fm.menus.firstMatch.children(matching: .menuItem)["最近使ったファイル"]
                let en = p.exists ? p.isEnabled : false
                p.hover(); usleep(700_000)
                let s = screenShotCropped("recent4-\(label.prefix(1))-\(k)", wf)
                states.append("第\(k)次：可用=\(en) 截图 \(s)")
                closeMenu(fm); esc(); usleep(300_000)
            }
            rec(label, "読み込み後 最近使ったファイル が可用で、今のファイルが出る（原版 OnAfterLoad で MRU 登録、メニューの項目は全部可用）", states.joined(separator: "；"), !states.contains { $0.contains("可用=false") }, shot: false)
            if !intoUntitled { let u = app.windows.matching(NSPredicate(format: "title BEGINSWITH '(無題)'")).firstMatch; if u.exists { u.click(); key("w", .command); usleep(600_000); _ = clickButton(["削除"]) } }
            app.terminate()
        }
    }
}

extension R6UITests {
    /// Grep ダイアログの Esc（原版 IDCANCEL で閉じる）。開いた直後・チェックを触った後・文字コードを選んだ後
    func testP09_GrepEsc() {
        area = "grepesc"
        for dn in ["Grep...", "Grep置換..."] {
        for (l0, prep) in [("A 開いた直後", 0), ("B チェックをクリック後", 1), ("C 文字コードのポップアップ後", 2), ("D 条件欄に入力後", 3)] {
            let label = dn + " " + l0
            setState("sel")
            _ = menu(["検索", dn]); sleep(1)
            let t = app.comboBoxes["IDC_COMBO_TEXT"].firstMatch
            guard t.waitForExistence(timeout: 3) else { rec(label, "开く", "找不到 Grep 对话框", false, shot: false); continue }
            switch prep {
            case 1: app.checkBoxes["IDC_CHK_WORD"].firstMatch.click(); usleep(300_000); app.checkBoxes["IDC_CHK_WORD"].firstMatch.click()
            case 2: let p = app.popUpButtons["IDC_COMBO_CHARSET"].firstMatch; p.click(); usleep(500_000); p.menuItems["UTF-8"].firstMatch.click()
            case 3: t.click(); t.typeKey("a", modifierFlags: .command); t.typeText("Apple")
            default: break
            }
            usleep(500_000)
            let s0 = shot("grepesc-\(dn.prefix(5))-\(prep)-before", nil)
            app.typeKey(XCUIKeyboardKey.escape.rawValue, modifierFlags: []); sleep(1)
            let still = app.comboBoxes["IDC_COMBO_TEXT"].firstMatch.exists
            var second = ""
            if still { app.typeKey(XCUIKeyboardKey.escape.rawValue, modifierFlags: []); sleep(1); second = " 再按 Esc 后还在=\(app.comboBoxes["IDC_COMBO_TEXT"].firstMatch.exists)" }
            rec(label + " → Esc", "原版：Esc（IDCANCEL）でダイアログが閉じる", "还在=\(still)\(second) 截图 \(s0)", !still, shot: false)
            app.terminate()
        }
        }
    }
}

extension R6UITests {
    /// 第 5 次：Sys0b が「すべてをしまう」（⌥ で出る項目）で止まったので、結束系だけ続けて測る
    func testSys0c_QuitItems() {
        area = "sysmenu"
        let app0 = "Sakura Note"
        setState("plain")
        key("n", .command); usleep(800_000)
        let wm = app.menuBars.menuBarItems["ウィンドウ"]; wm.click(); usleep(400_000)
        var did = false
        XCUIElement.perform(withKeyModifiers: .option) {
            let it = wm.menus.firstMatch.menuItems["すべてをしまう"]
            if it.exists && it.isHittable { it.click(); did = true } else { self.closeMenu(wm) }
        }
        sleep(2)
        let vis = app.windows.allElementsBoundByIndex.filter { $0.isHittable }.count
        line(["ウィンドウ > すべてをしまう（⌥）", "全部最小化", "执行=\(did) 执行后还看得见的窗口=\(vis)", did && vis == 0 ? "OK" : "NG?"])
        app.terminate()
        func quitCheck(_ label: String, _ act: () -> Void) {
            setState("plain"); editor.typeText("Q")
            act(); sleep(2)
            let sheet = app.sheets.firstMatch.exists || app.dialogs.firstMatch.exists
            _ = shot("sysmenu-quit-\(label)", nil)
            _ = clickButton(["保存しない", "いいえ", "削除", "変更を破棄", "いいえ(N)"]); sleep(3)
            line([label, "已修改的文档：先问是否保存，选「保存しない」后结束", "问了=\(sheet) App 状态=\(app.state.rawValue)（1=已结束）", app.state == .notRunning ? "OK" : "NG"])
            if app.state != .notRunning { app.terminate() }
        }
        quitCheck("\(app0) を終了") { _ = self.menu([app0, "\(app0) を終了"]) }
        quitCheck("ファイル > 編集の全終了") { _ = self.menu(["ファイル", "編集の全終了"]) }
        quitCheck("ファイル > Sakura Note の全終了") { _ = self.menu(["ファイル", "Sakura Note の全終了"]) }
        quitCheck("終了（ほかのウインドウは保持）（⌥）") {
            let q = self.app.menuBars.menuBarItems[app0]; q.click(); usleep(400_000)
            XCUIElement.perform(withKeyModifiers: .option) {
                let alt = q.menus.firstMatch.children(matching: .menuItem).matching(NSPredicate(format: "title BEGINSWITH '終了'")).firstMatch
                if alt.exists && alt.isHittable { alt.click() } else { self.closeMenu(q) }
            }
        }
    }
}
extension R6UITests {
    /// 第 5 次：V1b は前の矩形ロックが残ったまま（トグルで解除）だったので、新しい起動で確かめ直す
    func testP10_BeginSelClean() {
        area = "box2"
        launch(newHome: true)
        editor.typeText("abcdef\nghijkl\nmnopqr\n"); top()
        _ = menu(["編集", "選択", "範囲選択開始"]); usleep(400_000)
        for _ in 0..<3 { key(XCUIKeyboardKey.rightArrow.rawValue) }
        key(XCUIKeyboardKey.downArrow.rawValue); usleep(400_000)
        let en = menuEnabled(["変換", "大文字"])
        let s = shot("box2-V1c-clean")
        rec("V1c 新起動 → 範囲選択開始 → →→→↓", "原版 Command_BEGIN_SELECT：之后的光标移动扩展选择（大文字 可用）", "大文字可用=\(en.map { "\($0)" } ?? "?") 光标 \(rowCol) 截图 \(s)", en == true, shot: true)
        app.terminate()
    }
}
extension R6UITests {
    /// 第 5 次：testFeat1 の -Y/-X は launch() が編集区をクリックして位置が変わる。クリックせずに測り直す
    func testP11_CmdLineYXNoClick() {
        area = "feat"
        let lines = (1...30).map { "line\($0) alphabet" }.joined(separator: "\n") + "\n"
        let f = write("featyx.txt", Data(lines.utf8))
        home = "r6-\(UUID().uuidString.prefix(6))"
        app?.terminate()
        app = XCUIApplication()
        app.launchArguments = ["-SakuraUITesting", "YES", "-ApplePersistenceIgnoreState", "YES", "-AppleLanguages", "(ja)",
                               "-SakuraUITestingHome", home, "-Y=12", "-X=3", f.path]
        app.launch()
        _ = documentWindow("featyx.txt").waitForExistence(timeout: 10); sleep(1)
        let rc = rowCol
        rec("命令行 -Y=12 -X=3 文件（启动后不点击）", "原版 CNormalProcess：光标 12 行 3 桁", "\(rc)", rc.hasPrefix("12 行") && rc.hasSuffix("3 桁"), shot: true)
        app.terminate()
    }
}
extension R6UITests {
    /// 第 5 次：Feat4 の「最近使ったフォルダー」はファイル側の項目を拾った。フォルダーのサブメニューの中だけを見て測り直す
    func testP12_FolderMRUAfterRestart() {
        area = "feat"
        let f = write("feat12.txt", Data("mru12\n".utf8))
        _ = openPathLaunch(f)
        quit(); launch()
        let fm = app.menuBars.menuBarItems["ファイル"]; fm.click(); usleep(400_000)
        let sub = fm.menus.firstMatch.children(matching: .menuItem)["最近使ったフォルダー"]
        let en = sub.exists && sub.isEnabled
        var titles: [String] = []
        if en {
            sub.hover(); usleep(600_000)
            let items = sub.menus.firstMatch.children(matching: .menuItem).allElementsBoundByIndex
            titles = items.map { $0.title }.filter { !$0.isEmpty }
            let s = shot("feat-P12-folder-submenu", nil)
            _ = s
            if let first = items.first(where: { $0.title.hasPrefix("0 ") }) { first.click() } else { esc(); esc() }
        } else { esc() }
        let panel = app.sheets.firstMatch.waitForExistence(timeout: 4) || app.dialogs.firstMatch.exists || app.windows["開く"].exists
        rec("重启后 最近使ったフォルダー（只看该子菜单）", "可用、有 files/ 文件夹；点后出「開く」面板", "可用=\(en) 项目=\(titles.prefix(4).map { $0.replacingOccurrences(of: Self.realHome, with: "~") }) 面板=\(panel)", en && panel, shot: true)
        esc(); usleep(300_000)
        app.terminate()
    }
}
extension R6UITests {
    /// 第 5 次：折り返し桁数を右端に切り替えたあと、横スクロールが残って行番号と 1 桁目が隠れるか（各段階で截图）
    func testP13_WrapRightEdgeScroll() {
        area = "wrapscroll"
        launch(newHome: true)
        editor.typeText("line1\nline2\n" + String(repeating: "x", count: 150))
        usleep(500_000)
        let s1 = shot("wrapscroll-1-long-line", nil)
        let wt = (try? app.menuBars.menuBarItems["設定"].snapshot())?.children.first?.children.map(\.title).first { $0.hasPrefix("折り返し桁数") }
        let fm = app.menuBars.menuBarItems["設定"]; fm.click(); usleep(300_000)
        let item = fm.menus.firstMatch.menuItems.matching(NSPredicate(format: "title BEGINSWITH '折り返し桁数'")).firstMatch
        let title1 = item.exists ? item.title : "?"
        if item.exists { item.click() } else { esc() }
        usleep(800_000)
        let s2 = shot("wrapscroll-2-after-\(title1)", nil)
        let fm2 = app.menuBars.menuBarItems["設定"]; fm2.click(); usleep(300_000)
        let item2 = fm2.menus.firstMatch.menuItems.matching(NSPredicate(format: "title BEGINSWITH '折り返し桁数'")).firstMatch
        let title2 = item2.exists ? item2.title : "?"
        closeMenu(fm2)
        key(XCUIKeyboardKey.leftArrow.rawValue, .command); usleep(500_000)
        let s3 = shot("wrapscroll-3-cmd-left", nil)
        _ = rec("折り返し桁数 切り替え（\(title1)）后的横向滚动", "原版：右端で折り返すと横スクロールが不要になり、行番号と 1 桁目が見える",
            "切替前菜单=\(title1) 切替后菜单=\(title2) 光标=\(rowCol) 截图 \(s1) / \(s2) / \(s3)（看截图判断）", nil, shot: false)
        _ = wt
        app.terminate()
    }
}

extension R6UITests {
    /// 履歴の管理：有履歴时各标签的行数、お気に入り勾选、選択項目の削除、すべて削除
    func testChk_Favorite2() {
        continueAfterFailure = true
        area = "chk"
        setState("sel")
        _ = menu(["検索", "検索..."]); sleep(1); app.typeKey(XCUIKeyboardKey.return.rawValue, modifierFlags: []); sleep(1); esc()
        _ = menu(["検索", "置換..."]); sleep(1); esc(); sleep(1)
        _ = menu(["設定", "履歴の管理..."]); sleep(2)
        line(["favorite2", "打开", shot("chk-favorite2-0", nil)])
        for t in ["ファイル", "フォルダー", "検索", "置換", "GREPファイル", "GREPフォルダー", "コマンド", "カレントディレクトリ", "ファイル・フォルダー除外"] {
            let r = app.radioButtons[t].firstMatch
            guard r.exists else { line(["favorite2", t, "没有这个标签"]); continue }
            r.click(); usleep(600_000)
            let table = app.tables.allElementsBoundByIndex.first { $0.isHittable }
            let rows = table?.tableRows.count ?? -1
            var info = "行数=\(rows)"
            var texts: [String] = []
            if let tb = table, rows > 0 {
                for i in 0..<min(rows, 3) { texts.append(tb.tableRows.element(boundBy: i).staticTexts.allElementsBoundByIndex.map(\.label).joined(separator: "/")) }
                let c = tb.tableRows.element(boundBy: 0).checkBoxes.firstMatch
                if c.exists { let v0 = "\(c.value ?? "")"; c.click(); usleep(300_000); info += " お気に入り \(v0)→\(c.value ?? "")"; c.click(); usleep(200_000) }
                tb.tableRows.element(boundBy: 0).click(); usleep(300_000)
            }
            let ids = ["IDC_BUTTON_CLEAR", "IDC_BUTTON_DELETE_NOFAVORATE", "IDC_BUTTON_DELETE_NOTFOUND", "IDC_BUTTON_DELETE_SELECTED", "IDC_BUTTON_ADD_FAVORITE"]
            let en = ids.map { id -> String in let b = app.buttons[id].firstMatch; return "\(id.replacingOccurrences(of: "IDC_BUTTON_", with: ""))=\(b.exists ? (b.isEnabled ? "可" : "灰") : "无")" }
            line(["favorite2", t, info, texts.joined(separator: " | "), en.joined(separator: " "), shot("chk-favorite2-\(t)", nil)])
        }
        for t in ["検索", "ファイル"] {
            let r = app.radioButtons[t].firstMatch; guard r.exists else { continue }
            r.click(); usleep(500_000)
            guard let tb = app.tables.allElementsBoundByIndex.first(where: { $0.isHittable }), tb.tableRows.count > 0 else { line(["favorite2", "\(t) 删除", "没有行"]); continue }
            let n0 = tb.tableRows.count
            tb.tableRows.element(boundBy: 0).click(); usleep(300_000)
            let del = app.buttons["IDC_BUTTON_DELETE_SELECTED"].firstMatch
            var s = ""
            if del.exists && del.isEnabled { del.click(); usleep(700_000); s = shot("chk-favorite2-del-\(t)", nil); _ = clickButton(["はい", "OK", "はい(Y)"]); usleep(500_000) }
            line(["favorite2", "\(t) 選択項目の削除", "行数 \(n0)→\(tb.tableRows.count)", tb.tableRows.count == n0 - 1 ? "OK" : "?", s])
        }
        let ok = app.buttons["IDCANCEL"].firstMatch
        if ok.exists { ok.click() } else { app.typeKey(XCUIKeyboardKey.escape.rawValue, modifierFlags: []) }
        sleep(1)
        line(["favorite2", "キャンセル后", "对话框还在=\(app.radioButtons["検索"].exists)"])
        app.terminate()
    }
    func testChk_Favorite3() {
        continueAfterFailure = true
        area = "chk"
        setState("sel")
        _ = menu(["検索", "検索..."]); sleep(1); app.typeKey(XCUIKeyboardKey.return.rawValue, modifierFlags: []); sleep(1); esc()
        _ = menu(["検索", "置換..."]); sleep(1); esc(); sleep(1)
        _ = menu(["設定", "履歴の管理..."]); sleep(2)
        line(["favorite3", "打开", shot("chk-favorite3-0", nil)])
        for t in ["ファイル", "フォルダー", "検索", "置換", "GREPファイル", "GREPフォルダー", "コマンド", "カレントディレクトリ", "ファイル・フォルダー除外"] {
            let r = app.radioButtons[t].firstMatch
            guard r.exists else { line(["favorite3", t, "没有这个标签"]); continue }
            r.click(); usleep(600_000)
            let table = app.tables.allElementsBoundByIndex.first { $0.exists }
            let rows = table?.tableRows.count ?? -1
            var info = "行数=\(rows)"
            var texts: [String] = []
            if let tb = table, rows > 0 {
                for i in 0..<min(rows, 3) { texts.append(tb.tableRows.element(boundBy: i).staticTexts.allElementsBoundByIndex.map(\.label).joined(separator: "/")) }
                let c = tb.tableRows.element(boundBy: 0).checkBoxes.firstMatch
                if c.exists { let v0 = "\(c.value ?? "")"; c.click(); usleep(300_000); info += " お気に入り \(v0)→\(c.value ?? "")"; c.click(); usleep(200_000) }
                tb.tableRows.element(boundBy: 0).coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.5)).click(); usleep(300_000)
            }
            let ids = ["IDC_BUTTON_CLEAR", "IDC_BUTTON_DELETE_NOFAVORATE", "IDC_BUTTON_DELETE_NOTFOUND", "IDC_BUTTON_DELETE_SELECTED", "IDC_BUTTON_ADD_FAVORITE"]
            let en = ids.map { id -> String in let b = app.buttons[id].firstMatch; return "\(id.replacingOccurrences(of: "IDC_BUTTON_", with: ""))=\(b.exists ? (b.isEnabled ? "可" : "灰") : "无")" }
            line(["favorite3", t, info, texts.joined(separator: " | "), en.joined(separator: " "), shot("chk-favorite3-\(t)", nil)])
        }
        for t in ["検索", "ファイル"] {
            let r = app.radioButtons[t].firstMatch; guard r.exists else { continue }
            r.click(); usleep(500_000)
            guard let tb = app.tables.allElementsBoundByIndex.first(where: { $0.exists }), tb.tableRows.count > 0 else { line(["favorite3", "\(t) 删除", "没有行"]); continue }
            let n0 = tb.tableRows.count
            tb.tableRows.element(boundBy: 0).coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.5)).click(); usleep(300_000)
            let del = app.buttons["IDC_BUTTON_DELETE_SELECTED"].firstMatch
            var s = ""
            if del.exists && del.isEnabled { del.click(); usleep(700_000); s = shot("chk-favorite3-del-\(t)", nil); _ = clickButton(["はい", "OK", "はい(Y)"]); usleep(500_000) }
            line(["favorite3", "\(t) 選択項目の削除", "行数 \(n0)→\(tb.tableRows.count)", tb.tableRows.count == n0 - 1 ? "OK" : "?", s])
        }
        let ok = app.buttons["IDCANCEL"].firstMatch
        if ok.exists { ok.click() } else { app.typeKey(XCUIKeyboardKey.escape.rawValue, modifierFlags: []) }
        sleep(1)
        line(["favorite3", "キャンセル后", "对话框还在=\(app.radioButtons["検索"].exists)"])
        app.terminate()
    }
}

extension R6UITests {
    /// タイプ別設定 > 正規表現キーワード：正しい形の式で 追加・挿入・更新・移動・削除、エクスポート/インポート（键选択 Return で警告を閉じる）
    func testP14_RegexButtons() {
        continueAfterFailure = true
        area = "regex"
        setState("plain")
        let w = openSettings("TypeSettings")
        guard w.exists else { rec("打开", "タイプ別設定", "没打开", false); return }
        let pg = w.staticTexts["TypeSettingsPage_正規表現キーワード"].firstMatch
        if pg.exists { pg.click(); usleep(600_000) } else { _ = rec("页", "正規表現キーワード 页", "找不到", false) }
        func alertText() -> String? {
            let d = [w.sheets.firstMatch, app.sheets.firstMatch, app.dialogs.firstMatch].first { $0.exists }
            guard let d else { return nil }
            let t = d.staticTexts.allElementsBoundByIndex.compactMap { $0.value as? String }.joined(separator: "/")
            key(XCUIKeyboardKey.return.rawValue); usleep(400_000)
            return t
        }
        var table: XCUIElement? { w.tables.allElementsBoundByIndex.first { $0.isHittable } }
        func rows() -> [String] { (table?.tableRows.allElementsBoundByIndex ?? []).map { r in r.staticTexts.allElementsBoundByIndex.compactMap { ($0.value as? String) ?? $0.label }.joined(separator: "/") } }
        let chk = w.checkBoxes["IDC_CHECK_REGEX"].firstMatch
        if chk.exists && "\(chk.value ?? "")" == "0" { chk.click(); usleep(300_000) }
        let field = w.textFields["IDC_EDIT_REGEX"].firstMatch
        func setField(_ s: String) { field.click(); key("a", .command); field.typeText(s); usleep(200_000) }
        _ = shot("regex-0")
        for (n, s) in [("ADD", "/abc/k"), ("ADD", "/def/k"), ("INS", "/ghi/k")] {
            setField(s)
            let b = w.buttons["IDC_BUTTON_REGEX_\(n)"].firstMatch
            b.click(); usleep(500_000)
            let a = alertText()
            rec("\(n) \(s)", "列表加一行，不出警告", "警告=\(a ?? "无") 列表=\(rows())", a == nil, shot: true)
        }
        if let t = table, t.tableRows.count > 1 { t.tableRows.element(boundBy: 1).click(); usleep(300_000) }
        for n in ["TOP", "LAST", "UP", "DOWN"] {
            let b = w.buttons["IDC_BUTTON_REGEX_\(n)"].firstMatch
            let en = b.exists && b.isEnabled
            if en { b.click(); usleep(400_000) }
            let a = alertText()
            rec(n, "选中行移动，不出警告", "可用=\(en) 警告=\(a ?? "无") 列表=\(rows())", a == nil, shot: false)
        }
        setField("/xyz/k")
        w.buttons["IDC_BUTTON_REGEX_UPD"].firstMatch.click(); usleep(400_000)
        var a = alertText()
        rec("UPD /xyz/k", "选中行变成 /xyz/k", "警告=\(a ?? "无") 列表=\(rows())", a == nil && rows().contains { $0.contains("xyz") }, shot: true)
        let n0 = rows().count
        w.buttons["IDC_BUTTON_REGEX_DEL"].firstMatch.click(); usleep(400_000)
        a = alertText()
        rec("DEL", "删一行", "警告=\(a ?? "无") 行数 \(n0)→\(rows().count)", a == nil && rows().count == n0 - 1, shot: false)
        setField("//k")
        w.buttons["IDC_BUTTON_REGEX_ADD"].firstMatch.click(); usleep(500_000)
        a = alertText()
        rec("ADD //k（空的式）", "原版 CPropTypesRegex：空的式出警告", "警告=\(a ?? "无")", a != nil, shot: false)
        for n in ["EXPORT", "IMPORT"] {
            w.buttons["IDC_BUTTON_REGEX_\(n)"].firstMatch.click(); usleep(1_000_000)
            let al = alertText()
            let panel = app.sheets.firstMatch.exists || app.dialogs.firstMatch.exists || app.windows.count > 2
            let s = shot("regex-\(n)")
            if !(al == nil) { } else { esc(); usleep(500_000) }
            rec(n, "出文件面板（不出正規表現警告）", "警告=\(al ?? "无") 面板=\(panel) 截图 \(s)", al == nil, shot: false)
        }
        let cancel = w.buttons.matching(NSPredicate(format: "title BEGINSWITH 'キャンセル'")).firstMatch
        if cancel.exists { cancel.click(); usleep(400_000) }
        app.terminate()
    }
    func testP14b_RegexButtons() {
        continueAfterFailure = true
        area = "regex2"
        setState("plain")
        let w = openSettings("TypeSettings")
        guard w.exists else { rec("打开", "タイプ別設定", "没打开", false); return }
        let pg = w.staticTexts["TypeSettingsPage_正規表現キーワード"].firstMatch
        if pg.exists { pg.click(); usleep(600_000) } else { _ = rec("页", "正規表現キーワード 页", "找不到", false) }
        func alertText() -> String? {
            let d = [w.sheets.firstMatch, app.sheets.firstMatch, app.dialogs.firstMatch].first { $0.exists }
            guard let d else { return nil }
            let t = d.staticTexts.allElementsBoundByIndex.compactMap { $0.value as? String }.joined(separator: "/")
            key(XCUIKeyboardKey.return.rawValue); usleep(400_000)
            return t
        }
        var table: XCUIElement? { w.tables.allElementsBoundByIndex.first { $0.identifier.contains("REGEX") } }
        func rows() -> [String] { (table?.tableRows.allElementsBoundByIndex ?? []).map { r in r.staticTexts.allElementsBoundByIndex.compactMap { ($0.value as? String) ?? $0.label }.joined(separator: "/") } }
        let chk = w.checkBoxes["IDC_CHECK_REGEX"].firstMatch
        if chk.exists && "\(chk.value ?? "")" == "0" { chk.click(); usleep(300_000) }
        let field = w.textFields["IDC_EDIT_REGEX"].firstMatch
        func setField(_ s: String) { field.click(); key("a", .command); field.typeText(s); usleep(200_000) }
        _ = shot("regex2-0")
        for (n, s) in [("ADD", "/abc/k"), ("ADD", "/def/k"), ("INS", "/ghi/k")] {
            setField(s)
            let b = w.buttons["IDC_BUTTON_REGEX_\(n)"].firstMatch
            b.click(); usleep(500_000)
            let a = alertText()
            rec("\(n) \(s)", "列表加一行，不出警告", "警告=\(a ?? "无") 列表=\(rows())", a == nil, shot: true)
        }
        if let t = table, t.tableRows.count > 1 { t.tableRows.element(boundBy: 1).coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5)).click(); usleep(300_000) }
        for n in ["TOP", "LAST", "UP", "DOWN"] {
            let b = w.buttons["IDC_BUTTON_REGEX_\(n)"].firstMatch
            let en = b.exists && b.isEnabled
            if en { b.click(); usleep(400_000) }
            let a = alertText()
            rec(n, "选中行移动，不出警告", "可用=\(en) 警告=\(a ?? "无") 列表=\(rows())", a == nil, shot: false)
        }
        setField("/xyz/k")
        w.buttons["IDC_BUTTON_REGEX_UPD"].firstMatch.click(); usleep(400_000)
        var a = alertText()
        rec("UPD /xyz/k", "选中行变成 /xyz/k", "警告=\(a ?? "无") 列表=\(rows())", a == nil && rows().contains { $0.contains("xyz") }, shot: true)
        let n0 = rows().count
        w.buttons["IDC_BUTTON_REGEX_DEL"].firstMatch.click(); usleep(400_000)
        a = alertText()
        rec("DEL", "删一行", "警告=\(a ?? "无") 行数 \(n0)→\(rows().count)", a == nil && rows().count == n0 - 1, shot: false)
        setField("//k")
        w.buttons["IDC_BUTTON_REGEX_ADD"].firstMatch.click(); usleep(500_000)
        a = alertText()
        rec("ADD //k（空的式）", "原版 CPropTypesRegex：空的式出警告", "警告=\(a ?? "无")", a != nil, shot: false)
        for n in ["EXPORT", "IMPORT"] {
            w.buttons["IDC_BUTTON_REGEX_\(n)"].firstMatch.click(); usleep(1_000_000)
            let al = alertText()
            let panel = app.sheets.firstMatch.exists || app.dialogs.firstMatch.exists || app.windows.count > 2
            let s = shot("regex2-\(n)")
            if !(al == nil) { } else { esc(); usleep(500_000) }
            rec(n, "出文件面板（不出正規表現警告）", "警告=\(al ?? "无") 面板=\(panel) 截图 \(s)", al == nil, shot: false)
        }
        let cancel = w.buttons.matching(NSPredicate(format: "title BEGINSWITH 'キャンセル'")).firstMatch
        if cancel.exists { cancel.click(); usleep(400_000) }
        app.terminate()
    }
}

extension R6UITests {
    /// 編集の全終了：未修改／已修改（保存しない）两种，等 8 秒看窗口数和 App 状态
    func testP15_ExitAllEditors() {
        area = "exitall"
        for modified in [false, true] {
            setState("plain")
            if modified { editor.typeText("Q") }
            let w0 = app.windows.count, pid = NSRunningApplication.runningApplications(withBundleIdentifier: "com.hanagumo.texteditor.autotest").first { !$0.isTerminated }?.processIdentifier ?? 0
            _ = menu(["ファイル", "編集の全終了"]); sleep(2)
            let asked = app.sheets.firstMatch.exists || app.dialogs.firstMatch.exists
            if asked { _ = shot("exitall-ask-\(modified)", nil); _ = clickButton(["保存しない", "いいえ", "削除", "変更を破棄", "いいえ(N)"]) }
            // App が終わったあとに XCTest で App を調べると、テストがそこで止まる：終わったかどうかはプロセスで見る（第 9 次全面测试）
            func alive() -> Bool { pid > 0 && (kill(pid, 0) == 0 || errno == EPERM) }
            for _ in 0..<40 where alive() { usleep(250_000) }
            let st: XCUIApplication.State = alive() ? app.state : .notRunning
            let wins = st == .notRunning ? -1 : app.windows.count
            let titles = st == .notRunning ? [] : app.windows.allElementsBoundByIndex.map(\.title)
            let s = st == .notRunning ? "" : shot("exitall-after-\(modified)", nil)
            _ = rec("編集の全終了（\(modified ? "已修改→保存しない" : "未修改")）", "全部窗口关闭后 App 结束（FileOperationCommands.exitAllEditors 的说明；原版不常驻时控制进程也结束）", "问了=\(asked) 窗口 \(w0)→\(wins) \(titles) App 状态=\(st.rawValue) \(s)", st == .notRunning, shot: false)
            if alive() { app.terminate() }
        }
    }
}

extension R6UITests {
    /// 検索・置換 对话框的勾选框：点中心和点方框各一次（用 app 全体查找；对话框不在 app.windows 里）
    func testP16_FindCheckboxes() {
        area = "findchk"
        setState("sel")
        for (menuPath, ids) in [(["検索", "検索..."], ["findWord", "findCase", "findRegex", "findNotify", "findAutoClose", "findSearchAll"]), (["検索", "置換..."], ["replaceWord", "replaceCase", "replaceRegex"])] {
            _ = menu(menuPath); sleep(1)
            for id in ids {
                let e = app.checkBoxes[id].firstMatch
                guard e.waitForExistence(timeout: 2) else { _ = rec("\(menuPath[1]) \(id)", "能找到", "找不到", false); continue }
                let v0 = "\(e.value ?? "")"
                e.click(); usleep(400_000); let v1 = "\(e.value ?? "")"
                e.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: 0.5)).click(); usleep(400_000); let v2 = "\(e.value ?? "")"
                _ = rec("\(menuPath[1]) \(id)", "点文字→切换，点方框→再切换回来", "初始=\(v0) 点文字后=\(v1) 点方框后=\(v2)", v1 != v0 && v2 == v0, shot: false)
            }
            _ = shot("findchk-\(menuPath[1])", nil)
            esc(); usleep(500_000)
        }
        app.terminate()
    }
}

extension R6UITests {
    /// 履歴の管理：ファイル 标签的お気に入り勾选框 点后是否切换、閉じる后再开是否保留
    func testP17_FavoriteToggle() {
        continueAfterFailure = true
        area = "favtoggle"
        setState("sel")
        func open() -> XCUIElement? {
            _ = menu(["設定", "履歴の管理..."]); sleep(2)
            let r = app.radioButtons["ファイル"].firstMatch
            guard r.waitForExistence(timeout: 3) else { return nil }
            r.click(); usleep(500_000)
            return app.tables.allElementsBoundByIndex.first { $0.exists }
        }
        guard let tb = open(), tb.tableRows.count > 0 else { _ = rec("打开", "有行", "没有", false); return }
        let row = tb.tableRows.element(boundBy: 0)
        let types = row.descendants(matching: .any).allElementsBoundByIndex.map { "\($0.elementType.rawValue):\($0.identifier):\($0.label):\($0.value ?? "")" }
        line(["favtoggle", "行内元素", types.joined(separator: " | ")])
        let c = row.checkBoxes.firstMatch
        let v0 = c.exists ? "\(c.value ?? "")" : "无"
        _ = shot("favtoggle-0", nil)
        if c.exists { c.click() } else { row.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.5)).click() }
        usleep(600_000)
        let v1 = c.exists ? "\(c.value ?? "")" : "无"
        let s1 = shot("favtoggle-1-after-click", nil)
        _ = rec("お気に入り勾选框 点击", "勾选切换（原版 LVS_EX_CHECKBOXES）", "前=\(v0) 后=\(v1)", v0 != v1, shot: false)
        line(["favtoggle", "截图", s1])
        app.buttons["IDOK"].firstMatch.exists ? app.buttons["IDOK"].firstMatch.click() : app.typeKey(XCUIKeyboardKey.return.rawValue, modifierFlags: [])
        sleep(1)
        if let tb2 = open(), tb2.tableRows.count > 0 {
            let c2 = tb2.tableRows.element(boundBy: 0).checkBoxes.firstMatch
            let v2 = c2.exists ? "\(c2.value ?? "")" : "无"
            let s2 = shot("favtoggle-2-reopen", nil)
            _ = rec("閉じる 后再开", "お気に入り 保留", "再开后=\(v2)", v2 == v1 && v1 != v0, shot: false)
            line(["favtoggle", "截图2", s2])
            if c2.exists && v2 != v0 { c2.click(); usleep(300_000) }
            esc()
        }
        app.terminate()
    }
    func testP17b_FavoriteToggleBox() {
        continueAfterFailure = true
        area = "favtoggle2"
        setState("sel")
        func open() -> XCUIElement? {
            _ = menu(["設定", "履歴の管理..."]); sleep(2)
            let r = app.radioButtons["ファイル"].firstMatch
            guard r.waitForExistence(timeout: 3) else { return nil }
            r.click(); usleep(500_000)
            return app.tables.allElementsBoundByIndex.first { $0.exists }
        }
        guard let tb = open(), tb.tableRows.count > 0 else { _ = rec("打开", "有行", "没有", false); return }
        let row = tb.tableRows.element(boundBy: 0)
        line(["favtoggle2", "勾选框 frame", "\(row.checkBoxes.firstMatch.frame)"])
        let types = row.descendants(matching: .any).allElementsBoundByIndex.map { "\($0.elementType.rawValue):\($0.identifier):\($0.label):\($0.value ?? "")" }
        line(["favtoggle2", "行内元素", types.joined(separator: " | ")])
        let c = row.checkBoxes.firstMatch
        let v0 = c.exists ? "\(c.value ?? "")" : "无"
        _ = shot("favtoggle2-0", nil)
        if c.exists { c.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5)).withOffset(CGVector(dx: 9, dy: 0)).click() } else { row.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.5)).click() }
        usleep(600_000)
        let v1 = c.exists ? "\(c.value ?? "")" : "无"
        let s1 = shot("favtoggle2-1-after-click", nil)
        _ = rec("お気に入り勾选框 点击", "勾选切换（原版 LVS_EX_CHECKBOXES）", "前=\(v0) 后=\(v1)", v0 != v1, shot: false)
        line(["favtoggle2", "截图", s1])
        app.buttons["IDOK"].firstMatch.exists ? app.buttons["IDOK"].firstMatch.click() : app.typeKey(XCUIKeyboardKey.return.rawValue, modifierFlags: [])
        sleep(1)
        if let tb2 = open(), tb2.tableRows.count > 0 {
            let c2 = tb2.tableRows.element(boundBy: 0).checkBoxes.firstMatch
            let v2 = c2.exists ? "\(c2.value ?? "")" : "无"
            let s2 = shot("favtoggle2-2-reopen", nil)
            _ = rec("閉じる 后再开", "お気に入り 保留", "再开后=\(v2)", v2 == v1 && v1 != v0, shot: false)
            line(["favtoggle2", "截图2", s2])
            if c2.exists && v2 != v0 { c2.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5)).withOffset(CGVector(dx: 9, dy: 0)).click(); usleep(300_000); app.buttons["IDOK"].firstMatch.click(); sleep(1) }
            esc()
        }
        app.terminate()
    }
}

extension R6UITests {
    /// 正規表現キーワード：インポート／エクスポート 按钮出文件面板
    func testP14c_RegexImportExport() {
        continueAfterFailure = true
        area = "regex3"
        setState("plain")
        let w = openSettings("TypeSettings")
        guard w.exists else { _ = rec("打开", "タイプ別設定", "没打开", false); return }
        let pg = w.staticTexts["TypeSettingsPage_正規表現キーワード"].firstMatch
        if pg.exists { pg.click(); usleep(600_000) }
        for n in ["EXPORT", "IMPORT"] {
            w.buttons["IDC_BUTTON_REGEX_\(n)"].firstMatch.click(); sleep(2)
            let sheet = app.sheets.firstMatch
            let has = sheet.exists
            let btns = has ? sheet.buttons.allElementsBoundByIndex.prefix(12).map(\.title).filter { !$0.isEmpty } : []
            let s = shot("regex3-\(n)", nil)
            _ = rec(n, "出文件面板（原版：エクスポート=保存、インポート=開く）", "面板=\(has) 按钮=\(btns)", has, shot: false)
            line(["regex3", n, s])
            esc(); sleep(1)
        }
        let cancel = w.buttons.matching(NSPredicate(format: "title BEGINSWITH 'キャンセル'")).firstMatch
        if cancel.exists { cancel.click(); usleep(400_000) }
        app.terminate()
    }
}

extension R6UITests {
    /// 上次扫描没改到的 10 个设定：改值 → OK → 再开确认 → 看连动 → 改回
    func testP18_RemainingSettings() {
        continueAfterFailure = true
        area = "remain"
        home = "r5p18-\(UUID().uuidString.prefix(6))"
        launch()
        func page(_ kind: String, _ p: String) -> XCUIElement {
            let w = openSettings(kind)
            let pre = kind == "CommonSettings" ? "CommonSettingsPage_" : "TypeSettingsPage_"
            w.staticTexts[pre + p].firstMatch.click(); usleep(600_000)
            return w
        }
        func ok(_ w: XCUIElement, _ kind: String) { w.buttons[kind == "CommonSettings" ? "CommonSettingsOK" : "TypeSettingsOK"].click(); usleep(700_000) }
        func val(_ e: XCUIElement) -> String { e.exists ? "\(e.value ?? "")" : "无" }
        func setText(_ f: XCUIElement, _ t: String) { f.click(); key("a", .command); if t.isEmpty { key(XCUIKeyboardKey.delete.rawValue) } else { f.typeText(t) }; usleep(200_000) }
        // 1) 共通設定 編集：IDC_RADIO_CURDIR（ファイルダイアログの初期位置）
        do {
            var w = page("CommonSettings", "編集")
            let radios = w.radioButtons.allElementsBoundByIndex.map(\.identifier).filter { $0.hasPrefix("IDC_RADIO_") }
            line(["remain", "編集 页的单选", radios.joined(separator: ",")])
            let other = radios.first { $0 != "IDC_RADIO_CURDIR" && $0.contains("SELDIR") } ?? radios.first { $0 != "IDC_RADIO_CURDIR" } ?? ""
            w.radioButtons[other].click(); usleep(300_000)
            let enOther = w.textFields["IDC_EDIT_FILEOPENDIR"].firstMatch.isEnabled
            w.radioButtons["IDC_RADIO_CURDIR"].click(); usleep(300_000)
            let enCur = w.textFields["IDC_EDIT_FILEOPENDIR"].firstMatch.isEnabled
            ok(w, "CommonSettings")
            w = page("CommonSettings", "編集")
            let v = val(w.radioButtons["IDC_RADIO_CURDIR"])
            let s1 = shot("remain-CURDIR", w)
            _ = rec("共通設定 編集 IDC_RADIO_CURDIR", "选别的再选回 CURDIR → OK 后再开仍选中；指定フォルダー栏只在选「指定」时可用（原版 CPropEdit::EnableEditPropInput）",
                    "选 \(other) 时 指定栏可用=\(enOther)；选 CURDIR 时=\(enCur)；再开 CURDIR=\(v) 截图 \(s1)", v == "1" && !enCur, shot: false)
            ok(w, "CommonSettings")
        }
        // 2) 共通設定 書式：IDC_RADIO_DFORM_0 / IDC_RADIO_TFORM_0
        for (r0, r1, ed) in [("IDC_RADIO_DFORM_0", "IDC_RADIO_DFORM_1", "IDC_EDIT_DFORM"), ("IDC_RADIO_TFORM_0", "IDC_RADIO_TFORM_1", "IDC_EDIT_TFORM")] {
            var w = page("CommonSettings", "書式")
            w.radioButtons[r1].click(); usleep(300_000)
            let en1 = w.textFields[ed].firstMatch.isEnabled
            ok(w, "CommonSettings")
            w = page("CommonSettings", "書式")
            let v1 = val(w.radioButtons[r1])
            w.radioButtons[r0].click(); usleep(300_000)
            let en0 = w.textFields[ed].firstMatch.isEnabled
            ok(w, "CommonSettings")
            w = page("CommonSettings", "書式")
            let v0 = val(w.radioButtons[r0])
            let s1 = shot("remain-\(r0)", w)
            _ = rec("共通設定 書式 \(r0)", "选カスタム → 书式栏可用、保存；选回標準 → 书式栏变灰、保存（原版 CPropFormat::EnableFormatPropInput）",
                    "カスタム 时栏可用=\(en1) 再开=\(v1)；標準 时栏可用=\(en0) 再开=\(v0) 截图 \(s1)", en1 && v1 == "1" && !en0 && v0 == "1", shot: false)
            ok(w, "CommonSettings")
        }
        // 3) タイプ別設定 スクリーン：IDC_EDIT_KINSOKUKUTO / IDC_EDIT_KINSOKUTAIL
        for (chkID, ed, add) in [("IDC_CHECK_KINSOKUKUTO", "IDC_EDIT_KINSOKUKUTO", "＃"), ("IDC_CHECK_KINSOKUTAIL", "IDC_EDIT_KINSOKUTAIL", "＄")] {
            var w = page("TypeSettings", "スクリーン")
            let c = w.checkBoxes[chkID].firstMatch
            let c0 = val(c)
            if c.exists && c0 == "0" { c.click(); usleep(300_000) }
            let f = w.textFields[ed].firstMatch
            let t0 = val(f), en = f.isEnabled
            if en { f.click(); key(XCUIKeyboardKey.end.rawValue, .command); f.typeText(add); usleep(200_000) }
            ok(w, "TypeSettings")
            w = page("TypeSettings", "スクリーン")
            let t1 = val(w.textFields[ed].firstMatch)
            let s1 = shot("remain-\(ed)", w)
            _ = rec("タイプ別設定 スクリーン \(ed)", "勾上 \(chkID) 后栏可用；末尾加「\(add)」→ OK 后再开保留",
                    "勾前=\(c0) 栏可用=\(en) 前=\(t0) 再开=\(t1) 截图 \(s1)", en && t1.hasSuffix(add), shot: false)
            let f2 = w.textFields[ed].firstMatch
            if f2.exists && f2.isEnabled { setText(f2, t0) }
            if c0 == "0" { w.checkBoxes[chkID].firstMatch.click(); usleep(200_000) }
            ok(w, "TypeSettings")
        }
        // 4) タイプ別設定 カラー：IDC_EDIT_BLOCKCOMMENT_FROM2 / TO2
        do {
            var w = page("TypeSettings", "カラー")
            let a = w.textFields["IDC_EDIT_BLOCKCOMMENT_FROM2"].firstMatch, b = w.textFields["IDC_EDIT_BLOCKCOMMENT_TO2"].firstMatch
            let a0 = val(a), b0 = val(b)
            setText(a, "/+"); setText(b, "+/")
            ok(w, "TypeSettings")
            w = page("TypeSettings", "カラー")
            let a1 = val(w.textFields["IDC_EDIT_BLOCKCOMMENT_FROM2"].firstMatch), b1 = val(w.textFields["IDC_EDIT_BLOCKCOMMENT_TO2"].firstMatch)
            let s1 = shot("remain-BLOCKCOMMENT2", w)
            _ = rec("タイプ別設定 カラー IDC_EDIT_BLOCKCOMMENT_FROM2/TO2", "设 /+ 和 +/ → OK 后再开保留", "前=\(a0)|\(b0) 再开=\(a1)|\(b1) 截图 \(s1)", a1 == "/+" && b1 == "+/", shot: false)
            setText(w.textFields["IDC_EDIT_BLOCKCOMMENT_FROM2"].firstMatch, a0); setText(w.textFields["IDC_EDIT_BLOCKCOMMENT_TO2"].firstMatch, b0)
            ok(w, "TypeSettings")
        }
        // 5) タイプ別設定 キーワードヘルプ：先勾 IDC_CHECK_KEYHELP，再切换 3 个勾选框
        do {
            var w = page("TypeSettings", "キーワードヘルプ")
            let main = w.checkBoxes["IDC_CHECK_KEYHELP"].firstMatch
            let m0 = val(main)
            if m0 == "0" { main.click(); usleep(300_000) }
            var before: [String: String] = [:], en: [String: Bool] = [:]
            let ids = ["IDC_CHECK_KEYHELP_ALLSEARCH", "IDC_CHECK_KEYHELP_KEYDISP", "IDC_CHECK_KEYHELP_PREFIX"]
            for id in ids { let c = w.checkBoxes[id].firstMatch; before[id] = val(c); en[id] = c.isEnabled; if c.isEnabled { c.click(); usleep(200_000) } }
            let edEn = w.textFields["IDC_EDIT_KEYHELP"].firstMatch.isEnabled
            ok(w, "TypeSettings")
            w = page("TypeSettings", "キーワードヘルプ")
            let s1 = shot("remain-KEYHELP", w)
            for id in ids {
                let v = val(w.checkBoxes[id].firstMatch)
                _ = rec("タイプ別設定 キーワードヘルプ \(id)", "勾上キーワードヘルプ后可用；切换 → OK 后再开保留", "可用=\(en[id] ?? false) 前=\(before[id] ?? "") 再开=\(v) 截图 \(s1)", (en[id] ?? false) && v != before[id], shot: false)
            }
            _ = rec("タイプ別設定 キーワードヘルプ IDC_EDIT_KEYHELP", "辞書ファイル栏：勾上キーワードヘルプ后可用（原版 EnableKeyHelpPropInput）", "可用=\(edEn)", edEn, shot: false)
            for id in ids { let c = w.checkBoxes[id].firstMatch; if val(c) != before[id] && c.isEnabled { c.click(); usleep(200_000) } }
            if m0 == "0" { w.checkBoxes["IDC_CHECK_KEYHELP"].firstMatch.click(); usleep(200_000) }
            ok(w, "TypeSettings")
        }
        app.terminate()
    }
}
