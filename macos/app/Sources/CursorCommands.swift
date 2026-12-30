// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge

/// 移動履歴（第 34 步。原版 CAutoMarkMgr：最多 30 个，新的在后面）
struct JumpHistory {
    private(set) var marks: [EditorPosition] = []
    /// 现在的位置（原版 m_nCurpos）。marks.count 是「最后的后面」
    private(set) var current = 0
    var maxCount = 30

    /// 原版 CAutoMarkMgr::Add：现在位置以后的全部删除，加在最后
    mutating func add(_ position: EditorPosition) {
        if current < marks.count { marks.removeSubrange(current...) }
        marks.append(position)
        current += 1
        if marks.count > maxCount {
            let over = marks.count - maxCount
            marks.removeFirst(over)
            current = max(0, current - over)
        }
    }

    var canPrev: Bool { current > 0 && !marks.isEmpty }
    var canNext: Bool { current + 1 < marks.count }

    mutating func prev() -> EditorPosition? {
        guard canPrev else { return nil }
        current -= 1
        return marks[current]
    }

    mutating func next() -> EditorPosition? {
        guard canNext else { return nil }
        current += 1
        return marks[current]
    }
}

/// 光标移动、选择的命令（第 34 步。原版 cmd/CViewCommander_Cursor.cpp、CViewCommander_Select.cpp）。
///
/// 原版的每个移动命令有三种：普通（F_UP）、(範囲選択)（F_UP_SEL）、(矩形選択)（F_UP_BOX）。
/// 这里用 CursorMove（移到哪里）× MoveMode（怎么选择）表示，菜单和按键都经过 cursorCommandAction(_:)。
/// 移到哪里需要原版算法的（単語、段落、変更行、行頭の空白）由核心库算（Document::WordMoveTarget 等）。
extension EditorTextView {
    enum CursorMove {
        case up, down, up2, down2, left, right, wordLeft, wordRight
        case lineTop, lineEnd, logicalLineTop, logicalLineEnd
        case halfPageUp, halfPageDown, pageUp, pageDown, fileTop, fileEnd
        case nextParagraph, prevParagraph, nextModified, prevModified

        /// 第 83 步：矩形選択で、動けなくても選択範囲を変える移動（原版 Command_RIGHT・MoveCursorSelecting・Command_WORDRIGHT。
        /// 上下・左・単語の左端は動けなければ変えない）
        var alwaysChangesBoxSelection: Bool {
            switch self {
            case .right, .wordRight, .lineTop, .lineEnd, .logicalLineTop, .logicalLineEnd, .fileTop: return true
            default: return false
            }
        }

        /// 上下移动（矩形选择时横向位置不变）
        var isVertical: Bool {
            switch self {
            case .up, .down, .up2, .down2, .halfPageUp, .halfPageDown, .pageUp, .pageDown,
                 .nextParagraph, .prevParagraph, .fileTop, .fileEnd: return true
            default: return false
            }
        }
    }

    enum MoveMode {
        case normal		//!< 不选择（選択状態のロック中是选择）
        case select		//!< (範囲選択)
        case box		//!< (矩形選択)
    }

    /// 功能编号 → 移动和选择方式（原版 CViewCommander::HandleCommand 的カーソル移動系、選択系、矩形選択系）
    static let cursorCommands: [Int: (CursorMove, MoveMode)] = [
        30311: (.up, .normal), 30312: (.down, .normal), 30313: (.left, .normal), 30314: (.right, .normal),
        30315: (.up2, .normal), 30316: (.down2, .normal), 30320: (.wordLeft, .normal), 30321: (.wordRight, .normal),
        30332: (.lineTop, .normal), 30333: (.lineEnd, .normal),
        30340: (.halfPageUp, .normal), 30341: (.halfPageDown, .normal), 30342: (.pageUp, .normal), 30343: (.pageDown, .normal),
        30350: (.fileTop, .normal), 30351: (.fileEnd, .normal),
        30382: (.nextParagraph, .normal), 30383: (.prevParagraph, .normal),
        30393: (.nextModified, .normal), 30394: (.prevModified, .normal),

        30411: (.up, .select), 30412: (.down, .select), 30413: (.left, .select), 30414: (.right, .select),
        30415: (.up2, .select), 30416: (.down2, .select), 30420: (.wordLeft, .select), 30421: (.wordRight, .select),
        30432: (.lineTop, .select), 30433: (.lineEnd, .select),
        30440: (.halfPageUp, .select), 30441: (.halfPageDown, .select), 30442: (.pageUp, .select), 30443: (.pageDown, .select),
        30450: (.fileTop, .select), 30451: (.fileEnd, .select),
        30482: (.nextParagraph, .select), 30483: (.prevParagraph, .select),
        30484: (.nextModified, .select), 30485: (.prevModified, .select),

        30511: (.up, .box), 30512: (.down, .box), 30513: (.left, .box), 30514: (.right, .box),
        30515: (.up2, .box), 30516: (.down2, .box), 30520: (.wordLeft, .box), 30521: (.wordRight, .box),
        30530: (.logicalLineTop, .box), 30532: (.lineTop, .box), 30533: (.lineEnd, .box),
        30540: (.halfPageUp, .box), 30541: (.halfPageDown, .box), 30542: (.pageUp, .box), 30543: (.pageDown, .box),
        30550: (.fileTop, .box), 30551: (.fileEnd, .box),
    ]

    /// 菜单、按键的功能编号（NSMenuItem.tag 或 CommandSender.code）
    static func commandCode(of sender: Any?) -> Int? {
        if let item = sender as? NSMenuItem { return item.tag }
        if let command = sender as? CommandSender { return command.code }
        return nil
    }

    /// 移动系的命令（菜单、按键）
    @objc func cursorCommandAction(_ sender: Any?) {
        guard let code = Self.commandCode(of: sender), let entry = Self.cursorCommands[code] else { return }
        cursorCommand(entry.0, entry.1)
    }

