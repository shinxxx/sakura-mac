// S438：マウスが本文でない所（ルーラー・スクロールバー・ミニマップ・ステータスメッセージの札）にあるとき、中ボタン・サイドボタン・⌃＋ホイールが効くか。
//   原版はルーラーも本文も 1 つの CEditView（OnMBUTTONDOWN・OnXLBUTTONUP・OnMOUSEWHEEL は場所を見ない）、ミニマップも CEditView。送り先は窓口（NSWindow.sendEvent）が決める
//   ./host.sh build regions opt; OPT=1 ./host.sh run regions
import AppKit
import EditorBridge
startHost(); LaunchOptions.registerDefaults(); LastWindowCheck.terminate = { }; LaunchOptions.terminate = { }; OutlineWindowController.hidesOnDeactivate = false
EditorTextView.selectImeTarget = { _ in }; _ = SakuraDocumentController(); L10n.language = "ja"; EditorCore.uiLanguage = L10n.coreLanguage
var fake = NSPoint.zero; EditorTextView.autoScrollMouseLocation = { fake }; EditorTextView.autoScrollUsesTimer = false
// サイドボタン 1 に「すべて選択」（F_SELECTALL 30401）を割り当てる
func assign(_ index: Int, _ code: Int) {
    let key = String(format: "KeyBind[%03d]", index); guard let old = EditorCore.commonSetting(section: "KeyBind", key: key) else { out("！\(key) がない"); return }
    var parts = old.components(separatedBy: ","); guard parts.count > 1 else { out("！\(key)=\(old)"); return }; parts[1] = "\(code)"; _ = EditorCore.setCommonSettings([key: parts.joined(separator: ",")], section: "KeyBind"); out("\(key)：\(old) → \(EditorCore.commonSetting(section: "KeyBind", key: key) ?? "nil")")
}
assign(3, 30401)
_ = EditorCore.setCommonSettings(["bDispMiniMap": "1", "bScrollBarHorz": "1", "bDispSTATUSBAR": "0"], section: "Common")
let d = SakuraDocument(); NSDocumentController.shared.addDocument(d); d.makeWindowControllers(); let c = d.editorWindowController!, v = c.textView, w = c.window!
_ = d.editor.insert((1...400).map { "line \($0) alpha " + String(repeating: "x", count: 150) }.joined(separator: "\n"), at: EditorPosition(line: 0, column: 0)); v.contentDidChange(); d.updateChangeCount(.changeCleared)
w.setContentSize(NSSize(width: 900, height: 500)); w.orderFront(nil); w.layoutIfNeeded(); spin(0.3)
let sv = v.enclosingScrollView!; sv.scrollerStyle = .legacy; sv.hasHorizontalScroller = true; sv.tile(); v.sendStatusMessage("テスト", persistent: true); w.layoutIfNeeded(); spin(0.2)
let frameView = w.contentView!.superview!
func hit(_ p: NSPoint) -> NSView? { frameView.hitTest(frameView.convert(p, from: nil)) }
func inWindow(_ x: NSView, _ fx: CGFloat = 0.5, _ fy: CGFloat = 0.5) -> NSPoint { x.convert(NSPoint(x: x.bounds.minX + x.bounds.width * fx, y: x.bounds.minY + x.bounds.height * fy), to: nil) }
func all(_ x: NSView) -> [NSView] { [x] + x.subviews.flatMap(all) }
let views = all(w.contentView!), clip = sv.contentView
var spots: [(String, NSPoint)] = [("本文", inWindow(clip, 0.6, 0.5)), ("行番号", inWindow(clip, 0.01, 0.5))]
if let r = views.first(where: { $0 is EditorRulerView && !$0.isHidden && $0.bounds.height > 0 }) { spots.append(("ルーラー", inWindow(r, 0.6, 0.4))) } else { out("！ルーラーがない") }
if let s = sv.verticalScroller, !s.isHidden { spots.append(("縦のスクロールバー", inWindow(s, 0.5, 0.8))) } else { out("！縦のスクロールバーがない") }
if let s = sv.horizontalScroller, !s.isHidden { spots.append(("横のスクロールバー", inWindow(s, 0.8, 0.5))) } else { out("！横のスクロールバーがない") }
if let m = views.first(where: { $0 is MiniMapView }) { spots.append(("ミニマップ", inWindow(m.enclosingScrollView ?? m, 0.4, 0.5))) } else { out("！ミニマップがない") }
if let l = views.first(where: { $0 is StatusMessageLabel && !$0.isHidden }) { spots.append(("ステータスメッセージの札", inWindow(l, 0.5, 0.5))) } else { out("！札がない") }
/// 本物のマウスと同じように、窓口の sendEvent に渡す（12-29 まで部品の otherMouseDown などを直接呼んでいて、本物では効くものまで「効かない」と出ていた：
///   中・サイドボタンは AppKit の _routeOtherMouseDownEvent が送り先を決める）
func cg(_ e: CGEvent, _ p: NSPoint) -> NSEvent {
    let s = w.convertPoint(toScreen: p); e.location = CGPoint(x: s.x, y: NSScreen.screens[0].frame.height - s.y)
    e.setIntegerValueField(.mouseEventWindowUnderMousePointer, value: Int64(w.windowNumber)); e.setIntegerValueField(.mouseEventWindowUnderMousePointerThatCanHandleThisEvent, value: Int64(w.windowNumber)); return NSEvent(cgEvent: e)!
}
func other(_ t: CGEventType, _ p: NSPoint, _ b: Int64) -> NSEvent { let e = CGEvent(mouseEventSource: nil, mouseType: t, mouseCursorPosition: .zero, mouseButton: .center)!; e.setIntegerValueField(.mouseEventButtonNumber, value: b); return cg(e, p) }
func wheel(_ n: Int32, _ flags: CGEventFlags, _ p: NSPoint) -> NSEvent { let e = CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: n, wheel2: 0, wheel3: 0)!; e.flags = flags; return cg(e, p) }
var bad = 0
w.setFrameOrigin(.zero); spin(0.1)	// イベントの位置は画面の座標になる（窓口の番号を入れても NSEvent.window にならない）ので、窓口を画面の左下に合わせて同じにする
do { let p = spots[0].1, e = other(.otherMouseDown, p, 2), x = wheel(1, [], p); out("イベント：窓口の左下 \(w.frame.origin)、位置 \(p) → \(e.locationInWindow)・\(x.locationInWindow)、ボタン \(e.buttonNumber)") }
for (name, p) in spots {
    guard let to = hit(p) else { out("！\(name)：送り先がない \(p)"); continue }
    if v.autoScroll.mode != 0 { v.autoScrollExit() }; v.clearSelection(); fake = w.convertPoint(toScreen: p)
    w.sendEvent(other(.otherMouseDown, p, 2)); w.sendEvent(other(.otherMouseUp, p, 2)); let auto = v.autoScroll.mode == 2; if v.autoScroll.mode != 0 { v.autoScrollExit() }
    w.sendEvent(other(.otherMouseDown, p, 3)); w.sendEvent(other(.otherMouseUp, p, 3)); let side = v.hasSelection; v.clearSelection()
    let before = v.lineHeight; w.sendEvent(wheel(1, .maskControl, p)); spin(0.05); let zoomed = v.lineHeight != before; if zoomed { w.sendEvent(wheel(-1, .maskControl, p)); spin(0.05) }
    let top = clip.bounds.minY; w.sendEvent(wheel(-3, [], p)); spin(0.05); let scrolled = clip.bounds.minY != top; w.sendEvent(wheel(3, [], p)); spin(0.05)
    let ok = auto && side && zoomed; if !ok { bad += 1 }
    out("\(ok ? "OK" : "NG") \(name)（\(type(of: to))）：中ボタン＝オートスクロール \(auto ? "始まる" : "始まらない")、サイドボタン \(side ? "効く" : "効かない")、⌃＋ホイール（フォントサイズ） \(zoomed ? "効く" : "効かない")、ふつうのホイール \(scrolled ? "スクロールする" : "本文は動かない")")
}
out("だめ \(bad)"); finishHost()
