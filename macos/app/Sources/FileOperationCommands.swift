// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge

/// 第 59 步：文件操作（原版 CViewCommander_File.cpp）。
///
/// 同名のC/C++ヘッダー(ソース)を開く（Command_OPEN_HfromtoC → CEditView::OPEN_ExtFromtoExt）、
/// ブラウズ（Command_BROWSE：ShellExecute → Mac 是默认浏览器）、ファイルの場所を開く（Command_OPEN_FOLDER_IN_EXPLORER：
/// explorer /select → 在访达中显示）、編集の全終了（Command_EXITALLEDITORS：CControlTray::CloseAllEditor）。
extension EditorTextView {
    /// 功能编号（Funccode_x.hsrc）
    enum FileOperationCode {
        static let openHfromtoC = 30162, browse = 30180, exitAllEditors = 30194, openFolderInExplorer = 30196
    }

    /// 原版 Command_OPEN_HHPP・Command_OPEN_CCPP 的扩展名
    static let sourceExtensions = ["c", "cpp", "cxx", "cc", "cp", "c++"]
    static let headerExtensions = ["h", "hpp", "hxx", "hh", "hp", "h++"]

    // MARK: - 同名のC/C++ヘッダー(ソース)を開く

    /// 開く対象のファイル（原版 OPEN_ExtFromtoExt：処理対象の拡張子なら、同じフォルダーの同名で開く対象の拡張子のファイルを順に探す）。
    /// exists はファイルがあるか（単体テストで差し替える）。見つからなければ nil
    static func counterpartPath(of path: String, exists: (String) -> Bool = { FileManager.default.fileExists(atPath: $0) }) -> String? {
        guard !path.isEmpty else { return nil }
        let ns = path as NSString
        let ext = ns.pathExtension
        let base = ns.deletingPathExtension
        // Command_OPEN_HfromtoC：先にソース→ヘッダー（OPEN_HHPP）、次にヘッダー→ソース（OPEN_CCPP）
        for (fileExt, openExt) in [(sourceExtensions, headerExtensions), (headerExtensions, sourceExtensions)] {
            guard fileExt.contains(where: { $0.caseInsensitiveCompare(ext) == .orderedSame }) else { continue }	// CheckEXT（大文字小文字を区別しない）
            if let found = openExt.lazy.map({ base + "." + $0 }).first(where: exists) { return found }
            return nil	// 処理対象の拡張子で、開く対象がない（OPEN_HHPP が FALSE → OPEN_CCPP は拡張子が合わない）
        }
        return nil
    }

    /// 沙盒：同じフォルダーのファイルを調べるための許可（タグジャンプと同じ FolderAccess）。
    /// 許可がなくて調べられないとき true（メニューは使えるようにして、実行時に許可を求める）
    private func cannotCheckFolder(of path: String) -> Bool {
        let folder = (path as NSString).deletingLastPathComponent
        return !FolderAccess.shared.startAccess(path: folder) && !FolderAccess.doesNotExist(folder)
    }

    /// ファイル > 同名のC/C++ヘッダー(ソース)を開く（F_OPEN_HfromtoC）。開いていればその窓口を前に出す。
    /// 開いたら（開いている窓口に移ったら）タグジャンプバックで戻れる（原版 PushTagJump）
    @objc func openHfromtoC(_ sender: Any?) {
        let path = document.path
        let ext = (path as NSString).pathExtension
        guard !path.isEmpty, (Self.sourceExtensions + Self.headerExtensions).contains(where: { $0.caseInsensitiveCompare(ext) == .orderedSame }) else {
            Self.beep()
            return
        }
        if cannotCheckFolder(of: path) {
            let folder = (path as NSString).deletingLastPathComponent
            guard FolderAccess.shared.ensureAccess(paths: [folder], parent: window, message: L10n.tr(
                "「%@」の同名のヘッダー・ソースを開くには、このフォルダーへのアクセスを許可してください。", comment: "同名のC/C++ヘッダー(ソース)を開くのフォルダーの許可")) else { return }
        }
        guard let target = Self.counterpartPath(of: path) else {
            Self.beep()
            return
        }
        let url = URL(fileURLWithPath: target)
        let origin = caret
        if let opened = Self.openDocuments().first(where: { $0.fileURL?.standardizedFileURL.path == url.standardizedFileURL.path }) as? SakuraDocument,
           let view = opened.editorWindowController?.textView {
            TagJumpStack.push(self, origin)
            view.window?.makeKeyAndOrderFront(nil)	// アクティブにする
            return
        }
        // 文字コードはこのファイルに合わせる（原版 sLoadInfo.eCharCode = GetDocumentEncoding()）
        SakuraDocument.requestedEncodings[SakuraDocument.encodingKey(url)] = document.encoding
        let selfView = self
        Self.openForTagJump(url) { document, error in
            guard let view = (document as? SakuraDocument)?.editorWindowController?.textView else {
                if let error { NSApp.presentError(error) }
                return
            }
            TagJumpStack.push(selfView, origin)
            view.window?.makeKeyAndOrderFront(nil)
        }
    }

    // MARK: - ブラウズ・ファイルの場所を開く

