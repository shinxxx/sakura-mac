
// ===== 第 7 次全面重测：可疑清单（run12/suspects.md 的 S 编号）的实测 =====
extension R6UITests {
    /// 光标的 (行, 桁)
    var rc: (Int, Int) {
        let n = rowCol.components(separatedBy: CharacterSet.decimalDigits.inverted).compactMap { Int($0) }
        return n.count >= 2 ? (n[0], n[1]) : (0, 0)
    }
    /// 现在选中的文字（测试用剪贴板。没有选择时原版默认复制整行）
    func copied() -> String { setClipboard("<none>"); key("c", .command); usleep(300_000); return clipboard().replacingOccurrences(of: "\r\n", with: "\n") }

    struct Grid { var x0: CGFloat; var y0: CGFloat; var w: CGFloat; var h: CGFloat }
    /// 第 1〜4 行都是 50 字以上的 ASCII 时：点几个地方，算出文字的格子
    func grid(_ e: XCUIElement? = nil) -> Grid {
        let e = e ?? editor
        func click(_ x: CGFloat, _ y: CGFloat) -> (Int, Int) {
            e.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x, dy: y)).click(); usleep(700_000); return rc
        }
        let a = click(150, 45), b = click(350, 45)
        let w = 200 / CGFloat(max(1, b.1 - a.1))
        var ys: [(CGFloat, Int)] = []
        for y in stride(from: CGFloat(3), through: 90, by: 4) { ys.append((y, click(150, y).0)) }
        let l1 = ys.last { $0.1 == 1 }?.0 ?? 20, l3 = ys.last { $0.1 == 3 }?.0 ?? 60
        let h = (l3 - l1) / 2
        return Grid(x0: 150 - (CGFloat(a.1) - 0.5) * w, y0: l1 - h + 2, w: w, h: h)
    }
    /// 第 line 行第 col 桁的字的中间（1 起）
    func at(_ g: Grid, _ line: Int, _ col: Int, _ e: XCUIElement? = nil) -> XCUICoordinate {
        (e ?? editor).coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: g.x0 + (CGFloat(col) - 0.5) * g.w, dy: g.y0 + (CGFloat(line) - 0.5) * g.h))
    }
    static let wide = (1...12).map { "line\($0) alpha bravo charlie delta echo foxtrot golf hotel india juliet" }.joined(separator: "\n") + "\n"

    /// S28・S29・S30・S24：鼠标
    func testT01_Mouse() {
        area = "s01-鼠标"
        let u = write("s7mouse.txt", Self.wide.data(using: .utf8)!)
        _ = openPathLaunch(u)
        let g = grid()
        rec("格子", "能算出", "\(g)", g.w > 3 && g.h > 8, shot: true)
        at(g, 2, 8).click(); sleep(1)
        rec("单击 2 行 8 桁", "光标 2,8 附近", "\(rc)", rc.0 == 2 && abs(rc.1 - 8) <= 1)
        at(g, 2, 9).doubleClick(); usleep(500_000)
        var c = copied()
        rec("S28 双击 alpha", "选中 alpha", c, c == "alpha", shot: true)
        sleep(1)
        at(g, 3, 9).click(); usleep(50_000)
        sleep(1)
        at(g, 3, 9).withOffset(.zero).doubleClick(); at(g, 3, 9).click(); usleep(500_000); c = copied()
        rec("S28 三击（双击后马上再点）", "选中整行（原版默认：1行選択）", c, nil, shot: true)
        sleep(1)
        // 行号
        editor.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: max(3, g.x0 / 3), dy: g.y0 + 3.5 * g.h)).click(); usleep(500_000)
        c = copied(); let r0 = rc
        rec("S29 点行号（第 4 行）", "选中第 4 行整行", "剪贴板=\(c) 光标=\(r0)", nil, shot: true)
        typeProbe("S29 点行号后打 X")
        sleep(1)
        let from = editor.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: max(3, g.x0 / 3), dy: g.y0 + 4.5 * g.h))
        from.click(forDuration: 0.2, thenDragTo: from.withOffset(CGVector(dx: 0, dy: g.h * 2))); usleep(500_000)
        rec("S29 行号上往下拖 2 行", "选中 5〜7 行整行", copied(), nil, shot: true)
        // URL
        let v = write("s7url.txt", "see https://example.com/abc here and more words to fill this line up\n".appending(Self.wide).data(using: .utf8)!)
        _ = openPathLaunch(v)
        let board = NSPasteboard(name: NSPasteboard.Name("jp.sakura-editor.uitesting.openedURL")); board.clearContents()
        let g2 = grid()
        at(g2, 1, 12).doubleClick(); sleep(1)
        rec("S28 双击 URL", "打开 https://example.com/abc（测试版只记录）", board.string(forType: .string) ?? "（没有打开）", board.string(forType: .string)?.contains("example.com") == true, shot: true)
    }
    /// 打一个 X 看哪里变了，再撤销
    func typeProbe(_ name: String) {
        let b = text; editor.typeText("X"); usleep(300_000); let a = text
        rec(name, "整行被 X 换掉", "行数 \(b.components(separatedBy: "\n").count)→\(a.components(separatedBy: "\n").count)，长度 \(b.count)→\(a.count)", nil)
        key("z", .command); usleep(300_000)
    }

    /// S15・S22・S23・S25：分割窗口
    func testT02_Split() {
        area = "s02-分割"
        func panes() -> [XCUIElement] { app.textViews.matching(identifier: "editor").allElementsBoundByIndex }
        func start(_ t: String) -> [XCUIElement] {
            let u = write("s7split.txt", t.data(using: .utf8)!)
            _ = openPathLaunch(u); _ = menu(["ウィンドウ", "上下に分割"]); sleep(1)
            let p = panes(); rec("分割", "2 个窗格", "\(p.count)", p.count == 2); return p
        }
        // S22
        var p = start(Self.wide); guard p.count >= 2 else { return }
        p[0].click(); key("a", .command); usleep(300_000)
        p[1].click(); goLine(2); for _ in 0..<10 { key(XCUIKeyboardKey.downArrow.rawValue, .shift) }; key(XCUIKeyboardKey.delete.rawValue); usleep(400_000)
        let after = text
        _ = menu(["ウィンドウ", "次の分割ウィンドウ"]) ; usleep(300_000)
        p[0].typeKey("c", modifierFlags: .command); usleep(300_000)
        rec("S22 全选的窗格・另一窗格删 10 行后", "App 还在，文字正常", "状态=\(app.state.rawValue) 正文=\(after.count) 光标=\(rowCol)", app.state == .runningForeground, shot: true)
        if app.state == .runningForeground {
            key("x", .command); usleep(400_000)
            rec("S22 切り取り", "不闪退", "状态=\(app.state.rawValue) 剪贴板=\(clipboard().count) 剩=\(text.count)", app.state == .runningForeground)
            key("z", .command); usleep(400_000)
            rec("S22 元に戻す", "回到删除前", text == after ? "相同" : "不同：\(text.prefix(200))", text == after)
        }
        // S23
        p = start(Self.wide); guard p.count >= 2 else { return }
        p[0].click(); goLine(8); _ = menu(["編集", "矩形選択", "矩形範囲選択開始"]); for _ in 0..<3 { key(XCUIKeyboardKey.downArrow.rawValue) }; for _ in 0..<4 { key(XCUIKeyboardKey.rightArrow.rawValue) }
        _ = shot("s23-before")
        _ = menu(["ウィンドウ", "次の分割ウィンドウ"]); usleep(300_000)
        goLine(3); for _ in 0..<9 { key(XCUIKeyboardKey.downArrow.rawValue, .shift) }; key(XCUIKeyboardKey.delete.rawValue); usleep(400_000)
        let after2 = text
        _ = menu(["ウィンドウ", "次の分割ウィンドウ"]); usleep(300_000)
        _ = shot("s23-back")
        key(XCUIKeyboardKey.delete.rawValue); usleep(500_000)
        rec("S23 矩形选择的行被另一窗格删掉后按 Delete", "不闪退，不删错", "状态=\(app.state.rawValue) 前=\(after2.replacingOccurrences(of: "\n", with: "⏎").suffix(90)) 后=\(app.state == .runningForeground ? String(text.replacingOccurrences(of: "\n", with: "⏎").suffix(90)) : "-")", app.state == .runningForeground, shot: true)
        // S25
        launch(newHome: true); newDoc("aaa bbb\nccc\nddd"); key("a", .command); _ = menu(["ウィンドウ", "上下に分割"]); sleep(1)
        _ = menu(["ウィンドウ", "次の分割ウィンドウ"]); usleep(400_000)
        rec("S25 全选后分割，在新窗格复制", "aaa bbb⏎ccc⏎ddd", copied(), nil, shot: true)
        // S15
        p = start(Self.wide); guard p.count >= 2 else { return }
        p[0].click(); goLine(1)	// 分割した直後の下の窓は 1 行ぶんほどスクロールしている（原版と同じ）。先頭に戻さないと、放す所がルーラーの上になる
        p[1].click(); let g = grid(p[1]); goLine(1)
        at(g, 1, 7, p[1]).click(); sleep(1); goLine(1)
        for _ in 0..<5 { key(XCUIKeyboardKey.rightArrow.rawValue, .shift) }  // 选中 "line1"
        let sel = copied(), before = text
        let src = at(g, 1, 3, p[1])
        let dst = p[0].coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: g.x0 + 6 * g.w, dy: g.y0 + 0.5 * g.h))
        src.click(forDuration: 0.6, thenDragTo: dst); sleep(1)
        let t = text
        let occ = t.components(separatedBy: "line1 ").count - 1
        rec("S15 把 line1 从下窗格拖到上窗格第 1 行后面（移动）", "移动 1 次：总字数不变", "选中=\(sel) 字数 \(before.count)→\(t.count) 第1行=\(t.prefix(60)) line1出现=\(occ)", t.count == before.count && t != before && occ == 0, shot: true)
        key("z", .command); usleep(400_000)
        rec("S15 元に戻す", "一次撤销全部恢复", text == before ? "相同" : String(text.prefix(60)), text == before)
    }

    /// S26・S12・S7・S8・S20：文件
    func testT03_FileState() {
        area = "s03-文件"
        // S26 默认名
        launch(newHome: true); newDoc("abc"); key("s", .command); sleep(2)
        let sv = app.windows["save-panel"].exists ? app.windows["save-panel"] : (app.dialogs["save-panel"].exists ? app.dialogs["save-panel"] : app.sheets.firstMatch)
        let nameField = sv.textFields.firstMatch
        rec("S26 无题文档的默认文件名", "原版：無題N_日時", (nameField.value as? String) ?? "（没有面板）", nil, shot: true); _ = shot("s26-panel", sv); esc(); sleep(1); 
        // S7 只读文件在无题窗口里打开
        let ro = write("s7ro.txt", "read only\n".data(using: .utf8)!); chmod(ro.path, 0o444)
        launch(newHome: true); _ = openViaPanel(ro); sleep(1)
        let t1 = app.windows.allElementsBoundByIndex.map(\.title)
        rec("S7 用「開く」打开只读文件", "标题有「(上書き禁止)」", "\(t1)", t1.contains { $0.contains("上書き禁止") }, shot: true)
        _ = openPathLaunch(ro)
        rec("S7 对照：启动时打开只读文件", "标题有「(上書き禁止)」", "\(app.windows.allElementsBoundByIndex.map(\.title))", nil)
        chmod(ro.path, 0o644)
        // S12
        let a = write("s7a.txt", "file A\n".data(using: .utf8)!), b = write("s7b.txt", "file B\n".data(using: .utf8)!)
        _ = openPathLaunch(a); _ = menu(["ファイル", "閉じて開く..."]); sleep(2)
        let modal = app.dialogs.firstMatch.exists || app.sheets.firstMatch.exists || app.windows["open-panel"].exists
        editor.click(); editor.typeText("TYPED"); usleep(500_000)
        rec("S12 「閉じて開く」面板开着时打字", "打不进去（或选文件后会问要不要保存）", "面板=\(modal) 正文=\(text)", nil, shot: true)
        esc(); sleep(1)
        _ = b
        // S20
        let none = Self.dir.appendingPathComponent("files/s7new-\(UUID().uuidString.prefix(5)).txt")
        launch(["-SakuraUITestingOpenPath", none.path], newHome: true); sleep(1)
        rec("S20 打开不存在的文件", "显示（新文件名的）空文档或提示", "\(app.windows.allElementsBoundByIndex.map(\.title)) \(message() ?? "")", nil, shot: true)
        _ = clickButton(["OK", "はい"]); usleep(500_000)
        editor.click(); editor.typeText("new text"); key("s", .command); sleep(2)
        rec("S20 打字后 ⌘S", "直接保存或出保存面板，没有奇怪的提示", "\(message() ?? "（没有提示）") 文件=\((try? String(contentsOf: none, encoding: .utf8)) ?? "无")", nil, shot: true)
    }

    /// S3・S5・S1・S2：文件被改名／删除／读不了、取消
    func testT04_FileMoves() {
        area = "s04-文件移动"
        let fm = FileManager.default
        let a = write("s7mv.txt", "original\n".data(using: .utf8)!), a2 = a.deletingLastPathComponent().appendingPathComponent("s7mv-renamed.txt")
        try? fm.removeItem(at: a2)
        launch(newHome: true); _ = openViaPanel(a); editor.click(); try? fm.moveItem(at: a, to: a2); sleep(3)
        rec("S3 打开着的文件改名后的标题", "s7mv-renamed.txt 或 s7mv.txt", "\(app.windows.allElementsBoundByIndex.map(\.title)) \(message() ?? "")", nil, shot: true)
        _ = clickButton(["いいえ", "OK"])
        editor.click(); editor.typeText("Z"); key("s", .command); sleep(2)
        rec("S3 改名后编辑、上书き保存", "只存到一个地方，内容有 Z", "旧名=\((try? String(contentsOf: a, encoding: .utf8)) ?? "无") 新名=\((try? String(contentsOf: a2, encoding: .utf8)) ?? "无") 提示=\(message() ?? "无")", nil, shot: true)
        _ = clickButton(["OK", "いいえ"])
        // S5
        let c = write("s7perm.txt", "content of file\nline 2\n".data(using: .utf8)!)
        launch(newHome: true); _ = openViaPanel(c); editor.click(); chmod(c.path, 0); 
        _ = menu(["ファイル", "開き直す", "開き直す"]); sleep(2)
        rec("S5 读不了的文件「開き直す」", "有错误提示，正文不变", "提示=\(message() ?? "无") 正文=\(text)", text.contains("content of file"), shot: true)
        _ = clickButton(["OK"]); usleep(500_000); editor.click(); editor.typeText("Q"); usleep(300_000)
        rec("S5 之后打字", "不闪退，正文正常", "状态=\(app.state.rawValue) 正文=\(text)", app.state == .runningForeground, shot: true)
        chmod(c.path, 0o644)
        // S2
        let big = write("s7cancel.txt", Data(String(repeating: "0123456789 abcdefghij\n", count: 200_000).utf8))
        launch(newHome: true); _ = openViaPanel(big); sleep(1); quit()	// 履歴はふつうに終了したときだけ書かれる（terminate() では残らない）
        launch(["-SakuraUITestingOpenGap", "0.5", "-SakuraUITestingCancelOpen", "YES"])	// CancelOpen 只在有 OpenGap 时起作用
        let rf = recentFiles()
        rec("S2 准备：最近的文件", "有 s7cancel.txt", "\(rf.prefix(3))", rf.contains { $0.contains("s7cancel") })
        if let n = rf.first(where: { $0.contains("s7cancel") }) { _ = menu(["ファイル", "最近使ったファイル", n]); sleep(2) }
        rec("S2 从最近的文件打开、途中取消", "没有打开，也没有错误提示", "提示=\(message() ?? "无") 窗口=\(titles)", message() == nil && !titles.contains { $0.contains("s7cancel") }, shot: true)
    }

    /// 宏：打开文件后执行（启动选项 -M=）
    func autoMacro(_ js: String, ext: String = "js", more: String = "") -> [String] {
        let m = write("s7macro-\(UUID().uuidString.prefix(5)).\(ext)", js.data(using: .utf8)!)
        return ["-M=\(m.path)"] + (more.isEmpty ? [] : ["-SakuraUITestingSettings", more])
    }
    /// App が動いているか。落ちてから数秒は app.state が「動いている」のまま（第 8 次では、落ちたのに「落ちていない」と書いた行が出た）なので、
    /// プロセスの一覧でも確かめる（終わってから 0.02 秒くらいで一覧から消える）
    var alive: Bool {
        guard app.state == .runningForeground || app.state == .runningBackground else { return false }
        return [testAppBundleID, "com.hanagumo.texteditor.sandboxtest"].contains { id in
            NSRunningApplication.runningApplications(withBundleIdentifier: id).contains { !$0.isTerminated }
        }
    }

    /// 用「Windows 版の設定をインポート」把自己写的 sakura.ini 装进测试用的设置文件夹（home），之后用 launch() 启动
    func importIni(_ body: String) -> Bool {
        home = "r6-\(UUID().uuidString.prefix(6))"
        let f = write("s7-\(home).ini", Data("\u{FEFF}[SakuraEditor]\r\n".utf8) + Data(body.replacingOccurrences(of: "\n", with: "\r\n").utf8))
        let rel = String(repeating: "../", count: 16) + f.path.dropFirst()
        launch(["-SakuraUITestingImportFile", rel])
        guard menu(["設定", "Windows 版の設定をインポート…"]) else { return false }
        let ok = app.buttons["インポートして再起動"].firstMatch
        guard ok.waitForExistence(timeout: 5) else { return false }
        ok.click()
        return app.wait(for: .notRunning, timeout: 15)
    }

    /// S17：同一窗口读入文件时的「開いた後の自動実行マクロ」
    func testT05_AutoMacro() {
        area = "s05-自动宏"
        let a = write("s7m1.txt", "first\n".data(using: .utf8)!), b = write("s7m2.txt", "second\n".data(using: .utf8)!)
        let m = write("s7auto.js", "Editor.InsText('[M]');".data(using: .utf8)!)
        let ok = importIni("[Common]\nnCaretType=0\n[Macro]\nName[000]=t\nFile[000]=\(m.path)\nReloadWhenExecute[000]=0\nnMacroOnOpened=0\n")
        launch(["-SakuraUITestingOpenPath", a.path]); sleep(1)
        rec("S17 启动时打开文件", "[M]first", "导入=\(ok) \(text)", text.hasPrefix("[M]"), shot: true)
        launch(); sleep(1)
        rec("S17 无题窗口启动", "-", text, nil)
        key("a", .command); key(XCUIKeyboardKey.delete.rawValue); key("z", .command); key("z", .command); usleep(300_000)
        _ = openViaPanel(b); sleep(1)
        let e = documentWindow("s7m2.txt").textViews["editor"].firstMatch
        rec("S17 从无题窗口「開く」", "[M]second（原版：打开后执行）", "\(titles) \((e.value as? String) ?? "?")", ((e.value as? String) ?? "").hasPrefix("[M]second"), shot: true)
        app.terminate(); launch(["-SakuraUITestingOpenPath", a.path]); sleep(1); key("z", .command); usleep(300_000); let t0 = text
        _ = menu(["ファイル", "開き直す", "開き直す"]); sleep(1); _ = clickButton(["はい", "OK"]); sleep(1)
        rec("S17 開き直す", "原版：读入后也执行（[M]first）", "前=\(t0) 后=\(text)", text.hasPrefix("[M]first"), shot: true)
        _ = menu(["ファイル", "閉じて開く..."]); sleep(1); let ask = app.sheets.firstMatch.buttons["保存しない"].firstMatch; if ask.waitForExistence(timeout: 3) { ask.click() }; sleep(2); app.typeKey("g", modifierFlags: [.command, .shift]); sleep(1); app.typeText(b.path + "\r"); sleep(1); app.typeKey(.return, modifierFlags: []); sleep(2); sleep(1)
        rec("S17 閉じて開く", "[M]second", "\(titles) \(text)", text.hasPrefix("[M]second"), shot: true)
        app.terminate()
    }

    /// S46〜S48・S86：宏
    func testT06_Macros() {
        area = "s06-宏"
        let a = write("s7mm.txt", "body\n".data(using: .utf8)!)
        func run(_ name: String, _ js: String, _ exp: String, ext: String = "js", wait: UInt32 = 2, check: (() -> Bool?)? = nil) {
            _ = openPathLaunch(a, autoMacro(js, ext: ext)); sleep(wait)
            let st = alive
            rec(name, exp, "App在=\(st) 窗口=\(st ? "\(app.windows.allElementsBoundByIndex.map(\.title))" : "-") 正文=\(st && editor.exists ? text : "-") 提示=\(st ? (message() ?? "无") : "-")", st ? check?() : false, shot: st)
            app.terminate()
        }
        run("S47 FileNew 后 InsText", "Editor.FileNew(); Editor.InsText('A1');", "不闪退")
        run("S86 变量名和命令相同", "var GetFilename = Editor.GetFilename; Editor.InsText('<' + GetFilename + '>');", "<文件路径>") { !self.text.contains("function") && self.text.contains("s7mm.txt>") }
        run("S86 对照：变量名不同", "var x = Editor.GetFilename(); Editor.InsText('<' + x + '>');", "<文件路径>") { self.text.contains("s7mm.txt>") }
        run("空的宏", "", "不闪退"); run("语法错误", "Editor.InsText('a'", "有错误提示")
        run("无限递归", "function f(){return f();} f();", "有错误提示，不闪退")
        run("超长字符串", "var s='x'; for(var i=0;i<22;i++) s+=s; Editor.InsText(s);", "不闪退（400 万字）", wait: 10)
        run("GoLineTop 等参数异常", "Editor.Jump(-5,1); Editor.Jump(999999999,1); Editor.MoveCursor(-1,-1,0); Editor.MoveCursorLayout(0,0,0); Editor.MoveCursor(2147483647,2147483647,1); Editor.InsText('END');", "不闪退")
        // SetFontSize 第 3 个参数 2＝临时的大小。省略（0）时会存进测试版的设置，之后的测试全变成 72 pt
        run("Char・SetFontSize 等的奇怪参数", "Editor.Char(0); Editor.Char(-1); Editor.Char(1114112); Editor.SetFontSize(-100,1,2); Editor.SetFontSize(99999,2,2); Editor.ChgTabWidth(0); Editor.ChgTabWidth(-3); Editor.ChgTabWidth(1000); Editor.ChgWrapColumn(0); Editor.ChgWrapColumn(-1); Editor.InsText('\\tEND');", "不闪退")
        run("GetLineStr・GetSelected 边界", "Editor.InsText('[' + Editor.GetLineStr(-1) + Editor.GetLineStr(99999) + Editor.GetSelectedString(0) + Editor.ExpandParameter('$') + Editor.ExpandParameter('${') + ']');", "不闪退")
        run("Replace 特殊", "Editor.ReplaceAll('','x',0); Editor.ReplaceAll('(','x',4); Editor.SearchNext('[',4); Editor.ReplaceAll('.*','$0$0$9',4);", "不闪退")
        // S48：Sleep 中能不能动
        _ = openPathLaunch(a, autoMacro("Editor.Sleep(8000); Editor.InsText('SLEPT');")); let t0 = Date()
        let ok = waitFor(timeout: 20) { self.text.contains("SLEPT") }
        rec("S48 Sleep(8000)", "8 秒后继续，中间能取消（原版：处理消息的 Sleep）", "完成=\(ok) \(Int(Date().timeIntervalSince(t0))) 秒", nil)
        app.terminate()
    }

    /// S52・S49・S51・S59：アウトライン・ファイルツリー
    func testT07_Outline() {
        area = "s07-大纲"
        let src = (1...6).map { "void func\($0)()\n{\n\tint a;\n}\n" }.joined()
        let a = write("s7o.cpp", src.data(using: .utf8)!), b = write("s7o2.cpp", src.replacingOccurrences(of: "func", with: "other").data(using: .utf8)!)
        launch(newHome: true); _ = openViaPanel(a)
        _ = menu(["検索", "ファイルツリー"]); sleep(2)
        rec("S52 ファイルツリーを開く", "-", outlineState(), nil, shot: true)
        _ = openViaPanel(b); sleep(2)
        rec("S52 打开另一个文件后", "还是文件树", outlineState(), nil, shot: true)
        editor.click(); let tm = app.menuBars.menuBarItems["設定"]; _ = tm
        app.terminate()
        // S51
        launch(newHome: true); newDoc("a\nb\nc\nd\ne\nf"); goLine(3); _ = menu(["検索", "ブックマーク", "ブックマーク設定・解除"]); goLine(5); _ = menu(["検索", "ブックマーク", "ブックマーク設定・解除"])
        _ = menu(["検索", "ブックマーク", "ブックマークの一覧..."]); sleep(1)
        rec("S51 ブックマーク一覧", "3 行目・5 行目", outlineState(), nil, shot: true)
        app.terminate()
    }
    var outlineRows: Int { app.outlines.firstMatch.exists ? app.outlines.firstMatch.outlineRows.count : 0 }
    func outlineState() -> String {
        let t = app.staticTexts["outlineDockTitle"].firstMatch
        let rows = app.outlines.firstMatch.exists ? app.outlines.firstMatch.staticTexts.allElementsBoundByIndex.prefix(8).compactMap { $0.value as? String } : []
        let trows = app.tables["IDC_LIST_FL_table"].firstMatch.exists ? app.tables["IDC_LIST_FL_table"].firstMatch.staticTexts.allElementsBoundByIndex.prefix(8).compactMap { $0.value as? String } : []
        return "标题=\(t.exists ? (t.value as? String ?? t.label) : "（没有停靠栏）") 窗口=\(app.windows.allElementsBoundByIndex.map(\.title)) 树=\(rows) 表=\(trows)"
    }

    /// S60・S61・S67：設定画面
    func testT08_Settings() {
        area = "s08-设定"
        launch(newHome: true)
        var w = openSettings("CommonSettings")
        w.staticTexts["CommonSettingsPage_ファイル名表示"].click(); usleep(500_000)
        rec("S61 ファイル名表示 页", "-", controls(w).map { "\($0.kind):\($0.id)=\($0.value)" }.joined(separator: " "), nil, shot: true)
        w.staticTexts["CommonSettingsPage_強調キーワード"].click(); usleep(500_000)
        rec("S60 強調キーワード 页", "-", controls(w).map { "\($0.kind):\($0.id)=\($0.value)" }.joined(separator: " "), nil, shot: true)
        let tb = w.tables.element(boundBy: w.tables.count - 1)
        if tb.exists, tb.tableRows.count > 3 {
            tb.tableRows.element(boundBy: 1).click(); usleep(300_000); _ = shot("s60-before", w)
            key(XCUIKeyboardKey.downArrow.rawValue); key(XCUIKeyboardKey.downArrow.rawValue); usleep(300_000); _ = shot("s60-after", w)
            rec("S60 选一项后按 ↓↓", "选择往下移 2 项（看 s60-before/after 图）", "\(tb.tableRows.allElementsBoundByIndex.prefix(8).enumerated().filter { $0.element.isSelected }.map(\.offset))", nil)
        }
        esc(); usleep(500_000)
        // S67
        w = openSettings("TypeSettings")
        w.staticTexts["TypeSettingsPage_カラー"].click(); usleep(500_000)
        rec("S67 カラー 页", "-", controls(w).map { "\($0.kind):\($0.id)=\($0.value)" }.joined(separator: " "), nil, shot: true)
        let f = w.textFields.allElementsBoundByIndex.first { $0.identifier.uppercased().contains("VERT") }
        if let f { f.click(); f.typeKey("a", modifierFlags: .command); f.typeText("99999999999999999999999"); key(XCUIKeyboardKey.tab.rawValue); usleep(500_000)
            rec("S67 縦線 23 位数字、移开", "不闪退", "状态=\(app.state.rawValue)", alive, shot: true)
            if alive, w.buttons["TypeSettingsOK"].exists { w.buttons["TypeSettingsOK"].click(); sleep(2) }
            rec("S67 按 OK", "不闪退", "状态=\(app.state.rawValue)", alive, shot: true)
        } else { rec("S67 找縦線栏", "有", "没找到", nil) }
    }
}