    /// 移动光标。mode 是 .normal 时，選択状態のロック中按 (範囲選択)／(矩形選択) 处理（原版 m_bSelectingLock）
    func cursorCommand(_ move: CursorMove, _ mode: MoveMode) {
        var mode = mode
        if mode == .normal && selectingLock { mode = isBoxSelection ? .box : .select }
        // 第 70 步（差異表 4）：矩形選択中の (範囲選択) の移動は矩形選択を広げる（原版 BeginSelectArea は矩形の印を変えない。
        // 点の矩形・起点に戻って選択がないときも）
        if mode == .select && isBoxSelection { mode = .box }
        if mode == .box && !isBoxSelection { beginBoxSelection(lock: document.editSettings.boxSelectLock) }	// 原版 Sub_BoxSelectLock
        if move == .nextModified || move == .prevModified { return moveToModifiedLine(next: move == .nextModified, select: mode != .normal) }
        if hasNoDestination(move) { return }	// 第 8 次全面测试（D20）
        // 動けなくても選択の終わりをキャレットにする移動。[EOF] だけの行の「単語の右端へ」は選択を始めるだけ（原版はそこで return する）
        let always = move.alwaysChangesBoxSelection && !(move == .wordRight && !row(caretLayout.line).isLayoutLine)
        switch mode {
        case .normal:
            // 矩形選択中の下への移動は、キャレットが行頭でなければ [EOF] だけの行に入らない（原版 Cursor_UPDOWN は選択を取り消す前に調べる）
            staysAboveEndOfFileRow = isBoxSelection && caretLayout.x != 0
            defer { staysAboveEndOfFileRow = false }
            // 原版：有选择时先取消（←→ 只取消、光标到选择的一端）。
            // 第 66 步：選択を取り消すと上下で保つ横位置は今のキャレットの位置（原版 DisableSelectArea の m_nCaretPosX_Prev）。
            // 幅 0 の選択（動けなかった ⇧↑ のあとなど）も、ここで終わる
            if move != .left && move != .right && macroIsTextSelected != 0 {
                clearSelection()
                preferredX = nil
            }
            if isBoxSelection && validBoxRange == nil { clearSelection() }	// 原版：起点に戻って選択がない矩形選択も終わり（SetBoxSelect(false)）
            performMove(move, box: false)
        case .select:
            // ファイルの最後へは、矩形選択のときと違っていつも変える（原版 Command_GOFILEEND の最後の Command_GOLINEEND）
            modifySelection(always: always || move == .fileEnd) { performMove(move, box: false) }
        case .box:
            beginBoxSelectAreaIfCleared()	// 第 83 步：原版 BeginSelectArea（選択が解除されていたらキャレットから）
            let before = caretLayout
            extendingSelection = true
            performMove(move, box: true)
            extendingSelection = false
            // 原版 ChangeSelectAreaByCurrentCursor：矩形の終わりはキャレットのレイアウト位置（行末より右のこともある）。
            // 第 83 步：キャレットが起点に戻ったら選択なし。上下・左は動けなければ選択を変えない（原版 Cursor_UPDOWN・Command_LEFT は
            // 動けないとき ChangeSelectAreaByCurrentCursor を呼ばない）。右・行頭・行末・ファイルの先頭はいつも呼ぶ
            let after = caretLayout
            if always || after.line != before.line || after.x != before.x { changeBoxSelectionToCaret() }
            // 原版 Command_GOFILEEND の最後の Command_DOWN：起点に戻っていたら、そこから点の矩形を始める。
            // 動けるならもう 1 行下へ（TAB の先頭などで桁が 0 になったときの [EOF] だけの行）
            if move == .fileEnd {
                beginBoxSelectAreaIfCleared()
                extendingSelection = true
                moveVertically(1, box: true)
                extendingSelection = false
                if caretLayout.line != after.line || caretLayout.x != after.x { changeBoxSelectionToCaret() }
            }
            needsDisplay = true
        }
    }

    /// 光标在矩形选择里的位置（第 66 步：原版のキャレットのレイアウト位置）
    var caretBoxPoint: BoxPoint {
        let p = caretLayout
        return BoxPoint(row: p.line, x: CGFloat(p.x))
    }

    /// 画面上能显示的行数（原版 m_nViewRowNum）
    var viewRowCount: Int {
        // 第 91 步：窓口に入っていないビューの visibleRect は無限大のことがある（Int にできず止まっていた）
        let height = visibleRect.height
        guard lineHeight > 0, height.isFinite else { return 1 }
        return max(1, Int(min(floor(height / lineHeight), CGFloat(Int32.max))))
    }

    /// 这一行放到画面的最上面（原版 SetViewTopLine / ScrollAtV：レイアウト行数 + 2 − 画面の行数まで）
    func scrollRow(toTop r: Int) {
        scroll(NSPoint(x: visibleRect.minX, y: rowOriginY(min(r, scrollTopLimit))))
        dropOverscrollIfNeeded()
    }

    /// 原版 ScrollAtV の表示の先頭の限り（レイアウト行数 + 2 − 表示の行数）
    var scrollTopLimit: Int { max(0, document.layoutLineCount + 2 - viewRowCount) }

    /// 第 97 步：CurLineTop 等で最後のページより先までスクロールした後、表示の先頭が限りの中に戻ったら frame を元の大きさに
    func dropOverscrollIfNeeded() {
        if overscrollTopRow > 0 { fitFrameToContent() }
    }

    /// 第 72 步（差異表 19）：キーリピート中か（原版 HandleCommand の bRepeat：同じコマンドが続き、キーを離していない）。
    /// キーボードマクロの記録中・実行中はリピートにしない。単体テストで差し替える
    static var keyRepeatOverride: Bool?
    var isKeyRepeat: Bool {
        if let value = Self.keyRepeatOverride { return value }
        guard let event = NSApp.currentEvent, event.type == .keyDown, event.isARepeat else { return false }
        return !KeyMacroRecorder.shared.isRecording(in: window)
    }

    /// 第 74 步：「少し滑らかにする」の 1 行ごとの描き直し（原版 UpdateWindow）。単体テストで差し替えて回数を数える
    static var repeatedScrollStep: (EditorTextView) -> Void = { view in
        view.scrollCaretToVisible()
        view.enclosingScrollView?.displayIfNeeded()
    }

    /// キーリピート時の回数（原版 Command_LEFT・RIGHT の m_nRepeatedMoveCaretNum、Command_UP・DOWN の m_nRepeatedScrollLineNum）
    private func repeatCount(_ key: String) -> Int {
        guard isKeyRepeat else { return 1 }
        return max(1, Ini.cachedCommonInt(key, default: 0))
    }

    private func performMove(_ move: CursorMove, box: Bool) {
        switch move {
        case .up, .down:
            let sign = move == .up ? -1 : 1
            let count = repeatCount("nRepeatedScrollLineNum")
            // 第 74 步（第 73 步差異表 4）：「少し滑らかにする」は 1 行ずつ動かして毎回描き直す（原版 Command_UP・DOWN の
            // m_nRepeatedScroll_Smooth と UpdateWindow）。動けなくなったらやめる
            if count > 1, Ini.cachedCommonInt("nRepeatedScroll_Smooth", default: 0) != 0 {
                for i in 0..<count {
                    let before = caretLayout.line
                    moveVertically(sign, box: box)
                    if caretLayout.line == before { break }
                    if i < count - 1 { Self.repeatedScrollStep(self) }
                }
            } else {
                moveVertically(sign * count, box: box)
            }
        case .left, .right:
            for _ in 0..<repeatCount("nRepeatedMoveCaretNum") { performSingleMove(move, box: box) }
        default: performSingleMove(move, box: box)
        }
    }

