import AppKit
import EditorBridge
// マウスの対照の Mac 側：mouse <一覧.tsv> <common.js> <出力>。窓口は透明のまま、本物の NSEvent を EditorTextView に渡す
startHost(); LaunchOptions.registerDefaults(); EditorTextView.selectImeTarget = { _ in }
var captured = "no result", beeps = 0
MacroHost.messageBox = { message, _ in captured = message; return 1 }
MacroHost.showError = { _, m in captured = "error \(m)" }
EditorTextView.messageHandler = { if $0 == nil { beeps += 1 } }
EditorTextView.openURL = { _ in true }
let args = CommandLine.arguments, common = try! String(contentsOfFile: args[2], encoding: .utf8)
var v: EditorTextView! = nil
let board = NSPasteboard(name: NSPasteboard.Name("probe8.mouse.\(getpid())"))
func openWindow() {
    let d = SakuraDocument(); NSDocumentController.shared.addDocument(d); d.makeWindowControllers(); d.showWindows(); v = d.editorWindowController!.textView; v.pasteboard = board; spin(0.1); v.window!.makeFirstResponder(v)
}
func macro(_ js: String) -> String {
    captured = "no result"
    JSMacroRunner(view: v, source: common + "\n" + js + "; Editor.MessageBox(state(), 0);", path: "/mouse.js").run()
    return captured
}
var number = 0
func event(_ type: NSEvent.EventType, _ p: NSPoint, _ flags: NSEvent.ModifierFlags, _ count: Int) -> NSEvent {
    number += 1
    return NSEvent.mouseEvent(with: type, location: v.convert(p, to: nil), modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: v.window!.windowNumber, context: nil, eventNumber: number, clickCount: count, pressure: type == .leftMouseUp ? 0 : 1)!
}
func point(_ s: String) -> NSPoint {
    let q = s.split(separator: ","), row = Int(q[0])!, cell = Double(q[1])!
    return NSPoint(x: v.textOriginX + CGFloat(cell) * v.charWidth, y: v.lineTop(row - 1) + v.lineHeight / 2)
}
/// 点がどこにあるか：below（最後の行より下）・num（行番号）・字の左右の半分（h 半角 f 全角 t タブ ほか）・end（行末の右。w 折り返し e 改行 z 文書の終わり）
func place(_ s: String) -> String {
    let q = s.split(separator: ","), r = Int(q[0])! - 1, cell = Double(q[1])!
    if r >= v.displayLineCount { return "below" }
    if cell < 0 { return "num" }
    let t = v.row(r), x = CGFloat(cell) * v.charWidth
    guard t.isLayoutLine, let right = t.xs.last, t.text.length > 0, x < right else {
        let kind = v.isWrapped(r) ? "w" : (r + 1 < v.displayLineCount ? "e" : "z")
        return "end" + kind + (t.text.length == 0 ? "0" : "")
    }
    var i = 0
    while i + 1 < t.xs.count && t.xs[i + 1] <= x { i += 1 }
    while i > 0 && t.xs[i] == t.xs[i - 1] { i -= 1 }
    var j = i + 1; while j < t.xs.count - 1 && t.xs[j] == t.xs[i] { j += 1 }
    let w = t.xs[j] - t.xs[i], c = t.text.character(at: i)
    let kind = c == 9 ? "t" : (w > v.charWidth * 1.5 ? "f" : "h")
    return kind + (x - t.xs[i] < w / 2 ? "L" : "R") + (j == t.text.length ? "$" : "")
}
func mouse(_ mods: String, _ count: Int, _ points: [NSPoint]) {
    var f: NSEvent.ModifierFlags = []
    if mods.contains("S") { f.insert(.shift) }; if mods.contains("A") { f.insert(.option) }; if mods.contains("C") { f.insert(.command) }
    for i in 1...count {
        v.mouseDown(with: event(.leftMouseDown, points[0], f, i))
        var last = points[0]
        if i == count { for p in points.dropFirst() { for s in 1...4 { let t = CGFloat(s) / 4; v.mouseDragged(with: event(.leftMouseDragged, NSPoint(x: last.x + (p.x - last.x) * t, y: last.y + (p.y - last.y) * t), f, i)) }; last = p } }
        v.mouseUp(with: event(.leftMouseUp, last, f, i))
    }
}
openWindow()
var lines: [String] = [], places: [String] = [], id = "?", step = 0
for line in try! String(contentsOfFile: args[1], encoding: .utf8).components(separatedBy: "\n") where !line.isEmpty {
    let f = line.components(separatedBy: "\t"); var r: String? = nil
    switch f[0] {
    case "set": (f[1] == "Common" ? Ini.common : Ini.type(Int(f[1])!)).set(f[2], f[3])
    case "doc": id = f[1]; step = 0; _ = macro("newDoc(\(f[2]), \(f[3]), \(f[4]), \"\(f[5].replacingOccurrences(of: "\"", with: "\\\""))\")")
    case "at": r = macro("at(\(f[1]), \(f[2]))")
    case "mouse": places.append("\(id).\(step)=" + f[3].components(separatedBy: ";").map(place).joined(separator: ";")); mouse(f[1], Int(f[2])!, f[3].components(separatedBy: ";").map(point)); r = macro("")
    case "mac": r = macro(f[1])
    default: break
    }
    if let r { lines.append("\(id).\(step)=\(line.replacingOccurrences(of: "\t", with: " ")) -> \(r)"); step += 1 }
}
lines.append("end charWidth=\(v.charWidth) line=\(v.lineHeight) origin=\(v.textOriginX)")
try! (lines.joined(separator: "\n") + "\n").write(toFile: args[3], atomically: true, encoding: .utf8)
try! (places.joined(separator: "\n") + "\n").write(toFile: args[3] + ".geo", atomically: true, encoding: .utf8)
board.releaseGlobally(); exit(0)
