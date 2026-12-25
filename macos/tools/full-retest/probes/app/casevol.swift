import AppKit
import EditorBridge
// 大文字と小文字を区別するディスク：A.txt と a.txt は別のファイル。両方開く・カーソルの位置を覚える・履歴・Grep の結果から開く
startHost(); LaunchOptions.registerDefaults(); EditorTextView.selectImeTarget = { _ in }; EditorTextView.caretBlinks = { _ in false }; var notes: [String] = []; EditorTextView.messageHandler = { notes.append("\($0 ?? "beep")") }
_ = SakuraDocumentController(); LastWindowCheck.terminate = { }
let dir = URL(fileURLWithPath: CommandLine.arguments[1]), A = dir.appendingPathComponent("A.txt"), a = dir.appendingPathComponent("a.txt")
@discardableResult func open(_ u: URL) -> SakuraDocument? { var r: SakuraDocument?, done = false; NSDocumentController.shared.openDocument(withContentsOf: u, display: true) { d, _, e in r = d as? SakuraDocument; done = true; if let e { notes.append(e.localizedDescription) } }; let t = Date(); while !done && Date().timeIntervalSince(t) < 5 { spin(0.02) }; spin(0.2); return r }
func state() -> String { NSDocumentController.shared.documents.compactMap { $0 as? SakuraDocument }.map { "\($0.fileURL?.lastPathComponent ?? "無題")「\($0.editor.text.prefix(5).replacingOccurrences(of: "\n", with: "⏎"))」" }.joined(separator: " ") }
let x = open(A), y = open(a); out("A.txt と a.txt を開く：\(state()) \(notes)"); notes = []
x?.editorWindowController?.textView.setCaret(EditorPosition(line: 2, column: 1)); spin(0.1)
for d in NSDocumentController.shared.documents { d.close() }; spin(0.3)
let y2 = open(a); let p = y2?.editorWindowController?.textView.caret; out("A.txt のカーソルを 3 行 2 桁にして両方閉じ、a.txt を開く：カーソル \(p.map { "\($0.line + 1) 行 \($0.column + 1) 桁" } ?? "?")（別のファイルなので、a.txt は 1 行 1 桁のはず）"); _ = y
let x2 = open(A); let q = x2?.editorWindowController?.textView.caret; out("A.txt を開く：カーソル \(q.map { "\($0.line + 1) 行 \($0.column + 1) 桁" } ?? "?")、開いている \(state())")
out("履歴：\(EditorCore.recentFiles.map { ($0.path as NSString).lastPathComponent }.prefix(4))"); for d in NSDocumentController.shared.documents { d.close() }
finishHost()
