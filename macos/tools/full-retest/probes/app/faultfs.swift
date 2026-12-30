// faultfs：保存・設定の保存・エクスポート・Grep置換・ファイルを開くとき、k 番目のファイル操作（open・write・rename…）が失敗したらどうなるか。
// 使い方：[OUTSIDE=1] faultfs <名前|all> [最初の k] [最後の k]。名前：save・saveas・over・backup・load・export-type・export-color・export-regex・export-help・export-keyword・
//          export-key・export-mainmenu・export-custmenu・keymacro・putfile・putfile-sel・grep・grep-backup・settings
// 見ること：① 途中で App が終わらない ② 「できた」と言ったら中身は新しいものが全部 ③ 「できなかった」なら元の中身が全部残っている（または写しがある）・文書は「変更あり」のまま
//          ④ もう一度やるとできる ⑤ いらない一時ファイルが残らない
import AppKit
import EditorBridge
@_silgen_name("fault_root") func fault_root(_ t: UnsafePointer<CChar>)
@_silgen_name("fault_arm") func fault_arm(_ k: Int32, _ e: Int32, _ keep: Int32)
@_silgen_name("fault_short") func fault_short(_ k: Int32)
@_silgen_name("fault_disarm") func fault_disarm() -> Int32
@_silgen_name("fault_io") func fault_io() -> Int32
@_silgen_name("fault_failed") func fault_failed() -> Int32
@_silgen_name("fault_name") func fault_name(_ k: Int32) -> UnsafePointer<CChar>
startHost(); LaunchOptions.registerDefaults(); EditorTextView.selectImeTarget = { _ in }; EditorTextView.caretBlinks = { _ in false }; LastWindowCheck.terminate = { }
_ = SakuraDocumentController()
let a = CommandLine.arguments, what = a.count > 1 ? a[1] : "all", from = Int32(a.count > 2 ? a[2] : "1")!, to = Int32(a.count > 3 ? a[3] : "100000")!
let F = FileManager.default, dir = F.temporaryDirectory.appendingPathComponent("faultfs-\(getpid())"); try! F.createDirectory(at: dir, withIntermediateDirectories: true); fault_root("faultfs-\(getpid())")
// OUTSIDE=1：保存前の写しを置くフォルダーは失敗しない所に置く（ユーザーのファイルのあるディスクだけがおかしいとき。USB メモリー・ネットワークなど）
let outside = ProcessInfo.processInfo.environment["OUTSIDE"] == "1"
SaveProtection.folder = outside ? F.temporaryDirectory.appendingPathComponent("faultsp-\(getpid())") : dir.appendingPathComponent("SaveProtection")
var messages: [String] = []; EditorTextView.messageHandler = { messages.append($0 ?? "beep") }
final class Handler: NSObject, BackupHandler {
    func confirm(title: String, message: String, withCancel: Bool) -> BackupAnswer { messages.append("確認：" + message); return .yes }
    func showError(title: String, message: String) { messages.append("失敗：" + title + message) }
    func moveToTrash(_ path: String) -> Bool { false }
}
SakuraDocument.backupHandler = { Handler() }
/// 失敗のさせ方（番号・errno・後ろも全部か）
let ways: [(String, Int32, Int32)] = [("EIO 1 回", EIO, 0), ("EPERM 1 回", EPERM, 0), ("ENOSPC 1 回", ENOSPC, 0), ("EIO ずっと", EIO, 1), ("ENOSPC 書くものずっと", ENOSPC, 2)]
struct Result { var ok: Bool; var note = "" }
func fault_disarmAll() { _ = fault_disarm() }
var tries = 0, kinds: [String: Int] = [:]
/// 1 つの操作を、k と失敗のさせ方を変えてくり返す。prepare：はじめの状態を作る、act：操作（できたと言ったか）、check：そのあとの状態（だめなら理由）
func scenario(_ name: String, prepare: () -> Void, act: () -> Result, check: (Result) -> String?) {
    guard what == "all" || what == name else { return }
    autoreleasepool { prepare(); spin(0.01); messages = []; fault_arm(0, 0, 0); let r = act(); let n = fault_disarm(); if let bad = check(r) { out("NG \(name) 失敗させないとき：\(bad)") }; out("\(name)：ファイル操作 \(n) 回、できた=\(r.ok)、読み書き \(fault_io())") }
    prepare(); fault_arm(0, 0, 0); _ = act(); let total = fault_disarm(); _ = check(Result(ok: true)); let t0 = Date()
    let list = (1...max(1, total)).map { String(cString: fault_name($0)) }
    for (way, error, keep) in ways { for k in max(1, from)...max(max(1, from), min(to, total)) { autoreleasepool {
        prepare(); messages = []; fault_arm(k, error, keep); let r = act(); _ = fault_disarm(); let hit = fault_failed(), at = String(cString: fault_name(k)); tries += 1
        if hit > 0, let bad = check(r) { let call = at.split(separator: " ").first.map(String.init) ?? "?"; kinds["\(name)｜\(way)｜\(call)｜\(bad.prefix(60))", default: 0] += 1; out("NG \(name) k=\(k)/\(total) \(way) 「\(at)」：\(bad) できた=\(r.ok) \(r.note) 知らせ=\(messages.prefix(2).map { String($0.prefix(70)).replacingOccurrences(of: "\n", with: " ") })") }
        else if hit == 0 { _ = check(r) }
    } } }
    // 読み書きが半分だけのとき（失敗ではない）
    prepare(); fault_short(1 << 20); _ = act(); let io = fault_io(); _ = fault_disarm(); _ = check(Result(ok: true))
    if io > 0 { for k in 1...io { autoreleasepool { prepare(); messages = []; fault_short(k); let r = act(); _ = fault_disarm(); tries += 1; if !r.ok { out("NG \(name) 半分だけの読み書き \(k)/\(io)：できなかった \(r.note)") }; if let bad = check(r) { out("NG \(name) 半分だけの読み書き \(k)/\(io)：\(bad)") } } } }
    out("\(name)：\(tries) 通り（操作の種類：\(Dictionary(grouping: list.map { $0.split(separator: " ").first.map(String.init) ?? "?" }) { $0 }.map { "\($0.key)×\($0.value.count)" }.sorted().joined(separator: "・"))）\(String(format: "%.0f", -t0.timeIntervalSinceNow)) 秒"); tries = 0
}
func bytes(_ u: URL) -> Data? { try? Data(contentsOf: u) }
func open(_ u: URL) -> SakuraDocument? { do { let d = try NSDocumentController.shared.makeDocument(withContentsOf: u, ofType: "public.plain-text") as! SakuraDocument; NSDocumentController.shared.addDocument(d); return d } catch { return nil } }
let old = Data((0..<3000).map { "old line \($0) あいう\r\n" }.joined().utf8), other = Data((0..<2500).map { "other \($0) かきく\r\n" }.joined().utf8); var new = Data()
let file = dir.appendingPathComponent("a.txt"), second = dir.appendingPathComponent("b.txt")
var doc: SakuraDocument!
func fresh() { doc?.close(); doc = nil; SaveProtection.damaged = []; for x in (try? F.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? [] { try? F.removeItem(at: x) }; try! old.write(to: file) }
func text() -> Data { Data(doc.editor.text(in: EditorRange(from: EditorPosition(line: 0, column: 0), to: doc.editor.endPosition)).utf8) }
/// 開いて 4 文字打つ（カーソルは前に閉じたときの所に戻るので、打つ所は毎回少しずつ後ろになる）
func opened() { fresh(); doc = open(file)!; doc.makeWindowControllers(); doc.editorWindowController!.textView.insertText("NEW ", replacementRange: NSRange(location: NSNotFound, length: 0)); new = text() }
func save(_ url: URL, _ op: NSDocument.SaveOperationType) -> Result {
    var done = false, e: Error?; doc.save(to: url, ofType: "public.plain-text", for: op) { e = $0; done = true }
    let end = Date().addingTimeInterval(20); while !done, Date() < end { spin(0.002) }
    return Result(ok: done && e == nil, note: done ? (e.map { ($0 as NSError).localizedRecoverySuggestion ?? "" } ?? "") : "終わらない")
}
/// 保存のあとの状態。was：元の中身（なかったら nil）
func saved(_ r: Result, _ url: URL, was: Data?) -> String? {
    var bad: String?; let now = bytes(url), copies = ((try? F.contentsOfDirectory(at: SaveProtection.folder, includingPropertiesForKeys: nil)) ?? [])
    if r.note == "終わらない" { bad = "終わらない" }
    else if r.ok { if now != new { bad = "できたと言ったが中身が違う（\(now?.count ?? -1) バイト）" } else if doc.isDocumentEdited { bad = "できたのに「変更あり」" } }
    else if !doc.isDocumentEdited { bad = "できなかったのに「変更なし」" }
    else if now != was, now != new { if was != nil, !copies.contains(where: { bytes($0) == was }) { bad = "元の中身がなくなった（\(now?.count ?? -1) バイト）" } else if was == nil, (now?.count ?? 0) > 0 { bad = nil } }
    // もう一度（失敗させない）
    if bad == nil { let again = save(url, url == file ? .saveOperation : .saveAsOperation); if !again.ok { bad = "もう一度保存してもできない" } else if bytes(url) != new { bad = "もう一度保存したが中身が違う" } }
    let left = ((try? F.contentsOfDirectory(atPath: SaveProtection.folder.path)) ?? []), names = ((try? F.contentsOfDirectory(atPath: dir.path)) ?? []).filter { !["a.txt", "b.txt", "SaveProtection", "a.bak", "b.bak"].contains($0) }
    if bad == nil, !left.isEmpty { bad = "写しが残った \(left.count)" }; if bad == nil, !names.isEmpty { bad = "一時ファイルが残った \(names)" }
    return bad
}
scenario("save", prepare: opened, act: { save(file, .saveOperation) }, check: { saved($0, file, was: old) })
scenario("saveas", prepare: opened, act: { save(second, .saveAsOperation) }, check: { saved($0, second, was: nil) })
scenario("over", prepare: { opened(); try! other.write(to: second) }, act: { save(second, .saveAsOperation) }, check: { saved($0, second, was: other) })
if what == "all" || what == "backup" {
    EditorCore.setCommonSetting("1", section: "Common", key: "bBackUp"); EditorCore.setCommonSetting("0", section: "Common", key: "bBackUpDialog"); EditorCore.setCommonSetting("1", section: "Common", key: "nBackUpType")
    scenario("backup", prepare: opened, act: { save(file, .saveOperation) }, check: { r in
        if r.ok, !messages.contains(where: { $0.contains("失敗") }), !((try? F.contentsOfDirectory(atPath: dir.path)) ?? []).contains(where: { bytes(dir.appendingPathComponent($0)) == old }) { return "バックアップがないのに知らせもない" }
        return saved(r, file, was: old) })
    EditorCore.setCommonSetting("0", section: "Common", key: "bBackUp")
}
scenario("load", prepare: { fresh() }, act: { doc = open(file); return Result(ok: doc != nil) }, check: { r in
    guard r.ok else { return nil }; let t = text(); return t == old ? nil : "開けたと言ったが中身が違う（\(t.count)／\(old.count) バイト）" })
// 書き出し：成功したと言ったのに、失敗させないときのファイルと違ったらだめ（前からあるファイルに書く）
var whole: [String: Data] = [:]
func export(_ name: String, _ write: @escaping (String) -> (Bool, String)) {
    scenario(name, prepare: { try? F.removeItem(at: second); try! other.write(to: second) }, act: { let r = write(second.path); return Result(ok: r.0, note: r.1) }, check: { r in
        let now = bytes(second); if whole[name] == nil { whole[name] = now }
        if !r.ok { return r.note.isEmpty && messages.isEmpty ? "できなかったのに何も言わない" : nil }
        return now == whole[name] ? nil : "できたと言ったが中身が違う（\(now?.count ?? -1)／\(whole[name]!.count) バイト）" })
}
export("export-type") { let r = EditorCore.exportTypeSetting(1, path: $0); return (r.succeeded, r.message) }
export("export-color") { let r = EditorCore.exportTypeSettingFile(.colors, typeIndex: 1, pending: [:], path: $0); return (r.succeeded, r.message) }
export("export-regex") { let r = EditorCore.exportTypeSettingFile(.regexKeywords, typeIndex: 1, pending: [:], path: $0); return (r.succeeded, r.message) }
export("export-help") { let r = EditorCore.exportTypeSettingFile(.keywordHelp, typeIndex: 1, pending: [:], path: $0); return (r.succeeded, r.message) }
func said(_ f: (String, AutoreleasingUnsafeMutablePointer<NSString?>?) -> Bool, _ path: String) -> (Bool, String) { var m: NSString?; let ok = f(path, &m); return (ok, (m as String?) ?? "") }
if let k = EditorKeywordSetEditor() { export("export-keyword") { p in said({ k.exportFile(set: 0, path: $0, message: $1) }, p) } }
if let c = EditorCommandSettingsEditor() {
    export("export-key") { p in said({ c.exportKeyBind(path: $0, message: $1) }, p) }; export("export-mainmenu") { p in said({ c.exportMainMenu(path: $0, message: $1) }, p) }
    export("export-custmenu") { p in said({ c.exportCustomMenu(path: $0, message: $1) }, p) }
}
export("keymacro") { (MacroCore.saveKeyMacroFile($0, calls: (0..<200).map { MacroCall(code: MacroHost.Code.insText, args: [.string("あいう\($0)")]) }), "x") }
// マクロの PutFile：全体・選択した所
if what == "all" || what.hasPrefix("putfile") {
    doc = nil; opened()
    for (name, part) in [("putfile", nil), ("putfile-sel", "選択した所\r\n" + String(repeating: "あいう\r\n", count: 3000))] as [(String, String?)] { export(name) { (doc.editor.putFile(path: $0, encoding: 4, selection: part) == .success, "x") } }
}
// Grep 置換：バックアップなし・あり。だめだったときは元の中身か、置換した結果（.skrnew）か、元の写し（.skrold）のどれかが全部残っていること
for backup in [false, true] {
    let name = backup ? "grep-backup" : "grep", o = GrepOptions(); o.key = "line"; o.replacement = "LINE!"; o.files = "a.txt"; o.folders = dir.path; o.charSet = 99; o.outputStyle = 1; o.outputLineType = 1; o.replace = true; o.backup = backup; o.matchCase = true
    let want = Data(String(decoding: old, as: UTF8.self).replacingOccurrences(of: "line", with: "LINE!").utf8)
    scenario(name, prepare: { fresh() }, act: { let s = GrepSession(options: o, sources: []), r = s.run(), log = s.takeOutput(); return Result(ok: r.errorMessage.isEmpty && r.hitCount == 3000 && !["失敗", "ません", "エラー", "rror"].contains { log.contains($0) }, note: r.errorMessage + String(log.split(separator: "\r\n").filter { !$0.contains(": old line") }.joined(separator: "／").suffix(240))) }, check: { r in
        let now = bytes(file), new = bytes(URL(fileURLWithPath: file.path + ".skrnew")), kept = bytes(URL(fileURLWithPath: file.path + ".skrold"))
        if r.ok { if now != want { return "できたと言ったが中身が違う（\(now?.count ?? -1) バイト）" }; if backup, kept != old { return "できたのにバックアップがない" }; return new != nil ? ".skrnew が残った" : nil }
        if now == want { return nil }
        if now != old, new != want, kept != old { return "元の中身がなくなった（\(now?.count ?? -1) バイト）" }
        return nil })	// だめだったと言ったときの .skrnew は、わざと残している（CWriteData::WriteBack）
}
// 設定ファイル（sakura.ini）：保存のあと、前の中身か新しい中身のどちらかが全部あること
if what == "all" || what == "settings" {
    let ini = URL(fileURLWithPath: EditorCore.profileSettingsFilePath); fault_root(ini.deletingLastPathComponent().path); out("設定ファイル \(ini.path)")
    var turn = 0; _ = EditorCore.saveSettings()
    func normal(_ d: Data?) -> String { String(decoding: d ?? Data(), as: UTF8.self) }
    var before = Data()
    scenario("settings", prepare: { _ = EditorCore.saveSettings(); before = bytes(ini) ?? Data(); turn += 1; EditorCore.setCommonSetting("\(300 + turn % 200)", section: "Common", key: "nAutoBackupInterval"); EditorCore.setCommonSetting("\(turn % 90 + 5)", section: "Common", key: "nRepeatedScrollLineNum") },
        act: { Result(ok: EditorCore.saveSettings(), note: "") }, check: { r in
            let now = bytes(ini) ?? Data(), failed = r.ok ? nil : now == before
            fault_disarmAll(); guard EditorCore.saveSettings() else { return "もう一度保存してもできない" }; let after = bytes(ini) ?? Data()
            let left = ((try? F.contentsOfDirectory(atPath: ini.deletingLastPathComponent().path)) ?? []).filter { $0.hasSuffix(".tmp") }
            if now != before, now != after { return "半分だけの sakura.ini になった（\(now.count)／\(after.count) バイト）" }
            if r.ok, now != after { return "できたと言ったが前のまま" }
            if failed == false, now != after { return "できなかったのに変わった" }
            return left.isEmpty ? nil : "一時ファイルが残った \(left)" })
    fault_root("faultfs-\(getpid())")
}
doc?.close(); try? F.removeItem(at: dir); try? F.removeItem(at: SaveProtection.folder)
for (k, n) in kinds.sorted(by: { $0.key < $1.key }) { out("まとめ \(n) 件：\(k)") }
finishHost()
