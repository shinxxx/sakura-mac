// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge

/// 第 107 步：キー入力の入口を一つにする。
///
/// 編集画面に来たキーは次の二つの道を通る。どちらも最後は同じ `runKeyCommand`（→ `CommandTable.perform`）で実行するので、
/// ビューモードの書き換え禁止（原版 IsModificationForbidden）・キーマクロの記録・命令の実行回数・オートスクロールの終了・
/// 補完ウィンドウ・インクリメンタルサーチの前処理は一か所（原版 CViewCommander::HandleCommand と同じ）。
///
/// - キー割り当て（共通設定『キー割り当て』。KeyCommands）にあるキー：`keyDown` → `handleKeyBeforeInputMethod` → `runKeyCommand`
/// - それ以外のキー（入力メソッドに渡したあと、macOS の既定の動きになったもの。矢印・Delete・Tab 等）：
///   `interpretKeyEvents` → `doCommand(by:)` → 選択子を機能番号に直す（`keySelectorCodes`・`keySelectorCode`）→ `runKeyCommand`
///
/// 文字の入力（原版 F_WCHAR・F_IME_CHAR）は `insertText`、改行（Enter。原版 F_WCHAR の CR）は `typeNewline`。
extension EditorTextView {
    /// macOS の既定の動き（NSStandardKeyBindingResponding の選択子）→ 原版の機能番号（Funccode_x.hsrc）。
    /// ここにない選択子は機能番号のない動き（段落の先頭・末尾への移動など。書き換えない）で、そのまま実行する
    static let keySelectorCodes: [Selector: Int] = [
        // カーソル移動（F_UP〜F_GOFILEEND。CursorCommands.cursorCommands）
        #selector(moveUp(_:)): 30311, #selector(moveDown(_:)): 30312, #selector(moveLeft(_:)): 30313, #selector(moveRight(_:)): 30314,
        #selector(moveWordLeft(_:)): 30320, #selector(moveWordRight(_:)): 30321,
        #selector(moveWordBackward(_:)): 30320, #selector(moveWordForward(_:)): 30321,
        #selector(moveToBeginningOfLine(_:)): 30332, #selector(moveToEndOfLine(_:)): 30333,
        #selector(moveToLeftEndOfLine(_:)): 30332, #selector(moveToRightEndOfLine(_:)): 30333,
        #selector(pageUp(_:)): 30342, #selector(pageDown(_:)): 30343,
        #selector(moveToBeginningOfDocument(_:)): 30350, #selector(moveToEndOfDocument(_:)): 30351,
        // 選択（F_UP_SEL〜F_GOPREVPARAGRAPH_SEL）
        #selector(moveUpAndModifySelection(_:)): 30411, #selector(moveDownAndModifySelection(_:)): 30412,
        #selector(moveLeftAndModifySelection(_:)): 30413, #selector(moveRightAndModifySelection(_:)): 30414,
        #selector(moveWordLeftAndModifySelection(_:)): 30420, #selector(moveWordRightAndModifySelection(_:)): 30421,
        #selector(moveWordBackwardAndModifySelection(_:)): 30420, #selector(moveWordForwardAndModifySelection(_:)): 30421,
        #selector(moveToBeginningOfLineAndModifySelection(_:)): 30432, #selector(moveToEndOfLineAndModifySelection(_:)): 30433,
        #selector(moveToLeftEndOfLineAndModifySelection(_:)): 30432, #selector(moveToRightEndOfLineAndModifySelection(_:)): 30433,
        #selector(pageUpAndModifySelection(_:)): 30442, #selector(pageDownAndModifySelection(_:)): 30443,
        #selector(moveToBeginningOfDocumentAndModifySelection(_:)): 30450, #selector(moveToEndOfDocumentAndModifySelection(_:)): 30451,
        #selector(moveParagraphForwardAndModifySelection(_:)): 30482, #selector(moveParagraphBackwardAndModifySelection(_:)): 30483,
        // スクロール・選択（F_CURLINECENTER・F_WndScrollDown・F_WndScrollUp・F_SELECTWORD・F_SELECTLINE・F_SELECTALL）
        #selector(centerSelectionInVisibleArea(_:)): 30360,
        #selector(scrollLineUp(_:)): 30380, #selector(scrollLineDown(_:)): 30381,
        #selector(selectWord(_:)): 30400, #selector(selectLine(_:)): 30403, #selector(selectAll(_:)): 30401,
        // 編集（F_DELETE・F_DELETE_BACK・F_INDENT_TAB・F_UNINDENT_TAB）
        #selector(deleteBackward(_:)): 30222, #selector(deleteForward(_:)): 30221,
        #selector(insertTab(_:)): 30260, #selector(insertBacktab(_:)): 30261,
        // 第 8 次全面测试（B2）：ここから 5 行は macOS の標準のキー（StandardKeyBinding.dict）にあるのに、なくて反応しなかったもの
        #selector(scrollPageUp(_:)): 30342, #selector(scrollPageDown(_:)): 30343,	// PageUp・PageDown・⌃↑・⌃↓：１ページアップ・ダウン
        #selector(scrollToBeginningOfDocument(_:)): 30332, #selector(scrollToEndOfDocument(_:)): 30333,	// Home・End：行頭・行末（原版と同じ）
        #selector(moveBackward(_:)): 30313, #selector(moveForward(_:)): 30314,	// ⌃B・⌃F（⌥↑・⌥↓ の 1 つ目も）
        #selector(moveBackwardAndModifySelection(_:)): 30413, #selector(moveForwardAndModifySelection(_:)): 30414,	// ⌃⇧B・⌃⇧F
        #selector(deleteBackwardByDecomposingPreviousCharacter(_:)): 30222, #selector(insertTabIgnoringFieldEditor(_:)): 30260,	// ⌃⌫・⌥Tab
        // 単語の左端・右端、行頭・行末まで削除（選択があるとき・行末の ⌃K は keySelectorCode が変える）
        #selector(deleteWordBackward(_:)): 30230, #selector(deleteWordForward(_:)): 30231,	// ⌥⌫・⌥⌦
        #selector(deleteToBeginningOfLine(_:)): 30242, #selector(deleteToEndOfParagraph(_:)): 30243,	// ⌘⌫・⌃K
        // 取り消し・クリップボード（キーの既定の動きを変えたとき。F_UNDO・F_REDO・F_CUT・F_COPY・F_PASTE）
        #selector(undo(_:)): 30210, #selector(redo(_:)): 30211,
        #selector(cut(_:)): 30601, #selector(copy(_:)): 30602, #selector(paste(_:)): 30604,
        // Esc（F_CANCEL_MODE）
        #selector(cancelOperation(_:)): 31099,
    ]

