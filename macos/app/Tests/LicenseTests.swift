// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import XCTest

/// 第 51 步：バージョン情報とライセンス情報（AboutPanel.swift、LicenseWindow.swift）
final class LicenseTests: XCTestCase {
    /// 仓库的根目录
    static var root: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent()	// Tests
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()	// app, macos, 根
    }

    override func setUp() {
        _ = TestCore.home
        _ = NSApplication.shared
    }

    override func tearDown() {
        LicenseWindowController.shared.closeWindow(nil)
        AboutPanel.shared.closePanel(nil)
    }

    /// Resources/Licenses/ 的文件与仓库里的原文件（LICENSE、子模块的许可证）逐字节相同，App（这里是测试的 bundle）里也有
    func testLicenseFilesMatchUpstream() throws {
        let licenses = Self.root.appendingPathComponent("macos/app/Resources/Licenses")
        var expected: Set<String> = []
        for component in LicenseComponent.all {
            XCTAssertEqual(component.files.count, component.upstream.count, component.id)
            for (file, upstream) in zip(component.files, component.upstream) {
                expected.insert(file)
                let copy = try Data(contentsOf: licenses.appendingPathComponent(file))
                let original = try Data(contentsOf: Self.root.appendingPathComponent(upstream))
                XCTAssertEqual(copy, original, "\(file) 与 \(upstream) 不同（更新子模块后请重新复制）")
                let text = try XCTUnwrap(LicenseComponent.fileText(file), "bundle 里没有 Licenses/\(file)")
                XCTAssertGreaterThan(text.count, 500, file)
                XCTAssertFalse(text.hasPrefix("\u{FEFF}"), "去掉 BOM")
            }
        }
        // 文件夹里没有多余的文件
        let present = Set(try FileManager.default.contentsOfDirectory(atPath: licenses.path))
        XCTAssertEqual(present, expected)
    }

    /// 链接进 App 的库（project.yml 的 OTHER_LDFLAGS）都有许可证
    func testEveryLinkedLibraryHasLicense() throws {
        let project = try String(contentsOf: Self.root.appendingPathComponent("macos/app/project.yml"), encoding: .utf8)
        let line = try XCTUnwrap(project.components(separatedBy: .newlines).first { $0.contains("OTHER_LDFLAGS:") })
        let linked = Set(line.split(whereSeparator: { $0.isWhitespace }).filter { $0.hasPrefix("-l") }.map { String($0.dropFirst(2)) })
        XCTAssertEqual(linked, ["sakura_core_api", "sakura_core", "bregonig", "onigmo", "cmigemo"])
        let covered = Set(LicenseComponent.all.flatMap(\.libraries))
        XCTAssertEqual(linked.subtracting(covered), [], "许可证没有列出的库")
        // Swift Package 等别的依赖也没有（有的话也要加到许可证里）
        XCTAssertFalse(project.contains("packages:"), "project.yml 加了 Swift Package：许可证也要加")
    }

    /// 版本与子模块相同（更新子模块时提醒改 LicenseComponent.all）
    func testVersionsMatchSubmodules() throws {
        func read(_ path: String) throws -> String {
            try String(contentsOf: Self.root.appendingPathComponent(path), encoding: .utf8)
        }
        func define(_ text: String, _ name: String) -> String? {
            for line in text.components(separatedBy: .newlines) {
                let parts = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
                if parts.count >= 3 && parts[0] == "#define" && parts[1] == name { return String(parts[2]) }
            }
            return nil
        }
        let onigmo = try read("externals/Onigmo/onigmo.h")
        let onigmoVersion = ["MAJOR", "MINOR", "TEENY"].compactMap { define(onigmo, "ONIGMO_VERSION_\($0)") }.joined(separator: ".")
        let bregonig = try read("externals/bregonig/src/version.h")
        let bregonigVersion = ["MAJOR", "MINOR"].compactMap { define(bregonig, "BREGONIG_VERSION_\($0)") }.joined(separator: ".")
        let cmigemo = try read("externals/cmigemo/VERSION").trimmingCharacters(in: .whitespacesAndNewlines)
        let versions = Dictionary(uniqueKeysWithValues: LicenseComponent.all.map { ($0.id, $0.version) })
        XCTAssertEqual(versions["onigmo"], onigmoVersion)
        XCTAssertEqual(versions["bregonig"], bregonigVersion)
        XCTAssertEqual(versions["cmigemo"], cmigemo)
    }

    /// 每一项的文字：名字、许可证、URL、说明、原文
    func testComponentTexts() throws {
        let ids = LicenseComponent.all.map(\.id)
        XCTAssertEqual(ids, ["sakura", "onigmo", "bregonig", "cmigemo", "sarasa"])
        let byID = Dictionary(uniqueKeysWithValues: LicenseComponent.all.map { ($0.id, $0) })
        let sakura = try XCTUnwrap(byID["sakura"]).text
        XCTAssertTrue(sakura.hasPrefix("Sakura Editor\nzlib License\nhttps://github.com/sakura-editor/sakura\n"))
        XCTAssertTrue(sakura.contains("サクラエディタの公式版ではありません"), "修改版的声明（zlib 第 2 条）")
        XCTAssertTrue(sakura.contains("3. This notice may not be removed or altered from any source distribution."))
        let onigmo = try XCTUnwrap(byID["onigmo"]).text
        XCTAssertTrue(onigmo.hasPrefix("Onigmo 6.2.0\nBSD 2-Clause License\n"))
        XCTAssertTrue(onigmo.contains("Copyright (c) 2002-2018  K.Kosako"))
        XCTAssertTrue(onigmo.contains("Redistributions in binary form must reproduce the above copyright"))
        let bregonig = try XCTUnwrap(byID["bregonig"]).text
        XCTAssertTrue(bregonig.contains("Artistic License を選んでいます"))
        XCTAssertTrue(bregonig.contains("The \"Perl Artistic License\""))
        XCTAssertTrue(bregonig.contains("Copyright (C) 2006  K.Takata"), "bsd_license.txt も")
        let cmigemo = try XCTUnwrap(byID["cmigemo"]).text
        XCTAssertTrue(cmigemo.contains("Copyright (c) 2003-2007 MURAOKA Taro (KoRoN)"))
        XCTAssertTrue(cmigemo.contains("辞書（SKK 辞書、GPL）は同梱していません"))
        let font = try XCTUnwrap(byID["sarasa"]).text
        XCTAssertTrue(font.hasPrefix("Sarasa Gothic 1.0.44\nSIL Open Font License 1.1\nhttps://github.com/be5invis/Sarasa-Gothic\n"))
        XCTAssertTrue(font.contains("更紗黒体 Mono の SC・J・TC"))
        XCTAssertTrue(font.contains("Copyright (c) 2015-2025, Renzhi Li"))
        XCTAssertTrue(font.contains("SIL Open Font License, Version 1.1"))
        for component in LicenseComponent.all {
            XCTAssertFalse(component.text.contains("が見つかりません"), component.id)
        }
        // 英語・中国語
        try LocalizationTests.inLanguage("en") {
            XCTAssertTrue(try XCTUnwrap(byID["bregonig"]).text.contains("this app uses it under the Artistic License"))
            XCTAssertTrue(try XCTUnwrap(byID["sarasa"]).text.contains("The editor's default font (Sarasa Mono SC, J and TC"))
        }
        try LocalizationTests.inLanguage("zh-Hans") {
            XCTAssertTrue(try XCTUnwrap(byID["cmigemo"]).text.contains("不附带 Migemo 词典"))
            XCTAssertTrue(try XCTUnwrap(byID["sarasa"]).text.contains("更纱黑体"))
        }
    }

    /// バージョン情報の macOS の行は界面の語言によらない（「macOS 27.0.1 (26A434)」）
    func testAboutOSVersionIsNotLocalized() throws {
        let pattern = #"^macOS \d+\.\d+\.\d+ \([0-9A-Za-z]+\)$"#
        XCTAssertNotNil(AboutPanel.osVersion.range(of: pattern, options: .regularExpression), AboutPanel.osVersion)
        for language in LocalizationTests.languages {
            LocalizationTests.inLanguage(language) {
                XCTAssertTrue(AboutPanel.versionText.contains("\n      \(AboutPanel.osVersion)\n"), language)
            }
        }
    }

    /// バージョン情報の zlib 許可证 与仓库的 LICENSE 相同
    func testAboutLicenseMatchesRepository() throws {
        var license = try String(contentsOf: Self.root.appendingPathComponent("LICENSE"), encoding: .utf8)
        if license.hasPrefix("\u{FEFF}") { license.removeFirst() }
        let norm = { (s: String) in s.replacingOccurrences(of: "\r\n", with: "\n").trimmingCharacters(in: .whitespacesAndNewlines) }
        XCTAssertEqual(norm(AboutPanel.license), norm(license))
    }

    /// App に Migemo の辞書（GPL）を入れていない（project.yml に辞書がない）
    func testMigemoDictionaryNotBundled() throws {
        let project = try String(contentsOf: Self.root.appendingPathComponent("macos/app/project.yml"), encoding: .utf8)
        for line in project.components(separatedBy: .newlines) where line.contains("path:") {
            XCTAssertFalse(line.contains("cmigemo-dict") || line.contains("migemo-dict") || line.contains("SKK-JISYO"), String(line))
        }
        let resources = try XCTUnwrap(Bundle(for: Self.self).resourceURL)
        let names = (FileManager.default.enumerator(atPath: resources.path)?.allObjects as? [String]) ?? []
        XCTAssertFalse(names.contains { $0.contains("migemo-dict") || $0.contains("SKK-JISYO") }, "辞書がテストの bundle に入っている")
    }

    /// ライセンス情報の窓：一覧、選ぶと右に原文、OK で閉じる。文字が切れない・重ならない
    func testLicenseWindow() throws {
        let controller = LicenseWindowController.shared
        controller.show()
        let window = try XCTUnwrap(controller.window)
        XCTAssertEqual(window.title, "ライセンス情報")
        XCTAssertTrue(window.isVisible)
        let table = try XCTUnwrap(controller.table)
        XCTAssertEqual(table.numberOfRows, LicenseComponent.all.count)
        XCTAssertEqual(controller.selectedIndex, 0)
        let text = try XCTUnwrap(controller.textView)
        XCTAssertTrue(text.string.hasPrefix("Sakura Editor\nzlib License"))
        controller.selectedIndex = 2
        XCTAssertTrue(text.string.hasPrefix("bregonig 4.20\nArtistic License"))
        XCTAssertEqual(text.font?.isFixedPitch, true, "許可证は等幅（原文の桁揃え）")
        // 一覧の名前が切れない
        window.contentView?.layoutSubtreeIfNeeded()
        for row in 0..<table.numberOfRows {
            let cell = try XCTUnwrap(table.view(atColumn: 0, row: row, makeIfNecessary: true) as? NSTableCellView)
            cell.layoutSubtreeIfNeeded()
            for case let label as NSTextField in cell.subviews {
                XCTAssertLessThanOrEqual(label.fittingSize.width, label.frame.width + 0.5, "切れている：\(label.stringValue)")
                XCTAssertLessThanOrEqual(label.frame.maxY, cell.bounds.maxY + 0.5, "行からはみ出す：\(label.stringValue)")
            }
        }
        XCTAssertEqual(Self.layoutProblems(try XCTUnwrap(window.contentView)), [])
        // 原文の行が右の欄で折り返さない（全部の項目・全部の行。等幅で 1 行の高さに収まる）
        let layout = try XCTUnwrap(text.layoutManager)
        let container = try XCTUnwrap(text.textContainer)
        XCTAssertGreaterThanOrEqual(LicenseComponent.longestLine, 75)
        for index in 0..<controller.components.count {
            controller.selectedIndex = index
            layout.ensureLayout(for: container)
            let source = text.string as NSString
            var wrapped: [String] = []
            var lineStart = 0
            while lineStart < source.length {
                let range = source.lineRange(for: NSRange(location: lineStart, length: 0))
                let glyphs = layout.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
                var fragments = 0
                layout.enumerateLineFragments(forGlyphRange: glyphs) { _, _, _, _, _ in fragments += 1 }
                let line = source.substring(with: range).trimmingCharacters(in: .newlines)
                // 説明の段落（原文の前）は折り返してよい
                // maxColumns より長い行も折り返してよい
                if fragments > 1 && !text.string.hasPrefix(line) && !controller.components[index].note.contains(line)
                    && line.count <= LicenseWindowController.maxColumns { wrapped.append(line) }
                lineStart = NSMaxRange(range)
            }
            XCTAssertEqual(wrapped, [], "\(controller.components[index].id) の折り返した行")
        }
        XCTAssertFalse(text.string.contains("\t"), "タブは空白に")
        controller.closeWindow(nil)
        XCTAssertNil(controller.window)
    }

    /// バージョン情報の「ライセンス情報…」で開く。ボタンが切れない
    func testAboutPanelOpensLicenses() throws {
        AboutPanel.shared.show()
        let panel = try XCTUnwrap(AboutPanel.shared.window)
        panel.contentView?.layoutSubtreeIfNeeded()
        let buttons = Self.allSubviews(try XCTUnwrap(panel.contentView)).compactMap { $0 as? NSButton }
        let button = try XCTUnwrap(buttons.first { $0.accessibilityIdentifier() == "showLicenses" })
        XCTAssertEqual(button.title, "ライセンス情報…")
        button.performClick(nil)
        XCTAssertTrue(LicenseWindowController.shared.window?.isVisible == true)
        XCTAssertEqual(Self.layoutProblems(try XCTUnwrap(panel.contentView)), [])
        // App 菜单にも
        let appMenu = try XCTUnwrap(MainMenuBuilder.build(installingAppMenus: false).items.first?.submenu)
        let item = try XCTUnwrap(appMenu.items.first { $0.action == #selector(NSApplication.showSakuraLicenses(_:)) })
        XCTAssertEqual(item.title, "ライセンス情報…")
        XCTAssertEqual(appMenu.index(of: item), 1, "について の次")
    }

    /// 3 つの言語で：ボタン・ラベルが切れない、重ならない。截图（$TMPDIR/sakura-dialog-shots/licenses-<语言>.png、about-<语言>.png）
    func testLocalizedShots() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("sakura-dialog-shots")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        for language in ["ja"] + LocalizationTests.languages {
            try LocalizationTests.inLanguage(language) {
                LicenseWindowController.shared.closeWindow(nil)
                AboutPanel.shared.closePanel(nil)
                AboutPanel.shared.show()
                let about = try XCTUnwrap(AboutPanel.shared.window?.contentView)
                XCTAssertEqual(Self.layoutProblems(about), [], language)
                try Self.writePNG(about, directory.appendingPathComponent("about-\(language).png"))
                LicenseWindowController.shared.show()
                LicenseWindowController.shared.selectedIndex = 3
                let licenses = try XCTUnwrap(LicenseWindowController.shared.window?.contentView)
                XCTAssertEqual(Self.layoutProblems(licenses), [], language)
                try Self.writePNG(licenses, directory.appendingPathComponent("licenses-\(language).png"))
            }
        }
        print("截图：\(directory.path)")
        for language in ["ja"] + LocalizationTests.languages {
            XCTAssertTrue(FileManager.default.fileExists(atPath: directory.appendingPathComponent("licenses-\(language).png").path), language)
        }
    }

    // MARK: - 外観の自動検査

    static func allSubviews(_ view: NSView) -> [NSView] {
        view.subviews + view.subviews.flatMap { allSubviews($0) }
    }

    /// ボタン・1 行のラベルの文字が切れていない、ボタン同士・ラベル同士が重ならない、窓からはみ出さない
    static func layoutProblems(_ root: NSView) -> [String] {
        root.layoutSubtreeIfNeeded()
        var problems: [String] = []
        let controls = allSubviews(root).filter { view in
            guard !view.isHiddenOrHasHiddenAncestor, view is NSButton || view is NSTextField else { return false }
            // 控件里面的部件（按钮内部的文字等）不算
            var parent = view.superview
            while let p = parent, p !== root { if p is NSControl { return false }; parent = p.superview }
            return !(view.enclosingScrollView != nil)	// 一覧・テキストの中は別に確かめる
        }
        var frames: [(String, NSRect)] = []
        for control in controls {
            let name: String
            // 見える形（macOS 15 までのボタンの枠は、見えない影の分だけ外に広い）
            let frame = control.superview?.convert(control.alignmentRect(forFrame: control.frame), to: root) ?? control.frame
            if let button = control as? NSButton {
                name = button.title
                if button.fittingSize.width > button.frame.width + PropLayoutTests.buttonSlack { problems.append("ボタンが切れている：\(name)") }
            } else if let label = control as? NSTextField {
                name = label.stringValue
                if !label.stringValue.contains("\n") && label.cell?.wraps == false && label.fittingSize.width > label.frame.width + 0.5 {
                    problems.append("ラベルが切れている：\(name)")
                }
            } else { continue }
            if !root.bounds.insetBy(dx: -0.5, dy: -0.5).contains(frame) { problems.append("窓からはみ出す：\(name) \(frame)") }
            for (other, otherFrame) in frames where frame.insetBy(dx: 0.5, dy: 0.5).intersects(otherFrame) {
                problems.append("重なっている：\(name) / \(other)")
            }
            frames.append((name, frame))
        }
        return problems
    }

    static func writePNG(_ view: NSView, _ url: URL) throws {
        view.layoutSubtreeIfNeeded()
        view.display()
        let rep = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: rep)
        try XCTUnwrap(rep.representation(using: .png, properties: [:])).write(to: url)
    }

    /// 窓の幅が狭い画面（幅 1024 点。CI の Mac など）に収まる：長い行があっても広がり過ぎない
    func testWindowFitsSmallScreen() {
        let width = 16 + LicenseWindowController.listWidth + 12 + LicenseWindowController.textWidth + 16
        XCTAssertGreaterThan(LicenseComponent.longestLine, LicenseWindowController.maxColumns, "更紗黒体の 118 字の行")
        XCTAssertLessThanOrEqual(width, 960, "窓の幅 \(width)")
    }
}
