// S456〜S469：Windows 版のソースを 1 ファイルずつ読んで、Mac 版と違いそうな所を確かめる（1 つの項目に 1 行の結果）
//   ./host.sh build origcmp opt; OPT=1 ./host.sh run origcmp
import AppKit
import EditorBridge
startHost(); LaunchOptions.registerDefaults(); LastWindowCheck.terminate = { }; LaunchOptions.terminate = { }; EditorTextView.selectImeTarget = { _ in }; _ = SakuraDocumentController(); L10n.language = "ja"; EditorCore.uiLanguage = L10n.coreLanguage
var says: [String] = []; EditorTextView.messageHandler = { says.append($0 ?? "（音だけ）") }; var bad = 0
func result(_ ok: Bool, _ text: String) { if !ok { bad += 1 }; out("\(ok ? "OK" : "NG") \(text)") }
func temp(_ name: String, _ text: String) -> URL { let u = URL(fileURLWithPath: NSTemporaryDirectory() + "probe9-" + name); try! Data(text.utf8).write(to: u); return u }
func untitled(_ text: String = "") -> (SakuraDocument, EditorTextView) {
    let d = (try! NSDocumentController.shared.openUntitledDocumentAndDisplay(true)) as! SakuraDocument, v = d.editorWindowController!.textView; spin(0.2)
    if !text.isEmpty { _ = d.editor.insert(text, at: EditorPosition(line: 0, column: 0)); v.contentDidChange() }; return (d, v)
}
func setType(_ v: EditorTextView, _ values: [String: String]) {
    let i = v.document.typeIndex; for (k, x) in values { _ = EditorCore.setCommonSetting(x, section: "Types(\(i))", key: k) }; _ = v.document.applyTypeSettingChange(i); v.typeSettingsReloaded()
}
func done(_ d: SakuraDocument) { d.updateChangeCount(.changeCleared); d.close(); spin(0.05) }

