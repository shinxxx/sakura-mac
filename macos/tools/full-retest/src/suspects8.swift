// ===== 第 8 次全面测试：可疑清单（run13/suspects.md 的 S101〜）的实测 =====
extension R6UITests {
    static let num8 = (1...300).map { "line \($0) alpha bravo charlie delta echo foxtrot golf hotel india" }.joined(separator: "\n") + "\n"
    private func startPreview8() -> Bool { _ = menu(["ファイル", "印刷プレビュー"]); return app.staticTexts["IDC_STATIC_PAGENUM"].firstMatch.waitForExistence(timeout: 8) }
    private var pageNum8: String { let e = app.staticTexts["IDC_STATIC_PAGENUM"].firstMatch; return e.exists ? (e.value as? String ?? "?") : "（没有预览）" }
    /// 翻页，看有没有闪退，页数对不对（「1/9頁」→「2/9頁」…）。按钮没有、按不到时只记录（?），要看图
    private func turn8(_ name: String, _ note: String) {
        func page() -> (now: Int, all: Int)? { let n = pageNum8.split { !$0.isNumber }.compactMap { Int($0) }; return n.count == 2 ? (n[0], n[1]) : nil }
        var log: [String] = [alive ? pageNum8 : "-"], wrong = false, unsure = false
        for (id, step) in [("IDC_BUTTON_NEXTPAGE", 1), ("IDC_BUTTON_NEXTPAGE", 1), ("IDC_BUTTON_PREVPAGE", -1), ("IDC_BUTTON_ZOOMUP", 0)] where alive {
            let b = app.buttons[id].firstMatch
            guard b.exists, let p0 = page() else { log.append("\(id) 没有"); unsure = true; continue }
            guard b.isEnabled else {	// 灰的：最后一页的「次」、第一页的「前」才对
                log.append("\(id) 灰"); if step > 0 ? p0.now < p0.all : step < 0 ? p0.now > 1 : true { wrong = true }; continue
            }
            guard b.isHittable else { log.append("\(id) 按不到"); unsure = true; continue }
            b.click(); usleep(900_000); log.append(alive ? pageNum8 : "App 没了")
            if alive { if let p1 = page() { if p1.now != p0.now + step || p1.all < p1.now { wrong = true } } else { unsure = true } }
        }
        let running = alive
        rec(name, "不闪退，翻页正常", "\(note) 页=\(log) App 状态=\(app.state.rawValue)\(running ? "" : "（没了）")", !running || wrong ? false : unsure ? nil : true, shot: true)
    }

    /// S139 (a)：预览中文件在外面被改短，重新读入后翻页
    func testU01_PreviewReload() {
        area = "u01-预览中文件变了"
        let a = write("u8pv.txt", Data(Self.num8.utf8))
        launch(newHome: true); _ = openViaPanel(a); editor.click()
        rec("准备：打开预览", "页数 > 3", pageNum8.isEmpty ? "" : "\(startPreview8()) \(pageNum8)", nil, shot: true)
        try? Data("only one line now\n".utf8).write(to: a)
        let q = dlgEl("FileUpdateQueryDialog"), asked = waitFor(timeout: 12) { self.dlgEl("FileUpdateQueryDialog").exists }
        rec("S139a 预览中文件被别的 App 改了", "原版：プレビュー中は確認しない（CAutoReloadAgent.cpp:73）", "出了更新的询问=\(asked)", !asked, shot: true)
        if asked { let b = q.buttons["IDC_BTN_RELOAD"].firstMatch; if b.exists { b.click() }; sleep(1) }
        turn8("S139a 重新读入后翻页", "重新读入=\(asked)")
        app.terminate()
        // 自动重新读入（不询问）
        try? Data(Self.num8.utf8).write(to: a); sleep(1)
        launch(["-SakuraUITestingSettings", "Common/bCheckFileTimeStamp=1"], newHome: true); _ = openViaPanel(a); editor.click(); _ = startPreview8()
        try? Data("short\n".utf8).write(to: a); sleep(1)
        if waitFor(timeout: 12, { self.dlgEl("FileUpdateQueryDialog").exists }) { let b = dlgEl("FileUpdateQueryDialog").buttons["IDC_BTN_AUTOLOAD"].firstMatch; if b.exists { b.click() }; sleep(1) }
        if alive { try? Data("shorter\n".utf8).write(to: a); sleep(6) }
        turn8("S139a 选「以後確認せず再ロード」后又改一次，再翻页", "")
        app.terminate(); try? Data(Self.num8.utf8).write(to: a)
    }

    /// S139 (b)(c)(d)：预览中从置換对话框・宏・Finder 改变文档
    func testU02_PreviewEdit() {
        area = "u02-预览中改文档"
        let a = write("u8pv2.txt", Data(Self.num8.utf8))
        launch(newHome: true); _ = openViaPanel(a); editor.click(); key("r", .command)
        let f = app.comboBoxes["replaceText"].firstMatch, ok = f.waitForExistence(timeout: 5)
        if ok { setCombo(f, "line [1-9][0-9]+ .*"); let re = app.checkBoxes["replaceRegex"].firstMatch; if re.exists { toggle(re, to: true) }
            let del = app.radioButtons["replaceTargetDeleteLine"].firstMatch; if del.exists { del.click() } }
        let pv = startPreview8()
        let all = app.buttons["replaceAll"].firstMatch, usable = all.exists && all.isEnabled && all.isHittable
        rec("S139b 开着「置換」进预览", "原版：対話框隐藏（CEditWnd.cpp:3075）", "置換=\(ok) 预览=\(pv) 预览中「すべて置換」还能按=\(usable)", !usable, shot: true)
        if usable { all.click(); sleep(2); if alive, message() != nil { _ = clickButton(["OK", "はい"]) ; sleep(1) } }
        turn8("S139b 預览中按「すべて置換」（行削除）后翻页", "按了=\(usable) 提示=\(alive ? (message() ?? "无") : "-")")
        app.terminate()
    }
    /// S139 (c)：宏在预览中改文档（App 可能闪退，所以每种单独一个测试）
    func testU02b_PreviewMacroDelete() { previewMacro8("全选删除", "Editor.PrintPreview(); Editor.SelectAll(); Editor.Delete();") }
    func testU02c_PreviewMacroInsert() { previewMacro8("插入文字", "Editor.PrintPreview(); Editor.InsText('INSERTED');") }
    private func previewMacro8(_ n: String, _ js: String) {
        area = "u02-预览中改文档"
        let a = write("u8pv2.txt", Data(Self.num8.utf8))
        launch(["-SakuraUITestingOpenPath", a.path] + autoMacro(js), newHome: true, click: false); sleep(2)
        turn8("S139c 宏：PrintPreview 后\(n)，再翻页", "")
        app.terminate()
    }
    /// S139 (d)：空的无题窗口预览中，从 Finder 打开文件
    func testU02d_PreviewFinder() {
        area = "u02-预览中改文档"
        let a = write("u8pv2.txt", Data(Self.num8.utf8))
        launch(newHome: true); let p2 = startPreview8()
        _ = openWithFinder8(a); sleep(3)
        rec("S139d 无题窗口预览中从 Finder 打开文件", "在新窗口打开，或预览关掉", "预览=\(p2) App=\(app.state.rawValue) 窗口=\(alive ? titles : []) 页=\(alive ? pageNum8 : "-")", alive, shot: true)
        if alive { turn8("S139d 之后翻页", "") }
        app.terminate()
    }
    /// S148：タブ 1 つずつがアクセシビリティ（VoiceOver・自動テスト）で見えるか
    func testU25_TabAccessibility() {
        area = "u25-タブのアクセシビリティ"
        launch(["-SakuraUITestingSettings", Self.tabs8], newHome: true); for n in ["A", "B"] { _ = openViaPanel(write("u8x\(n).txt", Data("x\n".utf8))) }
        let bar = app.descendants(matching: .any)["tabBar"].firstMatch; let d = bar.debugDescription; print("TABBAR \(d)")
        let kids = bar.children(matching: .any).allElementsBoundByIndex.map { "\($0.elementType.rawValue):\($0.identifier):\($0.label.isEmpty ? $0.title : $0.label)" }
        rec("S148 タブバーの子要素", "每个标签都是一个元素（TabBar.swift:598 的说明：タブ 1 つずつをボタンとして）", "\(kids)", kids.contains { $0.contains("tabBar.tab.") }, shot: true); app.terminate()
    }

    /// S150：横にスクロールしたときの行番号（原版 CEditView::ScrollAtH は行番号の右からだけ動かすので、行番号はいつも見える）
    func testU26_GutterScroll() {
        area = "u26-行番号と横スクロール"
        let a = write("u8wide.txt", Data(((1...30).map { "line\($0) " + String(repeating: "abcdefghij ", count: 30) }.joined(separator: "\n") + "\n").utf8))
        launch(newHome: true); _ = openViaPanel(a); editor.click(); top(); usleep(300_000)
        func gutter() -> Int { let p = app.scrollViews["editorPane"].firstMatch; guard let i = img8(p) else { return -1 }; let k = CGFloat(i.w) / p.frame.width; return i.crop(CGRect(x: 0, y: 40 * k, width: 24 * k, height: 300 * k)).find((0, 0, 255), tolerance: 70).count }
        let g0 = gutter(); key(XCUIKeyboardKey.rightArrow.rawValue, .command); usleep(600_000); let g1 = gutter()
        rec("S150 长行按 ⌘→（画面往右滚）", "行号还在左边（原版只滚正文，行号不动）", "滚动前行号的像素=\(g0) 滚动后=\(g1) 光标=\(rowCol)", g0 > 0 && g1 > g0 / 2, shot: true); app.terminate()
    }

    /// testU27 の Windows 方案の分（Windows 方案では ⌘O・⌘J が別の機能なので、起動引数で開き、メニューでジャンプする）
    func testU27b_PageKeysWindows() {
        area = "u27b-Windows 方案の Home・End・PageUp・PageDown"
        func t8() -> Int { Int(mouse("hold 0")["top"] ?? "") ?? -1 }
        let a = write("u8page.txt", Data(((1...200).map { "row\($0) alpha bravo charlie delta echo foxtrot golf hotel" }.joined(separator: "\n") + "\n").utf8))
        _ = openPathLaunch(a, ["-SakuraKeyScheme", "windows"]); editor.click()
        func jump(_ n: Int) { _ = menu(["検索", "指定行へジャンプ..."]); let jl = app.textFields["jumpLine"].firstMatch; if jl.waitForExistence(timeout: 3) { jl.doubleClick(); jl.typeText("\(n)\r"); _ = waitFor(timeout: 3) { !jl.exists } } }
        for (name, k) in [("Home", XCUIKeyboardKey.home), ("End", .end), ("PageUp", .pageUp), ("PageDown", .pageDown)] {
            for (mod, flags) in [("", XCUIElement.KeyModifierFlags()), ("⇧", .shift), ("⌃", .control)] {
                jump(100); key(XCUIKeyboardKey.rightArrow.rawValue); key(XCUIKeyboardKey.rightArrow.rawValue); usleep(300_000); let r0 = rowCol, t0 = t8()
                key(k.rawValue, flags); usleep(600_000); let r1 = rowCol, t1 = t8()
                rec("windows 方案：\(mod)\(name)", "原版的动作（行头・行末・翻页・文件头尾）", "光标 \(r0)→\(r1)，画面的开头行 \(t0)→\(t1)", r0.hasPrefix("100") ? (r0 != r1 || t0 != t1) : nil)
            }
        }
        rec("windows 方案：最后的样子", "记录", rowCol, nil, shot: true); app.terminate()
    }

    /// S153：Home・End・PageUp・PageDown（MacBook は fn＋矢印）。macOS の既定の選択子は scrollPageUp: 等（B2 で原版の命令につないだ）
    func testU27_PageKeys() {
        area = "u27-Home・End・PageUp・PageDown"
        func t8() -> Int { Int(mouse("hold 0")["top"] ?? "") ?? -1 }
        let a = write("u8page.txt", Data(((1...200).map { "row\($0) alpha bravo charlie delta echo foxtrot golf hotel" }.joined(separator: "\n") + "\n").utf8))
        for scheme in ["mac", "windows"] {
            launch(["-SakuraKeyScheme", scheme], newHome: true); _ = openViaPanel(a); editor.click()
            for (name, k) in [("Home", XCUIKeyboardKey.home), ("End", .end), ("PageUp", .pageUp), ("PageDown", .pageDown)] {
                for (mod, flags) in [("", XCUIElement.KeyModifierFlags()), ("⇧", .shift), ("⌥", .option)] {
                    if scheme == "windows" && mod == "⌥" { continue }
                    esc(); goLine(100); key(XCUIKeyboardKey.rightArrow.rawValue); key(XCUIKeyboardKey.rightArrow.rawValue); usleep(300_000); let r0 = rowCol, t0 = t8()
                    key(k.rawValue, flags); usleep(600_000); let r1 = rowCol, t1 = t8()
                    let want = scheme == "mac" && !mod.isEmpty ? "记录" : "原版的动作（行头・行末・翻页。第 8 次全面测试以后 mac 方案也一样，B2）"
                    rec("\(scheme) 方案：\(mod)\(name)", want, "光标 \(r0)→\(r1)，画面的开头行 \(t0)→\(t1)", scheme == "mac" && !mod.isEmpty ? nil : (r0 != r1 || t0 != t1))
                }
            }
            rec("\(scheme) 方案：最后的样子", "记录", rowCol, nil, shot: true); app.terminate()
        }
    }

    /// S147：まとめて表示の最後のタブを、いろいろな方法で閉じる（原版：編集の全終了・グループを閉じる 以外は (無題) を残す）
    func testU24_CloseLastTabWays() {
        area = "u24-最後のタブを閉じる"
        let a = write("u8last.txt", Data("abc\n".utf8))
        func state() -> String { let gone = app.wait(for: .notRunning, timeout: 4); return gone ? "App 退出" : "App 还在 窗口=\(titles) 标签=\(tabList8())" }
        let ways: [(String, Bool, () -> Void)] = [
            ("メニュー ファイル > 閉じる", true, { _ = self.menu(["ファイル", "閉じる"]) }),
            ("メニュー ウィンドウ > 閉じる", true, { _ = self.menu(["ウィンドウ", "閉じる"]) }),
            ("⌘W", true, { self.key("w", .command) }),
            ("タブバー右端の閉じるボタン", true, { let c = self.app.buttons["tabBar.close"].firstMatch; if c.exists { c.click() } }),
            ("メニュー ウィンドウ > すべて閉じる", true, { _ = self.menu(["ウィンドウ", "すべて閉じる"]) }),
            ("メニュー ファイル > 閉じて(無題)", true, { _ = self.menu(["ファイル", "閉じて(無題)"]) }),
            ("メニュー ファイル > グループを閉じる", false, { _ = self.menu(["ファイル", "グループを閉じる"]) }),
            ("タイトルバーの閉じるボタン（グループを閉じる）", false, { self.app.windows.firstMatch.buttons[XCUIIdentifierCloseWindow].click() })]
        for (n, stays, act) in ways {
            launch(["-SakuraUITestingSettings", Self.tabs8], newHome: true); _ = openViaPanel(a); editor.click()
            let t = tabList8(); editor.click(); act(); let s = state()
            rec("S147 \(n)", stays ? "原版：留下(無題)" : "原版：不留，App 退出", "关之前的标签=\(t) → \(s)", stays ? leftUntitled8(s, "u8last") : !s.contains("还在"), shot: s.contains("还在"))
            app.terminate()
        }
    }

    /// 关了最后一个文件以后：App 还在，那个文件的窗口没了，只有「(無題)」（光是「App 还在」的话，什么都没关掉也会算对）
    private func leftUntitled8(_ state: String, _ file: String) -> Bool { state.contains("还在") && state.contains("(無題)") && !state.contains(file) }

    /// Finder 的「このアプリケーションで開く」（open -a，和 testSys10_OpenA 相同）
    @discardableResult
    func openWithFinder8(_ u: URL) -> Bool {
        let bundle = Bundle(for: R6UITests.self).bundleURL.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Sakura Note.app")
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/open"); p.arguments = ["-a", bundle.path, u.path]
        try? p.run(); p.waitUntilExit(); return p.terminationStatus == 0
    }

    /// S111・S112：保存して閉じる
    func testU03_SaveAndClose() {
        area = "u03-保存して閉じる"
        let a = write("u8sc.txt", Data("abc\n".utf8)), b = write("u8sc2.txt", Data("second\n".utf8))
        func state() -> String { let gone = app.wait(for: .notRunning, timeout: 3); return gone ? "App 退出" : "App 还在 窗口=\(titles) 标签=\(tabList8())" }
        for (label, more) in [("标签栏关", ""), ("标签栏开", Self.tabs8)] {
            for (cmd, edit) in [("閉じる", false), ("保存して閉じる", false), ("保存して閉じる", true)] {
                launch(more.isEmpty ? [] : ["-SakuraUITestingSettings", more], newHome: true); _ = openViaPanel(a); editor.click()
                if edit { editor.typeText("Z"); usleep(300_000) }
                let en = menuEnabled(["ファイル", cmd]); _ = menu(["ファイル", cmd]); let s = state()
                // 「(無題)文書を残す」はタブバーを出しているときだけ（原版 CEditWnd の MYWM_CLOSE）。出していないときは窓が閉じる
                rec("S111 \(label)・最后一个文件・\(edit ? "修改过" : "没修改")・\(cmd)", more.isEmpty ? "原版：窗口关掉" : "原版：留下(無題)（最後のファイルを閉じたとき(無題)文書を残す）",
                    "可用=\(en.map { "\($0)" } ?? "-") \(s) 文件=\((try? String(contentsOf: a, encoding: .utf8)) ?? "-")", more.isEmpty ? s.contains("App 退出") : leftUntitled8(s, "u8sc"), shot: true)
                app.terminate(); try? Data("abc\n".utf8).write(to: a); usleep(300_000)
            }
        }
        launch(["-SakuraUITestingSettings", Self.tabs8], newHome: true); _ = openViaPanel(b); _ = openViaPanel(a); sleep(1); let before = tabList8(); editor.click()
        app.windows.firstMatch.textViews["editor"].firstMatch.click(); editor.typeText("Y"); _ = menu(["ファイル", "保存して閉じる"]); let s = state()
        rec("S111 两个标签时「保存して閉じる」", "只关这一个，留下另一个", "前=\(before) \(s) 文件=\((try? String(contentsOf: a, encoding: .utf8)) ?? "-")", s.contains("还在") && s.contains("u8sc2") && !s.contains("u8sc.txt"), shot: true)
        app.terminate()
        // S112 长时间的 Grep 进行中
        for cmd in ["閉じる", "保存して閉じる"] {
            _ = openPathLaunch(b, autoMacro("Editor.Grep('zzq9needle9qzz','*','/System/Library',1,99);")); sleep(3)
            let run = app.windows.allElementsBoundByIndex.map(\.title).description + app.dialogs.allElementsBoundByIndex.map(\.title).description
            let en = menuEnabled(["ファイル", cmd]); let c = menu(["ファイル", cmd]); let gone = app.wait(for: .notRunning, timeout: 3); let note = gone ? "" : message() ?? "无"
            rec("S112 Grep 进行中「\(cmd)」", "不关，提示「Grepの処理中です。」（或者按不了）", "进行中=\(run) 可用=\(en.map { "\($0)" } ?? "-") 按了=\(c) \(gone ? "App 退出" : "窗口=\(titles) 提示=\(note)")", gone ? false : note.contains("Grep") ? true : nil, shot: !gone)
            app.terminate()
        }
    }

    /// S113：次のウィンドウ・前のウィンドウ的顺序和范围
    func testU04_WindowOrder() {
        area = "u04-窗口切换"
        let f = ["A", "B", "C", "D"].map { write("u8w\($0).txt", Data("text \($0)\n".utf8)) }
        launch(["-SakuraUITestingSettings", Self.tabs8], newHome: true); for u in f.prefix(3) { _ = openViaPanel(u); usleep(400_000) }
        func cur() -> String { String(text.prefix(6)) }
        func go(_ c: String) -> String { _ = menu(["ウィンドウ", c]); usleep(700_000); return cur() }
        let scan = scanTabs8(), order = scan.map(\.name); func toA() { clickTabAt8(scanTabs8().first { $0.name.contains("u8wA") }?.x ?? 14); editor.click() }; toA()
        let plain = [cur(), go("次のウィンドウ"), go("次のウィンドウ"), go("次のウィンドウ")]
        rec("没移动过标签时 次のウィンドウ ×3", "A→B→C→A", "标签=\(order) \(plain)", plain.map { $0.suffix(1) } == ["A", "B", "C", "A"], shot: true)
        toA(); let mv = menu(["ウィンドウ", "タブの操作", "タブを右に移動"]); usleep(600_000); let order2 = scanTabs8().map(\.name); toA()
        let seq = [cur(), go("次のウィンドウ"), go("次のウィンドウ"), go("次のウィンドウ")]
        rec("S113 A 移到 B 右边（B A C），从 A 次のウィンドウ ×3", "按标签的顺序 A→C→B→A", "移动=\(mv) 标签=\(order2) \(seq)", seq.map { $0.suffix(1) } == ["A", "C", "B", "A"], shot: true)
        let back = [go("前のウィンドウ"), go("前のウィンドウ"), go("前のウィンドウ")]
        rec("S113 前のウィンドウ ×3", "A→B→C→A", "\(back)", back.map { $0.suffix(1) } == ["B", "C", "A"])
        // 两个组
        _ = openViaPanel(f[3]); usleep(500_000); let sep = menu(["ウィンドウ", "タブの操作", "新規グループ"]); sleep(1)
        let wins = app.windows.count; front8("u8wB")
        func front() -> String { String((app.windows.firstMatch.textViews["editor"].firstMatch.value as? String ?? "?").prefix(6)) }
        var g: [String] = [front()]; for _ in 0..<4 { _ = menu(["ウィンドウ", "次のウィンドウ"]); usleep(800_000); g.append(front()) }
        rec("S113 D 在另一个组，从 B 次のウィンドウ ×4", "只在同一组的 A・B・C 里转，不到 D", "分出去=\(sep) 窗口=\(wins) \(g)", !g.contains { $0.hasSuffix("D") }, shot: true)
        app.terminate()
        // S114 分割
        launch(["-SakuraUITestingSettings", Self.tabs8], newHome: true); for u in f.prefix(2) { _ = openViaPanel(u); usleep(400_000) }
        newDoc((1...30).map { "row \($0)" }.joined(separator: "\n")); _ = menu(["ウィンドウ", "上下に分割"]); sleep(1); let p = panes8
        rec("S114 准备：分割", "2 个窗格", "\(p.count)", p.count == 2)
        if p.count == 2 {
            p[1].click(); goLine(22); p[0].click(); goLine(4); let r0 = rowCol; _ = menu(["ウィンドウ", "次のウィンドウ"]); sleep(1)
            let r1 = rowCol, t1 = String(text.prefix(6))
            rec("S114 上面的窗格里按 次のウィンドウ", "原版：先移到下面的窗格（22 行），再按才换窗口", "\(r0) → \(r1) 正文=\(t1)", r1.contains("22"), shot: true)
        }
        app.terminate()
    }

    /// S115：常に手前に表示（两个组）
    func testU05_TopMost() {
        area = "u05-常に手前"
        let f = ["A", "B"].map { write("u8t\($0).txt", Data("text \($0)\n".utf8)) }
        launch(newHome: true); for u in f { _ = openViaPanel(u); usleep(500_000) }; apart8("u8tB.txt")
        func layers() -> String { ["u8tA.txt", "u8tB.txt"].map { n in "\(n):\(layer8(n).map { "\($0)" } ?? "找不到")" }.joined(separator: " ") }
        front8("u8tA"); let a = layers(); _ = menu(["ウィンドウ", "常に手前に表示"]); sleep(1); let b = layers()
        rec("S115 两个独立的窗口（标签关），在 A 里选「常に手前に表示」", "原版：只有 A（CEditWnd.cpp:4196，标签关时不同步）", "前=\(a) 后=\(b)", b.contains("u8tA.txt:3") && !b.contains("u8tB.txt:3"), shot: true)
        front8("u8tB"); let ch = menuChecked(["ウィンドウ", "常に手前に表示"]); _ = menu(["ウィンドウ", "常に手前に表示"]); sleep(1)
        rec("S115 在 B 里再按一次", "记录（原版：B 没有勾，按了以后 A・B 都在前面）", "B 的勾=\(ch.map { "\($0)" } ?? "-") 后=\(layers())", nil)
        app.terminate()
        // 标签开、两个组
        launch(["-SakuraUITestingSettings", Self.tabs8], newHome: true); for u in f { _ = openViaPanel(u); usleep(500_000) }; let sep = menu(["ウィンドウ", "タブの操作", "新規グループ"]); sleep(1); apart8("u8tB.txt"); front8("u8tA"); let c = layers(); _ = menu(["ウィンドウ", "常に手前に表示"]); sleep(1); let d = layers()
        rec("S115 标签开・两个组，在 A 里选「常に手前に表示」", "原版：只有 A 的组（IsSameGroup）", "分出去=\(sep) 前=\(c) 后=\(d)", d.contains("u8tA.txt:3") && !d.contains("u8tB.txt:3"), shot: true); app.terminate()
    }

    /// S116：打开过「検索」的标签关掉
    func testU06_CloseTabWithDialog() {
        area = "u06-关标签和对话框"
        let f = (1...4).map { write("u8c\($0).txt", Data("tab \($0) text\n".utf8)) }
        for (mode, how) in [("検索を Esc で閉じた後", 0), ("検索を開いたまま", 1), ("置換を開いたまま", 2)] {
            launch(["-SakuraUITestingSettings", Self.tabs8], newHome: true); for u in f { _ = openViaPanel(u); usleep(300_000) }
            var log: [String] = [], good = true
            for round in 0..<3 where alive {
                clickTabAt8(14); editor.click()
                let t0 = String(text.prefix(5)); key(how == 2 ? "r" : "f", .command); usleep(800_000)
                if how == 0 { esc(); usleep(400_000) }
                _ = menu(["ファイル", "閉じる"]); let gone = app.wait(for: .notRunning, timeout: 2)
                if gone { log.append("第\(round)次 App 退出"); good = false; break }
                usleep(500_000); let w = cgWindows().filter { $0.layer == 0 && $0.frame.height > 200 }
                let t1 = String(text.prefix(5)); log.append("\(t0)→\(t1) 标签=\(tabList8()) 看得见的窗口=\(w.map { $0.name.prefix(8) }) 对话框=\(app.comboBoxes["findText"].exists || app.comboBoxes["replaceText"].exists)")
                if t1 == t0 || t1.isEmpty || w.count != 1 || tabList8().count != 3 - round { good = false }
                _ = shot("s116-\(how)-\(round)")
            }
            rec("S116 \(mode)、标签を閉じる ×3", "显示下一个标签，标签少一个，App 不退出", log.joined(separator: " | "), good, shot: true)
            app.terminate()
        }
    }

    /// S116：検索・置換を開いたまま、タブバーの × でタブを閉じる（メニューの「閉じる」は手前の検索ウィンドウを閉じるだけ：macOS の習慣）
    func testU06b_CloseTabByButton() {
        area = "u06-关标签和对话框"
        let f = (1...4).map { write("u8c\($0).txt", Data("tab \($0) text\n".utf8)) }
        for (mode, k) in [("検索", "f"), ("置換", "r")] {
            launch(["-SakuraUITestingSettings", Self.tabs8], newHome: true); for u in f { _ = openViaPanel(u); usleep(300_000) }
            var log: [String] = [], good = true
            for round in 0..<3 where alive {
                clickTabAt8(14); editor.click(); let t0 = String(text.prefix(5)); key(k, .command); usleep(800_000); let had = app.comboBoxes["findText"].exists || app.comboBoxes["replaceText"].exists
                let c = app.buttons["tabBar.close"].firstMatch; if c.exists { c.click() } else { log.append("没有 ×"); good = false; break }
                if app.wait(for: .notRunning, timeout: 2) { log.append("第\(round)次 App 退出"); good = false; break }
                usleep(500_000); let w = cgWindows().filter { $0.layer == 0 && $0.frame.height > 200 }, t1 = String(text.prefix(5)), n = tabList8().count
                log.append("开着=\(had) \(t0)→\(t1) 标签=\(n) 大窗口=\(w.count) 对话框还在=\(app.comboBoxes["findText"].exists || app.comboBoxes["replaceText"].exists)"); _ = shot("s116b-\(mode)-\(round)")
                if !had || t1 == t0 || t1.isEmpty || n != 3 - round { good = false }
            }
            rec("S116 \(mode)を開いたまま、タブバーの × ×3", "显示下一个标签，标签少一个，App 不退出", log.joined(separator: " | "), good, shot: true)
            app.terminate()
        }
    }

    /// S117：宏 FileOpen 的第 3・4 个参数
    func testU07_MacroFileOpen() {
        area = "u07-宏FileOpen"
        let a = write("u8m1.txt", Data("first\n".utf8)), b = write("u8m2.txt", Data("second\n".utf8))
        _ = openPathLaunch(a, autoMacro("Editor.FileOpen('\(esc7(b.path))', 99, 1);")); sleep(2)
        front8("u8m2")
        // 菜单的勾 XCUITest 读不到（value 是空的），所以看标题里的「(ビューモード)」
        rec("S117 FileOpen(路径, 99, 1)", "用ビューモード打开（原版 CMacro.cpp F_FILEOPEN2）", "窗口=\(titles)", titles.contains { $0.contains("u8m2") && $0.contains("ビューモード") }, shot: true)
        app.terminate()
        _ = openPathLaunch(a, autoMacro("Editor.FileOpen('', 99, 0, '\(esc7(b.path))');")); sleep(3)
        rec("S117 FileOpen('', 99, 0, 默认的文件名)", "「開く」面板出来（原版：文件名栏里是这个名字；macOS 的面板没有这一栏）", "面板=\(app.dialogs.count + app.sheets.count) 窗口=\(titles)", nil)
        esc(); app.terminate()
    }

