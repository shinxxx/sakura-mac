// 単体テストの束（SakuraMacTests.xctest）を、画面に何も見せずに動かす（UI テストが動いている間でも使える）
// 使い方: relrun <bundle> <何番目> <いくつに分けるか> [クラス名 …]（ふつうは bundle.sh から使う）
import AppKit
import XCTest
import MachO
extension NSWindow {
    @objc dynamic func probe_order(_ place: NSWindow.OrderingMode, relativeTo other: Int) { alphaValue = 0; ignoresMouseEvents = true; probe_order(place, relativeTo: other) }
}
extension NSApplication {
    /// 前の App からキーボードの持ち主を奪わない（奪うと、動いているUI テストのポップアップが閉じてしまう。12/25 に確認）
    @objc dynamic func probe_steal(_ o: UInt32) -> Int32 { 0 }
    @objc dynamic func probe_release() -> Int32 { 0 }
    /// ダイアログを出すと、macOS がこの「画面に出ない App」を隠すことがある（10 回に 1 回ほど）。隠れている間は App が窓口を出さずに待つので、テストが進まなくなる（1/1 に確認）
    @objc dynamic func probe_isHidden() -> Bool { false }
    /// macOS の「隠せ」という知らせ（_hideShowHandler）も聞かない：隠れると窓口の isVisible が false になり、確認がシートでなくダイアログで出たり、
    /// シートのガラスの窓口（_NSGlassEffectWindow）が残ったりして、テストの結果が変わる
    @objc dynamic func probe_doHide(_ faking: Bool) {}
}
func keepKeyFocusAway() {
    for (n, s) in [("_stealKeyFocusWithOptions:", #selector(NSApplication.probe_steal(_:))), ("_releaseKeyFocus", #selector(NSApplication.probe_release))] {
        guard let a = class_getInstanceMethod(NSApplication.self, NSSelectorFromString(n)), let b = class_getInstanceMethod(NSApplication.self, s) else { print("！\(n) が見つからない"); exit(9) }
        method_exchangeImplementations(a, b)
    }
}
setvbuf(stdout, nil, _IOLBF, 0)
// この道具の引数（束のパスなど）を「開くファイル」と思わせない（App の CommandLineOptions と同じ）。思われると、AppKit が先にふつうの NSDocumentController を作ってしまう
UserDefaults.standard.register(defaults: ["NSTreatUnknownArgumentsAsOpen": "NO"])
_ = NSApplication.shared; NSApp.setActivationPolicy(.prohibited); keepKeyFocusAway()
if let a = class_getInstanceMethod(NSApplication.self, #selector(getter: NSApplication.isHidden)), let b = class_getInstanceMethod(NSApplication.self, #selector(NSApplication.probe_isHidden)) { method_exchangeImplementations(a, b) }
if let a = class_getInstanceMethod(NSApplication.self, NSSelectorFromString("_doHideMaybeFakingIt:")), let b = class_getInstanceMethod(NSApplication.self, #selector(NSApplication.probe_doHide(_:))) { method_exchangeImplementations(a, b) }
else { print("！_doHideMaybeFakingIt: が見つからない") }
if let a = class_getInstanceMethod(NSWindow.self, #selector(NSWindow.order(_:relativeTo:))), let b = class_getInstanceMethod(NSWindow.self, #selector(NSWindow.probe_order(_:relativeTo:))) { method_exchangeImplementations(a, b) }

// RELRUN_DARK=1：全部を暗い外観で動かす（App が nil に戻そうとしても暗いまま）
extension NSApplication { @objc dynamic func probe_setAppearance(_ a: NSAppearance?) { probe_setAppearance(NSAppearance(named: .darkAqua)) } }
if ProcessInfo.processInfo.environment["RELRUN_DARK"] != nil {
    if let a = class_getInstanceMethod(NSApplication.self, #selector(setter: NSApplication.appearance)), let b = class_getInstanceMethod(NSApplication.self, #selector(NSApplication.probe_setAppearance(_:))) { method_exchangeImplementations(a, b) }
    NSApp.appearance = nil; print("外観 \(NSApp.effectiveAppearance.name.rawValue)")
}
// ユーザーのクリップボード（と動いている UI テストのクリップボード）に触らない
let privateBoard = NSPasteboard(name: NSPasteboard.Name("relrun-general-\(getpid())"))
extension NSPasteboard { @objc dynamic class func probe_general() -> NSPasteboard { privateBoard } }
if let a = class_getClassMethod(NSPasteboard.self, #selector(getter: NSPasteboard.general)), let b = class_getClassMethod(NSPasteboard.self, #selector(NSPasteboard.probe_general)) { method_exchangeImplementations(a, b) }
let args = CommandLine.arguments, path = args[1], part = Int(args[2])!, parts = Int(args[3])!, only = Set(args.dropFirst(4))
print("一時フォルダー \(FileManager.default.temporaryDirectory.path)")
do { try Bundle(path: path)!.loadAndReturnError() } catch { print("読めない \(error)"); exit(2) }
// App の main.swift と同じく、文書の管理はいちばん先に作る。NSDocumentController.shared が先に呼ばれると、あとの SakuraDocumentController() は
// 「先に作られたふつうの NSDocumentController」を返し、自分の変数を読み書きすると確保した範囲の外に出る（12/26 にメモリー検査版で確認）
if let c = NSClassFromString("SakuraMacTests.SakuraDocumentController") as? NSObject.Type { _ = c.init() } else { print("！SakuraDocumentController が見つからない") }
// 起動のとき AppKit が自分で開く(無題)の窓口は、いつ来るか決まっていない（テストの途中でイベントを回したとき）。App は AppDelegate で断っているので、ここでも断る
final class NoUntitled: NSObject, NSApplicationDelegate {
    func applicationShouldOpenUntitledFile(_ sender: NSApplication) -> Bool { false }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}
let noUntitled = NoUntitled(); NSApp.delegate = noUntitled
func leaves(_ t: XCTest) -> [XCTestCase] { if let s = t as? XCTestSuite { return s.tests.flatMap(leaves) }; return (t as? XCTestCase).map { [$0] } ?? [] }
var byClass: [String: [XCTestCase]] = [:]
var n32: UInt32 = 0
for name in (objc_copyClassNamesForImage((0..<_dyld_image_count()).map { String(cString: _dyld_get_image_name($0)) }.first { $0.hasSuffix("MacOS/SakuraMacTests") }!, &n32).map { p in (0..<Int(n32)).map { String(cString: p[$0]) } } ?? []) {
    guard let c = NSClassFromString(name) as? XCTestCase.Type else { continue }
    byClass[String(describing: c)] = leaves(c.defaultTestSuite)
}
let names = byClass.keys.sorted()
let mine = only.isEmpty ? names.enumerated().filter { $0.offset % parts == part }.map(\.element) : names.filter { n in only.contains(n) || only.contains { $0.hasPrefix(n + "/") } }
let suite = XCTestSuite(name: "part\(part)")
for n in mine { let s = XCTestSuite(name: n); for c in byClass[n]! where only.isEmpty || only.contains(n) || only.contains(where: { c.name.contains(" " + ($0.split(separator: "/").last ?? "-") + "]") }) { s.addTest(c) }; suite.addTest(s) }
print("クラス \(names.count) のうち \(mine.count)、テスト \(suite.testCaseCount)")
/// テストが閉じ忘れた文書を、次のテストの前に閉じる。App と同じ SakuraDocumentController だと、ふつうの xctest では開かない窓口（最後のタブを閉じたあとの(無題)など）が残る
final class CloseLeftovers: NSObject, XCTestObservation {
    func testCaseDidFinish(_ testCase: XCTestCase) {
        let left = NSDocumentController.shared.documents.filter { d in !kept.contains { $0 === d } }
        if !left.isEmpty {
            print("\(keep ? "残っている文書" : "残っていた文書を閉じる") \(left.count)：\(testCase.name)：\(left.map { "\($0.displayName ?? "？")・窓口 \($0.windowControllers.count)・\($0.windowControllers.first?.window?.isVisible == true ? "見える" : "見えない")" })")
            if !keep { left.forEach { $0.close() } }	// RELRUN_KEEP=1：閉じない
        }
        // 文書はもうないのに見えたままの窓口・変わったままのスクロールバーの種類（どちらも、あとのテストの結果を変える）
        let now = "\(NSApp.windows.filter { $0.isVisible && $0.windowController != nil }.map { "\(type(of: $0.windowController!))「\($0.title)」" }) \(NSScroller.preferredScrollerStyle.rawValue)"
        if now != state { print("状態が変わった：\(testCase.name)：\(now)"); state = now }
        openOthers()
    }
    let keep = ProcessInfo.processInfo.environment["RELRUN_KEEP"] != nil
    var state = "[] \(NSScroller.preferredScrollerStyle.rawValue)"
    /// RELRUN_EXTRA=2：最初のテストのあと、無題の窓口を 2 つ開いて、そのまま残りを動かす（ほかの窓口があるときだけ出る問題を探す）
    var kept: [NSDocument] = [], wanted = Int(ProcessInfo.processInfo.environment["RELRUN_EXTRA"] ?? "") ?? 0
    func openOthers() {
        // 核心ライブラリがまだ始まっていないうちは文書を作れない（ECDocument の new が nil を返す）：次のテストのあとで
        guard wanted > 0, let core = NSClassFromString("ECDocument") as AnyObject?, core.perform(NSSelectorFromString("new"))?.takeRetainedValue() != nil else { return }
        while wanted > 0 { wanted -= 1; if let d = try? NSDocumentController.shared.openUntitledDocumentAndDisplay(true) { kept.append(d) } else { print("！無題の窓口が開かない") } }
    }
}
let cleaner = CloseLeftovers(); XCTestObservationCenter.shared.addTestObserver(cleaner)
RunLoop.main.perform { suite.run(); let r = suite.testRun!; print("終わり：実行 \(r.executionCount) 失敗 \(r.totalFailureCount) 飛ばした \(r.skipCount) \(Int(r.totalDuration)) 秒"); exit(0) }
NSApp.run()