    private func performSingleMove(_ move: CursorMove, box: Bool) {
        switch move {
        case .up: moveVertically(-1, box: box)
        case .down: moveVertically(1, box: box)
        case .up2: moveVertically(-2, box: box)
        case .down2: moveVertically(2, box: box)
        case .left: if box || caretLayoutOverride != nil { layoutLeft(box: box) } else { moveCaretLeft() }
        case .right:
            if box { layoutRightInBox() } else if isFreeCursorMode { layoutRightFree() } else { moveCaretRight() }
            preferredX = nil	// 動けなくても、上下の移動で保つ桁は今の桁（原版 Command_RIGHT）
        case .wordLeft where box: moveWordLeftInBox()
        case .wordRight where box: moveWordRightInBox()
        case .wordLeft, .wordRight:
            // 第 66 步：行末より右のキャレット（原版のロジック位置が改行の後ろ）からの単語移動：
            // 左は行末へ、右は行末から右へ（次の行の頭。空白で始まる行なら最初の単語）
            let raw = caretLogicRaw
            if caretLayoutOverride != nil, raw.line < document.lineCount, raw.column > lineLength(raw.line) {
                setCaret(EditorPosition(line: raw.line, column: lineLength(raw.line)))
                if move == .wordRight { moveWord(left: false) }
            } else {
                moveWord(left: move == .wordLeft)
            }
        case .lineTop: goLineTop(lineTopOnly: false, logical: false)
        case .lineEnd: goLineEnd(logical: false)
        case .logicalLineTop: goLogicalLineTop()
        case .logicalLineEnd:
            setCaret(EditorPosition(line: caret.line, column: lineLength(caret.line)))
        case .halfPageUp: moveVertically(-(macroPageRows > 0 ? macroPageRows : viewRowCount / 2), box: box)
        case .halfPageDown: moveVertically(macroPageRows > 0 ? macroPageRows : viewRowCount / 2, box: box)
        case .pageUp, .pageDown:
            // 原版 Command_1PageUp / Down：画面上的光标位置不变，翻一页（画面行数 - 1）
            let n = (macroPageRows > 0 ? macroPageRows : max(1, viewRowCount - 1)) * (move == .pageUp ? -1 : 1)
            let top = topVisibleRow
            moveVertically(n, box: box)
            scrollRow(toTop: top + n)
        case .fileTop:
            addCurrentLineToHistory()
            // 矩形選択では同じ桁のまま（行末より右・全角の途中でも。原版 Command_GOFILETOP）
            if box { setCaretLayout(EditorLayoutPosition(line: 0, x: caretLayout.x)) } else { setCaret(EditorPosition(line: 0, column: 0)) }
        case .fileEnd:
            addCurrentLineToHistory()
            if box { moveVertically(displayLineCount, box: true) } else { setCaret(document.endPosition) }
        case .nextParagraph, .prevParagraph:
            // 原版 Command_GONEXTPARAGRAPH：キャレットのロジック位置（行末より右のこともある）の桁のまま目的の行へ
            // LogicToLayout し、その行との差を Cursor_UPDOWN で上下に動く（横位置は m_nCaretPosX_Prev）
            let raw = caretLogicRaw
            let target = document.paragraphTarget(fromLine: raw.line, next: move == .nextParagraph)
            guard target >= 0 else { return }
            let from = document.layoutPosition(of: raw).line
            // 最後の行より先は、最後の行に収めずに差を計算する（収めるのは moveVertically。原版 Cursor_UPDOWN）。先に収めると、
            // 折り返した行の行末（ロジック位置は次の行の頭）からは 1 行手前で止まった（第 8 次全面测试 D20）
            let targetRow = target >= lineCountForLayout ? document.layoutLineCount
                : document.layoutPosition(of: EditorPosition(line: target, column: raw.column)).line
            moveVertically(targetRow - from, box: box)
        case .nextModified, .prevModified: break	// cursorCommand で（見つかったときだけ選択を変える）
        }
    }

    private var lineCountForLayout: Int { document.lineCount }

    /// 行き先がない移動か：[EOF] だけの行の「行頭へ」、最後の行より後の「次の段落へ」・先頭の「前の段落へ」。
    /// 原版は選択を取り消す前に return する（選択はそのまま。第 8 次全面测试 D20）
    private func hasNoDestination(_ move: CursorMove) -> Bool {
        switch move {
        case .lineTop, .logicalLineTop: return !row(caretLayout.line).isLayoutLine
        case .nextParagraph, .prevParagraph: return document.paragraphTarget(fromLine: caretLogicRaw.line, next: move == .nextParagraph) < 0
        default: return false
        }
    }

    /// 上下移动：按排版行移动（折り返した行里也一行一行地移动）。横向位置尽量保持。
    /// 超出文档时停在第一行、最后一行（原版 CCaret::Cursor_UPDOWN）。
    /// 第 66 步：原版と同じく、保つ横位置（m_nCaretPosX_Prev）を含む文字の先頭へ。行が短いときは行末、
    /// 矩形選択中は行末より右（保つ横位置のまま）
    func moveVertically(_ delta: Int, box: Bool = false) {
        let from = caretLayout
        var n = delta
        let layoutCount = document.layoutLineCount
        if n > 0 {
            // 移動先が EOF のみの行を含めたレイアウト行数未満になるように
            let existsEOFOnlyLine = displayLineCount > layoutCount || layoutCount == 0
            let maxLine = layoutCount + (existsEOFOnlyLine ? 1 : 0) - 1
            n = min(n, maxLine - from.line)
            if from.line + n == maxLine && existsEOFOnlyLine && (box && from.x != 0 || staysAboveEndOfFileRow) {
                n = max(0, n - 1)	// 矩形選択中は EOF のみの行には移動しない
            }
        } else {
            n = max(n, -from.line)
        }
        let target = from.line + n
        let prevX = preferredX.map { $0 - textOriginX } ?? CGFloat(from.x)
        preferredX = textOriginX + prevX
        let current = row(target)
        let length = current.text.length
        let xs = current.xs
        var index = length
        var beyond = true
        if current.isLayoutLine {
            for i in 0..<length where xs[i + 1] > prevX {
                index = i
                beyond = false
                break
            }
        }
        var x = xs[min(index, xs.count - 1)]
        if beyond && (box || isFreeCursorMode) && current.isLayoutLine { x = prevX }	// フリーカーソルモードと矩形選択中は改行や EOF の前に制限しない
        if target == from.line && Int(x) == from.x { return }
        // 第 97 步：原版 Cursor_UPDOWN は MoveCursor( ptTo, GetDrawSwitch() )：マクロで描画を止めている（SetDrawSwitch(0)）間は
        // キャレットが画面の外へ出てもスクロールしない
        let suppressed = suppressCaretScroll
        if !macroDrawSwitch { suppressCaretScroll = true }
        defer { suppressCaretScroll = suppressed }
        setCaretLayout(EditorLayoutPosition(line: target, x: Int(x)), keepPreferredX: true)
    }

