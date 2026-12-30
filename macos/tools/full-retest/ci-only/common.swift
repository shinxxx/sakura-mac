// ci-only/ の小さなプログラムの共通の部分（run.sh が、これと場面のファイルをつないで 1 つにして編む）。
// 使い捨ての Mac（GitHub）だけで動かす：Dock・Finder・ほかの App・画面・システムの設定を変えるので、ふだん使う Mac では動かない（GITHUB_ACTIONS を見る）。
// 見るのは macOS の「アクセシビリティ」の情報と窓口の一覧だけ（App の中には何も足していない）
import AppKit
import ApplicationServices

setbuf(stdout, nil)
guard ProcessInfo.processInfo.environment["GITHUB_ACTIONS"] == "true" else { print("使い捨ての Mac（GitHub）だけで動かします"); exit(2) }
let args = CommandLine.arguments
guard args.count > 2 else { print("run.sh <場面のファイル> <App のパス> <結果のフォルダー> [場面の名前の一部]"); exit(2) }
let appURL = URL(fileURLWithPath: args[1]), out = URL(fileURLWithPath: args[2]), only = args.count > 3 ? args[3] : ""
try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
let bundleID = Bundle(url: appURL)?.bundleIdentifier ?? "", files = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("dragfiles")

// MARK: - 記録

var bad = 0
let table = out.appendingPathComponent("results.tsv"); FileManager.default.createFile(atPath: table.path, contents: nil)
let handle = try! FileHandle(forWritingTo: table)
func rec(_ item: String, _ want: String, _ got: String, _ ok: Bool?) {
    let line = [item, want, got, ok.map { $0 ? "OK" : "NG" } ?? "?"].map { $0.replacingOccurrences(of: "\n", with: "⏎").replacingOccurrences(of: "\t", with: " ") }.joined(separator: "\t")
    if ok == false { bad += 1 }; print(line); handle.write((line + "\n").data(using: .utf8)!)
}
func shell(_ path: String, _ args: [String]) { let p = Process(); p.executableURL = URL(fileURLWithPath: path); p.arguments = args; try? p.run(); p.waitUntilExit() }
var shotNumber = 0
func shot(_ name: String) { shotNumber += 1; shell("/usr/sbin/screencapture", ["-x", out.appendingPathComponent(String(format: "%02d-%@.png", shotNumber, name.replacingOccurrences(of: "/", with: "_"))).path]) }

// MARK: - アクセシビリティ

