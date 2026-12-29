// setempty：sakura.ini の全部の項目を「文字を入れる → 空にする」「数を変える → 元に戻す」と、設定画面と同じ入り口で書いて、そのとおりになるか調べる（第 9 次全面測試）。
// 専用の画面・部品が書く節（印刷・フォント・キーワード・キー・メインメニュー）と、決まった形の色の項目は除く。
// 一覧の項目（辞書・正規表現・マクロ・ファイル名の置換など）は、後ろから減らして、減った分が残らないかも見る。
// 使い方：setempty [節の一部]
import AppKit
import EditorBridge
startHost(); LaunchOptions.registerDefaults()
let only = CommandLine.arguments.dropFirst().first ?? "", tmp = FileManager.default.temporaryDirectory.appendingPathComponent("probe9-empty-\(getpid())"); try! FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
func ini() -> [(String, String, String)] {
    _ = EditorCore.saveSettings(); let s = String(decoding: try! Data(contentsOf: URL(fileURLWithPath: EditorCore.settingsFilePath)), as: UTF8.self); var sec = "", r: [(String, String, String)] = []
    for l in s.split(whereSeparator: \.isNewline) { if l.hasPrefix("["), l.hasSuffix("]"), !l.contains("=") { sec = String(l.dropFirst().dropLast()) } else if let e = l.firstIndex(of: "=") { r.append((sec, String(l[..<e]), String(l[l.index(after: e)...]))) } }
    return r
}
func get(_ s: String, _ k: String) -> String { EditorCore.commonSetting(section: s, key: k) ?? "" }
var ng: [String: (Int, String)] = [:], strings = 0, numbers = 0, refused: Set<String> = []
func bad(_ kind: String, _ detail: String) { let n = ng[kind]?.0 ?? 0; ng[kind] = (n + 1, ng[kind]?.1 ?? detail) }
let all = ini().filter { (only.isEmpty || $0.0.contains(only)) && !["MRU", "Keys", "Grep", "Folders", "Cmd", "Plugin", "Print", "Font", "Other", "KeyWords", "KeyBind", "MainMenu"].contains($0.0) && !$0.1.hasPrefix("C[") && !($0.0.hasPrefix("Types(") && !["Types(0)", "Types(1)", "Types(3)"].contains($0.0)) }
for (s, k, v) in all {
    let family = s.replacingOccurrences(of: "[0-9]+", with: "N", options: .regularExpression) + "/" + k.replacingOccurrences(of: "[0-9]+", with: "N", options: .regularExpression)
    if v.range(of: "^-?[0-9]+(,-?[0-9]+)*$", options: .regularExpression) != nil {
        guard let old = Int(v) else { continue }; numbers += 1	// 数：1 つ違う値にして、戻す（範囲の外なら入らないので、そのときは変わらないこと）
        for n in [old == 0 ? 1 : old - 1, old + 1] { let ok = EditorCore.setCommonSetting("\(n)", section: s, key: k), now = get(s, k); if ok, now != "\(n)", now != "\(old)" { bad("数が別の値になる \(family)", "\(old) → \(n) と書いて \(now)") }
            _ = EditorCore.setCommonSetting("\(old)", section: s, key: k); if get(s, k) != "\(old)" { bad("数が元に戻らない \(family)", "\(old) → \(get(s, k))") } }
        continue
    }
    strings += 1; let word = v.isEmpty ? "abc" : v + "x"
    if !EditorCore.setCommonSetting(word, section: s, key: k) { refused.insert(family) }
    _ = EditorCore.setCommonSetting("", section: s, key: k); let e = get(s, k); if !e.isEmpty { bad("空にできない \(family)", "\(word) → 空 と書いて \(e.prefix(60))") }
    if !v.isEmpty { _ = EditorCore.setCommonSetting(v, section: s, key: k); if get(s, k) != v { bad("文字が元に戻らない \(family)", "\(v.prefix(40)) → \(get(s, k).prefix(40))") } }
}
/// 一覧：n 個入れて、設定画面と同じように「残りは空」で減らす
func list(_ name: String, _ s: String, _ n: Int, _ keys: @escaping (Int) -> [String: String], count: String? = nil) {
    guard only.isEmpty || s.contains(only) else { return }
    func put(_ m: Int) -> Bool { var d: [String: String] = [:]; for i in 0..<n { for (k, v) in keys(i) { d[k] = i < m ? v : "" } }; if let count { d[count] = "\(m)" }; return EditorCore.setCommonSettings(d, section: s) }
    for m in [n, n - 1, n / 2, 1, 0] {
        guard put(m) else { bad("一覧を書けない \(name)", "\(m) 個"); break }
        for restart in [false, true] where !(restart && name.contains("正規表現")) {	// 再起動のあと、空きの後ろに既定の正規表現が見えるのは害がない（読むときは最初の空きで止まる。原版も同じ）
            if restart { EditorCore.shutdown(savingSettings: true); _ = EditorCore.startup() }
            var left: [String] = []; for i in 0..<n { for (k, v) in keys(i).sorted(by: { $0.key < $1.key }) { let now = get(s, k); if i < m, now != v { bad("一覧の中身が違う \(name)", "\(m) 個：\(k) \(v.prefix(40)) → \(now.prefix(40))") }; if i >= m, !now.isEmpty { left.append("\(k)=\(now.suffix(24))") } } }
            if !left.isEmpty { bad("減らした項目が残る \(name)", "\(n) 個 → \(m) 個\(restart ? "（再起動のあと）" : "")：\(left.prefix(3))") } }
    }
}
let khp = (0..<20).map { n -> String in let u = tmp.appendingPathComponent("d\(n).khp"); try! Data(";説明\(n)\r\nabc /// x\r\n".utf8).write(to: u); return u.path }
for t in [0, 1, 3] {
    list("タイプ別設定：辞書", "Types(\(t))", 20, { [String(format: "KDct[%02d]", $0): "1,説明\($0),\(khp[$0])"] })
    list("タイプ別設定：正規表現キーワード", "Types(\(t))", 100, { [String(format: "RxKey[%03d]", $0): "RK1,/a\($0)/k"] })
}
list("マクロ", "Macro", 50, { [String(format: "Name[%03d]", $0): "名前\($0)", String(format: "File[%03d]", $0): "m\($0).js"] })
list("ファイル名の置換", "Nickname", 16, { [String(format: "From%02d", $0): "/a\($0)/", String(format: "To%02d", $0): "[a\($0)]"] }, count: "ArrNum")
for (k, d) in ng.sorted(by: { $0.key < $1.key }) { out("NG \(k)：\(d.1)（\(d.0) 回）") }
out("文字の項目 \(strings)、数の項目 \(numbers)、違い \(ng.count) 種類。「abc」や後ろに x を付けた値を断る項目 \(refused.count) 種類：\(refused.sorted().prefix(40))"); finishHost()
