// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge

/// マウスで選ぶ単位
enum MouseSelectUnit {
    case character
    case word	// ダブルクリックで単語を選んだ（原版 m_bBeginWordSelect）
    case line	// トリプルクリックで 1 行選んだ：改行単位（原版の 2.5 クリック）
    case row	// 行番号をクリックした：折り返し単位（原版 m_bBeginLineSelect）
    case none	// ほかの機能を実行した：ドラッグしても選択しない
}

/// 第 7 次全面重测（S28・S29）：ダブルクリックなどと、行番号のクリック（原版 CEditView::OnLBUTTONDBLCLK・OnLBUTTONDOWN・OnMOUSEMOVE）。
///
/// - ダブルクリック：URL なら開く、Grep・アウトプットの窓口ならタグジャンプ、ほかはキー割り当ての「ダブルクリック」（既定は単語の選択）
/// - トリプルクリック・クアドラプルクリック：キー割り当ての機能（既定は 1 行選択・すべて選択）
/// - 行番号のクリック：その行を選択
/// - 選んだまま動かすと、単語・行の単位で広がる
extension EditorTextView {
    /// 原版 MOUSEFUNCTION_DOUBLECLICK・TRIPLECLICK・QUADCLICK
    private enum MouseFunction {
        static let double = 0, triple = 5, quad = 6
    }

    /// URL を開く（単体テストで差し替える）
    static var openURL: (URL) -> Bool = { NSWorkspace.shared.open($0) }

    /// 2 回目からのクリック。処理したら true（false は普通のクリック）。
    /// 5 回目はまた 1 回目と同じ（原版：クアドラプルクリックの次は通常クリック）
    func multiClick(_ clickCount: Int, at point: NSPoint, flags: NSEvent.ModifierFlags) -> Bool {
        let count = (max(1, clickCount) - 1) % 4 + 1
        guard count > 1 else { return false }
        let modifiers = Self.mouseModifiers(flags)
        let onLineNumber = isOnLineNumber(point)
        prepareMouseDown()
        if count == 2 {
            if !onLineNumber, openURL(at: point) {
                mouseSelectUnit = .none
                return true
            }
            // 第 43 步・第 63 步：Grep・アウトプットの窓口ならタグジャンプ（共通設定「ダブルクリックでタグジャンプ」）。飛べなければ普通の処理
            if (isGrepMode || isOutputMode) && Ini.common.bool("bGTJW_LDBLCLK") {
                placeCaret(at: point)
                if tagJump(close: false) {
                    mouseSelectUnit = .none
                    return true
                }
            }
        }
        // 行番号の所では何回クリックしても 1 行選択（原版：行番号表示エリアのトリプルクリックは通常クリックとして扱う）
        if onLineNumber { return false }
        var code = 0
        switch count {
        case 2: code = EditorCore.command(forMouseButton: MouseFunction.double, modifiers: modifiers)
        case 3:
            code = EditorCore.command(forMouseButton: MouseFunction.triple, modifiers: modifiers)
            if code == 0 { return false }	// 割り当て機能無しの時はトリプルクリック OFF
        default:
            code = EditorCore.command(forMouseButton: MouseFunction.quad, modifiers: modifiers)
            // クアドラプルクリック機能が割り当てられていない場合は、ダブルクリックとして処理する
            if code == 0 { code = EditorCore.command(forMouseButton: MouseFunction.double, modifiers: modifiers) }
        }
        placeCaret(at: point)
        mouseSelectUnit = .none
        guard code != 0 else { return true }
        _ = CommandTable.perform(code, from: self)	// 原版 SendMessageCmd（CMD_FROM_MOUSE）
        // 選択を広げられるのは、単語の選択と 1 行選択のときだけ
        switch code {
        case 30400: mouseSelectUnit = .word		// F_SELECTWORD
        case 30403: mouseSelectUnit = .line		// F_SELECTLINE
        default: return true
        }
        mouseSelectBase = selection ?? EditorRange(from: caret, to: caret)
        if selection != nil { selectionBase = mouseSelectBase }	// 後で ⇧ で広げても、この単語・行は選んだまま（B18）
        return true
    }

    private func placeCaret(at point: NSPoint) {
        clearSelection()
        setCaret(characterPosition(at: pressedPoint(point)))
        selectionAnchor = nil
        needsDisplay = true
    }

    /// その点にある文字の位置（position(at:) は近いほうの境目なので、単語の最後の字の右半分を押すと次の単語になってしまう。
    /// 原版 ClientToLayout は切り捨て）。行の右は行末
    private func characterPosition(at point: NSPoint) -> EditorPosition {
        if isBelowText(point) { return document.endPosition }	// B12
        let r = rowIndex(atY: point.y), current = row(r), x = point.x - textOriginX
        var i = index(row: r, x: point.x)
        guard let right = current.xs.last, x < right else { return position(row: r, index: i) }
        while i > 0 && current.xs[i] > x { i -= 1 }
        while i > 0 && i < current.text.length && UTF16.isTrailSurrogate(current.text.character(at: i)) { i -= 1 }
        return position(row: r, index: i)
    }

