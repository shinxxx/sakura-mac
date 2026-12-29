// S401：モーダルのダイアログ（NSApp.runModal）が出ている間に、その場に出るメニューの項目が灰色（選べない）にならないか。
// macOS は、モーダルの間、宛先（target）のある項目を灰色にする。宛先が worksWhenModal に true と答えれば選べる。画面には何も出さない。
// 使い方：modalmenu [fix]　　fix：直し方（worksWhenModal を足す）を、このプログラムの中だけで試す
import AppKit
import EditorBridge
startHost(); LaunchOptions.registerDefaults(); EditorTextView.selectImeTarget = { _ in }
_ = SakuraDocumentController(); LastWindowCheck.terminate = { }
if CommandLine.arguments.contains("fix") {
    let yes: @convention(block) (AnyObject) -> Bool = { _ in true }
    // App と同じ入れ物のクラスを名前で探す（全部のクラスをなめると、触るだけで止まるものがある）
    var n: UInt32 = 0, added = 0; let names = objc_copyClassNamesForImage(class_getImageName(FileTreeDialogController.self)!, &n)!
    for name in (0..<Int(n)).map({ String(cString: names[$0]) }) where name.hasSuffix("FileTreeDialogController") || name.hasSuffix("HelpTopicPicker") {
        if let c = NSClassFromString(name) { class_addMethod(c, NSSelectorFromString("worksWhenModal"), imp_implementationWithBlock(yes), "B@:"); added += 1 }
    }
    print("直し方を入れたクラス \(added)")
}
let dir = FileManager.default.temporaryDirectory.appendingPathComponent("modalmenu-\(getpid())"); try! FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
var shown: [String] = []
menuShown = { m in m.update(); let items = m.items.filter { !$0.isSeparatorItem }; shown.append("\(items.count) 個のうち選べる \(items.filter(\.isEnabled).count) 個（\(items.first?.title ?? "") …）") }
func check(_ what: String, _ act: () -> Void) {
    shown = []; act()
    if shown.isEmpty { out("★ \(what)：メニューが出ない"); return }
    out("\(shown.contains { $0.contains("選べる 0 個") } ? "NG" : "OK") \(what)：\(shown.joined(separator: "／"))")
}
let help = HelpWindowController.shared()!, topics = help.book.index.first { $0.topics.count > 1 }!.topics
let tree = FileTreeDialogController(typeIndex: 0, folder: dir.path)!, arrow = tree.page.control("IDC_BUTTON_PATH_MENU") as! NSButton
print("--- モーダルのダイアログがないとき"); check("ファイルツリー設定の「▼」") { arrow.performClick(nil) }; check("ヘルプのキーワード：話題を選ぶ") { _ = help.chooseTopic(topics, help.window!.contentView!) }
let t = Timer(timeInterval: 0.4, repeats: false) { _ in
    print("--- モーダルのダイアログ「\(NSApp.modalWindow?.title ?? "なし")」が出ている間")
    check("ファイルツリー設定の「▼」") { arrow.performClick(nil) }; check("ヘルプのキーワード：話題を選ぶ") { _ = help.chooseTopic(topics, help.window!.contentView!) }
    NSApp.stopModal(); NSApp.postEvent(NSEvent.otherEvent(with: .applicationDefined, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, subtype: 0, data1: 0, data2: 0)!, atStart: true)
}
RunLoop.main.add(t, forMode: .modalPanel); _ = tree.runModal(parent: nil)
try? FileManager.default.removeItem(at: dir); finishHost()
