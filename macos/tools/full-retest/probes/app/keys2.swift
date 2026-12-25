import AppKit
import EditorBridge
import Carbon.HIToolbox
// 本物のキーイベント（CGEvent から作る）で：Caps Lock がオンのときの文字と ⌘ のキー、テンキーの全部のキー、fn 付きのキー
// keys2：⌘ のキーの割り当てだけ（字は前面の App でないと入らない）。keys2 front：★本物の前面の App として動く。UI テストが動いていないときだけ使う
let front = CommandLine.arguments.contains("front")
func pump(_ s: TimeInterval) { let e = Date().addingTimeInterval(s); while Date() < e { if let ev = NSApp.nextEvent(matching: .any, until: Date().addingTimeInterval(0.01), inMode: .default, dequeue: true) { NSApp.sendEvent(ev) } } }
if front {
    keepClipboardAway(); let home = FileManager.default.temporaryDirectory.appendingPathComponent("probe8-inproc-\(getpid())"); try? FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
    setenv("HOME", home.path, 1); EditorTextView.registerInputDefaults(); UserDefaults.standard.register(defaults: ["NSTreatUnknownArgumentsAsOpen": "NO"]); _ = NSApplication.shared; NSApp.setActivationPolicy(.accessory); precondition(EditorCore.startup()); EditorCore.useCoreTextMeasurement()
    _ = BundledFonts.register(); EditorTextView.resetFont(); WindowSizeMemory.isEnabled = false; _ = SakuraDocumentController(); NSApp.finishLaunching(); NSApp.activate(ignoringOtherApps: true)
} else { startHost() }
LaunchOptions.registerDefaults(); var notes: [String] = []; EditorTextView.messageHandler = { notes.append($0 ?? "beep") }; EditorTextView.selectImeTarget = { _ in }; EditorTextView.caretBlinks = { _ in false }
if !front { _ = SakuraDocumentController() }; LastWindowCheck.terminate = { }; NSDocumentController.shared.newDocument(nil); spin(0.3)
guard let d = NSDocumentController.shared.documents.first as? SakuraDocument, let v = d.editorWindowController?.textView, let w = v.window else { out("窓口なし"); exit(1) }
if front { w.setFrame(NSRect(x: 60, y: 300, width: 700, height: 420), display: true); w.makeKeyAndOrderFront(nil) }; w.makeFirstResponder(v); if front { pump(1.2) } else { spin(0.1) }; out("前面 \(NSApp.isActive) キー窓口 \(w.isKeyWindow) 入力ソース \(front ? (v.inputContext?.selectedKeyboardInputSource ?? "?") : "-")"); let src = CGEventSource(stateID: .privateState)
func ev(_ code: Int, _ f: CGEventFlags) -> NSEvent { let c = CGEvent(keyboardEventSource: src, virtualKey: CGKeyCode(code), keyDown: true)!; c.flags = f; return NSEvent(cgEvent: c)! }
func show(_ s: String) -> String { s.replacingOccurrences(of: "\r\n", with: "⏎").replacingOccurrences(of: "\n", with: "↓").replacingOccurrences(of: "\r", with: "←").replacingOccurrences(of: "\t", with: "→").unicodeScalars.map { $0.value < 32 || $0.value == 127 || (0xF700...0xF8FF).contains($0.value) ? "<\(String($0.value, radix: 16))>" : String($0) }.joined() }
func press(_ code: Int, _ f: CGEventFlags = []) -> String { d.editor.insertMode = true; if front && !w.isKeyWindow { return "★前面ではなくなった" }; v.selectAll(nil); v.insertText("", replacementRange: NSRange(location: NSNotFound, length: 0)); v.insertText("ab", replacementRange: NSRange(location: NSNotFound, length: 0)); v.setCaret(EditorPosition(line: 0, column: 1)); notes = []; let e = ev(code, f); if front { w.sendEvent(e); spin(0.05) } else { v.keyDown(with: e); spin(0.01) }; return "文字「\(show(e.characters ?? ""))」 → 「\(show(d.editor.text))」 カーソル \(v.caret.line + 1):\(v.caret.column + 1) \(notes)" }
out("== Caps Lock で文字"); for (n, c) in [("a", kVK_ANSI_A), ("z", kVK_ANSI_Z), ("1", kVK_ANSI_1), (";", kVK_ANSI_Semicolon)] { out("  \(n)：ふつう \(press(c)) ／Caps \(press(c, .maskAlphaShift)) ／Caps＋⇧ \(press(c, [.maskAlphaShift, .maskShift]))") }
out("== Caps Lock で ⌘ のキー（割り当て表の全部）"); var bad = 0, all = 0
for code in 0..<127 { for m in [CGEventFlags.maskCommand, [.maskCommand, .maskShift], [.maskCommand, .maskAlternate], [.maskCommand, .maskShift, .maskAlternate], [], .maskShift, .maskAlternate] as [CGEventFlags] {
    let a = KeyCommands.command(for: ev(code, m)), b = KeyCommands.command(for: ev(code, [m, .maskAlphaShift])); all += 1; if a != b { bad += 1; out("  ★ \(code) \(m.rawValue)：\(a) → Caps \(b)") } } }
