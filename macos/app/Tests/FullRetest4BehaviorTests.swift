// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge
import UniformTypeIdentifiers
import XCTest

/// 第 4 次全面重测で「保存しか確かめていない」設定の補测：設定を変えると App の動きが変わること。
/// 期待値は原版 sakura_core の実装から取る（各テストのコメントに原版の場所）。見つけた原版との差 4 つは a8c0501 で直した（Retest4FixUITests も）。
/// 核心库側の補测は macos/core/tests/test-mac-retest4.cpp ほか。
final class FullRetest4BehaviorTests: XCTestCase {
    private var workDir: URL!
    private var documents: [SakuraDocument] = []
    private var savedSettings: [(section: String, key: String, value: String)] = []

    override func setUpWithError() throws {
        _ = TestCore.home
        _ = NSApplication.shared
        workDir = TestCore.home.appendingPathComponent("retest4-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: workDir, withIntermediateDirectories: true)
        EditorTextView.messageHandler = { _ in }
    }

    override func tearDown() {
        for document in documents {
            for controller in document.windowControllers {
                controller.window?.orderOut(nil)
                document.removeWindowController(controller)
            }
        }
        documents = []
        for saved in savedSettings.reversed() {
            _ = EditorCore.setCommonSetting(saved.value, section: saved.section, key: saved.key)
        }
        savedSettings = []
        EditorTextView.messageHandler = nil
        try? FileManager.default.removeItem(at: workDir)
    }

    /// 設定を変える（テストの後で元に戻す）
    private func set(_ value: String, section: String = "Common", key: String) {
        savedSettings.append((section, key, EditorCore.commonSetting(section: section, key: key) ?? "0"))
        XCTAssertTrue(EditorCore.setCommonSetting(value, section: section, key: key), "\(section)/\(key)")
    }

    /// 拡張子のタイプ別設定の節（Types(N)）
    private func typeSection(_ ext: String) -> String { "Types(\(EditorCore.typeIndex(ofExtension: ext)))" }

    private func write(_ name: String, _ text: String) throws -> URL {
        let url = workDir.appendingPathComponent(name)
        try Data(text.utf8).write(to: url)
        return url
    }

    private func open(_ url: URL) throws -> (SakuraDocument, EditorTextView) {
        let document = try SakuraDocument(contentsOf: url, ofType: "public.plain-text")
        document.makeWindowControllers()
        documents.append(document)
        let view = try XCTUnwrap(document.windowControllers.first as? EditorWindowController).textView
        return (document, view)
    }

    private func pos(_ line: Int, _ column: Int) -> EditorPosition { EditorPosition(line: line, column: column) }

    // MARK: - P0035 ウィンドウ「ルーラーとテキストの隙間」

    /// 原版 CEditView::Create・OnChangeSetting：SetTopYohaku(m_nRulerBottomSpace)、本文の上端 = 隙間 + ルーラー高さ（ルーラーを表示するとき）
    func testRulerBottomSpaceMovesTextDown() throws {
        set("10", key: "nRulerBottomSpace")
        let (_, view) = try open(write("ruler.txt", "abc\n"))
        let scrollView = try XCTUnwrap(view.enclosingScrollView as? EditorPaneScrollView)
        XCTAssertTrue(scrollView.isRulerVisible)
        XCTAssertEqual(scrollView.rulerThickness, EditorRulerView.rulerHeight + 10, "ルーラー 13 + 隙間 10")
        set("0", key: "nRulerBottomSpace")
        let (_, view0) = try open(write("ruler0.txt", "abc\n"))
        let scrollView0 = try XCTUnwrap(view0.enclosingScrollView as? EditorPaneScrollView)
        XCTAssertEqual(scrollView0.rulerThickness, EditorRulerView.rulerHeight)
    }

    /// 原版はルーラーを表示しないときも隙間を空ける（CEditView::Create：SetAreaTop(GetTopYohaku()) の後、ルーラー表示のときだけ高さを足す）
    func testRulerBottomSpaceIsKeptWhenRulerIsHidden() throws {
        set("10", key: "nRulerBottomSpace")
        let section = typeSection("txt")
        let ruler = EditorCore.commonSetting(section: section, key: "C[RUL]") ?? "1,0,000000,ffffff,0"
        set("0" + ruler.drop(while: { $0 != "," }), section: section, key: "C[RUL]")
        let (_, view) = try open(write("ruler-hidden.txt", "abc\n"))
        let scrollView = try XCTUnwrap(view.enclosingScrollView as? EditorPaneScrollView)
        XCTAssertFalse(view.color(.ruler).display)
        XCTAssertFalse(scrollView.isRulerVisible)
        XCTAssertEqual(scrollView.rulerThickness, 10, "ルーラーなしでも上に 10 点の隙間")
        XCTAssertEqual(try XCTUnwrap(scrollView.rulerView).frame.height, 10, "本文の上に 10 点")
        // 隙間は本文の背景色、行番号の幅は行番号の背景色（原版 OnPaint）
        let window = try XCTUnwrap(view.window)
        window.setContentSize(NSSize(width: 400, height: 200))
        window.displayIfNeeded()
        let rulerView = try XCTUnwrap(scrollView.rulerView)
        XCTAssertFalse(rulerView.isHidden)
        let rep = try XCTUnwrap(rulerView.bitmapImageRepForCachingDisplay(in: rulerView.bounds))
        rulerView.cacheDisplay(in: rulerView.bounds, to: rep)
        func color(_ x: CGFloat) -> NSColor? { rep.colorAt(x: Int(x * rep.size.width > 0 ? x * CGFloat(rep.pixelsWide) / rep.size.width : 0), y: rep.pixelsHigh / 2)?.usingColorSpace(.sRGB) }
        let textBack = EditorTextView.nsColor(view.color(.text).back).usingColorSpace(.sRGB)
        let gutterBack = EditorTextView.nsColor(view.color(.lineNumber).back).usingColorSpace(.sRGB)
        func near(_ a: NSColor?, _ b: NSColor?) -> Bool {
            guard let a, let b else { return false }
            return abs(a.redComponent - b.redComponent) < 0.05 && abs(a.greenComponent - b.greenComponent) < 0.05 && abs(a.blueComponent - b.blueComponent) < 0.05
        }
        XCTAssertTrue(near(color(view.gutterWidth + 40), textBack), "本文の背景色 \(String(describing: color(view.gutterWidth + 40)))")
        XCTAssertTrue(near(color(view.gutterWidth / 2), gutterBack), "行番号の背景色 \(String(describing: color(view.gutterWidth / 2)))")
    }

    /// 色だけ変えたとき（タイプ別設定 カラー で行番号・テキストの背景色を変えて OK）：ルーラーの行番号の帯・隙間も描き直す。
    /// 原版は PM_CHANGESETTING_TYPE で全体を再描画する（CEditWnd::OnChangeSetting → RedrawAllViews）
    func testRulerGapRedrawsWhenColorsChange() throws {
        set("10", key: "nRulerBottomSpace")
        let section = typeSection("txt")
        let original = EditorCore.commonSetting(section: section, key: "C[RUL]") ?? "1,0,000000,ffffff,0"
        for shown in [true, false] {
            set((shown ? "1" : "0") + original.drop(while: { $0 != "," }), section: section, key: "C[RUL]")
            let (_, view) = try open(write("ruler-color-\(shown).txt", "abc\n"))
            let scrollView = try XCTUnwrap(view.enclosingScrollView as? EditorPaneScrollView)
            XCTAssertEqual(scrollView.isRulerVisible, shown)
            let ruler = try XCTUnwrap(view.rulerView)
            view.window?.displayIfNeeded()
            for key in ["C[LNO]", "C[TXT]"] {
                let value = EditorCore.commonSetting(section: section, key: key) ?? "1,0,000000,ffffff,0"
                var fields = value.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
                fields[3] = fields[3] == "00ff00" ? "ff00ff" : "00ff00"
                set(fields.joined(separator: ","), section: section, key: key)
                let before = ruler.fullInvalidationCount
                NotificationCenter.default.post(name: TypeSettingsWindowController.didChangeNotification, object: nil,
                                                userInfo: ["index": view.document.typeIndex])
                XCTAssertGreaterThan(ruler.fullInvalidationCount, before, "\(key) の背景色を変えたら描き直す（ルーラー\(shown ? "あり" : "なし")）")
                view.window?.displayIfNeeded()
            }
        }
    }

    /// ルーラーなし（隙間だけ）でも、行番号の桁が増えて行番号の帯が広がったら隙間を描き直す（999 行 → 1000 行）
    func testRulerGapFollowsLineNumberWidth() throws {
        set("10", key: "nRulerBottomSpace")
        let section = typeSection("txt")
        let original = EditorCore.commonSetting(section: section, key: "C[RUL]") ?? "1,0,000000,ffffff,0"
        set("0" + original.drop(while: { $0 != "," }), section: section, key: "C[RUL]")
        let (_, view) = try open(write("ruler-width.txt", String(repeating: "x\n", count: 998) + "x"))
        let ruler = try XCTUnwrap(view.rulerView)
        view.window?.displayIfNeeded()
        let width = view.gutterWidth, before = ruler.fullInvalidationCount
        view.setCaret(EditorPosition(line: 998, column: 1))
        view.window?.makeFirstResponder(view)
        for _ in 0..<3 { view.insertNewline(nil) }
        XCTAssertGreaterThan(view.gutterWidth, width, "1000 行で行番号の帯が広がる")
        XCTAssertGreaterThan(ruler.fullInvalidationCount, before, "隙間の行番号の帯も描き直す")
    }

    // MARK: - P0083 編集「矩形選択の移動で選択をロックする」

    /// 原版 CViewCommander::Sub_BoxSelectLock：(矩形選択)カーソル移動の始めに Command_BEGIN_BOXSELECT(m_bBoxSelectLock)。
    /// ロックすると、その後の普通のカーソル移動（F_RIGHT は Command_RIGHT(m_bSelectingLock)）も矩形選択を広げる
    func testBoxSelectLockKeepsSelectingAfterPlainMove() throws {
        for lock in [true, false] {
            set(lock ? "1" : "0", key: "bBoxSelectLock")
            let (_, view) = try open(write("box-\(lock).txt", "abcdef\nghijkl\n"))
            view.setCaret(pos(0, 0))
            XCTAssertTrue(CommandTable.perform(30514, from: view), "F_RIGHT_BOX")
            XCTAssertTrue(view.isBoxSelection)
            XCTAssertEqual(view.selectingLock, lock)
            XCTAssertTrue(CommandTable.perform(30314, from: view), "F_RIGHT")
            if lock {
                XCTAssertTrue(view.isBoxSelection, "ロック中は矩形選択のまま")
                XCTAssertTrue(view.hasSelection)
                XCTAssertEqual(view.caret.column, 2, "選択を広げながら右へ")
            } else {
                XCTAssertFalse(view.isBoxSelection, "ロックしないと普通の移動で解除")
                XCTAssertFalse(view.hasSelection)
            }
        }
    }

    // MARK: - P0093 ファイル「無変更でも上書きする」

    /// 原版 IsFuncEnable の F_FILESAVE（無変更なら m_bEnableUnmodifiedOverwrite のときだけ）、
    /// CDocFileOperation::DoSaveFlow（無変更でも設定があれば書き込む）
    func testUnmodifiedOverwrite() throws {
        let url = try write("unmodified.txt", "abc\n")
        let old = Date(timeIntervalSince1970: 1_700_000_000)
        try FileManager.default.setAttributes([.modificationDate: old], ofItemAtPath: url.path)
        let (document, _) = try open(url)
        let item = NSMenuItem(title: "", action: #selector(NSDocument.save(_:)), keyEquivalent: "")
        set("0", key: "bEnableUnmodifiedOverwrite")
        XCTAssertFalse(document.validateUserInterfaceItem(item), "無変更なら上書き保存できない")
        set("1", key: "bEnableUnmodifiedOverwrite")
        XCTAssertTrue(document.validateUserInterfaceItem(item), "無変更でも上書き保存できる")
        document.save(nil)
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        let date = try XCTUnwrap(FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as? Date)
        XCTAssertGreaterThan(date, old.addingTimeInterval(60), "書き込んだ")
        XCTAssertEqual("abc\n", try String(contentsOf: url, encoding: .utf8))
    }

    // MARK: - P0095・P0096 ファイル「新規から保存時は全ファイル表示」「新規以外から保存時は全ファイル表示」

    /// 原版 CDocFileOperation::SaveFileDialog：ファイルの種類はタイプ別設定の拡張子（ConvertTypesExtToDlgExt）。
    /// 設定が ON のときだけ「;*.*」を足して全部のファイルを表示する
    /// 名前は縛らない（allowedContentTypes は空、拡張子を変えない）。一覧だけ delegate で絞る
    func testSaveDialogFilterFollowsTheSettings() throws {
        let workCpp = try write("filter.cpp", "int x;\n")
        let (document, _) = try open(workCpp)
        set("1", key: "bNoFilterSaveFile")
        XCTAssertNil(document.saveFilterPatterns, "全ファイル表示")
        let all = NSSavePanel()
        XCTAssertTrue(document.prepareSavePanel(all))
        XCTAssertTrue(all.allowedContentTypes.isEmpty)
        let allFilter = try XCTUnwrap(all.delegate as? SaveFileFilter)
        XCTAssertTrue(allFilter.accepts(try write("other.xyz", "")))
        set("0", key: "bNoFilterSaveFile")
        let patterns = try XCTUnwrap(document.saveFilterPatterns)
        XCTAssertEqual(patterns.first, "*.cpp", "今の拡張子が先頭")
        XCTAssertTrue(patterns.contains("*.h"), "\(patterns)")
        let filtered = NSSavePanel()
        XCTAssertTrue(document.prepareSavePanel(filtered))
        XCTAssertTrue(filtered.allowedContentTypes.isEmpty, "名前の拡張子は縛らない")
        XCTAssertTrue(filtered.allowsOtherFileTypes)
        XCTAssertEqual(filtered.nameFieldStringValue, "filter.cpp")
        let filter = try XCTUnwrap(filtered.delegate as? SaveFileFilter)
        XCTAssertTrue(filter.accepts(workCpp))
        XCTAssertTrue(filter.accepts(try write("UPPER.H", "")), "大文字小文字は区別しない")
        XCTAssertFalse(filter.accepts(try write("other.xyz", "")), "タイプ別設定の拡張子だけ")
        XCTAssertTrue(filter.accepts(workDir), "フォルダはいつも")
        XCTAssertNil(document.fileNameExtension(forType: "public.plain-text", saveOperation: .saveAsOperation), "拡張子を付け足さない")
    }

    func testSaveDialogFilterForNewDocument() throws {
        let document = SakuraDocument()
        document.makeWindowControllers()
        documents.append(document)
        set("1", key: "bNoFilterSaveNew")
        XCTAssertNil(document.saveFilterPatterns, "全ファイル表示")
        set("0", key: "bNoFilterSaveNew")
        XCTAssertEqual(document.saveFilterPatterns, ["*.txt"], "無題は基本タイプ：*.txt だけ")
        let filtered = NSSavePanel()
        XCTAssertTrue(document.prepareSavePanel(filtered))
        let filter = try XCTUnwrap(filtered.delegate as? SaveFileFilter)
        XCTAssertTrue(filter.accepts(try write("a.TXT", "")))
        XCTAssertFalse(filter.accepts(try write("a.cpp", "")))
    }

    /// 原版 ConvertTypesExtToDlgExt
    func testDialogPatternsFollowTheOriginal() {
        XCTAssertEqual(SakuraDocument.dialogPatterns(typeExts: "c,cpp;h .hpp", ext: "cpp"), ["*.cpp", "*.c", "*.h", "*.hpp"])
        XCTAssertEqual(SakuraDocument.dialogPatterns(typeExts: "c,CPP", ext: "cpp"), ["*.cpp", "*.c"], "今の拡張子は 2 度出さない")
        XCTAssertEqual(SakuraDocument.dialogPatterns(typeExts: "Makefile*,mk", ext: ""), ["Makefile*", "*.mk"], "ワイルドカード入りはそのまま")
    }

    // MARK: - P0230 タイプ別 ウィンドウ「文書アイコンを使う」

    /// 原版 CDocType::SetDocumentIcon・CEditWnd::SetDocumentTypeIcon：使うときはファイルの種類のアイコン、使わないときは App のアイコン
    func testDocumentIconFollowsTypeSetting() throws {
        let section = typeSection("txt")
        set("0", section: section, key: "bUseDocumentIcon")
        let (_, off) = try open(write("icon-off.txt", "a\n"))
        XCTAssertFalse(off.settings.useDocumentIcon)
        let tabOff = TabBarView.Tab(id: ObjectIdentifier(off), title: "a", toolTip: "", path: off.document.path,
                                    useDocumentIcon: off.settings.useDocumentIcon)
        XCTAssertTrue(TabBarView.icon(for: tabOff) === NSApp.applicationIconImage)
        set("1", section: section, key: "bUseDocumentIcon")
        let (_, on) = try open(write("icon-on.txt", "a\n"))
        XCTAssertTrue(on.settings.useDocumentIcon)
        let tabOn = TabBarView.Tab(id: ObjectIdentifier(on), title: "a", toolTip: "", path: on.document.path,
                                   useDocumentIcon: on.settings.useDocumentIcon)
        XCTAssertFalse(TabBarView.icon(for: tabOn) === NSApp.applicationIconImage)
    }

    // MARK: - P0231・P0233・P0234 タイプ別 ウィンドウ「背景画像」の繰り返し・スクロール

    /// 原版 CEditView::DrawBackImage の置き方を整数でそのまま計算する（窓の座標。col・row は表示の左端の桁・先頭の行）
    private func originalTiles(area: (l: Int, t: Int, r: Int, b: Int), w: Int, h: Int, position: Int, repeatX: Bool, repeatY: Bool,
                               scrollX: Bool, scrollY: Bool, col: Int, row: Int, cw: Int, lh: Int) -> Set<[Int]> {
        var left = 0, top = 0
        switch position {
        case 1, 3, 8: left = area.r - w
        case 4, 5, 6: left = area.l + (area.r - area.l) / 2 - w / 2
        default: left = area.l
        }
        switch position {
        case 2, 3, 6: top = area.b - h
        case 4, 7, 8: top = area.t + (area.b - area.t) / 2 - h / 2
        default: top = area.t
        }
        if scrollX {
            let tile = repeatX ? w : Int(Int32.max)
            left -= ((col % tile) * cw) % tile
        }
        if scrollY {
            let tile = repeatY ? h : Int(Int32.max)
            top -= ((row % tile) * lh) % tile
        }
        if repeatX && 0 < left { left = left % w - w }
        if repeatY && 0 < top { top = top % h - h }
        var result = Set<[Int]>()
        var y = top
        while y <= area.b {
            var x = left
            while x <= area.r {
                if x < area.r && x + w > area.l && y < area.b && y + h > area.t { result.insert([x, y]) }
                x += w
                if !repeatX { break }
            }
            y += h
            if !repeatY { break }
        }
        return result
    }

    func testBackgroundImageRepeatAndScrollFollowTheOriginal() throws {
        // 設定がビューの設定になる
        let section = typeSection("txt")
        set("1", section: section, key: "bgImgRepeartX")
        set("0", section: section, key: "bgImgRepeartY")
        set("1", section: section, key: "bgImgScrollX")
        set("0", section: section, key: "bgImgScrollY")
        let (_, view) = try open(write("bg.txt", "a\n"))
        XCTAssertTrue(view.settings.backgroundImageRepeatX)
        XCTAssertFalse(view.settings.backgroundImageRepeatY)
        XCTAssertTrue(view.settings.backgroundImageScrollX)
        XCTAssertFalse(view.settings.backgroundImageScrollY)

        // 置き方は原版と同じ（窓の座標で比べる。Mac 版は文書の座標なのでスクロールの分を引く）
        let area = (l: 40, t: 13, r: 240, b: 133)
        let cw = 8, lh = 18
        for position in 0...8 {
            for flags in 0..<16 {
                let repeatX = flags & 1 != 0, repeatY = flags & 2 != 0, scrollX = flags & 4 != 0, scrollY = flags & 8 != 0
                for (col, row) in [(0, 0), (7, 3), (45, 21)] {
                    let expected = originalTiles(area: area, w: 30, h: 20, position: position, repeatX: repeatX, repeatY: repeatY,
                                                 scrollX: scrollX, scrollY: scrollY, col: col, row: row, cw: cw, lh: lh)
                    let sx = CGFloat(col * cw), sy = CGFloat(row * lh)
                    let mac = EditorTextView.backgroundImageOrigins(
                        area: NSRect(x: CGFloat(area.l) + sx, y: CGFloat(area.t) + sy, width: CGFloat(area.r - area.l), height: CGFloat(area.b - area.t)),
                        imageSize: NSSize(width: 30, height: 20), position: position, offset: .zero,
                        repeatX: repeatX, repeatY: repeatY, scrollX: scrollX, scrollY: scrollY, scroll: NSPoint(x: sx, y: sy))
                    let got = Set(mac.map { [Int(($0.x - sx).rounded()), Int(($0.y - sy).rounded())] }
                        .filter { $0[0] < area.r && $0[0] + 30 > area.l && $0[1] < area.b && $0[1] + 20 > area.t })
                    XCTAssertEqual(got, expected, "位置 \(position) 繰り返し \(repeatX)/\(repeatY) スクロール \(scrollX)/\(scrollY) 桁 \(col) 行 \(row)")
                }
            }
        }
    }

    // MARK: - P0236 タイプ別 ウィンドウ「行番号区切り」

    /// 行番号の右端の縦線の所（x = 行番号の幅 − 2）が、行番号の背景と違う色か
    private func separatorIsDrawn(_ view: EditorTextView) throws -> Bool {
        view.window?.setContentSize(NSSize(width: 400, height: 200))
        view.layoutSubtreeIfNeeded()
        let rect = NSRect(x: 0, y: 0, width: view.gutterWidth, height: view.lineHeight)
        let rep = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: rect))
        view.cacheDisplay(in: rect, to: rep)
        let scale = CGFloat(rep.pixelsWide) / rect.width
        let y = Int(view.lineHeight / 2 * scale)
        func color(_ x: CGFloat) -> NSColor {
            let c = rep.colorAt(x: Int(x * scale), y: y) ?? .clear
            return c.usingColorSpace(.sRGB) ?? c
        }
        // 比べる背景は行番号の左端（番号・区切り文字の字形がかからない所）
        let line = color(view.gutterWidth - 1.5), back = color(1.5)
        return abs(line.redComponent - back.redComponent) + abs(line.greenComponent - back.greenComponent)
            + abs(line.blueComponent - back.blueComponent) > 0.1
    }

