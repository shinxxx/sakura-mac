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
        window?.bringToUser()	// 続けて打てるように手前へ（原版 CEditWnd::OnDropFiles）
    }

    /// ファイルを開く（原版 CEditWnd::OnDropFiles）
    func openDroppedFiles(_ urls: [URL]) {
        let closeAndOpen = Ini.common.bool("bDropFileAndClose")
        var files = urls
        if closeAndOpen { files = Array(files.prefix(1)) }	// ファイルをドロップしたときは閉じて開く
        let maxCount = Ini.common.int("nDropFileNumMax", default: 0)
        if maxCount > 0 && files.count > maxCount { files = Array(files.prefix(maxCount)) }	// 一度にドロップ可能なファイル数
        window?.bringToUser()	// Finder が手前のままだと「開く」ダイアログが後ろに隠れる（原版も先に無条件でアクティブ化する）
        openDropped(files[...], closeAndOpen: closeAndOpen)
    }

    /// 落とされたものを順に開く。フォルダーなら、そこを開いた「開く」ダイアログで選んだファイル（最初の 1 つはファイルを落としたのと同じ、
    /// ほかは新しい窓口。原版 CLoadAgent::OnCheckLoad。第 8 次全面测试 D29）。残りはダイアログが閉じてから
    private func openDropped(_ files: ArraySlice<URL>, closeAndOpen: Bool) {
        var rest = files
        while let url = rest.popFirst() {
            guard Self.isDroppedFolder(url) else {
                openDroppedFile(url, closeAndOpen: closeAndOpen)
                continue
            }
            Self.chooseFilesInFolder(url) { [weak self] chosen in
                guard let self else { return }
                for (index, file) in (chosen ?? []).enumerated() {
                    if index == 0 { self.openDroppedFile(file, closeAndOpen: closeAndOpen) } else { Self.openInNewWindow(file) }
                }
                self.openDropped(rest, closeAndOpen: closeAndOpen)
            }
            return
        }
    }

    private func openDroppedFile(_ url: URL, closeAndOpen: Bool) {
        if NSDocumentController.shared.document(for: SakuraDocument.realFileURL(url)) == nil, let document = sakuraDocument {
            if document.isAcceptLoad {
                document.replace(with: url)	// 変更がなく読み込んでいない窓口には読む
                return
            }
            if closeAndOpen {
                document.confirmClose { document.replace(with: url) }
                return
            }
        }
        Self.openInNewWindow(url)
    }

    /// 新しい窓口に開く（もう開いていればその窓口を出す）。単体テストで差し替える
    static var openInNewWindow: (URL) -> Void = { url in
        NSDocumentController.shared.openDocument(withContentsOf: url, display: true) { _, _, error in
            if let error { NSApp.presentError(error) }
        }
    }

    /// フォルダーか（.app や .rtfd のようなパッケージは Finder でファイルに見えるので、フォルダーにはしない）
    static func isDroppedFolder(_ url: URL) -> Bool {
        let values = try? url.resolvingSymlinksInPath().resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
        return values?.isDirectory == true && values?.isPackage != true
    }

    /// フォルダーを開いた「開く」ダイアログでファイルを選ぶ（やめたら nil）。単体テストで差し替える
    static var chooseFilesInFolder: (URL, @escaping ([URL]?) -> Void) -> Void = { folder, completion in
        whenActive(deadline: Date().addingTimeInterval(1)) {
            let controller = NSDocumentController.shared
            (controller as? SakuraDocumentController)?.nextOpenPanelDirectory = folder
            controller.beginOpenPanel(completionHandler: completion)
        }
    }

    /// App が手前に来てから action（deadline を過ぎたら待たない）。来る前にダイアログを出すと、前に使っていた窓口がその上に重なる
    private static func whenActive(deadline: Date, _ action: @escaping () -> Void) {
        if NSApp.isActive || Date() >= deadline { return DispatchQueue.main.async(execute: action) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { whenActive(deadline: deadline, action) }
    }
}
