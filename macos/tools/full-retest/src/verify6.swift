
// ===== 第 6 次（run11）：待核实项的复现 =====
extension R6UITests {
    /// 自动保存（备份关：测试文件夹在测试 Runner 的容器里，App 不能在那里新建 .bak；第 5 次的 Sys05c）
    func testV1_AutoSaveOnly() {
        area = "verify-自动保存"
        let u = write("auto6.txt", "a\n".data(using: .utf8)!)
        launch(newHome: true)
        let w = openSettings("CommonSettings")
        w.staticTexts["CommonSettingsPage_ファイル"].click(); usleep(400_000)
        let cb = w.checkBoxes["IDC_CHECK_AUTOSAVE"]
        rec("自動的に保存する 勾选框", "存在", "存在=\(cb.exists) 值=\(cb.value ?? "?")", cb.exists)
        toggle(cb, to: true)
        let iv = w.textFields["IDC_EDIT_AUTOBACKUP_INTERVAL"]
        if iv.exists && iv.isEnabled { iv.doubleClick(); iv.typeKey("a", modifierFlags: .command); iv.typeText("1") }
        _ = shot("verify-autosave-settings", w)
        w.staticTexts["CommonSettingsPage_バックアップ"].click(); usleep(400_000)
        toggle(w.checkBoxes["IDC_CHECK_BACKUP"], to: false)
        w.buttons["CommonSettingsOK"].click(); usleep(500_000)
        guard openViaPanel(u) else { rec("打开 auto6.txt", "打开", "没打开", false); return }
        let e = documentWindow("auto6.txt").textViews["editor"]; e.click(); e.typeText("auto")
        let t0 = Date()
        let saved = waitFor(timeout: 100) { (try? String(contentsOf: u, encoding: .utf8))?.contains("auto") == true }
        let secs = Int(Date().timeIntervalSince(t0))
        rec("自動的に保存する（1 分、备份关）", "约 60〜90 秒内自动保存、标题不再有（更新）", "\(saved ? "已保存" : "未保存") \(secs) 秒 内容=\((try? String(contentsOf: u, encoding: .utf8)) ?? "?") 标题=\(documentWindow("auto6.txt").title)", saved, shot: true)
        app.terminate()
    }

    /// 重启后从 最近使ったファイル 打开（菜单项用完整标题点，等久一点）
    func testV2_RecentAfterRestart() {
        area = "verify-最近文件"
        let a = write("recentV.txt", "VVV\n".data(using: .utf8)!)
        launch(newHome: true)
        let h = home
        let ok = openViaPanel(a)
        rec("打开 recentV.txt", "打开", "\(ok)", ok)
        quit()
        home = h
        launch()
        let r = recentFiles()
        rec("重启后 最近使ったファイル", "有 recentV.txt", "\(r)", r.contains { $0.contains("recentV.txt") })
        guard let t = r.first(where: { $0.contains("recentV.txt") }) else { app.terminate(); return }
        let clicked = menu(["ファイル", "最近使ったファイル", t])
        let w = documentWindow("recentV.txt")
        let opened = w.waitForExistence(timeout: 8)
        let msg = app.dialogs.firstMatch.exists ? app.dialogs.firstMatch.staticTexts.allElementsBoundByIndex.compactMap { $0.value as? String }.joined(separator: " ") : ""
        rec("重启后点 最近使ったファイル 的 recentV.txt", "打开，内容 VVV", "点了=\(clicked) 打开=\(opened) 文本=\(String(text.prefix(10))) 窗口=\(app.windows.allElementsBoundByIndex.map(\.title)) 消息=\(msg)", opened && text.hasPrefix("VVV"), shot: true)
        app.terminate()
    }

    /// 範囲選択開始 是开关（原版 Command_BEGIN_SELECT：m_bSelectingLock を反転）
    func testV3_BeginSelToggle() {
        area = "verify-範囲選択開始"
        launch(newHome: true)
        editor.typeText("abcdef\nghijkl\nmnopqr\n"); top()
        _ = menu(["編集", "矩形選択", "矩形範囲選択開始"]); usleep(400_000)
        for _ in 0..<3 { key(XCUIKeyboardKey.rightArrow.rawValue) }
        key(XCUIKeyboardKey.downArrow.rawValue); usleep(300_000)
        rec("1 矩形範囲選択開始 → →→→↓", "矩形选择扩展（锁定）", "大文字可用=\(menuEnabled(["変換", "大文字"]).map { "\($0)" } ?? "?") 光标 \(rowCol)", nil)
        top()
        _ = menu(["編集", "選択", "範囲選択開始"]); usleep(400_000)
        for _ in 0..<3 { key(XCUIKeyboardKey.rightArrow.rawValue) }
        let en2 = menuEnabled(["変換", "大文字"])
        rec("2 接着 範囲選択開始 → →→→（第 6 次 V1b 的状态）", "原版：锁已开着，所以这次是解除锁定，→ 不扩展选择（大文字 灰）", "大文字可用=\(en2.map { "\($0)" } ?? "?") 光标 \(rowCol)", en2 == false, shot: true)
        _ = menu(["編集", "選択", "範囲選択開始"]); usleep(400_000)
        for _ in 0..<3 { key(XCUIKeyboardKey.rightArrow.rawValue) }
        let en3 = menuEnabled(["変換", "大文字"])
        rec("3 再按一次 範囲選択開始 → →→→", "锁定，→ 扩展选择（大文字 可用）", "大文字可用=\(en3.map { "\($0)" } ?? "?") 光标 \(rowCol)", en3 == true, shot: true)
        app.terminate()
    }
}
