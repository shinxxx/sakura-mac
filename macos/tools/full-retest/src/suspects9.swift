// ===== 第 9 次全面测试：可疑清单（run14/suspects.md 的 S286〜）の実測 =====
extension R6UITests {
    private func box9(_ r: CGRect) -> String { "\(Int(r.minX)),\(Int(r.minY)) \(Int(r.width))×\(Int(r.height))" }
    private func fullScreen9() { key("f", [.command, .control]); sleep(3) }
    private func editorWindows9() -> [XCUIElement] { app.windows.allElementsBoundByIndex.filter { $0.textViews["editor"].exists } }

    /// S333：フルスクリーンのまま終了する・新しい窓口を開く → 次の窓口の大きさと位置（「ウィンドウの大きさ・位置」の継承）
    func testU79_SizeAfterFullScreen() {
        area = "u79-フルスクリーンと窓口の大きさ"
        for (name, setting) in [("初期値（大きさだけ継承）", ""), ("大きさも位置も継承", "Common/bSaveWindowSize=1;Common/nSaveWindowPos=1")] {
            let extra = setting.isEmpty ? [] : ["-SakuraUITestingSettings", setting]
            launch(extra, newHome: true); editor.click(); let normal = window.frame
            quit(); sleep(1); launch(extra); let again = window.frame	// 対照：ふつうに終了したとき
            rec("\(name)：ふつうに終了して開き直す（対照）", "同じ大きさ", "\(box9(normal)) → \(box9(again))", abs(again.width - normal.width) < 2 && abs(again.height - normal.height) < 2)
            fullScreen9(); let full = window.frame; quit(); sleep(1)
            launch(extra); let after = window.frame
            rec("S333 \(name)：フルスクリーンのまま ⌘Q して開き直す", "フルスクリーンにする前の大きさ", "前 \(box9(normal))、フルスクリーン \(box9(full))、開き直した窓口 \(box9(after))", abs(after.width - normal.width) < 2 && abs(after.height - normal.height) < 2, shot: true)
            app.terminate()
            launch(extra, newHome: true); editor.click(); let before = window.frame; fullScreen9(); key("n", .command); sleep(3); fullScreen9(); sleep(1)
            let sizes = editorWindows9().map { box9($0.frame) }
            rec("S333 \(name)：フルスクリーンで ⌘N → フルスクリーンをやめる", "どの窓口もふつうの大きさ", "前 \(box9(before))、窓口 \(sizes)", !editorWindows9().contains { $0.frame.width > before.width + 100 }, shot: true)
            key("n", .command); sleep(2); let next = window.frame
            rec("S333 \(name)：そのあと ⌘N", "ふつうの大きさ", "\(box9(next))", next.width < before.width + 100, shot: true); app.terminate()
        }
    }

    /// S334：タブをまとめて表示しているときにフルスクリーン → タブを切り替える → フルスクリーンをやめる：もとの大きさに戻るか
    func testU80_GroupedTabsFullScreen() {
        area = "u80-まとめたタブとフルスクリーン"
        let a = write("u80-a.txt", Data("AAA\n".utf8)), b = write("u80-b.txt", Data("BBB\n".utf8))
        launch(["-SakuraUITestingSettings", Self.tabs8], newHome: true); _ = openViaPanel(a); _ = openViaPanel(b); editor.click(); let normal = window.frame
        var log: [String] = ["はじめ \(titles) \(box9(normal))"]
        fullScreen9(); let full = window.frame; log.append("フルスクリーン \(titles) \(box9(full))"); _ = screenShotCropped("u80-1-FULLSCREEN", full)
        for k in 1...3 { key(XCUIKeyboardKey.tab.rawValue, .control); sleep(2); log.append("⌃Tab \(k)：\(titles) \(editorWindows9().map { box9($0.frame) })"); _ = screenShotCropped("u80-2-\(k)-FULLSCREEN", full) }
        // いま手前にあるのがフルスクリーンなら抜ける。もう一方のタブも見て、両方ともふつうの大きさになったか
        if window.frame.width > normal.width + 100 { fullScreen9() }; log.append("⌃⌘F：\(titles) \(editorWindows9().map { box9($0.frame) })")
        key(XCUIKeyboardKey.tab.rawValue, .control); sleep(2); let one = window.frame; log.append("⌃Tab：\(titles) \(box9(one))")
        if window.frame.width > normal.width + 100 { fullScreen9() }; let two = window.frame; log.append("最後：\(titles) \(box9(two))")
        rec("S334 まとめたタブでフルスクリーン → タブの切り替え → フルスクリーンをやめる", "もとの大きさ（\(box9(normal))）に戻る", log.joined(separator: "；"), abs(two.width - normal.width) < 4 && abs(two.height - normal.height) < 4, shot: true)
        for _ in 0..<2 { key(XCUIKeyboardKey.tab.rawValue, .control); sleep(1); log.append(box9(window.frame)) }
        rec("S334 そのあと 2 回 ⌃Tab", "2 つとも同じ大きさ", log.suffix(2).joined(separator: " → "), log.suffix(2).first == log.last, shot: true); app.terminate()
    }

    /// S324：フルスクリーンの窓口から「ファイル内容比較」の「左右に並べて表示」
    func testU81_CompareInFullScreen() {
        area = "u81-フルスクリーンで比較"
        let a = write("u81-a.txt", Data("one\ntwo\nthree\n".utf8)), b = write("u81-b.txt", Data("one\n2\nthree\n".utf8))
        launch(newHome: true); _ = openViaPanel(a); _ = openViaPanel(b); editor.click(); let normal = editorWindows9().map { box9($0.frame) }
        fullScreen9(); let full = window.frame; _ = screenShotCropped("u81-1-FULLSCREEN", full)
        let opened = barMenu(["検索", "ファイル内容比較..."]); sleep(2); let tile = app.checkBoxes["IDC_CHECK_TILE_H"].firstMatch, shown = tile.exists
        if shown { toggle(tile, to: true); app.buttons["IDOK"].firstMatch.click(); sleep(3) }
        _ = screenShotCropped("u81-2-FULLSCREEN", full); let said = message() ?? "なし"; dismiss8(); sleep(2)
        let after = editorWindows9().map { "\($0.title) \(box9($0.frame))" }; _ = screenShotCropped("u81-3-FULLSCREEN", full)
        rec("S324 フルスクリーンで「ファイル内容比較」＋「左右に並べて表示」", "画面が欠けない（フルスクリーンのまま、またはふつうの窓口で並ぶ）", "メニュー \(opened)、ダイアログ \(shown)、はじめ \(normal)、フルスクリーン \(box9(full))、知らせ \(said)、比べた後 \(after)", shown ? nil : false)
        editor.click(); editor.typeText("x"); usleep(500_000); let typed = text.hasPrefix("x") || text.contains("x")
        rec("S324 比べた後に打つ", "打てる", "打てた \(typed) 窓口 \(editorWindows9().map { box9($0.frame) })", typed); key("z", .command)
        fullScreen9(); sleep(1); let end = editorWindows9().map { "\($0.title) \(box9($0.frame))" }
        rec("S324 ⌃⌘F", "ふつうの窓口に戻る", "\(end)", nil, shot: true); _ = screenShotCropped("u81-4-FULLSCREEN", full); app.terminate()
    }

    /// S339：「すべて置換」に時間がかかって「置換中」が出たあと、入力先はどこか（置換ダイアログを開いたままにする設定）
    func testU82_FocusAfterReplaceAll() {
        area = "u82-すべて置換のあとの入力先"
        for (name, lines) in [("すぐ終わる", 20), ("時間がかかる", 3_000_000)] {
            let f = write("u82-\(lines).txt", Data(String(repeating: "abc def abc\n", count: lines).utf8))
            launch(["-SakuraUITestingSettings", "Common/bAutoCloseDlgReplace=0"], newHome: true); _ = openViaPanel(f); editor.click(); sleep(1); key("r", .command)
            let field = app.comboBoxes["replaceText"].firstMatch; guard field.waitForExistence(timeout: 5) else { rec("置換ダイアログ", "出る", "出ない", false); app.terminate(); continue }
            setCombo(field, "abc"); let to = app.comboBoxes["replaceText2"].firstMatch; if to.exists { setCombo(to, "xyz") }
            let done = app.staticTexts.matching(NSPredicate(format: "value CONTAINS '置換しました'")).firstMatch, stop = app.buttons["IDCANCEL"].firstMatch
            app.buttons["replaceAll"].firstMatch.click(); var panel = false
            _ = waitFor(timeout: 60) { if !panel, stop.exists { panel = true }; return done.exists }
            let said = done.exists ? (done.value as? String ?? "") : "なし"; _ = clickButton(["OK"]); sleep(1); let stays = field.exists
            let before = stays ? (field.value as? String ?? "") : "-", caret = rowCol; app.typeText("Q"); usleep(600_000); let moved = rowCol
            let after = field.exists ? (field.value as? String ?? "") : "-", other = to.exists ? (to.value as? String ?? "") : "-", inText = caret != moved	// 300 万行の中身は読まない：カーソルが動いたら文書に入った（CI の macOS 26 では 3000000 行目に入っていたのに、頭の 40 字だけ見て気づかなかった）
            rec("S339 すべて置換（\(name)、\(lines) 行）のあとに Q を打つ", "置換ダイアログに入る（すぐ終わるときと同じ）", "「置換中」が見えた \(panel)、知らせ「\(said)」、ダイアログが残る \(stays)、検索の欄「\(before)」→「\(after)」、置換後の欄「\(other)」、カーソル \(caret) → \(moved)、本文に入った \(inText)", !inText && (after + other).contains("Q"), shot: true)
            app.terminate(); try? FileManager.default.removeItem(at: f)
        }
    }

    /// S327・S315：設定の一覧・プロファイルマネージャの一覧の、下の空いた所を押す
    func testU83_ClickEmptyArea() {
        area = "u83-一覧の空いた所"
        launch(newHome: true); key(",", .command); sleep(2)
        let list = app.tables["CommonSettingsPages"].firstMatch; guard list.exists else { rec("共通設定の一覧", "ある", "ない", false); app.terminate(); return }
        func picked() -> [String] { list.tableRows.allElementsBoundByIndex.enumerated().filter { $0.element.isSelected }.map { "\($0.offset)" } }
        let p0 = picked(), rows = list.tableRows.count, last = list.tableRows.element(boundBy: max(0, rows - 1)).frame, frame = app.scrollViews.containing(.table, identifier: "CommonSettingsPages").firstMatch.frame
        let point = CGPoint(x: frame.midX, y: min(frame.maxY - 8, last.maxY + 30))
        window.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: point.x - window.frame.minX, dy: point.y - window.frame.minY)).click(); usleep(700_000); let p1 = picked()
        rec("S327 共通設定の左の一覧の下の空いた所を押す", "選んでいるページの印は残る（原版はタブなので、いつもどれかが選ばれている）", "行 \(rows)、いちばん下 \(Int(last.maxY))、押した所 \(Int(point.y))（一覧の下の端 \(Int(frame.maxY))）、選んだ行 \(p0) → \(p1)", p1 == p0, shot: true)
        app.terminate()
        launch(["-PROFMGR"], newHome: true, click: false); sleep(1); let m = dlgEl("ProfileManagerDialog"); guard m.exists else { rec("プロファイルマネージャ", "出る", "出ない \(titles)", false); app.terminate(); return }
        let t = m.tables.firstMatch, n = t.tableRows.count, tf = t.frame, end = t.tableRows.element(boundBy: max(0, n - 1)).frame.maxY
        func state() -> String { m.buttons.allElementsBoundByIndex.map { "\($0.title)\($0.isEnabled ? "○" : "×")" }.joined(separator: " ") }
        let s0 = state(), sel0 = t.tableRows.allElementsBoundByIndex.map(\.isSelected)
        m.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: tf.midX - m.frame.minX, dy: min(tf.maxY - 6, end + 25) - m.frame.minY)).click(); usleep(700_000)
        let s1 = state(), sel1 = t.tableRows.allElementsBoundByIndex.map(\.isSelected)
        rec("S315 プロファイルマネージャの一覧の空いた所を押す", "選択が残るか、選択がないときのボタンは押せない", "選択 \(sel0) → \(sel1)、ボタン \(s0) → \(s1)", sel1.contains(true) || !(s1.contains("削除○") || s1.contains("変更○")), shot: true)
        for b in ["削除", "名前変更", "デフォルト設定"] where alive && !sel1.contains(true) {
            guard let e = m.buttons.allElementsBoundByIndex.first(where: { $0.title.contains(b) }), e.isEnabled else { continue }
            e.click(); sleep(1); rec("S315 選択なしで「\(b)」", "何もしない・落ちない", "動いている \(alive)、知らせ \(alive ? message() ?? "なし" : "-")、行 \(alive ? t.tableRows.count : -1)", alive ? nil : false, shot: true); if alive, message() != nil { _ = clickButton(["キャンセル", "いいえ", "OK"]) }
        }
        if alive { app.terminate() }
    }

    /// S292：最後のタブで ⌘W →「キャンセル」のあと、赤いボタンで閉じる（(無題)を残すのは「閉じる」のときだけのはず）
    func testU84_RedButtonAfterCanceledClose() {
        area = "u84-取り消した後の赤いボタン"
        for (name, cancelFirst) in [("対照：⌘W を押していない", false), ("⌘W →キャンセルのあと", true)] {
            launch(["-SakuraUITestingSettings", Self.tabs8 + ";Common/bTab_RetainEmptyWin=1"], newHome: true); let f = write("u84.txt", Data("abc\n".utf8)); _ = openViaPanel(f); editor.click(); editor.typeText("x"); let t0 = titles
            if cancelFirst { key("w", .command); _ = waitFor(timeout: 4) { self.message() != nil || self.app.sheets.count > 0 || self.app.dialogs.count > 0 }; _ = shot("u84-確認"); if !clickButton(["キャンセル"]) { esc() }; sleep(1) }
            let red = window.buttons[XCUIIdentifierCloseWindow].firstMatch, had = red.exists; if had { red.click() }; sleep(1)
            let asked = waitFor(timeout: 3) { self.message() != nil || self.app.sheets.count > 0 || self.app.dialogs.count > 0 }; if asked { if !clickButton(["保存しない", "いいえ", "いいえ(N)", "変更内容を破棄"]) { key("d", .command) } }
            let ended = app.wait(for: .notRunning, timeout: 5)
            rec("S292 \(name)：赤いボタンで閉じて「保存しない」", "App が終わる（窓口が残らない）", "はじめ \(t0)、赤いボタン \(had)、確認 \(asked)、終わった \(ended)、残った窓口 \(ended ? [] : titles)", ended, shot: !ended); if !ended { app.terminate() }
        }
    }
}

// ===== S357：macOS のアクセシビリティの自動検査（XCUIApplication.performAccessibilityAudit）=====
extension R6UITests {
    /// 編集画面（ツールバー・タブバー・アウトライン）・対話框・印刷プレビュー・設定の全部のページにかける。指摘は files/audit.tsv に全部書く
    func testU85_AccessibilityAudit() {
        guard #available(macOS 14.0, *) else { return }
        area = "u85-アクセシビリティ検査"
        let out = Self.shotDir.deletingLastPathComponent().appendingPathComponent("audit.tsv"); try? Data("画面\t種類\t指摘\t部品\t詳しく\n".utf8).write(to: out)
        let kinds: [(String, XCUIAccessibilityAuditType)] = [("名前がない", .sufficientElementDescription), ("押せる所", .hitRegion), ("見つからない部品", .elementDetection), ("色の差", .contrast), ("動作", .action), ("親子", .parentChild)]
        func audit(_ name: String) {
            var lines = "", counts: [String] = []
            for (kind, type) in kinds {
                var n = 0
                do {
                    try app.performAccessibilityAudit(for: type) { issue in
                        n += 1
                        if n <= 40 {
                            let e = issue.element.flatMap { $0.exists ? $0 : nil }
                            let part = e.map { "\($0.elementType.rawValue) \($0.identifier) 「\($0.label)」 \(self.box9($0.frame))" } ?? "-"
                            lines += [name, kind, issue.compactDescription, part, issue.detailedDescription].map { $0.replacingOccurrences(of: "\n", with: " ").replacingOccurrences(of: "\t", with: " ") }.joined(separator: "\t") + "\n"
                        }
                        return true	// テストの失敗にしない
                    }
                } catch { lines += "\(name)\t\(kind)\tエラー\t-\t\(error.localizedDescription)\n".replacingOccurrences(of: "\n\n", with: "\n") }
                if n > 0 { counts.append("\(kind) \(n)") }
            }
            if let h = try? FileHandle(forWritingTo: out) { h.seekToEndOfFile(); h.write(Data(lines.utf8)); try? h.close() }
            rec("S357 \(name)", "指摘なし", counts.isEmpty ? "なし" : counts.joined(separator: "・"), counts.isEmpty ? true : nil)
        }
        launch(["-SakuraUITestingSettings", Self.tabs8 + ";Common/bDispTOOLBAR=1;Common/bDispFUNCKEYWND=1"], newHome: true); openFixture(); audit("編集画面")
        for (name, path) in [("検索", ["検索", "検索..."]), ("置換", ["検索", "置換..."]), ("Grep", ["検索", "Grep..."]), ("Grep置換", ["検索", "Grep置換..."]), ("指定行へジャンプ", ["検索", "指定行へジャンプ..."]), ("アウトライン解析", ["検索", "アウトライン解析..."]),
                             ("ファイル内容比較", ["検索", "ファイル内容比較..."]), ("ブックマークの一覧", ["検索", "ブックマーク", "ブックマークの一覧..."]), ("印刷ページ設定", ["ファイル", "印刷ページ設定..."]), ("ファイルのプロパティ", ["ファイル", "ファイルのプロパティ"]),
                             ("コントロールコード入力", ["編集", "挿入", "コントロールコード入力..."]), ("ウィンドウ一覧", ["ウィンドウ", "ウィンドウ一覧表示..."]), ("履歴の管理", ["設定", "履歴の管理..."]), ("文字コードセット指定", ["設定", "文字コードセット指定..."]),
                             ("タイプ別設定一覧", ["設定", "タイプ別設定一覧..."]), ("ヘルプ", ["ヘルプ", "ヘルプ目次"]), ("バージョン情報", ["ヘルプ", "バージョン情報"]), ("印刷プレビュー", ["ファイル", "印刷プレビュー"])] {
            guard menu(path) else { rec("S357 \(name)", "開く", "メニューが見つからない", nil); continue }
            sleep(1); audit(name); esc(); usleep(500_000); if name == "ヘルプ" { closeHelp() }; dismiss8()
            if !alive { rec("S357 \(name)", "落ちない", "終わった", false); launch(); openFixture() }
        }
        for (kind, prefix, cancel) in [("CommonSettings", "CommonSettingsPage_", "CommonSettingsCancel"), ("TypeSettings", "TypeSettingsPage_", "TypeSettingsCancel")] {
            let w = openSettings(kind); for p in pages(w, prefix) { w.staticTexts[prefix + p].click(); usleep(500_000); audit("\(kind) \(p)") }
            let b = w.buttons[cancel]; if b.exists { b.click() } else { esc() }; usleep(500_000)
        }
        app.terminate()
    }
}

