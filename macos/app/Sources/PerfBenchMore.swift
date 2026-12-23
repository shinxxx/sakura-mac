// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import Darwin
import EditorBridge

/// 性能测量的补充场面（性能第 7 步。说明在 PerfBench.swift、macos/docs/performance.md）：
/// split（分割 + ミニマップ）、wrap1m（折り返し开着的 100 万行）、tools（Grep・アウトライン解析・矩形选择・宏）、
/// encodings（各种编码的打开和保存）、drag（连续拖滚动条・连续改窗口大小・滚动中有没有空白的行）、
/// soak（长时间使用的缩短版）、stall（长时间的操作进行中主线程最长多久不应答）。
extension PerfBench {
    // MARK: - 主线程最长多久不应答

    /// 另一个线程每 4 毫秒往主线程排一个小任务，记下相邻两次执行隔了多久。主线程被一个长操作占着时，
    /// 这段时间里别的窗口的输入・重画都轮不到：最长的间隔就是「卡住」的时间
    final class Heartbeat: @unchecked Sendable {
        private var timer: Timer?
        private var last: UInt64 = 0
        private(set) var maxGap = 0.0

        /// 主线程的实行循环上每 4 ms 响一次的定时器（性能第 10 步：以前是别的线程每 4 ms 往主队列放一个 block。
        /// 测量自己是在主队列的 block 里跑的，主队列不能重入：操作里面转实行循环（保存的写出放到别的线程以后）时
        /// 那些 block 进不来，量出来还是整段不应答。定时器在里面的实行循环里也响，和事件・重画能不能进来是一回事）
        @MainActor
        init() {
            last = PerfBench.now()
            let timer = Timer(timeInterval: 0.004, repeats: true) { [weak self] _ in
                guard let self else { return }
                let t = PerfBench.now()
                self.maxGap = max(self.maxGap, PerfBench.ms(self.last, t))
                self.last = t
            }
            timer.tolerance = 0.001
            RunLoop.main.add(timer, forMode: .common)
            self.timer = timer
        }

        /// 停下，返回最长的间隔（毫秒）
        @MainActor
        func stop() -> Double {
            timer?.invalidate()
            timer = nil
            maxGap = max(maxGap, PerfBench.ms(last, PerfBench.now()))
            return maxGap
        }
    }

    /// 做一个长操作：总时间和这中间主线程最长不应答的时间
    static func stalled(_ name: String, _ action: () async -> Void) async {
        await settle()
        let beat = Heartbeat()
        await sleep(30)
        let t0 = now()
        let tracing = traced(name)
        if tracing { tracer?.begin() }
        await action()
        let total = ms(t0, now())
        if tracing { emitTrace(name, total: total) }
        await sleep(30)
        value("\(name).max_stall", beat.stop())
        value("\(name).total", total)
    }

    /// 性能第 8 步：长操作整个过程里主线程的调用栈（--trace-item 的名字对得上时。最多约 3.6 秒）
    static func emitTrace(_ name: String, total: Double) {
        guard let stacks = tracer?.end(keep: true), !stacks.isEmpty else { return }
        let summary = PerfStackTracer.summarize(stacks, top: 150)
        emit(["trace": name, "index": 0, "first": (total * 100).rounded() / 100, "stacks": stacks.count,
              "inclusive": summary.inclusive, "leaf": summary.leaf])
    }

    // MARK: - 分割 + ミニマップ

    static func split() async {
        guard let view = await openOnly(file("source.cpp"), name: "split") else { return }
        _ = CommandTable.perform(31104, from: view)	// F_SHOWMINIMAP
        _ = CommandTable.perform(31312, from: view)	// F_SPLIT_VH 縦横に分割（4 个画面）
        await settle()
        emit(["name": "split.panes", "value": view.paneController?.splitState.rows ?? 0, "unit": "rows"])
        focus(view)
        moveCaret(view, line: 20, column: 0)
        _ = view.runKeyCommand(30333)
        await typingGroup("split.typing", view, count: 30)
        await scrollGroup("split.scroll", view)
        _ = CommandTable.perform(31312, from: view)
        _ = CommandTable.perform(31104, from: view)
        value("split.memory_end", memoryMB(), unit: "MB")
    }

    // MARK: - 折り返し开着的大文件

