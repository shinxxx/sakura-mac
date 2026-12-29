// kanaforms：漢字の字形（中国・台湾・日本の書き方）は「描くところに仮名があるか」で決まる（EditorTextView.textLanguage）。
// 横にスクロール・窓口を広げる・打つなどで一部だけ描き直したあとの画面が、全部描き直した画面と同じか（S383）。
// macOS の優先言語が中国語のときだけ違いが出る（日本語のときは仮名がなくても日本の字形）
// kanaforms [zh-Hans|zh-Hant|ja]   違った絵は一時フォルダーの kanaforms-N-a（そのまま）・-b（描き直し）
import AppKit
import EditorBridge
import Darwin
startHost(); LaunchOptions.registerDefaults(); EditorTextView.selectImeTarget = { _ in }; EditorTextView.caretBlinks = { _ in false }
_ = SakuraDocumentController(); LastWindowCheck.terminate = { }
print("仮名のない行の字形：\(EditorTextView.defaultTextLanguage)、フォント：\(EditorTextView.fontName) \(EditorTextView.fontSize)")
let under = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) - 8), tmp = FileManager.default.temporaryDirectory
let kanji = "直角空海骨令刃戸社神視福羽雪青", none = NSRange(location: NSNotFound, length: 0)
// 0：仮名は始めだけ、1：仮名は終わりだけ、2：真ん中だけ、3：仮名なし、4：どこにも仮名
let rows = ["これは日本語の文章です。" + String(repeating: kanji, count: 8), String(repeating: kanji, count: 8) + "です。", String(repeating: kanji, count: 4) + "と" + String(repeating: kanji, count: 4),
            String(repeating: kanji, count: 8), String(repeating: "直角の空と海、", count: 18)]
