import AppKit
import EditorBridge
// macOS のウィンドウのタブ（システム設定「書類をタブで開く」。初期値はフルスクリーンのとき）で開いたとき：
// 画面の並び・切り替え・閉じる・分割・大綱・タブバーの表示の切り替え・並べて表示。引数に -AppleWindowTabbingMode always を付けて動かす
startHost(); LaunchOptions.registerDefaults()
var notes: [String] = []
EditorTextView.messageHandler = { notes.append("消息「\($0 ?? "beep")」") }; EditorTextView.selectImeTarget = { _ in }; EditorTextView.caretBlinks = { _ in false }
_ = SakuraDocumentController(); LastWindowCheck.terminate = { notes.append("★App を終える") }
var failed = 0
func check(_ name: String, _ ok: Bool, _ detail: String) { if !ok { failed += 1 }; out("\(ok ? "OK" : "NG") \(name)：\(detail)") }
func all() -> [EditorWindowController] { EditorWindowController.allControllers }
func open(_ text: String) -> EditorWindowController {
    let d = SakuraDocument(); NSDocumentController.shared.addDocument(d); d.makeWindowControllers(); d.showWindows()
    let c = d.editorWindowController!; spin(0.3); type(c, text); return c
}
func type(_ c: EditorWindowController, _ s: String) { c.textView.insertText(s, replacementRange: NSRange(location: NSNotFound, length: 0)); spin(0.05) }
func tabs(_ c: EditorWindowController) -> Int { c.window?.tabbedWindows?.count ?? 0 }
func state(_ c: EditorWindowController) -> String {
    let w = c.window!, l = w.contentLayoutRect, k = c.container.convert(c.container.bounds, to: nil), a = c.paneArea.convert(c.paneArea.bounds, to: nil)
    return "窗口 \(Int(w.frame.width))×\(Int(w.frame.height)) 可用 \(Int(l.width))×\(Int(l.height)) 容器 \(Int(k.width))×\(Int(k.height))@\(Int(k.minY)) 编辑区 \(Int(a.width))×\(Int(a.height)) 标签 \(tabs(c)) 可见 \(w.isVisible)"
}
/// 窓口の中の部品がタイトルバー・タブの下に隠れていないか、窓口の幅いっぱいか
func layoutOK(_ c: EditorWindowController) -> Bool {
    let l = c.window!.contentLayoutRect, k = c.container.convert(c.container.bounds, to: nil)
    return abs(k.maxY - l.maxY) < 0.6 && abs(k.minY - l.minY) < 0.6 && abs(k.width - l.width) < 0.6
}
out("使う人の設定：\(NSWindow.userTabbingPreference.rawValue)（0 manual 1 always 2 inFullScreen）")
let a = open("one\r\n" + (1...80).map { "line \($0)\r\n" }.joined()); let before = state(a), frame0 = a.window!.frame
let b = open("two"); if tabs(a) < 2 { out("（自動でまとまらなかったので addTabbedWindow でまとめる）"); a.window!.addTabbedWindow(b.window!, ordered: .above); spin(0.5) }
check("2 つ目がタブになる", tabs(a) == 2 && tabs(b) == 2, "前 \(before)｜1 つ目 \(state(a))｜2 つ目 \(state(b))")
check("並び（1 つ目・2 つ目）", layoutOK(a) && layoutOK(b), "")
let c = open("three"); if tabs(a) < 3 { b.window!.addTabbedWindow(c.window!, ordered: .above); spin(0.5) }
check("3 つ目", tabs(a) == 3, state(c))
let g = a.window!.tabGroup!
for (i, x) in [a, b, c].enumerated() {
    g.selectedWindow = x.window; spin(0.3)
    check("\(i + 1) つ目を選ぶ", g.selectedWindow === x.window && layoutOK(x), state(x)); type(x, "<\(i + 1)>")
}
check("打った字はそれぞれの文書に", a.editorDocument.text.contains("<1>") && b.editorDocument.text == "two<2>" && c.editorDocument.text == "three<3>", "\(b.editorDocument.text) \(c.editorDocument.text)")
// 次のウィンドウ・前のウィンドウ
let delegate = AppDelegate(); g.selectedWindow = a.window; spin(0.2)
var walk: [Int] = []; for _ in 0..<3 { delegate.activateNextWindow(nil); spin(0.3); walk.append([a, b, c].firstIndex { $0.window === g.selectedWindow } ?? -1) }
out("   次のウィンドウを 3 回：\(walk)（App が手前にないので NSApp.mainWindow は \(NSApp.mainWindow?.title ?? "nil")）")
// 分割・大綱・印刷プレビュー中に切り替える
g.selectedWindow = a.window; spin(0.2); _ = CommandTable.perform(31310, from: a.textView); spin(0.3)
check("分割", a.splitState.isVisible(2), state(a)); g.selectedWindow = b.window; spin(0.2); g.selectedWindow = a.window; spin(0.3); check("分割したまま戻る", a.splitState.isVisible(2) && layoutOK(a), state(a))
a.togglePrintPreview(); spin(0.5); g.selectedWindow = b.window; spin(0.3); type(b, "P"); g.selectedWindow = a.window; spin(0.3)
check("プレビュー中に切り替え", a.printPreview != nil && b.printPreview == nil && b.editorDocument.text == "two<2>P", state(a)); a.togglePrintPreview(); spin(0.3)
// 大きさを変える → ほかのタブも同じ大きさになり、並びも合う
a.window!.setFrame(NSRect(x: 100, y: 200, width: 1000, height: 700), display: true); spin(0.4)
for (i, x) in [a, b, c].enumerated() { g.selectedWindow = x.window; spin(0.3); check("大きさを変えた後の \(i + 1) つ目", x.window!.frame.size == NSSize(width: 1000, height: 700) && layoutOK(x), state(x)) }
// 並べて表示
for (code, name) in [(31331, "上下に並べて表示"), (31332, "左右に並べて表示"), (31330, "重ねて表示")] {
    _ = CommandTable.perform(code, from: c.textView); spin(0.5); out("   \(name)：" + all().map { "\($0.window!.frame) 可见 \($0.window!.isVisible) 标签 \(tabs($0))" }.joined(separator: "｜"))
}
// 常に手前に表示：同じ窓口のタブは同じ
_ = CommandTable.perform(31334, from: c.textView); spin(0.2); check("常に手前に表示", [a, b, c].allSatisfy { $0.window!.level == .floating }, "\([a, b, c].map { $0.window!.level.rawValue })"); _ = CommandTable.perform(31334, from: c.textView); spin(0.2)
// タブバーを表示する → macOS のタブは使わない → 戻す
for on in ["1", "0", "1", "0"] {
    _ = EditorCore.setCommonSettings(["bDispTabWnd": on], section: "Common"); NotificationCenter.default.post(name: EditorTextView.commonSettingsDidChangeNotification, object: nil); TabGroup.settingsChanged(); spin(0.8)
    let list = all(); out("   タブバー \(on == "1" ? "あり" : "なし")：" + list.map { "\($0.window!.title) 可见 \($0.window!.isVisible) macOS 标签 \(tabs($0)) 自己的标签 \($0.tabBarView?.tabs.count ?? 0) \(layoutOK($0) ? "" : "★並び")" }.joined(separator: "｜"))
    check("タブバー \(on == "1" ? "あり" : "なし")", list.count == 3 && (on == "1" ? list.allSatisfy { tabs($0) < 2 } && list.filter { $0.window!.isVisible }.count == 1 : true), "文書 \(NSDocumentController.shared.documents.count)")
}
// もう一度まとめて、閉じる
for x in [b, c] where tabs(x) < 3 { a.window!.addTabbedWindow(x.window!, ordered: .above); spin(0.3) }
check("もう一度まとめる", tabs(a) == 3, state(a))
notes = []
for x in [c, b] { (x.document as! NSDocument).updateChangeCount(.changeCleared); x.editorDocument.setUnmodified(); x.window!.performClose(nil); spin(0.6); check("閉じる", NSDocumentController.shared.documents.count == all().count && notes.isEmpty, "残り \(all().count) \(notes) \(all().first.map(state) ?? "")") }
check("1 つに戻った後の並び", all().count == 1 && layoutOK(a), "はじめ \(frame0.size) 今 \(a.window!.frame.size) \(state(a))")
a.editorDocument.setUnmodified(); (a.document as! NSDocument).updateChangeCount(.changeCleared); a.window!.performClose(nil); spin(0.6); out("   最後の 1 つを閉じた後：文書 \(NSDocumentController.shared.documents.count) \(notes)")
out("終わり：失敗 \(failed)"); finishHost()