    static func wrap1m() async {
        let url = file("1m.txt")
        guard FileManager.default.fileExists(atPath: url.path), let view = await openOnly(url, name: "wrap1m") else {
            return emit(["error": "no file 1m.txt: run prepare"])
        }
        let document = view.document
        value("wrap1m.wrap_on", (await sample(settle: 60) {
            _ = document.setWrap(.settingWidth, columns: 40)
            view.contentDidChange()
        }).first)
        await settle()
        emit(["name": "wrap1m.layout_lines", "value": view.displayLineCount, "unit": "lines"])
        value("wrap1m.memory", memoryMB(), unit: "MB")
        for (place, line) in [("head", 10), ("middle", 500_000), ("tail", 999_990)] {
            let t = await sample { moveCaret(view, line: line, column: 20) }
            value("wrap1m.\(place).move_caret", t.first)
            step("wrap1m.\(place)")
            report("wrap1m.\(place).char", await series(30, budget: 20_000) { type(letters[$0 % letters.count], in: view) })
            report("wrap1m.\(place).backspace", await series(15, budget: 10_000) { _ in _ = view.runKeyCommand(30222) })
            report("wrap1m.\(place).newline", await series(10, budget: 10_000) { _ in view.typeNewline() })
            report("wrap1m.\(place).undo", await series(10, budget: 10_000) { _ in _ = view.runKeyCommand(30210) })
        }
        await scrollGroup("wrap1m.scroll", view)
        step("wrap1m.close")
        NSDocumentController.shared.newDocument(nil)
        await sleep(300)
        closeWithoutSaving(view)
        await sleep(300)
    }

    // MARK: - 触控板的捏合放大（PinchZoom.swift）

    /// 捏合的一组：每 8 毫秒一个事件（触控板的间隔），量每一帧主线程忙多久；松手后重新折行、重画要多久
    static func pinchGroup(_ name: String, _ view: EditorTextView) async {
        guard let controller = view.paneController else { return emit(["error": "no pane"]) }
        step(name)
        let visible = view.convert(view.visibleRect, to: nil)
        let point = NSPoint(x: visible.minX + visible.width * 0.4, y: visible.midY)
        func gesture(_ part: String, _ amount: CGFloat, until done: () -> Bool) async {
            controller.pinch(in: view, by: 0, phase: .began, at: point)
            meter.begin(now())
            var events = 0
            while !done() && events < 400 {
                controller.pinch(in: view, by: amount, phase: .changed, at: point)
                events += 1
                await sleep(8)
            }
            let cycles = meter.end().map { ms($0.start, $0.end) }.filter { $0 > 0.3 }
            report("\(name).\(part)", cycles)
            value("\(name).\(part)_late_frames", Double(cycles.filter { $0 > 16.7 }.count), unit: "frames")
            let end = await sample(settle: 60) { controller.pinch(in: view, by: 0, phase: .ended, at: point) }
            value("\(name).\(part)_release", end.first)
            await settle()
        }
        for (label, target) in [("300", CGFloat(3)), ("500", CGFloat(5))] {
            await gesture("in\(label)", 0.012, until: { controller.pinchZoom.zoom >= target })
            if label == "300" { await scrollGroup("\(name).scroll300", view) }
            await gesture("out\(label)", -0.0075, until: { !controller.pinchZoom.isZoomed })
        }
        emit(["name": "\(name).zoom_end", "value": Double(controller.pinchZoom.zoom), "unit": "x"])
    }

    static func pinch() async {
        guard let view = await openOnly(file("source.cpp"), name: "pinch.source") else { return }
        view.wrapNone(nil)
        await settle()
        await pinchGroup("pinch.source", view)
        view.wrapWindowWidth(nil)
        await settle()
        await pinchGroup("pinch.source_wrap", view)
        let url = file("1m.txt")
        guard FileManager.default.fileExists(atPath: url.path), let large = await openOnly(url, name: "pinch.1m") else {
            return emit(["error": "no file 1m.txt: run prepare"])
        }
        moveCaret(large, line: 500_000)
        await settle()
        await pinchGroup("pinch.1m", large)
        large.wrapWindowWidth(nil)
        await settle()
        await pinchGroup("pinch.1m_wrap", large)
        NSDocumentController.shared.newDocument(nil)
        await sleep(300)
        closeWithoutSaving(large)
        await sleep(300)
    }