    /// S118：停靠的大纲和分割窗口
    func testU08_DockAndSplit() {
        area = "u08-停靠大纲和分割"
        let src = (1...12).map { "void func\($0)()\n{\n\tint a;\n}\n" }.joined(), a = write("u8o.cpp", Data(src.utf8))
        func dock() -> Bool { app.staticTexts["outlineDockTitle"].firstMatch.exists }
        func close() -> Bool { let b = app.buttons["outlineDockClose"].firstMatch; guard b.exists, b.isHittable else { return false }; b.click(); usleep(800_000); return true }
        launch(["-SakuraUITestingSettings", Self.dock8], newHome: true); _ = openViaPanel(a); editor.click()
        _ = menu(["検索", "アウトライン解析..."]); sleep(1); let d1 = dock(), c1 = close(), gone1 = !dock()
        rec("S118 对照：没分割时 打开→×", "开、关都正常", "开=\(d1) 按×=\(c1) 关掉=\(gone1)", d1 && c1 && gone1, shot: true)
        editor.click(); _ = menu(["ウィンドウ", "上下に分割"]); sleep(1); panes8.first?.click()
        _ = menu(["検索", "アウトライン解析..."]); sleep(1); let d2 = dock(), n = app.staticTexts.matching(identifier: "outlineDockTitle").count; _ = shot("s118-分割后打开")
        goLine(1); let row = app.outlines.firstMatch.staticTexts.matching(NSPredicate(format: "value CONTAINS 'func7'")).firstMatch
        if row.exists { row.doubleClick(); usleep(800_000) }; let r = rowCol
        rec("S118 关掉→分割→再打开，双击 func7", "光标到第 25 行", "停靠栏=\(d2)（标题 \(n) 个） 项目=\(row.exists) 光标=\(r)", d2 && r.contains("25"), shot: true)
        let c2 = close(), gone2 = !dock()
        rec("S118 按「×」", "大纲关掉", "按×=\(c2) 关掉=\(gone2)", c2 && gone2, shot: true)
        editor.click(); _ = menu(["検索", "アウトライン解析..."]); sleep(1); let d3 = dock(), c3 = close()
        rec("S118 再打开→×", "开、关都正常", "开=\(d3) 按×=\(c3) 关掉=\(!dock()) 窗口=\(titles)", d3 && c3 && !dock(), shot: true)
        app.terminate()
        // 别的种类：ブックマーク一覧・ファイルツリー
        for (name, path) in [("ブックマークの一覧", ["検索", "ブックマーク", "ブックマークの一覧..."]), ("ファイルツリー", ["検索", "ファイルツリー"])] {
            launch(["-SakuraUITestingSettings", Self.dock8], newHome: true); _ = openViaPanel(a); editor.click(); goLine(3); _ = menu(["検索", "ブックマーク", "ブックマーク設定・解除"])
            _ = menu(path); sleep(1); _ = close(); editor.click(); _ = menu(["ウィンドウ", "左右に分割"]); sleep(1); panes8.first?.click(); _ = menu(path); sleep(1)
            let o = dock(), c = close(); let g = !dock()
            rec("S118 \(name)：关掉→左右分割→打开→×", "关得掉", "开=\(o) 按×=\(c) 关掉=\(g)", o && c && g, shot: true)
            app.terminate()
        }
    }

    /// S119：停靠的大纲有焦点时，屏幕上方的菜单
    func testU09_DockFocusMenu() {
        area = "u09-大纲焦点和菜单"
        let a = write("u8o2.cpp", Data((1...8).map { "void func\($0)()\n{\n\tint a;\n}\n" }.joined().utf8))
        launch(["-SakuraUITestingSettings", Self.dock8], newHome: true); _ = openViaPanel(a); editor.click()
        let items = [["編集", "すべて選択"], ["編集", "貼り付け"], ["検索", "検索..."], ["検索", "アウトライン解析..."], ["検索", "ブックマーク", "ブックマーク設定・解除"], ["設定", "ミニマップを表示"], ["設定", "ビューモード"], ["設定", "タイプ別設定..."], ["ファイル", "印刷プレビュー"], ["ファイル", "閉じる"], ["ファイル", "名前を付けて保存..."], ["ウィンドウ", "上下に分割"], ["ツール", "キーマクロの記録開始"]]
        func states() -> [String: Bool] { Dictionary(uniqueKeysWithValues: items.map { ($0.joined(separator: ">"), menuEnabled($0) ?? false) }) }
        let s0 = states(); _ = menu(["検索", "アウトライン解析..."]); sleep(1)
        let row = app.outlines.firstMatch.staticTexts.matching(NSPredicate(format: "value CONTAINS 'func3'")).firstMatch; if row.exists { row.click(); usleep(500_000) }
        let s1 = states(), off = s0.keys.filter { s0[$0] == true && s1[$0] == false }.sorted()
        rec("S119 单击停靠大纲里的一项后，上方菜单栏的项目", "原版：编辑画面的命令照样能用", "项目=\(row.exists) 变灰的=\(off)", off.isEmpty, shot: true)
        // 实际按一个：大纲有焦点时从上方的菜单打开「検索」
        if row.exists { row.click(); usleep(400_000) }; let c = menu(["検索", "検索..."]); sleep(1)
        rec("S119 大纲有焦点时从上方菜单选「検索...」", "検索对话框出来", "按了=\(c) 出来=\(app.comboBoxes["findText"].exists)", app.comboBoxes["findText"].exists, shot: true)
        app.terminate()
    }

    /// S128：分割的两个窗格都显示同一行时的书签・DIFF 标记
    func testU10_MarksInBothPanes() {
        area = "u10-两个窗格的标记"
        let a = write("u8mk.txt", Data(Self.wide.utf8)), b = write("u8mk2.txt", Data(Self.wide.replacingOccurrences(of: "line3 ", with: "LINE3 ").replacingOccurrences(of: "line5 ", with: "").utf8))
        launch(newHome: true); _ = openViaPanel(a); editor.click(); _ = menu(["ウィンドウ", "上下に分割"]); sleep(1)
        let p = panes8; guard p.count == 2 else { rec("准备：分割", "2 个窗格", "\(p.count)", false); return }
        func check(_ name: String, _ act: () -> Void) {
            p[0].click(); usleep(300_000); let top0 = img8(p[0]); let before = changed8(p[1]) { act() }; let top1 = img8(p[0])
            let done = top0.flatMap { a in top1.map { diff8(a, $0).count } } ?? 0	// 上面的窗格也没变＝命令没有执行，不能算「没有残影」
            let stale = changed8(p[1]) { redraw8() }
            rec(name, "下面的窗格马上跟着变（再描画前后没有差别）", "操作时上窗格变了 \(done) 像素，下窗格变了 \(before.count) 像素；再描画后又变了 \(stale.count) 像素 范围=\(stale.box)", stale.count >= 60 ? false : done > 60 ? true : nil, shot: true)
        }
        check("S128 上面的窗格设书签") { goLine(2); _ = menu(["検索", "ブックマーク", "ブックマーク設定・解除"]); goLine(8) }
        check("S128 ブックマークの全解除") { _ = menu(["検索", "ブックマーク", "ブックマークの全解除"]) }
        check("S128 検索对话框的「該当行マーク」") { key("f", .command); let f = app.comboBoxes["findText"].firstMatch; if f.waitForExistence(timeout: 4) { setCombo(f, "alpha"); app.buttons["findMark"].firstMatch.click(); usleep(500_000) }; if app.comboBoxes["findText"].exists { esc() } }
        _ = menu(["検索", "ブックマーク", "ブックマークの全解除"])
        check("S128 DIFF差分表示") { _ = menu(["検索", "DIFF差分表示..."]); sleep(1); let e = app.textFields["IDC_EDIT_DIFF_DST"].firstMatch; if e.exists { e.click(); e.typeKey("a", modifierFlags: .command); e.typeText(b.path); app.buttons["IDOK"].firstMatch.click(); sleep(2); self.dismiss8() } }
        check("S128 差分表示の全解除") { _ = menu(["検索", "差分表示の全解除"]) }
        app.terminate()
    }

    /// S129：下面的窗格タグジャンプ → 分割解除 → 戻る
    func testU11_TagJumpBackPane() {
        area = "u11-タグジャンプバック"
        let u = Self.dir.appendingPathComponent("files/u8tag.txt")
        let a = write("u8tag.txt", Data(("\(u.path)(20,1): jump\n" + (2...40).map { "row \($0)" }.joined(separator: "\n") + "\n").utf8))
        launch(newHome: true); _ = openViaPanel(a); editor.click(); goLine(1); _ = menu(["検索", "タグジャンプ"]); usleep(700_000); let j0 = rowCol; _ = menu(["検索", "タグジャンプバック"]); usleep(700_000)
        rec("对照：不分割时 タグジャンプ→バック", "20 行 → 1 行", "\(j0) → \(rowCol)", j0.contains("20") && rc.0 == 1)
        _ = menu(["ウィンドウ", "上下に分割"]); sleep(1); let p = panes8; guard p.count == 2 else { rec("分割", "2", "\(p.count)", false); return }
        p[0].click(); goLine(35); p[1].click(); goLine(1); _ = menu(["検索", "タグジャンプ"]); usleep(800_000); let j1 = rowCol
        p[0].click(); goLine(35); let k0 = rowCol; _ = menu(["検索", "タグジャンプバック"]); sleep(1)
        rec("S129 一个窗格里タグジャンプ→点到另一个窗格→タグジャンプバック", "原版：正在用的窗格的光标到第 1 行", "跳到=\(j1) 另一个窗格 \(k0) → \(rowCol)", rc.0 == 1, shot: true)
        p[1].click(); goLine(1); _ = menu(["検索", "タグジャンプ"]); usleep(800_000)
        let off = menu(["ウィンドウ", "上下分割の解除"]); sleep(1); panes8.first { $0.isHittable }?.click(); goLine(35); let n = off ? panes8.filter { $0.isHittable }.count : -1, r1 = rowCol
        let c = menu(["検索", "タグジャンプバック"]); sleep(1)
        rec("S129 下窗格タグジャンプ→分割解除→タグジャンプバック", "看得见的窗格的光标到第 1 行", "跳到=\(j1) 解除后窗格=\(n) \(r1) → 按了=\(c) \(rowCol)", rc.0 == 1, shot: true)
        app.terminate()
    }

    /// S122：履歴の管理 开着时历史变了
    func testU12_FavoriteStale() {
        area = "u12-履歴の管理"
        let f = ["a", "b", "c", "d"].map { write("u8fav-\($0).txt", Data("fav \($0)\n".utf8)) }
        launch(newHome: true); for u in f.prefix(3) { _ = openViaPanel(u); usleep(400_000) }
        func open() -> XCUIElement { app.windows.firstMatch.textViews["editor"].firstMatch.click(); _ = menu(["設定", "履歴の管理..."]); sleep(1); return dlgEl("FavoriteDialog") }
        func rows(_ d: XCUIElement) -> [String] { let t = d.tables.allElementsBoundByIndex.first { $0.isHittable } ?? d.tables.firstMatch
            return t.tableRows.allElementsBoundByIndex.prefix(8).map { r in let c = r.checkBoxes.firstMatch; return "\((c.exists ? c.value as? Int : nil) ?? -1):\(r.staticTexts.allElementsBoundByIndex.compactMap { $0.value as? String }.joined(separator: " ").components(separatedBy: "/").last ?? "")" } }
        var d = open(); let r0 = rows(d); _ = shot("s122-1", d)
        // 给 b 打勾
        let t = d.tables.allElementsBoundByIndex.first { $0.isHittable } ?? d.tables.firstMatch
        if let r = t.tableRows.allElementsBoundByIndex.first(where: { $0.staticTexts.allElementsBoundByIndex.contains { (($0.value as? String) ?? "").contains("u8fav-b") } }) { r.checkBoxes.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5)).withOffset(CGVector(dx: 9, dy: 0)).click(); usleep(300_000) }
        let r1 = rows(d), bar = d.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0)).withOffset(CGVector(dx: 60, dy: 12))
        bar.click(forDuration: 0.3, thenDragTo: bar.withOffset(CGVector(dx: app.menuBars.firstMatch.frame.width - d.frame.width - 4 - d.frame.minX, dy: 36 - d.frame.minY))); usleep(500_000)
        // 点编辑窗口，再打开 d（历史往后挪一位），直接点面板的红色关闭按钮
        let w = documentWindow("u8fav-c.txt"); w.textViews["editor"].firstMatch.click(); usleep(400_000); let o = openViaPanel(f[3]); sleep(1)
        let cb = d.buttons[XCUIIdentifierCloseWindow]; let can = cb.exists && cb.isHittable; if can { cb.click() } else { d.click(); esc() }; sleep(1)
        d = open(); let r2 = rows(d)
        rec("S122 面板开着时又打开一个文件，再点面板的关闭按钮", "打勾的还是 u8fav-b", "开始=\(r0) 打勾后=\(r1) 面板=\(d.frame.minX) 打开 d=\(o) 关闭按钮=\(can) 再打开=\(r2)", r2.contains { $0.hasPrefix("1:") && $0.contains("u8fav-b") } && r2.filter { $0.hasPrefix("1:") }.count == 1, shot: true)
        esc(); app.terminate()
    }
}

extension R6UITests {
    /// S124・S109：背景图片的大小（DPI）和平铺的缝
    func testU13_BackgroundImage() {
        area = "u13-背景图片"
        let doc = write("u8bg.txt", Data("x\n".utf8)), m = (CGFloat(1), CGFloat(0), CGFloat(1))
        var sizes: [String: CGRect] = [:]
        for (n, dpi) in [("no-dpi", nil), ("72", 72.0), ("96", 96.0), ("300", 300.0)] as [(String, Double?)] {
            let img = png8("u8bg-\(n).png", 300, 300, m, dpi: dpi)
            _ = openPathLaunch(doc, ["-SakuraUITestingSettings", "Types(.txt)/bgImgPath=\(img.path);Types(.txt)/bgImgPos=0;Types(.txt)/bgImgRepeartX=0;Types(.txt)/bgImgRepeartY=0;Types(.txt)/bgImgOpacity=255"]); sleep(1)
            guard let i = img8(editor) else { continue }
            let f = i.find((255, 0, 255)); let s = CGFloat(i.w) / editor.frame.width
            sizes[n] = f.box; rec("S124 300×300 像素的图（\(n) dpi）", "原版按像素：4 种都一样大", "画出来 \(Int(f.box.width / s))×\(Int(f.box.height / s)) 点（\(f.count) 像素，屏幕 \(s) 倍）", nil, shot: true)
            app.terminate()
        }
        let ws = sizes.values.map { Int($0.width) }; rec("S124 四种 DPI 的大小", "相同", "\(sizes.mapValues { "\(Int($0.width))×\(Int($0.height))" })", (ws.max() ?? 0) - (ws.min() ?? 0) <= 2 && ws.count == 4 && (ws.min() ?? 0) > 50)
        // S109：101 像素・144 dpi（50.5 点）平铺
        let odd = png8("u8bg-odd.png", 101, 101, m, dpi: 144)
        _ = openPathLaunch(doc, ["-SakuraUITestingSettings", "Types(.txt)/bgImgPath=\(odd.path);Types(.txt)/bgImgPos=0;Types(.txt)/bgImgRepeartX=1;Types(.txt)/bgImgRepeartY=1;Types(.txt)/bgImgOpacity=255"]); sleep(1)
        if let i = img8(editor) {
            let r = i.crop(CGRect(x: i.w / 3, y: i.h / 3, width: i.w / 3, height: i.h / 3)); let n = r.w * r.h - r.find((255, 0, 255), tolerance: 12).count
            rec("S109 101 像素・144 dpi 的图平铺", "没有缝（中间一块全是图的颜色）", "不是图的颜色的像素 \(n) / \(r.w * r.h)", n == 0, shot: true)
        }
        app.terminate()
    }

    /// S126：メインメニューの最上位に命令を置く
    func testU14_TopLevelCommand() {
        area = "u14-最上位的命令"
        launch(newHome: true); newDoc("abc"); let w = page8("CommonSettings", "メインメニュー")
        let tree = w.outlines["IDC_TREE_RES_outline"].firstMatch, node = tree.staticTexts["ファイル(F)"].firstMatch
        let fl = w.tables.allElementsBoundByIndex.first { $0.identifier.hasPrefix("IDC_LIST_FUNC") } ?? w.tables.firstMatch
        if node.exists { node.click(); usleep(300_000) }; let fr = fl.staticTexts.element(boundBy: 0); let name = (fr.value as? String) ?? "-"; if fr.exists { fr.click(); usleep(300_000) }
        let b = w.buttons["IDC_BUTTON_INSERT"].firstMatch, can = b.exists && b.isEnabled; if can { b.click(); usleep(500_000) }
        _ = shot("s126-设定", w); let top = tree.staticTexts.allElementsBoundByIndex.prefix(4).compactMap { $0.value as? String }
        w.buttons["CommonSettingsOK"].click(); sleep(1)
        let bar = app.descendants(matching: .any)["windowMenuBar"].firstMatch
        let inWindow = bar.exists ? bar.children(matching: .any).allElementsBoundByIndex.map(\.label) : [], upper = app.menuBars.firstMatch.children(matching: .menuBarItem).allElementsBoundByIndex.map(\.title)
        let plain = name.components(separatedBy: "(").first ?? name
        rec("S126 把「\(name)」放到最上位", "原版：窗口的菜单行里显示，点了就执行", "能插=\(can) 树=\(top) 窗口菜单行=\(inWindow) 上方=\(upper)", inWindow.contains { $0.contains(plain) }, shot: true)
        app.terminate()
    }

    /// S138：260 字以上的路径
    func testU15_LongPath() {
        area = "u15-长路径"
        var rel = "files"; while (Self.dir.path + "/" + rel).count < 250 { rel += "/" + String(repeating: "long-folder-", count: 3) + "\(rel.count)" }
        let short = write("u8short.txt", Data("short\n".utf8)), long = write(String(rel.dropFirst(6)) + "/u8verylongpathfile.txt", Data("long path\n".utf8))
        launch(["-SakuraUITestingSettings", Self.tabs8], newHome: true); _ = openViaPanel(short); _ = openWithFinder8(long); sleep(2)
        let list = (app.menuBars.menuBarItems["ウィンドウ"]); list.click(); usleep(400_000); let sub = list.menus.firstMatch.menuItems["ウィンドウ一覧"].firstMatch; if sub.exists { sub.hover(); usleep(600_000) }
        let names = sub.exists ? sub.menus.firstMatch.children(matching: .menuItem).allElementsBoundByIndex.map(\.title).filter { !$0.isEmpty } : []; _ = shot("s138-menu"); closeMenu(list)
        rec("S138 路径 \(long.path.count) 字的文件，ウィンドウ一覧 菜单", "显示文件名", "窗口=\(titles.map { $0.suffix(30) }) 标签=\(tabList8()) 菜单=\(names.map { $0.suffix(40) })", names.contains { $0.contains("u8verylongpathfile") } && !names.contains { $0.contains("(無題)") }, shot: true)
        _ = menu(["ウィンドウ", "ウィンドウ一覧表示..."]); sleep(1); let d = dlgEl("WindowListDialog")
        rec("S138 ウィンドウ一覧表示 对话框", "显示文件名", d.exists ? "\(d.staticTexts.allElementsBoundByIndex.compactMap { ($0.value as? String).map { String($0.suffix(40)) } }.prefix(8))" : "没有出来", d.exists && d.staticTexts.allElementsBoundByIndex.contains { (($0.value as? String) ?? "").contains("u8verylongpathfile") }); if d.exists { _ = shot("s138-dialog", d) }
        esc(); usleep(400_000)
        let rf = recentFiles(); rec("S138 最近使ったファイル", "记录（260 字以上不进历史：第 7 次 S82 已判断）", "\(rf.map { $0.suffix(40) })", nil)
        app.terminate()
    }

    /// S104：窗口位置在画面外
    func testU16_OffScreenWindow() {
        area = "u16-窗口位置"
        let a = write("u8pos.txt", Data("abc\n".utf8)), sc = NSScreen.main?.frame ?? .zero
        for (n, o) in [("-WX=-9999 -WY=-9999", ["-WX=-9999", "-WY=-9999"]), ("-WX=99999 -WY=99999", ["-WX=99999", "-WY=99999"]), ("-WX=-9999", ["-WX=-9999"]), ("-WY=-9999", ["-WY=-9999"])] {
            launch(["-SakuraUITestingOpenPath", a.path] + o, newHome: true, click: false); sleep(1)
            let f = cgWindows().filter { $0.layer == 0 }.max { $0.frame.height < $1.frame.height }?.frame ?? .zero, bar = CGRect(x: f.minX, y: f.minY, width: f.width, height: 28), v = bar.intersection(sc)
            rec("S104 \(n)", "标题栏至少有 100×20 点在画面里（能抓住拖回来）", "窗口=\(f) 屏幕=\(sc.size) 标题栏看得见的部分=\(v.isNull ? .zero : v.size)", !v.isNull && v.width >= 100 && v.height >= 20)
            app.terminate()
        }
    }

    /// S102：帮助窗口在前面时
    func testU17_HelpInFront() {
        area = "u17-帮助在前"
        let a = write("u8h.txt", Data("abc\n".utf8)); launch(newHome: true); _ = openViaPanel(a); editor.click(); editor.typeText("M")
        func help() -> Bool { _ = menu(["ヘルプ", "ヘルプ目次"]); let w = app.windows["HelpWindow"].firstMatch; let o = w.waitForExistence(timeout: 6); if o { w.click(); usleep(400_000) }; return o }
        func st() -> String { "窗口=\(titles) 帮助=\(app.windows["HelpWindow"].exists) 提示=\(message() ?? "无")" }
        let h = help(); rec("打开帮助", "出来", "\(h) \(st())", h, shot: true)
        key("s", .command); sleep(1); rec("S102 帮助在前时 ⌘S", "记录（原版：帮助是别的 App，不会保存）", "文件=\((try? String(contentsOf: a, encoding: .utf8)) ?? "-") \(st())", nil)
        _ = help(); key("n", .command); sleep(1); let n = app.windows.matching(NSPredicate(format: "title CONTAINS '無題'")).count; rec("S102 帮助在前时 ⌘N", "出新的(無題)窗口", st(), n >= 1, shot: true)
        _ = help(); key(",", .command); sleep(1); let cs = app.windows["CommonSettings"].exists; rec("S102 帮助在前时 ⌘,", "共通設定出来", "\(cs) \(st())", cs, shot: true); if cs { esc(); usleep(500_000) }
        _ = help(); key("o", .command); sleep(2); let p = app.dialogs.firstMatch.exists || app.sheets.firstMatch.exists || app.windows["open-panel"].exists; rec("S102 帮助在前时 ⌘O", "「開く」出来", "\(p)", p); esc(); usleep(500_000)
        _ = help(); let before = titles.count; key("w", .command); sleep(1); rec("S102 帮助在前时 ⌘W", "只关帮助，编辑窗口还在", "窗口数 \(before)→\(titles.count) \(st())", !app.windows["HelpWindow"].exists && titles.count == before - 1, shot: true)
        _ = help(); let en = ["次のウィンドウ", "上下に分割"].map { "\($0)=\(menuEnabled(["ウィンドウ", $0]).map { "\($0)" } ?? "-")" } + ["編集>すべて選択=\(menuEnabled(["編集", "すべて選択"]).map { "\($0)" } ?? "-")"]; rec("S102 帮助在前时菜单的可用", "记录", "\(en)", nil)
        app.terminate()
    }

    /// S103：比较后左右并排
    func testU18_CompareTile() {
        area = "u18-比较并排"
        let a = write("u8cmpA.txt", Data("same\nAAA\n".utf8)), b = write("u8cmpB.txt", Data("same\nBBB\n".utf8))
        for (label, more) in [("两个窗口", ""), ("同一个窗口的两个标签", Self.tabs8)] {
            launch(more.isEmpty ? [] : ["-SakuraUITestingSettings", more], newHome: true); _ = openViaPanel(a); _ = openViaPanel(b); sleep(1)
            let c = menu(["検索", "ファイル内容比較..."]); sleep(1); let t = app.checkBoxes["IDC_CHECK_TILE_H"].firstMatch, te = t.exists; if te { toggle(t, to: true); app.buttons["IDOK"].firstMatch.click(); sleep(2) }; let msg = message() ?? "无"; dismiss8(); sleep(1)
            let fa = documentWindow("u8cmpA.txt").frame, fb = documentWindow("u8cmpB.txt").frame
            editor.typeText("K"); usleep(400_000); let kb = (documentWindow("u8cmpB.txt").textViews["editor"].firstMatch.value as? String ?? "").contains("K")
            rec("S103 \(label)：在 B 里比较、并排", "B（执行的一边）在左、A 在右，焦点在 B（原版 Command_COMPARE）", "按了=\(c) 选项=\(te) 提示=\(msg) A=\(fa) B=\(fb) 打字进了 B=\(kb)", fb.minX < fa.minX && kb, shot: true)
            app.terminate()
        }
    }

    /// S107：关掉最后一个窗口时的情形
    func testU19_LastWindow() {
        area = "u19-最后一个窗口"
        let a = write("u8lw.txt", Data("abc\n".utf8)); func gone(_ t: TimeInterval = 5) -> Bool { app.wait(for: .notRunning, timeout: t) }
        launch(newHome: true); editor.click(); _ = menu(["ウィンドウ", "閉じる"]); let g1 = gone(); rec("(無題) 1 个，ウィンドウ > 閉じる", "App 退出（记录）", "退出=\(g1)", nil)
        app.terminate(); launch(newHome: true); app.windows.firstMatch.buttons[XCUIIdentifierCloseWindow].click(); rec("(無題) 1 个，红色关闭按钮", "App 退出", "退出=\(gone())", nil)
        app.terminate(); launch(newHome: true); _ = openViaPanel(a); _ = menu(["設定", "共通設定..."]); sleep(1); rec("设定窗口开着时编辑窗口能不能关", "记录", "設定=\(app.windows["CommonSettings"].exists) \(titles)", nil); esc()
        // 只剩帮助窗口
        editor.click(); _ = menu(["ヘルプ", "ヘルプ目次"]); sleep(1); documentWindow("u8lw.txt").buttons[XCUIIdentifierCloseWindow].click(); let g2 = gone()
        rec("S107 帮助开着，关掉最后一个编辑窗口", "App 退出（原版：编辑窗口没了就结束）", "退出=\(g2) \(g2 ? "" : "\(titles)")", g2 || !titles.filter { $0.contains("無題") }.isEmpty, shot: !g2)
        app.terminate()
        // 閉じて開く 的面板开着，按取消
        launch(newHome: true); _ = openViaPanel(a); editor.click(); _ = menu(["ファイル", "閉じて開く..."]); sleep(2); let panel = app.dialogs.count + app.sheets.count + (app.windows["open-panel"].exists ? 1 : 0); esc(); sleep(1); let g3 = gone(2)
        rec("S108 閉じて開く → 取消", "原来的文件还开着", "面板=\(panel) 退出=\(g3) \(g3 ? "" : "\(titles)")", !g3 && titles.contains { $0.contains("u8lw") }); app.terminate()
    }

    /// S132：读入途中又打开同一个文件
    func testU20_OpenWhileLoading() {
        area = "u20-读入途中"
        let big = write("u8big.txt", Data(String(repeating: "0123456789 abcdefghij klmnopqrst\n", count: 1_500_000).utf8))
        launch(["-SakuraUITestingSettings", "Common/bNewWindow=0", "-SakuraUITestingOpenGap", "0.2"], newHome: true)
        _ = openWithFinder8(big); _ = openWithFinder8(big); _ = waitFor(timeout: 40) { self.documentWindow("u8big.txt").exists }; sleep(4)
        let n = titles.filter { $0.contains("u8big") }.count
        rec("S132 50 MB 的文件连着打开两次", "只开一个窗口", "窗口=\(titles) 提示=\(message() ?? "无")", n == 1, shot: true)
        app.terminate(); try? FileManager.default.removeItem(at: big)
    }

    /// S131・S127 和小的确认
    func testU21_Small() {
        area = "u21-小的确认"
        launch(newHome: true); let w = page8("CommonSettings", "書式"); _ = put8(w, "IDC_RADIO_DFORM_1", "on"); _ = put8(w, "IDC_EDIT_DFORM", "ggyy'年'M'月'd'日'"); usleep(300_000)
        let ex = read8(w, "IDC_EDIT_DFORM_EX"); rec("S131 日付の書式 ggyy年M月d日", "年号和年数配得上（令和8年 或 西暦26年）", ex, ex.contains("26年") && !ex.contains("令和26"), shot: true); esc(); usleep(500_000)
        // 选中时没有内容的宏
        editor.click(); let r = menu(["ツール", "キーマクロの記録開始"]); usleep(400_000); let rec1 = app.staticTexts["statusBar.rec"].firstMatch.value as? String ?? "-"; let s = menu(["ツール", "キーマクロの保存"]); sleep(1)
        rec("记录中什么也没按就「キーマクロの保存」", "没有宏时的提示或保存面板，不闪退", "记录=\(r) REC=\(rec1) 保存能按=\(s) 提示=\(message() ?? "无")", alive, shot: true); dismiss8()
        app.terminate()
        // ウィンドウ一覧：几个没保存的无题
        launch(newHome: true); editor.typeText("one"); key("n", .command); sleep(1); app.windows.firstMatch.textViews["editor"].firstMatch.click(); app.typeText("two"); _ = menu(["ウィンドウ", "ウィンドウ一覧表示..."]); sleep(1)
        let d = dlgEl("WindowListDialog"); rec("ウィンドウ一覧表示：两个没保存的无题", "两行，有「(更新)」等", d.exists ? "\(d.checkBoxes.allElementsBoundByIndex.map { $0.title }.prefix(12))" : "没有出来", d.exists && d.checkBoxes.count == 2, shot: true); if d.exists { _ = shot("u21-ウィンドウ一覧", d) }; esc(); app.terminate()
        // S127 帮助的搜索：跨行的 <style>・<script> 里的词
        launch(newHome: true); _ = menu(["ヘルプ", "ヘルプ目次"]); let h = app.windows["HelpWindow"].firstMatch
        if h.waitForExistence(timeout: 6) { let tb = h.descendants(matching: .any)["HelpTabs"].firstMatch, tab = tb.radioButtons["検索"].exists ? tb.radioButtons["検索"] : tb.tabs["検索"]; tab.click(); usleep(400_000); let f = h.descendants(matching: .any)["HelpSearchField"].firstMatch
            if f.exists { f.click(); f.typeText("margin\r"); sleep(3); rec("S127 帮助里搜索 margin", "只出正文里有这个词的页", { let r = h.descendants(matching: .any)["HelpSearchResults"].firstMatch; return "结果 \(max(r.tableRows.count, r.outlineRows.count)) 行：\(r.staticTexts.allElementsBoundByIndex.prefix(12).compactMap { $0.value as? String })" }(), nil, shot: true) } else { rec("S127", "搜索栏", "没找到", nil, shot: true) } }
        app.terminate()
    }
}

