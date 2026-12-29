// uncov9：単体テストでも UI テストでも動いていなかった関数（uncovered.py と grep で調べた）を、画面に出さずに動かして結果を見る（第 9 次全面測試）。
// 使い方：uncov9 [名前の一部（tab|macro|help|preview|dict|menu|fav|tree|grep|map|list|alert）] [画像の出力フォルダー]
import AppKit
import EditorBridge
import WebKit
startHost(); LaunchOptions.registerDefaults(); LastWindowCheck.terminate = { }; OutlineWindowController.hidesOnDeactivate = false
_ = SakuraDocumentController(); L10n.language = "ja"; EditorCore.uiLanguage = L10n.coreLanguage
var messages: [String] = []; EditorTextView.messageHandler = { messages.append($0 ?? "beep") }; EditorTextView.caretBlinks = { _ in false }
let only = CommandLine.arguments.dropFirst().first ?? "", shots = CommandLine.arguments.dropFirst(2).first
let folder = FileManager.default.temporaryDirectory.appendingPathComponent("probe9-uncov-\(getpid())"); try! FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
func check(_ name: String, _ ok: Bool, _ detail: String = "") { out("\(ok ? "OK" : "NG") \(name)\(detail.isEmpty ? "" : "：\(detail)")") }
func part(_ name: String, _ body: () -> Void) { if only.isEmpty || name.contains(only) { autoreleasepool { body(); spin(0.02) } } }
func write(_ name: String, _ text: String) -> URL { let u = folder.appendingPathComponent(name); try! Data(text.utf8).write(to: u); return u }
func open(_ u: URL) -> SakuraDocument { let d = try! NSDocumentController.shared.makeDocument(withContentsOf: u, ofType: "public.plain-text") as! SakuraDocument; NSDocumentController.shared.addDocument(d); d.makeWindowControllers(); d.showWindows(); spin(0.03); return d }
func closeAll() { for d in NSDocumentController.shared.documents { d.updateChangeCount(.changeCleared); (d as? SakuraDocument)?.close() }; spin(0.02) }
func shoot(_ name: String, _ v: NSView) {
    guard let shots else { return }
    let rep = v.bitmapImageRepForCachingDisplay(in: v.visibleRect)!; v.cacheDisplay(in: v.visibleRect, to: rep); try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: shots).appendingPathComponent(name + ".png"))
}
func key(_ code: UInt16, _ chars: String, _ w: NSWindow) -> NSEvent { NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, characters: chars, charactersIgnoringModifiers: chars, isARepeat: false, keyCode: code)! }
func mouse(_ type: NSEvent.EventType, _ p: NSPoint, _ w: NSWindow, clicks: Int = 1) -> NSEvent { NSEvent.mouseEvent(with: type, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: clicks, pressure: 1)! }

