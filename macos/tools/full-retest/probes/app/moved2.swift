// moved2：Finder で名前を変えたあと、保存する前に、まだ古い名前を使っている所（ウィンドウ一覧・プロパティ・パス名をコピー・印刷・履歴。S252）
import AppKit
import EditorBridge
// 開いている間にファイルが改名・移動・削除・置き換えされたとき（Finder のやり方＝NSFileCoordinator、Terminal のやり方＝mv）
var notes: [String] = []
extension NSApplication { @objc dynamic func probe_present(_ e: Error) -> Bool { notes.append("错误「\(e.localizedDescription)」"); return true } }
extension NSAlert { @objc dynamic func probe_modal() -> NSApplication.ModalResponse { notes.append("对话框「\(messageText)｜\(informativeText.prefix(90))」按钮 \(buttons.map(\.title))"); return .alertFirstButtonReturn }
    @objc dynamic func probe_sheet(_ w: NSWindow, completionHandler h: ((NSApplication.ModalResponse) -> Void)?) { notes.append("附页「\(messageText)｜\(informativeText.prefix(90))」按钮 \(buttons.map(\.title))"); let n = min(answer, buttons.count - 1); h?(NSApplication.ModalResponse(rawValue: buttons[n].tag)) } }
extension NSSavePanel { @objc dynamic func probe_panel(_ w: NSWindow, completionHandler h: @escaping (NSApplication.ModalResponse) -> Void) { notes.append("「另存为」面板（名字 \(nameFieldStringValue)）"); h(.cancel) } }
var answer = 0
startHost(); EditorTextView.messageHandler = { notes.append("消息「\($0 ?? "beep")」") }; EditorTextView.selectImeTarget = { _ in }
for (c, a, b) in [(NSApplication.self as AnyClass, #selector(NSApplication.presentError(_:) as (NSApplication) -> (Error) -> Bool), #selector(NSApplication.probe_present(_:))), (NSAlert.self, #selector(NSAlert.runModal), #selector(NSAlert.probe_modal)), (NSAlert.self, #selector(NSAlert.beginSheetModal(for:completionHandler:)), #selector(NSAlert.probe_sheet(_:completionHandler:))), (NSSavePanel.self, #selector(NSSavePanel.beginSheetModal(for:completionHandler:)), #selector(NSSavePanel.probe_panel(_:completionHandler:)))] { if let x = class_getInstanceMethod(c, a), let y = class_getInstanceMethod(c, b) { method_exchangeImplementations(x, y) } }
FileSafetyAgent.isActiveWindow = { _ in true }; FileSafetyAgent.queryFileUpdate = { p, m, _ in notes.append("★「更新されました」（\((p as NSString).lastPathComponent)）"); return .close }
Ini.common.set("bCheckFileTimeStamp", true)
let fm = FileManager.default
let base = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : NSTemporaryDirectory()).resolvingSymlinksInPath().appendingPathComponent("moved-\(getpid())"); try! fm.createDirectory(at: base, withIntermediateDirectories: true)
func rel(_ s: String) -> String { s.replacingOccurrences(of: "/private" + base.path, with: "…").replacingOccurrences(of: base.path, with: "…") }
func tree(_ d: URL) -> String { var r: [String] = []; for case let f as String in fm.enumerator(atPath: d.path)! where !f.hasPrefix(".fsev") { var dir: ObjCBool = false; fm.fileExists(atPath: d.appendingPathComponent(f).path, isDirectory: &dir); if !dir.boolValue { r.append("\(f)=\((try? String(contentsOf: d.appendingPathComponent(f), encoding: .utf8))?.replacingOccurrences(of: "\r\n", with: "↵") ?? "?")") } }; return r.sorted().joined(separator: "  ") }
func coordinated(_ a: URL, _ b: URL) { // Finder と同じやり方
    var done = false; Thread.detachNewThread { let c = NSFileCoordinator(filePresenter: nil); var e: NSError?; c.coordinate(writingItemAt: a, options: .forMoving, writingItemAt: b, options: .forReplacing, error: &e) { x, y in c.item(at: x, willMoveTo: y); try! fm.moveItem(at: x, to: y); c.item(at: x, didMoveTo: y) }; done = true }
    let t = Date(); while !done && Date().timeIntervalSince(t) < 8 { spin(0.02) }; if !done { out("  ★協調の移動が終わらない") } }
func texts(_ v: NSView) -> [String] { var r: [String] = []; if let t = v as? NSTextField, !t.stringValue.isEmpty { r.append(t.stringValue) }; if let b = v as? NSButton { r.append("[\(b.title)]") }; v.subviews.forEach { r += texts($0) }; return r }
func sheet(_ w: NSWindow) { var k = 0; while let s = w.attachedSheet, k < 4 { k += 1; notes.append("窗口上的附页 \(texts(s.contentView!).joined(separator: "｜"))"); w.endSheet(s, returnCode: .cancel); spin(0.3) } }

let dir = base.appendingPathComponent("p"); try! fm.createDirectory(at: dir.appendingPathComponent("sub"), withIntermediateDirectories: true)
let u = dir.appendingPathComponent("old.txt"), v = dir.appendingPathComponent("new.txt"); try! Data((1...40).map { "行\($0)\r\n" }.joined().utf8).write(to: u)
func open(_ u: URL) -> SakuraDocument { let d = try! NSDocumentController.shared.makeDocument(withContentsOf: u, ofType: "public.plain-text") as! SakuraDocument; NSDocumentController.shared.addDocument(d); d.makeWindowControllers(); d.showWindows(); spin(0.2); return d }
let d = open(u), w = d.editorWindowController!, t = w.textView
t.setCaret(EditorPosition(line: 30, column: 0)); coordinated(u, v); spin(3)
func show(_ s: String) { out("\(s)：标题「\(w.window!.title)」 fileURL \(rel(d.fileURL!.path))"); out("   ウィンドウ一覧「\(rel(WindowListMenu.label(w, index: 0)))」"); out("   プロパティ「\(rel(EditorTextView.filePropertyText(of: d.editor)).replacingOccurrences(of: "\r\n", with: "↵").prefix(230))」")
    out("   タブの名前「\(w.window!.tab.title)」 印刷の名前「\((d.editor.path as NSString).lastPathComponent)」") }
show("Finder で改名したあと")
out("   履歴 \(EditorCore.recentFiles.prefix(3).map { rel($0.path) })"); d.updateChangeCount(.changeCleared); d.close(); spin(0.2)
out("保存しないで閉じたあとの履歴 \(EditorCore.recentFiles.prefix(3).map { rel($0.path) })")
let e = open(v); out("新しい名前で開いたときのカーソル \(e.editorWindowController!.textView.caret.line + 1) 行目（31 行目で閉じた） 履歴 \(EditorCore.recentFiles.prefix(3).map { rel($0.path) })"); e.close(); spin(0.1)
try? fm.removeItem(at: base); finishHost()
