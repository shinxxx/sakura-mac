
// 第 6 次补测：修正 N1/N2 的测试本身，N3 加对照组（测试开销）
extension R6UITests {
    /// 关于窗口：按标题找「バージョン情報」窗口
    func testN1b_About() {
        area = "new-改名b"
        launch(newHome: true)
        _ = menu(["Sakura Note", "Sakura Note について"])
        let about = app.windows["バージョン情報"].firstMatch
        _ = about.waitForExistence(timeout: 5)
        let texts = about.staticTexts.allElementsBoundByIndex.compactMap { ($0.value as? String) ?? $0.label }.filter { !$0.isEmpty }
        let tvs = about.textViews.allElementsBoundByIndex.compactMap { $0.value as? String }
        let joined = texts.joined(separator: " / ")
        rec("关于窗口（标题 バージョン情報）", "能打开", "exists=\(about.exists) 标题=\(about.title)", about.exists, shot: true)
        rec("关于窗口第一行", "Sakura Note Ver. \(R6Expect.version) …", texts.first ?? "?", texts.contains { $0.hasPrefix("Sakura Note Ver. \(R6Expect.version)") })
        rec("关于窗口有构建日期和提交", "ビルド：… コミット：\(R6Expect.devCommit)", joined.prefix(300).description, joined.contains("ビルド") && joined.contains(R6Expect.devCommit))
        rec("关于窗口里的旧名", "只在说明原版的地方", (texts + tvs).flatMap { $0.components(separatedBy: "\n") }.filter { $0.contains("サクラエディタ") || $0.contains("Sakura Editor") }.joined(separator: " | "), nil)
        quit()
    }

    /// 安装在 /Applications 的 Sakura Note 的关于窗口（用测试用的临时设定，不碰用户设定）
    func testN1c_InstalledAbout() {
        area = "new-改名b"
        // 安装在 /Applications 的是用户自己用的：只有明确给了 SAKURA_TEST_INSTALLED=1 时才启动它
        guard ProcessInfo.processInfo.environment["SAKURA_TEST_INSTALLED"] == "1" else { rec("安装版的关于窗口", "不测（不碰用户自己用的 App）", "跳过", nil); return }
        let t = XCUIApplication(url: URL(fileURLWithPath: "/Applications/Sakura Note.app"))
        t.launchArguments = ["-SakuraUITesting", "YES", "-ApplePersistenceIgnoreState", "YES", "-AppleLanguages", "(ja)", "-SakuraUITestingHome", "r6inst-\(UUID().uuidString.prefix(6))"]
        t.launch(); app = t
        _ = t.textViews["editor"].waitForExistence(timeout: 10)
        let bar = t.menuBars.firstMatch.children(matching: .menuBarItem).allElementsBoundByIndex.map { $0.title }
        rec("安装版 App 菜单名", "Sakura Note", bar.filter { $0 != "Apple" }.first ?? "?", bar.contains("Sakura Note"))
        _ = menu(["Sakura Note", "Sakura Note について"])
        let about = t.windows["バージョン情報"].firstMatch
        _ = about.waitForExistence(timeout: 5)
        let texts = about.staticTexts.allElementsBoundByIndex.compactMap { ($0.value as? String) ?? $0.label }.filter { !$0.isEmpty }
        let joined = texts.joined(separator: " / ")
        rec("安装版 关于窗口", "Sakura Note Ver. \(R6Expect.installedVersion)、ビルド日時、コミット \(R6Expect.installedCommit)", joined.prefix(300).description,
            joined.contains("Sakura Note Ver. \(R6Expect.installedVersion)") && joined.contains(R6Expect.installedCommit), shot: true)
        esc(); quit()
    }

