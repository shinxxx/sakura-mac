import AppKit
import EditorBridge
// 分割・窓口の大きさを変えたあと、どのペインも行の先頭から表示しているか（第 8 次全面测试 D1）を、フォントの大きさを変えて確かめる。panes [大きさ …]
// PROBE8_OTHERS=2：ほかに無題の窓口を 2 つ開いたまま。PROBE8_HEIGHTS=1：窓口の高さを 1 点ずつ変えて（行の途中になる高さがないか）。-AppleShowScrollBars Always：スクロールバーをいつも表示
startHost(); EditorTextView.messageHandler = { _ in }; EditorTextView.selectImeTarget = { _ in }
let folder = FileManager.default.temporaryDirectory.appendingPathComponent("probe8-panes-\(getpid())"); try! FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
let given = CommandLine.arguments.dropFirst().compactMap(Double.init), sizes = given.isEmpty ? [8, 12, 14, 24, 36, 48, 60, 72, 96, 120] : given
let base = EditorTextView.currentFont
var tests = 0, bad: [String: Int] = [:]; let heights = ProcessInfo.processInfo.environment["PROBE8_HEIGHTS"] != nil
let others = (0..<(Int(ProcessInfo.processInfo.environment["PROBE8_OTHERS"] ?? "") ?? 0)).compactMap { _ in try? NSDocumentController.shared.openUntitledDocumentAndDisplay(true) }; spin(0.3); out("ほかの窓口 \(others.count) スクロールバー \(NSScroller.preferredScrollerStyle == .legacy ? "いつも表示" : "重ねる")")
func wrong(_ c: EditorWindowController) -> [String] {
    c.splitState.visiblePanes.compactMap { i in
        let p = c.panes[i]; guard let clip = p.enclosingScrollView?.contentView else { return "ペイン \(i) がない" }
        let y = clip.bounds.minY, off = y - (y / p.lineHeight).rounded() * p.lineHeight; if abs(off) >= 0.1 { return "ペイン \(i)：y=\(y) 行高 \(p.lineHeight) \(String(format: "%.2f", off)) 点ずれ" }
        let b = max(0, p.frame.height - clip.bounds.height), rest = b - (b / p.lineHeight).rounded() * p.lineHeight; return abs(rest) >= 0.1 ? "ペイン \(i)：下の端 \(String(format: "%.2f", rest)) 点ずれ（高さ \(p.frame.height)・見える高さ \(clip.bounds.height)・行高 \(p.lineHeight)）" : nil
    }
}
for size in sizes {
    EditorTextView.setFont(NSFont(descriptor: base.fontDescriptor, size: CGFloat(size)) ?? base); spin(0.1)
    var here = 0
    for count in [5, 12, 13, 14, 40, 200] { for (code, name) in [(EditorTextView.splitVCode, "上下"), (EditorTextView.splitHCode, "左右"), (EditorTextView.splitVHCode, "縦横")] { for caret in [0, count - 1] { autoreleasepool {
        let u = folder.appendingPathComponent("rows.txt"); try! Data((1...count).map { "x\($0)" }.joined(separator: "\r\n").utf8).write(to: u)
        let d = SakuraDocument(); d.fileURL = u; try! d.read(from: u, ofType: "public.plain-text"); d.makeWindowControllers(); let c = d.editorWindowController!; c.showWindow(nil); spin(0.03)
        let w = c.window!, v = c.textView, what = "\(size) pt \(count) 行・\(caret + 1) 行目・\(name)"
        func check(_ step: String) { tests += 1; let x = wrong(c); if !x.isEmpty { here += 1; bad[step, default: 0] += 1; if here <= 6 { out("NG \(what)：\(step) \(x)") } } }
        func resize(_ h: CGFloat) { var f = w.frame; f.size.height += h; w.setFrame(f, display: true); w.contentView?.layoutSubtreeIfNeeded() }
        if heights {	// 高さ・幅を変えながら、分割してやめるのを繰り返す
            for h in stride(from: CGFloat(260), through: 700, by: 1) {
                w.setFrame(NSRect(x: 40, y: 40, width: 420 + (h * 7).truncatingRemainder(dividingBy: 600), height: h), display: true); w.contentView?.layoutSubtreeIfNeeded()
                v.setCaret(EditorPosition(line: caret, column: 0)); v.scrollCaretToVisible(); check("高さ \(Int(h))"); c.toggleSplit(code); check("高さ \(Int(h)) で分割した"); c.toggleSplit(code); check("高さ \(Int(h)) で分割をやめた")
            }
            d.updateChangeCount(.changeCleared); d.close(); return
        }
        v.setCaret(EditorPosition(line: caret, column: 0)); v.scrollCaretToVisible(); check("始め"); c.toggleSplit(code); check("分割した")
        for h in [-53, 53, 106, -7, -7, -7, 21] as [CGFloat] { resize(h); check("高さ \(Int(h))") }
        for i in c.splitState.visiblePanes { c.panes[i].scrollRow(toTop: count) }; resize(77); check("下の端で広げた"); c.toggleSplit(code); check("分割をやめた")
        d.updateChangeCount(.changeCleared); d.close()
    } } } }
    out("\(size) pt：行高 \(EditorTextView.currentFont.pointSize) だめ \(here)")
}
EditorTextView.setFont(base); out("調べた \(tests) だめ \(bad)")
try? FileManager.default.removeItem(at: folder); finishHost()