    // MARK: - Grep、アウトライン解析、矩形选择、宏

    static func tools() async {
        guard let view = await openOnly(file("source.cpp"), name: "tools") else { return }

        // アウトライン解析：解析本身、打开面板、开着面板打字、关掉
        step("tools.outline")
        var items = 0
        value("outline.analyze", (await sample(settle: 60) { items = view.analyzeOutlineWithAccess(.default).items.count }).first)
        emit(["name": "outline.items", "value": items, "unit": "count"])
        value("outline.show", (await sample(settle: 120) { view.showOutline(nil) }).first)
        await settle()
        focus(view)
        moveCaret(view, line: 20, column: 0)
        _ = view.runKeyCommand(30333)
        report("outline.typing.char", await series(40) { type(letters[$0 % letters.count], in: view) })
        report("outline.typing.newline", await series(10) { _ in view.typeNewline() })
        report("outline.typing.arrow_down", await series(40) { _ in _ = view.runKeyCommand(30312) })
        value("outline.close", (await sample(settle: 120) { view.toggleOutline(nil) }).first)
        await settle()

        // 矩形选择：往下・往右一格一格拉大，剪切，矩形粘贴，在矩形里打字
        step("tools.rect")
        focus(view)
        moveCaret(view, line: 100, column: 0)
        view.beginBoxSelectionAction(nil)
        report("rect.extend_down", await series(60) { _ in _ = view.runKeyCommand(30312) })
        report("rect.extend_right", await series(20) { _ in _ = view.runKeyCommand(30314) })
        emit(["name": "rect.selected", "text": "\(view.boxSelection.map { "\($0.bottom - $0.top + 1) rows" } ?? "none")"])
        var cuts: [Sample] = [], pastes: [Sample] = []
        for _ in 0..<5 {
            cuts.append(await sample { _ = view.runKeyCommand(30601) })	// F_CUT
            pastes.append(await sample { _ = view.runKeyCommand(30604) })	// F_PASTE（矩形）
            moveCaret(view, line: 100, column: 0)
            view.beginBoxSelectionAction(nil)
            for _ in 0..<60 { _ = view.runKeyCommand(30312) }
            for _ in 0..<20 { _ = view.runKeyCommand(30314) }
            await sleep(60)
        }
        report("rect.cut_60_rows", cuts)
        report("rect.paste_60_rows", pastes)
        report("rect.type_60_rows", await series(10) { type(letters[$0 % letters.count], in: view) })
        report("rect.undo", await series(10) { _ in _ = view.runKeyCommand(30210) })
        _ = view.runKeyCommand(30350)
        await settle()

        // 宏：キーマクロ 1000 个命令、JScript 1000 次循环
        step("tools.macro")
        moveCaret(view, line: 200, column: 0)
        let keyMacro = (0..<500).map { _ in "S_InsText(\"x\");\r\nS_Down();\r\n" }.joined()
        if case .success(let macro) = MacroCommands.load(path: "perf.mac", code: keyMacro) {
            value("macro.key_1000_commands", (await sample(settle: 60) { MacroCommands.run(macro, path: "perf.mac", view: view) }).first)
        } else {
            emit(["error": "key macro did not load"])
        }
        moveCaret(view, line: 200, column: 0)
        let script = "for (var i = 0; i < 500; i++) { Editor.InsText('y'); Editor.Down(); }"
        if case .success(let macro) = MacroCommands.load(path: "perf.js", code: script) {
            value("macro.js_1000_commands", (await sample(settle: 60) { MacroCommands.run(macro, path: "perf.js", view: view) }).first)
        } else {
            emit(["error": "js macro did not load"])
        }
        report("macro.undo", await series(6) { _ in _ = view.runKeyCommand(30210) })

        // Grep：many/ 里 46 个文件（普通源码 44 个、17 MB 的 20 万行、一行 200 万字），结果出在新窗口
        step("tools.grep")
        for (name, key, files) in [("grep.source", "calculate_", "*.cpp"), ("grep.all", "needle", "*.*")] {
            let options = GrepOptions()
            options.key = key
            options.files = files
            options.folders = file("many").path
            options.matchCase = true
            options.outputStyle = 1
            options.outputLineType = 1
            options.charSet = ECEncodingAutoDetect
            var lines = 0
            await stalled(name) {
                guard let document = EditorTextView.makeGrepDocument(), let output = document.editorWindowController?.textView else {
                    return emit(["error": "no grep window"])
                }
                let runner = GrepRunner(view: output, options: options, sources: [])
                runner.start()
                let start = now()
                while !runner.finished && ms(start, now()) < 120_000 { await sleep(5) }
                lines = output.document.lineCount
                closeWithoutSaving(output)
            }
            emit(["name": "\(name).output_lines", "value": lines, "unit": "lines"])
        }
        value("tools.memory_end", memoryMB(), unit: "MB")
    }