extension R6UITests {
    var titles: [String] { app.windows.allElementsBoundByIndex.map(\.title) }
    /// 屏幕上测试 App 的窗口（窗口层级、位置）
    func cgWindows() -> [(name: String, layer: Int, frame: CGRect)] {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        return list.compactMap { d in
            guard (d[kCGWindowOwnerName as String] as? String) == "Sakura Note", let b = d[kCGWindowBounds as String] as? NSDictionary, let r = CGRect(dictionaryRepresentation: b) else { return nil }
            return (d[kCGWindowName as String] as? String ?? "", d[kCGWindowLayer as String] as? Int ?? -1, r)
        }
    }
    func esc7(_ s: String) -> String { s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "'", with: "\\'") }

    /// S88・S89・S90・S40：Grep
    func testT09_Grep() {
        area = "s09-Grep"
        let base = Self.dir.appendingPathComponent("files/s7grep"); let fm = FileManager.default
        try? fm.removeItem(at: base)
        func mk(_ n: String) -> URL { let d = base.appendingPathComponent(n); try? fm.createDirectory(at: d, withIntermediateDirectories: true); return d }
        let a = write("s7g.txt", "start\n".data(using: .utf8)!)
        func grep(_ name: String, _ dir: URL, _ pat: String, _ exp: String, limit: TimeInterval = 25, ok: @escaping (String) -> Bool) {
            _ = openPathLaunch(a, autoMacro("Editor.Grep('needle','\(pat)','\(esc7(dir.path))',1,99);")); let t0 = Date()
            let done = waitFor(timeout: limit) { self.app.textViews.matching(identifier: "editor").allElementsBoundByIndex.contains { (($0.value as? String) ?? "").contains("個が検索されました") } }
            let all = app.textViews.matching(identifier: "editor").allElementsBoundByIndex.compactMap { $0.value as? String }.first { $0.contains("needle") || $0.contains("検索") } ?? ""
            rec(name, exp, "结束=\(done) \(Int(Date().timeIntervalSince(t0))) 秒 命中=\(all.components(separatedBy: "needle").count - 1) 结果=\(all.suffix(400))", done && ok(all), shot: true)
            app.terminate()
        }
        let d0 = mk("plain"); try? "needle\n".write(to: d0.appendingPathComponent("a.txt"), atomically: true, encoding: .utf8)
        grep("对照：普通文件夹", d0, "*.txt", "1 个") { $0.contains("1 個") }
        let d1 = mk("fifo"); try? "needle\n".write(to: d1.appendingPathComponent("a.txt"), atomically: true, encoding: .utf8); mkfifo(d1.appendingPathComponent("b.txt").path, 0o644)
        try? "needle\n".write(to: d1.appendingPathComponent("c.txt"), atomically: true, encoding: .utf8)
        grep("S88 文件夹里有命名管道", d1, "*.txt", "跳过管道，找到 2 个") { $0.contains("2 個") }
        let d2 = mk("link1"); try? "needle\n".write(to: d2.appendingPathComponent("a.txt"), atomically: true, encoding: .utf8); symlink(".", d2.appendingPathComponent("loop").path)
        grep("S89 1 个指向自己的链接", d2, "*.txt", "不重复（1 个）") { $0.contains("1 個") && !$0.contains("31 個") }
        let d3 = mk("link2"); try? "needle\n".write(to: d3.appendingPathComponent("a.txt"), atomically: true, encoding: .utf8); symlink(".", d3.appendingPathComponent("l1").path); symlink(".", d3.appendingPathComponent("l2").path)
        grep("S89 2 个指向自己的链接", d3, "*.txt", "能结束") { _ in true }
        let d4 = mk("nfd"); fm.createFile(atPath: d4.path + "/" + "がぎ.txt".decomposedStringWithCanonicalMapping, contents: Data("needle\n".utf8))
        grep("S90 文件名是分解形式、模式 *が*.txt", d4, "*が*.txt", "1 个") { $0.contains("1 個") }
        grep("S90 对照：模式 *.txt", d4, "*.txt", "1 个") { $0.contains("1 個") }
        // S40：检索途中
        let d5 = mk("many"); let body = String(repeating: "aaa needle bbb\nccc\n", count: 3000)
        for i in 0..<400 { try? body.write(to: d5.appendingPathComponent("f\(i).txt"), atomically: false, encoding: .utf8) }
        _ = openPathLaunch(a, autoMacro("Editor.Grep('needle','*.txt','\(esc7(d5.path))',1+32,99);")); sleep(1)
        let running = app.windows.allElementsBoundByIndex.map(\.title)
        editor.typeText("TYPE"); key("z", .command); key("q", .command); sleep(2)
        rec("S40 Grep 途中打字、撤销、⌘Q", "提示正在处理或正常结束，不闪退", "窗口=\(running) 状态=\(app.state.rawValue) 提示=\(alive ? (message() ?? "无") : "-")", nil, shot: true)
        if alive { _ = clickButton(["OK", "いいえ", "キャンセル"]); sleep(20); rec("S40 之后", "App 正常", "\(app.state.rawValue) \(titles)", alive, shot: true) }
        try? fm.removeItem(at: base)
    }

    /// S34〜S38・S55〜S57：标签和窗口
    func testT10_Tabs() {
        area = "s10-标签"
        let tabs = "Common/bDispTabWnd=1;Common/bDispTabWndMultiWin=0"
        // S37
        launch(["-SakuraUITestingSettings", tabs], newHome: true)
        _ = menu(["ウィンドウ", "常に手前に表示"]); usleep(500_000); let l0 = cgWindows()
        key("n", .command); sleep(1); let l1 = cgWindows()
        rec("S37 常に手前に表示 后新开标签", "新标签也在最前（layer 3）", "前=\(l0.map(\.layer)) 后=\(l1.map(\.layer))", l0.first?.layer == 3 && l1.first?.layer == 3, shot: true)
        app.terminate()
        // S35
        launch(["-SakuraUITestingSettings", tabs], newHome: true)
        for i in 0..<3 { if i > 0 { key("n", .command); sleep(1) }; editor.click(); editor.typeText("tab\(i)") }
        key("w", .command); sleep(1); let m1 = message() ?? "无"; esc(); sleep(1); _ = clickButton(["キャンセル"])
        rec("S35 ⌘W 后取消", "窗口都在", "提示=\(m1) \(tabCount())", nil)
        app.windows.firstMatch.buttons[XCUIIdentifierCloseWindow].click(); sleep(1)
        rec("S35 再点红按钮", "和没取消过时一样（见对照）", "提示=\(message() ?? "无") \(tabCount())", nil, shot: true)
        _ = clickButton(["いいえ", "いいえ(N)", "保存しない", "削除"]); sleep(1); let n1 = tabCount(), mm1 = message() ?? "无"
        app.terminate()
        launch(["-SakuraUITestingSettings", tabs], newHome: true)
        for i in 0..<3 { if i > 0 { key("n", .command); sleep(1) }; editor.click(); editor.typeText("tab\(i)") }
        app.windows.firstMatch.buttons[XCUIIdentifierCloseWindow].click(); sleep(1); let m2 = message() ?? "无"
        _ = clickButton(["いいえ", "いいえ(N)", "保存しない", "削除"]); sleep(1)
        rec("S35 对照：直接点红按钮、いいえ", "两种情况相同", "取消过=\(n1) \(mm1)／对照=\(tabCount()) \(m2) → \(message() ?? "无")", n1 == tabCount(), shot: true)
        app.terminate()
        // S36
        launch(["-SakuraUITestingSettings", tabs + ";Common/bChgWndByWheel=1"], newHome: true)
        for _ in 0..<5 { key("n", .command); usleep(700_000) }
        let bar = app.descendants(matching: .any)["tabBar"].firstMatch
        let t0 = titles.first ?? ""; bar.scroll(byDeltaX: 0, deltaY: -3); sleep(1); let t1 = titles.first ?? ""
        bar.scroll(byDeltaX: 0, deltaY: -30); sleep(1); let t2 = titles.first ?? ""
        rec("S36 标签上滚轮", "滚一下换一个", "\(t0) → 小滚 \(t1) → 大滚 \(t2)", nil, shot: true)
        // S39
        bar.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5)).withOffset(CGVector(dx: 40, dy: 0)).click(forDuration: 0.3, thenDragTo: bar.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5)).withOffset(CGVector(dx: 320, dy: 0))); sleep(1)
        rec("S39 把第 1 个标签往右拖", "原版：顺序改变", "标签=\(tabNames())", nil, shot: true)
        bar.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).doubleClick(); sleep(1)
        rec("S39 双击标签栏空白处", "原版：新建", "\(tabCount())", nil, shot: true)
        // S55
        for _ in 0..<14 { key("n", .command); usleep(600_000) }; sleep(1)
        rec("S55 20 个标签", "选中的标签看得见，不压到 ▼✕", "\(tabCount())", nil, shot: true)
        // S56
        key("f", [.command, .control]); sleep(3); let f0 = window.frame
        key(XCUIKeyboardKey.tab.rawValue, .control); sleep(2); let f1 = window.frame
        rec("S56 全屏时切换标签", "还是全屏", "\(f0) → \(f1)", f0.size == f1.size); _ = screenShotCropped("s56-全屏切换标签", f1)
        key("f", [.command, .control]); sleep(3)
        rec("S56 退出全屏后的大小", "平时的大小", "\(window.frame)", window.frame.width < f0.width, shot: true)
        app.terminate()
        // S57
        launch(["-SakuraUITestingSettings", tabs], newHome: true)
        for i in 0..<3 { if i > 0 { key("n", .command); sleep(1) }; editor.click(); editor.typeText("w\(i)") }
        _ = menu(["ウィンドウ", "ウィンドウ一覧表示..."]); sleep(1)
        let dlg = dlgEl("WindowListDialog"); let f = dlg.frame
        rec("S57 ウィンドウ一覧", "-", "\(controls(dlg).map(\.id))", dlg.exists, shot: true); _ = shot("s57-list", dlg)
        var ticked = 0; for i in 0..<3 { let c = app.checkBoxes["WindowList.check.\(i)"]; if c.exists { toggle(c, to: true); if (c.value as? Int) == 1 { ticked += 1 } } }
        dlg.buttons["IDC_BUTTON_SAVE"].click(); sleep(3)
        rec("S57 3 个无题窗口一起「上書き保存」", "保存面板一个一个出", "勾选=\(ticked) 表单=\(app.sheets.count) 对话框=\(app.dialogs.count) \(titles)", ticked == 3 && app.sheets.count == 1, shot: true)
        _ = screenShotCropped("s57-全部", app.windows.firstMatch.frame.insetBy(dx: -150, dy: -150))
        for _ in 0..<4 { esc(); usleep(600_000) }; app.terminate()
        // S34
        launch(["-SakuraUITestingSettings", tabs]); _ = menu(["ウィンドウ", "ウィンドウ一覧表示..."]); sleep(1)
        let d2 = dlgEl("WindowListDialog"); let g0 = d2.frame
        let tb = d2.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0)).withOffset(CGVector(dx: 0, dy: 10)); tb.click(forDuration: 0.3, thenDragTo: tb.withOffset(CGVector(dx: 120, dy: 90))); sleep(1)
        let g1 = d2.frame; esc(); sleep(1); if d2.exists { d2.buttons[XCUIIdentifierCloseWindow].click(); sleep(1) }; rec("S34 关掉了", "没有了", "\(d2.exists)", !d2.exists); _ = menu(["ウィンドウ", "ウィンドウ一覧表示..."]); sleep(1); let g2 = dlgEl("WindowListDialog").frame
        rec("S34 ウィンドウ一覧 移动后关掉再开", "位置记住", "初=\(f)/\(g0) 移后=\(g1) 再开=\(g2)", moved(g0, g1) && abs(g1.minX - g2.minX) < 3 && abs(g1.minY - g2.minY) < 3)
        quit(); launch(); _ = menu(["ウィンドウ", "ウィンドウ一覧表示..."]); sleep(1); let g3 = dlgEl("WindowListDialog").frame
        rec("S34 重启后", "位置记住", "\(g3)", moved(g0, g1) && abs(g1.minX - g3.minX) < 3 && abs(g1.minY - g3.minY) < 3)
        app.terminate()
        // S38
        launch(["-SakuraUITestingSettings", "Common/nSaveWindowPos=2;Common/nWinPosX=9000;Common/nWinPosY=7000"], newHome: true)
        // 标题栏（上面 28 点）在某个屏幕的可用范围里露出 100 点以上（NSScreen 的原点在左下，换成和 XCUI 一样的左上）
        let wf = window.frame, bar38 = CGRect(x: wf.minX, y: wf.minY, width: wf.width, height: 28), top = NSScreen.screens.first?.frame.maxY ?? 0
        let on = NSScreen.screens.contains { s in
            let v = s.visibleFrame, r = CGRect(x: v.minX, y: top - v.maxY, width: v.width, height: v.height).intersection(bar38)
            return r.width >= 100 && r.height >= 20
        }
        rec("S38 窗口位置设在画面外", "收回到画面里", "\(window.frame) 屏幕=\(NSScreen.main?.frame ?? .zero)", on, shot: true)
    }
    /// 真的拖动了（没拖动的话，「位置记住」什么也证明不了）
    func moved(_ a: CGRect, _ b: CGRect) -> Bool { abs(a.minX - b.minX) > 20 || abs(a.minY - b.minY) > 20 }
    func tabNames() -> [String] { (0..<30).compactMap { let e = app.descendants(matching: .any)["tabBar.tab.\($0)"].firstMatch; return e.exists ? (e.label.isEmpty ? e.title : e.label) : nil } }
    func tabCount() -> String { "标签=\(tabNames().count) 窗口=\(app.windows.count)" }

    /// S70〜S74・S71：启动选项、プロファイル
    func testT11_LaunchOptions() {
        area = "s11-启动选项"
        let a = write("s7l.txt", "abc\n".data(using: .utf8)!)
        for (n, o, e) in [("S72 -SX=1 -SY=1", ["-SX=1", "-SY=1"], "窗口不会小到不能用"), ("S72 -SX=2147483647", ["-SX=2147483647", "-SY=2147483647"], "不闪退，不超出屏幕"),
                          ("S72 -WX=-9999", ["-WX=-9999", "-WY=-9999"], "看得见"), ("S72 -SX=-5", ["-SX=-5", "-SY=-5"], "不闪退"), ("-X/-Y 很大", ["-X=2147483647", "-Y=2147483647"], "光标在文末"),
                          ("-X/-Y 负数", ["-X=-9", "-Y=-9"], "光标在文头"), ("-VX/-VY 很大", ["-VX=999999", "-VY=999999"], "不闪退"), ("S74 -CODE=12345", ["-CODE=12345"], "报错或自动判别"),
                          ("-CODE=-1", ["-CODE=-1"], "报错或自动判别"), ("-TYPE=不存在", ["-TYPE=zzzz"], "按基本"), ("-M=不存在", ["-M=/nonexist/x.js"], "报错，不闪退"), ("未知选项", ["-FOO=1"], "忽略或报错")] {
            launch(["-SakuraUITestingOpenPath", a.path] + o, newHome: true, click: false); sleep(1)
            let fr = alive && window.exists ? window.frame : .zero
            rec(n, e, "状态=\(app.state.rawValue) 窗口=\(fr) \(alive ? titles : []) 光标=\(alive ? rowCol : "-") 编码=\(alive ? encodingLabel : "-") 提示=\(alive ? (message() ?? "无") : "-")", alive ? (fr.width >= 100 && fr.height >= 60) : false, shot: alive && fr.width > 1 && fr.height > 1)
            app.terminate()
        }
    }

    /// S78・S79・S77：ヘルプ・バージョン情報・背景图
    func testT12_HelpAbout() {
        area = "s12-帮助"
        launch(newHome: true); editor.typeText("one"); usleep(300_000); editor.typeText(" two"); let t0 = text
        _ = menu(["ヘルプ", "ヘルプ目次"]); sleep(3)
        let help = app.windows.allElementsBoundByIndex.first { $0.identifier == "HelpWindow" } ?? app.windows["HelpWindow"].firstMatch
        rec("ヘルプ窗口", "有", "\(titles) \(app.dialogs.allElementsBoundByIndex.map(\.title))", nil, shot: true)
        if help.exists { help.click() }
        for (k, f) in [("z", XCUIElement.KeyModifierFlags.command), ("v", .command), ("x", .command), ("d", .command), ("a", .command)] { setClipboard("PASTED"); key(k, f); usleep(400_000) }
        key(XCUIKeyboardKey.delete.rawValue); usleep(300_000)
        rec("S78 ヘルプ在前时按 ⌘Z ⌘V ⌘X ⌘D ⌘A Delete", "后面的正文不变", text, text == t0, shot: true)
        if help.exists { help.click() }; esc(); sleep(1)
        rec("S79 ヘルプ按 Esc", "记录", "还在=\(help.exists)", nil)
        app.terminate(); launch(newHome: true); editor.typeText("keep"); _ = menu(["ヘルプ", "バージョン情報"]); sleep(1)
        let ab = app.descendants(matching: .any)["about"].firstMatch; let e0 = ab.exists
        key("z", .command); usleep(300_000); let tz = text; esc(); sleep(1)
        rec("S79 バージョン情報：⌘Z、Esc", "正文不变，Esc 关掉", "出=\(e0) 正文=\(tz) Esc后还在=\(ab.exists)", tz == "keep" && !ab.exists, shot: true)
        app.terminate()
        // S77
        let png = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==")!
        let img = write("s7dot.png", png), doc = write("s7bg.txt", Self.wide.data(using: .utf8)!)
        let t1 = Date()
        launch(["-SakuraUITestingOpenPath", doc.path, "-SakuraUITestingSettings", "Types(.txt)/bgImgPath=\(img.path);Types(.txt)/bgImgRepeartX=1;Types(.txt)/bgImgRepeartY=1"], newHome: true)
        let s0 = Date(); for _ in 0..<10 { key(XCUIKeyboardKey.downArrow.rawValue) }; let r = rowCol
        rec("S77 1×1 的背景图反复", "按键不卡", "启动 \(String(format: "%.1f", s0.timeIntervalSince(t1))) 秒，10 次 ↓ \(String(format: "%.1f", Date().timeIntervalSince(s0))) 秒 光标=\(r)", Date().timeIntervalSince(s0) < 6, shot: true)
    }

    /// S32・S84：ジャンプ
    func testT13_Jump() {
        area = "s13-跳转"
        for n in ["0", "", "-3", "1", "9999999"] {
            launch(newHome: true); newDoc("CREATE\nBEGIN\nx\nEND;\n/\n"); key("j", .command)
            let f = app.textFields["jumpLine"]; guard f.waitForExistence(timeout: 3) else { rec("ジャンプ", "出", "没出", false); return }
            app.checkBoxes["jumpPlsql"].click(); let p = app.textFields["jumpPlsqlLine"]; p.click(); p.typeKey("a", modifierFlags: .command); key(XCUIKeyboardKey.delete.rawValue); if !n.isEmpty { p.typeText(n) }
            f.click(); f.typeKey("a", modifierFlags: .command); f.typeText("2\r"); sleep(1)
            rec("S84 PL/SQL 块开始行「\(n)」、跳到 2 行", "不闪退", "状态=\(app.state.rawValue) 光标=\(alive ? rowCol : "-") 提示=\(alive ? (message() ?? "无") : "-")", alive, shot: alive)
            app.terminate()
        }
        launch(newHome: true); editor.typeText("win1"); key("n", .command); sleep(1); editor.typeText("win2"); key("j", .command)
        let j = app.textFields["jumpLine"]; let e1 = j.waitForExistence(timeout: 3)
        key("n", .command); sleep(1); key("j", .command); sleep(1)
        let ws = app.windows.allElementsBoundByIndex.map { "\($0.title):\($0.sheets.count)" }
        rec("S32 窗口 A 的ジャンプ开着，在新窗口按 ⌘J", "新窗口也能开（或 A 的先关掉）", "A出=\(e1) 窗口:表单=\(ws)", nil, shot: true)
    }

    /// S80・S87・S85・S43・S44・S54
    func testT14_Misc() {
        area = "s14-其他"
        for v in ["0", "-4", "1000000", "abc"] {
            let d = Self.dir.appendingPathComponent("files/s7ec\(v)"); try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
            try? "root = true\n[*]\nindent_style = tab\nindent_size = tab\ntab_width = \(v)\n".write(to: d.appendingPathComponent(".editorconfig"), atomically: true, encoding: .utf8)
            let c = d.appendingPathComponent("t.c"); try? "a\tb\n\tc\n".write(to: c, atomically: true, encoding: .utf8)
            launch(["-SakuraUITestingOpenPath", c.path], newHome: true); sleep(1)
            if alive { end(); key(XCUIKeyboardKey.upArrow.rawValue); key(XCUIKeyboardKey.rightArrow.rawValue); editor.typeText("\tq") }
            rec("S80 .editorconfig tab_width=\(v)", "TAB 正常显示，光标正常", "状态=\(app.state.rawValue) 光标=\(alive ? rowCol : "-")", alive ? nil : false, shot: true); app.terminate()
        }
        // S87：反复截短的文件
        let big = Self.dir.appendingPathComponent("files/s7trunc.txt"); let chunk = Data(String(repeating: "0123456789 abcdef\n", count: 3_000_000).utf8)
        try? chunk.write(to: big); var stop = false
        DispatchQueue.global().async { while !stop { truncate(big.path, 0); usleep(20_000); if let h = FileHandle(forWritingAtPath: big.path) { h.write(chunk); try? h.close() }; usleep(150_000) } }
        launch(["-SakuraUITestingOpenPath", big.path], newHome: true); sleep(3); var n = 0
        for _ in 0..<12 where alive { _ = clickButton(["OK", "はい", "いいえ"]); _ = menu(["ファイル", "開き直す", "開き直す"]); sleep(1); n += 1 }
        stop = true; rec("S87 文件被反复截短时打开、開き直す", "不闪退", "状态=\(app.state.rawValue) 次数=\(n)", alive, shot: alive); app.terminate(); sleep(1); try? FileManager.default.removeItem(at: big)
    }
}

