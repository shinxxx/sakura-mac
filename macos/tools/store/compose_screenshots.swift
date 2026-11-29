// 第 53 步：Mac App Store 用的截图的合成。
//
// 界面测试 testStoreScreenshots 留下的编辑窗口的截图（store-<语言>-<序号>-<场面>）放在浅色的背景上，
// 上面加这个语言的说明文字（macos/store/<商店的语言>/screenshots.txt 的第 <序号> 行），做成 2880×1800 的 PNG（App Store 接受的 16:10 的大小）。
//
//   compose_screenshots <截图的文件夹（xcresulttool export attachments 的结果，有 manifest.json）> <macos/store> <输出的文件夹>
//
// 输出：<输出的文件夹>/<商店的语言>/<序号>-<场面>.png。同时自动检查（有问题时打印出来，返回 1）：
//   - 每个语言 4 张都有，大小正好 2880×1800，没有透明通道
//   - 截图不是空白（颜色的种类够多）、比例是横长的；窗口的圆角外面（拍到的桌面）剪掉，剪的内侧没有桌面的颜色
//   - 说明文字在一行里放得下（字号不小于 56 点），不超出画面
//
// 编译：xcrun swiftc -O -o build/compose_screenshots macos/tools/store/compose_screenshots.swift
import AppKit
import Foundation

let canvasSize = CGSize(width: 2880, height: 1800)
/// 界面测试的语言 → App Store Connect 的语言（macos/store 下的文件夹）
let locales: [(test: String, store: String)] = [("ja", "ja"), ("en", "en-US"), ("zh-Hans", "zh-Hans")]
let scenes = ["editor", "outline", "find", "settings"]
let backgroundTop = CGColor(srgbRed: 0xFD / 255, green: 0xEE / 255, blue: 0xF3 / 255, alpha: 1)
let backgroundBottom = CGColor(srgbRed: 0xF5 / 255, green: 0xF6 / 255, blue: 0xFA / 255, alpha: 1)
let textColor = NSColor(srgbRed: 0x2A / 255, green: 0x2A / 255, blue: 0x33 / 255, alpha: 1)

var problems: [String] = []

let args = CommandLine.arguments
guard args.count == 4 else {
    FileHandle.standardError.write("用法：compose_screenshots <截图的文件夹> <macos/store> <输出的文件夹>\n".data(using: .utf8)!)
    exit(2)
}
/// 环境变量 SAKURA_STORE_CORNERS_WARN=1（CI）：窗口角的检查只打印提醒
let cornersAreWarnings = ProcessInfo.processInfo.environment["SAKURA_STORE_CORNERS_WARN"] == "1"
let shotsDir = URL(fileURLWithPath: args[1])
let storeDir = URL(fileURLWithPath: args[2])
let outDir = URL(fileURLWithPath: args[3])

/// manifest.json：[{ "testIdentifier": …, "attachments": [{ "exportedFileName": …, "suggestedHumanReadableName": … }] }]
func attachmentFiles() -> [String: URL] {
    var files: [String: URL] = [:]
    guard let data = try? Data(contentsOf: shotsDir.appendingPathComponent("manifest.json")),
          let tests = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return files }
    for test in tests {
        for a in test["attachments"] as? [[String: Any]] ?? [] {
            guard let file = a["exportedFileName"] as? String, let name = a["suggestedHumanReadableName"] as? String,
                  name.hasPrefix("store-") else { continue }
            // 「store-ja-1-editor_0_<UUID>.png」→「store-ja-1-editor」
            let base = name.components(separatedBy: "_").first ?? name
            files[(base as NSString).deletingPathExtension] = shotsDir.appendingPathComponent(file)
        }
    }
    return files
}

func font(for locale: String, size: CGFloat) -> NSFont {
    // 汉字的字形：日文用日文的字体，中文用中文的字体（系统字体的后备会按系统的语言选，可能用错）
    let name = locale == "ja" ? "HiraginoSans-W6" : locale.hasPrefix("zh") ? "PingFangSC-Semibold" : ""
    return NSFont(name: name, size: size) ?? .systemFont(ofSize: size, weight: .bold)
}

func cgImage(_ url: URL) -> CGImage? {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
    return CGImageSourceCreateImageAtIndex(source, 0, nil)
}

