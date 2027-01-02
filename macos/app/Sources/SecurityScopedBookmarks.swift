// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge

/// 「最近使ったファイル」的访问权限（第 31 步：沙盒文件访问）。
///
/// App Store 的 App 在沙盒里运行，只能读写用户在打开、保存对话框里选的文件和拖进来的文件，
/// 而且 App 结束后权限就没有了。原版的「最近使ったファイル」（sakura.ini 的 [MRU]）只记路径，
/// 重启后从菜单打开时沙盒不让读。所以打开、保存成功后，给这个文件建一个安全书签
/// （security-scoped bookmark）记下权限，从历史打开时用书签取回权限。
///
/// 书签存在 sakura.ini 旁边的 bookmarks.plist（路径 → 书签数据）。
/// 只留「最近使ったファイル」里还有的文件（与原版的历史一起变化，不会越来越多）和开着的文件。
final class BookmarkStore {
    /// App 用的：sakura.ini 旁边的 bookmarks.plist（核心库启动后才能用）
    static let shared = BookmarkStore(fileURL: URL(fileURLWithPath: EditorCore.settingsFilePath)
        .deletingLastPathComponent().appendingPathComponent("bookmarks.plist"))

    /// 設定で選んだファイル（ルールファイル、背景画像、単語ファイル、キーワード辞書。第 42 步）：
    /// 設定には路径だけ書くので、重启后も沙盒で読めるように書签を残す。「最近使ったファイル」とは別（履歴で消さない）
    static let settingFiles = BookmarkStore(fileURL: URL(fileURLWithPath: EditorCore.settingsFilePath)
        .deletingLastPathComponent().appendingPathComponent("setting-file-bookmarks.plist"))

    /// 書签を残した回数（許可がなくて読めなかったものを、許可が増えたら読み直すため）
    private(set) static var generation = 0

    let fileURL: URL
    private var bookmarks: [String: Data]