    /// 第 66 步：原版 Command_LEFT をレイアウト位置で（矩形選択中、行末より右・文字の途中のキャレット）。
    /// 文字の途中なら文字の先頭、行末より右なら行末（遠いときは 1 桁ずつ）、行頭なら前の行の末尾（矩形選択中は動かない）
    func layoutLeft(box: Bool) {
        if !box, cancelSelectionBeforeMove(toEnd: false) { return }
        let p = caretLayout
        let current = row(p.line)
        let xs = current.xs
        let indent = Int(xs.first ?? 0)
        let unit = Int(charWidth)
        if p.x <= indent {
            if p.line > 0 && !box {
                let prev = row(p.line - 1)
                setCaret(position(row: p.line - 1, index: prev.text.length), atLineEnd: isWrapped(p.line - 1))
            }
            return
        }
        let length = current.text.length
        let width = Int(xs[length])
        var x: Int
        if let i = (0..<length).first(where: { p.x <= Int(xs[$0 + 1]) }) {
            x = Int(xs[i])
        } else if current.eol != .none {
            // 改行文字（幅 1）の上か、その右
            x = p.x <= width + 1 + (unit - 1) ? width : max(p.x - unit, width + unit)
        } else {
            x = max(p.x - unit, width)
        }
        setCaretLayout(EditorLayoutPosition(line: p.line, x: x))
    }

    /// 第 66 步：矩形選択中の右（原版 Command_RIGHT の矩形選択：行末で止まらず、折り返し桁（または行の幅）まで 1 桁ずつ）
    private func layoutRightInBox() {
        let p = caretLayout
        let current = row(p.line)
        guard current.isLayoutLine else { return }
        let xs = current.xs
        let length = current.text.length
        let width = Int(xs[length])
        let unit = Int(charWidth)
        let hasEol = current.eol != .none
        var to: Int
        let columns = hasEol ? Array(xs[0...length]) : Array(xs[0..<length])
        if let next = columns.first(where: { p.x < Int($0) }) {
            to = Int(next)
        } else if hasEol {
            // 改行文字（幅 1）の後ろ + 1 桁 − 改行の幅
            to = p.x < width + 1 + (unit - 1) ? width + unit : p.x + unit
        } else {
            to = p.x < width ? width : p.x + unit
        }
        let maxLine = document.viewSettings.wrapMethod == .none ? 10240 : document.viewSettings.wrapColumns
        let xMax = max(width, maxLine * unit)
        to = min(to, xMax)
        if to == p.x { return }
        setCaretLayout(EditorLayoutPosition(line: p.line, x: to))
    }

    /// 第 72 步（差異表 11）：共通設定「フリーカーソル」（原版 m_bIsFreeCursorMode）
    var isFreeCursorMode: Bool { Ini.cachedCommonBool("bIsFreeCursorMode") }

    /// 第 72 步（差異表 11）：フリーカーソルモードの右（原版 Command_RIGHT：改行文字の位置で止まらず、
    /// 折り返し桁（「折り返さない」は最大桁）まで 1 桁ずつ。そこまで来たら次の行の頭。折り返した行の右端は次の行の頭）
    private func layoutRightFree() {
        if cancelSelectionBeforeMove(toEnd: true) { return }
        let p = caretLayout
        let current = row(p.line)
        guard current.isLayoutLine else { moveCaretRight(); return }
        let xs = current.xs
        let length = current.text.length
        let width = Int(xs[length])
        if p.x < width && caretLayoutOverride == nil { moveCaretRight(); return }
        let unit = Int(charWidth)
        let wrapped = current.eol == .none
        let nextExists = p.line + 1 < displayLineCount
        let maxLayout = (document.viewSettings.wrapMethod == .none ? 10240 : document.viewSettings.wrapColumns) * unit
        if wrapped && nextExists {
            moveCaretRight()
            return
        }
        var xMax: Int
        var nextImmediately = true
        if wrapped {
            xMax = max(width, maxLayout)
            nextImmediately = false
        } else if width + unit < maxLayout {
            xMax = maxLayout
        } else {
            xMax = width	// 改行文字がぶら下がっているとき
        }
        // 第 80 步：TAB・全角の途中からは次の文字の境目へ（原版 Command_RIGHT：キャレットより右の最初の桁）。
        // 改行の上（行の幅 + 1 点など）からは、改行の右の桁へ（矩形選択の layoutRightInBox と同じ）
        let to = p.x < width ? Int(xs.first(where: { Int($0) > p.x }) ?? CGFloat(width))
            : !wrapped && p.x < width + unit ? width + unit : p.x + unit
        if nextExists && ((nextImmediately && xMax <= to) || (!nextImmediately && xMax < to)) {
            setCaret(EditorPosition(line: current.start.line + 1, column: 0))
            return
        }
        let x = min(to, xMax)
        if x == p.x { return }
        setCaretLayout(EditorLayoutPosition(line: p.line, x: x))
    }

    /// 原版 Command_LEFT：有选择时只取消选择；行头时到上一行的末尾
    private func moveCaretLeft() {
        if cancelSelectionBeforeMove(toEnd: false) { return }
        if caret.column > 0 {
            setCaret(EditorPosition(line: caret.line, column: composedCharacterRange(line: caret.line, at: caret.column - 1).location))
        } else if caret.line > 0 {
            setCaret(EditorPosition(line: caret.line - 1, column: lineLength(caret.line - 1)))
        }
    }

    /// 原版 Command_RIGHT：有选择时只取消选择；行末时到下一行的开头
    private func moveCaretRight() {
        if cancelSelectionBeforeMove(toEnd: true) { return }
        if caretAtLineEnd {
            setCaret(caret)	// 折り返した行の行末からは次の行の頭へ（同じ文字の前。原版 Command_RIGHT の MOVE_NEXTLINE_IMMEDIATELY）
        } else if caret.column < lineLength(caret.line) {
            setCaret(EditorPosition(line: caret.line, column: NSMaxRange(composedCharacterRange(line: caret.line, at: caret.column))))
        } else if caret.line < document.endPosition.line {
            setCaret(EditorPosition(line: caret.line + 1, column: 0))
        } else if caretLayoutOverride != nil {
            // 第 80 步：最後の行の行末より右からは文書の終わりへ（原版 Command_RIGHT：次の行がなければ行の幅に収める）
            setCaret(caret)
        }
    }

