// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge

/// 打开对话框加「文字コードセット」（第 30 步。原版 CDlgOpenFile::DoModalOpenDlg）。
///
/// 选了「自動選択」以外的编码时，用这个编码打开（不自动识别）。
/// 从 Finder 打开时与原版相同，自动识别。
/// 第 31 步：从「最近使ったファイル」打开（用上次的编码和书签的访问权限）、从「最近使ったフォルダー」打开对话框。
/// main.swift 在 App 启动前建立这个类的实例，它就成为 NSDocumentController.shared。
final class SakuraDocumentController: NSDocumentController {
    override func beginOpenPanel(_ openPanel: NSOpenPanel, forTypes inTypes: [String]?,
                                 completionHandler: @escaping (Int) -> Void) {
        let accessory = FileDialogAccessory(mode: .open, encoding: nextOpenPanelEncoding ?? ECEncodingAutoDetect, viewMode: nextOpenViewMode)
        nextOpenPanelEncoding = nil
        nextOpenViewMode = false
        openPanel.accessoryView = accessory.view
        openPanel.isAccessoryViewDisclosed = true
        // 「最近使ったフォルダー」から：そのフォルダーを開いた状態で表示する（第 31 步）
        if let directory = nextOpenPanelDirectory {
            openPanel.directoryURL = directory
            nextOpenPanelDirectory = nil
        } else if let directory = Self.initialOpenDirectory(current: currentDocument as? SakuraDocument) {
            openPanel.directoryURL = directory	// 第 72 步（差異表 25）
        }
        super.beginOpenPanel(openPanel, forTypes: inTypes) { result in
            if result == NSApplication.ModalResponse.OK.rawValue {
                for url in openPanel.urls {
                    let key = SakuraDocument.encodingKey(url)
                    if accessory.encoding != ECEncodingAutoDetect { SakuraDocument.requestedEncodings[key] = accessory.encoding }
                    if accessory.viewMode { SakuraDocument.requestedViewModes.insert(key) }	// 第 9 次全面测试（D82）
                }
            }
            completionHandler(result)
        }
    }

    /// 第 4 次全面重测：「開く」（F_FILEOPEN）。今の窓口が無題で未変更なら、選んだファイル（最初の 1 つ）をその窓口に読む
    /// （原版 CLoadAgent::OnCheckLoad・CEditDoc::IsAcceptLoad。ドロップ・マクロ FileOpen と同じ）。ほかは新しい窓口
    override func openDocument(_ sender: Any?) {
        let origin = currentDocument as? SakuraDocument
        beginOpenPanel { [weak self] urls in
            guard let self, let urls else { return }
            self.openChosenFiles(urls, from: origin)
        }
    }

    /// 「開く」で選んだファイルを開く。origin は「開く」を選んだときの窓口の文書。viewMode：ビューモードで開く（宏 FileOpen）
    func openChosenFiles(_ urls: [URL], from origin: SakuraDocument?, viewMode: Bool = false) {
        var others = urls
        if let document = origin, documents.contains(document), document.isAcceptLoad,
           let index = urls.firstIndex(where: { self.document(for: SakuraDocument.realFileURL($0)) == nil }) {
            document.replace(with: others.remove(at: index), viewMode: viewMode)
            document.showWindows()
        }
        if viewMode { SakuraDocument.requestedViewModes.formUnion(others.map(SakuraDocument.encodingKey)) }
        SequentialOpener.open(others) {}
    }

