
// MARK: - 第 6 次：新增检查点（改名・隔离标记・卡顿・问题 28–30 回归）
extension R6UITests {
    func xq(_ u: URL) -> String? {
        let n = getxattr(u.path, "com.apple.quarantine", nil, 0, 0, XATTR_NOFOLLOW)
        guard n >= 0 else { return nil }
        var b = [UInt8](repeating: 0, count: n)
        let r = getxattr(u.path, "com.apple.quarantine", &b, n, 0, XATTR_NOFOLLOW)
        return r >= 0 ? String(decoding: b.prefix(r), as: UTF8.self) : nil
    }

    /// 改名：菜单・窗口・关于・对话框标题里的名字
    func testN1_RenameNames() {
        area = "new-改名"
        launch(newHome: true)
        let bar = app.menuBars.firstMatch.children(matching: .menuBarItem).allElementsBoundByIndex.map { $0.title }
        rec("App 菜单名", "Sakura Note", bar.first(where: { $0 != "Apple" }) ?? "?", bar.contains("Sakura Note"))
        // 全部菜单（含子菜单）里含旧名的项目
        var olds: [String] = []
        var all: [(path: [String], enabled: Bool, sub: Bool)] = []
        for t in bar where t != "Apple" && !t.isEmpty {
            let top = app.menuBars.menuBarItems[t]; top.click(); usleep(300_000)
            walk(top, [t], &all); closeMenu(top); esc(); usleep(200_000)
        }
        for e in all {
            let p = e.path.joined(separator: " > ")
            if p.contains("Sakura Editor") || p.contains("サクラエディタ") || p.contains("樱花编辑器") { olds.append(p) }
        }
        // PR 163 起菜单里不应再有旧名（「サクラエディタの全終了」→「Sakura Note の全終了」，帮助菜单是「Sakura Note ヘルプ」）
        rec("菜单里含旧名的项目（\(all.count) 项中）", "无", olds.isEmpty ? "无" : olds.joined(separator: " | "), olds.isEmpty, shot: false)
        let appMenu = bar.first(where: { $0 != "Apple" }) ?? "Sakura Note"
        let names = all.filter { $0.path.first == appMenu }.map { $0.path.joined(separator: " > ") }
        rec("App 菜单的项目", "「Sakura Note について」「Sakura Note を隠す」「Sakura Note を終了」", names.joined(separator: " | "),
            names.contains { $0.hasSuffix("Sakura Note について") } && names.contains { $0.hasSuffix("Sakura Note を終了") })
        rec("窗口标题", "无题 – …（不含旧名）", window.title, !window.title.contains("Sakura Editor") && !window.title.contains("サクラエディタ"), shot: true)
        // 关于窗口
        _ = menu([appMenu, "Sakura Note について"])
        sleep(1)
        let about = app.windows.allElementsBoundByIndex.first { w in
            w.staticTexts.allElementsBoundByIndex.contains { (($0.value as? String) ?? "").contains("Ver.") } } ?? app.windows.firstMatch
        let texts = about.staticTexts.allElementsBoundByIndex.compactMap { $0.value as? String }.filter { !$0.isEmpty }
        let joined = texts.joined(separator: " / ")
        rec("关于窗口第一行", "Sakura Note Ver. \(R6Expect.version) …", texts.first ?? "?", (texts.first ?? "").hasPrefix("Sakura Note Ver. \(R6Expect.version)"), shot: true)
        rec("关于窗口有构建日期和提交", "构建：…  提交 …", joined.prefix(400).description, joined.contains("20") && (joined.contains("构建") || joined.contains("ビルド") || joined.contains("Build")))
        rec("关于窗口标题", "不含旧名", about.title, !about.title.contains("Sakura Editor"))
        rec("关于窗口里的旧名", "只在说明原版的地方", texts.filter { $0.contains("サクラエディタ") || $0.contains("Sakura Editor") }.joined(separator: " | "), nil)
        key("w", .command); usleep(400_000)
        // 文字コード框的标题
        editor.click(); editor.typeText("a"); key(XCUIKeyboardKey.leftArrow.rawValue)
        let cc = app.staticTexts["statusBar.charCode"].firstMatch
        if cc.exists { cc.doubleClick(); sleep(1)
            let d = app.dialogs.firstMatch.exists ? app.dialogs.firstMatch : app.sheets.firstMatch
            let t = d.staticTexts.allElementsBoundByIndex.compactMap { $0.value as? String }.first ?? "?"
            rec("文字コード框的标题", "Sakura Note", t, t == "Sakura Note", shot: true)
            _ = clickButton(["OK"]); usleep(300_000)
        } else { rec("文字コード框的标题", "Sakura Note", "状态栏没有文字コード", false) }
        // 关闭修改过的无题文档的确认框
        key("w", .command); sleep(1)
        let m = message() ?? "（没有确认框）"
        let d = app.sheets.firstMatch.exists ? app.sheets.firstMatch : app.dialogs.firstMatch
        let title = d.exists ? d.staticTexts.allElementsBoundByIndex.compactMap { $0.value as? String }.first ?? "" : ""
        rec("保存确认框", "不含旧名", m, !m.contains("Sakura Editor") && !m.contains("サクラエディタ"), shot: true)
        _ = title
        _ = clickButton(["キャンセル"]); usleep(300_000)
        // ヘルプ菜单的 App 名项目
        _ = menu(["ヘルプ", "Sakura Note ヘルプ"]); sleep(1)
        rec("ヘルプ > Sakura Note ヘルプ", "打开帮助窗口", app.windows.allElementsBoundByIndex.map { $0.title }.joined(separator: " | "), nil, shot: true)
    }

