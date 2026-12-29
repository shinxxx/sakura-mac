// S437：選んだ字の上を、⌥（Mac の「コピー」の修飾キー）を押したまま押して動かすと、ドラッグになるか。
//   ./host.sh build dragmods opt; OPT=1 ./host.sh run dragmods
// 原版 CEditView::OnLBUTTONDOWN は、選択範囲の中かどうかを先に見て（DragSelection）、そのあとで Alt（矩形選択）を見る。Ctrl を押したまま始めるとコピーになる。
// macOS の普通の欄（NSTextView）でどうなるかも、同じ操作で比べる
import AppKit
import EditorBridge
startHost(); LaunchOptions.registerDefaults(); LastWindowCheck.terminate = { }; LaunchOptions.terminate = { }; OutlineWindowController.hidesOnDeactivate = false
EditorTextView.selectImeTarget = { _ in }; _ = SakuraDocumentController(); L10n.language = "ja"; EditorCore.uiLanguage = L10n.coreLanguage
var drags = 0; EditorTextView.startDrag = { _, _, _ in drags += 1 }
let d = SakuraDocument(); NSDocumentController.shared.addDocument(d); d.makeWindowControllers(); let c = d.editorWindowController!, v = c.textView, w = c.window!
_ = d.editor.insert((1...40).map { "line \($0) alpha bravo charlie" }.joined(separator: "\n"), at: EditorPosition(line: 0, column: 0)); v.contentDidChange(); d.updateChangeCount(.changeCleared)
w.setContentSize(NSSize(width: 800, height: 500)); w.orderFront(nil); w.layoutIfNeeded(); spin(0.2)
func event(_ t: NSEvent.EventType, _ p: NSPoint, _ f: NSEvent.ModifierFlags, _ n: Int) -> NSEvent { NSEvent.mouseEvent(with: t, location: p, modifierFlags: f, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: n, context: nil, eventNumber: 0, clickCount: 1, pressure: t == .leftMouseUp ? 0 : 1)! }
let mods: [(String, NSEvent.ModifierFlags)] = [("なし", []), ("⌥", .option), ("⇧", .shift), ("⌘", .command)]

out("== Sakura（2 行目の「alpha」を選んでおく）")
var bad = 0
for (name, f) in mods {
    v.clearSelection(); v.setSelection(from: EditorPosition(line: 1, column: 7), to: EditorPosition(line: 1, column: 12)); drags = 0; let was = v.selection.map { d.editor.text(in: $0) } ?? ""
    let row = v.rowAndIndex(of: EditorPosition(line: 1, column: 9)).row, a = v.convert(NSPoint(x: v.textOriginX + v.charWidth * 9.5, y: v.lineTop(row) + v.lineHeight / 2), to: nil), b = NSPoint(x: a.x + 60, y: a.y - 40)
    v.mouseDown(with: event(.leftMouseDown, a, f, w.windowNumber)); for i in 1...6 { v.mouseDragged(with: event(.leftMouseDragged, NSPoint(x: a.x + CGFloat(i) * 10, y: a.y - CGFloat(i) * 40 / 6), f, w.windowNumber)) }
    let box = v.isBoxSelection, now = v.validBoxRange.map { d.editor.boxText($0) } ?? v.selection.map { d.editor.text(in: $0) } ?? "（なし）"
    v.mouseUp(with: event(.leftMouseUp, b, f, w.windowNumber)); let ok = drags == 1; if !ok && f == .option { bad += 1 }
    out("\(ok ? "OK" : f == .option ? "NG" : "－") \(name) を押したまま：選んでいた字「\(was)」→ ドラッグ \(drags) 回、矩形選択 \(box)、選択「\(now.replacingOccurrences(of: "\n", with: "⏎"))」")
}

out("== macOS の普通の欄（NSTextView）で同じ操作")
final class Plain: NSTextView { var drags = 0; override func dragSelection(with event: NSEvent, offset mouseOffset: NSSize, slideBack: Bool) -> Bool { drags += 1; return false } }
let pw = NSWindow(contentRect: NSRect(x: 100, y: 100, width: 600, height: 300), styleMask: [.titled], backing: .buffered, defer: false); pw.isReleasedWhenClosed = false; pw.alphaValue = 0
let p = Plain(frame: pw.contentView!.bounds); p.font = .monospacedSystemFont(ofSize: 13, weight: .regular); p.string = (1...8).map { "line \($0) alpha bravo charlie" }.joined(separator: "\n"); pw.contentView!.addSubview(p); pw.orderFront(nil); spin(0.2)
for (name, f) in mods {
    let r = (p.string as NSString).range(of: "alpha", options: [], range: NSRange(location: 25, length: 40)); p.setSelectedRange(r); p.drags = 0; pw.makeFirstResponder(p)
    let g = p.layoutManager!.boundingRect(forGlyphRange: p.layoutManager!.glyphRange(forCharacterRange: r, actualCharacterRange: nil), in: p.textContainer!), a = p.convert(NSPoint(x: g.midX + p.textContainerOrigin.x, y: g.midY + p.textContainerOrigin.y), to: nil)
    for i in 1...8 { NSApp.postEvent(event(.leftMouseDragged, NSPoint(x: a.x + CGFloat(i) * 8, y: a.y - CGFloat(i) * 5), f, pw.windowNumber), atStart: false) }; NSApp.postEvent(event(.leftMouseUp, NSPoint(x: a.x + 64, y: a.y - 40), f, pw.windowNumber), atStart: false)
    p.mouseDown(with: event(.leftMouseDown, a, f, pw.windowNumber)); spin(0.1); while NSApp.nextEvent(matching: .any, until: nil, inMode: .default, dequeue: true) != nil { }
    let now = p.selectedRanges.map { (p.string as NSString).substring(with: $0.rangeValue) }
    out("\(name) を押したまま：ドラッグ \(p.drags) 回、選択 \(now)")
}
out("だめ \(bad)"); finishHost()
