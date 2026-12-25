import AppKit
import EditorBridge
// 1 文字ずつ打つとき、編集画面とミニマップが何点描き直しているかを、文書の行数と窓口の高さを変えて調べる（S280）
// minimaprows [窓口の高さ,…] [文書の行数,…] [map＝ミニマップを出す｜none] [初めの窓口の高さ（ここで 1 回描いてから、窓口の高さを変える）]
startHost(); LaunchOptions.registerDefaults(); EditorTextView.selectImeTarget = { _ in }; EditorTextView.caretBlinks = { _ in false }
_ = SakuraDocumentController(); LastWindowCheck.terminate = { }
var drawn: CGFloat = 0, calls = 0, seen: [String] = []
extension MiniMapView { @objc dynamic func probe_draw(_ r: NSRect) {
    var p: UnsafePointer<NSRect>?, n = 0; getRectsBeingDrawn(&p, count: &n); calls += 1
    if let p { for i in 0..<n { drawn += p[i].height } }; if seen.count < 3 { seen.append("\(n) 個 y=\(Int(r.minY))〜\(Int(r.maxY))") }
    probe_draw(r)
} }
method_exchangeImplementations(class_getInstanceMethod(MiniMapView.self, #selector(MiniMapView.draw(_:)))!, class_getInstanceMethod(MiniMapView.self, #selector(MiniMapView.probe_draw(_:)))!)
var drawnE: CGFloat = 0, askedE: CGFloat = 0
extension EditorTextView { @objc dynamic func probe_draw(_ r: NSRect) {
    var p: UnsafePointer<NSRect>?, n = 0; if window != nil { getRectsBeingDrawn(&p, count: &n); if let p { for i in 0..<n { drawnE += p[i].height } } }
    probe_draw(r)
} }
method_exchangeImplementations(class_getInstanceMethod(EditorTextView.self, #selector(EditorTextView.draw(_:)))!, class_getInstanceMethod(EditorTextView.self, #selector(EditorTextView.probe_draw(_:)))!)
let work = FileManager.default.temporaryDirectory.appendingPathComponent("minimaprows-\(getpid())"); try! FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
let args = CommandLine.arguments, heights = (args.count > 1 ? args[1] : "1000,900,800,700,632").split(separator: ",").map { CGFloat(Double($0)!) }, counts = (args.count > 2 ? args[2] : "300").split(separator: ",").map { Int($0)! }, on = args.count > 3 ? args[3] == "map" : true, first = args.count > 4 ? CGFloat(Double(args[4])!) : 0
for count in counts {
    for h in heights { autoreleasepool {
        let f = work.appendingPathComponent("m\(count).cpp"); try! Data((0..<count).map { "int function_\($0)(int a, const char* b) { return a + \($0); } // 関数 \($0) の説明" }.joined(separator: "\n").utf8).write(to: f)
        let d = try! SakuraDocument(contentsOf: f, ofType: "public.plain-text"); NSDocumentController.shared.addDocument(d); d.makeWindowControllers(); d.showWindows(); let v = d.editorWindowController!.textView, w = v.window!
        if (d.editorWindowController!.paneArea.miniMap != nil) != on { CommandTable.perform(31104, from: v) }
        let start = w.frame.height
        for x in [first, h] where x > 0 { w.setFrame(NSRect(x: 60, y: 60, width: 1000, height: x), display: true); spin(0.2); w.displayIfNeeded(); CATransaction.flush() }
        let m = d.editorWindowController!.paneArea.miniMap, map = m?.mapView
        v.setCaret(EditorPosition(line: 2, column: 0)); w.displayIfNeeded(); CATransaction.flush(); let full = map?.fullInvalidationCount ?? 0, fullE = v.fullInvalidationCount; drawn = 0; drawnE = 0; askedE = 0; calls = 0; seen = []; let k = 20, t = Date(); var asked: CGFloat = 0
        for _ in 0..<k {
            v.insertText("a", replacementRange: NSRange(location: NSNotFound, length: 0)); if let map { asked += (map.lastPartialRects ?? []).reduce(0) { $0 + $1.height } }; askedE += (v.lastRedrawRects ?? []).reduce(0) { $0 + $1.height }
            w.displayIfNeeded(); CATransaction.flush()
        }
        let ms = Date().timeIntervalSince(t) / Double(k) * 1000, vis = v.visibleRect.height
        out("\(count) 行・窓口の高さ \(Int(start))→\(first > 0 ? "\(Int(first))→" : "")\(Int(h))｜編集画面 見えている \(Int(vis))（\(Int(vis / v.lineHeight)) 行）全体 \(Int(v.frame.height))：頼んだ \(Int(askedE / CGFloat(k))) → 描いた \(Int(drawnE / CGFloat(k)))（全部描き直し \(v.fullInvalidationCount - fullE) 回）" + (map.map { "｜ミニマップ 見えている \(Int(m!.contentSize.height)) 全体 \(Int($0.frame.height))：頼んだ \(Int(asked / CGFloat(k))) → 描いた \(Int(drawn / CGFloat(k)))（全部描き直し \($0.fullInvalidationCount - full) 回）" } ?? "") + "｜1 文字 \(String(format: "%.1f", ms)) ms")
        d.editor.setUnmodified(); w.close(); d.close()
    } }
}
try? FileManager.default.removeItem(at: work); finishHost()
