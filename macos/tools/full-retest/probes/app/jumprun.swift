import AppKit
import EditorBridge
// 使い方: jumprun <出力フォルダー> <マクロ.js>…   タグジャンプの対照マクロ（J）を動かす。開いている文書へのジャンプはその場で（同期で）行う
startHost(); LaunchOptions.registerDefaults()
var boxes = 0
MacroHost.showError = { _, m in boxes += 1; if boxes < 20 { out("错误 \(m.prefix(160))") } }
MacroHost.messageBox = { m, t in boxes += 1; if boxes < 20 { out("消息 \(m.prefix(160))") }; return [0: 1, 1: 1, 2: 3, 3: 6, 4: 6, 5: 4][t & 0x0F] ?? 1 }
MacroHost.showWarning = { m in boxes += 1; if boxes < 20 { out("警告 \(m.prefix(160))") } }
EditorTextView.messageHandler = { if let t = $0 { boxes += 1; if boxes < 20 { out("消息 \(t.prefix(160))") } } }
SakuraDocument.macroCloseQuestion = { _ in 6 }
_ = SakuraDocumentController()
var other = 0
EditorTextView.openForTagJump = { url, done in
    func id(_ u: URL?) -> NSObject? { guard var u else { return nil }; u.removeAllCachedResourceValues(); return (try? u.resourceValues(forKeys: [.fileResourceIdentifierKey]))?.fileResourceIdentifier as? NSObject }
    let want = id(url), d = EditorTextView.openDocuments().first { want != nil && id($0.fileURL)?.isEqual(want) == true }
    if d == nil { other += 1; if other < 10 { out("别的文件 \(url.lastPathComponent)") } }
    done(d, nil)
}
let base = URL(fileURLWithPath: CommandLine.arguments[1])
for path in CommandLine.arguments.dropFirst(2) {
    let name = ((path as NSString).lastPathComponent as NSString).deletingPathExtension, dir = base.appendingPathComponent(name)
    try? FileManager.default.removeItem(at: dir); try! FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let source = try! String(contentsOfFile: path, encoding: .utf8).replacingOccurrences(of: "%SEP%", with: "/").replacingOccurrences(of: "%OUT%", with: dir.path)
    let d = SakuraDocument(); NSDocumentController.shared.addDocument(d); d.makeWindowControllers(); d.showWindows(); let v = d.editorWindowController!.textView
    other = 0; let t0 = Date(); _ = JSMacroRunner(view: v, source: source, path: "").run()
    var lines: [String] = []; for i in 0..<v.document.lineCount { lines.append(v.document.line(at: i)) }
    try! Data(lines.joined(separator: "\n").utf8).write(to: dir.appendingPathComponent(name + ".txt"))
    out("\(name) \(lines.count) 行 \(String(format: "%.1f", Date().timeIntervalSince(t0))) 秒 别的文件 \(other)")
}
finishHost()
