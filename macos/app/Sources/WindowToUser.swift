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
    func bringToUser() {
        if NSApp.isHidden { NSApp.unhide(nil) }
        if isMiniaturized { deminiaturize(nil) }
        if let controller = windowController as? EditorWindowController, !isVisible, TabGroup.isGrouping {
            TabGroup.activate(ObjectIdentifier(controller))
        }
        if !styleMask.contains(.fullScreen) && !isOnActiveSpace {
            // moveToActiveSpace：手前に出すと今のデスクトップへ移る。移したら元に戻す（窓口はそのデスクトップに残る）
            let old = collectionBehavior
            collectionBehavior.remove(.canJoinAllSpaces)
            collectionBehavior.insert(.moveToActiveSpace)
            makeKeyAndOrderFront(nil)
            collectionBehavior = old
        } else {
            makeKeyAndOrderFront(nil)
        }
        NSApp.activate(ignoringOtherApps: true)
    }
}