extension R6UITests {
    /// S27・S42・S63・S65・S69・S66・S68・S81
    func testT15_Dialogs() {
        area = "s15-对话框"
        // S27
        let u = write("s7bk.txt", "v0\n".data(using: .utf8)!)
        launch(["-SakuraUITestingSettings", "Common/bBackUp=1"], newHome: true); _ = openViaPanel(u); editor.click()
        var hist: [String] = []
        for i in 1...3 { editor.typeText("\(i)"); key("s", .command); sleep(2); let up = app.dialogs.count + app.sheets.count; hist.append("第\(i)次：\(up > 0 ? "有面板 " + (message() ?? "") : "无面板")"); if up > 0 { if i == 1 { _ = shot("s27-panel", app.dialogs.firstMatch.exists ? app.dialogs.firstMatch : app.sheets.firstMatch) }; esc(); sleep(1); _ = clickButton(["OK", "いいえ"]) } }
        rec("S27 备份文件夹的许可面板取消后再保存", "不反复问（或每次都有说明）", "\(hist) 文件=\((try? String(contentsOf: u, encoding: .utf8)) ?? "无")", nil, shot: true); app.terminate()
        // S42
        let g = write("s7tj.txt", "\(Self.dir.path)/files/nonexist-xyz.txt(3,2): abc\nsecond\nthird\n".data(using: .utf8)!)
        _ = openPathLaunch(g); top(); _ = menu(["検索", "タグジャンプ"]); sleep(1); let m = message() ?? "无"; esc(); _ = clickButton(["OK", "いいえ", "キャンセル"])
        goLine(3); let r3 = rowCol; _ = menu(["検索", "タグジャンプバック"]); sleep(1)
        rec("S42 跳到不存在的文件后「タグジャンプバック」", "没有可返回的地方，光标不动", "提示=\(m) 光标 \(r3) → \(rowCol) \(titles)", nil, shot: true); app.terminate()
        // S69・S81
        let t = write("s7ty.txt", "int main(){}\n".data(using: .utf8)!), c = write("s7ty.cpp", "int main(){}\n".data(using: .utf8)!)
        launch(newHome: true); _ = openViaPanel(t); editor.click(); _ = menu(["設定", "タイプ別設定一覧..."]); sleep(1)
        let w = app.windows.allElementsBoundByIndex.first { $0.title.contains("タイプ別設定") } ?? app.dialogs.firstMatch
        rec("S69 タイプ別設定一覧", "-", "\(w.exists) \(controls(w).map(\.id))", w.exists); _ = shot("s69-list", w)
        let tb = w.tables.firstMatch
        if tb.exists { let row = tb.tableRows.element(boundBy: 2); row.doubleClick(); sleep(1)
            rec("S69 双击第 3 项", "对照原版（一時適用 或 打开设定）", "\(titles) 对话框还在=\(w.exists)", nil, shot: true) }
        for _ in 0..<2 { esc(); usleep(300_000) }
        _ = c; app.terminate()
        // S68・S66
        launch(newHome: true); let ts = openSettings("TypeSettings"); let tt = ts.title; editor.click(); key(",", .command); sleep(1)
        rec("S66 タイプ別設定开着时按 ⌘,", "两个窗口同时开着", "\(titles) 类型=\(tt)", nil, shot: true); app.terminate()
        // S63・S65
        launch(newHome: true); for w in ["zeta", "alpha", "mid"] { key("f", .command); sleep(1); let f = app.comboBoxes.firstMatch; f.typeKey("a", modifierFlags: .command); f.typeText(w + "\r"); sleep(1); _ = clickButton(["OK"]); esc() }
        _ = menu(["設定", "履歴の管理..."]); sleep(1); let fd = dlgEl("FavoriteDialog"); let f0 = fd.frame
        // 右へ動かす（左だと画面の外にはみ出し、開き直したときに画面の中へ戻されるので、位置が違って見える。原版と同じ動き）
        let bar = fd.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0)).withOffset(CGVector(dx: 0, dy: 10)); bar.click(forDuration: 0.3, thenDragTo: bar.withOffset(CGVector(dx: 120, dy: 80))); sleep(1); let f1 = fd.frame
        _ = shot("s63-fav", fd); esc(); sleep(1); _ = menu(["設定", "履歴の管理..."]); sleep(1); let f2 = dlgEl("FavoriteDialog").frame
        rec("S65 履歴の管理 移动后关掉再开", "位置记住（原版会记住）", "\(f0) → \(f1) → 再开 \(f2)", moved(f0, f1) && abs(f1.minX - f2.minX) < 3 && abs(f1.minY - f2.minY) < 3)
    }

    /// S70・S71・S73・S83・S4
    func testT16_ProfileDisk() {
        area = "s16-配置与磁盘"
        launch(["-PROFMGR"], newHome: true, click: false); sleep(1)
        let d = dlgEl("ProfileManagerDialog").exists ? dlgEl("ProfileManagerDialog") : app.dialogs.firstMatch
        rec("-PROFMGR", "出プロファイルマネージャ", "\(d.exists) \(titles)", nil); _ = shot("s71-prof", d)
        esc(); sleep(1); rec("S71 按 Esc", "关掉", "还在=\(d.exists) 状态=\(app.state.rawValue)", !d.exists); app.terminate()
        // S83：小磁盘（先按 README 挂好 /Volumes/S7SMALL 并放好 s7full.txt，测完在外面看文件大小）
        let f = URL(fileURLWithPath: "/Volumes/S7SMALL/s7full.txt")
        guard FileManager.default.fileExists(atPath: f.path) else { rec("S83 磁盘满时上書き保存", "-", "跳过：没有准备 \(f.path)（见 README）", nil); return }
        launch(newHome: true); let op = openViaPanel(f); editor.click(); let n0 = text.count; key("a", .command); setClipboard(String(repeating: "0123456789abcdefghijklmnopqrstuvwxyz\n", count: 200_000)); key("v", .command); sleep(3); key("s", .command); sleep(4)
        rec("S83 磁盘满时上書き保存", "报错，原来的内容还在", "开=\(op) 原字数=\(n0) 提示=\(message() ?? "无")", nil, shot: true); _ = shot("s83-msg", app.dialogs.firstMatch.exists ? app.dialogs.firstMatch : app.sheets.firstMatch)
        _ = clickButton(["OK"]); sleep(1); rec("S83 之后正文", "编辑中的内容还在、还是未保存状态", "长度=\(text.count) \(titles)", nil, shot: true)
    }
}

