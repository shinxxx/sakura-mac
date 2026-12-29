// keyorder：sakura.ini の [KeyBind] の並びが今の表と違うとき（2013-06 より前の版が保存したファイルは、マウスのホイール 4 つがなく、マウスのキーコードが 0000）に、
// キーと機能の組が変わらないかを調べる。使い方：keyorder
import AppKit
import EditorBridge
startHost(); LaunchOptions.registerDefaults()
guard EditorCore.settingsFilePath.contains("/probe8-inproc-") else { out("設定ファイルが試験用でない：動かさない \(EditorCore.settingsFilePath)"); exit(2) }
let path = EditorCore.settingsFilePath
/// 全部のキー（仮想キーコード 0〜0x10F）× 修飾 8 通りの機能
func table() -> [Int] { (0..<0x110).flatMap { k in (0..<8).map { m in EditorCore.command(forKeyCode: k, modifiers: EditorKeyModifiers(rawValue: UInt(m))) } } }
EditorCore.saveSettings(); let original = try! String(contentsOfFile: path, encoding: .utf8), base = table()
let lines = original.components(separatedBy: "\r\n"), keys = lines.filter { $0.hasPrefix("KeyBind[") }
out("マウス（もと）：ダブルクリック \(EditorCore.command(forMouseButton: 0, modifiers: [])) 右クリック \(EditorCore.command(forMouseButton: 1, modifiers: [])) ホイール上＋Ctrl \(EditorCore.command(forMouseButton: 7, modifiers: .ctrl))")
out("キーの行 \(keys.count)、機能のある組 \(base.filter { $0 != 0 }.count)")
func value(_ line: String) -> String { String(line[line.index(after: line.firstIndex(of: "=")!)...]) }
func run(_ name: String, _ values: [String]) {
    var result: [String] = [], done = false
    for l in lines { if l.hasPrefix("KeyBind[") { if !done { done = true; result += values.enumerated().map { String(format: "KeyBind[%03d]=", $0.offset) + $0.element } } } else { result.append(l) } }
    EditorCore.shutdown(savingSettings: false); try! Data(result.joined(separator: "\r\n").utf8).write(to: URL(fileURLWithPath: path)); EditorCore.startup()
    let now = table(), bad = now.indices.filter { now[$0] != base[$0] }
    let known = ["F1": 0x70, "F3": 0x72, "F5": 0x74, "C": 0x43, "S": 0x53, "V": 0x56, "Z": 0x5A, "ホイール上": 0x107, "ホイール下": 0x108]
    out("\(name)：違う組 \(bad.count)／\(base.count)"); if bad.isEmpty { return }
    for (n, k) in known.sorted(by: { $0.value < $1.value }) { for (mn, m) in [("", 0), ("Ctrl+", 2)] where now[k * 8 + m] != base[k * 8 + m] {
        func f(_ c: Int) -> String { c == 0 ? "なし" : "\(c) \(editor.name(ofFunction: c))" }
        out("    \(mn)\(n)：\(f(base[k * 8 + m])) → \(f(now[k * 8 + m]))") } }
}
let editor = EditorCommandSettingsEditor()!
run("今と同じ並び", keys.map(value))
run("2013-06 より前の並び（ホイールの 4 行がない、マウスは 0000）", keys.enumerated().filter { !(7...10).contains($0.offset) }.map { i, l in let v = value(l); return i < 7 ? "0000" + v.dropFirst(4) : v })
run("今と同じ並び、マウスのキーコードだけ 0000（2013-12 より前）", keys.enumerated().map { i, l in let v = value(l); return i < 11 ? "0000" + v.dropFirst(4) : v })
out("    マウス：ダブルクリック \(EditorCore.command(forMouseButton: 0, modifiers: [])) 右クリック \(EditorCore.command(forMouseButton: 1, modifiers: [])) ホイール上＋Ctrl \(EditorCore.command(forMouseButton: 7, modifiers: .ctrl))")
run("逆の並び", keys.reversed().map(value))
run("真ん中の 1 行がない", keys.enumerated().filter { $0.offset != 40 }.map { value($0.element) })
// 2008-05 より前の書き方（KeyBind[000] がなく、キーの名前＝機能 8 つ）
do {
    var result: [String] = []; for l in lines { if l.hasPrefix("KeyBind[") { let v = value(l).split(separator: ",", maxSplits: 9, omittingEmptySubsequences: false).map(String.init); if v.count == 10 { result.append(v[9] + "=" + v[1...8].joined(separator: ",")) } } else { result.append(l) } }
    EditorCore.shutdown(savingSettings: false); try! Data(result.joined(separator: "\r\n").utf8).write(to: URL(fileURLWithPath: path)); EditorCore.startup(); let now = table()
    out("2008-05 より前の書き方（名前＝機能）：違う組 \(now.indices.filter { now[$0] != base[$0] }.count)")
}
// 「キー割り当て」の「エクスポート」したファイル（.key）の並びを変えて「インポート」
func importKey(_ name: String, _ change: ([String]) -> [String]) {
    EditorCore.shutdown(savingSettings: false); try! Data(original.utf8).write(to: URL(fileURLWithPath: path)); EditorCore.startup()
    let e = EditorCommandSettingsEditor()!, f = FileManager.default.temporaryDirectory.appendingPathComponent("keyorder-\(getpid()).key"); var m: NSString?
    guard e.exportKeyBind(path: f.path, message: &m) else { out("書き出せない \(m ?? "")"); return }
    let all = try! String(contentsOfFile: f.path, encoding: .utf8).components(separatedBy: "\r\n"), k = change(all.filter { $0.hasPrefix("KeyBind[") }.map(value)); var done = false, r: [String] = []
    for l in all { if l.hasPrefix("KeyBind[") { if !done { done = true; r += k.enumerated().map { String(format: "KeyBind[%03d]=", $0.offset) + $0.element } } } else { r.append(l.hasPrefix("KEYBIND_COUNT") ? "KEYBIND_COUNT=\(k.count)" : l) } }
    try! Data(r.joined(separator: "\r\n").utf8).write(to: f); let ok = e.importKeyBind(path: f.path, message: &m), before = e.iniValues(section: "KeyBind")
    let first = Dictionary(uniqueKeysWithValues: before.map { ("\($0.key)", "\($0.value)") }).filter { $0.key.hasPrefix("KeyBind[") }
    var bad: [String] = []; for l in keys { let v = value(l), n = String(l[..<l.firstIndex(of: "=")!]); if first[n] != v { bad.append("\(n) \(v) → \(first[n] ?? "なし")") } }
    out(".key \(name)：読めた \(ok) \(m ?? "")、違う行 \(bad.count) \(bad.prefix(3))"); try? FileManager.default.removeItem(at: f)
}
importKey("今と同じ並び") { $0 }; importKey("逆の並び") { $0.reversed() }; importKey("ホイールの 4 行がない") { a in a.enumerated().filter { !(7...10).contains($0.offset) }.map { $0.element } }
// メニューの「Windows 版の設定をインポート…」と同じ関数で取り込んで、起動し直す
do {
    EditorCore.shutdown(savingSettings: false); try! Data(original.utf8).write(to: URL(fileURLWithPath: path)); EditorCore.startup()
    let old = keys.enumerated().filter { !(7...10).contains($0.offset) }.map { i, l -> String in let v = value(l); return i < 7 ? "0000" + v.dropFirst(4) : v }
    let f = FileManager.default.temporaryDirectory.appendingPathComponent("keyorder-old-\(getpid()).ini"); var done = false, r: [String] = []
    for l in lines { if l.hasPrefix("KeyBind[") { if !done { done = true; r += old.enumerated().map { String(format: "KeyBind[%03d]=", $0.offset) + $0.element } } } else { r.append(l) } }
    try! Data(r.joined(separator: "\r\n").utf8).write(to: f); let result = EditorCore.importSettings(f.path)
    EditorCore.shutdown(savingSettings: false); EditorCore.startup(); let now = table(); try? FileManager.default.removeItem(at: f)
    out("「Windows 版の設定をインポート…」：取り込めた \(result == .imported)、違う組 \(now.indices.filter { now[$0] != base[$0] }.count)、機能のある組 \(base.filter { $0 != 0 }.count) → \(now.filter { $0 != 0 }.count)")
    EditorCore.shutdown(savingSettings: true); EditorCore.startup(); let again = table(); out("  もう一度起動：機能のある組 \(again.filter { $0 != 0 }.count)")
}
finishHost()
