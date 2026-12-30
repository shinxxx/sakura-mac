// 1 行の欄（NSTextField）で macOS の自動の書き換え（テキストの置き換え・空白 2 回でピリオドなど）を止める方法を比べる（S405・B36）。前面に出て、本物のキーを送る
//   autocorr <方法>   方法：0＝何もしない、D＝App の設定で切る、E＝編集者の isAutomatic… を切る、K＝AppKit が読む設定の名前を書くだけ（画面は使わない）、C＝編集者の enabledTextCheckingTypes を 0、T＝編集者の textReplacementType などを .no（組み合わせてもよい）
import AppKit
setvbuf(stdout, nil, _IOLBF, 0)
let how = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "0", keys = ["NSAutomaticPeriodSubstitutionEnabled", "NSUserDictionaryReplacementItemsEnabled", "NSAutomaticSpellingCorrectionEnabled"]
for k in keys { UserDefaults.standard.removeObject(forKey: k); if how.contains("D") { UserDefaults.standard.set(false, forKey: k) } }
let app = NSApplication.shared; app.setActivationPolicy(how == "K" ? .prohibited : .regular)
if how == "K" {	// 「テキストの置き換え」の設定の名前は、ほかの 2 つと形が違う（NSUserDictionaryReplacementItemsEnabled）。macOS の版ごとに確かめる
    let s = NSSelectorFromString("objectForKey:"), m = class_getInstanceMethod(UserDefaults.self, s)!, old = unsafeBitCast(method_getImplementation(m), to: (@convention(c) (AnyObject, Selector, NSString) -> AnyObject?).self); var read: [String] = []
    let new: @convention(block) (AnyObject, NSString) -> AnyObject? = { o, k in read.append(k as String); return old(o, s, k) }; method_setImplementation(m, imp_implementationWithBlock(new))
    for (name, get) in [("テキストの置き換え", { NSSpellChecker.isAutomaticTextReplacementEnabled }), ("スペル修正", { NSSpellChecker.isAutomaticSpellingCorrectionEnabled }), ("空白 2 回でピリオド", { NSSpellChecker.isAutomaticPeriodSubstitutionEnabled })] as [(String, () -> Bool)] {
        read = []; let now = get(); print("\(name)：今 \(now)、読んだ設定 \(NSOrderedSet(array: read).array)") }
    for k in keys { UserDefaults.standard.set(false, forKey: k) }; print("3 つとも false にすると：置き換え \(NSSpellChecker.isAutomaticTextReplacementEnabled)、修正 \(NSSpellChecker.isAutomaticSpellingCorrectionEnabled)、ピリオド \(NSSpellChecker.isAutomaticPeriodSubstitutionEnabled)"); for k in keys { UserDefaults.standard.removeObject(forKey: k) }; exit(0)
}
let w = NSWindow(contentRect: NSRect(x: 200, y: 300, width: 500, height: 120), styleMask: [.titled, .closable], backing: .buffered, defer: false), f = NSTextField(frame: NSRect(x: 20, y: 50, width: 440, height: 24)); w.contentView!.addSubview(f); w.title = "autocorr"
let codes: [Character: UInt16] = ["a": 0, "h": 4, "c": 8, "v": 9, "w": 13, "e": 14, "r": 15, "t": 17, "o": 31, "i": 34, "n": 45, "m": 46, " ": 49]
var steps: [() -> Void] = [], results: [String] = []
func later(_ s: @escaping () -> Void) { steps.append(s) }
func press(_ c: Character) { for down in [true, false] { if let e = CGEvent(keyboardEventSource: nil, virtualKey: codes[c]!, keyDown: down).flatMap({ NSEvent(cgEvent: $0) }) { NSApp.postEvent(e, atStart: false) } } }
func fix() {
    guard let e = f.currentEditor() as? NSTextView else { print("編集者がない"); return }
    if how.contains("E") { e.isAutomaticTextReplacementEnabled = false; e.isAutomaticSpellingCorrectionEnabled = false }
    if how.contains("C") { e.enabledTextCheckingTypes = 0 }
    if how.contains("T") { for k in ["textReplacementType", "autocorrectionType", "textCompletionType", "spellCheckingType"] { if e.responds(to: NSSelectorFromString(k)) { e.setValue(1, forKey: k) } else { print("  \(k) がない") } } }	// 1＝NSTextInputTraitTypeNo
}
later { NSApp.activate(ignoringOtherApps: true); w.makeKeyAndOrderFront(nil) }; for _ in 0..<6 { later {} }
later { w.makeFirstResponder(f); let e = f.currentEditor() as? NSTextView
    print("方法 \(how)：NSSpellChecker 置換 \(NSSpellChecker.isAutomaticTextReplacementEnabled) 修正 \(NSSpellChecker.isAutomaticSpellingCorrectionEnabled) 登録 \(NSSpellChecker.shared.userReplacementsDictionary.count) 個、編集者 置換 \(e?.isAutomaticTextReplacementEnabled ?? false) 修正 \(e?.isAutomaticSpellingCorrectionEnabled ?? false)、キー窓口 \(w.isKeyWindow) 前面 \(NSApp.isActive)") }
for word in ["omw a ", "one  two ", "teh a ", "recieve a "] {
    later { f.stringValue = ""; w.makeFirstResponder(nil); w.makeFirstResponder(f); fix() }; later {}
    for c in word { later { press(c) } }
    for _ in 0..<8 { later {} }
    later { let got = f.currentEditor()?.string ?? f.stringValue; results.append("\(got == word ? "そのまま" : "★変わった")「\(word)」→「\(got)」") }
}
later { print("  " + results.joined(separator: "、")); for k in keys { UserDefaults.standard.removeObject(forKey: k) }; exit(0) }
let timer = Timer(timeInterval: 0.09, repeats: true) { _ in if !steps.isEmpty { steps.removeFirst()() } }; RunLoop.main.add(timer, forMode: .common)
DispatchQueue.main.asyncAfter(deadline: .now() + 40) { print("時間切れ"); exit(4) }
app.run()
