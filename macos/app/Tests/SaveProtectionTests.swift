// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge
import XCTest

/// 保存が途中で止まっても、元のファイルの中身をなくさない（1.0.2，卡死测试。SaveProtection）。
///
/// - 書けなかったとき：書ける大きさを制限して、本当の保存（SakuraDocument.writeSafely）を途中で失敗させる。
///   中身・更新日時・権限が保存の前に戻る、知らせる文、別のスレッドで書いている途中の失敗
/// - 空き容量がなくて書き直せないとき（クローンと入れ替える）、どうしても戻せないとき（写しを残して、次の保存・次の起動で使う）
/// - 保存の途中で App が終わったとき：次の起動で聞く三つの答え、聞かなくてよいもの、別の Sakura Note が保存しているもの、
///   「名前を付けて保存」で別のファイルに上書きしていたとき、「あとで決める」のあとで保存し直したとき、同じファイルの写しが二つあるとき
/// - クローンできないディスク、写しを取らないファイル、記録を付けられないとき
///
/// 起動のときに出る確認の窓口そのものは界面测试（HangFixUITests）で確かめる
final class SaveProtectionTests: XCTestCase {
    private var workDir: URL!
    private var savedFolder: URL!
    private var savedClone: ((String, String) -> Bool)!
    private var savedAttach: ((Data, Int32) -> Bool)!
    private var savedAsk: ((SaveProtection.Interrupted) -> SaveProtection.Answer)!
    private var savedChoose: ((URL) -> URL?)!
    private var savedLimit = 0
    private var savedDays = 0.0
    /// 起動のときに聞かれたもの
    private var items: [SaveProtection.Interrupted] = []
    private var asked: [String] { items.map(\.url.lastPathComponent) }

    /// 元の中身（60,000 バイト）と、保存する中身（160,000 バイト）
    private let old = String(repeating: "old line.\n", count: 6000)
    private let new = String(repeating: "new line.\n", count: 16000)

