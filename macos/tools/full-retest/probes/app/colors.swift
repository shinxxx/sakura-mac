// colors：タイプ別設定『カラー』の全部の項目が、本文・ミニマップ・行番号などの絵に効いているか（項目ごとに色・太字・下線を変えて、絵が変わるかを見る）
// SCALE=1：Retina でない画面の細かさで同じことを見る。ITEMS=TXT,UND,…：項目を選ぶ
import AppKit
import EditorBridge
import Darwin
startHost(); LaunchOptions.registerDefaults()
EditorTextView.messageHandler = { t in out("消息 \(t ?? "beep")") }
EditorTextView.caretBlinks = { _ in false }
_ = SakuraDocumentController()
let under = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) - 8)
_ = EditorCore.setCommonSettings(["bDispMiniMap": "1", "bDispTabWnd": "0"], section: "Common")
let f = FileManager.default.temporaryDirectory.appendingPathComponent("probe8-col.c")
let text = """
int main(void) { return 12345; }\t/* tab */
\tif ((a[1] == 0x1F) && b) { return 7; }   // comment here
const char *s = "string"; char c = 'x'; wchar_t w;
全角　空白 half  space
ctl a\u{1}b\u{1B}c\u{C}d end
see http://example.invalid/path here
blockquote zebraa zebrab zebrac zebrad zebrae zebraf zebrag zebrah zebrai zebraj
<<<EOT
heredoc body
EOT;
alpha beta gamma delta epsilon
modified line
bookmark line
diff same 1
diff changed line
diff same 2
diff only here
long long long long long long long long long long long long long long long long long long long long long long
last
"""
try! Data(text.utf8).write(to: f)
let d = try! SakuraDocument(contentsOf: f, ofType: "public.c-source"); NSDocumentController.shared.addDocument(d); d.makeWindowControllers(); d.showWindows()
let c = d.editorWindowController!, v = c.textView, w = v.window!
w.level = under; w.alphaValue = 1; TabGroup.windowBecameKey(c); TabGroup.settingsChanged(); w.setFrame(NSRect(x: 60, y: 200, width: 900, height: 560), display: true); spin(0.4); w.level = under; w.alphaValue = 1
let sec = Ini.Section(name: "Types(\(d.editor.typeIndex))")
func apply() { NotificationCenter.default.post(name: TypeSettingsWindowController.didChangeNotification, object: nil, userInfo: ["index": -1]); w.level = under; w.alphaValue = 1; spin(0.05) }
typealias Capture = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
let capture = unsafeBitCast(dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage")!, to: Capture.self)
struct Shot { var p: [UInt32]; var W, H: Int }
/// SCALE=1：外付けの普通のモニター（Retina でない画面）と同じ細かさで描かせる。画面の絵を取るのでなく、同じ部品にその細かさの絵を描かせる
let scale = ProcessInfo.processInfo.environment["SCALE"].flatMap(Double.init)
func drawn(_ scale: Double) -> Shot? {
    let view = w.contentView!.superview!, r = view.bounds, W = Int(r.width * scale), H = Int(r.height * scale)
    guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: W, pixelsHigh: H, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: W * 4, bitsPerPixel: 32) else { return nil }
    rep.size = r.size; view.cacheDisplay(in: r, to: rep); guard let data = rep.bitmapData else { return nil }
    return Shot(p: Array(UnsafeBufferPointer(start: UnsafeRawPointer(data).assumingMemoryBound(to: UInt32.self), count: W * H)), W: W, H: H)
}
func shot() -> Shot? {
    if let scale { return drawn(scale) }
    guard let i = capture(.null, 8, UInt32(w.windowNumber), 1 | 8)?.takeRetainedValue(), i.width > 1 else { return nil }
    var p = [UInt32](repeating: 0, count: i.width * i.height)
    p.withUnsafeMutableBytes { CGContext(data: $0.baseAddress, width: i.width, height: i.height, bitsPerComponent: 8, bytesPerRow: i.width * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.draw(i, in: CGRect(x: 0, y: 0, width: i.width, height: i.height)) }
    return Shot(p: p, W: i.width, H: i.height)
}
func settled() -> Shot? { var last: Shot?; for _ in 0..<30 { w.displayIfNeeded(); CATransaction.flush(); spin(0.03); let n = shot(); if let a = last, let b = n, a.W == b.W, a.H == b.H, a.p == b.p { return b }; last = n }; return nil }
func save(_ s: Shot, _ name: String) { var p = s.p; p.withUnsafeMutableBytes { let i = CGContext(data: $0.baseAddress, width: s.W, height: s.H, bitsPerComponent: 8, bytesPerRow: s.W * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.makeImage()!; let dir = FileManager.default.temporaryDirectory.appendingPathComponent("probe8-shots"); try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true); try? NSBitmapImageRep(cgImage: i).representation(using: .png, properties: [:])!.write(to: dir.appendingPathComponent(name + ".png")) } }
func redraw(_ x: NSView) { x.needsDisplay = true; x.subviews.forEach(redraw) }
func scrollers(_ x: NSView) -> [NSRect] { (x is NSScroller ? [{ let r = x.convert(x.bounds, to: nil); return NSRect(x: r.minX, y: w.frame.height - r.maxY, width: r.width, height: r.height) }()] : []) + x.subviews.flatMap(scrollers) }

let names = ["TXT","RUL","CAR","IME","CBK","UND","CVL","NOT","LNO","MOD","EBK","TAB","SPC","ZEN","CTL","EOL","RAP","VER","EOF","NUM","BRC","SEL","FND","FN2","FN3","FN4","FN5","CMT","SQT","WQT","HDC","URL","KW1","KW2","KW3","KW4","KW5","KW6","KW7","KW8","KW9","KWA","RK1","RK2","RK3","RK4","RK5","RK6","RK7","RK8","RK9","RKA","DFA","DFC","DFD","MRK","PGV"]
let noBack: Set = ["CAR","IME","UND","CVL","NOT","VER"], noText: Set = ["CBK","EBK","PGV"], noFx: Set = ["TXT","RUL","CAR","IME","CBK","UND","CVL","NOT","EBK","PGV"]
out("默认 C[TAB]=\(sec.string("C[TAB]") ?? "nil") nInts=\(sec.string("nInts") ?? "nil")")
// 用意：折り返し 60 桁、縦線 30 桁、正規表現キーワード、変更行、ブックマーク、差分
var ints = (sec.string("nInts") ?? "").split(separator: ",").map(String.init); out("项数 \(ints.count)")
_ = sec.set("nVertLineIdx1", "30"); apply()
do { let s = TypeSettingsWindowController(typeIndex: d.editor.typeIndex, page: 4)!, g = s.page(4), pop = g.control("IDC_COMBO_REGEX_COLOR") as! NSPopUpButton
    TypeSettingsPages.showMessage = { out("设定：\($0)") }; CommonSettingsPages.confirm = { _ in true }
    for (i, ch) in "abcdefghij".enumerated() { g.setText("IDC_EDIT_REGEX", "/zebra\(ch)/k"); pop.selectItem(withTag: EditorCore.colorItems.first { $0.key == "C[RK\(i == 9 ? "A" : "\(i + 1)")]" }!.index); g.onButton?("IDC_BUTTON_REGEX_ADD") }
    out("正则关键字 \(g.list("IDC_LIST_REGEX")!.rows.map { $0.joined(separator: "=") })"); let b = g.control("IDC_CHECK_REGEX") as! NSButton; if b.state == .off { b.performClick(nil) }; s.ok(nil); w.level = under; w.alphaValue = 1; spin(0.1) }
_ = v.document.setWrap(.settingWidth, columns: 60); v.contentDidChange(); spin(0.1)
v.setCaret(EditorPosition(line: 11, column: 0)); v.insertText("X", replacementRange: NSRange(location: NSNotFound, length: 0))
v.setCaret(EditorPosition(line: 12, column: 0)); CommandTable.perform(30970, from: v)
let other = v.document.text.replacingOccurrences(of: "diff changed line", with: "diff CHANGED").replacingOccurrences(of: "diff only here\n", with: "").replacingOccurrences(of: "last", with: "deleted here\nlast")
v.viewDiff(other, flags: 0)
v.setCaret(EditorPosition(line: 0, column: 0)); _ = JSMacroRunner(view: v, source: "Editor.SearchNext('alpha beta gamma delta epsilon', 1);", path: "").run()
v.setCaret(EditorPosition(line: 1, column: 4)); v.scroll(.zero); spin(0.2)
func set(_ n: String, disp: Bool = true, text: String = "123456", back: String = "FEDCBA", bold: Bool = false, under: Bool = false) { _ = sec.set("C[\(n)]", "\(disp ? 1 : 0),\(bold ? 1 : 0),\(text),\(back),\(under ? 1 : 0)") }
func diff(_ a: Shot, _ b: Shot) -> Int { guard a.W == b.W, a.H == b.H else { return -1 }; var n = 0; for i in 0..<a.p.count where a.p[i] != b.p[i] { let p = a.p[i], q = b.p[i]; if max(abs(Int(p & 255) - Int(q & 255)), abs(Int(p >> 8 & 255) - Int(q >> 8 & 255)), abs(Int(p >> 16 & 255) - Int(q >> 16 & 255))) > 16 { n += 1 } }; return n }
save(settled()!, "col-base")
let only = ProcessInfo.processInfo.environment["ITEMS"].map { Set($0.split(separator: ",").map(String.init)) }
for n in names where only == nil || only!.contains(n) { autoreleasepool {
    let old = sec.string("C[\(n)]") ?? ""; var extra: [(String, String)] = []
    // 強調キーワード 2〜10：HTML の組を割り当てる
    if n.hasPrefix("KW"), n != "KW1" { let k = n == "KWA" ? 10 : Int(n.dropFirst(2))!; if k == 2 { extra.append(("nInts", sec.string("nInts")!)); var i = ints; i[5] = "1"; _ = sec.set("nInts", i.joined(separator: ",")) } else { extra.append(("nKeywordSelect\(k)", sec.string("nKeywordSelect\(k)") ?? "-1")); _ = sec.set("nKeywordSelect\(k)", "1") } }
    if n == "SEL" { v.setSelection(from: EditorPosition(line: 0, column: 4), to: EditorPosition(line: 1, column: 4)) }
    set(n, disp: false); apply(); let off = settled()
    set(n); apply(); let base = settled()
    set(n, text: "2040F0"); apply(); let tx = settled()
    set(n, back: "40F020"); apply(); let bk = settled()
    set(n, bold: true); apply(); let bo = settled()
    set(n, under: true); apply(); let un = settled()
    if let off, let base, let tx, let bk, let bo, let un {
        let r = [diff(off, base), diff(base, tx), diff(base, bk), diff(base, bo), diff(base, un)]
        let forced = n == "TXT" || n == "CAR"
        let need = [!forced, !noText.contains(n), !noBack.contains(n), !noFx.contains(n), !noFx.contains(n)]
        let bad = zip(r, need).contains { $1 && $0 == 0 }
        out("\(bad ? "NG" : "OK") \(n)：表示 \(r[0]) 文字色 \(need[1] ? "\(r[1])" : "(\(r[1]))") 背景色 \(need[2] ? "\(r[2])" : "(\(r[2]))") 太字 \(need[3] ? "\(r[3])" : "(\(r[3]))") 下線 \(need[4] ? "\(r[4])" : "(\(r[4]))")")
        save(base, "col-\(n)")
    } else { out("?? \(n) 画面一直在动") }
    _ = sec.set("C[\(n)]", old); for (k, s) in extra { _ = sec.set(k, s) }; if n == "SEL" { v.setCaret(EditorPosition(line: 1, column: 4)) }; apply()
} }
finishHost()
