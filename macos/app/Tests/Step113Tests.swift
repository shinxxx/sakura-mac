// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge
import XCTest

/// 第 113 步（修完后的整体复测）：第 112 步全面重测的 9 个问题里，以前只靠截图确认的部分改成自动测试。
///
/// - 1：Finder「このアプリケーションで開く」：做出来的 App 的 Info.plist 里登记了 json・xml・html・yaml・ini 等类型和 bat・conf 等扩展名
/// - 2：名前を付けて保存：保存面板里是现在的文件名（扩展名不变），不限定类型
/// - 6：ウィンドウ一覧：长路径从中间省略（文件名看得见）
/// - 8：印刷：本地网络的说明文字（日・英・中）
final class Step113Tests: XCTestCase {
    /// App の Info.plist（テストは App の中では走らない（ソースをテストのバンドルに入れている）ので、リポジトリのファイルを読む）
    private var appInfo: [String: Any] {
        let url = LicenseTests.root.appendingPathComponent("macos/app/Config/Info.plist")
        guard let data = try? Data(contentsOf: url) else { return [:] }
        return (try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]) ?? [:]
    }

    private var documentTypes: [[String: Any]] { appInfo["CFBundleDocumentTypes"] as? [[String: Any]] ?? [] }

    func testOpenWithContentTypes() throws {
        XCTAssertFalse(documentTypes.isEmpty, "Info.plist が読める")
        let types = Set(documentTypes.flatMap { $0["LSItemContentTypes"] as? [String] ?? [] })
        for type in ["public.plain-text", "public.text", "public.source-code", "public.script", "public.json", "public.xml",
                     "public.html", "public.yaml", "com.microsoft.ini", "public.log"] {
            XCTAssertTrue(types.contains(type), "LSItemContentTypes に \(type)")
        }
        // 全部 Editor・Alternate（ほかの App の既定を奪わない）・SakuraDocument
        for t in documentTypes {
            XCTAssertEqual(t["CFBundleTypeRole"] as? String, "Editor", "\(t["CFBundleTypeName"] ?? "?")")
            XCTAssertEqual(t["LSHandlerRank"] as? String, "Alternate", "\(t["CFBundleTypeName"] ?? "?")")
            XCTAssertEqual(t["NSDocumentClass"] as? String, "SakuraDocument", "\(t["CFBundleTypeName"] ?? "?")")
        }
    }

    func testOpenWithPlainExtensions() throws {
        let extensions = Set(documentTypes.flatMap { $0["CFBundleTypeExtensions"] as? [String] ?? [] })
        // 第 112 步の system-check で「このアプリケーションで開く」に出なかったもの
        for ext in ["bat", "conf", "ini", "yml", "yaml", "log", "cmd", "cfg", "toml", "properties", "sql", "tsv"] {
            XCTAssertTrue(extensions.contains(ext), "CFBundleTypeExtensions に \(ext)")
        }
        XCTAssertEqual(extensions.count, Set(extensions.map { $0.lowercased() }).count, "大文字小文字の重複なし")
    }

    func testLocalNetworkUsageDescription() throws {
        let ja = try XCTUnwrap(appInfo["NSLocalNetworkUsageDescription"] as? String)
        XCTAssertTrue(ja.contains("印刷"), ja)
        for (lang, word) in [("en", "Print"), ("zh-Hans", "打印")] {
            let path = LicenseTests.root.appendingPathComponent("macos/app/Resources/\(lang).lproj/InfoPlist.strings").path
            let strings = try XCTUnwrap(NSDictionary(contentsOfFile: path) as? [String: String], lang)
            let text = try XCTUnwrap(strings["NSLocalNetworkUsageDescription"], lang)
            XCTAssertTrue(text.contains(word), "\(lang)：\(text)")
        }
    }

    /// 名前を付けて保存：sample.cpp は sample.cpp のまま、拡張子を隠さない、種類を限定しない
    func testSavePanelKeepsFileName() throws {
        _ = TestCore.home
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("s113-\(UUID().uuidString.prefix(8))")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        for name in ["sample.cpp", "data.json", "build.bat", "README"] {
            let url = dir.appendingPathComponent(name)
            try "x\n".write(to: url, atomically: true, encoding: .utf8)
            let document = try SakuraDocument(contentsOf: url, ofType: "public.plain-text")
            document.makeWindowControllers()
            defer { document.close() }
            let panel = NSSavePanel()
            XCTAssertTrue(document.prepareSavePanel(panel))
            XCTAssertEqual(panel.nameFieldStringValue, name, "保存ダイアログの名前")
            XCTAssertTrue(panel.allowedContentTypes.isEmpty, "\(name)：種類を限定しない")
            XCTAssertTrue(panel.allowsOtherFileTypes, name)
            XCTAssertFalse(panel.isExtensionHidden, name)
        }
    }

    /// ウィンドウ一覧：長いパスは真ん中を省き、ファイル名（最後）が見える
    func testWindowListTruncatesInTheMiddle() throws {
        _ = TestCore.home
        let deep = (1...12).map { "folder-with-a-long-name-\($0)" }.joined(separator: "/")
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("s113w-\(UUID().uuidString.prefix(8))").appendingPathComponent(deep)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir.deletingLastPathComponent()) }
        let url = dir.appendingPathComponent("visible-file-name.txt")
        try "x\n".write(to: url, atomically: true, encoding: .utf8)
        let document = try SakuraDocument(contentsOf: url, ofType: "public.plain-text")
        NSDocumentController.shared.addDocument(document)
        document.makeWindowControllers()
        defer { WindowListDialog.current?.close(); document.close() }
        let controller = try XCTUnwrap(document.editorWindowController)
        TabGroup.resetGroups()
        TabGroup.sync()
        let dialog = try XCTUnwrap(WindowListDialog.show(parent: nil))
        let row = try XCTUnwrap(dialog.entries.firstIndex { $0.id == ObjectIdentifier(controller) }, "一覧に出る：\(dialog.entries.map(\.label))")
        XCTAssertTrue(dialog.entries[row].label.hasSuffix("visible-file-name.txt") || dialog.entries[row].label.contains("visible-file-name.txt "), dialog.entries[row].label)
        let list = try XCTUnwrap(dialog.list)
        let check = try XCTUnwrap(list.cellView?(row, 0) as? NSButton)
        let style = check.attributedTitle.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle
        XCTAssertEqual(style?.lineBreakMode, .byTruncatingMiddle, "真ん中を省く")
        // 実際に一覧の幅で描くと、最後のファイル名が残り、途中が「…」になる
        let width = list.table.tableColumns.first?.width ?? 300
        XCTAssertLessThan(width, check.attributedTitle.size().width, "テストのパスは一覧の幅より長い")
        let cell = try XCTUnwrap(check.cell as? NSButtonCell)
        let shown = cell.attributedTitle
        let layout = NSLayoutManager(), storage = NSTextStorage(attributedString: shown)
        let container = NSTextContainer(size: NSSize(width: width - 24, height: 40))
        container.maximumNumberOfLines = 1
        container.lineBreakMode = .byTruncatingMiddle
        layout.addTextContainer(container)
        storage.addLayoutManager(layout)
        let glyphs = layout.glyphRange(for: container)
        let truncated = layout.truncatedGlyphRange(inLineFragmentForGlyphAt: 0)
        XCTAssertGreaterThan(glyphs.length, 0)
        XCTAssertNotEqual(truncated.location, NSNotFound, "省略される")
        let lastVisible = layout.characterIndexForGlyph(at: NSMaxRange(glyphs) - 1)
        XCTAssertEqual(lastVisible, shown.length - 1, "最後の文字（ファイル名）が見える")
        XCTAssertGreaterThan(layout.characterIndexForGlyph(at: truncated.location), 0, "省くのは途中（先頭ではない）")
    }
}
