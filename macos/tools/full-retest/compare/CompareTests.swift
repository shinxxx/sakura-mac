// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import CryptoKit
import EditorBridge
import XCTest

/// 二つの版（直す前と直した後など）に同じでたらめな操作をして、1 手ごとの様子を書き出す（compare.sh から動かす）。
/// ふだんは飛ばす。環境変数：CMP_OUT＝書き出すファイル、CMP_SEED＝最初の種、CMP_SECONDS＝何秒動かすか、CMP_CASES＝いくつ動かすか、
/// CMP_SHOT＝絵を残すフォルダー（種を一つだけ動かすとき）、CMP_STEPS＝手の数の上限
final class CompareTests: FullRetest9TestCase {

    private struct Rand: RandomNumberGenerator {
        var s: UInt64
        mutating func next() -> UInt64 { s &+= 0x9E37_79B9_7F4A_7C15; var z = s; z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9; z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB; return z ^ (z >> 31) }
    }

    private let env = ProcessInfo.processInfo.environment
    private var out: UnsafeMutablePointer<FILE>?
    private var current = ""
    /// 文字のドラッグが始まった（本物では、離すまでのマウスのイベントは macOS が受け取る）
    private var dragging = false

    override func setUpWithError() throws {
        try XCTSkipUnless(env["CMP_OUT"] != nil, "版を比べるときだけ動かす")
        try super.setUpWithError()
        ScrollerStub.start(.legacy)	// 薄れていくスクロールバーの濃さは、時刻で変わる
        restore { ScrollerStub.stop() }
        let blinks = EditorTextView.caretBlinks, open = (EditorTextView.openURL, EditorTextView.openFileWithApplication, EditorTextView.revealInFinder)
        EditorTextView.caretBlinks = { _ in false }
        let haptic = EditorWindowController.pinchHaptic
        EditorWindowController.pinchHaptic = {}
        let drag = EditorTextView.startDrag
        EditorTextView.startDrag = { [unowned self] _, _, _ in self.dragging = true }
        restore { EditorTextView.startDrag = drag }
        restore { EditorWindowController.pinchHaptic = haptic }
        EditorTextView.openURL = { _ in true }
        EditorTextView.openFileWithApplication = { _, _ in }
        EditorTextView.revealInFinder = { _ in }
        restore {
            EditorTextView.caretBlinks = blinks
            (EditorTextView.openURL, EditorTextView.openFileWithApplication, EditorTextView.revealInFinder) = open
        }
        let hooks = (MacroHost.showError, MacroHost.messageBox, MacroHost.inputBox, JSMacroRunner.popup)
        MacroHost.showError = { [unowned self] _, text in self.messages.append("宏：\(text)") }
        MacroHost.messageBox = { _, _ in 1 }
        MacroHost.inputBox = { _, text, _ in text }
        JSMacroRunner.popup = { _, _, _, _ in 1 }
        restore { (MacroHost.showError, MacroHost.messageBox, MacroHost.inputBox, JSMacroRunner.popup) = hooks }
        out = fopen("\(env["CMP_OUT"]!)", "a")
        // 止まったら、最後の操作を書いて終わる
        let name = self.name
        DispatchQueue.global().asyncAfter(deadline: .now() + (Double(env["CMP_SECONDS"] ?? "") ?? 60) + 90) { [weak self] in
            guard let self, self.out != nil else { return }
            print("止まった \(name) \(self.current)")
            _exit(9)
        }
    }

    override func tearDown() {
        if let out { fclose(out) }
        out = nil
        if env["CMP_OUT"] != nil { super.tearDown() }
    }

    private func put(_ line: String) { fputs(line + "\n", out) }

    /// 動きが落ち着くまで待つ（ホイールは、macOS が少し後で動かす）。落ち着く前に書くと、同じ版でも時刻で違ってしまう
    private func settle(_ controller: EditorWindowController, wheel: Bool) {
        func now() -> [NSRect] { controller.panes.compactMap { $0.enclosingScrollView?.contentView.bounds } }
        spin(wheel ? 0.03 : 0.002)
        var last = now(), same = 0
        for _ in 0 ..< 60 where same < 2 {
            spin(0.002)
            let next = now()
            same = next == last ? same + 1 : 0
            last = next
        }
    }

    private func cases(_ body: (UInt64) throws -> Void) rethrows {
        let first = UInt64(env["CMP_SEED"] ?? "") ?? 1, count = UInt64(env["CMP_CASES"] ?? "") ?? .max, seconds = Double(env["CMP_SECONDS"] ?? "") ?? 60, start = Date()
        var seed = first
        while seed - first < count, Date().timeIntervalSince(start) < seconds {
            NSPasteboard.general.clearContents()	// 前の種の違いを持ち越さない
            try autoreleasepool { try body(seed) }
            seed += 1
        }
        print("種 \(first)〜\(seed - 1)")
    }

    // MARK: - 様子を書く

    private func digest(_ data: some DataProtocol) -> String { Insecure.MD5.hash(data: data).prefix(5).map { String(format: "%02x", $0) }.joined() }

    /// 窓口の中身の絵（1 点 1 画素）
    private func picture(_ window: NSWindow) -> NSBitmapImageRep? {
        guard let content = window.contentView, content.bounds.width >= 1, content.bounds.height >= 1 else { return nil }
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(content.bounds.width), pixelsHigh: Int(content.bounds.height), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                   colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
        guard let rep else { return nil }
        rep.size = content.bounds.size
        content.cacheDisplay(in: content.bounds, to: rep)
        return rep
    }

    private func digest(_ rep: NSBitmapImageRep?) -> String {
        guard let rep, let data = rep.bitmapData else { return "-" }
        return digest(UnsafeRawBufferPointer(start: data, count: rep.bytesPerRow * rep.pixelsHigh))
    }

    private func f(_ value: CGFloat) -> String { String(format: "%.1f", value) }

    private func panes(_ controller: EditorWindowController) -> [EditorTextView] { controller.panes.filter { !($0.enclosingScrollView?.isHidden ?? true) } }

    private func place(_ pane: EditorTextView) -> String {
        let origin = pane.enclosingScrollView?.contentView.bounds.origin ?? .zero
        let select = pane.isBoxSelection ? "箱" + (pane.boxSelection.map { "\($0.top)-\($0.bottom),\($0.left)-\($0.right)" } ?? "") : pane.selection.map { "\($0.from.line),\($0.from.column)-\($0.to.line),\($0.to.column)" } ?? ""
        // キャレットが見えていない（外）：スクロール・マウスで動かした後ならふつう
        let caret = pane.caretRect, visible = pane.visibleRect
        let seen = caret.minX >= visible.minX + pane.textOriginX - 1 && caret.minX <= visible.maxX && caret.minY >= visible.minY - 1 && caret.maxY <= visible.maxY + 1
        return "\(pane.caret.line),\(pane.caret.column)|\(select)\(pane.selectingLock ? "L" : "")|\(f(origin.x)),\(f(origin.y))\(pane.hasMarkedText() ? "変" : "")\(seen ? "" : "外")"
    }

