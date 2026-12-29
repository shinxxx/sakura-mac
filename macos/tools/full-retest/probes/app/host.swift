// 画面に何も出さずに App の部品を動かす小さな入れ物（UI テストが動いている間でも使える）
import AppKit
import EditorBridge
/// 1 行書く。「NG …」「★…」で始まる行（だめだった所）を数えて、終わったときの戻り値を 3 にする
func out(_ s: String) { let t = s.drop { $0 == " " }; if t.hasPrefix("NG") || t.hasPrefix("★") { ngLines += 1 }; print(s); fflush(stdout) }
var ngLines = 0
extension NSWindow {
    /// 窓口は透明・マウスを通す（本物の操作のじゃまをしない）
    @objc dynamic func probe_order(_ place: NSWindow.OrderingMode, relativeTo other: Int) { alphaValue = 0; ignoresMouseEvents = true; probe_order(place, relativeTo: other) }
}
extension NSApplication {
    /// 前の App からキーボードの持ち主を奪わない（奪うと、動いているUI テストのポップアップが閉じてしまう。12/25 に確認）
    @objc dynamic func probe_steal(_ o: UInt32) -> Int32 { 0 }
    @objc dynamic func probe_release() -> Int32 { 0 }
}
func keepKeyFocusAway() {
    for (n, s) in [("_stealKeyFocusWithOptions:", #selector(NSApplication.probe_steal(_:))), ("_releaseKeyFocus", #selector(NSApplication.probe_release))] {
        guard let a = class_getInstanceMethod(NSApplication.self, NSSelectorFromString(n)), let b = class_getInstanceMethod(NSApplication.self, s) else { print("！\(n) が見つからない"); exit(9) }
        method_exchangeImplementations(a, b)
    }
}
/// 共用の剪贴板（使っている人のもの）に触らない：NSPasteboard.general を、このプログラムだけのものに取りかえる
/// （12/25 に気づいた：でたらめなマクロの「コピー」「クリップボードを空にする」が、使っている人の剪贴板を消していた）
let probeBoard = NSPasteboard(name: NSPasteboard.Name("probe8-general-\(getpid())"))
extension NSPasteboard { @objc dynamic class func probe_general() -> NSPasteboard { probeBoard } }
func keepClipboardAway() {
    guard let a = class_getClassMethod(NSPasteboard.self, #selector(getter: NSPasteboard.general)), let b = class_getClassMethod(NSPasteboard.self, #selector(NSPasteboard.probe_general)) else { print("！NSPasteboard.general が見つからない"); exit(9) }
    method_exchangeImplementations(a, b); probeBoard.clearContents()
    precondition(NSPasteboard.general.name == probeBoard.name, "剪贴板を取りかえられない")
}
/// 使っている人のブラウザー・Finder を開かない（12/25 に気づいた：でたらめな操作のダブルクリックが本文の URL に当たり、使っている人の Chrome にタブを開いていた）
func keepBrowserAway() {
    EditorTextView.openURL = { _ in true }; AboutPanel.openURL = { _ in }; HelpWindowController.openExternal = { _ in }
    EditorTextView.openFileWithApplication = { _, _ in }; EditorTextView.revealInFinder = { _ in }
}
/// macOS の「開く」「保存」パネルと、その場に出るメニューを出さない（どちらも別のプロセスが描くので、透明にしても画面に出る。待ち続けて止まり、
/// 動いている UI テストのじゃまにもなる。12/28 に気づいた：でたらめな操作で、フォルダーの許可のパネルが 3 回出た）。パネルは「キャンセル」、メニューは「何も選ばない」になる
/// 出すはずだったパネルを調べたいとき（キャンセルにする前に呼ぶ）
var panelSeen: ((NSSavePanel) -> Void)?
extension NSSavePanel {
    @objc dynamic func probe_noPanelRun() -> Int { panelSeen?(self); print("（パネルを出さずにキャンセル：\(Swift.type(of: self))）"); return NSApplication.ModalResponse.cancel.rawValue }
    @objc dynamic func probe_noPanelBegin(_ done: @escaping (Int) -> Void) { panelSeen?(self); print("（パネルを出さずにキャンセル：\(Swift.type(of: self))）"); done(NSApplication.ModalResponse.cancel.rawValue) }
    @objc dynamic func probe_noPanelSheet(_ w: NSWindow, done: @escaping (Int) -> Void) { probe_noPanelBegin(done) }
}
/// その場に出るはずだったメニューを調べたいとき（出す代わりに呼ぶ）
var menuShown: ((NSMenu) -> Void)?
var menuPlace: (NSPoint, NSView?)?	// 最後にメニューを出そうとした所（出す相手の座標）
extension NSMenu {
    @objc dynamic func probe_noMenuPopUp(_ item: NSMenuItem?, at: NSPoint, in view: NSView?) -> Bool { menuPlace = (at, view); menuShown?(self); return false }
    @objc dynamic class func probe_noMenuContext(_ menu: NSMenu, with event: NSEvent, for view: NSView) { menuShown?(menu) }
}
func keepPanelsAway() {
    func swap(_ c: AnyClass, _ old: String, _ new: Selector, owner: AnyClass) {
        guard let a = class_getInstanceMethod(c, NSSelectorFromString(old)), let b = class_getInstanceMethod(owner, new) else { print("！\(old) が見つからない"); exit(9) }
        // 上のクラスの実装を NSOpenPanel が自分でも持っているときのために、クラスごとに置きかえる
        class_replaceMethod(c, NSSelectorFromString(old), method_getImplementation(b), method_getTypeEncoding(a))
    }
    for c in [NSSavePanel.self, NSOpenPanel.self] as [AnyClass] {
        swap(c, "runModal", #selector(NSSavePanel.probe_noPanelRun), owner: NSSavePanel.self)
        swap(c, "beginWithCompletionHandler:", #selector(NSSavePanel.probe_noPanelBegin(_:)), owner: NSSavePanel.self)
        swap(c, "beginSheetModalForWindow:completionHandler:", #selector(NSSavePanel.probe_noPanelSheet(_:done:)), owner: NSSavePanel.self)
    }
    swap(NSMenu.self, "popUpMenuPositioningItem:atLocation:inView:", #selector(NSMenu.probe_noMenuPopUp(_:at:in:)), owner: NSMenu.self)
    if let m = object_getClass(NSMenu.self) { swap(m, "popUpContextMenu:withEvent:forView:", #selector(NSMenu.probe_noMenuContext(_:with:for:)), owner: m) }
}
/// スクロールバーの出し方（macOS の「スクロールバーを表示」。マウスをつなぐと「自動」でも「常に」と同じになる）を、このプログラムの中だけで変える。
/// 新しく作るものは preferredScrollerStyle を見る。もう出ている窓口には、マウスを抜き差ししたときに macOS が出すのと同じ知らせ（中に新しい形が入っている）を出す。環境変数 PROBE8_SCROLLBARS=1：はじめから「常に」
var forcedScrollers: NSScroller.Style?
extension NSScroller { @objc dynamic class func probe_preferred() -> NSScroller.Style { forcedScrollers ?? probe_preferred() } }
func forceScrollers(_ style: NSScroller.Style) {
    if forcedScrollers == nil, let a = class_getClassMethod(NSScroller.self, #selector(getter: NSScroller.preferredScrollerStyle)), let b = class_getClassMethod(NSScroller.self, #selector(NSScroller.probe_preferred)) { method_exchangeImplementations(a, b) }
    forcedScrollers = style
    NotificationCenter.default.post(name: NSScroller.preferredScrollerStyleDidChangeNotification, object: nil, userInfo: ["NSScrollerStyle": NSNumber(value: style.rawValue)])
    precondition(NSScroller.preferredScrollerStyle == style, "スクロールバーの出し方を変えられない")
}
func startHost() {
    keepKeyFocusAway(); keepClipboardAway(); keepBrowserAway(); keepPanelsAway()
    if let a = class_getInstanceMethod(NSWindow.self, #selector(NSWindow.order(_:relativeTo:))), let b = class_getInstanceMethod(NSWindow.self, #selector(NSWindow.probe_order(_:relativeTo:))) { method_exchangeImplementations(a, b) }
    let home = FileManager.default.temporaryDirectory.appendingPathComponent("probe8-inproc-\(getpid())"); try? FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
    setenv("HOME", home.path, 1); _ = NSApplication.shared; NSApp.setActivationPolicy(.prohibited)
    if ProcessInfo.processInfo.environment["PROBE8_SCROLLBARS"] != nil { forceScrollers(.legacy) }
    precondition(EditorCore.startup(), "核心库启动失败"); EditorCore.useCoreTextMeasurement(); EditorTextView.messageHandler = { t in out("［消息］\(t ?? "beep")") }
    _ = BundledFonts.register(); EditorTextView.resetFont(); SakuraDocument.askUsePreviousEncoding = { _, _, _ in false }; WindowSizeMemory.isEnabled = false
}
func finishHost() { EditorCore.shutdown(savingSettings: false); probeBoard.releaseGlobally(); exit(ngLines == 0 ? 0 : 3) }
func spin(_ s: TimeInterval) { let e = Date().addingTimeInterval(s); while Date() < e { RunLoop.main.run(mode: .default, before: min(e, Date().addingTimeInterval(0.02))) } }
