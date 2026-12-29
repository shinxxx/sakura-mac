import AppKit
import EditorBridge
// restore [window|tab|group]：macOS の「窓口の復元」（再起動して再ログインした後・⌥⌘Q の後・App が落ちた後）と同じ呼び方で書類を開き、ふつうに開いたときと比べる。
// 復元では NSDocumentController.reopenDocument → NSDocument.restoreWindow（makeWindowControllers）→ macOS が窓口を出す、の順で、showWindows・showWindow は呼ばれない
startHost(); LaunchOptions.registerDefaults(); EditorTextView.selectImeTarget = { _ in }; EditorTextView.caretBlinks = { _ in false }; LastWindowCheck.terminate = { }
let mode = CommandLine.arguments.dropFirst().first ?? "window"
_ = EditorCore.setCommonSettings(["bDispTabWnd": mode == "window" ? "0" : "1", "bDispTabWndMultiWin": mode == "group" ? "0" : "1"], section: "Common"); TabGroup.settingsChanged()
let controller = SakuraDocumentController(), dir = FileManager.default.temporaryDirectory.appendingPathComponent("restore-\(getpid())"); try! FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
let urls = ["a", "b", "c"].map { dir.appendingPathComponent("\($0).txt") }; for u in urls { try! Data((1...80).map { "\(u.lastPathComponent) \($0)\n" }.joined().utf8).write(to: u) }
func look(_ c: EditorWindowController) -> String {
    let w = c.window!, v = c.textView, r = w.firstResponder
    return ["題名「\(w.title)」", "見える \(w.isVisible)", "入力先 \(r === v ? "編集画面" : r.map { "\(type(of: $0))" } ?? "なし")", "タブバー \(c.tabBarView.map { !$0.isHidden && $0.frame.height > 0 } ?? false)", "タブ \(TabGroup.tabs(for: c).count)",
            "ステータスバー \(c.window!.contentView!.subviews.count)", "大きさ \(Int(w.frame.width))×\(Int(w.frame.height))", "行 \(v.document.lineCount)", "桁 \(v.wrapColumnsForProbe)"].joined(separator: "、")
}
extension EditorTextView { var wrapColumnsForProbe: Int { Int(visibleRect.width / max(1, charWidth)) } }
func all() -> [EditorWindowController] { EditorWindowController.allControllers }
func closeAll() { for c in all() { (c.document as? NSDocument)?.close() }; spin(0.3) }
func summary(_ name: String) {
    let cs = all(); out("== \(name)：書類 \(NSDocumentController.shared.documents.count)、見える窓口 \(cs.filter { $0.window!.isVisible }.count)、組 \(Set(cs.compactMap { TabGroup.group(of: $0) }).count)")
    for c in cs { out("   " + look(c)) }
}
// ふつうに開く
var n = 0; for u in urls { controller.openDocument(withContentsOf: u, display: true) { d, _, _ in n += 1; if let c = (d as? SakuraDocument)?.editorWindowController { TabGroup.windowBecameKey(c) } }; spin(0.3) }
while n < 3 { spin(0.02) }; spin(0.5); summary("ふつうに開く"); closeAll()
// 復元と同じ呼び方で開く
let empty = NSKeyedArchiver(requiringSecureCoding: false); empty.finishEncoding(); n = 0
for u in urls {
    controller.reopenDocument(for: u, withContentsOf: u, display: false) { d, _, e in
        guard let d else { out("NG 開けない \(e?.localizedDescription ?? "?")"); n += 1; return }
        let coder = try! NSKeyedUnarchiver(forReadingFrom: empty.encodedData)
        d.restoreWindow(withIdentifier: NSUserInterfaceItemIdentifier("window"), state: coder) { w, e in
            if let w { w.orderFront(nil); if let c = w.windowController as? EditorWindowController, c.document === all().last?.document { TabGroup.windowBecameKey(c) } } else { out("NG 窓口が返らない \(e?.localizedDescription ?? "?")") }
            n += 1
        }
    }
    spin(0.3)
}
let limit = Date().addingTimeInterval(10); while n < 3, Date() < limit { spin(0.02) }; spin(0.8); summary("復元"); 
out("   isRestorable：\(all().map { $0.window!.isRestorable })、restorationClass：\(all().map { $0.window!.restorationClass.map { "\($0)" } ?? "なし" })、LastWindowCheck \(LastWindowCheck.openingCount)")
closeAll(); try? FileManager.default.removeItem(at: dir); finishHost()