extension R6UITests {
    /// S15・S12・S5・S20・S52 的补测
    func testT17_More() {
        area = "s17-补测"
        // S15：往前拖
        let u = write("s7dd.txt", Self.wide.data(using: .utf8)!)
        _ = openPathLaunch(u); let g0 = grid(); goLine(5); for _ in 0..<5 { key(XCUIKeyboardKey.rightArrow.rawValue, .shift) }; let b0 = text
        at(g0, 5, 3).click(forDuration: 0.6, thenDragTo: at(g0, 2, 7).withOffset(CGVector(dx: -g0.w / 2, dy: 0))); sleep(1); let a0 = text
        key("z", .command); usleep(400_000)
        rec("S15 单窗格往前拖 line5 到第 2 行，撤销一次", "全部恢复", "移动=\(a0 != b0) 第2行=\(a0.components(separatedBy: "\n")[1].prefix(24)) 第5行=\(a0.components(separatedBy: "\n")[4].prefix(24)) 撤销后相同=\(text == b0)", a0 != b0 && text == b0, shot: true)
        _ = openPathLaunch(u); _ = menu(["ウィンドウ", "上下に分割"]); sleep(1)
        let p = app.textViews.matching(identifier: "editor").allElementsBoundByIndex
        if p.count == 2 {
            p[0].click(); goLine(1)	// 下の窓を先頭に（上の testT02 と同じ）
            p[1].click(); goLine(1); for _ in 0..<6 { key(XCUIKeyboardKey.rightArrow.rawValue) }; for _ in 0..<5 { key(XCUIKeyboardKey.rightArrow.rawValue, .shift) }; let sel = copied(), b = text // alpha
            let src = p[1].coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: g0.x0 + 8 * g0.w, dy: g0.y0 + 0.5 * g0.h))
            let dst = p[0].coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: g0.x0 + 1, dy: g0.y0 + 0.5 * g0.h))
            src.click(forDuration: 0.6, thenDragTo: dst); sleep(1)
            let l = text.components(separatedBy: "\n")[0]
            rec("S15 分割窗格：第 1 行的 alpha 拖到另一窗格同一行的行首", "alphaline1  bravo…（删的是原来的 alpha）", "选中=\(sel) 变了=\(text != b) 第1行=\(l)", l.hasPrefix("alphaline1  bravo"), shot: true)
        }
        // S5：读不了 → 开き直す → 权限恢复 → 保存
        let c = write("s7perm2.txt", "content of file\nline 2\n".data(using: .utf8)!)
        launch(newHome: true); _ = openViaPanel(c); editor.click(); chmod(c.path, 0); _ = menu(["ファイル", "開き直す", "開き直す"]); sleep(2); chmod(c.path, 0o644)
        key("s", .command); sleep(2); let s1 = (try? String(contentsOf: c, encoding: .utf8)) ?? "?"
        editor.typeText("Q"); key("s", .command); sleep(2)
        rec("S5 读不了时開き直す，之后打 Q 并保存", "原来的内容还在", "提示=\(message() ?? "无") 只按⌘S后=\(s1) 打Q保存后=\((try? String(contentsOf: c, encoding: .utf8)) ?? "?")", ((try? String(contentsOf: c, encoding: .utf8)) ?? "").contains("content of file"), shot: true)
        app.terminate()
        // S5b：文件被删掉后開き直す
        let d = write("s7gone.txt", "gone content\n".data(using: .utf8)!); launch(newHome: true); _ = openViaPanel(d); editor.click(); try? FileManager.default.removeItem(at: d); _ = menu(["ファイル", "開き直す", "開き直す"]); sleep(2)
        rec("S5 文件被删掉后「開き直す」", "有提示，正文不变", "提示=\(message() ?? "无") 正文=\(text)", text.contains("gone content"), shot: true); app.terminate()
        // S12
        let e = write("s7e1.txt", "file A\n".data(using: .utf8)!), f = write("s7e2.txt", "file B\n".data(using: .utf8)!)
        launch(newHome: true); _ = openViaPanel(e); editor.click(); _ = menu(["ファイル", "閉じて開く..."]); sleep(2); editor.click(); editor.typeText("TYPED"); usleep(400_000); let t1 = text
        let pn = app.windows["open-panel"].exists ? app.windows["open-panel"] : app.dialogs.firstMatch
        if pn.exists { pn.click(); pn.typeKey("g", modifierFlags: [.command, .shift]); sleep(1); app.typeText(f.path + "\r"); sleep(1); app.typeKey(.return, modifierFlags: []); sleep(2) }
        rec("S12 「閉じて開く」面板开着时打字后再选文件", "问要不要保存（或打不进字）", "打字后=\(t1) 提示=\(message() ?? "无") 现在=\(titles) 正文=\(text)", !(message() == nil && t1.contains("TYPED") && !text.contains("TYPED")), shot: true); app.terminate()
        // S20
        let none = Self.dir.appendingPathComponent("files/s7new-\(UUID().uuidString.prefix(5)).txt")
        launch([none.path], newHome: true); sleep(1)
        rec("S20 命令行打开不存在的文件", "新文件名的空文档或提示", "\(titles) \(message() ?? "无提示")", nil, shot: true); _ = clickButton(["OK", "はい"]); usleep(500_000)
        if editor.exists { editor.click(); editor.typeText("new text"); key("s", .command); sleep(2); rec("S20 打字后 ⌘S", "直接保存或出保存面板", "提示=\(message() ?? "无") 面板=\(app.windows["save-panel"].exists || app.sheets.count > 0) 文件=\(FileManager.default.fileExists(atPath: none.path))", nil, shot: true) }
        app.terminate()
    }

    /// S52：停靠的ファイルツリー
    func testT18_FileTreeDock() {
        area = "s18-文件树停靠"
        let src = (1...6).map { "void func\($0)()\n{\n\tint a;\n}\n" }.joined()
        let a = write("s7o.cpp", src.data(using: .utf8)!), b = write("s7o2.cpp", src.replacingOccurrences(of: "func", with: "other").data(using: .utf8)!)
        for side in ["1", "0"] {	// 1 左に停靠、0 フローティング（第 7 次は 0 を停靠と間違えていて、停靠の状態を測っていなかった）
            launch(["-SakuraUITestingSettings", "Common/bOutlineDockDisp=0;Common/eOutlineDockSide=\(side)"], newHome: true)
            _ = openViaPanel(a); editor.click(); _ = menu(["検索", "ファイルツリー"]); sleep(2)
            rec("S52 停靠=\(side) ファイルツリー", "文件树", outlineState(), nil, shot: true)
            _ = documentWindow("s7o.cpp"); editor.click()
            _ = menu(["ファイル", "閉じて開く..."]); sleep(1); app.typeKey("g", modifierFlags: [.command, .shift]); sleep(1); app.typeText(b.path + "\r"); sleep(1); app.typeKey(.return, modifierFlags: []); sleep(3)
            rec("S52 停靠=\(side) 同一窗口「閉じて開く」后", "还是文件树", outlineState(), nil, shot: true); _ = screenShotCropped("s52-\(side)-after", window.frame.insetBy(dx: -200, dy: -100))
            _ = menu(["ファイル", "開き直す", "開き直す"]); sleep(2); rec("S52 停靠=\(side) 開き直す后", "还是文件树", outlineState(), nil, shot: true)
            app.terminate()
        }
        launch(["-SakuraUITestingSettings", "Common/bOutlineDockDisp=0;Common/eOutlineDockSide=1"], newHome: true); _ = openViaPanel(a); editor.click(); _ = menu(["検索", "ファイルツリー"]); sleep(2)
        let t = app.staticTexts["outlineDockTitle"].firstMatch
        if t.exists { t.rightClick(); sleep(1); rec("S52 右键菜单", "-", app.menuItems.allElementsBoundByIndex.filter { $0.isHittable }.map(\.title).joined(separator: "|"), nil)
            let pos = app.menuItems.matching(NSPredicate(format: "title BEGINSWITH 'ウィンドウの位置'")).firstMatch
            if pos.exists { pos.hover(); sleep(1); let r = app.menuItems.matching(NSPredicate(format: "title CONTAINS 'フローティング' OR title CONTAINS '右'")).allElementsBoundByIndex.first { $0.isHittable }; let n = r?.title ?? "无"; r?.click(); sleep(2); rec("S52 改位置「\(n)」后", "还是文件树", outlineState(), nil, shot: true) } else { esc() } }
    }
}