    override func setUpWithError() throws {
        _ = TestCore.home
        _ = NSApplication.shared
        workDir = TestCore.home.appendingPathComponent("save-protection-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: workDir, withIntermediateDirectories: true)
        savedFolder = SaveProtection.folder
        savedClone = SaveProtection.clone
        savedAttach = SaveProtection.attach
        savedAsk = SaveProtection.ask
        savedChoose = SaveProtection.chooseURL
        savedLimit = SaveProtection.copyLimit
        savedDays = SaveProtection.daysToKeep
        SaveProtection.folder = workDir.appendingPathComponent("copies")
        answer(.later)
        SaveProtection.chooseURL = { url in
            XCTFail("戻す場所を聞いた：\(url.path)")
            return nil
        }
        items = []
    }

    override func tearDown() {
        endApp()
        SaveProtection.folder = savedFolder
        SaveProtection.clone = savedClone
        SaveProtection.attach = savedAttach
        SaveProtection.ask = savedAsk
        SaveProtection.chooseURL = savedChoose
        SaveProtection.copyLimit = savedLimit
        SaveProtection.daysToKeep = savedDays
        EditorDocument.backgroundSaveAfterMs = 50
        try? FileManager.default.removeItem(at: workDir)
    }

    // MARK: - 補助

    /// 起動のときの確認に、いつもこう答える
    private func answer(_ answer: SaveProtection.Answer) {
        SaveProtection.ask = { [unowned self] in
            items.append($0)
            return answer
        }
    }

    private static let date = Date(timeIntervalSince1970: 1_700_000_000)

    private func file(_ name: String, _ text: String) throws -> URL {
        let url = workDir.appendingPathComponent(name)
        try Data(text.utf8).write(to: url)
        try FileManager.default.setAttributes([.modificationDate: Self.date, .posixPermissions: 0o640], ofItemAtPath: url.path)
        return url
    }

    /// 開いて、中身を text（なければ new）にする
    private func openAndEdit(_ url: URL, _ text: String? = nil) throws -> SakuraDocument {
        let document = try SakuraDocument(contentsOf: url, ofType: "public.plain-text")
        document.fileSafety.stop()
        XCTAssertEqual(document.editor.replace(EditorRange(from: EditorPosition(), to: document.editor.endPosition), with: text ?? new), .success)
        return document
    }

    private func save(_ document: SakuraDocument, to url: URL) throws {
        try document.writeSafely(to: url, ofType: "public.plain-text", for: .saveOperation)
    }

    /// bytes までしか書けない所で保存する。知らせる文（保存できたら XCTFail）
    private func failToSave(_ document: SakuraDocument, to url: URL, limit bytes: rlim_t, file: StaticString = #filePath, line: UInt = #line) -> String? {
        var message: String?
        limitingWrites(to: bytes) {
            do {
                try save(document, to: url)
                XCTFail("保存できた", file: file, line: line)
            } catch {
                message = (error as NSError).localizedRecoverySuggestion
            }
        }
        XCTAssertTrue(document.isDocumentEdited, "まだ保存できていない", file: file, line: line)
        return message
    }

    /// 書ける大きさを制限して、ディスクの空きがなくなったのと同じ状態にする（このプロセスだけ）
    private func limitingWrites(to bytes: rlim_t, _ body: () -> Void) {
        let handler = signal(SIGXFSZ, SIG_IGN)
        var limit = rlimit()
        getrlimit(RLIMIT_FSIZE, &limit)
        let saved = limit.rlim_cur
        limit.rlim_cur = bytes
        XCTAssertEqual(setrlimit(RLIMIT_FSIZE, &limit), 0)
        body()
        limit.rlim_cur = saved
        setrlimit(RLIMIT_FSIZE, &limit)
        signal(SIGXFSZ, handler)
    }

    private func text(_ url: URL) -> String? { try? String(contentsOf: url, encoding: .utf8) }

    /// 残っている写しの数
    private var copies: Int { (try? FileManager.default.contentsOfDirectory(atPath: SaveProtection.folder.path).count) ?? 0 }

    /// 中身・更新日時・権限が保存の前のまま
    private func assertRestored(_ url: URL, _ expected: String? = nil, file: StaticString = #filePath, line: UInt = #line) throws {
        XCTAssertTrue(text(url) == expected ?? old, "中身が戻っていない（\(text(url)?.count ?? -1) 字）", file: file, line: line)
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        XCTAssertEqual(attributes[.modificationDate] as? Date, Self.date, file: file, line: line)
        XCTAssertEqual(attributes[.posixPermissions] as? Int, 0o640, file: file, line: line)
    }

    /// 保存の途中で App が終わった：写しは残り、ファイルは半分だけ書かれている（body で変えられる）
    private func interrupt(_ url: URL, _ body: (URL) -> Void = { truncate($0.path, 30_000) }) throws {
        try autoreleasepool {
            let protection = try XCTUnwrap(SaveProtection.start(url, bookmark: try? url.bookmarkData()))
            withExtendedLifetime(protection) { body(url) }
        }	// ここで写しを閉じる（flock も外れる）
    }

    /// App が終わった：戻せなかったものの写しを閉じる
    private func endApp() { SaveProtection.damaged = [] }

    /// 保存に失敗して、元にも戻せない（写しは取れるが、書き直す空き容量がなく、入れ替えるクローンも作れない）
    private func damage(_ document: SakuraDocument, _ url: URL, line: UInt = #line) {
        var clones = 0
        SaveProtection.clone = { [savedClone] in
            clones += 1
            return clones == 1 && savedClone!($0, $1)
        }
        XCTAssertEqual(failToSave(document, to: url, limit: 50_000, line: line), SaveProtection.Outcome.damaged.message, line: line)
        SaveProtection.clone = savedClone
    }

    // MARK: - 書けなかったとき

    func testFailedSaveRestoresTheFile() throws {
        let url = try file("a.txt", old)
        let number = try FileManager.default.attributesOfItem(atPath: url.path)[.systemFileNumber] as? Int
        let document = try openAndEdit(url)
        XCTAssertEqual(failToSave(document, to: url, limit: 100_000), "ファイルは、保存を始める前の内容に戻しました。")
        try assertRestored(url)
        XCTAssertEqual(try FileManager.default.attributesOfItem(atPath: url.path)[.systemFileNumber] as? Int, number, "同じファイルのまま")
        XCTAssertEqual(copies, 0)
        // 書けるようになったら保存できる
        try save(document, to: url)
        XCTAssertTrue(text(url) == new)
        XCTAssertFalse(document.isDocumentEdited)
        XCTAssertEqual(copies, 0)
        SaveProtection.offerToRestore()
        XCTAssertEqual(asked, [])
    }

    /// 小さいファイルは、閉じるときに全部まとめて書かれる：そこで失敗しても気づく（前は保存できたことになっていた）
    func testFailureWhileClosingASmallFileIsNoticed() throws {
        let url = try file("small.txt", "abc\n")
        let document = try openAndEdit(url, "0123456789")
        XCTAssertEqual(failToSave(document, to: url, limit: 5), SaveProtection.Outcome.restored.message)
        try assertRestored(url, "abc\n")
    }

    /// 残りを別のスレッドで書いている途中の失敗
    func testFailureInTheBackgroundRestoresTheFile() throws {
        EditorDocument.backgroundSaveAfterMs = 0
        let url = try file("background.txt", old)
        let document = try openAndEdit(url)
        XCTAssertEqual(failToSave(document, to: url, limit: 100_000), SaveProtection.Outcome.restored.message)
        try assertRestored(url)
        XCTAssertEqual(copies, 0)
    }

    /// 空き容量がなくて元の中身を書き直せない：場所を取らないクローンと入れ替える
    func testFileIsReplacedWhenItCannotBeWrittenBack() throws {
        let url = try file("full.txt", old)
        let document = try openAndEdit(url)
        XCTAssertEqual(failToSave(document, to: url, limit: 50_000), SaveProtection.Outcome.restored.message)
        try assertRestored(url)
        XCTAssertEqual(copies, 0)
        // シンボリックリンクは、リンクのまま（先のファイルが入れ替わる）
        let link = workDir.appendingPathComponent("link.txt")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: url)
        XCTAssertEqual(failToSave(document, to: link, limit: 50_000), SaveProtection.Outcome.restored.message)
        XCTAssertEqual(try FileManager.default.destinationOfSymbolicLink(atPath: link.path), url.path)
        try assertRestored(url)
    }