    // MARK: - 各种编码

    static let encodingFiles: [(name: String, encoding: String.Encoding, bom: [UInt8])] = [
        ("sjis", .shiftJIS, []), ("euc", .japaneseEUC, []), ("jis", .iso2022JP, []),
        ("utf16le", .utf16LittleEndian, [0xFF, 0xFE]), ("utf16be", .utf16BigEndian, [0xFE, 0xFF]), ("utf8bom", .utf8, [0xEF, 0xBB, 0xBF]),
    ]

    /// 20 万行（large.txt 相同的内容）的各种编码的文件：enc/名字.txt
    static func makeEncodingFiles() {
        let manager = FileManager.default
        try? manager.createDirectory(at: file("enc"), withIntermediateDirectories: true)
        guard encodingFiles.contains(where: { !manager.fileExists(atPath: file("enc/\($0.name).txt").path) }),
              let text = try? String(contentsOf: file("large.txt"), encoding: .utf8) else { return }
        for item in encodingFiles {
            let url = file("enc/\(item.name).txt")
            guard !manager.fileExists(atPath: url.path), let body = text.data(using: item.encoding) else { continue }
            try? (Data(item.bom) + body).write(to: url)
        }
    }

    static func encodings() async {
        let untitled = await firstEditorView(limit: 5_000)
        var first = true
        for item in encodingFiles {
            let url = file("enc/\(item.name).txt")
            guard FileManager.default.fileExists(atPath: url.path) else {
                emit(["error": "no file enc/\(item.name).txt: run prepare"])
                continue
            }
            step("enc.\(item.name)")
            guard let opened = await open(url) else { continue }
            if first, let untitled, untitled !== opened.view { closeWithoutSaving(untitled) }
            first = false
            let view = opened.view
            value("enc.\(item.name).open", opened.ms)
            emit(["name": "enc.\(item.name).detected", "text": EditorCore.name(ofEncoding: view.document.encoding)])
            emit(["name": "enc.\(item.name).lines", "value": view.document.lineCount, "unit": "lines"])
            await settle()
            let target = FileManager.default.temporaryDirectory.appendingPathComponent("sakura-perf/enc-\(item.name)-saved.txt")
            value("enc.\(item.name).save", (await sample(settle: 60) { _ = view.document.save(to: target.path) }).first)
            let size = (try? FileManager.default.attributesOfItem(atPath: target.path)[.size] as? Int) ?? 0
            let original = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? -1
            emit(["name": "enc.\(item.name).saved_same_size", "value": size == original ? 1 : 0, "unit": "bool"])
            try? FileManager.default.removeItem(at: target)
            // 最后一个窗口关掉 App 会结束：先开下一个再关
            NSDocumentController.shared.newDocument(nil)
            await sleep(200)
            closeWithoutSaving(view)
            await sleep(300)
        }
    }

    // MARK: - 连续拖滚动条、连续改窗口大小、滚动中有没有空白的行

    /// 每 8 毫秒做一步（不等画完），量这中间主线程忙的每一段（一帧）
    static func frames(_ name: String, steps: Int, _ action: (Int) -> Void) async {
        meter.begin(now())
        for i in 0..<steps {
            action(i)
            await sleep(8)
        }
        await sleep(100)
        report(name, meter.end().map { ms($0.start, $0.end) }.filter { $0 > 0.3 })
    }

