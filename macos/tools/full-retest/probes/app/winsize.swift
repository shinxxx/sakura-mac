import AppKit
import EditorBridge
// 窓口をとても小さく・とても大きくする：落ちないか、元の大きさに戻すと元どおりか（絵を比べる）、大きい画面でも描くのが遅くならないか。
// winsize <出力フォルダー> [速さだけなら speed]
startHost(); LaunchOptions.registerDefaults(); EditorTextView.selectImeTarget = { _ in }; EditorTextView.caretBlinks = { _ in false }
_ = SakuraDocumentController(); LastWindowCheck.terminate = { }
NSSetUncaughtExceptionHandler { e in print("例外 \(e.name.rawValue) \(e.reason ?? "")\n" + e.callStackSymbols.prefix(16).joined(separator: "\n")); fflush(stdout) }
let dir = URL(fileURLWithPath: CommandLine.arguments[1]); try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
let work = FileManager.default.temporaryDirectory.appendingPathComponent("winsize-\(getpid())"); try! FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
let body = (0..<300).map { "int function_\($0)(int a, const char* b) { return a + \($0); } // 関数 \($0) の説明" + ($0 % 40 == 0 ? String(repeating: " とても長い行 long long line", count: 12) : "") }.joined(separator: "\n") + "\n"
func open(_ n: Int) -> (SakuraDocument, EditorTextView, NSWindow) {
    let f = work.appendingPathComponent("w\(n).cpp"); try! Data(body.utf8).write(to: f); let d = try! SakuraDocument(contentsOf: f, ofType: "public.plain-text"); NSDocumentController.shared.addDocument(d); d.makeWindowControllers(); d.showWindows()
    let v = d.editorWindowController!.textView; return (d, v, v.window!)
}
func size(_ w: NSWindow, _ a: CGFloat, _ b: CGFloat) { w.setFrame(NSRect(x: 60, y: 100, width: a, height: b), display: true); spin(0.01); w.displayIfNeeded() }
func picture(_ w: NSWindow) -> NSBitmapImageRep { let c = w.contentView!; let r = c.bitmapImageRepForCachingDisplay(in: c.bounds)!; c.cacheDisplay(in: c.bounds, to: r); return r }
func same(_ a: NSBitmapImageRep, _ b: NSBitmapImageRep) -> String? {
    guard a.pixelsWide == b.pixelsWide, a.pixelsHigh == b.pixelsHigh, let p = a.bitmapData, let q = b.bitmapData else { return "大きさが違う \(a.pixelsWide)×\(a.pixelsHigh) → \(b.pixelsWide)×\(b.pixelsHigh)" }
    var n = 0, top = Int.max, bottom = 0, left = Int.max, right = 0; let bpp = a.bitsPerPixel / 8
    for y in 0..<a.pixelsHigh { if memcmp(p + y * a.bytesPerRow, q + y * b.bytesPerRow, a.pixelsWide * bpp) == 0 { continue }
        for x in 0..<a.pixelsWide where memcmp(p + y * a.bytesPerRow + x * bpp, q + y * b.bytesPerRow + x * bpp, bpp) != 0 { n += 1; top = min(top, y); bottom = max(bottom, y); left = min(left, x); right = max(right, x) } }
    return n == 0 ? nil : "\(n) 点違う（\(left),\(top)〜\(right),\(bottom)）"
}
func broken(_ v: NSView, _ path: String = "") -> [String] {
    let f = v.frame, name = path + "/" + String(describing: type(of: v)); var r: [String] = []
    if ![f.minX, f.minY, f.width, f.height].allSatisfy({ $0.isFinite }) || f.width < 0 || f.height < 0 { r.append("\(name) \(f)") }
    return r + v.subviews.flatMap { broken($0, name) }
}
let bars = [(31100, "ツールバー"), (31101, "ファンクションキー"), (31102, "ステータスバー"), (31103, "タブ"), (31104, "ミニマップ")]
let small: [(CGFloat, CGFloat)] = [(50, 30), (100, 80), (160, 110), (240, 60), (70, 420), (420, 130), (1, 1)]
var n = 0, ng = 0
if CommandLine.arguments.count < 3 {
    for (split, sn) in [(0, "分割なし"), (31310, "上下"), (31311, "左右"), (31312, "縦横")] {
        for side in 0...4 {
            for on in [false, true] { autoreleasepool {
                let (d, v, w) = open(n); n += 1; size(w, 800, 600); let what = "\(sn)・アウトライン=\(["なし", "左", "上", "右", "下"][side])・バー=\(on ? "全部" : "なし")"
                for (code, _) in bars { let item = NSMenuItem(); item.tag = code; item.action = CommandTable.selectors[code]; _ = v.validateMenuItem(item); if (item.state == .on) != on { CommandTable.perform(code, from: v) } }
                if side > 0 { OutlineDockSettings.set(["eOutlineDockSide": "\(side)", "bOutlineDockDisp": "1"], typeIndex: d.editor.typeIndex); v.showOutline(nil) } else { OutlineDockSettings.set(["eOutlineDockSide": "0", "bOutlineDockDisp": "0"], typeIndex: d.editor.typeIndex) }
                if split != 0 { d.editorWindowController!.toggleSplit(split) }
                spin(0.05); func home() { for p in d.editorWindowController!.panes { p.setCaret(EditorPosition(line: 0, column: 0)); p.scroll(NSPoint(x: 0, y: 0)); p.scrollCaretToVisible() }; w.makeFirstResponder(v); if side > 0 { v.refreshOutline() }; spin(0.03) }
                home(); let before = picture(w); var bad: [String] = []
                for (a, b) in small {
                    size(w, a, b); bad += broken(w.contentView!).map { "\(Int(a))×\(Int(b)) \($0)" }
                    for p in d.editorWindowController!.panes where !(p.enclosingScrollView?.isHidden ?? true) {
                        p.setCaret(EditorPosition(line: 40, column: 200)); p.scrollCaretToVisible(); p.moveDown(nil); p.pageDown(nil); p.selectAll(nil); p.clearSelection(); p.insertText("x", replacementRange: NSRange(location: NSNotFound, length: 0)); _ = p.document.undo()
                    }
                    w.displayIfNeeded(); spin(0.01)
                }
                size(w, 800, 600); d.editor.setUnmodified(); home(); let after = picture(w); let diff = same(before, after)
                if diff != nil || !bad.isEmpty { ng += 1; out("× \(what)：\(diff ?? "絵は同じ") \(bad.prefix(3))"); for (r, k) in [(before, "a"), (after, "b")] { try! r.representation(using: .png, properties: [:])!.write(to: dir.appendingPathComponent("\(n)-\(k).png")) } }
                v.outlinePanel?.close(); w.close(); d.close()
            } }
        }
    }
    out("小さい窓口：\(n) 通り、違うもの \(ng)")
}
// 大きい画面：窓口の大きさ × 表示しているもの（全部なし・ミニマップだけ・アウトラインだけ・全部）
func show(_ v: EditorTextView, _ on: Set<Int>) { for (code, _) in bars { let item = NSMenuItem(); item.tag = code; item.action = CommandTable.selectors[code]; _ = v.validateMenuItem(item); if (item.state == .on) != on.contains(code) { CommandTable.perform(code, from: v) } } }
// WS_COMBO=「31100+31104,31100+31103+31104+dock」のように書くと、この Mac の画面いっぱいの窓口で、その組み合わせだけ測る。WS_HEIGHT で高さ、WS_LOOP で 1 文字打つのを繰り返す回数を変える
let env = ProcessInfo.processInfo.environment
let combos: [(String, Set<Int>, Int)]? = env["WS_COMBO"].map { $0.split(separator: ",").map { c in let p = c.split(separator: "+").map(String.init); return (p.map { q in bars.first { "\($0.0)" == q }?.1 ?? q }.joined(separator: "＋"), Set(p.compactMap { Int($0) }), p.contains("dock") ? 1 : 0) } }
let sizes: [(CGFloat, CGFloat, String)] = combos != nil ? (env["WS_HEIGHT"] ?? "1000").split(separator: ",").map { (1680, CGFloat(Double($0)!), "この Mac の画面の幅") } : [(800, 632, "テストの窓口"), (1680, 1000, "この Mac の画面いっぱい"), (3008, 1000, "32 インチ 6K の幅")]
for (a, b, name) in sizes {
    for (kind, on, dock) in combos ?? [("なし", [], 0), ("ミニマップ", [31104], 0), ("ツールバー・ステータスバー", [31100, 31102], 0), ("タブ・ファンクションキー", [31101, 31103], 0), ("アウトライン（左）", [], 1), ("アウトライン（下）", [], 4), ("全部", [31100, 31101, 31102, 31103, 31104], 1)] as [(String, Set<Int>, Int)] { autoreleasepool {
        let type = open(n).0.editor.typeIndex; n += 1
        OutlineDockSettings.set(["eOutlineDockSide": "\(dock)", "bOutlineDockDisp": "0"], typeIndex: type)
        let (d, v, w) = open(n); n += 1; show(v, on); if dock > 0 { v.showOutline(nil) }; size(w, a, b); spin(0.1); let r = v.visibleRect, k = Int(env["WS_LOOP"] ?? "") ?? 40; var t = Date()
        for i in 0..<k { v.scroll(NSPoint(x: 0, y: CGFloat(i * 3) * v.lineHeight)); w.displayIfNeeded(); CATransaction.flush() }; let scroll = Date().timeIntervalSince(t) / Double(k) * 1000
        var cpu = 0.0
        func typing(_ line: Int) -> Double {
            v.setCaret(EditorPosition(line: line, column: 0)); v.scroll(.zero); w.displayIfNeeded(); let t = Date()
            let c = clock(); for _ in 0..<k { v.insertText("a", replacementRange: NSRange(location: NSNotFound, length: 0)); w.displayIfNeeded(); CATransaction.flush() }; cpu = Double(clock() - c) / Double(CLOCKS_PER_SEC) / Double(k) * 1000; return Date().timeIntervalSince(t) / Double(k) * 1000
        }
        let long = typing(0), short = typing(5), used = cpu
        t = Date(); for _ in 0..<10 { v.needsDisplay = true; w.displayIfNeeded(); CATransaction.flush() }; let full = Date().timeIntervalSince(t) / 10 * 1000
        out("\(name) \(Int(w.frame.width))×\(Int(w.frame.height))（\(Int(r.height / v.lineHeight)) 行）\(kind)：スクロール 3 行 \(String(format: "%.1f", scroll)) ms、1 文字 短い行 \(String(format: "%.1f", short)) ms（CPU \(String(format: "%.1f", used))）・長い行 \(String(format: "%.1f", long)) ms、全部描き直す \(String(format: "%.1f", full)) ms")
        v.outlinePanel?.close(); for x in NSDocumentController.shared.documents { (x as? SakuraDocument)?.editor.setUnmodified(); (x as? SakuraDocument)?.editorWindowController?.window?.close(); x.close() }
    } }
}
try? FileManager.default.removeItem(at: work); finishHost()