    /// 欄：字、位置、画面（窓口の絵）、残り（描き直しの漏れ。はじめの窓格）、ほか
    private func state(_ controller: EditorWindowController, _ document: SakuraDocument, kept: KeptPicture?, shot: String) -> String {
        let d = document.editor, text = d.text, rep = picture(controller.window!)
        if let folder = env["CMP_SHOT"], let rep {
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: folder).appendingPathComponent(shot + ".png"))
            try? text.write(toFile: folder + "/" + shot + ".txt", atomically: false, encoding: .utf8)
        }
        let left = kept.map { $0.view.window == nil || ($0.view.enclosingScrollView?.isHidden ?? true) ? "-" : { let n = $0.differences(); return n == 0 ? "0" : "\(n) \($0.detail)" }($0) } ?? "-"
        let others = NSApp.windows.filter { $0.isVisible && $0 !== controller.window && !($0 is NSPanel && $0.title.isEmpty && $0.frame.width < 1) }.map { "\(Swift.type(of: $0)) \($0.title)" }.sorted().joined(separator: "；")
        defer { messages = [] }
        return [digest(Data(text.utf8)) + " \(text.utf16.count) \(d.lineCount)", panes(controller).map(place).joined(separator: " / "), digest(rep), left,
                "\(d.isModified ? "変" : "")\(d.canUndo ? "U" : "")\(d.canRedo ? "R" : "") e\(d.encoding) n\(d.newLineEol.rawValue)\(d.viewMode ? "V" : "") \(controller.window!.title) \(Int(controller.window!.frame.width))×\(Int(controller.window!.frame.height)) \(others) \(messages)"]
            .map { $0.replacingOccurrences(of: "\t", with: " ").replacingOccurrences(of: "\n", with: "\\n") }.joined(separator: "\t")
    }

    // MARK: - 材料

    private static let texts = ["a", "あ", "漢字", "😀", "👨‍👩‍👧", "𠮷", "\n", "\r\n", "\t", "", " ", "　", "(", ")", "{", "}", "e\u{301}", "ア\u{FE0F}", "か\u{3099}", "\u{0}", "\u{7F}", "word ", "http://example.invalid/a?b ", "/* ", " */", "// 注釈 ", "\"文字\" ", "'c' ", "int ", "return ", "123 ", "0x1F ",
                                "ｱｲｳｶﾞ", "ＡＢＣ１２", "、。", "「かっこ」", "x\r\ny\r\n", String(repeating: "word ", count: 12), String(repeating: "あいうえお", count: 8), "#include <a.h>", "a\u{202E}b", "\u{85}", "\u{2028}", "\r"]

    private func content(_ r: inout Rand) -> String {
        let eol = ["\r\n", "\n", "\r\n", "\r"].randomElement(using: &r)!
        return (0 ..< Int.random(in: 0 ... 60, using: &r)).map { _ in
            (0 ..< Int.random(in: 0 ... 9, using: &r)).map { _ in Self.texts.randomElement(using: &r)! }.joined() + eol
        }.joined() + (Bool.random(using: &r) ? "" : "end")
    }

    private static let flags = """
        bAddCRLFWhenCopy bAutoColmnPaste bBoxSelectLock bCaretTextForSearch bConvertEOLPaste bCopyAndDisablSelection bDispFUNCKEYWND bDispMiniMap bDispSTATUSBAR bDispTOOLBAR bEnableLineModePaste bEnableNoSelectCopy bIsFreeCursorMode
        bMarkUpBlankLineEnable bNotOverWriteCRLF bOverWriteBoxDelete bOverWriteFixMode bScrollBarHorz bSearchConsecutiveAll bSearchLoHiCase bSearchRegularExp bSearchWordOnly bSearchSelectedArea bSearchAll bSelectClickedURL bSplitterWndHScroll
        bSplitterWndVScroll bStopsBothEndsWhenSearchParagraph bStopsBothEndsWhenSearchWord m_bInheritKeyOtherView nCaretType nRepeatedScroll_Smooth bSearchNOTIFYNOTFOUND bDispTabWnd
        """.split(whereSeparator: \.isWhitespace).map(String.init)
    private static let numbers: [(String, [String])] = [("nLineNumberRightSpace", ["0", "3", "8"]), ("nMiniMapFontSize", ["-1", "-2", "-3"]), ("nMiniMapWidth", ["60", "150"]), ("nRepeatedMoveCaretNum", ["1", "3"]), ("nRepeatedScrollLineNum", ["1", "3", "7"]),
                                                        ("nRulerBottomSpace", ["0", "2", "6"]), ("nRulerHeight", ["8", "13", "20"]), ("nVertLineOffset", ["-1", "0", "3"]), ("nFUNCKEYWND_Place", ["0", "1"]), ("eTabPosition", ["0", "1", "2", "3"])]
    private static let typeFlags = """
        bAutoIndent bAutoIndent_ZENSPACE bInsSpace bKinsokuHead bKinsokuHide bKinsokuKuto bKinsokuRet bKinsokuTail bRTrimPrevLine bStringEndLine bStringLineOnly bIndentCppCommentIgnore bIndentCppStringIgnore bIndentCppUndoSep bUseHokanByFile
        """.split(whereSeparator: \.isWhitespace).map(String.init)
    private static let typeNumbers: [(String, [String])] = [("nLineSpace", ["0", "1", "5"]), ("nIndentLayout", ["0", "1", "2", "3"]), ("nTextWrapMethod", ["0", "1", "2"]), ("nSmartIndent", ["0", "1", "2"]), ("nLineNumWidth", ["1", "3", "8"]), ("bTabArrow", ["0", "1", "2"]),
                                                            ("nVertLineIdx1", ["0", "20", "-10"]), ("nVertLineIdx2", ["0", "40"]), ("nLineCommentColumn", ["-1", "8"]), ("nNoteLineOffset", ["0", "2"])]
    private static let colors = "LNO RUL CAR EVN TAB SPC ZEN CTL EOL RAP VER EOF NUM BRC CMT SQT WQT URL KW1 KW2 RK1 DFA MOD NOT CBK CVL EBK SEL PGV UND FND MRK".split(separator: " ").map(String.init)

    /// 背景画像（左上から右下へ色が変わる小さい絵：ずれると必ず違って見える）
    private lazy var backImage: String = {
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 90, pixelsHigh: 70, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        for y in 0 ..< 70 { for x in 0 ..< 90 { rep.setColor(NSColor(deviceRed: 0.6 + CGFloat(x) / 250, green: 0.6 + CGFloat(y) / 200, blue: (x / 9 + y / 7) % 2 == 0 ? 1 : 0.8, alpha: 1), atX: x, y: y) } }
        let url = workDir.appendingPathComponent("back.png")
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
        return url.path
    }()

    /// 設定をでたらめに変える。返すのは変えた物の名前
    private func settings(_ r: inout Rand, _ view: EditorTextView) -> String {
        var common: [String: String] = [:], type: [String: String] = [:]
        for _ in 0 ..< Int.random(in: 0 ... 5, using: &r) { common[Self.flags.randomElement(using: &r)!] = Bool.random(using: &r) ? "1" : "0" }
        for _ in 0 ..< Int.random(in: 0 ... 2, using: &r) { let (key, values) = Self.numbers.randomElement(using: &r)!; common[key] = values.randomElement(using: &r)! }
        for _ in 0 ..< Int.random(in: 0 ... 3, using: &r) { type[Self.typeFlags.randomElement(using: &r)!] = Bool.random(using: &r) ? "1" : "0" }
        for _ in 0 ..< Int.random(in: 0 ... 3, using: &r) { let (key, values) = Self.typeNumbers.randomElement(using: &r)!; type[key] = values.randomElement(using: &r)! }
        let section = "Types(\(view.document.typeIndex))"
        for _ in 0 ..< Int.random(in: 0 ... 5, using: &r) {
            let key = "C[\(Self.colors.randomElement(using: &r)!)]", on = Int.random(in: 0 ..< 4, using: &r) > 0 ? "1" : "0"
            guard var parts = EditorCore.commonSetting(section: section, key: key)?.components(separatedBy: ","), parts.count > 3 else { continue }
            parts[0] = on
            type[key] = parts.joined(separator: ",")
        }
        if var parts = EditorCore.commonSetting(section: section, key: "nInts")?.components(separatedBy: ","), parts.count > 4 {
            if Int.random(in: 0 ..< 3, using: &r) == 0 { parts[1] = ["20", "40", "120", "10240"].randomElement(using: &r)! }
            if Int.random(in: 0 ..< 3, using: &r) == 0 { parts[2] = ["0", "1", "4"].randomElement(using: &r)! }
            if Int.random(in: 0 ..< 3, using: &r) == 0 { parts[3] = ["2", "4", "8", "13"].randomElement(using: &r)! }
            type["nInts"] = parts.joined(separator: ",")
        }
        switch Int.random(in: 0 ..< 12, using: &r) {	// 背景画像
        case 0, 1:
            type["bgImgPath"] = backImage
            for key in ["bgImgRepeartX", "bgImgRepeartY", "bgImgScrollX", "bgImgScrollY"] { type[key] = Bool.random(using: &r) ? "1" : "0" }
            type["bgImgPos"] = String(Int.random(in: 0 ... 8, using: &r))
            type["bgImgPosOffsetX"] = ["0", "0", "7", "-9"].randomElement(using: &r)!
            type["bgImgPosOffsetY"] = ["0", "0", "5", "-30"].randomElement(using: &r)!
            type["bgImgOpacity"] = ["255", "255", "128"].randomElement(using: &r)!
        case 2 ..< 7: type["bgImgPath"] = ""
        default: break
        }
        if !common.isEmpty { _ = EditorCore.setCommonSettings(common, section: "Common") }
        MiniMapSettings.forget()
        if !type.isEmpty { _ = EditorCore.setCommonSettings(type, section: section) }
        _ = view.document.applyTypeSettingChange(view.document.typeIndex)
        view.typeSettingsReloaded()
        commonSettingsChanged()
        NotificationCenter.default.post(name: WindowBarSettings.didChangeNotification, object: nil)
        return (common.map { "\($0)=\($1)" } + type.map { "\($0)=\($1 == backImage ? "絵" : $1)" }).sorted().joined(separator: " ")
    }

    // MARK: - キー・マウス・変換・命令

    private static let moves = ["moveLeft", "moveRight", "moveUp", "moveDown", "moveWordLeft", "moveWordRight", "moveToBeginningOfLine", "moveToEndOfLine", "moveToLeftEndOfLine", "moveToRightEndOfLine", "moveToBeginningOfDocument",
                                "moveToEndOfDocument", "moveParagraphForward", "moveParagraphBackward", "pageUp", "pageDown"]
    private static let selectors = moves.map { $0 + ":" } + moves.map { $0 + "AndModifySelection:" } + ["deleteBackward:", "deleteForward:", "deleteWordBackward:", "deleteWordForward:", "deleteToBeginningOfLine:", "deleteToEndOfLine:", "insertNewline:", "insertNewline:",
        "insertTab:", "insertBacktab:", "cancelOperation:", "selectAll:", "scrollPageUp:", "scrollPageDown:", "scrollLineUp:", "scrollLineDown:", "scrollToBeginningOfDocument:", "scrollToEndOfDocument:", "transpose:", "copy:", "cut:", "paste:"]
    /// 画面の外に出ない・待たない命令
    private static let commands = """
        30210 30210 30211 30601 30602 30604 30604 30605 30221 30222 30401 30260 30261 30230 30231 30232 30233 30240 30241 30242 30243 30244 30245 30250 30262 30263 30280 30281 30282 30283 30284 30800 30801 30810 30811 30812 30813 30814 30815 30816 30817
        30830 30831 30850 30852 30854 30860 30862 30185 30360 30361 30362 30370 30371 30372 30380 30381 30400 30403 30410 30510 31099 31001 31081 31082 31083 30902 30902 30903 30903 30905 30909 30960 30970 30970 30971 30972 30973 30975 30978 30979 30980
        30981 30982 30983 30984 31430 31431 30988 30989 30931 31122 31123 31140 31141 31142 31143 31144 31100 31101 31102 31104 31310 31311 31312 31360 30608 30603 30610 30611 30612 30613 30614 31250 31253 30105
        """.split(whereSeparator: \.isWhitespace).compactMap { Int($0) }
    private static let keys = ["a", "あ", "word", "int", "^", "$", ".", "\\s+", "[^a]", "漢", "x", "(a)|(あ)", "\\w+", "zzz"]

    /// 1 手。状態によって乱数の使い方が変わらないようにする（違いが出た後も、同じ手を続ける）
    private func step(_ r: inout Rand, _ controller: EditorWindowController, _ document: SakuraDocument) -> String {
        let all = panes(controller), pane = all[Int.random(in: 0 ..< 60, using: &r) % all.count], kind = Int.random(in: 0 ..< 42, using: &r)
        var x = Rand(s: r.next())
        func point() -> NSPoint {
            let box = pane.visibleRect
            return NSPoint(x: box.minX + box.width * CGFloat(Int.random(in: -8 ... 108, using: &x)) / 100, y: box.minY + box.height * CGFloat(Int.random(in: -8 ... 108, using: &x)) / 100)
        }
        switch kind {
        case 0 ..< 13:
            let name = Self.selectors.randomElement(using: &x)!
            pane.doCommand(by: NSSelectorFromString(name))
            return name
        case 13 ..< 17:
            let text = Self.texts.randomElement(using: &x)!
            pane.insertText(text, replacementRange: nowhere)
            return "打 \(text.debugDescription.prefix(24))"
        case 17:
            let text = ["k", "か", "かん", "漢字変換"].randomElement(using: &x)!, end = Int.random(in: 0 ..< 3, using: &x)
            pane.setMarkedText(text, selectedRange: NSRange(location: text.utf16.count, length: 0), replacementRange: nowhere)
            if end > 0 { pane.insertText(end == 1 ? text : "漢字", replacementRange: nowhere) }
            return "変換 \(text) \(["そのまま", "確定", "変えて確定"][end])"
        case 18 ..< 24:
            let clicks = [1, 1, 1, 2, 3, 4].randomElement(using: &x)!, flag = ([[], [], [], .shift, .option, .command, [.shift, .option]] as [NSEvent.ModifierFlags]).randomElement(using: &x)!, down = point(), drags = Int.random(in: 0 ... 3, using: &x)
            dragging = false
            pane.mouseDown(with: mouse(.leftMouseDown, pane, down, clicks: clicks, flags: flag))
            var last = down
            for _ in 0 ..< drags {
                last = point()
                if !dragging { pane.mouseDragged(with: mouse(.leftMouseDragged, pane, last, clicks: clicks, flags: flag)) }
            }
            if !dragging { pane.mouseUp(with: mouse(.leftMouseUp, pane, last, clicks: clicks, flags: flag)) }
            return "マウス\(flag.contains(.option) ? "⌥" : "") ×\(clicks) 修飾 \(flag.rawValue) 動かす \(drags)"
        case 24 ..< 27:
            let dx = Int32.random(in: -200 ... 200, using: &x), dy = Int32.random(in: -600 ... 600, using: &x)
            if let cg = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: dy, wheel2: Bool.random(using: &x) ? dx : 0, wheel3: 0), let event = NSEvent(cgEvent: cg) { pane.scrollWheel(with: event) }
            return "スクロール \(dx),\(dy)"
        case 27:
            let size = NSSize(width: Int.random(in: 300 ... 900, using: &x), height: Int.random(in: 200 ... 700, using: &x)), window = controller.window!
            window.setFrame(NSRect(origin: window.frame.origin, size: size), display: true)
            return "窓口 \(Int(size.width))×\(Int(size.height))"
        case 28:
            let key = Self.keys.randomElement(using: &x)!, options = EditorCore.searchSettings.options
            pane.setSearchKey(key, options: options)
            let back = Bool.random(using: &x)
            if back { pane.searchPrevious(nil) } else { pane.searchNextCommand() }
            return "検索 \(key) \(back ? "前" : "次")"
        case 29:
            return "設定 " + settings(&x, pane)
        case 30:
            let selector = Self.moves.randomElement(using: &x)! + "AndModifySelection:"
            pane.beginSelection(nil)
            pane.doCommand(by: NSSelectorFromString(selector))
            return "F6 " + selector
        case 31 ..< 34:
            let code = [30340, 30341, 30342, 30343, 30510, 30511, 30512, 30513, 30514, 30515, 30516, 30533, 30440, 30441, 30442, 30443, 30311, 30312, 30355, 30356].randomElement(using: &x)!
            CommandTable.perform(code, from: pane)
            return "移動 \(code)"
        case 34, 35:
            let at = pane.convert(point(), to: nil), changes = (0 ..< Int.random(in: 1 ... 4, using: &x)).map { _ in CGFloat(Int.random(in: -30 ... 30, using: &x)) / 100 }
            controller.pinch(in: pane, by: 0, phase: .began, at: at)
            for amount in changes { controller.pinch(in: pane, by: amount, phase: .changed, at: at) }
            controller.pinch(in: pane, by: 0, phase: .ended, at: at)
            return "ピンチ \(changes)"
        default:
            let code = Self.commands.randomElement(using: &x)!
            CommandTable.perform(code, from: pane)
            return "命令 \(code)"
        }
    }

    func testEvents() throws {
        keepSettings()
        let limit = Int(env["CMP_STEPS"] ?? "") ?? 14
        try cases { seed in
            var r = Rand(s: seed &* 7919)
            EditorTextView.useCaretKeyWord = false
            let name = "c\(seed).\(["txt", "cpp", "html", "js"].randomElement(using: &r)!)", (document, view) = try open(name, content(&r)), controller = try controller(document)
            current = "\(seed)"
            controller.window!.setFrame(NSRect(x: 80, y: 120, width: Int.random(in: 320 ... 760, using: &r), height: Int.random(in: 240 ... 520, using: &r)), display: true)
            let first = settings(&r, view)
            spin(0.005)
            let kept = KeptPicture(view)
            put("\(seed)\t0\t開く \(name) \(first)\t" + state(controller, document, kept: kept, shot: "\(seed)-0"))
            for i in 1 ... max(1, limit) {
                current = "\(seed) \(i)"
                let what = autoreleasepool { step(&r, controller, document) }
                settle(controller, wheel: what.hasPrefix("スクロール"))
                if document.editorWindowController == nil { break }
                put("\(seed)\t\(i)\t\(what)\t" + state(controller, document, kept: kept, shot: "\(seed)-\(i)"))
                if document.editor.textLength > 60_000 { break }
            }
            EditorTextView.resetFont()
            for other in NSDocumentController.shared.documents where other !== document { other.updateChangeCount(.changeCleared); other.close() }
            close(document)
            for (key, value) in [("bDispTabWnd", "0"), ("bDispMiniMap", "0"), ("bDispTOOLBAR", "1"), ("bDispSTATUSBAR", "1"), ("bDispFUNCKEYWND", "0")] { _ = EditorCore.setCommonSetting(value, section: "Common", key: key) }
        }
    }

    // MARK: - マクロ

    func testMacros() throws {
        keepSettings()
        let names = Self.macros
        try cases { seed in
            var r = Rand(s: seed &* 104_729)
            let ints = ["0", "1", "2", "3", "5", "10", "40", "-1", "99", "1000"], strings = Self.texts + ["a b", "%d", "$F", "txt", "abc", "あ"]
            let (document, view) = try open("m\(seed).\(["txt", "cpp", "html"].randomElement(using: &r)!)", content(&r)), controller = try controller(document)
            controller.window!.setFrame(NSRect(x: 80, y: 120, width: 640, height: 420), display: true)
            put("\(seed)\t0\t開く\t" + state(controller, document, kept: nil, shot: "\(seed)-0"))
            func literal(_ s: String) -> String { "'" + s.utf16.map { $0 >= 32 && $0 < 127 && $0 != 39 && $0 != 92 ? String(UnicodeScalar(UInt8($0))) : String(format: "\\u%04X", $0) }.joined() + "'" }
            for i in 1 ... (Int(env["CMP_STEPS"] ?? "") ?? 14) {
                let (name, kinds) = names.randomElement(using: &r)!
                // 引数の数もでたらめに（省いたとき・多すぎるとき）
                let count = Int.random(in: 0 ..< 4, using: &r) == 0 ? Int.random(in: 0 ... 3, using: &r) : kinds.count
                let args = (0 ..< count).map { k -> String in
                    let number = Int.random(in: 0 ..< 3, using: &r) > 0 ? ints.randomElement(using: &r)! : String(Int.random(in: -3 ... 60, using: &r)), text = literal(strings.randomElement(using: &r)!)
                    return kinds.dropFirst(k).first.map { $0 == "i" } ?? true ? number : text
                }
                let call = "\(name)(\(args.joined(separator: ", ")))"
                current = "\(seed) \(i) \(call)"
                var shown = "?"
                MacroHost.showError = { shown = "錯 \($1)" }
                MacroHost.messageBox = { text, _ in shown = text; return 1 }
                autoreleasepool { _ = JSMacroRunner(view: controller.textView, source: "var v; try { v = Editor.\(call); } catch (e) { v = 'X ' + e.message; } Editor.InfoMsg(String(v));", path: workDir.appendingPathComponent("m.js").path).run() }
                settle(controller, wheel: false)
                guard document.editorWindowController != nil else { break }
                put("\(seed)\t\(i)\t\(call.prefix(160))\t" + state(controller, document, kept: nil, shot: "\(seed)-\(i)") + "\t" + shown.replacingOccurrences(of: workDir.path, with: "◆").replacingOccurrences(of: "\n", with: "\\n").replacingOccurrences(of: "\t", with: " ").prefix(200))
                if document.editor.textLength > 60_000 { break }
            }
            _ = view
            EditorTextView.resetFont()
            close(document)
            _ = EditorCore.setCommonSetting("0", section: "Common", key: "bDispTabWnd")
        }
    }

    private static let macros: [(String, String)] = """
        Char:i CtrlCode:i Undo Redo Delete DeleteBack WordDeleteToStart WordDeleteToEnd WordCut WordDelete LineCutToStart LineCutToEnd LineDeleteToStart LineDeleteToEnd CutLine DeleteLine DuplicateLine IndentTab UnindentTab IndentSpace UnindentSpace
        LTrim RTrim Merge Up Down Left Right Up2 Down2 WordLeft WordRight GoLineTop:i GoLineEnd:i HalfPageUp:i HalfPageDown:i PageUp:i PageDown:i 1PageUp:i 1PageDown:i GoFileTop GoFileEnd CurLineCenter CurLineTop CurLineBottom MoveHistPrev MoveHistNext
        MoveHistSet F_WndScrollDown F_WndScrollUp GoNextParagraph GoPrevParagraph GoModifyLineNext GoModifyLinePrev MoveCursor:iii MoveCursorLayout:iii WheelUp:i WheelDown:i WheelLeft:i WheelRight:i WheelPageUp:i WheelPageDown:i SelectWord SelectAll
        SelectLine:i BeginSelect Up_Sel Down_Sel Left_Sel Right_Sel Up2_Sel Down2_Sel WordLeft_Sel WordRight_Sel GoLineTop_Sel:i GoLineEnd_Sel:i HalfPageUp_Sel:i HalfPageDown_Sel:i PageUp_Sel:i PageDown_Sel:i GoFileTop_Sel GoFileEnd_Sel
        GoNextParagraph_Sel GoPrevParagraph_Sel BeginBoxSelect Up_BoxSel:i Down_BoxSel:i Left_BoxSel:i Right_BoxSel:i Up2_BoxSel:i Down2_BoxSel:i WordLeft_BoxSel:i WordRight_BoxSel:i GoLogicalLineTop_BoxSel:ii GoLineTop_BoxSel:ii GoLineEnd_BoxSel:ii
        HalfPageUp_BoxSel:ii HalfPageDown_BoxSel:ii PageUp_BoxSel:ii PageDown_BoxSel:ii GoFileTop_BoxSel:i GoFileEnd_BoxSel:i Cut Copy:i Paste:i CopyAddCRLF CopyCRLF PasteBox:i InsText:s AddTail:s CopyLines CopyLinesAsPassage CopyLinesWithLineNumber
        ToLower ToUpper ToHankaku ToHankata ToZenEi ToHanEi ToZenKata ToZenHira HanKataToZenKata HanKataToZenHira TABToSPACE SPACEToTAB SearchNext:si SearchPrev:si ReplaceAll:ssi Replace:ssi SearchClearMark SearchStartPos BracketPair
        BookmarkSet BookmarkNext BookmarkPrev BookmarkReset BookmarkPattern:si ChgCharSet:ii ChangeType:i ChgmodINS ChgmodEOL:i CancelMode ShowToolbar ShowStatusbar ShowMiniMap SplitWinV SplitWinH SplitWinVH TmpWrapNoWrap TmpWrapSetting TmpWrapWindow
        WrapWindowWidth TextWrapMethod:i SelectCountMode:i ToggleKeySearch:i Complete GetFilename GetSaveFilename GetSelectedString:i ExpandParameter:s GetLineStr:i GetLineCount:i ChangeTabWidth:i IsTextSelected GetSelectLineFrom GetSelectColmFrom
        GetSelectColumnFrom GetSelectLineTo GetSelectColmTo GetSelectColumnTo IsInsMode GetCharCode GetLineCode IsPossibleUndo IsPossibleRedo ChangeWrapColm:i ChangeWrapColumn:i IsCurTypeExt:s IsSameTypeExt:ss CompareVersion:ss GetClipboard:i SetClipboard:is
        LayoutToLogicLineNum:i LogicToLayoutLineNum:ii LineColumnToIndex:ii LineIndexToColumn:ii GetStrWidth:si GetStrLayoutLength:si GetDefaultCharLength GetLineAttribute:ii IsTextSelectingLock GetViewLines GetViewColumns GetViewTop ChangeInsertSpace:i
        SortAsc SortDesc SetFontSize:ii SetViewTop:i BookmarkSet FuncListNext FuncListPrev InsBoxText:s
        """.split(whereSeparator: \.isWhitespace).map { let p = $0.split(separator: ":"); return (String(p[0]), p.count > 1 ? String(p[1]) : "") }

    // MARK: - 設定画面

    /// 設定画面のどのページも、開いて絵を撮り、でたらめに触って OK：絵と sakura.ini
    func testSettings() throws {
        typealias C = CommonSettingsPages
        typealias T = TypeSettingsPages
        keepSettings()
        let hooks = (C.confirm, C.input, C.inform, C.chooseFolder, C.runWinSizeDialog), more = (T.chooseFile, T.chooseColor, T.runSameColorDialog, T.runKeywordSelectDialog, T.runKeywordSettingsDialog, T.chooseImportFile, T.chooseExportFile, T.showMessage)
        defer {
            (C.confirm, C.input, C.inform, C.chooseFolder, C.runWinSizeDialog) = hooks
            (T.chooseFile, T.chooseColor, T.runSameColorDialog, T.runKeywordSelectDialog, T.runKeywordSettingsDialog, T.chooseImportFile, T.chooseExportFile, T.showMessage) = more
        }
        var h = Rand(s: 5)
        let strings = ["", "0", "1", "5", "16", "40", "255", "999", "abc", "あいう", "a,b", "*.txt", "%Y/%m", "$F", "^a.*$", "("]
        let doc = try write("set.cpp", (1 ... 40).map { "int a\($0) = \"text \($0)\"; // 注釈 あいう \t x" }.joined(separator: "\r\n"))
        C.confirm = { _ in Bool.random(using: &h) }
        C.input = { _, _, n, _ in String((strings.randomElement(using: &h) ?? "x").prefix(max(1, n))) }
        C.inform = { _ in }
        C.chooseFolder = { _, _ in nil }
        C.runWinSizeDialog = { _, _ in }
        T.chooseFile = { _, _, _ in nil }
        T.chooseColor = { _, _ in Bool.random(using: &h) ? NSColor(srgbRed: 0.4, green: 0.5, blue: 0.2, alpha: 1) : nil }
        T.runSameColorDialog = { _, _ in false }
        T.runKeywordSelectDialog = { _, _ in false }
        T.runKeywordSettingsDialog = { _, _ in false }
        T.chooseImportFile = { _, _ in nil }
        T.chooseExportFile = { _, _, _ in nil }
        T.showMessage = { _ in }
        let (document, view) = try open(doc), controller = try controller(document), kinds: Set<String> = ["check", "radio", "edit", "combo", "slider"]
        func ini() -> [String: String] {
            _ = EditorCore.saveSettings()
            var all: [String: String] = [:], section = ""
            for line in ((try? String(contentsOfFile: EditorCore.settingsFilePath, encoding: .utf8)) ?? "").components(separatedBy: "\r\n") {
                if line.hasPrefix("[") { section = line; continue }
                if let equal = line.firstIndex(of: "=") { all[section + String(line[..<equal])] = String(line[line.index(after: equal)...]) }
            }
            return all
        }
        try cases { seed in
            var r = Rand(s: seed &* 15_485_863)
            h = Rand(s: seed)
            let type: Int? = Bool.random(using: &r) ? Int.random(in: 0 ... 15, using: &r) : nil
            let made: PropSheetWindowController? = type == nil ? CommonSettingsWindowController(store: CoreCommonSettingsStore(), page: 0) : TypeSettingsWindowController(typeIndex: type!, page: 0)
            let sheet = try XCTUnwrap(made), before = ini()
            func record(_ i: Int, _ what: String, _ page: PropPage? = nil) {
                // 「書式」ページの見本は今の日付・時刻、「マクロ」ページのフォルダーは名前にこのプロセスの番号が入る：写すときだけ隠す
                let clocks = ["IDC_EDIT_DFORM_EX", "IDC_EDIT_TFORM_EX"].compactMap { page?.definition.name == "書式" ? page?.control($0) : nil }
                    + (page?.definition.controls ?? []).filter { $0.kind == "edit" }.compactMap { page?.control($0.id) as? NSTextField }.filter { $0.stringValue.contains("sakura-mac-tests-") }
                for c in clocks { c.isHidden = true }
                defer { for c in clocks { c.isHidden = false } }
                let rep = sheet.window.flatMap(picture)
                if let folder = env["CMP_SHOT"], let rep { try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: folder).appendingPathComponent("\(seed)-\(i).png")) }
                put("\(seed)\t\(i)\t\(what)\t-\t-\t" + digest(rep) + "\t-\t")
            }
            for i in 1 ... 6 {
                let p = Int.random(in: 0 ..< 1000, using: &r) % sheet.pageCount
                sheet.showPage(p)
                let page = sheet.page(p)
                record(i * 100, "\(type.map { "タイプ \($0)" } ?? "共通") ページ \(page.definition.name)", page)
                for k in 1 ... 6 {
                    var x = Rand(s: r.next())
                    let usable = page.definition.controls.filter { kinds.union(["list", "listview"]).contains($0.kind) && page.isEnabled($0.id) && page.isShown($0.id) && $0.id != "IDC_COMBO_LANGUAGE" && !$0.id.contains("LANG") }
                    guard let control = usable.randomElement(using: &x), let part = page.control(control.id) else { continue }
                    let text = strings.randomElement(using: &x)!, number = Int.random(in: 0 ..< 1000, using: &x)
                    current = "\(seed) \(page.definition.name) \(control.id)"
                    if let b = part as? NSPopUpButton { if b.numberOfItems > 0 { b.selectItem(at: number % b.numberOfItems); b.sendAction(b.action, to: b.target) } }
                    else if let b = part as? NSButton { b.setNextState(); b.sendAction(b.action, to: b.target) }
                    else if let s = part as? NSSlider { s.doubleValue = s.minValue + (s.maxValue - s.minValue) * Double(number) / 1000; s.sendAction(s.action, to: s.target) }
                    else if let t = part as? NSTextField { if t.isEditable { t.stringValue = text; page.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: t)) } }
                    else if let l = page.list(control.id), l.table.numberOfRows > 0, l.rows.count > 0 { l.select(number % l.rows.count) }
                    record(i * 100 + k, "\(page.definition.name)/\(control.id) \(control.kind) 「\(text)」 \(number)", page)
                }
            }
            sheet.ok(nil)
            spin(0.02)
            let after = ini(), changed = after.filter { before[$0.key] != $0.value && !$0.key.contains("nWin") }
            let shown = picture(controller.window!)
            if let folder = env["CMP_SHOT"], let shown { try? shown.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: folder).appendingPathComponent("\(seed)-9000.png")) }
            put("\(seed)\t9000\tOK\t\(changed.count) \(changed.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value.prefix(40))" }.joined(separator: " ").replacingOccurrences(of: "\t", with: " ").prefix(3000))\t-\t" + digest(shown) + "\t-\t")
            _ = EditorCore.setCommonSettings(Dictionary(uniqueKeysWithValues: before.filter { $0.key.hasPrefix("[Common]") && after[$0.key] != $0.value }.map { (String($0.key.dropFirst(8)), $0.value) }), section: "Common")
            for i in 0 ... 15 {
                let head = "[Types(\(i))]", old = before.filter { $0.key.hasPrefix(head) && after[$0.key] != $0.value }
                if !old.isEmpty { _ = EditorCore.setCommonSettings(Dictionary(uniqueKeysWithValues: old.map { (String($0.key.dropFirst(head.count)), $0.value) }), section: "Types(\(i))") }
            }
            view.typeSettingsReloaded()
            commonSettingsChanged()
            for window in NSApp.windows where window.isVisible && window !== controller.window { window.orderOut(nil) }
        }
        _ = document
    }

    // MARK: - タブと窓口

    func testTabs() throws {
        keepSettings()
        useTabs()
        let confirm = EditorTextView.confirmCloseAll
        EditorTextView.confirmCloseAll = { _ in true }
        // ほかの窓口に全部隠れているか（occlusionState）は WindowServer の都合で変わる：見えている窓口はすぐ新しくする
        EditorWindowController.barRefreshKindOverride = { $0.window?.isVisible == true ? .now : .hidden }
        defer { EditorTextView.confirmCloseAll = confirm; EditorWindowController.barRefreshKindOverride = nil }
        func docs() -> [SakuraDocument] { NSDocumentController.shared.documents.compactMap { $0 as? SakuraDocument } }
        func front() -> EditorWindowController? { NSApp.orderedWindows.lazy.compactMap { $0.windowController as? EditorWindowController }.first { $0.window?.isVisible == true } }
        weak var key: EditorWindowController?
        func settle() {	// 窓口の数・大きさが 3 回続けて同じになるまで
            var last = "", same = 0
            for _ in 0 ..< 50 where same < 3 {
                spin(0.008)
                if let c = front(), key !== c { key = c; TabGroup.windowBecameKey(c); same = 0; continue }
                for c in EditorWindowController.allControllers { c.windowBarsMayHaveChanged() }	// ふつうはイベントのたびに来る（didUpdateNotification）
                let now = EditorWindowController.allControllers.map { "\(ObjectIdentifier($0)) \($0.window?.isVisible == true) \($0.window?.frame ?? .zero) \($0.window?.isVisible == true ? $0.tabBarView?.tabs.count ?? 0 : -1)" }.sorted().joined()
                same = now == last ? same + 1 : 0
                last = now
            }
        }
        try cases { seed in
            var r = Rand(s: seed &* 32_452_843), count = 0
            func set(_ key: String, _ on: Bool) { _ = EditorCore.setCommonSetting(on ? "1" : "0", section: "Common", key: key) }
            set("bDispTabWnd", true)
            set("bDispTabWndMultiWin", false)
            set("bTab_RetainEmptyWin", Bool.random(using: &r))
            set("bTab_CloseOneWin", Bool.random(using: &r))
            Self.tabSettingsChanged()
            TabGroup.resetGroups()
            func new() throws { count += 1; _ = try open("t\(count).txt", "\(count)\n"); settle() }
            func record(_ i: Int, _ what: String) {
                let list = EditorWindowController.allControllers.map { c -> String in
                    let w = c.window
                    return "\(c.document?.displayName ?? "?"):\(TabGroup.group(of: c).map { "\($0)" } ?? "-")\(w?.isVisible == true ? "見" : "")\(w.map { "\(Int($0.frame.width))×\(Int($0.frame.height))@\(Int($0.frame.minX)),\(Int($0.frame.minY))" } ?? "")\(w?.isVisible == true ? "タブ\(c.tabBarView?.tabs.count ?? 0)" : "")"
                }.sorted()
                let rep = front()?.window.flatMap(picture)
                if let folder = env["CMP_SHOT"], let rep { try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: folder).appendingPathComponent("\(seed)-\(i).png")) }
                put("\(seed)\t\(i)\t\(what)\t\(list.joined(separator: " "))\t\(front()?.document?.displayName ?? "なし")\t\(digest(rep))\t-\t\(messages)")
                messages = []
            }
            for _ in 0 ..< Int.random(in: 1 ... 4, using: &r) { try new() }
            record(0, "はじめ")
            for i in 1 ... 20 {
                var x = Rand(s: r.next())
                let n = Int.random(in: 0 ..< 20, using: &x), a0 = Int.random(in: 0 ..< 5040, using: &x), b0 = Int.random(in: 0 ..< 5040, using: &x), forward = Bool.random(using: &x)
                let all = EditorWindowController.allControllers.sorted { ($0.document?.displayName ?? "") < ($1.document?.displayName ?? "") }
                guard let c = front() ?? all.first else { try new(); record(i, "新（なくなった）"); continue }
                let a = all[a0 % all.count], b = all[b0 % all.count]
                current = "\(seed) \(i) \(n)"
                var what = ""
                try autoreleasepool {
                    switch n {
                    case 0 ... 2: what = "新"; try new()
                    case 3 ... 5: what = "閉じる \(a.document?.displayName ?? "")"; TabGroup.close(ObjectIdentifier(a))
                    case 6: what = "close()"; (a.document as? NSDocument)?.close()
                    case 7, 8: what = "選ぶ \(a.document?.displayName ?? "")"; TabGroup.activate(ObjectIdentifier(a))
                    case 9: what = "新しいグループ"; TabGroup.separate(c)
                    case 10: what = "グループに入る"; TabGroup.join(c, forward: forward)
                    case 11: what = "タブを動かす"; TabGroup.moveTab(c, by: forward ? 1 : -1)
                    case 12: what = "並べ替え"; _ = TabGroup.reorder(ObjectIdentifier(a), to: ObjectIdentifier(b))
                    case 13: what = "グループ化"; c.textView.bindWindowCommand(nil)
                    case 14: let code = [31380, 31388, 31389, 31390].randomElement(using: &x)!; what = "命令 \(code)"; CommandTable.perform(code, from: c.textView)
                    case 15: what = "隣のグループ"; TabGroup.activateNeighborGroup(of: c, forward: forward)
                    case 16: what = "大きさ"; c.window?.setFrame(NSRect(x: Int.random(in: 0 ... 400, using: &x), y: Int.random(in: 100 ... 300, using: &x), width: Int.random(in: 300 ... 900, using: &x), height: Int.random(in: 200 ... 600, using: &x)), display: true)
                    case 17: what = "タブバー"; set("bDispTabWnd", !WindowBarSettings.showsTabBar); Self.tabSettingsChanged()
                    case 18: what = "performClose"; c.window?.performClose(nil)
                    default: what = "打つ"; c.textView.insertText("x", replacementRange: nowhere)
                    }
                }
                settle()
                record(i, what)
            }
            for d in docs() { d.updateChangeCount(.changeCleared); d.close() }
            documents = []
            spin(0.02)
        }
    }
}

