// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge
import XCTest

/// 移动鼠标・光标时读的设定用记住的值（1.0.2 的性能优化 P9），拖动文字的途中不取出文字（P11）。
///
/// - 拖着文字经过编辑画面、按住方向键、转滚轮：不重新读共通设定；拖动的途中也不读剪贴板里的文字（大的文字读一次要几百毫秒）
/// - 改了共通设定以后马上生效，打开着的全部窗口都生效
/// - 能放下的东西和以前一样：自己的文字・别的 App 的各种文字・文件・没有文字的东西
final class DragSettingsTests: XCTestCase {
    private var documents: [SakuraDocument] = []
    private var saved: [String: String] = [:]
    private var boards: [NSPasteboard] = []
    private static let keys = ["bUseOLE_DragDrop", "bUseOLE_DropSource", "bIsFreeCursorMode", "nPageScrollByWheel", "nHorizontalScrollByWheel",
                               "nRepeatedMoveCaretNum", "nRepeatedScrollLineNum", "nRepeatedScroll_Smooth", "bDispTabWnd"]

    override func setUpWithError() throws {
        _ = TestCore.home
        _ = NSApplication.shared
        for key in Self.keys { saved[key] = EditorCore.commonSetting(section: "Common", key: key) ?? "" }
        set(["bUseOLE_DragDrop": "1", "bUseOLE_DropSource": "1", "bIsFreeCursorMode": "0", "nPageScrollByWheel": "0", "nHorizontalScrollByWheel": "0",
             "nRepeatedMoveCaretNum": "2", "nRepeatedScrollLineNum": "3", "nRepeatedScroll_Smooth": "0", "bDispTabWnd": "0"])
    }

    override func tearDown() {
        EditorTextView.keyRepeatOverride = nil
        for document in documents {
            document.updateChangeCount(.changeCleared)
            document.close()
        }
        documents = []
        for board in boards { board.releaseGlobally() }
        boards = []
        set(saved)
    }

    // MARK: - 帮手

    private func set(_ values: [String: String]) {
        XCTAssertTrue(EditorCore.setCommonSettings(values, section: "Common"), "\(values)")
    }

    private func open(_ text: String) throws -> EditorTextView {
        let document = SakuraDocument()
        NSDocumentController.shared.addDocument(document)
        document.makeWindowControllers()
        documents.append(document)
        let view = try XCTUnwrap(document.editorWindowController?.textView)
        XCTAssertEqual(document.editor.insert(text, at: EditorPosition(line: 0, column: 0)), .success)
        view.contentDidChange()
        view.setCaret(EditorPosition(line: 0, column: 0))
        document.updateChangeCount(.changeCleared)
        document.showWindows()
        view.window?.layoutIfNeeded()
        return view
    }

    private func board(_ fill: (NSPasteboard) -> Void) -> NSPasteboard {
        let board = NSPasteboard.withUniqueName()
        boards.append(board)
        board.clearContents()
        fill(board)
        return board
    }

    private func point(_ view: EditorTextView, _ row: Int, _ column: CGFloat) -> NSPoint {
        NSPoint(x: view.textAreaLeft + view.charWidth * column, y: view.lineTop(row) + view.lineHeight / 2)
    }

    /// body 的期间，共通设定的各项各读了几次
    private func settingsRead(_ body: () -> Void) -> [String: Int] {
        var read: [String: Int] = [:]
        let selector = #selector(EditorCore.commonSetting(section:key:))
        typealias Original = @convention(c) (AnyObject, Selector, NSString, NSString) -> NSString?
        let spy = CallSpy(object_getClass(EditorCore.self), selector) { original in
            let block: @convention(block) (AnyObject, NSString, NSString) -> NSString? = { type, section, key in
                read[key as String, default: 0] += 1
                return unsafeBitCast(original, to: Original.self)(type, selector, section, key)
            }
            return CallSpy.block(block)
        }
        body()
        spy.stop()
        return read.filter { Self.keys.contains($0.key) }
    }