    /// 改名（PR 163）：「すべて初期設定に戻す」的确认框（日・英・中）用新名，不含旧名；
    /// 全般页的「…の全終了で…確認」勾选框也用新名
    func testN1e_RenameDialogs() {
        area = "new-改名c"
        for (lang, confirmTitle) in [("ja", "初期設定に戻して再起動"), ("en", "Restore Defaults and Restart"), ("zh-Hans", "恢复默认并重新启动")] {
            app?.terminate()
            app = XCUIApplication()
            app.launchArguments = ["-SakuraUITesting", "YES", "-ApplePersistenceIgnoreState", "YES", "-AppleLanguages", "(\(lang))", "-SakuraUITestingHome", "r6name-\(lang)-\(UUID().uuidString.prefix(4))"]
            app.launch(); _ = editor.waitForExistence(timeout: 10); editor.click()
            key(",", .command)
            let w = app.windows["CommonSettings"]; _ = w.waitForExistence(timeout: 5)
            if lang == "ja" {
                let cb = w.checkBoxes["IDC_CHECK_EXITCONFIRM"].firstMatch
                let labels = cb.exists ? [cb.title.isEmpty ? cb.label : cb.title] : w.checkBoxes.allElementsBoundByIndex.map { $0.title }.filter { $0.contains("全終了") }
                rec("全般 的全終了勾选框", "「Sakura Note の全終了…」，不含旧名", labels.joined(separator: " | "),
                    !labels.isEmpty && labels.allSatisfy { $0.contains("Sakura Note") && !$0.contains("サクラエディタ") })
            }
            w.buttons["CommonSettingsResetAll"].click()
            let cf = app.buttons[confirmTitle].firstMatch
            _ = cf.waitForExistence(timeout: 5)
            let texts = alertTexts().joined(separator: " ¶ ")
            let old = ["サクラエディタ", "Sakura Editor", "樱花编辑器"].filter { texts.contains($0) }
            // 截图里有个人路径（备份位置），只记文字不截图
            rec("\(lang) すべて初期設定に戻す 确认框", "说明里是 Sakura Note，没有旧名", old.isEmpty ? "有 Sakura Note=\(texts.contains("Sakura Note"))" : "旧名：\(old.joined(separator: ","))",
                cf.exists && texts.contains("Sakura Note") && old.isEmpty)
            esc(); sleep(1)
            app.terminate()
        }
    }