/// 颜色的种类（粗略：每个分量取高 4 位），空白的画面很少
func colorVariety(_ image: CGImage) -> Int {
    let w = 200, h = 125
    guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                              space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue),
          let data = ctx.data else { return 0 }
    ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
    let p = data.assumingMemoryBound(to: UInt8.self)
    var set = Set<Int>()
    for i in 0..<(w * h) {
        set.insert(Int(p[i * 4] >> 4) << 8 | Int(p[i * 4 + 1] >> 4) << 4 | Int(p[i * 4 + 2] >> 4))
    }
    return set.count
}

/// 剪掉窗口的圆角时的半径（点）
let cornerRadiusPoints: CGFloat = 18

/// 截图的像素/点 = 截图的宽 / 窗口的宽（1120 点，UITesting.storeWindowSize）
func pixelsPerPoint(_ shot: CGImage) -> CGFloat {
    CGFloat(shot.width) / 1120
}

/// 窗口的圆角（右上、左下、右下）在剪的圆的内侧没有桌面：角的半径大小的范围里、剪剩的像素与那条边的窗口的颜色（离角 80 点的地方）差不多。
/// 左上有信号灯的按钮，不看
func cornerLeaks(_ shot: CGImage) -> [String] {
    let w = shot.width, h = shot.height
    guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                              space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue),
          let data = ctx.data else { return ["读不了截图"] }
    ctx.draw(shot, in: CGRect(x: 0, y: 0, width: w, height: h))
    let p = data.assumingMemoryBound(to: UInt8.self)
    func color(_ x: Int, _ yTop: Int) -> (Int, Int, Int) {
        let o = yTop * ctx.bytesPerRow + x * 4	// ビットマップのメモリは上の行から
        return (Int(p[o]), Int(p[o + 1]), Int(p[o + 2]))
    }
    let ppp = pixelsPerPoint(shot)
    let r = cornerRadiusPoints * ppp
    let box = Int(r.rounded(.up))
    let refOffset = Int(80 * ppp)
    var leaks: [String] = []
    // (名字, 角的 x, 角的 y, x 的方向, y 的方向)
    for (name, cx, cy, dx, dy) in [("右上", w - 1, 0, -1, 1), ("左下", 0, h - 1, 1, -1), ("右下", w - 1, h - 1, -1, -1)] {
        let ref = color(cx + dx * refOffset, cy + dy * 2)
        var bad = 0
        for i in 0..<box {
            for j in 0..<box {
                // 剪的圆角的内侧（圆心は角から r 内側）
                let fx = CGFloat(i) + 0.5, fy = CGFloat(j) + 0.5
                if hypot(r - fx, r - fy) > r - 1 { continue }
                if i < 2 || j < 2 { continue }	// 窓の縁の線
                let c = color(cx + dx * i, cy + dy * j)
                if abs(c.0 - ref.0) + abs(c.1 - ref.1) + abs(c.2 - ref.2) > 90 { bad += 1 }
            }
        }
        if bad > 0 { leaks.append("\(name)の角に窓の外（桌面）の色が \(bad) 像素") }
    }
    return leaks
}

/// 一张商店用的图。截图在下面，说明文字在上面
func compose(shot: CGImage, caption: String, locale: String, name: String) -> CGContext? {
    guard let ctx = CGContext(data: nil, width: Int(canvasSize.width), height: Int(canvasSize.height), bitsPerComponent: 8,
                              bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                              bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
    // 背景（上淡いピンク → 下淡いグレー）
    let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [backgroundTop, backgroundBottom] as CFArray,
                              locations: [0, 1])!
    ctx.drawLinearGradient(gradient, start: CGPoint(x: 0, y: canvasSize.height), end: .zero, options: [])

    // 说明文字：一行，放不下时缩小字号
    let captionArea = CGRect(x: 120, y: canvasSize.height - 330, width: canvasSize.width - 240, height: 260)
    var size: CGFloat = 92
    var text = NSAttributedString()
    while size >= 56 {
        text = NSAttributedString(string: caption, attributes: [.font: font(for: locale, size: size), .foregroundColor: textColor])
        if text.size().width <= captionArea.width { break }
        size -= 4
    }
    let textSize = text.size()
    if size < 56 || textSize.width > captionArea.width {
        problems.append("\(name)：说明文字太长，一行放不下（\(caption)）")
    }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
    text.draw(at: CGPoint(x: captionArea.midX - textSize.width / 2, y: captionArea.midY - textSize.height / 2))
    NSGraphicsContext.restoreGraphicsState()

    // 截图：放在说明文字的下面，保持比例，窗口的圆角外面（拍到的桌面）剪掉，加阴影
    let area = CGRect(x: 150, y: 70, width: canvasSize.width - 300, height: canvasSize.height - 330 - 70 - 30)
    let shotSize = CGSize(width: shot.width, height: shot.height)
    let scale = min(area.width / shotSize.width, area.height / shotSize.height)
    let drawSize = CGSize(width: (shotSize.width * scale).rounded(), height: (shotSize.height * scale).rounded())
    let rect = CGRect(x: (area.midX - drawSize.width / 2).rounded(), y: (area.maxY - drawSize.height).rounded(),
                      width: drawSize.width, height: drawSize.height)
    // 窗口的圆角的外面（拍到的桌面）剪掉。macOS 26 的窗口的圆角约 16 点，稍大一点剪
    let radius = cornerRadiusPoints * pixelsPerPoint(shot) * scale
    let path = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -24), blur: 70, color: CGColor(gray: 0, alpha: 0.28))
    ctx.addPath(path)
    ctx.setFillColor(CGColor(gray: 1, alpha: 1))
    ctx.fillPath()
    ctx.restoreGState()
    ctx.saveGState()
    ctx.addPath(path)
    ctx.clip()
    ctx.interpolationQuality = .high
    ctx.draw(shot, in: rect)
    ctx.restoreGState()
    return ctx
}

