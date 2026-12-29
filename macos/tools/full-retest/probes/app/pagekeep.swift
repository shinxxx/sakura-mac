// pagekeep：「共通設定」「タイプ別設定」の 1 ページを開き、見えている部品（チェック・ラジオ・ポップアップ・入力欄・一覧・ボタン）をでたらめに操作して OK。
// もう一度開いたとき（ときどき再起動のあと）に、OK を押す前と同じに見えるか調べる（第 9 次全面測試）。違いは部品ごとに 1 回だけ書く。
// 使い方：pagekeep [最初の種＝1] [数＝100000] [秒の上限＝50] [ページの名前の一部]。SHOW=1 で違うたびに書く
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
/// 本物の核心に書いて、断られた（false：その節が全部もとに戻る）ページを数える
var refused: [String: (Int, String)] = [:], nowPage = ""
final class Store: CommonSettingsStore {
    let real = CoreCommonSettingsStore()
    func value(section: String, key: String) -> String? { real.value(section: section, key: key) }
    func setValues(_ v: [String: String], section: String) -> Bool {
        let ok = real.setValues(v, section: section)
        if !ok { let bad = v.filter { $0.value != "" && real.value(section: section, key: $0.key) == nil }.keys.sorted(); refused["\(nowPage) [\(section.hasPrefix("Types(") ? "Types" : section)]"] = ((refused["\(nowPage) [\(section.hasPrefix("Types(") ? "Types" : section)]"]?.0 ?? 0) + 1, "\(v.count) 項目のうち、核心にない項目 \(bad.count) 個（\(bad.prefix(3).map { "\($0)=\(v[$0]!)" }.joined(separator: "、"))）") }
        return ok
    }
    func save() -> Bool { real.save() }
}
/// キー割り当て・メニュー・ツールバーのページ：画面の一覧は 1 つのメニューだけなので、核心の複製の全部の値で比べる
func commands(_ e: EditorCommandSettingsEditor) -> [String: String] { var d: [String: String] = [:]; for s in ["KeyBind", "CustMenu", "Toolbar", "MainMenu"] { for (k, v) in e.iniValues(section: s) { d["\(s)/\(k)"] = v } }; return d }
let commandPages: Set<String> = ["キー割り当て", "カスタムメニュー", "ツールバー", "メインメニュー"]
let start = Date(); var seeds = 0, ops = 0, restarts = 0, found: [String: (Int, String)] = [:], per: [String: Int] = [:]
let commonNames = CommonSettingsWindowController(store: CoreCommonSettingsStore(), page: 0)!.dialogs.pages.map(\.name), typeNames = TypeSettingsWindowController(typeIndex: 0, page: 0)!.dialogs.pages.map(\.name)
let targets = commonNames.indices.map { (true, $0, commonNames[$0]) } + typeNames.indices.map { (false, $0, "型 " + typeNames[$0]) }
let chosen = targets.filter { only.isEmpty || $0.2.contains(only) }
/// CANCEL=1：OK のかわりにキャンセルを押し、設定（sakura.ini の全部の項目）が 1 つも変わっていないか見る
let cancel = ProcessInfo.processInfo.environment["CANCEL"] != nil, check = ProcessInfo.processInfo.environment["CANCEL"] == "check"	// check：最初の 1 回だけ OK（違いを見つけられるか確かめる）
func dump() -> [String: String] {
    _ = EditorCore.saveSettings(); guard let d = FileManager.default.contents(atPath: EditorCore.settingsFilePath) else { return [:] }
    let text = String(data: d, encoding: d.starts(with: [0xFF, 0xFE]) ? .utf16 : .utf8) ?? ""; var all: [String: String] = [:], section = ""
    for l in text.components(separatedBy: "\r\n") {
        if l.hasPrefix("["), l.hasSuffix("]") { section = l; continue }
        guard let e = l.firstIndex(of: "=") else { continue }; let k = section + String(l[..<e]); if all[k] == nil { all[k] = String(l[l.index(after: e)...]) }
    }
    return all
}
for seed in first..<(first + count) {
    if Date().timeIntervalSince(start) > limit { break }
    autoreleasepool {
        r = Rng(seed); seeds += 1; let (common, n, name) = chosen[seed % chosen.count]; nowPage = name; let type = r.next(EditorCore.typeSettings.count); per[name, default: 0] += 1
        func open() -> PropSheetWindowController { common ? CommonSettingsWindowController(store: Store(), page: n)! : TypeSettingsWindowController(store: Store(), typeIndex: type, page: n)! }
        let ini0 = cancel ? dump() : [:]
        let c = open(), p = c.page(n); settle(p); let before = look(p); var log: [String] = []
        for _ in 0..<r.next(10) + 1 { ops += 1; log.append(operate(p)) }
        if cancel {
            if check, seed == first { c.ok(nil) } else { c.cancel(nil) }; let ini1 = dump()
            for k in Set(ini0.keys).union(ini1.keys).sorted() where ini0[k] != ini1[k] {
                let kk = k.replacingOccurrences(of: "[0-9]+", with: "N", options: .regularExpression), detail = "種 \(seed)　\(k) 「\((ini0[k] ?? "なし").prefix(80))」 → 「\((ini1[k] ?? "なし").prefix(80))」　\(log)"
                found["\(name) キャンセルしたのに変わった \(kk)", default: (0, detail)].0 += 1
            }
            return
        }
        settle(p); var shown = look(p)
        // 原版と同じ：「TAB の表示文字列」は 8 文字に足りない分を空白で埋めて保存する（CPropTypesScreen.cpp:621）
        if let v = shown["IDC_EDIT_TABVIEWSTRING"], v.hasPrefix("文字「"), v.hasSuffix("」") {
            let typed = Array(v.dropFirst(3).dropLast().utf16.prefix(8).prefix { ![0, 9, 10, 13].contains($0) })
            shown["IDC_EDIT_TABVIEWSTRING"] = "文字「" + String(decoding: typed + Array("^       ".utf16).dropFirst(typed.count), as: UTF16.self) + "」"
        }
        if commandPages.contains(name) { c.loadedPages.first { $0.page === p }?.logic.getData(p, c.values) }; let wanted = commandPages.contains(name) ? c.values.commandEditor.map(commands) : nil; if let w = wanted { shown = Dictionary(uniqueKeysWithValues: w.map { ("値 " + $0.key.replacingOccurrences(of: "[0-9]+", with: "N", options: .regularExpression) + "｜" + $0.key, $0.value) }) }; c.ok(nil)
        for restart in [false, true] where !restart || seed % 3 == 0 {
            if restart { restarts += 1; EditorCore.shutdown(savingSettings: true); guard EditorCore.startup() else { out("NG 起動しない 種 \(seed) \(name) \(log)"); return } }
            let d = open(), q = d.page(n); settle(q); var now = look(q); if wanted != nil { now = Dictionary(uniqueKeysWithValues: commands(EditorCommandSettingsEditor()!).map { ("値 " + $0.key.replacingOccurrences(of: "[0-9]+", with: "N", options: .regularExpression) + "｜" + $0.key, $0.value) }) }; d.cancel(nil)
            for k in Set(shown.keys).union(now.keys).sorted() where shown[k] != now[k] && !(k.hasPrefix("値 ") && (shown[k] ?? "") == (now[k] ?? "")) {
                let kind = now[k] == before[k] ? "前の値に戻った" : "違う値になった", kk = k.components(separatedBy: "｜")[0], key = "\(name) \(kk)：\(kind)\(restart ? "（再起動のあとだけ）" : "")"
                if restart, found["\(name) \(kk)：\(kind)"] != nil { continue }
                func s(_ x: String?) -> String { let x = x ?? "部品なし"; return x.count > 160 ? String(x.prefix(160)) + "…" : x }
                var detail = "種 \(seed)　OK の前 \(s(shown[k])) → \(s(now[k]))\(kk == k ? "" : " " + k.components(separatedBy: "｜")[1])（はじめ \(s(before[k]))）　\(log)"; if k.hasPrefix("一覧") { let x = shown[k]!.split(separator: "\n", omittingEmptySubsequences: false), y = (now[k] ?? "").split(separator: "\n", omittingEmptySubsequences: false); let i = zip(x, y).enumerated().first { $0.element.0 != $0.element.1 }?.offset ?? min(x.count, y.count); detail = "種 \(seed)　\(x.count) 行 → \(y.count) 行、\(i) 行目から「\(i < x.count ? x[i] : "-")」→「\(i < y.count ? y[i] : "-")」　\(log)" }
                if show { out("  \(key) \(detail)") }; found[key] = ((found[key]?.0 ?? 0) + 1, found[key]?.1 ?? detail)
            }
        }
    }
}
for (k, v) in found.sorted(by: { $0.key < $1.key }) { out("違い \(k)　\(v.0) 回：\(v.1.replacingOccurrences(of: "\n", with: "⏎"))") }
for (k, v) in refused.sorted(by: { $0.key < $1.key }) { out("★OK で断られた \(k)　\(v.0) 回：\(v.1)") }
out("種 \(first)〜 \(seeds) 個、操作 \(ops) 回、再起動 \(restarts) 回、\(per.count) ページ、違い \(found.count) 種類、\(cancel ? "比べた項目 \(dump().count) 個、" : "")\(Int(Date().timeIntervalSince(start))) 秒"); finishHost()
