// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge

/// ファイル菜单的命令（计划第 34 步。原版 CViewCommander_File.cpp、CDocFileOperation.cpp）。
///
/// - 閉じて(無題)：保存的确认之后，同一个窗口变成新文档
/// - 閉じて開く：保存的确认之后出「開く」对话框，选的文件在同一个窗口打开（取消时原来的文件留着）
/// - 保存して閉じる、上書き保存(限定動作)、すべて上書き保存（无题的窗口不保存）
/// - ○○で開き直す、開き直す：用指定的编码重新读入（修改过时先确认），光标和表示域留在原来的地方
/// 保存的确认用 macOS 的对话框（NSDocument.canClose），内容与原版相同（保存、不保存、取消）。
extension SakuraDocument {
    /// ○○で開き直す 的功能编号 → 编码（F_FILE_REOPEN_SJIS 等）。開き直す（30119）是现在的编码
    static let reopenEncodings: [Int: EditorEncoding] = [
        30111: ECEncodingSJIS,		// F_FILE_REOPEN_SJIS
        30112: ECEncodingJIS,		// F_FILE_REOPEN_JIS
        30113: ECEncodingEUC,		// F_FILE_REOPEN_EUC
        30114: ECEncodingUTF16LE,	// F_FILE_REOPEN_UNICODE
        30115: ECEncodingUTF8,		// F_FILE_REOPEN_UTF8
        30116: ECEncodingUTF7,		// F_FILE_REOPEN_UTF7
        30117: ECEncodingUTF16BE,	// F_FILE_REOPEN_UNICODEBE
        30118: ECEncodingCESU8,		// F_FILE_REOPEN_CESU8
        30122: ECEncodingLatin1,	// F_FILE_REOPEN_LATIN1
    ]
    static let reopenCurrent = 30119	// F_FILE_REOPEN

    var editorWindowController: EditorWindowController? {
        windowControllers.lazy.compactMap { $0 as? EditorWindowController }.first
    }

    // MARK: - 開き直す

    /// 重新读入前的确认（原版 STR_ERR_CEDITVIEW_CMD29）。单元测试换成不出对话框的。参数是路径，返回 true 继续
    static var confirmReload: (String) -> Bool = { path in
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = String(format: L10n.tr("%@\n\nこのファイルは変更されています。\n再ロードを行うと変更が失われますが、よろしいですか?",
                                                             comment: "STR_ERR_CEDITVIEW_CMD29"), path)
        alert.addButton(withTitle: L10n.tr("OK", comment: "メッセージボックス"))
        alert.addButton(withTitle: L10n.tr("キャンセル", comment: "メッセージボックス"))
        return alert.runModal() == .alertFirstButtonReturn
    }

    /// 读不了文件时的错误（没有了、没有读取的权限、其他原因）
    static func readError(_ url: URL, _ result: EditorResult = .failed) -> CocoaError {
        if result == .lineTooLong {	// 1.0.2（卡死测试）：前は読んでいる途中で App ごと終了した
            return CocoaError(.fileReadTooLarge, userInfo: [NSURLErrorKey: url, NSFilePathErrorKey: url.path,
                NSLocalizedRecoverySuggestionErrorKey: L10n.tr("改行のない部分が長すぎます（1 行は 512 MB まで）。", comment: "開けなかったとき（Mac 版）")])
        }
        let code: CocoaError.Code
        if !FileManager.default.fileExists(atPath: url.path) {
            code = .fileReadNoSuchFile
        } else if !FileManager.default.isReadableFile(atPath: url.path) {
            code = .fileReadNoPermission
        } else {
            code = .fileReadUnknown
        }
        return CocoaError(code, userInfo: [NSURLErrorKey: url, NSFilePathErrorKey: url.path])
    }

    /// 在这个窗口读文件失败时告诉用户。单元测试换成不出对话框的
    static var presentReadError: (Error) -> Void = { NSApp.presentError($0) }

