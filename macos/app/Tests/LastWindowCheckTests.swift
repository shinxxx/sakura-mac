// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge
import XCTest

/// 最后一个窗口关掉时 App 退出，打开文件的途中不退出（1.0.2，LastWindowCheck.swift）。
/// 真的启动 App 的确认在 UITests/LastWindowUITests.swift
final class LastWindowCheckTests: XCTestCase {
    private var terminated = 0
    private var windows = false
    private var documents = false
    private var busy = false
    private let savedTerminate = LastWindowCheck.terminate
    private let savedHasWindows = LastWindowCheck.hasWindows
    private let savedHasDocuments = LastWindowCheck.hasDocuments
    private let savedIsBusy = LastWindowCheck.isBusy

    override func setUpWithError() throws {
        _ = TestCore.home
        _ = NSApplication.shared
        // 别的测试里开始的打开（测试的进程里 openDocument 做不到最后）留着的话先等它做完
        drain()
        try XCTSkipIf(LastWindowCheck.openingCount != 0, "别的测试的打开还没有结束")
        LastWindowCheck.terminate = { [unowned self] in terminated += 1 }
        LastWindowCheck.hasWindows = { [unowned self] in windows }
        LastWindowCheck.hasDocuments = { [unowned self] in documents }
        LastWindowCheck.isBusy = { [unowned self] in busy }
    }

    override func tearDown() {
        while LastWindowCheck.openingCount > 0 { LastWindowCheck.endOpening() }
        drain()
        // 回答过「不退出」的记号不留给别的测试
        (documents, windows, busy) = (false, true, false)
        LastWindowCheck.documentRemoved()
        drain()
        LastWindowCheck.terminate = savedTerminate
        LastWindowCheck.hasWindows = savedHasWindows
        LastWindowCheck.hasDocuments = savedHasDocuments
        LastWindowCheck.isBusy = savedIsBusy
    }

    private func drain() {
        var done = false
        DispatchQueue.main.async { DispatchQueue.main.async { done = true } }
        let limit = Date().addingTimeInterval(5)
        while !done, Date() < limit { RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.01)) }
        XCTAssertTrue(done)
    }

    func testTerminatesWhenLastWindowIsClosedAsBefore() {
        XCTAssertTrue(LastWindowCheck.shouldTerminate(), "平时关掉最后一个窗口：退出")
        busy = true
        XCTAssertFalse(LastWindowCheck.shouldTerminate(), "设置的导入途中等：不退出")
        drain()
        XCTAssertEqual(terminated, 0)
    }

    /// 标签页成组时关掉一个：别的标签页的窗口隐藏着，看得见的窗口一瞬间没有了，也不退出
    func testDoesNotTerminateWhileDocumentsRemain() {
        documents = true
        windows = true
        XCTAssertFalse(LastWindowCheck.shouldTerminate(), "还有别的标签页")
        LastWindowCheck.documentRemoved()
        drain()
        XCTAssertEqual(terminated, 0)
        // 之后关掉最后一个
        documents = false
        windows = false
        XCTAssertTrue(LastWindowCheck.shouldTerminate())
    }

    /// 来问的时候最后的文档还没从列表里去掉：去掉以后退出（不会留下没有窗口的 App）
    func testTerminatesOnceTheClosingDocumentIsGone() {
        documents = true
        XCTAssertFalse(LastWindowCheck.shouldTerminate())
        drain()
        XCTAssertEqual(terminated, 0, "还在列表里")
        documents = false
        LastWindowCheck.documentRemoved()
        drain()
        XCTAssertEqual(terminated, 1)
        LastWindowCheck.documentRemoved()
        drain()
        XCTAssertEqual(terminated, 1, "没有再问过：什么也不做")
    }

    /// 文档去掉以后马上又开始打开别的文件，打开失败了：那时再判断
    func testFailedOpenAfterClosingLastDocumentTerminates() {
        documents = true
        XCTAssertFalse(LastWindowCheck.shouldTerminate())
        documents = false
        LastWindowCheck.documentRemoved()
        LastWindowCheck.beginOpening()
        drain()
        XCTAssertEqual(terminated, 0, "正在打开")
        LastWindowCheck.endOpening()
        drain()
        XCTAssertEqual(terminated, 1)
    }

    /// 真的文档从 SakuraDocumentController 去掉时会再判断
    func testRemovingDocumentTriggersTheCheck() {
        let controller = SakuraDocumentController()
        let document = SakuraDocument()
        controller.addDocument(document)
        documents = true
        XCTAssertFalse(LastWindowCheck.shouldTerminate())
        documents = false
        controller.removeDocument(document)
        drain()
        XCTAssertEqual(terminated, 1)
    }

    func testDoesNotTerminateWhileOpening() {
        LastWindowCheck.beginOpening()
        XCTAssertFalse(LastWindowCheck.shouldTerminate(), "打开的途中不退出")
        windows = true
        LastWindowCheck.endOpening()
        drain()
        XCTAssertEqual(terminated, 0, "窗口出来了")
        windows = false
        XCTAssertTrue(LastWindowCheck.shouldTerminate(), "之后关掉最后一个窗口：退出")
    }

    /// 途中问过、打开没有成功、没有窗口：结束时退出（AppKit 不会再问）
    func testTerminatesAfterFailedOpenWithoutWindows() {
        LastWindowCheck.beginOpening()
        LastWindowCheck.beginOpening()
        XCTAssertFalse(LastWindowCheck.shouldTerminate())
        LastWindowCheck.endOpening()
        drain()
        XCTAssertEqual(terminated, 0, "还有一个在打开")
        LastWindowCheck.endOpening()
        drain()
        XCTAssertEqual(terminated, 1)
        LastWindowCheck.beginOpening()
        LastWindowCheck.endOpening()
        drain()
        XCTAssertEqual(terminated, 1, "没有问过：什么也不做")
    }

    /// 结束以后马上又开始打开别的文件：等那个结束再判断
    func testNextOpeningTakesOverThePendingCheck() {
        LastWindowCheck.beginOpening()
        XCTAssertFalse(LastWindowCheck.shouldTerminate())
        LastWindowCheck.endOpening()
        LastWindowCheck.beginOpening()
        drain()
        XCTAssertEqual(terminated, 0)
        LastWindowCheck.endOpening()
        drain()
        XCTAssertEqual(terminated, 1)
    }

    func testBusyAfterFailedOpenDoesNotTerminate() {
        LastWindowCheck.beginOpening()
        XCTAssertFalse(LastWindowCheck.shouldTerminate())
        busy = true
        LastWindowCheck.endOpening()
        drain()
        XCTAssertEqual(terminated, 0)
    }

    /// SakuraDocumentController.openDocument：completionHandler 做完为止算打开的途中。中途就返回的（正在读的同一个文件）也还回去
    func testOpenDocumentCountsUntilCompletionHandlerReturns() {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("last-window-\(UUID().uuidString).txt")
        LongOperationProgress.loadingPaths.insert(SakuraDocument.encodingKey(url))
        defer { LongOperationProgress.loadingPaths.remove(SakuraDocument.encodingKey(url)) }
        var called = false
        SakuraDocumentController().openDocument(withContentsOf: url, display: false) { document, _, error in
            called = true
            XCTAssertNil(document)
            XCTAssertNotNil(error)
            XCTAssertEqual(LastWindowCheck.openingCount, 1, "completionHandler 的途中也算")
        }
        XCTAssertTrue(called)
        XCTAssertEqual(LastWindowCheck.openingCount, 0)
    }
}
