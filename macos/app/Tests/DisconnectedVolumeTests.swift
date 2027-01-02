// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge
import XCTest

/// 外れているネットワークのボリュームにあるファイル（1.0.2，卡死测试。SecurityScopedBookmarks.swift の BookmarkStore.connect）。
///
/// 書签からファイルを探すと、macOS はそのサーバーにつなぎに行く。つながらないサーバーでは何十秒も戻らず、描くたび・打つたび・
/// 起動して隠れていたタブを戻すたびに、メインスレッドで待っていた（画面もキーも動かない）。
/// - ユーザーが頼んだのでないとき（背景画像・補完の辞書・タブの復元）は、つながないで先へ進む。つなぐのは裏のスレッドで、一つのボリュームに一度だけ
/// - ユーザーが頼んだとき（「最近使ったファイル」など）は、前と同じくつなぐ
///
/// タブの復元は HiddenTabsTests（SakuraDocumentController が要る）
final class DisconnectedVolumeTests: FullRetest9TestCase {
    override func setUpWithError() throws {
        try super.setUpWithError()
        restore { VolumeStub.stop() }
    }

    private func store() -> BookmarkStore { BookmarkStore(fileURL: workDir.appendingPathComponent("bookmarks-\(UUID().uuidString).plist")) }

    /// names のファイルを作って、書签を残してから消す（ボリュームが外れた）
    private func disconnected(_ names: [String], in store: BookmarkStore) throws -> [String] {
        try names.map { name in
            let url = workDir.appendingPathComponent(name)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data("\(name)\n".utf8).write(to: url)
            XCTAssertTrue(store.remember(url))
            try FileManager.default.removeItem(at: url)
            return url.path
        }
    }

    // MARK: - BookmarkStore

    /// 二度目（沙盒の外で作った普通の書签のため）は、もうつなぎに行かない：つながらないサーバーで待つ時間が 2 倍だった。
    /// mounting: false なら一度も行かない
    func testOnlyTheFirstTryConnects() throws {
        let store = store(), path = try disconnected(["a.txt"], in: store)[0], real = BookmarkStore.resolveData
        defer { BookmarkStore.resolveData = real }
        var tried: [URL.BookmarkResolutionOptions] = []
        BookmarkStore.resolveData = { _, options in
            tried.append(options)
            return nil
        }
        XCTAssertNil(store.resolve(path: path))
        XCTAssertEqual(tried, [[.withSecurityScope], [.withoutMounting, .withoutUI]])
        tried = []
        XCTAssertNil(store.resolve(path: path, mounting: false))
        XCTAssertEqual(tried, [[.withSecurityScope, .withoutMounting, .withoutUI], [.withoutMounting, .withoutUI]])
        tried = []
        XCTAssertEqual(store.withAccess(path: path, mounting: false) { 1 }, 1)
        XCTAssertFalse(FolderAccess(store: store).startAccess(file: path + "/b", mounting: false))
        XCTAssertEqual(tried.count, 4)
        XCTAssertTrue(tried.allSatisfy { $0.contains(.withoutMounting) && $0.contains(.withoutUI) })
    }

    /// 裏でつなぐ：メインスレッドは止まらない。同じボリュームのファイルは、一度つなぐ間みんな待って、頼んだ順に答えが来る
    func testConnectingDoesNotBlockTheMainThread() throws {
        let store = store(), paths = try disconnected(["a.txt", "b.txt", "c.txt"], in: store)
        VolumeStub.start(wait: 0.5) { _ in
            for path in paths { FileManager.default.createFile(atPath: path, contents: Data("x\n".utf8)) }
            return true
        }
        var answers: [String] = []
        let ticks = ticks {
            for (index, path) in paths.enumerated() { store.connect(path: path) { answers.append("\(index) \($0)") } }
            XCTAssertEqual(answers, [], "まだつないでいる")
            XCTAssertTrue(waitUntil(5) { answers.count == 3 })
        }
        XCTAssertEqual(answers, ["0 true", "1 true", "2 true"])
        XCTAssertEqual([VolumeStub.attempts, VolumeStub.onMainThread], [1, 0])
        XCTAssertGreaterThan(ticks, 3, "その間も動いている")
        // つながった後は、すぐ
        answers = []
        store.connect(path: paths[0]) { answers.append("\($0)") }
        XCTAssertEqual(answers, ["false"], "つなぐものがない")
        XCTAssertEqual(VolumeStub.attempts, 1)
    }

