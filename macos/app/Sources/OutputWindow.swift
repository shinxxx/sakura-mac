// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge

/// アウトプットウィンドウ（计划第 63 步。原版 CShareData::OpenDebugWindow・TraceOutString、CAppMode の DebugMode）。
///
/// - App に 1 つだけ（原版 m_hwndDebug）。ない（閉じた・普通の窓口になった）ときに新しい窓口を作って手前に出す。
///   原版は -DEBUGMODE で新しいエディタを起動し、タイプは拡張子「output」のタイプ（CCommandLine の -TYPE=output）。
/// - タイトルは「アウトプット」（STR_CAPTION_ACTIVE_OUTPUT）。閉じるときに保存を確認しない（原版 OnFileClose）。
/// - 保存・閉じて(無題) で普通の窓口になる（原版 CAppMode::OnAfterSave・CEditDoc::InitDoc の SetDebugModeOFF）。
/// - Grep の結果は出さない（原版 Command_GREP の「アウトプットでない」）。ダブルクリック・Enter のタグジャンプは Grep と同じ。
/// - 文字の追加は原版 MYWM_ADDSTRINGLEN_W：F_ADDTAIL_W（最後に追加）と F_GOFILEEND（ファイルの最後に移動）
enum OutputWindow {
    /// 今のアウトプットウィンドウ（原版 m_sHandles.m_hwndDebug）
    static weak var document: SakuraDocument?

    /// 新しい窓口を作る。単体テストで差し替える
    static var makeDocument: () -> SakuraDocument? = {
        try? NSDocumentController.shared.openUntitledDocumentAndDisplay(true) as? SakuraDocument
    }

    /// 今の窓口の画面（なければ nil）
    static var textView: EditorTextView? {
        guard let document, document.isOutputMode else { return nil }
        return document.editorWindowController?.textView
    }

    /// 原版 OpenDebugWindow：なければ作る（作ったら手前に）。activate なら手前に出す
    @discardableResult
    static func open(activate: Bool) -> EditorTextView? {
        var activate = activate
        if textView == nil {
            guard let doc = makeDocument(), let view = doc.editorWindowController?.textView else { return nil }
            doc.isOutputMode = true
            document = doc
            // タイプは拡張子 output のタイプ（原版 -DEBUGMODE は -TYPE=output 扱い）
            let type = EditorCore.typeIndex(ofExtension: "output")
            if type > 0, view.document.changeTypeTemporarily(type) { view.typeSettingsReloaded() }
            doc.contentDidChange()
            activate = true	// 新しく作ったときは active
        }
        guard let view = textView else { return nil }
        if activate {
            view.window?.bringToUser()
            view.window?.makeKeyAndOrderFront(nil)
        }
        return view
    }

    /// 原版 TraceOutString：アウトプットウィンドウの最後に追加してカーソルを最後に
    static func traceOutString(_ text: String) {
        guard let view = open(activate: false) else { return }
        view.macroAddTail(text)
        view.scrollCaretToVisible()
    }
}

extension EditorTextView {
    /// アウトプットウィンドウ表示（F_WIN_OUTPUT。原版 Command_WIN_OUTPUT）
    @objc func showOutputWindow(_ sender: Any?) {
        OutputWindow.open(activate: true)
    }

    /// アウトプットウィンドウか（原版 CAppMode::IsDebugMode）
    var isOutputMode: Bool { sakuraDocument?.isOutputMode ?? false }

    /// マクロ用アウトプットウインドウに出力（F_TRACEOUT。原版 Command_TRACEOUT）。
    /// flags 0x01：ExpandParameter で展開する（2047 文字まで）、0x02：改行を付けない
    func traceOut(_ text: String, flags: Int) {
        if flags & 0x01 != 0 {
            let expanded = document.expandParameter(text, view: expandParameterView) as NSString
            OutputWindow.traceOutString(expanded.length > 2047 ? expanded.substring(to: 2047) : expanded as String)
        } else {
            OutputWindow.traceOutString(text)
        }
        if flags & 0x02 == 0 { OutputWindow.traceOutString("\r\n") }
    }
}
