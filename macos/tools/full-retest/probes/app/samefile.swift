import AppKit
import EditorBridge
// 同じファイルを違う書き方のパス（大文字小文字・合成済みと分解形の濁点・シンボリックリンク・ハードリンク・/private・「..」）で開いたとき、2 つに分かれて開かないか
startHost(); LaunchOptions.registerDefaults()
var notes: [String] = []
EditorTextView.messageHandler = { notes.append("消息「\($0 ?? "beep")」") }; EditorTextView.selectImeTarget = { _ in }; EditorTextView.caretBlinks = { _ in false }
FileSafetyAgent.isActiveWindow = { _ in true }; FileSafetyAgent.queryFileUpdate = { p, m, _ in notes.append("★「更新されました」（\((p as NSString).lastPathComponent)・変更あり \(m)）"); return .close }
_ = SakuraDocumentController(); LastWindowCheck.terminate = { }
let fm = FileManager.default, base = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("samefile-\(getpid())")
func open(_ path: String) -> (SakuraDocument?, Bool) {
    var r: (SakuraDocument?, Bool)?; NSDocumentController.shared.openDocument(withContentsOf: URL(fileURLWithPath: path), display: true) { d, already, e in if let e { notes.append("エラー \(e.localizedDescription)") }; r = (d as? SakuraDocument, already) }
    let t = Date(); while r == nil && Date().timeIntervalSince(t) < 10 { spin(0.02) }; spin(0.2); return r ?? (nil, false)
}
func type(_ d: SakuraDocument, _ s: String) { d.editorWindowController!.textView.insertText(s, replacementRange: NSRange(location: NSNotFound, length: 0)); spin(0.05) }
func save(_ d: SakuraDocument) { _ = CommandTable.perform(30103, from: d.editorWindowController!.textView); spin(0.6) }
let real = base.resolvingSymlinksInPath().path, priv = real.hasPrefix("/private") ? real : "/private" + real, short = priv.replacingOccurrences(of: "/private", with: "")
let cases: [(String, String, String, (URL) -> Void)] = [
    ("大文字小文字だけ違う", "\(real)/1/Note.txt", "\(real)/1/note.TXT", { _ in }),
    ("分解形の濁点（が＝か＋゛）", "\(real)/2/がぎ.txt", "\(real)/2/" + "がぎ.txt".decomposedStringWithCanonicalMapping, { _ in }),
    ("シンボリックリンク", "\(real)/3/a.txt", "\(real)/3/link.txt", { try? fm.createSymbolicLink(at: $0.appendingPathComponent("link.txt"), withDestinationURL: $0.appendingPathComponent("a.txt")) }),
    ("リンクが先", "\(real)/4/link.txt", "\(real)/4/a.txt", { try? fm.createSymbolicLink(at: $0.appendingPathComponent("link.txt"), withDestinationURL: $0.appendingPathComponent("a.txt")) }),
    ("リンクされたフォルダー", "\(real)/5/a.txt", "\(real)/5l/a.txt", { try? fm.createSymbolicLink(at: $0.deletingLastPathComponent().appendingPathComponent("5l"), withDestinationURL: $0) }),
    ("/private の有無", "\(priv)/6/a.txt", "\(short)/6/a.txt", { _ in }),
    ("..", "\(real)/7/a.txt", "\(real)/7/../7/./a.txt", { _ in }),
    ("ハードリンク", "\(real)/8/a.txt", "\(real)/8/hard.txt", { try? fm.linkItem(at: $0.appendingPathComponent("a.txt"), to: $0.appendingPathComponent("hard.txt")) }),
]
for (i, c) in cases.enumerated() {
    let dir = URL(fileURLWithPath: "\(real)/\(i + 1)"); try! fm.createDirectory(at: dir, withIntermediateDirectories: true); notes = []
    let file = dir.appendingPathComponent(i == 0 ? "Note.txt" : i == 1 ? "がぎ.txt" : "a.txt"); try! Data("1\r\n".utf8).write(to: file); c.3(dir)
    let (a, _) = open(c.1); guard let a else { out("\(c.0)：1 つ目が開けない \(notes)"); continue }; type(a, "A")
    let (b, already) = open(c.2); guard let b else { out("\(c.0)：2 つ目が開けない \(notes)"); a.updateChangeCount(.changeCleared); a.close(); continue }
    let count = NSDocumentController.shared.documents.count
    var tail = ""
    if a !== b { type(b, "B"); save(a); save(b); spin(4); tail = "｜両方を上書き保存した後のファイル \((try? String(contentsOf: file, encoding: .utf8))?.debugDescription ?? "nil") \(notes)" }
    out("\(a === b ? "同じ窓口" : "★別の窓口") \(c.0)：文書 \(count) 開いていた扱い \(already) fileURL \(a.fileURL?.lastPathComponent ?? "nil")／\(b.fileURL?.lastPathComponent ?? "nil") 核心 \((a.editor.path as NSString).lastPathComponent)／\((b.editor.path as NSString).lastPathComponent)\(tail)")
    for d in NSDocumentController.shared.documents { d.updateChangeCount(.changeCleared); (d as! SakuraDocument).editor.setUnmodified(); d.close() }; spin(0.2)
}
try? fm.removeItem(at: base); finishHost()
