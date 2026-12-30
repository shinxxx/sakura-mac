// ===== 第 8 次全面测试：以前没有真正改过的 89 个设定，从设定画面改、核对存住、再看是不是真的起作用 =====
extension R6UITests {
    private func again8(_ files: [URL] = []) { app.terminate(); launch(); for u in files { _ = openViaPanel(u); usleep(300_000) }; if !files.isEmpty { app.windows.firstMatch.textViews["editor"].firstMatch.click() } }
    private func any8(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }
    private func btn8(_ w: XCUIElement, _ id: String) -> Bool { let b = w.buttons[id].firstMatch; guard b.exists, b.isEnabled else { return false }; b.click(); usleep(400_000); return true }

    /// 全般（光标的形）・ウィンドウ（ファンクションキー的位置和组、タイトルバー）
    func testE01_Window() {
        area = "e01-全般・ウィンドウ"
        let a = write("e8a.txt", Data(Self.wide.utf8)); launch(newHome: true); _ = openViaPanel(a); editor.click()
        for (id, n) in [("IDC_RADIO_CARETTYPE1", "DOS 風"), ("IDC_RADIO_CARETTYPE0", "Windows 風")] { set8("CommonSettings", "全般", [(id, "on")], n); editor.click(); goLine(2); usleep(300_000); rec("カーソルの形 \(n)", "看图：形状跟着变", shot("e01-\(id)"), nil) }
        set8("CommonSettings", "ウィンドウ", [("IDC_CHECK_DispFUNCKEYWND", "on"), ("IDC_RADIO_FUNCKEYWND_PLACE1", "on"), ("IDC_EDIT_FUNCKEYWND_GROUPNUM", "3")], "ファンクションキー上・3")
        func fk() -> String { let b = any8("functionKeyBar"), e = app.scrollViews["editorPane"].firstMatch; let x = (1...12).map { app.buttons["functionKey.F\($0)"].firstMatch }.filter(\.exists).map(\.frame); let gaps = zip(x, x.dropFirst()).enumerated().filter { $0.element.1.minX - $0.element.0.maxX > 6 }.map { $0.offset + 1 }
            return "有=\(b.exists) 在编辑区\(b.exists && b.frame.minY < e.frame.minY ? "上面" : "下面") 按钮=\(x.count) 空隙在第 \(gaps) 个后面" }
        let f1 = fk(); again8([a]); let f2 = fk(); rec("ファンクションキー：上、3 个一组", "在编辑区上面，每 3 个有空隙", "马上=\(f1) 重启后=\(f2)", [f1, f2].allSatisfy { $0.hasPrefix("有=true") && $0.contains("上面") && $0.contains("[3, 6, 9]") }, shot: true)
        set8("CommonSettings", "ウィンドウ", [("IDC_RADIO_FUNCKEYWND_PLACE2", "on"), ("IDC_EDIT_FUNCKEYWND_GROUPNUM", "4")], "ファンクションキー下・4"); again8([a]); let f3 = fk(); rec("ファンクションキー：下、4 个一组", "在编辑区下面，每 4 个有空隙", f3, f3.hasPrefix("有=true") && f3.contains("下面") && f3.contains("[4, 8]"), shot: true)
        set8("CommonSettings", "ウィンドウ", [("IDC_WINCAPTION_ACTIVE", "MYTITLE $f"), ("IDC_WINCAPTION_INACTIVE", "INACT $f")], "タイトルバー"); let t1 = titles; again8([a]); rec("S133 タイトルバーの書式", "标题变成「MYTITLE e8a.txt」（原版 CEditWnd.cpp:322）", "马上=\(t1) 重启后=\(titles)", titles.contains { $0.contains("MYTITLE") }, shot: true); app.terminate()
    }