// S456：「閉じて(無題)」の後の「オープン後自動実行マクロ」（原版 CDocFileOperation::FileClose：RunAutoMacro( m_nMacroOnOpened )）。何回動いたかはマクロの Cookie で数える
do {
    let macro = temp("opened.js", "SetCookie('window', 'n', String(Number(GetCookieDefault('window', 'n', '0')) + 1));"), values = ["Name[011]": "", "File[011]": macro.path, "ReloadWhenExecute[011]": "1", "nMacroOnOpened": "11"]
    _ = EditorCore.setCommonSettings(values, section: "Macro"); func count(_ d: SakuraDocument) -> String { d.editor.cookie(scope: "window", name: "n") ?? "0" }
    let file = temp("opened.txt", "text\n"); var d: SakuraDocument!; NSDocumentController.shared.openDocument(withContentsOf: file, display: true) { x, _, _ in d = x as? SakuraDocument }; spin(0.5)
    let first = count(d); d.closeToUntitled(nil); spin(0.3); let second = count(d)
    result(d.fileURL == nil && first == "1" && second == "2", "「閉じて(無題)」の後の自動実行マクロ：ファイルを開いた後 \(first) 回、「閉じて(無題)」の後 \(second) 回（原版は 1 回、2 回）\(d.fileURL == nil ? "" : "　※閉じていない")")
    _ = EditorCore.setCommonSettings(["Name[011]": "", "File[011]": "", "nMacroOnOpened": "-1"], section: "Macro"); MacroCommands.forgetLoaded(); done(d); unlink(macro.path); unlink(file.path)
}
// S457：補完の一覧が出たとき、最初の候補のキーワードヘルプ（原版 CHokanMgr::Search の最後の ShowTip）
do {
    let khp = temp("tip.khp", "apple /// a red fruit\napricot /// an orange fruit\n"), (d, v) = untitled("apple apricot banana\nap"); v.window!.setFrame(NSRect(x: 100, y: 200, width: 700, height: 400), display: false); spin(0.1)
    setType(v, ["bUseKeyWordHelp": "1", "KDct[00]": "1,help,\(khp.path)", "nKeyHelpNum": "1", "bUseHokanByFile": "1", "szHokanFile": "", "bUseHokanByKeyword": "0", "bHokanLoHiCase": "0"])
    func tip() -> String { v.keywordTip.map { $0.isVisible ? $0.label.stringValue : "なし" } ?? "なし" }
    func key(_ c: Int, _ code: UInt16) { _ = v.hokanHandleKey(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: v.window!.windowNumber, context: nil, characters: String(UnicodeScalar(c)!), charactersIgnoringModifiers: String(UnicodeScalar(c)!), isARepeat: false, keyCode: code)!); spin(0.05) }
    v.setCaret(EditorPosition(line: 1, column: 2)); CommandTable.perform(31430, from: v); spin(0.2); let a = v.hokanWindow?.selectedWord ?? "一覧なし", first = tip()
    key(NSDownArrowFunctionKey, 125); let second = tip(); key(NSUpArrowFunctionKey, 126); let back = tip(); result(first == "a red fruit", "補完の一覧が出たときの説明：選んでいる候補「\(a)」、説明「\(first)」、↓で「\(second)」、↑で「\(back)」（原版は出たときから「a red fruit」）")
    v.insertText("r", replacementRange: NSRange(location: NSNotFound, length: 0)); spin(0.2); let after = tip(), word = v.hokanWindow?.selectedWord ?? "一覧なし"
    result(after == (word == "apricot" ? "an orange fruit" : "なし"), "続けて 1 字打って候補が「\(word)」に変わった後の説明「\(after)」（原版は「an orange fruit」）"); v.hokanHide()
    // 画面の右端：説明は一覧の左に出る（原版 ShowKeywordHelp）。画面の外・一覧の上には出ない
    let screen = v.window!.screen?.visibleFrame ?? NSScreen.main!.visibleFrame; v.window!.setFrame(NSRect(x: screen.maxX - 330, y: 200, width: 330, height: 400), display: false); spin(0.1)
    v.selectAll(nil); v.insertText("apple apricot banana\n" + String(repeating: " ", count: 24) + "ap", replacementRange: NSRange(location: NSNotFound, length: 0)); v.setCaret(EditorPosition(line: 1, column: 26)); CommandTable.perform(31430, from: v); spin(0.2); key(NSDownArrowFunctionKey, 125)
    if let list = v.hokanWindow?.panel.frame, let t = v.keywordTip, t.isVisible { result(!t.frame.intersects(list.insetBy(dx: 2, dy: 2)) && screen.contains(t.frame), "画面の右端での説明の場所：一覧 x \(Int(list.minX))〜\(Int(list.maxX))、説明 x \(Int(t.frame.minX))〜\(Int(t.frame.maxX))、画面の右 \(Int(screen.maxX))（原版は一覧の左に出して、重ならない）") } else { result(false, "画面の右端で説明が出ない") }
    v.hokanHide(); setType(v, ["bUseKeyWordHelp": "0", "KDct[00]": "", "nKeyHelpNum": "0"]); done(d); unlink(khp.path)
}
// S458：空の新しい文書でタイプを変えたら（一時適用）、そのタイプの「デフォルトの文字コード・BOM・改行コード」になるか（原版 CEditDoc::OnChangeType「新規で無変更ならデフォルト文字コードを適用する」）
// S459：起動の引数 -TYPE・-CODE をファイルなしで使ったとき（原版 CEditWnd::SetDocumentTypeWhenCreate）
let bat = EditorCore.typeIndex(ofExtension: "bat"), batKeep = ["eDefaultCodetype", "bDefaultBom", "eDefaultEoltype"].map { ($0, Ini.type(bat).string($0) ?? "") }
Ini.type(bat).set("eDefaultCodetype", "0"); Ini.type(bat).set("bDefaultBom", "0"); Ini.type(bat).set("eDefaultEoltype", "2")
func code(_ d: SakuraDocument) -> String { "\([0: "SJIS", 2: "EUC", 4: "UTF-8"][Int(d.editor.encoding)] ?? "\(d.editor.encoding)")・\(d.editor.newLineEol == .lf ? "LF" : d.editor.newLineEol == .crlf ? "CRLF" : "\(d.editor.newLineEol.rawValue)")" }
do {
    let (d, v) = untitled(); let before = code(d); _ = d.editor.changeTypeTemporarily(bat); v.typeSettingsReloaded(); let after = code(d)
    result(d.editor.encoding == 0 && d.editor.newLineEol == .lf, "空の新しい文書で、タイプ「バッチファイル」（既定 SJIS・LF）を一時適用：前 \(before)、後 \(after)（原版は SJIS・LF）"); done(d)
    let (e, w) = untitled("text"); let b2 = code(e); _ = e.editor.changeTypeTemporarily(bat); w.typeSettingsReloaded(); result(code(e) == b2, "字を打った後の一時適用では変わらない：前 \(b2)、後 \(code(e))（原版も変わらない）"); done(e)
    var o = CommandLineOptions(); o.docType = "bat"; let (f, x) = untitled(); LaunchOptions.apply(to: x, isNew: true, options: o); result(f.editor.encoding == 0 && f.editor.newLineEol == .lf, "起動の引数 -TYPE=bat（ファイルなし）：\(code(f))（原版は SJIS・LF）"); done(f)
    o = CommandLineOptions(); o.charCode = 2; let (g, y) = untitled(); LaunchOptions.apply(to: y, isNew: true, options: o); result(g.editor.encoding == 2 && g.editor.newLineEol == .crlf, "起動の引数 -CODE=2（ファイルなし）：\(code(g))（原版は EUC・CRLF）"); done(g)
    let h = SakuraDocument.openNonexistent(URL(fileURLWithPath: NSTemporaryDirectory() + "probe9-none.bat")); spin(0.2); result(h.editor.encoding == 0 && h.editor.newLineEol == .lf, "まだないファイル .bat を開く：\(code(h))（原版は SJIS・LF）　知らせ \(says.last ?? "なし")"); done(h)
}
for (k, v) in batKeep { Ini.type(bat).set(k, v) }
// S461：長い行の中でカーソルを動かしたとき、左右に 4 桁の余白を残して横にスクロールする（原版 CCaret::MoveCursor の SCROLLMARGIN_LEFT・RIGHT）
do {
    let (d, v) = untitled(String(repeating: "0123456789", count: 40) + "\n"); v.window!.setFrame(NSRect(x: 100, y: 200, width: 700, height: 400), display: false); _ = d.editor.setWrap(.none, columns: 80); v.contentDidChange(); spin(0.1); v.setCaret(EditorPosition(line: 0, column: 0)); var right = 99.0, left = 99.0
    for _ in 0..<200 { v.moveRight(nil); right = min(right, (v.visibleRect.maxX - v.caretRect.minX) / v.charWidth) }; for _ in 0..<150 { v.moveLeft(nil); left = min(left, (v.caretRect.minX - v.visibleRect.minX - v.textOriginX) / v.charWidth) }
    result(right >= 3.5 && left >= 3.5, String(format: "長い行の中を → で 200 桁、← で 150 桁：画面の右端まで最少 %.1f 桁、左端まで最少 %.1f 桁（原版はどちらも 4 桁）", right, left)); done(d)
}
// S463：ツールバーの「折返」（原版 CMainToolBar::CreateToolBar：折返は前のボタンの印になる。並びには残らないので、後に区切りが続いても折り返し、初めの折返は何もしない）
do {
    let editor = EditorCommandSettingsEditor()!, sep = editor.toolbarSeparatorButton, wrap = editor.toolbarWrapButton, buttons = editor.toolbarButtons.map(\.intValue).filter { editor.kind(ofToolbarButton: $0) == 0 }, keep = editor.toolbarButtons.map(\.stringValue)
    func set(_ list: [String]) { var v = ["nToolBarButtonNum": String(list.count)]; for (i, x) in list.enumerated() { v[String(format: "nTBB[%03d]", i)] = x }; _ = EditorCore.setCommonSettings(v, section: "Toolbar") }
    /// 原版：段ごとのボタンの数と、段の初めが区切りか。後ろにボタンがない折返は比べない（部品の高さの数え方が分からない）
    func original(_ kinds: [Int]) -> [String] {
        var a: [(kind: Int, wrap: Bool)] = []
        for k in kinds { if k != 0, let l = a.last, l.kind != 0 { a.removeLast() }; if k == 2 { if !a.isEmpty { a[a.count - 1].wrap = true } } else { a.append((k, false)) } }
        var rows = [""]; for (i, x) in a.enumerated() { rows[rows.count - 1] += x.kind == 0 ? "■" : "|"; if x.wrap && i + 1 < a.count { rows.append("") } }; return rows
    }
    func now() -> [String] { var rows = [""]; for i in EditorToolbarView.currentItems().items { switch i { case .button: rows[rows.count - 1] += "■"; case .separator: rows[rows.count - 1] += "|"; case .wrap: rows.append("") } }; if rows.count > 1, rows.last == "" { rows.removeLast() }; return rows }
    func number(_ k: Int, _ i: Int) -> String { String(k == 0 ? buttons[i % buttons.count] : k == 1 ? sep : wrap) }
    for (name, kinds) in [("ボタン・折返・区切り・ボタン", [0, 2, 1, 0]), ("初めに折返", [2, 0, 0]), ("区切り・折返", [0, 1, 2, 0]), ("折返だけ", [0, 0, 2, 0])] {
        set(kinds.enumerated().map { number($1, $0) }); let (n, o) = (now(), original(kinds)); result(n == o, "ツールバーの折返（\(name)）：\(n.map { $0.isEmpty ? "（空の段）" : $0 }.joined(separator: " ⏎ "))（原版は \(o.joined(separator: " ⏎ "))）　高さ \(Int(EditorToolbarView(items: EditorToolbarView.currentItems().items, flat: true).fittingHeight(forWidth: 800)))")
    }
    var random = SystemRandomNumberGenerator(), wrong = 0, sample = ""
    for _ in 0..<300 { let kinds = (0..<Int.random(in: 1...10, using: &random)).map { _ in [0, 0, 0, 1, 2].randomElement(using: &random)! }; set(kinds.enumerated().map { number($1, $0) }); if now() != original(kinds) { wrong += 1; if sample.isEmpty { sample = "例 \(kinds)" } } }
    result(wrong == 0, "ツールバーのボタン・区切り・折返の並び（でたらめに 300 通り）：原版と段が違う \(wrong) 通り \(sample)"); set(keep)
}
// S464：マクロの命令の引数（原版 CMacro::HandleCommand → CViewCommander：ページ移動の行数、矩形選択のロック、貼り付けのオプション、確認しない開き直し、キーワードヘルプの ON・OFF）
do {
    let (d, v) = untitled((1...200).map { "line \($0)" }.joined(separator: "\n") + "\n"); spin(0.1)
    func call(_ code: Int, _ args: String...) { _ = MacroHost.handleCommand(code, args, view: v) }
    func from(_ line: Int, _ body: () -> Void) -> Int { v.clearSelection(); v.setCaret(EditorPosition(line: line, column: 2)); v.scrollCaretToVisible(); body(); return v.caret.line }
    func set(_ key: String, _ value: String) { Ini.common.set(key, value) }
    let moved = [from(0) { call(30341, "5") }, from(50) { call(30340, "3") }, from(0) { call(30343, "7") }, from(50) { call(30342, "4") }]
    result(moved == [5, 47, 7, 46], "マクロ HalfPageDown(5)・HalfPageUp(3)・PageDown(7)・PageUp(4)：0→\(moved[0])・50→\(moved[1])・0→\(moved[2])・50→\(moved[3])（原版は 5・47・7・46）　画面は \(v.viewRowCount) 行")
    let selected = [from(0) { call(30441, "5") }, from(50) { call(30440, "3") }, from(0) { call(30443, "7") }, from(50) { call(30442, "4") }]
    result(selected == [5, 47, 7, 46], "マクロ HalfPageDown_Sel(5)・HalfPageUp_Sel(3)・PageDown_Sel(7)・PageUp_Sel(4)：\(selected)（原版は [5, 47, 7, 46]）")
    let boxed = [from(0) { call(30541, "5", "1") }, from(50) { call(30540, "3", "1") }, from(0) { call(30543, "7", "1") }, from(50) { call(30542, "4", "1") }]
    result(boxed == [5, 47, 7, 46], "マクロ HalfPageDown_BoxSel(5,1) など 4 つ：\(boxed)（原版は [5, 47, 7, 46]）")
    for common in [true, false] {
        set("bBoxSelectLock", common ? "1" : "0"); var got: [String] = [], want: [String] = []
        for (name, code, args, lock) in [("Right_BoxSel()", 30514, [String](), true), ("Right_BoxSel(0)", 30514, ["0"], common), ("Right_BoxSel(1)", 30514, ["1"], true), ("Right_BoxSel(2)", 30514, ["2"], false), ("GoLineEnd_BoxSel(0,2)", 30533, ["0", "2"], false), ("PageDown_BoxSel(0,1)", 30543, ["0", "1"], true)] {
            _ = from(3) { _ = MacroHost.handleCommand(code, args, view: v) }; got.append("\(name) \(v.selectingLock ? "する" : "しない")"); want.append("\(name) \(lock ? "する" : "しない")")
        }
        let wrong = zip(got, want).filter { $0 != $1 }.map(\.0); result(wrong.isEmpty, "マクロの矩形選択のロック（共通設定「矩形選択移動で選択をロックする」\(common ? "オン" : "オフ")）：6 つのうち原版と違う \(wrong.count) つ \(wrong.joined(separator: "、"))")
    }
    set("bBoxSelectLock", "1"); v.clearSelection(); v.selectingLock = false; done(d)
}
do {
    let keys = ["bConvertEOLPaste", "bEnableLineModePaste", "bAutoColmnPaste"], keep = keys.map { Ini.common.string($0) ?? "" }
    /// 貼り付けた後の本文（改行は見える字に）
    func paste(_ text: String, _ type: NSPasteboard.PasteboardType?, _ option: String, _ settings: String) -> String {
        for k in keys { Ini.common.set(k, settings) }; let (d, v) = untitled("ab\r\ncd\r\n"); defer { done(d) }
        let b = v.pasteboard; b.clearContents(); b.declareTypes([.string] + (type.map { [$0] } ?? []), owner: nil); b.setString(text, forType: .string); if let type { b.setData(Data(), forType: type) }
        v.setCaret(EditorPosition(line: 0, column: 1)); _ = MacroHost.handleCommand(30604, [option], view: v)
        return d.editor.text.replacingOccurrences(of: "\r\n", with: "↵").replacingOccurrences(of: "\n", with: "↓").replacingOccurrences(of: "\r", with: "←")
    }
    for (name, text, type, option, settings, want) in [("改行コード変換有効", "x\ny", nil, "1", "0", "ax↵yb↵cd↵"), ("改行コード変換無効", "x\ny", nil, "2", "1", "ax↓yb↵cd↵"), ("ラインモード貼り付け有効", "xy", EditorTextView.lineSelectType, "4", "0", "xy↵ab↵cd↵"), ("ラインモード貼り付け無効", "xy", EditorTextView.lineSelectType, "8", "1", "axyb↵cd↵"), ("矩形コピーは常に矩形貼り付け", "xx\r\nyy\r\n", EditorTextView.columnSelectType, "16", "0", "axxb↵cyyd↵"), ("矩形コピーは常に通常貼り付け", "xx\r\nyy\r\n", EditorTextView.columnSelectType, "32", "1", "axx↵yy↵b↵cd↵")] as [(String, String, NSPasteboard.PasteboardType?, String, String, String)] {
        let got = paste(text, type, option, settings); result(got == want, "マクロ Paste(\(option))（\(name)。共通設定は逆）：\(got)（原版は \(want)）")
    }
    for (k, x) in zip(keys, keep) { Ini.common.set(k, x) }
}
do {
    let url = temp("noconfirm.txt", "abc\r\n"); var opened: SakuraDocument?; NSDocumentController.shared.openDocument(withContentsOf: url, display: true) { x, _, _ in opened = x as? SakuraDocument }; spin(0.4); let d = opened!, v = d.editorWindowController!.textView
    var asked = 0; let confirm = SakuraDocument.confirmReload; SakuraDocument.confirmReload = { _ in asked += 1; return false }
    _ = d.editor.insert("x", at: EditorPosition(line: 0, column: 0)); v.contentDidChange(); _ = MacroHost.handleCommand(30119, ["1"], view: v); spin(0.1)
    result(asked == 0 && d.editor.line(at: 0).hasPrefix("abc"), "マクロ FileReopen(1)（変更あり。1 は「確認しない」）：確認 \(asked) 回、本文 \(d.editor.line(at: 0).prefix(4))（原版は確認 0 回で読み直して abc）"); SakuraDocument.confirmReload = confirm
    let keep = EditorTextView.useCaretKeyWord; var states: [Bool] = []; for (before, n) in [(true, "1"), (false, "1"), (true, "2"), (false, "2"), (true, "0"), (false, "0")] { EditorTextView.useCaretKeyWord = before; _ = MacroHost.handleCommand(31431, [n], view: v); states.append(EditorTextView.useCaretKeyWord) }; EditorTextView.useCaretKeyWord = keep
    result(states == [true, true, false, false, false, true], "マクロ ToggleKeySearch(1)・(2)・(0)（1 はオン、2 はオフ、0 は切り替え）：オン・オフから \(states.map { $0 ? "オン" : "オフ" })（原版は オン・オン・オフ・オフ・オフ・オン）")
    var word = "（出ない）"; TagJumpListDialogController.runModal = { word = $0.page.text("IDC_KEYWORD"); return false }; _ = MacroHost.handleCommand(30946, ["foo"], view: v); TagJumpListDialogController.runModal = nil
    result(word == "foo", "マクロ TagJumpKeyword(\"foo\")：ダイアログのキーワード「\(word)」（原版は「foo」）")
    var name = "（出ない）", encoding = "", eol = ""; panelSeen = { panel in
        name = panel.nameFieldStringValue; func pop(_ x: NSView) -> [NSPopUpButton] { (x as? NSPopUpButton).map { [$0] } ?? x.subviews.flatMap(pop) }
        let all = panel.accessoryView.map(pop) ?? []; encoding = all.first { $0.accessibilityIdentifier() == "encoding" }?.titleOfSelectedItem ?? "？"; eol = all.first { $0.accessibilityIdentifier() == "eol" }?.titleOfSelectedItem ?? "？"
    }
    _ = MacroHost.handleCommand(30104, ["given.txt", "0", "2"], view: v); spin(0.3); panelSeen = nil
    result(name == "given.txt" && encoding.contains("SJIS") && eol.contains("LF (UNIX)"), "マクロ FileSaveAsDialog(\"given.txt\", 0, 2)：初めの名前「\(name)」、文字コード「\(encoding)」、改行コード「\(eol)」（原版は given.txt・SJIS・LF）")
    var chosen = 0; let choose = EditorTextView.chooseCharset; EditorTextView.chooseCharset = { _, _, _, end in chosen += 1; end(nil) }; let was = d.editor.encoding; _ = MacroHost.handleCommand(31010, ["99"], view: v); EditorTextView.chooseCharset = choose
    result(chosen == 1 && d.editor.encoding == was, "マクロ ChgCharSet(99)（99 は自動選択）：ダイアログ \(chosen) 回、文字コード \(was) → \(d.editor.encoding)（原版はダイアログを出す。キャンセルすれば変わらない）")
    done(d); try? FileManager.default.removeItem(at: url)
}
// S465：「キーマクロの読み込み」で JScript（.js）を選んでから「キーマクロの実行」（原版 CSMacroMgr::Load は拡張子で種類を決めるので、そのまま実行する）
do {
    let js = temp("load.js", "Editor.InsText('from js');\r\n"), mac = temp("load.mac", "InsText('from mac');\r\n"); let (d, v) = untitled("")
    let recorder = KeyMacroRecorder.shared, keep = (recorder.keyMacroFileName, recorder.calls, recorder.loadedKeyMacro), show = MacroHost.showError; var shown: [String] = []; MacroHost.showError = { shown.append($1) }
    func run(_ url: URL) -> String { shown = []; _ = d.editor.delete(EditorRange(from: EditorPosition(line: 0, column: 0), to: d.editor.endPosition)); v.contentDidChange(); v.setCaret(EditorPosition(line: 0, column: 0)); recorder.keyMacroFileName = url.path; v.execKeyMacro(nil); spin(0.1); return d.editor.text }
    let a = run(mac), b = run(js), said = shown.map { $0.replacingOccurrences(of: "\n", with: "／") }.map { $0.replacingOccurrences(of: js.path, with: js.lastPathComponent) }
    result(a == "from mac" && b == "from js", "「キーマクロの読み込み」で選んだファイルの実行：.mac →「\(a)」、.js →「\(b)」\(said.isEmpty ? "" : "、知らせ \(said)")（原版はどちらも実行する）")
    MacroHost.showError = show; recorder.keyMacroFileName = keep.0; recorder.calls = keep.1; recorder.loadedKeyMacro = keep.2; done(d); for u in [js, mac] { try? FileManager.default.removeItem(at: u) }
}
// S466：ルーラーの折り返し桁（原版 CRuler::DrawRulerBg：終わりは大きい目盛りだけで、10 の倍数でも数字を書かない）
do {
    let (d, v) = untitled("text\n"); v.window!.setFrame(NSRect(x: 100, y: 200, width: 700, height: 400), display: false); spin(0.1); var last: [String] = []
    for columns in [40, 45] { _ = d.editor.setWrap(.settingWidth, columns: columns); v.contentDidChange(); last.append(v.rulerView?.makeLayout()?.numbers.last?.text ?? "なし") }
    result(last == ["3", "4"], "ルーラーの最後の数字：40 桁で折り返すとき「\(last[0])」、45 桁のとき「\(last[1])」（原版は「3」「4」。折り返し桁の所には書かない）"); done(d)
}
// S467：行末より右のキャレット（フリーカーソル・矩形選択）が窓口の右の外へ出たら、横にスクロールする
// （原版 CEditView::GetRightEdgeForScrollBar：「折り返さない」は 本文・選択・フリーカーソルのキャレット の右端＋3 桁、折り返すときは折り返し桁まで）
do {
    let keep = Ini.common.string("bIsFreeCursorMode") ?? ""
    for (free, box) in [(true, false), (false, true)] {
        for wrap in [EditorWrapMethod.none, .settingWidth] {
            Ini.common.set("bIsFreeCursorMode", free ? "1" : "0"); let (d, v) = untitled("ab\ncd\nef\n"); v.window!.setFrame(NSRect(x: 100, y: 200, width: 700, height: 400), display: false); spin(0.1)
            _ = d.editor.setWrap(wrap, columns: 120); v.contentDidChange(); v.setCaret(EditorPosition(line: 0, column: 0)); let shown = Int((v.visibleRect.width - v.textOriginX) / v.charWidth), full = v.frame.width; var hidden = 0
            for _ in 0..<110 { if box { CommandTable.perform(30514, from: v) } else { v.moveRight(nil) }; if v.caretRect.minX > v.visibleRect.maxX { hidden += 1 } }
            let column = Int((v.caretRect.minX - v.textOriginX) / v.charWidth), left = v.visibleRect.minX	// 3 桁戻っても画面は動かない。行頭へ戻れば幅も元に戻る
            for _ in 0..<3 { if box { CommandTable.perform(30513, from: v) } else { v.moveLeft(nil) }; if ProcessInfo.processInfo.environment["DBG467"] != nil { out("  x \(v.visibleRect.minX) 幅 \(v.frame.width) キャレット \(v.caretRect.minX) 前 \(left)") } }
            let stays = v.visibleRect.minX == left; v.setCaret(EditorPosition(line: 0, column: 0)); v.scrollCaretToVisible(); v.scrollCaretToVisible(); let back = v.visibleRect.minX == 0 && (wrap != .none || v.frame.width == full)
            result(hidden == 0 && column == 110 && stays && back, "\(free ? "フリーカーソル" : "矩形選択")・\(wrap == .none ? "折り返さない" : "120 桁で折り返す")：→ を 110 回押すと \(column) 桁目、画面は \(shown) 桁、キャレットが見えなかった回数 \(hidden)\(stays ? "" : "、3 桁戻ると画面が動く")\(back ? "" : "、行頭へ戻っても幅が残る")（原版は 0。横にスクロールする）"); done(d)
        }
    }
    Ini.common.set("bIsFreeCursorMode", keep.isEmpty ? "0" : keep)
}
// S468：同じ窓口で読み直した・別のファイルを開いた・「閉じて(無題)」の後、前の文書の「移動履歴」と「上書き」が残らない
// （原版 CEditView::OnAfterLoad・CEditWnd::InitAllViews の m_cHistory->Flush()、CEditDoc::InitDoc の SetInsMode(共通設定)）
do {
    let a = temp("state-a.txt", (1...50).map { "a\($0)" }.joined(separator: "\n") + "\n"), b = temp("state-b.txt", "b\n"); let standard = Ini.common.string("bIsINSMode") ?? "1"
    for (name, action) in [("開き直す", { (d: SakuraDocument) in d.reopen(encoding: d.editor.encoding, confirm: false) }), ("閉じて開く", { d in d.replace(with: b) }), ("閉じて(無題)", { d in d.closeToUntitled(nil) })] {
        var opened: SakuraDocument?; NSDocumentController.shared.openDocument(withContentsOf: a, display: true) { x, _, _ in opened = x as? SakuraDocument }; spin(0.4); let d = opened!, v = d.editorWindowController!.textView
        v.setCaret(EditorPosition(line: 40, column: 0)); v.jumpHistorySet(nil); v.setCaret(EditorPosition(line: 10, column: 0)); d.editor.insertMode = standard == "0"; action(d); spin(0.3)
        let marks = v.jumpHistory.marks.count; v.jumpHistoryPrev(nil); let line = v.caret.line
        result(marks == 0 && d.editor.insertMode == (standard != "0"), "「\(name)」の後：前の文書の移動履歴 \(marks) 個（「移動履歴: 前へ」で \(line + 1) 行目）、\(d.editor.insertMode ? "挿入" : "上書き")（原版は 0 個・\(standard != "0" ? "挿入" : "上書き")。共通設定の既定に戻る）"); done(d)
    }
    for u in [a, b] { try? FileManager.default.removeItem(at: u) }
}
// S469：ほかのペインのスクロールバー・ルーラーを押したら、そのペインが作業中のペインになる（原版 CEditView の WM_MOUSEACTIVATE → MYWM_SETACTIVEPANE）
do {
    let (d, v) = untitled((1...300).map { "line \($0)" }.joined(separator: "\n") + "\n"), c = d.editorWindowController!, w = c.window!
    w.setFrame(NSRect(x: 100, y: 200, width: 700, height: 520), display: false); _ = CommandTable.perform(31310, from: v); spin(0.3)
    let shown = Array(c.splitState.visiblePanes)
    func press(_ view: NSView, _ p: NSPoint) {
        let at = view.convert(p, to: nil)
        func make(_ t: NSEvent.EventType) -> NSEvent { NSEvent.mouseEvent(with: t, location: at, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: t == .leftMouseDown ? 1 : 0)! }
        NSApp.postEvent(make(.leftMouseUp), atStart: false); w.sendEvent(make(.leftMouseDown)); spin(0.3)
    }
    for what in ["本文", "縦のスクロールバー", "ルーラー"] {
        c.setActivePane(shown[0], focus: true); spin(0.1); let other = c.panes[shown[1]], scroll = other.enclosingScrollView as! EditorPaneScrollView; scroll.scrollerStyle = .legacy; scroll.tile()
        let before = c.activePaneIndex, top = other.visibleRect.minY
        switch what {
        case "本文": press(other, NSPoint(x: other.textOriginX + 20, y: other.visibleRect.minY + 30))
        case "ルーラー": if let r = scroll.rulerView, scroll.isRulerVisible { press(r, NSPoint(x: r.bounds.midX, y: r.bounds.midY)) } else { out("ルーラーなし") }
        default: if let s = scroll.verticalScroller { press(s, NSPoint(x: s.bounds.midX, y: s.isFlipped ? s.bounds.maxY - 20 : 20)) }
        }
        result(c.activePaneIndex == shown[1] && w.firstResponder === other, "\(what)を押した：作業中のペイン \(before) → \(c.activePaneIndex)（押したのは \(shown[1])）、表示の上端 \(Int(top)) → \(Int(other.visibleRect.minY))")
    }
    done(d)
}
out("だめ \(bad)"); finishHost()
