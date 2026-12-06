// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge

/// 第 72 步（差異表 35・27）：編集画面にファイルをドロップしたとき（原版 CEditView::OnDropFiles・DropFiles、CEditWnd::OnDropFiles）。
/// メニューで「パス名貼り付け」「ファイル名貼り付け」「ファイルを開く」「キャンセル」を選ぶ。
/// 開くときは共通設定『ファイル』の「ファイルのドロップは「閉じて開く」にする」「一度にドロップ可能なファイル数」に従う
extension EditorTextView {
    /// メニューの項目（原版の ID：100 パス名、101 ファイル名、110 開く、IDCANCEL）
    enum DropFileChoice: Int {
        case path = 100, fileName = 101, open = 110, cancel = 2
    }

    /// 原版の文字列（STR_VIEW_MOUSE_MENU_PATH・FILE・OPEN・CANCEL）
    static let dropMenuStrings: [(DropFileChoice, Int)] = [(.path, 34429), (.fileName, 34430), (.open, 34431), (.cancel, 34432)]

    /// Mac のメニューの文字（「&」を取る）
    static func dropMenuTitle(_ id: Int) -> String {
        EditorCore.resourceString(id).replacingOccurrences(of: "&", with: "")
    }

    /// メニューを出して選んだ項目を返す。単体テストで差し替える
    static var chooseDropFileAction: (EditorTextView, NSPoint) -> DropFileChoice = { view, point in
        let menu = NSMenu()
        menu.autoenablesItems = false
        final class Receiver: NSObject {
            var choice = DropFileChoice.cancel
            @objc func choose(_ sender: NSMenuItem) { choice = DropFileChoice(rawValue: sender.tag) ?? .cancel }
        }
        let receiver = Receiver()
        for (index, (choice, id)) in dropMenuStrings.enumerated() {
            if index == 2 || index == 3 { menu.addItem(.separator()) }	// 原版：ファイル名の後と開くの後に区切線
            let item = NSMenuItem(title: dropMenuTitle(id), action: #selector(Receiver.choose(_:)), keyEquivalent: "")
            item.target = receiver
            item.tag = choice.rawValue
            menu.addItem(item)
        }
        menu.popUp(positioning: nil, at: point, in: view)
        return receiver.choice
    }

    /// ドロップされたファイル
    func dropFiles(_ urls: [URL], at point: NSPoint) {
        switch Self.chooseDropFileAction(self, point) {
        case .path: dropFileNames(urls.map(\.path), at: point)
        case .fileName: dropFileNames(urls.map(\.lastPathComponent), at: point)
        case .open: openDroppedFiles(urls)
        case .cancel: break
        }
    }

    /// パス名・ファイル名を貼り付ける（原版 DropFiles → DropText：ドロップした位置に入れて、入れた文字を選択する）
    private func dropFileNames(_ names: [String], at point: NSPoint) {
        guard isDocumentEditable, !hasMarkedText() else { NSSound.beep(); return }
        let text = names.joined(separator: EditorCore.text(ofEol: document.newLineEol))
        clearSelection()
        let at = position(at: point)
        var end = EditorPosition()
        guard document.replace(EditorRange(from: at, to: at), with: text, newEnd: &end) == .success else { return }
        textChanged()
        setSelection(from: at, to: end)
    }

    /// ファイルを開く（原版 CEditWnd::OnDropFiles）
    func openDroppedFiles(_ urls: [URL]) {
        let closeAndOpen = GrepDialogController.commonBool("bDropFileAndClose")
        var files = urls
        if closeAndOpen { files = Array(files.prefix(1)) }	// ファイルをドロップしたときは閉じて開く
        let maxCount = GrepDialogController.commonInt("nDropFileNumMax")
        if maxCount > 0 && files.count > maxCount { files = Array(files.prefix(maxCount)) }	// 一度にドロップ可能なファイル数
        window?.makeKeyAndOrderFront(nil)
        for url in files {
            if NSDocumentController.shared.document(for: SakuraDocument.realFileURL(url)) == nil, let document = sakuraDocument {
                if document.isAcceptLoad {
                    document.replace(with: url)	// 変更がなく読み込んでいない窓口には読む
                    continue
                }
                if closeAndOpen {
                    document.confirmClose { document.replace(with: url) }
                    continue
                }
            }
            NSDocumentController.shared.openDocument(withContentsOf: url, display: true) { _, _, error in
                if let error { NSApp.presentError(error) }
            }
        }
    }
}
