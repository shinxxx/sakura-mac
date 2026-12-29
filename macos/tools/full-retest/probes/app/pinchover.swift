// pinchover：「カーソル行をウィンドウ中央へ・上部へ」等で最後のページより先まで見せているとき（overscrollTopRow > 0）に、ピンチ・窓口の大きさ・打つ・スクロールなどをしても、
// fitFrameToContent と macOS のスクロールが互いを呼び続けないか（S385：スタックが溢れて落ちる）。
// 深さが 40 を超えたら NG とし、overscrollTopRow を 0 にして止める（落とさずに数えるため）
// pinchover [組み合わせの数＝400] [最初の種＝1] [zoom|nozoom]
import AppKit
import EditorBridge
import Darwin
import ObjectiveC
startHost(); LaunchOptions.registerDefaults(); EditorTextView.selectImeTarget = { _ in }; EditorTextView.caretBlinks = { _ in false }; EditorWindowController.pinchHaptic = { }
_ = SakuraDocumentController(); LastWindowCheck.terminate = { }
var depth = 0, deepest = 0, tooDeep = false, sizes: [NSSize] = []
extension NSView {
    @objc dynamic func probe_setFrameSize(_ s: NSSize) {
        guard let v = self as? EditorTextView else { return probe_setFrameSize(s) }
        depth += 1; deepest = max(deepest, depth); if depth > 30 { sizes.append(s) }; if depth > 40 { tooDeep = true; v.overscrollTopRow = 0 }
        probe_setFrameSize(s); depth -= 1
    }
}
method_exchangeImplementations(class_getInstanceMethod(NSView.self, #selector(NSView.setFrameSize(_:)))!, class_getInstanceMethod(NSView.self, #selector(NSView.probe_setFrameSize(_:)))!)
struct Rng: RandomNumberGenerator { var s: UInt64; mutating func next() -> UInt64 { s ^= s << 13; s ^= s >> 7; s ^= s << 17; return s }; init(_ k: Int) { s = UInt64(k) &* 0x9E3779B97F4A7C15 | 1; for _ in 0..<5 { _ = next() } } }
let args = CommandLine.arguments, count = args.count > 1 ? Int(args[1])! : 400, first = args.count > 2 ? Int(args[2])! : 1, zooms = args.count > 3 ? args[3] == "zoom" : true, none = NSRange(location: NSNotFound, length: 0)
var ng = 0, per: [String: Int] = [:], tries = 0
for seed in first..<(first + count) { autoreleasepool {
    var r = Rng(seed); let n = [3, 12, 40, 200, 1000].randomElement(using: &r)!, wrap = Int.random(in: 0...2, using: &r)
    Ini.type(1).set("nTextWrapMethod", "\(wrap)")
    let file = FileManager.default.temporaryDirectory.appendingPathComponent("pinchover-\(getpid()).txt"); try! Data((0..<n).map { "\($0) 行目の文章です。" + String(repeating: "abc ", count: $0 % 30) }.joined(separator: "\n").utf8).write(to: file)
    let d = try! SakuraDocument(contentsOf: file, ofType: "public.plain-text"); NSDocumentController.shared.addDocument(d); d.makeWindowControllers(); d.showWindows(); let c = d.editorWindowController!, v = c.textView, w = v.window!
    w.setFrame(NSRect(x: 60, y: 100, width: Int.random(in: 420...1000, using: &r), height: Int.random(in: 260...800, using: &r)), display: true); spin(0.02)
    var log: [String] = ["\(n) 行、折り返し \(wrap)、窓口 \(Int(w.frame.width))×\(Int(w.frame.height))"]
    func pinch(_ amount: CGFloat, _ steps: Int) { let b = v.visibleRect, at = v.convert(NSPoint(x: b.midX, y: b.minY + b.height * CGFloat.random(in: 0...1, using: &r)), to: nil); for k in 0...steps { c.pinch(in: v, by: k == steps ? 0 : amount, phase: k == 0 ? .began : k == steps ? .ended : .changed, at: at); w.displayIfNeeded() } }
    if zooms, Bool.random(using: &r) { pinch(CGFloat.random(in: 0.02...0.12, using: &r), Int.random(in: 3...12, using: &r)); log.append("拡大 → \(Int(c.pinchZoom.zoom * 100)) %") }
    let line = max(0, d.editor.lineCount - 1 - Int.random(in: 0...5, using: &r)); v.setCaret(EditorPosition(line: line, column: 0)); let code = [("中央へ", 30390), ("上部へ", 30391)].randomElement(using: &r)!.0
    if code == "中央へ" { v.curLineCenter(nil) } else { v.curLineTop(nil) }; log.append("\(line + 1) 行目で「カーソル行をウィンドウ\(code)」（先頭の行 \(v.topVisibleRow)、伸ばし \(v.overscrollTopRow)）")
    let over = v.overscrollTopRow > 0
    for _ in 0..<4 {
        guard !tooDeep else { break }; deepest = 0; tries += 1
        switch Int.random(in: 0..<(zooms ? 8 : 6), using: &r) {
        case 0: let s = NSSize(width: Int.random(in: 420...1000, using: &r), height: Int.random(in: 260...800, using: &r)); log.append("窓口 → \(Int(s.width))×\(Int(s.height))"); w.setFrame(NSRect(origin: w.frame.origin, size: s), display: true)
        case 1: log.append("「あ」を打つ"); v.insertText("あ", replacementRange: none)
        case 2: let y = Int32.random(in: -300...300, using: &r); log.append("ホイール \(y)"); if let g = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: y, wheel2: 0, wheel3: 0), let e = NSEvent(cgEvent: g) { v.scrollWheel(with: e) }
        case 3: log.append("改行"); v.insertNewline(nil)
        case 4: log.append("↑"); v.moveUp(nil)
        case 5: log.append("字を大きく"); CommandTable.perform(31060, from: v)
        default: let a = CGFloat.random(in: -0.12...0.15, using: &r), k = Int.random(in: 2...10, using: &r); pinch(a, k); log.append("ピンチ \(String(format: "%.3f", a))×\(k) → \(Int(c.pinchZoom.zoom * 100)) %")
        }
        w.displayIfNeeded(); spin(0.005)
        if tooDeep { ng += 1; per["\(code) \(log.last!.components(separatedBy: " ")[0])\(c.pinchZoom.isZoomed ? "（拡大中）" : "")", default: 0] += 1; if ng <= 6 { out("NG 種 \(seed)：" + log.joined(separator: " → ") + "（伸ばし \(over)）\n     大きさ：\(sizes.suffix(4).map { String(format: "%.17g×%.17g", $0.width, $0.height) }.joined(separator: " → "))") } }
    }
    tooDeep = false; sizes = []; EditorTextView.resetFont(); d.editor.setUnmodified(); w.close(); d.close(); try? FileManager.default.removeItem(at: file)
} }
print("=== \(count) 組、操作 \(tries) 回、呼び合いが止まらない \(ng) 組：\(per.sorted { $0.value > $1.value }.map { "\($0.key) \($0.value)" }.joined(separator: "、"))"); finishHost()
