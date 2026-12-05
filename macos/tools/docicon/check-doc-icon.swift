// 2026-12-05：用 Sakura 打开的文件，Finder 里显示的图标。install-app.sh 装好新版、lsregister 之后运行，CI 也运行。
// 不点任何东西、不要权限、不改系统的默认 App（只问 LaunchServices）。
//
//   check-doc-icon 输出文件夹 [Sakura.app 的路径]
//
// 做法：在临时文件夹里建文件，只对这个文件设「打开方式：Sakura」（Finder「显示简介」→「打开方式」相同，
// 存在文件的扩展属性 com.apple.LaunchServices.OpenWith 里），
// 问系统「Finder 用什么图标」（NSWorkspace.icon(forFile:)，与 Finder 相同），和这种文件的普通图标比较。存 PNG 供目视核对。
//
// 1. 没有系统图标的文件（系统不认识的扩展名）：要显示 Sakura 的文档图标（Info.plist 的 CFBundleTypeIconSystemGenerated）→ 不是就 NG
// 2. .txt：macOS 对自带图标的类型（纯文本、PDF 等）总用系统的图标，不管默认 App 是谁、Info.plist 怎么写
//    （2026-12-05 在 macOS 15・26・27 上对比 7 种写法确认）。只报告，不判断
// App 的路径省略时用 LaunchServices 登记的 com.hanagumo.texteditor。
// 返回：0 = OK，1 = NG
//
// 编译：xcrun swiftc -O -o build/check-doc-icon macos/tools/docicon/check-doc-icon.swift
import AppKit
import UniformTypeIdentifiers

let defaultBundleID = "com.hanagumo.texteditor"
let outDir = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : ".")
try? FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("sakura-docicon-\(getpid())")
try? FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: tmp) }

/// 256×256 的 RGBA 像素
func pixels(_ image: NSImage) -> (NSBitmapImageRep, [UInt8]) {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 256, pixelsHigh: 256, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 256 * 4, bitsPerPixel: 32)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    image.draw(in: NSRect(x: 0, y: 0, width: 256, height: 256))
    NSGraphicsContext.restoreGraphicsState()
    return (rep, Array(UnsafeBufferPointer(start: rep.bitmapData!, count: 256 * 256 * 4)))
}

let ws = NSWorkspace.shared
let appArg = CommandLine.arguments.count > 2 ? URL(fileURLWithPath: CommandLine.arguments[2]) : nil
let bundleID = appArg.flatMap { Bundle(url: $0)?.bundleIdentifier } ?? defaultBundleID
guard let app = appArg ?? ws.urlForApplication(withBundleIdentifier: bundleID) else {
    print("NG  找不到 Sakura（\(bundleID)）")
    exit(1)
}

/// 建文件、只对它设打开方式 Sakura，返回（系统选的 App，与普通图标不同的像素 %）
func check(_ name: String, generic: NSImage, png: String) -> (String, Double) {
    let file = tmp.appendingPathComponent(name)
    try! "hello\n".write(to: file, atomically: true, encoding: .utf8)
    let openWith: [String: Any] = ["version": 0, "path": app.path, "bundleidentifier": bundleID]
    let data = try! PropertyListSerialization.data(fromPropertyList: openWith, format: .binary, options: 0)
    let r = data.withUnsafeBytes { setxattr(file.path, "com.apple.LaunchServices.OpenWith", $0.baseAddress, data.count, 0, 0) }
    if r != 0 { print("NG  不能设置打开方式（errno \(errno)）"); exit(1) }
    let handler = ws.urlForApplication(toOpen: file).flatMap { Bundle(url: $0)?.bundleIdentifier } ?? "(无)"
    let (rep, icon) = pixels(ws.icon(forFile: file.path))
    let (_, base) = pixels(generic)
    try? rep.representation(using: .png, properties: [:])?.write(to: outDir.appendingPathComponent(png))
    var diff = 0
    for i in stride(from: 0, to: icon.count, by: 4) where zip(icon[i..<i + 4], base[i..<i + 4]).contains(where: { abs(Int($0) - Int($1)) > 24 }) {
        diff += 1
    }
    return (handler, Double(diff) * 100 / Double(256 * 256))
}

var ng = false
// 1. 系统不认识的扩展名
let ext = "sakuradocicontest"
let (h1, p1) = check("sample.\(ext)", generic: ws.icon(for: UTType(filenameExtension: ext) ?? .data), png: "unknown-ext-icon.png")
print("    .\(ext)（打开方式：Sakura）的 App：\(h1)，与普通图标不同的像素 \(String(format: "%.1f", p1))%")
if h1 != bundleID {
    print("NG  设了打开方式，但系统没有选 Sakura（\(h1)）"); ng = true
} else if p1 >= 5 {
    print("OK  系统没有图标的文件显示 Sakura 的文档图标（\(outDir.path)/unknown-ext-icon.png）")
} else {
    print("NG  系统没有图标的文件还是普通图标（\(outDir.path)/unknown-ext-icon.png）"); ng = true
}
// 2. .txt（只报告）
let (h2, p2) = check("sample.txt", generic: ws.icon(for: .plainText), png: "txt-icon.png")
print("    .txt（打开方式：Sakura）的 App：\(h2)，与系统的文本图标不同的像素 \(String(format: "%.1f", p2))%（macOS 对 .txt 总用系统图标）")
exit(ng ? 1 : 0)
