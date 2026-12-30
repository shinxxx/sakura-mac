// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge
import ObjectiveC
import XCTest

/// 第 9 次全面测试：編集画面（表示・スクロール・マウス・変換中の文字）
final class FullRetest9EditorTests: FullRetest9TestCase {

    // MARK: - A17：最後のページより先まで見せているときのピンチ

    /// 大きさの計算の誤差（1e-12 点くらい）では大きさを変えない。変えると、変える → macOS がスクロールし直す → 変える、が止まらず落ちる
    func testTinySizeDifferencesDoNotResizeTheView() throws {
        let (_, view) = try open("tiny.txt", lines(60))
        let size = view.frame.size
        for (dx, dy) in [(0, 1e-9), (0, -1e-9), (1e-9, 0), (-1e-9, 1e-9)] as [(CGFloat, CGFloat)] {
            let nudged = NSSize(width: size.width + dx, height: size.height + dy)
            view.setFrameSize(nudged)
            view.contentDidChange()
            XCTAssertEqual(view.frame.size, nudged, "誤差（\(dx)、\(dy)）では大きさを変えない")
        }
        // 本当に変わったときは変える
        view.setFrameSize(NSSize(width: size.width, height: size.height + 0.5))
        view.contentDidChange()
        XCTAssertEqual(view.frame.height, size.height, accuracy: 0.001)
        type(view, String(repeating: "x\n", count: 20))
        XCTAssertGreaterThan(view.frame.height, size.height + view.lineHeight * 19)
    }

    /// 「カーソル行をウィンドウ中央へ」のあと、拡大・縮小・打つ・スクロールしても、大きさの変更が入れ子にならない
    func testPinchingBeyondTheLastPage() throws {
        let savedHaptic = EditorWindowController.pinchHaptic
        EditorWindowController.pinchHaptic = { }
        SizeDepth.start()
        defer { SizeDepth.stop(); EditorWindowController.pinchHaptic = savedHaptic }
        struct Random { var s: UInt64; mutating func next(_ n: Int) -> Int { s = s &* 6364136223846793005 &+ 1442695040888963407; return Int((s >> 33) % UInt64(n)) } }
        for seed in 1 ... 40 {
            var r = Random(s: UInt64(seed) &* 0x9E37_79B9_7F4A_7C15)
            let count = [3, 12, 40, 200][r.next(4)]
            let (document, view) = try open("over\(seed).txt", (0 ..< count).map { "\($0) 行目の文章です。" + String(repeating: "abc ", count: $0 % 30) }.joined(separator: "\n"))
            let controller = try XCTUnwrap(document.editorWindowController), window = try XCTUnwrap(controller.window)
            window.setFrame(NSRect(x: 60, y: 100, width: 420 + r.next(580), height: 260 + r.next(540)), display: true)
            view.setCaret(pos(max(0, count - 1 - r.next(6)), 0))
            var log = ["種 \(seed)：\(count) 行、窓口 \(window.frame.size)"]
            func pinch(_ amount: CGFloat, _ steps: Int) {
                let visible = view.visibleRect
                let at = view.convert(NSPoint(x: visible.midX, y: visible.minY + visible.height * CGFloat(r.next(100)) / 100), to: nil)
                for step in 0 ... steps {
                    controller.pinch(in: view, by: step == steps ? 0 : amount, phase: step == 0 ? .began : step == steps ? .ended : .changed, at: at)
                }
                log.append("ピンチ \(amount)×\(steps) → \(controller.pinchZoom.zoom)")
            }
            if r.next(2) == 0 { view.curLineCenter(nil) } else { view.curLineTop(nil) }
            for _ in 0 ..< 6 where SizeDepth.deepest < 40 {
                switch r.next(4) {
                case 0: type(view, "あ"); log.append("打つ")
                case 1: view.moveUp(nil); log.append("↑")
                default: pinch(CGFloat(r.next(270) - 120) / 1000, 2 + r.next(8))
                }
            }
            XCTAssertLessThan(SizeDepth.deepest, 40, log.joined(separator: "、"))
            SizeDepth.deepest = 0
            close(document)
        }
    }

    // MARK: - B24：インクリメンタルサーチ中、変換中のまま本文を押す

    func testClickingWhileComposingInIncrementalSearch() throws {
        let text = "あいう\nかな\nさしす\nかな\n"
        let (document, view) = try open("isearch.txt", text)
        for forward in [true, false] {
            view.clearSelection()
            view.setCaret(forward ? pos(0, 0) : pos(4, 0))
            view.isearchEnter(.normal, forward: forward)
            view.isearchAdd("か")
            mark(view, "な")
            click(view, middle(view, 2, 0))
            XCTAssertEqual(document.editor.text, text, "見つけた語は変わらない")
            XCTAssertFalse(view.hasMarkedText(), "変換中の文字は残らない")
            XCTAssertFalse(view.isearch.isActive)
        }
        XCTAssertFalse(document.editor.isModified)
    }

    // MARK: - B25：拡大しているときの「フォント設定」

    func testChangingTheFontWhileZoomedKeepsTheBaseSize() throws {
        // フォントパネルで選んだ：NSFontManager.convertFont: の答えを替える（共有の一つしかないので、サブクラスは作れない）
        var change: (NSFont) -> NSFont = { $0 }
        let manager = NSFontManager.shared, method = try XCTUnwrap(class_getInstanceMethod(object_getClass(manager), Selector(("convertFont:"))))
        let block: @convention(block) (NSFontManager, NSFont) -> NSFont = { _, font in change(font) }
        let original = method_setImplementation(method, imp_implementationWithBlock(block))
        defer {
            method_setImplementation(method, original)
            EditorTextView.resetFont()
            NotificationCenter.default.post(name: EditorTextView.fontDidChangeNotification, object: nil)
        }
        let (_, view) = try open("zoomfont.txt", "abc\n")
        let base = EditorTextView.fontSize
        EditorTextView.zoomFont(steps: 4)
        XCTAssertGreaterThan(EditorTextView.displayFontSize, base + 1)
        change = { NSFont(name: "Menlo-Regular", size: $0.pointSize)! }
        view.changeFont(manager)
        XCTAssertEqual(EditorTextView.fontName, "Menlo-Regular")
        XCTAssertEqual(EditorTextView.fontSize, base, "書体だけ変えたら、ふだんの大きさはそのまま")
        // 大きさも選んだら、その大きさ
        change = { NSFont(descriptor: $0.fontDescriptor, size: 20)! }
        view.changeFont(manager)
        XCTAssertEqual(EditorTextView.fontSize, 20)
    }

