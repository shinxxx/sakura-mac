// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge

/// 第 55 步：上架前必须的命令和宏用的小命令。
///
/// - 名前を付けて保存（F_FILESAVEAS：宏 FileSaveAs）、作業中ファイルの一時出力（F_PUTFILE）、キャレット位置にファイル挿入（F_INSFILE）、
///   開く（F_FILEOPEN2：宏 FileOpen）：原版 CViewCommander_File.cpp。Mac 版是沙盒 App，只能读写用户允许过的文件，
///   不能写时 FileSaveAs 出保存对话框（位置、名字是指定的），FileOpen 出打开对话框（原版的路径不对时也是对话框）。
/// - フォントサイズ設定（F_SETFONTSIZE）：原版 Command_SETFONTSIZE。
/// - 文字カウント方法（F_SELECT_COUNT_MODE）：原版 Command_SELECT_COUNT_MODE、選択範囲情報メッセージ（PrintSelectionInfoMsg）。
/// - 再描画（F_REDRAW）：原版 RedrawAll。
extension EditorTextView {
    // MARK: - 文字カウント方法（原版 CEditWnd::m_nSelectCountMode）

    /// 共通設定 > ステータスバー「選択文字数を文字単位ではなくバイト単位で表示する」（原版 m_bDispSelCountByByte）
    static var dispSelectCountByByte: Bool {
        Ini.statusbar.bool("DispSelectCountByByte")
    }

    /// 選択文字数をバイト数で数えるか（窓口の設定が 0 のときは共通設定）
    var selectCountByByte: Bool {
        selectCountMode == 0 ? Self.dispSelectCountByByte : selectCountMode == 2
    }

    /// 原版 Command_SELECT_COUNT_MODE：0 文字数⇔バイト数トグル、1 文字数、2 バイト数（それ以外は何もしない）。設定には保存しない
    func setSelectCountMode(_ mode: Int) {
        switch mode {
        case 0:
            selectCountMode = selectCountByByte ? 1 : 2
        case 1, 2:
            selectCountMode = mode
        default:
            return
        }
        updateSelectionInfo()
    }

    /// メニュー・キー：文字数⇔バイト数トグル
    @objc func selectCountModeCommand(_ sender: Any?) {
        setSelectCountMode(0)
    }

    /// 選択範囲情報メッセージ（原版 PrintSelectionInfoMsg）。選択がなければ「box selecting」「selecting」か空
    var selectionInfoMessage: String {
        var from = EditorLayoutPosition(line: 0, x: 0)
        var to = from
        var has = false
        if let box = boxRange {
            from = EditorLayoutPosition(line: box.top, x: box.left)
            to = EditorLayoutPosition(line: box.bottom, x: box.right)
            has = box.top != box.bottom || box.left != box.right
        } else if let selection {
            from = document.layoutPosition(of: selection.from)
            to = document.layoutPosition(of: selection.to)
            has = true
        }
        // 選択した行を全部数えるので、文・選択・数え方が前と同じなら数え直さない：窓口の表示を新しくするたび（キー・マウスのイベントごと）に
        // 呼ばれるので、500 万行を全部選択している間は、何をしても 2 秒近く待たされていた。
        // changeCount は文字だけでなく、折り返し・タブ幅・フォントなど、レイアウトが変わったときも増える
        let key = SelectionInfoKey(changeCount: document.changeCount, encoding: document.encoding, hasSelection: has,
                                   from: [from.line, from.x], to: [to.line, to.x], box: isBoxSelection,
                                   selectingLock: selectingLock, byByte: selectCountByByte)
        if let last = selectionInfoCache, last.key == key { return last.message }
        selectionInfoCountedTimes += 1
        let message = document.selectionInfoMessage(hasSelection: has, from: from, to: to, box: isBoxSelection,
                                                    selectingLock: selectingLock, byByte: selectCountByByte)
        selectionInfoCache = (key, message)
        return message
    }

    /// 選択範囲情報メッセージを決めるもの（document.selectionInfoMessage が使うもの全部）
    struct SelectionInfoKey: Equatable {
        let changeCount: UInt, encoding: EditorEncoding, hasSelection: Bool
        let from: [Int], to: [Int], box: Bool, selectingLock: Bool, byByte: Bool
    }