extension R6UITests {
    /// 沙盒签名的副本（和 TestFlight 版一样没有「可以读所有文件」的例外）
    /// 沙盒测试用的文件：run-full-retest.sh 做好的文件夹（tools/outside-files.py。在所有 App 的容器外面，和用户平时的文件一样）。没有时写在运行程序自己的容器里
    private var outsideDir8: String? { ProcessInfo.processInfo.environment["SAKURA_OUTSIDE_DIR"].flatMap { $0.isEmpty ? nil : $0 } }
    private func outside8(_ name: String, _ text: String) -> URL {
        outsideDir8.map { URL(fileURLWithPath: $0).appendingPathComponent(name) } ?? write(name, Data(text.utf8))
    }
    private func sandboxApp8(_ args: [String]) -> XCUIApplication? {
        guard let p = ProcessInfo.processInfo.environment["SAKURA_SANDBOX_APP"], !p.isEmpty else { return nil }
        let x = XCUIApplication(url: URL(fileURLWithPath: p)); x.launchArguments = args; x.launch(); return x
    }
    /// S144：「存在しない項目を削除」（沙盒版）
    func testU22_SandboxDeleteMissing() {
        area = "u22-沙盒删历史"
        let home = "u8sb-\(UUID().uuidString.prefix(6))", args = ["-SakuraUITesting", "YES", "-ApplePersistenceIgnoreState", "YES", "-AppleLanguages", "(ja)", "-SakuraUITestingHome", home]
        guard let x = sandboxApp8(args) else { skip("S144", "没有沙盒签名的副本（SAKURA_SANDBOX_APP）"); return }
        app = x; _ = editor.waitForExistence(timeout: 15); editor.click()
        let keep = write("u8keep.txt", Data("keep\n".utf8)), gone = write("u8gone.txt", Data("gone\n".utf8))
        let o = [openViaPanel(keep), openViaPanel(gone)]; let r0 = recentFiles(); quit(); try? FileManager.default.removeItem(at: gone); sleep(1)	// 设置和历史在正常结束时才写出
        x.launch(); _ = editor.waitForExistence(timeout: 15); editor.click(); let r1 = recentFiles()
        _ = menu(["設定", "履歴の管理..."]); sleep(1); let d = dlgEl("FavoriteDialog"); let b = d.buttons["IDC_BUTTON_DELETE_NOTFOUND"].firstMatch, can = b.exists && b.isEnabled; _ = shot("s144-1", d)
        if can { b.click(); sleep(1); _ = shot("s144-2"); _ = clickButton(["OK", "はい"]); sleep(1) }; let sk = d.staticTexts.allElementsBoundByIndex.compactMap { $0.value as? String }.filter { $0.contains("u8") }
        esc(); usleep(500_000); let r2 = recentFiles()
        rec("S144 沙盒版：重启后「存在しない項目を削除」", "只删掉真的没有了的 u8gone.txt，留下 u8keep.txt", "打开=\(o) 开始=\(r0.map { $0.suffix(20) }) 重启后=\(r1.map { $0.suffix(20) }) 按了=\(can) 列表=\(sk.map { $0.suffix(20) }) 之后=\(r2.map { $0.suffix(20) })", r2.contains { $0.contains("u8keep") } && !r2.contains { $0.contains("u8gone") }, shot: true)
        app.terminate()
    }

    /// S125：使用中（ヘルプ > コマンド一覧 > 設定系）打开プロファイルマネージャ，选别的プロファイル按「起動」→ 新开的 App 有没有收到 -PROF=。
    /// 新进程的参数由外面的脚本（run13/u23-sampler.sh 的 ps）记录，也由它结束
    func testU23_ProfileLaunch() {
        area = "u23-プロファイル起動"; let mark = Self.dir.appendingPathComponent("u23-mark.txt")
        for sandbox in [false, true] {
            let n = sandbox ? "沙盒版" : "普通的测试版"
            if sandbox {
                guard let x = sandboxApp8(["-SakuraUITesting", "YES", "-ApplePersistenceIgnoreState", "YES", "-AppleLanguages", "(ja)", "-SakuraUITestingHome", "u8pf-\(UUID().uuidString.prefix(6))"]) else { skip("S125 沙盒版", "没有沙盒签名的副本（SAKURA_SANDBOX_APP）"); return }
                app = x; _ = editor.waitForExistence(timeout: 15); editor.click()
            } else { launch(newHome: true) }
            _ = menu(["ヘルプ", "コマンド一覧"]); sleep(1); var o = false
            for g in ["設定系", "その他", "ウィンドウ系", "ファイル操作系"] where !o { let q = app.menuItems[g].firstMatch; if q.exists { q.hover(); usleep(600_000); let x = app.menuItems.matching(NSPredicate(format: "title CONTAINS 'プロファイルマネージャ'")).firstMatch; if x.exists && x.isHittable { x.click(); o = true } } }
            let m = dlgEl("ProfileManagerDialog")
            guard m.waitForExistence(timeout: 4) else { rec("S125 \(n)：准备", "对话框出来", "菜单=\(o)", nil, shot: true); app.terminate(); continue }
            m.buttons["IDC_BUTTON_PROF_CREATE"].click(); usleep(700_000); let f = dlgEl("InputDialog").textFields["IDC_EDIT_INPUT1"]; f.click(); f.typeText("Work8"); dlgEl("InputDialog").buttons["IDOK"].click(); sleep(1)
            m.staticTexts["Work8"].firstMatch.click(); usleep(300_000); try? Data("\(n)\n".utf8).write(to: mark)
            m.buttons["IDOK"].click(); sleep(6)
            let me = NSRunningApplication.runningApplications(withBundleIdentifier: sandbox ? "com.hanagumo.texteditor.sandboxtest" : "com.hanagumo.texteditor.autotest")
            rec("S125 \(n)：选 Work8 →「起動」", "另开一个 App，参数是 -PROF=Work8（看 u23-ps.txt）", "正在运行的 \(me.count) 个 pid=\(me.map(\.processIdentifier)) 窗口=\(alive ? titles : [])", nil, shot: alive)
            try? FileManager.default.removeItem(at: mark); sleep(3); app.terminate(); sleep(1)
        }
    }

    /// S158 鼠标指针的形状：原版在文字上是 I 形、行号上是箭头、选中的文字上是箭头、网址上是手（CEditView_Mouse.cpp:1030-1090）。
    /// 用 NSCursor.currentSystem 看真正显示的指针；检索画面的输入框（macOS 自己的 I 形）用来确认这个量法可靠
    func testU28_Pointer() {
        area = "u28-鼠标指针"
        func shape() -> String {
            guard let c = NSCursor.currentSystem else { return "量不到" }
            let known: [(String, NSCursor)] = [("箭头", .arrow), ("I 形", .iBeam), ("手", .pointingHand), ("张开的手", .openHand), ("十字", .crosshair)]
            let raw = "（\(Int(c.image.size.width))×\(Int(c.image.size.height)) 热点 \(c.hotSpot.x),\(c.hotSpot.y)）"
            for (n, k) in known where k.image.size == c.image.size && k.hotSpot == c.hotSpot { return n + raw }
            for (n, k) in known where k.image.tiffRepresentation != nil && k.image.tiffRepresentation == c.image.tiffRepresentation { return n + raw }
            return "其他" + raw
        }
        let u = write("u28.txt", Data(("alpha bravo charlie delta echo foxtrot golf hotel india juliet kilo\n" + "see https://example.com/path/page.html and more words after the address here\n" + String(repeating: Self.wide, count: 2)).utf8))
        launch(newHome: true); _ = openViaPanel(u); editor.click(); usleep(400_000)
        let g = grid(); func over(_ line: Int, _ col: Int) -> String { at(g, line, col).hover(); usleep(700_000); return shape() }
        let text1 = over(3, 20), number = { () -> String in editor.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 8, dy: 60)).hover(); usleep(700_000); return shape() }(), url = over(2, 15)
        at(g, 1, 9).doubleClick(); usleep(900_000); let sel = over(1, 9); editor.click(); usleep(700_000)
        key("f", .command); let find = app.comboBoxes["findText"].firstMatch; let ok = find.waitForExistence(timeout: 5); if ok { find.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5)).hover(); usleep(700_000) }; let field = shape(); if ok { esc() }
        rec("S158 检索画面的输入框上", "I 形（确认量法可靠）", field, field.hasPrefix("I 形") ? true : nil)
        // macOS が実際に出すポインターは、NSCursor.iBeam・arrow と絵の大きさが違うことがある：検索の入力欄（I 形）・ステータスバー（普通の矢印）と比べる
        app.staticTexts["statusBar.encoding"].firstMatch.hover(); usleep(700_000); let plain = shape()
        rec("S158 文字上", "I 形（和检索的输入框一样：\(field)）", text1, text1 == field); rec("S158 行号上", "箭头（原版的往右指的箭头）", number, number != field && !number.hasPrefix("量不到"))
        rec("S158 网址上", "手（原版 SetHandCursor）", url, url.hasPrefix("手")); rec("S158 选中的文字上（可以拖走）", "箭头（和状态栏上一样：\(plain)）", sel, sel == plain)
        editor.click(); XCUIElement.perform(withKeyModifiers: .command) { at(g, 1, 9).click() }; usleep(500_000); let w1 = copied(); rec("S159 ⌘＋单击单词（原版 Ctrl＋クリック＝単語選択）", "选中 bravo", w1, w1 == "bravo")
        app.terminate()
    }
    /// S167：系统设定「スクロールバーを表示：常に」（插着鼠标时也是这样）。自动测试平时用的都是「滚动时才出来」的样子，从来没看过常驻的样子
    func testU29_ScrollBarsAlways() {
        area = "u29-滚动条常驻"
        let always = ["-AppleShowScrollBars", "Always"], body = "long " + String(repeating: "abcdefghij ", count: 30) + "\n" + (2...120).map { "row\($0) alpha bravo charlie delta echo foxtrot golf" }.joined(separator: "\n") + "\n"
        func pic(_ n: String) { rec(n, "滚动条不盖住文字、没有空隙、没有错位（看图）", "滚动条=\(app.scrollBars.count) 窗格=\(panes8.count) 光标=\(rowCol)", nil, shot: true) }
        let u = write("u29.txt", Data(body.utf8))
        launch(always, newHome: true); _ = openViaPanel(u); editor.click(); top(); usleep(400_000); pic("普通"); end(); usleep(400_000); pic("文件最后"); top(); key(XCUIKeyboardKey.rightArrow.rawValue, .command); usleep(400_000); pic("长行的行末"); top()
        _ = menu(["設定", "折り返し方法", "右端で折り返す"]); usleep(600_000); pic("右端で折り返す"); _ = menu(["設定", "折り返し方法", "折り返さない"]); usleep(400_000)
        _ = menu(["設定", "ミニマップを表示"]); sleep(1); pic("ミニマップ"); _ = menu(["設定", "ミニマップを表示"]); usleep(600_000)
        _ = menu(["ウィンドウ", "縦横に分割"]); sleep(1); pic("縦横に分割"); _ = menu(["ウィンドウ", "縦横分割の解除"]); usleep(600_000); editor.click(); top()
        _ = zoomIn(200); sleep(1); pic("放大 200 %"); _ = zoomOut(); usleep(500_000)
        editor.typeText("rowx "); _ = menu(["ツール", "入力補完"]); usleep(700_000); pic("入力補完"); esc(); key("z", .command)
        _ = menu(["ファイル", "印刷プレビュー"]); sleep(2); pic("印刷プレビュー"); if app.buttons["IDCANCEL"].exists { app.buttons["IDCANCEL"].firstMatch.click(); sleep(1) }
        _ = menu(["ヘルプ", "ヘルプ目次"]); let h = app.windows["HelpWindow"].firstMatch; if h.waitForExistence(timeout: 6) { _ = shot("ヘルプ", h); h.buttons[XCUIIdentifierCloseWindow].firstMatch.click(); usleep(400_000) }
        for kind in ["CommonSettings", "TypeSettings"] {
            let w = openSettings(kind)
            for page in pages(w, "\(kind)Page_") { w.staticTexts["\(kind)Page_\(page)"].click(); usleep(500_000); _ = shot("\(kind)-\(page)", w) }
            esc(); usleep(500_000)
        }
        quit()
        launch(always + ["-SakuraUITestingSettings", Self.dock8], newHome: true); _ = openViaPanel(write("u29.c", Data(((1...60).map { "int f\($0)(void)\n{\n\treturn \($0);\n}\n" }.joined()).utf8))); editor.click(); _ = menu(["検索", "アウトライン解析..."]); sleep(1); pic("アウトライン 停靠在左边"); quit()
    }

    /// S170・S171・S173：核心库的随机测试找到的闪退，在 App 里确认
    func testU30_CoreCrash() {
        area = "u30-核心库的闪退"
        // S170 COBOL：1040 字以上的行
        let c = write("u30.cbl", Data((String(repeating: "a", count: 1500) + "\nEND.\n").utf8)); launch(newHome: true); _ = openViaPanel(c); editor.click(); _ = menu(["検索", "アウトライン解析..."]); sleep(4)
        rec("S170 COBOL：1500 文字の行をアウトライン解析", "不闪退", alive ? "没有闪退 \(outlineState())" : "App 闪退", alive); if alive { _ = shot("u30-cobol"); app.terminate() }
        // S173 乱码的行 + 正規表現。文件是 UTF-8（有 BOM），中间有 Shift_JIS 的字节
        let bad = write("u30bad.txt", Data([0xEF, 0xBB, 0xBF]) + Data("最初の行\n".utf8) + Data([0x8A, 0x8B, 0x96, 0xC6, 0x20, 0x61, 0x0A]) + Data("終わり 集\n".utf8))
        launch(newHome: true); _ = openViaPanel(bad); editor.click(); top(); let enc = encodingLabel; _ = shot("u30-乱码"); key("f", .command); sleep(1)	// top()：点窗口中间时光标到文章的最后，从那里往后找不到
        let t = app.comboBoxes["findText"].firstMatch; if t.waitForExistence(timeout: 4) { setCombo(t, "集") }
        let re = app.checkBoxes["findRegex"].firstMatch; if re.exists { toggle(re, to: true) }; _ = shot("u30-検索", app.dialogs.firstMatch.exists ? app.dialogs.firstMatch : app.windows.firstMatch)
        app.buttons["findNext"].firstMatch.click(); sleep(4)
        let row = alive ? rowCol : "-"
        rec("S173 乱码的文件里用正規表現找「集」", "找到第 3 行的「集」，不闪退", alive ? "没有闪退 光标=\(row) 编码=\(enc)" : "App 闪退（编码=\(enc) 正規表現=\(re.exists)）", alive && row.hasPrefix("3 ")); if alive { _ = shot("u30-集"); app.terminate() }
        for (n, flag) in [("同じことをマクロで", 4), ("正規表現なし（对照）", 0)] {	// 找到的行和字写在文章的最后（宏的后面点了编辑区，光标的位置不能用）
            _ = openPathLaunch(bad, autoMacro("Editor.GoFileTop(0); Editor.SearchNext('集', \(flag)); var s=Editor.GetSelectedString(0), l=Editor.GetSelectLineFrom(); Editor.GoFileEnd(0); Editor.InsText('HIT['+l+':'+s+']');")); sleep(3)
            let last = alive ? text.split(whereSeparator: \.isNewline).last.map(String.init) ?? "" : "-"
            rec("S173 \(n)", "不闪退，找到第 3 行的「集」", alive ? "没有闪退 最后一行=\(last)" : "App 闪退", alive && last == "HIT[3:集]"); if alive { app.terminate() }
        }
        // S171 すべて置換：正規表現の改行＋選択終点追加（0x04 + 0x200）。「クリップボードから貼り付ける」（0x40）も付けると、原版と同じく
        // 「キャンセル」を押すまで終わらない（App が応答せず、テストも止まる）ので、ここではしない
        let r = write("u30r.txt", Data("abc\r\ndef\r\nghi".utf8))
        for (n, flag) in [("貼り付けなし", 516)] {
            _ = openPathLaunch(r, autoMacro("Editor.SetClipboard(0,'X'); Editor.ReplaceAll('\\\\r\\\\n','X',\(flag));")); sleep(2); dismiss8(); let t1 = alive ? text : "（闪退）"; editor.click(); key("z", .command); sleep(1); let t2 = alive ? text : "（闪退）"
            rec("S171 すべて置換 \\r\\n の後に X：\(n)", "abc⏎Xdef⏎Xghi，撤销后回到原来", "\(esc7(t1)) → 撤销 \(esc7(t2))", t1 == "abc\nXdef\nXghi" && t2 == "abc\ndef\nghi", shot: alive); if alive { app.terminate() }	// text は改行を \n にそろえてある
        }
    }

    /// S177：矩形選択で最後の行（改行なし）まで → 降順 → 昇順（空行があると空の行が残って落ちる）
    func testU31_BoxSort() {
        area = "u31-矩形のソート"
        let f = write("u31.txt", Data("bb\r\n\r\naa".utf8))
        for (n, js) in [("降順", "Editor.SortDesc();"), ("降順 → 昇順", "Editor.SortDesc(); Editor.SortAsc();"), ("昇順（对照）", "Editor.SortAsc();")] {
            _ = openPathLaunch(f, autoMacro("Editor.BeginBoxSelect(); Editor.GoFileEnd(); \(js)")); sleep(2); dismiss8()
            let t = alive ? esc7(text) : "（闪退）"; if alive { editor.click(); end(); editor.typeText("Z"); usleep(500_000) }
            rec("S177 マクロで矩形選択 → \(n)", "不闪退；最后打 Z 正常", alive ? "没有闪退 排序后=\(t) 打字后=\(esc7(text)) 光标=\(rowCol)" : "App 闪退（排序后=\(t)）", alive, shot: alive); if alive { app.terminate() }
        }
        // 手で：矩形範囲選択開始 → ⌘↓ → メニューの降順・昇順
        launch(newHome: true); _ = openViaPanel(f); editor.click(); top(); let m = menu(["編集", "矩形選択", "矩形範囲選択開始"]); end(); usleep(300_000); _ = shot("u31-矩形")
        let a = menu(["編集", "整形", "選択行の降順ソート"]); sleep(1); let t1 = alive ? esc7(text) : "（闪退）"; let b = alive ? menu(["編集", "整形", "選択行の昇順ソート"]) : false; sleep(2)
        rec("S177 メニューで矩形選択 → 降順 → 昇順", "不闪退", "菜单=\(m)・\(a)・\(b) 降順后=\(t1) \(alive ? "没有闪退 昇順后=\(esc7(text))" : "App 闪退")", alive, shot: alive); if alive { app.terminate() }
    }

    /// S179：BOM のない UTF-8 の単語ファイル・キーワードヘルプの辞書（日本語入り）
    func testU32_Utf8Files() {
        area = "u32-UTF-8 的单词文件和词典"
        let doc = write("u32.txt", Data("\nprintf KW here\n".utf8))
        for (n, bom) in [("BOM なし", Data()), ("BOM 付き（对照）", Data([0xEF, 0xBB, 0xBF]))] {
            let words = write("u32words\(bom.count).txt", bom + Data("printf\nprintln\n関数\n表示する\n".utf8))
            launch(newHome: true); _ = openViaPanel(doc); editor.click(); set8("TypeSettings", "支援", [("IDC_EDIT_HOKANFILE", words.path)], "単語ファイル \(n)"); editor.click(); goLine(1); editor.typeText("pri"); let m = menu(["ツール", "入力補完"]); sleep(2)
            let h = alive ? app.tables["hokanList"].firstMatch : nil; let it = h?.exists == true ? h!.staticTexts.allElementsBoundByIndex.compactMap { $0.value as? String } : []
            rec("S179 単語ファイル（UTF-8 \(n)）で入力補完", "printf・println，不闪退", alive ? "没有闪退 菜单=\(m) 候补=\(it)" : "App 闪退", alive && it.count == 2, shot: alive); if alive { esc(); app.terminate() }
            let dic = write("u32dic\(bom.count).khp", bom + Data("; my dictionary\nKW /// 説明の文です\n".utf8))
            launch(newHome: true); _ = openViaPanel(doc); editor.click(); let w = page8("TypeSettings", "キーワードヘルプ"); let k = [put8(w, "IDC_CHECK_KEYHELP", "on"), put8(w, "IDC_EDIT_KEYHELP", dic.path)]; let ins = w.buttons["IDC_BUTTON_KEYHELP_INS"].firstMatch; if ins.isEnabled { ins.click(); sleep(1) }
            let msg = message() ?? ""; if !msg.isEmpty { _ = clickButton(["OK"]) }; put8(w, "IDC_COMBO_MENU", "末尾に表示"); let rows = w.tables["IDC_LIST_KEYHELP_table"].firstMatch.exists ? w.tables["IDC_LIST_KEYHELP_table"].firstMatch.tableRows.count : -1; _ = shot("u32-辞書\(bom.count)", w); w.buttons["TypeSettingsOK"].click(); sleep(1)
            let kw = editor.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 29 + 7 * 8, dy: 3 + 18 + 9)); editor.click(); kw.doubleClick(); usleep(300_000); let sel = alive ? copied() : ""; kw.hover(); kw.withOffset(CGVector(dx: 2, dy: 1)).hover(); sleep(2)
            let tip = alive ? app.staticTexts["keywordTip"].firstMatch : nil; let tv = tip?.exists == true ? "\(tip!.value ?? "")" : "（没有）"; if alive { _ = shot("u32-tip\(bom.count)") }
            var last: [String] = []; if alive { kw.rightClick(); usleep(800_000); let pm = popup(); last = pm.exists ? pm.menuItems.allElementsBoundByIndex.map(\.title).filter { !$0.isEmpty }.suffix(3).map { $0 } : []; _ = shot("u32-右键\(bom.count)"); esc() }
            rec("S179 キーワードヘルプの辞書（UTF-8 \(n)）で単語を選ぶ", "显示「説明の文です」，不闪退；右键菜单末尾有「キーワードの説明をクリップボードにコピー」", alive ? "没有闪退 \(k) 消息=\(msg) 行=\(rows) 选中=\(sel) 提示=\(tv) 右键末尾=\(last)" : "App 闪退（消息=\(msg) 行=\(rows)）", alive && tv.contains("説明")); if alive { app.terminate() }
        }
    }

    /// S184：壊れたバイトのある行でタグジャンプ、S182：空の文書を UTF-7 で保存、S183：2 バイトのファイルを UTF-32 で開く
    func testU33_SmallCrashes() {
        area = "u33-少见的闪退"
        let bad = write("u33bad.txt", Data("最初の行です\nabc def\n".utf8) + Data([0x61, 0x20, 0x8A, 0x8B, 0x96, 0xC6, 0x20, 0x62, 0x0A]) + Data("終わりの行です。日本語の文字をもう少し入れておく\n".utf8))
        launch(newHome: true); _ = openViaPanel(bad); editor.click(); goLine(2); let enc = encodingLabel; let m0 = menu(["検索", "タグジャンプ"]); sleep(2); dismiss8()
        rec("S184 普通の行でタグジャンプ（对照）", "不闪退", alive ? "没有闪退 编码=\(enc) 菜单=\(m0)" : "App 闪退", alive)
        if alive {
            editor.click(); goLine(3); _ = shot("u33-坏字节的行"); let m = menu(["検索", "タグジャンプ"]); sleep(3)
            rec("S184 壊れたバイトのある行でタグジャンプ（F12）", "不闪退", alive ? "没有闪退 光标=\(rowCol) 菜单=\(m)" : "App 闪退（编码=\(enc) 菜单=\(m)）", alive); if alive { dismiss8(); app.terminate() }
        }
        // S182：空の文書（開いてから名前を付けて保存。無題だと保存先が利用者のフォルダーになるので）
        for (i, c) in [("空の文書", "", "UTF-7"), ("1 文字（对照）", "a", "UTF-7"), ("空の文書を SJIS で（对照）", "", "SJIS")].enumerated() {
            let src = write("u33e\(i).txt", Data(c.1.utf8)); let name = "u33saved\(i).txt"; let out = src.deletingLastPathComponent().appendingPathComponent(name); try? FileManager.default.removeItem(at: out)
            launch(newHome: true); _ = openViaPanel(src); documentWindow(src.lastPathComponent).click(); key("s", [.command, .shift]); let sheet = app.sheets.firstMatch
            guard sheet.waitForExistence(timeout: 5) else { rec("S182 \(c.0)：保存のダイアログ", "出", "没出", nil, shot: true); if alive { app.terminate() }; continue }
            let nf = sheet.textFields["saveAsNameTextField"]; nf.click(); nf.typeKey("a", modifierFlags: .command); nf.typeText(name)
            let pop = sheet.popUpButtons["encoding"]; pop.click(); let it = pop.menuItems.matching(NSPredicate(format: "title BEGINSWITH %@", c.2)).firstMatch; if it.exists { it.click() } else { esc() }
            let chosen = "\(pop.value ?? "")"; if i == 0 { _ = shot("u33-另存为", sheet) }
            sheet.buttons["保存"].firstMatch.click(); sleep(2); if alive { _ = clickButton(["はい", "OK", "置き換え", "置き換える"]); sleep(1) }
            let size = (try? Data(contentsOf: out))?.count
            rec("S182 \(c.0) → 名前を付けて保存（\(c.2)）", "能保存，不闪退", alive ? "没有闪退 编码=\(chosen) 文件=\(size.map { "\($0) 字节" } ?? "没有")" : "App 闪退（编码=\(chosen) 文件=\(size.map { "\($0) 字节" } ?? "没有")）", alive && size != nil); if alive { app.terminate() }
        }
        // S183：開くダイアログの「CP」にチェック → UTF-32 → 2 バイトのファイル
        for (n, bytes) in [("2 バイト", [0x61, 0x62]), ("4 バイト（对照）", [0x61, 0, 0, 0])] as [(String, [UInt8])] {
            let f = write("u33cp\(bytes.count).txt", Data(bytes)); launch(newHome: true); key("o", .command); var panel: XCUIElement = app.dialogs.firstMatch
            for _ in 0..<8 { if app.dialogs.firstMatch.exists { panel = app.dialogs.firstMatch; break }; if app.windows["open-panel"].exists { panel = app.windows["open-panel"]; break }; if app.sheets.firstMatch.exists { panel = app.sheets.firstMatch; break }; usleep(500_000) }
            let cp = panel.checkBoxes["codePage"].firstMatch; let has = cp.waitForExistence(timeout: 3); if has { toggle(cp, to: true) }
            let pop = panel.popUpButtons["encoding"].firstMatch; var chosen = "（没有）"; if pop.exists { pop.click(); let it = pop.menuItems.matching(NSPredicate(format: "title CONTAINS[c] 'utf-32' OR title CONTAINS '12000'")).firstMatch; if it.waitForExistence(timeout: 3) { it.click() } else { esc() }; chosen = "\(pop.value ?? "")" }
            if bytes.count == 2 { _ = shot("u33-打开面板", panel) }
            setInput("com.apple.keylayout.ABC"); panel.typeKey("g", modifierFlags: [.command, .shift]); sleep(1); app.typeText(f.path); app.typeKey(.return, modifierFlags: []); sleep(1); app.typeKey(.return, modifierFlags: []); sleep(3)
            rec("S183 \(n)のファイルを UTF-32 で開く", "能打开（或出错误信息），不闪退", alive ? "没有闪退 编码=\(chosen) 窗口=\(titles) \(message() ?? "")" : "App 闪退（CP=\(has) 编码=\(chosen)）", alive, shot: alive); if alive { dismiss8(); app.terminate() }
        }
    }
}

extension R6UITests {
    /// 第 7 次只读了代码的两项。S62：「履歴とお気に入りの管理」で勾を入れたまま ⌘Q。S27：バックアップのフォルダーの許可を断ったとき
    func testU34_QuitAndRefuse() {
        area = "u34-没测过的几项"
        let f = ["a", "b"].map { write("u34fav-\($0).txt", Data("fav \($0)\n".utf8)) }
        func open() -> XCUIElement { app.windows.firstMatch.textViews["editor"].firstMatch.click(); _ = menu(["設定", "履歴の管理..."]); sleep(1); return dlgEl("FavoriteDialog") }
        func table(_ d: XCUIElement) -> XCUIElement { d.tables.allElementsBoundByIndex.first { $0.isHittable } ?? d.tables.firstMatch }
        func rows(_ d: XCUIElement) -> [String] { table(d).tableRows.allElementsBoundByIndex.prefix(6).map { r in let c = r.checkBoxes.firstMatch
            return "\((c.exists ? c.value as? Int : nil) ?? -1):\(r.staticTexts.allElementsBoundByIndex.compactMap { $0.value as? String }.joined(separator: " ").components(separatedBy: "/").last ?? "")" } }
        for close in [true, false] {
            launch(newHome: true); for u in f { _ = openViaPanel(u); usleep(400_000) }
            let d = open()
            if let r = table(d).tableRows.allElementsBoundByIndex.first(where: { $0.staticTexts.allElementsBoundByIndex.contains { (($0.value as? String) ?? "").contains("u34fav-b") } }) { r.checkBoxes.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5)).withOffset(CGVector(dx: 9, dy: 0)).click(); usleep(300_000) }
            let r1 = rows(d); if close { d.buttons["IDOK"].firstMatch.click(); sleep(1) }
            quit(); launch(); let r2 = rows(open()), ok = r2.contains { $0.hasPrefix("1:") && $0.contains("u34fav-b") }
            rec("S62 打勾后\(close ? "按「閉じる」" : "不关窗口")，再 ⌘Q", "下次启动时还打着勾", "打勾后=\(r1) 再启动=\(r2)", r1.contains { $0.hasPrefix("1:") } ? ok : nil, shot: true); esc(); app.terminate()
        }
        let a = write("u34b.txt", Data("v\n".utf8)), bk = Self.dir.appendingPathComponent("files/u34bk-\(UUID().uuidString.prefix(4))"); try? FileManager.default.createDirectory(at: bk, withIntermediateDirectories: true)
        launch(newHome: true); set8("CommonSettings", "バックアップ", [("IDC_CHECK_BACKUP", "on"), ("IDC_CHECK_BACKUPDIALOG", "off"), ("IDC_CHECK_BACKUPFOLDER", "on"), ("IDC_EDIT_BACKUPFOLDER", bk.path), ("IDC_CHECK_BACKUP_FOLDER_RM", "off")], "备份到别的文件夹"); _ = openViaPanel(a)
        var log: [String] = []
        for n in 1...2 {
            editor.click(); top(); editor.typeText("\(n)"); key("s", .command); sleep(2); var how: [String] = []
            for _ in 0..<5 {
                if let q = [app.dialogs["open-panel"].firstMatch, app.windows["open-panel"].firstMatch].first(where: { $0.exists }) {
                    if n == 1 { _ = shot("s27-許可", q) }
                    if let b = ["キャンセル", "CancelButton"].map({ q.buttons[$0].firstMatch }).first(where: { $0.exists }) { b.click() } else { esc() }; how.append("许可面板→取消"); sleep(1)
                } else if let m = message() { if n == 1 { _ = shot("s27-提示", app.dialogs.firstMatch) }; how.append("「\(esc7(String(m.prefix(60))))」→はい"); if !clickButton(["はい", "OK"]) { key(XCUIKeyboardKey.return.rawValue) }; sleep(1) } else { break }
            }
            log.append("第 \(n) 次：\(how.joined(separator: " → ")) 文件=\(esc7((try? String(contentsOf: a, encoding: .utf8)) ?? "?"))")
        }
        rec("S27 不许可备份的文件夹", "说明没有备份、问要不要继续；选「はい」后照常保存", log.joined(separator: "；"), ((try? String(contentsOf: a, encoding: .utf8)) ?? "").hasPrefix("21"), shot: true); app.terminate()
    }
}