// MARK: - 編集画面のほか：ファイル、印刷、アウトライン・DIFF・Grep、メニュー

extension CompareTests {
    private func lines(_ d: EditorDocument) -> String { "\(digest(Data(d.text.utf8))) \(d.textLength) \(d.lineCount) e\(d.encoding)\(d.hasBOM ? "B" : "") n\(d.newLineEol.rawValue)\(d.viewMode ? "V" : "")" }
    /// 動かすたびに変わるフォルダの名前を消す
    private func plain(_ text: String) -> String { text.replacingOccurrences(of: "sakura-mac-tests-[0-9]+/retest9-[0-9A-Fa-f-]+", with: "〜", options: .regularExpression) }
    private func said() -> String { defer { messages = [] }; return plain("\(messages)").replacingOccurrences(of: "\n", with: "\\n").replacingOccurrences(of: "\t", with: " ") }

    /// でたらめなファイル（文字コード・BOM・改行・壊れたバイト）を開く → 保存（文字コード・BOM・改行を変える） → 開き直す
    func testFiles() throws {
        keepSettings()
        let codes: [EditorEncoding] = [0, 1, 2, 3, 4, 5, 6, 7, 8, 12000, 12001]
        try cases { seed in
            var r = Rand(s: seed &* 104_729)
            let url = workDir.appendingPathComponent("f\(seed).\(["txt", "cpp", "html", "xml"].randomElement(using: &r)!)")
            let text = (Int.random(in: 0 ..< 6, using: &r) == 0 ? "<?xml version=\"1.0\" encoding=\"\(["utf-8", "shift_jis", "euc-jp"].randomElement(using: &r)!)\"?>\n" : "") + content(&r)
            let kinds: [(String.Encoding, [UInt8])] = [(.utf8, []), (.utf8, []), (.utf8, [0xEF, 0xBB, 0xBF]), (.utf16LittleEndian, []), (.utf16LittleEndian, [0xFF, 0xFE]), (.utf16BigEndian, []), (.utf16BigEndian, [0xFE, 0xFF]), (.shiftJIS, []), (.shiftJIS, []),
                                                       (.japaneseEUC, []), (.iso2022JP, []), (.isoLatin1, []), (.utf32LittleEndian, [0xFF, 0xFE, 0, 0]), (.utf32BigEndian, [0, 0, 0xFE, 0xFF])]
            let kind = kinds.randomElement(using: &r)!
            var data = Data(kind.1) + (text.data(using: kind.0, allowLossyConversion: true) ?? Data())
            let broken = Int.random(in: 0 ..< 4, using: &r)
            if broken == 0 { for _ in 0 ..< 4 { data.insert(UInt8.random(in: 0 ... 255, using: &r), at: data.startIndex + Int.random(in: 0 ... data.count, using: &r)) } }
            if broken == 1, Bool.random(using: &r) { data = Data((0 ..< Int.random(in: 0 ... 300, using: &r)).map { _ in UInt8.random(in: 0 ... 255, using: &r) }) }
            try data.write(to: url)
            let asked = Int.random(in: 0 ..< 3, using: &r) == 0 ? codes.randomElement(using: &r)! : ECEncodingAutoDetect
            if asked != ECEncodingAutoDetect { SakuraDocument.requestedEncodings[SakuraDocument.encodingKey(url)] = asked }
            current = "\(seed) 開く"
            guard let (document, view) = try? open(url) else { put("\(seed)\t0\t開く \(asked)\t開けない\t\t\t\t\(said())\t"); return }
            put("\(seed)\t0\t開く \(url.pathExtension) \(kind.0) \(data.count) \(asked)\t\(lines(document.editor))\t\(document.lostSomeOnLoad ? "失" : "")\t\t\t\(said())\t")
            for i in 1 ... 5 {
                let settings = SakuraDocument.SaveSettings(encoding: codes.randomElement(using: &r)!, bom: Bool.random(using: &r), eol: [EditorEol.none, .crlf, .lf, .cr].randomElement(using: &r)!)
                let words = Self.texts.randomElement(using: &r)!, line = Int.random(in: 0 ... 1000, using: &r), what = Int.random(in: 0 ..< 6, using: &r), code = codes.randomElement(using: &r)!
                current = "\(seed) \(i)"
                var name = "", result = ""
                if what == 0 {
                    name = "開き直す \(code)"
                    document.updateChangeCount(.changeCleared)
                    document.reopen(encoding: code, confirm: false)
                    spin(0.01)
                } else {
                    let at = pos(line % max(1, document.editor.lineCount), 0)
                    view.setCaret(at)
                    view.insertText(words, replacementRange: nowhere)
                    let to = workDir.appendingPathComponent("s\(seed)-\(i).txt")
                    name = "保存 \(settings.encoding)\(settings.bom ? "B" : "") \(settings.eol.rawValue)"
                    document.nextSaveSettings = settings
                    do {
                        try document.writeSafely(to: to, ofType: "public.plain-text", for: what == 1 ? .saveToOperation : .saveAsOperation)
                        let saved = try Data(contentsOf: to)
                        result = "\(digest(saved)) \(saved.count)"
                        let again = try SakuraDocument(contentsOf: to, ofType: "public.plain-text")
                        result += " → " + lines(again.editor) + (again.lostSomeOnLoad ? "失" : "")
                        again.close()
                    } catch { result = "失敗 \((error as NSError).domain) \((error as NSError).code)" }
                    document.nextSaveSettings = nil
                }
                put("\(seed)\t\(i)\t\(name)\t\(lines(document.editor))\t\(result)\t\t\t\(said())\t")
            }
            for other in NSDocumentController.shared.documents where other !== document { other.updateChangeCount(.changeCleared); other.close() }
            close(document)
        }
    }