    /// 屏幕上这个窗口里编辑画面看得见的部分（系统合成后的图，一点一个像素）。拿不到时 nil
    static func captureEditor(_ view: EditorTextView) -> (pixels: [UInt8], width: Int, height: Int)? {
        typealias Capture = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        guard let window = view.window, let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage"),
              let primary = NSScreen.screens.first else { return nil }
        let capture = unsafeBitCast(symbol, to: Capture.self)
        let onScreen = window.convertToScreen(view.convert(view.visibleRect, to: nil))
        let rect = CGRect(x: onScreen.minX, y: primary.frame.maxY - onScreen.maxY, width: onScreen.width, height: onScreen.height)
        guard let image = capture(rect, 8, UInt32(window.windowNumber), 1 | 16)?.takeRetainedValue(), image.width > 1, image.height > 1,
              let context = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let data = context.data else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return (Array(UnsafeBufferPointer(start: data.assumingMemoryBound(to: UInt8.self), count: image.width * image.height * 4)), image.width, image.height)
    }

    /// 图里空白的行数：每一行（行高的一条）里从左边起 260 点全是同一个颜色就是空白。
    /// 测试用的文件每一行都有行号和文字，正常时没有空白的行。上下两端不满一行的部分不看
    static func blankRows(_ view: EditorTextView, _ image: (pixels: [UInt8], width: Int, height: Int)) -> Int {
        let lineHeight = Int(view.lineHeight.rounded())
        guard lineHeight > 2 else { return 0 }
        let visible = view.visibleRect
        // 图的最上面一行像素 = visibleRect.minY；第一条完整的行从这里开始
        let offset = (lineHeight - Int(visible.minY.rounded()) % lineHeight) % lineHeight
        let width = min(image.width, 260)
        var blank = 0
        var top = offset
        while top + lineHeight <= image.height {
            var same = true
            let base = (top + 1) * image.width * 4
            let r = image.pixels[base], g = image.pixels[base + 1], b = image.pixels[base + 2]
            scan: for y in (top + 1)..<(top + lineHeight - 1) {
                let row = y * image.width * 4
                for x in 0..<width {
                    let p = row + x * 4
                    if image.pixels[p] != r || image.pixels[p + 1] != g || image.pixels[p + 2] != b {
                        same = false
                        break scan
                    }
                }
            }
            if same { blank += 1 }
            top += lineHeight
        }
        return blank
    }

