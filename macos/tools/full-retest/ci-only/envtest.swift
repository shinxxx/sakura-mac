// 画面が 2 つ・ステージマネージャ・コントラストを上げる・ネットワークのフォルダー・本当の印刷・表情を選ぶ：
//   run.sh envtest <App のパス> <結果のフォルダー> [場面の名前の一部]
// システムの設定を変えるので、使い捨ての Mac（GitHub）だけで動かす（common.swift が確かめる）。
// 用意（プリンター・NFS）は呼ぶ側（ワークフロー）がする：NFS は ~/nfs（サーバー側は ~/share）、プリンターの受け取り先は ~/spool
import PDFKit

// MARK: - 窓口の一覧（許可のいらない情報だけ）

struct Shown { let id: CGWindowID, name: String, layer: Int, rect: CGRect }
func shown() -> [Shown] {
    guard let pid = running(bundleID)?.processIdentifier, let all = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return [] }
    return all.compactMap { w in
        guard w[kCGWindowOwnerPID as String] as? pid_t == pid, let b = w[kCGWindowBounds as String] as? NSDictionary, let r = CGRect(dictionaryRepresentation: b), r.width > 40, r.height > 18, (w[kCGWindowAlpha as String] as? Double ?? 1) > 0.05 else { return nil }
        return Shown(id: w[kCGWindowNumber as String] as? CGWindowID ?? 0, name: w[kCGWindowName as String] as? String ?? "", layer: w[kCGWindowLayer as String] as? Int ?? 0, rect: r)
    }
}
CGDisplayRegisterReconfigurationCallback({ _, _, _ in }, nil)	// 画面が増えた・減ったことを、このプロセスにも知らせてもらう（RunLoop が動いたときに届く）
func displays() -> [CGDirectDisplayID] { RunLoop.main.run(mode: .default, before: Date()); var ids = [CGDirectDisplayID](repeating: 0, count: 8), n: UInt32 = 0; CGGetActiveDisplayList(8, &ids, &n); return Array(ids.prefix(Int(n))) }
/// どの画面にあるか（重なりがいちばん大きいもの）と、その画面からはみ出した長さ
func place(of r: CGRect) -> (display: Int, outside: CGFloat) {
    let all = displays().map(CGDisplayBounds), areas = all.map { let i = $0.intersection(r); return i.isNull ? 0 : i.width * i.height }
    guard let best = areas.indices.max(by: { areas[$0] < areas[$1] }), areas[best] > 0 else { return (-1, 9999) }
    let b = all[best]; return (best, max(0, b.minX - r.minX, r.maxX - b.maxX, b.minY - r.minY, r.maxY - b.maxY))
}
func text(_ r: CGRect) -> String { "\(Int(r.minX)),\(Int(r.minY)) \(Int(r.width))×\(Int(r.height))" }
/// 1 枚の窓口の絵
func picture(_ id: CGWindowID, _ name: String) -> CGImage? {
    shotNumber += 1; let f = out.appendingPathComponent(String(format: "%02d-%@.png", shotNumber, name.replacingOccurrences(of: "/", with: "_")))
    shell("/usr/sbin/screencapture", ["-x", "-o", "-l\(id)", f.path]); return NSImage(contentsOf: f)?.cgImage(forProposedRect: nil, context: nil, hints: nil)
}
/// 全部の画面（1 枚ずつ）
func screens(_ name: String) { shotNumber += 1; let n = shotNumber; shell("/usr/sbin/screencapture", ["-x"] + displays().indices.map { out.appendingPathComponent(String(format: "%02d-%@-画面%d.png", n, name.replacingOccurrences(of: "/", with: "_"), $0 + 1)).path }) }
/// 違う点の数と、その範囲（上の 1 行＝窓口の枠の光り方は見ない）
func unlike(_ a: CGImage, _ b: CGImage) -> (count: Int, box: CGRect) {
    guard a.width == b.width, a.height == b.height else { return (-1, .zero) }
    func bytes(_ i: CGImage) -> [UInt8] { var d = [UInt8](repeating: 0, count: i.width * i.height * 4); d.withUnsafeMutableBytes { p in let c = CGContext(data: p.baseAddress, width: i.width, height: i.height, bitsPerComponent: 8, bytesPerRow: i.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!; c.draw(i, in: CGRect(x: 0, y: 0, width: i.width, height: i.height)) }; return d }
    let x = bytes(a), y = bytes(b); var n = 0, l = Int.max, t = Int.max, r = 0, u = 0
    for i in 0..<(a.width * a.height) where abs(Int(x[i * 4]) - Int(y[i * 4])) > 24 || abs(Int(x[i * 4 + 1]) - Int(y[i * 4 + 1])) > 24 || abs(Int(x[i * 4 + 2]) - Int(y[i * 4 + 2])) > 24 { n += 1; let px = i % a.width, py = i / a.width; l = min(l, px); r = max(r, px); t = min(t, py); u = max(u, py) }
    return (n, n == 0 ? .zero : CGRect(x: l, y: t, width: r - l + 1, height: u - t + 1))
}

// MARK: - メニュー・設定

func menuItem(_ path: [String]) -> AXUIElement? {
    guard let a = ax(bundleID), let bar = attr(a, kAXMenuBarAttribute) else { return nil }
    var e = bar as! AXUIElement
    for (i, name) in path.enumerated() {
        let items = i == 0 ? children(e) : children(e).flatMap(children)
        guard let next = items.first(where: { string($0, kAXTitleAttribute) == name }) ?? items.first(where: { string($0, kAXTitleAttribute).hasPrefix(name) }) else { return nil }; e = next
    }
    return e
}
@discardableResult func menu(_ path: String...) -> Bool { menu(path) }
@discardableResult func menu(_ path: [String]) -> Bool { guard let e = menuItem(path) else { return false }; let r = AXUIElementPerformAction(e, kAXPressAction as CFString); usleep(700_000); return r == .success || r == .cannotComplete }
func checked(_ path: String...) -> Bool { menuItem(path).map { !string($0, kAXMenuItemMarkCharAttribute).isEmpty } ?? false }
let iniFile = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Containers/\(bundleID)/Data/Library/Application Support/sakura/sakura.ini")
/// sakura.ini の [Common] の値を書き換える（App を終了してから）
func ini(_ values: [String: String]) {
    quit(); var lines = ((try? String(contentsOf: iniFile, encoding: .utf8)) ?? "\u{FEFF}[Common]\r\n").components(separatedBy: "\r\n")
    guard let at = lines.firstIndex(where: { $0.hasSuffix("[Common]") }) else { return }
    for (k, v) in values { let end = lines[(at + 1)...].firstIndex { $0.hasPrefix("[") } ?? lines.count; if let i = lines[at..<end].firstIndex(where: { $0.hasPrefix(k + "=") }) { lines[i] = "\(k)=\(v)" } else { lines.insert("\(k)=\(v)", at: at + 1) } }
    try? FileManager.default.createDirectory(at: iniFile.deletingLastPathComponent(), withIntermediateDirectories: true); try? lines.joined(separator: "\r\n").data(using: .utf8)!.write(to: iniFile)
}
func openFiles(_ names: String...) { for n in names { shell("/usr/bin/open", ["-a", appURL.path, n.hasPrefix("/") ? n : files.appendingPathComponent(n).path]); _ = wait(15) { titles().contains { $0.hasPrefix((n as NSString).lastPathComponent) } }; usleep(600_000) } }
func activate() { running(bundleID)?.activate(options: [.activateAllWindows]); usleep(500_000) }
func editorRect() -> CGRect { front().map(frame) ?? .zero }
/// 前から残っている窓口のほかに開いているものを閉じる（Esc、だめなら赤いボタン）
func closeExtra(_ before: Set<CGWindowID>) {
    for i in 0..<4 where !shown().filter({ !before.contains($0.id) && $0.rect.width > 60 }).isEmpty {
        if i < 2 { key(kEsc); usleep(400_000); continue }
        for w in windows(bundleID) { let r = frame(w); if shown().contains(where: { !before.contains($0.id) && abs($0.rect.minX - r.minX) < 2 && abs($0.rect.minY - r.minY) < 2 }), let b = attr(w, kAXCloseButtonAttribute) { AXUIElementPerformAction(b as! AXUIElement, kAXPressAction as CFString) } }; usleep(500_000)
    }
}

/// 名前がこれで始まるボタンを押す。panel＝窓口に付いたパネル（シート）の中だけを探す
func press(_ names: [String], panel: Bool = false) -> Bool {
    for w in windows(bundleID) { for s in (panel ? [] : [w]) + ((attr(w, "AXSheets") as? [AXUIElement]) ?? []) { if let b = find(s, { e in string(e, kAXRoleAttribute) == kAXButtonRole && names.contains { string(e, kAXTitleAttribute).hasPrefix($0) } }) { AXUIElementPerformAction(b, kAXPressAction as CFString); return true } } }; return false
}

// MARK: - 画面を足す・外す

var virtual: Process?
func plug(_ w: Int, _ h: Int, _ scale: Int) -> CGRect? {
    for time in 1...3 {
        let n = displays().count, p = Process(); p.executableURL = URL(fileURLWithPath: ProcessInfo.processInfo.environment["CI_TOOLS"] ?? "/tmp").appendingPathComponent("vdisplay"); p.arguments = ["\(w)", "\(h)", "\(scale)", "1500"]
        try? p.run(); virtual = p
        if wait(12, { displays().count > n }) { sleep(3); let main = CGMainDisplayID(); return displays().first { $0 != main }.map(CGDisplayBounds) }
        var ids = [CGDirectDisplayID](repeating: 0, count: 8), m: UInt32 = 0; CGGetOnlineDisplayList(8, &ids, &m)
        print("画面を足せない \(time) 回目：" + ids.prefix(Int(m)).map { "[\($0)] \(text(CGDisplayBounds($0))) 使える \(CGDisplayIsActive($0)) 眠っている \(CGDisplayIsAsleep($0)) 写し \(CGDisplayIsInMirrorSet($0))" }.joined(separator: "、")); unplug()
    }
    return nil
}
func unplug() { virtual?.terminate(); virtual?.waitUntilExit(); virtual = nil; _ = wait(10) { displays().count == 1 }; sleep(3) }

let dialogs: [[String]] = [["検索", "検索..."], ["検索", "置換..."], ["検索", "Grep..."], ["検索", "Grep置換..."], ["検索", "指定行へジャンプ..."], ["検索", "アウトライン解析..."], ["検索", "DIFF差分表示..."], ["検索", "キーワードを指定してタグジャンプ..."],
    ["検索", "ブックマーク", "ブックマークの一覧..."], ["編集", "挿入", "コントロールコード入力..."], ["設定", "タイプ別設定一覧..."], ["設定", "タイプ別設定..."], ["設定", "共通設定..."], ["設定", "フォント設定..."], ["設定", "履歴の管理..."],
    ["設定", "文字コードセット指定..."], ["ウィンドウ", "ウィンドウ一覧表示..."], ["ツール", "名前を指定してマクロ実行..."], ["ファイル", "開く..."], ["ファイル", "名前を付けて保存..."], ["ファイル", "印刷ページ設定..."], ["ファイル", "ファイルのプロパティ"],	/* 印刷のパネルは最後の場面（パネルを出すと macOS が許可を聞く窓口を出して、消えない） */
    ["ヘルプ", "ヘルプ目次"], ["ヘルプ", "バージョン情報"], ["ヘルプ", "コマンド一覧"], ["Sakura Note", "ライセンス情報…"], ["ツール", "入力補完"]]

// MARK: - 場面

scene("フォント設定の出る所") {
    // まだ 1 度も出していないときの位置（出したことがあれば、macOS が覚えている位置に出る）
    quit(); openFiles("a.txt"); let e = editorRect()
    for i in 1...2 { activate(); let before = Set(shown().map(\.id)); menu("設定", "フォント設定..."); sleep(2); let new = shown().filter { !before.contains($0.id) && $0.rect.width > 200 }; screens("フォント設定-\(i)"); if let f = new.first { let at = place(of: f.rect); rec("フォント設定（画面 1 つ、\(i) 回目）", "画面の中", "\(text(f.rect))、はみ出し \(Int(at.outside))、編集 \(text(e))", at.outside < 1) } else { rec("フォント設定", "出る", "出ない", nil) }; closeExtra(before) }
    quit()
}
scene("画面 2 つ：ダイアログの出る画面") {
    quit(); guard let two = plug(1600, 900, 1) else { rec("2 つ目の画面", "足せる", "\(displays().count) 個", nil); unplug(); return }
    openFiles("a.txt"); guard let w = front() else { rec("窓口", "ある", "ない", nil); unplug(); return }
    let want = CGRect(x: two.minX + 300, y: two.minY + 160, width: 900, height: 560); place(w, want); sleep(1); activate(); screens("はじめ")
    let home = place(of: editorRect()).display; rec("編集の窓口を 2 つ目の画面へ", text(want), text(editorRect()), abs(editorRect().minX - want.minX) < 3 && home == 1)
    click(CGPoint(x: middle(front()).x, y: middle(front()).y)); let before = Set(shown().map(\.id))
    for d in dialogs {
        activate(); let name = d.last!; guard menu(d) else { rec("\(name)", "メニューにある", "ない", nil); continue }
        usleep(900_000); let new = shown().filter { !before.contains($0.id) && $0.rect.width > 60 }.sorted { $0.rect.width * $0.rect.height > $1.rect.width * $1.rect.height }
        guard let big = new.first else { rec("\(name)：出る画面", "編集の窓口と同じ画面（2）", "新しい窓口は出ない", nil); closeExtra(before); continue }
        let at = place(of: big.rect); rec("\(name)：出る画面", "編集の窓口と同じ画面（2）、はみ出さない", "画面 \(at.display + 1)、\(text(big.rect))、はみ出し \(Int(at.outside))、窓口 \(new.count) 個", at.display == home && at.outside < 1)
        if at.display != home || at.outside >= 1 { screens(name) } else { _ = picture(big.id, name) }
        closeExtra(before)
    }
    // 右クリックのメニュー
    activate(); let p = middle(front()); for t in [CGEventType.rightMouseDown, .rightMouseUp] { CGEvent(mouseEventSource: source, mouseType: t, mouseCursorPosition: p, mouseButton: .right)!.post(tap: .cghidEventTap); usleep(60_000) }; usleep(900_000)
    let popup = shown().filter { !before.contains($0.id) }; rec("右クリックのメニュー：出る画面", "2", popup.map { "\(place(of: $0.rect).display + 1)：\(text($0.rect))" }.joined(separator: "、"), popup.isEmpty ? nil : popup.allSatisfy { place(of: $0.rect).display == home }); key(kEsc); key(kEsc)
    // フルスクリーン
    let was = editorRect(); menu("ウィンドウ", "フルスクリーンにする"); sleep(3); let full = editorRect(); screens("フルスクリーン"); rec("2 つ目の画面でフルスクリーン", text(two), text(full), abs(full.width - two.width) < 2 && place(of: full).display == home)
    key(kZ); usleep(400_000); rec("フルスクリーンで z を打つ", "入る", String(text(front()).prefix(12)), text(front()).contains("z")); activate(); menu("ウィンドウ", "フルスクリーンを解除"); sleep(3); if editorRect().width > two.width - 4 { key(3, [.maskCommand, .maskControl]); sleep(3) }
    rec("フルスクリーンをやめる", text(was), text(editorRect()), abs(editorRect().minX - was.minX) < 3 && abs(editorRect().width - was.width) < 3)
    // 並べて表示：前の窓口のある画面に並ぶ
    openFiles("b.txt"); if let b = front() { place(b, CGRect(x: 60, y: 80, width: 700, height: 460)) }; sleep(1)
    if let a = windows(bundleID).first(where: { string($0, kAXTitleAttribute).hasPrefix("a.txt") }) { AXUIElementPerformAction(a, kAXRaiseAction as CFString); AXUIElementSetAttributeValue(a, kAXMainAttribute as CFString, kCFBooleanTrue); sleep(1) }
    for name in ["上下に並べて表示", "左右に並べて表示", "重ねて表示"] { activate(); menu("ウィンドウ", name); sleep(1); let r = windows(bundleID).map(frame), at = r.map(place); rec("\(name)（前は画面 2、もう 1 つは画面 1）", "全部が画面の中", zip(r, at).map { "画面 \($1.display + 1) \(text($0)) はみ出し \(Int($1.outside))" }.joined(separator: "、"), at.allSatisfy { $0.outside < 1 }); screens(name) }
    quit(); unplug()
}
scene("画面 2 つ：外したとき") {
    ini(["bDispTabWnd": "1", "bDispTabWndMultiWin": "0"]); guard let two = plug(1600, 900, 1) else { rec("2 つ目の画面", "足せる", "\(displays().count) 個", nil); unplug(); return }
    openFiles("a.txt", "b.txt", "c1.txt"); guard let w = front() else { rec("窓口", "ある", "ない", nil); unplug(); return }
    place(w, CGRect(x: two.minX + 200, y: two.minY + 100, width: 1200, height: 740)); sleep(1); screens("タブ 3 つ、画面 2")
    rec("はじめ", "画面 2", "画面 \(place(of: editorRect()).display + 1) \(text(editorRect()))、\(titles())", place(of: editorRect()).display == 1)
    unplug(); let main = CGDisplayBounds(CGMainDisplayID()); screens("外した")
    var at = place(of: editorRect()); rec("画面を外す", "残った画面の中に見える", "\(text(editorRect()))、画面 \(text(main))、はみ出し \(Int(at.outside))", at.display == 0 && at.outside < 1)
    for i in 1...3 { activate(); menu("ウィンドウ", "次のウィンドウ"); usleep(800_000); at = place(of: editorRect()); let n = shown().filter { $0.layer == 0 }.count; rec("次のタブ \(i)", "同じ窓口の所に見える（1 個）", "\(titles().first ?? "")、\(text(editorRect()))、はみ出し \(Int(at.outside))、見えている \(n) 個", at.display == 0 && at.outside < 1 && n == 1) }
    screens("外してタブを切り替えた"); click(middle(front())); key(kZ); key(kS, .maskCommand); sleep(1); let t = string(front()!, kAXTitleAttribute); let f = String(t.prefix { $0 != " " }); let body = (try? String(contentsOf: files.appendingPathComponent(f), encoding: .utf8)) ?? ""; rec("z を打って ⌘S", "\(f) に入る", String(body.prefix(12)), body.contains("z"))
    quit(); ini(["bDispTabWnd": "0"])
    // 覚えている位置が、もうない画面の上（継承する）
    guard let again = plug(1600, 900, 1) else { return }; ini(["nSaveWindowPos": "1", "nSaveWindowSize": "1"]); openFiles("a.txt"); if let w = front() { place(w, CGRect(x: again.minX + 300, y: again.minY + 200, width: 800, height: 500)) }; sleep(1); quit(); unplug()
    openFiles("a.txt"); at = place(of: editorRect()); screens("覚えた位置の画面がない"); rec("覚えた位置の画面がないときに開く", "残った画面の中に見える", "\(text(editorRect()))、はみ出し \(Int(at.outside))", at.display == 0 && at.outside < 1); quit(); ini(["nSaveWindowPos": "0", "nSaveWindowSize": "0"])
}
scene("画面 2 つ：1 倍と 2 倍の間を動かす") {
    quit(); let body = (1...60).map { "\($0) 行目 int main() { return 0; } // 日本語のコメント ｱｲｳ\t\"文字列\"" }.joined(separator: "\n") + "\n"; put("move.cpp", body)
    guard let two = plug(1440, 900, 2) else { rec("2 倍の画面", "足せる", "\(displays().count) 個", nil); unplug(); return }
    openFiles("move.cpp"); guard let w = front() else { unplug(); return }; let size = CGSize(width: 820, height: 560), a = CGPoint(x: 120, y: 90), b = CGPoint(x: two.minX + 200, y: two.minY + 120)
    let scale = displays().map { id in CGDisplayCopyDisplayMode(id).map { CGFloat($0.pixelWidth) / CGFloat($0.width) } ?? 0 }; rec("倍率", "[1.0, 2.0]", "\(scale)", scale.count == 2 && scale[0] != scale[1])
    /// 折り返しの方法を変えて戻す（全部描き直す）
    func redraw() { let on = ["折り返さない", "指定桁で折り返す", "右端で折り返す"].first { checked("設定", "折り返し方法", $0) } ?? "折り返さない"; menu("設定", "折り返し方法", on == "折り返さない" ? "右端で折り返す" : "折り返さない"); sleep(1); menu("設定", "折り返し方法", on); sleep(1) }
    for (i, p) in [b, a, b, a].enumerated() {
        place(w, CGRect(origin: p, size: size)); sleep(2); activate(); if i >= 2 { menu("設定", "ミニマップを表示"); sleep(1) }
        guard let id = shown().first(where: { $0.layer == 0 && $0.rect.width > 400 })?.id, let one = picture(id, "動かした後\(i + 1)") else { rec("動かした後の絵 \(i + 1)", "撮れる", "撮れない", nil); continue }
        redraw(); guard let next = picture(id, "描き直した後\(i + 1)") else { continue }; let (n, box) = unlike(one, next)
        rec("\(i + 1) 回目：画面 \(place(of: editorRect()).display + 1) へ動かす\(i >= 2 ? "（ミニマップ）" : "")", "全部描き直した絵と同じ（カーソルの点滅のほか）", "\(one.width)×\(one.height)、違う点 \(n) \(text(box))", n >= 0 && n < 260)
        if i >= 2 { menu("設定", "ミニマップを表示"); sleep(1) }
    }
    quit(); unplug()
}
scene("ステージマネージャ") {
    quit(); shell("/usr/bin/defaults", ["write", "com.apple.WindowManager", "GloballyEnabled", "-bool", "true"]); sleep(3); let main = CGDisplayBounds(CGMainDisplayID())
    openFiles("a.txt", "b.txt"); sleep(1); screens("2 つ開いた"); rec("前の窓口", "b.txt が画面の中", "\(titles())、\(text(editorRect()))", place(of: editorRect()).outside < 1)
    for i in 1...2 { activate(); menu("ウィンドウ", "次のウィンドウ"); sleep(2); let f = front(); rec("次のウィンドウ \(i)", "a.txt と b.txt が入れ替わる", "\(f.map { string($0, kAXTitleAttribute) } ?? "")、見えている \(shown().filter { $0.layer == 0 }.map { "\($0.name) \(text($0.rect))" })", nil); screens("次のウィンドウ\(i)") }
    for d in [["検索", "検索..."], ["設定", "共通設定..."], ["検索", "Grep..."], ["設定", "履歴の管理..."], ["ヘルプ", "ヘルプ目次"]] {
        activate(); let before = Set(shown().map(\.id)), e = editorRect(); menu(d); sleep(2); let new = shown().filter { !before.contains($0.id) && $0.rect.width > 60 }
        rec("\(d.last!)を開く", "出る。編集の窓口も見えたまま", "新しい \(new.map { text($0.rect) })、編集 \(text(e)) → \(text(windows(bundleID).map(frame).first { $0.size == e.size } ?? .zero))", !new.isEmpty); screens(d.last!); closeExtra(before); sleep(1)
    }
    // ほかの App へ行って戻る
    shell("/usr/bin/open", ["-a", "TextEdit"]); sleep(3); screens("テキストエディットへ"); activate(); sleep(2); screens("戻った"); rec("ほかの App から戻る", "窓口が画面の中にある", "\(titles())、\(text(editorRect()))", place(of: editorRect()).outside < 1 && editorRect().width > 300)
    // タブ（まとめる）
    ini(["bDispTabWnd": "1", "bDispTabWndMultiWin": "0"]); openFiles("a.txt", "b.txt", "c1.txt"); sleep(1); screens("タブ 3 つ")
    for i in 1...4 { let r = editorRect(); activate(); menu("ウィンドウ", "次のウィンドウ"); usleep(1_200_000); let n = shown().filter { $0.layer == 0 && $0.rect.width > 200 }; rec("タブを切り替える \(i)", "同じ所に 1 つだけ見える", "\(titles().first ?? "")、\(text(r)) → \(text(editorRect()))、見えている \(n.count) 個", n.count == 1 && abs(editorRect().minX - r.minX) < 3 && abs(editorRect().width - r.width) < 3) }
    screens("タブを切り替えた"); _ = main; quit(); ini(["bDispTabWnd": "0"]); running("com.apple.TextEdit")?.forceTerminate(); shell("/usr/bin/defaults", ["write", "com.apple.WindowManager", "GloballyEnabled", "-bool", "false"]); sleep(2)
}
scene("コントラストを上げる") {
    for (key, name) in [("increaseContrast", "コントラスト"), ("differentiateWithoutColor", "カラー以外でも区別"), ("reduceTransparency", "透明度を下げる")] {
        quit(); shell("/usr/bin/defaults", ["write", "com.apple.universalaccess", key, "-bool", "true"]); sleep(3)
        let w = NSWorkspace.shared; rec("\(name)が効いている", "true", "\([w.accessibilityDisplayShouldIncreaseContrast, w.accessibilityDisplayShouldDifferentiateWithoutColor, w.accessibilityDisplayShouldReduceTransparency])", nil)
        openFiles("a.txt"); click(middle(front())); sleep(1); if let id = shown().first(where: { $0.layer == 0 })?.id { _ = picture(id, "\(name)-編集") }; let before = Set(shown().map(\.id))
        for d in key == "increaseContrast" ? dialogs : [["検索", "置換..."], ["検索", "Grep..."]] { activate(); guard menu(d) else { continue }; usleep(800_000); if let big = shown().filter({ !before.contains($0.id) && $0.rect.width > 60 }).max(by: { $0.rect.width * $0.rect.height < $1.rect.width * $1.rect.height }) { _ = picture(big.id, "\(name)-\(d.last!)") }; closeExtra(before) }
        for s in ["共通設定...", "タイプ別設定..."] {	// 設定の全部のページ：左の一覧で ↓
            activate(); menu("設定", s); sleep(1); guard let w = windows(bundleID).first(where: { string($0, kAXTitleAttribute).hasPrefix(String(s.dropLast(3))) }), let table = find(w, { [kAXTableRole, kAXOutlineRole, kAXListRole].contains(string($0, kAXRoleAttribute)) }) else { rec("\(name)：\(s)", "一覧がある", "ない", nil); closeExtra(before); continue }
            let rows = (attr(table, kAXRowsAttribute) as? [AXUIElement]) ?? []; rec("\(name)：\(s)のページ", "17 か 6", "\(rows.count)", nil)
            for (i, r) in rows.enumerated() where key == "increaseContrast" || i % 5 == 1 { AXUIElementSetAttributeValue(table, kAXSelectedRowsAttribute as CFString, [r] as CFArray); usleep(700_000); if let id = shown().first(where: { !before.contains($0.id) })?.id { _ = picture(id, "\(name)-\(s.dropLast(3))-\(i + 1)") } }
            closeExtra(before)
        }
        quit(); shell("/usr/bin/defaults", ["write", "com.apple.universalaccess", key, "-bool", "false"]); sleep(1)
    }
}
scene("ネットワークのフォルダー（NFS）") {
    quit(); let home = FileManager.default.homeDirectoryForCurrentUser, client = home.appendingPathComponent("nfs"), server = home.appendingPathComponent("share")
    func read(_ n: String) -> String { (try? String(contentsOf: server.appendingPathComponent(n), encoding: .utf8)) ?? "（読めない）" }
    func list() -> [String] { ((try? FileManager.default.contentsOfDirectory(atPath: server.path)) ?? []).sorted() }
    try? "one\ntwo\n".data(using: .utf8)!.write(to: client.appendingPathComponent("n.txt")); guard read("n.txt") == "one\ntwo\n" else { rec("NFS", "使える", read("n.txt"), nil); return }
    let files0 = list(); openFiles(client.appendingPathComponent("n.txt").path); sleep(2); screens("NFS のファイルを開いた"); rec("開く", "one two", text(front()), text(front()).hasPrefix("one"))
    for i in 1...3 { activate(); click(middle(front())); key(kA, .maskCommand); key(124); key(kZ); key(kS, .maskCommand); sleep(2); let t = read("n.txt"); rec("打って ⌘S \(i)", "サーバーの中身に z が \(i) 個", t.replacingOccurrences(of: "\n", with: "⏎"), t.filter { $0 == "z" }.count == i) }
    rec("余分なファイル", "\(files0)", "\(list())", list() == files0); screens("NFS に保存した")
    // ほかで書き換える
    sleep(2); try? "changed\n".data(using: .utf8)!.write(to: server.appendingPathComponent("n.txt")); let t0 = Date(); _ = wait(75) { text(front()).hasPrefix("changed") || shown().contains { $0.layer == 0 && $0.rect.height < 400 } || windows(bundleID).count > 1 || front().map { !((attr($0, "AXSheets") as? [AXUIElement]) ?? []).isEmpty } == true }
    screens("ほかで書き換えた"); rec("ほかで書き換える", "読み直すか、聞く", String(format: "%.0f 秒、「%@」、窓口 %d", Date().timeIntervalSince(t0), String(text(front()).prefix(20)), windows(bundleID).count), nil); let pressed = press(["再読込"]); sleep(2); rec("「再読込」を押す", "changed になる", "押せた \(pressed)、「\(text(front()).prefix(20))」、窓口 \(windows(bundleID).count)", pressed && text(front()).hasPrefix("changed"))
    // サーバーが止まっている間に保存する → 戻ったら終わる
    activate(); click(middle(front())); shell("/usr/bin/sudo", ["nfsd", "stop"]); sleep(2); key(kZ); key(kS, .maskCommand); sleep(6); let stopped = answers(bundleID); shell("/usr/bin/sudo", ["nfsd", "start"]); let t1 = Date(); _ = wait(90) { read("n.txt").contains("z") && answers(bundleID).hasPrefix("すぐ") }
    screens("サーバーが戻った"); rec("サーバーが止まっている間に ⌘S", "待って、戻ったら保存が終わる", "止まっている間 \(stopped)、戻ってから \(Int(Date().timeIntervalSince(t1))) 秒、「\(read("n.txt").prefix(20))」、\(answers(bundleID))", read("n.txt").contains("z"))
    rec("残ったファイル", "\(files0)", "\(list())", list() == files0); quit()
}
/// ほかのプロセスの、パネルらしい窓口（表情を選ぶパネルは App のものではない）
func palettes() -> [(String, CGRect)] {
    let all = (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]) ?? [], mine = running(bundleID)?.processIdentifier
    return all.filter { let n = $0[kCGWindowOwnerName as String] as? String ?? "", l = $0[kCGWindowLayer as String] as? Int ?? 0; return ($0[kCGWindowOwnerPID as String] as? pid_t) != mine && l != 25 && l >= 0 && !["Finder", "Dock", "UserNotificationCenter", "Terminal"].contains(n) }.compactMap { w in
        guard let b = w[kCGWindowBounds as String] as? NSDictionary, let r = CGRect(dictionaryRepresentation: b), r.width > 150, r.height > 150, r.width < 1200 else { return nil }; return (w[kCGWindowOwnerName as String] as? String ?? "", r)
    }
}
// MARK: - 隠れたタブの絵を手放すとき（EditorWindow.swift の HiddenTabImages：隠れたタブが 4 つ以上のとき、切り替えて 2 秒後に、古いタブを透明にして一度出してすぐ隠す）
// その一瞬で、操作スペース（デスクトップ・フルスクリーン・ステージマネージャ）が切り替わったり、窓口が消えたりしないか

