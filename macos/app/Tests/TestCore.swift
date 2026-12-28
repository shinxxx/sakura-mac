// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import EditorBridge
import Foundation
import XCTest

/// 测试用的核心库：一个进程里只启动一次（与 App 相同），全部测试结束时结束。
/// 设置文件写在临时目录，不碰运行者自己的 sakura.ini，也不写出设置。
///
/// 注：不用 `static let x = { ... }()` 的写法：Swift 6.3 编译多个测试文件时会在这里崩溃（IRGen）。
enum TestCore {
    private static var startedHome: URL?

    /// 第一次访问时启动核心库，返回测试用的 HOME
    static var home: URL {
        if let home = startedHome { return home }
        let home = FileManager.default.temporaryDirectory
            .appendingPathComponent("sakura-mac-tests-\(ProcessInfo.processInfo.processIdentifier)")
        try? FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        setenv("HOME", home.path, 1)
        precondition(EditorCore.startup(), "核心库启动失败")
        // 与 App 相同：文字宽度用 Core Text 测（第 27 步）
        EditorCore.useCoreTextMeasurement()
        // 核心库のメッセージ（第 58 步）：テストが messageHandler を置いているときだけ App と同じく渡す。
        // 置いていないときは runModal でテストが止まらないよう、標準エラー出力に書いて既定の答えを返す
        EditorCore.setMessageBoxHandler { text, caption, type in
            EditorTextView.receiveCoreMessage(text, caption: caption, type: type) { text, caption, type in
                if EditorTextView.messageHandler != nil {
                    return EditorTextView.showCoreMessage(text, caption: caption, type: type)
                }
                FileHandle.standardError.write(Data("[\(caption)] \(text)\n".utf8))
                return EditorTextView.defaultCoreMessageAnswer(type)
            }
        }
        // 第 66 步：App と同じく同梱の更紗黒体を登録する（AppDelegate）。登録しないと既定の字体が Osaka-Mono・Menlo になり、
        // 一つのクラスだけ走らせたとき（CI の Step64DumpTests）に半角の幅が 8 になって Windows 版の 7 と違った
        _ = BundledFonts.register()
        EditorTextView.resetFont()	// 默认字体（第 28 步起字体可以改，测试用默认的）
        // 编码与上次不同时不出对话框（第 31 步。runModal 会让测试停住）：用这次的编码
        SakuraDocument.askUsePreviousEncoding = { _, _, _ in false }
        // 第 70 步：ウィンドウサイズ継承はテストの間止める（Step70Tests で個別に確かめる）
        WindowSizeMemory.isEnabled = false
        XCTestObservationCenter.shared.addTestObserver(TestCoreObserver())
        startedHome = home
        return home
    }
}

extension XCTestCase {
    /// メインスレッドに頼んだこと（DispatchQueue.main.async）が全部終わるまで待つ。
    /// 決まった時間だけ待つと、機械が忙しいとき、順番が回ってこないことがある
    func waitForMainQueue() {
        let done = expectation(description: "メインスレッドの順番")
        DispatchQueue.main.async { done.fulfill() }
        wait(for: [done], timeout: 10)
    }
}

/// 全部测试结束时，和 App 一样只做结束的准备，不收拾核心库的共通设置：
/// 之后测试进程还会转一会儿 run loop，这时没做完的事用到已经收拾掉的共通设置，进程就会异常结束（留下崩溃报告）
final class TestCoreObserver: NSObject, XCTestObservation {
    func testBundleDidFinish(_ testBundle: Bundle) {
        EditorCore.prepareForExit(savingSettings: false)
        try? FileManager.default.removeItem(at: TestCore.home)
    }
}
