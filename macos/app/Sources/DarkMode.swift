// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge

/// 第 72 步（差異表 31）：共通設定『ウィンドウ』の「ダークモード」（bDarkMode。原版 ApplyDarkModeSetting）。
/// ON なら App 全体を暗い外観にする。OFF なら macOS の外観（システム設定のライト・ダーク）に従う
enum DarkModeSetting {
    private static var observer: NSObjectProtocol?

    static func appearance(darkMode: Bool) -> NSAppearance? {
        darkMode ? NSAppearance(named: .darkAqua) : nil
    }

    static func apply() {
        guard EditorCore.isStarted else { return }
        let appearance = appearance(darkMode: GrepDialogController.commonBool("bDarkMode"))
        if NSApp.appearance?.name != appearance?.name { NSApp.appearance = appearance }
    }

    static func startObserving() {
        apply()
        guard observer == nil else { return }
        observer = NotificationCenter.default.addObserver(forName: EditorTextView.commonSettingsDidChangeNotification, object: nil, queue: .main) { _ in
            apply()
        }
    }
}
