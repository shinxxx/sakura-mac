import AppKit
import EditorBridge
// 矩形選択の文字のドラッグ＆ドロップ（移動・複写）を、でたらめな文書・矩形・落とす所で（[EOF] の行・行末より右・折り返し・分割した画面も）。
//   ./host.sh run boxdnd        … 矩形。  ./host.sh run boxdnd line … ふつうの選択（分割した窓のあいだ・ほかのファイルへも。結果は文字単位で比べる）
// 見ること：落ちない、空白以外の文字が増えたり減ったりしない（複写は落とした分だけ増える）、取り消し 1 回で元に戻る、やり直しで同じになる、キャレットが文書の中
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
let lines = CommandLine.arguments.contains("line")
let env = ProcessInfo.processInfo.environment, limit = Double(env["PROBE8_SECONDS"] ?? "") ?? 45, first = UInt64(env["PROBE8_SEED"] ?? "") ?? 1
let folder = FileManager.default.temporaryDirectory.appendingPathComponent("probe8-boxdnd-\(getpid())"); try! FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
let board = NSPasteboard(name: NSPasteboard.Name("probe8-boxdnd-\(getpid())"))
func open(_ name: String, _ text: String) -> (SakuraDocument, EditorTextView, EditorWindowController) {
    let u = folder.appendingPathComponent(name); var data = Data([0xEF, 0xBB, 0xBF]); data.append(Data(text.utf8)); try! data.write(to: u)
    let d = SakuraDocument(); d.fileURL = u; try! d.read(from: u, ofType: "public.plain-text"); d.makeWindowControllers()
    let c = d.editorWindowController!; c.showWindow(nil); return (d, c.textView, c)
}
let bits = ["a", "bc", "def ", "あ", "漢字", "1", "(", "x y", "Q", "\t"]
/// 空白・改行のほかの文字の数（矩形の貼り付けは空白をたす）
func letters(_ s: String) -> [Character: Int] { var m: [Character: Int] = [:]; for c in s where !c.isWhitespace { m[c, default: 0] += 1 }; return m }
var seed = first, tests = 0, bad: [String: Int] = [:], kinds: [String: Int] = [:]; let start = Date()
func ng(_ kind: String, _ text: String) { bad[kind, default: 0] += 1; if bad[kind]! <= 4 { out("NG \(kind) seed=\(seed) \(text)") } }
while Date().timeIntervalSince(start) < limit {
    autoreleasepool {
        var r = Rand(s: seed &* 104_729); let eol = ["\n", "\r\n", "\r"].randomElement(using: &r)!
        func text() -> String { (0..<Int.random(in: 1...6, using: &r)).map { _ in (0..<Int.random(in: 0...9, using: &r)).map { _ in bits.randomElement(using: &r)! }.joined() }.joined(separator: eol) + (Bool.random(using: &r) ? eol : "") }
        let (d1, v1, c1) = open("a\(seed).txt", text()), (d2, v2, c2) = open("b\(seed).txt", text())
        let wrap = Int.random(in: 0..<3, using: &r); if wrap > 0 { _ = d1.editor.setWrap(.settingWidth, columns: 10); _ = d2.editor.setWrap(.settingWidth, columns: 10); v1.textChanged(); v2.textChanged() }
        let split = Int.random(in: 0..<3, using: &r) == 0; if split { c1.toggleSplit(EditorTextView.splitVCode); spin(0.02) }
        let panes = split ? c1.panes.filter { !($0.enclosingScrollView?.isHidden ?? true) } : [v1]
        for _ in 0..<10 {
            let e = d1.editor, source = panes.randomElement(using: &r)!, other = Int.random(in: 0..<5, using: &r) == 0, target = other ? v2 : panes.randomElement(using: &r)!, copy = Int.random(in: 0..<3, using: &r) == 0
            let unit = Int(source.charWidth), rows = e.layoutLineCount
            if lines {	// ふつうの（矩形でない）選択。落とした後の文書を、文字の位置から作ったものとそのまま比べる
                func offset(_ q: EditorPosition, _ x: EditorDocument) -> Int { (0..<min(q.line, x.lineCount)).reduce(0) { $0 + (x.line(at: $1, withEol: true) as NSString).length } + q.column }
                func some(_ v: EditorTextView) -> (EditorPosition, NSPoint) { let q = NSPoint(x: v.textOriginX + CGFloat(Int.random(in: 0...14, using: &r) * unit), y: v.lineTop(Int.random(in: 0...(v.document.layoutLineCount + 1), using: &r)) + 3); return (v.position(at: q), q) }
                for p in panes { p.clearSelection() }; v2.clearSelection(); var (x, _) = some(source), (y, _) = some(source); if y.line < x.line || (y.line == x.line && y.column < x.column) { swap(&x, &y) }
                guard x.line != y.line || x.column != y.column else { continue }
                source.setSelection(from: x, to: y); guard let chosen = source.selection else { continue }
                let from = offset(chosen.from, e), to = offset(chosen.to, e), dragged = e.text(in: chosen); board.clearContents(); board.writeObjects([EditorTextView.dragWriter(dragged, box: false)])
                let (_, point) = some(target), te = target.document, info = FakeDrag(target.window, copy ? .copy : [.move, .copy], target.convert(point, to: nil), source, board)
                let before = e.text as NSString, before2 = d2.editor.text as NSString, kind = "行" + (other ? "别的文件" : source === target ? "同一个窗格" : "另一个窗格") + (copy ? "复制" : "移动"); kinds[kind, default: 0] += 1; tests += 1
                // 端の近くでは動かすとスクロールする：落とす所は、スクロールした後の画面で決まる
                let op = target.textDraggingUpdated(info), at = offset(target.position(at: target.convert(info.draggingLocation, from: nil)), te)
                let inside = !other && (copy ? at > from && at < to : at >= from && at <= to), piece = before.substring(with: NSRange(location: from, length: to - from))
                let ok = target.performTextDrop(info); source.draggingSession(unsafeBitCast(NSObject(), to: NSDraggingSession.self), endedAt: .zero, operation: ok ? op : [])
                let note = "\(kind) 折行\(wrap > 0) 选 \(from)-\(to) 放 \(at) 前 \((before as String).debugDescription) 后 \(e.text.debugDescription)\(other ? "｜" + d2.editor.text.debugDescription : "")", want = NSMutableString(string: before), want2 = NSMutableString(string: before2)
                if piece != dragged { ng("拖的字不对 " + kind, note + " 拖 \(dragged.debugDescription)") }
                if other { want2.insert(piece, at: at); if !copy { want.deleteCharacters(in: NSRange(location: from, length: to - from)) } }
                else if !inside { if copy { want.insert(piece, at: at) } else { want.deleteCharacters(in: NSRange(location: from, length: to - from)); want.insert(piece, at: at > from ? at - piece.utf16.count : at) } }
                if ok == inside { ng(inside ? "选择范围里面也放下了 " + kind : "没有放下 " + kind, note) }
                if e.text != want as String || d2.editor.text != want2 as String { ng("结果不对 " + kind, note + " 应该是 \((want as String).debugDescription)\(other ? "｜" + (want2 as String).debugDescription : "")") }
                else if ok, te.text(in: target.selection ?? EditorRange()) != piece { ng("放下以后选着的不是那些字 " + kind, note + " 选着 \(te.text(in: target.selection ?? EditorRange()).debugDescription)") }
                for (i, p) in (panes + [v2]).enumerated() { let q = p.document; if p.caret.line > q.lineCount || (p.caret.line < q.lineCount && p.caret.column > (q.line(at: p.caret.line, withEol: true) as NSString).length) { ng("光标在文字外面 \(kind)", note + " 窗格 \(i)") } }
                let now = e.text, now2 = d2.editor.text
                for (doc, view, old, new) in [(d1.editor, source, before as String, now), (d2.editor, v2, before2 as String, now2)] where old != new {
                    CommandTable.perform(30210, from: view); if doc.text != old { ng("撤销一次没有回到原来 " + kind, note + " 撤销后 \(doc.text.debugDescription)"); var n = 0; while doc.text != old, doc.canUndo, n < 20 { _ = doc.undo(); n += 1 } }
                    else { CommandTable.perform(30211, from: view); if doc.text != new { ng("重做不对 " + kind, note) }; if Bool.random(using: &r) { CommandTable.perform(30210, from: view) } }
                }
                continue
            }
            let t = Int.random(in: 0...rows, using: &r), b = min(rows, t + Int.random(in: 0...3, using: &r)), l = Int.random(in: 0...14, using: &r) * unit, w = Int.random(in: 0...8, using: &r) * unit
            for p in panes { p.clearSelection() }; v2.clearSelection()
            // 本物のドラッグと同じく、両端は boxPoint を通す
            let a1 = source.boxPoint(at: NSPoint(x: source.textOriginX + CGFloat(l), y: source.lineTop(t) + 3)), a2 = source.boxPoint(at: NSPoint(x: source.textOriginX + CGFloat(l + w), y: source.lineTop(b) + 3))
            guard a1 != a2 else { continue }
            let box = EditorBoxRange(top: min(a1.row, a2.row), bottom: max(a1.row, a2.row), left: Int(min(a1.x, a2.x)), right: Int(max(a1.x, a2.x))); source.setBoxSelection(box)
            let dragged = e.boxText(box); board.clearContents(); board.writeObjects([EditorTextView.dragWriter(dragged, box: true)])
            let te = target.document, tr = Int.random(in: 0...(te.layoutLineCount + 1), using: &r), tx = Int.random(in: 0...24, using: &r) * unit
            let point = NSPoint(x: target.textOriginX + CGFloat(tx), y: target.lineTop(tr) + 3), drop = target.boxPoint(at: point)
            let info = FakeDrag(target.window, copy ? .copy : [.move, .copy], target.convert(point, to: nil), source, board)
            let before1 = e.text, before2 = d2.editor.text
            let inside = !other && drop.row >= box.top && drop.row <= box.bottom && (copy ? Int(drop.x) > box.left && Int(drop.x) < box.right : Int(drop.x) >= box.left && Int(drop.x) <= box.right)
            let kind = (other ? "别的文件" : source === target ? "同一个窗格" : "另一个窗格") + (copy ? "复制" : "移动") + (inside ? "（矩形里面）" : "") + (box.bottom >= rows ? "（到 EOF 行）" : ""); kinds[kind, default: 0] += 1; tests += 1
            let note = "\(kind) 折行\(wrap > 0) 矩形 \(box.top)-\(box.bottom)行 \(box.left / unit)-\(box.right / unit)桁 放 \(drop.row)行\(Int(drop.x) / unit)桁 前 \(before1.debugDescription) 拖 \(dragged.debugDescription)"
            let op = target.textDraggingUpdated(info); let ok = target.performTextDrop(info)
            source.draggingSession(unsafeBitCast(NSObject(), to: NSDraggingSession.self), endedAt: .zero, operation: ok ? op : [])
            let now1 = e.text, now2 = d2.editor.text, L = letters(dragged)
            if env["PROBE8_TRACE"] != nil { out("  \(note) \(ok) 后 \(now1.debugDescription)\(other ? "｜" + now2.debugDescription : "") 折行 \(e.viewSettings.wrapColumns) 分割 \(split)") }
            func plus(_ a: [Character: Int], _ b: [Character: Int], _ k: Int) -> [Character: Int] { a.merging(b.mapValues { $0 * k }) { $0 + $1 }.filter { $0.value != 0 } }
            if !ok { if now1 != before1 || now2 != before2 { ng("放不下却变了 " + kind, note) } }
            else if other {
                if letters(now1) != plus(letters(before1), L, copy ? 0 : -1) || letters(now2) != plus(letters(before2), L, 1) { ng("字数不对 " + kind, note + " 后 \(now1.debugDescription)｜\(now2.debugDescription)") }
            } else if letters(now1) != plus(letters(before1), L, copy ? 1 : 0) { ng("字数不对 " + kind, note + " 后 \(now1.debugDescription)") }
            for (i, p) in (panes + [v2]).enumerated() { let q = p.document; if p.caret.line > q.lineCount || (p.caret.line < q.lineCount && p.caret.column > (q.line(at: p.caret.line, withEol: true) as NSString).length) { ng("光标在文字外面 \(kind)", note + " 窗格 \(i)") } }
            for (doc, view, before, now) in [(d1.editor, source, before1, now1), (d2.editor, v2, before2, now2)] where before != now {
                CommandTable.perform(30210, from: view); if doc.text != before { ng("撤销一次没有回到原来 " + kind, note + " 撤销后 \(doc.text.debugDescription)"); var n = 0; while doc.text != before, doc.canUndo, n < 20 { _ = doc.undo(); n += 1 } }
                else { CommandTable.perform(30211, from: view); if doc.text != now { ng("重做不对 " + kind, note) }; if Bool.random(using: &r) { CommandTable.perform(30210, from: view) } }
            }
        }
        _ = (c2, d2); d1.updateChangeCount(.changeCleared); d2.updateChangeCount(.changeCleared); d1.close(); d2.close(); seed += 1
    }
}
out("做了 \(tests) 次（\(seed - first) 组文件） \(kinds.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: "、"))"); out("不对的 \(bad)")
board.releaseGlobally(); try? FileManager.default.removeItem(at: folder); finishHost()
