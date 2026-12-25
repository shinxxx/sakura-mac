import AppKit
import EditorBridge
// 特別な字（分解形の濁点・絵文字・異体字・アラビア文字・タイ文字・ハングル・幅のない字など）の描き方。字の境目に赤い線を引いた絵を作り、
// ←→ と BackSpace の 1 回で動く／消える範囲も書き出す。glyphs <出力フォルダー> [フォント名 大きさ]
startHost(); LaunchOptions.registerDefaults(); EditorTextView.selectImeTarget = { _ in }; EditorTextView.caretBlinks = { _ in false }
_ = SakuraDocumentController(); LastWindowCheck.terminate = { }
let a = CommandLine.arguments, dir = URL(fileURLWithPath: a[1]); try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
let lines: [(String, String)] = [
    ("分解形", "が|か\u{3099}|パ|ハ\u{309A}|ヘ\u{309A}ス|é|e\u{301}|n\u{303}|ä|a\u{308}|"), ("半角", "ｶﾞｷﾞﾊﾟ|ｱｲｳ|ﾞ|ﾟ|゛゜|"),
    ("絵文字", "😀😃|👍🏽|👨\u{200D}👩\u{200D}👧|🇯🇵🇨🇳|❤\u{FE0F}|1\u{FE0F}\u{20E3}|☎|☎\u{FE0F}|"), ("異体字", "葛|葛\u{E0100}|葛\u{E0101}|辻\u{E0100}|𠮷野家|𩸽|"),
    ("外国", "مرحبا|שלום|สวัสดี|नमस्ते|안녕|\u{1112}\u{1161}\u{11AB}|"), ("記号", "①②㍿㌔…—–“”‘’→←↑↓■□◆◇│─┼|§¶±×÷°´¨|"),
    ("見えない", "a\u{200B}b|a\u{200D}b|a\u{FEFF}b|a\u{AD}b|a\u{A0}b|a\u{2009}b|a\u{3000}b|a\u{2028}b|"), ("私用・壊れた字", "a\u{E000}b|a\u{F8FF}b|a\u{FFFD}b|a\u{FFFF}b|"),
    ("全角", "ＡＢＣ１２３！＠＃|（）「」、。・～￥|"),
]
let f = FileManager.default.temporaryDirectory.appendingPathComponent("probe8-glyphs.txt"); try! Data((lines.map(\.1).joined(separator: "\n") + "\n").utf8).write(to: f)
let d = try! SakuraDocument(contentsOf: f, ofType: "public.plain-text"); NSDocumentController.shared.addDocument(d); d.makeWindowControllers(); d.showWindows()
let c = d.editorWindowController!, v = c.textView, w = v.window!; w.setFrame(NSRect(x: 60, y: 200, width: 900, height: 460), display: true); spin(0.3)
if a.count > 3, let font = NSFont(name: a[2], size: CGFloat(Double(a[3]) ?? 14)) { EditorTextView.setFont(font); spin(0.2) }
func row(_ r: Int) -> NSRect { v.setCaret(EditorPosition(line: r, column: 0)); return v.caretRectProbe }
func hex(_ s: some StringProtocol) -> String { s.unicodeScalars.map { String(format: "%04X", $0.value) }.joined(separator: " ") }
let r = v.visibleRect, S = 2.0
func picture(_ name: String, _ marks: Bool) {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(r.width * S), pixelsHigh: Int(r.height * S), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!; rep.size = r.size
    v.cacheDisplay(in: r, to: rep); let g = NSGraphicsContext(bitmapImageRep: rep)!; NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    if marks { NSColor.red.withAlphaComponent(0.6).setFill(); for (i, l) in lines.enumerated() { let u = Array(l.1.utf16), y = row(i); for k in 0...u.count where k == u.count || !UTF16.isTrailSurrogate(u[k]) { NSRect(x: v.displayX(row: i, index: k) - r.minX, y: r.height - (y.maxY - r.minY), width: 0.5, height: y.height).fill() } } }
    NSGraphicsContext.restoreGraphicsState(); try! rep.representation(using: .png, properties: [:])!.write(to: dir.appendingPathComponent(name + ".png"))
}
picture("glyphs", false); picture("glyphs-marks", true)
for (i, l) in lines.enumerated() {	// 幅
    let u = Array(l.1.utf16); var t = "", k = 0; let cell = v.displayX(row: lines.count - 1, index: 1) / 2 - v.displayX(row: lines.count - 1, index: 0) / 2
    while k < u.count { let n = UTF16.isLeadSurrogate(u[k]) && k + 1 < u.count ? 2 : 1, s = String(decoding: u[k..<k + n], as: UTF16.self); let wd = (v.displayX(row: i, index: k + n) - v.displayX(row: i, index: k)) / cell; t += "\(hex(s))=\(String(format: "%g", (wd * 100).rounded() / 100)) "; k += n }
    out("\(l.0)：\(t)")
}
// → で動く範囲（1 回で何文字）と、BackSpace で消える範囲
for (i, l) in lines.enumerated() {
    v.setCaret(EditorPosition(line: i, column: 0)); var stops = [0]; for _ in 0..<80 { v.moveRight(nil); let p = v.caret; if p.line != i { break }; stops.append(p.column) }
    let u = Array(l.1.utf16); let parts = zip(stops, stops.dropFirst()).map { String(decoding: u[$0..<min($1, u.count)], as: UTF16.self) }.filter { $0.utf16.count > ($0.unicodeScalars.count == 1 ? $0.utf16.count : 1) || $0.unicodeScalars.contains { (0x300...0x36F).contains($0.value) || $0.value == 0x3099 || $0.value == 0x309A || $0.value == 0x200D || $0.value == 0xFE0F || $0.value >= 0xE0100 } }
    out("→ \(l.0)：\(stops.count - 1) 回、まとまって動く字 \(parts.map { hex($0) })")
}
finishHost()
extension EditorTextView { var caretRectProbe: NSRect { let r = caretRect; return NSRect(x: r.minX, y: r.minY, width: 1, height: r.height) } }
