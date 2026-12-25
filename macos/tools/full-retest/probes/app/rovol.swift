import AppKit
import EditorBridge
// 書き込めないディスク（読み取り専用のディスクイメージ・DVD など）のファイル：開く・打つ・上書き保存・別の所へ保存
var notes: [String] = []
extension NSApplication { @objc dynamic func probe_present(_ e: Error) -> Bool { notes.append("错误「\(e.localizedDescription)」"); return true } }
extension NSAlert { @objc dynamic func probe_modal() -> NSApplication.ModalResponse { notes.append("对话框「\(messageText)｜\(informativeText.prefix(80))」"); return .alertFirstButtonReturn }
    @objc dynamic func probe_sheet(_ w: NSWindow, completionHandler h: ((NSApplication.ModalResponse) -> Void)?) { notes.append("附页「\(messageText)｜\(informativeText.prefix(80))」"); h?(.alertFirstButtonReturn) } }
startHost(); LaunchOptions.registerDefaults(); EditorTextView.messageHandler = { notes.append("消息「\($0 ?? "beep")」") }; EditorTextView.selectImeTarget = { _ in }; EditorTextView.caretBlinks = { _ in false }
for (c, a, b) in [(NSApplication.self as AnyClass, #selector(NSApplication.presentError(_:) as (NSApplication) -> (Error) -> Bool), #selector(NSApplication.probe_present(_:))), (NSAlert.self, #selector(NSAlert.runModal), #selector(NSAlert.probe_modal)), (NSAlert.self, #selector(NSAlert.beginSheetModal(for:completionHandler:)), #selector(NSAlert.probe_sheet(_:completionHandler:)))] { if let x = class_getInstanceMethod(c, a), let y = class_getInstanceMethod(c, b) { method_exchangeImplementations(x, y) } }
_ = SakuraDocumentController(); LastWindowCheck.terminate = { }
let u = URL(fileURLWithPath: CommandLine.arguments[1])
for lock in [true, false] {
    Ini.common.set("bUneditableIfUnwritable", lock)
    var doc: SakuraDocument?; NSDocumentController.shared.openDocument(withContentsOf: u, display: true) { d, _, e in doc = d as? SakuraDocument; if let e { notes.append("\(e.localizedDescription)") } }; let t0 = Date(); while doc == nil && Date().timeIntervalSince(t0) < 5 { spin(0.02) }
    guard let d = doc, let v = d.editorWindowController?.textView else { out("開けない \(notes)"); break }
    spin(0.3); out("「書き込み禁止なら編集できない」\(lock ? "オン" : "オフ")：タイトル「\(v.window?.title ?? "")」 \(notes)"); notes = []
    let before = d.editor.text; v.insertText("Z", replacementRange: NSRange(location: NSNotFound, length: 0)); spin(0.2); out("  打つ：\(d.editor.text == before ? "変わらない" : "入った") 変更あり=\(d.editor.isModified) \(notes)"); notes = []
    let ok = CommandTable.perform(30103, from: v); spin(0.8); let sheet = v.window?.attachedSheet; func texts(_ x: NSView) -> [String] { ((x as? NSTextField).map { [$0.stringValue] } ?? []) + x.subviews.flatMap(texts) }
    out("  上書き保存：実行=\(ok) 変更あり=\(d.editor.isModified) \(notes) 附页=\(sheet.map { texts($0.contentView!).filter { !$0.isEmpty }.joined(separator: "｜") } ?? "なし")"); notes = []; if let sheet { v.window?.endSheet(sheet); spin(0.2) }
    let other = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("rovol-\(getpid()).txt"); var done = false
    d.save(to: other, ofType: d.fileType ?? "public.plain-text", for: .saveAsOperation) { e in done = true; if let e { notes.append("別の所へ：\(e.localizedDescription)") } }; let t1 = Date(); while !done && Date().timeIntervalSince(t1) < 5 { spin(0.02) }
    spin(0.3); out("  別の所へ名前を付けて保存：タイトル「\(v.window?.title ?? "")」 ファイル=\(((try? Data(contentsOf: other))?.count).map { "\($0) バイト" } ?? "なし") \(notes)"); notes = []
    try? FileManager.default.removeItem(at: other); d.editor.setUnmodified(); d.updateChangeCount(.changeCleared); d.close(); spin(0.2)
}
finishHost()
