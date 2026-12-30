// dlgmonkey：設定以外の対話框・窓口（検索・置換・ジャンプ・アウトライン・ブックマーク・比較・DIFF・履歴の管理・タイプ別設定一覧など）を開き、
// 見えている部品をでたらめに操作してから閉じる（OK・キャンセル・閉じるボタンのどれか）。ときどき本文も打つ。落ちない・2 秒以上止まらない・モーダルが残らない・
// 閉じられる・画面が描き直したものと同じ・「元に戻す」で本文がもとに戻る、を確かめる（第 9 次全面測試）
// ディスクのファイルを書き換え得るもの（Grep・Grep置換・ファイルツリー・プロファイルマネージャ）は、でたらめに動かすと使う人のファイルを壊し得るので入れない（番号を渡しても動かさない）。
// 入力する文字にも、本物のフォルダー（/・~・絶対パス）は入れない。
// 使い方：dlgmonkey [最初の種＝1] [数＝100000] [秒の上限＝50] [機能の番号,…]。LOG=1 で操作を全部書く
// 動かすときは、使う人のファイルに書けないようにして（/Users への書き込みを禁止）：
//   OPT=1 sandbox-exec -p '(version 1)(allow default)(deny file-write* (subpath "/Users"))' ./host.sh run dlgmonkey 1 100000 60
import AppKit
import EditorBridge
struct Rng { var s: UInt64; mutating func next(_ n: Int) -> Int { s ^= s << 13; s ^= s >> 7; s ^= s << 17; return Int(s % UInt64(max(1, n))) }; init(_ k: Int) { s = UInt64(k) &* 0x9E3779B97F4A7C15 | 1; for _ in 0..<4 { _ = next(2) } } }
startHost(); LaunchOptions.registerDefaults(); LastWindowCheck.terminate = { }; LaunchOptions.terminate = { }; OutlineWindowController.hidesOnDeactivate = false
_ = SakuraDocumentController(); L10n.language = "ja"; EditorCore.uiLanguage = L10n.coreLanguage
let args = CommandLine.arguments.dropFirst(), first = Int(args.first ?? "") ?? 1, count = Int(args.dropFirst().first ?? "") ?? 100000, limit = Double(args.dropFirst(2).first ?? "") ?? 50
let only = (args.dropFirst(3).first ?? "").split(separator: ",").compactMap { Int($0) }, showLog = ProcessInfo.processInfo.environment["LOG"] != nil
var r = Rng(1), messages: [String] = [], ops: [String] = []
func say(_ s: String) { ops.append(s); if showLog { out("    \(s)") } }
let folder = FileManager.default.temporaryDirectory.appendingPathComponent("probe9-monkey-\(getpid())"), sub = folder.appendingPathComponent("sub"); try! FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)
let source = "#include <a.h>\r\nint main() {\r\n\treturn 0;\r\n}\r\nclass A { void f(); };\r\nvoid A::f() { int x = 1; }\r\nApple apple あいう ＡＢＣ　漢字\r\n(x(y)z) \"str\" // comment\r\n" + (0..<60).map { "line \($0) abc あ\r\n" }.joined()
for n in 0..<4 { try! Data(source.utf8).write(to: (n < 2 ? folder : sub).appendingPathComponent("g\(n).cpp")) }; try! Data("// tags\r\nmain\tg0.cpp\t2\r\nf\tg1.cpp\t6\r\n".utf8).write(to: folder.appendingPathComponent("tags"))
let words = ["a", "abc", "あ", "い", "line", "main", "", " ", ".", ".*", "[", "(", "\\", "(a|b)+", "^", "$", "\\r\\n", "漢", "😀", "が", "0", "1", "-1", "99999999999", "*.cpp", ";", "#", "nai", String(repeating: "x", count: 300)]
// 別の窓口・macOS のパネル・別の App は使わない
EditorTextView.messageHandler = { messages.append($0 ?? "beep") }; EditorTextView.selectImeTarget = { _ in }; EditorTextView.sendReconvertKeys = { _ in }; EditorTextView.caretBlinks = { _ in false }; EditorTextView.orderFrontFontPanel = { _, _ in }
CommonSettingsPages.chooseFolder = { _, _ in nil }; DiffDialogController.chooseFile = { _, _ in r.next(2) == 0 ? nil : folder.appendingPathComponent("g\(r.next(2)).cpp").path }; GrepDialogController.chooseFolderPanel = { _, _ in nil }
GrepDialogController.showMessage = { t, _ in messages.append(t) }; EditorTextView.chooseDecodeSaveURL = { _, _, _ in nil }; EditorTextView.chooseKeyMacroSaveURL = { _, _ in nil }; EditorTextView.chooseKeyMacroOpenURL = { _, _ in nil }
CustomMenus.present = { _, _ in messages.append("メニュー") }; EditorTextView.presentCodeBox = { _, _ in }; FavoriteDialog.confirm = { _, _ in r.next(2) == 0 }; FavoriteDialog.warning = { t, _ in messages.append(t) }; FavoriteDialog.popUpMenu = { _, _, _ in }
FileTreeDialogController.chooseFiles = { _ in nil }; OutlineWindowController.confirmHandler = { _ in r.next(2) == 0 }; OutlinePanel.presentMenu = { _, _, _ in }; InputDialog.runHook = { _, _, _ in r.next(3) == 0 ? nil : words[r.next(words.count)] }
CommonSettingsPages.confirm = { _ in r.next(2) == 0 }; CommonSettingsPages.input = { _, _, n, _ in r.next(3) == 0 ? nil : String(words[r.next(words.count)].prefix(max(1, n))) }; CommonSettingsPages.inform = { _ in }; CommonSettingsPages.chooseFont = { f, _ in r.next(2) == 0 ? nil : NSFont(name: "Menlo", size: 11) }; SakuraDocument.askOpenLargeFile = { _ in true }; SakuraDocument.showFileNotExist = { messages.append($0) }
TypeSettingsPages.chooseImportFile = { _, _ in nil }; TypeSettingsPages.chooseExportFile = { _, _, _ in nil }; TypeSettingsPages.showMessage = { messages.append($0) }

