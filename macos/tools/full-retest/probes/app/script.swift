// script：小さな台本（キー・命令・入力）を読んで順に行い、状態を書く。小さな確認に使う。使い方: host.sh run script <台本.txt>
import AppKit
import EditorBridge
// 小さな台本を読んで、キー・命令・入力を順に行い、状態を書く（作り直さずに確かめるため）
// ini 節 キー 値 ／ doc 文書（\n \t \r） ／ ext 拡張子 ／ caret 行 桁 ／ cmd 番号 ／ key 名前[+shift+option+command+control] ／ type 文字 ／ click 行 桁 [回数] [shift] ／ clip 文字 ／ note 文 ／ want 文書 ／ quiet
startHost(); LaunchOptions.registerDefaults(); EditorTextView.selectImeTarget = { _ in }
var beeps = 0; EditorTextView.messageHandler = { t in if let t { out("      消息 \(t)") } else { beeps += 1 } }
func un(_ s: String) -> String { s.replacingOccurrences(of: "\\n", with: "\n").replacingOccurrences(of: "\\r", with: "\r").replacingOccurrences(of: "\\t", with: "\t") }
func esc(_ s: String) -> String { s.replacingOccurrences(of: "\r\n", with: "⏎").replacingOccurrences(of: "\n", with: "⏎").replacingOccurrences(of: "\r", with: "␍").replacingOccurrences(of: "\t", with: "⇥").replacingOccurrences(of: " ", with: "·") }
var v: EditorTextView! = nil, ext = "txt", quiet = false, n = 0, bad = 0
let board = NSPasteboard(name: NSPasteboard.Name("probe8.script.\(getpid())"))
func open(_ text: String) {
    n += 1; let f = FileManager.default.temporaryDirectory.appendingPathComponent("probe8-script-\(getpid())-\(n).\(ext)"); try! Data(text.utf8).write(to: f)
    let d = try! SakuraDocument(contentsOf: f, ofType: "public.plain-text"); d.makeWindowControllers(); d.showWindows(); v = d.editorWindowController!.textView; v.pasteboard = board; spin(0.05); v.window!.makeFirstResponder(v)
}
func state() -> String {
    var s = "「\(esc(v.document.text))」 光 \(v.caret.line + 1):\(v.caret.column + 1)"; let l = v.caretLayout; s += "（桁 \(l.x + 1)）"
    if let b = v.boxRange { s += " 矩形 \(b.top + 1)行-\(b.bottom + 1)行 桁\(b.left + 1)-\(b.right + 1)" } else if let r = v.selection { s += " 選択 \(r.from.line + 1):\(r.from.column + 1)-\(r.to.line + 1):\(r.to.column + 1)" }
    if v.selectingLock { s += " ロック" }; if v.isBoxSelection { s += " 箱" }
    return s
}
let names: [String: (UInt16, Int)] = ["up": (126, NSUpArrowFunctionKey), "down": (125, NSDownArrowFunctionKey), "left": (123, NSLeftArrowFunctionKey), "right": (124, NSRightArrowFunctionKey), "home": (115, NSHomeFunctionKey), "end": (119, NSEndFunctionKey),
    "pageup": (116, NSPageUpFunctionKey), "pagedown": (121, NSPageDownFunctionKey), "return": (36, 13), "tab": (48, 9), "backtab": (48, 25), "delete": (51, 127), "fdelete": (117, NSDeleteFunctionKey), "esc": (53, 27)]
