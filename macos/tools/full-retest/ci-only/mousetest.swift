// 本物のマウスの中ボタン・サイドボタン・ボタンを押したままのホイール（XCTest では送れない）：
//   run.sh mousetest <App のパス> <結果のフォルダー> [場面の名前の一部]
// UI テストの「中ボタン」は編集画面へ直接送っているので、間に別の部品（オートスクロールの印など）があるときのことは分からない → ここで確かめる
// 使い捨ての Mac（GitHub）だけで動かす（common.swift が確かめる）

func openFiles(_ names: [String]) { shell("/usr/bin/open", ["-a", appURL.path] + names.map { files.appendingPathComponent($0).path }); _ = wait(15) { titles().contains { $0.hasPrefix(names.last ?? "") } }; usleep(800_000) }
func activate() { running(bundleID)?.activate(); usleep(300_000) }
let iniFile = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Containers/\(bundleID)/Data/Library/Application Support/sakura/sakura.ini")
/// sakura.ini の [Common]（section で選ぶ）の値を書き換える（App を終了してから）
func ini(_ values: [String: String], section: String = "Common") {
    quit(); var lines = ((try? String(contentsOf: iniFile, encoding: .utf8)) ?? "\u{FEFF}[Common]\r\n").components(separatedBy: "\r\n")
    guard let at = lines.firstIndex(where: { $0.hasSuffix("[\(section)]") }) else { rec("sakura.ini", "[\(section)] がある", "ない", nil); return }
    for (k, v) in values { let end = lines[(at + 1)...].firstIndex { $0.hasPrefix("[") } ?? lines.count; if let i = lines[at..<end].firstIndex(where: { $0.hasPrefix(k + "=") }) { lines[i] = "\(k)=\(v)" } else { lines.insert("\(k)=\(v)", at: at + 1) } }
    try? lines.joined(separator: "\r\n").write(to: iniFile, atomically: true, encoding: .utf8)
}
/// 左（0）・右（1）・中（2）・サイド（3、4）のボタン
func button(_ n: UInt32, _ p: CGPoint, down: Bool) {
    let t: CGEventType = n == 0 ? (down ? .leftMouseDown : .leftMouseUp) : n == 1 ? (down ? .rightMouseDown : .rightMouseUp) : (down ? .otherMouseDown : .otherMouseUp)
    let e = CGEvent(mouseEventSource: source, mouseType: t, mouseCursorPosition: p, mouseButton: CGMouseButton(rawValue: n)!)!; e.flags = []; e.setIntegerValueField(.mouseEventClickState, value: 1); e.setIntegerValueField(.mouseEventButtonNumber, value: Int64(n)); e.post(tap: .cghidEventTap)
}
func press(_ n: UInt32, _ p: CGPoint) { mouse(.mouseMoved, p); usleep(120_000); button(n, p, down: true); usleep(60_000); button(n, p, down: false); usleep(350_000) }
func wheel(_ lines: Int32, _ p: CGPoint, _ flags: CGEventFlags = []) { let e = CGEvent(scrollWheelEvent2Source: source, units: .line, wheelCount: 1, wheel1: lines, wheel2: 0, wheel3: 0)!; e.location = p; e.flags = flags; e.post(tap: .cghidEventTap); usleep(150_000) }
func marker() -> Bool { front().flatMap { find($0) { string($0, "AXIdentifier") == "autoScrollMarker" } } != nil }
/// 縦のスクロールバーの位置（0〜1）
func scrolled() -> Double { front().flatMap { find($0) { string($0, kAXRoleAttribute) == kAXScrollBarRole && frame($0).height > frame($0).width } }.flatMap { (attr($0, kAXValueAttribute) as? NSNumber)?.doubleValue } ?? -1 }
/// キャレットの行・桁（編集画面は選択の位置を外に出していないので、ステータスバーの「7 行 27 桁」を読む）
func rowCol() -> (Int, Int) {
    guard let v = front().flatMap({ find($0) { string($0, "AXIdentifier") == "statusBar.rowCol" } }).map({ string($0, kAXValueAttribute) }) else { return (-1, -1) }
    let n = v.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }; return n.count >= 2 ? (n[0], n[1]) : (-1, -1)
}
func caretAt() -> Int { let (r, c) = rowCol(); return r < 0 ? -1 : r * 1000 + c }
/// その行・桁の字の左端（編集画面は字の位置を外に出していないので、押してステータスバーを読んで探す）
func spot(_ row: Int, _ col: Int) -> CGPoint? {
    if col == 1 { return spot(row, 2).map { CGPoint(x: $0.x - 4, y: $0.y) } }	// 1 桁目のすぐ左は行番号（押すと行の選択）なので、2 桁目から戻る
    let r = visible(front()); var y: CGFloat?
    for dy in stride(from: CGFloat(4), to: min(r.height, 260), by: 4) { click(CGPoint(x: r.minX + 120, y: r.minY + dy)); if rowCol().0 == row { y = r.minY + dy + 4; break } }
    guard let y else { return nil }
    for dx in stride(from: CGFloat(34), to: min(r.width, 420), by: 3) { click(CGPoint(x: r.minX + dx, y: y)); let c = rowCol().1; if c == col { return CGPoint(x: r.minX + dx + 1, y: y) }; if c > col { return nil } }
    return nil
}
put("long.txt", (1...600).map { "line \($0) alpha bravo charlie" }.joined(separator: "\n") + "\n")