extension R6UITests {
    /// S51・S61・S33・S62・S8・S64 的补测
    func testT19_More2() {
        area = "s19-补测2"
        // S51：一览开着，上面插入两行后删除第 1 个书签
        launch(newHome: true); newDoc("a\nb\nc\nd\ne\nf"); goLine(3); _ = menu(["検索", "ブックマーク", "ブックマーク設定・解除"]); goLine(5); _ = menu(["検索", "ブックマーク", "ブックマーク設定・解除"])
        _ = menu(["検索", "ブックマーク", "ブックマークの一覧..."]); sleep(1); let s0 = outlineState()
        documentWindow("(無題)1").coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.9)).click(); usleep(300_000); top(); usleep(200_000); editor.typeText("X\nY\n"); sleep(1)
        let tb = app.tables["IDC_LIST_FL_table"].firstMatch
        if tb.exists { tb.staticTexts.allElementsBoundByIndex.first?.rightClick(); usleep(500_000)
            let names = app.menuItems.allElementsBoundByIndex.filter { $0.isHittable }.map(\.title); let del = app.menuItems.matching(NSPredicate(format: "title BEGINSWITH 'ブックマーク削除' OR title BEGINSWITH '削除'")).allElementsBoundByIndex.first { $0.isHittable }
            if let del { del.click() } else { esc() }; sleep(1)
            rec("S51 上面插入 2 行后，在一览里删第 1 个书签（c）", "c 的书签没了，e 的还在", "前=\(s0) 菜单=\(names) 后=\(outlineState())", nil, shot: true); _ = screenShotCropped("s51-after", window.frame) }
        app.terminate()
        // S61
        launch(newHome: true); let w = openSettings("CommonSettings"); w.staticTexts["CommonSettingsPage_ファイル名表示"].click(); usleep(500_000)
        let from = w.textFields["IDC_EDIT_FNAME_FROM"], to = w.textFields["IDC_EDIT_FNAME_TO"]
        for (x, y) in [("/AAA/", "A/"), ("/BBB/", "B/")] { from.click(); from.typeKey("a", modifierFlags: .command); from.typeText(x); to.click(); to.typeKey("a", modifierFlags: .command); to.typeText(y); w.buttons["IDC_BUTTON_FNAME_ADD"].click(); usleep(400_000) }
        let lt = w.tables.element(boundBy: w.tables.count - 1); func rows() -> [String] { lt.staticTexts.allElementsBoundByIndex.compactMap { $0.value as? String } }
        let r0 = rows(); lt.tableRows.element(boundBy: 0).click(); usleep(400_000); w.buttons["IDC_BUTTON_FNAME_DEL"].click(); usleep(500_000)
        let r1 = rows(), f1 = "\(from.value ?? "") → \(to.value ?? "")"; _ = shot("s61-删除后", w); w.buttons["IDC_BUTTON_FNAME_UPD"].click(); usleep(500_000)
        rec("S61 删第 1 项后按「更新」", "两个框显示下一项，更新后列表不变", "原=\(r0) 删后=\(r1) 框=\(f1) 更新后=\(rows())", r1 == rows()); _ = shot("s61-更新后", w); app.terminate()
        // S33：上下分割后把窗口缩小
        launch(newHome: true); newDoc(Self.wide); _ = menu(["ウィンドウ", "上下に分割"]); sleep(1)
        // 不从窗口的下边开始拖：那里是屏幕的下边，会拖到 Dock 的图标（2026-12-24）。改成从上边往下拖
        let fr = window.frame, c = window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0)).withOffset(CGVector(dx: 0, dy: 1))
        c.click(forDuration: 0.3, thenDragTo: c.withOffset(CGVector(dx: 0, dy: fr.height * 0.6))); sleep(1)
        rec("S33 上下分割后把窗口缩到 4 成高", "两个窗格都能看到，或只剩有光标的那个", "\(fr.size) → \(window.frame.size) 窗格=\(app.textViews.matching(identifier: "editor").allElementsBoundByIndex.map { Int($0.frame.height) })", nil, shot: true); app.terminate()
        // S8
        let g = write("s7g8.txt", "needle\n".data(using: .utf8)!)
        _ = openPathLaunch(g, autoMacro("Editor.Grep('needle','s7g8.txt','\(esc7(g.deletingLastPathComponent().path))',0,99);")); sleep(3); let t0 = titles
        let gw = app.windows.allElementsBoundByIndex.first { $0.title.contains("Grep") || $0.title.contains("grep") || $0.title.contains("needle") }; gw?.click()
        let m = menu(["ファイル", "閉じて(無題)"]); sleep(1); rec("S8 Grep 结果窗口「閉じて(無題)」", "标题变成 (無題)N", "前=\(t0) 菜单=\(m) 后=\(titles) 提示=\(message() ?? "无")", nil, shot: true); app.terminate()
        // S62：勾お気に入り后直接 ⌘Q
        launch(newHome: true); for q in ["zeta", "alpha", "mid"] { key("f", .command); sleep(1); let f = app.comboBoxes.firstMatch; f.typeKey("a", modifierFlags: .command); f.typeText(q + "\r"); sleep(1); _ = clickButton(["OK"]); esc() }
        _ = menu(["設定", "履歴の管理..."]); sleep(1); let fd = dlgEl("FavoriteDialog"); _ = shot("s62-fav", fd)
        rec("S62 履歴の管理 的控件", "-", "\(controls(fd).map { "\($0.kind):\($0.id)" }) 表=\(fd.tables.count) 勾=\(fd.checkBoxes.count)", nil)
        app.terminate()
    }
}

