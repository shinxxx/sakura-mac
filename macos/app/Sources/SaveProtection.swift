// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge

/// 保存が途中で止まっても、元のファイルの中身をなくさない（1.0.2，卡死测试。Mac 版独有）。
///
/// 保存は原版と同じく、元のファイルを空にしてから直接書く（SakuraDocument.writeSafely）。書いている途中で App が終わる、
/// ディスクがいっぱいになる等で止まると、元の中身も新しい中身も途中までしか残らなかった。そこで：
///
/// 1. 書く前に、元のファイルの写しを設定ファイルの隣のフォルダー（SaveProtection）に残す。同じボリューム（APFS）ではクローン：
///    500 MB でも約 2 ミリ秒で、場所も取らない。クローンできない所（USB メモリ・ネットワークの上）は copyLimit まで普通に写す
/// 2. 書けたら写しを消す。書けなかったら、ファイルの中身と更新日時を元に戻す（空き容量がなくて写し直せなければ、クローンと入れ替える）。
///    どうしても戻せなかったら写しを持っておき（damaged）、同じファイルの次の保存で使う
/// 3. 途中で App が終わったら（戻せないまま終わったときも）写しが残る。次に起動したとき、ファイルを開く前に、戻すかどうかを聞く（offerToRestore）
///
/// 写しには、元のファイルのパスと権限（書签）を拡張属性で付けておく。写しを持っている間は flock をかける：App が終われば外れるので、
/// 別に起動している Sakura Note が保存している途中のものと区別できる
final class SaveProtection {
    /// 保存できなかったあとの、元のファイルの状態
    enum Outcome {
        /// 書き始めていない（開けなかった等）
        case untouched
        /// 保存を始める前の内容に戻した
        case restored
        /// 戻せなかった（写しは残してある）
        case damaged

        /// 保存できなかったときのエラーに足す説明
        var message: String? {
            switch self {
            case .untouched: return nil
            case .restored: return L10n.tr("ファイルは、保存を始める前の内容に戻しました。", comment: "保存できなかったとき（Mac 版）")
            case .damaged:
                return L10n.tr("ファイルには途中までしか書かれていない可能性があります。保存を始める前の内容は残してあり、次に起動したときに戻せます。",
                               comment: "保存できなかったとき（Mac 版）")
            }
        }
    }

    /// 写しを置くフォルダー（どのプロファイルでも同じ）
    static var folder = URL(fileURLWithPath: EditorCore.profileSettingsFilePath).deletingLastPathComponent()
        .appendingPathComponent("SaveProtection", isDirectory: true)
    /// クローンできないときに写す大きさの上限（バイト）。遅いディスクの大きいファイルを読み直して、保存を待たせない
    static var copyLimit = 8 << 20
    /// 元のファイルがある場所が見つからない（外したディスク等）写しを残しておく日数
    static var daysToKeep = 30.0
    /// 単体テストで差し替える（クローンできないディスク）
    static var clone: (_ from: String, _ to: String) -> Bool = { clonefile($0, $1, 0) == 0 }
    /// 単体テストで差し替える（空き容量がなくて、記録を付けられない）
    static var attach: (_ record: Data, _ file: Int32) -> Bool = { record, file in
        record.withUnsafeBytes { fsetxattr(file, Record.name, $0.baseAddress, $0.count, 0, 0) } == 0
    }
    /// 写しを取ったあと、書き始める前に呼ぶ（界面测试用：保存の途中で終わる。UITesting.swift）
    static var afterCopying: ((URL) -> Void)?

    private let url: URL
    private let copy: URL
    /// 写しを開いたもの（flock をかけてある）
    private let file: Int32
    /// 書き始める前の元のファイル
    private let before: stat
    /// 戻せなかったときの、途中までのファイル（外したディスク等で見つからなければ nil）
    private var left: stat?

    /// 戻せなかったもの（Outcome.damaged）。保存した文書を閉じても、App が終わるまで持っておく
    static var damaged: [SaveProtection] = []