    /// 隔离标记：备份要先允许文件夹，处理「許可」面板后再测备份・另存・.sh・新建
    func testN2b_Quarantine() {
        area = "new-隔离标记b"
        guard let appPath = ProcessInfo.processInfo.environment["SAKURA_SANDBOX_APP"] else { rec("沙盒版 App", "有", "没有 SAKURA_SANDBOX_APP", nil); return }
        let dir = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("SakuraMacUITestQuarantine6b")
        try? FileManager.default.removeItem(at: dir)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let id = UUID().uuidString.prefix(6)
        let f = dir.appendingPathComponent("q6-\(id).txt"), sh = dir.appendingPathComponent("q6-\(id).sh")
        try? "abc\n".write(to: f, atomically: true, encoding: .utf8)
        try? "#!/bin/sh\necho hi\n".write(to: sh, atomically: true, encoding: .utf8)
        chmod(sh.path, 0o755)
        // このテストの App（沙盒）が作ったファイルには必ず印が付く。きれいなファイルで確かめるため、外から印を消す手伝い（unmark.sh）を少し待つ
        for _ in 0..<20 where xq(f) != nil || xq(sh) != nil { usleep(200_000) }
        let b0 = xq(f), s0 = xq(sh)
        let t = XCUIApplication(url: URL(fileURLWithPath: appPath))
        t.launchArguments = ["-SakuraUITesting", "YES", "-ApplePersistenceIgnoreState", "YES", "-AppleLanguages", "(ja)", "-SakuraUITestingHome", "q6b-\(id)",
                             "-SakuraUITestingSettings", "Common/bBackUp=1"]
        t.launch(); app = t
        _ = t.textViews["editor"].waitForExistence(timeout: 10)
        func panel() -> XCUIElement? {
            for _ in 0..<30 {
                if t.dialogs["open-panel"].exists { return t.dialogs["open-panel"] }
                if t.windows["open-panel"].exists { return t.windows["open-panel"] }
                if t.sheets.firstMatch.exists { return t.sheets.firstMatch }
                usleep(300_000)
            }
            return nil
        }
        func open(_ u: URL) -> XCUIElement {
            t.typeKey("o", modifierFlags: .command)
            guard let p = panel() else { return t.windows.firstMatch }
            p.typeKey("g", modifierFlags: [.command, .shift]); sleep(1); p.typeText(u.path + "\n"); sleep(1)
            let ok = p.buttons["OKButton"]; if ok.waitForExistence(timeout: 5) { ok.click() } else { p.typeKey(XCUIKeyboardKey.return.rawValue, modifierFlags: []) }
            let w = t.windows.matching(NSPredicate(format: "title CONTAINS %@", u.lastPathComponent)).firstMatch
            _ = w.waitForExistence(timeout: 10); return w
        }
        /// 保存后出的「バックアップを作成するには…へのアクセスを許可」面板：选中的就是文件所在的文件夹，按「許可」
        func grantIfAsked() -> String {
            guard let p = panel() else { return "没有问" }
            let msg = p.staticTexts.allElementsBoundByIndex.compactMap { $0.value as? String }.first { $0.contains("許可") } ?? ""
            var all: [XCUIElementSnapshot] = []
            func walk(_ n: XCUIElementSnapshot) { all.append(n); n.children.forEach(walk) }
            if let sn = try? p.snapshot() { walk(sn) }
            let btns = all.filter { $0.elementType == .button }.map { "\($0.title)/\($0.identifier)/\($0.isEnabled)" }
            var how = "?"
            for b in ["許可", "OKButton", "OK"] where p.buttons[b].exists && p.buttons[b].isEnabled { p.buttons[b].click(); how = b; break }
            if how == "?" { p.typeKey(XCUIKeyboardKey.return.rawValue, modifierFlags: []); how = "Return" }
            let gone = waitFor(timeout: 8) { !p.exists }
            // 许可之后是原版的「バックアップ作成の確認」（作成前に確認する 默认开）：按「はい」，不然保存停在确认框（第 6 次漏了这一步）
            let yes = t.buttons["はい"].firstMatch
            if yes.waitForExistence(timeout: 5) { yes.click(); how += "→はい" }
            if !gone { _ = shot("grant-panel-still-open-\(how)", p) }
            return "问了：" + msg + "（按钮=\(btns) 按了=\(how) 面板关了=\(gone)）"
        }
        let w = open(f); sleep(5)
        rec("打开干净的 .txt", "不贴标记", "\(xq(f) ?? "无")（打开前：\(b0 ?? "无")）", xq(f) == b0)
        w.textViews["editor"].typeText("x"); t.typeKey("s", modifierFlags: .command)
        let asked = grantIfAsked(); sleep(3)
        rec("上書き保存（备份开）", "不贴标记；第一次问备份文件夹的权限", "\(asked)；标记=\(xq(f) ?? "无")", xq(f) == b0, shot: false)
        let baks = ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []).filter { $0 != f.lastPathComponent && $0.contains("q6-\(id)") && !$0.hasSuffix(".sh") }
        // 测试程序写的原文件已经带着测试程序的标记（0086;…;Runner），备份会继承同样的标记位，这是测试环境；原文件干净时备份应没有标记
        rec("保存时的备份文件", "有备份；原文件干净时备份不带标记（原文件已带标记时继承）", baks.isEmpty ? "没有备份" : baks.map { "\($0)=\(xq(dir.appendingPathComponent($0)) ?? "无")" }.joined(separator: ", "),
            baks.isEmpty ? false : baks.allSatisfy { xq(dir.appendingPathComponent($0)) == nil || b0 != nil })
        // 再保存一次：已允许过，不再问
        w.textViews["editor"].typeText("y"); t.typeKey("s", modifierFlags: .command); sleep(2)
        let again = panel() != nil
        if again { _ = grantIfAsked() }
        // 「作成前に確認する」は毎回聞くので、2 回目の保存でも「はい」（第 7 次：答えないと次の手順が止まる）
        let yes2 = t.buttons["はい"].firstMatch
        if yes2.waitForExistence(timeout: 3) { yes2.click(); sleep(1) }
        rec("第二次保存", "不再问权限", again ? "又问了" : "没问", !again)
        // 名前を付けて保存
        let sa = dir.appendingPathComponent("q6-\(id)-as.txt")
        _ = menu(["ファイル", "名前を付けて保存..."])
        if let sp = panel() {
            let nf0 = sp.textFields["saveAsNameTextField"]; let nf = nf0.waitForExistence(timeout: 5) ? nf0 : sp.textFields.firstMatch
            nf.click(); nf.typeKey("a", modifierFlags: .command); nf.typeText(sa.lastPathComponent + "\n")
        }
        _ = waitFor(timeout: 10) { FileManager.default.fileExists(atPath: sa.path) }; sleep(4)
        rec("名前を付けて保存", "新文件不带标记", FileManager.default.fileExists(atPath: sa.path) ? (xq(sa) ?? "无") : "没保存", FileManager.default.fileExists(atPath: sa.path) && xq(sa) == nil)
        // 带执行位的 .sh
        let w2 = open(sh); sleep(3)
        w2.textViews["editor"].typeText("#"); t.typeKey("s", modifierFlags: .command); _ = panel().map { _ in grantIfAsked() }; sleep(1)
        if t.buttons["はい"].firstMatch.waitForExistence(timeout: 3) { t.buttons["はい"].firstMatch.click() }; sleep(3)	// バックアップの確認
        let mode = ((try? FileManager.default.attributesOfItem(atPath: sh.path))?[.posixPermissions] as? Int) ?? 0
        rec(".sh 打开・保存", "不贴标记、执行位还在", "标记=\(xq(sh) ?? "无")（之前 \(s0 ?? "无")） 权限=\(String(mode, radix: 8)) 内容开头=\(((try? String(contentsOf: sh, encoding: .utf8)) ?? "").prefix(3))", xq(sh) == s0 && mode & 0o111 != 0)
        // 新建文档保存
        t.typeKey("n", modifierFlags: .command); sleep(1)
        t.windows.firstMatch.textViews["editor"].typeText("new")
        let nw = dir.appendingPathComponent("q6-\(id)-new.txt")
        t.typeKey("s", modifierFlags: .command)
        if let sp = panel() {
            sp.typeKey("g", modifierFlags: [.command, .shift]); sleep(1); sp.typeText(dir.path + "\n"); sleep(1)
            let nf0 = sp.textFields["saveAsNameTextField"]; let nf = nf0.waitForExistence(timeout: 5) ? nf0 : sp.textFields.firstMatch
            nf.click(); nf.typeKey("a", modifierFlags: .command); nf.typeText(nw.lastPathComponent + "\n")
        }
        _ = waitFor(timeout: 10) { FileManager.default.fileExists(atPath: nw.path) }; sleep(3)
        rec("新建文档保存", "不带标记", FileManager.default.fileExists(atPath: nw.path) ? (xq(nw) ?? "无") : "没保存", FileManager.default.fileExists(atPath: nw.path) ? xq(nw) == nil : nil, shot: !FileManager.default.fileExists(atPath: nw.path))
        t.typeKey("q", modifierFlags: .command); sleep(2)
        for b in ["保存しない", "削除", "いいえ"] where t.buttons[b].firstMatch.exists { t.buttons[b].firstMatch.click(); break }
        _ = t.wait(for: .notRunning, timeout: 10)
        let all = ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []).sorted()
        rec("退出后", "App 写的文件都没有标记（测试程序自己建的两个文件保持原样）", all.map { "\($0)=\(xq(dir.appendingPathComponent($0)) ?? "无")" }.joined(separator: ", "),
            xq(f) == b0 && xq(sh) == s0 && all.filter { $0 != f.lastPathComponent && $0 != sh.lastPathComponent }.allSatisfy { xq(dir.appendingPathComponent($0)) == nil || (b0 != nil && $0.contains("q6-\(id)_")) })	// 元のファイルに印があるときは、バックアップも同じ印になる
        try? FileManager.default.removeItem(at: dir)
    }

    /// 卡顿：同样的操作在正常文件上做一遍作对照，差值才是 App 的时间
    func testN3b_StallControls() {
        area = "new-卡顿b"
        func ms(_ b: () -> Void) -> Double { let t0 = Date(); b(); return Date().timeIntervalSince(t0) }
        var s = ""; for i in 1...3000 { s += "\(i) 日本語のテキスト、かな漢字まじり。ＡＢＣ全角 abc 半角 \(String(repeating: "表示", count: 10))\n" }
        let u = write("wrongenc-b.txt", s.data(using: .utf8)!)
        _ = openPathLaunch(u)
        // 对照：同编码 UTF-8 で開き直す（不改编码，同样走三层菜单）
        let c1 = ms { _ = menu(["ファイル", "開き直す", "UTF-8で開き直す"]); _ = waitFor(timeout: 20) { self.encodingLabel.contains("UTF-8") }; _ = rowCol }
        let c2 = ms { for _ in 0..<10 { key(XCUIKeyboardKey.pageDown.rawValue) }; _ = rowCol }
        top(); usleep(300_000)
        let e1 = ms { _ = menu(["ファイル", "開き直す", "SJISで開き直す"]); _ = waitFor(timeout: 30) { self.encodingLabel.contains("SJIS") }; _ = rowCol }
        _ = clickButton(["OK", "はい"])
        let e2 = ms { for _ in 0..<10 { key(XCUIKeyboardKey.pageDown.rawValue) }; _ = rowCol }
        rec("SJIS で開き直す vs 对照（同编码开き直し）", "差 2 秒以内", String(format: "错编码 %.2f 秒，对照 %.2f 秒，差 %.2f 秒", e1, c1, e1 - c1), e1 - c1 < 2, shot: true)
        rec("错编码 PageDown×10 vs 对照（正常显示）", "差 2 秒以内", String(format: "错编码 %.2f 秒，对照 %.2f 秒，差 %.2f 秒（\(rowCol)）", e2, c2, e2 - c2), e2 - c2 < 2, shot: true)
        // 键盘：⌥⌘F12（SJISで開き直す 的快捷键）在错编码状态下按一下单键的反应
        let k1 = ms { key(XCUIKeyboardKey.downArrow.rawValue); _ = rowCol }
        rec("错编码时按 ↓ 一下", "1 秒以内", String(format: "%.2f 秒", k1), k1 < 1)
        let back = ms { _ = menu(["ファイル", "開き直す", "UTF-8で開き直す"]); _ = waitFor(timeout: 20) { self.encodingLabel.contains("UTF-8") }; _ = rowCol }
        rec("UTF-8 で開き直す（恢复）vs 对照", "差 2 秒以内", String(format: "恢复 %.2f 秒，对照 %.2f 秒，差 %.2f 秒", back, c1, back - c1), back - c1 < 2)
        quit()
        // 100 万行：切换折返后打字，对照是小文件做同样操作
        let small = write("small-b.txt", "abc\n".data(using: .utf8)!)
        _ = openPathLaunch(small)
        let cw = ms { _ = menu(["設定", "折り返し方法", "右端で折り返す"]); usleep(300_000); editor.typeText("z"); _ = rowCol }
        quit()
        var b = ""; b.reserveCapacity(1_000_000 * 32)
        for i in 1...1_000_000 { b += "line \(i) abcdefghij 日本語テキスト\n" }
        let u3 = write("big1m-b.txt", b.data(using: .utf8)!); b = ""
        _ = openPathLaunch(u3); _ = waitFor(timeout: 60) { self.rowCol.contains("1") }
        let bw = ms { _ = menu(["設定", "折り返し方法", "右端で折り返す"]); usleep(300_000); editor.typeText("z"); _ = rowCol }
        let bz = ms { editor.typeText("y"); _ = rowCol }
        rec("100 万行切换右端折返＋打字 vs 小文件对照", "差 3 秒以内（原版也要重新排 100 万行）", String(format: "100 万行 %.2f 秒，小文件 %.2f 秒，差 %.2f 秒；之后再打 1 字 %.2f 秒", bw, cw, bw - cw, bz), bw - cw < 3 && bz < 1, shot: true)
        quit()
    }
}

