// 2026-12-05：把 Sakura 设为默认打开方式的文件，Finder 里显示的图标是不是 Sakura 的文档图标。
// install-app.sh 装好新版、lsregister 之后运行。不点任何东西、不要权限（只问 LaunchServices）。
//
//   check-doc-icon 输出文件夹 [Sakura.app 的路径]
//
// 做法：在临时文件夹里建 .txt 文件，只对这个文件设「打开方式：Sakura」（Finder「显示简介」→「打开方式」相同，
// 存在文件的扩展属性 com.apple.LaunchServices.OpenWith 里；不改系统的默认 App），
// 问系统「Finder 用什么图标」（NSWorkspace.icon(forFile:)，与 Finder 相同），
// 和系统的普通文本图标（NSWorkspace.icon(for: .plainText)）比较。存两张 PNG 供目视核对。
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
let file = tmp.appendingPathComponent("sample.txt")
try! "hello\n".write(to: file, atomically: true, encoding: .utf8)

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
// 只对这个文件设打开方式（Finder 的「打开方式」写的就是这个扩展属性：二进制 plist）
let openWith: [String: Any] = ["version": 0, "path": app.path, "bundleidentifier": bundleID]
let xattrData = try! PropertyListSerialization.data(fromPropertyList: openWith, format: .binary, options: 0)
let setResult = xattrData.withUnsafeBytes { setxattr(file.path, "com.apple.LaunchServices.OpenWith", $0.baseAddress, xattrData.count, 0, 0) }
if setResult != 0 { print("NG  不能设置打开方式（errno \(errno)）"); exit(1) }
let handler = ws.urlForApplication(toOpen: file)
let handlerID = handler.flatMap { Bundle(url: $0)?.bundleIdentifier } ?? "(无)"
let (iconRep, icon) = pixels(ws.icon(forFile: file.path))
let (genericRep, generic) = pixels(ws.icon(for: .plainText))
try? iconRep.representation(using: .png, properties: [:])?.write(to: outDir.appendingPathComponent("txt-icon.png"))
try? genericRep.representation(using: .png, properties: [:])?.write(to: outDir.appendingPathComponent("plain-text-generic.png"))

var diff = 0
for i in stride(from: 0, to: icon.count, by: 4) where zip(icon[i..<i + 4], generic[i..<i + 4]).contains(where: { abs(Int($0) - Int($1)) > 24 }) {
    diff += 1
}
let percent = Double(diff) * 100 / Double(256 * 256)
print("    .txt（打开方式：Sakura）的 App：\(handlerID)（\(handler?.path ?? "-")），与普通文本图标不同的像素 \(String(format: "%.1f", percent))%")
guard handlerID == bundleID else {
    print("NG  设了打开方式，但系统没有选 Sakura（\(handlerID)）")
    exit(1)
}
if percent >= 5 {
    print("OK  .txt 显示 Sakura 的文档图标（\(outDir.path)/txt-icon.png）")
    exit(0)
}
print("NG  .txt 还是普通文本图标（\(outDir.path)/txt-icon.png）")
exit(1)