    /// その位置の URL。行の右・最後の行の下の何もない所は URL ではない
    func urlAddress(at point: NSPoint) -> String? {
        guard !isBelowText(point), let right = row(rowIndex(atY: point.y)).xs.last, point.x - textOriginX < right else { return nil }
        return document.url(at: characterPosition(at: point), range: nil)
    }

    /// その位置の URL を開く。URL でなければ false
    private func openURL(at point: NSPoint) -> Bool {
        guard let address = urlAddress(at: point) else { return false }
        guard let url = URL(string: address), Self.openURL(url) else {
            NSSound.beep()
            return true
        }
        return true
    }

    /// ⌘＋クリック：クリックした所の単語を選択する（原版 Ctrl＋クリック。第 8 次全面测试 C27）。そのまま動かすと単語の単位で広がる
    func selectClickedWord(at point: NSPoint) {
        placeCaret(at: point)
        selectionAnchor = caret
        var word = EditorRange()
        if caret.line < document.lineCount, caret.column < lineLength(caret.line), document.wordRange(at: caret, range: &word) {
            setSelection(from: word.from, to: word.to)
        } else {
            word = EditorRange(from: caret, to: caret)
        }
        mouseSelectUnit = .word
        mouseSelectBase = word
        if selection != nil { selectionBase = word }
    }

    /// ⇧⌘＋クリック：今の選択（なければキャレットの所の単語）から、クリックした所の単語まで、単語の単位で広げる（原版 Shift＋Ctrl＋クリック）
    func extendSelectionByWords(to point: NSPoint) {
        var base: EditorRange
        if let selectionBase, selection != nil {
            base = selectionBase
        } else {
            let anchor = selection == nil ? caret : selectionAnchor ?? caret
            base = EditorRange(from: anchor, to: anchor)
            var word = EditorRange()
            if anchor.line < document.lineCount, anchor.column < lineLength(anchor.line), document.wordRange(at: anchor, range: &word) { base = word }
        }
        clearSelection()
        mouseSelectUnit = .word
        mouseSelectBase = base
        extendMouseSelection(to: point)
    }

    /// 行番号をクリックした：その行（折り返し単位）を選択する。キャレットは次の行の先頭
    func selectClickedRow(at point: NSPoint) {
        mouseSelectUnit = .row
        mouseSelectBase = rowRange(rowIndex(atY: point.y))
        setSelection(from: mouseSelectBase.from, to: mouseSelectBase.to)
        selectionBase = mouseSelectBase	// B18
    }

    /// 表示の 1 行の範囲（次の行の先頭まで。最後の行は文書の終わりまで）
    private func rowRange(_ index: Int) -> EditorRange {
        let r = min(max(0, index), max(0, displayLineCount - 1))
        let from = row(r).start
        return EditorRange(from: from, to: r + 1 < displayLineCount ? row(r + 1).start : document.endPosition)
    }

    /// 選んだまま動かした：単語・行の単位で広げる（最初に選んだ単語・行は選んだまま）
    func extendMouseSelection(to point: NSPoint) {
        // 選んでいる間に文書が短くなっていたら（自動の再読み込み）、最初の単語・行を文書の中に収める（D80）
        func fit(_ p: EditorPosition) -> EditorPosition {
            p.line < document.lineCount ? EditorPosition(line: p.line, column: min(p.column, lineLength(p.line))) : document.endPosition
        }
        let base = EditorRange(from: fit(mouseSelectBase.from), to: fit(mouseSelectBase.to))
        var target: EditorRange
        switch mouseSelectUnit {
        case .word:
            let position = characterPosition(at: point)
            target = EditorRange(from: position, to: position)
            var word = EditorRange()
            // 動かした先の単語の端まで（行末より右なら行末まで）
            if position.column < lineLength(position.line), document.wordRange(at: position, range: &word) { target = word }
        case .line:
            let line = position(at: point).line
            let end = line + 1 < document.lineCount ? EditorPosition(line: line + 1, column: 0) : document.endPosition
            target = EditorRange(from: EditorPosition(line: line, column: 0), to: end)
        case .row:
            if isOnLineNumber(point) {
                target = rowRange(rowIndex(atY: point.y))
            } else {
                // 行番号から本文へ動かした：文字の単位
                let position = position(at: point)
                target = EditorRange(from: position, to: position)
            }
        default:
            return
        }
        if Self.less(target.from, base.from) {
            setSelection(from: base.to, to: target.from)
        } else if Self.less(base.to, target.to) {
            setSelection(from: base.from, to: target.to)
        } else {
            setSelection(from: base.from, to: base.to)
        }
        selectionBase = base	// B18
    }
}
