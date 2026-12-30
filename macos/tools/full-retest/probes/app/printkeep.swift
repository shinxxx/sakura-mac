// printkeep：「印刷ページ設定」を開き、見えている部品をでたらめに操作して OK。
// もう一度開いたとき（ときどき再起動のあと）に、8 つの設定のどれも OK を押す前と同じに見えるか調べる（第 9 次全面測試。操作と見比べの部分は pagekeep と同じ）。
// 使い方：printkeep [最初の種＝1] [数＝100000] [秒の上限＝50]。SHOW=1 で違うたびに書く
import AppKit
import EditorBridge
struct Rng { var s: UInt64; mutating func next(_ n: Int) -> Int { s ^= s << 13; s ^= s >> 7; s ^= s << 17; return Int(s % UInt64(max(1, n))) }; init(_ k: Int) { s = UInt64(k) &* 0x9E3779B97F4A7C15 | 1; for _ in 0..<8 { _ = next(2) } } }
startHost(); LaunchOptions.registerDefaults(); LastWindowCheck.terminate = { }
_ = SakuraDocumentController(); L10n.language = "ja"; EditorCore.uiLanguage = L10n.coreLanguage
let a = CommandLine.arguments.dropFirst(), first = Int(a.first ?? "") ?? 1, count = Int(a.dropFirst().first ?? "") ?? 100000, limit = Double(a.dropFirst(2).first ?? "") ?? 50, only = a.dropFirst(3).first ?? ""
let show = ProcessInfo.processInfo.environment["SHOW"] != nil; var r = Rng(1)
let folder = FileManager.default.temporaryDirectory.appendingPathComponent("probe9-keep-\(getpid())"); try! FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
let dics = (0..<6).map { n -> String in let u = folder.appendingPathComponent("d\(n).khp"); try! Data(";説明 \(n)\r\nabc /// \(n)\r\n".utf8).write(to: u); return u.path }
let odd = ["a", "Z", "9", "あ", "漢", "ﾊ", " ", ",", "\"", "'", "=", "/", "\\", "&", "%", "*", ".", ";", "#", "😀"]
func word(_ n: Int) -> String { (0..<r.next(n) + 1).map { _ in odd[r.next(odd.count)] }.joined() }
// 別の窓口・macOS のパネルは、でたらめな答えに替える
CommonSettingsPages.confirm = { _ in r.next(4) > 0 }; CommonSettingsPages.inform = { _ in }; CommonSettingsPages.input = { _, _, n, _ in r.next(5) == 0 ? nil : String(word(6).prefix(max(1, n))) }; CommonSettingsPages.chooseFolder = { _, _ in folder.path }
CommonSettingsPages.chooseFont = { f, _ in r.next(2) == 0 ? nil : NSFont(name: ["Menlo", "Osaka-Mono"][r.next(2)], size: CGFloat(9 + r.next(12))) }; CommonSettingsPages.runWinSizeDialog = { _, _ in }
TypeSettingsPages.chooseFile = { _, _, _ in dics[r.next(dics.count)] }; TypeSettingsPages.chooseColor = { _, _ in NSColor(srgbRed: CGFloat(r.next(256)) / 255, green: CGFloat(r.next(256)) / 255, blue: CGFloat(r.next(256)) / 255, alpha: 1) }
TypeSettingsPages.runSameColorDialog = { _, _ in false }; TypeSettingsPages.runKeywordSelectDialog = { _, _ in false }; TypeSettingsPages.runKeywordSettingsDialog = { _, _ in false }; TypeSettingsPages.chooseImportFile = { _, _ in nil }; TypeSettingsPages.chooseExportFile = { _, _, _ in nil }; TypeSettingsPages.showMessage = { _ in }
InputDialog.runHook = { _, _, _ in r.next(5) == 0 ? nil : word(6) }
let guardTimer = Timer(timeInterval: 0.3, repeats: true) { _ in if let w = NSApp.modalWindow { out("  予定にない窓口「\(w.title)」を閉じた"); NSApp.abortModal() } }; RunLoop.main.add(guardTimer, forMode: .modalPanel)