func writePNG(_ ctx: CGContext, _ url: URL) -> Bool {
    guard let image = ctx.makeImage(),
          let dest = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) else { return false }
    CGImageDestinationAddImage(dest, image, nil)
    return CGImageDestinationFinalize(dest)
}

let files = attachmentFiles()
var written = 0
for locale in locales {
    let captionsURL = storeDir.appendingPathComponent(locale.store).appendingPathComponent("screenshots.txt")
    let captions = ((try? String(contentsOf: captionsURL, encoding: .utf8)) ?? "")
        .components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    if captions.count != scenes.count {
        problems.append("\(captionsURL.path)：说明文字应该有 \(scenes.count) 行，现在是 \(captions.count) 行")
    }
    let dir = outDir.appendingPathComponent(locale.store)
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    for (i, scene) in scenes.enumerated() {
        let key = "store-\(locale.test)-\(i + 1)-\(scene)"
        guard let url = files[key], let shot = cgImage(url) else {
            problems.append("\(key)：没有界面测试的截图")
            continue
        }
        if colorVariety(shot) < 40 { problems.append("\(key)：截图几乎是空白") }
        // CI（1 倍的画面、别的 macOS）的窗口角不同：只作为提醒，不算失败（CI 的图不上传，商店用的图在 Mac 上做）
        for leak in cornerLeaks(shot) {
            if cornersAreWarnings { print("提醒（CI）：\(key)：\(leak)") } else { problems.append("\(key)：\(leak)") }
        }
        let ratio = CGFloat(shot.width) / CGFloat(shot.height)
        if ratio < 1.3 || ratio > 1.8 { problems.append("\(key)：截图的比例不对（\(shot.width)×\(shot.height)）") }
        let caption = i < captions.count ? captions[i] : ""
        let name = "\(locale.store)/\(i + 1)-\(scene).png"
        guard let ctx = compose(shot: shot, caption: caption, locale: locale.store, name: name) else {
            problems.append("\(name)：合成失败")
            continue
        }
        // 检查：大小、透明通道
        if ctx.width != Int(canvasSize.width) || ctx.height != Int(canvasSize.height) { problems.append("\(name)：大小 \(ctx.width)×\(ctx.height)") }
        if ctx.alphaInfo != .noneSkipLast { problems.append("\(name)：有透明通道") }
        let out = dir.appendingPathComponent("\(i + 1)-\(scene).png")
        if !writePNG(ctx, out) { problems.append("\(name)：写不了 \(out.path)") } else { written += 1 }
        // 写出的文件再读一次确认
        if let check = cgImage(out) {
            if check.width != 2880 || check.height != 1800 { problems.append("\(name)：文件的大小 \(check.width)×\(check.height)") }
            let alpha = check.alphaInfo
            if alpha == .first || alpha == .last || alpha == .premultipliedFirst || alpha == .premultipliedLast {
                problems.append("\(name)：文件有透明通道")
            }
        }
    }
}

print("商店用的截图：\(written) 张 → \(outDir.path)")
if problems.isEmpty {
    print("截图的检查：没有问题")
    exit(0)
}
for p in problems { print("截图的问题：\(p)") }
exit(1)
