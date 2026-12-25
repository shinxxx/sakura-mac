// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge

/// 第 59 步：复制的各种方式（原版 CViewCommander_Clipboard.cpp）。
///
/// 折り返し位置に改行をつけてコピー・CRLF改行でコピー（Command_COPY 的参数）、選択範囲内全行コピー・引用符付きコピー・
/// 行番号付きコピー（CEditView::CopySelectedAllLines）、色付きHTMLコピー・行番号色付きHTMLコピー（Command_COPY_COLOR_HTML）、
/// このファイルのパス名とカーソル位置をコピー（Command_COPYTAG）、キー割り当て一覧をコピー（Command_CREATEKEYBINDLIST）。
/// 文字的做法在核心库（Document::GetCopyText 等，与原版相同），这里是选择、剪贴板和菜单。
extension EditorTextView {
    /// 功能编号（Funccode_x.hsrc）
    enum CopyCode {
        static let copyAddCRLF = 30608, copyCRLF = 30603
        static let copyLines = 30610, copyLinesAsPassage = 30611, copyLinesWithLineNumber = 30612
        static let copyColorHtml = 30613, copyColorHtmlLineNumber = 30614
        static let copyTag = 30621, createKeyBindList = 30630
    }

    /// HTML 的剪贴板类型（原版 Windows 剪贴板的「HTML Format」）
    static let htmlType = NSPasteboard.PasteboardType.html

    // MARK: - 折り返し位置に改行をつけてコピー・CRLF改行でコピー

    /// 編集 > 折り返し位置に改行をつけてコピー（F_COPY_ADDCRLF：Command_COPY(false, true)）
    @objc func copyAddCRLF(_ sender: Any?) {
        copyCommand(addEolAtWrap: true, newEol: .none)
    }

    /// 編集 > CRLF改行でコピー（F_COPY_CRLF：Command_COPY(false, 共通設定, CRLF)）
    @objc func copyCRLF(_ sender: Any?) {
        copyCommand(addEolAtWrap: document.editSettings.addEolAtWrapOnCopy, newEol: .crlf)
    }

    /// 原版 Command_COPY（コピーの共通部分）
    func copyCommand(addEolAtWrap: Bool, newEol: EditorEol) {
        guard !hasMarkedText() else { return }
        let settings = document.editSettings
        if let box = validBoxRange {	// 第 83 步：切り取りと同じく、点の矩形選択（解除されていない）もコピー（各行 CRLF）
            guard setClipboard(document.boxText(box), column: true) else { return }	// 矩形は各行 CRLF（改行コードの指定は効かない）
        } else if let selection {
            guard setClipboard(document.copyText(in: selection, addEolAtWrap: addEolAtWrap, newEol: newEol, quote: nil, lineNumber: false)) else { return }
        } else if macroIsTextSelected != 0 {
            guard setClipboard("") else { return }	// 文字のない選択（D20。copy(_:) と同じ）
        } else {
            // 非選択時は、カーソル行をコピーする（CopyCurLine）
            guard settings.copyWithoutSelection else { return }	// 何もしない（音も鳴らさない）
            let text = document.copyText(ofLayoutLine: caretRowAndIndex.row, addEolAtWrap: addEolAtWrap, newEol: newEol)
            if !text.isEmpty { setClipboard(text, line: settings.lineModePaste) }
        }
        // 選択範囲の後片付け
        selectingLock = false
        if settings.clearSelectionAfterCopy && macroIsTextSelected != 0 {
            clearSelection()
            preferredX = nil	// 原版 DisableSelectArea（D20）
        }
    }

    // MARK: - 選択範囲内全行コピー・引用符付き・行番号付き

    /// 編集 > 選択範囲内全行コピー（F_COPYLINES）
    @objc func copyLines(_ sender: Any?) {
        copySelectedAllLines(quote: nil, lineNumber: false)
    }

    /// 編集 > 選択範囲内全行引用符付きコピー（F_COPYLINESASPASSAGE）：共通設定『書式』の引用符
    @objc func copyLinesAsPassage(_ sender: Any?) {
        copySelectedAllLines(quote: Self.quoteString, lineNumber: false)
    }

    /// 編集 > 選択範囲内全行行番号付きコピー（F_COPYLINESWITHLINENUMBER）
    @objc func copyLinesWithLineNumber(_ sender: Any?) {
        copySelectedAllLines(quote: nil, lineNumber: true)
    }

    /// 共通設定『書式』の引用符（原版 m_sFormat.m_szInyouKigou）
    static var quoteString: String {
        Ini.common.string("szInyouKigou", default: "> ")
    }

    /// 选择的两端（排版位置）。普通选择是前后，矩形选择是起点和终点（原版 m_sSelect）
    private var selectionLayoutEnds: (from: EditorLayoutPosition, to: EditorLayoutPosition, box: Bool)? {
        if isBoxSelection, boxAnchor != boxEnd {
            return (EditorLayoutPosition(line: boxAnchor.row, x: Int(boxAnchor.x)),
                    EditorLayoutPosition(line: boxEnd.row, x: Int(boxEnd.x)), true)
        }
        guard let selection else { return nil }
        return (document.layoutPosition(of: selection.from), document.layoutPosition(of: selection.to), false)
    }

