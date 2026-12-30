// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge
import XCTest

/// 設定画面の全部のページ・対話框・窓口を、日本語・英語・中国語で画像にして、文字が入りきらない所・重なる所を problems.txt に書き出す。
/// macOS の版によるボタンの余白・字の幅の違いを見る（第 9 次全面测试。App は macOS 13.3 から使えるので、古い版でも確かめる）。
/// .github/workflows/old-macos.yml の「shots」が、このファイルを app/Tests に置いて動かす。SAKURA_SHOT_DIR（出す場所）がなければ飛ばす
final class LayoutShotsTests: XCTestCase {
    private var dir = URL(fileURLWithPath: NSTemporaryDirectory()), lines: [String] = [], count = 0, language = "ja"
    private var saved = (EditorTextView.messageHandler, EditorTextView.selectImeTarget, EditorTextView.defaultPasteboard)

    override func setUpWithError() throws {
        guard let path = ProcessInfo.processInfo.environment["SAKURA_SHOT_DIR"], !path.isEmpty else { throw XCTSkip("SAKURA_SHOT_DIR（画像を出す場所）がない") }
        _ = TestCore.home; _ = NSApplication.shared
        dir = URL(fileURLWithPath: path, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        saved = (EditorTextView.messageHandler, EditorTextView.selectImeTarget, EditorTextView.defaultPasteboard)
        EditorTextView.messageHandler = { _ in }; EditorTextView.selectImeTarget = { _ in }
        EditorTextView.defaultPasteboard = NSPasteboard(name: NSPasteboard.Name("jp.sakura-editor.layoutshots.\(getpid())"))
    }

    override func tearDown() { (EditorTextView.messageHandler, EditorTextView.selectImeTarget, EditorTextView.defaultPasteboard) = saved }

    private func spin(_ seconds: TimeInterval) { RunLoop.main.run(until: Date(timeIntervalSinceNow: seconds)) }

    private static func all(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(all) }

    /// 文字が入りきらない・部品が重なる所。標題・字の本当の幅と、部品の中で字を描く所の幅を比べる（余白の分は、足りなくても見た目は切れないことがある）
    private func check(_ name: String, _ root: NSView) {
        root.layoutSubtreeIfNeeded()
        var frames: [(String, NSRect)] = []
        for view in Self.all(root) where !view.isHiddenOrHasHiddenAncestor && view.frame.width > 0 && view.enclosingScrollView == nil {
            var parent = view.superview, inside = false
            while let p = parent, p !== root { if p is NSControl { inside = true }; parent = p.superview }
            if inside { continue }
            var title = ""
            if let button = view as? NSButton, !(button is NSPopUpButton), !button.title.isEmpty, let cell = button.cell as? NSButtonCell, button.imagePosition != .imageOnly {
                title = button.title
                let need = ceil(cell.attributedTitle.size().width), room = cell.titleRect(forBounds: button.bounds).width, fit = button.fittingSize.width
                if need > room + 0.5 { lines.append("\(language)\t\(name)\tボタンの字が切れる\t\(title)\t字 \(Int(need)) 描く所 \(Int(room)) ボタン \(Int(button.frame.width)) ほしい幅 \(Int(fit))") }
                else if fit > button.frame.width + 0.5 { lines.append("\(language)\t\(name)\tボタンの余白が足りない\t\(title)\tボタン \(Int(button.frame.width)) ほしい幅 \(Int(fit))") }
            } else if let field = view as? NSTextField, !field.isEditable, !field.stringValue.isEmpty, let cell = field.cell {
                title = field.stringValue
                if cell.wraps && field.maximumNumberOfLines != 1 {
                    let need = cell.cellSize(forBounds: NSRect(x: 0, y: 0, width: field.bounds.width, height: 10000)).height
                    if need > field.bounds.height + 2 { lines.append("\(language)\t\(name)\t文字の高さが足りない\t\(title.prefix(40))\t要る \(Int(need)) 欄 \(Int(field.bounds.height))") }
                } else if cell.cellSize.width > field.bounds.width + 1 { lines.append("\(language)\t\(name)\t文字が切れる\t\(title.prefix(40))\t要る \(Int(cell.cellSize.width)) 欄 \(Int(field.bounds.width))") }
            } else { continue }
            // 重なりは、影などを除いた、見える所（alignment rect）で比べる
            let superview = view.superview ?? root, frame = root.convert(view.alignmentRect(forFrame: view.frame), from: superview)
            for (other, rect) in frames { let r = frame.intersection(rect); if r.width > 3 && r.height > 5 { lines.append("\(language)\t\(name)\t重なる\t\(title.prefix(30))／\(other.prefix(30))\t\(Int(r.width))×\(Int(r.height))") } }
            // Retina でない画面では、半端な位置（0.5 点など）の部品の字がぼやける
            let origin = view.convert(view.bounds, to: nil)
            if abs(origin.minX - origin.minX.rounded()) > 0.01 || abs(origin.minY - origin.minY.rounded()) > 0.01 { lines.append("\(language)\t\(name)\t位置が半端（Retina でない画面でぼやける）\t\(title.prefix(40))\t\(NSStringFromRect(origin))") }
            if !root.bounds.insetBy(dx: -1, dy: -1).contains(frame) { lines.append("\(language)\t\(name)\t窓口の外\t\(title.prefix(40))\t\(NSStringFromRect(frame))") }
            frames.append((title, frame))
        }
    }

    private func shoot(_ name: String, _ window: NSWindow?) {
        guard let window, let content = window.contentView else { lines.append("\(language)\t\(name)\t開けない"); return }
        window.orderFront(nil); spin(0.03); count += 1
        let view = content.superview ?? content, r = view.bounds
        if let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(r.width * 2), pixelsHigh: Int(r.height * 2), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                      colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) {
            rep.size = r.size; view.cacheDisplay(in: r, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent("\(language)-\(name.replacingOccurrences(of: "/", with: "／")).png"))
        }
        check(name, content); window.orderOut(nil)
    }