scene("中ボタンのオートスクロール") {
    quit(); openFiles(["long.txt"]); launch(); activate(); let p = middle(front()); let names: [UInt32: String] = [0: "左", 1: "右", 2: "中"]
    for (off, note) in [(CGFloat(0), "動かさない"), (10, "10 点ずれる"), (40, "40 点ずれる（印の外）")] {
        for n: UInt32 in [2, 0, 1] {
            if marker() { key(kEsc); usleep(300_000) }
            press(2, p); let started = marker(), q = CGPoint(x: p.x + off, y: p.y), before = caretAt(); if n == 2, off == 0 { shot("印が出た") }
            press(n, q); let left = marker(); if n == 2 { shot("\(note)で\(names[n]!)ボタン") }; let after = caretAt(); if n == 1 { key(kEsc) }
            rec("印を出して、\(note)で\(names[n]!)ボタン", "終わる（印が消える）", "出た \(started) → \(left ? "まだ出ている" : "消えた")、キャレット \(before) → \(after)", started && !left)
        }
    }
    // 終わったつもりでマウスを動かすと、流れるか
    if marker() { key(kEsc) }; press(2, p); press(2, p); let a = scrolled(); mouse(.mouseMoved, CGPoint(x: p.x, y: p.y + 60)); sleep(2); let b = scrolled(); shot("2 回押してから下へ動かす")
    rec("中ボタンを同じ所で 2 回押して、下へ 60 点動かす", "動かない", String(format: "スクロール %.4f → %.4f、印 %@", a, b, marker() ? "出ている" : "なし"), a == b); key(kEsc)
    // 押したまま動かして放す
    button(2, p, down: true); for i in 1...20 { let e = CGEvent(mouseEventSource: source, mouseType: .otherMouseDragged, mouseCursorPosition: CGPoint(x: p.x, y: p.y + CGFloat(i * 3)), mouseButton: .center)!; e.flags = []; e.post(tap: .cghidEventTap); usleep(16_000) }
    sleep(1); let c = scrolled(), on = marker(); button(2, CGPoint(x: p.x, y: p.y + 60), down: false); usleep(400_000); let d = scrolled(); sleep(1)
    rec("中ボタンを押したまま下へ、放す", "押している間だけ動く", String(format: "%.4f → %.4f → 放して 1 秒 %.4f、印 %@ → %@", b, c, scrolled(), on ? "あり" : "なし", marker() ? "あり" : "なし"), on && c > b && !marker() && scrolled() == d)
}
// 既定では何も割り当てていない（原版 KeyDataInit の VKEX_LSD_CLICK・VKEX_RSD_CLICK）ので、移動履歴の前へ・次へを割り当ててから
scene("サイドボタン") {
    quit(); openFiles(["long.txt"]); launch(); ini(["KeyBind[003]": "0103,30370,0,0,0,0,0,0,0,左サイドクリック", "KeyBind[004]": "0104,30371,0,0,0,0,0,0,0,右サイドクリック"], section: "KeyBind")
    openFiles(["long.txt"]); launch(); activate(); let p = middle(front()); key(126, .maskCommand); usleep(300_000)
    key(125, .maskCommand); usleep(400_000); let end = caretAt(); press(3, p); let back = caretAt(); press(4, p); let again = caretAt()
    rec("ファイルの最後へ → サイドボタン 1（移動履歴：前へ）→ 2（次へ）", "先頭へ戻り、また最後へ", "\(end) → \(back) → \(again)", back < end && again == end); shot("サイドボタン")
}
scene("ボタン＋ホイール") {
    for (k, name) in [("nPageScrollByWheel", "ページ"), ("nHorizontalScrollByWheel", "横")] {
        openFiles(["long.txt"]); ini(["nPageScrollByWheel": "0", "nHorizontalScrollByWheel": "0"]); ini([k: "2"]); openFiles(["long.txt"]); launch(); activate(); key(126, .maskCommand); usleep(400_000); let p = middle(front()); mouse(.mouseMoved, p); usleep(200_000)	// 先頭へ（前に閉じた所から開く）
        let a = scrolled(); wheel(-1, p); usleep(400_000); let b = scrolled(); button(2, p, down: true); usleep(80_000); wheel(-1, p); usleep(400_000); let c = scrolled(); button(2, p, down: false); usleep(400_000); let on = marker(); shot("中ボタン＋ホイール（\(name)）")
        press(2, p); let next = marker(); key(kEsc)
        rec("中ボタン＋ホイール（\(name)）", name == "ページ" ? "普通のホイールより大きく動く。放してもオートスクロールは始まらず、次の中クリックは始まる" : "縦には動かない。放してもオートスクロールは始まらず、次の中クリックは始まる", String(format: "%.4f → ホイール %.4f → 中＋ホイール %.4f、放した後の印 %@、次の中クリック %@", a, b, c, on ? "あり" : "なし", next ? "始まる" : "始まらない"), !on && next && (name == "ページ" ? c - b > (b - a) * 2 : abs(c - b) < 0.0001))
    }
    ini(["nPageScrollByWheel": "0", "nHorizontalScrollByWheel": "0"])
}
scene("タブの上の中ボタン") {
    openFiles(["long.txt"]); ini(["bDispTabWnd": "1", "bDispTabWndMultiWin": "0"]); openFiles(["a.txt"]); openFiles(["b.txt"]); openFiles(["d.txt"]); launch(); activate(); usleep(500_000); shot("タブ 3 つ")
    func tab(_ n: String) -> CGPoint? { front().flatMap { named($0, n) }.map { CGPoint(x: frame($0).midX, y: frame($0).midY) } }
    let all = front().map(texts) ?? []; rec("タブ", "3 つ", "\(all.filter { $0.hasSuffix(".txt") }.prefix(6))", nil)
    if let p = tab("a.txt") { press(2, p); usleep(500_000); shot("a.txt のタブを中ボタン"); rec("別のタブを中ボタンで押す", "そのタブが閉じて、手前は変わらない", "a.txt のタブ \(tab("a.txt") == nil ? "ない" : "ある")、窓口 \(titles())", tab("a.txt") == nil && titles().contains { $0.hasPrefix("d.txt") }) }
    ini(["bDispTabWnd": "0"])
}
/// 別のタブを押すとき、手が少しすべっても、そのタブに変わる
scene("タブを押して少しすべらせる") {
    ini(["bDispTabWnd": "1", "bDispTabWndMultiWin": "0"]); openFiles(["a.txt"]); openFiles(["b.txt"]); openFiles(["d.txt"]); launch(); activate(); usleep(500_000)
    func tab(_ n: String) -> CGPoint? { front().flatMap { named($0, n) }.map { CGPoint(x: frame($0).midX, y: frame($0).midY) } }
    for slip in [CGFloat(0), 3, 6, 12] {
        if let d = tab("d.txt") { click(d); usleep(500_000) }; guard let p = tab("a.txt") else { rec("a.txt のタブ", "ある", "ない", false); break }
        let was = front().map { string($0, kAXTitleAttribute) } ?? "?"; mouse(.mouseMoved, p); usleep(120_000); mouse(.leftMouseDown, p); usleep(60_000)
        if slip > 0 { for i in 1...3 { mouse(.leftMouseDragged, CGPoint(x: p.x + slip * CGFloat(i) / 3, y: p.y)); usleep(20_000) } }; mouse(.leftMouseUp, CGPoint(x: p.x + slip, y: p.y)); usleep(600_000)
        let now = front().map { string($0, kAXTitleAttribute) } ?? "?"; rec("別のタブを、\(Int(slip)) 点すべらせて押す", "a.txt に変わる", "\(was) → \(now)", now.hasPrefix("a.txt"))
    }
    shot("タブを少しすべらせて押した後"); ini(["bDispTabWnd": "0"])
}
/// 本文のまわり（行番号・ルーラー・スクロールバー・ミニマップ）の上で、中ボタン・ホイール・⌃＋ホイール
scene("本文のまわりの部品の上") {
    openFiles(["long.txt"]); ini(["bDispMiniMap": "1", "bScrollBarHorz": "1"]); openFiles(["long.txt"]); launch(); activate(); key(126, .maskCommand); usleep(400_000)
    guard let w = front() else { return }; let r = visible(w); func mid(_ e: AXUIElement?, _ x: CGFloat = 0.5, _ y: CGFloat = 0.5) -> CGPoint? { e.map { let f = frame($0).intersection(frame(w)); return CGPoint(x: f.minX + f.width * x, y: f.minY + f.height * y) } }
    func id(_ n: String) -> AXUIElement? { find(w) { string($0, "AXIdentifier") == n } }
    func bar(_ vertical: Bool) -> AXUIElement? { find(w) { string($0, kAXRoleAttribute) == kAXScrollBarRole && (frame($0).height > frame($0).width) == vertical } }
    func zoom() -> String { texts(w).last { $0.hasSuffix("%") } ?? "?" }; shot("ミニマップとスクロールバー")
    let spots: [(String, CGPoint?)] = [("本文", CGPoint(x: r.minX + 200, y: r.minY + 80)), ("行番号", CGPoint(x: r.minX + 8, y: r.minY + 80)), ("ルーラー", mid(id("ruler"))), ("縦のスクロールバー", mid(bar(true), 0.5, 0.8)), ("横のスクロールバー", mid(bar(false), 0.8)), ("ミニマップ", mid(id("miniMap"), 0.4, 0.3))]
    for (name, p) in spots {
        guard let p else { rec("\(name)の上", "ある", "見つからない", nil); continue }
        key(126, .maskCommand); usleep(300_000); press(2, p); let on = marker(); key(kEsc); usleep(200_000)
        let a = scrolled(); wheel(-2, p); wheel(-2, p); usleep(500_000); let b = scrolled(); key(126, .maskCommand); usleep(300_000)
        let z = zoom(); wheel(2, p, .maskControl); usleep(500_000); let z2 = zoom(); wheel(-2, p, .maskControl); usleep(500_000)
        rec("\(name)の上", "中ボタンでオートスクロール、ホイールで流れる、⌃＋ホイールで大きさが変わる（原版は本文の外でも同じ窓口に届く）", "中ボタン \(on ? "印が出る" : "何も起きない")、ホイール \(b > a ? "流れる" : "流れない")（\(String(format: "%.4f → %.4f", a, b))）、⌃＋ホイール \(z) → \(z2)", nil)
    }
    ini(["bDispMiniMap": "0"])
}
/// 選んだ字（2 行目の alpha）を ⌥ でドラッグして 5 行目の頭へ。macOS の「テキストエディット」でも同じことをして比べる
scene("選んだ字を ⌥ でドラッグ") {
    func box(_ e: AXUIElement, _ at: Int, _ n: Int) -> CGRect { var r = CFRange(location: at, length: n), v: CFTypeRef?, b = CGRect.zero; if let a = AXValueCreate(.cfRange, &r), AXUIElementCopyParameterizedAttributeValue(e, kAXBoundsForRangeParameterizedAttribute as CFString, a, &v) == .success, let v { AXValueGetValue(v as! AXValue, .cgRect, &b) }; return b }
    func option(_ down: Bool) { let e = CGEvent(keyboardEventSource: source, virtualKey: 58, keyDown: down)!; e.type = .flagsChanged; e.flags = down ? .maskAlternate : []; e.post(tap: .cghidEventTap); usleep(200_000) }
    func move(_ t: CGEventType, _ p: CGPoint, _ on: Bool) { let e = CGEvent(mouseEventSource: source, mouseType: t, mouseCursorPosition: p, mouseButton: .left)!; e.flags = on ? .maskAlternate : []; e.setIntegerValueField(.mouseEventClickState, value: 1); e.post(tap: .cghidEventTap) }
    let body = (1...8).map { "line \($0) alpha bravo charlie" }.joined(separator: "\n") + "\n", ns = body as NSString, word = ns.range(of: "alpha", options: [], range: NSRange(location: 27, length: 40)), drop = ns.range(of: "line 5").location
    func count(_ t: String) -> Int { t.components(separatedBy: "alpha").count - 1 }
    for (name, id) in [("Sakura Note", bundleID), ("テキストエディット", "com.apple.TextEdit")] {
        for (how, first, during) in [("⌥ を押さない", false, false), ("先に ⌥ を押してから", true, true), ("動かし始めてから ⌥", false, true)] {
            put("opt.txt", body); if id == bundleID { quit(); openFiles(["opt.txt"]); launch(); activate() } else { shell("/usr/bin/open", ["-a", "TextEdit", files.appendingPathComponent("opt.txt").path]); _ = wait(15) { !windows(id).isEmpty }; sleep(1); if let w = windows(id).first { place(w, right) }; running(id)?.activate(); usleep(500_000) }
            guard let e = (id == bundleID ? front() : windows(id).first).flatMap(editor) else { rec("\(name)：\(how)", "編集画面がある", "ない", nil); shot("\(name)-ない"); continue }
            func now() -> String { string(e, kAXValueAttribute) }
            let a = box(e, word.location, word.length), b = box(e, drop, 1), was = now(), mine = id == bundleID
            guard let from = mine ? spot(2, 10) : a.width > 0 ? CGPoint(x: a.midX, y: a.midY) : nil, let to = mine ? spot(5, 1) : b.width > 0 ? CGPoint(x: b.minX + 1, y: b.midY) : nil else { rec("\(name)：\(how)", "字の位置がわかる", "わからない \(a) \(b)", nil); shot("\(name)-位置がわからない"); continue }
            click(from, count: 2); usleep(700_000); let chosen = string(e, kAXSelectedTextAttribute)
            if first { option(true) }; move(.mouseMoved, from, first); usleep(200_000); move(.leftMouseDown, from, first); usleep(500_000)
            for i in 1...40 { if during, !first, i == 20 { option(true) }; let t = CGFloat(i) / 40, on = first || (during && i >= 20); move(.leftMouseDragged, CGPoint(x: from.x + (to.x - from.x) * t, y: from.y + (to.y - from.y) * t), on); usleep(18_000) }
            for i in 0..<12 { move(.leftMouseDragged, CGPoint(x: to.x + CGFloat(i % 2), y: to.y), during); usleep(50_000) }; shot("\(name)-\(how)-放す前"); move(.leftMouseUp, to, during); usleep(500_000); if during { option(false) }; sleep(1)
            let after = now(), got = after == was ? "変わらない" : count(after) > count(was) ? "コピーした" : "移動した"; shot("\(name)-\(how)-放した後")
            rec("\(name)：選んだ字を\(how)ドラッグ", during ? "コピーした" : "移動した", "\(got)、選んでいたのは「\(chosen)」→「\(string(e, kAXSelectedTextAttribute).prefix(30))」、2 行目「\(after.components(separatedBy: "\n").dropFirst().first ?? "")」、5 行目「\(after.components(separatedBy: "\n").dropFirst(4).first ?? "")」", id == bundleID ? got == (during ? "コピーした" : "移動した") : nil)
            for _ in 0..<3 where now() != was { key(kZ, .maskCommand); usleep(400_000) }
            if id != bundleID, let r = running(id) { r.forceTerminate(); _ = wait(4) { running(id) == nil } }
        }
    }
}
quit(); print("だめ \(bad)")
exit(0)