    // MARK: - B26：「行番号とテキストの隙間」を変えたら折り返す桁も変わる

    func testWrapFollowsTheLineNumberGap() throws {
        set(["nLineNumberRightSpace": "0"])
        defer { commonSettingsChanged() }
        let (_, view) = try open("gap.txt", (1 ... 60).map { "line \($0) " + String(repeating: "abcdefghij ", count: 30) }.joined(separator: "\n"))
        view.wrapWindowWidth(nil)
        spin(0.05)
        func check(_ gap: Int) {
            let columns = CGFloat(view.document.viewSettings.wrapColumns), room = view.visibleRect.width - view.textOriginX
            XCTAssertLessThanOrEqual(columns * view.charWidth, room + 0.5, "隙間 \(gap)：右端の字が切れない（\(columns) 桁）")
            XCTAssertGreaterThan((columns + 2) * view.charWidth, room - view.charWidth, "隙間 \(gap)：右を空けすぎない（\(columns) 桁）")
        }
        check(0)
        for gap in [32, 5, 20, 0] {
            Ini.common.set("nLineNumberRightSpace", gap)
            commonSettingsChanged()
            XCTAssertEqual(view.textOriginX - view.gutterWidth, CGFloat(gap))
            check(gap)
        }
    }

    // MARK: - B31・B32・D65：スクロールして見えてきた所（AppKit が取っておいた絵）、行番号の所の背景画像

    /// 画面の行数・桁数
    private func roomy(_ view: EditorTextView) -> (rows: Int, columns: Int) {
        (Int(view.visibleRect.height / view.lineHeight), Int((view.visibleRect.width - view.textOriginX) / view.charWidth))
    }

    /// 1 色の画像（繰り返す）を背景画像にする
    private func useBackgroundImage(_ view: EditorTextView, _ color: NSColor = NSColor(srgbRed: 0.2, green: 0.8, blue: 0.4, alpha: 1), scrolls: Bool = true) throws {
        let rep = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 37, pixelsHigh: 29, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                                 colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        color.setFill()
        NSRect(x: 0, y: 0, width: 37, height: 29).fill()
        NSGraphicsContext.restoreGraphicsState()
        let url = workDir.appendingPathComponent("back-\(UUID().uuidString).png")
        try XCTUnwrap(rep.representation(using: .png, properties: [:])).write(to: url)
        setType(view, ["bgImgPath": url.path, "bgImgPos": "0", "bgImgRepeartX": "1", "bgImgRepeartY": "1", "bgImgScrollX": scrolls ? "1" : "0", "bgImgScrollY": scrolls ? "1" : "0"])
    }

    /// B31：窓口より数行だけ長い（数桁だけ広い）文書をスクロールしても、背景画像が切れない
    func testBackgroundImageAfterScrollingAShortDocument() throws {
        for scrolls in [true, false] {
            for extra in [1, 3, 6, 12] {
                let (document, view) = try open("back\(extra)\(scrolls).txt", "x\n")
                view.wrapNone(nil)
                try useBackgroundImage(view, scrolls: scrolls)
                let room = roomy(view)
                view.selectAll(nil)
                type(view, (0 ..< room.rows + extra - 1).map { $0 == 3 ? String(repeating: "a", count: room.columns + extra) : "line \($0)" }.joined(separator: "\n"))
                view.setCaret(pos(room.rows / 2, 0))
                view.scroll(.zero)
                spin(0.02)
                XCTAssertGreaterThan(view.frame.height, view.visibleRect.height, "スクロールできる")
                let kept = KeptPicture(view), far = NSPoint(x: view.frame.width - view.visibleRect.width, y: view.frame.height - view.visibleRect.height)
                for (name, to) in [("下へ", NSPoint(x: 0, y: far.y)), ("右へ", far), ("左へ", NSPoint(x: 0, y: far.y)), ("上へ", .zero)] {
                    view.scroll(to)
                    XCTAssertEqual(kept.differences(), 0, "\(extra) 行・桁だけはみ出す文書を\(name)（画像も\(scrolls ? "動く" : "動かない")） \(kept.detail)")
                }
                close(document)
            }
        }
    }

    /// B32：短い文書で、右へスクロールして何かしてから左へ戻ると、行の始めの字がある
    func testLineStartsAfterScrollingBackToTheLeft() throws {
        let operations: [(String, (EditorTextView) -> Void)] = [
            ("打つ", { self.type($0, "x") }), ("↓", { $0.moveDown(nil) }), ("すべて選択", { $0.selectAll(nil) }), ("改行", { $0.insertNewline(nil) }), ("何もしない", { _ in }),
        ]
        for extra in [5, 20, 60] {
            for (name, operate) in operations {
                let (document, view) = try open("start.txt", "x\n")
                view.wrapNone(nil)
                view.selectAll(nil)
                type(view, (0 ..< 12).map { $0 == 4 ? String(repeating: "abcde ", count: (roomy(view).columns + extra) / 6) : "row \($0)" }.joined(separator: "\n"))
                view.setCaret(pos(4, 0))
                view.scroll(.zero)
                spin(0.02)
                let kept = KeptPicture(view)
                view.moveToEndOfLine(nil)
                XCTAssertGreaterThan(view.visibleRect.minX, 0, "右へスクロールした")
                XCTAssertEqual(kept.differences(), 0, "\(name)：右へ動いた後 \(kept.detail)")
                operate(view)
                XCTAssertEqual(kept.differences(), 0, "\(name)：した後 \(kept.detail)")
                // 少しずつ・一度に、左へ戻る
                view.scroll(NSPoint(x: view.visibleRect.minX / 2, y: 0))
                XCTAssertEqual(kept.differences(), 0, "\(name)：途中まで戻った \(kept.detail)")
                view.scroll(.zero)
                XCTAssertEqual(kept.differences(), 0, "\(name)：左の端まで戻った \(kept.detail)")
                close(document)
            }
        }
    }

