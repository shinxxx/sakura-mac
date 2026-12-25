import AppKit
import EditorBridge
// 等幅でないフォント：字の絵とカーソルの位置（核心库の排版）が合っているか。フォントごとに絵を作り、字の境目に赤い線を引く。propfont <出力フォルダー>
// PF_PLAIN=1：線を引かず、下に「字の本来の幅で並べたら」の絵も作る（nat-*.png）
startHost(); LaunchOptions.registerDefaults(); EditorTextView.selectImeTarget = { _ in }; EditorTextView.caretBlinks = { _ in false }
_ = SakuraDocumentController(); LastWindowCheck.terminate = { }
let plain = ProcessInfo.processInfo.environment["PF_PLAIN"] != nil
let dir = URL(fileURLWithPath: CommandLine.arguments[1]); try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
let lines = ["iiiiilllll|WWWWWMMMMM|0123456789", "The quick brown fox jumps, AVAWA ToTe fi ffl == != ->", "日本語 カタカナ ひらがな ｱｲｳ ﾊﾟﾋﾟ|", "①②③ ★☆ → … — “ ” ‘ ’ é à ü ñ ß|", "a\tb\tcc\tddd|\tend", "한국어 简体中文 繁體中文 𠮷 😀 end|"]
let f = FileManager.default.temporaryDirectory.appendingPathComponent("probe8-prop.txt"); try! Data((lines.joined(separator: "\n") + "\n").utf8).write(to: f)
let d = try! SakuraDocument(contentsOf: f, ofType: "public.plain-text"); NSDocumentController.shared.addDocument(d); d.makeWindowControllers(); d.showWindows()
let c = d.editorWindowController!, v = c.textView, w = v.window!; w.setFrame(NSRect(x: 60, y: 200, width: 900, height: 420), display: true); spin(0.3)
for (name, size) in [(EditorTextView.currentFont.fontName, 14), ("Menlo-Regular", 14), ("Helvetica", 14), ("TimesNewRomanPSMT", 18), ("HiraMinProN-W3", 16), ("PingFangSC-Regular", 16), ("Zapfino", 14), ("AppleColorEmoji", 14), ("Osaka-Mono", 14), ("CourierNewPSMT", 13), ("Papyrus", 20)] {
    guard let font = NSFont(name: name, size: CGFloat(size)) else { out("\(name)：なし"); continue }
    EditorTextView.setFont(font); spin(0.2); v.setCaret(EditorPosition(line: 0, column: 0)); spin(0.05)
    let r = v.visibleRect, rep = v.bitmapImageRepForCachingDisplay(in: r)!; v.cacheDisplay(in: r, to: rep)
    let img = NSImage(size: r.size); img.lockFocusFlipped(true); NSColor.white.setFill(); NSRect(origin: .zero, size: r.size).fill()
    let im = NSImage(size: r.size); im.addRepresentation(rep); im.draw(in: NSRect(origin: .zero, size: r.size), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    var worst = "" ; var bad = 0, all = 0
    for (row, s) in lines.enumerated() {
        let u = Array(s.utf16); let ct = v.rectForRowProbe(row)
        NSColor.red.withAlphaComponent(0.55).setFill()
        if !plain { for i in 0...u.count { if i < u.count, UTF16.isTrailSurrogate(u[i]) { continue }; NSRect(x: v.displayX(row: row, index: i) - r.minX, y: ct.minY - r.minY, width: 0.5, height: ct.height).fill() } }
        // 字の幅（フォントの本来の幅）と桁の幅を比べる
        for (i, x) in u.enumerated() where x > 0x20 && !UTF16.isSurrogate(x) { let cell = v.displayX(row: row, index: i + 1) - v.displayX(row: row, index: i); if let adv = EditorTextView.shapedAdvance(x, EditorTextView.currentFont) { all += 1; if abs(adv - cell) > 1.01 { bad += 1; if worst.count < 60 { worst += "\(String(utf16CodeUnits: [x], count: 1))\(Int(adv * 10)) / \(Int(cell * 10)) " } } } }
    }
    img.unlockFocus(); let png = NSBitmapImageRep(data: img.tiffRepresentation!)!.representation(using: .png, properties: [:])!; try! png.write(to: dir.appendingPathComponent("prop-\(name).png"))
    if plain {
        let h = v.rectForRowProbe(0).height, im = NSImage(size: NSSize(width: 700, height: h * CGFloat(lines.count))); im.lockFocusFlipped(true); (v.backgroundColorProbe).setFill(); NSRect(origin: .zero, size: im.size).fill()
        for (row, s) in lines.enumerated() { var x: CGFloat = 4; for ch in s { let a = NSAttributedString(string: String(ch), attributes: [.font: EditorTextView.currentFont]); a.draw(at: NSPoint(x: x, y: h * CGFloat(row))); x += max(1, a.size().width.rounded()) } }
        im.unlockFocus(); try! NSBitmapImageRep(data: im.tiffRepresentation!)!.representation(using: .png, properties: [:])!.write(to: dir.appendingPathComponent("nat-\(name).png"))
    }
    out("\(name) \(size) 点：行の高さ \(v.rectForRowProbe(0).height) 字の本来の幅と違う桁 \(bad)/\(all) \(worst)")
}
finishHost()
extension EditorTextView { var backgroundColorProbe: NSColor { NSColor(red: 1, green: 0.984, blue: 0.941, alpha: 1) }; func rectForRowProbe(_ row: Int) -> NSRect { setCaret(EditorPosition(line: row, column: 0)); let r = caretRect; return NSRect(x: r.minX, y: r.minY, width: 1, height: r.height) } }
