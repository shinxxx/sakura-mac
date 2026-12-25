import AppKit
import EditorBridge
// キーを押しっぱなしにしたとき字が続けて入るか。★本物の前面の App として 30 秒ほど動く。UI テストが動いていないときだけ使う
// hold [-ApplePressAndHoldEnabled YES]　（App は起動時に NO にしている。YES を付けると macOS のふつうの動き＝アクセント付き文字の一覧）
keepClipboardAway(); let home = FileManager.default.temporaryDirectory.appendingPathComponent("probe8-inproc-\(getpid())"); try? FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
setenv("HOME", home.path, 1); EditorTextView.registerInputDefaults(); _ = NSApplication.shared; NSApp.setActivationPolicy(.accessory)
precondition(EditorCore.startup()); EditorCore.useCoreTextMeasurement(); EditorTextView.messageHandler = { t in out("［消息］\(t ?? "beep")") }
_ = BundledFonts.register(); EditorTextView.resetFont(); WindowSizeMemory.isEnabled = false; EditorTextView.selectImeTarget = { _ in }
NSApp.finishLaunching(); NSApp.activate(ignoringOtherApps: true)
func pump(_ s: TimeInterval) { let e = Date().addingTimeInterval(s); while Date() < e { if let ev = NSApp.nextEvent(matching: .any, until: Date().addingTimeInterval(0.01), inMode: .default, dequeue: true) { NSApp.sendEvent(ev) } } }
let d = SakuraDocument(); NSDocumentController.shared.addDocument(d); d.makeWindowControllers(); d.showWindows()
let w = d.editorWindowController!.window!, t = d.editorWindowController!.textView
w.setFrame(NSRect(x: 60, y: 300, width: 700, height: 420), display: true); w.makeKeyAndOrderFront(nil); w.makeFirstResponder(t); pump(1.2)
out("前面 \(NSApp.isActive) キー窓口 \(w.isKeyWindow) 入力ソース \(t.inputContext?.selectedKeyboardInputSource ?? "?") ApplePressAndHoldEnabled=\(UserDefaults.standard.object(forKey: "ApplePressAndHoldEnabled") ?? "（なし＝既定のオン）") KeyRepeat=\(UserDefaults.standard.object(forKey: "KeyRepeat") ?? "既定")")
func windows() -> [String] { (CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []).map { "\($0[kCGWindowOwnerName as String] ?? "?")#\($0[kCGWindowNumber as String] ?? 0)" } }
let src = CGEventSource(stateID: .hidSystemState)
func hold(_ name: String, _ code: CGKeyCode, _ flags: CGEventFlags = [], count: Int = 16) {
    guard w.isKeyWindow else { out("★前面ではなくなった"); return }
    let before = d.editor.text, win = Set(windows())
    for i in 0..<count {
        let c = CGEvent(keyboardEventSource: src, virtualKey: code, keyDown: true)!; c.flags = flags; c.setIntegerValueField(.keyboardEventAutorepeat, value: i == 0 ? 0 : 1)
        if let e = NSEvent(cgEvent: c) { w.sendEvent(e) }; pump(i == 0 ? 0.5 : 0.04)
    }
    let popup = Set(windows()).subtracting(win).map { $0.components(separatedBy: "#")[0] }
    let u = CGEvent(keyboardEventSource: src, virtualKey: code, keyDown: false)!; u.flags = flags; if let e = NSEvent(cgEvent: u) { w.sendEvent(e) }; pump(0.3)
    let after = d.editor.text; out("  \(name)：\(count) 回ぶん押しっぱなし → 「\(after.dropFirst(before.count).replacingOccurrences(of: "\n", with: "↵").replacingOccurrences(of: "\r", with: ""))」（\(after.count - before.count) 字） 新しい窓口 \(popup)")
    for down in [true, false] { let x = CGEvent(keyboardEventSource: src, virtualKey: 53, keyDown: down)!; x.flags = []; if let e = NSEvent(cgEvent: x) { w.sendEvent(e) }; pump(0.1) }
}
hold("e", 14); hold("x", 7); hold("b", 11); hold("1", 18); hold("-", 27); hold("=", 24); hold("*（⇧8）", 28, .maskShift); hold("スペース", 49); hold("E（⇧e）", 14, .maskShift); hold("Return", 36, [], count: 5)
d.updateChangeCount(.changeCleared); d.close(); try? FileManager.default.removeItem(at: home); EditorCore.shutdown(savingSettings: false); exit(0)