    /// ステータスバーに選択範囲情報を出す（窓口の表示を更新するたびに呼ぶ）。
    /// 文字が変わったときだけ出し、選択がなくなったら自分の出した文字だけ消す（ほかのメッセージは消さない）
    func updateSelectionInfo() {
        guard statusBarView != nil else { return }	// 原版もステータスバーがないときは何もしない
        // インクリメンタルサーチ中は I-Search のメッセージを残す（原版は Redraw で選択範囲情報を出した後に ISearchSetStatusMsg で上書きする）
        guard !isearch.isActive else { return }
        let message = selectionInfoMessage
        if message.isEmpty {
            if let shown = selectionInfoShown {
                if statusMessage == shown { sendStatusMessage("") }
                selectionInfoShown = nil
            }
            return
        }
        guard message != selectionInfoShown else { return }
        selectionInfoShown = message
        sendStatusMessage(message, persistent: true)
    }

    // MARK: - 再描画（原版 F_REDRAW → RedrawAll）

    @objc func redrawCommand(_ sender: Any?) {
        func redraw(_ view: NSView) {
            view.needsDisplay = true
            view.subviews.forEach(redraw)
        }
        redraw(window?.contentView ?? self)
        contentDidChange(keepCaches: true, scrollsToCaret: false)	// 第 8 次全面测试（B8）：見ている所はそのまま
    }

    /// メニューのチェック（原版 IsFuncChecked の F_SELECT_COUNT_MODE：バイト数で数えるとき）
    func validateStep55MenuItem(_ menuItem: NSMenuItem) -> Bool? {
        switch menuItem.action {
        case #selector(selectCountModeCommand(_:)):
            menuItem.state = selectCountByByte ? .on : .off
            return true
        case #selector(autoScrollCommand(_:)), #selector(redrawCommand(_:)):
            return true
        default:
            return nil
        }
    }

    // MARK: - 名前を付けて保存（原版 Command_FILESAVEAS、宏 FileSaveAs）

    /// charset：-1（CODE_NONE）か今と同じなら変えない。eol：.none は変換しない。保存できたら true
    @discardableResult
    func macroFileSaveAs(_ path: String, charset: Int, eol: EditorEol) -> Bool {
        if charset != -1 && EditorCore.isValidEncoding(charset) && charset != document.encoding {
            // 原版：BOM は今の（変える前の）文字コードの既定（CCodeTypeName(GetDocumentEncoding()).IsBomDefOn()）
            document.setEncoding(charset, bom: EditorCore.bomDefault(document.encoding))
            window?.windowController?.synchronizeWindowTitleWithDocumentName()
        }
        let url = URL(fileURLWithPath: path)
        let settings = SakuraDocument.SaveSettings(encoding: document.encoding, bom: document.hasBOM, eol: eol)
        if let sakuraDocument {
            guard let error = sakuraDocument.macroSave(to: url, settings: settings) else { return true }
            if (error as? CocoaError)?.code == .userCancelled { return false }	// 保存前の確認で中断
            // 沙盒で書けない：保存のダイアログ（指定の場所・名前）で選んでもらうと書ける
            guard let chosen = MacroHost.fileDialog(true, path) else { return false }
            return sakuraDocument.macroSave(to: URL(fileURLWithPath: chosen), settings: settings) == nil
        }
        // 文書の窓口がない（単体テスト）：核心库で直接保存する
        let result = document.save(to: path, encoding: settings.encoding, bom: settings.bom, eol: eol)
        if eol != EditorEol.none { contentDidChange(scrollsToCaret: false) }
        return result == .success || result == .lostSome
    }

    // MARK: - 作業中ファイルの一時出力（原版 Command_PUTFILE）

    /// charset：99（CODE_AUTODETECT）は今の文字コード。option 0x01：選択範囲だけ（選択がなければ空）。文書の名前・更新の印は変わらない
    @discardableResult
    func macroPutFile(_ path: String, charset: Int, option: Int) -> Bool {
        guard !path.isEmpty else { return false }
        let encoding = charset == Int(ECEncodingAutoDetect) ? document.encoding : charset
        let result = document.putFile(path: path, encoding: encoding, selection: option & 0x01 != 0 ? macroSelectedText : nil)
        switch result {
        case .success, .lostSome:
            return true
        default:
            MacroHost.showWarning(String(format: L10n.tr("'%@'\nファイルを保存できません。\nパスが存在しないか、他のアプリケーションで使用されている可能性があります。",
                                                       comment: "STR_SAVEAGENT_OTHER_APP"), path))
            return false
        }
    }