    /// 改行になる選択子：Enter・⌥Enter（⌃O の 1 つ目も）・⌃Enter
    static let newlineSelectors: Set<Selector> = [
        #selector(insertNewline(_:)), #selector(insertNewlineIgnoringFieldEditor(_:)), #selector(insertLineBreak(_:)),
    ]
    /// 文字の入力になる選択子（⌃"・⌃'・⌃/）
    static let characterSelectors: [Selector: String] = [
        #selector(insertDoubleQuoteIgnoringSubstitution(_:)): "\"", #selector(insertSingleQuoteIgnoringSubstitution(_:)): "'",
        Selector(("insertRightToLeftSlash:")): "/",
    ]

    /// 選択子の機能番号。単語・行の端までの削除は、macOS の文字の入力欄と同じく、選択があれば選択だけを消す
    /// （原版の「単語の左端まで削除」は選択を広げて消す）。行末の ⌃K は改行を消す（原版の「行末まで削除」はビープ）
    func keySelectorCode(_ selector: Selector) -> Int? {
        guard let code = Self.keySelectorCodes[selector] else { return nil }
        switch code {
        case LineEditCode.wordDeleteToStart, LineEditCode.lineDeleteToStart:
            return hasSelection ? 30222 : code
        case LineEditCode.wordDeleteToEnd:
            return hasSelection ? 30221 : code
        case LineEditCode.lineDeleteToEnd:
            return hasSelection || (caret.line < document.lineCount && caret.column >= document.lineLength(at: caret.line)) ? 30221 : code
        default:
            return code
        }
    }

    /// キーの行き先（第 107 步。順番が動きを決める）：
    /// 1. 入力メソッドに未確定文字があるとき・入力メソッドが変換するモードのときの文字キー（passesKeyToInputMethod。PR 98）→ 入力メソッド
    /// 2. 補完ウィンドウが出ているとき：一覧の移動・決定のキー（↑↓・Home・End・PageUp/Down・Enter・Tab・→）
    /// 3. キー割り当て（KeyCommands）の機能 → runKeyCommand（インクリメンタルサーチ中の扱いを含む）
    /// 処理したら true。false のキーは interpretKeyEvents で入力メソッド・macOS の既定の動き（insertText・doCommand(by:)）へ
    func handleKeyBeforeInputMethod(_ event: NSEvent) -> Bool {
        // 全面重测第 3 次：⌃⌘F はフルスクリーンの切り替え（macOS の決まり。今の macOS のメニューは 🌐F だけを表示するので、メニューのキーとしては届かない）
        if Self.isFullScreenShortcut(event) {
            if !event.isARepeat { window?.toggleFullScreen(nil) }	// 押しっぱなしで何度も切り替えない
            return true
        }
        if hasMarkedText() || passesKeyToInputMethod(event) { return false }
        if hokanHandleKey(event) { return true }	// 第 44 步：補完ウィンドウの一覧の移動・決定
        let code = KeyCommands.command(for: event)
        return code != 0 && runKeyCommand(code)
    }

    static func isFullScreenShortcut(_ event: NSEvent) -> Bool {
        guard event.type == .keyDown,
              event.modifierFlags.intersection([.control, .command, .option, .shift]) == [.control, .command] else { return false }
        let chars = event.charactersIgnoringModifiers?.lowercased() ?? ""
        // ロシア語・ギリシャ語などラテン文字の出ない配列では、文字ではなく F の位置のキー（keyCode 3）で見る
        return chars == "f" || (event.keyCode == 3 && !(chars.unicodeScalars.first?.isASCII ?? false))
    }