    /// 原版 CTextDrawer::DispLineNumber：行番号区切り 0 なし、1 縦線（行番号の文字色）、2 任意の文字（行番号の後ろに cLineTermChar）
    func testLineNumberSeparatorType() throws {
        let section = typeSection("txt")
        let ints = (EditorCore.commonSetting(section: section, key: "nInts") ?? "").split(separator: ",").map(String.init)
        XCTAssertGreaterThan(ints.count, 8)
        func setTermType(_ value: Int) {
            var changed = ints
            changed[8] = String(value)	// 原版 ShareData_IO_Type_One：ints[0x8] = m_nLineTermType
            set(changed.joined(separator: ","), section: section, key: "nInts")
        }
        setTermType(1)
        let (_, line) = try open(write("term1.txt", "a\n"))
        XCTAssertTrue(try separatorIsDrawn(line), "縦線を描く")
        XCTAssertEqual(line.lineNumberText(line.row(0), row: 0).text, "1")
        let width1 = line.gutterWidth
        setTermType(0)
        let (_, none) = try open(write("term0.txt", "a\n"))
        XCTAssertFalse(try separatorIsDrawn(none), "区切りなしは縦線を描かない")
        XCTAssertEqual(none.lineNumberText(none.row(0), row: 0).text, "1")
        setTermType(2)
        set("|", section: section, key: "cLineTermChar")
        let (_, char) = try open(write("term2.txt", "a\n"))
        XCTAssertEqual(char.settings.lineTermType, 2)
        let text = char.lineNumberText(char.row(0), row: 0)
        XCTAssertEqual(text.text, "1", "任意の文字は原版でも描かれない（ExtTextOut に渡す文字数は番号の桁数だけ）")
        XCTAssertEqual(text.columns, 1, "位置は区切りを含めない桁数で決める")
        XCTAssertFalse(try separatorIsDrawn(char), "任意の文字のときは縦線を描かない")
        XCTAssertEqual(char.gutterWidth, width1, "行番号の幅は区切りで変わらない（原版 DetectWidthOfLineNumberArea も区切りを見ない）")
        XCTAssertEqual(none.gutterWidth, width1)
    }
}