    // MARK: - キャレット位置にファイル挿入（原版 Command_INSFILE）

    /// charset：99（CODE_AUTODETECT）は履歴の文字コードか今の文字コード。選択範囲は置き換え、そのあと挿入した部分を選ぶ
    @discardableResult
    func macroInsertFile(_ path: String, charset: Int) -> Bool {
        guard !path.isEmpty else { return false }
        let selectionFrom = boxRange == nil ? selection?.from : nil
        guard let text = document.readFileForInsert(path: path, encoding: charset) else {
            MacroHost.showWarning(String(format: L10n.tr("file open error [%@]\r\n", comment: "STR_GREP_ERR_FILEOPEN"), path))
            return false
        }
        macroInsertText(text)
        if let selectionFrom { setSelection(from: selectionFrom, to: caret) }	// 原版：挿入された部分を選択状態に
        return true
    }

    // MARK: - フォントサイズ設定（原版 Command_SETFONTSIZE）

    /// fontSize：1/10 ポイント（0 なら shift で拡大・縮小）。mode：0 共通設定のフォント、1 タイプ別設定のフォント、2 一時的
    func macroSetFontSize(_ fontSize: Int, shift: Int, mode: Int) {
        guard (0...2).contains(mode) else { return }
        if mode == 2 {
            if fontSize != 0 {
                Self.setTemporaryFontSize(Int((Double(min(max(fontSize, 10), 720)) / 10).rounded()))
            } else if shift != 0 {
                Self.zoomFont(steps: shift)
            }
            return
        }
        // 共通設定（mode 0）・タイプ別設定（mode 1）：今のフォントの大きさ（1/10 ポイント）
        let typeSection = Ini.type(document.typeIndex)
        let useTypeFont = mode == 1 && typeSection.bool("bUseTypeFont")
        var base = Self.fontSize * 10
        if useTypeFont, let size = typeSection.int("nPointSize"), size > 0 {
            base = size
        }
        var pointSize: Int
        if fontSize != 0 {
            pointSize = min(max(fontSize, 10), 720)
        } else if shift != 0 {
            var size = 0.0
            var zoom = 1.0
            guard EditorCore.zoomFontSize(Double(base) / 10, zoom: 1.0, steps: shift, unit: 0.5, size: &size, newZoom: &zoom) else { return }
            pointSize = Int(size * 10)
        } else {
            return
        }
        if mode == 0 {
            let font = NSFont(name: Self.fontName, size: CGFloat(pointSize) / 10) ?? Self.currentFont
            Self.setFont(NSFontManager.shared.convert(font, toSize: CGFloat(pointSize) / 10))
            return
        }
        // タイプ別設定のフォント（原版：m_bUseTypeFont を有効にして m_lf、m_nPointSize を変える）
        var values: [String: String] = ["bUseTypeFont": "1", "nPointSize": String(pointSize)]
        var lf = typeSection.string("lf", default: "").split(separator: ",")
            .map { Int($0.trimmingCharacters(in: .whitespaces)) ?? 0 }
        if !useTypeFont || lf.count != 13 {
            lf = [0, 0, 0, 0, 400, 0, 0, 0, 1, 0, 0, 0, 0]
            values["lfFaceName"] = Self.fontName
        }
        lf[0] = -Int((Double(pointSize) * 96 / 720).rounded())	// 原版 DpiPointsToPixels（96 DPI）
        values["lf"] = lf.map(String.init).joined(separator: ",")
        let index = document.typeIndex
        typeSection.set(values)
        // 第 8 次全面测试（C9）：画面にもタイプ別フォントで出す（原版 PM_CHANGESETTING_FONTSIZE を全部の窓口へ）
        NotificationCenter.default.post(name: TypeSettingsWindowController.didChangeNotification, object: nil, userInfo: ["index": index])
    }
}

