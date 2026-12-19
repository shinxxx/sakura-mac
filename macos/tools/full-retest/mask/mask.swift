// 全面重测：上传截图前的检查和遮盖。
//   mask <in.png> <out.png>      遮住可能含用户名的文字，打印「标记<TAB>被遮的文字」
//   mask --selftest [截图文件夹]  自测（合成图；给了截图文件夹时也用第 6 次漏过的几张原图）
// 标记：MASKEDn＝遮了 n 块；PANEL＝文件面板（侧栏有个人文件夹）；FULLSCREEN＝整个屏幕（可能拍到桌面和别的 App）。
// 有 PANEL 或 FULLSCREEN 的图不上传。
import AppKit
import Foundation
import Vision

let user = NSUserName().lowercased()

func lev(_ a: String, _ b: String) -> Int {
    let a = Array(a), b = Array(b)
    if a.isEmpty { return b.count }
    if b.isEmpty { return a.count }
    var p = Array(0...b.count)
    for i in 1...a.count {
        var c = [i] + Array(repeating: 0, count: b.count)
        for j in 1...b.count { c[j] = min(p[j] + 1, c[j - 1] + 1, p[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1)) }
        p = c
    }
    return p[b.count]
}

/// 文字识别会认错（第 6 次：英文界面的「/Users/名字/Library」被认成「/sers/名字z/Library」，只认精确用户名的第一版漏了），
/// 所以用户名按编辑距离 ≤2 模糊匹配，像主目录路径的整行都遮
func looksPrivate(_ s: String) -> Bool {
    let l = s.lowercased()
    if l.contains(user) { return true }
    let tokens = l.split(whereSeparator: { "/ \\:　.,;'\"()[]「」…‥>~".contains($0) }).map(String.init)  // 被切掉的名字会读成「shen…」
    if tokens.contains(where: { abs($0.count - user.count) <= 2 && lev($0, user) <= 2 }) { return true }
    // 被窗口边缘切掉一半的用户名（第 6 次：文件面板侧栏的「shen…」）：4 个字以上、是用户名的一段
    if tokens.contains(where: { $0.count >= 4 && user.contains($0) }) { return true }
    return ["users/", "sers/", "/user", "library/", "/library", "containers/", "~/"].contains { l.contains($0) }
}

/// 文件面板的侧栏（字小，识别常缺字，所以用片段）。命中 2 个以上算面板
/// （「場所」「書類」「タグ」「ユーザ」在 App 自己的保存确认框和帮助里也有，不算）
let panelWords = ["よく使う項目", "最近の項目", "ウンロード", "スクトップ", "iclou", "airdrop", "アプリケー", "ダウン", "新規フォルダ"]

struct Result { var masked = 0; var panel = false; var fullscreen = false; var hits: [String] = [] }

func process(_ cg: CGImage, out: URL?) -> Result {
    let W = CGFloat(cg.width), H = CGFloat(cg.height)
    var r = Result(), rects: [CGRect] = [], panelHits = Set<String>()
    // 整个屏幕大小（或更大）的截图：可能拍到桌面和别的 App（第 6 次 menu-61-すべて最小化）
    let screenMax = NSScreen.screens.map { $0.frame.width * $0.backingScaleFactor }.max() ?? 2560
    if W >= screenMax * 0.9 || W >= 3000 { r.fullscreen = true }
    for langs in [["ja-JP", "en-US"], ["en-US"]] {
        let req = VNRecognizeTextRequest()
        req.recognitionLevel = .accurate; req.recognitionLanguages = langs; req.usesLanguageCorrection = false
        try? VNImageRequestHandler(cgImage: cg).perform([req])
        for o in req.results ?? [] {
            for t in o.topCandidates(3) {
                let l = t.string.lowercased()
                for w in panelWords where l.contains(w) { panelHits.insert(w) }
            }
            if let t = o.topCandidates(3).first(where: { looksPrivate($0.string) }) {
                let b = o.boundingBox  // 整行遮到行尾
                rects.append(CGRect(x: b.minX * W - 6, y: b.minY * H - 6, width: W - b.minX * W + 6, height: b.height * H + 12))
                r.hits.append(t.string)
            }
        }
    }
    r.panel = panelHits.count >= 2
    r.masked = rects.count
    if let out {
        let ctx = CGContext(data: nil, width: cg.width, height: cg.height, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: W, height: H))
        ctx.setFillColor(NSColor.black.cgColor)
        rects.forEach { ctx.fill($0) }
        try! NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])!.write(to: out)
    }
    return r
}

func flags(_ r: Result) -> String {
    var f: [String] = []
    if r.fullscreen { f.append("FULLSCREEN") }
    if r.masked > 0 { f.append("MASKED\(r.masked)") }
    if r.panel { f.append("PANEL") }
    return f.joined(separator: ",")
}

func load(_ url: URL) -> CGImage? { NSBitmapImageRep(data: (try? Data(contentsOf: url)) ?? Data())?.cgImage }

