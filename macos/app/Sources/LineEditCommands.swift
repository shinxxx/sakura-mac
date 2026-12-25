// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge

/// 第 56 步：单词・行单位的编辑、SPACE インデント、トリム、ソート、マージ（18 个命令）。
///
/// 原版 CViewCommander_Edit_word_line.cpp（単語の左端まで削除～行の二重化）、CViewCommander_Edit_advanced.cpp
/// （Command_INDENT・Command_UNINDENT の SPACE、Command_TRIM、Command_SORT、Command_MERGE）、
/// CEditView::ConvSelectedArea（TRIM の変換）。排版・行数据的处理在核心库（SakuraCore.h 的「第 56 步」）。
extension EditorTextView {
    /// 功能编号（Funccode_x.hsrc）
    enum LineEditCode {
        static let wordDeleteToStart = 30230, wordDeleteToEnd = 30231, wordCut = 30232, wordDelete = 30233
        static let lineCutToStart = 30240, lineCutToEnd = 30241, lineDeleteToStart = 30242, lineDeleteToEnd = 30243
        static let cutLine = 30244, deleteLine = 30245, duplicateLine = 30250
        static let indentSpace = 30262, unindentSpace = 30263
        static let lTrim = 30280, rTrim = 30281, sortAsc = 30282, sortDesc = 30283, merge = 30284
    }

    // MARK: - 単語

    /// 単語の左端まで削除（F_WordDeleteToStart）：単語の左端まで選択して削除。矩形選択中は実行しない
    @objc func wordDeleteToStart(_ sender: Any?) {
        wordDeleteTo(left: true)
    }

    /// 単語の右端まで削除（F_WordDeleteToEnd）
    @objc func wordDeleteToEnd(_ sender: Any?) {
        wordDeleteTo(left: false)
    }

    private func wordDeleteTo(left: Bool) {
        guard !hasMarkedText() else { return }
        if validBoxRange != nil {
            Self.beep()	// 矩形選択状態では実行不能
            return
        }
        if isBoxSelection { clearSelection() }	// 起点に戻って選択がない矩形選択：普通の選択で（矩形選択のままだと、消えずに選択が残った）
        // 単語の左端（右端）に移動（Command_WORDLEFT・WORDRIGHT の選択あり）
        let atTop = caret.line == 0 && caret.column == 0 && caretLayoutOverride == nil
        cursorCommand(left ? .wordLeft : .wordRight, .select)
        // 第 70 步：取り消すと削除前のカーソルに戻る。左端まで：選択の終わり（原版 CMoveCaretOpe(GetSelect().GetTo())）、
        // 右端まで：選択の始め（原版 Command_WordDeleteToEnd の CMoveCaretOpe(GetSelect().GetFrom())）。
        // 第 80 步：レイアウト位置のロジック位置（行末より右なら改行の中・後ろ）
        let layoutSelection = macroLayoutSelection
        let undoCaret = document.logicPosition(of: left ? layoutSelection.to : layoutSelection.from)
        if selection != nil {
            deleteKeepingUndoCaret(undoCaret)
            return
        }
        // 第 70 步：文書の先頭では原版 Command_WORDLEFT が幅 0 の選択を始めるので、何も消さずにカーソル位置だけの 1 歩になる
        if left && atTop {
            clearSelection()
            document.recordCaretStep(caret)
            return
        }
        // 第 80 步：行末より右・文字の途中からの移動で、レイアウト位置では選択があるのに消す文字がない（原版 DeleteData：何も消さない 1 歩）
        if deleteEmptyLayoutSelection(cut: false, undoCaret: undoCaret) { return }
        clearSelection()	// 消す文字がなくても、始めただけの選択は残さない（原版 DeleteData の最後の DisableSelectArea）
        Self.beep()
    }