    /// body 的期间，从剪贴板取了几次文字
    private func textsTaken(_ body: () -> Void) -> Int {
        var taken = 0
        let selector = #selector(NSPasteboard.string(forType:))
        typealias Original = @convention(c) (NSPasteboard, Selector, NSString) -> NSString?
        let spy = CallSpy(NSPasteboard.self, selector) { original in
            let block: @convention(block) (NSPasteboard, NSString) -> NSString? = { board, type in
                taken += 1
                return unsafeBitCast(original, to: Original.self)(board, selector, type)
            }
            return CallSpy.block(block)
        }
        body()
        spy.stop()
        return taken
    }

    // MARK: - 不白读

    /// 拖着文字经过：设定和文字都不重新读，插入的位置照样跟着鼠标
    func testHoveringReadsNeitherTheSettingsNorTheText() throws {
        let view = try open((1...20).map { "line number \($0)\n" }.joined())
        let text = board { $0.setString(String(repeating: "dropped text ", count: 1000), forType: .string) }
        XCTAssertEqual(view.draggingEntered(FakeDrop(view, point(view, 0, 0), text)), .copy)	// 第一次可以读设定
        var positions: [Int] = []
        let hover = {
            for i in 0..<60 {
                XCTAssertEqual(view.draggingUpdated(FakeDrop(view, self.point(view, i % 15, CGFloat(i % 10)), text)), .copy)
                positions.append(view.textDropPosition?.line ?? -1)
            }
        }
        var read: [String: Int] = [:]
        let taken = textsTaken { read = settingsRead(hover) }
        XCTAssertEqual(read, [:], "拖动的途中读了设定")
        XCTAssertEqual(taken, 0, "拖动的途中取了文字")
        XCTAssertEqual(positions, (0..<60).map { $0 % 15 })
        // 鼠标移动时的形状（选中的文字上是箭头）也不重新读
        view.setSelection(from: EditorPosition(line: 0, column: 0), to: EditorPosition(line: 0, column: 4))
        XCTAssertTrue(view.canDragSelection(from: point(view, 0, 2)))	// 第一次可以读
        XCTAssertEqual(settingsRead { for _ in 0..<50 { XCTAssertTrue(view.canDragSelection(from: self.point(view, 0, 2))) } }, [:])
    }

    /// 按住方向键・转滚轮：设定不重新读
    func testKeysAndWheelDoNotReadTheSettings() throws {
        let view = try open((1...60).map { "line number \($0)\n" }.joined())
        EditorTextView.keyRepeatOverride = true
        let move = {
            view.moveRight(nil)
            view.moveDown(nil)
            view.moveLeft(nil)
            _ = EditorTextView.wheelScrollMode(flags: [.shift], buttons: 0)
        }
        move()	// 第一次可以读
        XCTAssertEqual(settingsRead { for _ in 0..<10 { move() } }, [:])
        XCTAssertEqual(view.caret.line, 33, "11 次 × 3 行")
    }

    /// 别的 App 说好「放下的时候再给」的文字：经过的时候不去要，放下的时候要一次
    func testPromisedTextIsAskedForOnlyWhenDropped() throws {
        final class Provider: NSObject, NSPasteboardItemDataProvider {
            var asked = 0
            func pasteboard(_ pasteboard: NSPasteboard?, item: NSPasteboardItem, provideDataForType type: NSPasteboard.PasteboardType) {
                asked += 1
                item.setString("promised", forType: type)
            }
        }
        let view = try open("hello world\n"), provider = Provider()
        let promised = board {
            let item = NSPasteboardItem()
            item.setDataProvider(provider, forTypes: [.string])
            $0.writeObjects([item])
        }
        for i in 0..<10 { XCTAssertEqual(view.draggingUpdated(FakeDrop(view, point(view, 0, CGFloat(i)), promised)), .copy) }
        XCTAssertEqual(provider.asked, 0, "经过的时候")
        XCTAssertTrue(view.performDragOperation(FakeDrop(view, point(view, 0, 5), promised)))
        XCTAssertEqual(provider.asked, 1, "放下的时候")
        XCTAssertEqual(view.document.text, "hellopromised world\n")
    }

    // MARK: - 改了设定马上生效

