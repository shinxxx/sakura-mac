// S450：マウスのボタンを押したまま（選んでいる途中で）キーを打つ・取り消す・文書が短くなるとどうなるか。
//   ./host.sh build dragkeys opt; OPT=1 ./host.sh run dragkeys [種 回数]
// 原版は、マウスで選んでいる間（IsMouseSelecting）は、文字の入力・切り取り・貼り付け・元に戻す・削除をすべて断る（音だけ）。
// 前半は決まった操作 5 つ、後半は乱数（押す → 動かす・キー・文書の書き換えを混ぜる → 離す）で、選択とキャレットが文書の外へ出ないかを見る
import AppKit
import EditorBridge
startHost(); LaunchOptions.registerDefaults(); LastWindowCheck.terminate = { }; LaunchOptions.terminate = { }; OutlineWindowController.hidesOnDeactivate = false
EditorTextView.selectImeTarget = { _ in }; _ = SakuraDocumentController(); L10n.language = "ja"; EditorCore.uiLanguage = L10n.coreLanguage
var textDrag = false	// 選んだ字のドラッグが始まった（ここから先のマウスとキーは macOS のドラッグが受け取るので、編集画面には来ない）
EditorTextView.startDrag = { _, _, _ in textDrag = true }; EditorTextView.isMouseButtonDown = { true }; EditorTextView.openURL = { _ in true }
let d = SakuraDocument(); NSDocumentController.shared.addDocument(d); d.makeWindowControllers(); let c = d.editorWindowController!, v = c.textView, w = c.window!
w.setContentSize(NSSize(width: 760, height: 420)); w.orderFront(nil); w.layoutIfNeeded(); spin(0.2)
func fill(_ n: Int) { let e = d.editor; e.delete(EditorRange(from: EditorPosition(line: 0, column: 0), to: e.endPosition)); _ = e.insert((1...max(1, n)).map { $0 % 7 == 0 ? "" : "line \($0) alpha bravo charlie" + ($0 % 5 == 0 ? String(repeating: " 日本語の長い行", count: 20) : "") }.joined(separator: "\r\n"), at: EditorPosition(line: 0, column: 0)); v.contentDidChange(); v.clearSelection(); v.setCaret(EditorPosition(line: 0, column: 0)) }
func event(_ t: NSEvent.EventType, _ p: NSPoint, _ f: NSEvent.ModifierFlags = [], _ clicks: Int = 1) -> NSEvent { NSEvent.mouseEvent(with: t, location: p, modifierFlags: f, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: clicks, pressure: t == .leftMouseUp ? 0 : 1)! }
func at(_ line: Int, _ column: CGFloat) -> NSPoint { let row = v.rowAndIndex(of: EditorPosition(line: line, column: 0)).row; return v.convert(NSPoint(x: v.textOriginX + v.charWidth * column, y: v.lineTop(row) + v.lineHeight / 2), to: nil) }
func type(_ s: String) { v.insertText(s, replacementRange: NSRange(location: NSNotFound, length: 0)) }
/// 位置が文書の中にあるか
func inside(_ p: EditorPosition) -> Bool { let e = d.editor.endPosition; if p.line < 0 || p.column < 0 { return false }; if p.line > e.line { return false }; if p.line == e.line { return p.column <= max(e.column, p.line < d.editor.lineCount ? d.editor.lineLength(at: p.line) : 0) }; return p.column <= d.editor.lineLength(at: p.line) }
func state() -> String {
    var bad = [String](); let e = d.editor.endPosition
    if !inside(v.caret) { bad.append("キャレット \(v.caret.line):\(v.caret.column)") }
    if let s = v.selection { if !inside(s.from) { bad.append("選択の初め \(s.from.line):\(s.from.column)") }; if !inside(s.to) { bad.append("選択の終わり \(s.to.line):\(s.to.column)") } }
    if let b = v.validBoxRange, b.bottom > d.editor.layoutLineCount { bad.append("矩形の下 \(b.bottom)") }
    return bad.isEmpty ? "" : bad.joined(separator: "、") + "（文書の終わり \(e.line):\(e.column)）"
}

if CommandLine.arguments.count < 3 {
    out("== 決まった操作（原版はどれも、音だけで文書は変わらない）")
    let cases: [(String, () -> Void)] = [("「x」を打つ", { type("x") }), ("元に戻す", { _ = CommandTable.perform(30210, from: v) }), ("切り取り", { _ = CommandTable.perform(30601, from: v) }), ("カーソルの前を削除（Backspace）", { _ = CommandTable.perform(30222, from: v) }), ("行切り取り", { _ = CommandTable.perform(30244, from: v) })]
    for (name, act) in cases {
        fill(30); _ = d.editor.insert("ZZ", at: EditorPosition(line: 2, column: 0)); v.contentDidChange()
        v.mouseDown(with: event(.leftMouseDown, at(1, 7))); v.mouseDragged(with: event(.leftMouseDragged, at(1, 12))); let was = d.editor.text, sel = v.selection.map { d.editor.text(in: $0) } ?? ""
        act(); let same = d.editor.text == was
        v.mouseDragged(with: event(.leftMouseDragged, at(1, 20))); v.mouseUp(with: event(.leftMouseUp, at(1, 20)))
        out("\(same ? "OK" : "－") 「\(sel)」まで選んで、ボタンを押したまま \(name)：文書は\(same ? "変わらない" : "変わる")。続けて動かして離した後の選択「\(v.selection.map { d.editor.text(in: $0) } ?? "なし")」 \(state())")
    }
    out("== 単語・行の単位で選んでいる途中で、文書が短くなる")
    for (name, clicks) in [("ダブルクリック（単語）", 2), ("トリプルクリック（行）", 3)] {
        fill(12); v.contentDidChange(); let p = at(9, 8); v.mouseDown(with: event(.leftMouseDown, p)); v.mouseUp(with: event(.leftMouseUp, p)); v.mouseDown(with: event(.leftMouseDown, p, [], clicks)); v.mouseDragged(with: event(.leftMouseDragged, at(10, 9), [], clicks))
        d.editor.delete(EditorRange(from: EditorPosition(line: 2, column: 0), to: d.editor.endPosition)); v.contentDidChange(); let mid = state()
        v.mouseDragged(with: event(.leftMouseDragged, at(0, 3), [], clicks)); let after = state(); out("\(after.isEmpty ? "OK" : "NG") \(name) で選んでいる途中で 3 行目から後ろが消える：消えた直後 \(mid.isEmpty ? "正しい" : mid)、続けて動かした後 \(after.isEmpty ? "正しい" : after)")
        out("  → 選んだ字を読む…"); out("  → 「\(v.selection.map { d.editor.text(in: $0) }?.prefix(30) ?? "なし")」"); v.displayIfNeeded(); w.displayIfNeeded(); out("  → 描いた"); v.mouseUp(with: event(.leftMouseUp, at(0, 3), [], clicks)); type("y"); out("  → 「y」を打った。\(state())")
    }
    finishHost()
}