/// 合成测试图：白底黑字
func render(_ lines: [String], size: CGSize = CGSize(width: 1400, height: 500), font: CGFloat = 22) -> CGImage {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height), bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSColor.white.setFill(); NSRect(origin: .zero, size: size).fill()
    for (i, s) in lines.enumerated() {
        (s as NSString).draw(at: NSPoint(x: 30, y: size.height - CGFloat(i + 1) * (font * 2)),
                             withAttributes: [.font: NSFont.systemFont(ofSize: font), .foregroundColor: NSColor.black])
    }
    NSGraphicsContext.restoreGraphicsState()
    return rep.cgImage!
}

func selftest(_ shots: String?) -> Int32 {
    var fails = 0
    func check(_ name: String, _ ok: Bool, _ detail: String) { print("\(ok ? "OK" : "NG")  \(name)  \(detail)"); if !ok { fails += 1 } }
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("mask-selftest-\(getpid()).png")
    defer { try? FileManager.default.removeItem(at: tmp) }
    func afterMaskStillHasUser() -> Bool {
        guard let cg = load(tmp) else { return true }
        let req = VNRecognizeTextRequest(); req.recognitionLevel = .accurate; req.usesLanguageCorrection = false
        try? VNImageRequestHandler(cgImage: cg).perform([req])
        return (req.results ?? []).contains { o in o.topCandidates(3).contains { looksPrivate($0.string) } }
    }
    // 1) 路径里有用户名
    var r = process(render(["The current settings are saved to this file:", "/Users/\(NSUserName())/Library/Containers/x/Data/", "Done."]), out: tmp)
    check("用户名的路径", r.masked > 0 && !afterMaskStillHasUser(), flags(r))
    // 2) 识别容易认错的写法（第 6 次漏遮的样子）
    r = process(render(["/sers/\(NSUserName().dropLast())z/Library/Containers/com.example/Data/"]), out: tmp)
    check("认错的路径（/sers/…z/Library）", r.masked > 0 && !afterMaskStillHasUser(), flags(r))
    // 3) 文件面板的侧栏
    r = process(render(["よく使う項目", "デスクトップ", "ダウンロード", "iCloud Drive", "場所"], size: CGSize(width: 600, height: 400), font: 14), out: nil)
    check("文件面板的侧栏", r.panel, flags(r))
    // 4) 全屏截图
    r = process(render(["desktop"], size: CGSize(width: 3360, height: 2100)), out: nil)
    check("全屏大小的截图", r.fullscreen, flags(r))
    // 5) 半截的用户名（窗口边缘切掉的侧栏）
    r = process(render(["場所", "iCloud Drive", String(NSUserName().prefix(4))], size: CGSize(width: 600, height: 400), font: 18), out: tmp)
    check("半截的用户名", r.masked > 0, flags(r))
    r = process(render(["場所", "iCloud Drive", String(NSUserName().prefix(4)) + "…"], size: CGSize(width: 600, height: 400), font: 18), out: tmp)
    check("半截的用户名＋…", r.masked > 0, flags(r))
    // 6) 普通的编辑画面不误判
    r = process(render(["#include \"tag4.h\"", "int main() {", "    return 0;", "}"]), out: tmp)
    check("普通文字不遮", r.masked == 0 && !r.panel && !r.fullscreen, flags(r))
    // 7) 第 6 次漏过・误判过的原图（本机有截图时）
    if let shots {
        let cases: [(String, (Result) -> Bool, String)] = [
            ("reset-lang-en-confirm.png", { $0.masked > 0 }, "要遮"),
            ("menu-61-すべて最小化.png", { $0.fullscreen }, "FULLSCREEN"),
            ("regex3-EXPORT.png", { $0.panel }, "PANEL"),
            ("dlg-タイプ別設定一覧-btn-IDC_BUTTON_EXPORT.png", { $0.panel }, "PANEL"),
            ("dlg-タイプ別設定一覧-btn-IDC_BUTTON_IMPORT.png", { $0.panel && $0.masked > 0 }, "PANEL＋遮住半截的用户名"),
            ("reset-03-save-prompt.png", { !$0.panel && $0.masked == 0 }, "App 的保存确认框不算面板"),
            ("menu-19-ヘルプキーワード検索.png", { !$0.panel && $0.masked == 0 }, "帮助窗口不算面板"),
        ]
        for (f, ok, want) in cases {
            let u = URL(fileURLWithPath: shots).appendingPathComponent(f)
            guard let cg = load(u) else { print("--  \(f) 没有（跳过）"); continue }
            let res = process(cg, out: tmp)
            let still = want == "要遮" ? afterMaskStillHasUser() : false  // 遮完再识别一次，不应再有
            check(f, ok(res) && !still, "\(flags(res))（应为 \(want)）")
        }
    }
    print(fails == 0 ? "自测全部通过" : "自测 NG \(fails) 项")
    return fails == 0 ? 0 : 1
}

let args = CommandLine.arguments
if args.count >= 2 && args[1] == "--selftest" { exit(selftest(args.count >= 3 ? args[2] : nil)) }
guard args.count >= 3, let cg = load(URL(fileURLWithPath: args[1])) else { print("ERR"); exit(1) }
let r = process(cg, out: URL(fileURLWithPath: args[2]))
print(flags(r) + "\t" + r.hits.prefix(3).joined(separator: " | "))
