// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge
import XCTest

/// macOS の窓口の復元で、まとめて隠れているタブのファイルも戻る（第 9 次全面测试 C49。TabGroups.swift の HiddenTabs）
final class HiddenTabsTests: FullRetest9TestCase {
    func testHiddenTabsAreRestored() throws {
        try XCTSkipUnless(NSDocumentController.shared is SakuraDocumentController, "先にふつうの NSDocumentController が作られている")
        useTabs()
        let tabs = try openTabs(["r1", "r2", "r3", "r4"])
        let (_, _) = try untitled("名前のない文書")	// ファイルではないタブは対象外
        bringToFront(tabs[2])
        func title(_ c: EditorWindowController) -> String { (c.document as? NSDocument)?.fileURL?.lastPathComponent ?? "-" }
        func order() -> [String] { TabGroup.controllers(TabGroup.model.allByTabOrder).map(title) }
        XCTAssertEqual(order(), ["r1.txt", "r2.txt", "r3.txt", "r4.txt", "-"])
        let archiver = NSKeyedArchiver(requiringSecureCoding: true)
        HiddenTabs.encode(with: archiver)
        archiver.finishEncoding()
        // App を終えて、macOS が見えていた窓口（r3）だけを戻した
        for document in documents where document !== tabs[2].document { close(document) }
        XCTAssertEqual(order(), ["r3.txt"])
        let gone = workDir.appendingPathComponent("r2.txt")
        try FileManager.default.removeItem(at: gone)	// なくなったファイルは飛ばす
        let unarchiver = try NSKeyedUnarchiver(forReadingFrom: archiver.encodedData)
        HiddenTabs.restore(from: unarchiver)
        let done = waitUntil(5) { order().count == 3 }
        spin(0.1)
        for case let document as SakuraDocument in NSDocumentController.shared.documents where !documents.contains(where: { $0 === document }) { documents.append(document) }
        XCTAssertTrue(done, "\(order())")
        XCTAssertEqual(order(), ["r1.txt", "r3.txt", "r4.txt"], "タブの順も同じ")
        XCTAssertEqual(visible(documents.compactMap(\.editorWindowController)).count, 1)
        XCTAssertEqual(tabs[2].window?.isVisible, true, "見ていたタブが手前のまま")
        XCTAssertEqual(messages, [])
    }
}