    static func drag() async {
        guard let view = await openOnly(file("large.txt"), name: "drag") else { return }
        guard let window = view.window, let scrollView = view.enclosingScrollView else { return }
        let maxY = max(0, view.bounds.height - view.visibleRect.height)
        func scrollTo(_ y: CGFloat) {
            view.scroll(NSPoint(x: view.visibleRect.minX, y: (min(maxY, max(0, y)) / view.lineHeight).rounded() * view.lineHeight))
            scrollView.reflectScrolledClipView(scrollView.contentView)
        }
        // 连续拖滚动条：慢（一步 2 行）、快（一步是整个文件的 1/150，每一步都是没画过的地方）
        step("drag.scroller")
        await frames("drag.scroller_slow_frame", steps: 150) { scrollTo(CGFloat($0) * view.lineHeight * 2) }
        await frames("drag.scroller_fast_frame", steps: 150) { scrollTo(maxY * CGFloat($0) / 150) }
        scrollTo(0)
        await settle()

        // 滚动中有没有空白的行：每一步画完以后抓屏幕上的窗口，数空白的行
        step("drag.blank")
        var checked = 0, blankFrames = 0, blankTotal = 0, failed = 0
        func check() {
            window.displayIfNeeded()
            CATransaction.flush()
            guard let image = captureEditor(view) else { failed += 1; return }
            checked += 1
            let blank = blankRows(view, image)
            if blank > 0 { blankFrames += 1; blankTotal += blank }
        }
        for i in 0..<40 {	// 触控板那样的小步
            if let event = scrollWheelEvent(dy: -Int32(3 + i), pixel: true, phase: i == 0 ? 1 : 2, momentum: 0) { view.scrollWheel(with: event) }
            await sleep(8)
            check()
        }
        if let event = scrollWheelEvent(dy: 0, pixel: true, phase: 4, momentum: 0) { view.scrollWheel(with: event) }
        for _ in 0..<20 {	// 滚轮
            if let event = scrollWheelEvent(dy: -3, pixel: false) { view.scrollWheel(with: event) }
            await sleep(8)
            check()
        }
        for i in 0..<20 {	// 翻页、拖滚动条到没画过的地方
            if i % 2 == 0 { _ = view.runKeyCommand(30343) } else { scrollTo(maxY * CGFloat(i) / 20) }
            await sleep(8)
            check()
        }
        emit(["name": "drag.blank_checked_frames", "value": checked, "unit": "frames"])
        if failed > 0 { emit(["name": "drag.blank_capture_failed", "value": failed, "unit": "frames"]) }
        if checked > 0 {
            emit(["name": "drag.blank_frames", "value": blankFrames, "unit": "frames"])
            emit(["name": "drag.blank_rows", "value": blankTotal, "unit": "rows"])
        }
        scrollTo(0)
        await settle()

        // 连续改窗口大小（setFrame 一步 12 点，先变大再变小。真的用鼠标拖边的时候是系统在带着走，这里只量 App 自己重画的部分）
        step("drag.resize")
        let frame = window.frame
        await frames("drag.resize_frame", steps: 120) { i in
            let k = CGFloat(i < 60 ? i : 120 - i)
            window.setFrame(NSRect(x: frame.minX, y: frame.minY - k * 4, width: frame.width + k * 12, height: frame.height + k * 4), display: true)
        }
        window.setFrame(frame, display: true)
        // ミニマップ开着时再量一遍
        _ = CommandTable.perform(31104, from: view)
        await settle()
        await frames("drag.minimap.scroller_fast_frame", steps: 150) { scrollTo(maxY * CGFloat($0) / 150) }
        await frames("drag.minimap.resize_frame", steps: 120) { i in
            let k = CGFloat(i < 60 ? i : 120 - i)
            window.setFrame(NSRect(x: frame.minX, y: frame.minY - k * 4, width: frame.width + k * 12, height: frame.height + k * 4), display: true)
        }
        window.setFrame(frame, display: true)
        _ = CommandTable.perform(31104, from: view)
    }

    // MARK: - 长时间使用的缩短版

    /// 同一组操作（打字、回车、退格、翻页、粘贴、撤销到原样、开关另一个窗口）重复 rounds 轮，
    /// 每一轮记打字的 P95 和内存：看越用越慢・内存一直涨没有
    static func soak() async {
        guard let view = await openOnly(file("source.cpp"), name: "soak") else { return }
        let rounds = max(4, UserDefaults.standard.integer(forKey: "SakuraPerfSoakRounds") == 0 ? 20 : UserDefaults.standard.integer(forKey: "SakuraPerfSoakRounds"))
        let five = (0..<5).map { "\tint pasted_\($0) = \($0);\t// 貼り付け\r\n" }.joined()
        var p95: [Double] = [], memory: [Double] = [], pages: [Double] = []
        for round in 0..<rounds {
            step("soak.round\(round)")
            focus(view)
            moveCaret(view, line: 20 + round * 7, column: 0)
            _ = view.runKeyCommand(30333)
            let chars = await series(40) { type(letters[$0 % letters.count], in: view) }
            let lines = await series(10) { _ in view.typeNewline() }
            let back = await series(20) { _ in _ = view.runKeyCommand(30222) }
            view.setClipboard(five)
            let pasted = await series(5) { _ in _ = view.runKeyCommand(30604) }
            let down = await series(20) { _ in _ = view.runKeyCommand(30343) }
            _ = await series(20) { _ in _ = view.runKeyCommand(30342) }
            // 撤销到这一轮开始时的样子（撤销的记录不越积越多）
            let edits = chars.count + lines.count + back.count + pasted.count
            for _ in 0..<edits { _ = view.runKeyCommand(30210) }
            // 开一个窗口再关掉
            if let other = await open(file(String(format: "many/src%02d.cpp", 1 + round % 44))) {
                await sleep(100)
                closeWithoutSaving(other.view)
            }
            await settle(quiet: 300)
            p95.append(percentile((chars + lines + back).map(\.first).sorted(), 0.95))
            pages.append(percentile(down.map(\.first).sorted(), 0.95))
            memory.append(memoryMB())
        }
        func r(_ v: Double) -> Double { (v * 100).rounded() / 100 }
        func median(_ v: ArraySlice<Double>) -> Double { percentile(v.sorted(), 0.5) }
        emit(["series": "soak.typing_p95_by_round", "values": p95.map(r)])
        emit(["series": "soak.page_down_p95_by_round", "values": pages.map(r)])
        emit(["series": "soak.memory_by_round", "values": memory.map(r)])
        emit(["name": "soak.rounds", "value": rounds, "unit": "rounds"])
        value("soak.typing_p95_first", median(p95.prefix(3)))
        value("soak.typing_p95_last", median(p95.suffix(3)))
        value("soak.page_down_p95_first", median(pages.prefix(3)))
        value("soak.page_down_p95_last", median(pages.suffix(3)))
        value("soak.memory_first", memory[2], unit: "MB")	// 头两轮在热身（各种缓存第一次填满）
        value("soak.memory_last", memory[rounds - 1], unit: "MB")
        value("soak.memory_growth_per_round", (memory[rounds - 1] - memory[rounds / 2]) / Double(rounds - 1 - rounds / 2), unit: "MB")
    }

