// dlgleak：設定画面・ダイアログ・編集窓口を何回も開いて閉じて、閉じた後に部品（窓口・その持ち主）が残らないか、メモリーが増え続けないか。
// 使い方：dlgleak [回数（ふつうは 20）] [名前の一部（「,」でいくつも。頭に「!」を付けるとそれ以外）]。残っている数が回数といっしょに増えるものだけ「NG」（1 つだけ残るのは使い回し）
import AppKit
import EditorBridge
startHost(); LaunchOptions.registerDefaults(); OutlineWindowController.hidesOnDeactivate = false
EditorTextView.messageHandler = { _ in }; EditorTextView.selectImeTarget = { _ in }; EditorTextView.caretBlinks = { _ in false }
CommonSettingsPages.confirm = { _ in true }; CommonSettingsPages.inform = { _ in }; LastWindowCheck.terminate = { }
_ = SakuraDocumentController()
let rounds = Int(CommandLine.arguments.dropFirst().first ?? "") ?? 20, only = CommandLine.arguments.dropFirst(2).first
let folder = FileManager.default.temporaryDirectory.appendingPathComponent("probe8-inproc-\(getpid())/f"); try! FileManager.default.createDirectory(at: folder.appendingPathComponent("src"), withIntermediateDirectories: true)
struct Weak { weak var object: AnyObject?; let name: String }
func footprint() -> Double { var i = task_vm_info_data_t(), n = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size); _ = withUnsafeMutablePointer(to: &i) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &n) } }; return Double(i.phys_footprint) / 1_048_576 }
func document(_ name: String, _ text: String) -> SakuraDocument { let u = folder.appendingPathComponent(name); try! Data(text.utf8).write(to: u); let d = try! NSDocumentController.shared.makeDocument(withContentsOf: u, ofType: "public.plain-text") as! SakuraDocument; NSDocumentController.shared.addDocument(d); d.makeWindowControllers(); d.showWindows(); return d }
/// 1 回分：開いて閉じて、作ったものを返す
func test(_ name: String, _ once: () -> [AnyObject]) {
    if let only { let words = only.drop { $0 == "!" }.split(separator: ",").map(String.init), hit = words.contains { name.contains($0) }; if hit == only.hasPrefix("!") { return } }
    var kept: [Weak] = [], start = 0.0
    for r in 0..<(rounds + 5) {
        autoreleasepool { for o in once() { kept.append(Weak(object: o, name: "\(type(of: o))")) } }
        autoreleasepool { spin(0.02) }
        if r == 4 { autoreleasepool { spin(0.1) }; start = footprint(); kept = [] }	// はじめの 5 回は、作り置き（共用の画像など）の分
    }
    autoreleasepool { spin(0.3) }
    var left: [String: Int] = [:]; for w in kept where w.object != nil { left[w.name, default: 0] += 1 }
    let grown = footprint() - start, many = left.filter { $0.value > 2 }
    out("\(many.isEmpty ? "OK" : "NG") \(name)：\(rounds) 回、残った物 \(left.isEmpty ? "なし" : left.sorted { $0.key < $1.key }.map { "\($0.key)×\($0.value)" }.joined(separator: "、"))、メモリー \(String(format: "%+.2f", grown)) MB（1 回 \(String(format: "%.0f", grown * 1024 / Double(rounds))) KB）")
}
let store = CoreCommonSettingsStore()
for i in 0..<CommonSettingsWindowController(store: store, page: 0)!.pageCount {
    test("共通設定 \(i) ページ") { let c = CommonSettingsWindowController(store: CoreCommonSettingsStore(), page: i)!; c.showWindow(nil); spin(0.01); let r: [AnyObject] = [c, c.window!, c.page(i)]; c.cancel(nil); return r }
}
for i in 0..<TypeSettingsWindowController(typeIndex: 1, page: 0)!.pageCount {
    test("タイプ別設定 \(i) ページ") { let c = TypeSettingsWindowController(typeIndex: 1, page: i)!; c.showWindow(nil); spin(0.01); let r: [AnyObject] = [c, c.window!, c.page(i)]; c.cancel(nil); return r }
}
test("共通設定（OK で閉じる）") { let c = CommonSettingsWindowController(store: CoreCommonSettingsStore(), page: 0)!; c.showWindow(nil); let r: [AnyObject] = [c, c.window!]; c.ok(nil); return r }
do {
    let d1 = document("a.cpp", "int main() {\r\n\treturn 0;\r\n}\r\n"), v1 = d1.editorWindowController!.textView, d2 = document("b.txt", "abc\r\nあいう\r\n")
    func shown(_ w: NSWindow, _ owner: AnyObject) -> [AnyObject] { w.orderFront(nil); spin(0.01); w.close(); return [owner, w] }
    test("Grep") { let x = GrepDialogController(replace: false, state: v1.grepDialogState, currentFilePath: "", sourceToken: GrepCore.sourceToken(v1.grepSourceID))!; return shown(x.window, x) }
    test("Grep置換") { let x = GrepDialogController(replace: true, state: v1.grepReplaceDialogState, currentFilePath: "", sourceToken: GrepCore.sourceToken(v1.grepSourceID))!; return shown(x.window, x) }
    test("DIFF差分表示") { let x = DiffDialogController(view: v1)!; return shown(x.window, x) }
    test("ファイル内容比較") { let x = CompareDialogController(view: v1)!; return shown(x.window, x) }
    test("コントロールコード") { let x = CtrlCodeDialog()!; return shown(x.window, x) }
    test("ファイルのプロパティ") { let x = FilePropertyDialog(text: "a\nb")!; return shown(x.window, x) }
    test("履歴の管理") { let x = FavoriteDialog()!; let w = x.page.view.window ?? x.page.makePanel(title: "t", deferred: true); return shown(w, x) }
    test("ウィンドウ一覧") { let x = WindowListDialog()!; return shown(x.window, x) }
    test("プロファイル") { let x = ProfileManagerDialog()!; return shown(x.window, x) }
    test("入力") { let x = InputDialog(title: "t", message: "m", text: "x", maxLength: 10)!; return shown(x.window, x) }
    test("印刷設定") { let x = PrintSettingDialog(currentIndex: 0, lineNumberColumns: 3)!; return shown(x.page.view.window ?? x.page.makePanel(title: "t", deferred: true), x) }
    test("タイプ別設定一覧") { let x = TypeListDialog(selectedIndex: 0, enableTempChange: true)!; return shown(x.page.view.window ?? x.page.makePanel(title: "t", deferred: true), x) }
    test("強調キーワードの設定") { let x = KeywordSettingsDialog(tempSets: [0], typeIndex: 1, typeName: "C", typeExts: "c")!; return [x] }
    test("ファイルツリー設定") { let x = FileTreeDialogController(typeIndex: 0, folder: folder.path)!; return shown(x.page.view.window ?? x.page.makePanel(title: "t", deferred: true), x) }
    test("検索・置換（文書ごと）") { let d = document("s.txt", "abc\r\n"), v = d.editorWindowController!.textView; v.showFindPanel(nil); v.showReplacePanel(nil); spin(0.02); var r: [AnyObject] = [d, v, v.window!]; if let p = v.findPanel { r.append(p); if let w = p.window { r.append(w) } }; if let p = v.replacePanel { r.append(p) }; d.close(); return r }
    test("アウトライン（文書ごと）") { let d = document("o.cpp", "int f() {\r\n}\r\n"), v = d.editorWindowController!.textView; v.showOutline(nil); spin(0.05); var r: [AnyObject] = [d, v, v.window!]; if let p = v.outlinePanel { r.append(p); if let w = p.window { r.append(w) } }; d.close(); return r }
    test("分割・ミニマップ（文書ごと）") { let d = document("p.cpp", "int f() {\r\n}\r\n"), v = d.editorWindowController!.textView; CommandTable.perform(31312, from: v); CommandTable.perform(31104, from: v); spin(0.05); var r: [AnyObject] = [d, v.window!]; r += d.editorWindowController!.panes as [AnyObject]; CommandTable.perform(31104, from: v); d.close(); return r }
    test("印刷プレビュー（文書ごと）") { let d = document("q.txt", String(repeating: "abc あいう\r\n", count: 200)), v = d.editorWindowController!.textView; let c = d.editorWindowController!; var r: [AnyObject] = [d, v, c.window!]; c.togglePrintPreview(); spin(0.05); if let p = c.printPreview { r.append(p) }; d.close(); return r }
    test("名前を付けて保存の付属（文書ごと）") { let d = document("r.txt", "abc\r\n"); let p = NSSavePanel(); _ = d.prepareSavePanel(p); let r: [AnyObject] = [d, p]; d.close(); return r }
    test("保存の窓口だけ（macOS の分。上と比べる）") { let d = document("r.txt", "abc\r\n"); let p = NSSavePanel(); p.accessoryView = NSView(frame: NSRect(x: 0, y: 0, width: 300, height: 60)); let r: [AnyObject] = [d, p]; d.close(); return r }
    for d in [d1, d2] { d.close() }
}
finishHost()
