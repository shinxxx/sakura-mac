import AppKit
import EditorBridge
// 特別な字を印刷したときの形を画面と並べて見る（合成する字・絵文字・幅のない字・外国の文字・全角と半角）。
// printglyph <出力フォルダー> → print.png（紙の上の方）・screen.png（編集画面）。字のグリフがどのフォントになったかも書き出す
startHost(); LaunchOptions.registerDefaults(); EditorTextView.selectImeTarget = { _ in }; EditorTextView.caretBlinks = { _ in false }
_ = SakuraDocumentController(); LastWindowCheck.terminate = { }
let a = CommandLine.arguments, dir = URL(fileURLWithPath: a[1]); try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
let lines: [String] = [
    "分解形|が|か\u{3099}|パ|ハ\u{309A}|é|e\u{301}|n\u{303}|a\u{308}|", "半角|ｶﾞｷﾞﾊﾟ|ｱｲｳ|ﾞ|ﾟ|゛゜|", "絵文字|😀😃|👍🏽|👨\u{200D}👩\u{200D}👧|🇯🇵🇨🇳|❤\u{FE0F}|1\u{FE0F}\u{20E3}|☎|☎\u{FE0F}|",
    "異体字|葛|葛\u{E0100}|葛\u{E0101}|𠮷野家|辻\u{E0101}|", "外国|مرحبا|שלום|สวัสดี|नमस्ते|안녕|\u{1112}\u{1161}\u{11AB}|", "記号|①②㍿㌔…—–“”‘’→←↑↓■□◆|",
    "見えない|a\u{200B}b|a\u{200D}b|a\u{FEFF}b|a\u{AD}b|a\u{A0}b|a\u{2009}b|a\u{3000}b|a\u{2060}b|", "向き|a\u{202E}b|a\u{200F}b|a\u{2066}b|a\u{61C}b|", "制御|a\u{01}b|a\u{1B}b|a\u{7F}b|a\u{85}b|a\u{0C}b|", "私用|a\u{E000}b|a\u{F8FF}b|a\u{FFFD}b|",
    "全角|ＡＢＣ１２３！＠＃|（）「」、。・～￥|", "TAB|a\tb\tc|日\t本|", "色 int x = 1; // コメント \"文字\" http://example.com/ 123",
]
let f = FileManager.default.temporaryDirectory.appendingPathComponent("probe9-print.cpp"); try! Data((lines.joined(separator: "\n") + "\n").utf8).write(to: f)
let d = try! SakuraDocument(contentsOf: f, ofType: "public.plain-text"); NSDocumentController.shared.addDocument(d); d.makeWindowControllers(); d.showWindows()
let c = d.editorWindowController!, v = c.textView, w = v.window!; w.setFrame(NSRect(x: 60, y: 200, width: 900, height: 460), display: true); spin(0.3)
let setting = PrintCore.setting(at: 0); setting.fontHeight = 40; setting.fontWidth = 20; setting.lineNumber = true; setting.colorPrint = a.count > 2; setting.headers = ["", "", ""]; setting.footers = ["", "", ""]
let layout = d.editor.makePrintLayout(setting), renderer = PrintPageRenderer(layout: layout), pages = PrintPagesView(layout: layout, renderer: renderer, view: v.expandParameterView)
let S: CGFloat = 3, W = Int(CGFloat(layout.paperWidth) * PrintPagesView.unitsToPoints * S), H = Int(CGFloat(layout.paperHeight) * PrintPagesView.unitsToPoints * S * 0.36)
let g = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
g.setFillColor(CGColor(gray: 1, alpha: 1)); g.fill(CGRect(x: 0, y: 0, width: W, height: H)); g.translateBy(x: 0, y: CGFloat(H)); g.scaleBy(x: S, y: -S); pages.drawPage(0, in: g)
try! NSBitmapImageRep(cgImage: g.makeImage()!).representation(using: .png, properties: [:])!.write(to: dir.appendingPathComponent("print.png"))
let r = v.visibleRect, rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(r.width * 2), pixelsHigh: Int(r.height * 2), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!; rep.size = r.size
v.cacheDisplay(in: r, to: rep); try! rep.representation(using: .png, properties: [:])!.write(to: dir.appendingPathComponent("screen.png"))
for run in layout.page(0, view: v.expandParameterView).runs { out("x=\(run.x) y=\(run.baseline) 全角=\(run.zen) 「\(run.text)」 \(run.text.unicodeScalars.map { String(format: "%04X", $0.value) }.joined(separator: " ")) dx=\(run.dx.map { $0.intValue })") }
finishHost()
