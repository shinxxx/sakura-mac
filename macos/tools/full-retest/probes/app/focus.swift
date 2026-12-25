import AppKit
import EditorBridge
// 長いマクロを動かして「マクロ実行中・・・」の窓口を出し、キーボードの持ち主を奪わないか確かめる
startHost(); LaunchOptions.registerDefaults(); MacroHost.showError = { _, _ in }
Ini.Section(name: "Macro").set("nMacroCancelTimer", "1"); let d = SakuraDocument(); d.makeWindowControllers(); d.showWindows(); let v = d.editorWindowController!.textView
var shown = 0; JSMacroRunner.cancelPanelDidShow = { _ in shown += 1 }
_ = JSMacroRunner(view: v, source: "var t = Date.now(); while (Date.now() - t < 13500) { Editor.GetLineCount(0); }", path: "").run()
out("終わり 窓口 \(shown) 鍵窓 \(NSApp.keyWindow?.title ?? "なし") 持ち主 \(NSApp.isActive)")
finishHost()