    /// タブバー：11 项（标签的位置和宽度从截图看，名字用 ▼ 的菜单看）
    func testE02_TabBar() {
        area = "e02-タブバー"
        let f = ["banana", "apple-very-long-file-name-for-tab-width", "cherry"].map { write("e8-\($0).txt", Data("\($0)\n".utf8)) }
        func info() -> String { let b = any8("tabBar"), e = app.scrollViews["editorPane"].firstMatch; guard b.exists else { return "没有标签栏" }; return "标签=\(tabList8()) 标签栏=\(b.frame.integral) 编辑区=\(e.frame.integral)" }
        launch(newHome: true); set8("CommonSettings", "タブバー", [("IDC_CHECK_DispTabWnd", "on"), ("IDC_CHECK_DispTabWndMultiWin", "on")], "打开标签栏・合成一个窗口"); again8(f); let l0 = tabList8(); rec("タブバー：打开、一个窗口", "3 个标签 1 个窗口", "\(info()) 窗口=\(titles.count)", l0.count == 3 && titles.count == 1, shot: true)
        for (ids, n, exp) in [([("IDC_CHECK_SameTabWidth", "on")], "等幅", "宽度都一样（看图）"), ([("IDC_CHECK_SameTabWidth", "off"), ("IDC_CHECK_DispTabIcon", "on")], "アイコン", "标签上有图标（看图）"), ([("IDC_CHECK_DispTabIcon", "off"), ("IDC_CHECK_DispTabClose", "常に表示")], "閉じるボタン 常に", "每个标签有关闭按钮（看图）"), ([("IDC_CHECK_DispTabClose", "自動表示")], "閉じるボタン 自動", "鼠标移上去才有（看图）"), ([("IDC_COMBO_TAB_POSITION", "下")], "位置 下", "标签栏在编辑区下面")] as [([(String, String)], String, String)] {
            set8("CommonSettings", "タブバー", ids, n); again8(f); let e = app.scrollViews["editorPane"].firstMatch.frame, b = any8("tabBar").frame
            let ok: Bool? = n == "位置 下" ? b.minY > e.maxY - 5 : nil	// 左・右は原版でも選べない（CPropComTab.cpp:59 の #if 0）
            if n == "閉じるボタン 自動" { any8("tabBar").coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 20, dy: 12)).hover(); usleep(200_000); any8("tabBar").coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 24, dy: 12)).hover(); usleep(600_000) }	// 1 回だけの hover() では「入った」しか届かない
            rec("タブバー：\(n)", exp, info(), ok, shot: true)
        }
        set8("CommonSettings", "タブバー", [("IDC_COMBO_TAB_POSITION", "上"), ("IDC_CHECK_DispTabClose", "なし"), ("IDC_TABWND_CAPTION", "TAB:$f"), ("IDC_CHECK_ChgWndByWheel", "on"), ("IDC_CHECK_SortTabList", "on")], "タイトル・ホイール・並べ替え"); again8(f); let names = tabList8()
        rec("S134 タブのタイトルの書式", "标签显示「TAB:e8-….txt」（原版 CEditWnd.cpp:325；看图）", "▼ 的一覧=\(names)", names.contains { $0.contains("TAB:") }, shot: true)
        let k = names.map { $0.components(separatedBy: "e8-").last ?? "" }; rec("タブ一覧をソート＝开", "按名字排序 apple→banana→cherry", "\(k)", k == k.sorted() && k.count == 3)
        let t0 = text; any8("tabBar").scroll(byDeltaX: 0, deltaY: -40); usleep(800_000); rec("ホイールで切り替え", "换到别的标签", "\(t0.prefix(6))→\(text.prefix(6))", text != t0, shot: true)
        set8("CommonSettings", "タブバー", [("IDC_CHECK_SortTabList", "off"), ("IDC_CHECK_ChgWndByWheel", "off")], "並べ替え・ホイール＝关"); again8(f); let k2 = tabList8().map { $0.components(separatedBy: "e8-").last ?? "" }; rec("タブ一覧をソート＝关", "按标签的顺序 banana→apple→cherry", "\(k2)", k2.first?.hasPrefix("banana") == true)
        let t1 = text; any8("tabBar").scroll(byDeltaX: 0, deltaY: -40); usleep(800_000); rec("ホイールで切り替え＝关", "不换", "\(t1.prefix(6))→\(text.prefix(6))", text == t1); app.terminate()
    }
    func testE02b_TabClose() {
        area = "e02-タブバー"
        let f = write("e8-single.txt", Data("single\n".utf8))
        launch(newHome: true); set8("CommonSettings", "タブバー", [("IDC_CHECK_DispTabWnd", "on"), ("IDC_CHECK_DispTabWndMultiWin", "on"), ("IDC_CHECK_TAB_MULTILINE", "on"), ("IDC_CHECK_CloseOneWin", "on"), ("IDC_CHECK_RetainEmptyWindow", "off"), ("IDC_CHECK_OpenNewWin", "on")], "多段・閉じる・空・外部")
        let many = (1...9).map { write("e8-multi-line-tab-number-\($0).txt", Data("m\($0)\n".utf8)) }; again8(many); let h = any8("tabBar").frame.height; rec("タブバー：多段", "放不下时变成几行（一行大约 24 点）", "高=\(h) 标签=\(tabList8().count)", h > 40, shot: true)
        let n0 = tabList8().count; editor.click(); app.windows.firstMatch.buttons[XCUIIdentifierCloseWindow].click(); let gone = app.wait(for: .notRunning, timeout: 3); let n1 = gone ? 0 : tabList8().count; rec("ウィンドウの閉じるボタンは現在のファイルのみ閉じる", "只少一个标签", gone ? "App 退出" : "标签 \(n0)→\(n1)", !gone && n1 == n0 - 1, shot: !gone)
        if !gone { let w0 = titles.count; _ = openWithFinder8(f); sleep(2); rec("外部から開くとき新しいウィンドウ", "在新窗口打开", "窗口 \(w0)→\(titles.count) \(titles)", titles.count > w0, shot: true) }
        app.terminate(); launch(); _ = openViaPanel(f); editor.click(); key("w", .command); let g = app.wait(for: .notRunning, timeout: 4); rec("最後のファイルを閉じたとき(無題)を残す＝关", "窗口关掉、App 退出", g ? "App 退出" : "\(titles)", g); app.terminate()
        launch(); set8("CommonSettings", "タブバー", [("IDC_CHECK_RetainEmptyWindow", "on")], "(無題)を残す＝开"); again8([f]); key("w", .command); let g2 = app.wait(for: .notRunning, timeout: 4); rec("最後のファイルを閉じたとき(無題)を残す＝开", "留下(無題)", g2 ? "App 退出" : "\(titles)", !g2, shot: !g2); app.terminate()
    }

    /// 編集・ファイル
    func testE03_EditFile() {
        area = "e03-編集・ファイル"
        let a = write("e8b.txt", Data(Self.wide.utf8)), dir = Self.dir.appendingPathComponent("files/e8dir"); try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true); try? Data("in dir\n".utf8).write(to: dir.appendingPathComponent("in-e8dir.txt"))
        launch(newHome: true); set8("CommonSettings", "編集", [("IDC_CHECK_DROPSOURCE", "off"), ("IDC_RADIO_SELDIR", "on"), ("IDC_EDIT_FILEOPENDIR", dir.path)], "OLE・初期フォルダー"); again8([a]); let g = grid(); at(g, 1, 9).doubleClick(); usleep(500_000); let b = text; at(g, 1, 9).click(forDuration: 0.6, thenDragTo: at(g, 2, 1)); usleep(700_000)
        rec("ドラッグ元にする＝关", "选中的文字不能拖走（内容不变）", b == text ? "内容不变 选中=\(copied().prefix(30))" : "内容变了", b == text, shot: true)
        editor.click(); key("o", .command); sleep(2); let p = [app.windows["open-panel"].firstMatch, app.dialogs.firstMatch, app.sheets.firstMatch].first { $0.exists }; let pop = p?.popUpButtons.allElementsBoundByIndex.compactMap { $0.value as? String } ?? []; let inside = NSPredicate(format: "value CONTAINS 'in-e8dir' OR title CONTAINS 'in-e8dir'"), has = p.map { p in [p.staticTexts, p.textFields].contains { $0.matching(inside).firstMatch.exists } } ?? false
        // 編集中のファイルがあるときは、設定によらずそのファイルの場所（原版 CSakuraEnvironment::GetDlgInitialDir）。指定フォルダーになるのは無題のとき（testE11）
        rec("ファイルダイアログの初期位置＝指定フォルダー（ファイルを編集中）", "编辑中的文件所在的文件夹 files（和原版一样）", "下拉=\(pop) 看得见 e8dir 里面的文件=\(has)", pop.contains("files") && !has); esc(); usleep(500_000); app.terminate()
        let big = write("e8big.txt", Data(String(repeating: "0123456789abcdef\n", count: 140_000).utf8)); launch(newHome: true); set8("CommonSettings", "ファイル", [("IDC_CHECK_ALERT_IF_LARGEFILE", "on"), ("IDC_EDIT_ALERT_FILESIZE", "1"), ("IDC_EDIT_nDropFileNumMax", "3"), ("IDC_EDIT_AUTOLOAD_DELAY", "4")], "大きいファイル・ドロップ数・遅延")
        editor.click(); key("o", .command); sleep(1); app.typeKey("g", modifierFlags: [.command, .shift]); sleep(1); app.typeText(big.path + "\r"); sleep(1); app.typeKey(.return, modifierFlags: []); sleep(2); let m = message(); rec("ファイルサイズが大きい場合に警告（1MB，打开 2.3MB）", "出警告", m ?? "没有", m != nil, shot: true); _ = clickButton(["はい", "OK"]); sleep(1); app.terminate()
        // 自動保存 1 分
        let s = write("e8auto.txt", Data("auto\n".utf8)); launch(newHome: true); set8("CommonSettings", "ファイル", [("IDC_CHECK_AUTOSAVE", "on"), ("IDC_EDIT_AUTOBACKUP_INTERVAL", "1")], "自動保存 1 分"); _ = openViaPanel(s); editor.click(); editor.typeText("CHANGED "); let t = Date(); let ok = waitFor(timeout: 100) { ((try? String(contentsOf: s, encoding: .utf8)) ?? "").contains("CHANGED") }
        rec("自動保存 1 分ごと", "1 分钟左右存进文件", "存了=\(ok) \(Int(Date().timeIntervalSince(t))) 秒", ok); app.terminate()
    }

    /// ファイル名表示・バックアップ
    func testE04_NameBackup() {
        area = "e04-ファイル名表示・バックアップ"
        let a = write("e8c.txt", Data("v1\n".utf8)), fdir = a.deletingLastPathComponent().path + "/"
        launch(newHome: true); var w = page8("CommonSettings", "ファイル名表示"); put8(w, "IDC_EDIT_FNAME_FROM", fdir); put8(w, "IDC_EDIT_FNAME_TO", "<R6>/"); let ad = btn8(w, "IDC_BUTTON_FNAME_INS"); _ = shot("e04-FNAME", w); w.buttons["CommonSettingsOK"].click(); sleep(1); _ = openViaPanel(a); let rf = recentFiles()
        rec("ファイル名表示：\(fdir.suffix(20)) → <R6>/", "最近使ったファイル 显示 <R6>/e8c.txt", "按挿入=\(ad) \(rf.prefix(2))", rf.first?.contains("<R6>/e8c.txt") == true, shot: true)
        app.terminate()
        // S146
        let deep = write((1...6).map { "long-folder-name-\($0)-abcdefghij" }.joined(separator: "/") + "/e8short.txt", Data("x\n".utf8)); launch(newHome: true); set8("CommonSettings", "ファイル名表示", [("IDC_CHECK_SHORTPATH", "on"), ("IDC_EDIT_SHORTMAXWIDTH", "40")], "長いパスの省略 40 文字"); _ = openViaPanel(deep); let r2 = recentFiles()
        rec("S146 長いパスの省略表示（40 文字）", "中间省略成「...」", "\(r2.prefix(1).map { "\($0.count) 字：\($0)" })", (r2.first?.count ?? 999) < 80, shot: true); app.terminate()
        // バックアップ：1 世代・連番・詳細
        let bk = Self.dir.appendingPathComponent("files/e8bk-\(UUID().uuidString.prefix(4))"); try? FileManager.default.createDirectory(at: bk, withIntermediateDirectories: true)
        func save(_ s: String) { editor.click(); top(); editor.typeText(s); key("s", .command); sleep(1); for _ in 0..<3 where app.dialogs.count + app.sheets.count > 0 { if !clickButton(["許可", "はい", "OK"]) { key(XCUIKeyboardKey.return.rawValue) }; sleep(1) } }
        func list() -> [String] { ((try? FileManager.default.contentsOfDirectory(atPath: bk.path)) ?? []).sorted() }
        for (n, ch, exp) in [("ファイル名.bak", [("IDC_RADIO_BACKUP_TYPE1", "on")], "bak"), ("連番", [("IDC_RADIO_BACKUP_TYPE3", "on"), ("IDC_EDIT_BACKUP_3", "3")], "b0"), ("詳細 $0_%Y.*", [("IDC_CHECK_BACKUP_ADVANCED", "on"), ("IDC_EDIT_BACKUPFILE", "$0_%Y.*")], "e8c_20")] as [(String, [(String, String)], String)] {
            launch(newHome: true); set8("CommonSettings", "バックアップ", [("IDC_CHECK_BACKUP", "on"), ("IDC_CHECK_BACKUPDIALOG", "off"), ("IDC_CHECK_BACKUPFOLDER", "on"), ("IDC_EDIT_BACKUPFOLDER", bk.path), ("IDC_CHECK_BACKUP_FOLDER_RM", "off")] + ch, n); let before = list(); _ = openViaPanel(a); save("A"); save("B"); let after = list().filter { !before.contains($0) }
            rec("バックアップ：\(n)", "文件夹里有 \(exp)…", "新的=\(after)", after.contains { $0.contains(exp) }, shot: true); app.terminate()
        }
        launch(newHome: true); set8("CommonSettings", "バックアップ", [("IDC_CHECK_BACKUP", "on"), ("IDC_CHECK_BACKUPDIALOG", "on"), ("IDC_CHECK_BACKUP_DUSTBOX", "on")], "ごみ箱（只看存住，不执行：会往用户的废纸篓放文件）"); w = app.windows.firstMatch; app.terminate()
    }

    /// 書式：日付・時刻・見出し・引用
    func testE05_Format() {
        area = "e05-書式"
        launch(newHome: true); set8("CommonSettings", "書式", [("IDC_RADIO_DFORM_1", "on"), ("IDC_EDIT_DFORM", "yyyy-MM-dd"), ("IDC_RADIO_TFORM_1", "on"), ("IDC_EDIT_TFORM", "HH.mm"), ("IDC_EDIT_MIDASHIKIGOU", "☆@"), ("IDC_EDIT_INYOUKIGOU", "## ")], "日付・時刻・見出し・引用")
        editor.click(); newDoc(""); _ = menu(["編集", "挿入", "日付挿入"]); editor.typeText(" "); _ = menu(["編集", "挿入", "時刻挿入"]); usleep(300_000); let t = text; rec("日付・時刻の書式", "2026-12-24 13.30 这样", t, t.range(of: "^20\\d\\d-\\d\\d-\\d\\d \\d\\d\\.\\d\\d$", options: .regularExpression) != nil, shot: true)
        set8("CommonSettings", "書式", [("IDC_RADIO_DFORM_0", "on"), ("IDC_RADIO_TFORM_0", "on")], "標準"); editor.click(); newDoc(""); _ = menu(["編集", "挿入", "日付挿入"]); editor.typeText(" "); _ = menu(["編集", "挿入", "時刻挿入"]); usleep(300_000); let t2 = text; rec("日付・時刻 標準", "系统的日期时间格式", t2, t2.contains("20") && t2 != t, shot: true)
        newDoc("quote me\nsecond"); key("a", .command); setClipboard(""); _ = menu(["編集", "高度な操作", "選択範囲内全行引用符付きコピー"]); usleep(400_000); rec("引用符「## 」", "## quote me", clipboard(), clipboard().hasPrefix("## quote me"))
        app.terminate(); let u = write("e8head.txt", Data("☆star heading\nbody\n@at heading\nbody\n■old mark\n".utf8)); launch(["-SakuraUITestingSettings", Self.dock8]); _ = openViaPanel(u); editor.click(); _ = menu(["検索", "アウトライン解析..."]); sleep(1); let o = outlineState(); rec("見出し記号「☆@」", "大纲里有 ☆star・@at，没有 ■old", o, o.contains("star heading") && !o.contains("old mark"), shot: true); app.terminate()
    }

    /// カスタムメニュー・支援・マクロ
    func testE06_MenuMacro() {
        area = "e06-カスタムメニュー・マクロ"
        launch(newHome: true); var w = page8("CommonSettings", "カスタムメニュー"); put8(w, "IDC_COMBO_MENU", "メニュー1"); put8(w, "IDC_EDIT_MENUNAME", "MyMenu8"); let b = btn8(w, "IDC_BUTTON_MENUNAME"); _ = shot("e06-MENUNAME", w); w.buttons["CommonSettingsOK"].click(); sleep(1); let tr = menuEnabled(["ツール", "カスタムメニュー", "MyMenu8"]); rec("カスタムメニューの名前", "ツール > カスタムメニュー 里显示「MyMenu8」", "按設定=\(b) 有=\(tr.map { "\($0)" } ?? "没有")", tr != nil, shot: true)
        let md = Self.dir.appendingPathComponent("files/e8macro"); try? FileManager.default.createDirectory(at: md, withIntermediateDirectories: true); try? Data("Editor.InsText('MACRO-OK');".utf8).write(to: md.appendingPathComponent("e8.js"))
        w = page8("CommonSettings", "マクロ"); put8(w, "IDC_MACRODIR", md.path); put8(w, "IDC_MACRONAME", "TestMacro8"); put8(w, "IDC_MACROPATH", "e8.js"); let r = btn8(w, "IDC_MACRO_REG"); _ = shot("e06-マクロ", w); w.buttons["CommonSettingsOK"].click(); sleep(1); editor.click(); newDoc(""); let m = menu(["ツール", "登録済みマクロ", "TestMacro8"]); sleep(1); let t1 = text
        rec("マクロ：文件夹・名前・登録", "ツール > 登録済みマクロ > TestMacro8 能执行", "登録=\(r) 菜单=\(m) 正文=\(t1)", t1.contains("MACRO-OK"), shot: true); again8(); newDoc(""); let m2 = menu(["ツール", "登録済みマクロ", "TestMacro8"]); sleep(1); rec("マクロ：重启后", "还能执行", "菜单=\(m2) 正文=\(text)", text.contains("MACRO-OK"))
        set8("CommonSettings", "支援", [("IDC_EDIT_MIGEMO_DICT", "/nonexistent/dict")], "migemo 辞書"); editor.click(); newDoc("検索 kensaku"); goLine(1); _ = menu(["検索", "インクリメンタルサーチ", "MIGEMO前方インクリメンタルサーチ"]); usleep(400_000); app.typeText("kensaku"); usleep(500_000); rec("migemo 辞書のフォルダーが無いとき", "记录（不闪退）", "提示=\(message() ?? "无") 光标=\(rowCol)", alive, shot: true); esc(); app.terminate()
        launch(newHome: true); w = page8("CommonSettings", "検索"); func on(_ id: String) -> String { ctl8(w, id).map { $0.e.isEnabled ? "能改" : "灰" } ?? "没有" }; let g1 = read8(w, "IDC_EDIT_REGEXPLIB"), e1 = on("IDC_EDIT_REGEXPLIB"); esc(); usleep(400_000); w = page8("CommonSettings", "全般"); let g2 = ["IDC_CHECK_USETRAYICON", "IDC_CHECK_STAYTASKTRAY", "IDC_CHECK_MEMDC"].map { "\($0)=\(on($0))" }; esc(); usleep(400_000); w = page8("CommonSettings", "マクロ"); let g3 = on("IDC_PYTHONDIR"); esc(); usleep(400_000); w = page8("CommonSettings", "編集"); let g4 = on("IDC_CHECK_VISTA_STYLE_FILEDIALOG"); esc()
        rec("Mac 上用不了的设定（トレイ・MEMDC・正規表現 DLL・PYTHONDIR・Vista ダイアログ）", "都是灰的，不能改", "正規表現=\(e1)(\(g1)) \(g2) Python=\(g3) Vista=\(g4)", { let all = [e1, g3, g4] + g2; return all.contains { $0.hasSuffix("能改") } ? false : all.contains { $0.hasSuffix("没有") } ? nil : true }()); app.terminate()
    }
}

