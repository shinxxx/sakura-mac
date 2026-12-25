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
}
func keepKeyFocusAway() {
    for (n, s) in [("_stealKeyFocusWithOptions:", #selector(NSApplication.probe_steal(_:))), ("_releaseKeyFocus", #selector(NSApplication.probe_release))] {
        guard let a = class_getInstanceMethod(NSApplication.self, NSSelectorFromString(n)), let b = class_getInstanceMethod(NSApplication.self, s) else { print("！\(n) が見つからない"); exit(9) }
        method_exchangeImplementations(a, b)
    }
}
setvbuf(stdout, nil, _IOLBF, 0)
_ = NSApplication.shared; NSApp.setActivationPolicy(.prohibited); keepKeyFocusAway()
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
RunLoop.main.perform { suite.run(); let r = suite.testRun!; print("終わり：実行 \(r.executionCount) 失敗 \(r.totalFailureCount) 飛ばした \(r.skipCount) \(Int(r.totalDuration)) 秒"); exit(0) }
NSApp.run()
