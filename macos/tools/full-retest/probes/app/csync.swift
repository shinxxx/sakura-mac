import AppKit
import EditorBridge
import Darwin
// 編集を重ねた文書の色分け・レイアウトが、同じ内容を開き直した文書と同じか（行ごとの色の状態は編集のたびに少しずつ直している）
startHost(); LaunchOptions.registerDefaults()
EditorTextView.messageHandler = { _ in }
let T = FileManager.default.temporaryDirectory.appendingPathComponent("probe8-csync-\(getpid())"); try! FileManager.default.createDirectory(at: T, withIntermediateDirectories: true)
struct Rand: RandomNumberGenerator { var s: UInt64; mutating func next() -> UInt64 { s &+= 0x9E3779B97F4A7C15; var z = s; z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9; z = (z ^ (z >> 27)) &* 0x94D049BB133111EB; return z ^ (z >> 31) } }
let env = ProcessInfo.processInfo.environment
let limit = Double(env["PROBE8_SECONDS"] ?? "") ?? 50, first = UInt64(env["PROBE8_SEED"] ?? "") ?? 1
let exts = ["cpp", "c", "java", "cs", "html", "xml", "js", "py", "pl", "sql", "vb", "bat", "tex", "pas", "awk", "asm", "ini", "erl", "cbl", "idl", "txt", "php", "css", "sh", "rb", "rtf"]
let bits = ["/*", "*/", "//", "\"", "'", "`", "\\", "<!--", "-->", "<", ">", "#", "--", ";", "%", "{", "}", "(*", "*)", "'''", "\"\"\"", "@\"", "R\"(", ")\"", "<<EOF", "<<'EOF'", "<<\"X\"", "EOF", "X", "REM ", "rem", "=begin", "=cut", "=pod", "__END__", "/", "*", "=", "&", " ",
            "\t", "　", "int", "if", "SELECT", "from", "def", "class", "0x1F", "12.5", "1e9", "http://a.invalid/x?y=1", "mailto:a@b.invalid", "a@b.invalid", "漢字", "かな", "ｶﾅ", "😀", "abc", "x", "$a", "@b", "\\\"", "\\'", "\u{1}", "file:///a", "\"\"", "''", "<script>", "</script>", "<style>", "</style>", "\\n"]