extension R6UITests {
    /// タイプ別 スクリーン
    func testE07_TypeScreen() {
        area = "e07-タイプ別 スクリーン"
        let c = write("e8s.cpp", Data("\tint a;\n- item\nabc\n".utf8)); launch(newHome: true); _ = openViaPanel(c); editor.click()
        set8("TypeSettings", "スクリーン", [("IDC_EDIT_TYPENAME", "C8型"), ("IDC_EDIT_TYPEEXTS", "cpp,h,u8x"), ("IDC_EDIT_TABVIEWSTRING", "»")], "名前・拡張子・TAB 表示"); usleep(300_000); let s = shot("e07-TAB表示"); rec("TAB の表示文字「»」", "行首的 TAB 显示成 »（看图）", s, nil)
        _ = menu(["設定", "タイプ別設定一覧..."]); sleep(1); let d = app.dialogs.firstMatch.exists ? app.dialogs.firstMatch : app.windows.matching(NSPredicate(format: "title CONTAINS '一覧'")).firstMatch; let names = d.staticTexts.allElementsBoundByIndex.compactMap { $0.value as? String }.filter { $0.contains("C8") || $0.contains("cpp") }; rec("タイプの名前と拡張子", "一覧里是「C8型 (cpp,h,u8x)」", "\(names)", names.contains { $0.contains("C8型") }, shot: true); esc(); usleep(400_000)
        let x = write("e8t.u8x", Data("int main() { return 0; } // comment\n".utf8)); _ = openViaPanel(x); sleep(1); documentWindow("e8t.u8x").textViews["editor"].firstMatch.click(); let w = page8("TypeSettings", "スクリーン"); let n = read8(w, "IDC_EDIT_TYPENAME"); rec("加了扩展名 u8x 的文件", "用 C8型 打开", n, n == "C8型", shot: true); esc(); app.terminate()
        // インデント文字・禁則・規則ファイル（.txt）
        let t = write("e8s.txt", Data("-- item one\n".utf8)); launch(newHome: true); _ = openViaPanel(t); editor.click(); set8("TypeSettings", "スクリーン", [("IDC_CHECK_INDENT", "on"), ("IDC_EDIT_INDENTCHARS", "-")], "インデント対象文字 -"); editor.click(); goLine(1); key(XCUIKeyboardKey.rightArrow.rawValue, .command); key(XCUIKeyboardKey.return.rawValue); editor.typeText("X"); rec("その他のインデント対象文字「-」", "下一行开头也有「--」", text, text.contains("\n--"), shot: true)
        let k = String(repeating: "あ", count: 9) + "Zい\n" + String(repeating: "あ", count: 9) + "。い\n"; let kf = write("e8k.txt", Data(k.utf8)); app.terminate(); launch(newHome: true); _ = openViaPanel(kf); editor.click()
        set8("TypeSettings", "スクリーン", [("IDC_COMBO_WRAPMETHOD", "指定桁で折り返す"), ("IDC_EDIT_MAXLINELEN", "18"), ("IDC_CHECK_KINSOKUHEAD", "on"), ("IDC_EDIT_KINSOKUHEAD", "Z"), ("IDC_CHECK_KINSOKUKUTO", "on"), ("IDC_EDIT_KINSOKUKUTO", "。"), ("IDC_CHECK_KINSOKUTAIL", "on"), ("IDC_EDIT_KINSOKUTAIL", "（")], "禁則"); goLine(1); key(XCUIKeyboardKey.downArrow.rawValue); usleep(300_000); let r = rowCol; rec("行頭禁則「Z」・句読点「。」", "Z 不在行首（前一字一起折下去），。 留在行末（看图）", "↓ 一次后 \(r) 图=\(shot("e07-禁則"))", nil)
        set8("TypeSettings", "スクリーン", [("IDC_CHECK_KINSOKUHIDE", "on")], "ぶら下げを隠す"); rec("ぶら下げを隠す", "行末的 。 不显示（看图）", shot("e07-HIDE"), nil); app.terminate()
        // S130 タイプ別フォント
        _ = openPathLaunch(kf, ["-SakuraUITestingSettings", "Types(.txt)/bUseTypeFont=1"]); _ = shot("e07-typefont"); let wf = page8("TypeSettings", "スクリーン"); rec("S130 タイプ別フォント：画面の状態", "记录（实际不起作用：EditorTextView 不读 bUseTypeFont）", "使用する=\(read8(wf, "IDC_CHECK_USETYPEFONT")) 有字体按钮=\(wf.buttons["IDC_BUTTON_TYPEFONT"].exists)", nil, shot: true); esc(); app.terminate()
        // アウトライン 規則ファイル
        let rule = write("e8rule.txt", Data(";$Mode=Regex\n^SEC (.*) /// 1\n".utf8)), of = write("e8o.txt", Data("SEC first\nx\nSEC second\n".utf8)); launch(["-SakuraUITestingSettings", Self.dock8], newHome: true); _ = openViaPanel(of); editor.click(); set8("TypeSettings", "スクリーン", [("IDC_RADIO_OUTLINERULEFILE", "on"), ("IDC_EDIT_OUTLINERULEFILE", rule.path)], "アウトライン規則ファイル"); _ = menu(["検索", "アウトライン解析..."]); sleep(1); let o = outlineState(); rec("アウトラインの規則ファイル", "按规则出现 first・second（或规则写法不对时的提示）", "\(o) 提示=\(message() ?? "无")", o.contains("second"), shot: true); dismiss8(); app.terminate()
    }

