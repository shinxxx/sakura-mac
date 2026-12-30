// typelists：「タイプ別設定」の「正規表現キーワード」「キーワードヘルプ」のページを、画面に出さずにでたらめに操作して、OK・再起動のあとの一覧が操作どおりか調べる（第 9 次全面測試）。
// 使い方：typelists [最初の種＝1] [数＝100000] [秒の上限＝50]
import AppKit
import EditorBridge
struct Rng { var s: UInt64; mutating func next(_ n: Int) -> Int { s ^= s << 13; s ^= s >> 7; s ^= s << 17; return Int(s % UInt64(max(1, n))) }; init(_ k: Int) { s = UInt64(k) &* 0x9E3779B97F4A7C15 | 1; for _ in 0..<8 { _ = next(2) } } }
startHost(); LaunchOptions.registerDefaults(); LastWindowCheck.terminate = { }
_ = SakuraDocumentController(); L10n.language = "ja"; EditorCore.uiLanguage = L10n.coreLanguage
var messages = 0; TypeSettingsPages.showMessage = { _ in messages += 1 }; CommonSettingsPages.confirm = { _ in true }
let a = CommandLine.arguments.dropFirst().compactMap { Int($0) }, first = a.first ?? 1, count = a.dropFirst().first ?? 100000, limit = Double(a.dropFirst(2).first ?? 50)
let folder = FileManager.default.temporaryDirectory.appendingPathComponent("probe9-lists-\(getpid())"); try! FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
let dictionaries = (0..<30).map { n -> String in let u = folder.appendingPathComponent("辞書\(n).khp"); try! Data(";説明 \(n)\r\nabc /// \(n)\r\n".utf8).write(to: u); return u.path }
func section(_ i: Int) -> [String: String] {	// sakura.ini に書いて、その節を読む
    _ = EditorCore.saveSettings(); let s = String(decoding: try! Data(contentsOf: URL(fileURLWithPath: EditorCore.settingsFilePath)), as: UTF8.self); var on = false, d: [String: String] = [:]
    for l in s.split(whereSeparator: \.isNewline) { if l.hasPrefix("["), l.hasSuffix("]"), !l.contains("=") { on = l == "[Types(\(i))]" } else if on, let e = l.firstIndex(of: "=") { d[String(l[..<e])] = String(l[l.index(after: e)...]) } }
    return d
}
/// 生きている一覧（最初の空きまで）
func live(_ i: Int, _ prefix: String, _ width: Int) -> [String] { var r: [String] = []; for n in 0..<100 { let v = EditorCore.commonSetting(section: "Types(\(i))", key: prefix + "[" + String(repeating: "0", count: width - String(n).count) + "\(n)]") ?? ""; if v.isEmpty { break }; r.append(v) }; return r }
let others = { (d: [String: String]) in d.filter { !$0.key.hasPrefix("RxKey") && !$0.key.hasPrefix("KDct") && !["nKeyHelpNum", "bUseRegexKeyword", "bUseKeyWordHelp"].contains($0.key) } }
func short(_ l: [String]) -> [String] { l.prefix(12).map { $0.contains("辞書") ? String($0[$0.range(of: "辞書")!.lowerBound...].dropLast(4)) : String($0.prefix(12)) } }
let start = Date(); var seeds = 0, bad = 0, steps = 0, restarts = 0
for seed in first..<(first + count) {
    if Date().timeIntervalSince(start) > limit || bad > 8 { break }
    autoreleasepool {
        var r = Rng(seed); seeds += 1; let i = r.next(EditorCore.typeSettings.count), rx = r.next(3) > 0, name = rx ? "RxKey" : "KDct", width = rx ? 3 : 2, max = rx ? 100 : 20
        let c = TypeSettingsWindowController(typeIndex: i, page: rx ? 3 : 4)!, n = (0..<c.dialogs.pages.count).first { c.dialogs.pages[$0].dialog == (rx ? "IDD_PROP_REGEX" : "IDD_PROP_KEYHELP") }!; c.showPage(n); let p = c.page(n), list = p.list(rx ? "IDC_LIST_REGEX" : "IDC_LIST_KEYHELP")!
        let before = live(i, name, width), rest = others(section(i)); var model = before.map { String($0[$0.index(after: $0.firstIndex(of: ",")!)...]) }; if !rx { model = model.map { String($0[$0.index(after: $0.firstIndex(of: ",")!)...]) } }; var log: [String] = []
        for _ in 0..<r.next(rx && r.next(20) == 0 ? 130 : 14) {
            steps += 1; if !model.isEmpty, r.next(3) > 0 { list.select(r.next(model.count)) }; let at = list.selectedRow, op = r.next(9)
            let b = rx ? "IDC_BUTTON_REGEX_" : "IDC_BUTTON_KEYHELP_"; let value = rx ? "/k\(r.next(4) == 0 ? String(repeating: "x", count: r.next(900)) : "")\(r.next(60))/k" : dictionaries[r.next(dictionaries.count)]
            func set() { p.setText(rx ? "IDC_EDIT_REGEX" : "IDC_EDIT_KEYHELP", value) }
            switch op {
            case 0, 1, 2: set(); p.onButton?(b + (rx && op == 0 ? "ADD" : "INS")); if !model.contains(value), model.count < max { model.insert(value, at: rx && op == 0 || at < 0 ? model.count : at) }; log.append("入れる \(at)")
            case 3: set(); p.onButton?(b + "UPD"); if at >= 0, !model.enumerated().contains(where: { $0.offset != at && $0.element == value }) { model[at] = value }; log.append("更新 \(at)")
            case 4: p.onButton?(b + "DEL"); if at >= 0 { model.remove(at: at) }; log.append("削除 \(at)")
            default: let to = [0, at - 1, at + 1, model.count - 1][op - 5]; p.onButton?(b + ["TOP", "UP", "DOWN", "LAST"][op - 5]); if at >= 0, model.indices.contains(to) { model.insert(model.remove(at: at), at: to) }; log.append("動かす \(at)→\(to)")
            }
        }
        let shown = list.rows.map { $0[rx ? 0 : 0] }; if rx, shown != model { bad += 1; out("NG 種 \(seed) Types(\(i))：画面の一覧が操作と違う \(shown.count)・\(model.count)　\(log)") }
        let ok = r.next(6) > 0; if ok { c.ok(nil) } else { c.cancel(nil) }
        let want = ok ? model : before.map { v in rx ? String(v[v.index(after: v.firstIndex(of: ",")!)...]) : String(v.split(separator: ",", maxSplits: 2)[2]) }
        for step in 0..<(r.next(3) == 0 ? 2 : 1) {
            if step == 1 { restarts += 1; EditorCore.shutdown(savingSettings: true); guard EditorCore.startup() else { bad += 1; out("NG 起動しない"); return } }
            let got = live(i, name, width).map { v in rx ? String(v[v.index(after: v.firstIndex(of: ",")!)...]) : String(v.split(separator: ",", maxSplits: 2)[2]) }
            if got != want { bad += 1; out("NG 種 \(seed) Types(\(i)) \(name)\(step == 1 ? "（再起動のあと）" : "")：\(want.count) 個のはずが \(got.count) 個。はじめ \(short(before))、はず \(short(want))、実際 \(short(got))　\(log)"); break }
        }
        let now = others(section(i)); if now != rest { bad += 1; out("NG 種 \(seed) Types(\(i))：ほかの設定が変わった \(rest.keys.filter { rest[$0] != now[$0] }.sorted().prefix(4))") }
    }
}
out("種 \(first)〜 \(seeds) 個、操作 \(steps) 回、再起動 \(restarts) 回、知らせ \(messages) 回、違い \(bad)、\(Int(Date().timeIntervalSince(start))) 秒"); finishHost()
