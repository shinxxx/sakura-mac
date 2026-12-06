// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge

/// 第 72 步（差異表 26）：開く前の警告（原版 CLoadAgent::OnCheckLoad）。
/// 共通設定『ファイル』の「開こうとしたファイルが大きい場合に警告する」（bAlertIfLargeFile・nAlertFileSize MB）、
/// 「開こうとしたファイルが存在しないとき警告する」（bAlertIfFileNotExist）
extension SakuraDocument {
    /// 大きいファイルを開くか聞く（単体テストで差し替える。答えが「はい」なら true）
    static var askOpenLargeFile: (String) -> Bool = { message in
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = message
        alert.addButton(withTitle: L10n.tr("はい", comment: "MB_YESNO"))
        alert.addButton(withTitle: L10n.tr("いいえ", comment: "MB_YESNO"))
        return alert.runModal() == .alertFirstButtonReturn
    }

    /// 存在しないファイルの知らせ（単体テストで差し替える）
    static var showFileNotExist: (String) -> Void = { message in
        NSSound.beep()
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = message
        alert.runModal()
    }

    /// 開いてよいか（大きいファイルの警告で「いいえ」なら false）
    static func confirmOpenLargeFile(_ url: URL) -> Bool {
        guard GrepDialogController.commonBool("bAlertIfLargeFile") else { return true }
        let limit = GrepDialogController.commonInt("nAlertFileSize")
        guard let size = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? UInt64,
              (size >> 20) >= UInt64(max(0, limit)) else { return true }
        // STR_LOADAGENT_BIG_WARNING「'%s'\nファイルサイズが%dMB以上あります。開きますか？」
        let message = String(format: EditorTextView.printfToCocoa(EditorCore.resourceString(34308)), url.path, limit)
        return askOpenLargeFile(message)
    }

    /// 存在しないファイルを開くとき（原版：新しい文書として開き、保存したときに作る）
    static func alertFileNotExist(_ url: URL) {
        guard GrepDialogController.commonBool("bAlertIfFileNotExist") else { return }
        // STR_NOT_EXSIST_SAVE「%s\nというファイルは存在しません。…」
        showFileNotExist(String(format: EditorTextView.printfToCocoa(EditorCore.resourceString(34313)), url.path)
            .trimmingCharacters(in: .newlines))
    }

    /// 存在しないファイルの窓口（原版 CLoadAgent：ファイル名だけ持った新しい文書。保存するとそのファイルを作る）
    static func openNonexistent(_ url: URL) -> SakuraDocument {
        let document = SakuraDocument()
        document.fileURL = url
        document.fileType = "public.plain-text"
        NSDocumentController.shared.addDocument(document)
        document.makeWindowControllers()
        let type = EditorCore.typeIndex(ofExtension: url.pathExtension)
        if type >= 0, document.editor.changeTypeTemporarily(type) { document.editorWindowController?.textView.typeSettingsReloaded() }
        document.showWindows()
        alertFileNotExist(url)
        return document
    }
}