extension R6UITests {
    /// ファイル 菜单逐项：保存して閉じる 关掉最后的窗口时 App 结束，点击本身报错使测试中断。从第 7 项接着跑，报错后继续
    func testSweep1c_FileRest() { continueAfterFailure = true; area = "sweep-ファイル-1"; sweep(["ファイル"], from: 8) }
}

extension R6UITests {
    /// 关于窗口：按 App 自己的标识（about・version）读，开发版和安装版各一次
    @discardableResult func aboutCheck(_ t: XCUIApplication, _ label: String, version: String, commit: String) -> String {
        let help = t.menuBars.menuBarItems["ヘルプ"]; help.click()
        help.menuItems["バージョン情報"].click()
        let v = t.staticTexts["version"]
        _ = v.waitForExistence(timeout: 5)
        let text = (v.value as? String) ?? ""
        let about = t.descendants(matching: .any).matching(identifier: "about").firstMatch
        app = t
        rec("\(label) 关于窗口", "Sakura Note Ver. \(version)、ビルド日時、コミット \(commit)", text.replacingOccurrences(of: "\n", with: " / "),
            text.hasPrefix("Sakura Note Ver. \(version)") && text.contains("ビルド: ") && text.contains(commit), shot: true)
        let all = t.staticTexts.allElementsBoundByIndex.compactMap { $0.value as? String } + t.textViews.allElementsBoundByIndex.compactMap { $0.value as? String }
        let old = all.flatMap { $0.components(separatedBy: "\n") }.filter { $0.contains("サクラエディタ") || $0.contains("Sakura Editor") }
        rec("\(label) 关于窗口里的旧名", "只在说明原版・版权的地方", old.joined(separator: " | "), nil)
        _ = about
        t.typeKey(XCUIKeyboardKey.escape.rawValue, modifierFlags: [])
        return text
    }
    func testN1d_About() {
        area = "new-改名b"
        launch(newHome: true)
        aboutCheck(app, "开发版", version: R6Expect.version, commit: R6Expect.devCommit)
        quit()
        // 安装在 /Applications 的是用户自己用的：只有明确给了 SAKURA_TEST_INSTALLED=1 时才启动它
        guard ProcessInfo.processInfo.environment["SAKURA_TEST_INSTALLED"] == "1" else { rec("安装版的关于窗口", "不测（不碰用户自己用的 App）", "跳过", nil); return }
        let t = XCUIApplication(url: URL(fileURLWithPath: "/Applications/Sakura Note.app"))
        t.launchArguments = ["-SakuraUITesting", "YES", "-ApplePersistenceIgnoreState", "YES", "-AppleLanguages", "(ja)", "-SakuraUITestingHome", "r6inst-\(UUID().uuidString.prefix(6))"]
        t.launch(); app = t
        _ = t.textViews["editor"].waitForExistence(timeout: 10)
        let v = aboutCheck(t, "安装版（/Applications）", version: R6Expect.installedVersion, commit: R6Expect.installedCommit)
        rec("安装版构建日期", "\(R6Expect.installedBuildDate)（/Applications 的 Info.plist 的 SakuraBuildDate，本地时间）", v.components(separatedBy: "\n").first { $0.hasPrefix("ビルド") } ?? "?", v.contains(R6Expect.installedBuildDate))
        t.terminate()
    }
}

