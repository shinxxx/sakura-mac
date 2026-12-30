// setlong：sakura.ini の文字の項目に、とても長い文字（かな・絵文字）を設定画面と同じ入り口で入れて、
//   入る長さ（原版の欄の上限＝バッファの大きさ − 1）・切れ目で絵文字が半分にならないか・ほかの項目が変わらないか・起動し直しても同じかを見る（第 9 次全面測試）
// 使い方：setlong [節の一部]　／　setlong ui [ページの名前の一部]（設定画面の全部の入力欄：何文字まで保存できて、1 文字多いとどうなるか）　／　setlong steps　／　setlong exts（拡張子の一覧を 63・64・80 文字にする）
import AppKit
import EditorBridge
startHost(); LaunchOptions.registerDefaults()
let only = CommandLine.arguments.dropFirst().first ?? ""
if only == "exts" {	// 拡張子の一覧：原版の欄は 63 文字まで（それ以上は打てない）。Mac 版で 64 文字以上にして OK を押したとき
    func get(_ k: String) -> String { EditorCore.commonSetting(section: "Types(1)", key: k) ?? "?" }
    out("前：名前「\(get("szTypeName"))」、拡張子「\(get("szTypeExts"))」")
    for n in [63, 64, 80] {
        let v = String((0..<40).map { "e\($0)" }.joined(separator: ",").prefix(n)), ok = EditorCore.setCommonSettings(["szTypeExts": v, "szTypeName": "名前\(n)"], section: "Types(1)")
        out("拡張子 \(n) 文字、名前も変えて OK → \(ok ? "できた" : "失敗")、拡張子は \(get("szTypeExts").count) 文字「\(get("szTypeExts"))」、名前「\(get("szTypeName"))」")
    }
    finishHost()
}
func ini() -> [String: String] {
    _ = EditorCore.saveSettings(); let s = String(decoding: try! Data(contentsOf: URL(fileURLWithPath: EditorCore.settingsFilePath)), as: UTF8.self); var sec = "", r: [String: String] = [:]
    for l in s.split(whereSeparator: \.isNewline) { if l.hasPrefix("["), l.hasSuffix("]"), !l.contains("=") { sec = String(l.dropFirst().dropLast()) } else if let e = l.firstIndex(of: "=") { r[sec + "\u{1}" + l[..<e]] = String(l[l.index(after: e)...]) } }
    return r
}
func get(_ s: String, _ k: String) -> String { EditorCore.commonSetting(section: s, key: k) ?? "" }
if only == "ui" {	// 「共通設定」「タイプ別設定」の全部の入力欄：何文字まで保存できて、1 文字多いとどうなるか（本物のページに入れて OK → 開き直す）
    LastWindowCheck.terminate = { }; _ = SakuraDocumentController(); L10n.language = "ja"; EditorCore.uiLanguage = L10n.coreLanguage; var told: [String] = []
    CommonSettingsPages.confirm = { _ in true }; CommonSettingsPages.inform = { told.append($0) }; TypeSettingsPages.showMessage = { told.append($0) }
    let guardTimer = Timer(timeInterval: 0.2, repeats: true) { _ in if let w = NSApp.modalWindow { told.append("窓口「\(w.title)」"); NSApp.abortModal() } }; RunLoop.main.add(guardTimer, forMode: .modalPanel)
    func open(_ common: Bool, _ n: Int) -> PropSheetWindowController { common ? CommonSettingsWindowController(store: CoreCommonSettingsStore(), page: n)! : TypeSettingsWindowController(store: CoreCommonSettingsStore(), typeIndex: 1, page: n)! }
    func fields(_ v: NSView) -> [NSTextField] { (v as? NSTextField).map { $0.isEditable ? [$0] : [] } ?? v.subviews.flatMap(fields) }
    var lost: [String] = [], cut: [String] = [], other: [String] = []; let page = CommandLine.arguments.dropFirst(2).first ?? ""
    for common in [true, false] {
        let names = open(common, 0).dialogs.pages.map(\.name)
        for n in names.indices where page.isEmpty || names[n].contains(page) {
            let c = open(common, n), ids = fields(c.page(n).view).filter { Int($0.stringValue) == nil }.map { $0.accessibilityIdentifier() }.filter { !$0.isEmpty }; c.cancel(nil)
            for id in ids {
                func put(_ k: Int) -> String {
                    let d = open(common, n), q = d.page(n); guard let f = q.control(id) as? NSTextField else { d.cancel(nil); return "欄がない" }
                    f.stringValue = String(repeating: "x", count: k); q.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: f)); d.ok(nil)
                    let e = open(common, n), now = e.page(n).text(id); e.cancel(nil); return now
                }
                func full(_ k: Int) -> Bool { put(k) == String(repeating: "x", count: k) }
                let name = "\(common ? "共通設定" : "タイプ別設定") > \(names[n]) \(id)"; told = []
                guard full(3) else { other.append("\(name)（3 文字 → 「\(put(3).prefix(20))」）"); continue }; if full(3000) { other.append("\(name)（3000 文字でも入る）"); _ = put(3); continue }
                var lo = 3, hi = 3000; for c in [255, 259, 63, 1023, 127, 99] where c > lo && c < hi { if full(c) { lo = c; _ = put(3); if full(c + 1) { lo = c + 1 } else { hi = c + 1 } } else { hi = c }; _ = put(3) }
                while hi - lo > 1 { let m = (lo + hi) / 2; _ = put(3); if full(m) { lo = m } else { hi = m } }
                _ = put(3); told = []; let after = put(lo + 1); if after == "xxx" { lost.append(name); out("★ \(name)：\(lo) 文字まで。\(lo + 1) 文字だと何も保存されない\(told.isEmpty ? "（知らせもない）" : "（\(told)）")") } else { cut.append(name); out("　切れる \(name)：\(lo) 文字まで。\(lo + 1) 文字だと \(after.count) 文字になる") }
                _ = put(3)
            }
        }
    }
    for l in other { out("　ほか \(l)") }
    out("何も保存されない欄 \(lost.count)、切れて保存する欄 \(cut.count)、ほか \(other.count)"); finishHost()
}
if only == "steps" {	// 長さを変えながら入れて、入った長さを見る（途中から「まったく入らない」になる長さがあるか）
    for (sec, key) in [("Types(1)", "szTypeExts"), ("Types(1)", "szTypeName"), ("Common", "szTabWndCaption"), ("Common", "szDateFormat"), ("Common", "szMidashiKigou"), ("Types(1)", "szKinsokuHead"), ("Common", "szExtHelp"), ("Nickname", "To00")] {
        let v = get(sec, key); var r: [String] = []
        for n in [10, 63, 64, 100, 128, 200, 255, 256, 259, 260, 261, 300, 400, 511, 512, 513, 600, 1000] { _ = EditorCore.setCommonSetting("z", section: sec, key: key); let ok = EditorCore.setCommonSetting(String(repeating: "x", count: n), section: sec, key: key), now = get(sec, key); r.append("\(n)→\(now == "z" ? "入らない" : "\(now.count)")\(ok ? "" : "（失敗）")") }
        _ = EditorCore.setCommonSetting(v, section: sec, key: key); out("\(sec)/\(key)：\(r.joined(separator: "、"))")
    }
    finishHost()
}
var ng: [String: (Int, String)] = [:], sizes: [String: Set<Int>] = [:], refused: Set<String> = [], done = 0
func bad(_ kind: String, _ detail: String) { let n = ng[kind]?.0 ?? 0; ng[kind] = (n + 1, ng[kind]?.1 ?? detail) }
let start = ini(), keys = start.keys.sorted().map { $0.split(separator: "\u{1}", omittingEmptySubsequences: false).map(String.init) }
let targets = keys.filter { p in let s = p[0], k = p[1], v = start[s + "\u{1}" + k]!; return (only.isEmpty || s.contains(only)) && !["MRU", "Keys", "Grep", "Folders", "Cmd", "Plugin", "Print", "Font", "Other", "KeyWords", "KeyBind", "MainMenu"].contains(s) && !k.hasPrefix("C[") && !(s.hasPrefix("Types(") && !["Types(0)", "Types(1)", "Types(3)"].contains(s)) && v.range(of: "^-?[0-9]+(,-?[0-9]+)*$", options: .regularExpression) == nil }
let words = [("かな", String(repeating: "あ", count: 700)), ("絵文字", String(repeating: "😀", count: 350)), ("a＋絵文字", "a" + String(repeating: "😀", count: 350))]
for p in targets {
    let (s, k) = (p[0], p[1]), v = get(s, k), family = s.replacingOccurrences(of: "[0-9]+", with: "N", options: .regularExpression) + "/" + k.replacingOccurrences(of: "[0-9]+", with: "N", options: .regularExpression)
    if (sizes[family]?.count ?? 0) > 0, done > 40, k.range(of: "\\[[0-9]+\\]|[0-9]{2}$", options: .regularExpression) != nil, !k.contains("[0"), !k.contains("00") { continue }	// 一覧は初めのいくつかだけ
    done += 1
    for (name, w) in words {
        guard EditorCore.setCommonSetting(w, section: s, key: k) else { refused.insert(family); continue }
        let now = get(s, k); if now.contains("\u{FFFD}") { bad("絵文字が半分になる \(family)", "\(name) → \(now.utf16.count) 文字、終わり「\(now.suffix(2))」") } else if !w.hasPrefix(now) { bad("入れた字と違う \(family)", "\(name) → \(now.prefix(30))…") }
        if name == "かな" { sizes[family, default: []].insert(now.utf16.count)
            let after = ini(); for (x, y) in after where x != s + "\u{1}" + k && start[x] != y { bad("ほかの項目が変わる \(family)", "\(x.replacingOccurrences(of: "\u{1}", with: "/"))：\((start[x] ?? "なし").prefix(40)) → \(y.prefix(40))"); break } }
    }
    _ = EditorCore.setCommonSetting(v, section: s, key: k)
}
// まとめて全部に入れて、起動し直す
for p in targets { _ = EditorCore.setCommonSetting(words[2].1, section: p[0], key: p[1]) }; let before = targets.map { get($0[0], $0[1]) }
EditorCore.shutdown(savingSettings: true); _ = EditorCore.startup()
for (p, b) in zip(targets, before) { let a = get(p[0], p[1]); if a != b { bad("起動し直すと変わる \(p[0].replacingOccurrences(of: "[0-9]+", with: "N", options: .regularExpression))/\(p[1].replacingOccurrences(of: "[0-9]+", with: "N", options: .regularExpression))", "\(b.utf16.count) 文字 → \(a.utf16.count) 文字「\(a.prefix(12))…\(a.suffix(3))」") } }
for (f, n) in sizes.sorted(by: { $0.key < $1.key }) { out("　\(f)：\(n.sorted().map(String.init).joined(separator: "・")) 文字まで") }
for (k, d) in ng.sorted(by: { $0.key < $1.key }) { out("NG \(k)：\(d.1)（\(d.0) 回）") }
out("試した項目 \(done)、違い \(ng.count) 種類、断る項目 \(refused.count) 種類：\(refused.sorted().prefix(30))"); finishHost()
