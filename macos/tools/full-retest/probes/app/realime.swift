import AppKit
import EditorBridge
import Carbon.HIToolbox
// realime <ja|zh|abc> <最初の種> <件数> <秒>：★本物の前面の App として動き、macOS の本物の入力メソッド（日本語ローマ字入力・簡体字ピンイン）に
// でたらめな順番でキーを渡して、1 打ごとに確かめる：変換している間は本文が変わらない／確定した字は選んでいた所にだけ入る／markedRange・firstRect が正しい／
// 全部元に戻すと最初の本文／ときどき「今の画面」と「全部描き直した画面」。選択・矩形選択・上書き・分割・折り返し・インクリメンタルサーチ・マウス・別の窓口・再変換（⌃⇧R）も混ぜる。
// 打った語が入力メソッドの学習に入るので、GitHub の機械でだけ使う（ほかでは止まる。abc は入力メソッドを使わない練習なので、どこでも動く）
// realime more|more-zh：変換・再変換の途中で別のことをした（別の行・別の窓口・別のペイン・分割・検索）あと、前の変換が後から出てこないか。同じ手順を NSTextView でもして比べる（GitHub の機械だけ）
// REALIME_ALL=1：乱数の件ごとに、手順の全部を $REALIME_SHOTS に書く。REALIME_PANES=1：分割しているとき、変換中にもう一方のペインも押す（1.0.2 では C50 のため必ず「だめ」になる。直した App で使う）
// realime digits：日本語入力のまま、数値の欄（指定行へジャンプ・タイプ別設定）で 1 2 と打って ⏎ したときに入る字（原版は数値の欄に入ると IME を閉じ、出ると戻す。GitHub の機械だけ）
// realime steps：報告に書いた手順（変換中に別の所を押す・再変換の途中で保存する）を本物の日本語入力で 1 つずつ。打つのは「かな」だけなので、どこでも動く。終わったら入力ソースを戻す
setvbuf(stdout, nil, _IOLBF, 0)
let A = Array(CommandLine.arguments.dropFirst()), lang = A.first ?? "abc", first = A.count > 1 ? Int(A[1])! : 1, count = A.count > 2 ? Int(A[2])! : 5, limit = A.count > 3 ? Double(A[3])! : 50
let ja = lang == "ja" || lang == "steps" || lang == "more" || lang == "digits", zh = lang == "zh" || lang == "more-zh"
guard lang == "abc" || lang == "steps" || NSHomeDirectory().hasPrefix("/Users/runner") else { print("この Mac の入力メソッドの学習に入るので動かしません"); exit(2) }
struct RNG: RandomNumberGenerator { var s: UInt64; mutating func next() -> UInt64 { s = s &* 6364136223846793005 &+ 1442695040888963407; var x = s; x ^= x >> 33; x = x &* 0xff51afd7ed558ccd; x ^= x >> 33; return x } }
func pump(_ s: TimeInterval) { let e = Date().addingTimeInterval(s); while Date() < e { if let ev = NSApp.nextEvent(matching: .any, until: Date().addingTimeInterval(0.005), inMode: .default, dequeue: true) { NSApp.sendEvent(ev) } } }
keepClipboardAway(); keepBrowserAway(); keepPanelsAway()
let home = FileManager.default.temporaryDirectory.appendingPathComponent("probe8-inproc-\(getpid())"); try? FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
setenv("HOME", home.path, 1); EditorTextView.registerInputDefaults(); UserDefaults.standard.register(defaults: ["NSTreatUnknownArgumentsAsOpen": "NO"]); _ = NSApplication.shared; NSApp.setActivationPolicy(.regular)
precondition(EditorCore.startup()); EditorCore.useCoreTextMeasurement(); _ = BundledFonts.register(); EditorTextView.resetFont(); WindowSizeMemory.isEnabled = false; _ = SakuraDocumentController()
NSApp.mainMenu = MainMenuBuilder.build(installingAppMenus: false); NSApp.finishLaunching(); NSApp.activate(ignoringOtherApps: true)
forceScrollers(.legacy)	// 消えていくスクロールバーを「描き残し」と間違えない
LaunchOptions.registerDefaults(); var beeps = 0; EditorTextView.messageHandler = { _ in beeps += 1 }; EditorTextView.selectImeTarget = { _ in }; EditorTextView.caretBlinks = { _ in false }; LastWindowCheck.terminate = { }

// 入力メソッドを使えるようにする（GitHub の機械には初めは入っていない）
func find(_ id: String) -> TISInputSource? { (TISCreateInputSourceList([kTISPropertyInputSourceID as String: id] as CFDictionary, true)?.takeRetainedValue() as? [TISInputSource])?.first }
let ids = ja ? ["com.apple.inputmethod.Kotoeri.RomajiTyping", "com.apple.inputmethod.Kotoeri.RomajiTyping.Japanese"] : zh ? ["com.apple.inputmethod.SCIM", "com.apple.inputmethod.SCIM.ITABC"] : ["com.apple.keylayout.ABC"]
let saved = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue()
for id in ids { if let s = find(id) { let on = TISGetInputSourceProperty(s, kTISPropertyInputSourceIsEnabled).map { CFBooleanGetValue(Unmanaged<CFBoolean>.fromOpaque($0).takeUnretainedValue()) } ?? false; print("\(id) \(on ? "もう使える" : "使えるようにする \(TISEnableInputSource(s))")") } else { print("\(id) が見つからない") } }
func select() { if let s = find(ids.last!) { TISSelectInputSource(s) }; view.inputContext?.selectedKeyboardInputSource = ids.last! }

func open(_ text: String) -> SakuraDocument {
    let f = home.appendingPathComponent("ime-\(Int.random(in: 0..<1_000_000)).txt"); try! Data(text.utf8).write(to: f)
    let d = try! SakuraDocument(contentsOf: f, ofType: "public.plain-text"); NSDocumentController.shared.addDocument(d); d.makeWindowControllers(); d.showWindows(); pump(0.2); return d
}
let other = open("other window\n"); other.editorWindowController!.window!.setFrame(NSRect(x: 720, y: 120, width: 420, height: 300), display: true)
let doc = open("x\n"), controller = doc.editorWindowController!, w = controller.window!; w.setFrame(NSRect(x: 30, y: 120, width: 660, height: 460), display: true); w.makeKeyAndOrderFront(nil)
var view: EditorTextView { controller.textView }
w.makeFirstResponder(view); pump(1); select(); view.inputContext?.deactivate(); view.inputContext?.activate(); pump(1)
out("前面 \(NSApp.isActive) キー窓口 \(w.isKeyWindow) 入力ソース \(view.inputContext?.selectedKeyboardInputSource ?? "?")")

