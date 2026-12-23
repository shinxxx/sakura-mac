// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit

/// 第 7 次全面重测（S93）：OK だけのメッセージボックスを Esc でも閉じる（Windows の MB_OK と同じ）。
/// NSAlert は「キャンセル」のボタンがないと Esc では閉じない。メッセージを出す所がたくさんあるので、キーをまとめて見る
enum AlertEscape {
    private static var monitor: Any?

    static func install() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            handle(event) ? nil : event
        }
    }

    /// Esc で、手前がボタン 1 つのメッセージボックスなら、そのボタンを押して true
    static func handle(_ event: NSEvent, in keyWindow: NSWindow? = NSApp.keyWindow) -> Bool {
        guard event.keyCode == 53, event.modifierFlags.isDisjoint(with: [.command, .control, .option, .shift]),
              let window = event.window ?? keyWindow, let button = onlyButton(of: window) else { return false }
        button.performClick(nil)
        return true
    }

    /// メッセージボックスのただ一つのボタン（Return で押せるもの）。ほかの窓口・ボタンが 2 つ以上なら nil
    static func onlyButton(of window: NSWindow) -> NSButton? {
        guard window is NSPanel, String(describing: type(of: window)).contains("Alert"), let content = window.contentView else { return nil }
        var buttons: [NSButton] = []
        func walk(_ view: NSView) {
            guard !view.isHidden else { return }
            if let button = view as? NSButton { buttons.append(button) }
            view.subviews.forEach(walk)
        }
        walk(content)
        // 表示すると、Return はボタンの keyEquivalent ではなく窓口の既定のボタンになる（macOS 27）
        guard buttons.count == 1, let button = buttons.first, button.isEnabled,
              button.keyEquivalent == "\r" || window.defaultButtonCell === button.cell else { return nil }
        return button
    }
}
