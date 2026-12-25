// quotes：macOS の自動の置き換え（引用符・ダッシュ・つづり・大文字）が、どの入力欄でオンになっているか
import AppKit
import EditorBridge
startHost()
UserDefaults.standard.setVolatileDomain(["NSAutomaticQuoteSubstitutionEnabled": true, "NSAutomaticDashSubstitutionEnabled": true, "NSAutomaticSpellingCorrectionEnabled": true, "NSAutomaticTextReplacementEnabled": true, "NSAutomaticCapitalizationEnabled": true, "NSAutomaticPeriodSubstitutionEnabled": true], forName: UserDefaults.argumentDomain)
func report(_ name: String, _ tv: NSTextView) {
    out("\(name): 引用符 \(tv.isAutomaticQuoteSubstitutionEnabled) ダッシュ \(tv.isAutomaticDashSubstitutionEnabled) 置換 \(tv.isAutomaticTextReplacementEnabled) つづり直し \(tv.isAutomaticSpellingCorrectionEnabled) つづり \(tv.isContinuousSpellCheckingEnabled) 補完 \(tv.isAutomaticTextCompletionEnabled) リンク \(tv.isAutomaticLinkDetectionEnabled) 種類 \(tv.enabledTextCheckingTypes)")
}
let w = NSWindow(contentRect: NSRect(x: 100, y: 100, width: 400, height: 200), styleMask: [.titled], backing: .buffered, defer: false)
let f = NSTextField(frame: NSRect(x: 10, y: 10, width: 300, height: 24)), c = NSComboBox(frame: NSRect(x: 10, y: 50, width: 300, height: 26)), s = NSSearchField(frame: NSRect(x: 10, y: 90, width: 300, height: 24))
for v in [f, c, s] as [NSView] { w.contentView!.addSubview(v) }
w.orderFront(nil)
for (n, v) in [("NSTextField", f), ("NSComboBox", c), ("NSSearchField", s)] as [(String, NSTextField)] {
    w.makeFirstResponder(v); guard let e = v.currentEditor() as? NSTextView else { out("\(n) 没有 field editor"); continue }
    report(n, e)
    for ch in "\"abc\" -- don't (c) teh ... x" { e.insertText(String(ch), replacementRange: NSRange(location: NSNotFound, length: 0)); spin(0.03) }
    spin(0.6); out("  打字以后: \(e.string)")
}
let tv = NSTextView(frame: NSRect(x: 0, y: 120, width: 300, height: 70)); w.contentView!.addSubview(tv); report("自分で作った NSTextView", tv)
func press(_ t: String, _ v: NSTextView) { for ch in t { let up = ch.isUppercase || "\"()".contains(ch)
    let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: up ? .shift : [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, characters: String(ch), charactersIgnoringModifiers: String(ch), isARepeat: false, keyCode: ch == " " ? 49 : 0)!; v.interpretKeyEvents([e]); spin(0.05) } }
w.makeFirstResponder(tv); press("\"abc\" -- teh recieve adn wierd  x ", tv); spin(2); out("  NSTextView 键盘: \(tv.string)")
for (n, v) in [("NSTextField", f), ("NSComboBox", c), ("NSSearchField", s)] as [(String, NSTextField)] { v.stringValue = ""; w.makeFirstResponder(v); guard let e = v.currentEditor() as? NSTextView else { continue }; press("\"abc\" -- teh recieve adn wierd  x ", e); spin(2); out("  \(n) 键盘: \(e.string)") }
finishHost()