    /// タイプ別 カラー
    func testE08_TypeColor() {
        area = "e08-タイプ別 カラー"
        let c = write("e8c1.txt", Data("abc # line comment\n{* block *} def\n[[ two ]] ghi\n; semi\n% percent\n'str one' normal\nword word word word word word word word\n".utf8)); launch(newHome: true); _ = openViaPanel(c); editor.click()
        goLine(7); let p0 = img8(editor); set8("TypeSettings", "カラー", [("IDC_EDIT_LINECOMMENT", "#"), ("IDC_EDIT_LINECOMMENT2", ";"), ("IDC_EDIT_LINECOMMENT3", "%"), ("IDC_EDIT_BLOCKCOMMENT_FROM", "{*"), ("IDC_EDIT_BLOCKCOMMENT_TO", "*}"), ("IDC_EDIT_BLOCKCOMMENT_FROM2", "[["), ("IDC_EDIT_BLOCKCOMMENT_TO2", "]]"), ("IDC_EDIT_VERTLINE", "20,40")], "コメント・縦線")
        editor.click(); goLine(7); let p1 = img8(editor); let d = p0.flatMap { a in p1.map { diff8(a, $0) } }; rec("コメントの記号・縦線", "#・;・%・{* *}・[[ ]] 的部分变成注释的颜色，20・40 桁有竖线（看图）", "变了 \(d?.count ?? -1) 像素 图=\(shot("e08-コメント"))", (d?.count ?? 0) > 200)
        let w = page8("TypeSettings", "カラー"); let list = w.tables["IDC_LIST_COLORS_table"].firstMatch.exists ? w.tables["IDC_LIST_COLORS_table"].firstMatch : w.tables.firstMatch; let row = list.staticTexts.matching(NSPredicate(format: "value BEGINSWITH 'コメント'")).firstMatch
        let chosen = row.exists; if chosen { row.click(); usleep(300_000) }; let b = [("IDC_CHECK_BOLD", "on"), ("IDC_CHECK_UNDERLINE", "on")].map { put8(w, $0.0, $0.1) }; _ = shot("e08-太字下線", w); w.buttons["TypeSettingsOK"].click(); sleep(1); editor.click(); goLine(7); let p2 = img8(editor); rec("コメントの太字・下線", "注释变粗、有下划线（看图）", "选到=\(chosen) \(b) 变了 \((p1.flatMap { a in p2.map { diff8(a, $0).count } }) ?? -1) 像素 图=\(shot("e08-BOLD"))", chosen ? (p1.flatMap { a in p2.map { diff8(a, $0).count } } ?? 0) > 50 : nil)	// 选不到「コメント」的话，改的是别的颜色（文字），不算
        let w2 = page8("TypeSettings", "カラー"); let row2 = (w2.tables["IDC_LIST_COLORS_table"].firstMatch.exists ? w2.tables["IDC_LIST_COLORS_table"].firstMatch : w2.tables.firstMatch).staticTexts.matching(NSPredicate(format: "value BEGINSWITH 'コメント'")).firstMatch; let chosen2 = row2.exists; if chosen2 { row2.click(); usleep(300_000) }; let on = read8(w2, "IDC_CHECK_BOLD"); let off = put8(w2, "IDC_CHECK_DISP", "off"); w2.buttons["TypeSettingsOK"].click(); sleep(1); editor.click(); goLine(7); let p3 = img8(editor), d3 = p2.flatMap { a in p3.map { diff8(a, $0).count } } ?? -1
        rec("コメントの表示を切る", "注释变回普通的颜色（看图）", "选到=\(chosen2) 再开时太字=\(on) \(off) 变了 \(d3) 像素 图=\(shot("e08-DISP"))", chosen2 ? on == "on" && d3 > 50 : nil); app.terminate()
        // 文字列：行末まで
        let s = write("e8q.c", Data("char* a = \"open string\nint b;\n".utf8)); launch(newHome: true); _ = openViaPanel(s); editor.click(); let q0 = img8(editor); let w3 = page8("TypeSettings", "カラー"); let st = [read8(w3, "IDC_CHECK_STRINGLINEONLY"), put8(w3, "IDC_CHECK_STRINGLINEONLY", "on"), put8(w3, "IDC_CHECK_STRINGENDLINE", "on")]; w3.buttons["TypeSettingsOK"].click(); sleep(1); editor.click(); let q1 = img8(editor); rec("文字列を行内のみ・行末まで色分け", "没关上的字符串只到行末有颜色（看图）", "\(st) 变了 \((q0.flatMap { a in q1.map { diff8(a, $0).count } }) ?? -1) 像素 图=\(shot("e08-文字列"))", nil); app.terminate()
    }