    /// 単語切り取り（F_WordCut）：選択があれば切り取り。なければ現在位置の単語を選択して切り取り。
    /// 単語を選択できなかったら次の文字を選ぶ
    @objc func wordCut(_ sender: Any?) {
        guard !hasMarkedText() else { return }
        if hasSelection {
            cut(sender)
            return
        }
        selectCurrentWord(sender)
        if !hasSelection { cursorCommand(.right, .select) }
        // 第 80 步：次の文字が行末より右（フリーカーソル・行末より右のキャレット）なら何も切り取らない（クリップボードは空。原版 Command_CUT）
        if deleteEmptyLayoutSelection(cut: true) { return }
        cut(sender)
    }

    /// 単語削除（F_WordDelete）：選択があれば削除。なければ現在位置の単語を選択して削除（選択できなければ一文字削除）
    @objc func wordDelete(_ sender: Any?) {
        guard !hasMarkedText() else { return }
        if !hasSelection { selectCurrentWord(sender) }
        // 第 80 步：単語がなく、キャレットが文字のない所（行末より右）なら何もしない（原版 DeleteData の IsEmptyArea）
        if !hasSelection, let o = caretLayoutOverride, isEmptyArea(o) { return }
        deleteData()
    }

    /// 第 70 步：取り消したときのカーソル位置を先に入れてから削除（または切り取り）する
    private func deleteKeepingUndoCaret(_ undoCaret: EditorPosition, cut isCut: Bool = false) {
        let cutsSelection = isCut && (validBoxRange != nil || selection != nil)
        if cutsSelection, !copySelectionForCut() { return }	// 1.0.2：剪贴板に入らなかったら消さない・取り消しの 1 歩も作らない
        document.beginEdit()
        document.appendMoveCaret(undoCaret)
        if cutsSelection { deleteSelectionForCut() } else if isCut { cut(nil) } else { deleteData() }
        document.endEdit()
    }

    /// 原版 CEditView::DeleteData：選択範囲（矩形も）を削除。選択がなければカーソル位置の一文字
    private func deleteData() {
        if let box = validBoxRange {
            deleteBoxSelection(box)	// 第 83 步
        } else if let selection {
            deleteSelected(selection)
        } else {
            deleteForward(nil)
        }
    }

    // MARK: - 行頭・行末まで（改行単位）

    /// 行頭まで切り取り（F_LineCutToStart）
    @objc func lineCutToStart(_ sender: Any?) { lineEdit(toEnd: false, cut: true) }
    /// 行末まで切り取り（F_LineCutToEnd）
    @objc func lineCutToEnd(_ sender: Any?) { lineEdit(toEnd: true, cut: true) }
    /// 行頭まで削除（F_LineDeleteToStart）
    @objc func lineDeleteToStart(_ sender: Any?) { lineEdit(toEnd: false, cut: false) }
    /// 行末まで削除（F_LineDeleteToEnd）
    @objc func lineDeleteToEnd(_ sender: Any?) { lineEdit(toEnd: true, cut: false) }

    /// 原版 Command_LineCutToStart 等：選択があればそれを切り取り（削除）。なければ論理行の先頭（改行の前）から
    /// カーソルまでを選択して切り取り（削除）。[EOF] の行、すでに行頭（行末）のときはビープ
    private func lineEdit(toEnd: Bool, cut isCut: Bool) {
        guard !hasMarkedText() else { return }
        if hasSelection {
            if isCut { cut(nil) } else { deleteData() }
            return
        }
        let line = caret.line
        guard line < document.lineCount else {
            Self.beep()
            return
        }
        // 第 70 步：原版は SetSelectArea でカーソルを動かさずに消すので、取り消すと命令の前のカーソル。
        // 第 80 步：そのロジック位置（行末より右なら改行の中・後ろ）
        let raw = caretLogicRaw
        if !toEnd {
            // 第 80 步：原版 Command_LineDeleteToStart：行頭のレイアウト位置からキャレットのレイアウト位置まで。
            // 行末より右なら改行まで消す（次の行とつながる）。文字の途中から行頭（消す文字がない）なら何も消さない 1 歩
            let top = EditorPosition(line: line, column: 0)
            let topLayout = document.layoutPosition(of: top)
            let c = caretLayout
            if topLayout.line == c.line && topLayout.x == c.x {
                Self.beep()
                return
            }
            let end = caretLayoutOverride.flatMap(afterEolPosition) ?? caret
            if Self.same(top, end) {
                if isCut { setClipboard("") }
                setCaret(top)
                document.recordCaretStep(raw)
                return
            }
            setSelection(from: top, to: end)
            deleteKeepingUndoCaret(raw, cut: isCut)
            return
        }
        let target = EditorPosition(line: line, column: lineLength(line))
        if caret.column >= target.column {
            Self.beep()
            return
        }
        setSelection(from: caret, to: target)
        deleteKeepingUndoCaret(raw, cut: isCut)
    }

