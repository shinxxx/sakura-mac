// 界面测试用的「搬运工」：在沙盒外面，像 Finder 或别的程序那样给文件改名、搬走、换掉、删掉。
// 测试程序自己在沙盒里：写不了 App 容器外面的文件，它改名时别的 App 也收不到通知，所以由它代做（testU64・testU65）。
//
// 用法: mover <数据文件夹> <允许动的文件夹>
//   请求：<数据文件夹>/mover/request（第 1 行编号，第 2 行做什么，第 3 行、第 4 行是路径或文字）
//   回答：<数据文件夹>/mover/reply-<编号>
//   run-full-retest.sh 会启动它，结束时关掉。只动「允许动的文件夹」里面的文件。
//   launch 是例外：在后台启动测试用的 App（testU108。和重新登录时一样，不跑到前面。沙盒里的测试程序不能给别的 App 启动参数）。
import Foundation

guard CommandLine.arguments.count == 3 else { print("用法: mover <数据文件夹> <允许动的文件夹>"); exit(2) }
let box = URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathComponent("mover")
/// 「..」去掉；/private/tmp 和 /tmp 当成一样
func plain(_ path: String) -> String { let p = URL(fileURLWithPath: path).standardized.path; return p.hasPrefix("/private/") ? String(p.dropFirst(8)) : p }
let allowed = plain(CommandLine.arguments[2]) + "/"
let fm = FileManager.default
let parent = getppid()

/// 文件夹里的文件和内容（「名字=内容」，用空格隔开）
func tree(_ folder: String) -> String {
    var r: [String] = []
    for case let f as String in fm.enumerator(atPath: folder) ?? FileManager.DirectoryEnumerator() {
        let p = (folder as NSString).appendingPathComponent(f); var isDir: ObjCBool = false
        if fm.fileExists(atPath: p, isDirectory: &isDir), !isDir.boolValue { r.append("\(f)=\(((try? String(contentsOfFile: p, encoding: .utf8)) ?? "（读不了）").debugDescription)") }
    }
    return r.sorted().joined(separator: " ")
}

/// 文件夹里每个文件的属性：「名字 权限 [链接] [标签] [附加信息] 创建日期 内容」
func stat8(_ folder: String) -> String {
    let day = DateFormatter(); day.locale = Locale(identifier: "en_US_POSIX"); day.dateFormat = "yyyy-MM-dd"
    return ((try? fm.contentsOfDirectory(atPath: folder)) ?? []).sorted().map { n in
        let p = (folder as NSString).appendingPathComponent(n), at = (try? fm.attributesOfItem(atPath: p)) ?? [:]
        let link = (try? fm.destinationOfSymbolicLink(atPath: p)).map { " → \($0)" } ?? "", mode = String((at[.posixPermissions] as? Int) ?? 0, radix: 8)
        let tags = (try? URL(fileURLWithPath: p).resourceValues(forKeys: [.tagNamesKey]))?.tagNames ?? []
        let note = getxattr(p, "test.note", nil, 0, 0, XATTR_NOFOLLOW) > 0 ? " 有附加信息" : "", made = (at[.creationDate] as? Date).map(day.string) ?? "?"
        return "\(n)\(link) \(mode)\(tags.isEmpty ? "" : " 标签=\(tags.joined(separator: ","))")\(note) \(made) \((try? String(contentsOfFile: p, encoding: .utf8))?.trimmingCharacters(in: .newlines) ?? "（读不了）")"
    }.joined(separator: "；")
}

/// 在后台启动测试用的 App（编号和正式版不同的）。参数用 Tab 隔开
func launch(_ app: String, _ arguments: String) -> String {
    guard Bundle(path: app)?.bundleIdentifier?.hasPrefix("com.hanagumo.texteditor.") == true else { return "不允许启动：\(app)" }
    let open = Process(); open.executableURL = URL(fileURLWithPath: "/usr/bin/open")
    open.arguments = ["-g", "-a", app, "--args"] + arguments.components(separatedBy: "\t")
    do { try open.run() } catch { return error.localizedDescription }
    open.waitUntilExit()
    return open.terminationStatus == 0 ? "OK" : "open \(open.terminationStatus)"
}