// ===== S360：選択中に「絵文字と記号」を開いて、選ばずにほかの所を押す =====
extension R6UITests {
    /// 開いている間 macOS は選択文字を消す（Esc で戻る）。Esc 以外の閉じ方でも元の所に戻るか。絵文字は選ばない（よく使う絵文字の一覧を変えないため）
    func testU86_EmojiPanelClosedOtherWays() {
        area = "u86-絵文字と記号"
        let original = "apple banana cherry\nsecond line here\nthird line\n"
        for way in ["Esc", "3 行目を押す", "選択文字の上を押す", "タイトルバーを押す", "z を打って Esc", "z を打って 3 行目を押す", "⌘S", "⌘S のあと Esc", "⌘S のあと Return", "⌘W →「保存」"] {
            let f = write("u86.txt", Data(original.utf8)); launch(newHome: true); _ = openViaPanel(f); editor.click(); key(XCUIKeyboardKey.upArrow.rawValue, .command)
            for _ in 0..<6 { key(XCUIKeyboardKey.rightArrow.rawValue) }; for _ in 0..<6 { key(XCUIKeyboardKey.rightArrow.rawValue, .shift) }
            let t0 = text, rc0 = rowCol; _ = menu(["編集", "絵文字と記号"]); sleep(2); let open = text; _ = screenShotCropped("u86-\(way)-PANEL", window.frame.insetBy(dx: -60, dy: -60))
            func press(_ x: CGFloat, _ y: CGFloat) { editor.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x, dy: y)).click() }
            if way.hasPrefix("z") { app.typeText("z"); sleep(1) }
            if way.hasPrefix("⌘W") {	// 閉じるときに「保存」を選ぶ：窓口が閉じるので ⌘Z では戻せない
                key("w", .command); sleep(1); let asked = clickButton(["保存"]); sleep(2)
                let saved = (try? String(contentsOf: f, encoding: .utf8)) ?? "読めない"
                rec("S360 選択して「絵文字と記号」→ \(way)", "選んでいた banana がファイルに残る", "開いている間「\(String(open.prefix(45)))」、保存するか聞かれた \(asked)、ファイル「\(String(saved.prefix(45)))」", saved == original); app.terminate(); continue
            }
            if way.hasPrefix("⌘S") {	// 保存しても macOS の小さな一覧は開いたまま。そのあと閉じても・選んでも、保存した言葉が消えないか
                key("s", .command); sleep(1); _ = screenShotCropped("u86-\(way)-⌘Sの直後-PANEL", window.frame.insetBy(dx: -60, dy: -60)); if way.hasSuffix("Return") { key(XCUIKeyboardKey.return.rawValue) }
            } else if way.hasSuffix("Esc") { esc() } else if way.hasSuffix("3 行目を押す") { press(70, 40) } else if way.hasPrefix("選択文字") { press(70, 8) } else if way.hasPrefix("タイトル") {
                window.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0)).withOffset(CGVector(dx: 0, dy: 10)).click() }
            sleep(1); let t1 = text, rc1 = rowCol; if way != "⌘S" { esc(); usleep(500_000) }; let t2 = text
            let saved = (try? String(contentsOf: f, encoding: .utf8)) ?? "読めない"; var undone: [String] = []
            for _ in 0..<3 where alive && text != original { key("z", .command); usleep(400_000); undone.append(String(text.prefix(40))) }
            rec("S360 選択して「絵文字と記号」→ \(way)", "選んでいた banana が元の所に残る", "はじめ \(rc0)「\(String(t0.prefix(20)))」、開いている間「\(String(open.prefix(45)))」、閉じたあと \(rc1)「\(String(t1.prefix(50)))」、もう一度 Esc「\(String(t2.prefix(50)))」、ファイル「\(String(saved.prefix(45)))」、⌘Z \(undone)",
                t2 == original && saved == original, shot: true); app.terminate()
        }
    }

    /// S364：ヘルプの「キーワード」で、説明が 2 つある語を「表示」→ どちらかを選ぶメニューが、押した所の近くに出るか
    func testU87_HelpTopicMenuPlace() {
        area = "u87-ヘルプの説明の選択"
        for word in ["Grep", "ExpandParameter"] {
            launch(newHome: true); _ = menu(["ヘルプ", "ヘルプキーワード検索"]); let h = app.windows["HelpWindow"].firstMatch
            guard h.waitForExistence(timeout: 10) else { rec("S364 \(word)", "ヘルプが開く", "開かない", false); app.terminate(); continue }
            let field = h.descendants(matching: .any).matching(identifier: "HelpIndexField").firstMatch; guard field.waitForExistence(timeout: 5) else { rec("S364 \(word)", "キーワードのタブ", "ない", false); app.terminate(); continue }
            field.click(); field.typeText(word); usleep(700_000); _ = shot("u87-\(word)-選んだ所", h); h.buttons["HelpIndexDisplay"].click(); usleep(900_000)
            // 1 つずつ見ると、ヘルプの一覧（907 語）のせいでとても遅い：名前で 1 回だけ探す
            let item = app.menuItems.matching(NSPredicate(format: "title == %@", "S_" + word)).firstMatch, out = item.waitForExistence(timeout: 20), frame = out ? item.frame : .zero, help = h.frame
            _ = screenShotCropped("u87-\(word)-メニュー-PANEL", CGRect(x: max(0, help.minX - 20), y: 0, width: help.width + 40, height: help.maxY))
            rec("S364 \(word) →「表示」", "選ぶためのメニューが、キーワードの一覧の近くに出る", "メニュー \(out)、位置 \(Int(frame.minX)),\(Int(frame.minY)) 大きさ \(Int(frame.width))×\(Int(frame.height))、ヘルプの窓口 \(Int(help.minX)),\(Int(help.minY))〜\(Int(help.maxX)),\(Int(help.maxY))", out && help.intersects(frame))
            esc(); usleep(400_000); app.terminate()
        }
    }

    /// S367：「タイプ別設定 > キーワードヘルプ」で辞書を削除して OK → もう一度開くと、削除した辞書が戻っている（原版は消える）
    func testU88_DeletedDictionaryComesBack() {
        area = "u88-辞書の削除"; launch(newHome: true); editor.click()
        func list(_ w: XCUIElement) -> XCUIElement { w.tables["IDC_LIST_KEYHELP_table"].firstMatch }	// 最初の一覧はページの一覧なので、名前で選ぶ
        func names(_ w: XCUIElement) -> [String] { list(w).tableRows.allElementsBoundByIndex.map { $0.staticTexts.firstMatch.value as? String ?? "?" } }
        var w = page8("TypeSettings", "キーワードヘルプ"), notes = [put8(w, "IDC_CHECK_KEYHELP", "on")]
        for n in 1...2 { let f = write("dic\(n).khp", Data("word\(n) /// meaning \(n)\n".utf8)); notes.append(put8(w, "IDC_EDIT_KEYHELP", f.path)); notes.append("追加 \(btn8(w, "IDC_BUTTON_KEYHELP_INS"))") }
        let added = names(w); w.buttons["TypeSettingsOK"].click(); sleep(1)
        w = page8("TypeSettings", "キーワードヘルプ"); let opened = names(w); let row = list(w).tableRows.element(boundBy: 0).frame, seen = list(w).frame	// 行は見えている幅より広いので、見えている所を座標で押す
        w.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: seen.minX + 30 - w.frame.minX, dy: row.midY - w.frame.minY)).click(); usleep(400_000); notes.append("削除 \(btn8(w, "IDC_BUTTON_KEYHELP_DEL"))")
        let deleted = names(w); _ = shot("u88-1-削除してOKを押す前", w); w.buttons["TypeSettingsOK"].click(); sleep(1)
        w = page8("TypeSettings", "キーワードヘルプ"); let again = names(w); _ = shot("u88-2-もう一度開いた", w); esc(); usleep(400_000)
        rec("S367 辞書を 1 つ削除して OK → もう一度開く", "残した 1 つだけ（原版は消える）", "登録 \(added)、開き直し \(opened)、削除のあと \(deleted)、もう一度開くと \(again)　\(notes)", deleted.count == 1 && again == deleted)
        quit(); launch(newHome: false); editor.click(); w = page8("TypeSettings", "キーワードヘルプ"); let restarted = names(w); _ = shot("u88-3-再起動のあと", w); esc(); usleep(400_000)
        rec("S367 App を終えて、もう一度起動", "残した 1 つだけ", "\(restarted)", restarted == deleted); app.terminate()
    }

    /// どのテストも使っていなかったマウスの操作（uncovered.py で調べた）：ミニマップの上で止める・補完の一覧をダブルクリック・ファイルツリー設定の「▼」「...」
    func testU89_MouseOnlyParts() {
        area = "u89-マウスだけの操作"
        let f = write("u89.txt", Data((1...300).map { "line \($0) alpha" }.joined(separator: "\n").utf8)); launch(newHome: true); _ = openViaPanel(f); editor.click()
        _ = menu(["設定", "ミニマップを表示"]); sleep(1); let m = app.scrollViews["miniMap"].firstMatch, tip = app.staticTexts["keywordTip"].firstMatch
        if m.waitForExistence(timeout: 3) {
            func at(_ dy: CGFloat) -> XCUICoordinate { m.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0)).withOffset(CGVector(dx: 0, dy: dy)) }
            at(60).hover(); usleep(900_000); let one = tip.exists ? tip.value as? String ?? tip.label : "出ない"; _ = shot("u89-ミニマップの説明"); at(160).hover(); usleep(900_000); let two = tip.exists ? tip.value as? String ?? tip.label : "出ない"
            editor.hover(); usleep(700_000); let gone = !tip.exists; let n = one.split(separator: "\n").count
            rec("ミニマップの上でマウスを止める", "その行から 4 行の説明が出る。動かすと変わり、離れると消える", "1 か所目 \(one.debugDescription)、2 か所目 \(two.debugDescription)、離れて消えた \(gone)", n == 4 && one != two && two != "出ない" && gone)
        } else { rec("ミニマップ", "出る", "出ない", false) }
        app.terminate(); launch(newHome: true); newDoc("apple application apply\nline2\nap"); _ = menu(["ツール", "入力補完"]); sleep(1); let h = app.tables["hokanList"].firstMatch
        if h.exists { let words = h.tableRows.allElementsBoundByIndex.map { $0.staticTexts.firstMatch.value as? String ?? "?" }; h.tableRows.element(boundBy: 1).click(); usleep(500_000); let still = h.exists, t1 = text; if still { h.tableRows.element(boundBy: 2).doubleClick(); usleep(500_000) }; let last = text.components(separatedBy: "\n").last ?? ""
            rec("補完の一覧：1 回押すと選ぶだけ、ダブルクリックで入る", "3 番目の語が入って一覧が閉じる", "候補 \(words)、1 回押した後 出たまま \(still) 本文同じ \(t1.hasSuffix("\nap"))、最後の行「\(last)」、閉じた \(!h.exists)", words.count > 2 && still && t1.hasSuffix("\nap") && last == words[2] && !h.exists, shot: true)
        } else { rec("補完の一覧", "出る", "出ない", false) }
        app.terminate(); launch(newHome: true); _ = openViaPanel(f); editor.click(); _ = menu(["検索", "ファイルツリー"]); let tree = app.dialogs["ファイルツリー"].firstMatch
        guard tree.waitForExistence(timeout: 5) else { rec("ファイルツリー", "出る", "出ない \(titles)", false); app.terminate(); return }
        tree.buttons.matching(NSPredicate(format: "title BEGINSWITH '設定'")).firstMatch.click(); let d = app.dialogs["ファイルツリー設定"].firstMatch
        guard d.waitForExistence(timeout: 5) else { rec("ファイルツリー設定", "出る", "出ない \(titles)", false); app.terminate(); return }
        let arrow = d.buttons["IDC_BUTTON_PATH_MENU"].firstMatch, before = d.textFields["IDC_EDIT_PATH"].firstMatch.value as? String ?? "?"; arrow.click(); usleep(700_000); let item = app.menuItems.matching(NSPredicate(format: "title BEGINSWITH 'デスクトップ'")).firstMatch, r = item.exists ? item.frame : .zero
        _ = screenShotCropped("u89-▼のメニュー", d.frame.insetBy(dx: -40, dy: -40).union(r)); let canChoose = item.exists && item.isEnabled; if canChoose { item.click() } else { esc() }; usleep(400_000); let after = d.textFields["IDC_EDIT_PATH"].firstMatch.value as? String ?? "?"
        rec("ファイルツリー設定の「▼」→ デスクトップ", "▼ の近くにメニューが出て、%DESKTOP% が入る", "\(before) → \(after)、▼ \(arrow.frame)、メニュー \(r)、項目を選べる \(canChoose)", after == before + "%DESKTOP%" && abs(r.minY - arrow.frame.maxY) < 200)
        d.buttons["IDC_BUTTON_REF2"].firstMatch.click(); let sheet = waitFor(timeout: 4) { self.app.sheets.count > 0 || self.app.dialogs["open-panel"].exists || self.app.buttons["OKButton"].exists }; _ = shot("u89-フォルダーを選ぶ-PANEL"); esc(); usleep(500_000)
        rec("ファイルツリー設定の「...」", "フォルダーを選ぶ画面が出て、キャンセルで戻る", "出た \(sheet)、残っている値 \(d.textFields["IDC_EDIT_PATH"].firstMatch.value as? String ?? "?")", sheet && d.exists && d.textFields["IDC_EDIT_PATH"].firstMatch.value as? String == after); app.terminate()
    }

    /// S370：「マクロ」のページで OK しても、ほとんどの変更が残らない。S371：カスタムメニューに足した項目に、覚えのないアクセスキーが付く
    func testU90_MacroPageAndCustomMenu() {
        area = "u90-マクロとカスタムメニュー"
        let macro = write("u90.js", Data("Editor.InsText(\"AUTO\");".utf8)), f = write("u90.txt", Data("abc\n".utf8)); launch(newHome: true); newDoc("x")
        func row(_ w: XCUIElement, _ n: Int) -> String { w.tables["IDC_MACROLIST_table"].tableRows.element(boundBy: n).staticTexts.allElementsBoundByIndex.map { $0.value as? String ?? "" }.joined(separator: "｜") }
        func reg(_ name: String, _ file: String, _ on: [String], _ timer: String? = nil, _ what: String) -> (String, String) {
            var w = page8("CommonSettings", "マクロ"); put8(w, "IDC_MACRONAME", name); put8(w, "IDC_MACROPATH", file); for id in ["IDC_CHECK_MacroOnOpened", "IDC_CHECK_MacroOnSave"] { put8(w, id, on.contains(id) ? "on" : "off") }
            _ = btn8(w, "IDC_MACRO_REG"); if let t = timer { put8(w, "IDC_MACROCANCELTIMER", t) }; let before = row(w, 0) + "、待ち時間 " + read8(w, "IDC_MACROCANCELTIMER"); _ = shot("u90-\(what)-1-OKの前", w); w.buttons["CommonSettingsOK"].click(); usleep(800_000)
            w = page8("CommonSettings", "マクロ"); let after = row(w, 0) + "、待ち時間 " + read8(w, "IDC_MACROCANCELTIMER"); _ = shot("u90-\(what)-2-開き直した", w); esc(); usleep(500_000); return (before, after)
        }
        for (what, name, file, on, timer) in [("登録・自動実行・待ち時間", "自動", macro.path, ["IDC_CHECK_MacroOnOpened"], "3"), ("名前を変える", "新しい名前", macro.path, [], nil), ("消す", "", "", [], nil)] as [(String, String, String, [String], String?)] {
            let (b, a) = reg(name.isEmpty ? "" : what == "名前を変える" ? "Renamed" : "Auto", file, on, timer, what); rec("マクロ：\(what) → OK → 開き直す", "OK の前と同じ", "前「\(b)」、開き直すと「\(a)」", a == b)
            if what.hasPrefix("登録") { _ = openViaPanel(f); sleep(1); rec("「オープン後」に自動実行", "開くと AUTO が入る", "本文 \(text.debugDescription)", text.contains("AUTO"), shot: true); editor.click() }
        }
        app.terminate(); launch(newHome: true); newDoc("x")
        var w = page8("CommonSettings", "カスタムメニュー"); func rows() -> [String] { w.tables["IDC_LIST_RES_table"].tableRows.allElementsBoundByIndex.map { $0.staticTexts.firstMatch.value as? String ?? "" } }
        // 行は一覧の見える幅より広いので、行そのものを押すと XCTest が横に動かし続ける → 見えている所を座標で押す
        func hit(_ id: String, _ n: Int) { let t = w.tables[id].firstMatch, r = t.tableRows.element(boundBy: n).frame, v = w.scrollViews[String(id.dropLast(6))].firstMatch.exists ? w.scrollViews[String(id.dropLast(6))].firstMatch.frame : t.frame
            w.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: max(r.minX, v.minX) + 24 - w.frame.minX, dy: r.midY - w.frame.minY)).click(); usleep(300_000) }
        hit("IDC_LIST_RES_table", 0); _ = btn8(w, "IDC_BUTTON_DELETE"); let one = rows(); w.buttons["CommonSettingsOK"].click(); usleep(800_000)
        w = page8("CommonSettings", "カスタムメニュー"); hit("IDC_LIST_FUNC_table", 1); _ = btn8(w, "IDC_BUTTON_ADD"); let two = rows(); w.buttons["CommonSettingsOK"].click(); usleep(800_000)
        w = page8("CommonSettings", "カスタムメニュー"); let three = rows(); w.tables["IDC_LIST_RES_table"].firstMatch.scroll(byDeltaX: 0, deltaY: -3000); usleep(400_000); _ = shot("u90-カスタムメニュー-開き直した", w); esc(); usleep(400_000)
        rec("カスタムメニュー：1 つ消して OK → 1 つ足して OK → 開き直す", "足した項目にアクセスキーは付かない", "消した後 \(one.count) 個、足した時の最後「\(two.last ?? "")」、開き直すと「\(three.last ?? "")」", three.count == two.count && three.last == two.last)
        editor.click(); editor.rightClick(); usleep(700_000); _ = screenShotCropped("u90-右クリックメニュー", window.frame); esc(); app.terminate()
    }

    /// S381：最小化した窓口を「ウィンドウ一覧表示」で全部閉じる → 最後の窓口を閉じたことになるので App も終わるか（しまっていない窓口と同じか）
    func testU91_CloseMinimizedFromList() {
        area = "u91-しまった窓口を一覧から閉じる"
        let a = write("u91-a.txt", Data("AAA\n".utf8)), b = write("u91-b.txt", Data("BBB\n".utf8))
        // 先に開いた窓口を Dock にしまってから、もう一つの窓口で「すべて閉じる」（しまった窓口が最後に閉じる）
        for (name, mini) in [("しまわない（対照）", false), ("先に開いた窓口をしまう", true)] {
            launch(newHome: true); _ = openViaPanel(a); editor.click(); if mini { key("m", .command); sleep(2) }; _ = openViaPanel(b); sleep(1); let before = editorWindows9().count
            let pid = NSRunningApplication.runningApplications(withBundleIdentifier: "com.hanagumo.texteditor.autotest").first { !$0.isTerminated }?.processIdentifier ?? 0; func gone() -> Bool { !(kill(pid, 0) == 0 || errno == EPERM) }
            let pressed = menu(["ウィンドウ", "すべて閉じる"]), ended = waitFor(timeout: 8) { gone() }
            rec("S381 \(name) → もう一つの窓口で「すべて閉じる」", "窓口が全部閉じて App も終わる", "窓口 \(before)、押せた \(pressed)、8 秒以内に終わった \(ended)、残った窓口 \(ended ? 0 : editorWindows9().count)", ended)
            if !ended { key("n", .command); sleep(2); rec("S381 \(name)：残った App で ⌘N", "新しい窓口が開く", "窓口 \(editorWindows9().count)", editorWindows9().count == 1, shot: true) }; app.terminate()
        }
        for (name, mini) in [("ふつうの窓口（対照）", false), ("一覧を開いてから全部しまった窓口", true)] {
            launch(newHome: true); _ = openViaPanel(a); _ = openViaPanel(b); editor.click(); let count = editorWindows9().count
            let pid = NSRunningApplication.runningApplications(withBundleIdentifier: "com.hanagumo.texteditor.autotest").first { !$0.isTerminated }?.processIdentifier ?? 0; func gone() -> Bool { !(kill(pid, 0) == 0 || errno == EPERM) }
            let opened = menu(["ウィンドウ", "ウィンドウ一覧表示..."]); sleep(1)
            if mini { for t in editorWindows9().map(\.title) { let w = app.windows[t].firstMatch; if w.exists { w.buttons[XCUIIdentifierMinimizeWindow].firstMatch.click() }; sleep(2) } }	// 全部しまうと「ウィンドウ一覧表示」は押せないので、先に一覧を開く
             let d = app.dialogs["WindowListDialog"].exists ? app.dialogs["WindowListDialog"] : app.windows["WindowListDialog"], shown = d.exists
            var checked = 0; for i in 0..<8 { let c = d.checkBoxes["WindowList.check.\(i)"].firstMatch; if c.exists { toggle(c, to: true); checked += 1 } }; _ = shot("u91-\(mini ? "最小化" : "ふつう")-一覧", d)
            if shown { d.buttons["IDC_BUTTON_CLOSE"].firstMatch.click() }; let ended = waitFor(timeout: 8) { gone() }
            let left = ended ? "" : "残った一覧 \(d.exists)、編集の窓口 \(editorWindows9().count)"; if !ended { esc(); sleep(3) }; let later = gone()
            rec("S381 \(name)：一覧で全部にチェック → 閉じる", "最後の窓口を閉じたので App も終わる", "窓口 \(count)、一覧が開いた \(opened)・\(shown)、チェック \(checked)、8 秒以内に終わった \(ended) \(left)、一覧を閉じた後 \(later ? "終わった" : "まだ動いている")", ended || later)
            if !gone() { key("n", .command); sleep(2); rec("S381 \(name)：残った App で ⌘N", "新しい窓口が開く", "窓口 \(editorWindows9().count)", editorWindows9().count == 1, shot: true) }; app.terminate()
        }
    }

    /// まとめたタブ：しまう → 新しいタブ → 一覧からしまった窓口を戻す → 別のタブ：見える窓口がいつも一つで、タブの数も合うか（小程序の S190 は、戻した窓口の重なり順が本物と違うので画面で見る）
    func testU92_GroupedTabsMinimizeRestore() {
        area = "u92-まとめたタブをしまう・戻す"
        let a = write("u92-a.txt", Data("AAA\n".utf8)), b = write("u92-b.txt", Data("BBB\n".utf8))
        launch(["-SakuraUITestingSettings", Self.tabs8], newHome: true); _ = openViaPanel(a); _ = openViaPanel(b); editor.click()
        func seen() -> [XCUIElement] { editorWindows9().filter { $0.isHittable } }
        var wrong: [String] = [], log: [String] = []
        func look(_ what: String, _ count: Int, _ title: String = "") { let w = seen(), t = w.map(\.title); log.append("\(what)：\(t)"); if w.count != count || (count == 1 && !title.isEmpty && !(t.first ?? "").contains(title)) { wrong.append(log.last!) } }
        look("はじめ", 1, "u92-b"); key("m", .command); sleep(2); look("⌘M", 0); key("n", .command); sleep(2); look("⌘N", 1); _ = shot("u92-1-新しいタブ", window)
        let wm = app.menuBars.menuBarItems["ウィンドウ"]; wm.click(); usleep(400_000); let list = wm.menus.firstMatch.menuItems["ウィンドウ一覧"]; list.hover(); usleep(600_000)
        let item = list.menus.firstMatch.menuItems.matching(NSPredicate(format: "title CONTAINS 'u92-b'")).firstMatch, found = item.exists; if found { item.click() } else { esc(); esc() }; sleep(2)
        look("一覧から u92-b を戻す（\(found)）", 1, "u92-b"); _ = shot("u92-2-戻した", window)
        for i in 1...4 { key(XCUIKeyboardKey.tab.rawValue, .control); sleep(1); look("⌃Tab \(i)", 1) }
        key("m", .command); sleep(2); look("もう一度 ⌘M", 0); _ = openViaPanel(a); sleep(1); look("開いてある u92-a をもう一度開く", 1, "u92-a"); _ = shot("u92-3-もう一度開いた", window)
        rec("まとめたタブで、しまう → 新しいタブ → 戻す → 切り替え", "見える窓口はいつも一つ", log.joined(separator: " ｜ ") + (wrong.isEmpty ? "" : "　おかしい \(wrong)"), wrong.isEmpty); app.terminate()
    }

    /// App が動いていないときに Finder からファイルを開いて起動する（「書類を開く」イベント）→ その窓口を閉じる：App が終わるか（「開いている数」が 0 に戻らないと、終わらなくなる）
    func testU93_OpenFileToStartThenClose() {
        area = "u93-ファイルから起動して閉じる"; let id = "com.hanagumo.texteditor.autotest"
        func pids() -> [Int32] { NSRunningApplication.runningApplications(withBundleIdentifier: id).filter { !$0.isTerminated }.map(\.processIdentifier) }
        launch([], newHome: true); guard let appURL = NSRunningApplication.runningApplications(withBundleIdentifier: id).first?.bundleURL else { rec("測試版の場所", "分かる", "分からない", false); return }
        for (what, files) in [("ファイル 1 つ", ["u93-a.txt"]), ("ファイル 2 つ", ["u93-b.txt", "u93-c.txt"]), ("空のファイル", ["u93-empty.txt"])] {
            XCUIApplication(bundleIdentifier: id).terminate(); _ = waitFor(timeout: 8) { pids().isEmpty }
            let urls = files.map { write($0, Data($0.contains("empty") ? "".utf8 : "\($0)\n".utf8)) }, c = NSWorkspace.OpenConfiguration(), done = expectation(description: "open"); c.activates = true; var err = ""
            NSWorkspace.shared.open(urls, withApplicationAt: appURL, configuration: c) { _, e in err = e.map { "\($0)" } ?? ""; done.fulfill() }; wait(for: [done], timeout: 20)
            let b = XCUIApplication(bundleIdentifier: id); _ = waitFor(timeout: 10) { b.windows.count > 0 }; sleep(2)
            let t = b.windows.allElementsBoundByIndex.map(\.title); _ = shot("u93-\(files[0])", b.windows.firstMatch); var n = 0
            while n < 5, !pids().isEmpty, b.windows.firstMatch.exists { b.windows.firstMatch.buttons[XCUIIdentifierCloseWindow].click(); n += 1; usleep(800_000) }
            let gone = waitFor(timeout: 10) { pids().isEmpty }
            rec("\(what)を開いて起動 → 窓口を全部閉じる", "App が終わる", "窓口 \(t)、閉じた \(n) 回、終わった \(gone) \(err)", gone && t.count == files.count && err.isEmpty)
        }
        XCUIApplication(bundleIdentifier: id).terminate()
    }

    /// S386：背景画像があって、文書が窓口より数行だけ長いとき、ホイールで動かすと見えてくる行にも背景画像があるか（macOS は見えていない所も先に描く）
    func testU94_BackgroundImageShortFile() {
        area = "u94-背景图片和短文件"; let img = png8("u94.png", 240, 180, (1, 0.75, 0.85), dpi: 72)
        let look = "Types(.txt)/bgImgPath=\(img.path);Types(.txt)/bgImgOpacity=255"
        func body(_ n: Int) -> Data { Data((1...n).map { "\($0) 行目の文章です" }.joined(separator: "\n").utf8) }
        _ = openPathLaunch(write("u94-long.txt", body(300)), ["-SakuraUITestingSettings", look]); editor.click(); key(XCUIKeyboardKey.downArrow.rawValue, .command); sleep(1)
        let top = Int(mouse("hold 0")["top"] ?? "") ?? -1, rows = 302 - top; app.terminate(); guard top > 0, rows > 5 else { rec("画面に入る行数", "分かる", "先頭の行 \(top)", false); return }
        for (extra, name) in [(1, "1 行だけ長い"), (3, "3 行だけ長い"), (60, "ずっと長い（対照）")] {
            _ = openPathLaunch(write("u94-\(extra).txt", body(rows - 2 + extra)), ["-SakuraUITestingSettings", look]); sleep(1)
            let pane = app.scrollViews["editorPane"].firstMatch; pane.scroll(byDeltaX: 0, deltaY: -300); sleep(1); _ = shot("u94-\(extra)-下へ動かした", window)
            let d = changed8(pane) { redraw8() }; if d.count >= 40 { keepBefore8("u94-\(extra)-再描画の前"); _ = shot("u94-\(extra)-再描画の後", window) }
            rec("背景画像、文書が窓口より\(name)：ホイールで下へ", "見えてきた行にも背景画像がある（再描画しても変わらない）", "画面に入る行 \(rows)、違う点 \(d.count) 範囲=\(d.box)", d.count < 40); app.terminate()
        }
    }

    /// S387：モードレスの対話框（編集の窓口と同じ高さに出る 2 つ）で「ヘルプ」を押し、ヘルプの窓口を閉じると、対話框はまだ編集の窓口より手前か。
    /// 第 8 次は手前、第 9 次の testD13・testD14 では編集の窓口の後ろに隠れた（×・OK・Esc・Return が試せなかったので、ここで試す）
    func testU95_DialogAfterHelpClosed() {
        area = "u95-关掉帮助以后的对话框"
        func order(_ a: CGRect, _ b: CGRect) -> (Int?, Int?) {	// 前から数えた番号
            let list = ((CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]) ?? []).compactMap { ($0[kCGWindowBounds as String] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0 as CFDictionary) } }
            func at(_ r: CGRect) -> Int? { list.firstIndex { abs($0.minX - r.minX) < 2 && abs($0.minY - r.minY) < 2 && abs($0.width - r.width) < 2 && abs($0.height - r.height) < 2 } }
            return (at(a), at(b))
        }
        for (name, path) in [("ウィンドウ一覧", ["ウィンドウ", "ウィンドウ一覧表示..."]), ("履歴の管理", ["設定", "履歴の管理..."])] {
            setState("sel"); let base = app.windows.allElementsBoundByIndex.map(\.title)
            func open() -> XCUIElement? { _ = menu(path); usleep(900_000); return topDialog(excluding: base) }
            for how in ["赤いボタン", "⌘W"] {
                guard let d = open(), d.exists else { rec("\(name)を開く", "開く", "開かない", false); continue }
                let place = d.frame, back = documentWindow("sweep4.cpp").frame, before = order(place, back)
                d.buttons["IDC_BUTTON_HELP"].firstMatch.click(); sleep(2); let help = app.windows["HelpWindow"].firstMatch, opened = help.exists
                if how == "⌘W" { key("w", .command) } else if opened { help.buttons["_XCUI:CloseWindow"].firstMatch.click() }
                sleep(1); let after = order(place, back); _ = shot("u95-\(name)-\(how)で閉じた後", documentWindow("sweep4.cpp"))
                rec("\(name)でヘルプ → \(how)で閉じる", "対話框が編集の窓口より手前（入力先も対話框）", "ヘルプが開いた=\(opened) 閉じた=\(!help.exists) 前から：対話框 \(after.0.map(String.init) ?? "?")・編集 \(after.1.map(String.init) ?? "?")（押す前 \(before.0.map(String.init) ?? "?")・\(before.1.map(String.init) ?? "?")） 文書はそのまま=\(text.contains("last line"))",
                    after.0 != nil && after.1 != nil && after.0! < after.1!)
            }
            for (how, act) in [("Esc", { self.esc() }), ("Return", { self.key(XCUIKeyboardKey.return.rawValue, []) }), ("OK", { self.app.buttons["IDOK"].firstMatch.click() }), ("×", { self.topDialog(excluding: base)?.buttons["_XCUI:CloseWindow"].firstMatch.click() })] as [(String, () -> Void)] {
                guard let d = open(), d.exists else { rec("\(name)を開く", "開く", "開かない", false); continue }
                let t = text; act(); usleep(700_000); rec("\(name)で \(how)", "閉じる。文書は変わらない", "閉じた=\(!d.exists) 文書は同じ=\(t == text)", !d.exists && t == text)
            }
            app.terminate()
        }
    }

    /// S388：窓口に収まる短い文書に、窓口より広い行が 1 行ある。右へスクロールしている間に描き直すと（打つ・カーソルを動かす・クリック・全部選ぶ）、
    /// 左へ戻ったとき、行の始めの字が画面に出ない（文書の中身は変わらない。再描画すると出る）
    func testU96_TextAfterScrollingBack() {
        area = "u96-滚回左边以后的字"
        let body = "# 設定のメモ\n名前=さくら\n色=ピンク\n" + String(repeating: "abcdefghi ", count: 14) + "\n大きさ=12\n場所=ここ\n終わり\n", end = XCUIKeyboardKey.end.rawValue, home = XCUIKeyboardKey.home.rawValue
        let ways: [(String, (XCUIElement) -> Void)] = [
            ("End → 1 字打つ → Home", { _ in self.goLine(4); self.key(end, []); sleep(1); self.editor.typeText("x"); sleep(1); self.key(home, []) }),
            ("End → ↓ → Home", { _ in self.goLine(4); self.key(end, []); sleep(1); self.key(XCUIKeyboardKey.downArrow.rawValue, []); sleep(1); self.key(home, []) }),
            ("ホイールで右へ → クリック → 左へ", { p in p.scroll(byDeltaX: -400, deltaY: 0); sleep(1); p.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.08)).click(); sleep(1); p.scroll(byDeltaX: 400, deltaY: 0) }),
            ("ホイールで右へ → 全部選ぶ → 左へ", { p in p.scroll(byDeltaX: -400, deltaY: 0); sleep(1); self.key("a", .command); sleep(1); p.scroll(byDeltaX: 400, deltaY: 0) }),
        ]
        for (n, (name, act)) in ways.enumerated() {
            _ = openPathLaunch(write("u96-\(n).txt", Data(body.utf8)), []); sleep(1); editor.click(); let pane = app.scrollViews["editorPane"].firstMatch
            act(pane); sleep(1); _ = shot("u96-\(n)-左へ戻った", window); let same = text.replacingOccurrences(of: "x", with: "") == body
            let d = changed8(pane) { redraw8() }; if d.count >= 40 { keepBefore8("u96-\(n)-再描画の前"); _ = shot("u96-\(n)-再描画の後", window) }
            rec("短い文書：\(name)", "行の始めの字が見える（再描画しても変わらない）", "違う点 \(d.count) \(d.box)、文書の中身は同じ=\(same)", d.count < 40 && same)
            app.terminate()
        }
    }

    /// S391：macOS はライトのまま、共通設定 > ウィンドウ の「ダークモード」をオンにしているとき、ダイアログの項目を右クリックして出る説明の文字が読めるか
    /// （下の色が白のまま、字も白になる）。字の色の点（いちばん多い色とはっきり違う点）を数える
    func testU97_ItemHelpInDarkMode() {
        area = "u97-深色模式下的项目说明"
        for (name, dark) in [("ライト", "0"), ("ダーク", "1")] {
            launch(["-SakuraUITestingSettings", "Common/bDarkMode=\(dark)"], newHome: true); editor.click()
            func look(_ label: String, _ item: XCUIElement) {
                guard item.waitForExistence(timeout: 5) else { rec("\(name)：\(label)", "項目がある", "ない", false); return }
                item.rightClick(); let help = app.staticTexts["ContextHelp"].firstMatch
                guard help.waitForExistence(timeout: 5) else { rec("\(name)：\(label)", "説明が出る", "出ない", false); return }
                usleep(500_000); _ = shot("u97-\(name)-\(label)", help); let around = app.popovers.firstMatch; if around.exists { _ = shot("u97-\(name)-\(label)-全体", around) }
                var count: [UInt32: Int] = [:], text = 0
                if let i = img8(help) {
                    for k in stride(from: 0, to: i.px.count, by: 4) { count[UInt32(i.px[k]) << 16 | UInt32(i.px[k + 1]) << 8 | UInt32(i.px[k + 2]), default: 0] += 1 }
                    let back = count.max { $0.value < $1.value }?.key ?? 0
                    for (c, n) in count where abs(Int(c >> 16) - Int(back >> 16)) + abs(Int(c >> 8 & 255) - Int(back >> 8 & 255)) + abs(Int(c & 255) - Int(back & 255)) > 240 { text += n }
                    rec("\(name)：\(label)", "字が読める（下の色とはっきり違う点が 200 以上）", "下の色 \(String(back, radix: 16))、字の点 \(text)、文「\((help.value as? String ?? "").prefix(20))」", text >= 200)
                } else { rec("\(name)：\(label)", "絵が取れる", "取れない", false) }
                esc(); usleep(400_000)
            }
            key("f", .command); look("検索", app.checkBoxes["findWord"].firstMatch); if app.buttons["findCancel"].exists { app.buttons["findCancel"].click() }
            openSettings("CommonSettings"); look("共通設定", app.checkBoxes["IDC_CHECK_FREECARET"].firstMatch); esc()
            app.terminate()
        }
    }

    /// 窓口の一覧を 3 ミリ秒ごとに調べる（画面は撮らない。許可も要らない）：App の窓口が画面から消えた・縮んだ・薄くなった時間
    private final class FlashSampler9: @unchecked Sendable {
        private let lock = NSLock(), pid: Int, full: CGRect, point: NSPoint
        private var running = false, turn = 0, samples: [(t: Double, shown: Double, hit: Bool)] = []	// turn：前の回の糸が次の回に混ざらないように
        init(pid: Int, full: CGRect) { self.pid = pid; self.full = full; point = NSPoint(x: full.midX, y: NSScreen.screens[0].frame.height - full.midY) }
        func begin() { lock.lock(); samples = []; running = true; turn += 1; let mine = turn; lock.unlock(); Thread.detachNewThread { self.loop(mine) } }
        private func loop(_ mine: Int) {
            let start = ProcessInfo.processInfo.systemUptime
            while true {
                lock.lock(); let go = running && turn == mine; lock.unlock(); if !go { return }
                var best = 0.0, numbers: Set<Int> = []
                for w in (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]) ?? [] where (w[kCGWindowOwnerPID as String] as? Int) == pid && (w[kCGWindowLayer as String] as? Int) == 0 {
                    guard let b = w[kCGWindowBounds as String] as? NSDictionary, let r = CGRect(dictionaryRepresentation: b) else { continue }
                    best = max(best, ((w[kCGWindowAlpha as String] as? Double) ?? 1) * Double(r.width * r.height) / Double(full.width * full.height)); numbers.insert((w[kCGWindowNumber as String] as? Int) ?? 0)
                }
                let hit = numbers.contains(NSWindow.windowNumber(at: point, belowWindowWithWindowNumber: 0)), t = ProcessInfo.processInfo.systemUptime - start
                lock.lock(); if turn == mine { samples.append((t: t, shown: best, hit: hit)) }; lock.unlock(); usleep(3_000)
            }
        }
        /// (真ん中に App の窓口がない ms、縮んだ・薄い ms、いちばん小さい割合、調べた回数)
        func end() -> (missing: Double, small: Double, least: Double, count: Int) {
            lock.lock(); running = false; let s = samples; lock.unlock(); var missing = 0.0, small = 0.0, least = 9.0
            for (a, b) in zip(s, s.dropFirst()) { if !a.hit { missing += b.t - a.t }; if a.shown < 0.98 { small += b.t - a.t }; least = min(least, a.shown) }
            return (missing * 1000, small * 1000, least, s.count)
        }
    }

    /// S392：タブでまとめているとき、タブを切り替える・閉じると、窓口が一瞬消えて後ろの机が見えるか。
    /// 録画も見たいときは TEST_RUNNER_KEEP_VIDEO=1 をつけて動かす（わざと失敗させて録画を残す）
    func testU98_TabSwitchFlash() {
        area = "u98-换标签时窗口闪不闪"
        launch(["-SakuraUITestingSettings", Self.tabs8 + ";KeyBind/KeyBind[019]#1=31340"], newHome: true); editor.click()
        for _ in 0..<7 { key("n", .command); usleep(700_000) }
        guard let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier else { rec("前の App", "ある", "ない", false); return }
        let sampler = FlashSampler9(pid: Int(pid), full: app.windows.firstMatch.frame), bar = app.descendants(matching: .any)["tabBar"].firstMatch
        func measure(_ name: String, _ times: Int, _ act: (Int) -> Void) {
            var worst = (missing: 0.0, small: 0.0, least: 9.0, count: 0), each: [String] = []
            for i in 0..<times {
                sampler.begin(); act(i); usleep(800_000); let r = sampler.end(); each.append(String(format: "%.0f/%.0f", r.missing, r.small))
                worst = (max(worst.missing, r.missing), max(worst.small, r.small), min(worst.least, r.least), worst.count + r.count)
            }
            rec(name, "窓口が消えない・縮まない（50 ミリ秒まで）", String(format: "いちばん長く：真ん中に窓口がない %.0f ms、縮んだ・薄い %.0f ms（いちばん %.2f）。毎回（ない/縮んだ）：%@、調べた %d 回", worst.missing, worst.small, worst.least, each.joined(separator: " "), worst.count),
                worst.missing <= 50 && worst.small <= 50 && worst.count > times * 20)
        }
        measure("何もしない（比べるため）", 2) { _ in }
        measure("次のウィンドウ（F9）", 5) { _ in self.key(XCUIKeyboardKey.F9.rawValue, []) }
        measure("タブを押す", 4) { i in bar.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5)).withOffset(CGVector(dx: i % 2 == 0 ? 50 : 170, dy: 0)).click() }
        measure("新規作成（⌘N）", 2) { _ in self.key("n", .command) }
        measure("閉じる（⌘W）", 4) { _ in self.key("w", .command) }
        measure("タブの右クリック > 閉じる", 2) { _ in
            bar.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5)).withOffset(CGVector(dx: 50, dy: 0)).rightClick()
            let close = self.app.menuItems["閉じる(C)"].firstMatch; if close.waitForExistence(timeout: 3) { close.click() } else { self.esc() }
        }
        app.terminate()
        if ProcessInfo.processInfo.environment["KEEP_VIDEO"] != nil { XCTFail("録画を残すためにわざと失敗させる") }
    }

    /// macOS 15 からの窓口の並べ方（「移動とサイズ変更 > 左」「画面全体に表示」など）とタブ：タブを切り替えても・閉じても・足しても、大きさと位置がそのまま
    func testU99_TilingWithGroupedTabs() {
        area = "u99-标签和 macOS 的窗口排列"
        launch(["-SakuraUITestingSettings", Self.tabs8 + ";KeyBind/KeyBind[019]#1=31340"], newHome: true); editor.click()
        for _ in 0..<3 { key("n", .command); usleep(700_000) }
        func frame() -> CGRect { editorWindows9().map(\.frame).max { $0.width * $0.height < $1.width * $1.height } ?? .zero }
        func text(_ r: CGRect) -> String { "\(Int(r.minX)),\(Int(r.minY)) \(Int(r.width))×\(Int(r.height))" }
        func near(_ a: CGRect, _ b: CGRect) -> Bool { abs(a.minX - b.minX) < 3 && abs(a.minY - b.minY) < 3 && abs(a.width - b.width) < 3 && abs(a.height - b.height) < 3 }
        let start = frame()
        for item in [["ウィンドウ", "移動とサイズ変更", "左"], ["ウィンドウ", "移動とサイズ変更", "右下"], ["ウィンドウ", "画面全体に表示"], ["ウィンドウ", "中央に配置"]] {
            let name = item.last!, before = frame()
            guard menuEnabled(item) == true, menu(item) else { rec(name, "使える", "使えない（この macOS にはない）", nil); continue }
            sleep(1); let tiled = frame()
            rec(name + "：大きさが変わる", "変わる（中央に配置は位置だけ）", text(before) + " → " + text(tiled), nil)
            key(XCUIKeyboardKey.F9.rawValue, []); usleep(900_000); let next = frame()
            rec(name + " → 次のタブ", "同じ場所・大きさ " + text(tiled), text(next), near(next, tiled), shot: true)
            key("n", .command); usleep(900_000); let new = frame()
            rec(name + " → 新しいタブ", "同じ場所・大きさ " + text(tiled), text(new), near(new, tiled))
            key("w", .command); usleep(900_000); let closed = frame()
            rec(name + " → タブを閉じる", "同じ場所・大きさ " + text(tiled), text(closed), near(closed, tiled))
            rec(name + "：見えている窓口", "1", "\(editorWindows9().count)", editorWindows9().count == 1)
            let back = ["ウィンドウ", "移動とサイズ変更", "前のサイズに戻す"], can = menuEnabled(back) == true
            if can { _ = menu(back); sleep(1) }
            rec(name + " → 前のサイズに戻す", "（参考）はじめは " + text(start), (can ? "使える " : "使えない ") + text(frame()), nil)
        }
        quit()
    }

    /// 窓口に関係する操作を、種を決めて乱数で続ける（本物の App・本物のキー）：タブでまとめているとき見える編集の窓口は 1 つ、対話框は編集の窓口より手前、
    /// 打った字は手前の窓口に入る、フルスクリーンでないときの大きさはふつう。種と秒数は TEST_RUNNER_U100_SEED・TEST_RUNNER_U100_SECONDS で変える。
    /// TEST_RUNNER_U100_ONLY（記録に出る種。コンマ区切り）：その回だけもう一度
    func testU100_RandomWindows() {
        area = "u100-随机窗口操作"
        let env = ProcessInfo.processInfo.environment, first = UInt64(env["U100_SEED"] ?? "") ?? 1, seconds = Double(env["U100_SECONDS"] ?? "") ?? 900
        let only = (env["U100_ONLY"] ?? "").split(separator: ",").compactMap { UInt64($0) }
        let end = Date().addingTimeInterval(seconds)
        // 起動の引数で割り当てを変えても、メニューのキー表示は前のまま（読み直さない）で、メニューにある F キーはメニューが先に取る。
        // だからメニューに出ない組み合わせ（⇧⌥⌘F2・F3・F10、F9）を使う。検索 ⌘F・置換 ⌘R・共通設定 ⌘,・分割 F4 はもとからある
        let binds = ";KeyBind/KeyBind[012]#8=31337;KeyBind/KeyBind[013]#8=31113;KeyBind/KeyBind[019]#1=31340;KeyBind/KeyBind[020]#8=31341"
        let keys: [(String, XCUIElement.KeyModifierFlags)] = [(XCUIKeyboardKey.F2.rawValue, [.command, .option, .shift]), (XCUIKeyboardKey.F3.rawValue, [.command, .option, .shift]), ("f", .command), ("r", .command), (",", .command),
                                                              (XCUIKeyboardKey.F4.rawValue, []), ("", []), (XCUIKeyboardKey.F9.rawValue, []), (XCUIKeyboardKey.F10.rawValue, [.command, .option, .shift])]
        func push(_ n: Int) { key(keys[n].0, keys[n].1) }
        func same(_ a: CGRect, _ b: CGRect) -> Bool { abs(a.minX - b.minX) < 3 && abs(a.minY - b.minY) < 3 && abs(a.width - b.width) < 3 && abs(a.height - b.height) < 3 }
        var round = 0, steps = 0, kinds: [String: Int] = [:]
        while Date() < end, only.isEmpty || round < only.count {
            let seed = only.isEmpty ? first &* 1000 &+ UInt64(round) : only[round]; round += 1; var x = (seed &* 0x9E37_79B9_7F4A_7C15) | 1
            func roll(_ n: Int) -> Int { x ^= x << 13; x ^= x >> 7; x ^= x << 17; return Int(x % UInt64(n)) }
            let grouped = seed % 2 == 0
            launch(["-SakuraUITestingSettings", (grouped ? Self.tabs8 : "Common/bDispTabWnd=0") + binds], newHome: true); editor.click()
            let pid = Int(NSWorkspace.shared.frontmostApplication?.processIdentifier ?? 0), normal = window.frame
            var count = 1, full = false, dialog = "", log: [String] = [], found: String?
            /// 画面に出ている App の窓口（前から後ろへ）。編集の窓口か、ほか（対話框など）か
            func layers() -> [(editor: Bool, frame: CGRect)] {
                let editors = editorWindows9().map(\.frame)
                let others = (app.windows.allElementsBoundByIndex + app.dialogs.allElementsBoundByIndex).map(\.frame).filter { r in !editors.contains { same($0, r) } }
                let shown = ((CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]) ?? [])
                    .filter { ($0[kCGWindowOwnerPID as String] as? Int) == pid && (($0[kCGWindowAlpha as String] as? Double) ?? 1) > 0.05 }
                    .compactMap { ($0[kCGWindowBounds as String] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) } }
                return shown.compactMap { r in editors.contains { same($0, r) } ? (true, r) : others.contains { same($0, r) } ? (false, r) : nil }
            }
            /// macOS のタブにまとまった窓口があるか（App のタブバーを出さないとき、フルスクリーンで ⌘N すると macOS のタブになる）。中のタブの数は数えない：
            /// 同じ位置に別の窓口があると、XCTest はその窓口にも同じタブの組があると答える（App に聞くと、窓口は全部ある）
            func native() -> Bool { editorWindows9().contains { $0.tabGroups.firstMatch.exists } }
            /// フルスクリーンの窓口がほかの操作スペースにあるか（Finder から戻ると、デスクトップにも窓口があれば macOS はそちらを見せる）
            func elsewhere() -> Bool {
                guard let screen = NSScreen.main?.frame.size else { return false }
                let list = (CGWindowListCopyWindowInfo(.optionAll, kCGNullWindowID) as? [[String: Any]]) ?? []
                return list.contains { w in
                    guard (w[kCGWindowOwnerPID as String] as? Int) == pid, (w[kCGWindowIsOnscreen as String] as? Bool) != true,
                          let r = (w[kCGWindowBounds as String] as? NSDictionary).flatMap({ CGRect(dictionaryRepresentation: $0) }) else { return false }
                    return r.width >= screen.width && r.height > screen.height - 100
                }
            }
            func problem() -> String? {
                if app.state != .runningForeground { return "App が手前にない（state \(app.state.rawValue)）" }
                let l = layers(), editors = l.filter(\.editor)
                // 手前の窓口が本当にフルスクリーンか。⌃⌘F を押した回数では決めない：タブを使わないと「前の窓口」「⌘W」でほかの操作スペースの窓口に移り、
                // 次の ⌃⌘F はその窓口をフルスクリーンにする。メニューバーのすぐ下から画面いっぱいなのは、大きくなっただけのふつうの窓口
                if let r = editors.first?.frame, let screen = NSScreen.main { full = r.width >= screen.frame.width && r.height > screen.frame.height - 100 && r.minY != screen.frame.maxY - screen.visibleFrame.maxY }
                // フルスクリーンでは、フルスクリーンのタブの上にほかのタブを重ねる（C51）：手前のが後ろのを全部おおっていれば、見えるのは 1 つ
                let covered = full && editors.count == 2 && editors[0].frame.insetBy(dx: -1, dy: -1).contains(editors[1].frame)
                if grouped && editors.count != 1 && !covered { return "見えている編集の窓口が \(editors.count) 個" }
                if !grouped && !full && editors.count != count && !(editors.count < count && (native() || elsewhere())) { return "見えている編集の窓口が \(editors.count) 個（開いているのは \(count) 個）" }
                if let d = l.lastIndex(where: { !$0.editor }), let e = l.firstIndex(where: { $0.editor }), d > e { return "対話框が編集の窓口の後ろ" }
                if !full, let r = editors.first?.frame, r.width > normal.width + 60 || r.height > normal.height + 60 { return "窓口が大きいまま \(box9(r))（ふつうは \(box9(normal))）" }
                return nil
            }
            func closeSheet() { let no = app.sheets.buttons.matching(NSPredicate(format: "label BEGINSWITH '保存しない' OR label BEGINSWITH 'いいえ' OR title BEGINSWITH 'いいえ' OR title == '削除' OR label == '削除'")).firstMatch;	// 無題は「削除」。押さずに残すと、次の ⌘R が保存の画面の「Finder に表示」になって App が後ろへ行く
                if no.exists { no.click(); usleep(500_000) } }
            func help(_ button: Bool) {
                let b = app.buttons["IDC_BUTTON_HELP"].firstMatch; guard b.exists, b.isHittable else { return }
                b.click(); usleep(1_500_000); let w = app.windows["HelpWindow"].firstMatch; guard w.exists else { return }
                if button { w.buttons["_XCUI:CloseWindow"].firstMatch.click() } else { key("w", .command) }
            }
            func away() { XCUIApplication(bundleIdentifier: "com.apple.finder").activate(); usleep(900_000); app.activate(); usleep(600_000) }
            for step in 0..<40 where found == nil && Date() < end {
                steps += 1; var wait: useconds_t = 700_000
                if dialog.isEmpty {
                    switch roll(22) {
                    case 0...3: if count < 5 { log.append("⌘N"); key("n", .command); count += 1 } else { log.append("F9"); push(7) }
                    case 4...6: if count > 1 { log.append("⌘W"); key("w", .command); usleep(500_000); closeSheet(); count -= 1 }
                    case 7...9: log.append("次の窓口"); push(7)
                    case 10: log.append("前の窓口"); push(8)
                    case 11, 12: log.append(full ? "全画面をやめる" : "全画面"); key("f", [.command, .control]); full.toggle(); wait = 3_000_000
                    case 13: dialog = "ウィンドウ一覧"; log.append(dialog); push(0)
                    case 14: dialog = "履歴の管理"; log.append(dialog); push(1)
                    case 15: dialog = "検索"; log.append(dialog); push(2)
                    case 16: dialog = "置換"; log.append(dialog); push(3)
                    case 17: dialog = "共通設定"; log.append(dialog); push(4); wait = 1_500_000
                    case 18: log.append("分割"); push(5)
                    case 19: log.append("隠す・戻す"); key("h", .command); usleep(700_000); app.activate(); wait = 1_200_000
                    case 20: log.append("Finder へ行って戻る"); away()
                    default:
                        // ほかの窓口が全画面のとき、デスクトップの最後の窓口を閉じると、手前に窓口がないまま（macOS の動き。種 30105005）：打つ所がない
                        guard !editorWindows9().isEmpty else { log.append("k は打たない（この操作スペースに窓口がない）"); break }
                        let before = text; key("k", []); usleep(300_000); let after = text; log.append("k を打つ")
                        if after.filter({ $0 == "k" }).count != before.filter({ $0 == "k" }).count + 1 { found = "打った字が手前の窓口に入らない" }
                    }
                } else {
                    let floating = dialog == "検索" || dialog == "置換"
                    switch roll(floating ? 10 : 8) {
                    case 0...2: log.append("Esc"); esc(); dialog = ""
                    case 3, 4: log.append("ヘルプ → ⌘W"); help(false)
                    case 5: log.append("ヘルプ → ×"); help(true)
                    case 6: log.append("隠す・戻す"); key("h", .command); usleep(700_000); app.activate(); wait = 1_200_000
                    case 7: log.append("Finder へ行って戻る"); away()
                    case 8 where editorWindows9().isEmpty: log.append("Esc"); esc(); dialog = ""	// 押す所がない（上の k と同じ）
                    case 8: log.append("編集画面を押して Esc"); window.textViews["editor"].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.95)).click(); let d = app.dialogs.firstMatch; if d.exists { d.click() } else { found = "編集画面を押したら対話框が消えた" }; esc(); dialog = ""
                    default: log.append("次の窓口（対話框を開いたまま）"); push(7); usleep(500_000); push(8)
                    }
                }
                usleep(wait); if found == nil { found = problem(); if found != nil { sleep(1); found = problem() } }	// 途中の状態を数えない：1 秒後にもう一度
                if let what = found {
                    let kind = what.prefix(while: { !$0.isNumber && $0 != "（" }).trimmingCharacters(in: .whitespaces); kinds[kind, default: 0] += 1
                    let list = layers().map { ($0.editor ? "編集 " : "ほか ") + box9($0.frame) }.joined(separator: "、")
                    rec("種 \(seed)（\(grouped ? "まとめる" : "タブなし")）の \(step + 1) 手目", "問題なし", "\(what)｜対話框=\(dialog.isEmpty ? "なし" : dialog) 全画面=\(full) 開いている数=\(count)｜前から：\(list)｜" + log.suffix(12).joined(separator: " → "), false, shot: true)
                }
            }
            app.terminate()
        }
        rec("乱数で窓口を操作（\(round) 回、\(steps) 手）", "問題なし", kinds.isEmpty ? "なし" : kinds.map { "\($0.key) \($0.value) 回" }.sorted().joined(separator: "、"), kinds.isEmpty)
    }

    /// S400：「保存しない」を選んでから App が本当に終わるまでの時間（XCTest の app.state は遅れて変わるので、プロセスを直接見る）
    func testU101_QuitTime() {
        area = "u101-終了までの時間"
        let id = "com.hanagumo.texteditor.autotest"
        // 最後の一押しだけを測る（メニューを開く時間は入れない）。押した後は XCTest で App を見ない（終わっていると測試が止まる）：プロセスだけを見る
        func item(_ bar: String, _ name: String) -> (() -> Void) {
            let top = app.menuBars.menuBarItems[bar]; top.click(); let m = top.menuItems[name].firstMatch; _ = m.waitForExistence(timeout: 3); usleep(400_000); let f = m.frame
            let point = app.menuBars.firstMatch.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: f.midX - app.menuBars.firstMatch.frame.minX, dy: f.midY - app.menuBars.firstMatch.frame.minY)); return { point.click() }
        }
        let ways: [(String, () -> (() -> Void))] = [
            ("⌘Q", { { self.app.typeKey("q", modifierFlags: .command) } }), ("Sakura Note を終了", { item("Sakura Note", "Sakura Note を終了") }),
            ("編集の全終了", { item("ファイル", "編集の全終了") }), ("Sakura Note の全終了", { item("ファイル", "Sakura Note の全終了") }), ("⌘W（最後の窓口）", { { self.app.typeKey("w", modifierFlags: .command) } })]
        for kind in ["変更なし", "変更した無題", "変更したファイル"] {
            let modified = kind != "変更なし"
            for (name, prepare) in ways {
                if kind == "変更したファイル" { _ = openPathLaunch(write("u101.txt", Data("abc\n".utf8)), []) } else { launch(newHome: true) }
                if modified { app.typeText("Q"); usleep(300_000) }
                guard let pid = NSRunningApplication.runningApplications(withBundleIdentifier: id).first(where: { !$0.isTerminated })?.processIdentifier else { rec("\(name)", "App がある", "ない", false); continue }
                var press = prepare(), asked = ""
                if modified {
                    // 無題は「削除」、ファイルは「保存しない」（macOS の確認の窓）
                    press(); let answers = ["削除", "保存しない"].flatMap { n in [app.sheets.buttons[n].firstMatch, app.dialogs.buttons[n].firstMatch, app.windows.buttons[n].firstMatch] }
                    _ = waitFor(timeout: 5) { answers.contains { $0.exists } }
                    guard let b = answers.first(where: { $0.exists }) else { rec("\(name)（\(kind)）", "保存するか聞かれる", "聞かれない、窓口 \(titles)", false, shot: true); app.terminate(); continue }
                    asked = "聞かれた（「\(b.title)」を押す）。"; let f = b.frame, w = window, o = w.frame.origin, point = w.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: f.midX - o.x, dy: f.midY - o.y)); press = { point.click() }
                }
                // 別のスレッドで 5 ミリ秒ごとに見る（押す命令は終わるまで戻らないため）
                let lock = NSLock(); var ended: Date?
                let watch = Thread { while kill(pid, 0) == 0 || errno == EPERM { usleep(5_000) }; lock.lock(); ended = Date(); lock.unlock() }
                watch.start(); let t0 = Date(); press(); let clicked = Date()
                func end() -> Date? { lock.lock(); defer { lock.unlock() }; return ended }
                let limit = Date().addingTimeInterval(15); while end() == nil && Date() < limit { usleep(20_000) }
                let seconds = end().map { $0.timeIntervalSince(t0) }
                rec("\(name)（\(kind)）", "2 秒以内に終わる", "\(asked)押し始めから \(seconds.map { String(format: "%.2f 秒でプロセスが終わった", $0) } ?? "15 秒たっても終わらない")（押す命令が戻ったのは \(String(format: "%.2f", clicked.timeIntervalSince(t0))) 秒）", (seconds ?? 99) < 2)
                if end() == nil { app.terminate() }
            }
        }
    }

    // MARK: - ダイアログの中から開くダイアログ（S401 の後で補った分。今までは開いて絵を撮っただけだった）

    /// 開いたダイアログを名前で探す（下のダイアログと取りちがえない）
    private func finder9(_ id: String) -> () -> XCUIElement? { { let d = self.dlgEl(id); return d.exists ? d : nil } }
    /// 設定の窓口のページのボタンを押す
    /// 名前で開いている窓を探す。「alert:題名」は NSAlert の形の入力の窓（InputDialog ではない）
    private func box(_ id: String) -> XCUIElement { id.hasPrefix("alert:") ? app.dialogs.containing(.staticText, identifier: String(id.dropFirst(6))).firstMatch : dlgEl(id) }
    private func press9(_ kind: String, _ page: String, _ button: String) {
        // もう開いている設定の窓口はそのまま使う（「タイプ別設定...」は、その窓口が開いている間は押せない）
        let open = app.windows[kind]; if open.exists { open.staticTexts["\(kind)Page_\(page)"].click(); usleep(500_000) }
        let w = open.exists ? open : page8(kind, page), b = w.buttons[button].firstMatch; if b.exists && b.isEnabled { b.click() }
    }
    /// プロファイルマネージャ（メニューバーには無い。「ヘルプ > コマンド一覧 > 設定系」から開く）
    private func profileManager9() -> XCUIElement {
        if dlgEl("ProfileManagerDialog").exists { return dlgEl("ProfileManagerDialog") }
        _ = menu(["ヘルプ", "コマンド一覧"]); sleep(1); var done = false
        for g in ["設定系", "その他", "ウィンドウ系", "ファイル操作系"] where !done { let q = app.menuItems[g].firstMatch; if q.exists { q.hover(); usleep(600_000); let x = app.menuItems.matching(NSPredicate(format: "title CONTAINS 'プロファイルマネージャ'")).firstMatch; if x.exists && x.isHittable { x.click(); done = true } } }
        _ = waitFor(timeout: 4) { self.dlgEl("ProfileManagerDialog").exists }; return dlgEl("ProfileManagerDialog")
    }
    /// 「ファイルツリー」→「設定」
    private func fileTreeSetting9() {
        let t = app.dialogs["ファイルツリー"].firstMatch
        if !t.exists { _ = menu(["検索", "ファイルツリー"]); _ = t.waitForExistence(timeout: 5) }
        t.buttons.matching(NSPredicate(format: "title BEGINSWITH '設定'")).firstMatch.click()
    }

    /// 中のボタン・項目を一つずつ（dialogSweep と同じ）
    func testU102_SecondDialogs() {
        area = "u102-ダイアログの中のダイアログ"
        for (name, id, kind, page, button) in [("位置と大きさ", "WinSizeDialog", "CommonSettings", "ウィンドウ", "IDC_BUTTON_WINSIZE"),
                                               ("文字色統一", "SameColorDialog", "TypeSettings", "カラー", "IDC_BUTTON_SAMETEXTCOLOR"), ("背景色統一", "SameColorDialog", "TypeSettings", "カラー", "IDC_BUTTON_SAMEBKCOLOR"),
                                               ("強調キーワードの選択", "KeywordSelectDialog", "TypeSettings", "カラー", "IDC_BUTTON_KEYWORD_SELECT"), ("強調キーワードの設定", "KeywordSettingsDialog", "TypeSettings", "カラー", "IDC_BUTTON_EDITKEYWORD")] {
            setState("sel"); dialogSweep(name, find: finder9(id)) { self.press9(kind, page, button) }; app.terminate()
        }
        setState("sel"); dialogSweep("ファイルツリー設定", find: finder9("FileTreeDialog")) { self.fileTreeSetting9() }; app.terminate()
    }

    /// 閉じた後、キーがまた元のダイアログに届くか（Esc で元のダイアログも閉じる）。OK・キャンセル・Esc・× の 4 通り。
    /// フォント・色は、OK なら変わり、ほかの閉じ方なら変わらないことも見る
    func testU103_BackToTheFirstDialog() {
        area = "u103-元のダイアログへ戻る"
        struct Case { let name: String; let first: String; let second: String; let label: String; let open: () -> Void }
        func dialog(_ id: String, _ path: [String]) -> XCUIElement { let d = dlgEl(id); if !d.exists { _ = menu(path); _ = waitFor(timeout: 5) { self.dlgEl(id).exists } }; return dlgEl(id) }
        func hit(_ d: XCUIElement, _ id: String) { let b = d.buttons[id].firstMatch; if b.exists && b.isEnabled { b.click() } }
        let cases = [
            Case(name: "共通設定 > ウィンドウ > 位置と大きさ", first: "CommonSettings", second: "WinSizeDialog", label: "") { self.press9("CommonSettings", "ウィンドウ", "IDC_BUTTON_WINSIZE") },
            Case(name: "共通設定 > タブバー > フォント", first: "CommonSettings", second: "フォント", label: "IDC_STATIC_TABFONT") { let w = self.page8("CommonSettings", "タブバー"); self.toggle(w.checkBoxes["IDC_CHECK_DispTabWnd"].firstMatch, to: true); self.press9("CommonSettings", "タブバー", "IDC_BUTTON_TABFONT") },
            Case(name: "共通設定 > 支援 > フォント", first: "CommonSettings", second: "フォント", label: "IDC_STATIC_KEYWORDHELPFONT") { self.press9("CommonSettings", "支援", "IDC_BUTTON_KEYWORDHELPFONT") },
            Case(name: "共通設定 > 強調キーワード > セット追加", first: "CommonSettings", second: "alert:キーワードのセット追加", label: "") { self.press9("CommonSettings", "強調キーワード", "IDC_BUTTON_ADDSET") },
            Case(name: "タイプ別設定 > カラー > 文字色", first: "TypeSettings", second: "カラー", label: "IDC_BUTTON_TEXTCOLOR") { self.press9("TypeSettings", "カラー", "IDC_BUTTON_TEXTCOLOR") },
            Case(name: "タイプ別設定 > カラー > 文字色統一", first: "TypeSettings", second: "SameColorDialog", label: "") { self.press9("TypeSettings", "カラー", "IDC_BUTTON_SAMETEXTCOLOR") },
            Case(name: "タイプ別設定 > カラー > 強調キーワードの選択", first: "TypeSettings", second: "KeywordSelectDialog", label: "") { self.press9("TypeSettings", "カラー", "IDC_BUTTON_KEYWORD_SELECT") },
            Case(name: "タイプ別設定 > カラー > 強調キーワードの設定", first: "TypeSettings", second: "KeywordSettingsDialog", label: "") { self.press9("TypeSettings", "カラー", "IDC_BUTTON_EDITKEYWORD") },
            Case(name: "印刷ページ設定 > フォント", first: "PrintSettingDialog", second: "フォント", label: "") { hit(dialog("PrintSettingDialog", ["ファイル", "印刷ページ設定..."]), "IDC_BUTTON_FONT_HEAD") },
            Case(name: "印刷ページ設定 > 設定名の変更", first: "PrintSettingDialog", second: "alert:設定名の変更", label: "") { hit(dialog("PrintSettingDialog", ["ファイル", "印刷ページ設定..."]), "IDC_BUTTON_EDITSETTINGNAME") },
            Case(name: "プロファイルマネージャ > 新規作成", first: "ProfileManagerDialog", second: "InputDialog", label: "") { hit(self.profileManager9(), "IDC_BUTTON_PROF_CREATE") },
            Case(name: "履歴の管理 > 追加", first: "FavoriteDialog", second: "InputDialog", label: "") {
                let d = dialog("FavoriteDialog", ["設定", "履歴の管理..."]); let tab = d.radioButtons["検索"].firstMatch; if tab.exists { tab.click(); usleep(300_000) }; hit(d, "IDC_BUTTON_ADD_FAVORITE") },
            Case(name: "ファイルツリー > 設定", first: "ファイルツリー", second: "FileTreeDialog", label: "") { self.fileTreeSetting9() },
        ]
        func pick(_ p: XCUIElement) -> String {	// フォントは大きさを 20 に、色は明るさを変える
            let size = p.comboBoxes.firstMatch.exists ? p.comboBoxes.firstMatch : p.textFields.firstMatch
            // macOS 27 のカラーパネルの明るさのつまみは adjust(toNormalizedSliderPosition:) が効かない（向きが分からない、と言って止まる）ので、つまみの 35 % の所を押す
            if p.sliders.firstMatch.exists { p.sliders.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.35)).click(); usleep(400_000); return "明るさ" }
            guard size.exists else { return "変えられない" }
            size.click(); size.typeKey("a", modifierFlags: .command); size.typeText("20"); size.typeKey(.tab, modifierFlags: []); usleep(400_000); return "大きさ 20"
        }
        for c in cases {
            setState("plain")
            for way in ["OK", "キャンセル", "Esc", "×"] {
                if app.state != .runningForeground { setState("plain") }
                c.open(); let opened = waitFor(timeout: 5) { self.box(c.second).exists }; let first = dlgEl(c.first), second = box(c.second)
                guard opened else { rec("\(c.name)：\(way)", "開く", "\(c.second) が出ない。窓口 \(titles)", false, shot: true); break }
                func value() -> String { c.label.isEmpty ? "" : (read8(first, c.label)) }
                let before = value(), image0 = c.second == "カラー" ? img8(first.buttons[c.label].firstMatch) : nil; var how = ""
                if c.second == "フォント" || c.second == "カラー" { how = pick(second) }
                if way == "OK" && (c.second == "InputDialog" || c.second.hasPrefix("alert:")) { second.textFields.firstMatch.typeText("u103") }
                if way == "OK" { _ = shot("u103-\(c.name)", second) }
                switch way {
                case "Esc": esc()
                case "×":
                    let x = second.buttons["_XCUI:CloseWindow"].firstMatch; if !x.exists { esc(); usleep(500_000); esc(); usleep(500_000); continue }	// × のない窓（入力の窓）
                    x.click()
                default:
                    let names = way == "OK" ? ["IDOK", "OK"] : ["IDCANCEL", "キャンセル"]
                    guard let b = names.lazy.map({ second.buttons[$0].firstMatch }).first(where: { $0.exists && $0.isHittable }) else { rec("\(c.name)：\(way)", "ボタンがある", "ない（\(second.buttons.allElementsBoundByIndex.map(ctlName))）", nil); esc(); usleep(500_000); esc(); usleep(500_000); continue }
                    b.click()
                }
                let closed = waitFor(timeout: 4) { !self.box(c.second).exists }; usleep(500_000)
                if app.dialogs.count + app.sheets.count > (["CommonSettings", "TypeSettings"].contains(c.first) ? 0 : 1), let m = message() { how += "、メッセージ「\(m)」"; _ = clickButton(["OK", "はい"]); usleep(400_000) }
                let after = value(); var changed = before == after ? "同じ" : "変わった（\(before)→\(after)）"
                if let a = image0, let b = img8(first.buttons[c.label].firstMatch) { changed = diff8(a, b).count > 20 ? "変わった" : "同じ" }
                esc(); let back = waitFor(timeout: 3) { !self.dlgEl(c.first).exists }
                let expectChange = !c.label.isEmpty && way == "OK" && !how.hasPrefix("変えられない")
                let valueOK = c.label.isEmpty || (changed.hasPrefix("変わった") == expectChange)
                rec("\(c.name)：\(way)", "閉じて、次の Esc は元のダイアログに届く（それも閉じる）\(c.label.isEmpty ? "" : "。値は\(expectChange ? "変わる" : "変わらない")")", "閉じた \(closed)、元のダイアログへ戻った \(back)、\(how)、値 \(changed)", closed && back && valueOK, shot: true)
                if !back { app.terminate(); setState("plain") }
            }
            app.terminate()
        }
    }

    /// S402：一覧で原版にあるキー操作（強調キーワードの Delete・Space、文字色統一の Space）
    func testU104_ListKeys() {
        area = "u104-一覧のキー"
        launch(newHome: true); newDoc("abc"); let w = page8("CommonSettings", "強調キーワード"), list = w.tables["IDC_LIST_KEYWORD_table"].firstMatch
        func count() -> String { read8(w, "IDC_STATIC_KEYWORD_COUNT") }
        let n0 = count(); list.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 30, dy: 30)).click(); usleep(300_000); _ = shot("u104-強調キーワード-選んだ", w)
        app.typeKey(" ", modifierFlags: []); let input = waitFor(timeout: 3) { self.box("alert:キーワード編集").exists }; if input { _ = shot("u104-Space", box("alert:キーワード編集")) }
        rec("強調キーワード：語を選んで Space", "キーワードの編集が開く（原版と同じ）", "開いた \(input)", input, shot: true); if input { esc(); usleep(500_000) }
        app.typeKey(XCUIKeyboardKey.delete.rawValue, modifierFlags: []); usleep(500_000); let n1 = count()
        rec("強調キーワード：語を選んで Delete", "消える（原版と同じ）", "\(n0) → \(n1)", n0 != n1, shot: true); esc(); usleep(500_000)
        press9("TypeSettings", "カラー", "IDC_BUTTON_SAMETEXTCOLOR"); let d = dlgEl("SameColorDialog"); _ = d.waitForExistence(timeout: 4); let t = d.tables["IDC_LIST_COLORS_table"].firstMatch
        t.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 60, dy: 10)).click(); usleep(300_000); func checks() -> [Int] { t.checkBoxes.allElementsBoundByIndex.prefix(5).map { $0.value as? Int ?? -1 } }
        let c0 = checks(); app.typeKey(" ", modifierFlags: []); usleep(500_000); let c1 = checks()
        rec("文字色統一：色を選んで Space", "チェックが切り替わる（原版と同じ）", "\(c0) → \(c1)", c0 != c1, shot: true); _ = shot("u104-文字色統一", d); app.terminate()
    }

    /// S404：Mac の言語が日本語・英語・簡体字中国語のどれでもないとき、App の字（英語になる）と macOS の部分（メニューの一部・「開く」・「フォント」）の言語がそろっているか
    func testU105_OtherLanguages() {
        area = "u105-ほかの言語"
        func kana(_ s: String) -> Bool { s.unicodeScalars.contains { (0x3041...0x30FF).contains($0.value) } }
        for langs in ["(ja-JP)", "(en-US)", "(zh-Hans-CN)", "(ko-KR)", "(zh-Hant-TW)", "(fr-FR)", "(fr-FR, en-FR)", "(de-DE, ja-JP)"] {
            app?.terminate(); denyLocalNetworkPrompt(); home = "r6-\(UUID().uuidString.prefix(6))"
            app = XCUIApplication()
            app.launchArguments = ["-SakuraUITesting", "YES", "-ApplePersistenceIgnoreState", "YES", "-AppleLanguages", langs, "-SakuraUITestingHome", home]
            app.launch(); _ = editor.waitForExistence(timeout: 15); sleep(1)
            let japanese = langs.contains("ja"), want = japanese ? "日本語でそろう" : "日本語が混ざらない"
            // メニュー：1 回の書き出しから全部の項目の名前を拾う（1 つずつ開かない）
            let dump = app.menuBars.firstMatch.debugDescription
            let names = dump.components(separatedBy: "title: '").dropFirst().compactMap { $0.components(separatedBy: "'").first }.filter { !$0.isEmpty }
            let bars = app.menuBars.menuBarItems.allElementsBoundByIndex.map(\.title), mixed = names.filter { kana($0) != japanese && (kana($0) || $0.unicodeScalars.allSatisfy { $0.value < 128 }) }
            line(["menu", langs, "\(names.count)", bars.joined(separator: " | "), mixed.joined(separator: " | ")])
            rec("\(langs)：メニュー \(names.count) 項目", want, "メニューバー \(bars)、日本語の項目 \(names.filter(kana).prefix(12))（\(names.filter(kana).count)）", japanese ? names.filter(kana).count > 50 : names.filter(kana).isEmpty, shot: true)
            // 「開く」のパネル：macOS が作る。ボタンの名前だけ書く（フォルダーの名前は書かない）
            key("o", .command); let ok = app.buttons["OKButton"].firstMatch; _ = ok.waitForExistence(timeout: 8)
            let panel = ["OKButton", "CancelButton"].map { app.buttons[$0].firstMatch }.filter(\.exists).map { $0.title.isEmpty ? $0.label : $0.title }
            _ = shot("u105-\(langs)-開く-PANEL", app.dialogs.firstMatch.exists ? app.dialogs.firstMatch : nil); esc(); sleep(1)
            rec("\(langs)：「開く」のパネルのボタン", want, "\(panel)", panel.isEmpty ? nil : panel.allSatisfy { kana($0) == japanese }, shot: false)
            // 「フォント」のパネル：共通設定 > 支援 から（ページの名前は言葉で変わるので、並びの 16 番目）
            key(",", .command); let w = app.windows["CommonSettings"]; _ = w.waitForExistence(timeout: 6)
            let pages = w.staticTexts.matching(NSPredicate(format: "identifier BEGINSWITH 'CommonSettingsPage_'")); if pages.count > 15 { pages.element(boundBy: 15).click(); usleep(600_000) }
            let b = w.buttons["IDC_BUTTON_KEYWORDHELPFONT"].firstMatch; _ = shot("u105-\(langs)-支援", w)
            if b.exists {
                let before = Set(titles); b.click(); sleep(2)
                let p = app.dialogs.allElementsBoundByIndex.first { !before.contains($0.title) && $0.identifier != "CommonSettings" } ?? app.windows.allElementsBoundByIndex.first { !before.contains($0.title) && $0.identifier != "CommonSettings" }
                let words = p.map { [$0.title] + $0.buttons.allElementsBoundByIndex.map(\.title) + $0.staticTexts.allElementsBoundByIndex.prefix(8).map { ($0.value as? String) ?? $0.label } }?.filter { !$0.isEmpty } ?? []
                if let p { _ = shot("u105-\(langs)-フォント", p) }
                rec("\(langs)：「フォント」のパネル", want, "\(words)", words.isEmpty ? nil : japanese ? words.contains(where: kana) : !words.contains(where: kana), shot: false); esc(); usleep(500_000)
            } else { rec("\(langs)：「フォント」のパネル", want, "ボタンが見つからない（ページ \(pages.count)）", nil) }
            esc(); app.terminate()
        }
    }

    /// S405：macOS の「自動でスペルを修正」「テキストの置き換え」「スマート引用符」などが全部オンでも、欄に打った字がそのまま残るか
    func testU106_TypedTextIsNotCorrected() {
        area = "u106-打った字のまま"
        let on = ["NSAutomaticSpellingCorrectionEnabled", "NSAutomaticTextReplacementEnabled", "NSAutomaticPeriodSubstitutionEnabled", "NSAutomaticCapitalizationEnabled", "NSAutomaticQuoteSubstitutionEnabled",
                  "NSAutomaticDashSubstitutionEnabled", "NSAutomaticInlinePredictionEnabled"].flatMap { ["-" + $0, "YES"] }
        let words = ["teh ", "i recieve wierd things ", "omw ", "\"a\" -- 'b' ... ", "one  two. three ", "(c) 1/2 ", "looking forward to hearing from y"]
        func type(_ name: String, _ field: XCUIElement) {
            guard field.exists, field.isHittable, field.isEnabled else { rec(name, "打てる", "欄がない・押せない", nil, shot: true); return }
            var bad: [String] = []
            for w in words {
                field.click(); field.typeKey("a", modifierFlags: .command); field.typeKey(.delete, modifierFlags: []); field.typeText(w); usleep(1_300_000)
                let got = field.value as? String ?? "（読めない）"; if got != w { bad.append("「\(w)」→「\(got)」") }
                line(["typed", name, w, got])
            }
            // 予測の字が薄く出ていても、Tab は次の欄へ移るだけ（字は増えない）
            _ = shot("u106-\(name)-Tab の前"); field.typeKey(.tab, modifierFlags: []); usleep(500_000); let after = field.value as? String ?? ""
            if after != words.last! { bad.append("Tab の後「\(after)」") }
            rec(name, "打った字のまま", bad.isEmpty ? "\(words.count) 通りと Tab の後、どれも同じ" : bad.joined(separator: "、"), bad.isEmpty, shot: true)
        }
        // この Mac のふだんの設定のまま（起動の引数で変えない）
        launch(newHome: true); newDoc(""); key("f", .command); type("ふだんの設定：検索", app.comboBoxes["findText"].firstMatch); app.terminate()
        launch(on, newHome: true); newDoc("")
        var bad: [String] = []; for w in words { app.typeText(w); usleep(900_000); let got = text; if !got.hasSuffix(w) { bad.append("「\(w)」→「\(got.suffix(w.count + 8))」") } }
        rec("編集画面", "打った字のまま", bad.isEmpty ? "どれも同じ" : bad.joined(separator: "、"), bad.isEmpty, shot: true); resetSel()
        key("f", .command); type("検索", app.comboBoxes["findText"].firstMatch); esc(); usleep(500_000)
        key("r", .command); type("置換前", app.comboBoxes["replaceText"].firstMatch); type("置換後", app.comboBoxes["replaceText2"].firstMatch); esc(); usleep(500_000)
        _ = menu(["検索", "Grep..."]); sleep(1); for id in ["IDC_COMBO_TEXT", "IDC_COMBO_FILE", "IDC_COMBO_FOLDER"] { type("Grep \(id)", app.comboBoxes[id].firstMatch) }; esc(); usleep(500_000)
        profileManager9().buttons["IDC_BUTTON_PROF_CREATE"].firstMatch.click(); usleep(800_000)
        type("名前を入れるダイアログ", dlgEl("InputDialog").textFields["IDC_EDIT_INPUT1"].firstMatch); esc(); usleep(400_000); esc(); usleep(400_000)
        let w = page8("CommonSettings", "マクロ"); type("共通設定 > マクロ > 名前", w.textFields["IDC_MACRONAME"].firstMatch); esc(); usleep(500_000)
        _ = menu(["ヘルプ", "ヘルプ目次"]); sleep(2); let h = app.windows["HelpWindow"]; type("ヘルプの検索", h.searchFields.firstMatch); app.terminate()
        // 対照：同じ設定で macOS の テキストエディット に打つと変わるか（GitHub の機械でだけ。shin の Mac では開かない）
        guard Self.dir.path.contains("/Users/runner/") else { return }
        let edit = XCUIApplication(bundleIdentifier: "com.apple.TextEdit"); edit.launchArguments = ["-ApplePersistenceIgnoreState", "YES", "-NSShowAppCentricOpenPanelInsteadOfUntitledFile", "NO"] + on; edit.launch(); sleep(2)
        if !edit.textViews.firstMatch.exists { edit.typeKey("n", modifierFlags: .command); sleep(2) }
        let v = edit.textViews.firstMatch; guard v.exists else { rec("対照：テキストエディット", "開く", "開かない", nil); edit.terminate(); return }
        var got: [String] = []; for w in words { v.click(); v.typeKey("a", modifierFlags: .command); v.typeKey(.delete, modifierFlags: []); v.typeText(w); usleep(1_300_000); got.append("「\(w)」→「\(v.value as? String ?? "?")」") }
        rec("対照：テキストエディット（同じ設定）", "どれかは変わる（確かめ方が効いている）", got.joined(separator: "、"), nil); edit.terminate()
    }

    /// S406：設定画面の「フォント...」：字体面板で書体・大きさを選んで OK → 横の字（値）が変わるか。「何も選ばない」の結果と比べる
    func testU107_FontPanelInSettings() {
        area = "u107-設定のフォント"
        func printPage() { let id = "PrintSettingDialog"; if !dlgEl(id).exists { _ = menu(["ファイル", "印刷ページ設定..."]); _ = waitFor(timeout: 5) { self.dlgEl(id).exists } }; let b = dlgEl(id).buttons["IDC_BUTTON_FONT_HEAD"].firstMatch; if b.exists { b.click() } }
        let places: [(name: String, first: String, label: String, open: () -> Void)] = [
            ("共通設定 > 支援", "CommonSettings", "IDC_STATIC_KEYWORDHELPFONT", { self.press9("CommonSettings", "支援", "IDC_BUTTON_KEYWORDHELPFONT") }),
            ("タイプ別設定 > スクリーン", "TypeSettings", "IDC_STATIC_TYPEFONT", { self.press9("TypeSettings", "スクリーン", "IDC_BUTTON_TYPEFONT") }),
            ("印刷ページ設定 > ヘッダー", "PrintSettingDialog", "IDC_STATIC_FONT_HEAD", printPage),
        ]
        for p in places {
            var base = ""
            for way in ["何も選ばない", "書体", "大きさを打って Tab", "大きさを打って Return", "大きさを打って OK"] {
                setState("plain"); p.open()
                guard waitFor(timeout: 6, { self.dlgEl("フォント").exists || self.dlgEl("Fonts").exists }) else { rec("S406 \(p.name)：\(way)", "字体面板が開く", "開かない。窓口 \(titles)", false, shot: true); app.terminate(); continue }
                let panel = dlgEl("フォント").exists ? dlgEl("フォント") : dlgEl("Fonts"); var note = ""
                if way == "書体" {	// 見えている行のうち、いま選んでいない書体を、本物のクリックで選ぶ
                    let list = panel.outlines.firstMatch.exists ? panel.outlines.firstMatch : panel.tables.firstMatch, seen = list.frame.intersection(panel.frame)
                    let names = list.staticTexts.allElementsBoundByIndex.filter { seen.insetBy(dx: 0, dy: 12).contains(CGPoint(x: $0.frame.midX, y: $0.frame.midY)) }
                    let now = read8(dlgEl(p.first), p.label); func title(_ e: XCUIElement) -> String { (e.value as? String) ?? e.label }
                    if let e = names.first(where: { title($0) == "Helvetica" }) ?? names.first(where: { title($0).count > 3 && !now.hasPrefix(title($0)) }) { note = "選んだ「\(title(e))」"; e.click() } else { note = "選べる行がない（\(names.map(title))）" }
                    usleep(700_000)
                } else if way.hasPrefix("大きさ") {
                    let size = panel.comboBoxes.firstMatch.exists ? panel.comboBoxes.firstMatch : panel.textFields.firstMatch; size.click(); size.typeKey("a", modifierFlags: .command); size.typeText("23")
                    if way.hasSuffix("Tab") { size.typeKey(.tab, modifierFlags: []) } else if way.hasSuffix("Return") { size.typeKey(.return, modifierFlags: []) }; usleep(700_000); note = "欄「\(panel.exists ? (size.value as? String ?? "?") : "面板は閉じた")」"
                }
                if way != "大きさを打って Return" { _ = shot("u107-\(p.name)-\(way)", panel) }
                if panel.exists, let b = ["OK"].lazy.map({ panel.buttons[$0].firstMatch }).first(where: { $0.exists }) { b.click() }
                let closed = waitFor(timeout: 4) { !panel.exists }; usleep(500_000); let after = read8(dlgEl(p.first), p.label)
                if way == "何も選ばない" { base = after; rec("S406 \(p.name)：\(way)（比べる元）", "面板が閉じる", "閉じた \(closed)、値「\(after)」", closed) }
                else { rec("S406 \(p.name)：\(way)", "選んだものが入る（値が変わる）", "\(note)、閉じた \(closed)、値「\(base)」→「\(after)」", closed && after != base, shot: true) }
                esc(); usleep(400_000); app.terminate()
            }
        }
    }

    /// App に頼む（UITesting.swift の spacePasteboardName）。返事の値
    private func ask9(_ command: String) -> [String: String] {
        let board = NSPasteboard(name: NSPasteboard.Name("jp.sakura-editor.uitesting.space")); board.clearContents(); board.setString(command, forType: .string)
        guard waitFor(timeout: 8, { board.string(forType: .string)?.hasPrefix("DONE") == true }) else { return ["error": "返事がない"] }
        return Dictionary((board.string(forType: .string) ?? "").split(separator: " ").dropFirst().compactMap { part in let kv = part.split(separator: "=", maxSplits: 1).map(String.init); return kv.count == 2 ? (kv[0], kv[1]) : nil }, uniquingKeysWith: { $1 })
    }

    /// S408：macOS の「窓口の復元」。Mac を再起動して「再ログイン時にウインドウを再度開く」とき、システム設定で「App を終了するときにウインドウを閉じる」がオフのとき、App が落ちた後。
    /// ほかの測試はいつも -ApplePersistenceIgnoreState YES で動かすので、ここでだけ試す（-NSQuitAlwaysKeepsWindows は起動の引数なので、システムの設定は変えない）
    func testU108_WindowRestoration() {
        area = "u108-窓口の復元"
        let id = "com.hanagumo.texteditor.autotest"
        func start(_ extra: [String], keep: Bool = true) {
            denyLocalNetworkPrompt(); app = XCUIApplication()
            app.launchArguments = ["-SakuraUITesting", "YES", "-NSQuitAlwaysKeepsWindows", keep ? "YES" : "NO", "-AppleLanguages", "(ja)", "-SakuraUITestingHome", home] + extra
            app.launch(); _ = editor.waitForExistence(timeout: 10); sleep(3)
        }
        /// 終わらせる（⌘Q、または強制終了）。終わったかはプロセスだけを見る
        func end(_ way: String) -> Bool {
            guard let pid = NSRunningApplication.runningApplications(withBundleIdentifier: id).first(where: { !$0.isTerminated })?.processIdentifier else { return true }
            if way == "⌘Q" { key("q", .command) } else { sleep(3); app.terminate() }
            return waitFor(timeout: 10) { !(kill(pid, 0) == 0 || errno == EPERM) }
        }
        /// 新しい HOME で、前の場面の窓口が残っていないところから始める（保存された窓口は HOME ではなく App ごと。残していたので、(無題) だけの場面に前の 3 つが出てきた）
        func fresh() { app?.terminate(); home = "r6-\(UUID().uuidString.prefix(6))"; start([], keep: false); _ = end("⌘Q") }
        func look() -> [String] { editorWindows9().map { "\($0.title) 〔\(Int($0.frame.minX)),\(Int($0.frame.minY)) \(Int($0.frame.width))×\(Int($0.frame.height))〕" }.sorted() }
        func tabCount() -> Int { tabList8().count }
        func others() -> [String] { (app.dialogs.allElementsBoundByIndex + app.windows.allElementsBoundByIndex).filter { !$0.textViews["editor"].exists }.map { $0.identifier.isEmpty ? $0.title : $0.identifier } }
        let files = ["a", "b", "c"].map { n in write("u108-\(n).txt", Data((1...60).map { "\(n) \($0)\n" }.joined().utf8)) }
        for tabs in [false, true] {
            for way in ["⌘Q", "強制終了"] {
                fresh(); let name = "\(tabs ? "タブ" : "窓")・\(way)", extra = tabs ? ["-SakuraUITestingSettings", Self.tabs8] : []
                start(extra); for f in files { _ = openViaPanel(f); usleep(500_000) }
                goLine(40); let place = rowCol, before = look(), tabsBefore = tabCount(); _ = shot("u108-\(name)-1-前")
                // 「開く」の動きの間だけ macOS が上げる段（level 1）が、まれに戻らないまま残る：いつもほかの窓口の前に出てしまう
                sleep(2); let layers = cgWindows().filter { $0.frame.height > 200 }.map(\.layer), first = window.title
                rec("\(name)：開いた後の窓口の段と、いちばん手前", "どれも 0、u108-c.txt", "\(layers)、\(first)", layers.allSatisfy { $0 == 0 } && first.hasPrefix("u108-c.txt"))
                guard end(way) else { rec("\(name)：終わる", "終わる", "10 秒たっても終わらない", false, shot: true); app.terminate(); continue }
                start(extra); let after = look()
                rec("\(name)：窓口", "前と同じ \(before)（タブ \(tabsBefore)）", "\(after)（タブ \(tabCount())）、ほかの窓口 \(others())", after == before && tabCount() == tabsBefore, shot: true)
                guard editor.exists else { continue }
                rec("\(name)：手前の窓口とカーソル", "u108-c.txt の \(place)", "\(window.title) の \(rowCol)", window.title.hasPrefix("u108-c.txt") && rowCol == place)
                // そのまま打てるか（クリックしない）、保存できるか（沙盒の許可が残っているか）
                let old = text; app.typeText("Z"); usleep(500_000); let typed = text
                rec("\(name)：クリックしないで打つ", "手前の窓口に 1 字入る", typed.count == old.count + 1 ? "入った" : "\(old.count) 字 → \(typed.count) 字、窓口 \(look())", typed.count == old.count + 1, shot: true)
                key("s", .command); sleep(1); let title = window.title, saved = files.map { ((try? String(contentsOf: $0, encoding: .utf8)) ?? "").contains("Z") }
                rec("\(name)：⌘S", "ファイルに入る", "ファイル \(saved)、題名「\(title)」、出た窓口 \(app.dialogs.count + app.sheets.count)", saved.contains(true) && app.sheets.count == 0, shot: true); esc()
                // ⌘N・⌘W がふつうに使えるか
                let n = editorWindows9().count, m = tabCount(); key("n", .command); sleep(2); let plus = editorWindows9().count, plusTabs = tabCount(); key("w", .command); sleep(2)
                rec("\(name)：⌘N → ⌘W", "1 つ増えて、元に戻る", "窓口 \(n) → \(plus)（タブ \(plusTabs)）→ \(editorWindows9().count)（タブ \(tabCount())）", tabs ? plusTabs == m + 1 && tabCount() == m : plus == n + 1 && editorWindows9().count == n, shot: true)
                app.terminate()
                // 次の場面のためにファイルを元に戻す（App が終わってから：開いている間に書き換えると「外部で変更されています」の確認が出て、⌘N が効かない）
                for f in files { try? Data((1...60).map { "\(f.lastPathComponent.prefix(6).suffix(1)) \($0)\n" }.joined().utf8).write(to: f) }
            }
        }
        // 再ログインのとき：macOS が App を後ろで起動する。窓口は動かしておく（初めの位置のままだと、位置を忘れてもわからない）
        for tabs in [false, true] {
            fresh(); let name = "\(tabs ? "タブ" : "窓")・後ろで起動", extra = tabs ? ["-SakuraUITestingSettings", Self.tabs8 + ";KeyBind/KeyBind[018]#1=31340"] : []	// F8＝次のウィンドウ
            start(extra); for f in files { _ = openViaPanel(f); usleep(500_000) }
            let bar = window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0)).withOffset(CGVector(dx: 0, dy: 14))
            let still = look(); bar.click(forDuration: 0.3, thenDragTo: bar.withOffset(CGVector(dx: 170, dy: -60))); sleep(1)	// macOS の press(forDuration:thenDragTo:) はマウスの事件を送らない
            let before = look(), tabsBefore = tabCount(), front = window.title; _ = shot("u108-\(name)-1-前")
            rec("\(name)：窓口を動かした", "\(still) と違う位置", "\(before)", before != still)
            guard let path = NSRunningApplication.runningApplications(withBundleIdentifier: id).first(where: { !$0.isTerminated })?.bundleURL?.path else { rec("\(name)：測試版の場所", "分かる", "分からない", false); continue }
            guard end("⌘Q") else { rec("\(name)：終わる", "終わる", "10 秒たっても終わらない", false, shot: true); app.terminate(); continue }
            let reply = mover8("launch", path, app.launchArguments.joined(separator: "\t"))
            guard reply == "OK", waitFor(timeout: 15, { NSRunningApplication.runningApplications(withBundleIdentifier: id).contains { !$0.isTerminated && $0.isFinishedLaunching } }) else { rec("\(name)：起動", "起動する", reply, nil); continue }
            sleep(5)
            // XCUIApplication では見ない：launch() で起動した App でないと「動いていない」とされる（activate() はもう 1 つ起動してしまう）。窓口の一覧と、App の返事（UITesting.swift）で見る
            let pid = NSRunningApplication.runningApplications(withBundleIdentifier: id).first { !$0.isTerminated }.map { Int($0.processIdentifier) }
            func boxes() -> [String] {
                ((CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]) ?? []).filter { ($0[kCGWindowOwnerPID as String] as? Int) == pid && (($0[kCGWindowLayer as String] as? Int) ?? 99) < 20 }
                    .compactMap { ($0[kCGWindowBounds as String] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) } }.filter { $0.width > 200 && $0.height > 100 }.map { "〔\(box9($0))〕" }.sorted()
            }
            func seen(_ reply: [String: String]) -> [String] { (reply["windows"] ?? "").components(separatedBy: ";").map { $0.components(separatedBy: "|") }.filter { $0.count > 2 && $0[2] == "1" }.map { $0[0].replacingOccurrences(of: "_", with: " ") }.sorted() }
            let places = before.map { "〔" + $0.components(separatedBy: "〔").last! }.sorted(), now = ask9("status")
            rec("\(name)：画面に出ている窓口", "前と同じ所：\(before)", "\(boxes())（App は\(now["active"] == "1" ? "手前" : "後ろ")）", boxes() == places)
            // App の返事の題名には、macOS がアクセシビリティの題名に足す副題（ – UTF-8）が付かない。タブを使わないときのタブの数は -1
            let names = before.map { $0.components(separatedBy: " 〔").first!.components(separatedBy: " – ").first! }.sorted()
            rec("\(name)：窓口とタブ", "前と同じ：タブ \(tabs ? "\(tabsBefore)" : "なし")、見えているのは \(names)", "タブ \(now["tabs"] ?? "?")、見えているのは \(seen(now))",
                seen(now) == names && (!tabs || now["tabs"] == "\(tabsBefore)") && seen(now).contains(front.components(separatedBy: " – ").first!))
            if tabs {
                var got: [String] = []; for i in 0..<3 { let r = ask9("tab \(i)"); sleep(1); got += [(r["error"] ?? ""), seen(ask9("status")).joined(separator: "・"), boxes().joined()].filter { !$0.isEmpty } }
                rec("\(name)：タブを替える", "3 つとも同じ所に 1 つずつ", "\(got)", got.count == 6 && Set(got.enumerated().filter { $0.offset % 2 == 1 }.map(\.element)) == Set(places) && Set(got.enumerated().filter { $0.offset % 2 == 0 }.map(\.element)).count == 3)
            }
            _ = ask9("terminate"); _ = waitFor(timeout: 10) { pid.map { kill(pid_t($0), 0) != 0 && errno != EPERM } ?? true }
        }
        // 復元と同時にファイルを開く（保存された窓口があるときに、そのファイルをもう 1 度開く）
        fresh(); start([]); for f in files { _ = openViaPanel(f); usleep(500_000) }
        _ = end("⌘Q"); start([files[0].path]); rec("復元と、起動の引数で同じファイル", "a が 2 つにならない", "\(look())", editorWindows9().filter { $0.title.hasPrefix("u108-a.txt") }.count == 1, shot: true)
        // (無題)・ダイアログ・ヘルプ・アウトプット・Grep の結果を開いたまま終わる
        fresh(); start([]); _ = end("⌘Q"); start([]); rec("(無題) だけ", "(無題) が 1 つ", "\(look())、ほか \(others())", editorWindows9().count == 1, shot: true)
        fresh(); start([]); _ = openViaPanel(files[0]); key("f", .command); sleep(1); _ = menu(["検索", "アウトライン解析..."]); sleep(1); _ = menu(["ヘルプ", "ヘルプ目次"]); sleep(2)
        let open = others(); _ = end("⌘Q"); start([]); rec("検索・アウトライン・ヘルプを開いたまま", "編集の窓口だけ戻る（1 つ）", "前 \(open) → 後 \(look())、ほか \(others())", editorWindows9().count == 1, shot: true)
        fresh(); start([]); _ = menu(["ウィンドウ", "アウトプット"]); sleep(1); let output = titles; _ = end("⌘Q"); start([])
        rec("アウトプットを開いたまま", "前にあった窓口か、(無題) が 1 つ", "前 \(output) → 後 \(look())、ほか \(others())", nil, shot: true)
        fresh(); start(["-GREPMODE", "-GKEY=u108", "-GFILE=u108-*.txt", "-GFOLDER=\(files[0].deletingLastPathComponent().path)", "-GOPT=P"]); let grep = titles; _ = end("⌘Q"); start([])
        rec("Grep の結果だけ", "(無題) が 1 つ", "前 \(grep) → 後 \(look())、ほか \(others())", nil, shot: true)
        // ふつうの設定（終わるときに窓口を閉じる）：何も戻らない
        fresh(); start([], keep: false); _ = openViaPanel(files[0]); _ = end("⌘Q"); start([], keep: false)
        rec("ふつうの設定で ⌘Q", "戻らない：(無題) が 1 つ", "\(look())", editorWindows9().count == 1 && window.title.hasPrefix("(無題)"), shot: true); app.terminate()
    }

    /// Finder の「ファイル > プリント」（書類を印刷する Apple イベント）：印刷の画面が出るか、印刷できないと知らせるか
    func testU110_PrintFromFinder() {
        area = "u110-Finder からプリント"; let id = "com.hanagumo.texteditor.autotest"
        launch([], newHome: true); guard let appURL = NSRunningApplication.runningApplications(withBundleIdentifier: id).first?.bundleURL else { rec("測試版の場所", "分かる", "分からない", false); return }
        for (what, running) in [("App が動いているとき", true), ("App が動いていないとき", false)] {
            if !running { app.terminate(); _ = waitFor(timeout: 8) { NSRunningApplication.runningApplications(withBundleIdentifier: id).allSatisfy(\.isTerminated) } }
            let url = write("u110-\(running).txt", Data("印刷する文書\n2 行目\n".utf8)), c = NSWorkspace.OpenConfiguration(), done = expectation(description: "print"); c.activates = true; c.isForPrinting = true; var err = ""
            NSWorkspace.shared.open([url], withApplicationAt: appURL, configuration: c) { _, e in err = e.map { "\($0)" } ?? ""; done.fulfill() }; wait(for: [done], timeout: 20); sleep(4)
            // 印刷だけのために起動した App は、印刷が終わると macOS が終わらせる（動いていない App を XCTest で見ると測試が止まるので、窓口の一覧だけで 8 秒見る）
            if !running {
                var seen: [String] = []; let start = Date()
                while Date().timeIntervalSince(start) < 8 {
                    let pid = NSRunningApplication.runningApplications(withBundleIdentifier: id).first { !$0.isTerminated }.map { Int($0.processIdentifier) }
                    let boxes = pid.map { p in ((CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]) ?? []).filter { ($0[kCGWindowOwnerPID as String] as? Int) == p && (($0[kCGWindowLayer as String] as? Int) ?? 99) < 20 }
                        .compactMap { ($0[kCGWindowBounds as String] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) } }.filter { $0.width > 100 && $0.height > 60 }.map { box9($0) } }
                    let now = boxes.map { "窓口 \($0)" } ?? "App は終わっている"; if seen.last?.hasSuffix(now) != true { seen.append(String(format: "%.1f 秒 ", Date().timeIntervalSince(start) + 4) + now) }; usleep(250_000)
                }
                rec("Finder の「プリント」：\(what)", "印刷の画面が出る（または、印刷できないと知らせる）", "\(seen.joined(separator: " → ")) \(err)", false); continue
            }
            let b = XCUIApplication(bundleIdentifier: id), titles = b.windows.allElementsBoundByIndex.map(\.title), asks = b.dialogs.count + b.sheets.count, preview = b.descendants(matching: .any)["PrintPreview"].exists
            _ = shot("u110-\(running ? "動いている" : "動いていない")", b.windows.firstMatch)
            rec("Finder の「プリント」：\(what)", "印刷の画面が出る（または、印刷できないと知らせる）", "窓口 \(titles)、パネル・確認 \(asks)、プレビュー \(preview) \(err)", asks > 0 || preview)
        }
        XCUIApplication(bundleIdentifier: id).terminate()
    }

    /// 「検索」の欄に式を打つと、macOS 15 以降の「計算の結果」が薄く出て、空白で入ってしまわないか（ふだんの設定のまま）
    func testU111_MathInFields() {
        area = "u111-入力欄の計算の結果"; launch(newHome: true); newDoc("12+34= 1/2 + 3 = \n"); key("f", .command); let f = app.comboBoxes["findText"].firstMatch
        for w in ["12+34= ", "x = 3*4= ", "1/2 + 3 = ", "10%= "] {
            f.click(); f.typeKey("a", modifierFlags: .command); f.typeKey(.delete, modifierFlags: []); f.typeText(String(w.dropLast())); usleep(1_500_000); _ = shot("u111-\(w.filter { $0.isNumber })-空白の前")
            let before = f.value as? String ?? "?"; f.typeText(" "); usleep(900_000); let got = f.value as? String ?? "?"
            rec("検索の欄「\(w)」", "打った字のまま", "空白の前「\(before)」、後「\(got)」", got == w, shot: true)
        }
        app.terminate()
    }

    /// S410：「常に手前に表示」にした窓口から開いたダイアログが、編集の窓口の後ろに隠れないか。
    /// 順番は CGWindowListCopyWindowInfo（手前から並ぶ。許可は要らない・画面は撮らない）で見る。はじめに「ふつう」（対照）でも確かめる
    func testU112_DialogsOverTopMostWindow() {
        area = "u112-常に手前に表示とダイアログ"
        let items: [(name: String, path: [String], floats: Bool)] = [
            ("検索", ["検索", "検索..."], true), ("置換", ["検索", "置換..."], true), ("Grep", ["検索", "Grep..."], false), ("アウトライン解析", ["検索", "アウトライン解析..."], true), ("指定行へジャンプ", ["検索", "指定行へジャンプ..."], true),
            ("ファイルツリー", ["検索", "ファイルツリー"], true), ("DIFF差分表示", ["検索", "DIFF差分表示..."], false), ("キーワードを指定してタグジャンプ", ["検索", "キーワードを指定してタグジャンプ..."], false),
            ("タイプ別設定一覧", ["設定", "タイプ別設定一覧..."], false), ("タイプ別設定", ["設定", "タイプ別設定..."], false), ("共通設定", ["設定", "共通設定..."], false), ("履歴の管理", ["設定", "履歴の管理..."], false),
            ("文字コードセット指定", ["設定", "文字コードセット指定..."], false), ("ウィンドウ一覧表示", ["ウィンドウ", "ウィンドウ一覧表示..."], false), ("印刷ページ設定", ["ファイル", "印刷ページ設定..."], false),
            ("ヘルプ目次", ["ヘルプ", "ヘルプ目次"], false), ("バージョン情報", ["ヘルプ", "バージョン情報"], false)]
        for top in [false, true] {
            var bad: [String] = [], good: [String] = [], covered: [String] = []
            for item in items {
                _ = openPathLaunch(write("u112.cpp", Data("int main() {\n\treturn 0;\n}\n".utf8)), []); editor.click(); if top { _ = menu(["ウィンドウ", "常に手前に表示"]); sleep(1) }
                let pid = Int(NSRunningApplication.runningApplications(withBundleIdentifier: "com.hanagumo.texteditor.autotest").first { !$0.isTerminated }?.processIdentifier ?? 0)
                func list() -> [(id: Int, layer: Int, box: CGRect)] {
                    ((CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]) ?? []).compactMap { d in
                        guard (d[kCGWindowOwnerPID as String] as? Int) == pid, ((d[kCGWindowAlpha as String] as? Double) ?? 1) > 0.05, let n = d[kCGWindowNumber as String] as? Int, let layer = d[kCGWindowLayer as String] as? Int, layer < 20,
                              let b = (d[kCGWindowBounds as String] as? NSDictionary).flatMap({ CGRect(dictionaryRepresentation: $0) }), b.width > 100, b.height > 60 else { return nil }
                        return (n, layer, b)
                    }
                }
                guard let edit = list().first else { rec("\(item.name)", "編集の窓口が見える", "ない", false); app.terminate(); continue }
                _ = menu(item.path); sleep(2); let now = list(), what = "\(item.name)"
                guard let e = now.firstIndex(where: { $0.id == edit.id }), let d = now.firstIndex(where: { $0.id != edit.id }) else { bad.append("\(what)：開いた窓口が見つからない（\(now.count)）"); _ = shot("u112-\(top ? "手前" : "ふつう")-\(item.name)", window); app.terminate(); continue }
                if d < e { good.append(what) } else { bad.append("\(what)（段 \(now[d].layer)、編集 \(now[e].layer)、重なり \(now[d].box.intersects(now[e].box))）") }
                if top { _ = shot("u112-手前-\(item.name)", window) }
                // いつも編集の窓口の上にあるはずのもの：編集の窓口をクリックしても隠れないか
                if item.floats, d < e {
                    window.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.86)).click(); usleep(800_000); let after = list()
                    if let e2 = after.firstIndex(where: { $0.id == edit.id }), let d2 = after.firstIndex(where: { $0.id == now[d].id }), d2 > e2 { covered.append(what); _ = shot("u112-手前-\(item.name)-クリックの後", window) }
                }
                app.terminate()
            }
            rec("S410 \(top ? "「常に手前に表示」の窓口" : "ふつうの窓口（対照）")から開く", "ダイアログが編集の窓口の前に出る", "前 \(good.count) 種 \(good)、後ろ \(bad.count) 種 \(bad)", bad.isEmpty)
            rec("S410 \(top ? "「常に手前に表示」の窓口" : "ふつうの窓口（対照）")：編集の窓口をクリックした後", "検索・置換・アウトラインなどは上に残る", covered.isEmpty ? "残る" : "隠れた \(covered)", covered.isEmpty)
        }
    }
    /// S424：シート（保存・印刷のパネル、保存するかの確認、指定行へジャンプ、文字コードの指定）が出ている間の、メニューの項目と ⌘ のキー。
    /// ① 各メニューの使える項目を書き出す（シートがないときと比べる） ② シートの中で ⌘Z・⌘E などを押して、後ろの文書が変わらない・固まらない・落ちない。
    /// クリップボードは人のものなので、保存のパネルの中では ⌘X・⌘C・⌘V を押さない。TEST_RUNNER_U115_ONLY で場面を選べる（英語のコンマで区切る）
    func testU115_MenusUnderSheets() {
        area = "u115-シートが出ている間のメニュー"; let id = "com.hanagumo.texteditor.autotest", url = write("u115.txt", Data("one two\nthree\nfour\n".utf8)), only = ProcessInfo.processInfo.environment["U115_ONLY"] ?? ""
        func alive() -> Bool { NSRunningApplication.runningApplications(withBundleIdentifier: id).contains { !$0.isTerminated } }
        func sheets() -> Int { app.sheets.count + app.dialogs.count }
        func body() -> String { editor.exists ? esc_(text) : "（編集画面がない）" }
        func start() { _ = openPathLaunch(url); editor.click(); key(XCUIKeyboardKey.pageUp.rawValue, .command); key("x"); usleep(500_000) }
        /// 印刷のパネルは印刷プレビューの上に出る：プレビューを閉じて（⇧⌘P）、編集画面に戻る
        func back() { if alive(), sheets() == 0, !editor.exists { key("p", [.command, .shift]); _ = waitFor(timeout: 5) { self.editor.exists } } }
        var known = ""	// シートを出す前の本文
        func cancelAll() -> Int {	// 新しい窓口が前に出ていても消せるように、シートの「キャンセル」を直接押す
            var n = 0
            while alive() && sheets() > 0 && n < 6 {
                let s = app.sheets.firstMatch.exists ? app.sheets.firstMatch : app.dialogs.firstMatch, b = s.buttons.matching(NSPredicate(format: "title BEGINSWITH 'キャンセル' OR label BEGINSWITH 'キャンセル'")).firstMatch
                if b.exists && b.isHittable { b.click() } else { esc() }
                usleep(900_000); n += 1
            }
            return n
        }
        func enabled() -> [String] {
            ["ファイル", "編集", "変換", "検索", "ツール", "設定", "ウィンドウ"].flatMap { name -> [String] in
                let top = app.menuBars.menuBarItems[name]; top.click(); usleep(500_000); defer { closeMenu(top) }
                guard let m = try? top.menus.firstMatch.snapshot() else { return [name + "：読めない"] }
                return m.children.filter { $0.elementType == .menuItem && $0.isEnabled && !$0.title.isEmpty }.map { name + ">" + $0.title }
            }
        }
        let kinds: [(String, () -> Void)] = [("保存のパネル", { _ = self.menu(["ファイル", "名前を付けて保存..."]) }), ("保存するかの確認", { self.key("w", .command) }), ("指定行へジャンプ", { self.key("j", .command) }),
                                             ("文字コードの指定", { _ = self.menu(["設定", "文字コードセット指定..."]) }), ("印刷のパネル", { self.key("p", .command) })]
        let keys: [(String, String, XCUIElement.KeyModifierFlags)] = [("⌘Z", "z", .command), ("⌘E", "e", .command), ("⌘U", "u", .command), ("⌘D", "d", .command), ("⌘S", "s", .command), ("⌘W", "w", .command), ("⌘N", "n", .command), ("⌘J", "j", .command),
            ("⌘F", "f", .command), ("⌘P", "p", .command), ("⌘4", "4", .command), ("⌘,", ",", .command), ("⌘F2", XCUIKeyboardKey.F2.rawValue, .command), ("⌘F7", XCUIKeyboardKey.F7.rawValue, .command)]
        start(); let usual = enabled()
        rec("シートなし：使える項目", "（参考）", usual.joined(separator: "｜"), true)
        for (kind, open) in kinds where only.isEmpty || only.components(separatedBy: ",").contains(where: { kind.contains($0) }) {
            func show() -> Bool {
                if !alive() || !editor.exists || editorWindows9().count != 1 || !text.contains("x") { start() }
                if sheets() == 0 { known = body(); open(); _ = waitFor(timeout: 8) { sheets() > 0 }; sleep(1) }
                return sheets() == 1
            }
            guard show() else { rec("\(kind)：出す", "シートが 1 つ", "\(sheets())、窓口 \(titles)", nil, shot: true); _ = cancelAll(); continue }
            let now = enabled(); rec("\(kind)：使える項目", "（参考）", "使えなくなった：\(usual.filter { !now.contains($0) }.joined(separator: "｜")) ／ 使える：\(now.joined(separator: "｜"))", true, shot: true)
            for (name, k, f) in keys {
                guard show() else { rec("\(kind)：\(name)", "シートが 1 つ", "\(sheets())、窓口 \(titles)", nil, shot: true); _ = cancelAll(); start(); continue }
                let field = app.sheets.firstMatch.textFields["saveAsNameTextField"].firstMatch, named = kind == "保存のパネル" && field.exists
                if named { field.click(); field.typeKey("a", modifierFlags: .command); field.typeText("abc"); usleep(300_000) }
                let before = editor.exists ? body() : known, t0 = Date(); key(k, f); usleep(700_000); let count = sheets(), after = body(), took = Date().timeIntervalSince(t0), value = named && field.exists ? "、名前の欄「\(field.value as? String ?? "?")」" : ""
                let seen = "シート 1 → \(count)、窓口 \(titles)\(value)、本文「\(before)」→「\(after)」\(took > 8 ? String(format: "、%.1f 秒", took) : "")"
                let n = cancelAll(), gone = !alive(); back(); if !gone { app.activate(); usleep(300_000); if editor.exists && editor.isHittable { editor.click() } }
                let last = gone ? "（App が終わった）" : body(); if !gone { key("q"); usleep(400_000) }; let typed = gone ? "" : body()
                let ok = !gone && last == before && typed != last && sheets() == 0
                rec("\(kind)：\(name)", "後ろの文書は変わらない。キャンセルした後もふつうに打てる", "\(seen)、キャンセル \(n) 回 →「\(last)」、q を打つ →「\(typed)」", ok, shot: !ok)
                if !ok { start() }
            }
            _ = cancelAll(); back()
        }
        app.terminate()
    }

    /// macOS 27 の typeText では「'」が入らない（U106）。本当のキー（JIS のキーボードでは ⇧7）では入るか
    func testU114_Apostrophe() {
        area = "u114-アポストロフィ"; launch(newHome: true); newDoc("")
        for (name, want, run) in [("typeText(a'b)", "a'b", { [app] in app.typeText("a'b") }), ("typeText(it's 'x')", "it's 'x'", { [app] in app.typeText("it's 'x'") }), ("⇧7（JIS の位置）", "'", { [app] in app.typeKey("7", modifierFlags: .shift) }), ("typeKey(')", "'", { [app] in app.typeKey("'", modifierFlags: []) })] as [(String, String, () -> Void)] {
            key("a", .command); app.typeKey(.delete, modifierFlags: []); run(); usleep(700_000); rec("編集画面：\(name)", want, text, text == want)
        }
        key("f", .command); let f = app.comboBoxes["findText"].firstMatch
        for (name, want, run) in [("typeText(a'b)", "a'b", { f.typeText("a'b") }), ("⇧7（JIS の位置）", "'", { f.typeKey("7", modifierFlags: .shift) })] as [(String, String, () -> Void)] {
            f.click(); f.typeKey("a", modifierFlags: .command); f.typeKey(.delete, modifierFlags: []); run(); usleep(700_000); let got = f.value as? String ?? ""; rec("検索の欄：\(name)", want, got, got == want)
        }
        app.terminate()
    }

    /// 「常に手前に表示」のままフルスクリーン・しまう・新しいタブ・別の窓口：窓口が見えて、「常に手前」のままか（段は CGWindowList で見る）
    func testU113_TopMostAndOtherStates() {
        area = "u113-常に手前に表示とほかの状態"; let path = ["ウィンドウ", "常に手前に表示"], off = ["ウィンドウ", "常に手前を解除"], id = "com.hanagumo.texteditor.autotest"
        func list() -> [(layer: Int, box: CGRect)] {
            let pid = Int(NSRunningApplication.runningApplications(withBundleIdentifier: id).first { !$0.isTerminated }?.processIdentifier ?? 0)
            return ((CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]) ?? []).compactMap { d in
                guard (d[kCGWindowOwnerPID as String] as? Int) == pid, ((d[kCGWindowAlpha as String] as? Double) ?? 1) > 0.05, let layer = d[kCGWindowLayer as String] as? Int, layer < 20,
                      let b = (d[kCGWindowBounds as String] as? NSDictionary).flatMap({ CGRect(dictionaryRepresentation: $0) }), b.width > 200, b.height > 100 else { return nil }
                return (layer, b)
            }
        }
        func now() -> String { list().map { "段 \($0.layer) \(box9($0.box))" }.joined(separator: "、") }
        for tabs in [false, true] {
            let what = tabs ? "タブをまとめる" : "タブなし"
            launch(["-SakuraUITestingSettings", (tabs ? Self.tabs8 + ";" : "") + "KeyBind/KeyBind[019]#1=31334"], newHome: true); editor.click(); let normal = now(); _ = menu(path); sleep(1); let on = now()
            rec("\(what)：オンにする", "段 3", "\(normal) → \(on)、メニューの印 \(String(describing: menuChecked(off)))", list().first?.layer == 3)
            let top = app.menuBars.menuBarItems["ウィンドウ"]; top.click(); let item = top.menuItems["フルスクリーンにする"]; let can = item.waitForExistence(timeout: 2) ? "\(item.isEnabled)" : "項目がない"; closeMenu(top); rec("\(what)：「フルスクリーンにする」を選べるか", "選べる", can, can == "true")
            key("f", [.command, .control]); sleep(3); let full = now(); key("k"); usleep(500_000); let typed = text
            rec("\(what)：フルスクリーン", "フルスクリーンになって、打てる", "\(full)、打った字「\(typed)」", list().contains { $0.box.width == NSScreen.main?.frame.width } && typed.contains("k"), shot: true)
            key("f", [.command, .control]); sleep(3); rec("\(what)：フルスクリーンをやめる", "はじめの大きさ、「常に手前」のまま", "\(on) → \(now())、メニューの印 \(String(describing: menuChecked(off)))", now() == on, shot: true)
            key("n", .command); sleep(2); rec("\(what)：⌘N", tabs ? "新しいタブも「常に手前」" : "新しい窓口はふつう", now(), tabs ? list().first?.layer == 3 : list().contains { $0.layer == 0 }, shot: true)
            key("w", .command); sleep(2); rec("\(what)：⌘W", "元の窓口が「常に手前」のまま", now(), list().first?.layer == 3)
            key("m", .command); sleep(2); let small = now(); app.activate(); sleep(1); if list().isEmpty { NSWorkspace.shared.open(NSRunningApplication.runningApplications(withBundleIdentifier: id).first!.bundleURL!); sleep(3) }
            rec("\(what)：しまう → 戻す", "戻っても「常に手前」のまま", "しまった後「\(small)」→ \(now())", list().first?.layer == 3)
            _ = menu(off); sleep(1); rec("\(what)：オフにする", "段 0", "\(now())、メニューの印 \(String(describing: menuChecked(path)))", list().first?.layer == 0)
            // 先にフルスクリーンにしてから、オンにする → 出られるか
            let home = now(); key("f", [.command, .control]); sleep(3); let big = now(); key(XCUIKeyboardKey.F9.rawValue); sleep(1); let on2 = now(); key("z"); usleep(500_000)	// F9＝常に手前に表示。フルスクリーンの中ではメニューを使わない（窓の中のメニューバーに当たる）
            rec("\(what)：フルスクリーンの中でオンにする", "画面いっぱいのまま、打てる", "\(home) → \(big) → \(on2)、打った字「\(text)」", list().contains { $0.box.width == NSScreen.main?.frame.width } && text.contains("z"), shot: true)
            key("f", [.command, .control]); sleep(3); rec("\(what)：そのままフルスクリーンをやめる", "はじめの大きさ", now(), list().first.map { box9($0.box) == (home.components(separatedBy: "段 0 ").last ?? "") } ?? false, shot: true)
            if list().contains(where: { $0.box.width == NSScreen.main?.frame.width }) { key(XCUIKeyboardKey.F9.rawValue); sleep(1); key("f", [.command, .control]); sleep(3); rec("\(what)：オフにしてから、もう一度フルスクリーンをやめる", "はじめの大きさ", now(), now() == home, shot: true) }
            else { let after = now(); key(XCUIKeyboardKey.F9.rawValue); sleep(1); rec("\(what)：フルスクリーンをやめた後、オフ・オンにする", "段が変わる", "\(after) → \(now())", now() != after) }
            app.terminate()
        }
    }

    /// S409：まとめたタブでフルスクリーンのとき、⌘N・閉じる・対話框・隠す のあとに App の窓口が全部見えなくならないか（乱数の testU100 で 33 回に 3 回。GitHub の macOS 26）
    func testU109_GroupedTabsWindowsInFullScreen() {
        area = "u109-タブとフルスクリーン"
        let groupKeys: [(String, String, Int, Int)] = [("新しいグループ", XCUIKeyboardKey.F6.rawValue, 16, 31385), ("次のグループへ移す", XCUIKeyboardKey.F7.rawValue, 17, 31386), ("前のグループへ移す", XCUIKeyboardKey.F8.rawValue, 18, 31387),
            ("次のグループ", XCUIKeyboardKey.F9.rawValue, 19, 31381), ("前のグループ", XCUIKeyboardKey.F12.rawValue, 22, 31382)]	// ⌘⌥⇧ と一緒に押す
        // 列（3 番目の数の次）：1＝修飾キーなし、2＝⇧、7＝⌘⌥。メニューにあるキーは使えない（⌘⌥F7〜F12 は「開き直す」、F6 は「範囲選択開始」）：
        // テストの設定はメニューを作った後に入るので、割り当てを替えてもメニューのキーは前のまま。共通設定で替えたときはメニューも替わる
        let closeKeys: [(String, String, Int, Int, Int)] = [("グループを閉じる", XCUIKeyboardKey.F6.rawValue, 16, 7, 31380), ("ほかを閉じる", XCUIKeyboardKey.F7.rawValue, 17, 2, 31388), ("左を閉じる", XCUIKeyboardKey.F7.rawValue, 17, 1, 31389), ("右を閉じる", XCUIKeyboardKey.F8.rawValue, 18, 1, 31390)]
        let binds = ";KeyBind/KeyBind[012]#8=31337;KeyBind/KeyBind[013]#8=31113;KeyBind/KeyBind[019]#1=31340;KeyBind/KeyBind[020]#8=31341" + groupKeys.map { String(format: ";KeyBind/KeyBind[%03d]#8=%d", $0.2, $0.3) }.joined() + closeKeys.map { String(format: ";KeyBind/KeyBind[%03d]#%d=%d", $0.2, $0.3, $0.4) }.joined()
        let all: XCUIElement.KeyModifierFlags = [.command, .option, .shift]
        var does: [String: () -> Void] = [
            "⌘N": { self.key("n", .command) }, "⌘W": { self.key("w", .command) }, "全画面": { self.key("f", [.command, .control]); sleep(3) }, "次": { self.key(XCUIKeyboardKey.F9.rawValue) }, "前": { self.key(XCUIKeyboardKey.F10.rawValue, all) },
            "履歴": { self.key(XCUIKeyboardKey.F3.rawValue, all) }, "一覧": { self.key(XCUIKeyboardKey.F2.rawValue, all) }, "検索": { self.key("f", .command) }, "置換": { self.key("r", .command) }, "共通": { self.key(",", .command); sleep(1) }, "分割": { self.key(XCUIKeyboardKey.F4.rawValue) },
            "Esc": { self.esc() }, "隠す": { self.key("h", .command); usleep(700_000); self.app.activate(); sleep(1) }, "Finder": { XCUIApplication(bundleIdentifier: "com.apple.finder").activate(); usleep(900_000); self.app.activate(); usleep(600_000) }]
        for (name, k, _, _) in groupKeys { does[name] = { self.key(k, all) } }
        for (name, k, _, m, _) in closeKeys { does[name] = { self.key(k, m == 7 ? [.command, .option] : m == 2 ? .shift : []) } }
        does["メニューでほかを閉じる"] = { _ = self.barMenu(["ウィンドウ", "このタブ以外を閉じる"]) }
        var plans: [(String, [String])] = [
            ("⌘N のあと履歴の管理", ["⌘N", "⌘N", "前", "⌘N", "全画面", "⌘N", "履歴", "Esc"]), ("⌘N のあとウィンドウ一覧", ["⌘N", "全画面", "⌘N", "一覧", "Esc"]), ("⌘N のあと検索", ["⌘N", "全画面", "⌘N", "検索", "Esc"]),
            ("⌘N のあと共通設定", ["全画面", "⌘N", "共通", "Esc", "⌘N"]), ("⌘N のあと閉じる", ["⌘N", "全画面", "⌘N", "⌘W", "⌘W"]), ("閉じて次へ、置換", ["⌘N", "⌘N", "全画面", "⌘W", "次", "次", "置換", "Esc"]),
            ("隠すをはさむ", ["全画面", "⌘N", "隠す", "⌘W", "⌘N", "次", "Finder", "次", "⌘W"]), ("タブを替えて戻る", ["⌘N", "⌘N", "全画面", "次", "次", "次", "前"]),
            // 隠れたタブが 4 つ以上になると、切り替えて 2 秒後に古いタブの絵を手放す（EditorWindow.swift の HiddenTabImages、keepRecent = 3）
            ("タブ 5 つで切り替える", ["⌘N", "⌘N", "⌘N", "⌘N", "全画面", "次", "次", "次"]), ("タブ 4 つで切り替える", ["⌘N", "⌘N", "⌘N", "全画面", "次", "次", "次"]),
            ("タブ 6 つで閉じる", ["⌘N", "⌘N", "⌘N", "⌘N", "⌘N", "全画面", "⌘W", "⌘W", "次"]), ("タブ 5 つ、全画面をやめる", ["⌘N", "⌘N", "⌘N", "⌘N", "全画面", "次", "全画面", "次", "次"]),
            // 乱数の種 1028（1.0.1 でも窓口が 0 個になった）を短くしていったもの。全画面にしたタブを閉じた後、残りのタブを閉じる
            ("全画面のタブを閉じて、もう一つ閉じる", ["全画面", "⌘N", "⌘N", "次", "⌘W", "⌘W"]), ("全画面のタブを閉じて、共通設定、閉じる", ["全画面", "⌘N", "⌘N", "次", "⌘W", "共通", "Esc", "⌘W"]),
            ("全画面のタブを閉じて、隠す、閉じる", ["全画面", "⌘N", "⌘N", "次", "⌘W", "隠す", "⌘W"]), ("全画面のタブを閉じて、次へ、⌘N", ["全画面", "⌘N", "⌘N", "次", "⌘W", "次", "⌘N", "⌘W", "⌘W"]),
            ("乱数の種 1028", ["隠す", "全画面", "⌘N", "隠す", "⌘W", "⌘N", "次", "Finder", "次", "⌘N", "⌘W", "⌘N", "検索", "Esc", "隠す", "次", "⌘W", "分割", "共通", "Esc", "共通", "隠す", "隠す", "Esc", "⌘W"]),
            // 種 1028 の原因：全画面の中で作ったタブを閉じると、次のタブが別の全画面になり、元の全画面は隠れたまま残る。その次を閉じると元の全画面へ移らない
            ("全画面で 1 つ開いて閉じる", ["全画面", "⌘N", "⌘W"]), ("全画面で 2 つ開いて 2 つ閉じる", ["全画面", "⌘N", "⌘N", "⌘W", "⌘W"]), ("全画面で 3 つ開いて 3 つ閉じる", ["全画面", "⌘N", "⌘N", "⌘N", "⌘W", "⌘W", "⌘W"]),
            ("全画面で 2 つ開いて 1 つ閉じ、次へ", ["全画面", "⌘N", "⌘N", "⌘W", "次", "次", "⌘W"]),
            // グループを分ける・移す・まとめて閉じる（フルスクリーンの中で）
            ("新しいグループにして戻す", ["⌘N", "⌘N", "全画面", "新しいグループ", "次のグループ", "次のグループ", "次のグループへ移す", "次", "⌘W"]), ("新しいグループを閉じる", ["⌘N", "全画面", "新しいグループ", "⌘W", "次", "⌘W"]),
            ("全画面で開いて新しいグループ", ["全画面", "⌘N", "新しいグループ", "⌘N", "次のグループ", "⌘W", "次のグループ"]), ("ほかを閉じる", ["全画面", "⌘N", "⌘N", "⌘N", "ほかを閉じる", "⌘N", "⌘W"]),
            ("左を閉じる・右を閉じる", ["全画面", "⌘N", "⌘N", "⌘N", "前", "左を閉じる", "右を閉じる", "⌘N"]),
            // 比べる：フルスクリーンでないとき・キーでなくメニューから
            ("全画面なしでほかを閉じる", ["⌘N", "⌘N", "ほかを閉じる", "⌘N", "⌘N", "メニューでほかを閉じる"]), ("全画面なしで左右を閉じる", ["⌘N", "⌘N", "⌘N", "前", "右を閉じる", "左を閉じる"]),
            ("全画面でメニューからほかを閉じる", ["⌘N", "⌘N", "全画面", "メニューでほかを閉じる", "⌘N", "⌘N", "ほかを閉じる"]), ("新しいグループ、グループを閉じる", ["⌘N", "⌘N", "全画面", "新しいグループ", "⌘N", "グループを閉じる", "次", "⌘W"]),
            // 全画面で App を隠して戻したあと、打った字が入るか（乱数の種 1001 で緑のボタンのメニューが出て、字が入らなかった）
            ("全画面で隠して戻す", ["全画面", "隠す"]), ("全画面で隠して二回戻す", ["全画面", "⌘N", "隠す", "次", "隠す"]), ("タブなし、全画面で隠して戻す", ["全画面", "隠す"]),
            ("乱数の種 1001", ["左を閉じる", "前のグループへ移す", "全画面", "新しいグループ", "次", "⌘W", "前", "⌘N", "前のグループへ移す", "隠す", "次のグループへ移す", "隠す"]),
            // 比べる：タブなし（macOS だけの動き）で、全画面の窓口が 2 つあるときに手前のを閉じる
            ("タブなし、全画面 2 つの片方を閉じる", ["⌘N", "全画面", "次", "全画面", "⌘W"]),
            // 重ねているタブ（全画面のタブではないもの）を見ているときに全画面をやめる・全画面のタブの方を閉じる
            ("全画面で開いて、全画面をやめる", ["全画面", "⌘N", "全画面", "上を撮る", "⌘N", "次", "上を撮る"]), ("全画面でタブを替えて、全画面をやめる", ["⌘N", "⌘N", "全画面", "次", "全画面", "上を撮る", "次", "次"]),
            ("全画面のタブを閉じる", ["⌘N", "全画面", "⌘N", "前", "⌘W", "上を撮る", "次", "全画面", "次", "上を撮る"]),
            // 下の全画面のタブを閉じると、macOS は重ねていたタブを全画面にする。そのあと全画面をやめられるか（直し方の案が、ここで自分を呼び続けて落ちた）
            ("重ねたタブでほかを閉じて、全画面をやめる", ["全画面", "⌘N", "ほかを閉じる", "全画面", "次", "⌘N"]), ("重ねたタブで左を閉じて、全画面をやめる", ["全画面", "⌘N", "⌘N", "左を閉じる", "全画面", "⌘N", "次"]),
            ("全画面のタブを閉じて、全画面を三回", ["⌘N", "全画面", "⌘N", "前", "⌘W", "全画面", "全画面", "全画面"]), ("重ねたタブを別のグループにして、全画面", ["全画面", "⌘N", "新しいグループ", "全画面", "全画面", "次のグループ", "全画面"]),
            // 全画面のときの上の端（タブを替えると、全画面でないタブは 30 点下がる）
            ("全画面で開いて閉じたあとの上の端", ["全画面", "上を撮る", "⌘N", "上を撮る", "⌘W", "上を撮る", "次", "上を撮る"]), ("全画面でタブを替えたときの上の端", ["⌘N", "⌘N", "全画面", "上を撮る", "次", "上を撮る", "次", "上を撮る", "次", "上を撮る"])]
        // U109_ONLY（名前。コンマで区切っていくつか）・U109_ROUNDS（回数）：一つの手順を何回もくり返す（出たり出なかったりするので、版どうしを比べるとき）
        let env = ProcessInfo.processInfo.environment, only = (env["U109_ONLY"] ?? "").split(separator: ",").map(String.init), rounds = Int(env["U109_ROUNDS"] ?? "") ?? 1
        // U109_RANDOM＝「種:回数」：タブとグループの操作を乱数で 10～16 手（はじめの 3 手のどこかで全画面にする）。
        // 「種:回数:1」：ツールバー・タブの表示の切り替えと、見ていないタブを × で閉じるのも混ぜて、窓口の大きさも見る（もとの大きさか、画面いっぱいか）
        let random = (env["U109_RANDOM"] ?? "").split(separator: ":").compactMap { UInt64($0) }, sizes = random.count == 3
        if random.count >= 2 {
            let pool = ["⌘N", "⌘N", "⌘N", "⌘N", "⌘W", "⌘W", "⌘W", "次", "次", "前", "全画面", "新しいグループ", "新しいグループ", "次のグループへ移す", "次のグループへ移す", "前のグループへ移す", "次のグループ", "次のグループ", "前のグループ", "グループを閉じる", "ほかを閉じる", "左を閉じる", "右を閉じる", "隠す", "Finder"]
                + (sizes ? ["ツールバー", "ツールバー", "タブの表示", "1 番目を × で閉じる", "1 番目を × で閉じる", "次", "次", "次", "⌘N"] : [])
            plans = (0..<random[1]).map { i in
                var x = (random[0] &* 1000 &+ i &+ 1) &* 0x9E37_79B9_7F4A_7C15
                func next(_ n: Int) -> Int { x ^= x << 13; x ^= x >> 7; x ^= x << 17; return Int(x >> 33) % n }
                var steps = (0..<(10 + next(7))).map { _ in pool[next(pool.count)] }
                steps.insert("全画面", at: next(3)); return ("乱数 \(random[0] * 1000 + i)", steps)
            }
        }
        for (round, slow) in (1...rounds).flatMap({ random.count >= 2 ? [($0, false)] : [($0, false), ($0, true)] }) {
            let speed = (slow ? "ゆっくり" : "速く") + (rounds > 1 ? "、\(round) 回目" : "")
            for (name, steps) in plans where only.isEmpty || only.contains(name) {
                launch(["-SakuraUITestingSettings", (name.hasPrefix("タブなし") ? "Common/bDispTabWnd=0" : Self.tabs8) + (sizes ? ";Common/bDispTabClose=1;KeyBind/KeyBind[014]#8=31100;KeyBind/KeyBind[015]#8=31103" : "") + binds], newHome: true); editor.click()
                let pid = Int(NSRunningApplication.runningApplications(withBundleIdentifier: "com.hanagumo.texteditor.autotest").first { !$0.isTerminated }?.processIdentifier ?? 0)
                func shown() -> [CGRect] {
                    ((CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]) ?? [])
                        .filter { ($0[kCGWindowOwnerPID as String] as? Int) == pid && ($0[kCGWindowLayer as String] as? Int) == 0 && (($0[kCGWindowAlpha as String] as? Double) ?? 1) > 0.05 }
                        .compactMap { ($0[kCGWindowBounds as String] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) } }.filter { $0.width > 200 && $0.height > 100 }
                }
                /// U109_WHOLE=1：「上を撮る」で画面の全部を撮る（GitHub の一回だけの Mac で使う。自分の Mac ではデスクトップが写ることがある）
                let whole = ProcessInfo.processInfo.environment["U109_WHOLE"] == "1"
                /// 出ているメニュー・小さい窓（段が 0 でないもの）
                func menus() -> String {
                    let list = ((CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]) ?? []).filter { ($0[kCGWindowOwnerPID as String] as? Int) == pid && (($0[kCGWindowLayer as String] as? Int) ?? 0) > 3 }
                        .compactMap { w in (w[kCGWindowBounds as String] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) }.map { "\(box9($0))（段 \(w[kCGWindowLayer as String] ?? "?")）" } }
                    return list.isEmpty ? "" : "、メニューなど \(list)"
                }
                /// 隠れているタブも入れた窓口の数
                func count() -> Int {
                    ((CGWindowListCopyWindowInfo(.optionAll, kCGNullWindowID) as? [[String: Any]]) ?? []).filter { ($0[kCGWindowOwnerPID as String] as? Int) == pid && ($0[kCGWindowLayer as String] as? Int) == 0 }
                        .compactMap { ($0[kCGWindowBounds as String] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) } }.filter { $0.width > 200 && $0.height > 100 }.count
                }
                func now() -> String { "\(shown().map { box9($0) })／全 \(count())\(app.state == .runningForeground ? "" : "（手前は \(NSWorkspace.shared.frontmostApplication?.localizedName ?? "なし")）")" }
                var log: [String] = [], gone: [String] = [], ended = false
                let extra = max(0, count() - 1)	// 文書でない、見えない窓（はじめから 1 つある）
                /// 大きさ：もとの大きさか、画面いっぱい（フルスクリーンと、その上に重ねたタブ）だけのはず
                let normal = shown().first?.size ?? .zero, screen = NSScreen.main?.frame.size ?? .zero
                func isWhole(_ r: CGRect) -> Bool { r.width == screen.width && r.height > screen.height - 100 }
                // メニューバーのすぐ下から画面いっぱいなのは、フルスクリーンではないのに大きくなった窓口（macOS のタブが付いたフルスクリーンの窓口は、上がもう少しあく）
                let menuBar = NSScreen.main.map { $0.frame.maxY - $0.visibleFrame.maxY } ?? 0
                var odd: [String] = []
                func look(_ name: String) { let bad = sizes ? shown().filter { ($0.size != normal && !isWhole($0)) || (isWhole($0) && menuBar > 0 && $0.minY == menuBar) } : []; if !bad.isEmpty { odd.append("\(name)：\(bad.map { box9($0) })") } }
                does["ツールバー"] = { self.key(XCUIKeyboardKey.F4.rawValue, all) }; does["タブの表示"] = { self.key(XCUIKeyboardKey.F5.rawValue, all); sleep(1) }
                does["1 番目を × で閉じる"] = {
                    // 手前の窓口のタブバー：重ねたタブの窓口にはタイトルバーがあるので、下のフルスクリーンのタブのものより 30 点ほど下にある
                    let titled = self.app.windows.firstMatch, tab = titled.descendants(matching: .any)["tabBar.tab.0"].firstMatch
                    if tab.exists { tab.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 0.5)).withOffset(CGVector(dx: -10, dy: 0)).click(); sleep(1) }
                }
                for (i, step) in steps.enumerated() {
                    if step == "上を撮る" { _ = screenShotCropped("u109-\(name)-\(speed)-\(i)-\(steps[i - 1])-上の端", CGRect(x: 0, y: 0, width: NSScreen.main?.frame.width ?? 1280, height: whole ? NSScreen.main?.frame.height ?? 800 : 90)); continue }
                    let before = count(); does[step]!(); usleep(slow ? 2_500_000 : 700_000)
                    // 最後の窓口を閉じると App も終わる（原版と同じ）。まだほかに窓口があったのに終わったら、だめ
                    if !((CGWindowListCopyWindowInfo(.optionAll, kCGNullWindowID) as? [[String: Any]]) ?? []).contains(where: { ($0[kCGWindowOwnerPID as String] as? Int) == pid }) {
                        log.append("\(step)：App が終わった（その前の窓口 \(before)）"); ended = true
                        if before - extra > 1, step != "グループを閉じる" { gone.append("\(i + 1) 手目 \(step)：窓口が \(before - extra) つあるのに App が終わった") }
                        break
                    }
                    var line = "\(step)：\(now())"
                    if shown().isEmpty || app.state != .runningForeground {
                        gone.append("\(i + 1) 手目 \(step)"); _ = screenShotCropped("u109-\(name)-\(speed)-\(i + 1)-\(step)-SCREEN", CGRect(origin: .zero, size: NSScreen.main?.frame.size ?? .zero))
                        sleep(4); line += " → 4 秒後 \(now())"
                        if shown().isEmpty { esc(); sleep(1); line += " → Esc \(now())" }
                        if shown().isEmpty { app.activate(); sleep(2); line += " → Dock から手前に \(now())" }
                    }
                    log.append(line); look("\(i + 1) 手目 \(step)"); if shown().isEmpty { break }
                }
                // 終わりに：フルスクリーンをやめながら全部のタブを見る。どれももとの大きさに戻る
                if sizes, gone.isEmpty {
                    if !ended { for i in 1...6 {
                        // いちばん手前がフルスクリーンのとき（タブバーを消した後は、フルスクリーンのタブの前にふつうの窓口が出ている。そこで ⌃⌘F を押すと、その窓口がフルスクリーンになる）
                        if shown().first.map(isWhole) == true { does["全画面"]!(); if shown().first.map(isWhole) == true { odd.append("終わりの \(i) 回目：⌃⌘F を押しても画面いっぱい \(now())") } }
                        look("終わりの \(i) 回目"); does["次"]!(); usleep(700_000)
                    } }
                    rec("S409 \(name)（\(speed)）：大きさ", "もとの大きさか、画面いっぱい", odd.isEmpty ? "そのとおり。最後 \(now())" : "ちがう \(odd)。" + log.joined(separator: "；"), odd.isEmpty, shot: false)
                }
                rec("S409 \(name)（\(speed)）", "窓口がいつも見える", gone.isEmpty ? "いつも見える。" + log.joined(separator: "；") : "見えなくなった \(gone)。" + log.joined(separator: "；"), gone.isEmpty, shot: false)
                // 打った字が手前の窓口に入るか
                if gone.isEmpty, !ended { let old = text.count; key("k"); usleep(500_000); let new = text.count; if new != old + 1 { rec("S409 \(name)（\(speed)）：そのあと打つ", "1 字入る", "\(old) → \(new) 字、\(now())\(menus())", false, shot: true) } }
                if !ended { app.terminate() }
            }
        }
    }

    /// S427：タブの上にマウスを置いたときの色と「×」（自動表示）。置く → 出る、離す → 消える、×で閉じる、ほかのタブへ切り替えて戻ってきても残らない。
    /// （タブごとに別の窓口なので、マウスを置いたまま隠れた窓口のタブバーに「置いている」が残ると、戻ったときに指していないタブに色と × が出る）
    func testU116_TabHover() {
        area = "u116-鼠标移到标签上"; let files = ["a", "b", "c"].map { write("u116-\($0).txt", Data("\($0)\n".utf8)) }
        for (close, name) in [("0", "閉じるボタン なし"), ("2", "閉じるボタン 自動表示")] {
            launch(["-SakuraUITestingSettings", Self.tabs8 + ";Common/bDispTabClose=\(close);KeyBind/KeyBind[019]#1=31340"], newHome: true)
            for u in files { _ = openViaPanel(u); usleep(300_000) }
            let bar = app.descendants(matching: .any)["tabBar"].firstMatch; guard bar.exists else { rec("\(name)：タブバー", "ある", "ない", false); continue }
            func at(_ x: CGFloat) -> XCUICoordinate { bar.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x, dy: 12)) }
            func away() { editor.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).hover(); usleep(700_000) }
            /// XCTest の hover() は動きを 1 回しか送らない（入った知らせだけで、タブは変わらない）ので、中で少し動かす
            func on(_ x: CGFloat) { at(x).hover(); usleep(200_000); at(x + 3).hover(); usleep(600_000) }
            func front() -> String { app.windows.firstMatch.title }
            editor.click(); away(); let start = front()
            // 指しているタブの色は、ほかのタブと 20 くらいしか違わない → 細かく比べる
            let shown = changed8(bar, tolerance: 8) { on(20) }; _ = shot("u116-\(name)-1 つ目のタブの上", window)
            rec("\(name)：タブの上にマウス", "そのタブの色が変わる（自動表示なら × も出る）", "違う点 \(shown.count) \(shown.box)、手前 \(front())", shown.count > 40)
            let off = changed8(bar, tolerance: 8) { away() }; rec("\(name)：マウスを離す", "元に戻る", "違う点 \(off.count)（出たときは \(shown.count)）", abs(off.count - shown.count) * 50 <= shown.count)	// 字の縁の数点は、明るさの差が境目なので 2 % までは同じとみなす
            // 押して切り替える → マウスを離す → F9 で最初の窓口へ戻る：最初と同じ絵か
            var way = [String]()
            let back = changed8(bar, tolerance: 8) {
                at(20).click(); sleep(1); way.append(front()); _ = shot("u116-\(name)-押した直後", window); away(); way.append(front())
                for _ in 0..<4 where front() != start { key(XCUIKeyboardKey.F9.rawValue, []); usleep(900_000); way.append(front()) }
            }
            if back.count > 0 { keepBefore8("u116-\(name)-切り替えの前"); _ = shot("u116-\(name)-切り替えて戻った後", window) }
            rec("\(name)：タブを押して切り替え、マウスを離して F9 で戻る", "最初と同じ絵（指していないタブに色や × が残らない）", "違う点 \(back.count) \(back.box)、手前 \(start) → \(way.joined(separator: " → "))", back.count == 0 && way.last == start && way.first != start)
            if close == "2" {
                let scale = CGFloat(img8(bar)?.w ?? 0) / max(1, bar.frame.width), right = scale > 0 ? shown.box.maxX / scale : 0, before = tabList8(); away()
                on(20); at(right - 11).hover(); usleep(500_000); at(right - 11).click(); sleep(1); away(); let after = tabList8()
                rec("\(name)：出た × を押す", "そのタブだけ閉じる。手前の窓口は変わらない", "タブ \(before) → \(after)、手前 \(front())、押した所 \(Int(right - 11))", before.count == 3 && after.count == 2 && !after.contains { $0.contains("u116-a") } && front() == start, shot: true)
            }
            app.terminate()
        }
    }

    /// S428：浮いている小さい窓（ミニマップの行の説明・補完の一覧）を出したまま、キーボードでほかのタブ・ほかの App へ移って、戻る。
    /// 小さい窓は編集の窓口の子の窓なので、窓口を隠すと一緒に隠れ、窓口を出すとまた出てくる（マウスがもうそこになくても残る）
    func testU117_FloatingTipsAndTabs() {
        area = "u117-说明小窗口和切换"; let f9 = XCUIKeyboardKey.F9.rawValue, finder = XCUIApplication(bundleIdentifier: "com.apple.finder")
        let files = ["a", "b"].map { n in write("u117-\(n).txt", Data((1...300).map { "\(n) \($0) alpha alphabet" }.joined(separator: "\n").utf8)) }
        launch(["-SakuraUITestingSettings", Self.tabs8 + ";KeyBind/KeyBind[019]#1=31340"], newHome: true); for u in files { _ = openViaPanel(u); usleep(300_000) }; editor.click()
        let pid = NSRunningApplication.runningApplications(withBundleIdentifier: "com.hanagumo.texteditor.autotest").first.map { Int($0.processIdentifier) } ?? -1
        /// 画面に出ている小さい窓（編集の窓口より小さいもの）
        func small() -> [String] {
            ((CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]) ?? []).filter { ($0[kCGWindowOwnerPID as String] as? Int) == pid && (($0[kCGWindowAlpha as String] as? Double) ?? 1) > 0.05 && ($0[kCGWindowLayer as String] as? Int) == 0 }
                .compactMap { ($0[kCGWindowBounds as String] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) } }.filter { $0.width <= 500 && $0.height <= 260 && $0.height > 4 }.map { box9($0) }
        }
        /// 手前の編集の窓口。補完の一覧（題名のない小さい窓）が出ている間は、それが 1 番目の窓になるので飛ばす
        func front() -> String { String(app.windows.matching(NSPredicate(format: "title != ''")).firstMatch.title.prefix(10)) }
        func map(_ dy: CGFloat) { app.scrollViews["miniMap"].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0)).withOffset(CGVector(dx: 0, dy: dy)).hover(); usleep(900_000) }
        let pane = app.scrollViews["editorPane"].firstMatch	// editor の枠は文書全体の高さ：割合で取ると画面の外になる
        func center() { pane.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5)).hover(); usleep(700_000) }
        _ = menu(["設定", "ミニマップを表示"]); sleep(1); guard app.scrollViews["miniMap"].firstMatch.waitForExistence(timeout: 3) else { rec("ミニマップ", "出る", "出ない", false); app.terminate(); return }
        // 1：タブを替えて戻る
        map(60); map(64); let first = front(), a = small(); key(f9, []); sleep(1); let b = small(), second = front(); center(); key(f9, []); sleep(1); let c = small(), third = front(); _ = shot("u117-タブを替えて戻った", window)
        key("k"); usleep(600_000); let d = small(); center(); pane.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.4)).hover(); usleep(600_000); let e = small(); map(200); center(); let g = small()
        rec("ミニマップの説明を出したまま F9 で次のタブ、マウスを本文へ、F9 で戻る", "説明は出ていない", "\(first) で説明 \(a) → \(second) \(b) → 戻った \(third) \(c) → 1 字打つ \(d) → 本文でマウスを動かす \(e) → ミニマップに入って出る \(g)", !a.isEmpty && b.isEmpty && c.isEmpty && first == third && first != second)
        // 2：ほかの App へ移って戻る
        map(60); map(64); let h = small(); finder.activate(); sleep(2); let i = small(); center(); app.activate(); sleep(2); let j = small(); _ = shot("u117-App を替えて戻った", window); map(200); center()
        rec("ミニマップの説明を出したまま Finder へ、マウスを本文へ、戻る", "説明は出ていない", "説明 \(h) → Finder \(i) → 戻った \(j)", !h.isEmpty && i.isEmpty && j.isEmpty)
        // 3：補完の一覧
        _ = menu(["設定", "ミニマップを表示"]); sleep(1); editor.click(); key(XCUIKeyboardKey.downArrow.rawValue, .command); key(XCUIKeyboardKey.return.rawValue); key("a"); key("l"); _ = menu(["ツール", "入力補完"]); sleep(1)
        let l = small(), before = text.count; key(f9, []); sleep(1); let m = small(); key(f9, []); sleep(1); let n = small(); _ = shot("u117-補完の一覧を出してタブを替えて戻った", window); key("p"); sleep(1); let o = small(), after = text.count
        rec("補完の一覧を出したまま F9 で次のタブ、F9 で戻る、1 字打つ", "ほかのタブでは出ていない（戻ったときは記録だけ）。字は入る", "一覧 \(l) → 次のタブ \(m) → 戻った \(n) → 1 字打つ \(o)、字数 \(before) → \(after)", !l.isEmpty && m.isEmpty && after == before + 1)
        // 4：補完の一覧を出したまま、ほかのタブを押す・ほかの App へ移る（どちらも原版は OnKillFocus で消える）
        let bar = app.descendants(matching: .any)["tabBar"].firstMatch, name = front()
        key(XCUIKeyboardKey.return.rawValue); key("a"); key("l"); _ = menu(["ツール", "入力補完"]); sleep(1); let q = small()
        for x in [CGFloat(20), 110] where front() == name { bar.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x, dy: 12)).click(); sleep(1) }
        let r = small(), other = front(); key(f9, []); sleep(1); let t = small(); _ = shot("u117-補完の一覧を出してタブを押して戻った", window)
        rec("補完の一覧を出したままほかのタブを押す、F9 で戻る", "どちらでも出ていない", "\(name) で一覧 \(q) → \(other) \(r) → 戻った \(front()) \(t)", !q.isEmpty && other != name && r.isEmpty && front() == name && t.isEmpty)
        if !t.isEmpty { esc(); usleep(400_000) }
        key(XCUIKeyboardKey.return.rawValue); key("a"); key("l"); _ = menu(["ツール", "入力補完"]); sleep(1); let u = small(); finder.activate(); sleep(2); let v = small(); app.activate(); sleep(2); let w = small(); _ = shot("u117-補完の一覧を出して App を替えて戻った", window)
        rec("補完の一覧を出したまま Finder へ、戻る", "どちらでも出ていない", "一覧 \(u) → Finder \(v) → 戻った \(w)", !u.isEmpty && v.isEmpty && w.isEmpty)
        app.terminate()
        // 5：辞書 Tip（キーワードヘルプの説明）を出したまま、ほかのタブ・ほかの App へ移る（原版は OnKillFocus で消える）
        let dic = write("u117.khp", Data("; dictionary\nalphabet /// the words for alphabet\n".utf8))
        launch(["-SakuraUITestingSettings", Self.tabs8 + ";KeyBind/KeyBind[019]#1=31340;Types(.txt)/bUseKeyWordHelp=1;Types(.txt)/KDct[00]=1,test,\(dic.path)"], newHome: true)
        for u in files { _ = openViaPanel(u); usleep(300_000) }; editor.click()
        let own = NSRunningApplication.runningApplications(withBundleIdentifier: "com.hanagumo.texteditor.autotest").first.map { Int($0.processIdentifier) } ?? -1
        func tips() -> [String] {
            ((CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]) ?? []).filter { ($0[kCGWindowOwnerPID as String] as? Int) == own && (($0[kCGWindowAlpha as String] as? Double) ?? 1) > 0.05 }
                .compactMap { ($0[kCGWindowBounds as String] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) } }.filter { $0.width <= 500 && $0.height <= 60 && $0.height > 4 }.map { box9($0) }
        }
        /// 行末の単語 alphabet を選んで、マウスを本文で止める
        func showTip() -> [String] {
            goLine(3); key(XCUIKeyboardKey.rightArrow.rawValue, .command); key(XCUIKeyboardKey.leftArrow.rawValue, [.option, .shift])
            for x in [0.40, 0.41, 0.42] { app.scrollViews["editorPane"].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.5)).hover(); usleep(200_000) }
            var seen = ""; for _ in 0..<16 { usleep(120_000); seen += tips().isEmpty ? "・" : "■" }; print("U117 Tip の見え方", seen); return tips()
        }
        let s1 = showTip(), picked = copied(); var s2 = s1.isEmpty ? showTip() : s1
        if s2.isEmpty {	// 出ないときのわけ：辞書が引けているか（右クリックの説明の項目）、設定の画面の中身、単語の上で止めたとき
            let word = app.scrollViews["editorPane"].firstMatch.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 29 + 7 * 14, dy: 3 + 18 * 2 + 9)); word.hover(); word.withOffset(CGVector(dx: 2, dy: 1)).hover(); sleep(2); let over = tips()
            word.rightClick(); usleep(800_000); let pm = popup(), last = pm.exists ? pm.menuItems.allElementsBoundByIndex.map(\.title).filter { !$0.isEmpty }.suffix(3).map { $0 } : []; esc()
            let w = page8("TypeSettings", "キーワードヘルプ"), on = "\(w.checkBoxes["IDC_CHECK_KEYHELP"].firstMatch.value ?? "-")", rows = w.tables["IDC_LIST_KEYHELP_table"].firstMatch.exists ? w.tables["IDC_LIST_KEYHELP_table"].firstMatch.tableRows.count : -1; _ = shot("u117-辞書の設定", w)
            let put = rows > 0 ? [] : [put8(w, "IDC_CHECK_KEYHELP", "on"), put8(w, "IDC_EDIT_KEYHELP", dic.path)]; let ins = w.buttons["IDC_BUTTON_KEYHELP_INS"].firstMatch; if rows <= 0, ins.isEnabled { ins.click(); sleep(1) }; w.buttons["TypeSettingsOK"].click(); sleep(1); editor.click(); s2 = showTip()
            rec("辞書 Tip が出ないときのわけ", "（記録）", "単語の上で止める \(over)、右クリックの終わり \(last)、使用する \(on)、辞書 \(rows) 行、画面で入れ直す \(put) → \(s2)", nil)
        }
        _ = shot("u117-辞書 Tip", window); key(f9, []); sleep(1); let s3 = tips(); key(f9, []); sleep(1); let s4 = tips()
        rec("辞書 Tip を出したまま F9 で次のタブ、F9 で戻る", "どちらでも出ていない", "選んだ字「\(picked)」、Tip \(s2) → 次のタブ \(s3) → 戻った \(s4)", !s2.isEmpty && s3.isEmpty && s4.isEmpty)
        let s5 = showTip(); finder.activate(); sleep(2); let s6 = tips(); app.activate(); sleep(2); let s7 = tips(); _ = shot("u117-辞書 Tip を出して App を替えて戻った", window)
        rec("辞書 Tip を出したまま Finder へ、戻る", "どちらでも出ていない", "Tip \(s5) → Finder \(s6) → 戻った \(s7)", !s5.isEmpty && s6.isEmpty && s7.isEmpty)
        app.terminate()
    }

    /// S429：オートスクロール中に、ほかの App・ほかのタブへ（マウスで）移る。原版は窓口がフォーカスを失うと終わる（CEditView::OnKillFocus → AutoScrollExit）
    func testU118_AutoScrollAndFocus() {
        area = "u118-自动滚动和切换"; let finder = XCUIApplication(bundleIdentifier: "com.apple.finder")
        let files = ["a", "b"].map { n in write("u118-\(n).txt", Data((1...3000).map { "\(n) \($0) alpha" }.joined(separator: "\n").utf8)) }
        launch(["-SakuraUITestingSettings", Self.tabs8 + ";KeyBind/KeyBind[019]#1=31340"], newHome: true); for u in files { _ = openViaPanel(u); usleep(300_000) }; editor.click()
        func top(_ v: [String: String]) -> Int { Int(v["top"] ?? "") ?? -1 }
        func ticks(_ v: [String: String]) -> Int { Int(v["ticks"] ?? "") ?? -1 }
        func front() -> String { String(app.windows.firstMatch.title.prefix(10)) }
        let bar = app.descendants(matching: .any)["tabBar"].firstMatch
        // 1：ほかの App
        let start = mouse("click"), t0 = mouse("move 0 40"); usleep(700_000); let t1 = mouse("move 0 40"); finder.activate(); sleep(4); app.activate(); sleep(1); let t2 = mouse("move 0 40")
        rec("オートスクロール中に Finder へ移って 4 秒、戻る", "終わっている（原版 OnKillFocus）。裏で動かない", "始め mode \(start["mode"] ?? "?")、0.7 秒で \(top(t0)) → \(top(t1)) 行、Finder から戻ると mode \(t2["mode"] ?? "?") \(top(t2)) 行（回数 \(ticks(t1)) → \(ticks(t2))）", t2["mode"] == "0" && top(t2) - top(t1) < 12, shot: true)
        if t2["mode"] != "0" { mouse("click") }
        // 2：ほかのタブを押す
        let name = front(); mouse("click"); mouse("move 0 40"); usleep(500_000); let b0 = mouse("move 0 40")
        bar.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 20, dy: 12)).click(); sleep(1); let other = front()
        app.scrollViews["editorPane"].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.5)).hover(); usleep(500_000)
        let a0 = mouse("move 0 40"); sleep(2); let a1 = mouse("move 0 40"); var shapes = Set<Int>()
        for _ in 0..<12 { if let d = NSCursor.currentSystem?.image.tiffRepresentation { shapes.insert(d.hashValue) }; usleep(110_000) }
        key(XCUIKeyboardKey.F9.rawValue, []); sleep(1); let back = front(), b1 = mouse("move 0 40")
        rec("オートスクロール中にほかのタブを押す（2 秒）、F9 で戻る", "終わっている。隠れたタブは動かない。マウスの形はちらつかない", "\(name) mode \(b0["mode"] ?? "?") \(top(b0)) 行 → \(other)：この窓口の mode \(a0["mode"] ?? "?")、2 秒の間の回数 \(ticks(a0)) → \(ticks(a1))、マウスの形 \(shapes.count) 種 → 戻った \(back) mode \(b1["mode"] ?? "?") \(top(b1)) 行",
            name != other && name == back && ticks(a0) == ticks(a1) && b1["mode"] == "0", shot: true)
        app.terminate()
    }

    /// S427 の仲間：フラットツールバーのボタンで窓口を替える（新規作成）→ マウスを離して戻る。隠れた窓口のボタンに「指している」枠が残らないか
    func testU119_FlatToolbarHover() {
        area = "u119-工具栏按钮"; let f = write("u119-a.txt", Data("a\n".utf8))
        launch(["-SakuraUITestingSettings", Self.tabs8 + ";Toolbar/bToolBarIsFlat=1;KeyBind/KeyBind[019]#1=31340"], newHome: true); _ = openViaPanel(f); editor.click()
        let button = app.descendants(matching: .any)["toolbar.30101"].firstMatch; guard button.waitForExistence(timeout: 3) else { rec("ツールバーの新規作成", "ある", "ない", false); app.terminate(); return }
        func away() { editor.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).hover(); usleep(700_000) }
        func front() -> String { String(app.windows.firstMatch.title.prefix(12)) }
        away(); let start = front(), on = changed8(button) { button.hover(); usleep(600_000) }, off = changed8(button) { away() }
        rec("フラットツールバー：ボタンの上にマウス、離す", "枠が出る、消える（離すと出たときと同じだけ変わる）", "出た点 \(on.count)、消えた点 \(off.count)", on.count > 40 && off.count == on.count, shot: true)
        var way = [String]()
        let back = changed8(button) { button.click(); sleep(1); way.append(front()); away(); for _ in 0..<3 where front() != start { key(XCUIKeyboardKey.F9.rawValue, []); usleep(900_000); way.append(front()) } }
        if back.count > 0 { keepBefore8("u119-前"); _ = shot("u119-戻った後", window) }
        rec("フラットツールバー：新規作成を押す → マウスを離す → F9 で戻る", "最初と同じ絵（枠が残らない）", "違う点 \(back.count) \(back.box)、手前 \(start) → \(way.joined(separator: " → "))", back.count == 0 && way.first != start && way.last == start)
        app.terminate()
    }

    /// 分割した窓のあいだで字を引っぱる：移動・⌥ でコピー・同じ行・逆向き・2 行。取り消しは 1 回で戻る
    /// Dock の見張り（edgeguard.swift）が働くか：画面の下の端よりずっと下を押す・指す
    func testU121_EdgeGuard() {
        area = "u121-Dock 看守"; launch(newHome: true)
        let far = app.windows.firstMatch.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 300, dy: 5000)); EdgeGuard.test = nil; EdgeGuard.stopped = 0
        far.click(); far.rightClick(); far.doubleClick(); let stopped = EdgeGuard.stopped; far.hover(); usleep(700_000); let height = NSEvent.mouseLocation.y
        EdgeGuard.test = self
        rec("画面の外を 3 回押す・1 回指す", "3 回ともしない。マウスは下の端から 60 点の所", "止めた \(stopped) 回、マウスの高さ \(Int(height))", stopped == 3 && height > 50 && height < 80); app.terminate()
    }

    /// S432：メニューを開いたとき、オートスクロール・補完の一覧が終わるか。
    /// 原版は WM_ENTERMENULOOP（CEditWnd.cpp:1474・CEditView.cpp:710）で、メニューを開いただけで終わる。
    /// Mac 版のメニューの項目は CommandTable.perform を通らないので、命令を選んだあとも見る
    func testU122_MenuWhileFloating() {
        area = "u122-打开菜单时"; let f = write("u122.txt", Data((1...3000).map { "\($0) alpha alphabet" }.joined(separator: "\n").utf8))
        launch(["-SakuraUITestingSettings", Self.tabs8], newHome: true); _ = openViaPanel(f); editor.click(); usleep(300_000)
        let pid = NSRunningApplication.runningApplications(withBundleIdentifier: "com.hanagumo.texteditor.autotest").first.map { Int($0.processIdentifier) } ?? -1
        func small() -> [String] {
            ((CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]) ?? []).filter { ($0[kCGWindowOwnerPID as String] as? Int) == pid && (($0[kCGWindowAlpha as String] as? Double) ?? 1) > 0.05 && ($0[kCGWindowLayer as String] as? Int) == 0 }
                .compactMap { ($0[kCGWindowBounds as String] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) } }.filter { $0.width <= 500 && $0.height <= 260 && $0.height > 4 }.map { box9($0) }
        }
        func n(_ v: [String: String], _ k: String) -> Int { Int(v[k] ?? "") ?? -1 }
        let bar = app.menuBars.menuBarItems["編集"].firstMatch
        // 1：メニューを開いて 2 秒、Esc で閉じる
        mouse("click"); mouse("move 0 40"); usleep(700_000); let a = mouse("move 0 40"); bar.click(); sleep(2); _ = shot("u122-自動スクロール中にメニュー", window); esc(); usleep(400_000); let b = mouse("move 0 40")
        rec("オートスクロール中に「編集」メニューを開いて 2 秒、Esc", "開いただけで終わる（原版 WM_ENTERMENULOOP）", "開く前 mode \(a["mode"] ?? "?") \(n(a, "top")) 行 → 閉じたあと mode \(b["mode"] ?? "?") \(n(b, "top")) 行（回数 \(n(a, "ticks")) → \(n(b, "ticks"))）", a["mode"] == "2" && b["mode"] == "0" && n(b, "ticks") - n(a, "ticks") < 6)
        // 2：メニューの命令を選ぶ（すべて選択）
        if b["mode"] == "0" { mouse("click"); mouse("move 0 40"); usleep(500_000) }
        let c = mouse("move 0 40"); _ = menu(["編集", "すべて選択"]); sleep(1); let d = mouse("move 0 40"); sleep(1); let e = mouse("move 0 40")
        rec("オートスクロール中にメニューの「すべて選択」", "終わっている（原版 WM_ENTERMENULOOP・HandleCommand）", "選ぶ前 mode \(c["mode"] ?? "?") \(n(c, "top")) 行 → 選んで 1 秒 mode \(d["mode"] ?? "?") \(n(d, "top")) 行 → また 1 秒 \(n(e, "top")) 行", c["mode"] == "2" && d["mode"] == "0" && n(d, "top") == n(e, "top"), shot: true)
        if e["mode"] != "0" { mouse("click") }
        // 3：補完の一覧を出したままメニューを開く
        editor.click(); key(XCUIKeyboardKey.downArrow.rawValue, .command); key(XCUIKeyboardKey.return.rawValue); key("a"); key("l"); _ = menu(["ツール", "入力補完"]); sleep(1)
        let g = small(); bar.click(); sleep(1); let h = small(); _ = shot("u122-補完の一覧を出してメニュー", window); esc(); usleep(500_000); let i = small()
        rec("補完の一覧を出したまま「編集」メニューを開く、Esc で閉じる", "開いたとき消える（原版 WM_ENTERMENULOOP）", "一覧 \(g) → 開いている間 \(h) → 閉じたあと \(i)", !g.isEmpty && h.isEmpty && i.isEmpty)
        app.terminate()
    }

    /// S433：ツールバーの「検索(ボックス)」。原版（CMainToolBar::AcceptSharedSearchKey、CEditWnd::OnCommand の CBN_KILLFOCUS、ProcSearchBox の VK_TAB）：
    /// 欄にはいつも今の検索文字列が出ている。欄に打ってから本文を押すと、その字が検索文字列になる。Tab で本文に戻る
    func testU123_ToolbarSearchBox() {
        area = "u123-工具栏的检索框"
        launch(["-SakuraUITestingSettings", "Toolbar/nToolBarButtonNum=2;Toolbar/nTBB[000]=2;Toolbar/nTBB[001]=246"], newHome: true); newDoc("foo bar\nbaz foo\nqux foo bar\nfoo"); top()
        let box = app.descendants(matching: .any)["toolbar.searchBox"].firstMatch; guard box.waitForExistence(timeout: 3) else { rec("検索ボックス", "ある", "ない", false, shot: true); app.terminate(); return }
        func shown() -> String { (box.value as? String) ?? "" }
        func blank() { editor.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 420, dy: 12)).click(); usleep(400_000) }
        let f3 = XCUIKeyboardKey.F3.rawValue
        // 1：ダイアログで検索したあとの欄
        key("f", .command); sleep(1); app.typeText("foo"); usleep(300_000); key(XCUIKeyboardKey.return.rawValue); usleep(600_000); if message() != nil { esc() }; esc(); usleep(400_000); let first = shown()
        rec("検索ダイアログで「foo」を探したあとの欄", "foo（原版 AcceptSharedSearchKey）", "「\(first)」", first == "foo", shot: true)
        // 2：欄に打って本文を押す → F3
        box.click(); key("a", .command); app.typeText("bar"); usleep(300_000); blank(); top(); key(f3, []); usleep(500_000); let hit = copied()
        rec("欄に「bar」と打って本文を押し、F3", "bar が選ばれる（原版は欄から出たときに検索文字列にする）", "選ばれた字「\(hit)」、欄「\(shown())」", hit == "bar", shot: true)
        // 3：欄で Tab
        let n = text.count; box.click(); key("a", .command); app.typeText("baz"); key("\t", []); usleep(400_000); app.typeText("Z"); usleep(400_000)
        rec("欄で Tab、1 字打つ", "本文に入る（原版 ProcSearchBox の VK_TAB）", "本文の字数 \(n) → \(text.count)、欄「\(shown())」", text.contains("Z") && !shown().contains("Z"), shot: true)
        app.terminate()
    }

    /// S435：ほかのタブを押したまま少し動いて、同じタブの上で放す。原版は元のタブから離れるまでドラッグにしない（CTabWnd::OnTabMouseMove の DRAG_CHECK）ので、切り替わる。
    /// S434：タブを窓口の外・ほかの編集の窓口の上へ引っぱっている間のマウスの形（原版：分離の形・結合の形。放すとその通りになる）
    func testU124_TabPressAndDrag() {
        area = "u124-按着标签滑一下"; let files = ["a", "b"].map { n in write("u124-\(n).txt", Data("\(n) alpha\n".utf8)) }
        launch(["-SakuraUITestingSettings", Self.tabs8 + ";KeyBind/KeyBind[019]#1=31340"], newHome: true); for u in files { _ = openViaPanel(u); usleep(300_000) }; editor.click()
        func front() -> String { String(app.windows.matching(NSPredicate(format: "title != ''")).firstMatch.title.prefix(8)) }
        func bar() -> XCUIElement { app.windows.matching(NSPredicate(format: "title != ''")).firstMatch.descendants(matching: .any)["tabBar"].firstMatch }
        func at(_ dx: CGFloat, _ dy: CGFloat = 12) -> XCUICoordinate { bar().coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: dx, dy: dy)) }
        for (what, x, y) in [("動かさずに", 0, 0), ("右へ 3 点動いて", 3, 0), ("右へ 6 点動いて", 6, 0), ("右へ 10 点動いて", 10, 0), ("下へ 5 点動いて", 0, 5)] as [(String, CGFloat, CGFloat)] {
            for _ in 0..<3 where !front().hasPrefix("u124-b") { key(XCUIKeyboardKey.F9.rawValue, []); usleep(700_000) }
            let from = front(); if x == 0 && y == 0 { at(24).click() } else { at(24).click(forDuration: 0.08, thenDragTo: at(24 + x, 12 + y)) }
            usleep(900_000); let now = front()
            rec("ほかのタブを押して、\(what)、同じタブの上で放す", "切り替わる（原版は元のタブから離れるまでドラッグにしない）", "\(from) → \(now)", from.hasPrefix("u124-b") && now.hasPrefix("u124-a"), shot: x == 6)
        }
        // 引っぱっている間の形：止めている間に別のスレッドで見る
        func pull(_ name: String, _ to: XCUICoordinate) -> (size: String, same: Bool) {
            var last: NSCursor?, on = true; let done = DispatchSemaphore(value: 0)
            DispatchQueue.global().async { while on { if NSEvent.pressedMouseButtons & 1 != 0, let c = NSCursor.currentSystem { last = c }; usleep(40_000) }; done.signal() }	// 放した後の矢印は見ない
            DispatchQueue.global().asyncAfter(deadline: .now() + 60) { on = false }
            at(24).click(forDuration: 0.15, thenDragTo: to, withVelocity: 500, thenHoldForDuration: 1.5); let held = last; on = false; done.wait()
            guard let held, let tiff = held.image.tiffRepresentation, let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else { return ("見えない", false) }
            try? png.write(to: Self.shotDir.appendingPathComponent("u124-指针-\(name).png")); return ("\(Int(held.image.size.width))×\(Int(held.image.size.height)) 点の位置 \(Int(held.hotSpot.x)),\(Int(held.hotSpot.y))", true)
        }
        for _ in 0..<3 where !front().hasPrefix("u124-a") { key(XCUIKeyboardKey.F9.rawValue, []); usleep(700_000) }
        let w = app.windows.firstMatch.frame, n0 = app.windows.matching(NSPredicate(format: "title != ''")).count
        let out = pull("窗口外", at(24).withOffset(CGVector(dx: w.maxX + 60 - w.minX - 24, dy: 180))); sleep(1); let n1 = app.windows.matching(NSPredicate(format: "title != ''")).count
        rec("タブを窓口の外へ引っぱる", "形は「分離」（原版 cursor_tab_separate）。放すと新しい窓口", "形 \(out.size)（shots/u124-指针-窗口外.png を見る）、窓口 \(n0) → \(n1)、手前 \(front())", n1 == n0 + 1, shot: true)
        app.terminate()
    }

    /// 原版のダイアログの .cpp と 1 つずつ比べて見つけた違い（S439〜S447）を、本物の App で
    func testU125_DialogsLikeOriginal() {
        area = "u125-对话框和原版对照"; let down = XCUIKeyboardKey.downArrow.rawValue, right = XCUIKeyboardKey.rightArrow.rawValue, tab = XCUIKeyboardKey.tab.rawValue
        func panel(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(NSPredicate(format: "elementType IN %@ AND title == %@", [XCUIElement.ElementType.window.rawValue, XCUIElement.ElementType.dialog.rawValue], id)).firstMatch }
        // S440：選んで「置換」を開いたときの範囲
        func scope(_ what: String, _ want: String) {
            _ = menu(["検索", "置換..."]); let r = app.radioButtons["replaceSelectedArea"].firstMatch; guard r.waitForExistence(timeout: 4) else { rec("\(what)、「置換」を開く", want, "没出", false); return }
            let on = "\(r.value ?? "?")" == "1" ? "選択範囲" : "ファイル全体"; _ = shot("u125-置換-\(what)-本文", app.windows.matching(NSPredicate(format: "title CONTAINS 'u125'")).firstMatch); _ = shot("u125-置換-\(what)-ダイアログ", panel("置換")); esc(); usleep(300_000)
            rec("\(what)、「置換」を開く", want, on, on == want)
        }
        _ = openPathLaunch(write("u125-rows.txt", Data((1...6).map { "row\($0) alpha bravo" }.joined(separator: "\n").utf8))); editor.click()
        goLine(2); for _ in 0..<2 { key(down, .shift) }; scope("ふつうに 3 行選んで", "選択範囲")
        goLine(2); for _ in 0..<4 { key(right, .shift) }; scope("1 行の中の 4 字を選んで", "ファイル全体")
        goLine(2); _ = menu(["編集", "矩形選択", "矩形範囲選択開始"]); for _ in 0..<2 { key(down) }; for _ in 0..<4 { key(right) }; scope("矩形で 3 行選んで", "選択範囲"); app.terminate()
        launch(["-SakuraUITestingSettings", "Types(.txt)/nMaxLineKetas=30;Types(.txt)/nTextWrapMethod=1", "-SakuraUITestingOpenPath", write("u125-wrap.txt", Data(String(repeating: "alpha bravo charlie ", count: 8).utf8)).path], newHome: true); _ = documentWindow("u125-wrap.txt").waitForExistence(timeout: 15); editor.click(); goLine(1)
        for _ in 0..<2 { key(down, .shift) }; scope("折り返した長い 1 行の中で 3 行選んで", "選択範囲")
        // S439：動かして閉じた「検索」「置換」をまた開く
        for (name, item) in [("検索", "検索..."), ("置換", "置換...")] {
            _ = menu(["検索", item]); let w = panel(name); guard w.waitForExistence(timeout: 4) else { rec("「\(name)」", "出る", "没出", false); continue }
            let a = w.frame; w.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: a.width / 2, dy: 10)).click(forDuration: 0.2, thenDragTo: w.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: a.width / 2 + 160, dy: 190))); usleep(500_000)
            let b = w.frame; esc(); usleep(500_000); _ = menu(["検索", item]); _ = w.waitForExistence(timeout: 4); let c = w.frame; esc(); usleep(300_000)
            rec("「\(name)」を動かして、閉じて、また開く", "動かした所（原版）", "はじめ \(Int(a.minX)),\(Int(a.minY)) → 動かした \(Int(b.minX)),\(Int(b.minY)) → また開く \(Int(c.minX)),\(Int(c.minY))", abs(b.minX - a.minX) > 100 ? abs(c.minX - b.minX) < 3 && abs(c.minY - b.minY) < 3 : nil)
        }
        app.terminate()
        // S441：.sql の「指定行へジャンプ」
        _ = openPathLaunch(write("u125-pkg.sql", Data("-- a\n\nCREATE OR REPLACE PACKAGE foo IS\nEND foo;\n/\n\nCREATE OR REPLACE PACKAGE BODY foo IS\nEND foo;\n/\n".utf8))); editor.click(); _ = menu(["検索", "指定行へジャンプ..."])
        let list = app.descendants(matching: .any)["jumpPlsqlBlocks"].firstMatch; if list.waitForExistence(timeout: 4) {
            let chosen = "\(list.value ?? "")", on = "\(app.checkBoxes["jumpPlsql"].firstMatch.value ?? "?")"
            rec("PACKAGE が 2 つある .sql で「指定行へジャンプ」", "一覧に「7 行 … パッケージ仕様部」、「PL/SQLコンパイルエラー行を処理する」に印（原版）", "一覧「\(chosen)」、印 \(on)", chosen.contains("パッケージ") && on == "1", shot: true)
        } else { rec("指定行へジャンプ", "出る", "没出", false) }
        for _ in 0..<2 { esc(); usleep(200_000) }; app.terminate()
        // S444：「DIFF差分表示」の一覧をダブルクリック
        launch(newHome: true); for n in ["x", "y"] { _ = openViaPanel(write("u125-\(n).txt", Data("\(n)\nsame\n".utf8))); usleep(400_000) }; editor.click(); _ = menu(["検索", "DIFF差分表示..."])
        let files = app.descendants(matching: .any)["IDC_LIST_DIFF_FILES"].firstMatch; if files.waitForExistence(timeout: 4) {
            let row = files.descendants(matching: .staticText).firstMatch; _ = shot("u125-DIFF差分表示", panel("DIFF差分表示")); (row.exists ? row : files).doubleClick(); usleep(900_000); let gone = !files.exists
            rec("「DIFF差分表示」の一覧をダブルクリック", "OK と同じ（閉じて差分を出す。原版）", gone ? "閉じた" : "何も起きない（開いたまま）", gone); if !gone { esc() }
        } else { rec("DIFF差分表示", "出る", "没出", false) }
        // S447：「印刷ページ設定」のフォント高に 1 桁
        _ = menu(["ファイル", "印刷ページ設定..."]); let h = app.textFields["IDC_EDIT_FONTHEIGHT"].firstMatch; if h.waitForExistence(timeout: 4) {
            func size() -> String { "\(app.staticTexts["IDC_STATIC_FONTSIZE"].firstMatch.value ?? "?")" }
            let was = size(); h.click(); h.typeKey("a", modifierFlags: .command); h.typeText("8"); h.typeKey(tab, modifierFlags: []); usleep(500_000); let now = size(); _ = shot("u125-印刷ページ設定", panel("印刷ページ設定"))
            rec("「印刷ページ設定」のフォント高に 8 を入れて Tab", "2.2pt（原版は欄を離れるときに計算し直す）", "\(was) → \(now)", now.contains("2.2")); esc()
        } else { rec("印刷ページ設定", "出る", "没出", false) }
        app.terminate()
    }

    /// S451：もう開いているファイルを「開く」で違う文字コードを選んで開く（原版は「開き直す」を使うように知らせる）
    /// S452：「開く」の「読み取り専用ファイルとして開く」（原版にはチェックがあり、付けるとビューモードで開く）
    func testU127_OpenDialogChoices() {
        area = "u127-打开面板的选项"; let a = write("u127-a.txt", Data("abc\n日本語\n".utf8)), b = write("u127-b.txt", Data("ro\n".utf8))
        func panel() -> XCUIElement? { for _ in 0..<20 { for q in [app.dialogs["open-panel"], app.windows["open-panel"], app.sheets["open-panel"]] where q.exists { return q }; usleep(250_000) }; return nil }
        func choose(_ url: URL) { setInput("com.apple.keylayout.ABC"); app.typeKey("g", modifierFlags: [.command, .shift]); sleep(1); app.typeText(url.path); app.typeKey(.return, modifierFlags: []); sleep(1); app.typeKey(.return, modifierFlags: []); sleep(2) }
        launch(newHome: true); _ = openViaPanel(a); sleep(1); editor.click(); key("o", .command)
        if let p = panel() {
            let pop = p.popUpButtons["encoding"].firstMatch; pop.click(); let item = pop.menuItems["SJIS"].firstMatch; if item.waitForExistence(timeout: 3) { item.click() } else { esc() }
            let chosen = "\(pop.value ?? "?")"; choose(a); let said = message(), now = "\(app.staticTexts["statusBar.encoding"].firstMatch.value ?? "?")"
            rec("もう開いているファイルを「開く」で \(chosen) を選んで開く", "「開き直す」を使うように知らせる（原版）", "知らせ \(said ?? "なし")、文字コード \(now)", said?.contains("開き直す") == true, shot: true); if said != nil { _ = clickButton(["OK"]) }
        } else { rec("「開く」", "出る", "没出", false) }
        usleep(500_000); editor.click(); key("o", .command)
        if let p = panel() {
            let check = p.checkBoxes.matching(NSPredicate(format: "title CONTAINS '読み取り専用'")).firstMatch, there = check.waitForExistence(timeout: 3)
            rec("「開く」の「読み取り専用ファイルとして開く」", "ある（原版）", there ? "ある" : "ない", there, shot: true)
            if there {
                check.click(); choose(b); let title = app.windows.allElementsBoundByIndex.map(\.title).first { $0.contains("u127-b") } ?? "没出"
                rec("チェックを付けて開く", "ビューモード（原版）", title, title.contains("ビューモード"), shot: true)
                documentWindow("u127-b.txt").textViews["editor"].firstMatch.typeText("x"); usleep(300_000); rec("ビューモードで字を打つ", "変わらない", "\(text.prefix(12))", text.hasPrefix("ro"))
            } else { esc() }
        } else { rec("「開く」（2 回目）", "出る", "没出", false) }
        app.terminate()
    }

    /// Windows 版のソースから見つけた違い（A18・B42・C53・D87・D93）を本物の App で確かめる。
    /// 保存・開くのパネルに人のフォルダー名が出るので、GitHub の使い捨ての機械だけで動かす
    func testU128_ReloadSaveOverMiniMap() {
        area = "u128-原版との違い"; guard FileManager.default.fileExists(atPath: "/Users/runner") else { return }
        func titles9() -> [String] { app.windows.allElementsBoundByIndex.map(\.title) }
        func mode() -> String { "\(app.staticTexts["statusBar.insMode"].firstMatch.value ?? "?")" }
        func next() -> String { _ = menu(["検索", "ブックマーク", "次のブックマークへ"]); usleep(300_000); return rowCol }
        // B42・D93：ブックマーク・移動履歴・上書きモードと「開き直す」
        let a = write("u128-a.txt", Data((1...30).map { "line \($0)" }.joined(separator: "\n").utf8)); launch(newHome: true); _ = openViaPanel(a); sleep(1); editor.click()
        for n in [5, 12] { goLine(n); _ = menu(["検索", "ブックマーク", "ブックマーク設定・解除"]) }
        goLine(1); let before = [next(), next()]; goLine(20); _ = menu(["編集", "移動", "現在位置を移動履歴に登録"]); goLine(1); let ins = mode(); _ = menu(["設定", "挿入／上書きモード切り替え"]); usleep(300_000); let over = mode()
        _ = menu(["ファイル", "開き直す", "開き直す"]); sleep(2); let again = mode(), history = menuEnabled(["編集", "移動", "移動履歴: 前へ"]); goLine(1); let after = [next(), next()]
        rec("B42 ブックマークを付けてから「開き直す」", "ブックマークが残る（原版）", "前 \(before)、後 \(after)", before == after, shot: true)
        rec("D93 移動履歴と上書きモードの後で「開き直す」", "移動履歴は空、モードは初めのまま（原版）", "モード \(ins) → \(over) → 開き直した後 \(again)、「移動履歴: 前へ」は\(history == true ? "押せる" : "灰色")", again == ins && over != ins && history != true); app.terminate()
        // C53：途中で切れた UTF-16（1 バイト余る）
        let cut = write("u128-cut.txt", Data([0xFF, 0xFE] + Array("abc\r\nlast".utf16).flatMap { [UInt8($0 & 255), UInt8($0 >> 8)] } + [0x41])); launch(newHome: true); _ = openViaPanel(cut); sleep(1)
        let lost = message(); if lost != nil { _ = clickButton(["OK"]) }; usleep(500_000); editor.click(); let t0 = text; editor.typeText("x"); usleep(400_000); let name = titles9().first { $0.contains("u128-cut") } ?? "没出"
        rec("C53 文字が失われるファイルを開く", "知らせの後ビューモードになり、打っても変わらない（原版）", "知らせ \(lost ?? "なし")、題名 \(name)、x を打つと\(t0 == text ? "変わらない" : "変わる")", lost != nil && name.contains("ビューモード") && t0 == text, shot: true); app.terminate()
        // A18：別のウィンドウで開いているファイルへ「名前を付けて保存」
        let first = write("u128-over.txt", Data("original\n".utf8)), other = write("u128-other.txt", Data("other\n".utf8)); launch(newHome: true); _ = openViaPanel(first); sleep(1); editor.click(); editor.typeText("EDITED ")
        _ = openViaPanel(other); sleep(1); documentWindow("u128-other.txt").textViews["editor"].firstMatch.click(); key("s", [.command, .shift]); let sheet = app.sheets.firstMatch
        if sheet.waitForExistence(timeout: 5) {
            let field = sheet.textFields["saveAsNameTextField"]; field.click(); field.typeKey("a", modifierFlags: .command); field.typeText("u128-over.txt"); sheet.buttons["保存"].firstMatch.click(); usleep(1_200_000)
            _ = clickButton(["置き換え", "置き換える"]); sleep(2);	// macOS 26・27 は「置き換え」
            let said = message(); _ = shot("u128-別のウィンドウのファイルへ保存"); if said != nil { _ = clickButton(["OK"]) }; usleep(500_000)
            let names = titles9(), disk = (try? String(contentsOf: first, encoding: .utf8)) ?? "?"
            rec("A18 別のウィンドウで開いているファイルへ「名前を付けて保存」", "「使用中です」と知らせて保存しない。どちらの窓も残る（原版）", "知らせ \(said ?? "なし")、窓 \(names)、ファイルの中身 \(disk.debugDescription)",
                said?.contains("使用中") == true && disk == "original\n" && names.contains { $0.contains("u128-over") } && names.contains { $0.contains("u128-other") }, shot: true)
        } else { rec("A18「名前を付けて保存」", "パネルが出る", "没出", false, shot: true) }
        app.terminate()
        // D87：ミニマップの説明はマウスの左
        launch(newHome: true); _ = openViaPanel(a); editor.click(); _ = menu(["設定", "ミニマップを表示"]); sleep(1); let m = app.scrollViews["miniMap"].firstMatch, tip = app.staticTexts["keywordTip"].firstMatch
        if m.waitForExistence(timeout: 3) {
            let spot = m.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0)).withOffset(CGVector(dx: 0, dy: 60)); spot.hover(); usleep(300_000); spot.withOffset(CGVector(dx: 1, dy: 2)).hover(); sleep(1)
            let seen = tip.exists, f = seen ? tip.frame : .zero, x = spot.screenPoint.x; try? XCUIScreen.main.screenshot().pngRepresentation.write(to: Self.shotDir.appendingPathComponent("u128-ミニマップの説明-SCREEN.png"))
            rec("D87 ミニマップの上でマウスを止める", "説明はマウスの左（原版）", seen ? "マウス x \(Int(x))、説明 \(box9(f))、ミニマップ \(box9(m.frame))" : "出ない", seen && f.maxX <= x + 4)
        } else { rec("D87 ミニマップ", "出る", "没出", false) }
        app.terminate()
    }

    /// GitHub の界面テスト testRegisteredMacroAndCancelDialog がときどき落ちた訳：名前の欄に日本語を打った直後に、入力欄の下へ小さい窓（84×77 点）が出て、
    /// XCTest がそれを割り込みと見なす。その窓が何か（XCTest は日本語を打つ前後で入力ソースを変えるので、macOS の入力ソースの印のはず）を、英字のときと比べる。
    /// 入力ソースを変えるので、GitHub の使い捨ての機械だけで動かす
    func testU126_SmallWindowAfterTyping() {
        area = "u126-输入框旁边的小窗"; guard FileManager.default.fileExists(atPath: "/Users/runner") else { return }
        launch(newHome: true); editor.click(); key(",", .command); let w = app.windows["CommonSettings"].firstMatch
        guard w.waitForExistence(timeout: 5) else { rec("共通設定", "出る", "没出", false); return }
        w.staticTexts["CommonSettingsPage_マクロ"].click(); let name = w.textFields["IDC_MACRONAME"].firstMatch; _ = name.waitForExistence(timeout: 3)
        let pid = NSRunningApplication.runningApplications(withBundleIdentifier: "com.hanagumo.texteditor.autotest").first.map { Int($0.processIdentifier) } ?? -1
        func windows() -> [String] {
            ((CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]) ?? []).filter { ($0[kCGWindowOwnerPID as String] as? Int) == pid }.compactMap { info in
                (info[kCGWindowBounds as String] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) }.map { "\(box9($0)) 層 \(info[kCGWindowLayer as String] ?? "?") 濃さ \(info[kCGWindowAlpha as String] ?? "?")" }
            }
        }
        for round in 1...3 { for (what, text) in [("英字", "hello"), ("日本語", "こんにちは")] {
            name.click(); name.typeKey("a", modifierFlags: .command); usleep(1_500_000); let before = Set(windows()); name.typeText(text)
            var seen = [String: Int](), shots = 0; let start = Date()
            while Date().timeIntervalSince(start) < 3 {
                let new = windows().filter { !before.contains($0) }; for x in new { seen[x, default: 0] += 1 }
                if !new.isEmpty && shots < 2 { shots += 1; try? XCUIScreen.main.screenshot().pngRepresentation.write(to: Self.shotDir.appendingPathComponent("u126-\(round)-\(what)-\(shots)-SCREEN.png")) }
                usleep(40_000)
            }
            rec("\(round) 回目：名前の欄に\(what)を打った後の 3 秒に出た窓", "（記録だけ）", seen.isEmpty ? "なし" : seen.sorted { $0.key < $1.key }.map { "\($0.key) ×\($0.value)" }.joined(separator: "、"), true)
        } }
        app.terminate()
    }

    /// （前からの testT02・testT17 の S15 は、下の窓がスクロールしているとルーラーの上で放していて、何も起きなかった）
    /// 落とす所は 1 桁目の左端より 4 点左（1 桁目の右半分は 2 桁目。遅い機械では、放した所が数点ずれることがある）
    func testU120_PaneDrag() {
        area = "u120-窗格之间拖动"; let right = XCUIKeyboardKey.rightArrow.rawValue, down = XCUIKeyboardKey.downArrow.rawValue
        let all = Self.wide, rows = all.split(separator: "\n").map(String.init)	// grid() は 1〜4 行めが 50 字より長いときだけ正しい
        for (split, name) in [("上下に分割", "上下"), ("左右に分割", "左右")] {
            _ = openPathLaunch(write("u120-\(name == "上下" ? "v" : "h").txt", Data(all.utf8))); let g = grid(); _ = menu(["ウィンドウ", split]); sleep(1)
            let panes = app.scrollViews.matching(identifier: "editorPane").allElementsBoundByIndex.map(\.frame).filter { $0.width > 50 && $0.height > 50 }.sorted { ($0.minY, $0.minX) < ($1.minY, $1.minX) }
            guard panes.count == 2 else { rec("\(name)に分割", "窓 2 つ", "\(panes.count)", false, shot: true); continue }
            func view(_ i: Int) -> XCUIElement { app.textViews.matching(identifier: "editor").allElementsBoundByIndex.first { panes[i].contains(CGPoint(x: $0.frame.midX, y: panes[i].midY)) && abs($0.frame.minX - panes[i].minX) < 60 && ($0.frame.intersection(panes[i]).height > 50) } ?? editor }
            func spot(_ i: Int, _ line: Int, _ col: CGFloat) -> XCUICoordinate { view(i).coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: g.x0 + (col - 1) * g.w + 1, dy: g.y0 + (CGFloat(line) - 0.5) * g.h)) }
            func seen(_ i: Int, _ line: Int) -> Bool { let y = view(i).frame.minY + g.y0 + (CGFloat(line) - 0.5) * g.h; return y > panes[i].minY + 16 && y < panes[i].maxY - 16 }
            func go(_ i: Int, _ line: Int) { window.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: panes[i].midX - window.frame.minX, dy: panes[i].midY - window.frame.minY)).click(); usleep(200_000); goLine(line) }
            // どの窓から、選ぶ行・桁・字数（行なら -行数）、どの窓の何行目の行頭へ、⌥
            let cases: [(String, Int, Int, Int, Int, Int, Int, Bool)] = [("移動", 0, 1, 7, 5, 1, 3, false), ("⌥ でコピー", 0, 1, 7, 5, 1, 3, true), ("同じ行へ移動", 0, 1, 7, 5, 1, 1, false), ("逆向きに移動", 1, 4, 7, 5, 0, 2, false),
                ("逆向きに同じ行へ ⌥ でコピー", 1, 2, 7, 5, 0, 2, true), ("2 行を移動", 0, 2, 1, -2, 1, 6, false), ("2 行を上の行へ移動（逆向き）", 1, 5, 1, -2, 0, 2, false)]
            for (what, from, line, col, n, to, target, copy) in cases {
                go(to, 1); go(from, 1); goLine(line); for _ in 1..<max(1, col) { key(right) }
                if n > 0 { for _ in 0..<n { key(right, .shift) } } else { for _ in 0..<(-n) { key(down, .shift) } }
                let sel = copied(), before = text
                var want = Array(before), start = 0; for r in rows.prefix(line - 1) { start += r.count + 1 }; start += col - 1; var drop = 0; for r in rows.prefix(target - 1) { drop += r.count + 1 }
                let piece = Array(sel); if copy { want.insert(contentsOf: piece, at: drop) } else { want.removeSubrange(start..<min(want.count, start + piece.count)); want.insert(contentsOf: piece, at: drop > start ? drop - piece.count : drop) }
                let ready = seen(from, line) && seen(to, target), a = spot(from, line, CGFloat(col) + 2), b = spot(to, target, 1).withOffset(CGVector(dx: -4, dy: 0))
                // 着いてから少し待って放す（遅い機械では、放したときの位置が 1〜2 コマ前のままになり、1 行ずれた所に落ちたことがある）
                func drag() { a.click(forDuration: 0.6, thenDragTo: b, withVelocity: .default, thenHoldForDuration: 0.4) }
                if copy { XCUIElement.perform(withKeyModifiers: .option) { drag() } } else { drag() }
                sleep(1); let after = text, now = copied(); _ = shot("u120-\(name)-\(what)", window); key("z", .command); usleep(500_000); let undone = text
                let shown = after.components(separatedBy: "\n").prefix(max(line, target) + 1).map { String($0.prefix(22)) }.joined(separator: "|")
                rec("\(name)：\(what)（\(from == 0 ? "1" : "2") つ目の窓の \(line) 行 → もう一方の \(target) 行の頭）", "動く・落とした所が選ばれている・取り消し 1 回で戻る", "見えている \(ready)、\(after == String(want) ? "正しい" : "違う：\(shown)")、選ばれているのは \(now == sel ? "同じ" : "「\(now.prefix(20))」")、取り消し \(undone == all ? "戻った" : "戻らない")",
                    ready && before == all && after == String(want) && now == sel && undone == all)
                if undone != all { for _ in 0..<4 where text != all { key("z", .command); usleep(300_000) } }
            }
            app.terminate()
        }
    }

    /// sus9i の testE02 で一度だけ、「共通設定」のドロップダウンで選んだ 1 秒後の画面に、編集の窓口がかぶって写った。窓口サーバーの記録では
    /// 「共通設定」がずっと手前で、App は編集の窓口を手前に出していない。同じ操作を 5 分くり返して、写った画面と CGWindowList の順番の両方を見る
    func testU129_SettingsStaysInFront() {
        area = "u129-設定が手前"; let f = ["a", "b", "c"].map { write("u129-\($0).txt", Data("\($0)\n".utf8)) }
        launch(newHome: true); set8("CommonSettings", "タブバー", [("IDC_CHECK_DispTabWnd", "on"), ("IDC_CHECK_DispTabWndMultiWin", "on")]); app.terminate(); launch(); for u in f { _ = openViaPanel(u); usleep(300_000) }
        let began = Date(), values = ["常に表示", "自動表示", "なし"]; var n = 0, covered: [String] = [], order: [String] = [], base: Img8?
        while Date().timeIntervalSince(began) < 300 {
            editor.click(); let e = app.windows.allElementsBoundByIndex.first { $0.title.hasPrefix("u129-") }?.frame ?? .zero, w = page8("CommonSettings", "タブバー"), d = w.frame
            guard w.exists, e.intersects(d) else { rec("「共通設定」と編集の窓口が重なる", "重なる", "\(e) \(d)", false); break }
            // 重なる所（共通設定の左下。選んでも変わらない）だけを比べる。画素は 2 倍
            let o = e.intersection(d).offsetBy(dx: -d.minX, dy: -d.minY).insetBy(dx: 4, dy: 4); func part(_ i: Img8) -> Img8 { let k = CGFloat(i.w) / d.width; return i.crop(CGRect(x: o.minX * k, y: o.minY * k, width: o.width * k, height: o.height * k)) }
            for _ in 0..<6 where Date().timeIntervalSince(began) < 300 {
                _ = put8(w, "IDC_CHECK_DispTabClose", values[n % 3]); n += 1; guard let i = img8(w) else { continue }
                let list = cgWindows().map(\.frame), a = list.firstIndex { abs($0.minX - d.minX) < 2 && abs($0.minY - d.minY) < 2 && abs($0.width - d.width) < 2 }, b = list.firstIndex { abs($0.minX - e.minX) < 2 && abs($0.minY - e.minY) < 2 && abs($0.width - e.width) < 2 }
                if let a, let b, a > b { order.append("\(n) 回目") }
                if base == nil { base = part(i); _ = shot("u129-もと", w) }
                if let x = base, diff8(x, part(i)).count > 2000 { covered.append("\(n) 回目 \(Date().formatted(date: .omitted, time: .standard))"); _ = shot("u129-かぶった-\(n)", w); usleep(600_000); if let j = img8(w) { covered.append(diff8(x, part(j)).count > 2000 ? "0.6 秒後もかぶっている" : "0.6 秒後は戻った") } }
            }
            esc(); usleep(400_000)
        }
        rec("「共通設定」のドロップダウンで選んだ後も「共通設定」が手前", "画面でも窓口の順番でも、いつも手前", "\(n) 回：かぶって写った \(covered)、順番が後ろ \(order)", covered.isEmpty && order.isEmpty && n > 20, shot: true); app.terminate()
    }
}
