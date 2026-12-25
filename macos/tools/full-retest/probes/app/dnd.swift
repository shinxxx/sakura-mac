import AppKit
import EditorBridge
// 文字のドラッグ＆ドロップを、自分で計算した答えと比べる（移動・複写・範囲の中・分割した画面・別の文書・元に戻す）
startHost(); EditorTextView.messageHandler = { _ in }; EditorTextView.selectImeTarget = { _ in }
final class FakeDrag: NSObject, NSDraggingInfo {
    let window: NSWindow?; let mask: NSDragOperation; let place: NSPoint; let source: Any?; let board: NSPasteboard
    init(_ w: NSWindow?, _ m: NSDragOperation, _ p: NSPoint, _ s: Any?, _ b: NSPasteboard) { window = w; mask = m; place = p; source = s; board = b }
    var draggingDestinationWindow: NSWindow? { window }; var draggingSourceOperationMask: NSDragOperation { mask }; var draggingLocation: NSPoint { place }
    var draggedImageLocation: NSPoint { place }; var draggedImage: NSImage? { nil }; var draggingPasteboard: NSPasteboard { board }; var draggingSource: Any? { source }
    var draggingSequenceNumber: Int { 1 }; func slideDraggedImage(to screenPoint: NSPoint) {}
    var draggingFormation: NSDraggingFormation = .default; var animatesToDestination = false; var numberOfValidItemsForDrop = 1
    func enumerateDraggingItems(options enumOpts: NSDraggingItemEnumerationOptions, for view: NSView?, classes classArray: [AnyClass], searchOptions: [NSPasteboard.ReadingOptionKey: Any], using block: @escaping (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void) {}
    var springLoadingHighlight: NSSpringLoadingHighlight { .none }; func resetSpringLoading() {}
}
struct Rand: RandomNumberGenerator { var s: UInt64; mutating func next() -> UInt64 { s &+= 0x9E3779B97F4A7C15; var z = s; z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9; z = (z ^ (z >> 27)) &* 0x94D049BB133111EB; return z ^ (z >> 31) } }
let env = ProcessInfo.processInfo.environment, limit = Double(env["PROBE8_SECONDS"] ?? "") ?? 45, first = UInt64(env["PROBE8_SEED"] ?? "") ?? 1
let folder = FileManager.default.temporaryDirectory.appendingPathComponent("probe8-dnd-\(getpid())"); try! FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
let board = NSPasteboard(name: NSPasteboard.Name("probe8-dnd-\(getpid())"))
func open(_ name: String, _ text: String) -> (SakuraDocument, EditorTextView, EditorWindowController) {
    let u = folder.appendingPathComponent(name); var data = Data([0xEF, 0xBB, 0xBF]); data.append(Data(text.utf8)); try! data.write(to: u)
    let d = SakuraDocument(); d.fileURL = u; try! d.read(from: u, ofType: "public.plain-text"); d.makeWindowControllers()
    let c = d.editorWindowController!; c.showWindow(nil); return (d, c.textView, c)
}
let bits = ["a", "bc", "def ", "あ", "漢字", "😀", "\t", "　", "x y", "が", "ｶﾞ", "1", "(", "e\u{301}"]
extension EditorDocument { func lineText(at l: Int) -> String { line(at: l, withEol: true) } }
func offset(_ e: EditorDocument, _ p: EditorPosition) -> Int { e.offset(of: p) }
func pos(_ e: EditorDocument, _ r: inout Rand) -> EditorPosition { // 文字の途中・改行の途中は避ける
    let l = Int.random(in: 0..<max(1, e.lineCount), using: &r); guard l < e.lineCount else { return EditorPosition(line: 0, column: 0) }
    var s = e.lineText(at: l); while let c = s.unicodeScalars.last, c == "\n" || c == "\r" { s.unicodeScalars.removeLast() }
    var cols = [0], n = 0; for c in s { n += String(c).utf16.count; cols.append(n) }; return EditorPosition(line: l, column: cols.randomElement(using: &r)!)
}
func less(_ a: EditorPosition, _ b: EditorPosition) -> Bool { (a.line, a.column) < (b.line, b.column) }
var seed = first, tests = 0, bad: [String: Int] = [:], kinds: [String: Int] = [:]; let start = Date()
func ng(_ kind: String, _ text: String) { bad[kind, default: 0] += 1; if bad[kind]! <= 4 { out("NG \(kind) seed=\(seed) \(text)") } }
while Date().timeIntervalSince(start) < limit {
    autoreleasepool {
        var r = Rand(s: seed &* 104_729); let eol = ["\n", "\r\n", "\r"].randomElement(using: &r)!
        func text() -> String { (0..<Int.random(in: 1...7, using: &r)).map { _ in (0..<Int.random(in: 0...9, using: &r)).map { _ in bits.randomElement(using: &r)! }.joined() }.joined(separator: eol) + (Bool.random(using: &r) ? eol : "") }
        let (d1, v1, c1) = open("a\(seed).txt", text()), (d2, v2, c2) = open("b\(seed).txt", text())
        let wrap = Int.random(in: 0..<3, using: &r); if wrap > 0 { _ = d1.editor.setWrap(.settingWidth, columns: 10); _ = d2.editor.setWrap(.settingWidth, columns: 10) }
        let split = Int.random(in: 0..<3, using: &r) == 0; if split { c1.toggleSplit(EditorTextView.splitVCode); spin(0.02) }
        let panes = split ? c1.panes.filter { !($0.enclosingScrollView?.isHidden ?? true) } : [v1]
        for _ in 0..<12 {
            let e = d1.editor; let from = pos(e, &r), to = pos(e, &r); guard less(from, to) || less(to, from) else { continue }
            let a = less(from, to) ? from : to, b = less(from, to) ? to : from
            let source = panes.randomElement(using: &r)!, other = Int.random(in: 0..<4, using: &r) == 0, target = other ? v2 : panes.randomElement(using: &r)!, copy = Int.random(in: 0..<3, using: &r) == 0
            for p in panes { p.clearSelection() }; v2.clearSelection(); source.setSelection(from: a, to: b)
            guard let sel = source.selection else { ng("选不上", "\(a.line):\(a.column)-\(b.line):\(b.column)"); continue }
            let dragged = e.text(in: sel); board.clearContents(); board.writeObjects([dragged as NSString])
            let te = target.document; var want = pos(te, &r); if !other, Int.random(in: 0..<4, using: &r) == 0 { want = [a, b, EditorPosition(line: a.line, column: a.column + 1)].randomElement(using: &r)! }
            let row = target.rowAndIndex(of: want); target.scrollToVisible(NSRect(x: max(0, target.displayX(row: row.row, index: row.index) - 60), y: max(0, target.lineTop(row.row) - 40), width: 120, height: 100)); let point = NSPoint(x: target.displayX(row: row.row, index: row.index) + 0.5, y: target.lineTop(row.row) + 3)
            let info = FakeDrag(target.window, copy ? .copy : [.move, .copy], target.convert(point, to: nil), source, board)
            let before1 = e.text as NSString, before2 = d2.editor.text as NSString, at = target.position(at: point)
            let sa = offset(e, sel.from), sb = offset(e, sel.to), so = offset(te, at), D = dragged as NSString
            guard before1.substring(with: NSRange(location: sa, length: sb - sa)) == dragged else { ng("选中的文字不对", ""); continue }
            // 原版 IsCurrentPositionSelected（0 = 選択エリア内）：終わりは含まない。始まりは、移動のときだけ含む（複写＝Ctrl のときは手前と同じで、そこに入る）
            let inside = !other && (copy ? so > sa : so >= sa) && so < sb
            let edgeTo = !other && so == sb
            var want1 = before1 as String, want2 = before2 as String
            if other { want2 = before2.replacingCharacters(in: NSRange(location: so, length: 0), with: dragged); if !copy { want1 = before1.replacingCharacters(in: NSRange(location: sa, length: sb - sa), with: "") } }
            else if inside || (edgeTo && !copy) { }
            else if copy { want1 = before1.replacingCharacters(in: NSRange(location: so, length: 0), with: dragged) }
            else { let m = NSMutableString(string: before1); if so < sa { m.deleteCharacters(in: NSRange(location: sa, length: sb - sa)); m.insert(dragged, at: so) } else { m.insert(dragged, at: so); m.deleteCharacters(in: NSRange(location: sa, length: sb - sa)) }; want1 = m as String }
            let op = target.textDraggingUpdated(info); let ok = target.performTextDrop(info)
            source.draggingSession(unsafeBitCast(NSObject(), to: NSDraggingSession.self), endedAt: .zero, operation: ok ? op : [])
            tests += 1; let kind = (other ? "别的文件" : source === target ? "同一个窗格" : "另一个窗格") + (copy ? "复制" : "移动") + (inside ? "（范围里面）" : edgeTo ? "（范围末尾）" : ""); kinds[kind, default: 0] += 1
            let now1 = e.text, now2 = d2.editor.text, note = "\(kind) 折行\(wrap > 0) 选 \(sa)-\(sb) 放 \(so) 前 \((before1 as String).debugDescription) 拖 \(dragged.debugDescription)"
            if now1 != want1 || now2 != want2 { ng("内容不对 " + kind, note + " 后 \(now1.debugDescription) 应 \(want1.debugDescription)" + (other ? " 别的 \(now2.debugDescription) 应 \(want2.debugDescription)" : "")) }
            else if ok {
                if let s = target.selection { let x = target.document.text(in: s); if x != dragged { ng("放下以后选中的不是放下的文字 " + kind, note + " 选中 \(x.debugDescription)") } } else if D.length > 0 { ng("放下以后没有选中 " + kind, note) }
                let changed1 = now1 != before1 as String, changed2 = now2 != before2 as String
                if changed1 { CommandTable.perform(30210, from: source); if e.text != before1 as String { ng("撤销一次没有回到原来 " + kind, note + " 撤销后 \(e.text.debugDescription)"); var n = 0; while e.text != before1 as String, n < 5 { _ = e.undo(); n += 1 } } else { CommandTable.perform(30211, from: source); if e.text != now1 { ng("重做不对 " + kind, note) }; if Bool.random(using: &r) { CommandTable.perform(30210, from: source) } } }
                if changed2 { let x = d2.editor; CommandTable.perform(30210, from: v2); if x.text != before2 as String { ng("别的文件撤销不对 " + kind, note) } else { CommandTable.perform(30211, from: v2); if x.text != now2 { ng("别的文件重做不对 " + kind, note) } } }
            }
            for (i, p) in (panes + [v2]).enumerated() { let q = p.document; if p.caret.line > q.lineCount || (p.caret.line < q.lineCount && p.caret.column > (q.lineText(at: p.caret.line) as NSString).length) { ng("光标在文字外面 " + kind, "窗格\(i)\(p === source ? "（来源）" : "")\(p === target ? "（放下）" : "") " + note + " \(p.caret.line):\(p.caret.column)"); p.setCaret(EditorPosition(line: 0, column: 0)) } }
        }
        _ = (c2, d2); d1.updateChangeCount(.changeCleared); d2.updateChangeCount(.changeCleared); d1.close(); d2.close(); seed += 1
    }
}
out("做了 \(tests) 次（\(seed - first) 组文件） \(kinds.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: "、"))"); out("不对的 \(bad)")
board.releaseGlobally(); try? FileManager.default.removeItem(at: folder); finishHost()