func act(_ what: String, _ a: String, _ b: String) -> String {
    if what == "launch" { return launch(a, b) }
    guard plain(a).hasPrefix(allowed) else { return "不允许动：\(a)" }
    let u = URL(fileURLWithPath: a), c = NSFileCoordinator(filePresenter: nil); var error: NSError?, result = "没有做"
    func done(_ body: () throws -> Void) { do { try body(); result = "OK" } catch { result = error.localizedDescription } }
    switch what {
    case "make":	// 新的文件夹和文件（b 是内容，\n 表示换行）
        done { try? fm.removeItem(at: u.deletingLastPathComponent())
            try fm.createDirectory(at: u.deletingLastPathComponent().appendingPathComponent("sub"), withIntermediateDirectories: true)
            try b.replacingOccurrences(of: "\\n", with: "\n").write(to: u, atomically: false, encoding: .utf8) }
    case "tree": return tree(a)
    case "attrs":	// testU65（Grep置換）：执行权限、只限自己读、Finder 标签、附加信息、创建日期、符号链接
        done {
            try? fm.removeItem(at: u); try fm.createDirectory(at: u, withIntermediateDirectories: true)
            for (name, mode) in [("run.sh", 0o755), ("private.txt", 0o600), ("plain.txt", 0o644), ("real.dat", 0o644)] {
                let f = u.appendingPathComponent(name); try "needle\n".write(to: f, atomically: false, encoding: .utf8)
                if name == "plain.txt" { try (f as NSURL).setResourceValue(["Red"], forKey: .tagNamesKey); _ = setxattr(f.path, "test.note", "abc", 3, 0, 0) }
                try fm.setAttributes([.posixPermissions: mode, .creationDate: Date(timeIntervalSince1970: 1_577_934_245)], ofItemAtPath: f.path)
            }
            try fm.createSymbolicLink(atPath: u.appendingPathComponent("link.txt").path, withDestinationPath: "real.dat")
        }
    case "stat": return stat8(a)
    case "move":	// Finder 的做法（NSFileCoordinator 会通知打开着这个文件的 App）
        let v = URL(fileURLWithPath: b); guard plain(b).hasPrefix(allowed) else { return "不允许动：\(b)" }
        c.coordinate(writingItemAt: u, options: .forMoving, writingItemAt: v, options: .forReplacing, error: &error) { x, y in
            c.item(at: x, willMoveTo: y); done { try fm.moveItem(at: x, to: y); c.item(at: x, didMoveTo: y) }
        }
    case "mv":	// 终端的 mv
        guard plain(b).hasPrefix(allowed) else { return "不允许动：\(b)" }
        return rename(a, b) == 0 ? "OK" : "rename \(errno)"
    case "replace":	// vim 等：写到别的文件，再换上去
        done { let t = u.deletingLastPathComponent().appendingPathComponent(".tmp"); try b.replacingOccurrences(of: "\\n", with: "\n").write(to: t, atomically: false, encoding: .utf8)
            if rename(t.path, a) != 0 { throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) } }
    case "write":	// echo > 等：直接改里面
        done { let h = try FileHandle(forWritingTo: u); try h.truncate(atOffset: 0); h.write(Data(b.replacingOccurrences(of: "\\n", with: "\n").utf8)); try h.close() }
    case "delete":
        c.coordinate(writingItemAt: u, options: .forDeleting, error: &error) { x in done { try fm.removeItem(at: x) } }
    default: return "不认识：\(what)"
    }
    return error?.localizedDescription ?? result
}

var last = ""
while getppid() == parent {	// 启动它的脚本没了就结束
    usleep(200_000)
    guard let text = try? String(contentsOf: box.appendingPathComponent("request"), encoding: .utf8) else { continue }
    let l = text.components(separatedBy: "\n"); guard l.count >= 5, l[0] != last else { continue }	// 最后一行是空的＝写完了
    last = l[0]
    let r = act(l[1], l[2], l[3])
    try? r.write(to: box.appendingPathComponent("reply-\(l[0])"), atomically: true, encoding: .utf8)
}