    /// ○○で開き直す（F_FILE_REOPEN_*）：功能编号从菜单项的 tag、CommandSender 取得
    @objc func reopenWithEncoding(_ sender: Any?) {
        guard let code = EditorTextView.commandCode(of: sender) else { return }
        let confirm = (sender as? CommandSender)?.option ?? 0 == 0	// マクロの FileReopen(1)：確認しない（原版 bNoConfirm）
        if code == Self.reopenCurrent {
            reopen(encoding: editor.encoding, confirm: confirm)
        } else if let encoding = Self.reopenEncodings[code] {
            reopen(encoding: encoding, confirm: confirm)
        }
    }

    /// 用这个编码重新读入（原版 Command_FILE_REOPEN → CDocFileOperation::ReloadCurrentFile）
    func reopen(encoding: EditorEncoding, confirm: Bool = true) {
        guard let url = fileURL, FileManager.default.fileExists(atPath: url.path) else {
            // ファイルが存在しない：文字コードだけ設定（BOM は標準設定）
            editor.setEncoding(encoding, bom: EditorCore.bomDefault(encoding))
            contentDidChange()
            return
        }
        if confirm && editor.isModified && !Self.confirmReload(url.path) { return }
        guard let view = editorWindowController?.textView else { return }
        // 第 9 次全面测试（B42）：今のブックマークとタイプを履歴に入れてから読み直す（読んだ後に核心库が履歴から戻す。
        // 原版 CMruListener::OnBeforeLoad「再ロード用に現在ファイルをMRU登録しておく」）。前は開き直すとブックマークが全部消えていた
        addToRecent()
        // カーソル位置と表示域を保存して、読み直した後で戻す
        let caret = view.caret
        let top = view.topVisibleRow
        // 性能第 5 步：大文件显示进度（读到一半停下的话现在的内容就没有了，所以没有取消）
        // 第 7 次全面重测（S5）：读不了时 editor 的内容原样留着（核心库的 Document::Open 读出来以后才清空），告诉用户原因
        let fileTime = Self.modificationDate(url.path)	// 読む前の日時（FileSafetyAgent.storeFileTime）
        let result = editor.withProgress(progress(url.lastPathComponent, cancellable: false)) {
            editor.open(path: url.path, encoding: encoding)
        }
        guard result == .success || result == .lostSome else {
            Self.presentReadError(Self.readError(url, result))
            return
        }
        applyLostSome(result == .lostSome, to: editor)	// 第 9 次全面测试（C53）
        fileModificationDate = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
        editor.unwritable = Self.isUnwritable(url.path)	// 第 7 次全面重测（S7）：権限が変わっていたら
        // 第 46 步：更新の監視。読み込むと更新監視方法は既定に戻る（原版 CLoadAgent::OnLoad → CEditDoc::InitDoc）
        fileSafety.watchUpdate = .query
        fileSafety.storeFileTime(url, beforeReading: fileTime)
        forgetPreviousText()
        view.textChanged()
        view.restoreView(caret: caret, topRow: top, toEnd: false)	// 范围外时 setCaret 收到范围内
        view.refreshOutline()	// 第 42 步：アウトラインを再解析（原版 CLoadAgent → Refresh）
        contentDidChange()
        if result == .lostSome {
            showLostSomeMessage()
        }
        runOpenedMacro()
    }

    // MARK: - 閉じて(無題)、閉じて開く

    /// 閉じて(無題)（F_FILECLOSE）
    @objc func closeToUntitled(_ sender: Any?) {
        confirmClose { [weak self] in
            self?.resetToUntitled()
            self?.runOpenedMacro()	// 第 9 次全面测试（D83）：原版 CDocFileOperation::FileClose も「オープン後自動実行マクロ」を実行する
        }
    }