    /// 「ドラッグ＆ドロップ編集する」「ドロップ元にする」：打开着的全部窗口马上生效
    func testDragSettingsTakeEffectAtOnceInEveryWindow() throws {
        let views = try [open("hello world\n"), open("hello world\n"), open("hello world\n")]
        for view in views { view.setSelection(from: EditorPosition(line: 0, column: 0), to: EditorPosition(line: 0, column: 5)) }
        let text = board { $0.setString("X", forType: .string) }
        func state() -> [String] {
            views.map { view in
                let drag = view.canDragSelection(from: point(view, 0, 2)), hover = view.draggingUpdated(FakeDrop(view, point(view, 0, 8), text)) != []
                return (drag ? "能拖" : "不能拖") + (hover ? "能放" : "不能放")
            }
        }
        func check(_ expected: String, line: UInt = #line) { XCTAssertEqual(state(), Array(repeating: expected, count: views.count), line: line) }
        check("能拖能放")
        set(["bUseOLE_DragDrop": "0"])
        check("不能拖不能放")
        XCTAssertFalse(views[1].performDragOperation(FakeDrop(views[1], point(views[1], 0, 8), text)))
        XCTAssertEqual(views[1].document.text, "hello world\n")
        set(["bUseOLE_DragDrop": "1", "bUseOLE_DropSource": "0"])
        check("不能拖能放")
        XCTAssertTrue(views[1].performDragOperation(FakeDrop(views[1], point(views[1], 0, 11), text)))
        XCTAssertEqual(views[1].document.text, "hello worldX\n")
        views[1].setSelection(from: EditorPosition(line: 0, column: 0), to: EditorPosition(line: 0, column: 5))
        set(["bUseOLE_DropSource": "1"])
        check("能拖能放")
    }

    /// フリーカーソル・キーリピートの数・ホイールの設定も
    func testCursorSettingsTakeEffectAtOnceInEveryWindow() throws {
        let views = try [open("ab\ncd\nef\ngh\nij\nkl\nmn\nop\n"), open("ab\ncd\nef\ngh\nij\nkl\nmn\nop\n")]
        for (free, expected) in [("0", 1), ("1", 0), ("0", 1)] {
            set(["bIsFreeCursorMode": free])
            for view in views {
                view.setCaret(EditorPosition(line: 0, column: 2))
                view.moveRight(nil)
                XCTAssertEqual(view.caret.line, expected, "フリーカーソル \(free)：行末の右")
            }
        }
        EditorTextView.keyRepeatOverride = true
        for (count, smooth) in [(3, "0"), (5, "1"), (1, "0"), (4, "1")] {
            set(["nRepeatedScrollLineNum": String(count), "nRepeatedScroll_Smooth": smooth, "nRepeatedMoveCaretNum": String(count)])
            for view in views {
                view.setCaret(EditorPosition(line: 0, column: 0))
                view.moveDown(nil)
                XCTAssertEqual(view.caret.line, count)
            }
        }
        EditorTextView.keyRepeatOverride = nil
        let shift = { EditorTextView.wheelScrollMode(flags: [.shift], buttons: 0) }
        XCTAssertEqual(shift(), .normal)
        set(["nPageScrollByWheel": "16"])
        XCTAssertEqual(shift(), .page)
        set(["nHorizontalScrollByWheel": "16"])
        XCTAssertEqual(shift(), .horizontalPage)
        set(["nPageScrollByWheel": "17"])
        XCTAssertEqual(shift(), .horizontal)
        XCTAssertEqual(EditorTextView.wheelScrollMode(flags: [.control], buttons: 0), .page)
        set(["nPageScrollByWheel": "0", "nHorizontalScrollByWheel": "0"])
        XCTAssertEqual(shift(), .normal)
    }

    // MARK: - 能放下的东西

    /// 拖过来的各种东西：能不能放，和以前（真的取出文字来看）一样；放下以后进去的是那段文字
    func testAcceptsTheSameThingsAsBefore() throws {
        let rtf = try XCTUnwrap(NSAttributedString(string: "rich").rtf(from: NSRange(location: 0, length: 4)))
        let png = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 2, pixelsHigh: 2, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                                 isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)?
            .representation(using: .png, properties: [:]))
        let broken = NSString(characters: [0x61, 0xD800, 0x62], length: 3) as String	// 换不成别的编码的字
        let kinds: [(name: String, fill: (NSPasteboard) -> Void)] = [
            ("文字", { $0.setString("plain", forType: .string) }),
            ("日文・表情", { $0.setString("日本語😀\r\n二行目", forType: .string) }),
            ("Sakura 的文字", { $0.writeObjects([EditorTextView.dragWriter("own", box: false)]) }),
            ("Sakura 的有坏字的文字", { $0.writeObjects([EditorTextView.dragWriter(broken, box: false)]) }),
            ("Sakura 的矩形", { $0.writeObjects([EditorTextView.dragWriter("a\r\nb\r\n", box: true)]) }),
            ("只有 UTF-16", { $0.setData("utf16".data(using: .utf16LittleEndian)!, forType: .init("public.utf16-plain-text")) }),
            ("只有外部用的 UTF-16", { $0.setData("utf16".data(using: .utf16)!, forType: .init("public.utf16-external-plain-text")) }),
            ("以前的名字", { $0.setString("old", forType: .init("NSStringPboardType")) }),
            ("只有 RTF", { $0.setData(rtf, forType: .rtf) }),
            ("只有 HTML", { $0.setData(Data("<b>html</b>".utf8), forType: .html) }),
            ("RTF 和文字", { $0.declareTypes([.rtf, .string], owner: nil); $0.setData(rtf, forType: .rtf); $0.setString("both", forType: .string) }),
            ("网址", { $0.writeObjects([URL(string: "https://example.com/")! as NSURL]) }),
            ("图片", { $0.setData(png, forType: .png) }),
            ("空的文字", { $0.setString("", forType: .string) }),
            ("什么也没有", { _ in }),
        ]
        for (name, fill) in kinds {
            let content = board(fill)
            let view = try open("hello world\n")
            let hover = view.draggingUpdated(FakeDrop(view, point(view, 0, 5), content))
            let text = content.string(forType: .string)
            XCTAssertEqual(hover != [], text != nil, "\(name)：能不能放和「取得出文字」一样")
            let dropped = view.performDragOperation(FakeDrop(view, point(view, 0, 5), content))
            XCTAssertEqual(dropped, text != nil, name)
            if text == nil { XCTAssertEqual(view.document.text, "hello world\n", name) }
            guard let expected = EditorTextView.text(on: content), !EditorTextView.hasBoxText(content) else { continue }
            let whole = NSMutableString(string: "hello world\n")	// Swift 的字符串相加会把坏的字换成 U+FFFD
            whole.insert(expected, at: 5)
            XCTAssertTrue((view.document.text as NSString).isEqual(to: whole as String), "\(name)：\(view.document.text)")
        }
    }

    /// 文件：和以前一样是「打开・贴路径名」的菜单那条路，不当成文字
    func testFilesAreNotTakenAsText() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("drag-\(UUID().uuidString).txt")
        try Data("x".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let view = try open("hello world\n")
        let file = board { $0.writeObjects([url as NSURL]) }
        for _ in 0..<3 { XCTAssertEqual(view.draggingUpdated(FakeDrop(view, point(view, 0, 5), file)), .copy) }
        XCTAssertNil(view.textDropPosition, "没有插入位置的竖线")
        XCTAssertEqual(EditorTextView.droppedFileURLs(file).map(\.lastPathComponent), [url.lastPathComponent])
        // 不让拖放编辑的时候，文件还是能放
        set(["bUseOLE_DragDrop": "0"])
        XCTAssertEqual(view.draggingUpdated(FakeDrop(view, point(view, 0, 5), file)), .copy)
    }

    /// 只能看的文档・正在用输入法打字：不能放
    func testRefusedWhenTheDocumentCannotBeEdited() throws {
        let view = try open("hello world\n")
        let text = board { $0.setString("X", forType: .string) }
        view.document.viewMode = true
        XCTAssertEqual(view.draggingUpdated(FakeDrop(view, point(view, 0, 5), text)), [])
        XCTAssertNil(view.textDropPosition)
        view.document.viewMode = false
        XCTAssertEqual(view.draggingUpdated(FakeDrop(view, point(view, 0, 5), text)), .copy)
        view.setMarkedText("か", selectedRange: NSRange(location: 1, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
        XCTAssertEqual(view.draggingUpdated(FakeDrop(view, point(view, 0, 5), text)), [])
        view.unmarkText()
    }
}