func attr(_ e: AXUIElement, _ name: String) -> AnyObject? { var v: CFTypeRef?; return AXUIElementCopyAttributeValue(e, name as CFString, &v) == .success ? v : nil }
func string(_ e: AXUIElement, _ name: String) -> String { (attr(e, name) as? String) ?? "" }
func children(_ e: AXUIElement) -> [AXUIElement] { (attr(e, kAXChildrenAttribute) as? [AXUIElement]) ?? [] }
func frame(_ e: AXUIElement) -> CGRect {
    var p = CGPoint.zero, s = CGSize.zero
    if let v = attr(e, kAXPositionAttribute) { AXValueGetValue(v as! AXValue, .cgPoint, &p) }
    if let v = attr(e, kAXSizeAttribute) { AXValueGetValue(v as! AXValue, .cgSize, &s) }
    return CGRect(origin: p, size: s)
}
func find(_ root: AXUIElement, _ match: (AXUIElement) -> Bool) -> AXUIElement? {
    var queue = [(root, 0)], seen = 0
    while !queue.isEmpty, seen < 4000 { let (e, d) = queue.removeFirst(); seen += 1; if match(e) { return e }; if d < 16 { queue += children(e).map { ($0, d + 1) } } }
    return nil
}
func texts(_ e: AXUIElement) -> [String] { [string(e, kAXValueAttribute), string(e, kAXTitleAttribute)].filter { !$0.isEmpty } + children(e).flatMap(texts) }
func named(_ root: AXUIElement, _ name: String) -> AXUIElement? {
    find(root) { e in [kAXTitleAttribute, kAXValueAttribute, kAXDescriptionAttribute, "AXFilename", "AXLabel"].contains { string(e, $0) == name } && frame(e).width > 8 && frame(e).height > 8 }
}
func running(_ id: String) -> NSRunningApplication? { NSRunningApplication.runningApplications(withBundleIdentifier: id).first { !$0.isTerminated } }
func ax(_ id: String) -> AXUIElement? { running(id).map { let e = AXUIElementCreateApplication($0.processIdentifier); AXUIElementSetMessagingTimeout(e, 3); return e } }
func windows(_ id: String) -> [AXUIElement] { ax(id).flatMap { attr($0, kAXWindowsAttribute) as? [AXUIElement] } ?? [] }
func titles() -> [String] { windows(bundleID).map { string($0, kAXTitleAttribute) } }
func place(_ w: AXUIElement, _ r: CGRect) {
    var p = r.origin, s = r.size
    for _ in 0..<2 { AXUIElementSetAttributeValue(w, kAXPositionAttribute as CFString, AXValueCreate(.cgPoint, &p)!); AXUIElementSetAttributeValue(w, kAXSizeAttribute as CFString, AXValueCreate(.cgSize, &s)!) }
}
func wait(_ seconds: Double = 5, _ done: () -> Bool) -> Bool { let end = Date().addingTimeInterval(seconds); while Date() < end { if done() { return true }; usleep(100_000) }; return done() }
/// その点にあるもの（どの App のものでも）
func at(_ p: CGPoint) -> (role: String, title: String) {
    var e: AXUIElement?; AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(p.x), Float(p.y), &e)
    return e.map { (string($0, kAXRoleAttribute), string($0, kAXTitleAttribute)) } ?? ("", "")
}
/// 編集画面（文字の欄でいちばん大きいもの）
func editor(_ w: AXUIElement) -> AXUIElement? { find(w) { string($0, kAXRoleAttribute) == kAXTextAreaRole && frame($0).height > 60 } }
/// 最初の字の左端（AXBoundsForRange）
func textStart(_ e: AXUIElement) -> CGPoint {
    var r = CFRange(location: 0, length: 1), v: CFTypeRef?, box = CGRect.zero
    if let a = AXValueCreate(.cfRange, &r), AXUIElementCopyParameterizedAttributeValue(e, kAXBoundsForRangeParameterizedAttribute as CFString, a, &v) == .success, let v { AXValueGetValue(v as! AXValue, .cgRect, &box) }
    return box.width > 0 ? box.origin : CGPoint(x: frame(e).minX + 26, y: frame(e).minY)
}
func text(_ w: AXUIElement?) -> String { w.flatMap(editor).map { string($0, kAXValueAttribute) } ?? "（編集画面がない）" }
/// 相手の App がすぐ答えるか（ドロップのあと固まっていないか）
func answers(_ id: String) -> String {
    guard let e = running(id).map({ AXUIElementCreateApplication($0.processIdentifier) }) else { return "動いていない" }
    AXUIElementSetMessagingTimeout(e, 1.5); var v: CFTypeRef?; let t = Date(), r = AXUIElementCopyAttributeValue(e, kAXWindowsAttribute as CFString, &v)
    return String(format: "%@（%.1f 秒）", r == .success ? "すぐ答える" : "答えない \(r.rawValue)", Date().timeIntervalSince(t))
}

// MARK: - マウス・キー

let source = CGEventSource(stateID: .hidSystemState)
/// flags を空にする：しないと、直前の ⌘S の ⌘ が残って、⌘＋クリック（タイトルでは階段のメニュー）になる
func mouse(_ type: CGEventType, _ p: CGPoint, clicks: Int64 = 1) { let e = CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: p, mouseButton: .left)!; e.flags = []; e.setIntegerValueField(.mouseEventClickState, value: clicks); e.post(tap: .cghidEventTap) }
func click(_ p: CGPoint, count: Int = 1) { mouse(.mouseMoved, p); usleep(80_000); for i in 1...count { mouse(.leftMouseDown, p, clicks: Int64(i)); usleep(40_000); mouse(.leftMouseUp, p, clicks: Int64(i)); usleep(60_000) } }
func drag(_ a: CGPoint, _ b: CGPoint, hold: Double = 0.8, drop: Bool = true) {
    mouse(.mouseMoved, a); usleep(200_000); mouse(.leftMouseDown, a); usleep(350_000)
    let n = 45; for i in 1...n { let t = CGFloat(i) / CGFloat(n); mouse(.leftMouseDragged, CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)); usleep(16_000) }
    for i in 0..<Int(hold / 0.05) { mouse(.leftMouseDragged, CGPoint(x: b.x + CGFloat(i % 2), y: b.y)); usleep(50_000) }
    if drop { mouse(.leftMouseUp, b); usleep(300_000) }
}
func key(_ code: CGKeyCode, _ flags: CGEventFlags = []) { for down in [true, false] { let e = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: down)!; e.flags = flags; e.post(tap: .cghidEventTap); usleep(30_000) }; usleep(120_000) }
let kZ: CGKeyCode = 6, kS: CGKeyCode = 1, kA: CGKeyCode = 0, kN: CGKeyCode = 45, kW: CGKeyCode = 13, kQ: CGKeyCode = 12, kEsc: CGKeyCode = 53

// MARK: - 用意