    /// 書く前：写しを取る。前の保存で戻せなくて、ファイルがそのとき途中まで書いたままなら、その写しを続けて使う
    /// （今のファイルを写しても、途中までの中身しかない）
    static func start(_ url: URL, bookmark: @autoclosure () -> Data?) -> SaveProtection? {
        damaged.last { $0.isFor(url) && $0.left.map { isUnchanged(url, since: $0) } ?? true } ?? SaveProtection(url, bookmark: bookmark)
    }

    /// 元のファイルがない・空・普通のファイルでない・書けないとき、写しを取れないときは nil（前と同じように書く）
    private init?(_ url: URL, bookmark: () -> Data?) {
        var info = stat()
        guard stat(url.path, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_size > 0, access(url.path, W_OK) == 0 else { return nil }
        try? FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        let copy = Self.folder.appendingPathComponent(UUID().uuidString)
        guard Self.clone(url.path, copy.path) || (info.st_size <= Self.copyLimit
            && copyfile(url.path, copy.path, nil, copyfile_flags_t(COPYFILE_DATA | COPYFILE_STAT)) == 0) else {
            unlink(copy.path)
            return nil
        }
        chmod(copy.path, S_IRUSR | S_IWUSR)
        let file = open(copy.path, O_RDONLY | O_CLOEXEC)
        guard file >= 0 else {
            unlink(copy.path)
            return nil
        }
        flock(file, LOCK_EX | LOCK_NB)
        // 書签は大きいので、空き容量がなくて付けられなければ、なしで付ける。パスも付けられなければ、次に起動したときに元のファイルが分からない
        let date = Date()
        guard Record(path: url.path, bookmark: bookmark(), date: date).write(to: file) || Record(path: url.path, date: date).write(to: file) else {
            close(file)
            unlink(copy.path)
            return nil
        }
        self.url = url
        self.copy = copy
        self.file = file
        before = info
        Self.afterCopying?(url)
    }

    deinit { close(file) }

    /// url に書けた：写しを消す（前の保存で戻せなかったときの写しも、もう要らない）
    static func saved(_ url: URL, _ protection: SaveProtection?) {
        protection?.discard()
        for kept in damaged where kept.isFor(url) { kept.discard() }
    }

    /// 書けなかった：元に戻す
    func failed() -> Outcome {
        let isDamaged = Self.damaged.contains { $0 === self }
        if !isDamaged, Self.isUnchanged(url, since: before) {
            discard()
            return .untouched
        }
        guard Self.putBack(copy, file, to: url) else {
            var info = stat()
            left = stat(url.path, &info) == 0 ? info : nil
            if !isDamaged { Self.damaged.append(self) }
            return .damaged
        }
        discard()
        return .restored
    }

    /// 文書でないファイル（設定のエクスポート・キーマクロ）を書く。書けなかったら、書く前の中身に戻す（第 9 次全面测试 D41）。
    /// 戻り値：書けたか。書けなかったとき、エラーの文の後ろに足す説明（なければ空）
    static func guarding(_ path: String, _ write: () -> Bool) -> (written: Bool, note: String) {
        let url = URL(fileURLWithPath: path)
        let protection = start(url, bookmark: BookmarkStore.create(url))
        if write() {
            saved(url, protection)
            return (true, "")
        }
        return (false, (protection?.failed().message).map { "\n\n" + $0 } ?? "")
    }

    private func discard() {
        unlink(copy.path)
        Self.damaged.removeAll { $0 === self }
    }

    private func isFor(_ url: URL) -> Bool { SakuraDocument.encodingKey(self.url) == SakuraDocument.encodingKey(url) }

    /// url のファイルが info のときのまま
    private static func isUnchanged(_ url: URL, since info: stat) -> Bool {
        var now = stat()
        return stat(url.path, &now) == 0 && now.st_ino == info.st_ino && now.st_size == info.st_size
            && now.st_mtimespec.tv_sec == info.st_mtimespec.tv_sec && now.st_mtimespec.tv_nsec == info.st_mtimespec.tv_nsec
    }

    // MARK: - 写しの中身と記録

    /// 写しの中身を元のファイルに戻す。書き直せないとき（空き容量がない等。元の中身の場所は、写しがまだ使っている）は、
    /// 場所を取らないクローンと入れ替える：ハードリンクは切れるが、途中までの中身を残すよりよい
    private static func putBack(_ copy: URL, _ file: Int32, to url: URL) -> Bool {
        if write(file, to: url.path) { return true }
        var info = stat()
        let clone = folder.appendingPathComponent(UUID().uuidString)
        guard stat(url.path, &info) == 0, access(url.path, W_OK) == 0, Self.clone(copy.path, clone.path) else { return false }
        removexattr(clone.path, Record.name, 0)
        chmod(clone.path, info.st_mode & 0o7777)
        if rename(clone.path, url.resolvingSymlinksInPath().path) == 0 { return true }
        unlink(clone.path)
        return false
    }

    /// 写しの中身と更新日時を path のファイルに書く。同じファイルのまま中身だけを入れ替える（権限・拡張属性はそのまま）
    private static func write(_ file: Int32, to path: String, creating: Bool = false) -> Bool {
        let target = open(path, O_WRONLY | O_CLOEXEC | (creating ? O_CREAT : 0), 0o644)
        guard target >= 0 else { return false }
        defer { close(target) }
        var info = stat()
        guard fstat(file, &info) == 0, lseek(file, 0, SEEK_SET) == 0, ftruncate(target, 0) == 0,
              fcopyfile(file, target, nil, copyfile_flags_t(COPYFILE_DATA)) == 0 else { return false }
        futimens(target, [timespec(tv_sec: 0, tv_nsec: Int(UTIME_OMIT)), info.st_mtimespec])
        return true
    }

    /// 写しに付ける記録（拡張属性）
    private struct Record: Codable {
        static let name = "jp.sakura-editor.save-protection"
        var path: String
        var bookmark: Data?
        /// 保存を始めた時刻
        var date: Date
        /// 途中で終わったあとの最初の起動で見た、元のファイルの更新日時（ファイルが見えなければ、そのときの時刻）
        var seen: Date?

        /// 付けられたら true
        func write(to file: Int32) -> Bool {
            guard let data = try? PropertyListEncoder().encode(self) else { return false }
            return SaveProtection.attach(data, file)
        }

        /// 記録がない（付ける前に App が終わった）。読めないだけのときは false
        static func isMissing(on file: Int32) -> Bool { fgetxattr(file, name, nil, 0, 0, 0) < 0 && errno == ENOATTR }

        static func read(from file: Int32) -> Record? {
            let size = fgetxattr(file, name, nil, 0, 0, 0)
            guard size > 0 else { return nil }
            var data = Data(count: size)
            guard data.withUnsafeMutableBytes({ fgetxattr(file, name, $0.baseAddress, size, 0, 0) }) == size else { return nil }
            return try? PropertyListDecoder().decode(Record.self, from: data)
        }
    }

    private static func copies() -> [URL] {
        (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
    }

    /// 保存の途中でない写し（flock がかけられるもの）の記録。body には開いたものを渡す
    private static func withIdleCopy<T>(_ copy: URL, _ body: (Int32, Record?) -> T?) -> T? {
        let file = open(copy.path, O_RDONLY | O_CLOEXEC)
        guard file >= 0 else { return nil }
        defer { close(file) }
        guard flock(file, LOCK_EX | LOCK_NB) == 0 else { return nil }
        return body(file, Record.read(from: file))
    }

    // MARK: - 起動のとき

    /// 保存が途中で止まったファイル（App が終わった・戻せなかった）
    struct Interrupted {
        /// 保存を始める前の中身
        let copy: URL
        /// 元のファイル（書签があれば、移動・改名した先）
        let url: URL
        /// 保存を始めた時刻
        let date: Date
        /// 途中で終わったあとの最初の起動のあとで、ファイルが変わった（「あとで決める」のあとで保存し直した等）
        let isChangedSince: Bool
    }

    enum Answer {
        case restore, keepCurrent, later

        var title: String {
            switch self {
            case .restore: return L10n.tr("保存を始める前に戻す", comment: "保存が途中で止まったとき（Mac 版）")
            case .keepCurrent: return L10n.tr("今のファイルのままにする", comment: "保存が途中で止まったとき（Mac 版）")
            case .later: return L10n.tr("あとで決める", comment: "保存が途中で止まったとき（Mac 版）")
            }
        }
    }

    /// 残っている写し（新しい順）。今のファイルと同じ中身のもの（書き始める前に終わった）は消す
    static func interrupted() -> [Interrupted] {
        copies().compactMap { copy in
            withIdleCopy(copy) { (file, record) -> Interrupted? in
                guard var record else {
                    if Record.isMissing(on: file) { unlink(copy.path) }	// 元のファイルには、まだ書き始めていない
                    return nil
                }
                // つないでいないディスク（ネットワークの上など）は、つなぎに行かない（起動を待たせない）
                let url = record.bookmark.flatMap { BookmarkStore.resolve($0, options: [.withoutMounting, .withoutUI]) }?.url
                    ?? URL(fileURLWithPath: record.path)
                let accessing = url.startAccessingSecurityScopedResource()
                defer { if accessing { url.stopAccessingSecurityScopedResource() } }
                if isSame(copy.path, url.path) {
                    unlink(copy.path)
                    return nil
                }
                let modified = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
                let seen = record.seen ?? modified ?? Date()
                if record.seen == nil {
                    record.seen = seen
                    _ = record.write(to: file)
                }
                if FolderAccess.doesNotExist(url.deletingLastPathComponent().path) {	// 外したディスク等：つないだときに聞く
                    if Date().timeIntervalSince(record.date) > daysToKeep * 86400 { unlink(copy.path) }
                    return nil
                }
                return Interrupted(copy: copy, url: url, date: record.date, isChangedSince: modified.map { $0 > seen } ?? false)
            }
        }.sorted { $0.date > $1.date }
    }

    /// 調べた答え（写し・元のファイルと、元のファイルの更新日時ごとに。写しは作った後で変わらない）
    private static var compared: [String: Bool] = [:]

    /// 同じ中身か。1.0.2（卡死测试）：一つ聞くたびに全部調べ直す（offerToRestore）ので、ファイルが変わっていなければ前の答えを使う
    /// （1 GB の写しが 5 つあると、起動に 134 秒かかった）。contentsEqual は小さく読んで遅いので、4 MB ずつ読んで比べる
    static func isSame(_ copy: String, _ path: String) -> Bool {
        var a = stat(), b = stat()
        guard stat(copy, &a) == 0, stat(path, &b) == 0, b.st_mode & S_IFMT == S_IFREG, a.st_size == b.st_size else { return false }
        let key = "\(copy)\n\(path)\n\(b.st_ino) \(b.st_mtimespec.tv_sec) \(b.st_mtimespec.tv_nsec)"
        if let same = compared[key] { return same }
        let one = open(copy, O_RDONLY | O_CLOEXEC), other = open(path, O_RDONLY | O_CLOEXEC)
        defer { if one >= 0 { close(one) }; if other >= 0 { close(other) } }
        guard one >= 0, other >= 0 else { return false }
        let size = 4 << 20
        let x = UnsafeMutableRawPointer.allocate(byteCount: size, alignment: 16384), y = UnsafeMutableRawPointer.allocate(byteCount: size, alignment: 16384)
        defer { x.deallocate(); y.deallocate() }
        var at: off_t = 0, same = true
        while same, at < a.st_size {
            let n = pread(one, x, size, at)
            guard n > 0, pread(other, y, n, at) == n else { return false }	// 読めない：中身が違うときと同じく、聞く
            same = memcmp(x, y, n) == 0
            at += off_t(n)
        }
        compared[key] = same
        return same
    }

    /// 起動のとき、ファイルを開く前：保存が途中で止まったファイルがあれば、戻すかどうかを聞く。
    /// 同じファイルの写しが二つ以上あることもあり、戻すとファイルが変わるので、一つ聞くたびに調べ直す
    static func offerToRestore() {
        var asked: Set<String> = []
        while let item = interrupted().first(where: { !asked.contains($0.copy.lastPathComponent) }) {
            asked.insert(item.copy.lastPathComponent)
            switch ask(item) {
            case .restore:
                if restore(item) { unlink(item.copy.path) }
            case .keepCurrent:
                unlink(item.copy.path)
            case .later:
                break	// 次に起動したときにまた聞く
            }
        }
    }

    /// 元のファイルに戻す。書けない（権限がない・ファイルがない）ときは戻す場所を選んでもらう。やめたら false
    private static func restore(_ item: Interrupted) -> Bool {
        withIdleCopy(item.copy) { (file, _) -> Bool? in
            let accessing = item.url.startAccessingSecurityScopedResource()
            defer { if accessing { item.url.stopAccessingSecurityScopedResource() } }
            if putBack(item.copy, file, to: item.url) { return true }
            while let url = chooseURL(item.url) {
                if write(file, to: url.path, creating: true) { return true }
            }
            return false
        } ?? false
    }

    /// 戻すかどうかを聞く（単体テストで差し替える）
    static var ask: (Interrupted) -> Answer = { item in
        let (alert, answers) = question(item)
        NSApp.activate(ignoringOtherApps: true)
        let button = alert.runModal().rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
        return answers.indices.contains(button) ? answers[button] : .later
    }

    /// 聞く窓口と、ボタンの順の答え。ファイルがそのあとで変わっているときは、return キーで今の内容をなくさないようにする
    static func question(_ item: Interrupted) -> (alert: NSAlert, answers: [Answer]) {
        let title, information: String
        let answers: [Answer]
        if item.isChangedSince {
            title = L10n.tr("「%@」の、保存が途中で止まる前の内容が残してあります。その内容に戻しますか?", comment: "保存が途中で止まったとき（Mac 版）")
            information = L10n.tr("ファイルは、そのあとで変更されています。戻すと、今の内容はなくなります。\n\n場所：%@\n保存が途中で止まる前：%@\n今のファイル：%@",
                                  comment: "保存が途中で止まったとき（Mac 版）")
            answers = [.keepCurrent, .later, .restore]
        } else {
            title = L10n.tr("前回、「%@」の保存が途中で止まりました。保存を始める前の内容に戻しますか?", comment: "保存が途中で止まったとき（Mac 版）")
            information = L10n.tr("ファイルには途中までしか書かれていない可能性があります。\n\n場所：%@\n保存を始める前：%@\n今のファイル：%@",
                                  comment: "保存が途中で止まったとき（Mac 版）")
            answers = [.restore, .later, .keepCurrent]
        }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = String(format: title, item.url.lastPathComponent)
        alert.informativeText = String(format: information, item.url.deletingLastPathComponent().path, description(item.copy), description(item.url))
        for answer in answers {
            let button = alert.addButton(withTitle: answer.title)
            // NSAlert が Esc を割り当てるのは題が「Cancel」のボタンだけなので、自分で割り当てる
            if answer == .later { button.keyEquivalent = "\u{1b}" }
        }
        return (alert, answers)
    }

    /// 大きさと更新日時。ファイルがなければ「なし」
    private static func description(_ url: URL) -> String {
        guard let info = try? FileManager.default.attributesOfItem(atPath: url.path), let size = info[.size] as? Int64,
              let date = info[.modificationDate] as? Date else { return L10n.tr("なし", comment: "保存が途中で止まったとき（Mac 版）") }
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        formatter.includesActualByteCount = true
        return formatter.string(fromByteCount: size) + "  " + DateFormatter.localizedString(from: date, dateStyle: .medium, timeStyle: .medium)
    }

    /// 戻す場所を選んでもらう（単体テストで差し替える）
    static var chooseURL: (URL) -> URL? = { url in
        let panel = NSSavePanel()
        panel.message = L10n.tr("元のファイルに書き込めません。保存を始める前の内容を書く場所を選んでください。", comment: "保存が途中で止まったとき（Mac 版）")
        panel.directoryURL = url.deletingLastPathComponent()
        panel.nameFieldStringValue = url.lastPathComponent
        return panel.runModal() == .OK ? panel.url : nil
    }
}
