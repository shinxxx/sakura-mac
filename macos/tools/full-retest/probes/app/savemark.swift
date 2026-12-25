// savemark：保存したあとの行番号（変更した行は太字）と、インクリメンタルサーチのあとのルーラーのキャレットの印が、全部描き直した画面と同じか（S214・S282）
// 違ったときは、どの行の行番号が古いままかを書く。図は一時フォルダーの savemark-N-a（そのまま）・-b（描き直し）
import AppKit
import EditorBridge
import Darwin
startHost(); LaunchOptions.registerDefaults(); EditorTextView.selectImeTarget = { _ in }; EditorTextView.caretBlinks = { _ in false }
_ = SakuraDocumentController(); LastWindowCheck.terminate = { }
let under = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) - 8), tmp = FileManager.default.temporaryDirectory
let none = NSRange(location: NSNotFound, length: 0); var n = 0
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
func run(_ name: String, split: Int = 0, _ act: (SakuraDocument, EditorTextView, (String, () -> Void) -> Void) -> Void) { autoreleasepool {
    let file = tmp.appendingPathComponent("savemark-\(getpid()).txt"); try! Data((1...60).map { "line \($0) int main 漢字" }.joined(separator: "\n").utf8).write(to: file)
    let d = try! SakuraDocument(contentsOf: file, ofType: "public.plain-text"); NSDocumentController.shared.addDocument(d); d.makeWindowControllers(); d.showWindows()
    let c = d.editorWindowController!, v = c.textView, w = v.window!; w.level = under; w.alphaValue = 1; w.setFrame(NSRect(x: 60, y: 200, width: 760, height: 620), display: true); spin(0.4); w.level = under; w.alphaValue = 1
    if split != 0 { c.toggleSplit(split); spin(0.2) }
    func check(_ what: String, _ op: () -> Void) {
        op(); guard let a = settled(w) else { out("？ \(name)：\(what)：動き続けている"); return }
        redraw(w.contentView!); guard let b = settled(w), a.W == b.W, a.H == b.H else { out("？ \(name)：\(what)：比べられない"); return }
        let s = CGFloat(a.W) / w.frame.width, mask = scrollers(w.contentView!, w); var ys = Set<Int>(), xs = Set<Int>(), count = 0
        for y in 0..<a.H { for x in 0..<a.W where a.p[y * a.W + x] != b.p[y * a.W + x] {
            let p = a.p[y * a.W + x], q = b.p[y * a.W + x], far = max(abs(Int(p & 255) - Int(q & 255)), abs(Int(p >> 8 & 255) - Int(q >> 8 & 255)), abs(Int(p >> 16 & 255) - Int(q >> 16 & 255))); let pt = NSPoint(x: CGFloat(x) / s, y: CGFloat(y) / s)
            if far <= 24 || mask.contains(where: { $0.contains(pt) }) { continue }; count += 1; ys.insert(Int(pt.y)); xs.insert(Int(pt.x))
        } }
        if count < 6 { out("OK \(name)：\(what)"); return }
        var lines: [String] = []
        for p in c.panes { let r = p.visibleRect; for k in 0..<200 { let y = r.minY + CGFloat(k) * p.lineHeight; if y >= r.maxY { break }; let top = w.frame.height - p.convert(NSPoint(x: 0, y: y), to: nil).y; if ys.contains(where: { CGFloat($0) >= top + 2 && CGFloat($0) < top + p.lineHeight - 2 }) { lines.append("\(c.panes.firstIndex { $0 === p }!)-\(Int(y / p.lineHeight) + 1)") } } }
        save(a, "savemark-\(n)-a"); save(b, "savemark-\(n)-b"); out("NG \(name)：\(what)：違う点 \(count) x \(xs.min()!)〜\(xs.max()!) y \(ys.min()!)〜\(ys.max()!) 行（窓格-行）\(lines.joined(separator: " ")) 図 \(n)"); n += 1
    }
    act(d, v, check); d.editor.setUnmodified(); w.close(); d.close(); spin(0.05)
} }
func write(_ d: SakuraDocument) { var done = false; d.save(to: d.fileURL!, ofType: "public.plain-text", for: .saveOperation) { _ in done = true }; let t = Date(); while !done && Date().timeIntervalSince(t) < 5 { spin(0.01) } }
func change(_ v: EditorTextView, _ lines: [Int]) { for l in lines { v.setCaret(EditorPosition(line: l - 1, column: 0)); v.insertText("x", replacementRange: none) } }
run("2・5・9 行目を直して、カーソルは 9 行目") { d, v, check in check("打った") { change(v, [2, 5, 9]) }; check("保存") { write(d) }; check("↓") { v.moveDown(nil) }; check("元に戻す") { _ = v.undoCommand(nil) } }
run("2・5・9 行目を直して、カーソルは 1 行目") { d, v, check in check("打った") { change(v, [2, 5, 9]); v.setCaret(EditorPosition(line: 0, column: 0)) }; check("保存") { write(d) } }
run("⌘A で全部を大文字に") { d, v, check in check("変換") { v.selectAll(nil); CommandTable.perform(30801, from: v) }; check("保存") { write(d) } }
for (name, kind) in [("上下に分割", 31310), ("左右に分割", 31311), ("4 分割", 31312)] { run(name, split: kind) { d, v, check in check("打った") { change(v, [2, 5, 9]) }; check("保存") { write(d) } } }
run("スクロールしてから保存") { d, v, check in check("打った") { change(v, [2, 5, 9, 35, 38, 41]); v.setCaret(EditorPosition(line: 0, column: 0)) }; check("スクロール") { if let cg = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: -400, wheel2: 0, wheel3: 0), let e = NSEvent(cgEvent: cg) { v.scrollWheel(with: e) } }; check("保存") { write(d) } }
for mode in [30981, 30982, 30983, 30984] { run("インクリメンタルサーチ \(mode)") { d, v, check in
    v.setCaret(EditorPosition(line: 3, column: 6)); check("始め") { CommandTable.perform(mode, from: v) }
    for s in ["m", "a", "z"] { check("「\(s)」") { v.insertText(s, replacementRange: none) } }
    check("変換中「か」") { v.setMarkedText("か", selectedRange: NSRange(location: 1, length: 0), replacementRange: none) }; check("確定「か」") { v.insertText("か", replacementRange: none) }
    check("変換中「漢字」") { v.setMarkedText("漢字", selectedRange: NSRange(location: 2, length: 0), replacementRange: none) }; check("変換をやめる") { v.setMarkedText("", selectedRange: NSRange(location: 0, length: 0), replacementRange: none) }
    check("Backspace") { v.deleteBackward(nil) }; check("Backspace") { v.deleteBackward(nil) }; check("次") { CommandTable.perform(mode, from: v) }; check("Esc") { v.cancelOperation(nil) }
} }
run("ふつうの入力") { d, v, check in
    v.setCaret(EditorPosition(line: 3, column: 6)); check("変換中「か」") { v.setMarkedText("か", selectedRange: NSRange(location: 1, length: 0), replacementRange: none) }; check("確定「か」") { v.insertText("か", replacementRange: none) }
    check("変換中「漢字」") { v.setMarkedText("漢字", selectedRange: NSRange(location: 2, length: 0), replacementRange: none) }; check("変換をやめる") { v.setMarkedText("", selectedRange: NSRange(location: 0, length: 0), replacementRange: none) }
}
finishHost()