    /// どうしても戻せない：写しを残して、次の保存が失敗したら（途中までの中身ではなく）元の中身に戻す。保存できたら消す
    func testDamagedFileIsRestoredByTheNextSave() throws {
        let url = try file("damaged.txt", old)
        let document = try openAndEdit(url)
        damage(document, url)
        XCTAssertNotNil(SaveProtection.Outcome.damaged.message)
        XCTAssertLessThan(text(url)?.count ?? 0, old.count)
        XCTAssertEqual(copies, 1)
        SaveProtection.offerToRestore()
        XCTAssertEqual(asked, [], "まだ持っている（別の Sakura Note を起動しても聞かない）")
        XCTAssertEqual(copies, 1)

        // もう一度保存して、また失敗：今度は書き直せる
        XCTAssertEqual(failToSave(document, to: url, limit: 100_000), SaveProtection.Outcome.restored.message)
        try assertRestored(url)
        XCTAssertEqual(copies, 0)

        // また戻せなかったあと、保存できた
        damage(document, url)
        XCTAssertEqual(copies, 1)
        try save(document, to: url)
        XCTAssertTrue(text(url) == new)
        XCTAssertEqual(copies, 0)
    }

    /// 戻せなかったあとに、ほかの App がファイルを書き換えた：次の保存は、その中身を守る。先の写しは残って、次の起動で聞く
    func testFileChangedByOthersAfterDamageIsProtectedAnew() throws {
        let url = try file("others.txt", old)
        let document = try openAndEdit(url)
        damage(document, url)
        let others = try file("others.txt", String(repeating: "others\n", count: 100))
        XCTAssertEqual(failToSave(document, to: others, limit: 100_000), SaveProtection.Outcome.restored.message)
        try assertRestored(url, String(repeating: "others\n", count: 100))
        XCTAssertEqual(copies, 1)
        endApp()
        SaveProtection.offerToRestore()
        XCTAssertEqual(asked, ["others.txt"])
    }