extension R6UITests {
    /// S85・S44・S54（T14 在 S87 闪退后没跑到的部分）・S60
    func testT20_Rest() {
        area = "s20-其余"
        // S85
        var l = "", r = ""; for i in 0..<100_000 { l += "line \(i)\n"; r += i % 2 == 0 ? "line \(i)\n" : "other \(i)\n" }
        let da = write("s7da.txt", Data(l.utf8)), db = write("s7db.txt", Data(r.utf8))
        _ = openPathLaunch(da, autoMacro("Editor.Diff('\(esc7(db.path))',0); Editor.DiffNext(); Editor.InsText('DD');")); let t0 = Date()
        let ok = waitFor(timeout: 180) { self.rc.0 > 1 || self.message() != nil }
        rec("S85 10 万行隔行不同的 DIFF", "10 秒以内", "完成=\(ok) \(Int(Date().timeIntervalSince(t0))) 秒 光标=\(rowCol) 提示=\(message() ?? "无")", ok && Date().timeIntervalSince(t0) < 15, shot: true); app.terminate()
        // S44
        launch(newHome: true); newDoc("apple application apply\nline2\nap"); _ = menu(["ツール", "入力補完"]); sleep(1); let hk = app.tables["hokanList"].firstMatch; let h0 = hk.exists
        rec("S44 補完", "候选出来", "\(h0)", h0, shot: true)
        editor.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.6)).click(); sleep(1); rec("S44 点别处", "候选消失", "还在=\(hk.exists)", !hk.exists, shot: true)
        app.terminate(); launch(newHome: true); newDoc("apple application apply\nline2\nap"); _ = menu(["ツール", "入力補完"]); sleep(1); key("n", .command); sleep(1)
        rec("S44 ⌘N", "候选消失", "还在=\(hk.exists)", !hk.exists, shot: true); app.terminate()
        // S54
        launch(["-SakuraUITestingSettings", "Toolbar/nToolBarButtonNum=2;Toolbar/nTBB[000]=2;Toolbar/nTBB[001]=246"], newHome: true); newDoc("foo bar\nbaz foo\nqux foo"); top()
        let sb = app.descendants(matching: .any)["toolbar.searchBox"].firstMatch
        rec("S54 検索ボックス", "有", "\(sb.exists)", sb.exists, shot: true)
        if sb.exists { sb.click(); app.typeText("foo"); usleep(300_000); editor.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8)).click(); sleep(1)
            rec("S54 打字后不按 Enter 直接点正文空白处", "光标在点的地方（文末 3 行），不搜索", "光标=\(rowCol) 复制=\(copied())", nil, shot: true) }
        // S60：先确认焦点在一览上
        launch(newHome: true); let w = openSettings("CommonSettings"); w.staticTexts["CommonSettingsPage_強調キーワード"].click(); usleep(500_000)
        let tb = w.tables.element(boundBy: w.tables.count - 1); func sel() -> [String] { tb.staticTexts.allElementsBoundByIndex.filter { $0.isSelected }.compactMap { $0.value as? String } }
        tb.staticTexts["#elif"].firstMatch.click(); usleep(400_000); _ = shot("s60b-1", w); let a = sel()
        key(XCUIKeyboardKey.downArrow.rawValue); usleep(300_000); key(XCUIKeyboardKey.downArrow.rawValue); usleep(400_000); _ = shot("s60b-2", w)
        rec("S60 点 #elif 后按 ↓↓（看 s60b 图）", "#elifndef", "\(a) → \(sel())", nil); app.terminate()
    }
}

extension R6UITests {
    /// S47：宏里关掉自己的窗口（启动时执行的话 App 会直接结束，所以注册后从菜单执行）
    func closeMacro(_ only: String, two: Bool) {
        area = "s21-关窗口的宏"
        let a = write("s7mc.txt", "body\n".data(using: .utf8)!)
        let list = [("wc", "Editor.WinClose(); Editor.InsText('A2'); Editor.Up(); Editor.InsText('A3');"), ("fc", "Editor.FileClose(); Editor.InsText('A4'); Editor.SelectAll(); Editor.Delete();"),
                    ("fco", "Editor.FileCloseOpen(); Editor.InsText('A5');"), ("ea", "Editor.ExitAll(); Editor.InsText('A6');"), ("ei", "for (var i=0;i<3;i++) { Editor.WinClose(); Editor.FileNew(); Editor.InsText('N'+i); }")]
        var ini = "[Common]\nnCaretType=0\n[Macro]\n"
        for (i, m) in list.enumerated() { let f = write("s7mc-\(m.0).js", Data(m.1.utf8)); ini += "Name[00\(i)]=\(m.0)\nFile[00\(i)]=\(f.path)\nReloadWhenExecute[00\(i)]=1\n" }
        let ok = importIni(ini)
        for m in list where m.0 == only {
            launch(["-SakuraUITestingOpenPath", a.path]); sleep(1); if two { key("n", .command); sleep(1); editor.typeText("W2") }
            let r = menu(["ツール", "登録済みマクロ", m.0]); sleep(3)
            let st = alive
            rec("S47 \(m.0)（\(two ? 2 : 1) 个窗口）", "不闪退", "导入=\(ok) 菜单=\(r) App在=\(st) 窗口=\(st ? titles : []) 提示=\(st ? (message() ?? "无") : "-")", nil, shot: st); app.terminate()
        }
    }
    // App 结束时测试会中断，所以一项一个测试；有没有闪退看崩溃报告
    func testT21a_fc1() { closeMacro("fc", two: false) }
    func testT21b_fco1() { closeMacro("fco", two: false) }
    func testT21c_ea1() { closeMacro("ea", two: false) }
    func testT21d_ei1() { closeMacro("ei", two: false) }
    func testT21e_wc2() { closeMacro("wc", two: true) }
    func testT21f_fc2() { closeMacro("fc", two: true) }
    func testT21g_fco2() { closeMacro("fco", two: true) }
    func testT21h_ea2() { closeMacro("ea", two: true) }
    func testT21i_ei2() { closeMacro("ei", two: true) }
}

extension R6UITests {
    /// S20（保存先を変えて）・S5（どの操作でファイルが空になるか）
    func testT22_NewFileAndReopen() {
        area = "s22-新文件"
        // 先按 README 准备 /private/tmp/s7new 文件夹。启动参数的文件沙盒里没有写入许可，存不下是已知的限制，只记录
        if FileManager.default.fileExists(atPath: "/private/tmp/s7new") {
            launch(["/private/tmp/s7new/created.txt"], newHome: true); sleep(1); editor.typeText("new text"); key("s", .command); sleep(2)
            rec("S20 /private/tmp 下的新文件：打字后 ⌘S", "有提示（沙盒的限制）或保存成功", "\(titles) 提示=\(message() ?? "无")", nil, shot: true); _ = clickButton(["OK"]); app.terminate()
        } else { app = XCUIApplication(); rec("S20 /private/tmp 下的新文件：打字后 ⌘S", "-", "跳过：没有准备 /private/tmp/s7new（见 README）", nil) }
        let c = write("s7perm3.txt", "content of file\nline 2\n".data(using: .utf8)!)
        func disk() -> String { "\((try? Data(contentsOf: c))?.count ?? -1) 字节" }
        launch(newHome: true); _ = openViaPanel(c); editor.click(); chmod(c.path, 0); _ = menu(["ファイル", "開き直す", "開き直す"]); sleep(2); chmod(c.path, 0o644)
        var log = ["開き直す后：磁盘=\(disk()) 正文=\(text.count) 字 标题=\(titles) 提示=\(message() ?? "无")"]; _ = screenShotCropped("s5-1", window.frame)
        editor.typeText("Q"); usleep(500_000); log.append("打 Q：磁盘=\(disk()) 正文=\(text) 标题=\(titles)"); _ = screenShotCropped("s5-2", window.frame)
        key("s", .command); sleep(2); log.append("⌘S：磁盘=\(disk()) 正文=\(text) 标题=\(titles) 提示=\(message() ?? "无")"); _ = screenShotCropped("s5-3", window.frame)
        rec("S5 读不了时開き直す → 打 Q → ⌘S", "磁盘上原来的 23 字节没丢", log.joined(separator: " ／ "), ((try? String(contentsOf: c, encoding: .utf8)) ?? "").contains("content of file")); app.terminate()
    }
}

extension R6UITests {
    /// S51（真的在上面插入）・S33（拖窗口下边）
    func testT23_BookmarkAndSplit() {
        area = "s23-书签与分割"
        launch(newHome: true); newDoc("a\nb\nc\nd\ne\nf"); goLine(3); _ = menu(["検索", "ブックマーク", "ブックマーク設定・解除"]); goLine(5); _ = menu(["検索", "ブックマーク", "ブックマーク設定・解除"])
        _ = menu(["検索", "ブックマーク", "ブックマークの一覧..."]); sleep(1)
        documentWindow("(無題)1").coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.9)).click(); usleep(300_000); goLine(1); editor.typeText("X\nY\n"); sleep(1); let t = text
        let tb = app.tables["IDC_LIST_FL_table"].firstMatch
        if tb.exists { tb.staticTexts.allElementsBoundByIndex.first?.rightClick(); usleep(500_000); let del = app.menuItems["ブックマーク削除(D)"].firstMatch; let e = del.exists; if e { del.click() } else { esc() }; sleep(1)
            let after = outlineState(); _ = screenShotCropped("s51b", window.frame)
            rec("S51 在第 1 行上面插入 2 行后，在一览里删第 1 个书签（c）", "只有 e（7 行目）的书签还在", "正文=\(t) 菜单=\(e) 后=\(after)", nil, shot: true) }
        app.terminate()
        launch(newHome: true); newDoc(Self.wide); _ = menu(["ウィンドウ", "上下に分割"]); sleep(1); let fr = window.frame
        let c = window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0)).withOffset(CGVector(dx: 0, dy: 1))	// 从上边拖（下边会拖到 Dock 的图标）
        c.click(forDuration: 0.4, thenDragTo: c.withOffset(CGVector(dx: 0, dy: fr.height * 0.65))); sleep(1)
        rec("S33 上下分割后把窗口缩矮", "两个窗格都能看到，或只剩有光标的那个", "\(fr.size) → \(window.frame.size) 窗格=\(app.textViews.matching(identifier: "editor").allElementsBoundByIndex.map { "\($0.frame)" })", nil, shot: true); app.terminate()
    }
}