    /// タイプ別 ウィンドウ：行番号・区切り・背景画像
    func testE09_TypeWindow() {
        area = "e09-タイプ別 ウィンドウ"
        let long = (1...6).map { "p\($0) " + String(repeating: "abcdefghij ", count: 14) }.joined(separator: "\n") + "\n"; let t = write("e8w.txt", Data(long.utf8)); launch(newHome: true); _ = openViaPanel(t); editor.click(); set8("TypeSettings", "スクリーン", [("IDC_COMBO_WRAPMETHOD", "指定桁で折り返す"), ("IDC_EDIT_MAXLINELEN", "60")], "折り返し 60")
        for (id, n) in [("IDC_RADIO_LINENUM_LAYOUT", "折り返し単位"), ("IDC_RADIO_LINENUM_CRLF", "改行単位")] { set8("TypeSettings", "ウィンドウ", [(id, "on")], n); editor.click(); rec("行番号：\(n)", "看图", shot("e09-\(id)"), nil) }
        for (id, v, n) in [("IDC_RADIO_LINETERMTYPE0", "", "なし"), ("IDC_RADIO_LINETERMTYPE1", "", "縦線"), ("IDC_RADIO_LINETERMTYPE2", "|", "任意 |")] { set8("TypeSettings", "ウィンドウ", [(id, "on")] + (v.isEmpty ? [] : [("IDC_EDIT_LINETERMCHAR", v)]), "区切り \(n)"); editor.click(); rec("行番号の区切り：\(n)", "看图", shot("e09-\(id)"), nil) }
        let img = png8("e8img.png", 60, 60, (0, 1, 0), dpi: 72); set8("TypeSettings", "ウィンドウ", [("IDC_EDIT_BACKIMG_PATH", img.path), ("IDC_COMBO_BACKIMG_POS", "右下"), ("IDC_CHECK_BACKIMG_REP_X", "off"), ("IDC_CHECK_BACKIMG_REP_Y", "off"), ("IDC_EDIT_BACKIMG_TRANSPARENCY", "0")], "背景画像 右下"); editor.click(); sleep(1)
        if let i = img8(app.scrollViews["editorPane"].firstMatch) { let f = i.find((0, 255, 0), tolerance: 60); rec("背景画像：右下", "窗格右下角有绿色方块", "\(f.count) 像素 位置=\(f.box) 窗格=\(i.w)×\(i.h)", f.count > 1000 && f.box.midX > CGFloat(i.w) * 0.7 && f.box.midY > CGFloat(i.h) * 0.7, shot: true) }
        set8("TypeSettings", "ウィンドウ", [("IDC_EDIT_BACKIMG_TRANSPARENCY", "200")], "背景画像の透明度"); editor.click(); sleep(1); if let i = img8(app.scrollViews["editorPane"].firstMatch) { rec("背景画像の透明度 200", "绿色变淡（原来的绿色找不到）", "原色的像素=\(i.find((0, 255, 0), tolerance: 60).count) 图=\(shot("e09-透明"))", i.find((0, 255, 0), tolerance: 60).count < 100, shot: true) }; app.terminate()
    }