    /// D65：行番号の所にも背景画像がある（行番号の背景色が本文の背景色と同じとき・行のない所・行番号を出さないとき）
    func testBackgroundImageBehindLineNumbers() throws {
        let (document, view) = try open("numbers.txt", "a\nb\n")
        let green = NSColor(srgbRed: 0.2, green: 0.8, blue: 0.4, alpha: 1)
        try useBackgroundImage(view, green)
        view.window?.makeFirstResponder(nil)
        func isImage(_ c: [Int]) -> Bool { abs(c[0] - 51) < 12 && abs(c[1] - 204) < 12 && abs(c[2] - 102) < 12 }
        let rgb = view.color(.text).back, back = String(format: "%06x", (rgb & 0xFF) << 16 | (rgb & 0xFF00) | (rgb >> 16) & 0xFF)	// 設定は COLORREF（青・緑・赤の順）
        for (name, value, onRows) in [("本文と同じ背景色", "1,0,0000ff,\(back),0", true), ("ほかの背景色", "1,0,0000ff,808080,0", false), ("行番号なし", "0,0,0000ff,\(back),0", true)] {
            let color = TypeColorOverride(document: view.document, name: "LNO", value: value)
            defer { color.restore(view.document) }
            view.typeSettingsReloaded()
            spin(0.02)
            let x = CGFloat(1), below = view.lineTop(8) + 3
            XCTAssertTrue(isImage(KeptPicture.color(view, x: x, y: below)), "\(name)：[EOF] より下の左端 \(KeptPicture.color(view, x: x, y: below))")
            XCTAssertTrue(isImage(KeptPicture.color(view, x: view.textOriginX + 40, y: below)), "\(name)：本文の所")
            XCTAssertEqual(isImage(KeptPicture.color(view, x: x, y: view.lineTop(1) + 2)), onRows, "\(name)：行番号の後ろ \(KeptPicture.color(view, x: x, y: view.lineTop(1) + 2))")
        }
        close(document)
    }

    // MARK: - B36：入力欄に打った字を macOS に変えさせない

    func testTypedTextIsNotRewrittenByMacOS() throws {
        let keys = ["NSAutomaticPeriodSubstitutionEnabled", "NSUserDictionaryReplacementItemsEnabled", "NSAutomaticSpellingCorrectionEnabled"]
        let saved = keys.map { UserDefaults.standard.object(forKey: $0) }
        defer { for (key, value) in zip(keys, saved) { if value == nil { UserDefaults.standard.removeObject(forKey: key) } } }
        EditorTextView.registerInputDefaults()
        for key in keys { XCTAssertEqual(UserDefaults.standard.object(forKey: key) as? Bool, false, key) }
        XCTAssertEqual(UserDefaults.standard.object(forKey: "ApplePressAndHoldEnabled") as? Bool, false)
    }

    // MARK: - C38：変換中のまま押したときの確定は、Return と同じ

    func testClickingCommitsLikeReturn() throws {
        let cases: [(String, (EditorTextView) -> Void)] = [
            ("ふつう", { $0.setCaret(self.pos(1, 3)) }),
            ("範囲選択", { $0.setSelection(from: self.pos(1, 1), to: self.pos(1, 4)) }),
            ("矩形選択", { let unit = Int($0.charWidth); $0.setBoxSelection(EditorBoxRange(top: 0, bottom: 2, left: 2 * unit, right: 4 * unit)) }),
            ("上書きモード", { $0.document.insertMode = false; $0.setCaret(self.pos(1, 3)) }),
            ("行末より右（フリーカーソル）", { $0.setCaretLayout(EditorLayoutPosition(line: 1, x: 20 * Int($0.charWidth))) }),
        ]
        set(["bIsFreeCursorMode": "0"])
        defer { commonSettingsChanged() }
        for (name, prepare) in cases {
            Ini.common.set("bIsFreeCursorMode", name.contains("フリー"))
            commonSettingsChanged()
            var results: [String] = []
            for how in ["Return", "クリック", "ほかの欄へ移る"] {
                let (document, view) = try open("commit.txt", "abcdefgh\nabcdefgh\nabcdefgh\n")
                document.editor.insertMode = true
                view.window?.makeFirstResponder(view)
                prepare(view)
                mark(view, "かな")
                XCTAssertTrue(view.hasMarkedText())
                switch how {
                case "Return": type(view, "かな")
                case "クリック": click(view, middle(view, 2, 0))
                default: view.window?.makeFirstResponder(nil)
                }
                XCTAssertFalse(view.hasMarkedText(), "\(name)・\(how)")
                results.append(document.editor.text)
                document.editor.insertMode = true
                close(document)
            }
            XCTAssertTrue(results[0].contains("かな"), name)
            XCTAssertEqual(results[1], results[0], "\(name)：クリック")
            XCTAssertEqual(results[2], results[0], "\(name)：ほかの欄へ")
        }
    }

    // MARK: - C39：すべて選択の後に分割する

    func testSplittingAfterSelectAll() throws {
        for code in [EditorTextView.splitVCode, EditorTextView.splitHCode, EditorTextView.splitVHCode] {
            for caret in [pos(12, 3), pos(30, 0)] {
                let (document, view) = try open("all.txt", lines(30))
                view.setCaret(caret)
                view.selectAll(nil)
                let all = selected(view)
                XCTAssertEqual(all, document.editor.text)
                let controller = try XCTUnwrap(document.editorWindowController)
                controller.toggleSplit(code)
                let panes = controller.panes.filter { !($0.enclosingScrollView?.isHidden ?? true) }
                XCTAssertGreaterThan(panes.count, 1)
                for (i, pane) in panes.enumerated() { XCTAssertEqual(selected(pane), all, "分割 \(code)、ペイン \(i)") }
                close(document)
            }
        }
    }

    // MARK: - C47・C50：変換中の文字があるまま保存する・ほかのペインへ移る

