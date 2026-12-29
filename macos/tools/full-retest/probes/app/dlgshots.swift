// dlgshots：設定画面のほかの対話框・窓口を、日本語・英語・中国語（明るい／暗い外観）で開いて画像にする。切れている文字・重なっている部品も書き出す。
// 使い方：dlgshots <出力フォルダー> <ja|en|zh-Hans> [dark]
import AppKit
import EditorBridge
startHost(); LaunchOptions.registerDefaults(); OutlineWindowController.hidesOnDeactivate = false
EditorTextView.messageHandler = { _ in }; EditorTextView.selectImeTarget = { _ in }; EditorTextView.caretBlinks = { _ in false }; LastWindowCheck.terminate = { }
_ = SakuraDocumentController()
let a = CommandLine.arguments, dir = URL(fileURLWithPath: a[1]), lang = a[2], dark = a.count > 3; try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
L10n.language = lang; EditorCore.uiLanguage = L10n.coreLanguage; if dark { NSApp.appearance = NSAppearance(named: .darkAqua) }
let folder = FileManager.default.temporaryDirectory.appendingPathComponent("probe9-shots-\(getpid())"); try! FileManager.default.createDirectory(at: folder.appendingPathComponent("src"), withIntermediateDirectories: true)
func document(_ name: String, _ text: String) -> SakuraDocument { let u = folder.appendingPathComponent(name); try! Data(text.utf8).write(to: u); let d = try! NSDocumentController.shared.makeDocument(withContentsOf: u, ofType: "public.plain-text") as! SakuraDocument; NSDocumentController.shared.addDocument(d); d.makeWindowControllers(); d.showWindows(); spin(0.05); return d }
var no = 0
/// 文字が欄より長い・隣の部品と重なる所
func check(_ name: String, _ root: NSView) {
    var texts: [(String, NSRect)] = []
    func walk(_ v: NSView) {
        guard !v.isHidden, v.frame.width > 0 else { return }
        if let f = v as? NSTextField, !f.isEditable, !f.stringValue.isEmpty {
            let need = f.cell!.cellSize(forBounds: NSRect(x: 0, y: 0, width: f.bounds.width, height: 10000)), one = f.cell!.cellSize; texts.append((f.stringValue, root.convert(f.bounds, from: f)))
            if f.maximumNumberOfLines == 1 || !(f.cell!.wraps) { if one.width > f.bounds.width + 1 { out("切れる \(lang) \(name)：「\(f.stringValue)」 要る幅 \(Int(one.width)) 欄 \(Int(f.bounds.width))") } }
            else if need.height > f.bounds.height + 2 { out("切れる（高さ） \(lang) \(name)：「\(f.stringValue)」 要る高さ \(Int(need.height)) 欄 \(Int(f.bounds.height))") }
        } else if let b = v as? NSButton, !(v is NSPopUpButton), !b.title.isEmpty {
            texts.append((b.title, root.convert(b.bounds, from: b))); let n = b.cell!.cellSize; if n.width > b.bounds.width + 1 { out("切れる \(lang) \(name)：ボタン「\(b.title)」 要る幅 \(Int(n.width)) 欄 \(Int(b.bounds.width))") }
        }
        v.subviews.forEach(walk)
    }
    walk(root)
    for i in texts.indices { for j in texts.indices where j > i { let r = texts[i].1.intersection(texts[j].1); if r.width > 3, r.height > 5 { out("重なる \(lang) \(name)：「\(texts[i].0)」と「\(texts[j].0)」 \(Int(r.width))×\(Int(r.height))") } } }
}
func shoot(_ name: String, _ w: NSWindow?) {
    guard let w else { out("開けない \(name)"); return }
    w.orderFront(nil); spin(0.05); no += 1; let v = w.contentView!.superview ?? w.contentView!; let r = v.bounds
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(r.width * 2), pixelsHigh: Int(r.height * 2), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!; rep.size = r.size
    v.cacheDisplay(in: r, to: rep); try! rep.representation(using: .png, properties: [:])!.write(to: dir.appendingPathComponent(String(format: "%@%@-%02d-%@.png", lang, dark ? "-dark" : "", no, name))); check(name, w.contentView!); w.orderOut(nil)
}
let d1 = document("a.cpp", "int main() {\r\n\treturn 0;\r\n}\r\n// abc\r\nint f(int x) {\r\n}\r\n"), v1 = d1.editorWindowController!.textView
shoot("Grep", GrepDialogController(replace: false, state: v1.grepDialogState, currentFilePath: "", sourceToken: GrepCore.sourceToken(v1.grepSourceID))?.window)
let g2 = GrepDialogController(replace: true, state: v1.grepReplaceDialogState, currentFilePath: "", sourceToken: GrepCore.sourceToken(v1.grepSourceID)); shoot("Grep置換", g2?.window)
let diff = DiffDialogController(view: v1); shoot("DIFF", diff?.window); let cmp = CompareDialogController(view: v1); shoot("比較", cmp?.window); let ctl = CtrlCodeDialog(); shoot("コントロールコード", ctl?.window)
let prop = FilePropertyDialog(text: "a\nb"); shoot("プロパティ", prop?.window); let fav = FavoriteDialog(); shoot("履歴", fav?.page.view.window ?? fav?.page.makePanel(title: "t", deferred: true)); let wl = WindowListDialog(); shoot("ウィンドウ一覧", wl?.window)
let prof = ProfileManagerDialog(); shoot("プロファイル", prof?.window); let ps = PrintSettingDialog(currentIndex: 0, lineNumberColumns: 3); shoot("印刷設定", ps?.page.view.window ?? ps?.page.makePanel(title: "t", deferred: true))
let tl = TypeListDialog(selectedIndex: 0, enableTempChange: true); shoot("タイプ別設定一覧", tl?.page.view.window ?? tl?.page.makePanel(title: "t", deferred: true))
let kw = KeywordSettingsDialog(tempSets: [0], typeIndex: 1, typeName: "C", typeExts: "c"); shoot("強調キーワード", kw?.page.view.window ?? kw?.page.makePanel(title: kw!.title, deferred: true))
let ft = FileTreeDialogController(typeIndex: 0, folder: folder.path); shoot("ファイルツリー設定", ft?.page.view.window ?? ft?.page.makePanel(title: "t", deferred: true))
v1.showFindPanel(nil); spin(0.1); shoot("検索", v1.findPanel?.window); v1.showReplacePanel(nil); spin(0.1); shoot("置換", v1.replacePanel?.window ?? v1.findPanel?.window)
v1.showOutline(nil); spin(0.2); shoot("アウトライン", v1.outlinePanel?.window)
let c1 = d1.editorWindowController!; shoot("編集画面", c1.window); c1.togglePrintPreview(); spin(0.2); shoot("印刷プレビュー", c1.window); c1.togglePrintPreview()
out("\(lang)\(dark ? " dark" : "")：\(no) 枚"); d1.close()
finishHost()