    /// 戻せなかったあとに、別のファイルへの保存も失敗した：先の写しを忘れない。そのファイルに保存できたら（閉じて開き直した文書からでも）、もう聞かない
    func testDamagedFilesAreRememberedSeparately() throws {
        let url = try file("damaged.txt", old), other = try file("other.txt", old)
        let document = try openAndEdit(url)
        damage(document, url)
        XCTAssertEqual(failToSave(document, to: other, limit: 100_000), SaveProtection.Outcome.restored.message)
        try assertRestored(other)
        XCTAssertEqual(copies, 1)
        damage(document, other)
        XCTAssertEqual(copies, 2)
        try save(try openAndEdit(url), to: url)
        XCTAssertTrue(text(url) == new)
        XCTAssertEqual(copies, 1, "保存できたファイルの写しだけ消す")
        endApp()
        answer(.restore)
        SaveProtection.offerToRestore()
        XCTAssertEqual(asked, ["other.txt"])
        try assertRestored(other)
        XCTAssertTrue(text(url) == new)
    }

    /// 書き始めていない（開けなかった等）：何も言わず、写しも残さない
    func testUntouchedFile() throws {
        let url = try file("untouched.txt", old)
        let protection = try XCTUnwrap(SaveProtection.start(url, bookmark: nil))
        XCTAssertEqual(copies, 1)
        XCTAssertEqual(protection.failed(), .untouched)
        XCTAssertNil(SaveProtection.Outcome.untouched.message)
        XCTAssertEqual(copies, 0)
        try assertRestored(url)
    }

    // MARK: - 保存の途中で App が終わったとき

    func testRestoringAfterTheAppEndedWhileSaving() throws {
        let url = try file("killed.txt", old)
        try interrupt(url)
        XCTAssertEqual(text(url)?.count, 30_000)
        answer(.restore)
        SaveProtection.offerToRestore()
        XCTAssertEqual(asked, ["killed.txt"])
        try assertRestored(url)
        XCTAssertEqual(copies, 0)
        SaveProtection.offerToRestore()
        XCTAssertEqual(asked, ["killed.txt"], "一度だけ聞く")
    }

    /// 「名前を付けて保存」で別のファイルに上書きしている途中で終わった：元に戻すのは、開いていたファイルではなく、上書きしていたファイル
    func testInterruptedSaveOverAnotherFile() throws {
        let url = try file("a.txt", "contents of A\n"), other = try file("b.txt", old)
        let document = try openAndEdit(url)
        // 写しを取ったところを、別のフォルダーに取っておく：そこで App が終わったのと同じ
        let ended = workDir.appendingPathComponent("ended")
        SaveProtection.afterCopying = { _ in
            do { try FileManager.default.copyItem(at: SaveProtection.folder, to: ended) } catch { XCTFail("\(error)") }
        }
        defer { SaveProtection.afterCopying = nil }
        try document.writeSafely(to: other, ofType: "public.plain-text", for: .saveAsOperation)
        XCTAssertEqual(copies, 0)
        truncate(other.path, 30_000)
        SaveProtection.folder = ended
        XCTAssertEqual(copies, 1)
        answer(.restore)
        SaveProtection.offerToRestore()
        XCTAssertEqual(asked, ["b.txt"])
        try assertRestored(other)
        try assertRestored(url, "contents of A\n")
        XCTAssertEqual(copies, 0)
    }

    func testOtherAnswers() throws {
        let url = try file("killed.txt", old)
        try interrupt(url)
        SaveProtection.offerToRestore()	// あとで決める
        SaveProtection.offerToRestore()
        XCTAssertEqual(asked, ["killed.txt", "killed.txt"], "次の起動でもまた聞く")
        XCTAssertEqual(text(url)?.count, 30_000)
        // 聞かれたあとに、途中までのファイルを開いて保存しても、元の中身は残っている。そのあとは、保存し直したと分かる聞き方をする
        try save(try openAndEdit(url), to: url)
        XCTAssertEqual(copies, 1)
        SaveProtection.offerToRestore()
        answer(.keepCurrent)
        SaveProtection.offerToRestore()
        XCTAssertEqual(items.map(\.isChangedSince), [false, false, true, true])
        XCTAssertTrue(text(url) == new)
        XCTAssertEqual(copies, 0)
    }

