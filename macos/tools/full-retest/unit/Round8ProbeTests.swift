// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge
import PDFKit
import XCTest

/// 第 8 次全面测试：不用真的鼠标键盘就能量的可疑点（S 编号是 run13/suspects.md 的）。
/// 平时不在 SakuraMacTests 里：run-full-retest.sh 编译时临时复制到 app/Tests，编完删掉。
/// 只记录（EXPLORE 行，和界面测试的 results.tsv 同样的列），不断言：好坏看记录判断。
final class Round8ProbeTests: XCTestCase {
    private var workDir: URL!
    private var documents: [SakuraDocument] = []
    private var savedStartDrag = EditorTextView.startDrag, savedOpen = (EditorTextView.openURL, EditorTextView.openFileWithApplication, EditorTextView.revealInFinder)
    private var grepper: BackgroundGrep?

    override func setUpWithError() throws {
        _ = TestCore.home
        _ = NSApplication.shared
        workDir = TestCore.home.appendingPathComponent("probe8-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: workDir, withIntermediateDirectories: true)
        savedStartDrag = EditorTextView.startDrag
        // 使っている人のブラウザー・Finder を開かない（でたらめなダブルクリックが本文の URL に当たると、Chrome にタブが開いてしまう）
        savedOpen = (EditorTextView.openURL, EditorTextView.openFileWithApplication, EditorTextView.revealInFinder)
        EditorTextView.openURL = { _ in true }; EditorTextView.openFileWithApplication = { _, _ in }; EditorTextView.revealInFinder = { _ in }
        if ProcessInfo.processInfo.environment["PROBE8_GREP"] != nil, name.contains("Random") { grepper = try BackgroundGrep(self) }
    }

    override func tearDown() {
        grepper?.stop(); grepper = nil
        EditorTextView.startDrag = savedStartDrag
        (EditorTextView.openURL, EditorTextView.openFileWithApplication, EditorTextView.revealInFinder) = savedOpen
        for document in documents {
            if let window = document.windowControllers.first?.window, let sheet = window.attachedSheet { window.endSheet(sheet) }
            document.close()
        }
        documents = []
        try? FileManager.default.removeItem(at: workDir)
    }

    // MARK: 工具

    /// PROBE8_GREP=1：随机操作（testS…_Random…）的同时，另一个窗口里一直在 Grep。
    /// 检索在别的线程做，编辑在主线程做，两边都用核心库：会不会打架（线程检查版・内存检查版用）
    private final class BackgroundGrep {
        private unowned let test: Round8ProbeTests
        private let folder: URL
        private var document: SakuraDocument?, stopped = false, runs = 0, hits = 0

        init(_ test: Round8ProbeTests) throws {
            self.test = test; folder = test.workDir.appendingPathComponent("grep-src"); GrepRunner.showsRunningPanel = false
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let line = "abc def word 漢字かな ｱｲｳ ＡＢＣ１２ http://example.invalid/a?b (a)[1] \r\n", encodings: [String.Encoding] = [.utf8, .shiftJIS, .japaneseEUC, .iso2022JP, .utf16LittleEndian, .utf8]
            for i in 0..<300 {
                let text = (0..<(20 + i * 7 % 400)).map { "\($0) " + line }.joined(), e = encodings[i % encodings.count]
                try ((e == .utf16LittleEndian ? Data([0xFF, 0xFE]) : Data()) + (text.data(using: e) ?? Data(text.utf8))).write(to: folder.appendingPathComponent("s\(i).\(["txt", "cpp", "html", "js"][i % 4])"))
            }
            next()
        }

        private func next() {
            guard !stopped else { return }
            document?.updateChangeCount(.changeCleared); document?.close(); document = nil
            guard let url = try? test.write("grep-out.txt", ""), let new = try? SakuraDocument(contentsOf: url, ofType: "public.plain-text") else { return }
            new.makeWindowControllers(); new.showWindows(); document = new
            guard let view = new.editorWindowController?.textView else { return }
            let o = GrepOptions(); o.key = ["abc", "(a)|(あ)", "\\w+", "漢", "[^a]b", "word"].randomElement()!; o.files = "*.*"; o.folders = folder.path; o.subFolder = true; o.header = true; o.charSet = EditorEncoding(99)
            o.regularExpression = Bool.random(); o.matchCase = Bool.random(); o.wholeWord = !o.regularExpression && Bool.random(); o.outputStyle = Int.random(in: 1...3); o.outputLineType = Int.random(in: 0...2)
            let runner = GrepRunner(view: view, options: o, sources: [])
            runner.onFinish = { [weak self] result in self?.runs += 1; self?.hits += result.hitCount; DispatchQueue.main.async { self?.next() } }
            runner.start()
        }

        func stop() {
            stopped = true; GrepRunner.running.forEach { $0.cancel() }
            let end = Date().addingTimeInterval(20); while !GrepRunner.running.isEmpty, Date() < end { RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.02)) }
            document?.updateChangeCount(.changeCleared); document?.close(); document = nil
            print("后台的 Grep：\(runs) 次，找到 \(hits) 处\(GrepRunner.running.isEmpty ? "" : "，没有停下来")")
        }
    }

    private func rec(_ item: String, _ expected: String, _ actual: String, _ ok: Bool?) {
        func flat(_ s: String) -> String { s.replacingOccurrences(of: "\t", with: "\\t").replacingOccurrences(of: "\n", with: "\\n") }
        let row = ["unit8", item, flat(expected), flat(actual), ok == nil ? "?" : (ok! ? "OK" : "NG"), ""].joined(separator: "\t")
        print("EXPLORE\t" + row)
        if ok == false { Self.ngCount += 1 }
    }
    /// NG の行の数（host.sh の unit が、終わったときの戻り値に使う）
    static var ngCount = 0

    private func write(_ name: String, _ text: String) throws -> URL {
        let url = workDir.appendingPathComponent(name)
        try Data(text.utf8).write(to: url)
        return url
    }

    private func open(_ url: URL) throws -> (SakuraDocument, EditorTextView) {
        let document = try SakuraDocument(contentsOf: url, ofType: "public.plain-text")
        NSDocumentController.shared.addDocument(document)
        document.makeWindowControllers()
        documents.append(document)
        document.showWindows()
        spin(0.2)
        return (document, try XCTUnwrap(document.editorWindowController?.textView))
    }

    private func spin(_ seconds: TimeInterval) {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end { RunLoop.main.run(mode: .default, before: min(end, Date().addingTimeInterval(0.02))) }
    }

    private func seconds(_ body: () -> Void) -> Double {
        let t0 = CFAbsoluteTimeGetCurrent()
        body()
        return CFAbsoluteTimeGetCurrent() - t0
    }

    private func f(_ value: Double) -> String { String(format: "%.3f", value) }

    /// 这个进程现在占的内存（活动监视器的「内存」）
    private func footprint() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let rc = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
        }
        return rc == KERN_SUCCESS ? Double(info.phys_footprint) / 1_048_576 : -1
    }

    private func mouse(_ type: NSEvent.EventType, _ view: NSView, _ point: NSPoint, clicks: Int, flags: NSEvent.ModifierFlags = []) -> NSEvent {
        NSEvent.mouseEvent(with: type, location: view.convert(point, to: nil), modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
                           windowNumber: view.window?.windowNumber ?? 0, context: nil, eventNumber: 0, clickCount: clicks, pressure: 1)!
    }

    private func pos(_ line: Int, _ column: Int) -> EditorPosition { EditorPosition(line: line, column: column) }
    private func selected(_ view: EditorTextView) -> String { view.selection.map { view.document.text(in: $0) } ?? "（没有选择）" }

    // MARK: S105 多次点击

    /// 选中单词后，第 3〜6 次点落在选中的地方；带 ⇧・⌥ 的双击；行号上连点
    func testS105_MultiClicks() throws {
        let (_, view) = try open(write("clicks.txt", "alpha bravo charlie delta\nsecond line here\nthird\n"))
        var drags = 0
        EditorTextView.startDrag = { _, _, _ in drags += 1 }
        let inWord = NSPoint(x: view.textOriginX + view.charWidth * 8.4, y: view.lineTop(0) + view.lineHeight / 2)
        func click(_ point: NSPoint, _ n: Int, _ flags: NSEvent.ModifierFlags = []) -> String {
            view.mouseDown(with: mouse(.leftMouseDown, view, point, clicks: n, flags: flags))
            view.mouseUp(with: mouse(.leftMouseUp, view, point, clicks: n, flags: flags))
            return selected(view)
        }
        var log: [String] = []
        for n in 1...9 { log.append("第\(n)次=\(click(inWord, n))") }
        let good = log[1].hasSuffix("=bravo") && log[2].contains("alpha bravo charlie delta") && log[3].contains("third") && log[5].hasSuffix("=bravo")
        rec("S105 同一个地方连点 9 次", "1 光标、2 单词、3 整行、4 全部，5 又从光标开始；不当成拖放", log.joined(separator: " / ") + " 拖放=\(drags)", good && drags == 0)
        for (name, flags) in [("⇧", NSEvent.ModifierFlags.shift), ("⌥", .option), ("⌘", .command), ("⇧⌥", [.shift, .option])] {
            view.clearSelection()
            let one = click(inWord, 1, flags), two = click(inWord, 2, flags), three = click(inWord, 3, flags)
            rec("S105 \(name)＋连点", "记录：原版按「マウス」的键位表（⇧・Ctrl・Alt 各自的命令）", "1=\(one) 2=\(two) 3=\(three) 矩形=\(view.isBoxSelection) 拖放=\(drags)", nil)
        }
        let gutter = NSPoint(x: max(2, view.textOriginX / 3), y: view.lineTop(1) + view.lineHeight / 2)
        log = []
        for n in 1...5 { log.append("第\(n)次=\(click(gutter, n))") }
        rec("S105 行号上连点 5 次", "每次都是选中那一行", log.joined(separator: " / "), log.allSatisfy { $0.contains("second line here") })
        // 选中后在选中的地方按下、稍微动一下再放：拖放开始
        view.setSelection(from: pos(0, 6), to: pos(0, 11))
        drags = 0
        view.mouseDown(with: mouse(.leftMouseDown, view, inWord, clicks: 1))
        view.mouseDragged(with: mouse(.leftMouseDragged, view, NSPoint(x: inWord.x + 6, y: inWord.y), clicks: 1))
        view.mouseUp(with: mouse(.leftMouseUp, view, inWord, clicks: 1))
        rec("S105 对照：选中的地方按住拖动", "拖放 1 次", "拖放=\(drags)", drags == 1)
    }

    // MARK: S110 拖放的图

    /// 全选后开始拖动：拖放图的大小、要的时间和内存。只量到 2000 行（再多要好几 GB，会影响这台 Mac），往上按比例算
    func testS110_DragImage() throws {
        for n in [100, 500, 1000, 2000] {
            let (document, view) = try open(write("drag\(n).txt", (1...n).map { "line \($0) alpha bravo charlie delta echo" }.joined(separator: "\n") + "\n"))
            var kept: NSDraggingItem?
            EditorTextView.startDrag = { _, item, _ in kept = item }
            view.setSelection(from: pos(0, 0), to: pos(n, 0))
            let point = NSPoint(x: view.textOriginX + view.charWidth * 6, y: view.visibleRect.minY + view.lineHeight * 2.5)
            view.mouseDown(with: mouse(.leftMouseDown, view, point, clicks: 1))
            let before = footprint()
            let t = seconds { view.mouseDragged(with: mouse(.leftMouseDragged, view, NSPoint(x: point.x + 8, y: point.y), clicks: 1)) }
            let after = footprint(), size = kept?.draggingFrame.size ?? .zero
            rec("S110 全选 \(n) 行后开始拖动", "只画看得见的范围（内存不随行数增加）",
                "拖放图=\(Int(size.width))×\(Int(size.height)) 点，画面高=\(Int(view.visibleRect.height)) 点，\(f(t)) 秒，内存 +\(Int(after - before)) MB",
                kept == nil ? nil : size.height <= view.visibleRect.height * 1.5 + 100)
            view.mouseUp(with: mouse(.leftMouseUp, view, point, clicks: 1))
            kept = nil
            document.close()
            documents.removeAll { $0 === document }
            spin(0.3)
        }
    }

    // MARK: S120 ブックマーク一覧

    /// 书签很多时，一覧打开、按标题排序的时间
    func testS120_BookmarkList() throws {
        for n in [1_000, 10_000, 100_000] {
            let (document, view) = try open(write("bm\(n).txt", (1...n).map { "item \($0) text" }.joined(separator: "\n") + "\n"))
            document.editor.toggleBookmarks(from: 0, to: n - 1)
            let open = seconds { view.bookmarkView(nil); view.outlinePanel?.window?.displayIfNeeded() }
            guard let panel = view.outlinePanel else { rec("S120 书签 \(n) 个", "一覧出来", "没有面板", nil); continue }
            spin(0.2)
            var sorts: [String] = []
            for column in panel.listView.tableColumns.prefix(3) {
                sorts.append(f(seconds { panel.listView.delegate?.tableView?(panel.listView, didClick: column); panel.window?.displayIfNeeded() }))
            }
            rec("S120 书签 \(n) 个的一覧", "1 秒以内", "\(panel.result.rows.count) 行，打开 \(f(open)) 秒，点标题排序 \(sorts) 秒", open < 1 && sorts.allSatisfy { (Double($0) ?? 9) < 1 })
            panel.close()
            document.close()
            documents.removeAll { $0 === document }
        }
    }

    // MARK: S123 ファイルツリー

    /// 一个文件夹里文件很多时
    func testS123_FileTree() throws {
        for n in [1_000, 5_000, 20_000, 50_000] {
            let root = FileTreeNode(kind: .group, label: "root", path: "", item: nil)
            let nodes = (0..<n).map { FileTreeNode(kind: .grepFile, label: "f\($0)", path: "/f\($0)", item: nil) }
            let t = seconds { for node in nodes { root.add(node) } }
            rec("S123 一个文件夹 \(n) 个文件（FileTreeNode.add）", "1 秒以内", "\(f(t)) 秒", t < 1)
        }
    }

    // MARK: S108 閉じて開く

    /// 「開く」面板开着时原来的窗口被关掉，再选文件
    func testS108_CloseAndOpenAfterClose() throws {
        let (document, _) = try open(write("first.txt", "first"))
        let second = try write("second.txt", "second")
        let confirmed = document.editor.changeCount
        document.close()
        documents.removeAll { $0 === document }
        spin(0.3)
        // 这里没有文档的种类，真的打开会失败、弹出错误的对话框（会一直停在那里）：只记录要在新窗口打开的文件
        let saved = SequentialOpener.open
        var opened: [URL] = []
        SequentialOpener.open = { urls, completion in opened += urls; completion() }
        defer { SequentialOpener.open = saved }
        document.closeAndOpenChosen([second], confirmed: confirmed)
        spin(0.5)
        rec("S108 面板开着时原窗口关掉、再选文件", "second.txt 在新窗口打开", "在新窗口打开=\(opened.map(\.lastPathComponent)) 旧文档的内容=\(document.editor.text)",
            opened == [second] && document.editor.text == "first")
    }

    // MARK: S112 保存して閉じる

    /// Grep 进行中按「保存して閉じる」
    func testS112_SaveAndCloseWhileGrep() throws {
        let (document, view) = try open(write("grep.txt", "text"))
        document.grepRunner = GrepRunner(view: view, options: GrepOptions(), sources: [])
        var messages: [String] = []
        let saved = EditorTextView.messageHandler
        EditorTextView.messageHandler = { messages.append($0 ?? "") }
        defer { EditorTextView.messageHandler = saved }
        let window = document.windowControllers.first?.window
        document.saveAndClose(nil)
        spin(0.5)
        let open = window?.isVisible == true
        rec("S112 Grep 进行中的「保存して閉じる」", "和「閉じる」一样不关，提示「Grepの処理中です。」", "窗口还在=\(open) 提示=\(messages) 表单=\(window?.attachedSheet != nil)", open)
        document.grepRunner = nil
    }

    // MARK: S131 日期格式

    func testS131_DateFormatG() throws {
        var parts = DateComponents()
        (parts.year, parts.month, parts.day, parts.hour) = (2026, 12, 24, 13)
        let date = try XCTUnwrap(Calendar(identifier: .gregorian).date(from: parts))
        var log: [String] = []
        for format in ["ggyy'年'M'月'd'日'", "gg", "g yyyy/M/d", "ggy", "yyyy/MM/dd(ddd)", "dddd", "MMMM", "MMM", "d", "dd", "yy", "y", "yyyyy"] {
            log.append("\(format) → \(WindowsDateFormat.date(date, type: 1, format: format))")
        }
        rec("S131 日期格式", "gg＝年号。ggyy 不应该是「令和26」（令和 8 年 / 西暦 26）", log.joined(separator: "；"), !log[0].contains("令和26"))
        log = []
        for format in ["HH:mm:ss", "tthh'時'mm'分'", "h:m:s tt", "t h", "H"] { log.append("\(format) → \(WindowsDateFormat.time(date, type: 1, format: format))") }
        rec("时刻格式", "记录", log.joined(separator: "；"), nil)
        rec("日期・时刻的标准格式", "记录", "\(WindowsDateFormat.date(date, type: 0, format: "")) \(WindowsDateFormat.time(date, type: 0, format: ""))", nil)
    }

    // MARK: S149 分割後の下のペインの先頭の行

    /// 上下・左右・縦横に分割した直後、窓口の高さを変えた後、分割を解除した後：各ペインの表示の先頭が行の先頭か（半端だと先頭の行が欠ける）
    func testS149_SplitScrollAligned() throws {
        func off(_ view: EditorTextView) -> String {
            let y = view.visibleRect.minY, r = (y / view.lineHeight).rounded(), d = y - r * view.lineHeight
            return "先頭=\(Int(r))行\(abs(d) < 0.1 ? "" : String(format: " ずれ %.2f 点", d))"
        }
        for lines in [5, 12, 13, 14, 20, 40, 200] {
            let url = try write("s149-\(lines).txt", (1...lines).map { "line \($0)" }.joined(separator: "\n") + "\n")
            for (code, name) in [(EditorTextView.splitVCode, "上下"), (EditorTextView.splitHCode, "左右"), (EditorTextView.splitVHCode, "縦横")] {
                for caret in [0, min(lines - 1, 7), lines - 1] {
                    let (document, view) = try open(url)
                    let controller = try XCTUnwrap(document.editorWindowController), window = try XCTUnwrap(controller.window)
                    view.setCaret(pos(caret, 0)); view.scrollCaretToVisible(); spin(0.05)
                    let before = off(view); controller.toggleSplit(code); spin(0.1)
                    let split = controller.panes.filter { !($0.enclosingScrollView?.isHidden ?? true) }.map(off)
                    var frame = window.frame; frame.size.height -= 53; window.setFrame(frame, display: true); spin(0.1)
                    let resized = controller.panes.filter { !($0.enclosingScrollView?.isHidden ?? true) }.map(off)
                    controller.toggleSplit(code); spin(0.1); let back = controller.panes.filter { !($0.enclosingScrollView?.isHidden ?? true) }.map(off)
                    let bad = (split + resized + back).contains { $0.contains("ずれ") }
                    if bad || (lines == 200 && caret == 0) { rec("S149 \(lines) 行・光标 \(caret + 1) 行・\(name)に分割", "每个窗格的第一行都是完整的", "分割前=\(before) 分割後=\(split) 窗口变矮后=\(resized) 解除後=\(back)", !bad) }
                    document.close(); documents.removeAll { $0 === document }
                }
            }
        }
        rec("S149", "只列出有偏的", "完", nil)
    }

    // MARK: S152 拡大した後のルーラーの位置

    /// ピンチの途中・指を離した後・窓口の大きさを変えた後・100 % に戻した後：ルーラーの上に隙間がないか。
    /// 短いファイル（本文が窓口より低い）と長いファイル、短い行と長い行
    func testS152_RulerPlaceWhileZoomed() throws {
        let row = "abcdefghij ", saved = ["bSplitterWndVScroll", "bSplitterWndHScroll"].map { ($0, EditorCore.commonSetting(section: "Common", key: $0) ?? "") }
        defer { for (k, v) in saved { _ = EditorCore.setCommonSetting(v, section: "Common", key: k) } }
        // 198 % でちょうど窓口に収まるくらいの行数の前後（はみ出すかどうかでスクロールバーが出入りする）
        let (probe, first) = try open(write("s152-0.txt", "x\n")), paneHeight = first.enclosingScrollView?.bounds.height ?? 500, fit = Int(paneHeight / (first.lineHeight * 1.98))
        probe.close(); documents.removeAll { $0 === probe }
        rec("S152 窗格高 \(Int(paneHeight)) 点，198 % 时能放 \(fit) 行", "记录", "行高 \(first.lineHeight)", nil)
        for style in [NSScroller.Style.overlay, .legacy] {
            for (lines, width) in [(1, 6), (fit - 4, 6), (fit - 3, 6), (fit - 2, 6), (fit - 1, 6), (fit, 6), (fit + 1, 6), (fit * 2, 6), (300, 6), (fit - 2, 2), (fit - 2, 40), (300, 2), (300, 40)] {
                do {
                    let url = try write("s152-\(lines)-\(width).txt", (1...lines).map { "\($0) " + String(repeating: row, count: width) }.joined(separator: "\n") + "\n")
                    let (document, view) = try open(url)
                    let controller = try XCTUnwrap(document.editorWindowController), window = try XCTUnwrap(controller.window)
                    let scroll = try XCTUnwrap(view.enclosingScrollView as? EditorPaneScrollView), ruler = try XCTUnwrap(scroll.rulerView)
                    scroll.scrollerStyle = style; spin(0.1)
                    func gap() -> CGFloat { scroll.isFlipped ? ruler.frame.minY : scroll.bounds.height - ruler.frame.maxY }
                    func off() -> CGFloat { (scroll.isFlipped ? scroll.contentView.frame.minY : scroll.bounds.height - scroll.contentView.frame.maxY) - ruler.frame.height }
                    var log: [String] = [], bad = false
                    func note(_ n: String) { let g = gap(), o = off(); if abs(g) > 0.01 || abs(o) > 0.01 { bad = true; log.append(String(format: "%@：隙間 %.1f 本文のずれ %.1f 点", n, g, o)) } }
                    let at = scroll.convert(NSPoint(x: scroll.bounds.width * 0.4, y: scroll.bounds.midY), to: nil)
                    note("開いた直後")
                    controller.pinch(in: view, by: 0, phase: .began, at: at)
                    for i in 0..<16 { controller.pinch(in: view, by: 0.05, phase: .changed, at: at); spin(0.02); if i == 8 { note("途中 \(Int(controller.pinchZoom.zoom * 100)) %") } }
                    note("離す前 \(Int(controller.pinchZoom.zoom * 100)) %"); controller.pinch(in: view, by: 0, phase: .ended, at: at); spin(0.2); note("離した後")
                    view.setCaret(pos(0, 0)); view.scrollCaretToVisible(); spin(0.1); note("先頭へ")
                    var f = window.frame; f.size.height -= 40; window.setFrame(f, display: true); spin(0.1); note("窓口を縮めた後")
                    f.size.height += 40; window.setFrame(f, display: true); spin(0.1); note("窓口を戻した後")
                    controller.pinch(in: view, by: 0, phase: .began, at: at); for _ in 0..<60 { controller.pinch(in: view, by: -0.05, phase: .changed, at: at) }
                    controller.pinch(in: view, by: 0, phase: .ended, at: at); spin(0.2); note("100 % に戻した後")
                    if bad || (lines == 300 && width == 6) { rec("S152 \(lines) 行・1 行 \(width * 11) 字・スクロールバー \(style == .overlay ? "重ねる" : "常に表示")", "标尺一直在最上面，正文紧接着标尺", bad ? log.joined(separator: "；") : "一直没有缝", !bad) }
                    document.close(); documents.removeAll { $0 === document }
                }
            }
        }
        rec("S152", "只列出有问题的", "完", nil)
    }

    // MARK: S153・S154 macOS の標準のキー

    /// StandardKeyBinding.dict（macOS の文字入力の標準のキー）の選択子を、同じ文・同じ位置から NSTextView と EditorTextView に送って比べる
    func testS154_StandardKeys() throws {
        let dict = try XCTUnwrap(NSDictionary(contentsOfFile: "/System/Library/Frameworks/AppKit.framework/Resources/StandardKeyBinding.dict") as? [String: Any])
        let special: [Character: String] = ["\u{F700}": "↑", "\u{F701}": "↓", "\u{F702}": "←", "\u{F703}": "→", "\u{F728}": "⌦", "\u{F729}": "Home", "\u{F72B}": "End",
                                            "\u{F72C}": "PageUp", "\u{F72D}": "PageDown", "\r": "Return", "\n": "LF", "\u{3}": "Enter", "\t": "Tab", "\u{19}": "BackTab",
                                            "\u{7F}": "⌫", "\u{8}": "BS", "\u{1B}": "Esc"]
        let modifiers: [Character: String] = ["@": "⌘", "~": "⌥", "^": "⌃", "$": "⇧", "#": "数字键盘 "]
        func label(_ key: String) -> String {
            var rest = Array(key), out = ""
            while rest.count > 1, let m = modifiers[rest[0]] { out += m; rest.removeFirst() }
            return out + rest.map { special[$0] ?? String($0).uppercased() }.joined()
        }
        let body = (1...200).map { "row\($0) alpha bravo charlie delta echo" }.joined(separator: "\n") + "\n"
        let line = 99, column = 14, offset = body.components(separatedBy: "\n")[0..<line].reduce(0) { $0 + $1.utf16.count + 1 } + column
        /// 文の違い（変わった行だけ）・キャレット・選択・スクロール
        func state(_ text: String, _ caret: Int, _ selected: String, _ scrolled: CGFloat) -> String {
            let before = body.components(separatedBy: "\n"), after = text.components(separatedBy: "\n")
            var head = 0; while head < min(before.count, after.count), before[head] == after[head] { head += 1 }
            var tail = 0; while tail < min(before.count, after.count) - head, before[before.count - 1 - tail] == after[after.count - 1 - tail] { tail += 1 }
            let upTo = (text as NSString).substring(to: min(caret, (text as NSString).length)).components(separatedBy: "\n")
            return "\(text == body ? "文不变" : "文→「\(after[head..<(after.count - tail)].joined(separator: "⏎"))」") 光标=\(upTo.count) 行 \(upTo.last!.utf16.count + 1) 桁"
                + (selected.isEmpty ? "" : " 选择「\(selected.count > 60 ? "\(selected.count) 字" : selected.replacingOccurrences(of: "\n", with: "⏎"))」") + (abs(scrolled) < 1 ? "" : scrolled > 0 ? " 画面往下" : " 画面往上")
        }
        let window = NSWindow(contentRect: NSRect(x: 100, y: 100, width: 700, height: 400), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let scroll = NSTextView.scrollableTextView(); window.contentView = scroll; window.orderFront(nil)
        let native = try XCTUnwrap(scroll.documentView as? NSTextView); native.isRichText = false; native.allowsUndo = true
        defer { window.close() }
        let url = try write("s154.txt", body)
        var same = 0, dead: [String] = []
        for (key, value) in dict.sorted(by: { label($0.key) < label($1.key) }) {
            let selectors = (value as? [String]) ?? (value as? String).map { [$0] } ?? []
            let skipped = ["WritingDirection", "noop:", "KeyView", "InputSystem", "InputKeyboard", "InputScript", "complete:", "cancelOperation:", "yank:", "setMark:", "ContextMenu", "quickLook"]
            if selectors.isEmpty || selectors.contains(where: { s in skipped.contains { s.contains($0) } }) { continue }
            native.string = body; native.setSelectedRange(NSRange(location: offset, length: 0)); native.scrollRangeToVisible(native.selectedRange()); spin(0.01)
            let y0 = scroll.contentView.bounds.minY; for s in selectors { native.doCommand(by: Selector(s)) }; spin(0.35)
            let range = native.selectedRange(), chosen = (native.string as NSString).substring(with: range)
            let mac = state(native.string, range.location, chosen, scroll.contentView.bounds.minY - y0)
            let (document, view) = try open(url); view.setCaret(pos(line, column)); view.scrollCaretToVisible(); spin(0.02)
            let r0 = view.visibleRect.minY; for s in selectors { view.doCommand(by: Selector(s)) }; spin(0.02)
            let text = view.document.text, start = view.selection?.from ?? view.caret
            let caret = text.components(separatedBy: "\n")[0..<min(start.line, text.components(separatedBy: "\n").count - 1)].reduce(0) { $0 + $1.utf16.count + 1 } + start.column
            let ours = state(text, caret, view.selection.map { view.document.text(in: $0) } ?? "", view.visibleRect.minY - r0)
            let still = text == body && view.caret.line == line && view.caret.column == column && view.selection == nil && abs(view.visibleRect.minY - r0) < 1
            if ours == mac { same += 1 } else { rec("S154 \(label(key))（\(selectors.joined(separator: "+"))）", "macOS 的标准编辑画面：\(mac)", still ? "没有反应" : ours, still ? false : nil) }
            if still && ours != mac { dead.append(label(key)) }
            document.close(); documents.removeAll { $0 === document }
        }
        rec("S154 合计", "没有「没有反应」的键", "一样 \(same) 个；没有反应 \(dead.count) 个：\(dead.joined(separator: "、"))", dead.isEmpty)
    }

    // MARK: S155 画面の位置と選択

    /// キャレットから離れた所を見ているとき・選択があるときに、設定の変更や再描画で画面の位置と選択が変わらないか
    /// （原版：再描画は RedrawAll だけ、設定の変更は SavePhysPosOfAllView・RestorePhysPosOfAllView で保つ）
    func testS155_ViewKeepsPlace() throws {
        let url = try write("s155.txt", (1...300).map { "row\($0) alpha bravo charlie delta echo foxtrot golf" }.joined(separator: "\n") + "\n")
        let ops: [(String, (EditorTextView) -> Void)] = [
            ("ウィンドウ > 再描画", { $0.redrawCommand(nil) }),
            ("共通設定の OK", { _ in NotificationCenter.default.post(name: EditorTextView.commonSettingsDidChangeNotification, object: nil) }),
            ("タイプ別設定の OK", { _ in NotificationCenter.default.post(name: TypeSettingsWindowController.didChangeNotification, object: nil, userInfo: ["index": -1]) }),
            ("タイプ別設定一覧の OK", { _ in NotificationCenter.default.post(name: TypeSettingsWindowController.listDidChangeNotification, object: nil) }),
            ("フォント設定", { _ in NotificationCenter.default.post(name: EditorTextView.fontDidChangeNotification, object: nil) }),
            ("フォントサイズ拡大", { CommandTable.perform(31122, from: $0) }),
            ("フォントサイズ縮小", { CommandTable.perform(31123, from: $0) }),
        ]
        for (name, run) in ops {
            for selecting in [false, true] {
                let (document, view) = try open(url)
                view.setCaret(pos(2, 0)); if selecting { view.doCommand(by: #selector(NSResponder.moveDownAndModifySelection(_:))); view.doCommand(by: #selector(NSResponder.moveDownAndModifySelection(_:))) }
                view.scrollRow(toTop: 150); spin(0.05)
                let top = view.topVisibleRow, chosen = selected(view); run(view); spin(0.1)
                rec("S155 \(name)\(selecting ? "（有选择）" : "")", "画面的位置和选择都不变", "画面开头 \(top + 1) 行→\(view.topVisibleRow + 1) 行，选择 \(chosen == selected(view) ? "不变" : "\(chosen.count) 字→\(selected(view).count) 字「\(selected(view).prefix(20))」")",
                    top == view.topVisibleRow && chosen == selected(view))
                document.close(); documents.removeAll { $0 === document }
            }
        }
    }

    // MARK: S157 窗格の外でマウスを止めたとき

    /// 選択のドラッグで窗格の外へ出て、そのまま動かさない：原版はタイマー（CEditView::OnTimer → OnMOUSEMOVE）でスクロールし続ける
    func testS157_HoldOutside() throws {
        let url = try write("s157.txt", (1...300).map { "row\($0) alpha bravo charlie delta echo foxtrot golf" }.joined(separator: "\n") + "\n")
        // 作ったマウスのイベントなので、本物のボタンは押されていない（App は押されている間だけスクロールを続ける）
        let saved = EditorTextView.isMouseButtonDown
        EditorTextView.isMouseButtonDown = { true }
        defer { EditorTextView.isMouseButtonDown = saved }
        for (name, dy) in [("下", CGFloat(30)), ("上", CGFloat(-30))] {
            let (document, view) = try open(url)
            view.setCaret(pos(150, 0)); view.scrollRow(toTop: 140); spin(0.05)
            let r = view.visibleRect, inside = NSPoint(x: 200, y: r.midY), outside = NSPoint(x: 200, y: dy > 0 ? r.maxY + dy : r.minY + dy)
            view.mouseDown(with: mouse(.leftMouseDown, view, inside, clicks: 1))
            let away = mouse(.leftMouseDragged, view, outside, clicks: 1)
            let t0 = view.topVisibleRow; view.mouseDragged(with: away); let t1 = view.topVisibleRow, n1 = selected(view).components(separatedBy: "\n").count
            spin(1.5); let t2 = view.topVisibleRow, n2 = selected(view).components(separatedBy: "\n").count
            for _ in 0..<10 { view.mouseDragged(with: away) }; let t3 = view.topVisibleRow
            view.mouseUp(with: mouse(.leftMouseUp, view, outside, clicks: 1))
            rec("S157 拖选到窗格\(name)边外面，停住 1.5 秒", "继续滚动，选中的行越来越多", "开头行 按下时=\(t0 + 1)，拖出去=\(t1 + 1)，停 1.5 秒后=\(t2 + 1)（选了 \(n1)→\(n2) 行），再动 10 下=\(t3 + 1)", t2 != t1)
            document.close(); documents.removeAll { $0 === document }
        }
    }

    // MARK: S159・S160 クリックの細かい動き

    /// Ctrl＋クリック（Mac では ⌘）＝単語の選択（CEditView_Mouse.cpp:330）、2 ドットまでの動きはドラッグにしない（同 1093）、
    /// 矩形選択のあとの Shift＋クリックは普通の選択に戻る（同 290）
    func testS159_ClickDetails() throws {
        let (_, view) = try open(try write("s159.txt", (1...30).map { "row\($0) alpha bravo charlie delta echo" }.joined(separator: "\n") + "\n"))
        view.setCaret(pos(0, 0)); spin(0.05)
        func point(_ row: Int, _ x: CGFloat) -> NSPoint { NSPoint(x: view.textOriginX + view.charWidth * x, y: view.lineTop(row) + view.lineHeight / 2) }
        func drag(_ from: NSPoint, _ to: [NSPoint], _ flags: NSEvent.ModifierFlags = []) -> String {
            view.mouseDown(with: mouse(.leftMouseDown, view, from, clicks: 1, flags: flags))
            for p in to { view.mouseDragged(with: mouse(.leftMouseDragged, view, p, clicks: 1, flags: flags)) }
            view.mouseUp(with: mouse(.leftMouseUp, view, to.last ?? from, clicks: 1, flags: flags))
            return selected(view)
        }
        func clear() { view.setCaret(pos(0, 0)); view.clearSelection(); spin(0.02) }
        // row1 alpha bravo charlie … : alpha=5-9, bravo=11-15
        clear(); var r = drag(point(0, 7.2), [], .command); rec("S159 ⌘＋单击单词的中间", "选中 alpha（原版 Ctrl＋クリック）", r, r == "alpha")
        clear(); r = drag(point(0, 7.2), [point(0, 13.2)], .command); rec("S159 ⌘＋拖到下一个单词", "按单词扩大：alpha bravo", r, r == "alpha bravo")
        clear(); r = drag(point(0, 7.45), [NSPoint(x: point(0, 7.45).x + 1, y: point(0, 7.45).y)]); rec("S160 按下以后只滑了 1 点", "不算拖动，不选中（原版：2 ドットまでは動かしていない扱い）", r, r == "（没有选择）")
        clear(); r = drag(point(0, 7.45), [NSPoint(x: point(0, 7.45).x + 2, y: point(0, 7.45).y)]); rec("S160 按下以后只滑了 2 点", "不选中", r, r == "（没有选择）")
        // S162：最後の行に改行がない文書で、行の下の何もない所（原版 GetAdjustCursorPos：EOF にする）
        do {
            let (_, v) = try open(try write("s162.txt", "first line alpha\nlast line without newline"))
            v.setCaret(pos(0, 0)); spin(0.05)
            func at(_ row: Int, _ x: CGFloat) -> NSPoint { NSPoint(x: v.textOriginX + v.charWidth * x, y: v.lineTop(row) + v.lineHeight / 2) }
            v.mouseDown(with: mouse(.leftMouseDown, v, at(6, 3), clicks: 1)); v.mouseUp(with: mouse(.leftMouseUp, v, at(6, 3), clicks: 1))
            rec("S162 单击最后一行下面的空白处（文件最后没有换行）", "光标到文件的最后（2 行 25 桁の次）", "\(v.caret.line + 1) 行 \(v.caret.column + 1) 桁", v.caret.line == 1 && v.caret.column == 25)
            v.setCaret(pos(0, 0)); v.clearSelection()
            v.mouseDown(with: mouse(.leftMouseDown, v, at(0, 6), clicks: 1)); v.mouseDragged(with: mouse(.leftMouseDragged, v, at(6, 3), clicks: 1)); v.mouseUp(with: mouse(.leftMouseUp, v, at(6, 3), clicks: 1))
            rec("S162 从第 1 行中间拖选到最后一行下面", "选到文件的最后", selected(v), selected(v).hasSuffix("newline"))
        }
        clear(); r = drag(point(0, 7.2), [point(2, 12.2)], .option); let box = view.isBoxSelection; let s = drag(point(3, 10.2), [], .shift); rec("矩形選択のあとの Shift＋クリック", "矩形を解除して、キャレットからクリックした所まで普通の選択", "矩形=\(box)（\(r)）→ 矩形=\(view.isBoxSelection)（\(s)）", nil)
        spin(0.6)
    }

    // MARK: S163・S164 変換中・選択中にファイルが読み直されたとき

    /// 長い文書の下のほうで何かしている途中に、短くなったファイルを読み直す（未編集で再ロードと同じ SakuraDocument.reopen）。
    /// 落ちたら、最後の「開始」の行がその操作
    private func reloaded(_ name: String, want: String, prepare: (EditorTextView, EditorWindowController) -> Void, after: (EditorTextView, EditorWindowController) -> Void) throws {
        let url = try write("s163-\(UUID().uuidString.prefix(6)).txt", (1...300).map { "row\($0) alpha bravo charlie" }.joined(separator: "\n") + "\n")
        let (document, view) = try open(url)
        let controller = try XCTUnwrap(document.editorWindowController)
        view.setCaret(pos(290, 8)); view.scrollCaretToVisible(); spin(0.05)
        rec("\(name)：開始", "（落ちたらこの行が最後になる）", "", nil)
        prepare(view, controller); spin(0.05)
        try Data("one\ntwo".utf8).write(to: url)
        document.reopen(encoding: document.editor.encoding, confirm: false); spin(0.1)
        after(view, controller); spin(0.1)
        view.displayIfNeeded(); view.window?.displayIfNeeded()
        let c = view.caret, inside = c.line < max(1, document.editor.lineCount) && c.column <= document.editor.lineLength(at: c.line)
        rec(name, "不闪退，正文=\(want)，光标在文件里", "正文=\(view.document.text.prefix(60)) 光标=\(c.line + 1),\(c.column + 1) 选择=\(selected(view).prefix(30))", view.document.text == want && inside)
        document.close(); documents.removeAll { $0 === document }
    }

    func testS163_ReloadWhileBusy() throws {
        let none = NSRange(location: NSNotFound, length: 0)
        func key(_ v: EditorTextView, _ s: String) { v.doCommand(by: NSSelectorFromString(s)) }
        try reloaded("S163 输入法转换中重新读入，再确定", want: "one\ntwo日本語", prepare: { v, _ in v.setMarkedText("にほんご", selectedRange: NSRange(location: 4, length: 0), replacementRange: none) }, after: { v, _ in v.insertText("日本語", replacementRange: none) })
        try reloaded("S163 有选择时重新读入，再删除", want: "one\ntw", prepare: { v, _ in for _ in 0..<4 { key(v, "moveUpAndModifySelection:") } }, after: { v, _ in key(v, "deleteBackward:") })
        try reloaded("S163 分割窗口时重新读入，两个窗格各打一个字", want: "one\ntwoxx", prepare: { _, c in c.toggleSplit(EditorTextView.splitVCode) }, after: { _, c in for p in c.panes where !(p.enclosingScrollView?.isHidden ?? true) { p.insertText("x", replacementRange: none); key(p, "moveUp:"); key(p, "moveDown:") } })
        try reloaded("S163 重新读入后「検索開始位置へ戻る」", want: "one\ntwo", prepare: { v, _ in v.searchState.startPosition = v.caret }, after: { v, _ in v.jumpToSearchStart(nil) })
        try reloaded("S163 重新读入后「移動履歴: 前へ・次へ」", want: "one\ntwoy", prepare: { v, _ in v.addCurrentLineToHistory(); v.setCaret(self.pos(250, 3)); v.addCurrentLineToHistory() }, after: { v, _ in v.jumpHistoryPrev(nil); v.jumpHistoryPrev(nil); v.jumpHistoryNext(nil); v.insertText("y", replacementRange: none) })
        try reloaded("S163 编辑过再重新读入，再撤销・重做", want: "one\ntwo", prepare: { v, _ in v.insertText("zzz", replacementRange: none); key(v, "insertNewline:") }, after: { v, _ in v.undoCommand(nil); v.undoCommand(nil); v.redoCommand(nil) })
        try reloaded("S163 矩形选择时重新读入，再打字", want: "one\ntwoq", prepare: { v, _ in
            v.mouseDown(with: self.mouse(.leftMouseDown, v, NSPoint(x: v.textOriginX + 20, y: v.lineTop(285) + 2), clicks: 1, flags: .option)); v.mouseDragged(with: self.mouse(.leftMouseDragged, v, NSPoint(x: v.textOriginX + 90, y: v.lineTop(292) + 2), clicks: 1, flags: .option)); v.mouseUp(with: self.mouse(.leftMouseUp, v, NSPoint(x: v.textOriginX + 90, y: v.lineTop(292) + 2), clicks: 1, flags: .option))
        }, after: { v, _ in _ = self.selected(v); v.insertText("q", replacementRange: none) })
    }

    /// ボタンを押したまま（単語・行・普通の選択、矩形、文字のドラッグの手前）
    func testS164_ReloadWhileSelecting() throws {
        func p(_ v: EditorTextView, _ row: Int, _ x: CGFloat) -> NSPoint { NSPoint(x: v.textOriginX + v.charWidth * x, y: v.lineTop(row) + 2) }
        for (n, clicks, flags) in [("普通", 1, NSEvent.ModifierFlags()), ("矩形", 1, .option), ("双击选单词", 2, []), ("三击选行", 3, [])] {
            try reloaded("S164 \(n)：按着鼠标时重新读入，继续拖", want: "one\ntwo", prepare: { v, _ in
                for c in 1...clicks { v.mouseDown(with: self.mouse(.leftMouseDown, v, p(v, 290, 10), clicks: c, flags: flags)); if c < clicks { v.mouseUp(with: self.mouse(.leftMouseUp, v, p(v, 290, 10), clicks: c, flags: flags)) } }
                v.mouseDragged(with: self.mouse(.leftMouseDragged, v, p(v, 292, 14), clicks: clicks, flags: flags))
            }, after: { v, _ in
                for (r, x) in [(0, 2.0), (1, 1.0), (5, 3.0), (0, 0.0)] as [(Int, CGFloat)] { v.mouseDragged(with: self.mouse(.leftMouseDragged, v, p(v, r, x), clicks: clicks, flags: flags)); v.displayIfNeeded(); _ = self.selected(v) }
                v.mouseUp(with: self.mouse(.leftMouseUp, v, p(v, 0, 0), clicks: clicks, flags: flags))
            })
        }
    }

    // MARK: S165 いろいろ使ってから閉じた窓のメモリ（ManyWindowsTests は打字と分割だけ）

    func testS165_ReleasedAfterUse() throws {
        let none = NSRange(location: NSNotFound, length: 0)
        let uses: [(String, (EditorTextView, SakuraDocument) -> Void)] = [
            ("什么都不做", { _, _ in }),
            ("检索对话框", { v, _ in CommandTable.perform(30901, from: v) }),
            ("置換对话框", { v, _ in CommandTable.perform(30904, from: v) }),
            ("行番号ジャンプ", { v, _ in CommandTable.perform(30920, from: v) }),
            ("アウトライン", { v, _ in CommandTable.perform(30930, from: v) }),
            ("ファイルツリー", { v, _ in CommandTable.perform(30990, from: v) }),
            ("ブックマーク一覧", { v, _ in CommandTable.perform(30974, from: v) }),
            ("印刷プレビュー（开着就关）", { v, _ in CommandTable.perform(30151, from: v) }),
            ("印刷プレビュー（关掉以后）", { v, _ in CommandTable.perform(30151, from: v); self.spin(0.2); CommandTable.perform(30151, from: v) }),
            ("入力補完", { v, _ in v.setCaret(self.pos(1, 2)); CommandTable.perform(31430, from: v) }),
            ("インクリメンタルサーチ", { v, _ in CommandTable.perform(30981, from: v); v.insertText("al", replacementRange: none) }),
            ("オートスクロール", { v, _ in CommandTable.perform(30384, from: v) }),
            ("縦横に分割", { v, _ in CommandTable.perform(31312, from: v) }),
            ("変換中の文字", { v, _ in v.setMarkedText("にほん", selectedRange: NSRange(location: 3, length: 0), replacementRange: none) }),
            ("拡大", { v, _ in v.enclosingScrollView?.setMagnification(2, centeredAt: NSPoint(x: v.visibleRect.midX, y: v.visibleRect.midY)) }),
            ("ミニマップ", { v, _ in CommandTable.perform(31104, from: v); self.spin(0.2); CommandTable.perform(31104, from: v) }),
            ("タブバー", { v, _ in CommandTable.perform(31103, from: v); self.spin(0.2); CommandTable.perform(31103, from: v) }),
        ]
        for (name, use) in uses {
            let url = try write("s165-\(UUID().uuidString.prefix(6)).txt", (1...200).map { "row\($0) alpha bravo charlie" }.joined(separator: "\n") + "\n")
            weak var weakDocument: SakuraDocument?, weakController: EditorWindowController?, weakWindow: NSWindow?, weakView: EditorTextView?, weakEditor: AnyObject?
            var opened = false
            try autoreleasepool {
                let (document, view) = try open(url)
                weakDocument = document; weakController = document.editorWindowController; weakWindow = view.window; weakView = view; weakEditor = document.editor
                use(view, document); spin(0.3)
                opened = true
                if let sheet = view.window?.attachedSheet { view.window?.endSheet(sheet) }
                document.updateChangeCount(.changeCleared); document.close(); documents.removeAll { $0 === document }
            }
            for _ in 0..<30 where weakDocument != nil || weakView != nil || weakWindow != nil || weakController != nil || weakEditor != nil { autoreleasepool { spin(0.05) } }
            let left = [("文档", weakDocument != nil), ("窗口控制器", weakController != nil), ("窗口", weakWindow != nil), ("编辑画面", weakView != nil), ("核心库的文档", weakEditor != nil)].filter(\.1).map(\.0)
            rec("S165 用过「\(name)」再关窗口", "全部释放", left.isEmpty ? "全部释放" : "没有释放：" + left.joined(separator: "・"), opened && left.isEmpty)
        }
        for window in NSApp.windows where window.isVisible { rec("S165 最后还开着的窗口", "没有", "\(type(of: window)) \(window.title)", nil) }
    }

    // MARK: S168 トラックパッドで「マウスホイールでウィンドウ切替」

    func testS168_TabsByTrackpad() throws {
        let objects = (0..<10).map { _ in NSObject() }
        let tabs = objects.enumerated().map { TabBarView.Tab(id: ObjectIdentifier($1), title: "t\($0)", toolTip: "", path: "") }
        func run(_ deltas: [Int32], pixel: Bool) -> [Int] {
            var settings = TabBarView.Settings(); settings.wheelSwitch = true
            let bar = TabBarView(settings: settings); var chosen: [Int] = []
            bar.setTabs(tabs, selected: tabs[0].id)
            bar.onSelect = { id in chosen.append(tabs.firstIndex { $0.id == id } ?? -1); bar.setTabs(tabs, selected: id) }
            for d in deltas {
                guard let cg = CGEvent(scrollWheelEvent2Source: nil, units: pixel ? .pixel : .line, wheelCount: 1, wheel1: d, wheel2: 0, wheel3: 0) else { continue }
                if pixel { cg.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1) }
                if let event = NSEvent(cgEvent: cg) { bar.scrollWheel(with: event) }
            }
            return chosen
        }
        let mouse = run([-1], pixel: false); rec("S168 滚轮转一格", "换 1 个标签", "换了 \(mouse.count) 次：\(mouse)", mouse.count == 1)
        // 二本指でさっと 55 点（3 行くらい）動かしたときの並び：動かしている間 8 回＋慣性 12 回
        let swipe = run([-1, -2, -4, -7, -9, -8, -6, -3, -8, -7, -6, -5, -4, -3, -3, -2, -2, -1, -1, -1], pixel: true)
        rec("S168 触控板上轻轻一划（20 个事件）", "换 1〜几个标签", "换了 \(swipe.count) 次：\(swipe)", (1...5).contains(swipe.count))
    }

    // MARK: S188 でたらめなマクロ

    private struct Rand: RandomNumberGenerator {
        var s: UInt64
        mutating func next() -> UInt64 { s &+= 0x9E37_79B9_7F4A_7C15; var z = s; z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9; z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB; return z ^ (z >> 31) }
    }

    /// 名前:引数。i 数、s 文字、k 検索の文字、o 検索のフラグ、c 文字コード、e 文字コードセット、f 比べるファイル、z 0〜2。
    /// ダイアログ・ほかの App・ファイルの書き込み・窓口を閉じる・メニューを出す命令は入れない。もう分かっている問題に当たるもの
    /// （並べ替えの S177、コード変換でできる壊れた文字の S173、F12 の S184、アウトラインの S170）も入れない
    private static let macros8: [(String, String)] = """
        Char:c CharIme:c CtrlCode:c Undo Redo Delete DeleteBack WordDeleteToStart WordDeleteToEnd WordCut WordDelete LineCutToStart LineCutToEnd LineDeleteToStart LineDeleteToEnd CutLine DeleteLine
        DuplicateLine IndentTab UnindentTab IndentSpace UnindentSpace LTrim RTrim Merge Up Down Left Right Up2 Down2 WordLeft WordRight GoLineTop:i GoLineEnd:i HalfPageUp:i HalfPageDown:i PageUp:i PageDown:i
        1PageUp:i 1PageDown:i GoFileTop GoFileEnd CurLineCenter CurLineTop CurLineBottom MoveHistPrev MoveHistNext MoveHistSet F_WndScrollDown F_WndScrollUp GoNextParagraph GoPrevParagraph GoModifyLineNext
        GoModifyLinePrev MoveCursor:iii MoveCursorLayout:iii WheelUp:i WheelDown:i WheelLeft:i WheelRight:i WheelPageUp:i WheelPageDown:i WheelPageLeft:i WheelPageRight:i SelectWord SelectAll SelectLine:i
        BeginSelect Up_Sel Down_Sel Left_Sel Right_Sel Up2_Sel Down2_Sel WordLeft_Sel WordRight_Sel GoLineTop_Sel:i GoLineEnd_Sel:i HalfPageUp_Sel:i HalfPageDown_Sel:i PageUp_Sel:i PageDown_Sel:i
        GoFileTop_Sel GoFileEnd_Sel GoNextParagraph_Sel GoPrevParagraph_Sel GoModifyLineNext_Sel GoModifyLinePrev_Sel BeginBoxSelect Up_BoxSel:i Down_BoxSel:i Left_BoxSel:i Right_BoxSel:i Up2_BoxSel:i
        Down2_BoxSel:i WordLeft_BoxSel:i WordRight_BoxSel:i GoLogicalLineTop_BoxSel:ii GoLineTop_BoxSel:ii GoLineEnd_BoxSel:ii HalfPageUp_BoxSel:ii HalfPageDown_BoxSel:ii PageUp_BoxSel:ii PageDown_BoxSel:ii
        GoFileTop_BoxSel:i GoFileEnd_BoxSel:i Cut Copy Paste:i CopyAddCRLF CopyCRLF PasteBox:i InsBoxText:s InsText:s InsText:s InsText:s AddTail:s CopyLines CopyLinesAsPassage CopyLinesWithLineNumber
        CopyColorHtml CopyColorHtmlWithLineNumber CopyPath CopyDirPath CopyFilename CopyTag CopyKeyBindList InsertDate InsertTime ToLower ToUpper ToHankaku ToHankata ToZenEi ToHanEi ToZenKata ToZenHira
        HanKataToZenKata HanKataToZenHira TABToSPACE SPACEToTAB SearchNext:ko SearchPrev:ko Replace:kso ReplaceAll:kso SearchClearMark SearchStartPos Jump:ii Diff:fi DiffNext DiffPrev DiffReset BracketPair
        BookmarkSet BookmarkNext BookmarkPrev BookmarkReset BookmarkPattern:ko FuncListNext FuncListPrev ChgmodINS ChgCharSet:ei ChgmodEOL:i CancelMode ShowToolbar ShowFunckey ShowTab ShowStatusbar
        ShowMiniMap ChangeType:i SetFontSize:iii WrapWindowWidth SetMsgQuoteStr:s TextWrapMethod:i SelectCountMode:i SplitWinV SplitWinH SplitWinVH MaximizeV MaximizeH ReDraw Complete ToggleKeyHelpSearch:i
        StatusMsg:s CommitUndoBuffer AddRefUndoBuffer SetUndoBuffer AppendUndoBufferCursor ClipboardEmpty SetViewTop:i SetViewLeft:i GetFilename GetSaveFilename GetSelectedString:i ExpandParameter:s
        GetLineStr:i GetLineCount:i ChangeTabWidth:i IsTextSelected GetSelectLineFrom GetSelectColmFrom GetSelectColumnFrom GetSelectLineTo GetSelectColmTo GetSelectColumnTo IsInsMode GetCharCode
        GetLineCode IsPossibleUndo IsPossibleRedo ChangeWrapColm:i ChangeWrapColumn:i IsCurTypeExt:s IsSameTypeExt:ss InputBox:ssi MessageBox:si CompareVersion:ss Sleep:z GetClipboard:i SetClipboard:is
        LayoutToLogicLineNum:i LogicToLayoutLineNum:ii LineColumnToIndex:ii LineIndexToColumn:ii GetCookie:ss GetCookieDefault:sss SetCookie:sss DeleteCookie:ss GetCookieNames:s SetDrawSwitch:i
        GetDrawSwitch IsShownStatus GetStrWidth:si GetStrLayoutLength:si GetDefaultCharLength IsIncludeClipboardFormat:s GetClipboardByFormat:sii SetClipboardByFormat:ssii GetLineAttribute:ii
        IsTextSelectingLock GetViewLines GetViewColumns GetViewTop ChangeInsertSpace:i
        """.split(whereSeparator: \.isWhitespace).map { let p = $0.split(separator: ":"); return (String(p[0]), p.count > 1 ? String(p[1]) : "") }

    /// ダイアログ・共用のクリップボード・本物のドラッグを使わない準備。limit 秒で終わらなければ（固まったら）最後の操作を書いてプロセスを終わる
    private final class Quiet {
        var current = "", modals: [String: String] = [:]
        private let savedIme = EditorTextView.selectImeTarget
        private let saved = (EditorTextView.defaultPasteboard, EditorTextView.messageHandler, MacroHost.showError, MacroHost.messageBox, MacroHost.inputBox, JSMacroRunner.popup, EditorTextView.startDrag)
        private var watcher: Timer?, finished = false

        /// 出てきた窓口に書いてある文字（何の警告かを記録する）
        private static func words(_ view: NSView?) -> String {
            guard let view else { return "" }
            return ([(view as? NSTextField)?.stringValue ?? (view as? NSTextView)?.string ?? (view as? NSButton)?.title ?? ""] + view.subviews.map(words)).filter { !$0.isEmpty }.joined(separator: "｜")
        }

        init(_ item: String, limit: Double) {
            EditorTextView.defaultPasteboard = NSPasteboard(name: NSPasteboard.Name("jp.sakura-editor.probe8.\(UUID().uuidString)"))
            EditorTextView.selectImeTarget = { _ in }	// 「起動時のIME」で本物の入力ソースを切り替えない
            EditorTextView.messageHandler = { _ in }; MacroHost.showError = { _, _ in }; MacroHost.messageBox = { _, _ in 1 }; MacroHost.inputBox = { _, text, _ in text }
            JSMacroRunner.popup = { _, _, _, _ in 1 }; EditorTextView.startDrag = { _, _, _ in }
            let timer = Timer(timeInterval: 0.3, repeats: true) { [unowned self] _ in
                if let window = NSApp.modalWindow { modals["対話框 \(type(of: window)) \(window.title)"] = current; NSApp.abortModal() }
                for window in NSApp.windows { if let sheet = window.attachedSheet { modals["シート \(type(of: sheet)) \(sheet.title) \(Self.words(sheet.contentView))"] = current; window.endSheet(sheet, returnCode: .cancel) } }
            }
            for mode in [RunLoop.Mode.default, .modalPanel, .eventTracking] { RunLoop.main.add(timer, forMode: mode) }
            watcher = timer
            DispatchQueue.global().asyncAfter(deadline: .now() + limit) { if !self.finished { print("EXPLORE\tunit8\t\(item)\t没有卡住\t\(Int(limit)) 秒没有结束：\(self.current)\tNG\t"); fflush(stdout); _exit(9) } }
        }

        func end() {
            finished = true; watcher?.invalidate(); EditorTextView.resetFont(); EditorTextView.selectImeTarget = savedIme
            (EditorTextView.defaultPasteboard, EditorTextView.messageHandler, MacroHost.showError, MacroHost.messageBox, MacroHost.inputBox, JSMacroRunner.popup, EditorTextView.startDrag) = saved
        }
    }

    /// マクロの命令をでたらめな順番・引数で 90 秒動かす：落ちないか、固まらないか、カーソルと選択が文書の中か、取り消し・やり直しで元に戻るか。
    /// 落ちたときは最後のマクロが <一時フォルダー>/probe8-macro.js に残る（1 行目に種）
    func testS188_RandomMacros() throws {
        let quiet = Quiet("S188 随机宏", limit: 240)
        defer { quiet.end() }
        let log = FileManager.default.temporaryDirectory.appendingPathComponent("probe8-macro.js")
        print("S188 最後のマクロ：\(log.path)")
        let ints = [0, 0, 1, 1, 2, 3, 4, 5, 7, 8, 10, 12, 15, 16, 40, 80, 100, 256, 1000, 10240, 65535, 65536, 2147483647, -1, -2, -100, -2147483648, 99999999999]
        let texts = ["", "a", "b c", "あ", "漢字かな", "😀", "𠮷野家", "\r\n", "\n", "\r", "\t", " ", "　", "abc def", "ｱｲｳｶﾞ", "ＡＢＣ１２", "e\u{301}", "ア\u{FE0F}", "{ (a[1]) }", "\"q\" 'x' /* c */ // d", "x\r\ny\r\nz", "あい\r\n\r\nう",
                     "0x1F 12.5", "http://example.invalid/a?b", "$F $C $(x) ${w", "%d%s\\", "\u{0}", "\u{1}\u{1F}\u{7F}", "\u{2028}", String(repeating: "あa", count: 60), String(repeating: "word ", count: 80), String(repeating: "\r\n", count: 30), "123", "1.2.3", "txt", "CF_UNICODETEXT"]
        let keys = ["a", "あ", "c d", "^", "$", ".", ".*", "\\r\\n", "\\s+", "(a)|(あ)", "[^a]", "(", "\\", "x*", "(?i)A", "漢", "😀", "\\w+", "a{2,3}", "\\t", "abc def", "(?<=a).", "\\b"]
        func literal(_ s: String) -> String { "'" + s.utf16.map { $0 >= 32 && $0 < 127 && $0 != 39 && $0 != 92 ? String(UnicodeScalar(UInt8($0))) : String(format: "\\u%04X", $0) }.joined() + "'" }
        let start = Date(), first = UInt64(ProcessInfo.processInfo.environment["PROBE8_SEED"] ?? "") ?? 1
        var seed = first, count = 0, calls = 0, unopened = 0, bad: [String] = [], slow: [String] = []
        while Date().timeIntervalSince(start) < 90 {
            try autoreleasepool {
                var r = Rand(s: seed)
                let original = (0..<Int.random(in: 0...40, using: &r)).map { _ in texts.filter { $0.count < 40 }.randomElement(using: &r)! + (Int.random(in: 0..<3, using: &r) == 0 ? "" : "\r\n") }.joined()
                let url = try write("m\(seed).\(["txt", "cpp", "html", "js", "py"].randomElement(using: &r)!)", original), other = try write("other.txt", String(original.dropFirst(5)) + "x\r\n")
                guard let (document, view) = try? open(url), let controller = document.editorWindowController else { unopened += 1; seed += 1; return }
                let text0 = document.editor.text
                for _ in 0..<Int.random(in: 1...6, using: &r) {
                    var lines: [String] = []
                    for _ in 0..<Int.random(in: 1...25, using: &r) {
                        let (name, kinds) = Self.macros8.randomElement(using: &r)!
                        let args = kinds.map { (k: Character) -> String in
                            switch k {
                            case "s": return literal(texts.randomElement(using: &r)!)
                            case "k": return literal(keys.randomElement(using: &r)!)
                            case "o": return String([0, 1, 2, 4, 4, 4, 6, 5, 8, 0x20, 0x24, 0x84, 0x80, 0x104, 0x204, 0x404, 0x1004, 0x100, 0x200].randomElement(using: &r)!)
                            case "c": return String([0, 9, 10, 13, 32, 65, 0x3042, 0x1F600, 0x10FFFF, 0x110000, -1, 2147483647].randomElement(using: &r)!)
                            case "e": return String([0, 1, 2, 3, 4, 5, 6, 7, 8, 99, 1252, 12000, 12001, 65001, 100000, -2].randomElement(using: &r)!)
                            case "f": return literal(other.path)
                            case "z": return String(Int.random(in: 0...2, using: &r))
                            default: return String(Int.random(in: 0..<3, using: &r) == 0 ? Int.random(in: -3...60, using: &r) : ints.randomElement(using: &r)!)
                            }
                        }
                        lines.append("try { Editor[\(literal(name))](\(args.joined(separator: ", "))); } catch (e) { }")
                    }
                    let source = lines.joined(separator: "\n")
                    try? Data("// seed \(seed) \(count)\n\(source)\n".utf8).write(to: log)
                    quiet.current = "seed \(seed) 第 \(count) 個：" + lines.map { $0.dropFirst(13).dropLast(17) }.joined(separator: " ").prefix(300)
                    let target = controller.panes.filter { !($0.enclosingScrollView?.isHidden ?? true) }.randomElement(using: &r) ?? view
                    let t = seconds { autoreleasepool { _ = JSMacroRunner(view: target, source: source, path: workDir.appendingPathComponent("m.js").path).run(); target.window?.displayIfNeeded() } }	// 1 回ごとに解放する（本物の App はイベントごと。まとめると早すぎる解放の間違いが隠れる：S118）
                    count += 1; calls += lines.count; spin(0.005)
                    if t > 3 { slow.append("\(f(t)) 秒 " + quiet.current) }
                    if document.editor.editDepth != 0 { bad.append("取り消しのまとまりが開いたまま（\(document.editor.editDepth)） " + quiet.current); while document.editor.editDepth > 0 { document.editor.endEdit() } }
                    if let dock = (controller.window?.contentView as? EditorContainerView)?.dock, dock.controller == nil { bad.append("停靠的面板没有人管（窗格 \(controller.panes.count) 个） " + quiet.current) }
                    for (i, pane) in controller.panes.enumerated() where !(pane.enclosingScrollView?.isHidden ?? true) {
                        let d = document.editor, points = [("光标", pane.caret)] + (pane.isBoxSelection ? [] : pane.selection.map { [("選択の先頭", $0.from), ("選択の末尾", $0.to)] } ?? [])
                        for (what, p) in points where p.line < 0 || p.column < 0 || p.line > d.lineCount || (p.line == d.lineCount && p.column > 0) || (p.line < d.lineCount && p.column > (what == "光标" ? d.lineLength(at: p.line) : d.line(at: p.line, withEol: true).utf16.count)) {	// 「[^a]」が CRLF の CR だけに合うと、選択の末尾は改行の中になる（原版と同じ）
                            bad.append("\(what)が文書の外（窓格 \(i)：\(p.line),\(p.column)、\(d.lineCount) 行） " + quiet.current)
                        }
                    }
                    if document.editor.textLength > 300_000 { break }
                }
                while document.editor.canRedo { _ = document.editor.redo() }
                let after = document.editor.text
                var n = 0; while document.editor.canUndo, n < 5000 { _ = document.editor.undo(); n += 1 }
                if document.editor.text != text0 { bad.append("取り消しで元に戻らない（\(n) 回、\(document.editor.text.utf16.count) 字・元 \(text0.utf16.count) 字） " + quiet.current) }
                n = 0; while document.editor.canRedo, n < 5000 { _ = document.editor.redo(); n += 1 }
                if document.editor.text != after { bad.append("やり直しで戻らない（\(n) 回） " + quiet.current) }
                document.updateChangeCount(.changeCleared); document.close(); documents.removeAll { $0 === document }; EditorTextView.resetFont(); spin(0.01)
            }
            seed += 1
        }
        rec("S188 随机宏", "不闪退；没有卡住 3 秒以上；光标在文件里；全部撤销・重做后内容一样", "\(count) 个宏、\(calls) 条命令（种子 \(first)〜\(seed - 1)），不对的 \(bad.count)，慢的 \(slow.count)，出现过的对话框 \(quiet.modals.count)，打不开的文件 \(unopened)", bad.isEmpty && slow.isEmpty)
        for b in bad.prefix(12) { rec("S188 不对的", "没有", b, false) }
        for b in slow.prefix(6) { rec("S188 慢的", "没有", b, false) }
        for (k, v) in quiet.modals.prefix(12) { rec("S188 出现过的对话框：\(k)", "记录", v, nil) }
    }

    // MARK: S189 でたらめなキー・マウス・変換

    /// 編集画面にでたらめなキー（選択子）・文字・変換中の文字・マウス・スクロール・拡大・分割・窓口の大きさ・よく使う命令を送る。
    /// 0〜45 秒：普通の操作、45〜65 秒：途中でファイルが短くなって読み直される、65〜85 秒：入力メソッドが古い範囲（文書の外）を渡す。
    /// 落ちたときは最後の文書の操作が <一時フォルダー>/probe8-events.txt に残る
    func testS189_RandomEvents() throws {
        let quiet = Quiet("S189 随机按键和鼠标", limit: 200)
        defer { quiet.end() }
        let log = FileManager.default.temporaryDirectory.appendingPathComponent("probe8-events.txt"), none = NSRange(location: NSNotFound, length: 0)
        print("S189 最後の操作：\(log.path)")
        let moves = ["moveLeft", "moveRight", "moveUp", "moveDown", "moveForward", "moveBackward", "moveWordLeft", "moveWordRight", "moveWordForward", "moveWordBackward", "moveToBeginningOfLine", "moveToEndOfLine", "moveToLeftEndOfLine",
                     "moveToRightEndOfLine", "moveToBeginningOfDocument", "moveToEndOfDocument", "moveParagraphForward", "moveParagraphBackward", "moveToBeginningOfParagraph", "moveToEndOfParagraph", "pageUp", "pageDown"]
        let env = ProcessInfo.processInfo.environment, pinches = env["PROBE8_PINCH"] != nil	// 第 9 次：本物のピンチ（PinchZoom）も混ぜる
        let selectors = (moves.map { $0 + ":" } + moves.map { $0 + "AndModifySelection:" } + ["deleteBackward:", "deleteForward:", "deleteWordBackward:", "deleteWordForward:", "deleteToBeginningOfLine:", "deleteToEndOfLine:", "deleteToEndOfParagraph:",
                     "deleteBackwardByDecomposingPreviousCharacter:", "insertNewline:", "insertNewline:", "insertLineBreak:", "insertTab:", "insertBacktab:", "insertNewlineIgnoringFieldEditor:", "cancelOperation:", "transpose:", "yank:", "selectAll:", "selectWord:",
                     "selectLine:", "selectParagraph:", "scrollPageUp:", "scrollPageDown:", "scrollLineUp:", "scrollLineDown:", "scrollToBeginningOfDocument:", "scrollToEndOfDocument:", "centerSelectionInVisibleArea:", "uppercaseWord:", "lowercaseWord:",
                     "capitalizeWord:", "copy:", "cut:", "paste:", "undo:", "redo:", "delete:"])
            .filter { !(pinches && env["PROBE8_SKIP_KNOWN"] != nil && $0 == "centerSelectionInVisibleArea:") }	// S385：最後のページより先でのピンチは落ちる
        let texts = ["a", "あ", "漢字", "😀", "👨‍👩‍👧", "𠮷", "\n", "\r\n", "\t", "", " ", "(", ")", "e\u{301}", "ア\u{FE0F}", "\u{0}", String(repeating: "word ", count: 40), "x\r\ny\r\n"]
        let marks = ["", "k", "か", "かん", "漢字変換", "😀", "nihonngo", "a\nb"], commands = [30210, 30211, 30210, 31430, 30384, 30981, 31104, 31141, 31142, 31143, 30970, 30971, 31310, 31311, 31312, 31081, 31082, 30930, 30931, 30974, 30990]
        let flags: [NSEvent.ModifierFlags] = [[], [], [], .shift, .option, .command, [.shift, .option], [.command, .shift]]
        let start = Date()
        var seed = UInt64(ProcessInfo.processInfo.environment["PROBE8_SEED"] ?? "") ?? 1, events = 0, bad: [String] = [], first: [String] = [], known: [String] = []
        let dockKeys = ["eOutlineDockSide", "bOutlineDockDisp"], dockSaved = dockKeys.map { EditorCore.commonSetting(section: "Common", key: $0) ?? "0" }
        defer { for (k, v) in zip(dockKeys, dockSaved) { _ = EditorCore.setCommonSetting(v, section: "Common", key: k) } }
        while Date().timeIntervalSince(start) < 85 {
            try autoreleasepool {
                let elapsed = Date().timeIntervalSince(start), reload = elapsed > 45 && elapsed <= 65, stale = elapsed > 65
                var r = Rand(s: seed &+ 7_000_000)
                _ = EditorCore.setCommonSetting("\(seed % 5)", section: "Common", key: "eOutlineDockSide"); _ = EditorCore.setCommonSetting("0", section: "Common", key: "bOutlineDockDisp")
                func content() -> String { (0..<Int.random(in: 0...60, using: &r)).map { _ in texts.randomElement(using: &r)! + (Int.random(in: 0..<3, using: &r) == 0 ? "" : "\n") }.joined() }
                let url = try write("e\(seed).\(["txt", "cpp", "html"].randomElement(using: &r)!)", content())
                guard let (document, view) = try? open(url), let controller = document.editorWindowController, let window = controller.window else { seed += 1; return }
                let text0 = document.editor.text
                var lines: [String] = [], reloaded = false
                FileManager.default.createFile(atPath: log.path, contents: Data("seed \(seed)\n".utf8))
                let handle = try? FileHandle(forWritingTo: log)
                handle?.seekToEndOfFile()
                defer { try? handle?.close() }
                func note(_ what: String) { lines.append(what); quiet.current = "seed \(seed)：" + lines.suffix(6).joined(separator: " → "); handle?.write(Data((what + "\n").utf8)); events += 1 }
                func range(_ length: Int) -> NSRange {
                    if stale { return NSRange(location: [0, 5, length, length + 1, length + 5000, 1 << 40].randomElement(using: &r)!, length: [0, 1, 10, 100_000, 1 << 40].randomElement(using: &r)!) }
                    let a = Int.random(in: 0...length, using: &r); return NSRange(location: a, length: Int.random(in: 0...min(20, length - a), using: &r))
                }
                var outside = false, orphan = false
                func gone(_ x: EditorTextView, _ d: EditorDocument) -> Bool { let p = x.caret; return p.line < 0 || p.column < 0 || p.line > d.lineCount || (!x.isBoxSelection && (p.line == d.lineCount && p.column > 0 || p.line < d.lineCount && p.column > d.lineLength(at: p.line))) }
                for _ in 0..<Int.random(in: 20...120, using: &r) {
                    let long = autoreleasepool { () -> Bool in	// 1 回ごとに解放する（S118 のような早すぎる解放の間違いを隠さない）
                    let pane = controller.panes.filter { !($0.enclosingScrollView?.isHidden ?? true) }.randomElement(using: &r) ?? view, length = document.editor.textLength
                    switch Int.random(in: 0..<30, using: &r) {
                    case 0..<11:
                        let name = selectors.randomElement(using: &r)!; note(name)
                        pane.doCommand(by: NSSelectorFromString(name))
                    case 11..<14:
                        let text = texts.randomElement(using: &r)!, where_ = Int.random(in: 0..<5, using: &r) == 0 ? range(length) : none; note("insertText \(text.debugDescription.prefix(30)) \(where_)")
                        pane.insertText(text, replacementRange: where_)
                    case 14..<17:
                        let text = marks.randomElement(using: &r)!, n = text.utf16.count, at = Int.random(in: 0...n, using: &r), where_ = Int.random(in: 0..<5, using: &r) == 0 ? range(length) : none
                        note("setMarkedText \(text.debugDescription) \(at) \(where_)")
                        pane.setMarkedText(text, selectedRange: NSRange(location: at, length: Int.random(in: 0...(n - at), using: &r)), replacementRange: where_)
                    case 17: note("unmarkText"); pane.unmarkText()
                    case 18..<22:
                        let box = pane.visibleRect, clicks = [1, 1, 1, 2, 3, 4, 5].randomElement(using: &r)!, flag = flags.randomElement(using: &r)!
                        func point() -> NSPoint { NSPoint(x: box.minX + CGFloat.random(in: -60...(box.width + 60), using: &r), y: box.minY + CGFloat.random(in: -60...(box.height + 60), using: &r)) }
                        let down = point(); note("mouseDown \(Int(down.x)),\(Int(down.y)) ×\(clicks) \(flag.rawValue)")
                        pane.mouseDown(with: mouse(.leftMouseDown, pane, down, clicks: clicks, flags: flag))
                        for _ in 0..<Int.random(in: 0...4, using: &r) { let to = point(); note("drag \(Int(to.x)),\(Int(to.y))"); pane.mouseDragged(with: mouse(.leftMouseDragged, pane, to, clicks: clicks, flags: flag)) }
                        if Int.random(in: 0..<8, using: &r) > 0 { note("mouseUp"); pane.mouseUp(with: mouse(.leftMouseUp, pane, point(), clicks: clicks, flags: flag)) }
                    case 22:
                        let x = Int32.random(in: -400...400, using: &r), y = Int32.random(in: -900...900, using: &r); note("scroll \(x),\(y)")
                        if let cg = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: y, wheel2: x, wheel3: 0), let event = NSEvent(cgEvent: cg) { pane.scrollWheel(with: event) }
                    case 23 where pinches:	// 5 回に 1 回は指を離さないまま次の操作へ、1 回は取り消し
                        let box = pane.visibleRect, amount = CGFloat.random(in: -0.15...0.2, using: &r), steps = Int.random(in: 1...8, using: &r), way = Int.random(in: 0..<5, using: &r)
                        let at = pane.convert(NSPoint(x: box.minX + box.width * CGFloat.random(in: 0...1, using: &r), y: box.minY + box.height * CGFloat.random(in: 0...1, using: &r)), to: nil)
                        note("ピンチ \(String(format: "%.3f", amount))×\(steps) \(["離さない", "取り消し"].indices.contains(way) ? ["離さない", "取り消し"][way] : "離す")")
                        controller.pinch(in: pane, by: 0, phase: .began, at: at)
                        for _ in 0..<steps { controller.pinch(in: pane, by: amount, phase: .changed, at: at) }
                        if way > 0 { controller.pinch(in: pane, by: 0, phase: way == 1 ? .cancelled : .ended, at: at) }
                    case 23:
                        let scale = CGFloat([1, 1, 1.05, 1.5, 2, 3.7, 5].randomElement(using: &r)!); note("拡大 \(scale)")
                        pane.enclosingScrollView?.setMagnification(scale, centeredAt: NSPoint(x: pane.visibleRect.midX, y: pane.visibleRect.midY))
                    case 24:
                        let size = NSSize(width: Int.random(in: 120...1500, using: &r), height: Int.random(in: 90...950, using: &r)); note("窓口 \(Int(size.width))×\(Int(size.height))")
                        window.setFrame(NSRect(origin: window.frame.origin, size: size), display: true)
                    case 25..<28:
                        let code = commands.randomElement(using: &r)!; note("命令 \(code)")
                        CommandTable.perform(code, from: pane)
                    case 28:
                        let where_ = range(length); note("問い合わせ \(where_)")
                        var actual = NSRange(); _ = pane.attributedSubstring(forProposedRange: where_, actualRange: &actual); _ = pane.firstRect(forCharacterRange: where_, actualRange: &actual)
                        _ = pane.characterIndex(for: NSPoint(x: CGFloat.random(in: -100...2000, using: &r), y: CGFloat.random(in: -100...1200, using: &r))); _ = pane.selectedRange(); _ = pane.markedRange()
                    default:
                        guard reload else { break }
                        note("読み直し"); reloaded = true
                        try? Data(content().utf8).write(to: url); document.reopen(encoding: document.editor.encoding, confirm: false)
                    }
                    if Int.random(in: 0..<6, using: &r) == 0 { spin(0.002); window.displayIfNeeded() }
                    if !outside, let (i, x) = controller.panes.enumerated().first(where: { !($0.1.enclosingScrollView?.isHidden ?? true) && gone($0.1, document.editor) }) { outside = true; first.append("種 \(seed) 窓格 \(i)：\(x.caret.line),\(x.caret.column)、\(document.editor.lineCount) 行 矩形=\(x.isBoxSelection) 変換中=\(x.hasMarkedText()) ← " + lines.suffix(5).joined(separator: " → ")) }
                    if !orphan, let dock = (window.contentView as? EditorContainerView)?.dock, dock.controller == nil { orphan = true; let note = "停靠的面板没有人管（窗格 \(controller.panes.count) 个） " + quiet.current; if controller.panes.count > 1 { known.append(note) } else { bad.append(note) } }
                    return document.editor.textLength > 200_000
                    }
                    if long { break }
                }
                note("終わり"); view.unmarkText(); spin(0.01); window.displayIfNeeded()
                if document.editor.editDepth != 0 { bad.append("取り消しのまとまりが開いたまま（\(document.editor.editDepth)） " + quiet.current) }
                for pane in controller.panes where !(pane.enclosingScrollView?.isHidden ?? true) {	// 隠れた窓格のカーソルは分割し直すときに直される
                    let p = pane.caret, d = document.editor
                    if p.line < 0 || p.column < 0 || p.line > d.lineCount || (p.line < d.lineCount && p.column > d.lineLength(at: p.line)) || (p.line == d.lineCount && p.column > 0) { bad.append("光标が文書の外（\(p.line),\(p.column)、\(d.lineCount) 行） " + quiet.current) }
                }
                if !reloaded {
                    while document.editor.canRedo { _ = document.editor.redo() }
                    let after = document.editor.text
                    var n = 0; while document.editor.canUndo, n < 5000 { _ = document.editor.undo(); n += 1 }
                    if document.editor.text != text0 { bad.append("取り消しで元に戻らない（\(n) 回、\(document.editor.text.utf16.count) 字・元 \(text0.utf16.count) 字） " + quiet.current) }
                    n = 0; while document.editor.canRedo, n < 5000 { _ = document.editor.redo(); n += 1 }
                    if document.editor.text != after { bad.append("やり直しで戻らない（\(n) 回） " + quiet.current) }
                }
                document.updateChangeCount(.changeCleared); document.close(); documents.removeAll { $0 === document }; spin(0.01)
            }
            seed += 1
        }
        rec("S189 随机按键和鼠标", "不闪退；光标在文件里；全部撤销・重做后内容一样", "\(events) 个操作、\(seed - 1) 个文件，不对的 \(bad.count)，出现过的对话框 \(quiet.modals.count)", bad.isEmpty)
        rec("S118 分割した窓口で停靠の面板", "没有「没人管」的面板", "\(known.count) 次 \(known.prefix(1))", known.isEmpty)
        for b in bad.filter({ !$0.contains("文書の外") }).prefix(12) { rec("S189 不对的", "没有", b, false) }
        for b in first.prefix(30) { rec("S189 光标第一次跑到文件外面", "没有", b, false) }
        for (k, v) in quiet.modals.prefix(12) { rec("S189 出现过的对话框：\(k)", "记录", v, nil) }
    }

    // MARK: 第 7 次只读了代码、没有实际测的几项（号码是 run12/suspects.md 的）

    /// S1：「開く」で文字コードを選ぶ → 大きいファイルの警告で「いいえ」 → あとで文字コードを選ばずに開くと、前の指定が残っているか
    func testS1_EncodingAfterRefusedWarning() throws {
        let saved = ["bAlertIfLargeFile", "nAlertFileSize"].map { ($0, EditorCore.commonSetting(section: "Common", key: $0) ?? "") }, ask = SakuraDocument.askOpenLargeFile
        defer { for (k, v) in saved { _ = EditorCore.setCommonSetting(v, section: "Common", key: k) }; SakuraDocument.askOpenLargeFile = ask }
        _ = EditorCore.setCommonSetting("1", section: "Common", key: "bAlertIfLargeFile"); _ = EditorCore.setCommonSetting("0", section: "Common", key: "nAlertFileSize")
        let controller = (NSDocumentController.shared as? SakuraDocumentController) ?? SakuraDocumentController(), text = "日本語のテキスト。文字コードは UTF-8。\n"
        func open(_ url: URL, answer: Bool) -> NSDocument? {
            var asked = false, done = false, result: NSDocument?
            SakuraDocument.askOpenLargeFile = { _ in asked = true; return answer }
            controller.openDocument(withContentsOf: url, display: false) { document, _, _ in result = document; done = true }
            for _ in 0..<100 where !done { spin(0.05) }
            if !asked { rec("S1 准备", "出现大文件的警告", "没有出现", nil) }
            return result
        }
        for refused in [false, true] {
            let url = try write("s1-\(refused).txt", text), key = SakuraDocument.encodingKey(url)
            if refused { SakuraDocument.requestedEncodings[key] = EditorEncoding(0); _ = open(url, answer: false) }
            let left = SakuraDocument.requestedEncodings[key].map { "\($0)" } ?? "没有"
            let document = open(url, answer: true) as? SakuraDocument
            rec("S1 \(refused ? "选 SJIS、警告按「いいえ」以后再打开" : "对照：直接打开")", "UTF-8，内容正常", "留下的指定=\(left) 文字コード=\(document.map { "\($0.editor.encoding)" } ?? "没打开") 内容=\(document?.editor.text.prefix(12) ?? "")", document.map { $0.editor.text == text } ?? (left == "没有"))	// 文書の種類がない環境では開けないので、残った指定だけ見る
            SakuraDocument.requestedEncodings.removeValue(forKey: key); document?.close()
        }
    }

    /// S53：印刷のパネルで用紙の大きさ・向きを変えて PDF に出すと、はみ出した分が切れるか（字ごとの位置を PDF から読む）
    func testS53_PaperChangedInPrintPanel() throws {
        let saved = PrintPreviewController.runPrintOperation
        defer { PrintPreviewController.runPrintOperation = saved }
        let changes: [(String, NSPrintPanel.Options, (NSPrintInfo) -> Void)] = [
            ("不改（A4 縦）", [], { _ in }), ("用纸改成 A5", .showsPaperSize, { $0.paperSize = NSSize(width: 420, height: 595) }), ("改成横向", .showsOrientation, { $0.orientation = .landscape })]
        for (i, (name, option, change)) in changes.enumerated() {
            let (document, view) = try open(write("s53-\(i).txt", (1...70).map { "line \($0) " + String(repeating: "abcdefghi ", count: 8) }.joined(separator: "\n") + "\n"))
            let controller = try XCTUnwrap(document.editorWindowController), pdf = workDir.appendingPathComponent("s53-\(i).pdf")
            var ran = false, offered = true
            PrintPreviewController.runPrintOperation = { operation, _, completion in
                operation.showsPrintPanel = false; operation.showsProgressPanel = false
                offered = operation.printPanel.options.contains(option)	// パネルにない項目は変えられない（C6 でなくした）
                if offered { change(operation.printInfo) }
                operation.printInfo.jobDisposition = .save; operation.printInfo.dictionary()[NSPrintInfo.AttributeKey.jobSavingURL] = pdf
                ran = operation.run(); completion(false)
            }
            if controller.printPreview == nil { CommandTable.perform(30151, from: view) }
            spin(0.2); controller.printPreview?.print(); spin(0.2)
            var pages = 0, letters = 0, cut = 0, size = NSSize.zero
            if let file = PDFDocument(url: pdf) {
                pages = file.pageCount
                for n in 0..<file.pageCount {
                    guard let page = file.page(at: n) else { continue }
                    let box = page.bounds(for: .mediaBox); size = box.size
                    for c in 0..<page.numberOfCharacters { let b = page.characterBounds(at: c); if b.width > 0 { letters += 1; if b.maxX > box.maxX + 1 || b.minX < box.minX - 1 || b.minY < box.minY - 1 || b.maxY > box.maxY + 1 { cut += 1 } } }
                }
            }
            rec("S53 印刷面板里\(name)", "字都在纸里面", (offered ? "" : "面板里没有这一项。") + "打印=\(ran) 纸=\(Int(size.width))×\(Int(size.height)) 页数=\(pages) 字=\(letters) 在纸外面的字=\(cut)", ran && letters > 1000 ? cut == 0 && letters > 5500 : nil)
            if controller.printPreview != nil { controller.togglePrintPreview() }
            document.close(); documents.removeAll { $0 === document }
        }
    }

    /// S58：グループの窓口が最小化されているときに、ほかの窓口でタブの設定を変える：隠れているタブや最小化した窓口が勝手に出てこないか
    func testS58_MinimizedGroup() throws {
        let saved = EditorCore.commonSetting(section: "Common", key: "bDispTabWnd") ?? "0"
        defer { _ = EditorCore.setCommonSetting(saved, section: "Common", key: "bDispTabWnd"); TabGroup.settingsChanged() }
        _ = EditorCore.setCommonSetting("1", section: "Common", key: "bDispTabWnd"); TabGroup.settingsChanged()
        var opened: [(SakuraDocument, EditorTextView)] = []
        for i in 0..<3 { opened.append(try open(write("s58-\(i).txt", "\(i)\n"))); TabGroup.sync(); spin(0.1) }
        TabGroup.settingsChanged(); spin(0.2)
        func state() -> String { opened.map { d, _ in let w = d.editorWindowController?.window; return "\(d.displayName ?? "")=" + (w?.isMiniaturized == true ? "最小化" : w?.isVisible == true ? "出ている" : "隠れている") }.joined(separator: " ") }
        let before = state(), front = opened.compactMap { $0.0.editorWindowController?.window }.first { $0.isVisible }
        front?.miniaturize(nil); spin(1.2)
        let small = state()
        TabGroup.settingsChanged(); spin(0.3)
        NotificationCenter.default.post(name: EditorTextView.commonSettingsDidChangeNotification, object: nil); spin(0.3)
        let after = state()
        rec("S58 最小化的组，改标签设定", "和改之前一样（\(small)）", "最小化前：\(before)；改设定后：\(after)", small.contains("最小化") ? small == after : nil)
        front?.deminiaturize(nil); spin(0.8)
    }

    /// S59：大きいフォルダー（2,000 フォルダー・10,000 ファイル）で「すべて展開」：どれだけ止まるか
    func testS59_ExpandBigFolder() throws {
        let root = workDir.appendingPathComponent("big")
        for a in 0..<100 { for b in 0..<20 {
            let d = root.appendingPathComponent("d\(a)/e\(b)"); try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
            for c in 0..<5 { FileManager.default.createFile(atPath: d.appendingPathComponent("f\(c).txt").path, contents: nil) }
        } }
        let first = root.appendingPathComponent("a.txt"); try Data("a\n".utf8).write(to: first)
        let (_, view) = try open(first)
        CommandTable.perform(30990, from: view); spin(0.5)
        guard let panel = view.outlinePanel else { rec("S59 すべて展開", "打开文件树", "没有打开", nil); return }
        let rows = panel.treeView.numberOfRows, t = seconds { panel.menuExpandAll(nil) }, all = panel.treeView.numberOfRows
        rec("S59 文件树「すべて展開」（2100 个文件夹、1 万个文件）", "3 秒以内（在做的时候不能操作）", "\(rows) 行 → \(all) 行，\(f(t)) 秒", all > 12_000 ? t < 3 : nil)
    }

    /// S75：共通設定 > メインメニュー を何度も変える：古いメニューの分も毎回更新するので遅くなるか
    func testS75_MenuRebuild() {
        let saved = NSApp.mainMenu
        defer { NSApp.mainMenu = saved }
        func post() -> Double { seconds { NotificationCenter.default.post(name: MainMenuBuilder.keyBindingsDidChangeNotification, object: nil) } }
        var log: [String] = []
        weak var first: NSMenu?
        for n in 1...60 {
            autoreleasepool { let menu = MainMenuBuilder.build(installingAppMenus: false); if n == 1 { first = menu }; NSApp.mainMenu = menu }
            if [1, 10, 30, 60].contains(n) { spin(0.05); log.append("\(n) 次=\(String(format: "%.1f", post() * 1000)) ms") }
        }
        rec("S75 重做菜单 60 次后，改按键设定的时间", "差不多不变；旧的菜单释放", log.joined(separator: " ") + " 第 1 个菜单\(first == nil ? "已释放" : "还在内存里")", nil)
    }

    /// 最後の窓口が閉じたとき、AppKit の問い合わせに App と同じ答えを記録だけする（本当には終えない）
    private final class AskedToQuit: NSObject, NSApplicationDelegate {
        var yes = 0
        func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { if LastWindowCheck.shouldTerminate() { yes += 1 }; return false }
    }

    /// S190：タブ（グループ化）の操作をでたらめに 70 秒（後ろの 25 秒は最小化も）：グループごとに見える窓口がちょうど一つか、
    /// タブバーの数が合っているか、文書が残っているのに App を終えようとしないか、全部閉じたら終えるか
    func testS190_RandomTabs() throws {
        let quiet = Quiet("S190 随机开关标签", limit: 200), asked = AskedToQuit(), savedDelegate = NSApp.delegate
        let keys = ["bDispTabWnd", "bDispTabWndMultiWin", "bTab_RetainEmptyWin", "bTab_CloseOneWin"], saved = keys.map { EditorCore.commonSetting(section: "Common", key: $0) ?? "0" }
        let hooks = (LastWindowCheck.terminate, EditorTextView.confirmCloseAll)
        func set(_ key: String, _ on: Bool) { _ = EditorCore.setCommonSetting(on ? "1" : "0", section: "Common", key: key) }
        func changed() { TabGroup.settingsChanged(); NotificationCenter.default.post(name: WindowBarSettings.didChangeNotification, object: nil) }
        func docs() -> [SakuraDocument] { NSDocumentController.shared.documents.compactMap { $0 as? SakuraDocument } }
        defer {
            NSApp.delegate = savedDelegate; (LastWindowCheck.terminate, EditorTextView.confirmCloseAll) = hooks
            for (k, v) in zip(keys, saved) { _ = EditorCore.setCommonSetting(v, section: "Common", key: k) }
            changed(); quiet.end()
        }
        NSApp.delegate = asked; EditorTextView.confirmCloseAll = { _ in true }
        var quits = 0, wrong: [String] = [], bad: [String: String] = [:], stayed = 0, rounds = 0, count = 0, knownMini = 0, stayedList: [String] = []
        LastWindowCheck.terminate = { quits += 1; if !docs().isEmpty { wrong.append(quiet.current) } }
        func front() -> EditorWindowController? { NSApp.orderedWindows.lazy.compactMap { $0.windowController as? EditorWindowController }.first { $0.window?.isVisible == true } }
        weak var key: EditorWindowController?
        func settle() {	// 手前の窓口がキーになる（テストの App は手前に来ないので自分で知らせる。新しい窓口は、キーになる前から model のいちばん手前にいる：D40）
            spin(0.05)
            if let c = front(), key !== c || TabGroup.model.allByRecent.first != ObjectIdentifier(c) { key = c; TabGroup.windowBecameKey(c); spin(0.02) }
        }
        func problem() -> String? {
            let all = EditorWindowController.allControllers
            if all.count != docs().count { return "窗口的数和文档的数不一样" }
            TabGroup.sync()
            func shown(_ c: EditorWindowController) -> Bool { c.window?.isVisible == true || c.window?.isMiniaturized == true }
            guard TabGroup.isGrouping else { return all.allSatisfy(shown) ? nil : "不成组的时候有隐藏的窗口" }
            for group in Set(all.compactMap { TabGroup.group(of: $0) }) {
                let members = all.filter { TabGroup.group(of: $0) == group }, onScreen = members.filter { $0.window?.isVisible == true }, visible = onScreen.isEmpty ? Array(members.filter(shown).prefix(1)) : onScreen
                if visible.count != 1 { return "一个组里看得见的窗口是 \(visible.count) 个" }
                if visible[0].window?.isMiniaturized != true, let bar = visible[0].tabBarView, bar.tabs.count != members.count, !visible[0].barsNeedUpdate { let n0 = bar.tabs.count, hid0 = bar.isHiddenOrHasHiddenAncestor; spin(1.2); return "标签栏上的数和组里的数不一样 \(n0)/\(members.count) 栏藏=\(hid0)，1.2 秒后 \(bar.tabs.count)/\(all.filter { TabGroup.group(of: $0) == group }.count) 栏藏=\(bar.isHiddenOrHasHiddenAncestor) 显示标签栏=\(WindowBarSettings.showsTabBar) 成组=\(TabGroup.isGrouping) 可见=\(visible[0].window?.isVisible ?? false) 最小化=\(visible[0].window?.isMiniaturized ?? false) 种类=\(visible[0].barRefreshKind) 标签=\(bar.tabs.map(\.title)) 组=\(TabGroup.tabs(for: visible[0]).map(\.title))" }
            }
            return nil
        }
        let start = Date()
        let env = ProcessInfo.processInfo.environment; var seed: UInt64 = UInt64(env["S190_SEED"] ?? env["PROBE8_SEED"] ?? "1") ?? 1	// 第 9 次：host.sh loop が渡す PROBE8_SEED も使う（前は毎回 1 から）
        while Date().timeIntervalSince(start) < 70 {
            var r = Rand(s: seed); let small = env["S190_SMALL"] == "1" || Date().timeIntervalSince(start) > 45
            set("bDispTabWnd", true); set("bDispTabWndMultiWin", false); set("bTab_RetainEmptyWin", Bool.random(using: &r)); set("bTab_CloseOneWin", Bool.random(using: &r)); changed()
            var log: [String] = []
            func new() throws { count += 1; _ = try open(write("t\(count).txt", "\(count)\n")); documents = [] }
            for _ in 0..<Int.random(in: 1...4, using: &r) { try new(); settle() }
            for _ in 0..<30 {
                let all = EditorWindowController.allControllers
                guard let c = front() ?? all.first, let a = all.randomElement(using: &r), let b = all.randomElement(using: &r) else { try new(); settle(); continue }
                let n = all.count > 8 ? 4 : Int.random(in: 0..<(small ? 22 : 19), using: &r), forward = Bool.random(using: &r)
                let names = ["新", "新", "新", "✕", "✕", "✕", "close()", "选标签", "选标签", "新组", "加入组", "移动", "换位置", "成组开关", "批量关", "换组", "改大小", "标签栏开关", "⌘W", "最小化", "最小化", "还原"]
                quiet.current = "种子 \(seed)：" + (log.suffix(8) + [names[n]]).joined(separator: "→"); log.append(names[n])
                let closesMini = [3, 4, 5, 6, 14, 18].contains(n) && all.contains { $0.window?.isMiniaturized == true }	// 第 9 次：しまった窓口を閉じる（S353 で分かっている。直ったら「知っている」も 0 になる）
                try autoreleasepool { switch n {
                case 0...2: try new()
                case 3...5: TabGroup.close(ObjectIdentifier(a))
                case 6: (a.document as? NSDocument)?.close()
                case 7, 8: TabGroup.activate(ObjectIdentifier(a))
                case 9: TabGroup.separate(c)
                case 10: TabGroup.join(c, forward: forward)
                case 11: TabGroup.moveTab(c, by: forward ? 1 : -1)
                case 12: _ = TabGroup.reorder(ObjectIdentifier(a), to: ObjectIdentifier(b))
                case 13: if Int.random(in: 0..<3, using: &r) == 0 { c.textView.bindWindowCommand(nil) }
                case 14: if Int.random(in: 0..<2, using: &r) == 0 { CommandTable.perform([31380, 31388, 31389, 31390, 31321].randomElement(using: &r)!, from: c.textView) }
                case 15: TabGroup.activateNeighborGroup(of: c, forward: forward)
                case 16: c.window?.setFrame(NSRect(x: Int.random(in: 0...400, using: &r), y: Int.random(in: 100...300, using: &r), width: Int.random(in: 300...900, using: &r), height: Int.random(in: 200...600, using: &r)), display: true)
                case 17: if Int.random(in: 0..<3, using: &r) == 0 { set("bDispTabWnd", !WindowBarSettings.showsTabBar); changed() }
                case 18: c.window?.performClose(nil)
                case 21:	// 第 9 次：Dock や「ウィンドウ」メニューから戻したときと同じ：しまってある窓口だけ、戻すとその窓口がキーになる
                    if a.window?.isMiniaturized == true { a.window?.deminiaturize(nil); spin(0.5); key = a; TabGroup.windowBecameKey(a); spin(0.05) }
                default: c.window?.miniaturize(nil); spin(0.5)
                } }
                settle()
                if problem() != nil { spin(0.3); settle() }
                if env["S190_TRACE"] == "1" {	// 1 手ごとの様子（見：見えている、小：しまってある、隠：タブの後ろ）
                    print("  \(names[n]) a=\(a.document?.displayName ?? "?") → " + EditorWindowController.allControllers.map { "\(TabGroup.group(of: $0) ?? -1)/\($0.document?.displayName ?? "?")\($0.window?.isVisible == true ? "見" : "")\($0.window?.isMiniaturized == true ? "小" : "")" }.joined(separator: " ") + "　手前 \(front()?.document?.displayName ?? "なし") キー \(key?.document?.displayName ?? "なし")")
                }
                if closesMini, problem()?.contains("是 0 个") == true { knownMini += 1; break }
                if let p = problem() { let key = p + (small ? "（有最小化）" : ""); if bad[key] == nil { bad[key] = "\(quiet.current) \(EditorWindowController.allControllers.count) 个窗口" }; break }
            }
            let before = asked.yes + quits, rest = docs().map { d in let w = d.editorWindowController?.window; return w?.isVisible == true ? "見" : w?.isMiniaturized == true ? "小" : "隠" }.joined()
            set("bTab_RetainEmptyWin", false)
            for d in docs() { quiet.current = "种子 \(seed)：最后全部关掉"; d.close(); spin(0.02) }
            spin(0.3); if docs().isEmpty, !rest.isEmpty, asked.yes + quits == before { stayed += 1; stayedList.append("\(seed) \(rest)") }	// 残っていた窓口がなければ、もう終えようとした後
            if env["S190_TRACE"] == "1" { print("  終わり \(seed) 残り \(rest)：聞かれて終わると答えた \(asked.yes) 自分で終わる \(quits) needsRecheck \(LastWindowCheck.needsRecheck) openingCount \(LastWindowCheck.openingCount) busy \(LastWindowCheck.isBusy()) hasWindows \(LastWindowCheck.hasWindows()) modal \(NSApp.modalWindow.map { "\(type(of: $0))" } ?? "なし") 見える窓口 \(NSApp.windows.filter { $0.isVisible }.map { "\(type(of: $0))/\($0.title)/key\($0.canBecomeKey)/panel\($0 is NSPanel)" })") }
            rounds += 1; seed += 1
        }
        rec("S190 随机开关・移动标签 70 秒", "每个组正好有一个看得见的窗口，标签栏的数对", "\(rounds) 轮，开了 \(count) 个文件；不对的=\(bad)；知道的（关掉最小化的窗口后同组的不显示：S353）\(knownMini) 次", bad.isEmpty)
        rec("S190 还有文档时 App 想退出", "没有", "\(wrong.count) 次 \(wrong.prefix(3))", wrong.isEmpty)
        rec("S190 全部关掉以后 App 会退出", "每次都会", "没有退出的 \(stayed) 次（共 \(rounds) 轮）\(stayedList.prefix(6))", stayed == 0 ? true : nil)
        rec("S190 出乎意料的对话框", "没有", "\(quiet.modals)", quiet.modals.isEmpty ? true : nil)
    }

    /// 今の設定（sakura.ini にある全部の節）を覚えておき、あとで戻す。戻さないと、同じプロセスで後に動くテストが、でたらめな設定のまま動いてしまう
    private func keepSettings() throws -> () -> Void {
        func read() throws -> [(name: String, values: [String: String])] {
            _ = EditorCore.saveSettings()
            var sections: [(name: String, values: [String: String])] = []
            for line in try String(contentsOfFile: EditorCore.settingsFilePath, encoding: .utf8).split(whereSeparator: \.isNewline) {
                if line.hasPrefix("["), line.hasSuffix("]") { sections.append((String(line.dropFirst().dropLast()), [:])) }
                else if let i = line.firstIndex(of: "="), !sections.isEmpty { sections[sections.count - 1].values[String(line[..<i])] = String(line[line.index(after: i)...]) }
            }
            return sections
        }
        let before = try read()
        return { [self] in
            var skipped: Set<String> = [], left: [String] = []	// 設定画面にない節（履歴など）は戻せない（false が返る）
            for s in before where !EditorCore.setCommonSettings(s.values, section: s.name) { skipped.insert(s.name) }
            EditorTextView.resetFont()
            let after = Dictionary(((try? read()) ?? []).map { ($0.name, $0.values) }, uniquingKeysWith: { a, _ in a })
            for s in before where !skipped.contains(s.name) { for (k, v) in s.values where after[s.name]?[k] != v { left.append("\(s.name)/\(k)") } }
            rec("S191 最后把设定还原", "和开始时一样", "比了 \(before.count - skipped.count) 节（不能还原的节 \(skipped.sorted())），没有还原的 \(left.count) 项 \(left.sorted().prefix(20).joined(separator: " "))", before.count > skipped.count && left.isEmpty)
        }
    }

    /// S191：設定画面（共通設定 18 ページ・タイプ別設定 6 ページ）を 85 秒でたらめに操作して OK：落ちないか、固まらないか、
    /// 開いて何も触らずに OK しただけで設定が変わらないか、開き直したときに見た目の値が残っているか
    func testS191_RandomSettings() throws {
        typealias C = CommonSettingsPages
        typealias T = TypeSettingsPages
        let restore = try keepSettings(); defer { restore() }
        let quiet = Quiet("S191 随机改设定", limit: 230), log = FileManager.default.temporaryDirectory.appendingPathComponent("probe8-settings.txt")
        print("S191 最後の操作：\(log.path)")
        let hooks = (C.confirm, C.input, C.inform, C.chooseFolder, C.chooseFont, C.runWinSizeDialog), more = (T.chooseFile, T.chooseColor, T.runSameColorDialog, T.runKeywordSelectDialog, T.runKeywordSettingsDialog, T.chooseImportFile, T.chooseExportFile, T.showMessage)
        defer {
            (C.confirm, C.input, C.inform, C.chooseFolder, C.chooseFont, C.runWinSizeDialog) = hooks
            (T.chooseFile, T.chooseColor, T.runSameColorDialog, T.runKeywordSelectDialog, T.runKeywordSettingsDialog, T.chooseImportFile, T.chooseExportFile, T.showMessage) = more
            quiet.end()
        }
        let firstSeed = UInt64(ProcessInfo.processInfo.environment["PROBE8_SEED"] ?? "") ?? 1
        var h = Rand(s: 98 &+ firstSeed), r = Rand(s: 1)
        let strings = ["", "0", "1", "-1", "5", "8", "16", "40", "80", "255", "256", "999", "10240", "99999", "2147483648", "abc", "あいう", "😀", "a,b", "a\tb", "*.txt", "%Y/%m", "$F", "C:\\x", "/tmp", "^a.*$", "(", String(repeating: "長", count: 300)]
        let doc = try write("s191.cpp", (1...60).map { "int a\($0) = \"text \($0)\"; // 注釈 あいう \t x" }.joined(separator: "\r\n")), out = workDir.appendingPathComponent("export.txt").path
        C.confirm = { _ in Bool.random(using: &h) }; C.input = { _, _, n, _ in String((strings.randomElement(using: &h) ?? "x").prefix(max(1, n))) }; C.inform = { _ in }
        C.chooseFolder = { _, _ in Bool.random(using: &h) ? self.workDir.path : nil }; C.chooseFont = { font, _ in Bool.random(using: &h) ? NSFont(name: "Menlo", size: CGFloat(Int.random(in: 6...40, using: &h))) ?? font : nil }; C.runWinSizeDialog = { _, _ in }
        T.chooseFile = { _, _, _ in Bool.random(using: &h) ? doc.path : nil }; T.chooseColor = { _, _ in Bool.random(using: &h) ? NSColor(srgbRed: CGFloat.random(in: 0...1, using: &h), green: 0.5, blue: 0.2, alpha: 1) : nil }
        T.runSameColorDialog = { _, _ in Bool.random(using: &h) }; T.runKeywordSelectDialog = { _, _ in Bool.random(using: &h) }; T.runKeywordSettingsDialog = { _, _ in Bool.random(using: &h) }
        T.chooseImportFile = { _, _ in FileManager.default.fileExists(atPath: out) && Bool.random(using: &h) ? out : nil }; T.chooseExportFile = { _, _, _ in Bool.random(using: &h) ? out : nil }; T.showMessage = { _ in }
        let (_, view) = try open(doc), kinds: Set<String> = ["check", "radio", "edit", "combo", "slider"]
        func make(_ type: Int?, _ page: Int) -> PropSheetWindowController? { type == nil ? CommonSettingsWindowController(store: CoreCommonSettingsStore(), page: page) : TypeSettingsWindowController(typeIndex: type!, page: page) }
        func state(_ page: PropPage) -> [String: String] {
            var values: [String: String] = [:]
            for x in page.definition.controls where kinds.contains(x.kind) && page.isEnabled(x.id) && page.isShown(x.id) {
                if let b = page.control(x.id) as? NSPopUpButton { values[x.id] = b.titleOfSelectedItem ?? "" } else if let b = page.control(x.id) as? NSButton { values[x.id] = "\(b.state.rawValue)" } else if let t = page.control(x.id) as? NSControl { values[x.id] = t.stringValue }
            }
            return values
        }
        func operate(_ c: PropSheetWindowController, _ index: Int) -> String {
            let page = c.page(index), usable = page.definition.controls.filter { (kinds.contains($0.kind) || ["button", "list", "listview"].contains($0.kind)) && page.isEnabled($0.id) && page.isShown($0.id) }
            guard let x = usable.randomElement(using: &r), !(x.kind == "button" && page.definition.name == "プラグイン"), let control = page.control(x.id) else { return "" }
            let text = strings.randomElement(using: &r)!, number = Int.random(in: 0..<1000, using: &r)
            log8(log, "\(page.definition.name)/\(x.id) \(x.kind) \(text.prefix(12)) \(number)")
            if let b = control as? NSPopUpButton { if b.numberOfItems > 0 { b.selectItem(at: number % b.numberOfItems); b.sendAction(b.action, to: b.target) } }
            else if let b = control as? NSButton { if x.kind != "button" { b.setNextState() }; b.sendAction(b.action, to: b.target) }
            else if let s = control as? NSSlider { s.doubleValue = s.minValue + (s.maxValue - s.minValue) * Double(number) / 1000; s.sendAction(s.action, to: s.target) }
            else if let t = control as? NSTextField { if t.isEditable { t.stringValue = text; page.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: t)) } }
            else if let l = page.list(x.id) { let n = l.table.numberOfRows; if n > 0 { l.table.selectRowIndexes(IndexSet(integer: number % n), byExtendingSelection: false) } }
            return "\(page.definition.name)/\(x.id)"
        }
        func log8(_ url: URL, _ line: String) { quiet.current = "种子 \(seed) " + line; if let f = FileHandle(forWritingAtPath: url.path) { f.seekToEndOfFile(); f.write(Data((line + "\n").utf8)); try? f.close() } }
        var seed = firstSeed, rounds = 0, ops = 0, touched: [String: String] = [:], lost: [String: String] = [:], slow: [String] = [], stuck: [String: Int] = [:]
        let start = Date()
        while Date().timeIntervalSince(start) < 85 {
            try autoreleasepool {
                r = Rand(s: seed); try Data("種 \(seed)\n".utf8).write(to: log)
                let type: Int? = Bool.random(using: &r) ? Int.random(in: 0...15, using: &r) : nil, name = type.map { "タイプ\($0)" } ?? "共通"
                guard let c = make(type, 0) else { stuck["\(name) 打不开", default: 0] += 1; seed += 1; return }
                // 1. 开着什么也不动，走完全部页：应该没有变化
                for i in 0..<c.pageCount { c.showPage(i) }; c.showPage(0)
                for change in c.values.changes { let key = "\(change.item.section.hasPrefix("Types") ? "Types" : change.item.section)/\(change.item.key)"; if touched[key] == nil { touched[key] = "种子 \(seed) \(name) → \(change.value.prefix(60))" } }
                // 2. 随机操作 1〜4 页，OK
                var pages: [Int] = [], shown: [Int: [String: String]] = [:], history: [String] = []
                for _ in 0..<Int.random(in: 1...4, using: &r) { let p = Int.random(in: 0..<c.pageCount, using: &r); c.showPage(p); pages.append(p); for _ in 0..<Int.random(in: 1...12, using: &r) { history.append(autoreleasepool { operate(c, p) }); ops += 1 }; shown[p] = state(c.page(p)) }
                for p in Set(pages) { shown[p] = state(c.page(p)) }
                quiet.current = "种子 \(seed) \(name) OK"; let t = seconds { autoreleasepool { c.ok(nil); spin(0.02) } }; if t > 3 { slow.append("种子 \(seed) \(f(t)) 秒") }
                // 3. 画一次编辑画面，再开，值还在不在
                quiet.current = "种子 \(seed) \(name) 画面"; if let image = view.bitmapImageRepForCachingDisplay(in: view.visibleRect) { view.cacheDisplay(in: view.visibleRect, to: image) }
                quiet.current = "种子 \(seed) \(name) 再开"
                if let again = make(type, 0) {
                    for p in Set(pages) { let now = state(again.page(p)); for (id, v) in shown[p] ?? [:] where now[id] != nil && now[id] != v { let key = "\(type == nil ? "" : "タイプ別/")\(again.page(p).definition.name)/\(id)"; if lost[key] == nil { lost[key] = "\(v.prefix(20)) → \(now[id]!.prefix(20))（种子 \(seed)）" } } }
                    again.cancel(nil)
                }
                rounds += 1; seed += 1
            }
        }
        rec("S191 设定画面随机操作 85 秒", "不闪退，OK 都在 3 秒以内", "\(rounds) 轮 \(ops) 次操作；慢的=\(slow.prefix(4)) 打不开=\(stuck)", slow.isEmpty && stuck.isEmpty)
        rec("S191 什么也不动就按 OK", "设定没有变化", "\(touched.count) 项：" + touched.sorted { $0.key < $1.key }.prefix(40).map { "\($0.key)（\($0.value)）" }.joined(separator: "；"), touched.isEmpty ? true : nil)
        rec("S191 改完 OK，再开时的值", "和改的一样（超出范围的数、列表的编辑栏除外）", "\(lost.count) 项：" + lost.sorted { $0.key < $1.key }.prefix(80).map { "\($0.key)：\($0.value)" }.joined(separator: "；"), lost.isEmpty ? true : nil)
        rec("S191 出乎意料的对话框", "没有", "\(quiet.modals)", quiet.modals.isEmpty ? true : nil)
    }

    /// S192：タイプ別設定『スクリーン』のフォント名のラベル（原版は SS_CENTERIMAGE＝縦の中央・左寄せの 1 行）：長い名前・大きい字のとき。
    /// 絵は <一時フォルダー>/probe8-shots/ に残す
    func testS192_FontLabel() throws {
        let saved = CommonSettingsPages.chooseFont, folder = FileManager.default.temporaryDirectory.appendingPathComponent("probe8-shots")
        defer { CommonSettingsPages.chooseFont = saved }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for (i, (name, size)) in [("Menlo-Regular", 13), ("HiraMaruProN-W4", 12), ("HelveticaNeue-CondensedBlack", 24), ("HiraginoSans-W3", 11)].enumerated() {
            CommonSettingsPages.chooseFont = { _, _ in NSFont(name: name, size: CGFloat(size)) }
            guard let c = TypeSettingsWindowController(typeIndex: 1, page: 0), let window = c.window, let content = window.contentView else { continue }
            c.showPage(0); let page = c.page(0); page.onButton?("IDC_BUTTON_TYPEFONT"); window.orderFront(nil); spin(0.2)
            let label = try XCTUnwrap(page.control("IDC_STATIC_TYPEFONT") as? NSTextField), check = page.control("IDC_CHECK_USETYPEFONT")?.frame ?? .zero
            let one = (label.stringValue as NSString).size(withAttributes: [.font: label.font ?? PropPage.font])
            if let image = content.bitmapImageRepForCachingDisplay(in: content.bounds) { content.cacheDisplay(in: content.bounds, to: image); try image.representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent("s192-\(i).png")) }
            rec("S192 タイプ別フォント的字体名 \(name) \(size)", "一行，和「使用する」同样高，能看全", "文字=\(label.stringValue) 一行的大小=\(Int(one.width))×\(Int(one.height)) 栏=\(label.frame) 「使用する」=\(check) 对齐=\(label.alignment == .center ? "左右居中" : "左") 图=\(folder.path)/s192-\(i).png", nil)
            c.cancel(nil)
        }
    }

    /// S193：全部のダイアログ（7 つの JSON）で、ラベルの文字が隣の欄・ボタンと同じ高さか。
    /// 原版の枠で縦の中心の差が 2 単位以内の組だけを見て、Mac での文字の中心の差が 3 点を超えたものを書き出す
    func testS193_LabelAlignment() throws {
        var rows: [String] = [], pairs = 0, pages = 0
        for resource in ["CommonSettingsDialogs", "TypeSettingsDialogs", "EditSupportDialogs", "FileSafetyDialogs", "GrepDialogs", "OutlineDialogs", "PrintDialogs"] {
            guard let all = PropDialogs.load(resource) else { rows.append("\(resource) 读不了"); continue }
            for d in all.pages + (all.dialogs ?? []) {
                let page = PropPage(definition: d); pages += 1
                func height(_ c: PropDialogs.Control) -> Double { c.kind == "combo" ? 12 : c.frame[3] }
                for x in d.controls where x.kind == "label" && !(x.text ?? "").isEmpty && !(x.text ?? "").contains("\n") {
                    guard let label = page.label(x.text!) ?? page.control(x.id) as? NSTextField, let cell = label.cell else { continue }
                    let middle = x.has("center") ? x.frame[1] + x.frame[3] / 2 : x.frame[1] + 4
                    let near = d.controls.filter { y in
                        guard ["edit", "combo", "button", "check", "radio", "hotkey"].contains(y.kind), y.frame[2] > 0, abs(y.frame[1] + height(y) / 2 - middle) <= 2 else { return false }
                        let gap = max(y.frame[0] - (x.frame[0] + x.frame[2]), x.frame[0] - (y.frame[0] + y.frame[2])); return gap > -3 && gap < 25
                    }
                    guard let y = near.min(by: { abs($0.frame[0] - x.frame[0]) < abs($1.frame[0] - x.frame[0]) }), let other = page.control(y.id), other.superview != nil else { continue }
                    let text = page.view.convert(label.bounds, from: label), tall = min(cell.cellSize(forBounds: NSRect(x: 0, y: 0, width: text.width, height: 10_000)).height, text.height)
                    let delta = text.minY + tall / 2 - page.view.convert(other.bounds, from: other).midY; pairs += 1
                    if abs(delta) > 3 { rows.append("\(d.name.isEmpty ? d.dialog : d.name)「\(x.text!.prefix(14))」↔ \(y.id.replacingOccurrences(of: "IDC_", with: "")) \(delta > 0 ? "低" : "高")\(String(format: "%.1f", abs(delta)))") }
                }
            }
        }
        rec("S193 全部对话框：说明文字和旁边的控件是不是一样高", "差 3 点以内", "\(pages) 页 \(pairs) 组，不对的 \(rows.count) 组：" + rows.joined(separator: "；"), rows.isEmpty ? true : nil)
    }

    // MARK: S195 でたらめな命令のあとの残像

    private struct Shot8 { var pixels: [UInt32], width: Int, height: Int }

    /// この窓口だけの、画面に出ている絵（合成された後。2 倍の画素。MiniMapRedrawTests.captureMap と同じ方法）
    private func captured(_ window: NSWindow) -> Shot8? {
        typealias Capture = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage") else { return nil }
        guard let image = unsafeBitCast(symbol, to: Capture.self)(.null, 8, UInt32(window.windowNumber), 1 | 8)?.takeRetainedValue(), image.width > 1, image.height > 1 else { return nil }
        var pixels = [UInt32](repeating: 0, count: image.width * image.height)
        let ok = pixels.withUnsafeMutableBytes { bytes -> Bool in
            guard let context = CGContext(data: bytes.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
                                          space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height)); return true
        }
        return ok ? Shot8(pixels: pixels, width: image.width, height: image.height) : nil
    }

    /// 2 回続けて同じになるまで待ってから撮る（画面に出るのが遅れて違って見えるのを防ぐ）
    private func settled(_ window: NSWindow) -> Shot8? {
        var last: Shot8?
        for _ in 0..<25 {
            window.displayIfNeeded(); CATransaction.flush(); spin(0.025)
            guard let now = captured(window) else { return nil }
            if let old = last, old.width == now.width, old.height == now.height, memcmp(old.pixels, now.pixels, now.pixels.count * 4) == 0 { return now }
            last = now
        }
        return nil	// 動き続けている
    }

    /// 違う点の数と範囲（左上が原点の点。mask の中は数えない）
    private func unlike(_ a: Shot8, _ b: Shot8, scale: CGFloat, mask: [NSRect]) -> (count: Int, box: NSRect) {
        var count = 0, x0 = Int.max, x1 = -1, y0 = Int.max, y1 = -1
        a.pixels.withUnsafeBufferPointer { p in b.pixels.withUnsafeBufferPointer { q in
            for y in 0..<a.height {
                let i = y * a.width
                if memcmp(p.baseAddress! + i, q.baseAddress! + i, a.width * 4) == 0 { continue }
                let hidden = mask.filter { $0.minY * scale <= CGFloat(y) && CGFloat(y) < $0.maxY * scale }
                for x in 0..<a.width where p[i + x] != q[i + x] {
                    let u = p[i + x], v = q[i + x]
                    let far = max(abs(Int(u & 255) - Int(v & 255)), abs(Int(u >> 8 & 255) - Int(v >> 8 & 255)), abs(Int(u >> 16 & 255) - Int(v >> 16 & 255)))
                    if far <= 24 || hidden.contains(where: { $0.minX * scale <= CGFloat(x) && CGFloat(x) < $0.maxX * scale }) { continue }
                    count += 1; x0 = min(x0, x); x1 = max(x1, x); y0 = min(y0, y); y1 = max(y1, y)
                }
            }
        } }
        return count == 0 ? (0, .zero) : (count, NSRect(x: CGFloat(x0) / scale, y: CGFloat(y0) / scale, width: CGFloat(x1 - x0 + 1) / scale, height: CGFloat(y1 - y0 + 1) / scale))
    }

    private func savePNG(_ shot: Shot8, _ name: String) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("probe8-shots")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var pixels = shot.pixels
        pixels.withUnsafeMutableBytes { bytes in
            guard let image = CGContext(data: bytes.baseAddress, width: shot.width, height: shot.height, bitsPerComponent: 8, bytesPerRow: shot.width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.makeImage() else { return }
            try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent(name + ".png"))
        }
    }

    /// メニューの命令（終了・閉じる・ダイアログ・ほかの App・ファイルを選ぶものを除く）とキー・マウス・スクロールをでたらめに送り、
    /// 1 回ごと（ときどき数回ごと）に「今の画面」と「全部描き直した画面」を比べる。前半は分割なし（窓口どうしの S128 に邪魔されない）、後半は分割あり。
    /// 落ちたときは最後の操作が <一時フォルダー>/probe8-commands.txt に残る。違った画面は <一時フォルダー>/probe8-shots/s195-*
    /// PROBE8_LOOKS=1：表示の設定（色ごとの表示・太字・下線、折り返し、禁則、行番号、行間、指定桁縦線、背景画像、ミニマップなど）も文書ごとにでたらめに変える（S281）
    /// PROBE8_PINCH=1：ピンチの拡大・縮小も混ぜる。PROBE8_SPLIT=0・1：分割なし・ありを決める
    /// PROBE8_SKIP_KNOWN=1：もう分かっている違い（ミニマップの範囲 S212、固定の背景画像 S281、保存後の行番号 S214、分割 S128、インクリメンタルサーチ S282、消えていくメッセージ、最後のページの先でのピンチ S385）が出ないようにして、ほかの違いだけを探す
    private var skipsKnown: Bool { ProcessInfo.processInfo.environment["PROBE8_SKIP_KNOWN"] != nil }
    private func randomLooks(_ ext: String, _ picture: URL, _ r: inout Rand) -> (said: String, undo: () -> Void) {
        func on() -> String { Bool.random(using: &r) ? "1" : "0" }
        func hex() -> String { String(format: "%06x", Int.random(in: 0...0xFFFFFF, using: &r)) }
        func few(_ range: ClosedRange<Int>) -> String { "\(Int.random(in: range, using: &r))" }
        var type: [String: String] = [:], common: [String: String] = [:]
        let number = ["txt": 1, "cpp": 2, "html": 3, "py": 13][ext]!, t = Ini.type(number), c = Ini.common
        // nInts：1 折り返し桁数・2 文字の間隔・3 TAB の幅・7 行番号の種類・8 行番号の区切り・9 英文ワードラップ
        var ints = (t.string("nInts") ?? "").split(separator: ",").map(String.init); func int(_ i: Int, _ v: String) { if i < ints.count { ints[i] = v; type["nInts"] = ints.joined(separator: ",") } }
        for k in ["BRC", "CAR", "CBK", "CMT", "CTL", "CVL", "EBK", "EOF", "EOL", "FND", "IME", "KW1", "LNO", "MOD", "MRK", "NOT", "NUM", "RAP", "RUL", "SPC", "SQT", "TAB", "UND", "URL", "VER", "WQT", "ZEN"] where Int.random(in: 0..<3, using: &r) == 0 {
            type["C[\(k)]"] = "\(Int.random(in: 0..<3, using: &r) == 0 ? "0" : "1"),\(on()),\(hex()),\(Bool.random(using: &r) ? "f0fbff" : hex()),\(on())"
        }
        if on() == "1" { type["nTextWrapMethod"] = few(0...2); int(1, few(12...90)); int(9, on()); for k in ["bKinsokuHead", "bKinsokuTail", "bKinsokuRet", "bKinsokuKuto", "bKinsokuHide"] { type[k] = on() }; type["nIndentLayout"] = few(0...2) }
        if on() == "1" { type["nLineSpace"] = few(0...12); int(2, few(0...4)); int(3, few(1...9)); type["bTabArrow"] = few(0...2) }
        if on() == "1" { int(7, on()); int(8, few(0...2)); type["nLineNumWidth"] = few(2...6) }
        if on() == "1" { type["nVertLineIdx1"] = few(1...60); type["C[VER]"] = "1,0,ff0000,f0fbff,0"; type["nNoteLineOffset"] = few(0...8) }
        if Int.random(in: 0..<4, using: &r) == 0 { type["bgImgPath"] = picture.path; type["bgImgPos"] = few(0...8); for k in ["bgImgRepeartX", "bgImgRepeartY", "bgImgScrollX", "bgImgScrollY"] { type[k] = on() }; type["bgImgPosOffsetX"] = few(-40...40); type["bgImgPosOffsetY"] = few(-40...40); type["bgImgOpacity"] = few(40...255) }
        if on() == "1" { common["bDispMiniMap"] = on(); common["nRulerHeight"] = few(8...30); common["nRulerBottomSpace"] = few(0...12); common["nLineNumberRightSpace"] = few(0...20); common["nCaretType"] = on() }
        if on() == "1" { int(11, few(0...2)); int(6, few(0...1)) }	// TSV・CSV モード、文字列の種類
        if skipsKnown { common["bDispMiniMap"] = "0"; if type["bgImgPath"] != nil { type["bgImgScrollX"] = "1"; type["bgImgScrollY"] = "1" } }
        for k in (ProcessInfo.processInfo.environment["PROBE8_LOOK_DROP"] ?? "").split(separator: "|").map(String.init) { type[k] = nil; common[k] = nil }	// 見つかった種で、どの設定が関係しているかを絞るとき：これらは変えない
        let oldT = type.keys.map { ($0, t.string($0)) }, oldC = common.keys.map { ($0, c.string($0)) }
        for (k, v) in type { t.set(k, v) }; for (k, v) in common { c.set(k, v) }
        let missing = oldT.filter { $0.1 == nil }.map(\.0) + oldC.filter { $0.1 == nil }.map(\.0); if !missing.isEmpty { print("設定にない名前：\(missing)") }
        return ((type.map { "\($0.key)=\($0.value)" } + common.map { "\($0.key)=\($0.value)" }).sorted().joined(separator: ";"), { for (k, v) in oldT { if let v { t.set(k, v) } }; for (k, v) in oldC { if let v { c.set(k, v) } } })
    }

    func testS195_RandomCommandsResidue() throws {
        let looks = ProcessInfo.processInfo.environment["PROBE8_LOOKS"] != nil, pinches = ProcessInfo.processInfo.environment["PROBE8_PINCH"] != nil, picture = try dragPicture()
        let limit = Double(ProcessInfo.processInfo.environment["PROBE8_SECONDS"] ?? "") ?? 150
        let quiet = Quiet("S195 随机命令后的残影", limit: limit + 90), blinks = EditorTextView.caretBlinks
        EditorTextView.caretBlinks = { _ in false }
        defer { quiet.end(); EditorTextView.caretBlinks = blinks }
        let log = FileManager.default.temporaryDirectory.appendingPathComponent("probe8-commands.txt"), none = NSRange(location: NSNotFound, length: 0)
        print("S195 最後の操作：\(log.path)")
        let shots = FileManager.default.temporaryDirectory.appendingPathComponent("probe8-shots")
        for old in (try? FileManager.default.contentsOfDirectory(at: shots, includingPropertiesForKeys: nil)) ?? [] where old.lastPathComponent.hasPrefix("s195-") { try? FileManager.default.removeItem(at: old) }
        let deny = Set([30101, 30102, 30104, 30105, 30107, 30108, 30109, 30110, 30120, 30122, 30150, 30151, 30152, 30162, 30180, 30185, 30190, 30191, 30194, 30195, 30196, 30282, 30283, 30285, 30792, 30870, 30880, 30901, 30904, 30908, 30910, 30911,
                        30912, 30913, 30920, 30930, 30931, 30940, 30941, 30944, 30945, 30946, 30950, 30974, 30976, 30977, 30990, 31010, 31112, 31113, 31120, 31250, 31251, 31252, 31253, 31254, 31320, 31321, 31336, 31337, 31340, 31341, 31351, 31370, 31380,
                        31388, 31389, 31390, 31440, 31441, 31445, 31455, 32821] + Array(30111...30119) + Array(31110...31119) + Array(32000...32018) + (skipsKnown ? [30103, 30121, 31104] + Array(30980...30986) : [])
                       + (skipsKnown && pinches ? [30360, 30361, 30362] : [])	// S385：最後のページより先を見せているときのピンチは落ちる
                      
                       + (ProcessInfo.processInfo.processName == "unit" ? [31334] : []))	// host.sh では「常に手前に表示」をしない（デスクトップの下に置いた窓口が、本物の画面の手前に出てくる）
        let splits = [31310, 31311, 31312]
        let codes = (Array(CommandTable.selectors.keys) + Array(EditorTextView.cursorCommands.keys) + Array(30385...30392)).filter { !deny.contains($0) && !splits.contains($0) }.sorted()
        let texts = ["a", "あ", "漢字", "😀", "\n", "\t", " ", "(", "{", "}", "/*", "*/", "\"", "//", "e\u{301}", "　", "int ", "http://a.invalid/"]
        let pieces = ["int main(void) {", "\treturn 0; // 終わり", "}", "/* コメント", "   続き */", "漢字かな交じり文です。", "", "\"文字列\" + 'c'", "abc def ghi", "　全角空白", "0x1F + 12.5", "https://example.invalid/a?b=c", "😀 絵文字 𠮷", "a", String(repeating: "long word ", count: 24), "if (a[1] == b(2)) { c(); }"]
        let start = Date()
        var seed = UInt64(ProcessInfo.processInfo.environment["PROBE8_SEED"] ?? "") ?? 1, checks = 0, moving = 0, steps = 0, found: [String: (n: Int, first: String)] = [:], left: [String: Int] = [:], used = Set<Int>(), bad: [String] = []
        while Date().timeIntervalSince(start) < limit {
            try autoreleasepool {
                var r = Rand(s: seed &+ 90_000_000)
                let forced = ProcessInfo.processInfo.environment["PROBE8_SPLIT"], split = forced.map { $0 == "1" } ?? (!skipsKnown && Date().timeIntervalSince(start) > limit * 0.65)	// PROBE8_SPLIT=0・1：分割あり・なしを決める（見つかった種をもう一度動かすとき）
                // PROBE8_SHORT=1：窓口に収まる短い文書＋窓口より少しだけ広い行（第 9 次の S388。AppKit が文書全部の絵を取っておく大きさ）
                let short = ProcessInfo.processInfo.environment["PROBE8_SHORT"] != nil
                var lines0 = (0..<Int.random(in: short ? 3...14 : 3...90, using: &r)).map { _ in pieces.randomElement(using: &r)! }
                if short { lines0 = lines0.map { String($0.prefix(40)) }; for _ in 0..<Int.random(in: 1...2, using: &r) { let k = Int.random(in: 0..<lines0.count, using: &r), n = Int.random(in: 40...140, using: &r); lines0[k] += String(repeating: ["abc ", "字", "x"].randomElement(using: &r)!, count: 200).prefix(n) } }
                let ext = ["txt", "cpp", "cpp", "html", "py"].randomElement(using: &r)!, look = looks ? randomLooks(ext, picture, &r) : ("", {})
                defer { look.1() }
                let url = try write("c\(seed).\(ext)", lines0.joined(separator: "\n") + (Bool.random(using: &r) ? "\n" : ""))
                guard let (document, view) = try? open(url), let controller = document.editorWindowController, let window = controller.window else { seed += 1; return }
                /// 窓口の幅：short のときは、文書より 10〜250 点だけ狭く
                func windowWidth() -> Int { short ? min(1500, max(420, Int(view.frame.width) - Int.random(in: 10...250, using: &r))) : Int.random(in: 420...1000, using: &r) }
                if short { window.setFrame(NSRect(x: 60, y: 200, width: 420, height: 400), display: true) }
                window.setFrame(NSRect(x: 60, y: 200, width: windowWidth(), height: Int.random(in: 260...720, using: &r)), display: true)
                if window.alphaValue == 0 { window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) - 8); window.alphaValue = 1 }	// host.sh で動かすとき：デスクトップの下に置いて撮る（透明のままでは何も写らない）
                _ = JSMacroRunner(view: view, source: "Editor.SearchNext('\(["a", "i", "漢", "(", "word"].randomElement(using: &r)!)', 0);", path: workDir.appendingPathComponent("m.js").path).run()
                FileManager.default.createFile(atPath: log.path, contents: Data("seed \(seed)\n".utf8))
                let handle = try? FileHandle(forWritingTo: log)
                handle?.seekToEndOfFile()
                defer { try? handle?.close() }
                var lines: [String] = [], since: [String] = []
                let traces = ProcessInfo.processInfo.environment["PROBE8_TRACE"] != nil	// PROBE8_TRACE=1：1 手ごとの見えている範囲（その手の前）・文書の大きさ・倍率
                func note(_ what: String) {
                    lines.append(what); since.append(what); steps += 1; quiet.current = "seed \(seed)：" + lines.suffix(6).joined(separator: " → "); handle?.write(Data((what + "\n").utf8))
                    if traces { let q = view.visibleRect; print("  種 \(seed) \(what)：見えている \(q.minX),\(q.minY) \(q.width)×\(q.height)、文書 \(view.frame.width)×\(view.frame.height)、行 \(view.lineHeight)、倍率 \(controller.pinchZoom.zoom)、先に描いてある \(view.preparedContentRect.minY)〜\(view.preparedContentRect.maxY)") }
                }
                if traces { print("種 \(seed) \(ext) \(look.0)"); let copy = FileManager.default.temporaryDirectory.appendingPathComponent("s195-\(seed).\(ext)"); try? FileManager.default.removeItem(at: copy); try? FileManager.default.copyItem(at: url, to: copy) }
                func redraw(_ v: NSView) { v.needsDisplay = true; v.subviews.forEach(redraw) }
                func scrollers(_ v: NSView) -> [NSRect] {
                    let own: [NSRect] = v is NSScroller ? [{ let f = v.convert(v.bounds, to: nil); return NSRect(x: f.minX, y: window.frame.height - f.maxY, width: f.width, height: f.height) }()] : []
                    return own + v.subviews.flatMap(scrollers)
                }
                _ = settled(window); if let root = window.contentView { redraw(root) }; _ = settled(window)
                for _ in 0..<Int.random(in: 15...50, using: &r) {
                    for _ in 0..<(Int.random(in: 0..<4, using: &r) == 0 ? Int.random(in: 2...5, using: &r) : 1) {
                        let pane = controller.panes.filter { !($0.enclosingScrollView?.isHidden ?? true) }.randomElement(using: &r) ?? view, d = document.editor
                        switch short && Int.random(in: 0..<4, using: &r) == 0 ? 18 : Int.random(in: 0..<(pinches ? 22 : 20), using: &r) {
                        case 0..<11:
                            let code = split && Int.random(in: 0..<8, using: &r) == 0 ? splits.randomElement(using: &r)! : codes.randomElement(using: &r)!
                            note("命令 \(code)"); used.insert(code); CommandTable.perform(code, from: pane)
                        case 11..<13: let text = texts.randomElement(using: &r)!; note("打字 \(text.debugDescription)"); pane.insertText(text, replacementRange: none)
                        case 13: let text = ["か", "漢字変換", ""].randomElement(using: &r)!; note("变换中 \(text)"); pane.setMarkedText(text, selectedRange: NSRange(location: text.utf16.count, length: 0), replacementRange: none)
                        case 14..<16:
                            let line = Int.random(in: 0...max(0, d.lineCount - 1), using: &r), column = d.lineCount == 0 ? 0 : Int.random(in: 0...min(short ? 400 : 60, d.lineLength(at: line)), using: &r); note("光标 \(line),\(column)")
                            pane.clearSelection(); pane.setCaret(pos(line, column))
                        case 16..<18:
                            let box = pane.visibleRect, clicks = [1, 1, 2, 3].randomElement(using: &r)!, flag = [NSEvent.ModifierFlags(), [], .shift, .option].randomElement(using: &r)!
                            func point() -> NSPoint { NSPoint(x: box.minX + CGFloat.random(in: 0...max(1, box.width), using: &r), y: box.minY + CGFloat.random(in: 0...max(1, box.height), using: &r)) }
                            let down = point(), up = Bool.random(using: &r) ? down : point(); note("鼠标 \(Int(down.x)),\(Int(down.y)) → \(Int(up.x)),\(Int(up.y)) ×\(clicks) \(flag.rawValue)")
                            pane.mouseDown(with: mouse(.leftMouseDown, pane, down, clicks: clicks, flags: flag)); if up != down { pane.mouseDragged(with: mouse(.leftMouseDragged, pane, up, clicks: clicks, flags: flag)) }
                            pane.mouseUp(with: mouse(.leftMouseUp, pane, up, clicks: clicks, flags: flag))
                        case 18:
                            let x = Int32.random(in: short ? -400...400 : -200...200, using: &r), y = short ? 0 : Int32.random(in: -500...500, using: &r); note("滚动 \(x),\(y)")
                            if let cg = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: y, wheel2: x, wheel3: 0), let event = NSEvent(cgEvent: cg) { pane.scrollWheel(with: event) }
                        case 19:
                            let size = NSSize(width: windowWidth(), height: Int.random(in: 260...720, using: &r)); note("窗口 \(Int(size.width))×\(Int(size.height))")
                            window.setFrame(NSRect(origin: window.frame.origin, size: size), display: true)
                        default:	// PROBE8_PINCH=1：ピンチで拡大・縮小（指を離すまで）
                            let amount = CGFloat.random(in: -0.12...0.15, using: &r), count = Int.random(in: 2...10, using: &r), box = pane.visibleRect
                            let at = pane.convert(NSPoint(x: box.minX + CGFloat.random(in: 0...max(1, box.width), using: &r), y: box.minY + CGFloat.random(in: 0...max(1, box.height), using: &r)), to: nil)
                            for k in 0...count { controller.pinch(in: pane, by: k == count ? 0 : amount, phase: k == 0 ? .began : k == count ? .ended : .changed, at: at); if Bool.random(using: &r) { window.displayIfNeeded() } }
                            note("捏合 → \(Int((controller.pinchZoom.zoom * 100).rounded())) %")
                        }
                    }
                    guard let root = window.contentView, let now = settled(window) else { moving += 1; since = []; continue }
                    redraw(root)
                    guard let full = settled(window), full.width == now.width, full.height == now.height else { moving += 1; since = []; continue }
                    checks += 1
                    let scale = CGFloat(now.width) / max(1, window.frame.width), diff = unlike(now, full, scale: scale, mask: scrollers(root))
                    if traces { print("    比べた：左端 \(Int(view.visibleRect.minX))、違う点 \(diff.count)") }
                    let hit = root.superview?.hitTest(NSPoint(x: diff.box.midX, y: window.frame.height - diff.box.midY)), place = hit.map { "\(type(of: $0))" } ?? "?"
                    if diff.count > 30, !(skipsKnown && place.contains("TextField")) {
                        let key = (since.count == 1 ? since[0].components(separatedBy: " ").prefix(2).joined(separator: " ") : "几个操作") + (split ? "（分割）" : "") + " @\(place)"
                        if found[key] == nil {
                            let name = "s195-\(found.count)"; savePNG(now, name + "-a"); savePNG(full, name + "-b"); if looks { print("\(name) の設定：\(look.0)") }
                            found[key] = (0, "\(name) 差 \(diff.count) 点 \(Int(diff.box.minX)),\(Int(diff.box.minY)) \(Int(diff.box.width))×\(Int(diff.box.height)) 种子 \(seed)：" + (since.count == 1 ? lines.suffix(5) : since[...]).joined(separator: " → "))
                        }
                        found[key]!.n += 1
                    }
                    since = []
                    if document.editor.textLength > 100_000 { break }
                }
                view.unmarkText(); let p = view.caret
                if p.line > document.editor.lineCount { bad.append("光标在文件外 " + quiet.current) }
                document.updateChangeCount(.changeCleared); document.close(); documents.removeAll { $0 === document }; EditorTextView.resetFont(); spin(0.05)
                for w in NSApp.windows where w.isVisible { left["\(type(of: w)) 「\(w.title)」", default: 0] += 1 }
            }
            seed += 1
        }
        rec("S195 随机命令后的残影", "每次操作后的画面和全部重画的一样；关掉文件后没有留下窗口；不闪退", "比较 \(checks) 次（\(steps) 个操作、\(seed - 1) 个文件、用到的命令 \(used.count)/\(codes.count + 3) 种），不一样的种类 \(found.count)，一直在动没能比较 \(moving) 次，留下的窗口 \(left.count) 种，出现过的对话框 \(quiet.modals.count)", checks > 0 && found.isEmpty && left.isEmpty && bad.isEmpty)
        for (k, v) in found.sorted(by: { $0.value.n > $1.value.n }).prefix(40) { rec("S195 残影：\(k)", "没有", "\(v.n) 次；\(v.first)", false) }
        for (k, v) in left.sorted(by: { $0.value > $1.value }).prefix(10) { rec("S195 关掉文件后留下的窗口：\(k)", "没有", "\(v) 次", false) }
        for b in bad.prefix(6) { rec("S195 不对的", "没有", b, false) }
        for (k, v) in quiet.modals.prefix(12) { rec("S195 出现过的对话框：\(k)", "记录", v, nil) }
    }

    // MARK: S200 特別な文字の見た目

    /// S200：濁点が分かれた仮名（macOS のファイル名をコピーすると入る）・結合文字・絵文字の組み合わせ・異体字・アラビア文字・タイ文字・罫線など。
    /// 1 行ずつ描いて絵を <一時フォルダー>/probe8-shots/s200-*.png に残し、1 字ごとの桁の幅も書き出す。選択したとき（反転）も撮る
    func testS200_SpecialTextLook() throws {
        let samples: [(String, String)] = [
            ("合成ずみ", "ガギグ がぎぐ パピプ é ö ñ"),
            ("分かれた濁点", "ガギグ がぎぐ パピプ é ö ñ".decomposedStringWithCanonicalMapping),
            ("ハングル", "한국어 → " + "한국어".decomposedStringWithCanonicalMapping),
            ("絵文字", "😀 👨‍👩‍👧‍👦 🇯🇵 👍🏽 ❤️ ☺︎ 1️⃣ 🏳️‍🌈 ✂️ ☎"),
            ("異体字", "葛\u{E0100} 葛\u{E0101} 辻\u{E0100} 辻\u{E0101} 邉\u{E0102} 𠮷野家 𩸽"),
            ("アラビア・ヘブライ", "abc السلام عليكم def שלום עולם ghi"),
            ("タイ・ヒンディー", "สวัสดีครับ ที่นี่ नमस्ते हिन्दी வணக்கம்"),
            ("半角カナ・全角英数", "ｶﾞｷﾞｸﾞﾊﾟ ＡＢＣ１２３ “引用” ‘引用’ — … ～ ￥ ¥ \\"),
            ("罫線", "┌─┬─┐ │あ│い│ └─┴─┘ ┏━┓ █▓▒░▀▄ ╭─╮"),
            ("記号", "→←↑↓⇒⇔↔ ∀∃∑√∞≒≠≦≧ ①②③ ㈱㍿㌔ ℃ № ℡ ★☆●○◎ ※〒"),
            ("見えない字", "a\u{200B}b\u{200C}c\u{200D}d\u{FEFF}e\u{AD}f\u{A0}g\u{2003}h\u{3000}i\u{2060}j"),
            ("制御文字", "a\u{1}b\u{2}c\u{1B}d\u{7F}e\u{80}f\u{9F}g"),
            ("ギリシャ・キリル", "αβγΩ АБВгд ÄÖÜß çñø Œœ ŞŁĐ"),
        ]
        let text = samples.map { "\($0.1)|" }.joined(separator: "\n") + "\n"
        let (d, v) = try open(try write("s200.txt", text)), window = try XCTUnwrap(d.editorWindowController?.window)
        window.setFrame(NSRect(x: 40, y: 200, width: 760, height: 420), display: true); spin(0.3)
        if let shot = settled(window) { savePNG(shot, "s200-文字") }
        v.selectAll(nil); spin(0.2)
        if let shot = settled(window) { savePNG(shot, "s200-全部选中") }
        v.clearSelection()
        for (i, sample) in samples.enumerated() {
            let row = v.row(i), s = row.text, w = v.charWidth; var out: [String] = [], total: CGFloat = 0
            for k in 0..<s.length where k + 1 < row.xs.count {
                let cell = (row.xs[k + 1] - row.xs[k]) / w, c = s.character(at: k); total += cell
                out.append(String(format: "%@%.4g", c >= 0x21 && c < 0x7F ? String(UnicodeScalar(UInt8(c))) : String(format: "%04X:", c), cell))
            }
            // 1 字ずつ右へ動かしたときのキャレットの位置（止まるところ）
            var stops: [Int] = []; v.setCaret(pos(i, 0)); for _ in 0..<(s.length + 2) { stops.append(v.caret.column); if v.caret.line != i || v.caret.column >= s.length { break }; v.doCommand(by: #selector(NSResponder.moveRight(_:))) }
            rec("S200 \(sample.0)", "每个字占 1 或 2 格，画出来不重叠、不缺", "\(s.length) 单元 共 \(String(format: "%.4g", total)) 格：\(out.joined(separator: " ")) ／ → 键停的地方 \(stops.map(String.init).joined(separator: ","))", nil)
        }
    }

    // MARK: S201・S202

    private func find8(_ id: String, _ window: NSWindow?) -> NSView? {
        func all(_ v: NSView) -> [NSView] { [v] + v.subviews.flatMap(all) }
        return window?.contentView.flatMap { all($0).first { $0.accessibilityIdentifier() == id } }
    }

    private func esc8(_ s: String) -> String { s.unicodeScalars.map { $0 == "\r" ? "\\r" : $0 == "\n" ? "\\n" : String($0) }.joined() }

    /// ⌘V と同じ道（NSTextView の readSelection）で、自分だけの名前つきペーストボードから入力欄に貼り付ける。用户的剪贴板不碰
    private func paste8(_ s: String, into id: String, of window: NSWindow?) -> String {
        guard let field = find8(id, window) as? NSTextField else { return "没有 \(id)" }
        let pb = NSPasteboard(name: .init("jp.sakura-editor.probe8")); defer { pb.releaseGlobally() }
        pb.clearContents(); pb.setString(s, forType: .string)
        window?.makeFirstResponder(field)
        guard let e = field.currentEditor() as? NSTextView else { return "没有编辑栏" }
        e.selectAll(nil); _ = e.readSelection(from: pb, type: .string)
        return esc8(field.stringValue)
    }

    /// S201：改行を含む文字列を「検索」「置換」の欄に貼り付ける（原版の 1 行の欄は最初の改行の前までしか入らない）
    func testS201_FieldNewline() throws {
        var messages: [String] = []
        let savedHandler = EditorTextView.messageHandler; defer { EditorTextView.messageHandler = savedHandler }
        EditorTextView.messageHandler = { messages.append($0 ?? "（beep）") }
        let source = "abc def\nxyz abc\nabc\nend\n"
        for (n, s, want) in [("行ごとコピーした 1 行（LF）", "xyz abc\n", "xyz abc"), ("行ごとコピーした 1 行（CRLF のファイルから）", "xyz abc\r\n", "xyz abc"), ("2 行", "abc def\nxyz abc", "abc def"), ("改行なし（对照）", "xyz abc", "xyz abc")] {
            let (_, view) = try open(write("s201.txt", source)); messages = []
            view.showFindPanel(nil); let panel = try XCTUnwrap(view.findPanel)
            let field = paste8(s, into: "findText", of: panel.window); panel.searchNext(nil); spin(0.1)
            let picked = view.selectedRange().length > 0 ? esc8(view.attributedSubstring(forProposedRange: view.selectedRange(), actualRange: nil)?.string ?? "?") : "（没选中）"
            rec("S201 検索：\(n)", "栏里是 \(want)，找到并选中 \(want)", "栏里=[\(field)] 选中=[\(picked)] 消息=\(messages)", field == want && picked == want); panel.close()
        }
        for (n, a, b, want) in [("置換前に改行", "abc\n", "X", "X def\nxyz X\nX\nend\n"), ("置換後に改行", "abc", "X\n", "X def\nxyz X\nX\nend\n"), ("改行なし（对照）", "abc", "X", "X def\nxyz X\nX\nend\n")] {
            let (document, view) = try open(write("s201r.txt", source)); messages = []
            view.showReplacePanel(nil); let panel = try XCTUnwrap(view.replacePanel)
            let f1 = paste8(a, into: "replaceText", of: panel.window), f2 = paste8(b, into: "replaceText2", of: panel.window); panel.replaceAll(nil); spin(0.1)
            let t = esc8((0..<document.editor.lineCount).map { document.editor.line(at: $0) }.joined(separator: "\n"))
            rec("S201 すべて置換：\(n)", "结果 \(esc8(want))", "栏里=[\(f1)]→[\(f2)] 结果=[\(t)] 消息=\(messages)", t == esc8(want) || t + "\\n" == esc8(want)); panel.close()
        }
    }

    /// S202：保存した後も閉じるボタンの「変更あり」の点（NSWindow.isDocumentEdited）が残るか
    func testS202_EditedMark() throws {
        let (document, view) = try open(write("s202.txt", "first\nsecond\n")); let window = try XCTUnwrap(view.window)
        func state(_ n: String, _ want: Bool) { rec("S202 \(n)", "点=\(want)", "点=\(window.isDocumentEdited) 文档改过=\(document.isDocumentEdited) 标题=\(window.title)", window.isDocumentEdited == want) }
        state("打开后", false)
        view.insertText("A", replacementRange: NSRange(location: NSNotFound, length: 0)); spin(0.3); state("打字后", true)
        document.save(nil); spin(1); state("上書き保存后 1 秒", false); spin(3); state("上書き保存后 4 秒", false)
        view.undo(nil); spin(0.3); state("再撤销（和保存的不同了）", true); view.redo(nil); spin(0.3); state("再重做（和保存的一样）", false)
        view.insertText("B", replacementRange: NSRange(location: NSNotFound, length: 0)); spin(0.3)
        let done = expectation(description: "save as"); document.save(to: workDir.appendingPathComponent("s202b.txt"), ofType: "public.plain-text", for: .saveAsOperation) { _ in done.fulfill() }
        wait(for: [done], timeout: 10); spin(1); state("名前を付けて保存后", false)
        view.insertText("C", replacementRange: NSRange(location: NSNotFound, length: 0)); spin(0.3); _ = CommandTable.perform(30120, from: view); spin(1)
        // この環境では保存されない（共用の文書管理が App のものではない）ことがある：そのときは testU39 で見る
        if document.isDocumentEdited { rec("S202 すべて上書き保存后", "点=false", "这个环境里没有保存，看 testU39", nil) } else { state("すべて上書き保存后", false) }
    }

    /// S195（PROBE8_LOOKS）の背景画像に使う絵
    private func dragPicture() throws -> URL {
        let rep = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 240, pixelsHigh: 180, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSGradient(starting: .systemPink, ending: .systemTeal)?.draw(in: NSRect(x: 0, y: 0, width: 240, height: 180), angle: 45); NSColor.black.setFill(); NSBezierPath(ovalIn: NSRect(x: 20, y: 20, width: 60, height: 60)).fill()
        NSGraphicsContext.restoreGraphicsState()
        let url = workDir.appendingPathComponent("back.png"); try rep.representation(using: .png, properties: [:])?.write(to: url); return url
    }
}