    /// 打开以后（已经打开的文件只是显示出来）去掉指定的编码，之后从别处打开时自动识别
    override func openDocument(withContentsOf url: URL, display displayDocument: Bool,
                               completionHandler: @escaping (NSDocument?, Bool, Error?) -> Void) {
        // 1.0.2：窓口が出るまで（completionHandler の中の処理も）は「最後の窓口が閉じた」で App を終わらせない
        LastWindowCheck.beginOpening()
        let completionHandler: (NSDocument?, Bool, Error?) -> Void = { document, alreadyOpen, error in
            defer { LastWindowCheck.endOpening() }
            completionHandler(document, alreadyOpen, error)
        }
        // 第 8 次全面测试（C30）：シンボリックリンク・エイリアスは指しているファイルを開く
        let given = url
        let url = SakuraDocument.linkTarget(given, parent: NSApp.mainWindow)
        if url != given {
            let from = SakuraDocument.encodingKey(given), to = SakuraDocument.encodingKey(url)
            if let encoding = SakuraDocument.requestedEncodings.removeValue(forKey: from) { SakuraDocument.requestedEncodings[to] = encoding }
            if SakuraDocument.requestedViewModes.remove(from) != nil { SakuraDocument.requestedViewModes.insert(to) }
        }
        // 性能第 5 步：いま読み込んでいる途中のファイルは重ねて開かない（読み込み中もほかの窓口を使えるようにしたため）
        if LongOperationProgress.loadingPaths.contains(SakuraDocument.encodingKey(url)) {
            SakuraDocument.clearRequests(SakuraDocument.encodingKey(url))
            completionHandler(nil, false, CocoaError(.userCancelled))
            return
        }
        // 第 72 步（差異表 26）：大きいファイルの警告（原版 CLoadAgent::OnCheckLoad。既に開いているファイルは聞かない）
        // 設定を先に見る：document(for:) は、開いている文書を全部調べる（1.0.2）
        if Ini.common.bool("bAlertIfLargeFile"), document(for: url) == nil, !SakuraDocument.confirmOpenLargeFile(url) {
            // 第 8 次全面测试（C3）：「開く」で指定した文字コードを残さない（次に Finder から開くと、前の指定で文字化けした）
            SakuraDocument.clearRequests(SakuraDocument.encodingKey(url))
            completionHandler(nil, false, CocoaError(.userCancelled))
            return
        }
        // 第 72 步（差異表 28）：Finder・open コマンドから開くファイルは、設定により新しいウインドウ（新しいグループ）で開く
        // （原版 CControlTray の OpenNewEditor(..., m_bNewWindow)）
        let external = opensInNewGroup(url)
        if external { TabGroup.model.newGroupForNextWindow = true }
        let key = SakuraDocument.encodingKey(url)
        // 第 63 步：起動のときに Finder・open から開いたファイルにもコマンドライン引数の指定を使う（引数のファイルは LaunchOptions が使う）
        let launchFile = LaunchOptions.isLaunching && !LaunchOptions.openingOwnFile && LaunchOptions.current.hasFileOptions
        if launchFile && LaunchOptions.current.charCode != 99 && SakuraDocument.requestedEncodings[key] == nil {
            SakuraDocument.requestedEncodings[key] = EditorEncoding(LaunchOptions.current.charCode)
        }
        let requested = SakuraDocument.requestedEncodings[key]
        super.openDocument(withContentsOf: url, display: displayDocument) { document, alreadyOpen, error in
            SakuraDocument.clearRequests(key)
            if external {
                TabGroup.sync()
                TabGroup.model.newGroupForNextWindow = false
            }
            if launchFile, let view = (document as? SakuraDocument)?.editorWindowController?.textView {
                LaunchOptions.apply(to: view, isNew: !alreadyOpen)
            }
            completionHandler(document, alreadyOpen, error)
            // 第 9 次全面测试（D81）：もう開いているファイルを違う文字コードで開こうとした（原版 CShareData::ActiveAlreadyOpenedWindow）
            if alreadyOpen, let requested { (document as? SakuraDocument)?.warnOtherEncoding(requested) }
        }
    }

    /// 文書を閉じた：AppKit に「最後の窓口が閉じた」と聞かれていたら、もう一度判断する（1.0.2、LastWindowCheck.swift）
    override func removeDocument(_ document: NSDocument) {
        super.removeDocument(document)
        LastWindowCheck.documentRemoved()
    }

    /// 文書の一覧（開いた順：並べて表示する順、終了したときに「最近使ったファイル」に書く順）の最後へ（SequentialOpener が先に出した最後のファイル）
    func moveToLast(_ document: NSDocument) {
        super.removeDocument(document)
        addDocument(document)
    }