    init(fileURL: URL) {
        self.fileURL = fileURL
        if let data = try? Data(contentsOf: fileURL),
           let list = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Data] {
            bookmarks = list
        } else {
            bookmarks = [:]
        }
    }

    /// 记着书签的文件
    var paths: [String] { bookmarks.keys.sorted() }

    func hasBookmark(forPath path: String) -> Bool { bookmarks[path] != nil }

    func bookmark(forPath path: String) -> Data? { bookmarks[path] }

    /// 建书签（现在能访问时才建得了）。先用安全书签，建不了时（沙盒外运行的单元测试等）用普通书签
    static func create(_ url: URL) -> Data? {
        guard url.isFileURL else { return nil }
        return (try? url.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil))
            ?? (try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil))
    }

    /// 给这个文件建书签、记下来（打开、保存成功后调用）
    @discardableResult
    func remember(_ url: URL) -> Bool {
        guard let data = Self.create(url) else { return false }
        bookmarks[url.path] = data
        Self.generation += 1
        save()
        return true
    }

    /// 书签 → URL（可以 startAccessingSecurityScopedResource 的）和书签是不是旧了。文件不在了时是 nil
    static func resolve(_ data: Data) -> (url: URL, stale: Bool)? { resolve(data, options: []) }

    static func resolve(_ data: Data, options: URL.BookmarkResolutionOptions) -> (url: URL, stale: Bool)? {
        // 二度目は、沙盒の外で作った普通の書签のため。サーバーにつなげなかったときに、もう一度つなぎに行かない（待つ時間が 2 倍だった。1.0.2（卡死测试））
        resolveData(data, options.union(.withSecurityScope)) ?? resolveData(data, options.union([.withoutMounting, .withoutUI]))
    }
    /// 単体テストで差し替える（つながらないサーバーの代わり）
    static var resolveData: (_ data: Data, _ options: URL.BookmarkResolutionOptions) -> (url: URL, stale: Bool)? = { data, options in
        var stale = false
        return (try? URL(resolvingBookmarkData: data, options: options, relativeTo: nil, bookmarkDataIsStale: &stale)).map { ($0, stale) }
    }

    /// 用书签找回文件的 URL（可以 startAccessingSecurityScopedResource 的）。没有书签、文件不在了时是 nil。
    /// 书签旧了（文件被移动等）时重新建。
    /// mounting：外れているネットワークのボリュームに、つなぎに行く（つながるか、macOS があきらめるまで、何十秒も戻らないことがある）。
    /// ユーザーが頼んだのでないとき（描く・打つ・起動）は false にして、connect で裏でつなぐ
    func resolve(path: String, mounting: Bool = true) -> URL? {
        guard let (url, stale) = bookmarks[path].flatMap({ Self.resolve($0, options: mounting ? [] : [.withoutMounting, .withoutUI]) }) else { return nil }
        if stale {
            let accessing = url.startAccessingSecurityScopedResource()
            remember(url)
            if accessing { url.stopAccessingSecurityScopedResource() }
        }
        return url
    }

    /// 这个文件的书签があれば、権限を取り戻している間に body を実行する（書签がない・相対路径はそのまま）
    func withAccess<T>(path: String, mounting: Bool = true, _ body: () -> T) -> T {
        guard !path.isEmpty, let url = resolve(path: path, mounting: mounting) else { return body() }
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        return body()
    }

    // MARK: - 外れているネットワークのボリューム（1.0.2（卡死测试））

    /// つないでいる途中の所（終わるのを待っているもの）と、前につなぎに行った時刻
    private static var connecting: [String: [(Bool) -> Void]] = [:], lastAttempts: [String: DispatchTime] = [:]
    /// 単体テストで差し替える（秒）
    static var retryInterval = 300.0

    /// path が外れているネットワークのボリュームにあれば、裏でつないでから body。つなぐものがなければ、すぐに body。つながらないサーバーに
    /// メインスレッドでつなぎに行くと、一つのファイルごとに何十秒も画面が止まった。connected：今つながった（または、移動したファイルを書签で見つけた）。
    /// つながらなかった所には、しばらく行かない：いくつもファイルがあると、その数だけ待つことになる
    func connect(path: String, _ body: @escaping (_ connected: Bool) -> Void) {
        guard let bookmark = bookmarks[path], !FileManager.default.fileExists(atPath: path) else { return body(false) }
        let volume = Self.volume(of: path)
        if Self.connecting[volume] != nil { Self.connecting[volume]?.append(body); return }
        if let last = Self.lastAttempts[volume], .now() < last + Self.retryInterval { return body(false) }
        Self.connecting[volume] = [body]
        DispatchQueue.global(qos: .userInitiated).async {
            let connected = Self.resolve(bookmark, options: .withoutUI) != nil
            DispatchQueue.main.async {
                Self.lastAttempts[volume] = .now()
                Self.connecting.removeValue(forKey: volume)?.forEach { $0(connected) }
            }
        }
    }
    /// つなぐ単位：/Volumes の下の名前。ほかの所からたどるもの（シンボリックリンクなど）は、そのフォルダー
    private static func volume(of path: String) -> String {
        let parts = path.split(separator: "/", maxSplits: 2)
        return parts.count > 2 && parts[0] == "Volumes" ? String(parts[1]) : (path as NSString).deletingLastPathComponent
    }

    /// 只留这些路径的书签（「最近使ったファイル」里没有了的删掉）
    func prune(keeping keep: (String) -> Bool) {
        let before = bookmarks.count
        bookmarks = bookmarks.filter { keep($0.key) }
        if bookmarks.count != before { save() }
    }

    /// 只留核心库的历史里还有的文件，和现在开着的。历史最多 36 个：开着的更多时，不留的话，退出再启动以后，藏着的标签（HiddenTabs）读不了、回不来（1.0.2）
    func pruneToRecentFiles() {
        guard !LaunchOptions.current.quitsAfterGrep else { return }	// 别的进程：正在用的 App 开着哪些文件，这里不知道
        let open = Set(NSDocumentController.shared.documents.compactMap { $0.fileURL?.path } + HiddenTabs.waiting)
        prune { open.contains($0) || EditorCore.recentFile(path: $0) != nil }
    }

    /// 打开、保存以后整理。等到没有正在打开的文件：从 Finder 一次打开很多时，AppKit 先全部读完，再放进文档的一览
    func pruneLater() {
        guard !isPruneScheduled else { return }
        isPruneScheduled = true
        HiddenTabs.whenNothingIsOpening { [self] in
            isPruneScheduled = false
            pruneToRecentFiles()
        }
    }
    private var isPruneScheduled = false

    func removeAll() {
        bookmarks.removeAll()
        save()
    }

    private func save() {
        guard let data = try? PropertyListSerialization.data(fromPropertyList: bookmarks, format: .binary, options: 0) else { return }
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: fileURL, options: .atomic)
    }
}

