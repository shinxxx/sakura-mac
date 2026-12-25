// vol：USB メモリーなど（exFAT・FAT32・HFS+）での開く・保存・バックアップ・更新の監視・途中で外れたとき。使い方: host.sh run vol <m-exfat・m-fat32・m-hfs のあるフォルダー> [detach]（小さなディスクイメージを hdiutil で作ってつないでおく）
import AppKit
import EditorBridge
// USB メモリーなど（exFAT・FAT32・HFS+）での開く・保存・バックアップ・更新の監視・途中で外れたとき
extension NSApplication { @objc dynamic func probe_present(_ e: Error) -> Bool { notes.append("错误「\(e.localizedDescription)」"); return true } }
extension NSAlert { @objc dynamic func probe_modal() -> NSApplication.ModalResponse { notes.append("对话框「\(messageText)｜\(informativeText.prefix(80))」"); return .alertFirstButtonReturn }
    @objc dynamic func probe_sheet(_ w: NSWindow, completionHandler h: ((NSApplication.ModalResponse) -> Void)?) { notes.append("附页「\(messageText)｜\(informativeText.prefix(80))」"); h?(.alertFirstButtonReturn) } }
var notes: [String] = []
startHost(); EditorTextView.messageHandler = { notes.append("消息「\($0 ?? "beep")」") }; EditorTextView.selectImeTarget = { _ in }
for (c, a, b) in [(NSApplication.self as AnyClass, #selector(NSApplication.presentError(_:) as (NSApplication) -> (Error) -> Bool), #selector(NSApplication.probe_present(_:))), (NSAlert.self, #selector(NSAlert.runModal), #selector(NSAlert.probe_modal)), (NSAlert.self, #selector(NSAlert.beginSheetModal(for:completionHandler:)), #selector(NSAlert.probe_sheet(_:completionHandler:)))] { if let x = class_getInstanceMethod(c, a), let y = class_getInstanceMethod(c, b) { method_exchangeImplementations(x, y) } }
FileSafetyAgent.isActiveWindow = { _ in true }; FileSafetyAgent.queryFileUpdate = { p, m, _ in notes.append("★「更新されました」の問い合わせ"); return .close }
Ini.common.set("bCheckFileTimeStamp", true)
let root = URL(fileURLWithPath: CommandLine.arguments[1]), detach = CommandLine.arguments.count > 2
func ls(_ d: URL) -> String { ((try? FileManager.default.contentsOfDirectory(atPath: d.path)) ?? []).filter { !$0.hasPrefix(".fseventsd") && !$0.hasPrefix(".Spotlight") && !$0.hasPrefix(".Trash") }.sorted().joined(separator: ", ") }
for n in ["exfat", "fat32", "hfs"] {
    let v = root.appendingPathComponent("m-\(n)"), dir = v.appendingPathComponent("t\(getpid())"); try! FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let u = dir.appendingPathComponent("メモ が.txt"); try! Data("1 行目\r\n2 行目\r\n".utf8).write(to: u)
    let names0 = ls(dir); notes = []
    let d = try! NSDocumentController.shared.makeDocument(withContentsOf: u, ofType: "public.plain-text") as! SakuraDocument
    NSDocumentController.shared.addDocument(d); d.makeWindowControllers(); d.showWindows(); let t = d.editorWindowController!.textView; spin(0.2)
    var took: [Int] = []
    func save(_ what: String) { let a = DispatchTime.now(); let ok = CommandTable.perform(30103, from: t); spin(0.15); took.append(Int((DispatchTime.now().uptimeNanoseconds - a.uptimeNanoseconds) / 1_000_000)); let disk = (try? Data(contentsOf: u)).flatMap { String(data: $0, encoding: .utf8) }
        let same = disk == d.editor.text; out("  \(n) \(what)：\(ok ? "" : "命令没有执行 ")\(same ? "写好了" : "★文件和窗口不同") 修改标记 \(d.editor.isModified) \(notes)"); notes = [] }
    t.insertText("追加", replacementRange: NSRange(location: NSNotFound, length: 0)); save("上書き保存")
    spin(4); out("  \(n) 4 秒后的更新检查 \(notes.isEmpty ? "没有误报" : notes.joined())"); notes = []
    for i in 0..<3 { t.insertText("\(i)", replacementRange: NSRange(location: NSNotFound, length: 0)); save("第 \(i + 2) 次保存"); spin(1.1) }
    spin(3.5); out("  \(n) 连着保存以后的更新检查 \(notes.isEmpty ? "没有误报" : notes.joined())"); notes = []
    // 外で変えたら気づくか（FAT は 2 秒きざみ）
    let h = try! FileHandle(forWritingTo: u); try! h.truncate(atOffset: 0); h.write(Data("外から\r\n".utf8)); try! h.close(); spin(4); out("  \(n) 别的程序改了以后 \(notes)"); notes = []
    // バックアップ
    Ini.common.set("bBackUp", true); t.insertText("B", replacementRange: NSRange(location: NSNotFound, length: 0)); save("打开バックアップ后保存"); Ini.common.set("bBackUp", false)
    out("  \(n) 文件夹里 \(names0) → \(ls(dir))")
    // ._ ファイル（AppleDouble）が増えていないか
    let raw = Process(); raw.executableURL = URL(fileURLWithPath: "/bin/ls"); raw.arguments = ["-la@", dir.path]; let p = Pipe(); raw.standardOutput = p; try! raw.run(); let s = String(data: p.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)!; out("    " + s.split(separator: "\n").dropFirst(3).map { $0.split(separator: " ", omittingEmptySubsequences: true).enumerated().filter { [0, 4, 8, 9].contains($0.offset) }.map { String($0.element) }.joined(separator: " ") }.joined(separator: " ｜ "))
    if detach {
        t.insertText("外す前", replacementRange: NSRange(location: NSNotFound, length: 0)); let x = Process(); x.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil"); x.arguments = ["detach", "-force", "-quiet", v.path]; try! x.run(); x.waitUntilExit(); notes = []; spin(4)
        out("  \(n) 强制拔掉（rc=\(x.terminationStatus)）以后 4 秒 \(notes)"); notes = []; let before = d.editor.text; let ok = CommandTable.perform(30103, from: t); spin(0.5); out("  \(n) 拔掉以后保存：\(ok) 修改标记 \(d.editor.isModified) 内容还在 \(d.editor.text == before) \(notes)"); notes = []
    }
    d.updateChangeCount(.changeCleared); d.close(); if !detach { try? FileManager.default.removeItem(at: dir) }
}
finishHost()