extension R6UITests {
    /// S49：外面同时用 sample 看主线程在做什么
    func testT24_BigOutline() {
        area = "s24-大文件大纲"
        // S49
        var big = ""; for i in 0..<6000 { big += "class C\(i) {\npublic:\n\tvoid m\(i)() {\n\t}\n};\n" }
        let c = write("s7big.cpp", big.data(using: .utf8)!)
        _ = openPathLaunch(c); let t0 = Date()
        _ = menu(["検索", "アウトライン解析..."])
        // 出来窗口就停表：数 6000 行本身要十几秒（测试工具慢），不算进去
        let named = NSPredicate(format: "title CONTAINS 'メソッドツリー'")	// 浮着的面板在 dialogs 里，不在 windows 里
        let came = waitFor(timeout: 300) { self.app.dialogs.matching(named).firstMatch.exists || self.app.windows.matching(named).firstMatch.exists }; let t1 = Date(); let shown = came && outlineRows > 0
        rec("S49 6000 个类的アウトライン解析", "几秒内", "显示=\(shown) \(String(format: "%.1f", t1.timeIntervalSince(t0))) 秒 行=\(outlineRows)", shown && t1.timeIntervalSince(t0) < 15, shot: true)
        for n in ["すべて縮小", "すべて展開"] {
            let o = app.outlines.firstMatch; guard o.exists else { break }
            // 一覧の枠は 12,000 行の全部の高さ：割合で取ると画面の外になる（第 9 次まで Dock の上で右クリックしていた）→ 左上からの点数で
            o.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 80, dy: 40)).rightClick(); usleep(500_000)
            // 項目の名前は「すべて縮小(O)」「すべて展開(E)」。行を数えるだけで 10 秒かかる（テストの道具が遅い）ので、時間は次の問い合わせに答えるまでで量る
            let m = app.menuItems.matching(NSPredicate(format: "title BEGINSWITH %@", n)).firstMatch; let e = m.waitForExistence(timeout: 5)
            // 行がとても多いと m.click() は「メニューの項目が見つからない」で落ちる（XCTest の都合）→ 位置で押す
            let at = m.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5)); if e { at.hover(); usleep(300_000) }
            let s0 = Date(); if e { at.click(); _ = app.outlines.firstMatch.exists } else { esc() }; let s1 = Date(); usleep(500_000)
            let first = app.outlines.firstMatch.outlineRows.element(boundBy: 1).staticTexts.firstMatch, second = (first.value as? String) ?? ""	// 2 行め：縮小＝C1、展開＝m0
            rec("S49 \(n)", "几秒内。第 2 行：縮小＝C1、展開＝m0", "有菜单=\(e) \(String(format: "%.1f", s1.timeIntervalSince(s0))) 秒 第 2 行=\(second)", e && s1.timeIntervalSince(s0) < 20 && second.hasPrefix(n == "すべて縮小" ? "C1" : "m0"), shot: true)
        }
    }
}

extension R6UITests {
    /// S33：縦方向に最大化した状態で分割してから、元の大きさに戻す
    func testT25_SplitThenSmall() {
        area = "s25-分割后变小"
        launch(["-SX=800", "-SY=300"], newHome: true); newDoc(Self.wide); let f0 = window.frame
        let r = menu(["ウィンドウ", "縦方向に最大化"]); sleep(1); let f1 = window.frame; _ = menu(["ウィンドウ", "上下に分割"]); sleep(1)
        func panes() -> [String] { app.textViews.matching(identifier: "editor").allElementsBoundByIndex.map { "\(Int($0.frame.minY)):\(Int($0.frame.height))" } }
        let p1 = panes(); _ = menu(["ウィンドウ", "縦方向に最大化"]); sleep(1)
        rec("S33 纵向最大化后分割，再变回原来大小", "两个窗格都能看到，或只剩有光标的那个", "菜单=\(r) \(f0.size) → \(f1.size) 窗格=\(p1) → \(window.frame.size) 窗格=\(panes())", nil, shot: true); app.terminate()
    }
}

extension R6UITests {
    /// S62・S63・S64：履歴の管理
    func testT26_Favorite() {
        area = "s26-历史管理"
        launch(newHome: true)
        func open() -> XCUIElement { _ = menu(["設定", "履歴の管理..."]); sleep(1); let d = dlgEl("FavoriteDialog"); d.radioGroups["FavoriteDialog.tabs"].radioButtons.element(boundBy: 7).click(); usleep(500_000); return d }
        var d = open()
        for c in ["zeta", "alpha", "mid"] { d.buttons["IDC_BUTTON_ADD_FAVORITE"].click(); usleep(700_000); let i = dlgEl("InputDialog"); let f = i.textFields["IDC_EDIT_INPUT1"]; f.click(); f.typeText(c); i.buttons["IDOK"].click(); usleep(600_000) }
        func tb() -> XCUIElement { d.tables.allElementsBoundByIndex.first { $0.isHittable } ?? d.tables.firstMatch }
        func rows() -> [String] { tb().tableRows.allElementsBoundByIndex.map { r in "\(r.checkBoxes.firstMatch.exists ? String(describing: r.checkBoxes.firstMatch.value ?? "-") : "-"):" + r.staticTexts.allElementsBoundByIndex.compactMap { $0.value as? String }.joined(separator: "|") + (r.isSelected ? "*" : "") } }
        rec("S62 添加 3 个命令后", "-", "\(rows())", nil); _ = shot("s26-1", d)
        // S64：选中 3 项后右键
        let r = tb().tableRows
        r.element(boundBy: 0).staticTexts.firstMatch.click(); XCUIElement.perform(withKeyModifiers: .shift) { r.element(boundBy: 2).staticTexts.firstMatch.click() }; usleep(400_000); let sel0 = rows()
        r.element(boundBy: 1).staticTexts.firstMatch.rightClick(); usleep(600_000); let sel1 = rows()
        _ = screenShotCropped("s26-右键", app.windows.firstMatch.frame.insetBy(dx: -100, dy: -100)); esc(); usleep(300_000)
        rec("S64 选中 3 项后在第 2 项上右键", "3 项都还选着", "前=\(sel0) 右键后=\(sel1) 关菜单后=\(rows())", nil, shot: true); _ = shot("s26-2", d)
        // S63：按内容列排序后编辑第 1 行
        let heads = tb().buttons.allElementsBoundByIndex; heads.last?.click(); usleep(500_000); let s0 = rows()
        r.element(boundBy: 0).staticTexts.firstMatch.doubleClick(); usleep(700_000); let i = dlgEl("InputDialog"); let e = i.exists
        if e { let f = i.textFields["IDC_EDIT_INPUT1"]; f.click(); f.typeKey("a", modifierFlags: .command); f.typeText("nnn"); i.buttons["IDOK"].click(); usleep(600_000) }
        rec("S63 排序后编辑第 1 行（改成 nnn）", "nnn 被选中，只改了那一行", "列头=\(heads.count) 排序后=\(s0) 出=\(e) 改后=\(rows())", nil); _ = shot("s26-3", d)
        // S62：勾上后直接 ⌘Q
        let cb = tb().tableRows.element(boundBy: 0).checkBoxes.firstMatch; let has = cb.exists; if has { cb.click() } else { r.element(boundBy: 0).staticTexts.firstMatch.click(); key(" ") }; usleep(400_000); let before = rows()
        key("q", .command); _ = app.wait(for: .notRunning, timeout: 10); launch(); d = open()
        rec("S62 勾上お気に入り后直接 ⌘Q，再启动", "勾还在", "有勾选框=\(has) 退出前=\(before) 重启后=\(rows())", nil); _ = shot("s26-4", d); app.terminate()
    }

    /// S70：改掉正在使用的プロファイル的名字
    func testT27_ProfileRename() {
        area = "s27-改プロファイル名"
        launch(["-PROFMGR"], newHome: true, click: false); sleep(1); let m = dlgEl("ProfileManagerDialog")
        m.buttons["IDC_BUTTON_PROF_CREATE"].click(); usleep(700_000); var f = dlgEl("InputDialog").textFields["IDC_EDIT_INPUT1"]; f.click(); f.typeText("Team"); dlgEl("InputDialog").buttons["IDOK"].click(); sleep(1)
        m.staticTexts["Team"].firstMatch.click(); m.buttons["IDOK"].click(); _ = editor.waitForExistence(timeout: 10); sleep(1)
        // メニューにはないので、ヘルプ > コマンド一覧 > その他 等から
        _ = menu(["ヘルプ", "コマンド一覧"]); sleep(1); var o = false
        for g in ["設定系", "その他", "ウィンドウ系", "ファイル操作系"] where !o { let q = app.menuItems[g].firstMatch; if q.exists { q.hover(); usleep(600_000); let x = app.menuItems.matching(NSPredicate(format: "title CONTAINS 'プロファイルマネージャ'")).firstMatch; if x.exists && x.isHittable { x.click(); o = true } } }; sleep(1); let m2 = dlgEl("ProfileManagerDialog")
        rec("S70 使用中打开プロファイルマネージャ", "-", "菜单=\(o) 出=\(m2.exists) \(m2.exists ? controls(m2).map { "\($0.id)=\($0.value)" } : [])", nil, shot: true)
        if m2.exists { m2.staticTexts.matching(NSPredicate(format: "value BEGINSWITH 'Team'")).firstMatch.click(); usleep(300_000); let b = m2.buttons["IDC_BUTTON_PROF_RENAME"]; let en = b.exists && b.isEnabled
            if en { b.click(); usleep(700_000); f = dlgEl("InputDialog").textFields["IDC_EDIT_INPUT1"]; if f.exists { f.click(); f.typeKey("a", modifierFlags: .command); f.typeText("Team2"); dlgEl("InputDialog").buttons["IDOK"].click(); sleep(1) } }
            rec("S70 把使用中的 Team 改名 Team2", "不让改，或改了以后设置也写到新名字", "能按=\(en) 提示=\(message() ?? "无") home=\(home)", nil, shot: true); _ = shot("s27-改名后", m2) }
        for _ in 0..<2 { esc(); usleep(400_000) }
        app.terminate()
    }

    /// S82・S45・S81
    func testT28_PathNumberType() {
        area = "s28-路径・编号・类型"
        var u = Self.dir.appendingPathComponent("files"); for i in 0..<4 { u = u.appendingPathComponent(String(repeating: "あいうえおかきくけこ", count: 5) + "\(i)") }
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true); let f = u.appendingPathComponent("long.txt"); try? "long1\nlong2\nlong3\n".write(to: f, atomically: true, encoding: .utf8)
        // 启动参数打开的文件没有写入许可（沙盒），所以用「開く」打开
        launch(newHome: true); _ = openViaPanel(f); sleep(1); let t = text; goLine(3); editor.typeText("Z"); key("s", .command); sleep(2); let m = message() ?? "无"
        rec("S82 路径 \(f.path.utf16.count) 字的文件：打开、改、保存", "正常", "正文=\(t) 提示=\(m) 磁盘=\((try? String(contentsOf: f, encoding: .utf8)) ?? "?")", ((try? String(contentsOf: f, encoding: .utf8)) ?? "").contains("Z"), shot: true)
        quit(); launch(); rec("S82 重启后的最近的文件", "有 long.txt", "\(recentFiles())", recentFiles().contains { $0.contains("long.txt") }); app.terminate()
        // S45
        launch(newHome: true); for _ in 0..<3 { key("n", .command); usleep(700_000) }; let a = titles; key("w", .command); usleep(700_000); key("w", .command); sleep(1); let b = titles; for _ in 0..<2 { key("n", .command); usleep(700_000) }
        rec("S45 无题窗口：开 4 个、关 2 个、再开 2 个", "编号不重复", "\(a) → \(b) → \(titles)", Set(titles).count == titles.count); app.terminate()
        // S81
        let p = write("s7t81.txt", "int a; // c\n".data(using: .utf8)!), q = write("s7t81.html", "<b>x</b>\n".data(using: .utf8)!)
        launch(newHome: true); _ = openViaPanel(p); editor.click(); _ = menu(["設定", "タイプ別設定一覧..."]); sleep(1); let w = dlgEl("TypeListDialog"); w.tables.firstMatch.tableRows.element(boundBy: 2).doubleClick(); sleep(1)
        func typeName() -> String { _ = menu(["設定", "タイプ別設定..."]); sleep(1); let x = app.windows.allElementsBoundByIndex.first { $0.title.contains("タイプ別設定") }; let v = x.map { controls($0).prefix(3).map { "\($0.id)=\($0.value)" }.joined(separator: " ") } ?? "无"; esc(); usleep(500_000); return v }
        let n1 = typeName(); _ = menu(["ファイル", "閉じて開く..."]); sleep(1); app.typeKey("g", modifierFlags: [.command, .shift]); sleep(1); app.typeText(q.path + "\r"); sleep(1); app.typeKey(.return, modifierFlags: []); sleep(2)
        rec("S81 一時適用后在同一窗口打开 .html", "类型变成 HTML", "一時適用后=\(n1) 换文件后=\(titles) \(typeName())", nil, shot: true); app.terminate()
    }
}

extension R6UITests {
    /// S33：全屏时分割，退出全屏后窗口变小
    func testT29_SplitFullScreen() {
        area = "s29-全屏分割"
        launch(["-SX=800", "-SY=260"], newHome: true); newDoc(Self.wide); key("f", [.command, .control]); sleep(3); let f1 = window.frame; let b = app.descendants(matching: .any)["windowMenuBar"].descendants(matching: .any).matching(NSPredicate(format: "title BEGINSWITH 'ウィンドウ' OR label BEGINSWITH 'ウィンドウ'")).firstMatch	// 全画面ではメニューバーが隠れるので、窓口の中のメニューを使う
        let has = b.waitForExistence(timeout: 3); if has { b.click(); sleep(1); let x = app.menuItems.matching(NSPredicate(format: "title BEGINSWITH '上下に分割'")).allElementsBoundByIndex.first { $0.isHittable }; if let x { x.click() } else { esc() } }; sleep(1)
        func panes() -> [String] { app.textViews.matching(identifier: "editor").allElementsBoundByIndex.map { "\(Int($0.frame.minY)):\(Int($0.frame.height))" } }
        let p1 = panes(); app.textViews.matching(identifier: "editor").element(boundBy: 1).click(); key("f", [.command, .control]); sleep(3)
        let p2 = panes(); key("Q"); usleep(300_000)	// 入力先は今のまま（欄が隠れているとクリックできない）
        rec("S33 全屏时分割，退出全屏变成 260 高", "两个窗格都能看到，或只剩有光标的那个", "窗口内菜单=\(has) \(f1.size) 窗格=\(p1) → \(window.frame.size) 窗格=\(p2) 光标=\(rowCol) 打 Q 后正文有 Q=\(text.contains("Q"))", nil, shot: true); app.terminate()
    }
}

