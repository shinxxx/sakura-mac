// bgscroll：背景画像があるとき、スクロール・編集・窓口の大きさを変えたあとの画面が、全部描き直した画面と同じか。
// 位置 9 種 × 繰り返し × 「スクロールに合わせて動かす」の組み合わせ。違った絵は一時フォルダーの bgscroll-N-a（そのまま）・-b（描き直し）
// bgscroll [位置,…] [flags,…]   flags は 繰返X・繰返Y・動かすX・動かすY を並べた 4 桁（例 0011 が初期値）
// bgscroll guides [線の名前の始め]   背景画像の代わりに、ノート線・指定桁縦線・折り返し桁縦線（窓口より右にあるとき）を横にスクロールして比べる（S283）
// 環境変数 ROWS（行数。初期値 300）・WIDE（長い行の桁数。初期値 330）・COLUMN（縦線の桁。初期値 150）。文書の幅が窓口より少しだけ広いとき、macOS は見えていない右の端も先に描く
import AppKit
import EditorBridge
import Darwin
startHost(); LaunchOptions.registerDefaults(); EditorTextView.selectImeTarget = { _ in }; EditorTextView.caretBlinks = { _ in false }
_ = SakuraDocumentController(); LastWindowCheck.terminate = { }
let env = { (k: String, d: Int) in Int(ProcessInfo.processInfo.environment[k] ?? "") ?? d }, column = env("COLUMN", 150)
let args = CommandLine.arguments, guides = args.count > 1 && args[1] == "guides"
/// 線の設定（nInts の 2 番目は折り返し桁数）
let ints = (Ini.type(1).string("nInts") ?? "").split(separator: ",").map(String.init)
func columns(_ n: Int) -> String { var v = ints; if v.count > 1 { v[1] = "\(n)" }; return v.joined(separator: ",") }
let off = ["C[NOT]": "0,0,ff00ff,f0fbff,0", "C[VER]": "0,0,ff0000,f0fbff,0", "C[RAP]": "0,0,0000ff,f0fbff,0", "nVertLineIdx1": "0", "nTextWrapMethod": "0"]
let lines: [(String, [String: String])] = [("初期値", [:]), ("ノート線", off.merging(["C[NOT]": "1,0,ff00ff,f0fbff,0"]) { $1 }), ("指定桁縦線 \(column)", off.merging(["C[VER]": "1,0,ff0000,f0fbff,0", "nVertLineIdx1": "\(column)"]) { $1 }),
    ("折り返し桁縦線 \(column)", off.merging(["C[RAP]": "1,0,0000ff,f0fbff,0", "nTextWrapMethod": "1", "nInts": columns(column)]) { $1 })]