func views(_ v: NSView) -> [NSView] { v.isHidden ? [] : [v] + v.subviews.flatMap(views) }
func name(_ v: NSView) -> String { let i = v.accessibilityIdentifier(); return i.isEmpty ? "\(type(of: v))" : i }
let closing = ["キャンセル", "閉じる", "OK", "いいえ"], never = ["ヘルプ", "インポート", "エクスポート"]
/// 1 つ操作する。ボタンの文字が closing・never のものは押さない
func operate(_ w: NSWindow) {
    guard let root = w.contentView else { return }
    let parts = views(root).filter { v in
        guard let c = v as? NSControl, c.isEnabled else { return false }
        if let b = v as? NSButton, !(v is NSPopUpButton) { return !b.title.isEmpty && !(closing + never).contains { b.title.hasPrefix($0) } }
        if let t = v as? NSTextField { return t.isEditable }; return true
    }
    guard !parts.isEmpty else { return }; let v = parts[r.next(parts.count)]
    if let b = v as? NSPopUpButton { guard b.numberOfItems > 0 else { return }; b.selectItem(at: r.next(b.numberOfItems)); say("\(name(v))=「\(b.titleOfSelectedItem ?? "")」"); _ = b.sendAction(b.action, to: b.target) }
    else if let b = v as? NSButton { say("「\(b.title)」を押す"); b.performClick(nil) }
    else if let c = v as? NSComboBox { if c.numberOfItems > 0, r.next(3) == 0 { let n = r.next(c.numberOfItems); say("\(name(v)) の \(n) 番目"); c.selectItem(at: n); if let s = c.objectValueOfSelectedItem as? String { c.stringValue = s }; c.delegate?.comboBoxSelectionDidChange?(Notification(name: NSComboBox.selectionDidChangeNotification, object: c)) } else { type(c) } }
    else if let t = v as? NSTextField { type(t) }
    else if let o = v as? NSOutlineView { guard o.numberOfRows > 0 else { return }; let n = r.next(o.numberOfRows); say("\(name(v)) \(n) 行目"); o.selectRowIndexes([n], byExtendingSelection: false); if r.next(4) == 0 { say("  開閉"); if o.isItemExpanded(o.item(atRow: n)) { o.collapseItem(o.item(atRow: n)) } else { o.expandItem(o.item(atRow: n)) } } else if r.next(4) == 0, let a = o.doubleAction { say("  ダブルクリック"); _ = o.sendAction(a, to: o.target) } }
    else if let l = v as? NSTableView { guard l.numberOfRows > 0 else { return }; let n = r.next(l.numberOfRows); say("\(name(v)) \(n) 行目"); l.selectRowIndexes([n], byExtendingSelection: l.allowsMultipleSelection && r.next(2) == 0); if r.next(5) == 0, let a = l.doubleAction { say("  ダブルクリック"); _ = l.sendAction(a, to: l.target) } }
    else { say("\(type(of: v)) \(name(v))"); if let c = v as? NSControl, let a = c.action { _ = c.sendAction(a, to: c.target) } }
}
func type(_ t: NSTextField) {
    let s = words[r.next(words.count)]; say("\(name(t))=「\(s.prefix(20))」"); t.stringValue = s
    let n = Notification(name: NSControl.textDidChangeNotification, object: t); (t.delegate as? NSControlTextEditingDelegate)?.controlTextDidChange?(n); NotificationCenter.default.post(n)
}
func close(_ w: NSWindow) {
    let all = views(w.contentView!).compactMap { $0 as? NSButton }.filter { $0.isEnabled && !$0.title.isEmpty }, ends = all.filter { b in closing.contains { b.title.hasPrefix($0) } }, x = w.standardWindowButton(.closeButton)
    if w.styleMask.contains(.closable), x?.isEnabled == true, x?.isHidden == false, ends.isEmpty || r.next(3) == 0 { say("閉じるボタン"); w.performClose(nil) }
    else if let b = ends.isEmpty ? all.last : ends[r.next(ends.count)] { say("「\(b.title)」で閉じる"); b.performClick(nil) } else { say("閉じる方法がない"); w.close() }
}
var slow: [String] = [], left = 0, tooLong = 0, worst = 0.0, worstOp = ""
func timed(_ what: String, _ f: () -> Void) { let t = Date(); f(); let s = Date().timeIntervalSince(t); if s > worst { worst = s; worstOp = what }; if s > 2 { slow.append("\(what) \(String(format: "%.1f", s)) 秒") } }
final class Driver: NSObject {
    var budget = 0, busy = false, since = Date(), forced = 0
    @objc func tick() {
        guard !busy, let w = NSApp.modalWindow else { return }; busy = true; defer { busy = false }
        if budget > 0 { budget -= 1; operate(w) } else { close(w); forced += 1; if forced > 30 { left += 1; out("NG モーダル「\(w.title)」が閉じない：\(ops.suffix(12))"); NSApp.abortModal(); forced = 0 } }
    }
}
let driver = Driver(); let timer = Timer(timeInterval: 0.004, target: driver, selector: #selector(Driver.tick), userInfo: nil, repeats: true); RunLoop.main.add(timer, forMode: .modalPanel)
let allowed = [30152, 30190, 30792, 30901, 30901, 30904, 30904, 30920, 30930, 30931, 30946, 30950, 30974, 30976, 31110, 31113]	// ここにない機能は動かさない
let codes = only.isEmpty ? allowed : only.filter(allowed.contains); guard !codes.isEmpty else { out("動かせる機能がない"); exit(2) }
guard EditorCore.settingsFilePath.contains("/probe8-inproc-") else { out("設定の場所が試験用でない（\(EditorCore.settingsFilePath)）：動かさない"); exit(2) }
let start = Date(); var seeds = 0, done = 0, opened = 0, per: [Int: Int] = [:]
func pixels(_ v: EditorTextView) -> Data? { let b = v.visibleRect; guard let rep = v.bitmapImageRepForCachingDisplay(in: b) else { return nil }; v.cacheDisplay(in: b, to: rep); return rep.tiffRepresentation }
for seed in first..<(first + count) {
    if Date().timeIntervalSince(start) > limit { break }
    autoreleasepool {
        r = Rng(seed); seeds += 1; ops = []; messages = []
        let u = folder.appendingPathComponent("w\(seed % 5).cpp"); try! Data(source.utf8).write(to: u)
        let d = try! NSDocumentController.shared.makeDocument(withContentsOf: u, ofType: "public.plain-text") as! SakuraDocument; NSDocumentController.shared.addDocument(d); d.makeWindowControllers(); d.showWindows()
        let c = d.editorWindowController!, v = c.textView, text = d.editor.text
        for _ in 0..<r.next(4) + 1 {
            if r.next(2) == 0 { let l = r.next(12); v.setCaret(EditorPosition(line: l, column: r.next(5))); if r.next(2) == 0 { v.setSelection(from: EditorPosition(line: l, column: 0), to: EditorPosition(line: l + r.next(2), column: r.next(6))) } }
            if r.next(3) == 0 { v.insertText(words[r.next(8)], replacementRange: NSRange(location: NSNotFound, length: 0)); say("本文に打つ") }
            let code = codes[r.next(codes.count)]; per[code, default: 0] += 1; say("［\(code)］"); driver.budget = r.next(12); driver.forced = 0
            timed("\(code)") { _ = CommandTable.perform(code, from: v); spin(0.002) }
            driver.budget = 0
            for _ in 0..<r.next(12) {
                let ws = NSApp.windows.filter { $0.isVisible && !($0.windowController is EditorWindowController) && $0.styleMask.contains(.titled) }; guard !ws.isEmpty else { break }
                let w = ws[r.next(ws.count)]; done += 1; driver.budget = r.next(6); timed(ops.last ?? "") { operate(w); spin(0.001) }
            }
            opened += 1
            for w in NSApp.windows where w.isVisible && !(w.windowController is EditorWindowController) && w.styleMask.contains(.titled) && r.next(3) > 0 { timed("閉じる") { close(w); spin(0.001) }; if w.isVisible, !w.title.isEmpty { spin(0.05); if w.isVisible { left += 1; out("NG 種 \(seed) 窓口「\(w.title)」が閉じない \(ops.suffix(8))"); w.close() } } }
        }
        if NSApp.modalWindow != nil { left += 1; out("NG 種 \(seed) モーダルが残っている \(ops.suffix(10))"); NSApp.abortModal() }
        for w in NSApp.windows where w.isVisible && !(w.windowController is EditorWindowController) && w.styleMask.contains(.titled) { w.close() }
        if d.editorWindowController?.window?.isVisible == true, c.printPreview == nil {
            c.window?.displayIfNeeded(); let one = pixels(v); v.needsDisplay = true; v.subviews.forEach { $0.needsDisplay = true }; c.window?.displayIfNeeded(); if one != pixels(v) { out("NG 種 \(seed) 描き直すと違う \(ops.suffix(30))") }
            var n = 0; while d.editor.canUndo, n < 5000 { _ = CommandTable.perform(30210, from: v); n += 1 }; if d.editor.text != text { out("NG 種 \(seed) 元に戻しても本文が違う（\(n) 回） \(ops.suffix(40))") }
        }
        for x in NSDocumentController.shared.documents { x.updateChangeCount(.changeCleared); (x as? SakuraDocument)?.close() }; spin(0.001)
        if seed % 40 == 0 { EditorCore.shutdown(savingSettings: true); if !EditorCore.startup() { out("NG 起動しない 種 \(seed)") } }
    }
}
for s in slow { out("★長い \(s)") }
out("種 \(first)〜 \(seeds) 個、対話框 \(opened) 回、操作 \(done) 回、残った \(left)、長い \(slow.count)、いちばん長い \(String(format: "%.2f", worst)) 秒（\(worstOp.prefix(60))）、\(Int(Date().timeIntervalSince(start))) 秒　\(per.sorted { $0.key < $1.key }.map { "\($0.key)×\($0.value)" }.joined(separator: " "))"); finishHost()