part("tab：TAB の矢印（短い・長い・文字）") {
    let u = write("tab.txt", "a\tb\r\n\tcd\t\tef\r\nあ\tい\r\n1234567\tx\r\n")
    for (mode, name) in [(0, "文字"), (1, "短い矢印"), (2, "長い矢印")] {
        for s in EditorCore.typeSettings { _ = EditorCore.setCommonSetting("\(mode)", section: "Types(\(s.index))", key: "bTabArrow") }
        NotificationCenter.default.post(name: TypeSettingsWindowController.didChangeNotification, object: nil, userInfo: ["index": -1])
        let d = open(u), v = d.editorWindowController!.textView; spin(0.05); shoot("tab-\(name)", v); check("TAB \(name)", v.bounds.width > 0); d.close()
    }
    for s in EditorCore.typeSettings { _ = EditorCore.setCommonSetting("0", section: "Types(\(s.index))", key: "bTabArrow") }
}
part("macro：マクロのページの File の候補") {
    let m = folder.appendingPathComponent("macros"); try! FileManager.default.createDirectory(at: m.appendingPathComponent("sub"), withIntermediateDirectories: true)
    for n in ["b.js", "a.mac", ".hidden", "日本語.js", "Z.js", "が.js"] { try! Data("".utf8).write(to: m.appendingPathComponent(n)) }
    let c = CommonSettingsWindowController(store: CoreCommonSettingsStore(), page: 0)!, i = (0..<c.dialogs.pages.count).first { c.dialogs.pages[$0].dialog == "IDD_PROP_MACRO" }!
    c.showWindow(nil); c.showPage(i); spin(0.03); let p = c.page(i); p.setText(idc("MACRODIR"), m.path)
    p.onDropDown?(idc("MACROPATH")); let box = p.control(idc("MACROPATH")) as? NSComboBox
    check("候補", box?.objectValues as? [String] == ["Z.js", "a.mac", "b.js", "が.js", "日本語.js"].sorted(), "\(box?.objectValues ?? [])")
    p.setText(idc("MACRODIR"), folder.path + "/ない"); p.onDropDown?(idc("MACROPATH")); check("ないフォルダー", box?.numberOfItems == 0); c.cancel(nil)
}
part("help：索引の説明が 2 つあるとき・_blank") {
    guard let h = HelpWindowController.shared() else { return check("ヘルプが開く", false) }
    h.showWindow(nil); h.selectTab(.index); spin(0.2)
    for word in ["ExpandParameter", "Grep", "名前を付けて保存"] {
        // 本物の「選ぶメニュー」を出させて、出そうとした所を見る（host.swift がメニューの代わりに記録する）
        menuPlace = nil; var count = 0; menuShown = { count = $0.items.count }; _ = h.selectIndex(matching: word); spin(0.05); h.showIndexTopic(nil); spin(0.05); menuShown = nil
        guard let (at, view) = menuPlace, let view, let frame = view.window?.frame else { check("索引「\(word)」", false, "候補の一覧が出ない"); continue }
        let p = view.window!.convertPoint(toScreen: view.convert(at, to: nil))
        check("索引「\(word)」：候補 \(count) 個の一覧が窓口の中に出る", frame.contains(p), "一覧の位置 \(Int(p.x)),\(Int(p.y))　窓口 \(Int(frame.minX)),\(Int(frame.minY))〜\(Int(frame.maxX)),\(Int(frame.maxY))")
    }
    h.window?.close()
}
part("preview：印刷プレビューのキーとドラッグ") {
    let d = open(write("p.txt", String(repeating: "abc あいう 12345\r\n", count: 400))), c = d.editorWindowController!; c.togglePrintPreview(); spin(0.2)
    guard let p = c.printPreview else { return check("プレビューが開く", false) }
    var printed = 0; let old = PrintPreviewController.runPrintOperation; PrintPreviewController.runPrintOperation = { _, _, done in printed += 1; done(true) }; defer { PrintPreviewController.runPrintOperation = old }
    let v = p.previewView, w = c.window!; func y() -> CGFloat { v.enclosingScrollView!.contentView.bounds.origin.y }; func x() -> CGFloat { v.enclosingScrollView!.contentView.bounds.origin.x }
    v.scroll(to: .zero); let y0 = y(); v.keyDown(with: key(125, "\u{F701}", w)); let y1 = y(); v.keyDown(with: key(126, "\u{F700}", w)); let y2 = y(); v.keyDown(with: key(121, "\u{F72D}", w)); let y3 = y(); v.keyDown(with: key(116, "\u{F72C}", w)); let y4 = y(); v.keyDown(with: key(119, "\u{F72B}", w)); let y5 = y(); v.keyDown(with: key(115, "\u{F729}", w)); let y6 = y()
    let room = v.frame.height - v.enclosingScrollView!.contentView.bounds.height
    check("↓↑ PageDown PageUp End Home", y0 == 0 && y1 == min(24, room) && y2 == 0 && y3 == min(160, room) && y4 == 0 && abs(y5 - room) < 1 && y6 == 0, "\([y0, y1, y2, y3, y4, y5, y6].map { Int($0) }) 余り \(Int(room))")
    v.keyDown(with: key(124, "\u{F703}", w)); let x1 = x(); v.keyDown(with: key(123, "\u{F702}", w)); check("→←", x() == 0, "→ で \(Int(x1))")
    v.mouseDown(with: mouse(.leftMouseDown, NSPoint(x: 300, y: 300), w)); v.mouseDragged(with: mouse(.leftMouseDragged, NSPoint(x: 300, y: 360), w)); let y7 = y(); v.mouseUp(with: mouse(.leftMouseUp, NSPoint(x: 300, y: 360), w)); check("上へドラッグ", y7 == min(60, room), "\(Int(y7))")
    v.keyDown(with: key(36, "\r", w)); check("Return で印刷", printed == 1); v.keyDown(with: key(53, "\u{1b}", w)); spin(0.05); check("Esc で戻る", c.printPreview == nil)
}
part("dict：辞書の説明をダブルクリック → 辞書のその行を開く") {
    let dict = write("d.khp", ";コメント\r\nabc /// 説明 1\\n2 行目\r\nxyz /// 説明 2\r\n"); let i = EditorCore.typeSettings.first { $0.extensions.contains("txt") }?.index ?? 1
    _ = EditorCore.setCommonSetting("1,テスト,\(dict.path)", section: "Types(\(i))", key: "KDct[00]"); _ = EditorCore.setCommonSetting("1", section: "Types(\(i))", key: "bUseKeyWordHelp"); _ = EditorCore.setCommonSetting("1", section: "Types(\(i))", key: "nKeyHelpNum")
    NotificationCenter.default.post(name: TypeSettingsWindowController.didChangeNotification, object: nil, userInfo: ["index": -1])
    let d = open(write("k.txt", "xyz abc\r\n")), v = d.editorWindowController!.textView
    let shown = v.showKeywordTip("xyz", at: NSPoint(x: 100, y: 100)); check("説明が出る", shown, "\(v.document.lookupKeywordHelp("xyz")?.info ?? "なし")")
    if shown, let help = v.document.lookupKeywordHelp("xyz") {
        v.openKeywordDictionary(help); spin(0.3); let o = NSDocumentController.shared.documents.compactMap { $0 as? SakuraDocument }.first { $0.fileURL?.lastPathComponent == "d.khp" }
        check("辞書の 3 行目が開く", o?.editorWindowController?.textView.caret.line == 2, "\(o?.editorWindowController?.textView.caret.line ?? -1)")
    }
    closeAll()
}
part("menu：カスタムメニューの特別な項目（最近のファイル・フォルダー・マクロ・ウィンドウ一覧）") {
    let e = EditorCommandSettingsEditor()!; let u = write("recent.txt", "abc\r\n"); _ = open(u); closeAll()
    _ = EditorCore.setCommonSetting("5", section: "CustMenu", key: "nCMIN[03]"); for (n, c) in [29001, 29002, 29003, 29004, 29005].enumerated() { _ = EditorCore.setCommonSetting("\(c)", section: "CustMenu", key: String(format: "nCMIF[03][%02d]", n)); _ = EditorCore.setCommonSetting("0", section: "CustMenu", key: String(format: "nCMIK[03][%02d]", n)) }
    _ = EditorCore.setCommonSettings([MacroCommands.key("File", 0): "t.js", MacroCommands.key("Name", 0): "てすと"], section: "Macro"); _ = e; if ProcessInfo.processInfo.environment["SHOW"] != nil { out("  マクロ 0 番「\(MacroCommands.entries[0].name)」「\(MacroCommands.entries[0].file)」　メニュー 3 番 \(e.codes(ofCustomMenu: 3))　\(EditorCommandSettingsEditor()!.codes(ofCustomMenu: 3))") }
    let d = open(write("m.txt", "abc\r\n")), v = d.editorWindowController!.textView; var menu: NSMenu?; CustomMenus.present = { m, _ in menu = m }
    _ = CommandTable.perform(CustomMenus.code(ofIndex: 3), from: v); spin(0.05); let titles = (menu?.items ?? []).map(\.title); check("項目が並ぶ", titles.contains { $0.contains("recent.txt") } && titles.contains { $0.contains("てすと") }, "\(titles)")
    if let item = menu?.items.first(where: { $0.title.contains("recent.txt") }) { _ = NSApp.sendAction(item.action!, to: item.target, from: item); spin(0.3); check("最近のファイルが開く", NSDocumentController.shared.documents.contains { $0.fileURL?.lastPathComponent == "recent.txt" }) }
    closeAll()
}
part("fav：履歴の管理のボタン") {
    FavoriteDialog.confirm = { _, _ in true }; FavoriteDialog.warning = { m, _ in messages.append(m) }
    for n in 0..<4 { let u = write("fav\(n).txt", "x"); _ = open(u); closeAll() }; try! FileManager.default.removeItem(at: folder.appendingPathComponent("fav2.txt"))
    let f = FavoriteDialog()!; func items() -> [String] { let h = HistoryList(kind: .file); return (0..<h.itemCount).map { (h.itemText($0) as NSString).lastPathComponent } }
    let before = items(); f.buttonClicked("IDC_BUTTON_DELETE_NOTFOUND"); let after = items(); check("存在しない項目削除", before.contains("fav2.txt") && !after.contains("fav2.txt") && after.count == before.count - 1, "\(before) → \(after)")
    f.addToExceptList(); let ex = HistoryList(kind: .exceptMRU); check("除外リストに追加", ex.itemCount >= 1, "\((0..<ex.itemCount).map { ex.itemText($0) })")
    f.setFavoriteCheck(index: 0, true); f.buttonClicked("IDC_BUTTON_DELETE_NOFAVORATE"); check("お気に入り以外削除", items().count == 1, "\(items())"); f.close()
}
part("tree：ファイルツリー設定の「...」「▼」") {
    let t = FileTreeDialogController(typeIndex: 1, folder: folder.path)!; let m = t.makePathMenu(); check("▼ の項目 8 個", m.items.count == 8, "\(m.items.map(\.title))")
    let before = t.page.text("IDC_EDIT_PATH"); for i in m.items { t.pathMenuChosen(i) }; check("変数が入る", t.page.text("IDC_EDIT_PATH") == before + "<iniroot>%MYDOC%%MYMUSIC%%MYVIDEO%%DESKTOP%%TEMP%%SAKURA%%SAKURADATA%", t.page.text("IDC_EDIT_PATH"))
}
part("list：横に並ぶ一覧（強調キーワード）の選択・使えないとき") {
    let c = CommonSettingsWindowController(store: CoreCommonSettingsStore(), page: 0)!, i = (0..<c.dialogs.pages.count).first { c.dialogs.pages[$0].dialog == "IDD_PROP_KEYWORD" }!
    c.showWindow(nil); c.showPage(i); spin(0.05); let p = c.page(i), l = p.list(idc("LIST_KEYWORD"))!; l.select(3); spin(0.02); shoot("list-選択", p.view); check("4 番目を選ぶ", l.selectedRow == 3)
    l.table.isEnabled = false; l.table.reloadData(); spin(0.02); shoot("list-使えない", p.view); c.cancel(nil)
}
part("grep：マクロの Grep・Diff") {
    let g = folder.appendingPathComponent("g"); try! FileManager.default.createDirectory(at: g, withIntermediateDirectories: true); try! Data("abc\nxyz\nabc\n".utf8).write(to: g.appendingPathComponent("1.txt"))
    let d = open(write("a.txt", "abc\r\nzzz\r\n")), v = d.editorWindowController!.textView; let old = EditorTextView.messageHandler; defer { EditorTextView.messageHandler = old }
    JSMacroRunner(view: v, source: "Editor.Grep('abc', '*.txt', '\(g.path)', 0x20 | 0x10000);", path: "/tmp/x.js").run(); spin(0.5)
    let r = NSDocumentController.shared.documents.compactMap { ($0 as? SakuraDocument)?.editor.text }.first { $0.contains("1.txt") } ?? ""; check("Editor.Grep の結果", r.contains("1.txt(1,1)") && r.contains("1.txt(3,1)"), "\(r.split(whereSeparator: \.isNewline).suffix(4))")
    let o = write("b.txt", "abc\r\nyyy\r\n"); v.window?.makeKeyAndOrderFront(nil); JSMacroRunner(view: v, source: "Editor.Diff('\(o.path)', 0);", path: "/tmp/x.js").run(); spin(0.5); shoot("diff", v); check("Editor.Diff で落ちない", true, "\(messages.suffix(2))"); closeAll()
}
part("map：ミニマップのクリック・ドラッグ・説明") {
    let d = open(write("map.txt", (0..<3000).map { "line \($0) abc" }.joined(separator: "\r\n"))), c = d.editorWindowController!, v = c.textView; _ = CommandTable.perform(31104, from: v); spin(0.2)
    func find(_ x: NSView) -> MiniMapView? { (x as? MiniMapView) ?? x.subviews.lazy.compactMap(find).first }
    guard let m = find(c.window!.contentView!) else { _ = CommandTable.perform(31104, from: v); return check("ミニマップが出る", false) }
    let w = c.window!, top = v.visibleRect.minY; let mid = m.convert(NSPoint(x: m.bounds.midX, y: m.visibleRect.midY), to: nil)
    m.mouseDown(with: mouse(.leftMouseDown, mid, w)); spin(0.03); let a = v.visibleRect.minY; m.mouseDragged(with: mouse(.leftMouseDragged, NSPoint(x: mid.x, y: mid.y - 60), w)); spin(0.03); let b = v.visibleRect.minY; m.mouseUp(with: mouse(.leftMouseUp, NSPoint(x: mid.x, y: mid.y - 60), w))
    check("クリックで動く・下へドラッグでもっと下へ", a > top && b > a, "\(Int(top)) → \(Int(a)) → \(Int(b))"); _ = CommandTable.perform(31104, from: v); closeAll()
}
part("alert：確かめの窓口（MessageBox・Popup・InputBox・エラー・大きいファイル・バックアップ）") {
    func views(_ v: NSView) -> [NSView] { [v] + v.subviews.flatMap(views) }
    var titles: [String] = [], typed: String?; let plain = NSAlert(); plain.messageText = "x"; plain.layout(); let titleOfPlainOK = plain.buttons.first?.title ?? "OK"	// ボタンを足さない NSAlert の題は macOS の言語（この小程序では中国語）
    func during(_ act: @escaping (NSWindow) -> Void) { let t = Timer(timeInterval: 0.06, repeats: false) { _ in guard let w = NSApp.modalWindow else { out("NG 窓口が出ない"); return NSApp.abortModal() }; act(w) }; RunLoop.main.add(t, forMode: .modalPanel) }
    func click(_ title: String) -> (NSWindow) -> Void { { w in let b = views(w.contentView!).compactMap { $0 as? NSButton }.filter { !$0.title.isEmpty && !$0.isHidden }; titles = b.map(\.title); if let typed { (views(w.contentView!).compactMap { $0 as? NSTextField }.first { $0.isEditable })?.stringValue = typed }; if let x = b.first(where: { $0.title == title }) { x.performClick(nil) } else { out("NG ボタンがない \(title) \(titles)"); NSApp.abortModal() } } }
    /// Return は窓口の既定のボタン（App が前にないので、キーでなく既定のボタンを押す）、Esc はキー
    func press(_ chars: String) -> (NSWindow) -> Void { { w in if chars == "\r", let b = w.defaultButtonCell?.controlView as? NSButton { b.performClick(nil) } else if !w.performKeyEquivalent(with: key(53, chars, w)) { out("NG \(chars.debugDescription) で閉じない"); NSApp.abortModal() } } }
    for type in 0...6 { let box = MacroHost.messageBoxAlert("本文", type); var got: [Int] = []; for b in box.alert.buttons { during(click(b.title)); got.append(MacroHost.messageBox("本文", type)) }
        check("MessageBox 種類 \(type)", got == box.results, "\(box.alert.buttons.map(\.title)) → \(got)") }
    for (type, d) in [(4, 0), (4, 1), (3, 2), (2, 1)] { during(press("\r")); let r = MacroHost.messageBox("本文", type | d << 8), want = MacroHost.messageBoxAlert("本文", type).results[d]; check("MessageBox 種類 \(type) 既定 \(d + 1) 番目で Return", r == want, "\(r)") }
    for (type, want) in [(0, [1]), (1, [1, 2]), (2, [3, 4, 5]), (3, [6, 7, 2]), (4, [6, 7]), (5, [4, 2])] { let names = [1: "OK", 2: "キャンセル", 3: "中止", 4: "再試行", 5: "無視", 6: "はい", 7: "いいえ"]; var got: [Int] = []; for w in want { during(click(names[w]!)); got.append(JSMacroRunner.popup("本文", 0, "題", type)) }; check("Popup 種類 \(type)", got == want, "\(got)") }
    during(press("\r")); let d2 = JSMacroRunner.popup("本文", 0, "", 4 | 0x100); check("Popup 既定のボタン 2 番目（いいえ）で Return", d2 == 7, "\(d2)")
    let t0 = Date(), late = JSMacroRunner.popup("本文", 1, "", 4); check("Popup 1 秒で閉じて -1", late == -1 && Date().timeIntervalSince(t0) < 1.6, "\(late)")
    for (text, max, button, want) in [("abc", 260, "OK", "abc"), ("abcdef", 3, "OK", "abc"), ("あ😀い", 3, "OK", "あ😀"), ("abc", 260, "キャンセル", nil)] as [(String, Int, String, String?)] { typed = text; during(click(button)); let r = MacroHost.inputBox("聞くこと", "既定", max); check("InputBox「\(text)」最大 \(max) \(button)", r == want, "\(r ?? "nil")") }; typed = nil
    typed = "あ😀"; during(click("OK")); let half = MacroHost.inputBox("聞くこと", "", 2); typed = nil; out("  InputBox で絵文字の途中まで：\(half.map { Array($0.utf16).map { String($0, radix: 16) } } ?? [])")
    during(click(titleOfPlainOK)); MacroHost.showError("題", "本文"); check("エラーの窓口", titles == [titleOfPlainOK], "\(titles)")
    for (b, want) in [("はい", true), ("いいえ", false)] { during(click(b)); check("大きいファイルを開くか \(b)", SakuraDocument.askOpenLargeFile("開きますか") == want) }
    during(click(titleOfPlainOK)); SakuraDocument.showFileNotExist("ない"); check("ファイルがない知らせ", titles == [titleOfPlainOK])
    let h = BackupAlertHandler(); for (b, want) in [("はい", BackupAnswer.yes), ("いいえ", .no), ("キャンセル", .cancel)] { during(click(b)); check("バックアップの確認 \(b)", h.confirm(title: "", message: "作れません", withCancel: true) == want) }
    during(press("\u{1b}")); check("バックアップの確認 Esc（キャンセルなし）", h.confirm(title: "題", message: "作れません", withCancel: false) == .no); during(click(titleOfPlainOK)); h.showError(title: "削除失敗", message: "/x"); check("バックアップの失敗", titles == [titleOfPlainOK])
}
finishHost()