    /// タイプ別 支援・正規表現キーワード・キーワードヘルプ
    func testE10_TypeAssist() {
        area = "e10-タイプ別 支援"
        let dic = write("e8hokan.txt", Data("zebraalpha\nzebrabeta\nzebragamma\n".utf8)), t = write("e8h.txt", Data("\nLABEL42 text KW here\n".utf8)); launch(newHome: true); _ = openViaPanel(t); editor.click()
        set8("TypeSettings", "支援", [("IDC_EDIT_HOKANFILE", dic.path), ("IDC_CHECK_HOKANBYFILE", "off")], "補完の単語ファイル"); editor.click(); goLine(1); editor.typeText("zebra"); _ = menu(["ツール", "入力補完"]); sleep(1); let h = app.tables["hokanList"].firstMatch; let it = h.exists ? h.staticTexts.allElementsBoundByIndex.compactMap { $0.value as? String } : []; rec("単語ファイルの補完", "zebraalpha・zebrabeta・zebragamma", "\(it) 正文=\(text.prefix(20))", it.count == 3, shot: true); esc(); usleep(300_000)
        // 正規表現キーワード
        let w = page8("TypeSettings", "正規表現キーワード"); let r = [put8(w, "IDC_CHECK_REGEX", "on"), put8(w, "IDC_EDIT_REGEX", "/LABEL[0-9]+/k"), put8(w, "IDC_COMBO_REGEX_COLOR", "正規表現キーワード1")]; let ad = btn8(w, "IDC_BUTTON_REGEX_ADD"); _ = shot("e10-REGEX", w); w.buttons["TypeSettingsOK"].click(); sleep(1); editor.click(); goLine(1); let img = shot("e10-LABEL"); let w2 = page8("TypeSettings", "正規表現キーワード"); let rows = w2.tables.firstMatch.staticTexts.allElementsBoundByIndex.compactMap { $0.value as? String }; esc(); usleep(400_000)
        rec("正規表現キーワード /LABEL[0-9]+/k", "LABEL42 有颜色（看图）", "\(r) 追加=\(ad) 列表=\(rows.prefix(4)) 图=\(img)", rows.contains { $0.contains("LABEL") })
        // キーワードヘルプ
        let khp = write("e8.khp", Data("KW /// 说明 of KW\nKWX /// other\n".utf8)); let w3 = page8("TypeSettings", "キーワードヘルプ"); let k = [put8(w3, "IDC_CHECK_KEYHELP", "on"), put8(w3, "IDC_EDIT_KEYHELP", khp.path), "INS=\(btn8(w3, "IDC_BUTTON_KEYHELP_INS"))", put8(w3, "IDC_CHECK_KEYHELP_ALLSEARCH", "on"), put8(w3, "IDC_CHECK_KEYHELP_KEYDISP", "on"), put8(w3, "IDC_CHECK_KEYHELP_PREFIX", "on"), put8(w3, "IDC_COMBO_MENU", "末尾に表示")]; _ = shot("e10-KEYHELP", w3); w3.buttons["TypeSettingsOK"].click(); sleep(1); let w4 = page8("TypeSettings", "キーワードヘルプ"); let back = ["IDC_CHECK_KEYHELP_ALLSEARCH", "IDC_CHECK_KEYHELP_KEYDISP", "IDC_CHECK_KEYHELP_PREFIX", "IDC_COMBO_MENU"].map { "\($0.suffix(12))=\(read8(w4, $0))" }; esc(); usleep(400_000)
        rec("キーワードヘルプ：存住", "3 个 on、末尾に表示", "\(k) \(back)", back.prefix(3).allSatisfy { $0.hasSuffix("=on") } && back[3].hasSuffix("=末尾に表示")); editor.click(); goLine(2); for _ in 0..<13 { key(XCUIKeyboardKey.rightArrow.rawValue) }; app.menuBars.menuBarItems["設定"].click(); esc(); let kt = menuChecked(["設定", "キーワードヘルプ自動表示する"]); let g = app.staticTexts["keywordTip"].firstMatch
        let e = editor.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 160, dy: 28)); e.rightClick(); usleep(700_000); let pm = popup(); let items = pm.exists ? pm.menuItems.allElementsBoundByIndex.map(\.title).filter { !$0.isEmpty } : []; _ = shot("e10-右键"); esc(); rec("キーワードヘルプ：右クリックメニュー（末尾に表示）", "菜单末尾有 KW 的说明", "自動表示=\(kt.map { "\($0)" } ?? "-") 提示=\(g.exists) 末尾=\(items.suffix(3))", nil); app.terminate()
    }

    /// E03・E04・E07・E08 里测试写错的几项，重测
    func testE11_Again() {
        area = "e11-重测"
        // 最初的文件夹：从無題的窗口按 ⌘O（打开着文件时用文件的文件夹，和原版一样）
        let dir = Self.dir.appendingPathComponent("files/e8dir"); try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true); try? Data("in dir\n".utf8).write(to: dir.appendingPathComponent("in-e8dir.txt"))
        launch(newHome: true); set8("CommonSettings", "編集", [("IDC_RADIO_SELDIR", "on"), ("IDC_EDIT_FILEOPENDIR", dir.path)], "初期フォルダー"); editor.click(); key("o", .command); sleep(2)
        let p = [app.dialogs["open-panel"].firstMatch, app.windows["open-panel"].firstMatch, app.dialogs.firstMatch, app.sheets.firstMatch].first { $0.exists }; let pop = p?.popUpButtons.allElementsBoundByIndex.compactMap { $0.value as? String } ?? []
        rec("ファイルダイアログの初期位置＝指定フォルダー（無題から）", "面板一开始就是 e8dir", "下拉=\(pop) 图=\(p.map { shot("e11-開く", $0) } ?? "没有面板")", pop.contains { $0.contains("e8dir") }); esc(); usleep(500_000); app.terminate()
        // S146
        let deep = write((1...6).map { "long-folder-name-\($0)-abcdefghij" }.joined(separator: "/") + "/e8short.txt", Data("x\n".utf8)); launch(newHome: true); set8("CommonSettings", "ファイル名表示", [("IDC_CHECK_SHORTPATH", "on"), ("IDC_EDIT_SHORTMAXWIDTH", "40")], "長いパスの省略 40 文字"); _ = openViaPanel(deep); var r2: [String] = []; for _ in 0..<3 where r2.isEmpty { r2 = recentFiles(); if r2.isEmpty { esc(); usleep(500_000) } }
        rec("S146 長いパスの省略表示（40 文字）", "最近使ったファイル 里中间省略成「...」", "\(r2.prefix(1).map { "\($0.count) 字：\($0)" })", r2.isEmpty ? nil : r2[0].count < 80, shot: true); app.terminate()
        // バックアップ：1 世代・連番・詳細
        let a = write("e8c.txt", Data("v1\n".utf8)), bk = Self.dir.appendingPathComponent("files/e8bk-\(UUID().uuidString.prefix(4))"); try? FileManager.default.createDirectory(at: bk, withIntermediateDirectories: true)
        func save(_ s: String) -> String {
            editor.click(); top(); editor.typeText(s); key("s", .command); sleep(2); var how = ""
            for _ in 0..<4 {
                if let q = [app.dialogs["open-panel"].firstMatch, app.windows["open-panel"].firstMatch].first(where: { $0.exists }) {
                    _ = shot("e11-許可", q); if let b = ["許可", "OKButton"].map({ q.buttons[$0].firstMatch }).first(where: { $0.exists && $0.isEnabled }) { b.click(); how += "許可 " } else { q.typeKey(.return, modifierFlags: []); how += "Return " }; sleep(2)
                } else if app.buttons["はい"].firstMatch.exists { app.buttons["はい"].firstMatch.click(); how += "はい "; sleep(1) } else { break }
            }
            return how
        }
        func list() -> [String] { ((try? FileManager.default.contentsOfDirectory(atPath: bk.path)) ?? []).sorted() }
        for (n, ch, exp) in [("ファイル名.bak", [("IDC_RADIO_BACKUP_TYPE1", "on")], "bak"), ("連番", [("IDC_RADIO_BACKUP_TYPE3", "on"), ("IDC_EDIT_BACKUP_3", "3")], "b0"), ("詳細 $0_%Y.*", [("IDC_CHECK_BACKUP_ADVANCED", "on"), ("IDC_EDIT_BACKUPFILE", "$0_%Y.*")], "e8c_20")] as [(String, [(String, String)], String)] {
            launch(newHome: true); set8("CommonSettings", "バックアップ", [("IDC_CHECK_BACKUP", "on"), ("IDC_CHECK_BACKUPDIALOG", "off"), ("IDC_CHECK_BACKUPFOLDER", "on"), ("IDC_EDIT_BACKUPFOLDER", bk.path), ("IDC_CHECK_BACKUP_FOLDER_RM", "off")] + ch, n); let before = list(); _ = openViaPanel(a); let how = [save("A"), save("B")], after = list().filter { !before.contains($0) }
            rec("バックアップ：\(n)", "文件夹里有 \(exp)…", "新的=\(after) 面板=\(how) 文件=\((try? String(contentsOf: a, encoding: .utf8))?.prefix(8) ?? "?")", after.contains { $0.contains(exp) }, shot: true); dismiss8(); app.terminate()
        }
        // アウトライン 規則ファイル（先頭は「;Mode=Regex」）
        let rule = write("e8rule.txt", Data(";Mode=Regex\n^SEC (.*) /// 1\n".utf8)), of = write("e8o.txt", Data("SEC first\nx\nSEC second\n".utf8)); launch(["-SakuraUITestingSettings", Self.dock8], newHome: true); _ = openViaPanel(of); editor.click(); set8("TypeSettings", "スクリーン", [("IDC_RADIO_OUTLINERULEFILE", "on"), ("IDC_EDIT_OUTLINERULEFILE", rule.path)], "アウトライン規則ファイル"); _ = menu(["検索", "アウトライン解析..."]); sleep(1); let o = outlineState(); rec("アウトラインの規則ファイル", "SEC first・SEC second", "\(o) 提示=\(message() ?? "无")", o.contains("second"), shot: true); dismiss8(); app.terminate()
        // 指定桁縦線：表示を入れる
        let v = write("e8v.txt", Data("abc\ndef\n".utf8)); launch(newHome: true); _ = openViaPanel(v); editor.click(); let w = page8("TypeSettings", "カラー"); put8(w, "IDC_EDIT_VERTLINE", "20,40"); let list = w.tables["IDC_LIST_COLORS_table"].firstMatch.exists ? w.tables["IDC_LIST_COLORS_table"].firstMatch : w.tables.firstMatch; let row = list.staticTexts.matching(NSPredicate(format: "value BEGINSWITH '指定桁縦線'")).firstMatch
        if row.exists { row.click(); usleep(300_000) }; let d = put8(w, "IDC_CHECK_DISP", "on"); _ = shot("e11-縦線の設定", w); w.buttons["TypeSettingsOK"].click(); sleep(1); editor.click(); rec("指定桁縦線 20・40（表示を入れる）", "20・40 桁有竖线（看图）", "选到=\(row.exists) \(d) 图=\(shot("e11-縦線"))", nil); app.terminate()
        // 正規表現キーワード：正規表現キーワード1 の表示を入れる（最初は切。原版も同じ）
        let rk = write("e8rk.txt", Data("\nLABEL42 text KW here\n".utf8)); launch(newHome: true); _ = openViaPanel(rk); editor.click(); let wr = page8("TypeSettings", "正規表現キーワード"); let r1 = [put8(wr, "IDC_CHECK_REGEX", "on"), put8(wr, "IDC_EDIT_REGEX", "/LABEL[0-9]+/k"), put8(wr, "IDC_COMBO_REGEX_COLOR", "正規表現キーワード1")]; let ad = btn8(wr, "IDC_BUTTON_REGEX_ADD")
        wr.staticTexts["TypeSettingsPage_カラー"].click(); usleep(500_000); let lc = wr.tables["IDC_LIST_COLORS_table"].firstMatch.exists ? wr.tables["IDC_LIST_COLORS_table"].firstMatch : wr.tables.firstMatch; let rr = lc.staticTexts.matching(NSPredicate(format: "value == '正規表現キーワード1'")).firstMatch; if rr.exists { rr.click(); usleep(300_000) }; let rd = put8(wr, "IDC_CHECK_DISP", "on"); _ = shot("e11-正規表現キーワードの色", wr); wr.buttons["TypeSettingsOK"].click(); sleep(1); editor.click(); goLine(1); usleep(300_000)
        let bl = img8(editor)?.find((0, 0, 255), tolerance: 90).count ?? -1; rec("正規表現キーワード /LABEL[0-9]+/k（表示を入れる）", "LABEL42 变成蓝色（看图）", "\(r1) 追加=\(ad) 选到=\(rr.exists) \(rd) 蓝=\(bl) 图=\(shot("e11-LABEL"))", rr.exists && bl > 40); app.terminate()
        // S130 タイプ別フォント：字号 24 点
        _ = openPathLaunch(v, ["-SakuraUITestingSettings", "Types(.txt)/bUseTypeFont=1;Types(.txt)/nPointSize=240"]); rec("S130 タイプ別フォント 24 ポイント", "这种类型的文字变大", "图=\(shot("e11-typefont"))", nil); app.terminate()
    }

    /// S203：設定画面で、見えない入れ物・空のラベルの下になっていて押せない部品（本物のマウスで真ん中を押す）
    func testE12_Covered() {
        area = "e12-点不到的控件"
        launch(newHome: true)
        let w = page8("CommonSettings", "バックアップ"); _ = put8(w, "IDC_CHECK_BACKUP", "on"); usleep(300_000)
        func el(_ id: String) -> XCUIElement { [w.checkBoxes[id].firstMatch, w.radioButtons[id].firstMatch, w.textFields[id].firstMatch, w.popUpButtons[id].firstMatch].first { $0.exists } ?? w.checkBoxes[id].firstMatch }
        func state(_ id: String) -> String { let e = el(id); return e.exists ? "\(e.value ?? "-")" : "没有" }
        func press(_ id: String) { let e = el(id); if e.exists { e.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5)).withOffset(CGVector(dx: 9, dy: 0)).click(); usleep(400_000) } }
        // 对照：没有被盖住的
        let c0 = state("IDC_CHECK_BACKUP_DUSTBOX"); press("IDC_CHECK_BACKUP_DUSTBOX"); let c1 = state("IDC_CHECK_BACKUP_DUSTBOX"); press("IDC_CHECK_BACKUP_DUSTBOX")
        rec("对照：「ごみ箱に放り込む」", "点了会变", "\(c0) → \(c1)", c0 != c1)
        for id in ["IDC_RADIO_BACKUP_DATETYPE1", "IDC_RADIO_BACKUP_DATETYPE2", "IDC_RADIO_BACKUP_TYPE3", "IDC_RADIO_BACKUP_TYPE1"] { let a = state(id); press(id); let b = state(id); rec("S203 单选 \(id)", "点了会选中", "\(a) → \(b)", b == "1") }
        _ = shot("e12-1-单选后", w)
        press("IDC_RADIO_BACKUP_TYPE3"); let k0 = state("IDC_CHECK_BACKUP_RETAINEXT"); press("IDC_CHECK_BACKUP_RETAINEXT"); let k1 = state("IDC_CHECK_BACKUP_RETAINEXT"); rec("S203 「元の拡張子を保存」", "点了会变", "\(k0) → \(k1)", k0 != k1)
        let e = el("IDC_EDIT_BACKUP_3"); e.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).doubleClick(); usleep(400_000); let focus = (e.value(forKey: "hasKeyboardFocus") as? Bool) ?? false
        if focus { app.typeText("7") }; rec("S203 「保存する世代数」的栏", "点了能输入", "焦点=\(focus) 值=\(state("IDC_EDIT_BACKUP_3"))", focus, shot: true)
        // Tab キーで行けるか（回り道）
        var hops = 0; let folder = el("IDC_EDIT_BACKUPFOLDER"); if folder.exists && folder.isEnabled { folder.click() }; while hops < 12, !((e.value(forKey: "hasKeyboardFocus") as? Bool) ?? false) { app.typeKey(.tab, modifierFlags: []); hops += 1; usleep(120_000) }
        rec("S203 用 Tab 键能不能到「世代数」", "记录", "按了 \(hops) 次，到了=\((e.value(forKey: "hasKeyboardFocus") as? Bool) ?? false)", nil)
        dismiss8(); app.terminate()
        // 日付：設定で選んでおいてから、チェックを押す
        launch(["-SakuraUITestingSettings", "Common/bBackUp=1;Common/nBackUpType=2"], newHome: true); let d = page8("CommonSettings", "バックアップ"); usleep(300_000); _ = shot("e12-2-日期", d)
        for id in ["YEAR", "MONTH", "DAY", "HOUR", "MIN", "SEC"] { let q = d.checkBoxes["IDC_CHECK_BACKUP_\(id)"].firstMatch, a = "\(q.value ?? "-")"; q.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5)).withOffset(CGVector(dx: 9, dy: 0)).click(); usleep(300_000); let b = "\(q.value ?? "-")"; rec("S203 日期的勾选 \(id)", "点了会变", "\(a) → \(b)", a != b) }
        dismiss8(); app.terminate()
        // タイプ別設定 > スクリーン のアウトライン解析方法、DIFF差分表示 の相手ファイル
        let f = write("e12.txt", Data("a\nb\n".utf8)); launch(newHome: true); _ = openViaPanel(f); let t = page8("TypeSettings", "スクリーン"); usleep(300_000); let pop = t.popUpButtons["IDC_COMBO_OUTLINES"].firstMatch, before = "\(pop.value ?? "-")"
        pop.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).click(); usleep(500_000); let menu1 = app.menuItems.allElementsBoundByIndex.contains { $0.isHittable && $0.frame.width > 60 }; _ = screenShotCropped("e12-3-アウトライン", t.frame); esc(); usleep(300_000)
        pop.coordinate(withNormalizedOffset: CGVector(dx: 0.97, dy: 0.5)).click(); usleep(500_000); _ = screenShotCropped("e12-4-アウトライン右端", t.frame); esc(); usleep(300_000)
        rec("S203 「アウトライン解析方法」的下拉，点中间", "出现菜单", "\(before) 有菜单=\(menu1)（看图）", nil); dismiss8()
        editor.click(); _ = menu(["検索", "DIFF差分表示..."]); sleep(1); let dw = app.windows.containing(.any, identifier: "IDC_EDIT_DIFF_DST").firstMatch, x = dw.textFields["IDC_EDIT_DIFF_DST"].firstMatch
        if x.exists { x.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.3)).click(); usleep(400_000); let on = (x.value(forKey: "hasKeyboardFocus") as? Bool) ?? false; x.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.9)).click(); usleep(400_000); rec("S203 「DIFF差分表示」的文件栏，点上半部", "点了能输入", "可用=\(x.isEnabled) 焦点=\(on)，点下边=\((x.value(forKey: "hasKeyboardFocus") as? Bool) ?? false)", on, shot: true) } else { rec("S203 DIFF", "-", "没有打开对话框", nil, shot: true) }
        dismiss8(); app.terminate()
    }
}

