// Finder・Dock・ほかの App との間で、本当のマウスでドラッグする：run.sh dragtest <App のパス> <結果のフォルダー> [場面の名前の一部]
// MARK: - 場面

scene("1 Finder → 編集画面（無題）") {
    launch(); guard let p = icon("a.txt") else { rec("Finder の a.txt", "見つかる", "見つからない", nil); shot("finder"); return }
    let to = middle(front()); shot("はじめ"); drag(p, to); let s = answers("com.apple.finder"); shot("落とした直後"); usleep(1_500_000); shot("落として 1.5 秒")
    rec("落としたあと Finder は動くか", "すぐ答える", s, s.hasPrefix("すぐ"))
    let menu = choose("ファイルを開く", near: to); rec("落とした所のメニュー", "4 項目", "\(menu ?? [])", menu?.count == 4)
    let ok = wait(5) { titles().contains { $0.hasPrefix("a.txt") } }; rec("「ファイルを開く」", "a.txt が、この窓口に開く", "\(titles())、「\(text(front()).prefix(20))」", ok && titles().count == 1); shot("開いた後")
    rec("前に出る App", "Sakura Note", NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "", NSWorkspace.shared.frontmostApplication?.bundleIdentifier == bundleID)
    click(CGPoint(x: middle(front()).x, y: middle(front()).y)); key(kZ); key(kS, .maskCommand); sleep(1)
    let now = (try? String(contentsOf: files.appendingPathComponent("a.txt"), encoding: .utf8)) ?? ""; rec("z を打って ⌘S", "ファイルに z が入る（落としたファイルは保存できる）", now, now.contains("z"))
}
scene("2 もう 1 つ落とす") {
    launch(); guard let p = icon("b.txt") else { rec("Finder の b.txt", "見つかる", "見つからない", nil); return }
    let n = titles().count, to = middle(front()); drag(p, to); _ = choose("ファイルを開く", near: to); let ok = wait(5) { titles().contains { $0.hasPrefix("b.txt") } }
    rec("b.txt を落とす", "新しい窓口に開く", "窓口 \(n) → \(titles())", ok); shot("2つ目")
}
scene("3 3 つまとめて落とす") {
    launch(); guard let w = finderWindow(), let a = icon("c1.txt"), icon("c3.txt") != nil else { rec("Finder の c1.txt", "見つかる", "見つからない", nil); return }
    AXUIElementPerformAction(w, kAXRaiseAction as CFString); running("com.apple.finder")?.activate(); usleep(600_000)
    click(a); for n in ["c2.txt", "c3.txt"] { if let q = icon(n) { let e1 = CGEvent(mouseEventSource: source, mouseType: .leftMouseDown, mouseCursorPosition: q, mouseButton: .left)!, e2 = CGEvent(mouseEventSource: source, mouseType: .leftMouseUp, mouseCursorPosition: q, mouseButton: .left)!; for e in [e1, e2] { e.flags = .maskCommand; e.post(tap: .cghidEventTap); usleep(80_000) } } }
    let to = middle(front()), before = titles(); drag(a, to); _ = choose("ファイルを開く", near: to); _ = wait(6) { titles().filter { $0.hasPrefix("c") }.count >= 3 }
    rec("3 つまとめて落とす", "3 つとも開く", "\(before) → \(titles())", ["c1", "c2", "c3"].allSatisfy { n in titles().contains { $0.hasPrefix(n) } }); shot("3つ")
}
scene("4 パス名・ファイル名・キャンセル") {
    quit(); launch(); guard let p = icon("d.txt") else { rec("Finder の d.txt", "見つかる", "見つからない", nil); return }
    var to = middle(front()); drag(p, to); _ = choose("ファイル名貼り付け", near: to); rec("ファイル名貼り付け", "d.txt", text(front()), text(front()).contains("d.txt"))
    click(to); key(kA, .maskCommand); key(51); to = middle(front()); drag(p, to); _ = choose("パス名貼り付け", near: to); rec("パス名貼り付け", files.appendingPathComponent("d.txt").path, text(front()), text(front()).contains("/dragfiles/d.txt"))
    click(to); key(kA, .maskCommand); key(51); to = middle(front()); drag(p, to); _ = choose("キャンセル", near: to); rec("キャンセル", "何も変わらない", "\(titles())「\(text(front()))」", text(front()).isEmpty)
    to = middle(front()); drag(p, to); sleep(1); key(kEsc); usleep(500_000); let e = at(CGPoint(x: to.x + 40, y: to.y + 14)); rec("メニューで Esc", "メニューが閉じる", "その場所にあるもの \(e.role)「\(e.title)」、Finder は \(answers("com.apple.finder"))", e.role != (kAXMenuItemRole as String)); shot("Escの後")
    if e.role == (kAXMenuItemRole as String) { click(CGPoint(x: to.x - 60, y: to.y + 200)); usleep(500_000); rec("メニューの外をクリック", "メニューが閉じる", "\(at(CGPoint(x: to.x + 40, y: to.y + 14)))", at(CGPoint(x: to.x + 40, y: to.y + 14)).role != (kAXMenuItemRole as String)) }
}
scene("5 フォルダー") {
    quit(); launch(); guard let p = icon("folder") else { rec("Finder の folder", "見つかる", "見つからない", nil); return }
    let to = middle(front()); drag(p, to); _ = choose("ファイルを開く", near: to); sleep(3); shot("フォルダー"); rec("フォルダーを落とす", "そのフォルダーの「開く」が出る", "窓口 \(titles())", nil); key(kEsc); sleep(1)
}
scene("6 窓口のほかの場所") {
    quit(); launch(); guard let w = front(), let p = icon("d.txt") else { rec("用意", "できる", "できない", nil); return }
    let f = frame(w); for (n, q) in [("タイトルバー", CGPoint(x: f.midX, y: f.minY + 12)), ("メニュー・ツールバー", CGPoint(x: f.midX, y: f.minY + 62)), ("ステータスバー", CGPoint(x: f.midX, y: f.maxY - 10)), ("行番号", CGPoint(x: f.minX + 8, y: f.minY + 160))] {
        drag(p, q); sleep(1); let e = at(CGPoint(x: q.x + 40, y: q.y + 14)); rec("\(n) に落とす", "落ちないか、編集画面と同じメニュー", "\(titles())、その場所 \(e.role)「\(e.title)」", nil); shot("落とす-\(n)"); if e.role == (kAXMenuItemRole as String) { _ = choose("キャンセル", near: q) }
    }
}
scene("7 TextEdit との間で文字") {
    quit(); launch(); let note = files.appendingPathComponent("note.txt"); put("note.txt", "WORDS from textedit\n"); shell("/usr/bin/open", ["-a", "TextEdit", note.path])
    _ = wait(10) { !windows("com.apple.TextEdit").isEmpty }; guard let t = windows("com.apple.TextEdit").first else { rec("TextEdit", "開く", "開かない", nil); return }
    place(t, lower); usleep(600_000); guard let area = editor(t) ?? find(t, { string($0, kAXRoleAttribute) == kAXTextAreaRole }) else { rec("TextEdit の文字の欄", "ある", "ない", nil); return }
    let a = frame(area), word = CGPoint(x: a.minX + 22, y: a.minY + 8); click(word, count: 2); usleep(500_000); let to = middle(front()); drag(word, to); sleep(1)
    rec("TextEdit → Sakura Note", "WORDS が入る", "「\(text(front()))」、TextEdit「\(string(area, kAXValueAttribute))」", text(front()).contains("WORDS")); shot("TextEditから")
    guard let w = front(), let e = editor(w) else { return }
    running(bundleID)?.activate(); usleep(400_000); click(middle(w)); key(kA, .maskCommand); key(51); for c: CGKeyCode in [kZ, kA, kZ] { key(c) }; let ef = frame(e), mine = CGPoint(x: textStart(e).x + 6, y: ef.minY + 8); click(mine, count: 2); usleep(500_000)
    drag(mine, CGPoint(x: a.minX + 60, y: a.maxY - 40)); sleep(1); rec("Sakura Note → TextEdit", "zaz が TextEdit に入り、元の文字は残る", "TextEdit「\(string(area, kAXValueAttribute))」、元「\(text(front()))」", string(area, kAXValueAttribute).contains("zaz") && text(front()).contains("zaz")); shot("TextEditへ")
    if let f = finderWindow() { let g = frame(f); click(mine, count: 2); usleep(400_000); drag(mine, CGPoint(x: g.maxX - 40, y: g.maxY - 40)); sleep(2); let made = ((try? FileManager.default.contentsOfDirectory(atPath: files.path)) ?? []).filter { $0.contains("Clipping") || $0.contains("clipping") || $0.contains("クリッピング") }; rec("Sakura Note → Finder", "文字のクリッピングのファイルができる", "\(made)、Sakura Note は \(answers(bundleID))", nil); shot("Finderへ") }
    running("com.apple.TextEdit")?.forceTerminate()
}
func dockIcon() -> CGPoint? { let e = running("com.apple.dock").map { AXUIElementCreateApplication($0.processIdentifier) }; return e.flatMap { named($0, "Sakura Note") }.map { let f = frame($0); return CGPoint(x: f.midX, y: f.midY) } }
scene("8 Dock のアイコン（動いているとき）") {
    quit(); launch(); resetFinder(); guard let p = icon("d.txt"), let d = dockIcon() else { rec("Dock の Sakura Note", "見つかる", "icon \(String(describing: icon("d.txt")))、dock \(String(describing: dockIcon()))", nil); shot("Dock"); return }
    drag(p, d, hold: 0.1); let ok = wait(6) { titles().contains { $0.hasPrefix("d.txt") } }; rec("Dock に d.txt を落とす", "開く", "\(titles())「\(text(front()))」", ok); shot("Dockへ")
    click(middle(front())); key(kZ); key(kS, .maskCommand); sleep(1); let now = (try? String(contentsOf: files.appendingPathComponent("d.txt"), encoding: .utf8)) ?? ""; rec("Dock から開いて z を打って ⌘S", "ファイルに z が入る", now, now.contains("z"))
}
scene("9 Dock のアイコン（動いていないとき）") {
    quit(); sleep(1); resetFinder(); guard let p = icon("e.txt"), let d = dockIcon() else { rec("Dock の Sakura Note（止まっている）", "見つかる", "dock \(String(describing: dockIcon()))", nil); shot("Dock2"); return }
    drag(p, d, hold: 0.1); let ok = wait(12) { titles().contains { $0.hasPrefix("e.txt") } }; sleep(1); rec("動いていないときに Dock に e.txt を落とす", "App が起動して e.txt だけが開く", "\(titles())「\(text(front()))」", ok && titles().count == 1); shot("Dockから起動")
}
func dockItem() -> AXUIElement? { running("com.apple.dock").map { AXUIElementCreateApplication($0.processIdentifier) }.flatMap { named($0, "Sakura Note") } }
/// Dock のアイコンのメニューを開いて、項目の名前と位置を読む
func dockMenu() -> [(String, AXUIElement)] {
    guard let d = dockItem() else { return [] }
    AXUIElementPerformAction(d, kAXShowMenuAction as CFString); _ = wait(3) { children(d).contains { string($0, kAXRoleAttribute) == kAXMenuRole } }; usleep(400_000)
    guard let m = children(d).first(where: { string($0, kAXRoleAttribute) == kAXMenuRole }) else { return [] }
    return children(m).map { (string($0, kAXTitleAttribute), $0) }
}
scene("10 Dock のアイコンのメニュー") {
    quit(); for n in ["a.txt", "b.txt"] { shell("/usr/bin/open", ["-a", appURL.path, files.appendingPathComponent(n).path]); _ = wait(10) { titles().contains { $0.hasPrefix(n) } } }; sleep(1)
    let before = titles(); var m = dockMenu(); shot("Dockのメニュー"); rec("動いているとき：窓口の一覧", "a.txt と b.txt が出る", "窓口 \(before)、メニュー \(m.map(\.0))", ["a.txt", "b.txt"].allSatisfy { n in m.contains { $0.0.hasPrefix(n) } })
    let back = before.first.map { $0.hasPrefix("a.txt") ? "b.txt" : "a.txt" } ?? "a.txt"
    if let i = m.first(where: { $0.0.hasPrefix(back) }) { AXUIElementPerformAction(i.1, kAXPressAction as CFString); sleep(2); rec("メニューで後ろの窓口を選ぶ", "\(back) が前に出る", "\(titles())、前の App \(NSWorkspace.shared.frontmostApplication?.localizedName ?? "")", titles().first?.hasPrefix(back)) } else { key(kEsc); sleep(1) }
    quit(); sleep(1); m = dockMenu(); shot("Dockのメニュー-止まっている"); rec("動いていないとき：メニュー", "見る（最近使った項目など）", "\(m.map(\.0))", nil)
    if let i = m.first(where: { $0.0.hasPrefix("a.txt") }) { AXUIElementPerformAction(i.1, kAXPressAction as CFString); let ok = wait(12) { titles().contains { $0.hasPrefix("a.txt") } }; sleep(1); rec("最近使った項目の a.txt を選ぶ", "起動して a.txt だけ開く", "\(titles())「\(text(front()).prefix(20))」", ok && titles().count == 1)
        click(middle(front())); key(kZ); key(kS, .maskCommand); sleep(1); let now = (try? String(contentsOf: files.appendingPathComponent("a.txt"), encoding: .utf8)) ?? ""; rec("そこに z を打って ⌘S", "保存できる", now, now.contains("z")); shot("最近使った項目から") } else { key(kEsc); sleep(1) }
}
scene("11 タイトルのファイルのアイコン") {
    quit(); resetFinder(); put("f.txt", "foxtrot\n"); shell("/usr/bin/open", ["-a", appURL.path, files.appendingPathComponent("f.txt").path]); _ = wait(10) { titles().contains { $0.hasPrefix("f.txt") } }; sleep(1)
    guard let w = front() else { rec("f.txt", "開く", "開かない", nil); return }; place(w, right); sleep(1)
    guard let proxy = attr(w, kAXProxyAttribute).map({ $0 as! AXUIElement }) else { rec("タイトルのアイコン", "ある", "ない", nil); shot("アイコンがない"); return }
    let f = frame(proxy), c = CGPoint(x: f.midX, y: f.midY); mouse(.mouseMoved, c); sleep(1); shot("アイコンの上")
    guard let folder = icon("folder") else { return }
    mouse(.mouseMoved, c); usleep(300_000); mouse(.leftMouseDown, c); usleep(150_000);	/* 長く押していると、引く代わりに階段のメニューが出る */ for i in 1...45 { let t = CGFloat(i) / 45; mouse(.leftMouseDragged, CGPoint(x: c.x + (folder.x - c.x) * t, y: c.y + (folder.y - c.y) * t)); usleep(16_000) }; usleep(300_000); shot("アイコンを引いている"); mouse(.leftMouseUp, folder); sleep(2)
    let inside = (try? FileManager.default.contentsOfDirectory(atPath: files.appendingPathComponent("folder").path)) ?? [], stays = FileManager.default.fileExists(atPath: files.appendingPathComponent("f.txt").path)
    rec("アイコンを Finder のフォルダーへ", "f.txt が移るか、写るか、エイリアスができる", "folder の中 \(inside)、元の所にある \(stays)、窓口 \(titles())", inside.contains { $0.hasPrefix("f") })
    running(bundleID)?.activate(); usleep(500_000); click(middle(front())); key(kZ); key(kS, .maskCommand); sleep(1)
    let a = (try? String(contentsOf: files.appendingPathComponent("f.txt"), encoding: .utf8)) ?? "なし", b = (try? String(contentsOf: files.appendingPathComponent("folder/f.txt"), encoding: .utf8)) ?? "なし"; rec("そのあと z を打って ⌘S", "開いているファイル（移ったら移った先）に入る", "元の所「\(a)」、folder「\(b)」、窓口 \(titles())", stays ? a.contains("z") : b.contains("z")); shot("アイコンを引いた後")
    if let t = front(), let p = attr(t, kAXProxyAttribute).map({ $0 as! AXUIElement }) {
        let g = frame(p), q = CGPoint(x: g.maxX + 14, y: g.midY)
        for down in [true, false] { let e = CGEvent(mouseEventSource: source, mouseType: down ? .leftMouseDown : .leftMouseUp, mouseCursorPosition: q, mouseButton: .left)!; e.flags = .maskCommand; e.post(tap: .cghidEventTap); usleep(80_000) }
        sleep(1); shot("タイトルを⌘で押す"); let e = at(CGPoint(x: q.x + 10, y: q.y + 4)); rec("タイトルを ⌘ で押す", "フォルダーの階段のメニューが出る", "その場所 \(e.role)「\(e.title)」", e.role == (kAXMenuItemRole as String)); key(kEsc); usleep(500_000)
    }
}
/// 今いちばん前の App（NSWorkspace の値は run loop を回さないと古いままなので、lsappinfo に聞く）
func frontApp() -> String {
    func ask(_ a: [String]) -> String { let p = Process(), o = Pipe(); p.executableURL = URL(fileURLWithPath: "/usr/bin/lsappinfo"); p.arguments = a; p.standardOutput = o; try? p.run(); p.waitUntilExit(); return String(decoding: o.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self) }
    let id = ask(["info", "-only", "bundleid", ask(["front"]).trimmingCharacters(in: .whitespacesAndNewlines)]); return id.contains("finder") ? "Finder" : id.contains(bundleID) ? "Sakura Note" : id.trimmingCharacters(in: .whitespacesAndNewlines)
}
scene("12 落とした後に手前へ来るか") {
    // Windows 版は、落とされたら先に自分の窓口を手前に出す（CEditWnd::OnDropFiles の ActivateFrameWindow）。Finder を手前にしてから落とす
    for (n, file, pick, opened) in [("無題の窓口にファイル", "a.txt", "ファイルを開く", false), ("開いている窓口にファイル", "b.txt", "ファイルを開く", true), ("フォルダー", "folder", "ファイルを開く", false), ("開いている窓口にフォルダー", "folder", "ファイルを開く", true), ("パス名貼り付け", "d.txt", "パス名貼り付け", false), ("キャンセル", "d.txt", "キャンセル", false)] {
        quit(); if opened { shell("/usr/bin/open", ["-a", appURL.path, files.appendingPathComponent("e.txt").path]); _ = wait(10) { titles().contains { $0.hasPrefix("e.txt") } } }; launch(); resetFinder()
        guard let w = finderWindow(), let p = icon(file) else { rec("Finder の \(file)", "見つかる", "見つからない", nil); continue }
        AXUIElementPerformAction(w, kAXRaiseAction as CFString); running("com.apple.finder")?.activate(); usleep(500_000); click(CGPoint(x: frame(w).midX, y: frame(w).maxY - 12)); usleep(500_000)
        let before = frontApp(), to = middle(front()); drag(p, to); _ = wait(3) { at(CGPoint(x: to.x + 40, y: to.y + 14)).role == (kAXMenuItemRole as String) }; let menu = frontApp(); _ = choose(pick, near: to); var after: [String] = []; for t in [0.3, 0.7, 1.0, 2.0] { usleep(useconds_t(t * 1_000_000)); after.append(frontApp()) }
        shot("手前-\(n)"); rec("Finder が手前のとき \(n) を落とす", pick == "キャンセル" ? "見る" : "Sakura Note が手前に来る（Windows 版と同じ）", "落とす前 \(before)、メニューの間 \(menu)、選んだ後 \(after.joined(separator: "→"))、窓口 \(titles())", pick == "キャンセル" ? nil : after.last == "Sakura Note")
        key(kEsc); sleep(1); if !titles().contains(where: { $0.hasPrefix("(無題)") || $0.contains(".txt") }) { rec("その後の窓口", "残っている", "\(titles())", nil) }
    }
}
scene("13 タイトルのアイコンを引く（テキストエディットと比べる）") {
    // 押してから引くまでの時間で、引けるか・階段のメニューが出るか・窓口が動くかが変わる。macOS の決まりなので、同じ引き方で比べる
    func inside() -> [String] { ((try? FileManager.default.contentsOfDirectory(atPath: files.appendingPathComponent("folder").path)) ?? []).sorted() }
    var got: [String: [String]] = [:]
    for (id, path, name) in [("com.apple.TextEdit", "/System/Applications/TextEdit.app", "テキストエディット"), (bundleID, appURL.path, "Sakura Note")] {
        for (i, hold) in [0.0, 0.05, 0.15, 0.25, 0.4, 0.6, 1.2, 0.4, 1.2].enumerated() {
            let file = "p\(id == bundleID ? "s" : "t")\(i).txt"; quit(); running("com.apple.TextEdit")?.forceTerminate(); sleep(1); put(file, "papa\n"); resetFinder(); guard let folder = icon("folder") else { continue }
            shell("/usr/bin/open", ["-a", path, files.appendingPathComponent(file).path]); _ = wait(10) { windows(id).contains { string($0, kAXTitleAttribute).hasPrefix(file) } }; sleep(1)
            guard let w = windows(id).first(where: { string($0, kAXTitleAttribute).hasPrefix(file) }) else { rec("\(name)：\(file)", "開く", "開かない", nil); continue }; place(w, right); sleep(1); running(id)?.activate(); usleep(500_000)
            guard let proxy = attr(w, kAXProxyAttribute).map({ $0 as! AXUIElement }) else { rec("\(name)：アイコン", "ある", "ない", nil); continue }
            let f = frame(proxy), c = CGPoint(x: f.midX, y: f.midY), was = frame(w), old = inside(); mouse(.mouseMoved, CGPoint(x: c.x + 30, y: c.y)); usleep(300_000); mouse(.mouseMoved, c); sleep(1); mouse(.leftMouseDown, c); if hold > 0 { usleep(useconds_t(hold * 1_000_000)) }
            for i in 1...60 { let t = CGFloat(i) / 60; mouse(.leftMouseDragged, CGPoint(x: c.x + (folder.x - c.x) * t, y: c.y + (folder.y - c.y) * t)); usleep(16_000) }; usleep(500_000); let menu = at(CGPoint(x: c.x + 10, y: c.y + 14)).role == (kAXMenuItemRole as String); if i == 0 || i == 4 { shot("アイコン-\(name)-\(hold)") }; mouse(.leftMouseUp, folder); sleep(2); if menu { key(kEsc) }
            let new = inside().filter { !old.contains($0) }, moved = abs(frame(w).minX - was.minX) > 2 || abs(frame(w).minY - was.minY) > 2, what = !new.isEmpty ? "フォルダーに \(new)（元の所 \(FileManager.default.fileExists(atPath: files.appendingPathComponent(file).path) ? "ある" : "ない")）" : menu ? "階段のメニュー" : moved ? "窓口が動いた" : "何も起きない"
            got[id, default: []].append(!new.isEmpty ? "引けた" : menu ? "メニュー" : moved ? "窓口" : "なし"); rec("\(name)：\(hold) 秒押してから引く", "見る", what, nil)
            guard !new.isEmpty, id == bundleID else { continue }
            // 移した後の ⌘S は、macOS が「書類“…”は移動されました」と確かめてから、新しい場所に保存する（保存 = Return）
            func contents() -> (String, String) { ((try? String(contentsOf: files.appendingPathComponent(file), encoding: .utf8)) ?? "なし", (try? String(contentsOf: files.appendingPathComponent("folder/\(file)"), encoding: .utf8)) ?? "なし") }
            running(id)?.activate(); usleep(500_000); click(middle(front())); key(kZ); key(kS, .maskCommand); sleep(2); shot("移した後の ⌘S-\(hold)")
            let sheet = front().flatMap { find($0) { string($0, kAXRoleAttribute) == (kAXSheetRole as String) } }, asked = sheet.map { texts($0).joined(separator: "｜") } ?? "なし", first = contents(); if sheet != nil { key(36); sleep(2) }; let last = contents()
            rec("そのあと z を打って ⌘S（\(hold) 秒の後）", "移した先のファイルに入る", "確かめ「\(asked)」、元の所「\(first.0)」→「\(last.0)」、folder「\(first.1)」→「\(last.1)」、窓口 \(titles())", last.1.contains("z") && last.0 == "なし")
        }
    }
    running("com.apple.TextEdit")?.forceTerminate(); rec("引き方の結果", "テキストエディットと同じ", "Sakura Note \(got[bundleID] ?? [])、テキストエディット \(got["com.apple.TextEdit"] ?? [])", got[bundleID] == got["com.apple.TextEdit"])
}
/// 画面に出ている窓口を手前から順に（Sakura Note の窓口は題名、ほかは App の名前）
func order() -> [String] {
    let mine = windows(bundleID).map { (frame($0), string($0, kAXTitleAttribute)) }, pid = running(bundleID).map { Int($0.processIdentifier) }
    return ((CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]) ?? []).compactMap { w in
        guard (w[kCGWindowLayer as String] as? Int) == 0, ((w[kCGWindowAlpha as String] as? Double) ?? 1) > 0.05, let d = w[kCGWindowBounds as String] as? NSDictionary, let r = CGRect(dictionaryRepresentation: d), r.width > 200, r.height > 100 else { return nil }
        guard (w[kCGWindowOwnerPID as String] as? Int) == pid else { return (w[kCGWindowOwnerName as String] as? String) ?? "?" }
        return mine.first { abs($0.0.minX - r.minX) < 3 && abs($0.0.minY - r.minY) < 3 && abs($0.0.width - r.width) < 3 }?.1 ?? "名前の分からない窓口 \(Int(r.width))×\(Int(r.height))"
    }
}
scene("14 窓口が 2 つのとき、後ろの窓口に落とす") {
    // 先に使っていた窓口（e.txt、まん中の下）が、落とした窓口（d.txt、右上）や「開く」の上に重ならないか。Finder を手前にしてから落とす
    for (n, file, pick, top) in [("フォルダー", "folder", "ファイルを開く", "開く"), ("ファイル", "b.txt", "ファイルを開く", "b.txt"), ("パス名貼り付け", "a.txt", "パス名貼り付け", "d.txt")] {
        quit(); put("d.txt", "delta\n"); put("e.txt", "echo\n"); shell("/usr/bin/open", ["-a", appURL.path, files.appendingPathComponent("d.txt").path, files.appendingPathComponent("e.txt").path])
        func named(_ t: String) -> AXUIElement? { windows(bundleID).first { string($0, kAXTitleAttribute).hasPrefix(t) } }
        _ = wait(10) { named("d.txt") != nil && named("e.txt") != nil }; sleep(1); resetFinder()
        guard let target = named("d.txt"), let other = named("e.txt"), let w = finderWindow() else { rec("用意（\(n)）", "窓口が 2 つ", "\(titles())", nil); continue }
        place(target, right); place(other, CGRect(x: 420, y: 440, width: 900, height: 480)); running(bundleID)?.activate(); usleep(600_000); click(CGPoint(x: 870, y: 800)); usleep(600_000)
        AXUIElementPerformAction(w, kAXRaiseAction as CFString); running("com.apple.finder")?.activate(); usleep(500_000); click(CGPoint(x: frame(w).midX, y: frame(w).maxY - 12)); usleep(500_000)
        guard let p = icon(file) else { rec("Finder の \(file)", "見つかる", "見つからない", nil); continue }
        let before = order(), to = middle(target); drag(p, to); _ = wait(3) { at(CGPoint(x: to.x + 40, y: to.y + 14)).role == (kAXMenuItemRole as String) }; _ = choose(pick, near: to); sleep(4)
        let after = order(); shot("2 つの窓口-\(n)"); rec("後ろの窓口に \(n) を落とす：重なり順", "「\(top)」がいちばん手前", "\(before) → \(after)、手前の App \(frontApp())", after.first?.hasPrefix(top) == true)
        if pick == "パス名貼り付け" { key(kZ); usleep(600_000); rec("そのまま打つ", "落とした窓口に入る", "落とした窓口「\(text(named("d.txt")))」、もう一つ「\(text(named("e.txt")))」", text(named("d.txt")).contains("z") || text(named("d.txt")).hasPrefix("z")) }
        key(kEsc); sleep(1)
    }
}
quit(); print("だめ \(bad)"); exit(bad == 0 ? 0 : 3)