extension SakuraDocument {
    /// 宏 FileSaveAs：保存のダイアログを出さずに、指定の文字コード・BOM・改行コードで保存する（保存前の確認・バックアップ・自動実行マクロは普通の保存と同じ）。
    /// 保存が終わるまで待つ。保存できなかったらそのエラー（保存前の確認で中断したときは userCancelled）
    func macroSave(to url: URL, settings: SaveSettings) -> Error? {
        let timeout = Self.macroSaveTimeout
        macroSaveSettings = settings
        var finished = false
        var saveError: Error? = CocoaError(.fileWriteUnknown)
        save(to: url, ofType: fileType ?? "public.plain-text", for: .saveAsOperation) { error in
            saveError = error
            finished = true
        }
        var deadline = Date().addingTimeInterval(timeout)
        // 第 65 步：保存前の確認（文字が失われる・改行コードの混在）のシートを押せるように、イベントも配る
        // （RunLoop.run だけではクリック・キーが窓口に届かず、確認が閉じられないまま待ち続けた）
        while !finished && Date() < deadline {
            if let event = NSApp.nextEvent(matching: .any, until: Date().addingTimeInterval(0.05), inMode: .default, dequeue: true) {
                NSApp.sendEvent(event)
            }
            // 第 7 次全面重测（S46）：確認に答えるまで・大きいファイルを書いている間はいつまでも待つ
            // （以前は 60 秒で失敗とみなして、保存のダイアログがもう一つ出た）
            if isWaitingForAnswer { deadline = Date().addingTimeInterval(timeout) }
            // 「マクロ実行中・・・」の窓口がモーダルで出ていると、確認のシートを押せない
            if hasSheet { JSMacroRunner.suspendCancelPanel() }
        }
        JSMacroRunner.resumeCancelPanel()
        macroSaveSettings = nil
        return saveError
    }
}

extension SakuraDocument {
    /// macroSave で返事がないとき失敗とみなすまでの秒数（単体テストで短くする）
    static var macroSaveTimeout: TimeInterval = 60

    /// この文書の確認のシートかダイアログが出ている・長い処理の途中
    var isWaitingForAnswer: Bool {
        let modal = NSApp.modalWindow
        return (modal != nil && modal !== JSMacroRunner.cancelPanelWindow) || hasSheet || !LongOperationProgress.active.isEmpty
    }

    private var hasSheet: Bool { windowControllers.contains { $0.window?.attachedSheet != nil } }
}

extension MacroHost {
    /// 開く（原版 Command_FILEOPEN：宏 FileOpen）。読めないファイル（沙盒で許可がない・ない）は、その場所で開くダイアログ。
    /// 単体テストで差し替える。引数はファイル、文字コード（99 は自動選択）、ビューモードで開くか、ダイアログの既定のファイル名（第 8 次全面测试 C14）
    static var openFile: (String, Int, Bool, String) -> Void = { path, charset, viewMode, defaultName in
        let controller = NSDocumentController.shared
        let url = URL(fileURLWithPath: path)
        let hasCharset = charset != Int(ECEncodingAutoDetect) && EditorCore.isValidEncoding(charset)
        if path.isEmpty || !FileManager.default.isReadableFile(atPath: url.path) {
            if let sakura = controller as? SakuraDocumentController {
                sakura.nextOpenPanelDirectory = path.isEmpty ? defaultOpenLocation(defaultName) : url.deletingLastPathComponent()
                if hasCharset { sakura.nextOpenPanelEncoding = charset }
                sakura.nextOpenViewMode = viewMode
            }
            controller.openDocument(nil)
            return
        }
        let key = SakuraDocument.encodingKey(url)
        if hasCharset { SakuraDocument.requestedEncodings[key] = charset }
        if viewMode { SakuraDocument.requestedViewModes.insert(key) }
        controller.openDocument(withContentsOf: url, display: true) { _, _, error in
            if let error { NSApp.presentError(error) }
        }
    }

    /// 宏 FileOpen の既定のファイル名（4 つ目）で最初に出すところ：フォルダーならその中、今あるファイルならそのファイル、
    /// フォルダーだけあるときはそのフォルダー（原版 Command_FILEOPEN の defaultName）。どれもなければ nil（いつもの場所）
    static func defaultOpenLocation(_ name: String) -> URL? {
        guard !name.isEmpty else { return nil }
        let url = URL(fileURLWithPath: name), folder = url.deletingLastPathComponent()
        let manager = FileManager.default
        if manager.fileExists(atPath: url.path) { return url }
        return manager.fileExists(atPath: folder.path) ? folder : nil
    }

    /// 警告のメッセージボックス（原版 WarningMessage）。単体テストで差し替える
    static var showWarning: (String) -> Void = { message in
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = AboutPanel.appName
        alert.informativeText = message
        alert.runModal()
    }
}
