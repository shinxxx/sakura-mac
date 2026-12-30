import AppKit
import EditorBridge
import Darwin
// 設定を変えたとき、前から開いているウィンドウと、変えた後で開き直したウィンドウの画面が同じかを、設定の項目ごとに比べる
startHost(); LaunchOptions.registerDefaults()
EditorTextView.messageHandler = { t in out("消息 \(t ?? "beep")") }
EditorTextView.caretBlinks = { _ in false }
EditorTextView.selectImeTarget = { _ in }  // 本物の入力ソースを切り替えない
CommonSettingsPages.confirm = { _ in true }; CommonSettingsPages.inform = { _ in }; TypeSettingsPages.showMessage = { out("   设定的提示：\($0.prefix(80))") }
_ = SakuraDocumentController()
EditorWindowController.barRefreshKindOverride = { _ in .now }	// 窓口はデスクトップの下にあるので「見えない窓口」とされ、バーの更新が見えるまで後回しになる（第 9 次で 2 件の誤報）
let env = ProcessInfo.processInfo.environment, only = env["PAGES"].map { Set($0.split(separator: ",").compactMap { Int($0) }) }, tag = env["TAG"] ?? "nw"
let under = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) - 8)
_ = EditorCore.setCommonSettings(["bDispMiniMap": "1", "bDispTabWnd": env["TABS"] ?? "0"], section: "Common")
let f = FileManager.default.temporaryDirectory.appendingPathComponent("probe8-nw.c")
let sample = "#include <a.h>\n" + (1...9).map { n in "int f\(n)(void)\n{\n\tconst char *s = \"文字列 \(n)\";　/* 全角　空白 */\n    if ((a[\(n)] == 0x1F) && b) { return \(n); }   // http://example.invalid/\(n) long long long comment to be wrapped somewhere, and some more words after it, up to the end\n}\n\n" }.joined()
try! Data(sample.utf8).write(to: f)
var c: EditorWindowController!, d: SakuraDocument!
func open() { d = try! SakuraDocument(contentsOf: f, ofType: "public.c-source"); NSDocumentController.shared.addDocument(d); d.makeWindowControllers(); d.showWindows(); c = d.editorWindowController!; let w = c.window!; w.level = under; w.alphaValue = 1; TabGroup.windowBecameKey(c); w.setFrame(NSRect(x: 60, y: 200, width: 900, height: 620), display: true); c.textView.setCaret(EditorPosition(line: 9, column: 6)); spin(0.15); w.level = under; w.alphaValue = 1 }
func reopen() { let old = d!; old.updateChangeCount(.changeCleared); open(); old.close(); spin(0.05); TabGroup.windowBecameKey(c); c.window!.level = under; c.window!.alphaValue = 1 }
open(); TabGroup.settingsChanged()
typealias Capture = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
let capture = unsafeBitCast(dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage")!, to: Capture.self)
struct Shot { var p: [UInt32]; var W, H: Int }
func shot() -> Shot? {
    guard let i = capture(.null, 8, UInt32(c.window!.windowNumber), 1 | 8)?.takeRetainedValue(), i.width > 1 else { return nil }
    var p = [UInt32](repeating: 0, count: i.width * i.height)
    p.withUnsafeMutableBytes { CGContext(data: $0.baseAddress, width: i.width, height: i.height, bitsPerComponent: 8, bytesPerRow: i.width * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.draw(i, in: CGRect(x: 0, y: 0, width: i.width, height: i.height)) }
    return Shot(p: p, W: i.width, H: i.height)
}
func settled() -> Shot? { var last: Shot?; for _ in 0..<30 { c.window!.displayIfNeeded(); CATransaction.flush(); spin(0.03); let n = shot(); if let a = last, let b = n, a.W == b.W, a.H == b.H, a.p == b.p { return b }; last = n }; return nil }
func save(_ s: Shot, _ name: String) { var p = s.p; p.withUnsafeMutableBytes { let i = CGContext(data: $0.baseAddress, width: s.W, height: s.H, bitsPerComponent: 8, bytesPerRow: s.W * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.makeImage()!; let dir = FileManager.default.temporaryDirectory.appendingPathComponent("probe8-shots"); try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true); try? NSBitmapImageRep(cgImage: i).representation(using: .png, properties: [:])!.write(to: dir.appendingPathComponent(name + ".png")) } }
func redraw(_ x: NSView) { x.needsDisplay = true; x.subviews.forEach(redraw) }
func scrollers(_ x: NSView) -> [NSRect] { (x is NSScroller ? [{ let r = x.convert(x.bounds, to: nil); return NSRect(x: r.minX, y: c.window!.frame.height - r.maxY, width: r.width, height: r.height) }()] : []) + x.subviews.flatMap(scrollers) }

var n = 0, same = 0
func sheet(_ type: Bool, _ page: Int) -> PropSheetWindowController { let s: PropSheetWindowController = type ? TypeSettingsWindowController(typeIndex: d.editor.typeIndex, page: 0)! : CommonSettingsWindowController(store: CoreCommonSettingsStore(), page: 0)!; s.showPage(page); return s }
func compare(_ name: String) {
    c.textView.scroll(.zero); guard let a = settled() else { out("\(name)：一直在动"); return }
    let sizeA = c.window!.frame; reopen(); c.textView.scroll(.zero); guard let b = settled() else { out("\(name)：新窗口一直在动"); return }
    if a.W != b.W || a.H != b.H { out("NG \(name)：大小 \(a.W)×\(a.H) → \(b.W)×\(b.H) \(sizeA)"); n += 1; return }
    let w = c.window!, k = CGFloat(a.W) / w.frame.width, mask = scrollers(w.contentView!), titleH = w.frame.height - w.contentLayoutRect.height; var by: [String: (Int, NSRect)] = [:]
    for y in 0..<a.H { let py = CGFloat(y) / k; if py < titleH { continue }; for x in 0..<a.W where a.p[y * a.W + x] != b.p[y * a.W + x] {
        let p = a.p[y * a.W + x], q = b.p[y * a.W + x]; let far = max(abs(Int(p & 255) - Int(q & 255)), abs(Int(p >> 8 & 255) - Int(q >> 8 & 255)), abs(Int(p >> 16 & 255) - Int(q >> 16 & 255)))
        let pt = NSPoint(x: CGFloat(x) / k, y: py); if far <= 24 || mask.contains(where: { $0.contains(pt) }) { continue }
        let view = w.contentView!.superview!.hitTest(NSPoint(x: pt.x, y: w.frame.height - pt.y)), key = view.map { "\(type(of: $0))" } ?? "?"
        let old = by[key]; let r = NSRect(x: pt.x, y: pt.y, width: 0.5, height: 0.5); by[key] = ((old?.0 ?? 0) + 1, old.map { $0.1.union(r) } ?? r)
    } }
    let bad = by.filter { $0.key == "NSTextField" || $0.key == "ToolbarButton" ? false : $0.value.0 > ($0.key == "MiniMapView" ? 9000 : 20) }; if bad.isEmpty { same += 1; return }
    out("NG \(name)：" + bad.map { "\($0.key) \($0.value.0) 点 (\(Int($0.value.1.minX)),\(Int($0.value.1.minY)) \(Int($0.value.1.width))×\(Int($0.value.1.height)))" }.joined(separator: " ") + " 图 \(tag)-\(n)"); save(a, "\(tag)-\(n)-a"); save(b, "\(tag)-\(n)-b"); n += 1
}
compare("开始（什么都没改）"); compare("开始（再一次）")
for type in [true, false] {
    let first = sheet(type, 0), count = first.pageCount; first.cancel(nil)
    for p in 0..<count where only == nil || only!.contains(type ? 100 + p : p) {
        let s0 = sheet(type, p), pg0 = s0.page(p)
        let ids: [(String, String)] = pg0.definition.controls.compactMap { k in (["check", "radio", "combo", "popup", "dropdown", "edit"].contains(k.kind) && pg0.isEnabled(k.id) && pg0.isShown(k.id)) ? (k.id, k.kind) : nil }
        let radiosOn = pg0.definition.controls.filter { $0.kind == "radio" && (pg0.control($0.id) as? NSButton)?.state == .on }.map { $0.id }
        s0.cancel(nil); out("== \(type ? "タイプ別" : "共通") 第 \(p) 页：\(ids.count) 个")
        for (id, kind) in ids { autoreleasepool {
            if id.contains("DarkMode") || id.contains("LANGUAGE") { return }
            var old = -1, text = ""; let s = sheet(type, p), g = s.page(p); var skip = false
            if let b = g.control(id) as? NSPopUpButton { old = b.indexOfSelectedItem; if b.numberOfItems > 1 { b.selectItem(at: (old + 1) % b.numberOfItems); _ = b.sendAction(b.action, to: b.target) } else { skip = true } }
            else if kind == "edit" { text = g.text(id); guard let v = Int(text) else { s.cancel(nil); return }; g.setText(id, "\(v + 3)"); g.onChange?(id) }
            else if let b = g.control(id) as? NSButton { b.performClick(nil) } else { skip = true }
            if skip { s.cancel(nil); return }
            s.ok(nil); spin(0.05); c.window!.level = under; c.window!.alphaValue = 1
            compare("\(type ? "タイプ別" : "共通") \(p) \(id)\(kind == "edit" ? " \(text)→+3" : "")")
            let r = sheet(type, p), h = r.page(p)
            if let b = h.control(id) as? NSPopUpButton { if old >= 0 { b.selectItem(at: old); _ = b.sendAction(b.action, to: b.target) } } else if kind == "edit" { h.setText(id, text); h.onChange?(id) } else if kind == "radio" { for x in radiosOn { (h.control(x) as? NSButton)?.performClick(nil) } } else if let b = h.control(id) as? NSButton { b.performClick(nil) }
            r.ok(nil); spin(0.05); c.window!.level = under; c.window!.alphaValue = 1
        } }
        compare("（第 \(p) 页全部复原以后）")
    }
}
out("不一样 \(n) 处，一样 \(same)"); finishHost()