    /// 前回の窓口の復元（システム設定で「App を終了するときにウインドウを閉じる」がオフのとき）も同じ（1.0.2）
    override func reopenDocument(for urlOrNil: URL?, withContentsOf contentsURL: URL, display displayDocument: Bool,
                                 completionHandler: @escaping (NSDocument?, Bool, Error?) -> Void) {
        LastWindowCheck.beginOpening()
        super.reopenDocument(for: urlOrNil, withContentsOf: contentsURL, display: displayDocument) { document, alreadyOpen, error in
            defer { LastWindowCheck.endOpening() }
            if !displayDocument, !alreadyOpen, let document = document as? SakuraDocument { HiddenTabs.macOSRestored(document) }
            completionHandler(document, alreadyOpen, error)
        }
    }

    /// 第 72 步（差異表 28）：このファイルを新しいウインドウ（新しいグループ）で開くか（原版 CControlTray の OpenNewEditor(..., m_bNewWindow)）。
    /// 外から開く、まだ開いていない、まとめて表示、共通設定『タブバー』の「外部から起動するときは新しいウインドウで開く」
    func opensInNewGroup(_ url: URL) -> Bool {
        Self.isExternalOpen && document(for: url) == nil && TabGroup.isGrouping && Ini.common.bool("bNewWindow")
    }

    /// 外（Finder・open コマンド・ほかの App）からの「書類を開く」の Apple イベントを処理中か。単体テストで差し替える
    static var externalOpenOverride: Bool?
    static var isExternalOpen: Bool {
        if let value = externalOpenOverride { return value }
        return NSAppleEventManager.shared().currentAppleEvent?.eventID == AEEventID(0x6F64_6F63)	// kAEOpenDocuments 'odoc'
    }

    /// 第 72 步（差異表 25）：開くダイアログの最初のフォルダー（原版：カレントディレクトリ。ファイルがあればそのフォルダー、
    /// 無題なら共通設定『編集』の「ファイルダイアログの初期位置」（CEditDoc::SetCurDirNotitle：0 カレント、1 最近使ったフォルダー、2 指定フォルダー））。
    /// nil は macOS の既定（前に開いたフォルダー）
    static func initialOpenDirectory(current: SakuraDocument?) -> URL? {
        if let file = current?.fileURL { return file.deletingLastPathComponent() }
        let fileManager = FileManager.default
        func isFolder(_ path: String) -> Bool {
            var isDirectory: ObjCBool = false
            return fileManager.fileExists(atPath: path, isDirectory: &isDirectory) && isDirectory.boolValue
        }
        switch Ini.common.int("eOpenDialogDir", default: 0) {
        case 1:
            guard let path = EditorCore.recentFolders.map(\.path).first(where: isFolder) else { return nil }
            return URL(fileURLWithPath: path, isDirectory: true)
        case 2:
            let expanded = Self.openDialogSelectedFolder(Ini.common.string("szOpenDialogSelDir", default: ""))
            guard !expanded.isEmpty, isFolder(expanded) else { return nil }
            return URL(fileURLWithPath: expanded, isDirectory: true)
        default:
            return nil
        }
    }

    /// 「指定フォルダー」のパス（原版 CEditDoc::GetDefaultOpenDir：ExpandMetaToFolder で %Personal% 等を展開）。
    /// 第 113 步：原版の既定「%Personal%\」がそのままでは開けなかった。Windows の区切り「\」で終わるものも使えるように
    static func openDialogSelectedFolder(_ setting: String) -> String {
        var path = EditorCore.expandMetaToFolder(setting)
        if path.isEmpty { path = setting }
        // Windows 版から取り込んだ「%Personal%\Projects\」のような中の「\」も Mac の区切りに
        path = path.replacingOccurrences(of: "\\", with: "/")
        while path.count > 1 && (path.hasSuffix("\\") || path.hasSuffix("/")) { path.removeLast() }
        return (path as NSString).expandingTildeInPath
    }

    // MARK: - 最近使ったファイル／フォルダー（第 31 步。原版 CEditWnd::OnCommand 的 IDM_SELMRU、IDM_SELOPENFOLDER）

    /// 下一次打开对话框最初显示的文件夹
    var nextOpenPanelDirectory: URL?
    /// 宏 FileOpen でファイル名が空のとき：次の「開く」で最初に選んである文字コードと、ビューモードで開くか（第 8 次全面测试 C14）
    var nextOpenPanelEncoding: EditorEncoding?
    var nextOpenViewMode = false