extension R6UITests {
    /// testE11 が S203 で止まって動かなかった残り：長いパスの省略・アウトライン規則ファイル・指定桁縦線・正規表現キーワード・タイプ別フォント
    func testE13_Rest() {
        area = "e13-剩下的设定"
        // S146：最近使ったファイル の長いパス（既定で「省略する」。ここでは 40 文字）
        let deep = write((1...6).map { "long-folder-name-\($0)-abcdefghij" }.joined(separator: "/") + "/e8short.txt", Data("x\n".utf8))
        launch(["-SakuraUITestingSettings", "Nickname/bShortPath=1;Nickname/nShortPathMaxWidth=40"], newHome: true); _ = openViaPanel(deep); editor.click()
        let f = app.menuBars.menuBarItems["ファイル"]; f.click(); usleep(400_000); let sub = f.menus.firstMatch.children(matching: .menuItem)["最近使ったファイル"]; if sub.exists { sub.hover(); sleep(1) }
        let long = app.menuItems.matching(NSPredicate(format: "title CONTAINS 'e8short'")).allElementsBoundByIndex.map(\.title).filter { !$0.isEmpty }
        let pic = screenShotCropped("e13-1-最近使ったファイル", CGRect(x: 0, y: 0, width: 1680, height: 420)); esc(); esc(); esc()
        rec("S146 长路径的省略（40 字）：最近使ったファイル", "中间省略成「...」，约 40 字", "\(long.map { "\($0.count) 字：…\($0.suffix(30))" }) 图=\(pic)", long.isEmpty ? nil : long.allSatisfy { $0.count < 80 }); app.terminate()
        // アウトライン 規則ファイル（先頭は「;Mode=Regex」）
        let rule = write("e13rule.txt", Data(";Mode=Regex\n^SEC (.*) /// 1\n".utf8)), of = write("e13o.txt", Data("SEC first\nx\nSEC second\n".utf8))
        launch(["-SakuraUITestingSettings", Self.dock8], newHome: true); _ = openViaPanel(of); editor.click()
        set8("TypeSettings", "スクリーン", [("IDC_RADIO_OUTLINERULEFILE", "on"), ("IDC_EDIT_OUTLINERULEFILE", rule.path)], "アウトライン規則ファイル"); editor.click(); _ = menu(["検索", "アウトライン解析..."]); sleep(1)
        let o = outlineState(); rec("アウトラインの規則ファイル", "SEC first・SEC second", "\(o) 提示=\(message() ?? "无")", o.contains("second"), shot: true); dismiss8(); app.terminate()
        // 指定桁縦線：表示を入れる
        let v = write("e13v.txt", Data("abc\ndef\n".utf8)); launch(newHome: true); _ = openViaPanel(v); editor.click(); let w = page8("TypeSettings", "カラー"); _ = put8(w, "IDC_EDIT_VERTLINE", "20,40")
        let list = w.tables["IDC_LIST_COLORS_table"].firstMatch.exists ? w.tables["IDC_LIST_COLORS_table"].firstMatch : w.tables.firstMatch
        let row = list.staticTexts.matching(NSPredicate(format: "value BEGINSWITH '指定桁縦線'")).firstMatch; if row.exists { row.click(); usleep(300_000) }
        let d = put8(w, "IDC_CHECK_DISP", "on"); _ = shot("e13-2-縦線の設定", w); w.buttons["TypeSettingsOK"].click(); sleep(1); editor.click(); rec("指定桁縦線 20・40（表示を入れる）", "20・40 桁有竖线（看图）", "选到=\(row.exists) \(d)", nil, shot: true); app.terminate()
        // 正規表現キーワード：正規表現キーワード1 の表示を入れる（最初は切。原版も同じ）
        let rk = write("e13rk.txt", Data("\nLABEL42 text KW here\n".utf8)); launch(newHome: true); _ = openViaPanel(rk); editor.click(); let wr = page8("TypeSettings", "正規表現キーワード")
        let r1 = [put8(wr, "IDC_CHECK_REGEX", "on"), put8(wr, "IDC_EDIT_REGEX", "/LABEL[0-9]+/k"), put8(wr, "IDC_COMBO_REGEX_COLOR", "正規表現キーワード1")]; let ad = btn8(wr, "IDC_BUTTON_REGEX_ADD"); _ = shot("e13-3-正規表現キーワード", wr)
        wr.staticTexts["TypeSettingsPage_カラー"].click(); usleep(500_000); let lc = wr.tables["IDC_LIST_COLORS_table"].firstMatch.exists ? wr.tables["IDC_LIST_COLORS_table"].firstMatch : wr.tables.firstMatch
        let rr = lc.staticTexts.matching(NSPredicate(format: "value == '正規表現キーワード1'")).firstMatch; if rr.exists { rr.click(); usleep(300_000) }
        let rd = put8(wr, "IDC_CHECK_DISP", "on"); _ = shot("e13-4-正規表現キーワードの色", wr); wr.buttons["TypeSettingsOK"].click(); sleep(1); editor.click(); goLine(1); usleep(300_000)
        let bl = img8(editor)?.find((0, 0, 255), tolerance: 90).count ?? -1; rec("正規表現キーワード /LABEL[0-9]+/k（表示を入れる）", "LABEL42 变成蓝色（看图）", "\(r1) 追加=\(ad) 选到=\(rr.exists) \(rd) 蓝=\(bl)", rr.exists && bl > 40, shot: true); app.terminate()
        // S130 タイプ別フォント：字号 24 点。設定画面では「使用する」・24pt になっている
        _ = openPathLaunch(v, ["-SakuraUITestingSettings", "Types(.txt)/bUseTypeFont=1;Types(.txt)/nPointSize=240"]); let big = img8(editor); _ = shot("e13-5-タイプ別フォント本文"); let wt = page8("TypeSettings", "スクリーン"), use = read8(wt, "IDC_CHECK_USETYPEFONT"), name = read8(wt, "IDC_STATIC_TYPEFONT"); _ = shot("e13-6-タイプ別フォント設定", wt); esc(); usleep(400_000); app.terminate()
        _ = openPathLaunch(v); let normal = img8(editor); let diff = big.flatMap { a in normal.map { diff8(a, $0) } }
        rec("S130 タイプ別フォント 24 ポイント", "这种类型的文字变大", "设定画面：使用する=\(use) 字体=\(name)；正文和不用时比，不同的像素=\(diff?.count ?? -1)", (diff?.count ?? 0) > 500, shot: true); app.terminate()
    }
}