let source = CGEventSource(stateID: .hidSystemState)
func key(_ code: Int, _ f: CGEventFlags = [], wait: Double = 0.03) {
    for down in [true, false] { let c = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(code), keyDown: down)!; c.flags = f; if let e = NSEvent(cgEvent: c) { NSApp.sendEvent(e) } }; pump(wait)
}
let codes: [Character: Int] = ["a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9, "b": 11, "q": 12, "w": 13, "e": 14, "r": 15, "y": 16, "t": 17, "1": 18, "2": 19, "3": 20, "0": 29, "o": 31, "u": 32, "i": 34, "p": 35, "l": 37, "j": 38, "k": 40, "n": 45, "m": 46, "-": 27, ",": 43, ".": 47, "/": 44, ";": 41]
func type(_ s: String) { for c in s { key(codes[c]!) } }
func click(_ p: NSPoint, clicks: Int = 1, on target: EditorTextView? = nil) {
    let at = (target ?? view).convert(p, to: nil)
    func e(_ t: NSEvent.EventType) -> NSEvent { NSEvent.mouseEvent(with: t, location: at, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: clicks, pressure: 1)! }
    NSApp.postEvent(e(.leftMouseUp), atStart: false); NSApp.sendEvent(e(.leftMouseDown)); pump(0.05)
}
func vis(_ s: String) -> String { s.replacingOccurrences(of: "\r", with: "␍").replacingOccurrences(of: "\n", with: "␊").replacingOccurrences(of: "\t", with: "⇥") }
/// 未確定の文字と、選んでいる文節（入力ソースは後から変換も文節も変える）
func composition() -> String { "\(marked())\(view.selectedRange())\(view.markedRange())" }
func marked() -> String { view.hasMarkedText() ? view.attributedSubstring(forProposedRange: view.markedRange(), actualRange: nil)?.string ?? "?" : "" }

// 画面（この窓口だけ）を撮って比べる
typealias Capture = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
let capture = unsafeBitCast(dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage")!, to: Capture.self)
struct Shot { var px: [UInt32], w: Int, h: Int, image: CGImage }
func shot() -> Shot? {
    guard let i = capture(.null, 8, UInt32(w.windowNumber), 1 | 8)?.takeRetainedValue(), i.width > 1 else { return nil }; var px = [UInt32](repeating: 0, count: i.width * i.height)
    px.withUnsafeMutableBytes { b in CGContext(data: b.baseAddress, width: i.width, height: i.height, bitsPerComponent: 8, bytesPerRow: i.width * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.draw(i, in: CGRect(x: 0, y: 0, width: i.width, height: i.height)) }
    return Shot(px: px, w: i.width, h: i.height, image: i)
}
func settled() -> Shot? { var last: Shot?; for _ in 0..<20 { w.displayIfNeeded(); CATransaction.flush(); pump(0.03); guard let n = shot() else { return nil }; if let l = last, l.w == n.w, l.h == n.h, l.px == n.px { return n }; last = n }; return nil }
func redrawAll(_ v: NSView) { v.needsDisplay = true; v.subviews.forEach(redrawAll) }
func unlike(_ a: Shot, _ b: Shot) -> (Int, String) {
    var n = 0, x0 = Int.max, x1 = -1, y0 = Int.max, y1 = -1
    for y in 0..<a.h { for x in 0..<a.w { let u = a.px[y * a.w + x], v = b.px[y * a.w + x]; if u == v { continue }; let far = max(abs(Int(u & 255) - Int(v & 255)), abs(Int(u >> 8 & 255) - Int(v >> 8 & 255)), abs(Int(u >> 16 & 255) - Int(v >> 16 & 255))); if far > 24 { n += 1; x0 = min(x0, x); x1 = max(x1, x); y0 = min(y0, y); y1 = max(y1, y) } } }
    return (n, n == 0 ? "" : "\(x0),\(y0)〜\(x1),\(y1)")
}
func save(_ s: Shot, _ name: String) { let dir = URL(fileURLWithPath: ProcessInfo.processInfo.environment["REALIME_SHOTS"] ?? NSTemporaryDirectory()); try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true); try? NSBitmapImageRep(cgImage: s.image).representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent(name + ".png")) }

if lang == "digits" {
    var bad = 0; func subs(_ v: NSView) -> [NSView] { [v] + v.subviews.flatMap(subs) }
    view.insertText((1...30).map { "line \($0)" }.joined(separator: "\n"), replacementRange: NSRange(location: NSNotFound, length: 0)); view.setCaret(EditorPosition(line: 4, column: 0)); pump(0.2)
    func now() -> String { NSTextInputContext.current?.selectedKeyboardInputSource ?? "?" }
    func typeDigits(_ field: NSTextField, _ what: String) -> String {
        field.window!.makeFirstResponder(field); pump(0.3); let atEntry = now(); field.selectText(nil); type("12"); pump(0.4)
        let e = field.currentEditor() as? NSTextView, m = e?.hasMarkedText() == true ? "未確定「\((e!.string as NSString).substring(with: e!.markedRange()))」" : "変換中でない"
        if e?.hasMarkedText() == true { key(kVK_Return, wait: 0.3) }
        let v = field.stringValue; out("\(what)：欄に入ったときの入力ソース \(atEntry)、1 2 と打つ → \(m)、⏎ → 「\(v)」（\(v.unicodeScalars.map { String($0.value, radix: 16) }.joined(separator: " "))）"); return v
    }
    select(); pump(0.5); out("本文の入力ソース \(now())")
    view.showJumpDialog(nil); pump(1); var says: [String] = []; EditorTextView.messageHandler = { says.append($0 ?? "") }
    if let content = JumpDialogController.shared.content, let f = subs(content).first(where: { $0.accessibilityIdentifier() == "jumpLine" }) as? NSTextField {
        let v = typeDigits(f, "指定行へジャンプの行番号"); if let i = shot() { save(i, "digits-jump") }; (subs(content).first { $0.accessibilityIdentifier() == "jumpOK" } as? NSButton)?.performClick(nil); pump(0.8)	// ⏎ は NSApp.currentEvent を見るので、ここから送っても「ジャンプ」が押されない
        let line = view.caret.line + 1; if line != 12 { bad += 1 }; out("\(line == 12 ? "OK" : "NG") 「\(v)」でジャンプ → \(line) 行目（12 行目へ行くはず）、メッセージ \(says.isEmpty ? "なし" : says.joined(separator: " / "))")
        if let sheet = w.attachedSheet { w.endSheet(sheet); pump(0.5) }
    } else { bad += 1; out("！行番号の欄がない") }
    // 設定の数値の欄（PropPage）：印刷ページ設定の「行送り」等と同じ部品
    if let dialog = PrintSettingDialog(currentIndex: 0, lineNumberColumns: 4) {
        let p = NSPanel(contentRect: dialog.page.view.frame, styleMask: [.titled], backing: .buffered, defer: false); p.isReleasedWhenClosed = false; p.contentView = dialog.page.view; p.makeKeyAndOrderFront(nil); pump(0.5)
        NSTextInputContext.current?.selectedKeyboardInputSource = ids.last!; if let s = find(ids.last!) { TISSelectInputSource(s) }; pump(0.3)
        if let f = dialog.page.control("IDC_EDIT_MARGINTY") as? NSTextField { let before = f.stringValue, v = typeDigits(f, "印刷ページ設定の余白（上）"); let n = dialog.page.int("IDC_EDIT_MARGINTY"); if n != 12 { bad += 1 }; out("\(n == 12 ? "OK" : "NG") 前 \(before) → 打った後の欄「\(v)」、読んだ値 \(n)（12 のはず）") }
        p.orderOut(nil)
    }
    out("だめ \(bad)"); if let saved { TISSelectInputSource(saved) }; for d in [doc, other] { d.updateChangeCount(.changeCleared); d.close() }; finishHost()
}
if lang == "steps" {
    var bad = 0; defer { }
    func fresh(_ t: String) { if view.isearch.isActive { view.isearchExit() }; view.unmarkText(); view.selectAll(nil); view.insertText("", replacementRange: NSRange(location: NSNotFound, length: 0)); doc.editor.insertMode = true; view.insertText(t, replacementRange: NSRange(location: NSNotFound, length: 0)); w.makeKeyAndOrderFront(nil); w.makeFirstResponder(view); select(); pump(0.2) }
    func free(_ on: Bool) { _ = EditorCore.setCommonSetting(on ? "1" : "0", section: "Common", key: "bIsFreeCursorMode"); NotificationCenter.default.post(name: EditorTextView.commonSettingsDidChangeNotification, object: nil) }
    func done() { for _ in 0..<4 where view.hasMarkedText() { key(kVK_Return, wait: 0.1) } }
    func at(_ line: Int) -> NSPoint { NSPoint(x: view.textOriginX + 2, y: view.lineTop(line) + 3) }
    let P = { (l: Int, c: Int) in EditorPosition(line: l, column: c) }
    let cases: [(String, () -> Void)] = [("ふつう", { view.setCaret(P(1, 3)) }), ("選択", { view.setSelection(from: P(1, 1), to: P(1, 4)) }), ("矩形選択", { view.setBoxSelection(EditorBoxRange(top: 0, bottom: 2, left: Int(2 * view.charWidth), right: Int(4 * view.charWidth))) }),
        ("上書きモード", { doc.editor.insertMode = false; view.setCaret(P(1, 3)) }), ("行末より右（フリーカーソル）", { view.setCaretLayout(EditorLayoutPosition(line: 1, x: 20 * Int(view.charWidth))) })]
    for (name, prepare) in cases {
        var texts: [String] = [], seenMark = ""
        for click_ in [false, true] { free(name.contains("フリー")); fresh("abcdefgh\nabcdefgh\nabcdefgh\n"); prepare(); pump(0.1); type("kana"); pump(0.4); seenMark += "「\(marked())」"; if click_ { click(at(2)); pump(0.3) } else { done() }; texts.append(doc.editor.text); done() }
        let same = texts[0] == texts[1]; if !same { bad += 1 }; out("\(same ? "　同じ" : "★違う") 変換中に別の行を押す・\(name)：未確定 \(seenMark)、⏎ で確定「\(vis(texts[0]))」、押して確定「\(vis(texts[1]))」")
    }
    free(false)
    let body = "あいう\nかな\nさしす\nかな\n"; fresh(body); view.setCaret(P(0, 0)); _ = CommandTable.perform(30981, from: view); pump(0.3)
    type("ka"); pump(0.4); let first_ = marked(); done(); pump(0.3); let hit = view.selectedRange(); type("na"); pump(0.4); let second = marked(); if let i = shot() { save(i, "steps-isearch-1") }; click(at(2)); pump(0.4); if let i = shot() { save(i, "steps-isearch-2") }
    let after = doc.editor.text; if after != body { bad += 1 }; out("\(after == body ? "　変わらない" : "★本文が変わった") インクリメンタルサーチ中に変換中のまま押す：未確定「\(first_)」→ 見つけた所 \(hit) → 未確定「\(second)」→ 押した後「\(vis(after))」"); done(); if view.isearch.isActive { view.isearchExit() }
    for (name, prepare) in [("再変換の途中", { view.setSelection(from: P(0, 6), to: P(0, 8)); key(kVK_ANSI_R, [.maskControl, .maskShift], wait: 0.6) }), ("ふつうの変換の途中", { view.setCaret(P(0, 6)); type("kana"); pump(0.4) })] as [(String, () -> Void)] {
        let text = "apple かな cherry\n"; fresh(text); prepare(); let m = marked(), before = doc.editor.text; key(kVK_ANSI_S, .maskCommand, wait: 0.6); let file = (try? String(contentsOf: doc.fileURL!, encoding: .utf8)) ?? "読めない"; let still = view.hasMarkedText(); done(); let end = doc.editor.text
        let ok = file.contains("かな"); if !ok { bad += 1 }; out("\(ok ? "　残る" : "★ファイルに言葉がない") \(name)に ⌘S：未確定「\(m)」、そのときの本文「\(vis(before))」、ファイル「\(vis(file))」、まだ変換中 \(still)、確定した後の本文「\(vis(end))」、変更あり \(doc.editor.isModified)")
    }
    if let saved { TISSelectInputSource(saved) }; pump(0.3); out("だめ \(bad)、入力ソース \(TISCopyCurrentKeyboardInputSource().map { Unmanaged<CFString>.fromOpaque(TISGetInputSourceProperty($0.takeRetainedValue(), kTISPropertyInputSourceID)).takeUnretainedValue() as String } ?? "?")")
    for d in [doc, other] { d.updateChangeCount(.changeCleared); d.close() }; finishHost()
}
let words = zh ? ["nihao", "zhongwen", "shurufa", "jintiantianqihenhao", "wo", "a", "xian", "ceshi", "n", "zh", "123", ",", "."] : ["nihongo", "kyouhaiitenkidesu", "watashi", "a", "ka", "tesuto", "konnnichiha", "toukyouto", "nn", "kyo", "n", "sh", "123", "-", ",", ".", "sakuraeditor", "dekirudakenagaibunnwoutte"]
let lines = ["apple banana", "日本語の文章です。", "\tタブのある行", "", "e\u{301}😀𠮷野家", "ｱｲｳ ABC", "最後の行", "int main() {", "    return 0;", "}"]
/// 入力ソースが本文の位置を指定して呼んだもの（ふだんは指定しない。再変換などで使う）を手順に残す
var calls: [String] = []
var asked: NSRange?	// 入力ソースが指定した範囲（再変換・「かな」の二度押しは、選んでいる所の前の字を変換に戻す）
func ask(_ r: NSRange) { asked = asked.map { NSUnionRange($0, r) } ?? r }
do {
    let shown: (Any) -> String = { ($0 as? NSAttributedString)?.string ?? "\($0)" }
    let s1 = #selector(NSTextInputClient.insertText(_:replacementRange:)), m1 = class_getInstanceMethod(EditorTextView.self, s1)!
    let old1 = unsafeBitCast(method_getImplementation(m1), to: (@convention(c) (AnyObject, Selector, Any, NSRange) -> Void).self)
    let new1: @convention(block) (AnyObject, Any, NSRange) -> Void = { o, t, r in if r.location != NSNotFound { calls.append("insertText「\(shown(t))」\(r)"); ask(r) }; old1(o, s1, t, r) }
    method_setImplementation(m1, imp_implementationWithBlock(new1))
    let s2 = #selector(NSTextInputClient.setMarkedText(_:selectedRange:replacementRange:)), m2 = class_getInstanceMethod(EditorTextView.self, s2)!
    let old2 = unsafeBitCast(method_getImplementation(m2), to: (@convention(c) (AnyObject, Selector, Any, NSRange, NSRange) -> Void).self)
    let new2: @convention(block) (AnyObject, Any, NSRange, NSRange) -> Void = { o, t, q, r in if r.location != NSNotFound { calls.append("setMarkedText「\(shown(t))」\(r)"); ask(r) }; old2(o, s2, t, q, r) }
    method_setImplementation(m2, imp_implementationWithBlock(new2))
}
if lang.hasPrefix("more") {
    typealias V = NSView & NSTextInputClient
    let body = "int main() {\nabcdefgh\nabcdefgh\n", W = ja ? "kana" : "nihao"
    let tw = NSWindow(contentRect: NSRect(x: 60, y: 140, width: 600, height: 400), styleMask: [.titled, .closable], backing: .buffered, defer: false); tw.isReleasedWhenClosed = false; tw.title = "NSTextView"
    let scroll = NSTextView.scrollableTextView(); scroll.frame = tw.contentView!.bounds; tw.contentView!.addSubview(scroll); let tv = scroll.documentView as! NSTextView; tv.isRichText = false; tv.font = .systemFont(ofSize: 14); tv.allowsUndo = true
    var editor = true, trace: [String] = []
    var win: NSWindow { editor ? w : tw }; var v: V { editor ? view : tv }
    func text() -> String { if editor { return doc.editor.text }; let s = tv.string as NSString; return tv.hasMarkedText() ? s.replacingCharacters(in: tv.markedRange(), with: "") : s as String }
    func marks() -> String { editor ? controller.panes.enumerated().compactMap { $1.hasMarkedText() ? "\($0 == controller.panes.firstIndex { $0 === view } ? "" : "隠れたペイン：")\($1.attributedSubstring(forProposedRange: $1.markedRange(), actualRange: nil)?.string ?? "?")" : nil }.joined(separator: "、") : tv.hasMarkedText() ? (tv.string as NSString).substring(with: tv.markedRange()) : "" }
    func note(_ s: String) { let c = calls.isEmpty ? "" : "《\(calls.map(vis).joined(separator: "、"))》"; calls = []; trace.append("\(s)\(c)⟨\(marks().isEmpty ? "" : "未確定 \(marks())、")「\(vis(text()))」⟩") }
    func start(_ from: Int, _ to: Int) {
        if editor { if view.isearch.isActive { view.isearchExit() }; for p in controller.panes where p.hasMarkedText() { p.unmarkText(); p.inputContext?.discardMarkedText() }; if controller.splitState.rows > 1 { controller.toggleSplit(31310) }
            view.selectAll(nil); view.insertText("", replacementRange: NSRange(location: NSNotFound, length: 0)); doc.editor.insertMode = true; view.insertText(body, replacementRange: NSRange(location: NSNotFound, length: 0)) }
        else { tv.unmarkText(); tv.inputContext?.discardMarkedText(); tv.string = body }
        win.makeKeyAndOrderFront(nil); win.makeFirstResponder(v); pump(0.2); TISSelectInputSource(find(ids.last!)!); v.inputContext?.selectedKeyboardInputSource = ids.last!; pump(0.2); calls = []; trace = []
        if editor { let a = view.position(ofOffset: from), b = view.position(ofOffset: to); view.setCaret(a); if from != to { view.setSelection(from: a, to: b) } } else { tv.setSelectedRange(NSRange(location: from, length: to - from)) }
    }
    func put(_ s: String) { type(s); pump(0.4); note("打つ「\(s)」") }
    func hit(_ code: Int, _ name: String, _ f: CGEventFlags = []) { key(code, f, wait: 0.3); note(name) }
    func press(_ at: V, _ offset: Int, _ name: String) {	// offset は変換中の字を除いた本文の位置
        let m = at.hasMarkedText() && at.markedRange().location <= offset ? at.markedRange().length : 0, r = at.firstRect(forCharacterRange: NSRange(location: offset + m, length: 0), actualRange: nil), p = win.convertPoint(fromScreen: NSPoint(x: r.minX + 1, y: r.midY))
        func e(_ t: NSEvent.EventType) -> NSEvent { NSEvent.mouseEvent(with: t, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: win.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)! }
        NSApp.postEvent(e(.leftMouseUp), atStart: false); NSApp.sendEvent(e(.leftMouseDown)); pump(0.3); note(name)
    }
    func away() { other.editorWindowController!.window!.makeKeyAndOrderFront(nil); pump(0.3); note("別の窓口へ"); win.makeKeyAndOrderFront(nil); win.makeFirstResponder(v); pump(0.3); note("戻る") }
    func ret() { hit(kVK_Return, "⏎") }; func esc() { hit(kVK_Escape, "Esc") }; func again() { hit(kVK_ANSI_R, "再変換 ⌃⇧R", [.maskControl, .maskShift]) }
    func split() { controller.toggleSplit(31310); pump(0.3); note("上下に分割 \(controller.splitState.rows)") }
    func panes() -> [EditorTextView] { controller.panes.filter { !$0.isHiddenOrHasHiddenAncestor && $0.visibleRect.height > 10 } }
    func isearch() { _ = CommandTable.perform(30981, from: view); pump(0.2); note("インクリメンタルサーチ") }
    func space(_ n: Int) { for i in 1...n { hit(kVK_Space, "空白 \(i)") } }
    /// 「検索」のような小さい窓口（入力欄 1 つ）。NSTextView の側でも同じことができるように、macOS の部品だけで作る
    let small = NSPanel(contentRect: NSRect(x: 200, y: 300, width: 300, height: 60), styleMask: [.titled, .closable], backing: .buffered, defer: false); small.isReleasedWhenClosed = false; small.title = "入力欄"
    let field = NSTextField(frame: NSRect(x: 20, y: 18, width: 260, height: 24)); small.contentView!.addSubview(field)
    func visit(_ keys: [(Int, String)]) {
        field.stringValue = ""; small.makeKeyAndOrderFront(nil); small.makeFirstResponder(field); pump(0.4); note("入力欄へ（キー窓口 \(NSApp.keyWindow === small)）"); for (c, n) in keys { key(c, wait: 0.3); note("入力欄で \(n)「\(field.currentEditor()?.string ?? field.stringValue)」") }
        small.orderOut(nil); win.makeKeyAndOrderFront(nil); win.makeFirstResponder(v); pump(0.3); note("戻る")
    }
    let both: [(String, Int, Int, () -> Void)] = [
        ("変換中に別の行を押す", 16, 16, { put(W); press(v, 22, "3 行目を押す"); put("a"); ret(); ret() }),
        ("変換中に別の窓口へ", 16, 16, { put(W); away(); put("a"); ret(); ret() }),
        ("変換（空白 1 回）中に別の行を押す", 16, 16, { put(W); space(1); press(v, 22, "3 行目を押す"); put("a"); ret(); ret() }),
        ("変換（空白 2 回）中に別の行を押す", 16, 16, { put(W); space(2); press(v, 22, "3 行目を押す"); put("a"); ret(); ret() }),
        ("変換（空白 2 回）中に別の窓口へ、戻って ⏎", 16, 16, { put(W); space(2); away(); ret(); put("a"); ret(); ret() }),
        ("変換中に入力欄へ、戻って打つ", 16, 16, { put(W); visit([]); put("a"); ret(); ret() }),
        ("変換中に入力欄へ、Esc、戻って打つ", 16, 16, { put(W); visit([(kVK_Escape, "Esc")]); put("a"); ret(); ret() }),
        ("変換中に入力欄へ、打って ⏎、戻って打つ", 16, 16, { put(W); visit([(kVK_ANSI_K, "k"), (kVK_ANSI_A, "a"), (kVK_Return, "⏎")]); put("a"); ret(); ret() }),
        ("変換（空白 2 回）中に入力欄へ、Esc、戻って ⏎", 16, 16, { put(W); space(2); visit([(kVK_Escape, "Esc")]); ret(); put("a"); ret(); ret() }),
        ("変換中に別の窓口へ、戻って ⏎", 16, 16, { put(W); away(); ret(); put("a"); ret(); ret() }),
        ("変換中に Esc 2 回", 16, 16, { put(W); esc(); esc(); put("a"); ret(); ret() }),
        ("再変換、Esc 2 回、別の窓口へ", 0, 3, { again(); esc(); esc(); away(); put("a"); ret(); ret(); away() }),
        ("再変換、⌫、別の窓口へ", 0, 3, { again(); hit(kVK_Delete, "⌫"); away(); put("a"); ret(); ret(); away() }),
        ("再変換、⌫ 4 回、打って ⏎、別の窓口へ", 0, 3, { again(); for _ in 0..<4 { hit(kVK_Delete, "⌫") }; put("a"); ret(); ret(); away() }),
        ("再変換、別の行を押す", 0, 3, { again(); press(v, 22, "3 行目を押す"); put("a"); ret(); ret(); away() }),
        ("再変換、別の窓口へ", 0, 3, { again(); away(); put("a"); ret(); ret(); away() }),
        ("再変換、⏎、別の窓口へ", 0, 3, { again(); ret(); away(); put("a"); ret(); ret(); away() }),
        ("再変換、打って ⏎、別の窓口へ", 0, 3, { again(); put("a"); ret(); ret(); away() }),
        ("再変換、⌫、別の行を押して打つ、別の窓口へ", 0, 3, { again(); hit(kVK_Delete, "⌫"); press(v, 19, "3 行目を押す"); put("a"); away(); ret(); ret() })]
    let mine: [(String, Int, Int, () -> Void)] = [
        ("分割：上で変換中に下を押す", 16, 16, { split(); let p = panes(); guard p.count == 2 else { note("ペイン \(p.count)"); return }; press(p[0], 16, "上を押す"); put(W); press(p[1], 22, "下の 3 行目を押す"); put("a"); ret(); ret(); press(p[0], 0, "上の先頭を押す"); put("a"); ret(); ret() }),
        ("分割：上で変換（空白 1 回）中に下を押す", 16, 16, { split(); let p = panes(); guard p.count == 2 else { note("ペイン \(p.count)"); return }; press(p[0], 16, "上を押す"); put(W); space(1); press(p[1], 22, "下の 3 行目を押す"); put("a"); ret(); ret(); press(p[0], 0, "上の先頭を押す"); put("a"); ret(); ret() }),
        ("分割：上で変換（空白 2 回）中に下を押す", 16, 16, { split(); let p = panes(); guard p.count == 2 else { note("ペイン \(p.count)"); return }; press(p[0], 16, "上を押す"); put(W); space(2); press(p[1], 22, "下の 3 行目を押す"); put("a"); ret(); ret(); press(p[0], 0, "上の先頭を押す"); put("a"); ret(); ret() }),
        ("分割：下で変換（空白 2 回）中に上を押す", 16, 16, { split(); let p = panes(); guard p.count == 2 else { note("ペイン \(p.count)"); return }; press(p[1], 16, "下を押す"); put(W); space(2); press(p[0], 22, "上の 3 行目を押す"); put("a"); ret(); ret(); press(p[1], 0, "下の先頭を押す"); put("a"); ret(); ret() }),
        ("分割：上で再変換中に下を押す", 16, 16, { split(); let p = panes(); guard p.count == 2 else { note("ペイン \(p.count)"); return }; press(p[0], 0, "上を押す"); view.setSelection(from: view.position(ofOffset: 0), to: view.position(ofOffset: 3)); pump(0.1); again(); press(p[1], 22, "下の 3 行目を押す"); put("a"); ret(); ret(); press(p[0], 0, "上の先頭を押す"); put("a"); ret(); ret() }),
        ("変換（空白 2 回）中に分割する", 16, 16, { put(W); space(2); split(); put("a"); ret(); ret() }),
        ("変換中に ⌘S", 16, 16, { put(W); hit(kVK_ANSI_S, "⌘S（ファイル「\(vis((try? String(contentsOf: doc.fileURL!, encoding: .utf8)) ?? "?"))」）", .maskCommand); note("保存した後のファイル「\(vis((try? String(contentsOf: doc.fileURL!, encoding: .utf8)) ?? "?"))」"); put("a"); ret(); ret() }),
        ("分割：下で変換中に分割をやめる", 16, 16, { split(); let p = panes(); guard p.count == 2 else { note("ペイン \(p.count)"); return }; press(p[1], 16, "下を押す"); put(W); split(); put("a"); ret(); ret(); split(); put("a"); ret(); ret() }),
        ("分割：上で変換中に分割をやめる", 16, 16, { split(); let p = panes(); guard p.count == 2 else { note("ペイン \(p.count)"); return }; press(p[0], 16, "上を押す"); put(W); split(); put("a"); ret(); ret() }),
        ("変換中に分割する", 16, 16, { put(W); split(); put("a"); ret(); ret() }),
        ("インクリメンタルサーチで変換中に押す", 0, 0, { isearch(); put(W); press(v, 22, "3 行目を押す"); put("a"); ret(); ret() }),
        ("インクリメンタルサーチで変換中に Esc", 0, 0, { isearch(); put(W); esc(); esc(); esc(); put("a"); ret(); ret() }),
        ("インクリメンタルサーチで変換中に別の窓口へ", 0, 0, { isearch(); put(W); away(); put("a"); ret(); ret() }),
        ("インクリメンタルサーチで変換中にもう一度 ⌃I の機能", 0, 0, { isearch(); put(W); isearch(); put("a"); ret(); ret() }),
        ("変換中に検索を選ぶ（開かない決まり）", 16, 16, { put(W); _ = CommandTable.perform(30901, from: view); pump(0.6); note("検索の窓口 \(NSApp.keyWindow?.title ?? "なし")"); put("a"); ret(); ret() }),
        ("変換中に ⌘A", 16, 16, { put(W); hit(kVK_ANSI_A, "⌘A", .maskCommand); put("a"); ret(); ret() }),
        ("変換中に ⌘Z", 16, 16, { put(W); hit(kVK_ANSI_Z, "⌘Z", .maskCommand); put("a"); ret(); ret() })]
    var differ = 0
    for (name, a, b, run) in both { var results: [String] = []; var traces: [String] = []
        for e in [true, false] { editor = e; start(a, b); run(); results.append(text()); traces.append("    \(e ? "Sakura    " : "NSTextView")：\(trace.joined(separator: " → "))"); if e, let i = shot() { save(i, "more-\(lang)-\(name)") } }
        let same = results[0] == results[1]; if !same { differ += 1 }; out("\(same ? "　同じ" : "★違う") \(name)：Sakura「\(vis(results[0]))」、NSTextView「\(vis(results[1]))」\n\(traces.joined(separator: "\n"))") }
    editor = true; for (name, a, b, run) in mine { start(a, b); run(); if let i = shot() { save(i, "more-\(lang)-\(name)") }; out("　見る \(name)：「\(vis(text()))」\n    \(trace.joined(separator: " → "))") }
    if let saved { TISSelectInputSource(saved) }; pump(0.3); out("違う \(differ)"); tw.orderOut(nil); for d in [doc, other] { d.updateChangeCount(.changeCleared); d.close() }; finishHost()
}
/// 見えているペイン（隠れたペインは、実際の App では作業中にならない。12-29 までは隠れたペインも選んでいて、そのための「だめ」が出ていた）
func seenPanes() -> [EditorTextView] { controller.panes.filter { !$0.isHiddenOrHasHiddenAncestor && $0.visibleRect.height > 10 } }
let bothPanes = ProcessInfo.processInfo.environment["REALIME_PANES"] != nil
let start = Date(); var ops = 0, bad = 0, commits = 0, cancels = 0, partial = 0, compares = 0, cases = 0, seen: [String: Int] = [:]
/// want になるまで 1 つずつ元に戻す・やり直す。ならなければ false
func step(_ undo: Bool, until want: String) -> Bool {	// 文字の変わらない 1 手（同じ字を上書きした等）もあるので、できなくなるまで続ける
    for _ in 0..<3000 { if doc.editor.text == want { return true }; guard undo ? view.document.canUndo : view.document.canRedo else { return false }; if undo { view.undoCommand(nil) } else { view.redoCommand(nil) } }; return false
}
func starts(_ t: NSString, _ a: String) -> Bool { a.isEmpty || t.hasPrefix(a) }	// NSString の hasPrefix・hasSuffix は空の文字で false になる
func ends(_ t: NSString, _ a: String) -> Bool { a.isEmpty || t.hasSuffix(a) }

for seed in first..<(first + count) where Date().timeIntervalSince(start) < limit {
    var g = RNG(s: UInt64(seed) &* 0x9E3779B97F4A7C15), log: [String] = []; cases += 1; var dead = false
    func pick<T>(_ a: [T]) -> T { a.randomElement(using: &g)! }
    func fail(_ s: String) { bad += 1; dead = true; out("★種 \(seed) 手 \(log.count)：\(s)\n    手順 \(log.suffix(18).joined(separator: " → "))"); if let i = shot() { save(i, "realime-\(lang)-\(seed)") }
        try? log.joined(separator: "\n").write(to: URL(fileURLWithPath: ProcessInfo.processInfo.environment["REALIME_SHOTS"] ?? NSTemporaryDirectory()).appendingPathComponent("realime-\(lang)-\(seed).txt"), atomically: true, encoding: .utf8) }	// 手順の全部
    // 本文と設定を作り直す
    for p in seenPanes() { w.makeFirstResponder(p); if p.isearch.isActive { p.isearchExit() }; p.inputContext?.discardMarkedText(); p.unmarkText(); pump(0.05) }; view.selectAll(nil); view.insertText("", replacementRange: NSRange(location: NSNotFound, length: 0)); doc.editor.insertMode = true
    let eol = pick(["\n", "\r\n"]); view.insertText((0..<Int.random(in: 1...9, using: &g)).map { _ in pick(lines) }.joined(separator: eol), replacementRange: NSRange(location: NSNotFound, length: 0))
    let begin = doc.editor.text; doc.editor.insertMode = Int.random(in: 0..<4, using: &g) != 0
    if Int.random(in: 0..<3, using: &g) == 0 { _ = CommandTable.perform(pick([31140, 31141, 31142]), from: view) }	// 折り返しの方法
    let split = Int.random(in: 0..<4, using: &g) == 0; if split != (controller.splitState.rows > 1) { controller.toggleSplit(31310) }
    w.makeKeyAndOrderFront(nil); let pane = seenPanes().randomElement(using: &g)!; w.makeFirstResponder(pane); select(); pump(0.05); log.append("\(split ? "分割" : "1 つ")・\(seenPanes().firstIndex { $0 === pane } == 0 ? "上" : "下")")
    var history = [doc.editor.text], base = doc.editor.text as NSString, sel = view.selectedRange()
    func place() {	// カーソル・選択
        let n = (doc.editor.text as NSString).length, a = Int.random(in: 0...n, using: &g), b = Int.random(in: 0...n, using: &g), p = view.position(ofOffset: min(a, b)), q = view.position(ofOffset: max(a, b))
        switch Int.random(in: 0..<6, using: &g) {
        case 0, 1, 2: view.setCaret(p); log.append("カーソル \(p.line):\(p.column)")
        case 3, 4: view.setCaret(p); view.setSelection(from: p, to: q); log.append("選択 \(p.line):\(p.column)〜\(q.line):\(q.column)")
        default: view.setCaret(p); view.setBoxSelection(EditorBoxRange(top: min(p.line, q.line), bottom: max(p.line, q.line), left: 0, right: Int.random(in: 1...6, using: &g))); log.append("矩形選択 \(p.line)〜\(q.line)")
        }
    }
    var lastMarked = "", lastSearch = false
    func check(_ op: String, free: Bool = false) {
        // 上書きモードで、同じ字を上書きしたときは、本文が変わらない
        if !lastMarked.isEmpty, !lastSearch, ["押す", "もう一方のペインを押す", "別の窓口へ行って戻る", "⏎", "最後の⏎"].contains(op), marked().isEmpty, doc.editor.insertMode, doc.editor.text == base as String { fail("\(op) で、変換中の「\(lastMarked)」が消えた（本文に入っていない）") }
        if let q = controller.panes.first(where: { $0 !== view && $0.hasMarkedText() }) { fail("\(op) のあと、もう一方のペインに未確定「\(q.attributedSubstring(forProposedRange: q.markedRange(), actualRange: nil)?.string ?? "?")」が残っている") }
        defer { lastMarked = marked(); lastSearch = view.isearch.isActive; asked = nil }
        ops += 1; let op = op + (calls.isEmpty ? "" : "《\(calls.map(vis).joined(separator: "、"))》"); calls = []; log.append(op); let t = doc.editor.text as NSString, m = marked(); seen[op.components(separatedBy: "「")[0], default: 0] += 1
        if t as String != base as String {
            if free { if !history.contains(t as String) && !op.contains("⌘Z") { fail("\(op) のあと、見たことのない本文「\(vis(t as String))」") } }
            else {
                let from = min(sel.location, asked?.location ?? sel.location), a = base.substring(to: min(from, base.length)), end = max(NSMaxRange(sel), asked.map(NSMaxRange) ?? 0)
                var ok = starts(t, a) || op.contains("⌫") && starts(t, String(a.dropLast()))
                if ok { ok = (0...max(1, doc.editor.insertMode ? 1 : 40)).contains { k in let e = min(end + k, base.length); return ends(t, base.substring(from: e)) && t.length >= from - 2 } }
                // まだ変換中（前の方だけ確定した・確定した字を変換に戻した・再変換）：変換している所の前と後ろで比べる
                if !ok, !m.isEmpty { let at = min(view.markedRange().location, t.length), front = t.substring(to: at), rest = t.substring(from: at); ok = (starts(front as NSString, a) || starts(a as NSString, front)) && ends(base.substring(from: min(end, base.length)) as NSString, rest) }
                if !ok && view.boxSelection == nil && !boxed { fail("選んでいた所の外が変わった。前「\(vis(base as String))」選択 \(sel)、後「\(vis(t as String))」") }
                if m.isEmpty { commits += 1 } else { partial += 1 }
            }
            history.append(t as String); base = t; boxed = boxed && !m.isEmpty	// 前の方だけ確定して変換が続く：矩形のまま
        }
        log[log.count - 1] = op + "⟨\(m.isEmpty ? "" : "未確定 " + m + "＠\(view.markedRange().location)、")選択 \(view.selectedRange().location)+\(view.selectedRange().length)、\(t.length) 字⟩"
        // 前の方だけ確定すると、変換している所が進む。選んでいたときは選択の終わりで変換し、確定すると選択と入れ替わる（原版と同じ）ので、そのまま
        if !m.isEmpty, view.markedRange().location != sel.location, !(sel.length > 0 && view.markedRange().location == NSMaxRange(sel)) { sel = NSRange(location: view.markedRange().location, length: 0) }
        if !m.isEmpty {
            let r = view.markedRange(), s = view.selectedRange(); if r.length != (m as NSString).length || s.location < r.location || NSMaxRange(s) > NSMaxRange(r) { fail("markedRange \(r) selectedRange \(s) 未確定「\(m)」") }
            var act = NSRange(); let q = view.firstRect(forCharacterRange: NSRange(location: s.location, length: 0), actualRange: &act)
            if !q.minX.isFinite || q.height <= 0 || !w.frame.insetBy(dx: -40, dy: -40).intersects(q.insetBy(dx: -1, dy: 0)) { fail("firstRect \(q) が窓口 \(w.frame) の外。未確定「\(m)」") }
        } else { sel = view.selectedRange(); if view.boxSelection != nil { boxed = true } }
    }
    var boxed = false; place(); sel = view.selectedRange(); boxed = view.boxSelection != nil
    for _ in 0..<Int.random(in: 12...40, using: &g) where !dead && Date().timeIntervalSince(start) < limit + 20 {
        let composing = view.hasMarkedText(), searching = view.isearch.isActive
        switch Int.random(in: 0..<100, using: &g) {
        case 0..<38: let s = pick(words); if searching { let t = doc.editor.text; type(s); check("検索「\(s)」"); if doc.editor.text != t && view.isearch.isActive { fail("インクリメンタルサーチ中に本文が変わった") } } else { for c in s where !dead { let idle = !view.hasMarkedText(); key(codes[c]!); check("打つ「\(c)」"); if idle, !dead, (marked() as NSString).length > 2 { fail("打ち始めの 1 字なのに、未確定が「\(marked())」（前の変換が残っている）") } } }
        case 38..<52: guard composing else { continue }; key(kVK_Space); check("空白")
        case 52..<60: guard composing else { continue }; let (n, c) = pick([("←", kVK_LeftArrow), ("→", kVK_RightArrow), ("↓", kVK_DownArrow), ("↑", kVK_UpArrow)]); let f: CGEventFlags = Bool.random(using: &g) ? .maskShift : []; key(c, f); check((f.isEmpty ? "" : "⇧") + n)
        case 60..<72: key(kVK_Return); check("⏎")
        case 72..<77: key(kVK_Escape); if composing && !view.hasMarkedText() { cancels += 1 }; check("Esc")
        case 77..<84: key(kVK_Delete); check("⌫")
        case 84..<86: guard composing else { continue }; let (n, c) = pick([("F6", kVK_F6), ("F7", kVK_F7), ("F8", kVK_F8), ("F9", kVK_F9), ("F10", kVK_F10), ("⇥", kVK_Tab)]); key(c); check(n)
        case 86..<88: guard ja else { continue }; let (n, c) = pick([("英数", kVK_JIS_Eisu), ("かな", kVK_JIS_Kana)]); key(c); check(n); select()
        case 88..<91: if bothPanes, let q = seenPanes().first(where: { $0 !== view }), Bool.random(using: &g) { let r = q.visibleRect; click(NSPoint(x: r.minX + CGFloat.random(in: 5...max(6, r.width - 5), using: &g), y: r.minY + CGFloat.random(in: 5...max(6, r.height - 5), using: &g)), on: q); check("もう一方のペインを押す"); continue }
            let r = view.visibleRect; click(NSPoint(x: r.minX + CGFloat.random(in: 5...max(6, r.width - 5), using: &g), y: r.minY + CGFloat.random(in: 5...max(6, r.height - 5), using: &g))); check("押す")
        case 91..<93: guard doc.editor.text != begin || composing else { continue }	// 最初の本文より前（この件の準備）まで戻さない
            key(kVK_ANSI_Z, .maskCommand); check("⌘Z", free: true)
        case 93..<95: let v = view; other.editorWindowController!.window!.makeKeyAndOrderFront(nil); pump(0.1); w.makeKeyAndOrderFront(nil); w.makeFirstResponder(v); pump(0.1); select(); check("別の窓口へ行って戻る")
        case 95: guard !composing, !searching else { continue }; _ = CommandTable.perform(30981, from: view); log.append("インクリメンタルサーチ")
        case 96..<98: guard !composing, !searching, lang == "ja" else { continue }; place(); sel = view.selectedRange(); boxed = view.boxSelection != nil; key(kVK_ANSI_R, [.maskControl, .maskShift], wait: 0.15); check("再変換 ⌃⇧R")
        default: guard !composing, !searching else { continue }; place(); sel = view.selectedRange(); boxed = view.boxSelection != nil
        }
        if !dead, Int.random(in: 0..<7, using: &g) == 0, let a = settled() {	// 今の画面と、全部描き直した画面（撮る間に入力ソースが変換を変えたら比べない：ライブ変換は後から変わる）
            compares += 1; let shown = composition(); redrawAll(w.contentView!); if let b = settled(), a.w == b.w, a.h == b.h, composition() == shown, let c = settled(), c.px == b.px { let (n, box) = unlike(a, b); if n > 12 { save(a, "realime-\(lang)-\(seed)-a"); save(b, "realime-\(lang)-\(seed)-b"); fail("描き直すと変わる点 \(n) 個 \(box)、未確定「\(marked())」") } }
        }
    }
    defer { if ProcessInfo.processInfo.environment["REALIME_ALL"] != nil { try? log.joined(separator: "\n").write(to: URL(fileURLWithPath: ProcessInfo.processInfo.environment["REALIME_SHOTS"] ?? NSTemporaryDirectory()).appendingPathComponent("realime-\(lang)-\(seed).txt"), atomically: true, encoding: .utf8) } }
    if dead { continue }
    for _ in 0..<4 where view.hasMarkedText() { key(kVK_Return); check("最後の⏎") }; if view.hasMarkedText() { view.unmarkText() }; if view.isearch.isActive { view.isearchExit() }
    let end = doc.editor.text; if !step(true, until: begin) { fail("全部元に戻しても最初に戻らない。最初「\(vis(begin))」、戻した「\(vis(doc.editor.text))」"); continue }
    if !step(false, until: end) { fail("やり直しても最後の本文にならない。最後「\(vis(end))」、やり直した「\(vis(doc.editor.text))」") }
}
if let saved { TISSelectInputSource(saved) }
out("\(lang) 種 \(first)〜\(first + cases - 1)：\(cases) 件、\(ops) 手（確定 \(commits)、一部だけ確定 \(partial)、取り消し \(cancels)）、描画の比較 \(compares)、だめ \(bad)、\(Int(Date().timeIntervalSince(start))) 秒"); out("内訳 " + seen.sorted { $0.value > $1.value }.map { "\($0.key) \($0.value)" }.joined(separator: "、"))
for d in [doc, other] { d.updateChangeCount(.changeCleared); d.close() }; finishHost()