    /// 「絵文字と記号」・再変換は、選んでいた語を「変換中の文字」にする。そのまま保存しても、語はファイルに残る
    func testSavingWhileReconverting() throws {
        let original = "apple banana cherry\nsecond\n"
        for after in ["そのまま入れる", "空にする", "確定だけ", "何もしない"] {
            let url = try write("reconvert.txt", original)
            let (document, view) = try open(url)
            view.setSelection(from: pos(0, 6), to: pos(0, 12))
            view.setMarkedText("banana", selectedRange: NSRange(location: 0, length: 6), replacementRange: view.selectedRange())
            CommandTable.perform(30103, from: view)	// 上書き保存
            XCTAssertTrue(waitUntil { !document.isDocumentEdited })
            XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), original, after)
            XCTAssertFalse(view.hasMarkedText(), after)
            switch after {
            case "そのまま入れる": view.insertText("", replacementRange: nowhere)
            case "空にする": view.setMarkedText("", selectedRange: NSRange(location: 0, length: 0), replacementRange: nowhere)
            case "確定だけ": view.unmarkText()
            default: break
            }
            XCTAssertEqual(document.editor.text, original, after)
            close(document)
        }
        // ふつうの変換中：画面に見えているとおりに保存する
        let url = try write("compose.txt", original), (document, view) = try open(url)
        view.setCaret(pos(0, 6))
        mark(view, "かな")
        CommandTable.perform(30103, from: view)
        XCTAssertTrue(waitUntil { (try? String(contentsOf: url, encoding: .utf8)) == "apple かなbanana cherry\nsecond\n" }, (try? String(contentsOf: url, encoding: .utf8)) ?? "")
        XCTAssertEqual(document.editor.text, "apple かなbanana cherry\nsecond\n")
    }

    /// 「絵文字と記号」の小さい一覧（macOS）は、変換中の文字を確定しただけでは閉じず、変換中でなくなると Esc も届かない：保存の前に入力をいったん終わらせて閉じる
    func testSavingClosesTheSmallEmojiList() throws {
        let original = "apple banana cherry\nsecond\n"
        defer { InputContextStub.stop() }
        func save(_ document: SakuraDocument, _ view: EditorTextView) {
            CommandTable.perform(30103, from: view)
            XCTAssertTrue(waitUntil { !document.isDocumentEdited })
        }
        // 入力を終わらせると macOS が選んでいた文字を入れる。入れない場合（ほかの版の macOS）も、文字は 1 回だけ入る
        for puts in ["banana", nil] as [String?] {
            let name = puts == nil ? "macOS は入れない" : "macOS が入れる", url = try write("emoji.txt", original), (document, view) = try open(url)
            view.setSelection(from: pos(0, 6), to: pos(0, 12))
            view.setMarkedText("banana", selectedRange: NSRange(location: 0, length: 0), replacementRange: view.selectedRange())
            try InputContextStub.start(view, puts: puts)
            save(document, view)
            XCTAssertEqual(InputContextStub.calls, ["終わる", "始める"], name)
            XCTAssertFalse(view.hasMarkedText(), name)
            XCTAssertEqual(document.editor.text, original, name)
            XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), original, name)
            type(view, "x")
            XCTAssertEqual(document.editor.text, "apple bananax cherry\nsecond\n", "\(name)：続けて打てる")
            close(document)
        }
        // ふつうの変換中は、入力を終わらせない（入力メソッドの状態に触らない）
        let (document, view) = try open("compose2.txt", original)
        view.setCaret(pos(0, 6))
        mark(view, "かな")
        try InputContextStub.start(view, puts: nil)
        save(document, view)
        XCTAssertEqual(InputContextStub.calls, [], "ふつうの変換")
        XCTAssertEqual(document.editor.text, "apple かなbanana cherry\nsecond\n")
        // 入力しているのがほかの窓口なら、その入力を横取りしない
        let (other, _) = try open("other.txt", "1\n"), typing = try XCTUnwrap(other.editorWindowController?.textView)
        view.setSelection(from: pos(1, 0), to: pos(1, 6))
        view.setMarkedText("second", selectedRange: NSRange(location: 0, length: 0), replacementRange: view.selectedRange())
        try InputContextStub.start(typing, puts: nil)
        save(document, view)
        XCTAssertEqual(InputContextStub.calls, [], "ほかの窓口で入力している")
        XCTAssertEqual(document.editor.text, "apple かなbanana cherry\nsecond\n")
    }

    func testComposingThenMovingToAnotherPane() throws {
        let url = try write("panes.txt", lines(60)), (document, view) = try open(url)
        let controller = try XCTUnwrap(document.editorWindowController)
        controller.toggleSplit(EditorTextView.splitVCode)
        let panes = controller.panes.filter { !($0.enclosingScrollView?.isHidden ?? true) }
        XCTAssertEqual(panes.count, 2)
        for (from, to) in [(panes[0], panes[1]), (panes[1], panes[0])] {
            from.window?.makeFirstResponder(from)
            from.setCaret(pos(0, 0))
            mark(from, "かな")
            click(to, middle(to, 1, 2))
            XCTAssertFalse(from.hasMarkedText(), "前のペインに残らない")
            XCTAssertTrue(document.editor.text.hasPrefix("かな"), "文書に入る")
        }
        document.save(nil)
        XCTAssertTrue(waitUntil { !document.isDocumentEdited })
        XCTAssertTrue(try String(contentsOf: url, encoding: .utf8).hasPrefix("かなかなrow1"))
        // 変換中に分割をやめる
        panes[1].window?.makeFirstResponder(panes[1])
        panes[1].setCaret(pos(2, 0))
        mark(panes[1], "きく")
        controller.toggleSplit(EditorTextView.splitVCode)
        XCTAssertTrue(document.editor.text.contains("\nきくrow3"), "見えなくなったペインの文字も入る")
        XCTAssertFalse(view.hasMarkedText())
    }

    // MARK: - D44：ミニマップのいちばん下の、途中までしか見えない行

    func testLastPartlyVisibleRowOfTheMiniMap() throws {
        set(["bDispMiniMap": "1", "nMiniMapWidth": "150", "nMiniMapFontSize": "-2"])
        defer { commonSettingsChanged() }
        let (document, view) = try open("map.txt", (0 ..< 700).map { "line \($0) alpha bravo charlie" }.joined(separator: "\n"))
        let controller = try XCTUnwrap(document.editorWindowController), window = try XCTUnwrap(controller.window)
        if controller.paneArea.miniMap == nil { CommandTable.perform(31104, from: view) }
        let map = try XCTUnwrap(controller.paneArea.miniMap?.mapView)
        let context = try XCTUnwrap(CGContext(data: nil, width: 300, height: 4000, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        // いちばん下に見えている行が途中までになる大きさの窓口
        var last = 0, part: CGFloat = 0
        for height in 520 ... 560 {
            window.setContentSize(NSSize(width: 800, height: height))
            window.contentView?.layoutSubtreeIfNeeded()
            let row = map.renderer.lineHeight * map.scale, y = map.visibleRect.maxY - map.renderer.topMargin * map.scale
            (last, part) = (Int(y / row), (y / row).truncatingRemainder(dividingBy: 1))
            if part > 0.3, part < 0.8 { break }
        }
        XCTAssertGreaterThan(last, 10)
        XCTAssertLessThan(last, 690)
        XCTAssertTrue(part > 0.3 && part < 0.8, "途中までしか見えない行がある（\(part)）")
        for (line, name) in [(last, "いちばん下の、途中までしか見えない行"), (last - 3, "その上の、全部見えている行")] {
            map.needsDisplay = true	// 前に（もっと高い窓口で）描いた物は忘れる
            map.drawRectsOverride = [map.visibleRect]	// 見えている所だけ描いた（AppKit と同じ）
            map.displayIgnoringOpacity(map.visibleRect, in: NSGraphicsContext(cgContext: context, flipped: true))
            map.drawRectsOverride = nil
            map.partialRectsLog = []
            let count = map.fullInvalidationCount
            document.editor.insert("XXXX", at: pos(line, 0))
            controller.paneContentDidChange(view, rowsOnly: true)	// 1 字打ったのと同じ知らせ
            XCTAssertEqual(map.fullInvalidationCount, count, "\(name)：全部は描き直さない")
            let row = map.renderer.lineHeight * map.scale, top = (map.renderer.topMargin + CGFloat(line) * map.renderer.lineHeight) * map.scale
            XCTAssertTrue((map.partialRectsLog ?? []).contains { $0.minY <= top + 0.01 && $0.maxY >= min(top + row, map.visibleRect.maxY) - 0.01 },
                          "\(name)（\(line)）を描き直す：\(map.partialRectsLog ?? [])")
        }
    }

    // MARK: - D54：仮名のある長い行を一部だけ描き直しても、漢字の書き方が変わらない

    func testKanjiFormsWhenDrawingPartOfALine() throws {
        let savedLanguages = UserDefaults.standard.object(forKey: "AppleLanguages")
        UserDefaults.standard.set(["zh-Hans-CN", "ja-JP"], forKey: "AppleLanguages")
        NotificationCenter.default.post(name: NSLocale.currentLocaleDidChangeNotification, object: nil)
        defer {
            if let savedLanguages { UserDefaults.standard.set(savedLanguages, forKey: "AppleLanguages") } else { UserDefaults.standard.removeObject(forKey: "AppleLanguages") }
            NotificationCenter.default.post(name: NSLocale.currentLocaleDidChangeNotification, object: nil)
        }
        try XCTSkipUnless(EditorTextView.defaultTextLanguage == "zh-Hans", "優先言語を中国語にできない（\(EditorTextView.defaultTextLanguage)）")
        let kanji = "直角空海骨令刃戸社神視福羽雪青"
        for (name, text) in [("仮名は始めだけ", "これは日本語。" + String(repeating: kanji, count: 8)), ("仮名は終わりだけ", String(repeating: kanji, count: 8) + "です。"), ("仮名なし", String(repeating: kanji, count: 8))] {
            let (document, view) = try open("forms.txt", text + "\n")
            view.wrapNone(nil)
            view.window?.makeFirstResponder(nil)
            spin(0.02)
            // 少しずつ右へスクロールして、見えてきた所だけを描き足した絵と、全部を描いた絵
            let kept = KeptPicture(view)
            for step in 1 ... 6 {
                view.scroll(NSPoint(x: CGFloat(step) * 90, y: 0))
                view.setNeedsDisplay(NSRect(x: view.visibleRect.maxX - 90, y: 0, width: 90, height: view.bounds.height))	// 見えてきた所
                XCTAssertEqual(kept.differences(), 0, "\(name)：右へ \(step) \(kept.detail)")
            }
            close(document)
        }
    }

    // MARK: - D67：「常に手前に表示」の窓口のフルスクリーン

    func testFullScreenMenuOfTopMostWindow() throws {
        let (document, view) = try open("top.txt", "a\n")
        let window = try XCTUnwrap(document.editorWindowController?.window)
        let item = NSMenuItem(title: "", action: #selector(NSWindow.toggleFullScreen(_:)), keyEquivalent: "")
        window.level = .floating
        XCTAssertTrue(window.validateMenuItem(item), "「常に手前に表示」の窓口でも灰色にならない")
        window.level = .normal
        _ = view
    }

    // MARK: - D68：ほかの窓口へ移る・メニューを開くと、出しているものを終わる

    func testFloatingThingsEndWhenLeavingOrOpeningAMenu() throws {
        let savedTimer = EditorTextView.autoScrollUsesTimer
        EditorTextView.autoScrollUsesTimer = false
        defer { EditorTextView.autoScrollUsesTimer = savedTimer }
        let dictionary = try write("help.khp", "alpha /// first\n")
        let (_, view) = try open("float.txt", lines(100))
        setType(view, ["bUseKeyWordHelp": "1", "KDct[00]": "1,help,\(dictionary.path)", "bUseHokanByFile": "1", "szHokanFile": "", "bUseHokanByKeyword": "0"])
        let window = try XCTUnwrap(view.window)
        KeyWindowStub.start(window)
        defer { KeyWindowStub.stop() }
        window.makeFirstResponder(view)
        func leave() { NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: window) }
        func menu() { NotificationCenter.default.post(name: NSMenu.didBeginTrackingNotification, object: NSMenu()) }
        for (how, act) in [("ほかの窓口へ移る", leave), ("メニューを開く", menu)] {
            CommandTable.perform(30384, from: view)	// オートスクロール
            XCTAssertNotEqual(view.autoScroll.mode, 0)
            act()
            XCTAssertEqual(view.autoScroll.mode, 0, "\(how)：オートスクロール")

            view.setCaret(pos(0, 7))	// row1 al|pha
            CommandTable.perform(31430, from: view)	// 入力補完
            type(view, "")
            view.setCaret(pos(100, 0))
            type(view, "al")
            CommandTable.perform(31430, from: view)
            XCTAssertTrue(view.hokanActive, "\(how)：一覧が出ている（始め）")
            act()
            XCTAssertFalse(view.hokanActive, "\(how)：補完の一覧")
            view.deleteBackward(nil)
            view.deleteBackward(nil)

            XCTAssertTrue(view.showKeywordTip("alpha", at: NSPoint(x: 300, y: 300)))
            XCTAssertEqual(view.keywordTip?.isVisible, true)
            act()
            XCTAssertEqual(view.keywordTip?.isVisible, false, "\(how)：辞書 Tip")
            view.restartKeywordTipTimer()
        }
    }

    // MARK: - D72：選んだ字を、⌥ を先に押したままドラッグする

    func testOptionDragCopiesTheSelection() throws {
        var drags = 0
        EditorTextView.startDrag = { _, _, _ in drags += 1 }
        let (_, view) = try open("drag.txt", lines(40))
        for (name, flags, want) in [("なし", [], 1), ("⌥", .option, 1), ("⇧", .shift, 0), ("⌘", .command, 0)] as [(String, NSEvent.ModifierFlags, Int)] {
            view.clearSelection()
            view.setSelection(from: pos(1, 5), to: pos(1, 10))
            drags = 0
            let from = middle(view, 1, 7)
            view.mouseDown(with: mouse(.leftMouseDown, view, from, flags: flags))
            for i in 1 ... 6 { view.mouseDragged(with: mouse(.leftMouseDragged, view, NSPoint(x: from.x + CGFloat(i) * 10, y: from.y + CGFloat(i) * 6), flags: flags)) }
            XCTAssertEqual(drags, want, name)
            if want == 1 {
                XCTAssertFalse(view.isBoxSelection, name)
                XCTAssertEqual(selected(view), "alpha", "\(name)：選んだ字はそのまま")
            }
            view.mouseUp(with: mouse(.leftMouseUp, view, NSPoint(x: from.x + 60, y: from.y + 36), flags: flags))
        }
        // 選んでいない所から ⌥ で始めると、今までどおり矩形選択
        view.clearSelection()
        let from = middle(view, 1, 2)
        view.mouseDown(with: mouse(.leftMouseDown, view, from, flags: .option))
        view.mouseDragged(with: mouse(.leftMouseDragged, view, middle(view, 4, 6), flags: .option))
        XCTAssertTrue(view.isBoxSelection)
        view.mouseUp(with: mouse(.leftMouseUp, view, middle(view, 4, 6), flags: .option))
        XCTAssertNotNil(view.validBoxRange)
    }

    // MARK: - D76：2 GB より大きいファイルのプロパティ

    func testPropertyOfAVeryLargeFile() throws {
        let url = try write("big.txt", "a\n"), (document, _) = try open(url)
        for size in [2_147_483_647, 2_576_980_377, 5_000_000_000] as [UInt64] {
            let handle = try FileHandle(forWritingTo: url)
            try handle.truncate(atOffset: size)	// 中身のない穴のあいたファイル：場所は使わない
            try handle.close()
            let text = EditorTextView.filePropertyText(of: document.editor)
            let rest = text.replacingOccurrences(of: url.path, with: "").replacingOccurrences(of: ",", with: "")
            XCTAssertTrue(rest.contains("\(size)"), "\(size)：\(rest)")
            XCTAssertNil(rest.range(of: "-[0-9]{3}", options: .regularExpression), rest)
        }
        try FileHandle(forWritingTo: url).truncate(atOffset: 2)
    }

    // MARK: - D80：マウスで選んでいる途中のキー

    /// 打った字・切り取りなどはすぐに効いて、選ぶのはそこで終わり（離すまでに動かしても選ばない）。
    /// 断ってはいけない：トラックパッドの「3 本指のドラッグ」は、指を離した後も 1 秒ほどボタンを押したままの扱い
    func testKeysEndTheSelectionByTheMouse() throws {
        EditorTextView.isMouseButtonDown = { true }
        let menu = NSMenu(), item = NSMenuItem(title: "切り取り", action: CommandTable.selector(for: 30601), keyEquivalent: "")
        item.tag = 30601
        menu.autoenablesItems = false
        menu.addItem(item)
        defer { KeyWindowStub.stop() }
        let operations: [(String, (EditorTextView) -> Void)] = [
            ("打つ", { self.type($0, "x") }), ("変換を始める", { self.mark($0, "かな") }), ("改行", { $0.doCommand(by: #selector(NSResponder.insertNewline(_:))) }),
            ("元に戻す", { CommandTable.perform(30210, from: $0) }), ("切り取り", { CommandTable.perform(30601, from: $0) }), ("貼り付け", { CommandTable.perform(30604, from: $0) }),
            ("削除", { CommandTable.perform(30221, from: $0) }), ("カーソルの前を削除", { CommandTable.perform(30222, from: $0) }), ("大文字", { CommandTable.perform(30801, from: $0) }),
            ("マクロの InsText", { MacroHost.handleCommand(30606, ["m"], view: $0) }), ("メニューの切り取り（⌘X）", { item.target = $0; menu.performActionForItem(at: 0) }),
        ]
        for (name, operate) in operations {
            let (document, view) = try open("press.txt", lines(30))
            KeyWindowStub.start(try XCTUnwrap(view.window))
            view.pasteboard.clearContents()
            view.pasteboard.setString("PASTE", forType: .string)
            document.editor.insert("ZZ", at: pos(2, 0))
            view.contentDidChange()
            let text = document.editor.text
            func drag(_ line: Int, _ column: CGFloat) { view.mouseDragged(with: mouse(.leftMouseDragged, view, middle(view, line, column))) }
            view.mouseDown(with: mouse(.leftMouseDown, view, middle(view, 1, 5)))
            drag(1, 9)
            XCTAssertFalse(selected(view).isEmpty, name)
            operate(view)
            XCTAssertTrue(document.editor.text != text || view.hasMarkedText(), "\(name)：すぐに効く")
            let after = (document.editor.text, view.caret, view.markedRange(), selected(view))
            if !["変換を始める", "大文字"].contains(name) { XCTAssertEqual(after.3, "", name) }	// この 2 つは選択を残す
            func unchanged(_ what: String) {
                XCTAssertEqual(selected(view), after.3, "\(name)：\(what)")
                XCTAssertEqual(document.editor.text, after.0, "\(name)：\(what)")
                XCTAssertTrue(same(view.caret, after.1), "\(name)：\(what) \(view.caret)")
                XCTAssertEqual(view.markedRange(), after.2, "\(name)：\(what)")
            }
            drag(1, 14)
            drag(6, 3)
            unchanged("続けて動かしても選ばない")
            view.mouseUp(with: mouse(.leftMouseUp, view, middle(view, 6, 3)))
            unchanged("離した")
            view.mouseDown(with: mouse(.leftMouseDown, view, middle(view, 8, 1)))
            drag(8, 6)
            XCTAssertGreaterThan(selected(view).count, 3, "\(name)：次に押したら、また選べる")
            view.mouseUp(with: mouse(.leftMouseUp, view, middle(view, 8, 6)))
            close(document)
        }
    }

    /// 文書を変えない機能・書き換えられないときの入力では、選ぶのを続ける。選択の中を押したまま打ったら、ドラッグにもしない
    func testOnlyChangesEndTheSelectionByTheMouse() throws {
        EditorTextView.isMouseButtonDown = { true }
        var drags = 0
        EditorTextView.startDrag = { _, _, _ in drags += 1 }
        let (document, view) = try open("press.txt", lines(200))
        let text = document.editor.text
        func press(_ line: Int, _ column: CGFloat) { view.mouseDown(with: mouse(.leftMouseDown, view, middle(view, line, column))) }
        func drag(_ line: Int, _ column: CGFloat) { view.mouseDragged(with: mouse(.leftMouseDragged, view, middle(view, line, column))) }
        func release(_ line: Int, _ column: CGFloat) { view.mouseUp(with: mouse(.leftMouseUp, view, middle(view, line, column))) }
        press(1, 5)
        drag(1, 9)
        CommandTable.perform(30602, from: view)	// コピー
        drag(1, 14)
        XCTAssertEqual(selected(view).count, 9, "コピーした後も続けて選べる")
        document.editor.viewMode = true
        type(view, "x")
        mark(view, "か")
        drag(1, 16)
        XCTAssertEqual(selected(view).count, 11, "ビューモードで打っても、続けて選べる")
        document.editor.viewMode = false
        release(1, 16)
        XCTAssertEqual(document.editor.text, text)
        // 選択の中を押したまま
        view.setSelection(from: pos(1, 4), to: pos(1, 12))
        press(1, 6)
        type(view, "x")
        XCTAssertNotEqual(document.editor.text, text)
        drag(3, 10)
        release(3, 10)
        XCTAssertEqual(drags, 0, "打った後はドラッグにならない")
        XCTAssertTrue(same(view.caret, pos(1, 5)), "\(view.caret)")
        view.undo(nil)
        // 窗格の外で止めている間（選びながらスクロールしている）に打った
        view.clearSelection()
        press(3, 2)
        let below = NSPoint(x: middle(view, 3, 2).x, y: view.visibleRect.maxY + 30)
        view.mouseDragged(with: mouse(.leftMouseDragged, view, below))
        let top = view.visibleRect.minY
        XCTAssertTrue(waitUntil { view.visibleRect.minY > top }, "スクロールする")
        type(view, "x")
        let typed = (document.editor.text, view.caret)
        spin(0.15)
        XCTAssertEqual(selected(view), "")
        XCTAssertEqual(document.editor.text, typed.0)
        XCTAssertTrue(same(view.caret, typed.1), "打ったらスクロールも止まる：\(view.caret)")
        view.mouseUp(with: mouse(.leftMouseUp, view, below))
    }

    /// 単語・行の単位で選んでいる途中に文書が短くなっても、選択は文書の中
    func testDocumentGetsShorterWhileSelectingByWords() throws {
        EditorTextView.isMouseButtonDown = { true }
        for clicks in [2, 3] {
            let (document, view) = try open("short.txt", lines(12))
            let at = middle(view, 9, 7)
            view.mouseDown(with: mouse(.leftMouseDown, view, at, clicks: clicks))
            view.mouseDragged(with: mouse(.leftMouseDragged, view, middle(view, 10, 9), clicks: clicks))
            document.editor.delete(EditorRange(from: pos(2, 0), to: document.editor.endPosition))
            view.contentDidChange()
            view.mouseDragged(with: mouse(.leftMouseDragged, view, middle(view, 0, 3), clicks: clicks))
            if let selection = view.selection {
                let end = document.editor.endPosition
                for p in [selection.from, selection.to] {
                    XCTAssertTrue(p.line < end.line || (p.line == end.line && p.column <= end.column), "\(clicks) 回押し：\(p.line):\(p.column)（文書の終わり \(end.line):\(end.column)）")
                }
            }
            view.mouseUp(with: mouse(.leftMouseUp, view, middle(view, 0, 3), clicks: clicks))
            close(document)
        }
    }

    // MARK: - D86・D92：カーソルに付いていく横スクロール

    func testHorizontalScrollKeepsFourColumns() throws {
        let (document, view) = try open("long.txt", String(repeating: "0123456789", count: 40) + "\n")
        view.window?.setContentSize(NSSize(width: 700, height: 400))
        document.editor.setWrap(.none, columns: 80)
        view.contentDidChange()
        spin(0.05)
        view.setCaret(pos(0, 0))
        var right = CGFloat.infinity, left = CGFloat.infinity
        for _ in 0 ..< 200 { view.moveRight(nil); right = min(right, (view.visibleRect.maxX - view.caretRect.minX) / view.charWidth) }
        for _ in 0 ..< 150 { view.moveLeft(nil); left = min(left, (view.caretRect.minX - view.textAreaLeft) / view.charWidth) }
        XCTAssertGreaterThanOrEqual(right, 3.5, "右の余白（桁）")
        XCTAssertGreaterThanOrEqual(left, 3.5, "左の余白（桁）")
        XCTAssertEqual(view.visibleRect.minX.truncatingRemainder(dividingBy: view.charWidth), 0, accuracy: 0.001, "桁の単位でスクロールする")
        // 行の始め・終わり
        view.moveToBeginningOfLine(nil)
        XCTAssertEqual(view.visibleRect.minX, 0)
        view.moveToEndOfLine(nil)
        XCTAssertTrue(view.visibleRect.contains(NSPoint(x: view.caretRect.minX, y: view.caretRect.midY)))
    }

    /// 「折り返さない」で、本文より右の所（フリーカーソル・矩形選択）へも付いていく
    func testCaretBeyondTheTextIsFollowed() throws {
        set(["bIsFreeCursorMode": "1"])
        commonSettingsChanged()
        defer { Ini.common.set("bIsFreeCursorMode", "0"); commonSettingsChanged() }
        let (document, view) = try open("free.txt", lines(20))
        view.window?.setContentSize(NSSize(width: 560, height: 400))
        document.editor.setWrap(.none, columns: 80)
        view.contentDidChange()
        spin(0.05)
        let columns = Int((view.visibleRect.width - view.textOriginX) / view.charWidth)
        func visible(_ what: String, _ x: CGFloat) {
            XCTAssertGreaterThanOrEqual(x, view.textAreaLeft - 0.5, what)
            XCTAssertLessThanOrEqual(x, view.visibleRect.maxX + 0.5, what)
        }
        view.setCaret(pos(1, 0))
        for i in 1 ... columns + 30 { view.moveRight(nil); visible("フリーカーソルで右へ \(i)", view.caretRect.minX) }
        XCTAssertGreaterThan(view.visibleRect.minX, 0)
        let shifted = view.visibleRect.minX
        view.moveLeft(nil)
        XCTAssertEqual(view.visibleRect.minX, shifted, "左へ 1 桁戻っただけでは動かない")
        for i in 1 ... columns + 20 { view.moveLeft(nil); visible("フリーカーソルで左へ \(i)", view.caretRect.minX) }
        view.moveToBeginningOfLine(nil)
        XCTAssertEqual(view.visibleRect.minX, 0)
        // 矩形選択（⌥⇧→ と同じ命令）
        Ini.common.set("bIsFreeCursorMode", "0")
        commonSettingsChanged()
        view.setCaret(pos(1, 0))
        for i in 1 ... columns + 30 {
            CommandTable.perform(30514, from: view)	// F_RIGHT_BOX
            visible("矩形選択で右へ \(i)", view.caretRect.minX)
        }
        XCTAssertGreaterThan(view.visibleRect.minX, 0)
    }

    // MARK: - D91：ルーラーの折り返し桁には数字を書かない

    func testRulerHasNoNumberAtTheWrapColumn() throws {
        let (document, view) = try open("ruler.txt", "text\n")
        view.window?.setContentSize(NSSize(width: 900, height: 400))
        spin(0.05)
        for (columns, last) in [(40, "3"), (45, "4"), (80, "7")] {
            document.editor.setWrap(.settingWidth, columns: columns)
            view.contentDidChange()
            let layout = try XCTUnwrap(view.rulerView?.makeLayout())
            XCTAssertEqual(layout.numbers.last?.text, last, "\(columns) 桁で折り返す")
            XCTAssertEqual(layout.ticks.last?.column, columns, "長い目盛りはある")
        }
    }
}

/// NSView の setFrameSize が入れ子になった深さを数える（testPinchingBeyondTheLastPage）。40 を超えたら止める：落とさずに失敗にする
private enum SizeDepth {
    static var depth = 0, deepest = 0, isOn = false
    static func start() { depth = 0; deepest = 0; if !isOn { isOn = true; exchange() } }
    static func stop() { if isOn { isOn = false; exchange() } }
    private static func exchange() {
        method_exchangeImplementations(class_getInstanceMethod(NSView.self, #selector(NSView.setFrameSize(_:)))!,
                                       class_getInstanceMethod(NSView.self, #selector(NSView.retest9_setFrameSize(_:)))!)
    }
}

private extension NSView {
    @objc dynamic func retest9_setFrameSize(_ size: NSSize) {
        guard let view = self as? EditorTextView else { return retest9_setFrameSize(size) }
        SizeDepth.depth += 1
        SizeDepth.deepest = max(SizeDepth.deepest, SizeDepth.depth)
        if SizeDepth.depth > 40 { view.overscrollTopRow = 0 }
        retest9_setFrameSize(size)
        SizeDepth.depth -= 1
    }
}

/// 一つの窓口を「キーの窓口」と見せる（単体テストでは App が手前にないことがある）
enum KeyWindowStub {
    fileprivate(set) static weak var window: NSWindow?
    private static var isOn = false
    static func start(_ key: NSWindow) { window = key; if !isOn { isOn = true; exchange() } }
    static func stop() { window = nil; if isOn { isOn = false; exchange() } }
    private static func exchange() {
        method_exchangeImplementations(class_getInstanceMethod(NSWindow.self, #selector(getter: NSWindow.isKeyWindow))!,
                                       class_getInstanceMethod(NSWindow.self, #selector(NSWindow.retest9_isKeyWindow))!)
    }
}

private extension NSWindow {
    @objc dynamic func retest9_isKeyWindow() -> Bool { KeyWindowStub.window === self || retest9_isKeyWindow() }
}

/// 一つの編集画面で入力していると見せて、入力を終わらせた・始めた順を記録する。終わらせたときに macOS が入れる文字も決められる
enum InputContextStub {
    fileprivate(set) static weak var context: NSTextInputContext?
    fileprivate(set) static weak var view: EditorTextView?
    fileprivate static var text: String?
    static var calls: [String] = []
    private static var isOn = false
    static func start(_ target: EditorTextView, puts: String?) throws {
        (context, view, text, calls) = (try XCTUnwrap(target.inputContext), target, puts, [])
        if !isOn { isOn = true; exchange() }
    }
    static func stop() { (context, view, text, calls) = (nil, nil, nil, []); if isOn { isOn = false; exchange() } }
    private static func exchange() {
        let type = NSTextInputContext.self
        method_exchangeImplementations(class_getClassMethod(type, #selector(getter: NSTextInputContext.current))!, class_getClassMethod(type, #selector(NSTextInputContext.retest9_current))!)
        method_exchangeImplementations(class_getInstanceMethod(type, #selector(NSTextInputContext.deactivate))!, class_getInstanceMethod(type, #selector(NSTextInputContext.retest9_deactivate))!)
        method_exchangeImplementations(class_getInstanceMethod(type, #selector(NSTextInputContext.activate))!, class_getInstanceMethod(type, #selector(NSTextInputContext.retest9_activate))!)
    }
}

private extension NSTextInputContext {
    @objc dynamic class func retest9_current() -> NSTextInputContext? { InputContextStub.context ?? retest9_current() }
    @objc dynamic func retest9_deactivate() {
        InputContextStub.calls.append("終わる")
        if self === InputContextStub.context, let text = InputContextStub.text { InputContextStub.view?.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0)) }
    }
    @objc dynamic func retest9_activate() { InputContextStub.calls.append("始める") }
}