    /// 原版 CEditView::CopySelectedAllLines：选择扩大到所有行的整行，复制
    func copySelectedAllLines(quote: String?, lineNumber: Bool) {
        guard !hasMarkedText(), let ends = selectionLayoutEnds else { return }	// テキストが選択されているか
        // 矩形の上下は行（原版 m_sSelect の y）。普通の選択は、行末より右から始まるときもその行から
        var from = selectionLayoutRange?.from ?? ends.from, to = selectionLayoutRange?.to ?? ends.to
        if ends.box {
            from = EditorLayoutPosition(line: min(ends.from.line, ends.to.line), x: from.x)
            to = EditorLayoutPosition(line: max(ends.from.line, ends.to.line), x: to.x)
        }
        var newFrom = EditorLayoutPosition(), newTo = EditorLayoutPosition()
        document.allLinesSelection(from: from, to: to, box: ends.box, newFrom: &newFrom, newTo: &newTo)
        // 選択範囲内の全行を選択状態にする（矩形選択は解除）
        clearSelection()
        let start = logicPosition(row: newFrom.line, x: newFrom.x)
        let end = logicPosition(row: newTo.line, x: newTo.x)
        setSelection(from: start, to: end)
        guard let selection else {
            Self.beep()	// GetSelectedData の失敗（範囲がない）
            return
        }
        setClipboard(document.copyText(in: selection, addEolAtWrap: document.editSettings.addEolAtWrapOnCopy, newEol: .none,
                                       quote: quote, lineNumber: lineNumber))
    }

    // MARK: - 色付きHTMLコピー

    /// 編集 > 選択範囲内色付きHTMLコピー（F_COPY_COLOR_HTML）
    @objc func copyColorHtml(_ sender: Any?) {
        copyColorHtml(lineNumber: false)
    }

    /// 編集 > 選択範囲内行番号色付きHTMLコピー（F_COPY_COLOR_HTML_LINENUMBER）
    @objc func copyColorHtmlLineNumber(_ sender: Any?) {
        copyColorHtml(lineNumber: true)
    }

    /// 原版 Command_COPY_COLOR_HTML：HTML 的文字（<pre>…</pre>）放进剪贴板的 HTML 和文字两种格式。
    /// 原版的「HTML Format」（CF_HTML）在 Mac 是 public.html：放整个 HTML 文档（UTF-8，带 StartFragment・EndFragment 的注释），
    /// 文字格式与原版相同是 HTML 的源码
    func copyColorHtml(lineNumber: Bool) {
        guard !hasMarkedText(), let ends = selectionLayoutEnds, (ends.from.line != ends.to.line || ends.from.x != ends.to.x) else { return }
        let marking = searchState.markOn && !searchState.key.isEmpty	// 画面に検索文字列のマークを出しているとき
        let html = document.colorHtml(from: ends.from, to: ends.to, box: ends.box, lineNumber: lineNumber,
                                      searchKey: marking ? searchState.key : nil, searchOptions: searchState.options)
        if !Self.setHtmlClipboard(html, on: pasteboard) { Self.showClipboardError(cut: false) }
    }

    /// Mac 的 public.html 的内容（原版 CF_HTML 的 <html><body> 和目印的注释 + 文字编码的指定）
    static func htmlDocument(fragment: String) -> String {
        "<html><head><meta charset=\"utf-8\"></head><body>\r\n<!--StartFragment -->\r\n" + fragment
            + "\r\n<!--EndFragment-->\r\n</body></html>\r\n"
    }

    /// HTML（原版 SetHtmlText）と文字（SetText）
    static func setHtmlClipboard(_ html: String, on pasteboard: NSPasteboard) -> Bool {
        let data = Data(htmlDocument(fragment: html).utf8), contents = pasteboardContents(html)
        return writeClipboard(types: [htmlType, .string] + (contents.raw == nil ? [] : [rawTextType]), size: data.count + html.utf8.count,
                              on: pasteboard) { board in
            var ok = board.setData(data, forType: htmlType)
            ok = board.setString(contents.text, forType: .string) && ok
            if let raw = contents.raw { ok = board.setData(raw, forType: rawTextType) && ok }
            return ok
        }
    }

    // MARK: - パス名とカーソル位置・キー割り当て一覧

    /// ファイル > このファイルのパス名とカーソル位置をコピー（F_COPYTAG）：「パス (行,桁): 」。無題はビープ
    @objc func copyTag(_ sender: Any?) {
        let path = document.path
        guard !path.isEmpty else {
            Self.beep()
            return
        }
        // 論理行番号を得る（Mac 版のカーソルは行末より右に行かないので caret がそのまま論理位置）
        setClipboard("\(path) (\(caret.line + 1),\(caret.column + 1)): ")
    }

    /// 設定 > キー割り当て一覧をコピー（F_CREATEKEYBINDLIST）
    @objc func createKeyBindList(_ sender: Any?) {
        // 原版 SetClipboardText（Empty して CF_UNICODETEXT と SAKURAClipW）
        setClipboard(EditorCore.keyBindListText)
    }

    /// メニュー（原版 IsFuncEnable）
    func validateCopyMenuItem(_ menuItem: NSMenuItem) -> Bool? {
        switch menuItem.action {
        case #selector(copyAddCRLF(_:)), #selector(copyCRLF(_:)):
            return !hasMarkedText() && (hasSelection || document.editSettings.copyWithoutSelection)
        case #selector(copyLines(_:)), #selector(copyLinesAsPassage(_:)), #selector(copyLinesWithLineNumber(_:)),
             #selector(copyColorHtml(_:)), #selector(copyColorHtmlLineNumber(_:)):
            return !hasMarkedText() && hasSelection	// テキストが選択されていれば
        case #selector(copyTag(_:)):
            return !document.path.isEmpty
        case #selector(createKeyBindList(_:)):
            return true
        default:
            return nil
        }
    }
}
