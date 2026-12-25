// mmcap：ミニマップ。編集のあと一部だけ描き直した絵と、全部描き直した絵が同じか
import AppKit
import EditorBridge
import Darwin
startHost(); LaunchOptions.registerDefaults()
EditorTextView.messageHandler = { t in out("消息 \(t ?? "beep")") }
EditorTextView.caretBlinks = { _ in false }
CommonSettingsPages.confirm = { _ in true }; CommonSettingsPages.inform = { _ in }
_ = SakuraDocumentController()
let part = ProcessInfo.processInfo.environment["PART"] ?? "a", only = ProcessInfo.processInfo.environment["PAGES"].map { Set($0.split(separator: ",").compactMap { Int($0) }) }
let under = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) - 8)
_ = EditorCore.setCommonSettings(["bDispMiniMap": "1", "bDispTabWnd": part == "b" ? "1" : "0", "eOutlineDockSide": "1", "bOutlineDockDisp": "0"], section: "Common")
let f = FileManager.default.temporaryDirectory.appendingPathComponent("probe8-mmcap.cpp")
var lines: [String] = ["#include <stdio.h>", "", "/* 最初のコメント", " * 二行目 the quick brown fox", " */"]
for i in 0..<45 { lines += ["static int calc\(i)(int value, const char* name)\t// 計算 \(i)", "{", "\tint result = value * \(i) + 42;\t/* 結果 */", "\tif (result > 1000 && name[0] != 'x') { result -= (int)sizeof(name); }", "\tprintf(\"result = %d, 名前 = %s\\n\", result, name);\u{3000}// 全角空白", "\treturn result;", "}", ""] }
try! Data((lines.joined(separator: "\r\n") + "\r\n").utf8).write(to: f)
let d = try! SakuraDocument(contentsOf: f, ofType: "public.c-source"); NSDocumentController.shared.addDocument(d); d.makeWindowControllers(); d.showWindows()
let c = d.editorWindowController!, v = c.textView, w = v.window!
w.level = under; w.alphaValue = 1; TabGroup.windowBecameKey(c); TabGroup.settingsChanged(); w.setFrame(NSRect(x: 60, y: 200, width: 900, height: 620), display: true); spin(0.5); w.level = under; w.alphaValue = 1
typealias Capture = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
let capture = unsafeBitCast(dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage")!, to: Capture.self)
struct Shot { var p: [UInt32]; var W, H: Int }
func shot() -> Shot? {
    guard let i = capture(.null, 8, UInt32(w.windowNumber), 1 | 8)?.takeRetainedValue(), i.width > 1 else { return nil }
    var p = [UInt32](repeating: 0, count: i.width * i.height)
    p.withUnsafeMutableBytes { CGContext(data: $0.baseAddress, width: i.width, height: i.height, bitsPerComponent: 8, bytesPerRow: i.width * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.draw(i, in: CGRect(x: 0, y: 0, width: i.width, height: i.height)) }
    return Shot(p: p, W: i.width, H: i.height)
}
func settled() -> Shot? { var last: Shot?; for _ in 0..<30 { w.displayIfNeeded(); CATransaction.flush(); spin(0.03); let n = shot(); if let a = last, let b = n, a.W == b.W, a.H == b.H, a.p == b.p { return b }; last = n }; return nil }
func save(_ s: Shot, _ name: String) { var p = s.p; p.withUnsafeMutableBytes { let i = CGContext(data: $0.baseAddress, width: s.W, height: s.H, bitsPerComponent: 8, bytesPerRow: s.W * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.makeImage()!; let dir = FileManager.default.temporaryDirectory.appendingPathComponent("probe8-shots"); try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true); try? NSBitmapImageRep(cgImage: i).representation(using: .png, properties: [:])!.write(to: dir.appendingPathComponent(name + ".png")) } }
func redraw(_ x: NSView) { x.needsDisplay = true; x.subviews.forEach(redraw) }
func scrollers(_ x: NSView) -> [NSRect] { (x is NSScroller ? [{ let r = x.convert(x.bounds, to: nil); return NSRect(x: r.minX, y: w.frame.height - r.maxY, width: r.width, height: r.height) }()] : []) + x.subviews.flatMap(scrollers) }
var n = 0
/// 操作のあとの画面と、全部描き直した画面を比べて、違う所を視図ごとに数える
func check(_ name: String, _ act: () -> Void) {
    autoreleasepool { act() }
    guard let a = settled() else { out("\(name)：一直在动"); return }
    redraw(w.contentView!); guard let b = settled(), a.W == b.W, a.H == b.H else { out("\(name)：没法比"); return }
    let k = CGFloat(a.W) / w.frame.width, mask = scrollers(w.contentView!); var by: [String: (Int, NSRect)] = [:]
    for y in stride(from: 0, to: a.H, by: 1) { for x in 0..<a.W where a.p[y * a.W + x] != b.p[y * a.W + x] {
        let p = a.p[y * a.W + x], q = b.p[y * a.W + x]; let far = max(abs(Int(p & 255) - Int(q & 255)), abs(Int(p >> 8 & 255) - Int(q >> 8 & 255)), abs(Int(p >> 16 & 255) - Int(q >> 16 & 255)))
        let pt = NSPoint(x: CGFloat(x) / k, y: CGFloat(y) / k); if far <= 24 || mask.contains(where: { $0.contains(pt) }) { continue }
        let view = w.contentView!.superview!.hitTest(NSPoint(x: pt.x, y: w.frame.height - pt.y)); var key = view.map { "\(type(of: $0))" } ?? "?"
        if let t = view as? EditorTextView, let i = c.panes.firstIndex(where: { $0 === t }) { key = "窗格\(i)" }
        let old = by[key]; let r = NSRect(x: pt.x, y: pt.y, width: 0.5, height: 0.5); by[key] = ((old?.0 ?? 0) + 1, old.map { $0.1.union(r) } ?? r)
    } }
    let bad = by.filter { $0.value.0 > 20 }
    if bad.isEmpty { quietOK += 1; return }
    out("\(bad.isEmpty ? "OK" : "NG") \(name)\(bad.isEmpty ? "" : "：" + bad.map { "\($0.key) \($0.value.0) 点 (\(Int($0.value.1.minX)),\(Int($0.value.1.minY)) \(Int($0.value.1.width))×\(Int($0.value.1.height)))" }.joined(separator: "；"))  画面上的行数=\(v.viewRowCount)")
    if !bad.isEmpty { save(a, "mmcap-\(n)-a"); save(b, "mmcap-\(n)-b"); out("   图 mmcap-\(n)"); n += 1 }
}

func run(_ code: Int) { CommandTable.perform(code, from: c.textView) }
var quietOK = 0, changed = 0

let map = c.paneArea.miniMap!.mapView
check("开始", {})
for round in 0..<12 {
    let near = Int(map.visibleRect.maxY / map.miniLineHeight) - 3 - round
    let none = NSRange(location: NSNotFound, length: 0), full = map.fullInvalidationCount, h = map.frame.height
    check("\(round) 回车 3 次") { v.setCaret(EditorPosition(line: near, column: 0)); for _ in 0..<3 { v.insertNewline(nil) } }
    check("\(round) 打字") { v.insertText("abc", replacementRange: none) }
    check("\(round) 删 5 行") { v.setCaret(EditorPosition(line: near - 2, column: 0)); for _ in 0..<5 { v.moveDownAndModifySelection(nil) }; v.deleteBackward(nil) }
    check("\(round) 撤销") { v.undo(nil) }
    if round == 0 { out("高さ \(h) → \(map.frame.height) 見える \(map.visibleRect.height) 全部の描き直し \(map.fullInvalidationCount - full)") }
}
out("一样的 \(quietOK) 不一样的 \(n)"); finishHost()
