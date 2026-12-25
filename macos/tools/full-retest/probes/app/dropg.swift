// dropg：フォルダーのドロップ、Grep の「フォルダー」欄へのドロップ、どの部品がドロップを受け取るか（S248〜S250）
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

let sub = folder.appendingPathComponent("フォルダー"); try! FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)
let (d1, v1) = untitled(); _ = d1
func show(_ v: NSView) -> String { "\(type(of: v)) 收的种类 \(v.registeredDraggedTypes.map(\.rawValue).joined(separator: ","))" }
func tryDrop(_ v: NSView, _ url: URL, _ what: String, _ value: () -> String) {
    board.clearContents(); board.writeObjects([url as NSURL]); let b = v.bounds, info = FakeDrag(v.window, [.copy, .generic, .link], v.convert(NSPoint(x: b.minX + 40, y: b.midY), to: nil), nil, board)
    let before = value(), e = v.draggingEntered(info); var ok = false; if e != [] { _ = v.draggingUpdated(info); if v.prepareForDragOperation(info) { ok = v.performDragOperation(info); v.concludeDragOperation(info) } }
    out("\(what)：\(show(v)) 进入 \(e.rawValue) 放下 \(ok) 「\(before)」→「\(value().replacingOccurrences(of: folder.path, with: "…"))」")
}
let g = GrepDialogController(replace: false, state: v1.grepDialogState, currentFilePath: "", sourceToken: GrepCore.sourceToken(v1.grepSourceID))!
g.window.orderFront(nil); spin(0.1)
for id in ["IDC_COMBO_FOLDER", "IDC_COMBO_TEXT"] {
    let c = g.page.control(id) as! NSComboBox; c.stringValue = ""
    tryDrop(c, sub, "Grep \(id)（没有在编辑）") { c.stringValue }
    c.stringValue = ""; g.window.makeFirstResponder(c); spin(0.05); if let ed = c.currentEditor() as? NSTextView { tryDrop(ed, sub, "Grep \(id)（正在编辑）") { ed.string } }
}
let w = d1.editorWindowController!.window!
func walk(_ v: NSView, _ d: Int) { if !v.registeredDraggedTypes.isEmpty { out(String(repeating: " ", count: d) + show(v)) }; v.subviews.forEach { walk($0, d + 1) } }
out("编辑窗口里能收拖放的部件："); walk(w.contentView!.superview!, 0); out("窗口本身：\(w.contentView!.superview!.registeredDraggedTypes.map(\.rawValue))")
board.releaseGlobally(); try? FileManager.default.removeItem(at: folder); finishHost()