func key(_ s: String) {
    let p = s.split(separator: "+").map(String.init); var f: NSEvent.ModifierFlags = []
    for m in p.dropFirst() { switch m { case "shift": f.insert(.shift); case "option": f.insert(.option); case "command": f.insert(.command); case "control": f.insert(.control); default: break } }
    let (code, ch) = names[p[0]] ?? (0, Int(p[0].unicodeScalars.first!.value)); if names[p[0]] != nil, ![36, 48, 51, 53].contains(code) { f.insert([.numericPad, .function]) }
    let c = String(UnicodeScalar(UInt32(ch))!)
    guard let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: f, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: v.window!.windowNumber, context: nil, characters: c, charactersIgnoringModifiers: c, isARepeat: false, keyCode: code) else { return }
    if f.contains(.command) || f.contains(.control), v.performKeyEquivalent(with: e) { return }
    v.keyDown(with: e)
}
func click(_ line: Int, _ col: Int, _ count: Int, _ flags: NSEvent.ModifierFlags) {
    let r = v.row(line - 1), p = NSPoint(x: col == 0 ? 6 : v.textOriginX + r.xs[min(col - 1, r.xs.count - 1)] + 1, y: v.lineTop(line - 1) + 5)
    for k in 1...count { v.mouseTracking = true; if !v.multiClick(k, at: p, flags: flags) { v.beginMouseSelection(at: p, flags: flags) }; v.mouseTracking = false }
}
for raw in try! String(contentsOfFile: CommandLine.arguments[1], encoding: .utf8).components(separatedBy: "\n") {
    let line = raw.trimmingCharacters(in: CharacterSet(charactersIn: "\r")); if line.isEmpty || line.hasPrefix("#") { continue }
    let i = line.firstIndex(of: " ") ?? line.endIndex, op = String(line[..<i]), arg = i == line.endIndex ? "" : String(line[line.index(after: i)...]), a = arg.split(separator: " ").map(String.init); beeps = 0
    switch op {
    case "ini": (a[0] == "Common" ? Ini.common : Ini.type(Int(a[0])!)).set(a[1], a.dropFirst(2).joined(separator: " "))
    case "ext": ext = a[0]
    case "doc": open(un(arg))
    case "caret": v.clearSelection(); v.setCaret(EditorPosition(line: Int(a[0])! - 1, column: Int(a[1])! - 1))
    case "cmd": if !CommandTable.perform(Int(a[0])!, from: v) { out("      命令 \(a[0]) は実行できなかった") }
    case "key": for k in a { key(k) }
    case "type": v.insertText(un(arg), replacementRange: NSRange(location: NSNotFound, length: 0))
    case "click": click(Int(a[0])!, Int(a[1])!, a.count > 2 ? Int(a[2]) ?? 1 : 1, a.contains("shift") ? .shift : a.contains("option") ? .option : [])
    case "clip": out("      剪贴板「\(esc(board.string(forType: .string) ?? "（空）"))」"); continue
    case "setclip": board.clearContents(); board.setString(un(arg), forType: .string); continue
    case "search": v.setSearchKey(arg, options: EditorSearchOptions())
    case "note": out("■ \(arg)"); continue
    case "quiet": quiet = arg != "0"; continue
    case "want": let t = esc(v.document.text), w = esc(un(arg)); if t != w { bad += 1 }; out("   \(t == w ? "OK" : "NG") 文書「\(t)」\(t == w ? "" : " 原版「\(w)」")"); continue
    case "wantcaret": let t = "\(v.caret.line + 1):\(v.caret.column + 1)", ok = t == a[0]; if !ok { bad += 1 }; out("   \(ok ? "OK" : "NG") キャレット \(t)\(ok ? "" : " 原版 \(a[0])")"); continue
    case "wantsel": let s = v.boxRange != nil ? "box" : v.selection.map { esc(v.document.text(in: $0)) } ?? "none", w = esc(un(arg)); if s != w { bad += 1 }; out("   \(s == w ? "OK" : "NG") 選択「\(s)」\(s == w ? "" : " 原版「\(w)」")"); continue
    default: out("？ \(line)"); continue
    }
    if !quiet { out("   \(line.padding(toLength: max(26, line.count), withPad: " ", startingAt: 0)) → \(v == nil ? "" : state())\(beeps > 0 ? " ビープ" : "")") }
}
out("違い \(bad)"); board.releaseGlobally(); exit(0)
