// PropDialogPanel.swift
// 第 109 步（代码整理第 3 轮）：PropPage のダイアログで繰り返していた決まった書き方をまとめる
// （パネルを作る、Return・Esc を割り当てる、テストからボタンを押す、モーダルを終えて隠す、親の中央に置く）

import AppKit

extension PropPage {
    /// ページと同じ大きさのパネルを作ってページを載せる（閉じても解放しない）
    func makePanel(title: String, styleMask: NSWindow.StyleMask = [.titled], deferred: Bool = true) -> NSPanel {
        let panel = NSPanel(contentRect: NSRect(origin: .zero, size: view.frame.size), styleMask: styleMask,
                            backing: .buffered, defer: deferred)
        panel.title = title
        panel.contentView = view
        panel.isReleasedWhenClosed = false
        return panel
    }

    /// IDOK は Return、IDCANCEL は Esc（原版の既定のボタンと取消）
    func setDefaultKeys() {
        (control("IDOK") as? NSButton)?.keyEquivalent = "\r"
        (control("IDCANCEL") as? NSButton)?.keyEquivalent = "\u{1b}"
    }

    /// 单元测试：按钮。ボタンに動作がつながっていれば本当に押し、なければ otherwise に渡す
    func press(_ id: String, otherwise: (String) -> Void) {
        if let button = control(id) as? NSButton, button.target != nil {
            button.performClick(nil)
        } else {
            otherwise(id)
        }
    }
}

extension NSWindow {
    /// この窓口のモーダルなら終えて、窓口を隠す
    func endModalAndHide() {
        if NSApp.modalWindow === self { NSApp.stopModal() }
        orderOut(nil)
    }

    /// 親の窓口の中央に置く（親がなければ画面の中央）
    func center(on parent: NSWindow?) {
        if let parent {
            setFrameOrigin(NSPoint(x: parent.frame.midX - frame.width / 2, y: parent.frame.midY - frame.height / 2))
        } else {
            center()
        }
    }
}