    /// つなぐものがないとき（ファイルがある・書签がない）はすぐに
    func testNothingToConnect() throws {
        let store = store(), here = try write("here.txt", "x\n")
        XCTAssertTrue(store.remember(here))
        VolumeStub.start()
        var answers: [Bool] = []
        store.connect(path: here.path) { answers.append($0) }
        store.connect(path: workDir.appendingPathComponent("unknown.txt").path) { answers.append($0) }
        XCTAssertEqual(answers, [false, false])
        XCTAssertEqual(VolumeStub.attempts, 0)
    }

    /// つながらなかったボリュームには、しばらく行かない（ファイルの数だけ待つことになる）。ほかのボリュームは別
    func testUnreachableVolumeIsNotTriedAgainSoon() throws {
        let store = store(), paths = try disconnected(["v1/a.txt", "v1/b.txt", "v2/c.txt"], in: store), interval = BookmarkStore.retryInterval
        defer { BookmarkStore.retryInterval = interval }
        VolumeStub.start(wait: 0.05)
        var answers: [Bool] = []
        func connect(_ index: Int) {
            answers = []
            store.connect(path: paths[index]) { answers.append($0) }
            XCTAssertTrue(waitUntil(5) { answers == [false] }, "\(index)")
        }
        connect(0)
        XCTAssertEqual(VolumeStub.attempts, 1)
        connect(0)
        connect(1)
        XCTAssertEqual(VolumeStub.attempts, 1, "同じ所には、もう行かない")
        connect(2)
        XCTAssertEqual(VolumeStub.attempts, 2)
        BookmarkStore.retryInterval = 0
        connect(1)
        XCTAssertEqual(VolumeStub.attempts, 3, "時間がたったら、また行く")
        XCTAssertEqual(VolumeStub.onMainThread, 0)
    }

    /// /Volumes の下は、フォルダーが違っても同じボリューム
    func testFoldersOfOneVolumeAreConnectedOnce() throws {
        let server = "/Volumes/SakuraNone-\(UUID().uuidString)", paths = ["\(server)/a/1.txt", "\(server)/b/c/2.txt", "\(server)-2/3.txt"]
        let file = workDir.appendingPathComponent("volumes.plist")
        try PropertyListSerialization.data(fromPropertyList: Dictionary(uniqueKeysWithValues: paths.map { ($0, Data($0.utf8)) }), format: .binary, options: 0).write(to: file)
        let store = BookmarkStore(fileURL: file)
        VolumeStub.start(wait: 0.05)
        var answers: [Bool] = []
        for path in paths { store.connect(path: path) { answers.append($0) } }
        XCTAssertTrue(waitUntil(5) { answers == [false, false, false] })
        XCTAssertEqual(VolumeStub.attempts, 2)
    }

    // MARK: - 使う所

    /// 背景画像：描くときはつながない。裏でつないで、つながったら描き直す
    func testBackgroundImageIsConnectedInTheBackground() throws {
        let rep = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 4, pixelsHigh: 3, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                                 colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        let png = try XCTUnwrap(rep.representation(using: .png, properties: [:])), image = workDir.appendingPathComponent("server/bg.png"), bookmarks = BookmarkStore.settingFiles
        _ = try disconnected(["server/bg.png"], in: bookmarks)
        restore { bookmarks.prune { $0 != image.path } }
        let (_, view) = try open("image.txt", "text\n")
        VolumeStub.start(wait: 0.5) { _ in FileManager.default.createFile(atPath: image.path, contents: png) }
        let ticks = ticks {
            for _ in 0 ..< 5 { XCTAssertNil(EditorTextView.backgroundImage(image.path), "描くたびに聞く") }
            XCTAssertEqual(VolumeStub.onMainThread, 0)
            view.displayIfNeeded()
            view.invalidatedRects = []
            XCTAssertTrue(waitUntil(5) { view.invalidatedRects?.isEmpty == false || view.needsDisplay }, "つながったら描き直す")
        }
        XCTAssertGreaterThan(ticks, 3, "その間も動いている")
        XCTAssertEqual(EditorTextView.backgroundImage(image.path)?.size, NSSize(width: 4, height: 3))
        XCTAssertEqual([VolumeStub.attempts, VolumeStub.onMainThread], [1, 0])
    }

