import AppKit
import EditorBridge
// ダークモードのとき、フォントのパネル・色のパネル・印刷設定などの macOS のパネルも暗くなるか
startHost()
func desc(_ n: String, _ w: NSWindow) {
    w.contentView?.layoutSubtreeIfNeeded()
    out("\(n)：class=\(type(of: w)) appearance=\(w.appearance?.name.rawValue ?? "nil") effective=\(w.effectiveAppearance.name.rawValue) contentView=\(w.contentView?.effectiveAppearance.name.rawValue ?? "?") accessory=\((w as? NSFontPanel)?.accessoryView?.effectiveAppearance.name.rawValue ?? "-") 子=\(w.contentView?.subviews.map { String(describing: type(of: $0)) } ?? [])")
}
out("App の外観（はじめ）: \(NSApp.appearance?.name.rawValue ?? "nil") effective=\(NSApp.effectiveAppearance.name.rawValue)")
let order = CommandLine.arguments.dropFirst().first ?? "darkfirst"
if order == "panelfirst" { let p = NSFontManager.shared.fontPanel(true)!; desc("先に作った字体面板（明るい外観のとき）", p); p.orderFront(nil); spin(1); p.orderOut(nil) }
NSApp.appearance = NSAppearance(named: .darkAqua); spin(0.3)
out("App の外観（ダークモードにした後）: \(NSApp.appearance?.name.rawValue ?? "nil") effective=\(NSApp.effectiveAppearance.name.rawValue)")
let p = NSFontManager.shared.fontPanel(true)!; MainActor.assumeIsolated { p.accessoryView = FontPanelAccessory.shared.view }; desc("字体面板", p); p.orderFront(nil); spin(1.5); desc("字体面板（出した後）", p)
let c = NSColorPanel.shared; desc("色のパネル", c); c.orderFront(nil); spin(1.0); desc("色のパネル（出した後）", c)
p.appearance = NSApp.effectiveAppearance; spin(0.8); desc("字体面板（appearance を App と同じにした後）", p)
finishHost()
