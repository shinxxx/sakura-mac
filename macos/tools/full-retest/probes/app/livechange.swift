// livechange：窓口を開いたまま macOS の設定が変わったとき、変わった後に新しく開いた窓口と同じ見た目になるか（第 9 次全面テスト）。
// dark：外観（ライト・ダーク）。macOS の「自動」では、日の出・日の入りに切り替わる。色を CGColor や画像にして覚えている所は、前の色のまま残る
// bars：スクロールバーの出し方（スクロール中だけ・常に）。「自動」では、マウスを抜き差しすると切り替わる。「常に」では本文の幅・高さがその分だけ狭くなる
// contrast：「コントラストを上げる」（アクセシビリティ）のオン・オフ。境界線・文字の色が変わる
// app：App の「ダークモード」だけオン（macOS はライト）と、macOS もダーク の比べ。描画の外で色を決めている所（cgColor 等）は macOS の外観で決まるので、違って見える（S391）
// livechange <dark|bars|contrast|app> [名前の一部|k/n（n 個に分けた k 番目だけ）]   タイトルバーは macOS が描く所（App と関係のない窓口でも同じ違いが出る）なので比べない。違った絵は一時フォルダーの livechange-N-a（開いたまま切り替えた）・-b（切り替えた後に開いた）
import AppKit
import EditorBridge
import Darwin
startHost(); LaunchOptions.registerDefaults(); EditorTextView.messageHandler = { _ in }; EditorTextView.selectImeTarget = { _ in }; EditorTextView.caretBlinks = { _ in false }
OutlineWindowController.hidesOnDeactivate = false; _ = SakuraDocumentController(); LastWindowCheck.terminate = { }
setvbuf(stdout, nil, _IOLBF, 0)
NSApp.mainMenu = MainMenuBuilder.build(installingAppMenus: false); EditorWindowController.barRefreshKindOverride = { _ in .now }	// 窓口の中のメニューバー・タブも出す（デスクトップの下に置いた窓口は「見えない」と見なされ、バーを新しくしない）
let kind = CommandLine.arguments[1], bars_ = kind == "bars", arg = CommandLine.arguments.count > 2 ? CommandLine.arguments[2] : nil, parts = arg?.split(separator: "/").compactMap { Int($0) } ?? [], only = parts.count == 2 ? nil : arg
var turn = 0
let under = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) - 8), tmp = FileManager.default.temporaryDirectory
let work = tmp.appendingPathComponent("livechange-\(getpid())"); try! FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
typealias Capture = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
let capture = unsafeBitCast(dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage")!, to: Capture.self)
struct Shot { var p: [UInt32]; var W, H: Int }
func shot(_ w: NSWindow) -> Shot? {
    guard let i = capture(.null, 8, UInt32(w.windowNumber), 1 | 8)?.takeRetainedValue(), i.width > 1 else { return nil }
    var p = [UInt32](repeating: 0, count: i.width * i.height)
    p.withUnsafeMutableBytes { CGContext(data: $0.baseAddress, width: i.width, height: i.height, bitsPerComponent: 8, bytesPerRow: i.width * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.draw(i, in: CGRect(x: 0, y: 0, width: i.width, height: i.height)) }
    return Shot(p: p, W: i.width, H: i.height)
}
func save(_ s: Shot, _ name: String) { var p = s.p; p.withUnsafeMutableBytes { let i = CGContext(data: $0.baseAddress, width: s.W, height: s.H, bitsPerComponent: 8, bytesPerRow: s.W * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.makeImage()!; try? NSBitmapImageRep(cgImage: i).representation(using: .png, properties: [:])!.write(to: tmp.appendingPathComponent(name + ".png")) } }
func settled(_ w: NSWindow) -> Shot? { var last: Shot?; for _ in 0..<40 { w.displayIfNeeded(); CATransaction.flush(); spin(0.04); let n = shot(w); if let a = last, let b = n, a.W == b.W, a.H == b.H, a.p == b.p { return b }; last = n }; return last }
func far(_ a: UInt32, _ b: UInt32) -> Int { max(abs(Int(a & 255) - Int(b & 255)), abs(Int(a >> 8 & 255) - Int(b >> 8 & 255)), abs(Int(a >> 16 & 255) - Int(b >> 16 & 255))) }
func look(_ second: Bool) { if kind == "app" { NSApp.appearance = NSAppearance(named: .darkAqua); NSAppearance.current = NSAppearance(named: second ? .darkAqua : .aqua) } else if bars_ { forceScrollers(second ? .legacy : .overlay) } else { NSApp.appearance = NSAppearance(named: !second ? .aqua : kind == "contrast" ? .accessibilityHighContrastAqua : .darkAqua) }; spin(bars_ ? 0.4 : 0.25) }
/// 動かないように、決まった所に置いて見えるようにする
func show(_ w: NSWindow) { w.hidesOnDeactivate = false; w.level = under; w.alphaValue = 1; w.setFrameOrigin(NSPoint(x: 40, y: 90)); if !w.isVisible { w.orderFront(nil); w.level = under; w.alphaValue = 1 }; spin(0.25) }
var ng = 0, ok = 0
/// open：窓口を開いて返す。close：片付ける。何回か呼ぶ
func test(_ name: String, _ open: () -> NSWindow?, _ close: @escaping (NSWindow) -> Void) {
    turn += 1; if let only, !name.contains(only) { return }; if parts.count == 2, turn % parts[1] != parts[0] % parts[1] { return }
    for (from, to, label) in [(false, true, ["bars": "スクロール中だけ→常に", "contrast": "ふつう→コントラスト", "app": "App だけダーク→macOS もダーク"][kind] ?? "明→暗"), (true, false, ["bars": "常に→スクロール中だけ", "contrast": "コントラスト→ふつう", "app": "macOS もダーク→App だけダーク"][kind] ?? "暗→明")] {
        autoreleasepool {
            look(from); guard let w1 = open() else { out("開けない \(name)"); return }; show(w1); _ = settled(w1); look(to); let a = settled(w1); close(w1); spin(0.1)
            guard let w2 = open() else { out("開けない \(name)（2 回目）"); return }; show(w2); let b = settled(w2); close(w2); spin(0.1)
            guard let a, let b, a.W == b.W, a.H == b.H else { ng += 1; out("？ \(name) \(label)：比べられない \(a?.W ?? 0)×\(a?.H ?? 0) \(b?.W ?? 0)×\(b?.H ?? 0)"); return }
            let bar = w2.styleMask.contains(.titled) && name != "ふつうの窓口" ? Int((w2.frame.height - w2.contentLayoutRect.height) * CGFloat(a.H) / w2.frame.height) : 0
            var count = 0, x0 = a.W, y0 = a.H, x1 = 0, y1 = 0, most = 0
            for y in bar..<a.H { for x in 0..<a.W { let i = y * a.W + x; if a.p[i] == b.p[i] { continue }; let f = far(a.p[i], b.p[i]); if f <= 24 { continue }; count += 1; most = max(most, f); x0 = min(x0, x); y0 = min(y0, y); x1 = max(x1, x); y1 = max(y1, y) } }
            if let folder = ProcessInfo.processInfo.environment["SAVE"], to { save(b, "\(folder)-\(turn)") }	// SAVE=名前：切り替えた後に開いた絵を全部残す
            if count <= 40 { ok += 1; print("OK \(name) \(label)（違う点 \(count)）"); return }
            save(a, "livechange-\(ng)-a"); save(b, "livechange-\(ng)-b"); out("NG \(name) \(label)：違う点 \(count)、範囲 \(x0),\(y0)〜\(x1),\(y1)（\(a.W)×\(a.H)）、いちばん大きい差 \(most) 図 \(ng)"); ng += 1
        }
    }
}
let body = "int main() {\r\n\treturn 0; // コメント\r\n}\r\n// abc\r\nint f(int x) {\r\n\tint 変数 = 1;\r\n}\r\nclass A {\r\npublic:\r\n\tint g() { return 1; }\r\n};\r\n" + String(repeating: "word 漢字 https://example.invalid/ \"str\"\r\n", count: 40)
var keep2: NSWindow?
var folders = 0	// 開くたびに別のフォルダー（同じファイルだと、前のカーソル位置・ブックマークが戻る）
func document(_ name: String) -> SakuraDocument { folders += 1; let f = work.appendingPathComponent("\(folders)"); try! FileManager.default.createDirectory(at: f, withIntermediateDirectories: true); let u = f.appendingPathComponent(name); try! Data(body.utf8).write(to: u); let d = try! NSDocumentController.shared.makeDocument(withContentsOf: u, ofType: "public.plain-text") as! SakuraDocument; NSDocumentController.shared.addDocument(d); d.makeWindowControllers(); d.showWindows(); return d }
var docs: [SakuraDocument] = []
func closeDocs() { for d in docs { d.updateChangeCount(.changeCleared); d.close() }; docs = []; spin(0.05) }
func editor(_ settings: [(String, String)] = [], _ size: NSSize = NSSize(width: 900, height: 560), _ act: @escaping (EditorWindowController, EditorTextView) -> Void = { _, _ in }) -> () -> NSWindow? {
    { for (k, v) in settings { Ini.common.set(k, v) }; NotificationCenter.default.post(name: EditorTextView.commonSettingsDidChangeNotification, object: nil)
        let d = document("a.cpp"); docs.append(d); let c = d.editorWindowController!; c.window!.setContentSize(size); act(c, c.textView); spin(0.1); return c.window } }
test("ふつうの窓口", { let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 120), styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false); w.isReleasedWhenClosed = false; w.title = "App のコードと関係のない窓口"; return w }) { $0.orderOut(nil) }
test("ふつうの表", { let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 160), styleMask: [.titled], backing: .buffered, defer: false); w.isReleasedWhenClosed = false; let s = NSScrollView(frame: NSRect(x: 10, y: 10, width: 280, height: 140)), t = NSTableView(frame: s.bounds), c = NSTableColumn(identifier: .init("c")); c.title = "見出し"; t.addTableColumn(c); s.documentView = t; w.contentView!.addSubview(s); return w }) { $0.orderOut(nil) }
let bars = [("bDispTOOLBAR", "1"), ("bDispFUNCKEYWND", "1"), ("bDispSTATUSBAR", "1"), ("bDispMiniMap", "1")]
test("編集画面（バー全部・ミニマップ）", editor(bars)) { _ in closeDocs() }
test("編集画面（縦横に分割）", editor(bars) { c, _ in c.toggleSplit(0) }) { _ in closeDocs() }
test("編集画面（選択・見つからない・ブックマーク）", editor(bars) { _, v in v.setSelection(from: EditorPosition(line: 1, column: 0), to: EditorPosition(line: 3, column: 2)); _ = CommandTable.perform(30970, from: v) }) { _ in closeDocs() }
test("編集画面（消える案内）", editor(bars) { _, v in _ = JSMacroRunner(view: v, source: "Editor.SearchNext('そんな字はない', 0);", path: work.appendingPathComponent("m.js").path).run() }) { _ in closeDocs() }
test("編集画面（変換中）", editor(bars) { _, v in v.setMarkedText("へんかんちゅう", selectedRange: NSRange(location: 7, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0)) }) { _ in docs.first?.editorWindowController?.textView.unmarkText(); closeDocs() }
test("編集画面（インクリメンタルサーチ）", editor(bars) { _, v in _ = CommandTable.perform(30981, from: v); v.insertText("int", replacementRange: NSRange(location: NSNotFound, length: 0)) }) { _ in docs.first?.editorWindowController?.textView.isearchExit(); closeDocs() }
test("編集画面（オートスクロール）", editor(bars) { _, v in EditorTextView.autoScrollUsesTimer = false; _ = CommandTable.perform(30384, from: v) }) { _ in docs.first?.editorWindowController?.textView.autoScrollExit(); closeDocs() }
test("印刷プレビュー", editor(bars) { c, _ in c.togglePrintPreview(); spin(0.3) }) { _ in docs.first?.editorWindowController?.togglePrintPreview(); closeDocs() }
let tabs = bars + [("bDispTabWnd", "1"), ("bDispTabWndMultiWin", "0"), ("bDispTabClose", "1"), ("bDispTabIcon", "1")]
test("編集画面（タブ）", { let f = editor(tabs)(); let d = document("b.txt"); docs.append(d); spin(0.2); return d.editorWindowController?.window ?? f }) { _ in closeDocs() }
test("編集画面（下のタブ・左のアウトライン）", { let f = editor(tabs + [("eTabPosition", "1"), ("eOutlineDockSide", "1"), ("bOutlineDockDisp", "0")])(); let d = document("b.cpp"); docs.append(d); spin(0.2); d.editorWindowController?.textView.showOutline(nil); spin(0.3); return d.editorWindowController?.window ?? f }) { _ in closeDocs() }
for (k, v) in [("eTabPosition", "0"), ("eOutlineDockSide", "0"), ("bOutlineDockDisp", "0")] { Ini.common.set(k, v) }
var hokan: HokanWindowController!
test("入力補完の一覧", { _ = editor(bars) { _, v in if hokan == nil { hokan = HokanWindowController(view: v) }; hokan.show(words: ["int", "intptr_t", "変数"] + (0..<40).map { "word\($0)" }, below: NSPoint(x: 200, y: 500), lineHeight: 16, parent: v.window) }(); return hokan.panel }) { _ in hokan.panel.orderOut(nil); closeDocs() }
let button = NSButton(checkboxWithTitle: "項目", target: nil, action: nil)
test("項目の説明の小窓", { let w = NSWindow(contentRect: NSRect(x: 100, y: 300, width: 500, height: 200), styleMask: [.titled], backing: .buffered, defer: false); w.isReleasedWhenClosed = false; button.setFrameOrigin(NSPoint(x: 200, y: 40)); w.contentView!.addSubview(button); keep2 = w; show(w); ContextHelp.show("この項目の説明の文字。長い文は折り返して出る。長い文は折り返して出る。", for: button); spin(0.1); return ContextHelp.popover?.contentViewController?.view.window }) { _ in ContextHelp.popover?.close(); keep2?.orderOut(nil) }
for (k, _) in tabs { Ini.common.set(k, k == "bDispSTATUSBAR" || k == "bDispTOOLBAR" ? "1" : "0") }; NotificationCenter.default.post(name: EditorTextView.commonSettingsDidChangeNotification, object: nil)
/// 編集画面を開いて、その上の窓口を返す
func over(_ act: @escaping (EditorTextView) -> NSWindow?) -> () -> NSWindow? { { let d = document("a.cpp"); docs.append(d); let v = d.editorWindowController!.textView; let w = act(v); spin(0.15); return w } }
var keep: [AnyObject] = []
func done(_ w: NSWindow) { w.orderOut(nil); keep = []; closeDocs() }
test("検索", over { v in v.showFindPanel(nil); return v.findPanel?.window }, done); test("置換", over { v in v.showReplacePanel(nil); return v.replacePanel?.window }, done)
test("アウトライン", over { v in v.showOutline(nil); return v.outlinePanel?.window }) { w in w.close(); closeDocs() }
test("Grep", over { v in let g = GrepDialogController(replace: false, state: v.grepDialogState, currentFilePath: "", sourceToken: GrepCore.sourceToken(v.grepSourceID)); keep = [g as AnyObject]; return g?.window }, done)
test("DIFF", over { v in let g = DiffDialogController(view: v); keep = [g as AnyObject]; return g?.window }, done); test("比較", over { v in let g = CompareDialogController(view: v); keep = [g as AnyObject]; return g?.window }, done)
test("コントロールコード", over { _ in let g = CtrlCodeDialog(); keep = [g as AnyObject]; return g?.window }, done); test("プロパティ", over { _ in let g = FilePropertyDialog(text: "a\nb"); keep = [g as AnyObject]; return g?.window }, done)
test("履歴の管理", over { _ in let g = FavoriteDialog(); keep = [g as AnyObject]; return g?.page.view.window ?? g?.page.makePanel(title: "t", deferred: true) }, done); test("ウィンドウ一覧", over { _ in let g = WindowListDialog(); keep = [g as AnyObject]; return g?.window }, done)
test("プロファイル", over { _ in let g = ProfileManagerDialog(); keep = [g as AnyObject]; return g?.window }, done); test("印刷設定", over { _ in let g = PrintSettingDialog(currentIndex: 0, lineNumberColumns: 3); keep = [g as AnyObject]; return g?.page.view.window ?? g?.page.makePanel(title: "t", deferred: true) }, done)
test("タイプ別設定一覧", over { _ in let g = TypeListDialog(selectedIndex: 0, enableTempChange: true); keep = [g as AnyObject]; return g?.page.view.window ?? g?.page.makePanel(title: "t", deferred: true) }, done)
test("ファイルツリー設定", over { _ in let g = FileTreeDialogController(typeIndex: 0, folder: work.path); keep = [g as AnyObject]; return g?.page.view.window ?? g?.page.makePanel(title: "t", deferred: true) }, done)
test("マクロ実行中", over { _ in let g = MacroCancelPanel(documentPath: "/tmp/a.txt"); keep = [g]; return g.window }, done)
test("バージョン情報", over { _ in AboutPanel.shared.show(); return AboutPanel.shared.window }) { _ in AboutPanel.shared.closePanel(nil); closeDocs() }
test("ライセンス情報", over { _ in LicenseWindowController.shared.show(); return LicenseWindowController.shared.window }) { _ in LicenseWindowController.shared.closeWindow(nil); closeDocs() }
let common = CommonSettingsWindowController(store: CoreCommonSettingsStore(), page: 0)!; let n1 = common.pageCount, names1 = (0..<n1).map { common.pageName($0) }; common.cancel(nil)
for i in 0..<n1 { test("共通設定 \(names1[i])", over { _ in let c = CommonSettingsWindowController(store: CoreCommonSettingsStore(), page: i)!; c.showWindow(nil); keep = [c]; return c.window }) { _ in (keep.first as? CommonSettingsWindowController)?.cancel(nil); keep = []; closeDocs() } }
let type0 = TypeSettingsWindowController(typeIndex: 1, page: 0)!; let n2 = type0.pageCount, names2 = (0..<n2).map { type0.pageName($0) }; type0.cancel(nil)
for i in 0..<n2 { test("タイプ別設定 \(names2[i])", over { _ in let c = TypeSettingsWindowController(typeIndex: 1, page: i)!; c.showWindow(nil); keep = [c]; return c.window }) { _ in (keep.first as? TypeSettingsWindowController)?.cancel(nil); keep = []; closeDocs() } }
test("キーワードヘルプの小窓", over { v in let t = KeywordTipWindow(); t.show("word\n説明の文字", at: NSPoint(x: 200, y: 400), parent: nil); keep = [t]; return t }, done)
out("同じ \(ok)、違う \(ng)")
try? FileManager.default.removeItem(at: work); finishHost()