/// タブを替えてから seconds 秒の間、0.04 秒ごとに見える窓口を調べる
func watchTabs(_ name: String, seconds: Double = 7) {
    activate(); let was = editorRect(); guard menu("ウィンドウ", "次のウィンドウ") else { rec("\(name)：次のウィンドウ", "選べる", "選べない", nil); return }
    var blank = 0, total = 0, most = 0, places: [String] = [], fronts: Set<String> = [], last = Date.distantPast; let start = Date(); var gone: Double?
    while Date().timeIntervalSince(start) < seconds {
        let r = shown().filter { $0.layer == 0 && $0.rect.width > 200 && $0.rect.height > 100 }.map { text($0.rect) }; total += 1; most = max(most, r.count)
        if r.isEmpty { blank += 1; if gone == nil { gone = Date().timeIntervalSince(start) } }; for t in r where !places.contains(t) { places.append(t) }
        if Date().timeIntervalSince(last) > 0.5 { last = Date(); fronts.insert(running(bundleID)?.isActive == true ? "Sakura Note" : "ほか") }; usleep(40_000)
    }
    // フルスクリーンでは、下のフルスクリーンのタブの上に、見ているタブをぴったり重ねる（2 個で、どちらも画面いっぱい）
    let full = places.count == 1 && displays().map(CGDisplayBounds).map(text).contains(places[0])
    let ok = blank == 0 && most <= (full ? 2 : 1) && places.count <= 2; if !ok { screens(name) }
    rec("\(name)：タブを替えて \(Int(seconds)) 秒見る", "いつも窓口が 1 個見える", "\(total) 回のうち見えなかった \(blank) 回\(gone.map { String(format: "（%.1f 秒から）", $0) } ?? "")、いちばん多くて \(most) 個、位置 \(places)（前は \(text(was))）、手前 \(fronts.sorted())", ok)
    if blank > 0 { shell("/usr/bin/open", ["-a", appURL.path]); sleep(2); rec("\(name)：Dock から手前に出す", "戻る", "\(shown().filter { $0.layer == 0 }.map { text($0.rect) })", nil) }
    let old = text(front()).filter { $0 == "z" }.count; key(kZ); usleep(500_000); let now = text(front()).filter { $0 == "z" }.count; rec("\(name)：そのあと z を打つ", "手前のタブに 1 字入る", "\(old) → \(now)、\(titles().first ?? "")", now == old + 1)
}
let six = ["a.txt", "b.txt", "c1.txt", "c2.txt", "c3.txt", "d.txt"]
func openSix() { ini(["bDispTabWnd": "1", "bDispTabWndMultiWin": "0"]); for f in six { openFiles(f) }; if let w = front() { place(w, CGRect(x: 240, y: 120, width: 900, height: 560)) }; sleep(3); click(middle(front())) }
scene("隠れたタブの絵：ふつう・フルスクリーン") {
    openSix(); rec("用意", "タブ 6 つで窓口は 1 個", "\(shown().filter { $0.layer == 0 }.map { text($0.rect) })", shown().filter { $0.layer == 0 }.count == 1); for i in 1...2 { watchTabs("ふつう \(i)") }
    menu("ウィンドウ", "フルスクリーンにする"); sleep(4); rec("フルスクリーン", text(CGDisplayBounds(CGMainDisplayID())), text(editorRect()), nil); for i in 1...3 { watchTabs("フルスクリーン \(i)") }
    quit(); ini(["bDispTabWnd": "0"])
}
scene("隠れたタブの絵：ステージマネージャ") {
    quit(); shell("/usr/bin/defaults", ["write", "com.apple.WindowManager", "GloballyEnabled", "-bool", "true"]); sleep(3); openSix(); screens("ステージマネージャ・タブ 6 つ")
    for i in 1...3 { watchTabs("ステージマネージャ \(i)") }; screens("ステージマネージャ・切り替えた後"); quit(); ini(["bDispTabWnd": "0"]); shell("/usr/bin/defaults", ["write", "com.apple.WindowManager", "GloballyEnabled", "-bool", "false"]); sleep(2)
}
scene("隠れたタブの絵：画面 2 つ") {
    openSix(); guard let two = plug(1600, 900, 1) else { rec("2 つ目の画面", "足せる", "\(displays().count) 個", nil); unplug(); return }
    if let w = front() { place(w, CGRect(x: two.minX + 300, y: two.minY + 160, width: 900, height: 560)) }; sleep(1); click(middle(front())); for i in 1...2 { watchTabs("画面 2 \(i)") }
    menu("ウィンドウ", "フルスクリーンにする"); sleep(4); rec("画面 2 でフルスクリーン", text(two), text(editorRect()), nil); for i in 1...2 { watchTabs("画面 2 のフルスクリーン \(i)") }; quit(); unplug(); ini(["bDispTabWnd": "0"])
}
/// 見えている編集の窓口が全部、その範囲とぴったり同じ（フルスクリーンのタブと、上に重ねたタブ）。打った字は手前のタブに入る
/// other：どれも want でなくてもよいとき（macOS しだいのところ）の条件
func allCover(_ name: String, _ want: CGRect, or other: ([CGRect]) -> Bool = { _ in false }) {
    func rects() -> [CGRect] { shown().filter { $0.layer == 0 && $0.rect.width > 200 && $0.rect.height > 100 }.map(\.rect) }
    let ok = wait(6) { (!rects().isEmpty && rects().allSatisfy { $0 == want }) || other(rects()) }; if !ok { screens(name) }
    rec(name, "どれも \(text(want))", "\(rects().map(text))、\(titles().first ?? "")", ok)
    let old = text(front()).filter { $0 == "z" }.count; key(kZ); usleep(500_000); let now = text(front()).filter { $0 == "z" }.count; rec("\(name)：z を打つ", "手前のタブに 1 字入る", "\(old) → \(now)", now == old + 1)
}
func mainBounds() -> CGRect { CGDisplayBounds(CGMainDisplayID()) }
func nextTab() { activate(); menu("ウィンドウ", "次のウィンドウ"); sleep(1) }
/// 主の画面の解像度を変える
func resolution(_ size: CGSize) {
    shell(URL(fileURLWithPath: ProcessInfo.processInfo.environment["CI_TOOLS"] ?? "/tmp").appendingPathComponent("vdisplay").path, ["mode", "\(Int(size.width))", "\(Int(size.height))"]); sleep(4)
}
/// 窓口を本当のマウスで動かして、大きさも変える（アクセシビリティで置いただけだと、画面が変わったときに macOS 26 は、その窓口が初めに出た所と大きさに戻す）
func dragWindow() {
    guard let w = front() else { return }; place(w, CGRect(x: 240, y: 120, width: 900, height: 560)); sleep(1)
    var f = frame(w); drag(CGPoint(x: f.midX, y: f.minY + 14), CGPoint(x: f.midX + 60, y: f.minY + 54)); sleep(1)
    f = frame(w); drag(CGPoint(x: f.maxX - 2, y: f.maxY - 2), CGPoint(x: f.maxX + 58, y: f.maxY + 38)); sleep(1)
}
scene("フルスクリーンのタブ：解像度を変える・ほかの App へ行く") {
    let all = (CGDisplayCopyAllDisplayModes(CGMainDisplayID(), nil) as? [CGDisplayMode]) ?? [], now = mainBounds().size
    let smaller = all.filter { $0.isUsableForDesktopGUI() && $0.pixelWidth == $0.width && $0.width >= 1024 && CGFloat($0.width) < now.width && CGFloat($0.height) < now.height }.max { $0.width * $0.height < $1.width * $1.height }
    guard let small = smaller.map({ CGSize(width: $0.width, height: $0.height) }) else { rec("解像度", "変えられる", "\(text(mainBounds()))", nil); return }
    // 比べる相手：タブ 1 つ（重ねない）で同じことをしたとき、macOS がどこへ戻すか
    ini(["bDispTabWnd": "1", "bDispTabWndMultiWin": "0"]); openFiles("d.txt"); dragWindow(); let alone = editorRect()
    menu("ウィンドウ", "フルスクリーンにする"); sleep(4); resolution(small); resolution(now); running("com.apple.finder")?.activate(options: [.activateAllWindows]); sleep(3); activate(); sleep(2)
    key(3, [.maskCommand, .maskControl]); sleep(4); rec("タブ 1 つで同じことをした後の位置（macOS しだい）", text(alone), text(editorRect()), nil)
    openSix(); dragWindow(); let normal = editorRect(); menu("ウィンドウ", "フルスクリーンにする"); sleep(4); allCover("フルスクリーン", mainBounds()); nextTab(); allCover("重ねた", mainBounds())
    resolution(small); rec("解像度を下げる", "変わる", "\(text(CGRect(origin: .zero, size: now))) → \(text(mainBounds()))", mainBounds().size == small)
    allCover("解像度を下げた後", mainBounds()); for i in 1...2 { nextTab(); allCover("解像度を下げた後の次のタブ \(i)", mainBounds()) }
    resolution(now); allCover("解像度を戻した後", mainBounds()); for i in 1...2 { nextTab(); allCover("解像度を戻した後の次のタブ \(i)", mainBounds()) }
    for i in 1...4 {
        running("com.apple.finder")?.activate(options: [.activateAllWindows]); sleep(3); activate(); sleep(2); allCover("Finder へ行って戻った \(i)", mainBounds())
        for j in 1...3 { nextTab(); allCover("Finder から戻った後の次のタブ \(i)-\(j)", mainBounds()) }
    }
    activate(); key(3, [.maskCommand, .maskControl]); sleep(4); rec("フルスクリーンをやめる", text(normal), "\(text(editorRect()))、見えている \(shown().filter { $0.layer == 0 }.map { text($0.rect) })", editorRect() == normal)
    for i in 1...3 { nextTab(); rec("やめた後の次のタブ \(i)", text(normal), text(editorRect()), editorRect() == normal) }
    quit(); ini(["bDispTabWnd": "0"])
}
scene("フルスクリーンのタブ：画面を外す") {
    for close in [false, true] {
        let what = close ? "下のタブを閉じる" : "フルスクリーンをやめる"
        openSix(); guard let two = plug(1600, 900, 1) else { rec("2 つ目の画面", "足せる", "\(displays().count) 個", nil); unplug(); return }
        if let w = front() { place(w, CGRect(x: two.minX + 300, y: two.minY + 160, width: 900, height: 560)) }; sleep(1); click(middle(front()))
        menu("ウィンドウ", "フルスクリーンにする"); sleep(4); allCover("\(what)：画面 2 でフルスクリーン", two); nextTab(); allCover("\(what)：重ねた", two)
        // 外すと、フルスクリーンの操作スペースは残った画面へ移るが、macOS はデスクトップを見せたままのことがある（何も見えない）。そこでタブを替えると、ふつうの大きさでデスクトップに出る
        unplug(); sleep(2); activate(); sleep(1); allCover("\(what)：画面を外した", mainBounds(), or: \.isEmpty)
        nextTab(); allCover("\(what)：外した後の次のタブ", mainBounds(), or: { $0.count == 1 && $0[0].size == CGSize(width: 900, height: 560) && mainBounds().contains($0[0]) })
        if close {	// 重ねたタブを見たまま、下のフルスクリーンのタブを閉じる：一つずつ戻って、下のタブ（重なっていない 1 個だけ）を閉じる
            for _ in 0..<6 where shown().filter({ $0.layer == 0 && $0.rect.width > 200 }).count != 1 { nextTab() }
            key(kS, .maskCommand); sleep(1); key(kW, .maskCommand); sleep(4)
        }
        if editorRect().size == mainBounds().size { activate(); key(3, [.maskCommand, .maskControl]); sleep(4) }
        for i in 0...3 {
            if i > 0 { nextTab() }; let at = place(of: editorRect()); if at.display != 0 || at.outside >= 1 { screens("\(what)-\(i)") }
            rec("\(what)：その後のタブ \(i)", "残った画面の中、900×560", "\(text(editorRect()))、はみ出し \(Int(at.outside))", at.display == 0 && at.outside < 1 && editorRect().size == CGSize(width: 900, height: 560))
        }
        quit(); ini(["bDispTabWnd": "0"])
    }
}
/// デスクトップ（操作スペース）を足す：Mission Control の上の「＋」
func addDesktop() -> Bool {
    shell("/usr/bin/open", ["-a", "Mission Control"]); sleep(2); mouse(.mouseMoved, CGPoint(x: screen.midX, y: 40)); usleep(400_000); mouse(.mouseMoved, CGPoint(x: screen.midX + 4, y: 6)); sleep(2); screens("Mission Control")
    guard let dock = ax("com.apple.dock"), let b = find(dock, { string($0, "AXIdentifier") == "mc.spaces.add" }) else { key(kEsc); sleep(1); return false }
    let r = AXUIElementPerformAction(b, kAXPressAction as CFString); sleep(2); screens("Mission Control-足した後"); key(kEsc); sleep(2); return r == .success
}
func desktop(_ right: Bool) { key(right ? 124 : 123, [.maskControl, .maskSecondaryFn, .maskNumericPad]); sleep(2) }
scene("隠れたタブの絵：デスクトップ 2 つ") {
    quit(); guard addDesktop() else { rec("デスクトップを足す", "足せる", "足せない", nil); return }
    openSix(); let here = { shown().filter { $0.layer == 0 && $0.rect.width > 200 }.count }; rec("デスクトップ 1 で開く", "1 個見える", "\(here())", here() == 1)
    // 切り替えてすぐ、となりのデスクトップへ行く：そこにいる間、引き戻されない
    activate(); menu("ウィンドウ", "次のウィンドウ"); desktop(true); var seen: [Int] = []; for _ in 0..<12 { seen.append(here()); usleep(500_000) }; screens("デスクトップ 2 へ行った"); rec("タブを替えて、すぐとなりのデスクトップへ（6 秒）", "Sakura Note の窓口は見えない（引き戻されない）", "\(seen)", seen.allSatisfy { $0 == 0 })
    desktop(false); rec("デスクトップ 1 へ戻る", "1 個見える", "\(here())", here() == 1)
    // 窓口をつかんだまま、となりのデスクトップへ運ぶ。隠れたタブはデスクトップ 1 で隠したもの
    let f = editorRect(), t = CGPoint(x: f.minX + f.width * 0.7, y: f.minY + 12); mouse(.mouseMoved, t); usleep(200_000); mouse(.leftMouseDown, t); usleep(200_000); for i in 1...10 { mouse(.leftMouseDragged, CGPoint(x: t.x + CGFloat(i) * 3, y: t.y + CGFloat(i))); usleep(20_000) }; usleep(300_000)
    desktop(true); mouse(.leftMouseUp, CGPoint(x: t.x + 30, y: t.y + 10)); sleep(1); screens("窓口をデスクトップ 2 へ運んだ"); rec("窓口をデスクトップ 2 へ運ぶ", "1 個見える", "\(here())、\(text(editorRect()))", here() == 1)
    for i in 1...3 { watchTabs("運んだ先のデスクトップ \(i)") }; screens("運んだ先でタブを替えた"); desktop(false); rec("デスクトップ 1 へ戻る", "Sakura Note の窓口はない（全部となりへ行った）", "\(here())", nil); screens("デスクトップ 1 に戻った"); quit(); ini(["bDispTabWnd": "0"])
}
scene("絵文字と記号") {
    quit(); openFiles("a.txt"); activate(); click(middle(front())); let was = text(front()); menu("編集", "絵文字と記号"); _ = wait(20) { !palettes().isEmpty }; sleep(3); screens("絵文字と記号")
    // 出た窓口の中の、表情 1 つを押す（パネルは別のプロセスのもの）
    let c = palettes()
    rec("パネル", "出る", c.map { "\($0.0) \(text($0.1))" }.joined(separator: "、"), nil)
    let r = c.first { $0.0.contains("Character") || $0.0.contains("文字") || $0.0.contains("Emoji") || $0.0.contains("絵") }?.1 ?? c.first?.1
    if let r { for q in [CGPoint(x: r.minX + r.width * 0.3, y: r.minY + r.height * 0.45), CGPoint(x: r.minX + r.width * 0.5, y: r.minY + r.height * 0.6)] where text(front()) == was { click(q); usleep(900_000); if text(front()) == was { click(q, count: 2); usleep(900_000) } }; screens("押した後") }
    let now = text(front()); rec("表情を 1 つ選ぶ", "本文に入る", "「\(was.prefix(10))」→「\(now.prefix(14))」", now == was ? nil : now.unicodeScalars.contains { $0.properties.isEmojiPresentation || $0.value > 0x2190 }); key(kEsc); activate(); key(kS, .maskCommand); sleep(1); let name = String(string(front()!, kAXTitleAttribute).prefix { $0 != " " }), saved = (try? String(contentsOf: files.appendingPathComponent(name), encoding: .utf8)) ?? ""; rec("⌘S", "ファイルも同じ", "\(name) \(saved.prefix(14))", saved == now); quit()
}
scene("画面 2 つ：印刷") {
    quit(); guard let two = plug(1600, 900, 1) else { rec("2 つ目の画面", "足せる", "\(displays().count) 個", nil); unplug(); return }
    openFiles("a.txt"); if let w = front() { place(w, CGRect(x: two.minX + 300, y: two.minY + 160, width: 900, height: 560)) }; sleep(1); activate(); click(middle(front()))
    for name in ["印刷プレビュー", "印刷..."] { activate(); menu("ファイル", name); sleep(4); let at = windows(bundleID).map(frame).map { ($0, place(of: $0)) }; screens(name); rec("\(name)：出る画面", "2、はみ出さない", at.map { "画面 \($1.display + 1) \(text($0)) はみ出し \(Int($1.outside))" }.joined(separator: "、"), at.allSatisfy { $1.display == 1 && $1.outside < 1 }); if name == "印刷..." { rec("パネルの「キャンセル」", "押せる", "\(press(["キャンセル", "Cancel"], panel: true))", nil); sleep(1) }; rec("「戻る」", "編集に戻る", "\(press(["戻る"]))、\(text(front()).prefix(8))", text(front()).hasPrefix("alpha")); sleep(1) }
    quit(); unplug()
}
scene("本当の印刷") {
    quit(); let spool = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("spool"), body = (1...150).map { "print line \($0) 日本語の行 ｱｲｳ" }; put("print.txt", body.joined(separator: "\n") + "\n")
    func jobs() -> [URL] { ((try? FileManager.default.contentsOfDirectory(at: spool, includingPropertiesForKeys: nil)) ?? []).filter { $0.pathExtension == "pdf" }.sorted { $0.path < $1.path } }
    /// 受け取った PDF に、全部の行が順にあるか
    func look(_ name: String, _ old: [URL]) {
        _ = wait(40) { jobs().count > old.count }; sleep(3); guard let f = jobs().first(where: { !old.contains($0) }), let d = PDFDocument(url: f) else { rec(name, "プリンターに届く", "届かない", false); screens("\(name)-届かない"); return }
        try? FileManager.default.copyItem(at: f, to: out.appendingPathComponent("\(name).pdf")); let t = (0..<d.pageCount).compactMap { d.page(at: $0)?.string }.joined(separator: "\n"); var at = t.startIndex, found = 0
        for l in 1...150 { if let r = t.range(of: "line \(l)", range: at..<t.endIndex) { at = r.upperBound; found += 1 } }; let size = d.page(at: 0)?.bounds(for: .mediaBox).size ?? .zero
        rec(name, "150 行が順にある", "\(d.pageCount) ページ、\(Int(size.width))×\(Int(size.height))、順に見つかった行 \(found)", found == 150)
        for i in 0..<min(2, d.pageCount) { if let p = d.page(at: i) { let img = p.thumbnail(of: NSSize(width: 900, height: 1273), for: .mediaBox); if let tiff = img.tiffRepresentation, let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) { try? png.write(to: out.appendingPathComponent("\(name)-\(i + 1).png")) } } }
    }
    openFiles("print.txt"); var old = jobs(); activate(); menu("ファイル", "印刷..."); sleep(4); screens("印刷のパネル"); rec("パネルの「プリント」を押す", "押せる", "\(press(["プリント", "Print"], panel: true))", nil); look("印刷", old); activate(); _ = press(["戻る"]); sleep(1)
    old = jobs(); activate(); menu("ファイル", "印刷プレビュー"); sleep(2); screens("印刷プレビュー"); rec("プレビューの「印刷」を押す", "押せる", "\(press(["印刷"]))", nil); sleep(4); screens("プレビューからのパネル"); rec("パネルの「プリント」を押す", "押せる", "\(press(["プリント", "Print"], panel: true))", nil); look("プレビューから印刷", old)
    activate(); key(kEsc); quit()
}
quit(); print("だめ \(bad)")
exit(0)