    // MARK: - 行（折り返し単位）

    /// 行切り取り（F_CUT_LINE）：カーソルの排版行をコピーして削除。選択中はビープ
    @objc func cutLine(_ sender: Any?) {
        guard !hasMarkedText() else { return }
        let position = caretLayout	// 第 78 步：行末より右のキャレットの桁のまま（原版 GetCaretLayoutPos）
        guard !hasSelection, position.line < document.layoutLineCount else {
            Self.beep()
            return
        }
        // 原版 CopyCurLine（共通設定「折り返し行に改行を付けてコピー」「ラインモード貼り付けを可能にする」）
        let text = document.copyText(ofLayoutLine: position.line)
        guard setClipboard(text, line: document.editSettings.lineModePaste, cut: true) else { return }	// 1.0.2
        deleteLayoutLineKeepingCaret(position)
    }

    /// 行削除（F_DELETE_LINE）：カーソルの排版行を削除。カーソルは同じ桁（行末より右なら行末）。選択中はビープ
    @objc func deleteLine(_ sender: Any?) {
        guard !hasMarkedText() else { return }
        let position = caretLayout	// 第 78 步：行末より右のキャレットの桁のまま（原版 GetCaretLayoutPos）
        guard !hasSelection, position.line < document.layoutLineCount else {
            Self.beep()
            return
        }
        deleteLayoutLineKeepingCaret(position)
    }

    /// 第 80 步：排版行を消す（原版 Command_DELETE_LINE）。取り消したら命令の前のキャレットのロジック位置（行末より右のことも。
    /// 原版 DeleteData の CMoveCaretOpe）。フリーカーソルでは消した後のキャレットは同じレイアウト位置（原版は行末に収めない）
    func deleteLayoutLineKeepingCaret(_ position: EditorLayoutPosition) {
        let raw = caretLayoutOverride != nil ? caretLogicRaw : nil
        document.beginEdit()
        edit {
            if let raw { document.appendMoveCaret(raw) }
            return document.deleteLayoutLine(position.line, x: position.x)
        }
        if position.line < document.layoutLineCount {
            if isFreeCursorMode { setCaretLayout(position) }
            // 第 85 步：最後にキャレット位置（原版 Command_DELETE_LINE の CMoveCaretOpe）。やり直すと命令の後の位置（同じ桁）
            document.appendMoveCaret(caretLogicRaw)
        }
        document.endEdit()
    }

    /// 行の二重化（F_DUPLICATELINE）：選択を解除して、カーソルの排版行をその前に入れる。カーソルは次の行の同じ位置
    @objc func duplicateLine(_ sender: Any?) {
        guard !hasMarkedText() else { return }
        if hasSelection { clearSelection() }
        let position = caretLayoutPosition
        guard position.line < document.layoutLineCount else {
            Self.beep()
            return
        }
        // 第 80 步：行末より右・文字の途中のキャレットは、次の行の同じレイアウト位置へ（原版 MoveCursor(ptCaretPosOld)）。
        // 取り消したら命令の前のロジック位置（原版の最初の CMoveCaretOpe(GetCaretLogicPos())）
        let override = caretLayoutOverride
        let raw = caretLogicRaw
        document.beginEdit()
        var duplicated = false
        edit {
            if override != nil { document.appendMoveCaret(raw) }
            var newCaret = caret
            duplicated = document.duplicateLayoutLine(position, caret: &newCaret)
            return newCaret
        }
        if let override { setCaretLayout(EditorLayoutPosition(line: override.line + 1, x: override.x)) }
        // 第 85 步：最後にキャレット位置（原版 Command_DUPLICATELINE の最後の CMoveCaretOpe）。やり直すと次の行の同じ桁
        if duplicated { document.appendMoveCaret(caretLogicRaw) }
        document.endEdit()
    }