    /// 閉じて開く（F_FILECLOSE_OPEN）：「開く」で取消したときは元のファイルが残る（原版も同じ）
    @objc func closeAndOpen(_ sender: Any?) {
        confirmClose { [weak self] in
            guard let self else { return }
            let confirmed = self.editor.changeCount
            let panel = NSOpenPanel()
            panel.allowsMultipleSelection = true
            NSDocumentController.shared.beginOpenPanel(panel, forTypes: nil) { result in
                guard result == NSApplication.ModalResponse.OK.rawValue else { return }
                self.closeAndOpenChosen(panel.urls, confirmed: confirmed)
            }
        }
    }

    /// 「閉じて開く」で選んだファイルを開く。confirmed は保存の確認をしたときの editor.changeCount。
    /// 第 7 次全面重测（S12）：「開く」のダイアログは窓口をふさがないので、出ている間も文字を打てる。
    /// 確認の後で変わっていたら、もう一度確認してから閉じる（打った文字を黙って捨てない）
    func closeAndOpenChosen(_ urls: [URL], confirmed: UInt) {
        guard let first = urls.first else { return }
        let open = { [self] in
            // 第 8 次全面测试（C4）：「開く」のダイアログが出ている間にこの窓口が閉じられていたら、全部を新しい窓口に開く
            // （前は閉じた文書に読み込んで、画面には何も出なかった）
            let closed = windowControllers.isEmpty
            if !closed { replace(with: first) }
            SequentialOpener.open(closed ? urls : Array(urls.dropFirst())) {}	// 他のファイルは新規ウィンドウ
        }
        guard !windowControllers.isEmpty, editor.changeCount != confirmed else { return open() }
        // もう一度聞いて「キャンセル」なら開かない：「開く」で選んだ文字コード・「読み取り専用」を残さない（次に Finder から開いたときに使われる）
        let keys = urls.map(Self.encodingKey), viewModes = keys.filter { Self.requestedViewModes.contains($0) }
        let encodings = keys.compactMap { key in Self.requestedEncodings[key].map { (key, $0) } }
        keys.forEach(Self.clearRequests)
        confirmClose {
            for (key, encoding) in encodings { Self.requestedEncodings[key] = encoding }
            Self.requestedViewModes.formUnion(viewModes)
            open()
        }
    }

    /// 第 65 步：同じ窓口にファイルを読めるか（原版 CEditDoc::IsAcceptLoad：未変更・無題・Grep でもアウトプットでもない）
    var isAcceptLoad: Bool {
        !editor.isModified && !editor.isEncodingChanged && fileURL == nil && !isGrepMode && !isOutputMode
    }

    /// 第 65 步：宏 FileOpen で同じ窓口に読む（原版 CDocFileOperation::FileLoad → DoLoadFlow）。
    /// 前回と違う文字コードなら問い合わせる（原版 CMruListener::OnBeforeLoad。replace(with:) の中）
    func macroLoad(_ url: URL, charset: Int, viewMode: Bool = false) {
        // エイリアスは先に、指しているファイルに替える：replace(with:) が見るのは、そのファイルの文字コードの指定
        let url = Self.linkTarget(url, parent: editorWindowController?.window)
        if charset != Int(ECEncodingAutoDetect) && EditorCore.isValidEncoding(charset) {
            Self.requestedEncodings[Self.encodingKey(url)] = charset
        }
        replace(with: url, viewMode: viewMode)
    }

    /// 保存的确认（原版 CEditDoc::OnFileClose）之后执行 then。取消时什么也不做
    func confirmClose(then: @escaping () -> Void) {
        // 第 103 步：マクロの実行中は原版と同じくモーダルで聞き、答えが出て（保存が終わって）から戻る。
        // マクロの次の命令は閉じた後の文書で続く（原版 CEditDoc::OnFileClose の MYMESSAGEBOX）
        if MacroHost.isRunningMacro, grepRunner == nil, !isGrepMode, !isOutputMode, !editor.viewMode, isDocumentEdited {
            if macroConfirmClose() { then() }
            return
        }
        CloseConfirmation(then: then).ask(self)
    }

