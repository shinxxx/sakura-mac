// S436：オートスクロールを始めたあと、マウスを動かさずにもう一度押す（印〔32×32〕の上）と終わるか（原版 CAutoScrollWnd::OnLButtonDown・OnMButtonDown・OnRButtonDown）。
//   ./host.sh build markerclick opt; OPT=1 ./host.sh run markerclick
// 注意：中ボタンは、印（NSImageView）の otherMouseDown を直接呼ぶと「終わらない」ように見える（第 9 次で一度まちがえて問題に数えた）。
// 本物のマウスでは NSWindow.sendEvent が中ボタンを編集画面へ回すので、終わる（GitHub の macOS 26 で ci-only/mousetest.swift でも確かめた）。中ボタンは必ず w.sendEvent で送る
import AppKit
import EditorBridge
startHost(); LaunchOptions.registerDefaults(); LastWindowCheck.terminate = { }; LaunchOptions.terminate = { }; OutlineWindowController.hidesOnDeactivate = false
EditorTextView.selectImeTarget = { _ in }; _ = SakuraDocumentController(); L10n.language = "ja"; EditorCore.uiLanguage = L10n.coreLanguage
var fake = NSPoint.zero; EditorTextView.autoScrollMouseLocation = { fake }; EditorTextView.autoScrollUsesTimer = false
let d = SakuraDocument(); NSDocumentController.shared.addDocument(d); d.makeWindowControllers(); let c = d.editorWindowController!, v = c.textView, w = c.window!
_ = d.editor.insert((1...400).map { "line \($0) alpha" }.joined(separator: "\n"), at: EditorPosition(line: 0, column: 0)); v.contentDidChange(); d.updateChangeCount(.changeCleared)
w.setContentSize(NSSize(width: 800, height: 500)); w.orderFront(nil); w.layoutIfNeeded(); spin(0.2)
let mid = v.convert(NSPoint(x: v.visibleRect.midX, y: v.visibleRect.midY), to: nil)	// 窓口の座標
func event(_ t: NSEvent.EventType, _ p: NSPoint) -> NSEvent { NSEvent.mouseEvent(with: t, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 0)! }
func middle(_ t: CGEventType, _ p: NSPoint) -> NSEvent {
    let s = w.convertPoint(toScreen: p), e = CGEvent(mouseEventSource: nil, mouseType: t, mouseCursorPosition: CGPoint(x: s.x, y: NSScreen.screens[0].frame.height - s.y), mouseButton: .center)!; return NSEvent(cgEvent: e)!
}
func hit(_ p: NSPoint) -> NSView? { let f = w.contentView!.superview!; return f.hitTest(f.convert(p, from: nil)) }
var bad = 0
for (where_, off) in [("印の真ん中（動かさない）", NSPoint.zero), ("印の端（12 点ずれる）", NSPoint(x: 12, y: 12)), ("印の外（40 点ずれる）", NSPoint(x: 40, y: 40))] {
    for b in ["左", "右"] {
        if v.autoScroll.mode != 0 { v.autoScrollExit() }
        fake = w.convertPoint(toScreen: mid); guard let first = hit(mid) else { out("！送り先がない"); continue }
        first.otherMouseDown(with: middle(.otherMouseDown, mid)); first.otherMouseUp(with: middle(.otherMouseUp, mid)); let started = v.autoScroll.mode, shown = v.autoScroll.marker != nil
        let p = NSPoint(x: mid.x + off.x, y: mid.y + off.y); fake = w.convertPoint(toScreen: p); guard let to = hit(p) else { out("！送り先がない"); continue }
        switch b {
        case "左": to.mouseDown(with: event(.leftMouseDown, p)); to.mouseUp(with: event(.leftMouseUp, p))
        default: to.rightMouseDown(with: event(.rightMouseDown, p))
        }
        let ok = started == 2 && shown && v.autoScroll.mode == 0; if !ok { bad += 1 }
        out("\(ok ? "OK" : "NG") \(where_)で\(b)ボタン：始めた mode \(started) 印 \(shown)、送り先 \(type(of: to)) → mode \(v.autoScroll.mode)、印 \(v.autoScroll.marker == nil ? "消えた" : "残っている")")
    }
}
out("── 中ボタン（NSWindow.sendEvent に渡す）")
/// 印が消えるときの呼び出し元を記録する（どの道で編集画面に届いたか）
final class Watcher: NSView { static var stack: [String] = []; override func viewWillMove(toWindow new: NSWindow?) { if new == nil { Self.stack = Thread.callStackSymbols } } }
func windowMiddle(_ t: CGEventType, _ p: NSPoint) -> NSEvent {
    let s = w.convertPoint(toScreen: p), e = CGEvent(mouseEventSource: nil, mouseType: t, mouseCursorPosition: CGPoint(x: s.x, y: NSScreen.screens[0].frame.height - s.y), mouseButton: .center)!
    e.setIntegerValueField(.mouseEventWindowUnderMousePointer, value: Int64(w.windowNumber)); e.setIntegerValueField(.mouseEventWindowUnderMousePointerThatCanHandleThisEvent, value: Int64(w.windowNumber)); return NSEvent(cgEvent: e)!
}
for (where_, off) in [("印の真ん中（動かさない）", NSPoint.zero), ("印の端（12 点ずれる）", NSPoint(x: 12, y: 12)), ("印の外（40 点ずれる）", NSPoint(x: 40, y: 40))] {
    if v.autoScroll.mode != 0 { v.autoScrollExit() }
    fake = w.convertPoint(toScreen: mid); let d1 = windowMiddle(.otherMouseDown, mid); w.sendEvent(d1); w.sendEvent(windowMiddle(.otherMouseUp, mid)); let started = v.autoScroll.mode, shown = v.autoScroll.marker != nil
    v.autoScroll.marker?.addSubview(Watcher(frame: NSRect(x: 0, y: 0, width: 1, height: 1))); let p = NSPoint(x: mid.x + off.x, y: mid.y + off.y); fake = w.convertPoint(toScreen: p); w.sendEvent(windowMiddle(.otherMouseDown, p)); let afterDown = v.autoScroll.mode; w.sendEvent(windowMiddle(.otherMouseUp, p))
    if ProcessInfo.processInfo.environment["PROBE8_TRACE"] != nil { Watcher.stack.prefix(22).forEach { out("    " + $0) } }; Watcher.stack = []
    let ok = started == 2 && shown && v.autoScroll.mode == 0; if !ok { bad += 1 }
    out("\(ok ? "OK" : "NG") \(where_)で中ボタン：送った窓口 \(d1.window === w)・\(d1.buttonNumber)・\(d1.locationInWindow) → 始めた mode \(started) 印 \(shown)、送り先 \(hit(p).map { String(describing: type(of: $0)) } ?? "なし") → 押したとき mode \(afterDown)、放したあと \(v.autoScroll.mode)")
}
out("だめ \(bad)"); finishHost()
