// S455：「名前を付けて保存」でほかのウィンドウで開いているファイルに上書きしたとき、先に開いていたウィンドウを閉じるのは誰か（呼び出しの並びを出す）。
// 名前の書き方を変えても（大文字・小文字、シンボリックリンク、/private の有無）同じか。NG：先のウィンドウが、保存していない変更ごと閉じた
import AppKit
import EditorBridge
startHost(); LaunchOptions.registerDefaults(); LastWindowCheck.terminate = { }; LaunchOptions.terminate = { }; EditorTextView.selectImeTarget = { _ in }; _ = SakuraDocumentController(); L10n.language = "ja"; EditorCore.uiLanguage = L10n.coreLanguage
var says: [String] = [], bad = 0
EditorTextView.messageHandler = { says.append("\($0)".replacingOccurrences(of: NSTemporaryDirectory(), with: "…/")) }
let dir = NSTemporaryDirectory() + "probe9-over", fm = FileManager.default; try? fm.createDirectory(atPath: dir, withIntermediateDirectories: true)
let at = NSRange(location: NSNotFound, length: 0)
func run(_ what: String, open: String, save: String, trace: Bool = false) {
    let file = URL(fileURLWithPath: dir + "/over.txt"); try! Data("first window\r\n".utf8).write(to: file)
    unlink(dir + "/link.txt"); try! fm.createSymbolicLink(atPath: dir + "/link.txt", withDestinationPath: file.path)
    says = []; var owner: SakuraDocument?
    NSDocumentController.shared.openDocument(withContentsOf: URL(fileURLWithPath: open), display: true) { d, _, _ in owner = d as? SakuraDocument }; spin(0.4)
    let other = (try! NSDocumentController.shared.openUntitledDocumentAndDisplay(true)) as! SakuraDocument; spin(0.2)
    owner!.editorWindowController!.textView.insertText("not saved yet ", replacementRange: at); other.editorWindowController!.textView.insertText("second", replacementRange: at)
    let token = NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: nil, queue: nil) { n in
        guard trace else { return }
        out("閉じる：\((n.object as? NSWindow)?.title ?? "?")"); for line in Thread.callStackSymbols.prefix(40) { out("   " + line.split(separator: " ", omittingEmptySubsequences: true).dropFirst().filter { !$0.hasPrefix("0x") }.joined(separator: " ").prefix(150)) }
    }
    var saved = "?"; other.save(to: URL(fileURLWithPath: save), ofType: "public.plain-text", for: .saveAsOperation) { saved = $0 == nil ? "成功" : "しなかった" }; spin(0.8)
    let kept = NSDocumentController.shared.documents.contains(owner!), body = (try? String(contentsOf: file, encoding: .utf8)) ?? "？"
    if !kept { bad += 1 }
    out("\(kept ? "OK" : "NG") \(what)：保存 \(saved)、先のウィンドウ \(kept ? "開いている" : "閉じた")、ファイル「\(body.trimmingCharacters(in: .newlines))」、知らせ \(says)"); NotificationCenter.default.removeObserver(token)
    NSDocumentController.shared.documents.forEach { $0.updateChangeCount(.changeCleared); $0.close() }; spin(0.2)
}
let a = dir + "/over.txt", real = realpath(dir, nil).map { p in defer { free(p) }; return String(cString: p) } ?? dir
run("同じ名前", open: a, save: a, trace: true)
run("大文字の名前", open: a, save: dir + "/OVER.TXT")
run("リンクを開いて、元のファイルに保存", open: dir + "/link.txt", save: a)
run("元のファイルを開いて、リンクに保存", open: a, save: dir + "/link.txt")
run("/private を付けた名前", open: a, save: real + "/over.txt")
run("別のファイル（比べるため）", open: a, save: dir + "/new.txt")
for n in ["over.txt", "link.txt", "new.txt"] { unlink(dir + "/" + n) }; rmdir(dir)
out("だめ \(bad)"); finishHost()