let eols = ["\n", "\r\n", "\r", "\u{85}", "\u{2028}"]
func open(_ name: String, _ text: String) -> SakuraDocument? {
    let u = T.appendingPathComponent(name); var d = Data([0xEF, 0xBB, 0xBF]); d.append(Data(text.utf8)); try! d.write(to: u)
    return try? SakuraDocument(contentsOf: u, ofType: "public.plain-text")
}
func colors(_ e: EditorDocument, _ line: Int) -> String { e.syntaxColors(line: line).map { "\($0.from)-\($0.to):\($0.color.rawValue)" }.joined(separator: " ") }
func layout(_ e: EditorDocument) -> [String] { (0..<e.layoutLineCount).map { let l = e.layoutLine(at: $0); return "\(l)" } }
let start = Date(); var seed = first, docs = 0, checks = 0, lines = 0, colored = 0, bad = 0, badKinds: [String: Int] = [:], extSeen = Set<String>()
while Date().timeIntervalSince(start) < limit {
    autoreleasepool {
        var r = Rand(s: seed &* 7_919), log: [String] = []
        let ext = exts.randomElement(using: &r)!, eol = eols[Int.random(in: 0..<10, using: &r) < 7 ? 0 : Int.random(in: 0..<eols.count, using: &r)]
        func piece(_ n: ClosedRange<Int>) -> String { (0..<Int.random(in: n, using: &r)).map { _ in Int.random(in: 0..<7, using: &r) == 0 ? eol : bits.randomElement(using: &r)! + (Bool.random(using: &r) ? " " : "") }.joined() }
        guard let doc = open("a\(seed).\(ext)", piece(0...160)) else { seed += 1; return }
        let e = doc.editor; var wrap = [EditorWrapMethod.none, .settingWidth, .settingWidth].randomElement(using: &r)!, columns = [10, 14, 20, 40, 80].randomElement(using: &r)!, type = -1, types: [Int] = []
        _ = e.setWrap(wrap, columns: columns)
        docs += 1; extSeen.insert(ext)
        for step in 0..<Int.random(in: 5...40, using: &r) {
            func position() -> EditorPosition { let l = Int.random(in: 0..<max(1, e.lineCount), using: &r); return EditorPosition(line: l, column: Int.random(in: 0...max(0, e.lineLength(at: l)), using: &r)) }
            let k = Int.random(in: 0..<19, using: &r)
            switch k {
            case 0...4: let t = piece(1...4), p = position(); _ = e.insert(t, at: p); log.append("ins \(p.line):\(p.column) \(t.debugDescription)")
            case 5...7: var a = position(), b = Bool.random(using: &r) ? position() : EditorPosition(line: a.line, column: min(e.lineLength(at: min(a.line, max(0, e.lineCount - 1))), a.column + 3)); if (b.line, b.column) < (a.line, a.column) { swap(&a, &b) }
                let t = Bool.random(using: &r) ? "" : piece(0...6); _ = e.replace(EditorRange(from: a, to: b), with: t); log.append("rep \(a.line):\(a.column)-\(b.line):\(b.column) \(t.debugDescription)")
            case 8: e.beginEdit(); for _ in 0..<Int.random(in: 1...4, using: &r) { let t = piece(0...3), p = position(); _ = e.insert(t, at: p); log.append("+ins \(p.line):\(p.column) \(t.debugDescription)") }; e.endEdit()
            case 9, 10: let n = Int.random(in: 1...4, using: &r); for _ in 0..<n { _ = e.undo() }; log.append("undo \(n)")
            case 11: let n = Int.random(in: 1...3, using: &r); for _ in 0..<n { _ = e.redo() }; log.append("redo \(n)")
            case 12, 13: let key = bits.randomElement(using: &r)!, to = Bool.random(using: &r) ? "" : piece(1...2); let n = e.replaceAll(key, with: to, options: EditorSearchOptions()); log.append("すべて置換 \(key.debugDescription)→\(to.debugDescription) \(n)")
            case 14: var a = position(), b = position(); if b.line < a.line { swap(&a, &b) }; if b.line > a.line { let up = Bool.random(using: &r); if Bool.random(using: &r) { _ = e.sortLines(EditorRange(from: a, to: b), ascending: up, block: nil); log.append("ソート \(a.line)-\(b.line) \(up)") } else { _ = e.mergeLines(EditorRange(from: a, to: b), block: nil); log.append("マージ \(a.line)-\(b.line)") } }
            case 15: wrap = [EditorWrapMethod.none, .settingWidth, .settingWidth].randomElement(using: &r)!; columns = Int.random(in: 10...60, using: &r); _ = e.setWrap(wrap, columns: columns); log.append("折り返し \(wrap.rawValue)/\(columns)")
            case 16: type = Int.random(in: 0..<30, using: &r); if e.changeTypeTemporarily(type) { types.append(type); _ = e.setWrap(wrap, columns: columns); log.append("タイプ \(type)") } else { type = -1 }
            case 17: let l = Int.random(in: 0..<max(1, e.layoutLineCount), using: &r); if Bool.random(using: &r) { _ = e.deleteLayoutLine(l, x: 0); log.append("行削除(折り返し単位) \(l)") } else { _ = e.duplicateLayoutLine(EditorLayoutPosition(line: l, x: 0), caret: nil); log.append("行の二重化 \(l)") }
            default: var a = position(), b = position(); if (b.line, b.column) < (a.line, a.column) { swap(&a, &b) }; let code = [30800, 30801, 30810, 30811, 30812, 30813, 30814, 30816, 30817, 30830, 30831, 30280, 30281].randomElement(using: &r)!; _ = e.convert(EditorRange(from: a, to: b), code: code); log.append("変換 \(code) \(a.line):\(a.column)-\(b.line):\(b.column)")
            }
            guard Int.random(in: 0..<3, using: &r) == 0 else { continue }
            guard let fresh = open("b\(seed).\(ext)", e.text) else { bad += 1; badKinds["開き直せない .\(ext)", default: 0] += 1; out("NG seed=\(seed) .\(ext) step=\(step)：開き直せない"); break }
            let f = fresh.editor; if type >= 0 { _ = f.changeTypeTemporarily(type) }; _ = f.setWrap(wrap, columns: columns); checks += 1
            if f.viewSettings.tabColumns != e.viewSettings.tabColumns { badKinds["TAB 幅を開き直しで検出（合わせてから比べる）", default: 0] += 1; let w = e.viewSettings.tabColumns; _ = f.changeTabWidth(w) }
            guard f.typeIndex == e.typeIndex else { fresh.close(); badKinds["类型不同 .\(ext) \(e.typeIndex)/\(f.typeIndex)", default: 0] += 1; continue }
            if f.text != e.text {
                let x = Array(e.text.utf16), y = Array(f.text.utf16), i = zip(x, y).enumerated().first { $0.element.0 != $0.element.1 }?.offset ?? min(x.count, y.count)
                func lone(_ u: [UInt16]) -> Bool { var j = 0; while j < u.count { if u[j] & 0xFC00 == 0xD800 { if j + 1 < u.count, u[j + 1] & 0xFC00 == 0xDC00 { j += 2; continue }; return true }; if u[j] & 0xFC00 == 0xDC00 { return true }; j += 1 }; return false }
                let k = lone(x) ? "内容不同（切开了一个字）" : "内容不同"; badKinds[k, default: 0] += 1
                if k == "内容不同", badKinds[k]! <= 6 { func hex(_ u: [UInt16]) -> String { u[max(0, i - 4)..<min(u.count, i + 5)].map { String($0, radix: 16) }.joined(separator: " ") }; out("内容 seed=\(seed) .\(ext) 第\(i)字 编辑后=[\(hex(x))] 重新打开=[\(hex(y))]") }
                fresh.close(); continue
            }
            lines += e.lineCount
            var why = ""
            if e.lineCount != f.lineCount { why = "行数 \(e.lineCount)/\(f.lineCount)" }
            if why.isEmpty { for l in 0..<e.lineCount { let a = colors(e, l), b = colors(f, l); if !a.isEmpty { colored += 1 }; if a != b { why = "颜色 行\(l) \(e.line(at: l).debugDescription) 编辑后=[\(a)] 重新打开=[\(b)]"; break } } }
            if why.isEmpty { let a = layout(e), b = layout(f); if a != b { let i = zip(a, b).enumerated().first { $0.element.0 != $0.element.1 }?.offset ?? min(a.count, b.count); why = "折行 \(a.count)/\(b.count) 第\(i)行 编辑后=\(i < a.count ? a[i] : "-") 重新打开=\(i < b.count ? b[i] : "-")" } }
            fresh.close()
            if !why.isEmpty {
                if why.hasPrefix("折行") {
                    let f2 = open("b\(seed).\(ext)", e.text)!, g = f2.editor; func info(_ d: EditorDocument) -> String { let v = d.viewSettings; return "类型\(d.typeIndex) TAB\(v.tabColumns) 折返\(v.wrapMethod.rawValue)/\(v.wrapColumns)/类型\(v.typeWrapColumns) 间隔\(v.columnSpacing)" }; if type >= 0 { _ = g.changeTypeTemporarily(type) }; _ = g.setWrap(wrap, columns: columns)
                    func rows(_ d: EditorDocument, _ l: Int) -> String { (0..<d.layoutLineCount).map { d.layoutLine(at: $0) }.filter { $0.start.line == l }.map { "\($0.start.column)+\($0.length)" }.joined(separator: " ") }
                    out("    编辑后：\(info(e))；重新打开：\(info(g))；类型的历史：\(types)"); for l in 0..<e.lineCount where rows(e, l) != rows(g, l) { out("    行\(l) \(e.line(at: l).debugDescription)\n      编辑后   \(rows(e, l))\n      重新打开 \(rows(g, l))") }
                    _ = e.setWrap(EditorWrapMethod.none, columns: columns); _ = e.setWrap(wrap, columns: columns); out("    编辑后的文书重新折行以后和重新打开的\(layout(e) == layout(g) ? "一样" : "还是不一样")"); f2.close()
                }
                bad += 1; badKinds["\(ext) \(why.prefix(2))", default: 0] += 1
                if bad <= 12 { out("NG seed=\(seed) .\(ext) wrap=\(wrap.rawValue)/\(columns) step=\(step)：\(why)\n    最后的操作：\(log.suffix(3).joined(separator: " ｜ "))") }
                break
            }
        }
        doc.close(); try? FileManager.default.removeItem(at: T.appendingPathComponent("a\(seed).\(ext)")); try? FileManager.default.removeItem(at: T.appendingPathComponent("b\(seed).\(ext)"))
        seed += 1
    }
}
out("文书 \(docs)，类型 \(extSeen.count)，比较 \(checks) 次 \(lines) 行（有颜色的 \(colored) 行），不同 \(bad) 次 \(badKinds)"); try? FileManager.default.removeItem(at: T)
finishHost()