extension R6UITests {
    /// testE12 の残り：「アウトライン解析方法」は真ん中を押してもメニューが出ず、続けて押した Esc で設定の窓口が閉じて、そこで止まった。
    /// 一回ごとに窓口を開き直して、メニューが出るかと、「DIFF差分表示」の相手ファイルの欄に入力できるかを見る
    func testE12b_CoveredRest() {
        area = "e12b-点不到的控件（剩下的）"
        let f = write("e12b.txt", Data("a\nb\n".utf8)); launch(newHome: true); _ = openViaPanel(f)
        for (dx, name) in [(0.5, "正中"), (0.2, "靠左"), (0.97, "右端")] {
            let t = page8("TypeSettings", "スクリーン"); usleep(300_000)
            let pop = t.popUpButtons["IDC_COMBO_OUTLINES"].firstMatch; guard pop.exists else { rec("S203 アウトライン解析方法 \(name)", "有下拉", "没有找到", false); esc(); usleep(500_000); continue }
            let area1 = t.frame; pop.coordinate(withNormalizedOffset: CGVector(dx: dx, dy: 0.5)).click(); usleep(600_000)
            let open = cgWindows().contains { $0.layer == Int(CGWindowLevelForKey(.popUpMenuWindow)) }	// メニューの項目の isHittable は、開いていても false になることがある
            _ = screenShotCropped("e12b-アウトライン-\(name)", area1); rec("S203 アウトライン解析方法，点\(name)", "出现菜单", "出现=\(open)", open)
            if open { esc(); usleep(300_000) }; esc(); usleep(500_000)	// 設定の窓口は dialogs に数えられないので dismiss8 では閉じない
        }
        editor.click(); _ = menu(["検索", "DIFF差分表示..."]); sleep(1)
        for (dy, name) in [(0.2, "上边"), (0.5, "正中"), (0.9, "下边")] {
            let x = app.textFields["IDC_EDIT_DIFF_DST"].firstMatch; guard x.waitForExistence(timeout: 3) else { rec("S203 DIFF差分表示 的文件名栏", "有这个栏", "没有找到", false); break }
            let o = app.buttons["IDC_BUTTON_DIFF_DST"].firstMatch; _ = o.exists
            x.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: dy)).click(); usleep(400_000); app.typeText("q"); usleep(200_000)
            let v = "\(x.value ?? "-")"; rec("S203 DIFF差分表示 的文件名栏，点\(name)再打 q", "栏里多一个 q", "栏里=\(v) 可用=\(x.isEnabled)", v.contains("q"), shot: dy == 0.2)
            if v.contains("q") { app.typeKey("a", modifierFlags: .command); app.typeKey(.delete, modifierFlags: []) }
        }
        dismiss8(); app.terminate()
    }

    /// S215：コントロールコード（原版は「･」を色「コントロールコード」で描く）。画面の絵だけ
    func testE14_ControlCodes() {
        area = "e14-控制字符"
        let f = write("e14.txt", Data("nul[\u{1}] esc[\u{1B}] ff[\u{C}] del[\u{7F}] tab[\t]\n全角[　] 半角[ ]\n".utf8))
        _ = openPathLaunch(f); editor.click(); top(); usleep(500_000)
        rec("S215 控制字符 U+0001・U+001B・U+000C・U+007F", "原版：每个画一个「･」（黄色）", "看图；文字=\(esc7(String(text.prefix(60))))", nil, shot: true); app.terminate()
    }
}