var seed = UInt64(CommandLine.arguments[1])!, rounds = Int(CommandLine.arguments[2])!, bads = 0, shown = 0, ops = 0
func rnd(_ n: Int) -> Int { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Int((seed >> 33) % UInt64(max(1, n))) }
let codes = [30210, 30211, 30221, 30222, 30223, 30224, 30601, 30602, 30603, 30244, 30401, 30400, 30403, 30310, 30311, 30312, 30313, 30430, 30431, 30240, 30241, 30242, 30243, 30244, 30245, 30246, 30247, 30248, 30249]
// ほかの App がファイルを書き換えて、自動で読み直した（本物の reopen を通す）
let file = FileManager.default.temporaryDirectory.appendingPathComponent("dragkeys-\(ProcessInfo.processInfo.processIdentifier).txt")
func write(_ n: Int) { try! ((1...max(1, n)).map { "再 \($0) alpha bravo" + ($0 % 4 == 0 ? String(repeating: " 長い行", count: rnd(30)) : "") }.joined(separator: "\n") + (n % 2 == 0 ? "\n" : "")).write(to: file, atomically: true, encoding: .utf8) }
write(5); d.fileURL = file; d.reopen(encoding: d.editor.encoding, confirm: false); var reloads = 0
let limit = Date().addingTimeInterval(95); var round = 0
while round < rounds && Date() < limit {
    round += 1; if round % 25 == 1 { fill(3 + rnd(40)) }
    var log = [String](); let f: [NSEvent.ModifierFlags] = [[], [], [], .shift, .option, .command, [.shift, .command]], flags = f[rnd(f.count)], clicks = [1, 1, 2, 2, 3, 4][rnd(6)]
    func anywhere() -> NSPoint { NSPoint(x: CGFloat(rnd(800)) - 20, y: CGFloat(rnd(480)) - 30) }
    var p = anywhere(); if rnd(4) > 0 { p = NSPoint(x: CGFloat(10 + rnd(600)), y: CGFloat(60 + rnd(330))) }
    if clicks > 1 { v.mouseDown(with: event(.leftMouseDown, p, flags)); v.mouseUp(with: event(.leftMouseUp, p, flags)) }
    log.append("押す \(Int(p.x)),\(Int(p.y)) \(clicks) 回 \(flags.rawValue >> 17)"); v.mouseDown(with: event(.leftMouseDown, p, flags, clicks))
    textDrag = false
    for _ in 0..<(2 + rnd(7)) where !textDrag {
        ops += 1
        switch rnd(11) {
        case 0...4: let q = anywhere(); log.append("動かす \(Int(q.x)),\(Int(q.y))"); v.mouseDragged(with: event(.leftMouseDragged, q, flags, clicks))
        case 5: log.append("打つ"); type(["x", "\n", "あい", "\t"][rnd(4)])
        case 6, 7: let code = codes[rnd(codes.count)]; log.append("命令 \(code)"); _ = CommandTable.perform(code, from: v)
        case 8: log.append("すべて選択して削除"); _ = CommandTable.perform(30401, from: v); _ = CommandTable.perform(30222, from: v); if rnd(2) == 0 { log.append("元に戻す"); _ = CommandTable.perform(30210, from: v) }
        case 9 where rnd(3) == 0: let n = 1 + rnd(30); log.append("読み直す（\(n) 行）"); reloads += 1; write(n); d.reopen(encoding: d.editor.encoding, confirm: false)
        default: log.append("描く"); v.needsDisplay = true; w.displayIfNeeded()
        }
        let s = state(); if !s.isEmpty { bads += 1; if shown < 12 { shown += 1; out("★ 種 \(CommandLine.arguments[1]) 回 \(round)：\(s)  \(log.suffix(6).joined(separator: " → "))") }; _ = v.selection.map { d.editor.text(in: $0) } }
    }
    if !textDrag { v.mouseUp(with: event(.leftMouseUp, anywhere(), flags, clicks)) }; let s = state(); if !s.isEmpty { bads += 1; if shown < 12 { shown += 1; out("★ 回 \(round) 離した後：\(s)  \(log.suffix(6).joined(separator: " → "))") } }
    if round % 200 == 0 { print("… \(round) 回"); fflush(stdout) }
}
try? FileManager.default.removeItem(at: file)
out("乱数 \(round) 回（操作 \(ops)、途中で読み直し \(reloads)）、文書の外に出た \(bads)"); finishHost()
