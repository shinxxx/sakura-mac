
extension R6UITests {
    /// 第 6 次「未测」的 3 个タブバー设定：先勾タブバーを表示，再切换 → OK → 再开确认，看编辑窗口的标签
    func testV5_TabBarRemaining() {
        continueAfterFailure = true
        area = "verify-タブバー"
        home = "v5-\(UUID().uuidString.prefix(6))"
        launch()
        func page() -> XCUIElement {
            let w = openSettings("CommonSettings")
            w.staticTexts["CommonSettingsPage_タブバー"].firstMatch.click(); usleep(600_000)
            return w
        }
        func val(_ e: XCUIElement) -> String { e.exists ? "\(e.value ?? "")" : "无" }
        app.typeKey("n", modifierFlags: .command); sleep(1)
        var w = page()
        let main = w.checkBoxes["IDC_CHECK_DispTabWnd"].firstMatch
        let m0 = val(main)
        if m0 == "0" { main.click(); usleep(400_000) }
        let ids = ["IDC_CHECK_DispTabIcon", "IDC_CHECK_SameTabWidth", "IDC_CHECK_TAB_MULTILINE"]
        var before: [String: String] = [:], en: [String: Bool] = [:]
        for id in ids { let c = w.checkBoxes[id].firstMatch; before[id] = val(c); en[id] = c.isEnabled; if c.isEnabled { c.click(); usleep(300_000) } }
        _ = shot("verify-タブバー-1-切换后", w)
        w.buttons["CommonSettingsOK"].click(); sleep(1)
        _ = shot("verify-タブバー-2-编辑窗口")
        w = page()
        for id in ids {
            let v = val(w.checkBoxes[id].firstMatch)
            _ = rec("共通設定 タブバー \(id)", "勾上タブバーを表示后可用；切换 → OK 后再开保留", "タブバー=\(m0)→1 可用=\(en[id] ?? false) 前=\(before[id] ?? "") 再开=\(v)", (en[id] ?? false) && v != before[id], shot: false)
        }
        _ = shot("verify-タブバー-3-再开")
        w.buttons["CommonSettingsOK"].click(); usleep(500_000)
        app.terminate()
    }
}