    /// 聞く窓口：return キー（初めのボタン）は、途中で止まったままなら戻す、そのあとで変わっていれば今のファイルのまま。Esc はどちらも「あとで決める」
    func testQuestion() throws {
        let url = try file("killed.txt", old)
        try interrupt(url)
        SaveProtection.offerToRestore()
        try save(try openAndEdit(url), to: url)
        SaveProtection.offerToRestore()
        let (first, firstAnswers) = SaveProtection.question(items[0]), (second, secondAnswers) = SaveProtection.question(items[1])
        XCTAssertEqual(firstAnswers, [.restore, .later, .keepCurrent])
        XCTAssertEqual(secondAnswers, [.keepCurrent, .later, .restore])
        for (alert, answers) in [(first, firstAnswers), (second, secondAnswers)] {
            XCTAssertEqual(alert.buttons.map(\.title), answers.map(\.title))
            XCTAssertEqual(alert.buttons.map(\.keyEquivalent), ["\r", "\u{1b}", ""])
            XCTAssertTrue(alert.messageText.contains("「killed.txt」"), alert.messageText)
            XCTAssertTrue(alert.informativeText.contains(workDir.lastPathComponent), alert.informativeText)
        }
        XCTAssertTrue(second.informativeText.hasPrefix("ファイルは、そのあとで変更されています。戻すと、今の内容はなくなります。"), second.informativeText)
    }

    /// 「あとで決める」のあと、途中までのファイルを開いて保存して、それも途中で終わった：新しいほうから聞く。どちらも戻せば、元の中身になる
    func testTwoCopiesOfTheSameFile() throws {
        let url = try file("twice.txt", old)
        try interrupt(url)
        SaveProtection.offerToRestore()
        try interrupt(url) { truncate($0.path, 10_000) }
        XCTAssertEqual(copies, 2)
        items = []
        answer(.restore)
        SaveProtection.offerToRestore()
        XCTAssertEqual(asked, ["twice.txt", "twice.txt"])
        XCTAssertGreaterThan(items[0].date, items[1].date)
        XCTAssertEqual(items.map(\.isChangedSince), [false, false])
        try assertRestored(url)
        XCTAssertEqual(copies, 0)
        // 先の答えで同じ中身になったものは、聞かずに消す
        try interrupt(url)
        try Data(old.utf8).write(to: url)
        try interrupt(url)
        items = []
        SaveProtection.offerToRestore()
        XCTAssertEqual(asked, ["twice.txt"])
        XCTAssertTrue(text(url) == old)
        XCTAssertEqual(copies, 0)
    }

    /// 書き始める前に終わった・もう自分で元に戻した：聞かないで写しを消す
    func testSameContentsAreNotAsked() throws {
        try interrupt(try file("same.txt", old)) { _ in }
        SaveProtection.offerToRestore()
        XCTAssertEqual(asked, [])
        XCTAssertEqual(copies, 0)
    }

    /// 写しと同じ中身か：違う所・大きさ・ないもの。ファイルが変わっていなければ、もう一度読まない
    func testComparingWithTheCopy() throws {
        let block = 4 << 20, size = block * 2 + 123	// 4 MB ずつ比べる
        let bytes = Data((0..<size).map { UInt8(truncatingIfNeeded: $0 &* 31 >> 3) })
        let copy = workDir.appendingPathComponent("copy"), file = workDir.appendingPathComponent("file")
        try bytes.write(to: copy)
        try bytes.write(to: file)
        func isSame() -> Bool { SaveProtection.isSame(copy.path, file.path) }
        XCTAssertTrue(isSame())
        for offset in [0, block - 1, block, size - 1] {
            var changed = bytes
            changed[offset] ^= 1
            try changed.write(to: file)
            XCTAssertFalse(isSame(), "\(offset) バイト目が違う")
        }
        try bytes.dropLast().write(to: file)
        XCTAssertFalse(isSame(), "短い")
        try FileManager.default.removeItem(at: file)
        XCTAssertFalse(isSame(), "ない")
        try FileManager.default.createDirectory(at: file, withIntermediateDirectories: false)
        XCTAssertFalse(isSame(), "フォルダー")
        try FileManager.default.removeItem(at: file)
        try bytes.write(to: file)
        XCTAssertTrue(isSame())

        // ファイルが変わっていなければ、もう読まない（前は一つ答えるたびに全部読み直して、起動に時間がかかった）：
        // 中身を変えて更新日時だけ元に戻すと、前の答えのまま。更新日時も変われば読み直す
        var before = stat()
        XCTAssertEqual(stat(file.path, &before), 0)
        let handle = try FileHandle(forWritingTo: file)
        try handle.write(contentsOf: Data([bytes[0] ^ 1]))
        try handle.close()
        func setTimes(_ seconds: Int) { XCTAssertEqual(utimensat(AT_FDCWD, file.path, [before.st_atimespec, timespec(tv_sec: before.st_mtimespec.tv_sec + seconds, tv_nsec: before.st_mtimespec.tv_nsec)], 0), 0) }
        setTimes(0)
        XCTAssertTrue(isSame())
        setTimes(1)
        XCTAssertFalse(isSame())
    }

