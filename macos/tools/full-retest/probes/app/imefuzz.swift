import AppKit
import EditorBridge
// 入力メソッドが使う窓口（NSTextInputClient）をでたらめな順番で呼び、簡単な模型と比べる：未確定文字・確定・再変換（replacementRange）・選択があるときの変換・元に戻す。imefuzz <最初の種> <最後の種> <手数>
startHost(); LaunchOptions.registerDefaults(); EditorTextView.selectImeTarget = { _ in }; EditorTextView.caretBlinks = { _ in false }; EditorTextView.messageHandler = { _ in }
_ = SakuraDocumentController(); LastWindowCheck.terminate = { }
struct RNG: RandomNumberGenerator { var s: UInt64; mutating func next() -> UInt64 { s = s &* 6364136223846793005 &+ 1442695040888963407; var x = s; x ^= x >> 33; x = x &* 0xff51afd7ed558ccd; x ^= x >> 33; return x } }
let A = CommandLine.arguments.dropFirst().compactMap { Int($0) }, from = A.first ?? 1, to = A.count > 1 ? A[1] : 10, steps = A.count > 2 ? A[2] : 300; let none = NSRange(location: NSNotFound, length: 0); var bad = 0, all = 0
let f = FileManager.default.temporaryDirectory.appendingPathComponent("probe8-ime-\(getpid()).txt"); try! Data("x\n".utf8).write(to: f)
let d = try! SakuraDocument(contentsOf: f, ofType: "public.plain-text"); NSDocumentController.shared.addDocument(d); d.makeWindowControllers(); d.showWindows(); spin(0.2); let v = d.editorWindowController!.textView, w = v.window!; w.setFrame(NSRect(x: 60, y: 200, width: 700, height: 500), display: true)
let bits = ["あいう", "漢字", "abc", "😀", "𠮷野家", " ", "\t", "é", "한글", "ｱｲｳ", "\n", "\r\n", "\r", "長い文字の並び", "z"], marks = ["に", "にほ", "日本", "日本語", "k", "かんじ😀", "nihon", "ニ"]
/// サロゲートの半分だけは U+FFFD にそろえて比べる
func whole(_ s: String) -> String { String(decoding: Array(s.utf16), as: UTF16.self) }
func vis(_ s: String) -> String { s.replacingOccurrences(of: "\r", with: "␍").replacingOccurrences(of: "\n", with: "␊").replacingOccurrences(of: "\t", with: "⇥") }
for seed in from...to {
    var g = RNG(s: UInt64(seed) &* 0x9E3779B97F4A7C15), log: [String] = []
    v.unmarkText(); v.selectAll(nil); v.insertText("", replacementRange: none); let start = (0..<Int.random(in: 1...12, using: &g)).map { _ in bits.randomElement(using: &g)! }.joined(); d.editor.insertMode = true; v.insertText(start, replacementRange: none); v.setCaret(EditorPosition(line: 0, column: 0))
    var S = d.editor.text as NSString; if S as String != start { out("★種 \(seed) 準備で違う「\(vis(start))」「\(vis(S as String))」"); bad += 1; continue }
    var sel = NSRange(location: 0, length: 0), m = "" as NSString, msel = NSRange(location: 0, length: 0), recon: (NSString)? = nil, dead = false
    func bounds() -> [Int] { var r = [0], i = 0; while i < S.length { let c = S.character(at: i); i += (UTF16.isLeadSurrogate(c) || (c == 13 && i + 1 < S.length && S.character(at: i + 1) == 10)) && i + 1 < S.length ? 2 : 1; r.append(i) }; return r }
    func virt() -> NSString { m.length == 0 ? S : (S.substring(to: NSMaxRange(sel)) + (m as String) + S.substring(from: NSMaxRange(sel))) as NSString }
    func check(_ op: String) {
        log.append(op); all += 1; var e: [String] = []; let V = virt(); if d.editor.text != S as String { e.append("文書「\(vis(d.editor.text))」模型「\(vis(S as String))」") }
        let mr = v.markedRange(), em = m.length == 0 ? none : NSRange(location: NSMaxRange(sel), length: m.length); if !(mr.length == em.length && (m.length == 0 || mr.location == em.location)) { e.append("markedRange \(mr) 模型 \(em)") }
        let sr = v.selectedRange(), es = m.length == 0 ? sel : NSRange(location: NSMaxRange(sel) + msel.location, length: msel.length); if sr != es { e.append("selectedRange \(sr) 模型 \(es)") }
        for _ in 0..<3 { let a = Int.random(in: 0...V.length, using: &g), n = Int.random(in: 0...(V.length - a), using: &g); var ar = none; let s = v.attributedSubstring(forProposedRange: NSRange(location: a, length: n), actualRange: &ar)?.string ?? "nil"; if whole(s) != whole(V.substring(with: NSRange(location: a, length: n))) || ar != NSRange(location: a, length: n) { e.append("attributedSubstring(\(a),\(n))「\(vis(s))」模型「\(vis(V.substring(with: NSRange(location: a, length: n))))」 \(ar)") }
            let r = v.firstRect(forCharacterRange: NSRange(location: a, length: n), actualRange: &ar); if !r.minX.isFinite || !r.width.isFinite || r.height <= 0 || r.width < 0 { e.append("firstRect(\(a),\(n)) \(r)") } }
        if !e.isEmpty { bad += 1; dead = true; out("★種 \(seed) 手 \(log.count)：\(e.joined(separator: " ／ "))\n    はじめ「\(vis(start))」 手順 \(log.suffix(6).joined(separator: " → "))") }
    }
    for _ in 0..<steps where !dead {
        let B = bounds()
        switch Int.random(in: 0..<10, using: &g) {
        case 0, 1: guard m.length == 0 else { continue }; let a = B.randomElement(using: &g)!, b = Bool.random(using: &g) ? a : B.randomElement(using: &g)!, r = NSRange(location: min(a, b), length: abs(a - b)); let p0 = v.position(ofOffset: r.location), p1 = v.position(ofOffset: NSMaxRange(r)); if r.length == 0 { v.setCaret(p0) } else { v.setSelection(from: p0, to: p1) }; sel = r; recon = nil; check("選択(\(r.location),\(r.length))")
        case 2, 3, 4: let t = marks.randomElement(using: &g)! as NSString, a = Int.random(in: 0...t.length, using: &g); msel = NSRange(location: a, length: 0); v.setMarkedText(t, selectedRange: msel, replacementRange: none); m = t; check("未確定「\(t)」")
        case 5: guard m.length == 0 else { continue }; let a = B.randomElement(using: &g)!, b = B.randomElement(using: &g)!, r = NSRange(location: min(a, b), length: abs(a - b)); guard r.length > 0 else { continue }; let t = marks.randomElement(using: &g)! as NSString; recon = S; msel = NSRange(location: t.length, length: 0); v.setMarkedText(t, selectedRange: msel, replacementRange: r); S = S.replacingCharacters(in: r, with: "") as NSString; sel = NSRange(location: r.location, length: 0); m = t; check("再変換(\(r.location),\(r.length))「\(t)」")
        case 6, 7: let t = marks.randomElement(using: &g)! as NSString; if let s0 = recon, m.length > 0 { v.insertText(t, replacementRange: none); let at = sel.location; S = S.replacingCharacters(in: NSRange(location: at, length: 0), with: t as String) as NSString; sel = NSRange(location: at + t.length, length: 0); m = ""; recon = nil; check("確定「\(t)」"); if !dead { let s1 = S, c1 = sel; _ = CommandTable.perform(30210, from: v); if d.editor.text != s0 as String { bad += 1; dead = true; out("★種 \(seed)：再変換を元に戻しても戻らない「\(vis(d.editor.text))」はじめ「\(vis(s0 as String))」 \(log.suffix(4))") }; _ = CommandTable.perform(30211, from: v); if d.editor.text != s1 as String { bad += 1; dead = true; out("★種 \(seed)：やり直しで違う") }; let p = v.position(ofOffset: c1.location); v.setCaret(p) } }
            else { v.insertText(t, replacementRange: none); S = S.replacingCharacters(in: sel, with: t as String) as NSString; sel = NSRange(location: sel.location + t.length, length: 0); m = ""; recon = nil; check("確定「\(t)」") }
        case 8: guard m.length == 0 else { continue }; let a = B.randomElement(using: &g)!, b = B.randomElement(using: &g)!, r = NSRange(location: min(a, b), length: abs(a - b)); let t = marks.randomElement(using: &g)! as NSString; v.insertText(t, replacementRange: r); S = S.replacingCharacters(in: r, with: t as String) as NSString; sel = NSRange(location: r.location + t.length, length: 0); check("置き換え(\(r.location),\(r.length))「\(t)」")
        default: guard m.length > 0 else { continue }; v.unmarkText(); let at = sel; S = S.replacingCharacters(in: at, with: m as String) as NSString; sel = NSRange(location: at.location + m.length, length: 0); m = ""; recon = nil; check("unmarkText")
        }
    }
}
out("種 \(from)〜\(to)：\(all) 手、違い \(bad)"); d.updateChangeCount(.changeCleared); d.close(); try? FileManager.default.removeItem(at: f); finishHost()