    /// 印刷：でたらめな文書・設定 → 桁割り、ページの字と位置、ページの絵、プレビューの画面
    func testPrints() throws {
        keepSettings()
        let before = PrintCore.setting(at: 0)
        restore { PrintCore.setSetting(before, at: 0) }
        try cases { seed in
            var r = Rand(s: seed &* 15_485_863)
            let (document, view) = try open("p.\(["txt", "cpp", "html"].randomElement(using: &r)!)", (0 ..< Int.random(in: 1 ... 4, using: &r)).map { _ in content(&r) }.joined()), controller = try controller(document)
            current = "\(seed)"
            var changed = settings(&r, view)
            for i in 0 ..< 3 {
                let s = PrintCore.setting(at: 0)
                func pick<T>(_ values: [T]) -> T { values.randomElement(using: &r)! }
                s.fontHeight = pick([15, 31, 31, 60, 120]); s.fontWidth = pick([0, 15, 30]); s.columns = pick([1, 1, 2, 4]); s.columnSpace = pick([0, 100, 500]); s.lineSpacing = pick([0, 30, 100])
                s.marginTop = pick([0, 100, 300]); s.marginBottom = pick([0, 100, 200]); s.marginLeft = pick([0, 200, 400]); s.marginRight = pick([0, 200])
                s.orientation = Bool.random(using: &r) ? .portrait : .landscape; s.paperSize = PrintCore.papers.randomElement(using: &r)!.paperID
                s.colorPrint = Bool.random(using: &r); s.wordWrap = Bool.random(using: &r); s.kinsokuHead = Bool.random(using: &r); s.kinsokuTail = Bool.random(using: &r); s.kinsokuRet = Bool.random(using: &r); s.kinsokuKuto = Bool.random(using: &r)
                s.lineNumber = Bool.random(using: &r)
                let words = ["", "$f", "$p/$P", "- $p -", "&あいう", "$n\tx", "長い文字列の見出し長い文字列の見出し長い文字列の見出し長い文字列の見出し"]
                s.headers = (0 ..< 3).map { _ in pick(words) }; s.footers = (0 ..< 3).map { _ in pick(words) }
                PrintCore.setSetting(s, at: 0)
                changed += " \(s.fontHeight)×\(s.fontWidth) 段\(s.columns) 紙\(s.paperSize)\(s.orientation == .portrait ? "縦" : "横") 行\(s.lineNumber) 色\(s.colorPrint)"
                controller.togglePrintPreview()
                spin(0.01)
                guard let preview = controller.printPreview else { put("\(seed)\t\(i)\t\(changed)\tプレビューなし\t\t\t\t\(said())\t"); continue }
                let expand = view.expandParameterView, layout = document.editor.makePrintLayout(PrintCore.setting(at: 0)), pages = PrintPagesView(layout: layout, renderer: PrintPageRenderer(layout: layout), view: expand)
                var text = "", place = "", ink = ""
                for number in 0 ..< min(3, layout.pageCount) {
                    let page = layout.page(number, view: expand)
                    text += page.runs.map(\.text).joined(separator: "|") + "\n"
                    place += page.runs.map { "\($0.x),\($0.baseline),\($0.dx),\($0.zen),\($0.tab),\($0.color),\($0.bold),\($0.underline)" }.joined(separator: "|") + "\(page.alignedTexts.count) \(page.rules.count)\n"
                    let width = Int(CGFloat(layout.paperWidth) * PrintPagesView.unitsToPoints), height = Int(CGFloat(layout.paperHeight) * PrintPagesView.unitsToPoints)
                    guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { continue }
                    context.setFillColor(CGColor(gray: 1, alpha: 1))
                    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
                    context.translateBy(x: 0, y: CGFloat(height))
                    context.scaleBy(x: 1, y: -1)
                    pages.drawPage(number, in: context)
                    ink += digest(UnsafeRawBufferPointer(start: context.data, count: context.bytesPerRow * height)) + " "
                    if let folder = env["CMP_SHOT"], let image = context.makeImage() { try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: folder).appendingPathComponent("\(seed)-\(i)-\(number).png")) }
                }
                put("\(seed)\t\(i)\t\(changed)\t\(digest(Data(text.utf8))) 頁\(layout.pageCount) \(layout.columns)×\(layout.lines) 番\(layout.lineNumberColumns)\t\(digest(Data(place.utf8)))\t\(ink)\(state(controller, document, kept: nil, shot: "\(seed)-\(i)").components(separatedBy: "\t")[2])\t\t\(preview.pageCount) \(said())\t")
                controller.togglePrintPreview()
                changed = ""
            }
            close(document)
        }
    }

    private static let sources = ["class A {", "};", "public:", "void f(int a)", "{", "}", "int A::g() const {", "namespace n {", "template<class T> T h(T t) {", "#define X(a) a", "struct S;", "enum E { a };", "/* c */", "// class B {", "\"class C {\"", "def f(x):", "    def g(self):", "class P(object):",
                                  "\treturn 1", "sub foo {", "package Bar;", "Public Sub T()", "End Sub", "Private Function U(a As Integer) As String", "<h1>題</h1>", "<div id=\"x\">", "</div>", "<!-- c -->", "<h2>二<b>章</b></h2>", "\\section{節}", "\\subsection{小}", "\\begin{x}",
                                  "■章", "□節", "◇項", ".見出し", "..小見出し", "1. 項目", "(1) 小", "(a) x", "CREATE OR REPLACE PROCEDURE p IS", "BEGIN", "END;", "FUNCTION q RETURN NUMBER IS", "label:", "proc near", "endp", " IDENTIFICATION DIVISION.", " PROGRAM-ID. X.", "f(X) -> X.",
                                  "-module(m).", "<a><b>c</b></a>", "", "\t", "　■全角", "public class J extends K {", "@Override public void m() throws E {"]

    /// アウトライン解析（全部の種類）、DIFF の印、Grep の結果
    func testAnalyses() throws {
        keepSettings()
        GrepRunner.showsRunningPanel = false
        restore { GrepRunner.showsRunningPanel = true; GrepDialogController.runModal = nil }
        let kinds: [OutlineType] = [.default, .c, .cCpp, .plSql, .text, .java, .cobol, .asm, .perl, .visualBasic, .wzText, .html, .tex, .python, .erlang, .xml, .cpp, .bookmark]
        try cases { seed in
            var r = Rand(s: seed &* 32_452_843)
            func source() -> [String] { (0 ..< Int.random(in: 0 ... 40, using: &r)).map { _ in (Int.random(in: 0 ..< 4, using: &r) == 0 ? "\t" : "") + Self.sources.randomElement(using: &r)! } }
            var text = source()
            let folder = workDir.appendingPathComponent("g\(seed)")
            try FileManager.default.createDirectory(at: folder.appendingPathComponent("sub"), withIntermediateDirectories: true)
            let (document, view) = try open("g\(seed)/a.\(["txt", "cpp", "html", "pl", "py", "java", "bas", "sql", "tex"].randomElement(using: &r)!)", text.joined(separator: "\r\n"))
            current = "\(seed)"
            func tree(_ nodes: [OutlineNode], _ depth: Int) -> String { nodes.map { String(repeating: " ", count: depth) + $0.label + "\n" + tree($0.children, depth + 1) }.joined() }
            for (i, kind) in kinds.enumerated() {
                let result = document.editor.analyzeOutline(kind)
                let items = result.items.map { "\($0.line),\($0.column),\($0.layoutLine),\($0.layoutColumn),\($0.name),\($0.info),\($0.depth)" }.joined(separator: "\n")
                put("\(seed)\t\(i)\tアウトライン \(kind.rawValue)\t\(digest(Data(plain(items).utf8))) \(result.items.count) \(result.title)\t\(digest(Data(plain(tree(result.tree, 0) + result.clipText).utf8))) \(result.type.rawValue) \(result.listType.rawValue)\t\t\t\(said())\t")
            }
            for i in 0 ..< 4 {
                var other = text
                for _ in 0 ..< Int.random(in: 0 ... 5, using: &r) {
                    let at = other.isEmpty ? 0 : Int.random(in: 0 ..< other.count, using: &r)
                    switch Int.random(in: 0 ..< 3, using: &r) {
                    case 0: other.insert(Self.sources.randomElement(using: &r)!, at: at)
                    case 1 where !other.isEmpty: other.remove(at: at)
                    default: if !other.isEmpty { other[at] = other[at].uppercased() + " " }
                    }
                }
                let flags = [0, 1, 2, 4, 8, 0x10, 0x20, 0x3F].randomElement(using: &r)!, result = document.editor.applyDiff(other.joined(separator: Bool.random(using: &r) ? "\r\n" : "\n"), flags: flags)
                put("\(seed)\t\(100 + i)\tDIFF \(flags)\t\((0 ..< document.editor.lineCount).map { String(document.editor.diffMark($0)) }.joined()) \(result.rawValue)\t\t\t\t\(said())\t")
            }
            for name in ["b.txt", "c.cpp", "sub/d.txt", "sub/e.html"] {
                text = source() + (0 ..< 3).map { _ in Self.texts.randomElement(using: &r)! }
                try (text.joined(separator: Bool.random(using: &r) ? "\r\n" : "\n").data(using: [.utf8, .shiftJIS, .utf16LittleEndian].randomElement(using: &r)!, allowLossyConversion: true) ?? Data()).write(to: folder.appendingPathComponent(name))
            }
            for i in 0 ..< 4 {
                let key = (Self.keys + ["class", "章", "END", "f\\("]).randomElement(using: &r)!, files = ["*.txt", "*.*", "*.cpp;*.html", "*.txt;!b.*", ""].randomElement(using: &r)!
                let checks = ["IDC_CHK_REGULAREXP", "IDC_CHK_LOHICASE", "IDC_CHK_WORD", "IDC_CHK_SUBFOLDER", "IDC_CHECK_FILE_ONLY", "IDC_CHECK_BASE_PATH", "IDC_CHECK_SEP_FOLDER"].map { ($0, Bool.random(using: &r)) }
                current = "\(seed) Grep \(i)"
                GrepDialogController.runModal = { dialog in
                    dialog.page.setText("IDC_COMBO_TEXT", key)
                    dialog.page.setText("IDC_COMBO_FILE", files)
                    dialog.page.setText("IDC_COMBO_FOLDER", folder.path)
                    dialog.page.setText("IDC_COMBO_EXCLUDE_FILE", "")
                    dialog.page.setText("IDC_COMBO_EXCLUDE_FOLDER", "")
                    for (id, on) in checks where dialog.page.control(id) != nil { dialog.page.setChecked(id, on) }
                    dialog.press("IDOK")
                    return dialog.isAccepted
                }
                view.showGrepDialog(nil)
                waitUntil(20) { GrepRunner.running.isEmpty }
                spin(0.02)
                let outputs = NSDocumentController.shared.documents.compactMap { $0 as? SakuraDocument }.filter { $0 !== document }
                let result = outputs.map { plain($0.editor.text) }.joined(separator: "\n＝\n")
                if let folder = env["CMP_SHOT"] { try? result.write(toFile: folder + "/grep-\(seed)-\(i).txt", atomically: false, encoding: .utf8) }
                put("\(seed)\t\(200 + i)\tGrep \(key) \(files) \(checks.map { $0.1 ? "1" : "0" }.joined())\t\(digest(Data(result.utf8))) \(result.utf16.count)\t\t\t\t\(said())\t")
                for other in outputs { other.updateChangeCount(.changeCleared); other.close() }
            }
            close(document)
        }
    }

    /// メニュー（3 つの言語、いろいろな状態）：項目・キー・使えるか・チェック。右クリック・カスタムメニューも
    func testMenus() throws {
        keepSettings()
        restore { L10n.language = "ja"; EditorCore.uiLanguage = L10n.coreLanguage }
        try cases { seed in
            var r = Rand(s: seed &* 49_979_687)
            L10n.language = ["ja", "en", "zh-Hans"][Int(seed % 3)]
            EditorCore.uiLanguage = L10n.coreLanguage
            let (document, view) = try open("m.\(["txt", "cpp"].randomElement(using: &r)!)", content(&r)), controller = try controller(document)
            current = "\(seed)"
            _ = settings(&r, view)
            for i in 0 ..< 6 {
                let what = i == 0 ? "開く" : step(&r, controller, document)
                settle(controller, wheel: what.hasPrefix("スクロール"))
                if document.editorWindowController == nil { break }
                var rows: [String] = [], states: [String] = []
                func walk(_ menu: NSMenu, _ depth: Int) {
                    for item in menu.items {
                        rows.append("\(depth) \(item.title)|\(item.keyEquivalent)|\(item.keyEquivalentModifierMask.rawValue)|\(item.tag)|\(item.action.map(NSStringFromSelector) ?? "")|\(item.isHidden)|\(item.isAlternate)|\(item.toolTip ?? "")")
                        if item.tag > 30000 { let state = CommandTable.validate(item.tag, from: view); states.append("\(item.tag)\(state.enabled ? "" : "灰")\(state.checked ? "✓" : "")") }
                        if let sub = item.submenu { walk(sub, depth + 1) }
                    }
                }
                walk(MainMenuBuilder.build(installingAppMenus: false), 0)
                rows = rows.map(plain)
                let custom = plain((0 ..< 25).map { "\($0)\n" + CustomMenus.dump(CustomMenus.makeMenu(index: $0, view: view)).joined(separator: "\n") }.joined(separator: "\n"))
                if let folder = env["CMP_SHOT"] {
                    for (name, text) in [("rows", rows.joined(separator: "\n")), ("states", states.joined(separator: "\n")), ("custom", custom)] { try? text.write(toFile: folder + "/\(seed)-\(i)-\(name).txt", atomically: false, encoding: .utf8) }
                }
                put("\(seed)\t\(i)\t\(L10n.language) \(what)\t\(digest(Data(rows.joined(separator: "\n").utf8))) \(rows.count)\t\(digest(Data(states.joined(separator: "\n").utf8))) \(states.count)\t\(digest(Data(custom.utf8))) \(custom.utf16.count)\t\t\(said())\t")
            }
            for other in NSDocumentController.shared.documents where other !== document { other.updateChangeCount(.changeCleared); other.close() }
            close(document)
        }
    }

    /// 検索・置換・ジャンプのダイアログ、アウトライン（ドッキング・フローティング）、入力補完、ツールバーの検索ボックスをでたらめに使う
    func testPanels() throws {
        keepSettings()
        let hides = OutlineWindowController.hidesOnDeactivate
        OutlineWindowController.hidesOnDeactivate = false
        restore { OutlineWindowController.hidesOnDeactivate = hides }
        func all(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(all) }
        let help: Set<String> = ["findHelp", "replaceHelp", "jumpHelp", "jumpPlsqlBlocks", "IDC_BUTTON_HELP", "IDC_BUTTON_MENU", "IDC_BUTTON_SETTING"]
        /// ダイアログの部品を 1 つ動かす。返すのは何をしたか
        func poke(_ root: NSView?, _ x: inout Rand) -> String {
            guard let root else { return "なし" }
            let controls = all(root).filter { view in
                guard let control = view as? NSControl, control.isEnabled, !control.isHiddenOrHasHiddenAncestor, !help.contains(control.accessibilityIdentifier()) else { return false }
                return control is NSButton || control is NSTableView || (control as? NSTextField)?.isEditable == true
            }.sorted { ($0.accessibilityIdentifier(), $0.frame.minY, $0.frame.minX) < ($1.accessibilityIdentifier(), $1.frame.minY, $1.frame.minX) }
            let pick = Int.random(in: 0 ..< 10_000, using: &x), key = (Self.keys + ["class", "", "\\", "(", "１２", "3", "-1"]).randomElement(using: &x)!, n = Int.random(in: 0 ..< 1000, using: &x)
            guard !controls.isEmpty else { return "部品なし" }
            let control = controls[pick % controls.count], id = control.accessibilityIdentifier()
            switch control {
            case let popup as NSPopUpButton:
                guard popup.numberOfItems > 0 else { return "\(id) 空" }
                popup.selectItem(at: n % popup.numberOfItems)
                popup.sendAction(popup.action, to: popup.target)
                return "\(id) \(popup.titleOfSelectedItem ?? "")"
            case let button as NSButton:
                button.performClick(nil)
                return "押 \(id)"
            case let table as NSTableView:
                guard table.numberOfRows > 0 else { return "\(id) 空" }
                table.selectRowIndexes([n % table.numberOfRows], byExtendingSelection: false)
                if n % 3 == 0, let action = table.doubleAction { NSApp.sendAction(action, to: table.target, from: table) } else if let action = table.action { NSApp.sendAction(action, to: table.target, from: table) }
                return "\(id) 行 \(n % table.numberOfRows)"
            case let field as NSTextField:
                field.stringValue = key
                (field.delegate as? NSControlTextEditingDelegate)?.controlTextDidChange?(Notification(name: NSControl.textDidChangeNotification, object: field))
                return "\(id) ← \(key)"
            default: return id
            }
        }
        func press(_ code: Int, _ window: NSWindow) -> NSEvent {
            let s = String(utf16CodeUnits: [unichar(code)], count: 1)
            return NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: s, charactersIgnoringModifiers: s, isARepeat: false, keyCode: 0)!
        }
        try cases { seed in
            var r = Rand(s: seed &* 67_867_967)
            let text = (0 ..< Int.random(in: 3 ... 70, using: &r)).map { _ in (Int.random(in: 0 ..< 4, using: &r) == 0 ? "\t" : "") + Self.sources.randomElement(using: &r)! }.joined(separator: "\r\n")
            let (document, view) = try open("q\(seed).\(["txt", "cpp", "html", "pl", "py", "java", "sql"].randomElement(using: &r)!)", text), controller = try controller(document), window = controller.window!
            current = "\(seed)"
            window.setFrame(NSRect(x: 80, y: 120, width: Int.random(in: 400 ... 800, using: &r), height: Int.random(in: 280 ... 520, using: &r)), display: true)
            let first = settings(&r, view), section = "Types(\(view.document.typeIndex))"
            _ = EditorCore.setCommonSettings(["bUseHokanByFile": "1", "bUseHokanByKeyword": Bool.random(using: &r) ? "1" : "0", "bHokanLoHiCase": Bool.random(using: &r) ? "1" : "0"], section: section)
            _ = view.document.applyTypeSettingChange(view.document.typeIndex)
            let kept = KeptPicture(view)
            put("\(seed)\t0\t開く \(first)\t" + state(controller, document, kept: kept, shot: "\(seed)-0"))
            for i in 1 ... 16 {
                current = "\(seed) \(i)"
                let kind = Int.random(in: 0 ..< 16, using: &r)
                var x = Rand(s: r.next()), what = ""
                let active = controller.textView
                switch kind {
                case 0, 1, 2:
                    if active.findPanel?.window?.isVisible != true { active.showFindPanel(nil) }
                    what = "検索 " + poke(active.findPanel?.window?.contentView, &x)
                case 3, 4, 5:
                    if active.replacePanel?.window?.isVisible != true { active.showReplacePanel(nil) }
                    what = "置換 " + poke(active.replacePanel?.window?.contentView, &x)
                case 6:
                    JumpDialogController.shared.begin(for: active, in: window)
                    what = "ジャンプ " + poke(JumpDialogController.shared.content, &x) + "・" + poke(JumpDialogController.shared.content, &x)
                    if let sheet = window.attachedSheet { let ok = Bool.random(using: &x) ? "jumpOK" : "jumpCancel"; all(sheet.contentView!).compactMap { $0 as? NSButton }.first { $0.accessibilityIdentifier() == ok }?.performClick(nil); what += "・" + ok }
                    if let sheet = window.attachedSheet { window.endSheet(sheet); what += "・残" }
                case 7, 8, 9:
                    if active.outlinePanel == nil { active.showOutline(nil); what = "アウトライン 出す" } else if Bool.random(using: &x), let panel = active.outlinePanel {
                        let items = panel.makeMenu(dropDown: true).items.filter { !$0.isSeparatorItem && $0.isEnabled }.prefix(7), item = items[Int.random(in: 0 ..< items.count, using: &x)]
                        _ = item.target?.perform(item.action, with: item)
                        what = "アウトライン \(item.title)"
                    } else { what = "アウトライン " + poke(active.outlinePanel?.page.view, &x) }
                case 10, 11:
                    active.insertText(["c", "re", "st", "P", "f", "in"].randomElement(using: &x)!, replacementRange: nowhere)
                    CommandTable.perform(31430, from: active)
                    let code = [NSDownArrowFunctionKey, NSUpArrowFunctionKey, NSPageDownFunctionKey, NSEndFunctionKey, NSCarriageReturnCharacter, NSTabCharacter, 0x1B].randomElement(using: &x)!
                    if active.hokanActive { _ = active.hokanHandleKey(press(code, window)); what = "補完 \(code) \(active.hokanWindow?.words.count ?? 0)" } else { what = "補完なし" }
                case 12:
                    if let box = all(window.contentView!).first(where: { $0.accessibilityIdentifier() == "toolbar.searchBox" }) as? NSComboBox { box.stringValue = Self.keys.randomElement(using: &x)!; box.sendAction(box.action, to: box.target); what = "検索ボックス \(box.stringValue)" } else { what = "検索ボックスなし" }
                default: what = step(&x, controller, document)
                }
                settle(controller, wheel: what.hasPrefix("スクロール"))
                if document.editorWindowController == nil { break }
                let now = controller.textView, panels = [now.findPanel?.window, now.replacePanel?.window, now.outlinePanel?.window, now.hokanWindow?.panel].map { panel in panel.flatMap { $0.isVisible ? "\(Int($0.frame.width))×\(Int($0.frame.height)) " + digest(picture($0)) : nil } ?? "-" }
                if let folder = env["CMP_SHOT"] {
                    for (name, panel) in [("find", now.findPanel?.window), ("replace", now.replacePanel?.window), ("outline", now.outlinePanel?.window), ("hokan", now.hokanWindow?.panel)] { if let panel, panel.isVisible { try? picture(panel)?.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: folder).appendingPathComponent("\(seed)-\(i)-\(name).png")) } }
                }
                put("\(seed)\t\(i)\t\(what)\t" + state(controller, document, kept: kept, shot: "\(seed)-\(i)") + " " + panels.joined(separator: " "))
                if document.editor.textLength > 60_000 { break }
            }
            EditorTextView.resetFont()
            for one in panes(controller) { one.hokanHide() }
            let last = controller.textView
            last.findPanel?.close(); last.replacePanel?.close(); last.outlinePanel?.close()
            for other in NSDocumentController.shared.documents where other !== document { other.updateChangeCount(.changeCleared); other.close() }
            close(document)
            for (key, value) in [("bDispTabWnd", "0"), ("bDispMiniMap", "0"), ("bDispTOOLBAR", "1"), ("bDispSTATUSBAR", "1"), ("bDispFUNCKEYWND", "0"), ("bOutlineDockDisp", "0"), ("eOutlineDockSide", "0"), ("bOutlineDockSync", "0")] { _ = EditorCore.setCommonSetting(value, section: "Common", key: key) }
        }
    }
}