    /// 別に起動している Sakura Note が保存している途中のものには触らない
    func testSaveInProgressIsLeftAlone() throws {
        let url = try file("saving.txt", old)
        let protection = try XCTUnwrap(SaveProtection.start(url, bookmark: nil))
        truncate(url.path, 100)
        SaveProtection.offerToRestore()
        XCTAssertEqual(asked, [])
        XCTAssertEqual(copies, 1)
        SaveProtection.saved(url, protection)
        XCTAssertEqual(copies, 0)
    }

    /// 終わったあとに移動・改名したファイル
    func testMovedFileIsRestoredWhereItIsNow() throws {
        let url = try file("before.txt", old)
        try interrupt(url)
        let moved = workDir.appendingPathComponent("after.txt")
        try FileManager.default.moveItem(at: url, to: moved)
        answer(.restore)
        SaveProtection.offerToRestore()
        XCTAssertEqual(asked, ["after.txt"])
        try assertRestored(moved)
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }

    /// ファイルがない・書けない：戻す場所を選んでもらう。やめたら写しは残る
    func testChoosingAnotherPlace() throws {
        let url = try file("gone.txt", old)
        try interrupt(url) { try? FileManager.default.removeItem(at: $0) }
        answer(.restore)
        SaveProtection.chooseURL = { _ in nil }
        SaveProtection.offerToRestore()
        XCTAssertEqual(asked, ["gone.txt"])
        XCTAssertEqual(copies, 1)
        let target = workDir.appendingPathComponent("chosen.txt")
        var places = [workDir.appendingPathComponent("no-folder/x.txt"), target]	// 書けない所を選んだら、もう一度聞く
        SaveProtection.chooseURL = { _ in places.removeFirst() }
        SaveProtection.offerToRestore()
        XCTAssertEqual(asked.count, 2)
        XCTAssertTrue(text(target) == old)
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
        XCTAssertEqual(copies, 0)
    }

    /// 外したディスクのファイル：つなぐまで聞かずに残しておく（30 日まで）
    func testFileOnADiskThatIsNotConnected() throws {
        let disk = workDir.appendingPathComponent("disk")
        try FileManager.default.createDirectory(at: disk, withIntermediateDirectories: true)
        let url = try file("disk/a.txt", old)
        try interrupt(url)
        let away = TestCore.home.appendingPathComponent("away-\(UUID().uuidString)")
        try FileManager.default.moveItem(at: disk, to: away)
        // 書签は移動した先を見つけるので、移動した先も見えないようにする
        try FileManager.default.removeItem(at: away)
        SaveProtection.offerToRestore()
        XCTAssertEqual(asked, [])
        XCTAssertEqual(copies, 1)
        SaveProtection.daysToKeep = -1
        SaveProtection.offerToRestore()
        XCTAssertEqual(asked, [])
        XCTAssertEqual(copies, 0)
    }

    /// 写しの中身を戻す所にも空き容量がない：クローンと入れ替える
    func testRestoringAtStartWithoutFreeSpace() throws {
        let url = try file("killed.txt", old)
        try interrupt(url)
        answer(.restore)
        limitingWrites(to: 10_000) { SaveProtection.offerToRestore() }
        try assertRestored(url)
        XCTAssertEqual(copies, 0)
    }