    /// #161/#162：大文件、长行、用错编码重新打开不卡
    func testN3_NoStalls() {
        area = "new-卡顿"
        // 1. 用错编码重新打开：UTF-8 的日文 3000 行 → SJIS で開き直す（不能解码的字节很多）
        var s = ""; for i in 1...3000 { s += "\(i) 日本語のテキスト、かな漢字まじり。ＡＢＣ全角 abc 半角 \(String(repeating: "表示", count: 10))\n" }
        let u = write("wrongenc.txt", s.data(using: .utf8)!)
        let w = openPathLaunch(u)
        rec("打开 UTF-8 日文 3000 行", "能打开", "窗口=\(w.exists) 编码=\(encodingLabel)", w.exists)
        var t0 = Date()
        let ok = menu(["ファイル", "開き直す", "SJISで開き直す"])
        if !ok { _ = menu(["ファイル", "SJISで開き直す"]) }
        _ = waitFor(timeout: 30) { self.encodingLabel.contains("SJIS") || self.encodingLabel.contains("Shift") }
        _ = clickButton(["OK", "はい"])
        var dt = Date().timeIntervalSince(t0)
        rec("SJIS で開き直す（含测试开销）", "5 秒内完成、能操作", "\(encodingLabel) \(String(format: "%.2f", dt)) 秒", dt < 5, shot: true)
        t0 = Date()
        for _ in 0..<10 { key(XCUIKeyboardKey.pageDown.rawValue) }
        _ = rowCol
        dt = Date().timeIntervalSince(t0)
        rec("错编码时 PageDown ×10", "不卡（3 秒内）", "\(rowCol) \(String(format: "%.2f", dt)) 秒", dt < 3, shot: true)
        t0 = Date(); key(XCUIKeyboardKey.downArrow.rawValue, .command); _ = waitFor(timeout: 20) { self.rowCol.contains("3001") }
        dt = Date().timeIntervalSince(t0)
        rec("错编码时 ⌘↓ 到末尾", "3 秒内", "\(rowCol) \(String(format: "%.2f", dt)) 秒", dt < 3)
        t0 = Date(); _ = menu(["ファイル", "開き直す", "UTF-8で開き直す"]); _ = waitFor(timeout: 20) { self.encodingLabel.contains("UTF-8") }
        dt = Date().timeIntervalSince(t0)
        rec("UTF-8 で開き直す（恢复）", "5 秒内", "\(encodingLabel) \(String(format: "%.2f", dt)) 秒", dt < 5, shot: true)
        // 2. 200 万字的一行：打字、开检索对话框
        let long = String(repeating: "abcdefghij", count: 200_000) + "\n"
        let u2 = write("longline.txt", long.data(using: .utf8)!)
        t0 = Date(); let w2 = openPathLaunch(u2); dt = Date().timeIntervalSince(t0)
        rec("打开 200 万字一行（含启动）", "能打开", "窗口=\(w2.exists) \(String(format: "%.1f", dt)) 秒", w2.exists)
        key(XCUIKeyboardKey.end.rawValue, .command); usleep(500_000)
        t0 = Date(); editor.typeText("XYZ"); _ = rowCol; dt = Date().timeIntervalSince(t0)
        rec("长行末尾打字 3 字", "不卡（2 秒内）", "\(rowCol) \(String(format: "%.2f", dt)) 秒", dt < 2)
        key("a", .command); t0 = Date(); key("f", .command)
        let fd = app.comboBoxes.firstMatch; _ = fd.waitForExistence(timeout: 15); dt = Date().timeIntervalSince(t0)
        rec("全选 200 万字后打开検索", "3 秒内出对话框", "\(fd.exists) \(String(format: "%.2f", dt)) 秒", fd.exists && dt < 3, shot: true)
        esc(); usleep(400_000)
        // 3. 大文件 100 万行
        var b = ""; b.reserveCapacity(1_000_000 * 32)
        for i in 1...1_000_000 { b += "line \(i) abcdefghij 日本語テキスト\n" }
        let u3 = write("big1m.txt", b.data(using: .utf8)!); b = ""
        t0 = Date(); let w3 = openPathLaunch(u3); _ = waitFor(timeout: 60) { self.rowCol.contains("1") }; dt = Date().timeIntervalSince(t0)
        rec("打开 100 万行（约 37MB，含启动）", "能打开", "窗口=\(w3.exists) \(String(format: "%.1f", dt)) 秒", w3.exists)
        t0 = Date(); key(XCUIKeyboardKey.downArrow.rawValue, .command); _ = waitFor(timeout: 30) { self.rowCol.contains("1000001") }; dt = Date().timeIntervalSince(t0)
        rec("100 万行 ⌘↓ 到末尾", "3 秒内", "\(rowCol) \(String(format: "%.2f", dt)) 秒", dt < 3, shot: true)
        t0 = Date(); _ = menu(["設定", "折り返し方法", "右端で折り返す"]); usleep(300_000); editor.typeText("z"); _ = rowCol; dt = Date().timeIntervalSince(t0)
        rec("100 万行切换折返后立刻打字", "不卡（5 秒内）", "\(String(format: "%.2f", dt)) 秒", dt < 5)
        quit()
    }