    /// 原版 Command_WORDLEFT / WORDRIGHT
    private func moveWord(left: Bool) {
        var target = EditorPosition()
        // 折り返した行の行末から右へは、その行に単語がないので次の行の頭へ（原版 NextWord はレイアウト行の中だけを探す）
        if left || !caretAtLineEnd, document.wordMoveTarget(from: caret, left: left, position: &target) {
            setCaret(target)
            return
        }
        // 行内没有时按一个字移动（跨到前后的行）
        if left {
            // 第 80 步：TAB・全角の途中からは文字の先頭へ（原版 Command_WORDLEFT → Command_LEFT はレイアウト位置で動く）
            if caretLayoutOverride != nil { layoutLeft(box: false) } else { moveCaretLeft() }
            return
        }
        moveCaretRight()
        // 原版：移到下一行后，那一行以空白开始时再找一次单词
        let at = caretRowAndIndex
        let text = row(at.row).text
        if at.index == 0, text.length > 0, text.character(at: 0) == 0x20 || text.character(at: 0) == 0x09,
           document.wordMoveTarget(from: caret, left: false, position: &target) {
            setCaret(target)
        }
    }

    /// 第 83 步：矩形選択中の単語の左端へ（原版 Command_WORDLEFT：単語はキャレットの行の中だけで探し（PrevWord）、なければ
    /// Command_LEFT（矩形選択中は前の行へ行かない。文字の途中なら文字の先頭）。行末より右からは行末へ）
    private func moveWordLeftInBox() {
        let p = caretLayout
        guard p.line < document.layoutLineCount, row(p.line).isLayoutLine else {
            layoutLeft(box: true)
            return
        }
        let logic = document.logicPosition(of: p)
        if logic.line < document.lineCount, logic.column > lineLength(logic.line), document.eol(ofLine: logic.line) != .none {
            setCaret(EditorPosition(line: logic.line, column: lineLength(logic.line)))	// 改行の後ろから：改行の前（行末）
            return
        }
        var target = EditorPosition()
        let from = EditorPosition(line: logic.line, column: min(logic.column, lineLength(logic.line)))
        if document.wordMoveTarget(from: from, left: true, position: &target) {
            setCaret(target)
            return
        }
        layoutLeft(box: true)
    }

    /// 第 83 步：矩形選択中の単語の右端へ（原版 Command_WORDRIGHT：単語はキャレットの行の中だけで探し（NextWord：改行・行末より右からは
    /// 見つからない）、なければ Command_RIGHT（矩形選択中は次の行へ行かず 1 桁右）。そのあと行が空白・TAB で始まるならもう一度）
    private func moveWordRightInBox() {
        var tryAgain = false
        while true {
            let p = caretLayout
            guard p.line < document.layoutLineCount, row(p.line).isLayoutLine else { return }
            if tryAgain {
                let text = row(p.line).text
                guard text.length > 0, text.character(at: 0) == 0x20 || text.character(at: 0) == 0x09 else { return }
            }
            let logic = document.logicPosition(of: p)
            var target = EditorPosition()
            if logic.line < document.lineCount, logic.column < lineLength(logic.line),
               document.wordMoveTarget(from: logic, left: false, position: &target) {
                setCaret(target)
                return
            }
            layoutRightInBox()
            if tryAgain { return }
            tryAgain = true
        }
    }

    /// 原版 Command_GOLINETOP：先到行头的空白之后；已经在那里时到行头。
    /// 第 66 步：マクロの引数（lineTopOnly：1 空白を飛ばさず行頭へ、logical：8 改行単位の行頭）も原版と同じ
    func goLineTop(lineTopOnly: Bool, logical: Bool) {
        var top: EditorLayoutPosition
        if logical {
            top = document.layoutPosition(of: EditorPosition(line: caretLogicRaw.line, column: 0))
        } else {
            let r = caretLayout.line
            top = EditorLayoutPosition(line: r, x: Int(row(r).xs.first ?? 0))
        }
        if !lineTopOnly {
            var y = top.line - 1
            var index = 0
            var rowLength = 0
            repeat {
                y += 1
                let r = row(y)
                guard r.isLayoutLine else { return }	// 原版：行のデータがなければ何もしない
                rowLength = r.text.length + (r.eol != .none ? 1 : 0)
                let start = r.start.column
                index = document.indentEnd(line: r.start.line, from: start, to: start + rowLength) - start
                // 折り返した行が空白だけ：改行単位なら次の行を見る
                if index == 0 && r.eol == .none && r.text.length > 0 && Self.isBlankRow(r.text) { index = rowLength }
            } while logical && index >= rowLength && document.layoutLineCount - 1 > y
            if index >= rowLength { index = 0 }
            if index == 0 { y = top.line }
            let xs = row(y).xs
            let p = EditorLayoutPosition(line: y, x: Int(xs[min(index, xs.count - 1)]))
            let c = caretLayout
            if c.line != p.line || c.x != p.x { top = p }
        }
        setCaretLayout(top)
    }

    /// 空白・TAB・全角空白だけ
    static func isBlankRow(_ text: NSString) -> Bool {
        for i in 0..<text.length where ![0x20, 0x09, 0x3000].contains(text.character(at: i)) { return false }
        return true
    }

    /// 原版 Command_GOLINEEND：レイアウト行の末尾（logical：8 改行単位の行の末尾）
    func goLineEnd(logical: Bool) {
        var r = caretLayout.line
        if logical {
            while r + 1 < document.layoutLineCount && row(r + 1).isLayoutLine && row(r + 1).start.column != 0 { r += 1 }
        }
        let current = row(r)
        setCaretLayout(EditorLayoutPosition(line: r, x: current.isLayoutLine ? Int(current.xs[current.text.length]) : 0))
    }

    /// 改行単位的行头（原版 Command_GOLINETOP 的 lparam 8）
    private func goLogicalLineTop() {
        let line = caret.line
        guard line < document.lineCount else { return }
        let indent = document.indentEnd(line: line, from: 0, to: lineLength(line) + 1)
        let target = EditorPosition(line: line, column: indent)
        setCaret(Self.same(target, caret) ? EditorPosition(line: line, column: 0) : target)
    }

    /// 原版 Command_MODIFYLINE_NEXT / PREV。見つかったときだけ選択を変える（原版は探してから MoveCursorSelecting）
    private func moveToModifiedLine(next: Bool, select: Bool) {
        var target = EditorPosition()
        var wrapped: ObjCBool = false
        if document.modifiedLineTarget(from: caretLogicRaw, next: next, position: &target, wrapped: &wrapped) {
            moveCursorSelecting(target, select: select)
            if wrapped.boolValue { sendSearchStatus(next: next, wrapped: true) }	// 第 44 步：ステータスメッセージ
            return
        }
        sendSearchStatus(next: next, wrapped: nil)
        Self.alertNotFound(next
            ? L10n.tr("前方(↓) に変更行が見つかりません。", comment: "STR_MODLINE_NEXT_NOT_FOUND")
            : L10n.tr("後方(↑) に変更行が見つかりません。", comment: "STR_MODLINE_PREV_NOT_FOUND"))
    }

    // MARK: - 画面的滚动