    // MARK: - 写しを取る・取らない

    /// クローンできないディスク（USB メモリ・ネットワークの上）：小さいファイルだけ、普通に写す
    func testDiskWithoutClones() throws {
        SaveProtection.clone = { _, _ in false }
        let url = try file("usb.txt", old)
        let document = try openAndEdit(url)
        XCTAssertEqual(failToSave(document, to: url, limit: 100_000), SaveProtection.Outcome.restored.message)
        try assertRestored(url)
        XCTAssertEqual(copies, 0)
        // 大きいファイルは写さない（読み直して保存を待たせない）：前と同じように書く
        SaveProtection.copyLimit = old.count - 1
        XCTAssertNil(SaveProtection.start(url, bookmark: nil))
        XCTAssertEqual(copies, 0)
        try save(document, to: url)
        XCTAssertTrue(text(url) == new)
        XCTAssertEqual(copies, 0)
    }

    func testFilesWithoutProtection() throws {
        XCTAssertNil(SaveProtection.start(workDir.appendingPathComponent("none.txt"), bookmark: nil), "新しいファイル")
        XCTAssertNil(SaveProtection.start(try file("empty.txt", ""), bookmark: nil), "空のファイル")
        XCTAssertNil(SaveProtection.start(workDir, bookmark: nil), "フォルダー")
        let locked = try file("locked.txt", old)
        try FileManager.default.setAttributes([.posixPermissions: 0o440], ofItemAtPath: locked.path)
        XCTAssertNil(SaveProtection.start(locked, bookmark: nil), "書けないファイル")
        XCTAssertEqual(copies, 0)
    }

    /// 写しに、ほかの人が読める権限を残さない
    func testCopyCanOnlyBeReadByTheUser() throws {
        let url = try file("private.txt", old)
        try FileManager.default.setAttributes([.posixPermissions: 0o666], ofItemAtPath: url.path)
        let protection = try XCTUnwrap(SaveProtection.start(url, bookmark: nil))
        let name = try XCTUnwrap(FileManager.default.contentsOfDirectory(atPath: SaveProtection.folder.path).first)
        let copy = SaveProtection.folder.appendingPathComponent(name)
        XCTAssertEqual(try FileManager.default.attributesOfItem(atPath: copy.path)[.posixPermissions] as? Int, 0o600)
        XCTAssertTrue(text(copy) == old)
        SaveProtection.saved(url, protection)
    }

    /// 写しに付ける記録（パスと書签）：空き容量がなくて付けられなければ、パスだけ。それも付けられなければ、写しは使わない
    func testRecordThatCannotBeAttached() throws {
        let url = try file("record.txt", old)
        SaveProtection.attach = { [savedAttach] in $0.count < 1000 && savedAttach!($0, $1) }
        try autoreleasepool {
            let protection = try XCTUnwrap(SaveProtection.start(url, bookmark: Data(count: 2000)))
            withExtendedLifetime(protection) { _ = truncate(url.path, 30_000) }
        }
        answer(.restore)
        SaveProtection.offerToRestore()
        XCTAssertEqual(asked, ["record.txt"])
        try assertRestored(url)
        SaveProtection.attach = { _, _ in false }
        XCTAssertNil(SaveProtection.start(url, bookmark: nil))
        XCTAssertEqual(copies, 0)
    }

    /// 記録のない写しは消す（付ける前に終わった：まだ書き始めていない）。記録が読めないだけのものは、聞けないが消さない
    func testCopyWithoutAReadableRecord() throws {
        let url = try file("record.txt", old)
        SaveProtection.attach = { _, file in fsetxattr(file, "jp.sakura-editor.save-protection", "?", 1, 0, 0) == 0 }
        try interrupt(url)
        try Data(old.utf8).write(to: SaveProtection.folder.appendingPathComponent("no-record"))
        XCTAssertEqual(copies, 2)
        SaveProtection.offerToRestore()
        XCTAssertEqual(asked, [])
        XCTAssertEqual(copies, 1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: SaveProtection.folder.appendingPathComponent("no-record").path))
    }
}