    /// 问题 28–30（第 5 次的 3 项）回归：用真实操作截图
    func testN4_Retest5Regression() {
        area = "new-回归28-30"
        let u = write("r6reg.txt", "line1\nline2\nline3\n".data(using: .utf8)!)
        launch(newHome: true)
        _ = openViaPanel(u)
        let fm = app.menuBars.menuBarItems["ファイル"]; fm.click(); usleep(400_000)
        let rf = fm.menus.firstMatch.children(matching: .menuItem)["最近使ったファイル"]
        let rd = fm.menus.firstMatch.children(matching: .menuItem)["最近使ったフォルダー"]
        let e1 = rf.isEnabled, e2 = rd.isEnabled
        rf.hover(); usleep(500_000)
        let sub = rf.menus.firstMatch.menuItems.allElementsBoundByIndex.map { $0.title }
        rec("28 空历史→打开文件后最近使ったファイル/フォルダー", "都可用，子菜单有 r6reg.txt", "ファイル=\(e1) フォルダー=\(e2) 子菜单=\(sub.prefix(3))", e1 && e2 && sub.contains { $0.contains("r6reg.txt") }, shot: true)
        closeMenu(fm); esc()
        // 29 横向滚动后切换到右端折返 → 回左端
        editor.click(); key(XCUIKeyboardKey.downArrow.rawValue, .command)
        editor.typeText(String(repeating: "x", count: 300)); usleep(500_000)
        _ = menu(["設定", "折り返し方法", "右端で折り返す"]); sleep(1)
        let ln = app.staticTexts.matching(NSPredicate(format: "identifier BEGINSWITH 'lineNumber'")).count
        rec("29 横滚后右端折返", "回到左端，行号看得见", "rowCol=\(rowCol) 行号元素=\(ln)", nil, shot: true)
        _ = menu(["設定", "折り返し方法", "折り返さない"])
        // 30 文字コード框对齐（看截图）
        top()
        let cc = app.staticTexts["statusBar.charCode"].firstMatch
        if cc.exists { cc.doubleClick(); sleep(1)
            let tx = app.staticTexts["codeBox.text"].firstMatch
            let v = tx.value as? String ?? ""
            rec("30 文字コード框对齐", "值在同一列（每行一个 Tab）", v.replacingOccurrences(of: "\n", with: " / "), tx.exists && !v.contains("\t\t") && v.contains("JIS:\t"), shot: true)
            _ = clickButton(["OK"])
        }
        quit()
    }
}