    // MARK: - SPACE インデント

    /// SPACEインデント（F_INDENT_SPACE。原版 Command_INDENT(' ', INDENT_SPACE)）：
    /// 普通の選択は各行の先頭（折り返しの続き・空行を除く）、矩形選択は各行の矩形の前に空白を入れる。
    /// 選択がない、または選択が 1 行（排版行）の中なら空白を一文字入力（選択は置き換え）
    @objc func indentSpace(_ sender: Any?) {
        guard !hasMarkedText() else { return }
        if let box = boxRange {
            if box.left == box.right {
                // 幅 0 の矩形：右端を最大にするだけ（原版 Command_INDENT ver1）
                setBoxSelection(document.indentBox(box, text: " ", kind: .space, caret: nil))
                return
            }
            indentBox(box, text: " ", kind: .space)
            return
        }
        // 通常選択（複数行）。1 行内の選択は空白の入力で置き換える（原版 GetSelect().IsLineOne()）
        if let rows = selectedRows(), rows.isMultiple {
            indentRows(top: rows.top) { document.indentLines(from: rows.top, to: rows.bottom, text: " ") }
            return
        }
        insertCharacterWithoutRecording(" ")
    }

    /// 逆SPACEインデント（F_UNINDENT_SPACE。原版 Command_UNINDENT(' ')）：選択した各行の先頭の空白を一つ削除。
    /// 選択がなければ SPACE インデント（空白の入力）と「★逆インデントは選択時のみ」。矩形選択中はビープ
    @objc func unindentSpace(_ sender: Any?) {
        guard !hasMarkedText() else { return }
        unindent(character: 0x20)
    }

    /// 原版 Command_UNINDENT（逆TABインデント も）
    func unindent(character: unichar) {
        guard let rows = selectedRows() else {
            if boxRange != nil {
                Self.beep()	// 箱型逆インデントについては、保留とする（原版）
                return
            }
            if character == 0x09 { insertTab(nil) } else { indentSpace(nil) }
            sendStatusMessage(L10n.tr("★逆インデントは選択時のみ", comment: "STR_ERR_UNINDENT1"))
            return
        }
        let changed = indentRows(top: rows.top) { document.unindentLines(from: rows.top, to: rows.bottom, character: character) }
        // 第 70 步：何も削らなくても取り消しの 1 歩になる（原版 Command_INDENT の最後の CMoveCaretOpe）。
        // 第 85 步：文書は変更ありになる（原版 Command_UNINDENT の最初の SetModified(true)）
        if !changed {
            document.recordCaretStep(caret)
            document.markModified()
            notifyModifiedOnly()
        }
    }

    /// 一文字入力（原版 Command_WCHAR）。命令の中の入力なのでキーマクロには記録しない（命令のほうを記録する）
    private func insertCharacterWithoutRecording(_ text: String) {
        KeyMacroRecorder.shared.suppressed += 1
        defer { KeyMacroRecorder.shared.suppressed -= 1 }
        insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
    }

    // MARK: - TRIM

    /// 左(先頭)の空白を削除（F_LTRIM）
    @objc func lTrim(_ sender: Any?) { trim(code: LineEditCode.lTrim) }
    /// 右(末尾)の空白を削除（F_RTRIM）
    @objc func rTrim(_ sender: Any?) { trim(code: LineEditCode.rTrim) }