extension R6UITests {
    /// S196：窓口の復元（「App を終了するときにウインドウを閉じる」がオフのとき・強制終了のあと）。
    /// ほかのテストはすべて -ApplePersistenceIgnoreState YES なので、ここだけで見る
    func testU35_Restore() {
        area = "u35-窗口恢复"
        func start(keep: Bool = true, _ settings: String = "") {
            app = XCUIApplication()
            app.launchArguments = ["-SakuraUITesting", "YES", "-NSQuitAlwaysKeepsWindows", keep ? "YES" : "NO", "-AppleLanguages", "(ja)", "-SakuraUITestingHome", home]
                + (settings.isEmpty ? [] : ["-SakuraUITestingSettings", settings])
            app.launch(); _ = editor.waitForExistence(timeout: 10); sleep(2)
        }
        func state() -> String {
            guard app.state == .runningForeground || app.state == .runningBackground else { return "App 没有运行" }
            let ws = app.windows.allElementsBoundByIndex.map { "\($0.title)@\(Int($0.frame.minX)),\(Int($0.frame.minY)) \(Int($0.frame.width))x\(Int($0.frame.height))" }
            return "\(ws.count) 个窗口：\(ws) 对话框=\(app.dialogs.count) 提示=\(message() ?? "无") 最前面：\(rowCol) \(encodingLabel) 正文=\(text.prefix(12).replacingOccurrences(of: "\n", with: "⏎"))"
        }
        func leave(_ how: String) {
            if how == "强制结束" { app.terminate() } else { quit() }
            _ = app.wait(for: .notRunning, timeout: 10); sleep(1)
        }
        let body = (1...60).map { "\($0) 行目 日本語のテキスト" }.joined(separator: "\r\n") + "\r\n"
        let a = write("u8rst-a.txt", body.data(using: .shiftJIS)!), b = write("u8rst-b.txt", Data("second file\nline2\n".utf8)), c = write("u8rst-c.txt", Data("third file\n".utf8))
        for how in ["⌘Q", "强制结束"] {
            home = "r6-\(UUID().uuidString.prefix(6))"; start()
            rec("S196 \(how) 第 1 次启动（没有要恢复的）", "1 个无题窗口", state(), nil)
            _ = openViaPanel(a); goLine(30); usleep(400_000); _ = openViaPanel(b); usleep(400_000); editor.click(); goLine(2)
            key("n", .command); sleep(1); editor.typeText("unsaved-1"); usleep(500_000)
            let before = state(); leave(how); start()
            rec("S196 \(how) 后再启动（2 个文件 + 1 个没保存的无题）", "2 个文件的窗口都恢复；不多出空窗口；位置和光标不变", "之前：\(before) ／ 之后：\(state())", nil, shot: true)
            _ = screenShotCropped("u35-\(how)-恢复后", CGRect(x: 0, y: 25, width: 1680, height: 1000))
            for name in ["もう一度開く", "再度開く", "開き直す", "OK"] where app.buttons[name].firstMatch.exists { app.buttons[name].firstMatch.click(); sleep(2); rec("S196 \(how) 按「\(name)」以后", "文件恢复", state(), nil, shot: true); break }
            let w = app.windows.matching(NSPredicate(format: "title CONTAINS 'u8rst-a'")).firstMatch
            if w.exists {
                // 窓口がぴったり重なっていて押せないので、⌃Tab で SJIS の窓口まで移る
                w.click(); for _ in 0..<6 where !encodingLabel.contains("SJIS") { app.typeKey(.tab, modifierFlags: .control); usleep(600_000) }
                usleep(300_000); let rc0 = rowCol; top(); editor.typeText("Z"); key("s", .command); sleep(2)
                let disk = (try? Data(contentsOf: a)).flatMap { String(data: $0, encoding: .shiftJIS) } ?? "读不出来"
                rec("S196 \(how) 恢复的文件能不能保存", "存得下，编码还是 SJIS", "点之后的光标=\(rc0) \(encodingLabel) 磁盘上的开头=\(disk.prefix(6).replacingOccurrences(of: "\r\n", with: "⏎")) 提示=\(message() ?? "无")", disk.hasPrefix("Z1"), shot: true)
                esc()
            }
            try? body.data(using: .shiftJIS)!.write(to: a)
            // 恢复以后再关窗口：最后一个关掉时 App 结束
            leave("⌘Q")
        }
        // 标签栏
        home = "r6-\(UUID().uuidString.prefix(6))"; start(Self.tabs8); _ = openViaPanel(a); _ = openViaPanel(b); _ = openViaPanel(c); usleep(500_000)
        let t0 = "\(state()) 标签=\(tabList8())"; leave("⌘Q"); start()
        rec("S196 标签栏打开，3 个标签，⌘Q 后再启动", "还是一个窗口 3 个标签", "之前：\(t0) ／ 之后：\(state()) 标签=\(tabList8())", nil, shot: true)
        _ = screenShotCropped("u35-标签-恢复后", CGRect(x: 0, y: 25, width: 1680, height: 1000))
        key("w", .command); sleep(1); rec("S196 恢复以后 ⌘W 关一个标签", "App 还在，其他标签还在", app.wait(for: .notRunning, timeout: 2) ? "App 退出" : "\(state()) 标签=\(tabList8())", nil, shot: true); leave("⌘Q")
        // 文件不见了
        home = "r6-\(UUID().uuidString.prefix(6))"; start(); _ = openViaPanel(b); usleep(400_000); _ = openViaPanel(c); usleep(400_000); leave("⌘Q")
        try? FileManager.default.removeItem(at: b); start()
        rec("S196 恢复时有一个文件已经删掉", "另一个恢复；有说明或者跳过", state(), nil, shot: true); esc(); leave("⌘Q")
        // 别的窗口开着时退出
        home = "r6-\(UUID().uuidString.prefix(6))"; start(); _ = openViaPanel(c); usleep(400_000); _ = menu(["検索", "アウトライン解析..."]); sleep(1); _ = menu(["設定", "共通設定..."]); sleep(1); _ = menu(["ヘルプ", "ヘルプ目次"]); sleep(1)
        let x0 = state(); leave("⌘Q"); start()
        rec("S196 开着アウトライン・共通設定・帮助时退出再启动", "没有空的、坏的窗口", "之前：\(x0) ／ 之后：\(state())", nil, shot: true)
        _ = screenShotCropped("u35-别的窗口-恢复后", CGRect(x: 0, y: 25, width: 1680, height: 1000))
        // 后始末：記録された窓口を残さない
        leave("⌘Q"); home = "r6-\(UUID().uuidString.prefix(6))"; start(keep: false); leave("⌘Q")
    }
}

extension R6UITests {
    /// S197：「すべて初期設定に戻す」の本当の再起動。測試モードでは終わるだけなので、ふつうの起動（引数は言語だけ）で見る。
    /// 設定は測試版だけの置き場所（com.hanagumo.texteditor.autotest のコンテナー）。文字は打たない（用户の入力法のまま動くため）
    func testU36_RealRestart() {
        area = "u36-真的重启"
        let id = "com.hanagumo.texteditor.autotest"
        func pids() -> [Int32] { NSRunningApplication.runningApplications(withBundleIdentifier: id).filter { !$0.isTerminated }.map(\.processIdentifier).sorted() }
        app?.terminate(); app = XCUIApplication(); app.launchArguments = ["-ApplePersistenceIgnoreState", "YES", "-AppleLanguages", "(ja)"]
        app.launch(); _ = editor.waitForExistence(timeout: 10); sleep(1)
        let bar = { (a: XCUIApplication) in a.descendants(matching: .any)["tabBar"].firstMatch.exists }
        let b0 = bar(app); let ok = menu(["設定", b0 ? "タブバーを隠す" : "タブバーを表示"]) || menu(["設定", "タブバーを表示"]); sleep(1); let b1 = bar(app)
        rec("S197 普通启动，切换标签栏", "标签栏的显示变了", "之前=\(b0) 菜单=\(ok) 之后=\(b1) 窗口=\(titles)", nil)
        let p0 = pids(); _ = menu(["設定", "共通設定..."]); let r = app.buttons["CommonSettingsResetAll"].firstMatch; _ = r.waitForExistence(timeout: 5); if r.exists { r.click() }
        let go = app.buttons["初期設定に戻して再起動"].firstMatch; let asked = go.waitForExistence(timeout: 5); shot("确认框", app.dialogs.firstMatch.exists ? app.dialogs.firstMatch : app.windows.firstMatch); if asked { go.click() }
        var log: [String] = [], last: [Int32] = []; let t0 = Date()
        while Date().timeIntervalSince(t0) < 15 {
            let p = pids(); if p != last { log.append(String(format: "%.1f 秒：%@", Date().timeIntervalSince(t0), p.map { p0.contains($0) ? "旧" : "新" }.joined(separator: "+").isEmpty ? "没有" : p.map { p0.contains($0) ? "旧" : "新" }.joined(separator: "+"))); last = p }
            usleep(100_000)
        }
        let b = XCUIApplication(bundleIdentifier: id); let alive = !pids().isEmpty; if alive { b.activate(); sleep(1) }
        rec("S197 「初期設定に戻して再起動」", "旧的结束，新的 App 自己起来，只有 1 个", "确认框=\(asked) 进程的变化=\(log) 新 App 的窗口=\(alive ? b.windows.allElementsBoundByIndex.map(\.title) : []) 标签栏=\(alive ? bar(b) : false)", nil, shot: false)
        if alive { _ = screenShotCropped("u36-重启后", CGRect(x: 0, y: 25, width: 1680, height: 1000)); b.typeKey("q", modifierFlags: .command); if !b.wait(for: .notRunning, timeout: 8) { b.terminate() } }
        rec("S197 新的 App 用 ⌘Q 结束", "结束", "还在运行的=\(pids().count)", pids().isEmpty)
    }
}

extension R6UITests {
    /// S198：タブを切り替えたとき・窓口を最小化したときに、その窓口の 検索・置換・浮いているアウトライン も隠れるか
    /// （原版 CEditWnd の WM_WINDOWPOSCHANGED → MYWM_SHOWOWNEDPOPUPS → ShowOwnedPopups：隠れて、戻ると出てくる）
    func testU37_DialogsFollowTab() {
        area = "u37-对话框跟着标签"
        let a = write("u8tab-a.c", Data("int funcA(void) {\n  line1();\n  line2();\n}\nint funcA2(void) {\n}\n".utf8)), b = write("u8tab-b.c", Data("int funcB(void) {\n  other();\n}\n".utf8))
        let screen = CGRect(x: 0, y: 25, width: 1680, height: 1000)
        func shown() -> String { "検索=\(app.comboBoxes["findText"].exists) 置換=\(app.comboBoxes["replaceText"].exists) 大纲=\(app.windows.matching(NSPredicate(format: "title CONTAINS 'C 関数' OR title CONTAINS 'C++' OR title CONTAINS 'アウトライン'")).firstMatch.exists) 窗口=\(titles)" }
        func front() -> String { let t = text; return t.contains("funcB") ? "B" : (t.contains("funcA") ? "A" : "?") }
        func swap() { _ = menu(["ウィンドウ", "次のウィンドウ"]); sleep(1) }
        func twoTabs() { launch(["-SakuraUITestingSettings", Self.tabs8], newHome: true); _ = openViaPanel(a); _ = openViaPanel(b); usleep(500_000); if front() != "A" { swap() }; editor.click(); top() }
        // 検索
        twoTabs(); key("f", .command); let f = app.comboBoxes["findText"].firstMatch; if f.waitForExistence(timeout: 5) { setCombo(f, "line"); esc() }
        let f0 = front(); key("f", .command); _ = f.waitForExistence(timeout: 5); let s0 = shown(); editor.click(); swap()
        rec("S198 标签 A 开着「検索」，换到标签 B", "原版：「検索」跟着 A 一起藏起来", "之前：正在看 \(f0) \(s0) ／ 之后：正在看 \(front()) \(shown())", nil, shot: true); _ = screenShotCropped("u37-検索-换标签后", screen)
        let n = app.buttons["findNext"].firstMatch
        if n.exists { n.click(); sleep(1); rec("S198 这时按「次を検索」", "在看得见的文件里找，或者按不到", "正在看 \(front()) \(rowCol) 提示=\(message() ?? "无") 窗口=\(titles)", nil, shot: true); _ = screenShotCropped("u37-検索-按了次を検索", screen) }
        // 置換
        twoTabs(); let r0 = front(); _ = menu(["検索", "置換..."]); let r = app.comboBoxes["replaceText"].firstMatch
        if r.waitForExistence(timeout: 5) { setCombo(r, "line"); setCombo(app.comboBoxes["replaceText2"].firstMatch, "XXXX") }
        let win = app.windows.matching(NSPredicate(format: "title CONTAINS 'u8tab'")).firstMatch; if win.exists { win.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.9)).click() }; usleep(400_000); swap()
        rec("S198 标签 A 开着「置換」，换到标签 B", "原版：「置換」跟着 A 一起藏起来", "之前：正在看 \(r0) ／ 之后：正在看 \(front()) \(shown())", nil, shot: false); _ = screenShotCropped("u37-置換-换标签后", screen)
        let all = app.buttons["replaceAll"].firstMatch
        if all.exists { all.click(); sleep(1); let m = message() ?? "无"; esc(); usleep(400_000); app.typeKey(.return, modifierFlags: []); usleep(400_000)
            let b1 = text.replacingOccurrences(of: "\n", with: "⏎"); let f1 = front(); swap(); let a1 = text.replacingOccurrences(of: "\n", with: "⏎")
            rec("S198 看着标签 B 按「すべて置換」", "不会改看不见的文件", "提示=\(m) 当时看着 \(f1)：\(b1.prefix(60)) ／ 换到另一个：\(a1.prefix(80))", !(a1 + b1).contains("XXXX"), shot: true) }
        // 浮いているアウトライン
        twoTabs(); let o0 = front(); _ = menu(["検索", "アウトライン解析..."]); sleep(1); let o1 = shown(), rows0 = outlineRows; if win.exists { win.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.9)).click() }; usleep(400_000); swap()
        rec("S198 标签 A 开着浮动的アウトライン，换到标签 B", "原版：藏起来（每个文件一个）", "之前：正在看 \(o0) \(o1) 内容=\(rows0) ／ 之后：正在看 \(front()) \(shown()) 内容=\(outlineRows)", nil, shot: false); _ = screenShotCropped("u37-大纲-换标签后", screen)
        // 最小化
        launch([], newHome: true); _ = openViaPanel(a); editor.click(); key("f", .command); _ = f.waitForExistence(timeout: 5); if win.exists { win.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.9)).click() }; usleep(400_000); key("m", .command); sleep(2)
        rec("S198 开着「検索」把窗口最小化", "原版：「検索」一起藏起来", shown() + " 能点=\(n.exists && n.isHittable)", nil); _ = screenShotCropped("u37-最小化-SCREEN", screen)
        app.terminate()
    }
}

extension R6UITests {
    /// S177：手での操作だけ（testU31 はマクロの途中で App が落ちて、そこで終わった）
    func testU31b_BoxSortByHand() {
        area = "u31b-矩形のソート（手で）"
        let f = write("u31.txt", Data("bb\r\n\r\naa".utf8))
        for second in ["昇順ソート", "Z を打つ", "⌫"] {
            launch(newHome: true); _ = openViaPanel(f); editor.click(); top(); let m = menu(["編集", "矩形選択", "矩形範囲選択開始"]); end(); usleep(400_000); let c = rowCol; if second == "昇順ソート" { _ = shot("u31b-矩形選択") }
            let a = menu(["編集", "整形", "選択行の降順ソート"]); sleep(1); let t1 = alive ? esc7(text) : "（闪退）"; if alive { _ = shot("u31b-降順后-\(second)") }
            var b = false
            if alive { switch second { case "昇順ソート": b = menu(["編集", "整形", "選択行の昇順ソート"]); case "⌫": key(XCUIKeyboardKey.delete.rawValue); b = true; default: editor.typeText("Z"); b = true } }
            sleep(2)
            rec("S177 メニューで矩形選択 → 降順ソート → \(second)", "不闪退", "矩形选择开始=\(m) 光标=\(c) 降順=\(a) 之后=\(t1) \(second)=\(b) \(alive ? "没有闪退 现在=\(esc7(text))" : "App 闪退")", alive, shot: alive); if alive { app.terminate() }
        }
    }
}

extension R6UITests {
    /// S179：単語ファイル（testU32 の「関数」「表示する」は偶然 Shift_JIS としても読めて、落ちなかった）。
    /// UTF-8・BOM なしで、Shift_JIS としては読めない文字（日本語・説明・あいう）が入っているとき
    func testU32b_WordFile() {
        area = "u32b-UTF-8 的单词文件"
        let doc = write("u32b.txt", Data("\nprintf KW here\n".utf8))
        for (n, bom, more) in [("BOM なし（英語だけ・对照）", Data(), "abc\n"), ("BOM なし（日本語あり）", Data(), "日本語\n説明\n"), ("BOM 付き（日本語あり・对照）", Data([0xEF, 0xBB, 0xBF]), "日本語\n説明\n")] {
            let words = write("u32bwords.txt", bom + Data(("printf\nprintln\n" + more).utf8))
            launch(newHome: true); _ = openViaPanel(doc); editor.click(); set8("TypeSettings", "支援", [("IDC_EDIT_HOKANFILE", words.path)], "単語ファイル \(n)"); editor.click(); goLine(1); editor.typeText("pri"); let m = menu(["ツール", "入力補完"]); sleep(2)
            let h = alive ? app.tables["hokanList"].firstMatch : nil; let it = h?.exists == true ? h!.staticTexts.allElementsBoundByIndex.compactMap { $0.value as? String } : []
            rec("S179 単語ファイル（UTF-8 \(n)）で入力補完", "printf・println，不闪退", alive ? "没有闪退 菜单=\(m) 候补=\(it)" : "App 闪退", alive && it.count == 2, shot: alive); if alive { esc(); app.terminate() }
        }
    }
}

extension R6UITests {
    /// S173：壊れたバイト（U+DCC6 など）のある行を 1 文字の正規表現で探す。落ちるかどうかは文字（下の 8 ビットが同じ）とビルドによって違うので、
    /// 下の 8 ビットが C6・8A の漢字を全部（82 × 2 字）マクロで順番に探す（testU30 の「集」1 字だけでは落ちなかった）
    func testU30b_RegexBroken() {
        area = "u30b-乱码的行用正则"
        let bad = write("u30bad.txt", Data([0xEF, 0xBB, 0xBF]) + Data("最初の行\n".utf8) + Data([0x8A, 0x8B, 0x96, 0xC6, 0x20, 0x61, 0x0A]) + Data("終わり\n".utf8))
        for (low, name) in [(0xC6, "C6"), (0x8A, "8A")] {
            let js = "var wrong='', n=0; for (var k=0x4E; k<=0x9F; k++) { var c=String.fromCharCode(k*256+\(low)); Editor.GoFileTop(0); Editor.StatusMsg(k.toString(16)); Editor.SearchNext(c, 4); var s=Editor.GetSelectedString(0); if (s.length>0 && s!=c) wrong+=k.toString(16)+' '; n++; } Editor.GoFileEnd(0); Editor.InsText('DONE n='+n+' wrong='+wrong);"
            _ = openPathLaunch(bad, autoMacro(js)); sleep(4); dismiss8()
            rec("S173 正規表現で 1 文字（下の 8 ビットが \(name) の漢字 82 字を順番に）", "不闪退，最后写出 DONE，没有找错", alive ? "没有闪退 最后一行=\(text.split(whereSeparator: \.isNewline).last.map(String.init) ?? "")" : "App 闪退", alive && text.contains("DONE") && text.hasSuffix("wrong="), shot: alive); if alive { app.terminate() }
        }
        // 手で：検索ダイアログ（正規表現）で「集」を先頭から。行が画面に出ているので、色分け（検索文字列の色）でも同じ所を通る
        launch(newHome: true); _ = openViaPanel(bad); editor.click(); top(); key("f", .command); let f = app.comboBoxes["findText"].firstMatch; if f.waitForExistence(timeout: 5) { setCombo(f, "集") }; let re = app.checkBoxes["findRegex"].firstMatch; if re.exists { toggle(re, to: true) }
        app.buttons["findNext"].firstMatch.click(); sleep(3); let note = alive ? message() : nil
        rec("S173 検索ダイアログで「集」（文書にはない字）", "找不到（出提示），不闪退", alive ? "没有闪退 光标=\(rowCol) 提示=\(note ?? "无")" : "App 闪退", alive ? (note == nil ? nil : true) : false, shot: alive); if alive { app.terminate() }
    }
}

extension R6UITests {
    /// S211：⌘Q で終わるときに落ちることがある（EditorCore.shutdown の後で設定が読まれる）。開いて閉じるのを繰り返す。
    /// 容器の SakuraMacUITest/throwlog.dylib があれば App に差し込んで、C++ の例外が投げられた場所を App の標準エラーに残す
    func testU38_QuitCrash() {
        area = "u38-退出时的闪退"
        let c = write("u38.c", Data(((1...60).map { "int f\($0)(void)\n{\n\treturn \($0);\n}\n" }.joined()).utf8))
        let log = Self.shotDir.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("throwlog.dylib"), hasLog = FileManager.default.fileExists(atPath: log.path)
        let bars = ["-AppleShowScrollBars", "Always"], dock = ["-SakuraUITestingSettings", Self.dock8]
        let kinds: [(String, [String], Bool)] = [("大纲停靠在左边＋滚动条常驻", bars + dock, true), ("大纲停靠在左边", dock, true), ("大纲浮动", [], true), ("没有大纲", bars, false)]
        var n = 0; let before = crashes
        for round in 1...5 {
            for (name, extra, outline) in kinds {
                app?.terminate(); app = XCUIApplication()
                app.launchArguments = ["-SakuraUITesting", "YES", "-ApplePersistenceIgnoreState", "YES", "-AppleLanguages", "(ja)", "-SakuraUITestingHome", "r6-\(UUID().uuidString.prefix(6))", "-SakuraUITestingOpenPath", c.path] + extra
                if hasLog { app.launchEnvironment["DYLD_INSERT_LIBRARIES"] = log.path }
                app.launch(); _ = documentWindow("u38.c").waitForExistence(timeout: 10); editor.click()
                if outline { _ = menu(["検索", "アウトライン解析..."]); usleep(1_200_000) } else { usleep(600_000) }
                print("U38 第 \(round) 轮 \(name)"); key("q", .command); n += 1
                if !app.wait(for: .notRunning, timeout: 10) { rec("S211 第 \(round) 轮 \(name)", "10 秒内结束", "还没有结束", false, shot: true); app.terminate() }
            }
        }
        sleep(3)	// 落ちた記録（XCTest の失敗）は少し遅れて届く
        rec("S211 打开、⌘Q 结束 \(n) 次", "都正常结束，不闪退", "闪退 \(crashes - before) 次（记录例外的位置=\(hasLog)）", crashes == before)
    }
}

extension R6UITests {
    /// S211 の条件：大纲・ファイルツリーを停靠＋（本文をクリックした／右端で折り返す）で ⌘Q → 落ちる。クリックの後に打つと落ちないはず
    func testU38b_QuitCrashConditions() {
        area = "u38b-退出时闪退的条件"
        let c = write("u38b.c", Data(((1...60).map { "int f\($0)(void)\n{\n\treturn \($0);\n}\n" }.joined()).utf8))
        let kinds: [(String, String, () -> Void)] = [
            ("大纲停靠＋点一下", Self.dock8, { _ = self.menu(["検索", "アウトライン解析..."]); sleep(1); self.editor.click() }),
            ("大纲停靠＋点一下以后打字、存好", Self.dock8, { _ = self.menu(["検索", "アウトライン解析..."]); sleep(1); self.editor.click(); self.editor.typeText("x"); self.key("z", .command) }),
            ("大纲停靠＋右端で折り返す（用键盘移动过）", Self.dock8, { _ = self.menu(["検索", "アウトライン解析..."]); sleep(1); self.editor.click(); _ = self.menu(["設定", "折り返し方法", "右端で折り返す"]); usleep(500_000); self.editor.typeKey(.downArrow, modifierFlags: []) }),
            ("文件树停靠＋点一下", Self.dock8, { _ = self.menu(["検索", "ファイルツリー"]); sleep(1); self.editor.click() }),
        ]
        for (name, extra, act) in kinds {
            app?.terminate(); app = XCUIApplication()
            app.launchArguments = ["-SakuraUITesting", "YES", "-ApplePersistenceIgnoreState", "YES", "-AppleLanguages", "(ja)", "-SakuraUITestingHome", "r6-\(UUID().uuidString.prefix(6))", "-SakuraUITestingOpenPath", c.path, "-SakuraUITestingSettings", extra]
            app.launch(); _ = documentWindow("u38b.c").waitForExistence(timeout: 10); act(); usleep(500_000); _ = shot("u38b-\(name)", app.windows.firstMatch)
            let before = crashes; key("q", .command); usleep(500_000); if app.sheets.firstMatch.exists || app.dialogs.firstMatch.exists { _ = clickButton(["保存しない", "いいえ(N)", "いいえ"]) }
            let ended = app.wait(for: .notRunning, timeout: 10); sleep(4); let n = crashes - before	// 闪退报告的文件夹在沙盒里读不到（一直是 0），所以用 XCTest 记下的次数
            rec("S211 \(name) → ⌘Q", "正常结束，不闪退", "结束=\(ended) 闪退 \(n) 次", ended && n == 0)
        }
    }
}

extension R6UITests {
    /// 进程内测量发现的 4 个问题，在真的 App 里确认，留下截图：S212（窗口变高后小地图的范围）、S202（保存后的圆点）、S214（保存后的粗体行号）、S213（书签的标记）
    func testU39_MiniMapAndMarks() {
        area = "u39-小地图和保存后的标记"
        let a = write("u39.txt", Data((1...160).map { "line \($0) alpha bravo charlie delta\n" }.joined().utf8))
        launch(["-SakuraUITestingSettings", "Common/bDispMiniMap=1"], newHome: true); _ = openViaPanel(a); editor.click(); top(); usleep(500_000)
        let mm = app.scrollViews["miniMap"].firstMatch	// 中の miniMapView はアクセシビリティに出ない
        func range() -> Int { guard mm.exists, let i = img8(mm) else { return -1 }; return Int(i.find((190, 230, 255), tolerance: 16).box.height) }
        func away() { goLine(150); goLine(1); top(); usleep(500_000) }
        // S212
        let h0 = Int(window.frame.height), r0 = range(); _ = shot("u39-1-一开始"); _ = menu(["ウィンドウ", "縦方向に最大化"]); sleep(1)
        let h1 = Int(window.frame.height), r1 = range(); _ = shot("u39-2-窗口拉高以后"); away(); let r2 = range(); _ = shot("u39-3-滚动一下再回来")
        rec("S212 窗口拉高以后，小地图里「看得见的范围」", "马上跟着变高", "窗口 \(h0)→\(h1) 范围 \(r0)→\(r1)，滚动一下再回来以后 \(r2)（像素）", h1 > h0 + 100 && r0 > 0 && r1 > 0 && r2 > 0 ? abs(r1 - r2) <= 6 : nil)
        // S202・S214
        let close = window.buttons[XCUIIdentifierCloseWindow]; let c0 = img8(close); goLine(3); editor.typeText("X"); usleep(500_000); let c1 = img8(close)
        key("s", .command); sleep(1); let title = titles.first ?? "", c2 = img8(close); _ = shot("u39-4-刚保存")
        func dots(_ i: Img8?) -> Int { guard let i, let c0 else { return -1 }; return i.w == c0.w && i.h == c0.h ? diff8(i, c0).count : -2 }
        rec("S202 保存以后关闭按钮里的圆点", "没有（和没改过时一样）", "标题=\(title) 和没改过时不一样的像素：打字后 \(dots(c1))，保存后 \(dots(c2))", dots(c2) >= 0 ? dots(c2) <= 4 : nil)
        func numbers() -> Img8? { img8(app.scrollViews["editorPane"].firstMatch).map { $0.crop(CGRect(x: 0, y: 0, width: 56, height: 300)) } }
        let n1 = numbers(); editor.typeKey(.downArrow, modifierFlags: []); editor.typeKey(.downArrow, modifierFlags: []); usleep(300_000); editor.typeKey(.upArrow, modifierFlags: []); editor.typeKey(.upArrow, modifierFlags: []); usleep(500_000); let n2 = numbers(); _ = shot("u39-5-保存后光标走开又回来")
        if let n1, let n2 { let d = diff8(n1, n2); rec("S214 保存以后光标行的行号", "马上变回普通（光标走开再回来也一样）", "光标走开又回来以后，行号栏变了 \(d.count) 点 \(d.box)", d.count == 0) }
        // S213
        let b0 = img8(mm); _ = menu(["検索", "ブックマーク", "ブックマーク設定・解除"]); usleep(600_000); let b1 = img8(mm); _ = shot("u39-6-设了书签"); away(); goLine(3); usleep(500_000); let b2 = img8(mm); _ = shot("u39-7-滚动一下再回来")
        if let b0, let b1, let b2 {
            let d1 = diff8(b0, b1).count, d2 = diff8(b1, b2)
            rec("S213 加书签以后的小地图", "马上出现书签的标记", "加了以后变了 \(d1) 点，滚动一下再回来以后又变了 \(d2.count) 点 \(d2.box)", d1 == 0 && d2.count == 0 ? nil : d1 > 0 && d2.count == 0)	// 两次都没变：标记根本没画出来，要看图
        } else { rec("S213 加书签以后的小地图", "马上出现书签的标记", "量不到（没有小地图的图）", nil) }
        app.terminate()
    }

