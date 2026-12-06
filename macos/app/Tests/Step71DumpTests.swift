// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge
import XCTest

/// 第 71 步（第三次全面对照）：対話框・設定画面のチェック・ラジオ・ドロップダウンを 1 つずつ操作して、
/// ほかの控件の「使える・見える・チェック」の変わり方を Windows 版（macos/tools/compare71/windows-dump71.ps1）と同じ形で書き出す。
/// 比べるのは macos/tools/compare71/compare71.py。ここは書き出すだけで、差があっても失敗にしない（差異表に書く）。
/// 環境変数 SAKURA_STEP71_DUMP があるときだけ動く（xcodebuild では TEST_RUNNER_SAKURA_STEP71_DUMP=1）。出力先は SAKURA_STEP64_OUT。
///   toggles/<名前>.txt : page 行・base 行（最初の状態）・toggle 行（操作）と、その後に変わった控件（鍵=使える,見える,チェック）
final class Step71DumpTests: XCTestCase {
    private var outDir: URL { Step64DumpTests.outDir.appendingPathComponent("toggles") }
    private var sample: URL!

    /// windows-dump71.ps1 の $dialogCommands と同じ
    static let dialogCommands: [(String, Int)] = [
        ("F_OPTION", 31112), ("F_OPTION_TYPE", 31111),
        ("F_SEARCH_DIALOG", 30901), ("F_REPLACE_DIALOG", 30904), ("F_GREP_DIALOG", 30910), ("F_GREP_REPLACE_DLG", 30912),
        ("F_JUMP_DIALOG", 30920), ("F_OUTLINE", 30930), ("F_FILETREE", 30990), ("F_DIFF_DIALOG", 30976),
        ("F_PRINT_PAGESETUP", 30152), ("F_FAVORITE", 31113), ("F_CHG_CHARSET", 31010), ("F_TAGJUMP_KEYWORD", 30946),
        ("F_BOOKMARK_VIEW", 30974), ("F_DLGWINLIST", 31337), ("F_PROFILEMGR", 30191), ("F_TYPE_LIST", 31110),
    ]