extension R6UITests {
    /// S70（正常退出，看设置写到哪里）：改掉正在使用的プロファイル的名字
    func testT30_ProfileRenameQuit() {
        area = "s30-改プロファイル名"
        launch(["-PROFMGR"], newHome: true, click: false); sleep(1); let m = dlgEl("ProfileManagerDialog")
        m.buttons["IDC_BUTTON_PROF_CREATE"].click(); usleep(700_000); var f = dlgEl("InputDialog").textFields["IDC_EDIT_INPUT1"]; f.click(); f.typeText("Team"); dlgEl("InputDialog").buttons["IDOK"].click(); sleep(1)
        m.staticTexts["Team"].firstMatch.click(); m.buttons["IDOK"].click(); _ = editor.waitForExistence(timeout: 10); sleep(1)
        // メニューにはないので、ヘルプ > コマンド一覧 > その他 等から
        _ = menu(["ヘルプ", "コマンド一覧"]); sleep(1); var o = false
        for g in ["設定系", "その他", "ウィンドウ系", "ファイル操作系"] where !o { let q = app.menuItems[g].firstMatch; if q.exists { q.hover(); usleep(600_000); let x = app.menuItems.matching(NSPredicate(format: "title CONTAINS 'プロファイルマネージャ'")).firstMatch; if x.exists && x.isHittable { x.click(); o = true } } }; sleep(1); let m2 = dlgEl("ProfileManagerDialog")
        rec("S70 使用中打开プロファイルマネージャ", "-", "菜单=\(o) 出=\(m2.exists) \(m2.exists ? controls(m2).map { "\($0.id)=\($0.value)" } : [])", nil, shot: true)
        if m2.exists { m2.staticTexts.matching(NSPredicate(format: "value BEGINSWITH 'Team'")).firstMatch.click(); usleep(300_000); let b = m2.buttons["IDC_BUTTON_PROF_RENAME"]; let en = b.exists && b.isEnabled
            if en { b.click(); usleep(700_000); f = dlgEl("InputDialog").textFields["IDC_EDIT_INPUT1"]; if f.exists { f.click(); f.typeKey("a", modifierFlags: .command); f.typeText("Team2"); dlgEl("InputDialog").buttons["IDOK"].click(); sleep(1) } }
            rec("S70 把使用中的 Team 改名 Team2", "不让改，或改了以后设置也写到新名字", "能按=\(en) 提示=\(message() ?? "无") home=\(home)", nil, shot: true); _ = shot("s30-改名后", m2) }
        m2.buttons["IDCANCEL"].click(); sleep(1); editor.click(); editor.typeText("x"); key("z", .command); quit()
        rec("S70 正常退出后（在外面看 \(home) 的文件夹）", "只有 Team2", "状态=\(app.state.rawValue)", nil)
        // S82 对照：短一点的路径
        var u = Self.dir.appendingPathComponent("files"); u = u.appendingPathComponent(String(repeating: "あいうえおかきくけこ", count: 5)); try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        for n in [259, 260, 261] { let f = u.appendingPathComponent(String(repeating: "n", count: max(1, n - u.path.utf16.count - 5)) + ".txt"); try? "long1\n".write(to: f, atomically: true, encoding: .utf8)
            launch(newHome: true); _ = openViaPanel(f); sleep(1); editor.typeText("Z"); key("s", .command); sleep(2)
            rec("S82 路径 \(f.path.utf16.count) 字：保存", "能保存", "提示=\(message() ?? "无")", ((try? String(contentsOf: f, encoding: .utf8)) ?? "").contains("Z")); app.terminate() }
    }
}

extension R6UITests {
    /// S92：窗口里的菜单栏：开 → Esc → 点下一个，隔一个就打不开？（内置全面重测的 wmenu01・03・05・07 没有菜单）
    func testT31_WindowMenuBarAgain() {
        area = "s31-窗口内菜单"
        launch(newHome: true); newDoc(Self.wide)
        let bar = app.descendants(matching: .any)["windowMenuBar"], names = ["ファイル(F)", "編集(E)", "変換(C)", "検索(S)", "ツール(T)", "設定(O)"]
        func item(_ n: String) -> XCUIElement { bar.children(matching: .any).matching(NSPredicate(format: "label == %@", n)).firstMatch }
        func open() -> Bool { let f = window.frame; return app.menus.allElementsBoundByIndex.contains { $0.isHittable && $0.frame.minY > f.minY + 30 && $0.frame.minY < f.minY + 120 } }
        func close() { for _ in 0..<3 where open() { esc(); usleep(400_000) } }
        var log: [String] = []
        for n in names { item(n).click(); usleep(900_000); let a = open(); esc(); usleep(700_000); let b = open(); log.append("\(n) 开=\(a) Esc 后=\(b)"); close(); usleep(500_000) }
        rec("S92 每个菜单：点一下 → Esc 一次（等 0.7 秒）", "每次都开，Esc 都关", "\(log)", nil)
        log = []
        for n in names { item(n).click(); usleep(900_000); let a = open(); log.append("\(n) 开=\(a)"); editor.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.8)).click(); usleep(900_000) }
        rec("S92 每个菜单：点一下 → 点编辑画面关掉", "每次都开", "\(log)", nil); close()
        // 开着的时候直接点别的标题（不按 Esc）
        item("ファイル(F)").click(); usleep(900_000); let a = open()
        item("編集(E)").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).click(); usleep(1_000_000); let b = open(); _ = screenShotCropped("s31-直接点編集", window.frame)
        rec("S92 ファイル 开着时直接点 編集", "編集 的菜单打开", "ファイル=\(a) 点 編集 后=\(b)", nil, shot: true); close(); app.terminate()
    }
}

extension R6UITests {
    /// S93：只有一个 OK 的消息框能不能用 Esc 关（原版 MessageBox 的 MB_OK：Esc 能关）
    func testT32_MessageEsc() {
        area = "s32-消息框Esc"
        launch(newHome: true); newDoc(Self.wide); var log: [String] = []
        for (n, k) in [("Esc", XCUIKeyboardKey.escape.rawValue), ("Return", XCUIKeyboardKey.return.rawValue), ("空格", " ")] {
            _ = menu(["編集", "移動", "次の関数リストマーク"]); sleep(1); let e = app.dialogs.firstMatch.exists, b = e ? app.dialogs.firstMatch.buttons.allElementsBoundByIndex.map(\.title) : []
            key(k); usleep(700_000); let after = app.dialogs.firstMatch.exists; log.append("\(n)：出=\(e) 按钮=\(b) 按后还在=\(after)")
            if after { key(XCUIKeyboardKey.return.rawValue); usleep(500_000) }
        }
        rec("S93 只有 OK 的消息框：Esc・Return・空格", "都能关掉", "\(log)", nil); app.terminate()
    }
}

extension R6UITests {
    /// 只处理留在屏幕上的「本地网络」提示（按「不允许」），不启动 App 的功能
    func testT33_DenyPrompt() { denyLocalNetworkPrompt(); area = "s33-系统提示"; launch(newHome: true); app.terminate() }
}

extension R6UITests {
    /// S68・S76・S43・S73・S46：最後の残り
    func testT34_Leftovers() {
        area = "s34-剩下的"
        func typeWin() -> XCUIElement { app.windows.matching(NSPredicate(format: "title BEGINSWITH 'タイプ別設定' AND NOT title CONTAINS '一覧'")).firstMatch }
        func typeName() -> String { typeWin().textFields.allElementsBoundByIndex.prefix(2).map { ($0.value as? String) ?? "" }.joined(separator: "/") }
        // S68：タイプ A の設定を開いたまま、タイプ B の文書で「タイプ別設定」
        let c = write("s7t34.cpp", "int a;\n".data(using: .utf8)!), h = write("s7t34.html", "<b>x</b>\n".data(using: .utf8)!)
        _ = openPathLaunch(c, []); _ = menu(["設定", "タイプ別設定..."]); sleep(1); let n1 = typeName()
        _ = openViaPanel(h); sleep(1); _ = menu(["設定", "タイプ別設定..."]); sleep(1)
        rec("S68 .cpp 的タイプ別設定开着时，在 .html 窗口再打开", "换成 HTML 的，或有提示", "前=\(n1) 后=\(typeName()) 窗口=\(titles)", nil, shot: true)
        // S76：タイプ別設定が開いたまま「すべて初期設定に戻す」を取り消す
        _ = menu(["設定", "共通設定..."]); sleep(1); let common = app.windows.matching(NSPredicate(format: "title == '共通設定'")).firstMatch
        let b = common.buttons.matching(NSPredicate(format: "title BEGINSWITH 'すべて初期設定に戻す'")).firstMatch
        if b.exists { b.click(); sleep(1); let al = app.dialogs.firstMatch.exists || app.sheets.firstMatch.exists; esc(); sleep(1)
            rec("S76 タイプ別設定开着时按「すべて初期設定に戻す」再取消", "两个设定窗口都还在、能用", "共通設定=\(common.exists) 确认框出过=\(al) タイプ別設定=\(typeWin().exists) 窗口=\(titles)", nil, shot: true)
        } else { rec("S76", "-", "找不到按钮 共通=\(common.exists)", nil, shot: true) }
        app.terminate()
        // S43：隠れたタブと比較（左右に並べて表示）
        let d1 = write("s7d1.txt", "a\nb\nc\nd\ne\n".data(using: .utf8)!), d2 = write("s7d2.txt", "a\nX\nc\n".data(using: .utf8)!)
        launch(["-SakuraUITestingSettings", "Common/bDispTabWnd=1;Common/bDispTabWndMultiWin=0"], newHome: true); _ = openViaPanel(d1); _ = openViaPanel(d2); sleep(1); goLine(3)
        let o = menu(["検索", "ファイル内容比較..."]); sleep(1); let dl = app.dialogs.firstMatch.exists ? app.dialogs.firstMatch : app.sheets.firstMatch
        let has = dl.exists; let cb = dl.checkBoxes.firstMatch; let info = has ? controls(dl).map { "\($0.id)=\($0.value)" } : []
        if has { if cb.exists, (cb.value as? Int) != 1 { cb.click() }; app.typeKey(.return, modifierFlags: []); sleep(2) }
        rec("S43 和隐藏标签里的文件比较（左右に並べて表示）", "两个窗口并排都看得见", "菜单=\(o) 框=\(has) \(info) 提示=\(message() ?? "无") 屏幕上的窗口=\(app.windows.allElementsBoundByIndex.map { "\($0.title) \($0.frame) 可点=\($0.isHittable)" })", nil, shot: true)
        _ = screenShotCropped("s34-并排", CGRect(x: 0, y: 30, width: 1680, height: 1000)); app.terminate()
        // S73（-GREPMODE -GOPT=U でフォルダーの許可を取り消す）はここでは見られない：起動の途中で許可のパネルが出ると、
        // XCUITest が App に繋がらない（「has not loaded accessibility」。第 7・8・9 次で毎回）。単体テスト FullRetest8SmallTests の D6 で見る
    }

    /// S46：マクロの FileSaveAs の確認を 60 秒以上放っておく
    func testT35_MacroSaveWait() {
        area = "s35-宏另存为等待"
        let a = write("s7t35.txt", "start\n".data(using: .utf8)!); let out = Self.dir.appendingPathComponent("files/s7t35-out.txt"); try? FileManager.default.removeItem(at: out)
        _ = openPathLaunch(a, autoMacro("Editor.InsText('\u{1F600}'); Editor.FileSaveAs('\(esc7(out.path))',1,0);")); sleep(3)
        let m1 = message() ?? "无"; let w1 = app.windows.count + app.dialogs.count + app.sheets.count; sleep(70)
        let m2 = message() ?? "无"; let w2 = app.windows.count + app.dialogs.count + app.sheets.count
        rec("S46 宏另存为 SJIS（有存不了的字），确认框放 70 秒", "确认框一直等着，不会再弹别的", "3 秒后：\(m1)（\(w1)）70 秒后：\(m2)（\(w2)）文件=\(FileManager.default.fileExists(atPath: out.path))", nil, shot: true); app.terminate()
    }
}

extension R6UITests {
    /// S82 の対照：同じ開き方（起動引数／開くパネル）で、パスの長さだけ変えて ⌘S
    func testT36_PathLengthControl() {
        area = "s36-路径长度对照"
        let base = Self.dir.appendingPathComponent("files")
        let long = base.appendingPathComponent(String(repeating: "あいうえおかきくけこ", count: 5)); try? FileManager.default.createDirectory(at: long, withIntermediateDirectories: true)
        func one(_ label: String, _ f: URL, panel: Bool) {
            try? "long1\n".write(to: f, atomically: true, encoding: .utf8)
            if panel { launch(newHome: true); _ = openViaPanel(f) } else { launch(["-SakuraUITestingOpenPath", f.path], newHome: true) }
            sleep(1); editor.typeText("Z"); key("s", .command); sleep(2)
            rec("S82 \(label) 路径 \(f.path.utf16.count) 字 \(panel ? "开くパネル" : "启动参数")", "能保存", "提示=\(message() ?? "无")", panel ? ((try? String(contentsOf: f, encoding: .utf8)) ?? "").contains("Z") : nil); app.terminate()	// 启动参数的没有写入许可，只记录
        }
        one("短", base.appendingPathComponent("s7t36.txt"), panel: false)
        one("短", base.appendingPathComponent("s7t36p.txt"), panel: true)
        for n in [200, 240, 255, 258] { one("长", long.appendingPathComponent(String(repeating: "n", count: max(1, n - long.path.utf16.count - 5)) + ".txt"), panel: false) }
        for n in [258, 259, 260, 300] { one("长", long.appendingPathComponent(String(repeating: "p", count: max(1, n - long.path.utf16.count - 5)) + ".txt"), panel: true) }
    }
}