    /// カーソル行をウィンドウ中央へ（F_CURLINECENTER）
    @objc func curLineCenter(_ sender: Any?) {
        moveViewTopLine(caretRowAndIndex.row - viewRowCount / 2)
    }

    /// カーソル行をウィンドウ上部へ（F_CURLINETOP）
    @objc func curLineTop(_ sender: Any?) {
        moveViewTopLine(caretRowAndIndex.row)
    }

    /// カーソル行をウィンドウ下部へ（F_CURLINEBOTTOM）：原版 Command_CURLINEBOTTOM は表示の先頭を「キャレット行 − 画面の行数」に
    /// （第 66 步：以前は + 1 していた）
    @objc func curLineBottom(_ sender: Any?) {
        moveViewTopLine(caretLayout.line - viewRowCount)
    }

    /// 第 97 步：原版 MoveViewTopLine：表示の先頭を 0 より小さくしないだけで、上の限り（ScrollAtV のレイアウト行数 + 2 − 表示の行数）はない。
    /// 文末の近くでは最後のページより先までスクロールする（その分だけ frame を伸ばす。普通のスクロールで限りの中へ戻ったら元に戻す）
    func moveViewTopLine(_ r: Int) {
        let top = max(0, r)
        overscrollTopRow = top > scrollTopLimit ? top : 0
        // 伸ばしている間（縦のスクロールバーが出てタイルし直し、そこから fitFrameToContent が呼ばれることがある）は、
        // まだ表示の先頭が限りの中でも伸ばした分をやめない
        movingViewTopLine = true
        defer { movingViewTopLine = false }
        fitFrameToContent(keepOverscroll: true)
        scroll(NSPoint(x: visibleRect.minX, y: rowOriginY(top)))
    }

    /// テキストを１行下へスクロール（F_WndScrollDown，原版 Ctrl+↑。第 66 步：原版 Command_WndScrollDown の計算）。
    /// 選択がなく、キャレットが画面の下の余白より下になったら 1 行上へ（文書の最後の近くでは余白の位置へ）
    @objc func wndScrollDown(_ sender: Any?) {
        let margin = max(1, viewRowCount / 20) + 2
        scrollRow(toTop: max(0, topVisibleRow - 1))
        guard !hasSelection else { return }
        let y = caretLayout.line
        if y > viewRowCount + topVisibleRow - margin {
            let count = document.layoutLineCount
            moveVertically(y > count - margin ? (count - margin) - y : -1)
        }
    }

    /// テキストを１行上へスクロール（F_WndScrollUp，原版 Ctrl+↓。第 66 步：原版 Command_WndScrollUp の計算）
    @objc func wndScrollUp(_ sender: Any?) {
        let margin = max(1, viewRowCount / 20)
        scrollRow(toTop: topVisibleRow + 1)
        guard !hasSelection else { return }
        if caretLayout.line < topVisibleRow + margin {
            moveVertically(topVisibleRow == 1 ? margin + 1 : 1)
        }
    }

    /// ホイールアップ／ダウン／左／右、ホイールページ～（F_WHEELUP 等：按键分配给鼠标的滚轮时用。キー・メニューからは zDelta 0＝120）
    @objc func wheelCommandAction(_ sender: Any?) {
        guard let code = Self.commandCode(of: sender) else { return }
        wheelCommand(code, zDelta: 0)
    }

    /// 第 97 步：原版 Command_WHEELUP 等 → OnMOUSEWHEEL2。zDelta はマクロの引数（0 は 120。WPARAM の上位 16 ビットなので short）。
    /// 向きはコマンドで決まり、量は |zDelta| × 行数 ÷ 120（行数 3（WheelScrollLines・WheelScrollChars）、ページは表示の行数・桁数 − 1）。
    /// 割り切れない分は次に持ち越す（同じコマンド・同じ向きのときだけ。違えば捨てる）。キャレットは動かさない
    func wheelCommand(_ code: Int, zDelta: Int) {
        guard (30385...30392).contains(code) else { return }
        let backward = [30385, 30387, 30389, 30391].contains(code)	// 上・左（原版 SB_LINEUP）
        let horizontal = [30387, 30388, 30391, 30392].contains(code)
        let page = code >= 30389
        let raw = Int(Int16(truncatingIfNeeded: zDelta == 0 ? 120 : zDelta))
        let delta = (backward ? 1 : -1) * abs(raw)	// 原版：上・左は正、下・右は負
        var rollLines = 3
        if page { rollLines = horizontal ? viewColumnCount - 1 : viewRowCount - 1 }
        rollLines = max(1, rollLines)
        if code != wheelScrollCommand || (delta < 0 && 0 < wheelScrollDelta) || (0 < delta && wheelScrollDelta < 0) {
            wheelScrollDelta = 0
            wheelScrollCommand = code
        }
        wheelScrollDelta += delta
        let count = abs(wheelScrollDelta) * rollLines / 120
        wheelScrollDelta = (abs(wheelScrollDelta) - count * 120 / rollLines) * (backward ? 1 : -1)
        let n = (backward ? -1 : 1) * count
        guard n != 0 else { return }
        if horizontal {
            let maxX = max(0, bounds.width - visibleRect.width)
            scroll(NSPoint(x: min(max(0, visibleRect.minX + CGFloat(n) * charWidth), maxX), y: visibleRect.minY))
        } else {
            scrollRow(toTop: max(0, topVisibleRow + n))	// 原版 ScrollAtV（0 〜 レイアウト行数 + 2 − 表示の行数）
        }
    }

    /// 表示の桁数（原版 m_nViewColNum。マクロの GetViewColumns と同じ）
    var viewColumnCount: Int {
        guard charWidth > 0, visibleRect.width.isFinite else { return 1 }
        return max(1, Int(floor((visibleRect.width - textOriginX) / charWidth)))
    }

    // MARK: - キー＋ホイール（第 72 步・差異表 18）

    /// ホイールの動き方（原版 OnMOUSEWHEEL2 の bKeyPageScroll・bHorizontal）
    enum WheelScrollMode: Equatable { case normal, page, horizontal, horizontalPage }

    /// 共通設定『全般』の「キー/マウスボタン＋ホイールでページスクロール／横スクロール」（原版 IsSpecialScrollMode）。
    /// 値：2 中ボタン、3 サイドボタン 1、4 サイドボタン 2、16 SHIFT、17 CONTROL（Mac は ⌃）
    static func isSpecialScrollMode(_ setting: Int, flags: NSEvent.ModifierFlags, buttons: Int) -> Bool {
        switch setting {
        case 2: return buttons & (1 << 2) != 0
        case 3: return buttons & (1 << 3) != 0
        case 4: return buttons & (1 << 4) != 0
        case 16: return flags.contains(.shift)
        case 17: return flags.contains(.control)
        default: return false
        }
    }

