// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge

/// 履歴（最近使ったファイル・検索・Grep など）と設定を、変わってから少しあとに sakura.ini に書く（第 8 次全面测试 D4）。
///
/// 以前は App を正しく終えたとき（と設定の窓口の OK）だけ書いていたので、App が落ちたり強制終了されたりすると、
/// 起動してからの履歴が全部なくなった。原版は履歴を別のプロセス（コントロールプロセス）が持っているので、編集の窓口が一つ落ちてもなくならない。
/// Mac 版は一つのプロセスなので、代わりに早めに書く。続けて変わっても、最初の変更から `delay` 秒に 1 回だけ書く
enum SettingsSaver {
    /// 最初の変更から書くまでの秒数
    static var delay: TimeInterval = 5
    /// 書くところ（単元测试が差し替える）。インポート・初期化のあと再起動の前は、核心库が書かない
    static var save: () -> Void = { EditorCore.saveSettings() }
    /// 今は書かない：読み込み・保存などの長い処理の途中（終わってから書く）
    static var isBusy: () -> Bool = { !LongOperationProgress.active.isEmpty }

    private static var timer: Timer?
    /// 書くのを待っている
    static var isPending: Bool { timer != nil }

    /// 見張り始める（核心库の起動のあと）
    static func start() {
        EditorCore.setSettingsChangeHandler {
            if Thread.isMainThread { changed() } else { DispatchQueue.main.async { changed() } }
        }
    }

    /// 終了するとき：終了の処理が全部書くので、もう書かない
    static func stop() {
        EditorCore.setSettingsChangeHandler(nil)
        timer?.invalidate()
        timer = nil
    }

    /// 履歴か設定が変わった
    static func changed() {
        guard timer == nil else { return }
        let timer = Timer(timeInterval: delay, repeats: false) { _ in fire() }
        timer.tolerance = delay / 5
        RunLoop.main.add(timer, forMode: .default)	// ドラッグ・メニュー・ダイアログの途中は待つ
        self.timer = timer
    }

    private static func fire() {
        timer = nil
        if isBusy() { changed() } else { save() }
    }
}
