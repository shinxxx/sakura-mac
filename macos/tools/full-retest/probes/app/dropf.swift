import AppKit
import EditorBridge
// ファイルのドロップ：本物の performDragOperation を通す（パス名・ファイル名・開く・フォルダー・開いているファイル・上限）
extension NSApplication { @objc dynamic func probe_present(_ e: Error) -> Bool { shownErrors.append(e.localizedDescription); return true }
    @objc dynamic func probe_present5(_ e: Error, modalFor w: NSWindow, delegate: Any?, didPresent s: Selector?, contextInfo: UnsafeMutableRawPointer?) { shownErrors.append("sheet " + e.localizedDescription) } }
var shownErrors: [String] = [], messages: [String] = []
startHost(); EditorTextView.messageHandler = { messages.append($0 ?? "beep") }; EditorTextView.selectImeTarget = { _ in }
if let a = class_getInstanceMethod(NSApplication.self, #selector(NSApplication.presentError(_:) as (NSApplication) -> (Error) -> Bool)), let b = class_getInstanceMethod(NSApplication.self, #selector(NSApplication.probe_present(_:))) { method_exchangeImplementations(a, b) }
final class FakeDrag: NSObject, NSDraggingInfo {
    let window: NSWindow?; let mask: NSDragOperation; let place: NSPoint; let source: Any?; let board: NSPasteboard
    init(_ w: NSWindow?, _ m: NSDragOperation, _ p: NSPoint, _ s: Any?, _ b: NSPasteboard) { window = w; mask = m; place = p; source = s; board = b }
    var draggingDestinationWindow: NSWindow? { window }; var draggingSourceOperationMask: NSDragOperation { mask }; var draggingLocation: NSPoint { place }
    var draggedImageLocation: NSPoint { place }; var draggedImage: NSImage? { nil }; var draggingPasteboard: NSPasteboard { board }; var draggingSource: Any? { source }
    var draggingSequenceNumber: Int { 1 }; func slideDraggedImage(to screenPoint: NSPoint) {}
    var draggingFormation: NSDraggingFormation = .default; var animatesToDestination = false; var numberOfValidItemsForDrop = 1
    func enumerateDraggingItems(options enumOpts: NSDraggingItemEnumerationOptions, for view: NSView?, classes classArray: [AnyClass], searchOptions: [NSPasteboard.ReadingOptionKey: Any], using block: @escaping (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void) {}
    var springLoadingHighlight: NSSpringLoadingHighlight { .none }; func resetSpringLoading() {}
}
final class Controller: NSDocumentController {}; _ = Controller()
let folder = URL(fileURLWithPath: FileManager.default.temporaryDirectory.path).appendingPathComponent("probe8-dropf-\(getpid())").resolvingSymlinksInPath(); try! FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
let board = NSPasteboard(name: NSPasteboard.Name("probe8-dropf-\(getpid())"))
func file(_ n: String, _ t: String = "内容\n") -> URL { let u = folder.appendingPathComponent(n); try! Data(t.utf8).write(to: u); return u }
func docs() -> [SakuraDocument] { NSDocumentController.shared.documents.compactMap { $0 as? SakuraDocument } }
func names() -> String { docs().map { ($0.fileURL?.lastPathComponent ?? "（無題）") + ($0.editor.isModified ? "*" : "") }.joined(separator: ", ") }
func untitled() -> (SakuraDocument, EditorTextView) { let d = try! NSDocumentController.shared.openUntitledDocumentAndDisplay(true) as! SakuraDocument; spin(0.05); return (d, d.editorWindowController!.textView) }
func closeAll() { for d in docs() { d.updateChangeCount(.changeCleared); d.close() }; spin(0.05) }
func drop(_ v: EditorTextView, _ urls: [URL], _ how: EditorTextView.DropFileChoice, extra: String? = nil) -> String {
    board.clearContents(); board.writeObjects(urls.map { $0 as NSURL }); if let extra { board.setString(extra, forType: .string) }
    EditorTextView.chooseDropFileAction = { _, _ in how }; shownErrors = []; messages = []
    let info = FakeDrag(v.window, [.copy, .generic], v.convert(NSPoint(x: v.textOriginX + 1, y: v.lineTop(0) + 3), to: nil), nil, board)
    let e = v.draggingEntered(info), u = v.draggingUpdated(info), ok = v.performDragOperation(info); v.draggingEnded(info); spin(0.6)
    return "进入 \(e.rawValue) 移动 \(u.rawValue) 放下 \(ok)" + (shownErrors.isEmpty ? "" : " 错误 \(shownErrors)") + (messages.isEmpty ? "" : " 消息 \(messages)")
}
out("一次最多 \(Ini.common.int("nDropFileNumMax", default: 0)) 闭じて開く \(Ini.common.bool("bDropFileAndClose"))")
let many = (1...12).map { file("f\($0).txt", "\($0)\n") }
do { let (_, v) = untitled(); out("空窗口放 3 个：" + drop(v, Array(many[0..<3]), .open) + " → " + names()); closeAll() }
do { let (_, v) = untitled(); out("空窗口放 12 个：" + drop(v, many, .open) + " → " + names()); closeAll() }
do { let (_, v) = untitled(); _ = v.document.replace(EditorRange(from: EditorPosition(line: 0, column: 0), to: EditorPosition(line: 0, column: 0)), with: "書きかけ"); out("改过的无标题窗口放 2 个：" + drop(v, Array(many[0..<2]), .open) + " → " + names()); closeAll() }
do { let (_, v) = untitled(); out("同一个文件放两次：" + drop(v, [many[0], many[0]], .open) + " → " + names()); let w = docs()[0].editorWindowController!.textView; out("  再放一次：" + drop(w, [many[0]], .open) + " → " + names()); closeAll() }
do { let (_, v) = untitled(); let sub = folder.appendingPathComponent("フォルダー"); try! FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true); out("放文件夹：" + drop(v, [sub], .open) + " → " + names()); out("  文件夹和文件：" + drop(v, [sub, many[1]], .open) + " → " + names()); closeAll() }
do { let (_, v) = untitled(); out("放不存在的文件：" + drop(v, [folder.appendingPathComponent("無い.txt")], .open) + " → " + names()); closeAll() }
do { let (_, v) = untitled(); let link = folder.appendingPathComponent("リンク.txt"); try! FileManager.default.createSymbolicLink(at: link, withDestinationURL: many[2]); out("放符号链接：" + drop(v, [link], .open) + " → " + names()); closeAll() }
do { let (_, v) = untitled(); let n = file("名 前 #%?&'\"é が.txt"); out("特别的名字：" + drop(v, [n], .open) + " → " + names()); closeAll(); let (_, w) = untitled(); out("  贴路径：" + drop(w, [n, many[3]], .path) + " → " + w.document.text.replacingOccurrences(of: folder.path, with: "…").debugDescription); out("  贴文件名：" + drop(w, [n], .fileName) + " → " + w.document.text.replacingOccurrences(of: folder.path, with: "…").debugDescription); closeAll() }
do { let (_, v) = untitled(); out("文件＋文字（从别的 App 拖图片时）：" + drop(v, [many[4]], .open, extra: "説明") + " → " + names()); closeAll() }
do { let (_, v) = untitled(); board.clearContents(); board.writeObjects([URL(string: "https://example.invalid/a?b=1")! as NSURL]); let info = FakeDrag(v.window, [.copy, .link], v.convert(NSPoint(x: v.textOriginX + 1, y: v.lineTop(0) + 3), to: nil), nil, board); let e = v.draggingEntered(info), ok = v.performDragOperation(info); out("放网址（没有文字的形式）：进入 \(e.rawValue) 放下 \(ok) → \(v.document.text.debugDescription)"); board.clearContents(); board.setString("https://example.invalid/", forType: .string); let ok2 = v.performDragOperation(info); out("  网址＋文字：放下 \(ok2) → \(v.document.text.debugDescription)"); closeAll() }
do { let (_, v) = untitled(); v.document.viewMode = true; board.clearContents(); board.setString("x", forType: .string); let info = FakeDrag(v.window, [.copy], v.convert(NSPoint(x: v.textOriginX + 1, y: v.lineTop(0) + 3), to: nil), nil, board); out("ビューモード 放文字：进入 \(v.draggingEntered(info).rawValue) 放下 \(v.performDragOperation(info)) → \(v.document.text.debugDescription)"); out("  放文件：" + drop(v, [many[5]], .open) + " → " + names()); closeAll() }
do { Ini.common.set("bDropFileAndClose", true); let (_, v) = untitled(); _ = drop(v, [many[0]], .open); let w = docs()[0].editorWindowController!.textView; out("「閉じて開く」：放 3 个 " + drop(w, Array(many[3..<6]), .open) + " → " + names()); closeAll() }
board.releaseGlobally(); try? FileManager.default.removeItem(at: folder); finishHost()