let places = guides ? lines.map(\.0).filter { args.count < 3 || $0.hasPrefix(args[2]) } : (args.count > 1 ? args[1] : "0,3,4").split(separator: ",").map(String.init), flags = guides ? [""] : (args.count > 2 ? args[2] : "0011,0000,0010,0001,1100,1111").split(separator: ",").map(String.init)
if guides { print("初期値：C[NOT]=\(Ini.type(1).string("C[NOT]") ?? "なし") C[VER]=\(Ini.type(1).string("C[VER]") ?? "なし") C[RAP]=\(Ini.type(1).string("C[RAP]") ?? "なし") 折り返し方法=\(Ini.type(1).string("nTextWrapMethod") ?? "なし") nInts=\(ints.joined(separator: ","))") }
let under = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) - 8), tmp = FileManager.default.temporaryDirectory
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 240, pixelsHigh: 180, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
NSGradient(starting: .systemPink, ending: .systemTeal)!.draw(in: NSRect(x: 0, y: 0, width: 240, height: 180), angle: 45); NSColor.black.setFill(); NSBezierPath(ovalIn: NSRect(x: 20, y: 20, width: 60, height: 60)).fill(); NSGraphicsContext.restoreGraphicsState()
let picture = tmp.appendingPathComponent("bgscroll-\(getpid()).png"); try! rep.representation(using: .png, properties: [:])!.write(to: picture)
let file = tmp.appendingPathComponent("bgscroll-\(getpid()).txt"); let rowsWanted = env("ROWS", 300), longWanted = env("WIDE", 330) / 11
try! Data((0..<rowsWanted).map { "\($0) 行目の文章です。" + String(repeating: "abc あいう ", count: $0 % 7 == 0 ? longWanted : 3) }.joined(separator: "\n").utf8).write(to: file)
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
var n = 0, ng = 0, ok = 0, blank = 0
for place in places { for f in flags { autoreleasepool {
    if guides { for (key, v) in lines.first(where: { $0.0 == place })!.1 { Ini.type(1).set(key, v) } } else {
        let k = Array(f).map { String($0) }; for (key, v) in ["bgImgPath": picture.path, "bgImgPos": place, "bgImgRepeartX": k[0], "bgImgRepeartY": k[1], "bgImgScrollX": k[2], "bgImgScrollY": k[3]] { Ini.type(1).set(key, v) }
    }
    let d = try! SakuraDocument(contentsOf: file, ofType: "public.plain-text"); NSDocumentController.shared.addDocument(d); d.makeWindowControllers(); d.showWindows()
    let c = d.editorWindowController!, v = c.textView, w = v.window!; w.level = under; w.alphaValue = 1; w.setFrame(NSRect(x: 60, y: 200, width: 760, height: 520), display: true); spin(0.4); w.level = under; w.alphaValue = 1
    func check(_ name: String, _ act: () -> Void) {
        act(); guard let a = settled(w) else { out("？ 位置\(place) \(f) \(name)：動き続けている"); return }
        redraw(w.contentView!); guard let b = settled(w), a.W == b.W, a.H == b.H else { out("？ 位置\(place) \(f) \(name)：比べられない"); return }
        if Set(a.p).count < 50 { blank += 1 }
        let s = CGFloat(a.W) / w.frame.width, mask = scrollers(w.contentView!, w); var count = 0, box = NSRect.null
        for y in 0..<a.H { for x in 0..<a.W where a.p[y * a.W + x] != b.p[y * a.W + x] {
            let p = a.p[y * a.W + x], q = b.p[y * a.W + x], far = max(abs(Int(p & 255) - Int(q & 255)), abs(Int(p >> 8 & 255) - Int(q >> 8 & 255)), abs(Int(p >> 16 & 255) - Int(q >> 16 & 255))); let pt = NSPoint(x: CGFloat(x) / s, y: CGFloat(y) / s)
            if far <= 24 || mask.contains(where: { $0.contains(pt) }) { continue }; count += 1; box = box.union(NSRect(x: pt.x, y: pt.y, width: 0.5, height: 0.5))
        } }
        if count <= 30 { ok += 1; return }
        ng += 1; if n < 40 { save(a, "bgscroll-\(n)-a"); save(b, "bgscroll-\(n)-b") }
        out("NG 位置\(place) \(f) \(name)：違う点 \(count)（\(Int(box.minX)),\(Int(box.minY)) \(Int(box.width))×\(Int(box.height))）図 \(n)"); n += 1
    }
    func wheel(_ x: Int32, _ y: Int32) { if let cg = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: y, wheel2: x, wheel3: 0), let e = NSEvent(cgEvent: cg) { v.scrollWheel(with: e) } }
    check("開いただけ") { }
    if guides {
        func sizes(_ name: String) { let p = v.preparedContentRect, q = v.visibleRect; print("  \(place) \(name)：見えている \(Int(q.minX))〜\(Int(q.maxX))・\(Int(q.minY))〜\(Int(q.maxY))、先に描いてある \(Int(p.minX))〜\(Int(p.maxX))・\(Int(p.minY))〜\(Int(p.maxY))") }
        /// トラックパッドのスクロール（始まり・途中・終わりの印つき）。App の待ち行列に入れて、普通の順番で処理させる
        func swipe(_ x: Int32, _ y: Int32, _ steps: Int) {
            for k in 0...steps {
                guard let cg = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: k == steps ? 0 : y, wheel2: k == steps ? 0 : x, wheel3: 0) else { continue }
                cg.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1); cg.setIntegerValueField(CGEventField(rawValue: 99)!, value: k == 0 ? 1 : k == steps ? 4 : 2)
                if let e = NSEvent(cgEvent: cg) { DispatchQueue.main.asyncAfter(deadline: .now() + Double(k) * 0.016) { v.scrollWheel(with: e) } }
            }
            spin(Double(steps) * 0.016 + 0.4)
        }
        sizes("はじめ"); for step in 1...3 { check("トラックパッドで右 \(step)") { swipe(-12, 0, 14) }; spin(0.8); sizes("右 \(step)") }
        check("トラックパッドで左") { swipe(12, 0, 14) }; spin(0.8); sizes("左"); check("トラックパッドで下") { swipe(0, -14, 14) }; spin(0.8); sizes("下"); check("下のあと右") { swipe(-12, 0, 14) }; spin(0.8); sizes("下のあと右")
        for step in 1...4 { spin(0.6); check("ホイールで右 \(step)") { wheel(-150, 0) } }
        spin(0.6); check("ホイールで左") { wheel(260, 0) }
        spin(0.6); check("右へ 1 ページ（コマンド）") { CommandTable.perform(30392, from: v) }
        spin(0.6); check("行の終わりへ") { v.setCaret(EditorPosition(line: 0, column: 0)); v.moveToEndOfLine(nil) }
        spin(0.6); check("行の始めへ") { v.moveToBeginningOfLine(nil) }
        spin(0.6); check("→ を 90 回") { for _ in 0..<90 { v.moveRight(nil); w.displayIfNeeded() } }
        spin(0.6); check("ホイールで下") { wheel(0, -300) }
        func home() { v.scroll(.zero); redraw(w.contentView!); w.displayIfNeeded(); spin(0.8) }
        home(); check("右へ動かしてから打つ") { swipe(-12, 0, 14); v.setCaret(EditorPosition(line: 1, column: 35)); v.insertText("x", replacementRange: NSRange(location: NSNotFound, length: 0)) }
        home(); check("右へ動かしてから窓口を大きく") { swipe(-12, 0, 14); w.setFrame(NSRect(x: 60, y: 200, width: 770, height: 530), display: true) }
        d.editor.setUnmodified(); w.close(); d.close(); return
    }
    check("ホイールで少し下") { wheel(0, -70) }
    check("ホイールで何度も下") { for _ in 0..<12 { wheel(0, -45); w.displayIfNeeded(); CATransaction.flush(); spin(0.01) } }
    check("ホイールで右") { wheel(-120, 0) }
    check("ホイールで上") { wheel(0, 200) }
    check("1 ページ下") { CommandTable.perform(30233, from: v) }
    check("カーソルで下へ 40 行") { for _ in 0..<40 { v.moveDown(nil); w.displayIfNeeded() } }
    check("打つ") { v.insertText("xあ", replacementRange: NSRange(location: NSNotFound, length: 0)) }
    check("改行 5 回") { for _ in 0..<5 { v.insertNewline(nil) } }
    check("元に戻す") { _ = v.undoCommand(nil) }
    check("窓口を小さく") { w.setFrame(NSRect(x: 60, y: 200, width: 560, height: 380), display: true) }
    check("窓口を大きく") { w.setFrame(NSRect(x: 60, y: 200, width: 800, height: 560), display: true) }
    check("上下左右に分割") { c.toggleSplit(31312) }
    check("分割してホイール") { wheel(0, -160) }
    d.editor.setUnmodified(); w.close(); d.close()
} } }
out("同じ \(ok)、違う \(ng)\(blank > 0 ? "（絵が撮れていない \(blank)）" : "")"); try? FileManager.default.removeItem(at: picture); try? FileManager.default.removeItem(at: file); finishHost()
