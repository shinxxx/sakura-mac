// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit

/// 界面测试が専用の剪贴板に命令を書き、App が 0.1 秒ごとに見て実行し、「DONE …」で始まる返事を書く（UITesting.swift）。
/// その読み方と返事の書き方。命令を見落とさないための決まり：
///
/// - changeCount は一回だけ読み、その値を「見た」として覚える
/// - 返事を書いたあとで「今の changeCount」を覚え直さない。返事を書いてから覚えるまでの間に測試の側が次の命令を書くと
///   （status を続けて聞く waitFor で起きる）、その命令を「もう見た」ことにしてしまい、ずっと返事をしない
///   （2026-12-13：GitHub CI で testTabGroups の status が 5 秒返らなかった）。
///   自分の返事は次の回で読んで、「DONE」で始まるので捨てる
/// - 変わったのに中身が空のときは「見た」にしない（測試の側は clearContents → setString の順に書く。changeCount が
///   変わるのは clearContents のときだけなので、その間に見て覚えてしまうと、命令に気づかないままになる）
enum TestCommandBoard {
    /// 返事を書いた直後に呼ぶ（テスト用：測試の側がすぐ次の命令を書いた場合を作る）
    static var afterReply: (() -> Void)?

    /// 新しい命令があれば返す。ないとき・自分の返事のときは nil
    static func nextCommand(_ board: NSPasteboard, seen: inout Int) -> String? {
        let count = board.changeCount
        guard count != seen else { return nil }
        // 空のとき（測試の側が clearContents してから setString するまでの間）は「見た」にしない：
        // setString は changeCount を変えないので、ここで覚えるとそのあと書かれた命令に気づかない
        guard let command = board.string(forType: .string) else { return nil }
        seen = count
        return command.hasPrefix("DONE") ? nil : command
    }

    /// 返事を書く（text は「DONE」で始める）
    static func reply(_ board: NSPasteboard, _ text: String) {
        board.clearContents()
        board.setString(text, forType: .string)
        afterReply?()
    }
}
