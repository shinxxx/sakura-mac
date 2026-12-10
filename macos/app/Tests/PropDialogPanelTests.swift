// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import XCTest

/// 第 109 步（代码整理第 3 轮）：PropPage のダイアログの決まった書き方（PropDialogPanel.swift）。
///
/// - パネルを作る、Return・Esc、テストからボタンを押す、親の中央に置く、モーダルを終えて隠す。
/// - Sources に同じ書き方をもう一度書いていない（まとめた形を使う）。
final class PropDialogPanelTests: XCTestCase {
    override func setUpWithError() throws {
        _ = TestCore.home
    }

    private func makePage() throws -> PropPage {
        let definition = try XCTUnwrap(PropDialogs.load("EditSupportDialogs")?.dialog("IDD_INPUT1"))
        return PropPage(definition: definition)
    }

    func testMakePanel() throws {
        let page = try makePage()
        let size = page.view.frame.size
        let panel = page.makePanel(title: "題")
        XCTAssertEqual(panel.title, "題")
        XCTAssertTrue(panel.contentView === page.view)
        XCTAssertFalse(panel.isReleasedWhenClosed)
        XCTAssertEqual(panel.styleMask.intersection([.titled, .closable, .resizable]), [.titled])
        XCTAssertEqual(panel.contentRect(forFrameRect: panel.frame).size, size)

        let page2 = try makePage()
        let panel2 = page2.makePanel(title: "x", styleMask: [.titled, .closable, .resizable], deferred: false)
        XCTAssertEqual(panel2.styleMask.intersection([.titled, .closable, .resizable]), [.titled, .closable, .resizable])
    }

    func testDefaultKeys() throws {
        let page = try makePage()
        page.setDefaultKeys()
        XCTAssertEqual((page.control("IDOK") as? NSButton)?.keyEquivalent, "\r")
        XCTAssertEqual((page.control("IDCANCEL") as? NSButton)?.keyEquivalent, "\u{1b}")
    }

    /// 動作のつながったボタンは本当に押す（onButton に届く）。ボタンがなければ otherwise に渡す
    func testPress() throws {
        let page = try makePage()
        var clicked: [String] = []
        var fallback: [String] = []
        page.onButton = { clicked.append($0) }
        page.press("IDOK") { fallback.append($0) }
        XCTAssertEqual(clicked, ["IDOK"])
        XCTAssertEqual(fallback, [])
        page.press("IDC_NO_SUCH_BUTTON") { fallback.append($0) }
        XCTAssertEqual(clicked, ["IDOK"])
        XCTAssertEqual(fallback, ["IDC_NO_SUCH_BUTTON"])
    }

    func testCenterOnParent() throws {
        let parent = NSWindow(contentRect: NSRect(x: 200, y: 150, width: 600, height: 400), styleMask: [.titled],
                              backing: .buffered, defer: true)
        parent.isReleasedWhenClosed = false
        let panel = try makePage().makePanel(title: "x")
        panel.center(on: parent)
        XCTAssertEqual(panel.frame.midX, parent.frame.midX, accuracy: 0.5)
        XCTAssertEqual(panel.frame.midY, parent.frame.midY, accuracy: 0.5)
    }

    /// モーダルでないときは隠すだけ（ほかの窓口のモーダルは止めない）
    func testEndModalAndHide() throws {
        let panel = try makePage().makePanel(title: "x")
        panel.orderFront(nil)
        XCTAssertTrue(panel.isVisible)
        panel.endModalAndHide()
        XCTAssertFalse(panel.isVisible)
    }

    /// Sources に同じ書き方をもう一度書いていない
    func testBoilerplateIsNotRepeated() throws {
        let directory = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources")
        let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "swift" && $0.lastPathComponent != "PropDialogPanel.swift" }
        XCTAssertGreaterThan(files.count, 50)
        // 改行と空白をならしてから探す
        let patterns: [(String, String)] = [
            ("\\(page\\.control\\(\"IDOK\"\\) as\\? NSButton\\)\\?\\.keyEquivalent = \"\\\\r\" \\(page\\.control\\(\"IDCANCEL\"\\) as\\? NSButton\\)\\?\\.keyEquivalent",
             "page.setDefaultKeys()"),
            ("(?<!else )if NSApp\\.modalWindow === window \\{ NSApp\\.stopModal\\(\\) \\} window\\.orderOut\\(nil\\)", "window.endModalAndHide()"),
            ("button\\.performClick\\(nil\\) \\} else \\{ buttonClicked\\(id\\) \\}", "page.press(id, otherwise:)"),
            ("parent\\.frame\\.midY - \\w+\\.frame\\.height / 2\\)\\) \\} else \\{ [\\w.]+\\.center\\(\\) \\}", "center(on:)"),
            ("frame\\.midY - [\\w.]+\\.frame\\.height / 2\\)\\) \\} else \\{ [\\w.]+\\.center\\(\\) \\}", "center(on:)"),
        ]
        for file in files {
            let text = try String(contentsOf: file, encoding: .utf8)
                .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            for (pattern, instead) in patterns {
                XCTAssertNil(text.range(of: pattern, options: .regularExpression),
                             "\(file.lastPathComponent)：\(instead) を使う")
            }
        }
    }
}
