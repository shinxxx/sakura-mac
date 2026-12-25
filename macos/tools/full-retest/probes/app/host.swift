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
func startHost() {
    keepKeyFocusAway(); keepClipboardAway(); keepBrowserAway()
    if let a = class_getInstanceMethod(NSWindow.self, #selector(NSWindow.order(_:relativeTo:))), let b = class_getInstanceMethod(NSWindow.self, #selector(NSWindow.probe_order(_:relativeTo:))) { method_exchangeImplementations(a, b) }
    let home = FileManager.default.temporaryDirectory.appendingPathComponent("probe8-inproc-\(getpid())"); try? FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
    setenv("HOME", home.path, 1); _ = NSApplication.shared; NSApp.setActivationPolicy(.prohibited)
    precondition(EditorCore.startup(), "核心库启动失败"); EditorCore.useCoreTextMeasurement(); EditorTextView.messageHandler = { t in out("［消息］\(t ?? "beep")") }
    _ = BundledFonts.register(); EditorTextView.resetFont(); SakuraDocument.askUsePreviousEncoding = { _, _, _ in false }; WindowSizeMemory.isEnabled = false
}
func finishHost() { EditorCore.shutdown(savingSettings: false); probeBoard.releaseGlobally(); exit(ngLines == 0 ? 0 : 3) }
func spin(_ s: TimeInterval) { let e = Date().addingTimeInterval(s); while Date() < e { RunLoop.main.run(mode: .default, before: min(e, Date().addingTimeInterval(0.02))) } }
