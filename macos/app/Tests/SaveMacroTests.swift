// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge
import XCTest

/// 1.0.2（卡死测试）：自動実行マクロ（保存前・開いた後）の中で、また保存する・閉じる。今は調べるだけ（結果は PROBE の行）
final class SaveMacroTests: FullRetest9TestCase {
    override class func setUp() {
        super.setUp()
        _ = NSApplication.shared
        _ = SakuraDocumentController()	// 最初に作ったものが共用になる
    }

    /// メインキュー（DispatchQueue.main）の処理の中か
    private var insideMainQueue: Bool { Thread.callStackSymbols.contains { $0.contains("_dispatch_main_queue") } }

    private func press(_ sheet: NSWindow, ok: Bool) {
        if let panel = sheet as? NSSavePanel {
            if ok { panel.sheetParent?.endSheet(panel, returnCode: .OK) } else { panel.cancel(nil) }
            return
        }
        func buttons(_ view: NSView) -> [NSButton] { view.subviews.flatMap { ($0 as? NSButton).map { [$0] } ?? buttons($0) } }
        let all = sheet.contentView.map(buttons) ?? []
        (all.first { $0.keyEquivalent == (ok ? "\r" : "\u{1b}") } ?? all.first { !$0.title.isEmpty })?.performClick(nil)
    }

    private final class Reply: NSObject {
        var answer: String?
        @objc func closed(_ document: NSDocument, shouldClose: Bool, contextInfo: UnsafeMutableRawPointer?) { answer = "shouldClose=\(shouldClose)" }
        @objc func saved(_ document: NSDocument, didSave: Bool, contextInfo: UnsafeMutableRawPointer?) { answer = "didSave=\(didSave)" }
        @objc func presented(_ recovered: Bool, contextInfo: UnsafeMutableRawPointer?) { answer = "presented=\(recovered)" }
    }