/// 終了したときに開いていたファイルの文字コード・カーソルの位置など（1.0.2）。ふつうは「最近使ったファイル」から戻る。
///
/// 履歴は 36 個までなので、もっと多く開いていると入りきらない。しかも、入っていなかったファイルを戻すと、次に戻すファイルが
/// 履歴から押し出され、それを戻すとまた次が……で、ほとんどのタブが先頭の行に戻り、選んだ文字コードも忘れていた。
/// 入りきらないときは sakura.ini の隣の open-files.plist にも残して、次に起動したとき、そのファイルを読む直前に履歴へ戻す
enum OpenFileRecords {
    private struct Record: Codable {
        let path: String, encoding: Int, typeId: Int, line: Int, column: Int, topLine: Int, bookmarks: String

        init(_ file: EditorRecentFile) {
            (path, encoding, typeId, topLine, bookmarks) = (file.path, file.encoding, file.typeId, file.viewTopLine, file.bookmarks)
            (line, column) = (file.caret.line, file.caret.column)
        }

        func addToRecent() {
            EditorCore.addRecentFile(path: path, encoding: encoding, typeId: typeId, caret: EditorPosition(line: line, column: column),
                                     viewTopLine: topLine, bookmarks: bookmarks)
        }
    }

    static let fileURL = BookmarkStore.shared.fileURL.deletingLastPathComponent().appendingPathComponent("open-files.plist")
    /// 起動してから、窓口と隠れていたタブを戻し終わるまでの間だけ。その後は、いつもの通り履歴だけを使う
    private static var records: [String: Record] = [:]

    /// 起動したとき：入りきらなかったものと、今の履歴（戻す前に、ほかのファイルを開いて押し出されるかもしれない。両方にあれば、履歴のほうが新しい）。
    /// 履歴は 36 個全部：EditorCore.recentFiles は、メニューに出す数（既定 15）まで。
    /// ファイルは、全部戻すまで残しておく：途中で落ちても、次にまた戻せる
    static func load() {
        let saved = (try? Data(contentsOf: fileURL)).flatMap { try? PropertyListDecoder().decode([Record].self, from: $0) } ?? []
        let history = HistoryList(kind: .file)
        let recent = (0 ..< history.itemCount).compactMap { EditorCore.recentFile(path: history.itemText($0)) }
        for file in saved + recent.map(Record.init) { records[file.path] = file }
        HiddenTabs.whenNothingIsOpening { if HiddenTabs.waiting.isEmpty { finish() } }
    }

    /// 読む直前に。macOS は、読み終わるのを待たずに全部の窓口を頼むので、頼まれたときでは早すぎる
    static func putBack(_ path: String) { records[SakuraDocument.displayPath(path)]?.addToRecent() }
    static func encoding(_ path: String) -> EditorEncoding? { records[SakuraDocument.displayPath(path)]?.encoding }

    /// 戻している間に、ユーザーが保存した・閉じた：もう一度開いたら、新しいほうを使う
    static func refresh(_ path: String) {
        if let file = EditorCore.recentFile(path: path), records[file.path] != nil { records[file.path] = Record(file) }
    }

    /// 全部戻した。残しておいたファイルも消す：この後で文字コードを変えて保存しても、そこには前のものしかない
    static func finish() {
        records = [:]
        remove()
    }

    /// 終了するとき：開いているファイルを「最近使ったファイル」に登録する（原版は窓口を閉じるとき。第 31 步）
    static func save() {
        var files = records	// 戻している途中で終わる：まだ戻していないファイルの分
        for case let document as SakuraDocument in NSDocumentController.shared.documents {
            document.addToRecent()
            if let file = document.fileURL.flatMap({ EditorCore.recentFile(path: $0.path) }) { files[file.path] = Record(file) }
        }
        write(files.keys.contains { EditorCore.recentFile(path: $0) == nil } ? Array(files.values) : [])
        BookmarkStore.shared.pruneToRecentFiles()
    }

    static func remove() { write([]) }

    /// なければ消す。結果を出して終わるコマンドラインの Grep は別のプロセスなので触らない：使っている App が残したものを消してしまう
    private static func write(_ files: [Record]) {
        guard !LaunchOptions.current.quitsAfterGrep else { return }
        try? FileManager.default.removeItem(at: fileURL)
        if !files.isEmpty { try? PropertyListEncoder().encode(files).write(to: fileURL, options: .atomic) }
    }
}