func all(_ v: NSView) -> [NSView] { v.isHidden ? [] : [v] + v.subviews.flatMap(all) }
func id(_ v: NSView) -> String { v.accessibilityIdentifier() }
/// 見えている部品と、いまの見た目
func look(_ p: PropPage) -> [String: String] {
    var d: [String: String] = [:]
    for v in all(p.view) where !id(v).isEmpty {
        if let b = v as? NSPopUpButton { d[id(v)] = "選択「\(b.titleOfSelectedItem ?? "なし")」" } else if let b = v as? NSButton { if b.title.isEmpty == false, b.bezelStyle != .rounded || b.isBordered == false { d[id(v)] = "状態 \(b.state.rawValue)" } } else if let t = v as? NSTextField { d[id(v)] = "文字「\(t.stringValue)」" } else if let s = v as? NSSlider { d[id(v)] = "\(s.integerValue)" }
    }
    for item in p.definition.controls { if let l = p.list(item.id) { d["一覧 " + item.id] = l.rows.map { $0.joined(separator: "｜") }.joined(separator: "\n") } else if let t = p.tree(item.id) { func walk(_ n: PropTreeNode, _ depth: Int) -> String { String(repeating: "　", count: depth) + n.title + "\n" + n.children.map { walk($0, depth + 1) }.joined() }; d["木 " + item.id] = t.roots.map { walk($0, 0) }.joined() } }
    return d
}
/// 一覧の選択で変わる欄をそろえる：どの一覧も最初の行を選ぶ
func settle(_ p: PropPage) { for item in p.definition.controls { if let l = p.list(item.id), !l.rows.isEmpty { l.select(l.rows.count > 1 ? 1 : 0); l.select(0) } else if let t = p.tree(item.id), let n = t.roots.first { t.select(n) } } }
func operate(_ p: PropPage) -> String {
    let parts = all(p.view).filter { ($0 as? NSControl)?.isEnabled ?? false && !(($0 as? NSTextField).map { !$0.isEditable } ?? false) && !id($0).isEmpty }; guard !parts.isEmpty else { return "-" }
    let v = parts[r.next(parts.count)], name = id(v)
    if let b = v as? NSPopUpButton { guard b.numberOfItems > 0 else { return "" }; b.selectItem(at: r.next(b.numberOfItems)); _ = b.sendAction(b.action, to: b.target); return "\(name)=「\(b.titleOfSelectedItem ?? "")」" }
    if let b = v as? NSButton { b.performClick(nil); return "\(name)\(b.title.isEmpty ? "" : "「\(b.title)」")を押す" }
    if let s = v as? NSSlider { s.doubleValue = s.minValue + (s.maxValue - s.minValue) * Double(r.next(101)) / 100; _ = s.sendAction(s.action, to: s.target); return "\(name)=\(s.integerValue)" }
    if let t = v as? NSTextField { let old = t.stringValue; t.stringValue = Int(old) != nil ? "\(max(0, Int(old)! + [1, -1, 2, 5, -3][r.next(5)]))" : r.next(6) == 0 ? "" : word(5); p.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: t)); p.onChange?(name); return "\(name)=「\(t.stringValue)」" }
    if v is NSTableView, let item = p.definition.controls.first(where: { p.list($0.id)?.table === v }), let l = p.list(item.id), !l.rows.isEmpty { let n = r.next(l.rows.count); l.select(n); return "\(item.id) \(n) 行目" }
    if let o = v as? NSOutlineView, let item = p.definition.controls.first(where: { p.tree($0.id)?.outline === o }), let t = p.tree(item.id) { func flat(_ n: PropTreeNode) -> [PropTreeNode] { [n] + n.children.flatMap(flat) }; let f = t.roots.flatMap(flat); if !f.isEmpty { t.select(f[r.next(f.count)]) }; return "\(item.id) の木を選ぶ" }
    return "\(type(of: v)) \(name)"
}
InputDialog.runHook = { _, _, _ in r.next(5) == 0 ? nil : word(12) }
let file = folder.appendingPathComponent("p.txt"); try! Data("abc\n".utf8).write(to: file)
let doc = try! NSDocumentController.shared.makeDocument(withContentsOf: file, ofType: "public.plain-text") as! SakuraDocument; NSDocumentController.shared.addDocument(doc); doc.makeWindowControllers()
/// 8 つの設定を順に選んで、見た目を全部書き出す
func looks(_ d: PrintSettingDialog) -> [String: String] {
    var all: [String: String] = [:]; let now = d.page.selectedIndex("IDC_COMBO_SETTINGNAME")
    for i in 0..<PrintCore.settingCount { d.page.select("IDC_COMBO_SETTINGNAME", i); d.page.onChange?("IDC_COMBO_SETTINGNAME"); for (k, v) in look(d.page) where !["IDC_COMBO_SETTINGNAME"].contains(k) { all["設定\(i + 1) \(k)"] = v } }
    all["設定の名前の一覧"] = d.page.itemTitles("IDC_COMBO_SETTINGNAME").joined(separator: "/"); d.page.select("IDC_COMBO_SETTINGNAME", now); d.page.onChange?("IDC_COMBO_SETTINGNAME"); return all
}
var continue_ = false, changed: Set<String> = []
let start = Date(); var seeds = 0, ops = 0, restarts = 0, found: [String: (Int, String)] = [:]
for seed in first..<(first + count) {
    if Date().timeIntervalSince(start) > limit { break }
    autoreleasepool {
        r = Rng(seed); seeds += 1; let d = PrintSettingDialog(currentIndex: doc.editor.printSettingIndex, lineNumberColumns: 3)!; let before = looks(d); var log: [String] = []; var ok = false
        d.onClose = { ok = true }
        for _ in 0..<r.next(10) + 1 { ops += 1; let parts = operate(d.page); log.append(parts); if ok { break } }
        if ok && !d.result { continue_ = true } else { continue_ = false }
        let shown = looks(d), index = d.page.selectedIndex("IDC_COMBO_SETTINGNAME"); if !ok { d.page.onButton?("IDOK") }
        if d.result { d.apply(to: doc.editor) } else if !continue_ { found["OK できない", default: (0, "種 \(seed) \(log)")].0 += 1 }
        let cancelled = !d.result; for k in shown.keys where shown[k] != before[k] { changed.insert(k.replacingOccurrences(of: "設定[0-9] ", with: "", options: .regularExpression)) }
        for restart in [false, true] where !restart || seed % 3 == 0 {
            if restart { restarts += 1; EditorCore.shutdown(savingSettings: true); guard EditorCore.startup() else { out("NG 起動しない 種 \(seed)"); return } }
            let q = PrintSettingDialog(currentIndex: doc.editor.printSettingIndex, lineNumberColumns: 3)!, now = looks(q), want = cancelled ? before : shown
            if !restart, !cancelled, q.page.selectedIndex("IDC_COMBO_SETTINGNAME") != index { found["選んでいる設定", default: (0, "種 \(seed) \(index) → \(q.page.selectedIndex("IDC_COMBO_SETTINGNAME"))")].0 += 1 }
            for k in Set(want.keys).union(now.keys).sorted() where want[k] != now[k] {
                let key = "\(k.replacingOccurrences(of: "設定[0-9] ", with: "", options: .regularExpression))：\(now[k] == before[k] ? "前の値に戻った" : "違う値になった")\(cancelled ? "（キャンセルなのに変わった）" : "")\(restart ? "（再起動のあと）" : "")"
                if show { out("  \(key) 種 \(seed) \(k) \(want[k] ?? "なし") → \(now[k] ?? "なし")") }; found[key] = ((found[key]?.0 ?? 0) + 1, found[key]?.1 ?? "種 \(seed) \(k) \(want[k] ?? "なし") → \(now[k] ?? "なし")（はじめ \(before[k] ?? "なし")）　\(log)")
            }
        }
    }
}
for (k, v) in found.sorted(by: { $0.key < $1.key }) { out("違い \(k)　\(v.0) 回：\(v.1.replacingOccurrences(of: "\n", with: "⏎"))") }
out("種 \(first)〜 \(seeds) 個、操作 \(ops) 回、再起動 \(restarts) 回、変えた部品 \(changed.count) 種類（\(changed.sorted().joined(separator: "・"))）、違い \(found.count) 種類、\(Int(Date().timeIntervalSince(start))) 秒"); finishHost()
