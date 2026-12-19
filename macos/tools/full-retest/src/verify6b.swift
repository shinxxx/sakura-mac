
// 第 6 次全面重测：保存时做备份（沙盒版，文件夹许可面板按「許可」，作成前の確認に「はい」）
extension R6UITests {
    func testV4_BackupSandbox() {
        area = "verify-备份"
        guard let appPath = ProcessInfo.processInfo.environment["SAKURA_SANDBOX_APP"] else { _ = rec("沙盒版 App", "有", "没有 SAKURA_SANDBOX_APP", nil); return }
        let dir = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("SakuraMacUITestBackupV4")
        try? FileManager.default.removeItem(at: dir)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let f = dir.appendingPathComponent("bak4.txt")
        try? "abc\n".write(to: f, atomically: true, encoding: .utf8)
        let t = XCUIApplication(url: URL(fileURLWithPath: appPath))
        t.launchArguments = ["-SakuraUITesting", "YES", "-ApplePersistenceIgnoreState", "YES", "-AppleLanguages", "(ja)", "-SakuraUITestingHome", "v4-\(UUID().uuidString.prefix(6))",
                             "-SakuraUITestingSettings", "Common/bBackUp=1;Common/bBackUpDialog=1"]
        t.launch(); app = t
        _ = t.textViews["editor"].waitForExistence(timeout: 10)
        func panel() -> XCUIElement? {
            for _ in 0..<20 {
                if t.dialogs["open-panel"].exists { return t.dialogs["open-panel"] }
                if t.windows["open-panel"].exists { return t.windows["open-panel"] }
                if t.sheets.firstMatch.exists { return t.sheets.firstMatch }
                usleep(300_000)
            }
            return nil
        }
        t.typeKey("o", modifierFlags: .command)
        if let p = panel() {
            p.typeKey("g", modifierFlags: [.command, .shift]); sleep(1); p.typeText(f.path + "\n"); sleep(1)
            let ok = p.buttons["OKButton"]; if ok.waitForExistence(timeout: 5) { ok.click() } else { p.typeKey(XCUIKeyboardKey.return.rawValue, modifierFlags: []) }
        }
        let w = t.windows.matching(NSPredicate(format: "title CONTAINS %@", "bak4.txt")).firstMatch
        _ = rec("打开 bak4.txt", "打开", "\(w.waitForExistence(timeout: 10))", w.exists)
        w.textViews["editor"].typeText("x"); t.typeKey("s", modifierFlags: .command)
        // 1) 文件夹许可面板
        var steps: [String] = []
        if let p = panel(), p.buttons["OKButton"].waitForExistence(timeout: 3) {
            _ = shot("verify-备份-1-许可面板", p)
            p.buttons["OKButton"].click(); steps.append("许可面板→許可")
            _ = waitFor(timeout: 8) { !p.exists }
        } else { steps.append("没出许可面板") }
        // 2) 作成前の確認（はい／いいえ／キャンセル）
        var confirmText = ""
        let yes = t.buttons["はい"].firstMatch
        if yes.waitForExistence(timeout: 8) {
            confirmText = t.staticTexts.allElementsBoundByIndex.compactMap { $0.value as? String }.filter { !$0.isEmpty }.joined(separator: " / ")
            _ = shot("verify-备份-2-作成前の確認")
            yes.click(); steps.append("確認→はい")
        } else { steps.append("没出確認") }
        _ = waitFor(timeout: 10) { !(w.title.contains("更新")) }; sleep(2)
        let files = ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []).sorted()
        let baks = files.filter { $0 != "bak4.txt" }
        let content = (try? String(contentsOf: f, encoding: .utf8)) ?? "?"
        let bakContent = baks.first.flatMap { try? String(contentsOf: dir.appendingPathComponent($0), encoding: .utf8) } ?? "-"
        _ = rec("保存时做备份（许可→確認→はい）", "有备份文件（内容是保存前的 abc），原文件是 xabc，标题不再有（更新）",
                "步骤=\(steps) 確認文=\(confirmText) 文件夹=\(files) 备份内容=\(bakContent.debugDescription) 原文件=\(content.debugDescription) 标题=\(w.title)",
                !baks.isEmpty && bakContent == "abc\n" && content == "xabc\n", shot: true)
        // 第二次保存：不再问许可
        w.textViews["editor"].typeText("y"); t.typeKey("s", modifierFlags: .command)
        let again = panel()?.buttons["OKButton"].exists ?? false
        if t.buttons["はい"].firstMatch.waitForExistence(timeout: 5) { t.buttons["はい"].firstMatch.click() }
        sleep(3)
        let baks2 = (((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []).filter { $0 != "bak4.txt" }).sorted()
        _ = rec("第二次保存", "不再出许可面板，备份照做", "再问许可=\(again) 备份=\(baks2)", !again && !baks2.isEmpty)
        t.typeKey("q", modifierFlags: .command); sleep(2)
        for b in ["保存しない", "削除", "いいえ"] where t.buttons[b].firstMatch.exists { t.buttons[b].firstMatch.click(); break }
    }
}
