// typeorder：「タイプ別設定一覧」の追加・複写・削除・上へ・下へ・初期化・書き出し→読み込みをでたらめに行い、
// 1 手ごとに「ほかのタイプの中身（sakura.ini の [Types(N)] の全部の項目）が変わっていない・順番が合う」「開いている文書のタイプが別のものになっていない」を調べる（第 9 次全面測試）
// 使い方：typeorder [最初の種＝1] [数＝100000] [秒の上限＝50]
import AppKit
import EditorBridge
struct Rng { var s: UInt64; mutating func next(_ n: Int) -> Int { s ^= s << 13; s ^= s >> 7; s ^= s << 17; return Int(s % UInt64(max(1, n))) }; init(_ k: Int) { s = UInt64(k) &* 0x9E3779B97F4A7C15 | 1; for _ in 0..<8 { _ = next(2) } } }
startHost(); LaunchOptions.registerDefaults(); LastWindowCheck.terminate = { }
_ = SakuraDocumentController(); L10n.language = "ja"; EditorCore.uiLanguage = L10n.coreLanguage
let a = CommandLine.arguments.dropFirst(), first = Int(a.first ?? "") ?? 1, count = Int(a.dropFirst().first ?? "") ?? 100000, limit = Double(a.dropFirst(2).first ?? "") ?? 50
var r = Rng(1), messages: [String] = []
CommonSettingsPages.confirm = { _ in true }; CommonSettingsPages.inform = { messages.append($0) }; TypeSettingsPages.showMessage = { messages.append($0) }
let folder = FileManager.default.temporaryDirectory.appendingPathComponent("probe9-order-\(getpid())"); try! FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
let file = folder.appendingPathComponent("t.ini").path; var addNew = true
TypeSettingsPages.chooseExportFile = { _, _, _ in file }; TypeSettingsPages.chooseImportFile = { _, _ in FileManager.default.fileExists(atPath: file) ? file : nil }
TypeSettingsPages.runTypeAscertainDialog = { d, _ in d.page.setChecked(idc(addNew ? "RADIO_TYPE_ADD" : "RADIO_TYPE_TO"), true); d.page.setChecked(idc(addNew ? "RADIO_TYPE_TO" : "RADIO_TYPE_ADD"), false); d.ok(); return d.choice != nil }
/// sakura.ini の [Types(N)] の中身（番号のない形）
func types() -> [[String: String]] {
    EditorCore.saveSettings(); let data = try! Data(contentsOf: URL(fileURLWithPath: EditorCore.settingsFilePath)), text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .utf16)!
    var d: [Int: [String: String]] = [:], now = -1
    for l in text.components(separatedBy: .newlines) { if l.hasPrefix("[") { now = l.hasPrefix("[Types(") ? Int(l.dropFirst(7).prefix { $0.isNumber }) ?? -1 : -1; if now >= 0 { d[now] = [:] } } else if now >= 0, let i = l.firstIndex(of: "=") { let k = String(l[..<i]); var v = String(l[l.index(after: i)...]); if k == "nInts", let c = v.firstIndex(of: ",") { v = String(v[v.index(after: c)...]) }; d[now]![k] = v } }
    return (0..<EditorCore.typeSettings.count).map { d[$0] ?? [:] }
}
func name(_ t: [String: String]) -> String { t["szTypeName"] ?? "?" }
func diff(_ x: [String: String], _ y: [String: String]) -> [String] { Set(x.keys).union(y.keys).filter { x[$0] != y[$0] }.sorted() }
let texts = ["a.cpp": "int a;\n", "b.html": "<p>\n", "c.txt": "abc\n", "d.py": "x = 1\n"]; var docs: [SakuraDocument] = []
for (n, t) in texts.sorted(by: { $0.key < $1.key }) { let u = folder.appendingPathComponent(n); try! Data(t.utf8).write(to: u); let d = try! NSDocumentController.shared.makeDocument(withContentsOf: u, ofType: "public.plain-text") as! SakuraDocument; NSDocumentController.shared.addDocument(d); d.makeWindowControllers(); docs.append(d) }
let start = Date(); var seeds = 0, ops = 0, bad: [String: (Int, String)] = [:], kinds: [String: Int] = [:]
func ng(_ k: String, _ s: String) { bad[k] = ((bad[k]?.0 ?? 0) + 1, bad[k]?.1 ?? s) }
for seed in first..<(first + count) {
    if Date().timeIntervalSince(start) > limit { break }
    autoreleasepool {
        r = Rng(seed); seeds += 1; let d = TypeListDialog(selectedIndex: 0, enableTempChange: true)!, l = d.page.list("IDC_LIST_TYPES")!; var before = types(), log: [String] = []
        for _ in 0..<r.next(6) + 3 {
            // ときどき、タイプに印を付ける（説明・行コメント）
            if r.next(3) == 0 { let n = r.next(before.count); _ = EditorCore.setCommonSettings(["szTypeExts": "x\(r.next(100000))", "szLineComment": "c\(r.next(1000))"], section: "Types(\(n))"); before = types(); d.reload(select: 0) }
            let docType = docs.map { EditorCore.typeSettings.indices.contains($0.editor.typeIndex) ? EditorCore.typeSettings[$0.editor.typeIndex].name : "番号 \($0.editor.typeIndex)" }
            let n = r.next(before.count); l.select(n); d.enable(); let id = ["BUTTON_ADD_TYPE", "BUTTON_COPY_TYPE", "BUTTON_DEL_TYPE", "BUTTON_UP_TYPE", "BUTTON_DOWN_TYPE", "BUTTON_UP_TYPE", "BUTTON_DOWN_TYPE", "BUTTON_INITIALIZE", "BUTTON_EXPORT", "BUTTON_IMPORT"][r.next(10)]; addNew = r.next(2) == 0
            guard d.page.isEnabled(idc(id)) else { continue }
            messages = []; ops += 1; kinds[id, default: 0] += 1; d.button(idc(id)); let after = types(), sel = l.selectedRow, what = "\(id) \(n)「\(name(before[n]))」"; log.append(what); func say(_ s: String) -> String { "種 \(seed) \(what)：\(s)　\(log.suffix(4))\(messages)" }
            var expect = before
            switch id {
            case "BUTTON_DEL_TYPE": expect.remove(at: n)
            case "BUTTON_UP_TYPE": expect.swapAt(n, n - 1); if sel != n - 1 { ng("上へ：選んでいる行", say("\(sel)")) }
            case "BUTTON_DOWN_TYPE": expect.swapAt(n, n + 1); if sel != n + 1 { ng("下へ：選んでいる行", say("\(sel)")) }
            case "BUTTON_ADD_TYPE", "BUTTON_COPY_TYPE": if after.count == before.count + 1 { let at = sel; if id == "BUTTON_COPY_TYPE" { let x = diff(before[n], after[at]).filter { !["szTypeName", "szTypeExts", "id", "nTypeId"].contains($0) }; if !x.isEmpty { ng("複写：中身が違う", say("\(x.prefix(4).map { "\($0) \(before[n][$0] ?? "なし")→\(after[at][$0] ?? "なし")" })")) } }; expect.insert(after[at], at: at) } else if before.count < EditorCore.maxTypeSettings { ng("増えない", say("\(after.count)")) }
            case "BUTTON_INITIALIZE": expect[n] = after[n]
            case "BUTTON_IMPORT": if after.count == before.count + 1 { expect.insert(after[sel], at: sel) } else { expect[n] = after[n] }
            default: break
            }
            if expect.count != after.count { ng("\(id)：数", say("\(expect.count) のはずが \(after.count)")) } else { for i in after.indices { let x = diff(expect[i], after[i]); if !x.isEmpty { ng("\(id)：ほかのタイプが変わった \(x[0].replacingOccurrences(of: "[0-9]+", with: "N", options: .regularExpression))", say("\(i)「\(name(after[i]))」\(x.count) 項目 \(x.prefix(3).map { "\($0) \(expect[i][$0] ?? "なし")→\(after[i][$0] ?? "なし")" })")) } } }
            // 開いている文書のタイプ：動かしただけなら同じ名前のまま
            for (k, doc) in docs.enumerated() { let t = doc.editor.typeIndex; let now = EditorCore.typeSettings.indices.contains(t) ? EditorCore.typeSettings[t].name : "番号 \(t)"; if ["BUTTON_UP_TYPE", "BUTTON_DOWN_TYPE", "BUTTON_ADD_TYPE", "BUTTON_COPY_TYPE", "BUTTON_EXPORT"].contains(id), now != docType[k] { ng("\(id)：文書のタイプが変わった", say("\(doc.fileURL!.lastPathComponent) \(docType[k])→\(now)")) } else if !EditorCore.typeSettings.indices.contains(t) { ng("\(id)：文書のタイプがない番号", say("\(doc.fileURL!.lastPathComponent) \(now)")) } }
            before = after
        }
        if seed % 4 == 0 { EditorCore.shutdown(savingSettings: true); guard EditorCore.startup() else { ng("起動しない", "種 \(seed)"); return }; let after = types(); func page(_ i: Int) -> String { let c = TypeSettingsWindowController(typeIndex: i, page: 0)!, n = c.pageIndex(named: "正規表現キーワード")!; c.showPage(n); let p = c.page(n); let s = p.definition.controls.compactMap { p.list($0.id) }.first!.rows.map { $0.joined(separator: "｜") }.joined(separator: " / "); c.cancel(nil); return s }; if after.count != before.count { ng("再起動：数", "種 \(seed) \(before.count)→\(after.count)") } else { for i in after.indices { let x = diff(before[i], after[i]); if !x.isEmpty { if x[0].hasPrefix("RxKey") { ng("RxKey の中身", "種 \(seed) \(i) 前 \(before[i].filter { $0.key.hasPrefix("RxKey") }.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value.prefix(20))" })　後 \(after[i].filter { $0.key.hasPrefix("RxKey") }.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value.prefix(20))" })　画面の一覧「\(page(i))」　操作 \(log)") }; ng("再起動：変わった \(x[0].replacingOccurrences(of: "[0-9]+", with: "N", options: .regularExpression))", "種 \(seed) \(i)「\(name(after[i]))」\(x.prefix(3).map { "\($0) \(before[i][$0] ?? "なし")→\(after[i][$0] ?? "なし")" })") } } } }
        // 増えすぎないように（最大 60）
        while EditorCore.typeSettings.count > 40 { _ = EditorCore.deleteTypeSetting(EditorCore.typeSettings.count - 1) }
    }
}
for (k, v) in bad.sorted(by: { $0.key < $1.key }) { out("NG \(k)　\(v.0) 回：\(v.1)") }
out("種 \(first)〜 \(seeds) 個、操作 \(ops) 回 \(kinds.sorted { $0.key < $1.key }.map { "\($0.key.replacingOccurrences(of: "BUTTON_", with: "")) \($0.value)" })、NG \(bad.count) 種類、\(Int(Date().timeIntervalSince(start))) 秒"); finishHost()