    /// 原版 Command_TRIM：選択がなければカーソルの排版行を対象にして、終わったら選択を解除する
    private func trim(code: Int) {
        guard !hasMarkedText() else { return }
        if hasSelection {
            convertSelectedArea(code: code)
            return
        }
        let r = caretRowAndIndex.row
        let current = row(r)
        let from = current.start
        var to = current.isLayoutLine ? EditorPosition(line: from.line, column: from.column + current.text.length) : from
        // 原版は選択の終わりを排版行の最大幅（GetMaxLineLayout）にする。行の幅がそれより短く改行のある行は、改行まで含む
        // （カーソルは次の行の先頭へ）。折り返さない設定では最大幅はいつも行より長い
        if current.isLayoutLine && current.eol != .none {
            let settings = document.viewSettings
            let width = Int(current.xs.last ?? 0)
            if settings.wrapMethod == .none || width < settings.wrapColumns * max(1, document.charWidth) {
                to = EditorPosition(line: from.line + 1, column: 0)
            }
        }
        // 第 70 步：原版 Command_TRIM は SetSelectArea でカーソルを動かさないので、取り消すと命令の前のカーソル
        let start = caret
        setSelection(from: from, to: to)
        if hasSelection {
            document.beginEdit()
            document.appendMoveCaret(start)
            convertSelectedArea(code: code)
            document.endEdit()
        }
        clearSelection()	// 空の行でも（原版 Command_TRIM の最後の DisableSelectArea）
        needsDisplay = true
    }

    /// 原版 CEditView::ConvSelectedArea：選択範囲の文字を変換（第 57 步の大小写・全半角等もこれを使う）。
    /// 普通の選択は変換後の文字を選択、矩形選択は選択を解除してカーソルを矩形の左上へ
    func convertSelectedArea(code: Int) {
        if let box = boxRange {
            // 第 83 步：キャレットは矩形の左上のレイアウト位置（行末より右・文字の途中でもそのまま）。何も変えなくても
            // 取り消しの 1 歩になり、やり直すと左上（原版：最後の CMoveCaretOpe はいつも入る）
            document.beginEdit()
            _ = document.convertBox(box, code: code)
            finishBoxCommand(caretAt: EditorLayoutPosition(line: box.top, x: box.left))
            document.endEdit()
            return
        }
        guard let selected = selection else { return }
        var end = selected.to
        edit {
            end = document.convert(selected, code: code)
            return end
        }
        setSelection(from: selected.from, to: end)
    }

    // MARK: - ソート・マージ

    /// 選択行の昇順ソート（F_SORT_ASC）
    @objc func sortAsc(_ sender: Any?) { sortLines(ascending: true) }
    /// 選択行の降順ソート（F_SORT_DESC）
    @objc func sortDesc(_ sender: Any?) { sortLines(ascending: false) }

    /// 原版 Command_SORT：選択がなければ何もしない。矩形選択はその範囲をキーにして行をソートし、矩形選択を元に戻す。
    /// 普通の選択は対象の行全体（行頭から行頭）を選択する
    private func sortLines(ascending: Bool) {
        guard !hasMarkedText(), hasSelection else { return }
        let caretRow = caretRowAndIndex.row
        var block = EditorLineBlock()
        if let box = boxRange {
            let anchor = boxAnchor, end = boxEnd
            // 第 83 步：取り消すと命令の前のキャレットのロジック位置（行末より右のこともある。原版 ReplaceData_CEditView3 の CMoveCaretOpe）。
            // キャレットは選択の始点（上の点）のレイアウト位置（行末より右・文字の途中でもそのまま）、やり直してもそこ（原版の最後の CMoveCaretOpe）
            document.beginEdit()
            document.setUndoCaret(caretLogicRaw)
            guard document.sortBoxLines(box, ascending: ascending, block: &block) else {
                document.setUndoCaret(caret)
                document.endEdit()
                return
            }
            // 矩形選択の復元。カーソルは選択の始点（上の点）へ
            let from = anchor.row < end.row || (anchor.row == end.row && anchor.x <= end.x) ? anchor : end
            finishBoxCommand(caretAt: EditorLayoutPosition(line: from.row, x: Int(from.x)))
            document.endEdit()
            isBoxSelection = true
            boxAnchor = anchor
            boxEnd = end
            needsDisplay = true
            return
        }
        guard let selected = selection else { return }
        document.beginEdit()
        defer { document.endEdit() }
        guard document.sortLines(selected, ascending: ascending, block: &block) else { return }
        restoreLineSelection(block, caretRow: caretRow)
        // 第 85 步：最後にキャレット位置（原版 Command_SORT の最後の CMoveCaretOpe）。やり直すと命令の後のキャレット
        document.appendMoveCaret(caretLogicRaw)
    }