extension R6UITests {
    /// ファイル > 保存して閉じる・閉じる・グループを閉じる：先开一个 (無題) 窗口，App 不会因最后一个窗口关掉而结束，看关的是哪个
    func testSweep1d_FileClose() {
        area = "sweep-ファイル-閉じる"
        for item in ["保存して閉じる", "閉じる", "グループを閉じる"] {
            setState("modified")
            key("n", .command); usleep(800_000)
            let w = documentWindow("sweep4.cpp"); if w.exists { w.click() }
            let before = app.windows.allElementsBoundByIndex.map(\.title)
            let clicked = menu(["ファイル", item]); sleep(2)
            var dlg = ""
            if let d = [app.sheets.firstMatch, app.dialogs.firstMatch].first(where: { $0.exists }) {
                dlg = "；对话框：" + d.staticTexts.allElementsBoundByIndex.compactMap { $0.value as? String }.prefix(2).joined(separator: "/")
                _ = shot("close-\(item)-dialog", d)
                esc(); sleep(1)
            }
            let after = app.state == .runningForeground ? app.windows.allElementsBoundByIndex.map(\.title) : ["<App 结束>"]
            let saved = (try? String(contentsOf: Self.dir.appendingPathComponent("files/sweep4.cpp"), encoding: .utf8))?.contains("y") ?? false
            rec("ファイル > \(item)（另有一个无题窗口）", item == "保存して閉じる" ? "保存后关掉 sweep4.cpp，无题窗口留下" : "问是否保存（或关掉），无题窗口留下",
                "点了=\(clicked) 之前=\(before) 之后=\(after)\(dlg) 文件已保存=\(saved)", nil, shot: true)
            if app.state == .runningForeground { app.terminate() }
        }
    }
}

/// 关于窗口的预期值：run-full-retest.sh 从仓库（开发版）和 /Applications 的 Info.plist（安装版）读出来传进来
enum R6Expect {
    static let env = ProcessInfo.processInfo.environment
    static var version: String { env["SAKURA_EXPECT_VERSION"] ?? "?" }
    static var devCommit: String { env["SAKURA_EXPECT_DEV_COMMIT"] ?? "?" }
    static var installedVersion: String { env["SAKURA_EXPECT_INSTALLED_VERSION"] ?? "?" }
    static var installedCommit: String { env["SAKURA_EXPECT_INSTALLED_COMMIT"] ?? "?" }
    static var installedBuildDate: String { env["SAKURA_EXPECT_INSTALLED_BUILD_DATE"] ?? "?" }
}
