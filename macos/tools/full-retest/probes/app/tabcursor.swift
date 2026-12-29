// タブをドラッグしている間のマウスの形（原版 CTabWnd::OnTabMouseMove の DRAG_DRAG）：
//   タブの上＝ふつうの矢印、自分の窓口の中＝禁止、窓口の外＝分離の形、ほかの編集の窓口の上＝結合の形
//   ./host.sh build tabcursor opt; OPT=1 ./host.sh run tabcursor
import AppKit
import EditorBridge
startHost(); LaunchOptions.registerDefaults(); LastWindowCheck.terminate = { }; LaunchOptions.terminate = { }; OutlineWindowController.hidesOnDeactivate = false
EditorTextView.selectImeTarget = { _ in }; _ = SakuraDocumentController(); L10n.language = "ja"; EditorCore.uiLanguage = L10n.coreLanguage
_ = EditorCore.setCommonSettings(["bDispTabWnd": "1", "bDispTabWndMultiWin": "0"], section: "Common")
func open(_ x: CGFloat) -> EditorWindowController {
    let d = SakuraDocument(); NSDocumentController.shared.addDocument(d); d.makeWindowControllers(); let c = d.editorWindowController!
    c.window?.setFrame(NSRect(x: x, y: 300, width: 600, height: 300), display: false); c.window?.orderFront(nil); c.window?.layoutIfNeeded(); spin(0.2); return c
}
let a = open(100), b = open(100), c = open(100); TabGroup.separate(c); c.window?.setFrame(NSRect(x: 800, y: 300, width: 500, height: 300), display: false); spin(0.3)
let front = [a, b].first { $0.window?.isVisible == true && $0.tabBarView != nil } ?? b; guard let bar = front.tabBarView, bar.tabRects.count >= 2 else { out("！タブが 2 つない \(front.tabBarView?.tabRects.count ?? -1)"); finishHost(); exit(3) }
out("手前の窓口のタブ \(bar.tabRects.count) 個、別のグループの窓口 見える \(c.window!.isVisible) \(c.window!.frame)")
func event(_ t: NSEvent.EventType, _ inWindow: NSPoint) -> NSEvent { NSEvent.mouseEvent(with: t, location: inWindow, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: front.window!.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)! }
func name(_ x: NSCursor) -> String { x == .arrow ? "矢印" : x == .operationNotAllowed ? "禁止" : x == .iBeam ? "I" : "ほか（\(Int(x.image.size.width))×\(Int(x.image.size.height))）" }
let ours = [front, c]; TabGroup.windowAt = { p in ours.compactMap(\.window).first { $0.frame.contains(p) } }	// 画面に出ているほかの App の窓口に左右されないように
let start = bar.convert(NSPoint(x: bar.tabRects[1].midX, y: bar.tabRects[1].midY), to: nil)
func drag(_ what: String, _ p: NSPoint, _ want: String) {
    NSCursor.iBeam.set(); bar.mouseDown(with: event(.leftMouseDown, start)); bar.mouseDragged(with: event(.leftMouseDragged, NSPoint(x: start.x + 6, y: start.y))); bar.mouseDragged(with: event(.leftMouseDragged, p)); let got = name(NSCursor.current)
    out("\(got.hasPrefix(want) ? "OK" : "NG") \(what)：原版「\(want)」、Mac「\(got)」"); bar.press9Clear()
}
extension TabBarView { func press9Clear() { mouseUp(with: event(.leftMouseUp, start)) } }	// 元の位置で放す（何も起きない）
drag("自分のほかのタブの上（並べ替え）", bar.convert(NSPoint(x: bar.tabRects[0].midX, y: bar.tabRects[0].midY), to: nil), "矢印")
drag("自分の窓口の本文の上", NSPoint(x: 300, y: 80), "禁止")
drag("窓口の外（何もない所。放すと新しい窓口）", NSPoint(x: 300, y: -120), "ほか")
let over = front.window!.convertPoint(fromScreen: NSPoint(x: c.window!.frame.midX, y: c.window!.frame.midY)); drag("別のグループの窓口の上（放すとそこへ移る）", over, "ほか")
// タブを押したまま少し動いたとき（原版 DRAG_CHECK：元のタブの上なら、まだドラッグにしない。放すと切り替わる）
let keep = bar.onSelect; var picked: [ObjectIdentifier] = []; bar.onSelect = { picked.append($0) }
func press(_ what: String, _ moves: [NSPoint], _ up: NSPoint, _ want: Bool) {
    picked = []; bar.mouseDown(with: event(.leftMouseDown, start)); for m in moves { bar.mouseDragged(with: event(.leftMouseDragged, m)) }; bar.mouseUp(with: event(.leftMouseUp, up)); let got = picked == [bar.tabs[1].id]
    out("\(got == want ? "OK" : "NG") \(what)：原版は\(want ? "切り替わる" : "切り替わらない")、Mac は\(got ? "切り替わる" : "切り替わらない")")
}
press("押して、動かさずに放す", [], start, true)
press("押して、3 点動いて放す", [NSPoint(x: start.x + 3, y: start.y)], NSPoint(x: start.x + 3, y: start.y), true)
press("押して、右へ 6 点動いて（同じタブの上で）放す", [NSPoint(x: start.x + 3, y: start.y), NSPoint(x: start.x + 6, y: start.y)], NSPoint(x: start.x + 6, y: start.y), true)
press("押して、下へ 5 点動いて（同じタブの上で）放す", [NSPoint(x: start.x, y: start.y - 5)], NSPoint(x: start.x, y: start.y - 5), true)
bar.onSelect = keep
out("タブの大きさ \(bar.tabRects[1])")
finishHost()