    private func shoot(_ name: String, _ page: PropPage?) {
        shoot(name, page.map { $0.view.window ?? $0.makePanel(title: name, deferred: true) })
    }

    private func document() throws -> SakuraDocument {
        let url = TestCore.home.appendingPathComponent("layoutshots.cpp")
        try Data("#include \"a.h\"\r\nint main() {\r\n\treturn 0;\t// 日本語のコメント\r\n}\r\nint f(int x) {\r\n}\r\n".utf8).write(to: url)
        let document = SakuraDocument(); try document.read(from: url, ofType: "public.plain-text"); document.fileURL = url
        document.makeWindowControllers(); document.showWindows(); spin(0.05); return document
    }

    func testShots() throws {
        for l in ["ja", "en", "zh-Hans"] {
            language = l; L10n.language = l; EditorCore.uiLanguage = L10n.coreLanguage
            try autoreleasepool { try shootAll() }
        }
        L10n.language = "ja"; EditorCore.uiLanguage = L10n.coreLanguage
        checkResponseFile()
        let head = "macOS \(ProcessInfo.processInfo.operatingSystemVersionString)　画像 \(count) 枚　書き出し \(lines.count) 行"
        try ([head] + lines).joined(separator: "\n").write(to: dir.appendingPathComponent("problems.txt"), atomically: true, encoding: .utf8)
        print("LayoutShots \(head)")
    }