    /// 第 103 步：マクロ実行中の閉じる前の保存確認（原版 OnFileClose。ビューモード・Grep は今まで通り）。
    /// 文字コードセットだけ変わったときは STR_CHANGE_CHARSET、ほかは STR_ERR_DLGEDITDOC31。はい＝保存（無題は名前を付けて）して閉じる、
    /// いいえ＝保存しないで閉じる、キャンセル＝閉じない。閉じてよければ true
    func macroConfirmClose() -> Bool {
        let title = fileURL.map { Self.displayPath($0.path) } ?? (displayName ?? "")
        let id = editor.isEncodingChanged ? 34871 : 34329	// STR_CHANGE_CHARSET、STR_ERR_DLGEDITDOC31
        let message = String(format: EditorTextView.printfToCocoa(EditorCore.resourceString(id)), title)
        windowControllers.first?.window?.bringToUser()
        switch Self.macroCloseQuestion(message) {
        case 6:	// IDYES
            return saveAndWait()
        case 7:	// IDNO
            return true
        default:
            return false
        }
    }

    /// 第 103 步：マクロ実行中の保存確認（はい・いいえ・キャンセル。戻り値は IDYES 6・IDNO 7・IDCANCEL 2）。単体テストで差し替える
    static var macroCloseQuestion: (String) -> Int = { message in
        let box = MacroHost.messageBoxAlert(message, 0x23)	// MB_YESNOCANCEL | MB_ICONQUESTION
        box.alert.messageText = AboutPanel.appName
        let index = box.alert.runModal().rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
        return box.results.indices.contains(index) ? box.results[index] : 2
    }

    /// 第 103 步：上書き保存（無題は名前を付けて保存）して、終わるまで待つ（保存前の確認・保存のダイアログのイベントも配る）。保存できたら true。
    /// panel：名前のある文書でも保存のパネルを出す（名前を付けて保存）
    func saveAndWait(panel: Bool = false) -> Bool {
        guard !isRunningSaveMacro else { return false }	// 保存前の自動実行マクロの FileClose：今の保存に任せて、閉じない
        let hadWindow = !windowControllers.isEmpty
        var finished = false
        var saved = false
        let callback = SaveCallback { didSave in
            saved = didSave
            finished = true
        }
        // 性能第 10 步：一个接一个地保存（关闭・退出・全部保存）的途中，别的窗口不接受输入（保存的写出在别的线程做的期间也是）
        saveAllowsOtherWindowInput = false
        LongOperationProgress.exclusiveDepth += 1
        defer { LongOperationProgress.exclusiveDepth -= 1 }
        withExtendedLifetime(callback) {
            let receiver = SaveCallback.receiver(for: callback), didSave = #selector(SaveCallback.document(_:didSave:contextInfo:))
            if panel {
                runModalSavePanel(for: .saveAsOperation, delegate: receiver, didSave: didSave, contextInfo: nil)
            } else {
                save(withDelegate: receiver, didSave: didSave, contextInfo: nil)
            }
            // 待っている間にほかの窓口から閉じると、答えは来ないことがある
            Self.sendEvents { finished || (hadWindow && windowControllers.isEmpty) }
        }
        return saved
    }

    /// done になるまで、イベントを配りながら待つ（マクロの中で、保存のパネル・確認に答えてもらう）
    static func sendEvents(until done: () -> Bool) {
        while !done() {
            if let event = NSApp.nextEvent(matching: .any, until: Date().addingTimeInterval(0.05), inMode: .default, dequeue: true) {
                NSApp.sendEvent(event)
            }
            // 1.0.2（卡死测试）：「マクロ実行中・・・」の窓口がモーダルで出ていると、保存のパネル・確認を押せない（macroSave と同じ）
            if EditorWindowController.allControllers.contains(where: { $0.window?.attachedSheet != nil }) { JSMacroRunner.suspendCancelPanel() }
        }
        JSMacroRunner.resumeCancelPanel()
    }