let screen = CGDisplayBounds(CGMainDisplayID()), half = (screen.width / 2).rounded()
let left = CGRect(x: 0, y: 40, width: half - 10, height: 330), lower = CGRect(x: 0, y: 390, width: half - 10, height: 300), right = CGRect(x: half, y: 40, width: half - 10, height: 460)
try? FileManager.default.removeItem(at: files); try? FileManager.default.createDirectory(at: files.appendingPathComponent("folder"), withIntermediateDirectories: true)
func put(_ name: String, _ text: String) { try? text.data(using: .utf8)!.write(to: files.appendingPathComponent(name)) }
for (n, t) in [("a.txt", "alpha\nline2\nline3\n"), ("b.txt", "bravo\n"), ("c1.txt", "c-one\n"), ("c2.txt", "c-two\n"), ("c3.txt", "c-three\n"), ("d.txt", "delta\n"), ("e.txt", "echo\n"), ("folder/in.txt", "inside\n")] { put(n, t) }
func finderWindow() -> AXUIElement? {
    if let w = windows("com.apple.finder").first(where: { string($0, kAXTitleAttribute) == "dragfiles" }) { return w }
    shell("/usr/bin/open", [files.path]); _ = wait(8) { windows("com.apple.finder").contains { string($0, kAXTitleAttribute) == "dragfiles" } }
    let w = windows("com.apple.finder").first { string($0, kAXTitleAttribute) == "dragfiles" }; if let w { place(w, left); sleep(1) }; return w
}
/// Finder の窓口を閉じて開き直す（文字のクリッピングができると中がスクロールして、アイコンが見出しの下に隠れる）
func resetFinder() {
    for f in (try? FileManager.default.contentsOfDirectory(atPath: files.path)) ?? [] where f.hasSuffix(".textClipping") { try? FileManager.default.removeItem(at: files.appendingPathComponent(f)) }
    for w in windows("com.apple.finder") where string(w, kAXTitleAttribute) == "dragfiles" { if let b = attr(w, kAXCloseButtonAttribute) { AXUIElementPerformAction(b as! AXUIElement, kAXPressAction as CFString) } }
    sleep(1); _ = finderWindow(); sleep(1)
}
func icon(_ name: String) -> CGPoint? { guard let w = finderWindow(), let e = named(w, name) else { return nil }; let f = frame(e); return CGPoint(x: f.midX, y: f.midY) }
func launch() { if running(bundleID) == nil { shell("/usr/bin/open", ["-a", appURL.path]); _ = wait(15) { !windows(bundleID).isEmpty }; sleep(1) }; if let w = windows(bundleID).first { place(w, right); usleep(500_000) } }
func front() -> AXUIElement? { ax(bundleID).flatMap { attr($0, kAXMainWindowAttribute) }.map { $0 as! AXUIElement } ?? windows(bundleID).first }
/// 終わらせる。保存の確認などで止まったら強制終了（次の起動で macOS がフルスクリーンの窓口などを戻すと、次の場面が変わるので、戻さない設定にする）
var ignoresState = false
func quit() {
    guard let a = running(bundleID) else { return }; a.terminate(); if !wait(4, { running(bundleID) == nil }) { a.forceTerminate(); _ = wait(4) { running(bundleID) == nil } }
    if !ignoresState { ignoresState = true; shell("/usr/bin/defaults", ["write", bundleID, "ApplePersistenceIgnoreState", "-bool", "YES"]) }
}
/// 編集画面の見えている部分（編集画面の枠は文書全体の大きさなので、窓口の枠と重ねる）
func visible(_ w: AXUIElement?) -> CGRect { guard let w, let e = editor(w) else { return right }; let f = frame(e).intersection(frame(w)); return f.isNull || f.height < 20 ? frame(w) : f }
func middle(_ w: AXUIElement?) -> CGPoint { let f = visible(w); return CGPoint(x: f.midX, y: f.minY + min(120, f.height / 2)) }
/// 落とした所に出るメニューから選ぶ。見つからなければ nil
func choose(_ title: String, near p: CGPoint) -> [String]? {
    var seen: [String] = [], hit: CGPoint?
    _ = wait(3) { at(CGPoint(x: p.x + 40, y: p.y + 14)).role == (kAXMenuItemRole as String) }
    for dy in stride(from: CGFloat(4), to: 130, by: 5) { let q = CGPoint(x: p.x + 40, y: p.y + dy), e = at(q); if e.role == (kAXMenuItemRole as String), !e.title.isEmpty { if seen.last != e.title { seen.append(e.title) }; if e.title.hasPrefix(title), hit == nil { hit = CGPoint(x: q.x, y: q.y + 5) } } }
    guard let hit else { return seen.isEmpty ? nil : seen }
    click(hit); usleep(700_000); return seen
}
/// 場面。only はコンマで区切って、いくつか選べる
func scene(_ name: String, _ body: () -> Void) { guard only.isEmpty || only.split(separator: ",").contains(where: { name.contains($0) }) else { return }; print("== \(name)"); body() }
print("画面 \(screen)、AX \(AXIsProcessTrusted())、マウス \(CGPreflightPostEventAccess())、App \(bundleID)")

