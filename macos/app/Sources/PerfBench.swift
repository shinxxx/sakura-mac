// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import Darwin
import EditorBridge

/// 性能测量（性能优化第 1 步。macos/docs/performance.md、macos/tools/perf/run-perf.sh）。
///
/// 用 `-SakuraUITesting YES -SakuraPerfBench 场面` 启动时（设置在临时目录，不碰用户的设置），App 自己操作自己、量时间，
/// 每个结果在标准输出打一行 `[PERF] {JSON}`，做完就结束。普通启动时什么也不做。
///
/// 量的是「主线程从收到输入到画完、回到空闲」的时间（实行循环醒来 → 睡下的一段，包括输入的处理、排版、绘制、提交给窗口服务器）：
/// - first：输入之后到画面画完、回到空闲的时间。这一帧画到屏幕上要的时间（目标：P95 < 16 ms，最差 < 33 ms）
/// - busy ：输入之后 40 ms 里主线程忙的时间的合计（后面慢半拍的更新也算进去）
/// 窗口服务器合成、显示器刷新的时间在 App 外面，不算在内。
///
/// 场面：prepare（做测试用的文件）、startup、typing、typing-long、scroll、windows50、large1m、large5m，
/// 和性能第 7 步加的 split、wrap1m、tools、encodings、drag、soak、stall（PerfBenchMore.swift）。
/// 文件做在沙盒的临时目录 `sakura-perf-files/`（large.txt、long.txt 与 make_perf_files.py 相同的内容）。
@MainActor
enum PerfBench {
    nonisolated static var scenario: String? {
        guard UserDefaults.standard.bool(forKey: "SakuraUITesting") else { return nil }
        return UserDefaults.standard.string(forKey: "SakuraPerfBench")
    }

    nonisolated static var isEnabled: Bool { scenario != nil }

    // MARK: - 时间、内存、CPU

    nonisolated static func now() -> UInt64 { clock_gettime_nsec_np(CLOCK_UPTIME_RAW) }
    nonisolated static func ms(_ from: UInt64, _ to: UInt64) -> Double { to > from ? Double(to - from) / 1_000_000 : 0 }