    /// S222：选了单词・一行・检索找到以后，用 Shift 扩大选择的起点（原版：起点是一段范围，检索后是找到的字的开头）
    func testU40_ShiftAfterPick() {
        area = "u40-选了单词或一行以后用 Shift 扩大"
        let a = write("u40.txt", Data((1...30).map { String(format: "line%02d alpha bravo charlie delta echo foxtrot golf hotel india\n", $0) }.joined().utf8))
        launch(newHome: true); _ = openViaPanel(a); editor.click(); top(); let g = grid()
        func number(_ l: Int) -> XCUICoordinate { editor.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: max(3, g.x0 / 3), dy: g.y0 + (CGFloat(l) - 0.5) * g.h)) }
        func shift(_ c: XCUICoordinate) { XCUIElement.perform(withKeyModifiers: .shift) { c.click() }; usleep(500_000) }
        func numbers(_ s: String) -> String { s.components(separatedBy: "\n").filter { !$0.isEmpty }.map { String($0.prefix(6)) }.joined(separator: " ") }
        /// 真的选中了吗：打一个字换掉选中的地方，再撤销（只看 ⌘C 不行：没有选择时 ⌘C 也复制光标的那一行）
        func gone() -> String { let all = (1...30).map { String(format: "line%02d", $0) }; editor.typeText("@"); usleep(400_000); let t = text; key("z", .command); usleep(400_000); return all.filter { !t.contains($0) }.joined(separator: " ") }
        number(10).click(); usleep(600_000); var c = copied(); let g10 = gone(); rec("点第 10 行的行号", "选中第 10 行", "⌘C 得到 \(c)；打一个字以后没了的行：\(g10)", c.hasPrefix("line10 alpha") && !c.contains("line11") && g10 == "line10"); sleep(1)
        number(10).click(); usleep(600_000); shift(number(5)); _ = shot("u40-1-点第10行的行号再按住Shift点第5行"); c = copied()
        rec("S222 点第 10 行的行号，再按住 ⇧ 点第 5 行的行号", "第 5〜10 行（原版）", numbers(c), c.hasPrefix("line05") && c.contains("line10 alpha bravo charlie")); sleep(1)
        number(5).click(); usleep(600_000); shift(number(10)); c = copied()
        rec("从上往下：点第 5 行的行号，再按住 ⇧ 点第 10 行的行号", "第 5〜9 行（原版也是到第 10 行的开头）", numbers(c), c.hasPrefix("line05") && c.contains("line09") && !c.contains("line10")); sleep(1)
        number(10).click(); usleep(600_000); editor.typeKey(.upArrow, modifierFlags: .shift); usleep(300_000); _ = shot("u40-1b-点第10行的行号再按Shift上"); let g10b = gone()
        rec("S222 点第 10 行的行号，再按 ⇧↑ 一次", "还是选中第 10 行（原版）", "打一个字以后没了的行：\(g10b)", g10b == "line10"); sleep(1)
        _ = shot("u40-0-格子"); at(g, 7, 9).doubleClick(); usleep(600_000); c = copied(); rec("双击第 7 行的 alpha", "alpha", c, c == "alpha"); sleep(1)
        at(g, 7, 9).doubleClick(); usleep(600_000); editor.typeKey(.leftArrow, modifierFlags: [.command, .shift]); usleep(400_000); _ = shot("u40-2-双击alpha再按Shift行頭"); c = copied()
        rec("S222 双击 alpha，再按 ⇧⌘←（行頭）", "line07 alpha（原版）", c, c == "line07 alpha"); sleep(1)
        at(g, 7, 9).doubleClick(); usleep(600_000); shift(at(g, 6, 8)); c = copied()
        rec("S222 双击第 7 行的 alpha，再按住 ⇧ 点第 6 行的 alpha 前面", "到第 7 行的 alpha 为止都选中（原版）", c.replacingOccurrences(of: "\n", with: "⏎"), c.hasSuffix("line07 alpha")); sleep(1)
        editor.click(); top(); _ = menu(["検索", "検索..."]); sleep(1); let combo = app.comboBoxes["findText"].firstMatch
        if combo.waitForExistence(timeout: 4) { combo.click(); app.typeKey("a", modifierFlags: .command); app.typeText("bravo\r"); usleep(800_000) }
        if app.dialogs.count > 0 { esc(); usleep(400_000) }
        c = copied(); let found = c; sleep(1); editor.typeKey(.rightArrow, modifierFlags: [.command, .shift]); usleep(400_000); _ = shot("u40-3-检索bravo找到以后按Shift行末"); c = copied()
        rec("S222 检索找到 bravo 以后，按 ⇧⌘→（行末）", "从 bravo 到行末（原版）", "找到时选中「\(found)」，按了以后「\(c)」", found == "bravo" ? c == "bravo charlie delta echo foxtrot golf hotel india" : nil); app.terminate()
    }

    /// S223：「矩形範囲選択開始」（⇧F6）・「範囲選択開始」（F6）のあと ⌘C：原版は選択のロックを外す（次の矢印キーで選択をやめる）
    func testU41_CopyKeepsLock() {
        area = "u41-开始选择以后复制"
        let a = write("u41.txt", Data((1...12).map { String(format: "%02d abcdefgh ijklmnop\n", $0) }.joined().utf8))
        launch(newHome: true); _ = openViaPanel(a); editor.click()
        func press(_ k: XCUIKeyboardKey, _ n: Int = 1) { for _ in 0..<n { editor.typeKey(k, modifierFlags: []); usleep(150_000) } }
        func go() { esc(); usleep(300_000); top(); press(.downArrow); press(.rightArrow, 3) }	// 第 2 行的 a 前面
        func one(_ s: String) -> String { s.hasSuffix("\n") ? String(s.dropLast()).replacingOccurrences(of: "\n", with: "⏎") + "⏎" : s.replacingOccurrences(of: "\n", with: "⏎") }
        func whole() -> String { key("a", .command); usleep(300_000); return copied() }
        go(); let ok = menu(["編集", "矩形選択", "矩形範囲選択開始"]); usleep(400_000); press(.rightArrow, 3); press(.downArrow, 2); var c = copied()
        rec("「矩形範囲選択開始」→ →3 次、↓2 次，⌘C", "abc 三行", ok ? one(c) : "菜单点不到", c.hasPrefix("abc\nabc\nabc")); _ = shot("u41-1-框选第2到4行的abc按了复制")
        press(.downArrow); _ = shot("u41-2-复制以后按一次↓"); c = copied()
        rec("S223 复制以后按一次 ↓", "选择取消，光标到第 5 行（原版）：⌘C 复制整行 05 …", one(c), c.hasPrefix("05 abcdefgh")); sleep(1)
        go(); _ = menu(["編集", "矩形選択", "矩形範囲選択開始"]); usleep(400_000); press(.rightArrow, 3); press(.downArrow, 2); _ = copied(); press(.downArrow, 2); key("v", .command); usleep(500_000); _ = shot("u41-3-复制以后按两次↓再贴付")
        let t = whole().components(separatedBy: "\n"); let l5 = t.count > 4 ? t[4] : "?", l6 = t.count > 5 ? t[5] : "?"
        rec("S223 复制以后按两次 ↓，再按 ⌘V", "第 5 行不变，第 6〜8 行各多一个 abc（原版）", "第 5 行「\(l5)」，第 6 行「\(l6)」", l5 == "05 abcdefgh ijklmnop" && l6 == "06 abcabcdefgh ijklmnop"); key("z", .command); usleep(400_000)
        go(); editor.typeKey(.F6, modifierFlags: []); usleep(400_000); press(.downArrow); c = copied(); rec("F6「範囲選択開始」→ ↓，⌘C", "选中 1 行多", one(c), c.hasPrefix("abcdefgh ijklmnop\n03 "))
        press(.downArrow); _ = shot("u41-4-F6选择复制以后按一次↓"); c = copied()
        rec("S223 F6 选择、复制以后按一次 ↓", "选择取消，光标到第 4 行（原版）：⌘C 复制整行 04 …", one(c), c.hasPrefix("04 abcdefgh")); app.terminate()
    }
}

extension R6UITests {
    /// S228：最後の行（改行なし）より下をクリック・ドラッグしたとき：原版は文書の末尾、Mac 版はマウスの桁（最後の行の途中）
    func testU42_BelowLastLine() {
        area = "u42-最后一行下面的空白处"
        let body = (1...5).map { String(format: "line%02d alpha bravo charlie delta echo foxtrot golf hotel", $0) }.joined(separator: "\n")
        let a = write("u42.txt", Data(body.utf8)), b = write("u42nl.txt", Data((body + "\n").utf8)), n = body.components(separatedBy: "\n").last!.count + 1
        launch(newHome: true); _ = openViaPanel(a); editor.click(); let g = grid(), head = at(g, 1, 1).withOffset(CGVector(dx: -g.w * 0.3, dy: 0))	// 第 1 行的开头（第 1 个字的左半边）
        at(g, 10, 12).click(); usleep(600_000); var p = rc; _ = shot("u42-1-点最后一行下面的空白处")
        rec("S228 最后一行没有换行：点下面的空白处（第 10 行的位置，第 12 桁）", "光标到文章的最后（5 行 \(n) 桁，原版）", "\(p.0) 行 \(p.1) 桁", p == (5, n)); sleep(1)
        head.click(forDuration: 0.15, thenDragTo: at(g, 10, 12)); usleep(600_000); _ = shot("u42-2-从开头拖到下面的空白处"); var c = copied()
        rec("S228 从第 1 行的开头拖到下面的空白处，⌘C", "选到文章的最后（原版）", "\(c.count) 字，最后是「\(c.suffix(12))」", c.hasPrefix("line01") ? c == body : nil); sleep(1)
        head.click(); usleep(600_000); XCUIElement.perform(withKeyModifiers: .shift) { at(g, 10, 12).click() }; usleep(500_000); c = copied()
        rec("S228 第 1 行的开头点一下，再按住 ⇧ 点下面的空白处，⌘C", "选到文章的最后（原版）", "\(c.count) 字，最后是「\(c.suffix(12))」", c.hasPrefix("line01") ? c == body : nil); sleep(1)
        head.click(); usleep(600_000); at(g, 10, 12).doubleClick(); usleep(600_000); c = copied(); _ = shot("u42-3-双击下面的空白处")
        rec("S228 双击下面的空白处，⌘C", "不选字（原版：⌘C 复制整行）", c.replacingOccurrences(of: "\n", with: "⏎"), c.hasPrefix("line05")); sleep(1)
        _ = openViaPanel(b); editor.click(); usleep(400_000); at(g, 10, 12).click(); usleep(600_000); p = rc
        rec("最后有换行时：点下面的空白处（对照）", "光标到文章的最后（6 行 1 桁）", "\(p.0) 行 \(p.1) 桁", p == (6, 1)); app.terminate()
    }

    /// S231：COBOL のアウトライン解析（固定長の配列 1024 字に長さを見ないで入れる。原版と同じコード）
    func testU43_CobolLongLine() {
        area = "u43-COBOL 很长的一行"
        for n in [900, 1100] {
            let f = write("u43-\(n).cbl", Data(("000100 IDENTIFICATION DIVISION.\n000200 " + String(repeating: "A", count: n) + "\n000300 MAIN SECTION.\n").utf8))
            launch(newHome: true); _ = openViaPanel(f); editor.click(); let m = menu(["検索", "アウトライン解析..."]); sleep(3); if alive { _ = shot("u43-\(n) 字") }
            rec("S231 有一行 \(n) 字的 .cbl 文件 → アウトライン解析", "不闪退", alive ? "没有闪退 菜单=\(m)" : "App 闪退（菜单=\(m)）", alive ? (m ? true : nil) : false); if alive { app.terminate() }
        }
    }

    /// 第 2 段の一覧で実行できなかった項目（システムのパネルが前に残っていた）：変換 > 空白→TAB
    func testU44_SpaceToTab() {
        area = "u44-空白→TAB"
        launch(newHome: true); _ = openViaPanel(write("u44.txt", Data("        x        y\n    z\nab  c\n".utf8))); editor.click()
        key("a", .command); usleep(300_000); let e = menuEnabledPath(["変換", "空白→TAB"]), m = menu(["変換", "空白→TAB"]); usleep(600_000); _ = shot("u44-空白→TAB"); key("a", .command); usleep(300_000)
        let c = copied(); rec("変換 > 空白→TAB（TAB 4 桁，全选）", "\\t\\tx\\t\\ty …（原版）", "可用=\(e.map { "\($0)" } ?? "?") 点到=\(m) 结果=\(c.replacingOccurrences(of: "\t", with: "\\t").replacingOccurrences(of: "\n", with: "⏎"))", m ? c.hasPrefix("\t\tx\t") : nil); app.terminate()
    }

    /// S238：HTML のアウトライン解析。いちばん外側に <p>…</p> があると、階層が -1 になって配列の前を読み書きする（落ちるかどうかは運）。
    /// ① アウトライン解析を中身を変えながら 2000 回、② アウトラインを左にドッキングして「保存 → 開き直す」を 500 回（開き直すたびに自動で解析される。
    /// 起動引数で開いたファイルには保存できないので、App の tmp フォルダーに名前を付けて保存してから）
    func testU45_HtmlTopLevelP() {
        area = "u45-HTML 最外层的 p"
        let docs = "function D(i){ var w='', k=i%11; for (var j=0;j<k;j++) w+='xyz '; var t=['<p>a'+w+'</p>\\r\\n<p>'+w+'</p>\\r\\n','<h1>t</h1>\\r\\n<p>'+w+'</p>\\r\\n<h2>u</h2>\\r\\n<p>c</p>\\r\\n','<p>'+w+'</p>\\r\\n<ul><li>'+w+'</li></ul>\\r\\n<p>c</p>\\r\\n','<p></p>\\r\\n<div>'+w+'</div>\\r\\n','<div>\\r\\n<p>'+w+'</p>\\r\\n</div>\\r\\n<p>c</p>\\r\\n<p>d</p>\\r\\n']; return t[i%5]; }"
        let one = "Editor.SelectAll(); Editor.Delete(); Editor.InsText(D(i)); Editor.SetClipboard(0,'N'+i);"
        let kinds: [(String, [String], String)] = [
            ("アウトライン解析 2000 回", [], "for (var i=0;i<2000;i++) { \(one) Editor.ChangeType(15); Editor.Outline(0); Editor.ChangeType(4); Editor.Outline(0); }"),
            ("停靠的大纲：保存 → 開き直す 500 回", ["-SakuraUITestingSettings", Self.dock8], "Editor.FileSaveAs('\(esc7(containerTmp))/u45-\(UUID().uuidString.prefix(5)).html',4,0); Editor.Outline(0); for (var i=0;i<500;i++) { \(one) Editor.FileSave(); Editor.FileReopen(4); }")]
        for (k, (name, extra, body)) in kinds.enumerated() {
            let a = write("u45-\(k).html", Data("<p>a</p>\n<p>b</p>\n".utf8)), pb = NSPasteboard(name: NSPasteboard.Name("jp.sakura-editor.uitesting")); pb.clearContents()
            _ = openPathLaunch(a, autoMacro("\(docs) \(body) Editor.SetClipboard(0,'DONE');") + extra); let t0 = Date()
            while alive, pb.string(forType: .string) != "DONE", Date().timeIntervalSince(t0) < 240 { usleep(500_000) }
            let last = pb.string(forType: .string) ?? "无", sec = Int(Date().timeIntervalSince(t0)); if alive { _ = shot("u45-\(k)") }
            rec("S238 \(name)", "不闪退，最后写出 DONE", alive ? "没有闪退 最后=\(last)（\(sec) 秒）" : "App 闪退（第 \(last) 篇，\(sec) 秒）", alive && last == "DONE"); app.terminate()
        }
    }

    /// S239：Grep の「対象ファイル」のワイルドカード。Windows の「?」は名前の終わりでは「文字なし」にも合う（*.htm? は .htm も探す）。
    /// 「Makefile.*」は拡張子のない Makefile に合わない
    func testU46_GrepWildcard() {
        area = "u46-Grep 的文件名条件"
        var folder = ""
        for n in ["a.htm", "b.html", "c.xls", "d.xlsx", "Makefile", "Makefile.txt"] { folder = write("u46/\(n)", Data("needle\n".utf8)).deletingLastPathComponent().path }
        for (i, (spec, want)) in [("*.htm?", "a.htm b.html"), ("*.xls?", "c.xls d.xlsx"), ("Makefile.*", "Makefile.txt")].enumerated() {
            launch(["-GREPMODE", "-GKEY=needle", "-GFILE=\(spec)", "-GFOLDER=\(folder)", "-GOPT=P"], newHome: true, click: false)
            let v = app.windows.matching(NSPredicate(format: "title BEGINSWITH 'needle'")).firstMatch.textViews["editor"]
            _ = waitFor(timeout: 10) { (v.value as? String)?.contains("個が検索されました") == true }; _ = shot("u46-\(i + 1)")
            let t = (v.value as? String ?? "").replacingOccurrences(of: "\r", with: "\n")
            let got = t.components(separatedBy: "\n").filter { $0.contains("(1,1)") }.map { ($0.components(separatedBy: "(1,1)")[0] as NSString).lastPathComponent }.sorted().joined(separator: " ")
            rec("S239 対象ファイル「\(spec)」", "找到 \(want)（原版）", "找到 \(got.isEmpty ? "（没有）" : got)", got == want); app.terminate()
        }
    }

    /// S240：空行・空白だけを選んで「uudecodeして保存」。先頭の空白を飛ばすと行がなくなり、NULL のまま頭の行を調べて落ちる
    func testU47_UudecodeBlank() {
        area = "u47-uudecodeして保存"
        for (name, text, sel) in [("只选中 1 个空行", "abc\n\n\ndef\n", 1), ("只选中空格", "    \nabc\n", 0), ("选中普通的文字（对照）", "abc\ndef\n", 0)] {
            launch(newHome: true); _ = openViaPanel(write("u47-\(name.count).txt", Data(text.utf8))); editor.click(); key(XCUIKeyboardKey.upArrow.rawValue, .command); usleep(300_000)
            if sel == 1 { key(XCUIKeyboardKey.downArrow.rawValue); key(XCUIKeyboardKey.downArrow.rawValue, .shift) } else { for _ in 0..<3 { key(XCUIKeyboardKey.rightArrow.rawValue, .shift) } }
            usleep(300_000); let e = menuEnabledPath(["変換", "文字コード変換", "uudecodeして保存"]), m = menu(["変換", "文字コード変換", "uudecodeして保存"]); sleep(3)
            if alive { _ = shot("u47-\(name)") }
            rec("S240 \(name) → 変換 > 文字コード変換 > uudecodeして保存", "不闪退（原版显示「変換でエラーが発生しました」）", alive ? "没有闪退 可用=\(e.map { "\($0)" } ?? "?") 点到=\(m)" : "App 闪退（可用=\(e.map { "\($0)" } ?? "?") 点到=\(m)）", alive)
            if alive { app.terminate() }
        }
    }

    /// macOS の「自動で直す」（つづり・大文字・引用符・「.」・置き換え）を全部オンにしても、検索などの入力欄と本文の字が変わらないこと
    func testU48_FieldCorrections() {
        area = "u48-入力欄の自動修正"
        let on = ["SpellingCorrection", "TextReplacement", "Capitalization", "PeriodSubstitution", "QuoteSubstitution", "DashSubstitution", "TextCompletion", "InlinePrediction"].flatMap { ["-NSAutomatic\($0)Enabled", "YES"] }
        let typed = "teh recieve adn wierd \"x\" -- i dont.  ok "
        launch(on, newHome: true); editor.click(); editor.typeText(typed); sleep(2)
        rec("本文に打つ", typed, text, text == typed)
        for (name, path, id) in [("検索", ["検索", "検索..."], "findText"), ("置換", ["検索", "置換..."], "replaceText"), ("Grep", ["検索", "Grep..."], "IDC_COMBO_TEXT")] {
            key("a", .command); key(XCUIKeyboardKey.rightArrow.rawValue); _ = menu(path); sleep(1)
            let combo = app.comboBoxes[id].firstMatch
            guard combo.waitForExistence(timeout: 5) else { rec("\(name) の「検索」欄", typed, "（没有找到输入栏）", nil); continue }
            combo.click(); app.typeKey("a", modifierFlags: .command); combo.typeText(typed); sleep(2); let v = combo.value as? String ?? "?"
            rec("\(name) の「検索」欄に打つ", typed, v, v == typed); _ = shot("u48-\(name)"); esc(); sleep(1)
        }
    }

    /// 「調べる」（⌃⌘D・三本指タップ）：ポインターの下の単語の説明が出るか。
    /// characterIndex(for:) は近い方の境目を返す（字の右半分だと次の字）ので、単語の最後の字の右半分でも試す
    func testU49_LookUp() {
        area = "u49-調べる"
        let words = "apple banana cherry orange lemon grape melon peach plum fig\n"
        let u = write("u49.txt", (words + words + words + words + "日本語 辞書 言葉\n").data(using: .utf8)!)
        _ = openPathLaunch(u)
        let g = grid()
        func popups() -> Set<String> {
            let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
            return Set(list.compactMap { i in
                let owner = i[kCGWindowOwnerName as String] as? String ?? "?", id = i[kCGWindowNumber as String] as? Int ?? 0
                guard let b = i[kCGWindowBounds as String] as? [String: CGFloat], (b["Width"] ?? 0) > 60, (b["Height"] ?? 0) > 40 else { return nil }
                return "\(owner)#\(id)"
            })
        }
        for (name, line, col, dx) in [("apple の真ん中", 2, 3, CGFloat(0)), ("apple の最後の e の左半分", 2, 5, CGFloat(-0.25)), ("apple の最後の e の右半分", 2, 5, CGFloat(0.3)), ("banana の真ん中", 3, 9, CGFloat(0))] {
            at(g, 4, 30).click(); usleep(400_000)
            let before = popups()
            at(g, line, col).withOffset(CGVector(dx: dx * g.w, dy: 0)).hover(); usleep(600_000)
            key("d", [.control, .command]); sleep(3)
            let new = popups().subtracting(before).map { $0.components(separatedBy: "#")[0] }.sorted()
            let texts = app.popovers.firstMatch.exists ? app.popovers.firstMatch.staticTexts.allElementsBoundByIndex.prefix(4).compactMap { $0.value as? String } : []
            rec(name, "説明の小さい窓が出る", "新しい窓口=\(new) 文字=\(texts) 本文は同じ=\(text.hasPrefix(words))", new.isEmpty && texts.isEmpty ? nil : true)
            _ = screenShotCropped("u49-\(name)", app.windows.firstMatch.frame)
            esc(); sleep(1)
        }
    }
    /// S252 の続き：編集中のファイルが Finder や Terminal で改名・移動・置き換えされたとき、サンドボックスの中の App でも正しい所に保存できるか
    /// （画面なしの確認 probes/app/moved はサンドボックスの外なので、書き込みの許可が付いてくるかはここで見る）
    func testU50_RenamedWhileOpen() {
        area = "u50-開いている間に改名"
        let fm = FileManager.default, base = Self.dir.appendingPathComponent("files/u50"); try? fm.removeItem(at: base)
        func coordinated(_ a: URL, _ b: URL) -> String {	// Finder と同じやり方
            var error: NSError?, result = "されなかった"; let c = NSFileCoordinator(filePresenter: nil)
            c.coordinate(writingItemAt: a, options: .forMoving, writingItemAt: b, options: .forReplacing, error: &error) { x, y in
                c.item(at: x, willMoveTo: y)
                do { try fm.moveItem(at: x, to: y); c.item(at: x, didMoveTo: y); result = "OK" } catch { result = "\(error.localizedDescription)" }
            }
            return error.map { $0.localizedDescription } ?? result
        }
        func plain(_ a: URL, _ b: URL) -> String { do { try fm.moveItem(at: a, to: b); return "OK" } catch { return error.localizedDescription } }
        func tree(_ d: URL) -> String {
            var r: [String] = []
            for case let f as String in fm.enumerator(atPath: d.path) ?? FileManager.DirectoryEnumerator() {
                if let t = try? String(contentsOf: d.appendingPathComponent(f), encoding: .utf8) { r.append("\(f)=\(t.debugDescription)") }
            }
            return r.sorted().joined(separator: " ")
        }
        let cases: [(name: String, want: String, act: (URL, URL) -> String)] = [
            ("Finder で改名", "b.txt", { coordinated($0, $1.appendingPathComponent("b.txt")) }),
            ("Finder で別のフォルダーへ", "sub/a.txt", { coordinated($0, $1.appendingPathComponent("sub/a.txt")) }),
            ("Finder で拡張子を変える", "a.html", { coordinated($0, $1.appendingPathComponent("a.html")) }),
            ("mv で改名", "b.txt", { plain($0, $1.appendingPathComponent("b.txt")) }),
            ("一時ファイルで置き換え（vim など）", "a.txt", { u, d in
                let x = d.appendingPathComponent("tmp"); try? Data("新\n".utf8).write(to: x); return rename(x.path, u.path) == 0 ? "OK" : "rename \(errno)" }),
            ("上のフォルダーを Finder で改名", "../n6/a.txt", { coordinated($1, $1.deletingLastPathComponent().appendingPathComponent("n6")); }),
        ]
        for (i, c) in cases.enumerated() {
            let dir = base.appendingPathComponent("c\(i + 1)"); try? fm.createDirectory(at: dir.appendingPathComponent("sub"), withIntermediateDirectories: true)
            let u = dir.appendingPathComponent("a.txt"); try? Data("1\n2\n".utf8).write(to: u)
            launch(newHome: true)
            guard openViaPanel(u) else { rec(c.name, "開ける", "パネルから開けない \(message() ?? "")", nil, shot: true); continue }
            let done = c.act(u, dir); sleep(5)
            let title = app.windows.firstMatch.title, note = message()
            if note != nil { _ = screenShotCropped("u50-\(i + 1)-提示", app.windows.firstMatch.frame); esc(); usleep(500_000) }
            editor.click(); app.typeKey(.upArrow, modifierFlags: .command); editor.typeText("X"); key("s", .command); sleep(2)
            var asked: [String] = []
            for _ in 0..<3 {	// 「名前が変わりました」などの問い：文と全部のボタンを記録して、既定のボタン（Return）を押す
                guard let m = message() else { break }
                let box = app.sheets.firstMatch.exists ? app.sheets.firstMatch : app.dialogs.firstMatch
                asked.append("\(m) \(box.buttons.allElementsBoundByIndex.map(\.title))")
                _ = screenShotCropped("u50-\(i + 1)-保存-\(asked.count)", app.windows.firstMatch.frame); app.typeKey(.return, modifierFlags: []); sleep(2)
            }
            for _ in 0..<3 where message() != nil { asked.append("（まだ残っている→Esc）"); esc(); usleep(600_000) }	// 「置き換えますか?」などで止まったとき
            let where_ = i == 5 ? base : dir, first = tree(where_)
            editor.click(); editor.typeText("Y"); key("s", .command); sleep(2); let again = message(); if again != nil { esc() }
            let target = i == 5 ? base.appendingPathComponent("n6/a.txt") : dir.appendingPathComponent(c.want), text = (try? String(contentsOf: target, encoding: .utf8)) ?? "（ない）"
            rec(c.name, "新しい名前の所に保存される（\(c.want)）。古い名前のファイルはできない",
                "動かした=\(done) 題名=\(title) 5 秒後の提示=\(note ?? "なし") 保存のとき=\(asked.isEmpty ? "何も聞かない" : asked.joined(separator: " → ")) 1 回目の後=\(first) 2 回目=\(again ?? "何も聞かない") → \(text.debugDescription)",
                text.contains("X") && text.contains("Y") && again == nil, shot: true)
            if !alive { rec(c.name + "（終了）", "App が動いている", "落ちた", false); continue }
        }
    }

    // MARK: - U51 「最近使ったファイル」のサブメニュー（S254）