    /// PROBE2：入れ子の実行ループの中で、シートの答えが来るか。メインキューの処理の中と外、押す所もメインキューの中と外
    func test50_answersInsideAMainQueueBlock() throws {
        for kind in ["panel-cancel", "panel-ok", "alert", "error", "close-untitled", "close-titled"] {
            for waitQueued in [false, true] {
                for pressQueued in [false, true] {
                    let titled = kind == "close-titled" || kind == "error" || kind == "alert"
                    let (document, view) = titled ? try open("t\(UUID().uuidString.prefix(4)).txt", "a\n") : try untitled()
                    type(view, "x")
                    let window = try XCTUnwrap(view.window), reply = Reply(), target = workDir.appendingPathComponent("p\(UUID().uuidString.prefix(4)).txt")
                    if kind == "panel-ok" { document.saveAsDefaults = (path: target.path, charset: Int(document.editor.encoding), eol: 0) }
                    var done = false, inside = false, seen = false
                    let body = {
                        inside = self.insideMainQueue
                        switch kind {
                        case "panel-cancel", "panel-ok":
                            document.runModalSavePanel(for: .saveAsOperation, delegate: reply, didSave: #selector(Reply.saved(_:didSave:contextInfo:)), contextInfo: nil)
                        case "alert":
                            let alert = NSAlert()
                            alert.messageText = "probe"
                            alert.beginSheetModal(for: window) { reply.answer = "alert=\($0.rawValue)" }
                        case "error":
                            document.presentError(CocoaError(.fileWriteNoPermission), modalFor: window, delegate: reply, didPresent: #selector(Reply.presented(_:contextInfo:)), contextInfo: nil)
                        default:
                            document.canClose(withDelegate: reply, shouldClose: #selector(Reply.closed(_:shouldClose:contextInfo:)), contextInfo: nil)
                        }
                        let end = Date().addingTimeInterval(5)
                        while reply.answer == nil && Date() < end {
                            if let event = NSApp.nextEvent(matching: .any, until: Date().addingTimeInterval(0.05), inMode: .default, dequeue: true) { NSApp.sendEvent(event) }
                        }
                        done = true
                    }
                    let timer = Timer(timeInterval: 0.1, repeats: true) { timer in
                        guard let sheet = window.attachedSheet else { return }
                        seen = true
                        timer.invalidate()
                        // シートが出てから少し後に押す
                        if pressQueued {
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self.press(sheet, ok: kind == "panel-ok" || kind == "alert" || kind == "error") }
                        } else {
                            RunLoop.main.add(Timer(timeInterval: 0.5, repeats: false) { _ in self.press(sheet, ok: kind == "panel-ok" || kind == "alert" || kind == "error") }, forMode: .common)
                        }
                    }
                    RunLoop.main.add(timer, forMode: .common)
                    if waitQueued { DispatchQueue.main.async(execute: body) } else { RunLoop.main.perform(body) }
                    waitUntil(12) { done }
                    timer.invalidate()
                    let during = reply.answer ?? "答えなし"
                    waitUntil(3) { reply.answer != nil }
                    print("PROBE2 \(kind) waitQueued=\(waitQueued) pressQueued=\(pressQueued) ⇒ inside=\(inside) sheet=\(seen) during=\(during) after=\(reply.answer ?? "答えなし")")
                    fflush(stdout)
                    close(document)
                }
            }
        }
    }

    /// PROBE3：ファイルを開く（NSDocumentController）・⌘N のとき、開いた後の自動実行マクロはメインキューの中で動くか。その中の FileSaveAsDialog は戻るか
    func test51_openedMacroContext() throws {
        useTabs()
        let macro = workDir.appendingPathComponent("macro.js")
        try "InsText('m');FileSaveAsDialog();InsText('z');".write(to: macro, atomically: true, encoding: .utf8)
        set(["Name[009]": "", "File[009]": macro.path, "ReloadWhenExecute[009]": "1", "nMacroOnSave": "-1", "nMacroOnOpened": "9", "nMacroOnTypeChanged": "-1"], section: "Macro")
        for kind in ["open", "new"] {
            let url = try write("opened-\(kind).txt", "a\n")
            var inside: Bool?, panels = 0, last: NSWindow?, document: SakuraDocument?
            let began = Date()
            let watch = Timer(timeInterval: 0.1, repeats: true) { _ in
                for case let found as SakuraDocument in NSDocumentController.shared.documents {
                    guard let sheet = found.editorWindowController?.window?.attachedSheet, sheet !== last else { continue }
                    last = sheet
                    document = found
                    panels += 1
                    if inside == nil { inside = self.insideMainQueue }
                    RunLoop.main.add(Timer(timeInterval: 1, repeats: false) { _ in self.press(sheet, ok: false) }, forMode: .common)
                }
                if Date().timeIntervalSince(began) > 20 {
                    print("PROBE3 \(kind) ⇒ STUCK inside=\(String(describing: inside)) panels=\(panels)")
                    fflush(stdout)
                    exit(9)
                }
            }
            RunLoop.main.add(watch, forMode: .common)
            var opened = false
            if kind == "open" {
                NSDocumentController.shared.openDocument(withContentsOf: url, display: true) { _, _, _ in opened = true }
            } else {
                NSDocumentController.shared.newDocument(nil)
                opened = true
            }
            waitUntil(8) { opened && panels > 0 && last?.sheetParent == nil }
            spin(1)
            watch.invalidate()
            print("PROBE3 \(kind) ⇒ \(String(format: "%.1f", Date().timeIntervalSince(began))) s, inside=\(String(describing: inside)), panels=\(panels), text=\(document?.editor.text.replacingOccurrences(of: "\r", with: "").replacingOccurrences(of: "\n", with: "⏎") ?? "なし")")
            fflush(stdout)
            for case let found as SakuraDocument in NSDocumentController.shared.documents { close(found) }
        }
    }
}
