// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import XCTest

/// 界面测试用剪贴板给 App 下命令（UITesting.swift）：命令不会被漏掉。
///
/// 2026-12-13 GitHub CI 上 testTabGroups 的 status 5 秒没有应答。原因：App 写完应答以后又把「现在的 changeCount」记成看过的，
/// 写应答和记下之间测试那边写了下一个命令（连着问 status 的 waitFor）的话，这个命令就被当成看过的，再也不应答。
final class UITestingPasteboardTests: XCTestCase {
    override func tearDown() {
        TestCommandBoard.afterReply = nil
    }

    func testCommandWrittenRightAfterReplyIsNotLost() {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        func write(_ command: String) {
            board.clearContents()
            board.setString(command, forType: .string)
        }
        func text() -> String { board.string(forType: .string) ?? "" }
        var seen = board.changeCount
        var handled: [String] = []
        // App 的 0.1 秒一次的处理（UITesting.swift 的三个都是这个形状）
        func poll() {
            guard let command = TestCommandBoard.nextCommand(board, seen: &seen) else { return }
            handled.append(command)
            TestCommandBoard.reply(board, "DONE " + command)
        }

        // 没有命令时什么也不做
        poll()
        XCTAssertEqual(handled, [])
        // 平常的一问一答
        write("status")
        poll()
        XCTAssertEqual(text(), "DONE status")
        // 自己的应答不当成命令：再轮到时什么也不变
        let count = board.changeCount
        poll()
        poll()
        XCTAssertEqual(board.changeCount, count)
        XCTAssertEqual(handled, ["status"])

        // App 刚写完应答，测试那边马上写了下一个命令（在 App 的这一次处理结束之前）
        var raced = 0
        TestCommandBoard.afterReply = {
            raced += 1
            if raced == 1 { write("second") }
        }
        write("first")
        poll()
        XCTAssertEqual(text(), "second", "下一个命令已经写上去了")
        poll()
        XCTAssertEqual(text(), "DONE second", "紧跟着写的命令也有应答")
        XCTAssertEqual(handled, ["status", "first", "second"])
        poll()
        XCTAssertEqual(handled.count, 3)

        // 测试那边先清空再写的中间轮到了：清空的那一次没有命令，写上以后照常应答
        TestCommandBoard.afterReply = nil
        board.clearContents()
        poll()
        board.setString("third", forType: .string)
        poll()
        XCTAssertEqual(text(), "DONE third")
    }
}
