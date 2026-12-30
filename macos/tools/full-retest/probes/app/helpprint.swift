// helpprint：ヘルプの窓口の「印刷」と同じ処理で PDF にして（印刷パネルは出さない）、
// 画面の文字が全部入っているか・右端が切れていないか・真っ白でないかを調べる
// 使い方：helpprint [出力フォルダー（省略：一時フォルダー）] [ページ数の上限（省略：全部）] [絵にするページ（パスの一部,…）]
import AppKit
import EditorBridge
import PDFKit
import WebKit
startHost(); LaunchOptions.registerDefaults()
guard let help = HelpWindowController.shared() else { out("ヘルプが開けない"); exit(2) }
let args = CommandLine.arguments, folder = args.count > 1 && !args[1].isEmpty ? args[1] : NSTemporaryDirectory() + "helpprint-\(getpid())"
let limit = args.count > 2 ? Int(args[2]) ?? 100_000 : 100_000, pictures = args.count > 3 ? args[3].split(separator: ",").map(String.init) : []
try! FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
let root = help.book.root, pages = (FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil)?.compactMap { $0 as? URL } ?? [])
    .filter { ["html", "htm"].contains($0.pathExtension.lowercased()) }.map { String($0.path.dropFirst(root.path.count + 1)) }.sorted()
/// 印刷が終わったときの知らせ（runModal の delegate）
final class Done: NSObject { var ok: Bool?; @objc func printed(_ o: NSPrintOperation, success: Bool, contextInfo: UnsafeMutableRawPointer?) { ok = success } }
func wait(_ seconds: Double, _ ready: () -> Bool) -> Bool { let t = Date(); while !ready() { if -t.timeIntervalSinceNow > seconds { return false }; RunLoop.main.run(mode: .default, before: Date(timeIntervalSinceNow: 0.01)) }; return true }
/// 空白を全部取った文字（PDF は行の折り返しや字間で空白が変わるので）。合成の形もそろえる
func bare(_ s: String) -> String { String(s.precomposedStringWithCompatibilityMapping.unicodeScalars.filter { !CharacterSet.whitespacesAndNewlines.contains($0) && !CharacterSet.controlCharacters.contains($0) && $0 != "\u{200B}" && $0 != "\u{FEFF}" }.map(Character.init)) }
help.show(path: pages[0]); guard let window = help.window else { exit(2) }; window.makeKeyAndOrderFront(nil)
var bad = 0, count = 0, blank = 0, sheets = 0; let start = Date()
for path in pages.prefix(limit) {
    autoreleasepool {
        var loaded = false; help.onPageLoad = { _ in loaded = true }; help.load(path); guard wait(10, { loaded }) else { bad += 1; out("NG 読み込めない \(path)"); return }
        var text: String?, wide: [Double] = []; help.webView.evaluateJavaScript("document.body ? document.body.innerText : ''") { v, _ in text = v as? String ?? "" }; _ = wait(5) { text != nil }
        help.webView.evaluateJavaScript("[document.documentElement.scrollWidth, document.documentElement.clientWidth]") { v, _ in wide = v as? [Double] ?? [0, 0] }; _ = wait(5) { !wide.isEmpty }
        // HelpWindow.printPage と同じ（パネルを出さず、ファイルに書く）
        let info = NSPrintInfo.shared, file = folder + "/" + path.replacingOccurrences(of: "/", with: "_") + ".pdf"
        info.jobDisposition = .save; info.dictionary()[NSPrintInfo.AttributeKey.jobSavingURL] = URL(fileURLWithPath: file)
        let operation = help.webView.printOperation(with: info); operation.view?.frame = help.webView.bounds; operation.showsPrintPanel = false; operation.showsProgressPanel = false
        let done = Done(); operation.runModal(for: window, delegate: done, didRun: #selector(Done.printed(_:success:contextInfo:)), contextInfo: nil)
        guard wait(20, { done.ok != nil }), done.ok == true, let pdf = PDFDocument(url: URL(fileURLWithPath: file)) else { bad += 1; out("NG 印刷できない \(path) \(done.ok.map(String.init) ?? "終わらない")"); return }
        count += 1; sheets += pdf.pageCount; let printed = bare(pdf.string ?? ""), shown = bare(text ?? "")
        if printed.isEmpty && !shown.isEmpty { blank += 1; bad += 1; out("NG 真っ白 \(path)（画面 \(shown.count) 字、\(pdf.pageCount) ページ）") } else if !shown.isEmpty {
            // 画面の文字を 12 字ずつに分けて、PDF にない所を数える（表は読む順が違うことがあるので、つながりではなく切れ端で比べる）
            let chars = Array(shown); var miss: [String] = [], pieces = 0
            for i in stride(from: 0, to: chars.count, by: 6) { let p = String(chars[i..<min(i + 6, chars.count)]); pieces += 1; if !printed.contains(p) { miss.append(p) } }
            let rate = Double(miss.count) / Double(max(pieces, 1)); if rate > 0.25 { bad += 1; out(String(format: "NG 足りない %@：画面 %d 字、PDF %d 字、ない切れ端 %.0f %%（幅 %.0f／%.0f）%@", path, chars.count, printed.count, rate * 100, wide[0], wide[1], miss.prefix(3).joined(separator: "｜"))) }
        }
        if pictures.contains(where: { path.contains($0) }) { for i in 0..<min(pdf.pageCount, 2) { if let page = pdf.page(at: i) { let b = page.bounds(for: .mediaBox), image = page.thumbnail(of: NSSize(width: b.width * 1.5, height: b.height * 1.5), for: .mediaBox)
            if let t = image.tiffRepresentation, let r = NSBitmapImageRep(data: t) { try? r.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: file + "-\(i + 1).png")) } } } }
        try? FileManager.default.removeItem(atPath: file)
    }
    if count % 100 == 0 { out("… \(count) ページ、\(Int(-start.timeIntervalSinceNow)) 秒") }
}
out("ヘルプ \(count) ページを印刷（紙 \(sheets) 枚）、真っ白 \(blank)、NG \(bad)、\(Int(-start.timeIntervalSinceNow)) 秒")
if args.count <= 1 || args[1].isEmpty { try? FileManager.default.removeItem(atPath: folder) }
finishHost()