    /// 既定のブラウザー（単体テスト・界面测试で差し替える）。nil なら既定のアプリで開く
    static var browserURL: () -> URL? = {
        NSWorkspace.shared.urlForApplication(toOpen: URL(string: "https://www.example.com")!)
    }
    /// ファイルをアプリで開く（単体テストで差し替える）
    static var openFileWithApplication: (URL, URL?) -> Void = { file, app in
        guard let app else {
            NSWorkspace.shared.open(file)
            return
        }
        NSWorkspace.shared.open([file], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration()) { _, error in
            if error != nil {
                DispatchQueue.main.async { EditorTextView.beep() }
            }
        }
    }
    /// 访达で選択して表示する（単体テストで差し替える）
    static var revealInFinder: (URL) -> Void = { url in
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    /// ファイル > ブラウズ（F_BROWSE）：このファイルを既定のブラウザーで開く（原版 ShellExecuteEx は関連付けのアプリ）。無題はビープ
    @objc func browse(_ sender: Any?) {
        let path = document.path
        guard !path.isEmpty else {
            Self.beep()
            return
        }
        Self.openFileWithApplication(URL(fileURLWithPath: path), Self.browserURL())
    }

    /// ファイル > ファイルの場所を開く（F_OPEN_FOLDER_IN_EXPLORER）：访达でこのファイルを選んで表示。無題はビープ
    @objc func openFolderInFinder(_ sender: Any?) {
        let path = document.path
        guard !path.isEmpty else {
            Self.beep()
            return
        }
        Self.revealInFinder(URL(fileURLWithPath: path))
    }

    // MARK: - 編集の全終了

    /// 確認（原版 MYMESSAGEBOX MB_YESNO | MB_ICONQUESTION の STR_ERR_CSHAREDATA19）。単体テストで差し替える
    static var confirmCloseAll: (String) -> Bool = { message in
        let alert = NSAlert()
        alert.messageText = AboutPanel.appName
        alert.informativeText = message
        alert.addButton(withTitle: L10n.tr("はい", comment: "MB_YESNO"))
        alert.addButton(withTitle: L10n.tr("いいえ", comment: "MB_YESNO"))
        return alert.runModal() == .alertFirstButtonReturn
    }
    /// 全部の文書を閉じる（単体テストで差し替える）。変更のある文書は保存を問い合わせる。キャンセルでそこで止まる
    static var closeAllDocuments: () -> Void = {
        // 第 72 步（差異表 28）：全終了では最後のタブを閉じても(無題)を残さない（原版 PM_CLOSE_EXIT）
        TabGroup.suppressRetainEmpty = true
        NSDocumentController.shared.closeAllDocuments(withDelegate: CloseAllDone.shared,
                                                      didCloseAllSelector: #selector(CloseAllDone.documentController(_:didCloseAll:contextInfo:)),
                                                      contextInfo: nil)
    }

    /// ファイル > 編集の全終了（F_EXITALLEDITORS）：全部の窓口を閉じる。
    /// 原版は全部の編集ウィンドウを閉じる（タスクトレイに常駐しなければコントロールプロセスも終わる）。Mac 版は常駐しないので、
    /// 最後の窓口を閉じたときと同じく App も終わる（AppDelegate.applicationShouldTerminateAfterLastWindowClosed）。
    /// 変更のある文書の保存でキャンセルすれば、そこで止まって App は残る
    @objc func exitAllEditors(_ sender: Any?) {
        // [すべて閉じる]で他に編集用のウィンドウがあれば確認する（共通設定『全般』の「すべて閉じる」確認）
        let count = Self.openDocuments().count
        if count > 1, Ini.common.bool("bCloseAllConfirm") {
            guard Self.confirmCloseAll(EditorCore.resourceString(34656)) else { return }	// STR_ERR_CSHAREDATA19
        }
        SequentialOpener.willClose(nil, from: nil)
        Self.closeAllDocuments()
    }

    /// メニュー（原版 IsFuncEnable：ファイル名があるとき。同名のヘッダー(ソース)はファイルがあるとき）
    func validateFileOperationMenuItem(_ menuItem: NSMenuItem) -> Bool? {
        switch menuItem.action {
        case #selector(openHfromtoC(_:)):
            let path = document.path
            guard !path.isEmpty else { return false }
            // 沙盒で同じフォルダーを読めないときはあるか分からないので使えるようにする（実行時に許可を求める）
            if cannotCheckFolder(of: path) {
                let ext = (path as NSString).pathExtension
                return (Self.sourceExtensions + Self.headerExtensions).contains { $0.caseInsensitiveCompare(ext) == .orderedSame }
            }
            return Self.counterpartPath(of: path) != nil
        case #selector(browse(_:)), #selector(openFolderInFinder(_:)):
            return !document.path.isEmpty
        case #selector(exitAllEditors(_:)):
            return true
        default:
            return nil
        }
    }
}

/// 全部の文書を閉じ終わった（キャンセルを含む）
final class CloseAllDone: NSObject {
    static let shared = CloseAllDone()
    @objc func documentController(_ controller: NSDocumentController, didCloseAll: Bool, contextInfo: UnsafeMutableRawPointer?) {
        TabGroup.suppressRetainEmpty = false
    }
}
