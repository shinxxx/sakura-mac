// S439：「検索」「置換」のダイアログを動かして閉じ、もう一度開いたとき、前の位置に出るか（原版 CDialog::OnDestroy で m_xPos・m_yPos を覚え、SetDialogPosSize で戻す。
//   m_cDlgFind・m_cDlgReplace は CEditWnd の中にあるので、編集ウィンドウを閉じるまで覚えている）
//   ./host.sh build dlgpos opt; OPT=1 ./host.sh run dlgpos
import AppKit
import EditorBridge
startHost(); LaunchOptions.registerDefaults(); LastWindowCheck.terminate = { }; LaunchOptions.terminate = { }; OutlineWindowController.hidesOnDeactivate = false; SearchPanelBase.hidesOnDeactivate = false
EditorTextView.selectImeTarget = { _ in }; _ = SakuraDocumentController(); L10n.language = "ja"; EditorCore.uiLanguage = L10n.coreLanguage
let d = SakuraDocument(); NSDocumentController.shared.addDocument(d); d.makeWindowControllers(); let c = d.editorWindowController!, v = c.textView, w = c.window!
_ = d.editor.insert("foo bar\nfoo\n", at: EditorPosition(line: 0, column: 0)); v.contentDidChange(); d.updateChangeCount(.changeCleared)
w.setFrame(NSRect(x: 200, y: 200, width: 800, height: 500), display: false); w.orderFront(nil); spin(0.2)
var bad = 0
func check(_ name: String, _ open: () -> Void, _ panel: () -> NSWindow?) {
    open(); spin(0.1); guard let p = panel() else { out("！\(name) が開かない"); bad += 1; return }
    let first = p.frame.origin; p.setFrameOrigin(NSPoint(x: first.x + 180, y: first.y - 260)); let moved = p.frame.origin; p.performClose(nil); spin(0.1); let closed = !p.isVisible
    open(); spin(0.1); let again = panel()!.frame.origin, ok = closed && abs(again.x - moved.x) < 1 && abs(again.y - moved.y) < 1; if !ok { bad += 1 }
    out("\(ok ? "OK" : "NG") \(name)：最初 \(first)、動かした \(moved)、閉じた \(closed)、もう一度開く \(again)（原版は動かした位置）"); panel()?.performClose(nil); spin(0.05)
}
check("検索", { v.showFindPanel(nil) }, { v.findPanel?.window })
check("置換", { v.showReplacePanel(nil) }, { v.replacePanel?.window })
// S440：折り返した 1 行（論理行は 1 つ）の中で 2 行以上に見えている選択をして「置換」を開くと、「選択範囲」になるか（原版 Command_REPLACE_DIALOG：!GetSelect().IsLineOne() はレイアウト行）
func subviews(_ x: NSView) -> [NSView] { [x] + x.subviews.flatMap(subviews) }
func area(_ what: String, _ from: Int, _ to: Int, _ want: Bool) {
    v.setCaret(EditorPosition(line: 0, column: from)); v.modifySelection { v.setCaret(EditorPosition(line: 0, column: to)) }; v.showReplacePanel(nil); spin(0.1)
    let radio = subviews(v.replacePanel!.window!.contentView!).first { $0.identifier?.rawValue == "replaceSelectedArea" || $0.accessibilityIdentifier() == "replaceSelectedArea" } as? NSButton
    let got = radio?.state == .on, rows = v.selectionLayoutRange.map { $0.to.line - $0.from.line + 1 } ?? 0; if got != want { bad += 1 }
    out("\(got == want ? "OK" : "NG") \(what)（画面では \(rows) 行）：原版は「\(want ? "選択範囲" : "ファイル全体")」、Mac は「\(got ? "選択範囲" : "ファイル全体")」"); v.replacePanel?.window?.performClose(nil); spin(0.05)
}
_ = d.editor.setWrap(.settingWidth, columns: 20); _ = d.editor.insert("the cat and the dog and the bird and the fish and the frog and the end\nthe second\n", at: EditorPosition(line: 0, column: 0)); v.contentDidChange(); spin(0.1)
area("折り返した行の中で 5 文字目〜12 文字目", 4, 11, false)
area("折り返した行の中で 5 文字目〜50 文字目", 4, 50, true)
// 矩形選択で「置換」を開く（原版は GetSelect() が 2 行以上なら「選択範囲」。矩形も同じ）
func radioState() -> Bool { (subviews(v.replacePanel!.window!.contentView!).first { $0.accessibilityIdentifier() == "replaceSelectedArea" || $0.identifier?.rawValue == "replaceSelectedArea" } as? NSButton)?.state == .on }
func box(_ what: String, _ b: EditorBoxRange, _ want: Bool) {
    v.setBoxSelection(b); v.showReplacePanel(nil); spin(0.1); let got = radioState(); if got != want { bad += 1 }
    out("\(got == want ? "OK" : "NG") \(what)：原版は「\(want ? "選択範囲" : "ファイル全体")」、Mac は「\(got ? "選択範囲" : "ファイル全体")」"); v.replacePanel?.window?.performClose(nil); v.clearSelection(); spin(0.05)
}
let u = Int(v.charWidth)
box("矩形選択 3 行", EditorBoxRange(top: 0, bottom: 2, left: 2 * u, right: 6 * u), true)
box("矩形選択 1 行", EditorBoxRange(top: 1, bottom: 1, left: 2 * u, right: 6 * u), false)
// S442：「すべて置換」を途中でキャンセルしたら、「置換ダイアログを自動的に閉じる」でもダイアログは開いたまま（原版 CDlgReplace：if( !m_bCanceled )）
_ = d.editor.setWrap(.none, columns: 80); v.selectAll(nil); v.insertText(Array(repeating: "foo bar", count: 20000).joined(separator: "\n"), replacementRange: NSRange(location: NSNotFound, length: 0)); spin(0.1)
var says: [String] = []; EditorTextView.messageHandler = { says.append($0 ?? "（音だけ）") }
let keep = EditorCore.searchSettings; keep.autoCloseReplace = true; EditorCore.searchSettings = keep
for cancel in [false, true] {
    v.setCaret(EditorPosition(line: 0, column: 0)); v.showReplacePanel(nil); spin(0.1); let page = v.replacePanel!, all = subviews(page.window!.contentView!)
    func field(_ id: String) -> NSComboBox? { all.first { $0.accessibilityIdentifier() == id || $0.identifier?.rawValue == id } as? NSComboBox }
    field("replaceText")?.stringValue = cancel ? "baz" : "foo"; field("replaceText2")?.stringValue = cancel ? "foo" : "baz"
    ReplaceRunningPanel.showDelay = 0; ReplaceRunningPanel.onUpdate = cancel ? { $0.pressCancel() } : nil
    page.replaceAll(nil); spin(0.1); ReplaceRunningPanel.onUpdate = nil; let open = page.window!.isVisible, want = cancel; if open != want { bad += 1 }
    out("\(open == want ? "OK" : "NG") すべて置換（\(cancel ? "途中でキャンセル" : "最後まで")）、「自動的に閉じる」：メッセージ \(says.last ?? "なし")、ダイアログ \(open ? "開いたまま" : "閉じた")（原版は\(want ? "開いたまま" : "閉じる")）"); page.window?.performClose(nil); spin(0.05)
}
// S441：「指定行へジャンプ」の PL/SQL のブロックの一覧（原版 CDlgJump::SetData：アウトライン解析が PL/SQL のタイプのとき、パッケージの仕様部・本体を並べ、本体があれば「処理する」に印を付け、行を入れる）
let sql = SakuraDocument(); let path = NSTemporaryDirectory() + "probe9-jump.sql"
try! "CREATE OR REPLACE PACKAGE pkg AS\n  PROCEDURE a;\nEND pkg;\n/\nCREATE OR REPLACE PACKAGE BODY pkg AS\n  PROCEDURE a IS\n  BEGIN\n    NULL;\n  END a;\nEND pkg;\n/\n".write(toFile: path, atomically: true, encoding: .utf8)
if let doc = try? SakuraDocument(contentsOf: URL(fileURLWithPath: path), ofType: "public.plain-text") {
    NSDocumentController.shared.addDocument(doc); doc.makeWindowControllers(); let c2 = doc.editorWindowController!; c2.window!.orderFront(nil); spin(0.2)
    c2.textView.showJumpDialog(nil); spin(0.3); let content = JumpDialogController.shared.content, all = content.map(subviews) ?? []
    func v2<T>(_ id: String, _ t: T.Type) -> T? { all.first { $0.accessibilityIdentifier() == id || $0.identifier?.rawValue == id } as? T }
    let list = v2("jumpPlsqlBlocks", NSComboBox.self), check = v2("jumpPlsql", NSButton.self), line = v2("jumpPlsqlLine", NSTextField.self), ok = (list?.numberOfItems ?? 0) == 2 && check?.state == .on && line?.stringValue == "5"; if !ok { bad += 1 }
    out("\(ok ? "OK" : "NG") 指定行へジャンプ（.sql、タイプ \(doc.editor.typeIndex)）：一覧 \(list?.numberOfItems ?? -1) 項（原版は 2 項）、「PL/SQLコンパイルエラー行を処理する」 \(check?.state == .on)（原版は印が付く）、行目 \(line?.stringValue ?? "?")（原版は 5）"); if let s = c2.window!.attachedSheet { c2.window!.endSheet(s) }; spin(0.3)
} else { out("！.sql を開けない"); bad += 1 }
// S444：「DIFF差分表示」の一覧のダブルクリックは OK（原版 CDlgDiff::OnLbnDblclk）
let d3 = SakuraDocument(); NSDocumentController.shared.addDocument(d3); d3.makeWindowControllers(); d3.editorWindowController!.window!.orderFront(nil); spin(0.1)
if let diff = DiffDialogController(view: v), let list = diff.page.list("IDC_LIST_DIFF_FILES") {
    let ok = list.onDoubleClick != nil; if !ok { bad += 1 }; out("\(ok ? "OK" : "NG") 「DIFF差分表示」の一覧（\(diff.others.count) 項）をダブルクリック：\(ok ? "OK と同じ" : "何も起きない")（原版は OK と同じ。「ファイル内容比較」の一覧は \(CompareDialogController(view: v)?.page.list("IDC_LIST_FILES")?.onDoubleClick != nil ? "OK と同じ" : "何も起きない")）")
}
// S445：2 GB より大きいファイルの「ファイルのプロパティ」の大きさ（原版は 2 GB より大きいファイルを開けないので %d で足りる）
let big = NSTemporaryDirectory() + "probe9-big.txt"; FileManager.default.createFile(atPath: big, contents: Data("abc\n".utf8))
if let doc = try? SakuraDocument(contentsOf: URL(fileURLWithPath: big), ofType: "public.plain-text") {
    truncate(big, 2_576_980_377); let last = EditorTextView.filePropertyText(of: doc.editor).split(whereSeparator: \.isNewline).last.map(String.init) ?? "?"; unlink(big)
    let ok = last.contains("2576980377") || last.contains("2,576,980,377"); if !ok { bad += 1 }; out("\(ok ? "OK" : "NG") 2,576,980,377 バイトのファイルのプロパティ：「\(last)」")
}
// S446：数値の欄に全角の数字が入ったとき（日本語入力のまま打つと入る。原版は数値の欄で IME を閉じるので入らない）
says = []; v.setCaret(EditorPosition(line: 0, column: 0)); v.showJumpDialog(nil); spin(0.3)
if let content = JumpDialogController.shared.content, let f = subviews(content).first(where: { $0.accessibilityIdentifier() == "jumpLine" }) as? NSTextField, let b = subviews(content).first(where: { $0.accessibilityIdentifier() == "jumpOK" }) as? NSButton {
    f.stringValue = "１２"; b.performClick(nil); spin(0.3); let line = v.caret.line + 1; if line != 12 { bad += 1 }
    out("\(line == 12 ? "OK" : "NG") 指定行へジャンプに全角の「１２」：\(line) 行目、メッセージ \(says.last ?? "なし")"); if let s = w.attachedSheet { w.endSheet(s) }
} else { out("！行番号の欄がない"); bad += 1 }
// S447：「印刷ページ設定」のフォント高に 1 桁の数を入れて Tab で次へ（原版は OnEnKillFocus で行数・桁数・大きさを計算し直す。7 より小さければ 7 に直す）
if let print_ = PrintSettingDialog(currentIndex: 0, lineNumberColumns: 4) {
    let p = NSPanel(contentRect: print_.page.view.frame, styleMask: [.titled], backing: .buffered, defer: false); p.isReleasedWhenClosed = false; p.alphaValue = 0; p.contentView = print_.page.view; p.orderFront(nil); spin(0.2)
    func shown() -> String { "フォント高 \(print_.page.text("IDC_EDIT_FONTHEIGHT"))、\(print_.page.text("IDC_STATIC_FONTSIZE"))、\(print_.page.text("IDC_STATIC_ENABLECOLUMNS")) 桁 × \(print_.page.text("IDC_STATIC_ENABLELINES")) 行" }
    if let f = print_.page.control("IDC_EDIT_FONTHEIGHT") as? NSTextField {
        for (typed, want) in [("20", "20"), ("8", "8"), ("3", "7")] {
            let was = shown(); p.makeFirstResponder(f); spin(0.1); f.selectText(nil); (f.currentEditor() as? NSTextView)?.insertText(typed, replacementRange: NSRange(location: NSNotFound, length: 0)); spin(0.1); let during = shown(); p.makeFirstResponder(print_.page.control("IDC_EDIT_LINESPACE")); spin(0.2); let after = shown()
            let tenth = Int(want)! * 720 / 254, pt = "\(tenth / 10).\(tenth % 10)", ok = after.contains(pt + "pt") && after.contains("フォント高 \(want)、"); if !ok { bad += 1 }
            out("\(ok ? "OK" : "NG") 印刷ページ設定のフォント高に「\(typed)」：\(was) → 打った後 \(during) → Tab の後 \(after)（原版は \(want)、\(pt)pt）")
        }
    }
    p.orderOut(nil)
}
// S449：「共通設定 > 全般」のページスクロールと横スクロールに同じ組み合わせを選ぶ（原版 CPropComGeneral.cpp：もう片方を「なし」に戻す。両方同じだと、横に 1 画面ずつ動く）
if let c = CommonSettingsWindowController(store: CoreCommonSettingsStore(), page: 0) {
    let page = c.page(0)
    let ids = ["IDC_COMBO_WHEEL_PAGESCROLL", "IDC_COMBO_WHEEL_HSCROLL"]
    func pick(_ id: String, _ i: Int) { guard let b = page.control(id) as? NSPopUpButton else { out("！\(id) がない"); return }; b.selectItem(at: i); _ = b.sendAction(b.action, to: b.target); spin(0.1) }
    for (first, second) in [(0, 1), (1, 0)] {
        for id in ids { pick(id, 0) }
        pick(ids[first], 4); pick(ids[second], 4)
        let one = page.selectedIndex(ids[first]), two = page.selectedIndex(ids[second]), ok = one == 0 && two == 4; if !ok { bad += 1 }
        out("\(ok ? "OK" : "NG") 全般：\(first == 0 ? "ページスクロール" : "横スクロール")を 5 番目にしてから、もう片方も 5 番目にする → 先のは \(one)、後のは \(two)（原版は 0 と 4）")
    }
    c.cancel(nil); spin(0.2)
} else { out("！共通設定が開けない") }
// S451：もう開いているファイルを、「開く」で違う文字コードを選んで開く（原版 CShareData::ActiveAlreadyOpenedWindow：そのウィンドウを前に出して、「既に開いているファイルを違う文字コードで開く場合は…「開き直す」を使用してください」と知らせる）
let same = NSTemporaryDirectory() + "probe9-same.txt"; try! "abc\n日本語\n".write(toFile: same, atomically: true, encoding: .utf8)
let sameURL = URL(fileURLWithPath: same), sameKey = SakuraDocument.encodingKey(sameURL)
func reopenSame(_ what: String, _ encoding: EditorEncoding?, _ want: Int) {
    says = []; if let encoding { SakuraDocument.requestedEncodings[sameKey] = encoding }; var already = false, now = "?"
    NSDocumentController.shared.openDocument(withContentsOf: sameURL, display: true) { doc, a, _ in already = a; now = (doc as? SakuraDocument).map { EditorCore.name(ofEncoding: $0.editor.encoding) } ?? "?" }; spin(0.4)
    let ok = says.count == want && (want == 0 || says[0].contains("開き直す")); if !ok { bad += 1 }
    out("\(ok ? "OK" : "NG") \(what)：もう開いていた \(already)、今の文字コード \(now)、知らせ \(says.isEmpty ? "なし" : says.joined(separator: " ／ ").replacingOccurrences(of: "\n", with: "⏎"))（原版は\(want == 0 ? "知らせない" : "知らせる")）")
}
reopenSame("初めて開く（自動選択）", nil, 0); reopenSame("もう一度開く（自動選択）", nil, 0); reopenSame("もう一度開く（同じ UTF-8 を選ぶ）", 4, 0); reopenSame("もう一度開く（SJIS を選ぶ）", 0, 1); unlink(same)
// S452：「開く」の「読み取り専用ファイルとして開く(R)」（原版 CDlgOpenFile_CommonItemDialog::Customize の CHECK_READONLY。チェックするとビューモードで開く）
//   パネルそのものは出さない（ファイルの一覧は macOS の別のプロセスが描く）。SHOTS=フォルダー で、足した部分の図を残す。本物のパネルは界面テストの testU127
for (lang, word) in [("ja", "読み取り専用"), ("en", "read-only"), ("zh-Hans", "只读")] {
    L10n.language = lang; EditorCore.uiLanguage = L10n.coreLanguage
    let box = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 700, height: 110), styleMask: [.titled], backing: .buffered, defer: false); box.isReleasedWhenClosed = false; box.alphaValue = 0
    let a = FileDialogAccessory(mode: .open, encoding: ECEncodingAutoDetect); a.view.translatesAutoresizingMaskIntoConstraints = false; box.contentView!.addSubview(a.view)
    NSLayoutConstraint.activate([a.view.leadingAnchor.constraint(equalTo: box.contentView!.leadingAnchor), a.view.trailingAnchor.constraint(equalTo: box.contentView!.trailingAnchor), a.view.topAnchor.constraint(equalTo: box.contentView!.topAnchor)])
    box.orderFront(nil); spin(0.1); box.layoutIfNeeded()
    let titles = subviews(a.view).compactMap { $0 is NSPopUpButton ? nil : ($0 as? NSButton)?.title }, ok = titles.contains { $0.contains(word) }; if !ok { bad += 1 }
    let cut = subviews(a.view).filter { $0 is NSButton && $0.frame.width + 0.5 < $0.fittingSize.width }.count, high = Int(a.view.frame.height)
    out("\(ok && cut == 0 ? "OK" : "NG") 「開く」に足した部分（\(lang)）：チェックは \(titles.joined(separator: "・"))、切れている字 \(cut)、高さ \(high)（原版は「\(word)…」もある）")
    if let dir = ProcessInfo.processInfo.environment["SHOTS"], let view = box.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
        view.cacheDisplay(in: view.bounds, to: rep); try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: dir + "/openpanel-\(lang).png"))
    }
    box.orderOut(nil)
}
L10n.language = "ja"; EditorCore.uiLanguage = L10n.coreLanguage
// S453：読み込みで字が失われたとき（「一部の文字情報が、ロード時の変換により失われました」）、原版はそのウィンドウをビューモードにする
//   （CLoadAgent::OnFinalLoad の SetViewMode(true)。気づかずに直して保存し、元のファイルの字をなくしてしまわないように）。
//   失われるのは、途中で切れた UTF-16（バイト数が奇数）、壊れた JIS・UTF-7、ちがう文字コード（JIS など）で開き直したとき
var lost = 0; SakuraDocument.lostSomeMessageHook = { _ in lost += 1 }
func file9(_ name: String, _ data: Data) -> URL { let u = URL(fileURLWithPath: NSTemporaryDirectory() + "probe9-" + name); try! data.write(to: u); return u }
let wide = "日本語の文章です。\r\n二行目です。\r\n".data(using: .utf16LittleEndian)!, bom = Data([0xFF, 0xFE])
let whole16 = file9("utf16.txt", bom + wide), cut16 = file9("utf16cut.txt", bom + wide.dropLast()), utf8File = file9("utf8.txt", Data("UTF-8 のファイル：日本語の文章、漢字、カタカナ、記号など\r\n".utf8))
func lossy(_ what: String, _ doc: SakuraDocument?, _ want: Bool) {
    spin(0.3)
    guard let doc, let v = doc.editorWindowController?.textView else { bad += 1; out("NG \(what)：開けなかった"); return }
    let before = doc.editor.changeCount, told = lost, view = doc.editor.viewMode; v.insertText("x", replacementRange: NSRange(location: NSNotFound, length: 0))
    let typed = doc.editor.changeCount != before, ok = (told > 0) == want && view == want && typed != want; if !ok { bad += 1 }
    out("\(ok ? "OK" : "NG") \(what)：文字コード \(EditorCore.name(ofEncoding: doc.editor.encoding))、「一部の文字情報が…失われました」\(told) 回、ビューモード \(view ? "はい" : "いいえ")、字を打つと\(typed ? "入る" : "入らない")（原版は\(want ? "知らせてビューモードになり、打っても入らない" : "ふつうに打てる")）")
    doc.updateChangeCount(.changeCleared); lost = 0
}
func opened(_ url: URL) -> SakuraDocument? {
    lost = 0; var got: SakuraDocument?; NSDocumentController.shared.openDocument(withContentsOf: url, display: true) { d, _, _ in got = d as? SakuraDocument }; spin(0.5); return got
}
lossy("UTF-16 のふつうのファイルを開く", opened(whole16), false)
let cutDoc = opened(cut16); lossy("途中で切れた UTF-16 のファイル（奇数バイト）を開く", cutDoc, true)
let again = opened(utf8File); lost = 0; again?.reopen(encoding: 1, confirm: false); lossy("UTF-8 のファイルを「JIS で開き直す」", again, true)
cutDoc?.close(); spin(0.2)
let blank = (try? NSDocumentController.shared.openUntitledDocumentAndDisplay(true)) as? SakuraDocument; spin(0.3); lost = 0
blank?.replace(with: cut16); lossy("「閉じて開く」で、途中で切れた UTF-16 のファイルを開く", blank, true)
[whole16, cut16, utf8File].forEach { unlink($0.path) }
// S454：開き直す・更新されたファイルの再読込で、付けたブックマークと一時的に替えたタイプが残るか
//   （原版 CMruListener::OnBeforeLoad：「再ロード用に現在ファイルをMRU登録しておく」→ OnAfterLoad で戻す。ブックマークは「ファイル」の「ブックマークを復元する」（はじめは ON）のとき）
let markURL = file9("marks.txt", Data((1...30).map { "line \($0)\r\n" }.joined().utf8))
func marks(_ d: SakuraDocument) -> String { (0..<d.editor.lineCount).filter { d.editor.isBookmarked($0) }.map { "\($0 + 1)" }.joined(separator: ",") }
if let d = opened(markURL), let v = d.editorWindowController?.textView {
    func row(_ what: String, _ got: String, _ want: String) { let ok = got == want; if !ok { bad += 1 }; out("\(ok ? "OK" : "NG") \(what)：\(got.isEmpty ? "なし" : got)（原版は \(want)）") }
    d.editor.setBookmark(true, line: 4); d.editor.setBookmark(true, line: 9); v.setCaret(EditorPosition(line: 12, column: 0))
    row("ブックマークを 5・10 行目に付ける", marks(d), "5,10")
    d.reopen(encoding: d.editor.encoding, confirm: false); spin(0.2); row("開き直した後のブックマーク", marks(d), "5,10")
    d.editor.setBookmark(true, line: 4); d.editor.setBookmark(true, line: 9)
    // ほかのプログラムが後ろに 1 行足した → 「再読込」（FileSafety.checkFileTimeStamp と同じ呼び方）
    try! Data((1...31).map { "line \($0)\r\n" }.joined().utf8).write(to: markURL); d.reopen(encoding: d.editor.encoding, confirm: false); spin(0.2); row("ほかで書き足されたファイルを再読込した後のブックマーク", marks(d), "5,10")
    let was = d.editor.typeIndex, other = was == 1 ? 2 : 1; _ = d.editor.changeTypeTemporarily(other); let now = d.editor.typeIndex
    d.reopen(encoding: d.editor.encoding, confirm: false); spin(0.2); row("タイプを一時的に \(was) → \(now) に替えて、開き直した後のタイプ", "\(d.editor.typeIndex)", "\(now)")
    d.updateChangeCount(.changeCleared); d.close()
} else { bad += 1; out("NG S454 のファイルが開けない") }
unlink(markURL.path)
// S455：「名前を付けて保存」で、ほかのウィンドウで開いているファイルを選んだとき
//   （原版 CSaveAgent::OnCheckSave：「'…' ファイルを保存できません。他のウィンドウで使用中です。」と出して保存しない）。パネルは出さず、選んだ後と同じ所を呼ぶ
for edited in [false, true] {
    let usedURL = file9("used.txt", Data("first window\r\n".utf8))
    guard let owner = opened(usedURL), let ownerView = owner.editorWindowController?.textView, let other = (try? NSDocumentController.shared.openUntitledDocumentAndDisplay(true)) as? SakuraDocument, let v = other.editorWindowController?.textView else { bad += 1; out("NG S455 のウィンドウが開けない"); continue }
    spin(0.3); if edited { ownerView.insertText("not saved yet ", replacementRange: NSRange(location: NSNotFound, length: 0)) }
    v.insertText("second window", replacementRange: NSRange(location: NSNotFound, length: 0)); says = []
    var ended = false, failed: Error?; other.save(to: usedURL, ofType: "public.plain-text", for: .saveAsOperation) { failed = $0; ended = true }; spin(1.5)
    func told(_ d: SakuraDocument) -> String { "\(NSDocumentController.shared.documents.contains(d) ? "開いている" : "閉じた")・\(d.windowControllers.contains { $0.window?.isVisible == true } ? "窓口あり" : "窓口なし")・\(d.fileURL?.lastPathComponent ?? "ファイル名なし")・\(d.editor.isModified ? "変更あり" : "変更なし")・「\(String(d.editor.text.prefix(30)).replacingOccurrences(of: "\r\n", with: "⏎"))」" }
    let now = (try? String(contentsOf: usedURL, encoding: .utf8)) ?? "?", ok = now.hasPrefix("first"); if !ok { bad += 1 }
    out("\(ok ? "OK" : "NG") ほかのウィンドウで開いている\(edited ? "（まだ保存していない変更がある）" : "")ファイルに「名前を付けて保存」：エラー \(failed.map { ($0 as NSError).localizedDescription } ?? "なし")、知らせ \(says.isEmpty ? "なし" : says.joined(separator: " ／ ").replacingOccurrences(of: "\n", with: "⏎"))、ファイルの中身「\(now.replacingOccurrences(of: "\r\n", with: "⏎"))」（原版は知らせて保存しない）")
    out("   先に開いていたウィンドウ：\(told(owner))"); out("   保存したウィンドウ：\(told(other)) 終わった \(ended)")
    other.updateChangeCount(.changeCleared); owner.updateChangeCount(.changeCleared); other.close(); owner.close(); unlink(usedURL.path); spin(0.2)
}
out("だめ \(bad)"); finishHost()
