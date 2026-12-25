import AppKit
import EditorBridge
// ディスクがいっぱいのとき、終了のときの設定の保存（sakura.ini）がどうなるか。fullini <HOME にするフォルダー> [色などを 1 つ変えて保存するとき change]
keepKeyFocusAway()
let home = CommandLine.arguments[1]; setenv("HOME", home, 1); setenv("CFFIXED_USER_HOME", home, 1); _ = NSApplication.shared; NSApp.setActivationPolicy(.prohibited)
precondition(EditorCore.startup()); EditorCore.useCoreTextMeasurement()
func inis() -> [String] { (FileManager.default.enumerator(atPath: home)?.allObjects as? [String] ?? []).filter { $0.contains("sakura.ini") }.map { p in let d = (try? Data(contentsOf: URL(fileURLWithPath: home + "/" + p))) ?? Data(); let s = String(decoding: d, as: UTF8.self); return "\((p as NSString).lastPathComponent) \(d.count) バイト、セクション \(s.components(separatedBy: "\n[").count - 1)、終わり「\(s.suffix(24).replacingOccurrences(of: "\r\n", with: "⏎"))」" } }
func free() -> Int { ((try? FileManager.default.attributesOfFileSystem(forPath: home))?[.systemFreeSize] as? NSNumber)?.intValue ?? -1 }
out("起動：空き \(free()) \(inis())  ルーラーの高さ=\(EditorCore.commonSetting(section: "Common", key: "nRulerHeight") ?? "?")")
if CommandLine.arguments.count > 2 { out("変える：\(EditorCore.setCommonSettings(["nRulerHeight": "21"], section: "Common"))") }
EditorCore.shutdown(savingSettings: true)
out("終了：空き \(free()) \(inis())"); exit(0)