    static func wheelScrollMode(flags: NSEvent.ModifierFlags, buttons: Int) -> WheelScrollMode {
        let page = isSpecialScrollMode(Ini.cachedCommonInt("nPageScrollByWheel", default: 0), flags: flags, buttons: buttons)
        let horizontal = isSpecialScrollMode(Ini.cachedCommonInt("nHorizontalScrollByWheel", default: 0), flags: flags, buttons: buttons)
        switch (page, horizontal) {
        case (true, true): return .horizontalPage
        case (true, false): return .page
        case (false, true): return .horizontal
        default: return .normal
        }
    }

    override func scrollWheel(with event: NSEvent) {
        // 第 97 步：本物のホイールは原版 OnMOUSEWHEEL2( F_0 )：コマンドの持ち越しは捨てる
        wheelScrollCommand = 0
        wheelScrollDelta = 0
        let mode = Self.wheelScrollMode(flags: event.modifierFlags, buttons: NSEvent.pressedMouseButtons)
        guard mode != .normal else {
            if !runWheelFunction(event) { super.scrollWheel(with: event) }
            return
        }
        if NSEvent.pressedMouseButtons & 0b11100 != 0 { wheelScrolledWithButton = true }
        // Mac は SHIFT＋ホイールを横の動きにして届けるので、縦・横の大きいほうを使う
        let delta = Self.wheelDelta(event)
        guard delta != 0 else { return }
        wheelScroll(mode: mode, delta: delta, precise: event.hasPreciseScrollingDeltas)
    }

    /// ホイールの量（正は上・左へ）。縦・横の大きいほう
    private static func wheelDelta(_ event: NSEvent) -> CGFloat {
        abs(event.scrollingDeltaY) >= abs(event.scrollingDeltaX) ? event.scrollingDeltaY : event.scrollingDeltaX
    }

