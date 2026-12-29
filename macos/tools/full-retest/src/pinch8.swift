// ===== 第 8 次全面测试：捏合放大（1.0.2 的新功能，S106）。手感已由用户定好，这里只看位置・大小・残影・和其他功能的配合 =====
extension R6UITests {
    static let long8 = (1...200).map { "row\($0) alpha bravo charlie delta echo foxtrot golf hotel india juliet kilo" }.joined(separator: "\n") + "\n"
    private func top8() -> Int { Int(mouse("hold 0")["top"] ?? "") ?? -1 }
    private func openZ(_ name: String, _ body: String, _ more: String = "") -> XCUIElement {
        let u = write(name, Data(body.utf8)); launch(more.isEmpty ? [] : ["-SakuraUITestingSettings", more], newHome: true); _ = openViaPanel(u); editor.click(); top(); return editor
    }
    /// 窗格下边的外面还要在屏幕里（离屏幕下边 60 点以上）：不够就先把窗口往上拖。不然 Dock 的看守会把拖动的终点移回窗格里面，「拖到外面停住」就测不到
    private func roomBelow8(_ need: CGFloat = 25) {
        let over = app.scrollViews["editorPane"].firstMatch.frame.maxY + need + 4 - (EdgeGuard.screens.maxY - 60); guard over > 0 else { return }
        let w = app.windows.firstMatch, bar = w.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: w.frame.width / 2, dy: 10))
        bar.click(forDuration: 0.3, thenDragTo: bar.withOffset(CGVector(dx: 0, dy: -over))); sleep(1)
    }
    /// 放大后回到左上角（grid 从左上角量）
    private func home8() { key(XCUIKeyboardKey.rightArrow.rawValue); key(XCUIKeyboardKey.downArrow.rawValue); top(); usleep(500_000) }
    /// 放大时量格子：只点窗格里看得见的地方（正文的左上角可能滚到外面）
    private func gridZ() -> Grid {
        home8()
        func hit(_ x: CGFloat, _ y: CGFloat) -> (Int, Int) { editor.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x, dy: y)).click(); usleep(450_000); return rc }
        func edge(_ lo: CGFloat, _ hi: CGFloat, _ past: (CGFloat) -> Bool) -> CGFloat { var a = lo, b = hi; while b - a > 1 { let m = (a + b) / 2; if past(m) { b = m } else { a = m } }; return (a + b) / 2 }
        let y2 = edge(3, 120) { hit(200, $0).0 >= 2 }, y4 = edge(y2, y2 + 160) { hit(200, $0).0 >= 4 }, h = (y4 - y2) / 2, y = y2 - h / 2
        let x5 = edge(20, 300) { hit($0, y).1 >= 5 }, x25 = edge(x5, x5 + 420) { hit($0, y).1 >= 25 }, w = (x25 - x5) / 20
        return Grid(x0: x5 - 4 * w, y0: y2 - h, w: w, h: h)
    }
    /// 残影：现在的画面和强制重画以后的画面比较
    private func residue(_ name: String, _ e: XCUIElement? = nil) {
        let pane = app.scrollViews["editorPane"].firstMatch, target = e ?? (pane.exists ? pane : editor)
        let d = changed8(target) { redraw8() }
        if d.count >= 40 { keepBefore8("\(area)-\(name)") }	// 差があったら、再描画する前の絵も残す
        rec(name, "再描画前后没有差别（光标闪烁除外）", "不同的像素 \(d.count) 范围=\(d.box)", d.count < 40, shot: d.count >= 40)
    }

    /// 点击・选择・右键・拖动的位置
    func testZ01_ZoomMouse() {
        area = "z01-放大时的鼠标"
        _ = openZ("z8a.txt", Self.wide); let g1 = gridZ(); editor.click(); top(); usleep(300_000); let z = zoomIn(200); sleep(1); let g2 = gridZ()
        rec("格子的大小", "字宽・行高都是 100 % 时的 \(z)%", "100 %=\(g1) \(z) %=\(g2)", abs(g2.w / g1.w - 1.98) < 0.08 && abs(g2.h / g1.h - 1.98) < 0.12, shot: true)
        at(g2, 2, 8).click(); sleep(1); rec("单击 2 行 8 桁", "光标 2,8", "\(rc)", rc.0 == 2 && abs(rc.1 - 8) <= 1)
        at(g2, 2, 9).doubleClick(); usleep(500_000); var c = copied(); rec("双击 alpha", "alpha", c, c == "alpha", shot: true); sleep(1)
        at(g2, 1, 7).click(forDuration: 0.1, thenDragTo: at(g2, 2, 12)); usleep(500_000); c = copied(); rec("拖选 1 行 7 桁 → 2 行 12 桁", "alpha … 到第 2 行 alpha", c, c.hasPrefix("alpha") && c.contains("\nline2 alph"), shot: true); sleep(1)
        let spot = at(g2, 2, 7).screenPoint; at(g2, 2, 7).rightClick(); usleep(700_000); let pop = popup(), pf = pop.exists ? pop.frame : .zero
        let near = pop.exists && abs(pf.minX - spot.x) < 30 && pf.minY < spot.y + 30 && pf.maxY > spot.y - 30; if pop.exists { esc() }; usleep(400_000)	// 画面の下に入りきらないと、上にずれる
        rec("右键菜单", "在点的地方附近出来", "出来=\(pop.exists) 点的地方=\(spot) 位置=\(pf) 编辑区=\(app.scrollViews["editorPane"].firstMatch.frame)", near)
        editor.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: max(3, g2.x0 / 3), dy: g2.y0 + 1.5 * g2.h)).click(); usleep(500_000); c = copied()
        editor.typeText("@"); usleep(300_000); let after2 = text; key("z", .command); usleep(400_000)	// 打一个字换掉选中的地方（没有选择时 ⌘C 也复制整行，分不出来）
        rec("点行号（第 2 行）", "选中第 2 行", "⌘C 得到 \(c)；打一个字以后第 2 行还在=\(after2.contains("line2 "))", c.hasPrefix("line2 alpha") && !after2.contains("line2 ") && after2.contains("line1 ") && after2.contains("line3 "), shot: true); sleep(1)
        // 文字的拖放（移动）
        at(g2, 1, 9).doubleClick(); usleep(500_000); let before = text
        at(g2, 1, 9).click(forDuration: 0.7, thenDragTo: at(g2, 2, 1)); sleep(1); let after = text
        rec("把第 1 行的 alpha 拖到第 2 行开头", "移动过去，总字数不变", "字数 \(before.count)→\(after.count) 第 1 行=\(after.components(separatedBy: "\n").first?.prefix(30) ?? "") 第 2 行=\(after.components(separatedBy: "\n").dropFirst().first?.prefix(30) ?? "")", after.count == before.count && after != before, shot: true)
        key("z", .command); usleep(400_000); rec("撤销", "和拖动前一样", text == before ? "相同" : "不同", text == before)
        residue("拖放・选择以后的残影"); app.terminate()
    }

    /// 矩形选择（⌥ 拖动）和三击
    func testZ02_ZoomBox() {
        area = "z02-放大时的矩形选择"
        _ = openZ("z8b.txt", Self.wide); _ = zoomIn(200); sleep(1); let g = gridZ()
        XCUIElement.perform(withKeyModifiers: .option) { at(g, 1, 7).click(forDuration: 0.1, thenDragTo: at(g, 3, 12)) }; usleep(500_000); let c = copied()
        rec("⌥ 拖动：1 行 7 桁 → 3 行 12 桁", "3 行、每行 4〜6 个字", c, c.components(separatedBy: "\n").filter { !$0.isEmpty }.count == 3 && c.count < 30, shot: true)
        esc(); _ = zoomOut(); sleep(1); let g1 = gridZ(); XCUIElement.perform(withKeyModifiers: .option) { at(g1, 1, 7).click(forDuration: 0.1, thenDragTo: at(g1, 3, 12)) }; usleep(500_000); let c1 = copied()
        rec("对照：回到 100 % 做同样的操作", "和放大时一样", c1, c1 == c); app.terminate()
    }

    /// 光标保持在看得见的范围、翻页、跳转、检索
    func testZ03_ZoomScroll() {
        area = "z03-放大时的滚动"
        _ = openZ("z8c.txt", Self.long8)
        for pc in [150, 300, 500] {
            _ = zoomOut(); editor.click(); top(); let z = zoomIn(pc); usleep(500_000)
            let pane = app.scrollViews["editorPane"].firstMatch.frame, rowH = pane.height
            goLine(150); usleep(500_000); let t1 = top8(); editor.typeText("@"); key(XCUIKeyboardKey.delete.rawValue); usleep(300_000); let s1 = shot("z03-\(pc)-150行")
            end(); usleep(400_000); let t2 = top8(); key(XCUIKeyboardKey.pageUp.rawValue); usleep(400_000); let t3 = top8(), r3 = rc.0; key(XCUIKeyboardKey.pageDown.rawValue); usleep(400_000); let t4 = top8(), r4 = rc.0
            top(); key("f", .command); let f = app.comboBoxes["findText"].firstMatch; if f.waitForExistence(timeout: 4) { setCombo(f, "row120 "); app.buttons["findNext"].firstMatch.click(); usleep(500_000) }; if app.comboBoxes["findText"].exists { esc() }; usleep(400_000); let t5 = top8(), r5 = rc.0
            rec("\(z) %：跳到 150 行・文末・上翻页・下翻页・检索 row120", "表示的开头行 ≤ 光标行，光标看得见", "窗格高=\(Int(rowH)) 150 行时 top=\(t1)，文末 top=\(t2)，上翻页 top=\(t3) 光标=\(r3)，下翻页 top=\(t4) 光标=\(r4)，检索 top=\(t5) 光标=\(r5) 图=\(s1)",
                t1 < 150 && t1 > 100 && t2 > 100 && t3 < t2 && r3 >= t3 && r5 == 120 && t5 < 120 && t5 > 80, shot: true)
        }
        residue("滚动以后的残影"); app.terminate()
    }

    /// 横向：长的行
    func testZ04_ZoomHorizontal() {
        area = "z04-放大时的横向滚动"
        _ = openZ("z8d.txt", "head " + String(repeating: "0123456789", count: 60) + " TAIL\nshort\n", "Types(.txt)/nTextWrapMethod=0")
        for pc in [100, 200, 500] {
            if pc > 100 { _ = zoomOut(); editor.click(); top(); _ = zoomIn(pc) }; key(XCUIKeyboardKey.rightArrow.rawValue, .command); usleep(600_000); editor.typeText("#"); usleep(300_000); let s = shot("z04-\(pc)-行末"); key(XCUIKeyboardKey.delete.rawValue)
            let r1 = rowCol; key(XCUIKeyboardKey.leftArrow.rawValue, .command); usleep(500_000); _ = shot("z04-\(pc)-行头")
            rec("\(pc) %：长行的行末、行头", "行末的「TAIL#」看得见；回到行头时左边对齐", "行末=\(r1) 图=\(s) 回来=\(rowCol)", r1.replacingOccurrences(of: " ", with: "") == "1行611桁" && rc == (1, 1), shot: false)
        }
        app.terminate()
    }

    /// 「右端で折り返す」：放大时按看得见的宽度折行；改窗口大小、行号变宽
    func testZ05_ZoomWrap() {
        area = "z05-放大和折行"
        _ = openZ("z8e.txt", Self.long8.replacingOccurrences(of: "\n", with: " lima mike november oscar papa quebec romeo sierra tango\n")); _ = menu(["設定", "折り返し方法", "右端で折り返す"]); usleep(500_000)
        func cols() -> Int { Int(mouse("hold 0")["columns"] ?? "") ?? -1 }
        let c0 = cols(); _ = zoomIn(200); sleep(1); let c1 = cols(); _ = shot("z05-200")
        rec("200 %：折行的桁数", "大约一半", "100 %=\(c0) 200 %=\(c1)", abs(Double(c1) * 1.98 - Double(c0)) < 6, shot: true)
        // 窗口的下边贴着屏幕的下边：从右下角开始拖会把自动隐藏的 Dock 叫出来，拖到 Dock 的图标（2026-12-24 真的发生过），所以拖右边的中间
        let w = app.windows.firstMatch, f = w.frame; let corner = w.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 0.5)).withOffset(CGVector(dx: -1, dy: 0))
        corner.click(forDuration: 0.3, thenDragTo: corner.withOffset(CGVector(dx: -200, dy: 0))); sleep(1); let c2 = cols()
        rec("放大时把窗口缩小 200 点", "桁数跟着变少", "窗口 \(Int(f.width))→\(Int(w.frame.width)) 桁数=\(c2)", w.frame.width < f.width - 100 && c2 < c1, shot: true)
        residue("改窗口大小以后的残影"); _ = zoomOut(); sleep(1); let c3 = cols(); rec("回到 100 %", "桁数按现在的宽度，比放大时多", "\(c3)", c3 > c2, shot: true)
        _ = zoomIn(200); _ = menu(["ウィンドウ", "フルスクリーンにする"]); sleep(3); let c4 = cols(); _ = shot("z05-全屏-FULLSCREEN"); key("f", [.control, .command]); sleep(4); rec("放大时进全屏再出来", "桁数变多再变回，不出错", "全屏=\(c4) 出来=\(cols()) 倍率=\(zoomText8)", c4 > c2 && alive && w.frame.width < 1200, shot: true)
        app.terminate()
    }

    /// 分割窗口：两个窗格一起放大；同步滚动；取消分割
    func testZ06_ZoomSplit() {
        area = "z06-放大和分割"
        _ = openZ("z8f.txt", Self.long8, "Common/bSplitterWndVScroll=1;Common/bSplitterWndHScroll=1"); _ = menu(["ウィンドウ", "上下に分割"]); sleep(1); panes8.first?.click(); _ = zoomIn(200); sleep(1)
        /// 每个窗格的左上角（行号和第 2〜4 行的头）是不是一样的图：倍率不同的话就不一样
        func same8() -> Bool? {
            let p = panes8.compactMap { img8($0) }.map { $0.crop(CGRect(x: 0, y: 80, width: 300, height: 200)) }
            guard p.count == panes8.count, let a = p.first, a.w == 300, a.h == 200 else { return nil }
            return p.dropFirst().allSatisfy { diff8(a, $0).count < 600 }	// 光标（只在一个窗格里）放大以后有 300 个像素左右
        }
        for p in panes8 { p.click(); top(); usleep(500_000) }	// 放大的窗格会跟着鼠标的位置滚动，另一个不动：先都回到最上面再比较
        let z6 = zoomText8, s6 = same8()
        rec("分割后放大", "两个窗格一样大", "窗格=\(panes8.count) 倍率=\(z6) 图一样=\(s6.map { "\($0)" } ?? "量不到")", panes8.count == 2 && z6 != "100%" ? s6 : false, shot: true)
        _ = menu(["ウィンドウ", "上下分割の解除"]); sleep(1); _ = menu(["ウィンドウ", "左右に分割"]); sleep(1); panes8.first?.click()	// 縦の同期は左右の窗格どうしだけ（原版 SyncScrollV：m_nMyIndex ^ 1）
        goLine(60); usleep(600_000); let a = top8(); panes8.last?.click(); usleep(400_000); let b = top8(); rec("左右分割，同步滚动：左边跳到 60 行", "两个窗格显示同一行", "左=\(a) 右=\(b)", abs(a - b) <= 1, shot: true)
        residue("分割・放大的残影"); _ = menu(["ウィンドウ", "左右分割の解除"]); sleep(1); rec("放大时取消分割", "1 个窗格，倍率不变", "窗格=\(panes8.count) 倍率=\(zoomText8)", panes8.count == 1 && zoomText8 == z6, shot: true)
        top(); _ = menu(["ウィンドウ", "縦横に分割"]); sleep(1); let s4 = same8(); rec("放大时縦横に分割", "4 个窗格都是放大的", "窗格=\(panes8.count) 倍率=\(zoomText8) 图一样=\(s4.map { "\($0)" } ?? "量不到")", panes8.count == 4 && zoomText8 == z6 ? s4 : false, shot: true); residue("縦横分割的残影"); app.terminate()
    }

    /// 编辑・选择・书签・换行以后的残影（几个倍率）
    func testZ07_ZoomResidue() {
        area = "z07-放大时的残影"
        _ = openZ("z8g.txt", Self.long8 + "日本語の行　全角 ｱｲｳ\n\ttab\n")
        for pc in [100, 150, 200, 300] {
            if pc > 100 { _ = zoomOut(); editor.click(); top(); _ = zoomIn(pc) }; let z = zoomText8; goLine(3)
            editor.typeText("XY"); key(XCUIKeyboardKey.return.rawValue); editor.typeText("new line"); key(XCUIKeyboardKey.delete.rawValue); usleep(400_000); residue("\(z)：打字・换行・删除")
            goLine(5); for _ in 0..<3 { key(XCUIKeyboardKey.downArrow.rawValue, .shift) }; usleep(300_000); residue("\(z)：选 3 行"); key(XCUIKeyboardKey.rightArrow.rawValue); usleep(300_000); residue("\(z)：取消选择")
            for _ in 0..<25 { key(XCUIKeyboardKey.downArrow.rawValue) }; usleep(400_000); residue("\(z)：用 ↓ 滚动"); goLine(6); _ = menu(["検索", "ブックマーク", "ブックマーク設定・解除"]); usleep(300_000); residue("\(z)：书签"); _ = menu(["検索", "ブックマーク", "ブックマーク設定・解除"])
            editor.scroll(byDeltaX: 0, deltaY: -40); usleep(700_000); app.scrollViews["editorPane"].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).click(); usleep(300_000)	// 光标放进看得见的范围：再描画会滚回光标（S155）
            residue("\(z)：滚轮滚动"); editor.scroll(byDeltaX: 0, deltaY: 400); usleep(500_000)
        }
        app.terminate()
    }

    /// 标签・文件：每个窗口自己的倍率，打开别的文件回到 100 %
    func testZ08_ZoomPerWindow() {
        area = "z08-倍率的范围"
        let a = write("z8t1.txt", Data(Self.long8.utf8)), b = write("z8t2.txt", Data("second\n".utf8)), c = write("z8t3.txt", Data("third\n".utf8))
        launch(["-SakuraUITestingSettings", Self.tabs8], newHome: true); _ = openViaPanel(a); editor.click(); let z = zoomIn(200); _ = openViaPanel(b); sleep(1); let zb = zoomText8
        rec("标签 1 放大到 \(z) % 后打开标签 2", "标签 2 是 100 %", zb, zb == "100%", shot: true)
        clickTabAt8(14); editor.click(); rec("回到标签 1", "还是 \(z)%", zoomText8, zoomText8 == "\(z)%", shot: true)
        _ = menu(["ファイル", "開き直す", "開き直す"]); sleep(1); rec("開き直す", "倍率不变（同一个文件）", zoomText8, nil)
        _ = menu(["ファイル", "閉じて開く..."]); sleep(2); app.typeKey("g", modifierFlags: [.command, .shift]); sleep(1); app.typeText(c.path + "\r"); sleep(1); app.typeKey(.return, modifierFlags: []); sleep(2)
        rec("閉じて開く（同一个窗口换成别的文件）", "回到 100 %", "\(zoomText8) 正文=\(text)", zoomText8 == "100%" && text.contains("third"), shot: true); app.terminate()
        launch(newHome: true); _ = openViaPanel(a); editor.click(); _ = zoomIn(200); _ = menu(["ファイル", "閉じて(無題)"]); sleep(1); rec("閉じて(無題)", "回到 100 %", "\(zoomText8) \(titles)", zoomText8 == "100%", shot: true); app.terminate()
        launch(newHome: true); _ = zoomIn(200); let z0 = zoomText8; _ = openViaPanel(b); sleep(1); rec("空的无题窗口放大（\(z0)）后「開く」", "记录：同一个窗口里读入", "\(zoomText8) \(titles)", nil, shot: true); app.terminate()
    }

    /// 字号命令（ヘルプ > コマンド一覧 > 設定系）和放大一起用；Ctrl＋滚轮（S156：原版默认是字号变大・变小，Mac 版没有接上）
    func testZ09_ZoomAndFontSize() {
        area = "z09-字号和放大"
        let u = write("z8h.txt", Data(Self.long8.utf8)); launch(newHome: true); _ = openViaPanel(u); editor.click()
        func percent(_ s: String) -> Double { Double(s.replacingOccurrences(of: "%", with: "")) ?? 0 }
        for (n, f) in [("⌃", XCUIElement.KeyModifierFlags.control), ("⌘", .command)] {
            // XCUITest 的滚动是「点」的量（和触控板一样）：3 行的高度算 1 格
            let w0 = zoomText8; XCUIElement.perform(withKeyModifiers: f) { editor.scroll(byDeltaX: 0, deltaY: 70) }; usleep(700_000); let w = zoomText8
            rec("S156 \(n)＋滚轮", "字号变大（原版 CKeyBind.cpp:669 Ctrl＋ホイールアップ＝フォントサイズ拡大）", "\(w0)→\(w)", w != w0)
        }
        // 「コマンド一覧」是弹出菜单，不是子菜单：先弹出来，再从分类里选
        func size(_ up: Bool) {
            _ = menu(["ヘルプ", "コマンド一覧"]); sleep(1); let q = app.menuItems["設定系"].firstMatch; guard q.waitForExistence(timeout: 3) else { print("FONTSIZE 没有弹出"); esc(); return }
            q.hover(); usleep(600_000); let x = app.menuItems.matching(NSPredicate(format: "title BEGINSWITH %@", up ? "フォントサイズ拡大" : "フォントサイズ縮小")).firstMatch
            if x.exists && x.isHittable { x.click() } else { print("FONTSIZE 点不到 \(x.exists)"); esc(); esc() }; usleep(600_000)
        }
        for _ in 0..<2 { size(true) }; let w1 = zoomText8; let z = zoomIn(200); usleep(500_000); let w2 = zoomText8
        rec("フォントサイズ拡大 2 次（\(w1)）后放大 \(z) %", "状态栏＝两个的积", w2, percent(w1) > 100 && abs(percent(w1) * (Double(z) ?? 0) / 100 - percent(w2)) <= 6, shot: true); residue("字号＋放大的残影")
        for _ in 0..<3 { size(false) }; let w3 = zoomText8; _ = zoomOut(); usleep(500_000); let w4 = zoomText8
        rec("放大时缩小字号 3 次，再捏回 100 %", "只有字号变，捏合的倍率不变；捏回以后只剩字号的倍率", "\(w2)→\(w3)→\(w4)", percent(w3) < percent(w2) && percent(w4) < percent(w1) && abs(percent(w4) * (Double(z) ?? 0) / 100 - percent(w3)) <= 6, shot: true); residue("放大时改字号的残影"); app.terminate()
    }

    /// 印刷プレビュー・ミニマップ・補完窗口
    func testZ10_ZoomOthers() {
        area = "z10-放大和其他画面"
        /// 预览的倍率和页数。放大前后应该完全一样
        func preview() -> String { _ = menu(["ファイル", "印刷プレビュー"]); sleep(2); func v(_ id: String) -> String { let e = app.staticTexts[id].firstMatch; return e.exists ? (e.value as? String ?? "?") : "没有" }; return "倍率 \(v("IDC_STATIC_ZOOM")) 页 \(v("IDC_STATIC_PAGENUM"))" }
        _ = openZ("z8i.txt", Self.long8); let v0 = preview(); if app.buttons["IDCANCEL"].exists { app.buttons["IDCANCEL"].firstMatch.click() }; sleep(1); editor.click(); top()
        let z = zoomIn(200), v1 = preview()
        rec("放大时开印刷プレビュー", "纸不受影响（和 100 % 时一样大）", "100 % 时=\(v0) 放大时=\(v1)", v0.contains("没有") || v0.contains("?") ? nil : v0 == v1, shot: true); _ = clickButton(["IDCANCEL"]); if app.buttons["IDCANCEL"].exists { app.buttons["IDCANCEL"].firstMatch.click() }; sleep(1)
        rec("关掉预览", "还是 \(z)%", zoomText8, zoomText8 == "\(z)%", shot: true)
        editor.hover(); sleep(1); residue("关掉预览以后的残影")	// 鼠标停在「戻る」原来的位置时，下面的工具栏按钮会出说明，不是残影
        _ = menu(["設定", "ミニマップを表示"]); sleep(1); goLine(100); usleep(600_000); rec("ミニマップ", "看得见的范围的框比 100 % 时窄一半，位置对（看图）", "图", nil, shot: true); _ = zoomOut(); usleep(600_000); rec("ミニマップ 100 %", "对照（看图）", "图", nil, shot: true); _ = zoomIn(200)
        let m = app.scrollViews["miniMap"].firstMatch; if m.exists { m.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9)).click(); usleep(700_000); rec("放大时点 ミニマップ 的下面", "滚到下面", "top=\(top8())", top8() > 60, shot: true) }
        app.terminate()
        // 補完：窗口在光标下面
        _ = openZ("z8j.txt", "alphabet alphanumeric alpine\n\n\n" + Self.wide); _ = zoomIn(200); goLine(2); editor.typeText("alp"); _ = menu(["ツール", "入力補完"]); sleep(1); let h = app.tables["hokanList"].firstMatch, pane = app.scrollViews["editorPane"].firstMatch.frame
        rec("放大 200 % 时的入力補完", "列表紧贴在第 2 行的 alp 下面（看图）", "出来=\(h.exists) 位置=\(h.exists ? h.frame : .zero) 窗格=\(pane)", h.exists ? h.frame.minX < pane.minX + 260 && h.frame.minY < pane.minY + 160 && h.frame.minY > pane.minY + 40 : nil, shot: true); if h.exists { _ = screenShotCropped("z10-補完", pane) }; esc(); app.terminate()
    }

    /// 中键自动滚动・滚轮・拖选到边缘
    func testZ11_ZoomAutoScroll() {
        area = "z11-放大和自动滚动"
        _ = openZ("z8k.txt", Self.long8)
        for pc in [100, 200] {
            if pc > 100 { _ = zoomIn(pc) }; editor.click(); top(); usleep(300_000)
            let d = mouse("down 0 80"); _ = d; sleep(2); let s = shot("z11-\(pc)-中键", app.windows.firstMatch); let u = mouse("up"); rec("\(pc) %：中键向下拖 80 点，2 秒", "每 0.2 秒滚几行，标记在按下的地方（看图）", "\(d) → \(u) 图=\(s)", (Int(u["top"] ?? "") ?? 0) > 10)
            top(); usleep(300_000); let t0 = top8(); editor.scroll(byDeltaX: 0, deltaY: -30); usleep(800_000); rec("\(pc) %：滚轮 -30", "记录：滚过的行数", "top \(t0)→\(top8())", top8() > t0)
            roomBelow8(); top(); usleep(300_000); let p = app.scrollViews["editorPane"].firstMatch, from = p.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 200, dy: 40)), to = p.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 1)).withOffset(CGVector(dx: 200, dy: 25))
            var tops: [Int] = []	// 停 0.3 秒和停 3 秒比：原版在外面停住时用计时器一直滚（CEditView::OnTimer → OnMOUSEMOVE）
            for hold in [0.3, 3.0] { editor.click(); top(); usleep(300_000); from.click(forDuration: 0.2, thenDragTo: to, withVelocity: .default, thenHoldForDuration: hold); usleep(500_000); tops.append(top8()) }
            let sel = copied().components(separatedBy: "\n").count
            rec("S157 \(pc) %：拖选到窗格下边外面停住（0.3 秒、3 秒）", "停得越久滚得越多，选中的范围跟着变长", "开头行：停 0.3 秒=\(tops[0])，停 3 秒=\(tops[1])；选了 \(sel) 行 光标=\(rowCol)", sel < 3 ? nil : tops[1] > tops[0] + 5, shot: true)
        }
        residue("自动滚动以后的残影"); app.terminate()
    }

    /// 捏合途中开始时间长的操作
    func testZ12_PinchDuringWork() {
        area = "z12-捏合途中的操作"
        _ = openZ("z8l.txt", Self.long8); _ = mouse("hold 0.05 0.05 0.05 0.05 0.05"); key("r", .command); let f = app.comboBoxes["replaceText"].firstMatch; let ok = f.waitForExistence(timeout: 5)
        if ok { setCombo(f, "alpha"); let t = app.comboBoxes["replaceText2"].firstMatch; if t.exists { setCombo(t, "ALPHA") }; app.buttons["replaceAll"].firstMatch.click(); sleep(1); dismiss8() }; if app.comboBoxes["replaceText"].exists { esc() }; editor.click(); usleep(400_000)
        let mid = Int(zoomText8.dropLast()) ?? 0
        rec("手指没离开时「すべて置換」", "置换完，画面不会停在模糊的状态，倍率正常", "置換=\(ok) 倍率=\(mid)% 正文=\(text.prefix(12))", text.contains("ALPHA") && !text.contains("alpha") && mid > 105 && mid < 140, shot: true); residue("置换以后的残影")
        let v = mouse("pinch 0.05 0.05 0.05"); rec("之后还能继续捏合", "倍率变大", "\(mid)% → \(v)", (Int(v["zoom"] ?? "") ?? 0) > mid + 5); app.terminate()
    }
}