    /// キーから来た機能の入口（キー割り当て・macOS の既定の動き。原版 CEditView::HandleCommand の前処理）：
    /// 補完ウィンドウを消す → インクリメンタルサーチ中の扱い → CommandTable.perform（ビューモード・記録・実行回数・オートスクロール）。
    /// 実行した（またはインクリメンタルサーチが受け取った）とき true。まだ移植していない機能は false
    @discardableResult
    func runKeyCommand(_ code: Int) -> Bool {
        hokanPreprocess(code: code)	// 原版 PreprocessCommand_hokan
        if isearchHandleKey(code: code) { return true }	// 第 44 步：インクリメンタルサーチ中
        return CommandTable.perform(code, from: self)
    }

    // MARK: - ⌃K・⌃Y・⌃T（第 8 次全面测试 B2。macOS の文字の入力欄と同じ動き。⌃Y・⌃T は原版にない）

    /// ⌃K で消した文字。続けて ⌃K を押したら足す（消した後の文書・変更回数・キャレットが同じなら続き）
    private static var killed: (text: String, document: ObjectIdentifier, changeCount: UInt, caret: EditorPosition)?

    /// ⌃K：行末まで（選択があれば選択、行末なら改行）を消して、⌃Y のために覚える
    func killToLineEnd(code: Int) {
        let line = caret.line
        var text = ""
        if let box = validBoxRange {
            text = document.boxText(box)
        } else if let selection {
            text = document.text(in: selection)
        } else if line < document.lineCount {
            let end = caret.column < document.lineLength(at: line) ? EditorPosition(line: line, column: document.lineLength(at: line))
                : line + 1 < document.lineCount ? EditorPosition(line: line + 1, column: 0) : document.endPosition
            text = document.text(in: EditorRange(from: caret, to: end))
        }
        let before = document.changeCount, at = caret
        runKeyCommand(code)
        guard document.changeCount != before, !text.isEmpty else { return }
        if let last = Self.killed, last.document == ObjectIdentifier(document), last.changeCount == before, Self.same(last.caret, at) {
            text = last.text + text
        }
        Self.killed = (text, ObjectIdentifier(document), document.changeCount, caret)
    }

    /// ⌃Y：⌃K で消した文字を入れる（1 回の操作で取り消せる。キーマクロには InsText で記録する）
    func yankKilledText() {
        guard let text = Self.killed?.text else { return }
        if hokanActive { hokanHide() }
        if isModificationForbidden(MacroHost.Code.insText) { return }
        stopMouseSelecting()	// 第 9 次全面测试（D80）
        document.commandExecCount += 1
        KeyMacroRecorder.shared.record(MacroHost.Code.insText, view: self, text: text)
        macroInsertText(text)
    }

    /// ⌃T：キャレットの前後の 1 字を入れ替えて、その後ろへ。行末では前の 2 字。行頭・選択があるときは何もしない
    func transposeCharacters() {
        if hokanActive { hokanHide() }
        guard !hasSelection, caret.line < document.lineCount else { return }
        if isModificationForbidden(MacroHost.Code.insText) { return }
        let text = document.line(at: caret.line, withEol: false) as NSString
        guard text.length > 0, caret.column > 0 else { return }
        let atEnd = caret.column >= text.length
        let second = text.rangeOfComposedCharacterSequence(at: atEnd ? text.length - 1 : caret.column)
        guard second.location > 0 else { return }
        let first = text.rangeOfComposedCharacterSequence(at: second.location - 1)
        let moved = text.substring(with: second)
        stopMouseSelecting()	// 第 9 次全面测试（D80）
        document.commandExecCount += 1
        // キーマクロには、同じ結果になる機能で記録する（後ろの字を消す → 左へ → その字を入れる → 右へ）
        let recorder = KeyMacroRecorder.shared
        recorder.record(atEnd ? 30222 : 30221, view: self)
        recorder.record(30313, view: self)
        recorder.record(MacroHost.Code.insText, view: self, text: moved)
        recorder.record(30314, view: self)
        replace(EditorRange(from: EditorPosition(line: caret.line, column: first.location), to: EditorPosition(line: caret.line, column: NSMaxRange(second))),
                with: moved + text.substring(with: first))
    }

    /// Enter（キー割り当てがないとき。原版 F_WCHAR の CR）：インクリメンタルサーチ中は抜けるだけ、
    /// ビューモードでは入れない（原版 IsModificationForbidden(F_WCHAR)）。キーマクロには Char(13) で記録する
    func typeNewline() {
        if isearch.isActive {
            isearchExit()
            return
        }
        if hokanActive { hokanHide() }	// 原版 PreprocessCommand_hokan
        if isModificationForbidden(MacroHost.Code.wchar) { return }
        stopMouseSelecting()	// 第 9 次全面测试（D80）
        document.commandExecCount += 1	// 原版 F_WCHAR も HandleCommand で ++m_nCommandExecNum（insertText と同じ）
        KeyMacroRecorder.shared.record(MacroHost.Code.wchar, view: self, lParam: 0x0D)	// 第 45 步：キーマクロの記録
        insertNewline(nil)
    }
}