    /// 共通設定『キー割り当て』でホイールに割り当てた機能（原版 OnMOUSEWHEEL2。既定は Ctrl＋上下がフォントサイズ拡大・縮小。
    /// 第 8 次全面测试 B16：前は見ていなかった）。動いていなければ nil
    private func wheelFunction(of event: NSEvent) -> (code: Int, horizontal: Bool, delta: CGFloat)? {
        // トラックパッドは動かし始めたときの修飾キーで決める（途中・慣性の間に ⌘C などを押しても機能が変わらないように）
        let gesture = event.phase != [] || event.momentumPhase != []
        if event.phase == .began || !gesture { wheelGestureFlags = gesture ? event.modifierFlags : nil }
        let flags = wheelGestureFlags ?? event.modifierFlags
        let delta = Self.wheelDelta(event)
        guard delta != 0 else { return nil }
        // Mac は SHIFT＋マウスのホイールを横の動きにして届けるので、縦に戻して見る
        let horizontal = abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY)
            && (event.hasPreciseScrollingDeltas || !flags.contains(.shift))
        let button = horizontal ? (delta > 0 ? 9 : 10) : (delta > 0 ? 7 : 8)	// 原版 MOUSEFUNCTION_WHEELUP・DOWN・LEFT・RIGHT
        return (EditorCore.command(forMouseButton: button, modifiers: Self.mouseModifiers(flags)), horizontal, delta)
    }

    /// ホイールに割り当てた機能をする。割り当てが普通のスクロールのまま（標準の動きに任せる）なら false
    ///
    /// 原版と違うところ：共通設定『全般』の「キー＋ホイールでページ・横スクロール」を先に見る（自分で選んだ設定のほうを使う。
    /// 原版は既定のフォントサイズの割り当てが勝ち、CONTROL を選んでも動かない）
    private func runWheelFunction(_ event: NSEvent) -> Bool {
        guard let (code, horizontal, delta) = wheelFunction(of: event) else { return false }
        guard (30385...30392).contains(code) else { return runWheelCommand(code, delta: delta, event) }	// F_WHEELUP〜F_WHEELPAGERIGHT
        let backward = [30385, 30387, 30389, 30391].contains(code), sideways = [30387, 30388, 30391, 30392].contains(code)
        let page = code >= 30389
        if !page && sideways == horizontal && backward == (delta > 0) { return false }
        wheelScroll(mode: page ? (sideways ? .horizontalPage : .page) : (sideways ? .horizontal : .normal),
                    delta: backward ? abs(delta) : -abs(delta), precise: event.hasPreciseScrollingDeltas)
        return true
    }

    /// スクロールのほかの機能を割り当てていればする（ミニマップの上のホイール。スクロールはミニマップが自分でする）
    func runWheelCommand(_ event: NSEvent) -> Bool {
        guard Self.wheelScrollMode(flags: event.modifierFlags, buttons: NSEvent.pressedMouseButtons) == .normal,
              let (code, _, delta) = wheelFunction(of: event), !(30385...30392).contains(code) else { return false }
        return runWheelCommand(code, delta: delta, event)
    }

    /// 1 刻みに 1 回（トラックパッドは 3 行分で 1 刻み。指を離した後の慣性ではしない）。割り当てなし（0）は何もしない
    private func runWheelCommand(_ code: Int, delta: CGFloat, _ event: NSEvent) -> Bool {
        guard code != 0, event.momentumPhase == [], !hasMarkedText() else { return true }
        if !event.hasPreciseScrollingDeltas {
            CommandTable.perform(code, from: self)
            return true
        }
        if wheelCommandRest.code != code || event.phase == .began { wheelCommandRest = (code, 0) }
        wheelCommandRest.points += abs(delta)
        let notch = lineHeight * 3
        while notch > 0, wheelCommandRest.points >= notch {
            wheelCommandRest.points -= notch
            CommandTable.perform(code, from: self)
        }
        return true
    }

    /// delta はホイールの量（正は上・左へ）。1 刻みで、ページなら画面の大きさ、横なら 3 桁（原版 nRollLineNum）
    func wheelScroll(mode: WheelScrollMode, delta: CGFloat, precise: Bool) {
        let page = mode == .page || mode == .horizontalPage
        let horizontal = mode == .horizontal || mode == .horizontalPage
        let unit = horizontal ? charWidth : lineHeight
        guard unit > 0 else { return }
        let perNotch = CGFloat(page ? (horizontal ? max(1, viewColumnCount - 1) : max(1, viewRowCount - 1)) : 3)
        // トラックパッドは点の量なので、普通の 1 行（3 行で 1 刻み）に合わせて大きくする
        let amount = precise ? -delta / (lineHeight * 3) * perNotch * unit : -(delta > 0 ? 1 : -1) * perNotch * unit * max(1, (abs(delta)).rounded())
        let maxY = max(0, bounds.height - visibleRect.height)
        let maxX = max(0, bounds.width - visibleRect.width)
        if horizontal {
            scroll(NSPoint(x: min(max(0, visibleRect.minX + amount), maxX), y: visibleRect.minY))
        } else {
            scroll(NSPoint(x: visibleRect.minX, y: min(max(0, visibleRect.minY + amount), maxY)))
        }
    }

    // MARK: - 移動履歴

    /// 原版 CEditView::AddCurrentLineToHistory（キャレットのロジック位置。行末より右のこともある）
    func addCurrentLineToHistory(at position: EditorPosition? = nil) {
        jumpHistory.add(position ?? caretLogicRaw)
    }

    /// 移動履歴の位置へ。その後の編集で最後の行より下になっていたら文書の終わり（原版 LogicToLayout → GetAdjustCursorPos）。
    /// 行が短くなっていたら行末（原版は改行の後ろに置くが、そこで打つと空白が入るので、Mac 版はわざと行末にする）
    private func moveToHistory(_ position: EditorPosition) {
        moveCursorSelecting(position.line >= document.lineCount ? document.endPosition : position)
    }

    /// 移動履歴: 前へ（F_JUMPHIST_PREV）
    @objc func jumpHistoryPrev(_ sender: Any?) {
        // 原版：没有「次」时（在最新的位置）先记下现在的位置再回去
        if !jumpHistory.canNext {
            addCurrentLineToHistory()
            _ = jumpHistory.prev()
        }
        if let p = jumpHistory.prev() { moveToHistory(p) }
    }

    /// 移動履歴: 次へ（F_JUMPHIST_NEXT）
    @objc func jumpHistoryNext(_ sender: Any?) {
        if let p = jumpHistory.next() { moveToHistory(p) }
    }

    /// 現在位置を移動履歴に登録（F_JUMPHIST_SET）
    @objc func jumpHistorySet(_ sender: Any?) {
        addCurrentLineToHistory()
    }

    /// 原版 MoveCursorSelecting( …, m_bSelectingLock )：選択状態のロック中は選択しながら移動する。
    /// 矩形選択のロック中も矩形を広げる（第 97 步：ブックマーク次/前・対括弧・移動履歴・差分移動・アウトラインからのジャンプも。
    /// 以前は第 89 步 Jump・第 95 步 次/前の関数だけが moveCursorSelectingKeepingBox で広げていた）
    func moveCursorSelecting(_ position: EditorPosition, select: Bool? = nil) {
        moveSelecting(select ?? selectingLock) { setCaret(position) }
    }

    /// 原版 MoveCursorSelecting( pt, bSelect )：select なら選択の終わりをキャレットにする（矩形選択中は矩形のまま。動かなくても）。
    /// そうでなければ選択を取り消す
    func moveSelecting(_ select: Bool, _ move: () -> Void) {
        if select && isBoxSelection {
            extendBox(move)
        } else if select {
            modifySelection(move)
        } else {
            if macroIsTextSelected != 0 || isBoxSelection { clearSelection() }
            move()
        }
    }

    // MARK: - 選択

    /// 現在位置の単語選択（F_SELECTWORD）：单词选中，光标在单词的末尾
    @objc func selectCurrentWord(_ sender: Any?) {
        guard !hasMarkedText() else { return }
        clearSelection()
        var range = EditorRange()
        guard document.wordRange(at: caret, range: &range) else { return }
        setSelection(from: range.from, to: range.to)
    }

    /// 1行選択（F_SELECTLINE）：光标所在的逻辑行（含换行）
    @objc func selectCurrentLine(_ sender: Any?) {
        guard !hasMarkedText() else { return }
        let line = caret.line
        let from = EditorPosition(line: line, column: 0)
        let to = line + 1 < document.lineCount ? EditorPosition(line: line + 1, column: 0) : document.endPosition
        if Self.same(from, to) {
            clearSelection()	// 只有 [EOF] 的行不选择
            setCaret(from)
            return
        }
        clearSelection()	// 選択のロックも解く（原版 Command_GOLINETOP( false ) → DisableSelectArea。B19）
        setSelection(from: from, to: to)
        selectionBase = EditorRange(from: from, to: to)	// 原版 Command_SELECTLINE の m_sSelectBgn.SetTo（B18）
    }

    /// 範囲選択開始（F_BEGIN_SEL，F6）：从光标开始选择，并锁定（再按一次解除锁定）
    @objc func beginSelection(_ sender: Any?) {
        guard !hasMarkedText() else { return }
        if macroIsTextSelected == 0 {	// 文字のない所だけの選択・点の矩形も選択（原版 IsTextSelected）：ロックだけ切り替える
            isBoxSelection = false
            selectionAnchor = caret
            selectionAnchorLayout = caretLayoutForAnchor	// 第 78 步：行末より右なら起点もそこ（選択にはならない）
        }
        selectingLock.toggle()
    }

    /// 矩形範囲選択開始（F_BEGIN_BOX，Shift+F6）
    @objc func beginBoxSelectionAction(_ sender: Any?) {
        guard !hasMarkedText() else { return }
        clearSelection()
        beginBoxSelection(lock: true)
    }

    /// 从光标开始矩形选择（原版 Command_BEGIN_BOXSELECT）
    func beginBoxSelection(lock: Bool) {
        if macroIsTextSelected != 0 { preferredX = nil }	// 原版 DisableSelectArea
        selectionAnchor = nil
        isBoxSelection = true
        boxSelectionCleared = false	// 第 83 步：原版 BeginSelectArea：点の矩形も選択（IsTextSelected）
        boxAnchor = caretBoxPoint
        boxEnd = boxAnchor
        selectingLock = lock
        needsDisplay = true
    }

    /// 移动系菜单的有效・無効（原版 IsFuncEnable）。不是移动系时 nil
    func validateCursorMenuItem(_ menuItem: NSMenuItem) -> Bool? {
        switch menuItem.action {
        case #selector(cursorCommandAction(_:)), #selector(curLineCenter(_:)), #selector(curLineTop(_:)),
             #selector(curLineBottom(_:)), #selector(wndScrollDown(_:)), #selector(wndScrollUp(_:)),
             #selector(wheelCommandAction(_:)), #selector(jumpHistorySet(_:)), #selector(selectCurrentWord(_:)),
             #selector(selectCurrentLine(_:)), #selector(beginSelection(_:)), #selector(beginBoxSelectionAction(_:)):
            return !hasMarkedText()
        case #selector(jumpHistoryPrev(_:)):
            return !hasMarkedText() && (jumpHistory.canPrev || !jumpHistory.marks.isEmpty)
        case #selector(jumpHistoryNext(_:)):
            return !hasMarkedText() && jumpHistory.canNext
        default:
            return nil
        }
    }
}

/// 按键执行命令时的 sender：带着功能编号（菜单是 NSMenuItem.tag）
final class CommandSender: NSObject {
    let code: Int
    /// マクロの一つ目の引数（数値・文字列。キー・メニューからは 0・nil）
    let option: Int
    let text: String?
    init(_ code: Int, argument: String? = nil) {
        self.code = code
        text = argument
        option = argument.map(MacroHost.wtoi) ?? 0
    }
}
