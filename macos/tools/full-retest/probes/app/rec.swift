// キーマクロ：記録した操作 と 実行した結果 が同じか（無作為）。A で操作しながら記録 → B で実行 → 文書・カーソル・選択を比べる
import AppKit
import EditorBridge
startHost(); LastWindowCheck.terminate = { }
var messages: [String] = []
EditorTextView.messageHandler = { t in messages.append(t ?? "beep") }; MacroHost.showError = { a, b in messages.append("\(a)：\(b)") }
_ = SakuraDocumentController(); let dir = FileManager.default.temporaryDirectory.appendingPathComponent("probe8-inproc-\(getpid())"); try! FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
struct Rand: RandomNumberGenerator { var s: UInt64; mutating func next() -> UInt64 { s &+= 0x9E3779B97F4A7C15; var z = s; z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9; z = (z ^ (z >> 27)) &* 0x94D049BB133111EB; return z ^ (z >> 31) } }
let exclude: Set<Int> = Set(30111...30122).union([30370, 30371, 30372, 30620, 30621, 30622, 30631, 30790, 30791, 30794, 30795, 30911, 30940, 30941, 31010, 31144, 31254, 31334, 31370, 30975])
let codes = (30200...31400).filter { CommandTable.selector(for: $0) != nil && MacroCore.canRecord($0) && MacroCore.function(code: $0) != nil && !exclude.contains($0) }
let edits = codes.filter { $0 < 30300 || (30600...30899).contains($0) }
let texts = ["a", "あ", "漢字", "😀", "𠮷", "\t", " ", "(", ")", "ｱｲ", "Word", "xyz 12"], lines = ["abc def", "", "漢字かな", "  indent", "\ttab x", "(a (b) c)", "ｶﾅ ABC １２", "😀 emoji", "long long long line of words to wrap around", "end"]
struct Op { var kind: Int, code: Int, text: String }
func name(_ o: Op) -> String { o.kind == 0 ? (MacroCore.function(code: o.code)?.name ?? "\(o.code)") : ["", "打字", "回车", "输入法", "键"][o.kind] + (o.kind == 2 ? "" : " \(o.text.debugDescription)") }
func apply(_ o: Op, _ v: EditorTextView) {
    switch o.kind {
    case 0: _ = CommandTable.perform(o.code, from: v)
    case 1: v.insertText(o.text, replacementRange: NSRange(location: NSNotFound, length: 0))
    case 2: v.typeNewline()
    case 3: v.setMarkedText("へん", selectedRange: NSRange(location: 2, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0)); v.insertText(o.text, replacementRange: NSRange(location: NSNotFound, length: 0))
    default: v.doCommand(by: NSSelectorFromString(o.text))
    }
}
func open(_ text: String, _ tag: String, _ ext: String) -> SakuraDocument {
    let u = dir.appendingPathComponent("\(tag)-\(UUID().uuidString.prefix(4)).\(ext)"); try! Data(text.utf8).write(to: u); let d = try! SakuraDocument(contentsOf: u, ofType: "public.plain-text")
    NSDocumentController.shared.addDocument(d); d.makeWindowControllers(); d.showWindows(); spin(0.01); let v = d.editorWindowController!.textView; v.pasteboard = NSPasteboard(name: NSPasteboard.Name("probe8-rec-\(getpid())-\(tag)")); v.pasteboard.clearContents(); v.pasteboard.setString("CLIP", forType: .string); return d
}
func state(_ d: SakuraDocument) -> (String, String) {
    let v = d.editorWindowController!.textView, s = v.selection
    return (d.editor.text, "光标 \(v.caret.line),\(v.caret.column) 选择 \(s.map { "\($0.from.line),\($0.from.column)-\($0.to.line),\($0.to.column)" } ?? "无") 矩形=\(v.isBoxSelection)")
}
func close(_ d: SakuraDocument) { d.updateChangeCount(.changeCleared); d.close() }
/// 記録して実行。違えば説明を返す
func run(_ text: String, _ ext: String, _ ops: [Op], file: Bool) -> (String?, [MacroCall]) {
    autoreleasepool {
        let r = KeyMacroRecorder.shared, search = EditorCore.searchSettings, a = open(text, "A", ext), va = a.editorWindowController!.textView
        r.start(in: va.window); for o in ops { autoreleasepool { apply(o, va) } }; r.stop(); var calls = r.calls; let sa = state(a); close(a)
        EditorCore.searchSettings = search
        if file { let p = dir.appendingPathComponent("rec.mac").path; _ = MacroCore.saveKeyMacroFile(p, calls: calls); let l = MacroCore.loadKeyMacroFile(p); if l.result != .success { return ("保存的宏读不回来：\(l.errorMessage)", calls) }; calls = l.calls }
        let b = open(text, "B", ext), vb = b.editorWindowController!.textView; vb.runKeyMacro(calls); let sb = state(b); close(b); EditorCore.searchSettings = search
        if sa.0 != sb.0 { return ("内容不同：\n      操作=\(sa.0.debugDescription.prefix(260))\n      宏　=\(sb.0.debugDescription.prefix(260))", calls) }
        if sa.1 != sb.1 { return ("光标・选择不同：操作=\(sa.1) 宏=\(sb.1)", calls) }
        return (nil, calls)
    }
}
var seed = UInt64(CommandLine.arguments.dropFirst().first ?? "1")!; let end = Date().addingTimeInterval(Double(CommandLine.arguments.dropFirst(2).first ?? "50")!); var trials = 0, count = 0, seen: [String: Int] = [:], shown = 0
while Date() < end {
    var r = Rand(s: seed &* 7919); let text = (0..<Int.random(in: 0...12, using: &r)).map { _ in lines.randomElement(using: &r)! }.joined(separator: ["\n", "\r\n"].randomElement(using: &r)!), ext = ["txt", "cpp"].randomElement(using: &r)!
    let ops: [Op] = (0..<Int.random(in: 1...14, using: &r)).map { _ in
        switch Int.random(in: 0..<12, using: &r) {
        case 0..<5: return Op(kind: 0, code: codes.randomElement(using: &r)!, text: "")
        case 5..<7: return Op(kind: 0, code: edits.randomElement(using: &r)!, text: "")
        case 7..<9: return Op(kind: 1, code: 0, text: texts.randomElement(using: &r)!)
        case 9: return Op(kind: 2, code: 0, text: "")
        case 10: return Op(kind: 3, code: 0, text: ["変換", "かな", "😀"].randomElement(using: &r)!)
        default: return Op(kind: 4, code: 0, text: ["deleteBackward:", "deleteForward:", "insertTab:", "insertBacktab:", "moveLeft:", "moveDownAndModifySelection:", "cancelOperation:"].randomElement(using: &r)!)
        }
    }
    let file = seed % 2 == 0; trials += 1; count += ops.count
    if var why = run(text, ext, ops, file: file).0 {
        // 縮める：1 つずつ外しても違いが残るなら外す
        var small = ops, i = 0; while i < small.count { var t = small; t.remove(at: i); if let w = run(text, ext, t, file: file).0 { small = t; why = w } else { i += 1 } }
        var body = text; for n in stride(from: body.components(separatedBy: "\n").count - 1, through: 0, by: -1) { var l = body.components(separatedBy: "\n"); guard l.count > 1 else { break }; l.remove(at: min(n, l.count - 1)); let t = l.joined(separator: "\n"); if let w = run(t, ext, small, file: file).0 { body = t; why = w } }
        let key = small.map(name).joined(separator: " → "); let first = seen[key] == nil; seen[key, default: 0] += 1
        if first && shown < 40 { shown += 1; let calls = run(body, ext, small, file: file).1.map { c in (MacroCore.function(code: c.code)?.name ?? "?") + "(" + c.args.map { $0.isString ? "'\($0.text)'" : $0.text }.joined(separator: ",") + ")" }; out("★ 种子 \(seed)\(file ? "（经过文件）" : "")：\(key)\n   内容=\(body.debugDescription.prefix(120))\n   记录=\(calls.joined(separator: " "))\n   \(why)") }
    }
    seed += 1
}
out("■ \(trials) 次，\(count) 个操作；不同的 \(seen.values.reduce(0, +)) 次，\(seen.count) 种；消息 \(Dictionary(grouping: messages, by: { $0 }).mapValues(\.count).sorted { $0.value > $1.value }.prefix(6))")
finishHost()