    /// サブメニューの項目をクリックしても、サブメニューが先に消えて何も起きないことがある
    /// （testSandboxedFileReopensFromRecentFilesAfterRestart がときどき失敗する。第 7 回・第 8 回に 1 回ずつ）。
    /// 項目へ一気に動かす（XCUITest のやり方）／左の端を通ってから動かす（人の動かし方に近い）／比べる相手（開き直す：開くたびに作り直さない）を同じ回数くり返す
    func testU51_RecentSubmenu() {
        area = "u51-最近使ったファイル"
        let dir = Self.dir.appendingPathComponent("files/u51"); try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let names = ["recent-a.txt", "recent-b.txt"], urls = names.map { dir.appendingPathComponent($0) }
        for u in urls { try? Data("\(u.lastPathComponent)\n".utf8).write(to: u) }
        launch(newHome: true)
        for u in urls { guard openViaPanel(u) else { rec("準備", "開ける", "パネルから開けない \(message() ?? "")", nil, shot: true); return } }
        let top = app.menuBars.menuBarItems["ファイル"], count = 15
        func front() -> String { app.windows.firstMatch.title }
        for (mode, title) in ["一気に動かしてクリック", "左の端を通ってからクリック"].enumerated() {
            var missed: [String] = [], gone = 0
            for i in 0..<count {
                let name = front().contains(names[0]) ? names[1] : names[0]
                top.click()
                let recent = top.menuItems["最近使ったファイル"]; guard recent.waitForExistence(timeout: 3) else { missed.append("\(i):メニューがない"); esc(); continue }
                recent.hover()
                let item = recent.menuItems.matching(NSPredicate(format: "title CONTAINS %@", name)).firstMatch
                guard item.waitForExistence(timeout: 3) else { missed.append("\(i):項目がない"); esc(); esc(); continue }
                if mode == 1 { item.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: 0.5)).hover(); usleep(150_000) }
                item.click()
                if !waitFor(timeout: 3, { front().contains(name) }) {
                    missed.append("\(i)"); if recent.isHittable { gone += 1 }
                    _ = screenShotCropped("u51-\(mode + 1)-\(i)", app.windows.firstMatch.frame); esc(); esc(); usleep(300_000)
                }
            }
            rec("最近使ったファイル：\(title)", "\(count) 回とも開く", "開かなかった \(missed.count) 回 \(missed)（そのうちメニューが残っていた \(gone) 回）", missed.isEmpty)
        }
        var missed: [Int] = []
        for i in 0..<count {	// 比べる相手：サブメニューの項目をクリックするとメニューが閉じる
            top.click()
            let parent = top.menuItems["開き直す"].firstMatch; guard parent.waitForExistence(timeout: 3) else { missed.append(i); esc(); continue }
            parent.hover()
            let item = parent.menuItems.matching(NSPredicate(format: "title BEGINSWITH 'UTF-8'")).firstMatch
            guard item.waitForExistence(timeout: 3) else { missed.append(i); esc(); esc(); continue }
            item.click(); usleep(500_000)
            if parent.exists && parent.isHittable { missed.append(i); esc(); esc() }
            if message() != nil { esc() }
        }
        rec("開き直す：一気に動かしてクリック（比べる相手）", "\(count) 回とも実行される", "実行されなかった \(missed.count) 回 \(missed)", missed.isEmpty)
    }

    // MARK: - U52〜U54 macOS のウィンドウのタブ・フルスクリーン（S255〜S257）

    /// macOS のウィンドウのタブ（システム設定「書類をタブで開く」。初期値は「フルスクリーン時」）の数と名前
    private func systemTabs() -> [String] {
        let w = app.windows.firstMatch
        let tabs = w.tabGroups.firstMatch.exists ? w.tabGroups.firstMatch.descendants(matching: .tab).allElementsBoundByIndex : []
        if !tabs.isEmpty { return tabs.map { $0.title.isEmpty ? $0.label : $0.title } }
        return w.tabGroups.firstMatch.exists ? w.tabGroups.firstMatch.radioButtons.allElementsBoundByIndex.map { $0.title.isEmpty ? $0.label : $0.title } : []
    }
    private func box(_ r: CGRect) -> String { "\(Int(r.minX)),\(Int(r.minY)) \(Int(r.width))×\(Int(r.height))" }
    /// 出ている保存の確認に「保存しない」で答える。文を返す
    private func dontSave() -> String? {
        guard waitFor(timeout: 3, { message() != nil }) else { return nil }
        let m = message(); if !clickButton(["保存しない", "いいえ", "いいえ(N)", "削除", "Don’t Save"]) { key("d", .command) }; sleep(1); return m
    }

    /// 書類をいつもタブで開く設定（この App にだけ渡す。システム設定は変えない）
    func testU52_SystemTabs() {
        area = "u52-macOS のタブ"
        let file = write("u52.c", Data("int main(void)\n{\n\treturn 0;\n}\n".utf8))
        launch(["-AppleWindowTabbingMode", "always"], newHome: true); let f0 = window.frame
        editor.click(); editor.typeText("one"); key("n", .command); sleep(2)
        rec("⌘N：同じ窓口のタブになる", "窓口 1・タブ 2", "窓口 \(app.windows.count) タブ \(systemTabs()) 大きさ \(box(f0)) → \(box(window.frame)) 編集画面 \(box(editor.frame))", app.windows.count == 1 && systemTabs().count == 2, shot: true)
        editor.click(); editor.typeText("two")
        let g = app.windows.firstMatch.tabGroups.firstMatch
        func pick(_ i: Int) { let t = g.descendants(matching: .tab).element(boundBy: i), r = g.radioButtons.element(boundBy: i); (t.exists ? t : r).click(); sleep(1) }
        pick(0); let t1 = text; pick(1); let t2 = text
        rec("タブをクリックして切り替え", "one・two", "\(t1)・\(t2)", t1 == "one" && t2 == "two")
        key(XCUIKeyboardKey.tab.rawValue, .control); sleep(1); let n1 = text; key(XCUIKeyboardKey.tab.rawValue, .control); sleep(1)
        rec("⌃Tab（次のウィンドウ）", "one → two", "\(n1) → \(text)", n1 == "one" && text == "two")
        rec("開くパネルから開く", "3 つ目のタブ", openViaPanel(file) ? "窓口 \(app.windows.count) タブ \(systemTabs())" : "開けない", systemTabs().count == 3, shot: true)
        let plus = app.windows.firstMatch.buttons.allElementsBoundByIndex.first { $0.frame.minX > window.frame.maxX - 60 && abs($0.frame.midY - g.frame.midY) < 12 }
        if let plus { plus.click(); sleep(2); rec("タブの右の「＋」", "新しいタブ", "タブ \(systemTabs()) 文「\(text)」", systemTabs().count == 4, shot: true); key("w", .command); sleep(1) } else { rec("タブの右の「＋」", "ある", "ない", nil) }
        pick(0); _ = menu(["ウィンドウ", "上下に分割"]); sleep(1); pick(1); pick(0)
        rec("分割したタブに戻る", "2 つに分かれたまま", "編集画面 \(app.textViews.matching(identifier: "editor").count)", app.textViews.matching(identifier: "editor").count == 2, shot: true); _ = menu(["ウィンドウ", "分割解除"])
        for name in ["左右に並べて表示", "上下に並べて表示", "重ねて表示"] {
            _ = menu(["ウィンドウ", name]); sleep(2)
            rec("\(name)（3 つのタブ）", "窓口がおかしな大きさにならない", "窓口 \(app.windows.allElementsBoundByIndex.map { box($0.frame) }) タブ \(systemTabs().count)", nil); _ = screenShotCropped("u52-\(name)", window.frame)
        }
        _ = menu(["ウィンドウ", "縦方向に最大化"]); sleep(1)
        _ = menu(["設定", "タブバーを表示"]); sleep(2); let on = tabList8(), onFrames = app.windows.allElementsBoundByIndex.map { box($0.frame) }
        rec("タブバーを表示", "タブ 3・窓口 1", "タブの一覧 \(on) macOS のタブ \(systemTabs()) \(onFrames)", on.count == 3 && app.windows.count == 1, shot: true)
        let hidden = menu(["設定", "表示中のタブバーを隠す"]); sleep(2)	// 表示中は名前が変わる（原版 F_SHOWTAB_OFF）
        rec("表示中のタブバーを隠す", "3 つとも残っている（macOS のタブか窓口）", "実行 \(hidden) 窓口 \(app.windows.count) \(app.windows.allElementsBoundByIndex.map(\.title)) タブ \(systemTabs())", hidden ? max(app.windows.count, systemTabs().count) == 3 : nil, shot: true)
        app.terminate()
        // 閉じる：⌘W で 1 つずつ。最後の 1 つまで App は動いている（1.0.2 の修正と同じ場面）
        launch(["-AppleWindowTabbingMode", "always"], newHome: true); for i in 0..<4 { if i > 0 { key("n", .command); sleep(1) }; editor.click(); editor.typeText("t\(i)") }
        let all = systemTabs().count; var asked: [String] = []
        for _ in 0..<3 { key("w", .command); asked.append(dontSave() ?? "聞かれない"); if !alive { break } }
        rec("4 つのタブを ⌘W で 3 つ閉じる", "聞かれる・1 つ残る・App は動いている", "はじめ \(all) 聞かれた文 \(asked) 残り 窓口 \(alive ? app.windows.count : -1) 文「\(alive ? text : "")」 動いている \(alive)", alive && app.windows.count == 1 && text == "t0", shot: alive)
        for i in 4..<6 { key("n", .command); sleep(1); editor.click(); editor.typeText("t\(i)") }
        key("q", .command); sleep(1); let review = clickButton(["変更内容を確認…", "変更内容を確認..."]); sleep(1)	// 書類が 2 つ以上あるときは、まず App 全体の問い合わせ
        asked = []; for _ in 0..<4 { guard alive, let m = dontSave() else { break }; asked.append(m) }; sleep(2)
        rec("変更したタブが 3 つあるときの ⌘Q", "1 つずつ聞かれて終わる", "まとめて聞く画面 \(review) 聞かれた文 \(asked) 動いている \(alive)", !alive && review && asked.count == 3)
        if alive { app.terminate() }
    }

    /// フルスクリーンで 2 つ目を開く（システム設定の初期値ではタブになる）、並べて表示・最大化・閉じる
    func testU53_FullScreenTabs() {
        area = "u53-フルスクリーンのタブ"
        launch(newHome: true); editor.click(); editor.typeText("one"); let normal = window.frame
        key("f", [.command, .control]); sleep(3); let full = window.frame
        rec("⌃⌘F", "フルスクリーン", "\(box(normal)) → \(box(full))", full.width > normal.width + 100); _ = screenShotCropped("u53-1-FULLSCREEN", full)
        key("n", .command); sleep(3); let two = app.windows.allElementsBoundByIndex.map { box($0.frame) }
        rec("フルスクリーンで ⌘N", "同じフルスクリーンの中のタブ", "窓口 \(two) タブ \(systemTabs())", window.frame.width == full.width); _ = screenShotCropped("u53-2-FULLSCREEN", window.frame)
        editor.click(); editor.typeText("two"); key(XCUIKeyboardKey.tab.rawValue, .control); sleep(2); let back = text
        rec("⌃Tab", "one", "\(back) 窓口 \(box(window.frame))", back == "one" && window.frame.width == full.width)
        func windowMenu(_ item: String) -> Bool {	// フルスクリーンではメニューバーが隠れるので、窓口の中のメニューを使う
            let b = app.descendants(matching: .any)["windowMenuBar"].descendants(matching: .any).matching(NSPredicate(format: "title BEGINSWITH 'ウィンドウ' OR label BEGINSWITH 'ウィンドウ'")).firstMatch
            guard b.waitForExistence(timeout: 3) else { return false }; b.click(); sleep(1)
            guard let x = app.menuItems.matching(NSPredicate(format: "title BEGINSWITH %@", item)).allElementsBoundByIndex.first(where: { $0.isHittable }) else { esc(); return false }
            x.click(); sleep(2); return true
        }
        for name in ["左右に並べて表示", "重ねて表示", "縦方向に最大化", "横方向に最大化", "上下に分割"] {
            let done = windowMenu(name), f = window.frame
            rec("フルスクリーンで「\(name)」", "フルスクリーンのまま（画面が欠けない）", "実行 \(done) 窓口 \(app.windows.allElementsBoundByIndex.map { box($0.frame) })", done ? abs(f.width - full.width) < 2 && abs(f.height - full.height) < 60 : nil)
            _ = screenShotCropped("u53-\(name)-FULLSCREEN", full); key("t", .command); esc()
        }
        editor.click(); key("w", .command); let m = dontSave(); sleep(1)
        rec("⌘W（変更あり）", "聞かれて、もう 1 つが残る", "聞かれた文 \(m ?? "なし") 動いている \(alive) 窓口 \(alive ? app.windows.allElementsBoundByIndex.map { box($0.frame) } : []) 文「\(alive ? text : "")」", alive && app.windows.count == 1)
        guard alive else { return }; _ = screenShotCropped("u53-4-FULLSCREEN", full)
        key("f", [.command, .control]); sleep(3)
        rec("フルスクリーンをやめる", "はじめの大きさに戻る", "\(box(window.frame))（はじめ \(box(normal))）", nil); _ = screenShotCropped("u53-5", window.frame); app.terminate()
    }

    /// フルスクリーンでダイアログ・ほかの窓口を開く：同じ画面に出て、閉じるとフルスクリーンの編集画面に戻る
    func testU54_FullScreenDialogs() {
        area = "u54-フルスクリーンのダイアログ"
        launch(newHome: true); editor.click(); editor.typeText("int main(void)\n{\n}\n"); key("f", [.command, .control]); sleep(3); let full = window.frame
        // 名前・開くキー（Mac の割り当て）
        let cases: [(String, String, XCUIElement.KeyModifierFlags)] = [("検索", "f", .command), ("置換", "r", .command), ("指定行へジャンプ", "j", .command), ("共通設定", ",", .command),
            ("開く", "o", .command), ("名前を付けて保存", "s", [.command, .shift]), ("印刷", "p", .command), ("印刷プレビュー", "p", [.command, .shift]), ("ヘルプ", XCUIKeyboardKey.F1.rawValue, []), ("アウトライン解析", XCUIKeyboardKey.F11.rawValue, [])]
        for (name, k, f) in cases {
            guard alive else { rec(name, "動いている", "落ちた", false); return }
            editor.click(); usleep(300_000); let before = app.windows.count + app.dialogs.count + app.sheets.count; key(k, f); sleep(2)
            let list = (app.windows.allElementsBoundByIndex + app.dialogs.allElementsBoundByIndex + app.sheets.allElementsBoundByIndex).map { "\($0.title.isEmpty ? $0.identifier : $0.title)[\(box($0.frame))]" }
            _ = screenShotCropped("u54-\(name)-FULLSCREEN", full)
            esc(); usleep(700_000)
            // 「印刷」も原版どおり印刷プレビューを開いてからパネルを出すので、取り消したあとプレビューが残る → もう一度 Esc（戻る）
            if name.hasPrefix("印刷") && !editor.exists { esc(); usleep(700_000); if !editor.exists { key("p", [.command, .shift]); usleep(700_000) } }
            closeHelp(); if app.windows.count + app.dialogs.count + app.sheets.count > before { key("w", .command); usleep(700_000) }
            let w = app.windows.allElementsBoundByIndex.first { $0.textViews["editor"].exists }?.frame ?? .zero
            rec(name, "同じ画面に出て、閉じるとフルスクリーンのまま", "前 \(before) 個、開いた後 \(list)、閉じた後の編集の窓口 \(box(w))", list.count > before || name == "印刷プレビュー" ? abs(w.width - full.width) < 2 : nil)
        }
        app.terminate()
    }

    // MARK: - U55 シンボリックリンク・エイリアス（S258・S259）

    /// ファイルを指すシンボリックリンクと Finder のエイリアスを、開くパネル・open -a（Finder の「このアプリケーションで開く」と同じ）・Grep の結果から開く
    func testU55_Links() {
        area = "u55-リンク"
        let fm = FileManager.default, dir = Self.dir.appendingPathComponent("files/u55"); try? fm.removeItem(at: dir); try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let file = dir.appendingPathComponent("original.txt"), link = dir.appendingPathComponent("link.txt"), alias = dir.appendingPathComponent("alias.txt")
        try? Data("needle\n2\n".utf8).write(to: file); try? fm.createSymbolicLink(at: link, withDestinationURL: file)
        if let d = try? file.bookmarkData(options: .suitableForBookmarkFile) { try? URL.writeBookmarkData(d, to: alias) }
        func opened() -> (Bool, String) {
            sleep(2); let m = message(); let t = app.windows.allElementsBoundByIndex.map { w in let e = w.textViews["editor"]; return "\(w.title)「\(((e.exists ? e.value as? String : nil) ?? "").prefix(12))」" }
            return (t.contains { $0.contains("needle") }, "提示=\(m ?? "なし") 窓口=\(t)")
        }
        /// 開くパネルでリンクを選ぶ。⇧⌘G の画面はリンクそのものを候補に出さないので、同じフォルダーの original.txt へ移ってから名前を打って選ぶ
        func pick(_ name: String) -> Bool {
            key("o", .command); sleep(2); let p = app.dialogs["open-panel"].exists ? app.dialogs["open-panel"] : app.windows["open-panel"]
            setInput("com.apple.keylayout.ABC"); app.typeKey("g", modifierFlags: [.command, .shift]); sleep(1)
            app.typeText(file.path); app.typeKey(.return, modifierFlags: []); sleep(2)
            app.typeText(name); sleep(1); _ = shot("u55-panel-\(name)")
            let ok = p.buttons["OKButton"].firstMatch, enabled = ok.exists && ok.isEnabled
            if enabled { ok.click() } else { esc() }; sleep(2); return enabled
        }
        for (name, u) in [("シンボリックリンク", link), ("エイリアス", alias)] {
            launch(newHome: true); editor.click(); editor.typeText("x"); let chosen = pick(u.deletingPathExtension().lastPathComponent); var r = opened()
            rec("\(name)：文字のある窓口から「開く」", "元のファイルが開く", "選べた=\(chosen) \(r.1)", r.0, shot: true); app.terminate()
            launch(newHome: true); editor.click(); editor.typeText("x"); let ran = openWithFinder8(u); r = opened()
            rec("\(name)：open -a（App は起動している）", "元のファイルが開く", "open=\(ran) \(r.1)", r.0, shot: true); app.terminate()
        }
        launch(["-GREPMODE", "-GKEY=needle", "-GFILE=*.txt", "-GFOLDER=\(dir.path)", "-GOPT=P"], newHome: true, click: false)
        let v = app.windows.matching(NSPredicate(format: "title BEGINSWITH 'needle'")).firstMatch.textViews["editor"]
        _ = waitFor(timeout: 10) { (v.value as? String)?.contains("個が検索されました") == true }
        let lines = (v.value as? String ?? "").replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n").components(separatedBy: "\n"), n = lines.firstIndex { $0.contains("link.txt") } ?? -1
        if n >= 0 {
            v.click(); app.typeKey(.upArrow, modifierFlags: .command); for _ in 0..<n { app.typeKey(.downArrow, modifierFlags: []) }; key(XCUIKeyboardKey.F12.rawValue); let r = opened()
            rec("Grep の結果の link.txt で F12", "元のファイルが開く", "\(r.1)", app.windows.allElementsBoundByIndex.contains { $0.title.hasPrefix("original.txt") || $0.title.hasPrefix("link.txt") }, shot: true)
        } else { rec("Grep の結果", "link.txt の行がある", lines.prefix(12).joined(separator: "⏎"), nil, shot: true) }
        app.terminate()
    }

    // MARK: - U56 ファンクションキー（S260）

    /// メニューに出ている F1〜F12 を本当のキーで押す。F11 は macOS の「デスクトップを表示」と同じキー（fn+F11）
    func testU56_FunctionKeys() {
        area = "u56-F1〜F12"
        let src = "int first(void)\n{\n\treturn 1;\n}\nint second(void)\n{\n\treturn 2;\n}\n"
        launch(newHome: true); _ = openViaPanel(write("u56.c", Data(src.utf8))); editor.click(); setInput("com.apple.keylayout.ABC")
        func titles() -> [String] { app.windows.allElementsBoundByIndex.map(\.title) }
        func top() { app.typeKey(.upArrow, modifierFlags: .command); usleep(200_000) }
        func f(_ k: XCUIKeyboardKey, _ m: XCUIElement.KeyModifierFlags = []) { key(k.rawValue, m); usleep(700_000) }
        func panes() -> Int { window.textViews.matching(identifier: "editor").count }
        // 「先頭（末尾）から再検索する」がオフのとき、F2 は最後の行から先頭へは回らない（原版 Command_BOOKMARK_NEXT）→ 5 行目に付けて、上から F2・下から ⇧F2
        func fifth() -> String { let l = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n").components(separatedBy: "\n"); return l.count > 4 ? l[4] : "" }
        top(); for _ in 0..<4 { app.typeKey(.downArrow, modifierFlags: []) }; f(.F2, .command); top(); f(.F2); editor.typeText("A"); usleep(300_000)
        rec("5 行目に ⌘F2、1 行目から F2", "5 行目へ移る", "5 行目「\(fifth())」", fifth().hasPrefix("Aint second"), shot: true); key("z", .command); usleep(300_000)
        app.typeKey(.downArrow, modifierFlags: .command); f(.F2, .shift); editor.typeText("B"); usleep(300_000)
        rec("最後の行から ⇧F2", "5 行目へ移る", "5 行目「\(fifth())」", fifth().hasPrefix("Bint second")); key("z", .command); usleep(300_000)
        top(); f(.F6); for _ in 0..<3 { app.typeKey(.rightArrow, modifierFlags: []) }; setClipboard("なし"); f(.F8); let c = clipboard()
        rec("F6（範囲選択開始）→ 3 回、F8（コピー）", "int", "「\(c)」", c == "int")
        f(.F7); let cut = String(text.prefix(8)); f(.F9); let back = String(text.prefix(8))
        rec("F7（切り取り）、F9（貼り付け）", "「 first(」→「int firs」", "「\(cut)」→「\(back)」", cut.hasPrefix(" first(") && back == "int firs"); esc()
        top(); key("f", .command); usleep(700_000); app.typeKey("a", modifierFlags: .command); app.typeText("return\r"); usleep(700_000); esc(); editor.click(); top(); f(.F3); f(.F3); editor.typeText("X"); usleep(300_000)
        let x = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n").components(separatedBy: "\n")
        rec("F3（次を検索）2 回", "2 つ目の return が選ばれる", "3 行目「\(x.count > 2 ? x[2] : "")」 7 行目「\(x.count > 6 ? x[6] : "")」", x.count > 6 && x[2].contains("return 1") && x[6].contains("X 2"), shot: true); key("z", .command); usleep(300_000)
        let p0 = panes(); f(.F4); let p1 = panes(); f(.F4); let p2 = panes(); rec("F4（左右に分割）を 2 回", "1 → 2 → 1", "\(p0) → \(p1) → \(p2)", p0 == 1 && p1 == 2 && p2 == 1)
        let t = text; f(.F5); rec("F5（再描画）", "何も変わらない", text == t ? "変わらない" : "変わった", text == t && alive)
        let w0 = titles(); f(.F1); sleep(1); let w1 = titles(); rec("F1（ヘルプ）", "ヘルプの窓口が出る", "\(w0) → \(w1)", w1.count > w0.count); closeHelp()
        editor.click(); f(.F12); let m = message(); rec("F12（タグジャンプ）飛べない行", "エラーのメッセージか音", "提示=\(m ?? "なし（音はここでは分からない）") 窓口=\(titles())", alive ? (m == nil ? nil : true) : false); esc()
        editor.click(); let a0 = titles(); f(.F11); sleep(2); let a1 = titles(); let opened = a1.count > a0.count
        rec("F11（アウトライン解析）", "アウトラインの窓口が出る", opened ? "出た \(a1)" : "出ない（macOS の「デスクトップを表示」が先に受け取った）\(a1)", opened)
        if !opened { f(.F11); sleep(2); let again = titles(); rec("F11 をもう一度（デスクトップの表示を戻す）", "元に戻る", "\(again)", nil) } else { esc() }
        app.terminate()
    }

    // MARK: - U57 Finder で何個も一度に開く

    /// Finder で 5 個のファイルを選んで一度に開く：App が動いているとき（タブバーなし・あり）・動いていないとき・設定のダイアログや印刷プレビューが出ているとき。
    /// そのあと 1 つずつ閉じて、途中で App が終わらないこと（1.0.2 で直した所）
    func testU57_OpenMany() {
        area = "u57-一度に開く"
        let files = (1...5).map { write("u57-\($0).txt", Data("file \($0)\n".utf8)) }, want = Set(files.map(\.lastPathComponent))
        let bundle = Bundle(for: R6UITests.self).bundleURL.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Sakura Note.app")
        func openAll(_ args: [String] = []) { let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/open"); p.arguments = ["-a", bundle.path] + files.map(\.path) + (args.isEmpty ? [] : ["--args"] + args); try? p.run(); p.waitUntilExit() }
        func shown() -> Set<String> { let all = titles + tabList8(); return Set(want.filter { n in all.contains { $0.contains(n) } }) }
        func closeOneByOne(_ name: String) {
            var log: [String] = []
            for i in 1...4 { key("w", .command); usleep(900_000); guard alive else { log.append("\(i) 個目を閉じたら App が終わった"); break }; log.append("\(shown().count)") }
            rec("\(name)：⌘W で 4 つ閉じる", "1 つずつ減って、App は動いている", log.joined(separator: " → "), alive && log == ["4", "3", "2", "1"])
        }
        for (label, more) in [("タブバーなし", ""), ("タブバーあり", Self.tabs8)] {
            let extra = more.isEmpty ? [] : ["-SakuraUITestingSettings", more]
            launch(extra, newHome: true); openAll(); sleep(3); var s = shown()
            rec("\(label)・動いているとき（空の窓口だけ）", "5 個とも開く", "\(s.sorted()) 窓口=\(titles)", s == want && alive, shot: true); closeOneByOne("\(label)・動いているとき"); app.terminate()
            launch(extra, newHome: true); app.terminate(); sleep(1)
            openAll(["-SakuraUITesting", "YES", "-ApplePersistenceIgnoreState", "YES", "-AppleLanguages", "(ja)", "-SakuraUITestingHome", home] + extra)
            _ = app.wait(for: .runningForeground, timeout: 15); sleep(3); s = shown()
            rec("\(label)・動いていないとき", "5 個とも開く（余分な（無題）はない）", "\(s.sorted()) 窓口=\(titles)", s == want && !titles.contains { $0.contains("無題") }, shot: true); if alive { closeOneByOne("\(label)・動いていないとき") }; app.terminate()
        }
        for (name, k, f) in [("共通設定が出ているとき", ",", XCUIElement.KeyModifierFlags.command), ("検索のダイアログが出ているとき", "f", .command), ("印刷プレビューのとき", "p", [.command, .shift])] {
            launch(newHome: true); editor.click(); editor.typeText("x"); key(k, f); sleep(2); let d0 = app.dialogs.count
            openAll(); sleep(3); let s1 = shown(), d1 = app.dialogs.count; if alive { _ = shot("u57-\(name)") }
            esc(); usleep(800_000); let s2 = alive ? shown() : []
            rec(name, "落ちない。ダイアログを閉じたあとは 5 個とも開いている", "ダイアログ \(d0)→\(d1)、開いている \(s1.count) 個 → 閉じたあと \(s2.count) 個、窓口=\(alive ? titles : [])", alive && s2 == want, shot: alive); if alive { app.terminate() }
        }
    }

    /// U57 の続き：タブバーを出しているときに、動いていない App へ Finder から一度に 5 つ渡す。
    /// 沙盒の中からの open は --args を渡せないので（U57 の「動いていないとき」はテスト App の普段の設定になる）、テスト App の普段の設定
    /// （テスト App の容器の中。ユーザーの App とは別）でタブバーを出しておいて、終わったら元に戻す
    func testU57b_OpenManyColdTabs() {
        area = "u57b-動いていない App に一度に渡す"
        let files = (1...5).map { write("u57-\($0).txt", Data("file \($0)\n".utf8)) }, want = Set(files.map(\.lastPathComponent))
        let bundle = Bundle(for: R6UITests.self).bundleURL.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Sakura Note.app")
        func openAll(_ f: [URL]) { let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/open"); p.arguments = ["-a", bundle.path] + f.map(\.path); try? p.run(); p.waitUntilExit() }
        func bar() -> Bool { app.descendants(matching: .any)["tabBar.list"].firstMatch.exists }
        func plain() {
            app?.terminate(); app = XCUIApplication(); app.launchArguments = ["-ApplePersistenceIgnoreState", "YES", "-AppleLanguages", "(ja)"]; app.launch()
            _ = editor.waitForExistence(timeout: 10); sleep(1); editor.click()
        }
        plain(); let had = bar(); if !had { _ = menu(["設定", "タブバーを表示"]); sleep(1) }
        rec("タブバーを出して ⌘Q", "タブバーが出る", "はじめから=\(had) いま=\(bar())", bar()); quit(); sleep(1)
        for (name, f) in [("5 つ", files), ("1 つ", [files[2]]), ("5 つ（2 回目）", files)] {
            openAll(f); _ = app.wait(for: .runningForeground, timeout: 15); sleep(3)
            let n = Set(f.map(\.lastPathComponent)), tabs = tabList8(), t = titles
            rec("タブバーあり・動いていないとき：\(name)", "1 つの窓口に \(f.count) つのタブ（余分な（無題）はない）", "タブ=\(tabs) 窓口=\(t)",
                tabs.count == f.count && n.allSatisfy { x in tabs.contains { $0.contains(x) } } && t.count == 1, shot: true)
            if f.count > 1, alive {
                var log: [String] = []
                for i in 1...4 { key("w", .command); usleep(900_000); guard alive else { log.append("\(i) 個目を閉じたら App が終わった"); break }; log.append("\(tabList8().filter { x in want.contains { x.contains($0) } }.count)") }
                rec("\(name)：⌘W で 4 つ閉じる", "1 つずつ減って、App は動いている", log.joined(separator: " → "), alive && log == ["4", "3", "2", "1"])
            }
            quit(); sleep(1)
        }
        if !had { plain(); if bar() { _ = menu(["設定", "表示中のタブバーを隠す"]); sleep(1) }; rec("元に戻す（タブバーを隠す）", "タブバーが出ていない", "いま=\(bar())", !bar()); quit() }
    }

    // MARK: - U58 読み取り専用のディスク（S263）

    /// 読み取り専用のディスク（ディスクイメージ・NTFS の USB メモリー等）のファイル。先に README のとおり /Volumes/S8RO を用意しておく
    func testU58_ReadOnlyDisk() {
        area = "u58-読み取り専用のディスク"
        let f = URL(fileURLWithPath: "/Volumes/S8RO/readme.txt")
        guard FileManager.default.fileExists(atPath: f.path) else { rec("読み取り専用のディスク", "-", "跳过：没有准备 \(f.path)（见 README）", nil); return }
        launch(newHome: true); let op = openViaPanel(f); editor.click(); let t = window.title, before = text
        rec("S263 打开只读磁盘上的文件", "标题有「(上書き禁止)」（原版）", "打开=\(op) 标题「\(t)」", t.contains("上書き禁止"), shot: true)
        editor.typeText("Z"); usleep(500_000); let after = text
        rec("S263 打字", "不能改（「上書き禁止検出時は編集禁止にする」默认开着）", before == after ? "没有变" : "改了「\(after.prefix(8))」", before == after)
        if before != after { key("s", .command); sleep(2); rec("S263 ⌘S", "出现存不下的提示", "\(message() ?? "没有提示")", nil, shot: true); _ = clickButton(["OK", "キャンセル"]) }
        app.terminate()
    }

    // MARK: - U77 折り返さない長い行：横スクロールバーの空いているところで 1 ページ進む（PR 174 の代码審査）

    /// 行番号の帯は横に動かない。1 ページで進む桁数が、文字の見える桁数より多いと、読めない桁が残る
    func testU77_HorizontalScrollerPage() {
        area = "u77-横滚动条翻页"
        let row = (0..<80).map { String(format: "%04d------", $0 * 10) }.joined()	// 800 桁
        // 「スクロールバーのクリック時に：次のページにジャンプ」の動き（システムの設定は変えず、このアプリだけに渡す）
        launch(["-AppleShowScrollBars", "Always", "-AppleScrollerPagingBehavior", "0"], newHome: true)
        _ = openViaPanel(write("u77.txt", Data((1...6).map { _ in row + "\n" }.joined().utf8))); editor.click(); top(); usleep(400_000)
        let g = grid(), pane = app.scrollViews["editorPane"].firstMatch.frame
        guard let bar = app.scrollBars.allElementsBoundByIndex.first(where: { $0.frame.width > $0.frame.height * 3 }) else { rec("横スクロールバー", "ある", "ない", false, shot: true); return }
        let tall = app.scrollBars.allElementsBoundByIndex.first { $0.frame.height > $0.frame.width * 3 }?.frame.width ?? 0
        /// 今見えている桁の数（行番号の帯と縦スクロールバーを除く）と、窗格の真ん中の桁
        let seen = Int((pane.width - g.x0 - tall) / g.w)
        func middle() -> Int { app.windows.firstMatch.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: pane.midX - app.windows.firstMatch.frame.minX, dy: pane.minY - app.windows.firstMatch.frame.minY + g.y0 + g.h * 1.5)).click(); usleep(400_000); return rc.1 }
        let a = middle(); bar.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).click(); usleep(700_000); let b = middle()
        rec("横スクロールバーの右の空きを 1 回クリック", "進むのは見えている桁数まで（読めない桁ができない）", "真ん中の桁 \(a) → \(b)（\(b - a) 桁）見えている桁=\(seen)", b - a > seen / 2 && b - a <= seen, shot: true)
        bar.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.5)).click(); usleep(700_000); let c = middle()
        rec("左の空きを 1 回クリック", "元の桁に戻る", "真ん中の桁 \(b) → \(c)", abs(c - a) <= 1)
        app.terminate()
    }

    // MARK: - U78 タイトルバーをドラッグして動かした窓口（U05 で、動かした窓口の層が 1 になっていた）

    /// マウスで動かしたあとも普通の窓口のまま：ほかの窓口を前に出せる（「常に手前に表示」になっていない）
    func testU78_WindowAfterDrag() {
        area = "u78-拖动过的窗口"
        let a = write("u78a.txt", Data("A\n".utf8)), b = write("u78b.txt", Data("B\n".utf8))
        /// 前から順に、層と位置（この App の大きい窓口だけ）
        func all() -> [(layer: Int, frame: CGRect)] { cgWindows().filter { $0.frame.height > 200 && $0.frame.width > 300 }.map { ($0.layer, $0.frame) } }
        func text(_ l: [(layer: Int, frame: CGRect)]) -> String { l.map { "層\($0.layer) \(Int($0.frame.minX)),\(Int($0.frame.minY)) \(Int($0.frame.width))x\(Int($0.frame.height))" }.joined(separator: " ／ ") }
        for (name, args) in [("タブバーなし", [String]()), ("タブバーあり・別のグループ", ["-SakuraUITestingSettings", Self.tabs8])] {
            launch(args, newHome: true); _ = openViaPanel(a); _ = openViaPanel(b); sleep(1)
            if !args.isEmpty { _ = menu(["ウィンドウ", "タブの操作", "新規グループ"]); sleep(1) }
            let l0 = all(); apart8("u78b.txt"); let l1 = all(); sleep(3); let l2 = all()
            front8("u78a.txt"); sleep(1); let l3 = all(), fa = documentWindow("u78a.txt").frame
            let front = l3.first.map { abs($0.frame.minX - fa.minX) < 2 && abs($0.frame.minY - fa.minY) < 2 } ?? false
            rec("\(name)：B の窓口を動かしてから A を前に出す", "A がいちばん前。動かした B の層も 0 のまま", "動かす前=\(text(l0)) 直後=\(text(l1)) 3 秒後=\(text(l2)) A を前に出したあと=\(text(l3)) A の位置=\(Int(fa.minX)),\(Int(fa.minY))", front && l3.allSatisfy { $0.layer == 0 }, shot: true)
            app.terminate()
        }
    }

    /// 画面の文字を一度に読む（一つずつ読むと、その間に消えた文字のところでテストが止まる）
    func texts8(_ e: XCUIElement) -> [String] {
        func walk(_ s: XCUIElementSnapshot) -> [String] { (s.elementType == .staticText ? [s.value as? String].compactMap { $0 } : []) + s.children.flatMap(walk) }
        return (try? e.snapshot()).map(walk) ?? []
    }

    // MARK: - U59 沙盒版：タグジャンプで、許可していないフォルダーのファイル（S269）

    /// コンパイルの結果のような文字（別のフォルダーのパス）の上で F12。App Store・TestFlight 版と同じ沙盒の App で
    func testU59_SandboxTagJump() {
        area = "u59-沙盒版タグジャンプ"
        guard let x = sandboxApp8(["-SakuraUITesting", "YES", "-ApplePersistenceIgnoreState", "YES", "-AppleLanguages", "(ja)", "-SakuraUITestingHome", "u8tj-\(UUID().uuidString.prefix(6))"]) else { skip("S269", "没有沙盒签名的副本（SAKURA_SANDBOX_APP）"); return }
        // 记录文件和代码在不同的文件夹（编译的记录常常这样）
        let src = outside8("u59/src/target.c", "int a;\nint b;\nint c;\n"), log = outside8("u59log/log.txt", "\(src.path)(3): error C2065\n\(src.path):2: error: x\n")
        let inc = outside8("u59inc/inc.h", "#define X 1\n"), main = outside8("u59inc/main.c", "#include \"inc.h\"\nint main(void) { return X; }\n")
        app = x; _ = editor.waitForExistence(timeout: 15); editor.click()
        let allow = app.buttons.matching(NSPredicate(format: "title == '許可' OR label == '許可'")).firstMatch
        /// 新しい窓口は同じ場所に開いて重なるので、「ウィンドウ」メニューで前に出す
        func front(_ name: String, down: Int) { front8(name); app.typeKey(.upArrow, modifierFlags: .command); for _ in 0..<down { app.typeKey(.downArrow, modifierFlags: []) }; usleep(300_000) }
        /// F12 → 请求允许时按「許可」→ 没跳过去时再按一次 F12
        func jump(_ item: String, from name: String, line: Int, to target: String, row: Int) {
            if titles.contains(where: { $0.contains(target) }) { front8(target); app.typeKey("w", modifierFlags: .command); sleep(1) }	// 前の回に開いたものは閉じてから
            front(name, down: line); app.typeKey(.F12, modifierFlags: []); sleep(3)
            let first = titles.contains { $0.contains(target) }, asked = allow.exists
            let ask = asked ? texts8(app).filter { $0.contains("許可") } : []
            _ = shot("u59-\(target)-\(line)-1"); let m1 = asked ? "" : (message() ?? "没有")
            if asked { allow.click(); sleep(3) } else { _ = clickButton(["OK"]); usleep(400_000) }
            let after = titles.contains { $0.contains(target) }; var again = after, m2 = ""
            if !after { front(name, down: line); app.typeKey(.F12, modifierFlags: []); sleep(3); again = titles.contains { $0.contains(target) }; m2 = allow.exists ? "又请求允许" : (message() ?? "没有"); _ = shot("u59-\(target)-\(line)-2"); if allow.exists { esc() } else { _ = clickButton(["OK"]) }; usleep(400_000) }
            rec("S269 沙盒版：\(item)で F12", "打开 \(target)，光标在第 \(row) 行。没有权限时像 Grep 那样请用户允许那个文件夹，允许以后马上打开", "按 F12 后打开了=\(first) 请求允许=\(asked)\(ask.map { "「\($0)」" }.joined()) 提示「\(m1)」 允许以后打开了=\(after) 再按一次 F12 打开了=\(again)（\(m2)） 窗口 \(titles.map { String($0.prefix(24)) }) 光标=\(rowCol)", (first || after) && rc.0 == row, shot: true)
        }
        let op = openViaPanel(log); sleep(1); rec("打开 log.txt", "打开", "\(op)", op)
        jump("パス(3): の行", from: "log.txt", line: 0, to: "target.c", row: 3); jump("パス:2: の行", from: "log.txt", line: 1, to: "target.c", row: 2)
        let om = openViaPanel(main); sleep(1); rec("打开 main.c", "打开", "\(om) \(inc.lastPathComponent)", om)
        jump("#include \"inc.h\" の行", from: "main.c", line: 0, to: "inc.h", row: 1)
        app.terminate()
    }

    /// S271〜S273：沙盒版（TestFlight 版和它一样）。在设定的面板里选过的文件（背景画像・マクロのフォルダー・単語ファイル），重新启动以后还能不能用；面板里能选哪些文件
    func testU60_SandboxRestart() {
        area = "u60-沙盒版重启后的设定文件"
        let args = ["-SakuraUITesting", "YES", "-ApplePersistenceIgnoreState", "YES", "-AppleLanguages", "(ja)", "-SakuraUITestingHome", "u8rs-\(UUID().uuidString.prefix(6))"]
        guard let x = sandboxApp8(args) else { skip("S271", "没有沙盒签名的副本（SAKURA_SANDBOX_APP）"); return }
        app = x; _ = editor.waitForExistence(timeout: 15); editor.click()
        let txt = outside8("u60/words.txt", "zebraalpha\nzebrabeta\n"), kwd = outside8("u60/words.kwd", "zebraalpha\nzebrabeta\n"), js = outside8("u60/macro/u60.js", "Editor.InsText('MACRO-OK');"), md = js.deletingLastPathComponent()
        let img = outsideDir8 == nil ? png8("u60/bg.png", 300, 200, (0, 1, 0), dpi: 72) : outside8("u60/bg.png", "")
        /// 设定画面里的「開く」面板：⇧⌘G 输入路径。返回「開く」按钮能不能按
        func pick(_ path: String) -> Bool? {
            var p: XCUIElement? = nil
            for _ in 0..<20 { if app.dialogs["open-panel"].exists { p = app.dialogs["open-panel"]; break }; if app.windows["open-panel"].exists { p = app.windows["open-panel"]; break }; usleep(300_000) }
            guard let p else { return nil }
            setInput("com.apple.keylayout.ABC"); p.typeKey("g", modifierFlags: [.command, .shift]); sleep(1); app.typeText(path); app.typeKey(.return, modifierFlags: []); sleep(2)
            let ok = p.buttons["OKButton"].firstMatch, en = ok.exists && ok.isEnabled; _ = shot("u60-panel-\((path as NSString).lastPathComponent)")
            if en { ok.click() } else { app.typeKey(.escape, modifierFlags: []) }; sleep(1); return en
        }
        /// 背景图片的绿色、登记的宏、单词文件的候补
        func state(_ n: String) -> (green: Int, macro: Bool, msg: String, words: Int) {
            editor.click(); sleep(1); let g = img8(app.scrollViews["editorPane"].firstMatch)?.find((0, 255, 0), tolerance: 60).count ?? -1; _ = shot("u60-\(n)-背景")
            let m = menu(["ツール", "登録済みマクロ", "U60Macro"]); sleep(1); let msg = message() ?? (m ? "没有" : "菜单里没有这个宏"); _ = shot("u60-\(n)-宏"); _ = clickButton(["OK"]); let t = text.contains("MACRO-OK")
            editor.click(); key(XCUIKeyboardKey.downArrow.rawValue, .command); key(XCUIKeyboardKey.return.rawValue); editor.typeText("zebra"); _ = menu(["ツール", "入力補完"]); sleep(1); let h = app.tables["hokanList"].firstMatch; let c = h.exists ? h.staticTexts.count : 0; _ = shot("u60-\(n)-补全"); esc(); usleep(300_000)
            return (g, t, msg, c)
        }
        var w = page8("TypeSettings", "支援"); w.buttons["IDC_BUTTON_HOKANFILE_REF"].firstMatch.click(); let e1 = pick(txt.path); let f1 = read8(w, "IDC_EDIT_HOKANFILE"); w.buttons["IDC_BUTTON_HOKANFILE_REF"].firstMatch.click(); let e2 = pick(kwd.path); let f2 = read8(w, "IDC_EDIT_HOKANFILE"); w.buttons["TypeSettingsOK"].click(); sleep(1)
        rec("S273 単語ファイルの「参照」で .txt を選ぶ", "能选（原版的面板有「テキスト (*.txt)」和「すべてのファイル」）", ".txt 能选=\(e1.map { "\($0)" } ?? "没有面板") 栏=\((f1 as NSString).lastPathComponent)；.kwd 能选=\(e2.map { "\($0)" } ?? "没有面板") 栏=\((f2 as NSString).lastPathComponent)", e1 == true && e2 == true)
        w = page8("TypeSettings", "ウィンドウ"); w.buttons["IDC_BUTTON_BACKIMG_PATH_SEL"].firstMatch.click(); let e3 = pick(img.path); put8(w, "IDC_EDIT_BACKIMG_TRANSPARENCY", "0"); w.buttons["TypeSettingsOK"].click(); sleep(1)
        w = page8("CommonSettings", "マクロ"); w.buttons["IDC_MACRODIRREF"].firstMatch.click(); let e4 = pick(md.path); put8(w, "IDC_MACRONAME", "U60Macro"); let pm = put8(w, "IDC_MACROPATH", "u60.js"); w.buttons["IDC_MACRO_REG"].firstMatch.click(); usleep(400_000); w.buttons["CommonSettingsOK"].click(); sleep(1)
        let a = state("1-设定后"); rec("设定后（重启前）", "背景图片、宏、单词文件都能用", "选图片=\(e3 ?? false) 选文件夹=\(e4 ?? false) \(pm) 绿色=\(a.green) 宏=\(a.macro)（\(a.msg)） 候补=\(a.words)", a.green > 1000 && a.macro && a.words >= 2, shot: true)
        quit(); x.launch(); _ = editor.waitForExistence(timeout: 15); let b = state("2-重启后")
        rec("S271 背景画像：重启后", "还显示", "绿色 \(a.green) → \(b.green)", b.green > 1000, shot: true)
        rec("S272 登録マクロ（選んだフォルダー）：重启后", "还能执行", "执行了=\(b.macro) 提示「\(b.msg)」", b.macro, shot: true)
        rec("単語ファイル：重启后", "还有候补", "候补 \(a.words) → \(b.words)", b.words >= 2)
        _ = page8("CommonSettings", "マクロ"); esc(); usleep(500_000); newDoc(""); let c = state("3-打开过マクロ页"); rec("打开一次共通設定「マクロ」以后", "记录", "绿色=\(c.green) 宏=\(c.macro)（\(c.msg)）", nil); app.terminate()
    }
    /// S274・S275：设定的「エクスポート」「インポート」用真的文件面板走一遍（单元测试把面板换掉了）。
    /// 沙盒版（TestFlight 版和它一样）：面板给的权限只有选的那个文件，写在旁边的临时文件（CProfile::WriteProfile 的 .tmp）和 .kwd 都写不了。
    /// 第 1 遍什么权限都没有；第 2 遍先用共通設定「マクロ」的「参照」选这个文件夹（给了文件夹的权限），再写、再读回来
    func testU61_ExportImportPanels() {
        area = "u61-設定のエクスポート"
        guard let x = sandboxApp8(["-SakuraUITesting", "YES", "-ApplePersistenceIgnoreState", "YES", "-AppleLanguages", "(ja)", "-SakuraUITestingHome", "u8ex-\(UUID().uuidString.prefix(6))"]) else { skip("S274", "没有沙盒签名的副本（SAKURA_SANDBOX_APP）"); return }
        app = x; _ = editor.waitForExistence(timeout: 15); editor.click()
        let dir = Self.dir.appendingPathComponent("files/u61"); try? FileManager.default.removeItem(at: dir); try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        func files() -> Set<String> { Set(((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []).map { $0.precomposedStringWithCanonicalMapping }) }
        func panel() -> XCUIElement? { for _ in 0..<20 { for id in ["save-panel", "open-panel"] { for q in [app.dialogs[id], app.windows[id], app.sheets[id]] where q.exists { return q } }; usleep(300_000) }; return nil }
        func go(_ p: XCUIElement, _ path: String) { setInput("com.apple.keylayout.ABC"); p.typeKey("g", modifierFlags: [.command, .shift]); sleep(1); app.typeText(path); app.typeKey(.return, modifierFlags: []); sleep(2) }
        /// 提示（按钮很少的小窗口）的文字，按 OK 关掉
        func alert8() -> String {
            for q in [app.dialogs, app.sheets] { for d in q.allElementsBoundByIndex where d.exists && d.buttons.count <= 3 && d.buttons["OK"].exists && !d.identifier.hasSuffix("Dialog") {
                let t = d.staticTexts.allElementsBoundByIndex.compactMap { $0.value as? String }.filter { !$0.isEmpty && $0 != "Sakura Note" }.joined(separator: " / "); d.buttons["OK"].firstMatch.click(); usleep(600_000); return t.replacingOccurrences(of: dir.path, with: "…") } }
            return "没有"
        }
        /// 強調キーワードのあるタイプ別設定は、隣の .kwd も読み書きするので、アプリがフォルダーの許可を求める（B20・B21）：「許可」を押す
        func allow8() { let b = app.buttons.matching(NSPredicate(format: "title == '許可' OR label == '許可'")).firstMatch; if b.waitForExistence(timeout: 2) { b.click(); sleep(2) } }
        func export(_ b: XCUIElement, _ stem: String) -> (def: String, made: [String], msg: String) {
            let before = files(); guard b.exists else { return ("", [], "没有按钮") }; b.click(); guard let p = panel() else { return ("", [], "没有面板") }
            let nf = p.textFields["saveAsNameTextField"].firstMatch; _ = nf.waitForExistence(timeout: 3); let def = nf.value as? String ?? "?"
            go(p, dir.path); nf.click(); nf.typeKey("a", modifierFlags: .command); nf.typeText(stem); _ = shot("u61-panel-\(stem)"); app.typeKey(.return, modifierFlags: []); sleep(2); allow8()
            _ = shot("u61-\(stem)"); let m = alert8(); if p.exists { app.typeKey(.escape, modifierFlags: []); usleep(500_000) }; return (def, files().subtracting(before).sorted(), m)
        }
        func importBack(_ b: XCUIElement, _ name: String) -> (can: Bool, msg: String) {
            b.click(); guard let p = panel() else { return (false, "没有面板") }
            go(p, dir.appendingPathComponent(name).path); let ok = p.buttons["OKButton"].firstMatch, can = ok.exists && ok.isEnabled
            if can { ok.click() } else { app.typeKey(.escape, modifierFlags: []) }; sleep(2); allow8()
            let c = dlgEl("TypeAscertainDialog"); if c.exists { _ = shot("u61-インポート確認"); c.buttons["OK"].firstMatch.click(); sleep(1) }
            return (can, alert8())
        }
        func bad(_ m: String) -> Bool { ["失敗", "できません", "出来ません", "不正", "開けません", "ありません", "違います", "中止", "見つかりません"].contains { m.contains($0) } }
        func run(_ n: Int) {
            let head = n == 1 ? "S274 只有选的文件的权限" : "有文件夹的权限（对照）"
            for (kind, page, prefix, ext) in [("CommonSettings", "キー割り当て", "IDC_BUTTON_", "key"), ("CommonSettings", "カスタムメニュー", "IDC_BUTTON_", "mnu"), ("CommonSettings", "強調キーワード", "IDC_BUTTON_", "kwd"), ("CommonSettings", "メインメニュー", "IDC_BUTTON_", "ini"),
                                              ("TypeSettings", "カラー", "IDC_BUTTON_", "col"), ("TypeSettings", "正規表現キーワード", "IDC_BUTTON_REGEX_", "rkw"), ("TypeSettings", "キーワードヘルプ", "IDC_BUTTON_KEYHELP_", "txt")] {
                let w = page8(kind, page), e = export(w.buttons[prefix + "EXPORT"].firstMatch, "r\(n)\(ext)")
                var ok = !e.made.isEmpty && !bad(e.msg), back = ""
                if n == 2, let f = e.made.first { let i = importBack(w.buttons[prefix + "IMPORT"].firstMatch, f); ok = ok && i.can && !bad(i.msg); back = " 读回来：能选=\(i.can) 提示「\(i.msg)」" }
                rec("\(head)：\(page) のエクスポート", "写出 r\(n)\(ext).\(ext)", "面板里的名字=「\(e.def)」 写出的文件=\(e.made) 提示「\(e.msg)」\(back)", ok); esc(); usleep(600_000); if w.exists { esc(); usleep(500_000) }
            }
            for row in [0, 2] {
                _ = menu(["設定", "タイプ別設定一覧..."]); sleep(1); let d = dlgEl("TypeListDialog"), r = d.tables["IDC_LIST_TYPES_table"].firstMatch.tableRows.element(boundBy: row); if r.exists { r.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5)).click(); usleep(400_000) }
                let e = export(d.buttons["IDC_BUTTON_EXPORT"].firstMatch, "r\(n)type\(row)"); var ok = e.made.contains { $0.hasPrefix("r\(n)type") } && !bad(e.msg) && (row == 0 || files().contains { $0.hasSuffix("C++.kwd") }), back = ""	// 2 回目の .kwd は 1 回目のものに上書きする（新しくできたファイルには出ない）
                if n == 2, let f = e.made.first(where: { $0.hasPrefix("r\(n)type") }) { let i = importBack(d.buttons["IDC_BUTTON_IMPORT"].firstMatch, f); ok = ok && i.can && !bad(i.msg); back = " 读回来：能选=\(i.can) 提示「\(i.msg)」" }
                rec("\(head)：タイプ別設定一覧 \(row == 0 ? "基本" : "C/C++") のエクスポート", "写出 .ini\(row == 0 ? "" : "，和用到的关键字的 .kwd")。面板里的名字：原版把「/」换成全角的「／」", "面板里的名字=「\(e.def)」 写出的文件=\(e.made) 提示「\(e.msg)」\(back)", ok); esc(); usleep(600_000)
            }
        }
        run(1)
        let w = page8("CommonSettings", "マクロ"); w.buttons["IDC_MACRODIRREF"].firstMatch.click(); if let p = panel() { go(p, dir.path); let ok = p.buttons["OKButton"].firstMatch; if ok.exists && ok.isEnabled { ok.click() }; sleep(1) }; rec("给文件夹的权限（共通設定「マクロ」の「参照」）", "选了 u61", (read8(w, "IDC_MACRODIR") as NSString).lastPathComponent, read8(w, "IDC_MACRODIR").contains("u61")); esc(); usleep(600_000)
        run(2); rec("最后文件夹里的文件", "没有 .tmp 剩下", files().sorted().joined(separator: ", "), !files().contains { $0.hasSuffix(".tmp") }); app.terminate()
        // 别的 Mac 上（没有这个文件夹的权限）读回来：.ini 旁边的 .kwd 读不了
        guard let y = sandboxApp8(["-SakuraUITesting", "YES", "-ApplePersistenceIgnoreState", "YES", "-AppleLanguages", "(ja)", "-SakuraUITestingHome", "u8im-\(UUID().uuidString.prefix(6))"]) else { return }
        app = y; _ = editor.waitForExistence(timeout: 15); editor.click(); _ = menu(["設定", "タイプ別設定一覧..."]); sleep(1); let d = dlgEl("TypeListDialog"), r = d.tables["IDC_LIST_TYPES_table"].firstMatch.tableRows.element(boundBy: 2); if r.exists { r.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5)).click(); usleep(400_000) }
        if let f = files().first(where: { $0.hasPrefix("r2type2") }) { let i = importBack(d.buttons["IDC_BUTTON_IMPORT"].firstMatch, f); rec("S275 没有文件夹的权限时，タイプ別設定一覧 C/C++ のインポート", "旁边的 .kwd 也读进来（失败的文件前面有「×」）", "\(f) 能选=\(i.can) 提示「\(i.msg)」", i.can && !i.msg.contains("×") && !bad(i.msg)) } else { skip("S275", "第 2 遍没有写出 C/C++ 的 .ini") }
        app.terminate()
    }
    /// S277：数字小键盘的 Enter（MacBook 是 fn＋Return）加 ⇧、⌥、⌃、⌘ 时的动作。⇧＋Enter 应该换行（原版和 ⇧＋Return 一样），不能插入看不见的控制字符 U+0003
    func testU62_KeypadEnter() {
        area = "u62-テンキーの Enter"
        launch(newHome: true); editor.click()
        for (name, flags, want) in [("Enter", [], "a⏎b"), ("⇧Enter", .shift, "a⏎b"), ("⌥Enter", .option, "a⏎b"), ("⌃Enter", .control, "a⏎b"), ("⌘Enter", .command, "ab")]	/* ⌥・⌃ は本体の Return と同じ（macOS の決まり） */ as [(String, XCUIElement.KeyModifierFlags, String)] {
            app.typeKey("a", modifierFlags: .command); app.typeKey(.delete, modifierFlags: []); app.typeText("a"); app.typeKey(.enter, modifierFlags: flags); usleep(400_000); app.typeText("b"); usleep(400_000)
            let got = text.replacingOccurrences(of: "\r\n", with: "⏎").replacingOccurrences(of: "\n", with: "⏎").replacingOccurrences(of: "\r", with: "⏎").unicodeScalars.map { $0.value < 0x20 ? "<\(String($0.value, radix: 16))>" : String($0) }.joined()
            rec("S277 テンキーの \(name)", want, "\(got)\(app.dialogs.count + app.sheets.count > 0 ? "（出了对话框）" : "")", got == want); if app.dialogs.count + app.sheets.count > 0 { esc() }
        }
        _ = shot("u62-テンキー")
    }
    /// S277：⌃⌥＋字母等不能插入看不见的控制字符（原版：コントロールコード入力禁止，只响一声）
    func testU63_ControlCharacters() {
        area = "u63-制御文字"
        launch(newHome: true); editor.click()
        for (name, key, flags) in [("⌃⌥A", "a", [.control, .option]), ("⌃⌥S", "s", [.control, .option]), ("⌃⌥⇧D", "d", [.control, .option, .shift]), ("⌃⇧Q", "q", [.control, .shift]), ("⌃]", "]", .control), ("⌃⌥L", "l", [.control, .option])] as [(String, String, XCUIElement.KeyModifierFlags)] {
            app.typeKey("a", modifierFlags: .command); app.typeKey(.delete, modifierFlags: []); app.typeText("ab"); app.typeKey(key, modifierFlags: flags); usleep(500_000)
            let got = text.unicodeScalars.map { $0.value < 0x20 ? "<\(String($0.value, radix: 16))>" : String($0) }.joined()
            rec("S277 \(name)", "ab（什么都不插入）", got, got == "ab")
        }
        _ = shot("u63-制御文字")
    }

    // MARK: - U64 沙盒版：開いているファイルを、沙盒の外のプログラム（Finder・ターミナル・vim）が改名・移動・置き換え・削除する（S278）

    /// run-full-retest.sh が動かしている tools/mover.swift に頼む（沙盒の外で、Finder と同じ NSFileCoordinator を使う）
    private func mover8(_ what: String, _ a: String, _ b: String = "") -> String {
        let box = Self.dir.appendingPathComponent("mover"), id = UUID().uuidString, reply = box.appendingPathComponent("reply-\(id)")
        try? FileManager.default.createDirectory(at: box, withIntermediateDirectories: true)
        try? "\(id)\n\(what)\n\(a)\n\(b)\n".write(to: box.appendingPathComponent("request"), atomically: true, encoding: .utf8)
        _ = waitFor(timeout: 8) { FileManager.default.fileExists(atPath: reply.path) }
        return (try? String(contentsOf: reply, encoding: .utf8)) ?? "返事がない"
    }
    func testU64_SandboxRename() {
        area = "u64-沙盒版：開いている間に改名"
        guard let root = outsideDir8 else { skip("S278", "没有容器外面的文件夹（SAKURA_OUTSIDE_DIR）"); return }
        let cases: [(name: String, act: String, to: String, want: String)] = [
            ("Finder で改名", "move", "c1/b.txt", "c1/b.txt"), ("Finder で別のフォルダーへ", "move", "c2/sub/a.txt", "c2/sub/a.txt"), ("Finder で拡張子を変える", "move", "c3/a.html", "c3/a.html"),
            ("mv で改名", "mv", "c4/b.txt", "c4/b.txt"), ("別のファイルで置き換え（vim など）", "replace", "新\\n2\\n", "c5/a.txt"), ("中身を書き換え（echo > など）", "write", "新\\n2\\n", "c6/a.txt"),
            ("Finder で削除", "delete", "", "c7/a.txt"), ("上のフォルダーを Finder で改名", "move", "n8", "n8/a.txt"),
            ("上のフォルダーを mv で改名", "mv", "n9", "n9/a.txt"),
        ]
        for (i, c) in cases.enumerated() {
            let base = "\(root)/u64", dir = "\(base)/c\(i + 1)", file = dir + "/a.txt"
            let ready = mover8("make", file, "1\\n2\\n"); guard ready == "OK" else { rec("S278 \(c.name)", "準備できる", ready, nil); return }
            guard let x = sandboxApp8(["-SakuraUITesting", "YES", "-ApplePersistenceIgnoreState", "YES", "-AppleLanguages", "(ja)", "-SakuraUITestingHome", "u8rn-\(UUID().uuidString.prefix(6))"]) else { skip("S278", "没有沙盒签名的副本（SAKURA_SANDBOX_APP）"); return }
            app = x; _ = editor.waitForExistence(timeout: 15); editor.click()
            guard openViaPanel(URL(fileURLWithPath: file)) else { rec("S278 \(c.name)", "開ける", "パネルから開けない \(message() ?? "")", nil, shot: true); app.terminate(); continue }
            let done = mover8(c.act, ["n8", "n9"].contains(c.to) ? dir : file, ["move", "mv"].contains(c.act) ? "\(base)/\(c.to)" : c.to); sleep(6)
            let title = app.windows.firstMatch.title, note = message()
            if note != nil { _ = shot("u64-\(i + 1)-提示"); app.typeKey(.return, modifierFlags: []); sleep(2) }	// 「再ロードしますか?」は「はい」
            let now = editor.exists ? text : "（編集画面がない）", more = message(); if more != nil { _ = shot("u64-\(i + 1)-提示2"); app.typeKey(.return, modifierFlags: []); sleep(1) }
            guard alive, editor.exists else { rec("S278 \(c.name)", "開いたまま", "動かした=\(done) 提示=\(note ?? "なし")／\(more ?? "なし") App=\(alive)", false); app.terminate(); continue }
            editor.click(); app.typeKey(.upArrow, modifierFlags: .command); editor.typeText("X"); key("s", .command); sleep(2)
            var asked: [String] = []
            for _ in 0..<3 {	// 保存のときの問い：文とボタンを記録して、既定のボタン（Return）を押す
                guard let m = message() else { break }
                let box = app.sheets.firstMatch.exists ? app.sheets.firstMatch : app.dialogs.firstMatch
                asked.append("\(m.prefix(90)) \(box.buttons.allElementsBoundByIndex.map(\.title).filter { !$0.isEmpty })"); _ = shot("u64-\(i + 1)-保存-\(asked.count)")
                app.typeKey(.return, modifierFlags: []); sleep(2)
            }
            for _ in 0..<3 where message() != nil { asked.append("（まだ残っている→Esc）"); esc(); usleep(600_000) }	// 「置き換えますか?」などで止まったとき
            let folder = ["n8", "n9"].contains(c.to) ? "\(base)/\(c.to)" : dir, first = mover8("tree", folder), title2 = app.windows.firstMatch.title
            if editor.exists { editor.click(); editor.typeText("Y"); key("s", .command); sleep(2) }
            let again = message(); if again != nil { esc() }
            let last = mover8("tree", folder), name = String(c.want.drop { $0 != "/" }.dropFirst())
            let saved = last.components(separatedBy: "\"").count == 3 && last.hasPrefix(name + "=") && last.contains("X") && last.contains("Y")
            rec("S278 \(c.name)", "\(name) に保存される（ほかのファイルはできない）", "動かした=\(done) 題名=\(title) 提示=\(note ?? "なし")／\(more ?? "なし") 本文=\(now.debugDescription) 保存のとき=\(asked.isEmpty ? "何も聞かない" : asked.joined(separator: " → ")) 題名=\(title2) 1 回目=\(first) 2 回目=\(again ?? "何も聞かない") → \(last)", saved && again == nil, shot: true)
            app.terminate()
        }
    }

    // MARK: - U65〜U69 以前只在程序里量过的，在真的 App 里再确认一次

    /// 面板（保存・打开）出来以后，用 ⇧⌘G 到那个路径，按「OK」
    private func pick8(_ path: String) -> Bool {
        var p: XCUIElement?; for _ in 0..<20 where p == nil { for id in ["open-panel", "save-panel"] { for q in [app.dialogs[id], app.windows[id], app.sheets[id]] where p == nil && q.exists { p = q } }; if p == nil { usleep(300_000) } }
        guard let p else { return false }; setInput("com.apple.keylayout.ABC"); p.typeKey("g", modifierFlags: [.command, .shift]); sleep(1); app.typeText(path); app.typeKey(.return, modifierFlags: []); sleep(2)
        let ok = p.buttons["OKButton"].firstMatch; guard ok.exists, ok.isEnabled else { return false }; ok.click(); sleep(1); return true
    }

    /// S207：Grep置換は新しいファイルを作って置き換えるので、権限・タグ・作成日などがなくなる（原版の Windows にはこれらがない）
    func testU65_GrepReplaceAttributes() {
        area = "u65-Grep置換 以后的文件属性"
        guard let root = outsideDir8 else { skip("S207", "没有容器外面的文件夹（SAKURA_OUTSIDE_DIR）"); return }
        let dir = "\(root)/u65", ready = mover8("attrs", dir), before = mover8("stat", dir); guard ready == "OK" else { rec("S207 准备文件", "OK", ready, nil); return }
        guard let x = sandboxApp8(["-SakuraUITesting", "YES", "-ApplePersistenceIgnoreState", "YES", "-AppleLanguages", "(ja)", "-SakuraUITestingHome", "u8gr-\(UUID().uuidString.prefix(6))"]) else { skip("S207", "没有沙盒签名的副本（SAKURA_SANDBOX_APP）"); return }
        app = x; _ = editor.waitForExistence(timeout: 15); editor.click(); _ = menu(["検索", "Grep置換..."]); sleep(1)
        for (id, s) in [("IDC_COMBO_TEXT", "needle"), ("IDC_COMBO_TEXT2", "NEEDLE"), ("IDC_COMBO_FILE", "*.sh;*.txt")] { let c = app.comboBoxes[id].firstMatch; guard c.waitForExistence(timeout: 4) else { rec("S207 Grep置換", "打开", "找不到 \(id)", nil, shot: true); return }; c.click(); app.typeKey("a", modifierFlags: .command); app.typeText(s); usleep(300_000) }
        app.buttons["IDC_BUTTON_FOLDER"].firstMatch.click(); let chosen = pick8(dir); _ = shot("u65-1-Grep置換"); app.buttons["IDOK"].firstMatch.click()
        let v = app.windows.matching(NSPredicate(format: "title BEGINSWITH 'needle'")).firstMatch.textViews["editor"]; _ = waitFor(timeout: 15) { (v.value as? String)?.contains("置換しました") == true }; _ = shot("u65-2-結果")
        let log = (v.exists ? v.value as? String ?? "" : "（没有结果窗口）\(message() ?? "")").components(separatedBy: CharacterSet.newlines).filter { $0.contains("置換しました") || $0.contains("エラー") || $0.contains("失敗") || $0.contains("没有结果") }.joined(separator: " / ")
        let after = mover8("stat", dir); rec("S207 Grep置換（needle → NEEDLE）以后的文件", "只有内容变了，别的和以前一样：\(before)", "选了文件夹=\(chosen) 结果=\(log) → \(after)", after.components(separatedBy: "；").filter { !$0.contains(".skrold") }.joined(separator: "；").replacingOccurrences(of: "NEEDLE", with: "needle") == before && after.contains("NEEDLE")); app.terminate()	// .skrold：留下来的原来的文件
    }

    /// S180：VB のアウトライン解析：254 文字の単語のすぐ後ろに絵文字があると、終わりの 0 が配列の外に出て例外 → 落ちる
    func testU66_VbLongWord() {
        area = "u66-VB 的アウトライン解析"
        for (name, word) in [("253 字＋emoji（对照）", String(repeating: "A", count: 253) + "😀"), ("254 字＋emoji", String(repeating: "A", count: 254) + "😀")] {
            let f = write("u66-\(word.count).bas", Data("Public Sub \(word)()\r\nEnd Sub\r\nPublic Sub Last()\r\nEnd Sub\r\n".utf8)); launch(newHome: true); _ = openViaPanel(f); editor.click(); let m = menu(["検索", "アウトライン解析..."]), dead = app.wait(for: .notRunning, timeout: 10)	// 闪退后做报告的几秒里，看起来还在运行
            if !dead { _ = shot("u66-\(name)") }
            rec("S180 .bas 文件里有 \(name) 的名字 → アウトライン解析", "不闪退", dead ? "App 闪退（菜单=\(m)）" : "没有闪退 菜单=\(m)", !dead); if !dead { app.terminate() }
        }
    }

    /// S187：壊れた「キー割り当て」ファイルのインポート（キーコードが 0〜255 の外）
    func testU67_BrokenKeyFile() {
        area = "u67-坏的键位文件"
        func file(_ codes: [Int]) -> Data { Data(("[Info]\r\nKEYBIND_VERSION=SakuraKeyBind_Ver4\r\nKEYBIND_COUNT=100\r\n[KeyBind]\r\n" + codes.enumerated().map { String(format: "KeyBind[%03d]=%04x,0,0,0,0,0,0,0,0,K%d\r\n", $0.offset, $0.element, $0.offset) }.joined()).utf8) }
        for (name, codes) in [("正常的（对照）", Array(0x41...0x5A)), ("有 1 个键的代码是 1234", [0x41, 0x1234, 0x42]), ("100 个键的代码都不对", (0..<100).map { 0x0180 + $0 * 0x143 })] {
            let f = write("u67-\(codes.count).key", file(codes)); launch(newHome: true); let w = page8("CommonSettings", "キー割り当て"); w.buttons["IDC_BUTTON_IMPORT"].firstMatch.click(); let ok = pick8(f.path); sleep(2)
            let m = alive ? message() ?? "没有提示" : "-"; if alive { _ = shot("u67-\(codes.count)-读进来以后"); if message() != nil { app.typeKey(.return, modifierFlags: []); sleep(1) }; w.buttons["CommonSettingsOK"].firstMatch.click(); sleep(1) }
            var after = "-"; if alive { editor.click(); editor.typeText("a"); after = text; _ = page8("CommonSettings", "キー割り当て"); _ = shot("u67-\(codes.count)-再打开设定"); esc() }
            rec("S187 キー割り当て のインポート：\(name)", "不闪退（不对的跳过，或者说文件不对）", alive ? "没有闪退 选了=\(ok) 提示=\(m) 打字=\(after)" : "App 闪退（选了=\(ok)）", alive); if alive { app.terminate() }
        }
    }

    /// S108：「閉じて開く」のパネルが開いている間に元のウィンドウを閉じて、それからファイルを選ぶ
    func testU68_CloseAndOpen() {
        area = "u68-閉じて開く"
        let a = write("u68a.txt", Data("aaa\n".utf8)), b = write("u68b.txt", Data("bbb\n".utf8)), c = write("u68c.txt", Data("ccc\n".utf8))
        launch(newHome: true); _ = openViaPanel(b); _ = openViaPanel(a); editor.click(); _ = menu(["ファイル", "閉じて開く..."]); sleep(2); _ = shot("u68-1-面板")
        let w = documentWindow("u68a.txt"), red = w.buttons[XCUIIdentifierCloseWindow].firstMatch, can = red.exists && red.isHittable; if can { red.click(); sleep(1) }
        let left = titles, ok = pick8(c.path); sleep(2); _ = shot("u68-2-选了文件以后")
        rec("S108 面板开着时关掉原来的窗口，再选 u68c.txt", "u68c.txt 打开", "能关=\(can) 关了以后=\(left) 选了=\(ok) 最后=\(titles)", can && ok ? titles.contains { $0.contains("u68c") } : nil); app.terminate()
    }

    /// S110：たくさんの行を選んでドラッグすると、選んだ行全部の絵を作る（メモリーは外から見る。sampler は run13 の記録を参照）
    func testU69_DragManyLines() {
        area = "u69-拖动很多行"
        for lines in [1000, 3000] {
            let f = write("u69-\(lines).txt", Data((1...lines).map { String(format: "%04d alpha bravo charlie delta echo foxtrot golf hotel india\n", $0) }.joined().utf8))
            launch(newHome: true); _ = openViaPanel(f); editor.click(); let g = grid(); key("a", .command); usleep(600_000); _ = shot("u69-\(lines)-1-全选")
            let t0 = Date(); at(g, 5, 10).click(forDuration: 0.2, thenDragTo: at(g, 12, 30)); let sec = Date().timeIntervalSince(t0); sleep(1); _ = shot("u69-\(lines)-2-拖动以后")
            key("a", .command); usleep(300_000); let c = copied()
            rec("S110 全选 \(lines) 行，拖动一点再放开（放在选中的地方里面）", "内容不变，内存不会涨很多（看外面的记录）", String(format: "%.1f 秒，%d 字", sec, c.count), alive); app.terminate()
        }
    }

    /// Grep の途中で App を隠す（⌘H）：隠していても終わるか・遅くならないか（App Nap）、終わったときに勝手に前へ出てこないか。
    /// 400 ファイル × 遅い正規表現で 35 秒くらいかかる。時間は、画面の件数の行（4 秒おきに見る）と、外から量る CPU（sampler は run13 の記録を参照）の両方で見る
    func testU70_GrepWhileHidden() {
        area = "u70-Grep 进行中隐藏 App"
        var folder = ""; let body = Data(String(repeating: String(repeating: "x", count: 20) + " zy\n", count: 10).utf8)
        for i in 0..<400 { folder = write("u70/f\(i).txt", body).deletingLastPathComponent().path }
        var took = [Double]()
        for hide in [false, true] {
            launch(["-GREPMODE", "-GKEY=(x+x+)+y", "-GFILE=*.txt", "-GFOLDER=\(folder)", "-GOPT=RP"], newHome: true, click: false); let t = Date()
            sleep(2); _ = shot("u70-\(hide ? 2 : 1)-进行中"); if hide { app.typeKey("h", modifierFlags: .command); sleep(1) }
            let during = app.state, v = app.textViews["editor"].firstMatch; var done = false
            while !done && Date().timeIntervalSince(t) < 200 { sleep(4); done = v.exists && (v.value as? String)?.contains("個が検索されました") == true }
            took.append(Date().timeIntervalSince(t)); let after = app.state
            if hide { app.activate(); sleep(2) }; let tail = text.replacingOccurrences(of: "\r", with: "\n").split(separator: "\n").last.map(String.init) ?? ""; _ = shot("u70-\(hide ? 2 : 1)-结束以后")
            rec(hide ? "Grep 进行中按 ⌘H" : "Grep 进行中不动（对照）", hide ? "藏起来以后也跑完，时间差不多，跑完不会自己跑到前面" : "跑完", String(format: "%.0f 秒，跑完=%@ 进行中的状态=%d 跑完时的状态=%d（3＝在后面，4＝在前面） 最后一行「%@」", took.last!, "\(done)", during.rawValue, after.rawValue, tail), done && (!hide || after == .runningBackground)); app.terminate()
        }
        rec("时间", "差不多", took.map { String(format: "%.0f 秒", $0) }.joined(separator: " → "), took.count == 2 ? took[1] < took[0] * 1.5 + 5 : nil)
    }

    /// S281：タイプ別設定『ウィンドウ』の背景画像を「Scroll」の X・Y とも外したとき、スクロールしても画像は動かないか（原版は窓口に固定）。
    /// 対照：外さない（初期値）ときは文字と一緒に動く
    func testU71_FixedBackground() {
        area = "u71-固定的背景图片"
        let doc = write("u71.txt", Data((1...300).map { "\($0) 行目の文章です。abc あいう" }.joined(separator: "\n").utf8)), img = png8("u71.png", 240, 180, (1, 0, 1), dpi: 72)
        for fixed in [true, false] {
            let f = fixed ? "0" : "1"
            _ = openPathLaunch(doc, ["-SakuraUITestingSettings", "Types(.txt)/bgImgPath=\(img.path);Types(.txt)/bgImgPos=0;Types(.txt)/bgImgRepeartX=0;Types(.txt)/bgImgRepeartY=0;Types(.txt)/bgImgScrollX=\(f);Types(.txt)/bgImgScrollY=\(f);Types(.txt)/bgImgOpacity=255"]); sleep(1)
            let pane = app.scrollViews["editorPane"].firstMatch, name = fixed ? "Scroll 不打勾" : "Scroll 打勾（对照）"
            func box() -> CGRect { guard let i = img8(pane) else { return .zero }; let k = CGFloat(i.w) / max(1, pane.frame.width), b = i.find((255, 0, 255)).box; return CGRect(x: (b.minX / k).rounded(), y: (b.minY / k).rounded(), width: (b.width / k).rounded(), height: (b.height / k).rounded()) }
            func say(_ r: CGRect) -> String { "\(Int(r.minX)),\(Int(r.minY)) \(Int(r.width))×\(Int(r.height))" }
            let start = box(); _ = shot("u71-\(fixed ? 1 : 2)-开始")
            var seen = [say(start)], same = true
            for (n, d) in [("往下滚一点", -60), ("再往下滚", -260), ("往上滚", 200)] as [(String, CGFloat)] {
                pane.scroll(byDeltaX: 0, deltaY: d); usleep(900_000); let b = box(); seen.append("\(n) \(say(b))"); if b != start { same = false }; _ = shot("u71-\(fixed ? 1 : 2)-\(n)")
            }
            rec("背景图片，\(name)", fixed ? "滚动以后图片一直在左上角，还是 1 张" : "图片跟着文字动", seen.joined(separator: "；"), start.width > 0 && same == fixed)	// 一开始就没画出来的话，两种都是 NG
            app.terminate()
        }
    }

    /// 窓口の中のメニューバー（ファイル(F) …）から選ぶ。フルスクリーンでは上部のメニューバーが隠れていて押せない
    func barMenu(_ path: [String]) -> Bool {
        let head = app.descendants(matching: .any)["windowMenuBar"].children(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", path[0] + "(")).firstMatch
        guard head.waitForExistence(timeout: 3) else { return false }; head.click(); usleep(800_000)
        guard let x = app.menuItems.matching(NSPredicate(format: "title == %@", path[1])).allElementsBoundByIndex.first(where: { $0.isHittable }) else { esc(); esc(); return false }
        x.click(); return true
    }

    /// フルスクリーンのまま、メニューから開く窓口（testU54 は F1 でヘルプを開こうとして開かなかった）：同じ画面に出るか、閉じるとフルスクリーンのままか
    func testU72_FullScreenWindows() {
        area = "u72-フルスクリーンで開く窓口"
        let f = write("u72/main.txt", Data("int main(void)\n{\n}\n".utf8)), folder = f.deletingLastPathComponent().path
        _ = openPathLaunch(f, []); editor.click(); key("f", [.command, .control]); sleep(3); let full = window.frame
        let cases: [(String, [String])] = [("ヘルプ目次", ["ヘルプ", "ヘルプ目次"]), ("バージョン情報", ["ヘルプ", "バージョン情報"]), ("ファイルのプロパティ", ["ファイル", "ファイルのプロパティ"]), ("タイプ別設定一覧", ["設定", "タイプ別設定一覧..."]),
            ("タイプ別設定", ["設定", "タイプ別設定..."]), ("フォント設定", ["設定", "フォント設定..."]), ("履歴の管理", ["設定", "履歴の管理..."]), ("ウィンドウ一覧", ["ウィンドウ", "ウィンドウ一覧..."]), ("ファイルツリー", ["検索", "ファイルツリー"]),
            ("アウトプット", ["ウィンドウ", "アウトプット"]), ("Grep の結果", ["検索", "Grep..."])]
        func list() -> [String] { (app.windows.allElementsBoundByIndex + app.dialogs.allElementsBoundByIndex + app.sheets.allElementsBoundByIndex).map { "\($0.title.isEmpty ? $0.identifier : $0.title)[\(box($0.frame))]" } }
        for (name, path) in cases {
            guard alive else { rec(name, "動いている", "落ちた", false); return }
            let before = list(), ok = barMenu(path); sleep(2)
            if name == "Grep の結果" {
                let word = app.comboBoxes["IDC_COMBO_TEXT"].firstMatch, dir = app.comboBoxes["IDC_COMBO_FOLDER"].firstMatch, files = app.comboBoxes["IDC_COMBO_FILE"].firstMatch
                for (e, t) in [(word, "main"), (files, "*.txt"), (dir, folder)] where e.exists { e.click(); app.typeKey("a", modifierFlags: .command); app.typeText(t) }
                let go = app.buttons["IDOK"].firstMatch; if go.exists { go.click() }; sleep(4)
            }
            let after = list(); _ = screenShotCropped("u72-\(name)-FULLSCREEN", full)
            esc(); usleep(700_000); closeHelp()
            if list().count > before.count, let extra = (app.windows.allElementsBoundByIndex + app.dialogs.allElementsBoundByIndex).first(where: { abs($0.frame.width - full.width) > 2 && $0.buttons["_XCUI:CloseWindow"].exists }) { extra.buttons["_XCUI:CloseWindow"].firstMatch.click(); usleep(900_000) }
            guard alive else { rec(name, "動いている", "閉じたら App が終わった", false); return }
            let left = list(), still = app.windows.allElementsBoundByIndex.contains { $0.textViews["editor"].exists && abs($0.frame.width - full.width) < 2 }
            rec(name, "同じ画面に出て、閉じるとフルスクリーンのまま", "メニュー=\(ok) 前 \(before) → 開いた後 \(after) → 閉じた後 \(left)", after.count > before.count || after != before ? still : nil)
        }
        app.terminate()
    }

    /// S283：折り返し桁が窓口の右の端より少し先にあるとき、右へスクロールすると折り返し桁縦線（初期値で表示）が出るか。対照：スクロールしてから窓口の大きさを変える（全部描き直す）
    func testU73_WrapLineAfterScroll() {
        area = "u73-往右滚动以后的竖线"
        let doc = write("u73.txt", Data((1...12).map { "\($0) 行目の文章です。" + String(repeating: "abc あいう ", count: $0 % 4 == 1 ? 14 : 3) }.joined(separator: "\n").utf8))
        _ = openPathLaunch(doc, ["-SakuraUITestingSettings", "Types(.txt)/nTextWrapMethod=1;Types(.txt)/nInts=1,125,0,4,-1,-1,0,1,1,0,0,0;Types(.txt)/C[RAP]=1,0,ff00ff,f0fbff,0"]); sleep(1)
        let pane = app.scrollViews["editorPane"].firstMatch
        /// 縦線：同じ x に高さの 8 割以上ある、その色の点
        func line() -> String { guard let i = img8(pane) else { return "撮れない" }; var hit: [Int] = []; for x in 0..<i.w { var n = 0; for y in 0..<i.h { let p = i.rgb(x, y); if p.0 > 200 && p.1 < 80 && p.2 > 200 { n += 1 } }; if n > i.h * 6 / 10 { hit.append(x) } }; return hit.isEmpty ? "竖线没有" : "竖线在 \(hit[0] * Int(pane.frame.width) / max(1, i.w))" }
        let start = line(); _ = shot("u73-1-开始"); pane.scroll(byDeltaX: -220, deltaY: 0); sleep(1)
        let moved = line(); _ = shot("u73-2-往右滚了以后"); editor.typeText("x"); usleep(700_000); _ = shot("u73-3-再打一个字"); pane.scroll(byDeltaX: -220, deltaY: 0); usleep(700_000)
        let r = window.frame, edge = window.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 0.5)).withOffset(CGVector(dx: -1, dy: 0)); edge.click(forDuration: 0.3, thenDragTo: edge.withOffset(CGVector(dx: 30, dy: 0))); sleep(1)
        let redrawn = line(); _ = shot("u73-4-改了窗口大小以后")
        rec("S283 「指定桁で折り返す」125 桁，往右滚到能看见折り返し桁", "滚过去就有竖线", "开始 \(start)；往右滚了以后 \(moved)；改了窗口大小（\(Int(r.width))→\(Int(window.frame.width))）以后 \(redrawn)", moved.hasPrefix("竖线在")); app.terminate()
    }

    /// S252 と S278 の対照：文字のある窓口から開いたファイル（新しい窓口に入る）を、開いている間にほかのプロセスが改名・移動する（本物の沙盒署名の App）。
    /// 題名は新しい名前になるはず（空の窓口へ開いたときはならない：testU64）。ウィンドウ一覧・パス名のコピー・ファイルのプロパティは？　保存するときに何を聞くか、どこへ保存されるか
    func testU74_RenameInNewWindow() {
        area = "u74-新しい窓口に開いたファイルを改名"
        guard let root = outsideDir8 else { skip("S252", "没有容器外面的文件夹（SAKURA_OUTSIDE_DIR）"); return }
        let base = "\(root)/u74"
        for (i, c) in [("Finder で改名", "move", "c1/b.txt"), ("Finder で別のフォルダーへ", "move", "c2/sub/a.txt"), ("mv で改名", "mv", "c3/b.txt")].enumerated() {
            let dir = "\(base)/c\(i + 1)", file = dir + "/a.txt", ready = mover8("make", file, "1\\n2\\n"); guard ready == "OK" else { rec("S252 \(c.0)", "準備できる", ready, nil); return }
            guard let x = sandboxApp8(["-SakuraUITesting", "YES", "-ApplePersistenceIgnoreState", "YES", "-AppleLanguages", "(ja)", "-SakuraUITestingHome", "u8rw-\(UUID().uuidString.prefix(6))"]) else { skip("S252", "没有沙盒签名的副本（SAKURA_SANDBOX_APP）"); return }
            app = x; _ = editor.waitForExistence(timeout: 15); editor.click(); editor.typeText("Q")
            guard openViaPanel(URL(fileURLWithPath: file)) else { rec("S252 \(c.0)", "開ける", "パネルから開けない \(message() ?? "")", nil, shot: true); app.terminate(); continue }
            func look(_ step: String) -> String {
                let title = titles.filter { $0.contains("txt") }.joined(separator: "・")
                _ = menu(["編集", "高度な操作", "このファイルのパス名をコピー"]); usleep(500_000); let path = clipboard().replacingOccurrences(of: base + "/", with: "")
                _ = menu(["ウィンドウ", "ウィンドウ一覧"]); usleep(500_000)
                let list = app.menuBars.menuItems.matching(NSPredicate(format: "title CONTAINS '/u74/'")).allElementsBoundByIndex.map { ($0.title as NSString).components(separatedBy: "/u74/").last ?? "" }; esc(); esc(); usleep(300_000)
                _ = menu(["ファイル", "ファイルのプロパティ"]); sleep(1); _ = shot("u74-\(i + 1)-\(step)-プロパティ"); esc(); usleep(400_000)
                return "題名「\(title)」 パス名「\(path)」 ウィンドウ一覧 \(list)"
            }
            let before = look("改名前"), done = mover8(c.1, file, "\(base)/\(c.2)"); sleep(6)
            let note = message(); if note != nil { esc() }; let after = look("改名後"); guard alive, editor.exists else { rec("S252 \(c.0)", "開いたまま", "App=\(alive)", false); return }
            app.typeKey(.upArrow, modifierFlags: .command); app.typeText("X"); key("s", .command); sleep(2); var asked: [String] = []
            for _ in 0..<3 {
                guard let m = message() else { break }; let box = app.sheets.firstMatch.exists ? app.sheets.firstMatch : app.dialogs.firstMatch
                asked.append("\(m.prefix(90)) \(box.buttons.allElementsBoundByIndex.map(\.title).filter { !$0.isEmpty })"); _ = shot("u74-\(i + 1)-保存-\(asked.count)"); app.typeKey(.return, modifierFlags: []); sleep(2)
            }
            let last = mover8("tree", dir), saved = look("保存後"), name = String(c.2.drop { $0 != "/" }.dropFirst())
            rec("S252 \(c.0)：題名", "新しい名前", "動かした=\(done) 提示=\(note ?? "なし") 前：\(before) → 後：\(after)", after.contains("「\((name as NSString).lastPathComponent)") && !(c.2.hasSuffix("b.txt") && after.hasPrefix("題名「a.txt")))
            rec("S252 \(c.0)：パス名・ウィンドウ一覧", "新しい名前", after, after.contains("パス名「\(c.2)」") && after.components(separatedBy: "一覧").last?.contains(c.2) == true)
            rec("S252 \(c.0)：保存", "\(name) に保存される（ほかのファイルはできない）", "保存のとき=\(asked.isEmpty ? "何も聞かない" : asked.joined(separator: " → ")) → \(last) 保存後：\(saved)", last.hasPrefix(name + "=") && last.contains("X") && last.components(separatedBy: "\"").count == 3)
            app.terminate()
        }
    }

    /// メニューから開くもの全部：Esc・キャンセルのボタン・⌘W で閉じるか、編集の窓口はそのままか。
    /// 一覧の測定（dialogSweep）は、開き直せなかったときも行だけは残る（Grep・Grep置換の「キャンセル」「Esc」の行など）ので、ここで直接確かめる
    func testU75_CloseEveryDialog() { closeEvery8([
            ("検索", ["検索", "検索..."], false), ("置換", ["検索", "置換..."], false), ("Grep", ["検索", "Grep..."], false), ("Grep置換", ["検索", "Grep置換..."], false),
            ("指定行へジャンプ", ["検索", "指定行へジャンプ..."], false), ("アウトライン解析", ["検索", "アウトライン解析..."], false), ("ブックマークの一覧", ["検索", "ブックマーク", "ブックマークの一覧..."], false),
            ("ファイルツリー", ["検索", "ファイルツリー"], false), ("タグファイルの作成", ["検索", "タグファイルの作成..."], false), ("キーワードを指定してタグジャンプ", ["検索", "キーワードを指定してタグジャンプ..."], false),
            ("ファイル内容比較", ["検索", "ファイル内容比較..."], false), ("DIFF差分表示", ["検索", "DIFF差分表示..."], false), ("コントロールコード入力", ["編集", "挿入", "コントロールコード入力..."], false),
            ("タイプ別設定一覧", ["設定", "タイプ別設定一覧..."], false), ("タイプ別設定", ["設定", "タイプ別設定..."], false), ("共通設定", ["設定", "共通設定..."], false)])
    }
    /// 後半（フォントパネルは macOS のもので、Esc では閉じず、⌘W は編集の窓口へ行く → ⌘W は押さない）
    func testU75b_CloseEveryDialog() { closeEvery8([
            ("フォント設定", ["設定", "フォント設定..."], false),
            ("履歴の管理", ["設定", "履歴の管理..."], false), ("文字コードセット指定", ["設定", "文字コードセット指定..."], false), ("ウィンドウ一覧", ["ウィンドウ", "ウィンドウ一覧..."], false), ("ウィンドウ一覧表示", ["ウィンドウ", "ウィンドウ一覧表示..."], false),
            ("アウトプット", ["ウィンドウ", "アウトプット"], false), ("ファイルのプロパティ", ["ファイル", "ファイルのプロパティ"], false), ("印刷ページ設定", ["ファイル", "印刷ページ設定..."], false), ("印刷", ["ファイル", "印刷..."], true),
            ("バージョン情報", ["ヘルプ", "バージョン情報"], false), ("ヘルプ目次", ["ヘルプ", "ヘルプ目次"], false), ("ライセンス情報", ["Sakura Note", "ライセンス情報…"], false),
            ("開く", ["ファイル", "開く..."], true), ("名前を付けて保存", ["ファイル", "名前を付けて保存..."], true), ("閉じて開く", ["ファイル", "閉じて開く..."], true), ("キーマクロの読み込み", ["ツール", "キーマクロの読み込み"], true)], grepReturn: true)
    }

    /// 1 回目に測れなかったもの：印刷のパネルの「キャンセル」、「ウィンドウ一覧表示」（前のメニューが残っていて開けなかった）
    func testU75c_CloseRest() { closeEvery8([("印刷", ["ファイル", "印刷..."], false), ("ウィンドウ一覧表示", ["ウィンドウ", "ウィンドウ一覧表示..."], false)]) }

    func closeEvery8(_ items: [(name: String, path: [String], panel: Bool)], grepReturn: Bool = false) {
        area = "u75-対話框の閉じ方"
        let only = ProcessInfo.processInfo.environment["U75_ONLY"]?.split(separator: ",").map(String.init) ?? []	// TEST_RUNNER_U75_ONLY=印刷,バージョン情報：一部だけ測り直す
        let f = write("u75/main.c", Data("int main(void)\n{\n\treturn 0;\n}\n".utf8))
        func list() -> [String] { (app.windows.allElementsBoundByIndex + app.dialogs.allElementsBoundByIndex + app.sheets.allElementsBoundByIndex).map { "\($0.identifier)|\($0.title)" }.sorted() }
        func fresh() -> [String] { app?.terminate(); launch(newHome: true); _ = openViaPanel(f); editor.click(); editor.doubleClick(); sleep(1); return list() }
        var base = fresh()
        for it in items where only.isEmpty || only.contains(it.name) {
            for way in ["Esc", "キャンセルのボタン", "⌘W"] where !((it.panel || it.name == "フォント設定") && way == "⌘W") {
                if !alive || list() != base || app.buttons["IDCANCEL"].firstMatch.exists { base = fresh() }	// IDCANCEL：「印刷」のあとの印刷プレビューの「戻る」
                guard menu(it.path) else { rec("\(it.name)", "メニューから開く", "メニューが押せない", nil, shot: true); break }
                _ = waitFor(timeout: 6) { list() != base }; usleep(700_000)
                let opened = list().filter { !base.contains($0) }; if opened.isEmpty { rec("\(it.name)：\(way)", "開く", "窓口は開かない（メニューが出るだけの項目もある）", nil, shot: true); esc(); break }
                switch way {
                case "Esc": app.typeKey(XCUIKeyboardKey.escape.rawValue, modifierFlags: [])
                case "⌘W": key("w", .command); sleep(2)
                default:
                    // シートが出ていたら、その中のボタン（印刷：うしろの印刷プレビューの「戻る」も IDCANCEL）
                    let sheet = app.sheets.firstMatch, inSheet = sheet.exists
                    guard let b = ["IDCANCEL", "CancelButton", "キャンセル", "キャンセル(X)", "閉じる", "閉じる(C)", "閉じる(X)"].lazy.map({ inSheet ? sheet.buttons[$0].firstMatch : self.app.buttons[$0].firstMatch }).first(where: { $0.exists && $0.isHittable }) else { rec("\(it.name)：\(way)", "あれば閉じる", "そのボタンがない（開いたもの \(opened)）", nil); esc(); continue }
                    b.click()
                }
                let closed = waitFor(timeout: 4) { !self.alive || list() == base }
                guard alive else { rec("\(it.name)：\(way)", "閉じて、編集の窓口はそのまま", "開いたもの \(opened) → 編集の窓口が閉じて App が終わった", way == "⌘W" ? nil : false); continue }
                let now = closed ? base : list(), doc = now.contains { $0.contains("main.c") }
                if !closed { _ = shot("u75-\(it.name)-\(way.prefix(3))") }
                rec("\(it.name)：\(way)", "閉じて、編集の窓口はそのまま", "開いたもの \(opened) → \(closed ? "閉じた" : "残り \(now.filter { !base.contains($0) }) 編集の窓口=\(doc)")", closed ? true : (doc && way != "キャンセルのボタン" ? nil : false))
            }
        }
        guard grepReturn, only.isEmpty else { app.terminate(); return }
        // Grep置換 の Return（置換後の欄から）：一覧の測定では、前の Grep の結果の窓口が残っていて測れていなかった（Grep は testGrepReturnRunsSearch が見ている）
        _ = fresh(); let g = write("u75r/b.c", Data("return 1;\nreturn 2;\n".utf8))
        if menu(["検索", "Grep置換..."]) {
            sleep(1)
            for (id, word) in [("IDC_COMBO_TEXT", "return"), ("IDC_COMBO_FILE", "*.c"), ("IDC_COMBO_FOLDER", g.deletingLastPathComponent().path), ("IDC_COMBO_TEXT2", "RETURN")] {
                let e = app.comboBoxes[id].firstMatch; if e.exists { e.click(); app.typeKey("a", modifierFlags: .command); app.typeText(word) }
            }
            app.typeKey(XCUIKeyboardKey.return.rawValue, modifierFlags: []); sleep(3); let asked = message(); if asked != nil { _ = clickButton(["OK", "はい", "はい(Y)"]); sleep(3) }
            let now = (try? String(contentsOf: g, encoding: .utf8)) ?? "（読めない）"
            rec("Grep置換：Return（置換後の欄から）", "置換が始まる", "b.c「\(now.replacingOccurrences(of: "\n", with: "⏎"))」 聞かれた文 \(asked ?? "なし") 窓口 \(titles)", now == "RETURN 1;\nRETURN 2;\n" || text.contains("書き込めませんでした"), shot: true)	// テスト版は、このフォルダーを読めるだけ（書けない）
        }
        app.terminate()
    }
}
