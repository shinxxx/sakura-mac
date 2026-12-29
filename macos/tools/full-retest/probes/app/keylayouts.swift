// keylayouts：macOS に入っている全部のキー配列（使っていない物も。切り替えはしない）で、⌘・⇧⌘・⌥⌘・⌃⌘なしの⌃ と全部のキーを押したとき、どの機能になるかを調べる。
// 使い方：keylayouts [配列の名前の一部]。メニューのキーが先に受け取るもの（⌘C など）は除いて、押した文字と違うキーの機能が動くものを出す
import AppKit
import Carbon
import EditorBridge
startHost(); LaunchOptions.registerDefaults()
let filter = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : ""
/// 文字（Windows の US 配列）→ 仮想キー
let symbols: [Character: Int] = ["-": 0xBD, "=": 0xBB, "[": 0xDB, "]": 0xDD, "\\": 0xDC, ";": 0xBA, "'": 0xDE, "`": 0xC0, ",": 0xBC, ".": 0xBE, "/": 0xBF]
let nameTable = EditorCommandSettingsEditor()!, names = Dictionary(EditorCore.keyBindings.map { ($0.command, nameTable.name(ofFunction: $0.command)) }, uniquingKeysWith: { a, _ in a })
// メニューのキー
var menuKeys: Set<String> = []
func walk(_ m: NSMenu) { for i in m.items { if !i.keyEquivalent.isEmpty { menuKeys.insert("\(i.keyEquivalent.lowercased())|\(i.keyEquivalentModifierMask.intersection([.command, .shift, .option, .control]).rawValue)") }; if let s = i.submenu { walk(s) } } }
let menu = MainMenuBuilder.build(); walk(menu)
let list = TISCreateInputSourceList([kTISPropertyInputSourceType as String: kTISTypeKeyboardLayout as Any] as CFDictionary, true).takeRetainedValue() as! [TISInputSource]
func prop(_ s: TISInputSource, _ k: CFString) -> CFTypeRef? { TISGetInputSourceProperty(s, k).map { Unmanaged<CFTypeRef>.fromOpaque($0).takeUnretainedValue() } }
func char(_ data: CFData, _ key: Int, _ mods: Int, _ kbd: UInt32) -> String {
    let p = UnsafeRawPointer(CFDataGetBytePtr(data)!).assumingMemoryBound(to: UCKeyboardLayout.self); var dead: UInt32 = 0, n = 0, b = [UniChar](repeating: 0, count: 8)
    UCKeyTranslate(p, UInt16(key), UInt16(kUCKeyActionDown), UInt32(mods >> 8 & 0xFF), kbd, OptionBits(kUCKeyTranslateNoDeadKeysBit), &dead, 8, &n, &b); return String(utf16CodeUnits: b, count: n)
}
let keys = Array(0...50).filter { ![10, 36, 48, 49].contains($0) } + [93, 94]	// 文字のキー（JIS の ￥・_ も）
var total = 0, bad = 0, layouts = 0, same: [String: [String]] = [:]
for s in list {
    guard let id = prop(s, kTISPropertyInputSourceID) as? String, let name = prop(s, kTISPropertyLocalizedName) as? String, let d = prop(s, kTISPropertyUnicodeKeyLayoutData), CFGetTypeID(d) == CFDataGetTypeID() else { continue }
    guard filter.isEmpty || name.contains(filter) || id.contains(filter) else { continue }; layouts += 1; let data = d as! CFData
    for jis in [false, true] { for key in keys { for (label, flags, carbon) in [("⌘", NSEvent.ModifierFlags.command, cmdKey), ("⇧⌘", [.command, .shift], cmdKey | shiftKey), ("⌥⌘", [.command, .option], cmdKey)] {
        if jis != (key == 93 || key == 94), key >= 93 { continue }
        let kbd: UInt32 = jis ? 42 : 40, pressed = char(data, key, carbon, kbd), plain = char(data, key, carbon & shiftKey, kbd), base = char(data, key, cmdKey, kbd); total += 1
        guard let stroke = KeyCommands.stroke(keyCode: UInt16(key), charactersIgnoringModifiers: plain, flags: flags, scheme: .mac, jis: jis) else { continue }
        let code = KeyCommands.command(for: stroke, scheme: .mac); guard code != 0 else { continue }
        // メニューが先に受け取る
        if menuKeys.contains("\(pressed.lowercased())|\(flags.rawValue)") || menuKeys.contains("\(base.lowercased())|\(flags.rawValue)") { continue }
        // 押した文字（⌘ のとき出る文字）が英数字・記号なら、その文字のキーのはず
        guard let c = base.uppercased().first, base.count == 1, c.isASCII else { continue }
        let want: Int; if c.isLetter || c.isNumber { want = Int(c.asciiValue!) } else if !jis, let v = symbols[c] { want = v } else { continue }
        guard want != stroke.keyCode else { continue }
        bad += 1; let expect = KeyCommands.command(for: KeyStroke(want, stroke.modifiers), scheme: .mac)
        same["\(label)\(base) → \(names[code] ?? "\(code)")（\(String(UnicodeScalar(UInt8(stroke.keyCode)))) のキーの機能。本当は\(expect == 0 ? "なし" : "「\(names[expect] ?? "\(expect)")」")）", default: []].append(name + (jis ? "・JIS" : ""))
    } } }
}
for (k, v) in same.sorted(by: { ($0.value.count, $1.key) > ($1.value.count, $0.key) }) { out("NG \(k)：\(v.count) 種類（\(Set(v).sorted().prefix(6).joined(separator: "、"))…）") }
out("配列 \(layouts) 種類、\(total) 通り、違う機能 \(bad)（\(same.count) 種類）")
finishHost()