    // MARK: - 长时间的操作进行中

    static func stall() async {
        guard let small = await openOnly(file("source.cpp"), name: "stall") else { return }
        let url = file("1m.txt")
        guard FileManager.default.fileExists(atPath: url.path) else { return emit(["error": "no file 1m.txt: run prepare"]) }
        var big: EditorTextView?
        await stalled("stall.open_1m") { big = (await open(url))?.view }
        guard let view = big else { return emit(["error": "cannot open 1m.txt"]) }
        let document = view.document
        await stalled("stall.find_1m") {
            _ = view.runKeyCommand(30350)
            view.setSearchKey("needle at", options: [])
            view.searchNextCommand()
        }
        await stalled("stall.wrap_change_1m") {
            _ = document.setWrap(.settingWidth, columns: 60)
            view.contentDidChange()
        }
        await stalled("stall.wrap_back_1m") {
            _ = document.setWrap(.none, columns: 10240)
            view.contentDidChange()
        }
        let target = FileManager.default.temporaryDirectory.appendingPathComponent("sakura-perf/stall-saved.txt")
        // 性能第 10 步：和用户按「上書き保存」相同的路（SakuraDocument.writeSafely：写出超过 50 ms 时剩下的在别的线程做）
        // 保存的期间给别的窗口（small）打 3 个字：保存还没完就进去（留到保存完才进去的算没处理）
        let smallBefore = small.document.text.count
        var keysNotHandled = 3
        await stalled("stall.save_1m") {
            if let saving = view.sakuraDocument, let smallWindow = small.window {
                for _ in 0..<3 {
                    if let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                                                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: smallWindow.windowNumber,
                                                    context: nil, characters: "a", charactersIgnoringModifiers: "a",
                                                    isARepeat: false, keyCode: 0) {
                        NSApp.postEvent(event, atStart: false)
                    }
                }
                saving.saveAllowsOtherWindowInput = true
                try? saving.writeSafely(to: target, ofType: "public.plain-text", for: .saveToOperation)
                keysNotHandled = 3 - (LongOperationProgress.last?.dispatchedInputCount ?? 0)
            } else {
                _ = document.save(to: target.path)
            }
        }
        await settle()
        emit(["name": "stall.save_1m.other_window_keys_not_handled", "value": keysNotHandled, "unit": "count"])
        emit(["name": "stall.save_1m.other_window_typed", "value": small.document.text.count - smallBefore, "unit": "count"])
        for _ in 0..<3 { _ = small.runKeyCommand(30210) }	// F_UNDO
        emit(["name": "stall.save_1m.saved_bytes", "unit": "count",
              "value": ((try? FileManager.default.attributesOfItem(atPath: target.path))?[.size] as? Int) ?? -1])
        try? FileManager.default.removeItem(at: target)
        await stalled("stall.replace_all_1m") {
            _ = view.runKeyCommand(30350)
            view.setSearchKey("lazy dog", options: [])
            _ = view.replaceAllCommand("LAZY CAT", options: EditorReplaceOptions())
        }
        await stalled("stall.close_1m") { closeWithoutSaving(view) }
        focus(small)
        await settle()
    }
}