    /// 内容、文件名都清除，同一个窗口变成新文档（原版 CDocFileOperation::FileClose）
    func resetToUntitled() {
        resetCount += 1
        addToRecent()		// ファイルを閉じるときのMRU登録
        editor.closeToUntitled()
        isOutputMode = false	// 第 63 步：アウトプットウィンドウで「閉じて(無題)」すると普通の窓口（原版 CEditDoc::InitDoc）
        // 第 7 次全面重测（S8）：Grep の結果の窓口も（原版 CEditDoc::InitDoc の m_bGrepMode = false）。以前はタイトルが検索した語のままだった
        isGrepMode = false
        grepKey = ""
        editor.unwritable = false	// 第 7 次全面重测（S7）：原版 CDocLocker（ファイルがない）
        viewModeForLostSome = false
        editor.viewMode = false	// 原版 CEditDoc::InitDoc。残すと、次に開いた文書にも打てない（字が失われたとき・「読み取り専用」で開いたあと）
        fileURL = nil
        refreshFilePresenter()
        loadedInPlaceURL = nil
        fileModificationDate = nil
        fileSafety.watchUpdate = .query	// 第 46 步（原版 CEditDoc::InitDoc）
        fileSafety.storeFileTime(nil)
        forgetPreviousText()
        updateChangeCount(.changeCleared)
        if let view = editorWindowController?.textView {
            view.textChanged()
            editorWindowController?.resetPinchZoom()	// ピンチの拡大はファイルを閉じるまで（折り返し方法は新しい文書のもの：textChanged の後）
            view.setCaret(EditorPosition(line: 0, column: 0))
            view.scrollRow(toTop: 0)
            view.refreshOutline()
        }
        contentDidChange()
    }

    /// 第 9 次全面测试（D93）：前の文書の移動履歴と上書きモードを残さない
    /// （原版 CEditView::OnAfterLoad・CEditWnd::InitAllViews の m_cHistory->Flush()、CEditDoc::InitDoc の SetInsMode。
    /// 初めのモードは原版も sakura.ini に入れないので、いつも挿入）
    private func forgetPreviousText() {
        editor.insertMode = true
        for pane in editorWindowController?.panes ?? [] { pane.jumpHistory = JumpHistory() }
    }

    /// シンボリックリンクを全部解決した実体のパス（realpath(3)）。URL.resolvingSymlinksInPath は「/private」を外すので
    /// /private/var/… が /var/… に戻ってしまい使えない
    static func realFileURL(_ url: URL) -> URL {
        let url = url.standardizedFileURL
        guard let resolved = url.withUnsafeFileSystemRepresentation({ $0.flatMap { realpath($0, nil) } }) else { return url }
        defer { free(resolved) }
        return URL(fileURLWithPath: String(cString: resolved))
    }

    /// 開くファイル：シンボリックリンクとエイリアスは、指しているファイル（原版 ResolvePath → ResolveShortcutLink：CEditWnd::OnDropFiles・
    /// CCommandLine）。第 8 次全面测试 C30：シンボリックリンクは「…のファイルを開けません」、エイリアスは中身の文字化けが出ていた。
    /// 指している先を読む許可がなければ（沙盒）、そのフォルダーの許可を求める。切れたリンクはそのまま返す（開くときに AppKit が知らせる）
    static func linkTarget(_ url: URL, parent: NSWindow? = nil) -> URL {
        guard url.isFileURL else { return url }
        var target = URL(fileURLWithPath: url.path)
        for _ in 0 ..< 16 {
            guard let values = try? target.resourceValues(forKeys: [.isSymbolicLinkKey, .isAliasFileKey]) else { break }
            var next: URL?
            if values.isSymbolicLink == true {
                next = realFileURL(target)
            } else if values.isAliasFile == true {
                next = try? URL(resolvingAliasFileAt: target, options: [.withoutUI, .withoutMounting])
            }
            guard let next, next.path != target.path else { break }
            target = URL(fileURLWithPath: next.path)
        }
        guard target.path != url.path else { return url }
        FolderAccess.shared.startAccess(file: target.path)
        if !FileManager.default.isReadableFile(atPath: target.path), !FolderAccess.doesNotExist(target.path) {
            _ = FolderAccess.shared.ensureAccess(paths: [target.deletingLastPathComponent().path], parent: parent, message: L10n.tr(
                "「%@」のファイルを開くには、このフォルダーへのアクセスを許可してください。", comment: "タグジャンプで開くファイルのフォルダーの許可"))
        }
        return target
    }