    /// 从历史打开文件：用上次的编码（原版 SLoadInfo(m_szPath, m_nCharCode)），用书签取回沙盒的访问权限
    /// quiet：窓口の復元。窓口を作らないで開き、開けなくてもエラーを出さない（macOS も、開けない窓口は何も言わずに飛ばす）
    func openRecentFile(path: String, quiet: Bool = false, completion: ((SakuraDocument?) -> Void)? = nil) {
        let original = URL(fileURLWithPath: path)
        let scoped = BookmarkStore.shared.resolve(path: path, mounting: !quiet)
        let accessing = scoped?.startAccessingSecurityScopedResource() ?? false
        // 书签解析出来的路径可能是符号链接的另一边（/var → /private/var）。同一个文件时用历史里的路径打开，
        // 历史（上次的编码、光标）才对得上。文件被移动过时用书签找到的地方
        let url: URL
        if let scoped, scoped.resolvingSymlinksInPath().path != original.resolvingSymlinksInPath().path {
            url = scoped
        } else {
            url = original
        }
        if let encoding = EditorCore.recentFile(path: path)?.encoding ?? OpenFileRecords.encoding(path) {
            SakuraDocument.requestedEncodings[SakuraDocument.encodingKey(url)] = encoding
        }
        openDocument(withContentsOf: url, display: !quiet) { document, alreadyOpen, error in
            if accessing, let scoped {
                if let document = document as? SakuraDocument, !alreadyOpen {
                    document.holdSecurityScope(scoped)	// 关闭时还回去
                } else {
                    scoped.stopAccessingSecurityScopedResource()
                }
            }
            if let error, !quiet {
                NSApp.presentError(error)
            }
            completion?(document as? SakuraDocument)
        }
    }

    /// 窓口の復元で、まとめて隠れていたタブのファイル（HiddenTabs.waiting）を順に開く。窓口は opened で作る。
    /// なくなった・開けないファイルと、戻している間にユーザーが開いたファイルは飛ばす
    func reopenHiddenTabs(opened: @escaping (String, SakuraDocument) -> Void, completion: @escaping () -> Void) {
        guard let path = HiddenTabs.waiting.first else { return completion() }
        let next = {
            // 間に画面を描いて、届いた入力・開くファイルを先に：続けて開くと、200 個を戻す間、打った字が 2 秒以上出なかった。
            // 読み込みの途中で終了したとき（取り消してから終わる）は、まだ waiting に残っている
            afterDrawing {
                HiddenTabs.whenNothingIsOpening {
                    if HiddenTabs.waiting.first == path { HiddenTabs.waiting.removeFirst() }	// まとめて閉じたら、もうない（HiddenTabs.willClose）
                    self.reopenHiddenTabs(opened: opened, completion: completion)
                }
            }
        }
        guard document(for: URL(fileURLWithPath: path)) == nil,
              FileManager.default.fileExists(atPath: path) || BookmarkStore.shared.bookmark(forPath: path) != nil else { return next() }
        // 1.0.2（卡死测试）：外れているネットワークのボリュームには、先に裏でつなぐ。openRecentFile の中でつなぎに行くと、つながらないサーバーのとき、
        // 起動した後、1 つのファイルごとに何十秒も画面が止まった
        BookmarkStore.shared.connect(path: path) { _ in
            HiddenTabs.whenNotClosing {
                guard HiddenTabs.waiting.contains(path) else { return next() }	// その間に、まとめて閉じた
                self.openRecentFile(path: path, quiet: true) { document in
                    HiddenTabs.whenNotClosing {
                        // その間に、ほかの文書と一緒に閉じたかもしれない（「編集の全終了」。途中でやめた）
                        if let document, self.documents.contains(document) {
                            if HiddenTabs.waiting.contains(path) { opened(path, document) } else if document.windowControllers.isEmpty { document.close() }
                        }
                        next()
                    }
                }
            }
        }
    }

    /// 从历史的文件夹打开：在那个文件夹打开「開く」对话框
    func openRecentFolder(path: String) {
        nextOpenPanelDirectory = URL(fileURLWithPath: path, isDirectory: true)
        openDocument(nil)
    }
}
