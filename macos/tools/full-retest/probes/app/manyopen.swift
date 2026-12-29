import AppKit
import EditorBridge
import Darwin
// manyopen：Finder で選んだたくさんのファイルを一度に開いて、全部閉じる。時間・いちばん長く止まった時間・メモリー・窓口の数。
// 使い方：manyopen [ファイルの数＝100] [tab|window|group] [回数＝2]（tab＝タブバーあり、window＝タブバーなし、group＝まとめて表示。時間は OPT=1 で量る）
startHost(); LaunchOptions.registerDefaults(); EditorTextView.selectImeTarget = { _ in }; EditorTextView.caretBlinks = { _ in false }; LastWindowCheck.terminate = { }
let a = CommandLine.arguments, N = a.count > 1 ? Int(a[1])! : 100, mode = a.count > 2 ? a[2] : "group"
_ = EditorCore.setCommonSettings(["bDispTabWnd": mode == "window" ? "0" : "1", "bDispTabWndMultiWin": mode == "group" ? "0" : "1"], section: "Common")
let controller = SakuraDocumentController(), F = FileManager.default, dir = F.temporaryDirectory.appendingPathComponent("manyopen-\(getpid())"); try! F.createDirectory(at: dir, withIntermediateDirectories: true)
let urls = (0..<N).map { dir.appendingPathComponent(String(format: "file%03d.%@", $0, ["txt", "c", "html", "java", "py"][$0 % 5])) }
for (i, u) in urls.enumerated() { try! Data((0..<200).map { "line \($0) of \(i) // コメント \"文字列\"\r\n" }.joined().utf8).write(to: u) }
func memory() -> Double { var i = task_vm_info_data_t(), n = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / 4); _ = withUnsafeMutablePointer(to: &i) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &n) } }; return Double(i.phys_footprint) / 1048576 }
/// 主スレッドがいちばん長く止まった時間（ほかのスレッドから 5 ms ごとに合図を送る）
final class Stall { var last = Date(), worst = 0.0; let q = DispatchQueue(label: "stall"); var timer: DispatchSourceTimer?
    func start() { last = Date(); worst = 0; timer = DispatchSource.makeTimerSource(queue: .main); timer!.schedule(deadline: .now(), repeating: 0.005); timer!.setEventHandler { [self] in let n = Date(); worst = max(worst, n.timeIntervalSince(last)); last = n }; timer!.resume() }
    func stop() -> Double { worst = max(worst, Date().timeIntervalSince(last)); timer?.cancel(); return worst } }
func controllers() -> [EditorWindowController] { EditorWindowController.allControllers }
TabGroup.settingsChanged()
for round in 1...(a.count > 3 ? Int(a[3])! : 2) { let m0 = memory(); autoreleasepool {
    let stall = Stall(), t = Date(); var done = 0, errors: [String] = []; stall.start()
    for u in urls { controller.openDocument(withContentsOf: u, display: true) { d, _, e in done += 1; if let c = (d as? SakuraDocument)?.editorWindowController { TabGroup.windowBecameKey(c) }	// 前に出ていない App では「キー」の知らせが来ないので、代わりに呼ぶ
        if let e { errors.append(e.localizedDescription) } } }
    while done < N, Date().timeIntervalSince(t) < 120 { spin(0.005) }; spin(0.05); let opened = Date().timeIntervalSince(t), s1 = stall.stop(), m1 = memory()
    let shown = Set(controllers().compactMap { $0.textView.document.path }).intersection(urls.map(\.path)).count, visible = controllers().filter { $0.window?.isVisible == true }.count
    out("\(shown == N && errors.isEmpty ? "OK" : "NG") \(round) 回目 開く：\(N) 個 \(Int(opened * 1000)) ms（1 個 \(String(format: "%.1f", opened * 1000 / Double(N))) ms）、いちばん長い停止 \(Int(s1 * 1000)) ms、メモリー +\(Int(m1 - m0)) MB、開いた \(shown)、見えている窓口 \(visible)、エラー \(errors.prefix(2))、まとめて表示 \(TabGroup.isGrouping)")
    if mode == "group" { let end = Date().addingTimeInterval(Double(N) * 0.15 + 8); while Date() < end { spin(0.05) }; out("   隠れたタブの絵を手放したあと：+\(Int(memory() - m0)) MB") }
    // どれも正しいファイルか（いくつか）
    for i in stride(from: 0, to: N, by: max(1, N / 7)) { let c = controllers().first { $0.textView.document.path == urls[i].path }; let d = c?.textView.document; if d?.text(in: EditorRange(from: EditorPosition(line: 0, column: 0), to: EditorPosition(line: 0, column: 12))).contains("of \(i)") != true { out("NG 中身 \(i)") } }
    let t2 = Date(), stall2 = Stall(); stall2.start(); for c in controllers() { (c.document as? NSDocument)?.close() }; let closed = Date().timeIntervalSince(t2); spin(0.5); let s2 = stall2.stop()
    out("\(controllers().isEmpty ? "OK" : "NG") \(round) 回目 閉じる：\(Int(closed * 1000)) ms、いちばん長い停止 \(Int(s2 * 1000)) ms、残り \(controllers().count)")
}; spin(1.5); out("   \(round) 回目のあとのメモリー：はじめより \(Int(memory() - m0)) MB、全部で \(Int(memory())) MB") }
try? F.removeItem(at: dir); finishHost()