    /// NSDocument の読み込み・保存を通さずに fileURL を変えたあと、「ファイルが改名・移動された」の知らせが新しいファイルについて来るように
    /// 登録し直す（macOS は登録したときの場所だけを見張る。第 8 次全面测试 C37：空の窓口に読んだファイルを Finder で改名すると、
    /// 保存のときに「場所を判断できません」と出て、ファイルが 2 つになった）
    private func refreshFilePresenter() {
        guard NSFileCoordinator.filePresenters.contains(where: { $0 === self }) else { return }
        NSFileCoordinator.removeFilePresenter(self)
        NSFileCoordinator.addFilePresenter(self)
    }

    /// 这个窗口换成 url 的文件（閉じて開く）。已经在别的窗口打开时显示那个窗口，这个窗口留下无题（原版相同）
    func replace(with url: URL, viewMode: Bool = false) {
        // シンボリックリンク（/var → /private/var 等）を解決した実体のパスにする（NSDocumentController が開くときと同じ）。
        // エイリアスは指しているファイル（第 8 次全面测试 C30）
        let url = Self.realFileURL(Self.linkTarget(url, parent: editorWindowController?.window))
        let key = Self.encodingKey(url)
        // 指定された文字コードは、開かずに戻るときも残さない（第 8 次全面测试 C3）
        let encoding = Self.requestedEncodings.removeValue(forKey: key) ?? ECEncodingAutoDetect
        let viewMode = Self.requestedViewModes.remove(key) != nil || viewMode	// 第 9 次全面测试（D82）：「開く」の「読み取り専用」
        // 性能第 5 步：别的窗口正在读这个文件（大文件读的期间别的窗口照常可用）：不重复打开（SakuraDocumentController.openDocument 相同）
        if LongOperationProgress.loadingPaths.contains(key) { return }
        if NSDocumentController.shared.document(for: url) == nil, !Self.confirmOpenLargeFile(url) { return }	// 第 72 步（差異表 26）
        resetToUntitled()
        if let other = NSDocumentController.shared.document(for: url) {
            other.showWindows()
            (other as? SakuraDocument)?.warnOtherEncoding(encoding)	// 第 9 次全面测试（D81）
            return
        }
        let path = url.path
        // 性能第 5 步：大文件有进度、可以取消（取消了就留着空的无题文档）
        let fileTime = Self.modificationDate(path)	// 読む前の日時（FileSafetyAgent.storeFileTime）
        let result = editor.withProgress(progress(url.lastPathComponent, cancellable: true)) {
            Self.load(path, into: editor, encoding: encoding)
        }
        if result == .canceled {
            editor.closeToUntitled()
            editorWindowController?.textView.textChanged()
            return
        }
        guard result == .success || result == .lostSome else {
            editor.closeToUntitled()
            Self.presentReadError(Self.readError(url, result))
            return
        }
        fileURL = url
        refreshFilePresenter()
        loadedInPlaceURL = url
        if viewMode { editor.viewMode = true }	// 第 8 次全面测试（C14）：宏 FileOpen の 3 つ目（原版 SLoadInfo::bViewMode）
        applyLostSome(result == .lostSome, to: editor)	// 第 9 次全面测试（C53）
        editor.unwritable = Self.isUnwritable(path)	// 第 7 次全面重测（S7）：タイトルの「(上書き禁止)」（原版 CDocLocker::CheckWritable）
        fileModificationDate = (try? FileManager.default.attributesOfItem(atPath: path))?[.modificationDate] as? Date
        fileSafety.storeFileTime(url, beforeReading: fileTime)	// 第 46 步：更新の監視
        rememberAccess(url)
        if let view = editorWindowController?.textView {
            view.textChanged()
            if let restored = editor.restoredView {
                view.restoreView(caret: restored.caret, topRow: restored.viewTopLine, toEnd: restored.toEnd)
            } else {
                view.setCaret(EditorPosition(line: 0, column: 0))
            }
            view.refreshOutline()
            view.applyStartupIme()	// 第 72 步（差異表 15）：原版 CDocEditor::OnAfterLoad の SetImeMode
        }
        contentDidChange()
        if result == .lostSome { showLostSomeMessage() }
        runOpenedMacro()
    }

