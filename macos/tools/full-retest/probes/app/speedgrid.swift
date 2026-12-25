import AppKit
import EditorBridge
// 表示の設定 × 文書の長さ（・窓口の高さ）の組み合わせで、よく使う操作（打つ・改行・カーソル移動・選択・スクロール・元に戻す）が遅くならないか。
// 性能テスト（perf）は大きい文書が中心なので、短い・中くらいの文書と設定の組み合わせを広く浅く調べる（S280 はここで見つかる種類の問題）
// speedgrid [窓口の幅x高さ,…] [文書の行数,…] [この字を含む設定だけ]
startHost(); LaunchOptions.registerDefaults(); EditorTextView.selectImeTarget = { _ in }; EditorTextView.caretBlinks = { _ in false }
_ = SakuraDocumentController(); LastWindowCheck.terminate = { }
let args = CommandLine.arguments, sizes = (args.count > 1 ? args[1] : "800x632").split(separator: ",").map { s -> (CGFloat, CGFloat) in let p = s.split(separator: "x").map { CGFloat(Double($0)!) }; return (p[0], p[1]) }
let counts = (args.count > 2 ? args[2] : "1,10,30,45,60,100,200,240,400,1500").split(separator: ",").map { Int($0)! }, only = args.count > 3 ? args[3] : ""
let work = FileManager.default.temporaryDirectory.appendingPathComponent("speedgrid-\(getpid())"); try! FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
let image = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 400, pixelsHigh: 300, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
let picture = work.appendingPathComponent("back.png"); try! image.representation(using: .png, properties: [:])!.write(to: picture)
let cpp = 2   // C/C++ の番号
struct Case { let name: String; var common: [String: String] = [:]; var type: [String: String] = [:]; var act: ((SakuraDocument, EditorTextView) -> Void)? = nil }
let cases: [Case] = [
    Case(name: "ふつう"),
    Case(name: "ミニマップ", common: ["bDispMiniMap": "1"]),
    Case(name: "4 分割", act: { d, _ in d.editorWindowController!.toggleSplit(31312) }),
    Case(name: "4 分割＋ミニマップ", common: ["bDispMiniMap": "1"], act: { d, _ in d.editorWindowController!.toggleSplit(31312) }),
    Case(name: "アウトライン（左）", act: { d, v in OutlineDockSettings.set(["eOutlineDockSide": "1", "bOutlineDockDisp": "1"], typeIndex: d.editor.typeIndex); v.showOutline(nil) }),
    Case(name: "カーソル位置縦線", type: ["C[CVL]": "1,ff0000,ffffff,0"]),
    Case(name: "カーソル行背景", type: ["C[CBK]": "1,000000,f0f0c0,0"]),
    Case(name: "背景画像", type: ["bgImgPath": picture.path]),
    Case(name: "指定桁で折り返し（40）", type: ["nTextWrapMethod": "1", "nInts": { var i = (Ini.type(cpp).string("nInts") ?? "").split(separator: ",").map(String.init); i[1] = "40"; return i.joined(separator: ",") }()]),
    Case(name: "右端で折り返し", type: ["nTextWrapMethod": "2"]),
    Case(name: "検索文字列の色", act: { _, v in _ = JSMacroRunner(view: v, source: "Editor.SearchNext('function_[0-9]+', 4); Editor.GoFileTop();", path: "").run() }),
    Case(name: "空白・改行の記号", type: ["C[SPC]": "1,808080,fffbf0,0", "C[TAB]": "1,808080,fffbf0,0", "C[EOL]": "1,00a0ff,fffbf0,0"]),
]
let ops = ["打つ（始め）", "打つ（最後の行）", "改行", "1 行削除", "↓", "⇧↓", "スクロール", "元に戻す"]
var slow: [(Double, String)] = []
for (a, b) in sizes { for c in cases where only.isEmpty || c.name.contains(only) {
    let keepC = c.common.keys.map { ($0, Ini.common.string($0) ?? "") }; var table: [[Double]] = []
    for (k, v) in c.common { Ini.common.set(k, v) }
    var keepT: [(String, String)] = []
    if !c.type.isEmpty { keepT = c.type.keys.map { ($0, Ini.type(cpp).string($0) ?? "") }; for (k, v) in c.type { Ini.type(cpp).set(k, v) } }
    for count in counts { autoreleasepool {
        let f = work.appendingPathComponent("g\(count).cpp"); try! Data((0..<count).map { "int function_\($0)(int a, const char* b) { return a + \($0); } // 関数 \($0) の説明" }.joined(separator: "\n").utf8).write(to: f)
        let d = try! SakuraDocument(contentsOf: f, ofType: "public.plain-text"); NSDocumentController.shared.addDocument(d); d.makeWindowControllers(); d.showWindows(); let v = d.editorWindowController!.textView, w = v.window!
        w.setFrame(NSRect(x: 60, y: 60, width: a, height: b), display: true); c.act?(d, v); spin(0.05); func draw() { w.displayIfNeeded(); CATransaction.flush() }; draw()
        func ms(_ n: Int, _ f: (Int) -> Void) -> Double { let t = Date(); for i in 0..<n { f(i); draw() }; return Date().timeIntervalSince(t) / Double(n) * 1000 }
        func put(_ s: String) { v.insertText(s, replacementRange: NSRange(location: NSNotFound, length: 0)) }
        func home(_ l: Int) { v.clearSelection(); v.setCaret(EditorPosition(line: l, column: 0)); v.scrollCaretToVisible(); draw() }
        var r: [Double] = []; home(0); r.append(ms(12) { _ in put("a") }); home(max(0, count - 1)); r.append(ms(12) { _ in put("a") }); home(0); r.append(ms(8) { _ in v.insertNewline(nil) })
        r.append(ms(8) { _ in v.deleteBackward(nil) }); home(0); r.append(ms(25) { _ in v.moveDown(nil) }); r.append(ms(12) { _ in v.moveDownAndModifySelection(nil) }); home(0)
        r.append(ms(12) { i in v.scroll(NSPoint(x: 0, y: CGFloat(i * 3) * v.lineHeight)) }); home(0); r.append(ms(12) { _ in _ = v.undoCommand(nil) })
        table.append(r); for (i, x) in r.enumerated() where x > 30 { slow.append((x, "\(Int(a))×\(Int(b)) \(c.name) \(count) 行 \(ops[i])")) }
        v.outlinePanel?.close(); d.editor.setUnmodified(); w.close(); d.close()
    } }
    for (k, v) in keepC { Ini.common.set(k, v) }; for (k, v) in keepT { Ini.type(cpp).set(k, v) }
    if c.name.hasPrefix("アウトライン") { OutlineDockSettings.set(["eOutlineDockSide": "0", "bOutlineDockDisp": "0"], typeIndex: cpp) }
    out("== \(Int(a))×\(Int(b)) \(c.name)（ミリ秒：\(ops.joined(separator: " | "))）"); for (n, r) in zip(counts, table) { out("  \(n) 行：" + r.map { String(format: $0 > 30 ? "【%.0f】" : "%.0f", $0) }.joined(separator: " | ")) }
} }
out("30 ミリ秒を超えたもの \(slow.count) 個"); for (x, s) in slow.sorted(by: { $0.0 > $1.0 }).prefix(40) { out("  \(String(format: "%.0f", x)) ms  \(s)") }
try? FileManager.default.removeItem(at: work); finishHost()