    /// 選択行のマージ（F_MERGE。原版 Command_MERGE）：連続する同じ行を 1 行にまとめて、何行減ったかを知らせる。
    /// 矩形選択中・選択なしは何もしない
    @objc func merge(_ sender: Any?) {
        guard !hasMarkedText(), let selected = selection else { return }
        let caretRow = caretRowAndIndex.row
        var block = EditorLineBlock()
        document.beginEdit()
        guard document.mergeLines(selected, block: &block) else {
            document.endEdit()
            return
        }
        restoreLineSelection(block, caretRow: caretRow)
        // 第 70 步：マージする行がなくても取り消しの 1 歩になる。第 85 步：マージしたときも最後にキャレット位置
        // （原版 Command_MERGE の最後の CMoveCaretOpe。やり直すと命令の後のキャレット）
        document.appendMoveCaret(caretLogicRaw)
        document.endEdit()
        if block.removed != 0 {
            Self.showMessage(String(format: L10n.tr("%d行をマージしました。", comment: "STR_ERR_DLGEDITVWCMDNW7"), block.removed))
        } else {
            Self.showMessage(L10n.tr("マージ可能な行がみつかりませんでした。", comment: "STR_ERR_DLGEDITVWCMDNW8"))
        }
    }

    /// ソート・マージの後の選択：対象の行の行頭から行頭。カーソルは、もとのカーソルが始点の排版行にあれば始点、ほかは終点
    private func restoreLineSelection(_ block: EditorLineBlock, caretRow: Int) {
        let from = EditorPosition(line: block.fromLine, column: 0)
        let to = block.toLine < document.lineCount ? EditorPosition(line: block.toLine, column: 0) : document.endPosition
        textChanged()
        if caretRow == document.layoutPosition(of: from).line {
            setSelection(from: to, to: from)
        } else {
            setSelection(from: from, to: to)
        }
    }

    // MARK: - メニュー

    /// 第 56 步の命令のメニュー項目（原版 IsFuncEnable：変更できない文書以外はいつも有効）。ほかは nil
    func validateLineEditMenuItem(_ menuItem: NSMenuItem) -> Bool? {
        guard let action = menuItem.action, Self.lineEditSelectors.contains(action) else { return nil }
        // 第 70 步（差異表 31）：行切り取り・行削除（折り返し単位）は選択があると使えない（原版 IsFuncEnable F_CUT_LINE・F_DELETE_LINE）
        if action == #selector(cutLine(_:)) || action == #selector(deleteLine(_:)) {
            return !hasMarkedText() && macroIsTextSelected == 0
        }
        return !hasMarkedText()
    }

    static let lineEditSelectors: Set<Selector> = [
        #selector(wordDeleteToStart(_:)), #selector(wordDeleteToEnd(_:)), #selector(wordCut(_:)), #selector(wordDelete(_:)),
        #selector(lineCutToStart(_:)), #selector(lineCutToEnd(_:)), #selector(lineDeleteToStart(_:)), #selector(lineDeleteToEnd(_:)),
        #selector(cutLine(_:)), #selector(deleteLine(_:)), #selector(duplicateLine(_:)),
        #selector(indentSpace(_:)), #selector(unindentSpace(_:)),
        #selector(lTrim(_:)), #selector(rTrim(_:)), #selector(sortAsc(_:)), #selector(sortDesc(_:)), #selector(merge(_:)),
    ]
}