out("  \(all) 通り、違い \(bad)")
out("== テンキー"); for (n, c) in [("0", kVK_ANSI_Keypad0), ("5", kVK_ANSI_Keypad5), (".", kVK_ANSI_KeypadDecimal), ("+", kVK_ANSI_KeypadPlus), ("-", kVK_ANSI_KeypadMinus), ("*", kVK_ANSI_KeypadMultiply), ("/", kVK_ANSI_KeypadDivide), ("=", kVK_ANSI_KeypadEquals), ("Enter", kVK_ANSI_KeypadEnter), ("Clear", kVK_ANSI_KeypadClear), ("JIS ,", kVK_JIS_KeypadComma)] {
    out("  \(n)：\(press(c, .maskNumericPad))  ⌘ 付きの命令 \(KeyCommands.command(for: ev(c, [.maskCommand, .maskNumericPad])))  ⇧ \(press(c, [.maskNumericPad, .maskShift]))") }
out("== ⏎ と いろいろ"); for (n, c, f) in [("⏎", kVK_Return, []), ("⇧⏎", kVK_Return, .maskShift), ("⌥⏎", kVK_Return, .maskAlternate), ("⌃⏎", kVK_Return, .maskControl), ("⌘⏎", kVK_Return, .maskCommand), ("⇥", kVK_Tab, []), ("⇧⇥", kVK_Tab, .maskShift), ("⌥⇥", kVK_Tab, .maskAlternate), ("⌫", kVK_Delete, []), ("⇧⌫", kVK_Delete, .maskShift), ("⌃⌫", kVK_Delete, .maskControl), ("⌦", kVK_ForwardDelete, .maskSecondaryFn), ("⇧⌦", kVK_ForwardDelete, [.maskSecondaryFn, .maskShift]), ("⌘⌦", kVK_ForwardDelete, [.maskSecondaryFn, .maskCommand]), ("Help/Insert", kVK_Help, .maskSecondaryFn), ("⎋", kVK_Escape, []), ("⇧Space", kVK_Space, .maskShift), ("⌥Space", kVK_Space, .maskAlternate), ("⌃Space", kVK_Space, .maskControl)] as [(String, Int, CGEventFlags)] { out("  \(n)：\(press(c, f))") }
out("== JIS のキー（この Mac のキーボードは JIS：\(KeyCommands.isJISKeyboard)）"); for (n, c) in [("￥", kVK_JIS_Yen), ("_", kVK_JIS_Underscore), ("英数", kVK_JIS_Eisu), ("かな", kVK_JIS_Kana), ("^", kVK_ANSI_Equal), ("@", kVK_ANSI_LeftBracket), ("[", kVK_ANSI_RightBracket), ("]", kVK_ANSI_Backslash), (":", kVK_ANSI_Quote), (";", kVK_ANSI_Semicolon), ("-", kVK_ANSI_Minus), ("半角/全角の位置", kVK_ANSI_Grave), ("ISO", kVK_ISO_Section)] {
    out("  \(n)：\(press(c)) ／⇧ \(press(c, .maskShift)) ／⌥ \(press(c, .maskAlternate)) ／⌘ \(KeyCommands.command(for: ev(c, .maskCommand))) ⇧⌘ \(KeyCommands.command(for: ev(c, [.maskCommand, .maskShift])))") }
out("== テンキー Enter"); for (n, f) in [("そのまま", []), ("⇧", .maskShift), ("⌥", .maskAlternate), ("⌃", .maskControl), ("⌘", .maskCommand)] as [(String, CGEventFlags)] { out("  \(n)：\(press(kVK_ANSI_KeypadEnter, f))") }
if CommandLine.arguments.contains("all") {	// 割り当てのないキー全部 × 修飾キー：見えない制御文字・私用領域の字が入らないか
    out("== 全部のキー（命令のあるキーは除く）で、制御文字が入るもの"); var n = 0
    for code in 0..<128 { for (name, f) in [("", []), ("⇧", .maskShift), ("⌥", .maskAlternate), ("⌃", .maskControl), ("⌃⇧", [.maskControl, .maskShift]), ("⌃⌥", [.maskControl, .maskAlternate]), ("⇧⌥", [.maskShift, .maskAlternate]), ("⌃⇧⌥", [.maskControl, .maskShift, .maskAlternate]), ("⌘⌃", [.maskCommand, .maskControl])] as [(String, CGEventFlags)] {
        for (extra, g) in [("", []), ("fn ", .maskSecondaryFn), ("テンキー ", .maskNumericPad)] as [(String, CGEventFlags)] {
            let flags = f.union(g); guard KeyCommands.command(for: ev(code, flags)) == 0, ![kVK_CapsLock, kVK_Function, kVK_Control, kVK_RightControl, kVK_Shift, kVK_RightShift, kVK_Option, kVK_RightOption, kVK_Command, kVK_RightCommand, kVK_VolumeUp, kVK_VolumeDown, kVK_Mute].contains(code) else { continue }
            let r = press(code, flags); n += 1; let t = d.editor.text; if t.unicodeScalars.contains(where: { ($0.value < 0x20 && ![9, 10, 13].contains($0.value)) || $0.value == 0x7f || (0xE000...0xF8FF).contains($0.value) }) { out("  ★ \(extra)\(name) キー \(code)：\(r)") } } } }
    out("  \(n) 通り")
}
d.updateChangeCount(.changeCleared); d.close(); finishHost()
