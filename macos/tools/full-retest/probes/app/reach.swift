// reach：全部の設定画面・ダイアログ・編集窓口で、使えて見えている部品を押したら、その部品に届くか（ほかの部品に覆われていないか。S203）
import AppKit
import EditorBridge
startHost(); OutlineWindowController.hidesOnDeactivate = false
struct Cover { var least = 1.0, state = "", by = "", total = 0 }
var found: [String: Cover] = [:], controls = Set<String>(), points = 0, windows = 0
func title(_ v: NSView) -> String { let id = v.accessibilityIdentifier(); if !id.isEmpty { return id }; if let i = v.identifier?.rawValue, !i.isEmpty { return i }; if let b = v as? NSButton { return "\(type(of: v))「\(b.title.prefix(20))」" }; return "\(type(of: v))\(NSStringFromRect(v.frame))" }
/// 使えて見えている部品を全部集める（表の中のセルは除く）
func parts(_ root: NSView) -> [NSView] {
    var list: [NSView] = []
    for v in root.subviews where !v.isHidden && v.alphaValue > 0 {
        if let t = v as? NSTextField, !t.isEditable, !t.isSelectable { continue }
        if let c = v as? NSControl, c.isEnabled, !(v is NSTableHeaderView), !(v is NSScroller) { list.append(v); if v is NSTableView || v is NSComboBox || v is NSPopUpButton || v is NSButton || v is NSTextField { continue } }
        else if v is NSTextView || v is EditorTextView { list.append(v); continue }
        list += parts(v)
    }
    return list
}
/// 部品の上の 3 点おきの点を全部押してみて、本人に届く割合
func reach(_ window: NSWindow, _ name: String, _ state: String = "") {
    guard let content = window.contentView, let frame = content.superview else { return }
    window.layoutIfNeeded(); content.layoutSubtreeIfNeeded(); windows += 1
    for v in parts(content) {
        var area = v.visibleRect.intersection(v.bounds); if v is NSButton && !(v as! NSButton).isBordered || (v as? NSButton)?.accessibilityRole() == .radioButton || (v as? NSButton)?.accessibilityRole() == .checkBox { area = area.insetBy(dx: 1, dy: 2) } else { area = area.insetBy(dx: 2, dy: 3) }
        guard area.width >= 3, area.height >= 3 else { continue }
        let key = "\(name) ▸ \(title(v))"; controls.insert(key); var hit = 0, all = 0, by: [String: Int] = [:]
        let sx = max(3, area.width / 14), sy = max(3, area.height / 5); var y = area.minY + 1
        while y < area.maxY { var x = area.minX + 1; while x < area.maxX {
            all += 1; points += 1; let h = content.hitTest(frame.convert(NSPoint(x: x, y: y), from: v) )
            if let h, h === v || h.isDescendant(of: v) || (v.isDescendant(of: h) && h is NSScrollView) || (h is NSTextView && (h as! NSTextView).delegate === v as? NSTextViewDelegate) { hit += 1 } else { by[h.map { "\(type(of: $0))\(NSStringFromRect($0.frame))「\(title($0).prefix(20))」" } ?? "无", default: 0] += 1 }
            x += sx }; y += sy }
        let share = Double(hit) / Double(max(1, all)); var c = found[key] ?? Cover(); c.total += 1
        if share < c.least { c.least = share; c.state = state; c.by = by.max { $0.value < $1.value }?.key ?? "" }; found[key] = c
    }
}
func buttons(_ page: PropPage, _ kinds: Set<String>) -> [(String, NSButton)] { page.definition.controls.compactMap { c in kinds.contains(c.kind) && page.isEnabled(c.id) && page.isShown(c.id) ? (page.control(c.id) as? NSButton).map { (c.id, $0) } : nil } }
func states(_ page: PropPage, _ window: NSWindow, _ name: String) { // チェックとラジオの組み合わせをひと通り
    reach(window, name, "一开始")
    for _ in 0..<4 { for (_, b) in buttons(page, ["check"]) where b.state == .off { b.performClick(nil) } }; reach(window, name, "全部打勾")
    for (id, r) in buttons(page, ["radio"]) { r.performClick(nil); reach(window, name, "全部打勾＋\(id)") }
    for (id, b) in buttons(page, ["check"]) { b.performClick(nil); reach(window, name, "去掉 \(id)"); for (rid, r) in buttons(page, ["radio"]) { r.performClick(nil); reach(window, name, "去掉 \(id)＋\(rid)") }; b.performClick(nil) }
}
func panel(_ page: PropPage, _ name: String, _ all: Bool = false) { let w = page.view.window ?? page.makePanel(title: name, deferred: true); if all { states(page, w, name) } else { reach(w, name) } }
CommonSettingsPages.confirm = { _ in true }; CommonSettingsPages.inform = { _ in }
let folder = FileManager.default.temporaryDirectory.appendingPathComponent("probe8-inproc-\(getpid())/f"); try! FileManager.default.createDirectory(at: folder.appendingPathComponent("src"), withIntermediateDirectories: true)
func open(_ name: String, _ text: String) -> (SakuraDocument, EditorTextView) { let u = folder.appendingPathComponent(name); try! Data(text.utf8).write(to: u); let d = SakuraDocument(); d.fileURL = u; try! d.read(from: u, ofType: "public.plain-text"); d.makeWindowControllers(); return (d, d.editorWindowController!.textView) }
let part = CommandLine.arguments.dropFirst().first ?? "123"
func report() {
let bad = found.filter { $0.value.least < 0.97 }
out("窗口状态 \(windows) 个，控件 \(controls.count) 个，点了 \(points) 次；有点不到的地方的 \(bad.count) 个")
for (k, c) in bad.sorted(by: { $0.key < $1.key }) { out("  \(k)：点得到 \(Int(c.least * 100))%（\(c.state)）被 \(c.by) 盖住") }
found = [:]
}
// 1. 共通設定・タイプ別設定
if part.contains("1") {
if let first = CommonSettingsWindowController(store: CoreCommonSettingsStore(), page: 0) { let n = first.pageCount; first.cancel(nil); for i in 0..<n { let c = CommonSettingsWindowController(store: CoreCommonSettingsStore(), page: 0)!; c.showPage(i); states(c.page(i), c.window!, "共通/\(c.page(i).definition.name)"); c.cancel(nil) } }
}
if part.contains("4") {
for t in [0, 1, 4] { let n = TypeSettingsWindowController(typeIndex: t, page: 0)!; let m = n.pageCount; n.cancel(nil); for i in 0..<m { let c = TypeSettingsWindowController(typeIndex: t, page: 0)!; c.showPage(i); states(c.page(i), c.window!, "タイプ別/\(c.page(i).definition.name)"); c.cancel(nil) } }
}
report()
// 2. ダイアログ（本物の部品で）
let (d1, v1) = open("a.cpp", "int main() {\r\n\treturn 0;\r\n}\r\n"), (d2, v2) = open("b.txt", "abc\r\nあいう\r\n"); EditingDocument.all = { [v1, v2] }
v1.showFindPanel(nil); if let p = v1.findPanel?.window { reach(p, "検索") }; v1.showReplacePanel(nil); if let p = v1.replacePanel?.window { reach(p, "置換") }
for r in [false, true] { if let g = GrepDialogController(replace: r, state: r ? v1.grepReplaceDialogState : v1.grepDialogState, currentFilePath: "", sourceToken: GrepCore.sourceToken(v1.grepSourceID)) { states(g.page, g.window, r ? "Grep置換" : "Grep") } }
if let x = DiffDialogController(view: v1) { states(x.page, x.window, "DIFF差分表示") }; if let x = CompareDialogController(view: v1) { states(x.page, x.window, "ファイル内容比較") }
if let x = CtrlCodeDialog() { reach(x.window, "コントロールコード") }; if let x = FilePropertyDialog(text: "a\nb") { reach(x.window, "ファイルのプロパティ") }
if let x = FavoriteDialog() { panel(x.page, "履歴の管理") }; if let x = WindowListDialog() { reach(x.window, "ウィンドウ一覧") }; if let x = ProfileManagerDialog() { reach(x.window, "プロファイル") }
if let x = InputDialog(title: "t", message: "m", text: "x", maxLength: 10) { reach(x.window, "入力") }; if let x = PrintSettingDialog(currentIndex: 0, lineNumberColumns: 3) { panel(x.page, "印刷設定", true) }
if let x = FileUpdateQueryDialog(path: "/tmp/a.txt", modified: true) { panel(x.page, "ファイル更新") }; if let x = TypeListDialog(selectedIndex: 0, enableTempChange: true) { panel(x.page, "タイプ別設定一覧") }
if let x = TypeAscertainDialog(typeNameTo: "a", typeNameFile: "b", colorFiles: ["c"]) { panel(x.page, "タイプのインポート", true) }; if let x = KeywordSelectDialog(sets: [0, 1]) { panel(x.page, "強調キーワードの選択") }
if let x = KeywordSettingsDialog(tempSets: [0], typeIndex: 1, typeName: "C", typeExts: "c") { _ = x }; if let x = FileTreeDialogController(typeIndex: 0, folder: folder.path) { panel(x.page, "ファイルツリー設定", true) }
let search = TagJumpSearch(baseFilePath: folder.appendingPathComponent("a.cpp").path, direct: false); if let x = TagJumpListDialogController(search: search, direct: false, keyword: "S") { reach(x.window, "タグジャンプ一覧") }
// 3. 編集画面（バーを全部出す）とアウトライン
for (code, _) in [(31100, 0), (31101, 0), (31102, 0), (31103, 0), (31104, 0)] { CommandTable.perform(code, from: v1); spin(0.05); if let w = v1.window { reach(w, "編集画面", "\(code) を切り替えた後") } }
CommandTable.perform(31312, from: v1); spin(0.05); if let w = v1.window { reach(w, "編集画面", "縦横に分割") }
v1.showOutline(nil); spin(0.1); if let p = v1.outlinePanel?.window { reach(p, "アウトライン") }
if let w = LicenseWindowController.shared.window { reach(w, "ライセンス") }
report()
_ = (d1, d2); finishHost()
