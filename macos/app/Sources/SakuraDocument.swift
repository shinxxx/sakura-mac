// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge

/// 一个文件（第 26 步：窗口框架）。
///
/// 用 AppKit 的 NSDocument 管理多窗口：打开、新建、同一文件不重复打开、关闭时询问保存、
/// 「最近使用的文件」、Finder 的「打开方式」都交给 NSDocumentController。
/// 内容本身在核心库的文档（EditorDocument）里，读写也用核心库（编码识别、BOM、换行符与原版相同）。
/// 打开、保存对话框里可以选编码、BOM、换行符（第 30 步，FileDialogAccessory）。
/// 打开、保存、关闭时登记到原版的「最近使ったファイル」，并记下沙盒的访问权限（第 31 步）。
///
/// 原版是一个编辑窗口一个进程（CNormalProcess），Mac 版所有窗口在同一个进程里。
@objc(SakuraDocument)
final class SakuraDocument: NSDocument {
    private(set) var editor: EditorDocument

    override init() {
        // 核心库在 App 启动时（applicationWillFinishLaunching）已经启动
        guard let editor = EditorDocument() else {
            fatalError("Sakura core is not started")
        }
        self.editor = editor
        super.init()
    }

    // 原版没有自动保存到原文件和版本浏览，保存只在用户操作时进行（第 46 步的「自動的に保存する」は FileSafetyAgent）
    override class var autosavesInPlace: Bool { false }
    override class var preservesVersions: Bool { false }

    /// 自動保存・更新の監視（第 46 步。FileSafety.swift）
    private(set) lazy var fileSafety = FileSafetyAgent(document: self)
    /// 自動保存の保存が終わったときに呼ぶ（FileSafety.swift）
    var autoSaveCompletions: [() -> Void] = []

    /// 他のアプリがファイルを変えたとき、NSDocument は何もしない（第 46 步：更新の監視は FileSafetyAgent。原版 CAutoReloadAgent）。
    /// 大文字・小文字だけの改名（readme.md → README.md）は、macOS は「移動した」と知らせず、これだけを呼ぶ
    override func presentedItemDidChange() {
        DispatchQueue.main.async { [weak self] in self?.followCaseOfFileName() }
    }

    // MARK: - 读写

    /// 保存时用的编码、BOM、换行符（第 30 步）
    struct SaveSettings: Equatable {
        var encoding: EditorEncoding
        var bom: Bool
        /// .none 是不转换（「変換なし」）
        var eol: EditorEol
    }

    /// 打开对话框里指定的编码（文件路径 → 编码，SakuraDocumentController 设置）。没有指定时自动识别
    static var requestedEncodings: [String: EditorEncoding] = [:]
    /// ビューモードで開くファイル（宏 FileOpen の 3 つ目。第 8 次全面测试 C14）。キーは requestedEncodings と同じ
    static var requestedViewModes: Set<String> = []
    /// 開き終わった・開かなかった：そのファイルの指定を消す
    static func clearRequests(_ key: String) {
        requestedEncodings.removeValue(forKey: key)
        requestedViewModes.remove(key)
    }

    /// 第 70 步（差異表 51）：表示するパス（/private/var 等は /var 等。核心库の文書のパスと同じ）
    static func displayPath(_ path: String) -> String {
        for top in ["/private/var/", "/private/tmp/", "/private/etc/"] where path.hasPrefix(top) {
            return String(path.dropFirst("/private".count))
        }
        return path
    }

    static func encodingKey(_ url: URL) -> String {
        url.standardizedFileURL.resolvingSymlinksInPath().path
    }

    /// 打开时有的字符不能用这个编码表示（窗口显示后告诉用户，原版 CCodeChecker::OnFinalLoad）
    private(set) var lostSomeOnLoad = false

    /// 字が失われたので、App がビューモードにした（applyLostSome）。利用者がビューモードを切り替えた・頼んだときは false
    var viewModeForLostSome = false

    /// 読み込んだ後：字が失われたらビューモード（第 9 次全面测试 C53。原版 CLoadAgent::OnFinalLoad の LOADED_LOSESOME）。
    /// そのためにビューモードにした文書を、字を失わずに開き直せたら、もとに戻す（原版はビューモードのまま。1.0.2 までの Mac 版は、
    /// 正しい文字コードで開き直せばすぐ打てた）。利用者のビューモードは、原版と同じく開き直してもそのまま
    func applyLostSome(_ lostSome: Bool, to editor: EditorDocument) {
        if lostSome, !editor.viewMode {
            editor.viewMode = true
            viewModeForLostSome = true
        } else if !lostSome, viewModeForLostSome {
            editor.viewMode = false
            viewModeForLostSome = false
        }
    }
    /// 第 65 步：同じ窓口に読んだ（replace(with:)）ファイル。上書き保存で NSDocument の「移動されました」の確認を通らない
    var loadedInPlaceURL: URL?
    /// マクロの FileSaveAsDialog の引数（ファイル名・文字コード・改行コード 0〜3）。次の保存パネルの初めの値（原版 CDocFileOperation::FileSaveAs）
    var saveAsDefaults: (path: String, charset: Int, eol: Int)?
    /// 保存对话框追加的部分（prepareSavePanel 里建立）
    private var saveAccessory: FileDialogAccessory?
    /// 下一次写出用的设置（保存前的检查之后决定）。没有时沿用现在的编码和 BOM，不转换换行符
    var nextSaveSettings: SaveSettings?
    /// 性能第 10 步：writeSafely の途中の進捗（書き出しを別のスレッドに渡している間は isWritingInBackground）
    private var writingProgress: LongOperationProgress?
    /// 性能第 10 步：次の保存は、書き出しの間ほかの文書の編集画面で文字を打てる（上書き保存の命令・自動保存が立てる。
    /// 閉じる前の確認・終了・マクロ等から始まった保存では立てない：後ろに別の処理が続く）
    var saveAllowsOtherWindowInput = false
    /// 第 55 步：宏 FileSaveAs で保存するときの設定（保存のダイアログを出さない。MacroFileCommands.swift）
    var macroSaveSettings: SaveSettings?

    /// 1.0.2：読み終わって進捗の小窗口が閉じた直後に呼ぶ（界面测试用：編集の窓口が出るまでの間を長くする。UITesting.swift）
    static var afterReadHook: (() -> Void)?

    /// 用「最近使ったファイル」的历史：上次的编码、类型，打开后恢复光标（第 31 步。原版 CMruListener）
    static func load(_ path: String, into editor: EditorDocument, encoding: EditorEncoding) -> EditorResult {
        OpenFileRecords.putBack(path)
        return editor.open(path: path, encoding: encoding) { current, previous in
            askUsePreviousEncoding(displayPath(path), current, previous)	// 第 74 步：/private/var → /var
        }
    }

    override func read(from url: URL, ofType typeName: String) throws {
        guard let editor = EditorDocument() else {
            throw CocoaError(.fileReadUnknown, userInfo: [NSURLErrorKey: url])
        }
        let encoding = Self.requestedEncodings[Self.encodingKey(url)] ?? ECEncodingAutoDetect
        let path = url.path
        // 性能第 5 步：大文件有进度、可以取消，读的期间别的窗口照常使用（LongOperation.swift）
        let loadingKey = Self.encodingKey(url)
        LongOperationProgress.loadingPaths.insert(loadingKey)
        defer { LongOperationProgress.loadingPaths.remove(loadingKey) }
        let fileTime = Self.modificationDate(path)	// 読む前の日時（FileSafetyAgent.storeFileTime）
        let open = { Self.load(path, into: editor, encoding: encoding) }
        let result = Thread.isMainThread
            ? editor.withProgress(LongOperationProgress(title: url.lastPathComponent, cancellable: true, policy: .allWindows), open)
            : open()
        Self.afterReadHook?()
        // 第 58 步：開き直してもビューモードのまま（原版 CAppMode はプロセスごと）
        editor.viewMode = self.editor.viewMode || Self.requestedViewModes.contains(loadingKey)
        editor.unwritable = Self.isUnwritable(path)	// 第 72 步（差異表 10）：原版 CDocLocker::CheckWritable
        switch result {
        case .success, .lostSome:
            applyLostSome(result == .lostSome, to: editor)
            self.editor = editor
            lostSomeOnLoad = result == .lostSome
        case .canceled:
            throw CocoaError(.userCancelled)	// 进度的小窗口里按了取消（不出错误的对话框）
        case .failed, .lineTooLong:
            throw Self.readError(url, result)
        default:
            throw CocoaError(.fileReadUnknown, userInfo: [NSURLErrorKey: url])
        }
        // 第 46 步：更新の監視のためにファイルの更新日時を覚える
        fileSafety.storeFileTime(url, beforeReading: fileTime)
        rememberAccess(url)
    }

