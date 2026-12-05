// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge
import XCTest

/// 第 69 步（再一次全面对照）：Mac 版の命令の後の状態・状態ごとのメニュー・編集画面を Windows 版
/// （macos/tools/compare69/windows-dump69.ps1）と同じ形で書き出す。比べるのは macos/tools/compare69/compare69.py。
/// ここは書き出すだけで、差があっても失敗にしない（差異表に書く）。
/// 環境変数 SAKURA_STEP69_DUMP があるときだけ動く（xcodebuild では TEST_RUNNER_SAKURA_STEP69_DUMP=1）。出力先は SAKURA_STEP64_OUT。
///   commands.txt・shots/ : compare69-commands.txt の命令を実行した後の窓口・対話框・バー・クリップボード
///   menus/<状態>.txt     : compare69-menustates.txt の状態のメインメニュー
///   display/<名前>.png   : compare69-display.txt の文書・設定の編集画面
final class Step69DumpTests: XCTestCase {
    private var outDir: URL { Step64DumpTests.outDir }
    private var documents: [SakuraDocument] = []
    private var work: URL!
    private var samples: URL!

    override func setUpWithError() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["SAKURA_STEP69_DUMP"] != nil, "第 69 步の書き出し（SAKURA_STEP69_DUMP）")
        _ = TestCore.home
        _ = NSApplication.shared
        OutlineWindowController.hidesOnDeactivate = false
        samples = try XCTUnwrap(Bundle(for: Self.self).resourceURL?.appendingPathComponent("MacroSamples"))
        work = TestCore.home.appendingPathComponent("step69")
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        // windows-dump69.ps1 と同じ文書
        try "// sample\r\n#include <stdio.h>\r\nint main(void)\r\n{\r\n\tprintf(\"hello\\n\");\r\n\treturn 0;\r\n}\r\n"
            .write(to: work.appendingPathComponent("sample.cpp"), atomically: true, encoding: .utf8)
        try "// sample header\r\nint main(void);\r\n".write(to: work.appendingPathComponent("sample.h"), atomically: true, encoding: .utf8)
        try "file a\r\nline 2\r\n".write(to: work.appendingPathComponent("a.txt"), atomically: true, encoding: .utf8)
        try "file b\r\nline 2\r\n".write(to: work.appendingPathComponent("b.txt"), atomically: true, encoding: .utf8)
        print("第 69 步の書き出し：\(outDir.path)")
    }

    override func tearDown() {
        closeAll()
    }

    private func closeAll() {
        for window in NSApp.windows {
            if let sheet = window.attachedSheet { window.endSheet(sheet) }
        }
        for document in NSDocumentController.shared.documents.compactMap({ $0 as? SakuraDocument }) {
            document.updateChangeCount(.changeCleared)
            document.close()
        }
        documents = []
        for window in NSApp.windows where window.isVisible || window.isMiniaturized {
            if window.isMiniaturized { window.deminiaturize(nil) }
            window.orderOut(nil)
        }
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
    }

    private func write(_ lines: [String], _ url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try (lines.joined(separator: "\n") + "\n").write(to: url, atomically: true, encoding: .utf8)
    }

    /// 文書を開く（nil は無題）。最後に開いたものの編集画面を返す
    @discardableResult
    private func open(_ urls: [URL?]) throws -> EditorTextView {
        var last: EditorTextView?
        for url in urls {
            let document = try url.map { try SakuraDocument(contentsOf: $0, ofType: "public.plain-text") } ?? SakuraDocument()
            NSDocumentController.shared.addDocument(document)
            document.makeWindowControllers()
            documents.append(document)
            document.showWindows()
            let view = try XCTUnwrap(document.editorWindowController?.textView)
            view.window?.makeKeyAndOrderFront(nil)
            view.window?.makeFirstResponder(view)
            RunLoop.main.run(until: Date().addingTimeInterval(0.3))
            last = view
        }
        return try XCTUnwrap(last)
    }

    // MARK: - 命令の後の状態

    /// 実行の後にもう一度実行して元に戻す命令（設定が残るもの）。値は戻す命令
    static let restore: [String: Int] = [
        "F_SHOWTOOLBAR": 31100, "F_SHOWFUNCKEY": 31101, "F_SHOWSTATUSBAR": 31102, "F_SHOWTAB": 31103, "F_SHOWMINIMAP": 31104,
        "F_SETFONTSIZEUP": 31123, "F_SETFONTSIZEDOWN": 31122, "F_BIND_WINDOW": 31333, "F_TOGGLE_KEY_SEARCH": 31431, "F_RECKEYMACRO": 31250,
    ]
    static let shotSet: Set<String> = [
        "F_SHOWTOOLBAR", "F_SHOWFUNCKEY", "F_SHOWSTATUSBAR", "F_SHOWTAB", "F_SHOWMINIMAP", "F_SETFONTSIZEUP", "F_SETFONTSIZEDOWN",
        "F_TMPWRAPNOWRAP", "F_TMPWRAPWINDOW", "F_TMPWRAPSETTING", "F_SPLIT_V", "F_SPLIT_H", "F_SPLIT_VH", "F_SEARCH_BOX", "F_ISEARCH_NEXT",
        "F_OUTLINE_TOGGLE", "F_WIN_OUTPUT", "F_BIND_WINDOW", "F_HOKAN", "F_VIEWMODE", "F_RECKEYMACRO", "F_AUTOSCROLL", "F_TOGGLE_KEY_SEARCH",
        "F_MENU_ALLFUNC", "F_TAB_MOVELEFT", "F_TAB_SEPARATE",
    ]

    func testCommands() throws {
        let rows = try String(contentsOf: samples.appendingPathComponent("compare69-commands.txt"), encoding: .utf8)
            .components(separatedBy: "\n").filter { !$0.hasPrefix("#") && !$0.isEmpty }
        let shots = outDir.appendingPathComponent("shots")
        try FileManager.default.createDirectory(at: shots, withIntermediateDirectories: true)
        var lines: [String] = []
        // コマンド一覧の弹出菜单は出さずに記録する（上の menuObserver が働かないときにも止まらないように）
        var allFunctionsItems: Int?
        let savedPopUp = EditorTextView.popUpAllFunctions
        EditorTextView.popUpAllFunctions = { menu, _, _ in allFunctionsItems = menu.numberOfItems }
        defer { EditorTextView.popUpAllFunctions = savedPopUp }
        for row in rows {
            let f = row.components(separatedBy: " ")
            let name = f[0], code = Int(f[1]) ?? 0
            lines.append("== \(name)")
            // 途中で止まっても残るように 1 命令ずつ書く
            try write(lines, outDir.appendingPathComponent("commands.txt"))
            // 印刷（F_PRINT）は CI の Mac にプリンターがなく、印刷パネルを閉じたあと止まる（第 69 步 CI）
            if code == 30150 {
                lines.append("skipped (no printer on CI)")
                continue
            }
            closeAll()
            let target: EditorTextView
            if f[2] == "three" {
                target = try open(["sample.cpp", "a.txt", "b.txt"].map { work.appendingPathComponent($0) })
            } else {
                target = try open([work.appendingPathComponent("sample.cpp")])
            }
            let window = target.window
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString("CLIPBOARD-BEFORE", forType: .string)
            var modalLines: [String] = []
            // 弹出菜单（F_MENU_ALLFUNC など。原版の #32768）は閉じるまで戻らないので、記録して閉じる（第 69 步 CI で 2 時間止まった）
            var trackingMenu: NSMenu?
            let menuObserver = NotificationCenter.default.addObserver(forName: NSMenu.didBeginTrackingNotification, object: nil, queue: nil) { note in
                MainActor.assumeIsolated {
                    guard let menu = note.object as? NSMenu, menu.supermenu == nil, menu !== NSApp.mainMenu else { return }
                    trackingMenu = menu
                }
            }
            let timer = Timer(timeInterval: 0.25, repeats: true) { _ in
                MainActor.assumeIsolated {
                    if let menu = trackingMenu {
                        trackingMenu = nil
                        modalLines.append("window class=menu items=\(menu.numberOfItems)")
                        menu.cancelTracking()
                    }
                    guard let modal = NSApp.modalWindow else { return }
                    modalLines.append(Self.windowLine(modal, prefix: "modal:"))
                    if let panel = modal as? NSSavePanel { panel.cancel(nil) } else { NSApp.stopModal(withCode: .cancel) }
                    modal.orderOut(nil)
                }
            }
            RunLoop.main.add(timer, forMode: .common)
            RunLoop.main.add(timer, forMode: .modalPanel)
            RunLoop.main.add(timer, forMode: .eventTracking)
            _ = CommandTable.perform(code, from: target)
            RunLoop.main.run(until: Date().addingTimeInterval(1.5))
            timer.invalidate()
            NotificationCenter.default.removeObserver(menuObserver)
            if let n = allFunctionsItems { modalLines.append("window class=menu items=\(n)"); allFunctionsItems = nil }
            lines += snapshot(extra: modalLines)
            if Self.shotSet.contains(name), let window, window.isVisible {
                try? Self.jpeg(window, shots.appendingPathComponent("\(name).jpg"))
            }
            // 設定が残る命令は戻す
            if let back = Self.restore[name], let view = NSApp.windows.compactMap({ ($0.windowController as? EditorWindowController)?.textView }).first {
                _ = CommandTable.perform(back, from: view)
                RunLoop.main.run(until: Date().addingTimeInterval(0.3))
                if KeyMacroRecorder.shared.isRecording { KeyMacroRecorder.shared.stop() }
            }
            for w in NSApp.windows { if let sheet = w.attachedSheet { w.endSheet(sheet) } }
        }
        closeAll()
        try write(lines, outDir.appendingPathComponent("commands.txt"))
    }

    private static func windowLine(_ window: NSWindow, prefix: String) -> String {
        var s = "window class=\(prefix)\(type(of: window.windowController ?? window)) title=\(Step64DumpTests.esc(window.title))"
        if let sheet = window.windowController as? PropSheetWindowController { s += " tabsel=\(sheet.currentIndex)" }
        let text = Step64DumpTests.alertText(window)
        if !text.isEmpty, text.count < 300 { s += " text=" + Step64DumpTests.esc(text) }
        return s
    }

    /// windows-dump69.ps1 の Snapshot と同じ形
    private func snapshot(extra: [String]) -> [String] {
        var lines: [String] = []
        let editors = NSApp.orderedWindows.filter { ($0.isVisible || $0.isMiniaturized) && $0.windowController is EditorWindowController }
        lines.append("editors \(editors.count)")
        for window in editors {
            let area = (window.screen ?? NSScreen.main)?.visibleFrame ?? .zero
            let f = window.frame
            let frac = String(format: "%.2f,%.2f,%.2f,%.2f", (f.minX - area.minX) / area.width, (area.maxY - f.maxY) / area.height,
                              f.width / area.width, f.height / area.height)
            lines.append("editor title=\(Step64DumpTests.esc(window.title)) fg=\(window.isKeyWindow ? 1 : 0) zoomed=\(window.isZoomed ? 1 : 0) "
                         + "iconic=\(window.isMiniaturized ? 1 : 0) topmost=\(window.level.rawValue > NSWindow.Level.normal.rawValue ? 1 : 0) "
                         + "frac=\(frac) tabs=\(window.tabbedWindows?.count ?? 0) kids=\(Self.visibleKids(window.contentView))")
        }
        for window in NSApp.orderedWindows where window.isVisible && !(window.windowController is EditorWindowController) {
            lines.append(Self.windowLine(window, prefix: ""))
        }
        for window in editors { if let sheet = window.attachedSheet { lines.append(Self.windowLine(sheet, prefix: "sheet:")) } }
        lines += extra
        lines.append("clipboard=" + Step64DumpTests.esc(NSPasteboard.general.string(forType: .string) ?? ""))
        return lines
    }

    /// 見えている子孫のビューのクラス（AppKit の NS・_ で始まるものは除く）の数
    static func visibleKids(_ root: NSView?) -> String {
        var counts: [String: Int] = [:]
        func walk(_ v: NSView) {
            if v.isHidden { return }
            let name = String(describing: type(of: v))
            if !name.hasPrefix("NS"), !name.hasPrefix("_"), v.frame.width > 0, v.frame.height > 0 { counts[name, default: 0] += 1 }
            for sub in v.subviews { walk(sub) }
        }
        if let root { walk(root) }
        return counts.keys.sorted().map { "\($0):\(counts[$0]!)" }.joined(separator: ",")
    }

    static func jpeg(_ window: NSWindow, _ url: URL) throws {
        let png = url.deletingPathExtension().appendingPathExtension("png")
        try Step64DumpTests.shot(window, png)
        defer { try? FileManager.default.removeItem(at: png) }
        guard let rep = NSBitmapImageRep(data: try Data(contentsOf: png)) else { return }
        try rep.representation(using: .jpeg, properties: [.compressionFactor: 0.7])?.write(to: url)
    }

    // MARK: - 状態ごとのメインメニュー

    func testMenus() throws {
        let rows = try String(contentsOf: samples.appendingPathComponent("compare69-menustates.txt"), encoding: .utf8)
            .components(separatedBy: "\n").filter { !$0.hasPrefix("#") && !$0.isEmpty }
        for row in rows {
            let f = row.components(separatedBy: " ")
            closeAll()
            // 第 70 步（差異表 33）：Windows 版は状態ごとに起動し直す。前のテスト（testCommands の F_RECKEYMACRO）の
            // キーマクロのバッファ・ファイル名を持ち越さない（原版も起動直後は キーマクロの保存・実行 が使えない）
            let recorder = KeyMacroRecorder.shared
            if recorder.isRecording { recorder.stop() }
            recorder.calls = []
            recorder.keyMacroFileName = ""
            recorder.loadedKeyMacro = false
            let view: EditorTextView
            switch f[1] {
            case "untitled": view = try open([nil])
            case "two": view = try open([work.appendingPathComponent("sample.cpp"), work.appendingPathComponent("a.txt")])
            default: view = try open([work.appendingPathComponent("sample.cpp")])
            }
            if f[2] != "-" {
                for c in f[2].components(separatedBy: ",") {
                    _ = CommandTable.perform(Int(c) ?? 0, from: view.window?.firstResponder as? EditorTextView ?? view)
                    RunLoop.main.run(until: Date().addingTimeInterval(0.3))
                }
            }
            let current = (view.window?.windowController as? EditorWindowController)?.textView ?? view
            let menu = MainMenuBuilder.build(installingAppMenus: false)
            var lines = ["== \(f[0])"]
            Step64DumpTests.dumpMenu(menu, indent: "", view: current, into: &lines)
            try write(lines, outDir.appendingPathComponent("menus/\(f[0]).txt"))
            if KeyMacroRecorder.shared.isRecording { KeyMacroRecorder.shared.stop() }
            if f[0] == "insmode-off" { _ = CommandTable.perform(31001, from: current) }
        }
        closeAll()
    }

    // MARK: - 編集画面

    func testDisplay() throws {
        let rows = try String(contentsOf: samples.appendingPathComponent("compare69-display.txt"), encoding: .utf8)
            .components(separatedBy: "\n").filter { !$0.hasPrefix("#") && !$0.isEmpty }
        let dir = outDir.appendingPathComponent("display")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        for row in rows where row.hasPrefix("case ") {
            let f = row.components(separatedBy: " ")
            closeAll()
            // 設定（終わったら元に戻す）
            var saved: [(String, String, String)] = []
            for s in rows where s.hasPrefix("set \(f[3]) ") {
                let p = s.components(separatedBy: " ")
                let value = p[4...].joined(separator: " ")
                if let old = EditorCore.commonSetting(section: p[2], key: p[3]) { saved.append((p[2], p[3], old)) }
                if !EditorCore.setCommonSetting(value, section: p[2], key: p[3]) { print("setCommonSetting failed: \(s)") }
            }
            defer { for (section, key, old) in saved { _ = EditorCore.setCommonSetting(old, section: section, key: key) } }
            let copy = work.appendingPathComponent(f[2])
            try? FileManager.default.removeItem(at: copy)
            try FileManager.default.copyItem(at: samples.appendingPathComponent("compare64-data/display/\(f[2])"), to: copy)
            let view = try open([copy])
            RunLoop.main.run(until: Date().addingTimeInterval(0.5))
            if let window = view.window { try Step64DumpTests.shot(window, dir.appendingPathComponent("\(f[1]).png")) }
        }
        closeAll()
    }
}