    override func setUpWithError() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["SAKURA_STEP71_DUMP"] != nil, "第 71 步の書き出し（SAKURA_STEP71_DUMP）")
        _ = TestCore.home
        _ = NSApplication.shared
        OutlineWindowController.hidesOnDeactivate = false
        try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)
        sample = TestCore.home.appendingPathComponent("step71/sample.cpp")
        try FileManager.default.createDirectory(at: sample.deletingLastPathComponent(), withIntermediateDirectories: true)
        try "// sample\r\n#include <stdio.h>\r\nint main(void)\r\n{\r\n\tprintf(\"hello\\n\");\r\n\treturn 0;\r\n}\r\n"
            .write(to: sample, atomically: true, encoding: .utf8)
        print("第 71 步の書き出し：\(outDir.path)")
    }

    override func tearDown() { closeAll() }

    private func closeAll() {
        for window in NSApp.windows { if let sheet = window.attachedSheet { window.endSheet(sheet) } }
        for document in NSDocumentController.shared.documents.compactMap({ $0 as? SakuraDocument }) {
            document.updateChangeCount(.changeCleared)
            document.close()
        }
        for window in NSApp.windows where window.isVisible { window.orderOut(nil) }
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
    }

    private func openSample() throws -> EditorTextView {
        let document = try SakuraDocument(contentsOf: sample, ofType: "public.plain-text")
        NSDocumentController.shared.addDocument(document)
        document.makeWindowControllers()
        document.showWindows()
        let view = try XCTUnwrap(document.editorWindowController?.textView)
        view.window?.makeFirstResponder(view)
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        return view
    }

    func testToggles() throws {
        for (name, code) in Self.dialogCommands {
            let view = try openSample()
            var lines: [String]?
            let before = Set(NSApp.windows.filter(\.isVisible).map(ObjectIdentifier.init))
            // モーダルの対話框は、モーダルの中（タイマー）で操作する
            var busy = false
            let timer = Timer(timeInterval: 0.3, repeats: true) { _ in
                MainActor.assumeIsolated {
                    guard lines == nil, !busy, let modal = NSApp.modalWindow else { return }
                    busy = true
                    lines = Self.toggleWindow(name, modal)
                    NSApp.stopModal()
                    modal.orderOut(nil)
                }
            }
            RunLoop.main.add(timer, forMode: .common)
            _ = CommandTable.perform(code, from: view)
            RunLoop.main.run(until: Date().addingTimeInterval(0.8))
            timer.invalidate()
            if lines == nil, let sheet = view.window?.attachedSheet {
                lines = Self.toggleWindow(name, sheet)
                view.window?.endSheet(sheet)
            }
            if lines == nil {
                let new = NSApp.windows.filter { $0.isVisible && !before.contains(ObjectIdentifier($0)) && $0 !== view.window }
                // 浮動パネル（検索・アウトライン等）はテストの宿主では見えないことがあるので、見えないものも探す
                let hidden = NSApp.windows.filter { !before.contains(ObjectIdentifier($0)) && $0 !== view.window && $0.contentView != nil && $0.className != "NSStatusBarWindow" }
                if let window = new.first ?? hidden.last {
                    lines = Self.toggleWindow(name, window)
                    if let sheet = window.windowController as? PropSheetWindowController { sheet.cancel(nil) }
                    for w in new { w.orderOut(nil) }
                    window.orderOut(nil)
                }
            }
            try ((lines ?? ["dialog \(name)", "none"]).joined(separator: "\n") + "\n")
                .write(to: outDir.appendingPathComponent("\(name).txt"), atomically: true, encoding: .utf8)
            closeAll()
        }
    }

    // MARK: - 操作と状態

    static func toggleWindow(_ name: String, _ window: NSWindow) -> [String] {
        var lines = ["dialog \(name)", "title \(Step64DumpTests.esc(window.title))"]
        if let sheet = window.windowController as? PropSheetWindowController {
            for i in 0..<sheet.pageCount {
                sheet.showPage(i)
                let page = sheet.page(i)
                lines.append("page \(i) \(Step64DumpTests.esc(sheet.dialogs.pages[i].title ?? sheet.pageName(i)))")
                togglePage(page.view, window: window, lines: &lines)
            }
        } else if let content = window.contentView {
            lines.append("page 0 -")
            togglePage(content, window: window, lines: &lines)
        }
        return lines
    }

    /// 控件の鍵：ID（ないときは S:文字）
    static func key(_ view: NSView) -> String {
        if let id = view.identifier?.rawValue, !id.isEmpty, !id.hasPrefix("_NS") { return id }
        let a = view.accessibilityIdentifier()
        if !a.isEmpty { return a }
        switch view {
        case let box as NSBox: return "S:" + Step64DumpTests.esc(box.title)
        case let b as NSButton: return "S:" + Step64DumpTests.esc(b.title)
        case let f as NSTextField: return "S:" + Step64DumpTests.esc(f.stringValue)
        default: return "-"
        }
    }

    /// 状態を見る控件（Windows の対話框の子窓口にあたるもの）
    static func controls(_ root: NSView) -> [NSView] {
        var out: [NSView] = []
        func walk(_ v: NSView) {
            for sub in v.subviews {
                switch sub {
                case let box as NSBox:
                    out.append(box)
                    if let c = box.contentView { walk(c) }
                case let scroll as NSScrollView:
                    if scroll.documentView is NSTableView || scroll.documentView is NSTextView { out.append(scroll) } else { walk(scroll) }
                case is NSControl:
                    out.append(sub)
                case is NSTabView:
                    walk(sub)
                default:
                    walk(sub)
                }
            }
        }
        walk(root)
        return out
    }

    static func state(_ root: NSView) -> [(String, String)] {
        var result: [(String, String)] = []
        var seen = Set<String>()
        for v in controls(root) {
            var k = key(v)
            if k == "-" { continue }
            while seen.contains(k) { k += "'" }
            seen.insert(k)
            var enabled = true
            switch v {
            case let box as NSBox: enabled = PropPage.isBoxEnabled(box)
            case let scroll as NSScrollView:
                if let table = scroll.documentView as? NSTableView { enabled = table.isEnabled }
                else if let text = scroll.documentView as? NSTextView { enabled = text.isEditable || text.isSelectable }
            case let c as NSControl: enabled = c.isEnabled
            default: break
            }
            let check = (v as? NSButton).map { $0.state == .on ? 1 : ($0.state == .mixed ? 2 : 0) } ?? 0
            result.append((k, "\(enabled ? 1 : 0),\(v.isHiddenOrHasHiddenAncestor ? 0 : 1),\(check)"))
        }
        return result
    }

    static func diff(_ before: [(String, String)], _ after: [(String, String)]) -> String {
        let b = Dictionary(before, uniquingKeysWith: { a, _ in a })
        return after.filter { b[$0.0] != $0.1 }.map { "\($0.0)=\($0.1)" }.joined(separator: " ")
    }

    /// 控件の種類。テストの宿主ではアクセシビリティの役割がチェックでも押しボタンになることがあるので（第 64 步の書き出しも同じ）、
    /// ボタンの種類（NSButtonCell の _buttonType：.switch=3、.radio=4）で見分ける
    static func kind(_ v: NSView) -> String {
        if v is NSPopUpButton { return "combo" }
        guard let b = v as? NSButton, let cell = b.cell as? NSButtonCell else { return "" }
        if cell.responds(to: Selector(("_buttonType"))), let t = cell.value(forKey: "buttonType") as? Int {
            if t == Int(NSButton.ButtonType.switch.rawValue) { return "check" }
            if t == Int(NSButton.ButtonType.radio.rawValue) { return "radio" }
            return ""
        }
        switch b.accessibilityRole() {
        case .some(.checkBox): return "check"
        case .some(.radioButton): return "radio"
        default:
            guard cell.showsStateBy.contains(.contentsCellMask) else { return "" }
            return key(v).lowercased().contains("radio") ? "radio" : "check"
        }
    }

    /// 操作で出たメッセージ（モーダル・シート）を閉じて、その文字を返す
    static func closePopups(_ window: NSWindow, modalText: inout [String]) -> String {
        var texts = modalText
        modalText = []
        if let sheet = window.attachedSheet {
            texts.append(Step64DumpTests.esc(Step64DumpTests.alertText(sheet)))
            window.endSheet(sheet)
        }
        return texts.joined(separator: " | ")
    }

    static func togglePage(_ root: NSView, window: NSWindow, lines: inout [String]) {
        let base = state(root)
        lines.append("base " + base.map { "\($0.0)=\($0.1)" }.joined(separator: " "))
        // 操作で出たモーダル（NSAlert.runModal 等）を閉じるタイマー
        var modalText: [String] = []
        let killer = Timer(timeInterval: 0.2, repeats: true) { _ in
            MainActor.assumeIsolated {
                guard let modal = NSApp.modalWindow, modal !== window else { return }
                modalText.append(Step64DumpTests.esc(modal.title) + ":" + Step64DumpTests.esc(Step64DumpTests.alertText(modal)))
                NSApp.stopModal()
                modal.orderOut(nil)
            }
        }
        RunLoop.main.add(killer, forMode: .common)
        defer { killer.invalidate() }
        let all = controls(root)
        for v in all {
            let k = kind(v)
            guard !k.isEmpty, let control = v as? NSControl, control.isEnabled, !v.isHiddenOrHasHiddenAncestor else { continue }
            let name = key(v)
            if name == "-" { continue }
            if k == "check" || k == "radio" {
                guard let button = v as? NSButton else { continue }
                if k == "radio", button.state == .on { continue }
                let before = state(root)
                let original = button.state
                button.performClick(nil)
                RunLoop.main.run(until: Date().addingTimeInterval(0.05))
                let pop = closePopups(window, modalText: &modalText)
                let after = state(root)
                lines.append("toggle \(name) \(k)")
                lines.append("  " + diff(before, after))
                if !pop.isEmpty { lines.append("  popup \(pop)") }
                if k == "check" {
                    for _ in 0..<3 where button.state != original {
                        button.performClick(nil)
                        _ = closePopups(window, modalText: &modalText)
                    }
                } else {
                    let was = Dictionary(before, uniquingKeysWith: { a, _ in a })
                    for o in all where o !== v && kind(o) == "radio" {
                        guard let ob = o as? NSButton, was[key(o)]?.hasSuffix(",1") == true, ob.state != .on else { continue }
                        ob.performClick(nil)
                        _ = closePopups(window, modalText: &modalText)
                    }
                }
            } else if let popup = v as? NSPopUpButton {
                let n = popup.numberOfItems
                let sel = popup.indexOfSelectedItem
                guard n >= 2, n <= 40 else { continue }
                for i in 0..<n where i != sel {
                    let before = state(root)
                    popup.selectItem(at: i)
                    popup.sendAction(popup.action, to: popup.target)
                    RunLoop.main.run(until: Date().addingTimeInterval(0.05))
                    let pop = closePopups(window, modalText: &modalText)
                    let after = state(root)
                    lines.append("toggle \(name) combo \(i)")
                    lines.append("  " + diff(before, after))
                    if !pop.isEmpty { lines.append("  popup \(pop)") }
                    popup.selectItem(at: sel)
                    popup.sendAction(popup.action, to: popup.target)
                    _ = closePopups(window, modalText: &modalText)
                }
            }
        }
    }
}