    /// 背景画像がつながらないサーバーにある：描くたびに行かない
    func testUnreachableBackgroundImage() throws {
        let path = try disconnected(["gone/bg.png"], in: BookmarkStore.settingFiles)[0]
        restore { BookmarkStore.settingFiles.prune { $0 != path } }
        VolumeStub.start(wait: 0.1)
        for _ in 0 ..< 10 {
            XCTAssertNil(EditorTextView.backgroundImage(path))
            spin(0.05)
            BookmarkStore.settingFiles.remember(try write("other.txt", "x\n"))	// 書签が増えると、読めなかったものを読み直す
        }
        XCTAssertEqual([VolumeStub.attempts, VolumeStub.onMainThread], [1, 0])
    }

    /// 補完の単語ファイル・キーワードヘルプの辞書：打つたび・マウスを止めるたびに読むので、つながないで、あるものだけを使う。つながったら、次から使える
    func testCompletionFilesAreConnectedInTheBackground() throws {
        let words = workDir.appendingPathComponent("server/words.txt"), bookmarks = BookmarkStore.settingFiles
        _ = try disconnected(["server/words.txt"], in: bookmarks)
        restore { bookmarks.prune { $0 != words.path } }
        let (_, view) = try open("words.cpp", "ab\n")
        setType(view, ["bUseHokanByFile": "0", "szHokanFile": words.path, "bUseHokanByKeyword": "0"])
        XCTAssertTrue(view.document.supportFilePaths.contains(words.path), "\(view.document.supportFilePaths)")
        VolumeStub.start(wait: 0.3) { _ in FileManager.default.createFile(atPath: words.path, contents: Data("abcdef\n".utf8)) }
        for _ in 0 ..< 5 { XCTAssertEqual(view.withSupportFileAccess { 1 }, 1) }
        XCTAssertEqual(VolumeStub.onMainThread, 0)
        XCTAssertTrue(waitUntil(5) { FileManager.default.fileExists(atPath: words.path) })
        spin(0.1)
        XCTAssertEqual(view.withSupportFileAccess { FileManager.default.fileExists(atPath: words.path) }, true)
        XCTAssertEqual([VolumeStub.attempts, VolumeStub.onMainThread], [1, 0])
    }

    /// body の間に、メインスレッドのタイマー（0.02 秒ごと）が何回動いたか。止まっていれば、最後に 1 回だけ。遅い機械では、ふつうより少ない
    private func ticks(_ body: () throws -> Void) rethrows -> Int {
        var count = 0
        let timer = Timer(timeInterval: 0.02, repeats: true) { _ in count += 1 }
        RunLoop.main.add(timer, forMode: .common)
        defer { timer.invalidate() }
        try body()
        return count
    }
}

/// 外れているネットワークのボリュームの代わり（BookmarkStore.resolveData）：ファイルがなければ、つなぎに行くと wait 秒かかって、mount が真を返せばつながる。
/// 裏のスレッドからも呼ばれる
enum VolumeStub {
    /// つなぎに行った回数・そのうちメインスレッドで待った回数
    static var attempts: Int { lock.withLock { counts.all } }
    static var onMainThread: Int { lock.withLock { counts.main } }
    private static var counts = (all: 0, main: 0)
    /// 今つなぎに行っている
    static var isConnecting: Bool { lock.withLock { connecting > 0 } }
    private static var connecting = 0
    private static let lock = NSLock()
    private static var real: ((Data, URL.BookmarkResolutionOptions) -> (url: URL, stale: Bool)?)?

    static func start(wait: TimeInterval = 0, mount: @escaping (_ path: String) -> Bool = { _ in false }) {
        if real == nil { real = BookmarkStore.resolveData }
        lock.withLock { counts = (0, 0) }
        BookmarkStore.resolveData = { data, options in
            // 書签に入っている元のパス（testFoldersOfOneVolumeAreConnectedOnce では、書签の代わりにパスそのもの）
            let path = URL.resourceValues(forKeys: [.pathKey], fromBookmarkData: data)?.path ?? String(decoding: data, as: UTF8.self)
            if !FileManager.default.fileExists(atPath: path) {
                guard !options.contains(.withoutMounting) else { return nil }
                lock.withLock {
                    counts.all += 1
                    if Thread.isMainThread { counts.main += 1 }
                    connecting += 1
                }
                defer { lock.withLock { connecting -= 1 } }
                Thread.sleep(forTimeInterval: wait)
                guard mount(path) else { return nil }
            }
            return (URL(fileURLWithPath: path), false)
        }
    }

    static func stop() {
        if let real { BookmarkStore.resolveData = real }
        real = nil
    }
}