    /// 開いた後の自動実行マクロ（原版 CDocFileOperation::FileLoad・ReloadCurrentFile・FileSaveAs → RunAutoMacro(nMacroOnOpened)）。
    /// 第 7 次全面重测（S17）：同じ窓口に読んだとき・開き直したとき・名前を付けて保存したときも実行する（以前は窓口を作ったときだけだった）
    func runOpenedMacro() {
        guard let view = editorWindowController?.textView, view.window != nil else { return }
        MacroCommands.runAuto("nMacroOnOpened", view: view)
    }

    // MARK: - 保存

    /// 上書き保存できるか（原版 IsFuncEnable の F_FILESAVE：変更あり、文字コードセットの変更、無変更でも上書き）
    var canSaveInPlace: Bool {
        fileURL != nil && !editor.viewMode && (editor.isEnabled(30103) || editor.isEncodingChanged)
    }

    /// 上書き保存(限定動作)（F_FILESAVE_QUIET）：ファイル名がない（無題）ときは何もしない
    @objc func saveQuietly(_ sender: Any?) {
        guard canSaveInPlace else { return }
        save(sender)
    }

    /// 保存して閉じる（F_FILESAVECLOSE）：保存が不要なら単に閉じる。無題は「名前を付けて保存」してから閉じる
    @objc func saveAndClose(_ sender: Any?) {
        if grepRunner != nil {
            closeByCommand()	// 第 8 次全面测试（C5）：「閉じる」と同じ「Grepの処理中です。」（前は黙って閉じた）
            return
        }
        if !editor.isModified && !editor.isEncodingChanged && !canSaveInPlace {
            closeByCommand()
            return
        }
        save(withDelegate: self, didSave: #selector(SakuraDocument.document(_:didSaveForClose:contextInfo:)), contextInfo: nil)
    }

    @objc private func document(_ document: NSDocument, didSaveForClose didSave: Bool, contextInfo: UnsafeMutableRawPointer?) {
        if didSave { closeByCommand() }
    }

    /// まとめて表示の最後のタブなら(無題)を残す（原版 Command_WINCLOSE）。「閉じる」と同じ確認（canClose）を通る
    private func closeByCommand() {
        confirmClose { [weak self] in
            guard let self else { return }
            self.editorWindowController?.closingByCommand = true
            self.close()
        }
    }

    // MARK: - 菜单

    /// ファイル菜单的项目：可否执行和打勾。不是这里的项目时 nil
    func validateFileCommand(_ item: NSValidatedUserInterfaceItem) -> Bool? {
        switch item.action {
        case #selector(reopenWithEncoding(_:)):
            // 現在の文字コードにチェック（原版 IsFuncChecked）
            if let menuItem = item as? NSMenuItem {
                menuItem.state = editor.isChecked(menuItem.tag) ? .on : .off
            }
            return true
        case #selector(saveQuietly(_:)):
            return canSaveInPlace
        case #selector(save(_:)):
            // 原版 IsFuncEnable の F_FILESAVE：ビューモードでは不可。変更あり・文字コードセットの変更・「無変更でも上書きする」のときだけ
            // （全面重测第 3 次：変更がないのにツールバーの「上書き保存」が灰色にならなかった）
            // 無題の文書は isEnabled(30103) が false（パスなし）なので isModified も見る：変更があれば ⌘S で「名前を付けて保存」
            return !editor.viewMode && (editor.isModified || editor.isEncodingChanged || editor.isEnabled(30103))
        default:
            return nil
        }
    }
}

/// 保存的确认（NSDocument.canClose 的回调要 Objective-C 的选择子）
private final class CloseConfirmation: NSObject {
    let then: () -> Void
    private var keep: CloseConfirmation?

