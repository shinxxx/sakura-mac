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

    private enum Start: String { case titled, activity, panel }

    private func probe(_ start: Start, _ command: String, auto: String = "nMacroOnSave", line: UInt = #line) throws {
        useTabs()
        let macro = workDir.appendingPathComponent("macro.js"), extra = workDir.appendingPathComponent("extra.txt")
        try ("InsText('m');" + command.replacingOccurrences(of: "EXTRA", with: extra.path)).write(to: macro, atomically: true, encoding: .utf8)
        set(["Name[009]": "", "File[009]": macro.path, "ReloadWhenExecute[009]": "1", "nMacroOnSave": "-1", "nMacroOnOpened": "-1", "nMacroOnTypeChanged": "-1"], section: "Macro")
        let question = SakuraDocument.macroCloseQuestion, showError = MacroHost.showError
        restore { (SakuraDocument.macroCloseQuestion, MacroHost.showError) = (question, showError) }
        var events: [String] = []
        SakuraDocument.macroCloseQuestion = { _ in events.append("question→はい"); return 6 }
        MacroHost.showError = { title, message in events.append("error:\(message)") }
        let (_, otherView) = try open("b.txt", "b\n")
        type(otherView, "x")
        let (document, view) = start == .titled ? try open("a.txt", "a\n") : try untitled()
        type(view, "x")
        set([auto: "9"], section: "Macro")
        let target = start == .titled ? workDir.appendingPathComponent("a.txt") : workDir.appendingPathComponent("new.txt")
        let name = "PROBE \(start.rawValue) \(auto) \(command)"
        let began = Date()
        var panels = 0, returned = false, lastSheet: NSWindow?
        func count() -> Int { view.document.text.filter { $0 == "m" }.count }
        let watch = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            for window in [view.window, otherView.window].compactMap({ $0 }) {
                guard let sheet = window.attachedSheet, sheet !== lastSheet else { continue }
                lastSheet = sheet
                if let panel = sheet as? NSSavePanel {
                    panels += 1
                    events.append("panel\(panels)")
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                        if start == .panel, panels == 1 {
                            panel.directoryURL = self?.workDir
                            panel.nameFieldStringValue = "new.txt"
                            panel.ok(nil)
                        } else {
                            panel.cancel(nil)
                        }
                    }
                } else {
                    events.append("sheet:\(self?.words(sheet.contentView).prefix(80) ?? "")")
                }
            }
            if Date().timeIntervalSince(began) > 16 {
                print("\(name) ⇒ STUCK returned=\(returned) m=\(count()) \(events)")
                fflush(stdout)
                exit(9)	// ここで止まったまま：次のテストへ
            }
        }
        RunLoop.main.add(watch, forMode: .common)
        defer { watch.invalidate() }
        switch start {
        case .titled, .panel:
            CommandTable.perform(30103, from: view)
        case .activity:
            document.performActivity(withSynchronousWaiting: false) { finish in
                document.save(to: target, ofType: "public.plain-text", for: .saveAsOperation) { error in
                    if let error { events.append("save:\((error as NSError).code)") }
                    finish()
                }
            }
        }
        if start == .panel { waitUntil(8) { panels > 0 && view.window?.attachedSheet == nil && FileManager.default.fileExists(atPath: target.path) } }
        returned = true
        let first = Date().timeIntervalSince(began), m1 = count()
        spin(2.5)
        let m2 = count()
        func contents(_ url: URL) -> String { ((try? String(contentsOf: url, encoding: .utf8)) ?? "なし").prefix(60).replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\n", with: "⏎") }
        print("\(name) ⇒ returned \(String(format: "%.1f", first)) s, m=\(m1)→\(m2)\(m2 > m1 + 1 ? " LOOP" : ""), a=\(contents(target)), b=\(contents(workDir.appendingPathComponent("b.txt"))), extra=\(contents(extra)), edited=\(document.isDocumentEdited), open=\(NSDocumentController.shared.documents.contains(document)), text=\(view.document.text.prefix(40).replacingOccurrences(of: "\n", with: "⏎").replacingOccurrences(of: "\r", with: "")), \(events)")
        fflush(stdout)
        set([auto: "-1"], section: "Macro")
    }

    func test01_titled_Save() throws { try probe(.titled, "FileSave();") }
    func test02_titled_SaveAll() throws { try probe(.titled, "FileSaveAll();") }
    func test03_titled_SaveAsDialog() throws { try probe(.titled, "FileSaveAsDialog();") }
    func test04_titled_Close() throws { try probe(.titled, "FileClose();") }
    func test05_titled_SaveAs() throws { try probe(.titled, "FileSaveAs('EXTRA', 0, 0);") }
    func test06_titled_WinCloseAll() throws { try probe(.titled, "WinCloseAll();") }
    func test07_activity_Save() throws { try probe(.activity, "FileSave();") }
    func test08_activity_SaveAll() throws { try probe(.activity, "FileSaveAll();") }
    func test09_activity_SaveAsDialog() throws { try probe(.activity, "FileSaveAsDialog();") }
    func test10_activity_Close() throws { try probe(.activity, "FileClose();") }
    func test11_activity_SaveAs() throws { try probe(.activity, "FileSaveAs('EXTRA', 0, 0);") }
    func test12_activity_WinCloseAll() throws { try probe(.activity, "WinCloseAll();") }
    func test13_panel_Save() throws { try probe(.panel, "FileSave();") }
    func test14_panel_SaveAll() throws { try probe(.panel, "FileSaveAll();") }
    func test15_panel_SaveAsDialog() throws { try probe(.panel, "FileSaveAsDialog();") }
    func test16_panel_Close() throws { try probe(.panel, "FileClose();") }
    func test17_panel_SaveAs() throws { try probe(.panel, "FileSaveAs('EXTRA', 0, 0);") }
    func test18_panel_WinCloseAll() throws { try probe(.panel, "WinCloseAll();") }
    func test19_activity_opened_Save() throws { try probe(.activity, "FileSave();", auto: "nMacroOnOpened") }
    func test20_activity_opened_SaveAll() throws { try probe(.activity, "FileSaveAll();", auto: "nMacroOnOpened") }
    func test21_activity_opened_SaveAsDialog() throws { try probe(.activity, "FileSaveAsDialog();", auto: "nMacroOnOpened") }
    func test22_activity_opened_Close() throws { try probe(.activity, "FileClose();", auto: "nMacroOnOpened") }
    func test23_activity_opened_SaveAs() throws { try probe(.activity, "FileSaveAs('EXTRA', 0, 0);", auto: "nMacroOnOpened") }
    func test24_panel_opened_Save() throws { try probe(.panel, "FileSave();", auto: "nMacroOnOpened") }
    func test25_panel_opened_SaveAll() throws { try probe(.panel, "FileSaveAll();", auto: "nMacroOnOpened") }
    func test26_panel_opened_SaveAsDialog() throws { try probe(.panel, "FileSaveAsDialog();", auto: "nMacroOnOpened") }
    func test27_panel_opened_Close() throws { try probe(.panel, "FileClose();", auto: "nMacroOnOpened") }
    func test28_panel_opened_SaveAs() throws { try probe(.panel, "FileSaveAs('EXTRA', 0, 0);", auto: "nMacroOnOpened") }
}
