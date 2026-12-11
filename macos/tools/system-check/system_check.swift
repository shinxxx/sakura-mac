// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib
//
// 第 112 步（全面重测）：系统相关部分的自动检查。/Applications 里装的 App 在 Finder・LaunchServices 里的样子。
//   system_check <App 的路径> <输出文件夹>
// 输出：report.txt（结果）、icon-*.png（App 图标・各种文件在 Finder 里的图标）
// 只读：不改默认打开方式等任何设置
import AppKit
import UniformTypeIdentifiers

let args = CommandLine.arguments
guard args.count == 3 else { print("用法: system_check <App> <输出文件夹>"); exit(2) }
let appURL = URL(fileURLWithPath: args[1])
let out = URL(fileURLWithPath: args[2])
try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
var report = ""
var ng = 0
func say(_ s: String) { report += s + "\n"; print(s) }
func check(_ ok: Bool, _ s: String) { say((ok ? "OK  " : "NG  ") + s); if !ok { ng += 1 } }

func savePNG(_ image: NSImage, _ name: String, size: CGFloat = 128) {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size), bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    image.draw(in: NSRect(x: 0, y: 0, width: size, height: size))
    NSGraphicsContext.restoreGraphicsState()
    try? rep.representation(using: .png, properties: [:])?.write(to: out.appendingPathComponent(name + ".png"))
}

guard let bundle = Bundle(url: appURL), let info = bundle.infoDictionary else { print("App が読めない: \(appURL.path)"); exit(1) }
let bundleID = bundle.bundleIdentifier ?? "?"
say("== App")
say("路径: \(appURL.path)")
say("bundle ID: \(bundleID)")
say("版本: \(info["CFBundleShortVersionString"] ?? "?") (\(info["CFBundleVersion"] ?? "?"))")
for key in ["SakuraBuildDate", "SakuraCommit", "SakuraBuildTime", "SakuraGitHash"] where info[key] != nil {
    say("\(key): \(info[key]!)")
}
say("显示名: \(FileManager.default.displayName(atPath: appURL.path))")
check(info["CFBundleIconFile"] != nil || info["CFBundleIconName"] != nil, "Info.plist 有图标（CFBundleIconFile=\(info["CFBundleIconFile"] ?? "-") CFBundleIconName=\(info["CFBundleIconName"] ?? "-")）")
if let file = info["CFBundleIconFile"] as? String {
    let icns = bundle.resourceURL!.appendingPathComponent(file.hasSuffix(".icns") ? file : file + ".icns")
    check(FileManager.default.fileExists(atPath: icns.path), "图标文件 \(icns.lastPathComponent) 在 Resources 里")
}
let appIcon = NSWorkspace.shared.icon(forFile: appURL.path)
savePNG(appIcon, "icon-app", size: 256)
// Finder が汎用アイコン（App のアイコンが付いていない）を出していないか：汎用 App アイコンと比べる
let generic = NSWorkspace.shared.icon(for: .application)
func pixels(_ image: NSImage) -> Data? {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 32, pixelsHigh: 32, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                               isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 128, bitsPerPixel: 32)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    image.draw(in: NSRect(x: 0, y: 0, width: 32, height: 32))
    NSGraphicsContext.restoreGraphicsState()
    return rep.bitmapData.map { Data(bytes: $0, count: 32 * 128) }
}
check(pixels(appIcon) != pixels(generic), "Finder 里 App 的图标不是系统的通用图标（icon-app.png）")

say("")
say("== 文件类型（Info.plist）")
let docTypes = info["CFBundleDocumentTypes"] as? [[String: Any]] ?? []
for t in docTypes {
    say("  \(t["CFBundleTypeName"] ?? "?") role=\(t["CFBundleTypeRole"] ?? "-") rank=\(t["LSHandlerRank"] ?? "-") types=\((t["LSItemContentTypes"] as? [String] ?? []).joined(separator: ",")) icon=\(t["CFBundleTypeIconFile"] ?? t["CFBundleTypeIconSystemGenerated"] ?? "-")")
}
check(!docTypes.isEmpty, "有 CFBundleDocumentTypes")

say("")
say("== 登记的副本（LaunchServices・Spotlight）")
let copies = NSWorkspace.shared.urlsForApplications(withBundleIdentifier: bundleID)
for c in copies { say("  \(c.path)") }
let extra = copies.filter { $0.standardizedFileURL.path != appURL.standardizedFileURL.path && !$0.path.contains("/.Trash/") }
check(extra.isEmpty, "这个 bundle ID 只有 /Applications 的一个（启动台・App 搜索不会出现好几个。别的副本：\(extra.count) 个）")
let defaultApp = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
check(defaultApp?.standardizedFileURL.path == appURL.standardizedFileURL.path, "用 bundle ID 打开时启动的是 /Applications 的（\(defaultApp?.path ?? "无")）")

say("")
say("== 各种文件：默认打开方式・「このアプリケーションで開く」里有没有・Finder 图标")
let samples = ["txt", "cpp", "h", "c", "md", "ini", "log", "csv", "json", "xml", "html", "js", "py", "sh", "bat", "java", "rb", "swift", "yml", "conf", "noext"]
let dir = FileManager.default.temporaryDirectory.appendingPathComponent("sakura-system-check-\(getpid())")
try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
for ext in samples {
    let file = dir.appendingPathComponent(ext == "noext" ? "README" : "sample.\(ext)")
    try? "sample\n".write(to: file, atomically: true, encoding: .utf8)
    let type = (try? file.resourceValues(forKeys: [.contentTypeKey]))?.contentType
    let handlers = NSWorkspace.shared.urlsForApplications(toOpen: file)
    let listed = handlers.contains { Bundle(url: $0)?.bundleIdentifier == bundleID }
    let def = NSWorkspace.shared.urlForApplication(toOpen: file)
    let defName = def.map { FileManager.default.displayName(atPath: $0.path) } ?? "无"
    check(listed, String(format: "%-12@ type=%@ 默认=%@ ／「このアプリケーションで開く」里%@", file.lastPathComponent as NSString,
                         type?.identifier ?? "?", defName, listed ? "有" : "没有"))
    savePNG(NSWorkspace.shared.icon(forFile: file.path), "icon-file-\(ext)", size: 64)
}

say("")
say(ng == 0 ? "全部 OK" : "NG \(ng) 项")
try? report.write(to: out.appendingPathComponent("report.txt"), atomically: true, encoding: .utf8)
try? FileManager.default.removeItem(at: dir)	// exit の前に消す（トップレベルの defer は exit では走らない）
exit(ng == 0 ? 0 : 1)
