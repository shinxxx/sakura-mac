// ツールバーの「検索(ボックス)」（F_SEARCH_BOX）：原版 CMainToolBar::AcceptSharedSearchKey・CEditWnd::OnCommand の CBN_KILLFOCUS と比べる。
//   ./host.sh build searchbox opt; OPT=1 ./host.sh run searchbox
// 原版：欄にはいつも今の検索文字列が出ている（検索したとき・画面に戻ったとき・ツールバーを作ったとき）。欄に打ってからほかを押すと、その字が検索文字列になる
import AppKit
import EditorBridge
startHost(); LaunchOptions.registerDefaults(); LastWindowCheck.terminate = { }; LaunchOptions.terminate = { }; OutlineWindowController.hidesOnDeactivate = false
EditorTextView.selectImeTarget = { _ in }; _ = SakuraDocumentController(); L10n.language = "ja"; EditorCore.uiLanguage = L10n.coreLanguage
NSApp.mainMenu = MainMenuBuilder.build(installingAppMenus: false)
_ = EditorCore.setCommonSettings(["nToolBarButtonNum": "2", "nTBB[000]": "2", "nTBB[001]": "246"], section: "Toolbar"); _ = EditorCore.setCommonSettings(["bDispTOOLBAR": "1"], section: "Common")
var bad = 0; func check(_ name: String, _ want: String, _ got: String) { let ok = want == got; if !ok { bad += 1 }; out("\(ok ? "OK" : "NG") \(name)：原版「\(want)」、Mac「\(got)」") }
func open(_ text: String) -> EditorWindowController {
    let d = SakuraDocument(); NSDocumentController.shared.addDocument(d); d.makeWindowControllers(); let c = d.editorWindowController!
    _ = d.editor.insert(text, at: EditorPosition(line: 0, column: 0)); c.textView.contentDidChange(); d.updateChangeCount(.changeCleared); c.textView.setCaret(EditorPosition(line: 0, column: 0))
    c.window?.setContentSize(NSSize(width: 700, height: 300)); c.window?.orderFront(nil); c.window?.makeFirstResponder(c.textView); c.window?.layoutIfNeeded(); spin(0.3); return c
}
let body = "foo bar\nbaz foo\nqux foo bar\nfoo\n"
let a = open(body); guard let box = a.toolbarView?.searchBox else { out("！検索ボックスがない"); finishHost(); exit(3) }
func text(_ c: EditorWindowController) -> String { c.updateWindowBars(); spin(0.1); return c.toolbarView?.searchBox?.stringValue ?? "（欄がない）" }
check("始め（履歴が空）", "", text(a))
// 1：検索ダイアログで探したあと
let options = EditorCore.searchSettings.options; EditorCore.addSearchKey("foo"); a.textView.setSearchKey("foo", options: options); a.textView.searchNextCommand()
check("「foo」を検索したあとの欄", "foo", text(a)); out("　履歴 \(EditorCore.searchKeyHistory)、欄の一覧 \(box.objectValues)")
// 2：新しい窓口
let b = open(body); check("新しい窓口の欄（履歴の一番上）", "foo", text(b))
// 3：欄に打って、本文を押す（フォーカスが移る）→ 次を検索
func type(_ c: EditorWindowController, _ s: String) { let f = c.toolbarView!.searchBox!; c.window!.makeFirstResponder(f); f.currentEditor()?.selectAll(nil); (f.currentEditor() as? NSTextView)?.insertText(s, replacementRange: NSRange(location: NSNotFound, length: 0)); spin(0.1) }
type(a, "bar"); out("　打ったあとの欄「\(box.stringValue)」"); a.window!.makeFirstResponder(a.textView); spin(0.1); a.textView.setCaret(EditorPosition(line: 0, column: 0)); a.textView.searchNextCommand(); spin(0.1)
check("「bar」と打って本文へ、次を検索で選ばれる字", "bar", a.textView.selection.map { a.textView.document.text(in: $0) } ?? "なし"); check("検索の履歴の一番上", "bar", EditorCore.searchKeyHistory.first ?? "なし")
// 4：Tab
type(a, "baz"); let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: a.window!.windowNumber, context: nil, characters: "\t", charactersIgnoringModifiers: "\t", isARepeat: false, keyCode: 48)!
a.window!.sendEvent(e); spin(0.2); let r = a.window!.firstResponder
check("欄で Tab", "本文", r === a.textView ? "本文" : ((r as? NSTextView)?.delegate as? NSComboBox) === box ? "欄のまま" : r.map { String(describing: type(of: $0)) } ?? "なし")
// 5：Enter
type(a, "qux"); a.textView.setCaret(EditorPosition(line: 0, column: 0)); type(a, "qux")
let ret = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: a.window!.windowNumber, context: nil, characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36)!
a.window!.sendEvent(ret); spin(0.2); check("欄で Enter：選ばれる字", "qux", a.textView.selection.map { a.textView.document.text(in: $0) } ?? "なし"); check("Enter のあとのフォーカス", "本文", a.window!.firstResponder === a.textView ? "本文" : "ほか")
check("Enter のあとの「検索開始位置」（「検索開始位置へ戻る」用）", "0,0", a.textView.searchState.startPosition.map { "\($0.line),\($0.column)" } ?? "なし")
// 6：インクリメンタルサーチのあと
a.textView.setCaret(EditorPosition(line: 0, column: 0)); a.textView.isearchEnter(.normal, forward: true); a.textView.isearchAdd("ba"); a.textView.isearchExit(); check("インクリメンタルサーチ「ba」のあとの欄", "ba", text(a))
// 7：欄で F3（原版は IsDialogMessage が取るので、何も起きない）
type(a, "foo"); let before = a.textView.caret; let f3 = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .function, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: a.window!.windowNumber, context: nil, characters: "\u{F706}", charactersIgnoringModifiers: "\u{F706}", isARepeat: false, keyCode: 99)!
let eq = NSApp.mainMenu!.performKeyEquivalent(with: f3); if !eq { a.window!.sendEvent(f3) }; spin(0.2); out("　欄で F3：メニューが受けた \(eq)、キャレット \(before.line),\(before.column) → \(a.textView.caret.line),\(a.textView.caret.column)、欄「\(box.stringValue)」")
// 8：メニューのキーで機能を実行したとき、「メニューを開いた」知らせ（NSMenu.didBeginTracking）が来るか（来ると、キーで出す補完の一覧まで消えてしまう）
var begun = 0; let token = NotificationCenter.default.addObserver(forName: NSMenu.didBeginTrackingNotification, object: nil, queue: nil) { _ in begun += 1 }
a.window!.makeFirstResponder(a.textView); let selectAll = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: a.window!.windowNumber, context: nil, characters: "a", charactersIgnoringModifiers: "a", isARepeat: false, keyCode: 0)!
let took = NSApp.mainMenu!.performKeyEquivalent(with: selectAll); spin(0.3); out("　⌘A：メニューが受けた \(took)、「メニューを開いた」知らせ \(begun) 回"); NotificationCenter.default.removeObserver(token)
out("だめ \(bad)"); finishHost()
