import AppKit
import EditorBridge
// Finder でコピーしたファイルを貼り付ける・文字のない形式を貼り付ける（自分で名前を付けたクリップボードだけを使う）
var notes: [String] = []
startHost(); LaunchOptions.registerDefaults(); EditorTextView.selectImeTarget = { _ in }; EditorTextView.caretBlinks = { _ in false }
EditorTextView.messageHandler = { notes.append("消息「\($0 ?? "beep")」") }
let board = NSPasteboard(name: NSPasteboard.Name("probe.pastefile.\(getpid())")); EditorTextView.defaultPasteboard = board
func item(_ path: String, name: Bool = true) -> NSPasteboardItem { let i = NSPasteboardItem(), u = URL(fileURLWithPath: path); i.setString(u.absoluteString, forType: .fileURL); if name { i.setString(u.lastPathComponent, forType: .string) }; return i }
func paste(_ name: String, _ items: [NSPasteboardItem]) {
    let d = SakuraDocument(); NSDocumentController.shared.addDocument(d); d.makeWindowControllers(); d.showWindows(); let v = d.editorWindowController!.textView; v.pasteboard = board
    board.clearContents(); board.writeObjects(items); spin(0.05); let menu = NSMenuItem(title: "", action: #selector(EditorTextView.paste(_:)), keyEquivalent: ""); let on = v.validateMenuItem(menu)
    v.paste(nil); spin(0.1); out("\(name)：菜单可用 \(on) 贴进来 \(d.editor.text.debugDescription) 种类 \((board.types ?? []).map(\.rawValue).prefix(5)) \(notes)"); notes = []; d.editor.setUnmodified(); d.updateChangeCount(.changeCleared); d.close()
}
paste("Finder で 1 個コピー（ファイルの URL と名前）", [item("/private/tmp/フォルダー/メモ.txt")])
paste("Finder で 2 個コピー", [item("/private/tmp/a.txt"), item("/private/tmp/b.txt")])
paste("ファイルの URL だけ", [item("/private/tmp/a.txt", name: false)])
let png = NSPasteboardItem(); png.setData(Data([0x89, 0x50, 0x4E, 0x47]), forType: .png); paste("画像だけ", [png])
let rtf = NSPasteboardItem(); rtf.setData(Data("{\\rtf1 abc}".utf8), forType: .rtf); paste("RTF だけ（文字なし）", [rtf])
let nul = NSPasteboardItem(); nul.setString("a\0b\u{2028}c\rd", forType: .string); paste("NUL・U+2028・CR の入った文字", [nul])
let url = NSPasteboardItem(); url.setString("https://example.invalid/", forType: .URL); url.setString("https://example.invalid/", forType: .string); paste("リンク", [url])
board.releaseGlobally(); finishHost()
