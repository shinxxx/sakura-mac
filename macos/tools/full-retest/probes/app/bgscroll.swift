// bgscroll：背景画像があるとき、スクロール・編集・窓口の大きさを変えたあとの画面が、全部描き直した画面と同じか。
// 位置 9 種 × 繰り返し × 「スクロールに合わせて動かす」の組み合わせ。違った絵は一時フォルダーの bgscroll-N-a（そのまま）・-b（描き直し）
// bgscroll [位置,…] [flags,…]   flags は 繰返X・繰返Y・動かすX・動かすY を並べた 4 桁（例 0011 が初期値）
// bgscroll guides [線の名前の始め]   背景画像の代わりに、ノート線・指定桁縦線・折り返し桁縦線（窓口より右にあるとき）を横にスクロールして比べる（S283）
// bgscroll short   文書が窓口より数行だけ長いとき、ホイールで動かすと見えてくる行にも背景画像があるか（第 9 次の S386）。wide は横（文書が窓口より数桁だけ広いとき）
// bgscroll back [操作の名前] [桁数,…]   右へスクロールして何かしたあと左へ戻ると、行の始めの字があるか（第 9 次の S388。背景画像なし）。LINES＝行数（初期値 60。窓口より少ないと起きる）。PLAIN=1 は short・wide を背景画像なしで
// 環境変数 ROWS（行数。初期値 300）・WIDE（長い行の桁数。初期値 330）・COLUMN（縦線の桁。初期値 150）。文書の幅が窓口より少しだけ広いとき、macOS は見えていない右の端も先に描く
import AppKit
import EditorBridge
import Darwin
setvbuf(stdout, nil, _IOLBF, 0); startHost(); LaunchOptions.registerDefaults(); EditorTextView.selectImeTarget = { _ in }; EditorTextView.caretBlinks = { _ in false }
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
if args.count > 1 && (args[1] == "short" || args[1] == "wide") {	// 文書が窓口より数行だけ長いとき（第 9 次の S386：macOS は見えていない行も先に描くので、そこに背景画像がなかった）
    for (key, v) in ["bgImgPath": env("PLAIN", 0) == 1 ? "" : picture.path, "bgImgPos": "0", "bgImgRepeartX": "1", "bgImgRepeartY": "1", "bgImgScrollX": "1", "bgImgScrollY": "1"] { Ini.type(1).set(key, v) }
    let none = NSRange(location: NSNotFound, length: 0), sideways = args[1] == "wide"; var bad = 0, all = 0, saved = 0
    for width in [500, 900, 1200] { for height in [350, 500, 800] { var cells: [String] = []
        for extra in sideways ? [1, 3, 6, 12, 25, 40, 120] : [1, 2, 3, 5, 8, 12, 40] { autoreleasepool {
            let src = tmp.appendingPathComponent("bgshort-\(getpid()).txt"); try! "x".write(to: src, atomically: true, encoding: .utf8)
            let d = try! SakuraDocument(contentsOf: src, ofType: "public.plain-text"); NSDocumentController.shared.addDocument(d); d.makeWindowControllers(); d.showWindows()
            let v = d.editorWindowController!.textView, w = v.window!; w.level = under; w.alphaValue = 1; w.setFrame(NSRect(x: 60, y: 60, width: width, height: height), display: true); spin(0.05)
            let rows = sideways ? 9 : Int(v.visibleRect.height / v.lineHeight) + extra - 1, wide = sideways ? Int(v.visibleRect.width / v.charWidth) + extra - 8 : 0
            v.insertText((0..<rows).map { "\($0) 行目の文章です" + ($0 == 3 ? String(repeating: "a", count: max(0, wide - 17)) : "") }.joined(separator: "\n"), replacementRange: none); w.level = under; w.alphaValue = 1; var marks = ""
            for down in [true, false] {
                let far = max(0, sideways ? v.frame.width - v.visibleRect.width : v.frame.height - v.visibleRect.height); v.setCaret(EditorPosition(line: rows / 2, column: 0)); v.scroll(sideways ? NSPoint(x: down ? 0 : far, y: 0) : NSPoint(x: 0, y: down ? 0 : far)); redraw(w.contentView!); _ = settled(w)
                if let cg = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: sideways ? 0 : Int32(down ? -min(far, 200) : min(far, 200)), wheel2: sideways ? Int32(down ? -min(far, 200) : min(far, 200)) : 0, wheel3: 0), let e = NSEvent(cgEvent: cg) { v.scrollWheel(with: e) }
                guard let a = settled(w) else { marks += "?"; continue }; if far > 20, abs((sideways ? v.visibleRect.minX : v.visibleRect.minY) - (down ? 0 : far)) < 1 { marks += "（動いていない）" }
                redraw(w.contentView!); guard let b = settled(w), a.W == b.W, a.H == b.H else { marks += "?"; continue }
                let s = CGFloat(a.W) / w.frame.width, mask = scrollers(w.contentView!, w); var count = 0; all += 1
                for y in 0..<a.H { for x in 0..<a.W where a.p[y * a.W + x] != b.p[y * a.W + x] {
                    let p = a.p[y * a.W + x], q = b.p[y * a.W + x], far = max(abs(Int(p & 255) - Int(q & 255)), abs(Int(p >> 8 & 255) - Int(q >> 8 & 255)), abs(Int(p >> 16 & 255) - Int(q >> 16 & 255))), pt = NSPoint(x: CGFloat(x) / s, y: CGFloat(y) / s)
                    if far > 24, !mask.contains(where: { $0.contains(pt) }) { count += 1 }
                } }
                marks += count > 30 ? "×" : "○"; if count > 30 { bad += 1; if saved < 4 { save(a, "bgshort-\(saved)-a"); save(b, "bgshort-\(saved)-b"); saved += 1 } }
            }
            cells.append("\(extra) \(sideways ? "桁" : "行")\(marks)"); d.editor.setUnmodified(); w.close(); d.close(); try? FileManager.default.removeItem(at: src)
        } }
        print("窓口 \(width)×\(height)、\(sideways ? "文書が広い桁数（右へ・左へ）" : "文書が長い行数（下へ・上へ）")：" + cells.joined(separator: "  "))
    } }
    out("\(bad == 0 ? "OK" : "NG") 比べた \(all)、違う \(bad)"); try? FileManager.default.removeItem(at: picture); try? FileManager.default.removeItem(at: file); finishHost()
}
if args.count > 1 && args[1] == "size" {	// 背景画像があるとき、分割・ピンチのあとで窓口の大きさを変えると、画像の位置も付いて変わるか（第 9 次の S393）。bgscroll size [位置,…] [動かすX動かすY]
    let where_ = (args.count > 2 ? args[2] : "0,2,3,4").split(separator: ",").map(String.init), move = Array(args.count > 3 ? args[3] : "00").map { String($0) }, short = env("ROWS", 14)
    let sizes = [(517, 582), (467, 538), (640, 420), (900, 700), (467, 538), (460, 538), (460, 520), (700, 520)]; var bad = 0, all = 0, saved = 0
    for place in where_ { for split in [0, 31310, 31312] { for zoom in [100, 218, 287] { autoreleasepool {
        for (key, v) in ["bgImgPath": picture.path, "bgImgPos": place, "bgImgRepeartX": "0", "bgImgRepeartY": "0", "bgImgScrollX": move[0], "bgImgScrollY": move[1]] { Ini.type(1).set(key, v) }
        let src = tmp.appendingPathComponent("bgsize-\(getpid()).txt"); try! (0..<short).map { "\($0) 行目の文章です" + ($0 == 3 ? String(repeating: "a", count: env("WIDE", 60)) : "") }.joined(separator: "\n").write(to: src, atomically: true, encoding: .utf8)
        let d = try! SakuraDocument(contentsOf: src, ofType: "public.plain-text"); NSDocumentController.shared.addDocument(d); d.makeWindowControllers(); d.showWindows()
        let c = d.editorWindowController!, v = c.textView, w = v.window!; w.level = under; w.alphaValue = 1; w.setFrame(NSRect(x: 60, y: 60, width: 640, height: 500), display: true); spin(0.05); w.level = under; w.alphaValue = 1
        if split != 0 { c.toggleSplit(split) }
        func pinch(_ to: Int) { let now = c.pinchZoom.zoom * 100; guard abs(now - CGFloat(to)) > 1 else { return }; c.pinch(in: v, by: CGFloat(to) / now - 1, phase: .began, at: NSPoint(x: 100, y: 200)); c.pinch(in: v, by: 0, phase: .ended, at: NSPoint(x: 100, y: 200)) }
        var marks = ""
        func check() {
            guard let a = settled(w) else { marks += "?"; return }; redraw(w.contentView!); guard let b = settled(w), a.W == b.W, a.H == b.H else { marks += "?"; return }
            let s = CGFloat(a.W) / w.frame.width, mask = scrollers(w.contentView!, w); var count = 0; all += 1
            for y in 0..<a.H { for x in 0..<a.W where a.p[y * a.W + x] != b.p[y * a.W + x] {
                let p = a.p[y * a.W + x], q = b.p[y * a.W + x], far = max(abs(Int(p & 255) - Int(q & 255)), abs(Int(p >> 8 & 255) - Int(q >> 8 & 255)), abs(Int(p >> 16 & 255) - Int(q >> 16 & 255))), pt = NSPoint(x: CGFloat(x) / s, y: CGFloat(y) / s)
                if far > 24, !mask.contains(where: { $0.contains(pt) }) { count += 1 }
            } }
            marks += count > 30 ? "×" : "○"; if count > 30 { bad += 1; if saved < 6 { save(a, "bgsize-\(saved)-a"); save(b, "bgsize-\(saved)-b"); marks += "図\(saved)"; saved += 1 } }
        }
        if zoom != 100 { pinch(287); pinch(zoom) }; check(); marks += " "
        for (k, z) in sizes.enumerated() { if k == 4 { v.scroll(NSPoint(x: 0, y: 500)) }; w.setFrame(NSRect(x: 60, y: 60, width: z.0, height: z.1), display: true); check() }
        print("位置 \(place) 分割 \(split) \(zoom) %：\(marks)"); d.editor.setUnmodified(); w.close(); d.close(); try? FileManager.default.removeItem(at: src)
    } } } }
    out("\(bad == 0 ? "OK" : "NG") 比べた \(all)、違う \(bad)"); try? FileManager.default.removeItem(at: picture); try? FileManager.default.removeItem(at: file); finishHost()
}
if args.count > 1 && args[1] == "back" {	// 右へスクロールして何かしたあと、左へ戻ると行の始めの字があるか（第 9 次の S388）。背景画像なし・初期値の設定
    try? FileManager.default.removeItem(at: picture); try? FileManager.default.removeItem(at: file)
    let none = NSRange(location: NSNotFound, length: 0), extras = [2, 4, 8, 16, 30, 60, 120]; var bad = 0, all = 0, saved = 0
    var trail: CGFloat = 0
    func wheel(_ v: EditorTextView, _ x: Int32, _ y: Int32) { if let cg = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: y, wheel2: x, wheel3: 0), let e = NSEvent(cgEvent: cg) { v.scrollWheel(with: e) }; _ = settled(v.window!); trail = max(trail, v.visibleRect.minX) }
    let ways: [(String, (EditorTextView) -> Void)] = [
        ("右へ→左へ", { v in wheel(v, -2000, 0); wheel(v, 2000, 0) }),
        ("右へ→下へ→左へ", { v in wheel(v, -2000, 0); for _ in 0..<6 { wheel(v, 0, -60) }; wheel(v, 2000, 0) }),
        ("下へ→右へ→上へ→左へ", { v in wheel(v, 0, -900); wheel(v, -2000, 0); wheel(v, 0, 900); wheel(v, 2000, 0) }),
        ("右へ→1 字打つ→左へ", { v in v.setCaret(EditorPosition(line: 5, column: 0)); v.moveToEndOfLine(nil); _ = settled(v.window!); v.insertText("x", replacementRange: none); _ = settled(v.window!); wheel(v, 2000, 0) }),
        ("End→1 字打つ→Home", { v in v.setCaret(EditorPosition(line: 3, column: 0)); v.moveToEndOfLine(nil); _ = settled(v.window!); v.insertText("x", replacementRange: none); _ = settled(v.window!); v.moveToBeginningOfLine(nil) }),
        ("End→改行→上へ", { v in v.setCaret(EditorPosition(line: 3, column: 0)); v.moveToEndOfLine(nil); _ = settled(v.window!); v.insertNewline(nil); _ = settled(v.window!); v.moveUp(nil) }),
        ("End→↓ 3 回→Home", { v in v.setCaret(EditorPosition(line: 3, column: 0)); v.moveToEndOfLine(nil); _ = settled(v.window!); for _ in 0..<3 { v.moveDown(nil); _ = settled(v.window!) }; v.moveToBeginningOfLine(nil) }),
        ("右へ→全部選ぶ→左へ", { v in wheel(v, -2000, 0); v.selectAll(nil); _ = settled(v.window!); wheel(v, 2000, 0) }),
        ("右へ→クリック→左へ", { v in wheel(v, -2000, 0); let r = Int(v.visibleRect.minY / v.lineHeight) + 4; v.setCaret(EditorPosition(line: r, column: 12)); _ = settled(v.window!); wheel(v, 2000, 0) }),
        ("右へ→窓口を少し大きく→左へ", { v in wheel(v, -2000, 0); let w = v.window!; w.setFrame(w.frame.insetBy(dx: 0, dy: -20), display: true); _ = settled(w); wheel(v, 2000, 0) }),
        ("右へ→元に戻す→左へ", { v in v.setCaret(EditorPosition(line: 6, column: 0)); v.insertText("x", replacementRange: none); wheel(v, -2000, 0); _ = v.undoCommand(nil); _ = settled(v.window!); wheel(v, 2000, 0) }),
        ("右へ→ピンチ→左へ", { v in wheel(v, -2000, 0); let c = v.window!.windowController as! EditorWindowController; c.pinch(in: v, by: 0.2, phase: .began, at: v.visibleRect.origin); c.pinch(in: v, by: 0, phase: .ended, at: v.visibleRect.origin); _ = settled(v.window!); wheel(v, 2000, 0) }),
    ]
    let only = args.count > 2 ? args[2] : "", chosen = ways.filter { only.isEmpty || $0.0 == only }, widths = args.count > 3 ? args[3].split(separator: ",").compactMap { Int($0) } : extras
    for (name, act) in chosen { var cells: [String] = []
        for extra in widths { autoreleasepool {
            let src = tmp.appendingPathComponent("bgback-\(getpid()).txt"); try! "x".write(to: src, atomically: true, encoding: .utf8)
            let d = try! SakuraDocument(contentsOf: src, ofType: "public.plain-text"); NSDocumentController.shared.addDocument(d); d.makeWindowControllers(); d.showWindows()
            let v = d.editorWindowController!.textView, w = v.window!; w.level = under; w.alphaValue = 1; w.setFrame(NSRect(x: 60, y: 60, width: 900, height: 500), display: true); spin(0.05)
            let wide = Int(v.visibleRect.width / v.charWidth) + extra - 8
            v.insertText((0..<env("LINES", 60)).map { "\($0 % 10) 行目の文章です" + ($0 % 7 == 3 ? String(repeating: "a", count: max(0, wide - 17)) : "") }.joined(separator: "\n"), replacementRange: none); w.level = under; w.alphaValue = 1
            v.setCaret(EditorPosition(line: 0, column: 0)); v.scroll(.zero); w.displayIfNeeded(); _ = settled(w)
            trail = 0; act(v); all += 1; var mark = "?"
            if env("TRACE", 0) == 1 { print("  \(name) \(extra)：見えている \(v.visibleRect)、先に描いてある \(v.preparedContentRect)、文書 \(v.frame.size)、いちばん右 \(trail)") }
            if let a = settled(w) { let left = v.visibleRect.minX; redraw(w.contentView!)
                if let b = settled(w), a.W == b.W, a.H == b.H {
                    let s = CGFloat(a.W) / w.frame.width, mask = scrollers(w.contentView!, w); var count = 0
                    for y in 0..<a.H { for x in 0..<a.W where a.p[y * a.W + x] != b.p[y * a.W + x] {
                        let p = a.p[y * a.W + x], q = b.p[y * a.W + x], far = max(abs(Int(p & 255) - Int(q & 255)), abs(Int(p >> 8 & 255) - Int(q >> 8 & 255)), abs(Int(p >> 16 & 255) - Int(q >> 16 & 255))), pt = NSPoint(x: CGFloat(x) / s, y: CGFloat(y) / s)
                        if far > 24, !mask.contains(where: { $0.contains(pt) }) { count += 1 }
                    } }
                    mark = (count > 30 ? "×" : "○") + (left > 1 ? "（左端でない \(Int(left))）" : ""); if count > 30 { bad += 1; if saved < 12 { save(a, "bgback-\(saved)-a"); save(b, "bgback-\(saved)-b"); mark += "図\(saved)"; saved += 1 } }
                }
            }
            cells.append("\(extra) 桁\(mark)"); d.editor.setUnmodified(); w.close(); d.close(); try? FileManager.default.removeItem(at: src)
        } }
        print("\(name)：" + cells.joined(separator: "  "))
    }
    out("\(bad == 0 ? "OK" : "NG") 比べた \(all)、違う \(bad)"); finishHost()
}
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