    /// 活动监视器的「内存」（phys_footprint），MB
    nonisolated static func memoryMB() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS ? Double(info.phys_footprint) / 1_048_576 : -1
    }

    /// malloc 里正在用的・已经向系统要来的内存（MB）。两个差得多：放掉的内存还留在 malloc 手里，没有还给系统
    nonisolated static func mallocMB() -> (inUse: Double, allocated: Double) {
        var stats = malloc_statistics_t()
        malloc_zone_statistics(nil, &stats)
        return (Double(stats.size_in_use) / 1_048_576, Double(stats.size_allocated) / 1_048_576)
    }

    /// 进程用掉的 CPU 时间（用户 + 系统），毫秒
    nonisolated static func cpuTimeMs() -> Double {
        var usage = rusage()
        getrusage(RUSAGE_SELF, &usage)
        func t(_ v: timeval) -> Double { Double(v.tv_sec) * 1000 + Double(v.tv_usec) / 1000 }
        return t(usage.ru_utime) + t(usage.ru_stime)
    }

    /// 被唤醒的次数（中断 + 空闲唤醒）
    nonisolated static func wakeups() -> Double {
        var info = task_power_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_power_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_POWER_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS ? Double(info.task_interrupt_wakeups + info.task_platform_idle_wakeups) : -1
    }

    /// 进程开始的时刻到现在，毫秒（启动时间）
    nonisolated static func msSinceProcessStart() -> Double {
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.size
        guard sysctl(&mib, 4, &info, &size, nil, 0) == 0 else { return -1 }
        let start = info.kp_proc.p_un.__p_starttime
        var current = timeval()
        gettimeofday(&current, nil)
        return Double(current.tv_sec - start.tv_sec) * 1000 + Double(current.tv_usec - start.tv_usec) / 1000
    }

    // MARK: - 主线程忙的时间段

    /// 实行循环醒来 → 睡下的每一段
    final class CycleMeter {
        private var wake: UInt64 = PerfBench.now()
        private var mark: UInt64 = 0
        /// draws：到这一段结束为止编辑画面画了几次（EditorTextView.drawPasses）
        private(set) var cycles: [(start: UInt64, end: UInt64, draws: Int)] = []
        var recording = false

        init() {
            let after = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.afterWaiting.rawValue, true, CFIndex.min) { [unowned self] _, _ in
                self.wake = PerfBench.now()
            }
            let before = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.beforeWaiting.rawValue, true, CFIndex.max) { [unowned self] _, _ in
                let t = PerfBench.now()
                if self.recording { self.cycles.append((max(self.wake, self.mark), t, MainActor.assumeIsolated { EditorTextView.drawPasses })) }
                self.wake = t
            }
            CFRunLoopAddObserver(CFRunLoopGetMain(), after, .commonModes)
            CFRunLoopAddObserver(CFRunLoopGetMain(), before, .commonModes)
        }

        /// 从现在开始记
        func begin(_ t: UInt64) {
            cycles.removeAll(keepingCapacity: true)
            mark = t
            recording = true
        }

        func end() -> [(start: UInt64, end: UInt64, draws: Int)] {
            recording = false
            return cycles
        }
    }

    static let meter = CycleMeter()

    static func sleep(_ milliseconds: Double) async {
        try? await Task.sleep(nanoseconds: UInt64(milliseconds * 1_000_000))
    }

    struct Sample {
        var first: Double
        var busy: Double
        /// 性能第 7 步：每一次的线索。at：开始的时刻（进程开始后的毫秒）；draws・rows：这一次里编辑画面画了几次、一共几行；
        /// cycles：这一次里主线程忙的每一段（毫秒）；stacks：慢的一次的主线程调用栈（-SakuraPerfTrace 时）
        var at: Double = 0
        var draws = 0
        var rows = 0
        var cycles: [Double] = []
        var stacks: [[UInt]] = []
    }

    /// `-SakuraPerfTrace "通配符[,…]"`：名字对得上的项目，慢的那几次记下主线程的调用栈（PerfTrace.swift）
    static let tracePatterns: [String] = (UserDefaults.standard.string(forKey: "SakuraPerfTrace") ?? "")
        .split(separator: ",").map { String($0).trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    static let tracer: PerfStackTracer? = tracePatterns.isEmpty ? nil : PerfStackTracer()
    /// 比这个慢的一次留下调用栈（毫秒）
    static let traceThreshold = 16.0
    private static let processStartOffset: Double = msSinceProcessStart() - Double(now()) / 1_000_000

    static func traced(_ name: String) -> Bool {
        tracePatterns.contains { fnmatch($0, name, 0) == 0 }
    }

    /// 做一个操作，量 first 和 busy
    static func sample(settle: Double = 40, _ action: () -> Void) async -> Sample {
        await sleep(8)
        let draws = EditorTextView.drawPasses, rows = EditorTextView.drawnRowsForPerf
        let t0 = now()
        meter.begin(t0)
        tracer?.begin()
        action()
        await sleep(settle)
        let cycles = meter.end()
        var result: Sample
        if let head = cycles.first {
            // 画面真的画了的那一段的结束（画被推到后面的一段时也算到那里）。什么也不用画的操作是第一段的结束
            let drawn = cycles.first { $0.draws != draws } ?? head
            result = Sample(first: ms(t0, drawn.end), busy: cycles.reduce(0) { $0 + ms($1.start, $1.end) })
        } else {
            // 操作本身比 settle 还长时，这一段还没有结束：到现在为止
            let t = ms(t0, now())
            result = Sample(first: t, busy: t)
        }
        result.stacks = tracer?.end(keep: result.first > traceThreshold) ?? []
        result.at = processStartOffset + Double(t0) / 1_000_000
        result.draws = EditorTextView.drawPasses &- draws
        result.rows = EditorTextView.drawnRowsForPerf &- rows
        result.cycles = cycles.map { ms($0.start, $0.end) }.filter { $0 > 0.5 }
        return result
    }

    /// 等到主线程空闲下来（连续 quiet 毫秒没有 2 毫秒以上的活）。最多等 limit 毫秒
    static func settle(quiet: Double = 150, limit: Double = 20_000) async {
        let start = now()
        while ms(start, now()) < limit {
            meter.begin(now())
            await sleep(quiet)
            let cycles = meter.end()
            if !cycles.contains(where: { ms($0.start, $0.end) > 2 }) { return }
        }
    }

    // MARK: - 输出

    private static var outputHandle: FileHandle?
    private static var currentStep = ""

    static func emit(_ fields: [String: Any]) {
        var fields = fields
        fields["scenario"] = scenario ?? ""
        fields["t"] = Int(msSinceProcessStart())	// 进程开始后的毫秒（run-perf.sh --sample 的调用栈对得上是哪一步）
        guard let data = try? JSONSerialization.data(withJSONObject: fields, options: [.sortedKeys]),
              let json = String(data: data, encoding: .utf8) else { return }
        let line = "[PERF] \(json)\n"
        fputs(line, stdout)
        fflush(stdout)
        outputHandle?.write(Data(line.utf8))
    }

    static func value(_ name: String, _ v: Double, unit: String = "ms") {
        emit(["name": name, "value": (v * 100).rounded() / 100, "unit": unit])
    }

    static func percentile(_ sorted: [Double], _ p: Double) -> Double {
        guard !sorted.isEmpty else { return 0 }
        let rank = Int((p * Double(sorted.count)).rounded(.up)) - 1
        return sorted[min(max(0, rank), sorted.count - 1)]
    }

    static func report(_ name: String, _ values: [Double], unit: String = "ms") {
        guard !values.isEmpty else { return }
        let sorted = values.sorted()
        func r(_ v: Double) -> Double { (v * 100).rounded() / 100 }
        emit(["name": name, "unit": unit, "n": sorted.count, "p50": r(percentile(sorted, 0.5)), "p95": r(percentile(sorted, 0.95)),
              "max": r(sorted[sorted.count - 1]), "over16": sorted.filter { $0 > 16.7 }.count, "over33": sorted.filter { $0 > 33.4 }.count])
    }

    static func report(_ name: String, _ samples: [Sample]) {
        report(name + ".first", samples.map(\.first))
        report(name + ".busy", samples.map(\.busy))
        guard !samples.isEmpty else { return }
        // 性能第 7 步：每一次的数值和线索（summarize.py 收进 series.json，slow_frames.py 看慢的是哪几次）
        func r(_ v: Double) -> Double { (v * 100).rounded() / 100 }
        emit(["series": name + ".first", "values": samples.map { r($0.first) }, "at": samples.map { Int($0.at) },
              "draws": samples.map(\.draws), "rows": samples.map(\.rows), "cycles": samples.map { $0.cycles.map(r) }])
        guard traced(name + ".first") else { return }
        for (index, s) in samples.enumerated() where !s.stacks.isEmpty {
            let summary = PerfStackTracer.summarize(s.stacks)
            emit(["trace": name + ".first", "index": index, "first": r(s.first), "stacks": s.stacks.count,
                  "inclusive": summary.inclusive, "leaf": summary.leaf])
        }
    }

    static func step(_ name: String) {
        currentStep = name
        emit(["step": name])
    }

    // MARK: - 测试用的文件

    static var filesDirectory: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("sakura-perf-files")
    }

    static func file(_ name: String) -> URL { filesDirectory.appendingPathComponent(name) }

    /// large.txt 的格式的 lines 行（make_perf_files.py 相同：日文和英文、TAB、// 注释、CRLF，最后一行 needle at the end）
    static func makeLinesFile(_ url: URL, lines: Int) {
        guard !FileManager.default.fileExists(atPath: url.path) else { return }
        FileManager.default.createFile(atPath: url.path, contents: nil)
        guard let handle = try? FileHandle(forWritingTo: url) else { return }
        var data = Data()
        data.reserveCapacity(9_000_000)
        let middle = Array(": The quick brown fox ジャンプ over the lazy dog\tint x = ".utf8)
        let tail = Array("; // comment\r\n".utf8)
        for i in 0..<lines {
            let number = Array(String(i).utf8)
            if number.count < 7 { data.append(contentsOf: [UInt8](repeating: 0x30, count: 7 - number.count)) }
            data.append(contentsOf: number)
            data.append(contentsOf: middle)
            data.append(contentsOf: number)
            data.append(contentsOf: tail)
            if data.count > 8_000_000 {
                handle.write(data)
                data.removeAll(keepingCapacity: true)
            }
        }
        data.append(contentsOf: Array("needle at the end\r\n".utf8))
        handle.write(data)
        try? handle.close()
    }

    /// long.txt：一行 chars 字（make_perf_files.py 相同）
    static func makeLongLineFile(_ url: URL, chars: Int) {
        guard !FileManager.default.fileExists(atPath: url.path) else { return }
        var data = Data()
        data.reserveCapacity(chars + 6)
        let chunk = Array("abcdefghi ".utf8)
        for _ in 0..<(chars / chunk.count) { data.append(contentsOf: chunk) }
        data.append(contentsOf: Array("needle".utf8))
        try? data.write(to: url)
    }

    /// 普通的源码：code 行 C++ 风格的代码（日文注释、字符串、括号、TAB 缩进），中间夹 comment 行的多行注释
    static func sourceText(code: Int, comment: Int, seed: Int) -> String {
        var out = "// perf sample \(seed)\r\n#include <string>\r\n#include <vector>\r\n\r\n"
        var line = 4
        var index = 0
        func function() -> String {
            index += 1
            return """
            // 関数 \(index)：値を計算して返す
            static int calculate_\(seed)_\(index)(int value, const std::string& name)\r
            {\r
            \tint result = value * \(index) + 42;\t// 計算する\r
            \tif (result > 1000 && name.size() < 16) {\r
            \t\tresult -= static_cast<int>(name.size());\r
            \t\tprintf("result = %d, name = %s\\n", result, name.c_str());\r
            \t} else {\r
            \t\tfor (int i = 0; i < 10; ++i) { result += i; }\r
            \t}\r
            \treturn result;\t/* 結果 */\r
            }\r
            \r

            """.replacingOccurrences(of: "計算して返す\n", with: "計算して返す\r\n")
        }
        while line < code / 2 {
            out += function()
            line += 13
        }
        if comment > 0 {
            out += "/*\r\n"
            for i in 0..<comment {
                out += " * 長いコメントの \(i) 行目 the quick brown fox jumps over the lazy dog \"quoted\" 'x'\r\n"
            }
            out += " */\r\n"
        }
        line = code / 2
        while line < code {
            out += function()
            line += 13
        }
        out += "// end of file\r\n"
        return out
    }

    static let sourceCodeLines = 2_000
    static let sourceCommentLines = 2_000

    static func makeSourceFile(_ url: URL, code: Int, comment: Int, seed: Int) {
        guard !FileManager.default.fileExists(atPath: url.path) else { return }
        try? Data(sourceText(code: code, comment: comment, seed: seed).utf8).write(to: url)
    }

    /// 50 个窗口用的文件：普通源码 45 个（200〜5000 行），大文件 2 个（20 万行 17 MB）、100 万行 1 个、超长行 2 个
    static var manyFiles: [URL] {
        var urls = [file("source.cpp")]
        for i in 1..<45 { urls.append(file(String(format: "many/src%02d.cpp", i))) }
        urls += [file("large.txt"), file("many/large2.txt"), file("long.txt"), file("many/long2.txt"), file("1m.txt")]
        return urls
    }

    static func prepareFiles(large5m: Bool) {
        let manager = FileManager.default
        try? manager.createDirectory(at: file("many"), withIntermediateDirectories: true)
        makeSourceFile(file("source.cpp"), code: sourceCodeLines, comment: sourceCommentLines, seed: 0)
        for i in 1..<45 {
            makeSourceFile(file(String(format: "many/src%02d.cpp", i)), code: 200 + (i * 373) % 4800, comment: i % 5 == 0 ? 300 : 0, seed: i)
        }
        makeLinesFile(file("large.txt"), lines: 200_000)
        makeLinesFile(file("many/large2.txt"), lines: 200_000)
        makeLongLineFile(file("long.txt"), chars: 2_000_000)
        makeLongLineFile(file("many/long2.txt"), chars: 2_000_000)
        makeLinesFile(file("1m.txt"), lines: 1_000_000)
        if large5m { makeLinesFile(file("5m.txt"), lines: 5_000_000) }
        makeEncodingFiles()
    }

    // MARK: - 操作

    static func editorController(_ document: NSDocument?) -> EditorWindowController? {
        document?.windowControllers.lazy.compactMap { $0 as? EditorWindowController }.first
    }

    /// 打开文件，等窗口出来、画完第一屏。返回（视图，打开到画完第一屏的时间）
    static func open(_ url: URL) async -> (view: EditorTextView, ms: Double)? {
        let t0 = now()
        let document: NSDocument? = await withCheckedContinuation { continuation in
            NSDocumentController.shared.openDocument(withContentsOf: url, display: true) { document, _, error in
                if let error { emit(["error": "open failed: \(error.localizedDescription)", "file": url.lastPathComponent]) }
                continuation.resume(returning: document)
            }
        }
        guard let controller = editorController(document), let window = controller.window else { return nil }
        window.displayIfNeeded()
        CATransaction.flush()
        let elapsed = ms(t0, now())
        return (controller.textView, elapsed)
    }

    static func focus(_ view: EditorTextView) {
        NSApp.activate(ignoringOtherApps: true)
        view.window?.makeKeyAndOrderFront(nil)
        view.window?.makeFirstResponder(view)
    }

    private static let keyCodes: [Character: UInt16] = [
        "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9, "b": 11, "q": 12,
        "w": 13, "e": 14, "r": 15, "y": 16, "t": 17, "o": 31, "u": 32, "i": 34, "p": 35, "l": 37, "j": 38, "k": 40,
        "n": 45, "m": 46, " ": 49, "/": 44, "*": 28, "{": 33, "}": 30, "(": 25, ")": 29, ";": 41, "1": 18, "2": 19,
    ]

    /// 真的按键事件走的路（窗口 → keyDown → 输入法 → insertText）能不能用。不能用时直接调 insertText
    private static var keyEventsWork = true

    /// 打一个字（按键事件）
    static func type(_ character: Character, in view: EditorTextView, isRepeat: Bool = false) {
        let text = String(character)
        guard keyEventsWork, let window = view.window,
              let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                           windowNumber: window.windowNumber, context: nil, characters: text,
                                           charactersIgnoringModifiers: text, isARepeat: isRepeat, keyCode: keyCodes[character] ?? 0) else {
            view.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
            return
        }
        window.sendEvent(event)
    }

    /// 按键事件能不能把字送进文档：不能时以后都直接调 insertText（结果里记下 mode）
    static func checkKeyEvents(_ view: EditorTextView) async {
        let before = view.document.textLength
        type("a", in: view)
        await sleep(30)
        if view.document.textLength == before + 1 {
            _ = view.runKeyCommand(30222)	// F_DELETE_BACK
        } else {
            keyEventsWork = false
        }
        emit(["name": "key_event_mode", "text": keyEventsWork ? "keyDown" : "insertText"])
        await sleep(30)
    }

    static func moveCaret(_ view: EditorTextView, line: Int, column: Int = 0) {
        view.setCaret(EditorPosition(line: line, column: column))
    }

    /// 连续做 count 次，量每一次。累计超过 budget 毫秒就停（很慢的场面不拖太久）
    static func series(_ count: Int, budget: Double = 30_000, _ action: (Int) -> Void) async -> [Sample] {
        var samples: [Sample] = []
        var total = 0.0
        for i in 0..<count {
            let s = await sample { action(i) }
            samples.append(s)
            total += max(s.busy, 48)
            if total > budget { break }
        }
        return samples
    }

    static let letters: [Character] = Array("the quick brown fox jumps over a lazy dog ")

    /// 在现在的光标处的一组打字：字母、回车、TAB、BackSpace、Delete、撤销、重做
    static func typingGroup(_ name: String, _ view: EditorTextView, count: Int = 60) async {
        step(name)
        report("\(name).char", await series(count) { type(letters[$0 % letters.count], in: view) })
        report("\(name).backspace", await series(count / 2) { _ in _ = view.runKeyCommand(30222) })
        report("\(name).newline", await series(count / 3) { _ in view.typeNewline() })
        report("\(name).tab", await series(count / 3) { _ in _ = view.runKeyCommand(30260) })
        report("\(name).delete", await series(count / 3) { _ in _ = view.runKeyCommand(30221) })
        report("\(name).undo", await series(count / 2) { _ in _ = view.runKeyCommand(30210) })
        report("\(name).redo", await series(count / 2) { _ in _ = view.runKeyCommand(30211) })
    }

    /// 输入法的一轮：未确定文字一个字一个字变长 → 问选择・文字・位置（候选窗口）→ 确定
    static func imeGroup(_ name: String, _ view: EditorTextView, rounds: Int = 8) async {
        let none = NSRange(location: NSNotFound, length: 0)
        var marked: [Sample] = []
        var commit: [Sample] = []
        let words = ["にほんご", "中文输入", "へんかんテスト", "かんじ"]
        for round in 0..<rounds {
            let word = words[round % words.count]
            for i in 1...word.count {
                let text = String(word.prefix(i))
                marked.append(await sample {
                    view.setMarkedText(text, selectedRange: NSRange(location: text.utf16.count, length: 0), replacementRange: none)
                    var actual = NSRange()
                    let selected = view.selectedRange()
                    _ = view.attributedSubstring(forProposedRange: view.markedRange(), actualRange: &actual)
                    _ = view.attributedSubstring(forProposedRange: NSRange(location: max(0, selected.location - 10), length: 10), actualRange: &actual)
                    _ = view.firstRect(forCharacterRange: selected, actualRange: &actual)
                })
            }
            commit.append(await sample { view.insertText(word, replacementRange: none) })
        }
        report("\(name).ime_marked", marked)
        report("\(name).ime_commit", commit)
    }

    /// 连续快速打字（每 8 毫秒一个键，不等画完）：安排的时刻和实际处理的时刻的差（积压）
    static func burst(_ name: String, _ view: EditorTextView, count: Int = 200, interval: Double = 8) async {
        var lags: [Double] = []
        let before = view.document.textLength
        let start = now()
        for i in 0..<count {
            let due = start + UInt64(Double(i) * interval * 1_000_000)
            let t = now()
            if t < due { await sleep(ms(t, due)) }
            lags.append(ms(due, now()))
            type(letters[i % letters.count], in: view, isRepeat: true)
        }
        await settle()
        report("\(name).burst_lag", lags)
        value("\(name).burst_total", ms(start, now()))
        value("\(name).burst_lost_chars", Double(count - (view.document.textLength - before)), unit: "chars")
    }

    static func scrollWheelEvent(dy: Int32, dx: Int32 = 0, pixel: Bool, phase: Int64 = 0, momentum: Int64 = 0) -> NSEvent? {
        guard let cg = CGEvent(scrollWheelEvent2Source: nil, units: pixel ? .pixel : .line, wheelCount: 2, wheel1: dy, wheel2: dx, wheel3: 0) else { return nil }
        if pixel {
            cg.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
            cg.setIntegerValueField(.scrollWheelEventScrollPhase, value: phase)
            cg.setIntegerValueField(.scrollWheelEventMomentumPhase, value: momentum)
        }
        return NSEvent(cgEvent: cg)
    }

    /// 滚动的一组：滚轮、触控板（含惯性）、Page Down/Up 连按、方向键连按、拖滚动条（一下到中间・末尾）、跳到开头・末尾
    static func scrollGroup(_ name: String, _ view: EditorTextView, wheel: Bool = true) async {
        step(name)
        focus(view)
        _ = view.runKeyCommand(30350)	// F_GOFILETOP
        await settle()
        if wheel {
            // 鼠标滚轮：一格 3 行
            let top = view.visibleRect.minY
            report("\(name).wheel", await series(60) { _ in
                if let event = scrollWheelEvent(dy: -3, pixel: false) { view.scrollWheel(with: event) }
            })
            value("\(name).wheel_moved", Double(view.visibleRect.minY - top), unit: "pt")
            // 触控板的两指滚动：开始 → 每帧一个事件（8 ms）→ 结束 → 惯性
            let top2 = view.visibleRect.minY
            meter.begin(now())
            var index = 0
            func post(_ dy: Int32, _ phase: Int64, _ momentum: Int64) async {
                if let event = scrollWheelEvent(dy: dy, pixel: true, phase: phase, momentum: momentum) {
                    view.scrollWheel(with: event)
                }
                index += 1
                await sleep(8)
            }
            await post(-2, 1, 0)	// began
            for i in 0..<90 { await post(-Int32(4 + min(i, 40)), 2, 0) }	// changed
            await post(0, 4, 0)	// ended
            await post(-40, 0, 1)	// 惯性 began
            for i in 0..<90 { await post(-Int32(max(1, 40 - i / 2)), 0, 2) }
            await post(0, 0, 3)	// 惯性 ended
            await sleep(100)
            let cycles = meter.end().map { ms($0.start, $0.end) }.filter { $0 > 0.3 }
            report("\(name).trackpad_frame", cycles)
            value("\(name).trackpad_moved", Double(view.visibleRect.minY - top2), unit: "pt")
        }
        _ = view.runKeyCommand(30350)
        await settle()
        report("\(name).page_down", await series(60) { _ in _ = view.runKeyCommand(30343) })
        report("\(name).page_up", await series(30) { _ in _ = view.runKeyCommand(30342) })
        report("\(name).arrow_down", await series(120) { _ in _ = view.runKeyCommand(30312) })
        report("\(name).arrow_up", await series(60) { _ in _ = view.runKeyCommand(30311) })
        // 拖滚动条：一下到 1/2、末尾、1/3、开头…（每次都是没画过的地方）
        let maxY = max(0, view.bounds.height - view.visibleRect.height)
        var jumps: [Sample] = []
        for fraction in [0.5, 1.0, 0.33, 0.9, 0.1, 0.66, 0.0, 0.75, 0.25, 0.97] {
            jumps.append(await sample {
                view.scroll(NSPoint(x: view.visibleRect.minX, y: (maxY * fraction / view.lineHeight).rounded() * view.lineHeight))
                view.enclosingScrollView?.reflectScrolledClipView(view.enclosingScrollView!.contentView)
            })
        }
        report("\(name).scroller_jump", jumps)
        var ends: [Sample] = []
        for i in 0..<10 { ends.append(await sample { _ = view.runKeyCommand(i % 2 == 0 ? 30351 : 30350) }) }
        report("\(name).goto_top_end", ends)
    }

    /// 放着不动 seconds 秒：CPU 占用（%）和每秒被唤醒的次数
    static func idle(_ name: String, seconds: Double = 10) async {
        step(name)
        await settle(quiet: 300)
        let cpu = cpuTimeMs(), wake = wakeups(), t0 = now()
        await sleep(seconds * 1000)
        let elapsed = ms(t0, now())
        value("\(name).cpu", (cpuTimeMs() - cpu) / elapsed * 100, unit: "%")
        value("\(name).wakeups_per_sec", (wakeups() - wake) / (elapsed / 1000), unit: "/s")
    }

    static func closeWithoutSaving(_ view: EditorTextView) {
        guard let document = view.window?.windowController?.document as? NSDocument else { return }
        document.updateChangeCount(.changeCleared)
        document.close()
    }

    // MARK: - 场面

    static func startIfRequested() {
        guard let scenario else { return }
        _ = meter
        // 性能第 11 步：查原因用的开关（run-perf.sh 的 PERF_EXTRA_ARGS="-SakuraPerfNoPrewarm YES" 等）
        if UserDefaults.standard.bool(forKey: "SakuraPerfNoPrewarm") { EditorTextView.typesetPrewarmEnabled = false }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("sakura-perf")
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let out = directory.appendingPathComponent("\(scenario).jsonl")
        FileManager.default.createFile(atPath: out.path, contents: nil)
        outputHandle = try? FileHandle(forWritingTo: out)
        // 消息框不停下来等人按
        EditorTextView.messageHandler = { emit(["message": $0 ?? "beep"]) }
        SakuraDocument.askOpenLargeFile = { _ in true }
        // 卡住时不一直等：`-SakuraPerfTimeout 秒`（默认 1500 秒）后结束
        let requested = UserDefaults.standard.double(forKey: "SakuraPerfTimeout")
        let watchdogLimit = requested > 0 ? requested : 1500
        DispatchQueue.global().asyncAfter(deadline: .now() + watchdogLimit) {
            fputs("[PERF] {\"error\":\"timeout\",\"scenario\":\"\(scenario)\"}\n", stdout)
            fflush(stdout)
            exit(3)
        }
        Task { @MainActor in
            await run(scenario)
            emit(["done": true, "output": out.path])
            exit(0)
        }
    }

    static func run(_ scenario: String) async {
        switch scenario {
        case "prepare":
            let t0 = now()
            prepareFiles(large5m: UserDefaults.standard.bool(forKey: "SakuraPerfLarge5m"))
            value("prepare", ms(t0, now()))
            emit(["name": "files", "text": filesDirectory.path])
        case "startup": await startup()
        case "typing": await typing()
        case "typing-long": await typingLong()
        case "scroll": await scroll()
        case "windows50": await windows50()
        // 启动后 2 秒左右多线程的处理会慢一阵：等过去了再打开（「折り返し」偶尔因此超过上限。2026-12-27 查到）
        case "large1m":
            await sleep(3000)
            await large(file("1m.txt"), name: "large1m", lines: 1_000_000, full: true)
        case "large5m": await large(file("5m.txt"), name: "large5m", lines: 5_000_000, full: false)
        case "split": await split()
        case "wrap1m":
            await sleep(3000)
            await wrap1m()
        case "pinch": await pinch()
        case "tools": await tools()
        case "encodings": await encodings()
        case "drag": await drag()
        case "soak": await soak()
        case "stall": await stall()
        default:
            emit(["error": "unknown scenario"])
        }
    }

    /// 等第一个编辑窗口出来
    static func firstEditorView(limit: Double = 30_000) async -> EditorTextView? {
        let start = now()
        while ms(start, now()) < limit {
            for window in NSApp.windows where window.isVisible {
                if let controller = window.windowController as? EditorWindowController { return controller.textView }
            }
            await sleep(2)
        }
        return nil
    }

    /// 启动：进程开始 → 第一个窗口画完、能打字。然后空窗口的内存、放着不动的 CPU（前台、隐藏、最小化）
    static func startup() async {
        // `-SakuraPerfLabel 名字`：结果的名字的开头（带文件启动时用 startup_file）。`-SakuraPerfQuick YES`：只量启动，不量放着不动的 CPU
        let label = UserDefaults.standard.string(forKey: "SakuraPerfLabel") ?? "startup"
        guard let view = await firstEditorView() else { return emit(["error": "no window"]) }
        view.window?.displayIfNeeded()
        CATransaction.flush()
        value("\(label).window_ready", msSinceProcessStart())
        // `-SakuraPerfEpochMs 毫秒`：run-perf.sh 运行 open 命令前的时刻（1970 年起的毫秒）。从 open 命令到窗口画完的时间
        let epoch = UserDefaults.standard.double(forKey: "SakuraPerfEpochMs")
        if epoch > 0 { value("\(label).from_open", Date().timeIntervalSince1970 * 1000 - epoch) }
        for mark in LaunchTrace.marks { value("\(label).phase.\(mark.name)", mark.at) }
        let s = await sample { type("a", in: view) }
        value("\(label).first_key", s.first)
        value("\(label).typed_at", msSinceProcessStart())
        // 安静的时间窗口要比光标闪烁的间隔（约 0.53 秒）短：以前是 500 ms，几乎每个窗口里都有一次闪烁的重画，
        // 重画超过 2 ms 时一直等不到「安静」，偶尔等满 20 秒（性能第 6 步查明：是量法的问题，不是 App 一直在忙）
        await settle(quiet: 400)
        value("\(label).settled_at", msSinceProcessStart() - 400)
        value("\(label).memory", memoryMB(), unit: "MB")
        if UserDefaults.standard.bool(forKey: "SakuraPerfQuick") { return }
        await idle("idle.front", seconds: 10)
        NSApp.hide(nil)
        await idle("idle.hidden", seconds: 10)
        NSApp.unhide(nil)
        view.window?.miniaturize(nil)
        await sleep(1500)
        await idle("idle.minimized", seconds: 10)
        value("idle.memory_after", memoryMB(), unit: "MB")
    }

    /// 打开一个文件，关掉启动时的无题窗口
    static func openOnly(_ url: URL, name: String) async -> EditorTextView? {
        let untitled = await firstEditorView(limit: 5_000)
        guard let opened = await open(url) else {
            emit(["error": "cannot open", "file": url.lastPathComponent])
            return nil
        }
        value("\(name).open", opened.ms)
        if let untitled, untitled !== opened.view { closeWithoutSaving(untitled) }
        focus(opened.view)
        await settle()
        value("\(name).open_settled_memory", memoryMB(), unit: "MB")
        await checkKeyEvents(opened.view)
        return opened.view
    }

    /// 打字：普通源码的开头、很长的多行注释的中间、末尾；会改后面整段颜色的输入；括号・自动缩进；粘贴；删大段；输入法；连打
    static func typing() async {
        guard let view = await openOnly(file("source.cpp"), name: "typing") else { return }
        let document = view.document
        moveCaret(view, line: 20, column: 0)
        _ = view.runKeyCommand(30333)	// F_GOLINEEND
        await typingGroup("typing.top", view)
        // 多行注释的中间
        var range = EditorRange()
        if document.find("長いコメントの \(sourceCommentLines / 2) 行目", from: EditorPosition(line: 0, column: 0), backward: false, options: [], range: &range) {
            view.setCaret(range.to)
            await typingGroup("typing.in_comment", view)
        }
        _ = view.runKeyCommand(30351)	// F_GOFILEEND
        await typingGroup("typing.end", view)

        // 在开头打 /* 和删掉：后面整个文件的颜色都变
        step("typing.comment_toggle")
        moveCaret(view, line: 3, column: 0)
        var toggle: [Sample] = []
        for _ in 0..<8 {
            toggle.append(await sample { type("/", in: view) })
            toggle.append(await sample { type("*", in: view) })
            toggle.append(await sample { _ = view.runKeyCommand(30222) })
            toggle.append(await sample { _ = view.runKeyCommand(30222) })
        }
        report("typing.comment_toggle", toggle)

        // 括号、自动缩进
        step("typing.brace")
        moveCaret(view, line: 30, column: 0)
        _ = view.runKeyCommand(30333)
        var brace: [Sample] = []
        for _ in 0..<8 {
            brace.append(await sample { type("{", in: view) })
            brace.append(await sample { view.typeNewline() })
            brace.append(await sample { type("a", in: view) })
            brace.append(await sample { view.typeNewline() })
            brace.append(await sample { type("}", in: view) })
            brace.append(await sample { type("(", in: view) })
            brace.append(await sample { type(")", in: view) })
            brace.append(await sample { _ = view.runKeyCommand(30313) })	// ←：对括号的强调
            brace.append(await sample { _ = view.runKeyCommand(30314) })
        }
        report("typing.brace", brace)

        // 粘贴 5 行、300 行；选 500 行剪切
        step("typing.paste")
        let five = (0..<5).map { "\tint pasted_\($0) = \($0);\t// 貼り付け\r\n" }.joined()
        let many = (0..<300).map { "\tint pasted_\($0) = \($0);\t// 貼り付け \"text\"\r\n" }.joined()
        moveCaret(view, line: 40, column: 0)
        view.setClipboard(five)
        report("typing.paste_5_lines", await series(10) { _ in _ = view.runKeyCommand(30604) })
        view.setClipboard(many)
        report("typing.paste_300_lines", await series(6) { _ in _ = view.runKeyCommand(30604) })
        var cuts: [Sample] = []
        for _ in 0..<3 {
            view.setSelection(from: EditorPosition(line: 60, column: 0), to: EditorPosition(line: 560, column: 0))
            await sleep(60)
            cuts.append(await sample { _ = view.runKeyCommand(30601) })
        }
        report("typing.cut_500_lines", cuts)
        var deletes: [Sample] = []
        for _ in 0..<3 {
            view.setSelection(from: EditorPosition(line: 60, column: 0), to: EditorPosition(line: 360, column: 0))
            await sleep(60)
            deletes.append(await sample { _ = view.runKeyCommand(30221) })
        }
        report("typing.delete_300_lines", deletes)
        report("typing.undo_big", await series(8) { _ in _ = view.runKeyCommand(30210) })
        report("typing.redo_big", await series(8) { _ in _ = view.runKeyCommand(30211) })

        step("typing.ime")
        moveCaret(view, line: 25, column: 0)
        _ = view.runKeyCommand(30333)
        await imeGroup("typing", view)

        step("typing.burst")
        await burst("typing", view)
        value("typing.memory_end", memoryMB(), unit: "MB")
    }

    /// 一行 200 万字的超长行：行首、中间、行尾
    static func typingLong() async {
        guard let view = await openOnly(file("long.txt"), name: "long") else { return }
        for (name, column) in [("long.head", 0), ("long.middle", 1_000_000), ("long.tail", 2_000_006)] {
            step(name)
            view.setCaret(EditorPosition(line: 0, column: column))
            await settle()
            report("\(name).char", await series(30, budget: 20_000) { type(letters[$0 % letters.count], in: view) })
            report("\(name).backspace", await series(15, budget: 10_000) { _ in _ = view.runKeyCommand(30222) })
            report("\(name).newline", await series(3, budget: 10_000) { _ in view.typeNewline() })
            report("\(name).undo", await series(3, budget: 10_000) { _ in _ = view.runKeyCommand(30210) })
            report("\(name).arrow_right", await series(30, budget: 10_000) { _ in _ = view.runKeyCommand(30314) })
            await imeGroup(name, view, rounds: 2)
        }
        // 超长行的滚动（折り返し成很多行）和左右滚动
        await scrollGroup("long.scroll", view)
        step("long.hscroll")
        _ = view.runKeyCommand(30350)
        var horizontal: [Sample] = []
        let maxX = max(0, view.bounds.width - view.visibleRect.width)
        for i in 0..<40 {
            horizontal.append(await sample {
                view.scroll(NSPoint(x: min(maxX, CGFloat(i + 1) * 300), y: view.visibleRect.minY))
            })
        }
        report("long.hscroll", horizontal)
        value("long.hscroll_range", Double(maxX), unit: "pt")
        value("long.memory_end", memoryMB(), unit: "MB")
    }

    /// 滚动：普通源码，小地图关・开
    static func scroll() async {
        guard let view = await openOnly(file("source.cpp"), name: "scroll") else { return }
        await scrollGroup("scroll", view)
        // 小地图
        step("scroll.minimap")
        _ = CommandTable.perform(31104, from: view)	// F_SHOWMINIMAP
        await settle()
        await scrollGroup("scroll.minimap", view, wheel: false)
        moveCaret(view, line: 20, column: 0)
        report("scroll.minimap.char", await series(40) { type(letters[$0 % letters.count], in: view) })
        _ = CommandTable.perform(31104, from: view)
        value("scroll.memory_end", memoryMB(), unit: "MB")
    }

    /// 前台窗口的打字・滚动（1 个窗口时和 50 个窗口时用同一组）
    static func foregroundGroup(_ name: String, _ view: EditorTextView) async {
        step(name)
        focus(view)
        moveCaret(view, line: 20, column: 0)
        _ = view.runKeyCommand(30333)
        await settle()
        report("\(name).char", await series(60) { type(letters[$0 % letters.count], in: view) })
        report("\(name).backspace", await series(60) { _ in _ = view.runKeyCommand(30222) })
        report("\(name).page_down", await series(40) { _ in _ = view.runKeyCommand(30343) })
        report("\(name).page_up", await series(40) { _ in _ = view.runKeyCommand(30342) })
    }

    /// 50 个窗口
    static func windows50() async {
        let urls = manyFiles
        guard let first = await openOnly(urls[0], name: "windows.first") else { return }
        let memory1 = memoryMB()
        value("windows.memory_1", memory1, unit: "MB")
        value("windows.malloc_in_use_1", mallocMB().inUse, unit: "MB")
        await foregroundGroup("windows.one", first)

        // 一个接一个打开其余的 49 个：总时间、每个的时间、主线程一次最长卡多久（卡住时已经打开的窗口不能用）
        step("windows.open49")
        var views: [EditorTextView] = [first]
        var opens: [Double] = []
        let t0 = now()
        meter.begin(t0)
        // 性能第 8 步：--trace-item 'windows.open_source' 时记下打开头 12 个普通源码窗口时主线程的调用栈
        // 性能第 8 步：open_max_stall 以前是实行循环一轮的长度，读文件的期间在里面处理别的窗口的事件也算成卡住。
        // 加一个按主线程真的不应答的时间量的（和 stall.* 相同的量法）
        let beat = Heartbeat()
        let tracingOpen = traced("windows.open_source")
        if tracingOpen { tracer?.begin() }
        for (index, url) in urls.dropFirst().enumerated() {
            if let opened = await open(url) {
                views.append(opened.view)
                opens.append(opened.ms)
            }
            if tracingOpen && index == 11 { emitTrace("windows.open_source", total: ms(t0, now())) }
            // 'windows.open_big'：最后 5 个大文件里的头两个（20 万行）；'windows.open_long'：一行 200 万字的
            if index == 43 && traced("windows.open_big") { tracer?.begin() }
            if index == 45 && traced("windows.open_big") { emitTrace("windows.open_big", total: opens.suffix(2).reduce(0, +)) }
            if index == 45 && traced("windows.open_long") { tracer?.begin() }
            if index == 46 && traced("windows.open_long") { emitTrace("windows.open_long", total: opens.last ?? 0) }
            await sleep(1)
        }
        let stalls = meter.end().map { ms($0.start, $0.end) }
        value("windows.open49_total", ms(t0, now()))
        report("windows.open_each", opens)
        value("windows.open_max_stall", stalls.max() ?? 0)
        value("windows.open_max_unresponsive", beat.stop())
        emit(["name": "windows.count", "value": views.count, "unit": "windows"])
        // 有的最小化，有的被挡住
        for (i, view) in views.enumerated() where i % 5 == 4 { view.window?.miniaturize(nil) }
        await settle(quiet: 500)
        let memory50 = memoryMB()
        value("windows.memory_50", memory50, unit: "MB")

        await foregroundGroup("windows.fifty", first)

        // 切换窗口：切过去马上打一个字
        step("windows.switch")
        // 性能第 8 步：一行 200 万字的窗口分开记（windows.switch_and_type_long）。在那种文件里打一个字本来就要
        // 40〜80 毫秒（long.*.char），混在一起时 P95 说的是那两个窗口，不是切换
        func isLongLine(_ view: EditorTextView) -> Bool { view.document.lineCount <= 2 && view.document.layoutLineCount >= 100 }
        var switches: [Sample] = [], longSwitches: [Sample] = []
        for i in 0..<30 {
            let view = views[(i * 7 + 1) % views.count]
            if view.window?.isMiniaturized == true { continue }
            let t = await sample {
                view.window?.makeKeyAndOrderFront(nil)
                view.window?.makeFirstResponder(view)
                type("a", in: view)
            }
            if isLongLine(view) { longSwitches.append(t) } else { switches.append(t) }
        }
        report("windows.switch_and_type", switches)
        if !longSwitches.isEmpty { report("windows.switch_and_type_long", longSwitches) }
        // 性能第 7 步：分开量。只切换（不打字）；切换以后过 150 毫秒（人按下一个键最快也要这么久）再打字
        var only: [Sample] = [], after: [Sample] = []
        for i in 0..<30 {
            let view = views[(i * 11 + 3) % views.count]
            if view.window?.isMiniaturized == true { continue }
            only.append(await sample {
                view.window?.makeKeyAndOrderFront(nil)
                view.window?.makeFirstResponder(view)
            })
            await sleep(150)
            let t = await sample { type("a", in: view) }
            if !isLongLine(view) { after.append(t) }
        }
        report("windows.switch_only", only)
        report("windows.type_after_switch", after)

        await idle("windows.idle50", seconds: 10)
        value("windows.memory_50_after_use", memoryMB(), unit: "MB")

        // 关掉 49 个：内存回来多少
        step("windows.close49")
        let t1 = now()
        // 关掉后还活着的对象（性能第 4 步：应该是 0。不是 0 就是有东西抓着没放）
        var closedViews: [() -> EditorTextView?] = [], closedDocuments: [() -> NSDocument?] = [], closedWindows: [() -> NSWindow?] = []
        for view in views.dropFirst() {
            closedViews.append { [weak view] in view }
            closedWindows.append { [weak window = view.window] in window }
            closedDocuments.append { [weak document = view.window?.windowController?.document as? NSDocument] in document }
        }
        for view in views.dropFirst() { closeWithoutSaving(view) }
        value("windows.close49", ms(t1, now()))
        views = [first]
        await settle(quiet: 1000)
        value("windows.memory_after_close", memoryMB(), unit: "MB")
        emit(["name": "windows.alive_after_close.views", "value": closedViews.filter { $0() != nil }.count, "unit": "count"])
        emit(["name": "windows.alive_after_close.windows", "value": closedWindows.filter { $0() != nil }.count, "unit": "count"])
        emit(["name": "windows.alive_after_close.documents", "value": closedDocuments.filter { $0() != nil }.count, "unit": "count"])
        let malloc = mallocMB()
        value("windows.malloc_in_use_after_close", malloc.inUse, unit: "MB")
        value("windows.malloc_allocated_after_close", malloc.allocated, unit: "MB")
        await foregroundGroup("windows.after_close", first)
    }

    /// 大文件：打开、内存、开头・中间・末尾的打字、滚动、查找、正则查找、跳转、（完整目标）全部替换・改折り返し桁数・保存、关闭
    static func large(_ url: URL, name: String, lines: Int, full: Bool) async {
        // 关闭以后的内存要在 largeRun 的局部变量（窗口的视图、文档）都没有了以后量：
        // 还在同一个函数里量的话，局部变量还拿着文档，量到的是「还没有放掉」（性能第 5 步发现的量法的问题）
        guard await largeRun(url, name: name, lines: lines, full: full) else { return }
        await settle(quiet: 1500)
        value("\(name).memory_after_close", memoryMB(), unit: "MB")
        // 还占着的内存里，malloc 正在用的（没有放掉的东西）和 malloc 手里空着的（放掉了但没有还给系统）
        let malloc = mallocMB()
        // 性能第 11 步：其中排版缓存（EditorTextView.typesetCache：全 App 共用，有上限）占的
        let typesetCached = EditorTextView.typesetCacheCountForTesting
        EditorTextView.clearTypesetCache()
        emit(["name": "\(name).typeset_cache_lines_after_close", "value": typesetCached, "unit": "count"])
        value("\(name).malloc_in_use_without_typeset_cache", mallocMB().inUse, unit: "MB")
        value("\(name).malloc_in_use_after_close", malloc.inUse, unit: "MB")
        value("\(name).malloc_allocated_after_close", malloc.allocated, unit: "MB")
        emit(["name": "\(name).documents_alive_after_close", "value": EditorDocument.aliveCountForTesting, "unit": "count"])
        // 性能第 7 步：这时还开着的文档（关大文件前开的无题窗口）。活着的比开着的多，才是有文档没有放掉
        let open = NSDocumentController.shared.documents.count
        emit(["name": "\(name).documents_open_after_close", "value": open, "unit": "count"])
        emit(["name": "\(name).documents_leaked", "value": EditorDocument.aliveCountForTesting - open, "unit": "count"])
    }

    private static func largeRun(_ url: URL, name: String, lines: Int, full: Bool) async -> Bool {
        guard FileManager.default.fileExists(atPath: url.path) else {
            emit(["error": "no file \(url.lastPathComponent): run prepare"])
            return false
        }
        let before = memoryMB()
        value("\(name).memory_before", before, unit: "MB")
        guard let view = await openOnly(url, name: name) else { return false }
        let document = view.document
        value("\(name).memory_open", memoryMB(), unit: "MB")
        emit(["name": "\(name).lines", "value": document.lineCount, "unit": "lines"])

        for (place, line) in [("head", 10), ("middle", lines / 2), ("tail", lines - 10)] {
            let t = await sample { moveCaret(view, line: line, column: 20) }
            value("\(name).\(place).move_caret", t.first)
            step("\(name).\(place)")
            report("\(name).\(place).char", await series(30, budget: 20_000) { type(letters[$0 % letters.count], in: view) })
            report("\(name).\(place).backspace", await series(15, budget: 10_000) { _ in _ = view.runKeyCommand(30222) })
            report("\(name).\(place).newline", await series(10, budget: 10_000) { _ in view.typeNewline() })
            report("\(name).\(place).undo", await series(10, budget: 10_000) { _ in _ = view.runKeyCommand(30210) })
            await imeGroup("\(name).\(place)", view, rounds: 2)
        }
        await scrollGroup("\(name).scroll", view)
        value("\(name).memory_after_scroll", memoryMB(), unit: "MB")

        // 查找：从开头找最后一行；正则；回到开头
        step("\(name).find")
        _ = view.runKeyCommand(30350)
        view.setSearchKey("needle at", options: [])
        value("\(name).find_to_end", (await sample(settle: 60) { view.searchNextCommand() }).first)
        emit(["name": "\(name).find_line", "value": view.caret.line, "unit": "line"])
        _ = view.runKeyCommand(30350)
        view.setSearchKey("need[l]e\\s+at", options: [.regularExpression])
        value("\(name).regex_find_to_end", (await sample(settle: 60) { view.searchNextCommand() }).first)
        emit(["name": "\(name).regex_find_line", "value": view.caret.line, "unit": "line"])
        // 跳到指定行
        var jumps: [Sample] = []
        for target in [lines / 2, 10, lines - 5, lines / 3] {
            jumps.append(await sample {
                var options = EditorJumpOptions()
                options.lineNumber = target
                options.lineNumIsCRLF = true
                view.jumpCommand(options)
            })
        }
        report("\(name).jump_to_line", jumps)

        if full {
            step("\(name).wrap")
            value("\(name).wrap_change", (await sample(settle: 60) {
                _ = document.setWrap(.settingWidth, columns: 60)
                view.contentDidChange()
            }).first)
            value("\(name).wrap_back", (await sample(settle: 60) {
                _ = document.setWrap(.none, columns: 10240)
                view.contentDidChange()
            }).first)
        }
        step("\(name).save")
        let target = FileManager.default.temporaryDirectory.appendingPathComponent("sakura-perf/\(name)-saved.txt")
        value("\(name).save", (await sample(settle: 60) { _ = document.save(to: target.path) }).first)
        try? FileManager.default.removeItem(at: target)
        step("\(name).replace_all")
        _ = view.runKeyCommand(30350)
        view.setSearchKey("lazy dog", options: [])
        var replaced = 0
        var drawsInside = 0
        value("\(name).replace_all", (await sample(settle: 60) {
            let draws = EditorTextView.drawPasses
            replaced = view.replaceAllCommand("LAZY CAT", options: EditorReplaceOptions()) ?? -1
            drawsInside = EditorTextView.drawPasses &- draws
        }).first)
        emit(["name": "\(name).replace_count", "value": replaced, "unit": "count"])
        // 性能第 9 步：置換の途中（レイアウトを作り直す前）に編集画面を描いた回数。0 のはず（「置換中」は自分の窓口の入力だけ処理する）
        emit(["name": "\(name).replace_draws_inside", "value": drawsInside, "unit": "count"])
        value("\(name).memory_after_replace", memoryMB(), unit: "MB")

        // 关闭：先开一个无题窗口（最后一个窗口关掉 App 会结束）
        step("\(name).close")
        NSDocumentController.shared.newDocument(nil)
        await sleep(300)
        value("\(name).close", (await sample(settle: 60) { closeWithoutSaving(view) }).first)
        return true
    }
}
