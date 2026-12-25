import AppKit
import EditorBridge
// 開いている間にファイルが改名・移動・削除・置き換えされたとき（Finder のやり方＝NSFileCoordinator、Terminal のやり方＝mv）
// 環境変数 INPLACE=1：空の窓口に読む（App を起動してから「開く」で選んだときの道。replace(with:)）。なければ新しい窓口（makeDocument）
// READD=1：そのあとで NSFileCoordinator に登録し直す（S278 の直し方の確認）。ONLY=ABH：その場合だけ
let env = ProcessInfo.processInfo.environment, inPlace = env["INPLACE"] == "1", only = env["ONLY"] ?? ""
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
func sit(_ name: String, ext: String = "txt", answers: Int = 0, _ act: (URL, URL) -> Void) {
    if !only.isEmpty && !only.contains(name.first!) { return }
    let dir = base.appendingPathComponent(String(name.prefix(1))); try! fm.createDirectory(at: dir.appendingPathComponent("sub"), withIntermediateDirectories: true)
    let u = dir.appendingPathComponent("a.\(ext)"); try! Data("1\r\n2\r\n".utf8).write(to: u); notes = []; answer = answers
    let d = inPlace ? SakuraDocument() : try! NSDocumentController.shared.makeDocument(withContentsOf: u, ofType: "public.plain-text") as! SakuraDocument
    NSDocumentController.shared.addDocument(d); d.makeWindowControllers(); d.showWindows(); let w = d.editorWindowController!, t = w.textView; spin(0.2); if inPlace { d.replace(with: u); if env["READD"] == "1" { NSFileCoordinator.removeFilePresenter(d); NSFileCoordinator.addFilePresenter(d) }; spin(0.2) }
    act(u, dir); spin(0.6); out("\(name)"); out("   之后：fileURL \(rel(d.fileURL?.path ?? "nil")) 核心 \(rel(d.editor.path)) 标题「\(w.window!.title)」 类型 \(d.editor.typeName)")
    spin(4); if !notes.isEmpty { out("   4 秒内 \(notes)"); notes = [] }
    t.insertText("X", replacementRange: NSRange(location: NSNotFound, length: 0)); let ok = CommandTable.perform(30103, from: t); spin(0.8); sheet(w.window!)
    out("   改了以后上書き保存 \(ok ? "" : "（没有执行）")\(notes.isEmpty ? "没有提示" : "\(notes)") 修改标记 \(d.editor.isModified)"); notes = []
    out("   结果：fileURL \(rel(d.fileURL?.path ?? "nil")) 核心 \(rel(d.editor.path)) 标题「\(w.window!.title)」｜\(tree(dir))")
    spin(3.5); if !notes.isEmpty { out("   再过 3.5 秒 \(notes)"); notes = [] }
    d.updateChangeCount(.changeCleared); d.close(); spin(0.1) }
sit("A mv で改名") { u, d in try! fm.moveItem(at: u, to: d.appendingPathComponent("b.txt")) }
sit("B Finder で改名") { u, d in coordinated(u, d.appendingPathComponent("b.txt")) }
sit("C Finder で別のフォルダーへ") { u, d in coordinated(u, d.appendingPathComponent("sub/a.txt")) }
sit("D rm で削除") { u, d in try! fm.removeItem(at: u) }
sit("E 削除して作り直す（git など）") { u, d in try! fm.removeItem(at: u); try! Data("新\r\n".utf8).write(to: u) }
sit("F 一時ファイルから置き換え（vim など）") { u, d in let x = d.appendingPathComponent("tmp"); try! Data("新\r\n".utf8).write(to: x); rename(x.path, u.path) }
sit("G 元を a.bak に改名して作り直す") { u, d in try! fm.moveItem(at: u, to: d.appendingPathComponent("a.bak")); try! Data("新\r\n".utf8).write(to: u) }
sit("H Finder で拡張子を変える") { u, d in coordinated(u, d.appendingPathComponent("a.html")) }
sit("I 読み取り専用になった") { u, d in chmod(u.path, 0o444) }
sit("J mv でフォルダーごと改名") { u, d in let s = d.appendingPathComponent("sub"); try! fm.removeItem(at: s); let e = d.deletingLastPathComponent().appendingPathComponent("J2"); try! fm.moveItem(at: d, to: e); try! fm.createDirectory(at: d, withIntermediateDirectories: true); try! fm.moveItem(at: e, to: d.appendingPathComponent("moved")) }
sit("K 同じ名前のフォルダーになった") { u, d in try! fm.removeItem(at: u); try! fm.createDirectory(at: u, withIntermediateDirectories: true) }
sit("L 改名して、また戻す（Finder）") { u, d in coordinated(u, d.appendingPathComponent("b.txt")); coordinated(d.appendingPathComponent("b.txt"), u) }
if CommandLine.arguments.count > 1 { sit("M ゴミ箱へ（この盤のゴミ箱）") { u, d in var r: NSURL?; var done = false; Thread.detachNewThread { try? fm.trashItem(at: u, resultingItemURL: &r); done = true }; while !done { spin(0.02) }; out("   → \(rel(r?.path ?? "失敗"))") } }
try? fm.removeItem(at: base); finishHost()