let file = tmp.appendingPathComponent("kanaforms-\(getpid()).txt")
try! Data((0..<60).map { rows[$0 % rows.count] }.joined(separator: "\n").utf8).write(to: file)
Ini.type(1).set("nTextWrapMethod", "0")
typealias Capture = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
let capture = unsafeBitCast(dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage")!, to: Capture.self)
struct Shot { var p: [UInt32]; var W, H: Int }
func shot(_ w: NSWindow) -> Shot? {
    guard let i = capture(.null, 8, UInt32(w.windowNumber), 1 | 8)?.takeRetainedValue(), i.width > 1 else { return nil }
    var p = [UInt32](repeating: 0, count: i.width * i.height)
    p.withUnsafeMutableBytes { CGContext(data: $0.baseAddress, width: i.width, height: i.height, bitsPerComponent: 8, bytesPerRow: i.width * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.draw(i, in: CGRect(x: 0, y: 0, width: i.width, height: i.height)) }
    return Shot(p: p, W: i.width, H: i.height)
}
func settled(_ w: NSWindow) -> Shot? { var last: Shot?; for _ in 0..<30 { w.displayIfNeeded(); CATransaction.flush(); spin(0.03); let n = shot(w); if let a = last, let b = n, a.W == b.W, a.H == b.H, a.p == b.p { return b }; last = n }; return nil }
func save(_ s: Shot, _ name: String) { var p = s.p; p.withUnsafeMutableBytes { let i = CGContext(data: $0.baseAddress, width: s.W, height: s.H, bitsPerComponent: 8, bytesPerRow: s.W * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.makeImage()!; try? NSBitmapImageRep(cgImage: i).representation(using: .png, properties: [:])!.write(to: tmp.appendingPathComponent(name + ".png")) } }
func redraw(_ x: NSView) { x.needsDisplay = true; x.subviews.forEach(redraw) }
func scrollers(_ x: NSView, _ w: NSWindow) -> [NSRect] { (x is NSScroller ? [{ let r = x.convert(x.bounds, to: nil); return NSRect(x: r.minX, y: w.frame.height - r.maxY, width: r.width, height: r.height) }()] : []) + x.subviews.flatMap { scrollers($0, w) } }
let d = try! SakuraDocument(contentsOf: file, ofType: "public.plain-text"); NSDocumentController.shared.addDocument(d); d.makeWindowControllers(); d.showWindows()
let c = d.editorWindowController!, v = c.textView, w = v.window!
func frame(_ width: CGFloat) { w.setFrame(NSRect(x: 60, y: 200, width: width, height: 420), display: true) }
w.level = under; w.alphaValue = 1; frame(520); spin(0.4); w.level = under; w.alphaValue = 1
var n = 0, ng = 0, ok = 0
func check(_ name: String, _ act: () -> Void) {
    act(); guard let a = settled(w) else { out("？ \(name)：動き続けている"); return }
    redraw(w.contentView!); guard let b = settled(w), a.W == b.W, a.H == b.H else { out("？ \(name)：比べられない"); return }
    let s = CGFloat(a.W) / w.frame.width, mask = scrollers(w.contentView!, w); var count = 0, box = NSRect.null, perRow: [Int: Int] = [:]
    let top = w.frame.height - v.convert(NSPoint(x: 0, y: v.visibleRect.minY), to: nil).y
    for y in 0..<a.H { for x in 0..<a.W where a.p[y * a.W + x] != b.p[y * a.W + x] {
        let p = a.p[y * a.W + x], q = b.p[y * a.W + x], far = max(abs(Int(p & 255) - Int(q & 255)), abs(Int(p >> 8 & 255) - Int(q >> 8 & 255)), abs(Int(p >> 16 & 255) - Int(q >> 16 & 255))); let pt = NSPoint(x: CGFloat(x) / s, y: CGFloat(y) / s)
        if far <= 24 || mask.contains(where: { $0.contains(pt) }) { continue }; count += 1; box = box.union(NSRect(x: pt.x, y: pt.y, width: 0.5, height: 0.5)); perRow[v.rowIndex(atY: v.visibleRect.minY + pt.y - top), default: 0] += 1
    } }
    if count <= 30 { ok += 1; print("OK \(name)"); return }
    ng += 1; save(a, "kanaforms-\(n)-a"); save(b, "kanaforms-\(n)-b")
    out("NG \(name)：違う点 \(count)（\(Int(box.minX)),\(Int(box.minY)) \(Int(box.width))×\(Int(box.height))）違う行 \(perRow.filter { $0.value > 10 }.keys.sorted().prefix(12).map { "\($0 + 1)" }.joined(separator: ",")) 図 \(n)"); n += 1
}
func wheel(_ x: Int32, _ y: Int32) { if let cg = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: y, wheel2: x, wheel3: 0), let e = NSEvent(cgEvent: cg) { v.scrollWheel(with: e) } }
/// トラックパッドのスクロール（始まり・途中・終わりの印つき）
func swipe(_ x: Int32, _ y: Int32, _ steps: Int) {
    for k in 0...steps {
        guard let cg = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: k == steps ? 0 : y, wheel2: k == steps ? 0 : x, wheel3: 0) else { continue }
        cg.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1); cg.setIntegerValueField(CGEventField(rawValue: 99)!, value: k == 0 ? 1 : k == steps ? 4 : 2)
        if let e = NSEvent(cgEvent: cg) { DispatchQueue.main.asyncAfter(deadline: .now() + Double(k) * 0.016) { v.scrollWheel(with: e) } }
    }
    spin(Double(steps) * 0.016 + 0.4)
}
func home() { v.scroll(.zero); redraw(w.contentView!); w.displayIfNeeded(); spin(0.5) }
check("開いただけ") { }
check("窓口を広げる（520 → 900）") { frame(900) }
frame(520); home()
check("少しずつ広げる") { for k in 0..<19 { frame(520 + CGFloat(k) * 20); w.displayIfNeeded(); spin(0.02) } }
frame(520); home()
for step in 1...4 { check("トラックパッドで右 \(step)") { swipe(-12, 0, 14) }; spin(0.4) }
for step in 1...3 { check("ホイールで右 \(step)") { wheel(-150, 0) }; spin(0.4) }
check("ホイールで左") { wheel(260, 0) }
home(); check("行の終わりへ（⌘→）") { v.setCaret(EditorPosition(line: 1, column: 0)); v.moveToEndOfLine(nil) }
home(); check("→ を 90 回") { v.setCaret(EditorPosition(line: 1, column: 0)); for _ in 0..<90 { v.moveRight(nil); w.displayIfNeeded() } }
home(); check("仮名のない行に「の」を打つ") { v.setCaret(EditorPosition(line: 3, column: 10)); v.insertText("の", replacementRange: none) }
check("その「の」を消す") { v.deleteBackward(nil) }
home(); check("仮名のない行の、見えていない所に「の」を打って戻る") { v.setCaret(EditorPosition(line: 3, column: 100)); v.insertText("の", replacementRange: none); v.moveToBeginningOfLine(nil) }
print("\n=== OK \(ok)　違う \(ng)")
d.editor.setUnmodified(); w.close(); d.close(); finishHost()
