// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit

/// 保存の確認などを出す前に、その窓口を今ユーザーが見ている所へ持ってくる（2026-12-03）。
///
/// 窓口が別のデスクトップ（Space）にあると、終了（⌘Q・Dock の「終了」）や「すべて閉じる」のときの
/// 「変更を保存しますか？」のシートがそのデスクトップに出て見えず、App が終わらないように見えた。
/// 原版（Windows）は確認の前に窓口を前面に出す（CEditDoc::OnFileClose → ActivateFrameWindow）。Mac ではさらに：
/// - 別のデスクトップにある窓口は今のデスクトップへ移す（ユーザーのいる場所を勝手に変えない。
///   macOS の「アプリケーションの切り替えで…操作スペースに移動」の設定によらず必ず見える）
/// - しまってある（Dock に最小化）窓口は出す。App が隠されていれば表示し、App を手前に（Dock から終了したときは App が後ろ）
/// - フルスクリーンの窓口は自分のデスクトップから動かせない：そこへ切り替える（macOS の普通の動き）
/// - タブをまとめているとき（TabGroup）は隠してある窓口をまとめた位置で見せる
extension NSWindow {
    /// 呼ばれた回数（界面测试の様子の報告用）
    static var bringToUserCount = 0

    func bringToUser() {
        Self.bringToUserCount += 1
        TabGroup.lastShown = self
        if NSApp.isHidden { NSApp.unhide(nil) }
        if isMiniaturized { deminiaturize(nil) }
        if let controller = windowController as? EditorWindowController, !isVisible, TabGroup.isGrouping {
            TabGroup.activate(ObjectIdentifier(controller))
        }
        if !styleMask.contains(.fullScreen) && !isOnActiveSpace {
            // moveToActiveSpace：手前に出すと今のデスクトップへ移る。移るのは少し後（ウィンドウサーバー）なので、
            // 移ったのを見てから元に戻す（窓口はそのデスクトップに残る）。2 秒たっても移らなければそのまま戻す
            moveToActiveSpaceWhenShown()
            makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
        } else {
            makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    /// この後で手前に出すと、今の操作スペースへ移る
    func moveToActiveSpaceWhenShown() {
        collectionBehavior.remove(.fullScreenNone)	// stayOutOfFullScreenWhenShown のすぐ後なら、もう要らない（元に戻すときに残さない）
        guard !collectionBehavior.contains(.moveToActiveSpace) else { return }
        let old = collectionBehavior
        collectionBehavior.remove(.canJoinAllSpaces)
        collectionBehavior.insert(.moveToActiveSpace)
        restoreCollectionBehavior(old, deadline: Date().addingTimeInterval(2))
    }

    /// この後で後ろに出す：フルスクリーンの操作スペースにいるとき普通に出すと、macOS はその窓口もフルスクリーンにして、
    /// 見ていた窓口からそちらの操作スペースへ移ってしまう。フルスクリーンにしないで、デスクトップのほうに出す
    func stayOutOfFullScreenWhenShown() {
        guard NSApp.windows.contains(where: { $0.isFullScreen && $0.isOnActiveSpace }) else { return }
        collectionBehavior.insert(.fullScreenNone)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in _ = self?.collectionBehavior.remove(.fullScreenNone) }
    }

    /// この後で、ほかの窓口の後ろに出す（SequentialOpener）：その窓口がフルスクリーンでも、フルスクリーンにも macOS のタブにもしないで、デスクトップに出す
    func stayOnDesktopWhenShown() {
        collectionBehavior.insert(.fullScreenNone)
        tabbingMode = .disallowed
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            self?.collectionBehavior.remove(.fullScreenNone)
            self?.tabbingMode = WindowBarSettings.showsTabBar ? .disallowed : .automatic
        }
    }

    private func restoreCollectionBehavior(_ old: NSWindow.CollectionBehavior, deadline: Date) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
            guard let self else { return }
            if self.isOnActiveSpace || Date() >= deadline {
                self.collectionBehavior = old
            } else {
                self.restoreCollectionBehavior(old, deadline: deadline)
            }
        }
    }
}