    /// 第 72 步（差異表 10）：上書き禁止か（原版 CDocLocker::CheckWritable：ファイルがあって書き込めない。
    /// ファイルのプロパティと同じく、書き込み権限がない・ロックされている）
    static func isUnwritable(_ path: String) -> Bool {
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: path) else { return false }
        let attributes = (try? fileManager.attributesOfItem(atPath: path)) ?? [:]
        if attributes[.immutable] as? Bool ?? false { return true }
        if fileManager.isWritableFile(atPath: path) { return false }
        // 第 8 次全面测试（C31）：読み取り専用のディスク（ディスクイメージ・NTFS など）：権限の値は書けるようになっていても書けない
        if (try? URL(fileURLWithPath: path).resourceValues(forKeys: [.volumeIsReadOnlyKey]))?.volumeIsReadOnly == true { return true }
        // 沙盒が書き込みを許していないだけ（自分のファイルで書き込みの権限はある）なら上書き禁止にしない。
        // 原版の上書き禁止はファイルの属性・ほかのプロセスのロックだけを見る
        let permissions = (attributes[.posixPermissions] as? NSNumber)?.intValue ?? 0
        let owner = (attributes[.ownerAccountID] as? NSNumber)?.uint32Value
        return !(owner == getuid() && permissions & 0o200 != 0)
    }

    // MARK: - Finder での改名・移動（第 8 次全面测试 C29）

    override var fileURL: URL? {
        didSet {
            guard Thread.isMainThread else { return DispatchQueue.main.async { [weak self] in self?.fileURLDidChange() } }
            fileURLDidChange()
        }
    }

    /// 開いているファイルが改名・移動された（NSDocument が知らせを受けて fileURL を変えた）：核心库の覚えているパス
    /// （ウィンドウ一覧・ファイルのプロパティ・パス名をコピー・印刷）と「最近使ったファイル」も新しい名前にする。
    /// 開く・保存・閉じるで変わったときは核心库が先に同じパスになっているので、何もしない
    private func fileURLDidChange() {
        guard let url = fileURL, !editor.path.isEmpty, Self.displayPath(url.path) != Self.displayPath(editor.path),
              url.lastPathComponent != (editor.path as NSString).lastPathComponent	// encodingKey はディスクの名前になる：大文字・小文字の違いは分からない
                || Self.encodingKey(url) != Self.encodingKey(URL(fileURLWithPath: editor.path)),
              let view = editorWindowController?.textView else { return }
        regainAccess(to: url)
        // ごみ箱に入れたファイルは「最近使ったファイル」に載せない
        let trashed = url.pathComponents.contains { $0 == ".Trash" || $0 == ".Trashes" }
        editor.fileMoved(to: url.path, caret: view.caret, viewTopLine: view.topVisibleRow, updateHistory: !trashed)
        if !trashed {
            rememberAccess(url)
        }
        contentDidChange()
    }

    /// 沙盒の許可は、ファイルだけを選んで開いたときは、上のフォルダーが改名・移動されるとなくなる（macOS の決まり）。
    /// その前に作った書签を解き直すと、新しい場所の許可が戻る（第 8 次全面测试 C37：保存できなかった）
    private func regainAccess(to url: URL) {
        guard let moved = access.flatMap({ BookmarkStore.resolve($0.bookmark) })?.url, Self.encodingKey(moved) == Self.encodingKey(url),
              Self.startAccess(moved) else { return }
        holdSecurityScope(moved)
    }

    /// （単体テストは沙盒の外で動くので差し替える）
    static var startAccess: (URL) -> Bool = { $0.startAccessingSecurityScopedResource() }

    /// ファイル名の大文字・小文字をディスクの名前に合わせる
    private func followCaseOfFileName() {
        guard let url = fileURL, editorWindowController != nil else { return }
        let name = Self.realFileURL(url).lastPathComponent
        guard name != url.lastPathComponent, name.compare(url.lastPathComponent, options: .caseInsensitive) == .orderedSame else { return }
        fileURL = url.deletingLastPathComponent().appendingPathComponent(name)
    }

    // MARK: - 最近使ったファイル（第 31 步。原版 CMruListener）

    /// 打开时的编码与上次不同时问用哪个（原版 CMruListener::OnBeforeLoad 的 MB_YESNO）。
    /// 参数是路径、这次的编码、上次的编码，返回 true 用上次的编码。单元测试换成不出对话框的
    static var askUsePreviousEncoding: (String, EditorEncoding, EditorEncoding) -> Bool = { path, current, previous in
        let currentName = EditorCore.name(ofEncoding: current)
        let previousName = EditorCore.name(ofEncoding: previous)
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = L10n.tr("文字コード情報", comment: "STR_ERR_DLGEDITDOC5")
        alert.informativeText = String(
            format: L10n.tr("%@\n\nこのファイルを文字コード %@ で開こうとしていますが、前回は別の文字コード %@ で開かれています。\n前回と同じ文字コードを使いますか？\n\n・[はい(Y)]  ＝%@\n・[いいえ(N)]＝%@\n",
                                      comment: "STR_ERR_DLGEDITDOC6"),
            displayPath(path), currentName, previousName, previousName, currentName)
        alert.addButton(withTitle: L10n.tr("はい", comment: "メッセージボックス"))
        alert.addButton(withTitle: L10n.tr("いいえ", comment: "メッセージボックス"))
        NSSound.beep()	// 原版 ConfirmBeep
        return alert.runModal() == .alertFirstButtonReturn
    }

    /// 从书签打开时取回的访问权限（关闭时还回去）
    private var securityScopedURL: URL?
    /// このファイルの書签と、作ったときの場所。「最近使ったファイル」から外れて BookmarkStore になくなっても、開いている間は残す
    private var access: (url: URL, bookmark: Data)?

    /// 记下访问权限，重启后从「最近使ったファイル」打开时用（第 31 步）
    func rememberAccess(_ url: URL) {
        if BookmarkStore.shared.remember(url), let bookmark = BookmarkStore.shared.bookmark(forPath: url.path) { access = (url, bookmark) }
        BookmarkStore.shared.pruneLater()
    }

    /// これから書くファイルの書签。「名前を付けて保存」で別のファイルに上書きするときは、開いているファイルのものではない
    private func bookmark(of url: URL) -> Data? {
        if let access, Self.encodingKey(access.url) == Self.encodingKey(url) { return access.bookmark }
        return BookmarkStore.create(url)
    }

    /// 从「最近使ったファイル」打开时，拿着书签的访问权限直到关闭（SakuraDocumentController 调用）
    func holdSecurityScope(_ url: URL) {
        securityScopedURL?.stopAccessingSecurityScopedResource()
        securityScopedURL = url
    }

    /// 现在的光标和表示域的第一行登记到「最近使ったファイル」（原版：保存后、关闭前）。无题时什么也不做
    func addToRecent() {
        // 窗口已经没有了时不登记（关闭中 AppKit 会再调用一次 close，那时光标是 0 会盖掉刚登记的位置）
        guard let path = fileURL?.path,
              let controller = windowControllers.lazy.compactMap({ $0 as? EditorWindowController }).first else { return }
        editor.addToRecent(caret: controller.textView.caret, viewTopLine: controller.textView.topVisibleRow)
        OpenFileRecords.refresh(path)
    }

    private var isClosing = false

    override func close() {
        guard !isClosing else { return super.close() }
        isClosing = true
        defer { isClosing = false }
        addToRecent()
        fileSafety.stop()
        super.close()
        EditorTextView.releaseTypesetCache()	// 性能第 11 步：关掉的文档的行不留在排版缓存里
        securityScopedURL?.stopAccessingSecurityScopedResource()
        securityScopedURL = nil
        // 1.0.2（卡死测试）：保存のパネル・保存できなかったメッセージを出したまま閉じた（変更のない文書をほかの窓口から）：どちらも窓口と一緒に消える。
        // 待っている所（マクロ・続けて保存する文書）が先へ進めるように、やめたと答える（ほかの文書を保存しにいくこともあるので、閉じ終わってから）
        if savePanelCallback != nil || savingThen != nil {
            RunLoop.main.perform(inModes: [.common]) { [self] in
                savePanelCallback?.done(false)
                savingThen?.done(false)
            }
        }
    }

    /// 现在的编码和 BOM，不转换换行符（上書き保存）
    var currentSaveSettings: SaveSettings {
        SaveSettings(encoding: editor.encoding, bom: editor.hasBOM, eol: EditorEol.none)
    }

    /// 保存对话框里选的设置。上書き保存（对话框没有出来）时是现在的设置
    private func saveSettings(for saveOperation: NSDocument.SaveOperationType) -> SaveSettings {
        if let macroSaveSettings { return macroSaveSettings }
        if let accessory = saveAccessory, saveOperation != .saveOperation || fileURL == nil {
            return SaveSettings(encoding: accessory.encoding, bom: accessory.bom, eol: accessory.eol)
        }
        return currentSaveSettings
    }

    /// 保存（对话框关闭后、或者上書き保存时）。先做原版的保存前检查（CCodeChecker::OnCheckSave），用户同意后再写出
    override func save(to url: URL, ofType typeName: String, for saveOperation: NSDocument.SaveOperationType,
                       completionHandler: @escaping (Error?) -> Void) {
        // 性能第 10 步：どれかの文書の保存の書き出しが別のスレッドで進んでいる間に保存が始まった（その間のタイマーなどから。
        // 入力は後に回しているので、ふつうは起きない）：書き終わるのを待ってから始める。
        // 書いている途中のファイルをバックアップしたり、同じファイルを 2 つの保存が同時に書いたりしない
        if LongOperationProgress.isWritingInBackground { LongOperationProgress.waitForBackgroundWork() }
        // 第 58 步：ビューモードでは同じファイルに保存しない（原版 CSaveAgent::OnCheckSave → STR_SAVEAGENT_VIEW_FILE）
        if editor.viewMode, let fileURL, Self.encodingKey(fileURL) == Self.encodingKey(url) {
            NSSound.beep()
            let message = EditorCore.resourceString(EditorTextView.ViewModeString.saveViewFile)
            if let hook = Self.viewModeSaveMessage { hook(message) } else { showMessage(message) }
            completionHandler(CocoaError(.userCancelled))
            return
        }
        // 変換中の文字があれば確定してから書く：画面に見えているとおりに保存する
        for case let controller as EditorWindowController in windowControllers {
            controller.panes.forEach { $0.commitMarkedText(endsInput: true) }
        }
        // 第 9 次全面测试（A18）：ほかのウィンドウで開いているファイルには保存しない（原版 CSaveAgent::OnCheckSave → STR_SAVEAGENT_OTHER）。
        // 確かめないと、AppKit（NSDocument）がそのウィンドウを、保存していない変更があっても何も言わずに閉じる
        if let other = NSDocumentController.shared.document(for: Self.realFileURL(url)), other !== self {
            saveAccessory = nil
            EditorTextView.showMessage(String(format: EditorTextView.printfToCocoa(EditorCore.resourceString(34310)), Self.displayPath(url.path)), style: .critical)
            completionHandler(CocoaError(.userCancelled))
            return
        }
        let settings = saveSettings(for: saveOperation)
        saveAccessory = nil
        macroSaveSettings = nil	// この後の自動実行マクロの中の保存は、そこで選んだ設定で
        let resets = resetCount
        confirmSave(settings) { [self] confirmed in
            // 1.0.2（卡死测试）：答えを待っている間に、このファイルを閉じた（保存前のマクロの FileSave がもう一度聞いた確認は、「閉じて(無題)」の後にも残る）：
            // 空になった文書で、保存したばかりのファイルを上書きしない。下のマクロの中で閉じたとき（FileClose の確認に「いいえ」など）も同じ
            guard let confirmed, resetCount == resets else {
                completionHandler(CocoaError(.userCancelled))
                return
            }
            // 第 46 步：バックアップ（原版 DoSaveFlow → NotifyPreBeforeSave → CBackupAgent::OnPreBeforeSave。保存前の自動実行マクロより前）
            guard backupBeforeSave(to: url) else {
                completionHandler(CocoaError(.userCancelled))
                return
            }
            // 第 45 步：保存前の自動実行マクロ（原版 CDocFileOperation::DoSaveFlow → RunAutoMacro(nMacroOnSave)）
            let typeBefore = editor.typeIndex
            runAutoWhileSaving("nMacroOnSave", savePath: url.path)
            guard resetCount == resets else {
                completionHandler(CocoaError(.userCancelled))
                return
            }
            nextSaveSettings = confirmed	// マクロの中の保存（FileSave など）が終わると消えるので、マクロの後で
            // 第 46 步：保存中は更新の監視を止める（原版 CAutoReloadAgent::OnBeforeSave）。
            // NSDocument の「ほかのアプリケーションで変更されました」を出さない（原版は保存のときに確かめない）
            let overwrite = fileURL.map { Self.encodingKey($0) == Self.encodingKey(url) } ?? false
            fileSafety.beforeSave()
            syncFileModificationDate()
            // 性能第 10 步：書き出しの間に後へ回した入力（この文書に打った字・命令など）は、いちばん外側の保存の後始末が
            // 全部終わってから順番に配る（LongOperationProgress.beginHold / endHold）
            LongOperationProgress.beginHold()
            writeConfirmed(to: url, ofType: typeName, for: saveOperation) { [self] error in
                defer { LongOperationProgress.endHold() }
                nextSaveSettings = nil
                fileSafety.afterSave(succeeded: error == nil, overwrite: overwrite, url: url)
                if error == nil {
                    editor.unwritable = false	// 第 72 步：保存できたら書き込める（原版 CDocLocker::OnAfterSave）
                    rememberAccess(url)	// 另存为的新文件也记下访问权限（第 31 步）。下のマクロが別のファイルを開くこともあるので、その前に
                    // タイプが変わったら（名前を付けて保存で拡張子が変わった等）タイプ変更後の自動実行マクロ（原版 CEditDoc::OnChangeType）
                    if editor.typeIndex != typeBefore, let view = (windowControllers.first as? EditorWindowController)?.textView {
                        view.typeSettingsReloaded(keepSelection: true)	// 行間・フォントなども新しいタイプの設定に
                        runAutoWhileSaving("nMacroOnTypeChanged")
                    }
                    // 第 43 步：保存すると Grep の窓口ではなくなる（原版 CGrepAgent::OnAfterSave）
                    if isGrepMode {
                        isGrepMode = false
                        grepKey = ""
                        contentDidChange()
                    }
                    // 第 63 步：保存するとアウトプットウィンドウではなくなる（原版 CAppMode::OnAfterSave）
                    if isOutputMode {
                        isOutputMode = false
                        contentDidChange()
                    }
                    addToRecent()	// 原版 CMruListener::OnAfterSave
                    // 第 8 次全面测试（B1）：閉じるボタンの「変更あり」の点も消す（NSDocument は isDocumentEdited が変わったことを知らない）
                    contentDidChange()
                    // 第 8 次全面测试（C22）：変更行の行番号の色・太字を元に戻す（どのペインも。原版 CEditDoc::OnAfterSave → Views_RedrawAll）
                    editorWindowController?.redrawAllPanes()
                }
                completionHandler(error)
                // 第 7 次全面重测（S17）：名前を付けて保存した後も「開いた後」の自動実行マクロ（原版 CDocFileOperation::FileSaveAs。
                // 上書き保存では実行しない）。保存してから閉じたときは、もう窓口がないので実行しない
                if error == nil && saveOperation == .saveAsOperation { runOpenedMacro() }
            }
        }
    }

    /// 保存の途中の自動実行マクロ：保存前（nMacroOnSave。savePath は保存するファイル）・タイプ変更後（nMacroOnTypeChanged。もう書き終わっている）
    private func runAutoWhileSaving(_ key: String, savePath: String? = nil) {
        // マクロの中の保存（FileSaveAs など）も、ここを通る。自動実行マクロの中では、ほかの自動実行マクロは動かない
        guard !MacroCommands.isRunningAuto, let view = (windowControllers.first as? EditorWindowController)?.textView else { return }
        // 書き終わった後のマクロ：今の保存を「前の保存にまだ答えていない」と見て、マクロの中の保存・保存のパネルを飛ばさないように、脇に置く
        let isWritten = savePath == nil, saving = savingThen, panel = savePanelCallback
        if isWritten { (savingThen, savePanelCallback) = (nil, nil) }
        isRunningSaveMacro = !isWritten
        MacroCommands.runAuto(key, view: view, savePath: savePath)
        isRunningSaveMacro = false
        if isWritten { (savingThen, savePanelCallback) = (saving, panel) }
    }
    /// 1.0.2（卡死测试）：保存前の自動実行マクロの中か。この文書の保存のパネルは、今の保存が終わるまで出ないので、待つと終わらない
    /// （前は、無題の文書でマクロが FileClose して「はい」と答えると、止まったままになった）。今の保存が、マクロの後の内容を書く
    private(set) var isRunningSaveMacro = false
    /// ファイルを閉じた（中身を空にした）回数
    var resetCount = 0

    /// 第 46 步：上書き保存の前に、NSDocument の覚えている更新日時を今のファイルのものにする
    /// （NSDocument の「ほかのアプリケーションで変更されました」の確認を出さない。原版は保存のときに確かめない）
    override func save(withDelegate delegate: Any?, didSave didSaveSelector: Selector?, contextInfo: UnsafeMutableRawPointer?) {
        syncFileModificationDate()
        // 第 65 步：同じ窓口に読んだファイル（閉じて開く・宏 FileOpen）の上書き保存。NSDocument の上書き保存は保存の前に
        // 「書類“…”は移動されました」を確かめるが、NSDocument の読み込みを通らずに fileURL を設定した文書では、移動していなくても出る。
        // 原版は確かめないので、そのファイルがあれば NSDocument の確認を通らずに保存する
        if let url = fileURL, url == loadedInPlaceURL, FileManager.default.fileExists(atPath: url.path) {
            save(to: url, ofType: fileType ?? NSDocumentController.shared.defaultType ?? "public.plain-text", for: .saveOperation,
                 delegate: delegate, didSave: didSaveSelector, contextInfo: contextInfo)
            return
        }
        super.save(withDelegate: delegate, didSave: didSaveSelector, contextInfo: contextInfo)
    }

    /// 检查通过后交给 NSDocument 写出（闭包里不能直接调用 super）
    private func writeConfirmed(to url: URL, ofType typeName: String, for saveOperation: NSDocument.SaveOperationType,
                                completionHandler: @escaping (Error?) -> Void) {
        super.save(to: url, ofType: typeName, for: saveOperation, completionHandler: completionHandler)
    }

    /// 性能第 10 步：保存的写出正在别的线程做（期间这个文档不能编辑：输入留到保存完；自动保存跳过）
    var isWritingInBackground: Bool { writingProgress?.isRunningInBackground ?? false }

    /// 这个文档已经在窗口里时的进度（性能第 5 步）：小窗口出在文档的窗口中间，期间只处理小窗口的输入
    func progress(_ title: String, cancellable: Bool) -> LongOperationProgress {
        LongOperationProgress(title: title, cancellable: cancellable, policy: .panelOnly,
                              parent: editorWindowController?.window)
    }

    /// 写出：直接用核心库写到目标文件（与原版相同，不经过临时文件。写到一半停下时用 SaveProtection 恢复原来的内容）
    override func writeSafely(to url: URL, ofType typeName: String, for saveOperation: NSDocument.SaveOperationType) throws {
        let settings = nextSaveSettings ?? currentSaveSettings
        var protection: SaveProtection?
        let save = {
            protection = SaveProtection.start(url, bookmark: self.bookmark(of: url))
            return self.editor.save(to: url.path, encoding: settings.encoding, bom: settings.bom, eol: settings.eol)
        }
        // 性能第 5 步：大文件显示进度（写到一半不能停，没有取消）。
        // 性能第 10 步：写出超过 50 ms 时剩下的在别的线程做，别的窗口照常使用；这个文档的输入留到保存完（LongOperationProgress.runInBackground）。
        // 已经有保存在别的线程写（不会有：那期间的输入都留着、自动保存推迟）时不再交给别的线程：等它写完，当场写
        let result: EditorResult
        if Thread.isMainThread, !LongOperationProgress.isWritingInBackground, !LongOperationProgress.isReplayingHeldInput {
            let progress = LongOperationProgress(title: url.lastPathComponent, cancellable: false, policy: .otherWindows,
                                                 parent: editorWindowController?.window)
            progress.savingDocument = self
            progress.allowsOtherWindowInput = saveAllowsOtherWindowInput
            saveAllowsOtherWindowInput = false
            writingProgress = progress
            defer { writingProgress = nil }
            result = editor.withBackgroundSave(progress, save)
        } else {
            // どれかの文書の書き出しが別のスレッドで進んでいる（その間のタイマーなどから保存が始まった）：
            // 書き終わるのを待ってから、その場で書く（2 つの保存を同時に書かない。同じファイルへの保存でも壊れない）
            LongOperationProgress.waitForBackgroundWork()
            let handler = editor.backgroundSaveHandler
            editor.backgroundSaveHandler = nil
            defer { editor.backgroundSaveHandler = handler }
            result = save()
        }
        if settings.eol != EditorEol.none {
            // 换行符统一了：画面重新排版
            for case let controller as EditorWindowController in windowControllers {
                controller.textView.contentDidChange(scrollsToCaret: false)
            }
        }
        switch result {
        case .success, .lostSome:
            // 第 65 步（lostSome）：保存の後には知らせない。保存の前に「…一部の文字情報が失われます。保存処理を続行しますか？」で一度だけ確かめている
            // （原版 CDocFileOperation::DoSaveFlow は結果をいつも SAVED_OK にするので、CCodeChecker::OnFinalSave の
            // STR_CODECHECKER_LOSESOME_SAVE は出ない）
            SaveProtection.saved(url, protection)
        default:
            let outcome = protection?.failed()
            var info: [String: Any] = [NSURLErrorKey: url]
            info[NSLocalizedRecoverySuggestionErrorKey] = outcome?.message
            throw CocoaError(.fileWriteUnknown, userInfo: info)
        }
    }

    override func data(ofType typeName: String) throws -> Data {
        // writeSafely 已经覆盖了全部保存，这里不会被调用
        throw CocoaError(.featureUnsupported)
    }

    // 任何文件都能打开和保存，不强制扩展名
    override func fileNameExtension(forType typeName: String, saveOperation: NSDocument.SaveOperationType) -> String? {
        nil
    }

    /// 保存对话框下面加「文字コードセット」「BOM」「改行コード」（原版 CDlgOpenFile::DoModalSaveDlg）
    override func prepareSavePanel(_ savePanel: NSSavePanel) -> Bool {
        savePanel.allowsOtherFileTypes = true
        // 全面重测：NSDocument 按 Info.plist 的第一个类型（public.plain-text）把扩展名换成 .txt（sample.cpp → sample.txt）。
        // 原版是保持原来的文件名，所以不限定类型，名字用现在的文件名
        savePanel.allowedContentTypes = []
        if let name = fileURL?.lastPathComponent { savePanel.nameFieldStringValue = name }
        savePanel.isExtensionHidden = false
        // 第 58 步：ビューモードではファイル名を入れない（原版 FileSaveAs：※読み込み専用モードのときはファイル名を指定しない）
        if editor.viewMode { savePanel.nameFieldStringValue = "" }
        // 全面重测 4 の差 ②：ファイルの一覧はタイプ別設定の拡張子だけ（原版 CDocFileOperation::SaveFileDialog）。
        // 名前は縛らない（allowedContentTypes は空のまま。原版も絞るのは一覧だけ）。合わないファイルを delegate で選べなくする。
        // ただし macOS 27 の保存パネルは今あるファイルをいつも全部灰色で並べるので、見た目は変わらない（allowedContentTypes でも同じ。2026-12-16 実機で確認）
        let filter = SaveFileFilter(patterns: saveFilterPatterns)
        savePanel.delegate = filter
        saveFilter = filter
        let accessory = FileDialogAccessory(mode: .save, encoding: editor.encoding, bom: editor.hasBOM)
        savePanel.accessoryView = accessory.view
        saveAccessory = accessory
        if let given = saveAsDefaults {
            saveAsDefaults = nil
            let url = URL(fileURLWithPath: given.path)
            savePanel.nameFieldStringValue = given.path.isEmpty ? "" : url.lastPathComponent
            if given.path.hasPrefix("/") { savePanel.directoryURL = url.deletingLastPathComponent() }
            // コードページの番号（1252 など）は見ない＝今の文字コードのまま（原版 FileSaveAs の IsValidCodeType も同じ）
            if given.charset != Int(editor.encoding) { accessory.selectEncoding(EditorEncoding(given.charset)) }
            if FileDialogAccessory.eolChoices.indices.contains(given.eol) { accessory.selectEol(FileDialogAccessory.eolChoices[given.eol].eol) }
        }
        return true
    }

    /// 保存パネルの一覧の絞り込み（パネルの delegate は弱い参照なので持っておく）
    private var saveFilter: SaveFileFilter?

    /// 保存パネルの一覧に出すファイル（原版 CDocFileOperation::SaveFileDialog の strDefaultWildCard）。nil は全部。
    /// 基本タイプ：拡張子がなければ *.txt、あれば *.拡張子。ほかのタイプ：今の拡張子を先頭にタイプ別設定の拡張子（ConvertTypesExtToDlgExt）。
    /// 共通設定『ファイル』の「新規から保存時は全ファイル表示」「新規以外から保存時は全ファイル表示」が ON なら ;*.* を足す＝全部
    var saveFilterPatterns: [String]? {
        let isNew = fileURL == nil
        if Ini.common.bool(isNew ? "bNoFilterSaveNew" : "bNoFilterSaveFile") { return nil }
        let ext = fileURL.map { $0.pathExtension } ?? ""
        let index = editor.typeIndex
        if index == 0 { return [ext.isEmpty ? "*.txt" : "*.\(ext)"] }
        return Self.dialogPatterns(typeExts: Ini.type(index).string("szTypeExts") ?? "", ext: ext)
    }

    /// 原版 CDocTypeManager::ConvertTypesExtToDlgExt（区切りは m_typeExtSeps＝" ;,"、ワイルドカード「*?」入りはそのまま）
    static func dialogPatterns(typeExts: String, ext: String) -> [String] {
        var patterns: [String] = ext.isEmpty ? [] : ["*.\(ext)"]
        for token in typeExts.split(whereSeparator: { " ;,".contains($0) }).map(String.init) {
            if !ext.isEmpty && token.caseInsensitiveCompare(ext) == .orderedSame { continue }
            if token.contains(where: { "*?".contains($0) }) {
                patterns.append(token)
            } else {
                patterns.append(token.hasPrefix(".") ? "*" + token : "*." + token)
            }
        }
        return patterns
    }

    // MARK: - 保存前的检查（原版 CCodeChecker::OnCheckSave）

    /// 换行符混在时问是否统一，有字符会丢失时问是否继续。completion 的参数是决定的设置，中止时是 nil
    func confirmSave(_ settings: SaveSettings, completion: @escaping (SaveSettings?) -> Void) {
        let check = editor.checkSave(encoding: settings.encoding, eol: settings.eol)
        var settings = settings
        let checkCharacters = { [self] in
            guard check.lostSome else {
                completion(settings)
                return
            }
            askLostCharacters(check, encoding: settings.encoding) { [self] response in
                switch response {
                case .alertFirstButtonReturn:	// はい：続行
                    completion(settings)
                case .alertSecondButtonReturn:	// いいえ：中断
                    completion(nil)
                default:						// キャンセル：該当位置に移動して中断
                    moveCaret(to: EditorPosition(line: check.lostLine, column: max(0, check.lostColumn)))
                    completion(nil)
                }
            }
        }
        guard check.eolMixed else {
            checkCharacters()
            return
        }
        let newLineEol = editor.newLineEol
        let alert = Self.yesNoCancelAlert(
            message: L10n.tr("改行コードが混在しています。", comment: "STR_CODECHECKER_EOL_UNIFY"),
            information: String(format: L10n.tr("現在の入力改行コード %@ に統一しますか？", comment: "STR_CODECHECKER_EOL_UNIFY"),
                                Self.eolName(newLineEol)))
        present(alert) { response in
            switch response {
            case .alertFirstButtonReturn:	// はい：統一
                settings.eol = newLineEol
            case .alertSecondButtonReturn:	// いいえ：続行
                break
            default:						// キャンセル：中断
                completion(nil)
                return
            }
            checkCharacters()
        }
    }

    private func askLostCharacters(_ check: EditorSaveCheck, encoding: EditorEncoding,
                                   completion: @escaping (NSApplication.ModalResponse) -> Void) {
        let place: String
        if check.lostColumn < 0 {
            place = String(format: L10n.tr("最初の場所 %ld行 文字[%@]", comment: "STR_CODECHECKER_CONFORM_LOSESOME"),
                           check.lostLine + 1, L10n.tr("不明", comment: "STR_ERR_CSHAREDATA22"))
        } else {
            place = String(format: L10n.tr("最初の場所 %ld行 %ld桁 文字[%@]%@", comment: "STR_CODECHECKER_CONFORM_LOSESOME"),
                           check.lostLine + 1, check.lostColumn + 1, check.lostCharacter, check.lostCharCode)
        }
        let alert = Self.yesNoCancelAlert(
            // 第 70 步（差異表 21）：原版と同じく「…ますが、」で改行する（原版 STR_CODECHECKER_CONFORM_LOSESOME の \r\n）
            message: String(format: L10n.tr("文字エンコード %@ で保存しようとしていますが、", comment: "STR_CODECHECKER_CONFORM_LOSESOME"),
                            EditorCore.name(ofEncoding: encoding)),
            information: L10n.tr("文字コード変換により一部の文字情報が失われます。", comment: "STR_CODECHECKER_CONFORM_LOSESOME") + "\n"
                + L10n.tr("保存処理を続行しますか？", comment: "STR_CODECHECKER_CONFORM_LOSESOME") + "\n" + place + "\n"
                + L10n.tr("キャンセル=該当位置に移動", comment: "STR_CODECHECKER_CONFORM_LOSESOME"))
        present(alert, completion: completion)
    }

    /// 原版的 MB_YESNOCANCEL | MB_ICONWARNING
    private static func yesNoCancelAlert(message: String, information: String) -> NSAlert {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = message
        alert.informativeText = information
        alert.addButton(withTitle: L10n.tr("はい", comment: "メッセージボックス"))
        alert.addButton(withTitle: L10n.tr("いいえ", comment: "メッセージボックス"))
        let cancel = alert.addButton(withTitle: L10n.tr("キャンセル", comment: "メッセージボックス"))
        cancel.keyEquivalent = "\u{1b}"
        return alert
    }

    /// 换行符的名字（原版 CEol::GetName：IDS_EOLTYPENAME_*）
    static func eolName(_ eol: EditorEol) -> String {
        switch eol {
        case .crlf: return "CRLF"
        case .lf: return "LF"
        case .cr: return "CR"
        case .nel: return "NEL"
        case .lineSeparator: return "LS"
        case .paragraphSeparator: return "PS"
        default: return L10n.tr("改行無", comment: "IDS_EOLTYPENAME_0")
        }
    }

    /// 有窗口时作为窗口的表单显示，没有时作为对话框
    private func present(_ alert: NSAlert, completion: @escaping (NSApplication.ModalResponse) -> Void) {
        if let window = windowControllers.first?.window, window.isVisible {
            Self.show(alert, on: window, completion: completion)
        } else {
            completion(alert.runModal())
        }
    }

    /// 1.0.2（卡死测试）：シートで出す。答えたら、先にシートをしまってから completion へ：macOS は completion が終わるまで窓口に付けたままにするので、
    /// その中で（保存の途中の自動実行マクロなど）次のシート（確認・保存のパネル）の答えを待つと、そのシートはいつまでも出ない
    private static func show(_ alert: NSAlert, on window: NSWindow, completion: @escaping (NSApplication.ModalResponse) -> Void) {
        alert.beginSheetModal(for: window) { response in
            alert.window.orderOut(nil)
            completion(response)
        }
    }

    private func showMessage(_ text: String) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = text
        present(alert) { _ in }
    }

    private func moveCaret(to position: EditorPosition) {
        for case let controller as EditorWindowController in windowControllers {
            controller.textView.setCaret(position)
            controller.window?.makeFirstResponder(controller.textView)
        }
    }

    // MARK: - 状态

    /// 是否修改过以核心库为准：撤销回到保存时的状态就不算修改（与原版的「(更新)」相同）。
    /// 文字コードセット指定改了编码时，关闭时也要确认保存（原版 CEditDoc::OnFileClose 的 IsChgCodeSet，第 34 步）。
    /// 第 43 步：Grep の窓口は、共通設定「Grepモードで保存確認する」なら閉じるときいつも確認、でなければ確認しない（原版 OnFileClose）
    override var isDocumentEdited: Bool {
        if isOutputMode { return false }	// 第 63 步：アウトプットウィンドウは保存を確認しない（原版 OnFileClose）
        if isGrepMode { return Ini.common.bool("bGrepExitConfirm") }
        return editor.isModified || editor.isEncodingChanged
    }

    // MARK: - Grep（第 43 步）

    /// Grep の結果の窓口（原版 CGrepAgent::m_bGrepMode）。保存すると普通の窓口になる
    var isGrepMode = false
    /// Grep の条件（原版 CAppMode::m_szGrepKey。窓口のタイトル）
    var grepKey = ""
    /// アウトプットウィンドウ（第 63 步。原版 CAppMode::IsDebugMode。OutputWindow.swift）
    var isOutputMode = false
    /// 実行中の Grep（原版 m_bGrepRunning）
    var grepRunner: GrepRunner?

    /// 「閉じてよいか」の答えを待っている所（1.0.2、卡死测试）。確認が出ている間に、また聞かれることがある：⌘W の確認を出したまま
    /// ほかのタブへ移って ⌘Q、「このタブ以外を閉じる」など。確認は一つだけ出して、その答えをみんなに返す。
    /// 前は確認がもう一つ重なり、先の確認に「保存しない」と答えると、後の確認は閉じた窓口に付いたまま残った。
    /// だれも答えられないので、App はいつまでも終了の途中のままだった
    private var closeRequests: [(delegate: Any, selector: Selector?, contextInfo: UnsafeMutableRawPointer?)] = []
    /// いちばん後に聞かれた時刻（showWaitingCloseQuestion）
    private var lastCloseRequest = DispatchTime(uptimeNanoseconds: 0)
    /// AppKit の確認が終わるまで持っておく
    private var pendingCloseCallback: CloseCallback?
    /// AppKit の確認
    private weak var closeQuestion: NSWindow?

    override func canClose(withDelegate delegate: Any, shouldClose shouldCloseSelector: Selector?, contextInfo: UnsafeMutableRawPointer?) {
        closeRequests.append((delegate, shouldCloseSelector, contextInfo))
        lastCloseRequest = .now()
        guard closeRequests.count == 1 else {
            windowControllers.first?.window?.bringToUser()	// 待っている確認を見せる
            return
        }
        askClose { [self] shouldClose in
            let requests = closeRequests
            closeRequests = []
            for request in requests { reply(request.delegate, request.selector, shouldClose, request.contextInfo) }
        }
    }

    /// この文書の窓口に出ているシート（確認・「指定行へジャンプ」など。panelToo なら、保存のパネルで保存し終わるまでも）が終わってから body。
    /// 出ていなければすぐに。終わった知らせ（didEndSheetNotification）は答えの処理より前に来ることもあって当てにできないので、0.1 秒ごとに見る
    /// （マクロ・モーダルの入れ子の実行ループの中でも来るように、キューではなくタイマーで）。closed：待っている間に文書が閉じた
    private func whenSheetsEnd(panelToo: Bool, _ body: @escaping (_ closed: Bool) -> Void) {
        let hadWindow = !windowControllers.isEmpty
        Self.when { [self] in
            !(panelToo && savePanelCallback != nil) && windowForSheet?.attachedSheet == nil
        } then: { [self] in
            body(hadWindow && windowControllers.isEmpty)
        }
    }
    private static func when(_ condition: @escaping () -> Bool, then body: @escaping () -> Void) {
        guard !condition() else { return body() }
        let timer = Timer(timeInterval: 0.1, repeats: true) { timer in
            guard condition() else { return }
            timer.invalidate()
            body()
        }
        RunLoop.main.add(timer, forMode: .common)
    }

    /// 答えを待っている「閉じる」の確認を見せる（終了の途中にもう一度 ⌘Q：SakuraApplication。いくつもあれば、いちばん後に聞かれたもの）
    static func showWaitingCloseQuestion() {
        NSDocumentController.shared.documents.compactMap { $0 as? SakuraDocument }.filter { !$0.closeRequests.isEmpty }
            .max { $0.lastCloseRequest < $1.lastCloseRequest }?.windowControllers.first?.window?.bringToUser()
    }

    /// time より後に「閉じてよいか」を聞かれて、確認・メッセージを出している文書があるか（TabGroup：閉じた窓口の次のタブを手前に出してよいか）
    static func isAskingToClose(since time: DispatchTime) -> Bool {
        NSDocumentController.shared.documents.contains {
            guard let document = $0 as? SakuraDocument, document.lastCloseRequest >= time else { return false }
            return !document.closeRequests.isEmpty || document.windowControllers.first?.window?.attachedSheet != nil
        }
    }

    /// この窓口の文書は「閉じてよいか」の答えを待っているか
    static func isAskingToClose(_ window: NSWindow) -> Bool {
        ((window.windowController as? EditorWindowController)?.document as? SakuraDocument)?.closeRequests.isEmpty == false
    }

    /// 閉じてよいかを確かめる。Grep 中は閉じられない（原版 CGrepAgent::OnBeforeClose「Grepの処理中です。」）
    private func askClose(_ completion: @escaping (Bool) -> Void) {
        // 1.0.2（卡死测试）：保存のパネル・確認・「指定行へジャンプ」などのシートが出ている文書を、ほかの所から閉じる（ほかの窓口の「すべて閉じる」・
        // タブの ×・ウィンドウ一覧など）。ここで super.canClose を呼ぶと、無題の文書ではその確認（保存のパネルと同じもの）がどこにも出ないまま、
        // 答えが返ってこない。後の「閉じる」はみんなその答えを待つので（closeRequests）、その文書はもう閉じられず、App も終わらなかった。
        // 先のシートを見せて、終わってから改めて聞く
        if isDocumentEdited, savePanelCallback != nil || windowForSheet?.attachedSheet != nil {
            windowForSheet?.bringToUser()
            whenSheetsEnd(panelToo: true) { [self] closed in closed ? completion(true) : askClose(completion) }
            return
        }
        saveAllowsOtherWindowInput = false	// 性能第 10 步：閉じる前の保存の間はほかの窓口の入力も後に回す
        // 確認・メッセージは窓口の上に出る：別のデスクトップにあっても見えるように、先に今のデスクトップへ（WindowToUser.swift）
        if grepRunner != nil || isDocumentEdited {
            windowControllers.first?.window?.bringToUser()
        }
        if grepRunner != nil {
            GrepDialogController.showMessage(L10n.tr("Grepの処理中です。\n", comment: "STR_GREP_RUNNINNG")
                .trimmingCharacters(in: .newlines), windowControllers.first?.window)
            completion(false)
            return
        }
        // 第 58 步：ビューモードで変更があるとき（原版 CEditDoc::OnFileClose の STR_ERR_DLGEDITDOC30）：
        // はい＝名前を付けて保存して閉じる、いいえ＝保存しないで閉じる、キャンセル＝閉じない
        if editor.viewMode && isDocumentEdited {
            askViewModeClose { [self] response in
                switch response {
                case .alertFirstButtonReturn:
                    let callback = SaveCallback { [self] saved in
                        pendingSaveCallback = nil
                        completion(saved)
                    }
                    pendingSaveCallback = callback
                    runModalSavePanel(for: .saveAsOperation, delegate: callback,
                                      didSave: #selector(SaveCallback.document(_:didSave:contextInfo:)), contextInfo: nil)
                case .alertSecondButtonReturn:
                    completion(true)
                default:
                    completion(false)
                }
            }
            return
        }
        let callback = CloseCallback { [self] shouldClose in
            pendingCloseCallback = nil
            closeQuestion?.orderOut(nil)	// show(_:on:completion:) と同じ（「閉じて(無題)」などの後には、開いた後の自動実行マクロが動く）
            completion(shouldClose)
        }
        pendingCloseCallback = callback
        super.canClose(withDelegate: callback, shouldClose: #selector(CloseCallback.document(_:shouldClose:contextInfo:)), contextInfo: nil)
        if pendingCloseCallback === callback { closeQuestion = windowForSheet?.attachedSheet }
    }

    /// 第 58 步：ビューモードでは上書き保存は何もしない（原版 HandleCommand → IsFuncEnable の F_FILESAVE）
    override func save(_ sender: Any?) {
        if editor.viewMode || (isRunningSaveMacro && fileURL == nil) { return }	// 保存前の自動実行マクロ：名前は今聞いたところ。今の保存に任せる
        // 1.0.2（卡死测试）：マクロの中では、保存のパネルに答えてから次の命令へ（原版の FileSave・FileSaveAsDialog もダイアログが閉じるまで戻らない）。
        // 先に進むと、次の FileClose が、パネルが出ている文書に「変更を保存しますか？」を聞いて、二つ目のパネルをいつまでも待った
        if MacroHost.isRunningMacro, fileURL == nil { _ = saveAndWait(); return }
        saveAllowsOtherWindowInput = true	// 性能第 10 步
        super.save(sender)
    }

    /// 名前を付けて保存。マクロの FileSaveAsDialog も、パネルに答えてから次の命令へ
    override func saveAs(_ sender: Any?) {
        if MacroHost.isRunningMacro, !isRunningSaveMacro { _ = saveAndWait(panel: true); return }
        super.saveAs(sender)
    }

    /// 上書き保存（⌘S と同じ。無題なら保存のパネル）。終わったら（やめた・保存できなかったときは、メッセージに答えた後で）then。
    /// いくつもの文書を続けて保存するとき（「すべて上書き保存」・ウィンドウ一覧）に、一つずつ答えてもらうため
    func save(then: @escaping () -> Void) {
        guard !editor.viewMode, !isRunningSaveMacro else {	// 保存前の自動実行マクロの FileSaveAll：FileSave と同じ（答えは待たない）
            save(nil)
            return then()
        }
        guard savingThen == nil else {	// 前のパネル・メッセージにまだ答えていない：見せて、飛ばす
            windowForSheet?.bringToUser()
            return then()
        }
        // ⌘S・自動保存の「保存できませんでした」にまだ答えていない：見せて、答えてから保存する。今保存すると、同じメッセージがもう一つ重なる
        if let errorSheet, windowForSheet?.sheets.contains(errorSheet) == true {
            windowForSheet?.bringToUser()
            return whenSheetsEnd(panelToo: false) { [self] closed in closed ? then() : save(then: then) }
        }
        saveAllowsOtherWindowInput = true
        let callback = SaveCallback { [self] _ in
            savingThen = nil
            then()
        }
        savingThen = callback
        save(withDelegate: SaveCallback.receiver(for: callback), didSave: #selector(SaveCallback.document(_:didSave:contextInfo:)), contextInfo: nil)
    }
    private var savingThen: SaveCallback?

    /// 保存のパネル（⌘S・名前を付けて保存）が出てから、保存し終わる（やめる）まで
    private var savePanelCallback: SaveCallback?

    /// 1.0.2（卡死测试）：保存のパネルは、その文書のタブを見せてから出す。一つの文書にパネルは一つだけ：二つ目は macOS が出さないまま答えを待ち続ける
    override func runModalSavePanel(for saveOperation: NSDocument.SaveOperationType, delegate: Any?, didSave didSaveSelector: Selector?,
                                    contextInfo: UnsafeMutableRawPointer?) {
        let defaults = saveAsDefaults
        saveAsDefaults = nil	// 断ったとき・ほかのシートを待っている間に、ほかのパネルのものにならないように
        guard savePanelCallback == nil, !(windowForSheet?.attachedSheet is NSSavePanel) else {
            windowForSheet?.bringToUser()
            if let delegate { reply(delegate, didSaveSelector, false, contextInfo) }
            return
        }
        let callback = SaveCallback { [self] saved in
            savePanelCallback = nil
            if let delegate { reply(delegate, didSaveSelector, saved, contextInfo) }
        }
        savePanelCallback = callback
        // ほかのシート（「指定行へジャンプ」など）が出ている窓口でも、保存のパネルはどこにも出ない：見せて、終わってから
        if let window = windowForSheet, !window.isVisible || window.attachedSheet != nil { window.bringToUser() }
        whenSheetsEnd(panelToo: false) { [self] closed in
            guard !closed else { return callback.done(false) }
            saveAsDefaults = defaults
            showSavePanel(for: saveOperation, callback: callback)
        }
    }

    /// クロージャの中では super を直接呼べない（下の showError も）
    private func showSavePanel(for saveOperation: NSDocument.SaveOperationType, callback: SaveCallback) {
        super.runModalSavePanel(for: saveOperation, delegate: SaveCallback.receiver(for: callback),
                                didSave: #selector(SaveCallback.document(_:didSave:contextInfo:)), contextInfo: nil)
    }

    /// 1.0.2（卡死测试）：保存できなかったときのメッセージは、その文書のタブを見せてから出す。「すべて上書き保存」・自動保存では、隠れているタブの
    /// 保存が失敗することもある。メッセージが見えない窓口に付くと、だれも気づかない（全部保存できたように見え、その文書の自動保存もそこで止まった）。
    /// ユーザーがほかの窓口で保存のパネル・確認に答えている途中なら（自動保存）、それが終わってから：タブを替えると、書きかけのパネルが消える（TabGroup.hide）
    override func presentError(_ error: Error, modalFor window: NSWindow, delegate: Any?, didPresent didPresentSelector: Selector?,
                               contextInfo: UnsafeMutableRawPointer?) {
        guard (error as? CocoaError)?.code != .userCancelled else {
            return super.presentError(error, modalFor: window, delegate: delegate, didPresent: didPresentSelector, contextInfo: contextInfo)
        }
        let hadWindow = !windowControllers.isEmpty
        let answered = {
            guard let object = delegate as? NSObject, let didPresentSelector else { return }
            typealias Reply = @convention(c) (NSObject, Selector, Bool, UnsafeMutableRawPointer?) -> Void
            unsafeBitCast(object.method(for: didPresentSelector), to: Reply.self)(object, didPresentSelector, false, contextInfo)
        }
        Self.when {
            !Self.isAnswering(besides: window)
        } then: { [self] in
            if hadWindow, windowControllers.isEmpty { return answered() }	// 待っている間に閉じた：もう見せる窓口がない
            if NSApp.isActive {
                window.bringToUser()
            } else if !window.isVisible, let controller = window.windowController as? EditorWindowController {
                TabGroup.activate(ObjectIdentifier(controller))	// 自動保存：ほかの App を使っている間は、こちらからは手前に出さない（メッセージが出るときに macOS が出す。前も同じ）
            }
            guard (error as NSError).recoveryAttempter == nil else {	// 選べるボタンがあるものは macOS に任せる
                return showError(error, modalFor: window, delegate: delegate, didPresent: didPresentSelector, contextInfo: contextInfo)
            }
            // macOS の出し方（modalDelegate）では、ほかのタブへ移って窓口を隠すと、メッセージが窓口から外れて、戻っても出てこない（答えも来ない。
            // その文書を閉じると、ほかの窓口の上に出た）。completionHandler なら、ほかの確認と同じく、隠しても残る
            let alert = NSAlert(error: error)
            // macOS の出し方と同じ見た目に：三角の右下の App のアイコンは、icon を設定したときだけ付く（既定のものと同じオブジェクトでは付かない）
            alert.icon = NSImage(named: NSImage.applicationIconName)?.copy() as? NSImage
            Self.show(alert, on: window) { _ in answered() }
            errorSheet = alert.window
        }
    }
    /// いちばん後の「保存できませんでした」。答えるまで、窓口のシート
    private weak var errorSheet: NSWindow?

    private func showError(_ error: Error, modalFor window: NSWindow, delegate: Any?, didPresent didPresentSelector: Selector?, contextInfo: UnsafeMutableRawPointer?) {
        super.presentError(error, modalFor: window, delegate: delegate, didPresent: didPresentSelector, contextInfo: contextInfo)
    }

    /// ユーザーが、window のほかで、保存のパネル・確認などに答えている途中か。今の入力先と、window を見せると隠れるタブを調べる
    private static func isAnswering(besides window: NSWindow) -> Bool {
        if let modal = NSApp.modalWindow, modal !== JSMacroRunner.cancelPanelWindow { return true }
        let hiding = TabGroup.isGrouping && !window.isVisible ? (window.windowController as? EditorWindowController).flatMap(TabGroup.group) : nil
        return EditorWindowController.allControllers.contains { tab in
            guard let other = tab.window, other !== window, other.isVisible, other.attachedSheet != nil else { return false }
            return other.isMainWindow || (hiding != nil && !other.isFullScreen && TabGroup.group(of: tab) == hiding)
        }
    }

    /// 第 58 步：ビューモードで同じファイルに保存しようとしたときのメッセージ。単体テストで差し替える
    static var viewModeSaveMessage: ((String) -> Void)?

    /// 第 58 步：ビューモードで閉じるときの問い合わせ。単体テストで差し替える（文書、メッセージ、答え）
    static var viewModeCloseQuestion: ((SakuraDocument, String, @escaping (NSApplication.ModalResponse) -> Void) -> Void)?
    /// 名前を付けて保存が終わるまで持っておく
    private var pendingSaveCallback: SaveCallback?

    /// STR_ERR_DLGEDITDOC30（「%s\nは変更されています。 閉じる前に保存しますか？…」）
    var viewModeCloseMessage: String {
        String(format: EditorTextView.printfToCocoa(EditorCore.resourceString(EditorTextView.ViewModeString.closeViewModified)),
               displayName ?? "").trimmingCharacters(in: .newlines)
    }

    private func askViewModeClose(_ completion: @escaping (NSApplication.ModalResponse) -> Void) {
        let message = viewModeCloseMessage
        if let hook = Self.viewModeCloseQuestion {
            hook(self, message, completion)
            return
        }
        let alert = NSAlert()
        alert.alertStyle = .informational	// 原版 MB_ICONQUESTION
        alert.messageText = message
        alert.addButton(withTitle: L10n.tr("はい", comment: "メッセージボックス"))
        alert.addButton(withTitle: L10n.tr("いいえ", comment: "メッセージボックス"))
        alert.addButton(withTitle: L10n.tr("キャンセル", comment: "メッセージボックス")).keyEquivalent = "\u{1b}"
        present(alert, completion: completion)
    }

    /// canClose の返事（document:shouldClose:contextInfo:）。document は自分：前は nil を渡していたので、
    /// ビューモードで変更した文書は「すべて閉じる」で「いいえ」と答えても閉じなかった（1.0.2）
    private func reply(_ delegate: Any, _ selector: Selector?, _ shouldClose: Bool, _ contextInfo: UnsafeMutableRawPointer?) {
        guard let selector, let object = delegate as? NSObject else { return }
        typealias Reply = @convention(c) (NSObject, Selector, NSDocument, Bool, UnsafeMutableRawPointer?) -> Void
        let imp = object.method(for: selector)
        unsafeBitCast(imp, to: Reply.self)(object, selector, self, shouldClose, contextInfo)
    }

    /// 无题的文档与原版一样显示「(無題)」。Grep の窓口は条件（原版のタイトル $h：32 文字まで、長いときは「...」）
    override var displayName: String! {
        get {
            if isGrepMode && fileURL == nil {
                let key = grepKey as NSString
                return key.length > 32 ? key.substring(to: 32) + "..." : grepKey
            }
            // 第 63 步：アウトプットウィンドウ（原版のタイトル ${w?…$:アウトプット$:…$}）
            if isOutputMode && fileURL == nil { return EditorCore.resourceString(34876) }	// STR_CAPTION_ACTIVE_OUTPUT
            // 第 72 步（差異表 4）：無題は通し番号つき「(無題)1」（原版のキャプション $n・タブ・ウィンドウ一覧の m_nId）
            return fileURL == nil ? L10n.tr("(無題)", comment: "無題の文書の名前（原版 STR_NO_TITLE1）") + String(EditorTextView.untitledNumber(for: editor)) : super.displayName
        }
        set { super.displayName = newValue }
    }

    // MARK: - 菜单

    override func validateUserInterfaceItem(_ item: NSValidatedUserInterfaceItem) -> Bool {
        // 第 47 步：印刷プレビュー中は印刷の機能だけ（原版 HandleCommand は F_PRINT_PREVIEW 以外を受け付けず、メニューも消す）
        if isPrintPreview {
            switch item.action {
            case #selector(printCommand(_:)), #selector(printPreviewCommand(_:)), #selector(printPageSetupCommand(_:)):
                return true
            default:
                return false
            }
        }
        return validateFileCommand(item) ?? super.validateUserInterfaceItem(item)	// 第 34 步：FileCommands.swift
    }

    // MARK: - 印刷（第 47 步。PrintPreview.swift、PrintSettingDialog.swift）

    /// 印刷プレビュー中
    var isPrintPreview: Bool {
        editorWindowController?.printPreview != nil
    }

    /// F_PRINT 印刷（原版 Command_PRINT：プレビューを開いてから印刷）。
    /// プレビュー中は操作バーの「印刷」と同じ（原版はプレビュー中は受け付けないが、Mac は ⌘P で印刷できるように）
    @objc func printCommand(_ sender: Any?) {
        guard let controller = editorWindowController else { return }
        if controller.printPreview == nil { controller.togglePrintPreview() }
        controller.printPreview?.print()
    }

    /// F_PRINT_PREVIEW 印刷プレビュー（オン／オフ）
    @objc func printPreviewCommand(_ sender: Any?) {
        editorWindowController?.togglePrintPreview()
    }

    /// F_PRINT_PAGESETUP 印刷ページ設定
    @objc func printPageSetupCommand(_ sender: Any?) {
        editorWindowController?.showPrintSetting()
    }

    /// 印刷プレビュー中に窓を閉じる操作はプレビューを閉じる（原版 WM_SYSCOMMAND の SC_CLOSE）
    override func shouldCloseWindowController(_ windowController: NSWindowController, delegate: Any?,
                                              shouldClose shouldCloseSelector: Selector?, contextInfo: UnsafeMutableRawPointer?) {
        if let controller = windowController as? EditorWindowController, let preview = controller.printPreview {
            preview.close()
            if let delegate { reply(delegate, shouldCloseSelector, false, contextInfo) }
            return
        }
        super.shouldCloseWindowController(windowController, delegate: delegate, shouldClose: shouldCloseSelector, contextInfo: contextInfo)
    }

    // MARK: - 窗口

    override func makeWindowControllers() { makeWindowController(hidden: false) }

    /// hidden：隠れたままのタブの窓口（EditorWindowController）
    func makeWindowController(hidden: Bool) {
        LaunchTrace.mark("window_begin")
        let controller = EditorWindowController(document: editor, hidden: hidden)
        addWindowController(controller)
        LaunchTrace.mark("window_built")
        // 上次的光标位置和表示域（原版 CMruListener::OnAfterLoad。第 31 步）
        if let view = editor.restoredView {
            controller.textView.restoreView(caret: view.caret, topRow: view.viewTopLine, toEnd: view.toEnd)
        }
        // 第 42 步：ドッキングしたアウトラインを開く（原版 CNormalProcess → CDlgFuncList::Refresh）
        controller.textView.refreshOutline()
        // 第 46 步：自動保存・更新の監視のタイマー（原版 IDT_EDIT）
        fileSafety.start()
    }

    /// 開いた後の自動実行マクロを実行した（第 45 步）
    private var ranOpenedMacro = false
    /// 窓口の復元で戻した：マクロは実行しない。印がないと、あとで Finder などからこのファイルをもう一度開いたときに、編集の途中で動く
    func restoredByMacOS() { ranOpenedMacro = true }

    override func showWindows() {
        if !ranOpenedMacro { editorWindowController?.inheritTopMost() }	// 第 7 次全面重测（S37）
        super.showWindows()
        // 第 45 步：新規／開いた後の自動実行マクロ（原版 CNormalProcess・CDocFileOperation → RunAutoMacro(nMacroOnOpened)）
        if !ranOpenedMacro, let view = (windowControllers.first as? EditorWindowController)?.textView {
            ranOpenedMacro = true
            view.applyStartupIme()	// 第 72 步（差異表 15）：起動時のIME（原版 CEditWnd の SetImeMode）
            MacroCommands.runAuto("nMacroOnOpened", view: view)
        }
        if lostSomeOnLoad {
            lostSomeOnLoad = false
            showLostSomeMessage()
        }
    }

    /// 第 9 次全面测试（D81）：もう開いているこの文書を、違う文字コードで開こうとした（原版 ActiveAlreadyOpenedWindow の STR_ERR_CSHAREDATA20）
    func warnOtherEncoding(_ requested: EditorEncoding) {
        guard requested != ECEncodingAutoDetect, requested != editor.encoding else { return }
        let format = EditorTextView.printfToCocoa(EditorCore.resourceString(34657))
        EditorTextView.showMessage(String(format: format, fileURL.map { Self.displayPath($0.path) } ?? "",
                                          EditorCore.name(ofEncoding: editor.encoding), EditorCore.name(ofEncoding: requested)), style: .warning)
    }

    /// 第 72 步：単体テストで「ロード時の変換により失われました」を受ける
    static var lostSomeMessageHook: ((SakuraDocument) -> Void)?

    /// 读入时有的字符不能用这个编码表示（原版 CCodeChecker::OnFinalLoad）
    func showLostSomeMessage() {
        if let hook = Self.lostSomeMessageHook { hook(self); return }	// 第 72 步：単体テスト
        let text = L10n.tr("一部の文字情報が、ロード時の変換により失われました", comment: "STR_CODECHECKER_LOSESOME_ROAD")
        // 第 74 步（第 73 步差異表 2）：マクロの実行中は閉じるまで待つ（原版はメッセージボックスで、マクロの次の命令はその後。
        // シートだとマクロが先に進み、知らせはマクロが終わってから出る）
        if MacroHost.isRunningMacro {
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = text
            alert.runModal()
            return
        }
        showMessage(text)
    }

    /// 第 81 步：マクロの実行中に後回しにしたタイトルの更新
    private var titleSyncDeferred = false

    static func flushDeferredTitles() {
        for case let document as SakuraDocument in NSDocumentController.shared.documents where document.titleSyncDeferred {
            document.contentDidChange()
        }
    }

    /// 内容变化后，让窗口的标题（「(更新)」）和关闭按钮的标记跟上
    func contentDidChange() {
        defer { editorWindowController?.printPreview?.documentDidChange() }	// 第 8 次全面测试（A4）
        // 第 81 步：マクロの実行中は終わってから一度だけ（タイトルを設定するとタイトルバー全体を並べ直すので、
        // 編集命令 1 回の時間の半分以上を占めていた。原版もマクロの実行中は画面を描き直さない）
        if MacroHost.isRunningMacro {
            titleSyncDeferred = true
            return
        }
        titleSyncDeferred = false
        for controller in windowControllers {
            controller.synchronizeWindowTitleWithDocumentName()
            controller.window?.isDocumentEdited = isDocumentEdited
            (controller as? EditorWindowController)?.windowBarsAreStale()
        }
    }
}

/// 閉じる確認の結果（document:shouldClose:contextInfo:）を閉包で受ける（1.0.2）
final class CloseCallback: NSObject {
    let done: (Bool) -> Void

    init(_ done: @escaping (Bool) -> Void) {
        self.done = done
    }

    @objc func document(_ document: NSDocument, shouldClose: Bool, contextInfo: UnsafeMutableRawPointer?) {
        done(shouldClose)
    }
}

/// 名前を付けて保存の結果（document:didSave:contextInfo:）を閉包で受ける（第 58 步）。答えは一度だけ（1.0.2）：文書を閉じたとき（close）は、
/// こちらで先に答える。AppKit の答えは、後から来ることも、来ないこともある
final class SaveCallback: NSObject {
    private var body: ((Bool) -> Void)?
    /// 答えが来るまで自分を放さない（receiver）
    private var kept: SaveCallback?

    init(_ done: @escaping (Bool) -> Void) { body = done }

    func done(_ saved: Bool) {
        let body = body
        self.body = nil
        kept = nil
        body?(saved)
    }

    @objc func document(_ document: NSDocument, didSave: Bool, contextInfo: UnsafeMutableRawPointer?) {
        done(didSave)
    }

    /// callback の代わりに AppKit に渡すもの：AppKit は delegate を持っていてくれない。callback がもうなければ、何もしない
    static func receiver(for callback: SaveCallback) -> SaveCallback {
        let receiver = SaveCallback { [weak callback] in callback?.done($0) }
        receiver.kept = receiver
        return receiver
    }
}
