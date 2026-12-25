// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge

/// 起動に続けて失敗したとき、設定を初期値にして起動できるようにする（Mac 版独有。第 8 次全面测试 D5）。
///
/// 設定ファイル（sakura.ini）が壊れていて起動の途中で落ちると、何度起動しても落ちて、直す方法がない
/// （沙盒の App の設定ファイルは容器の奥にあり、手で消しにくい）。
/// 起動を始めるとき、設定ファイルの隣の小さいファイル（sakura.ini.starting）に「続けて何回起動を始めたか」を書き、
/// 起動して少したったら（正しく終えたときも）消す。残っていたら前回の起動は途中で終わっている。
/// 続けて `limit` 回残っていたら、設定を初期値にするか聞く。今の設定ファイルは消さず、名前を変えて残す。
/// `open -n` で続けていくつも起動したときは、前の App がまだ起動の途中なだけなので、数えない（書いた App の番号も書いておく）
enum StartGuard {
    /// 続けてこの回数失敗したら聞く
    static let limit = 2
    /// 起動の処理が終わってから、無事に起動したとみなすまでの秒数
    static let settleTime: TimeInterval = 2

    /// 聞く。設定を初期値にするとき true（単元测试が差し替える）
    static var askReset: (_ backup: String) -> Bool = { backup in
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = L10n.tr("Sakura Note が続けて起動の途中で終了しました。設定を初期設定に戻して起動しますか?", comment: "続けて起動に失敗したとき（Mac 版）")
        alert.informativeText = String(format: L10n.tr(
            "設定ファイルが壊れている可能性があります。初期設定に戻すと起動できることがあります。\n\n現在の設定ファイルは消さずに、次の名前で残します。\n%@", comment: "続けて起動に失敗したとき（Mac 版）"), backup)
        alert.addButton(withTitle: L10n.tr("初期設定に戻して起動", comment: "続けて起動に失敗したとき（Mac 版）"))
        // NSAlert が Esc を割り当てるのは題が「Cancel」のボタンだけなので、自分で割り当てる
        alert.addButton(withTitle: L10n.tr("そのまま起動", comment: "続けて起動に失敗したとき（Mac 版）")).keyEquivalent = "\u{1b}"
        NSApp.activate(ignoringOtherApps: true)
        return alert.runModal() == .alertFirstButtonReturn
    }

    /// その番号の Sakura Note が今動いているか（単元测试が差し替える）
    static var isRunning: (_ process: pid_t) -> Bool = { process in
        process != getpid() && NSRunningApplication(processIdentifier: process)?.bundleIdentifier == Bundle.main.bundleIdentifier
    }

    /// 回数を書いたファイル（今の起動の分。無事に起動したら消す）
    private static var countFile: String?

    static func countPath(settingsPath: String) -> String { settingsPath + ".starting" }

    /// ファイルの中身：回数と、書いた App の番号（プロセス ID）
    private static func record(settingsPath: String) -> [Int?] {
        guard let text = try? String(contentsOfFile: countPath(settingsPath: settingsPath), encoding: .utf8) else { return [] }
        let fields = text.split(whereSeparator: \.isWhitespace).map { Int($0) }
        return fields.isEmpty ? [nil] : fields
    }

    /// 続けて途中で終わった起動の回数
    static func failedStarts(settingsPath: String) -> Int {
        guard let count = record(settingsPath: settingsPath).first else { return 0 }
        return max(0, count ?? 1)
    }

    static func write(failedStarts count: Int, settingsPath: String, process: pid_t = getpid()) {
        try? "\(count) \(process)".write(toFile: countPath(settingsPath: settingsPath), atomically: false, encoding: .utf8)
    }

    /// 核心库の起動の前。asks が false のときは聞かない（標準出力に書く Grep：画面を使わないで動かしている）
    static func begin(settingsPath: String = EditorCore.settingsFilePath, asks: Bool = true) {
        // 設定ファイルがない（初めての起動、利用者が自分で消した後など）：壊れた設定で落ちることはない。前の回数も忘れる
        guard FileManager.default.fileExists(atPath: settingsPath) else {
            try? FileManager.default.removeItem(atPath: countPath(settingsPath: settingsPath))
            return
        }
        // 別の Sakura Note が起動の途中：その記録はそのまま残す
        if let process = record(settingsPath: settingsPath).dropFirst().first.flatMap({ $0 }), let process = pid_t(exactly: process), isRunning(process) { return }
        var failed = failedStarts(settingsPath: settingsPath)
        if failed >= limit, asks {
            let backup = SettingsResetter.backupPath(settingsPath: settingsPath)
            if askReset(backup), (try? FileManager.default.moveItem(atPath: settingsPath, toPath: backup)) != nil { failed = 0 }
        }
        write(failedStarts: failed + 1, settingsPath: settingsPath)
        countFile = countPath(settingsPath: settingsPath)
    }

    /// 起動の処理が終わった：少したっても落ちなければ、無事に起動した
    static func launched() {
        guard countFile != nil else { return }
        let timer = Timer(timeInterval: settleTime, repeats: false) { _ in finished() }
        RunLoop.main.add(timer, forMode: .common)	// ダイアログを開いているときも
    }

    /// 無事に起動した・正しく終えた
    static func finished() {
        guard let file = countFile else { return }
        countFile = nil
        try? FileManager.default.removeItem(atPath: file)
    }
}
