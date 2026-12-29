// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge
import XCTest

/// macOS の窓口の復元で、まとめて隠れているタブのファイルも戻る（第 9 次全面测试 C49。TabGroups.swift の HiddenTabs）
final class HiddenTabsTests: FullRetest9TestCase {
    override func setUpWithError() throws {
        try super.setUpWithError()
        try XCTSkipUnless(NSDocumentController.shared is SakuraDocumentController, "先にふつうの NSDocumentController が作られている")
    }
    private func title(_ c: EditorWindowController) -> String { (c.document as? NSDocument)?.fileURL?.lastPathComponent ?? "-" }
    private func order() -> [String] { TabGroup.controllers(TabGroup.model.allByTabOrder).map(title) }

    /// App を終えて（見えていた窓口 shown だけが残る）、macOS がその窓口を戻したところまで。prepare の後で HiddenTabs が残りを開く
    private func restart(showing shown: EditorWindowController, expecting count: Int, prepare: () throws -> Void = {}) throws -> Bool {
        let archiver = NSKeyedArchiver(requiringSecureCoding: true)
        HiddenTabs.encode(with: archiver)
        archiver.finishEncoding()
        for document in documents where document !== shown.document { close(document) }
        XCTAssertEqual(order(), [title(shown)])
        try prepare()
        HiddenTabs.restore(from: try NSKeyedUnarchiver(forReadingFrom: archiver.encodedData))
        let done = waitUntil(5) { order().count == count }
        spin(0.1)
        for case let document as SakuraDocument in NSDocumentController.shared.documents where !documents.contains(where: { $0 === document }) { documents.append(document) }
        return done
    }

    func testHiddenTabsAreRestored() throws {
        useTabs()
        let tabs = try openTabs(["r1", "r2", "r3", "r4"])
        let (_, _) = try untitled("名前のない文書")	// ファイルではないタブは対象外
        bringToFront(tabs[2])
        XCTAssertEqual(order(), ["r1.txt", "r2.txt", "r3.txt", "r4.txt", "-"])
        let done = try restart(showing: tabs[2], expecting: 3) {
            try FileManager.default.removeItem(at: workDir.appendingPathComponent("r2.txt"))	// なくなったファイルは飛ばす
        }
        XCTAssertTrue(done, "\(order())")
        XCTAssertEqual(order(), ["r1.txt", "r3.txt", "r4.txt"], "タブの順も同じ")
        XCTAssertEqual(visible(documents.compactMap(\.editorWindowController)).count, 1)
        XCTAssertEqual(tabs[2].window?.isVisible, true, "見ていたタブが手前のまま")
        XCTAssertEqual(messages, [])
    }

    /// Dock にしまったタブは macOS が戻すので、一覧にも、見えているタブより左の数にも入れない（数だけに入れると、戻した後の順が変わる）
    func testMiniaturizedTabsAreNotCounted() throws {
        defer { WindowStub.reset() }
        useTabs()
        let tabs = try openTabs(["m1", "m2", "m3", "m4"])
        bringToFront(tabs[2])
        XCTAssertEqual(TabGroup.hiddenFilePaths.map { ($0 as NSString).lastPathComponent }, ["m1.txt", "m2.txt", "m4.txt"])
        XCTAssertEqual(TabGroup.hiddenFilesBeforeFront, 2)
        WindowStub.miniaturized = [try XCTUnwrap(tabs[0].window)]
        XCTAssertEqual(TabGroup.hiddenFilePaths.map { ($0 as NSString).lastPathComponent }, ["m2.txt", "m4.txt"])
        XCTAssertEqual(TabGroup.hiddenFilesBeforeFront, 1)
        WindowStub.miniaturized = [try XCTUnwrap(tabs[0].window), try XCTUnwrap(tabs[1].window)]
        XCTAssertEqual(TabGroup.hiddenFilePaths.map { ($0 as NSString).lastPathComponent }, ["m4.txt"])
        XCTAssertEqual(TabGroup.hiddenFilesBeforeFront, 0)
    }

    /// 再ログインのときは App が後ろにいて、戻した窓口に windowBecameKey が来ない（グループの位置をまだ覚えていない）：
    /// 見ていた窓口の位置・大きさは変わらず、開き直したタブも同じ所に出る（初めの位置に飛ばない）
    func testRestoredWindowKeepsItsPlace() throws {
        useTabs()
        let tabs = try openTabs(["p1", "p2", "p3"]), shown = try XCTUnwrap(tabs[1].window), place = NSRect(x: 173, y: 219, width: 611, height: 433)
        bringToFront(tabs[1])
        let done = try restart(showing: tabs[1], expecting: 3) {
            shown.setFrame(place, display: false)
            TabGroup.frames = [:]
        }
        XCTAssertTrue(done, "\(order())")
        XCTAssertEqual(shown.frame, place, "見ていた窓口")
        XCTAssertEqual(visible(documents.compactMap(\.editorWindowController)), [shown.title])
        for controller in documents.compactMap(\.editorWindowController) {
            bringToFront(controller)
            XCTAssertEqual(controller.window?.frame, place, title(controller))
        }
    }
}