    init(then: @escaping () -> Void) {
        self.then = then
    }

    func ask(_ document: NSDocument) {
        keep = self		// 回调之前不释放
        document.canClose(withDelegate: self, shouldClose: #selector(CloseConfirmation.document(_:shouldClose:contextInfo:)), contextInfo: nil)
    }

    @objc private func document(_ document: NSDocument, shouldClose: Bool, contextInfo: UnsafeMutableRawPointer?) {
        if shouldClose { then() }
        keep = nil
    }
}

extension SakuraDocumentController {
    /// すべて上書き保存（F_FILESAVEALL）：编辑中的所有窗口执行「上書き保存(限定動作)」（无题的不保存）
    @objc func saveAllQuietly(_ sender: Any?) {
        let documents = documents.compactMap { $0 as? SakuraDocument }
        guard MacroHost.isRunningMacro else { return Self.saveOneByOne(documents, quietly: true) }
        // マクロの中では、全部保存し終わってから次の命令へ（確認・メッセージが出ていると、その後ろの文書はまだ保存していない）
        var finished = false
        LongOperationProgress.exclusiveDepth += 1
        defer { LongOperationProgress.exclusiveDepth -= 1 }
        Self.saveOneByOne(documents, quietly: true) { finished = true }
        SakuraDocument.sendEvents { finished }
    }

    /// 1.0.2（卡死测试）：一つずつ上書き保存する。保存のパネル・確認・保存できなかったときのメッセージに答えてから、次の文書へ（原版も窓口を一つずつ
    /// SendMessage で保存する）。続けて頼むと、前の文書のパネルが出る前に次の文書のタブに替わって、だれも答えられないパネルが残った。
    /// quietly：「上書き保存(限定動作)」＝無題は保存しない、窓口も手前に出さない
    static func saveOneByOne(_ documents: [SakuraDocument], quietly: Bool, completion: @escaping () -> Void = {}) {
        // シートの出ている文書は最後に：前の保存のメッセージ・閉じる確認などに答えるまで、保存が始まらないことがある。その間、ほかの文書も保存されないままになる
        let sheet = { (document: SakuraDocument) in document.windowForSheet?.attachedSheet }
        var rest = (documents.filter { sheet($0) == nil } + documents.filter { sheet($0) != nil })[...]
        func next() {
            while let document = rest.popFirst() {
                // 前の文書の答えを待っている間に閉じたものは飛ばす（「保存しない」と答えたかもしれない）
                guard shared.documents.contains(document), !quietly || document.canSaveInPlace else { continue }
                if !quietly, document.isDocumentEdited || document.fileURL == nil { document.windowForSheet?.bringToUser() }
                var finished = false, isWaiting = false
                let before = sheet(document)
                document.save {
                    finished = true
                    // 次の文書へは、今の処理が終わってから：出したままのパネルは、ほかのタブへ移ったときにキャンセルされて（TabGroup.hide）、答えはその場で
                    // 来る。そこで次の文書を手前に出すと、移った先の窓口がその後でまた上に出て、次の文書のパネルが後ろに隠れた（キーはパネルに届く）
                    if isWaiting { RunLoop.main.perform(inModes: [.common]) { next() } }
                }
                guard finished else {
                    isWaiting = true
                    if let before, sheet(document) === before { document.windowForSheet?.bringToUser() }	// それに答えるまで進まない：見せる
                    return
                }
            }
            completion()
        }
        next()
    }
}
