// S427〜S430：窓口がフォーカスを失った・タブを替えて隠れたときに、マウスやキーで出ていたものが終わるか（原版 CEditView::OnKillFocus）。
//   ./host.sh build focusloss opt; OPT=1 ./host.sh run focusloss
// 本物のフォーカスは動かさない（動いている UI テストのじゃまになる）：キー窓口の印・マウスの位置をこのプログラムの中だけで差し替えて、AppKit と同じ知らせを出す
import AppKit
import EditorBridge
startHost(); LaunchOptions.registerDefaults(); LastWindowCheck.terminate = { }; LaunchOptions.terminate = { }; OutlineWindowController.hidesOnDeactivate = false
EditorTextView.selectImeTarget = { _ in }; _ = SakuraDocumentController(); L10n.language = "ja"; EditorCore.uiLanguage = L10n.coreLanguage
NSApp.mainMenu = MainMenuBuilder.build(installingAppMenus: false)	// 窓口の中のメニューバーの中身
weak var fakeKey: NSWindow?; var fakeMouse = NSPoint(x: 5000, y: 5000)
extension NSWindow {
    @objc dynamic var probe_isKey: Bool { self === fakeKey }
    @objc dynamic var probe_mouseInWindow: NSPoint { convertPoint(fromScreen: fakeMouse) }
}
extension NSEvent { @objc dynamic class func probe_mouse() -> NSPoint { fakeMouse } }
for (c, a, b) in [(NSWindow.self as AnyClass, #selector(getter: NSWindow.isKeyWindow), #selector(getter: NSWindow.probe_isKey)), (NSWindow.self, #selector(getter: NSWindow.mouseLocationOutsideOfEventStream), #selector(getter: NSWindow.probe_mouseInWindow)),
                  (object_getClass(NSEvent.self)!, #selector(getter: NSEvent.mouseLocation), #selector(NSEvent.probe_mouse))] {
    guard let x = class_getInstanceMethod(c, a), let y = class_getInstanceMethod(c, b) else { print("！\(a)"); exit(9) }; method_exchangeImplementations(x, y)
}
/// ほかの窓口を前に（AppKit と同じ順番の知らせ）
func front(_ w: NSWindow?) {
    let old = fakeKey; guard old !== w else { return }; fakeKey = w
    if let old { NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: old) }
    if let w { w.orderFront(nil); NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: w) }
    spin(0.15)
}
_ = EditorCore.setCommonSettings(["bDispTabWnd": "1", "bDispTabWndMultiWin": "0", "bDispTabClose": "2", "bDispMiniMap": "1"], section: "Common"); _ = EditorCore.setCommonSettings(["bToolBarIsFlat": "1"], section: "Toolbar")
func open(_ name: String) -> EditorWindowController {
    let d = SakuraDocument(); NSDocumentController.shared.addDocument(d); d.makeWindowControllers(); let c = d.editorWindowController!
    _ = d.editor.insert((1...400).map { "\(name) \($0) alpha alphabet alps" }.joined(separator: "\n") + "\nal", at: EditorPosition(line: 0, column: 0)); c.textView.contentDidChange(); d.updateChangeCount(.changeCleared)
    c.window?.setContentSize(NSSize(width: 800, height: 500)); front(c.window); c.window?.layoutIfNeeded(); spin(0.2); return c
}
let a = open("a"), b = open("b"); MiniMapSettings.isOn ? () : out("！ミニマップが出ていない"); for c in [a, b] { c.applyMiniMapSetting(); c.window?.layoutIfNeeded() }
out("窓口 a 見える \(a.window!.isVisible)、b 見える \(b.window!.isVisible)（まとめていれば片方だけ）")
func shot(_ v: NSView) -> Data { v.display(); let r = v.bitmapImageRepForCachingDisplay(in: v.bounds)!; v.cacheDisplay(in: v.bounds, to: r); return r.tiffRepresentation! }
func at(_ v: NSView, _ p: NSPoint) { fakeMouse = v.window!.convertPoint(toScreen: v.convert(p, to: nil)) }
func event(_ v: NSView, _ t: NSEvent.EventType) -> NSEvent { NSEvent.mouseEvent(with: t, location: v.window!.mouseLocationOutsideOfEventStream, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: v.window!.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 0)! }
func middle(_ c: EditorWindowController) { at(c.textView, NSPoint(x: c.textView.visibleRect.midX, y: c.textView.visibleRect.midY)) }
var bad = 0; func check(_ name: String, _ shown: Bool, _ gone: Bool, _ note: String) { if !shown { out("！\(name)：始めに出ていない（\(note)）") } else { out("\(gone ? "OK" : "NG") \(name)　\(note)") }; if !shown || !gone { bad += 1 } }
// 単語の説明（辞書 Tip）の辞書
let khp = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("focusloss-\(ProcessInfo.processInfo.processIdentifier).khp"); try! "alphabet /// the words for alphabet\n".write(to: khp, atomically: true, encoding: .utf8)
for c in [a, b] {
    let d = c.textView.document, i = d.typeIndex; for (k, x) in ["bUseKeyWordHelp": "1", "KDct[00]": "1,help,\(khp.path)", "nKeyHelpNum": "1"] { _ = EditorCore.setCommonSetting(x, section: "Types(\(i))", key: k) }
    _ = d.applyTypeSettingChange(i); c.textView.typeSettingsReloaded()
}
for way in ["ほかのタブ", "ほかの App"] {
    front(a.window); middle(a); let go = { way == "ほかのタブ" ? front(b.window) : front(nil) }
    // タブ
    if way == "ほかのタブ", let bar = a.tabBarView {
        let clean = shot(bar); at(bar, NSPoint(x: bar.tabRects[1].midX, y: bar.tabRects[1].midY)); bar.mouseMoved(with: event(bar, .mouseMoved)); let on = shot(bar)
        go(); middle(b); front(a.window); let back = shot(bar); check("\(way)：タブの上のマウスの印", clean != on, back == clean, "戻ったときの絵が最初と同じ \(back == clean)")
        front(b.window); at(bar, NSPoint(x: bar.tabRects[1].midX, y: bar.tabRects[1].midY)); front(a.window); let under = shot(bar); out("（マウスが指しているまま戻ると印が出る \(under == on)）"); middle(a); bar.mouseExited(with: event(bar, .mouseMoved))
    }
    // ミニマップの説明
    if let map = a.paneArea.miniMap?.mapView {
        at(map, NSPoint(x: map.visibleRect.midX, y: map.visibleRect.minY + 30)); map.mouseMoved(with: event(map, .mouseMoved)); spin(0.45); let on = map.shownTipText != nil
        go(); middle(way == "ほかのタブ" ? b : a); front(a.window); spin(0.2); check("\(way)：ミニマップの説明", on, map.shownTipText == nil, "戻ったとき \(map.shownTipText.map { "出ている「\($0.prefix(12))…」" } ?? "消えている")"); map.mouseExited(with: event(map, .mouseMoved))
        // 計時中（0.3 秒待っている間）に移る
        at(map, NSPoint(x: map.visibleRect.midX, y: map.visibleRect.minY + 60)); map.mouseMoved(with: event(map, .mouseMoved)); go(); spin(0.4); check("\(way)：説明を待っている間に移る", true, map.shownTipText == nil, "\(map.shownTipText == nil ? "出ない" : "出た")"); middle(a); front(a.window); map.mouseExited(with: event(map, .mouseMoved))
    }
    // 補完の一覧
    let v = a.textView; v.setCaret(v.document.endPosition); v.showHokan("al", autoDecided: false); let on = v.hokanWindow?.isVisible == true; go(); let hidden = !v.hokanActive; front(a.window); spin(0.2)
    check("\(way)：補完の一覧", on, hidden && v.hokanWindow?.isVisible != true, "移ったとき \(hidden ? "終わった" : "まだ出ている扱い")、戻ったとき \(v.hokanWindow?.isVisible == true ? "出ている" : "出ていない")"); v.hokanHide()
    // 単語の説明（辞書 Tip）：字を選んで、マウスが止まって 0.3 秒で出る
    v.setSelection(from: EditorPosition(line: 2, column: 10), to: EditorPosition(line: 2, column: 18)); v.scroll(.zero); middle(a); v.restartKeywordTipTimer(); spin(0.5); let tip = v.keywordTip?.isVisible == true; go(); spin(0.2); let left = v.keywordTip?.isVisible == true; front(a.window); spin(0.2)
    check("\(way)：単語の説明", tip, !left && v.keywordTip?.isVisible != true, "字「\(v.keywordHelpKey() ?? "-")」、移ったとき \(left ? "出ている" : "消えた")、戻ったとき \(v.keywordTip?.isVisible == true ? "出ている" : "消えている")"); v.hideKeywordTip()
    v.restartKeywordTipTimer(); go(); spin(0.5); check("\(way)：単語の説明を待っている間に移る", true, v.keywordTip?.isVisible != true, v.keywordTip?.isVisible == true ? "出た" : "出ない"); front(a.window); v.hideKeywordTip(); v.setCaret(EditorPosition(line: 0, column: 0))
    // オートスクロール
    v.scroll(.zero); middle(a); let start = fakeMouse; EditorTextView.autoScrollMouseLocation = { fakeMouse }; v.autoScroll.origin = start; v.autoScroll.dragMode = false; v.autoScrollEnter(); fakeMouse = NSPoint(x: start.x, y: start.y - 40); spin(0.5)
    let t0 = v.topVisibleRow; go(); let t1 = v.topVisibleRow; spin(1.0); let t2 = v.topVisibleRow, mode = v.autoScroll.mode; front(a.window)
    check("\(way)：オートスクロール", t0 > 0, t2 == t1 && mode == 0, "移ってから 1 秒で \(t1) → \(t2) 行、mode \(mode)、印 \(v.autoScroll.marker == nil ? "なし" : "残っている")"); v.autoScrollExit()
}
// ツールバーのボタン
if let bar = a.toolbarView {
    var found: ToolbarButton?; func walk(_ v: NSView) { if let x = v as? ToolbarButton, x.code == 30101 { found = x }; v.subviews.forEach(walk) }; walk(bar)
    if let x = found { let clean = shot(x); x.mouseEntered(with: event(x, .mouseMoved)); let on = shot(x); front(b.window); middle(b); front(a.window); spin(0.2); let back = shot(x); check("フラットツールバーの新規作成", clean != on, back == clean, "戻ったときの絵が最初と同じ \(back == clean)（AppKit の mouseExited は、この中では来ない。本物は testU119）") } else { out("！新規作成のボタンがない") }
}
// 窓口の中のメニューバー（マウスを乗せたまま、キーでタブを替える）
if let bar = a.menuBarView, let r = bar.rect(ofItem: 1) {
    front(a.window); middle(a); bar.mouseExited(with: event(bar, .mouseMoved)); let clean = shot(bar); at(bar, NSPoint(x: r.midX, y: r.midY)); bar.mouseMoved(with: event(bar, .mouseMoved)); let on = shot(bar)
    front(b.window); middle(b); front(a.window); let back = shot(bar); check("窓口の中のメニューバー", clean != on, back == clean, "戻ったときの絵が最初と同じ \(back == clean)")
}
try? FileManager.default.removeItem(at: khp); out("だめ \(bad)"); finishHost()
