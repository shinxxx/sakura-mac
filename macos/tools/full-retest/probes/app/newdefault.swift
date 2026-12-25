// newdefault：タイプ別設定『ウィンドウ』の「デフォルトの文字コード」「BOM」「改行コード」が、新しい文書・空のファイルに効くか。
// 1 文字と改行を打って保存し、できたファイルの中身（BOM・改行）で確かめる。タブのフォント（共通設定『タブバー』）が効くかも見る
import AppKit
import EditorBridge
startHost(); LaunchOptions.registerDefaults(); EditorTextView.selectImeTarget = { _ in }; EditorTextView.caretBlinks = { _ in false }
_ = SakuraDocumentController(); LastWindowCheck.terminate = { }
let work = FileManager.default.temporaryDirectory.appendingPathComponent("newdefault-\(getpid())"); try! FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
let none = NSRange(location: NSNotFound, length: 0), codes = [(0, "Shift_JIS", [UInt8]()), (1, "JIS", []), (2, "EUC", []), (3, "UTF-16LE", [0xFF, 0xFE]), (4, "UTF-8", [0xEF, 0xBB, 0xBF]), (5, "UTF-7", []), (6, "UTF-16BE", [0xFE, 0xFF]), (7, "CESU-8", [0xEF, 0xBB, 0xBF])]
let eols: [(Int, String, [UInt8])] = [(1, "CRLF", [13, 10]), (2, "LF", [10]), (3, "CR", [13])]
var ok = 0, ng: [String] = []
for (kind, type) in [("新しい文書", 0), ("空の .txt", 1)] {
    let s = Ini.type(type), keep = ["eDefaultCodetype", "bDefaultBom", "eDefaultEoltype"].map { ($0, s.string($0) ?? "") }
    for (code, name, bom) in codes { for wantBom in [false, true] { for (eol, eolName, bytes) in eols {
        s.set("eDefaultCodetype", "\(code)"); s.set("bDefaultBom", wantBom ? "1" : "0"); s.set("eDefaultEoltype", "\(eol)")
        let d: SakuraDocument; let out1 = work.appendingPathComponent("n\(ok + ng.count).txt")
        if type == 0 { d = SakuraDocument() } else { let e = work.appendingPathComponent("e\(ok + ng.count).txt"); try! Data().write(to: e); d = try! SakuraDocument(contentsOf: e, ofType: "public.plain-text") }
        NSDocumentController.shared.addDocument(d); d.makeWindowControllers(); d.showWindows(); let v = d.editorWindowController!.textView
        v.insertText("a", replacementRange: none); v.insertNewline(nil); var done = false, failed = ""
        d.save(to: out1, ofType: "public.plain-text", for: .saveAsOperation) { e in done = true; failed = e?.localizedDescription ?? "" }; let t = Date(); while !done && Date().timeIntervalSince(t) < 5 { spin(0.01) }
        let b = [UInt8]((try? Data(contentsOf: out1)) ?? Data()), wide = code == 3 || code == 6, unit: ([UInt8]) -> [UInt8] = { x in wide ? x.flatMap { code == 3 ? [$0, 0] : [0, $0] } : x }
        let hasBom = !bom.isEmpty && wantBom, want = (hasBom ? bom : []) + unit([0x61]) + unit(bytes), label = "\(kind) \(name) BOM\(wantBom ? "あり" : "なし") \(eolName)"
        if b == want { ok += 1 } else { ng.append("\(label)：\(b.map { String(format: "%02X", $0) }.joined(separator: " "))（正しくは \(want.map { String(format: "%02X", $0) }.joined(separator: " "))）\(failed)") }
        d.editor.setUnmodified(); v.window?.close(); d.close()
    } } }
    for (k, v) in keep { s.set(k, v) }
}
out("文字コード・BOM・改行の既定：同じ \(ok)、違う \(ng.count)"); for x in ng.prefix(60) { out("  NG \(x)") }
// タブのフォント
Ini.common.set("bDispTabWnd", "1"); let d = SakuraDocument(); NSDocumentController.shared.addDocument(d); d.makeWindowControllers(); d.showWindows(); let w = d.editorWindowController!.window!
func texts(_ x: NSView) -> [String] { ((x as? NSTextField).map { ["\($0.stringValue)：\($0.font?.fontName ?? "-") \($0.font?.pointSize ?? 0)"] } ?? []) + x.subviews.flatMap(texts) }
spin(0.3); let before = texts(w.contentView!); out("タブの文字（前）\(before.prefix(6))"); out("lfTabFont=\(Ini.common.string("lfTabFont") ?? "-") Ps=\(Ini.common.string("lfTabFontPs") ?? "-") 名前=\(Ini.common.string("lfTabFaceName") ?? "-")")
d.editor.setUnmodified(); w.close(); d.close(); try? FileManager.default.removeItem(at: work); finishHost()