    private func shootAll() throws {
        if let common = CommonSettingsWindowController() {
            for i in 0..<common.pageCount { common.showPage(i); shoot("共通-\(String(format: "%02d", i))-\(common.pageName(i))", common.window) }
            common.cancel(nil)
        }
        if let type = TypeSettingsWindowController(typeIndex: 1) {
            for i in 0..<type.pageCount { type.showPage(i); shoot("タイプ別-\(String(format: "%02d", i))-\(type.pageName(i))", type.window) }
            type.cancel(nil)
        }
        for resource in ["CommonSettingsDialogs", "TypeSettingsDialogs", "EditSupportDialogs"] {
            for definition in PropDialogs.load(resource)?.dialogs ?? [] { shoot("部品-\(definition.dialog)", PropPage(definition: definition)) }
        }
        AboutPanel.shared.closePanel(nil); AboutPanel.shared.show(); shoot("バージョン情報", AboutPanel.shared.window); AboutPanel.shared.closePanel(nil)
        LicenseWindowController.shared.closeWindow(nil); LicenseWindowController.shared.show(); shoot("ライセンス情報", LicenseWindowController.shared.window); LicenseWindowController.shared.closeWindow(nil)
        // 文字コードの表示（ステータスバーの文字コード欄をダブルクリック）。値の列がそろっているか
        let format = L10n.tr("文字:\t\t%@ (%@)\n\nSJIS:\t\t%@\nJIS:\t\t%@\nEUC:\t\t%@\nLatin1:\t\t%@\nUTF-16:\t\t%@\nUTF-8:\t\t%@\nCESU-8:\t\t%@", comment: "STR_ERR_DLGEDITWND13")
        shoot("文字コード", EditorTextView.makeCodeBox(String(format: format, "あ", "U+3042", "82A0", "2422", "A4A2", "-", "U+3042", "E38182", "E38182")).window)
        let doc = try document(), controller = try XCTUnwrap(doc.editorWindowController), view = controller.textView
        defer { doc.close() }
        shoot("編集画面", controller.window)
        shoot("Grep", GrepDialogController(replace: false, state: view.grepDialogState, currentFilePath: "", sourceToken: GrepCore.sourceToken(view.grepSourceID))?.window)
        shoot("Grep置換", GrepDialogController(replace: true, state: view.grepReplaceDialogState, currentFilePath: "", sourceToken: GrepCore.sourceToken(view.grepSourceID))?.window)
        let find = FindPanelController(view: view), replace = ReplacePanelController(view: view), jump = JumpDialogController()
        shoot("検索", find.window); find.close(); shoot("置換", replace.window); replace.close(); _ = jump
        shoot("DIFF", DiffDialogController(view: view)?.window); shoot("ファイル比較", CompareDialogController(view: view)?.window)
        shoot("コントロールコード", CtrlCodeDialog()?.window); shoot("プロパティ", FilePropertyDialog(text: "a\nb")?.window); shoot("ウィンドウ一覧", WindowListDialog()?.window)
        shoot("プロファイル", ProfileManagerDialog()?.window)
        let favorite = FavoriteDialog(); shoot("履歴", favorite?.page); let print = PrintSettingDialog(currentIndex: 0, lineNumberColumns: 3); shoot("印刷ページ設定", print?.page)
        let types = TypeListDialog(selectedIndex: 0, enableTempChange: true); shoot("タイプ別設定一覧", types?.page)
        let words = KeywordSettingsDialog(tempSets: [0], typeIndex: 1, typeName: "C", typeExts: "c"); shoot("強調キーワード設定", words?.page)
        let tree = FileTreeDialogController(typeIndex: 0, folder: TestCore.home.path); shoot("ファイルツリー設定", tree?.page)
        view.showOutline(nil); spin(0.2); shoot("アウトライン", view.outlinePanel?.window)
        controller.togglePrintPreview(); spin(0.2); shoot("印刷プレビュー", controller.window); controller.togglePrintPreview()
    }

    /// 応答ファイル（-@=）の頭に BOM があるとき、最初のオプションが読めるか（String(contentsOfFile:) が BOM を残す macOS がある）
    private func checkResponseFile() {
        for (name, head) in [("BOM なし", [UInt8]()), ("BOM あり", [0xEF, 0xBB, 0xBF])] {
            let url = TestCore.home.appendingPathComponent("response.txt")
            try? Data(head + Array("-R -X=5 layoutshots.cpp".utf8)).write(to: url)
            let o = CommandLineOptions.parse(["-@=\(url.path)"], currentDirectory: TestCore.home.path)
            lines.append("-\t応答ファイル\t\(name)\tビューモード \(o.viewMode)\tX \(o.cursorX)　ファイル \((o.path as NSString).lastPathComponent)　2 つ目 \(o.files.map { ($0 as NSString).lastPathComponent })")
        }
    }
}
