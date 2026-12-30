// unit/Round8ProbeTests.swift のテストを、画面に何も見せずに動かす（UI テストが動いている間でも使える）。使い方: host.sh build unit; host.sh run unit <テスト名>…（種は環境変数 PROBE8_SEED）
import AppKit
import EditorBridge
import XCTest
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
/// 共用の剪贴板（使っている人のもの）に触らない（host.swift と同じ）
let probeBoard = NSPasteboard(name: NSPasteboard.Name("probe8-general-\(getpid())"))
extension NSPasteboard { @objc dynamic class func probe_general() -> NSPasteboard { probeBoard } }
func keepClipboardAway() {
    guard let a = class_getClassMethod(NSPasteboard.self, #selector(getter: NSPasteboard.general)), let b = class_getClassMethod(NSPasteboard.self, #selector(NSPasteboard.probe_general)) else { print("！NSPasteboard.general が見つからない"); exit(9) }
    method_exchangeImplementations(a, b); probeBoard.clearContents()
    precondition(NSPasteboard.general.name == probeBoard.name, "剪贴板を取りかえられない")
}
/// 使っている人のブラウザー・Finder を開かない（host.swift と同じ。12/25 に気づいた：でたらめな操作のダブルクリックが本文の URL に当たり、使っている人の Chrome にタブを開いていた）
func keepBrowserAway() {
    EditorTextView.openURL = { _ in true }; AboutPanel.openURL = { _ in }; HelpWindowController.openExternal = { _ in }
    EditorTextView.openFileWithApplication = { _, _ in }; EditorTextView.revealInFinder = { _ in }
}
setvbuf(stdout, nil, _IOLBF, 0)
keepKeyFocusAway(); keepClipboardAway(); keepBrowserAway()
UserDefaults.standard.register(defaults: ["NSTreatUnknownArgumentsAsOpen": "NO"])	// 引数のテストの名前を、AppKit がファイルとして開こうとしない（App も同じ設定：LaunchOptions.registerDefaults）
_ = NSApplication.shared; NSApp.setActivationPolicy(.prohibited)
_ = SakuraDocumentController()	// 第 9 次：本物の App（main.swift）と同じものを先に作る（これがないと、文書を閉じたあとに App が自分で終わるかどうかの判断が動かない）
if let a = class_getInstanceMethod(NSWindow.self, #selector(NSWindow.order(_:relativeTo:))), let b = class_getInstanceMethod(NSWindow.self, #selector(NSWindow.probe_order(_:relativeTo:))) { method_exchangeImplementations(a, b) }
let suite = XCTestSuite(name: "probe8")
for name in CommandLine.arguments.dropFirst() { suite.addTest(Round8ProbeTests(selector: NSSelectorFromString(name))) }
// 主队列的块里不能再跑别的主队列的块（App 的 DispatchQueue.main.async 会永远等着）→ 用 RunLoop 的块开始
RunLoop.main.perform { suite.run(); let failed = suite.testRun?.totalFailureCount ?? -1, ng = Round8ProbeTests.ngCount; print("失败 \(failed)，结果是 NG 的行 \(ng)"); EditorCore.shutdown(savingSettings: false); probeBoard.releaseGlobally(); exit(failed == 0 && ng == 0 ? 0 : 3) }
NSApp.run()