/// 文件夹的访问权限（第 43 步：Grep 的検索場所、ファイルツリー）。
///
/// 沙盒里的 App 只能读用户在对话框里选的文件夹。Grep 的検索場所 由用户用「...」选，
/// 或者输入时没有权限的文件夹在 OK 时请用户在对话框里确认一次（原版没有这一步）。
/// 选过的文件夹记安全书签（folder-bookmarks.plist），重启后从书签取回权限，里面的文件夹、文件都能读写。
/// 取回的权限一直拿着，直到 App 结束（Grep 的结果打开文件、ファイルツリー 都要用）。
final class FolderAccess {
    static let shared = FolderAccess(store: BookmarkStore(fileURL: URL(fileURLWithPath: EditorCore.settingsFilePath)
        .deletingLastPathComponent().appendingPathComponent("folder-bookmarks.plist")))

    let store: BookmarkStore
    /// 拿着权限的文件夹（路径 → URL）
    private var accessing: [String: URL] = [:]

    /// 请用户授权的对话框（单元测试换掉）。路径 → 选了的文件夹（取消时 nil）
    static var choose: (_ path: String, _ message: String, _ parent: NSWindow?) -> URL? = { path, message, parent in
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = false
        panel.message = message
        panel.prompt = L10n.tr("許可", comment: "Grep のフォルダーの許可")
        panel.directoryURL = URL(fileURLWithPath: path, isDirectory: true)
        return panel.runModal() == .OK ? panel.url : nil
    }

    init(store: BookmarkStore) {
        self.store = store
    }

    /// 这个文件夹（或上层的文件夹）记着书签时取回权限。取回了、或者本来就能读时 true
    @discardableResult
    func startAccess(path: String, mounting: Bool = true) -> Bool {
        let path = Self.normalized(path)
        if accessing.keys.contains(where: { Self.contains($0, path) }) { return true }
        for saved in store.paths where Self.contains(saved, path) {
            if let url = store.resolve(path: saved, mounting: mounting) {
                if url.startAccessingSecurityScopedResource() || Self.isReadable(path) {
                    accessing[saved] = url
                    return true
                }
            }
        }
        return Self.isReadable(path)
    }

    /// 文件夹能读吗（沙盒外运行的单元测试、界面测试的 App 总是能读）
    static func isReadable(_ path: String) -> Bool {
        (try? FileManager.default.contentsOfDirectory(atPath: path)) != nil
    }

    /// 用户选了的文件夹：记书签，拿着权限
    func remember(_ url: URL) {
        store.remember(url)
        let path = Self.normalized(url.path)
        if accessing[path] == nil {
            _ = url.startAccessingSecurityScopedResource()
            accessing[path] = url
        }
    }

    /// 没有权限的文件夹请用户授权（对话框里显示这个文件夹，用户按「許可」）。都有权限时 true
    /// purpose：对话框的消息（nil 是 Grep 的「検索するには」）
    func ensureAccess(paths: [String], parent: NSWindow?, message purpose: String? = nil) -> Bool {
        for path in paths where !startAccess(path: path) {
            // 無いフォルダーは許可を求めない（OK の確かめで「検索対象フォルダーが正しくありません。」）
            if Self.doesNotExist(path) { continue }
            let format = purpose ?? L10n.tr("「%@」を検索するには、このフォルダーへのアクセスを許可してください。", comment: "Grep のフォルダーの許可")
            let message = String(format: format, path)
            guard let url = Self.choose(path, message, parent) else { return false }
            remember(url)
            if !startAccess(path: path) { return false }
        }
        return true
    }

    /// 文件（Grep 的结果、タグジャンプ）所在的文件夹的权限
    @discardableResult
    func startAccess(file: String, mounting: Bool = true) -> Bool {
        startAccess(path: (file as NSString).deletingLastPathComponent, mounting: mounting)
    }

    /// 無いフォルダー（沙盒で読めないだけのときは false）
    static func doesNotExist(_ path: String) -> Bool {
        var st = stat()
        return stat(path, &st) != 0 && errno == ENOENT
    }

    static func normalized(_ path: String) -> String {
        var p = (path as NSString).standardizingPath
        while p.count > 1 && p.hasSuffix("/") { p.removeLast() }
        return p
    }

    /// folder 是 path 本身或上层
    static func contains(_ folder: String, _ path: String) -> Bool {
        let f = normalized(folder), p = normalized(path)
        return p == f || p.hasPrefix(f == "/" ? f : f + "/")
    }
}
