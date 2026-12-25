import AppKit
import EditorBridge
// macOS の「最近使った項目」（Dock の右クリック・Apple メニュー）に入るか。履歴を消したときに一緒に消えるか
startHost(); LaunchOptions.registerDefaults(); EditorTextView.selectImeTarget = { _ in }; EditorTextView.caretBlinks = { _ in false }; EditorTextView.messageHandler = { _ in }
_ = SakuraDocumentController(); LastWindowCheck.terminate = { }
let c = NSDocumentController.shared, base = URL(fileURLWithPath: NSTemporaryDirectory()).resolvingSymlinksInPath().appendingPathComponent("recent-\(getpid())")
try! FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
func mine() -> [String] { c.recentDocumentURLs.filter { $0.path.contains("recent-\(getpid())") }.map(\.lastPathComponent) }
out("種類 \(type(of: c))、入れられる数 \(c.maximumRecentDocumentCount)、開く前 \(mine())")
for n in ["a.txt", "b.txt"] { let u = base.appendingPathComponent(n); try! Data("x\n".utf8).write(to: u); var done = false; c.openDocument(withContentsOf: u, display: true) { _, _, e in done = true; if let e { out("\(e)") } }; let t = Date(); while !done && Date().timeIntervalSince(t) < 5 { spin(0.02) } }
spin(1); out("開いた後 \(mine())")
for d in c.documents { d.close() }; spin(0.3); out("閉じた後 \(mine())")
let before = c.recentDocumentURLs.count; out("ほかの項目 \(before - mine().count) 件（この小プログラムの分）")
c.clearRecentDocuments(nil); spin(0.5); out("clearRecentDocuments の後 \(mine())")
try? FileManager.default.removeItem(at: base); finishHost()
