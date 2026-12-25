import AppKit
import EditorBridge
// TextEdit が付けた com.apple.TextEncoding（文字コードの覚え書き）のあるファイルを、別の文字コードで保存したら：覚え書きは残るか、TextEdit・クイックルックと同じ読み方で読めるか
startHost(); LaunchOptions.registerDefaults(); EditorTextView.selectImeTarget = { _ in }; EditorTextView.caretBlinks = { _ in false }; var notes: [String] = []; EditorTextView.messageHandler = { notes.append($0 ?? "beep") }
_ = SakuraDocumentController(); LastWindowCheck.terminate = { }
func attr(_ p: String) -> String { let n = getxattr(p, "com.apple.TextEncoding", nil, 0, 0, 0); if n < 0 { return "なし" }; var b = [UInt8](repeating: 0, count: n); getxattr(p, "com.apple.TextEncoding", &b, n, 0, 0); return String(decoding: b, as: UTF8.self) }
func textEdit(_ u: URL) -> String { do { var a: NSDictionary?; let s = try NSAttributedString(url: u, options: [:], documentAttributes: &a); return "「\(s.string.prefix(12).replacingOccurrences(of: "\n", with: "⏎"))」" } catch { return "読めない：\(error.localizedDescription)" } }
for (name, from, mark, to) in [("UTF-8→SJIS", EditorEncoding(4), "utf-8;134217984", EditorEncoding(0)), ("SJIS→UTF-8", EditorEncoding(0), "shift_jis;2561", EditorEncoding(4)), ("印なし→SJIS", EditorEncoding(4), "", EditorEncoding(0))] {
    let u = FileManager.default.temporaryDirectory.appendingPathComponent("probe8-xattr-\(getpid()).txt"); try? FileManager.default.removeItem(at: u)
    let text = "日本語のテキスト\n二行目\n"; try! text.data(using: from == 0 ? .shiftJIS : .utf8)!.write(to: u); if !mark.isEmpty { _ = mark.withCString { setxattr(u.path, "com.apple.TextEncoding", $0, strlen($0), 0, 0) } }
    let before = textEdit(u); let d = try! SakuraDocument(contentsOf: u, ofType: "public.plain-text"); NSDocumentController.shared.addDocument(d); d.makeWindowControllers(); d.showWindows(); spin(0.1)
    let opened = d.editor.encoding; d.nextSaveSettings = nil; d.macroSaveSettings = SakuraDocument.SaveSettings(encoding: to, bom: false, eol: .none)
    var done = false, err = ""; d.save(to: u, ofType: d.fileType!, for: .saveOperation) { e in done = true; err = e?.localizedDescription ?? "" }; let t = Date(); while !done && Date().timeIntervalSince(t) < 5 { spin(0.02) }
    let raw = (try? Data(contentsOf: u)) ?? Data(); out("\(name)：開いた文字コード \(opened) 保存後 \(d.editor.encoding) \(raw.count) バイト（\(text.data(using: to == 0 ? .shiftJIS : .utf8)!.count) のはず） 覚え書き \(mark.isEmpty ? "なし" : mark) → \(attr(u.path))  TextEdit の読み方 保存前 \(before) 保存後 \(textEdit(u)) \(err) \(notes)"); notes = []; d.close(); try? FileManager.default.removeItem(at: u)
}
finishHost()
