// 設定を「保存して読み直す」「書き出して読み込む」と、元の値に戻るか（でたらめな値で確かめる。第 9 次）
// 使い方：setio [最初の種＝1] [数＝10] [秒の上限＝50] [ini|type|parts|keyword|command|tree|history]
//   ini：全部の設定を sakura.ini に保存 → 核心ライブラリを起動し直す　type：タイプ別設定の .ini　parts：色（.col）・正規表現キーワード（.rkw）・辞書の一覧（.txt）
//   keyword：強調キーワード（.kwd）　command：キー割り当て（.key）・カスタムメニュー（.mnu）・メインメニュー（.ini）　tree：ファイルツリー（.ini）
//   history：検索・置換・Grep・タグジャンプの履歴（TAB・改行・制御文字も入れて、起動し直しても同じか、ほかの設定が変わらないか）
import AppKit
import EditorBridge
startHost(); L10n.language = "ja"; EditorCore.uiLanguage = L10n.coreLanguage
let args = CommandLine.arguments.dropFirst().map { $0 }, first = Int(args.first ?? "") ?? 1, count = args.count > 1 ? Int(args[1]) ?? 10 : 10, limit = args.count > 2 ? Double(args[2]) ?? 50 : 50, only = args.count > 3 ? args[3] : ""
struct Rng { var s: UInt64; mutating func next(_ n: Int) -> Int { s ^= s << 13; s ^= s >> 7; s ^= s << 17; return Int(s % UInt64(max(1, n))) }; init(_ k: Int) { s = UInt64(k) &* 0x9E3779B97F4A7C15 | 1; for _ in 0..<8 { _ = next(2) } } }
let odd = ["\"", "'", ",", "=", "[", "]", ";", "\\", "%", "&", "#", "/", "//", " ", "　", "|", "<", ">", "*", "?", "あ", "漢字", "ﾊﾟ", "か\u{3099}", "😀", "👨‍👩‍👧", "é", "a", "B", "0", "9", "-", "+", ".", ":", "$", "^", "(", ")", "{", "}", "~", "`", "@", "!", "_", "\\n", "%20", "\"\"", "・", "ー", "〜", "¥", "\u{200B}", "word", "Ａ"]
var r = Rng(1), tmp = FileManager.default.temporaryDirectory.appendingPathComponent("setio"), kinds: [String: (Int, String)] = [:], checked = 0
try? FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
/// 名前の部分（メインメニューの項目は「キー,名前」なので、「,」から始まる名前はキーに見える。原版も同じ）
func menuName(_ n: Int) -> String { let t = text(n); return t.hasPrefix(",") ? "x" + t : t }
func text(_ n: Int) -> String { (0..<r.next(n) + 1).map { _ in odd[r.next(odd.count)] }.joined() }
let skipSections = ["MRU", "Keys", "Grep", "Folders", "Cmd", "Plugin", "Other"]
/// 同じ種類の食い違いは 1 回だけ書く（数は最後に）
func ng(_ kind: String, _ detail: String) { if let (n, d) = kinds[kind] { kinds[kind] = (n + 1, d) } else { kinds[kind] = (1, detail); out("NG \(kind)：\(detail)") } }
func short(_ s: String?) -> String { s.map { String($0.debugDescription.prefix(120)) } ?? "nil" }
func family(_ key: String) -> String { key.replacingOccurrences(of: "[0-9]+", with: "N", options: .regularExpression) }
/// 本物の辞書ファイルを作って「使う,辞書の説明,パス」を返す（説明は、ない辞書だと読み込みのときに書き換わる）
func dictionary(_ n: Int) -> String {
    let u = tmp.appendingPathComponent(text(5).replacingOccurrences(of: "/", with: "_") + "\(n).khp"); try? Data([0xEF, 0xBB, 0xBF] + Data(";\(text(6))\r\nabc /// 説明\r\n".utf8)).write(to: u)
    return "\(r.next(2)),\((EditorCore.keywordHelpDictionaryAbout(u.path) ?? "").replacingOccurrences(of: ",", with: "、")),\(u.path)"
}
/// sakura.ini の節と項目
func iniKeys() -> [(String, String)] {
    _ = EditorCore.saveSettings(); let s = String(decoding: (try? Data(contentsOf: URL(fileURLWithPath: EditorCore.settingsFilePath))) ?? Data(), as: UTF8.self); var sec = "", list: [(String, String)] = []
    for l in s.split(whereSeparator: \.isNewline) { if l.hasPrefix("["), l.hasSuffix("]"), !l.contains("=") { sec = String(l.dropFirst().dropLast()) } else if let i = l.firstIndex(of: "="), !sec.isEmpty { list.append((sec, String(l[..<i]))) } }
    return list
}
func get(_ k: (String, String)) -> String? { EditorCore.commonSetting(section: k.0, key: k.1) }
func mutate(_ old: String) -> String? {
    if old.range(of: "^-?[0-9]+$", options: .regularExpression) != nil { return String([0, 1, 1, 0, 2, 3, 5, 8, 10, 16, 50, 100, 255, 1000, -1, Int(old)! ^ 1][r.next(16)]) }
    if old.range(of: "^-?[0-9]+(,-?[0-9]+)+$", options: .regularExpression) != nil { return nil }
    return r.next(6) == 0 ? "" : text(12)
}
/// 変えた値を入れる。readOnly な項目や型の違うものは入らない（それでよい）
func randomize(_ keys: [(String, String)], _ part: Int) {
    var want: [String: [String: String]] = [:]; let now = all(nil), sets = EditorCore.keywordSetNames.count	// ない番号の強調キーワードは、手で壊したファイルだけ（S363：書き出すと落ちる）。同じ理由で、強調キーワードの組の数 nKeyWordSetNum も変えない
    for k in keys where r.next(100) < part && !["id", "nKeyWordSetNum"].contains(k.1) { if let old = now[k.0 + "/" + k.1], let new = k.1.hasPrefix("nKeywordSelect") ? String(r.next(sets + 1) - 1) : mutate(old) { want[k.0, default: [:]][k.1] = new } }
    for (sec, d) in want.sorted(by: { $0.key < $1.key }) where !EditorCore.setCommonSettings(d, section: sec) { for (k, v) in d.sorted(by: { $0.key < $1.key }) { _ = EditorCore.setCommonSetting(v, section: sec, key: k) } }
}
/// 今の値を全部（sakura.ini に書いて読む。1 つずつ聞くより速い）。履歴などの節は除く
func all(_ only: String?) -> [String: String] {
    _ = EditorCore.saveSettings(); let s = String(decoding: (try? Data(contentsOf: URL(fileURLWithPath: EditorCore.settingsFilePath))) ?? Data(), as: UTF8.self); var sec = "", d: [String: String] = [:]
    for l in s.split(whereSeparator: { $0 == "\n" || $0 == "\r\n" }) { if l.hasPrefix("["), l.hasSuffix("]"), !l.contains("=") { sec = String(l.dropFirst().dropLast()) } else if let i = l.firstIndex(of: "="), !skipSections.contains(sec), only == nil || only == sec { d[sec + "/" + l[..<i]] = String(l[l.index(after: i)...]) } }
    return d
}
func compare(_ what: String, _ a: [String: String], _ b: [String: String], skip: (String) -> Bool = { _ in false }) {
    for k in Set(a.keys).union(b.keys).sorted() where !skip(k) { checked += 1; if a[k] != b[k] { ng("\(what) \(family(k))", "\(k)：\(short(a[k])) → \(short(b[k]))") } }
}
func section(_ s: String, _ keys: [(String, String)]) -> [String: String] { var d: [String: String] = [:]; for k in keys where k.0 == s { d[k.1] = get(k) ?? "" }; return d }
let strange = ["\t", "\n", "\r\n", "\r", "\u{0B}", "\u{0C}", "\u{85}", "\u{2028}", "\u{2029}", "\u{1}", "\u{7F}", "\n[Common]\nnRulerHeight=3\n", "\nbDispTabWnd=1"].filter { ProcessInfo.processInfo.environment["NEWLINE"] != nil || !$0.unicodeScalars.contains { $0 == "\r" || $0 == "\n" } }	// 改行は S361 で分かっている（NEWLINE=1 で入れる）
/// 履歴の全部（種類 → 中身）
func histories() -> [String: String] {
    var d: [String: String] = [:]; for k in 0...8 { if let kind = HistoryKind(rawValue: k) { let h = HistoryList(kind: kind); for n in 0..<h.itemCount { d["\(h.caption) \(n)"] = h.itemText(n) } } }
    for (n, t) in EditorCore.tagJumpKeywordHistory.enumerated() { d["タグジャンプ \(n)"] = t }; for (n, k) in [GrepHistory.excludeFile, .excludeFolder].enumerated() { for (m, t) in GrepCore.history(k).enumerated() { d["Grep 除外\(n) \(m)"] = t } }
    return d
}
let start = Date(); var seeds = 0
for seed in first..<(first + count) {
    if Date().timeIntervalSince(start) > limit { break }
    r = Rng(seed); seeds += 1; EditorCore.shutdown(savingSettings: false); try? FileManager.default.removeItem(atPath: EditorCore.settingsFilePath); guard EditorCore.startup() else { out("NG 起動しない 種 \(seed)"); break }
    var keys = iniKeys().filter { !skipSections.contains($0.0) }; let types = EditorCore.typeSettings.count
    if only.isEmpty || only == "ini" {
        randomize(keys, 25); let memory = Dictionary(uniqueKeysWithValues: keys.filter { _ in r.next(12) == 0 }.map { ($0.0 + "/" + $0.1, get($0)) }), before = all(nil)
        for (k, v) in memory where v != nil && before[k] != v { ng("書いた文字が設定の値と違う \(family(k))", "\(k)：\(short(v)) → \(short(before[k]))") }
        EditorCore.shutdown(savingSettings: true); guard EditorCore.startup() else { out("NG 保存した設定で起動しない 種 \(seed)"); break }
        compare("ini", before, all(nil), skip: { k in k.hasSuffix("/id") || k.hasPrefix("MainMenu/") || k.contains("/RxKey[") || ["Font/nPointSize", "Common/szLanguageDll"].contains(k) })	// メインメニュー・正規表現キーワードは途中の数や空の行をでたらめにすると別の形になる（command・type で見る）
    }
    if only.isEmpty { EditorCore.shutdown(savingSettings: false); try? FileManager.default.removeItem(atPath: EditorCore.settingsFilePath); _ = EditorCore.startup(); keys = iniKeys().filter { !skipSections.contains($0.0) } }	// でたらめにした組の名前や正規表現（同じ名前・途中の空き）を次の検査に残さない
    // タイプ別設定（読み込む先は 0 番の「基本」にしない：名前と拡張子が決まっている）
    let i = r.next(types), other = (i + 1 + r.next(types - 1)) % types, j = other == 0 ? (i == 1 ? 2 : 1) : other, a = "Types(\(i))"
    if only.isEmpty || ["type", "parts"].contains(only) {
        for n in 0..<r.next(12) { _ = EditorCore.setCommonSetting("\(r.next(20) + 1),/\(text(6).replacingOccurrences(of: "/", with: "_"))/k", section: a, key: String(format: "RxKey[%03d]", n)) }
        for n in 0..<r.next(6) { _ = EditorCore.setCommonSetting(dictionary(n), section: a, key: String(format: "KDct[%02d]", n)) }
        randomize(keys.filter { $0.0 == a }, 30); keys = iniKeys().filter { !skipSections.contains($0.0) }
    }
    if only.isEmpty || only == "type" {
        let p = tmp.appendingPathComponent("t.ini").path, before = section(a, keys), ex = EditorCore.exportTypeSetting(i, path: p)
        if !ex.succeeded { ng("type 書き出し", ex.message) } else {
            let im = EditorCore.importTypeSetting(p, index: j, addNew: r.next(2) == 0, colorType: -1, colorFile: "")
            if !im.succeeded { ng("type 読み込み", im.message) } else { let b = "Types(\(im.index))", names = Set(iniKeys().filter { $0.0 == b }.map(\.1)).union(before.keys); var x = before; var end = false; for n in 0..<100 { let k = String(format: "RxKey[%03d]", n); if end { x[k] = nil } else if x[k] ?? "" == "" { end = true; x[k] = nil } }
                compare("type", x.filter { !$0.value.isEmpty }, section(b, names.map { (b, $0) }).filter { !$0.value.isEmpty }, skip: { ["id", "nInts"].contains($0) || i == 0 && ["szTypeName", "szTypeExts"].contains($0) }) }	// 「基本」の名前と拡張子は変えられない
        }
    }
    if only.isEmpty || only == "parts" {
        for (kind, ext) in [(EditorTypeSettingFile.colors, "col"), (.regexKeywords, "rkw"), (.keywordHelp, "txt")] {
            let p = tmp.appendingPathComponent("p.\(ext)").path, ex = EditorCore.exportTypeSettingFile(kind, typeIndex: i, pending: [:], path: p); if !ex.succeeded { ng("\(ext) 書き出し", ex.message); continue }
            let im = EditorCore.importTypeSettingFile(kind, typeIndex: j, pending: [:], path: p); if !im.succeeded { ng("\(ext) 読み込み", im.message); continue }
            var a2: [String: String] = [:], b2 = im.values; for k in b2.keys { a2[k] = EditorCore.commonSetting(section: a, key: k) ?? "" }
            if kind == .regexKeywords { var end = false; for n in 0..<100 { let k = String(format: "RxKey[%03d]", n); if end { a2[k] = "" } else if a2[k] ?? "" == "" { end = true } }; for n in 0..<100 where b2[String(format: "RxKey[%03d]", n)] ?? "" == "" { for m in n..<100 { let k = String(format: "RxKey[%03d]", m); if a2[k] ?? "" == "" { b2[k] = a2[k] } }; break } }	// 空の行より後ろは前の一覧の残り（画面には出ない）
            if ProcessInfo.processInfo.environment["SHOW"] != nil, a2 != b2 { out("---- \(ext) 種 \(seed) \(a) → Types(\(j))"); out(String(decoding: (try? Data(contentsOf: URL(fileURLWithPath: p))) ?? Data(), as: UTF8.self)); for k in b2.keys.sorted() where a2[k] != b2[k] { out("  \(k)：\(short(a2[k])) ｜ \(short(b2[k]))") } }
            compare(ext, a2, b2)
        }
    }
    if only.isEmpty || only == "keyword", let e = EditorKeywordSetEditor() {
        let s = r.next(e.setCount), t = (s + 1) % e.setCount, p = tmp.appendingPathComponent("k.kwd").path
        for n in stride(from: e.keywords(ofSet: s).count - 1, through: 0, by: -1) where r.next(2) == 0 { e.deleteKeyword(Int(truncating: e.keywordIndices(ofSet: s)[n]), ofSet: s) }
        for _ in 0..<r.next(60) { _ = e.addKeyword(text(5), toSet: s) }
        e.setCaseSensitive(r.next(2) == 0, ofSet: s); var m: NSString?
        if !e.exportFile(set: s, path: p, message: &m) { ng("kwd 書き出し", m as String? ?? "") } else {
            for n in stride(from: e.keywords(ofSet: t).count - 1, through: 0, by: -1) { e.deleteKeyword(Int(truncating: e.keywordIndices(ofSet: t)[n]), ofSet: t) }
            if !e.importFile(toSet: t, path: p, message: &m) { ng("kwd 読み込み", m as String? ?? "") }
            let x = Set(e.keywords(ofSet: s)), y = Set(e.keywords(ofSet: t)); checked += x.count
            for w in x.subtracting(y) where !w.hasPrefix("//") { ng("kwd なくなる（\(w.hasPrefix("//") ? "// で始まる" : w != w.trimmingCharacters(in: .whitespaces) ? "前後に空白" : "ほか")）", short(w)) }; for w in y.subtracting(x) { ng("kwd 増える", short(w)) }
            if e.isCaseSensitive(s) != e.isCaseSensitive(t) { ng("kwd 大文字小文字の区別", "\(e.isCaseSensitive(s)) → \(e.isCaseSensitive(t))") }
        }
    }
    if only.isEmpty || only == "command", let c = EditorCommandSettingsEditor(), let d = EditorCommandSettingsEditor() {
        let codes = (0..<c.functionCategories.count).flatMap { c.functionCodes(inCategory: $0).map { Int(truncating: $0) } }.filter { $0 > 0 }; var m: NSString?
        for _ in 0..<80 { c.setFunction(r.next(4) == 0 ? 0 : codes[r.next(codes.count)], ofKey: r.next(c.keyCount), modifiers: r.next(8)) }
        let pk = tmp.appendingPathComponent("k.key").path
        if !c.exportKeyBind(path: pk, message: &m) { ng("key 書き出し", m as String? ?? "") } else if !d.importKeyBind(path: pk, message: &m) { ng("key 読み込み", m as String? ?? "") } else {
            for k in 0..<c.keyCount { for f in 0..<8 { checked += 1; if c.function(ofKey: k, modifiers: f) != d.function(ofKey: k, modifiers: f) { ng("key 割り当て", "\(c.name(ofKey: k)) \(f)：\(c.function(ofKey: k, modifiers: f)) → \(d.function(ofKey: k, modifiers: f))") } } }
        }
        for menu in 0..<c.customMenuCount where r.next(3) == 0 { c.setName(text(8), ofCustomMenu: menu); c.setCustomMenu(menu, isSubmenu: r.next(2) == 0); let n = r.next(c.maxCustomMenuItems + 1)
            c.setCustomMenu(menu, codes: (0..<n).map { _ in NSNumber(value: r.next(6) == 0 ? 0 : codes[r.next(codes.count)]) }, accessKeys: (0..<n).map { _ in r.next(2) == 0 ? "" : ["A", "Z", "9", ",", "=", "\"", ";", "/", "\\", "&", "%", "ア"][r.next(12)] }) }
        let pm = tmp.appendingPathComponent("m.mnu").path
        if !c.exportCustomMenu(path: pm, message: &m) { ng("mnu 書き出し", m as String? ?? "") } else if !d.importCustomMenu(path: pm, message: &m) { ng("mnu 読み込み", m as String? ?? "") } else {
            for k in 0..<c.customMenuCount { checked += 1
                if c.name(ofCustomMenu: k) != d.name(ofCustomMenu: k) { ng("mnu 名前", "\(k)：\(short(c.name(ofCustomMenu: k))) → \(short(d.name(ofCustomMenu: k)))") }
                if c.customMenuIsSubmenu(k) != d.customMenuIsSubmenu(k) { ng("mnu サブメニュー", "\(k)") }
                if c.codes(ofCustomMenu: k) != d.codes(ofCustomMenu: k) { ng("mnu 機能", "\(k)：\(c.codes(ofCustomMenu: k).count) 個 → \(d.codes(ofCustomMenu: k).count) 個") }
                if c.accessKeys(ofCustomMenu: k) != d.accessKeys(ofCustomMenu: k) { let q = zip(c.accessKeys(ofCustomMenu: k), d.accessKeys(ofCustomMenu: k)).first { $0 != $1 }; ng("mnu アクセスキー \(q?.0 ?? "")", "\(k)：\(short(q?.0)) → \(short(q?.1))") }
            }
        }
        var tree: [EditorMainMenuEntry] = []
        for _ in 0..<r.next(8) + 1 { let node = EditorMainMenuEntry(level: 0, isNode: true, code: 0, name: menuName(6), accessKey: r.next(2) == 0 ? "" : "F"); tree.append(node); var level = 1
            for _ in 0..<r.next(14) { if r.next(5) == 0, level < 4 { tree.append(EditorMainMenuEntry(level: level, isNode: true, code: 0, name: menuName(6), accessKey: "")); level += 1; tree.append(EditorMainMenuEntry(level: level, isNode: false, code: codes[r.next(codes.count)], name: r.next(2) == 0 ? "" : menuName(8), accessKey: ""))
                } else { tree.append(EditorMainMenuEntry(level: level, isNode: false, code: r.next(6) == 0 ? 0 : codes[r.next(codes.count)], name: r.next(2) == 0 ? "" : menuName(8), accessKey: r.next(2) == 0 ? "" : ["A", "=", "\"", ",", "&"][r.next(5)])); if r.next(6) == 0, level > 1 { level -= 1 } } } }
        _ = c.setMainMenu(tree, keyParentheses: r.next(2) == 0); let mm = tmp.appendingPathComponent("mm.ini").path
        func line(_ e: EditorMainMenuEntry) -> String { "\(e.level)|\(e.isNode)|\(e.code)|\(e.name)|\(e.accessKey)" }
        if !c.exportMainMenu(path: mm, message: &m) { ng("mainmenu 書き出し", m as String? ?? "") } else if !d.importMainMenu(path: mm, message: &m) { ng("mainmenu 読み込み", m as String? ?? "") } else {
            let x = c.mainMenuEntries.map(line), y = d.mainMenuEntries.map(line); checked += x.count
            if x.count != y.count { ng("mainmenu 数", "\(x.count) → \(y.count)") }; for (p, q) in zip(x, y) where p != q { ng("mainmenu 項目", "\(short(p)) → \(short(q))"); break }
            if c.mainMenuKeyParentheses != d.mainMenuKeyParentheses { ng("mainmenu （）", "\(c.mainMenuKeyParentheses) → \(d.mainMenuKeyParentheses)") }
        }
    }
    if only.isEmpty || only == "history" {
        func t() -> String { var x = text(6); if r.next(3) == 0 { x += strange[r.next(strange.count)] + text(4) }; return x }
        for _ in 0..<8 { EditorCore.addSearchKey(t()); EditorCore.addTagJumpKeyword(t()); for k in [GrepHistory.file, .folder, .excludeFile, .excludeFolder] { GrepCore.addHistory(t(), kind: k) }; for k in [HistoryKind.replaceKey, .searchKey, .command, .currentDir] { _ = HistoryList(kind: k).appendItem(t()) } }
        let before = histories(), other = all(nil); EditorCore.shutdown(savingSettings: true); guard EditorCore.startup() else { out("NG 履歴を保存した設定で起動しない 種 \(seed)"); break }
        let after = histories(); compare("history", before, after); compare("history でほかの設定が変わる", other, all(nil), skip: { $0.hasSuffix("/id") || $0 == "Font/nPointSize" })
        if ProcessInfo.processInfo.environment["SHOW"] != nil { for k in before.keys.sorted() where before[k] != after[k] { out("  \(k)：\(short(before[k])) ｜ \(short(after[k]))") } }
    }
    if only.isEmpty || only == "tree" {
        let items = (0..<r.next(20) + 1).map { _ -> FileTreeItem in let f = FileTreeItem(); f.type = [.grep, .file, .folder][r.next(3)]; f.path = "/" + text(8); f.label = text(8); f.depth = r.next(3); f.file = text(6); f.ignoreHidden = r.next(2) == 0; f.ignoreReadOnly = r.next(2) == 0; f.ignoreSystem = r.next(2) == 0; return f }
        func line(_ f: FileTreeItem) -> String { f.type == .grep ? "grep|\(f.depth)|\(f.path)|\(f.label)|\(f.file)|\(f.ignoreHidden)|\(f.ignoreReadOnly)|\(f.ignoreSystem)" : f.type == .file ? "file|\(f.depth)|\(f.path)|\(f.label)" : "folder|\(f.depth)|\(f.label)" }
        let p = tmp.appendingPathComponent("tree.ini").path, m = FileTreeCore.exportItems(items, path: p)
        if !m.isEmpty { ng("tree 書き出し", m) } else if let back = FileTreeCore.importItems(path: p) { checked += items.count
            if back.count != items.count { ng("tree 数", "\(items.count) → \(back.count)") }; for (a, b) in zip(items, back) where line(a) != line(b) { ng("tree 項目", "\(short(line(a))) → \(short(line(b)))"); break }
        } else { ng("tree 読み込み", p) }
    }
}
for (k, v) in kinds.sorted(by: { $0.key < $1.key }) where v.0 > 1 { out("  \(k)：\(v.0) 回") }
out("種 \(first)〜 \(seeds) 個、比べた値 \(checked)、食い違いの種類 \(kinds.count)、\(Int(Date().timeIntervalSince(start))) 秒")
finishHost()
