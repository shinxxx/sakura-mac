// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge

/// 共通設定の窓口の左下「すべて初期設定に戻す…」（Mac 版独有。2026-12-16 用户要求）。
///
/// 原版にはこの機能がなく、sakura.ini を消して起動し直すのが初期化の方法。Mac 版では sakura.ini が
/// 沙盒の容器の奥にあって手で消しにくいので、同じことをボタン一つでする：
/// 1. 確認（何が初期設定に戻るか、今の設定をどこに保存するか）
/// 2. 設定の窓口と全部の文書を閉じる（変更した文書は保存を確認。キャンセルしたら何もしない）
/// 3. 今の sakura.ini を同じフォルダーに写して（sakura.ini.before-reset-日付-時刻）消す（核心库 EditorCore.resetAllSettings）
/// 4. sakura.ini の外にある設定も消す：
///    - App の設定（UserDefaults）：フォント、キーの方式、メニューバー表示（`appDefaultsKeys`）
///    - sakura.ini の隣の、履歴・設定で選んだファイル・フォルダーの権限（bookmarks.plist など）
/// 5. 起動し直す（起動し直すまで設定は書き出さない。起動すると設定ファイルがないので全部が初期値）
///
/// 初期設定に戻るのは今のプロファイルの設定だけ（ほかのプロファイルは別の設定一式なので触らない）。
/// マクロ用フォルダーの中のファイル（記録したキーマクロ等）は設定ではないので残す。
final class SettingsResetter: NSObject {
    static let shared = SettingsResetter()

    /// 窓口を閉じて初期設定に戻している途中（このとき最後の窓口が閉じても App を終わらせない）
    private(set) var isResetting = false

    /// sakura.ini の外にある App の設定（UserDefaults）の項目。ここにあるものを全部消す。
    /// Sources で UserDefaults に書く項目を増やしたらここにも足す（SettingsResetTests が Sources を調べて確かめる）
    static let appDefaultsKeys = [
        "NSAutomaticPeriodSubstitutionEnabled", "NSUserDictionaryReplacementItemsEnabled", "NSAutomaticSpellingCorrectionEnabled",
        "EditorFontName",				// 編集画面のフォント（EditorTextView）
        "EditorFontSize",
        "EditorFontMigratedFromMenlo13",	// 以前の既定のフォントからの移行の印（EditorTextView.migrateOldDefaultFont）
        KeyScheme.defaultsKey,			// キーの方式（Mac／Windows）
        WindowMenuBarSettings.defaultsKey,	// メニューバー表示
    ]

    // MARK: - 対話框など（単元测试・界面测试が差し替える）

    /// App の設定（UserDefaults）。測試では用户の設定に触らないよう別のものに差し替える
    static var defaults: UserDefaults = .standard

    /// 今の時刻（備份の名前）
    static var now: () -> Date = { Date() }

    /// 確認。続けるとき true
    static var confirm: (_ backup: String) -> Bool = { backup in
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = L10n.tr("すべての設定を初期設定に戻しますか?", comment: "すべて初期設定に戻す（Mac 版）")
        alert.informativeText = String(format: L10n.tr(
            "共通設定、キー割り当て、メインメニュー、ツールバー、カスタムメニュー、タイプ別設定、強調キーワード、マクロの登録、フォント、履歴（最近使ったファイルなど）を、すべてインストール直後の状態に戻します。\n\n現在の設定は次のファイルに保存します。\n%@\n\nSakura Note を再起動します。開いているファイルはすべて閉じます。",
            comment: "すべて初期設定に戻す（Mac 版）"), backup)
        // 取り消せない操作：Return では実行しない（キャンセルは Esc）
        let reset = alert.addButton(withTitle: L10n.tr("初期設定に戻して再起動", comment: "すべて初期設定に戻す（Mac 版）"))
        reset.hasDestructiveAction = true
        reset.keyEquivalent = ""
        // NSAlert が Esc を割り当てるのは題が「Cancel」のボタンだけなので、自分で割り当てる
        alert.addButton(withTitle: L10n.tr("キャンセル", comment: "メッセージボックス")).keyEquivalent = "\u{1b}"
        return alert.runModal() == .alertFirstButtonReturn
    }

    /// sakura.ini を備份して消す（核心库。インポート・初期化のあと再起動の前なら false）。単元测试が差し替える
    static var resetCore: (_ backup: String) -> Bool = { EditorCore.resetAllSettings(backupPath: $0) }

    /// エラーのメッセージ
    static var showError: (String) -> Void = { message in
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = message
        alert.addButton(withTitle: L10n.tr("OK", comment: "メッセージボックス"))
        alert.runModal()
    }

    // MARK: - 備份の名前

    /// 備份のファイル：sakura.ini の隣の「sakura.ini.before-reset-年月日-時分秒」。同じ名前があるときは末尾に -2、-3…
    static func backupPath(settingsPath: String = EditorCore.settingsFilePath, date: Date = now(),
                           exists: (String) -> Bool = { FileManager.default.fileExists(atPath: $0) }) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let base = settingsPath + ".before-reset-" + formatter.string(from: date)
        var path = base
        var n = 2
        while exists(path) {
            path = "\(base)-\(n)"
            n += 1
        }
        return path
    }

    // MARK: - 命令

    /// 共通設定の窓口の「すべて初期設定に戻す…」
    @objc func resetAllSettings(_ sender: Any?) {
        guard !isResetting, !SettingsImporter.shared.isImporting, EditorCore.isStarted else { return NSSound.beep() }
        let backup = Self.backupPath()
        guard Self.confirm(backup) else { return }

        isResetting = true
        // 設定の窓口：開いたままの変更は捨てる（キャンセルと同じ）
        CommonSettingsWindowController.shared?.cancel(nil)
        SettingsImporter.closeAllDocuments { [weak self] closedAll in
            guard let self else { return }
            guard closedAll else {
                self.isResetting = false
                return
            }
            self.finishReset(backup: backup)
        }
    }

    /// 窓口を全部閉じたあと：初期設定に戻して、起動し直す
    private func finishReset(backup: String) {
        guard Self.resetNow(backup: backup) else {
            isResetting = false
            Self.showError(String(format: L10n.tr("設定を初期設定に戻せませんでした。\n%@", comment: "すべて初期設定に戻す（Mac 版）"),
                                  EditorCore.settingsFilePath))
            return
        }
        SettingsImporter.relaunch()
    }

    /// 設定を全部消す（確認・窓口・再起動は別）。sakura.ini を備份して消せなかったら何も変えず false
    static func resetNow(backup: String) -> Bool {
        guard resetCore(backup) else { return false }
        // 履歴・設定で選んだファイル・フォルダーの権限（履歴も設定もなくなる）
        BookmarkStore.shared.removeAll()
        OpenFileRecords.remove()
        BookmarkStore.settingFiles.removeAll()
        FolderAccess.shared.store.removeAll()
        // App の設定
        for key in appDefaultsKeys { defaults.removeObject(forKey: key) }
        return true
    }
}
