// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit

/// App 本体（1.0.2，卡死测试）。
///
/// ⌘Q の「変更を保存しますか？」の答えを待っている間（NSApplication.terminate の途中）にもう一度終了しようとしても、AppKit は何もしない。
/// タブをまとめて表示していると、確認の出ている窓口がほかのタブの後ろに隠れていることがあり、⌘Q を押しても何も起きないように見える。
/// そのときは、答えを待っている確認を見せる
final class SakuraApplication: NSApplication {
    private var isTerminating = false

    override func terminate(_ sender: Any?) {
        guard !isTerminating else {
            SakuraDocument.showWaitingCloseQuestion()
            return
        }
        isTerminating = true
        defer { isTerminating = false }
        super.terminate(sender)
    }
}
