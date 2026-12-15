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

/// ダイアログの中の読むだけの文字の表示（バージョン情報・ライセンス情報・ファイルのプロパティ）。
/// 第 4 次全面重测：NSTextView は Return・Esc を自分で受けてしまい、既定のボタン（原版 DEFPUSHBUTTON）・取消に届かない。
/// 窓口のボタンのキー（Return・Esc）に先に渡す
final class DialogTextView: NSTextView {
    /// Return・Enter・Esc（修飾キーなし）
    static func isDialogKey(_ event: NSEvent) -> Bool {
        guard event.type == .keyDown,
              event.modifierFlags.intersection([.command, .control, .option]).isEmpty else { return false }
        return event.keyCode == 36 || event.keyCode == 76 || event.keyCode == 53
    }

    override func keyDown(with event: NSEvent) {
        if Self.isDialogKey(event), !isEditable, window?.performKeyEquivalent(with: event) == true { return }
        super.keyDown(with: event)
    }

    /// NSTextView.scrollableTextView() と同じ形（縦スクロール、幅は表示に合わせる）
    static func makeScrollable() -> NSScrollView {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = true
        let text = DialogTextView(frame: NSRect(origin: .zero, size: scroll.contentSize))
        text.minSize = .zero
        text.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        text.isVerticallyResizable = true
        text.isHorizontallyResizable = false
        text.autoresizingMask = [.width]
        text.textContainer?.widthTracksTextView = true
        scroll.documentView = text
        return scroll
    }
}

/// 編集メニューの「元に戻す」「やり直し」（undoCommand・redoCommand）をダイアログの入力欄でも使えるようにする。
/// 入力欄（フィールドエディター・NSTextView）が受けないと、動作は後ろの編集ウィンドウまで届いて文書の方を取り消してしまう
/// （メニューの動作を undo:・redo: から変えたため。EditorTextView は NSTextView ではないので重ならない）
extension NSTextView {
    @objc func undoCommand(_ sender: Any?) {
        if undoManager?.canUndo == true { undoManager?.undo() }
    }

    @objc func redoCommand(_ sender: Any?) {
        if undoManager?.canRedo == true { undoManager?.redo() }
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
