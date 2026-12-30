import AppKit
import EditorBridge
// シンボリックリンク・Finder のエイリアスのファイルを、いろいろな開き方で開く
var notes: [String] = []
extension NSApplication { @objc dynamic func probe_present(_ e: Error) -> Bool { notes.append("错误「\(e.localizedDescription)」"); return true } }
startHost(); LaunchOptions.registerDefaults()
EditorTextView.messageHandler = { notes.append("消息「\($0 ?? "beep")」") }; EditorTextView.selectImeTarget = { _ in }; EditorTextView.caretBlinks = { _ in false }
if let a = class_getInstanceMethod(NSApplication.self, #selector(NSApplication.presentError(_:) as (NSApplication) -> (Error) -> Bool)), let b = class_getInstanceMethod(NSApplication.self, #selector(NSApplication.probe_present(_:))) { method_exchangeImplementations(a, b) }
_ = SakuraDocumentController(); LastWindowCheck.terminate = { }
let fm = FileManager.default, base = URL(fileURLWithPath: NSTemporaryDirectory()).resolvingSymlinksInPath().appendingPathComponent("links-\(getpid())")
try! fm.createDirectory(at: base, withIntermediateDirectories: true)
let file = base.appendingPathComponent("a.txt"), link = base.appendingPathComponent("link.txt"), alias = base.appendingPathComponent("a のエイリアス")
try! Data("needle 1\r\n2\r\n".utf8).write(to: file); try! fm.createSymbolicLink(at: link, withDestinationURL: file)
try! URL.writeBookmarkData(file.bookmarkData(options: .suitableForBookmarkFile), to: alias)
func window(_ text: String) -> SakuraDocument { let d = SakuraDocument(); NSDocumentController.shared.addDocument(d); d.makeWindowControllers(); d.showWindows(); if !text.isEmpty { d.editorWindowController!.textView.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0)) }; spin(0.1); return d }
func result(_ name: String) {
    spin(1.0); let docs = NSDocumentController.shared.documents.compactMap { $0 as? SakuraDocument }
    out("\(name)：" + docs.map { "[\($0.editorWindowController?.window?.title ?? "") \($0.fileURL?.lastPathComponent ?? "無題") 「\($0.editor.text.prefix(12).replacingOccurrences(of: "\r\n", with: "⏎"))」]" }.joined(separator: " ") + " \(notes)")
    notes = []; for d in docs { d.updateChangeCount(.changeCleared); d.editor.setUnmodified(); d.close() }; spin(0.1)
}
for (n, u) in [("シンボリックリンク", link), ("エイリアス", alias)] {
    var d = window(""); d.editorWindowController!.textView.openDroppedFiles([u]); result("\(n)・空の窓口にドロップ")
    d = window("x"); d.editorWindowController!.textView.openDroppedFiles([u]); result("\(n)・ファイルのある窓口にドロップ")
    d = window(""); (NSDocumentController.shared as! SakuraDocumentController).openChosenFiles([u], from: d); result("\(n)・空の窓口から「開く」で選ぶ")
    d = window("x"); (NSDocumentController.shared as! SakuraDocumentController).openChosenFiles([u], from: d); result("\(n)・ファイルのある窓口から「開く」で選ぶ")
    d = window("\(u.path)(1,3): needle\r\n"); d.editorWindowController!.textView.setCaret(EditorPosition(line: 0, column: 0)); _ = d.editorWindowController!.textView.tagJump(close: false); result("\(n)・Grep の結果から F12")
    d = window("x"); MacroHost.openFile(u.path, 99, false, ""); result("\(n)・マクロの FileOpen")
    d = window("x"); (NSDocumentController.shared as! SakuraDocumentController).openRecentFile(path: u.path); result("\(n)・最近使ったファイル")
    d = window("x"); var done = false; NSDocumentController.shared.openDocument(withContentsOf: u, display: true) { _, _, e in if let e { notes.append("错误（Finder から）「\(e.localizedDescription)」") }; done = true }; let t = Date(); while !done && Date().timeIntervalSince(t) < 5 { spin(0.02) }; result("\(n)・openDocument（Finder・open コマンド）")
}
// Grep はリンクのファイルも探すか
let d = window(""); _ = d; let found = (try? Process.run(URL(fileURLWithPath: "/usr/bin/true"), arguments: []))
out("リンク先のないリンク："); let dead = base.appendingPathComponent("dead.txt"); try! fm.createSymbolicLink(at: dead, withDestinationURL: base.appendingPathComponent("なし.txt")); let w = window("x"); w.editorWindowController!.textView.openDroppedFiles([dead]); result("   ドロップ"); _ = found
try? fm.removeItem(at: base); finishHost()
