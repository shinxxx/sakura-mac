import AppKit
import EditorBridge
// 使い方: macrofuzz <種> <マクロの数>   マクロの関数に変な引数（負・巨大・NaN・空・壊れた文字など）を渡しても落ちないか
startHost(); LaunchOptions.registerDefaults()
MacroHost.showError = { _, _ in }; MacroHost.showWarning = { _ in }; EditorTextView.messageHandler = { _ in }
MacroHost.messageBox = { text, t in if text.hasPrefix("SLOW ") { out("  時間のかかった呼び出し \(text.dropFirst(5).prefix(900))") }; return [0: 1, 1: 1, 2: 3, 3: 6, 4: 6, 5: 4][t & 0x0F] ?? 1 }
MacroHost.inputBox = { _, d, n in String(d.prefix(max(0, min(n, 1000)))) }
SakuraDocument.macroCloseQuestion = { _ in 7 }
// どのメッセージボックス・パネルも出さない（ボタンは順番に選ぶ）
var boxes: [String: Int] = [:], boxTurn = 0
extension NSAlert { @objc dynamic func probe_run() -> NSApplication.ModalResponse { boxes[String(messageText.prefix(40)), default: 0] += 1; boxTurn += 1; layout(); return NSApplication.ModalResponse(1000 + boxTurn % max(1, buttons.count)) } }
extension NSAlert { @objc dynamic func probe_sheet(for w: NSWindow, completionHandler h: ((NSApplication.ModalResponse) -> Void)?) { boxes["シート " + String(messageText.prefix(40)), default: 0] += 1; boxTurn += 1; let r = NSApplication.ModalResponse(1000 + boxTurn % max(1, buttons.count)); DispatchQueue.main.async { h?(r) } } }
extension NSSavePanel { @objc dynamic func probe_sheet(for w: NSWindow, completionHandler h: @escaping (NSApplication.ModalResponse) -> Void) { boxes["パネルのシート", default: 0] += 1; DispatchQueue.main.async { h(.cancel) } } }
extension NSSavePanel { @objc dynamic func probe_run() -> NSApplication.ModalResponse { boxes["パネル", default: 0] += 1; return .cancel } }
extension NSApplication { @objc dynamic func probe_modal(for w: NSWindow) -> NSApplication.ModalResponse { boxes["modal " + w.title, default: 0] += 1; return .abort } }
func swap(_ c: AnyClass, _ a: Selector, _ b: Selector) { method_exchangeImplementations(class_getInstanceMethod(c, a)!, class_getInstanceMethod(c, b)!) }
swap(NSAlert.self, #selector(NSAlert.runModal), #selector(NSAlert.probe_run)); swap(NSSavePanel.self, #selector(NSSavePanel.runModal as (NSSavePanel) -> () -> NSApplication.ModalResponse), #selector(NSSavePanel.probe_run)); swap(NSApplication.self, #selector(NSApplication.runModal(for:)), #selector(NSApplication.probe_modal(for:)))
swap(NSAlert.self, #selector(NSAlert.beginSheetModal(for:completionHandler:)), #selector(NSAlert.probe_sheet(for:completionHandler:))); swap(NSSavePanel.self, #selector(NSSavePanel.beginSheetModal(for:completionHandler:)), #selector(NSSavePanel.probe_sheet(for:completionHandler:)))
if CommandLine.arguments[1] == "file" {   // macrofuzz file <js>：1 行ずつ別のマクロとして動かして、時間のかかる呼び出しを見つける
    let d = SakuraDocument(); d.makeWindowControllers(); d.showWindows(); let v = d.editorWindowController!.textView
    var lines = try! String(contentsOfFile: CommandLine.arguments[2], encoding: .utf8).components(separatedBy: "\n"); lines[0] = ""
    for l in lines where !l.isEmpty { let s = Date(); _ = JSMacroRunner(view: v, source: "var E = Editor, n = 0;\n" + l, path: "").run(); v.displayIfNeeded(); let t = Date().timeIntervalSince(s); if t > 0.2 || CommandLine.arguments.count > 3 { out("\(String(format: "%.2f", t)) 秒 \(l.prefix(110)) 行 \(v.document.lineCount) 折 \(v.document.layoutLineCount)") } }
    out("終わり"); finishHost()
}
if CommandLine.arguments[1] == "replay" {   // macrofuzz replay <list.json>：[{"f0": 初めの文書, "macros": [[行, …], …]}, …] を順に動かす
    let j = try! JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[2]))) as! [[String: Any]], talk = CommandLine.arguments.count > 3
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("macroreplay-\(getpid())"); try! FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let f = dir.appendingPathComponent("f0.txt"); var old: SakuraDocument?
    for s in j {
        if let o = old { o.editorWindowController?.window?.close(); o.close() }
        try! Data(base64Encoded: s["f0"] as! String)!.write(to: f)
        let d = SakuraDocument(); try? d.read(from: f, ofType: "public.plain-text"); d.fileURL = f; d.makeWindowControllers(); d.showWindows(); let v = d.editorWindowController!.textView; old = d
        for (m, a) in (s["macros"] as! [[String]]).enumerated() {
            let js = a.joined(separator: "\n").replacingOccurrences(of: "%DIR%", with: dir.path); if talk { out("マクロ \(m)") }
            _ = JSMacroRunner(view: v, source: js, path: "").run(); if m % 4 == s["phase"] as? Int ?? 0 || talk { v.displayIfNeeded(); spin(0.005) }
            if talk { out("  行 \(v.document.lineCount) 折 \(v.document.layoutLineCount) キャレット \(v.caret.line),\(v.caret.column) 幅方法 \(v.settings.wrapMethod.rawValue) 字 \(EditorTextView.fontSize)") }
        }
    }
    out("終わり"); try? FileManager.default.removeItem(at: dir); finishHost()
}
let seed = Int(CommandLine.arguments[1])!, count = Int(CommandLine.arguments[2])!
let table = try! String(contentsOfFile: (ProcessInfo.processInfo.environment["PROBE_DIR"] ?? ".") + "/app/macrofuzz.txt", encoding: .utf8).split(separator: "\n").map { l -> (String, [Character]) in let p = l.split(separator: " ", omittingEmptySubsequences: false); return (String(p[0]), Array(p.count > 1 ? String(p[1]) : "")) }
var state = UInt64(seed) &* 6364136223846793005 &+ 1442695040888963407
func rnd(_ n: Int) -> Int { state = state &* 6364136223846793005 &+ 1442695040888963407; return Int((state >> 33) % UInt64(n)) }
func pick<T>(_ a: [T]) -> T { a[rnd(a.count)] }
let dir = FileManager.default.temporaryDirectory.appendingPathComponent("macrofuzz-\(getpid())"); try! FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
let ints = ["-2147483648", "-2147483649", "-65536", "-32768", "-1000", "-2", "-1", "0", "0", "1", "1", "2", "2", "3", "4", "5", "7", "8", "10", "13", "16", "31", "32", "63", "64", "80", "127", "128", "255", "256", "1000", "10240", "65535", "65536", "100000", "2147483647", "2147483648", "4294967295", "4294967296", "1e15", "1e300", "-1e300", "NaN", "Infinity", "-Infinity", "1.5", "-0.5", "'12'", "'abc'", "''", "null", "undefined", "true", "false", "[]", "({})", "0x3042", "0xD800", "0xDC00"]
let strings = ["''", "''", "'a'", "'abc'", "'main'", "'日本語'", "'あ'", "'𠮷'", "'\\ud800'", "'\\udc00x'", "'\\0'", "'a\\0b'", "'\\r\\n'", "'\\n'", "'\\r'", "'\\t'", "'('", "'[a-'", "'a*'", "'(a+)+b'", "'^'", "'$'", "'\\\\\\\\'", "'\\\\1'", "'\\\\x{110000}'", "'(?<n>a)\\\\k<n>'", "'%s%n%d'", "'$'", "'${'", "'${?'", "'$F$f$N'", "'${w?$h$:$c$}'", "'$<'", "'/'", "new Array(300).join('a')", "new Array(5000).join('あ')", "new Array(2000).join('x\\n')", "'　'", "'\\u3099'", "'\\u200d'", "'\\ufeff'", "'<p>'", "'/*'", "'\"'", "null", "undefined", "12", "-1", "NaN", "[]", "({})", "true", "'.txt'", "'*.cpp'", "'TXT'"]
let docs = ["", "a", "\n", "\r\n\r\n", "int main() {\r\n\tif (a) { b(\"x\"); }\r\n\treturn 0;\r\n}\r\n", "日本語 あいう\n　全角\t𠮷野家\n\u{3099}か\u{3099}", String(repeating: "word word あいう ", count: 400), String(repeating: "x\n", count: 3000), "<html><body><p>a</p>\n<ul><li>b</li></ul>\n</body></html>\n", "\t\t\t\n   \n\t \t", "a,b,\"c\r\nd\",e\n1,2", "\u{FEFF}\u{0}\u{1}\u{7F}", String(repeating: "(", count: 500) + String(repeating: ")", count: 500)]
func arg(_ k: Character, _ name: String, _ i: Int) -> String {
    if !known && (name == "FileSaveAs" && i == 1 || name == "ChgCharSet" && i == 0) { return pick(["0", "1", "2", "3", "4", "6", "7", "8", "99", "-1", "12", "1000000", "NaN"]) }
    if ["FileSaveAs", "PutFile", "InsFile", "Diff"].contains(name) && i == 0 { return pick(["'\(dir.path)/f\(rnd(6)).txt'", "'\(dir.path)/f\(rnd(6)).txt'", "'\(dir.path)/無い/x'", "''"]) }
    if rnd(12) == 0 { return pick(rnd(2) == 0 ? ints : strings) }
    return pick(k == "i" ? ints : strings)
}
let known = CommandLine.arguments.count > 3   // もう分かっている落ち方も試す
var calls = 0; let t0 = Date(); let last = dir.appendingPathComponent("last.js"); out("フォルダー \(dir.path)")
var d: SakuraDocument!, v: EditorTextView!
for m in 0..<count {
    if m % 25 == 0 {
        if let o = d { o.editorWindowController?.window?.close(); o.close() }
        try! Data(pick(docs).utf8).write(to: dir.appendingPathComponent("f0.txt"))
        d = SakuraDocument(); try? d.read(from: dir.appendingPathComponent("f0.txt"), ofType: "public.plain-text"); d.fileURL = dir.appendingPathComponent("f0.txt")
        d.makeWindowControllers(); d.showWindows(); v = d.editorWindowController!.textView
    }
    var js = "var E = Editor, n = 0, T = 0, SLOW = '';\nE.SelectAll(); E.Delete(); E.InsText(\(String(data: try! JSONSerialization.data(withJSONObject: [pick(docs)]), encoding: .utf8)!)[0]); E.ChangeType(\(pick([1, 2, 3, 4, 5, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17])));\n"
    if rnd(3) == 0 { js += "E.GoFileTop();\n" }
    for _ in 0..<(10 + rnd(40)) {
        let f = pick(table); if ["Uudecode", "FileReopenUTF7"].contains(f.0) && !known { continue }; var n = f.1.count; if n > 0 && rnd(10) == 0 { n = rnd(6) }
        if f.1.isEmpty && rnd(8) == 0 { n = 1 + rnd(2) }
        let a = (0..<n).map { i in arg(i < f.1.count ? f.1[i] : pick(["i", "s"]), f.0, i) }
        if !known && ["FileSaveAs", "FileSave", "ChgCharSet", "FileReopen", "FileReopenUTF7"].contains(f.0) { js += "E.GoFileTop(); E.InsText('x');\n" }
        if !known && ["SortAsc", "SortDesc"].contains(f.0) { js += "if (E.IsTextSelected() == 2) E.CancelMode();\n" }   // S177：矩形選択の並べ替え
        if !known && f.0 == "SetFontSize" { js += "try { E.SetFontSize(\(rnd(900)), \(rnd(2000) - 1000), \(rnd(4) - 1)); } catch (e) {}\n"; continue }
        js += "T = Date.now(); try { n += E['\(f.0)'](\(a.joined(separator: ", "))) ? 1 : 0; } catch (e) {} T = Date.now() - T; if (T > 700) SLOW += ' \(f.0)(\(a.joined(separator: ",").replacingOccurrences(of: "\\", with: "").replacingOccurrences(of: "'", with: "").replacingOccurrences(of: "\"", with: "").prefix(60)))=' + T + 'ms 行' + E.GetLineCount(0);\n"; calls += 1
    }
    js += "if (SLOW != '') E.InfoMsg('SLOW ' + SLOW);\n"
    try! Data(js.utf8).write(to: last)
    if let k = ProcessInfo.processInfo.environment["MF_KEEP"] { if m == 0 { try? FileManager.default.createDirectory(atPath: k, withIntermediateDirectories: true) }; if m % 25 == 0 { try? FileManager.default.removeItem(atPath: k + "/f0-\(m)"); try? FileManager.default.copyItem(atPath: dir.path + "/f0.txt", toPath: k + "/f0-\(m)") }; try! Data(js.utf8).write(to: URL(fileURLWithPath: k + "/\(String(format: "%04d", m)).js")) }
    if let x = ProcessInfo.processInfo.environment["MF_TIME"].flatMap({ Int($0) }), x == m {
        for l in js.components(separatedBy: "\n").dropFirst() where !l.isEmpty { let s = Date(); _ = JSMacroRunner(view: v, source: "var E = Editor, n = 0;\n" + l, path: "").run(); out("\(String(format: "%.2f", Date().timeIntervalSince(s))) 秒 \(l.prefix(110)) 行 \(v.document.lineCount) 折 \(v.document.layoutLineCount) 幅 \(v.document.wrapColumns) 字 \(EditorTextView.fontSize)") }
        out("終わり（時間）"); finishHost()
    }
    let s = Date(); _ = JSMacroRunner(view: v, source: js, path: "").run(); let took = Date().timeIntervalSince(s)
    if took > 5 { out("遅い マクロ \(m) \(String(format: "%.1f", took)) 秒 箱 \(boxes.sorted { $0.value > $1.value }.prefix(12).map { "\($0.key.replacingOccurrences(of: "\n", with: " "))×\($0.value)" })"); try? Data(js.utf8).write(to: dir.appendingPathComponent("slow-\(m).js")) }
    if m % 4 == 0 { v.displayIfNeeded(); spin(0.005) }
}
out("終わり 種 \(seed) マクロ \(count) 呼び出し \(calls) \(String(format: "%.0f", Date().timeIntervalSince(t0))) 秒 箱 \(boxes.sorted { $0.value > $1.value }.prefix(12).map { "\($0.key.replacingOccurrences(of: "\n", with: " "))×\($0.value)" })"); try? FileManager.default.removeItem(at: dir)
finishHost()
