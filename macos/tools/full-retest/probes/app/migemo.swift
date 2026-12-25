import AppKit
import EditorBridge
// インクリメンタルサーチ 3 種（普通・正規表現・MIGEMO）。① 辞書の単語をローマ字で探して見つかるか ② でたらめな文字・バックスペース・方向の切り替えで落ちないか、選択が文書の中か、遅くないか。migemo <辞書の zip> [単語の数=300] [でたらめの組=200]
startHost(); LaunchOptions.registerDefaults(); EditorTextView.selectImeTarget = { _ in }; EditorTextView.caretBlinks = { _ in false }; EditorTextView.messageHandler = { _ in }
_ = SakuraDocumentController(); LastWindowCheck.terminate = { }
struct RNG: RandomNumberGenerator { var s: UInt64; mutating func next() -> UInt64 { s = s &* 6364136223846793005 &+ 1442695040888963407; var x = s; x ^= x >> 33; x = x &* 0xff51afd7ed558ccd; x ^= x >> 33; return x } }
let A = CommandLine.arguments, words = A.count > 2 ? Int(A[2])! : 300, rounds = A.count > 3 ? Int(A[3])! : 200; var g = RNG(s: 20261225)
let work = FileManager.default.temporaryDirectory.appendingPathComponent("probe8-migemo-\(getpid())"); try! FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
let z = Process(); z.executableURL = URL(fileURLWithPath: "/usr/bin/ditto"); z.arguments = ["-x", "-k", A[1], work.path]; try! z.run(); z.waitUntilExit()
_ = EditorCore.setCommonSetting(work.path, section: "Common", key: "szMigemoDict"); EditorCore.resetMigemo()
let f = work.appendingPathComponent("a.txt"); try! Data("x\n".utf8).write(to: f)
let d = try! SakuraDocument(contentsOf: f, ofType: "public.plain-text"); NSDocumentController.shared.addDocument(d); d.makeWindowControllers(); d.showWindows(); spin(0.2); let v = d.editorWindowController!.textView; v.window!.setFrame(NSRect(x: 60, y: 200, width: 700, height: 500), display: true)
let none = NSRange(location: NSNotFound, length: 0); func put(_ s: String) { v.insertText(s, replacementRange: none) }
func fresh(_ s: String) { if v.isearch.isActive { v.isearchExit() }; v.selectAll(nil); put(s); v.setCaret(EditorPosition(line: 0, column: 0)) }
let R: [String: String] = ["あ":"a","い":"i","う":"u","え":"e","お":"o","か":"ka","き":"ki","く":"ku","け":"ke","こ":"ko","さ":"sa","し":"shi","す":"su","せ":"se","そ":"so","た":"ta","ち":"chi","つ":"tsu","て":"te","と":"to","な":"na","に":"ni","ぬ":"nu","ね":"ne","の":"no","は":"ha","ひ":"hi","ふ":"fu","へ":"he","ほ":"ho","ま":"ma","み":"mi","む":"mu","め":"me","も":"mo","や":"ya","ゆ":"yu","よ":"yo","ら":"ra","り":"ri","る":"ru","れ":"re","ろ":"ro","わ":"wa","を":"wo","が":"ga","ぎ":"gi","ぐ":"gu","げ":"ge","ご":"go","ざ":"za","じ":"ji","ず":"zu","ぜ":"ze","ぞ":"zo","だ":"da","で":"de","ど":"do","ば":"ba","び":"bi","ぶ":"bu","べ":"be","ぼ":"bo","ぱ":"pa","ぴ":"pi","ぷ":"pu","ぺ":"pe","ぽ":"po"]
let dict = try! String(contentsOf: work.appendingPathComponent("utf-8/migemo-dict"), encoding: .utf8).split(separator: "\n").filter { !$0.hasPrefix(";") }
var ok = 0, bad = 0, later = 0, slow = 0.0, slowKey = "", tried = 0
_ = CommandTable.perform(30985, from: v); out("MIGEMO に入れた=\(v.isearch.isActive)「\(v.statusMessage)」 辞書 \(dict.count) 行"); guard v.isearch.isActive else { finishHost(); exit(1) }
while tried < words {
    let c = dict.randomElement(using: &g)!.split(separator: "\t").map(String.init); guard c.count >= 2, c[0].count >= 2 else { continue }; let r = c[0].map { R[String($0)] }; guard !r.contains(where: { $0 == nil }) else { continue }
    let word = c[1...].filter { $0.count >= 2 && $0.unicodeScalars.allSatisfy { $0.value > 0x2E80 } }.randomElement(using: &g); guard let word else { continue }; tried += 1; let romaji = r.map { $0! }.joined()
    fresh("zzz qqq\nzz \(word) zzz\n"); _ = CommandTable.perform(30985, from: v); for ch in romaji { let t = Date(); put(String(ch)); let e = Date().timeIntervalSince(t); if e > slow { slow = e; slowKey = romaji } }
    if let s = v.selection, s.from.line == 1, s.from.column == 3, s.to.column > 3 { ok += 1 } else if let s = v.selection, s.from.line == 1, s.from.column > 3 { later += 1 } else { bad += 1; if bad <= 12 { out("★ \(c[0])（\(romaji)）で「\(word)」が見つからない：\(v.selection.map { "\($0.from.line),\($0.from.column)〜\($0.to.column)" } ?? "選択なし")「\(v.statusMessage)」") } }
}
out("① 単語 \(tried)：見つかった \(ok)、途中で後ろの字に一致して見つからない（原版も同じ：いまの一致から先だけを探す。c・ch で始まる読み） \(later)、ほかの理由で見つからない \(bad)、1 文字でいちばん遅い \(String(format: "%.3f", slow)) 秒（\(slowKey)）"); slow = 0; bad = 0; var steps = 0
let body = (0..<400).map { _ in (0..<6).map { _ in let c = dict.randomElement(using: &g)!.split(separator: "\t"); return String(c.randomElement(using: &g)!) }.joined(separator: " ") }.joined(separator: "\r\n"), chars = Array("aiueokstnhmyrwgzdbpj-.*+?()[]{}\\^$|/ '\"&%#@!~0123ABC").map(String.init) + ["あ", "漢", "ｱ", "😀", "　", "ー"]
for round in 0..<rounds {
    fresh(body); let code = [30981, 30982, 30983, 30984, 30985, 30986].randomElement(using: &g)!; v.setCaret(EditorPosition(line: Int.random(in: 0..<400, using: &g), column: 0)); _ = CommandTable.perform(code, from: v); var typed = ""
    for _ in 0..<Int.random(in: 3...20, using: &g) { steps += 1; let t = Date(); switch Int.random(in: 0..<10, using: &g) { case 0: v.isearchBack(); if !typed.isEmpty { typed.removeLast() }; case 1: _ = CommandTable.perform([30981, 30982, 30983, 30984, 30985, 30986].randomElement(using: &g)!, from: v); default: let s = chars.randomElement(using: &g)!; typed += s; put(s) }
        let e = Date().timeIntervalSince(t); if e > slow { slow = e; slowKey = "\(code)「\(typed)」" }; if e > 1 { out("△ 遅い \(String(format: "%.2f", e)) 秒：\(code)「\(typed)」") }
        for p in [v.caret, v.selection?.from ?? v.caret, v.selection?.to ?? v.caret] where p.line < 0 || p.line > d.editor.lineCount || p.column < 0 || (p.line < d.editor.lineCount && p.column > d.editor.lineLength(at: p.line)) { bad += 1; out("★ 組 \(round)：位置が文書の外 \(p.line),\(p.column) \(code)「\(typed)」") } }
    if d.editor.text != body { bad += 1; out("★ 組 \(round)：探しただけなのに文書が変わった \(code)「\(typed)」") }
}
out("② でたらめ \(rounds) 組 \(steps) 手：おかしい \(bad)、いちばん遅い \(String(format: "%.3f", slow)) 秒 \(slowKey)"); d.updateChangeCount(.changeCleared); d.close(); try? FileManager.default.removeItem(at: work); finishHost()
