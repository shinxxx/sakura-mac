// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge

/// 汎用入力ダイアログ（第 63 步。原版 CDlgInput1・IDD_INPUT1）：題・説明・文字（最大の長さまで）。
/// 履歴とお気に入りの管理の「追加」「編集」、プロファイルマネージャの「新規作成」「名前変更」で使う。
/// 原版と同じくモーダル。OK は入力した文字、キャンセルは nil
final class InputDialog: NSObject, NSWindowDelegate {
    /// 単体テストで差し替える（題、説明、最初の文字 → 答え）
    static var runHook: ((_ title: String, _ message: String, _ text: String) -> String?)?

    let page: PropPage
    let window: NSPanel
    let maxLength: Int
    private var accepted = false

    init?(title: String, message: String, text: String, maxLength: Int) {
        guard let definition = PropDialogs.load("EditSupportDialogs")?.dialog("IDD_INPUT1") else { return nil }
        page = PropPage(definition: definition)
        self.maxLength = maxLength
        window = NSPanel(contentRect: NSRect(origin: .zero, size: page.view.frame.size), styleMask: [.titled], backing: .buffered, defer: true)
        window.title = title
        window.contentView = page.view
        window.isReleasedWhenClosed = false
        window.identifier = NSUserInterfaceItemIdentifier("InputDialog")
        super.init()
        window.delegate = self
        page.setText("IDC_STATIC_MSG", message)
        page.setText("IDC_EDIT_INPUT1", text)
        (page.control("IDOK") as? NSButton)?.keyEquivalent = "\r"
        (page.control("IDCANCEL") as? NSButton)?.keyEquivalent = "\u{1b}"
        page.onButton = { [weak self] id in self?.buttonClicked(id) }
    }

    /// 入力した文字（最大の長さまで。原版 GetDlgItemText の nMaxTextLen）
    var text: String {
        let s = page.text("IDC_EDIT_INPUT1") as NSString
        return maxLength > 0 && s.length > maxLength ? s.substring(to: maxLength) : s as String
    }

    func buttonClicked(_ id: String) {
        switch id {
        case "IDOK":
            accepted = true
            NSApp.stopModal()
        case "IDCANCEL":
            accepted = false
            NSApp.stopModal()
        default:
            break
        }
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        buttonClicked("IDCANCEL")
        return false
    }

    /// 表示して答えを返す（原版 DoModal）
    static func run(title: String, message: String, text: String = "", maxLength: Int, parent: NSWindow?) -> String? {
        if let runHook { return runHook(title, message, text) }
        guard let dialog = InputDialog(title: title, message: message, text: text, maxLength: maxLength) else { return nil }
        if let parent {
            let frame = parent.frame
            dialog.window.setFrameOrigin(NSPoint(x: frame.midX - dialog.window.frame.width / 2, y: frame.midY - dialog.window.frame.height / 2))
        } else {
            dialog.window.center()
        }
        dialog.window.makeKeyAndOrderFront(nil)
        if let edit = dialog.page.control("IDC_EDIT_INPUT1") { dialog.window.makeFirstResponder(edit) }
        NSApp.runModal(for: dialog.window)
        dialog.window.orderOut(nil)
        parent?.makeKeyAndOrderFront(nil)	// 親（履歴の管理などのパネル）が編集の窓口の後ろに回らないように
        return dialog.accepted ? dialog.text : nil
    }
}
